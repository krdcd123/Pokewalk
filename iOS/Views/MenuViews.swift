import SwiftUI
import UniformTypeIdentifiers

// MARK: - Main menu

extension Notification.Name {
    /// Posted the moment the map's menu panel starts closing.
    static let menuPanelClosing = Notification.Name("menuPanelClosing")
}

struct MainMenuView: View {
    @EnvironmentObject private var store: GameStore
    var close: () -> Void = {}

    enum Dest: Hashable {
        case pc, dex, bag, shop, journal, trainer, garden, ranch, frontier, achievements, settings, summary(UUID)
    }

    private struct Item: Identifiable { let dest: Dest; let title: String; let symbol: String; var id: String { title } }
    private let items: [Item] = [
        .init(dest: .pc, title: "Pokémon", symbol: "square.grid.3x3.fill"),
        .init(dest: .dex, title: "Pokédex", symbol: "book.closed.fill"),
        .init(dest: .bag, title: "Bag", symbol: "bag.fill"),
        .init(dest: .shop, title: "Poké Mart", symbol: "cart.fill"),
        .init(dest: .journal, title: "Journal", symbol: "map.fill"),
        .init(dest: .trainer, title: "Trainer", symbol: "person.text.rectangle.fill"),
        .init(dest: .garden, title: "Activities", symbol: "house.lodge.fill"),
    ]

    @State private var path: [Dest] = []

    @ToolbarContentBuilder private var menuTitleBar: some ToolbarContent {
        ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }   // no centred title
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .topBarLeading) { menuTitle }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading) { menuTitle }
        }
        ToolbarItem(placement: .topBarTrailing) {
            NavigationLink(value: Dest.achievements) {
                Image(systemName: "trophy.fill").font(.system(size: 17, weight: .bold))
                    .overlay(alignment: .topTrailing) {
                        // red dot: achievements ready to collect
                        if !Achievements.ready(store.state).isEmpty {
                            Circle().fill(.red).frame(width: 9, height: 9).offset(x: 4, y: -3)
                        }
                    }
            }
            .accessibilityLabel(Achievements.ready(store.state).isEmpty ? "Achievements" : "Achievements, rewards to collect")
        }
        ToolbarItem(placement: .topBarTrailing) {
            NavigationLink(value: Dest.settings) {
                Image(systemName: "gearshape.fill").font(.system(size: 17, weight: .bold))
            }
            .accessibilityLabel("Settings")
        }
    }

    private var menuTitle: some View {
        Text("Menu").font(.system(size: 32, weight: .bold)).foregroundStyle(.white)
            .fixedSize()
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 14) {
                    Color.clear.frame(height: 14)      // a bit more room under the title, so the tiles sit lower
                    if let buddy = store.state.buddy {
                        NavigationLink(value: Dest.summary(buddy.id)) { BuddyHeader(mon: buddy) }
                            .buttonStyle(.press)
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 16) {
                        // the Battle Frontier joins the menu once you're Champion
                        let tiles = items + (FrontierRules.canBuild(store.state)
                            ? [Item(dest: .frontier, title: "Battle Frontier", symbol: "building.columns.fill")] : [])
                        ForEach(tiles) { item in
                            let title = item.title, symbol = item.symbol
                            NavigationLink(value: item.dest) {
                                VStack(spacing: 10) {
                                    Image(systemName: symbol).font(.system(size: 28, weight: .bold)).foregroundStyle(Theme.tealDark)
                                    Text(title).font(.rounded(17, .black)).foregroundStyle(.white)
                                }
                                .frame(maxWidth: .infinity).frame(height: 124)
                                .contentShape(RoundedRectangle(cornerRadius: 24))
                                .glassCard(24)
                            }
                            .buttonStyle(.press)
                        }
                    }
                }
                .padding()
                // Fade the menu out while a screen slides in over it (the panel is see-through)
                .opacity(path.isEmpty ? 1 : 0)
                .animation(.easeInOut(duration: 0.22), value: path.isEmpty)
            }
            .navigationTitle("Menu")
            .navigationBarTitleDisplayMode(.inline)
            // "Menu" and the Settings cog share the title bar's row. (The bar stays visible — hiding it here
            // made the next screen jump down when its own bar appeared after sliding in.)
            .toolbar { menuTitleBar }
            .glassScreen(transparent: true)
            // The PC's closing sound plays the moment you leave it, not after the slide finishes
            .onChange(of: path) { old, new in
                if old.contains(.pc) && !new.contains(.pc) { SoundKit.shared.play(.closePC) }
                // Opening a menu tile (the PC and Pokédex play their own opening sounds)
                if new.count > old.count, let d = new.last {
                    switch d {
                    case .trainer: SoundKit.shared.play(.trainerCard)
                    case .pc, .dex: break
                    default: SoundKit.shared.play(.select)
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .menuPanelClosing)) { _ in
                if path.contains(.pc) { SoundKit.shared.play(.closePC) }
            }
            .navigationDestination(for: Dest.self) { d in
                switch d {
                case .pc: PCView()
                case .dex: PokedexView()
                case .bag: BagView()
                case .shop: ShopView()
                case .journal: JournalView()
                case .trainer: TrainerCardView()
                case .garden: ActivitiesView(tab: .garden)
                case .ranch: ActivitiesView(tab: .ranch)
                case .frontier: BattleFrontierHub().navigationTitle("Battle Frontier").glassScreen(transparent: true)
                case .achievements: AchievementsView()
                case .settings: SettingsView()
                case .summary(let id): SummaryView(pokemonID: id)
                }
            }
        }
    }
}

/// Buddy card at the top of the menu: animated sprite, name, level, Exp, steps and distance together.
struct BuddyHeader: View {
    let mon: OwnedPokemon

    var body: some View {
        let tint = Color(mon.species.primaryType)
        HStack(spacing: 14) {
            AnimatedSprite(speciesID: mon.speciesID, shiny: mon.isShiny)
                .frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(mon.name).font(.rounded(22, .black)).lineLimit(1)
                    Text(mon.gender.symbol).font(.rounded(15, .heavy))
                    Spacer(minLength: 4)
                    Text("Lv \(mon.level)").font(.rounded(16, .heavy)).foregroundStyle(Theme.tealDark)
                }
                ExpBar(progress: mon.levelProgress, tint: tint, height: 8)
                Text("\(mon.expToNext.formatted()) Exp to next level").font(.rounded(12)).foregroundStyle(Theme.inkSoft)
                HStack(spacing: 14) {
                    Label(mon.stepsWalked.formatted(), systemImage: "figure.walk")
                    Label(Distance.text(mon.metersWalked), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Theme.inkSoft)
                }
                .font(.rounded(13, .heavy))
            }
        }
        .padding(14)
        .foregroundStyle(.white)
        .glassCard(26, tint: tint)
    }
}

// MARK: - Pokédex

struct PokedexView: View {
    @State private var playedOpen = false
    @EnvironmentObject private var store: GameStore
    @State private var filter = 0
    @State private var gen = 0
    @State private var selected: Species?

    @State private var search = ""

