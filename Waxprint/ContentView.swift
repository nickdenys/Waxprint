import AVFoundation
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [String] = []
    @State private var scanning = false
    @State private var scanProblem: String?
    @State private var typedBarcode = ""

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
            }
            .navigationTitle("Waxprint")
            .toolbar {
                NavigationLink { SettingsView() } label: { Label("Settings", systemImage: "gear") }
            }
            .navigationDestination(for: String.self) { CandidateListView(barcode: $0) }
            .fullScreenCover(isPresented: $scanning) {
                BarcodeScannerView { barcode in
                    scanning = false
                    path.append(digits(barcode))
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
        path.append(barcode)
    }

    private func digits(_ text: String) -> String {
        text.filter(\.isNumber)
    }
}

#Preview {
    ContentView().environment(AppModel())
}
