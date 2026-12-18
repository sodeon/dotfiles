let port = null;

function ensurePort() {
  if (port) return port;
  try {
    port = chrome.runtime.connectNative("com.andy.vivaldi_fs");
    port.onDisconnect.addListener(() => {
      void chrome.runtime.lastError;
      port = null;
    });
    port.postMessage({ action: "ping" });
  } catch (_) {
    port = null;
  }
  return port;
}

ensurePort();

function pushWindowStateToTabs(win) {
  if (!win || typeof win.id !== "number") return;
  const isNativeFs = win.state === "fullscreen";
  chrome.tabs.query({ windowId: win.id }, (tabs) => {
    void chrome.runtime.lastError;
    for (const tab of tabs || []) {
      if (typeof tab.id === "number") {
        chrome.tabs.sendMessage(tab.id, { type: "native_fs_state", value: isNativeFs }, () => {
          void chrome.runtime.lastError;
        });
      }
    }
  });
}

if (chrome.windows && chrome.windows.onBoundsChanged) {
  chrome.windows.onBoundsChanged.addListener((win) => {
    pushWindowStateToTabs(win);
  });
}

chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (!msg) return;
  if (msg.type === "query_native_fs") {
    const winId = sender?.tab?.windowId;
    if (typeof winId === "number" && chrome.windows) {
      chrome.windows.get(winId, (win) => {
        void chrome.runtime.lastError;
        sendResponse({ value: Boolean(win && win.state === "fullscreen") });
      });
      return true;
    }
    sendResponse({ value: false });
    return;
  }
  if (msg.action !== "enter" && msg.action !== "exit") return;
  const p = ensurePort();
  if (p) {
    try {
      p.postMessage({ action: msg.action });
    } catch (_) {
      port = null;
      const retry = ensurePort();
      if (retry) retry.postMessage({ action: msg.action });
    }
  }
});
