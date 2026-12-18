# macOS OmniWM Setup — Fragility & Maintenance Notes

紀錄這套 macOS + OmniWM 工作流中**較脆弱／workaround 性質**的元件、成因、壞掉時的症狀、快速排查指令，以及日後想精簡或替換時的退路。

---

## 1. 高脆弱度（5 層膠水）：Vivaldi YouTube 一鍵 `f` 沉浸全螢幕

### 為什麼會這麼複雜
四個平台限制疊加造成：
1. **Chromium / Vivaldi on macOS 沒有非原生全螢幕開關**（不像 Firefox 的 `full-screen-api.macos-native-full-screen = false`），只要網頁呼叫 `requestFullscreen()` 就一定會開新 macOS Fullscreen Space。
2. **瀏覽器擴充在沙盒內**，無法直接隱藏 Vivaldi UI 或控制 OmniWM Top Bar，必須靠 Chrome Native Messaging 出沙盒。
3. **Vivaldi 本身沒有 macOS Accessibility 權限**，其子行程 `vivaldi-fs-host` 呼叫 System Events / AXAPI 會報 `-1719` (`not allowed assistive access`)，必須由已有權限的 `OmniWM.app` 另外啟動 `vivaldi-ui-worker` 繼承權限。
4. **Vivaldi 在 `Hide UI` 模式下不會發送 `AXTitleChanged`**，無法單靠 OmniWM `window.title` 偵測退出全螢幕；且 OmniWM `toggleWorkspaceBar()` 會把 macOS 原生 Menu Bar 放出來，所以 Top Bar 必須改切純黑 `blank` shell profile。

### 完整呼叫鏈與檔案位置
```
YouTube 按 f / Esc (或 Right Cmd + f)
  └─ content.js (MAIN world: 攔截 requestFullscreen + 視窗內 100vw×100vh + 清空 document.title="\u200B")
       └─ bridge.js (ISOLATED world: postMessage -> chrome.runtime.sendMessage)
            └─ background.js (MV3 SW: connectNative 長連線)
                 └─ ~/.local/bin/vivaldi-fs-host (~2 MB, 轉發至 /tmp/vivaldi_ui.sock)
                      └─ ~/.local/bin/vivaldi-ui-worker (由 OmniWM 啟動，繼承 Accessibility, ~3 MB)
                           ├─ AXUIElementPerformAction(kAXPressAction) 點擊 Vivaldi View > Hide/Show UI
                           ├─ omniwmctl shell profile blank / default
                           └─ omniwmctl window mark set / remove vivaldi-fs
```

相關檔案：
- 擴充原始碼：`~/code/dotfiles/macos/.config/vivaldi-windowed-fs/`（捷徑 `~/.config/vivaldi-windowed-fs`）
- Native Messaging 註冊檔：`~/Library/Application Support/Vivaldi/NativeMessagingHosts/com.andy.vivaldi_fs.json`
- Host 轉發器：`~/code/dotfiles/macos/.local/bin/vivaldi-fs-host.swift` → `~/.local/bin/vivaldi-fs-host`
- AX Worker：`~/code/dotfiles/macos/.local/bin/vivaldi-ui-worker.swift` → `~/.local/bin/vivaldi-ui-worker`
- OmniWM 連動：`~/code/dotfiles/macos/.config/omniwm/init.luau`

### 已知脆弱點與壞掉時的修法

| 脆弱點 | 觸發條件 | 壞掉症狀 | 修法 |
|---|---|---|---|
| **Unpacked Extension ID 寫死** | 換電腦、換 Vivaldi Profile、或從不同路徑重新載入未封裝擴充 | 按 `f` 只變視窗內滿版，Top Bar 與 Vivaldi Tab Bar 完全不動 | 到 `vivaldi://extensions` 抄下新 ID，更新 `~/Library/Application Support/Vivaldi/NativeMessagingHosts/com.andy.vivaldi_fs.json` 的 `allowed_origins`（目前為 `himangmbokhccheaofinilbmnholbghn`） |
| **Vivaldi 選單語系／文字變更** | Vivaldi 介面切成中文，或改版改名 `View` / `Hide UI` / `Show UI` | 按 `f` 後 Top Bar 變黑但 Vivaldi Tab Bar 沒藏 | 更新 `vivaldi-ui-worker.swift` 裡的 `"View"` / `"Hide UI"` / `"Show UI"` 字串並重編譯 |
| **YouTube DOM 改版** | YouTube 更改 `ytd-watch-flexy` / `#movie_player` / `video.html5-main-video` 結構 | 全螢幕拉伸異常、側欄或 header 漏出、或 `Right Cmd + f` 找不到影片 | 更新 `content.js` 的 `resolveVisualTarget()`、`findBestVideoTarget()` 與 CSS |
| **擴充重載後舊分頁失效** | 在 `vivaldi://extensions` 按 Reload 後未重整已開的分頁 | 舊分頁 `bridge.js` 丟出 `Extension context invalidated`，按 `f` 不連動 UI | 對該分頁按一次 `Cmd + R` |
| **Vivaldi Session 全螢幕污染** | 曾以 macOS 原生全螢幕退出 Vivaldi，導致 `Sessions/Session_*` 的 `cmd=25` `bplist` 永久卡住 `NSIsFullScreen: True` | 每次冷開 Vivaldi（`Tab+1`）都被 macOS 丟進新 Fullscreen Space | 關閉 Vivaldi，清除 `~/Library/Application Support/Vivaldi/Default/Sessions/Session_*` 內的 `cmd=25` 並把 `cmd=14` `state=5` 改回 `1`（先前備份在 `Sessions/backup_pre_fs_fix/`） |
| **Worker 未由 OmniWM 啟動** | 手動從沒有 Accessibility 權限的行程啟動 `vivaldi-ui-worker` | `vivaldi-fs-host --status` 顯示 `trusted=false`，無法點 Vivaldi 選單 | `pkill -x vivaldi-ui-worker` 後重啟 OmniWM（或切一次視窗讓 `init.luau` 重新啟動） |

