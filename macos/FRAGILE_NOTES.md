# macOS OmniWM Setup — Fragility & Maintenance Notes

紀錄這套正式版 macOS + OmniWM 工作流中**較脆弱／跨層耦合／升級高風險**的元件、成因、壞掉時的症狀、升級檢查清單與快速修復指令。
整套環境可由單一指令 `~/code/dotfiles/macos/provision.sh`（或 `--skip-brew`）重新部署與修復。

---

## 1. 高脆弱度

### 1.1 共用 AX Helper（`vivaldi-ui-worker` / `vivaldi-fs-host`）與 Vivaldi 5 層沉浸全螢幕

> [!IMPORTANT]
> **`vivaldi-ui-worker` 不只負責 Vivaldi！** 因為它由 `OmniWM.app` 直接啟動（`--ensure` 單例模式，無 `/bin/sh` 殘留）並繼承 macOS Accessibility 權限，目前同時承載 **4 項功能**：
> 1. **Vivaldi YouTube 沉浸全螢幕**：點擊 `View > Hide/Show UI` 並切換 `blank`/`default` Top Bar 與 `vivaldi-fs` mark。
> 2. **全域所有 App 的 `Left Cmd + f` 原生全螢幕**：直接寫入目標視窗的 `AXFullScreen` 屬性（在原生 Fullscreen Space 內外皆可可靠切換）。
> 3. **Dashboard 通知中心 `Clear All` 與 `Native` 按鈕**：因原生 Menu Bar 設為 Always Hide，OmniWM 內建點擊時鐘開啟通知中心的方式不可用，改由 worker 送出 `Fn+N` 與 AX 遍歷清除（於背景佇列執行，不阻塞 socket）。
> 4. **三指左右滑非空 MRU 切換（`prev-ws`）**：由 `trackpad-mru-swipe` 直連 `/tmp/vivaldi_ui.sock` 觸發，送出與 `Left Cmd` 單擊完全相同的 `Ctrl+Opt+Cmd+Minus`（直達 `init.luau` `switchPrevNonEmpty()`）。
>
> **若未來想移除 Vivaldi 膠水，只需移除 Vivaldi 擴充套件即可，切勿刪除 `vivaldi-ui-worker` / `vivaldi-fs-host`**，否則會連帶搞壞所有 App 的 `Left Cmd + f`、通知中心按鈕與三指非空 MRU 切換。

#### 完整呼叫鏈與檔案位置
```text
YouTube 按 f / Esc
  └─ content.js (MAIN world: 攔截 requestFullscreen + 100vw×100vh + 清空 title；F19 供切原生全螢幕時清理)
       └─ bridge.js (ISOLATED world: postMessage -> chrome.runtime.sendMessage)
            └─ background.js (MV3 SW: connectNative 長連線)
                 └─ ~/.local/bin/vivaldi-fs-host (~2 MB, 2s socket timeout, 轉發至 /tmp/vivaldi_ui.sock)
                      └─ ~/.local/bin/vivaldi-ui-worker (由 OmniWM exec 啟動, 繼承 Accessibility, ~4 MB)
                           ├─ Vivaldi View > Hide/Show UI + shell profile blank/default + vivaldi-fs mark
                           ├─ 全域 Left Cmd + f (AXFullScreen toggle)
                           └─ Notification Center Clear All / Native (背景佇列非阻塞)
```

相關檔案：
- 擴充原始碼：`~/code/dotfiles/macos/.config/vivaldi-windowed-fs/`（透過 `restore-dotfiles` / `backup-dotfiles` 複製同步至 `~/.config/vivaldi-windowed-fs`）
- Native Messaging 註冊檔（在 `private-dotfiles`）：`~/Library/Application Support/Vivaldi/NativeMessagingHosts/com.andy.vivaldi_fs.json`
- Host / Worker 原始碼：`~/code/dotfiles/macos/.local/bin/vivaldi-fs-host.swift`、`vivaldi-ui-worker.swift`
- OmniWM 連動：`~/code/dotfiles/macos/.config/omniwm/init.luau`（透過 `exec` 啟動不殘留 `/bin/sh`，且每 30 秒內若 worker 消失會自動自癒重啟）

#### 已知脆弱點與修法

