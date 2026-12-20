import AVFoundation
import Speech
import Synchronization

enum VoiceError: LocalizedError {
    case noMicrophone

    var errorDescription: String? { "Waxprint can't use the microphone. Allow it in Settings, or tap your answers." }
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

    /// Speaker output and microphone input. The capture session doesn't set
    /// this up itself, so listening calls it too.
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
    /// words like "UTOPIA".
    @concurrent nonisolated func listen(vocabulary: [String], pause: Duration) async throws -> String {
        guard await AVCaptureDevice.requestAccess(for: .audio), let microphone = AVCaptureDevice.default(for: .audio) else {
            throw VoiceError.noMicrophone
        }
        Self.activateSession()
        let transcriber = DictationTranscriber(locale: Locale(identifier: "en_US"), preset: .shortDictation)
        let detector = SpeechDetector(detectionOptions: .init(sensitivityLevel: .medium), reportResults: true)
        let modules: [any SpeechModule] = [transcriber, detector]
        if let install = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            try await install.downloadAndInstall()
        }
        try Task.checkCancellation()

        let input = try await CaptureInputSequenceProvider.providerWithSession(from: microphone, compatibleWith: modules)
        // Keep the speaker route set up for questions.
        input.captureSession.automaticallyConfiguresApplicationAudioSession = false
        let analyzer = SpeechAnalyzer(modules: modules)
        let context = AnalysisContext()
        context.contextualStrings[.general] = Array(vocabulary.prefix(100))

        let transcript = Task {
            var parts: [String] = []
            for try await result in transcriber.results { parts.append(String(result.text.characters)) }
            return parts.joined(separator: " ")
        }
        do {
            try await analyzer.setContext(context)
            if !input.captureSession.isRunning { input.captureSession.startRunning() }
            try await analyzer.start(inputSequence: input.analyzerInputs)
            await waitForEndOfAnswer(detector, pause: pause)
            try Task.checkCancellation()
            try await analyzer.finalize(through: nil)
            await analyzer.cancelAndFinishNow()
            input.captureSession.stopRunning()
            return try await transcript.value.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            transcript.cancel()
            await analyzer.cancelAndFinishNow()
            input.captureSession.stopRunning()
            throw error
        }
    }

    @concurrent private nonisolated func waitForEndOfAnswer(_ detector: SpeechDetector, pause: Duration) async {
        let hearing = Hearing()
        let start = ContinuousClock.now
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                do {
                    for try await result in detector.results { hearing.update(speech: result.speechDetected) }
                } catch {}
            }
            group.addTask {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(250))
                    if hearing.isDone(since: start, pause: pause) { return }
                }
            }
            await group.next()
            group.cancelAll()
        }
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
