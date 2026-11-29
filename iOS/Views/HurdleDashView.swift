import SwiftUI

// MARK: - Gen 3 bits: Emerald's font and party icons (downloaded from pret/pokeemerald at runtime)

/// Emerald's normal text font, drawn glyph by glyph like the game does.
@MainActor
final class GBAFont {
    static let shared = GBAFont()
    private var sheet: IndexedPNG?
    private var tinted: [String: CGImage] = [:]
    private var glyphs: [String: CGImage] = [:]

    // gFontNormalLatinGlyphWidths (first 256)
    private static let widths: [Int] = [3, 6, 6, 6, 6, 6, 6, 6, 6, 6, 3, 6, 6, 6, 6, 6, 8, 6, 6, 6, 6, 6, 6, 6, 3, 6, 6, 6, 6, 6, 6, 3, 6, 6, 6, 6, 6, 8, 6, 6, 6, 6, 6, 6, 9, 7, 6, 3, 3, 3, 3, 3, 10, 8, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 6, 6, 4, 8, 8, 8, 7, 8, 8, 4, 6, 6, 4, 4, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 6, 3, 3, 3, 3, 3, 3, 6, 3, 3, 3, 3, 3, 3, 3, 6, 3, 7, 7, 7, 7, 1, 2, 3, 4, 5, 6, 7, 6, 6, 6, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 8, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 4, 6, 3, 6, 3, 6, 6, 6, 3, 3, 6, 6, 6, 3, 7, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 4, 5, 6, 4, 6, 6, 6, 6, 6, 5, 6, 6, 6, 6, 6, 6, 6, 6, 8, 3, 6, 6, 6, 6, 6, 6, 3, 3, 3, 3, 3, 3, 3, 3, 3]

    private static let codes: [Character: Int] = {
        var m: [Character: Int] = [" ": 0, "!": 171, "?": 172, ".": 173, ",": 184, "-": 174, ":": 240, "/": 186, "(": 92, ")": 93,
                                   "&": 45, "+": 46, "%": 91, "é": 27, "♂": 181, "♀": 182, "…": 176, "’": 180, "'": 180]
        for (i, c) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".enumerated() { m[c] = 187 + i }
        for (i, c) in "abcdefghijklmnopqrstuvwxyz".enumerated() { m[c] = 213 + i }
        for (i, c) in "0123456789".enumerated() { m[c] = 161 + i }
        return m
    }()

    var ready: Bool { sheet != nil }

    func load() async {
        guard sheet == nil, let d = await PretFiles.data("graphics/fonts/latin_normal.png") else { return }
        sheet = IndexedPNG(d)
    }

    static func code(_ c: Character) -> Int { codes[c] ?? codes[Character(c.uppercased())] ?? 0 }

    func width(_ s: String) -> Int { s.reduce(0) { $0 + Self.widths[Self.code($1)] } }

    /// A 16×16 glyph cell in the given text and shadow colours.
    func glyph(_ code: Int, fg: UInt32, shadow: UInt32) -> CGImage? {
        let key = "\(code)-\(fg)-\(shadow)"
        if let g = glyphs[key] { return g }
        let sk = "\(fg)-\(shadow)"
        if tinted[sk] == nil, let sheet {
            func c(_ v: UInt32) -> (UInt8, UInt8, UInt8) { (UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)) }
            var pal = Array(repeating: (UInt8(0), UInt8(0), UInt8(0)), count: 16)
            pal[1] = c(fg); pal[2] = c(shadow)
            // colour 3 is the cell background in the sheet: leave it see-through like 0
            var idx = sheet.indices
            for i in idx.indices where idx[i] == 3 { idx[i] = 0 }
            let clean = IndexedPNG(w: sheet.w, h: sheet.h, indices: idx)
            tinted[sk] = clean.render(palette: pal, transparentIndex: 0).image
        }
        guard let t = tinted[sk], let g = t.cropping(to: CGRect(x: (code % 16) * 16, y: (code / 16) * 16, width: 16, height: 16)) else { return nil }
        glyphs[key] = g
        return g
    }
}

