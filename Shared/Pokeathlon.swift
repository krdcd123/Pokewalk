import Foundation

// MARK: - Pokéathlon-style performance stats (1–5 stars), worked out from a species' base stats and weight

struct AthleteStats: Equatable {
    var speed = 3, power = 3, skill = 3, stamina = 3, jump = 3

    static func of(_ id: Int) -> AthleteStats {
        let b = SpeciesData.stats(id).map(Double.init)
        guard b.count >= 6 else { return AthleteStats() }
        func star(_ v: Double, _ lo: Double, _ hi: Double) -> Int { 1 + min(4, max(0, Int((v - lo) / (hi - lo) * 5))) }
        let kg = MoveData.weight(id)
        let light = 1 - min(1, max(0, log10(max(kg, 0.1)) / log10(400)))       // 1 = feather-light
        let springy = 0.6 * light + 0.4 * min(1, max(0, (b[5] - 30) / 100))
        return AthleteStats(speed: star(b[5], 30, 130),
                            power: star(b[1], 40, 140),
                            skill: star((b[3] + b[4]) / 2, 40, 125),
                            stamina: star((b[0] + b[2]) / 2, 40, 120),
                            jump: 1 + min(4, Int(springy * 5)))
    }
}

/// Opponent teams for the races: random Pokémon, each team a little better or worse at the game.
enum AthleteTeams {
    /// Rivals are picked with an eye for athletes: each slot is the better of two random Pokémon.
    static func randomTeam(size: Int) -> [Int] {
        func score(_ id: Int) -> Int { let a = AthleteStats.of(id); return a.speed + a.skill + a.stamina + a.jump }
        return (0..<size).map { _ in
            let a = Int.random(in: 1...386), b = Int.random(in: 1...386)
            return score(a) >= score(b) ? a : b
        }
    }
    static let colours: [UInt32] = [0xE8504A, 0x3E7BE0, 0xF2C230, 0x4CB86A]     // you, then three rivals
    static let names = ["You", "Blue team", "Yellow team", "Green team"]
}

// MARK: - Hurdle Dash (HeartGold/SoulSilver Pokéathlon)
// Your three Pokémon run on their own, each in its own lane; tap one to make it jump the next hurdle.
// Clean jumps build up speed (five in a row = top speed); a Pokémon that runs into a hurdle can be saved
// by tapping it the moment it touches; otherwise it crashes through and has to get going again.
// Speed sets top speed, Skill sets acceleration, Jump sets how long it stays in the air.

struct HurdleDash {
    static let length = 300.0                                   // metres per Pokémon
    static let hurdles: [Double] = stride(from: 30.0, through: 280.0, by: 25.0).map { $0 }
    static let maxCombo = 5
    static let saveWindow = 0.16                                // seconds to tap a Pokémon touching a hurdle

    enum Event: Equatable { case jump(Int), clear(Int, combo: Int), save(Int), crash(Int), finish(Int) }

    struct Runner {
        let species: Int
        let stats: AthleteStats
        let team: Int
        var x = 0.0
        var v = 0.0
        var combo = 0
        var airLeft = 0.0               // > 0 while in the air
        var stun = 0.0                  // crashed: stands still for a moment
        var contact = 0.0               // > 0 while touching a hurdle (tap now to save it)
        var next = 0                    // index of the next hurdle
        var broken: Set<Int> = []
        var crashes = 0
        var finish: Double?
        var plan: Double?               // rivals: where they'll take off for the next hurdle

        var airTime: Double { 0.42 + 0.06 * Double(stats.jump) }
        var vmax: Double { (7 + 0.9 * Double(stats.speed)) * (0.82 + 0.036 * Double(combo)) }
        var accel: Double { 2.5 + 0.8 * Double(stats.skill) }
        var inAir: Bool { airLeft > 0 }
        /// 0…1, how high it is in its jump.
        var height: Double { inAir ? sin(Double.pi * (1 - airLeft / airTime)) : 0 }
    }

