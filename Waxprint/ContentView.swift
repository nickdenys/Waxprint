import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [String] = []
    @State private var scanning = false
    @State private var typedBarcode = ""

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                if model.discogs == nil {
                    Section {
                        NavigationLink("Add your Discogs token to start") { SettingsView() }
                    }
                }
                if BarcodeScannerView.isAvailable {
                    Section {
                        Button("Scan barcode", systemImage: "barcode.viewfinder") { scanning = true }
                            .disabled(model.discogs == nil)
                    }
                }
                Section(BarcodeScannerView.isAvailable ? "Or type the barcode" : "Barcode") {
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
                }
                .ignoresSafeArea()
                .overlay(alignment: .topTrailing) {
                    Button("Cancel") { scanning = false }
                        .buttonStyle(.borderedProminent)
                        .padding()
                }
            }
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