    private var list: [Species] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return Dex.all.filter { sp in
            if !q.isEmpty {
                // Only Pokémon you've met: caught ones by name or number, seen-only ones by number
                let caught = store.state.dexCaught.contains(sp.id), seen = store.state.dexSeen.contains(sp.id)
                guard seen || caught else { return false }
                let num = String(sp.id), padded = String(format: "%03d", sp.id)
                let byNumber = num.hasPrefix(q.trimmingCharacters(in: CharacterSet(charactersIn: "#no. "))) || padded.hasPrefix(q)
                let byName = caught && sp.name.lowercased().contains(q)
                if !(byNumber || byName) { return false }
            }
            return (gen == 0 || sp.generation == gen) &&
            (filter == 0 || (filter == 1 ? store.state.dexCaught.contains(sp.id)
                                          : store.state.dexSeen.contains(sp.id) && !store.state.dexCaught.contains(sp.id)))
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Picker("Show", selection: $filter) {
                    Text("All").tag(0); Text("Caught").tag(1); Text("Seen").tag(2)
                }.pickerStyle(.segmented)
                Picker("Generation", selection: $gen) {
                    Text("All gens").tag(0)
                    ForEach(1...3, id: \.self) { Text("Gen \($0)").tag($0) }
                }.pickerStyle(.segmented)
                Text("Caught \(store.state.dexCaught.count) · Seen \(store.state.dexSeen.count) · of \(Dex.count)")
                    .font(.rounded(13, .heavy)).foregroundStyle(Theme.inkSoft)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(list) { sp in
                        let caught = store.state.dexCaught.contains(sp.id)
                        let seen = store.state.dexSeen.contains(sp.id)
                        Button { if seen { selected = sp } } label: {
                            VStack(spacing: 2) {
                                if caught {
                                    AnimatedSprite(speciesID: sp.id, kind: .icons).frame(height: 34)
                                } else if seen {
                                    // Seen but not caught: just its silhouette
                                    AnimatedSprite(speciesID: sp.id, kind: .icons).frame(height: 34)
                                        .brightness(-1).opacity(0.75)
                                } else {
                                    Image(systemName: "questionmark").font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(Theme.inkSoft).frame(height: 34)
                                }
                                Text(String(format: "%03d", sp.id)).font(.rounded(10, .heavy)).foregroundStyle(Theme.inkSoft)
                                Text(caught ? sp.name : "???").font(.rounded(11, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .glassCard(14)
                        }
                        .buttonStyle(.press)
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Pokédex")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Pokémon you've met")
        .onAppear { if !playedOpen { playedOpen = true; SoundKit.shared.play(.dexOpen) } }
        .glassScreen()
        .navigationDestination(item: $selected) { DexEntryView(species: $0) }
    }
}

// MARK: - Bag

struct BagView: View {
    enum Pocket: String, CaseIterable, Identifiable {
        case balls = "Balls", berries = "Berries", items = "Items", candies = "Candies", key = "Key"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .balls: return "circle.circle.fill"
            case .berries: return "leaf.fill"
            case .items: return "bag.fill"
            case .candies: return "sparkles"
            case .key: return "key.fill"
            }
        }
        static func of(_ key: String) -> Pocket {
            if key == Fishing.rodKey || EvolutionShop.isEvolutionItem(key) || RanchTickets.isTicket(key)
                || key == Achievements.shinyCharm || key == "oval-charm" { return .key }
            if Fishing.isBait(key) || Fishing.isLure(key) { return .items }
            if ItemCatalog.isBerry(key) { return .berries }
            if key == "rare-candy" || ExpCandy.exp(key) != nil { return .candies }
            return .items
        }
    }

    @State private var openItem: String?
    @State private var pocket: Pocket = .balls
    @State private var fished: PendingEncounter?
    @State private var mixing: MixRequest?
    @State private var selling: SellRequest?
    @State private var rowDragAt = Date.distantPast
    @EnvironmentObject private var store: GameStore

    private func keys(in p: Pocket) -> [String] {
        let all = store.state.bag.filter { $0.value > 0 }.keys.filter { Pocket.of($0) == p }
        if p == .candies {
            let order = ["rare-candy"] + ExpCandy.all.map(\.key)
            return all.sorted { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }
        }
        return all.sorted { Dex.itemName($0) < Dex.itemName($1) }
    }

    var body: some View {
        List {
            Section {
                Picker("Pocket", selection: $pocket) {
                    ForEach(Pocket.allCases) { p in
                        Label(p.rawValue, systemImage: p.icon).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }

            // Items working right now (Repel, Energy Root, Lucky Egg…)
            let effects = store.state.effects.filter { $0.active(at: .now) }
            if !effects.isEmpty {
                Section {
                    ForEach(effects) { e in ActiveEffectRow(effect: e).glassRow() }
                } header: { Text("In effect") }
            }

            if pocket == .balls {
                Section {
                    ForEach(BallKind.allCases.filter { $0.isStepBall || store.state.balls[$0, default: 0] > 0 }) { k in
                        HStack(spacing: 12) {
                            ItemSprite(key: k.itemKey).frame(width: 30, height: 30)
                            VStack(alignment: .leading) {
                                Text(k.name).font(.rounded(16, .heavy))
                                Text(k.effect).font(.rounded(12)).foregroundStyle(Theme.inkSoft)
                            }
                            Spacer()
                            Text("×\(store.state.balls[k, default: 0])").font(.rounded(16, .heavy))
                        }
                        .glassRow()
                    }
                } footer: {
                    Text("A Poké Ball every \(store.state.settings.ballSteps.formatted()) steps (every 10th is a Great Ball, every 50th an Ultra Ball). Rarer balls turn up as items, or buy them at the Poké Mart.")
                }
            } else {
                if pocket == .berries { BaitMaker { mixing = MixRequest(lure: $0) } }
                if pocket == .key, (store.state.bag[Fishing.rodKey] ?? 0) > 0 {
                    Section {
                        FishingRodRow { fished = $0 }.glassRow()
                    } footer: {
                        Text("After a bite you can cast again in 20 minutes (no wait if nothing bites). Bait made from more berries gets more bites and rarer Pokémon (Dratini, Gyarados, Feebas…).")
                    }
                }
                Section {
                    let list = keys(in: pocket).filter { $0 != Fishing.rodKey }
                    if list.isEmpty && !(pocket == .key && (store.state.bag[Fishing.rodKey] ?? 0) > 0) {
                        Text(emptyText).foregroundStyle(Theme.inkSoft).glassRow()
                    }
                    ForEach(list, id: \.self) { key in
                        BagItemRow(key: key, expanded: openItem == key) {
                            withAnimation(.snappy) { openItem = openItem == key ? nil : key }
                        }
                        .glassRow()
                        // Swipe left to sell (asks how many first); such a swipe doesn't change pocket
                        .modifier(SwipeToSell(enabled: ItemCatalog.price(key) != nil,
                                              onDrag: { rowDragAt = .now },
                                              onSell: {
                                                  UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                                  selling = SellRequest(key: key)
                                              }))
                    }
                } footer: {
                    Text(footerText)
                }
            }
        }
        .animation(.snappy, value: pocket)
        .onChange(of: pocket) { _, _ in SoundKit.shared.play(.select) }
        // Swipe left / right to flip between pockets
        .simultaneousGesture(
            DragGesture(minimumDistance: 30).onEnded { v in
                let dx = v.translation.width, dy = v.translation.height
                guard abs(dx) > 70, abs(dx) > abs(dy) * 1.8,
                      Date().timeIntervalSince(rowDragAt) > 0.6 else { return }
                let all = Pocket.allCases
                guard let i = all.firstIndex(of: pocket) else { return }
                let next = dx < 0 ? min(all.count - 1, i + 1) : max(0, i - 1)
                guard next != i else { return }
                SoundKit.shared.play(.select)
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.snappy) { pocket = all[next]; openItem = nil }
            }
        )
        .navigationTitle("Bag")
        .glassScreen()
        .fullScreenCover(item: $fished) { SafariView(wild: $0) }
        .sheet(item: $mixing) { BerryMixSheet(lure: $0.lure) }
        .sheet(item: $selling) { SellSheet(key: $0.key) }
    }

    private var emptyText: String {
        switch pocket {
        case .berries: return "No berries yet. Grow them in the Garden (Menu › Garden) — the Aroma Lady gives you one a day to start."
        case .candies: return "No candies yet. Your buddy picks up Exp. Candies as you walk; take them from its Summary."
        case .key: return "No key items yet. A Fishing Rod is sold at the Poké Mart."
        default: return "Nothing yet — keep walking!"
        }
    }

    private var footerText: String {
        switch pocket {
        case .berries: return "Grow more in the Garden: plant one and pick 1–3 a day later. Your party can also pick them up on walks. Throw them in wild encounters so the Pokémon stays longer, or give one to a Pokémon to make it friendlier."
        case .candies: return "Rare Candies raise a level; Exp. Candies give Exp. Each party Pokémon tries to pick something up every 1,500 steps."
        case .key: return "The Fishing Rod is never used up. Evolution items and tickets are used once (evolution items sell for ₽6,000)."
        default: return "An item every \(store.state.settings.itemSteps.formatted()) steps: evolution stones, Link Cables, held items, bitter herbs and valuables to sell. Tap one to use or sell it."
        }
    }
}

// MARK: - Trainer card (Liquid Glass, inspired by the Hoenn trainer card)

struct TrainerCardView: View {
    @EnvironmentObject private var store: GameStore
    var popup = false
    @State private var totalMeters: Double = 0
    @State private var totalSteps: Int = 0

    private let gold = Color(hex: 0xF2CC4A)
    @State private var showingBack = false
    @State private var flipScale: CGFloat = 1

    private var stars: Int {
        let s = store.state
        return [s.dexCaught.count >= 100, s.dexCaught.count >= Dex.count, s.lifetimeSteps >= 1_000_000,
                s.pokemon.contains(where: \.isShiny)].filter { $0 }.count
    }

    var body: some View {
        if popup {
            card
        } else {
            ScrollView { card.padding(16).padding(.top, 20) }
                .navigationTitle("Trainer")
                .glassScreen()
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Capsule().fill(gold).frame(width: 4, height: 15)
                Text(label).font(.system(size: 15, weight: .heavy, design: .monospaced)).foregroundStyle(.white.opacity(0.75))
                Spacer(minLength: 6)
                Text(value).font(.system(size: 16, weight: .heavy, design: .monospaced)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            Rectangle().fill(.white.opacity(0.18)).frame(height: 1)
        }
    }

    /// Tap the card to flip it over: the back has your stamp card. (It flips by squashing sideways rather than
    /// turning in 3D — Liquid Glass flickers when it's rotated in 3D. Only one side is drawn at a time, and
    /// the back takes the front's size.)
    private var card: some View {
        ZStack {
            if showingBack {
                cardFront.hidden()
                    .overlay { cardBack }
            } else {
                cardFront
            }
        }
        .scaleEffect(x: flipScale, y: 1)
        .contentShape(Rectangle())
        .onTapGesture { flip() }
    }

    private func flip() {
        SoundKit.shared.play(.trainerCard)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task { @MainActor in
            withAnimation(.easeIn(duration: 0.16)) { flipScale = 0.01 }
            try? await Task.sleep(for: .milliseconds(170))
            showingBack.toggle()
            withAnimation(.easeOut(duration: 0.2)) { flipScale = 1 }
        }
    }

    /// The back: this week's stamp card — Day 1–7 boxes with their rewards; stamped days get a red Poké Ball.
    private var cardBack: some View {
        let t = store.state.trainer
        let accent = Color(hex: t.style.cardHex)
        let done = DailyStamps.stampedThisWeek(store.state)
        let today = DailyStamps.stampedToday(store.state)
        return VStack(spacing: 12) {
            HStack {
                Text("STAMP CARD")
                    .font(.system(size: 14, weight: .black, design: .monospaced))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .glassCapsule(tint: Color(hex: 0xE0393E))
                Spacer()
                Text("\(done)/\(DailyStamps.days)").font(.system(size: 17, weight: .heavy, design: .monospaced))
            }
            // Top row Day 1–4; the bottom row sits in the gaps between them (Day 5 under the gap between
            // Day 1 and 2, and so on), like a honeycomb
            GeometryReader { geo in
                let col = geo.size.width / 4
                VStack(spacing: 10) {
                    HStack(spacing: 0) { ForEach(0..<4, id: \.self) { stampSlot($0, done: done).frame(width: col) } }
                    HStack(spacing: 0) { ForEach(4..<7, id: \.self) { stampSlot($0, done: done).frame(width: col) } }
                }
                .frame(width: geo.size.width)
            }
            .frame(height: 2 * 82 + 10)
            Spacer(minLength: 8)
            VStack(spacing: 3) {
                Text(done == DailyStamps.days ? "Card complete! A new one starts on Monday."
                     : today ? "Today's stamp is in — come back tomorrow." : "Open the game today for your stamp.")
                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                Text("One stamp a day · new card every Monday")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            Spacer(minLength: 8)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(.white)
        .glassCard(28, tint: accent)
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
    }

    private func slotBadge(_ rs: [DailyStamps.Reward]) -> String {
        guard rs.count == 1 else { return "?" }
        return rs[0].kind.isMoney ? "₽\(rs[0].count)" : "×\(rs[0].count)"
    }

    /// Each day is a mystery present; once stamped it shows what was inside.
    private func stampSlot(_ i: Int, done: Int) -> some View {
        let stamped = i < done
        let big = i == DailyStamps.days - 1
        let ink = Color(hex: 0xFF4A4A)
        // what that day's present held (days stamped this week, in order)
        let got: [String]? = {
            guard stamped else { return nil }
            let start = DailyStamps.weekStart(DailyStamps.clock)
            let keys = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
                .map(DailyStamps.key).filter { store.state.stampDays.contains($0) }
            guard i < keys.count, let rec = store.state.stampGot[keys[i]] else { return nil }
            return rec.components(separatedBy: "|")
        }()
        return VStack(spacing: 4) {
            Text("Day \(i + 1)")
                .font(.system(size: 10, weight: .black, design: .monospaced))
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background((big ? gold : .white).opacity(big ? 0.85 : 0.2), in: Capsule())
                .foregroundStyle(big ? .black : .white)
            ZStack {
                Circle().fill(.white.opacity(0.08))
                Circle().stroke(big ? gold.opacity(0.8) : .white.opacity(0.25), lineWidth: big ? 2 : 1.2)
                Group {
                    if let got, let icon = got.first, icon != "present" {
                        if icon == "money" {
                            Image(systemName: "yensign.circle.fill").resizable().scaledToFit().foregroundStyle(gold)
                                .frame(width: 26, height: 26)
                        } else {
                            ItemSprite(key: icon).frame(width: 30, height: 30)
                        }
                    } else {
                        Image(systemName: "gift.fill")
                            .font(.system(size: big ? 30 : 24, weight: .bold))
                            .foregroundStyle(big ? Color(hex: 0xFF5A5A) : Theme.teal, big ? gold : .white)
                            .symbolRenderingMode(.palette)
                            .shadow(color: (big ? gold : Theme.teal).opacity(0.5), radius: 5)
                    }
                }
                .opacity(stamped ? 0.35 : 1)
                // the stamp: a red Poké Ball outline, slightly crooked like a real stamp
                if stamped {
                    PokeBallOutline()
                        .stroke(ink, lineWidth: 3.5)
                        .padding(3)
                        .rotationEffect(.degrees(Double([-12, 8, -5, 14, -9, 6, -14][i])))
                        .shadow(color: ink.opacity(0.5), radius: 2)
                        .transition(.scale(scale: 1.6).combined(with: .opacity))
                }
            }
            .frame(width: 58, height: 58)
            .overlay(alignment: .bottomTrailing) {
                Text(got.flatMap { $0.count > 1 ? $0[1] : nil } ?? "?")
                    .font(.system(size: 9, weight: .black, design: .monospaced))
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(.black.opacity(0.55), in: Capsule())
                    .offset(x: 4, y: 2)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var cardFront: some View {
        let t = store.state.trainer
        let accent = Color(hex: t.style.cardHex)
        return VStack(spacing: 14) {
            HStack {
                Text("TRAINER CARD")
                    .font(.system(size: 14, weight: .black, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .glassCapsule(tint: Color(hex: 0x3D7BE0))
                Spacer()
                Text("IDNo.\(t.idString)").font(.system(size: 17, weight: .heavy, design: .monospaced))
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(spacing: 10) {
                    row("NAME", t.name.uppercased())
                    row("POKéDEX", "\(store.state.dexCaught.count)")
                    row("MONEY", "₽\(store.state.money.formatted())")
                    row("STEPS", max(totalSteps, store.state.lifetimeSteps).formatted())
                    row("DISTANCE", Distance.text(totalMeters))
                    row("STARTED", t.startedOn.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits)))
                    HStack(spacing: 4) {
                        ForEach(0..<4, id: \.self) { i in
                            Image(systemName: i < stars ? "star.fill" : "star")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(i < stars ? gold : .white.opacity(0.3))
                        }
                        Spacer()
                    }
                }
                ZStack {
                    Circle().fill(accent.opacity(0.25)).frame(width: 118, height: 118).glassCircle(tint: accent, interactive: false)
                    TrainerSprite(style: t.style, pose: .card).frame(width: 110, height: 128)
                }
                .frame(width: 122)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("PARTY").font(.system(size: 12, weight: .black, design: .monospaced)).foregroundStyle(.white.opacity(0.75))
                HStack(spacing: 6) {
                    ForEach(0..<GameState.maxParty, id: \.self) { i in
                        let mon = i < store.state.party.count ? store.state.party[i] : nil
                        ZStack {
                            if let mon { AnimatedSprite(speciesID: mon.speciesID, shiny: mon.isShiny, kind: .icons).padding(3) }
                        }
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .glassCard(10)
                    }
                }
            }
            .padding(10)
            .glassCard(16, tint: gold)
        }
        .padding(16)
        .foregroundStyle(.white)
        .glassCard(28, tint: accent)
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        .task {
            let tracks = TrackStore.shared
            let tracked = tracks.daysWithTracks.reduce(0) { $0 + tracks.meters(on: $1) }
            let buddies = store.state.pokemon.reduce(0) { $0 + $1.metersWalked }
            totalMeters = max(tracked, buddies)
            // Lifetime: everything since the day you started your adventure, not just today.
            let since = Calendar.current.startOfDay(for: store.state.trainer.startedOn)
            let all = await StepEngine.shared.totals(since: since)
            totalSteps = all.steps
            totalMeters = max(totalMeters, all.meters)
        }
    }
}

/// A Poké Ball drawn as an outline: the circle, the middle band and the button.
struct PokeBallOutline: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let d = min(r.width, r.height), c = CGPoint(x: r.midX, y: r.midY)
        let R = d / 2 - 2, b = d * 0.14
        p.addEllipse(in: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2))
        p.move(to: CGPoint(x: c.x - R, y: c.y)); p.addLine(to: CGPoint(x: c.x - b, y: c.y))
        p.move(to: CGPoint(x: c.x + b, y: c.y)); p.addLine(to: CGPoint(x: c.x + R, y: c.y))
        p.addEllipse(in: CGRect(x: c.x - b, y: c.y - b, width: b * 2, height: b * 2))
        return p
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var store: GameStore
    @State private var name = ""
    @State private var importKind: SpriteStore.Kind?
    @State private var importing = false
    @State private var message: String?
    @State private var confirmReset = false
    @State private var testBattle: PendingEncounter?
    @AppStorage("homeSet") private var homeSet = false
    @AppStorage("workSet") private var workSet = false
    @State private var fullAccuracy = LocationTracker.fullAccuracyAlways
    @State private var sleepFrom = SleepRecorder.listenFromHour
    @State private var importingSave = false
    @State private var confirmImport: URL?
    @State private var exportURL: URL?
    @State private var liveActivity = LiveActivityManager.shared.enabled
    @StateObject private var downloader = SpriteDownloader.shared
    @StateObject private var cries = CryPlayer.shared

    @AppStorage("mapHeadingUp") private var headingUp = true
    var body: some View {
        Form {
            SavedSpotSection(spot: HomeLocation, title: "Home", icon: "house", isSet: $homeSet)
            SavedSpotSection(spot: WorkLocation, title: "Work", icon: "briefcase", isSet: $workSet)

            Section {
                Picker("Watch for sleep from", selection: Binding(get: { sleepFrom }, set: { sleepFrom = $0; SleepRecorder.listenFromHour = $0 })) {
                    ForEach([20, 21, 22, 23, 0, 1, 2], id: \.self) { h in Text(SleepRecorder.hourText(h)).tag(h) }
                }
                .glassRow()
            } header: { Text("Sleep") } footer: {
                Text("From this time (until 4am), once your iPhone has been still for 15 minutes the map shows you as Sleeping. Your sleep itself comes from your Apple Watch, or from your iPhone's motion if you didn't wear it.")
            }

            Section("Trainer") {
                TextField("Trainer name", text: $name).onSubmit { store.setTrainerName(name) }.glassRow()
                LabeledContent("ID No.", value: store.state.trainer.idString).glassRow()
                Picker("Look", selection: Binding(get: { store.state.trainer.appearance }, set: { store.setAppearance($0) })) {
                    ForEach(TrainerStyle.all) { Text("\($0.name) (\($0.game))").tag($0.id) }
                }
                .glassRow()
            }

            Section {
                NavigationLink { SoundSettingsView() } label: {
                    Label("Sounds & music", systemImage: "speaker.wave.2.fill").font(.rounded(16, .heavy))
                }
                .glassRow()
            }

            StepSyncSection()

            Section {
                Picker("Location tracking", selection: binding(\.trackingMode)) {
                    ForEach(TrackingMode.allCases) { Text($0.title).tag($0) }
                }
                .glassRow()
                Toggle("Lock Screen Live Activity", isOn: $liveActivity)
                    .onChange(of: liveActivity) { _, on in
                        LiveActivityManager.shared.enabled = on
                        if on { LiveActivityManager.shared.startIfNeeded(with: store) }
                    }
                    .glassRow()
                Toggle("Encounter notifications", isOn: binding(\.notifyEncounters)).glassRow()
                Toggle(isOn: $headingUp) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Turn the map as you walk")
                        Text("Walking in a straight line, the map turns so you're always heading up the screen.")
                            .font(.rounded(12)).foregroundStyle(Theme.inkSoft)
                    }
                }.glassRow()
                Toggle(isOn: Binding(get: { fullAccuracy }, set: { fullAccuracy = $0; LocationTracker.shared.setFullAccuracyAlways($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Full accuracy all the time")
                        Text("Keeps GPS, Wi-Fi and phone masts on even when you're still. Uses noticeably more battery.")
                            .font(.rounded(11)).foregroundStyle(Theme.inkSoft)
                    }
                }
                .glassRow()
                if let left = PhoneConnectivity.shared.priorityUpdatesLeft {
                    HStack {
                        Text("Watch priority updates left today")
                        Spacer()
                        Text("\(left)").foregroundStyle(left < 5 ? Theme.orange : Theme.inkSoft)
                    }
                    .glassRow()
                }
            } header: { Text("Walking") } footer: {
                Text("Adventure mode records where you walk all day and pauses automatically when you stop. iOS ends Live Activities after 8 hours; PokéWalk starts a new one each time you open it. Set Location to \"Always\" in iOS Settings to get rid of the blue location arrow.")
            }

            Section {
                Picker("Buddy Exp per step", selection: binding(\.expPerStep)) {
                    Text("0.1").tag(0.1); Text("0.2").tag(0.2); Text("0.25").tag(0.25); Text("0.3").tag(0.3)
                    Text("0.5").tag(0.5); Text("1 (Pokéwalker)").tag(1.0)
                }
                .glassRow()
                Picker("Party Exp share", selection: binding(\.partyShare)) {
                    Text("Off").tag(0.0); Text("10%").tag(0.1); Text("20%").tag(0.2); Text("50%").tag(0.5)
                }
                .glassRow()
                bigStepper("Encounter every ~", \.encounterSteps, min: 100, max: 10_000)
                bigStepper("Ball every ", \.ballSteps, min: 50, max: 10_000)
                Stepper("Item every \(store.state.settings.itemSteps.formatted()) steps", value: binding(\.itemSteps), in: 250...5_000, step: 250).glassRow()
                Picker("Wild shiny chance", selection: binding(\.shinyOdds)) {
                    Text("1 in 8192 (Gen 3)").tag(8192); Text("1 in 4096").tag(4096); Text("1 in 1000").tag(1000); Text("1 in 512").tag(512); Text("1 in 128").tag(128)
                }
                .glassRow()
            } header: { Text("Game balance") } footer: {
                Text("Your buddy gets the Exp per step; the rest of your party gets the share of that (e.g. 10 Exp → 2 Exp at 20%). Pokémon in the PC don't gain Exp. Wild shiny chance applies to Pokémon you meet on walks; starters are always 1 in 8192.")
            }

            Section {
                let pc = PhoneConnectivity.shared
                LabeledContent("Watch paired", value: pc.isWatchPaired ? "Yes" : "No").glassRow()
                LabeledContent("PokéWalk on Watch", value: pc.isWatchAppInstalled ? "Installed" : "Not installed").glassRow()
                LabeledContent("Complication on a face", value: pc.isComplicationOnFace ? "Yes" : "No").glassRow()
            } header: { Text("Apple Watch") } footer: {
                Text("Watch complications need the Watch app, which SideStore can't install. The Lock Screen Live Activity also appears in your Watch's Smart Stack.")
            }

            Section {
                Button {
                    SoundKit.shared.play(.select)
                    testBattle = PendingEncounter(speciesID: 1, level: 30, gender: .male, isShiny: false, nature: "Quirky",
                                                  personality: 0, appearedAt: .now, expiresAt: .now.addingTimeInterval(600),
                                                  location: nil, habitat: nil)
                } label: {
                    Label("Test battle", systemImage: "questionmark.square.dashed")
                }
                .glassRow()
            } footer: {
                Text("Battle a MissingNo. with unlimited Poké Balls to see how battles look. Nothing is saved and no balls are used.")
            }

            Section {
                ForEach(SpriteStore.Kind.allCases, id: \.self) { kind in
                    Button("Import \(title(kind)) folder…") { importKind = kind; importing = true }.glassRow()
                }
                Button("Re-send party icons to Watch") {
                    PhoneConnectivity.shared.resetSentSprites(); store.pushOutward()
                }
                .glassRow()
                if let p = downloader.progress {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Downloading sprites… \(Int(p * 100))%")
                        ProgressView(value: p).tint(Theme.teal)
                    }
                    .glassRow()
                } else {
                    Button(downloader.finished ? "Download all sprites again" : "Download all sprites for offline") {
                        downloader.start()
                    }
                    .glassRow()
                    if downloader.finished {
                        Text(downloader.failed == 0 ? "All sprites saved — PokéWalk looks complete offline."
                                                    : "Saved all but \(downloader.failed). Tap again on Wi-Fi to fill the gaps.")
                            .font(.rounded(13)).foregroundStyle(Theme.inkSoft).glassRow()
                    }
                }
                Button("Clear downloaded sprites") { SpriteStore.shared.clearDownloads() }.glassRow()
            } header: { Text("Sprites") } footer: {
                Text("Name Pokémon sprites by Pokédex number (25.gif) or name (pikachu.gif). Trainer sprites: red-walk.gif (walking), red-head.gif (map button), red-card.png (trainer card) — also leaf, gold, kris, brendan, may. Missing ones are downloaded. \"Download all\" saves every Pokémon (animated, shiny and box icon) and every trainer, about 15–25 MB — best on Wi-Fi.")
            }

            Section {
                Toggle("Play cries", isOn: Binding(get: { cries.enabled }, set: { cries.enabled = $0 })).glassRow()
                if let p = cries.progress {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Downloading cries… \(Int(p * 100))%")
                        ProgressView(value: p).tint(Theme.teal)
                    }
                    .glassRow()
                } else {
                    Button(cries.finished || cries.downloadedCount >= Dex.count ? "Download all cries again" : "Download all cries for offline") {
                        cries.downloadAll()
                    }
                    .glassRow()
                    if cries.finished {
                        Text(cries.failed == 0 ? "All \(Dex.count) cries saved."
                                               : "Saved all but \(cries.failed). Tap again on Wi-Fi to fill the gaps.")
                            .font(.rounded(13)).foregroundStyle(Theme.inkSoft).glassRow()
                    }
                }
                Button("Delete downloaded cries") { cries.clear() }.glassRow()
            } header: { Text("Sounds") } footer: {
                Text("A Pokémon cries when you open its summary or meet it in the wild. Cries follow your silent switch and play over music. Each one is saved the first time you hear it; Download all saves all \(Dex.count) (about 5 MB).")
            }

            Section {
                Button("Export save…") { exportURL = store.exportSave() }.glassRow()
                Button("Import save…") { importingSave = true; importKind = nil; importing = true }.glassRow()
            } header: { Text("Save data") } footer: {
                Text("Export before installing a new IPA, then Import in the new one — or save it to iCloud Drive. PokéWalk also keeps an automatic backup in Files › On My iPhone › PokéWalk › Backups. Installing an update over the top (same SideStore app) keeps your save without doing anything.")
            }

            Section {
                Button("Start a new game", role: .destructive) { confirmReset = true }.glassRow()
            }
        }
        .navigationTitle("Settings")
        .glassScreen()
        .onAppear { name = store.state.trainer.name }
        .fullScreenCover(item: $testBattle) { SafariView(wild: $0, test: true) }
        .fileImporter(isPresented: $importing, allowedContentTypes: importingSave ? [.json, .data] : [.folder]) { result in
            defer { importingSave = false }
            if importingSave {
                if case .success(let url) = result { confirmImport = url }
                return
            }
            guard let kind = importKind, case .success(let url) = result else { return }
            do {
                let n = try SpriteStore.shared.importFolder(url, as: kind)
                message = "Imported \(n) \(title(kind)) sprites."
                if kind == .icons { PhoneConnectivity.shared.resetSentSprites(); store.pushOutward() }
            } catch {
                message = "Import failed: \(error.localizedDescription)"
            }
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
        .confirmationDialog("Replace this game with the imported save?", isPresented: Binding(get: { confirmImport != nil }, set: { if !$0 { confirmImport = nil } }),
                            titleVisibility: .visible) {
            Button("Replace with imported save", role: .destructive) {
                guard let url = confirmImport else { return }
                message = store.importSave(from: url) ?? "Save imported. Welcome back, \(store.state.trainer.name)!"
                name = store.state.trainer.name
            }
        }
        .sheet(isPresented: Binding(get: { exportURL != nil }, set: { if !$0 { exportURL = nil } })) {
            if let url = exportURL { ShareSheet(items: [url]).presentationDetents([.medium, .large]) }
        }
        .confirmationDialog("Erase your Pokémon, PC, items and progress? Walk tracks and Pokémon in Storage are kept.", isPresented: $confirmReset,
                            titleVisibility: .visible) {
            Button("Erase everything", role: .destructive) { store.resetGame() }
        }
    }

    private func title(_ k: SpriteStore.Kind) -> String {
        switch k {
        case .front: return "animated (front)"
        case .shiny: return "shiny"
        case .back: return "animated (back)"
        case .backShiny: return "shiny (back)"
        case .icons: return "party icon"
        case .iconsShiny: return "shiny party icon"
        case .items: return "item"
        case .trainers: return "trainer"
        }
    }

    /// Steps of 50 below 1,000, then 250 at a time so big numbers don't take forever.
    private func bigStepper(_ label: String, _ kp: WritableKeyPath<GameSettings, Int>, min lo: Int, max hi: Int) -> some View {
        let v = store.state.settings[keyPath: kp]
        return Stepper("\(label)\(v.formatted()) steps") {
            store.updateSettings { $0[keyPath: kp] = Swift.min(hi, v >= 1_000 ? v + 250 : v + 50) }
        } onDecrement: {
            store.updateSettings { $0[keyPath: kp] = Swift.max(lo, v > 1_000 ? v - 250 : v - 50) }
        }
        .glassRow()
    }

    private func binding<T>(_ kp: WritableKeyPath<GameSettings, T>) -> Binding<T> {
        Binding(get: { store.state.settings[keyPath: kp] }, set: { v in store.updateSettings { $0[keyPath: kp] = v } })
    }
}


/// System share sheet (Save to Files, iCloud Drive, AirDrop…).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}


/// Shows where today's steps come from, so a mismatch with the Health app can be fixed.
private struct StepSyncSection: View {
    @EnvironmentObject private var store: GameStore
    @State private var health: Int?
    @State private var healthError: String?
    @State private var phone: Int?
    @State private var kcal: Int?
    @State private var workouts: [(name: String, minutes: Int, kcal: Int, end: Date)] = []
    @State private var checking = false

    var body: some View {
        Section {
            row("Apple Health (incl. Watch)", health.map { $0.formatted() } ?? (healthError == nil ? "…" : "Not connected"))
            row("iPhone motion chip", phone.map { $0.formatted() } ?? "…")
            row("Active calories today", kcal.map { "\($0.formatted()) kcal" } ?? "…")
            ForEach(Array(workouts.enumerated()), id: \.offset) { _, w in
                row("\(w.name) · \(w.minutes) min", "\(w.kcal) kcal")
            }
            row("Apple Watch (sent directly)", StepEngine.watchSteps(day: DailyStampsKey.key(Calendar.current.startOfDay(for: .now))).formatted())
            if store.workoutStepsToday > 0 {
                row("Non-walking workouts", "−\(store.workoutStepsToday.formatted())")
            }
            row("PokéWalk today", store.stepsToday.formatted())
            if let healthError {
                Text(healthError).font(.rounded(12)).foregroundStyle(Theme.inkSoft).glassRow()
            }
            Button(checking ? "Checking…" : "Reconnect Apple Health") {
                Task {
                    checking = true
                    try? await StepCounter.shared.requestAuthorizationWithDistance()
                    await refresh()
                    await store.refreshStepsToday()
                    await store.tick()
                    checking = false
                }
            }
            .disabled(checking)
            .glassRow()
            Button("Open the Health app") {
                if let u = URL(string: "x-apple-health://") { UIApplication.shared.open(u) }
            }
            .glassRow()
        } header: { Text("Step sync") } footer: {
            Text("PokéWalk uses whichever is higher. Calories you burn (workouts included) earn ₽1 per 10 kcal. If Apple Health shows 0 here but more in the Health app, PokéWalk isn't allowed to read it: in the Health app tap your profile picture › Apps › PokéWalk and turn everything on. (Settings › Privacy & Security › Health › PokéWalk works too.) Steps earned before the fix are added on the next sync — from today and yesterday.")
        }
        .task { await refresh() }

    }

    private func refresh() async {
        let start = Calendar.current.startOfDay(for: .now)
        do {
            health = try await StepCounter.shared.steps(from: start)
            healthError = health == 0 ? "Health returned no steps — usually means read access is off." : nil
        } catch {
            health = nil
            healthError = "Apple Health error: \(error.localizedDescription)"
        }
        phone = await StepEngine.shared.pedometerSteps(from: start, to: .now)
        kcal = (try? await StepCounter.shared.activeEnergy(from: start)).map { Int($0) }
        workouts = await StepCounter.shared.workoutsToday()
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).font(.rounded(16, .heavy)).foregroundStyle(Theme.teal)
        }
        .glassRow()
    }
}


extension BagItemRow {
    func sellButton(_ title: String, count: Int) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            let earned = store.sell(key, count: count)
            if earned > 0 { store.toast = "Sold for ₽\(earned.formatted()). You have ₽\(store.state.money.formatted())." }
        } label: {
            Text(title).font(.rounded(14, .heavy)).foregroundStyle(.white)
                .padding(.horizontal, 14).frame(height: 36)
                .background(Theme.teal.opacity(0.75), in: Capsule())
        }
        .buttonStyle(.press)
    }
}

/// A Bag item: tap to see what it does and pick a party Pokémon to use it on (ABLE / NOT ABLE).
private struct BagItemRow: View {
    @EnvironmentObject var store: GameStore
    let key: String
    let expanded: Bool
    var toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    ItemSprite(key: key).frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Dex.itemName(key)).font(.rounded(16, .heavy))
                        Text(Fishing.isBait(key) ? "Berries mixed into bait. Use it with the Fishing Rod (Key Items)."
                                + (Fishing.flavor(key).map { " \($0.name): \($0.baitHint) bite more often." } ?? "")
                             : Fishing.isLure(key) ? "Set it and, after 30 minutes, it attracts a wild Pokémon — rarer with more berries."
                                + (Fishing.flavor(key).map { " \($0.name): more likely to bring \($0.lureHint)." } ?? "")
                             : GameRules.itemDescription(key)).font(.rounded(12)).foregroundStyle(Theme.inkSoft)
                            .lineLimit(expanded ? nil : 1)
                    }
                    Spacer()
                    Text("×\(store.state.bag[key] ?? 0)").font(.rounded(16, .heavy))
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                        .rotationEffect(.degrees(expanded ? 180 : 0)).foregroundStyle(Theme.inkSoft)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)

            if expanded, RanchTickets.isTicket(key) {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    if store.useTicket(key) != nil { SoundKit.shared.play(.shiny) }
                } label: {
                    Text("Use ticket").font(.rounded(14, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .background(Theme.teal.opacity(0.8), in: Capsule())
                }
                .buttonStyle(.press)
            } else if expanded, FieldItems.isField(key) {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    Task {
                        let r = await store.useFieldItem(key)
                        if case .nothing = r { return }
                        SoundKit.shared.play(.useItem)
                    }
                } label: {
                    Text("Use").font(.rounded(14, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .background(Theme.teal.opacity(0.8), in: Capsule())
                }
                .buttonStyle(.press)
            } else if expanded, let n = Fishing.lureBerries(key) {
                Text("Picks the rarest of \(Fishing.lurePicks(berries: n)) wild Pokémon · +\(Fishing.lureLevelBonus(berries: n)) levels")
                    .font(.rounded(12, .heavy)).foregroundStyle(Theme.tealDark)
                Button { setLure() } label: {
                    Text(store.state.activeLure == nil ? "Use lure" : "A lure is already going")
                        .font(.rounded(14, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .background(Theme.teal.opacity(store.state.activeLure == nil ? 0.8 : 0.3), in: Capsule())
                }
                .buttonStyle(.press)
                .disabled(store.state.activeLure != nil)
            } else if expanded, let n = Fishing.baitBerries(key) {
                let w = Fishing.tierWeights(berries: n), total = w.reduce(0, +)
                Text("\(Int(Fishing.biteChance(berries: n) * 100))% chance of a bite · \(Int((w[2] / total * 100).rounded()))% chance of a rare catch")
                    .font(.rounded(12, .heavy)).foregroundStyle(Theme.tealDark)
            } else if expanded {
                if ItemCatalog.sellPrice[key] == nil && key != Achievements.shinyCharm && key != "oval-charm" {
                    Text("Use on…").font(.rounded(12, .heavy)).foregroundStyle(Theme.inkSoft)
                    ForEach(store.state.party) { mon in
                        let able = GameRules.canUse(key, on: mon)
                        Button { use(on: mon) } label: {
                            HStack(spacing: 10) {
                                AnimatedSprite(speciesID: mon.speciesID, shiny: mon.isShiny, kind: .icons).frame(width: 34, height: 28)
                                Text(mon.name).font(.rounded(15, .heavy))
                                Text("Lv \(mon.level)").font(.rounded(13, .heavy)).foregroundStyle(Theme.inkSoft)
                                Spacer()
                                Text(able ? "ABLE" : "NOT ABLE").font(.rounded(12, .black))
                                    .foregroundStyle(able ? Theme.teal : Theme.inkSoft)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(.white.opacity(able ? 0.08 : 0.03), in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                        .disabled(!able)
                        .opacity(able ? 1 : 0.55)
                    }
                }
                if let price = ItemCatalog.price(key) {
                    let have = store.state.bag[key] ?? 0
                    HStack(spacing: 10) {
                        sellButton("Sell 1 · ₽\(price)", count: 1)
                        if have > 1 { sellButton("Sell all · ₽\((price * have).formatted())", count: have) }
                    }
                }
            }
        }
        // Hold an item: use it on a party Pokémon, or sell it
        .contextMenu {
            if Fishing.isLure(key) {
                Button("Use lure", systemImage: "sparkles") { setLure() }.disabled(store.state.activeLure != nil)
            }
            if RanchTickets.isTicket(key) {
                Button("Use ticket", systemImage: "ticket.fill") { _ = store.useTicket(key) }
            }
            if FieldItems.isField(key) {
                Button("Use", systemImage: "sparkles") { Task { _ = await store.useFieldItem(key) } }
            }
            if !Fishing.isBait(key) && !Fishing.isLure(key) && !RanchTickets.isTicket(key) && !FieldItems.isField(key)
                && key != Achievements.shinyCharm && key != "oval-charm" && ItemCatalog.sellPrice[key] == nil {
                Menu("Use on…", systemImage: "hand.point.up.left.fill") {
                    ForEach(store.state.party) { mon in
                        Button("\(mon.name) · Lv \(mon.level)") { use(on: mon) }
                            .disabled(!GameRules.canUse(key, on: mon))
                    }
                }
            }
            if let price = ItemCatalog.price(key) {
                let have = store.state.bag[key] ?? 0
                Button("Sell 1 · ₽\(price)", systemImage: "yensign.circle") { sell(1) }
                if have > 1 {
                    Button("Sell all \(have) · ₽\((price * have).formatted())", systemImage: "yensign.circle.fill") { sell(have) }
                }
            }
        }
    }

    private func setLure() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if store.useLure(key) {
            SoundKit.shared.play(.useItem)
            store.toast = "Lure set! Check your wild encounters in 30 minutes."
        } else {
            store.toast = "You already have a lure going."
        }
    }

    private func sell(_ count: Int) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let earned = store.sell(key, count: count)
        if earned > 0 { store.toast = "Sold for ₽\(earned.formatted()). You have ₽\(store.state.money.formatted())." }
    }

    private func use(on mon: OwnedPokemon) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let before = mon.level
        let outcome = store.use(key, on: mon.id)
        if outcome != .noEffect { SoundKit.shared.play(.useItem) }
        switch outcome {
        case .leveled:
            let now = store.state.mon(mon.id)?.level ?? before
            store.toast = now > before ? "\(mon.name) grew to Lv \(now)!" : "\(mon.name) gained Exp!"
        case .evolves: break        // the evolution screen takes over
        case .friendship(let up):
            store.toast = up ? "\(mon.name) became more friendly!" : "\(mon.name) looks bitter…"
        case .noEffect: store.toast = "It won't have any effect."
        }
    }
}


// MARK: - Fishing

/// Berries pocket: mix berries into bait for the Fishing Rod.
private struct BaitMaker: View {
    @EnvironmentObject private var store: GameStore
    @State private var lure = false
    /// Opens the berry picker (presented by the Bag itself — a sheet attached inside a List row closed on its own)
    var make: (Bool) -> Void

    private var berries: Int { ItemCatalog.berries.reduce(0) { $0 + (store.state.bag[$1] ?? 0) } }

    var body: some View {
        if berries > 0 {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Make", selection: $lure) {
                        Text("Bait (fishing)").tag(false)
                        Text("Lure (30 min)").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Button { make(lure) } label: {
                        HStack(spacing: 10) {
                            ItemSprite(key: lure ? Fishing.lureKey(berries: 1) : Fishing.baitKey(berries: 1))
                                .frame(width: 28, height: 28)
                            Text(lure ? "Make a lure…" : "Make bait…").font(.rounded(15, .heavy))
                            Spacer()
                            Text("Pick berries").font(.rounded(12, .heavy)).foregroundStyle(Theme.inkSoft)
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.inkSoft)
                        }
                        .padding(.horizontal, 12).frame(height: 44)
                        .background(Theme.teal.opacity(0.3), in: RoundedRectangle(cornerRadius: 14))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.press)
                }
                .glassRow()
            } header: {
                Text("Make bait or a lure")
            } footer: {
                Text("Choose up to \(Fishing.maxBerries) berries to mix. Bait is for the Fishing Rod; a lure attracts a wild Pokémon after 30 minutes. More berries, better odds. What you make goes in the Items pocket.")
            }
        }
    }
}

