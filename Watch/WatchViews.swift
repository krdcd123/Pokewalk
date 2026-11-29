import SwiftUI
import MapKit
import ImageIO
import WatchKit

/// Screens in the watch app (also where a tapped notification can jump to).
enum WatchRoute: Hashable {
    case party, bag, wild, map, workout, garden, activities, pokeJump
    case summary(String)    // party member id
    case battle(String)     // wild Pokémon id
}

// MARK: - Root: the condensed menu

struct WatchRootView: View {
    @ObservedObject private var model = WatchModel.shared
    @ObservedObject private var workout = WatchWorkout.shared

    var body: some View {
        if workout.isActive {
            // During a workout the app shows the live workout screen
            WorkoutLiveView().watchBackdrop()
        } else {
            menuStack
                .alert(workout.summary ?? "", isPresented: Binding(get: { workout.summary != nil },
                                                                   set: { if !$0 { workout.summary = nil } })) {
                    Button("OK") { workout.summary = nil }
                }
        }
    }

    private var menuStack: some View {
        NavigationStack(path: $model.path) {
            Group {
                if model.hasData {
                    MenuPage()
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "iphone.and.arrow.forward").font(.largeTitle)
                        Text("Open PokéWalk on your iPhone and pick a partner.")
                            .multilineTextAlignment(.center).font(.footnote)
                    }
                }
            }
            .watchBackdrop()
            .navigationDestination(for: WatchRoute.self) { route in
                Group {
                    switch route {
                    case .party: PartyPage()
                    case .bag: BagPage()
                    case .wild: WildPage()
                    case .map: WatchMapPage()
                    case .workout: WorkoutPickerPage()
                    case .garden: GardenPage()
                    case .activities: ActivitiesPage()
                    case .pokeJump: WatchPokeJumpView()
                    case .summary(let id): SummaryPage(memberID: id)
                    case .battle(let id): BattlePage(wildID: id)
                    }
                }
                .watchBackdrop()
            }
        }
    }
}

struct MenuPage: View {
    @ObservedObject private var model = WatchModel.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if let buddy = model.snapshot.buddy {
                    NavigationLink(value: WatchRoute.summary(buddy.id)) { BuddyHeader(member: buddy) }
                        .buttonStyle(.plain)
                }
                MenuTile(title: "Workouts", subtitle: "Swim, cycle, run, gym…", system: "figure.mixed.cardio",
                         tint: Color(hex: 0x9BE15D), badge: 0, route: .workout)
                MenuTile(title: "Party", subtitle: "\(model.snapshot.party.count) Pokémon", system: "circle.grid.2x2.fill",
                         tint: Color(hex: 0x4FA3F7), badge: model.snapshot.party.contains { $0.heldItem != nil } ? -1 : 0,
                         route: .party)
                MenuTile(title: "Bag", subtitle: "₽\(model.snapshot.money.formatted())", system: "bag.fill",
                         tint: Color(hex: 0xE8A23A), badge: 0, route: .bag)
                MenuTile(title: "Wild", subtitle: model.snapshot.wild.isEmpty ? "\(model.liveStepsToEncounter) steps to go" : "Waiting to be caught",
                         system: "leaf.fill", tint: Color(hex: 0x4CC76E), badge: model.snapshot.wild.count, route: .wild)
                MenuTile(title: "Activities", subtitle: ActivitiesPage.subtitle(model.snapshot), system: "tent.2.fill",
                         tint: Color(hex: 0xE86FB0), badge: ActivitiesPage.badge(model.snapshot), route: .activities)
                MenuTile(title: "Map", subtitle: "Where you are", system: "map.fill",
                         tint: Color(hex: 0x3FB8AF), badge: 0, route: .map)
                if let status = model.syncStatus {
                    Text(status).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                Button { model.requestPhoneSync() } label: {
                    Label("Sync", systemImage: "arrow.triangle.2.circlepath").font(.footnote)
                }
                .glassButton()
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle("Menu")
    }
}

/// Your walking buddy at the top of the menu.
struct BuddyHeader: View {
    @ObservedObject private var model = WatchModel.shared
    let member: WatchSnapshot.Member

    var body: some View {
        let live = model.live(member)
        HStack(spacing: 8) {
            HoppingIcon(member: member, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(member.name).font(.headline).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("Lv\(live.level)").font(.footnote.weight(.semibold)).monospacedDigit()
                }
                ExpBar(progress: live.progress, tint: Color(hex: 0x4FA3F7), height: 5)
                Text(live.readyToEvolve ? "Ready to evolve!" : "\(live.stepsToNext.formatted()) steps to next")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(10)
        .glassCard()
    }
}

struct MenuTile: View {
    let title: String
    let subtitle: String
    let system: String
    let tint: Color
    let badge: Int          // -1 = red dot, 0 = none, n = number
    let route: WatchRoute