/// Gen 3 party icons (two 32×32 frames), with a fallback to the app's box icons.
@MainActor
enum Gen3Icons {
    private static var cache: [Int: [CGImage]] = [:]

    static func frames(_ id: Int) async -> [CGImage] {
        if let c = cache[id] { return c }
        let key = Dex.species(id).key.replacingOccurrences(of: "-", with: "_")
        let path = id == 201 ? "graphics/pokemon/unown/a/icon.png" : "graphics/pokemon/\(key)/icon.png"
        var f: [CGImage] = []
        if let d = await PretFiles.data(path), let png = IndexedPNG(d), let pal = png.palette {
            let img = png.render(palette: pal, transparentIndex: 0).image
            f = stride(from: 0, to: img.height - 31, by: 32).compactMap { img.cropping(to: CGRect(x: 0, y: $0, width: 32, height: 32)) }
        }
        if f.isEmpty, let box = await RunnerSprites.icon(id) { f = [box] }
        cache[id] = f
        return f
    }
}

// MARK: - The scene, drawn into a 240×224 GBA-style bitmap each frame

@MainActor
final class HurdleScene {
    static let W = 240, H = 224
    static let laneTop = 48, laneH = 48, boxTop = 192
    static let ppm = 8.0                                   // pixels per metre
    static let runnerX = 60

    private let ctx: CGContext
    private var trees: CGImage?
    private var fence: CGImage?
    private var track: CGImage?
    var icons: [Int: [CGImage]] = [:]                     // runner index → frames

    // Gen 3 colours (from Emerald's grass battle scene and text windows)
    private enum C {
        static let skyLine: UInt32 = 0xDEFFD5
        static let sky: [UInt32] = [0xB4E694, 0xBDEEA4, 0xC5EEBD, 0xCDF6C5]
        static let treeDark: UInt32 = 0x397B4A, tree: UInt32 = 0x52A55A, treeLight: UInt32 = 0x7BD583
        static let grassLight: UInt32 = 0xACF673, grass: UInt32 = 0x7BD583
        static let dirt: UInt32 = 0xDED6A4, dirtDark: UInt32 = 0xC5B57B
        static let white: UInt32 = 0xF8F8F8, grey: UInt32 = 0x9CA5AD, black: UInt32 = 0x282828
        static let red: UInt32 = 0xE84848
        static let frame: UInt32 = 0x5A6273, frameInner: UInt32 = 0xC5CDD5
        static let text: UInt32 = 0x636363, textShadow: UInt32 = 0xD6D6CE
        static let highlight: UInt32 = 0xF8F0A8
        static let team: [UInt32] = [0xE84848, 0x4880E0, 0xF0C030, 0x48B860]
    }

