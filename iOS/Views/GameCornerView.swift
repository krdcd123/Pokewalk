import SwiftUI
import QuartzCore

/// Activities › Game Corner: Pokémon Jump with your buddy, coins for your scores, and the prize counter.
struct GameCornerView: View {
    @EnvironmentObject private var store: GameStore
    enum Game: String, Identifiable { case jump, hurdle; var id: String { rawValue } }
    @State private var playing: Game?
    @State private var reveal: PrizeReveal?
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
                            Text(g.plays > 0 ? "Best \(g.highScore) points · \(g.bestJumps) jumps" : "\(store.state.buddy?.name ?? "Your buddy") jumps, the rest of your party joins in.")
                                .font(.rounded(12, .semibold)).foregroundStyle(Theme.inkSoft)
                        }
                    }
                    Button {
                        SoundKit.shared.play(.menuOpen)
                        playing = .jump
                    } label: {
                        Label("Play", systemImage: "play.fill").font(.rounded(17, .heavy)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .glassCapsule(tint: Color(hex: 0x4CAF50), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(store.state.buddy == nil)
                }
                .padding(14)
                .glassCard(22)

                raceCard(.hurdle, title: "Hurdle Dash", species: 77,
                         line: g.hurdleBest > 0 ? String(format: "Best team time %.2f s · %d wins", g.hurdleBest, g.hurdleWins) : "Race three rival teams over the hurdles",
                         tint: Color(hex: 0xE8504A))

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
                    ForEach(GameCornerRules.prizes.filter { ($0.speciesID != nil) == (prizeTab == 0) }.sorted { $0.price < $1.price }) { p in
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
                                if p.speciesID != nil, (g.prizeResets[p.id] ?? 0) > 0 || (g.prizeShinies[p.id] ?? 0) > 0 {
                                    Text(huntLine(p, g)).font(.rounded(11, .heavy)).foregroundStyle(Color(hex: 0xF5C542))
                                }
                            }
                            Spacer()
                            Button {
                                let r = store.exchangePrize(p)
                                if r.ok {
                                    SoundKit.shared.play(.coins)
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    if let mon = r.mon { reveal = PrizeReveal(prize: p, mon: mon) }
                                    else { says = "Got \(p.name)!" }
                                }
                            } label: {
                                Text("\(p.price)").font(.rounded(13, .heavy)).foregroundStyle(.white)
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    .background(afford ? Color(hex: 0xC9962A).opacity(0.9) : .white.opacity(0.1), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(!afford)
                        }
                    }
                }
                .padding(14)
                .glassCard(22)
            }
            .padding()
        }
        .sheet(item: $reveal) { r in
            PrizeRevealView(reveal: r) { next in reveal = next } done: { kept in
                reveal = nil
                if let kept { says = kept.isShiny ? "A shiny \(kept.name) joined your team!" : "\(kept.name) joined your team!" }
            }
            .environmentObject(store)
            .presentationDetents([.medium])
            .presentationBackground(.ultraThinMaterial)
            .interactiveDismissDisabled()
        }
        .fullScreenCover(item: $playing) { game in
            let finish: (String?) -> Void = { result in
                if let result { says = result }
                playing = nil
            }
            Group {
                switch game {
                case .jump: PokeJumpView(done: finish)
                case .hurdle: HurdleDashView(done: finish)
                }
            }
            .environmentObject(store)
        }
    }

    private func huntLine(_ p: GameCornerRules.Prize, _ g: GameCorner) -> String {
        var parts: [String] = []
        if let r = g.prizeResets[p.id], r > 0 { parts.append("Hunt: \(r) reset\(r == 1 ? "" : "s")") }
        if let n = g.prizeShinies[p.id], n > 0 { parts.append("✨ \(n) shiny" + (g.prizeLastShinyAfter[p.id].map { " (last after \($0))" } ?? "")) }
        return parts.joined(separator: " · ")
    }

    private func raceCard(_ game: Game, title: String, species: Int, line: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Gen3IconView(species: species).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(18, .black)).foregroundStyle(.white)
                Text(line).font(.rounded(12, .semibold)).foregroundStyle(Theme.inkSoft)
            }
            Spacer()
            Button {
                SoundKit.shared.play(.menuOpen)
                playing = game
            } label: {
                Image(systemName: "play.fill").font(.system(size: 16, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 52, height: 40)
                    .glassCapsule(tint: tint, interactive: true)
            }
            .buttonStyle(.plain)
            .disabled(store.state.buddy == nil)
        }
        .padding(14)
        .glassCard(22)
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
        func type(_ m: OwnedPokemon) -> PokeJumpGame.JumpType { PokeJumpGame.jumpType(species: m.speciesID) }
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

    func tap() { if phase == .playing && !paused { tapped = true } }
    /// Paused while the "leave?" question is up.
    var paused = false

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
        if paused { lastTime = now; if case .countdown = phase { countdownStart += l.duration }; return }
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
    @State private var result: (coins: Int, bonus: Int, record: Bool, jumpRecord: Bool)?
    @State private var askLeave = false

    init(done: @escaping (String?) -> Void) {
        self.done = done
        let s = GameStore.shared.state
        let buddy = s.buddy ?? s.party[0]
        let team = s.party.filter { $0.id != buddy.id }.prefix(4)
        _engine = StateObject(wrappedValue: PokeJumpEngine(buddy: buddy, team: Array(team)))
    }

    var body: some View {
        ZStack {
            BlurredLocationBackground()
            VStack(spacing: 18) {
                status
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

                Spacer(minLength: 0)

                // B and A side by side across the bottom half: B (blue) left, A (red) right
                HStack(spacing: 0) {
                    Spacer()
                    padButton("B", size: 104, tint: Color(hex: 0x3A6FD8)) {
                        SoundKit.shared.play(.select)
                        engine.paused = true
                        askLeave = true
                    }
                    Spacer()
                    padButton("A", size: 104, tint: Color(hex: 0xD83A3A)) { engine.tap() }
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 50)
                .opacity(engine.phase == .over ? 0 : 1)
            }
            .padding(.top, 60)
            .padding(.bottom, 30)

            if engine.phase == .over, engine.hitFrame.map({ engine.frame - $0 > 100 }) ?? false {
                resultsCard
            }
        }
        .alert("Leave Pokémon Jump?", isPresented: $askLeave) {
            Button("Keep playing", role: .cancel) { engine.paused = false }
            Button("Leave") {
                engine.stop()
                // a game in progress counts as over: you keep the coins for the points so far
                if engine.phase == .playing && engine.game.score > 0 && result == nil {
                    let r = store.finishPokeJump(score: engine.game.score, jumps: engine.game.jumps)
                    done("Last game: \(engine.game.score) points, +\(r.coins + r.bonus) coins.")
                } else {
                    done(result.map { "Last game: \(engine.game.score) points, +\($0.coins + $0.bonus) coins." })
                }
            }
        } message: {
            Text(engine.phase == .playing ? "The game is paused. If you leave, you keep the coins for your points so far." : "")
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
        Group {
            switch engine.phase {
            case .loading: Text("Setting up the vine…").font(.rounded(15, .heavy)).foregroundStyle(.white)
            case .failed: Text("Couldn't load Pokémon Jump — check your connection.").font(.rounded(14, .heavy)).foregroundStyle(.orange)
            case .countdown(let n): Text("\(n)").font(.rounded(34, .black)).foregroundStyle(.yellow)
            case .playing: Text("High score \(store.state.gameCorner.highScore)").font(.rounded(14, .heavy)).foregroundStyle(Theme.inkSoft)
            case .over: Text("Caught by the vine!").font(.rounded(16, .heavy)).foregroundStyle(.orange)
            }
        }
        .frame(height: 40)
    }

    /// A round Game Boy-style button that fires the moment your finger lands.
    private func padButton(_ letter: String, size: CGFloat, tint: Color, action: @escaping () -> Void) -> some View {
        Text(letter)
            .font(.system(size: size * 0.36, weight: .black, design: .rounded))
            .foregroundStyle(.white.opacity(0.9))
            .frame(width: size, height: size)
            .background(Circle().fill(tint.opacity(0.6)))
            .glassCircle(tint: tint, interactive: true)
            .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in if v.translation == .zero { action() } })
            .accessibilityLabel(letter == "A" ? "A: jump" : "B: leave")
            .accessibilityAddTraits(.isButton)
    }

    private var resultsCard: some View {
        VStack(spacing: 10) {
            Text(result?.record == true ? "New high score!" : "Game over").font(.rounded(24, .black)).foregroundStyle(.white)
            Text("\(engine.game.score) points · \(engine.game.jumps) jumps").font(.rounded(17, .heavy)).foregroundStyle(.yellow)
            if result?.jumpRecord == true {
                Text("Most jumps yet!").font(.rounded(15, .black)).foregroundStyle(Color(hex: 0x7BD583))
            }
            Text("Best: \(store.state.gameCorner.highScore) points · \(store.state.gameCorner.bestJumps) jumps")
                .font(.rounded(13, .semibold)).foregroundStyle(.white.opacity(0.7))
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
                .buttonStyle(.plain)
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

/// A Gen 3 party icon, flicking between its two frames like in the party menu.
struct Gen3IconView: View {
    let species: Int
    @State private var frames: [CGImage] = []

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.27)) { tl in
            let i = frames.count > 1 ? Int(tl.date.timeIntervalSinceReferenceDate / 0.27) % frames.count : 0
            if i < frames.count {
                Image(decorative: frames[i], scale: 1).interpolation(.none).resizable().scaledToFit()
            } else {
                Color.clear
            }
        }
        .task { frames = await Gen3Icons.frames(species) }
    }
}

