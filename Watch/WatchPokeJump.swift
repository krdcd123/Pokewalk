import SwiftUI
import WatchKit

/// Pokémon Jump on the watch: the same game as the iPhone's Game Corner, driven by
/// TimelineView instead of a display link. Tap anywhere on the screen to jump.
@MainActor
final class WatchPokeJumpEngine {
    enum Phase: Equatable { case loading, failed, countdown(Int), playing, over, done }

    private(set) var game: PokeJumpGame
    private(set) var sprites: [CGImage?] = []
    private(set) var feet: [Int] = []
    private let shinies: [Bool]
    var phase: Phase = .loading
    var frame = 0
    var banner: (index: Int, frame: Int)?
    var starFrames: [Int: Int] = [:]
    var hitFrame: Int?
    var result: String?

    private var tapped = false
    private var countdownStart: Date?
    private var last: Date?
    private var acc = 0.0
    private var overAt: Date?

    init(snapshot: WatchSnapshot) {
        let party = snapshot.party
        let buddy = party.first(where: \.isBuddy) ?? party.first
        let team = party.filter { $0.id != buddy?.id }.prefix(4)
        func type(_ id: Int) -> PokeJumpGame.JumpType { PokeJumpGame.jumpType(speed: SpeciesData.stats(id)[5]) }
        let me = buddy?.speciesID ?? 25
        game = PokeJumpGame(player: me, playerType: type(me), team: team.map { ($0.speciesID, type($0.speciesID)) })
        var sh = team.map(\.isShiny)
        sh.insert(buddy?.isShiny ?? false, at: team.count / 2)
        shinies = sh
    }

    func load() async {
        let ok = await PokeJumpGfx.shared.load()
        var s: [CGImage?] = [], f: [Int] = []
        for (i, j) in game.jumpers.enumerated() {
            let r = await PokeJumpGfx.shared.monSprite(j.speciesID, shiny: i < shinies.count && shinies[i])
            s.append(r?.0); f.append(r?.1 ?? 0)
        }
        sprites = s; feet = f
        guard ok else { phase = .failed; return }
        countdownStart = nil
        phase = .countdown(3)
    }

    func tap() {
        guard phase == .playing else { return }
        tapped = true
    }

    /// Advances the game to `now` in fixed 60 Hz steps (the GBA's frame rate). Returns true once the
    /// game has just ended, so the view can send the score.
    func advance(to now: Date, paused: Bool) -> Bool {
        defer { last = now }
        guard let prev = last, !paused else {
            if let c = countdownStart, let prev = last { countdownStart = c.addingTimeInterval(now.timeIntervalSince(prev)) }
            return false
        }
        if case .countdown = phase {
            if countdownStart == nil { countdownStart = now }
            let left = 3 - Int(now.timeIntervalSince(countdownStart!))
            if left <= 0 { phase = .playing; acc = 0 }
            else if phase != .countdown(left) { phase = .countdown(left); WKInterfaceDevice.current().play(.click) }
            frame += 1
            return false
        }
        guard phase == .playing || phase == .over else { return false }
        acc += min(0.1, now.timeIntervalSince(prev))
        while acc >= 1.0 / 60 {
            acc -= 1.0 / 60
            if phase == .playing {
                let events = game.tick(tapped: tapped)
                tapped = false
                for e in events { handle(e, now: now) }
            }
            frame += 1
        }
        if phase == .over, let t = overAt, now.timeIntervalSince(t) > 1.8 {
            phase = .done
            return true
        }
        return false
    }

    private func handle(_ e: PokeJumpGame.Event, now: Date) {
        switch e {
        case .jump(let i): if game.jumpers[i].isPlayer { WKInterfaceDevice.current().play(.click) }
        case .cleared: break
        case .bonus(let n, _, let who):
            banner = (max(0, n - 2), frame)
            for i in who { starFrames[i] = frame }
            WKInterfaceDevice.current().play(.success)
        case .hit:
            hitFrame = frame
            overAt = now
            phase = .over
            WKInterfaceDevice.current().play(.failure)
        }
    }
}

