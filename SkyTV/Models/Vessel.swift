import CoreLocation
import Foundation

/// The map silhouette for a ship, picked from its AIS ship type code (2 digits, e.g. 70 = cargo).
enum VesselShape: CaseIterable {
    case cargo, tanker, passenger, military, small, sailing, other

    init(aisType: Int?) {
        switch aisType ?? 0 {
        case 70...79: self = .cargo
        case 80...89: self = .tanker
        case 60...69: self = .passenger
        case 35, 55: self = .military               // military, law enforcement
        case 36: self = .sailing
        case 30...34, 37, 40...59: self = .small    // fishing, towing, pleasure, high-speed, tug, pilot, SAR
        default: self = .other
        }
    }
}

enum VesselSource {
    case aisstream, openWaters
}

/// The three colors ships are drawn in.
enum VesselCategory {
    case commercial     // cargo and tankers
    case military       // military, police and other law enforcement
    case civilian       // passenger ships and everything else: sailing, pleasure, tugs, fishing

    /// From the AIS ship type code. A ship whose type hasn't arrived yet counts as commercial,
    /// the most common kind, so it doesn't flash a different color for a moment.
    init(aisType: Int?) {
        switch aisType ?? 0 {
        case 35, 55: self = .military
        case 0, 70...89: self = .commercial     // 0: type not received yet
        default: self = .civilian
        }
    }
}

/// One ship, merged from aisstream.io and Open Waters.
struct Vessel: Identifiable {
    struct TrailPoint {
        let coordinate: CLLocationCoordinate2D
        let timestamp: Date
    }

    let id: Int                 // MMSI
    var name: String?
    var coordinate: CLLocationCoordinate2D?
    var speed: Double?          // knots over ground
    var course: Double?         // degrees true
    var heading: Double?        // degrees true
    var shipType: Int?          // AIS ship type code
    var lastSeen = Date.distantPast
    var trail: [TrailPoint] = [] // past positions, oldest first
    var positionTime = Date.distantPast     // when the stored position was reported
    var source: VesselSource?               // where the stored position came from

    /// Only positions from the last two hours are shown in the trail.
    static let trailHistory: TimeInterval = 2 * 60 * 60
    /// A new trail point is added only after the ship moved this far (meters), so a ship at anchor
    /// doesn't draw a tangle from GPS noise.
    private static let trailStep = 30.0
    /// At most one trail point per this many seconds (about 360 for the two hours). A fast ship
    /// would otherwise add a point every few seconds, and the whole line is redrawn on every update.
    private static let trailInterval: TimeInterval = 20

    /// Sets the current position and extends the trail when the ship really moved (at most one new point per `trailInterval`).
    mutating func setPosition(_ position: CLLocationCoordinate2D, at timestamp: Date) {
        coordinate = position
        if let last = trail.last {
            let moved = CLLocation(latitude: last.coordinate.latitude, longitude: last.coordinate.longitude)
                .distance(from: CLLocation(latitude: position.latitude, longitude: position.longitude))
            guard moved >= Self.trailStep else { return }
            // Too soon after the last point: move that point to the ship instead of adding one,
            // so the line still reaches the ship but the point count stays small.
            if trail.count > 1, timestamp.timeIntervalSince(last.timestamp) < Self.trailInterval {
                trail[trail.count - 1] = TrailPoint(coordinate: position, timestamp: last.timestamp)
                return
            }
        }
        trail.append(TrailPoint(coordinate: position, timestamp: timestamp))
    }

    mutating func pruneTrail(olderThan cutoff: Date) {
        trail.removeAll { $0.timestamp < cutoff }
    }

    var displayName: String { name ?? "MMSI \(id)" }

    /// Direction the bow points: true heading when sent, else the course over ground.
    var rotationDegrees: Double? { heading ?? course }

    /// At anchor or moored: barely moving.
    var isStationary: Bool { (speed ?? 0) < 0.5 }

    var category: VesselCategory { VesselCategory(aisType: shipType) }

    var shape: VesselShape { VesselShape(aisType: shipType) }

    /// Name shown next to the ship. Only moving ships that have a name get one; ships at anchor
    /// or in port, and ships known only by their MMSI, stay a bare icon so harbors stay readable.
    var mapLabel: String? { isStationary ? nil : name }
}