    init() {
        ctx = CGContext(data: nil, width: Self.W, height: Self.H, bitsPerComponent: 8, bytesPerRow: Self.W * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .none
        ctx.setShouldAntialias(false)
        ctx.translateBy(x: 0, y: CGFloat(Self.H))
        ctx.scaleBy(x: 1, y: -1)                            // top-left origin, like the GBA
        trees = Self.makeStrip(width: 900, height: 16, draw: Self.drawTrees)
        fence = Self.makeStrip(width: 1_600, height: 8, draw: Self.drawFence)
        track = Self.makeStrip(width: Int(HurdleDash.length * Self.ppm) + Self.W * 2, height: 14, draw: Self.drawTrack)
    }

    // MARK: static strips (made once)

    private static func makeStrip(width: Int, height: Int, draw: (CGContext, Int, Int) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.setShouldAntialias(false)
        c.translateBy(x: 0, y: CGFloat(height)); c.scaleBy(x: 1, y: -1)
        draw(c, width, height)
        return c.makeImage()
    }

    private static func fill(_ c: CGContext, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ col: UInt32) {
        c.setFillColor(red: CGFloat(col >> 16 & 0xFF) / 255, green: CGFloat(col >> 8 & 0xFF) / 255, blue: CGFloat(col & 0xFF) / 255, alpha: 1)
        c.fill(CGRect(x: x, y: y, width: w, height: h))
    }

    /// A row of round Emerald-style trees, 16 px each.
    private static func drawTrees(_ c: CGContext, _ w: Int, _ h: Int) {
        for t in stride(from: 0, to: w, by: 16) {
            let th = 12 + ((t * 7) / 16) % 4
            let top = h - th
            for y in top..<h {
                let yy = Double(y - top) / Double(th)
                let r = yy > 0.35 ? 1.0 : (1 - pow((0.35 - yy) / 0.35, 2)).squareRoot()
                for x in t..<min(w, t + 16) {
                    let dx = (Double(x) - Double(t + 8) + 0.5) / 8
                    guard abs(dx) <= r else { continue }
                    let edge = abs(dx) > r - 0.2 || y == top
                    fill(c, x, y, 1, 1, edge ? C.treeDark : (dx < -0.2 && yy < 0.5 ? C.treeLight : C.tree))
                }
            }
        }
    }

    /// Emerald's white picket fence.
    private static func drawFence(_ c: CGContext, _ w: Int, _ h: Int) {
        fill(c, 0, 1, w, 1, C.white)
        fill(c, 0, 4, w, 1, C.white)
        for x in stride(from: 0, to: w, by: 8) {
            fill(c, x, 0, 2, 6, C.white)
            fill(c, x + 2, 0, 1, 6, C.grey)
        }
    }

    /// The dirt track with its grass edge, distance ticks and the start and finish lines.
    private static func drawTrack(_ c: CGContext, _ w: Int, _ h: Int) {
        fill(c, 0, 0, w, 2, C.grassLight)
        fill(c, 0, 2, w, 11, C.dirt)
        fill(c, 0, 2, w, 1, C.dirtDark)
        fill(c, 0, 12, w, 1, C.dirtDark)
        fill(c, 0, 13, w, 1, C.grass)
        for x in stride(from: 3, to: w, by: 13) { fill(c, x, 5 + (x * 3) % 6, 1, 1, C.dirtDark) }
        for m in stride(from: 0, through: Int(HurdleDash.length), by: 10) {
            let x = runnerX + m * Int(ppm)
            fill(c, x, 11, 1, 1, C.white)
        }
        for line in [0, Int(HurdleDash.length)] {
            let x = runnerX + line * Int(ppm)
            for k in 0..<5 { for j in 0..<2 { fill(c, x + j * 2, 2 + k * 2, 2, 2, (k + j) % 2 == 0 ? C.white : C.black) } }
        }
    }

    // MARK: per frame

    private func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ col: UInt32) { Self.fill(ctx, x, y, w, h, col) }

    private func blit(_ img: CGImage, _ x: Int, _ y: Int, flipX: Bool = false, clip: CGRect? = nil) {
        ctx.saveGState()
        if let clip { ctx.clip(to: clip) }
        let w = CGFloat(img.width), h = CGFloat(img.height)
        ctx.translateBy(x: CGFloat(x) + (flipX ? w : 0), y: CGFloat(y) + h)
        ctx.scaleBy(x: flipX ? -1 : 1, y: -1)
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.restoreGState()
    }

    /// Writes text in Emerald's font; returns the x after it.
    @discardableResult
    private func text(_ s: String, _ x: Int, _ y: Int, fg: UInt32 = C.text, shadow: UInt32 = C.textShadow) -> Int {
        var x = x
        let f = GBAFont.shared
        for ch in s {
            let code = GBAFont.code(ch)
            if code != 0, let g = f.glyph(code, fg: fg, shadow: shadow) { blit(g, x, y) }
            x += f.width(String(ch))
        }
        return x
    }

    /// An Emerald text window.
    private func window(_ x: Int, _ y: Int, _ w: Int, _ h: Int) {
        fill(x, y, w, h, C.frame)
        fill(x + 1, y + 1, w - 2, h - 2, C.frameInner)
        fill(x + 2, y + 2, w - 4, h - 4, C.white)
    }

