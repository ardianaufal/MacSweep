import SwiftUI
import MacSweepCore

struct LargeFilesView: View {
    @EnvironmentObject private var appState: AppState
    @State private var sortByOldest: Bool = false
    @State private var filterText: String = ""

    private var displayedFiles: [LargeFileItem] {
        var list = appState.largeFiles
        let query = filterText.trimmingCharacters(in: .whitespaces).lowercased()
        if !query.isEmpty {
            list = list.filter {
                $0.name.lowercased().contains(query) || $0.path.lowercased().contains(query)
            }
        }
        if sortByOldest {
            list.sort { ($0.lastModified ?? .distantFuture) < ($1.lastModified ?? .distantFuture) }
        } else {
            list.sort { $0.size > $1.size }
        }
        return list
    }

    private var selectedFiles: [LargeFileItem] {
        appState.largeFiles.filter(\.isSelected)
    }

    private var selectedBytes: Int64 {
        selectedFiles.reduce(0) { $0 + $1.size }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Minimum Size", selection: $appState.largeFileMinMB) {
                    Text("50 MB+").tag(50)
                    Text("100 MB+").tag(100)
                    Text("250 MB+").tag(250)
                    Text("500 MB+").tag(500)
                }
                .pickerStyle(.segmented)
                .frame(width: 300)

                Picker("Sort", selection: $sortByOldest) {
                    Text("Largest").tag(false)
                    Text("Oldest").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)

                Spacer()

                TextField("Filter…", text: $filterText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)

                Button {
                    appState.scanLargeFiles()
                } label: {
                    Label("Scan", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
                .disabled(appState.isScanningLargeFiles || appState.isCleaning)

                if !selectedFiles.isEmpty {
                    Button {
                        appState.requestCleanSelectedLargeFiles()
                    } label: {
                        Label(
                            "\(appState.isDryRun ? "Simulate" : "Remove") (\(ByteFormatter.format(selectedBytes)))",
                            systemImage: appState.isDryRun ? "eye" : "trash"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(appState.isDryRun ? .blue : .red)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            if appState.isScanningLargeFiles {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Scanning Downloads, Desktop, Documents, Movies, Pictures, and Music…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !appState.hasScannedLargeFiles {
                VStack(spacing: 14) {
                    Image(systemName: "doc.badge.clock")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text("Find Large & Old Files")
                        .font(.headline)
                    Text("Scan your user folders for files larger than \(appState.largeFileMinMB) MB.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Scan Large Files") {
                        appState.scanLargeFiles()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if displayedFiles.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(.green)
                    Text("No files found above \(appState.largeFileMinMB) MB")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(displayedFiles) { file in
                        HStack(spacing: 12) {
                            Toggle("", isOn: Binding(
                                get: { file.isSelected },
                                set: { _ in appState.toggleLargeFile(file) }
                            ))
                            .labelsHidden()

                            VStack(alignment: .leading, spacing: 2) {
                                Text(file.name)
                                    .font(.body.weight(.medium))
                                    .lineLimit(1)
                                Text(file.path)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            Spacer()

                            if let date = file.lastModified {
                                Text(date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 90, alignment: .trailing)
                            }

                            Text(ByteFormatter.format(file.size))
                                .font(.callout.monospacedDigit().weight(.semibold))
                                .frame(width: 85, alignment: .trailing)

                            Button {
                                appState.revealInFinder(path: file.path)
                            } label: {
                                Image(systemName: "folder")
                            }
                            .buttonStyle(.borderless)
                            .help("Reveal in Finder")
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.inset)
            }
        }
        .navigationTitle("Large & Old Files")
    }
}