    var body: some View {
        NavigationLink(value: route) {
            HStack(spacing: 10) {
                Image(systemName: system).font(.title3).foregroundStyle(tint).frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if badge > 0 {
                    Text("\(badge)").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(.red))
                } else if badge < 0 {
                    HeldDot(size: 9)
                }
            }
            .padding(.vertical, 10).padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .glassCard(tint: tint)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Party

struct PartyPage: View {
    @ObservedObject private var model = WatchModel.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                ForEach(model.snapshot.party) { member in
                    NavigationLink(value: WatchRoute.summary(member.id)) { PartyRow(member: member) }
                        .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Party")
    }
}

struct PartyRow: View {
    @ObservedObject private var model = WatchModel.shared
    let member: WatchSnapshot.Member

    var body: some View {
        let live = model.live(member)
        HStack(spacing: 8) {
            HoppingIcon(member: member, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 3) {
                    Text(member.name).font(.footnote.weight(.semibold)).lineLimit(1)
                    if member.isBuddy { Image(systemName: "figure.walk").font(.caption2).foregroundStyle(.green) }
                    Spacer(minLength: 0)
                    Text("Lv\(live.level)").font(.caption2.weight(.semibold)).monospacedDigit()
                }
                ExpBar(progress: live.progress, tint: Color(hex: 0x4FA3F7), height: 4)
            }
        }
        .padding(.vertical, 7).padding(.horizontal, 8)
        .glassCard(14)
    }
}

struct SummaryPage: View {
    @ObservedObject private var model = WatchModel.shared
    let memberID: String
    @State private var note: String?
    @State private var busy = false

