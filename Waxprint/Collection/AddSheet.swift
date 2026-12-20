import SwiftUI

/// Where an add stands, as the sheet shows it.
struct AddProgress: Equatable {
    /// Copies already in the collection, once the duplicate check is back.
    var existing: [CollectionInstance]?
    var checked = false
    var saving = false
    /// An add was sent; it may have reached Discogs even if it failed.
    var addAttempted = false
    /// The copy is in the collection, in this folder.
    var addedFolderID: Int?
    var addError: String?
    var savedFields: Set<Int> = []
    var failedFields: [Int: String] = [:]
    var isDone = false
}

/// Adds the match to a folder with condition and notes, as a sheet over
/// Match. Stateless: AddToCollectionView drives it.
struct AddSheet: View {
    let candidate: Candidate
    let folders: [CollectionFolder]
    @Binding var folderID: Int
    let fields: [CollectionField]
    @Binding var values: [Int: String]
    let progress: AddProgress
    var listeningField: Int?
    var loadError: String?
    var onSave: () -> Void = {}
    var onClose: () -> Void = {}
    var onSay: (CollectionField) -> Void = { _ in }
    var onReload: () -> Void = {}
    var onNextRecord: () -> Void = {}

    @Environment(\.openURL) private var openURL

    private var info: ReleaseInfo { ReleaseInfo(candidate: candidate) }
    private var added: Bool { progress.isDone }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(added ? "In your collection" : "Add to collection").font(.headline).foregroundStyle(.textPrimary)
                HStack {
                    Button("Close", systemImage: "xmark", action: onClose)
                        .labelStyle(.iconOnly)
                        .font(.headline)
                        .foregroundStyle(.textPrimary)
                        .frame(width: Size.tapMin, height: Size.tapMin)
                        .background(Color.textPrimary.opacity(0.09), in: .circle)
                        .buttonStyle(.plain)
                    Spacer()
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.top, Space.s5)
            .frame(minHeight: 52)

