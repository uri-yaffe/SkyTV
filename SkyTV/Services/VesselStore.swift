import CoreLocation
import Foundation
import Observation

/// Ships from two open services, merged by MMSI with the newest position winning:
/// - aisstream.io: a WebSocket that streams AIS messages for a box. Needs a free API key.
/// - Open Waters AIS: current ships in a box over HTTP, polled. No key; it also relays
///   aisstream.io and AISHub, so it adds ships that aisstream.io alone doesn't hear.
/// Views start `run` and `runOpenWaters` with `.task(id:)`, so changing the area, key or a
/// switch cancels and restarts them.
@MainActor
@Observable
final class VesselStore {
    /// Ships not heard from for this long are dropped. Anchored ships report about every 3 minutes.
    static let maxAge: TimeInterval = 15 * 60
    /// Ships are shown on the map at most this often, however fast messages arrive.
    private static let publishInterval: TimeInterval = 2
    private static let openWatersInterval: Duration = .seconds(10)   // their limit is 120 requests a minute

    private(set) var vessels: [Int: Vessel] = [:]
    private(set) var status: FeedStatus = .off              // aisstream.io
    private(set) var openWatersStatus: FeedStatus = .off

    @ObservationIgnored private var pending: [Int: Vessel] = [:]
    @ObservationIgnored private var lastPublish = Date.distantPast

    var positionedVessels: [Vessel] { vessels.values.filter { $0.coordinate != nil } }

    // MARK: - aisstream.io

    /// Streams until cancelled, reconnecting after errors. Removes its ships when it stops.
    func run(apiKey: String, center: CLLocationCoordinate2D, radiusNM: Int) async {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            status = .failed("API key missing")
            return
        }
        status = .connecting
        var delay: Duration = .seconds(2)

        while !Task.isCancelled {
            do {
                try await stream(apiKey: key, center: center, radiusNM: radiusNM)
            } catch {
                if Task.isCancelled { break }
                status = .failed(error.localizedDescription)
                // An invalid key won't fix itself: stop instead of hammering the server.
                if error is AISServerError { break }
            }
            try? await Task.sleep(for: delay)
            delay = min(delay * 2, .seconds(60))
        }

        status = .off
        drop(from: .aisstream)
    }

    private func stream(apiKey: String, center: CLLocationCoordinate2D, radiusNM: Int) async throws {
        guard let url = URL(string: "wss://stream.aisstream.io/v0/stream") else { throw URLError(.badURL) }
        let socket = URLSession.shared.webSocketTask(with: url)
        socket.resume()
        defer { socket.cancel(with: .goingAway, reason: nil) }

        try await socket.send(.string(Self.subscription(apiKey: apiKey, center: center, radiusNM: radiusNM)))

        while !Task.isCancelled {
            let frame = try await socket.receive()
            let data: Data
            switch frame {
            case .data(let d): data = d                      // aisstream sends binary frames
            case .string(let s): data = Data(s.utf8)
            @unknown default: continue
            }
            guard let message = try? JSONDecoder().decode(AISMessage.self, from: data) else { continue }
            if let error = message.error { throw AISServerError(text: error) }
            if status != .live { status = .live }
            apply(message)
            publishIfDue()
        }
    }

    /// The area is a box around `center`, `radiusNM` in each direction.
    static func subscription(apiKey: String, center: CLLocationCoordinate2D, radiusNM: Int) -> String {
        let b = center.boundingBox(radiusNM: radiusNM)
        let request: [String: Any] = [
            "APIKey": apiKey,
            "BoundingBoxes": [[[b.minLat, b.minLon], [b.maxLat, b.maxLon]]],
            "FilterMessageTypes": ["PositionReport", "StandardClassBPositionReport", "ShipStaticData"],
        ]
        let data = (try? JSONSerialization.data(withJSONObject: request)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private func apply(_ message: AISMessage) {
        guard let mmsi = message.metaData?.mmsi else { return }
        var vessel = pending[mmsi] ?? Vessel(id: mmsi)
        let now = Date()
        vessel.lastSeen = now
        if let name = message.metaData?.shipName?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
            vessel.name = name
        }
        if let body = message.message {
            if let position = body.positionReport ?? body.classBReport {
                if let lat = position.latitude, let lon = position.longitude,
                   (-90...90).contains(lat), (-180...180).contains(lon) {
                    vessel.setPosition(CLLocationCoordinate2D(latitude: lat, longitude: lon), at: now)
                    vessel.positionTime = now
                    vessel.source = .aisstream
                }
                vessel.speed = position.sog.flatMap { $0 < 102.3 ? $0 : nil } ?? vessel.speed
                vessel.course = position.cog.flatMap { $0 < 360 ? $0 : nil } ?? vessel.course
                vessel.heading = position.trueHeading.flatMap { $0 < 360 ? $0 : nil }
            }
            if let info = body.staticData {
                vessel.shipType = info.type ?? vessel.shipType
            }
        }
        pending[mmsi] = vessel
    }

    // MARK: - Open Waters

    /// Polls Open Waters until cancelled. The first answer already lists every ship in the area.
    func runOpenWaters(url: URL) async {
        openWatersStatus = .connecting
        while !Task.isCancelled {
            do {
                mergeOpenWaters(try await FeedClient.openWatersShips(from: url))
                openWatersStatus = .live
            } catch {
                if Task.isCancelled { break }
                openWatersStatus = .failed(error.localizedDescription)
            }
            try? await Task.sleep(for: Self.openWatersInterval)
        }
        openWatersStatus = .off
        drop(from: .openWaters)
    }

    private func mergeOpenWaters(_ ships: [OpenWatersShip]) {
        for ship in ships {
            var vessel = pending[ship.mmsi] ?? Vessel(id: ship.mmsi)
            vessel.name = ship.name ?? vessel.name
            vessel.shipType = ship.shipType ?? vessel.shipType
            // Only a newer position replaces the one we have, so ships don't jump between sources.
            if ship.seen > vessel.positionTime {
                vessel.setPosition(ship.coordinate, at: ship.seen)
                vessel.positionTime = ship.seen
                vessel.source = .openWaters
                vessel.speed = ship.speed ?? vessel.speed
                vessel.course = ship.course ?? vessel.course
                vessel.heading = ship.heading
            }
            vessel.lastSeen = max(vessel.lastSeen, ship.seen)
            pending[ship.mmsi] = vessel
        }
        publish()
    }

    // MARK: - Shared

    /// Removes ships whose latest position came from a source that was just switched off.
    private func drop(from source: VesselSource) {
        pending = pending.filter { $0.value.source != source }
        publish()
    }

    private func publishIfDue() {
        guard Date().timeIntervalSince(lastPublish) >= Self.publishInterval else { return }
        publish()
    }

    /// Copies the working set to the observed dictionary, dropping old ships.
    private func publish() {
        let now = Date()
        lastPublish = now
        for id in Array(pending.keys) {
            pending[id]?.pruneTrail(olderThan: now.addingTimeInterval(-Vessel.trailHistory))
        }
        pending = pending.filter { now.timeIntervalSince($0.value.lastSeen) < Self.maxAge }
        vessels = pending
    }
}

/// An error message sent by the aisstream.io server itself, such as a rejected API key.
struct AISServerError: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}