### 日後想簡化／脫離這套 Workaround 的退路
- **折衷簡化（兩鍵操作，砍掉所有 IPC/Worker）**：刪除 `vivaldi-ui-worker`、`vivaldi-fs-host` 與 Native Messaging，只保留極簡 `content.js`（或裝 Chrome Web Store 的 `Windowed` 設為 `In-window`）；看片按 `f` 進視窗內滿版，需要無邊框時補按 `Right Cmd + f`。
- **徹底根治（零膠水）**：改用 **Firefox / Zen Browser**（`about:config` → `full-screen-api.macos-native-full-screen = false`），原生滿版不開新 Space。

---

## 2. 中脆弱度（私有 API 或跨元件假設）

- **`trackpad-mru-swipe`（三指左右滑 MRU 切換）**
  - 檔案：`~/code/dotfiles/macos/.local/bin/trackpad-mru-swipe.swift` → `~/.local/bin/trackpad-mru-swipe`
  - 風險：使用 Apple 私有框架 `MultitouchSupport.framework`（與 OmniWM 本體相同）並硬編碼 96-byte `MTTouch` struct 佈局。未來 macOS 大改版若改動 `MTTouch` 結構可能失效或崩潰。
  - 影響：僅影響三指左右滑，不影響鍵盤與三指上下 Overview；`omniwm-trial off` 會一併關閉。
- **OmniWM `shell/blank` 純黑覆蓋列**
  - 檔案：`~/code/dotfiles/macos/.config/omniwm/shell/blank/shell.luau`
  - 風險：依賴 OmniWM `overlappingMenuBar` 持續把 macOS 原生 Menu Bar 壓到 `Y = -29`。若 OmniWM 未來改版新增「隱藏 bar 時維持隱藏原生 Menu Bar」選項，即可刪除此 profile。
- **`peek-status`（Right Option 輕按顯示日期/時間/電量）**
  - 檔案：`~/code/dotfiles/macos/.local/bin/peek-status.swift` → `~/.local/bin/peek-status`
  - 風險：假設視窗層級 `102` 高於 OmniWM Top Bar 的 `101`（`popUpMenu`）。若未來 OmniWM 調高 Top Bar layer，調高 `peek-status.swift` 的 `panel.level` 重編即可。
- **Lightroom Classic 深色標題列 & Vivaldi 純黑主題**
  - Lightroom Classic：`defaults write com.adobe.LightroomClassicCC7 NSRequiresAquaSystemAppearance -bool NO`（Adobe 大改版若換 bundle ID 需重設）。
  - Vivaldi：直接改寫 `~/Library/Application Support/Vivaldi/Default/Preferences` 內 `Dark-user-copy` 主題色碼為 `#000000`（備份：`Preferences.bak.pre-black`）。

---

## 3. 低脆弱度（標準公開 API／官方設定）

- `desktop-blackout`（公開 `NSWindow` at `desktopWindow + 1`，保留鎖屏原始 Aerial 桌布、桌面純黑）
- `mpv`（`layout = "float"` + `border=no` + `fs=no` + `geometry=100%x100%+0+0` + `f` 切 `blank`/`default`）
- `Yazi` 精簡路徑標題（`~/.config/yazi/init.lua` DDS `ind-app-title`）
- `Karabiner-Elements` 雙層（`"OmniWM Trial"` 獨立於 `"Default profile"`，透過 `omniwm-trial off` 100% 可逆還原）

---

## 4. 快速排查與急救指令

```bash
# 檢查所有試用元件與權限狀態
omniwm-trial status
~/.local/bin/vivaldi-fs-host --status          # 應為 trusted=true hidden=false
omniwmctl query shell-widgets | grep -A3 problems

# 如果 Vivaldi UI / Top Bar 狀態卡住，一鍵重置
~/.local/bin/vivaldi-fs-host --reset
omniwmctl shell profile default

# 重編譯 Vivaldi 兩支 Swift binary
swiftc -O -framework AppKit -framework ApplicationServices \
  ~/code/dotfiles/macos/.local/bin/vivaldi-ui-worker.swift -o ~/.local/bin/vivaldi-ui-worker
swiftc -O ~/code/dotfiles/macos/.local/bin/vivaldi-fs-host.swift -o ~/.local/bin/vivaldi-fs-host

# 完整退回原本 macOS 工作流（無殘留）
omniwm-trial off
```
