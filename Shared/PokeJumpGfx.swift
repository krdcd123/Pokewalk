import Foundation
import CoreGraphics
import ImageIO

/// Pokémon Jump's graphics, built from the pokeemerald decompilation the way the GBA draws them (tiles + tilemaps +
/// palettes, downloaded the first time and cached — nothing from the game ships with the app):
/// the sky/sand scenery, the two Venusaur (3 poses), the vine in its 10 positions, the bonus banners and the star.
@MainActor
final class PokeJumpGfx {
    static let shared = PokeJumpGfx()

    private(set) var scenery: CGImage?
    private(set) var venusaur: [CGImage] = []        // by pose: neutral, down, up
    private(set) var vine: [CGImage] = []            // by vine state 0…9 (full-screen overlays)
    private(set) var bonus: [(CGImage, CGRect)] = [] // NICE, GOOD, GREAT, EXCELLENT (+ where on screen)
    private(set) var stars: [CGImage] = []
    var ready: Bool { scenery != nil && venusaur.count == 3 && vine.count == 10 }

    private let dir = "graphics/pokemon_jump/"
    typealias Pal = [(UInt8, UInt8, UInt8)]

    func load() async -> Bool {
        if ready { return true }
        guard let bgP = await png("bg.png"), let bgM = await file(dir + "bg.bin"),
              let veP = await png("venusaur.png"), let veM = await file(dir + "venusaur.bin"),
              let boP = await png("bonuses.png"), let boM = await file(dir + "bonuses.bin"),
              let v1 = await png("vine1.png"), let v2 = await png("vine2.png"),
              let v3 = await png("vine3.png"), let v4 = await png("vine4.png"),
              let st = await png("star.png"),
              let pal2 = await palette(dir + "pal2.pal") else { return false }

        // Scenery: 32×20 tiles, its own palette, colour 0 drawn (it's the backdrop)
        var c = Canvas(w: 240, h: 160)
        c.map(bgP, [UInt8](bgM), cols: 32, rows: 20, from: 0, opaque0: true)
        scenery = c.image()

        // Venusaur: a 32×64-tile map holding three 160-px-tall poses
        venusaur = (0..<3).compactMap { pose in
            var v = Canvas(w: 240, h: 160)
            v.map(veP, [UInt8](veM), cols: 32, rows: 20, from: pose * 20, opaque0: false)
            return v.image()
        }

        // Vine: 4 sprites a side (mirrored on the right); upswing uses the darker palette (behind the Pokémon)
        let parts: [(IndexedPNG, Int, Int)] = [(v1, 16, 32), (v2, 32, 32), (v3, 32, 16), (v4, 32, 16)]
        let ys = [[96, 96, 96, 114, 120, 120, 120, 114, 96, 96], [70, 80, 96, 114, 120, 128, 120, 114, 96, 80],
                  [50, 72, 96, 114, 128, 136, 128, 114, 96, 72], [42, 72, 96, 114, 128, 136, 128, 114, 96, 72]]
        let xs = [16, 40, 72, 104, 136, 168, 200, 224]
        var dark = v1.palette ?? []
        for i in 1...3 where i < pal2.count && i < dark.count { dark[i] = pal2[i] }
        vine = (0..<10).compactMap { state in
            let f = state <= 5 ? state : 10 - state
            let pal = state <= 5 ? (v1.palette ?? []) : dark
            var v = Canvas(w: 240, h: 160)
            for i in 0..<4 {
                let (p, w, h) = parts[i]
                v.sprite(p, frame: f, w: w, h: h, pal: pal, cx: xs[i], cy: ys[i][f], flip: false)
                v.sprite(p, frame: f, w: w, h: h, pal: pal, cx: xs[7 - i], cy: ys[i][f], flip: true)
            }
            return v.image()
        }

        // Bonus banners: a 64×64-tile map in four 32×32 blocks (NICE, GREAT / GOOD, EXCELLENT)
        let blocks = [0, 2, 1, 3]
        bonus = blocks.compactMap { b in
            var v = Canvas(w: 256, h: 256)
            v.map(boP, [UInt8](boM), cols: 32, rows: 32, from: 0, opaque0: false, entryOffset: b * 1024)
            guard let img = v.image(), let box = v.box() else { return nil }
            return img.cropping(to: box).map { ($0, CGRect(x: box.minX, y: box.minY + 40, width: box.width, height: box.height)) }
        }

        // Star: 4 frames of 16×16
        stars = (0..<4).compactMap { f in
            var v = Canvas(w: 16, h: 16)
            v.sprite(st, frame: f, w: 16, h: 16, pal: st.palette ?? [], cx: 8, cy: 8, flip: false)
            return v.image()
        }
        return ready
    }

    private func png(_ name: String) async -> IndexedPNG? {
        guard let d = await file(dir + name) else { return nil }
        return IndexedPNG(d)
    }

