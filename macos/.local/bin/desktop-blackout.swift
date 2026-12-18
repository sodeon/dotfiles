import AppKit
import CoreGraphics
import Foundation

final class BlackoutApp: NSObject, NSApplicationDelegate {
    private var windows: [NSWindow] = []
    private var sigTermSource: DispatchSourceSignal?
    private var sigIntSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        rebuildWindows()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        signal(SIGTERM, SIG_IGN)
        signal(SIGINT, SIG_IGN)

        let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        term.setEventHandler { NSApp.terminate(nil) }
        term.resume()
        sigTermSource = term

        let intr = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        intr.setEventHandler { NSApp.terminate(nil) }
        intr.resume()
        sigIntSource = intr
    }

    @objc private func screensChanged() {
        rebuildWindows()
    }

    private func rebuildWindows() {
        for win in windows {
            win.orderOut(nil)
            win.close()
        }
        windows.removeAll()

        let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        for screen in NSScreen.screens {
            let win = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.setFrame(screen.frame, display: true)
            win.backgroundColor = .black
            win.isOpaque = true
            win.hasShadow = false
            win.ignoresMouseEvents = true
            win.level = desktopLevel
            win.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            win.isReleasedWhenClosed = false
            win.orderFrontRegardless()
            windows.append(win)
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let delegate = BlackoutApp()
app.delegate = delegate
app.run()
