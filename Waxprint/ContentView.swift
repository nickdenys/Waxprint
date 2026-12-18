import AVFoundation
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [Route] = []
    @State private var scanning = false
    @State private var scanProblem: String?
    @State private var typedBarcode = ""
    @State private var catalogNumber = ""
    @State private var artist = ""
    @State private var title = ""
    @State private var voice = Voice()
    /// Listening for a spoken catalog number; cancel it to stop.
    @State private var listening: Task<Void, Never>?
    @State private var voiceProblem: String?

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                if model.discogs == nil {
                    Section {
                        NavigationLink("Add your Discogs token to start") { SettingsView() }
                    }
                }
                if BarcodeScannerView.isSupported {
                    Section {
                        Button("Scan barcode", systemImage: "barcode.viewfinder") {
                            Task { await startScanning() }
                        }
                        .disabled(model.discogs == nil)
                    } footer: {
                        if let scanProblem { Text(scanProblem) }
                    }
                }
                Section(BarcodeScannerView.isSupported ? "Or type the barcode" : "Barcode") {
                    TextField("Barcode digits", text: $typedBarcode)
                        .keyboardType(.numberPad)
                        .onSubmit(searchTyped)
                    Button("Search", action: searchTyped)
                        .disabled(digits(typedBarcode).isEmpty || model.discogs == nil)
                }
                Section {
                    HStack {
                        TextField("As on the spine or label", text: $catalogNumber)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .onSubmit(searchCatalogNumber)
                        Button(listening != nil ? "Stop listening" : "Say it", systemImage: listening != nil ? "mic.fill" : "mic") {
                            if let listening { listening.cancel() } else { listening = Task { await listenForCatalogNumber() } }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                    Button("Search", action: searchCatalogNumber)
                        .disabled(catalogNumber.trimmingCharacters(in: .whitespaces).isEmpty || model.discogs == nil)
                } header: {
                    Text("No barcode? Catalog number")
                } footer: {
                    if let voiceProblem { Text(voiceProblem) }
                }
                Section("Or artist and title") {
                    TextField("Artist", text: $artist)
                        .autocorrectionDisabled()
                    TextField("Title", text: $title)
                        .autocorrectionDisabled()
                        .onSubmit(searchAlbum)
                    Button("Find album", action: searchAlbum)
                        .disabled(trimmed(artist).isEmpty || trimmed(title).isEmpty || model.discogs == nil)
                }
            }
            .navigationTitle("Waxprint")
            .toolbar {
                NavigationLink { SettingsView() } label: { Label("Settings", systemImage: "gear") }
            }
            .navigationDestination(for: Route.self) { route in
                if case .album(let artist, let title) = route {
                    AlbumListView(artist: artist, title: title)
                } else {
                    CandidateListView(route: route)
                }
            }
            .fullScreenCover(isPresented: $scanning) {
                BarcodeScannerView { barcode in
                    scanning = false
                    path.append(.barcode(digits(barcode)))
                } onFailure: {
                    scanning = false
                    scanProblem = "The camera stopped working. Try again, or type the barcode."
                }
                .ignoresSafeArea()
                .overlay(alignment: .topTrailing) {
                    Button("Cancel") { scanning = false }
                        .buttonStyle(.borderedProminent)
                        .padding()
                }
            }
            // Leaving the screen, for a search, Settings, or the scanner, stops listening.
            .onDisappear { listening?.cancel() }
            .onChange(of: scanning) { if scanning { listening?.cancel() } }
            .task {
                await model.loadUsernameIfNeeded()
                await model.loadCollectionIfNeeded()
            }
        }
    }

    /// Asks for camera access the first time; explains instead of showing a
    /// black scanner when access was denied.
    private func startScanning() async {
        if await AVCaptureDevice.requestAccess(for: .video) {
            scanProblem = nil
            scanning = true
        } else {
            scanProblem = "Waxprint can't use the camera. Allow it in Settings → Privacy & Security → Camera, or type the barcode."
        }
    }

    private func searchTyped() {
        let barcode = digits(typedBarcode)
        guard !barcode.isEmpty, model.discogs != nil else { return }
        path.append(.barcode(barcode))
    }

    private func searchCatalogNumber() {
        let number = trimmed(catalogNumber)
        guard !number.isEmpty, model.discogs != nil else { return }
        path.append(.catalogNumber(number))
    }

    private func searchAlbum() {
        guard !trimmed(artist).isEmpty, !trimmed(title).isEmpty, model.discogs != nil else { return }
        path.append(.album(artist: trimmed(artist), title: trimmed(title)))
    }

    /// Fills the field with what Nick reads out, such as "P M C one two three
    /// oh" → "PMC 1230", so he can check it before searching.
    private func listenForCatalogNumber() async {
        // Lets other apps' audio return to full volume.
        defer { voice.finish(); listening = nil }
        do {
            let said = try await voice.listen(vocabulary: [], pause: .seconds(2))
            guard !said.isEmpty else { return }
            catalogNumber = SpokenAnswer.catalogNumber(said)
            voiceProblem = nil
        } catch {
            guard !Task.isCancelled else { return }
            voiceProblem = (error as? VoiceError)?.localizedDescription ?? "Couldn\u{2019}t listen right now. Type the catalog number."
        }
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces)
    }

    private func digits(_ text: String) -> String {
        text.filter(\.isNumber)
    }
}

#Preview {
    ContentView().environment(AppModel())
}
