#if DEBUG
import SwiftUI

/// Renders one Groove board with fixture data, for comparing simulator
/// screenshots with the design's renders. Launch with `-demo GQuestion-listening`;
/// a `-light` suffix picks the light appearance. Debug builds only.
struct DemoRoot: View {
    let board: String

    var body: some View {
        let name = board.replacingOccurrences(of: "-light", with: "")
        Group {
            switch name {
            case "GStart", "GStart-no-token", "GStart-camera-denied", "GStart-listening": DemoStart(state: name)
            case "GScanner": ScannerScreen(onScan: { _ in }, onFailure: {}, onType: {}, still: .some("5012345678900"))
            case "GScanner-aiming": ScannerScreen(onScan: { _ in }, onFailure: {}, onType: {}, still: .some(nil))
            case "GAlbums": pushed { AlbumsScreen(artist: "Sable Hours", title: "Night Ferry", albums: Demo.albums) }
            case "GAlbums-empty": pushed { AlbumsScreen(artist: "Sable Hours", title: "Night Feri", albums: []) }
            case "GAlbums-error": pushed { AlbumsScreen(artist: "Sable Hours", title: "Night Ferry", albums: nil, error: "The Internet connection appears to be offline.") }
            case "GReleases": pushed { ReleasesScreen(heading: ("Night Ferry", "Sable Hours"), cover: Demo.ferry, results: Demo.results, narrow: .barcode("x")) }
            case "GReleases-loading": pushed { ReleasesScreen(heading: ("Night Ferry", "Sable Hours"), cover: Demo.ferry, results: nil) }
            case "GReleases-empty": pushed { ReleasesScreen(heading: ("Night Ferry", "Sable Hours"), cover: Demo.ferry, results: [], emptyMessage: "Discogs lists no vinyl versions of this album. Another album in the search may be the one.", emptyAction: "Pick another album") }
            case "GReleases-error": pushed { ReleasesScreen(heading: ("Night Ferry", "Sable Hours"), cover: Demo.ferry, results: nil, error: "The Internet connection appears to be offline.") }
            case "GLoading": pushed { LoadingScreen(done: 16, total: 42, album: ("Night Ferry", Demo.ferry)) }
            case "GLoading-notes": pushed { LoadingScreen(done: 0, total: 2, album: ("Night Ferry", Demo.ferry), comparingNotes: true) }
            case let q where q.hasPrefix("GQuestion"): pushed {
                DemoQuestion(board: q)
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Stop and go to Start", systemImage: "xmark") {} } }
            }
            case "GMatch": pushed { MatchScreen(candidate: Demo.match, steps: Demo.steps, start: 42) }
            case "GCantTell": pushed { CantTellScreen(candidates: Demo.tied, steps: []) }
                .navigationBarBackButtonHidden().toolbar { ToolbarItem(placement: .topBarLeading) { Button("Back", systemImage: "chevron.backward") {} } }
            case "GCantTell3": pushed { CantTellScreen(candidates: Demo.tied + [Demo.third], steps: Demo.steps) }
            case "GAdd", "GAdd-saving", "GAdd-failed", "GAdd-added": DemoAdd(state: name)
            case "GSettings", "GSettings-error", "GSettings-voicelog": pushed { DemoSettings(error: name.hasSuffix("error"), voiceLog: name.hasSuffix("voicelog")) }
            default: Text("No board \(board)")
            }
        }
        .tint(.accentText)
        .preferredColorScheme(board.hasSuffix("-light") ? .light : .dark)
    }

    /// A screen pushed onto a stack, so it has the system's glass back button.
    private func pushed<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        NavigationStack(path: .constant([1])) {
            Color.bgBase.navigationDestination(for: Int.self) { _ in content() }
        }
    }
}

private struct DemoStart: View {
    let state: String
    @State private var mode = SearchMode.catalogNumber
    @State private var text = ""
    @FocusState private var focus: StartScreen.Field?

    var body: some View {
        NavigationStack {
            StartScreen(
                hasToken: state != "GStart-no-token", cameraDenied: state == "GStart-camera-denied", scanSupported: true,
                mode: $mode, barcode: .constant(""), catalogNumber: $text, artist: .constant(""), title: .constant(""),
                listening: state == "GStart-listening", focus: $focus
            )
        }
        .onAppear { if state == "GStart-listening" { text = "NGR 10" } }
    }
}

