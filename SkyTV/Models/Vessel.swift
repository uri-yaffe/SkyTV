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
        case 35: self = .military
        case 36: self = .sailing
        case 30...34, 37, 40...59: self = .small    // fishing, towing, pleasure, high-speed, tug, pilot, SAR
        default: self = .other
        }
    }
}

/// One ship, from AIS messages relayed by aisstream.io.
struct Vessel: Identifiable {
    let id: Int                 // MMSI
    var name: String?
    var coordinate: CLLocationCoordinate2D?
    var speed: Double?          // knots over ground
    var course: Double?         // degrees true
    var heading: Double?        // degrees true
    var shipType: Int?          // AIS ship type code
    var lastSeen = Date.distantPast

    var displayName: String { name ?? "MMSI \(id)" }

    /// Direction the bow points: true heading when sent, else the course over ground.
    var rotationDegrees: Double? { heading ?? course }

    /// At anchor or moored: barely moving.
    var isStationary: Bool { (speed ?? 0) < 0.5 }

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
