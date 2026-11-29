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
    let done: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.rounded(26, .black)).foregroundStyle(.white)
            ForEach(lines, id: \.self) { Text($0).font(.rounded(15, .heavy)).foregroundStyle(.white.opacity(0.85)) }
            if record { Text("New record!").font(.rounded(16, .black)).foregroundStyle(.yellow) }
            Label("+\(coins) coins", systemImage: "circle.circle.fill")
                .font(.rounded(17, .heavy)).foregroundStyle(Color(hex: 0xF5C542))
            Button(action: done) {
                Text("Done").font(.rounded(16, .heavy)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12).glassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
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
    let shinies: [Bool]
    var sprites: [Int: CGImage] = [:]           // species → icon
    var flash: [Int: (text: String, at: Double)] = [:]
    var paused = false
    private let ticker = FrameTicker()
    private var countdown = 0.0
    private var lingering = 0.0

    init(team: [OwnedPokemon]) {
        race = HurdleDash(player: team.map(\.speciesID))
        shinies = team.map(\.isShiny)
    }

    func load() async {
        for (n, r) in race.runners.enumerated() {
            let shiny = r.team == 0 && n < shinies.count && shinies[n]
            if let img = await RunnerSprites.icon(r.species, shiny: shiny) { sprites[r.species * 2 + (shiny ? 1 : 0)] = img }
        }
        countdown = 3.4
        phase = .countdown(3)
        ticker.onFrame = { [weak self] dt in self?.frame(dt) }
        ticker.start()
    }

    func sprite(_ i: Int) -> CGImage? {
        let r = race.runners[i]
        let shiny = r.team == 0 && i < shinies.count && shinies[i]
        return sprites[r.species * 2 + (shiny ? 1 : 0)]
    }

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
                    if combo == HurdleDash.maxCombo { flash[i] = ("MAX SPEED!", race.time) }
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
            VStack(spacing: 12) {
                header
                standings
                // your three lanes: tap a lane to make that Pokémon jump
                VStack(spacing: 8) {
                    ForEach(Array(engine.race.yours.enumerated()), id: \.offset) { lane, i in
                        Canvas(rendersAsynchronously: false) { ctx, size in drawLane(ctx, size: size, runner: i) }
                            .frame(maxWidth: .infinity)
                            .frame(height: 118)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                                if v.translation == .zero { engine.tap(lane: lane) }
                            })
                    }
                }
                .padding(.horizontal, 12)
                Text("Tap a Pokémon's lane to jump the next hurdle. Tap one the moment it hits a hurdle to save it.")
                    .font(.rounded(12, .semibold)).foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center).padding(.horizontal, 24)
                Spacer(minLength: 0)
            }
            .padding(.top, 54)

            if case .countdown(let n) = engine.phase { RaceCountdown(value: n) }
            if engine.phase == .loading { ProgressView().tint(.white) }
            if engine.phase == .finished, let r = result {
                let place = engine.race.place()
                RaceResults(title: ["1st place!", "2nd place", "3rd place", "4th place"][place - 1],
                            lines: [String(format: "Team time %.2f s", engine.race.teamTimes()[0]),
                                    engine.race.yourCrashes == 0 ? "No crashes! +20 coins" : "\(engine.race.yourCrashes) crash\(engine.race.yourCrashes == 1 ? "" : "es")"],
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
        HStack {
            Button {
                if engine.phase == .finished { done(nil); return }
                engine.paused = true
                askLeave = true
            } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).glassCircle(interactive: true)
            }
            .buttonStyle(.plain)
            Spacer()
            Text("Hurdle Dash").font(.rounded(20, .black)).foregroundStyle(.white)
            Spacer()
            Text(String(format: "%.1f s", engine.race.time)).font(.system(size: 16, weight: .heavy, design: .monospaced))
                .foregroundStyle(.white).frame(width: 70, alignment: .trailing)
        }
        .padding(.horizontal, 16)
    }

    /// Like the DS's top screen: every team's three Pokémon along the course.
    private var standings: some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            let race = engine.race
            let rowH = size.height / 4
            for t in 0..<4 {
                let y = rowH * (CGFloat(t) + 0.5)
                let left: CGFloat = 70, right = size.width - 14
                ctx.fill(Path(roundedRect: CGRect(x: left, y: y - 2, width: right - left, height: 4), cornerRadius: 2),
                         with: .color(.white.opacity(0.18)))
                for h in HurdleDash.hurdles {
                    let x = left + (right - left) * h / HurdleDash.length
                    ctx.fill(Path(CGRect(x: x - 0.5, y: y - 5, width: 1, height: 10)), with: .color(.white.opacity(0.25)))
                }
                ctx.draw(Text(t == 0 ? "You" : AthleteTeams.names[t].replacingOccurrences(of: " team", with: ""))
                            .font(.rounded(11, .heavy)).foregroundColor(Color(hex: AthleteTeams.colours[t])),
                         at: CGPoint(x: 8, y: y), anchor: .leading)
                for i in race.members(t) {
                    let x = left + (right - left) * race.runners[i].x / HurdleDash.length
                    if let img = engine.sprite(i) {
                        ctx.draw(Image(decorative: img, scale: 1).interpolation(.none),
                                 in: CGRect(x: x - 13, y: y - 17 - race.runners[i].height * 6, width: 26, height: 22))
                    } else {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8)), with: .color(Color(hex: AthleteTeams.colours[t])))
                    }
                }
            }
        }
        .frame(height: 128)
        .padding(.vertical, 6)
        .glassCard(18)
        .padding(.horizontal, 12)
    }

    /// One of your lanes, following its Pokémon (it stays at 28% across while the track scrolls).
    private func drawLane(_ ctx: GraphicsContext, size: CGSize, runner i: Int) {
        let race = engine.race
        let r = race.runners[i]
        let ppm: CGFloat = 22                                   // points per metre
        let camX = CGFloat(r.x) * ppm - size.width * 0.28
        let ground = size.height - 26

        // track
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0xB4583C).opacity(0.85)))
        ctx.fill(Path(CGRect(x: 0, y: ground, width: size.width, height: size.height - ground)), with: .color(Color(hex: 0x8E4130)))
        ctx.fill(Path(CGRect(x: 0, y: ground - 1, width: size.width, height: 2)), with: .color(.white.opacity(0.8)))
        // distance marks so the ground visibly moves
        var m = (floor(camX / ppm / 5) * 5)
        while m * ppm - camX < size.width {
            let x = m * ppm - camX
            ctx.fill(Path(CGRect(x: x, y: ground + 8, width: 10, height: 3)), with: .color(.white.opacity(0.35)))
            m += 5
        }
        // finish line
        let fx = CGFloat(HurdleDash.length) * ppm - camX
        if fx < size.width + 20 {
            for k in 0..<Int(size.height / 8) {
                ctx.fill(Path(CGRect(x: fx + CGFloat(k % 2) * 6, y: CGFloat(k) * 8, width: 6, height: 8)), with: .color(.white))
            }
        }
        // hurdles
        for (n, h) in HurdleDash.hurdles.enumerated() {
            let x = CGFloat(h) * ppm - camX
            guard x > -30, x < size.width + 30 else { continue }
            if r.broken.contains(n) {
                ctx.fill(Path(roundedRect: CGRect(x: x - 14, y: ground - 5, width: 28, height: 5), cornerRadius: 2), with: .color(.white.opacity(0.7)))
            } else {
                ctx.fill(Path(CGRect(x: x - 1.5, y: ground - 30, width: 3, height: 30)), with: .color(.white.opacity(0.9)))
                ctx.fill(Path(roundedRect: CGRect(x: x - 5, y: ground - 34, width: 10, height: 8), cornerRadius: 2), with: .color(Color(hex: 0xE8504A)))
                ctx.fill(Path(CGRect(x: x - 5, y: ground - 32, width: 10, height: 2)), with: .color(.white))
            }
        }

        // the Pokémon
        let px = size.width * 0.28
        let lift = CGFloat(r.height) * 46
        let bob: CGFloat = r.inAir || r.v < 0.5 ? 0 : (engine.tick / 4) % 2 == 0 ? 0 : -2
        let shadowW = 30 - lift * 0.25
        ctx.fill(Path(ellipseIn: CGRect(x: px - shadowW / 2, y: ground - 3, width: shadowW, height: 6)), with: .color(.black.opacity(0.3)))
        if let img = engine.sprite(i) {
            var c = ctx
            let rect = CGRect(x: -34, y: ground - 54 - lift + bob, width: 68, height: 56)
            c.translateBy(x: px, y: 0)
            if r.stun > 0 { c.rotate(by: .degrees(sin(Double(engine.tick) * 0.6) * 12)) }
            c.scaleBy(x: -1, y: 1)                                // icons face left; run to the right
            c.draw(Image(decorative: img, scale: 1).interpolation(.none), in: rect)
        }
        if r.contact > 0 {
            ctx.draw(Text("!").font(.rounded(26, .black)).foregroundColor(.yellow), at: CGPoint(x: px, y: ground - 70))
        }
        // speed pips (five clean jumps in a row = top speed, shown red)
        for k in 0..<HurdleDash.maxCombo {
            let on = k < r.combo
            ctx.fill(Path(ellipseIn: CGRect(x: 10 + CGFloat(k) * 12, y: 10, width: 8, height: 8)),
                     with: .color(on ? (r.combo == HurdleDash.maxCombo ? Color(hex: 0xFF3B30) : .yellow) : .white.opacity(0.25)))
        }
        ctx.draw(Text(String(format: "%.0f m", max(0, HurdleDash.length - r.x)))
                    .font(.system(size: 11, weight: .heavy, design: .monospaced)).foregroundColor(.white.opacity(0.8)),
                 at: CGPoint(x: size.width - 10, y: 14), anchor: .trailing)
        if let f = engine.flash[i], race.time - f.at < 1.0 {
            ctx.draw(Text(f.text).font(.rounded(18, .black)).foregroundColor(.white),
                     at: CGPoint(x: size.width * 0.62, y: size.height * 0.38))
        }
    }
}