struct MixRequest: Identifiable { let id = UUID(); let lure: Bool }
struct SellRequest: Identifiable { let id = UUID(); let key: String }

/// Drag a row left to reveal an orange Sell button; let go past halfway to sell.
private struct SwipeToSell: ViewModifier {
    let enabled: Bool
    var onDrag: () -> Void
    var onSell: () -> Void
    @State private var dx: CGFloat = 0
    @State private var horizontal: Bool?

    private let reveal: CGFloat = 90

    func body(content: Content) -> some View {
        content
            .offset(x: dx)
            .background(alignment: .trailing) {
                if dx < -2 {
                    Button(action: { withAnimation(.snappy) { dx = 0 }; onSell() }) {
                        Label("Sell", systemImage: "yensign.circle.fill")
                            .font(.rounded(14, .heavy)).foregroundStyle(.white)
                            .frame(width: max(0, -dx - 8), height: 44)
                            .background(Theme.orange, in: Capsule())
                            .opacity(min(1, Double(-dx / 50)))
                    }
                    .buttonStyle(.press)
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 14)
                    .onChanged { v in
                        guard enabled else { return }
                        if horizontal == nil { horizontal = abs(v.translation.width) > abs(v.translation.height) * 1.3 }
                        guard horizontal == true else { return }
                        onDrag()
                        dx = min(0, max(-160, v.translation.width))
                    }
                    .onEnded { v in
                        defer { horizontal = nil }
                        guard enabled, horizontal == true else { return }
                        onDrag()
                        if dx < -reveal * 1.2 {
                            withAnimation(.snappy) { dx = 0 }
                            onSell()
                        } else if dx < -40 {
                            withAnimation(.snappy) { dx = -reveal }       // stays open: tap Sell
                        } else {
                            withAnimation(.snappy) { dx = 0 }
                        }
                    }
            )
    }
}