    var body: some View {
        if let member = model.snapshot.party.first(where: { $0.id == memberID }) {
            let live = model.live(member)
            ScrollView {
                VStack(spacing: 6) {
                    WatchAnimatedSprite(speciesID: member.speciesID, shiny: member.isShiny)
                        .frame(height: 76)
                    HStack(spacing: 4) {
                        Text(member.name).font(.headline).lineLimit(1)
                        if member.isShiny { Text("✨").font(.caption) }
                        genderMark(member.gender)
                    }
                    VStack(spacing: 5) {
                        infoRow("Level", "\(live.level)")
                        ExpBar(progress: live.progress, tint: Color(hex: 0x4FA3F7), height: 5)
                        infoRow("To next level", live.readyToEvolve ? "Ready to evolve!" : "\(live.stepsToNext.formatted()) steps")
                        infoRow("Steps walked", (member.stepsWalked + (member.isBuddy ? model.stepsSinceSync : 0)).formatted())
                        infoRow("Type", member.species.types.map(\.displayName).joined(separator: " / "))
                    }
                    .padding(10)
                    .glassCard()

                    if !member.isBuddy {
                        Button {
                            busy = true
                            Task { note = await model.makeBuddy(member); busy = false }
                        } label: {
                            Label(busy ? "Switching…" : "Make walking buddy", systemImage: "figure.walk")
                                .frame(maxWidth: .infinity)
                        }
                        .glassButton(tint: Color(hex: 0x4CC76E))
                        .disabled(busy)
                    }

                    if let item = member.heldItem {
                        VStack(spacing: 6) {
                            HStack(spacing: 6) {
                                ItemIcon(key: item).frame(width: 22, height: 22)
                                Text(Dex.itemName(item)).font(.footnote).lineLimit(1)
                                Spacer(minLength: 0)
                                HeldDot(size: 8)
                            }
                            Button {
                                busy = true
                                Task { note = await model.takeItem(from: member); busy = false }
                            } label: {
                                Text(busy ? "Taking…" : "Take item").frame(maxWidth: .infinity)
                            }
                            .glassButton(tint: .red)
                            .disabled(busy)
                        }
                        .padding(10)
                        .glassCard()
                    }
                    if let note { Text(note).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                }
            }
            .navigationTitle(member.isBuddy ? "Buddy" : "Summary")
        } else {
            Text("Not in your party any more.").font(.footnote)
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder private func genderMark(_ g: Gender) -> some View {
        switch g {
        case .male: Text("♂").font(.caption.bold()).foregroundStyle(Color(hex: 0x4FA3F7))
        case .female: Text("♀").font(.caption.bold()).foregroundStyle(Color(hex: 0xF06292))
        default: EmptyView()
        }
    }
}

// MARK: - Bag

struct BagPage: View {
    @ObservedObject private var model = WatchModel.shared

    var body: some View {
        let pockets = ["Balls", "Berries", "Items", "Key items"].filter { p in model.snapshot.bag.contains { $0.pocket == p } }
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if pockets.isEmpty {
                    Text("Your Bag is empty.").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
                ForEach(pockets, id: \.self) { pocket in
                    Text(pocket).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
                    VStack(spacing: 0) {
                        let lines = model.snapshot.bag.filter { $0.pocket == pocket }
                        ForEach(lines) { line in
                            HStack(spacing: 8) {
                                ItemIcon(key: line.key).frame(width: 22, height: 22)
                                Text(line.name).font(.footnote).lineLimit(1)
                                Spacer(minLength: 0)
                                Text("×\(line.count)").font(.footnote.weight(.semibold)).monospacedDigit()
                            }
                            .padding(.vertical, 6).padding(.horizontal, 10)
                            if line.id != lines.last?.id { Divider().opacity(0.3) }
                        }
                    }
                    .glassCard(14)
                }
            }
        }
        .navigationTitle("Bag")
    }
}

// MARK: - Wild Pokémon

struct WildPage: View {
    @ObservedObject private var model = WatchModel.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                if model.snapshot.wild.isEmpty {
                    VStack(spacing: 4) {
                        Image(systemName: "leaf").font(.title3)
                        Text("No wild Pokémon right now.").font(.footnote)
                        Text("\(model.liveStepsToEncounter.formatted()) steps to the next one").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(12).frame(maxWidth: .infinity).glassCard()
                }
                ForEach(model.snapshot.wild) { w in
                    NavigationLink(value: WatchRoute.battle(w.id)) {
                        HStack(spacing: 8) {
                            WildIcon(wild: w, size: 34, hop: true)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 3) {
                                    Text(w.unknown ? "???" : w.species.name).font(.footnote.weight(.semibold)).lineLimit(1)
                                    if w.isShiny && !w.unknown { Text("✨").font(.caption2) }
                                }
                                Text("Lv\(w.level) · leaves \(w.expiresAt, style: .relative)")
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 7).padding(.horizontal, 8)
                        .glassCard(14, tint: Color(hex: 0x4CC76E))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Wild")
    }
}

struct BattlePage: View {
    @ObservedObject private var model = WatchModel.shared
    @Environment(\.dismiss) private var dismiss
    let wildID: String

    @State private var wild: WatchSnapshot.Wild?
    @State private var message = ""
    @State private var ball: BallKind = .poke
    @State private var busy = false
    @State private var ended = false
    @State private var caught = false
    @State private var wobble = 0.0
    @State private var showBall = false

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                ZStack {
                    if let wild, !showBall, !caught {
                        WildIcon(wild: wild, size: 56, hop: !busy)
                            .transition(.scale.combined(with: .opacity))
                    }
                    if showBall || caught {
                        ItemIcon(key: ball.itemKey).frame(width: 30, height: 30)
                            .rotationEffect(.degrees(wobble))
                            .transition(.scale)
                    }
                }
                .frame(height: 60)

                if let wild {
                    HStack(spacing: 3) {
                        Text(wild.unknown ? "???" : wild.species.name).font(.headline).lineLimit(1)
                        if wild.isShiny && !wild.unknown { Text("✨").font(.caption) }
                        Text("Lv\(wild.level)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }

                Text(message.isEmpty ? " " : message)
                    .font(.caption2).multilineTextAlignment(.center).lineLimit(3)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .padding(6).glassCard(12)

                if ended {
                    Button { dismiss() } label: { Text(caught ? "Done" : "Back").frame(maxWidth: .infinity) }
                        .glassButton(tint: caught ? Color(hex: 0x4CC76E) : nil)
                } else {
                    ballPicker
                    HStack(spacing: 6) {
                        Button { act("berry") } label: {
                            VStack(spacing: 0) {
                                Image(systemName: "leaf.circle.fill")
                                Text("\(model.berryCount)").font(.system(size: 10, weight: .semibold)).monospacedDigit()
                            }.frame(maxWidth: .infinity)
                        }
                        .glassButton(tint: Color(hex: 0x4CC76E))
                        .disabled(busy || model.berryCount == 0)

                        Button { act("ball") } label: {
                            VStack(spacing: 0) {
                                ItemIcon(key: ball.itemKey).frame(width: 18, height: 18)
                                Text("Throw").font(.system(size: 10, weight: .semibold))
                            }.frame(maxWidth: .infinity)
                        }
                        .glassButton(tint: .red)
                        .disabled(busy || model.ballCount(ball) == 0)

                        Button { act("run") } label: {
                            VStack(spacing: 0) {
                                Image(systemName: "figure.run")
                                Text("Run").font(.system(size: 10, weight: .semibold))
                            }.frame(maxWidth: .infinity)
                        }
                        .glassButton(tint: .blue)
                        .disabled(busy)
                    }
                }
            }
        }
        .navigationTitle("Wild")
        .task {
            wild = model.snapshot.wild.first { $0.id == wildID }
            pickAvailableBall()
            guard wild != nil else { message = "It's gone…"; ended = true; return }
            busy = true
            let r = await model.battle(wildID, action: "start")
            message = r.message
            if r.ended { ended = true }
            busy = false
        }
    }

    /// Owned balls as a small row; tap one to choose it.
    private var ballPicker: some View {
        let owned = BallKind.allCases.filter { model.ballCount($0) > 0 }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(owned) { k in
                    Button { ball = k; WKInterfaceDevice.current().play(.click) } label: {
                        HStack(spacing: 2) {
                            ItemIcon(key: k.itemKey).frame(width: 16, height: 16)
                            Text("\(model.ballCount(k))").font(.system(size: 10, weight: .semibold)).monospacedDigit()
                        }
                        .padding(.horizontal, 6).padding(.vertical, 4)
                        .background(Capsule().strokeBorder(k == ball ? Color.white : .clear, lineWidth: 1.5))
                        .glassCard(20)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func pickAvailableBall() {
        if model.ballCount(ball) == 0, let k = BallKind.allCases.first(where: { model.ballCount($0) > 0 }) { ball = k }
    }

    private func act(_ action: String) {
        guard !busy else { return }
        busy = true
        WKInterfaceDevice.current().play(.click)
        Task {
            if action == "ball" {
                message = "You threw a \(ball.name)!"
                withAnimation(.spring(duration: 0.35)) { showBall = true }
            }
            let r = await model.battle(wildID, action: action, ball: action == "ball" ? ball : nil)
            if action == "ball" && !r.unreachable {
                // Wobble once per shake, like the games
                for _ in 0..<min(r.shakes, 3) {
                    try? await Task.sleep(for: .milliseconds(250))
                    withAnimation(.easeInOut(duration: 0.15)) { wobble = -22 }
                    try? await Task.sleep(for: .milliseconds(160))
                    withAnimation(.easeInOut(duration: 0.15)) { wobble = 22 }
                    try? await Task.sleep(for: .milliseconds(160))
                    withAnimation(.easeInOut(duration: 0.15)) { wobble = 0 }
                    WKInterfaceDevice.current().play(.click)
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
            if r.caught {
                caught = true
                WKInterfaceDevice.current().play(.success)
            } else {
                withAnimation(.spring(duration: 0.35)) { showBall = false }
                if r.ended { WKInterfaceDevice.current().play(.failure) }
            }
            message = r.message
            ended = r.ended
            pickAvailableBall()
            busy = false
        }
    }
}

// MARK: - Map

/// Where you are, with your buddy in a circle — a small version of the phone's map, with today's route.
struct WatchMapPage: View {
    @ObservedObject private var model = WatchModel.shared
    @StateObject private var locator = WatchLocator()
    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)

    var body: some View {
        Map(position: $position) {
            ForEach(Array(model.snapshot.trail.enumerated()), id: \.offset) { _, seg in
                MapPolyline(coordinates: Self.coords(seg.coords))
                    .stroke(seg.drive ? Color(hex: 0xE05A4F) : Color(hex: 0x3FB8AF),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            if let here = locator.location?.coordinate ?? phoneCoordinate {
                Annotation("", coordinate: here, anchor: .center) { BuddyMarker() }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .navigationTitle("Map")
        .onAppear {
            locator.start()
            if let c = phoneCoordinate, locator.location == nil {
                position = .camera(MapCamera(centerCoordinate: c, distance: 600))
            }
        }
        .onDisappear { locator.stop() }
        .onChange(of: locator.location) { _, loc in
            guard let loc else { return }
            withAnimation { position = .camera(MapCamera(centerCoordinate: loc.coordinate, distance: 600)) }
        }
    }

    private var phoneCoordinate: CLLocationCoordinate2D? {
        guard let lat = model.snapshot.latitude, let lon = model.snapshot.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    static func coords(_ flat: [Double]) -> [CLLocationCoordinate2D] {
        stride(from: 0, to: flat.count - 1, by: 2).map { CLLocationCoordinate2D(latitude: flat[$0], longitude: flat[$0 + 1]) }
    }
}

/// Your buddy's box icon in a glassy circle, like on the phone's map.
struct BuddyMarker: View {
    @ObservedObject private var model = WatchModel.shared

    var body: some View {
        ZStack {
            Circle().fill(.ultraThinMaterial)
            Circle().strokeBorder(.white, lineWidth: 2)
            if let buddy = model.snapshot.buddy {
                BoxIcon(speciesID: buddy.speciesID, shiny: buddy.isShiny)
                    .id("\(buddy.speciesID)-\(buddy.isShiny)-\(model.spriteVersion)")
                    .padding(5)
            } else {
                Image(systemName: "figure.walk").foregroundStyle(.white)
            }
        }
        .frame(width: 38, height: 38)
        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
    }
}

/// The watch's own location while the map is open (falls back to the phone's last position).
@MainActor
final class WatchLocator: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var location: CLLocation?
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 10
    }

    func start() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
    }

    func stop() { manager.stopUpdatingLocation() }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last, loc.horizontalAccuracy > 0, loc.horizontalAccuracy < 100 else { return }
        Task { @MainActor in self.location = loc }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

// MARK: - Sprites

/// Box icon that hops while you're looking at it (stays still in always-on mode).
struct HoppingIcon: View {
    @ObservedObject private var model = WatchModel.shared
    @Environment(\.isLuminanceReduced) private var dimmed
    let member: WatchSnapshot.Member
    var size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let up = !dimmed && Self.hopUp(ctx.date)
            BoxIcon(speciesID: member.speciesID, shiny: member.isShiny)
                .id("\(member.speciesID)-\(member.isShiny)-\(model.spriteVersion)")
                .frame(width: size, height: size)
                .offset(y: up ? -size * 0.08 : 0)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .topTrailing) { if member.heldItem != nil { HeldDot(size: max(7, size * 0.22)) } }
    }

    /// Up for a quarter second, down for a quarter second. Worked out in Double on purpose:
    /// the watch is 32-bit, so turning "seconds since 2001 ÷ 0.25" into an Int overflows and crashes.
    static func hopUp(_ date: Date) -> Bool {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.5) < 0.25
    }
}

struct WildIcon: View {
    @ObservedObject private var model = WatchModel.shared
    @Environment(\.isLuminanceReduced) private var dimmed
    let wild: WatchSnapshot.Wild
    var size: CGFloat
    var hop: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let up = hop && !dimmed && HoppingIcon.hopUp(ctx.date)
            BoxIcon(speciesID: wild.speciesID, shiny: wild.isShiny && !wild.unknown)
                .colorMultiply(wild.unknown ? .black : .white)
                .id("\(wild.speciesID)-\(wild.isShiny)-\(model.spriteVersion)")
                .frame(width: size, height: size)
                .offset(y: up ? -size * 0.08 : 0)
        }
        .frame(width: size, height: size)
    }
}

/// Cropped box icon (shiny when it's shiny).
struct BoxIcon: View {
    let speciesID: Int
    var shiny = false

    var body: some View {
        if let image = LocalIcon.trimmedImage(for: speciesID, shiny: shiny) {
            image.resizable().interpolation(.none).scaledToFit()
        } else {
            Image(systemName: "circle.dashed").resizable().scaledToFit().padding(6).foregroundStyle(.secondary)
        }
    }
}

struct ItemIcon: View {
    let key: String
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().interpolation(.none).scaledToFit()
            } else if let ball = BallKind.allCases.first(where: { $0.itemKey == key }) {
                BallGlyph(kind: ball)
            } else {
                Image(systemName: "shippingbox.fill").resizable().scaledToFit().foregroundStyle(.secondary).padding(2)
            }
        }
        .task(id: key) {
            let file = SharedStore.itemFile(key)
            if let ui = UIImage(contentsOfFile: file.path) { image = ui; return }
            if await SharedStore.fetch(SharedStore.remoteItemURL(key), to: file) != nil {
                image = UIImage(contentsOfFile: file.path)
            }
        }
    }
}

/// Full animated Gen 5 sprite for the summary (falls back to the box icon).
struct WatchAnimatedSprite: View {
    let speciesID: Int
    let shiny: Bool
    @Environment(\.isLuminanceReduced) private var dimmed
    @State private var frames: [(image: UIImage, delay: Double)] = []

    var body: some View {
        Group {
            if frames.isEmpty {
                BoxIcon(speciesID: speciesID, shiny: shiny)
            } else if frames.count == 1 || dimmed {
                pixel(frames[0].image)
            } else {
                let total = frames.reduce(0) { $0 + $1.delay }
                TimelineView(.animation(minimumInterval: 0.05)) { ctx in
                    pixel(frame(at: ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: total)))
                }
            }
        }
        .task(id: "\(speciesID)-\(shiny)") {
            guard let remote = SharedStore.remoteFrontURL(speciesID, shiny: shiny),
                  let file = await SharedStore.fetch(remote, to: SharedStore.frontFile(speciesID, shiny: shiny)) else { return }
            frames = await Task.detached { Self.decode(file) }.value
        }
    }

    private func pixel(_ ui: UIImage) -> some View {
        Image(uiImage: ui).resizable().interpolation(.none).scaledToFit()
    }

    private func frame(at t: Double) -> UIImage {
        var acc = 0.0
        for f in frames { acc += f.delay; if t < acc { return f.image } }
        return frames[frames.count - 1].image
    }

    nonisolated static func decode(_ url: URL) -> [(image: UIImage, delay: Double)] {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return [] }
        return (0..<CGImageSourceGetCount(src)).compactMap { i in
            guard let cg = CGImageSourceCreateImageAtIndex(src, i, nil) else { return nil }
            let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any]
            let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let d = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
            return (UIImage(cgImage: cg), d < 0.02 ? 0.1 : d)
        }
    }
}

/// Red "holding an item" dot.
struct HeldDot: View {
    var size: CGFloat = 11
    var body: some View {
        Circle().fill(Color.red).overlay(Circle().stroke(.black, lineWidth: 1.5)).frame(width: size, height: size)
    }
}

// MARK: - Background & Liquid Glass

/// A blurred map of where you are, behind every screen (from your iPhone's last location).
struct WatchBackdrop: View {
    @ObservedObject private var model = WatchModel.shared