/// One message from the aisstream.io WebSocket. Only the fields SkyTV uses are decoded.
struct AISMessage: Decodable {
    let messageType: String?
    let metaData: MetaData?
    let message: Body?
    let error: String?      // e.g. "Api Key Is Not Valid"

    private enum CodingKeys: String, CodingKey {
        case messageType = "MessageType", metaData = "MetaData", message = "Message", error
    }

    struct MetaData: Decodable {
        let mmsi: Int?
        let shipName: String?

        private enum CodingKeys: String, CodingKey {
            case mmsi = "MMSI", shipName = "ShipName"
        }
    }

    struct Body: Decodable {
        let positionReport: Position?       // class A transponders (large ships)
        let classBReport: Position?         // class B transponders (small craft)
        let staticData: StaticData?

        private enum CodingKeys: String, CodingKey {
            case positionReport = "PositionReport"
            case classBReport = "StandardClassBPositionReport"
            case staticData = "ShipStaticData"
        }
    }

    struct Position: Decodable {
        let latitude: Double?
        let longitude: Double?
        let sog: Double?            // 102.3 = not available
        let cog: Double?            // 360 = not available
        let trueHeading: Double?    // 511 = not available

        private enum CodingKeys: String, CodingKey {
            case latitude = "Latitude", longitude = "Longitude"
            case sog = "Sog", cog = "Cog", trueHeading = "TrueHeading"
        }
    }

    struct StaticData: Decodable {
        let name: String?
        let type: Int?

        private enum CodingKeys: String, CodingKey {
            case name = "Name", type = "Type"
        }
    }
}

/// Open Waters /v1/vessels: GeoJSON, one feature per ship. Every field is optional and decoded
/// leniently, so one odd value never drops the whole response.
struct OpenWatersResponse: Decodable {
    let features: [Feature]

    struct Feature: Decodable {
        struct Geometry: Decodable {
            let coordinates: [Double]       // [longitude, latitude]
        }

        struct Properties: Decodable {
            let mmsi: Int?
            let name: String?
            let type: Int?
            let sog: Double?
            let cog: Double?
            let heading: Double?
            let seen: String?

            private enum CodingKeys: String, CodingKey {
                case mmsi, name, type, sog, cog, heading, seen
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                mmsi = try? c.decodeIfPresent(Int.self, forKey: .mmsi)
                name = try? c.decodeIfPresent(String.self, forKey: .name)
                type = try? c.decodeIfPresent(Int.self, forKey: .type)
                sog = try? c.decodeIfPresent(Double.self, forKey: .sog)
                cog = try? c.decodeIfPresent(Double.self, forKey: .cog)
                heading = try? c.decodeIfPresent(Double.self, forKey: .heading)
                seen = try? c.decodeIfPresent(String.self, forKey: .seen)
            }
        }

        let geometry: Geometry?
        let properties: Properties

        private static let timestamps = ISO8601DateFormatter()

        var ship: OpenWatersShip? {
            guard let mmsi = properties.mmsi,
                  let coordinates = geometry?.coordinates, coordinates.count >= 2,
                  (-90...90).contains(coordinates[1]), (-180...180).contains(coordinates[0]),
                  let seen = properties.seen.flatMap(Self.timestamps.date(from:)) else { return nil }
            let name = properties.name?.trimmingCharacters(in: .whitespaces)
            return OpenWatersShip(
                mmsi: mmsi,
                name: name?.isEmpty == false ? name : nil,
                shipType: properties.type,
                coordinate: CLLocationCoordinate2D(latitude: coordinates[1], longitude: coordinates[0]),
                speed: properties.sog.flatMap { $0 < 102.3 ? $0 : nil },
                course: properties.cog.flatMap { $0 < 360 ? $0 : nil },
                heading: properties.heading.flatMap { $0 < 360 ? $0 : nil },
                seen: seen)
        }
    }
}

struct OpenWatersShip {
    let mmsi: Int
    let name: String?
    let shipType: Int?
    let coordinate: CLLocationCoordinate2D
    let speed: Double?
    let course: Double?
    let heading: Double?
    let seen: Date
}