/// Liquid Glass pop-up: how many to sell?
private struct SellSheet: View {
    @EnvironmentObject private var store: GameStore
    @Environment(\.dismiss) private var dismiss
    let key: String
    @State private var count = 1

    var body: some View {
        let have = store.state.bag[key] ?? 0
        let price = ItemCatalog.price(key) ?? 0
        let n = min(max(1, count), max(1, have))
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                ItemSprite(key: key).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sell \(Dex.itemName(key))?").font(.rounded(18, .heavy))
                    Text("You have \(have) · ₽\(price) each").font(.rounded(13)).foregroundStyle(Theme.inkSoft)
                }
                Spacer()
            }
            HStack(spacing: 14) {
                Button { count = max(1, n - 1) } label: {
                    Image(systemName: "minus").font(.system(size: 18, weight: .bold)).frame(width: 48, height: 48)
                        .glassCircle()
                }
                .buttonStyle(.press).disabled(n <= 1)
                Text("\(n)").font(.rounded(34, .black)).monospacedDigit().frame(minWidth: 70)
                    .contentTransition(.numericText())
                Button { count = min(have, n + 1) } label: {
                    Image(systemName: "plus").font(.system(size: 18, weight: .bold)).frame(width: 48, height: 48)
                        .glassCircle()
                }
                .buttonStyle(.press).disabled(n >= have)
                Button("All") { count = have }
                    .font(.rounded(14, .heavy)).padding(.horizontal, 14).frame(height: 40)
                    .glassCapsule()
                    .buttonStyle(.press)
            }
            .animation(.snappy, value: n)
            HStack(spacing: 12) {
                Button { dismiss() } label: {
                    Text("Cancel").font(.rounded(16, .heavy)).frame(maxWidth: .infinity).frame(height: 50)
                        .glassCapsule()
                }
                .buttonStyle(.press)
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    let earned = store.sell(key, count: n)
                    if earned > 0 { store.toast = "Sold \(n) for ₽\(earned.formatted()). You have ₽\(store.state.money.formatted())." }
                    dismiss()
                } label: {
                    Text("Sell for ₽\((price * n).formatted())").font(.rounded(16, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .glassCapsule(tint: Theme.orange)
                }
                .buttonStyle(.press)
                .disabled(have == 0)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(20)
        .presentationDetents([.height(270)])
        // no custom background: iOS 26 draws the sheet in Liquid Glass
    }
}

