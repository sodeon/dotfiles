--!strict
-- OmniWM v0.9.5 programmatic rules, in-process MRU/auto-return lifecycle, and Left-Cmd Layer keymap
-- All key chords below are emitted by Karabiner-Elements ("OmniWM" profile) for <1ms zero-fork dispatch.

local wm = omniwm
local cmd = wm.cmd

local MOD = "Control+Option+Command+"
local MOD_SHIFT = "Control+Option+Shift+Command+"

--------------------------------------------------------------------------------
-- 1. App Placement & Floating Rules (mirrors ubuntu/.config/hypr/rules.conf)
--------------------------------------------------------------------------------
wm.rule({ bundleId = "com.vivaldi.Vivaldi", assignToWorkspace = "1", layout = "tile", initialContainerPrimarySpan = 1.0 })
wm.rule({ bundleId = "com.google.Chrome", assignToWorkspace = "1", layout = "tile", initialContainerPrimarySpan = 1.0 })

-- Ghostty (normal terminal & Yazi) workspace placement is handled programmatically in
-- window.open / autoLaunchForWorkspace so regular terminals never get pulled into WS 3 (File).

wm.rule({ bundleId = "com.google.antigravity", assignToWorkspace = "4", layout = "tile", initialContainerPrimarySpan = 1.0 })
wm.rule({ bundleId = "com.blackmagic-design.DaVinciResolve", assignToWorkspace = "4", layout = "tile", initialContainerPrimarySpan = 1.0 })
wm.rule({ bundleId = "com.microsoft.VSCode", assignToWorkspace = "4", layout = "tile", initialContainerPrimarySpan = 1.0 })

-- Video / Photo / Media Viewers -> WS 9 (Viewer)
-- Include appNameSubstring = "mpv" because Homebrew CLI mpv has no bundleId.
-- mpv uses layout = "float" so OmniWM never fights mpv's borderless non-native fullscreen or aspect ratio.
wm.rule({ bundleId = "io.mpv", assignToWorkspace = "9", layout = "float" })
wm.rule({ appNameSubstring = "mpv", assignToWorkspace = "9", layout = "float" })
wm.rule({ bundleId = "com.colliderli.iina", assignToWorkspace = "9", layout = "tile", initialContainerPrimarySpan = 1.0 })
wm.rule({ bundleId = "org.videolan.vlc", assignToWorkspace = "9", layout = "tile", initialContainerPrimarySpan = 1.0 })
wm.rule({ bundleId = "com.apple.QuickTimePlayerX", assignToWorkspace = "9", layout = "tile", initialContainerPrimarySpan = 1.0 })
wm.rule({ bundleId = "com.apple.Preview", assignToWorkspace = "9", layout = "tile", initialContainerPrimarySpan = 1.0 })
wm.rule({ bundleId = "info.sioyek.sioyek", assignToWorkspace = "9", layout = "tile", initialContainerPrimarySpan = 1.0 })
wm.rule({ bundleId = "com.interversehq.qView", assignToWorkspace = "9", layout = "tile", initialContainerPrimarySpan = 1.0 })
wm.rule({ bundleId = "com.apple.Photos", assignToWorkspace = "9", layout = "tile", initialContainerPrimarySpan = 1.0 })
wm.rule({ bundleId = "com.adobe.LightroomClassicCC7", assignToWorkspace = "9", layout = "tile", initialContainerPrimarySpan = 1.0 })
wm.rule({ bundleId = "com.adobe.Photoshop", assignToWorkspace = "9", layout = "tile", initialContainerPrimarySpan = 1.0 })
wm.rule({ bundleId = "com.xnview.XnViewMP", assignToWorkspace = "9", layout = "tile", initialContainerPrimarySpan = 1.0 })

-- Utility dialogs float cleanly
wm.rule({ bundleId = "com.apple.systempreferences", layout = "float" })
wm.rule({ bundleId = "com.apple.calculator", layout = "float" })
wm.rule({ bundleId = "com.apple.ActivityMonitor", layout = "float" })
wm.rule({ bundleId = "com.apple.archiveutility", layout = "float" })

--------------------------------------------------------------------------------
-- 2. In-Process MRU Workspace History & Auto-Return on Last Window Close
--    (Zero external daemon process; replaces hypr-watch-window)
--------------------------------------------------------------------------------
local MAX_HISTORY = 20
local wsHistory: { string } = {}
local lastLaunchAt: { [string]: number } = {}
local pendingTermRelaunchUntil: number = 0
local pendingTermTargetWs: string? = nil
local pendingYaziLaunchUntil: number = 0
local pendingCloseOldTermId: string? = nil
local pendingCloseOldTermPid: number? = nil
local lastBarWindowId: string? = nil
local desiredBarBlank: boolean = false
local sioyekImmersiveIds: { [string]: boolean } = {}
local nativeMenuBarOpen: boolean = false
local lastHelperCheckAt: number = -999
local localBin: string? = nil
local WS_READS: { ConfigRead } = { "workspaces", "windows", "workspaceBar", "shell", "focusTarget", "marks", "details" }
local MON_READS: { ConfigRead } = { "monitors", "frames", "details" }
local lastMonGeo: { [string]: string } = {}

