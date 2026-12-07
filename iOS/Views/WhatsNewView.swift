import SwiftUI

/// "What's new" — shown once, the first time you open PokéWalk after an update.
/// Add an entry at the top of `notes` with every update (keyed by the TestFlight build number).
enum WhatsNew {
    struct Note { let build: Int; let items: [String] }

    static let notes: [Note] = [
        Note(build: 244, items: [
            "Better battery life in the background, with nothing removed: fewer step checks while the app isn't open, slower timers, no Spotify checks and no Dynamic Island hops while your phone's locked, and watch complications refresh less often in the background.",
            "Evolution alerts come once (on your watch too). If you dismiss one, you won't get it again for that evolution.",
        ]),
        Note(build: 243, items: [
            "Honey trees: only Bug-type Pokémon can keep bees now, up to 3 on each tree. Each tree has its own workers. Their nature gives them an attribute, as at the Ranch, and they bounce on the tree they work on.",
            "Any non-Bug beekeepers went back to your PC, and your Bug types were moved onto Tree 1.",
        ]),
        Note(build: 242, items: [
            "The honey trees now look like Sinnoh's golden honey trees, built from the Diamond/Pearl/Platinum model's own pieces and seen from the game's overhead angle.",
        ]),
        Note(build: 241, items: [
            "The honey trees are now Gen 4's own honey tree (Diamond, Pearl and Platinum). Its golden top glows bright when there's Honey to collect.",
            "Your beekeepers now hop around the trees like the Garden workers, instead of bees.",
        ]),
        Note(build: 240, items: [
            "New honey tree art: big round trees with golden Honey on the trunk when there's some to collect.",
            "The honey grove now has 3 trees. You start with 1. Trees 2 (₽6,000) and 3 (₽15,000) show their price right in the grove, and the Hive panel has a button to buy the next one. Honey waiting in removed trees went to your Bag, and any extra trees you'd bought were refunded.",
            "The Aroma Lady's and Beekeeper's cards are the same size, so nothing jumps when you swipe between the garden and the honey trees.",
            "Battles: hold a move to see what it does (power, accuracy, effects and its Emerald description). In the switch list, hold a Pokémon to see its moves.",
        ]),
        Note(build: 239, items: [
            "Fixed \"Berries ready!\" showing when nothing was ready. It came from plants left in patches you can't see; their berries have been returned to your Bag.",
            "Honey is no longer sold in the Poké Mart. Collect it from the Beekeeper's trees, or sometimes find it on walks.",
        ]),
        Note(build: 238, items: [
            "New: the Beekeeper. In the Garden, swipe past your gardens to the honey trees. They fill with Honey over time, faster with Pokémon working there. Workers use the Ranch's attributes (Strong, Swift, Clever, Lucky…), and Bug, Grass and Flying types make the most Honey. Tap a tree to collect, and buy up to 6 trees.",
            "New Crafting tab in Activities: craft bait and lures from berries plus Honey.",
            "Bait and lures are no longer sold in the Poké Mart, and crafting has moved out of the Bag. You keep any you already have.",
        ]),
        Note(build: 237, items: [
            "Steps and distance walked together now count for your whole party, not just your buddy, and stay with each Pokémon when it goes into a box.",
        ]),
        Note(build: 236, items: [
            "Choosing a worker for the Garden, Ranch or Daycare is easier with lots of Pokémon: search, chips to show one job or trait at a time (with counts), sections, and sorting by level, Dex No. or name.",
            "The screen behind the worker list is now blurred at any height.",
            "Pokémon icons that hadn't been downloaded yet now load instead of showing an empty circle.",
        ]),
        Note(build: 235, items: [
            "Stronger blur behind menus, popups and game backgrounds.",
            "The eye button on the map now shows only the Pokémon you caught today.",
            "Game Corner buttons give a little haptic tap: A and B in Pokémon Jump, and the lanes in Hurdle Dash.",
        ]),
        Note(build: 234, items: [
            "Fixed button and menu sounds going silent after something else uses the speaker, like a call, Siri or another app.",
        ]),
        Note(build: 233, items: [
            "Menus open and scroll much more smoothly: the blurred map behind them is now a still picture instead of the live map being blurred every frame. The same applies to battles, catches, evolutions and the workout picker.",
            "Buying at the Game Corner plays the use-item sound.",
        ]),
        Note(build: 232, items: [
            "Game Corner Pokémon can be shiny. Each one costs full price and goes straight to your PC, so check your boxes to see if you got one. Each prize shows how many times you've bought it.",
        ]),
        Note(build: 231, items: [
            "Smoother all round: screens only redraw when something they show actually changes. Turning the map no longer redraws the whole home screen, and sprites you've already seen appear instantly.",
            "Pokémon Jump keeps your most jumps in one game alongside your high score, and tells you when you beat it (on the watch too).",

        ]),
        Note(build: 230, items: [
            "Hurdle Dash now looks like a Gen 3 game: Emerald's font and text boxes, party icons that run, trees, a picket fence and a dirt track.",
            "Hurdle Dash runs more smoothly. Tap a lane on the screen, or use the three buttons with your Pokémon's icons underneath.",
            "The Hurdle Dash card shows a running Ponyta.",
            "PC: you can now sort by Dex number from the box menu. Sort just this box, or sort all of your boxes into Dex order from Box 1 onward.",
            "Sky Hop and Relay Run have been removed.",
        ]),
        Note(build: 226, items: [
            "New in the Game Corner: Hurdle Dash. Tap each of your three Pokémon to clear the hurdles and race three rival teams.",
            "Pokémon Jump: each Pokémon's jump now depends on its weight. Light ones spring up and float down, heavy ones heave up and drop fast.",
            "Pokémon Jump is played over a blurred view of where you are.",
            "Smoother scrolling and animations.",
            "Game Corner prizes are sorted cheapest first, and the Ultra Ball prize is now one ball.",
        ]),
        Note(build: 224, items: [
            "Buttons keep their Liquid Glass effect and should now work on the first tap, including buttons inside cards.",
        ]),
        Note(build: 223, items: [
            "Pokémon Jump: the A and B buttons now sit side by side across the bottom of the screen, with a red A and a blue B.",
        ]),
        Note(build: 222, items: [
            "Pokémon Jump on Apple Watch: open Activities › Game Corner and tap anywhere on the screen to jump. Coins and high scores go to your iPhone.",
        ]),
        Note(build: 221, items: [
            "Pokémon Jump has Game Boy-style A and B buttons: A jumps, B pauses and asks if you want to leave. The game screen sits a little lower.",
        ]),
        Note(build: 220, items: [
            "The Liquid Glass press effect is back on the buttons.",
        ]),
        Note(build: 219, items: [
            "Game Corner: the prize counter has Pokémon and Items tabs, and Pokémon Jump uses the app's background.",
        ]),
        Note(build: 217, items: [
            "New: the Game Corner (Activities) with Pokémon Jump from the Gen 3 games — your buddy jumps the Venusaur's vine with your party. Jump together for NICE, GOOD, GREAT and EXCELLENT bonuses.",
            "Scores earn Game Corner coins (1 per 50 points, plus big one-off bonuses for new high scores). Spend them at the prize counter on Abra, Clefairy, Pinsir, Dratini, Scyther, Porygon and rare items.",
        ]),
        Note(build: 216, items: [
            "Places read the signs in your photos — a photo of the \"Hyde Park Winter Wonderland\" arch now names the place Winter Wonderland, even for events that aren't a normal map pin.",
            "Big places you're inside (parks, events, stadiums) count even when their map pin is far from where you stood.",
            "Overnight stays pick the hotel, not the restaurant next door — and a long stay is re-checked after 2 and 6 hours.",
        ]),
        Note(build: 215, items: [
            "Journal places now say what you were doing (Eating, Coffee break, Shopping…) and what the guess used — your photos (and what's in them) and Apple Intelligence.",
            "Photos are matched more generously (just before and after a stay too), and older days are re-checked one by one so none get skipped.",
            "Combine balls in the Poké Mart: 5 Poké Balls → 1 Great Ball, 5 Great Balls → 1 Ultra Ball.",
        ]),
        Note(build: 214, items: [
            "Wild Pokémon lean a little towards where you are: parks bring more Grass and Bug types, stations Electric and Steel, the seaside Water, museums Rock and Ghost, gyms Fighting… it's still mostly random.",
            "Places use your photos: where a photo was taken pins down where you were, and Apple's on-device image recognition reads what's in it (a photo of food points to the restaurant, coffee to the café). Nothing leaves your phone.",
            "A fleeing Pokémon no longer says it fled twice.",
        ]),
        Note(build: 212, items: [
            "Tube and underground journeys now show on the map: when you go underground and come up somewhere else, the trip is drawn as a red line between the two stations (it never counts as walking) — including journeys you've already made.",
        ]),
        Note(build: 210, items: [
            "Smarter places: PokéWalk uses where you were for most of the stay (not the doorway), how long you stayed and the time of day — a long evening stop picks the restaurant, not the shop next door. On iPhones with Apple Intelligence, Apple's on-device AI makes the final call.",
            "Wrong place? Press and hold it in the Journal › \"Where was this?\" to pick the right one — it remembers for next time.",
            "Places now end properly when you leave on a train, and rough overlapping visits are ignored.",
        ]),
        Note(build: 206, items: [
            "Train journeys keep their red line all the way: smooth trains that look \"still\" to the iPhone no longer cut it off, and a gap with no signal is joined up.",
            "Places are tidier: only real stops (15+ minutes, not walking about, never on a train) and named after notable spots like cafés, parks, shops and stations — or the street — instead of random offices.",
        ]),
        Note(build: 205, items: [
            "While something's being built on the Ranch, the ranch blurs and Machokes carry boxes across it.",
            "Your ranchers are busy helping build, so shifts can't start until the work is finished.",
        ]),
        Note(build: 204, items: [
            "Fixed red \"drive\" lines appearing while you're sat at home — GPS wandering indoors no longer counts as a journey, and the stray lines are cleaned up.",
        ]),
        Note(build: 203, items: [
            "The Daycare and Contest Hall stay hidden until your Ranch is ready for them, then pop up with a message (on the watch too).",
        ]),
        Note(build: 202, items: [
            "Catching is harder: no more free catch bonus, and higher-level Pokémon are tougher to catch. Great and Ultra Balls really matter now.",
            "Wild Pokémon flee more often, especially rare ones — berries still calm them down.",
            "Fewer free balls: a Poké Ball every 2,500 steps (was 1,000), and smaller ball rewards from stamps, achievements and item finds.",
        ]),
        Note(build: 201, items: [
            "The music card on the map now shows where you are (street and area) in big text, with the song playing underneath. Tap it to play or mute music as before.",
        ]),
        Note(build: 200, items: [
            "The map turns as you walk: in a straight line, the way you're heading is always up the screen.",
            "Tap the compass to put north back at the top (it stays that way until you tap the location button). Switch the turning off in Settings › Walking.",
        ]),
        Note(build: 198, items: [
            "A \"What's new\" popup like this one after every update.",
        ]),
        Note(build: 197, items: [
            "Trains, buses and cars: GPS stays on in a vehicle, so the red line keeps going — even with no signal or through tunnels.",
            "Better battery life and less heat: saving, backups, the map line and the hop animations do far less work. Nothing removed.",
        ]),
        Note(build: 196, items: [
            "Battle Frontier moved to the Menu once you're Champion, with a popup when it unlocks.",
            "The Contest Hall now has to be built on the Ranch (plus Deluxe Blender and Grand Stage upgrades).",
        ]),
    ]

