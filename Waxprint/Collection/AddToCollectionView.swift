import SwiftUI

/// Adds the matched release to a folder with condition and notes (ADR 6).
/// Shown as a sheet; drives AddSheet with the release's CollectionAdder.
struct AddToCollectionView: View {
    let candidate: Candidate

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.startOver) private var startOver
    /// Updated only when a copy is added.
    @AppStorage("lastFolderID") private var lastFolderID = 1
    @State private var folderID = 1
    @State private var adder: CollectionAdder?
    @State private var voice: Voice?
    @State private var listening: (field: Int, task: Task<Void, Never>)?
    @State private var heard: String?
    /// What Nick has said so far while listening for a condition.
    @State private var hearing = ""
    @State private var error: String?

    var body: some View {
        AddSheet(
            candidate: candidate,
            folders: model.folders,
            folderID: $folderID,
            fields: model.fields,
            values: Binding(get: { adder?.values ?? [:] }, set: { adder?.values = $0 }),
            progress: progress,
            listeningField: listening?.field,
            loadError: error ?? model.collectionError,
            onSave: save,
            onClose: { dismiss() },
            onSay: { field in
                if let listening, listening.field == field.id { listening.task.cancel(); return }
                guard let adder else { return }
                listening = (field.id, Task { await listen(for: field, adder: adder) })
            },
            onReload: { Task { await load() } },
            onNextRecord: {
                dismiss()
                startOver()
            }
        )
        .safeAreaInset(edge: .top) {
            if let heard {
                Banner(.warning, Text(heard)).padding(.horizontal, Space.s4).padding(.top, 60)
            } else if listening != nil, !hearing.isEmpty {
                LiveCaption(label: "Hearing", labelColor: .accentText, text: "\u{201C}\(hearing)\u{201D}", textColor: .textPrimary, small: true, latest: true)
                    .padding(.horizontal, 14).padding(.vertical, Space.s3)
                    .surface(radius: 18)
                    .padding(.horizontal, Space.s4).padding(.top, 60)
            }
        }
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Radius.xl)
        .presentationBackground(Color.bgBase)
        .task { await load() }
        .onDisappear {
            listening?.task.cancel()
            voice?.finish()
        }
    }

    private var progress: AddProgress {
        guard let adder else { return AddProgress() }
        return AddProgress(
            existing: adder.existing, checked: adder.checked, saving: adder.saving, addAttempted: adder.addAttempted,
            addedFolderID: adder.instanceID == nil ? nil : adder.folderID, addError: adder.addError,
            savedFields: adder.savedFields, failedFields: adder.failedFields, isDone: adder.isDone
        )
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
        // Lets other apps' audio return to full volume.
        defer { voice?.finish(); listening = nil; hearing = "" }
        heard = nil
        let options = field.options ?? []
        let voice = self.voice ?? Voice()
        self.voice = voice
        let vocabulary = Array(Set(options.flatMap { SpokenAnswer.gradeNames($0) }.flatMap { $0.split(separator: " ").map(String.init) }))
        do {
            let said = try await voice.listen(source: "Add to collection: \(field.name)", vocabulary: vocabulary, pause: .seconds(1.5)) { } onWords: { words in
                if !Task.isCancelled { hearing = words }
            }
            guard !Task.isCancelled else { return }
            if let grade = SpokenAnswer.grade(said, options: options) {
                adder.values[field.id] = grade
                heard = nil
            } else if !said.isEmpty {
                heard = "Didn\u{2019}t catch one condition in \u{201C}\(said)\u{201D}. Pick it instead."
            } else {
                heard = "Didn\u{2019}t hear a condition. Try again, or pick it."
            }
        } catch {
            guard !Task.isCancelled else { return }
            heard = (error as? VoiceError)?.localizedDescription ?? "Voice answers aren\u{2019}t available right now. Pick the condition instead."
        }
    }
}
