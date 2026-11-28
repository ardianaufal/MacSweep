import SwiftUI
import MacSweepCore

struct CategoryDetailView: View {
    let category: CleanupCategory
    @EnvironmentObject private var appState: AppState
    @State private var filterText: String = ""

    private var allItems: [ScanItem] {
        appState.itemsByCategory[category] ?? []
    }

    private var filteredItems: [ScanItem] {
        guard !filterText.trimmingCharacters(in: .whitespaces).isEmpty else {
            return allItems
        }
        let query = filterText.lowercased()
        return allItems.filter {
            $0.name.lowercased().contains(query) || $0.path.lowercased().contains(query)
        }
    }

    private var selectedItems: [ScanItem] {
        allItems.filter(\.isSelected)
    }

    var body: some View {
        VStack(spacing: 14) {
            headerBar
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .liquidGlassCard(cornerRadius: 16)
                .padding(.horizontal, 20)
                .padding(.top, 16)

            if !appState.hasCompletedSmartScan {
                VStack(spacing: 14) {
                    Image(systemName: category.systemImage)
                        .font(.system(size: 42))
                        .foregroundStyle(.cyan)
                    Text("Run a Smart Scan to inspect \(category.rawValue)")
                        .font(.headline)
                    Text(category.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Start Smart Scan") {
                        appState.runSmartScan()
                    }
                    .liquidGlassButton(prominent: true, tint: .blue)
                }
                .padding(32)
                .liquidGlassCard(cornerRadius: 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if allItems.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(.green)
                    Text("\(category.rawValue) is clean!")
                        .font(.headline)
                    Text("No cleanable items were found in this category.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(32)
                .liquidGlassCard(cornerRadius: 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(filteredItems) { item in
                        HStack(spacing: 12) {
                            Toggle("", isOn: Binding(
                                get: { item.isSelected },
                                set: { _ in appState.toggleItem(item) }
                            ))
                            .labelsHidden()

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.name)
                                        .font(.body.weight(.medium))
                                        .lineLimit(1)
                                    SafetyBadge(level: item.safety)
                                }
                                Text(item.path)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            Spacer()

                            Text(ByteFormatter.format(item.size))
                                .font(.callout.monospacedDigit().weight(.semibold))

                            Button {
                                appState.revealInFinder(path: item.path)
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
                .scrollContentBackground(.hidden)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .liquidGlassCard(cornerRadius: 16)
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .navigationTitle(category.rawValue)
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(category.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if appState.hasCompletedSmartScan {
                    Text("\(selectedItems.count) of \(allItems.count) selected • \(ByteFormatter.format(appState.selectedBytes(for: category)))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if !allItems.isEmpty {
                TextField("Filter…", text: $filterText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)

                Button("Select All") {
                    appState.setAllSelected(true, in: category)
                }
                .liquidGlassButton()
                .controlSize(.small)

                Button("None") {
                    appState.setAllSelected(false, in: category)
                }
                .liquidGlassButton()
                .controlSize(.small)

                Button {
                    appState.requestCleanSelectedJunk(category: category)
                } label: {
                    Label(
                        appState.isDryRun ? "Simulate Clean" : "Clean Selected",
                        systemImage: appState.isDryRun ? "eye" : "trash"
                    )
                }
                .liquidGlassButton(prominent: true, tint: appState.isDryRun ? .blue : .green)
                .disabled(selectedItems.isEmpty || appState.isCleaning)
            }
        }
    }
}