private struct DemoQuestion: View {
    let board: String
    @State private var runout = RunoutEntry()

    var body: some View {
        let kind = board.contains("countries") ? "countries" : board.contains("runout-yesno") ? "runout-yesno" : board.contains("runout") ? "runout" : "answers"
        let question: NarrowingEngine.Question = switch kind {
        case "countries": .init(detail: Detail(kind: .country), options: Demo.countries.map(\.0))
        case "runout": .init(detail: Detail(kind: .runoutReading, side: "A"), options: [])
        case "runout-yesno": .init(detail: Detail(kind: .runout, value: "MPO", side: "A"), options: [Detail.yes, Detail.no])
        default: .init(detail: Detail(kind: .country), options: ["Netherlands", "UK", "US"])
        }
        let keeps = kind == "runout-yesno" ? [Detail.yes: 8, Detail.no: 34] : kind == "countries" ? Dictionary(uniqueKeysWithValues: Demo.countries) : ["Netherlands": 12, "UK": 18, "US": 12]
        let phase: VoicePhase = switch board {
        case _ where board.contains("listening") || board.contains("runout-error"): .listening
        case _ where board.contains("heard"): .heard("the Netherlands")
        case "GQuestion-runout": .heard("PB 41447 A2 UTOPIA MS")
        case _ where board.contains("missed"): .missed("kind of over there, maybe")
        case _ where board.contains("voice-off"): .off
        case _ where board.contains("no-mic"): .unavailable(nil)
        default: .speaking
        }
        let landed = board.contains("heard")
        QuestionScreen(
            question: question, left: kind == "runout" ? 3 : 42, start: 42, keeps: keeps, phase: phase,
            liveWords: board.contains("words") ? "I think it says made in the Nether" : "",
            spokenUpTo: phase == .speaking ? (kind == "countries" ? 10 : 15) : nil,
            landed: landed ? .some("Netherlands") : nil, heldLeft: landed ? 12 : nil, delta: landed ? 30 : nil,
            runout: $runout
        )
        .onAppear {
            if board == "GQuestion-runout" { runout.text = "PB 41447 A2 UTOPIA MS" }
            if board.contains("yesno-typed") { runout.text = "PB 41447 A2" }
            if board.contains("runout-error") { runout = RunoutEntry(text: "PB 41447 B2 UTOPIA", failed: true, unmatched: ["B2"]) }
        }
    }
}

private struct DemoAdd: View {
    let state: String
    @State private var folder = 2
    @State private var values: [Int: String] = [1: "Very Good Plus (VG+)", 2: "Very Good (VG)"]

    var body: some View {
        NavigationStack {
            MatchScreen(candidate: Demo.match, steps: Demo.steps, start: 42)
                .sheet(isPresented: .constant(true)) {
                    AddSheet(candidate: Demo.match, folders: Demo.folders, folderID: $folder, fields: Demo.fields, values: $values, progress: progress)
                        .presentationDragIndicator(.visible)
                        .presentationCornerRadius(Radius.xl)
                        .presentationBackground(Color.bgBase)
                }
        }
    }

    private var progress: AddProgress {
        let existing = [CollectionInstance(id: 1, folderID: 2), CollectionInstance(id: 2, folderID: 1)]
        switch state {
        case "GAdd-saving": return AddProgress(existing: existing, checked: true, saving: true)
        case "GAdd-failed": return AddProgress(existing: existing, checked: true, addedFolderID: 2, savedFields: [1], failedFields: [2: "The request timed out."])
        case "GAdd-added": return AddProgress(existing: existing, checked: true, addedFolderID: 2, savedFields: [1, 2], isDone: true)
        default: return AddProgress(existing: existing, checked: true)
        }
    }
}

private struct DemoSettings: View {
    let error: Bool
    var voiceLog = false
    @State private var token = "abcdefghijklmnopqrstuvwx"
    @State private var key = "abcdefghijklmnopqrstuvwx"

    var body: some View {
        SettingsScreen(discogsToken: $token, anthropicKey: $key, username: "sable_collector", keySaved: true,
                       error: error ? "Couldn\u{2019}t save to the Keychain. Try again." : nil,
                       voiceLog: voiceLog ? Demo.voiceLog : "")
    }
}

