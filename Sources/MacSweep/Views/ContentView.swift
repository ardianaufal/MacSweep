import SwiftUI
import MacSweepCore

struct ContentView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        NavigationSplitView {
            List(selection: $appState.selection) {
                Section("Overview") {
                    Label("Smart Scan", systemImage: "sparkles")
                        .tag(SidebarDestination.dashboard)

                    HStack {
                        Label("System Monitor", systemImage: "gauge.medium")
                        Spacer()
                        Text("\(Int(appState.metrics.cpu.usagePercent.rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .tag(SidebarDestination.performance)
                }

                Section("Cleanup Categories") {
                    ForEach(CleanupCategory.allCases) { category in
                        HStack {
                            Label(category.rawValue, systemImage: category.systemImage)
                            Spacer()
                            let bytes = appState.totalBytes(for: category)
                            if bytes > 0 {
                                Text(ByteFormatter.format(bytes))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tag(SidebarDestination.category(category))
                    }
                }

                Section("Tools") {
                    Label("Large & Old Files", systemImage: "doc.badge.clock")
                        .tag(SidebarDestination.largeFiles)

                    Label("App Uninstaller", systemImage: "app.badge.checkmark")
                        .tag(SidebarDestination.uninstaller)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 220, ideal: 245, max: 290)
        } detail: {
            ZStack {
                LiquidGlassBackdrop()

                Group {
                    switch appState.selection {
                    case .dashboard:
                        DashboardView()
                    case .performance:
                        PerformanceView()
                    case .category(let category):
                        CategoryDetailView(category: category)
                    case .largeFiles:
                        LargeFilesView()
                    case .uninstaller:
                        AppUninstallerView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .overlay {
                if appState.isCleaning {
                    cleaningOverlay
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Toggle(isOn: $appState.isDryRun) {
                    Label("Dry Run", systemImage: "eye")
                }
                .toggleStyle(.button)
                .help("Preview what would be cleaned without deleting any files")

                Toggle(isOn: $appState.moveToTrash) {
                    Label(appState.moveToTrash ? "Trash" : "Delete", systemImage: appState.moveToTrash ? "trash" : "flame")
                }
                .toggleStyle(.button)
                .help(appState.moveToTrash ? "Items will be moved to Trash (safer)" : "Items will be permanently deleted")

                Button {
                    appState.runSmartScan()
                } label: {
                    Label("Smart Scan", systemImage: "arrow.clockwise")
                }
                .disabled(appState.isScanning || appState.isCleaning)
            }
        }
        .alert("Confirm Sweep", isPresented: $appState.showConfirmCleanAlert) {
            Button("Cancel", role: .cancel) {
                appState.pendingCleanAction = nil
            }
            Button(appState.isDryRun ? "Run Dry-Run" : "Clean Now", role: appState.isDryRun ? nil : .destructive) {
                let action = appState.pendingCleanAction
                appState.pendingCleanAction = nil
                action?()
            }
        } message: {
            Text(appState.pendingCleanMessage)
        }
        .sheet(isPresented: $appState.showCleanResultSheet) {
            if let summary = appState.lastCleanSummary {
                CleanResultSheet(summary: summary)
            }
        }
    }

    private var cleaningOverlay: some View {
        ZStack {
            Color.black.opacity(0.24)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                ProgressView(value: appState.cleanProgress)
                    .progressViewStyle(.linear)
                    .frame(width: 260)

                Text(appState.isDryRun ? "Simulating Sweep…" : "Cleaning Files…")
                    .font(.headline)

                Text(appState.cleanStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(24)
            .liquidGlassCard(cornerRadius: 20)
            .shadow(radius: 22)
        }
    }
}
