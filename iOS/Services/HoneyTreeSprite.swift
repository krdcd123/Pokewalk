import UIKit

/// The Gen 4 honey tree (Diamond / Pearl / Platinum): built from the honey tree model's own texture in the
/// pret/pokeplatinum decompilation (downloaded the first time, like the Emerald graphics) — the stump, the
/// brown lower canopy and the golden dome on top, which glows bright gold when there's Honey to collect.
@MainActor
final class Gen4HoneyTree: ObservableObject {
    static let shared = Gen4HoneyTree()
    @Published private(set) var plain: UIImage?
    @Published private(set) var honey: UIImage?
    private var loading = false

    func load() async {
        guard plain == nil, !loading else { return }
        loading = true
        defer { loading = false }
        guard let d = await PretFiles.data("platinum/res/field/props/models/honey_tree.nsbmd"),
              let tex = Self.texture(d) else { return }
        let tree = Self.compose(tex)
        plain = tree
        honey = tree
    }

    func image(honey h: Bool) -> UIImage { (h ? honey : plain) ?? HoneyTreeSprite.image(honey: h) }

    /// The honey tree model is four textured quads: the stump on the ground, then three tilted layers of
    /// foliage stacked up the tree, all facing the camera. Seen from Sinnoh's overhead camera (55° up) each
    /// becomes a rectangle — these are those rectangles (texture rect → where it lands in a 36×49 sprite),
    /// worked out from the model's vertices.
    private static let layers: [(src: CGRect, dst: CGRect)] = [
        (CGRect(x: 34, y: 0, width: 30, height: 28), CGRect(x: 2, y: 24, width: 32, height: 25)),   // stump
        (CGRect(x: 26, y: 28, width: 38, height: 36), CGRect(x: 0, y: 7, width: 36, height: 34)),   // lower canopy
        (CGRect(x: 0, y: 0, width: 34, height: 30), CGRect(x: 2, y: 5, width: 32, height: 30)),     // middle
        (CGRect(x: 0, y: 40, width: 26, height: 24), CGRect(x: 5, y: 0, width: 26, height: 24)),    // golden top
    ]