| 脆弱點 | 觸發條件 | 壞掉症狀 | 修法 |
|---|---|---|---|
| **Unpacked Extension ID 寫死** | 換機、換 Vivaldi Profile、或從不同路徑重新載入未封裝擴充 | 按 `f` 只變視窗內滿版，Top Bar 與 Vivaldi Tab Bar 不動 | 到 `vivaldi://extensions` 抄下新 ID，更新 `com.andy.vivaldi_fs.json` 的 `allowed_origins` |
| **Vivaldi 選單語系／文字變更** | Vivaldi 介面切成中文，或改版改名 `View` / `Hide UI` / `Show UI` | 按 `f` 後 Top Bar 變黑但 Vivaldi Tab Bar 沒藏 | 更新 `vivaldi-ui-worker.swift` 字串並執行 `./macos/provision.sh --skip-brew` 重編 |
| **YouTube DOM 改版** | YouTube 更改 `ytd-watch-flexy` / `#movie_player` / `video.html5-main-video` 結構 | 全螢幕拉伸異常或 header 漏出 | 更新 `content.js` 的 `resolveVisualTarget()` 與 CSS |
| **擴充重載後舊分頁失效** | 在 `vivaldi://extensions` 按 Reload 後未重整已開分頁 | 舊分頁丟 `Extension context invalidated` | 對該分頁按一次 `Cmd + R` |
| **Vivaldi Session 全螢幕污染** | 以 macOS 原生全螢幕退出 Vivaldi，導致 `Sessions/Session_*` 卡住 `NSIsFullScreen: True` | 冷開 Vivaldi 直接跳進獨立 Fullscreen Space | 關閉 Vivaldi，清除 `Default/Sessions/Session_*` 內的 `cmd=25` 並把 `cmd=14` `state=5` 改回 `1` |
| **Worker 未由 OmniWM 啟動** | 手動從無 Accessibility 權限的終端啟動 `vivaldi-ui-worker` | `vivaldi-fs-host --status` 顯示 `trusted=false` | `pkill -x vivaldi-ui-worker` 後等 30 秒切窗自癒或執行 `omniwm-mode restart` |

---

### 1.2 7 個 Forked OmniShell Widgets（`brew upgrade omniwm` 高升級風險）

目前覆寫了 7 個內建 OmniShell widget，全部直接 `require("../lib/...")` 呼叫 OmniWM 內部未承諾向後相容的 UI library：
- `control-center`（~930 行：三欄 Dashboard、跨解析度動態計算）
- `workspaces`（528 行：上標視窗數量與精簡極簡條）
- `active-window`（動態瀏海寬度計算、`idx/total` 視窗序號）
- `media`（僅在播放中顯示，曲目標題寬度縮為原版 45%：`72 * scale`；暫停時整個隱藏）
- `clock`、`volume`、`battery-details`（極簡純數字文字樣式）

#### 風險成因
- OmniWM 目前處於 `0.9.x` 快速迭代期，`ShellDefault/lib/*.luau`（如 `look`、`audio`、`media`、`calendar`、`weather`、`wifi`、`bluetooth`、`battery`、`notification-style`）的函式簽章或 `ctx.data` 欄位隨時可能改動。
- `~/.config/omniwm/shell/default/lib` 是一次性從 `OmniWM.app` 複製出來的副本，升級 OmniWM 後若未同步更新或 widget 與新版簽章不合，會造成部分 widget 載入失敗（`state: "failed"`）。

#### `brew upgrade omniwm` 升級後檢查清單
```bash
# 1. 重啟 OmniWM 並檢查是否有任何 widget 報錯
omniwm-mode restart
omniwmctl query shell-widgets | jq '{problems: .result.payload.problems, bad: [.result.payload.widgets[] | select(.state != "loaded")]}'

# 2. 測試 blank profile 切換與三指 MRU (prev-ws) 是否正常
omniwmctl shell profile blank && ~/.local/bin/vivaldi-fs-host --prev-ws
omniwmctl shell profile default

# 3. 若有 widget failed，比對新版 OmniWM 內建原碼：
#    /Applications/OmniWM.app/Contents/Resources/OmniWM_OmniWM.bundle/Contents/Resources/ShellDefault/
```

---

## 2. 中脆弱度（私有 API、跨元件假設與系統狀態）

