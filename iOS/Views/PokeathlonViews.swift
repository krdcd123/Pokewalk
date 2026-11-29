import SwiftUI
import MapKit
import QuartzCore
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Shared bits for the Game Corner's games

/// 60 Hz frame callback (CADisplayLink), reporting elapsed seconds.
@MainActor
final class FrameTicker: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    var onFrame: ((Double) -> Void)?

    func start() {
        stop()
        let l = CADisplayLink(target: self, selector: #selector(step))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        l.add(to: .main, forMode: .common)
        link = l
        last = CACurrentMediaTime()
    }

    func stop() { link?.invalidate(); link = nil }

    @objc private func step(_ l: CADisplayLink) {
        let dt = min(0.05, l.timestamp - last)
        last = l.timestamp
        onFrame?(dt)
    }
}

/// A still, blurred picture of the map where you are — made once (MapKit snapshot + blur) so it costs nothing
/// while a game redraws 60 times a second on top of it.
@MainActor
final class LocationSnapshotBackdrop {
    static let shared = LocationSnapshotBackdrop()
    private(set) var image: UIImage?
    private var madeAt: CLLocation?

    func get() async -> UIImage? {
        guard let loc = LocationTracker.shared.currentLocation() else { return image }
        if let image, let m = madeAt, m.distance(from: loc) < 250 { return image }
        let o = MKMapSnapshotter.Options()
        o.camera = MKMapCamera(lookingAtCenter: loc.coordinate, fromDistance: 350, pitch: 50, heading: 0)
        o.size = CGSize(width: 390, height: 844)
        o.scale = 1
        let cfg = MKStandardMapConfiguration(elevationStyle: .realistic)
        cfg.pointOfInterestFilter = .excludingAll
        o.preferredConfiguration = cfg
        o.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        guard let snap = try? await MKMapSnapshotter(options: o).start() else { return image }
        let blurred = await Task.detached(priority: .userInitiated) { Self.blur(snap.image) }.value
        image = blurred ?? snap.image
        madeAt = loc
        return image
    }

