import SwiftUI

/// The vinyl releases matching a barcode. Tapping one opens it in the Discogs app.
struct CandidateListView: View {
    let barcode: String

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var results: [SearchResult]?
    @State private var error: String?

    var body: some View {
        Group {
            if let error {
                ContentUnavailableView("Search failed", systemImage: "exclamationmark.triangle", description: Text(error))
            } else if let results, results.isEmpty {
                ContentUnavailableView("No vinyl releases", systemImage: "record.circle", description: Text("Discogs has no vinyl release with barcode \(barcode)."))
            } else if let results {
                List {
                    if results.count > 1 {
                        Section {
                            NavigationLink { NarrowingView(results: results) } label: {
                                Label("Narrow down", systemImage: "line.3.horizontal.decrease.circle")
                                    .font(.headline)
                            }
                        }
                    }
                    Section {
                        ForEach(results) { result in
                            Button { openURL(result.discogsURL) } label: { CandidateRow(result: result) }
                                .tint(.primary)
                        }
                    } header: {
                        Text(results.count == 1 ? "1 release matches" : "\(results.count) releases match")
                    }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(barcode)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard results == nil, let discogs = model.discogs else { return }
        do {
            results = try await discogs.releases(barcode: barcode)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct CandidateRow: View {
    let result: SearchResult

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: result.thumbURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "record.circle").foregroundStyle(.secondary)
            }
            .frame(width: 56, height: 56)
            .clipShape(.rect(cornerRadius: 4))

            VStack(alignment: .leading, spacing: 2) {
                Text(result.title).font(.headline).foregroundStyle(.primary).lineLimit(2)
                Text([result.country, result.year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                Text([result.label?.first, result.catno].compactMap { $0 }.joined(separator: " – "))
                if let format = result.format, !format.isEmpty {
                    Text(format.joined(separator: ", ")).lineLimit(2)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }
}