- **`trackpad-mru-swipe`（三指左右滑 MRU ＋ 三指下滑 Dashboard）**
  - 檔案：`~/code/dotfiles/macos/.local/bin/trackpad-mru-swipe.swift` → `~/.local/bin/trackpad-mru-swipe`
  - 風險 1：使用 Apple 私有框架 `MultitouchSupport.framework` 並硬編碼 96-byte `MTTouch` struct 佈局，未來 macOS 大改版若更動 ABI 可能失效或崩潰。
  - 風險 2：三指左右滑透過 `/tmp/vivaldi_ui.sock`（`prev-ws`）請 `vivaldi-ui-worker` 送出與 `Left Cmd` 單擊完全相同的 `Ctrl+Opt+Cmd+Minus`（直達 `init.luau` `switchPrevNonEmpty()`）；若 worker 暫時未啟動會自動 fallback 到 `omniwmctl command switch-workspace back-and-forth`。
  - 防護：透過 IOKit 監聽 `AppleMultitouchDevice` 熱插拔與系統喚醒事件（支援外接藍牙／USB Magic Trackpad），並以 `--ensure` 單例模式由 `init.luau` 每 30 秒切窗自癒。
- **OmniWM `shell/` 目錄禁止使用 symlink（全 macOS 設定皆已統一改為 `backup-dotfiles` / `restore-dotfiles` 實體檔複製同步）**
  - 檔案：`~/.config/omniwm/shell/{default,blank}/`（修改 repo 內 widget 後執行 `restore-dotfiles` 即可由原生 FSEvents 熱重載，不需重啟 OmniWM；修改 live 檔後執行 `backup-dotfiles` 回寫 repo）。
  - 根因：OmniWM 的 `ShellDirectoryObservation.sync()` 硬編碼限制 `4 + sum(symlink.pathComponents.count) + shallowDirs <= 32`；在 `shell/` 下只要有 3 個以上 symlink 就會超限退化為每秒一次全樹 `fingerprint` 輪詢（閒置持續消耗 ~7.6% CPU）。改為實體檔後閒置 CPU 降至 **~0.1%**。
- **OmniWM `shell/blank` 純黑覆蓋列**
  - 檔案：`~/code/dotfiles/macos/.config/omniwm/shell/blank/shell.luau`
  - 風險：依賴 `overlappingMenuBar` 持續把原生 Menu Bar 壓出畫面，並刻意在 `trailing` 掛載 `0x0` 隱形 `control-center`（`blank/lib` 與 `blank/widgets/control-center` 由 `restore.sh` 複製維護）讓全螢幕模式仍可用三指手勢。
- **`Left Cmd + b` 切換顯示原生 macOS Menu Bar**
  - 檔案：`init.luau` (`MOD .. "B"`) + `vivaldi-fs-host.swift` (`--menubar-show` / `--menubar-hide`)
  - 風險：透過寫入全域偏好 `_HIHideMenuBar` 並發送 `AppleInterfaceMenuBarHidingChangedNotification` 達成 `<2ms` 即時顯示／隱藏原生 Menu Bar（與 System Settings 的 `autohide menu bar` 同步）；若未來 macOS 更動該通知名稱，可改回呼叫 `osascript -e 'tell application "System Events" to set autohide menu bar of dock preferences to false/true'`。
- **Dashboard 頻率加權 CPU／GPU 監控（On-Demand `IOReport`）**
  - 檔案：`vivaldi-ui-worker.swift` (`IOReportMonitor`) + `trackpad-mru-swipe.swift` (`perf-start`) + `control-center/init.luau` (`sys_perf`)
  - 風險：使用免 root 的私有動態庫 `/usr/lib/libIOReport.dylib`（`CPU Core Performance States` / `GPU Performance States` / `Energy Model`）與 IORegistry `pmgr` 的 `voltage-states{1,5,9}-sram` 頻率表（自動相容 Hz 與 M4/M5 的 kHz 單位）；未來新世代 Apple Silicon 若改動通道前綴（`ECPU`/`PCPU`/`GPUPH`）需更新對應表，失敗時會自動退回 OmniWM 原生 `data.cpu`/`data.gpu`。
  - 省電設計：僅在三指下拉展開 Dashboard 期間每秒取樣，透過 `CGWindowListCopyWindowInfo` 偵測 popout 關閉即立即停掉計時器並清除 `sys_perf`（關閉期間 0.0% CPU、0 喚醒）。
- **`init.luau` 螢幕幾何廣播（`mon_geo_*`）**
  - 檔案：`init.luau` → `control-center`、`active-window`
  - 風險：OmniWM `shell set` 僅接受 `[A-Za-z0-9_]` 鍵名（已做 `sanitizeShellKey` 正規化）；若 OmniWM 未來移除 `shell set` 或更改 `ConfigMonitorRow` 欄位名，widget 會安全退回預設寬度 `1280×832`（`440pt` 標題上限）。
