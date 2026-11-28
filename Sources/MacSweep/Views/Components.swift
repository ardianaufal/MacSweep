import SwiftUI
import MacSweepCore

struct DiskRingView: View {
    let diskUsage: DiskUsageInfo
    let reclaimableBytes: Int64

    private var reclaimableFraction: Double {
        guard diskUsage.totalBytes > 0 else { return 0 }
        return min(Double(reclaimableBytes) / Double(diskUsage.totalBytes), diskUsage.usedFraction)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.08), lineWidth: 16)

            Circle()
                .trim(from: 0, to: diskUsage.usedFraction)
                .stroke(
                    AngularGradient(
                        colors: [.blue, .cyan, .indigo],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 16, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.5), value: diskUsage.usedFraction)

            if reclaimableFraction > 0.002 {
                Circle()
                    .trim(
                        from: max(0, diskUsage.usedFraction - reclaimableFraction),
                        to: diskUsage.usedFraction
                    )
                    .stroke(
                        Color.green,
                        style: StrokeStyle(lineWidth: 16, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.5), value: reclaimableFraction)
            }

            VStack(spacing: 4) {
                Text(ByteFormatter.format(diskUsage.availableBytes))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text("Available")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("of \(ByteFormatter.format(diskUsage.totalBytes))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 156, height: 156)
    }
}

struct SafetyBadge: View {
    let level: SafetyLevel

    var body: some View {
        Text(level.rawValue)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(level == .safe ? Color.green.opacity(0.15) : Color.orange.opacity(0.16))
            )
            .foregroundStyle(level == .safe ? .green : .orange)
    }
}

struct FullDiskAccessBanner: View {
    let onOpenSettings: () -> Void
    let onRefresh: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield")
                .font(.title3)
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Full Disk Access Recommended")
                    .font(.subheadline.weight(.semibold))
                Text("Grant Full Disk Access in System Settings so MacSweep can inspect Safari caches and Trash.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Refresh") {
                onRefresh()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button("Open Settings") {
                onOpenSettings()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.09))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.orange.opacity(0.25), lineWidth: 1)
                )
        )
    }
}

struct CleanResultSheet: View {
    let summary: CleanSummary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: summary.wasDryRun ? "eye.circle.fill" : "checkmark.seal.fill")
                .font(.system(size: 48))
                .foregroundStyle(summary.wasDryRun ? .blue : .green)

            Text(summary.wasDryRun ? "Dry-Run Complete" : "Sweep Complete!")
                .font(.title2.weight(.bold))

            VStack(spacing: 6) {
                Text(ByteFormatter.format(summary.bytesReclaimed))
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(summary.wasDryRun ? .blue : .green)

                Text(
                    summary.wasDryRun
                    ? "Would be reclaimed across \(summary.itemsCleaned) item(s) — no files were modified."
                    : "\(summary.itemsCleaned) item(s) \(summary.movedToTrash ? "moved to Trash" : "permanently removed")."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }

            if !summary.failures.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(summary.failures.count) item(s) could not be removed:")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(summary.failures) { failure in
                                Text("• \(URL(fileURLWithPath: failure.path).lastPathComponent): \(failure.reason)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 110)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            }

            Button("Done") {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
        .padding(24)
        .frame(width: 420)
    }
}
