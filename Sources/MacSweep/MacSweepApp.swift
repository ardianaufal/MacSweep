import SwiftUI
import AppKit
import MacSweepCore

@main
struct MacSweepApp: App {
    @StateObject private var appState = AppState()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("MacSweep", id: "main") {
            ContentView()
                .environmentObject(appState)
                .frame(minWidth: 920, minHeight: 620)
                .liquidGlassWindowBackground()
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1080, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Sweep") {
                Button("Run Smart Scan") {
                    appState.runSmartScan()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(appState.isScanning || appState.isCleaning)

                Toggle("Dry-Run Mode (Preview Only)", isOn: $appState.isDryRun)
                    .keyboardShortcut("d", modifiers: [.command, .shift])

                Divider()

                Button("Open Full Disk Access Settings…") {
                    appState.openFullDiskAccessSettings()
                }
            }
        }

        MenuBarExtra {
            MenuBarPopoverView()
                .environmentObject(appState)
        } label: {
            Text(appState.menuBarFreeSpaceText)
                .monospacedDigit()
        }
        .menuBarExtraStyle(.window)
    }
}