    var runners: [Runner]
    let teamSize: Int
    var time = 0.0
    private let rivalSkill: [Double]     // per team: how well the rivals time their jumps (1 = sharp)

    init(player: [Int]) {
        teamSize = max(1, min(3, player.count))
        var r: [Runner] = []
        for s in player.prefix(teamSize) { r.append(Runner(species: s, stats: .of(s), team: 0)) }
        for t in 1...3 {
            for s in AthleteTeams.randomTeam(size: teamSize) { r.append(Runner(species: s, stats: .of(s), team: t)) }
        }
        runners = r
        rivalSkill = [1, .random(in: 0.75...1.0), .random(in: 0.65...0.95), .random(in: 0.55...0.9)]
    }

    func members(_ team: Int) -> [Int] { runners.indices.filter { runners[$0].team == team } }
    var yours: [Int] { members(0) }
    var playerDone: Bool { yours.allSatisfy { runners[$0].finish != nil } }

    /// You tapped one of your Pokémon.
    mutating func tap(_ i: Int) -> Event? {
        guard runners.indices.contains(i), runners[i].finish == nil, runners[i].stun <= 0 else { return nil }
        if runners[i].contact > 0 {
            // saved it: bounces over, a bit slower
            runners[i].contact = 0
            runners[i].v *= 0.8
            runners[i].airLeft = runners[i].airTime * 0.7
            runners[i].next += 1
            return .save(i)
        }
        guard !runners[i].inAir else { return nil }
        runners[i].airLeft = runners[i].airTime
        return .jump(i)
    }

    mutating func step(_ dt: Double) -> [Event] {
        time += dt
        var events: [Event] = []
        for i in runners.indices where runners[i].finish == nil {
            if runners[i].team != 0, let e = rivalThink(i) { events.append(e) }
            var r = runners[i]
            if r.stun > 0 { r.stun -= dt; runners[i] = r; continue }
            if r.contact > 0 {
                r.contact -= dt
                if r.contact <= 0 {
                    // crashed through it
                    r.contact = 0
                    r.broken.insert(r.next)
                    r.next += 1
                    r.crashes += 1
                    r.combo = 0
                    r.v = 0
                    r.stun = 0.8
                    events.append(.crash(i))
                }
                runners[i] = r
                continue
            }
            if r.inAir { r.airLeft = max(0, r.airLeft - dt) }
            else { r.v = min(r.vmax, r.v + r.accel * dt) }
            let before = r.x
            r.x += r.v * dt
            if r.next < Self.hurdles.count {
                let h = Self.hurdles[r.next]
                if before < h, r.x >= h {
                    if r.height > 0.3 {
                        r.combo = min(Self.maxCombo, r.combo + 1)
                        r.next += 1
                        r.plan = nil
                        events.append(.clear(i, combo: r.combo))
                    } else {
                        r.x = h - 0.05
                        r.airLeft = 0
                        r.contact = Self.saveWindow
                    }
                }
            }
            if r.x >= Self.length {
                r.x = Self.length
                r.finish = time
                events.append(.finish(i))
            }
            runners[i] = r
        }
        return events
    }

    private mutating func rivalThink(_ i: Int) -> Event? {
        let r = runners[i]
        let skill = rivalSkill[r.team]
        if r.contact > 0 {
            // sometimes they rescue it
            if Double.random(in: 0..<1) < 0.06 * skill { return tapRival(i) }
            return nil
        }
        guard !r.inAir, r.stun <= 0, r.next < Self.hurdles.count else { return nil }
        let h = Self.hurdles[r.next]
        if r.plan == nil {
            // ideal take-off puts the top of the jump over the hurdle; worse rivals are further off
            let ideal = h - r.v * r.airTime * 0.5
            let miss = Double.random(in: -1...1) * (1 - skill) * 6 + Double.random(in: -0.6...0.6)
            runners[i].plan = ideal + miss
        }
        if let p = runners[i].plan, r.x >= p { runners[i].plan = nil; return tapRival(i) }
        return nil
    }

