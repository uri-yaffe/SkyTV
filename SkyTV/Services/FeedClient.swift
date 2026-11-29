import CoreLocation
import Foundation

/// Fetches JSON from the local dump1090 receiver and from the open readsb-style APIs.
enum FeedClient {
    static func aircraftURL(base: String) -> URL? { url(base, "data/aircraft.json") }

    static func receiverURL(base: String) -> URL? { url(base, "data/receiver.json") }

    /// adsb.fi open data: aircraft within `radiusNM` (max 250) of a point.
    /// Non-commercial use only, at most 1 request per second.
    static func adsbfiURL(center: CLLocationCoordinate2D, radiusNM: Int) -> URL? {
        URL(string: String(format: "https://opendata.adsb.fi/api/v2/lat/%.4f/lon/%.4f/dist/%d",
                           center.latitude, center.longitude, radiusNM))
    }

    /// airplanes.live open data (readsb format, unfiltered, includes MLAT). Max radius 250 nm,
    /// non-commercial use, at most 1 request per second.
    static func airplanesLiveURL(center: CLLocationCoordinate2D, radiusNM: Int) -> URL? {
        URL(string: String(format: "https://api.airplanes.live/v2/point/%.4f/%.4f/%d",
                           center.latitude, center.longitude, radiusNM))
    }

    /// adsb.lol open data (readsb format, ODbL licence). Max radius 250 nm.
    static func adsbLolURL(center: CLLocationCoordinate2D, radiusNM: Int) -> URL? {
        URL(string: String(format: "https://api.adsb.lol/v2/point/%.4f/%.4f/%d",
                           center.latitude, center.longitude, radiusNM))
    }

    /// URL of an internet feed; nil for the local receiver.
    static func openFeedURL(_ source: Aircraft.Source, center: CLLocationCoordinate2D, radiusNM: Int) -> URL? {
        switch source {
        case .local: nil
        case .adsbfi: adsbfiURL(center: center, radiusNM: radiusNM)
        case .airplanesLive: airplanesLiveURL(center: center, radiusNM: radiusNM)
        case .adsbLol: adsbLolURL(center: center, radiusNM: radiusNM)
        }
    }

    /// Open Waters AIS: current ships in a box, merged from aisstream.io, AISHub and volunteer
    /// receivers. Free for personal use without a key; at most 120 requests a minute.
    static func openWatersURL(center: CLLocationCoordinate2D, radiusNM: Int) -> URL? {
        let box = center.boundingBox(radiusNM: radiusNM)
        return URL(string: String(format: "https://ais.openwaters.io/v1/vessels?bbox=%.3f,%.3f,%.3f,%.3f&max_age=15m",
                                  box.minLat, box.minLon, box.maxLat, box.maxLon))
    }

    static func openWatersShips(from url: URL) async throws -> [OpenWatersShip] {
        try await get(OpenWatersResponse.self, from: url).features.compactMap(\.ship)
    }

    static func aircraft(from url: URL) async throws -> [AircraftReport] {
        try await get(AircraftFeed.self, from: url).aircraft
    }

    static func receiver(from url: URL) async throws -> ReceiverInfo {
        try await get(ReceiverInfo.self, from: url)
    }

    /// Recent radar frames from the Israel Meteorological Service (the JSON behind its radar page).
    static func imsRadarManifest() async throws -> IMSRadarManifest {
        guard let url = URL(string: "https://ims.gov.il/he/radar_satellite") else { throw URLError(.badURL) }
        return try await get(IMSRadarManifest.self, from: url)
    }

    /// A file from ims.gov.il by its site-relative path, such as a radar frame.
    static func imsData(path: String) async throws -> Data {
        guard let url = URL(string: "https://ims.gov.il" + path) else { throw URLError(.badURL) }
        return try await data(from: url)
    }

    /// Recent radar frames from RainViewer's free public API.
    static func rainViewerManifest() async throws -> RainViewerManifest {
        guard let url = URL(string: "https://api.rainviewer.com/public/weather-maps.json") else {
            throw URLError(.badURL)
        }
        return try await get(RainViewerManifest.self, from: url)
    }

    /// Airline and route for a flight callsign such as "ELY354", from adsbdb.com.
    static func route(callsign: String) async throws -> FlightRoute? {
        guard let url = URL(string: "https://api.adsbdb.com/v0/callsign/\(callsign)") else { return nil }
        return try await get(RouteResponse.self, from: url).response.flightroute
    }

    /// Airline logo PNG by IATA code (e.g. "LY"), 240x80 pixels.
    static func logoData(airlineIATA: String) async throws -> Data {
        guard let url = URL(string: "https://pics.avs.io/240/80/\(airlineIATA).png") else {
            throw URLError(.badURL)
        }
        return try await data(from: url)
    }

    /// Joins the user-entered base URL and a path, tolerating a missing scheme or trailing slash.
    private static func url(_ base: String, _ path: String) -> URL? {
        var base = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard !base.isEmpty else { return nil }
        if !base.contains("://") { base = "http://" + base }
        return URL(string: base + "/" + path)
    }

    private static func get<T: Decodable>(_ type: T.Type, from url: URL) async throws -> T {
        try JSONDecoder().decode(T.self, from: await data(from: url))
    }

    private static func data(from url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.setValue("SkyTV/1.0 (personal tvOS app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw HTTPError(statusCode: http.statusCode)
        }
        return data
    }
}

struct HTTPError: LocalizedError {
    let statusCode: Int
    var errorDescription: String? { "HTTP \(statusCode)" }
}
