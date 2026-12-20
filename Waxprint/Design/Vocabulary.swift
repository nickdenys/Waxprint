import SwiftUI

/// Short forms the Groove screens show for Discogs values.
enum Vocabulary {
    /// A Discogs country as a short code ("United Kingdom" → "UK"). Names
    /// that aren't single countries ("Europe", "UK & Europe") keep their name.
    static func countryCode(_ name: String?) -> String? {
        guard let name, !name.isEmpty else { return nil }
        return codes[name] ?? name
    }

    /// Long name for a country answer ("US" → "United States").
    static func countryName(_ value: String) -> String {
        names[value] ?? value
    }

    private static let names: [String: String] = ["US": "United States", "UK": "United Kingdom"]

    private static let codes: [String: String] = [
        "UK": "UK", "US": "US", "USA": "US", "Germany": "DE", "Netherlands": "NL", "France": "FR", "Italy": "IT",
        "Japan": "JP", "Canada": "CA", "Spain": "ES", "Sweden": "SE", "Australia": "AU", "Portugal": "PT",
        "Greece": "GR", "Belgium": "BE", "Brazil": "BR", "Russia": "RU", "Argentina": "AR", "Mexico": "MX",
        "Denmark": "DK", "Norway": "NO", "Finland": "FI", "Austria": "AT", "Switzerland": "CH", "Ireland": "IE",
        "New Zealand": "NZ", "South Africa": "ZA", "Poland": "PL", "Czech Republic": "CZ", "Czechia": "CZ",
        "Hungary": "HU", "Yugoslavia": "YU", "Israel": "IL", "Turkey": "TR", "India": "IN", "South Korea": "KR",
        "Taiwan": "TW", "Hong Kong": "HK", "China": "CN", "Singapore": "SG", "Malaysia": "MY", "Philippines": "PH",
        "Indonesia": "ID", "Thailand": "TH", "Colombia": "CO", "Venezuela": "VE", "Chile": "CL", "Peru": "PE",
        "Uruguay": "UY", "Ecuador": "EC", "Bulgaria": "BG", "Romania": "RO", "Ukraine": "UA", "Lithuania": "LT",
        "Latvia": "LV", "Estonia": "EE", "Iceland": "IS", "Luxembourg": "LU", "Croatia": "HR", "Serbia": "RS",
        "Slovenia": "SI", "Slovakia": "SK", "German Democratic Republic (GDR)": "DD", "USSR": "SU", "Egypt": "EG",
        "Nigeria": "NG", "Kenya": "KE", "Jamaica": "JM", "Lebanon": "LB", "Iran": "IR", "Pakistan": "PK",
    ]

    /// A vinyl colour word as a swatch colour, or nil for anything else.
    static func swatch(_ text: String) -> Color? {
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        let palette: [(String, Color)] = [
            ("black", Color(red: 0.043, green: 0.039, blue: 0.051)), ("red", Color(red: 0.639, green: 0.09, blue: 0.173)),
            ("clear", Color.textPrimary.opacity(0.16)), ("transparent", Color.textPrimary.opacity(0.16)),
            ("white", Color(red: 0.93, green: 0.92, blue: 0.9)), ("blue", Color(red: 0.16, green: 0.33, blue: 0.7)),
            ("green", Color(red: 0.13, green: 0.5, blue: 0.3)), ("yellow", Color(red: 0.93, green: 0.78, blue: 0.2)),
            ("orange", Color(red: 0.93, green: 0.48, blue: 0.13)), ("purple", Color(red: 0.42, green: 0.2, blue: 0.6)),
            ("violet", Color(red: 0.42, green: 0.2, blue: 0.6)), ("pink", Color(red: 0.93, green: 0.5, blue: 0.66)),
            ("gold", Color(red: 0.8, green: 0.65, blue: 0.3)), ("silver", Color(red: 0.7, green: 0.7, blue: 0.72)),
            ("grey", Color(red: 0.45, green: 0.45, blue: 0.47)), ("gray", Color(red: 0.45, green: 0.45, blue: 0.47)),
            ("brown", Color(red: 0.42, green: 0.27, blue: 0.16)),
        ]
        return palette.first { words.contains($0.0) }?.1
    }

    /// The format badge on an album cover: "LP", "2×LP", "12″", "TAPE", "CD".
    static func formatBadge(_ formats: [String]?) -> String? {
        let formats = formats ?? []
        // When Discogs lists both, the size is the more specific badge.
        if formats.contains("12\"") { return "12\u{2033}" }
        if formats.contains("LP") { return "LP" }
        if formats.contains("10\"") { return "10\u{2033}" }
        if formats.contains("7\"") { return "7\u{2033}" }
        if formats.contains("Cassette") { return "TAPE" }
        if formats.contains("CD") { return "CD" }
        return formats.first?.uppercased()
    }

    /// "Artist - Title" split into its parts.
    static func artistAndTitle(_ discogsTitle: String) -> (artist: String?, title: String) {
        let parts = discogsTitle.components(separatedBy: " - ")
        guard parts.count >= 2 else { return (nil, discogsTitle) }
        return (parts[0].replacing(#/\s\(\d+\)$/#, with: ""), parts.dropFirst().joined(separator: " - "))
    }

    /// "third", for "That's your third copy."
    static func ordinal(_ n: Int) -> String {
        let words = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"]
        if n >= 1, n <= words.count { return words[n - 1] }
        return n.formatted(.number) + "th"
    }
}

/// A vinyl colour answer as a small record in that colour.
struct VinylSwatch: View {
    let color: Color

    var body: some View {
        ZStack {
            Circle().fill(color)
            GrooveRings(from: 0.4, to: 0.95).stroke(Color.white.opacity(0.28), lineWidth: 1)
            Circle().fill(Color.accent).padding(Size.swatch * 0.33)
            Circle().strokeBorder(Color.textPrimary.opacity(0.16), lineWidth: 1)
        }
        .frame(width: Size.swatch, height: Size.swatch)
        .accessibilityHidden(true)
    }
}
