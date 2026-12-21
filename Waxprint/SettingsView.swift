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
        SettingsScreen(
            discogsToken: $discogsToken, anthropicKey: $anthropicKey,
            username: username, keySaved: Keychain.string(for: Keychain.anthropicAPIKey)?.isEmpty == false,
            checking: checking, error: error, voiceLog: VoiceLog.text
        ) { Task { await save() } }
    }

    private func save() async {
        let token = discogsToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let savedToken = Keychain.set(token, for: Keychain.discogsToken)
        let savedKey = Keychain.set(anthropicKey.trimmingCharacters(in: .whitespacesAndNewlines), for: Keychain.anthropicAPIKey)
        guard savedToken && savedKey else {
            error = "Couldn\u{2019}t save to the Keychain. Try again."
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

/// The Discogs token and the Anthropic key, each on its own card. Stateless.
struct SettingsScreen: View {
    @Binding var discogsToken: String
    @Binding var anthropicKey: String
    let username: String
    let keySaved: Bool
    var checking = false
    var error: String?
    /// The last listen, step by step, to copy when voice misbehaves.
    var voiceLog = ""
    var onSave: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Settings").font(.titleLarge).foregroundStyle(.textPrimary).padding(.horizontal, Space.s1)
                    .accessibilityAddTraits(.isHeader)
                if let error { Banner(.error, Text(error)) }
                KeyCard(
                    title: "Discogs",
                    status: username.isEmpty ? (discogsToken.isEmpty ? nil : "Not checked yet") : "Signed in as \(username)",
                    signedIn: !username.isEmpty,
                    fieldLabel: "Personal access token", secret: $discogsToken, failed: error != nil,
                    footer: "Create one on discogs.com under Settings \u{2192} Developers.",
                    art: .disc
                )
                KeyCard(
                    title: "Anthropic",
                    status: keySaved ? "Key saved" : nil, signedIn: keySaved,
                    fieldLabel: "API key", secret: $anthropicKey, failed: false,
                    footer: "Waxprint uses it to word the questions and read your answers.",
                    art: .rings
                )
                Label("Both stay in this iPhone\u{2019}s Keychain. They only leave it to sign requests to Discogs and Anthropic.", systemImage: "lock")
                    .labelStyle(TopAlignedLabel(spacing: 10))
                    .font(.subheadline).foregroundStyle(.textSecondary)
                    .padding(.horizontal, Space.s1).padding(.top, Space.s1)
                if !voiceLog.isEmpty {
                    VStack(alignment: .leading, spacing: Space.s2) {
                        HStack {
                            Text("Last voice attempt").font(.headline).foregroundStyle(.textPrimary)
                            Spacer()
                            Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = voiceLog }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.accentText)
                        }
                        Text(voiceLog).font(.caption.monospaced()).foregroundStyle(.textSecondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(Space.s4)
                    .surface()
                    .padding(.top, Space.s4)
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.bottom, Space.s8)
        }
        .background(Color.bgBase)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(action: onSave) {
                    if checking { ProgressView() } else { Text("Save").font(.headline) }
                }
                .buttonStyle(.glassProminent)
                .tint(.accent)
                .foregroundStyle(.onAccent)
                .disabled(checking)
            }
        }
    }
}

private struct KeyCard: View {
    enum Art { case disc, rings }

    let title: String
    let status: String?
    let signedIn: Bool
    let fieldLabel: String
    @Binding var secret: String
    let failed: Bool
    let footer: String
    let art: Art

    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.title2.bold()).foregroundStyle(.textPrimary)
            if let status {
                HStack(spacing: 6) {
                    Circle().fill(signedIn ? Color.success : .textTertiary).frame(width: 8, height: 8)
                    Text(status).font(.subheadline.weight(.medium))
                }
                .foregroundStyle(signedIn ? Color.success : .textSecondary)
                .padding(.top, 2)
            }
            Text(fieldLabel).font(.factLabel).foregroundStyle(.textSecondary)
                .padding(.horizontal, Space.s1).padding(.top, 14).padding(.bottom, 6)
            FieldBox(failed: failed) {
                Group {
                    if shown {
                        TextField(fieldLabel, text: $secret)
                    } else {
                        SecureField(fieldLabel, text: $secret)
                    }
                }
                .font(.body.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                Button(shown ? "Hide" : "Show", systemImage: shown ? "eye.slash" : "eye") { shown.toggle() }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.textSecondary)
                    .frame(width: Size.tapMin, height: Size.tapMin)
                    .accessibilityLabel(shown ? "Hide \(fieldLabel.lowercased())" : "Show \(fieldLabel.lowercased())")
            }
            Text(footer).font(.footnote).foregroundStyle(.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Space.s1).padding(.top, 10)
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            Group {
                switch art {
                case .disc: GrooveDisc(diameter: 190, lit: 1).offset(x: 70, y: -84).opacity(0.9)
                case .rings:
                    GrooveRings(from: 0.06, to: 1).stroke(Color.accentText.opacity(0.3), lineWidth: 1)
                        .frame(width: 160, height: 160).offset(x: 50, y: -64)
                }
            }
            .accessibilityHidden(true)
        }
        .clipShape(.rect(cornerRadius: Radius.lg, style: .continuous))
        .surface()
    }
}
