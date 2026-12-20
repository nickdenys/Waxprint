import SwiftUI

/// Where Nick starts from: a barcode, a catalog number, artist and title, or
/// an album (Discogs master) picked from the artist-and-title search; then
/// narrowing down a list of releases.
enum Route: Hashable {
    case barcode(String)
    case catalogNumber(String)
    case album(artist: String, title: String)
    case master(MasterResult)
    case narrow(results: [SearchResult], title: String?, cover: URL?)
    case settings
}

/// The vinyl releases matching a barcode, a catalog number, or one album.
/// Tapping one opens it in the Discogs app.
struct CandidateListView: View {
    let route: Route

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.editSearch) private var editSearch
    @State private var results: [SearchResult]?
    @State private var error: String?

    var body: some View {
        ReleasesScreen(
            heading: heading, cover: cover, results: results, error: error, emptyMessage: emptyMessage,
            emptyAction: isAlbum ? "Pick another album" : "Edit search",
            narrow: results.map { .narrow(results: $0, title: heading.title, cover: cover) },
            onRetry: { Task { await load() } },
            onEmpty: { if isAlbum { dismiss() } else { editSearch(route.mode) } }
        )
        .task { await load() }
    }

    private var isAlbum: Bool { if case .master = route { true } else { false } }

    /// "Night Ferry · Sable Hours": the album and artist, from the master or the first result.
    private var heading: (title: String, artist: String?) {
        switch route {
        case .master(let master):
            let parts = Vocabulary.artistAndTitle(master.title)
            return (parts.title, parts.artist)
        case .barcode(let code), .catalogNumber(let code):
            guard let first = results?.first else { return (code, nil) }
            let parts = Vocabulary.artistAndTitle(first.title)
            return (parts.title, parts.artist)
        case .album(let artist, let title): return (title, artist)
        case .narrow(_, let title, _): return (title ?? "", nil)
        case .settings: return ("", nil)
        }
    }

    private var cover: URL? {
        if case .master(let master) = route, let url = master.coverURL { return url }
        return results?.first?.coverURL
    }

    private var emptyMessage: String {
        switch route {
        case .barcode(let barcode): "Discogs has no vinyl release with barcode \(barcode)."
        case .catalogNumber(let number): "Discogs has no vinyl release with catalog number \(number). Check it, or search by artist and title."
        case .album, .master, .narrow, .settings: "Discogs lists no vinyl versions of this album. Another album in the search may be the one."
        }
    }

    private func load() async {
        guard results == nil, let discogs = model.discogs else { return }
        error = nil
        do {
            switch route {
            case .barcode(let barcode): results = try await discogs.releases(barcode: barcode)
            case .catalogNumber(let number): results = try await discogs.releases(catalogNumber: number)
            case .master(let master): results = try await discogs.vinylVersions(masterID: master.id)
            case .album, .narrow, .settings: return
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private extension Route {
    var mode: SearchMode {
        switch self {
        case .barcode: .barcode
        case .album, .master: .album
        default: .catalogNumber
        }
    }
}

/// The count of matching releases over the blurred cover, the list, and
/// Narrow down in the dock. Stateless; nil results means loading.
struct ReleasesScreen: View {
    let heading: (title: String, artist: String?)
    let cover: URL?
    let results: [SearchResult]?
    var error: String?
    var emptyMessage = ""
    var emptyAction = "Edit search"
    var narrow: Route?
    var onRetry: () -> Void = {}
    var onEmpty: () -> Void = {}

    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .largeTitle) private var errorIcon: CGFloat = 44

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let error {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: error.localizedCaseInsensitiveContains("offline") ? "wifi.slash" : "exclamationmark.triangle")
                            .font(.system(size: errorIcon, weight: .medium)).foregroundStyle(.error)
                        Text("Search failed").displayFont(.questionDisplay).foregroundStyle(.textPrimary).padding(.top, 12)
                        Text(error).font(.questionHint).foregroundStyle(.textSecondary).frame(maxWidth: 300, alignment: .leading)
                    }
                    .padding(.top, Space.s5)
                    .accessibilityElement(children: .combine)
                } else {
                    header
                    if let results, results.isEmpty {
                        Text(emptyMessage).font(.questionHint).foregroundStyle(.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, Space.s10)
                    } else {
                        rows.padding(.top, Space.s8)
                    }
                }
            }
            .padding(.horizontal, Space.s5)
            .padding(.bottom, Space.s4)
        }
        .background { CoverBackdrop(url: error == nil ? cover : nil) }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .dock {
            GlassDock {
                if error != nil {
                    Button("Try again", systemImage: "arrow.clockwise", action: onRetry).buttonStyle(.cta)
                } else if let results, results.isEmpty {
                    Button(emptyAction, action: onEmpty).buttonStyle(.ctaQuiet)
                } else if let narrow {
                    NavigationLink(value: narrow) {
                        Label(results?.count == 1 ? "Show the match" : "Narrow down", systemImage: "line.3.horizontal.decrease")
                    }
                    .buttonStyle(.cta)
                } else {
                    Button("Narrow down", systemImage: "line.3.horizontal.decrease") {}.buttonStyle(.cta).disabled(true)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                if let results {
                    HeroNumber(count: results.count)
                        .foregroundStyle(results.isEmpty ? Color.textTertiary : .textPrimary)
                        .padding(.top, Space.s5)
                    Text(results.isEmpty ? "vinyl releases" : results.count == 1 ? "vinyl release matches" : "vinyl releases match")
                        .font(.title3.weight(.semibold)).foregroundStyle(.textPrimary).padding(.top, 6)
                } else {
                    Shimmer().frame(width: 150, height: 96).padding(.top, Space.s5)
                    Text("Finding releases\u{2026}").font(.title3.weight(.semibold)).foregroundStyle(.textPrimary).padding(.top, 14)
                }
                Text([heading.title, heading.artist].compactMap { $0 }.joined(separator: " \u{00B7} "))
                    .font(.subheadline).foregroundStyle(.textSecondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Space.s3)
            if let cover {
                ZStack {
                    GrooveDisc(diameter: 120).offset(x: -36, y: 4)
                    CoverArt(url: cover, size: 128, crop: true)
                        .shadow(color: .black.opacity(0.45), radius: 20, y: 18)
                        .rotationEffect(.degrees(5))
                }
                .frame(width: 128, height: 128)
                .padding(.trailing, 6)
                .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private var rows: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            if let results {
                Text("Tap one to open it on Discogs").kicker().foregroundStyle(.textSecondary).padding(.bottom, 2)
                LazyVStack(spacing: Space.s2) {
                    ForEach(results) { result in
                        Button { openURL(result.discogsURL) } label: { ReleaseRow(result: result) }
                            .buttonStyle(.plain)
                    }
                }
            } else {
                ForEach(0..<6, id: \.self) { i in
                    HStack(spacing: 14) {
                        RoundedRectangle(cornerRadius: 14).fill(Color.bgInset).frame(width: 52, height: 52)
                        VStack(alignment: .leading, spacing: 10) {
                            Capsule().fill(Color.bgRaised).frame(width: [180, 150, 170, 135, 185, 160][i], height: 14)
                            Capsule().fill(Color.bgRaised).frame(width: 120, height: 10)
                        }
                        Spacer()
                    }
                    .padding(10).frame(minHeight: 72).surface()
                }
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, -Space.s1)
    }
}

/// A release in the list: country code, label and catalog number, year and format.
struct ReleaseRow: View {
    let result: SearchResult

    @ScaledMetric(relativeTo: .headline) private var codeBox: CGFloat = 52

    var body: some View {
        let code = Vocabulary.countryCode(result.country) ?? "\u{2014}"
        let catno = result.catno.flatMap { $0.isEmpty || $0.lowercased() == "none" ? nil : $0 }
        HStack(spacing: 14) {
            Text(code)
                .font(code.count <= 3 ? .headline.monospaced().bold() : .caption2.monospaced().bold())
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                .foregroundStyle(.textPrimary)
                .frame(width: codeBox, height: codeBox)
                .background(Color.bgInset, in: .rect(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                (Text(result.label?.first?.replacing(#/\s\(\d+\)$/#, with: "") ?? "Unknown label")
                    + Text(catno.map { " \u{00B7} \($0)" } ?? "").font(.body.monospaced().weight(.semibold)))
                    // Two lines, so a long label never cuts off the catalog number.
                    .font(.headline).foregroundStyle(.textPrimary).lineLimit(2)
                Text(([result.year].compactMap { $0 } + [(result.format ?? []).filter { $0 != "Vinyl" }.joined(separator: ", ")]).filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                    .font(.footnote).foregroundStyle(.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.forward").font(.subheadline.weight(.semibold)).foregroundStyle(.textSecondary)
        }
        .padding(.leading, 10).padding(.trailing, 14).padding(.vertical, 10)
        .frame(minHeight: 72)
        .surface()
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens Discogs")
    }
}

private struct Shimmer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let x = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [.bgRaised, .bgSurface, .bgRaised], startPoint: UnitPoint(x: x * 2 - 1, y: 0), endPoint: UnitPoint(x: x * 2, y: 0)))
        }
        .accessibilityHidden(true)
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
        AlbumsScreen(artist: artist, title: title, albums: albums, error: error)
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

/// "Which album?": a grid of covers, LPs first. Stateless.
struct AlbumsScreen: View {
    let artist: String
    let title: String
    let albums: [MasterResult]?
    var error: String?

    @Environment(\.editSearch) private var editSearch
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            if error != nil || albums?.isEmpty == true {
                empty
            } else if let albums {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Which album?").font(.titleLarge).foregroundStyle(.textPrimary).accessibilityAddTraits(.isHeader)
                    Text("\(albums.count) on Discogs for \u{201C}\(artist), \(title)\u{201D}").font(.subheadline).foregroundStyle(.textSecondary)
                        .padding(.top, 2)
                    let lps = albums.filter(\.isLP), others = albums.filter { !$0.isLP }
                    if !lps.isEmpty { section(lps.count == albums.count ? "LPs" : "LPs first", lps) }
                    if !others.isEmpty { section("Other formats", others) }
                }
                .padding(.horizontal, Space.s5)
                .padding(.bottom, Space.s8)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 200)
            }
        }
        .background(Color.bgBase)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if albums?.isEmpty == false {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editSearch(.album) } label: {
                        HStack(spacing: Space.s2) { Image(systemName: "magnifyingglass"); Text("Edit search") }
                            .font(.headline).foregroundStyle(.textPrimary).padding(.horizontal, Space.s2)
                    }
                }
            }
        }
        .dock {
            if albums?.isEmpty == true || error != nil {
                GlassDock {
                    Button("Edit search") { editSearch(.album) }.buttonStyle(.ctaQuiet).frame(maxWidth: 140)
                    Button("Catalog number") { editSearch(.catalogNumber) }.buttonStyle(.cta)
                }
            }
        }
    }

    private func section(_ name: String, _ albums: [MasterResult]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name).kicker().foregroundStyle(.textSecondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s4, alignment: .top), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 22) {
                ForEach(albums) { album in
                    NavigationLink(value: Route.master(album)) { AlbumCard(album: album) }
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, Space.s8)
    }

    private var empty: some View {
        VStack(spacing: Space.s2) {
            ZStack {
                ForEach([96.0, 78, 60], id: \.self) { r in
                    Circle().stroke(Color.lineStrong, style: StrokeStyle(lineWidth: 1.5, dash: [r > 90 ? 4 : r > 70 ? 3 : 2, r > 90 ? 7 : 8]))
                        .frame(width: r * 2, height: r * 2).opacity(r > 90 ? 1 : r > 70 ? 0.8 : 0.6)
                }
                Circle().stroke(Color.accentText, lineWidth: 2).frame(width: 60, height: 60)
                Circle().fill(Color.accentText).frame(width: 8, height: 8)
            }
            .frame(width: 200, height: 200)
            .accessibilityHidden(true)
            Text(error == nil ? "No albums found" : "Search failed").font(.titleScreen).foregroundStyle(.textPrimary).padding(.top, 20)
            Text(error ?? "Nothing on Discogs matches \u{201C}\(artist), \(title)\u{201D}. Check the spelling, or search by catalog number.")
                .font(.body).foregroundStyle(.textSecondary).multilineTextAlignment(.center)
        }
        .padding(.horizontal, Space.s6)
        .padding(.top, 60)
        .frame(maxWidth: .infinity)
    }
}

private struct AlbumCard: View {
    let album: MasterResult

    var body: some View {
        let parts = Vocabulary.artistAndTitle(album.title)
        VStack(alignment: .leading, spacing: 2) {
            GeometryReader { proxy in
                CoverArt(url: album.coverURL, size: proxy.size.width, crop: true, title: parts.title,
                         titleTop: Vocabulary.formatBadge(album.format) == nil ? 0 : 32)
                    .overlay(alignment: .topLeading) {
                        if let badge = Vocabulary.formatBadge(album.format) {
                            Text(badge).font(.caption.monospaced().bold()).tracking(0.7)
                                .foregroundStyle(.textPrimary)
                                .padding(.horizontal, Space.s2).frame(height: 24)
                                .glassEffect(.regular, in: .capsule)
                                .padding(Space.s2)
                        }
                    }
            }
            .aspectRatio(1, contentMode: .fit)
            Text(parts.title).font(.headline).foregroundStyle(.textPrimary).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            Text([album.year, album.coverURL == nil ? "no cover" : nil].compactMap { $0 }.joined(separator: " \u{00B7} "))
                .font(.footnote).foregroundStyle(.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}
