import Darwin
import Foundation
import IOKit
import IOKit.pwr_mgt

// Event-driven 3-finger trackpad gesture daemon:
// - 3-finger horizontal swipe (left or right) -> Same non-empty MRU logic as Left Cmd tap (init.luau switchPrevNonEmpty)
// - 3-finger swipe DOWN                       -> Toggle unified OmniWM Control Center + Notifications popout
// - 3-finger swipe UP                         -> Yields cleanly to macOS native Mission Control
// - 4-finger swipe                            -> Yields cleanly to OmniWM Niri scroll
// - Hotplug & sleep/wake aware (IOKit AppleMultitouchDevice + system power notifications)
// - Singleton --ensure mode for automatic self-healing from OmniWM init.luau
// Uses macOS MultitouchSupport.framework; 0.0% idle CPU, ~7 MB RAM, zero AppKit/GPU overhead.

let pidPath = "/tmp/trackpad_mru_swipe.pid"
let ensureMode = CommandLine.arguments.contains("--ensure")

if let oldStr = try? String(contentsOfFile: pidPath, encoding: .utf8),
   let oldPid = Int32(oldStr.trimmingCharacters(in: .whitespacesAndNewlines)),
   oldPid > 1 && oldPid != getpid() {
    if ensureMode && kill(oldPid, 0) == 0 {
        exit(0)
    }
    kill(oldPid, SIGTERM)
    usleep(50_000)
}
try? "\(getpid())".write(toFile: pidPath, atomically: true, encoding: .utf8)

struct MTPoint {
    var x: Float
    var y: Float
}

struct MTVector {
    var pos: MTPoint
    var vel: MTPoint
}

// Standard 96-byte Apple MultitouchSupport MTTouch layout on arm64/x86_64 macOS
struct MTTouch {
    var frame: Int32
    var timestamp: Double
    var identifier: Int32
    var state: Int32
    var fingerId: Int32
    var handId: Int32
    var normalized: MTVector
    var size: Float
    var zero1: Int32
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var absolute: MTVector
    var zero2: Int32
    var zero3: Int32
    var density: Float
}