/// Pick exactly which berries go into a bait or lure.
private struct BerryMixSheet: View {
    @EnvironmentObject private var store: GameStore
    @Environment(\.dismiss) private var dismiss
    let lure: Bool
    @State private var chosen: [String: Int] = [:]

    private var owned: [String] { ItemCatalog.berries.filter { (store.state.bag[$0] ?? 0) > 0 } }
    private var total: Int { chosen.values.reduce(0, +) }

    var body: some View {
        let n = max(1, total)
        let w = Fishing.tierWeights(berries: n), sum = w.reduce(0, +)
        let f = Fishing.Flavor.dominant(chosen)
        let key = lure ? Fishing.lureKey(berries: n, flavor: f) : Fishing.baitKey(berries: n, flavor: f)
        let made = Fishing.name(key) ?? ""
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        ItemSprite(key: key).frame(width: 34, height: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(total == 0 ? (lure ? "Lure" : "Bait") : made)
                                .font(.rounded(16, .heavy))
                            Text(total == 0 ? "Add some berries below"
                                 : lure ? "Rarest of \(Fishing.lurePicks(berries: n)) wild Pokémon · +\(Fishing.lureLevelBonus(berries: n)) levels"
                                 : "\(Int(Fishing.biteChance(berries: n) * 100))% bite · \(Int((w[2] / sum * 100).rounded()))% rare catch")
                                .font(.rounded(12, .heavy)).foregroundStyle(Theme.tealDark)
                            if total > 0 {
                                Text(f.map { "\($0.name): \(lure ? "more " + $0.lureHint : $0.baitHint + " bite more")" }
                                     ?? "Mixed flavours — use mostly one kind of berry to attract certain Pokémon")
                                    .font(.rounded(11, .semibold)).foregroundStyle(Theme.inkSoft)
                            }
                        }
                        Spacer()
                        Text("\(total)/\(Fishing.maxBerries)").font(.rounded(15, .heavy)).monospacedDigit()
                    }
                    .glassRow()
                }
                Section("Berries") {
                    ForEach(owned, id: \.self) { key in
                        let have = store.state.bag[key] ?? 0
                        let count = chosen[key] ?? 0
                        HStack(spacing: 12) {
                            ItemSprite(key: key).frame(width: 30, height: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(Dex.itemName(key)).font(.rounded(15, .heavy))
                                Text("You have \(have)").font(.rounded(11)).foregroundStyle(Theme.inkSoft)
                            }
                            Spacer()
                            Stepper("\(count)", value: Binding(get: { chosen[key] ?? 0 }, set: { chosen[key] = $0 }),
                                    in: 0...min(have, count + Fishing.maxBerries - total))
                                .font(.rounded(15, .heavy)).monospacedDigit()
                                .fixedSize()
                        }
                        .glassRow()
                    }
                }
            }
            .navigationTitle(lure ? "Make a lure" : "Make bait")
            .navigationBarTitleDisplayMode(.inline)
            .glassScreen(transparent: true)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Make") {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        if store.makeBait(using: chosen.filter { $0.value > 0 }, lure: lure) {
                            SoundKit.shared.play(.useItem)
                            store.toast = "Made a \(made)! It's in your Items pocket."
                            dismiss()
                        }
                    }
                    .disabled(total == 0)
                }
            }
        }
        .presentationDetents([.medium, .large])
        // no custom background: iOS 26 gives sheets the Liquid Glass look, like the rest of the app
    }
}

