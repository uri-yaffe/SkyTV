import CoreLocation
import Foundation

/// aircraft.json from dump1090 (key "aircraft") or a readsb-style API such as adsb.fi (key "ac").
struct AircraftFeed: Decodable {
    let aircraft: [AircraftReport]

    private enum CodingKeys: String, CodingKey {
        case aircraft, ac
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        aircraft = try c.decodeIfPresent([AircraftReport].self, forKey: .aircraft)
            ?? c.decodeIfPresent([AircraftReport].self, forKey: .ac)
            ?? []
    }
}

/// A single aircraft entry. dump1090-mutability and readsb name some fields differently
/// (altitude/alt_baro, speed/gs, vert_rate/baro_rate), so both spellings are accepted.
struct AircraftReport: Decodable {
    let hex: String
    let callsign: String?
    let registration: String?
    let typeCode: String?
    let category: String?      // ADS-B emitter category, e.g. "A3" (large) or "A7" (helicopter)
    let position: CLLocationCoordinate2D?
    let altitude: Int?
    let onGround: Bool
    let speed: Double?
    let track: Double?
    let verticalRate: Int?
    let squawk: String?
    let seen: Double?           // seconds since the last message

    /// Positions older than this many seconds are ignored.
    private static let maxPositionAge = 60.0

    private enum CodingKeys: String, CodingKey {
        case hex, flight, r, t, category, lat, lon, seen_pos, altitude, alt_baro, speed, gs
        case track, vert_rate, baro_rate, squawk, seen
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // First key that holds a value of the right type, or nil.
        func value<T: Decodable>(_ type: T.Type, _ keys: CodingKeys...) -> T? {
            for key in keys {
                if let v = try? c.decodeIfPresent(T.self, forKey: key) { return v }
            }
            return nil
        }

        hex = try c.decode(String.self, forKey: .hex).lowercased()
        // Callsigns are padded with spaces (dump1090) or "@" when unknown (readsb).
        let flight = value(String.self, .flight)?.trimmingCharacters(in: CharacterSet(charactersIn: " @")) ?? ""
        callsign = flight.isEmpty ? nil : flight
        registration = value(String.self, .r)
        typeCode = value(String.self, .t)
        category = value(String.self, .category)
        speed = value(Double.self, .gs, .speed)
        track = value(Double.self, .track)
        verticalRate = value(Double.self, .baro_rate, .vert_rate).map { Int($0) }
        squawk = value(String.self, .squawk)
        seen = value(Double.self, .seen)

        if let lat = value(Double.self, .lat), let lon = value(Double.self, .lon),
           (value(Double.self, .seen_pos) ?? 0) < Self.maxPositionAge {
            position = CLLocationCoordinate2D(latitude: lat, longitude: lon)
        } else {
            position = nil
        }

        // Altitude is a number in feet, or the string "ground".
        let altitudeKey: CodingKeys = c.contains(.alt_baro) ? .alt_baro : .altitude
        altitude = value(Double.self, altitudeKey).map { Int($0) }
        onGround = value(String.self, altitudeKey) == "ground"
    }
}

/// receiver.json: the antenna location configured on the Pi.
struct ReceiverInfo: Decodable {
    let lat: Double?
    let lon: Double?

    /// dump1090 reports 0 for a coordinate that was never configured.
    var location: CLLocationCoordinate2D? {
        guard let lat, let lon, lat != 0, lon != 0 else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}

/// adsbdb.com callsign lookup. Community data: may be missing or out of date.
struct RouteResponse: Decodable {
    struct Body: Decodable {
        let flightroute: FlightRoute?
    }

    let response: Body
}

struct FlightRoute: Decodable {
    struct Airline: Decodable {
        let name: String
        let iata: String?
    }

    struct Airport: Decodable {
        let iataCode: String
        let municipality: String?

        private enum CodingKeys: String, CodingKey {
            case iataCode = "iata_code"
            case municipality
        }

        /// "Munich (MUC)", or just the code.
        var description: String { municipality.map { "\($0) (\(iataCode))" } ?? iataCode }
    }

    let airline: Airline?
    let origin: Airport
    let destination: Airport

    /// "MUC – TLV"
    var shortText: String { "\(origin.iataCode) – \(destination.iataCode)" }
}