    var body: some View {
        ZStack {
            if let lat = model.snapshot.latitude, let lon = model.snapshot.longitude {
                let c = CLLocationCoordinate2D(latitude: (lat * 2000).rounded() / 2000, longitude: (lon * 2000).rounded() / 2000)
                Map(initialPosition: .camera(MapCamera(centerCoordinate: c, distance: 700, heading: 0, pitch: 0)),
                    interactionModes: [])
                    .id("\(c.latitude),\(c.longitude)")
                    .blur(radius: 7)
                    .allowsHitTesting(false)
            } else {
                LinearGradient(colors: [Color(hex: 0x1F4E46), Color(hex: 0x0C1F1C)], startPoint: .top, endPoint: .bottom)
            }
            Color.black.opacity(0.35)
        }
        .ignoresSafeArea()
    }
}

extension View {
    func watchBackdrop() -> some View {
        containerBackground(for: .navigation) { WatchBackdrop() }
    }

    @ViewBuilder func glassCard(_ radius: CGFloat = 16, tint: Color? = nil) -> some View {
        if #available(watchOS 26.0, *) {
            self.glassEffect(tint.map { Glass.regular.tint($0.opacity(0.3)) } ?? .regular, in: .rect(cornerRadius: radius))
        } else {
            self.background(RoundedRectangle(cornerRadius: radius).fill(.ultraThinMaterial))
        }
    }

