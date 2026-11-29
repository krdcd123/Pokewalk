import SwiftUI
import QuartzCore

/// Activities › Game Corner: Pokémon Jump with your buddy, coins for your scores, and the prize counter.
struct GameCornerView: View {
    @EnvironmentObject private var store: GameStore
    @State private var playing = false
    @State private var says: String?
    @State private var prizeTab = 0          // 0 Pokémon, 1 items

    var body: some View {
        let g = store.state.gameCorner
        ScrollView {
            VStack(spacing: 16) {
                // Coins + records
                HStack(spacing: 12) {
                    Image(systemName: "circle.circle.fill").font(.system(size: 30)).foregroundStyle(Color(hex: 0xF5C542))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(g.coins) coins").font(.rounded(24, .black)).foregroundStyle(.white)
                            .contentTransition(.numericText(value: Double(g.coins)))
                        Text("High score \(g.highScore) · best \(g.bestJumps) jumps · \(g.plays) games")
                            .font(.rounded(12, .semibold)).foregroundStyle(Theme.inkSoft)
                    }
                    Spacer()
                }
                .padding(14)
                .glassCard(22)

                // Pokémon Jump
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        if let b = store.state.buddy {
                            AnimatedSprite(speciesID: b.speciesID, shiny: b.isShiny, kind: .icons).frame(width: 48, height: 48)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Pokémon Jump").font(.rounded(18, .black)).foregroundStyle(.white)
                            Text("\(store.state.buddy?.name ?? "Your buddy") jumps, the rest of your party joins in.")
                                .font(.rounded(12, .semibold)).foregroundStyle(Theme.inkSoft)
                        }
                    }
                    Text("Tap as the vine comes round. Each jump is +10 — jump at the same moment as your teammates for NICE +50, GOOD +100, GREAT +200 and EXCELLENT +500. One slip and it's over. 1 coin per 50 points, plus big coin bonuses the first time your high score passes 1,000, 2,500, 5,000, 10,000 and 20,000.")
                        .font(.rounded(12, .medium)).foregroundStyle(Theme.inkSoft)
                    Button {
                        SoundKit.shared.play(.menuOpen)
                        playing = true
                    } label: {
                        Label("Play", systemImage: "play.fill").font(.rounded(17, .heavy)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .glassCapsule(tint: Color(hex: 0x4CAF50), interactive: true)
                    }
                    .buttonStyle(.press)
                    .disabled(store.state.buddy == nil)
                }
                .padding(14)
                .glassCard(22)

                if let says {
                    Text(says).font(.rounded(13, .heavy)).foregroundStyle(.yellow).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }

                // Prize counter
                VStack(alignment: .leading, spacing: 10) {
                    Text("Prize counter").font(.rounded(16, .heavy)).foregroundStyle(.white)
                    Picker("Prizes", selection: $prizeTab) {
                        Label("Pokémon", systemImage: "pawprint.fill").tag(0)
                        Label("Items", systemImage: "bag.fill").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: prizeTab) { _, _ in SoundKit.shared.play(.select) }
                    ForEach(GameCornerRules.prizes.filter { ($0.speciesID != nil) == (prizeTab == 0) }) { p in
                        let afford = g.coins >= p.price
                        HStack(spacing: 12) {
                            Group {
                                if let sp = p.speciesID { AnimatedSprite(speciesID: sp, kind: .icons) }
                                else { ItemSprite(key: p.item ?? p.ball?.itemKey ?? "poke-ball") }
                            }
                            .frame(width: 36, height: 36)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(p.name + (p.speciesID != nil ? " · Lv. \(p.level)" : "")).font(.rounded(15, .heavy)).foregroundStyle(.white)
                                Text(p.note).font(.rounded(11)).foregroundStyle(Theme.inkSoft)
                            }
                            Spacer()
                            Button {
                                if store.exchangePrize(p) {
                                    SoundKit.shared.play(.coins)
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    says = p.speciesID != nil ? "\(p.name) joined your team!" : "Got \(p.name)!"
                                }
                            } label: {
                                Text("\(p.price)").font(.rounded(13, .heavy)).foregroundStyle(.white)
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    .background(afford ? Color(hex: 0xC9962A).opacity(0.9) : .white.opacity(0.1), in: Capsule())
                            }
                            .buttonStyle(.press)
                            .disabled(!afford)
                        }
                    }
                }
                .padding(14)
                .glassCard(22)
            }
            .padding()
        }
        .fullScreenCover(isPresented: $playing) {
            PokeJumpView { result in
                if let result { says = result }
                playing = false
            }
            .environmentObject(store)
        }
    }
}

// MARK: - The game

@MainActor
final class PokeJumpEngine: ObservableObject {
    @Published private(set) var frame = 0
    @Published var phase: Phase = .loading
    enum Phase: Equatable { case loading, failed, countdown(Int), playing, over }