// MARK: - Relay Run

@MainActor
final class RelayRunEngine: ObservableObject {
    enum Phase: Equatable { case loading, countdown(Int), racing, finished }
    @Published var phase: Phase = .loading
    @Published private(set) var tick = 0
    private(set) var race: RelayRun
    let team: [OwnedPokemon]
    var sprites: [String: CGImage] = [:]
    var paused = false
    var message: (text: String, at: Double)?
    private let ticker = FrameTicker()
    private var countdown = 0.0
    private var rubbed = 0.0                    // points rubbed since the last frame
    private var rubRate = 0.0                   // smoothed points per second

    init(team: [OwnedPokemon]) {
        self.team = team
        race = RelayRun(player: team.map(\.speciesID))
    }

    func sprite(team t: Int, member m: Int) -> CGImage? {
        let shiny = t == 0 && m < self.team.count && self.team[m].isShiny
        return sprites["\(race.teams[t].species[m])\(shiny ? "s" : "")"]
    }

    func load() async {
        for (t, tm) in race.teams.enumerated() {
            for (m, s) in tm.species.enumerated() {
                let shiny = t == 0 && m < team.count && team[m].isShiny
                if let img = await RunnerSprites.icon(s, shiny: shiny) { sprites["\(s)\(shiny ? "s" : "")"] = img }
            }
        }
        countdown = 3.4
        phase = .countdown(3)
        ticker.onFrame = { [weak self] dt in self?.frame(dt) }
        ticker.start()
    }