local function formatMonitorGeo(m: ConfigMonitorRow): string?
    local f = m.frame
    if not f or f.width <= 0 or f.height <= 0 then
        return nil
    end
    local vf = m.visibleFrame or f
    local nLeft = 0
    local nRight = 0
    if m.hasNotch and m.notch then
        nLeft = math.floor(m.notch.left or 0)
        nRight = math.floor(m.notch.right or 0)
    end
    local mbH = math.floor(m.menuBarHeight or 0)
    return string.format(
        "%d,%d,%d,%d,%d,%d,%d",
        math.floor(f.width),
        math.floor(f.height),
        math.floor(vf.width),
        math.floor(vf.height),
        nLeft,
        nRight,
        mbH
    )
end

local function sanitizeShellKey(s: string): string
    return (string.gsub(s, "[^%w_]", "_"))
end

local function dispatchAction(action: ConfigAction): (boolean, string?)
    local ok, err = pcall(function()
        wm.dispatch(action)
    end)
    if ok then
        return true, nil
    end
    return false, if type(err) == "string" then err else tostring(err)
end

local function dispatchWindowFocus(winId: string): boolean
    local ok = pcall(function()
        wm.dispatch("window", "focus", winId)
    end)
    return ok
end

local function dispatchWindowMove(winId: string, wsName: string): boolean
    local ok = pcall(function()
        wm.dispatch("window", "move-to-workspace", winId, wsName)
    end)
    return ok
end

local function setShellVarIfChanged(key: string, value: string)
    if lastMonGeo[key] == value then
        return
    end
    local ok = pcall(function()
        wm.dispatch("shell", "set", key, value)
    end)
    if ok then
        lastMonGeo[key] = value
    end
end

local function publishMonitorGeometries(monitors: { ConfigMonitorRow }?)
    if not monitors then
        return
    end
    local activeGeo: string? = nil
    local mainGeo: string? = nil
    for _, m in monitors do
        local geo = formatMonitorGeo(m)
        if geo then
            if m.id and m.id ~= "" then
                setShellVarIfChanged("mon_geo_" .. sanitizeShellKey(m.id), geo)
            end
            if m.name and m.name ~= "" then
                setShellVarIfChanged("mon_geo_name_" .. sanitizeShellKey(m.name), geo)
            end
            if m.current then
                activeGeo = geo
            end
            if m.main then
                mainGeo = geo
            end
            if not activeGeo then
                activeGeo = geo
            end
        end
    end
    local chosen = activeGeo or mainGeo
    if chosen then
        setShellVarIfChanged("mon_geo_active", chosen)
    end
end

local function resolveLocalBin(onReady: (() -> ())?)
    wm.launch({ "/usr/bin/printenv", "HOME" }, function(res: ConfigLaunchResult)
        if res.status == "exited" and res.code == 0 and res.stdout then
            local home = string.gsub(res.stdout, "%s+$", "")
            if home ~= "" then
                localBin = home .. "/.local/bin"
                wm.store.set("local_bin", localBin)
                if onReady then
                    onReady()
                end
            end
        end
    end)
end

local function launchHelper(name: string, arg: string?)
    if not localBin then
        local cached = wm.store.get("local_bin")
        if type(cached) == "string" and cached ~= "" then
            localBin = cached
        end
    end
    if localBin then
        local path = localBin .. "/" .. name
        if arg then
            wm.launch({ path, arg })
        else
            wm.launch({ path })
        end
        return
    end
    resolveLocalBin(function()
        if localBin then
            local path = localBin .. "/" .. name
            if arg then
                wm.launch({ path, arg })
            else
                wm.launch({ path })
            end
        end
    end)
end

local function ensureHelpers(force: boolean?)
    local now = os.clock()
    if not force and (now - lastHelperCheckAt) < 30 then
        return
    end
    lastHelperCheckAt = now
    launchHelper("vivaldi-ui-worker", "--ensure")
    launchHelper("trackpad-mru-swipe", "--ensure")
end

local function hasMark(marks: { ConfigMarkRow }?, name: string): boolean
    if not marks then
        return false
    end
    for _, m in marks do
        if m.name == name then
            return true
        end
    end
    return false
end

local function isVivaldiImmersive(w: ConfigWindowRow?, marks: { ConfigMarkRow }?): boolean
    if not w or w.bundleId ~= "com.vivaldi.Vivaldi" then
        return false
    end
    return hasMark(marks, "vivaldi-fs")
end

local function hasMarkForWindow(marks: { ConfigMarkRow }?, name: string, winId: string?): boolean
    if not marks or not winId then
        return false
    end
    for _, m in marks do
        if m.name == name and m.id == winId then
            return true
        end
    end
    return false
end

local function isSioyekImmersive(w: ConfigWindowRow?): boolean
    return w ~= nil and w.bundleId == "info.sioyek.sioyek" and sioyekImmersiveIds[w.id] == true
end

local function isQViewChromeVisible(w: ConfigWindowRow?, marks: { ConfigMarkRow }?): boolean
    if not w or w.bundleId ~= "com.interversehq.qView" then
        return false
    end
    return hasMarkForWindow(marks, "qview-chrome", w.id)
end

local MEDIA_VIEWER_BUNDLES: { [string]: boolean } = {
    ["io.mpv"] = true,
    ["com.colliderli.iina"] = true,
    ["org.videolan.vlc"] = true,
    ["com.apple.QuickTimePlayerX"] = true,
    ["com.apple.Preview"] = true,
    ["com.interversehq.qView"] = true,
    ["com.apple.Photos"] = true,
    ["com.xnview.XnViewMP"] = true,
}

local function isMpvWindow(w: ConfigWindowRow?): boolean
    if not w then
        return false
    end
    if w.bundleId == "io.mpv" then
        return true
    end
    local appName = string.lower(w.app or "")
    if appName == "mpv" or string.find(appName, "mpv", 1, true) ~= nil then
        return true
    end
    local title = string.lower(w.title or "")
    return string.sub(title, -6) == " - mpv"
