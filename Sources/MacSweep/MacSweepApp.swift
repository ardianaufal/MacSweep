import SwiftUI
import AppKit
import MacSweepCore

@main
struct MacSweepApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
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
                .onAppear {
                    wireDelegate()
                }
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1080, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appTermination) {
                Button("Quit MacSweep") {
                    wireDelegate()
                    appState.handleCommandQ()
                }
                .keyboardShortcut("q", modifiers: .command)
            }
            CommandMenu("Sweep") {
                Button("System Monitor") {
                    appState.selection = .performance
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("Run Smart Scan") {
                    appState.runSmartScan()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(appState.isScanning || appState.isCleaning)

                Toggle("Dry-Run Mode (Preview Only)", isOn: $appState.isDryRun)
                    .keyboardShortcut("d", modifiers: [.command, .shift])

                Divider()

                Toggle(
                    "Launch on Login",
                    isOn: Binding(
                        get: { appState.launchAtLogin },
                        set: { appState.setLaunchAtLogin($0) }
                    )
                )

                Button("Open Full Disk Access Settings…") {
                    appState.openFullDiskAccessSettings()
                }
            }
        }

        MenuBarExtra {
            MenuBarPopoverView()
                .environmentObject(appState)
                .onAppear {
                    wireDelegate()
                }
        } label: {
            Text(appState.menuBarFreeSpaceText)
                .monospacedDigit()
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(appState)
                .onAppear {
                    wireDelegate()
                }
        }
    }

    private func wireDelegate() {
        appDelegate.appState = appState
        appState.appDelegate = appDelegate
    }
}