    private mutating func tapRival(_ i: Int) -> Event? {
        if runners[i].contact > 0 {
            runners[i].contact = 0
            runners[i].v *= 0.8
            runners[i].airLeft = runners[i].airTime * 0.7
            runners[i].next += 1
            return nil
        }
        runners[i].airLeft = runners[i].airTime
        return nil
    }

    /// A Pokémon's finishing time, or an estimate for one still running.
    func finishTime(_ i: Int) -> Double {
        let r = runners[i]
        return r.finish ?? time + (Self.length - r.x) / max(5, r.vmax * 0.9)
    }

    /// Team totals (sum of the three times — lower is better).
    func teamTimes() -> [Double] { (0..<4).map { t in members(t).reduce(0) { $0 + finishTime($1) } } }

    /// Your place, 1…4.
    func place() -> Int {
        let t = teamTimes()
        return 1 + t.dropFirst().filter { $0 < t[0] }.count
    }

    var yourCrashes: Int { yours.reduce(0) { $0 + runners[$1].crashes } }
}

// MARK: - Relay Run (HeartGold/SoulSilver Pokéathlon)
// One Pokémon at a time runs laps of the track. Rub the screen to run; the harder you rub, the faster it goes
// and the quicker it tires. Tag in a fresh teammate as you pass the relay zone — or run one into the ground
// and it'll stagger before it has to be swapped. Most laps in a minute wins.

struct RelayRun {
    static let duration = 60.0
    static let lap = 150.0
    static let zone = 14.0                     // metres after the line where you can tag

    enum Event: Equatable { case lap(team: Int, laps: Int), tag(team: Int), exhausted(team: Int) }

    struct Team {
        var species: [Int]
        var stats: [AthleteStats]
        var stamina: [Double]
        var active = 0
        var dist = 0.0
        var v = 0.0
        var stagger = 0.0                      // > 0: worn out, barely moving
        var tagging = 0.0                      // > 0: changing over
        var effort = 0.0                       // 0…1
        var aiPace = 0.85
        var aiTagAt = 0.3

        var stat: AthleteStats { stats[active] }
        var vmax: Double { 6 + 0.9 * Double(stat.speed) }
        var laps: Int { Int(dist / RelayRun.lap) }
        var inZone: Bool { dist.truncatingRemainder(dividingBy: RelayRun.lap) < RelayRun.zone && dist > 1 }
        var bestBench: Int? {
            stamina.indices.filter { $0 != active }.max { stamina[$0] < stamina[$1] }
        }
    }

    var teams: [Team]
    var time = 0.0
    var over: Bool { time >= Self.duration }

    init(player: [Int]) {
        let n = max(1, min(3, player.count))
        func team(_ s: [Int]) -> Team { Team(species: s, stats: s.map(AthleteStats.of), stamina: s.map { _ in 1 }) }
        teams = [team(Array(player.prefix(n)))]
        for _ in 1...3 {
            var t = team(AthleteTeams.randomTeam(size: n))
            t.aiPace = .random(in: 0.88...1.0)
            t.aiTagAt = .random(in: 0.3...0.5)
            teams.append(t)
        }
    }

    /// Your rubbing, as 0…1 effort.
    mutating func setEffort(_ e: Double) { teams[0].effort = min(1, max(0, e)) }

    mutating func tag() -> Event? {
        guard teams[0].inZone, teams[0].tagging <= 0, teams[0].stagger <= 0, teams[0].bestBench != nil else { return nil }
        swap(0)
        return .tag(team: 0)
    }

    private mutating func swap(_ t: Int, worn: Bool = false) {
        guard let b = teams[t].bestBench else { return }
        teams[t].active = b
        teams[t].tagging = worn ? 0.8 : 0.3
        // a clean hand-over in the relay zone keeps most of the pace; after a worn-out runner you start from a walk
        teams[t].v = worn ? 0 : teams[t].v * 0.75
    }