end

local function isMediaViewerWindow(w: ConfigWindowRow?): boolean
    if not w then
        return false
    end
    if w.bundleId and MEDIA_VIEWER_BUNDLES[w.bundleId] then
        return true
    end
    return isMpvWindow(w)
end

-- Sioyek opens on WS 9 (Viewer) like media viewers, but keeps OmniWM's Top Bar visible
-- so its status bar info (page/chapter/search) renders in the Top Bar while its own
-- titlebar and bottom status bar stay hidden (0px chrome).
local function isWs9FollowWindow(w: ConfigWindowRow?): boolean
    return isMediaViewerWindow(w) or (w ~= nil and w.bundleId == "info.sioyek.sioyek")
end

local function findWindowById(windows: { ConfigWindowRow }?, id: string?): ConfigWindowRow?
    if not windows or not id then
        return nil
    end
    for _, w in windows do
        if w.id == id then
            return w
        end
    end
    return nil
end

local function findFocusedWindow(
    windows: { ConfigWindowRow }?,
    focusTarget: ConfigFocusTarget?
): ConfigWindowRow?
    if focusTarget and focusTarget.id then
        return findWindowById(windows, focusTarget.id)
    end
    return nil
end

local function isWorkspaceBarVisible(wb: ConfigWorkspaceBar?): boolean
    if not wb or not wb.displays or #wb.displays == 0 then
        return true
    end
    for _, d in wb.displays do
        if d.visible then
            return true
        end
    end
    return false
end

