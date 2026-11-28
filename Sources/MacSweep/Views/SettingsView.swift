import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Form {
            Section("General") {
                Toggle(
                    "Launch MacSweep on login",
                    isOn: Binding(
                        get: { appState.launchAtLogin },
                        set: { appState.setLaunchAtLogin($0) }
                    )
                )

                if let error = appState.loginItemError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("Closing & Quitting") {
                Picker(
                    "When pressing ⌘Q",
                    selection: Binding(
                        get: { appState.commandQBehavior },
                        set: { appState.setCommandQBehavior($0) }
                    )
                ) {
                    ForEach(CommandQBehavior.allCases) { behavior in
                        Text(behavior.title).tag(behavior)
                    }
                }
                .pickerStyle(.radioGroup)

                Text("Clicking the red close (×) button always keeps MacSweep running in your menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 430, height: 250)
    }
}