typealias MTDeviceRef = UnsafeMutableRawPointer
typealias MTContactCallback = @convention(c) (MTDeviceRef?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
typealias MTDeviceCreateListFn = @convention(c) () -> Unmanaged<CFArray>?
typealias MTRegisterCallbackFn = @convention(c) (MTDeviceRef, MTContactCallback) -> Void
typealias MTDeviceStartFn = @convention(c) (MTDeviceRef, Int32) -> Void
typealias MTDeviceStopFn = @convention(c) (MTDeviceRef) -> Void

final class SwipeTracker {
    private let lock = NSLock()
    var tracking = false
    var triggered = false
    var lockedVertical = false
    var startX: Float = 0
    var startY: Float = 0
    var lastTriggerTime: Double = 0
    let dispatchQueue = DispatchQueue(label: "com.andy.trackpad-mru-swipe.exec")

    @discardableResult
    private func runOmni(_ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/omniwmctl")
        p.arguments = args
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus
        } catch {
            return -1
        }
    }

    private func sendWorkerCommand(_ cmd: String) -> Bool {
        let sockPath = "/tmp/vivaldi_ui.sock"
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        var tv = timeval(tv_sec: 1, tv_usec: 0)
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
        guard res == 0 else { return false }

        let payload = cmd + "\n"
        _ = payload.withCString { Darwin.write(fd, $0, strlen($0)) }
        var buf = [UInt8](repeating: 0, count: 64)
        let n = Darwin.read(fd, &buf, buf.count)
        return n > 0
    }

    func triggerMRU() {
        dispatchQueue.async {
            // Trigger exact same non-empty MRU path as Left Cmd tap (Ctrl+Opt+Cmd+Minus -> init.luau switchPrevNonEmpty).
            if !self.sendWorkerCommand("prev-ws") {
                self.runOmni(["command", "switch-workspace", "back-and-forth"])
            }
        }
    }

    func triggerControlCenter() {
        dispatchQueue.async {
            self.runOmni(["shell", "toggle", "control-center"])
            _ = self.sendWorkerCommand("perf-start")
        }
    }

    func resetGestureState() {
        lock.lock()
        tracking = false
        triggered = false
        lockedVertical = false
        lock.unlock()
    }

    func handleFrame(touches: UnsafeMutablePointer<MTTouch>?, count: Int32, timestamp: Double) {
        lock.lock()
        defer { lock.unlock() }
        var activeCount = 0
        var sumX: Float = 0
        var sumY: Float = 0

        if let touches = touches, count > 0 {
            for i in 0..<Int(count) {
                let t = touches[i]
                // state 4 = touching (3 = starting, 4 = touching, 5 = lifting)
                if t.state == 4 {
                    activeCount += 1
                    sumX += t.normalized.pos.x
                    sumY += t.normalized.pos.y
                }
            }
        }

        if activeCount == 0 {
            tracking = false
            triggered = false
            lockedVertical = false
            return
        }

        if activeCount != 3 {
            // 4-finger swipe (Niri) or 1/2-finger scroll/drag: abort 3-finger tracking
            if activeCount >= 4 {
                triggered = true
            }
            tracking = false
            return
        }

        if triggered || lockedVertical {
            return
        }

        let avgX = sumX / 3.0
        let avgY = sumY / 3.0

        if !tracking {
            tracking = true
            startX = avgX
            startY = avgY
            return
        }

        let dx = avgX - startX
        let dy = avgY - startY
        let adx = abs(dx)
        let ady = abs(dy)

        // 3-finger swipe UP (dy > 0): yield cleanly to macOS native Mission Control
        if dy >= 0.06 && dy > adx * 1.15 {
            lockedVertical = true
            return
        }

        // 3-finger swipe DOWN (dy < 0): toggle unified Control Center + Notifications
        if dy <= -0.09 && (-dy) > adx * 1.5 {
            if timestamp - lastTriggerTime >= 0.40 {
                lastTriggerTime = timestamp
                triggered = true
                triggerControlCenter()
            }
            return
        }

        // Trigger MRU back-and-forth on clear 3-finger horizontal swipe (left or right)
        if adx >= 0.10 && adx > ady * 1.6 {
            if timestamp - lastTriggerTime >= 0.32 {
                lastTriggerTime = timestamp
                triggered = true
                triggerMRU()
            }
        }
    }
}

let tracker = SwipeTracker()

let mtCallback: MTContactCallback = { _, rawTouches, count, timestamp, _ in
    let touches = rawTouches?.assumingMemoryBound(to: MTTouch.self)
    tracker.handleFrame(touches: touches, count: count, timestamp: timestamp)
    return 0
}

guard let handle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW) else {
    fputs("Failed to load MultitouchSupport.framework\n", stderr)
    exit(1)
}

guard let createListSym = dlsym(handle, "MTDeviceCreateList"),
      let registerSym = dlsym(handle, "MTRegisterContactFrameCallback"),
      let startSym = dlsym(handle, "MTDeviceStart") else {
    fputs("Failed to resolve MultitouchSupport symbols\n", stderr)
    exit(1)
}

let mtCreateList = unsafeBitCast(createListSym, to: MTDeviceCreateListFn.self)
let mtRegister = unsafeBitCast(registerSym, to: MTRegisterCallbackFn.self)
let mtStart = unsafeBitCast(startSym, to: MTDeviceStartFn.self)
let mtUnregister: MTRegisterCallbackFn? = dlsym(handle, "MTUnregisterContactFrameCallback").map {
    unsafeBitCast($0, to: MTRegisterCallbackFn.self)
}
let mtStop: MTDeviceStopFn? = dlsym(handle, "MTDeviceStop").map {
    unsafeBitCast($0, to: MTDeviceStopFn.self)
}

final class DeviceManager {
    private var attached: [UInt: AnyObject] = [:]
    private var pendingRefresh: DispatchWorkItem?

