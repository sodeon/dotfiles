(() => {
  if (window.__vwfsInstalled) return;
  window.__vwfsInstalled = true;

  const LEGACY_MARKER = "\u200B\u200C\u200D";
  const BLANK_TITLE = "\u200B";
  const STYLE_ID = "__vwfs_style__";
  const MSG_ENTER = "__vwfs_iframe_enter__";
  const MSG_EXIT = "__vwfs_iframe_exit__";
  const MSG_CMD_ENTER = "__vwfs_cmd_enter__";
  const MSG_CMD_EXIT = "__vwfs_cmd_exit__";

  // Save native Fullscreen API references so we can pass straight through
  // whenever the browser is already inside a macOS native Fullscreen Space.
  const origElemReq = {
    requestFullscreen: Element.prototype.requestFullscreen,
    webkitRequestFullscreen: Element.prototype.webkitRequestFullscreen,
    webkitRequestFullScreen: Element.prototype.webkitRequestFullScreen,
  };
  const origVideoReq = typeof HTMLVideoElement !== "undefined" ? {
    webkitEnterFullscreen: HTMLVideoElement.prototype.webkitEnterFullscreen,
    webkitEnterFullScreen: HTMLVideoElement.prototype.webkitEnterFullScreen,
    webkitExitFullscreen: HTMLVideoElement.prototype.webkitExitFullscreen,
    webkitExitFullScreen: HTMLVideoElement.prototype.webkitExitFullScreen,
  } : {};
  const origDocExit = {
    exitFullscreen: Document.prototype.exitFullscreen,
    webkitExitFullscreen: Document.prototype.webkitExitFullscreen,
    webkitCancelFullScreen: Document.prototype.webkitCancelFullScreen,
  };
  const origFsElDesc = Object.getOwnPropertyDescriptor(Document.prototype, "fullscreenElement");
  const origWebkitFsElDesc = Object.getOwnPropertyDescriptor(Document.prototype, "webkitFullscreenElement");
  const origWebkitCurFsElDesc = Object.getOwnPropertyDescriptor(Document.prototype, "webkitCurrentFullScreenElement");
  const origFsBoolDesc = Object.getOwnPropertyDescriptor(Document.prototype, "fullscreen");
  const origWebkitFsBoolDesc = Object.getOwnPropertyDescriptor(Document.prototype, "webkitIsFullScreen");

  function isBrowserInNativeFullscreen() {
    try {
      // Set synchronously by bridge.js from Chromium's authoritative chrome.windows state === "fullscreen"
      return document.documentElement.dataset.vwfsNative === "1";
    } catch (_) {
      return false;
    }
  }

  let fsLogicalEl = null;
  let fsVisualEl = null;
  let fsChildFrame = null;
  let ancestorEls = [];
  let hiddenEls = [];
  let savedTitle = null;
  let titleObserver = null;
  let lastUrl = location.href;

  // Clean up any leftover invisible marker or crash-restored blank title on load
  const cleanLegacyTitle = () => {
    if (window !== window.top || fsLogicalEl) return;
    if (document.title && document.title.includes(LEGACY_MARKER)) {
      document.title = document.title.split(LEGACY_MARKER).join("");
    }
    if (document.title === BLANK_TITLE) {
      document.title = location.hostname || "Vivaldi";
    }
  };
  cleanLegacyTitle();
  window.addEventListener("DOMContentLoaded", cleanLegacyTitle, { once: true });

  function ensureStyle() {
    if (document.getElementById(STYLE_ID)) return;
    const style = document.createElement("style");
    style.id = STYLE_ID;
    style.textContent = `
      html.__vwfs_root__,
      body.__vwfs_root__ {
        overflow: hidden !important;
        background: #000 !important;
      }
      .__vwfs_hidden__ {
        visibility: hidden !important;
        pointer-events: none !important;
      }
      .__vwfs_ancestor__ {
        transform: none !important;
        filter: none !important;
        perspective: none !important;
        contain: none !important;
        clip-path: none !important;
        -webkit-clip-path: none !important;
        mask: none !important;
        -webkit-mask: none !important;
        backdrop-filter: none !important;
        -webkit-backdrop-filter: none !important;
        will-change: auto !important;
        z-index: auto !important;
        overflow: visible !important;
      }
      .__vwfs_target__ {
        position: fixed !important;
        inset: 0 !important;
        top: 0 !important;
        left: 0 !important;
        right: 0 !important;
        bottom: 0 !important;
        width: 100vw !important;
        height: 100vh !important;
        max-width: 100vw !important;
        max-height: 100vh !important;
        min-width: 100vw !important;
        min-height: 100vh !important;
        margin: 0 !important;
        padding: 0 !important;
        z-index: 2147483647 !important;
        background: #000 !important;
        border: 0 !important;
        border-radius: 0 !important;
        box-sizing: border-box !important;
      }
      video.__vwfs_target__,
      .__vwfs_target__ video.html5-main-video {
        width: 100% !important;
        height: 100% !important;
        left: 0 !important;
        top: 0 !important;
        object-fit: contain !important;
        background: #000 !important;
      }
      .__vwfs_target__ .html5-video-container {
        width: 100% !important;
        height: 100% !important;
      }
    `;
    (document.head || document.documentElement).appendChild(style);
  }

  // Blank document.title while in fullscreen so Vivaldi's window bar doesn't show video name
  function hideWindowTitle() {
    if (window !== window.top) return;
    if (document.title !== BLANK_TITLE) {
      savedTitle = document.title;
      document.title = BLANK_TITLE;
    }
    const titleEl = document.querySelector("title");
    if (titleEl && !titleObserver) {
      titleObserver = new MutationObserver(() => {
        if (!fsLogicalEl) return;
        const cur = document.title;
        if (cur && cur !== BLANK_TITLE) {
          savedTitle = cur;
          document.title = BLANK_TITLE;
        }
      });
      titleObserver.observe(titleEl, { childList: true, characterData: true, subtree: true });
    }
  }

  function restoreWindowTitle() {
    if (titleObserver) {
      titleObserver.disconnect();
      titleObserver = null;
    }
    if (window === window.top && savedTitle !== null) {
      const toRestore = savedTitle;
      savedTitle = null;
      if (toRestore && toRestore !== BLANK_TITLE) {
        document.title = toRestore;
      }
    }
  }

  function fireFullscreenEvents(target) {
    const ev = new Event("fullscreenchange", { bubbles: true, composed: true });
    const wEv = new Event("webkitfullscreenchange", { bubbles: true, composed: true });
    try { (target || document).dispatchEvent(ev); } catch (_) {}
    try { (target || document).dispatchEvent(wEv); } catch (_) {}
    const triggerResize = () => {
      try { window.dispatchEvent(new Event("resize")); } catch (_) {}
    };
    triggerResize();
    setTimeout(triggerResize, 60);
    setTimeout(triggerResize, 220);
    setTimeout(triggerResize, 450);
  }

  function resolveVisualTarget(el) {
    if (!el || !(el instanceof Element)) return el;
    if (el.tagName === "YTD-WATCH-FLEXY" || el.id === "page-manager") {
      const player = el.querySelector("#movie_player") || document.getElementById("movie_player");
      if (player) return player;
    }
    return el;
  }

  function findBestVideoTarget() {
    // YouTube watch page: use ytd-watch-flexy as logical target so YouTube player syncs cleanly
    const watchFlexy = document.querySelector("ytd-watch-flexy");
    if (watchFlexy) {
      const mp = watchFlexy.querySelector("#movie_player");
      if (mp && mp.querySelector("video")) {
        const r = mp.getBoundingClientRect();
        if (r.width >= 200 && r.height >= 120) {
          return watchFlexy;
        }
      }
    }
    const mp = document.getElementById("movie_player");
    if (mp && mp.querySelector("video")) {
      const r = mp.getBoundingClientRect();
      if (r.width >= 200 && r.height >= 120) {
        return mp;
      }
    }
    // Generic HTML5 video player: pick largest visible <video>
    let best = null;
    let bestArea = 0;
    for (const v of document.querySelectorAll("video")) {
      const r = v.getBoundingClientRect();
      const area = r.width * r.height;
      if (r.width >= 200 && r.height >= 120 && area > bestArea) {
        bestArea = area;
        best = v;
      }
    }
    return best;
  }

  function enterWindowedFullscreen(el) {
    if (!el || !(el instanceof Element)) return Promise.resolve();
    if (fsLogicalEl === el) {
      hideWindowTitle();
      return Promise.resolve();
    }
    if (fsLogicalEl) exitWindowedFullscreen(true, false);

    ensureStyle();
    fsLogicalEl = el;
    fsVisualEl = resolveVisualTarget(el);
    lastUrl = location.href;

    document.documentElement.classList.add("__vwfs_root__");
    if (document.body) document.body.classList.add("__vwfs_root__");
    fsVisualEl.classList.add("__vwfs_target__");

    ancestorEls = [];
    hiddenEls = [];
    let cur = fsVisualEl;
    let p = cur.parentElement;
    while (p && p !== document.documentElement) {
      if (p !== document.body) {
        p.classList.add("__vwfs_ancestor__");
        ancestorEls.push(p);
      }
      for (const sibling of p.children) {
        if (
          sibling !== cur &&
          sibling.tagName !== "STYLE" &&
          sibling.tagName !== "SCRIPT" &&
          sibling.tagName !== "LINK"
        ) {
          sibling.classList.add("__vwfs_hidden__");
          hiddenEls.push(sibling);
        }
      }
      cur = p;
      p = cur.parentElement;
    }

    hideWindowTitle();

    if (window === window.top) {
      try { window.postMessage({ type: "__vwfs_native__", action: "enter" }, "*"); } catch (_) {}
    } else {
      try { window.parent.postMessage({ type: MSG_ENTER }, "*"); } catch (_) {}
    }
    fireFullscreenEvents(fsLogicalEl);
    return Promise.resolve();
  }

  function exitWindowedFullscreen(silent = false, notifyParent = true) {
    const prev = fsLogicalEl;
    const childWin = fsChildFrame;
    if (!prev) {
      restoreWindowTitle();
      return Promise.resolve();
    }

    if (fsVisualEl) fsVisualEl.classList.remove("__vwfs_target__");
    for (const p of ancestorEls) p.classList.remove("__vwfs_ancestor__");
    for (const h of hiddenEls) h.classList.remove("__vwfs_hidden__");
    ancestorEls = [];
    hiddenEls = [];
    document.documentElement.classList.remove("__vwfs_root__");
    if (document.body) document.body.classList.remove("__vwfs_root__");

    fsLogicalEl = null;
    fsVisualEl = null;
    fsChildFrame = null;
    restoreWindowTitle();

    if (window === window.top) {
      try { window.postMessage({ type: "__vwfs_native__", action: "exit" }, "*"); } catch (_) {}
    }
    if (notifyParent && window !== window.top) {
      try { window.parent.postMessage({ type: MSG_EXIT }, "*"); } catch (_) {}
    }
    if (childWin) {
      try { childWin.postMessage({ type: MSG_EXIT }, "*"); } catch (_) {}
    }
    if (!silent) fireFullscreenEvents(prev);
    return Promise.resolve();
  }

  function handleCmdEnter() {
    if (fsLogicalEl) {
      hideWindowTitle();
      return;
    }
    const target = findBestVideoTarget();
    if (target) {
      enterWindowedFullscreen(target);
      return;
    }
    // Forward to child iframes (embedded video players)
    for (const frame of document.querySelectorAll("iframe")) {
      try { frame.contentWindow?.postMessage({ type: MSG_CMD_ENTER }, "*"); } catch (_) {}
    }
  }

  function handleCmdExit() {
    if (fsLogicalEl) {
      exitWindowedFullscreen(false, true);
    } else {
      restoreWindowTitle();
    }
    for (const frame of document.querySelectorAll("iframe")) {
      try { frame.contentWindow?.postMessage({ type: MSG_CMD_EXIT }, "*"); } catch (_) {}
    }
  }

  window.addEventListener("message", (e) => {
    if (!e.data || typeof e.data !== "object") return;
    if (e.data.type === MSG_ENTER) {
      for (const frame of document.querySelectorAll("iframe")) {
        if (frame.contentWindow === e.source) {
          fsChildFrame = e.source;
          enterWindowedFullscreen(frame);
          break;
        }
      }
    } else if (e.data.type === MSG_EXIT && fsLogicalEl) {
      exitWindowedFullscreen(false, e.source === fsChildFrame);
    } else if (e.data.type === MSG_CMD_ENTER) {
      handleCmdEnter();
    } else if (e.data.type === MSG_CMD_EXIT) {
      handleCmdExit();
    }
  });

  for (const proto of [Element.prototype, HTMLElement.prototype]) {
    for (const name of ["requestFullscreen", "webkitRequestFullscreen", "webkitRequestFullScreen"]) {
      const orig = origElemReq[name];
      try {
        Object.defineProperty(proto, name, {
          configurable: true,
          writable: true,
          value: function requestFullscreenHook(...args) {
            if (!fsLogicalEl && isBrowserInNativeFullscreen() && typeof orig === "function") {
              return orig.apply(this, args);
            }
            return enterWindowedFullscreen(this);
          },
        });
      } catch (_) {}
    }
  }

  if (typeof HTMLVideoElement !== "undefined") {
    for (const name of ["webkitEnterFullscreen", "webkitEnterFullScreen"]) {
      const orig = origVideoReq[name];
      try {
        Object.defineProperty(HTMLVideoElement.prototype, name, {
          configurable: true,
          writable: true,
          value: function webkitEnterFullscreenHook(...args) {
            if (!fsLogicalEl && isBrowserInNativeFullscreen() && typeof orig === "function") {
              return orig.apply(this, args);
            }
            return enterWindowedFullscreen(this);
          },
        });
      } catch (_) {}
    }
    for (const name of ["webkitExitFullscreen", "webkitExitFullScreen"]) {
      const orig = origVideoReq[name];
      try {
        Object.defineProperty(HTMLVideoElement.prototype, name, {
          configurable: true,
          writable: true,
          value: function webkitExitFullscreenHook(...args) {
            if (!fsLogicalEl && typeof orig === "function") {
              return orig.apply(this, args);
            }
            return exitWindowedFullscreen(false, true);
          },
        });
      } catch (_) {}
    }
  }

  const fsElGetters = {
    fullscreenElement: origFsElDesc?.get,
    webkitFullscreenElement: origWebkitFsElDesc?.get,
    webkitCurrentFullScreenElement: origWebkitCurFsElDesc?.get,
  };
  const fsBoolGetters = {
    fullscreen: origFsBoolDesc?.get,
    webkitIsFullScreen: origWebkitFsBoolDesc?.get,
  };

  for (const target of [Document.prototype, document]) {
    for (const name of ["exitFullscreen", "webkitExitFullscreen", "webkitCancelFullScreen"]) {
      const orig = origDocExit[name];
      try {
        Object.defineProperty(target, name, {
          configurable: true,
          writable: true,
          value: function exitFullscreenHook(...args) {
            if (!fsLogicalEl && typeof orig === "function") {
              return orig.apply(this, args);
            }
            return exitWindowedFullscreen(false, true);
          },
        });
      } catch (_) {}
    }
    for (const prop of ["fullscreenElement", "webkitFullscreenElement", "webkitCurrentFullScreenElement"]) {
      const origGet = fsElGetters[prop];
      try {
        Object.defineProperty(target, prop, {
          configurable: true,
          get() {
            if (fsLogicalEl) return fsLogicalEl;
            return typeof origGet === "function" ? origGet.call(this) : null;
          },
        });
      } catch (_) {}
    }
    for (const prop of ["fullscreen", "webkitIsFullScreen"]) {
      const origGet = fsBoolGetters[prop];
      try {
        Object.defineProperty(target, prop, {
          configurable: true,
          get() {
            if (fsLogicalEl !== null) return true;
            return typeof origGet === "function" ? Boolean(origGet.call(this)) : false;
          },
        });
      } catch (_) {}
    }
    for (const prop of ["fullscreenEnabled", "webkitFullscreenEnabled"]) {
      try {
        Object.defineProperty(target, prop, { configurable: true, get() { return true; } });
      } catch (_) {}
    }
  }

  function isTypingTarget(el) {
    if (!el || !(el instanceof Element)) return false;
    const tag = el.tagName;
    if (tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT") return true;
    return el.isContentEditable === true;
  }

  window.addEventListener(
    "keydown",
    (e) => {
      if (e.key === "F18") {
        e.preventDefault();
        e.stopImmediatePropagation();
        handleCmdEnter();
        return;
      }
      if (e.key === "F19") {
        e.preventDefault();
        e.stopImmediatePropagation();
        handleCmdExit();
        return;
      }
      if (fsLogicalEl && e.key === "Escape") {
        e.preventDefault();
        e.stopImmediatePropagation();
        exitWindowedFullscreen(false, true);
        return;
      }
      if (
        fsLogicalEl &&
        !e.metaKey &&
        !e.ctrlKey &&
        !e.altKey &&
        (e.key === "f" || e.key === "F") &&
        !isTypingTarget(e.target)
      ) {
        e.preventDefault();
        e.stopImmediatePropagation();
        exitWindowedFullscreen(false, true);
      }
    },
    true
  );

  const checkNav = () => {
    if (fsLogicalEl && location.href !== lastUrl && !location.pathname.startsWith("/watch")) {
      exitWindowedFullscreen(false, true);
    }
    lastUrl = location.href;
  };
  window.addEventListener("yt-navigate-finish", checkNav);
  window.addEventListener("popstate", checkNav);
  window.addEventListener("pagehide", () => exitWindowedFullscreen(true, true));
  window.addEventListener("beforeunload", () => exitWindowedFullscreen(true, true));
})();
