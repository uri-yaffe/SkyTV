import CoreLocation

let metersPerNM = 1852.0

extension CLLocationCoordinate2D {
    func distanceNM(to other: CLLocationCoordinate2D) -> Double {
        let from = CLLocation(latitude: latitude, longitude: longitude)
        let to = CLLocation(latitude: other.latitude, longitude: other.longitude)
        return from.distance(from: to) / metersPerNM
    }

    /// The box around this point, `radiusNM` in each direction, as (minLat, minLon, maxLat, maxLon).
    func boundingBox(radiusNM: Int) -> (minLat: Double, minLon: Double, maxLat: Double, maxLon: Double) {
        let dLat = Double(radiusNM) / 60
        let dLon = dLat / max(cos(latitude * .pi / 180), 0.1)
        return (max(latitude - dLat, -90), max(longitude - dLon, -180),
                min(latitude + dLat, 90), min(longitude + dLon, 180))
    }

    /// A point `nm` nautical miles due north (approximate, fine for labels).
    func moved(northNM nm: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude + nm * metersPerNM / 111_320, longitude: longitude)
    }
}
