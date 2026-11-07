import CoreLocation

let metersPerNM = 1852.0

extension CLLocationCoordinate2D {
    func distanceNM(to other: CLLocationCoordinate2D) -> Double {
        let from = CLLocation(latitude: latitude, longitude: longitude)
        let to = CLLocation(latitude: other.latitude, longitude: other.longitude)
        return from.distance(from: to) / metersPerNM
    }

    /// A point `nm` nautical miles due north (approximate, fine for labels).
    func moved(northNM nm: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude + nm * metersPerNM / 111_320, longitude: longitude)
    }
}