    nonisolated private static func blur(_ img: UIImage) -> UIImage? {
        guard let ci = CIImage(image: img) else { return nil }
        let f = CIFilter.gaussianBlur()
        f.inputImage = ci.clampedToExtent()
        f.radius = 14
        let ctx = CIContext()
        guard let out = f.outputImage, let cg = ctx.createCGImage(out, from: ci.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Full-screen background: your surroundings, blurred and darkened (the app gradient until it's ready).
struct BlurredLocationBackground: View {
    @State private var img: UIImage? = LocationSnapshotBackdrop.shared.image

    var body: some View {
        ZStack {
            AppBackground()
            if let img {
                Color.clear.overlay { Image(uiImage: img).resizable().scaledToFill() }
                    .clipped()
                    .transition(.opacity)
            }
            LinearGradient(colors: [.black.opacity(0.45), .black.opacity(0.2), .black.opacity(0.55)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .task {
            let i = await LocationSnapshotBackdrop.shared.get()
            withAnimation(.easeInOut(duration: 0.4)) { img = i }
        }
    }
}

/// Box icons for the runners (downloaded once, shared with the watch's).
@MainActor
enum RunnerSprites {
    private static var cache: [String: CGImage] = [:]
    static func icon(_ id: Int, shiny: Bool = false) async -> CGImage? {
        let k = "\(id)\(shiny ? "s" : "")"
        if let c = cache[k] { return c }
        guard let url = await SharedStore.fetchIcon(id, shiny: shiny),
              let img = UIImage(contentsOfFile: url.path)?.cgImage else { return nil }
        cache[k] = img
        return img
    }
}

/// Where to draw a sprite so it keeps its own proportions: `height` tall, centred on `midX`, standing on `bottom`.
func spriteRect(_ img: CGImage, height: CGFloat, midX: CGFloat, bottom: CGFloat) -> CGRect {
    let w = height * CGFloat(img.width) / CGFloat(max(1, img.height))
    return CGRect(x: midX - w / 2, y: bottom - height, width: w, height: height)
}

/// The "3, 2, 1, GO!" before a race.
struct RaceCountdown: View {
    let value: Int
    var body: some View {
        Text(value > 0 ? "\(value)" : "GO!")
            .font(.rounded(value > 0 ? 80 : 64, .black)).foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 8)
            .id(value)
            .transition(.scale.combined(with: .opacity))
    }
}

/// Results card shared by the races.
struct RaceResults: View {
    let title: String
    let lines: [String]
    let coins: Int
    let record: Bool
    var again: (() -> Void)? = nil
    let done: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.rounded(26, .black)).foregroundStyle(.white)
            ForEach(lines, id: \.self) { Text($0).font(.rounded(15, .heavy)).foregroundStyle(.white.opacity(0.85)) }
            if record { Text("New record!").font(.rounded(16, .black)).foregroundStyle(.yellow) }
            Label("+\(coins) coins", systemImage: "circle.circle.fill")
                .font(.rounded(17, .heavy)).foregroundStyle(Color(hex: 0xF5C542))
            HStack(spacing: 10) {
                if let again {
                    Button(action: again) {
                        Text("Play again").font(.rounded(16, .heavy)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .glassCapsule(tint: Theme.teal, interactive: true)
                    }
                    .buttonStyle(.plain)
                }
                Button(action: done) {
                    Text("Done").font(.rounded(16, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12).glassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 6)
        }
        .padding(22)
        .glassCard(26)
        .padding(30)
    }
}

/// The team taking part: buddy first, then the rest of the party (up to three).
@MainActor
func athleteTeam(_ s: GameState) -> [OwnedPokemon] {
    guard let buddy = s.buddy ?? s.party.first else { return [] }
    return [buddy] + s.party.filter { $0.id != buddy.id }.prefix(2)
}

// MARK: - Hurdle Dash

@MainActor
final class HurdleDashEngine: ObservableObject {
    enum Phase: Equatable { case loading, countdown(Int), racing, finished }
    @Published var phase: Phase = .loading
    @Published private(set) var tick = 0
    private(set) var race: HurdleDash
    let team: [OwnedPokemon]
    private var sprites: [String: CGImage] = [:]
    var flash: [Int: (text: String, at: Double)] = [:]
    var paused = false
    private let ticker = FrameTicker()
    private var countdown = 0.0
    private var lingering = 0.0

    init(team: [OwnedPokemon]) {
        self.team = team
        race = HurdleDash(player: team.map(\.speciesID))
    }

    private func key(_ i: Int) -> String {
        let r = race.runners[i]
        let shiny = r.team == 0 && i < team.count && team[i].isShiny
        return "\(r.species)\(shiny ? "s" : "")"
    }

    func load() async {
        for i in race.runners.indices {
            let r = race.runners[i]
            let shiny = r.team == 0 && i < team.count && team[i].isShiny
            if let img = await RunnerSprites.icon(r.species, shiny: shiny) { sprites[key(i)] = img }
        }
        countdown = 3.4
        phase = .countdown(3)
        ticker.onFrame = { [weak self] dt in self?.frame(dt) }
        ticker.start()
    }

    func sprite(_ i: Int) -> CGImage? { sprites[key(i)] }
    func name(_ i: Int) -> String { i < team.count ? team[i].name : "" }
    func stop() { ticker.stop() }

    func tap(lane: Int) {
        guard phase == .racing, !paused else { return }
        let ids = race.yours
        guard lane < ids.count, let e = race.tap(ids[lane]) else { return }
        switch e {
        case .jump: SoundKit.shared.play(.jumpHop)
        case .save(let i):
            flash[i] = ("Saved!", race.time)
            SoundKit.shared.play(.select)
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        default: break
        }
    }

    private func frame(_ dt: Double) {
        if paused { return }
        switch phase {
        case .countdown:
            countdown -= dt
            let n = Int(ceil(countdown - 0.4))
            if countdown <= 0.4 { phase = .racing; SoundKit.shared.play(.jumpBonus) }
            else if phase != .countdown(n) { phase = .countdown(n); SoundKit.shared.play(.select) }
        case .racing:
            for e in race.step(dt) {
                switch e {
                case .clear(let i, let combo) where race.runners[i].team == 0:
                    if combo == HurdleDash.maxCombo { flash[i] = ("Top speed!", race.time) }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                case .crash(let i) where race.runners[i].team == 0:
                    flash[i] = ("Crash!", race.time)
                    SoundKit.shared.play(.jumpFail)
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                case .finish(let i) where race.runners[i].team == 0:
                    flash[i] = ("Finish!", race.time)
                    SoundKit.shared.play(.jumpBonus)
                default: break
                }
            }
            if race.playerDone {
                lingering += dt
                if lingering > 1.2 { phase = .finished; ticker.stop() }
            }
        default: break
        }
        tick &+= 1
    }
}

struct HurdleDashView: View {
    @EnvironmentObject private var store: GameStore
    let done: (String?) -> Void
    @StateObject private var engine: HurdleDashEngine
    @State private var result: (coins: Int, record: Bool)?
    @State private var askLeave = false

    init(done: @escaping (String?) -> Void) {
        self.done = done
        _engine = StateObject(wrappedValue: HurdleDashEngine(team: athleteTeam(GameStore.shared.state)))
    }

    var body: some View {
        ZStack {
            BlurredLocationBackground()
            VStack(spacing: 10) {
                header
                standings
                VStack(spacing: 8) {
                    ForEach(Array(engine.race.yours.enumerated()), id: \.offset) { lane, i in
                        laneView(lane: lane, runner: i)
                    }
                }
                .padding(.horizontal, 12)
                Text("Tap a lane to jump · tap the moment it hits a hurdle to save it")
                    .font(.rounded(11, .bold)).foregroundStyle(.white.opacity(0.6))
                Spacer(minLength: 0)
            }
            .padding(.top, 52)

            if case .countdown(let n) = engine.phase { RaceCountdown(value: n) }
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
        .task { await engine.load() }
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

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                if engine.phase == .finished { done(nil); return }
                engine.paused = true
                askLeave = true
            } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).glassCircle(interactive: true)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 0) {
                Text("HURDLE DASH").font(.rounded(19, .black)).foregroundStyle(.white).tracking(1)
                Text("Pokéathlon · Speed course").font(.rounded(11, .bold)).foregroundStyle(.white.opacity(0.65))
            }
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "stopwatch.fill").font(.system(size: 13, weight: .bold))
                Text(String(format: "%05.2f", engine.race.time)).font(.system(size: 16, weight: .heavy, design: .monospaced))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .glassCapsule()
        }
        .padding(.horizontal, 14)
    }

    /// Every team along the course, in race order, like the DS's top screen.
    private var standings: some View {
        let race = engine.race
        let order = (0..<4).sorted { a, b in
            let pa = race.members(a).reduce(0.0) { $0 + race.runners[$1].x }
            let pb = race.members(b).reduce(0.0) { $0 + race.runners[$1].x }
            return pa > pb
        }
        return VStack(spacing: 5) {
            ForEach(Array(order.enumerated()), id: \.element) { pos, t in
                HStack(spacing: 8) {
                    Text("\(pos + 1)").font(.rounded(13, .black)).foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color(hex: AthleteTeams.colours[t])))
                    Text(t == 0 ? "You" : AthleteTeams.names[t].replacingOccurrences(of: " team", with: ""))
                        .font(.rounded(12, .heavy)).foregroundStyle(.white)
                        .frame(width: 48, alignment: .leading)
                    Canvas { ctx, size in drawStandingRow(ctx, size: size, team: t) }
                        .frame(height: 26)
                }
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(t == 0 ? Color.white.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(8)
        .glassCard(20)
        .padding(.horizontal, 12)
        .animation(.spring(duration: 0.35), value: order)
    }

    private func drawStandingRow(_ ctx: GraphicsContext, size: CGSize, team t: Int) {
        let race = engine.race
        let y = size.height - 5
        let left: CGFloat = 8, right = size.width - 8
        ctx.fill(Path(roundedRect: CGRect(x: left, y: y - 2, width: right - left, height: 4), cornerRadius: 2),
                 with: .color(.white.opacity(0.18)))
        for h in HurdleDash.hurdles {
            let x = left + (right - left) * h / HurdleDash.length
            ctx.fill(Path(CGRect(x: x - 0.75, y: y - 5, width: 1.5, height: 7)), with: .color(.white.opacity(0.35)))
        }
        ctx.fill(Path(CGRect(x: right - 1, y: y - 8, width: 2, height: 10)), with: .color(.white))
        let col = Color(hex: AthleteTeams.colours[t])
        for i in race.members(t) {
            let r = race.runners[i]
            let x = left + (right - left) * r.x / HurdleDash.length
            let lift = CGFloat(r.height) * 5
            if let img = engine.sprite(i) {
                var c = ctx
                c.translateBy(x: x, y: 0)
                c.scaleBy(x: -1, y: 1)
                c.draw(Image(decorative: img, scale: 1).interpolation(.none),
                       in: spriteRect(img, height: 24, midX: 0, bottom: y + 2 - lift))
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: x - 4, y: y - 6, width: 8, height: 8)), with: .color(col))
            }
        }
    }

