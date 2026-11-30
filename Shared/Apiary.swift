import Foundation

/// The Beekeeper's honey grove, next door to the Garden. Honey trees slowly fill with Honey. Bug-type
/// Pokémon from your boxes can work on a tree — up to three each — and make it fill faster. Each worker's
/// nature gives it an attribute (the Ranch's system: Strong, Sturdy, Swift, Clever, Lucky, Steady).
/// Honey is what bait and lures are crafted with.
struct Apiary: Codable, Equatable, Hashable {
    var trees: [HoneyTree] = (0..<Apiary.startTrees).map { HoneyTree(id: $0) }
    var workers: [UUID] = []                            // old saves only (workers now belong to a tree)
    var collected = 0                                   // lifetime Honey (for fun / achievements)
    var version = 3                                     // 1: up to six trees · 2: workers shared by every tree

    static let startTrees = 1
    static let maxTrees = 3
    static let workersPerTree = 3
    /// Price of tree number n+1 (index 1 = the 2nd tree). Trees are bought in order.
    static func treePrice(_ index: Int) -> Int { [0, 6_000, 15_000][min(2, max(0, index))] }
    /// What the old six-tree grove charged for trees 4–6 (refunded when it went down to three).
    static let oldPrices = [3: 6_000, 4: 14_000, 5: 30_000]

    /// Every Pokémon working here, on any tree.
    var allWorkers: [UUID] { trees.flatMap(\.workers) }
    func tree(of worker: UUID) -> Int? { trees.first { $0.workers.contains(worker) }?.id }

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        trees = (try? c.decodeIfPresent([HoneyTree].self, forKey: .trees)) ?? Apiary().trees
        workers = (try? c.decodeIfPresent([UUID].self, forKey: .workers)) ?? []
        collected = (try? c.decodeIfPresent(Int.self, forKey: .collected)) ?? 0
        version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
    }
}

struct HoneyTree: Codable, Equatable, Hashable, Identifiable {
    var id: Int
    var stock = 0.0                 // Honey in it at `since`
    var since = Date()
    var workers: [UUID] = []        // Bug types working on this tree (up to 3)

    init(id: Int, stock: Double = 0, since: Date = Date(), workers: [UUID] = []) {
        self.id = id; self.stock = stock; self.since = since; self.workers = workers
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(Int.self, forKey: .id)) ?? 0
        stock = (try? c.decode(Double.self, forKey: .stock)) ?? 0
        since = (try? c.decode(Date.self, forKey: .since)) ?? Date()
        workers = (try? c.decodeIfPresent([UUID].self, forKey: .workers)) ?? []
    }
}

struct ApiaryBonuses: Equatable {
    var rate = 0.0                       // Honey per hour (one tree)
    var capacity = 3                     // Honey the tree holds
    var cleverChance = 0.0               // chance of a bonus Honey when collecting
    var luckyChance = 0.0                // chance of a berry (pollen!) when collecting
    var counts: [RanchAttribute: Int] = [:]
    var workers = 0

    var hoursPerHoney: Double { rate > 0 ? 1 / rate : .infinity }
}

enum ApiaryRules {
    /// A tree on its own makes one Honey every 8 hours.
    static let baseRate = 1.0 / 8

    /// Only Bug types keep bees.
    static func canWork(_ types: [PokeType]) -> Bool { types.contains(.bug) }

    /// One tree's bonuses from the (natures of the) Bug types working on it.
    static func bonuses(natures: [String]) -> ApiaryBonuses {
        var b = ApiaryBonuses()
        var mult = 1.0
        for n in natures {
            let a = RanchAttribute.of(nature: n)
            b.counts[a, default: 0] += 1
            mult += 0.35                                   // every worker
            switch a {
            case .strong: mult += 0.25
            case .steady: mult += 0.10
            case .swift: mult += 0.15
            default: break
            }
        }
        b.workers = natures.count
        b.rate = baseRate * mult
        b.capacity = 3 + natures.count                     // each worker adds room for one more Honey
        b.cleverChance = min(0.6, 0.15 * Double(b.counts[.clever] ?? 0))
        b.luckyChance = min(0.5, 0.10 * Double(b.counts[.lucky] ?? 0))
        return b
    }

