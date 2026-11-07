import Observation
import UIKit

/// Routes (by callsign) and airline logos (by IATA code), looked up once each and cached
/// for the session. Requests go out one at a time to stay gentle on the free services.
@MainActor
@Observable
final class FlightInfoStore {
    private static let delay: Duration = .milliseconds(400)

    private(set) var routes: [String: FlightRoute] = [:]
    private(set) var logos: [String: UIImage] = [:]

    @ObservationIgnored private var requested: Set<String> = []
    @ObservationIgnored private var requestedLogos: Set<String> = []
    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var isWorking = false

    func route(for plane: Aircraft) -> FlightRoute? {
        plane.callsign.flatMap { routes[$0] }
    }

    /// The airline's logo with a thin white outline, for drawing straight onto dark backgrounds.
    func logo(for route: FlightRoute?) -> UIImage? {
        guard let iata = route?.airline?.iata, let logo = logos[iata] else { return nil }
        return OutlinedLogos.image(logo, airline: iata)
    }

    /// Queues lookups for airline-style callsigns ("ELY354") not seen before.
    func request(_ callsigns: Set<String>) {
        let new = callsigns.filter { Self.isAirlineCallsign($0) && requested.insert($0).inserted }
        guard !new.isEmpty else { return }
        queue += new.sorted()
        if !isWorking {
            isWorking = true
            Task { await work() }
        }
    }

    private func work() async {
        while !queue.isEmpty {
            let callsign = queue.removeFirst()
            if let route = try? await FeedClient.route(callsign: callsign) {
                routes[callsign] = route
                if let iata = route.airline?.iata, requestedLogos.insert(iata).inserted,
                   let data = try? await FeedClient.logoData(airlineIATA: iata),
                   let image = UIImage(data: data) {
                    logos[iata] = image
                }
            }
            try? await Task.sleep(for: Self.delay)
        }
        isWorking = false
    }

    /// Three-letter airline code followed by a flight number; skips registrations like "4XCIT".
    private static func isAirlineCallsign(_ callsign: String) -> Bool {
        callsign.wholeMatch(of: /[A-Z]{3}[0-9][0-9A-Z]*/) != nil
    }
}
