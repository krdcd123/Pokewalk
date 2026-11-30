import SwiftUI

/// Activities › Crafting: turn berries and Honey (from the Beekeeper in the Garden) into bait for fishing and
/// lures that draw wild Pokémon to you.
struct CraftingView: View {
    @EnvironmentObject private var store: GameStore
    @State private var crafting: Recipe?

    struct Recipe: Identifiable { let lure: Bool; var id: Bool { lure } }

    private var honey: Int { store.state.bag["honey"] ?? 0 }
    private var berries: Int { ItemCatalog.berries.reduce(0) { $0 + (store.state.bag[$1] ?? 0) } }
    private var made: [(key: String, count: Int)] {
        store.state.bag.filter { Fishing.isBait($0.key) || Fishing.isLure($0.key) }
            .map { ($0.key, $0.value) }
            .sorted { (Fishing.isLure($0.key) ? 1 : 0, Fishing.baitBerries($0.key) ?? Fishing.lureBerries($0.key) ?? 0)
                    < (Fishing.isLure($1.key) ? 1 : 0, Fishing.baitBerries($1.key) ?? Fishing.lureBerries($1.key) ?? 0) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // what you've got to craft with
                HStack(spacing: 12) {
                    supply("honey", "\(honey)", "Honey")
                    Divider().frame(height: 40).overlay(.white.opacity(0.2))
                    supply(ItemCatalog.berries.first { (store.state.bag[$0] ?? 0) > 0 } ?? "oran-berry", "\(berries)", "Berries")
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .glassCard(22)

                if honey == 0 {
                    Label("Get Honey from the Beekeeper: open the Garden and swipe past your gardens to the honey trees.",
                          systemImage: "info.circle.fill")
                        .font(.rounded(13, .bold)).foregroundStyle(Theme.inkSoft)
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard(18)
                }

                recipe(lure: false,
                       title: "Bait",
                       text: "For fishing with the Fishing Rod. More berries → more bites and rarer fish; mostly one flavour → certain fish bite more.",
                       cost: "1 Honey + 1–\(Fishing.maxBerries) berries (big bait takes up to \(Fishing.honeyCost(berries: Fishing.maxBerries, lure: false)) Honey)")
                recipe(lure: true,
                       title: "Lure",
                       text: "Set it and after 30 minutes a wild Pokémon is drawn to you. More berries → rarer and higher-level; a flavour favours certain types.",
                       cost: "2 Honey + 1–\(Fishing.maxBerries) berries (big lures take up to \(Fishing.honeyCost(berries: Fishing.maxBerries, lure: true)) Honey)")

                if !made.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Crafted").font(.rounded(17, .heavy)).foregroundStyle(.white)
                        ForEach(made, id: \.key) { item in
                            HStack(spacing: 10) {
                                ItemSprite(key: item.key).frame(width: 28, height: 28)
                                Text(Dex.itemName(item.key)).font(.rounded(14, .heavy)).foregroundStyle(.white)
                                Spacer()
                                Text("×\(item.count)").font(.rounded(14, .heavy)).foregroundStyle(Theme.inkSoft)
                            }
                        }
                        Text("Use them from the Bag: bait in Key Items › Fishing Rod, lures in Items.")
                            .font(.rounded(12, .semibold)).foregroundStyle(Theme.inkSoft)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(22)
                }
            }
            .padding()
        }
        .sheet(item: $crafting) { BerryMixSheet(lure: $0.lure) }
    }

    private func supply(_ key: String, _ value: String, _ label: String) -> some View {
        HStack(spacing: 10) {
            ItemSprite(key: key).frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.rounded(22, .black)).foregroundStyle(.white).monospacedDigit()
                Text(label).font(.rounded(12, .bold)).foregroundStyle(Theme.inkSoft)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func recipe(lure: Bool, title: String, text: String, cost: String) -> some View {
        let need = Fishing.honeyCost(berries: 1, lure: lure)
        let can = honey >= need && berries > 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ItemSprite(key: lure ? Fishing.lureKey(berries: 4) : Fishing.baitKey(berries: 4)).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.rounded(18, .black)).foregroundStyle(.white)
                    Text(cost).font(.rounded(12, .heavy)).foregroundStyle(Color(hex: 0xE8A02A))
                }
                Spacer()
            }
            Text(text).font(.rounded(13, .semibold)).foregroundStyle(Theme.inkSoft)
            Button {
                SoundKit.shared.play(.select)
                crafting = Recipe(lure: lure)
            } label: {
                Label(can ? "Craft \(title.lowercased())…" : (berries == 0 ? "Need berries" : "Need \(need) Honey"),
                      systemImage: "hammer.fill")
                    .font(.rounded(15, .heavy)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .glassCapsule(tint: can ? Theme.teal : nil, interactive: true)
            }
            .buttonStyle(.plain)
            .disabled(!can)
        }
        .padding(14)
        .glassCard(22)
    }
}
