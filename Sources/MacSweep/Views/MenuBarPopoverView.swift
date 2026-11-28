import SwiftUI
import AppKit
import MacSweepCore

struct MenuBarPopoverView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(appState.diskUsage.volumeName)
                        .font(.headline)
                    Text("Live storage monitor")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                    Text("1s")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .foregroundStyle(.green)
                .liquidGlassCapsule(tint: .green)
            }

            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.12))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [.cyan, .blue, .indigo],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(8, geo.size.width * appState.diskUsage.usedFraction))
                            .animation(.easeInOut(duration: 0.35), value: appState.diskUsage.usedFraction)
                    }
                }
                .frame(height: 8)

                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Available")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(ByteFormatter.format(appState.diskUsage.availableBytes))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(.cyan)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 1) {
                        Text("Used of \(ByteFormatter.format(appState.diskUsage.totalBytes))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(ByteFormatter.format(appState.diskUsage.usedBytes))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                }
            }

            if appState.totalSelectedBytes > 0 {
                HStack {
                    Image(systemName: "sparkles")
                        .foregroundStyle(.green)
                    Text("Ready to clean:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(ByteFormatter.format(appState.totalSelectedBytes))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.green)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .liquidGlassCard(cornerRadius: 10, tint: .green)
            }

            Divider()
                .opacity(0.4)

            VStack(spacing: 8) {
                Button {
                    openMainWindow()
                } label: {
                    Label("Open MacSweep", systemImage: "macwindow")
                        .frame(maxWidth: .infinity)
                }
                .liquidGlassButton(prominent: true, tint: .blue)

                HStack(spacing: 8) {
                    Button {
                        openMainWindow()
                        appState.runSmartScan()
                    } label: {
                        Label(appState.isScanning ? "Scanning…" : "Smart Scan", systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .liquidGlassButton()
                    .disabled(appState.isScanning || appState.isCleaning)

                    Button {
                        openMainWindow()
                        if appState.totalSelectedCount > 0 {
                            appState.requestCleanSelectedJunk()
                        } else {
                            appState.runSmartScan(thenPromptClean: true)
                        }
                    } label: {
                        Label(
                            appState.totalSelectedCount > 0
                                ? (appState.isDryRun ? "Simulate" : "Clean")
                                : "Clean…",
                            systemImage: appState.isDryRun ? "eye" : "trash"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .liquidGlassButton(
                        prominent: appState.totalSelectedCount > 0,
                        tint: appState.isDryRun ? .blue : .green
                    )
                    .disabled(appState.isScanning || appState.isCleaning)
                    .help(
                        appState.totalSelectedCount > 0
                            ? "Clean \(ByteFormatter.format(appState.totalSelectedBytes)) of selected junk"
                            : "Scan and clean detected junk"
                    )
                }
            }

            Divider()
                .opacity(0.4)

            VStack(alignment: .leading, spacing: 8) {
                Toggle(
                    "Launch on login",
                    isOn: Binding(
                        get: { appState.launchAtLogin },
                        set: { appState.setLaunchAtLogin($0) }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.caption)

                HStack {
                    Text("⌘Q behavior")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker(
                        "⌘Q behavior",
                        selection: Binding(
                            get: { appState.commandQBehavior },
                            set: { appState.setCommandQBehavior($0) }
                        )
                    ) {
                        ForEach(CommandQBehavior.allCases) { behavior in
                            Text(behavior.title).tag(behavior)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 145)
                }

                if let error = appState.loginItemError {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()
                .opacity(0.4)

            HStack {
                Button("Quit Completely") {
                    appState.quitCompletely()
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)

                Spacer()

                Text("v1.4.0")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .frame(width: 280)
    }

    private func openMainWindow() {
        NSApplication.shared.setActivationPolicy(.regular)
        openWindow(id: "main")
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
