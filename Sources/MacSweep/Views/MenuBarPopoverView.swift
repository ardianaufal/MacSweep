import SwiftUI
import AppKit
import MacSweepCore

struct MenuBarPopoverView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openWindow) private var openWindow

    private let tileColumns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Storage Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(appState.diskUsage.volumeName)
                        .font(.headline)
                    Text("Live storage & performance")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Picker("Unit", selection: Binding(
                    get: { appState.temperatureUnit },
                    set: { appState.setTemperatureUnit($0) }
                )) {
                    ForEach(TemperatureUnit.allCases) { unit in
                        Text(unit.rawValue).tag(unit)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.mini)
                .frame(width: 64)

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

            // Disk Usage Bar
            VStack(alignment: .leading, spacing: 5) {
                TelemetryProgressBar(fraction: appState.diskUsage.usedFraction, tint: .cyan, height: 7)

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

            // Live 2x2 CPU / GPU / RAM / SSD Performance Grid
            LazyVGrid(columns: tileColumns, spacing: 8) {
                telemetryTile(
                    icon: "cpu",
                    title: "CPU",
                    value: String(format: "%.0f%%", appState.metrics.cpu.usagePercent),
                    subtitle: "Load \(String(format: "%.2f", appState.metrics.cpu.loadAverage1m))",
                    tempCelsius: appState.metrics.cpu.temperatureCelsius,
                    fraction: appState.metrics.cpu.usagePercent / 100.0,
                    tint: .cyan
                )

                telemetryTile(
                    icon: "rectangle.3.group",
                    title: "GPU",
                    value: appState.metrics.gpu.usagePercent.map { String(format: "%.0f%%", $0) } ?? "N/A",
                    subtitle: appState.metrics.gpu.modelName,
                    tempCelsius: appState.metrics.gpu.temperatureCelsius,
                    fraction: (appState.metrics.gpu.usagePercent ?? 0) / 100.0,
                    tint: .indigo
                )

                telemetryTile(
                    icon: "memorychip",
                    title: "RAM",
                    value: String(format: "%.0f%%", appState.metrics.ram.usagePercent),
                    subtitle: "\(TelemetryFormatter.formatBytes(appState.metrics.ram.usedBytes)) / \(TelemetryFormatter.formatBytes(appState.metrics.ram.totalBytes))",
                    tempCelsius: appState.metrics.ram.temperatureCelsius,
                    tempTag: appState.metrics.ram.isUnifiedSoCTemperature ? "SoC" : nil,
                    fraction: appState.metrics.ram.usagePercent / 100.0,
                    tint: .blue
                )

                telemetryTile(
                    icon: "internaldrive",
                    title: "SSD",
                    value: String(format: "%.0f%%", appState.metrics.ssd.loadPercent),
                    subtitle: "↓\(TelemetryFormatter.throughput(appState.metrics.ssd.readBytesPerSecond)) ↑\(TelemetryFormatter.throughput(appState.metrics.ssd.writeBytesPerSecond))",
                    tempCelsius: appState.metrics.ssd.temperatureCelsius,
                    fraction: appState.metrics.ssd.loadPercent / 100.0,
                    tint: .mint
                )
            }

            // Hardware Health Strip (SSD SMART + Battery Health)
            HStack(spacing: 8) {
                ssdHealthTile
                batteryHealthTile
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

            // Quick Actions
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        openMainWindow(destination: .dashboard)
                    } label: {
                        Label("Open MacSweep", systemImage: "macwindow")
                            .frame(maxWidth: .infinity)
                    }
                    .liquidGlassButton(prominent: true, tint: .blue)

                    Button {
                        openMainWindow(destination: .performance)
                    } label: {
                        Label("Monitor", systemImage: "gauge.medium")
                            .frame(maxWidth: .infinity)
                    }
                    .liquidGlassButton()
                }

                HStack(spacing: 8) {
                    Button {
                        openMainWindow(destination: .dashboard)
                        appState.runSmartScan()
                    } label: {
                        Label(appState.isScanning ? "Scanning…" : "Smart Scan", systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                    .liquidGlassButton()
                    .disabled(appState.isScanning || appState.isCleaning)

                    Button {
                        openMainWindow(destination: .dashboard)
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
                    .frame(width: 150)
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

                Text("v1.5.0")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .frame(width: 320)
        .onAppear {
            appState.isPopoverVisible = true
            appState.refreshTelemetryNow()
        }
        .onDisappear {
            appState.isPopoverVisible = false
        }
    }

    private func telemetryTile(
        icon: String,
        title: String,
        value: String,
        subtitle: String,
        tempCelsius: Double?,
        tempTag: String? = nil,
        fraction: Double,
        tint: Color
    ) -> some View {
        Button {
            openMainWindow(destination: .performance)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.caption2)
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(appState.temperatureUnit.format(tempCelsius) + (tempTag != nil && tempCelsius != nil ? " \(tempTag!)" : ""))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(tempCelsius == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(TelemetryTint.temperature(tempCelsius)))
                }

                Text(value)
                    .font(.system(.callout, design: .rounded).weight(.bold).monospacedDigit())

                TelemetryProgressBar(fraction: fraction, tint: tint, height: 4)

                Text(subtitle)
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlassCard(cornerRadius: 12, interactive: true)
        }
        .buttonStyle(.plain)
    }

    private var ssdHealthTile: some View {
        let smart = appState.ssdHealth
        let statusTint: Color = {
            switch smart.status.lowercased() {
            case "verified", "ok": return .green
            case "warning": return .orange
            case "critical", "failing": return .red
            default: return .secondary
            }
        }()

        return Button {
            openMainWindow(destination: .performance)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.shield")
                        .font(.caption2)
                        .foregroundStyle(statusTint)
                    Text("SSD Health")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                if let pct = smart.healthPercent {
                    Text("\(pct)% • \(smart.status)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(statusTint)
                } else {
                    Text(smart.status)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(statusTint)
                }
                Text(smart.modelName)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlassCard(cornerRadius: 12, interactive: true)
        }
        .buttonStyle(.plain)
    }

    private var batteryHealthTile: some View {
        let batt = appState.batteryHealth
        let healthTint: Color = (batt.healthPercent ?? 100) >= 80 ? .green : .orange

        return Button {
            openMainWindow(destination: .performance)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: batt.isPresent ? (batt.isCharging ? "battery.100.bolt" : "battery.100") : "powerplug")
                        .font(.caption2)
                        .foregroundStyle(batt.isPresent ? healthTint : .secondary)
                    Text("Battery")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if batt.isPresent, let temp = batt.temperatureCelsius {
                        Text(appState.temperatureUnit.format(temp))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(TelemetryTint.temperature(temp))
                    }
                }
                if batt.isPresent {
                    let pctText = batt.healthPercent.map { String(format: "%.0f%%", $0) } ?? "—"
                    Text("\(pctText) • \(batt.cycleCount) cyc")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(healthTint)
                    Text("\(batt.chargePercent)% \(batt.isCharging ? "Charging" : (batt.externalConnected ? "AC" : "Battery"))")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("AC Power")
                        .font(.caption.weight(.bold))
                    Text("No battery")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlassCard(cornerRadius: 12, interactive: true)
        }
        .buttonStyle(.plain)
    }

    private func openMainWindow(destination: SidebarDestination? = nil) {
        if let destination {
            appState.selection = destination
        }
        NSApplication.shared.setActivationPolicy(.regular)
        openWindow(id: "main")
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
