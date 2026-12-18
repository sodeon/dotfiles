import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import IOKit

// Ultra-low-latency Accessibility & Telemetry helper worker spawned by OmniWM.app (inherits OmniWM's AX TCC grant).
// Responsibilities:
//   1. Vivaldi View > Hide/Show UI + OmniWM blank/default bar toggle (YouTube windowed fullscreen)
//   2. Global Left Cmd + f native macOS Fullscreen Space toggle (direct AXFullScreen write)
//   3. Notification Center Clear All / Native toggle (works with Always Hide native menu bar)
//   4. Trackpad 3-finger horizontal swipe -> Ctrl+Opt+Cmd+Minus (identical non-empty MRU path to Left Cmd tap)
//   5. On-demand Apple Silicon IOReport CPU/GPU frequency, power & frequency-normalized utilization
//      (runs ONLY while 3-finger Dashboard is open; auto-stops on close for 0.0% idle CPU)
// Blocks in kernel accept() at 0.0% idle CPU, ~9 MB RAM, 0 GPU.

let sockPath = "/tmp/vivaldi_ui.sock"
let pidPath = "/tmp/vivaldi_ui.pid"
let ensureMode = CommandLine.arguments.contains("--ensure")

// Handle singleton: in --ensure mode, exit immediately if an existing worker is already alive & listening.
if let oldStr = try? String(contentsOfFile: pidPath, encoding: .utf8),
   let oldPid = Int32(oldStr.trimmingCharacters(in: .whitespacesAndNewlines)),
   oldPid > 1 && oldPid != getpid() {
    if ensureMode && kill(oldPid, 0) == 0 && access(sockPath, F_OK) == 0 {
        exit(0)
    }
    kill(oldPid, SIGTERM)
    usleep(50_000)
}
try? "\(getpid())".write(toFile: pidPath, atomically: true, encoding: .utf8)

let bgQueue = DispatchQueue.global(qos: .userInteractive)
let notifQueue = DispatchQueue(label: "com.andy.vivaldi-ui-worker.notifications")
let perfQueue = DispatchQueue(label: "com.andy.vivaldi-ui-worker.ioreport")

func runOmni(_ args: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/omniwmctl")
    p.arguments = args
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try? p.run()
    p.waitUntilExit()
}

func postVirtualKey(_ keyCode: CGKeyCode) {
    if let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
       let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) {
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}

final class VivaldiAXController {
    var cachedPid: pid_t = 0
    var cachedToggleItem: AXUIElement?
    var uiHidden = false
    var lastFsSummary = "none"

    // Live, RunLoop-independent frontmost application lookup.
    // NSWorkspace.shared.frontmostApplication caches on the main RunLoop and goes permanently stale
    // inside a headless accept()-blocking daemon. CGWindowListCopyWindowInfo + kAXFrontmostAttribute
    // queries WindowServer/AX synchronously on every call (works in both OmniWM WS and Native FS Spaces).
    func liveFrontmostApp() -> (pid: pid_t, bundleId: String)? {
        let selfPid = getpid()
        var candidates: [(pid: pid_t, bundleId: String, onScreen: Bool)] = []
        var seen = Set<pid_t>()

        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for w in list {
                guard let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                      let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                      pid > 0, pid != selfPid, !seen.contains(pid) else {
                    continue
                }
                let bid = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
                if bid == "com.barut.OmniWM" || bid == "com.apple.dock" || bid == "com.apple.WindowManager" {
                    continue
                }
                seen.insert(pid)
                var onScreen = true
                if let b = w[kCGWindowBounds as String] as? [String: Any],
                   let bw = b["Width"] as? Double, let bh = b["Height"] as? Double {
                    onScreen = (bw > 50 && bh > 50)
                }
                candidates.append((pid: pid, bundleId: bid, onScreen: onScreen))
            }
        }

        for c in candidates {
            let axApp = AXUIElementCreateApplication(c.pid)
            var fmRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(axApp, kAXFrontmostAttribute as CFString, &fmRef) == .success,
               (fmRef as? Bool) == true {
                return (c.pid, c.bundleId)
            }
        }