    mutating func step(_ dt: Double) -> [Event] {
        guard !over else { return [] }
        time += dt
        var events: [Event] = []
        for t in teams.indices {
            var tm = teams[t]
            if t != 0 {
                // rivals: steady pace, ease off when tired, tag in the zone when the runner is worn
                let s = tm.stamina[tm.active]
                tm.effort = s < 0.15 ? 0.55 : tm.aiPace + .random(in: -0.05...0.05)
                if tm.inZone, tm.tagging <= 0, s < tm.aiTagAt, let b = tm.bestBench, tm.stamina[b] > s + 0.2 {
                    teams[t] = tm; swap(t); tm = teams[t]
                    events.append(.tag(team: t))
                }
            }
            // everyone on the bench gets their breath back
            for i in tm.stamina.indices where i != tm.active { tm.stamina[i] = min(1, tm.stamina[i] + 0.035 * dt) }

            let target: Double
            if tm.tagging > 0 { tm.tagging -= dt; target = tm.v }
            else if tm.stagger > 0 {
                tm.stagger -= dt
                target = 0.8
                if tm.stagger <= 0 { teams[t] = tm; swap(t, worn: true); tm = teams[t]; events.append(.tag(team: t)) }
            } else { target = tm.vmax * tm.effort }
            let accel = 3 + 0.8 * Double(tm.stat.skill)
            tm.v += max(-6 * dt, min(accel * dt, target - tm.v))

            // stamina: hard running burns it fast; Stamina stat stretches it
            if tm.tagging <= 0, tm.stagger <= 0 {
                let load = tm.v / tm.vmax
                let burn = (0.01 + 0.11 * load * load * load) / (0.7 + 0.12 * Double(tm.stat.stamina))
                tm.stamina[tm.active] = max(0, tm.stamina[tm.active] - burn * dt)
                if tm.stamina[tm.active] <= 0 {
                    tm.stagger = 3.5
                    events.append(.exhausted(team: t))
                }
            }
            let lapsBefore = tm.laps
            tm.dist += tm.v * dt
            if tm.laps > lapsBefore { events.append(.lap(team: t, laps: tm.laps)) }
            teams[t] = tm
        }
        return events
    }

    /// Laps run (with the part-lap), per team.
    var lapsRun: [Double] { teams.map { $0.dist / Self.lap } }
    func place() -> Int { 1 + teams.dropFirst().filter { $0.dist > teams[0].dist }.count }
}

// MARK: - Coins for the races

enum PokeathlonRules {
    static let placeCoins = [40, 20, 10, 5]

    /// Hurdle Dash: coins for your place, +20 for no crashes. Returns (coins, record?).
    @discardableResult
    static func finishHurdle(place: Int, time: Double, crashes: Int, in s: inout GameState) -> (coins: Int, record: Bool) {
        var g = s.gameCorner
        let coins = placeCoins[max(0, min(3, place - 1))] + (crashes == 0 ? 20 : 0)
        let record = g.hurdleBest == 0 || time < g.hurdleBest
        if record { g.hurdleBest = time }
        if place == 1 { g.hurdleWins += 1 }
        g.coins = min(99_999, g.coins + coins)
        g.coinsEarned += coins
        s.gameCorner = g
        return (coins, record)
    }

    /// Relay Run: coins for your place, +3 a lap. Returns (coins, record?).
    @discardableResult
    static func finishRelay(place: Int, laps: Double, in s: inout GameState) -> (coins: Int, record: Bool) {
        var g = s.gameCorner
        let coins = placeCoins[max(0, min(3, place - 1))] + 3 * Int(laps)
        let record = laps > g.relayBest
        if record { g.relayBest = laps }
        if place == 1 { g.relayWins += 1 }
        g.coins = min(99_999, g.coins + coins)
        g.coinsEarned += coins
        s.gameCorner = g
        return (coins, record)
    }
}
