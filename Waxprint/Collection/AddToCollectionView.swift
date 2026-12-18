import SwiftUI

/// Adds the matched release to a folder with condition and notes (ADR 6).
struct AddToCollectionView: View {
    let candidate: Candidate

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    /// Updated only when a copy is added.
    @AppStorage("lastFolderID") private var lastFolderID = 1
    @State private var folderID = 1
    @State private var adder: CollectionAdder?
    @State private var voice: Voice?
    @State private var listening: (field: Int, task: Task<Void, Never>)?
    @State private var heard: String?
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Text(candidate.summary.title).font(.headline)
                if let existing = adder?.existing, !existing.isEmpty {
                    Label(duplicateWarning(existing), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }

            Section("Folder") {
                Picker("Folder", selection: $folderID) {
                    ForEach(model.folders.filter { $0.id != 0 }) { Text($0.name).tag($0.id) }
                }
                // An add may have reached Discogs, so the folder can't change after one.
                .disabled(adder?.addAttempted == true)
            }

            if let adder {
                Section {
                    ForEach(model.fields) { field in
                        fieldRow(field, adder: adder)
                    }
                } header: {
                    Text("Condition and notes")
                } footer: {
                    if let heard { Text(heard) }
                }
            }

            Section {
                Button(action: save) {
                    HStack {
                        Text(buttonTitle).font(.headline)
                        Spacer()
                        if adder?.saving == true || adder?.checked == false { ProgressView() }
                    }
                }
                .disabled(!canSave)
                if adder?.isDone == true {
                    Button("Open in Discogs", systemImage: "arrow.up.forward.app") { openURL(candidate.summary.discogsURL) }
                }
                if model.fields.isEmpty, model.collectionError != nil {
                    Button("Load folders and fields again") { Task { await load() } }
                }
            } footer: {
                if let message = adder?.addError ?? error ?? model.collectionError {
                    Text(message).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Add to collection")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onDisappear {
            listening?.task.cancel()
            voice?.finish()
        }
    }

    /// Waits for the duplicate check and the fields, so nothing is added
    /// without a chance to warn or to set the condition.
    private var canSave: Bool {
        guard let adder, adder.checked, !adder.saving, !model.fields.isEmpty else { return false }
        return !adder.isDone
    }

    private var buttonTitle: String {
        guard let adder else { return "Add to collection" }
        if adder.instanceID == nil { return adder.addError == nil ? "Add to collection" : "Try again" }
        if adder.isDone { return "Added" }
        return adder.failedFields.isEmpty ? "Save" : "Retry failed fields"
    }

    @ViewBuilder
    private func fieldRow(_ field: CollectionField, adder: CollectionAdder) -> some View {
        let value = Binding(get: { adder.values[field.id] ?? "" }, set: { adder.values[field.id] = $0 })
        let saved = adder.savedFields.contains(field.id)
        VStack(alignment: .leading, spacing: 4) {
            if field.isDropdown {
                HStack {
                    Picker(field.name, selection: value) {
                        Text("Not set").tag("")
                        ForEach(field.options ?? [], id: \.self) { Text($0).tag($0) }
                    }
                    Button {
                        let task = Task { await listen(for: field, adder: adder) }
                        listening = (field.id, task)
                    } label: {
                        Image(systemName: listening?.field == field.id ? "waveform" : "mic")
                    }
                    .buttonStyle(.borderless)
                    .disabled(listening != nil || saved)
                    .accessibilityLabel("Say the \(field.name.lowercased())")
                }
            } else {
                TextField(field.name, text: value, axis: .vertical).lineLimit(1...4)
            }
            if let failure = adder.failedFields[field.id] {
                Text("Didn\u{2019}t save: \(failure)").font(.footnote).foregroundStyle(.red)
            }
        }
        .disabled(saved)
    }

    private func duplicateWarning(_ existing: [CollectionInstance]) -> String {
        let names = Set(existing.compactMap { copy in model.folders.first { $0.id == copy.folderID }?.name }).sorted()
        let place = names.isEmpty ? "" : " in \(names.joined(separator: ", "))"
        return existing.count == 1 ? "Already in your collection\(place)." : "Already in your collection \(existing.count) times\(place)."
    }

    private func load() async {
        await model.loadCollectionIfNeeded()
        do {
            let adder = try await model.adder(for: candidate.id)
            folderID = adder.folderID ?? lastFolderID
            if !model.folders.isEmpty, !model.folders.contains(where: { $0.id == folderID }) { folderID = 1 }
            self.adder = adder
            error = nil
            await adder.checkExisting()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() {
        guard let adder else { return }
        Task {
            await adder.save(folderID: folderID)
            if let added = adder.folderID {
                folderID = added
                lastFolderID = added
            }
        }
    }

    /// Listens for a condition such as "very good plus" and picks it.
    private func listen(for field: CollectionField, adder: CollectionAdder) async {
        defer { listening = nil }
        let options = field.options ?? []
        let voice = self.voice ?? Voice()
        self.voice = voice
        let vocabulary = Array(Set(options.flatMap { SpokenAnswer.gradeNames($0) }.flatMap { $0.split(separator: " ").map(String.init) }))
        do {
            let said = try await voice.listen(vocabulary: vocabulary, pause: .seconds(1.5))
            guard !Task.isCancelled else { return }
            if let grade = SpokenAnswer.grade(said, options: options) {
                adder.values[field.id] = grade
                heard = nil
            } else if !said.isEmpty {
                heard = "Didn\u{2019}t catch one condition in \u{201C}\(said)\u{201D}. Pick it instead."
            }
        } catch {
            guard !Task.isCancelled else { return }
            heard = (error as? VoiceError)?.localizedDescription ?? "Voice answers aren\u{2019}t available right now. Pick the condition instead."
        }
    }
}