        if let firstVisible = candidates.first(where: { $0.onScreen }) ?? candidates.first {
            return (firstVisible.pid, firstVisible.bundleId)
        }
        return nil
    }

    private func pressFullscreenMenuItem(_ axApp: AXUIElement) -> Bool {
        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let menuBar = menuBarRef else {
            return false
        }
        var barChildrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(menuBar as! AXUIElement, kAXChildrenAttribute as CFString, &barChildrenRef)
        let targetMenus: Set<String> = ["View", "Window", "顯示方式", "視窗"]
        let matchTitles: Set<String> = [
            "enter full screen", "exit full screen", "toggle full screen",
            "進入全螢幕", "結束全螢幕", "切換全螢幕"
        ]
        for barItem in (barChildrenRef as? [AXUIElement]) ?? [] {
            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(barItem, kAXTitleAttribute as CFString, &titleRef)
            guard let barTitle = titleRef as? String, targetMenus.contains(barTitle) else { continue }
            var subRef: CFTypeRef?
            AXUIElementCopyAttributeValue(barItem, kAXChildrenAttribute as CFString, &subRef)
            guard let menu = (subRef as? [AXUIElement])?.first else { continue }
            var itemsRef: CFTypeRef?
            AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &itemsRef)
            for mi in (itemsRef as? [AXUIElement]) ?? [] {
                var miTitleRef: CFTypeRef?
                AXUIElementCopyAttributeValue(mi, kAXTitleAttribute as CFString, &miTitleRef)
                guard let t = (miTitleRef as? String)?.lowercased(), matchTitles.contains(t) else { continue }
                var enRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(mi, kAXEnabledAttribute as CFString, &enRef) == .success,
                   (enRef as? Bool) == false {
                    continue
                }
                if AXUIElementPerformAction(mi, kAXPressAction as CFString) == .success {
                    return true
                }
            }
        }
        return false
    }

    func invalidateCache() {
        cachedPid = 0
        cachedToggleItem = nil
    }

    func isVivaldiNativeFullscreen() -> Bool {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.vivaldi.Vivaldi").first else {
            return false
        }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let win = winRef else {
            return false
        }
        var fsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(win as! AXUIElement, "AXFullScreen" as CFString, &fsRef) == .success,
           let isFs = fsRef as? Bool {
            return isFs
        }
        return false
    }

    func findToggleMenuItem() -> AXUIElement? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.vivaldi.Vivaldi").first else {
            invalidateCache()
            return nil
        }
        let pid = app.processIdentifier
        if pid == cachedPid, let item = cachedToggleItem {
            // Verify cached AX handle is still alive (native fullscreen transitions can rebuild NSMenu)
            var checkRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &checkRef) == .success {
                return item
            }
            invalidateCache()
        }

        let axApp = AXUIElementCreateApplication(pid)
        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let menuBar = menuBarRef else {
            return nil
        }

        var barChildrenRef: CFTypeRef?
        AXUIElementCopyAttributeValue(menuBar as! AXUIElement, kAXChildrenAttribute as CFString, &barChildrenRef)
        let barItems = (barChildrenRef as? [AXUIElement]) ?? []

        for barItem in barItems {
            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(barItem, kAXTitleAttribute as CFString, &titleRef)
            if (titleRef as? String) != "View" {
                continue
            }
            var subRef: CFTypeRef?
            AXUIElementCopyAttributeValue(barItem, kAXChildrenAttribute as CFString, &subRef)
            guard let menu = (subRef as? [AXUIElement])?.first else { continue }
            var itemsRef: CFTypeRef?
            AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &itemsRef)
            for mi in (itemsRef as? [AXUIElement]) ?? [] {
                var miTitleRef: CFTypeRef?
                AXUIElementCopyAttributeValue(mi, kAXTitleAttribute as CFString, &miTitleRef)
                if let t = miTitleRef as? String, (t == "Hide UI" || t == "Show UI") {
                    cachedPid = pid
                    cachedToggleItem = mi
                    return mi
                }
            }
        }
        return nil
    }

    func queryToggleMenuTitle() -> String? {
        guard let item = findToggleMenuItem() else { return nil }
        var titleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &titleRef) == .success,
           let t = titleRef as? String {
            return t
        }
        invalidateCache()
        guard let fresh = findToggleMenuItem() else { return nil }
        if AXUIElementCopyAttributeValue(fresh, kAXTitleAttribute as CFString, &titleRef) == .success,
           let t = titleRef as? String {
            return t
        }
        return nil
    }

    // Authoritative UI-hidden state from Vivaldi's live View menu ("Show UI" == currently hidden).
    func isUIHidden() -> Bool {
        if let title = queryToggleMenuTitle() {
            let hidden = (title == "Show UI")
            uiHidden = hidden
            return hidden
        }
        return uiHidden
    }

    func pressToggleUI() -> Bool {
        if let item = findToggleMenuItem() {
            if AXUIElementPerformAction(item, kAXPressAction as CFString) == .success {
                return true
            }
            // Retry once with fresh lookup in case menu rebuilt
            invalidateCache()
            if let fresh = findToggleMenuItem() {
                return AXUIElementPerformAction(fresh, kAXPressAction as CFString) == .success
            }
        }
        return false
    }

    func enter() {
        if isVivaldiNativeFullscreen() {
            return
        }
        let alreadyHidden = isUIHidden()
        let group = DispatchGroup()
        group.enter()
        bgQueue.async {
            runOmni(["shell", "profile", "blank"])
            group.leave()
        }
        group.enter()
        bgQueue.async {
            runOmni(["window", "mark", "set", "vivaldi-fs"])
            group.leave()
        }
        if !alreadyHidden {
            let ok = pressToggleUI()
            uiHidden = ok
        }
        group.wait()
    }

    func exit(sendKey: Bool) {
        if isVivaldiNativeFullscreen() {
            uiHidden = false
            runOmni(["window", "mark", "remove", "vivaldi-fs"])
            return
        }
        let currentlyHidden = isUIHidden()
        if sendKey {
            postVirtualKey(80) // F19 -> content.js exit
        }
        let group = DispatchGroup()
        group.enter()
        bgQueue.async {
            runOmni(["shell", "profile", "default"])
            group.leave()
        }
        group.enter()
        bgQueue.async {
            runOmni(["window", "mark", "remove", "vivaldi-fs"])
            group.leave()
        }
        if currentlyHidden {
            let ok = pressToggleUI()
            uiHidden = !ok
        } else {
            uiHidden = false
        }
        group.wait()
    }

    func toNativeFullscreen() {
        guard let front = liveFrontmostApp() else {
            lastFsSummary = "no-front"
            return
        }
        let isVivaldi = (front.bundleId == "com.vivaldi.Vivaldi")
        if isVivaldi && isUIHidden() {
            exit(sendKey: true)
            for _ in 0..<16 {
                usleep(25_000)
                if !isUIHidden() { break }
            }
            usleep(80_000)
        }
        invalidateCache()

        let axApp = AXUIElementCreateApplication(front.pid)
        var winRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &winRef) != .success {
            if AXUIElementCopyAttributeValue(axApp, kAXMainWindowAttribute as CFString, &winRef) != .success {
                var winsRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsRef) == .success {
                    winRef = (winsRef as? [AXUIElement])?.first
                }
            }
        }
        if let win = winRef {
            let axWin = win as! AXUIElement
            var fsRef: CFTypeRef?
            let curFs = (AXUIElementCopyAttributeValue(axWin, "AXFullScreen" as CFString, &fsRef) == .success)
                && ((fsRef as? Bool) == true)
            let nextFs: CFBoolean = curFs ? kCFBooleanFalse : kCFBooleanTrue

            // 1. Direct AXFullScreen write
            var settable: DarwinBoolean = false
            if AXUIElementIsAttributeSettable(axWin, "AXFullScreen" as CFString, &settable) == .success,
               settable.boolValue,
               AXUIElementSetAttributeValue(axWin, "AXFullScreen" as CFString, nextFs) == .success {
                lastFsSummary = "ax:\(front.bundleId)(\(front.pid))->\(!curFs)"
                return
            }

            // 2. Press native AXFullScreenButton (green traffic light) if enabled
            var btnRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(axWin, kAXFullScreenButtonAttribute as CFString, &btnRef) == .success,
               let btn = btnRef {
                var enRef: CFTypeRef?
                let enabled = (AXUIElementCopyAttributeValue(btn as! AXUIElement, kAXEnabledAttribute as CFString, &enRef) != .success)
                    || ((enRef as? Bool) != false)
                if enabled && AXUIElementPerformAction(btn as! AXUIElement, kAXPressAction as CFString) == .success {
                    lastFsSummary = "btn:\(front.bundleId)(\(front.pid))->\(!curFs)"
                    return
                }
            }
        }

        // 3. Press View/Window > Enter/Exit/Toggle Full Screen menu item
        if pressFullscreenMenuItem(axApp) {
            lastFsSummary = "menu:\(front.bundleId)(\(front.pid))"
            return
        }

        // 4. Last-resort fallback: send clean Ctrl+Cmd+f directly to front.pid (private event source avoids held-modifier collisions)
        let src = CGEventSource(stateID: .privateState)
        if let down = CGEvent(keyboardEventSource: src, virtualKey: 3, keyDown: true),
           let up = CGEvent(keyboardEventSource: src, virtualKey: 3, keyDown: false) {
            down.flags = [.maskControl, .maskCommand]
            up.flags = [.maskControl, .maskCommand]
            down.postToPid(front.pid)
            up.postToPid(front.pid)
            lastFsSummary = "key:\(front.bundleId)(\(front.pid))"
            return
        }
        lastFsSummary = "fail:\(front.bundleId)(\(front.pid))"
    }

    func toggleNotifications() {
        let src = CGEventSource(stateID: .hidSystemState)
        if let down = CGEvent(keyboardEventSource: src, virtualKey: 45, keyDown: true),
           let up = CGEvent(keyboardEventSource: src, virtualKey: 45, keyDown: false) {
            down.flags = .maskSecondaryFn
            up.flags = .maskSecondaryFn
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }

    func triggerPrevNonEmptyWorkspace() {
        // Emit Ctrl+Opt+Cmd+Minus (virtualKey 27), identical to Left Cmd tap -> init.luau switchPrevNonEmpty()
        let src = CGEventSource(stateID: .hidSystemState)
        if let down = CGEvent(keyboardEventSource: src, virtualKey: 27, keyDown: true),
           let up = CGEvent(keyboardEventSource: src, virtualKey: 27, keyDown: false) {
            let flags: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]
            down.flags = flags
            up.flags = flags
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }

    private let clearLock = NSLock()
    private var isClearing = false
    var lastClearSummary = "none"

    private func ncWindows(_ axApp: AXUIElement) -> [AXUIElement] {
        var winsObj: AnyObject?
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsObj) == .success,
           let wins = winsObj as? [AXUIElement] {
            return wins
        }
        return []
    }

    // True ONLY when the Notification Center side drawer itself is open (not merely a floating alert banner).
    private func isNCDrawerOpen(_ wins: [AXUIElement]) -> Bool {
        func hasDrawerMarker(_ el: AXUIElement, depth: Int) -> Bool {
            if depth > 12 { return false }
            var roleObj: AnyObject?; var titleObj: AnyObject?; var descObj: AnyObject?; var idObj: AnyObject?
            AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &roleObj)
            AXUIElementCopyAttributeValue(el, kAXTitleAttribute as CFString, &titleObj)
            AXUIElementCopyAttributeValue(el, kAXDescriptionAttribute as CFString, &descObj)
            AXUIElementCopyAttributeValue(el, kAXIdentifierAttribute as CFString, &idObj)
            let role = (roleObj as? String) ?? ""
            let t = ((titleObj as? String) ?? "").lowercased()
            let d = ((descObj as? String) ?? "").lowercased()
            let ident = ((idObj as? String) ?? "").lowercased()
            if ident == "widget-editor-button" || ident == "xmark" {
                return true
            }
            if (role == "AXButton" || role == "AXMenuButton") && (t.contains("edit widgets") || d.contains("edit widgets")
                || t.contains("編輯小工具") || d.contains("編輯小工具")
                || t.contains("clear notifications") || d.contains("clear notifications")
                || t == "clear all" || d == "clear all" || t == "全部清除" || d == "全部清除") {
                return true
            }
            var chObj: AnyObject?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chObj) == .success,
               let ch = chObj as? [AXUIElement] {
                for c in ch {
                    if hasDrawerMarker(c, depth: depth + 1) { return true }
                }
            }
            return false
        }
        for w in wins {
            if hasDrawerMarker(w, depth: 0) { return true }
        }
        return false
    }

    private func clearPass(_ el: AXUIElement, depth: Int = 0) -> Int {
        if depth > 18 { return 0 }
        var cleared = 0
        var roleObj: AnyObject?
        var subroleObj: AnyObject?
        var titleObj: AnyObject?
        var descObj: AnyObject?
        AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &roleObj)
        AXUIElementCopyAttributeValue(el, kAXSubroleAttribute as CFString, &subroleObj)
        AXUIElementCopyAttributeValue(el, kAXTitleAttribute as CFString, &titleObj)
        AXUIElementCopyAttributeValue(el, kAXDescriptionAttribute as CFString, &descObj)

        let role = (roleObj as? String) ?? ""
        let subrole = (subroleObj as? String) ?? ""
        let title = (titleObj as? String) ?? ""
        let desc = (descObj as? String) ?? ""

        if role == "AXButton" {
            let t = title.lowercased()
            let d = desc.lowercased()
            if d == "clear all" || t == "clear all" || d == "全部清除" || t == "全部清除"
                || d == "clear" || t == "clear" || d == "清除" || t == "清除" {
                if AXUIElementPerformAction(el, kAXPressAction as CFString) == .success {
                    return 1
                }
            }
        }

        // Cover all macOS notification item subroles:
        // AXNotificationCenterBanner, AXNotificationCenterBannerStack,
        // AXNotificationCenterAlert, AXNotificationCenterAlertStack
        if subrole.hasPrefix("AXNotificationCenter") {
            var actsRef: CFArray?
            if AXUIElementCopyActionNames(el, &actsRef) == .success, let acts = actsRef as? [String] {
                let clearAct = acts.first(where: { $0.contains("Clear All") || $0.contains("全部清除") })
                    ?? acts.first(where: { $0.contains("Close") || $0.contains("關閉") || $0.contains("Clear") || $0.contains("清除") })
                if let act = clearAct, AXUIElementPerformAction(el, act as CFString) == .success {
                    return 1
                }
            }
        }

        var childrenObj: AnyObject?
        if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &childrenObj) == .success,
           let children = childrenObj as? [AXUIElement] {
            for child in children {
                cleared += clearPass(child, depth: depth + 1)
            }
        }
        return cleared
    }

    private func hasNCItems(_ wins: [AXUIElement]) -> Bool {
        func scan(_ el: AXUIElement, depth: Int) -> Bool {
            if depth > 12 { return false }
            var srObj: AnyObject?
            AXUIElementCopyAttributeValue(el, kAXSubroleAttribute as CFString, &srObj)
            if let sr = srObj as? String, sr.hasPrefix("AXNotificationCenter") {
                return true
            }
            var chObj: AnyObject?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &chObj) == .success,
               let ch = chObj as? [AXUIElement] {
                for c in ch {
                    if scan(c, depth: depth + 1) { return true }
                }
            }
            return false
        }
        for w in wins {
            if scan(w, depth: 0) { return true }
        }
        return false
    }

    private func sweepNCWindows(_ axApp: AXUIElement, maxPasses: Int = 10) -> Int {
        var total = 0
        for _ in 0..<maxPasses {
            let wins = ncWindows(axApp)
            if wins.isEmpty { break }
            var passCleared = 0
            for win in wins {
                passCleared += clearPass(win, depth: 0)
            }
            total += passCleared
            if passCleared == 0 { break }
            usleep(90_000)
        }
        return total
    }

    func clearAllNotifications() {
        clearLock.lock()
        if isClearing {
            clearLock.unlock()
            return
        }
        isClearing = true
        clearLock.unlock()
        defer {
            clearLock.lock()
            isClearing = false
            clearLock.unlock()
        }

        guard let ncApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else {
            return
        }
        let axApp = AXUIElementCreateApplication(ncApp.processIdentifier)

        // Pass 1: Immediately clear any floating alerts/banners already exposed in AXWindows (0ms if none)
        let initWins = ncWindows(axApp)
        let p1 = initWins.isEmpty ? 0 : sweepNCWindows(axApp, maxPasses: 4)

        // Pass 2: Open Notification Center drawer via Fn+N (ONLY check drawer markers, never !ncWindows.isEmpty)
        let drawerWasOpen = isNCDrawerOpen(ncWindows(axApp))
        var weOpenedDrawer = false
        if !drawerWasOpen {
            toggleNotifications()
            weOpenedDrawer = true
            for _ in 0..<28 {
                usleep(25_000)
                if isNCDrawerOpen(ncWindows(axApp)) { break }
            }
            // Wait briefly only if notification items haven't populated yet
            for _ in 0..<4 {
                if hasNCItems(ncWindows(axApp)) { break }
                usleep(30_000)
            }
        }

        let p2 = sweepNCWindows(axApp, maxPasses: 10)
        lastClearSummary = "p1=\(p1),p2=\(p2),opened=\(weOpenedDrawer)"

        if weOpenedDrawer && isNCDrawerOpen(ncWindows(axApp)) {
            toggleNotifications()
        }
    }

    func reset() {
        uiHidden = false
        invalidateCache()
        runOmni(["window", "mark", "remove", "vivaldi-fs"])
    }
}

