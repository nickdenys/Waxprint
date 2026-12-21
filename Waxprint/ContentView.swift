import AVFoundation
import SwiftUI

extension EnvironmentValues {
    /// "Next record": back to Start with the fields cleared.
    @Entry var startOver: () -> Void = {}
    /// Back to Start to change the search, in this mode.
    @Entry var editSearch: (SearchMode) -> Void = { _ in }
}

/// The ways to begin without scanning, one at a time behind a switch.
enum SearchMode: String, CaseIterable, Identifiable {
    case barcode = "Barcode"
    case catalogNumber = "Catalog no."
    case album = "Artist & title"

    var id: Self { self }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var path: [Route] = []
    @State private var mode: SearchMode = .catalogNumber
    @State private var scanning = false
    @State private var cameraDenied = false
    @State private var scanProblem: String?
    @State private var typedBarcode = ""
    @State private var catalogNumber = ""
    @State private var artist = ""
    @State private var title = ""
    @State private var voice = Voice()
    /// Listening for a spoken catalog number; cancel it to stop.
    @State private var listening: Task<Void, Never>?
    @State private var voiceProblem: String?
    @FocusState private var focus: StartScreen.Field?
    /// "Type the barcode": focus the field once the scanner has closed.
    @State private var focusAfterScanner = false

    var body: some View {
        NavigationStack(path: $path) {
            StartScreen(
                hasToken: model.discogs != nil, cameraDenied: cameraDenied,
                scanSupported: BarcodeScannerView.isSupported, problem: scanProblem ?? voiceProblem,
                mode: $mode, barcode: $typedBarcode, catalogNumber: $catalogNumber, artist: $artist, title: $title,
                listening: listening != nil, focus: $focus,
                onScan: { Task { await startScanning() } },
                onOpenSettings: { openURL(URL(string: UIApplication.openSettingsURLString)!) },
                onMic: {
                    if let listening { listening.cancel() } else { listening = Task { await listenForCatalogNumber() } }
                },
                onSearch: search
            )
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .album(let artist, let title): AlbumListView(artist: artist, title: title)
                case .narrow(let results, let title, let cover):
                    NarrowingView(results: results, album: title.map { ($0, cover) })
                case .settings: SettingsView()
                default: CandidateListView(route: route)
                }
            }
            .fullScreenCover(isPresented: $scanning, onDismiss: {
                if focusAfterScanner { focus = .barcode; focusAfterScanner = false }
            }) {
                ScannerScreen { barcode in
                    scanning = false
                    // Edit search then has the scanned digits to correct.
                    typedBarcode = barcode.filter(\.isNumber)
                    path.append(.barcode(typedBarcode))
                } onFailure: {
                    scanning = false
                    scanProblem = "The camera stopped working. Try again, or type the barcode."
                } onType: {
                    scanning = false
                    mode = .barcode
                    focusAfterScanner = true
                }
            }
            // Leaving the screen, for a search, Settings, or the scanner, stops listening.
            .onDisappear { listening?.cancel() }
            .onChange(of: scanning) { if scanning { listening?.cancel() } }
            // Only the catalog number field has a mic to stop listening with.
            .onChange(of: mode) {
                listening?.cancel()
                voiceProblem = nil
            }
            .task {
                await model.loadUsernameIfNeeded()
                await model.loadCollectionIfNeeded()
            }
        }
        .environment(\.startOver) {
            path = []
            scanProblem = nil
            voiceProblem = nil
            typedBarcode = ""
            catalogNumber = ""
            artist = ""
            title = ""
        }
        .environment(\.editSearch) { newMode in
            path = []
            mode = newMode
        }
    }

    /// Asks for camera access the first time; explains instead of showing a
    /// black scanner when access was denied.
    private func startScanning() async {
        if await AVCaptureDevice.requestAccess(for: .video) {
            scanProblem = nil
            cameraDenied = false
            scanning = true
        } else {
            cameraDenied = true
        }
    }

    private func search() {
        guard model.discogs != nil else { return }
        switch mode {
        case .barcode:
            let barcode = typedBarcode.filter(\.isNumber)
            if !barcode.isEmpty { path.append(.barcode(barcode)) }
        case .catalogNumber:
            let number = catalogNumber.trimmingCharacters(in: .whitespaces)
            if !number.isEmpty { path.append(.catalogNumber(number)) }
        case .album:
            let artist = artist.trimmingCharacters(in: .whitespaces), title = title.trimmingCharacters(in: .whitespaces)
            if !artist.isEmpty, !title.isEmpty { path.append(.album(artist: artist, title: title)) }
        }
    }

    /// Fills the field with what Nick reads out, such as "P M C one two three
    /// oh" → "PMC 1230", so he can check it before searching.
    private func listenForCatalogNumber() async {
        // Lets other apps' audio return to full volume.
        defer { voice.finish(); listening = nil }
        do {
            voiceProblem = nil
            // The field fills in as Nick talks.
            let said = try await voice.listen(source: "Start: catalog number", vocabulary: [], pause: .seconds(2)) { } onWords: { words in
                if !Task.isCancelled, !words.isEmpty { catalogNumber = SpokenAnswer.catalogNumber(words) }
            }
            guard !said.isEmpty else {
                voiceProblem = "Didn\u{2019}t hear a catalog number. Try again, or type it."
                return
            }
            catalogNumber = SpokenAnswer.catalogNumber(said)
            voiceProblem = nil
        } catch {
            guard !Task.isCancelled else { return }
            voiceProblem = (error as? VoiceError)?.localizedDescription ?? "Couldn\u{2019}t listen right now. Type the catalog number."
        }
    }
}