- **`peek-status`（Right Option 輕按顯示日期／時間／電量）**
  - 檔案：`~/code/dotfiles/macos/.local/bin/peek-status.swift` → `~/.local/bin/peek-status`
  - 風險：假設視窗層級 `102` 高於 OmniWM Top Bar 的 `101`（`popUpMenu`）。若未來 OmniWM 調高 Top Bar layer，調高 `panel.level` 重編即可。
- **macOS 權限與未全自動化的系統／App 狀態**
  - **macOS TCC 權限**（無法由腳本寫入，換機須手動勾選一次）：`OmniWM.app` 與 `Karabiner-Elements` 的 **Accessibility**，以及 `OmniWM.app` 的 **Full Disk Access**（讀取通知資料庫）。
  - **Vivaldi 純黑主題**：直接改寫 `~/Library/Application Support/Vivaldi/Default/Preferences` 內 `Dark-user-copy` 主題色碼為 `#000000`（不在 `provision.sh` 自動覆寫範圍內）。
  - **Lightroom Classic 深色標題列**：`defaults write com.adobe.LightroomClassicCC7 NSRequiresAquaSystemAppearance -bool NO`（已納入 `provision.sh`；Adobe 大改版若換 bundle ID 需更新）。

---

## 3. 低脆弱度（標準公開 API／穩定設定）

- **純黑桌面背景**：改用 macOS 原生內建純黑桌布（`/System/Library/Desktop Pictures/Solid Colors/Black.png`，桌面與鎖定畫面共用）＋ `defaults write com.apple.finder CreateDesktop -bool false` 隱藏桌面圖示（0 MB RAM、零常駐遮罩行程；已淘汰原本吃 61 MB RAM 的 `desktop-blackout`）。
- **`mpv`**：`layout = "float"` + `border=no` + `fs=no` + `geometry=100%x100%+0+0` + `f`/右鍵/雙擊切換 `blank`/`default` Top Bar；預設採用 Apple Silicon 低功耗縮放（`spline36`/`bilinear`/`deband=no`），需要高畫質去色帶時按 `D` 切換或用 `mpv --profile=hq`。
- **`Yazi`**：`~/.config/yazi/init.lua` 標準 DDS 標題設定與官方外掛。
- **`Karabiner-Elements`**：已定案的永久鍵位層（`Left Cmd` 完整 WM 層＋單擊 MRU、未衝突鍵保留原生 `Cmd`；`Right Cmd` 原生 macOS `Cmd`＋單擊 Caps Lock 切換輸入法；`Caps Lock` 功能鍵層且 `Caps + Left Cmd + hjkl` 優先於 WM 層；`Left Cmd + Caps` 關 App、`Right Cmd + Caps` 不關 App；已移除 `Tab` 層；Profile 名稱保留為 `"OmniWM Trial"` 以免變動現有設定）。採用 copy（`restore-dotfiles` / `backup-dotfiles`，權限 `600`）而非 symlink 以避免 Karabiner GUI 原子存檔破壞連結。
- **開機自啟**：`~/Library/LaunchAgents/com.andy.omniwm-autostart.plist` 呼叫 `~/.local/bin/omniwm-mode boot`（啟動 OmniWM 與背景 helper 後切至 WS 2 `Term` 並自動開啟 Ghostty）。

---

## 4. 快速排查、急救與單一指令還原

```bash
# 單一指令完整還原／修復（複製同步設定、編譯 4 支 Swift binary、LaunchAgent、defaults、重啟 OmniWM）
~/code/dotfiles/macos/provision.sh              # 含 Homebrew 套件檢查與安裝
~/code/dotfiles/macos/provision.sh --skip-brew  # 跳過 Homebrew，快速同步與重編

# 日常雙向設定同步（對應 Ubuntu 的 backup-dotfiles / restore-dotfiles）
backup-dotfiles [--dry-run|--diff]              # $HOME -> dotfiles/macos & private-dotfiles/macos
restore-dotfiles [--dry-run|--diff]             # dotfiles/macos & private-dotfiles/macos -> $HOME

# 檢查所有常駐元件、IPC 與權限狀態
omniwm-mode status
~/.local/bin/vivaldi-fs-host --status           # 應為 trusted=true hidden=false
omniwmctl query shell-widgets | jq '.result.payload.problems'

# 若 Vivaldi UI / Top Bar 狀態卡住，一鍵重置
~/.local/bin/vivaldi-fs-host --reset
omniwmctl shell profile default

# 重啟或暫停 OmniWM 與輔助常駐程式
omniwm-mode restart
omniwm-mode stop
omniwm-mode start
```
