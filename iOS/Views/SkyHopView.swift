import SwiftUI
import CoreMotion

/// Sky Hop: your buddy bounces up a tower of Poké Ball tiles. Tilt to steer (or hold either side of the screen).
@MainActor
final class SkyHopEngine: ObservableObject {
    enum Phase: Equatable { case loading, ready, playing, over }
    @Published var phase: Phase = .loading
    @Published private(set) var tick = 0
    private(set) var game = SkyHop()
    let buddy: OwnedPokemon?
    var player: CGImage?
    var spoink: CGImage?
    var zubat: CGImage?
    var paused = false
    var touchSteer: Double?                       // −1 / 1 while a side of the screen is held
    var popups: [(text: String, x: Double, y: Double, at: Double)] = []
    var lastBounce = -1.0
    private let ticker = FrameTicker()
    private let motion = CMMotionManager()

    init(buddy: OwnedPokemon?) { self.buddy = buddy }

    func load() async {
        if let b = buddy { player = await RunnerSprites.icon(b.speciesID, shiny: b.isShiny) }
        spoink = await RunnerSprites.icon(325)
        zubat = await RunnerSprites.icon(41)
        phase = .ready
    }

    func start(viewHeight: Double) {
        game = SkyHop(viewHeight: viewHeight)
        popups = []
        if motion.isAccelerometerAvailable {
            motion.accelerometerUpdateInterval = 1 / 60
            motion.startAccelerometerUpdates()
        }
        phase = .playing
        ticker.onFrame = { [weak self] dt in self?.frame(dt) }
        ticker.start()
    }

    func stop() {
        ticker.stop()
        motion.stopAccelerometerUpdates()
    }

    func setViewHeight(_ h: Double) { game.viewHeight = h }

    private func frame(_ dt: Double) {
        guard phase == .playing, !paused else { return }
        let tilt = (motion.accelerometerData?.acceleration.x ?? 0) * 2.6
        game.steer = touchSteer ?? max(-1, min(1, tilt))
        for e in game.step(dt) {
            switch e {
            case .bounce:
                lastBounce = game.time
                UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.5)
            case .spring:
                lastBounce = game.time
                SoundKit.shared.play(.jumpBonus)
                UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                popups.append(("Boing!", game.x, game.y + 40, game.time))
            case .crumble:
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            case .stomp:
                SoundKit.shared.play(.jumpHop)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                popups.append(("Stomp!", game.x, game.y + 30, game.time))
            case .coin:
                SoundKit.shared.play(.coins)
                popups.append(("+1", game.x, game.y + 50, game.time))
            case .fall:
                SoundKit.shared.play(.jumpFail)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
        popups.removeAll { game.time - $0.at > 0.8 }
        if game.over { phase = .over; stop() }
        tick &+= 1
    }
}

struct SkyHopView: View {
    @EnvironmentObject private var store: GameStore
    let done: (String?) -> Void
    @StateObject private var engine: SkyHopEngine
    @State private var result: (coins: Int, record: Bool)?
    @State private var askLeave = false
    @State private var screen: CGSize = .zero

    init(done: @escaping (String?) -> Void) {
        self.done = done
        let s = GameStore.shared.state
        _engine = StateObject(wrappedValue: SkyHopEngine(buddy: s.buddy ?? s.party.first))
    }

    private var best: Int { store.state.gameCorner.hopBest }

    var body: some View {
        ZStack {
            BlurredLocationBackground()
            GeometryReader { geo in
                Canvas(rendersAsynchronously: false) { ctx, size in draw(ctx, size: size) }
                    .ignoresSafeArea()
                    .onAppear { screen = geo.size }
                    .onChange(of: geo.size) { _, s in screen = s }
            }
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if engine.phase == .ready { begin(); return }
                    engine.touchSteer = v.location.x < screen.width / 2 ? -1 : 1
                }
                .onEnded { _ in engine.touchSteer = nil })

            VStack {
                hud
                Spacer()
            }
            .padding(.top, 52)

