import SwiftUI

/// Side list of aircraft, nearest first. Takes focus when it appears.
struct AircraftListView: View {
    let aircraft: [Aircraft]
    let distance: (Aircraft) -> Double?
    let onSelect: (Aircraft) -> Void

    @FocusState private var focusedID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Aircraft (\(aircraft.count))")
                .font(.headline)
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(aircraft) { plane in
                        Button { onSelect(plane) } label: {
                            AircraftRow(plane: plane, distanceNM: distance(plane))
                        }
                        .focused($focusedID, equals: plane.id)
                    }
                }
                .padding(.vertical, 12)   // room for the focus effect
            }
        }
        .padding(24)
        .background(.black.opacity(0.7), in: .rect(cornerRadius: 24))
        .tvFocusSection()
        .task { focusedID = aircraft.first?.id }
    }
}

private extension View {
    /// Applies focusSection() on tvOS, no-op on iOS
    @ViewBuilder
    func tvFocusSection() -> some View {
        #if os(tvOS)
        self.focusSection()
        #else
        self
        #endif
    }
}

private struct AircraftRow: View {
    let plane: Aircraft
    let distanceNM: Double?

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "airplane")
                .foregroundStyle(plane.altitudeColor)
                .rotationEffect(plane.iconRotation)
            Text(plane.displayName)
                .font(.callout.bold().monospaced())
                .lineLimit(1)
            Spacer()
            Text(plane.altitudeText)
                .monospacedDigit()
            Text(distanceText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .trailing)
            if plane.source.isOpenFeed {
                Image(systemName: "globe")
            }
        }
        .font(.caption)
    }

    private var distanceText: String {
        if let distanceNM { return String(format: "%.0f nm", distanceNM) }
        return plane.coordinate == nil ? "no pos" : "—"
    }
}