    static var currentBuild: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0 }
    private static let seenKey = "whatsNewSeenBuild"

    /// Notes you haven't seen yet (nil on a brand-new install, or when there's nothing new).
    static func pending(hasGame: Bool) -> [Note]? {
        let current = currentBuild
        guard current > 0 else { return nil }
        let seen = UserDefaults.standard.integer(forKey: seenKey)
        if !hasGame && seen == 0 { markSeen(); return nil }          // first install: nothing to announce
        guard seen < current else { return nil }
        // Before this popup existed nothing was recorded: show just the latest few updates
        let from = seen == 0 ? current - 2 : seen
        let new = notes.filter { $0.build > from && $0.build <= current }
        if new.isEmpty { markSeen(); return nil }
        return new
    }

    static func markSeen() { UserDefaults.standard.set(currentBuild, forKey: seenKey) }
}

struct WhatsNewView: View {
    let notes: [WhatsNew.Note]
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").font(.system(size: 24, weight: .bold)).foregroundStyle(.yellow)
                VStack(alignment: .leading, spacing: 2) {
                    Text("What's new").font(.rounded(24, .black)).foregroundStyle(.white)
                    Text("Build \(WhatsNew.currentBuild)").font(.rounded(12, .heavy)).foregroundStyle(Theme.inkSoft)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(notes, id: \.build) { note in
                        if notes.count > 1 {
                            Text("Build \(note.build)").font(.rounded(12, .heavy)).foregroundStyle(Theme.tealDark)
                        }
                        ForEach(note.items, id: \.self) { item in
                            HStack(alignment: .top, spacing: 8) {
                                Circle().fill(Theme.teal).frame(width: 7, height: 7).padding(.top, 6)
                                Text(item).font(.rounded(15, .bold)).foregroundStyle(.white)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            Button {
                SoundKit.shared.play(.select)
                done()
            } label: {
                Text("Got it").font(.rounded(17, .heavy)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .glassCapsule(tint: Theme.teal, interactive: true)
            }
            .buttonStyle(.plain)
        }
        .padding(22)
        .presentationDetents([.medium, .large])
        .presentationBackground(.ultraThinMaterial)
        .preferredColorScheme(.dark)
    }
}