    private func ball(_ x: Int, _ y: Int, _ col: UInt32) {
        // a 7×7 Poké Ball in the team colour
        let rows = ["  ###  ", " #ccc# ", "#ccccc#", "#######", "#wwwww#", " #www# ", "  ###  "]
        for (j, r) in rows.enumerated() {
            for (i, ch) in r.enumerated() where ch != " " {
                fill(x + i, y + j, 1, 1, ch == "#" ? C.black : ch == "c" ? col : C.white)
            }
        }
        fill(x + 3, y + 3, 1, 1, C.white)
    }

    func render(_ race: HurdleDash, frame: Int, message: String) -> CGImage? {
        fill(0, 0, Self.W, Self.H, C.white)
        drawStandings(race)
        for (lane, i) in race.yours.enumerated() { drawLane(race, runner: i, lane: lane, frame: frame) }
        window(0, Self.boxTop, Self.W, Self.H - Self.boxTop)
        text(message, 9, Self.boxTop + 8)
        return ctx.makeImage()
    }

    private func drawStandings(_ race: HurdleDash) {
        window(0, 0, Self.W, 44)
        let order = (0..<4).sorted { a, b in
            race.members(a).reduce(0.0) { $0 + race.runners[$1].x } > race.members(b).reduce(0.0) { $0 + race.runners[$1].x }
        }
        let left = 26, right = 228
        for (row, t) in order.enumerated() {
            let y = 5 + row * 9
            if t == 0 { fill(3, y - 1, Self.W - 6, 9, C.highlight) }
            // ball (in race order), track
            ball(10, y, C.team[t])
            fill(left, y + 3, right - left, 1, C.grey)
            for h in HurdleDash.hurdles { fill(left + Int(Double(right - left) * h / HurdleDash.length), y + 1, 1, 5, C.grey) }
            fill(right, y, 1, 7, C.black)
            for i in race.members(t) {
                let x = left + Int(Double(right - left) * min(1, race.runners[i].x / HurdleDash.length))
                fill(x - 2, y + 1, 5, 5, C.black)
                fill(x - 1, y + 2, 3, 3, C.team[t])
            }
        }
    }