// On-demand rootless Apple Silicon IOReport monitor (0.0% CPU when Dashboard is closed).
final class IOReportMonitor {
    private typealias CopyChannelsFn = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFDictionary>?
    private typealias MergeChannelsFn = @convention(c) (CFMutableDictionary, CFDictionary, CFTypeRef?) -> Void
    private typealias CreateSubFn = @convention(c) (UnsafeMutableRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>?, UInt64, CFTypeRef?) -> UnsafeMutableRawPointer?
    private typealias CreateSamplesFn = @convention(c) (UnsafeMutableRawPointer?, CFMutableDictionary?, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias CreateDeltaFn = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias IterateFn = @convention(c) (CFDictionary, @convention(block) (CFDictionary) -> Int32) -> Void
    private typealias ChannelNameFn = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias ChannelGroupFn = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias UnitLabelFn = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias SimpleGetIntFn = @convention(c) (CFDictionary, Int32) -> Int64
    private typealias StateCountFn = @convention(c) (CFDictionary) -> Int32
    private typealias StateNameFn = @convention(c) (CFDictionary, Int32) -> Unmanaged<CFString>?
    private typealias StateResidencyFn = @convention(c) (CFDictionary, Int32) -> Int64

    private var initialized = false
    private var available = false
    private var dlHandle: UnsafeMutableRawPointer?
    private var createSamplesFn: CreateSamplesFn?
    private var createDeltaFn: CreateDeltaFn?
    private var iterateFn: IterateFn?
    private var getNameFn: ChannelNameFn?
    private var getGroupFn: ChannelGroupFn?
    private var getUnitFn: UnitLabelFn?
    private var getSimpleFn: SimpleGetIntFn?
    private var getStateCountFn: StateCountFn?
    private var getStateNameFn: StateNameFn?
    private var getStateResFn: StateResidencyFn?

    private var subscription: UnsafeMutableRawPointer?
    private var subDict: CFMutableDictionary?
    private var eFreqsMHz: [Double] = []
    private var pFreqsMHz: [Double] = []
    private var gpuFreqsMHz: [Double] = []

    private var timer: DispatchSourceTimer?
    private var prevSample: CFDictionary?
    private var prevTime: CFAbsoluteTime = 0
    private var startedAt: CFAbsoluteTime = 0
    private var missedOpenChecks = 0

    private static func toMHz(_ raw: UInt32) -> Double {
        if raw >= 50_000_000 { return Double(raw) / 1_000_000.0 } // Hz -> MHz (M1-M3 CPU, M1-M5 GPU)
        if raw >= 50_000     { return Double(raw) / 1_000.0 }     // kHz -> MHz (M4/M5 CPU)
        return Double(raw)
    }

    private func loadDVFSTables() {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleARMIODevice"), &iter) == KERN_SUCCESS else {
            return
        }
        defer { IOObjectRelease(iter) }
        while case let svc = IOIteratorNext(iter), svc != 0 {
            defer { IOObjectRelease(svc) }
            var nameBuf = [CChar](repeating: 0, count: 128)
            IORegistryEntryGetName(svc, &nameBuf)
            if String(cString: nameBuf) != "pmgr" { continue }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(svc, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let props = propsRef?.takeRetainedValue() as? [String: Any] else { continue }

            func parseTable(_ key: String) -> [Double] {
                guard let data = props[key] as? Data else { return [] }
                var out: [Double] = []
                data.withUnsafeBytes { buf in
                    let n = buf.count / 8
                    for i in 0..<n {
                        let raw = buf.load(fromByteOffset: i * 8, as: UInt32.self)
                        if raw > 0 { out.append(Self.toMHz(raw)) }
                    }
                }
                return out
            }
            eFreqsMHz = parseTable("voltage-states1-sram")
            pFreqsMHz = parseTable("voltage-states5-sram")
            gpuFreqsMHz = parseTable("voltage-states9-sram")
            break
        }
    }

    private func ensureInit() -> Bool {
        if initialized { return available }
        initialized = true
        loadDVFSTables()
        guard !eFreqsMHz.isEmpty || !pFreqsMHz.isEmpty || !gpuFreqsMHz.isEmpty else { return false }
        guard let h = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW) else { return false }
        dlHandle = h

        guard let sCopy = dlsym(h, "IOReportCopyChannelsInGroup"),
              let sMerge = dlsym(h, "IOReportMergeChannels"),
              let sSub = dlsym(h, "IOReportCreateSubscription"),
              let sSamp = dlsym(h, "IOReportCreateSamples"),
              let sDelta = dlsym(h, "IOReportCreateSamplesDelta"),
              let sIter = dlsym(h, "IOReportIterate"),
              let sName = dlsym(h, "IOReportChannelGetChannelName"),
              let sGrp = dlsym(h, "IOReportChannelGetGroup"),
              let sUnit = dlsym(h, "IOReportChannelGetUnitLabel"),
              let sSimple = dlsym(h, "IOReportSimpleGetIntegerValue"),
              let sStCnt = dlsym(h, "IOReportStateGetCount"),
              let sStName = dlsym(h, "IOReportStateGetNameForIndex"),
              let sStRes = dlsym(h, "IOReportStateGetResidency") else {
            return false
        }

        let copyChannels = unsafeBitCast(sCopy, to: CopyChannelsFn.self)
        let mergeChannels = unsafeBitCast(sMerge, to: MergeChannelsFn.self)
        let createSub = unsafeBitCast(sSub, to: CreateSubFn.self)
        createSamplesFn = unsafeBitCast(sSamp, to: CreateSamplesFn.self)
        createDeltaFn = unsafeBitCast(sDelta, to: CreateDeltaFn.self)
        iterateFn = unsafeBitCast(sIter, to: IterateFn.self)
        getNameFn = unsafeBitCast(sName, to: ChannelNameFn.self)
        getGroupFn = unsafeBitCast(sGrp, to: ChannelGroupFn.self)
        getUnitFn = unsafeBitCast(sUnit, to: UnitLabelFn.self)
        getSimpleFn = unsafeBitCast(sSimple, to: SimpleGetIntFn.self)
        getStateCountFn = unsafeBitCast(sStCnt, to: StateCountFn.self)
        getStateNameFn = unsafeBitCast(sStName, to: StateNameFn.self)
        getStateResFn = unsafeBitCast(sStRes, to: StateResidencyFn.self)

        guard let cCpu = copyChannels("CPU Stats" as CFString, "CPU Core Performance States" as CFString, 0, 0, 0)?.takeRetainedValue(),
              let merged = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, cCpu) else {
            return false
        }
        if let cGpu = copyChannels("GPU Stats" as CFString, "GPU Performance States" as CFString, 0, 0, 0)?.takeRetainedValue() {
            mergeChannels(merged, cGpu, nil)
        }
        if let cEne = copyChannels("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue() {
            mergeChannels(merged, cEne, nil)
        }

