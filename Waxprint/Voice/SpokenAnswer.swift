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
