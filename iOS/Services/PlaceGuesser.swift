import Foundation
import CoreLocation
import MapKit
import Photos
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Places you've named yourself: the next stay there gets that name straight away.
enum PlaceMemory {
    private struct Spot: Codable { let lat: Double; let lon: Double; let name: String }
    private static let key = "placeMemory"

    private static var spots: [Spot] {
        get { (UserDefaults.standard.data(forKey: key)).flatMap { try? JSONDecoder().decode([Spot].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(Array(newValue.suffix(300))), forKey: key) }
    }

    static func learn(_ name: String, at loc: CLLocation) {
        var all = spots.filter { CLLocation(latitude: $0.lat, longitude: $0.lon).distance(from: loc) > 40 }
        all.append(Spot(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude, name: name))
        spots = all
    }

    static func name(near loc: CLLocation) -> String? {
        spots.map { ($0, CLLocation(latitude: $0.lat, longitude: $0.lon).distance(from: loc)) }
            .filter { $0.1 <= 60 }.min { $0.1 < $1.1 }?.0.name
    }
}

/// Works out which place you were actually at, rather than just the nearest pin on the map.
/// Clues: where you were for most of the stay (not the doorway), how long you stayed, the time of day,
/// places you've named before — and, on iPhones with Apple Intelligence, Apple's on-device model weighs
/// them up (nothing leaves your phone).
enum PlaceGuesser {
    struct Guess { let name: String; let options: [String] }
    static let notable: [MKPointOfInterestCategory] = [
        .airport, .amusementPark, .aquarium, .bakery, .beach, .brewery, .cafe, .campground, .fitnessCenter,
        .foodMarket, .hospital, .hotel, .library, .marina, .movieTheater, .museum, .nationalPark, .nightlife,
        .park, .publicTransport, .restaurant, .school, .stadium, .store, .theater, .university, .winery, .zoo,
    ]

    struct Candidate { let name: String; let category: MKPointOfInterestCategory?; let distance: Double; var score: Double }

    static func guess(_ stay: Stay) async -> Guess? {
        // 1. You named it before
        if let known = PlaceMemory.name(near: stay.location) { return Guess(name: known, options: []) }

        // 2. Photos you took while there: where they were taken (GPS at the moment of the shot is usually the
        //    best position there is) and what's in them (Apple's on-device image recognition: food, coffee, clothes…)
        let clues = await PhotoClues.read(stay)
        let centre = clues.centre ?? stay.location

        // 3. Notable places around where you were
        let req = MKLocalPointsOfInterestRequest(center: centre.coordinate, radius: 90)
        req.pointOfInterestFilter = MKPointOfInterestFilter(including: notable)
        guard let resp = try? await MKLocalSearch(request: req).start() else { return nil }
        var cands: [Candidate] = resp.mapItems.compactMap { item in
            guard let name = item.name, let l = item.placemark.location else { return nil }
            let d = l.distance(from: centre)
            guard d <= 90 else { return nil }
            return Candidate(name: name, category: item.pointOfInterestCategory, distance: d, score: 0)
        }
        guard !cands.isEmpty else { return nil }

        // 3. Score: closeness × how well the kind of place fits the time and how long you stayed
        let minutes = stay.duration() / 60
        let hour = Calendar.current.component(.hour, from: stay.arrived)
        for i in cands.indices {
            cands[i].score = exp(-cands[i].distance / (clues.centre != nil ? 20 : 30))
                * fit(cands[i].category, minutes: minutes, hour: hour) * clues.boost(cands[i].category)
        }
        cands.sort { $0.score > $1.score }
        let top = Array(cands.prefix(6))
        var best = top[0].name

        // 4. Apple's on-device model, when this iPhone has it, makes the final call between the front-runners
        if top.count > 1, let ai = await askModel(top, minutes: minutes, arrived: stay.arrived, photos: clues) { best = ai }

        var seen = Set([best])
        let options = [best] + top.map(\.name).filter { seen.insert($0).inserted }
        return Guess(name: best, options: options)
    }

    /// How well a kind of place fits the visit.
    static func fit(_ c: MKPointOfInterestCategory?, minutes: Double, hour: Int) -> Double {
        let meal = (11...14).contains(hour) || (17...22).contains(hour)
        let long = minutes >= 25
        switch c {
        case .restaurant?: return meal && long ? 3.0 : long ? 1.6 : 0.8
        case .cafe?, .bakery?: return minutes < 60 ? 1.6 : 1.0
        case .nightlife?, .brewery?, .winery?: return hour >= 18 || hour < 3 ? 1.8 : 0.5
        case .store?, .foodMarket?: return minutes < 45 ? 1.4 : 0.7
        case .publicTransport?: return minutes < 30 ? 1.5 : 0.6
        case .hotel?: return hour >= 21 || hour < 6 || minutes > 300 ? 2.5 : 0.6
        case .university?, .school?, .hospital?: return minutes > 120 ? 2.0 : 0.7
        case .movieTheater?, .theater?, .stadium?: return minutes > 90 ? 2.2 : 0.6
        case .museum?, .aquarium?, .zoo?, .amusementPark?: return minutes > 45 ? 1.8 : 0.8
        case .park?, .nationalPark?, .beach?: return 1.2
        case .fitnessCenter?: return minutes > 30 ? 1.6 : 0.8
        default: return 1.0
        }
    }