    private func drawLane(_ race: HurdleDash, runner i: Int, lane: Int, frame: Int) {
        let r = race.runners[i]
        let y0 = Self.laneTop + lane * Self.laneH
        let clip = CGRect(x: 0, y: y0, width: Self.W, height: Self.laneH)
        let cam = r.x * Self.ppm                            // track pixels scrolled

        // sky bands
        for y in 0..<16 { fill(0, y0 + y, Self.W, 1, y % 4 == 0 ? C.skyLine : C.sky[min(3, y / 4)]) }
        fill(0, y0 + 16, Self.W, 12, C.sky[3])
        // trees (slow), fence (medium), track (full speed)
        if let trees { blit(trees, -Int(cam * 0.3 + Double(lane * 37)) % 600, y0 + 12, clip: clip) }
        if let fence { blit(fence, -Int(cam * 0.6 + Double(lane * 3)) % 800, y0 + 26, clip: clip) }
        fill(0, y0 + 28, Self.W, 4, C.grass)
        if let track { blit(track, -Int(cam), y0 + 32, clip: clip) }
        fill(0, y0 + 46, Self.W, 2, C.grass)

        // hurdles
        for (n, h) in HurdleDash.hurdles.enumerated() {
            let hx = Self.runnerX + Int(h * Self.ppm - cam)
            guard hx > -12, hx < Self.W + 12 else { continue }
            let base = y0 + 42
            if r.broken.contains(n) {
                // knocked flat
                fill(hx - 6, base - 2, 14, 3, C.black)
                for k in 0..<12 { fill(hx - 5 + k, base - 1, 1, 1, (k / 3) % 2 == 0 ? C.red : C.white) }
            } else {
                fill(hx - 6, base - 12, 1, 12, C.grey)
                fill(hx + 5, base - 12, 1, 12, C.grey)
                fill(hx - 7, base - 14, 14, 4, C.black)
                for k in 0..<12 { fill(hx - 6 + k, base - 13, 1, 2, (k / 3) % 2 == 0 ? C.red : C.white) }
            }
        }

        // the runner: party icon, two-frame run, flipped to face right
        let lift = Int((r.height * 22).rounded())
        let running = !r.inAir && r.v > 0.5 && r.stun <= 0 && r.finish == nil
        let shadowW = max(6, 14 - lift / 3)
        fill(Self.runnerX - shadowW / 2, y0 + 41, shadowW, 2, C.dirtDark)
        if let f = icons[i], !f.isEmpty {
            let fi = running || r.inAir ? (frame / (r.combo == HurdleDash.maxCombo ? 4 : 7)) % f.count : 0
            var x = Self.runnerX - 16
            if r.stun > 0 { x += (frame / 2) % 2 == 0 ? -1 : 1 }
            let show = !(r.stun > 0 && (frame / 3) % 2 == 0)
            if show { blit(f[fi], x, y0 + 13 - lift, flipX: true, clip: clip) }
        }
        // dust kicked up behind (Emerald-style puffs)
        if running && (frame / 6) % 2 == 0 {
            let a = (frame / 3) % 3
            fill(Self.runnerX - 14 - a * 3, y0 + 39 - a, 2, 2, C.white)
            fill(Self.runnerX - 11 - a * 2, y0 + 40, 1, 1, C.white)
        }
        // top-speed streaks
        if r.combo == HurdleDash.maxCombo && r.finish == nil {
            for k in 0..<3 {
                let off = (frame * 3 + k * 23) % 40
                fill(Self.runnerX - 22 - off, y0 + 24 + k * 5 - lift / 2, 8, 1, C.white)
            }
        }
        // "!" bubble while touching a hurdle — tap now
        if r.contact > 0 {
            let bx = Self.runnerX + 6, by = y0 + 2 - lift
            fill(bx, by, 9, 11, C.black)
            fill(bx + 1, by + 1, 7, 9, C.white)
            fill(bx + 4, by + 2, 1, 5, C.red)
            fill(bx + 4, by + 8, 1, 1, C.red)
        }
        // dizzy stars after a crash
        if r.stun > 0 {
            for k in 0..<2 {
                let a = Double(frame) * 0.2 + Double(k) * .pi
                let sx = Self.runnerX + Int(cos(a) * 8), sy = y0 + 12 - lift + Int(sin(a) * 2)
                fill(sx - 1, sy, 3, 1, 0xF8D030); fill(sx, sy - 1, 1, 3, 0xF8D030)
            }
        }

        // name and distance, in the sky
        let name = i < race.runners.count ? nameFor?(i) ?? "" : ""
        text(name, 4, y0 - 1, fg: C.white, shadow: C.treeDark)
        let right = r.finish.map { String(format: "%.2f", $0) } ?? "\(Int(max(0, HurdleDash.length - r.x)))m"
        text(right, Self.W - 4 - GBAFont.shared.width(right), y0 - 1, fg: C.white, shadow: C.treeDark)
        // speed meter: five pips
        for k in 0..<HurdleDash.maxCombo {
            let on = k < r.combo
            fill(Self.W - 46 + k * 7, y0 + 13, 5, 3, C.black)
            fill(Self.W - 45 + k * 7, y0 + 14, 3, 1, on ? (r.combo == HurdleDash.maxCombo ? C.red : 0xF8D030) : C.frameInner)
        }
        // lane divider
        fill(0, y0 + Self.laneH - 1, Self.W, 1, C.treeDark)
    }

    var nameFor: ((Int) -> String)?
}

// MARK: - Engine

@MainActor
final class HurdleDashEngine: ObservableObject {
    enum Phase: Equatable { case loading, countdown, racing, finished }
    @Published var phase: Phase = .loading
    private(set) var race: HurdleDash
    let team: [OwnedPokemon]
    let screen = HurdleScreen()
    var paused = false
    private let scene = HurdleScene()
    private let ticker = FrameTicker()
    private var countdown = 0.0
    private var lingering = 0.0
    private var frame = 0
    private var message = ""
    private var messageUntil = 0.0

