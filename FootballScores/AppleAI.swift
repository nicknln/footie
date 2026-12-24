import Foundation
import FoundationModels
import Observation

/// Words written by Apple's on-device model. The app works out every fact first, and anything the
/// model writes that doesn't match those facts is thrown away for a plain sentence instead.
@MainActor
@Observable
final class AppleAI {
    struct Text: Equatable {
        let words: String
        /// False when the app wrote the sentence itself.
        let isAI: Bool
    }

    static let shared = AppleAI()
    private(set) var texts: [String: Text] = [:]
    @ObservationIgnored private var working: Set<String> = []
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    /// Writes one text, unless it already exists. Requests run one at a time. A text with a name is
    /// also saved under it, so it's written again only when its key changes, not at every launch.
    func write(_ key: String, _ brief: Brief, savedAs name: String? = nil) async {
        guard texts[key] == nil else { return }
        let savedKey = name.map { "written-\($0)" }
        if let savedKey, let saved = defaults.dictionary(forKey: savedKey), saved["key"] as? String == key,
           saved["facts"] as? String == brief.facts, let words = saved["words"] as? String {
            texts[key] = Text(words: words, isAI: saved["isAI"] as? Bool ?? false)
            return
        }
        guard working.insert(key).inserted else { return }
        let previous = queue
        let task = Task {
            await previous?.value
            let canUseAI = isAvailable
            let text = await answer(to: brief)
            texts[key] = text
            working.remove(key)
            // Without the AI it costs nothing to write again, and the AI may be there next time.
            if let savedKey, canUseAI {
                defaults.set(["key": key, "facts": brief.facts, "words": text.words, "isAI": text.isAI], forKey: savedKey)
            }
        }
        queue = task
        await task.value
    }

    func answer(to brief: Brief) async -> Text {
        guard isAvailable, !brief.instructions.isEmpty else { return Text(words: brief.plain, isAI: false) }
        for attempt in 0..<2 {
            let session = LanguageModelSession(instructions: brief.instructions)
            let options = attempt == 0 && !brief.isVaried ? GenerationOptions(samplingMode: .greedy) : GenerationOptions(temperature: brief.isVaried ? 0.9 : 0.5)
            guard let reply = try? await session.respond(to: brief.facts, options: options) else { continue }
            let words = reply.content.trimmingCharacters(in: .whitespacesAndNewlines)
                // It sometimes adds a list after its sentences, which the app shows itself.
                .components(separatedBy: "\n")[0].replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
            if brief.problem(in: words) == nil { return Text(words: words, isAI: true) }
        }
        return Text(words: brief.plain, isAI: false)
    }
}

/// What the model is told, and what to say if it gets it wrong.
struct Brief: Sendable {
    let instructions: String
    let facts: String
    let plain: String
    var banned: [String] = []
    /// Names or words that have to be there.
    var required: [String] = []
    /// If set, the only words allowed besides those in the facts.
    var joiningWords: Set<String>?
    /// Whether it has to be sentences, rather than a list.
    var isProse = false
    /// Whether to word it differently each time, for texts that would otherwise all sound the same.
    var isVaried = false
    var maxSentences = 2
    /// Whose goal or card each minute was.
    var owners: [Int: String] = [:]
    var maxLength = 330

    private static let numbers = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10]

    static func numbers(in text: String) -> Set<Int> {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        return Set(words.compactMap { word in
            numbers[String(word)] ?? Int(word.prefix { $0.isNumber })
        })
    }

    /// Why a text can't be used, or nil if it holds up.
    func problem(in text: String) -> String? {
        if text.isEmpty || text.count > maxLength { return "length" }
        let extra = Self.numbers(in: text).subtracting(Self.numbers(in: facts)).subtracting([1])
        if !extra.isEmpty { return "numbers not in the facts: \(extra.sorted())" }
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        if let word = banned.first(where: { words.contains($0) }) { return "banned word \(word)" }
        if let joiningWords {
            func split(_ text: String) -> Set<String> { Set(text.lowercased().split { !$0.isLetter }.map(String.init)) }
            if let word = split(text).subtracting(split(facts)).subtracting(joiningWords).sorted().first { return "added \(word)" }
        }
        if let word = required.first(where: { !text.localizedStandardContains($0) }) { return "left out \(word)" }
        if isProse, text.contains(where: { ":(*".contains($0) }) || !text.hasSuffix(".") { return "not full sentences" }
        if isProse, text.replacingOccurrences(of: "–", with: "-").split(separator: ".").count > maxSentences { return "too many sentences" }
        // Each minute has to follow the name of the player it belongs to.
        for sentence in text.split(separator: ".") {
            for (minute, player) in owners {
                guard let at = ["st", "nd", "rd", "th"].lazy.compactMap({ sentence.range(of: "\(minute)\($0)") }).first,
                      at.lowerBound == sentence.startIndex || !sentence[sentence.index(before: at.lowerBound)].isNumber else { continue }
                let before = sentence[..<at.lowerBound]
                let last = Set(owners.values).compactMap { name in before.range(of: name, options: [.backwards, .diacriticInsensitive]).map { (name, $0.lowerBound) } }.max { $0.1 < $1.1 }
                if last?.0 != player { return "minute \(minute) isn't \(last?.0 ?? "anyone")'s" }
            }
        }
        return nil
    }
}
