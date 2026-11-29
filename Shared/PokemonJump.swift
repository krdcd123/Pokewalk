import Foundation

// MARK: - Pokémon Jump (from Emerald / FireRed's Pokémon Center minigame)
//
// A faithful port of pokeemerald's src/pokemon_jump.c game rules: two Venusaur swing a vine; tap as it comes round
// to jump it. The vine speeds up in stages, every clear is +10, and jumping in time with your team (the rest of your
// party jumps alongside your buddy) pays the bonuses: NICE +50, GOOD +100, GREAT +200, EXCELLENT +500.
// One hit and it's over. Runs at the GBA's 60 frames a second.

struct PokeJumpGame {
    // Vine positions, top → bottom → top
    static let highest = 0, downHigher = 1, downHigh = 2, downLow = 3, downLower = 4, lowest = 5
    static let upLower = 6, upLow = 7, upHigh = 8, upHigher = 9, numStates = 10
    static func stateTimer(_ s: Int) -> Int { (s << 8) | 0xFF }

    static let jumpPeak = -30
    enum JumpType: Hashable { case normal, fast, slow, weight(Double) }
    static let jumpOffsets: [JumpType: [Int]] = [
        .normal: [-3, -6, -8, -10, -13, -15, -17, -19, -21, -23, -25, -27, -28, -29, -30, -30, -30,
                  -28, -27, -26, -25, -23, -22, -20, -18, -17, -15, -13, -11, -8, -6, -4, -1],
        .fast: [-3, -6, -9, -11, -14, -16, -18, -20, -22, -24, -26, -28, -29, -30, -30,
                -28, -26, -24, -22, -20, -18, -16, -14, -11, -9, -6, -4, -1],
        .slow: [-3, -6, -9, -11, -13, -15, -17, -19, -21, -23, -25, -27, -28, -29, -30, -30, -30, -30,
                -29, -29, -28, -28, -27, -27, -26, -25, -24, -22, -20, -18, -16, -14, -12, -11, -9, -6, -4, -1],
    ]
    static let baseSpeeds = [26, 31, 36, 41, 46, 51, 56, 61]
    static let speedDelays = [0, 1, 1, 2]
    static let bonuses = [0, 0, 50, 100, 200, 500]          // by how many jumped together

    struct Jumper {
        var speciesID: Int
        var type: JumpType
        var isPlayer: Bool
        var jumping = false
        var jumpStart = 0
        var offset = 0                // pixels above the ground (negative = up)
        var hit = false
        var plannedJump: Int?         // teammates: the frame they'll jump on
        var table: [Int] = []         // this Pokémon's jump arc, frame by frame (from its weight)
    }

    enum Event: Equatable {
        case jump(Int)                // jumper index left the ground
        case cleared(Int)             // +10 (the score after)
        case bonus(players: Int, points: Int, who: [Int])
        case hit
    }

    var jumpers: [Jumper]
    var player: Int { jumpers.firstIndex { $0.isPlayer } ?? 0 }

    var vineTimer = 0
    var vineStateTimer = PokeJumpGame.stateTimer(PokeJumpGame.upLower)
    var vineState = PokeJumpGame.upLow
    var prevVineState = PokeJumpGame.upLow
    var vineSpeed = 0, nextVineSpeed = 0, vineSpeedAccel = 0, vineSpeedDelay = 0
    var vineSpeedStage = 0, vineBaseSpeedIdx = 0, atMaxSpeedStage = false
    var ignoreJumpInput = false
    var gameOver = false

    var score = 0
    var jumps = 0
    var excellentsInRow = 0, bestExcellents = 0

    // bonus bookkeeping (as the original: the most jumpers seen at the top together since the vine last passed)
    private var initScoreUpdate = false
    private var numAtPeak = 0
    private var atPeakSnapshot: [Bool] = []
    private var giveBonus = false
    private var bonusSnapshot: [Bool] = []

    private var rng: UInt32

