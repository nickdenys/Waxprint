import Foundation

/// Turns what Nick said into one of a question's answer buttons.
nonisolated enum SpokenAnswer: Equatable {
    case option(String)
    case cantTell

    /// Nil when nothing in the transcript matches an option.
    static func parse(_ transcript: String, options: [String]) -> SpokenAnswer? {
        let said = words(transcript)
        let text = said.joined(separator: " ")
        if ["can't tell", "cannot tell", "can not tell", "don't know", "dont know", "skip", "no idea", "not sure"].contains(where: text.contains) {
            return .cantTell
        }
        if options == [Detail.yes, Detail.no] {
            // Both, as in "yes… no, sorry", is unclear: a wrong answer would
            // remove the right release, so wait for a tap instead.
            let heard = Set(said)
            let yes = !heard.isDisjoint(with: ["yes", "yeah", "yep", "yup"])
            let no = !heard.isDisjoint(with: ["no", "nope", "not", "doesn't", "isn't"])
            return yes == no ? nil : .option(yes ? Detail.yes : Detail.no)
        }
        let named = options.filter { option in
            let target = words(option).joined(separator: " ") + aliases(option)
            return target.split(separator: "|").contains { !$0.isEmpty && " \(text) ".contains(" \($0) ") }
        }
        // An option inside a longer named one doesn't count ("US" within
        // "USA & Europe"). Two different options named is unclear.
        let key = { (option: String) in self.words(option).joined(separator: " ") }
        let distinct = named.filter { option in !named.contains { $0 != option && key($0).contains(key(option)) } }
        return distinct.count == 1 ? .option(distinct[0]) : nil
    }

    /// The condition grade Nick said, such as "very good plus", "V G plus", or
    /// "mint minus" for the Discogs option "Very Good Plus (VG+)" or "Near Mint
    /// (NM or M-)". A name inside a longer one heard at the same place doesn't
    /// count ("mint" in "near mint"). Nil when two different grades are named.
    static func grade(_ transcript: String, options: [String]) -> String? {
        let spoken = transcript
            .replacingOccurrences(of: "+", with: " plus ")
            .replacing(#/([A-Za-z])-(?![A-Za-z])/#) { "\($0.1) minus " }
        let said = words(spoken)
        var matches: [(option: String, start: Int, end: Int)] = []
        for option in options {
            for name in Set(gradeNames(option)) {
                let target = name.split(separator: " ").map(String.init)
                guard !target.isEmpty, target.count <= said.count else { continue }
                for start in 0...(said.count - target.count) where Array(said[start..<start + target.count]) == target {
                    matches.append((option, start, start + target.count))
                }
            }
        }
        let outer = matches.filter { m in
            !matches.contains { o in o.start <= m.start && o.end >= m.end && o.end - o.start > m.end - m.start }
        }
        let named = Set(outer.map(\.option))
        return named.count == 1 ? named.first : nil
    }

    /// "Very Good Plus (VG+)" → "very good plus", "vg plus", "v g plus";
    /// "Near Mint (NM or M-)" also gives "mint minus".
    static func gradeNames(_ option: String) -> [String] {
        let parts = option.split(separator: "(", maxSplits: 1).map(String.init)
        let nameWords = words(parts[0])
        var names = [nameWords.joined(separator: " ")]
        if parts.count == 2 {
            for abbreviation in parts[1].replacingOccurrences(of: ")", with: "").components(separatedBy: " or ") {
                let spoken = words(abbreviation.replacingOccurrences(of: "+", with: " plus").replacingOccurrences(of: "-", with: " minus"))
                let isSign = { (w: String) in w == "plus" || w == "minus" }
                names.append(spoken.joined(separator: " "))
                names.append(spoken.map { isSign($0) ? $0 : $0.map(String.init).joined(separator: " ") }.joined(separator: " "))
                // Each letter spelled out as the option's word: "M-" → "mint minus".
                let full = spoken.flatMap { w in
                    isSign(w) ? [w] : w.map { letter in nameWords.first { $0.first == letter } ?? "" }
                }
                if !full.contains("") { names.append(full.joined(separator: " ")) }
            }
        }
        return names
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "’", with: "'")
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }
            .map(String.init)
            .filter { $0 != "and" }
    }

    /// Other ways to say a country, separated by "|".
    private static func aliases(_ option: String) -> String {
        switch option {
        case "US": "|usa|united states|america|the states"
        case "UK": "|united kingdom|england|britain|great britain"
        default: ""
        }
    }
}