/// Start: the record-shaped Scan button, and a glass panel to search by
/// barcode, catalog number, or artist and title. Stateless.
struct StartScreen: View {
    enum Field: Hashable { case barcode, catalogNumber, artist, title }

    let hasToken: Bool
    let cameraDenied: Bool
    let scanSupported: Bool
    var problem: String?
    @Binding var mode: SearchMode
    @Binding var barcode: String
    @Binding var catalogNumber: String
    @Binding var artist: String
    @Binding var title: String
    var listening = false
    var focus: FocusState<Field?>.Binding
    var onScan: () -> Void = {}
    var onOpenSettings: () -> Void = {}
    var onMic: () -> Void = {}
    var onSearch: () -> Void = {}

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("Waxprint").font(.titleLarge).foregroundStyle(.textPrimary).accessibilityAddTraits(.isHeader)
                    Text("Find the exact pressing of a record.").font(.body).foregroundStyle(.textSecondary)
                }
                .padding(.horizontal, Space.s5)
                if !hasToken {
                    NavigationLink(value: Route.settings) {
                        HStack(spacing: 14) {
                            Image(systemName: "key.fill").font(.title2).foregroundStyle(.accentText)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Add your Discogs token").font(.headline).foregroundStyle(.textPrimary)
                                Text("Waxprint needs it to search Discogs.").font(.footnote).foregroundStyle(.textPrimary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.textSecondary)
                        }
                        .padding(.horizontal, Space.s4)
                        .padding(.vertical, 13)
                        .background(Color.accentSoft, in: .rect(cornerRadius: Radius.lg, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, Space.s4)
                    .padding(.top, Space.s5)
                }
                record.frame(maxWidth: .infinity).padding(.top, hasToken ? 64 : Space.s6)
                if let problem {
                    Text(problem).font(.footnote).foregroundStyle(.error)
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                        .padding(.horizontal, Space.s5).padding(.top, Space.s3)
                }
                // Too tall to pin at accessibility sizes: it scrolls instead.
                if typeSize.isAccessibilitySize { panel.padding(.top, Space.s6) }
            }
            .padding(.top, Space.s3)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.bgBase)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !typeSize.isAccessibilitySize { panel }
        }
        .overlay { if listening { EdgeGlow(state: .listening) } }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: Route.settings) { Label("Settings", systemImage: "gearshape") }
                    .tint(.textPrimary)
            }
        }
        .navigationTitle("")
    }

    // MARK: Record

    private var scanTitle: String {
        if cameraDenied { return "Camera access is off" }
        return "Scan barcode"
    }

    private var scanSub: String {
        if !hasToken { return "Add your token first" }
        if !scanSupported { return "This iPhone can\u{2019}t scan barcodes. Type it below." }
        return "Point it at the back of the sleeve"
    }

    private var record: some View {
        VStack(spacing: 2) {
            let halo = hasToken && !cameraDenied && scanSupported
            Button(action: onScan) {
                ZStack {
                    if halo { Halo() }
                    GrooveDisc(diameter: hasToken ? Size.recordButton : 200, symbol: cameraDenied ? "video.slash" : "barcode.viewfinder", labelScale: 0.36)
                }
                // Without the halo the record takes only its own room, so the
                // token banner doesn't push the title under the panel.
                .frame(width: 300, height: halo ? 300 : (hasToken ? Size.recordButton : 200) + Space.s4)
                .opacity(!hasToken ? 0.4 : cameraDenied ? 0.55 : 1)
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .disabled(!hasToken || !scanSupported)
            .accessibilityLabel(cameraDenied ? "Scan barcode. Camera access is off." : "Scan barcode")
            .accessibilityHint(scanSub)

            Text(scanTitle).font(.title2.weight(.semibold))
                .foregroundStyle(cameraDenied ? Color.warning : .textPrimary)
                .accessibilityHidden(true)
            if cameraDenied {
                Button("Open Settings to allow it", action: onOpenSettings)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.accentText)
                    .frame(minHeight: Size.tapMin)
            } else {
                Text(scanSub).font(.subheadline).foregroundStyle(.textSecondary).accessibilityHidden(true)
            }
        }
    }

    // MARK: Panel

    private var canSearch: Bool {
        guard hasToken else { return false }
        switch mode {
        case .barcode: return !barcode.filter(\.isNumber).isEmpty
        case .catalogNumber: return !catalogNumber.trimmingCharacters(in: .whitespaces).isEmpty
        case .album: return !artist.trimmingCharacters(in: .whitespaces).isEmpty && !title.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private var panel: some View {
        VStack(spacing: Space.s3) {
            Capsule().fill(Color.lineStrong).opacity(0.6).frame(width: 36, height: 5).accessibilityHidden(true)
            ModeSwitch(mode: $mode)
            switch mode {
            case .barcode:
                FieldBox(highlighted: focus.wrappedValue == .barcode) {
                    TextField("Barcode digits", text: $barcode)
                        .font(.code).keyboardType(.numberPad)
                        .focused(focus, equals: .barcode)
                        .accessibilityLabel("Barcode")
                }
            case .catalogNumber:
                FieldBox(highlighted: listening || focus.wrappedValue == .catalogNumber) {
                    TextField("As on the spine or label", text: $catalogNumber)
                        .font(catalogNumber.isEmpty ? .body : .codeLarge)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .submitLabel(.search).onSubmit(onSearch)
                        .focused(focus, equals: .catalogNumber)
                        .accessibilityLabel("Catalog number")
                    MicButton(listening: listening, label: "Say the catalog number", stopLabel: true, action: onMic)
                }
            case .album:
                FieldBox(highlighted: focus.wrappedValue == .artist) {
                    TextField("Artist", text: $artist).autocorrectionDisabled()
                        .submitLabel(.next).onSubmit { focus.wrappedValue = .title }
                        .focused(focus, equals: .artist)
                }
                FieldBox(highlighted: focus.wrappedValue == .title) {
                    TextField("Title", text: $title).autocorrectionDisabled()
                        .submitLabel(.search).onSubmit(onSearch)
                        .focused(focus, equals: .title)
                }
            }
            Button(mode == .album ? "Find album" : "Search", systemImage: "magnifyingglass", action: onSearch)
                .buttonStyle(.cta)
                .disabled(!canSearch)
        }
        .foregroundStyle(.textPrimary)
        .padding(.horizontal, Space.s4)
        .padding(.top, 10)
        .padding(.bottom, Space.s5)
        .glassEffect(.regular, in: .rect(cornerRadius: 36, style: .continuous))
        .padding(.horizontal, Space.s2)
        .animation(.easeInOut(duration: 0.2), value: mode)
    }
}

/// Barcode / Catalog no. / Artist & title.
struct ModeSwitch: View {
    @Binding var mode: SearchMode
    @Namespace private var selection
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // One above the other at accessibility sizes, so no name truncates.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
        layout {
            ForEach(SearchMode.allCases) { item in
                Button { mode = item } label: {
                    Text(item.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(mode == item ? Color.textPrimary : .textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background {
                            if mode == item {
                                Capsule().fill(Color.bgRaised).floatShadow().matchedGeometryEffect(id: "selected", in: selection)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(mode == item ? [.isSelected] : [])
            }
        }
        .padding(3)
        .background(Color.textPrimary.opacity(0.08), in: .rect(cornerRadius: typeSize.isAccessibilitySize ? Radius.xl : 999, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Search by")
    }
}

/// Two accent rings that grow and fade around the Scan record.
private struct Halo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<2) { i in
                    let phase = reduceMotion ? 0.4 + 0.3 * Double(i) : ((t + Double(i) * 1.3) / 2.6).truncatingRemainder(dividingBy: 1)
                    Circle().strokeBorder(Color.accent, lineWidth: 2)
                        .frame(width: Size.recordButton, height: Size.recordButton)
                        .scaleEffect(1 + 0.32 * phase)
                        .opacity(0.55 * (1 - phase))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
