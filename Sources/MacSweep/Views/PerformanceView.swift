import SwiftUI
import MacSweepCore

struct PerformanceView: View {
    @EnvironmentObject private var appState: AppState

    private let telemetryColumns = [
        GridItem(.flexible(minimum: 280), spacing: 14),
        GridItem(.flexible(minimum: 280), spacing: 14)
    ]

    private let healthColumns = [
        GridItem(.flexible(minimum: 280), spacing: 14),
        GridItem(.flexible(minimum: 280), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerStrip

                Text("Live Performance & Thermals")
                    .font(.headline)

                telemetryGrid

                Text("Hardware Health")
                    .font(.headline)

                healthGrid
            }
            .padding(24)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("System Monitor")
        .onAppear {
            appState.refreshTelemetryNow()
        }
    }

    // MARK: - System Strip

    private var headerStrip: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(appState.metrics.cpu.chipName)
                    .font(.title3.weight(.bold))
                Text("\(appState.metrics.cpu.physicalCores) cores (\(appState.metrics.cpu.logicalCores) threads)  •  \(appState.metrics.gpu.modelName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            thermalPressurePill

            HStack(spacing: 5) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6, height: 6)
                Text("1s Live")
                    .font(.caption2.weight(.semibold))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(.green)
            .liquidGlassCapsule(tint: .green)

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
            .frame(width: 84)
        }
        .padding(16)
        .liquidGlassCard(cornerRadius: 18)
    }

    private var thermalPressurePill: some View {
        let level = appState.metrics.thermalPressure
        let tint: Color = {
            switch level {
            case .nominal: return .green
            case .fair: return .yellow
            case .serious: return .orange
            case .critical: return .red
            }
        }()

        return HStack(spacing: 5) {
            Image(systemName: "flame")
                .font(.caption2)
            Text("Thermal: \(level.rawValue)")
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .foregroundStyle(tint)
        .liquidGlassCapsule(tint: tint)
    }

    // MARK: - 2x2 Live Telemetry Grid

    @ViewBuilder
    private var telemetryGrid: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 14) {
                telemetryGridContent
            }
        } else {
            telemetryGridContent
        }
    }

    private var telemetryGridContent: some View {
        LazyVGrid(columns: telemetryColumns, spacing: 14) {
            cpuCard
            gpuCard
            ramCard
            ssdCard
        }
    }

    private var cpuCard: some View {
        let cpu = appState.metrics.cpu
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("CPU", systemImage: "cpu")
                    .font(.headline)
                    .foregroundStyle(.cyan)
                Spacer()
                TemperatureBadge(celsius: cpu.temperatureCelsius, unit: appState.temperatureUnit)
            }

            HStack(alignment: .firstTextBaseline) {
                Text(String(format: "%.1f%%", cpu.usagePercent))
                    .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                Spacer()
                Text("Load \(String(format: "%.2f / %.2f / %.2f", cpu.loadAverage1m, cpu.loadAverage5m, cpu.loadAverage15m))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            TelemetryProgressBar(fraction: cpu.usagePercent / 100.0, tint: .cyan)

            SparklineView(values: appState.cpuHistory, tint: .cyan)

            HStack {
                Text(String(format: "User %.0f%%", cpu.userPercent))
                Spacer()
                Text(String(format: "System %.0f%%", cpu.systemPercent))
                Spacer()
                Text(String(format: "Idle %.0f%%", cpu.idlePercent))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .liquidGlassCard(cornerRadius: 18)
    }

    private var gpuCard: some View {
        let gpu = appState.metrics.gpu
        let loadVal = gpu.usagePercent ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("GPU", systemImage: "rectangle.3.group")
                    .font(.headline)
                    .foregroundStyle(.indigo)
                Spacer()
                TemperatureBadge(celsius: gpu.temperatureCelsius, unit: appState.temperatureUnit)
            }

            HStack(alignment: .firstTextBaseline) {
                Text(gpu.usagePercent.map { String(format: "%.1f%%", $0) } ?? "N/A")
                    .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                Spacer()
                Text(gpu.modelName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            TelemetryProgressBar(fraction: loadVal / 100.0, tint: .indigo)

            SparklineView(values: appState.gpuHistory, tint: .indigo)

            HStack {
                Text(gpu.usagePercent == nil ? "Accelerator utilization unavailable" : "Active Metal / GPU Engine utilization")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(16)
        .liquidGlassCard(cornerRadius: 18)
    }

    private var ramCard: some View {
        let ram = appState.metrics.ram
        let pressureColor: Color = {
            switch ram.pressure {
            case .normal: return .green
            case .warning: return .orange
            case .critical: return .red
            }
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Memory (RAM)", systemImage: "memorychip")
                    .font(.headline)
                    .foregroundStyle(.blue)
                Spacer()
                TemperatureBadge(
                    celsius: ram.temperatureCelsius,
                    unit: appState.temperatureUnit,
                    suffixTag: ram.isUnifiedSoCTemperature ? "SoC" : nil
                )
                .help(ram.isUnifiedSoCTemperature ? "Unified Memory (SoC thermal zone)" : "Memory temperature")
            }

            HStack(alignment: .firstTextBaseline) {
                Text(String(format: "%.1f%%", ram.usagePercent))
                    .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                Spacer()
                Text("\(TelemetryFormatter.formatBytes(ram.usedBytes)) / \(TelemetryFormatter.formatBytes(ram.totalBytes))")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
            }

            TelemetryProgressBar(fraction: ram.usagePercent / 100.0, tint: .blue)

            SparklineView(values: appState.ramHistory, tint: .blue)

            HStack(spacing: 8) {
                Text("App \(TelemetryFormatter.formatBytes(ram.appBytes))")
                Text("•")
                Text("Wired \(TelemetryFormatter.formatBytes(ram.wiredBytes))")
                Text("•")
                Text("Comp \(TelemetryFormatter.formatBytes(ram.compressedBytes))")
                Spacer()
                Text(ram.pressure.rawValue)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .foregroundStyle(pressureColor)
                    .liquidGlassCapsule(tint: pressureColor)
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(16)
        .liquidGlassCard(cornerRadius: 18)
    }

    private var ssdCard: some View {
        let ssd = appState.metrics.ssd
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("SSD I/O & Storage", systemImage: "internaldrive")
                    .font(.headline)
                    .foregroundStyle(.mint)
                Spacer()
                TemperatureBadge(celsius: ssd.temperatureCelsius, unit: appState.temperatureUnit)
            }

            HStack(alignment: .firstTextBaseline) {
                Text(String(format: "%.1f%%", ssd.loadPercent))
                    .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                Spacer()
                Text("\(ByteFormatter.format(appState.diskUsage.usedBytes)) / \(ByteFormatter.format(appState.diskUsage.totalBytes))")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
            }

            TelemetryProgressBar(fraction: ssd.loadPercent / 100.0, tint: .mint)

            SparklineView(values: appState.ssdHistory, tint: .mint)

            HStack {
                Label(TelemetryFormatter.throughput(ssd.readBytesPerSecond), systemImage: "arrow.down")
                    .foregroundStyle(.cyan)
                Spacer()
                Label(TelemetryFormatter.throughput(ssd.writeBytesPerSecond), systemImage: "arrow.up")
                    .foregroundStyle(.orange)
                Spacer()
                Text("\(Int((ssd.readIOPS + ssd.writeIOPS).rounded())) IOPS")
                    .foregroundStyle(.secondary)
            }
            .font(.caption.monospacedDigit())
        }
        .padding(16)
        .liquidGlassCard(cornerRadius: 18)
    }

    // MARK: - Hardware Health Section

    @ViewBuilder
    private var healthGrid: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 14) {
                healthGridContent
            }
        } else {
            healthGridContent
        }
    }

    private var healthGridContent: some View {
        LazyVGrid(columns: healthColumns, spacing: 14) {
            ssdHealthCard
            batteryHealthCard
        }
    }

    private var ssdHealthCard: some View {
        let smart = appState.ssdHealth
        let statusTint: Color = {
            switch smart.status.lowercased() {
            case "verified", "ok": return .green
            case "warning": return .orange
            case "critical", "failing": return .red
            default: return .secondary
            }
        }()

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Label("SSD Health (SMART)", systemImage: "checkmark.shield")
                        .font(.headline)
                        .foregroundStyle(.mint)
                    Text(smart.modelName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Text(smart.status)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(statusTint)
                    .liquidGlassCapsule(tint: statusTint)

                Button {
                    appState.refreshHardwareHealth()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .liquidGlassButton()
                .controlSize(.small)
                .disabled(appState.isRefreshingHealth)
                .help("Refresh SMART & Battery health")
            }

            if smart.isAvailable {
                if let healthPct = smart.healthPercent {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("\(healthPct)% Remaining Life")
                                .font(.title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(healthPct >= 80 ? .green : (healthPct >= 40 ? .orange : .red))
                            Spacer()
                            if let used = smart.percentageUsed, let spare = smart.availableSparePercent {
                                Text("\(used)% Wear  •  \(spare)% Spare")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        TelemetryProgressBar(
                            fraction: Double(healthPct) / 100.0,
                            tint: healthPct >= 80 ? .green : (healthPct >= 40 ? .orange : .red),
                            height: 8
                        )
                    }
                } else {
                    Text("SMART status reported as \(smart.status). Detailed NVMe wear counters are unavailable on this controller.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    healthStat(
                        label: "SMART Temp",
                        value: appState.temperatureUnit.format(smart.temperatureCelsius ?? appState.metrics.ssd.temperatureCelsius)
                    )
                    healthStat(
                        label: "Data Written",
                        value: smart.totalBytesWritten.map { TelemetryFormatter.formatStorageBytes($0) } ?? "—"
                    )
                    healthStat(
                        label: "Data Read",
                        value: smart.totalBytesRead.map { TelemetryFormatter.formatStorageBytes($0) } ?? "—"
                    )
                    healthStat(
                        label: "Power-On Hours",
                        value: smart.powerOnHours.map { "\($0) hrs" } ?? "—"
                    )
                    healthStat(
                        label: "Power Cycles",
                        value: smart.powerCycles.map { "\($0)" } ?? "—"
                    )
                    healthStat(
                        label: "Media Errors",
                        value: smart.mediaErrors.map { "\($0)" } ?? "—"
                    )
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("NVMe SMART counters unavailable")
                        .font(.subheadline.weight(.medium))
                    Text("Storage health telemetry requires direct NVMe hardware access and is not exposed inside virtual machines or some external enclosures.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .liquidGlassCard(cornerRadius: 18)
    }

    private var batteryHealthCard: some View {
        let batt = appState.batteryHealth
        let conditionTint: Color = batt.condition.lowercased().contains("normal") ? .green : .orange

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Battery Health", systemImage: batt.isCharging ? "battery.100.bolt" : "battery.100")
                        .font(.headline)
                        .foregroundStyle(.green)
                    Text(
                        batt.isPresent
                            ? "\(batt.chargePercent)% • \(batt.isCharging ? "Charging" : (batt.fullyCharged ? "Fully Charged" : (batt.externalConnected ? "On Power Adapter" : "On Battery")))"
                            : "Desktop Mac • Connected to AC Power"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if batt.isPresent {
                    TemperatureBadge(celsius: batt.temperatureCelsius, unit: appState.temperatureUnit)
                    Text(batt.condition)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .foregroundStyle(conditionTint)
                        .liquidGlassCapsule(tint: conditionTint)
                }
            }

            if batt.isPresent {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(batt.healthPercent.map { String(format: "%.0f%% Max Capacity", $0) } ?? "Capacity Unavailable")
                            .font(.title3.weight(.bold).monospacedDigit())
                            .foregroundStyle((batt.healthPercent ?? 100) >= 80 ? .green : .orange)
                        Spacer()
                        Text("\(batt.cycleCount) / 1,000 cycles")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    TelemetryProgressBar(
                        fraction: (batt.healthPercent ?? 0) / 100.0,
                        tint: (batt.healthPercent ?? 100) >= 80 ? .green : .orange,
                        height: 8
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Cycle Wear Guideline")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(min(100, Int((Double(batt.cycleCount) / 1000.0 * 100).rounded())))% of rated 1,000 cycles")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    TelemetryProgressBar(
                        fraction: Double(batt.cycleCount) / 1000.0,
                        tint: batt.cycleCount >= 800 ? .orange : .cyan,
                        height: 5
                    )
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    healthStat(
                        label: "Cycle Count",
                        value: "\(batt.cycleCount)"
                    )
                    healthStat(
                        label: "Full / Design",
                        value: {
                            if let maxC = batt.maxCapacityMAh, let desC = batt.designCapacityMAh {
                                return "\(maxC) / \(desC) mAh"
                            }
                            return "—"
                        }()
                    )
                    healthStat(
                        label: "Power / Time",
                        value: {
                            if let watts = batt.powerWatts {
                                return String(format: "%.1f W", abs(watts))
                            }
                            if let mins = batt.timeRemainingMinutes {
                                return "\(mins / 60)h \(mins % 60)m"
                            }
                            return "—"
                        }()
                    )
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No Internal Battery Detected")
                        .font(.subheadline.weight(.medium))
                    Text("Cycle count and battery health apply to MacBook models with an internal rechargeable battery.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .liquidGlassCard(cornerRadius: 18)
    }

    private func healthStat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .liquidGlassCard(cornerRadius: 10)
    }
}
