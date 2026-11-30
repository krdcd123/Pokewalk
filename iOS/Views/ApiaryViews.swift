import SwiftUI

// MARK: - The Beekeeper's honey grove (a page of the Garden: swipe past your gardens)

/// The grove map: up to three honey trees (tap one to collect), each with a honey jar; trees you haven't got
/// yet stand faded with what they cost.
struct HoneyGrovePage: View {
    @EnvironmentObject private var store: GameStore
    @ObservedObject private var gfx = GardenGfx.shared
    let says: (String) -> Void

    var body: some View {
        let b = store.apiaryBonuses
        let open = store.state.apiary.trees.count
        GeometryReader { geo in
            let k = geo.size.width / CGFloat(GardenGfx.fieldWidth * 16)      // points per pixel
            let tile = 16 * k
            ZStack(alignment: .topLeading) {
                if let img = gfx.grove(openTrees: 0) {
                    PixelImageView(image: img).frame(width: geo.size.width, height: geo.size.height)
                } else {
                    Color(red: 0.45, green: 0.77, blue: 0.64)
                    ProgressView().tint(.white).frame(width: geo.size.width, height: geo.size.height)
                }
                TimelineView(.periodic(from: .now, by: 1)) { tl in
                    ZStack(alignment: .topLeading) {
                        Color.clear.frame(width: geo.size.width, height: geo.size.height)
                        ForEach(0..<Apiary.maxTrees, id: \.self) { j in
                            let o = GardenGfx.groveTree(j)
                            let base = CGPoint(x: CGFloat(o.x) * tile, y: CGFloat(o.y) * tile)
                            let w = CGFloat(HoneyTreeSprite.width) * k, h = CGFloat(HoneyTreeSprite.height) * k
                            if j < open, let tree = store.state.apiary.trees.first(where: { $0.id == j }) {
                                let honey = ApiaryRules.honey(tree, b, now: tl.date)
                                PixelImageView(image: HoneyTreeSprite.image(honey: honey >= 1))
                                    .frame(width: w, height: h)
                                    .position(x: base.x, y: base.y - h / 2)
                                    .allowsHitTesting(false)
                                if !store.apiaryWorkers.isEmpty {
                                    Bees(seed: j, area: w * 1.3, date: tl.date)
                                        .position(x: base.x, y: base.y - h * 0.68)
                                        .allowsHitTesting(false)
                                }
                                HoneyJar(honey: honey, capacity: b.capacity, size: tile * 0.85)
                                    .position(x: base.x + w * 0.42, y: base.y - tile * 0.2)
                                    .allowsHitTesting(false)
                                Color.white.opacity(0.001)
                                    .frame(width: w * 1.2, height: h)
                                    .contentShape(Rectangle())
                                    .position(x: base.x, y: base.y - h / 2)
                                    .onTapGesture { collect(j, bonuses: b) }
                                    .accessibilityLabel("Honey tree \(j + 1): \(Int(honey)) Honey")
                            } else {
                                // not yet yours: faded, with its price (bought in order)
                                PixelImageView(image: HoneyTreeSprite.image(honey: false))
                                    .frame(width: w, height: h)
                                    .saturation(0)
                                    .opacity(0.4)
                                    .position(x: base.x, y: base.y - h / 2)
                                    .allowsHitTesting(false)
                                lockedSign(j, open: open)
                                    .position(x: base.x, y: base.y - h * 0.55)
                            }
                        }
                    }
                }
            }
        }
    }

