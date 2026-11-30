import SwiftUI

extension MoveInfo {
    /// What a move does, worked out from its data (power, accuracy, side effects).
    var effectLines: [String] {
        var out: [String] = []
        let ailments = [1: "paralyse", 2: "put the target to sleep", 3: "freeze", 4: "burn", 5: "poison", 6: "confuse",
                        7: "make the target fall in love", 8: "trap the target", 18: "seed the target (drains HP each turn)"]
        let statNames = [1: "HP", 2: "Attack", 3: "Defense", 4: "Sp. Atk", 5: "Sp. Def", 6: "Speed", 7: "accuracy", 8: "evasiveness"]
        if priority > 0 { out.append("Strikes first (priority +\(priority)).") }
        if priority < 0 { out.append("Moves last (priority \(priority)).") }
        if let a = minHits, let b = maxHits, b > 1 { out.append(a == b ? "Hits \(a) times." : "Hits \(a)–\(b) times.") }
        if let what = ailments[ailment] {
            out.append(ailmentChance > 0 && ailmentChance < 100 ? "\(ailmentChance)% chance to \(what)." : "Will \(what).")
        }
        if !stats.isEmpty {
            let who = targetsUser || (power == nil && target == 7) ? "your" : "the target's"
            let parts = stats.compactMap { s -> String? in
                guard s.count == 2, let n = statNames[s[0]] else { return nil }
                let by = abs(s[1]) >= 2 ? "sharply " : ""
                return "\(by)\(s[1] > 0 ? "raises" : "lowers") \(who) \(n)"
            }
            if !parts.isEmpty {
                let line = parts.joined(separator: ", ")
                out.append((statChance > 0 && statChance < 100 ? "\(statChance)% chance: " : "") + line.prefix(1).uppercased() + line.dropFirst() + ".")
            }
        }
        if flinch > 0 { out.append("\(flinch)% chance to make the target flinch.") }
        if drain > 0 { out.append("Heals you by \(drain)% of the damage dealt.") }
        if drain < 0 { out.append("You take \(-drain)% of the damage dealt as recoil.") }
        if healing > 0 { out.append("Restores \(healing)% of your max HP.") }
        if crit > 0 { out.append("High chance of a critical hit.") }
        if contact { out.append("Makes contact.") }
        if soundMove { out.append("A sound-based move.") }
        return out
    }
}

/// Emerald's own description of each move (from PokéAPI, saved after the first look).
@MainActor
enum MoveText {
    private static var memo: [Int: String] = [:]
    private static let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("move-text")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    static func cached(_ id: Int) -> String? {
        if let m = memo[id] { return m }
        if let s = try? String(contentsOf: dir.appendingPathComponent("\(id).txt"), encoding: .utf8) { memo[id] = s; return s }
        return nil
    }

    static func text(_ id: Int) async -> String? {
        if let c = cached(id) { return c }
        guard let url = URL(string: "https://pokeapi.co/api/v2/move/\(id)/"),
              let (d, _) = try? await URLSession.shared.mirroredData(from: url),
              let json = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let entries = json["flavor_text_entries"] as? [[String: Any]] else { return nil }
        func pick(_ vg: String) -> String? {
            entries.first { ($0["language"] as? [String: Any])?["name"] as? String == "en"
                && ($0["version_group"] as? [String: Any])?["name"] as? String == vg }?["flavor_text"] as? String
        }
        guard let raw = pick("emerald") ?? pick("ruby-sapphire") ?? pick("firered-leafgreen") ?? pick("diamond-pearl") else { return nil }
        let clean = raw.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\u{0C}", with: " ")
            .replacingOccurrences(of: "  ", with: " ")
        memo[id] = clean
        try? clean.write(to: dir.appendingPathComponent("\(id).txt"), atomically: true, encoding: .utf8)
        return clean
    }
}

/// The card shown while you hold a move in battle.
struct MoveInfoCard: View {
    let move: MoveInfo
    var pp: (Int, Int)? = nil
    @State private var text: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(move.name).font(.rounded(20, .black)).foregroundStyle(.white)
                Spacer()
                Text(move.type.displayName.uppercased()).font(.rounded(12, .black)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Capsule().fill(Color(hex: move.type.hex)))
                Text(move.power == nil ? "STATUS" : move.physical ? "PHYSICAL" : "SPECIAL")
                    .font(.rounded(12, .black)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Capsule().fill(.white.opacity(0.18)))
            }
            HStack(spacing: 0) {
                stat("Power", move.power.map(String.init) ?? "—")
                stat("Accuracy", move.accuracy.map { "\($0)%" } ?? "—")
                stat("PP", pp.map { "\($0.0)/\($0.1)" } ?? "\(move.pp)")
            }
            if let text {
                Text(text).font(.rounded(14, .semibold)).foregroundStyle(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(move.effectLines, id: \.self) { line in
                Label(line, systemImage: "circle.fill").labelStyle(BulletStyle())
                    .font(.rounded(13, .semibold)).foregroundStyle(Theme.inkSoft)
            }
        }
        .padding(16)
        .glassCard(22, tint: Color(hex: move.type.hex))
        .task(id: move.id) {
            text = MoveText.cached(move.id)
            if text == nil { text = await MoveText.text(move.id) }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.rounded(18, .black)).foregroundStyle(.white).monospacedDigit()
            Text(label).font(.rounded(11, .bold)).foregroundStyle(Theme.inkSoft)
        }
        .frame(maxWidth: .infinity)
    }

    private struct BulletStyle: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                configuration.icon.font(.system(size: 5)).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                configuration.title
            }
        }
    }
}

/// A battle Pokémon's moves at a glance (holding it in the switch list).
struct BattleMovesPreview: View {
    let mon: BattleMon

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                LocalIcon(speciesID: mon.speciesID, shiny: mon.isShiny).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(mon.name)  Lv. \(mon.level)").font(.rounded(17, .black))
                    Text(mon.fainted ? "Fainted" : "HP \(mon.hp)/\(mon.maxHP)").font(.rounded(13, .bold))
                        .foregroundStyle(mon.fainted ? .red : .secondary)
                }
            }
            ForEach(Array(mon.moves.enumerated()), id: \.offset) { _, m in
                let i = m.info
                HStack(spacing: 8) {
                    Text(i.type.displayName.uppercased()).font(.rounded(10, .black)).foregroundStyle(.white)
                        .frame(width: 66).padding(.vertical, 3)
                        .background(Capsule().fill(Color(hex: i.type.hex)))
                    Text(i.name).font(.rounded(15, .heavy))
                    Spacer()
                    Text(i.power.map { "Pow \($0)" } ?? "Status").font(.rounded(12, .bold)).foregroundStyle(.secondary)
                    Text("PP \(m.pp)/\(m.maxPP)").font(.rounded(12, .bold)).monospacedDigit()
                }
            }
        }
        .padding(16)
        .frame(width: 330)
    }
}