        var subOut: Unmanaged<CFMutableDictionary>?
        guard let sub = createSub(nil, merged, &subOut, 0, nil),
              let dict = subOut?.takeRetainedValue() else {
            return false
        }
        subscription = sub
        subDict = dict
        available = true
        return true
    }

    private func isDashboardOpen() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for w in list {
            guard (w[kCGWindowOwnerName as String] as? String) == "OmniWM" else { continue }
            let layer = (w[kCGWindowLayer as String] as? Int) ?? 0
            guard layer >= 100 else { continue }
            if let b = w[kCGWindowBounds as String] as? [String: Any],
               let width = b["Width"] as? Double,
               let height = b["Height"] as? Double,
               width >= 200 && height >= 150 {
                return true
            }
        }
        return false
    }

    private func unitToJoules(_ val: Int64, _ unit: String) -> Double {
        let u = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        switch u {
        case "nJ": return Double(val) / 1e9
        case "uJ", "µJ": return Double(val) / 1e6
        case "mJ": return Double(val) / 1e3
        case "J": return Double(val)
        default: return 0
        }
    }

    private func computeCSV(from s1: CFDictionary, to s2: CFDictionary, dt: Double) -> String? {
        guard let createDelta = createDeltaFn,
              let iterate = iterateFn,
              let getName = getNameFn,
              let getGroup = getGroupFn,
              let getUnit = getUnitFn,
              let getSimple = getSimpleFn,
              let getStateCount = getStateCountFn,
              let getStateName = getStateNameFn,
              let getStateRes = getStateResFn,
              let delta = createDelta(s1, s2, nil)?.takeRetainedValue() else {
            return nil
        }

        let eMax = eFreqsMHz.max() ?? 0
        let pMax = pFreqsMHz.max() ?? 0
        let gMax = gpuFreqsMHz.max() ?? 0

        var sumCoreEffMHz = 0.0
        var sumCoreMaxMHz = 0.0

        var eActiveWeightedMHz = 0.0
        var eActiveTicks = 0.0
        var eTotalTicks = 0.0

        var pActiveWeightedMHz = 0.0
        var pActiveTicks = 0.0
        var pTotalTicks = 0.0

        var gpuEffPct = 0.0
        var gpuActiveMHz = 0.0
        var gpuActivePct = 0.0

        var cpuJoules = 0.0
        var gpuJoules = 0.0

        iterate(delta) { ch in
            let grp = (getGroup(ch)?.takeUnretainedValue() as String?) ?? ""
            let name = (getName(ch)?.takeUnretainedValue() as String?) ?? ""

            if grp == "CPU Stats" {
                let isE = name.hasPrefix("ECPU")
                let isP = name.hasPrefix("PCPU")
                guard isE || isP else { return 0 }
                let freqs = isE ? self.eFreqsMHz : self.pFreqsMHz
                let fMax = isE ? eMax : pMax
                guard !freqs.isEmpty && fMax > 0 else { return 0 }

                let n = Int(getStateCount(ch))
                var coreTotal = 0.0
                var coreActive = 0.0
                var coreWeightedMHz = 0.0
                var activeIdx = 0
                for i in 0..<n {
                    let sName = (getStateName(ch, Int32(i))?.takeUnretainedValue() as String?) ?? ""
                    let res = Double(max(0, getStateRes(ch, Int32(i))))
                    coreTotal += res
                    if sName == "IDLE" || sName == "OFF" || sName == "DOWN" {
                        continue
                    }
                    if activeIdx < freqs.count {
                        coreActive += res
                        coreWeightedMHz += res * freqs[activeIdx]
                    }
                    activeIdx += 1
                }
                if coreTotal > 0 {
                    sumCoreEffMHz += (coreWeightedMHz / coreTotal)
                    sumCoreMaxMHz += fMax
                    if isE {
                        eTotalTicks += coreTotal
                        eActiveTicks += coreActive
                        eActiveWeightedMHz += coreWeightedMHz
                    } else {
                        pTotalTicks += coreTotal
                        pActiveTicks += coreActive
                        pActiveWeightedMHz += coreWeightedMHz
                    }
                }
            } else if grp == "GPU Stats" && name == "GPUPH" {
                guard !self.gpuFreqsMHz.isEmpty && gMax > 0 else { return 0 }
                let n = Int(getStateCount(ch))
                var gTotal = 0.0
                var gActive = 0.0
                var gWeightedMHz = 0.0
                for i in 0..<n {
                    let sName = (getStateName(ch, Int32(i))?.takeUnretainedValue() as String?) ?? ""
                    let res = Double(max(0, getStateRes(ch, Int32(i))))
                    gTotal += res
                    if sName == "OFF" || sName == "IDLE" || sName == "DOWN" {
                        continue
                    }
                    if sName.hasPrefix("P"), let pNum = Int(sName.dropFirst()), pNum >= 1, pNum <= self.gpuFreqsMHz.count {
                        gActive += res
                        gWeightedMHz += res * self.gpuFreqsMHz[pNum - 1]
                    }
                }
                if gTotal > 0 {
                    gpuEffPct = min(100.0, max(0.0, (gWeightedMHz / (gTotal * gMax)) * 100.0))
                    gpuActivePct = min(100.0, max(0.0, (gActive / gTotal) * 100.0))
                    if gActive > 0 {
                        gpuActiveMHz = gWeightedMHz / gActive
                    }
                }
            } else if grp == "Energy Model" {
                if name == "CPU Energy" {
                    let u = (getUnit(ch)?.takeUnretainedValue() as String?) ?? ""
                    cpuJoules += self.unitToJoules(getSimple(ch, 0), u)
                } else if name == "GPU Energy" {
                    let u = (getUnit(ch)?.takeUnretainedValue() as String?) ?? ""
                    gpuJoules += self.unitToJoules(getSimple(ch, 0), u)
                }
            }
            return 0
        }

        let cpuEffPct = sumCoreMaxMHz > 0 ? min(100.0, max(0.0, (sumCoreEffMHz / sumCoreMaxMHz) * 100.0)) : 0.0
        let eMHz = eActiveTicks > 0 ? (eActiveWeightedMHz / eActiveTicks) : 0.0
        let pMHz = pActiveTicks > 0 ? (pActiveWeightedMHz / pActiveTicks) : 0.0
        let eActPct = eTotalTicks > 0 ? (eActiveTicks / eTotalTicks) * 100.0 : 0.0
        let pActPct = pTotalTicks > 0 ? (pActiveTicks / pTotalTicks) * 100.0 : 0.0
        let safeDt = max(dt, 0.05)
        let cpuW = max(0.0, cpuJoules / safeDt)
        let gpuW = max(0.0, gpuJoules / safeDt)

        return String(
            format: "%.1f,%.0f,%.0f,%.1f,%.1f,%.1f,%.0f,%.1f,%.2f,%.2f",
            cpuEffPct, eMHz, pMHz, eActPct, pActPct, gpuEffPct, gpuActiveMHz, gpuActivePct, gpuW, cpuW
        )
    }

    func sampleOnceSync() -> String {
        var result = "unavailable\n"
        perfQueue.sync {
            guard ensureInit(),
                  let createSamples = createSamplesFn,
                  let s1 = createSamples(subscription, subDict, nil)?.takeRetainedValue() else {
                return
            }
            let t1 = CFAbsoluteTimeGetCurrent()
            usleep(200_000)
            guard let s2 = createSamples(subscription, subDict, nil)?.takeRetainedValue() else {
                return
            }
            let dt = CFAbsoluteTimeGetCurrent() - t1
            if let csv = computeCSV(from: s1, to: s2, dt: dt) {
                result = csv + "\n"
            }
        }
        return result
    }

    private func stopLocked(clearVar: Bool) {
        timer?.cancel()
        timer = nil
        prevSample = nil
        missedOpenChecks = 0
        if clearVar {
            runOmni(["shell", "unset", "sys_perf"])
        }
    }

    func start() {
        perfQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.ensureInit(),
                  let createSamples = self.createSamplesFn else {
                return
            }
            self.stopLocked(clearVar: false)
            self.startedAt = CFAbsoluteTimeGetCurrent()
            self.prevSample = createSamples(self.subscription, self.subDict, nil)?.takeRetainedValue()
            self.prevTime = self.startedAt

            let t = DispatchSource.makeTimerSource(queue: perfQueue)
            // Quick 250ms first delta so Dashboard populates almost instantly, then 1.0s cadence
            t.schedule(deadline: .now() + .milliseconds(250), repeating: .seconds(1), leeway: .milliseconds(100))
            t.setEventHandler { [weak self] in
                guard let self = self else { return }
                let now = CFAbsoluteTimeGetCurrent()
                if (now - self.startedAt) > 180.0 {
                    self.stopLocked(clearVar: true)
                    return
                }
                if !self.isDashboardOpen() {
                    self.missedOpenChecks += 1
                    // Allow 1 grace tick right after swipe-down while OmniWM animates/presents popout
                    if self.missedOpenChecks >= 2 || (now - self.startedAt) > 1.2 {
                        self.stopLocked(clearVar: true)
                    }
                    return
                }
                self.missedOpenChecks = 0
                guard let createSamples = self.createSamplesFn,
                      let cur = createSamples(self.subscription, self.subDict, nil)?.takeRetainedValue() else {
                    return
                }
                if let prev = self.prevSample,
                   let csv = self.computeCSV(from: prev, to: cur, dt: now - self.prevTime) {
                    runOmni(["shell", "set", "sys_perf", csv])
                }
                self.prevSample = cur
                self.prevTime = now
            }
            self.timer = t
            t.resume()
        }
    }

    func stop() {
        perfQueue.async { [weak self] in
            self?.stopLocked(clearVar: true)
        }
    }
}

