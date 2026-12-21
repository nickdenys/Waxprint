import SwiftUI

/// What voice is doing on the Question screen. The dock status, the live
/// caption and the edge glow each follow it.
enum VoicePhase: Equatable {
    /// The question is being read aloud.
    case speaking
    case listening
    /// An answer was understood; what was said.
    case heard(String)
    /// Nothing in what was said matched an answer; empty when nothing was said.
    case missed(String)
    /// Voice is on, but the microphone is closed (stopped by a tap).
    case idle
    case off
    /// Listening failed: nil without microphone access, otherwise what went wrong.
    case unavailable(String?)

    var isOn: Bool { self != .off && !isUnavailable }

    var isUnavailable: Bool {
        if case .unavailable = self { true } else { false }
    }

    var glow: GlowState? {
        switch self {
        case .speaking: .speaking
        case .listening: .listening
        case .heard: .heard
        case .missed: .miss
        case .idle, .off, .unavailable: nil
        }
    }
}

/// A runout question's entry: what was read or typed, and whether it fit.
struct RunoutEntry: Equatable {
    var text = ""
    /// The reading fits no release closely enough.
    var failed = false
    /// Words in the reading that no remaining release has, highlighted.
    var unmatched: Set<String> = []
}

/// One question, its answers and I can't tell, with the count and the record
/// at the top and the glass dock where the thumb rests. Stateless: the
/// narrowing view drives it.
struct QuestionScreen: View {
    let question: NarrowingEngine.Question
    let left: Int
    /// Releases at the start, for how much of the record is still lit.
    let start: Int
    /// How many releases each option keeps.
    let keeps: [String: Int]
    let phase: VoicePhase
    /// What Nick has said so far while listening.
    var liveWords = ""
    /// How far the question has been read aloud, in UTF-16 offsets into the prompt.
    var spokenUpTo: Int?
    /// The option that just landed (nil for I can't tell), held for a moment before the hand-off.
    var landed: String??
    /// The count during that hold: what the answer keeps.
    var heldLeft: Int?
    /// Releases the last answer removed.
    var delta: Int?
    @Binding var runout: RunoutEntry
    var canGoBack = true
    /// Changes with every question, for the hand-off; `forward` is false going back.
    var step = 0
    var forward = true

