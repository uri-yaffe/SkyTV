import SwiftUI

/// Details for the selected aircraft.
struct AircraftDetailCard: View {
    let plane: Aircraft
    let distanceNM: Double?
    let route: FlightRoute?
    let logo: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Image(systemName: "airplane")
                    .font(.title2)
                    .foregroundStyle(plane.altitudeColor)
                    .rotationEffect(plane.iconRotation)
                Text(plane.displayName)
                    .font(.title2.bold().monospaced())
                Spacer()
                Text(plane.source == .local ? "Receiver" : "adsb.fi")
                    .font(.caption)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.15), in: .capsule)
            }

            if let logo {
                Image(uiImage: logo)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 44)
            }

            if let subtitle {
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if let route {
                Text("\(route.origin.description)  →  \(route.destination.description)")
                    .font(.callout.bold())
            }

            Grid(alignment: .leading, horizontalSpacing: 32, verticalSpacing: 10) {
                row("Altitude", plane.altitudeText)
                row("Speed", plane.speedText)
                row("Heading", plane.trackText)
                row("Climb", plane.verticalRateText)
                row("Distance", distanceNM.map { String(format: "%.1f nm", $0) } ?? "—")
                GridRow {
                    Text("Squawk").foregroundStyle(.secondary)
                    Text(plane.squawk ?? "—")
                        .foregroundStyle(plane.isEmergency ? .red : .primary)
                        .bold(plane.isEmergency)
                }
                row("ICAO", plane.id.uppercased())
            }
            .font(.callout)
        }
        .padding(32)
        .frame(width: 560)
        .background(.black.opacity(0.75), in: .rect(cornerRadius: 28))
    }

    /// Airline, type and registration (type and registration come from adsb.fi only).
    private var subtitle: String? {
        let text = [route?.airline?.name, plane.typeCode, plane.registration]
            .compactMap { $0 }
            .joined(separator: " · ")
        return text.isEmpty ? nil : text
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
    }
}