    init(player speciesID: Int, playerType: JumpType, team: [(Int, JumpType)], seed: UInt32 = .random(in: 1...UInt32.max)) {
        rng = seed
        var list = team.prefix(4).map { Jumper(speciesID: $0.0, type: $0.1, isPlayer: false) }
        // your buddy in the middle, like the 5-player line-up
        list.insert(Jumper(speciesID: speciesID, type: playerType, isPlayer: true), at: list.count / 2)
        for i in list.indices { list[i].table = Self.arc(list[i].type) }
        jumpers = list
        atPeakSnapshot = Array(repeating: false, count: list.count)
        bonusSnapshot = atPeakSnapshot
        updateVineSpeed()
    }

    /// x positions on the 240-wide screen (centre of each 64×64 sprite), as in the game.
    var xPositions: [Int] {
        switch jumpers.count {
        case 1: return [120]
        case 2: return [88, 152]
        case 3: return [88, 120, 152]
        case 4: return [56, 88, 152, 184]
        default: return [56, 88, 120, 152, 184]
        }
    }

    private mutating func random() -> Int {
        rng = rng &* 1103515245 &+ 24691            // ISO_RANDOMIZE1
        return Int(rng >> 16)
    }

    // MARK: Vine

    private mutating func vineSpeedNow() -> Int {
        if gameOver { return 0 }
        var speed = vineSpeed
        if vineStateTimer <= Self.stateTimer(Self.lowest) {
            vineSpeedAccel += 80                      // it speeds up on the way down
            speed += vineSpeedAccel / 256
        }
        return speed
    }

    private mutating func updateVineSpeed() {
        vineSpeedAccel = 0
        if vineSpeedDelay > 0 {
            vineSpeedDelay -= 1
            if atMaxSpeedStage {
                if random() % 4 != 0 { vineSpeed = nextVineSpeed }
                else { vineSpeed = nextVineSpeed > 54 ? 30 : 82 }      // sudden slow / fast swings at the top level
            }
            return
        }
        if vineBaseSpeedIdx & Self.baseSpeeds.count == 0 {
            nextVineSpeed = Self.baseSpeeds[vineBaseSpeedIdx] + vineSpeedStage * 7
            vineSpeedDelay = Self.speedDelays[random() % Self.speedDelays.count] + 2
            vineBaseSpeedIdx += 1
        } else {
            if vineBaseSpeedIdx == Self.baseSpeeds.count {
                if vineSpeedStage < 3 { vineSpeedStage += 1 } else { atMaxSpeedStage = true }
            }
            nextVineSpeed = Self.baseSpeeds[15 - vineBaseSpeedIdx] + vineSpeedStage * 7
            vineBaseSpeedIdx += 1
            if vineBaseSpeedIdx > 15 {
                if random() % 4 == 0 { nextVineSpeed -= 5 }
                vineBaseSpeedIdx = 0
            }
        }
        vineSpeed = nextVineSpeed
    }

    private mutating func updateVineState() {
        vineTimer += 1
        vineStateTimer += vineSpeedNow()
        if vineStateTimer >= Self.stateTimer(Self.numStates - 1) { vineStateTimer -= Self.stateTimer(Self.numStates - 1) }
        prevVineState = vineState
        vineState = vineStateTimer >> 8
        if vineState > Self.upLower && prevVineState < Self.upLow {
            ignoreJumpInput = true
            updateVineSpeed()
        }
    }

    // MARK: One frame