    private static func askModel(_ top: [Candidate], minutes: Double, arrived: Date, photos: PhotoClues) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { return nil }
            let f = DateFormatter(); f.dateFormat = "EEEE HH:mm"
            let list = top.map { c in
                "- \(c.name) (\(c.category.map { String(describing: $0.rawValue).replacingOccurrences(of: "MKPOICategory", with: "") } ?? "place"), \(Int(c.distance)) m away)"
            }.joined(separator: "\n")
            let prompt = """
            Someone's phone stayed in one spot from \(f.string(from: arrived)) for \(Int(minutes)) minutes.
            Places within GPS range (distances are from the middle of where the phone was; GPS indoors can be 20–50 m out):
            \(list)
            \(photos.labels.isEmpty ? "" : "Photos they took there show: \(photos.labels.prefix(8).joined(separator: ", ")).\n")\
            \(photos.centre != nil ? "Distances are measured from where those photos were taken.\n" : "")\
            Which one were they most likely in? Think about the kind of place, the time of day and how long they stayed \
            (e.g. a long evening stay is likely a meal at a restaurant, not a shop). Reply with only the exact name from the list.
            """
            do {
                let session = LanguageModelSession(instructions: "You pick the most likely place from a list. Answer with one exact name from the list, nothing else.")
                let answer = try await session.respond(to: prompt).content.trimmingCharacters(in: .whitespacesAndNewlines)
                return top.first { answer.localizedCaseInsensitiveContains($0.name) }?.name
            } catch { return nil }
        }
        #endif
        return nil
    }
}

/// What the photos taken during a stay say about it. Read on the phone; nothing is uploaded.
struct PhotoClues {
    var centre: CLLocation?
    var labels: [String] = []

    /// How much the photos make a kind of place more likely.
    func boost(_ c: MKPointOfInterestCategory?) -> Double {
        guard !labels.isEmpty, let c else { return 1 }
        func has(_ words: [String]) -> Bool { labels.contains { l in words.contains { l.contains($0) } } }
        let food = has(["food", "dish", "meal", "noodle", "soup", "pasta", "pizza", "burger", "sushi", "rice", "meat",
                        "salad", "sandwich", "dumpling", "hotpot", "curry", "steak", "dessert", "plate", "bowl", "chopsticks"])
        let coffee = has(["coffee", "latte", "cappuccino", "espresso", "cup", "cake", "pastry", "croissant", "tea"])
        let drinks = has(["beer", "wine", "cocktail", "liquor", "bar", "glass"])
        let shopping = has(["clothing", "shoe", "shop", "store", "mall", "shelf", "retail", "fashion"])
        let nature = has(["tree", "grass", "flower", "park", "garden", "lake", "plant"])
        let culture = has(["art", "painting", "sculpture", "museum", "exhibit", "statue"])
        let show = has(["stage", "concert", "theater", "screen", "cinema", "performance"])
        let station = has(["train", "railway", "subway", "station", "platform"])
        switch c {
        case .restaurant: return food ? 3 : coffee ? 1.2 : 1
        case .cafe, .bakery: return coffee ? 3 : food ? 1.4 : 1
        case .nightlife, .brewery, .winery: return drinks ? 3 : 1
        case .store, .foodMarket: return shopping ? 3 : food ? 0.5 : 1
        case .park, .nationalPark: return nature ? 3 : 1
        case .museum: return culture ? 3 : 1
        case .theater, .movieTheater, .stadium: return show ? 3 : 1
        case .publicTransport: return station ? 3 : food ? 0.4 : 1
        default: return food || coffee ? 0.6 : 1
        }
    }

    static func read(_ stay: Stay) async -> PhotoClues {
        let assets: [PHAsset] = await MainActor.run {
            JournalPhotos.shared.assets(from: stay.arrived, to: stay.left ?? .now).filter { $0.mediaType == .image }
        }
        guard !assets.isEmpty else { return PhotoClues() }
        var clues = PhotoClues()
        // where they were taken (only ones close to the stay — not a zoomed-in photo of somewhere far)
        let spots = assets.compactMap(\.location).filter { $0.horizontalAccuracy > 0 && $0.horizontalAccuracy <= 65 && $0.distance(from: stay.location) <= 200 }
        if !spots.isEmpty {
            var lat = 0.0, lon = 0.0, w = 0.0
            for s in spots { let k = 1 / max(5, s.horizontalAccuracy); lat += s.coordinate.latitude * k; lon += s.coordinate.longitude * k; w += k }
            clues.centre = CLLocation(latitude: lat / w, longitude: lon / w)
        }
        // what's in them (up to 4 photos, small copies, recognised on the phone)
        var seen: [String: Float] = [:]
        for a in assets.prefix(4) {
            guard let cg = await thumbnail(a) else { continue }
            let req = VNClassifyImageRequest()
            try? VNImageRequestHandler(cgImage: cg).perform([req])
            for o in (req.results ?? []) where o.confidence > 0.3 {
                seen[o.identifier] = max(seen[o.identifier] ?? 0, o.confidence)
            }
        }
        clues.labels = seen.sorted { $0.value > $1.value }.map { $0.key.replacingOccurrences(of: "_", with: " ") }
        return clues
    }

    private static func thumbnail(_ a: PHAsset) async -> CGImage? {
        await withCheckedContinuation { c in
            let o = PHImageRequestOptions()
            o.deliveryMode = .fastFormat
            o.isNetworkAccessAllowed = false
            o.isSynchronous = false
            o.resizeMode = .fast
            var done = false
            PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: 360, height: 360), contentMode: .aspectFit, options: o) { img, info in
                guard !done else { return }
                done = true
                c.resume(returning: img?.cgImage)
            }
        }
    }
}

