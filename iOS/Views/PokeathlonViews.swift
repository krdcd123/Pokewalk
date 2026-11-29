import SwiftUI
import MapKit
import QuartzCore

// MARK: - Shared bits for the Game Corner's games

/// 60 Hz frame callback (CADisplayLink), reporting elapsed seconds.
@MainActor
final class FrameTicker: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    var onFrame: ((Double) -> Void)?

    func start() {
        stop()
        let l = CADisplayLink(target: self, selector: #selector(step))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        l.add(to: .main, forMode: .common)
        link = l
        last = CACurrentMediaTime()
    }

    func stop() { link?.invalidate(); link = nil }

    @objc private func step(_ l: CADisplayLink) {
        let dt = min(0.05, l.timestamp - last)
        last = l.timestamp
        onFrame?(dt)
    }
}

/// Full-screen background: your surroundings, blurred and darkened (the app gradient until it's ready).
struct BlurredLocationBackground: View {
    var body: some View {
        SnapshotBackdrop(distance: 350, pitch: 50, blur: 14, dark: [0.45, 0.2, 0.55])
            .ignoresSafeArea()
    }
}

/// Box icons for the runners (downloaded once, shared with the watch's).
@MainActor
enum RunnerSprites {
    private static var cache: [String: CGImage] = [:]
    static func icon(_ id: Int, shiny: Bool = false) async -> CGImage? {
        let k = "\(id)\(shiny ? "s" : "")"
        if let c = cache[k] { return c }
        guard let url = await SharedStore.fetchIcon(id, shiny: shiny),
              let img = UIImage(contentsOfFile: url.path)?.cgImage else { return nil }
        cache[k] = img
        return img
    }
}

/// Where to draw a sprite so it keeps its own proportions: `height` tall, centred on `midX`, standing on `bottom`.
func spriteRect(_ img: CGImage, height: CGFloat, midX: CGFloat, bottom: CGFloat) -> CGRect {
    let w = height * CGFloat(img.width) / CGFloat(max(1, img.height))
    return CGRect(x: midX - w / 2, y: bottom - height, width: w, height: height)
}

/// The "3, 2, 1, GO!" before a race.
struct RaceCountdown: View {
    let value: Int
    var body: some View {
        Text(value > 0 ? "\(value)" : "GO!")
            .font(.rounded(value > 0 ? 80 : 64, .black)).foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 8)
            .id(value)
            .transition(.scale.combined(with: .opacity))
    }
}

/// Results card shared by the races.
struct RaceResults: View {
    let title: String
    let lines: [String]
    let coins: Int
    let record: Bool
    var again: (() -> Void)? = nil
    let done: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.rounded(26, .black)).foregroundStyle(.white)
            ForEach(lines, id: \.self) { Text($0).font(.rounded(15, .heavy)).foregroundStyle(.white.opacity(0.85)) }
            if record { Text("New record!").font(.rounded(16, .black)).foregroundStyle(.yellow) }
            Label("+\(coins) coins", systemImage: "circle.circle.fill")
                .font(.rounded(17, .heavy)).foregroundStyle(Color(hex: 0xF5C542))
            HStack(spacing: 10) {
                if let again {
                    Button(action: again) {
                        Text("Play again").font(.rounded(16, .heavy)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .glassCapsule(tint: Theme.teal, interactive: true)
                    }
                    .buttonStyle(.plain)
                }
                Button(action: done) {
                    Text("Done").font(.rounded(16, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12).glassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 6)
        }
        .padding(22)
        .glassCard(26)
        .padding(30)
    }
}

/// The team taking part: buddy first, then the rest of the party (up to three).
@MainActor
func athleteTeam(_ s: GameState) -> [OwnedPokemon] {
    guard let buddy = s.buddy ?? s.party.first else { return [] }
    return [buddy] + s.party.filter { $0.id != buddy.id }.prefix(2)
}
