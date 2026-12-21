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
    /// words like "UTOPIA". `onListening` runs once the microphone is open,
    /// since setting up can take a moment and words said before are lost.
    @concurrent nonisolated func listen(vocabulary: [String], pause: Duration, onListening: @escaping @MainActor @Sendable () -> Void = {}) async throws -> String {
        VoiceLog.begin()
        do {
            let said = try await listenOnce(vocabulary: vocabulary, pause: pause, onListening: onListening)
            VoiceLog.add("Done: \(said.isEmpty ? "heard no words" : "\u{201C}\(said)\u{201D}")")
            return said
        } catch {
            VoiceLog.add("Failed: \(error.localizedDescription)")
            throw error
        }
    }

    @concurrent private nonisolated func listenOnce(vocabulary: [String], pause: Duration, onListening: @escaping @MainActor @Sendable () -> Void) async throws -> String {
        guard await AVCaptureDevice.requestAccess(for: .audio), let microphone = AVCaptureDevice.default(for: .audio) else {
            throw VoiceError.noMicrophone
        }
        VoiceLog.add("Microphone access granted: \(microphone.localizedName)")
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en_US")) else {
            throw VoiceError.failed(step: "English dictation", reason: "This iPhone doesn\u{2019}t support it.")
        }
        VoiceLog.add("Dictation locale \(locale.identifier); installed: \(await DictationTranscriber.installedLocales.map(\.identifier).joined(separator: ", "))")
        let transcriber = DictationTranscriber(locale: locale, preset: .shortDictation)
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
        let input = try await Self.step("Opening the microphone") {
            try await CaptureInputSequenceProvider.providerWithSession(from: microphone, compatibleWith: modules)
        }
        let session = AVAudioSession.sharedInstance()
        VoiceLog.add("Audio session \(session.category.rawValue), \(session.mode.rawValue); input \(session.currentRoute.inputs.map(\.portName).joined(separator: ", "))")
        let analyzer = SpeechAnalyzer(modules: modules)
        let context = AnalysisContext()
        context.contextualStrings[.general] = Array(vocabulary.prefix(100))

        // Results arrive here; when the analyzer stops on an error, its
        // other calls only throw CancellationError, so this keeps the real one.
        let streamError = Mutex<String?>(nil)
        let transcript = Task {
            var parts: [String] = []
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    VoiceLog.add("Transcriber: \u{201C}\(text)\u{201D}\(result.isFinal ? "" : " (not final)")")
                    parts.append(text)
                }
                VoiceLog.add("Transcriber finished")
            } catch {
                VoiceLog.add("Transcriber error: \(String(reflecting: error))")
                streamError.withLock { $0 = $0 ?? error.localizedDescription }
                throw error
            }
            return parts.joined(separator: " ")
        }
        do {
            try await Self.step("Starting speech recognition") {
                try await analyzer.setContext(context)
                try await analyzer.start(inputSequence: input.analyzerInputs)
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

/// What happened during the last listen, with seconds since it started,
/// for Settings to show and copy when voice misbehaves on the phone.
nonisolated enum VoiceLog {
    private static let state = Mutex<(start: ContinuousClock.Instant, lines: [String])>((.now, []))

    static func begin() {
        let now = ContinuousClock.now
        let date = Date.now.formatted(date: .abbreviated, time: .standard)
        state.withLock { $0 = (now, ["Listen started \(date)"]) }
    }

    static func add(_ line: String) {
        let now = ContinuousClock.now
        state.withLock { s in
            let elapsed = (now - s.start).components
            let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
            s.lines.append(String(format: "%6.2f s  ", seconds) + line)
        }
    }

    static var text: String { state.withLock { $0.lines.joined(separator: "\n") } }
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