    /// Advance one 1/60 s frame. `tapped`: the player pressed jump this frame.
    mutating func tick(tapped: Bool) -> [Event] {
        guard !gameOver else { return [] }
        var events: [Event] = []
        updateVineState()

        // your jump (input is ignored on the frame the vine speeds up, like the original)
        let p = player
        if ignoreJumpInput { ignoreJumpInput = false }
        else if tapped && !jumpers[p].jumping { startJump(p); events.append(.jump(p)) }

        // teammates: they jump around when the vine is about to reach the bottom, each a little differently
        for i in jumpers.indices where !jumpers[i].isPlayer {
            if vineState == Self.downLower && prevVineState != Self.downLower && !jumpers[i].jumping {
                // a frame either side of the "perfect" time, so matching them takes good timing from you
                let framesPerState = max(3, 256 / max(1, vineSpeed + 4))
                jumpers[i].plannedJump = vineTimer + framesPerState / 2 + random() % 7
            }
            if let at = jumpers[i].plannedJump, vineTimer >= at {
                jumpers[i].plannedJump = nil
                startJump(i)
                events.append(.jump(i))
            }
        }

        for i in jumpers.indices where jumpers[i].jumping { updateJump(i) }

        // hit: the vine is at your feet and you're on the ground
        if vineState == Self.upLower && jumpers[p].offset == 0 && !jumpers[p].hit {
            jumpers[p].hit = true
            gameOver = true
            events.append(.hit)
            return events
        }

        // scoring (the vine has just passed under everyone)
        if vineState == Self.upHigh && prevVineState == Self.upLow {
            if !initScoreUpdate {
                initScoreUpdate = true
            } else {
                if numAtPeak == jumpers.count && jumpers.count == 5 {
                    excellentsInRow += 1
                    bestExcellents = max(bestExcellents, excellentsInRow)
                } else { excellentsInRow = 0 }
                if numAtPeak > 1 && atPeakSnapshot[p] {          // only counts if you were in it
                    giveBonus = true
                    bonusSnapshot = atPeakSnapshot
                }
                jumps = min(9_999, jumps + 1)
                score = min(99_990, score + 10)
                events.append(.cleared(score))
            }
            numAtPeak = 0
            atPeakSnapshot = Array(repeating: false, count: jumpers.count)
        }
        if giveBonus && (vineState == Self.highest || vineState == Self.upHigher) {
            let who = bonusSnapshot.indices.filter { bonusSnapshot[$0] }
            let pts = Self.bonuses[min(5, who.count)]
            score = min(99_990, score + pts)
            events.append(.bonus(players: who.count, points: pts, who: who))
            giveBonus = false
        }
        if initScoreUpdate {
            let now = jumpers.map { $0.offset == Self.jumpPeak }
            let n = now.filter { $0 }.count
            if n > numAtPeak { numAtPeak = n; atPeakSnapshot = now }
        }
        return events
    }

    private mutating func startJump(_ i: Int) {
        jumpers[i].jumping = true
        jumpers[i].jumpStart = vineTimer
    }

    private mutating func updateJump(_ i: Int) {
        let idx = vineTimer - jumpers[i].jumpStart
        guard idx >= 4 else { return }
        let table = jumpers[i].table
        let o = idx - 4 < table.count ? table[idx - 4] : 0
        jumpers[i].offset = o
        if o == 0 { jumpers[i].jumping = false }
    }

    /// Which way the Venusaur are facing (0 neutral, 1 down, 2 up) — picks their row in the art.
    static let venusaurPose = [2, 2, 0, 0, 1, 1, 1, 0, 0, 2]

    /// How a species jumps (Pokémon Jump gave each one a jump style; here it comes from its Speed).
    static func jumpType(speed: Int) -> JumpType { speed >= 80 ? .fast : speed <= 45 ? .slow : .normal }

    /// How a species jumps, from its weight: light Pokémon spring up fast and float down slowly,
    /// heavy ones heave themselves up and drop like a stone.
    static func jumpType(species id: Int) -> JumpType { .weight(MoveData.weight(id)) }