    var onAnswer: (String?) -> Void = { _ in }
    var onRunout: () -> Void = {}
    var onBack: () -> Void = {}
    var onToggleVoice: () -> Void = {}
    /// The dock status: answer by voice now, stop listening, or say it again.
    var onStatus: () -> Void = {}

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isReading: Bool { question.detail.kind == .runoutReading }
    /// A yes/no runout question also takes the whole runout, typed.
    private var takesRunout: Bool { question.detail.kind == .runout }
    /// Check runout leads the dock once there's a runout to check.
    private var checksRunout: Bool { isReading || (takesRunout && !runout.text.trimmingCharacters(in: .whitespaces).isEmpty) }
    private var isGrid: Bool { question.options.count > 6 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                CountHero(count: shownCount, delta: delta)
                    .padding(.top, Space.s1)
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if !isReading { caption.padding(.top, Space.s6) }
                }
                .padding(.top, Space.s8)
                .id(step)
                .transition(handoff)
                // At accessibility sizes the answers are too tall to pin, so
                // they scroll with the question and only the dock bar stays.
                if typeSize.isAccessibilitySize {
                    VStack(spacing: Space.s2 + 2) { answers }
                        .padding(.horizontal, -Space.s1)
                        .padding(.top, Space.s6)
                        .id(step)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, Space.s5)
            .padding(.bottom, Space.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(alignment: .topTrailing) {
            if !typeSize.isAccessibilitySize {
                GrooveDisc(diameter: Size.discQuestion, lit: Double(shownCount) / Double(max(start, 1)), spinning: phase.isOn)
                    .offset(x: 82, y: 66)
                    .ignoresSafeArea()
            }
        }
        .background(Color.bgBase)
        .dock {
            VStack(spacing: Space.s2 + 2) {
                if !typeSize.isAccessibilitySize { answers.id(step).transition(.opacity) }
                dockBar
            }
        }
        .overlay {
            if let glow = phase.glow { EdgeGlow(state: glow) }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: landed)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: phase)
        .sensoryFeedback(.selection, trigger: landed) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: phase) { _, new in new == .listening }
    }

    private var shownCount: Int { heldLeft ?? left }

    /// The question leaves upward and the next rises from below; going back
    /// runs the other way. With Reduce Motion it's a cross-fade.
    private var handoff: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let rise = AnyTransition.offset(y: 24).combined(with: .opacity)
        let leave = AnyTransition.offset(y: -24).combined(with: .opacity)
        return forward ? .asymmetric(insertion: rise, removal: leave) : .asymmetric(insertion: leave, removal: rise)
    }

    // MARK: Question

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            questionText
                .displayFont(.questionDisplay)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let hint = question.detail.hint {
                Text(hint).font(.questionHint).foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// While the question is read aloud, the words not yet spoken are dimmer.
    private var questionText: Text {
        let words = question.detail.question
        guard phase == .speaking, !reduceMotion, let spokenUpTo else { return Text(words).foregroundStyle(.textPrimary) }
        let utf16 = words.utf16
        let split = utf16.index(utf16.startIndex, offsetBy: min(spokenUpTo, utf16.count))
        let index = split.samePosition(in: words) ?? words.endIndex
        return Text("\(Text(words[..<index]).foregroundStyle(.textPrimary))\(Text(words[index...]).foregroundStyle(.textTertiary))")
    }

    // MARK: Live caption

    @ViewBuilder
    private var caption: some View {
        switch phase {
        case .listening where !liveWords.isEmpty:
            LiveCaption(label: "Listening", labelColor: .accentText, text: "\u{201C}\(liveWords)\u{201D}", textColor: .textPrimary, latest: true)
        case .listening:
            LiveCaption(label: "Listening", labelColor: .accentText, text: sayPrompt, textColor: .textTertiary)
        case .heard(let said):
            LiveCaption(label: "Heard", labelColor: .success, text: "\u{201C}\(said)\u{201D}", textColor: .textPrimary)
        case .missed(let said) where !said.isEmpty:
            LiveCaption(label: "Didn\u{2019}t catch an answer in", labelColor: .warning, text: "\u{201C}\(said)\u{201D}", textColor: .textPrimary)
        case .missed:
            LiveCaption(label: "Didn\u{2019}t hear an answer", labelColor: .warning, text: sayPrompt, textColor: .textTertiary)
        case .unavailable(nil):
            LiveCaption(label: "No microphone", labelColor: .error, text: "Allow it in Settings to answer by voice. Tapping always works.", textColor: .textSecondary, small: true)
        case .unavailable(let reason?):
            // The system's reason can be long, so it's smaller than a caption.
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("Voice isn\u{2019}t working").font(.footnote.weight(.semibold)).foregroundStyle(Color.error)
                Text(reason).font(.footnote).foregroundStyle(Color.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        case .speaking, .idle, .off:
            EmptyView()
        }
    }

    /// "Say black, red or clear".
    private var sayPrompt: String {
        let options = question.options.map { $0.count <= 3 ? $0 : $0.lowercased() }
        if question.detail.kind == .country, options.count > 3 { return "Say the country" }
        guard options.count <= 4, let last = options.last else { return "Say one of the answers" }
        return "Say " + (options.count == 1 ? last : options.dropLast().joined(separator: ", ") + " or " + last)
    }

    // MARK: Answers

    @ViewBuilder
    private var answers: some View {
        if isReading {
            VStack(spacing: Space.s2 + 2) {
                RunoutArc(text: runout.text, unmatched: runout.unmatched, failed: runout.failed)
                runoutEntry
                cantTellWide(icon: false)
            }
            .padding(.horizontal, Space.s1)
        } else if isGrid {
            VStack(spacing: Space.s2) {
                if typeSize.isAccessibilitySize {
                    grid
                } else {
                    ScrollView { grid.padding(.bottom, Space.s6) }
                        .frame(maxHeight: 264)
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.82), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                        .accessibilityLabel("Answers, \(question.options.count) in all, most likely first")
                }
                cantTellWide(icon: true)
            }
            .padding(.horizontal, Space.s1)
        } else {
            // I can't tell is the last tile when it completes a row, else a wide button.
            let tileForCantTell = !question.options.count.isMultiple(of: 2) || typeSize.isAccessibilitySize
            let items = question.options.map(Optional.some) + (tileForCantTell ? [nil] : [])
            LazyVGrid(columns: columns(2), spacing: Space.s2 + 2) {
                ForEach(items, id: \.self) { option in
                    if let option { tile(option) } else { cantTellTile }
                }
            }
            if !tileForCantTell { cantTellWide(icon: true).padding(.horizontal, Space.s1) }
            if takesRunout { runoutEntry.padding(.horizontal, Space.s1) }
        }
    }

    @ViewBuilder
    private var runoutEntry: some View {
        RunoutField(side: question.detail.side, entry: $runout, listening: phase == .listening, voiceAvailable: phase.isOn, onSubmit: onRunout, onMic: onStatus)
        if runout.failed {
            FieldError(message: "No runout is close to this. Read it again, or type it.")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Seven or more answers: code tiles for countries, else answer tiles.
    private var grid: some View {
        LazyVGrid(columns: columns(question.detail.kind == .country ? 3 : 2), spacing: Space.s2) {
            ForEach(question.options, id: \.self) { option in
                if question.detail.kind == .country {
                    Button { onAnswer(option) } label: { CodeTile(option: option, keeps: keeps[option]) }
                        .buttonStyle(AnswerTileStyle(state: state(of: option), code: true))
                        .accessibilityLabel("\(Vocabulary.countryName(option)), keeps \(keeps[option] ?? 0)")
                } else {
                    tile(option)
                }
            }
        }
    }

    private func columns(_ count: Int) -> [GridItem] {
        let n = typeSize.isAccessibilitySize ? max(1, count - 1) : count
        return Array(repeating: GridItem(.flexible(), spacing: count == 3 ? Space.s2 : Space.s2 + 2), count: n)
    }

    private func state(of option: String?) -> AnswerTileStyle.State {
        guard let landed else { return .rest }
        return landed == option ? .chosen : .dropped
    }

    private func tile(_ option: String) -> some View {
        let chosen = state(of: option) == .chosen
        let kept = keeps[option] ?? 0
        return Button { onAnswer(option) } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    if let color = swatch(option) { VinylSwatch(color: color) }
                    Spacer(minLength: 0)
                    if chosen { ChosenCheck() }
                }
                Spacer(minLength: Space.s3)
                Text(question.detail.kind == .country ? Vocabulary.countryName(option) : option)
                    .displayFont(.tileLabel)
                    .fixedSize(horizontal: false, vertical: true)
                Text(chosen ? "\(kept) left" : "keeps \(kept)")
                    .font(.footnote.weight(.medium).monospacedDigit())
                    .foregroundStyle(chosen ? Color.onAccent : .textSecondary)
            }
        }
        .buttonStyle(AnswerTileStyle(state: state(of: option)))
        .accessibilityLabel("\(option), keeps \(kept)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// A colour answer shows its vinyl: every option of a colour choice, or
    /// Yes when the question asks about one colour.
    private func swatch(_ option: String) -> Color? {
        if question.options.allSatisfy({ Vocabulary.swatch($0) != nil }) { return Vocabulary.swatch(option) }
        if question.detail.kind == .feature, option == Detail.yes, let value = question.detail.value { return Vocabulary.swatch(value) }
        return nil
    }

    private var cantTellTile: some View {
        Button { onAnswer(nil) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: "questionmark.circle").font(.system(size: 30)).foregroundStyle(.textSecondary)
                Spacer(minLength: Space.s3)
                Text("I can\u{2019}t tell").displayFont(.tileLabel)
                Text("skips this one").font(.footnote.weight(.medium)).foregroundStyle(.textSecondary)
            }
        }
        .buttonStyle(AnswerTileStyle(state: landed == nil ? .rest : landed! == nil ? .chosen : .dropped, cantTell: true))
    }

    private func cantTellWide(icon: Bool) -> some View {
        Button { onAnswer(nil) } label: {
            Label { Text("I can\u{2019}t tell") } icon: {
                if icon { Image(systemName: "questionmark.circle").foregroundStyle(.textSecondary) }
            }
            .font(.title2.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(AnswerTileStyle(state: landed == nil ? .rest : landed! == nil ? .chosen : .dropped, cantTell: true, wide: true))
    }

    // MARK: Dock

    private var dockBar: some View {
        GlassDock {
            Button("Previous question", systemImage: "arrow.uturn.backward", action: onBack)
                .buttonStyle(DockIconButtonStyle())
                .disabled(!canGoBack)
            if checksRunout {
                Button("Check runout", action: onRunout)
                    .buttonStyle(.cta)
                    .disabled(runout.text.trimmingCharacters(in: .whitespaces).isEmpty)
            } else {
                VoiceStatus(phase: phase, action: onStatus)
            }
            Button(phase.isOn ? "Voice on" : "Voice off", systemImage: phase.isOn ? "mic.fill" : "mic.slash", action: onToggleVoice)
                .buttonStyle(DockIconButtonStyle(tint: phase.isOn ? .accentText : .textPrimary))
                .disabled(phase.isUnavailable)
                .accessibilityLabel(phase.isUnavailable ? "Voice unavailable" : "Voice")
                .accessibilityValue(phase.isOn ? "On" : "Off")
        }
    }
}

/// The dock's status: what voice is doing, in words.
struct VoiceStatus: View {
    let phase: VoicePhase
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon
                Text(label).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.headline)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: Size.dockButton)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Not `.disabled`: the status stays readable in its own colour.
        .allowsHitTesting(phase != .off && !phase.isUnavailable)
        .accessibilityRemoveTraits(phase == .off || phase.isUnavailable ? .isButton : [])
        .accessibilityLabel(accessibility)
        .accessibilityAddTraits(.updatesFrequently)
    }

    @ViewBuilder
    private var icon: some View {
        switch phase {
        case .speaking: Image(systemName: "speaker.wave.2.fill").symbolEffect(.variableColor.iterative)
        case .listening: LevelBars().frame(width: 30, height: 22)
        case .heard: Image(systemName: "checkmark.circle")
        case .missed: Image(systemName: "mic.fill").symbolEffect(.bounce, value: phase)
        case .idle: Image(systemName: "mic.fill")
        case .off, .unavailable: Image(systemName: "hand.tap")
        }
    }

    private var label: String {
        switch phase {
        case .speaking: "Asking\u{2026}"
        case .listening: "Listening"
        case .heard(let said): "Heard \u{201C}\(said)\u{201D}"
        case .missed: "Say it again"
        case .idle: "Tap to answer by voice"
        case .off, .unavailable: "Tap an answer"
        }
    }

    private var color: Color {
        switch phase {
        case .speaking, .listening, .idle: .accentText
        case .heard: .success
        case .missed: .warning
        case .off, .unavailable: .textSecondary
        }
    }

    private var accessibility: String {
        switch phase {
        case .speaking: "Waxprint is asking. Tap to answer by voice now."
        case .listening: "Listening. Tap to stop."
        case .heard(let said): "Heard \(said)."
        case .missed: "Didn\u{2019}t catch that. Tap to say it again."
        case .idle: "Tap to answer by voice."
        case .off: "Voice is off. Tap an answer."
        case .unavailable(nil): "No microphone. Tap an answer."
        case .unavailable(let reason?): "Voice isn\u{2019}t working. \(reason) Tap an answer."
        }
    }
}