/// Fictional data shaped like the design's: "Night Ferry" by Sable Hours.
enum Demo {
    static let voiceLog = """
    Start: catalog number, 21 Dec 2026 at 14:02:11
      0.01 s  Microphone access granted: iPhone Microphone
      0.04 s  Dictation locale en_US; installed: en_US
      0.09 s  Speech model ready
      0.41 s  Audio session: AVAudioSessionCategoryPlayAndRecord, AVAudioSessionModeDefault, input iPhone Microphone, input available true
      0.52 s  Microphone open, listening
      0.55 s  First audio
      1.37 s  Speech detected
      1.56 s  Microphone level -24 dB
      3.10 s  Transcriber error: SFSpeechError(code: 2)
      3.10 s  Audio: 31 buffers, 2.6 s
      3.10 s  Failed: Speech recognition failed: The operation couldn\u{2019}t be completed.

    Question: country, 21 Dec 2026 at 13:58:40
      0.01 s  Microphone access granted: iPhone Microphone
      8.20 s  Done: heard no words
    """
    static let ferry = URL(string: "demo://ferry")
    static let remaster = URL(string: "demo://remaster")
    static let live = URL(string: "demo://live")
    static let tape = URL(string: "demo://tape")

    static func result(_ id: Int, _ country: String, _ label: String, _ catno: String, _ year: String, _ format: [String], cover: URL? = ferry) -> SearchResult {
        SearchResult(id: id, title: "Sable Hours - Night Ferry", country: country, year: year, label: [label], catno: catno,
                     format: ["Vinyl"] + format, thumb: cover?.absoluteString, coverImage: cover?.absoluteString)
    }

    static let results = [
        result(1, "UK", "Northgate", "NGR 1041", "1979", ["LP", "Album", "Stereo"]),
        result(2, "Netherlands", "Northgate", "6399 112", "1979", ["LP", "Album"]),
        result(3, "Germany", "Northgate", "0060.218", "1979", ["LP", "Album", "Club Edition"]),
        result(4, "US", "Harbor", "HR-4417", "1980", ["LP", "Album", "Pitman Pressing"]),
        result(5, "UK", "Northgate", "NGR 1041", "1984", ["LP", "Album", "Reissue"]),
        result(6, "Europe", "Northgate", "NGR 1041-R", "2016", ["LP", "Album", "Reissue", "180g"]),
    ]

    static let albums: [MasterResult] = [
        MasterResult(id: 1, title: "Sable Hours - Night Ferry", year: "1979", format: ["Vinyl", "LP", "Album"], country: "UK", thumb: ferry?.absoluteString, coverImage: ferry?.absoluteString),
        MasterResult(id: 2, title: "Sable Hours - Night Ferry (2019 Remaster)", year: "2019", format: ["Vinyl", "LP", "Album"], country: "Europe", thumb: remaster?.absoluteString, coverImage: remaster?.absoluteString),
        MasterResult(id: 3, title: "Sable Hours - Live at the Paradiso", year: "1981", format: ["Vinyl", "LP", "Album"], country: "Netherlands", thumb: live?.absoluteString, coverImage: live?.absoluteString),
        MasterResult(id: 4, title: "Sable Hours - Night Ferry Dub", year: "1980", format: ["Vinyl", "12\"", "LP"], country: "UK", thumb: nil),
        MasterResult(id: 5, title: "Sable Hours - Night Ferry", year: "1979", format: ["Cassette", "Album"], country: "UK", thumb: tape?.absoluteString, coverImage: tape?.absoluteString),
        MasterResult(id: 6, title: "Sable Hours - Night Ferry", year: "1987", format: ["CD", "Album"], country: "UK", thumb: ferry?.absoluteString, coverImage: ferry?.absoluteString),
    ]

    static func release(_ id: Int, plant: String, runoutB: String) -> Release {
        Release(
            id: id, title: "Night Ferry", country: "UK", year: 1979,
            labels: [.init(name: "Northgate", catno: "NGR 1041")],
            formats: [.init(name: "Vinyl", descriptions: ["LP", "Album", "Stereo"], text: nil)],
            identifiers: [
                .init(type: "Matrix / Runout", value: "PB 41447 A2 UTOPIA MS", description: "Side A"),
                .init(type: "Matrix / Runout", value: runoutB, description: "Side B"),
            ],
            companies: [.init(name: plant, role: "Pressed By")]
        )
    }

