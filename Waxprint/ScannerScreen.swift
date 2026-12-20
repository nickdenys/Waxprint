import AVFoundation
import SwiftUI

/// The camera with a reticle. Once a barcode reads, it shows "Got it" and
/// the code for a moment, then hands it on.
struct ScannerScreen: View {
    let onScan: (String) -> Void
    let onFailure: () -> Void
    /// "Type the barcode": back to Start with the barcode field focused.
    let onType: () -> Void
    /// Demo and previews: a still state over a drawn sleeve instead of the camera.
    var still: String??

    @Environment(\.dismiss) private var dismiss
    @State private var found: String?
    @State private var torch = false

    var body: some View {
        let found = still ?? found
        ZStack {
            if still == nil {
                BarcodeScannerView { barcode in
                    self.found = barcode
                } onFailure: {
                    onFailure()
                }
                .ignoresSafeArea()
            } else {
                Color(red: 0.36, green: 0.34, blue: 0.31).ignoresSafeArea()
            }
            ScannerOverlay(found: found != nil)
        }
        // "Got it" for a moment, then hand the code on. Cancel or Type the
        // barcode in that moment closes the scanner, which cancels this.
        .task(id: self.found) {
            guard let barcode = self.found else { return }
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            onScan(barcode)
        }
        .overlay(alignment: .top) {
            HStack {
                Button("Cancel") { dismiss() }
                    .font(.headline).foregroundStyle(.white)
                    .padding(.horizontal, Space.s5).frame(minHeight: Size.tapMin)
                    .glassEffect(.regular.interactive(), in: .capsule)
                Spacer()
                Button("Torch", systemImage: torch ? "flashlight.on.fill" : "flashlight.off.fill") { toggleTorch() }
                    .labelStyle(.iconOnly).font(.headline).foregroundStyle(.white)
                    .frame(width: Size.tapMin, height: Size.tapMin)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityValue(torch ? "On" : "Off")
            }
            .padding(.horizontal, Space.s4)
            .buttonStyle(.plain)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: Space.s8) {
                Button(action: onType) {
                    Label("Type the barcode", systemImage: "keyboard")
                        .font(.headline).foregroundStyle(.white)
                        .padding(.horizontal, Space.s5).frame(minHeight: Size.tapMin)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
                HStack(spacing: 14) {
                    if let found {
                        Image(systemName: "checkmark.circle").font(.title).foregroundStyle(.success)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Self.grouped(found)).font(.codeLarge).foregroundStyle(.white)
                                .accessibilityLabel(spelledOut(found))
                            HStack(spacing: Space.s2) {
                                ProgressView().controlSize(.mini).tint(.white)
                                Text("Searching Discogs\u{2026}")
                            }
                            .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                        }
                    } else {
                        Image(systemName: "barcode.viewfinder").font(.title).foregroundStyle(.accentText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Looking for a barcode").font(.headline).foregroundStyle(.white)
                            Text("Hold steady, about a hand away.").font(.subheadline).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .frame(minHeight: Size.dock)
                .glassEffect(.regular, in: .rect(cornerRadius: Radius.xl, style: .continuous))
                .padding(.horizontal, Space.s3)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .environment(\.colorScheme, .dark)
        .onDisappear { if torch { toggleTorch() } }
    }

    /// "5012345678900" → "5 012345 678900".
    static func grouped(_ barcode: String) -> String {
        guard barcode.count == 13 else { return barcode }
        let d = Array(barcode)
        return "\(d[0]) \(String(d[1...6])) \(String(d[7...12]))"
    }

    private func toggleTorch() {
        guard let camera = AVCaptureDevice.default(for: .video), camera.hasTorch, (try? camera.lockForConfiguration()) != nil else { return }
        torch.toggle()
        camera.torchMode = torch ? .on : .off
        camera.unlockForConfiguration()
    }
}

/// Darkens the feed around the reticle; corners turn accent once it reads.
private struct ScannerOverlay: View {
    let found: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let frame = CGRect(x: (proxy.size.width - 310) / 2, y: proxy.size.height * 0.42 - 108, width: 310, height: 216)
            ZStack {
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: proxy.size))
                    path.addRoundedRect(in: frame, cornerSize: CGSize(width: 32, height: 32), style: .continuous)
                }
                .fill(Color(red: 8 / 255, green: 8 / 255, blue: 10 / 255).opacity(0.62), style: FillStyle(eoFill: true))
                Corners().stroke(found ? Color.accent : .white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                if !found {
                    TimelineView(.animation(paused: reduceMotion)) { context in
                        let t = context.date.timeIntervalSinceReferenceDate
                        let y = reduceMotion ? 0 : sin(t / 1.6 * .pi) * 48
                        Capsule().fill(Color.accent).frame(width: frame.width - 48, height: 2)
                            .shadow(color: .accent.opacity(0.7), radius: 7)
                            .position(x: frame.midX, y: frame.midY + y)
                    }
                }
                Text(found ? "Got it" : "Fit the barcode in the frame")
                    .font(.title2.weight(.semibold)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 4, y: 1)
                    .position(x: frame.midX, y: frame.minY - 46)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.2), value: found)
    }
}

/// The reticle's four rounded corners.
private nonisolated struct Corners: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r: CGFloat = 32, arm: CGFloat = 46
        // Top left, top right, bottom right, bottom left.
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + arm))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX + r, y: rect.minY), radius: r)
        path.addLine(to: CGPoint(x: rect.minX + arm, y: rect.minY))
        path.move(to: CGPoint(x: rect.maxX - arm, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY + r), radius: r)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + arm))
        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - arm))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX - r, y: rect.maxY), radius: r)
        path.addLine(to: CGPoint(x: rect.maxX - arm, y: rect.maxY))
        path.move(to: CGPoint(x: rect.minX + arm, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY - r), radius: r)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - arm))
        return path
    }
}
