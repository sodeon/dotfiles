(() => {
  function setNativeFlag(isNative) {
    try {
      document.documentElement.dataset.vwfsNative = isNative ? "1" : "0";
    } catch (_) {}
  }

  function queryNativeState() {
    try {
      chrome.runtime.sendMessage({ type: "query_native_fs" }, (res) => {
        void chrome.runtime.lastError;
        if (res && typeof res.value === "boolean") {
          setNativeFlag(res.value);
        }
      });
    } catch (_) {}
  }

  queryNativeState();
  window.addEventListener("resize", queryNativeState);
  window.addEventListener("focus", queryNativeState);

  try {
    chrome.runtime.onMessage.addListener((msg) => {
      if (msg && msg.type === "native_fs_state") {
        setNativeFlag(Boolean(msg.value));
      }
    });
  } catch (_) {}

  if (window === window.top) {
    window.addEventListener("message", (e) => {
      if (e.source !== window || !e.data || e.data.type !== "__vwfs_native__") return;
      if (e.data.action !== "enter" && e.data.action !== "exit") return;
      try {
        chrome.runtime.sendMessage({ action: e.data.action });
      } catch (_) {}
    });
  }
})();