    /// A pokeemerald file, downloaded once and cached (on the iPhone and the watch alike).
    private func file(_ path: String) async -> Data? {
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("sprite-cache/pret", isDirectory: true)
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let local = cache.appendingPathComponent(path.replacingOccurrences(of: "/", with: "_"))
        if let d = try? Data(contentsOf: local) { return d }
        guard let url = URL(string: "https://raw.githubusercontent.com/pret/pokeemerald/master/" + path),
              let (d, resp) = try? await URLSession.shared.mirroredData(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200, !d.isEmpty else { return nil }
        try? d.write(to: local, options: .atomic)
        return d
    }

    private func palette(_ path: String) async -> Pal? {
        guard let d = await file(path), let text = String(data: d, encoding: .utf8) else { return nil }
        let rows = text.split(whereSeparator: \.isNewline).dropFirst(3).compactMap { line -> (UInt8, UInt8, UInt8)? in
            let n = line.split(separator: " ").compactMap { UInt8($0.trimmingCharacters(in: .whitespaces)) }
            return n.count >= 3 ? (n[0], n[1], n[2]) : nil
        }
        return rows.count >= 16 ? rows : nil
    }

    /// Gen 3 (Emerald) front sprite for a jumper, and how far its feet are from the bottom of the 64×64 box.
    func monSprite(_ id: Int, shiny: Bool) async -> (CGImage, Int)? {
        let path = "https://raw.githubusercontent.com/PokeAPI/sprites/master/sprites/pokemon/versions/generation-iii/emerald/\(shiny ? "shiny/" : "")\(id).png"
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("sprite-cache/pret/emerald_\(id)\(shiny ? "_s" : "").png")
        try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = try? Data(contentsOf: cache)
        if data == nil, let url = URL(string: path), let (d, r) = try? await URLSession.shared.mirroredData(from: url),
           (r as? HTTPURLResponse)?.statusCode == 200 {
            data = d
            try? d.write(to: cache, options: .atomic)
        }
        guard let d = data,
              let src = CGImageSourceCreateWithData(d as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        // empty rows at the bottom
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        var empty = 0
        rows: for y in stride(from: h - 1, through: 0, by: -1) {
            for x in 0..<w where px[(y * w + x) * 4 + 3] > 0 { break rows }
            empty += 1
        }
        return (img, empty * 64 / max(1, h))
    }

    // MARK: Drawing tiles like the GBA

    struct Canvas {
        let w: Int, h: Int
        var px: [UInt8]
        init(w: Int, h: Int) { self.w = w; self.h = h; px = [UInt8](repeating: 0, count: w * h * 4) }

        mutating func put(_ x: Int, _ y: Int, _ c: (UInt8, UInt8, UInt8)) {
            guard x >= 0, y >= 0, x < w, y < h else { return }
            let i = (y * w + x) * 4
            px[i] = c.0; px[i + 1] = c.1; px[i + 2] = c.2; px[i + 3] = 255
        }

        /// 8×8 tile `t` of a sheet (tiles in reading order), drawn at (x, y).
        mutating func tile(_ png: IndexedPNG, _ t: Int, x: Int, y: Int, pal: Pal, hflip: Bool, vflip: Bool, opaque0: Bool) {
            let perRow = png.w / 8
            guard perRow > 0, t < perRow * (png.h / 8) else { return }
            let ox = (t % perRow) * 8, oy = (t / perRow) * 8
            for yy in 0..<8 {
                for xx in 0..<8 {
                    let sx = ox + (hflip ? 7 - xx : xx), sy = oy + (vflip ? 7 - yy : yy)
                    let ix = Int(png.indices[sy * png.w + sx])
                    if ix == 0 && !opaque0 { continue }
                    if ix < pal.count { put(x + xx, y + yy, pal[ix]) }
                }
            }
        }

        /// A 32-wide tilemap, starting at map row `from`.
        mutating func map(_ png: IndexedPNG, _ m: [UInt8], cols: Int, rows: Int, from: Int, opaque0: Bool, entryOffset: Int = 0) {
            let pal = png.palette ?? []
            for r in 0..<rows {
                for col in 0..<cols {
                    let i = entryOffset + (from + r) * 32 + col
                    guard i * 2 + 1 < m.count else { continue }
                    let e = Int(m[i * 2]) | Int(m[i * 2 + 1]) << 8
                    tile(png, e & 0x3FF, x: col * 8, y: r * 8, pal: pal, hflip: e & 0x400 != 0, vflip: e & 0x800 != 0, opaque0: opaque0)
                }
            }
        }

        /// A sprite frame (tiles stored one after another, as the GBA's 1D sprite layout), centred on (cx, cy).
        mutating func sprite(_ png: IndexedPNG, frame: Int, w fw: Int, h fh: Int, pal: Pal, cx: Int, cy: Int, flip: Bool) {
            let tw = fw / 8, th = fh / 8
            for k in 0..<(tw * th) {
                let tx = k % tw, ty = k / tw
                let x = cx - fw / 2 + (flip ? (tw - 1 - tx) : tx) * 8, y = cy - fh / 2 + ty * 8
                tile(png, frame * tw * th + k, x: x, y: y, pal: pal, hflip: flip, vflip: false, opaque0: false)
            }
        }

        /// The area with anything drawn in it.
        func box() -> CGRect? {
            var minX = w, minY = h, maxX = -1, maxY = -1
            for y in 0..<h { for x in 0..<w where px[(y * w + x) * 4 + 3] > 0 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            } }
            return maxX < 0 ? nil : CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        }

        func image() -> CGImage? {
            guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
            return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                           space: CGColorSpaceCreateDeviceRGB(),
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }
}