            if added { addedView } else { form }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.bgBase)
        .dock { dockBar }
        .sensoryFeedback(.success, trigger: added) { _, new in new }
    }

    // MARK: Form

    private var form: some View {
        ScrollView {
            VStack(spacing: 10) {
                HStack(spacing: Space.s3) {
                    CoverArt(url: candidate.summary.thumbURL, size: 48, crop: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(info.title).font(.headline).foregroundStyle(.textPrimary).lineLimit(1)
                        Text(info.line).font(.footnote).foregroundStyle(.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                .padding(.bottom, 2)
                if let existing = progress.existing, !existing.isEmpty {
                    Banner(.warning, duplicateText(existing))
                }
                folderRow
                ForEach(fields) { field in fieldCard(field) }
                if fields.isEmpty, let loadError {
                    Banner(.error, Text(loadError))
                    Button("Load folders and fields again", systemImage: "arrow.clockwise", action: onReload)
                        .buttonStyle(.ctaQuiet)
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.top, 6)
            .padding(.bottom, Space.s4)
            .opacity(progress.saving ? 0.55 : 1)
            .disabled(progress.saving)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func duplicateText(_ existing: [CollectionInstance]) -> Text {
        let names = Set(existing.compactMap { copy in folders.first { $0.id == copy.folderID }?.name }).sorted()
        let place = names.isEmpty ? "" : ", in " + names.joined(separator: " and ")
        if existing.count == 1 { return Text("Already in your collection\(place).") }
        return Text("Already in your collection \(Text("\(existing.count) times").bold())\(place).")
    }

    private var folderRow: some View {
        Menu {
            Picker("Folder", selection: $folderID) {
                ForEach(folders.filter { $0.id != 0 }) { Text($0.name).tag($0.id) }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "folder").foregroundStyle(.accentText)
                Text("Folder").foregroundStyle(.textPrimary)
                Spacer()
                Text(folders.first { $0.id == folderID }?.name ?? "Uncategorized").foregroundStyle(.textSecondary)
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.textSecondary)
            }
            .font(.body)
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .surface()
        }
        // An add may have reached Discogs, so the folder can't change after one.
        .disabled(progress.addAttempted || progress.addedFolderID != nil || progress.saving)
    }

    @ViewBuilder
    private func fieldCard(_ field: CollectionField) -> some View {
        let value = Binding(get: { values[field.id] ?? "" }, set: { values[field.id] = $0 })
        let saved = progress.savedFields.contains(field.id)
        let failure = progress.failedFields[field.id]
        let grades = (field.options ?? []).filter(Grade.isGrade)
        VStack(alignment: .leading, spacing: 10) {
            if field.isDropdown, !grades.isEmpty {
                HStack {
                    Text(field.name.replacingOccurrences(of: " Condition", with: "")).kicker().foregroundStyle(.textSecondary)
                    if saved { Image(systemName: "checkmark").foregroundStyle(.success).transition(.symbolEffect(.appear)) }
                    Spacer()
                    SayItButton(listening: listeningField == field.id, label: field.name.lowercased()) { onSay(field) }
                        .disabled(listeningField != nil && listeningField != field.id || saved)
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if value.wrappedValue.isEmpty {
                        Text("Not set").font(.title2.weight(.semibold)).foregroundStyle(.textTertiary)
                    } else {
                        Text(Grade.short(value.wrappedValue)).displayFont(.grade).foregroundStyle(.textPrimary)
                        Text(Grade.name(value.wrappedValue)).font(.body).foregroundStyle(.textSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                GradeRuler(grades: grades, selection: value, label: field.name)
                let extras = (field.options ?? []).filter { !Grade.isGrade($0) }
                if !extras.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(extras, id: \.self) { extra in
                            Button(extra.capitalizedFirst) { value.wrappedValue = value.wrappedValue == extra ? "" : extra }
                                .buttonStyle(ChipStyle(selected: value.wrappedValue == extra))
                        }
                    }
                }
            } else if field.isDropdown {
                Picker(field.name, selection: value) {
                    Text("Not set").tag("")
                    ForEach(field.options ?? [], id: \.self) { Text($0).tag($0) }
                }
                .tint(.textSecondary)
            } else {
                Text(field.name).kicker().foregroundStyle(.textSecondary)
                TextField(field.name == "Notes" ? "Seam split, hype sticker, anything else" : field.name, text: value, axis: .vertical)
                    .lineLimit(2...5)
                    .font(.body)
                    .foregroundStyle(.textPrimary)
            }
            if let failure { FieldError(message: "Didn\u{2019}t save: \(failure)") }
        }
        .padding(.horizontal, field.isDropdown ? Space.s3 : 14)
        .padding(.top, 10)
        .padding(.bottom, Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(edge: failure != nil ? .error : nil)
        .disabled(saved)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(field.name)
    }

    // MARK: Added

    private var addedView: some View {
        ScrollView {
            VStack(spacing: Space.s2) {
                GrooveDisc(diameter: 200, label: .success, symbol: "checkmark", labelScale: 0.4)
                    .padding(.top, 70)
                Text("Added to \(folders.first { $0.id == progress.addedFolderID }?.name ?? "your collection")")
                    .displayFont(.questionDisplay).foregroundStyle(.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 20)
                Text(addedSummary).font(.questionHint).foregroundStyle(.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Space.s6)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }

    /// "Night Ferry, media VG+, sleeve VG. That's your third copy."
    private var addedSummary: String {
        var parts = [info.title]
        for field in fields where field.isDropdown {
            guard let value = values[field.id], !value.isEmpty else { continue }
            parts.append("\(field.name.replacingOccurrences(of: " Condition", with: "").lowercased()) \(Grade.isGrade(value) ? Grade.short(value) : value)")
        }
        var text = parts.joined(separator: ", ") + "."
        if let existing = progress.existing, !existing.isEmpty {
            text += " That\u{2019}s your \(Vocabulary.ordinal(existing.count + 1)) copy."
        }
        return text
    }

    // MARK: Dock

    @ViewBuilder
    private var dockBar: some View {
        GlassDock {
            if added {
                Button { openURL(candidate.summary.discogsURL) } label: {
                    HStack(spacing: Space.s2) { Text("Discogs"); Image(systemName: "arrow.up.forward").font(.body.weight(.semibold)) }
                }
                .buttonStyle(.ctaQuiet).frame(maxWidth: 150)
                .accessibilityLabel("Open in Discogs")
                Button("Next record", action: onNextRecord).buttonStyle(.cta)
            } else if progress.saving {
                Button {} label: {
                    HStack(spacing: 10) { ProgressView().tint(.onAccent); Text(progress.addedFolderID == nil ? "Adding\u{2026}" : "Saving\u{2026}") }
                }
                .buttonStyle(.cta)
                .accessibilityLabel("Adding to collection")
            } else if !progress.failedFields.isEmpty || progress.addError != nil {
                Group {
                    if let addError = progress.addError {
                        Text("\(Text("Didn\u{2019}t add.").foregroundStyle(.error).bold()) \(addError)")
                    } else {
                        let n = progress.failedFields.count
                        Text("\(Text("\(n) field\(n == 1 ? "" : "s") didn\u{2019}t save.").foregroundStyle(.error).bold()) The copy is in your collection.")
                    }
                }
                .font(.footnote).foregroundStyle(.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 10)
                Button(progress.addError != nil ? "Try again" : "Retry", systemImage: "arrow.clockwise", action: onSave)
                    .buttonStyle(.cta).fixedSize()
            } else {
                Button(progress.addedFolderID == nil ? "Add to collection" : "Save", systemImage: progress.addedFolderID == nil ? "plus" : "checkmark", action: onSave)
                    .buttonStyle(.cta)
                    .disabled(!progress.checked || fields.isEmpty)
            }
        }
    }
}

/// Discogs grades: "Very Good Plus (VG+)" is VG+, named Very Good Plus.
enum Grade {
    static func isGrade(_ option: String) -> Bool { option.contains("(") }

    static func short(_ option: String) -> String {
        guard let open = option.firstIndex(of: "("), let close = option.lastIndex(of: ")") else { return option }
        return String(option[option.index(after: open)..<close]).components(separatedBy: " or ")[0]
    }

    static func name(_ option: String) -> String {
        option.split(separator: "(").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? option
    }
}

/// The eight grades as one control, segments edge to edge.
struct GradeRuler: View {
    let grades: [String]
    @Binding var selection: String
    let label: String

    var body: some View {
        HStack(spacing: 0) {
            ForEach(grades.indices, id: \.self) { i in
                let grade = grades[i]
                let selected = grade == selection
                Button { selection = selected ? "" : grade } label: {
                    Text(Grade.short(grade))
                        .font(.subheadline.monospaced().weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(selected ? Color.onAccent : .textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(selected ? Color.accent : .clear, in: .rect(cornerRadius: 8))
                        .overlay(alignment: .leading) {
                            if i > 0, !selected, grades[i - 1] != selection { Rectangle().fill(Color.lineHairline).frame(width: 1) }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .frame(minHeight: Size.tapMin)
        .surface(.bgRaised, radius: Radius.sm)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(selection.isEmpty ? "Not set" : Grade.name(selection))
        .accessibilityAdjustableAction { direction in
            let index = grades.firstIndex(of: selection)
            switch direction {
            case .increment: selection = grades[max(0, (index ?? grades.count) - 1)]
            case .decrement: selection = grades[min(grades.count - 1, (index ?? -1) + 1)]
            @unknown default: break
            }
        }
    }
}

/// A grade chip outside the ruler, such as Generic or No cover.
struct ChipStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(selected ? Color.onAccent : .textPrimary)
            .frame(maxWidth: .infinity, minHeight: Size.tapMin)
            .background(selected ? Color.accent : configuration.isPressed ? .bgSurface : .bgRaised, in: .rect(cornerRadius: Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: Radius.sm).strokeBorder(Color.lineHairline, lineWidth: selected ? 0 : 1))
            .raisedShadow()
    }
}

private extension String {
    /// "Not Graded" → "Not graded".
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst().lowercased() }
}
