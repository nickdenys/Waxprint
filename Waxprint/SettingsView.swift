import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("discogsUsername") private var username = ""

    @State private var discogsToken = Keychain.string(for: Keychain.discogsToken) ?? ""
    @State private var anthropicKey = Keychain.string(for: Keychain.anthropicAPIKey) ?? ""
    @State private var checking = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                SecureField("Personal access token", text: $discogsToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !username.isEmpty {
                    LabeledContent("Signed in as", value: username)
                }
            } header: {
                Text("Discogs")
            } footer: {
                Text("Create one on discogs.com under Settings → Developers.")
            }

            Section {
                SecureField("API key", text: $anthropicKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Anthropic")
            } footer: {
                Text("Used from slice 2 on, to word questions.")
            }

            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }
                    .disabled(checking)
            }
        }
    }

    private func save() async {
        let token = discogsToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let savedToken = Keychain.set(token, for: Keychain.discogsToken)
        let savedKey = Keychain.set(anthropicKey.trimmingCharacters(in: .whitespacesAndNewlines), for: Keychain.anthropicAPIKey)
        guard savedToken && savedKey else {
            error = "Couldn't save to the Keychain. Try again."
            return
        }
        model.reloadKeys()
        username = ""
        error = nil

        guard let discogs = model.discogs else { return dismiss() }
        checking = true
        defer { checking = false }
        do {
            username = try await discogs.identity().username
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
