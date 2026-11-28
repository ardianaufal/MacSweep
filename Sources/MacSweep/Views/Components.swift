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
            // Soft inner glass well
            Circle()
                .fill(.ultraThinMaterial)
                .frame(width: 122, height: 122)
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.35), Color.white.opacity(0.05)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )

            Circle()
                .stroke(Color.primary.opacity(0.10), lineWidth: 15)

            Circle()
                .trim(from: 0, to: diskUsage.usedFraction)
                .stroke(
                    AngularGradient(
                        colors: [.cyan, .blue, .indigo, .cyan],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 15, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: Color.cyan.opacity(0.35), radius: 8)
                .animation(.easeInOut(duration: 0.5), value: diskUsage.usedFraction)

            if reclaimableFraction > 0.002 {
                Circle()
                    .trim(
                        from: max(0, diskUsage.usedFraction - reclaimableFraction),
                        to: diskUsage.usedFraction
                    )
                    .stroke(
                        Color.mint,
                        style: StrokeStyle(lineWidth: 15, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: Color.mint.opacity(0.45), radius: 6)
                    .animation(.easeInOut(duration: 0.5), value: reclaimableFraction)
            }

            VStack(spacing: 3) {
                Text(ByteFormatter.format(diskUsage.availableBytes))
                    .font(.system(size: 19, weight: .bold, design: .rounded).monospacedDigit())
                Text("Available")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("of \(ByteFormatter.format(diskUsage.totalBytes))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 158, height: 158)
    }
}

struct SafetyBadge: View {
    let level: SafetyLevel

    var body: some View {
        Text(level.rawValue)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(level == .safe ? .green : .orange)
            .liquidGlassCapsule(tint: level == .safe ? .green : .orange)
    }
}

struct FullDiskAccessBanner: View {
    let onOpenSettings: () -> Void
    let onRefresh: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield.fill")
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
            .liquidGlassButton()
            .controlSize(.small)

            Button("Open Settings") {
                onOpenSettings()
            }
            .liquidGlassButton(prominent: true, tint: .orange)
            .controlSize(.small)
        }
        .padding(14)
        .liquidGlassCard(cornerRadius: 16, tint: .orange)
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
                .shadow(color: (summary.wasDryRun ? Color.blue : Color.green).opacity(0.35), radius: 10)

            Text(summary.wasDryRun ? "Dry-Run Complete" : "Sweep Complete!")
                .font(.title2.weight(.bold))

            VStack(spacing: 6) {
                Text(ByteFormatter.format(summary.bytesReclaimed))
                    .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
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
                .padding(12)
                .liquidGlassCard(cornerRadius: 12, tint: .orange)
            }

            Button("Done") {
                dismiss()
            }
            .liquidGlassButton(prominent: true, tint: .blue)
            .keyboardShortcut(.defaultAction)
        }
        .padding(24)
        .frame(width: 420)
        .background(LiquidGlassBackdrop())
    }
}