    private(set) var game: PokeJumpGame
    private(set) var sprites: [CGImage?] = []
    private(set) var feet: [Int] = []
    var shinies: [Bool]
    private var link: CADisplayLink?
    private var tapped = false
    private var countdownStart: CFTimeInterval = 0
    private var lastTime: CFTimeInterval = 0
    private var acc: Double = 0

    // effects
    var banner: (index: Int, frame: Int)?            // bonus banner rising
    var starFrames: [Int: Int] = [:]                 // jumper → frame the star started
    var hitFrame: Int?

    init(buddy: OwnedPokemon, team: [OwnedPokemon]) {
        func type(_ m: OwnedPokemon) -> PokeJumpGame.JumpType { PokeJumpGame.jumpType(speed: SpeciesData.stats(m.speciesID)[5]) }
        game = PokeJumpGame(player: buddy.speciesID, playerType: type(buddy), team: team.map { ($0.speciesID, type($0)) })
        var sh = team.map(\.isShiny)
        sh.insert(buddy.isShiny, at: team.count / 2)
        shinies = sh
    }

    func load() async {
        let ok = await PokeJumpGfx.shared.load()
        var s: [CGImage?] = [], f: [Int] = []
        for (i, j) in game.jumpers.enumerated() {
            let r = await PokeJumpGfx.shared.monSprite(j.speciesID, shiny: shinies[i])
            s.append(r?.0); f.append(r?.1 ?? 0)
        }
        sprites = s; feet = f
        guard ok else { phase = .failed; return }
        countdownStart = CACurrentMediaTime()
        phase = .countdown(3)
        start()
    }

    func tap() { if phase == .playing { tapped = true } }

    private func start() {
        let l = CADisplayLink(target: self, selector: #selector(step))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        l.add(to: .main, forMode: .common)
        link = l
        lastTime = CACurrentMediaTime()
    }

    func stop() { link?.invalidate(); link = nil }

    @objc private func step(_ l: CADisplayLink) {
        let now = l.timestamp
        if case .countdown = phase {
            let left = 3 - Int(now - countdownStart)
            if left <= 0 { phase = .playing; lastTime = now; acc = 0 }
            else if phase != .countdown(left) { phase = .countdown(left); SoundKit.shared.play(.select) }
            frame += 1
            return
        }
        guard phase == .playing || phase == .over else { return }
        // fixed 60 Hz steps (the GBA's frame rate), whatever the screen does
        acc += min(0.1, now - lastTime)
        lastTime = now
        while acc >= 1.0 / 60 {
            acc -= 1.0 / 60
            if phase == .playing {
                let events = game.tick(tapped: tapped)
                tapped = false
                for e in events { handle(e) }
            }
        }
        frame += 1
        if let h = hitFrame, frame - h > 110 { stop() }
    }

    private func handle(_ e: PokeJumpGame.Event) {
        switch e {
        case .jump(let i): if game.jumpers[i].isPlayer { SoundKit.shared.play(.jumpHop) }
        case .cleared: break
        case .bonus(let n, _, let who):
            banner = (max(0, n - 2), frame)
            for i in who { starFrames[i] = frame }
            SoundKit.shared.play(.jumpBonus)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .hit:
            hitFrame = frame
            phase = .over
            SoundKit.shared.play(.jumpFail)
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

struct PokeJumpView: View {
    @EnvironmentObject private var store: GameStore
    let done: (String?) -> Void
    @StateObject private var engine: PokeJumpEngine
    @State private var result: (coins: Int, bonus: Int, record: Bool)?

    init(done: @escaping (String?) -> Void) {
        self.done = done
        let s = GameStore.shared.state
        let buddy = s.buddy ?? s.party[0]
        let team = s.party.filter { $0.id != buddy.id }.prefix(4)
        _engine = StateObject(wrappedValue: PokeJumpEngine(buddy: buddy, team: Array(team)))
    }

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 14) {
                // the GBA screen, scaled up crisply
                GeometryReader { geo in
                    let scale = geo.size.width / 240
                    Canvas(rendersAsynchronously: false) { ctx, _ in draw(ctx, scale: scale) }
                        .frame(width: 240 * scale, height: 160 * scale)
                }
                .aspectRatio(240.0 / 160.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 8)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in if v.translation == .zero { engine.tap() } })

                status
                Spacer(minLength: 0)

                // big jump pad (reacts the moment your finger lands, not when it lifts)
                Text(engine.phase == .playing ? "JUMP!" : " ")
                    .font(.rounded(28, .black)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 170)
                    .glassCard(28)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { v in if v.translation == .zero { engine.tap() } })
                    .padding(.horizontal)
                    .opacity(engine.phase == .over ? 0 : 1)
            }
            .padding(.top, 20)
            .padding(.bottom, 30)

