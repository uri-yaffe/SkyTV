import SwiftUI

enum MapStyleOption: String, CaseIterable, Identifiable {
    case darkGray    // Esri Dark Gray Canvas tiles
    case appleDark
    case satellite
    case satelliteLabels

    /// Esri Dark Gray Canvas: base map, then place names on top. Needs the attribution below on screen.
    static let darkGrayTileURLs = [
        "https://services.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Base/MapServer/tile/{z}/{y}/{x}",
        "https://services.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Reference/MapServer/tile/{z}/{y}/{x}",
    ]
    static let darkGrayAttribution = "Esri, HERE, Garmin, © OpenStreetMap contributors"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .darkGray: "Dark gray"
        case .appleDark: "Apple dark"
        case .satellite: "Satellite"
        case .satelliteLabels: "Satellite + labels"
        }
    }
}

enum AircraftColorOption: String, CaseIterable, Identifiable {
    case altitude, yellow, white, orange, cyan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .altitude: "By altitude"
        case .yellow: "Yellow"
        case .white: "White"
        case .orange: "Orange"
        case .cyan: "Cyan"
        }
    }

    /// nil means "color by altitude".
    var fixedColor: Color? {
        switch self {
        case .altitude: nil
        case .yellow: Color(red: 1, green: 0.8, blue: 0.1)
        case .white: .white
        case .orange: .orange
        case .cyan: .cyan
        }
    }
}

/// Which details appear in the label next to each aircraft on the map.
struct LabelFields: Equatable {
    var logo: Bool
    var route: Bool
    var callsign: Bool
    var type: Bool
    var altitude: Bool
    var speed: Bool
}
