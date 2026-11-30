import Foundation

/// The Beekeeper's honey grove, next door to the Garden. Honey trees slowly fill with Honey; box Pokémon
/// working here speed that up. Each worker's nature gives it an attribute (the Ranch's system: Strong, Sturdy,
/// Swift, Clever, Lucky, Steady) and its types decide how good a beekeeper it is (Bug best, then Grass, Flying).
/// Honey is what bait and lures are crafted with.
struct Apiary: Codable, Equatable, Hashable {
    var trees: [HoneyTree] = (0..<Apiary.startTrees).map { HoneyTree(id: $0) }
    var workers: [UUID] = []
    var collected = 0                                   // lifetime Honey (for fun / achievements)
    var version = 2                                     // 1: saves from when there were up to 6 trees

    static let startTrees = 1
    static let maxTrees = 3
    static let maxWorkers = 6
    /// Price of tree number n+1 (index 1 = the 2nd tree). Trees are bought in order.
    static func treePrice(_ index: Int) -> Int { [0, 6_000, 15_000][min(2, max(0, index))] }
    /// What the old six-tree grove charged for trees 4–6 (refunded when it went down to three).
    static let oldPrices = [3: 6_000, 4: 14_000, 5: 30_000]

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
}

/// How good a beekeeper a Pokémon is, from its types.
enum BeeAffinity {
    static func of(_ types: [PokeType]) -> Double {
        types.map { t -> Double in
            switch t {
            case .bug: return 0.35
            case .grass: return 0.20
            case .flying: return 0.12
            default: return 0.05
            }
        }.max() ?? 0.05
    }
    static func label(_ types: [PokeType]) -> String {
        if types.contains(.bug) { return "Natural beekeeper" }
        if types.contains(.grass) { return "Flower friend" }
        if types.contains(.flying) { return "Swift flyer" }
        return "Helper"
    }
}

struct ApiaryBonuses: Equatable {
    var rate = 0.0                       // Honey per tree per hour
    var capacity = 3                     // Honey a tree holds
    var cleverChance = 0.0               // chance of a bonus Honey when collecting
    var luckyChance = 0.0                // chance of a berry (pollen!) when collecting
    var counts: [RanchAttribute: Int] = [:]
    var bugs = 0

    var hoursPerHoney: Double { rate > 0 ? 1 / rate : .infinity }
}

enum ApiaryRules {
    /// A tree on its own makes one Honey every 8 hours.
    static let baseRate = 1.0 / 8

    static func bonuses(workers: [(types: [PokeType], nature: String)]) -> ApiaryBonuses {
        var b = ApiaryBonuses()
        var mult = 1.0
        for w in workers {
            let a = RanchAttribute.of(nature: w.nature)
            b.counts[a, default: 0] += 1
            mult += BeeAffinity.of(w.types)
            switch a {
            case .strong: mult += 0.25
            case .steady: mult += 0.10
            case .swift: mult += 0.15
            default: break
            }
            if w.types.contains(.bug) { b.bugs += 1 }
        }
        b.rate = baseRate * mult
        // A hive of Bug types: trees hold more
        b.capacity = 3 + (b.bugs >= 2 ? 1 : 0) + (b.bugs >= 4 ? 2 : 0)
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

    /// Before the workers change: lock in what each tree has made at the old rate.
    static func settle(_ a: inout Apiary, _ b: ApiaryBonuses, now: Date = .now) {
        for i in a.trees.indices {
            a.trees[i].stock = honey(a.trees[i], b, now: now)
            a.trees[i].since = now
        }
    }

    struct Collected { var honey = 0; var bonusHoney = 0; var berry: String? }

    /// Takes the whole Honey out of a tree (any part-made Honey stays in it).
    static func collect(tree id: Int, workers: [UUID], bonuses b: ApiaryBonuses, sturdy: Set<UUID>,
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
        // the workers get fonder of you (Sturdy ones twice as much)
        for w in workers {
            if let j = s.index(of: w) { s.pokemon[j].friendship = min(255, s.pokemon[j].friendship + (sturdy.contains(w) ? 2 : 1)) }
        }
        return out
    }

    /// Old saves (three free trees, up to six): back to one tree to start, as the grove is now. Honey waiting
    /// in the removed trees goes to the Bag, and bought trees are refunded.
    static func migrate(_ s: inout GameState, bonuses b: ApiaryBonuses, now: Date = .now) {
        guard s.apiary.version < 2 else { return }
        for t in s.apiary.trees where t.id >= Apiary.startTrees {
            let whole = Int(floor(honey(t, b, now: now)))
            if whole > 0 { s.bag["honey", default: 0] += whole }
            s.money += Apiary.oldPrices[t.id] ?? 0
        }
        s.apiary.trees = Array(s.apiary.trees.filter { $0.id < Apiary.startTrees }.prefix(Apiary.startTrees))
        if s.apiary.trees.isEmpty { s.apiary.trees = [HoneyTree(id: 0)] }
        s.apiary.version = 2
    }

    @discardableResult
    static func buyTree(in s: inout GameState) -> Bool {
        let n = s.apiary.trees.count
        guard n < Apiary.maxTrees, s.money >= Apiary.treePrice(n) else { return false }
        s.money -= Apiary.treePrice(n)
        s.apiary.trees.append(HoneyTree(id: n, stock: 0, since: .now))
        return true
    }
}