    private static func compose(_ tex: CGImage) -> UIImage? {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 36, height: 49), format: fmt).image { ctx in
            ctx.cgContext.interpolationQuality = .none
            for l in layers {
                guard let piece = tex.cropping(to: l.src) else { continue }
                UIImage(cgImage: piece).draw(in: l.dst)
            }
        }
    }

    /// The model's first texture (NSBMD TEX0 block, 4bpp with a BGR555 palette, colour 0 see-through).
    private static func texture(_ d: Data) -> CGImage? {
        let b = [UInt8](d)
        func u16(_ o: Int) -> Int { o + 1 < b.count ? Int(b[o]) | Int(b[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        guard b.count > 32, b[0] == 0x42, b[1] == 0x4D, b[2] == 0x44, b[3] == 0x30 else { return nil }   // "BMD0"
        let blocks = u16(14)
        guard let t = (0..<blocks).map({ u32(16 + 4 * $0) }).first(where: { $0 + 4 <= b.count && b[$0] == 0x54 && b[$0 + 1] == 0x45 && b[$0 + 2] == 0x58 })
        else { return nil }
        let texInfo = t + u16(t + 0x0E), texData = t + u32(t + 0x14)
        let palInfo = t + u32(t + 0x34), palData = t + u32(t + 0x38)
        // dictionaries: [u8 dummy, u8 count, u16 size] [u16 8, u16 size, u32, 4×count] [u16 unit, u16 size, entries…]
        func firstEntry(_ dict: Int) -> Int { let count = Int(b[dict + 1]); return dict + 4 + 8 + 4 * count + 4 }
        let param = u32(firstEntry(texInfo))
        let palOff = u16(firstEntry(palInfo)) << 3
        let w = 8 << ((param >> 20) & 7), h = 8 << ((param >> 23) & 7), fmt = (param >> 26) & 7
        guard fmt == 3 else { return nil }
        let base = texData + ((param & 0xFFFF) << 3)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) {
            let byte = base + i / 2
            guard byte < b.count else { break }
            let v = (Int(b[byte]) >> (4 * (i & 1))) & 15
            guard v != 0 else { continue }
            let c = u16(palData + palOff + 2 * v)
            func ch(_ x: Int) -> UInt8 { let q = x & 31; return UInt8(q << 3 | q >> 2) }
            px[i * 4] = ch(c); px[i * 4 + 1] = ch(c >> 5); px[i * 4 + 2] = ch(c >> 10); px[i * 4 + 3] = 255
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

/// Fallback honey tree (drawn here) while the Gen 4 one downloads, or if it can't.
@MainActor
enum HoneyTreeSprite {
    private static let rows: [String] = [
        ".............ommmmmmo.............",
        "............ommmmmmmmo............",
        "........oooommmllllmmmoooo........",
        ".......ommmmmmlhhlllmmmmmmo.......",
        "......ommmmmmlhhhhlllmmmmmmo......",
        ".....ommllllllhhhhlllmmmmmmmo.....",
        "....ommllhhlldlhhllldmmmmmmmmo....",
        "....ommlhhhhldlllllldmmmmmmmmo....",
        "....ommlhhhhlldlllldmmmmmmmmmo....",
        "....ommllhhllllddddmmmmmmmmmmo....",
        "....ommdlllllldlllmmmmmmmmmmmo....",
        "....ommdlllllldllllmdmmmmmmdmo....",
        "...ommmmddllddlllllmdmmmmmmdmmo...",
        "..ommmllllmmmllllllmmdmmmmdmmmmo..",
        ".ommmlhhlllmmdlllldmmmddddmmmmmmo.",
        ".ommmlhhlllmmmdlldmmmmmmmmmmmmmmo.",
        ".ommmllllllmmmmmmmmmmmmddddddmmmo.",
        ".ommmdlllldmmmddddddmmddddddddmmo.",
        ".ommmmdlldddmddddddddmddddddddmmo.",
        ".ommmdddddddddddddddddddddddddmmo.",
        "..ommdddddddddddddddddddddddddmo..",
        "...omdddddddddddddddddddddddddo...",
        "....oddddddddddddddddddddddddo....",
        ".....oddddddddddddddddddddddo.....",
        "......odddddddddddddddddmmmo......",
        ".......ommddBsssssssssddmmo.......",
        "........omddBbbbbbbbbbddmo........",
        ".........oooBTTttttbbBooo.........",
        "............BTTttttbbB............",
        "............BTbttttbbB............",
        "............ByYYYYYYyB............",
        "............yYYwwYYYYy............",
        "............yYwYYYYYYy............",
        "...........yYYYwYYYYYYy...........",
        "...........yYYYYYYYYYYy...........",
        "...........yYYYYYYYYYYy...........",
        "............yYYYYYYYYy............",
        "............byYYYYYYyB............",
        "............BTyYYYYybB............",
        "............BTYtYttYbB............",
        "............BTYtyttYbB............",
        "...........bTTyttttYbbB...........",
        "...........BTTtbtttybbB...........",
        "..........BTTttttttbtbbB..........",
        "..........BTTttttttttbbb..........",
        "........sssssssssssssssssss......."
    ]
    private static let palette: [Character: UInt32] = [
        "o": 0x284830, "d": 0x397B4A, "m": 0x52A55A, "l": 0x7BD583, "h": 0xB4EE9C,
        "B": 0x4A2C14, "b": 0x7A4822, "t": 0xA46A34, "T": 0xC88C4C,
        "Y": 0xF8D040, "y": 0xE09820, "w": 0xFFF4A8, "s": 0x305838,
    ]
    static let width = 34, height = 46

    private static var cache: [Bool: UIImage] = [:]

    /// With or without Honey on the trunk.
    static func image(honey: Bool) -> UIImage {
        if let c = cache[honey] { return c }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let img = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: fmt).image { ctx in
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() {
                    var c = ch
                    if !honey, "Yyw".contains(c) { c = c == "y" ? "b" : "t" }      // bare trunk
                    guard let v = palette[c] else { continue }
                    UIColor(red: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1).setFill()
                    ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        cache[honey] = img
        return img
    }
}