    func syncDevices(forceRestart: Bool = false) {
        guard let list = mtCreateList()?.takeRetainedValue() as? [AnyObject] else {
            return
        }
        var current: [UInt: AnyObject] = [:]
        for obj in list {
            let ptr = Unmanaged.passUnretained(obj).toOpaque()
            current[UInt(bitPattern: ptr)] = obj
        }

        // Detach removed devices (or all on wake forceRestart)
        for (key, obj) in attached {
            if forceRestart || current[key] == nil {
                let ptr = Unmanaged.passUnretained(obj).toOpaque()
                mtUnregister?(ptr, mtCallback)
                mtStop?(ptr)
            }
        }
        if forceRestart {
            attached.removeAll()
        }

        // Attach newly discovered devices (e.g., external Bluetooth/USB Magic Trackpad)
        for (key, obj) in current {
            if attached[key] == nil {
                let ptr = Unmanaged.passUnretained(obj).toOpaque()
                mtRegister(ptr, mtCallback)
                mtStart(ptr, 0)
            }
        }
        attached = current
        tracker.resetGestureState()
    }

    func scheduleSync(delay: TimeInterval, forceRestart: Bool = false) {
        pendingRefresh?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.syncDevices(forceRestart: forceRestart)
        }
        pendingRefresh = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
}

let deviceManager = DeviceManager()
deviceManager.syncDevices()

// IOKit hotplug notifications for AppleMultitouchDevice (external Magic Trackpad connect/disconnect)
func drainIterator(_ iter: io_iterator_t) -> Bool {
    var sawAny = false
    while case let svc = IOIteratorNext(iter), svc != 0 {
        sawAny = true
        IOObjectRelease(svc)
    }
    return sawAny
}

var matchedIter: io_iterator_t = 0
var terminatedIter: io_iterator_t = 0
let notifyPort = IONotificationPortCreate(kIOMainPortDefault)
if let notifyPort = notifyPort {
    CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue(), .defaultMode)

    let matchCb: IOServiceMatchingCallback = { _, iter in
        if drainIterator(iter) {
            deviceManager.scheduleSync(delay: 0.4, forceRestart: false)
        }
    }
    let termCb: IOServiceMatchingCallback = { _, iter in
        if drainIterator(iter) {
            deviceManager.scheduleSync(delay: 0.2, forceRestart: false)
        }
    }

    if let matchDict = IOServiceMatching("AppleMultitouchDevice") {
        if IOServiceAddMatchingNotification(notifyPort, kIOMatchedNotification, matchDict, matchCb, nil, &matchedIter) == KERN_SUCCESS {
            _ = drainIterator(matchedIter)
        }
    }
    if let termDict = IOServiceMatching("AppleMultitouchDevice") {
        if IOServiceAddMatchingNotification(notifyPort, kIOTerminatedNotification, termDict, termCb, nil, &terminatedIter) == KERN_SUCCESS {
            _ = drainIterator(terminatedIter)
        }
    }
}

// IOKit system sleep/wake notifications (re-attach trackpads after wake without delaying sleep)
let kMsgCanSystemSleep: UInt32 = 0xe0000270
let kMsgSystemWillSleep: UInt32 = 0xe0000280
let kMsgSystemHasPoweredOn: UInt32 = 0xe0000300

var powerNotifyPort: IONotificationPortRef?
var powerNotifier: io_object_t = 0
var rootPowerPort: io_connect_t = 0

let powerCallback: IOServiceInterestCallback = { _, _, messageType, messageArgument in
    switch messageType {
    case kMsgCanSystemSleep, kMsgSystemWillSleep:
        if rootPowerPort != 0 {
            IOAllowPowerChange(rootPowerPort, Int(bitPattern: messageArgument))
        }
    case kMsgSystemHasPoweredOn:
        deviceManager.scheduleSync(delay: 0.6, forceRestart: true)
    default:
        break
    }
}

rootPowerPort = IORegisterForSystemPower(nil, &powerNotifyPort, powerCallback, &powerNotifier)
if rootPowerPort != 0, let pPort = powerNotifyPort {
    CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(pPort).takeUnretainedValue(), .defaultMode)
}

signal(SIGTERM, SIG_IGN)
signal(SIGINT, SIG_IGN)
let sigQueue = DispatchQueue(label: "com.andy.trackpad-mru-swipe.signals")
let termSrc = DispatchSource.makeSignalSource(signal: SIGTERM, queue: sigQueue)
termSrc.setEventHandler {
    unlink(pidPath)
    _exit(0)
}
termSrc.resume()
let intSrc = DispatchSource.makeSignalSource(signal: SIGINT, queue: sigQueue)
intSrc.setEventHandler {
    unlink(pidPath)
    _exit(0)
}
intSrc.resume()

CFRunLoopRun()
