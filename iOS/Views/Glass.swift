import SwiftUI
import CoreImage.CIFilterBuiltins
import MapKit

// MARK: - Liquid Glass look, used by every screen
// iOS 26+ uses Apple's real Liquid Glass (.glassEffect); older iOS falls back to frosted materials.

/// Deep teal-to-night gradient behind every screen (matches the dark map).
struct AppBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x123C3F), Color(hex: 0x0C1F2B), Color(hex: 0x0A1420)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.teal.opacity(0.35), .clear], center: .topLeading, startRadius: 10, endRadius: 420)
            RadialGradient(colors: [Color(hex: 0x3D5BE0).opacity(0.22), .clear], center: .bottomTrailing, startRadius: 10, endRadius: 460)
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// Full-screen background + dark appearance + hidden list/form backgrounds.
    /// `transparent`: no background of its own, for sheets that float over the blurred map.
    func glassScreen(transparent: Bool = false) -> some View {
        modifier(GlassScreen(transparent: transparent))
    }

    @ViewBuilder fileprivate func glassScreenBody(transparent: Bool) -> some View {
        if transparent {
            self.scrollContentBackground(.hidden)
                .containerBackground(.clear, for: .navigation)   // NavigationStack otherwise paints solid black
                .background(Color.clear)
                .foregroundStyle(.white)
                .toolbarBackground(.hidden, for: .navigationBar)
                .softTopEdge()
        } else {
            self.scrollContentBackground(.hidden)
                .background(AppBackground())
                .foregroundStyle(.white)
                .toolbarBackground(.hidden, for: .navigationBar)
        }
    }

    /// iOS 26 draws a hard-edged band under the title bar when content scrolls; a soft fade blends the
    /// panel's grab-handle area into the screen below it.
    @ViewBuilder fileprivate func softTopEdge() -> some View {
        if #available(iOS 26.0, *) { self.scrollEdgeEffectStyle(.soft, for: .top) } else { self }
    }

    /// Marks content shown in a panel over the blurred map, so every screen pushed inside it stays see-through.
    func overMap() -> some View { environment(\.overMap, true) }

    /// Sheets over the map: see-through, so the blurred map shows behind like the trainer card.
    func blurredMapSheet() -> some View {
        self.presentationBackground { Color.black.opacity(0.3) }
            .presentationCornerRadius(32)
    }

    @ViewBuilder func glassCard(_ radius: CGFloat = 20, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            // The card's glass sits behind the content as its own layer, so buttons inside it aren't part of
            // the card's glass (when they were, the card could swallow their first tap).
            self.background {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.clear)
                    .glassEffect(tint.map { .regular.tint($0.opacity(0.35)) } ?? .regular,
                                 in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                    .allowsHitTesting(false)
            }
        } else {
            self.background((tint ?? .white).opacity(tint == nil ? 0.08 : 0.25), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 1))
        }
    }

    @ViewBuilder func glassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            let base: Glass = tint.map { .regular.tint($0.opacity(0.55)) } ?? .regular
            self.contentShape(Capsule()).glassEffect(interactive ? base.interactive() : base, in: Capsule())
        } else {
            self.background((tint ?? .white).opacity(tint == nil ? 0.1 : 0.45), in: Capsule())
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.16), lineWidth: 1))
        }
    }

    @ViewBuilder func glassCircle(tint: Color? = nil, interactive: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            let base: Glass = tint.map { .regular.tint($0.opacity(0.6)) } ?? .regular
            self.contentShape(Circle()).glassEffect(interactive ? base.interactive() : base, in: Circle())
        } else {
            self.background((tint ?? .white).opacity(tint == nil ? 0.1 : 0.5), in: Circle())
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
        }
    }

    /// Standard list row look inside glass lists/forms.
    func glassRow() -> some View {
        self.listRowBackground(Color.white.opacity(0.07))
    }

    /// Old name kept for call sites: a padded glass card.
    func cardStyle() -> some View {
        self.padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(20)
    }
}

/// Buttons: plain look, plus a quick squish when pressed (the bounce Liquid Glass used to give them, without
/// its habit of eating taps).
struct PressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .brightness(configuration.isPressed ? 0.06 : 0)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressButtonStyle {
    static var press: PressButtonStyle { PressButtonStyle() }
}

/// Prominent glass button (teal tinted), e.g. "OK", "Start walking".
struct GlassButton: View {
    let title: String
    var symbol: String? = nil
    var tint: Color = Theme.teal
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let symbol { Label(title, systemImage: symbol) } else { Text(title) }
            }
            .font(.rounded(17, .black))
            .frame(maxWidth: .infinity).frame(height: 52)
            .foregroundStyle(.white)
            .contentShape(Capsule())
            .glassCapsule(tint: tint, interactive: true)
        }
        .buttonStyle(.plain)
    }
}

/// A Poké Ball outline, used for the main menu button.
struct BallOutline: View {
    var lineWidth: CGFloat = 3

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().stroke(lineWidth: lineWidth)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: s / 2)); p.addLine(to: CGPoint(x: s * 0.36, y: s / 2))
                    p.move(to: CGPoint(x: s * 0.64, y: s / 2)); p.addLine(to: CGPoint(x: s, y: s / 2))
                }
                .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                Circle().stroke(lineWidth: lineWidth).frame(width: s * 0.28, height: s * 0.28)
            }
            .frame(width: s, height: s)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}


