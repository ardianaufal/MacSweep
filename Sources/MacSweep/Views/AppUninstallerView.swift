import SwiftUI
import AppKit
import MacSweepCore

struct AppUninstallerView: View {
    @EnvironmentObject private var appState: AppState
    @State private var searchText: String = ""
    @State private var selectedAppId: UUID?

    private var filteredApps: [InstalledAppInfo] {
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return appState.installedApps }
        return appState.installedApps.filter {
            $0.name.lowercased().contains(query)
                || ($0.bundleIdentifier?.lowercased().contains(query) ?? false)
        }
    }

    private var selectedApp: InstalledAppInfo? {
        guard let selectedAppId else { return nil }
        return appState.installedApps.first { $0.id == selectedAppId }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Select an application to inspect its bundle and ~/Library leftovers.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                TextField("Search apps…", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)

                Button {
                    appState.scanInstalledApps()
                } label: {
                    Label(appState.hasScannedApps ? "Rescan Apps" : "Scan Applications", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .disabled(appState.isScanningApps || appState.isCleaning)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            if appState.isScanningApps {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Scanning /Applications and discovering ~/Library leftovers…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !appState.hasScannedApps {
                VStack(spacing: 14) {
                    Image(systemName: "app.badge.checkmark")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("Complete App Uninstaller")
                        .font(.headline)
                    Text("Find installed apps along with their Application Support, Caches, Preferences, and Containers.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Scan Installed Apps") {
                        appState.scanInstalledApps()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    List(filteredApps, selection: $selectedAppId) { app in
                        HStack(spacing: 10) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                                .resizable()
                                .frame(width: 30, height: 30)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name)
                                    .font(.body.weight(.medium))
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    if let version = app.version {
                                        Text("v\(version)")
                                    }
                                    if !app.leftovers.isEmpty {
                                        Text("• \(app.leftovers.count) leftover(s)")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Text(ByteFormatter.format(app.totalSize))
                                .font(.callout.monospacedDigit().weight(.semibold))
                        }
                        .padding(.vertical, 4)
                        .tag(app.id)
                    }
                    .listStyle(.inset)
                    .frame(minWidth: 310)

                    detailPane
                        .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .navigationTitle("App Uninstaller")
    }

    @ViewBuilder
    private var detailPane: some View {
        if let app = selectedApp {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                        .resizable()
                        .frame(width: 52, height: 52)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.name)
                            .font(.title3.weight(.bold))
                        if let bundleId = app.bundleIdentifier {
                            Text(bundleId)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text("App bundle: \(ByteFormatter.format(app.appSize))  •  Leftovers: \(ByteFormatter.format(app.leftoversSize))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        appState.revealInFinder(path: app.path)
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.bordered)
                    .help("Reveal App in Finder")
                }

                Divider()

                Text("Associated Library Leftovers (\(app.leftovers.count))")
                    .font(.headline)

                if app.leftovers.isEmpty {
                    Text("No associated ~/Library leftovers detected for this app.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    List {
                        ForEach(app.leftovers) { leftover in
                            HStack(spacing: 10) {
                                Toggle("", isOn: Binding(
                                    get: { leftover.isSelected },
                                    set: { _ in appState.toggleAppLeftover(appId: app.id, leftoverId: leftover.id) }
                                ))
                                .labelsHidden()

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(leftover.name)
                                            .font(.subheadline.weight(.medium))
                                            .lineLimit(1)
                                        Text(leftover.kind)
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(Color.secondary.opacity(0.15)))
                                    }
                                    Text(leftover.path)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }

                                Spacer()

                                Text(ByteFormatter.format(leftover.size))
                                    .font(.caption.monospacedDigit().weight(.semibold))

                                Button {
                                    appState.revealInFinder(path: leftover.path)
                                } label: {
                                    Image(systemName: "folder")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                    .listStyle(.inset)
                }

                HStack {
                    Spacer()
                    Button {
                        appState.requestUninstallApp(app)
                    } label: {
                        Label(
                            appState.isDryRun ? "Simulate Uninstall" : "Move App & Leftovers to Trash",
                            systemImage: appState.isDryRun ? "eye" : "trash"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(appState.isDryRun ? .blue : .red)
                    .disabled(appState.isCleaning)
                }
            }
            .padding(20)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "arrow.left.circle")
                    .font(.system(size: 36))
                    .foregroundStyle(.secondary)
                Text("Select an app from the list to view details")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
