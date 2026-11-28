import SwiftUI
import MacSweepCore

struct DashboardView: View {
    @EnvironmentObject private var appState: AppState

    private let columns = [
        GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !appState.hasFullDiskAccess {
                    FullDiskAccessBanner(
                        onOpenSettings: { appState.openFullDiskAccessSettings() },
                        onRefresh: { appState.refreshDiskStatus() }
                    )
                }

                heroCard

                if appState.isScanning {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            ProgressView()
                                .controlSize(.small)
                            Text(appState.scanStatusText)
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(Int(appState.scanProgress * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: appState.scanProgress)
                            .progressViewStyle(.linear)
                    }
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Cleanup Categories")
                        .font(.headline)

                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(CleanupCategory.allCases) { category in
                            categoryCard(for: category)
                        }
                    }
                }
            }
            .padding(24)
        }
        .navigationTitle("Smart Scan")
    }

    private var heroCard: some View {
        HStack(spacing: 28) {
            DiskRingView(
                diskUsage: appState.diskUsage,
                reclaimableBytes: appState.totalSelectedBytes
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(appState.diskUsage.volumeName)
                        .font(.title2.weight(.bold))

                    if appState.isDryRun {
                        Text("DRY-RUN")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.blue.opacity(0.16)))
                            .foregroundStyle(.blue)
                    }
                }

                HStack(spacing: 20) {
                    statBlock(title: "Used", value: ByteFormatter.format(appState.diskUsage.usedBytes), color: .primary)
                    statBlock(title: "Available", value: ByteFormatter.format(appState.diskUsage.availableBytes), color: .secondary)
                    statBlock(
                        title: "Selected to Clean",
                        value: ByteFormatter.format(appState.totalSelectedBytes),
                        color: appState.totalSelectedBytes > 0 ? .green : .secondary
                    )
                }

                HStack(spacing: 12) {
                    Button {
                        appState.runSmartScan()
                    } label: {
                        Label(appState.hasCompletedSmartScan ? "Rescan Mac" : "Start Smart Scan", systemImage: "sparkles")
                            .frame(minWidth: 140)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(appState.isScanning || appState.isCleaning)

                    if appState.totalSelectedCount > 0 {
                        Button {
                            appState.requestCleanSelectedJunk()
                        } label: {
                            Label(
                                appState.isDryRun
                                ? "Simulate Clean (\(ByteFormatter.format(appState.totalSelectedBytes)))"
                                : "Clean \(ByteFormatter.format(appState.totalSelectedBytes))",
                                systemImage: appState.isDryRun ? "eye" : "trash"
                            )
                        }
                        .buttonStyle(.bordered)
                        .tint(.green)
                        .controlSize(.large)
                        .disabled(appState.isScanning || appState.isCleaning)
                    }
                }
                .padding(.top, 4)
            }

            Spacer()
        }
        .padding(22)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.regularMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
    }

    private func statBlock(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.headline, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
        }
    }

    private func categoryCard(for category: CleanupCategory) -> some View {
        let items = appState.itemsByCategory[category] ?? []
        let total = appState.totalBytes(for: category)
        let selected = appState.selectedBytes(for: category)

        return Button {
            appState.selection = .category(category)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: category.systemImage)
                        .font(.title3)
                        .foregroundStyle(.blue)
                        .frame(width: 30, height: 30)
                        .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))

                    Spacer()

                    SafetyBadge(level: category.safetyLevel)
                }

                Text(category.rawValue)
                    .font(.headline)
                    .foregroundStyle(.primary)

                Text(category.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                HStack {
                    if appState.hasCompletedSmartScan {
                        Text(ByteFormatter.format(total))
                            .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                            .foregroundStyle(total > 0 ? .primary : .secondary)
                        Spacer()
                        Text("\(items.count) item(s)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if selected > 0 && selected != total {
                            Text("• \(ByteFormatter.format(selected)) selected")
                                .font(.caption2)
                                .foregroundStyle(.green)
                        }
                    } else {
                        Text("Not scanned yet")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 144, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}