    func stop() { ticker.stop() }
    func rub(_ distance: Double) { if phase == .racing && !paused { rubbed += distance } }

    func tag() {
        guard phase == .racing, race.tag() != nil else { return }
        SoundKit.shared.play(.select)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        message = ("Tag! \(team[race.teams[0].active].name) is running", race.time)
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
            // rubbing speed → effort (about 1,600 points a second is flat out)
            let rate = rubbed / max(dt, 0.001)
            rubbed = 0
            rubRate += (rate - rubRate) * min(1, dt * 6)
            race.setEffort(rubRate / 1_600)
            for e in race.step(dt) {
                switch e {
                case .lap(let t, let laps) where t == 0:
                    SoundKit.shared.play(.jumpHop)
                    message = ("Lap \(laps)!", race.time)
                case .exhausted(let t) where t == 0:
                    SoundKit.shared.play(.jumpFail)
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                    message = ("\(team[race.teams[0].active].name) is worn out!", race.time)
                case .tag(let t) where t == 0:
                    message = ("\(team[race.teams[0].active].name) takes over", race.time)
                default: break
                }
            }
            if race.over { phase = .finished; ticker.stop() }
        default: break
        }
        tick &+= 1
    }
}

struct RelayRunView: View {
    @EnvironmentObject private var store: GameStore
    let done: (String?) -> Void
    @StateObject private var engine: RelayRunEngine
    @State private var result: (coins: Int, record: Bool)?
    @State private var askLeave = false
    @State private var lastDrag: CGPoint?

    init(done: @escaping (String?) -> Void) {
        self.done = done
        _engine = StateObject(wrappedValue: RelayRunEngine(team: athleteTeam(GameStore.shared.state)))
    }

