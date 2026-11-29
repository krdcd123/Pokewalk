import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum Theme {
    static let teal = Color(hex: 0x2BA59F)
    static let tealDark = Color(hex: 0x5FD3C9)   // readable teal on dark glass
    // Text colours for the dark Liquid Glass theme.
    static let ink = Color.white
    static let inkSoft = Color.white.opacity(0.68)
    static let ground = Color(hex: 0x0C1F2B)
    static let orange = Color(hex: 0xF2A33A)
    static let route = Color(hex: 0x2F6FEB)
    static let driveRoute = Color(hex: 0xE5484D)      // driving routes
    static let card = Color.white
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
    init(_ type: PokeType) { self.init(hex: type.hex) }
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// Small party/box icon from the shared App Group (synchronous, so it's safe in widgets).
struct LocalIcon: View {
    let speciesID: Int
    var shiny = false
    /// Bumped once a missing icon has been downloaded, so it shows up.
    @State private var fetched = 0

    var body: some View {
        let _ = fetched
        if let image = Self.image(for: speciesID, shiny: shiny) {
            image.resizable().interpolation(.none).scaledToFit()
        } else {
            Image(systemName: "circle.dashed").resizable().scaledToFit().padding(4).foregroundStyle(.secondary)
                // not downloaded yet (e.g. a species you've only just got): fetch it now, a few tries
                .task(id: "\(speciesID)-\(shiny)") {
                    for attempt in 0..<3 {
                        if await SharedStore.fetchIcon(speciesID) != nil {
                            if shiny { _ = await SharedStore.fetchIcon(speciesID, shiny: true) }
                            fetched += 1
                            return
                        }
                        try? await Task.sleep(for: .seconds(2 * Double(attempt + 1)))
                    }
                }
        }
    }

    /// The icon cropped to the Pokémon itself (box icons have lots of empty space around them).
    static func trimmedImage(for speciesID: Int, shiny: Bool = false) -> Image? {
        #if canImport(UIKit)
        let hasShiny = shiny && FileManager.default.fileExists(atPath: SharedStore.iconFile(speciesID, shiny: true).path)
        let tkey = "\(speciesID)-\(hasShiny)" as NSString
        if let hit = trimmedCache.object(forKey: tkey) { return Image(uiImage: hit) }
        guard let ui = iconUIImage(speciesID, shiny: shiny), let cg = ui.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drew: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drew else { return Image(uiImage: ui) }
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h { for x in 0..<w where px[(y * w + x) * 4 + 3] > 0 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard maxX >= minX, let cropped = cg.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
        else { return Image(uiImage: ui) }
        let out = UIImage(cgImage: cropped)
        trimmedCache.setObject(out, forKey: tkey)
        return Image(uiImage: out)
        #else
        return nil
        #endif
    }

    #if canImport(UIKit)
    /// The shiny icon when there is one, else the regular one.
    static func iconUIImage(_ speciesID: Int, shiny: Bool) -> UIImage? {
        if shiny, let s = cachedImage(SharedStore.iconFile(speciesID, shiny: true).path) { return s }
        return cachedImage(SharedStore.iconFile(speciesID).path)
    }

    /// Icons were read from disk on every redraw; keep the decoded ones in memory (only hits are kept, so an
    /// icon that downloads later still shows up).
    private static let cache: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 300; return c }()
    private static let trimmedCache: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 100; return c }()

    private static func cachedImage(_ path: String) -> UIImage? {
        if let hit = cache.object(forKey: path as NSString) { return hit }
        guard let img = UIImage(contentsOfFile: path) else { return nil }
        cache.setObject(img, forKey: path as NSString)
        return img
    }
    #endif

    static func image(for speciesID: Int, shiny: Bool = false) -> Image? {
        #if canImport(UIKit)
        guard let ui = iconUIImage(speciesID, shiny: shiny) else { return nil }
        return Image(uiImage: ui)
        #else
        return nil
        #endif
    }
}

/// Built-in two-tone ball drawing, used when the player hasn't supplied item sprites.
struct BallGlyph: View {
    var kind: BallKind = .poke

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            let line = max(1.5, s * 0.06)
            ZStack {
                Circle().fill(Color(hex: 0xF4F7F6))
                Circle().trim(from: 0.5, to: 1).fill(Color(hex: kind.topHex))
                if kind == .great {
                    Capsule().fill(Color(hex: 0xE04A3F)).frame(width: s * 0.22, height: s * 0.3).offset(x: -s * 0.24, y: -s * 0.22)
                    Capsule().fill(Color(hex: 0xE04A3F)).frame(width: s * 0.22, height: s * 0.3).offset(x: s * 0.24, y: -s * 0.22)
                }
                if kind == .master {
                    Circle().fill(Color(hex: 0xE05FA0)).frame(width: s * 0.2).offset(x: -s * 0.24, y: -s * 0.22)
                    Circle().fill(Color(hex: 0xE05FA0)).frame(width: s * 0.2).offset(x: s * 0.24, y: -s * 0.22)
                }
                if kind == .ultra {
                    Rectangle().fill(Color(hex: 0xF2C230)).frame(width: s * 0.16, height: s * 0.38).offset(x: -s * 0.2, y: -s * 0.2)
                    Rectangle().fill(Color(hex: 0xF2C230)).frame(width: s * 0.16, height: s * 0.38).offset(x: s * 0.2, y: -s * 0.2)
                }
                Rectangle().fill(Color(hex: 0x1B2226)).frame(height: line)
                Circle().stroke(Color(hex: 0x1B2226), lineWidth: line)
                Circle().fill(.white).frame(width: s * 0.3, height: s * 0.3)
                Circle().stroke(Color(hex: 0x1B2226), lineWidth: line).frame(width: s * 0.3, height: s * 0.3)
            }
            .clipShape(Circle())
            .frame(width: s, height: s)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

struct ExpBar: View {
    let progress: Double
    var tint: Color = Theme.teal
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16))
                Capsule().fill(tint)
                    .frame(width: max(height, geo.size.width * min(max(progress, 0), 1)))
            }
        }
        .frame(height: height)
    }
}

struct TypeChip: View {
    let type: PokeType
    var body: some View {
        Text(type.displayName.uppercased())
            .font(.rounded(11, .heavy))
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(Color(type), in: Capsule())
            .foregroundStyle(.white)
    }
}


/// Distances are shown in miles.
enum Distance {
    static let metersPerMile = 1609.344
    static func miles(_ meters: Double) -> Double { meters / metersPerMile }
    static func text(_ meters: Double, digits: Int = 1) -> String {
        String(format: "%.\(digits)f mi", miles(meters))
    }
}
