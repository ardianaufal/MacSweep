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
        VStack(spacing: 14) {
            HStack(alignment: .bottom, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Minimum Size")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Picker("Minimum Size", selection: $appState.largeFileMinMB) {
                        Text("50 MB+").tag(50)
                        Text("100 MB+").tag(100)
                        Text("250 MB+").tag(250)
                        Text("500 MB+").tag(500)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Sort By")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Picker("Sort By", selection: $sortByOldest) {
                        Text("Largest").tag(false)
                        Text("Oldest Modified").tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .help("Sort by file size (largest first) or Last Modified date (oldest first)")
                }

                Spacer(minLength: 8)

                TextField("Filter files…", text: $filterText)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 140, maxWidth: 200)

                Button {
                    appState.scanLargeFiles()
                } label: {
                    Label("Scan", systemImage: "magnifyingglass")
                }
                .liquidGlassButton(prominent: true, tint: .blue)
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
                    .liquidGlassButton(prominent: true, tint: appState.isDryRun ? .blue : .red)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .liquidGlassCard(cornerRadius: 16)
            .padding(.horizontal, 20)
            .padding(.top, 16)

            if appState.isScanningLargeFiles {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Scanning Downloads, Desktop, Documents, Movies, Pictures, and Music…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(28)
                .liquidGlassCard(cornerRadius: 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !appState.hasScannedLargeFiles {
                VStack(spacing: 14) {
                    Image(systemName: "doc.badge.clock")
                        .font(.system(size: 44))
                        .foregroundStyle(.cyan)
                    Text("Find Large & Old Files")
                        .font(.headline)
                    Text("Scan your user folders for files larger than \(appState.largeFileMinMB) MB.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Scan Large Files") {
                        appState.scanLargeFiles()
                    }
                    .liquidGlassButton(prominent: true, tint: .blue)
                }
                .padding(32)
                .liquidGlassCard(cornerRadius: 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if displayedFiles.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(.green)
                    Text("No files found above \(appState.largeFileMinMB) MB")
                        .font(.headline)
                }
                .padding(32)
                .liquidGlassCard(cornerRadius: 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Text("File")
                            .padding(.leading, 28)
                        Spacer()
                        Text("Last Modified")
                            .frame(width: 105, alignment: .trailing)
                        Text("Size")
                            .frame(width: 85, alignment: .trailing)
                        Spacer()
                            .frame(width: 24)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)

                    Divider()
                        .opacity(0.4)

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
                                        .frame(width: 105, alignment: .trailing)
                                        .help("Last modified: \(date.formatted(date: .long, time: .shortened))")
                                } else {
                                    Text("—")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .frame(width: 105, alignment: .trailing)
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
                                .frame(width: 24)
                                .help("Reveal in Finder")
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .liquidGlassCard(cornerRadius: 16)
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .navigationTitle("Large & Old Files")
    }
}