    @ViewBuilder func glassButton(tint: Color? = nil) -> some View {
        if #available(watchOS 26.0, *) {
            self.buttonStyle(.glass).tint(tint)
        } else {
            self.buttonStyle(.bordered).tint(tint)
        }
    }
}

// MARK: - Workouts

/// Pick a workout to start (same list as the phone).
struct WorkoutPickerPage: View {
    @ObservedObject private var workout = WatchWorkout.shared

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(WorkoutKind.all) { k in
                    Button {
                        Task { await workout.start(k) }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: k.symbol).font(.title3).foregroundStyle(Color(hex: 0x9BE15D))
                                .frame(width: 44, height: 44)
                                .glassCard(22, tint: Color(hex: 0x9BE15D))
                            Text(k.name).font(.system(size: 11, weight: .semibold)).multilineTextAlignment(.center)
                                .lineLimit(2).minimumScaleFactor(0.8)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Workouts")
    }
}

/// The live workout screen (like the Workout app): time, heart rate, calories, distance.
struct WorkoutLiveView: View {
    @ObservedObject private var workout = WatchWorkout.shared

    var body: some View {
        if let kind = workout.kind {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Label(kind.name, systemImage: kind.symbol).font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(hex: 0x9BE15D))
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Image(systemName: "stopwatch.fill").font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.yellow).frame(width: 22)
                            Text(Self.clock(workout.elapsed))
                                .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                                .foregroundStyle(workout.paused ? .yellow : .white)
                        }
                    }
                    metric("\(Int(workout.kcal))", "ACTIVE KCAL", .pink, icon: "flame.fill")
                    if let hr = workout.heartRate {
                        metric("\(Int(hr))", "BPM", .red, icon: "heart.fill", beat: true)
                    }
                    if kind.tracksDistance {
                        metric(Self.distance(workout.meters, swim: kind.isSwimming), kind.isSwimming ? "M" : "KM", .cyan,
                               icon: kind.isSwimming ? "figure.pool.swim" : "point.topleft.down.to.point.bottomright.curvepath.fill")
                    }
                    HStack(spacing: 8) {
                        Button { workout.togglePause() } label: {
                            Image(systemName: workout.paused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity)
                        }
                        .glassButton(tint: .yellow)
                        Button(role: .destructive) { workout.end() } label: {
                            Image(systemName: "xmark").frame(maxWidth: .infinity)
                        }
                        .glassButton(tint: .red)
                    }
                    .padding(.top, 6)
                }
            }
        }
    }

    /// A line like the Workout app's: coloured icon, big number, small unit.
    private func metric(_ value: String, _ unit: String, _ color: Color, icon: String, beat: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: icon).font(.system(size: 17, weight: .bold)).foregroundStyle(color)
                .symbolEffect(.pulse, options: .repeating, isActive: beat && !workout.paused)
                .frame(width: 22)
            Text(value).font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(unit).font(.system(size: 12, weight: .bold)).foregroundStyle(color)
        }
    }

    static func clock(_ t: TimeInterval) -> String {
        let s = Int(t)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
                         : String(format: "%02d:%02d", s / 60, s % 60)
    }

    static func distance(_ m: Double, swim: Bool) -> String {
        swim ? "\(Int(m))" : String(format: "%.2f", m / 1000)
    }
}