    /// The frame-by-frame jump arc (pixels above the ground, negative = up) for a jump style.
    static func arc(_ type: JumpType) -> [Int] {
        guard case .weight(let kg) = type else { return jumpOffsets[type] ?? jumpOffsets[.normal]! }
        // 0 = feather-light (≤1 kg), 1 = very heavy (≥400 kg), on a log scale
        let t = min(1, max(0, log10(max(kg, 0.1)) / log10(400)))
        let rise = Int((12 + 6 * t).rounded())          // 12 … 18 frames up
        let hang = Int((5 - 4 * t).rounded())           // 5 … 1 frames at the top
        let fall = Int((19 - 8 * t).rounded())          // 19 … 11 frames down
        var a: [Int] = []
        for k in 1...rise { a.append(-max(1, Int((30 * sin(Double.pi / 2 * Double(k) / Double(rise))).rounded()))) }
        a += Array(repeating: jumpPeak, count: hang)
        for k in 1..<fall { a.append(-max(1, Int((30 * cos(Double.pi / 2 * Double(k) / Double(fall))).rounded()))) }
        a.append(-1)
        return a
    }
}

// MARK: - Game Corner (coins, high scores, prizes)

struct GameCorner: Codable, Equatable, Hashable {
    var coins = 0
    var coinsEarned = 0
    var highScore = 0
    var bestJumps = 0
    var plays = 0
    var milestones: [Int] = []        // high-score milestones already paid out
    var prizes: [String] = []         // prize ids you've exchanged (for stats)
    var hurdleBest = 0.0              // Hurdle Dash: best team time in seconds (0 = not played)
    var hurdleWins = 0
    /// Shiny hunting at the prize counter: soft resets in the current hunt, shinies found, and how many
    /// resets the last shiny took — per prize.
    var prizeResets: [String: Int] = [:]
    var prizeShinies: [String: Int] = [:]
    var prizeLastShinyAfter: [String: Int] = [:]

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ d: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? d }
        coins = v(.coins, 0); coinsEarned = v(.coinsEarned, 0); highScore = v(.highScore, 0)
        bestJumps = v(.bestJumps, 0); plays = v(.plays, 0); milestones = v(.milestones, []); prizes = v(.prizes, [])
        hurdleBest = v(.hurdleBest, 0); hurdleWins = v(.hurdleWins, 0)
        prizeResets = v(.prizeResets, [:]); prizeShinies = v(.prizeShinies, [:]); prizeLastShinyAfter = v(.prizeLastShinyAfter, [:])
    }
}

enum GameCornerRules {
    /// Coins for a game: 1 per 50 points — hard to earn; jumping in time with your team is where the points are.
    static func coins(forScore score: Int) -> Int { score / 50 }

    /// One-off coin bonuses the first time your high score passes these.
    static let milestones: [(score: Int, coins: Int)] = [(1_000, 50), (2_500, 150), (5_000, 400), (10_000, 1_000), (20_000, 2_500)]

    struct Prize: Identifiable, Hashable {
        let id: String
        let name: String
        let price: Int
        let speciesID: Int?            // a Pokémon prize…
        let level: Int
        let item: String?              // …or an item
        let ball: BallKind?            // …or balls
        let count: Int
        let note: String
    }

