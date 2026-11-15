import CoreLocation
import Foundation
import Observation

/// Ships from aisstream.io: a free WebSocket that streams AIS messages for a bounding box.
/// Needs a free API key (https://aisstream.io). Views start `run` with `.task(id:)`, so changing
/// the area, key or switch cancels and restarts it.
@MainActor
@Observable
final class VesselStore {
    /// Ships not heard from for this long are dropped. Anchored ships report about every 3 minutes.
    static let maxAge: TimeInterval = 15 * 60
    /// Ships are shown on the map at most this often, however fast messages arrive.
    private static let publishInterval: TimeInterval = 2

    private(set) var vessels: [Int: Vessel] = [:]
    private(set) var status: FeedStatus = .off

    @ObservationIgnored private var pending: [Int: Vessel] = [:]
    @ObservationIgnored private var lastPublish = Date.distantPast

    var positionedVessels: [Vessel] { vessels.values.filter { $0.coordinate != nil } }

    /// Streams until cancelled, reconnecting after errors. Clears the ships when it stops.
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
        vessels = [:]
        pending = [:]
    }

    private func stream(apiKey: String, center: CLLocationCoordinate2D, radiusNM: Int) async throws {
        guard let url = URL(string: "wss://stream.aisstream.io/v0/stream") else { throw URLError(.badURL) }
        let socket = URLSession.shared.webSocketTask(with: url)
        socket.resume()
        defer { socket.cancel(with: .goingAway, reason: nil) }

        try await socket.send(.string(Self.subscription(apiKey: apiKey, center: center, radiusNM: radiusNM)))
        pending = vessels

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
        let dLat = Double(radiusNM) / 60
        let dLon = dLat / max(cos(center.latitude * .pi / 180), 0.1)
        let box: [[Double]] = [
            [max(center.latitude - dLat, -90), max(center.longitude - dLon, -180)],
            [min(center.latitude + dLat, 90), min(center.longitude + dLon, 180)],
        ]
        let request: [String: Any] = [
            "APIKey": apiKey,
            "BoundingBoxes": [box],
            "FilterMessageTypes": ["PositionReport", "StandardClassBPositionReport", "ShipStaticData"],
        ]
        let data = (try? JSONSerialization.data(withJSONObject: request)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private func apply(_ message: AISMessage) {
        guard let mmsi = message.metaData?.mmsi else { return }
        var vessel = pending[mmsi] ?? Vessel(id: mmsi)
        vessel.lastSeen = Date()
        if let name = message.metaData?.shipName?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
            vessel.name = name
        }
        if let body = message.message {
            if let position = body.positionReport ?? body.classBReport {
                if let lat = position.latitude, let lon = position.longitude,
                   (-90...90).contains(lat), (-180...180).contains(lon) {
                    vessel.coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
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

    /// Copies the working set to the observed dictionary, dropping old ships.
    private func publishIfDue() {
        let now = Date()
        guard now.timeIntervalSince(lastPublish) >= Self.publishInterval else { return }
        lastPublish = now
        pending = pending.filter { now.timeIntervalSince($0.value.lastSeen) < Self.maxAge }
        vessels = pending
    }
}

/// An error message sent by the aisstream.io server itself, such as a rejected API key.
struct AISServerError: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}