    private func lockedSign(_ j: Int, open: Int) -> some View {
        let next = j == open
        let price = Apiary.treePrice(j)
        let afford = store.state.money >= price
        return Button { if next { buy() } else { says("Plant tree \(open + 1) first — trees are planted in order.") } } label: {
            VStack(spacing: 3) {
                Image(systemName: next ? "plus" : "lock.fill").font(.system(size: 13, weight: .heavy))
                Text("Tree \(j + 1)").font(.rounded(11, .heavy))
                Text(next ? "₽\(price.formatted())" : "after tree \(j)").font(.rounded(10, .bold))
                    .foregroundStyle(next && !afford ? Color(hex: 0xFFB0A0) : .white.opacity(0.9))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 9).padding(.vertical, 7)
            .glassCapsule(tint: next && afford ? Theme.teal : nil, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(next ? "Plant tree \(j + 1) for \(price) Pokédollars" : "Tree \(j + 1), locked")
    }

    private func collect(_ j: Int, bonuses b: ApiaryBonuses) {
        if let r = store.collectHoney(tree: j) {
            Haptics.hold()
            SoundKit.shared.play(.useItem)
            var text = "You collected \(r.honey) Honey!"
            if r.bonusHoney > 0 { text += " Your Clever helpers found 1 more." }
            if let berry = r.berry { text += " There was a \(Dex.itemName(berry)) in the hive, too!" }
            says(text)
        } else {
            Haptics.tap()
            let next = ApiaryRules.nextHoney(store.state.apiary.trees.first { $0.id == j } ?? HoneyTree(id: j), b)
            says(next.map { "No Honey yet — the next drop's ready in \(RanchView.countdown($0.timeIntervalSinceNow))." }
                 ?? "This tree's busy. Check back soon!")
        }
    }

    private func buy() {
        let n = store.state.apiary.trees.count
        let price = Apiary.treePrice(n)
        if store.buyHoneyTree() {
            Haptics.hold()
            SoundKit.shared.play(.useItem)
            says(n + 1 == Apiary.maxTrees ? "All three honey trees are yours now. Plenty of Honey!" : "A new honey tree! That's \(n + 1) of \(Apiary.maxTrees).")
        } else {
            Haptics.tap()
            says("Tree \(n + 1) costs ₽\(price.formatted()). You have ₽\(store.state.money.formatted()).")
        }
    }
}

/// A little honey jar that fills up, with how many whole Honey are waiting.
private struct HoneyJar: View {
    let honey: Double
    let capacity: Int
    let size: CGFloat

    var body: some View {
        let whole = Int(floor(honey))
        let frac = min(1, honey / Double(max(1, capacity)))
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: size * 0.22).fill(.black.opacity(0.35))
            RoundedRectangle(cornerRadius: size * 0.22)
                .fill(LinearGradient(colors: [Color(hex: 0xFFD45A), Color(hex: 0xE89B1C)], startPoint: .top, endPoint: .bottom))
                .frame(height: size * frac)
        }
        .frame(width: size, height: size)
        .overlay(RoundedRectangle(cornerRadius: size * 0.22).stroke(.white.opacity(0.85), lineWidth: 1.5))
        .overlay(alignment: .topTrailing) {
            if whole > 0 {
                Text("\(whole)").font(.rounded(size * 0.42, .black)).foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .background(Capsule().fill(Color(hex: 0xE89B1C)))
                    .offset(x: size * 0.35, y: -size * 0.3)
            }
        }
        .shadow(color: whole >= capacity ? Color(hex: 0xFFD45A).opacity(0.9) : .clear, radius: 6)
    }
}

/// A few bees looping around a tree.
private struct Bees: View {
    let seed: Int
    let area: CGFloat
    let date: Date

    var body: some View {
        let t = date.timeIntervalSinceReferenceDate
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                let a = t * (0.9 + Double(i) * 0.3) + Double(seed * 3 + i) * 2.1
                Text("🐝").font(.system(size: area * 0.16))
                    .offset(x: CGFloat(cos(a)) * area * 0.45, y: CGFloat(sin(a * 1.3)) * area * 0.3)
                    .animation(.linear(duration: 1), value: date)
            }
        }
    }
}

/// The Beekeeper's card, in place of the Aroma Lady's while you're at the honey trees.
struct BeekeeperCard: View {
    @EnvironmentObject private var store: GameStore
    @ObservedObject private var gfx = GardenGfx.shared
    let says: String?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Group {
                if let img = gfx.beekeeper { PixelImageView(image: img) } else { ProgressView() }
            }
            .frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 8) {
                Text("Beekeeper").font(.rounded(13, .heavy)).foregroundStyle(Color(hex: 0xE8A02A))
                Text(says ?? greeting).font(.rounded(15, .bold)).foregroundStyle(.white)
                    .lineLimit(4).minimumScaleFactor(0.75)
                    .contentTransition(.opacity)
                HStack(spacing: 6) {
                    ItemSprite(key: "honey").frame(width: 22, height: 22)
                    Text("\(store.state.bag["honey"] ?? 0) Honey").font(.rounded(13, .heavy)).foregroundStyle(.white)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(height: GardenView.npcCardHeight)
        .glassCard(22)
    }

    private var greeting: String {
        if store.apiaryWorkers.isEmpty {
            return "Bzz! My trees make Honey slowly on their own. Send me some helpers — Bug types are naturals!"
        }
        return "Tap a tree when its jar has Honey. You'll need Honey to craft bait and lures."
    }
}

/// Bonuses and workers for the honey trees (same attributes as the Ranch).
struct ApiaryPanel: View {
    @EnvironmentObject private var store: GameStore
    @Binding var adding: Bool
    @State private var open = false