    /// The Celadon Game Corner's Pokémon line-up, plus a few rare items.
    static let prizes: [Prize] = [
        .init(id: "abra", name: "Abra", price: 300, speciesID: 63, level: 15, item: nil, ball: nil, count: 1, note: "Psychic · evolves into Kadabra"),
        .init(id: "clefairy", name: "Clefairy", price: 600, speciesID: 35, level: 15, item: nil, ball: nil, count: 1, note: "Fairy · evolves with a Moon Stone"),
        .init(id: "pinsir", name: "Pinsir", price: 1_800, speciesID: 127, level: 22, item: nil, ball: nil, count: 1, note: "Bug · powerful horns"),
        .init(id: "dratini", name: "Dratini", price: 2_100, speciesID: 147, level: 20, item: nil, ball: nil, count: 1, note: "Dragon · evolves into Dragonite"),
        .init(id: "scyther", name: "Scyther", price: 2_500, speciesID: 123, level: 25, item: nil, ball: nil, count: 1, note: "Bug/Flying · lightning fast"),
        .init(id: "porygon", name: "Porygon", price: 4_000, speciesID: 137, level: 26, item: nil, ball: nil, count: 1, note: "Normal · the Game Corner's rarest prize"),
        .init(id: "rare-candy", name: "Rare Candy", price: 100, speciesID: nil, level: 0, item: "rare-candy", ball: nil, count: 1, note: "Raises a Pokémon by one level"),
        .init(id: "ultra-ball", name: "Ultra Ball", price: 60, speciesID: nil, level: 0, item: nil, ball: .ultra, count: 1, note: "2× catch rate"),
        .init(id: "amulet-coin", name: "Amulet Coin", price: 800, speciesID: nil, level: 0, item: "amulet-coin", ball: nil, count: 1, note: "Doubles prize money"),
        .init(id: "lucky-egg", name: "Lucky Egg", price: 1_200, speciesID: nil, level: 0, item: "lucky-egg", ball: nil, count: 1, note: "More experience"),
        .init(id: "master-ball", name: "Master Ball", price: 3_000, speciesID: nil, level: 0, item: nil, ball: .master, count: 1, note: "Catches without fail"),
    ]

    /// Records a finished game. Returns (coins paid for the score, milestone coins, new high score?).
    @discardableResult
    static func finish(score: Int, jumps: Int, in s: inout GameState) -> (coins: Int, bonus: Int, record: Bool, jumpRecord: Bool) {
        var g = s.gameCorner
        let coins = coins(forScore: score)
        let record = score > g.highScore
        let jumpRecord = jumps > g.bestJumps && jumps > 0
        g.plays += 1
        g.highScore = max(g.highScore, score)
        g.bestJumps = max(g.bestJumps, jumps)
        var bonus = 0
        for m in milestones where g.highScore >= m.score && !g.milestones.contains(m.score) {
            g.milestones.append(m.score)
            bonus += m.coins
        }
        g.coins = min(99_999, g.coins + coins + bonus)
        g.coinsEarned += coins + bonus
        s.gameCorner = g
        return (coins, bonus, record, jumpRecord)
    }

    /// Buys a prize. For a Pokémon, returns it (it may be shiny — see `softReset`).
    static func exchange(_ p: Prize, in s: inout GameState, makeMon: (Int, Int) -> OwnedPokemon) -> (ok: Bool, mon: OwnedPokemon?) {
        guard s.gameCorner.coins >= p.price else { return (false, nil) }
        s.gameCorner.coins -= p.price
        s.gameCorner.prizes.append(p.id)
        var got: OwnedPokemon?
        if let sp = p.speciesID {
            let mon = makeMon(sp, p.level)
            GameRules.store(mon, in: &s)
            got = mon
            if mon.isShiny {
                s.gameCorner.prizeShinies[p.id, default: 0] += 1
                s.gameCorner.prizeLastShinyAfter[p.id] = s.gameCorner.prizeResets[p.id, default: 0]
                s.gameCorner.prizeResets[p.id] = 0
            }
        }
        if let k = p.item { s.bag[k, default: 0] += p.count }
        if let b = p.ball { s.balls[b, default: 0] += p.count }
        return (true, got)
    }

    /// Shiny hunting, Gen 3 style: "reset" a prize Pokémon you just got — it's as if you never exchanged
    /// for it (coins back, Pokémon gone) and the hunt counter goes up.
    static func softReset(_ p: Prize, mon id: UUID, in s: inout GameState) -> Bool {
        guard s.buddyID != id, s.pokemon.contains(where: { $0.id == id }) else { return false }
        GameRules.release(id, in: &s)
        guard !s.pokemon.contains(where: { $0.id == id }) else { return false }
        s.gameCorner.coins = min(99_999, s.gameCorner.coins + p.price)
        if let i = s.gameCorner.prizes.lastIndex(of: p.id) { s.gameCorner.prizes.remove(at: i) }
        s.gameCorner.prizeResets[p.id, default: 0] += 1
        return true
    }
}
