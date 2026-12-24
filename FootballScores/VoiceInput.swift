import AppKit
import AVFoundation
import Observation
import Speech

/// Turns a spoken question into words, using Apple's speech recognition on this Mac. The microphone
/// and the recogniser exist only while listening. Nothing is recorded or sent anywhere.
@MainActor @Observable
final class VoiceInput {
    enum State { case idle, preparing, listening }
    enum Problem: Error { case denied, noMicrophone, unsupported, nothingHeard, failed }

    private(set) var state = State.idle
    private(set) var words = ""
    private(set) var problem: Problem?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var wantsToFinish = false

    var isOn: Bool { state != .idle }

    /// Listens until you stop talking, then passes on what it heard.
    func start(then ask: @escaping (String) -> Void) {
        guard !isOn else { return }
        (state, words, problem, wantsToFinish) = (.preparing, "", nil, false)
        task = Task {
            var heard = "", failure: Problem?
            do { heard = try await listen() } catch { failure = error as? Problem ?? .failed }
            // Cancelling has already tidied up, and something new may have started since.
            guard !Task.isCancelled else { return }
            (state, words, task) = (.idle, "", nil)
            problem = failure ?? (heard.isEmpty ? .nothingHeard : nil)
            if !heard.isEmpty { ask(heard) }
        }
    }

    /// Uses what has been heard so far, without waiting for a pause.
    func finish() { if state == .listening { wantsToFinish = true } else { cancel() } }

    func cancel() {
        task?.cancel()
        (state, words, problem, task) = (.idle, "", nil, nil)
    }

    private func listen() async throws -> String {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Problem.denied }
        try Task.checkCancellation()
        guard SpeechTranscriber.isAvailable, let locale = await Self.locale() else { throw Problem.unsupported }
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        // macOS fetches the language from Apple if this Mac doesn't have it yet.
        try await AssetInventory.assetInstallationRequest(supporting: [transcriber])?.downloadAndInstall()
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw Problem.unsupported }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (sound, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let microphone = Microphone()
        do {
            try await analyzer.start(inputSequence: sound)
            try await microphone.start(format: format, into: input)
            try Task.checkCancellation()
            state = .listening
            let pause = Task {
                await waitForPause()
                await microphone.stop()
                input.finish()
                try? await analyzer.finalizeAndFinishThroughEndOfInput()
            }
            defer { pause.cancel() }
            var settled = ""
            for try await result in transcriber.results {
                try Task.checkCancellation()
                let text = String(result.text.characters)
                if result.isFinal { settled += text }
                words = (result.isFinal ? settled : settled + text).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            try Task.checkCancellation()
            return words
        } catch {
            await microphone.stop()
            input.finish()
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }

    /// Returns once you've stopped talking, said nothing at all, or gone on for too long.
    private func waitForPause() async {
        let clock = ContinuousClock(), start = clock.now
        var last = start, heard = ""
        while !Task.isCancelled, !wantsToFinish, clock.now - start < .seconds(20) {
            if words != heard { (heard, last) = (words, clock.now) }
            if clock.now - last > (heard.isEmpty ? .seconds(7) : .milliseconds(1500)) { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// The region's own English where there is one, so British club names are heard properly.
    private static func locale() async -> Locale? {
        let current = Locale.current
        if let language = current.language.languageCode, let region = current.region,
           let local = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(languageCode: language, languageRegion: region)) { return local }
        return await SpeechTranscriber.supportedLocale(equivalentTo: current)
    }
}

/// The microphone, kept off the main thread because starting it can take a moment.
private actor Microphone {
    private var engine: AVAudioEngine?

    func start(format: AVAudioFormat, into input: AsyncStream<AnalyzerInput>.Continuation) throws {
        let engine = AVAudioEngine(), node = engine.inputNode, source = node.outputFormat(forBus: 0)
        guard source.channelCount > 0, source.sampleRate > 0, let converter = AVAudioConverter(from: source, to: format) else { throw VoiceInput.Problem.noMicrophone }
        node.installTap(onBus: 0, bufferSize: 4096, format: source, block: Self.tap(converter, format, input))
        self.engine = engine
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    /// Runs on the audio thread, so it mustn't belong to an actor.
    private nonisolated static func tap(_ converter: AVAudioConverter, _ format: AVAudioFormat, _ input: AsyncStream<AnalyzerInput>.Continuation) -> AVAudioNodeTapBlock {
        { buffer, _ in
            let frames = AVAudioFrameCount((Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate).rounded(.up)) + 16
            guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
            nonisolated(unsafe) var next: AVAudioPCMBuffer? = buffer
            converter.convert(to: converted, error: nil) { _, status in
                defer { next = nil }
                status.pointee = next == nil ? .noDataNow : .haveData
                return next
            }
            if converted.frameLength > 0 { input.yield(AnalyzerInput(buffer: converted)) }
        }
    }
}

/// Puts right the club names that speech recognition gets wrong.
@MainActor enum SpokenNames {
    /// Real words that are nearly always a club here.
    private static let soundsLike = ["i switch": "Ipswich", "ip switch": "Ipswich", "it switch": "Ipswich", "full ham": "Fulham",
                                     "west brum": "West Brom", "not in forest": "Nottingham Forest", "spur's": "Spurs", "reel madrid": "Real Madrid", "ever ton": "Everton"]

    static func corrected(_ heard: String, teams: [Team]) -> String {
        var text = heard
        for (wrong, right) in soundsLike { text = text.replacingOccurrences(of: "\\b\(wrong)\\b", with: right, options: [.regularExpression, .caseInsensitive]) }
        // "Who leads the table?" isn't about Leeds.
        text = text.replacingOccurrences(of: "(?<!who )\\bleads\\b(?! the| by)", with: "Leeds", options: [.regularExpression, .caseInsensitive])
        var names: Set<String> = []
        for team in teams {
            for name in "\(team.name) \(team.shortName)".split(separator: " ") where name.count > 5 { names.insert(String(name)) }
        }
        let words = text.split(separator: " ").map { corrected(word: String($0), names: names.sorted()) }
        return words.joined(separator: " ")
    }

    private static func corrected(word part: String, names: [String]) -> String {
        let word = part.trimmingCharacters(in: .punctuationCharacters), folded = word.folded
        // Only words that aren't English, so "country" never becomes Coventry.
        guard word.count > 5, !names.contains(where: { $0.folded == folded }), !isEnglish(folded) else { return part }
        var closest: (name: String, distance: Int)?
        for name in names {
            let distance = distance(name.folded, folded)
            if distance < closest?.distance ?? .max { closest = (name, distance) }
        }
        guard let closest, closest.distance <= (word.count > 6 ? 2 : 1) else { return part }
        return part.replacingOccurrences(of: word, with: closest.name)
    }

    private static func isEnglish(_ word: String) -> Bool {
        NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
    }

    /// How many letters differ.
    private static func distance(_ a: String, _ b: String) -> Int {
        let b = Array(b)
        var row = Array(0...b.count)
        for (i, letter) in a.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for j in b.indices {
                let above = row[j + 1], swapped = diagonal + (letter == b[j] ? 0 : 1)
                row[j + 1] = min(above + 1, row[j] + 1, swapped)
                diagonal = above
            }
        }
        return row[b.count]
    }
}

private extension String {
    var folded: String { folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
}