            if engine.phase == .over, engine.hitFrame.map({ engine.frame - $0 > 100 }) ?? false {
                resultsCard
            }
        }
        .task { await engine.load() }
        .onDisappear { engine.stop() }
        .onChange(of: engine.phase) { _, p in
            if p == .over, result == nil {
                result = store.finishPokeJump(score: engine.game.score, jumps: engine.game.jumps)
            }
        }
        .statusBarHidden()
    }

    private var status: some View {
        HStack {
            Button { engine.stop(); done(nil) } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).glassCircle()
            }
            Spacer()
            switch engine.phase {
            case .loading: Text("Setting up the vine…").font(.rounded(15, .heavy)).foregroundStyle(.white)
            case .failed: Text("Couldn't load Pokémon Jump — check your connection.").font(.rounded(14, .heavy)).foregroundStyle(.orange)
            case .countdown(let n): Text("\(n)").font(.rounded(34, .black)).foregroundStyle(.yellow)
            case .playing: Text("High score \(store.state.gameCorner.highScore)").font(.rounded(14, .heavy)).foregroundStyle(Theme.inkSoft)
            case .over: Text("Caught by the vine!").font(.rounded(16, .heavy)).foregroundStyle(.orange)
            }
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal)
    }

    private var resultsCard: some View {
        VStack(spacing: 10) {
            Text(result?.record == true ? "New high score!" : "Game over").font(.rounded(24, .black)).foregroundStyle(.white)
            Text("\(engine.game.score) points · \(engine.game.jumps) jumps").font(.rounded(17, .heavy)).foregroundStyle(.yellow)
            if let r = result {
                Label("+\(r.coins) coins" + (r.bonus > 0 ? "  ·  +\(r.bonus) high-score bonus!" : ""), systemImage: "circle.circle.fill")
                    .font(.rounded(15, .heavy)).foregroundStyle(Color(hex: 0xF5C542))
            }
            HStack(spacing: 12) {
                Button {
                    done(result.map { "Last game: \(engine.game.score) points, +\($0.coins + $0.bonus) coins." })
                } label: {
                    Text("Done").font(.rounded(16, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12).glassCapsule(interactive: true)
                }
                .buttonStyle(.press)
            }
        }
        .padding(22)
        .glassCard(28)
        .padding(30)
        .onAppear { SoundKit.shared.play(.coins) }
    }

    // MARK: Drawing (in GBA pixels, scaled)

    private func draw(_ ctx: GraphicsContext, scale: CGFloat) {
        let gfx = PokeJumpGfx.shared
        var ctx = ctx
        ctx.scaleBy(x: scale, y: scale)
        func put(_ img: CGImage, _ r: CGRect) {
            ctx.draw(Image(decorative: img, scale: 1).interpolation(.none), in: r)
        }
        guard gfx.ready, let bg = gfx.scenery else { return }
        let g = engine.game
        put(bg, CGRect(x: 0, y: 0, width: 240, height: 160))
        put(gfx.venusaur[PokeJumpGame.venusaurPose[g.vineState]], CGRect(x: 0, y: 0, width: 240, height: 160))
        let upswing = g.vineState > PokeJumpGame.lowest
        if upswing { put(gfx.vine[g.vineState], CGRect(x: 0, y: 0, width: 240, height: 160)) }   // behind them

        // the Pokémon (64×64 front sprites, standing on the sand)
        let xs = g.xPositions
        for (i, j) in g.jumpers.enumerated() {
            guard i < engine.sprites.count, let img = engine.sprites[i] else { continue }
            var y = 112 + (i < engine.feet.count ? engine.feet[i] : 0) + j.offset
            if j.hit, let h = engine.hitFrame {
                let t = engine.frame - h
                if t < 26 { y += (t / 2) % 2 == 0 ? 2 : -2 }                         // shake
                else if (t / 4) % 2 == 1 { continue }                               // flash
            }
            put(img, CGRect(x: xs[i] - 32, y: y - 32, width: 64, height: 64))
        }
        if !upswing { put(gfx.vine[g.vineState], CGRect(x: 0, y: 0, width: 240, height: 160)) }  // in front

        // stars over everyone who jumped together
        for (i, start) in engine.starFrames {
            let t = engine.frame - start
            guard t < 70, i < xs.count, !gfx.stars.isEmpty else { continue }
            let y = max(72, 96 - t)
            put(gfx.stars[(t / 4) % gfx.stars.count], CGRect(x: xs[i] - 8, y: y - 8, width: 16, height: 16))
        }
        // bonus banner, rising
        if let b = engine.banner, b.index < gfx.bonus.count {
            let t = engine.frame - b.frame
            if t < 50 {
                let (img, r) = gfx.bonus[b.index]
                put(img, r.offsetBy(dx: 0, dy: -CGFloat(min(t, 32)) / 2))
            }
        }
        // counters, like the top of the GBA screen
        let text = Text("JUMPS \(String(format: "%04d", g.jumps))     POINTS \(String(format: "%05d", g.score))")
            .font(.system(size: 9, weight: .heavy, design: .monospaced)).foregroundColor(.white)
        ctx.drawLayer { l in
            l.addFilter(.shadow(color: .black, radius: 0, x: 0.8, y: 0.8))
            l.draw(text, at: CGPoint(x: 120, y: 9), anchor: .center)
        }
    }
}
