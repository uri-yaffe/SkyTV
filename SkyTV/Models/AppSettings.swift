import CoreLocation
import Foundation
import Observation

/// User preferences, persisted in UserDefaults.
@MainActor
@Observable
final class AppSettings {
    static let defaultReceiverURL = AppSettings.bundledReceiverURL
    static let radiusOptions = [25, 50, 100, 150, 250]
    /// How much the whole screen is darkened, in percent.
    static let dimLevels = [0, 30, 50, 70, 85]
    /// Default antenna location; used until the Pi or Settings provide one.
    static let defaultLocation = AppSettings.bundledLocation

    /// Folder that contains data/aircraft.json and data/receiver.json.
    var receiverURL: String { didSet { save(receiverURL, Key.receiverURL) } }
    var adsbfiEnabled: Bool { didSet { save(adsbfiEnabled, Key.adsbfiEnabled) } }
    var airplanesLiveEnabled: Bool { didSet { save(airplanesLiveEnabled, Key.airplanesLiveEnabled) } }
    var adsbLolEnabled: Bool { didSet { save(adsbLolEnabled, Key.adsbLolEnabled) } }
    /// Radius shared by all internet feeds.
    var adsbfiRadiusNM: Int { didSet { save(adsbfiRadiusNM, Key.adsbfiRadiusNM) } }
    /// Rain radar layer from RainViewer.
    var radarEnabled: Bool { didSet { save(radarEnabled, Key.radarEnabled) } }
    /// Ships from aisstream.io; needs the free API key below.
    var vesselsEnabled: Bool { didSet { save(vesselsEnabled, Key.vesselsEnabled) } }
    /// Open Waters AIS: ships from aisstream.io, AISHub and volunteers, no key needed.
    var openWatersEnabled: Bool { didSet { save(openWatersEnabled, Key.openWatersEnabled) } }
    /// Key typed in Settings. Overrides the one in Secrets.plist when not empty.
    var aisstreamKey: String { didSet { save(aisstreamKey, Key.aisstreamKey) } }

    /// Load optional config from SkyTV/Secrets.plist (not in git), baked in at build time.
    private static func loadSecrets() -> [String: Any] {
        guard let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist"),
              let values = NSDictionary(contentsOf: url) as? [String: Any] else { return [:] }
        return values
    }
    
    /// The aisstream.io key from Secrets.plist.
    static let bundledAISKey: String = {
        guard let key = loadSecrets()["AISStreamAPIKey"] as? String,
              !key.hasPrefix("PASTE-") else { return "" }
        return key.trimmingCharacters(in: .whitespacesAndNewlines)
    }()
    
    /// Receiver URL from Secrets.plist; falls back to placeholder when missing.
    static let bundledReceiverURL: String = {
        guard let url = loadSecrets()["ReceiverURL"] as? String,
              !url.isEmpty else { return "http://your-dump1090-host.local/dump1090" }
        return url.trimmingCharacters(in: .whitespacesAndNewlines)
    }()
    
    /// Default antenna location from Secrets.plist; falls back to public location when missing.
    static let bundledLocation: CLLocationCoordinate2D = {
        let secrets = loadSecrets()
        guard let lat = secrets["DefaultLatitude"] as? Double,
              let lon = secrets["DefaultLongitude"] as? Double,
              (-90...90).contains(lat), (-180...180).contains(lon) else {
            return CLLocationCoordinate2D(latitude: 32.0853, longitude: 34.7818)  // Tel Aviv
        }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }()

    /// The key actually used: Settings first, then Secrets.plist.
    var effectiveAISKey: String {
        let typed = aisstreamKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? Self.bundledAISKey : typed
    }
    /// Optional manual antenna location; overrides receiver.json when both fields are valid.
    var manualLatitude: String { didSet { save(manualLatitude, Key.manualLatitude) } }
    var manualLongitude: String { didSet { save(manualLongitude, Key.manualLongitude) } }
    var mapStyle: MapStyleOption { didSet { save(mapStyle.rawValue, Key.mapStyle) } }
    var aircraftColor: AircraftColorOption { didSet { save(aircraftColor.rawValue, Key.aircraftColor) } }
    var hideStationary: Bool { didSet { save(hideStationary, Key.hideStationary) } }
    var dimLevel: Int { didSet { save(dimLevel, Key.dimLevel) } }
    /// Feed-health panel on the map. Off by default; the store still tracks receiver and adsb.fi status.
    var showStatusPanel: Bool { didSet { save(showStatusPanel, Key.showStatusPanel) } }
    var labelLogo: Bool { didSet { save(labelLogo, Key.labelLogo) } }
    var labelRoute: Bool { didSet { save(labelRoute, Key.labelRoute) } }
    var labelCallsign: Bool { didSet { save(labelCallsign, Key.labelCallsign) } }
    var labelType: Bool { didSet { save(labelType, Key.labelType) } }
    var labelAltitude: Bool { didSet { save(labelAltitude, Key.labelAltitude) } }
    var labelSpeed: Bool { didSet { save(labelSpeed, Key.labelSpeed) } }