/// Key Items pocket: the Fishing Rod — pick a bait and cast (once every 20 minutes).
private struct FishingRodRow: View {
    @EnvironmentObject private var store: GameStore
    var onBite: (PendingEncounter) -> Void
    @State private var casting = false

    private var baits: [String] {
        store.state.bag.filter { $0.value > 0 && Fishing.isBait($0.key) }.keys
            .sorted { (Fishing.baitBerries($0) ?? 0) > (Fishing.baitBerries($1) ?? 0) }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tl in
            let wait = Fishing.cooldownLeft(store.state, now: tl.date)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    ItemSprite(key: Fishing.rodKey).frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fishing.rodName).font(.rounded(16, .heavy))
                        Text(casting ? "…" : wait > 0 ? "Ready again in \(Self.mmss(wait))"
                             : baits.isEmpty && !suction ? "No bait — make some in the Berries pocket" : "Ready to cast")
                            .font(.rounded(12, .heavy))
                            .foregroundStyle(wait > 0 || baits.isEmpty ? Theme.inkSoft : Theme.tealDark)
                            .monospacedDigit()
                    }
                    Spacer()
                }
                // Suction Cups buddy: fish with no bait at all (fewer bites)
                if wait == 0 && suction && !casting {
                    Button { cast("") } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "hand.raised.fill").frame(width: 26, height: 26)
                            Text("Cast without bait (\(store.state.buddy?.name ?? "buddy")'s Suction Cups)").font(.rounded(14, .heavy))
                            Spacer()
                        }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(Theme.teal.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.press)
                }
                if wait == 0 && !baits.isEmpty && !casting {
                    ForEach(baits, id: \.self) { key in
                        Button { cast(key) } label: {
                            HStack(spacing: 10) {
                                ItemSprite(key: key).frame(width: 26, height: 26)
                                Text("Cast with \(Dex.itemName(key))").font(.rounded(14, .heavy))
                                Spacer()
                                Text("×\(store.state.bag[key] ?? 0)").font(.rounded(13, .heavy)).foregroundStyle(Theme.inkSoft)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(Theme.teal.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                    }
                }
            }
        }
    }

    private var suction: Bool { store.state.buddyAbility == .fishWithoutBait }

    private func cast(_ bait: String) {
        casting = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))       // waiting for a nibble…
            let result = store.fish(with: bait)
            casting = false
            switch result {
            case .bite(let wild):
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                store.toast = "Oh! A bite!"
                try? await Task.sleep(for: .milliseconds(600))
                onBite(wild)
            case .nothing:
                store.toast = "Not even a nibble… You can cast again right away."
            case .notReady:
                break
            }
        }
    }

    static func mmss(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up)); return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Poké Mart