-- Switch OmniWM Top Bar between "default" (normal widgets) and "blank" (solid #000000 notch bar
-- with zero widgets, keeping OmniWM's overlappingMenuBar active so macOS native menu bar stays hidden).
local function setTopBarBlank(shell: ConfigShellReport?, wb: ConfigWorkspaceBar?, wantBlank: boolean, forceLaunch: boolean?)
    local barVisible = isWorkspaceBarVisible(wb)
    if not barVisible then
        dispatchAction(cmd.toggleWorkspaceBar())
    end
    if nativeMenuBarOpen or not barVisible then
        nativeMenuBarOpen = false
        launchHelper("vivaldi-fs-host", "--menubar-hide")
    end
    local curProfile = shell and shell.profile or nil
    local targetProfile = if wantBlank then "blank" else "default"
    if not forceLaunch and curProfile == targetProfile then
        desiredBarBlank = wantBlank
        return
    end
    local changed = (desiredBarBlank ~= wantBlank)
    if not forceLaunch and not changed and curProfile == nil then
        return
    end
    desiredBarBlank = wantBlank
    wm.launch({ "/opt/homebrew/bin/omniwmctl", "shell", "profile", targetProfile })
end

local function syncTopBarForWindow(
    w: ConfigWindowRow?,
    shell: ConfigShellReport?,
    wb: ConfigWorkspaceBar?,
    force: boolean,
    marks: { ConfigMarkRow }?
)
    local winId = w and w.id or nil
    local shouldBlank = false
    if w then
        if (isMediaViewerWindow(w) and not isQViewChromeVisible(w, marks)) or isVivaldiImmersive(w, marks) or isSioyekImmersive(w) then
            shouldBlank = true
        elseif w.fullscreen == "native" or w.layoutReason == "native-fullscreen" then
            shouldBlank = true
        end
    end

    if shouldBlank then
        if force or winId ~= lastBarWindowId or not nativeMenuBarOpen then
            lastBarWindowId = winId
            setTopBarBlank(shell, wb, true)
        end
    elseif force or winId ~= lastBarWindowId then
        lastBarWindowId = winId
        setTopBarBlank(shell, wb, false)
    end
end

local function recordWorkspace(wsName: string?)
    if not wsName or wsName == "" then
        return
    end
    if wsHistory[1] == wsName then
        return
    end
    local nextHist: { string } = { wsName }
    for _, existing in wsHistory do
        if existing ~= wsName then
            table.insert(nextHist, existing)
            if #nextHist >= MAX_HISTORY then
                break
            end
        end
    end
    wsHistory = nextHist
end

local function findWorkspace(workspaces: { ConfigWorkspaceRow }?, targetName: string): ConfigWorkspaceRow?
    if not workspaces then
        return nil
    end
    for _, ws in workspaces do
        if ws.name == targetName or ws.id == targetName or ws.displayName == targetName then
            return ws
        end
    end
    return nil
end

local function windowBelongsToWorkspace(
    w: ConfigWindowRow,
    wsName: string,
    ws: ConfigWorkspaceRow?
): boolean
    if w.scratchpad then
        return false
    end
    if w.workspace == wsName then
        return true
    end
    if ws then
        if w.workspace == ws.id or w.workspace == ws.name or (ws.displayName and w.workspace == ws.displayName) then
            return true
        end
    end
    return false
end

local function countWindowsOnWorkspace(
    wsName: string,
    workspaces: { ConfigWorkspaceRow }?,
    windows: { ConfigWindowRow }?
): number
    local ws = findWorkspace(workspaces, wsName)
    local countFromWindows = 0
    if windows then
        for _, w in windows do
            if windowBelongsToWorkspace(w, wsName, ws) then
                countFromWindows += 1
            end
        end
    end

    local countFromMeta = 0
    if ws and ws.windowCounts then
        countFromMeta = (ws.windowCounts.tiled or 0) + (ws.windowCounts.floating or 0)
    end

    return if countFromWindows > countFromMeta then countFromWindows else countFromMeta
end

local function isYaziWindow(w: ConfigWindowRow): boolean
    if w.bundleId ~= "com.mitchellh.ghostty" then
        return false
    end
    local title = w.title or ""
    return string.sub(title, 1, 5) == "Yazi:"
end

local function findExistingAppWindowForWorkspace(
    wsNum: string,
    windows: { ConfigWindowRow }?
): ConfigWindowRow?
    if not windows then
        return nil
    end
    for _, w in windows do
        if not w.scratchpad then
            if wsNum == "1" and (w.bundleId == "com.vivaldi.Vivaldi" or w.bundleId == "com.google.Chrome") then
                return w
            elseif wsNum == "2" and w.bundleId == "com.mitchellh.ghostty" and not isYaziWindow(w) then
                return w
            elseif wsNum == "3" and isYaziWindow(w) then
                return w
            elseif wsNum == "4" and w.bundleId == "com.google.antigravity" then
                return w
            end
        end
    end
    return nil
end

local function findFocusedWorkspace(workspaces: { ConfigWorkspaceRow }?): ConfigWorkspaceRow?
    if not workspaces then
        return nil
    end
    for _, ws in workspaces do
        if ws.focused or ws.current then
            return ws
        end
    end
    return nil
end

local function findPrevNonEmptyWorkspace(
    curName: string?,
    workspaces: { ConfigWorkspaceRow }?,
    windows: { ConfigWindowRow }?
): string?
    if not workspaces then
        return nil
    end
    local nonEmpty: { [string]: boolean } = {}
    for _, ws in workspaces do
        if countWindowsOnWorkspace(ws.name, workspaces, windows) > 0 then
            nonEmpty[ws.name] = true
        end
    end

    for _, candidate in wsHistory do
        if candidate ~= curName and nonEmpty[candidate] then
            return candidate
        end
    end

    for _, ws in workspaces do
        if ws.name ~= curName and nonEmpty[ws.name] then
            return ws.name
        end
    end

    return nil
end

wm.on("workspace.active", function(e: ConfigWorkspaceEvent)
    recordWorkspace(e.name)
    local focused = findFocusedWindow(e.windows, e.focusTarget)
    if focused and e.name and focused.workspace == e.name then
        syncTopBarForWindow(focused, e.shell, e.workspaceBar, false, e.marks)
    elseif e.name and countWindowsOnWorkspace(e.name, e.workspaces, e.windows) == 0 then
        if e.name == "9" then
            lastBarWindowId = nil
            desiredBarBlank = true
            if not (e.shell and e.shell.profile == "blank") then
                setTopBarBlank(e.shell, e.workspaceBar, true)
            end
        else
            syncTopBarForWindow(nil, e.shell, e.workspaceBar, true, e.marks)
        end
    end
end, { reads = WS_READS })

wm.timer({ afterSeconds = 1 }, function(ctx: ConfigContext)
    publishMonitorGeometries(ctx.monitors)
    resolveLocalBin(function()
        ensureHelpers(true)
    end)
end, { reads = MON_READS })

wm.on("config.reloaded", function(e: ConfigReloadEvent)
    lastMonGeo = {}
    publishMonitorGeometries(e.monitors)
    resolveLocalBin(nil)
end, { reads = MON_READS })

wm.on("monitor.added", function(e: ConfigMonitorEdge)
    publishMonitorGeometries(e.monitors)
end, { reads = MON_READS })

wm.on("monitor.removed", function(e: ConfigMonitorEdge)
    publishMonitorGeometries(e.monitors)
end, { reads = MON_READS })

wm.on("monitor.layout_changed", function(e: ConfigMonitorEdge)
    publishMonitorGeometries(e.monitors)
end, { reads = MON_READS })

wm.on("monitor.focused", function(e: ConfigMonitorEvent)
    publishMonitorGeometries(e.monitors)
end, { reads = MON_READS })

wm.on("window.active", function(e: ConfigWindowEvent)
    ensureHelpers(false)
    local w = findWindowById(e.windows, e.id) or findFocusedWindow(e.windows, e.focusTarget)
    syncTopBarForWindow(w, e.shell, e.workspaceBar, false, e.marks)
end, { reads = WS_READS })

wm.on("window.fullscreen", function(e: ConfigWindowFullscreen)
    local w = findWindowById(e.windows, e.id) or findFocusedWindow(e.windows, e.focusTarget)
    if (w and w.bundleId == "com.vivaldi.Vivaldi") or e.bundleId == "com.vivaldi.Vivaldi" then
        launchHelper("vivaldi-fs-host", "--invalidate")
    end
    lastBarWindowId = e.id
    if e.fullscreen then
        setTopBarBlank(e.shell, e.workspaceBar, true, false)
    else
        local keepBlank = (isMediaViewerWindow(w) and not isQViewChromeVisible(w, e.marks)) or isVivaldiImmersive(w, e.marks) or isSioyekImmersive(w)
        setTopBarBlank(e.shell, e.workspaceBar, keepBlank, true)
    end
end, { reads = WS_READS })

local function countWindowsForPid(windows: { ConfigWindowRow }?, pid: number?): number
    if not windows or not pid then
        return 0
    end
    local n = 0
    for _, w in windows do
        if w.pid == pid then
            n += 1
        end
    end
    return n
end

-- Borderless Ghostty (window-decoration = none) has no AXCloseButton, so OmniWM's
-- AX window close fails on it. When the Ghostty PID owns only this single window
-- (standard for `open -na Ghostty`), SIGTERM closes it cleanly without AXCloseButton.
local function closeGhosttySafely(winId: string?, pid: number?, windows: { ConfigWindowRow }?)
    if pid and countWindowsForPid(windows, pid) <= 1 then
        wm.launch({ "/bin/kill", "-TERM", tostring(pid) })
        return
    end
    if winId then
        pcall(function()
            wm.dispatch("window", "close", winId)
        end)
    end
end

-- Auto-route & follow media viewers (mpv / Preview / Photos / QuickTime) to WS 9 (Viewer) + pitch-black Top Bar,
-- and pin newly launched Ghostty windows (Left Cmd+Return, WS 2 Term relaunch, WS 3 Yazi) to their target WS.
wm.on("window.open", function(e: ConfigWindowEdge)
    local w = findWindowById(e.windows, e.id)
    local isGhostty = (w and w.bundleId == "com.mitchellh.ghostty") or e.bundleId == "com.mitchellh.ghostty"
    if isGhostty and (os.clock() <= pendingYaziLaunchUntil or (w and isYaziWindow(w))) then
        pendingYaziLaunchUntil = 0
        if not w or w.workspace ~= "3" then
            dispatchWindowMove(e.id, "3")
        end
        dispatchAction(cmd.switchWorkspace("3"))
        dispatchWindowFocus(e.id)
        return
    end
    if isGhostty and not (w and isYaziWindow(w)) and os.clock() <= pendingTermRelaunchUntil then
        local targetWs = pendingTermTargetWs or "2"
        pendingTermRelaunchUntil = 0
        pendingTermTargetWs = nil
        local oldId = pendingCloseOldTermId
        local oldPid = pendingCloseOldTermPid
        pendingCloseOldTermId = nil
        pendingCloseOldTermPid = nil
        if not w or w.workspace ~= targetWs then
            dispatchWindowMove(e.id, targetWs)
        end
        dispatchAction(cmd.switchWorkspace(targetWs))
        dispatchWindowFocus(e.id)
        if oldId and oldId ~= e.id then
            closeGhosttySafely(oldId, oldPid, e.windows)
        end
        return
    end
    if not isWs9FollowWindow(w) then
        return
    end
    local cur = findFocusedWorkspace(e.workspaces)
    if cur and cur.name ~= "9" then
        recordWorkspace(cur.name)
    end
    if w and w.workspace ~= "9" then
        dispatchWindowMove(e.id, "9")
    end
    dispatchAction(cmd.switchWorkspace("9"))
    dispatchWindowFocus(e.id)
    lastBarWindowId = e.id
    setTopBarBlank(e.shell, e.workspaceBar, isMediaViewerWindow(w) and not isQViewChromeVisible(w, e.marks))
end, { reads = WS_READS })

local function autoLaunchForWorkspace(wsNum: string, cooldownSeconds: number?): boolean
    local now = os.clock()
    local cooldown = cooldownSeconds or 2.5
    if lastLaunchAt[wsNum] and (now - lastLaunchAt[wsNum]) < cooldown then
        return false
    end
    lastLaunchAt[wsNum] = now

    if wsNum == "1" then
        wm.openApp("com.vivaldi.Vivaldi")
    elseif wsNum == "2" then
        pendingYaziLaunchUntil = 0
        pendingTermTargetWs = "2"
        pendingTermRelaunchUntil = os.clock() + 3.0
        wm.launch({ "/usr/bin/open", "-na", "Ghostty" })
    elseif wsNum == "3" then
        pendingTermRelaunchUntil = 0
        pendingTermTargetWs = nil
        pendingCloseOldTermId = nil
        pendingCloseOldTermPid = nil
        pendingYaziLaunchUntil = os.clock() + 3.0
        wm.launch({ "/usr/bin/open", "-na", "Ghostty", "--args", "-e", "/opt/homebrew/bin/yazi" })
    elseif wsNum == "4" then
        wm.openApp("com.google.antigravity")
    end
    return true
end

-- Auto-relaunch Ghostty when closing the last window on WS 2 (Term), matching Linux hypr-watch-window;
-- on all other workspaces, jump back to previous non-empty workspace (falling back to WS 2).
wm.on("window.close", function(e: ConfigWindowEdge)
    if e.id then
        sioyekImmersiveIds[e.id] = nil
    end
    if pendingCloseOldTermId == e.id then
        pendingCloseOldTermId = nil
        pendingCloseOldTermPid = nil
    end
    if e.bundleId == "com.vivaldi.Vivaldi" then
        local closedHadFsMark = false
        if e.marks then
            for _, m in e.marks do
                if m.name == "vivaldi-fs" and m.id == e.id then
                    closedHadFsMark = true
                    break
                end
            end
        end
        local remainingVivaldi = 0
        if e.windows then
            for _, w in e.windows do
                if w.bundleId == "com.vivaldi.Vivaldi" and w.id ~= e.id then
                    remainingVivaldi += 1
                end
            end
        end
        if closedHadFsMark or remainingVivaldi == 0 then
            launchHelper("vivaldi-fs-host", "--reset")
        end
    end
    local cur = findFocusedWorkspace(e.workspaces)
    local closedWs = e.workspaceName or (cur and cur.name) or nil
    if not closedWs then
        return
    end
    -- Always keep WS 2 (Term) alive if its last window closed, even when macOS shifted focus
    -- to another app/workspace before window.close fired (e.g. Right Cmd+W or process exit).
    if closedWs == "2" then
        if countWindowsOnWorkspace("2", e.workspaces, e.windows) == 0 then
            autoLaunchForWorkspace("2", 0.5)
            dispatchAction(cmd.switchWorkspace("2"))
        end
        return
    end
    if not cur or closedWs ~= cur.name then
        return
    end
    if countWindowsOnWorkspace(cur.name, e.workspaces, e.windows) == 0 then
        local target = findPrevNonEmptyWorkspace(cur.name, e.workspaces, e.windows)
        if target then
            dispatchAction(cmd.switchWorkspace(target))
        else
            dispatchAction(cmd.switchWorkspace("2"))
            autoLaunchForWorkspace("2", 0.5)
        end
    end
end, { reads = WS_READS })

--------------------------------------------------------------------------------
-- 3. Smart Workspace Switching (Never duplicates already-open WS 1-4 apps)
--------------------------------------------------------------------------------

-- MRU previous non-empty workspace (shared by Left Command tap, 3-finger horizontal swipe,
-- and pressing current WS again; Left Cmd + '-' is released back to native apps)
local function switchPrevNonEmpty(ctx: ConfigContext)
    local cur = findFocusedWorkspace(ctx.workspaces)
    local curName = cur and cur.name or nil
    if curName then
        recordWorkspace(curName)
    end
    local target = findPrevNonEmptyWorkspace(curName, ctx.workspaces, ctx.windows)
    if target then
        dispatchAction(cmd.switchWorkspace(target))
    else
        dispatchAction(cmd.switchWorkspace("back-and-forth"))
    end
end

for i = 1, 9 do
    local wsNum = tostring(i)

    -- Left Cmd + 1..9 -> switch workspace (pressing current WS again triggers MRU back-and-forth)
    wm.keymap.set(MOD .. wsNum, function(ctx: ConfigContext)
        local cur = findFocusedWorkspace(ctx.workspaces)
        if cur and cur.name == wsNum then
            switchPrevNonEmpty(ctx)
            return
        end
        if cur then
            recordWorkspace(cur.name)
        end
        dispatchAction(cmd.switchWorkspace(wsNum))
        if countWindowsOnWorkspace(wsNum, ctx.workspaces, ctx.windows) == 0 then
            local existing = findExistingAppWindowForWorkspace(wsNum, ctx.windows)
            if existing then
                if dispatchWindowMove(existing.id, wsNum) then
                    dispatchWindowFocus(existing.id)
                end
            else
                autoLaunchForWorkspace(wsNum)
            end
        end
    end, { reads = WS_READS, label = "Workspace " .. wsNum })

    -- Left Cmd + Shift + 1..9 -> move focused window to workspace and follow it (matches Linux movetoworkspace)
    wm.keymap.set(MOD_SHIFT .. wsNum, function(ctx: ConfigContext)
        local cur = findFocusedWorkspace(ctx.workspaces)
        if cur and cur.name == wsNum then
            return
        end
        local focused = findFocusedWindow(ctx.windows, ctx.focusTarget)
        if not focused then
            return
        end
        if cur then
            recordWorkspace(cur.name)
        end
        if dispatchWindowMove(focused.id, wsNum) then
            dispatchAction(cmd.switchWorkspace(wsNum))
            dispatchWindowFocus(focused.id)
        end
    end, { reads = WS_READS, label = "Move to Workspace " .. wsNum })
end

-- Invoked by Left Command tap (to_if_alone in Karabiner); Left Cmd + '-' passes through to apps
wm.keymap.set(MOD .. "Minus", switchPrevNonEmpty, { reads = WS_READS, label = "Previous Non-Empty Workspace" })

--------------------------------------------------------------------------------
-- 4. Focus, Move, Layout, Fullscreen, Overview, Quake & Scratchpad
--------------------------------------------------------------------------------
-- Focus (Left Cmd + h/j/k/l; Ghostty/MacVim send Left Option+hjkl to Vim/tmux first)
-- In Niri 100%-wide stacked workspaces (single-window columns), j/k cycle next/prev window
-- just like h/l; in Dwindle or multi-window Niri columns, j/k navigate vertically as usual.
-- Fallback when cmd.focus(...) fails with staleWindowId (e.g. Vivaldi transient/closed window
-- or OmniWM UI temporarily taking focus): cycle directly across live tiled windows on the workspace.
local function focusNextWindowOnWorkspace(
    cur: ConfigWorkspaceRow,
    focused: ConfigWindowRow?,
    windows: { ConfigWindowRow }?,
    step: number
): boolean
    if not windows then
        return false
    end
    local candidates: { ConfigWindowRow } = {}
    for _, w in windows do
        if windowBelongsToWorkspace(w, cur.name, cur) and not w.floating and not w.minimized and not w.appHidden then
            table.insert(candidates, w)
        end
    end
    local n = #candidates
    if n == 0 then
        return false
    end
    table.sort(candidates, function(a: ConfigWindowRow, b: ConfigWindowRow): boolean
        local ca = a.column or 0
        local cb = b.column or 0
        if ca ~= cb then
            return ca < cb
        end
        local pa = a.columnPosition or 0
        local pb = b.columnPosition or 0
        if pa ~= pb then
            return pa < pb
        end
        return a.id < b.id
    end)

    local startIdx = 0
    if focused then
        for i, w in candidates do
            if w.id == focused.id then
                startIdx = i
                break
            end
        end
    end

    if startIdx == 0 then
        for i = 1, n do
            if dispatchWindowFocus(candidates[i].id) then
                return true
            end
        end
        return false
    end

    if n <= 1 then
        return false
    end

    for offset = 1, n - 1 do
        local idx = ((startIdx - 1 + step * offset) % n) + 1
        if dispatchWindowFocus(candidates[idx].id) then
            return true
        end
    end
    return false
end

local function focusVerticalOrStacked(ctx: ConfigContext, dir: "up" | "down")
    local cur = findFocusedWorkspace(ctx.workspaces)
    local focused = findFocusedWindow(ctx.windows, ctx.focusTarget)
    local step = if dir == "down" then 1 else -1
    if cur and cur.layout == "niri" then
        local colSize = 1
        if focused then
            if focused.columnSize and focused.columnSize > 1 then
                colSize = focused.columnSize
            elseif focused.column and ctx.windows then
                local count = 0
                for _, w in ctx.windows do
                    if not w.scratchpad and w.workspace == focused.workspace and w.column == focused.column then
                        count += 1
                    end
                end
                colSize = count
            end
        end
        if colSize <= 1 then
            local horizDir: "left" | "right" = if dir == "down" then "right" else "left"
            local ok = dispatchAction(cmd.focus(horizDir))
            if not ok then
                focusNextWindowOnWorkspace(cur, focused, ctx.windows, step)
            end
            return
        end
    end
    local ok, err = dispatchAction(cmd.focus(dir))
    if not ok and cur and err and string.find(err, "staleWindowId", 1, true) ~= nil then
        focusNextWindowOnWorkspace(cur, focused, ctx.windows, step)
    end
end

wm.keymap.set(MOD .. "H", cmd.focus("left"), { label = "Focus Left" })
wm.keymap.set(MOD .. "J", function(ctx: ConfigContext)
    focusVerticalOrStacked(ctx, "down")
end, { reads = { "workspaces", "windows", "focusTarget", "details" }, label = "Focus Down / Stacked Next" })
wm.keymap.set(MOD .. "K", function(ctx: ConfigContext)
    focusVerticalOrStacked(ctx, "up")
end, { reads = { "workspaces", "windows", "focusTarget", "details" }, label = "Focus Up / Stacked Prev" })
wm.keymap.set(MOD .. "L", cmd.focus("right"), { label = "Focus Right" })

-- Move/swap window tile or column (Left Cmd + Shift + h/j/k/l; uses moveColumn so Dwindle swaps
-- tiles and Niri reorders columns instead of joining/consuming windows into one stacked group)
wm.keymap.set(MOD_SHIFT .. "H", cmd.moveColumn("left"), { label = "Move Tile/Column Left" })
wm.keymap.set(MOD_SHIFT .. "J", cmd.moveColumn("down"), { label = "Move Tile/Column Down" })
wm.keymap.set(MOD_SHIFT .. "K", cmd.moveColumn("up"), { label = "Move Tile/Column Up" })
wm.keymap.set(MOD_SHIFT .. "L", cmd.moveColumn("right"), { label = "Move Tile/Column Right" })

-- Cycle windows within active workspace (Left Cmd + d / Shift + d)
wm.keymap.set(MOD .. "D", cmd.focus("right"), { label = "Cycle Window Next" })
wm.keymap.set(MOD_SHIFT .. "D", cmd.focus("left"), { label = "Cycle Window Prev" })

-- Toggle Stacked (Niri 100%) <-> Split (Dwindle) via Left Cmd + s (mirrors Linux Alt+s toggleStack),
-- Left Cmd + a: toggle horizontal/vertical split in Dwindle, or exit Stacked (Niri) back to Split (Dwindle)
wm.keymap.set(MOD .. "S", cmd.toggleWorkspaceLayout(), { label = "Toggle Stacked (Niri) / Split (Dwindle)" })
wm.keymap.set(MOD .. "A", function(ctx: ConfigContext)
    local cur = findFocusedWorkspace(ctx.workspaces)
    if cur and cur.layout == "dwindle" then
        dispatchAction(cmd.toggleSplit())
    else
        dispatchAction(cmd.expandContainerToAvailablePrimarySpan())
        dispatchAction(cmd.setWorkspaceLayout("dwindle"))
    end
end, { reads = { "workspaces", "details" }, label = "Toggle Split (Dwindle) / Exit Stacked to Split" })
-- Released Left Cmd + '=' back to native apps (Zoom In)
-- wm.keymap.set(MOD .. "Equal", cmd.toggleContainerFullPrimarySpan(), { label = "Toggle Full Width" })

-- Width & Height Resize (Left Cmd + Ctrl + h/j/k/l mapped via [Shift+]LeftBracket / RightBracket for clean repeat)
wm.keymap.set(MOD .. "LeftBracket", cmd.resize("horizontal", "shrink"), { repeatWhileHeld = true, label = "Shrink Width" })
wm.keymap.set(MOD .. "RightBracket", cmd.resize("horizontal", "grow"), { repeatWhileHeld = true, label = "Grow Width" })
wm.keymap.set(MOD_SHIFT .. "LeftBracket", cmd.resize("vertical", "shrink"), { repeatWhileHeld = true, label = "Shrink Height" })
wm.keymap.set(MOD_SHIFT .. "RightBracket", cmd.resize("vertical", "grow"), { repeatWhileHeld = true, label = "Grow Height" })

-- Left Cmd + f -> for Sioyek, stay in OmniWM workspace and toggle pitch-black blank Top Bar
-- (instant 0ms immersion without macOS Fullscreen Space animation); for all other apps, toggle
-- macOS native Fullscreen Space via direct AXFullScreen.
wm.keymap.set(MOD .. "F", function(ctx: ConfigContext)
    local focused = findFocusedWindow(ctx.windows, ctx.focusTarget)
    if focused and focused.bundleId == "info.sioyek.sioyek" then
        local wantBlank = not (sioyekImmersiveIds[focused.id] == true)
        if wantBlank then
            sioyekImmersiveIds[focused.id] = true
            if focused.fullscreen ~= "omniwm" then
                dispatchAction(cmd.toggleFullscreen())
            end
        else
            sioyekImmersiveIds[focused.id] = nil
            if focused.fullscreen == "omniwm" then
                dispatchAction(cmd.toggleFullscreen())
            end
        end
        lastBarWindowId = focused.id
        setTopBarBlank(ctx.shell, ctx.workspaceBar, wantBlank, true)
        return
    end
    launchHelper("vivaldi-fs-host", "--to-native-fs")
end, { reads = WS_READS, label = "Toggle Fullscreen (Sioyek: Blank Top Bar / Others: Native FS)" })
wm.keymap.set(MOD_SHIFT .. "Space", cmd.toggleFocusedWindowFloating(), { label = "Toggle Floating" })
wm.keymap.set(MOD .. "Space", cmd.toggleFloatingFocus(), { label = "Toggle Floating Focus" })
wm.keymap.set(MOD .. "Grave", function(ctx: ConfigContext)
    local cur = findFocusedWorkspace(ctx.workspaces)
    local focused = findFocusedWindow(ctx.windows, ctx.focusTarget)
    if focused and focused.bundleId == "com.mitchellh.ghostty" then
        if cur and cur.name == "2" and not isYaziWindow(focused)
            and countWindowsOnWorkspace("2", ctx.workspaces, ctx.windows) <= 1 then
            if autoLaunchForWorkspace("2", 0.5) then
                pendingCloseOldTermId = focused.id
                pendingCloseOldTermPid = focused.pid
            end
            return
        end
        closeGhosttySafely(focused.id, focused.pid, ctx.windows)
        return
    end
    if focused and (focused.bundleId == "info.sioyek.sioyek" or focused.bundleId == "com.interversehq.qView") then
        closeGhosttySafely(focused.id, focused.pid, ctx.windows)
        return
    end
    dispatchAction(cmd.closeFocusedWindow())
end, { reads = WS_READS, label = "Close Focused Window" })

-- New Ghostty Terminal (Left Cmd + Return) — always lands on the currently focused workspace
wm.keymap.set(MOD .. "Return", function(ctx: ConfigContext)
    local cur = findFocusedWorkspace(ctx.workspaces)
    pendingYaziLaunchUntil = 0
    pendingCloseOldTermId = nil
    pendingCloseOldTermPid = nil
    pendingTermTargetWs = if cur and cur.name ~= "" then cur.name else "2"
    pendingTermRelaunchUntil = os.clock() + 3.0
    wm.launch({ "/usr/bin/open", "-na", "Ghostty" })
end, { reads = { "workspaces", "details" }, label = "New Ghostty Terminal" })

-- Overview (Left Cmd + o), Quake Terminal (Left Cmd + n), Scratchpad Slot 1 (Left Cmd + / & Shift + /)
wm.keymap.set(MOD .. "O", cmd.toggleOverview(), { label = "Toggle Overview" })
wm.keymap.set(MOD .. "N", cmd.toggleQuakeTerminal(), { label = "Toggle Quake Terminal" })
wm.keymap.set(MOD .. "Slash", cmd.scratchpad("toggle", 1), { label = "Toggle Scratchpad 1" })
wm.keymap.set(MOD_SHIFT .. "Slash", cmd.scratchpad("assign", 1), { label = "Assign to Scratchpad 1" })

-- Native macOS Menu Bar access:
--   Left Cmd + m         -> swap OmniWM Top Bar <-> macOS native Menu Bar (toggles _HIHideMenuBar)
--   Left Cmd + Shift + m -> popup current app's macOS menu bar at cursor (Menu Anywhere)
--   (Previously Left Cmd + m -> Search App Menus; commented out below in case we bring it back,
--    and Left Cmd + b is released back to native Cmd+B in apps.)
-- wm.keymap.set(MOD .. "M", cmd.openCommandPalette("menu"), { label = "Search App Menus" })
wm.keymap.set(MOD_SHIFT .. "M", cmd.openMenuAnywhere(), { label = "Open Menu Anywhere" })
wm.keymap.set(MOD .. "M", function(ctx: ConfigContext)
    local w = findFocusedWindow(ctx.windows, ctx.focusTarget)
    lastBarWindowId = w and w.id or nil
    local barVisible = isWorkspaceBarVisible(ctx.workspaceBar)
    if barVisible then
        nativeMenuBarOpen = true
        dispatchAction(cmd.toggleWorkspaceBar())
        launchHelper("vivaldi-fs-host", "--menubar-show")
    else
        nativeMenuBarOpen = false
        dispatchAction(cmd.toggleWorkspaceBar())
        launchHelper("vivaldi-fs-host", "--menubar-hide")
    end
end, { reads = WS_READS, label = "Toggle OmniWM Top Bar / Reveal macOS Menu Bar" })

-- Exported Flex commands for OmniShell widgets (work reliably even with Always Hide native menu bar)
wm.command("clear-all-notifications", function()
    launchHelper("vivaldi-fs-host", "--clear-notifications")
end, { fromWidgets = true })
wm.command("open-native-notifications", function()
    launchHelper("vivaldi-fs-host", "--toggle-notifications")
end, { fromWidgets = true })
