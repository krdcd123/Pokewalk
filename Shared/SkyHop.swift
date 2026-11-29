import Foundation

/// Sky Hop — a Doodle Jump–style climb for the Game Corner. Your buddy bounces automatically; tilt (or hold
/// either side of the screen) to steer onto the tiles above. The world is 360 units wide and wraps at the edges;
/// y goes up. Fall off the bottom of the screen and the run is over.
struct SkyHop {
    static let width = 360.0
    static let gravity = -1500.0
    static let bounce = 760.0                    // normal bounce speed (≈190 units high)
    static let springBounce = 1350.0             // Spoink
    static let tileW = 66.0, tileH = 18.0
    static let playerW = 44.0

    enum Kind: Equatable {
        case ball                                // Poké Ball tile
        case great(speed: Double)                // Great Ball tile, slides side to side
        case crumble                             // cracked rock tile: breaks, no bounce
        case cloud                               // one bounce, then it vanishes
    }

    struct Tile: Identifiable {
        let id: Int
        var x: Double, y: Double                 // centre
        var kind: Kind
        var spring = false                       // a Spoink sitting on it
        var gone = false                         // broken / used
        var brokeAt: Double?
    }

    struct Foe: Identifiable {                    // a Zubat flapping about — stomp it or avoid it
        let id: Int
        var x: Double, y: Double
        var vx: Double
        var stomped = false
    }

    struct Coin: Identifiable { let id: Int; var x: Double, y: Double; var taken = false }

    enum Event: Equatable { case bounce, spring, crumble, stomp, coin, fall }

    var x = width / 2, y = 40.0, vx = 0.0, vy = bounce
    var facingRight = true
    var tiles: [Tile] = []
    var foes: [Foe] = []
    var coins: [Coin] = []
    var top = 0.0                                // highest point reached
    var camera = 0.0                             // bottom of the screen, in world units
    var viewHeight = 640.0
    var time = 0.0
    var pickups = 0
    var stomps = 0
    var over = false
    var steer = 0.0                              // −1…1 from tilt / touch
    private var nextID = 0
    private var highestTile = 0.0

    var height: Int { Int(top / 10) }            // the score

    init(viewHeight: Double = 640) {
        self.viewHeight = viewHeight
        tiles.append(Tile(id: newID(), x: Self.width / 2, y: 10, kind: .ball))
        highestTile = 10
        fill()
    }

    private mutating func newID() -> Int { nextID += 1; return nextID }

    /// How far up the climb we are, 0 at the start … 1 when it's as hard as it gets.
    private var difficulty: Double { min(1, top / 25_000) }

    /// Keeps tiles generated a screen above the camera.
    private mutating func fill() {
        while highestTile < camera + viewHeight * 2 {
            let d = difficulty
            let gap = Double.random(in: (40 + 55 * d)...(70 + 95 * d))      // never more than a bounce can reach
            highestTile += gap
            let r = Double.random(in: 0..<1)
            var kind: Kind = .ball
            if r < 0.12 + 0.2 * d { kind = .great(speed: Double.random(in: 50...(90 + 90 * d)) * (Bool.random() ? 1 : -1)) }
            else if r < 0.18 + 0.28 * d { kind = .cloud }
            var t = Tile(id: newID(), x: Double.random(in: Self.tileW / 2...(Self.width - Self.tileW / 2)), y: highestTile, kind: kind)
            if kind == .ball, Double.random(in: 0..<1) < 0.06 { t.spring = true }
            tiles.append(t)
            // decoy crumbly tiles beside the path (they never replace a tile you need)
            if Double.random(in: 0..<1) < 0.15 + 0.25 * d {
                tiles.append(Tile(id: newID(), x: Double.random(in: Self.tileW / 2...(Self.width - Self.tileW / 2)),
                                  y: highestTile - gap * Double.random(in: 0.3...0.7), kind: .crumble))
            }
            if top > 1500, Double.random(in: 0..<1) < 0.03 + 0.06 * d {
                foes.append(Foe(id: newID(), x: Double.random(in: 40...(Self.width - 40)), y: highestTile + gap * 0.5,
                                vx: Double.random(in: 40...90) * (Bool.random() ? 1 : -1)))
            }
            if Double.random(in: 0..<1) < 0.14 {
                coins.append(Coin(id: newID(), x: t.x + Double.random(in: -20...20), y: t.y + Double.random(in: 50...110)))
            }
        }
    }

