import SwiftUI

struct SettingsView: View {
    @Environment(APIKeyStore.self) private var keys
    @State private var editing: APIKey?
    @AppStorage(NotificationPreferences.key) private var releaseNotifications = true

    private func statusText(_ s: APIKeyStatus) -> String {
        switch s {
        case .set: "Set"
        case .notSet: "Not set"
        case .unreadable: "Unreadable"
        }
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    var body: some View {
        List {
            Section {
                ForEach(APIKey.allCases) { key in
                    Button { editing = key } label: {
                        HStack {
                            Text(key.label).foregroundStyle(.primary)
                            Spacer()
                            Text(statusText(keys.status(for: key)))
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("settings.key.\(key.rawValue).status")
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.key.\(key.rawValue)")
                }
            } header: {
                Text("API Keys")
            } footer: {
                Text("Keys are stored in this iPhone's Keychain and never leave the app.")
            }
            Section("Catalog") {
                ImportView()
                ExportView()
                NavigationLink {
                    DeleteContentView()
                } label: {
                    Label("Delete Content", systemImage: "trash")
                }
                .accessibilityIdentifier("settings.deleteContent")
            }
            Section {
                IssuesRow()
            }
            Section("Notifications") {
                Toggle("Release notifications", isOn: $releaseNotifications)
                    .accessibilityIdentifier("settings.releaseNotifications")
                    .onChange(of: releaseNotifications) { _, isOn in
                        guard isOn else { return }
                        Task { await NotificationPreferences.requestAuthorization() }
                    }
            }
            Section("About") {
                HStack {
                    Text("Version")
                    Spacer()
                    Text(versionText)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings.version")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .sheet(item: $editing) { key in
            KeyEditorSheet(key: key)
        }
    }
}

private struct KeyEditorSheet: View {
    let key: APIKey
    @Environment(APIKeyStore.self) private var keys
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Paste key", text: $text)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("settings.key.editor")
                } footer: {
                    if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
                }
                Section {
                    Button("Clear", role: .destructive) { save("", failure: "Couldn't clear the key. Please try again.") }
                        .accessibilityIdentifier("settings.key.clear")
                }
            }
            .navigationTitle(key.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(text, failure: "Couldn't save the key. Please try again.") }.accessibilityIdentifier("settings.key.save")
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func save(_ raw: String, failure: String) {
        do { try keys.set(raw, for: key); dismiss() }
        catch { errorMessage = failure }
    }
}