// MARK: - Prize reveal + soft resets (shiny hunting)

struct PrizeReveal: Identifiable {
    var id: String { prize.id }          // same id across soft resets: the sheet stays up and just updates
    let prize: GameCornerRules.Prize
    let mon: OwnedPokemon
}

/// What you got from the prize counter. Not shiny? Soft reset: coins back, try again — like resetting the
/// game in front of the Game Corner counter.
struct PrizeRevealView: View {
    @EnvironmentObject private var store: GameStore
    let reveal: PrizeReveal
    let next: (PrizeReveal) -> Void
    let done: (OwnedPokemon?) -> Void
    @State private var resetting = false

    private var resets: Int { store.state.gameCorner.prizeResets[reveal.prize.id] ?? 0 }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                AnimatedSprite(speciesID: reveal.mon.speciesID, shiny: reveal.mon.isShiny)
                    .frame(width: 140, height: 140)
                    .opacity(resetting ? 0 : 1)
                if reveal.mon.isShiny { ShinySparkles(start: .now, radius: 80).id(reveal.mon.id) }
            }
            .frame(height: 150)
            Text(reveal.mon.isShiny ? "It's a shiny \(reveal.mon.name)!" : reveal.mon.name)
                .font(.rounded(22, .black)).foregroundStyle(reveal.mon.isShiny ? Color(hex: 0xF5C542) : .white)
            Text("Lv. \(reveal.mon.level) · \(reveal.mon.nature.capitalized) nature")
                .font(.rounded(13, .semibold)).foregroundStyle(Theme.inkSoft)
            Text(reveal.mon.isShiny
                 ? "Found after \(store.state.gameCorner.prizeLastShinyAfter[reveal.prize.id] ?? 0) soft resets"
                 : "Soft resets this hunt: \(resets) · shiny odds 1 in \(store.state.settings.shinyOdds)")
                .font(.rounded(13, .heavy)).foregroundStyle(.white.opacity(0.8))
            HStack(spacing: 10) {
                if !reveal.mon.isShiny {
                    Button(action: softReset) {
                        Label("Soft reset", systemImage: "arrow.counterclockwise")
                            .font(.rounded(16, .heavy)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .glassCapsule(tint: Color(hex: 0xC9962A), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .disabled(resetting)
                }
                Button { done(reveal.mon) } label: {
                    Text("Keep").font(.rounded(16, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .glassCapsule(tint: reveal.mon.isShiny ? Theme.teal : nil, interactive: true)
                }
                .buttonStyle(.plain)
                .disabled(resetting)
            }
            Text(reveal.mon.isShiny ? "" : "Soft reset gives your coins back and swaps this one for a new roll.")
                .font(.rounded(11)).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.center)
        }
        .padding(22)
        .onChange(of: reveal.mon.id) { _, _ in
            withAnimation(.easeIn(duration: 0.2)) { resetting = false }
            if reveal.mon.isShiny { SoundKit.shared.play(.shiny); UINotificationFeedbackGenerator().notificationOccurred(.success) }
        }
        .onAppear {
            if reveal.mon.isShiny { SoundKit.shared.play(.shiny); UINotificationFeedbackGenerator().notificationOccurred(.success) }
        }
    }

    private func softReset() {
        SoundKit.shared.play(.select)
        withAnimation(.easeOut(duration: 0.2)) { resetting = true }
        guard store.softResetPrize(reveal.prize, mon: reveal.mon.id) else { resetting = false; return }
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            let r = store.exchangePrize(reveal.prize)
            if r.ok, let mon = r.mon { next(PrizeReveal(prize: reveal.prize, mon: mon)) } else { done(nil) }
        }
    }
}
