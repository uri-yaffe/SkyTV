import CoreLocation
import Foundation
import Observation

enum FeedStatus: Equatable {
    case off
    case connecting
    case live
    case failed(String)
}

/// Polls the feeds and keeps the merged set of aircraft. Views start the polling loops
/// with `.task(id:)`, so changing a setting cancels and restarts the right loop.
@MainActor
@Observable
final class AircraftStore {
    static let localInterval: Duration = .seconds(1)
    static let openFeedInterval: Duration = .seconds(2)   // these APIs allow at most 1 request/second each
    /// Aircraft not heard from for this many seconds are dropped.
    static let maxAge: TimeInterval = 60
    /// While our own receiver had a position for an aircraft this recently, adsb.fi data for it is ignored.
    static let localPriority: TimeInterval = 10

    private(set) var aircraft: [String: Aircraft] = [:]
    private(set) var localStatus: FeedStatus = .connecting
    /// Status of each internet feed; a feed that was never started counts as off.
    private(set) var openFeedStatus: [Aircraft.Source: FeedStatus] = [:]
    /// Antenna location from the Pi's receiver.json. Saved, so the map and adsb.fi
    /// keep working while the Pi is unreachable.
    private(set) var reportedLocation: CLLocationCoordinate2D? {
        didSet { Self.saveLocation(reportedLocation) }
    }

    @ObservationIgnored private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
        reportedLocation = Self.loadLocation()
    }

    /// The manual location from Settings wins over receiver.json.
    var receiverLocation: CLLocationCoordinate2D {
        settings.manualLocation ?? reportedLocation ?? AppSettings.defaultLocation
    }

    func status(of source: Aircraft.Source) -> FeedStatus {
        source == .local ? localStatus : openFeedStatus[source] ?? .off
    }

    var positionedAircraft: [Aircraft] { aircraft.values.filter { $0.coordinate != nil } }

    /// Nearest first; aircraft without a position go last, sorted by name.
    var sortedAircraft: [Aircraft] {
        aircraft.values.sorted { a, b in
            switch (distanceNM(to: a), distanceNM(to: b)) {
            case let (x?, y?): return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return a.displayName < b.displayName
            }
        }
    }

    func distanceNM(to plane: Aircraft) -> Double? {
        guard let position = plane.coordinate else { return nil }
        return receiverLocation.distanceNM(to: position)
    }

    // MARK: - Polling

    func pollLocal(baseURL: String) async {
        guard let aircraftURL = FeedClient.aircraftURL(base: baseURL),
              let receiverURL = FeedClient.receiverURL(base: baseURL) else {
            localStatus = .failed("Invalid receiver URL")
            return
        }
        localStatus = .connecting
        var tick = 0

        while !Task.isCancelled {
            // receiver.json rarely changes: refresh it every 30 s, keeping the last good value.
            if tick % 30 == 0, let location = try? await FeedClient.receiver(from: receiverURL).location {
                reportedLocation = location
            }
            do {
                merge(try await FeedClient.aircraft(from: aircraftURL), from: .local)
                localStatus = .live
            } catch {
                if Task.isCancelled { break }
                localStatus = .failed(error.localizedDescription)
            }
            tick += 1
            try? await Task.sleep(for: Self.localInterval)
        }
    }

    /// Polls one internet feed (adsb.fi, airplanes.live or adsb.lol) until cancelled.
    func pollOpenFeed(_ source: Aircraft.Source, url: URL) async {
        openFeedStatus[source] = .connecting
        while !Task.isCancelled {
            do {
                merge(try await FeedClient.aircraft(from: url), from: source)
                openFeedStatus[source] = .live
            } catch {
                if Task.isCancelled { break }
                openFeedStatus[source] = .failed(error.localizedDescription)
            }
            try? await Task.sleep(for: Self.openFeedInterval)
        }
        // Layer switched off (or its area changed): drop its aircraft right away.
        openFeedStatus[source] = .off
        aircraft = aircraft.filter { $0.value.source != source }
    }

    private func merge(_ reports: [AircraftReport], from source: Aircraft.Source) {
        let now = Date()
        var updated = aircraft
        for report in reports where (report.seen ?? 0) < Self.maxAge {
            var plane = updated[report.hex] ?? Aircraft(id: report.hex, source: source)
            if source.isOpenFeed {
                // Our own receiver wins while it has a fresh position.
                if now.timeIntervalSince(plane.lastLocalPosition) < Self.localPriority { continue }
                // Several internet feeds overlap: ignore a report older than what we already have,
                // so the plane and its trail don't jump back and forth between feeds.
                if plane.coordinate != nil,
                   now.addingTimeInterval(-(report.seen ?? 0)) <= plane.lastSeen { continue }
            }
            plane.update(with: report, source: source, now: now)
            updated[report.hex] = plane
        }
        aircraft = updated.filter { now.timeIntervalSince($0.value.lastSeen) < Self.maxAge }
    }

    // MARK: - Saved receiver location

    private static let locationKey = "lastReceiverLocation"

    private static func loadLocation() -> CLLocationCoordinate2D? {
        guard let values = UserDefaults.standard.array(forKey: locationKey) as? [Double],
              values.count == 2 else { return nil }
        return CLLocationCoordinate2D(latitude: values[0], longitude: values[1])
    }

    private static func saveLocation(_ location: CLLocationCoordinate2D?) {
        guard let location else { return }
        UserDefaults.standard.set([location.latitude, location.longitude], forKey: locationKey)
    }
}
