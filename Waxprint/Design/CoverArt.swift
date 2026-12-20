import SwiftUI
import UIKit

/// A Discogs cover in a square frame with near-square corners, like a card
/// sleeve. Square images fill it; others fit on a matte (`fit`) or are
/// cropped (`fill`, for rows, where the title carries the identity). Missing,
/// failed or still loading: the placeholder sleeve, cross-faded out.
struct CoverArt: View {
    let url: URL?
    var size: CGFloat
    var height: CGFloat?
    var crop = false
    /// Printed on the placeholder sleeve, such as the album title.
    var title: String?
    /// Room above that title, such as for a format badge.
    var titleTop: CGFloat = 0

    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let frame = CGSize(width: size, height: height ?? size)
        ZStack {
            if let image {
                let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
                // Never more than twice its pixel size on screen.
                let limit = min(frame.width, 2 * pixels.width / displayScale)
                if crop {
                    Image(uiImage: image).resizable().interpolation(.medium).scaledToFill()
                        .frame(width: frame.width, height: frame.height).clipped()
                } else {
                    Color.bgInset
                    Image(uiImage: image).resizable().interpolation(.medium).scaledToFit()
                        .frame(maxWidth: limit, maxHeight: min(frame.height, limit))
                }
            } else {
                CoverPlaceholder(title: title, titleTop: titleTop)
            }
        }
        .frame(width: frame.width, height: frame.height)
        .clipShape(.rect(cornerRadius: Radius.xs))
        .overlay(RoundedRectangle(cornerRadius: Radius.xs).strokeBorder(Color.lineHairline, lineWidth: 1))
        .animation(.easeInOut(duration: 0.2), value: image != nil)
        .task(id: url) { image = await CoverLoader.shared.image(for: url) }
    }
}

/// A `bg-raised` sleeve holding a vinyl disc with groove rings and an
/// accent label. It isn't a spinner.
struct CoverPlaceholder: View {
    var title: String?
    var titleTop: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack(alignment: .topLeading) {
                Color.bgRaised
                if let title, side >= 120 {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.textSecondary)
                        .lineLimit(2).padding(Space.s3).padding(.top, titleTop)
                }
                ZStack {
                    Circle().fill(Color.vinyl)
                    GrooveRings(from: 0.4, to: 0.95).stroke(Color.groove, lineWidth: 1)
                    Circle().fill(Color.accent).frame(width: side * 0.44 * 0.3)
                }
                .frame(width: side * 0.44, height: side * 0.44)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side >= 120 ? .bottomTrailing : .center)
                .padding(side >= 120 ? Space.s3 : 0)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Loads covers once per launch; URLCache keeps them across launches.
final class CoverLoader {
    static let shared = CoverLoader()
    private let cache = NSCache<NSURL, UIImage>()

    func image(for url: URL?) async -> UIImage? {
        guard let url else { return nil }
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        #if DEBUG
        if url.scheme == "demo", let image = Demo.image(url) {
            cache.setObject(image, forKey: url as NSURL)
            return image
        }
        #endif
        var request = URLRequest(url: url)
        request.setValue(DiscogsClient.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request), let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}

/// A cover blurred into the top of the screen, fading into the ground.
struct CoverBackdrop: View {
    let url: URL?
    @State private var image: UIImage?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .top) {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(height: 520).frame(maxWidth: .infinity).clipped()
                    .blur(radius: 46).saturation(1.3)
                    .opacity(scheme == .light ? 0.5 : 0.9)
                    .padding(.horizontal, -60)
            }
            LinearGradient(stops: scheme == .light
                ? [.init(color: Color.bgBase.opacity(0.55), location: 0), .init(color: Color.bgBase.opacity(0.75), location: 0.4), .init(color: .bgBase, location: 0.85)]
                : [.init(color: Color.bgBase.opacity(0.3), location: 0), .init(color: Color.bgBase.opacity(0.55), location: 0.4), .init(color: .bgBase, location: 0.88)],
                startPoint: .top, endPoint: .bottom)
                .frame(height: 560)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.bgBase)
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task(id: url) { image = await CoverLoader.shared.image(for: url) }
    }
}
