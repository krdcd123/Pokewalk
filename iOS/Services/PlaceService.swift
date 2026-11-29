import Foundation
import CoreLocation
import MapKit

/// Turns a location into (a) a place name for "Met at …" and (b) habitats that shape wild encounters.
@MainActor
final class PlaceService {
    static let shared = PlaceService()

    private var habitatCache: (CLLocation, Date, Set<Habitat>)?
    private var typesCache: (CLLocation, Date, Set<PokeType>)?

    /// Types the places right around you suit (a park: Grass and Bug; a station: Electric and Steel…).
    /// Wild Pokémon of these types are a little more likely — a nudge, it's still mostly random.
    func localTypes(near loc: CLLocation?) async -> Set<PokeType> {
        guard let loc else { return [] }
        if let c = typesCache, c.0.distance(from: loc) < 150, Date().timeIntervalSince(c.1) < 600 { return c.2 }
        var out: Set<PokeType> = []
        let request = MKLocalPointsOfInterestRequest(center: loc.coordinate, radius: 150)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [
            .park, .nationalPark, .campground, .beach, .marina, .zoo, .aquarium, .museum, .university, .library,
            .stadium, .fitnessCenter, .airport, .publicTransport, .store, .restaurant, .cafe, .bakery, .nightlife,
            .hospital, .pharmacy, .gasStation, .evCharger, .theater, .movieTheater, .amusementPark,
        ])
        if let response = try? await MKLocalSearch(request: request).start() {
            // the closest few places only
            let near = response.mapItems
                .sorted { ($0.placemark.location?.distance(from: loc) ?? 999) < ($1.placemark.location?.distance(from: loc) ?? 999) }
                .prefix(4)
            for item in near {
                switch item.pointOfInterestCategory {
                case .park?, .nationalPark?, .campground?: out.formUnion([.grass, .bug, .normal])
                case .beach?, .marina?, .aquarium?: out.formUnion([.water])
                case .zoo?: out.formUnion([.normal, .grass])
                case .museum?: out.formUnion([.rock, .psychic, .ghost])
                case .university?, .library?: out.formUnion([.psychic])
                case .stadium?, .fitnessCenter?: out.formUnion([.fighting])
                case .airport?: out.formUnion([.flying, .steel])
                case .publicTransport?, .evCharger?: out.formUnion([.electric, .steel])
                case .gasStation?: out.formUnion([.fire, .poison])
                case .restaurant?, .cafe?, .bakery?: out.formUnion([.normal, .fire])
                case .nightlife?, .theater?, .movieTheater?: out.formUnion([.dark, .ghost])
                case .hospital?, .pharmacy?: out.formUnion([.fairy, .psychic])
                case .store?, .amusementPark?: out.formUnion([.normal, .electric])
                default: break
                }
            }
        }
        typesCache = (loc, .now, out)
        return out
    }
    private var nameCache: [String: String] = [:]
    private let geocoder = CLGeocoder()

    private func cacheKey(_ loc: CLLocation) -> String {
        String(format: "%.3f,%.3f", loc.coordinate.latitude, loc.coordinate.longitude)   // ~100 m grid
    }

    func placeName(for loc: CLLocation) async -> String? {
        let key = cacheKey(loc)
        if let hit = nameCache[key] { return hit }
        guard let mark = try? await geocoder.reverseGeocodeLocation(loc).first else { return nil }
        let primary = mark.areasOfInterest?.first ?? mark.subLocality ?? mark.thoroughfare ?? mark.name
        let name = [primary, mark.locality].compactMap { $0 }.removingDuplicates().joined(separator: ", ")
        nameCache[key] = name
        return name.isEmpty ? nil : name
    }

    func habitats(near loc: CLLocation?) async -> Set<Habitat> {
        guard let loc else { return [.urban, .grassland] }
        if let c = habitatCache, c.0.distance(from: loc) < 250, Date().timeIntervalSince(c.1) < 600 { return c.2 }

        var result: Set<Habitat> = []
        let request = MKLocalPointsOfInterestRequest(center: loc.coordinate, radius: 350)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [
            .park, .nationalPark, .campground, .beach, .marina, .zoo, .museum, .university, .stadium,
            .amusementPark, .airport, .publicTransport, .store, .restaurant
        ])
        if let response = try? await MKLocalSearch(request: request).start() {
            for item in response.mapItems {
                switch item.pointOfInterestCategory {
                case .park?, .nationalPark?, .campground?: result.formUnion([.forest, .grassland])
                case .beach?, .marina?: result.formUnion([.sea, .watersEdge])
                case .zoo?: result.formUnion([.grassland, .rare])
                case .museum?: result.formUnion([.cave, .rare])
                case .airport?: result.formUnion([.mountain, .grassland])
                case .university?, .stadium?, .amusementPark?, .publicTransport?, .store?, .restaurant?:
                    result.insert(.urban)
                default: break
                }
            }
        }
        if loc.altitude > 300 { result.formUnion([.mountain, .roughTerrain]) }
        if result.isEmpty { result = [.urban, .grassland] }
        habitatCache = (loc, .now, result)
        return result
    }
}

private extension Array where Element: Hashable {
    func removingDuplicates() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

/// Where you are right now, in words (street + area), for the map's music card. Looked up as you move,
/// but at most every 20 s and only after 40 m, so it's gentle on battery and Apple's lookup limits.
@MainActor
final class HereName: ObservableObject {
    static let shared = HereName()
    @Published private(set) var street: String?
    @Published private(set) var area: String?
    private var last: CLLocation?
    private var lastAt = Date.distantPast
    private var busy = false
    private let geocoder = CLGeocoder()

    func update(_ loc: CLLocation?) {
        guard let loc, !busy else { return }
        if let last, loc.distance(from: last) < 40 { return }
        guard Date().timeIntervalSince(lastAt) > 20 || street == nil else { return }
        busy = true
        lastAt = .now
        Task {
            defer { busy = false }
            guard let m = try? await geocoder.reverseGeocodeLocation(loc).first else { return }
            last = loc
            // "12 High Street" → "High Street"; parks, stations etc. use their own name
            let place = m.areasOfInterest?.first ?? m.thoroughfare ?? m.name ?? m.subLocality
            let newArea = [m.subLocality, m.locality].compactMap { $0 }.filter { $0 != place }.removingDuplicates().first
            if street != place { street = place }
            if area != newArea { area = newArea }
        }
    }
}