/// What voice is saying or heard, in big type under the question.
struct LiveCaption: View {
    let label: String
    let labelColor: Color
    let text: String
    let textColor: Color
    var small = false
    /// One line that keeps the end, for words still coming in.
    var latest = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(labelColor)
            Group {
                if small { Text(text).font(.body.weight(.semibold)) } else { Text(text).displayFont(.captionLive) }
            }
            .foregroundStyle(textColor)
            .lineLimit(latest ? 1 : nil)
            .truncationMode(.head)
            .fixedSize(horizontal: false, vertical: !latest)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// An answer tile: neutral at rest, accent once chosen, faded once removed.
struct AnswerTileStyle: ButtonStyle {
    enum State { case rest, chosen, dropped }
    var state: State = .rest
    var cantTell = false
    var code = false
    var wide = false

    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let radius = wide ? 30 : code ? Radius.md : Radius.lg
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let chosen = state == .chosen
        configuration.label
            .foregroundStyle(chosen ? Color.onAccent : .textPrimary)
            .padding(.horizontal, code ? 10 : Space.s4)
            .padding(.vertical, code ? 10 : 14)
            .frame(maxWidth: .infinity, minHeight: wide ? 60 : code ? Size.tileCode : Size.tile, alignment: .leading)
            .background {
                if chosen {
                    shape.fill(Color.accent)
                } else if cantTell {
                    shape.strokeBorder(Color.lineStrong, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                } else {
                    shape.fill(configuration.isPressed ? Color.bgRaised : .bgSurface)
                        .overlay(shape.strokeBorder(contrast == .increased ? Color.lineStrong : .lineHairline, lineWidth: 1))
                        .raisedShadow()
                }
            }
            .contentShape(shape)
            .opacity(state == .dropped ? Opacity.drop : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

/// The check on a chosen tile.
struct ChosenCheck: View {
    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 15, weight: .heavy))
            .foregroundStyle(Color.accent)
            .frame(width: 30, height: 30)
            .background(Color.onAccent, in: .circle)
            .accessibilityHidden(true)
    }
}

/// A country as a short code with its count: "UK 9 / United Kingdom".
private struct CodeTile: View {
    let option: String
    let keeps: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top) {
                Text(Vocabulary.countryCode(option) ?? option)
                    .displayFont(.tileCode)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Spacer(minLength: 2)
                Text(keeps.map(String.init) ?? "").font(.footnote.weight(.medium).monospacedDigit()).foregroundStyle(.textSecondary)
            }
            Spacer(minLength: 0)
            Text(Vocabulary.countryName(option)).font(.caption.weight(.medium)).foregroundStyle(.textSecondary)
                .lineLimit(2)
        }
    }
}