/// Spend Pokédollars from selling valuables on balls (pricier than the games — balls also come free every 100 steps).
struct ShopView: View {
    enum Section: String, CaseIterable, Identifiable {
        case balls = "Balls", supplies = "Supplies", bait = "Bait & lures", key = "Key items", bp = "BP"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .bp: return "star.circle.fill"
            case .balls: return "circle.circle.fill"
            case .supplies: return "cross.case.fill"
            case .bait: return "fish.fill"
            case .key: return "key.fill"
            }
        }
    }

    @EnvironmentObject private var store: GameStore
    @State private var amounts: [BallKind: Int] = [:]
    @State private var section: Section = .balls

    var body: some View {
        List {
            SwiftUI.Section {
                HStack {
                    Image(systemName: "yensign.circle.fill").font(.system(size: 28)).foregroundStyle(Theme.teal)
                    VStack(alignment: .leading) {
                        Text("Money").font(.rounded(13, .heavy)).foregroundStyle(Theme.inkSoft)
                        Text("₽\(store.state.money.formatted())").font(.rounded(26, .black))
                            .contentTransition(.numericText(value: Double(store.state.money)))
                    }
                    Spacer()
                }
                .glassRow()
            } footer: {
                Text("You earn ₽1 for every 100 steps (₽0.01 a step), plus whatever you get selling valuables (Pearls, Stardust, Nuggets…) from your Bag. Buy 10 Poké Balls at once for a free Premier Ball.")
            }

            SwiftUI.Section {
                Picker("Section", selection: $section) {
                    ForEach(Section.allCases) { s in Label(s.rawValue, systemImage: s.icon).tag(s) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }

            if section == .balls {
            // Combine: trade up a pile of balls for a better one
            SwiftUI.Section {
                ForEach(GameStore.ballRecipes, id: \.to) { r in
                    let have = store.state.balls[r.from, default: 0]
                    let can = have / r.cost
                    HStack(spacing: 10) {
                        ItemSprite(key: r.from.itemKey).frame(width: 26, height: 26)
                        Text("×\(r.cost)").font(.rounded(14, .heavy))
                        Image(systemName: "arrow.right").font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.inkSoft)
                        ItemSprite(key: r.to.itemKey).frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("1 \(r.to.name)").font(.rounded(14, .heavy))
                            Text("You have \(have) \(r.from.name)\(have == 1 ? "" : "s")").font(.rounded(11)).foregroundStyle(Theme.inkSoft)
                        }
                        Spacer()
                        Button {
                            if store.combineBalls(from: r.from, to: r.to, cost: r.cost) {
                                SoundKit.shared.play(.select)
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                store.toast = "Combined \(r.cost) \(r.from.name)s into a \(r.to.name)!"
                            }
                        } label: {
                            Text("Combine").font(.rounded(13, .heavy)).foregroundStyle(.white)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(can > 0 ? Theme.teal.opacity(0.9) : .white.opacity(0.1), in: Capsule())
                        }
                        .buttonStyle(.press)
                        .disabled(can == 0)
                    }
                    .glassRow()
                }
            } header: { Text("Combine balls") } footer: {
                Text("Trade up: 5 Poké Balls make a Great Ball, 5 Great Balls make an Ultra Ball.")
            }

            SwiftUI.Section {
                ForEach(ItemCatalog.shop, id: \.ball) { entry in
                    let n = amounts[entry.ball, default: 1]
                    let total = entry.price * n
                    let afford = store.state.money >= total
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            ItemSprite(key: entry.ball.itemKey).frame(width: 32, height: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.ball.name).font(.rounded(16, .heavy))
                                Text(entry.ball.effect).font(.rounded(12)).foregroundStyle(Theme.inkSoft)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("₽\(entry.price.formatted())").font(.rounded(15, .heavy))
                                Text("have \(store.state.balls[entry.ball, default: 0])").font(.rounded(11, .heavy)).foregroundStyle(Theme.inkSoft)
                            }
                        }
                        HStack(spacing: 10) {
                            Stepper("×\(n)", value: Binding(get: { amounts[entry.ball, default: 1] },
                                                            set: { amounts[entry.ball] = $0 }), in: 1...99)
                                .font(.rounded(15, .heavy))
                            Button {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                if store.buy(entry.ball, count: n) {
                                    let bonus = entry.ball == .poke && n >= 10 ? " + \(n / 10) Premier Ball\(n >= 20 ? "s" : "")" : ""
                                    store.toast = "Bought \(n) \(entry.ball.name)\(n > 1 ? "s" : "")\(bonus)!"
                                    amounts[entry.ball] = 1
                                }
                            } label: {
                                Text("Buy · ₽\(total.formatted())").font(.rounded(14, .heavy)).foregroundStyle(.white)
                                    .padding(.horizontal, 14).frame(height: 36)
                                    .background(afford ? Theme.teal.opacity(0.8) : .white.opacity(0.1), in: Capsule())
                            }
                            .buttonStyle(.press)
                            .disabled(!afford)
                        }
                    }
                    .glassRow()
                }
            } header: { Text("Balls") }
            }

            if section == .supplies {
                SwiftUI.Section {
                    ForEach(FieldItems.shop, id: \.key) { entry in
                        HStack(spacing: 12) {
                            ItemSprite(key: entry.key).frame(width: 32, height: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Dex.itemName(entry.key)).font(.rounded(16, .heavy))
                                Text(FieldItems.description(entry.key) ?? "").font(.rounded(12)).foregroundStyle(Theme.inkSoft)
                                Text("have \(store.state.bag[entry.key] ?? 0)").font(.rounded(11, .heavy)).foregroundStyle(Theme.inkSoft)
                            }
                            Spacer()
                            Button {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                if store.buyItem(entry.key, price: entry.price) {
                                    SoundKit.shared.play(.select)
                                    store.toast = "Bought a \(Dex.itemName(entry.key))!"
                                }
                            } label: {
                                Text("₽\(entry.price.formatted())").font(.rounded(14, .heavy)).foregroundStyle(.white)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(Theme.teal.opacity(store.state.money >= entry.price ? 0.85 : 0.3), in: Capsule())
                            }
                            .buttonStyle(.press)
                            .disabled(store.state.money < entry.price)
                        }
                        .glassRow()
                    }
                } footer: {
                    Text("Use them from your Bag. Herbs work wonders but your buddy hates the taste.")
                }
            }
            if section == .key {
            SwiftUI.Section {
                let owned = (store.state.bag[Fishing.rodKey] ?? 0) > 0
                let afford = store.state.money >= Fishing.rodPrice
                HStack(spacing: 12) {
                    ItemSprite(key: Fishing.rodKey).frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Fishing.rodName).font(.rounded(16, .heavy))
                        Text("Fish up water Pokémon with bait made from berries.").font(.rounded(12)).foregroundStyle(Theme.inkSoft)
                    }
                    Spacer()
                    if owned {
                        Text("Owned").font(.rounded(14, .heavy)).foregroundStyle(Theme.tealDark)
                    } else {
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            if store.buyFishingRod() { store.toast = "You got the Fishing Rod! It's in your Bag's Key Items." }
                        } label: {
                            Text("₽\(Fishing.rodPrice.formatted())").font(.rounded(14, .heavy)).foregroundStyle(.white)
                                .padding(.horizontal, 14).frame(height: 36)
                                .background(afford ? Theme.teal.opacity(0.8) : .white.opacity(0.1), in: Capsule())
                        }
                        .buttonStyle(.press)
                        .disabled(!afford)
                    }
                }
                .glassRow()
            } header: { Text("Key items") }

            SwiftUI.Section {
                // Mystery item: cheaper, random
                let canMystery = store.state.money >= EvolutionShop.mysteryPrice
                HStack(spacing: 12) {
                    Image(systemName: "questionmark.diamond.fill").font(.system(size: 26)).foregroundStyle(Theme.orange)
                        .frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mystery evolution item").font(.rounded(16, .heavy))
                        Text("A random stone or trade item — cheaper, but you don't choose.").font(.rounded(12)).foregroundStyle(Theme.inkSoft)
                    }
                    Spacer()
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        if let got = store.buyMysteryEvolutionItem() {
                            SoundKit.shared.play(.useItem)
                            store.toast = "It's a \(Dex.itemName(got))! It's in your Bag's Key Items."
                        }
                    } label: {
                        Text("₽\(EvolutionShop.mysteryPrice.formatted())").font(.rounded(14, .heavy)).foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(height: 36)
                            .background(canMystery ? Theme.orange.opacity(0.85) : .white.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.press).disabled(!canMystery)
                }
                .glassRow()

                ForEach(EvolutionShop.items, id: \.self) { key in
                    let afford = store.state.money >= EvolutionShop.price
                    HStack(spacing: 12) {
                        ItemSprite(key: key).frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Dex.itemName(key)).font(.rounded(15, .heavy))
                            Text("You have \(store.state.bag[key] ?? 0)").font(.rounded(12)).foregroundStyle(Theme.inkSoft)
                        }
                        Spacer()
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            if store.buyEvolutionItem(key) { store.toast = "Bought a \(Dex.itemName(key))! It's in your Bag's Key Items." }
                        } label: {
                            Text("₽\(EvolutionShop.price.formatted())").font(.rounded(14, .heavy)).foregroundStyle(.white)
                                .padding(.horizontal, 14).frame(height: 36)
                                .background(afford ? Theme.teal.opacity(0.8) : .white.opacity(0.1), in: Capsule())
                        }
                        .buttonStyle(.press).disabled(!afford)
                    }
                    .glassRow()
                }
            } header: { Text("Evolution items") } footer: {
                Text("Use one on a Pokémon from the Bag (Key Items › Use on…) to evolve it. Stones evolve straight away; trade items (Metal Coat, King's Rock…) work as if traded.")
            }
            }

            if section == .bp {
                SwiftUI.Section {
                    HStack(spacing: 12) {
                        Image(systemName: "star.circle.fill").font(.system(size: 28)).foregroundStyle(Color(hex: 0xF5C542))
                        VStack(alignment: .leading) {
                            Text("Battle Points").font(.rounded(13, .heavy)).foregroundStyle(Theme.inkSoft)
                            Text("\(store.state.frontier.bp) BP").font(.rounded(26, .black))
                                .contentTransition(.numericText(value: Double(store.state.frontier.bp)))
                        }
                        Spacer()
                    }
                    .glassRow()
                } footer: {
                    Text("Win Battle Frontier battles for BP: 1, 2, 3 and 4 BP for the first four, 8 for the Gym Leader and 20 for the Champion or a Frontier Brain.")
                }
                SwiftUI.Section {
                    ForEach(BPShop.balls) { e in bpRow(e, name: e.ball!.name, key: e.ball!.itemKey, note: e.note,
                                                        have: store.state.balls[e.ball!, default: 0]) }
                } header: { Text("Balls") }
                SwiftUI.Section {
                    ForEach(BPShop.items) { e in
                        let k = e.item!
                        bpRow(e, name: Dex.itemName(k), key: k, note: e.note.isEmpty ? (FieldItems.description(k) ?? "") : e.note,
                              have: store.state.bag[k] ?? 0)
                    }
                } header: { Text("Items") }
            }

            if section == .bait {
            SwiftUI.Section {
                ForEach([false, true], id: \.self) { isLure in
                    ForEach(Fishing.shopSizes, id: \.self) { n in
                        let key = isLure ? Fishing.lureKey(berries: n) : Fishing.baitKey(berries: n)
                        let price = Fishing.price(key) ?? 0
                        HStack(spacing: 12) {
                            ItemSprite(key: key).frame(width: 30, height: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Dex.itemName(key)).font(.rounded(15, .heavy))
                                Text("You have \(store.state.bag[key] ?? 0)").font(.rounded(12)).foregroundStyle(Theme.inkSoft)
                            }
                            Spacer()
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                if store.buyBaitOrLure(key) { store.toast = "Bought a \(Dex.itemName(key))!" }
                            } label: {
                                Text("₽\(price.formatted())").font(.rounded(14, .heavy)).foregroundStyle(.white)
                                    .padding(.horizontal, 14).frame(height: 36)
                                    .background(store.state.money >= price ? Theme.teal.opacity(0.8) : .white.opacity(0.1), in: Capsule())
                            }
                            .buttonStyle(.press)
                            .disabled(store.state.money < price)
                        }
                        .glassRow()
                    }
                }
            } header: { Text("Bait & lures") } footer: {
                Text("Or make your own from berries in the Bag (Berries pocket) — it's cheaper.")
            }
            }
        }
        .scrollContentBackground(.hidden)
        .animation(.snappy, value: section)
        .onChange(of: section) { _, _ in
            SoundKit.shared.play(.select)
            UISelectionFeedbackGenerator().selectionChanged()
        }
        // Swipe left / right to flip between sections, like the Bag
        .simultaneousGesture(
            DragGesture(minimumDistance: 30).onEnded { v in
                let dx = v.translation.width, dy = v.translation.height
                guard abs(dx) > 70, abs(dx) > abs(dy) * 1.8 else { return }
                let all = Section.allCases
                guard let i = all.firstIndex(of: section) else { return }
                let next = dx < 0 ? min(all.count - 1, i + 1) : max(0, i - 1)
                guard next != i else { return }
                withAnimation(.snappy) { section = all[next] }
            }
        )
        .navigationTitle("Poké Mart")
        .glassScreen()
    }

    private func bpRow(_ e: BPShop.Entry, name: String, key: String, note: String, have: Int) -> some View {
        let afford = store.state.frontier.bp >= e.price
        return HStack(spacing: 12) {
            ItemSprite(key: key).frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.rounded(16, .heavy))
                if !note.isEmpty { Text(note).font(.rounded(12)).foregroundStyle(Theme.inkSoft) }
                Text("have \(have)").font(.rounded(11, .heavy)).foregroundStyle(Theme.inkSoft)
            }
            Spacer()
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                if store.buyWithBP(e) {
                    SoundKit.shared.play(.select)
                    store.toast = "Got a \(name) for \(e.price) BP!"
                }
            } label: {
                Text("\(e.price) BP").font(.rounded(14, .heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(afford ? Color(hex: 0xC9962A).opacity(0.9) : .white.opacity(0.1), in: Capsule())
            }
            .buttonStyle(.press)
            .disabled(!afford)
        }
        .glassRow()
    }
}