    private func laneView(lane: Int, runner i: Int) -> some View {
        Canvas(rendersAsynchronously: false) { ctx, size in drawLane(ctx, size: size, runner: i) }
            .frame(maxWidth: .infinity)
            .frame(height: 122)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .overlay(alignment: .topLeading) { laneHUD(lane: lane, runner: i) }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                if v.translation == .zero { engine.tap(lane: lane) }
            })
    }

    private func laneHUD(lane: Int, runner i: Int) -> some View {
        let r = engine.race.runners[i]
        return HStack(spacing: 8) {
            Text(engine.name(lane)).font(.rounded(12, .heavy)).foregroundStyle(.white)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(.black.opacity(0.35)))
            HStack(spacing: 3) {
                ForEach(0..<HurdleDash.maxCombo, id: \.self) { k in
                    Capsule().fill(k < r.combo ? (r.combo == HurdleDash.maxCombo ? Color(hex: 0xFF3B30) : Color(hex: 0xF5C542)) : .white.opacity(0.25))
                        .frame(width: 10, height: 5)
                }
            }
            .padding(.horizontal, 7).padding(.vertical, 6)
            .background(Capsule().fill(.black.opacity(0.35)))
            Spacer()
            Text(r.finish.map { String(format: "%.2f s", $0) } ?? String(format: "%.0f m", max(0, HurdleDash.length - r.x)))
                .font(.system(size: 12, weight: .heavy, design: .monospaced)).foregroundStyle(.white)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(r.finish != nil ? Color(hex: 0x4CB86A).opacity(0.8) : .black.opacity(0.35)))
        }
        .padding(8)
        .allowsHitTesting(false)
    }

    /// One of your lanes: sky, hills and stands scrolling at different speeds behind the track, the runner kept
    /// at 28% across while the course moves past.
    private func drawLane(_ ctx: GraphicsContext, size: CGSize, runner i: Int) {
        let race = engine.race
        let r = race.runners[i]
        let ppm: CGFloat = 22                                  // points per metre
        let camX = CGFloat(r.x) * ppm - size.width * 0.28
        let ground = size.height - 24
        let t = engine.tick

        // sky
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [Color(hex: 0x6FC3F2), Color(hex: 0xBFE6FA)]),
                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: ground)))
        // far hills (slow parallax)
        var hills = Path()
        hills.move(to: CGPoint(x: 0, y: ground))
        let hx = camX * 0.15
        for x in stride(from: CGFloat(0), through: size.width, by: 6) {
            let wx = (x + hx) / 70
            hills.addLine(to: CGPoint(x: x, y: ground - 46 - 12 * sin(wx) - 6 * sin(wx * 2.3 + 1)))
        }
        hills.addLine(to: CGPoint(x: size.width, y: ground)); hills.closeSubpath()
        ctx.fill(hills, with: .color(Color(hex: 0x7CC47F)))
        // grandstand with a crowd (medium parallax)
        let standTop = ground - 36
        ctx.fill(Path(CGRect(x: 0, y: standTop, width: size.width, height: 22)), with: .color(Color(hex: 0x3C4A6B)))
        let sx = camX * 0.45
        let crowd: [Color] = [Color(hex: 0xE8504A), Color(hex: 0xF5C542), .white, Color(hex: 0x3E7BE0), Color(hex: 0x4CB86A)]
        var cx = -(sx.truncatingRemainder(dividingBy: 9)) - 9
        var seed = Int((sx / 9).rounded(.down))
        while cx < size.width + 9 {
            let col = crowd[abs(seed &* 7919) % crowd.count]
            let jump: CGFloat = (abs(seed) + t / 8) % 5 == 0 ? -2 : 0
            ctx.fill(Path(ellipseIn: CGRect(x: cx, y: standTop + 4 + CGFloat(abs(seed) % 2) * 7 + jump, width: 6, height: 6)), with: .color(col.opacity(0.9)))
            cx += 9; seed += 1
        }
        ctx.fill(Path(CGRect(x: 0, y: ground - 14, width: size.width, height: 14)), with: .color(Color(hex: 0x2F7D3B)))

        // track
        ctx.fill(Path(CGRect(x: 0, y: ground - 4, width: size.width, height: size.height - ground + 4)),
                 with: .linearGradient(Gradient(colors: [Color(hex: 0xD06B47), Color(hex: 0xA94C33)]),
                                       startPoint: CGPoint(x: 0, y: ground - 4), endPoint: CGPoint(x: 0, y: size.height)))
        ctx.fill(Path(CGRect(x: 0, y: ground - 4, width: size.width, height: 2)), with: .color(.white.opacity(0.85)))
        ctx.fill(Path(CGRect(x: 0, y: size.height - 3, width: size.width, height: 2)), with: .color(.white.opacity(0.5)))
        // 10 m markers
        var m = floor(camX / ppm / 10) * 10
        while m * ppm - camX < size.width + 20 {
            let x = m * ppm - camX
            if m > 0 && m < HurdleDash.length {
                ctx.draw(Text("\(Int(m))").font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundColor(.white.opacity(0.55)),
                         at: CGPoint(x: x, y: ground + 11))
            }
            m += 10
        }
        // start / finish lines
        for line in [0.0, HurdleDash.length] {
            let fx = CGFloat(line) * ppm - camX
            guard fx > -12, fx < size.width + 12 else { continue }
            for k in 0..<4 {
                for j in 0..<2 {
                    ctx.fill(Path(CGRect(x: fx + CGFloat(j) * 5, y: ground - 4 + CGFloat(k) * 6, width: 5, height: 6)),
                             with: .color((k + j) % 2 == 0 ? .white : .black))
                }
            }
        }

        // hurdles: two posts and a striped bar
        for (n, h) in HurdleDash.hurdles.enumerated() {
            let x = CGFloat(h) * ppm - camX
            guard x > -40, x < size.width + 40 else { continue }
            if r.broken.contains(n) {
                var c = ctx
                c.translateBy(x: x + 10, y: ground - 4)
                c.rotate(by: .degrees(-78))
                drawHurdle(c, height: 30)
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: x - 16, y: ground - 6, width: 32, height: 6)), with: .color(.black.opacity(0.18)))
                var c = ctx
                c.translateBy(x: x, y: ground - 4)
                drawHurdle(c, height: 30)
            }
        }

        // the runner
        let px = size.width * 0.28
        let lift = CGFloat(r.height) * 48
        let running = !r.inAir && r.v > 0.5 && r.stun <= 0 && r.finish == nil
        let bob: CGFloat = running && (t / 4) % 2 == 0 ? -2 : 0
        // dust puffs behind the feet
        if running {
            for k in 0..<3 {
                let age = CGFloat((t + k * 5) % 15) / 15
                ctx.fill(Path(ellipseIn: CGRect(x: px - 16 - age * 22, y: ground - 8 - age * 6, width: 6 + age * 6, height: 6 + age * 6)),
                         with: .color(.white.opacity(0.35 * (1 - age))))
            }
        }
        // speed lines at top speed
        if r.combo == HurdleDash.maxCombo && r.finish == nil {
            for k in 0..<4 {
                let yy = ground - 40 + CGFloat(k) * 9
                let off = CGFloat((t * 9 + k * 37) % 120)
                ctx.fill(Path(roundedRect: CGRect(x: px - 40 - off * 0.6, y: yy, width: 24, height: 2), cornerRadius: 1),
                         with: .color(.white.opacity(0.6)))
            }
        }
        let shadowW = max(12, 34 - lift * 0.35)
        ctx.fill(Path(ellipseIn: CGRect(x: px - shadowW / 2, y: ground - 7, width: shadowW, height: 7)), with: .color(.black.opacity(0.28)))
        if let img = engine.sprite(i) {
            var c = ctx
            c.translateBy(x: px, y: ground - 2 - lift + bob)
            if r.stun > 0 { c.rotate(by: .degrees(sin(Double(t) * 0.6) * 14)) }
            else if r.inAir { c.rotate(by: .degrees(-8)) }
            c.scaleBy(x: -1, y: 1)                              // icons face left; run to the right
            c.draw(Image(decorative: img, scale: 1).interpolation(.none), in: spriteRect(img, height: 56, midX: 0, bottom: 0))
        }
        if r.stun > 0 {
            for k in 0..<3 {
                let a = Double(t) * 0.15 + Double(k) * 2.1
                ctx.draw(Text("★").font(.system(size: 11, weight: .black)).foregroundColor(Color(hex: 0xF5C542)),
                         at: CGPoint(x: px + CGFloat(cos(a)) * 16, y: ground - 58 + CGFloat(sin(a)) * 5))
            }
        }
        if r.contact > 0 {
            let f = CGFloat(r.contact / HurdleDash.saveWindow)
            ctx.stroke(Path(ellipseIn: CGRect(x: px - 20, y: ground - 92, width: 40, height: 40)).trimmedPath(from: 0, to: f),
                       with: .color(.yellow), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            ctx.draw(Text("TAP!").font(.rounded(13, .black)).foregroundColor(.yellow), at: CGPoint(x: px, y: ground - 72))
        }
        if let fl = engine.flash[i], race.time - fl.at < 0.9 {
            let a = (race.time - fl.at) / 0.9
            ctx.drawLayer { l in
                l.opacity = 1 - a
                l.draw(Text(fl.text).font(.rounded(20, .black)).foregroundColor(.white),
                       at: CGPoint(x: size.width * 0.64, y: size.height * 0.46 - CGFloat(a) * 14))
            }
        }
    }

    private func drawHurdle(_ c: GraphicsContext, height h: CGFloat) {
        for dx in [-12.0, 12.0] as [CGFloat] {
            c.fill(Path(roundedRect: CGRect(x: dx - 1.5, y: -h, width: 3, height: h), cornerRadius: 1), with: .color(Color(hex: 0xE9EEF4)))
            c.fill(Path(roundedRect: CGRect(x: dx - 4, y: -2, width: 8, height: 3), cornerRadius: 1), with: .color(Color(hex: 0x9AA6B5)))
        }
        let bar = CGRect(x: -15, y: -h - 2, width: 30, height: 8)
        c.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(.white))
        for k in 0..<3 {
            c.fill(Path(CGRect(x: bar.minX + 3 + CGFloat(k) * 10, y: bar.minY, width: 5, height: bar.height)), with: .color(Color(hex: 0xE8504A)))
        }
        c.stroke(Path(roundedRect: bar, cornerRadius: 2), with: .color(.black.opacity(0.25)), lineWidth: 0.5)
    }
}