            if engine.phase == .loading { ProgressView().tint(.white) }
            if engine.phase == .ready { startCard }
            if engine.phase == .over, let r = result {
                RaceResults(title: "Height \(engine.game.height)",
                            lines: [engine.game.pickups > 0 ? "\(engine.game.pickups) coin\(engine.game.pickups == 1 ? "" : "s") picked up" : "Climb higher for more coins",
                                    engine.game.stomps > 0 ? "\(engine.game.stomps) Zubat stomped" : ""].filter { !$0.isEmpty },
                            coins: r.coins, record: r.record,
                            again: { result = nil; begin() }) {
                    done("Sky Hop: height \(engine.game.height), +\(r.coins) coins.")
                }
            }
        }
        .alert("Leave Sky Hop?", isPresented: $askLeave) {
            Button("Keep climbing", role: .cancel) { engine.paused = false }
            Button("Leave") { engine.stop(); done(nil) }
        } message: { Text("You won't get any coins for this climb.") }
        .task { await engine.load() }
        .onDisappear { engine.stop() }
        .onChange(of: engine.phase) { _, p in
            if p == .over, result == nil {
                result = store.finishSkyHop(height: engine.game.height, pickups: engine.game.pickups)
            }
        }
        .statusBarHidden()
    }

    private func begin() {
        let k = max(1, screen.width / SkyHop.width)
        engine.start(viewHeight: screen.height / k)
    }

    private var hud: some View {
        HStack(spacing: 10) {
            Button {
                if engine.phase != .playing { engine.stop(); done(nil); return }
                engine.paused = true
                askLeave = true
            } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).glassCircle(interactive: true)
            }
            .buttonStyle(.plain)
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "arrow.up").font(.system(size: 13, weight: .black))
                Text("\(engine.game.height)").font(.system(size: 20, weight: .heavy, design: .rounded)).monospacedDigit()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .glassCapsule()
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "circle.circle.fill").foregroundStyle(Color(hex: 0xF5C542))
                Text("\(engine.game.pickups)").font(.rounded(15, .heavy)).foregroundStyle(.white).monospacedDigit()
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .glassCapsule()
        }
        .padding(.horizontal, 14)
    }

    private var startCard: some View {
        VStack(spacing: 10) {
            if let img = engine.player {
                Image(decorative: img, scale: 1).interpolation(.none).resizable().scaledToFit().frame(height: 64)
            }
            Text("SKY HOP").font(.rounded(30, .black)).foregroundStyle(.white).tracking(1.5)
            Text("Tilt your phone to steer · or hold a side of the screen")
                .font(.rounded(13, .semibold)).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
            HStack(spacing: 14) {
                legend("Poké Ball", 0xE8504A)
                legend("Great Ball moves", 0x3E7BE0)
                legend("Rock crumbles", 0x8D7B68)
            }
            .padding(.top, 4)
            if best > 0 {
                Text("Best \(best)").font(.rounded(14, .heavy)).foregroundStyle(.yellow)
            }
            Text("Tap to start").font(.rounded(16, .heavy)).foregroundStyle(.white)
                .padding(.horizontal, 22).padding(.vertical, 11)
                .glassCapsule(tint: Theme.teal)
                .padding(.top, 6)
        }
        .padding(22)
        .glassCard(26)
        .padding(28)
        .allowsHitTesting(false)
    }

    private func legend(_ text: String, _ hex: UInt32) -> some View {
        VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 4).fill(Color(hex: hex)).frame(width: 30, height: 9)
            Text(text).font(.rounded(10, .bold)).foregroundStyle(.white.opacity(0.7))
        }
    }

    // MARK: drawing

    private func draw(_ ctx: GraphicsContext, size: CGSize) {
        let g = engine.game
        let k = size.width / SkyHop.width                      // points per world unit
        func sx(_ x: Double) -> CGFloat { CGFloat(x) * k }
        func sy(_ y: Double) -> CGFloat { size.height - CGFloat(y - g.camera) * k }

        // sky: your surroundings fade into daytime sky, then sunset, then space
        let alt = g.camera
        let day = min(1, alt / 1_200)
        let (top, bottom) = skyColours(alt)
        ctx.drawLayer { l in
            l.opacity = day
            l.fill(Path(CGRect(origin: .zero, size: size)),
                   with: .linearGradient(Gradient(colors: [top, bottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        }
        // stars, high up
        if alt > 14_000 {
            let a = min(1, (alt - 14_000) / 6_000)
            for n in 0..<60 {
                let x = CGFloat((n * 7919) % 1000) / 1000 * size.width
                let y = (CGFloat((n * 104729) % 1000) / 1000 * size.height + CGFloat(alt * 0.05)).truncatingRemainder(dividingBy: size.height)
                let tw = 0.5 + 0.5 * sin(Double(engine.tick) * 0.05 + Double(n))
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2, height: 2)), with: .color(.white.opacity(a * tw)))
            }
        }
        // drifting clouds (slow parallax)
        for n in 0..<6 {
            let span = size.height + 200
            let y = (CGFloat(n) * span / 6 + CGFloat(alt) * k * 0.3).truncatingRemainder(dividingBy: span) - 100
            let x = (CGFloat((n * 97) % 360) / 360 * size.width + CGFloat(engine.tick) * 0.15 * CGFloat(n % 2 == 0 ? 1 : -1))
                .truncatingRemainder(dividingBy: size.width + 140) - 70
            drawCloud(ctx, at: CGPoint(x: x < -70 ? x + size.width + 140 : x, y: y), scale: 1.2, opacity: 0.18 * day)
        }
        // your best height
        if best > 0 {
            let y = sy(Double(best) * 10)
            if y > -10 && y < size.height {
                var line = Path(); line.move(to: CGPoint(x: 0, y: y)); line.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(line, with: .color(.yellow.opacity(0.7)), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                ctx.draw(Text("BEST \(best)").font(.rounded(10, .black)).foregroundColor(.yellow),
                         at: CGPoint(x: size.width - 8, y: y - 8), anchor: .trailing)
            }
        }

        // tiles
        for t in g.tiles {
            let c = CGPoint(x: sx(t.x), y: sy(t.y))
            guard c.y > -40, c.y < size.height + 40 else { continue }
            let w = CGFloat(SkyHop.tileW) * k, h = CGFloat(SkyHop.tileH) * k
            if let at = t.brokeAt {
                let a = g.time - at
                guard a < 0.6 else { continue }
                if t.kind == .crumble {
                    for side in [-1.0, 1.0] {
                        var cc = ctx
                        cc.translateBy(x: c.x + CGFloat(side) * w * 0.25, y: c.y + CGFloat(a * a) * 600 * k)
                        cc.rotate(by: .degrees(side * a * 160))
                        cc.opacity = 1 - a / 0.6
                        drawRock(cc, CGRect(x: -w / 4, y: -h / 2, width: w / 2, height: h))
                    }
                } else {
                    drawCloud(ctx, at: c, scale: k * (1 + CGFloat(a)), opacity: 1 - a / 0.6)
                }
                continue
            }
            let r = CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
            switch t.kind {
            case .ball: drawBallTile(ctx, r, top: Color(hex: 0xE8504A), stripes: false)
            case .great: drawBallTile(ctx, r, top: Color(hex: 0x3E7BE0), stripes: true)
            case .crumble: drawRock(ctx, r)
            case .cloud: drawCloud(ctx, at: c, scale: k, opacity: 0.95)
            }
            if t.spring, let img = engine.spoink {
                let squash = g.time - engine.lastBounce < 0.15 && abs(g.x - t.x) < 40 && abs(g.y - t.y - 9) < 60
                ctx.draw(Image(decorative: img, scale: 1).interpolation(.none),
                         in: spriteRect(img, height: (squash ? 26 : 34) * k, midX: c.x, bottom: r.minY + 4 * k))
            }
        }

        // coins
        for coin in g.coins where !coin.taken {
            let c = CGPoint(x: sx(coin.x), y: sy(coin.y))
            guard c.y > -20, c.y < size.height + 20 else { continue }
            let spin = abs(cos(g.time * 3 + Double(coin.id)))
            let w = 18 * k * CGFloat(max(0.25, spin)), h = 18 * k
            let rr = CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
            ctx.fill(Path(ellipseIn: rr), with: .color(Color(hex: 0xF5C542)))
            ctx.stroke(Path(ellipseIn: rr.insetBy(dx: 2 * k * CGFloat(spin), dy: 2 * k)), with: .color(Color(hex: 0xC8922A)), lineWidth: 1.5)
            ctx.fill(Path(ellipseIn: CGRect(x: rr.minX + w * 0.25, y: rr.minY + h * 0.2, width: w * 0.2, height: h * 0.2)), with: .color(.white.opacity(0.8)))
        }

        // Zubats
        for f in g.foes where !f.stomped {
            let c = CGPoint(x: sx(f.x), y: sy(f.y) + CGFloat(sin(g.time * 8 + Double(f.id))) * 4)
            guard c.y > -40, c.y < size.height + 40, let img = engine.zubat else { continue }
            var cc = ctx
            cc.translateBy(x: c.x, y: c.y)
            if f.vx > 0 { cc.scaleBy(x: -1, y: 1) }
            cc.draw(Image(decorative: img, scale: 1).interpolation(.none), in: spriteRect(img, height: 44 * k, midX: 0, bottom: 22 * k))
        }

        // the buddy (drawn on both sides when it's wrapping round the edge)
        if engine.phase != .ready, let img = engine.player {
            let feetY = sy(g.y)
            let px = sx(g.x)
            let rect = spriteRect(img, height: 58 * k, midX: 0, bottom: 4 * k)
            for wrap in [-size.width, 0, size.width] {
                let x = px + wrap
                guard x > -60, x < size.width + 60 else { continue }
                var cc = ctx
                cc.translateBy(x: x, y: feetY)
                cc.rotate(by: .degrees(max(-12, min(12, g.vx / 30))))
                if g.facingRight { cc.scaleBy(x: -1, y: 1) }   // icons face left
                cc.draw(Image(decorative: img, scale: 1).interpolation(.none), in: rect)
            }
        }

        for p in engine.popups {
            let a = (g.time - p.at) / 0.8
            ctx.drawLayer { l in
                l.opacity = 1 - a
                l.draw(Text(p.text).font(.rounded(18, .black)).foregroundColor(.white),
                       at: CGPoint(x: sx(p.x), y: sy(p.y) - CGFloat(a) * 30))
            }
        }
    }

    private func skyColours(_ alt: Double) -> (Color, Color) {
        func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> Color {
            let t = min(1, max(0, t))
            func ch(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xFF) / 255 }
            return Color(red: ch(a, 16) + (ch(b, 16) - ch(a, 16)) * t,
                         green: ch(a, 8) + (ch(b, 8) - ch(a, 8)) * t,
                         blue: ch(a, 0) + (ch(b, 0) - ch(a, 0)) * t)
        }
        if alt < 8_000 { let t = alt / 8_000; return (mix(0x5DB4F0, 0x3E7BE0, t), mix(0xBFE6FA, 0x8CC8F2, t)) }
        if alt < 16_000 { let t = (alt - 8_000) / 8_000; return (mix(0x3E7BE0, 0x4A3B8C, t), mix(0x8CC8F2, 0xF29E6B, t)) }
        let t = (alt - 16_000) / 8_000
        return (mix(0x4A3B8C, 0x0A0C24, t), mix(0xF29E6B, 0x1B1F4A, t))
    }

    /// A Poké Ball–style tile: coloured top, white bottom, black band and button.
    private func drawBallTile(_ ctx: GraphicsContext, _ r: CGRect, top: Color, stripes: Bool) {
        let shape = Path(roundedRect: r, cornerRadius: r.height / 2)
        ctx.fill(Path(roundedRect: r.offsetBy(dx: 0, dy: 3), cornerRadius: r.height / 2), with: .color(.black.opacity(0.2)))
        ctx.fill(shape, with: .color(.white))
        var c = ctx
        c.clip(to: shape)
        c.fill(Path(CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height / 2)), with: .color(top))
        if stripes {
            for dx in [-0.28, 0.28] as [CGFloat] {
                c.fill(Path(CGRect(x: r.midX + r.width * dx - 3, y: r.minY, width: 6, height: r.height / 2 - 1)),
                       with: .color(Color(hex: 0xE8504A)))
            }
        }
        c.fill(Path(CGRect(x: r.minX, y: r.midY - 1.5, width: r.width, height: 3)), with: .color(Color(hex: 0x1E1E24)))
        c.fill(Path(roundedRect: CGRect(x: r.minX + 4, y: r.minY + 2, width: r.width * 0.4, height: 3), cornerRadius: 1.5),
               with: .color(.white.opacity(0.45)))
        let b = r.height * 0.62
        let btn = CGRect(x: r.midX - b / 2, y: r.midY - b / 2, width: b, height: b)
        ctx.fill(Path(ellipseIn: btn), with: .color(Color(hex: 0x1E1E24)))
        ctx.fill(Path(ellipseIn: btn.insetBy(dx: b * 0.22, dy: b * 0.22)), with: .color(.white))
        ctx.stroke(shape, with: .color(Color(hex: 0x1E1E24)), lineWidth: 1.5)
    }

    private func drawRock(_ ctx: GraphicsContext, _ r: CGRect) {
        let shape = Path(roundedRect: r, cornerRadius: 6)
        ctx.fill(shape, with: .linearGradient(Gradient(colors: [Color(hex: 0xA8957E), Color(hex: 0x6F5F4E)]),
                                              startPoint: CGPoint(x: r.midX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.maxY)))
        var crack = Path()
        crack.move(to: CGPoint(x: r.midX - 3, y: r.minY))
        crack.addLine(to: CGPoint(x: r.midX + 2, y: r.midY - 1))
        crack.addLine(to: CGPoint(x: r.midX - 2, y: r.midY + 2))
        crack.addLine(to: CGPoint(x: r.midX + 3, y: r.maxY))
        ctx.stroke(crack, with: .color(.black.opacity(0.45)), lineWidth: 1.5)
        ctx.stroke(shape, with: .color(.black.opacity(0.3)), lineWidth: 1)
    }

    private func drawCloud(_ ctx: GraphicsContext, at c: CGPoint, scale k: CGFloat, opacity: Double) {
        guard opacity > 0 else { return }
        ctx.drawLayer { l in
            l.opacity = opacity
            for (dx, dy, r) in [(-20.0, 2.0, 11.0), (0, -4, 14), (20, 2, 11), (-8, 6, 10), (10, 6, 10)] as [(CGFloat, CGFloat, CGFloat)] {
                l.fill(Path(ellipseIn: CGRect(x: c.x + dx * k - r * k, y: c.y + dy * k - r * k, width: 2 * r * k, height: 2 * r * k)),
                       with: .color(.white))
            }
        }
    }
}
EOF