    static let match = Candidate(summary: results[0], release: release(1, plant: "Delta Pressing, Haarlem", runoutB: "PB 41447 B2"))
    static let tied = [
        match,
        Candidate(summary: result(7, "UK", "Northgate", "NGR 1041", "1979", ["LP", "Album", "Stereo"], cover: nil), release: release(7, plant: "Orbit Plating, Hayes", runoutB: "PB 41447 B3")),
    ]
    static let third = Candidate(summary: result(8, "UK", "Northgate", "NGR 1041", "1979", ["LP", "Album", "Stereo"]), release: release(8, plant: "Linden Press, Leeds", runoutB: "PB 41447 B4"))

    static let steps: [NarrowingEngine.Step] = [
        .init(detail: Detail(kind: .feature, value: "Black"), answer: Detail.yes, removed: Array(100..<130)),
        .init(detail: Detail(kind: .country), answer: "UK", removed: Array(200..<209)),
        .init(detail: Detail(kind: .runoutReading, side: "A"), answer: "PB 41447 A2 UTOPIA MS", removed: [301, 302]),
    ]

    static let countries: [(String, Int)] = [
        ("UK", 9), ("US", 7), ("Germany", 5), ("Netherlands", 4), ("France", 3), ("Italy", 2), ("Japan", 2), ("Canada", 2),
        ("Spain", 1), ("Sweden", 1), ("Australia", 1), ("Europe", 1), ("Portugal", 1), ("Greece", 1), ("Belgium", 1), ("Brazil", 1),
    ]

    static let folders = [CollectionFolder(id: 0, name: "All", count: 3), CollectionFolder(id: 1, name: "Uncategorized", count: 1), CollectionFolder(id: 2, name: "Jazz", count: 2)]

    static let grades = ["Mint (M)", "Near Mint (NM or M-)", "Very Good Plus (VG+)", "Very Good (VG)", "Good Plus (G+)", "Good (G)", "Fair (F)", "Poor (P)"]
    static let fields = [
        CollectionField(id: 1, name: "Media Condition", type: "dropdown", position: 1, options: grades),
        CollectionField(id: 2, name: "Sleeve Condition", type: "dropdown", position: 2, options: grades + ["Generic", "No Cover", "Not Graded"]),
        CollectionField(id: 3, name: "Notes", type: "textarea", position: 3, options: nil),
    ]

    /// Drawn stand-ins for cover art.
    @MainActor static func image(_ url: URL) -> UIImage? {
        let renderer = ImageRenderer(content: DemoArt(name: url.host() ?? "").frame(width: 600, height: 600))
        renderer.scale = 1
        return renderer.uiImage
    }
}

private struct DemoArt: View {
    let name: String

    var body: some View {
        switch name {
        case "remaster":
            ZStack {
                LinearGradient(colors: [Color(red: 0.94, green: 0.9, blue: 0.85), Color(red: 0.85, green: 0.8, blue: 0.71)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(Color(red: 0.91, green: 0.27, blue: 0.12)).frame(width: 216)
            }
        case "live":
            ZStack {
                LinearGradient(colors: [Color(red: 0.35, green: 0.08, blue: 0.13), Color(red: 0.11, green: 0.04, blue: 0.06)], startPoint: .topLeading, endPoint: .bottom)
                RadialGradient(colors: [Color(red: 1, green: 0.82, blue: 0.67).opacity(0.55), .clear], center: UnitPoint(x: 0.3, y: 0.3), startRadius: 0, endRadius: 270)
            }
        case "tape":
            HStack(spacing: 0) {
                ForEach(0..<9) { i in (i.isMultiple(of: 2) ? Color(red: 0.18, green: 0.35, blue: 0.32) : Color(red: 0.14, green: 0.27, blue: 0.25)) }
            }
        default:
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    Color(red: 0.16, green: 0.27, blue: 0.38).frame(height: 336)
                    Color(red: 0.06, green: 0.11, blue: 0.17)
                }
                VStack(spacing: 6) { ForEach(0..<85) { _ in Color.white.opacity(0.07).frame(height: 1) } }
                Circle().fill(Color(red: 0.95, green: 0.64, blue: 0.36).opacity(0.25)).frame(width: 264).offset(x: 276, y: 108)
                Circle().fill(Color(red: 0.95, green: 0.64, blue: 0.36)).frame(width: 168).offset(x: 324, y: 156)
                Capsule().fill(Color(red: 0.04, green: 0.04, blue: 0.05)).frame(width: 276, height: 42).offset(x: 84, y: 372)
            }
        }
    }
}
#endif
