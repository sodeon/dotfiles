import AppKit
import Foundation
import IOKit.ps

func getBatteryString() -> String {
    guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
        return ""
    }
    for ps in list {
        guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
              let cur = desc[kIOPSCurrentCapacityKey as String] as? Int else {
            continue
        }
        let maxCap = (desc[kIOPSMaxCapacityKey as String] as? Int) ?? 100
        let pct = maxCap > 0 ? Int((Double(cur) * 100.0 / Double(maxCap)).rounded()) : cur
        let charging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
        return charging ? "  +\(pct)%" : "  \(pct)%"
    }
    return ""
}

func showHUD() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "MMM d  HH:mm:ss"
    let text = df.string(from: Date()) + getBatteryString()

    let font = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .regular)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.white,
    ]
    let textSize = NSAttributedString(string: text, attributes: attrs).size()

    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
    guard let screen = screen else { return }

    let textW = ceil(textSize.width) + 6
    let textH = ceil(textSize.height)
    let panelW = textW + 10
    let barH = max(screen.frame.maxY - screen.visibleFrame.maxY, 29)
    let panelH = min(max(textH + 6, 25), barH)
    let x = screen.frame.maxX - panelW - 6
    let y = screen.frame.maxY - panelH - floor((barH - panelH) / 2)

    let panel = NSPanel(
        contentRect: NSRect(x: x, y: y, width: panelW, height: panelH),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    panel.appearance = NSAppearance(named: .darkAqua)
    // OmniWM overlappingMenuBar sits at layer 101 (popUpMenu); 102 renders cleanly above it.
    panel.level = NSWindow.Level(rawValue: 102)
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true

    let container = NSView(frame: NSRect(x: 0, y: 0, width: panelW, height: panelH))
    container.wantsLayer = true
    container.layer?.backgroundColor = NSColor.black.cgColor
    container.layer?.cornerRadius = 6
    container.layer?.masksToBounds = true

    let label = NSTextField(frame: NSRect(x: 5, y: floor((panelH - textH) / 2), width: textW, height: textH))
    label.isBezeled = false
    label.drawsBackground = false
    label.isEditable = false
    label.isSelectable = false
    label.textColor = .white
    label.font = font
    label.stringValue = text
    label.cell?.wraps = false
    label.cell?.isScrollable = true

    container.addSubview(label)
    panel.contentView = container
    panel.orderFrontRegardless()

    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = 0.0
        }, completionHandler: {
            app.terminate(nil)
        })
    }

    app.run()
}

let pidFile = "/tmp/peek_status_hud.pid"

if CommandLine.arguments.contains("--worker") {
    try? "\(ProcessInfo.processInfo.processIdentifier)".write(toFile: pidFile, atomically: true, encoding: .utf8)
    showHUD()
} else {
    // Replace any previous HUD immediately so rapid taps refresh cleanly.
    if let oldStr = try? String(contentsOfFile: pidFile, encoding: .utf8),
       let oldPid = Int32(oldStr.trimmingCharacters(in: .whitespacesAndNewlines)),
       oldPid > 1 {
        kill(oldPid, SIGTERM)
    }
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    proc.arguments = ["--worker"]
    proc.standardInput = FileHandle.nullDevice
    proc.standardOutput = FileHandle.nullDevice
    proc.standardError = FileHandle.nullDevice
    try? proc.run()
}