    mutating func step(_ dt: Double) -> [Event] {
        guard !over else { return [] }
        time += dt
        var events: [Event] = []

        // steering: snappy, like the original, with a little momentum
        let target = steer * 330
        vx += (target - vx) * min(1, dt * 10)
        if abs(vx) > 20 { facingRight = vx > 0 }
        x += vx * dt
        if x < 0 { x += Self.width } else if x > Self.width { x -= Self.width }

        let prevY = y
        vy += Self.gravity * dt
        y += vy * dt

        for i in tiles.indices {
            if case .great(let s) = tiles[i].kind {
                tiles[i].x += s * dt
                if tiles[i].x < Self.tileW / 2 || tiles[i].x > Self.width - Self.tileW / 2 {
                    tiles[i].kind = .great(speed: -s)
                    tiles[i].x = min(max(tiles[i].x, Self.tileW / 2), Self.width - Self.tileW / 2)
                }
            }
        }
        for i in foes.indices where !foes[i].stomped {
            foes[i].x += foes[i].vx * dt
            if foes[i].x < 30 || foes[i].x > Self.width - 30 { foes[i].vx *= -1 }
        }

        // landing: only while falling, feet crossing the top of a tile
        if vy < 0 {
            for i in tiles.indices where !tiles[i].gone {
                let t = tiles[i]
                let topY = t.y + Self.tileH / 2
                guard prevY >= topY, y <= topY, abs(wrapDX(x, t.x)) < (Self.tileW + Self.playerW * 0.6) / 2 else { continue }
                switch t.kind {
                case .crumble:
                    tiles[i].gone = true
                    tiles[i].brokeAt = time
                    events.append(.crumble)
                    continue                     // falls straight through
                case .cloud:
                    tiles[i].gone = true
                    tiles[i].brokeAt = time
                default: break
                }
                y = topY
                if t.spring { vy = Self.springBounce; events.append(.spring) }
                else { vy = Self.bounce; events.append(.bounce) }
                break
            }
        }

        // Zubats: land on one to stomp it (and bounce); touch one any other way and you're knocked out
        for i in foes.indices where !foes[i].stomped {
            let f = foes[i]
            guard abs(wrapDX(x, f.x)) < 30, abs(y + 20 - f.y) < 30 else { continue }
            if vy < 0 && y > f.y - 4 {
                foes[i].stomped = true
                vy = Self.bounce * 1.1
                stomps += 1
                events.append(.stomp)
            } else {
                vy = min(vy, -200)
                over = true
                events.append(.fall)
                return events
            }
        }

        for i in coins.indices where !coins[i].taken {
            if abs(wrapDX(x, coins[i].x)) < 26, abs(y + 20 - coins[i].y) < 28 {
                coins[i].taken = true
                pickups += 1
                events.append(.coin)
            }
        }

        top = max(top, y)
        // the camera only ever goes up
        camera = max(camera, y - viewHeight * 0.42)
        if y < camera - 60 { over = true; events.append(.fall) }

        // tidy away what's fallen off the bottom; make more above
        tiles.removeAll { $0.y < camera - 80 }
        foes.removeAll { $0.y < camera - 80 }
        coins.removeAll { $0.y < camera - 80 }
        fill()
        return events
    }

    /// Horizontal distance across the wrap-around edges.
    private func wrapDX(_ a: Double, _ b: Double) -> Double {
        var d = a - b
        if d > Self.width / 2 { d -= Self.width } else if d < -Self.width / 2 { d += Self.width }
        return d
    }
}

enum SkyHopRules {
    /// A coin per 100 height, plus each coin picked up. Returns (coins, record?).
    @discardableResult
    static func finish(height: Int, pickups: Int, in s: inout GameState) -> (coins: Int, record: Bool) {
        var g = s.gameCorner
        let coins = height / 100 + pickups
        let record = height > g.hopBest
        if record { g.hopBest = height }
        g.hopPlays += 1
        g.coins = min(99_999, g.coins + coins)
        g.coinsEarned += coins
        s.gameCorner = g
        return (coins, record)
    }
}
