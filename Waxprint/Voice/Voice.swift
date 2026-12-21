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
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        await withCheckedContinuation { done in
            speaking = (ObjectIdentifier(utterance), done)
            synthesizer.speak(utterance)
        }
    }

    /// Speaker output and microphone input. Listening leaves the session to
    /// the capture provider, which sets it up for recording.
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
        Task { @MainActor in if self.speaking?.id == id { self.onWord?(end) } }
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
        } catch {
            VoiceLog.add("Failed: \(error.localizedDescription)")
            throw error
        }
    }

    @concurrent private nonisolated func listenOnce(vocabulary: [String], pause: Duration, onListening: @escaping @MainActor @Sendable () -> Void, onWords: @escaping @MainActor @Sendable (String) -> Void) async throws -> String {
        guard await AVCaptureDevice.requestAccess(for: .audio), let microphone = AVCaptureDevice.default(for: .audio) else {
            throw VoiceError.noMicrophone
        }
        VoiceLog.add("Microphone access granted: \(microphone.localizedName)")
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en_US")) else {
            throw VoiceError.failed(step: "English dictation", reason: "This iPhone doesn\u{2019}t support it.")
        }
        VoiceLog.add("Dictation locale \(locale.identifier); installed: \(await DictationTranscriber.installedLocales.map(\.identifier).joined(separator: ", "))")
        let transcriber = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
        let detector = SpeechDetector(detectionOptions: .init(sensitivityLevel: .medium), reportResults: true)
        let modules: [any SpeechModule] = [transcriber, detector]
        try await Self.step("Downloading the speech model") {
            if let install = try await AssetInventory.assetInstallationRequest(supporting: modules) {
                VoiceLog.add("Downloading the speech model")
                try await install.downloadAndInstall()
            }
        }
        VoiceLog.add("Speech model ready")
        try Task.checkCancellation()

        // The provider also sets up the audio session for recording, as in
        // Apple's sample; speak(_:) sets it back up for the speaker.
        VoiceLog.add("Audio session before: \(Self.describeSession())")
        let input = try await Self.step("Opening the microphone") {
            try await CaptureInputSequenceProvider.providerWithSession(from: microphone, compatibleWith: modules)
        }
        VoiceLog.add("Audio session after: \(Self.describeSession())")
        let analyzer = SpeechAnalyzer(modules: modules)
        let context = AnalysisContext()
        context.contextualStrings[.general] = Array(vocabulary.prefix(100))

        // Results arrive here; when the analyzer stops on an error, its
        // other calls only throw CancellationError, so this keeps the real one.
        let streamError = Mutex<String?>(nil)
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
                    await onWords(soFar.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                VoiceLog.add("Transcriber finished")
            } catch {
                VoiceLog.add("Transcriber error: \(String(reflecting: error))")
                streamError.withLock { $0 = $0 ?? error.localizedDescription }
                throw error
            }
            return parts.joined(separator: " ")
        }
        let observers = Self.observeInterruptions(of: input.captureSession) { reason in
            streamError.withLock { $0 = $0 ?? reason }
        }
        defer { observers.forEach(NotificationCenter.default.removeObserver) }
        let meter = AudioMeter(input.captureSession)
        defer { meter.summarize() }
        do {
            try await Self.step("Starting speech recognition") {
                try await analyzer.setContext(context)
                try await analyzer.start(inputSequence: input.analyzerInputs.map { input in
                    meter.measure(input)
                    // On Nick's iPhone the provider's timestamps overlap,
                    // and the analyzer stops with "Audio input timestamp
                    // overlaps or precedes prior audio input". Without a
                    // start time each chunk follows the one before, as
                    // live audio does. `buffer` is deprecated, but it's
                    // the only way to rebuild an input without its time.
                    return AnalyzerInput(buffer: input.buffer)
                })
            }
            input.captureSession.startRunning()
            guard input.captureSession.isRunning else {
                throw VoiceError.failed(step: "Opening the microphone", reason: "The capture session didn\u{2019}t start.")
            }
            VoiceLog.add("Microphone open, listening")
            await onListening()
            if let detectorError = await waitForEndOfAnswer(detector, pause: pause) {
                streamError.withLock { $0 = $0 ?? detectorError }
            }
            try Task.checkCancellation()
            try await Self.step("Finishing speech recognition") { try await analyzer.finalize(through: nil) }
            await analyzer.cancelAndFinishNow()
            input.captureSession.stopRunning()
            return try await Self.step("Reading the transcript") { try await transcript.value }
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            transcript.cancel()
            await analyzer.cancelAndFinishNow()
            input.captureSession.stopRunning()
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

    /// Logs capture errors, interruptions (a call, Siri, another app taking
    /// the microphone) and route changes while listening; `onFailure` gets
    /// a capture error or interruption as the reason listening failed.
    private nonisolated static func observeInterruptions(of capture: AVCaptureSession, onFailure: @escaping @Sendable (String) -> Void) -> [any NSObjectProtocol] {
        let center = NotificationCenter.default
        return [
            center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: capture, queue: nil) { note in
                let error = note.userInfo?[AVCaptureSessionErrorKey] as? any Error
                VoiceLog.add("Capture error: \(error.map { String(reflecting: $0) } ?? "unknown")")
                onFailure("The microphone stopped: \(error?.localizedDescription ?? "unknown error").")
            },
            center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: capture, queue: nil) { note in
                let reason = note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
                VoiceLog.add("Capture interrupted, reason \(reason.map(String.init) ?? "unknown")")
                onFailure("Another app or a call took the microphone.")
            },
            center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: capture, queue: nil) { _ in
                VoiceLog.add("Capture interruption ended")
            },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                // 1 is began, 0 ended.
                VoiceLog.add("Audio session interruption, type \(type.map(String.init) ?? "unknown")")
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

    /// Returns when the answer ends, with the speech detector's error if it failed.
    @concurrent private nonisolated func waitForEndOfAnswer(_ detector: SpeechDetector, pause: Duration) async -> String? {
        let hearing = Hearing()
        let start = ContinuousClock.now
        let failure = Mutex<String?>(nil)
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                do {
                    for try await result in detector.results {
                        VoiceLog.add(result.speechDetected ? "Speech detected" : "Quiet")
                        hearing.update(speech: result.speechDetected)
                    }
                    VoiceLog.add("Speech detector finished")
                } catch {
                    VoiceLog.add("Speech detector error: \(String(reflecting: error))")
                    failure.withLock { $0 = error.localizedDescription }
                }
            }
            group.addTask {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(250))
                    if hearing.isDone(since: start, pause: pause) {
                        VoiceLog.add("Stopped listening")
                        return
                    }
                }
            }
            await group.next()
            group.cancelAll()
        }
        return failure.withLock { $0 }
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