struct WatchPokeJumpView: View {
    @ObservedObject private var model = WatchModel.shared
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.dismiss) private var dismiss
    @State private var engine: WatchPokeJumpEngine?
    @State private var touching = false
    @State private var round = 0

    var body: some View {
        Group {
            if let engine {
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: dimmed)) { tl in
                    let ended = engine.advance(to: tl.date, paused: dimmed)
                    screen(engine, ended: ended)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Pokémon Jump")
        .task(id: round) {
            guard !model.snapshot.party.isEmpty else { return }
            let e = WatchPokeJumpEngine(snapshot: model.snapshot)
            engine = e
            await e.load()
        }
    }

    @ViewBuilder
    private func screen(_ engine: WatchPokeJumpEngine, ended: Bool) -> some View {
        VStack(spacing: 4) {
            Canvas { ctx, size in draw(engine, ctx, scale: size.width / 240) }
                .aspectRatio(240.0 / 160.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            status(engine)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        // jump on touch-down, anywhere on the screen
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if !touching { touching = true; engine.tap() } }
            .onEnded { _ in touching = false })
        .overlay {
            if engine.phase == .done || engine.phase == .failed { results(engine) }
        }
        .onChange(of: ended) { _, now in
            guard now else { return }
            let score = engine.game.score, jumps = engine.game.jumps
            Task {
                engine.result = await model.submitPokeJump(score: score, jumps: jumps)
            }
        }
    }

    @ViewBuilder
    private func status(_ engine: WatchPokeJumpEngine) -> some View {
        switch engine.phase {
        case .loading: Text("Loading…").font(.footnote).foregroundStyle(.secondary)
        case .countdown(let n): Text("\(n)").font(.title2.weight(.heavy)).foregroundStyle(.yellow)
        case .playing: Text(dimmed ? "Paused" : "Tap to jump!").font(.footnote.weight(.semibold))
        case .over, .done: Text("Ouch!").font(.footnote.weight(.semibold)).foregroundStyle(.red)
        case .failed: EmptyView()
        }
    }

    private func results(_ engine: WatchPokeJumpEngine) -> some View {
        VStack(spacing: 6) {
            if engine.phase == .failed {
                Text("Couldn't load the game. Check your connection.").font(.footnote).multilineTextAlignment(.center)
            } else {
                Text("\(engine.game.score) points").font(.headline)
                Text("\(engine.game.jumps) jumps").font(.caption2).foregroundStyle(.secondary)
                Text(engine.result ?? "Sending to iPhone…").font(.caption2.weight(.semibold))
                    .foregroundStyle(.yellow).multilineTextAlignment(.center)
            }
            HStack {
                Button("Again") { self.engine = nil; round += 1 }
                Button("Done") { dismiss() }
            }
            .font(.footnote)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.75))
    }

    private func draw(_ engine: WatchPokeJumpEngine, _ ctx: GraphicsContext, scale: CGFloat) {
        let gfx = PokeJumpGfx.shared
        var ctx = ctx
        ctx.scaleBy(x: scale, y: scale)
        func put(_ img: CGImage, _ r: CGRect) {
            ctx.draw(Image(decorative: img, scale: 1).interpolation(.none), in: r)
        }
        let full = CGRect(x: 0, y: 0, width: 240, height: 160)
        guard gfx.ready, let bg = gfx.scenery else { return }
        let g = engine.game
        put(bg, full)
        put(gfx.venusaur[PokeJumpGame.venusaurPose[g.vineState]], full)
        let upswing = g.vineState > PokeJumpGame.lowest
        if upswing { put(gfx.vine[g.vineState], full) }

        let xs = g.xPositions
        for (i, j) in g.jumpers.enumerated() {
            guard i < engine.sprites.count, let img = engine.sprites[i] else { continue }
            var y = 112 + (i < engine.feet.count ? engine.feet[i] : 0) + j.offset
            if j.hit, let h = engine.hitFrame {
                let t = engine.frame - h
                if t < 26 { y += (t / 2) % 2 == 0 ? 2 : -2 }
                else if (t / 4) % 2 == 1 { continue }
            }
            put(img, CGRect(x: xs[i] - 32, y: y - 32, width: 64, height: 64))
        }
        if !upswing { put(gfx.vine[g.vineState], full) }

        for (i, start) in engine.starFrames {
            let t = engine.frame - start
            guard t < 70, i < xs.count, !gfx.stars.isEmpty else { continue }
            put(gfx.stars[(t / 4) % gfx.stars.count], CGRect(x: xs[i] - 8, y: max(72, 96 - t) - 8, width: 16, height: 16))
        }
        if let b = engine.banner, b.index < gfx.bonus.count {
            let t = engine.frame - b.frame
            if t < 50 {
                let (img, r) = gfx.bonus[b.index]
                put(img, r.offsetBy(dx: 0, dy: -CGFloat(min(t, 32)) / 2))
            }
        }
        let text = Text("JUMPS \(String(format: "%04d", g.jumps))   POINTS \(String(format: "%05d", g.score))")
            .font(.system(size: 11, weight: .heavy, design: .monospaced)).foregroundColor(.white)
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: .black, radius: 0, x: 0.8, y: 0.8))
            l.draw(text, at: CGPoint(x: 120, y: 9), anchor: .center)
        }
    }
}