let perfMonitor = IOReportMonitor()

let controller = VivaldiAXController()
// Pre-warm Vivaldi menu item handle once if Vivaldi is already open
_ = controller.findToggleMenuItem()

unlink(sockPath)
let serverFd = socket(AF_UNIX, SOCK_STREAM, 0)
guard serverFd >= 0 else { exit(1) }

var addr = sockaddr_un()
addr.sun_family = sa_family_t(AF_UNIX)
let pathBytes = Array(sockPath.utf8CString)
withUnsafeMutablePointer(to: &addr.sun_path.0) { ptr in
    for i in 0..<min(pathBytes.count, 104) {
        ptr[i] = pathBytes[i]
    }
}

let bindRes = withUnsafePointer(to: &addr) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(serverFd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
    }
}
guard bindRes == 0 else { exit(1) }
chmod(sockPath, 0o600)
guard listen(serverFd, 16) == 0 else { exit(1) }

signal(SIGPIPE, SIG_IGN)
signal(SIGTERM, SIG_IGN)
signal(SIGINT, SIG_IGN)
let sigQueue = DispatchQueue(label: "com.andy.vivaldi-ui-worker.signals")
let termSrc = DispatchSource.makeSignalSource(signal: SIGTERM, queue: sigQueue)
termSrc.setEventHandler {
    unlink(sockPath)
    _exit(0)
}
termSrc.resume()
let intSrc = DispatchSource.makeSignalSource(signal: SIGINT, queue: sigQueue)
intSrc.setEventHandler {
    unlink(sockPath)
    _exit(0)
}
intSrc.resume()

