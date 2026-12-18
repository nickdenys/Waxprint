import SwiftUI

/// Where Nick starts from: a barcode, a catalog number, artist and title, or
/// an album (Discogs master) picked from the artist-and-title search.
enum Route: Hashable {
    case barcode(String)
    case catalogNumber(String)
    case album(artist: String, title: String)
    case master(MasterResult)
}

/// The vinyl releases matching a barcode, a catalog number, or one album.
/// Tapping one opens it in the Discogs app.
struct CandidateListView: View {
    let route: Route

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var results: [SearchResult]?
    @State private var error: String?

    var body: some View {
        Group {
            if let error {
                ContentUnavailableView("Search failed", systemImage: "exclamationmark.triangle", description: Text(error))
            } else if let results, results.isEmpty {
                ContentUnavailableView("No vinyl releases", systemImage: "record.circle", description: Text(emptyMessage))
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
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var title: String {
        switch route {
        case .barcode(let code), .catalogNumber(let code): code
        case .album(_, let title): title
        case .master(let master): master.title
        }
    }

    private var emptyMessage: String {
        switch route {
        case .barcode(let barcode): "Discogs has no vinyl release with barcode \(barcode)."
        case .catalogNumber(let number): "Discogs has no vinyl release with catalog number \(number). Check it, or search by artist and title."
        case .album, .master: "Discogs lists no vinyl versions of this album."
        }
    }

    private func load() async {
        guard results == nil, let discogs = model.discogs else { return }
        do {
            switch route {
            case .barcode(let barcode): results = try await discogs.releases(barcode: barcode)
            case .catalogNumber(let number): results = try await discogs.releases(catalogNumber: number)
            case .master(let master): results = try await discogs.vinylVersions(masterID: master.id)
            case .album: return  // AlbumListView shows these.
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Albums matching an artist and title; picking one lists its vinyl versions.
struct AlbumListView: View {
    let artist: String
    let title: String

    @Environment(AppModel.self) private var model
    @State private var albums: [MasterResult]?
    @State private var error: String?

    var body: some View {
        Group {
            if let error {
                ContentUnavailableView("Search failed", systemImage: "exclamationmark.triangle", description: Text(error))
            } else if let albums, albums.isEmpty {
                ContentUnavailableView("No albums found", systemImage: "record.circle", description: Text("Discogs has no vinyl album called \u{201C}\(title)\u{201D} by \(artist). Check the spelling, or try the catalog number."))
            } else if let albums {
                // LPs first: singles and EPs often share the album's name.
                List(albums.filter(\.isLP) + albums.filter { !$0.isLP }) { album in
                    NavigationLink(value: Route.master(album)) {
                        HStack(spacing: 12) {
                            Thumbnail(url: album.thumbURL)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(album.title).font(.headline).lineLimit(2)
                                Text([album.format.map { $0.filter { $0 != "Vinyl" }.joined(separator: ", ") }, album.country, album.year]
                                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard albums == nil, let discogs = model.discogs else { return }
        do {
            albums = try await discogs.masters(artist: artist, title: title)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct Thumbnail: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Image(systemName: "record.circle").foregroundStyle(.secondary)
        }
        .frame(width: 56, height: 56)
        .clipShape(.rect(cornerRadius: 4))
    }
}

private struct CandidateRow: View {
    let result: SearchResult

    var body: some View {
        HStack(spacing: 12) {
            Thumbnail(url: result.thumbURL)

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
