import SwiftUI

// MARK: - The Beekeeper's honey grove (a page of the Garden: swipe past your gardens)

/// The grove map: up to three honey trees (tap one to collect), each with a honey jar; trees you haven't got
/// yet stand faded with what they cost.
struct HoneyGrovePage: View {
    @EnvironmentObject private var store: GameStore
    @ObservedObject private var gfx = GardenGfx.shared
    @ObservedObject private var art = Gen4HoneyTree.shared
    let says: (String) -> Void

    var body: some View {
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
                            let sample = art.image(honey: false)
                            let w = sample.size.width * k, h = sample.size.height * k
                            if j < open, let tree = store.state.apiary.trees.first(where: { $0.id == j }) {
                                let b = store.apiaryBonuses(tree: j)
                                let honey = ApiaryRules.honey(tree, b, now: tl.date)
                                PixelImageView(image: art.image(honey: honey >= 1))
                                    .frame(width: w, height: h)
                                    .position(x: base.x, y: base.y - h / 2)
                                    .allowsHitTesting(false)
                                HoneyJar(honey: honey, capacity: b.capacity, size: tile * 0.8)
                                    .position(x: base.x + w * 0.62, y: base.y - tile * 0.35)
                                    .allowsHitTesting(false)
                                Color.white.opacity(0.001)
                                    .frame(width: w * 1.2, height: h)
                                    .contentShape(Rectangle())
                                    .position(x: base.x, y: base.y - h / 2)
                                    .onTapGesture { collect(j, bonuses: b) }
                                    .accessibilityLabel("Honey tree \(j + 1): \(Int(honey)) Honey")
                                // its workers bounce on the canopy
                                ForEach(Array(store.apiaryWorkers(tree: j).enumerated()), id: \.element.id) { n, mon in
                                    TreeHopper(mon: mon, size: tile * 1.05, delay: Double(n) * 0.23)
                                        .position(x: base.x + CGFloat(n - 1) * w * 0.3, y: base.y - h * (n == 1 ? 0.86 : 0.7))
                                        .allowsHitTesting(false)
                                }
                            } else {
                                // not yet yours: faded, with its price (bought in order)
                                PixelImageView(image: art.image(honey: false))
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
        .task { await art.load() }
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

/// A worker bouncing on top of its honey tree.
private struct TreeHopper: View {
    let mon: OwnedPokemon
    let size: CGFloat
    let delay: Double
    @State private var up = false

    var body: some View {
        LocalIcon(speciesID: mon.speciesID, shiny: mon.isShiny)
            .frame(width: size, height: size)
            .offset(y: up ? -size * 0.35 : 0)
            .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
            .onAppear {
                withAnimation(.easeOut(duration: 0.32).repeatForever(autoreverses: true).delay(delay)) { up = true }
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
            return "Bzz! My trees make Honey slowly on their own. Bug types can help — up to three on each tree."
        }
        return "Tap a tree when its jar has Honey. You'll need Honey to craft bait and lures."
    }
}

/// Each honey tree's Bug-type workers (up to three), their attributes, and buying more trees.
struct ApiaryPanel: View {
    @EnvironmentObject private var store: GameStore
    /// Which tree to add a worker to (opens the picker).
    @Binding var adding: Int?
    @State private var open = false

    var body: some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    SoundKit.shared.play(.select)
                    withAnimation(.spring(duration: 0.35)) { open.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Text("Hive").font(.rounded(17, .heavy)).foregroundStyle(.white)
                        Text("Bug types only").font(.rounded(12, .heavy)).foregroundStyle(Color(hex: 0xA8C838))
                        Spacer()
                        Text("Attributes").font(.rounded(13, .bold)).foregroundStyle(Theme.inkSoft)
                        Image(systemName: "chevron.down").font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.inkSoft)
                            .rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                treesLine
                if open {
                    VStack(alignment: .leading, spacing: 8) {
                        line("ant.fill", "Every Bug type", "+35% Honey on its tree, and the tree holds 1 more Honey")
                        ForEach(RanchAttribute.allCases, id: \.self) { a in line(a.symbol, a.name, text(a)) }
                        Text("A worker's attribute comes from its nature, as at the Ranch.")
                            .font(.rounded(12, .bold)).foregroundStyle(Theme.inkSoft)
                    }
                    .transition(.opacity)
                }
            }
            .padding(14)
            .glassCard(22)

            ForEach(store.state.apiary.trees) { tree in treeCard(tree.id) }
        }
    }

    private func treeCard(_ t: Int) -> some View {
        let list = store.apiaryWorkers(tree: t)
        let b = store.apiaryBonuses(tree: t)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tree \(t + 1)").font(.rounded(17, .heavy)).foregroundStyle(.white)
                Text("\(list.count)/\(Apiary.workersPerTree)").font(.rounded(14, .bold)).foregroundStyle(Theme.inkSoft)
                Spacer()
                Text("1 Honey / \(hours(b.hoursPerHoney)) · holds \(b.capacity)").font(.rounded(12, .bold)).foregroundStyle(Theme.inkSoft)
            }
            ForEach(list) { mon in
                let a = RanchAttribute.of(nature: mon.nature)
                HStack(spacing: 10) {
                    LocalIcon(speciesID: mon.speciesID, shiny: mon.isShiny).frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(mon.name)  Lv. \(mon.level)").font(.rounded(15, .heavy)).foregroundStyle(.white)
                        Label("\(a.name) · \(text(a))", systemImage: a.symbol).font(.rounded(11, .bold))
                            .foregroundStyle(.orange)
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
            if list.count < Apiary.workersPerTree {
                Button { SoundKit.shared.play(.openPC); adding = t } label: {
                    Label("Add a Bug type", systemImage: "plus").font(.rounded(14, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .glassCapsule(tint: Color(hex: 0xE8A02A), interactive: true)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .glassCard(22)
    }

    /// How many trees you have and what the next one needs.
    private var treesLine: some View {
        let n = store.state.apiary.trees.count
        return HStack(spacing: 8) {
            Image(systemName: "tree.fill").foregroundStyle(Color(hex: 0xE8C030))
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
        case .strong: return "+25% more Honey"
        case .steady: return "+10% more Honey"
        case .swift: return "+15% more Honey"
        case .clever: return "15% chance of a bonus Honey"
        case .lucky: return "10% chance of a berry from the hive"
        case .sturdy: return "double friendship"
        }
    }

    private func hours(_ h: Double) -> String {
        guard h.isFinite else { return "—" }
        let m = Int((h * 60).rounded())
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
    }
}