while true {
    let clientFd = accept(serverFd, nil, nil)
    if clientFd < 0 {
        if errno == EINTR { continue }
        break
    }
    var buf = [UInt8](repeating: 0, count: 256)
    let n = Darwin.read(clientFd, &buf, buf.count)
    var reply = "ok\n"
    if n > 0, let raw = String(bytes: buf[0..<n], encoding: .utf8) {
        let cmd = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch cmd {
        case "enter":
            controller.enter()
        case "exit":
            controller.exit(sendKey: false)
        case "reset":
            controller.reset()
        case "invalidate":
            controller.invalidateCache()
        case "to-native-fs":
            controller.toNativeFullscreen()
        case "toggle-notifications":
            controller.toggleNotifications()
        case "prev-ws":
            controller.triggerPrevNonEmptyWorkspace()
        case "clear-notifications":
            notifQueue.async {
                controller.clearAllNotifications()
            }
        case "perf-start":
            perfMonitor.start()
        case "perf-stop":
            perfMonitor.stop()
        case "perf-once":
            reply = perfMonitor.sampleOnceSync()
        case "status":
            let frontStr: String
            if let f = controller.liveFrontmostApp() {
                frontStr = "\(f.bundleId)(\(f.pid))"
            } else {
                frontStr = "none"
            }
            reply = "trusted=\(AXIsProcessTrusted()) hidden=\(controller.isUIHidden()) nativeFs=\(controller.isVivaldiNativeFullscreen()) front=\(frontStr) fs=\(controller.lastFsSummary) clears=\(controller.lastClearSummary) pid=\(getpid())\n"
        default:
            reply = "unknown\n"
        }
    }
    _ = reply.withCString { Darwin.write(clientFd, $0, strlen($0)) }
    close(clientFd)
}
