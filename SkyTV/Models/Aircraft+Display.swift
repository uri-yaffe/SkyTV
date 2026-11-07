import SwiftUI

/// Colors and formatted text used by the map, list and detail card.
extension Aircraft {
    var displayName: String { callsign ?? id.uppercased() }

    /// On the ground and standing still (under 5 kt, or no speed reported). Airborne aircraft never count.
    var isStationary: Bool { onGround && (speed ?? 0) < 5 }

    var altitudeColor: Color {
        if onGround { return .gray }
        return altitude.map(Self.color(forAltitude:)) ?? .white
    }

    /// Altitude color at each trail point; gray on the ground or when unknown.
    var trailColors: [Color] {
        trail.map { $0.altitude.map(Self.color(forAltitude:)) ?? .gray }
    }

    /// Orange near the ground through green and blue to purple at 40,000 ft and above.
    static func color(forAltitude feet: Int) -> Color {
        let t = min(max(Double(feet) / 40_000, 0), 1)
        return Color(hue: 0.08 + 0.72 * t, saturation: 0.85, brightness: 1)
    }

    func markerColor(_ option: AircraftColorOption) -> Color {
        option.fixedColor ?? altitudeColor
    }

    /// Up to three lines, e.g. "ELY372 B738", "MUC – TLV" and "35,000 ft · 450 kt";
    /// nil when nothing is chosen or known.
    func labelText(_ fields: LabelFields, route: String?) -> String? {
        let first = [fields.callsign ? displayName : nil, fields.type ? typeCode : nil]
            .compactMap { $0 }
            .joined(separator: " ")
        let second = [fields.altitude ? altitudeText : nil, fields.speed ? speedText : nil]
            .compactMap { $0 }
            .filter { $0 != "—" }
            .joined(separator: " · ")
        let text = [first, fields.route ? route ?? "" : "", second].filter { !$0.isEmpty }.joined(separator: "\n")
        return text.isEmpty ? nil : text
    }

    var shape: AircraftShape { AircraftShape(typeCode: typeCode, category: category) }

    /// Rotation for the map silhouettes, which point north.
    var mapIconRotation: Angle { .degrees(track ?? 0) }

    /// Rotation for the "airplane" SF Symbol, which points east.
    var iconRotation: Angle { .degrees((track ?? 90) - 90) }

    var altitudeText: String {
        if onGround { return "Ground" }
        return altitude.map { "\($0.formatted()) ft" } ?? "—"
    }

    var speedText: String { speed.map { "\($0) kt" } ?? "—" }

    var trackText: String { track.map { "\(Int($0.rounded()))°" } ?? "—" }

    var verticalRateText: String {
        verticalRate.map { "\($0 > 0 ? "+" : "")\($0.formatted()) ft/min" } ?? "—"
    }

    /// 7500 hijack, 7600 radio failure, 7700 general emergency.
    var isEmergency: Bool { ["7500", "7600", "7700"].contains(squawk ?? "") }
}