    init(team: [OwnedPokemon]) {
        self.team = team
        race = HurdleDash(player: team.map(\.speciesID))
        scene.nameFor = { [team] i in i < team.count ? Self.display(team[i]) : "" }
    }

    static func display(_ m: OwnedPokemon) -> String {
        m.nickname?.isEmpty == false ? m.name : m.name.uppercased()
    }

    func load() async {
        await GBAFont.shared.load()
        for i in race.yours { scene.icons[i] = await Gen3Icons.frames(race.runners[i].species) }
        countdown = 3.6
        phase = .countdown
        say("Get ready…", for: 0)
        draw()
        ticker.onFrame = { [weak self] dt in self?.step(dt) }
        ticker.start()
    }

    func stop() { ticker.stop() }

    private func say(_ s: String, for seconds: Double = 1.4) {
        message = s
        messageUntil = race.time + seconds
    }

    func tap(lane: Int) {
        guard phase == .racing, !paused else { return }
        let ids = race.yours
        guard lane < ids.count, let e = race.tap(ids[lane]) else { return }
        switch e {
        case .jump: SoundKit.shared.play(.jumpHop)
        case .save(let i):
            say("\(Self.display(team[i])) bounced off!")
            SoundKit.shared.play(.select)
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        default: break
        }
    }

    private func step(_ dt: Double) {
        guard !paused else { return }
        frame &+= 1
        switch phase {
        case .countdown:
            let before = Int(ceil(countdown - 0.6))
            countdown -= dt
            let n = Int(ceil(countdown - 0.6))
            if countdown <= 0.6 {
                phase = .racing
                say("GO! Tap a lane to jump!", for: 2)
                SoundKit.shared.play(.jumpBonus)
            } else if n != before || message == "Get ready…" {
                message = "\(n)…"
                SoundKit.shared.play(.select)
            }
        case .racing:
            for e in race.step(dt) {
                switch e {
                case .clear(let i, let combo) where race.runners[i].team == 0:
                    if combo == HurdleDash.maxCombo { say("\(Self.display(team[i])) hit top speed!") }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                case .crash(let i) where race.runners[i].team == 0:
                    say("\(Self.display(team[i])) crashed into a hurdle!")
                    SoundKit.shared.play(.jumpFail)
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                case .finish(let i) where race.runners[i].team == 0:
                    say("\(Self.display(team[i])) crossed the line!")
                    SoundKit.shared.play(.jumpBonus)
                default: break
                }
            }
            if race.playerDone {
                lingering += dt
                if lingering > 1.4 { phase = .finished; ticker.stop() }
            }
        default: break
        }
        draw()
    }

    private func draw() {
        var line = message
        if phase == .racing && race.time > messageUntil {
            line = String(format: "TIME %.2f", race.time) + "    " + ["1st", "2nd", "3rd", "4th"][race.place() - 1]
        }
        screen.image = scene.render(race, frame: frame, message: line)
    }
}

/// Holds the latest frame, so only the game screen redraws 60 times a second.
@MainActor
final class HurdleScreen: ObservableObject {
    @Published var image: CGImage?
}

// MARK: - View

struct HurdleDashView: View {
    @EnvironmentObject private var store: GameStore
    let done: (String?) -> Void
    @StateObject private var engine: HurdleDashEngine
    @State private var result: (coins: Int, record: Bool)?
    @State private var askLeave = false
    @State private var buttonIcons: [CGImage] = []

    init(done: @escaping (String?) -> Void) {
        self.done = done
        _engine = StateObject(wrappedValue: HurdleDashEngine(team: athleteTeam(GameStore.shared.state)))
    }

