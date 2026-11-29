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
    struct Guess { let name: String; let options: [String]; var activity: String? = nil; var clues: String? = nil }
    static let notable: [MKPointOfInterestCategory] = [
        .airport, .amusementPark, .aquarium, .bakery, .beach, .brewery, .cafe, .campground, .fitnessCenter,
        .foodMarket, .hospital, .hotel, .library, .marina, .movieTheater, .museum, .nationalPark, .nightlife,
        .park, .publicTransport, .restaurant, .school, .stadium, .store, .theater, .university, .winery, .zoo,
    ]

    struct Candidate { let name: String; let category: MKPointOfInterestCategory?; let distance: Double; var score: Double }

    static func guess(_ stay: Stay) async -> Guess? {
        // 1. You named it before
        if let known = PlaceMemory.name(near: stay.location) { return Guess(name: known, options: [], activity: nil, clues: "You named it before") }

        // 2. Photos you took while there: where they were taken (GPS at the moment of the shot is usually the
        //    best position there is) and what's in them (Apple's on-device image recognition: food, coffee, clothes…)
        let clues = await PhotoClues.read(stay)
        let centre = clues.centre ?? stay.location

        // 3. Notable places around where you were — plus big venues you were inside (a park, an event, a stadium:
        //    their pin can be hundreds of metres from where you stood)
        let req = MKLocalPointsOfInterestRequest(center: centre.coordinate, radius: 90)
        req.pointOfInterestFilter = MKPointOfInterestFilter(including: notable)
        var cands: [Candidate] = []
        if let resp = try? await MKLocalSearch(request: req).start() {
            cands = resp.mapItems.compactMap { item in
                guard let name = item.name, let l = item.placemark.location else { return nil }
                let d = l.distance(from: centre)
                guard d <= 90 else { return nil }
                return Candidate(name: name, category: item.pointOfInterestCategory, distance: d, score: 0)
            }
        }
        let bigReq = MKLocalPointsOfInterestRequest(center: centre.coordinate, radius: 600)
        bigReq.pointOfInterestFilter = MKPointOfInterestFilter(including: [.park, .amusementPark, .stadium, .zoo, .nationalPark,
                                                                           .university, .airport, .beach, .campground])
        if let resp = try? await MKLocalSearch(request: bigReq).start() {
            for item in resp.mapItems {
                guard let name = item.name, let l = item.placemark.location, !cands.contains(where: { $0.name == name }) else { continue }
                let d = l.distance(from: centre)
                let inside = (item.placemark.region as? CLCircularRegion).map { $0.contains(centre.coordinate) } ?? false
                guard inside || d <= 250 else { continue }
                // being inside it counts as being close
                cands.append(Candidate(name: name, category: item.pointOfInterestCategory, distance: inside ? min(d, 45) : d, score: 0))
            }
        }

        // 4. Signs and words in your photos ("HYDE PARK WINTER WONDERLAND") — the strongest clue there is.
        //    If a sign names somewhere that isn't a nearby pin (events, pop-ups), look it up by name.
        if !clues.texts.isEmpty {
            for phrase in clues.texts.prefix(3) where !cands.contains(where: { Self.matches($0.name, phrase) }) {
                let r = MKLocalSearch.Request()
                r.naturalLanguageQuery = phrase
                r.region = MKCoordinateRegion(center: centre.coordinate, latitudinalMeters: 1_500, longitudinalMeters: 1_500)
                guard let resp = try? await MKLocalSearch(request: r).start() else { continue }
                for item in resp.mapItems {
                    guard let name = item.name, let l = item.placemark.location, Self.matches(name, phrase) else { continue }
                    let d = l.distance(from: centre)
                    guard d <= 800 else { continue }
                    cands.append(Candidate(name: name, category: item.pointOfInterestCategory, distance: min(d, 40), score: 0))
                    break
                }
            }
        }
        guard !cands.isEmpty else { return nil }

        // 5. Score: closeness × how well the kind of place fits the time and how long you stayed × photo clues
        let minutes = stay.duration() / 60
        let hour = Calendar.current.component(.hour, from: stay.arrived)
        let overnight = stay.left.map { !Calendar.current.isDate($0, inSameDayAs: stay.arrived) } ?? (hour >= 22 || hour < 5)
        for i in cands.indices {
            var score = exp(-cands[i].distance / (clues.centre != nil ? 20 : 30))
                * fit(cands[i].category, minutes: minutes, hour: hour, overnight: overnight) * clues.boost(cands[i].category)
            if clues.texts.contains(where: { Self.matches(cands[i].name, $0) }) { score *= 8 }    // its name is on a sign in your photo
            cands[i].score = score
        }
        cands.sort { $0.score > $1.score }
        let top = Array(cands.prefix(6))
        var best = top[0].name

        // 4. Apple's on-device model, when this iPhone has it, makes the final call between the front-runners
        var activity: String?
        var usedAI = false
        if let ai = await askModel(top, minutes: minutes, arrived: stay.arrived, photos: clues) {
            best = ai.name; activity = ai.activity; usedAI = true
        }
        if activity == nil {
            activity = doing(top.first { $0.name == best }?.category, clues: clues, minutes: minutes)
        }

        var seen = Set([best])
        let options = [best] + top.map(\.name).filter { seen.insert($0).inserted }
        var why: [String] = []
        if clues.photoCount > 0 {
            why.append("\(clues.photoCount) photo\(clues.photoCount == 1 ? "" : "s")" + (clues.labels.isEmpty ? "" : ": " + clues.labels.prefix(3).joined(separator: ", ")))
        }
        if let sign = clues.texts.first(where: { Self.matches(best, $0) }) { why.insert("sign: \"\(sign.prefix(28))\"", at: 0) }
        if usedAI { why.append("Apple Intelligence") }
        return Guess(name: best, options: options, activity: activity, clues: why.isEmpty ? nil : why.joined(separator: " · "))
    }

    /// Does a place's name match words on a sign? ("Hyde Park Winter Wonderland" ~ "WINTER WONDERLAND")
    static func matches(_ name: String, _ text: String) -> Bool {
        let stop: Set<String> = ["the", "and", "of", "at", "in", "on", "a", "&", "ltd", "london", "park", "road", "street", "st"]
        func words(_ s: String) -> Set<String> {
            Set(s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 && !stop.contains($0) })
        }
        let a = words(name), b = words(text)
        let shared = a.intersection(b)
        return shared.count >= 2 || (shared.count == 1 && (shared.first?.count ?? 0) >= 6 && a.count <= 2)
    }

    /// What you were probably doing, from the kind of place and your photos.
    static func doing(_ c: MKPointOfInterestCategory?, clues: PhotoClues, minutes: Double) -> String? {
        func has(_ w: [String]) -> Bool { clues.labels.contains { l in w.contains { l.contains($0) } } }
        if has(["food", "dish", "meal", "noodle", "soup", "pizza", "burger", "sushi", "rice", "hotpot", "dumpling", "steak", "dessert"]) { return "Eating" }
        if has(["coffee", "latte", "cappuccino", "espresso", "cake", "pastry"]) { return "Coffee break" }
        if has(["beer", "wine", "cocktail"]) { return "Drinks" }
        switch c {
        case .restaurant?: return minutes >= 20 ? "Eating" : "Grabbing food"
        case .cafe?, .bakery?: return "Coffee break"
        case .nightlife?, .brewery?, .winery?: return "Drinks"
        case .store?, .foodMarket?: return "Shopping"
        case .park?, .nationalPark?, .beach?: return "Out and about"
        case .museum?, .aquarium?, .zoo?: return "Sightseeing"
        case .movieTheater?: return "At the cinema"
        case .theater?, .stadium?: return "At a show"
        case .publicTransport?, .airport?: return "Travelling"
        case .hotel?: return "Staying over"
        case .amusementPark?: return "Having fun"
        case .fitnessCenter?: return "Working out"
        case .university?, .school?, .library?: return "Studying"
        case .hospital?: return "At the hospital"
        default: return nil
        }
    }

    /// How well a kind of place fits the visit.
    static func fit(_ c: MKPointOfInterestCategory?, minutes: Double, hour: Int, overnight: Bool = false) -> Double {
        // Overnight, or many hours: you were staying somewhere (a hotel), not eating next door
        if overnight || minutes > 360 {
            switch c {
            case .hotel?, .campground?: return 6
            case .hospital?: return 1.5
            default: return 0.25
            }
        }
        let meal = (11...14).contains(hour) || (17...21).contains(hour)
        let long = minutes >= 25
        switch c {
        case .restaurant?: return meal && long ? 3.0 : long ? 1.6 : 0.8
        case .cafe?, .bakery?: return minutes < 60 ? 1.6 : 1.0
        case .nightlife?, .brewery?, .winery?: return hour >= 18 || hour < 3 ? 1.8 : 0.5
        case .store?, .foodMarket?: return minutes < 45 ? 1.4 : 0.7
        case .publicTransport?: return minutes < 30 ? 1.5 : 0.6
        case .hotel?: return hour >= 21 || hour < 6 ? 3.0 : minutes > 180 ? 2.0 : 0.6
        case .university?, .school?, .hospital?: return minutes > 120 ? 2.0 : 0.7
        case .movieTheater?, .theater?, .stadium?: return minutes > 90 ? 2.2 : 0.6
        case .museum?, .aquarium?, .zoo?, .amusementPark?: return minutes > 45 ? 1.8 : 0.8
        case .park?, .nationalPark?, .beach?: return 1.2
        case .fitnessCenter?: return minutes > 30 ? 1.6 : 0.8
        default: return 1.0
        }
    }

    private static func askModel(_ top: [Candidate], minutes: Double, arrived: Date, photos: PhotoClues) async -> (name: String, activity: String?)? {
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
            \(photos.texts.isEmpty ? "" : "Words on signs in their photos: \(photos.texts.prefix(4).map { "\"\($0)\"" }.joined(separator: ", ")). A place named on a sign is almost certainly where they were.\n")\
            \(minutes > 360 || arrived.hourOfDay >= 22 || arrived.hourOfDay < 5 ? "This was overnight or many hours long: they were most likely staying at a hotel, not eating.\n" : "")\
            \(photos.centre != nil ? "Distances are measured from where those photos were taken.\n" : "")\
            Which one were they most likely in, and what were they doing? Think about the kind of place, the time of day, \
            how long they stayed and what's in their photos (e.g. a long evening stay with photos of food is a meal at a restaurant, \
            not the shop next door).
            Reply in exactly this form: <exact name from the list> | <what they were doing, 1–3 words, e.g. Eating, Coffee, Shopping>
            """
            do {
                let session = LanguageModelSession(instructions: "You work out where someone was from clues. Answer with one exact name from the list, a | and a short activity. Nothing else.")
                let answer = try await session.respond(to: prompt).content.trimmingCharacters(in: .whitespacesAndNewlines)
                let parts = answer.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                guard let first = parts.first,
                      let name = top.first(where: { first.localizedCaseInsensitiveContains($0.name) })?.name
                        ?? top.first(where: { answer.localizedCaseInsensitiveContains($0.name) })?.name else { return nil }
                let act = parts.count > 1 && !parts[1].isEmpty && parts[1].count <= 30 ? parts[1].capitalizedFirst : nil
                return (name, act)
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
    var texts: [String] = []         // words read off signs in the photos (longest first)
    var photoCount = 0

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
            JournalPhotos.shared.assets(from: stay.arrived.addingTimeInterval(-5 * 60), to: (stay.left ?? .now).addingTimeInterval(5 * 60))
                .filter { $0.mediaType == .image }
                // a photo with a location must have been taken there (not on the walk in or out)
                .filter { a in a.location.map { $0.distance(from: stay.location) <= 250 } ?? true }
        }
        guard !assets.isEmpty else { return PhotoClues() }
        var clues = PhotoClues()
        clues.photoCount = assets.count
        // where they were taken (only ones close to the stay — not a zoomed-in photo of somewhere far)
        let spots = assets.compactMap(\.location).filter { $0.horizontalAccuracy > 0 && $0.horizontalAccuracy <= 65 && $0.distance(from: stay.location) <= 200 }
        if !spots.isEmpty {
            var lat = 0.0, lon = 0.0, w = 0.0
            for s in spots { let k = 1 / max(5, s.horizontalAccuracy); lat += s.coordinate.latitude * k; lon += s.coordinate.longitude * k; w += k }
            clues.centre = CLLocation(latitude: lat / w, longitude: lon / w)
        }
        // what's in them (up to 4 photos, small copies, recognised on the phone)
        var seen: [String: Float] = [:]
        for a in assets.prefix(6) {
            guard let cg = await thumbnail(a) else { continue }
            let req = VNClassifyImageRequest()
            try? VNImageRequestHandler(cgImage: cg).perform([req])
            for o in (req.results ?? []) where o.confidence > 0.3 {
                seen[o.identifier] = max(seen[o.identifier] ?? 0, o.confidence)
            }
        }
        clues.labels = seen.sorted { $0.value > $1.value }.map { $0.key.replacingOccurrences(of: "_", with: " ") }
        // read signs (bigger copies so the lettering is legible), a few photos only
        var phrases: [String] = []
        for a in assets.prefix(4) {
            guard let cg = await thumbnail(a, size: 1_400) else { continue }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: cg).perform([req])
            let lines = (req.results ?? []).compactMap { $0.topCandidates(1).first }.filter { $0.confidence > 0.4 }.map(\.string)
            // a sign often splits over lines ("HYDE PARK" / "WINTER" / "WONDERLAND"): keep lines and the whole
            let clean = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count >= 4 && $0.rangeOfCharacter(from: .letters) != nil }
            phrases += clean
            if clean.count > 1 { phrases.append(clean.prefix(4).joined(separator: " ")) }
        }
        var seenText = Set<String>()
        clues.texts = phrases.filter { seenText.insert($0.lowercased()).inserted }.sorted { $0.count > $1.count }
        return clues
    }

    private static func thumbnail(_ a: PHAsset, size: CGFloat = 360) async -> CGImage? {
        await withCheckedContinuation { c in
            let o = PHImageRequestOptions()
            o.deliveryMode = size > 500 ? .highQualityFormat : .fastFormat
            o.isNetworkAccessAllowed = false
            o.isSynchronous = false
            o.resizeMode = .fast
            var done = false
            PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: size, height: size), contentMode: .aspectFit, options: o) { img, info in
                guard !done else { return }
                done = true
                c.resume(returning: img?.cgImage)
            }
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

private extension Date {
    var hourOfDay: Int { Calendar.current.component(.hour, from: self) }
}

