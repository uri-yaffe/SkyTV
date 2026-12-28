import SwiftUI

/// Aircraft counts, feed health and setup warnings.
struct StatusHUD: View {
    let store: AircraftStore
    let vesselStore: VesselStore
    let radarStore: RadarStore
    let onMapCount: Int
    let settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(store.aircraft.count) aircraft · \(onMapCount) on map")
                .font(.headline)
            feedRow("Receiver", store.localStatus)
            ForEach(Aircraft.Source.allCases.filter(\.isOpenFeed), id: \.self) { source in
                if settings.isEnabled(source) {
                    feedRow(source.title, store.status(of: source))
                }
            }
            if settings.radarEnabled {
                feedRow(radarStore.source == .rainViewer ? "Rain radar (RainViewer)" : "Rain radar (IMS)", radarStore.status)
            }
            if settings.vesselsEnabled {
                if settings.openWatersEnabled {
                    feedRow("Ships (Open Waters)", vesselStore.openWatersStatus)
                }
                if !settings.effectiveAISKey.isEmpty {
                    feedRow("Ships (aisstream.io)", vesselStore.status)
                }
            }
            if let warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
            }
        }
        .font(.caption)
        .padding(20)
        .background(.black.opacity(0.6), in: .rect(cornerRadius: 20))
    }

    private var warning: String? {
        let hasLocalPositions = store.aircraft.values.contains { $0.source == .local && $0.coordinate != nil }
        if store.localStatus == .live, !store.aircraft.isEmpty, !hasLocalPositions {
            return "Receiver is sending no positions."
        }
        return nil
    }

    private func feedRow(_ name: String, _ status: FeedStatus) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color(for: status))
                .frame(width: 14, height: 14)
            Text("\(name): \(text(for: status))")
                .lineLimit(1)
        }
    }

    private func text(for status: FeedStatus) -> String {
        switch status {
        case .off: "off"
        case .connecting: "connecting…"
        case .live: "live"
        case .failed(let message): message
        }
    }

    private func color(for status: FeedStatus) -> Color {
        switch status {
        case .off: .gray
        case .connecting: .yellow
        case .live: .green
        case .failed: .red
        }
    }
}

/// Large 24-hour clock with the date underneath.
struct ClockView: View {
    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            // Fixed width: the time fills the box, and long dates shrink a little to fit.
            VStack(alignment: .trailing, spacing: 0) {
                Text(Self.time.string(from: context.date))
                    .font(.system(size: 200, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: 520, alignment: .trailing)
            .padding(.horizontal, 32)
            .padding(.vertical, 12)
            .background(.black.opacity(0.6), in: .rect(cornerRadius: 28))
        }
    }
}

struct AltitudeLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Altitude (ft)")
            LinearGradient(
                colors: stride(from: 0, through: 40_000, by: 5_000).map { Aircraft.color(forAltitude: $0) },
                startPoint: .leading, endPoint: .trailing
            )
            .frame(height: 12)
            .clipShape(.capsule)
            HStack(spacing: 0) {
                ForEach(["0", "10k", "20k", "30k", "40k+"], id: \.self) { label in
                    if label != "0" { Spacer(minLength: 0) }
                    Text(label).fixedSize()
                }
            }
        }
        .font(.caption2)
        .frame(width: 400)
        .padding(16)
        .background(.black.opacity(0.6), in: .rect(cornerRadius: 16))
    }
}

/// One-line reminder of what the remote does right now.
struct RemoteHint: View {
    let mapActive: Bool
    let zoomMode: Bool

    var body: some View {
        Text(text)
            .font(.caption)
            .padding(.horizontal, 24)
            .padding(.vertical, 10)
            .background(.black.opacity(0.6), in: .capsule)
    }

    private var text: String {
        if !mapActive { return "Choose ✥ to control the map" }
        if zoomMode { return "ZOOM   ▲ ▶ in  ·  ▼ ◀ out  ·  ⏯ or Back: pan mode" }
        return "▲ ▼ ◀ ▶ pan  ·  ⏯ zoom mode  ·  Click: select aircraft  ·  Back: menu"
    }
}

/// Stopwatch showing how long ago a new rain radar frame appeared, as mm:ss. It restarts at
/// 00:00 whenever `since` changes.
struct RadarAgeView: View {
    let since: Date
    let fontSize: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = max(0, Int(context.date.timeIntervalSince(since)))
            Label(String(format: "%02d:%02d", seconds / 60, seconds % 60), systemImage: "timer")
                .font(.system(size: fontSize))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.5))
        }
    }
}