/// Settings section to set (or clear) Home / Work at where you're standing.
struct SavedSpotSection: View {
    @EnvironmentObject private var store: GameStore
    let spot: SavedSpot
    let title: String
    let icon: String
    @Binding var isSet: Bool

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: isSet ? "\(icon).fill" : icon).font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.teal)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.rounded(16, .heavy))
                    Text(isSet ? "Set — places there show as \(title) in your Journal" : "Not set")
                        .font(.rounded(12)).foregroundStyle(Theme.inkSoft)
                }
                Spacer()
            }
            .glassRow()
            Button {
                if let here = LocationTracker.shared.currentLocation() {
                    spot.set(here)
                    isSet = true
                    store.toast = "\(title) set! Stays here will show as \(title) in your Journal."
                } else {
                    store.toast = "Couldn't find your location yet — try again in a moment."
                }
            } label: {
                Label(isSet ? "Move \(title.lowercased()) to where I am now" : "Set \(title.lowercased()) to where I am now",
                      systemImage: "location.fill")
            }
            .glassRow()
            if isSet {
                Button(role: .destructive) {
                    spot.set(nil)
                    isSet = false
                } label: {
                    Label("Remove \(title.lowercased())", systemImage: "trash")
                }
                .glassRow()
            }
        } header: { Text(title) } footer: {
            Text("Stand at \(title.lowercased()) and tap Set. Anywhere within about 120 m counts.")
        }
    }
}


/// One item effect that's running, with how long it has left.
struct ActiveEffectRow: View {
    let effect: ActiveEffect
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tl in
            HStack(spacing: 12) {
                ItemSprite(key: effect.source).frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Dex.itemName(effect.source)).font(.rounded(15, .heavy))
                    Text(Self.what(effect)).font(.rounded(12)).foregroundStyle(Theme.inkSoft)
                }
                Spacer()
                Text(Self.left(effect, now: tl.date)).font(.rounded(13, .heavy)).foregroundStyle(Theme.tealDark).monospacedDigit()
            }
        }
    }

    static func what(_ e: ActiveEffect) -> String {
        let pct = Int(((e.strength - 1) * 100).rounded())
        switch e.kind {
        case .encounters: return pct >= 0 ? "Wild Pokémon +\(pct)%" : "Wild Pokémon \(pct)%"
        case .items: return "Items +\(pct)%"
        case .repel: return "No wild Pokémon"
        case .exp: return "Exp +\(pct)%"
        case .friendship: return "Friendship ×\(Int(e.strength))"
        case .money: return "Pokédollars ×\(Int(e.strength))"
        case .calm: return "Wild Pokémon flee half as often"
        }
    }

    static func left(_ e: ActiveEffect, now: Date) -> String {
        if let s = e.stepsLeft { return "\(max(0, s).formatted()) steps" }
        guard let end = e.endsAt else { return "" }
        let t = max(0, Int(end.timeIntervalSince(now)))
        return t >= 3600 ? "\(t / 3600)h \((t % 3600) / 60)m" : "\(max(1, t / 60))m"
    }
}