/// The runout as it was read, set along the edge of a record.
struct RunoutArc: View {
    let text: String
    var unmatched: Set<String> = []
    var failed = false

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: 560)
            context.fill(Path(ellipseIn: CGRect(x: center.x - 560, y: center.y - 560, width: 1120, height: 1120)), with: .color(.vinyl))
            for r in stride(from: 504.0, through: 552, by: 6) {
                context.stroke(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)), with: .color(.groove), lineWidth: 1)
            }
            context.fill(Path(ellipseIn: CGRect(x: center.x - 458, y: center.y - 458, width: 916, height: 916)), with: .color(.accent))

            // Characters along a circle of radius 470 whose top sits near the card's bottom.
            // The design's arc: from (30, 104) to (328, 104) on a 358 pt card, radius 470.
            let radius = 470.0, arcCenter = CGPoint(x: size.width / 2, y: 104 + 445.8)
            let characters = Array(text.uppercased())
            let advance = 14.4
            let total = advance * Double(characters.count)
            var words: [(String, Bool)] = []
            for word in text.uppercased().split(separator: " ", omittingEmptySubsequences: false) {
                words.append((String(word), unmatched.contains(String(word))))
            }
            var flags: [Bool] = []
            for (i, (word, bad)) in words.enumerated() {
                flags += Array(repeating: bad, count: word.count)
                if i < words.count - 1 { flags.append(false) }
            }
            for (i, character) in characters.enumerated() {
                let angle = (Double(i) * advance + advance / 2 - total / 2) / radius
                var c = context
                c.translateBy(x: arcCenter.x + radius * sin(angle), y: arcCenter.y - radius * cos(angle))
                c.rotate(by: .radians(angle))
                let bad = i < flags.count && flags[i]
                c.draw(Text(String(character)).font(.system(size: 19, weight: .semibold, design: .monospaced))
                    .foregroundStyle(bad ? Color(red: 1, green: 0.42, blue: 0.506) : Color(red: 0.957, green: 0.937, blue: 0.918)), at: .zero, anchor: .bottom)
            }
        }
        .frame(height: 112)
        .frame(maxWidth: .infinity)
        .background(Color.bgInset)
        .clipShape(.rect(cornerRadius: Radius.lg, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// The runout entry: side badge, the code in mono, and the mic.
private struct RunoutField: View {
    let side: String?
    @Binding var entry: RunoutEntry
    let listening: Bool
    let voiceAvailable: Bool
    let onSubmit: () -> Void
    let onMic: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        FieldBox(highlighted: focused || listening, failed: entry.failed) {
            if let side {
                Text("Side \(side)").font(.factLabel).foregroundStyle(.textSecondary)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.lineStrong, lineWidth: 1))
            }
            TextField(side.map { "Type the side \($0) runout" } ?? "Type the runout", text: $entry.text)
                .font(.code)
                .foregroundStyle(.textPrimary)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($focused)
                .onSubmit(onSubmit)
                .onChange(of: entry.text) { if !listening { entry.failed = false; entry.unmatched = [] } }
                .accessibilityLabel(side.map { "Side \($0) runout" } ?? "Runout")
            MicButton(listening: listening, label: "Read the runout again", action: onMic)
                .disabled(!voiceAvailable)
        }
    }
}