    var body: some View {
        ZStack {
            BlurredLocationBackground()
            VStack(spacing: 0) {
                HStack {
                    Button {
                        if engine.phase == .finished { done(nil); return }
                        engine.paused = true
                        askLeave = true
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .heavy)).foregroundStyle(.white)
                            .frame(width: 40, height: 40).glassCircle(interactive: true)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text("Hurdle Dash").font(.rounded(18, .black)).foregroundStyle(.white)
                    Spacer()
                    Color.clear.frame(width: 40, height: 40)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

                HurdleScreenView(screen: engine.screen) { lane in engine.tap(lane: lane) }
                    .padding(.horizontal, 8)

                Spacer(minLength: 16)
                // one button per lane, like extra GBA buttons
                HStack(spacing: 0) {
                    ForEach(Array(engine.team.enumerated()), id: \.offset) { lane, _ in
                        Spacer()
                        LaneButton(icon: lane < buttonIcons.count ? buttonIcons[lane] : nil,
                                   tint: Color(hex: [0xD83A3A, 0x3A6FD8, 0x48A860][lane % 3])) { engine.tap(lane: lane) }
                    }
                    Spacer()
                }
                .padding(.bottom, 40)
            }
            .padding(.top, 50)

            if engine.phase == .loading { ProgressView().tint(.white) }
            if engine.phase == .finished, let r = result {
                let place = engine.race.place()
                let crashes = engine.race.yourCrashes
                RaceResults(title: ["1st place!", "2nd place", "3rd place", "4th place"][place - 1],
                            lines: [String(format: "Team time %.2f s", engine.race.teamTimes()[0]),
                                    crashes == 0 ? "No crashes! +20 coins" : "\(crashes) crash\(crashes == 1 ? "" : "es")"],
                            coins: r.coins, record: r.record) {
                    done("Hurdle Dash: \(["1st", "2nd", "3rd", "4th"][place - 1]) place, +\(r.coins) coins.")
                }
            }
        }
        .alert("Leave Hurdle Dash?", isPresented: $askLeave) {
            Button("Keep racing", role: .cancel) { engine.paused = false }
            Button("Leave") { engine.stop(); done(nil) }
        } message: { Text("You won't get any coins for this race.") }
        .task {
            await engine.load()
            var icons: [CGImage] = []
            for m in engine.team { if let f = await Gen3Icons.frames(m.speciesID).first { icons.append(f) } }
            buttonIcons = icons
        }
        .onDisappear { engine.stop() }
        .onChange(of: engine.phase) { _, p in
            if p == .finished, result == nil {
                result = store.finishHurdleDash(place: engine.race.place(), time: engine.race.teamTimes()[0],
                                                crashes: engine.race.yourCrashes)
                SoundKit.shared.play(.coins)
            }
        }
        .statusBarHidden()
    }
}

/// The game screen: the bitmap scaled up with hard pixels. Tap a lane on it to jump.
private struct HurdleScreenView: View {
    @ObservedObject var screen: HurdleScreen
    let tap: (Int) -> Void
    @State private var touching = false

    var body: some View {
        GeometryReader { geo in
            let k = geo.size.width / CGFloat(HurdleScene.W)
            Group {
                if let img = screen.image {
                    Image(decorative: img, scale: 1).interpolation(.none).resizable()
                } else {
                    Color.white.opacity(0.1)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    guard !touching else { return }
                    touching = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    let y = Int(v.startLocation.y / k) - HurdleScene.laneTop
                    if y >= 0, y < HurdleScene.laneH * 3 { tap(y / HurdleScene.laneH) }
                }
                .onEnded { _ in touching = false })
        }
        .aspectRatio(CGFloat(HurdleScene.W) / CGFloat(HurdleScene.H), contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
    }
}

/// A round glass button with the Pokémon's party icon; fires on touch-down.
private struct LaneButton: View {
    let icon: CGImage?
    let tint: Color
    let action: () -> Void
    @State private var pressed = false

    var body: some View {
        ZStack {
            if let icon {
                Image(decorative: icon, scale: 1).interpolation(.none).resizable().frame(width: 56, height: 56)
                    .scaleEffect(x: -1, y: 1)
            }
        }
        .frame(width: 88, height: 88)
        .background(Circle().fill(tint.opacity(0.6)))
        .glassCircle(tint: tint, interactive: true)
        .scaleEffect(pressed ? 0.92 : 1)
        .animation(.spring(duration: 0.15), value: pressed)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                if !pressed {
                    pressed = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    action()
                }
            }
            .onEnded { _ in pressed = false })
    }
}