    /// Honey in a tree right now.
    static func honey(_ t: HoneyTree, _ b: ApiaryBonuses, now: Date = .now) -> Double {
        min(Double(b.capacity), t.stock + max(0, now.timeIntervalSince(t.since)) / 3600 * b.rate)
    }

    /// When a tree next has another whole Honey (nil if it's full).
    static func nextHoney(_ t: HoneyTree, _ b: ApiaryBonuses, now: Date = .now) -> Date? {
        let h = honey(t, b, now: now)
        guard h < Double(b.capacity), b.rate > 0 else { return nil }
        let need = floor(h) + 1 - h
        return now.addingTimeInterval(need / b.rate * 3600)
    }

    /// Before a tree's workers change: lock in what it has made at the old rate.
    static func settle(_ t: inout HoneyTree, _ b: ApiaryBonuses, now: Date = .now) {
        t.stock = honey(t, b, now: now)
        t.since = now
    }

    struct Collected { var honey = 0; var bonusHoney = 0; var berry: String? }

    /// Takes the whole Honey out of a tree (any part-made Honey stays in it).
    static func collect(tree id: Int, bonuses b: ApiaryBonuses, sturdy: Set<UUID>,
                        in s: inout GameState, now: Date = .now) -> Collected? {
        guard let i = s.apiary.trees.firstIndex(where: { $0.id == id }) else { return nil }
        let h = honey(s.apiary.trees[i], b, now: now)
        let whole = Int(floor(h))
        guard whole > 0 else { return nil }
        var out = Collected(honey: whole)
        s.apiary.trees[i].stock = h - Double(whole)
        s.apiary.trees[i].since = now
        if Double.random(in: 0..<1) < b.cleverChance { out.bonusHoney = 1 }
        if Double.random(in: 0..<1) < b.luckyChance { out.berry = ItemCatalog.berries.randomElement() }
        let total = out.honey + out.bonusHoney
        s.bag["honey", default: 0] += total
        if let berry = out.berry { s.bag[berry, default: 0] += 1 }
        s.apiary.collected += total
        // the tree's workers get fonder of you (Sturdy ones twice as much)
        for w in s.apiary.trees[i].workers {
            if let j = s.index(of: w) { s.pokemon[j].friendship = min(255, s.pokemon[j].friendship + (sturdy.contains(w) ? 2 : 1)) }
        }
        return out
    }

    @discardableResult
    static func buyTree(in s: inout GameState) -> Bool {
        let n = s.apiary.trees.count
        guard n < Apiary.maxTrees, s.money >= Apiary.treePrice(n) else { return false }
        s.money -= Apiary.treePrice(n)
        s.apiary.trees.append(HoneyTree(id: n, stock: 0, since: .now))
        return true
    }

    /// Old saves: six trees → one (Honey waiting goes to the Bag, bought trees refunded); workers shared by
    /// the whole grove → up to three Bug types on the first tree (anyone else goes back to the PC).
    /// Returns the Pokémon that need a box slot again.
    static func migrate(_ s: inout GameState, now: Date = .now) -> [UUID] {
        var backToBox: [UUID] = []
        if s.apiary.version < 2 {
            let b = bonuses(natures: [])
            for t in s.apiary.trees where t.id >= Apiary.startTrees {
                let whole = Int(floor(honey(t, b, now: now)))
                if whole > 0 { s.bag["honey", default: 0] += whole }
                s.money += Apiary.oldPrices[t.id] ?? 0
            }
            s.apiary.trees = Array(s.apiary.trees.filter { $0.id < Apiary.startTrees }.prefix(Apiary.startTrees))
            if s.apiary.trees.isEmpty { s.apiary.trees = [HoneyTree(id: 0)] }
        }
        if s.apiary.version < 3 {
            var placed = 0
            for w in s.apiary.workers {
                guard let mon = s.mon(w), !s.partyIDs.contains(w) else { continue }
                if canWork(mon.species.types), placed < Apiary.workersPerTree, !s.apiary.trees.isEmpty {
                    s.apiary.trees[0].workers.append(w)
                    placed += 1
                } else {
                    backToBox.append(w)
                }
            }
            s.apiary.workers = []
        }
        s.apiary.version = 3
        return backToBox
    }
}
