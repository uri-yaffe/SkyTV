import MapKit
import SwiftUI

/// Where the map is looking. The Siri Remote changes this directly; the map itself is not interactive.
struct CameraState {
    static let defaultSpan: CLLocationDistance = 2 * 100 * metersPerNM   // ~100 nm above and below center
    static let minSpan: CLLocationDistance = 5_000
    static let maxSpan: CLLocationDistance = 4_000_000
    private static let aspect = 16.0 / 9.0

    var center = CLLocationCoordinate2D(latitude: 0, longitude: 0)
    /// Visible height in meters.
    var span = defaultSpan

    var region: MKCoordinateRegion {
        MKCoordinateRegion(center: center, latitudinalMeters: span, longitudinalMeters: span * Self.aspect)
    }

    /// Moves by a fraction of the visible area: positive `dx` is east, positive `dy` is north.
    mutating func pan(dx: Double, dy: Double) {
        let metersPerDegreeLat = 111_320.0
        let metersPerDegreeLon = max(metersPerDegreeLat * cos(center.latitude * .pi / 180), 1)
        let lat = center.latitude + dy * span / metersPerDegreeLat
        var lon = center.longitude + dx * span * Self.aspect / metersPerDegreeLon
        if lon > 180 { lon -= 360 } else if lon < -180 { lon += 360 }
        center = CLLocationCoordinate2D(latitude: min(max(lat, -80), 80), longitude: lon)
    }

    // MARK: - Saved view

    private static let savedKey = "lastCamera"

    /// The view from the last session, if there is one.
    static func saved() -> CameraState? {
        guard let values = UserDefaults.standard.array(forKey: savedKey) as? [Double], values.count == 3 else {
            return nil
        }
        return CameraState(center: CLLocationCoordinate2D(latitude: values[0], longitude: values[1]), span: values[2])
    }

    /// Center and zoom as plain numbers, for saving and for spotting changes.
    var values: [Double] { [center.latitude, center.longitude, span] }

    func save() {
        UserDefaults.standard.set(values, forKey: Self.savedKey)
    }

    /// `factor` < 1 zooms in, > 1 zooms out.
    mutating func zoom(by factor: Double) {
        span = min(max(span * factor, Self.minSpan), Self.maxSpan)
    }
}