    var body: some View {
        ZStack {
            BlurredLocationBackground()
            VStack(spacing: 12) {
                header
                Canvas(rendersAsynchronously: false) { ctx, size in drawTrack(ctx, size: size) }
                    .aspectRatio(1.15, contentMode: .fit)
                    .padding(.horizontal, 12)
                benches
                // the rubbing pad
                ZStack {
                    RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.white.opacity(0.06))
                    VStack(spacing: 6) {
                        Image(systemName: "hand.draw.fill").font(.system(size: 30)).foregroundStyle(.white.opacity(0.6))
                        Text("Rub here to run").font(.rounded(15, .heavy)).foregroundStyle(.white.opacity(0.7))
                        effortBar
                    }
                }
                .glassCard(26)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if let p = lastDrag { engine.rub(hypot(v.location.x - p.x, v.location.y - p.y)) }
                        lastDrag = v.location
                    }
                    .onEnded { _ in lastDrag = nil })
                .padding(.horizontal, 12)
                .padding(.bottom, 20)
            }
            .padding(.top, 54)

            if case .countdown(let n) = engine.phase { RaceCountdown(value: n) }
            if engine.phase == .loading { ProgressView().tint(.white) }
            if engine.phase == .finished, let r = result {
                let place = engine.race.place()
                RaceResults(title: ["1st place!", "2nd place", "3rd place", "4th place"][place - 1],
                            lines: [String(format: "%.2f laps", engine.race.lapsRun[0])],
                            coins: r.coins, record: r.record) {
                    done("Relay Run: \(["1st", "2nd", "3rd", "4th"][place - 1]) place, +\(r.coins) coins.")
                }
            }
        }
        .alert("Leave Relay Run?", isPresented: $askLeave) {
            Button("Keep running", role: .cancel) { engine.paused = false }
            Button("Leave") { engine.stop(); done(nil) }
        } message: { Text("You won't get any coins for this race.") }
        .task { await engine.load() }
        .onDisappear { engine.stop() }
        .onChange(of: engine.phase) { _, p in
            if p == .finished, result == nil {
                result = store.finishRelayRun(place: engine.race.place(), laps: engine.race.lapsRun[0])
                SoundKit.shared.play(.coins)
            }
        }
        .statusBarHidden()
    }

    private var header: some View {
        HStack {
            Button {
                if engine.phase == .finished { done(nil); return }
                engine.paused = true
                askLeave = true
            } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).glassCircle(interactive: true)
            }
            .buttonStyle(.plain)
            Spacer()
            VStack(spacing: 0) {
                Text("Relay Run").font(.rounded(20, .black)).foregroundStyle(.white)
                Text("\(engine.race.teams[0].laps) lap\(engine.race.teams[0].laps == 1 ? "" : "s")")
                    .font(.rounded(13, .heavy)).foregroundStyle(.yellow)
            }
            Spacer()
            Text(String(format: "%.0f s", max(0, RelayRun.duration - engine.race.time)))
                .font(.system(size: 16, weight: .heavy, design: .monospaced))
                .foregroundStyle(.white).frame(width: 70, alignment: .trailing)
        }
        .padding(.horizontal, 16)
    }

    private var effortBar: some View {
        let e = engine.race.teams[0].effort
        return Capsule().fill(.white.opacity(0.15)).frame(width: 160, height: 8)
            .overlay(alignment: .leading) {
                Capsule().fill(e > 0.85 ? Color(hex: 0xFF3B30) : Color(hex: 0x4CB86A)).frame(width: 160 * e, height: 8)
            }
    }

    /// Your three runners with their stamina, and the Tag button.
    private var benches: some View {
        let t = engine.race.teams[0]
        return HStack(spacing: 10) {
            ForEach(t.species.indices, id: \.self) { m in
                VStack(spacing: 3) {
                    Group {
                        if let img = engine.sprite(team: 0, member: m) {
                            Image(decorative: img, scale: 1).interpolation(.none).resizable().scaledToFit()
                        } else { Color.clear }
                    }
                    .frame(width: 44, height: 36)
                    .opacity(m == t.active ? 1 : 0.6)
                    Capsule().fill(.white.opacity(0.15)).frame(width: 44, height: 6)
                        .overlay(alignment: .leading) {
                            Capsule().fill(t.stamina[m] < 0.25 ? Color(hex: 0xFF3B30) : Color(hex: 0x4CB86A))
                                .frame(width: 44 * t.stamina[m], height: 6)
                        }
                }
                .padding(6)
                .background(m == t.active ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 12))
            }
            Spacer()
            Button { engine.tag() } label: {
                Text("TAG").font(.rounded(17, .black)).foregroundStyle(.white)
                    .frame(width: 84, height: 52)
                    .glassCapsule(tint: t.inZone && t.species.count > 1 ? Color(hex: 0xF2C230) : nil, interactive: true)
            }
            .buttonStyle(.plain)
            .opacity(t.inZone && t.species.count > 1 ? 1 : 0.45)
        }
        .padding(10)
        .glassCard(20)
        .padding(.horizontal, 12)
    }

    /// The oval track from above, with every team's runner in its own lane.
    private func drawTrack(_ ctx: GraphicsContext, size: CGSize) {
        let race = engine.race
        let inset: CGFloat = 26
        let outer = CGRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2)
        let laneW: CGFloat = 15
        let trackPath = Path(roundedRect: outer, cornerRadius: outer.height / 2)
        ctx.fill(trackPath, with: .color(Color(hex: 0xB4583C).opacity(0.9)))
        let infield = outer.insetBy(dx: laneW * 4 + 6, dy: laneW * 4 + 6)
        ctx.fill(Path(roundedRect: infield, cornerRadius: infield.height / 2), with: .color(Color(hex: 0x3E8E4A).opacity(0.85)))
        for k in 1..<4 {
            let r = outer.insetBy(dx: laneW * CGFloat(k) + 1.5, dy: laneW * CGFloat(k) + 1.5)
            ctx.stroke(Path(roundedRect: r, cornerRadius: r.height / 2), with: .color(.white.opacity(0.35)), lineWidth: 1)
        }
        // start line + relay zone (bottom straight, left to right)
        let midX = outer.midX
        ctx.fill(Path(CGRect(x: midX - 1.5, y: outer.maxY - laneW * 4 - 6, width: 3, height: laneW * 4 + 6)), with: .color(.white))
        let zoneW = outer.width * 0.08
        ctx.fill(Path(CGRect(x: midX, y: outer.maxY - laneW * 4 - 6, width: zoneW, height: laneW * 4 + 6)),
                 with: .color(Color(hex: 0xF2C230).opacity(0.3)))

        // runners: position along a stadium shape (two straights + two half circles)
        for (t, tm) in race.teams.enumerated() {
            let lane = outer.insetBy(dx: laneW * (CGFloat(t) + 0.5) + 3, dy: laneW * (CGFloat(t) + 0.5) + 3)
            let p = point(on: lane, at: (tm.dist / RelayRun.lap).truncatingRemainder(dividingBy: 1))
            if let img = engine.sprite(team: t, member: tm.active) {
                let bob: CGFloat = tm.v > 0.5 && (engine.tick / 4) % 2 == 0 ? -1.5 : 0
                ctx.draw(Image(decorative: img, scale: 1).interpolation(.none),
                         in: CGRect(x: p.x - 17, y: p.y - 22 + bob, width: 34, height: 28))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y + 6, width: 6, height: 6)), with: .color(Color(hex: AthleteTeams.colours[t])))
            if tm.stagger > 0 {
                ctx.draw(Text("💫").font(.system(size: 12)), at: CGPoint(x: p.x + 12, y: p.y - 22))
            }
        }
        // live standings in the infield
        let order = race.teams.indices.sorted { race.teams[$0].dist > race.teams[$1].dist }
        for (n, t) in order.enumerated() {
            ctx.draw(Text("\(n + 1). \(AthleteTeams.names[t])  \(String(format: "%.1f", race.lapsRun[t]))")
                        .font(.rounded(12, .heavy)).foregroundColor(Color(hex: AthleteTeams.colours[t])),
                     at: CGPoint(x: infield.midX, y: infield.midY - 27 + CGFloat(n) * 16))
        }
        if let m = engine.message, race.time - m.at < 1.4 {
            ctx.draw(Text(m.text).font(.rounded(15, .black)).foregroundColor(.white),
                     at: CGPoint(x: size.width / 2, y: 12))
        }
    }

    /// A point `f` (0…1) of the way round a stadium-shaped lane, starting at the bottom middle, anticlockwise on screen.
    private func point(on r: CGRect, at f: Double) -> CGPoint {
        let rad = r.height / 2
        let straight = r.width - 2 * rad
        let total = 2 * straight + 2 * .pi * rad
        var d = CGFloat(f) * total
        // bottom straight, middle → right end
        if d < straight / 2 { return CGPoint(x: r.midX + d, y: r.maxY) }
        d -= straight / 2
        // right bend, bottom → top
        let arc = CGFloat.pi * rad
        if d < arc {
            let a = d / rad
            return CGPoint(x: r.maxX - rad + rad * sin(a), y: r.midY + rad * cos(a))
        }
        d -= arc
        // top straight, right → left
        if d < straight { return CGPoint(x: r.maxX - rad - d, y: r.minY) }
        d -= straight
        // left bend, top → bottom
        if d < arc {
            let a = d / rad
            return CGPoint(x: r.minX + rad - rad * sin(a), y: r.midY - rad * cos(a))
        }
        d -= arc
        return CGPoint(x: r.minX + rad + d, y: r.maxY)
    }
}
