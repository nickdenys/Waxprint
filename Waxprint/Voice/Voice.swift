import AVFoundation
import Speech
import Synchronization

enum VoiceError: LocalizedError {
    case noMicrophone
    /// A step of listening failed, with the system's reason.
    case failed(step: String, reason: String)

    var errorDescription: String? {
        switch self {
        case .noMicrophone: "Waxprint can't use the microphone. Allow it in Settings, or tap your answers."
        case .failed(let step, let reason): "\(step) failed: \(reason)"
        }
    }
}

/// Speaks questions and listens for answers, all on the phone (ADR 5).
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var speaking: (id: ObjectIdentifier, done: CheckedContinuation<Void, Never>)?
    /// Called with the end of each word as it starts being spoken, in UTF-16 offsets.
    private var onWord: ((Int) -> Void)?
    /// For each UTF-16 offset in the spoken text, the offset in the shown text.
    private var shownOffset: [Int] = []

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Speaks `text` and returns when it's done or interrupted. `onWord` gets
    /// the UTF-16 offset where each word ends as it starts being spoken.
    func speak(_ text: String, onWord: ((Int) -> Void)? = nil) async {
        stopSpeaking()
        self.onWord = onWord
        Self.activateSession()
        let spoken = Self.spoken(text)
        shownOffset = spoken.shownOffset
        let utterance = AVSpeechUtterance(attributedString: Self.pronounced(spoken.text))
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        await withCheckedContinuation { done in
            speaking = (ObjectIdentifier(utterance), done)
            synthesizer.speak(utterance)
        }
    }

    /// What the voice reads for `text`, and for each UTF-16 offset in it the
    /// matching offset in `text`, so word highlighting follows the shown text.
    /// The voice reads a closing quote after a number as inches ("SES 123
    /// inches"), so quote marks become spaces. Numbers in codes get spaces
    /// between their digits so they're read one digit at a time (see `spelled`).
    nonisolated static func spoken(_ text: String) -> (text: String, shownOffset: [Int]) {
        let longNumbers = spelled(text)
        var spoken = "", offsets: [Int] = [], shown = 0
        for index in text.indices {
            let character = text[index], width = character.utf16.count
            let said: Character = "\"\u{201C}\u{201D}\u{2033}".contains(character) ? " " : character
            spoken.append(said)
            offsets += Array(repeating: shown, count: said.utf16.count)
            shown += width
            let next = text.index(after: index)
            if next < text.endIndex, longNumbers.contains(where: { $0.contains(index) && $0.contains(next) }) {
                spoken.append(" ")
                offsets.append(shown)
            }
        }
        offsets.append(shown)
        return (spoken, offsets)
    }

    /// The numbers to read one digit at a time: those inside a quoted Discogs
    /// value ("SES 123"), those joined to letters, "-" or "/" ("SLS-123"), and
    /// any of 5 digits or more. Units, decades and ordinals stay whole: "180g",
    /// "12-inch", "45 RPM", "1970s", "20th".
    nonisolated static func spelled(_ text: String) -> [Range<String.Index>] {
        var quoted: [Range<String.Index>] = []
        var open: String.Index?
        for index in text.indices {
            if text[index] == "\u{201C}" { open = index }
            if text[index] == "\u{201D}", let start = open { quoted.append(start..<index); open = nil }
        }
        let joiner = { (c: Character?) in c.map { $0.isLetter || $0 == "-" || $0 == "/" } ?? false }
        return text.ranges(of: /\d{2,}/).filter { run in
            if text[run.upperBound...].prefixMatch(of: /(?i)g\b|-inch|\s*(?:rpm|\u{2153})|s\b|st\b|nd\b|rd\b|th\b/) != nil { return false }
            let before = run.lowerBound > text.startIndex ? text[text.index(before: run.lowerBound)] : nil
            let after = run.upperBound < text.endIndex ? text[run.upperBound] : nil
            return text.distance(from: run.lowerBound, to: run.upperBound) >= 5
                || quoted.contains { $0.contains(run.lowerBound) }
                || joiner(before) || joiner(after)
        }
    }

    /// Words in questions and Discogs values the voice says wrong, with what
    /// to say instead, in IPA. Only the captured part gets the pronunciation.
    nonisolated(unsafe) private static let pronunciations: [(Regex<(Substring, Substring)>, String)] = [
        // The noun, not the verb re-CORD: "Does the sleeve or record show…".
        (/(?i)\b(record)\b/, "ˈɹɛkɚd"),
        (/(?i)\b(records)\b/, "ˈɹɛkɚdz"),
        // Discogs' "Live" format is the adjective, not the verb "liv".
        (/\b(Live)\b/, "laɪv"),
        // "side A runout" read as the article: "side uh".
        (/\bside (A)\b/, "eɪ"),
        (/\b(Ltd)\b/, "ˈlɪmɪtɪd"),
        (/\b(Mfg)\b/, "ˌmænjəˈfæktʃɚɪŋ"),
        // "180g" read as "180 gee".
        (/\d(g)\b/, "ɡɹæm"),
        // The decade hint's "℗ year".
        (/(℗)/, "pi"),
    ]

    /// Gives words the voice says wrong their right pronunciation. The text
    /// stays the same, so `onWord`'s offsets still match.
    nonisolated static func pronounced(_ text: String) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text)
        for (pattern, ipa) in pronunciations {
            for match in text.matches(of: pattern) {
                result.addAttribute(NSAttributedString.Key(AVSpeechSynthesisIPANotationAttribute), value: ipa, range: NSRange(match.output.1.startIndex..<match.output.1.endIndex, in: text))
            }
        }
        return result
    }

    /// Speaker output and microphone input, for speaking and listening.
    nonisolated static func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .duckOthers])
        try? session.setActive(true)
    }

    func stopSpeaking() {
        onWord = nil
        speaking?.done.resume()
        speaking = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    /// Stops speaking and lets other apps' audio return to full volume.
    func finish() {
        stopSpeaking()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance), end = characterRange.upperBound
        Task { @MainActor in
            if self.speaking?.id == id { self.onWord?(self.shownOffset[min(end, self.shownOffset.count - 1)]) }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }

    private func finished(_ id: ObjectIdentifier) {
        guard speaking?.id == id else { return }
        onWord = nil
        speaking?.done.resume()
        speaking = nil
    }

    /// Listens in English, off the main thread. Gives up after 8 seconds if
    /// Nick says nothing, and otherwise ends once he has been quiet for
    /// `pause`, or after 40 seconds. `vocabulary` primes recognition with
    /// words like "UTOPIA". `onWords` gets what's been said so far, while
    /// Nick talks. `onListening` runs once the microphone is open,
    /// since setting up can take a moment and words said before are lost.
    /// `source` names the screen in the voice log, such as "Start: catalog number".
    @concurrent nonisolated func listen(source: String, vocabulary: [String], pause: Duration, onListening: @escaping @MainActor @Sendable () -> Void = {}, onWords: @escaping @MainActor @Sendable (String) -> Void = { _ in }) async throws -> String {
        VoiceLog.begin(source)
        do {
            let said = try await listenOnce(vocabulary: vocabulary, pause: pause, onListening: onListening, onWords: onWords)
            VoiceLog.add("Done: \(said.isEmpty ? "heard no words" : "\u{201C}\(said)\u{201D}")")
            return said
        } catch is CancellationError where Task.isCancelled {
            VoiceLog.add("Cancelled: tapped, answered, or left the screen")
            throw CancellationError()
        } catch {
            VoiceLog.add("Failed: \(error.localizedDescription)")
            throw error
        }
    }

    @concurrent private nonisolated func listenOnce(vocabulary: [String], pause: Duration, onListening: @escaping @MainActor @Sendable () -> Void, onWords: @escaping @MainActor @Sendable (String) -> Void) async throws -> String {
        guard await AVAudioApplication.requestRecordPermission() else { throw VoiceError.noMicrophone }
        VoiceLog.add("Microphone access granted")
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en_US")) else {
            throw VoiceError.failed(step: "English dictation", reason: "This iPhone doesn\u{2019}t support it.")
        }
        VoiceLog.add("Dictation locale \(locale.identifier); installed: \(await DictationTranscriber.installedLocales.map(\.identifier).joined(separator: ", "))")
        let transcriber = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
        // No SpeechDetector: on Nick's iPhone it reported nothing at all, so
        // the end of an answer comes from the words instead (Hearing).
        let modules: [any SpeechModule] = [transcriber]
        try await Self.step("Downloading the speech model") {
            if let install = try await AssetInventory.assetInstallationRequest(supporting: modules) {
                VoiceLog.add("Downloading the speech model")
                try await install.downloadAndInstall()
            }
        }
        VoiceLog.add("Speech model ready")
        try Task.checkCancellation()

        // The microphone feeds an audio engine, and AnalyzerInputConverter
        // turns its buffers into analyzer input without timestamps. Apple's
        // CaptureInputSequenceProvider changed the audio session's category
        // after a question was spoken, and the timestamps it then sent
        // overlapped, which stops the analyzer. The session stays the one
        // the question was spoken in, so the route doesn't change.
        Self.activateSession()
        VoiceLog.add("Audio session: \(Self.describeSession())")
        nonisolated(unsafe) let converter = try await Self.step("Preparing the audio") {
            try await AnalyzerInputConverter.converter(compatibleWith: modules)
        }
        let engine = AVAudioEngine()
        let microphone = engine.inputNode
        let format = microphone.outputFormat(forBus: 0)
        VoiceLog.add("Microphone format: \(format.sampleRate) Hz, \(format.channelCount) channel(s)")
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw VoiceError.failed(step: "Opening the microphone", reason: "The microphone gave no audio format.")
        }
        let analyzer = SpeechAnalyzer(modules: modules)
        let context = AnalysisContext()
        context.contextualStrings[.general] = Array(vocabulary.prefix(100))

        // Results arrive here; when the analyzer stops on an error, its
        // other calls only throw CancellationError, so this keeps the real one.
        let streamError = Mutex<String?>(nil)
        let hearing = Hearing()
        let transcript = Task {
            // Volatile results are guesses that a final result later
            // replaces, so only final ones make up the answer.
            var parts: [String] = []
            var loggedGuess = false
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    if result.isFinal {
                        VoiceLog.add("Transcriber: \u{201C}\(text)\u{201D}")
                        parts.append(text)
                    } else if !loggedGuess {
                        VoiceLog.add("Transcriber first guess: \u{201C}\(text)\u{201D}")
                        loggedGuess = true
                    }
                    let soFar = (parts + (result.isFinal ? [] : [text])).joined(separator: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    hearing.update(soFar)
                    await onWords(soFar)
                }
                VoiceLog.add("Transcriber finished")
            } catch is CancellationError {
                // Finishing the analyzer ends the results this way, after
                // every result already given, so those still count.
                VoiceLog.add("Transcriber stopped")
            } catch {
                VoiceLog.add("Transcriber error: \(String(reflecting: error))")
                streamError.withLock { $0 = $0 ?? error.localizedDescription }
                throw error
            }
            return parts.joined(separator: " ")
        }
        let observers = Self.observeInterruptions(of: engine) { reason in
            streamError.withLock { $0 = $0 ?? reason }
        }
        defer { observers.forEach(NotificationCenter.default.removeObserver) }
        let meter = AudioMeter()
        defer { meter.summarize() }
        let (inputs, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
        // Runs on the audio thread, one buffer at a time.
        microphone.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            meter.measure(buffer)
            do {
                for input in try converter.convert(buffer, at: nil) { feed.yield(input) }
            } catch {
                VoiceLog.add("Audio conversion error: \(String(reflecting: error))")
                streamError.withLock { $0 = $0 ?? error.localizedDescription }
            }
        }
        func stopMicrophone() {
            microphone.removeTap(onBus: 0)
            engine.stop()
            if let rest = try? converter.flush() { rest.forEach { feed.yield($0) } }
            feed.finish()
        }
        do {
            try await Self.step("Starting speech recognition") {
                try await analyzer.setContext(context)
                try await analyzer.start(inputSequence: inputs)
            }
            try await Self.step("Opening the microphone") { try engine.start() }
            VoiceLog.add("Microphone open, listening")
            await onListening()
            let start = ContinuousClock.now
            while !Task.isCancelled, streamError.withLock({ $0 }) == nil, !hearing.isDone(since: start, pause: pause) {
                try? await Task.sleep(for: .milliseconds(250))
            }
            VoiceLog.add("Stopped listening")
            try Task.checkCancellation()
            stopMicrophone()
            // On Nick's iPhone finalizing once never returned after "No" was
            // heard, so it gets 2 seconds, then the words so far are used.
            let finalized = await withTaskGroup(of: Bool.self) { group in
                group.addTask { (try? await analyzer.finalize(through: nil)) != nil }
                group.addTask {
                    try? await Task.sleep(for: .seconds(2))
                    return false
                }
                let first = await group.next() ?? false
                if !first { await analyzer.cancelAndFinishNow() }
                group.cancelAll()
                return first
            }
            if !finalized { VoiceLog.add("Finishing took over 2 s; using the words so far") }
            await analyzer.cancelAndFinishNow()
            let said = try await Self.step("Reading the transcript") { try await transcript.value }
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return said.isEmpty ? hearing.words : said
        } catch {
            transcript.cancel()
            stopMicrophone()
            await analyzer.cancelAndFinishNow()
            if !Task.isCancelled, let reason = streamError.withLock({ $0 }) {
                throw VoiceError.failed(step: "Speech recognition", reason: reason)
            }
            throw error
        }
    }

    private nonisolated static func describeSession() -> String {
        let session = AVAudioSession.sharedInstance()
        let inputs = session.currentRoute.inputs.map(\.portName).joined(separator: ", ")
        return "\(session.category.rawValue), \(session.mode.rawValue), input \(inputs.isEmpty ? "none" : inputs), input available \(session.isInputAvailable)"
    }

    /// Logs interruptions (a call, Siri, another app taking the microphone),
    /// route changes, and audio engine restarts while listening; `onFailure`
    /// gets an interruption or engine restart as the reason listening failed.
    private nonisolated static func observeInterruptions(of engine: AVAudioEngine, onFailure: @escaping @Sendable (String) -> Void) -> [any NSObjectProtocol] {
        let center = NotificationCenter.default
        return [
            // The engine stops itself when the audio hardware changes.
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { _ in
                VoiceLog.add("Audio engine configuration changed: \(describeSession())")
                onFailure("The microphone stopped when the audio route changed.")
            },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                // 1 is began, 0 ended.
                VoiceLog.add("Audio session interruption, type \(type.map(String.init) ?? "unknown")")
                if type == 1 { onFailure("Another app or a call took the microphone.") }
            },
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil) { note in
                let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                VoiceLog.add("Audio route changed (reason \(reason.map(String.init) ?? "unknown")): \(describeSession())")
            },
        ]
    }

    /// Runs one step of listening, naming it in any error so a failure on
    /// the phone says where it happened. A CancellationError while nobody
    /// cancelled means the analyzer stopped on its own, so it's named too.
    private nonisolated static func step<T>(_ name: String, _ work: () async throws -> T) async throws -> T {
        do {
            return try await work()
        } catch let error as CancellationError where Task.isCancelled {
            throw error
        } catch is CancellationError {
            throw VoiceError.failed(step: name, reason: "Speech recognition stopped unexpectedly.")
        } catch {
            throw VoiceError.failed(step: name, reason: error.localizedDescription)
        }
    }
}

