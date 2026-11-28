import AppKit
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    var allowCompleteTermination: Bool = false

    private var windowCloseObserver: NSObjectProtocol?
    private var powerOffObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Never block macOS shutdown, restart, or logout.
        powerOffObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.allowCompleteTermination = true
            }
        }

        // When the user clicks the red close (×) button on the main window,
        // automatically hide MacSweep to the menu bar instead of quitting.
        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let closingWindow = notification.object as? NSWindow,
                  closingWindow.canBecomeMain else { return }

            DispatchQueue.main.async {
                let hasOtherMainWindow = NSApp.windows.contains { window in
                    window != closingWindow && window.isVisible && window.canBecomeMain
                }
                if !hasOtherMainWindow {
                    NSApp.setActivationPolicy(.accessory)
                }
                _ = self
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if allowCompleteTermination {
            return .terminateNow
        }
        if let appState {
            appState.handleCommandQ()
            return .terminateCancel
        }
        return .terminateNow
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }
}
