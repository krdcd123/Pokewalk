import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        CrashReporter.install()
        UNUserNotificationCenter.current().delegate = self
        PhoneConnectivity.shared.activate()
        Task { @MainActor in PhoneWorkout.shared.setUp() }     // workouts mirrored from the watch
        // Also runs when iOS relaunches us in the background for location or HealthKit updates.
        Task { @MainActor in GameStore.shared.start() }
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let open = response.notification.request.content.userInfo["open"] as? String
        if open == "pickup" {
            Task { @MainActor in GameStore.shared.openPartyAt = .now }
        } else if open == "garden" || open == "ranch" {
            Task { @MainActor in GameStore.shared.openActivity = open }
        } else if let id = response.notification.request.content.userInfo["encounterID"] as? String {
            Task { @MainActor in GameStore.shared.openEncounter(id: id) }
        }
        completionHandler()
    }
}

@main
struct PokeWalkApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = GameStore.shared
    @StateObject private var tracker = LocationTracker.shared
    @StateObject private var tracks = TrackStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(tracker)
                .environmentObject(tracks)
                .tint(Theme.tealDark)
                .preferredColorScheme(.dark)   // one consistent Liquid Glass look (dark map, white text)
                .task { await store.requestPermissions() }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        PowerMode.set(background: false)
                        SoundKit.shared.installTapSound()
                        SoundKit.shared.appBecameActive()
                        store.pruneExpiredEncounters()
                        TrackStore.shared.refreshDay()
                        store.startPopupChecks()
                        store.rescheduleTimerNotifications()
                        Task {
                            await store.checkPopups(forceSleep: true)          // straight away, before the slower step sync
                            await store.tick()
                            await store.checkPopups()
                            LiveActivityManager.shared.startIfNeeded(with: store)
                        }
                    case .background:
                        PowerMode.set(background: true)
                        store.stopPopupChecks()
                        SoundKit.shared.appWentToBackground()
                        TrackStore.shared.flush()
                        store.saveNow()
                        // Stay small in the background so iOS keeps PokéWalk running
                        GIFCache.shared.removeAll()
                        URLCache.shared.removeAllCachedResponses()
                    default: break
                    }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: GameStore
    @State private var crashReport: String? = CrashReporter.takeLastReport()
    @State private var whatsNew: [WhatsNew.Note]?

    var body: some View {
        Group {
            if store.hasGame {
                MapHomeView()
            } else {
                OnboardingView()
            }
        }
        .fullScreenCover(item: $store.evolutionCandidate) { EvolutionView(candidate: $0) }
        .sheet(isPresented: Binding(get: { crashReport != nil }, set: { if !$0 { crashReport = nil } })) {
            CrashReportView(report: crashReport ?? "") { crashReport = nil }
        }
        // First launch after an update: a short summary of what changed (once per build)
        .sheet(isPresented: Binding(get: { whatsNew != nil && crashReport == nil },
                                    set: { if !$0 { whatsNew = nil; WhatsNew.markSeen() } })) {
            WhatsNewView(notes: whatsNew ?? []) { whatsNew = nil; WhatsNew.markSeen() }
        }
        .task {
            try? await Task.sleep(for: .seconds(1.2))        // let the map appear first
            whatsNew = WhatsNew.pending(hasGame: store.hasGame)
        }
    }
}

/// Shown on the launch after a crash so the report can be copied and sent.
struct CrashReportView: View {
    let report: String
    let done: () -> Void
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("PokéWalk crashed last time. Tap Copy and send this report so it can be fixed.")
                        .font(.rounded(15, .heavy))
                    Text(report).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                }
                .padding()
            }
            .navigationTitle("Crash report")
            .navigationBarTitleDisplayMode(.inline)
            .glassScreen()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(copied ? "Copied" : "Copy") { UIPasteboard.general.string = report; copied = true }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Done", action: done) }
            }
        }
    }
}

/// On screen or in the background. In the background PokéWalk keeps everything working (steps, encounters,
/// notifications, the watch) but stops the things only there for the screen and slows its timers down, so it
/// uses far less battery while it stays awake.
@MainActor
enum PowerMode {
    private(set) static var background = false
    private static var musicWasOn = false

    static func set(background bg: Bool) {
        guard bg != background else { return }
        background = bg
        if bg {
            WalkingDetector.shared.pauseTimer()
            // the map's "now playing" card checks Spotify every 10 s: no one's looking, so stop
            musicWasOn = ExternalMusic.shared.isRunning
            ExternalMusic.shared.stop()
        } else {
            WalkingDetector.shared.resumeTimer()
            if musicWasOn { ExternalMusic.shared.start() }
        }
        LocationTracker.shared.powerModeChanged()
        GameStore.shared.startHeartbeat()
    }
}
