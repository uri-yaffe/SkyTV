import CoreLocation
import Foundation

/// One aircraft as tracked by the app, merged from the local receiver and the open internet feeds.
struct Aircraft: Identifiable {
    enum Source: CaseIterable {
        case local          // our own Raspberry Pi
        case adsbfi         // adsb.fi open data
        case airplanesLive  // airplanes.live open data
        case adsbLol        // adsb.lol open data

        /// Name shown in the UI.
        var title: String {
            switch self {
            case .local: "Receiver"
            case .adsbfi: "adsb.fi"
            case .airplanesLive: "airplanes.live"
            case .adsbLol: "adsb.lol"
            }
        }

        /// True for the internet feeds that are layered under our own receiver.
        var isOpenFeed: Bool { self != .local }
    }

    /// One past position, with the altitude at that moment (nil on the ground or when unknown).
    struct TrailPoint {
        let coordinate: CLLocationCoordinate2D
        let altitude: Int?
    }

    /// Number of past positions kept for the trail (about four minutes of adsb.fi updates).
    static let trailLength = 120

    let id: String              // ICAO 24-bit address, lowercase hex
    var source: Source          // where the latest position came from
    var lastSeen = Date.distantPast
    var lastLocalPosition = Date.distantPast
    var callsign: String?
    var registration: String?
    var typeCode: String?
    var category: String?
    var coordinate: CLLocationCoordinate2D?
    var altitude: Int?          // feet, barometric
    var onGround = false
    var speed: Int?             // knots, ground speed
    var track: Double?          // degrees true
    var verticalRate: Int?      // feet per minute
    var squawk: String?
    var trail: [TrailPoint] = []

    init(id: String, source: Source) {
        self.id = id
        self.source = source
    }

    /// Applies a fresh report, keeping previous values for fields the report leaves out.
    mutating func update(with report: AircraftReport, source: Source, now: Date) {
        lastSeen = now.addingTimeInterval(-(report.seen ?? 0))
        callsign = report.callsign ?? callsign
        registration = report.registration ?? registration
        typeCode = report.typeCode ?? typeCode
        category = report.category ?? category
        speed = report.speed.map { Int($0.rounded()) } ?? speed
        track = report.track ?? track
        verticalRate = report.verticalRate ?? verticalRate
        squawk = report.squawk ?? squawk

        if report.onGround {
            onGround = true
        } else if let altitude = report.altitude {
            onGround = false
            self.altitude = altitude
        }

        if let position = report.position {
            let moved = trail.last.map {
                $0.coordinate.latitude != position.latitude || $0.coordinate.longitude != position.longitude
            } ?? true
            if moved {
                trail.append(TrailPoint(coordinate: position, altitude: onGround ? nil : altitude))
                if trail.count > Self.trailLength {
                    trail.removeFirst(trail.count - Self.trailLength)
                }
            }
            coordinate = position
            self.source = source
            if source == .local { lastLocalPosition = now }
        }
    }
}