/// Counts the audio reaching the analyzer and logs the microphone's level
/// each second, so the log shows whether it hears anything at all.
private nonisolated final class AudioMeter: Sendable {
    private struct State {
        var chunks = 0
        var seconds = 0.0
        var lastLog: ContinuousClock.Instant?
        /// Where the previous chunk ended, in the provider's timestamps.
        var lastEnd: CMTime?
        var overlaps = 0
    }

    private let state = Mutex(State())
    /// Read only for their level; the capture session owns them.
    nonisolated(unsafe) private let channels: [AVCaptureAudioChannel]

    init(_ capture: AVCaptureSession) {
        channels = capture.connections.flatMap(\.audioChannels)
    }

    func measure(_ input: AnalyzerInput) {
        let now = ContinuousClock.now
        let line: String? = state.withLock { s in
            s.chunks += 1
            s.seconds += input.bufferDuration.seconds.isFinite ? input.bufferDuration.seconds : 0
            var overlap: String?
            if let start = input.bufferStartTime {
                if let end = s.lastEnd, start < end {
                    s.overlaps += 1
                    if s.overlaps <= 3 {
                        overlap = String(format: "Audio timestamp overlap: chunk starts %.1f ms before the previous one ended", (end - start).seconds * 1000)
                    }
                }
                s.lastEnd = start + input.bufferDuration
            }
            if let overlap { return overlap }
            if s.chunks == 1 {
                s.lastLog = now
                return "First audio: \(input.bufferFormat.sampleRate) Hz"
            }
            guard let last = s.lastLog, now - last >= .seconds(1) else { return nil }
            s.lastLog = now
            return "Microphone level \(level)"
        }
        if let line { VoiceLog.add(line) }
    }

    func summarize() {
        let (chunks, seconds, overlaps) = state.withLock { ($0.chunks, $0.seconds, $0.overlaps) }
        VoiceLog.add(chunks == 0 ? "No audio reached speech recognition" : String(format: "Audio: %d chunks, %.1f s, %d timestamp overlaps", chunks, seconds, overlaps))
    }

    /// Near −120 dB is silence; speech close to the phone is roughly −40 to −10 dB.
    private var level: String {
        guard !channels.isEmpty else { return "unknown (no audio channel)" }
        return channels.map { String(format: "%.0f dB", $0.averagePowerLevel) }.joined(separator: ", ")
    }
}

/// When Nick started talking and when he last went quiet.
private nonisolated final class Hearing: Sendable {
    private struct State {
        var heard = false
        var silentSince: ContinuousClock.Instant?
    }

    private let state = Mutex(State())

    func update(speech: Bool) {
        let now = ContinuousClock.now
        state.withLock { s in
            if speech {
                s.heard = true
                s.silentSince = nil
            } else if s.heard, s.silentSince == nil {
                s.silentSince = now
            }
        }
    }

    func isDone(since start: ContinuousClock.Instant, pause: Duration) -> Bool {
        let now = ContinuousClock.now
        return state.withLock { s in
            if let quiet = s.silentSince { return now - quiet >= pause }
            return now - start >= (s.heard ? .seconds(40) : .seconds(8))
        }
    }
}
