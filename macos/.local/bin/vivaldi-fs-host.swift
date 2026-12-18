import Darwin
import Foundation

// Ultra-thin Native Messaging / CLI forwarder (~2 MB RAM, 0.0% idle CPU, <0.1ms forward)
// Sends serialized commands over /tmp/vivaldi_ui.sock to vivaldi-ui-worker (spawned by OmniWM.app).

let sockPath = "/tmp/vivaldi_ui.sock"

@discardableResult
func sendToWorker(_ cmd: String) -> String? {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    defer { close(fd) }

    var tv = timeval(tv_sec: 2, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(sockPath.utf8CString)
    withUnsafeMutablePointer(to: &addr.sun_path.0) { ptr in
        for i in 0..<min(bytes.count, 104) {
            ptr[i] = bytes[i]
        }
    }

    let res = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard res == 0 else { return nil }

    let payload = cmd + "\n"
    _ = payload.withCString { Darwin.write(fd, $0, strlen($0)) }

    var buf = [UInt8](repeating: 0, count: 256)
    let n = Darwin.read(fd, &buf, buf.count)
    if n > 0 {
        return String(bytes: buf[0..<n], encoding: .utf8)
    }
    return nil
}

func readExact(_ count: Int) -> Data? {
    var buf = [UInt8](repeating: 0, count: count)
    var offset = 0
    while offset < count {
        let n = Darwin.read(STDIN_FILENO, &buf[offset], count - offset)
        if n <= 0 { return nil }
        offset += n
    }
    return Data(buf)
}

func sendResponse(_ obj: [String: Any]) {
    guard let json = try? JSONSerialization.data(withJSONObject: obj) else { return }
    var len = UInt32(json.count).littleEndian
    withUnsafeBytes(of: &len) { ptr in
        if let base = ptr.baseAddress {
            _ = Darwin.write(STDOUT_FILENO, base, 4)
        }
    }
    json.withUnsafeBytes { ptr in
        if let base = ptr.baseAddress {
            _ = Darwin.write(STDOUT_FILENO, base, json.count)
        }
    }
}

func setMenuBarAutoHide(_ hide: Bool) {
    let cur = CFPreferencesCopyValue(
        "_HIHideMenuBar" as CFString,
        kCFPreferencesAnyApplication,
        kCFPreferencesCurrentUser,
        kCFPreferencesAnyHost
    ) as? Bool
    if cur == hide {
        return
    }
    CFPreferencesSetValue(
        "_HIHideMenuBar" as CFString,
        hide as CFBoolean,
        kCFPreferencesAnyApplication,
        kCFPreferencesCurrentUser,
        kCFPreferencesAnyHost
    )
    CFPreferencesSynchronize(
        kCFPreferencesAnyApplication,
        kCFPreferencesCurrentUser,
        kCFPreferencesAnyHost
    )
    DistributedNotificationCenter.default().postNotificationName(
        NSNotification.Name("AppleInterfaceMenuBarHidingChangedNotification"),
        object: nil,
        userInfo: nil,
        deliverImmediately: true
    )
}

// CLI mode (used by OmniWM init.luau)
let args = Array(CommandLine.arguments.dropFirst())
if let first = args.first, first.hasPrefix("--") {
    switch first {
    case "--enter":          sendToWorker("enter")
    case "--exit":           sendToWorker("exit")
    case "--reset":          sendToWorker("reset")
    case "--invalidate":     sendToWorker("invalidate")
    case "--to-native-fs":   sendToWorker("to-native-fs")
    case "--clear-notifications": sendToWorker("clear-notifications")
    case "--toggle-notifications": sendToWorker("toggle-notifications")
    case "--prev-ws":        sendToWorker("prev-ws")
    case "--perf-start":     sendToWorker("perf-start")
    case "--perf-stop":      sendToWorker("perf-stop")
    case "--perf-once":
        if let s = sendToWorker("perf-once") { fputs(s, stdout) }
    case "--menubar-show":   setMenuBarAutoHide(false)
    case "--menubar-hide":   setMenuBarAutoHide(true)
    case "--status":
        if let s = sendToWorker("status") { fputs(s, stdout) }
    default: break
    }
    exit(0)
}

// Persistent Chrome Native Messaging loop (blocks in kernel read() at 0.0% CPU)
while let header = readExact(4) {
    let len = header.withUnsafeBytes { $0.load(as: UInt32.self).littleEndian }
    if len == 0 || len >= 65536 { break }
    guard let body = readExact(Int(len)) else { break }
    if let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
       let action = obj["action"] as? String {
        if action == "enter" || action == "exit" {
            sendToWorker(action)
        }
        sendResponse(["ok": true, "action": action])
    } else {
        sendResponse(["ok": false])
    }
}