    init() {
        let defaults = UserDefaults.standard
        receiverURL = defaults.string(forKey: Key.receiverURL) ?? Self.defaultReceiverURL
        adsbfiEnabled = defaults.object(forKey: Key.adsbfiEnabled) as? Bool ?? true
        airplanesLiveEnabled = defaults.object(forKey: Key.airplanesLiveEnabled) as? Bool ?? true
        adsbLolEnabled = defaults.object(forKey: Key.adsbLolEnabled) as? Bool ?? false
        radarEnabled = defaults.object(forKey: Key.radarEnabled) as? Bool ?? false
        vesselsEnabled = defaults.object(forKey: Key.vesselsEnabled) as? Bool ?? false
        openWatersEnabled = defaults.object(forKey: Key.openWatersEnabled) as? Bool ?? true
        aisstreamKey = defaults.string(forKey: Key.aisstreamKey) ?? ""
        adsbfiRadiusNM = defaults.object(forKey: Key.adsbfiRadiusNM) as? Int ?? 100
        manualLatitude = defaults.string(forKey: Key.manualLatitude) ?? ""
        manualLongitude = defaults.string(forKey: Key.manualLongitude) ?? ""
        mapStyle = defaults.string(forKey: Key.mapStyle).flatMap(MapStyleOption.init) ?? .satelliteLabels
        aircraftColor = defaults.string(forKey: Key.aircraftColor).flatMap(AircraftColorOption.init) ?? .yellow
        hideStationary = defaults.object(forKey: Key.hideStationary) as? Bool ?? true
        dimLevel = defaults.object(forKey: Key.dimLevel) as? Int ?? 0
        showStatusPanel = defaults.object(forKey: Key.showStatusPanel) as? Bool ?? false
        labelLogo = defaults.object(forKey: Key.labelLogo) as? Bool ?? true
        labelRoute = defaults.object(forKey: Key.labelRoute) as? Bool ?? true
        labelCallsign = defaults.object(forKey: Key.labelCallsign) as? Bool ?? true
        labelType = defaults.object(forKey: Key.labelType) as? Bool ?? false
        labelAltitude = defaults.object(forKey: Key.labelAltitude) as? Bool ?? false
        labelSpeed = defaults.object(forKey: Key.labelSpeed) as? Bool ?? false
    }

    /// Steps to the next dim level, wrapping back to off.
    func cycleDimLevel() {
        let index = Self.dimLevels.firstIndex(of: dimLevel) ?? 0
        dimLevel = Self.dimLevels[(index + 1) % Self.dimLevels.count]
    }

    var labelFields: LabelFields {
        LabelFields(logo: labelLogo, route: labelRoute, callsign: labelCallsign, type: labelType, altitude: labelAltitude, speed: labelSpeed)
    }

    func isEnabled(_ source: Aircraft.Source) -> Bool {
        switch source {
        case .local: true
        case .adsbfi: adsbfiEnabled
        case .airplanesLive: airplanesLiveEnabled
        case .adsbLol: adsbLolEnabled
        }
    }

    var manualLocation: CLLocationCoordinate2D? {
        guard let lat = Self.parse(manualLatitude), let lon = Self.parse(manualLongitude),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private static func parse(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }

    private enum Key {
        static let receiverURL = "receiverURL"
        static let adsbfiEnabled = "adsbfiEnabled"
        static let airplanesLiveEnabled = "airplanesLiveEnabled"
        static let adsbLolEnabled = "adsbLolEnabled"
        static let radarEnabled = "radarEnabled"
        static let vesselsEnabled = "vesselsEnabled"
        static let aisstreamKey = "aisstreamKey"
        static let openWatersEnabled = "openWatersEnabled"
        static let adsbfiRadiusNM = "adsbfiRadiusNM"
        static let manualLatitude = "manualLatitude"
        static let manualLongitude = "manualLongitude"
        static let mapStyle = "mapStyle"
        static let aircraftColor = "markerColor"   // renamed when trails got their own altitude colors
        static let hideStationary = "hideStationary"
        static let dimLevel = "dimLevel"
        static let showStatusPanel = "showStatusPanel"
        static let labelLogo = "labelLogo"
        static let labelRoute = "labelRoute"
        static let labelCallsign = "labelCallsign"
        static let labelType = "labelType"
        static let labelAltitude = "labelAltitude"
        static let labelSpeed = "labelSpeed"
    }
}