private struct OverMapKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var overMap: Bool {
        get { self[OverMapKey.self] }
        set { self[OverMapKey.self] = newValue }
    }
}

private struct GlassScreen: ViewModifier {
    let transparent: Bool
    @Environment(\.overMap) private var overMap
    func body(content: Content) -> some View {
        content.glassScreenBody(transparent: transparent || overMap)
    }
}


/// Your surroundings, zoomed in and blurred — the backdrop for full-screen moments (evolution…).
struct BlurredMapBackdrop: View {
    var body: some View { SnapshotBackdrop(distance: 300, pitch: 50, blur: 26, dark: [0.4, 0.15, 0.5]) }
}

// MARK: - Blurred map pictures
// A live MapKit view with a SwiftUI blur on top is re-blurred every frame (the map never stops drawing),
// which made every menu and popup over it lag. These are still pictures instead: a MapKit snapshot of the
// same view, blurred once with Core Image and kept.

@MainActor
final class MapSnapshots {
    static let shared = MapSnapshots()
    private var cache: [String: UIImage] = [:]
    private var order: [String] = []
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    struct Shot: Hashable {
        var lat: Double, lon: Double, distance: Double, pitch: Double, heading: Double
        var realistic: Bool, blur: Double, width: Double, height: Double, dark: Bool
        /// Close-enough shots share a picture (≈20 m, 10°, 10% zoom).
        var key: String {
            String(format: "%.4f,%.4f,%.0f,%.0f,%.0f,%d,%.0f,%.0f,%.0f,%d", lat, lon, log(max(distance, 1)) * 10,
                   pitch, (heading / 10).rounded(), realistic ? 1 : 0, blur, width, height, dark ? 1 : 0)
        }
    }

    func cached(_ shot: Shot) -> UIImage? { cache[shot.key] }

    func image(_ shot: Shot) async -> UIImage? {
        let k = shot.key
        if let hit = cache[k] { return hit }
        if let t = inFlight[k] { return await t.value }
        let t = Task<UIImage?, Never> { @MainActor in
            let o = MKMapSnapshotter.Options()
            o.camera = MKMapCamera(lookingAtCenter: CLLocationCoordinate2D(latitude: shot.lat, longitude: shot.lon),
                                   fromDistance: shot.distance, pitch: shot.pitch, heading: shot.heading)
            o.size = CGSize(width: shot.width, height: shot.height)
            o.scale = 1                                   // it's going to be blurred anyway
            let cfg = MKStandardMapConfiguration(elevationStyle: shot.realistic ? .realistic : .flat)
            cfg.pointOfInterestFilter = .excludingAll
            o.preferredConfiguration = cfg
            o.traitCollection = UITraitCollection(userInterfaceStyle: shot.dark ? .dark : .light)
            guard let snap = try? await MKMapSnapshotter(options: o).start() else { return nil }
            let radius = shot.blur
            let raw = snap.image
            return await Task.detached(priority: .userInitiated) { MapSnapshots.blur(raw, radius: radius) }.value ?? raw
        }
        inFlight[k] = t
        let img = await t.value
        inFlight[k] = nil
        if let img {
            cache[k] = img
            order.append(k)
            if order.count > 12 { cache[order.removeFirst()] = nil }
        }
        return img
    }

    nonisolated static func blur(_ img: UIImage, radius: Double) -> UIImage? {
        guard radius > 0, let ci = CIImage(image: img) else { return img }
        let f = CIFilter.gaussianBlur()
        f.inputImage = ci.clampedToExtent()
        f.radius = Float(radius)
        guard let out = f.outputImage, let cg = CIContext().createCGImage(out, from: ci.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// A blurred still of the map around you (or `fallback`), darkened top and bottom.
struct SnapshotBackdrop: View {
    var fallback: CLLocationCoordinate2D? = nil
    var distance: Double = 320
    var pitch: Double = 60
    var heading: Double? = nil
    var realistic = true
    var blur: Double = 10
    var dark: [Double] = [0.35, 0.05, 0.45]
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?

    private func shot(_ size: CGSize) -> MapSnapshots.Shot? {
        let here = LocationTracker.shared.currentLocation()
        guard let c = here?.coordinate ?? fallback, size.width > 0 else { return nil }
        let h = heading ?? ((here?.course ?? -1) >= 0 ? here!.course : 0)
        return .init(lat: c.latitude, lon: c.longitude, distance: distance, pitch: pitch, heading: h, realistic: realistic,
                     blur: blur, width: min(size.width, 500), height: min(size.height, 1000), dark: scheme == .dark)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                AppBackground()
                if let image {
                    Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }
                        .clipped()
                        .transition(.opacity)
                }
                LinearGradient(colors: [.black.opacity(dark[0]), .black.opacity(dark[1]), .black.opacity(dark[2])],
                               startPoint: .top, endPoint: .bottom)
            }
            .task(id: shot(geo.size)?.key) {
                guard let s = shot(geo.size) else { return }
                if let hit = MapSnapshots.shared.cached(s) { image = hit; return }
                let img = await MapSnapshots.shared.image(s)
                withAnimation(.easeInOut(duration: 0.3)) { image = img }
            }
        }
        .allowsHitTesting(false)
    }
}