// MARK: - Activities

/// Garden, Ranch, Daycare, Battle Frontier and Contests at a glance.
struct ActivitiesPage: View {
    @ObservedObject private var model = WatchModel.shared
    @State private var message: String?
    @State private var busy = false

    static func badge(_ snap: WatchSnapshot) -> Int {
        let berries = snap.garden.filter { ($0.readyAt ?? .distantFuture) <= .now }.count
        guard let a = snap.activities else { return berries }
        let shift = (a.shiftEnd ?? .distantFuture) <= .now ? 1 : 0
        return berries + shift + (a.eggWaiting ? 1 : 0)
    }

    static func subtitle(_ snap: WatchSnapshot) -> String {
        let n = badge(snap)
        return n > 0 ? "\(n) thing\(n == 1 ? "" : "s") ready" : "Garden, Ranch, Daycare…"
    }

    var body: some View {
        let a = model.snapshot.activities ?? WatchSnapshot.Activities()
        ScrollView {
            VStack(spacing: 8) {
                if let message {
                    Text(message).font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
                        .transition(.opacity)
                }
                MenuTile(title: "Garden", subtitle: GardenPage.subtitle(model.snapshot.garden), system: "camera.macro",
                         tint: Color(hex: 0xE86FB0),
                         badge: model.snapshot.garden.filter { ($0.readyAt ?? .distantFuture) <= .now }.count, route: .garden)
                TimelineView(.periodic(from: .now, by: 30)) { tl in
                    VStack(spacing: 8) {
                        ranchCard(a, now: tl.date)
                        if a.daycareUnlocked || a.daycareOpen { daycareCard(a) }
                    }
                }
                frontierCard(a)
                gameCornerCard(a)
                if a.contestsUnlocked { contestCard(a) }
                if !a.season.isEmpty {
                    HStack(spacing: 6) {
                        BoxIcon(speciesID: a.swarm).frame(width: 26, height: 26)
                        Text("\(a.season) · swarm this week").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle("Activities")
        .animation(.easeInOut, value: message)
    }

    private func card<C: View>(_ title: String, _ system: String, _ tint: Color, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: system).font(.headline).foregroundStyle(tint)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private func send(_ request: String) {
        guard !busy else { return }
        busy = true
        Task { message = await model.activity(request); busy = false }
    }

    private func ranchCard(_ a: WatchSnapshot.Activities, now: Date) -> some View {
        let done = (a.shiftEnd ?? .distantFuture) <= now
        let running = a.shiftEnd != nil
        return card("Ranch", "house.lodge.fill", Color(hex: 0xC98A4B)) {
            if a.ranchers.isEmpty {
                Text("Add ranchers on your iPhone.").font(.caption2).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 2) {
                    ForEach(Array(a.ranchers.enumerated()), id: \.offset) { _, id in
                        BoxIcon(speciesID: id).frame(width: 24, height: 24)
                    }
                }
                Text("\(a.ranchers.count)/\(a.slots) ranchers").font(.caption2).foregroundStyle(.secondary)
            }
            if running, !done, let end = a.shiftEnd {
                let total = max(1, end.timeIntervalSince(a.shiftStart ?? now))
                ProgressView(value: min(1, max(0, 1 - end.timeIntervalSince(now) / total)))
                    .tint(Color(hex: 0xC98A4B))
                Text("On shift · \(GardenPage.short(end.timeIntervalSince(now))) left").font(.caption2)
            }
            if done || (!running && !a.ranchers.isEmpty) {
                Button(done ? "Collect haul" : "Start shift") { send("ranchShift") }
                    .font(.footnote.weight(.semibold)).tint(done ? .yellow : Color(hex: 0xC98A4B))
            }
            HStack(spacing: 6) {
                ForEach(["wood", "stone", "clay", "fibre"], id: \.self) { m in
                    Text("\(m.prefix(1).uppercased())\(a.materials[m] ?? 0)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                }
            }
            .foregroundStyle(.secondary)
            if let b = a.buildName, let end = a.buildEnds {
                Text(end <= now ? "\(b) ready — finish on iPhone" : "Building \(b) · \(GardenPage.short(end.timeIntervalSince(now)))")
                    .font(.caption2)
            } else {
                Text("\(a.ranchBuilt)/\(a.ranchTotal) built" + (a.nextProject.map { " · next: \($0)" } ?? ""))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func daycareCard(_ a: WatchSnapshot.Activities) -> some View {
        card("Daycare", "heart.circle.fill", Color(hex: 0xF29BB2)) {
            if !a.daycareOpen {
                Text("Build the Daycare at the Ranch on your iPhone.").font(.caption2).foregroundStyle(.secondary)
            } else {
                if a.parents.isEmpty {
                    Text("No Pokémon left here.").font(.caption2).foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 4) {
                        ForEach(Array(a.parents.enumerated()), id: \.offset) { _, id in
                            BoxIcon(speciesID: id).frame(width: 26, height: 26)
                        }
                    }
                    if let c = a.compatibility { Text(c).font(.caption2).foregroundStyle(.secondary) }
                }
                if a.eggWaiting {
                    Button("Pick up Egg") { send("collectEgg") }.font(.footnote.weight(.semibold)).tint(.yellow)
                }
                ForEach(Array(a.eggs.enumerated()), id: \.offset) { _, e in
                    let left = e.first ?? 0, total = max(1, e.count > 1 ? e[1] : 1)
                    HStack(spacing: 6) {
                        Image(systemName: "oval.portrait.fill").foregroundStyle(.white.opacity(0.8))
                        ProgressView(value: Double(total - left) / Double(total)).tint(Color(hex: 0xF29BB2))
                        Text("\(left)").font(.system(size: 10, design: .rounded)).monospacedDigit()
                    }
                }
                if a.hatched > 0 { Text("\(a.hatched) hatched").font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }

    private func frontierCard(_ a: WatchSnapshot.Activities) -> some View {
        card("Gym Challenge", "trophy.fill", Color(hex: 0xF2C94C)) {
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { i in
                    Circle().fill(i < a.frontierWon ? Color(hex: 0xF2C94C) : .white.opacity(0.15))
                        .frame(width: 10, height: 10)
                }
            }
            Text(a.frontierLost ? "Lost today — back tomorrow" : a.frontierWon >= 5 ? "Cleared today!" : "\(a.frontierWon)/5 won · \(a.leaderToday)")
                .font(.caption2)
            Text("\(a.badges) badge\(a.badges == 1 ? "" : "s") · battle on iPhone").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func gameCornerCard(_ a: WatchSnapshot.Activities) -> some View {
        NavigationLink(value: WatchRoute.pokeJump) {
            card("Game Corner", "suit.club.fill", Color(hex: 0x7BC67E)) {
                Text("Pokémon Jump · tap to play").font(.caption2)
                Text("\(a.coins) coins · best \(a.jumpHighScore)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func contestCard(_ a: WatchSnapshot.Activities) -> some View {
        card("Contests", "rosette", Color(hex: 0x9B8CF2)) {
            Text("\(a.contestWins) win\(a.contestWins == 1 ? "" : "s") · \(a.ribbons) ribbon\(a.ribbons == 1 ? "" : "s")").font(.caption2)
        }
    }
}

// MARK: - Garden

/// The berry garden at a glance: a timer on each growing berry, tap to pick ready ones or plant in empty soil.
struct GardenPage: View {
    @ObservedObject private var model = WatchModel.shared
    @State private var message: String?
    @State private var planting: Int?
    @State private var busy = false

    static func subtitle(_ spots: [WatchSnapshot.GardenSpot]) -> String {
        let ready = spots.filter { ($0.readyAt ?? .distantFuture) <= .now }.count
        if ready > 0 { return "\(ready) ready to pick" }
        if let next = spots.compactMap(\.readyAt).min() { return "Next in \(short(next.timeIntervalSinceNow))" }
        return spots.isEmpty ? "Open it on your iPhone" : "Plant some berries"
    }

    static func short(_ s: TimeInterval) -> String {
        let t = max(0, Int(s))
        return t >= 3600 ? "\(t / 3600)h \((t % 3600) / 60)m" : "\(max(1, t / 60))m"
    }

    private var berries: [WatchSnapshot.BagLine] {
        model.snapshot.bag.filter { ItemCatalog.isBerry($0.key) && $0.count > 0 }
    }

    var body: some View {
        let spots = model.snapshot.garden
        ScrollView {
            VStack(spacing: 8) {
                if let message {
                    Text(message).font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
                        .transition(.opacity)
                }
                if spots.isEmpty {
                    Text("Open the Garden on your iPhone (Menu › Garden) to get started.")
                        .font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary)
                }
                TimelineView(.periodic(from: .now, by: 30)) { tl in
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                        ForEach(spots) { spot in spotCell(spot, now: tl.date) }
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle("Garden")
        .sheet(item: Binding(get: { planting.map { Plot(id: $0) } }, set: { planting = $0?.id })) { p in
            plantList(p.id)
        }
        .animation(.easeInOut, value: message)
    }

    private struct Plot: Identifiable { let id: Int }

    private func spotCell(_ spot: WatchSnapshot.GardenSpot, now: Date) -> some View {
        let ready = (spot.readyAt ?? .distantFuture) <= now
        let total = max(1, (spot.readyAt ?? now).timeIntervalSince(spot.plantedAt ?? now))
        let done = spot.berry == nil ? 0 : min(1, now.timeIntervalSince(spot.plantedAt ?? now) / total)
        return Button {
            guard !busy else { return }
            if spot.berry == nil {
                if berries.isEmpty { message = "No berries to plant." } else { planting = spot.id }
            } else if ready {
                busy = true
                Task { message = await model.garden("gardenPick", plot: spot.id); busy = false }
            } else {
                message = "\(Dex.itemName(spot.berry!)) · ready in \(Self.short((spot.readyAt ?? now).timeIntervalSince(now)))"
            }
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 3)
                    Circle().trim(from: 0, to: done)
                        .stroke(ready ? Color.yellow : Color(hex: 0x9BE15D), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if let b = spot.berry {
                        ItemIcon(key: b).frame(width: 22, height: 22)
                    } else {
                        Image(systemName: "plus").font(.system(size: 14, weight: .bold)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 42, height: 42)
                Text(spot.berry == nil ? "Plant" : ready ? "Pick!" : Self.short((spot.readyAt ?? now).timeIntervalSince(now)))
                    .font(.system(size: 11, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(ready ? .yellow : .primary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func plantList(_ plot: Int) -> some View {
        List(berries) { line in
            Button {
                planting = nil
                busy = true
                Task { message = await model.garden("gardenPlant", plot: plot, berry: line.key); busy = false }
            } label: {
                HStack {
                    ItemIcon(key: line.key).frame(width: 22, height: 22)
                    Text(line.name).font(.footnote)
                    Spacer()
                    Text("×\(line.count)").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Plant")
    }
}