/// What happened during the last few listens, with seconds since each
/// started, for Settings to show and copy when voice misbehaves.
nonisolated enum VoiceLog {
    private struct Attempt {
        var start: ContinuousClock.Instant
        var lines: [String]
    }

    private static let attempts = Mutex<[Attempt]>([])

    static func begin(_ source: String) {
        let now = ContinuousClock.now
        let date = Date.now.formatted(date: .abbreviated, time: .standard)
        attempts.withLock { a in
            a.insert(Attempt(start: now, lines: ["\(source), \(date)"]), at: 0)
            a = Array(a.prefix(5))
        }
    }

    /// Adds a line to the newest attempt.
    static func add(_ line: String) {
        let now = ContinuousClock.now
        attempts.withLock { a in
            guard !a.isEmpty else { return }
            let elapsed = (now - a[0].start).components
            let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
            a[0].lines.append(String(format: "%6.2f s  ", seconds) + line)
        }
    }

    /// Newest first, a blank line between attempts.
    static var text: String {
        attempts.withLock { $0.map { $0.lines.joined(separator: "\n") }.joined(separator: "\n\n") }
    }
}

/// Counts the microphone's audio and logs its loudest level each second,
/// so the log shows whether it hears anything at all.
private nonisolated final class AudioMeter: Sendable {
    private struct State {
        var buffers = 0
        var seconds = 0.0
        var peak: Float = 0
        var lastLog: ContinuousClock.Instant?
    }

    private let state = Mutex(State())

    func measure(_ buffer: AVAudioPCMBuffer) {
        let level = Self.peak(of: buffer)
        let now = ContinuousClock.now
        let line: String? = state.withLock { s in
            s.buffers += 1
            s.seconds += Double(buffer.frameLength) / buffer.format.sampleRate
            s.peak = max(s.peak, level)
            if s.buffers == 1 {
                s.lastLog = now
                return "First audio"
            }
            guard let last = s.lastLog, now - last >= .seconds(1) else { return nil }
            defer { s.peak = 0; s.lastLog = now }
            return "Microphone level \(Self.decibels(s.peak))"
        }
        if let line { VoiceLog.add(line) }
    }

    func summarize() {
        let (buffers, seconds) = state.withLock { ($0.buffers, $0.seconds) }
        VoiceLog.add(buffers == 0 ? "No audio from the microphone" : String(format: "Audio: %d buffers, %.1f s", buffers, seconds))
    }

    /// Silence is below about −60 dB; speech close to the phone is roughly −30 to −5 dB.
    private static func decibels(_ peak: Float) -> String {
        peak > 0 ? String(format: "%.0f dB", 20 * log10(peak)) : "silent"
    }

    private static func peak(of buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData else { return 0 }
        let samples = UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength))
        return samples.reduce(0) { max($0, abs($1)) }
    }
}

/// When Nick's words last changed. While he talks, the transcriber keeps
/// revising its guess, so words that stop changing mean he has stopped.
private nonisolated final class Hearing: Sendable {
    private struct State {
        var words = ""
        var changed: ContinuousClock.Instant?
    }

    private let state = Mutex(State())

    /// The latest words, final or not.
    var words: String { state.withLock { $0.words } }

    func update(_ words: String) {
        let now = ContinuousClock.now
        state.withLock { s in
            guard words != s.words else { return }
            s.words = words
            if !words.isEmpty { s.changed = now }
        }
    }

    /// Done once the words have stood still for `pause`, after 8 seconds
    /// without any, or after 40 seconds in all.
    func isDone(since start: ContinuousClock.Instant, pause: Duration) -> Bool {
        let now = ContinuousClock.now
        return state.withLock { s in
            guard let changed = s.changed else { return now - start >= .seconds(8) }
            return now - changed >= pause || now - start >= .seconds(40)
        }
    }
}
