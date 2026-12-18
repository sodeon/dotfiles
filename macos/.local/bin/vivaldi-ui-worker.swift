import AppKit
import ApplicationServices
import Darwin
import Foundation

// Ultra-low-latency Accessibility helper worker spawned by OmniWM.app (inherits OmniWM's AX TCC grant).
// Responsibilities:
//   1. Vivaldi View > Hide/Show UI + OmniWM blank/default bar toggle (YouTube windowed fullscreen)
//   2. Global Right Cmd + f native macOS Fullscreen Space toggle (direct AXFullScreen write)
//   3. Notification Center Clear All / Native toggle (works with Always Hide native menu bar)
//   4. Trackpad 3-finger horizontal swipe -> Ctrl+Opt+Cmd+Minus (identical non-empty MRU path to Left Cmd tap)
// Blocks in kernel accept() at 0.0% idle CPU, ~4 MB RAM, 0 GPU.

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
        guard let front = NSWorkspace.shared.frontmostApplication else { return }
        let isVivaldi = (front.bundleIdentifier == "com.vivaldi.Vivaldi")
        if isVivaldi && isUIHidden() {
            exit(sendKey: true)
            usleep(80_000)
        }
        invalidateCache()

        let axApp = AXUIElementCreateApplication(front.processIdentifier)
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
            if AXUIElementSetAttributeValue(axWin, "AXFullScreen" as CFString, nextFs) == .success {
                return
            }
        }
        // Fallback for apps that don't expose writable AXFullScreen: Ctrl+Cmd+f
        if let down = CGEvent(keyboardEventSource: nil, virtualKey: 3, keyDown: true),
           let up = CGEvent(keyboardEventSource: nil, virtualKey: 3, keyDown: false) {
            down.flags = [.maskControl, .maskCommand]
            up.flags = [.maskControl, .maskCommand]
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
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

    private func ncWindow(_ axApp: AXUIElement) -> AXUIElement? {
        var winsObj: AnyObject?
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsObj) == .success,
           let wins = winsObj as? [AXUIElement], let first = wins.first {
            return first
        }
        return nil
    }

    private func clearPass(_ el: AXUIElement, depth: Int = 0) -> Int {
        if depth > 9 { return 0 }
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
            if d == "clear all" || t == "clear all" || d == "全部清除" || t == "全部清除" || d == "clear" || d == "清除" {
                if AXUIElementPerformAction(el, kAXPressAction as CFString) == .success {
                    return 1
                }
            }
        }

        if subrole == "AXNotificationCenterBannerStack" || subrole == "AXNotificationCenterBanner" {
            var actsRef: CFArray?
            if AXUIElementCopyActionNames(el, &actsRef) == .success, let acts = actsRef as? [String] {
                if let clearAct = acts.first(where: {
                    $0.contains("Clear All") || $0.contains("全部清除") || $0.contains("Close") || $0.contains("關閉") || $0.contains("清除")
                }) {
                    if AXUIElementPerformAction(el, clearAct as CFString) == .success {
                        return 1
                    }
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

    func clearAllNotifications() {
        guard let ncApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else {
            return
        }
        let axApp = AXUIElementCreateApplication(ncApp.processIdentifier)
        let wasOpen = (ncWindow(axApp) != nil)
        if !wasOpen {
            toggleNotifications()
            for _ in 0..<18 {
                usleep(40_000)
                if ncWindow(axApp) != nil { break }
            }
            usleep(120_000)
        }

        for _ in 0..<6 {
            guard let win = ncWindow(axApp) else { break }
            let count = clearPass(win, depth: 0)
            if count == 0 { break }
            usleep(180_000)
        }

        if !wasOpen && ncWindow(axApp) != nil {
            toggleNotifications()
        }
    }

    func reset() {
        uiHidden = false
        invalidateCache()
        runOmni(["window", "mark", "remove", "vivaldi-fs"])
    }
}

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
        case "status":
            reply = "trusted=\(AXIsProcessTrusted()) hidden=\(controller.isUIHidden()) nativeFs=\(controller.isVivaldiNativeFullscreen()) pid=\(getpid())\n"
        default:
            reply = "unknown\n"
        }
    }
    _ = reply.withCString { Darwin.write(clientFd, $0, strlen($0)) }
    close(clientFd)
}