    var body: some View {
        let b = store.apiaryBonuses
        let list = store.apiaryWorkers
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    SoundKit.shared.play(.select)
                    withAnimation(.spring(duration: 0.35)) { open.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Text("Hive").font(.rounded(17, .heavy)).foregroundStyle(.white)
                        HStack(spacing: 4) {
                            ForEach(RanchAttribute.allCases.filter { (b.counts[$0] ?? 0) > 0 }, id: \.self) { a in
                                Image(systemName: a.symbol).font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
                                    .frame(width: 22, height: 22).background(Circle().fill(Color.orange.opacity(0.8)))
                            }
                        }
                        Spacer()
                        Text("1 Honey / \(hours(b.hoursPerHoney)) per tree").font(.rounded(13, .bold)).foregroundStyle(Theme.inkSoft)
                        Image(systemName: "chevron.down").font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.inkSoft)
                            .rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                treesLine
                if open {
                    VStack(alignment: .leading, spacing: 8) {
                        line("ant.fill", "Types", "Bug +35%, Grass +20%, Flying +12%, others +5% each. 2 Bug types: trees hold 1 more; 4: 3 more.")
                        ForEach(RanchAttribute.allCases, id: \.self) { a in
                            line(a.symbol, "\(a.name) (\(b.counts[a] ?? 0))", text(a))
                        }
                        Divider().overlay(.white.opacity(0.2))
                        Text("Each tree holds \(b.capacity) Honey · \(Int(b.cleverChance * 100))% bonus Honey · \(Int(b.luckyChance * 100))% berry")
                            .font(.rounded(12, .bold)).foregroundStyle(.white)
                    }
                    .transition(.opacity)
                }
            }
            .padding(14)
            .glassCard(22)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Beekeepers").font(.rounded(17, .heavy)).foregroundStyle(.white)
                    Text("\(list.count)/\(Apiary.maxWorkers)").font(.rounded(14, .bold)).foregroundStyle(Theme.inkSoft)
                    Spacer()
                    if list.count < Apiary.maxWorkers {
                        Button { SoundKit.shared.play(.openPC); adding = true } label: {
                            Label("Add", systemImage: "plus").font(.rounded(14, .heavy))
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .glassCapsule(tint: Color(hex: 0xE8A02A), interactive: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if list.isEmpty {
                    Text("Put Pokémon from your boxes to work here. Their nature gives an attribute, like at the Ranch, and Bug, Grass and Flying types make the most Honey. Workers gain friendship every time you collect.")
                        .font(.rounded(13, .semibold)).foregroundStyle(Theme.inkSoft)
                }
                ForEach(list) { mon in
                    let a = RanchAttribute.of(nature: mon.nature)
                    HStack(spacing: 10) {
                        LocalIcon(speciesID: mon.speciesID, shiny: mon.isShiny).frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(mon.name)  Lv. \(mon.level)").font(.rounded(15, .heavy)).foregroundStyle(.white)
                            HStack(spacing: 6) {
                                Label(a.name, systemImage: a.symbol).font(.rounded(11, .bold))
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Capsule().fill(Color.orange.opacity(0.35)))
                                Text("\(BeeAffinity.label(mon.species.types)) +\(Int(BeeAffinity.of(mon.species.types) * 100))%")
                                    .font(.rounded(11, .bold)).foregroundStyle(Theme.inkSoft)
                            }
                            .foregroundStyle(.white)
                        }
                        Spacer(minLength: 0)
                        Button { store.removeApiaryWorker(mon.id); SoundKit.shared.play(.select) } label: {
                            Image(systemName: "xmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
                                .frame(width: 30, height: 30).glassCircle()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Stop \(mon.name) keeping bees")
                    }
                }
            }
            .padding(14)
            .glassCard(22)
        }
    }

    /// How many trees you have and what the next one needs.
    private var treesLine: some View {
        let n = store.state.apiary.trees.count
        return HStack(spacing: 8) {
            Image(systemName: "tree.fill").foregroundStyle(Color(hex: 0x7BD583))
            Text("Honey trees \(n)/\(Apiary.maxTrees)").font(.rounded(13, .heavy)).foregroundStyle(.white)
            Spacer()
            if n < Apiary.maxTrees {
                let price = Apiary.treePrice(n)
                Button {
                    if store.buyHoneyTree() { Haptics.hold(); SoundKit.shared.play(.useItem) } else { Haptics.tap() }
                } label: {
                    Text("Tree \(n + 1): ₽\(price.formatted())").font(.rounded(12, .heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .glassCapsule(tint: store.state.money >= price ? Theme.teal : nil, interactive: true)
                }
                .buttonStyle(.plain)
                .disabled(store.state.money < price)
            } else {
                Text("All planted").font(.rounded(12, .bold)).foregroundStyle(Theme.inkSoft)
            }
        }
    }

    private func line(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.orange).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.rounded(13, .heavy)).foregroundStyle(.white)
                Text(text).font(.rounded(12, .semibold)).foregroundStyle(Theme.inkSoft)
            }
        }
    }

    private func text(_ a: RanchAttribute) -> String {
        switch a {
        case .strong: return "+25% Honey"
        case .steady: return "+10% Honey"
        case .swift: return "+15% Honey (busy wings)"
        case .clever: return "15% chance of a bonus Honey per collection (each)"
        case .lucky: return "10% chance of a berry from the hive per collection (each)"
        case .sturdy: return "Double friendship from collecting"
        }
    }

    private func hours(_ h: Double) -> String {
        guard h.isFinite else { return "—" }
        let m = Int((h * 60).rounded())
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
    }
}
