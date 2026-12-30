import Foundation
import Observation
import UIKit

/// What the radar layer draws: one IMS image over Israel, or RainViewer's world tiles.
enum RadarLayer: Equatable {
    case image(RadarImage)
    case tiles(String)          // URL template with {z}/{x}/{y}
}

/// One IMS radar frame. Frames are compared by file, so an unchanged frame isn't redrawn.
struct RadarImage: Equatable {
    let file: String
    let image: UIImage

    static func == (lhs: RadarImage, rhs: RadarImage) -> Bool { lhs.file == rhs.file }
}

/// Rain radar. The main source is the Israel Meteorological Service: a 940 px PNG covering
/// Israel and its neighbours, a new frame every 5 minutes, read from the JSON behind
/// ims.gov.il's radar page (not an official API, so it may change). When IMS fails or has
/// no fresh frame, RainViewer's free public tiles are used instead (personal, non-commercial
/// use; its credit must stay on screen).
@MainActor
@Observable
final class RadarStore {
    enum Source { case ims, rainViewer }

    /// RainViewer's free tier serves tiles up to this zoom; RadarTileOverlay enlarges them beyond it.
    nonisolated static let maxZoom = 7
    private static let refreshInterval: Duration = .seconds(300)
    /// IMS frames older than this count as missing (the radar may be down), and RainViewer is used.
    private static let maxIMSAge: TimeInterval = 30 * 60

    private(set) var status: FeedStatus = .off
    private(set) var layer: RadarLayer?
    private(set) var source: Source?
    /// When the shown frame was recorded.
    private(set) var frameTime: Date?
    /// When a new frame last appeared on the map (not when it was recorded). Drives the
    /// on-screen stopwatch, which restarts at 00:00 each time this changes.
    private(set) var updatedAt: Date?

    var attribution: String {
        source == .rainViewer ? "Weather data by RainViewer" : "Radar: Israel Meteorological Service"
    }

    /// Reloads the newest frame every few minutes until cancelled, and clears the layer when it stops.
    func run() async {
        status = .connecting
        while !Task.isCancelled {
            do {
                try await loadIMS()
                status = .live
            } catch {
                if Task.isCancelled { break }
                do {
                    try await loadRainViewer()
                    status = .live
                } catch {
                    if Task.isCancelled { break }
                    status = .failed(error.localizedDescription)
                }
            }
            try? await Task.sleep(for: Self.refreshInterval)
        }
        status = .off
        layer = nil
        source = nil
        frameTime = nil
        updatedAt = nil
    }

    private func loadIMS() async throws {
        let manifest = try await FeedClient.imsRadarManifest()
        guard manifest.data.rain_radar_is_active != "0" else { throw RadarError.imsInactive }
        // Only frames whose file ends in "_0.png" are valid, as on the IMS site.
        guard let frame = manifest.data.types.IMSRadar?.last(where: { $0.file_name.hasSuffix("_0.png") }),
              let time = frame.time, Date().timeIntervalSince(time) < Self.maxIMSAge
        else { throw RadarError.imsNoFrame }
        if source == .ims, case .image(let shown) = layer, shown.file == frame.file_name { return }
        let data = try await FeedClient.imsData(path: frame.file_name)
        guard let image = UIImage(data: data) else { throw RadarError.imsNoFrame }
        layer = .image(RadarImage(file: frame.file_name, image: image))
        source = .ims
        frameTime = time
        updatedAt = Date()
    }

    private func loadRainViewer() async throws {
        let manifest = try await FeedClient.rainViewerManifest()
        guard let frame = manifest.radar?.past.last else { throw RadarError.rainViewerNoFrame }
        let newLayer = RadarLayer.tiles(Self.template(host: manifest.host, path: frame.path))
        // RainViewer is reloaded every few minutes even when its newest frame hasn't changed,
        // so only a different frame restarts the stopwatch.
        if newLayer != layer { updatedAt = Date() }
        layer = newLayer
        source = .rainViewer
        frameTime = Date(timeIntervalSince1970: TimeInterval(frame.time))
    }

    /// {host}{path}/{size}/{z}/{x}/{y}/{color}/{smooth}_{snow}.png. Color 2 is the blue-to-red
    /// scheme, smoothed, without snow coloring.
    static func template(host: String, path: String) -> String {
        "\(host)\(path)/256/{z}/{x}/{y}/2/1_0.png"
    }
}

enum RadarError: LocalizedError {
    case imsInactive, imsNoFrame, rainViewerNoFrame

    var errorDescription: String? {
        switch self {
        case .imsInactive: "IMS radar is off"
        case .imsNoFrame: "No recent IMS radar frame"
        case .rainViewerNoFrame: "No radar frames"
        }
    }
}

/// ims.gov.il/he/radar_satellite: recent radar and satellite frames for the site's radar page.
struct IMSRadarManifest: Decodable {
    struct Frame: Decodable {
        let forecast_time: String       // "2026-11-29 18:30:00", Israel time
        let file_name: String           // site-relative path of the PNG

        private static let parser: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "Asia/Jerusalem")
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            return formatter
        }()

        var time: Date? { Self.parser.date(from: forecast_time) }
    }

    struct Types: Decodable {
        let IMSRadar: [Frame]?
    }

    struct Payload: Decodable {
        let rain_radar_is_active: String?
        let types: Types
    }

    let data: Payload
}

/// weather-maps.json. `path` is used exactly as sent: its format has changed between API versions.
struct RainViewerManifest: Decodable {
    struct Frame: Decodable {
        let time: Int
        let path: String
    }

    struct Radar: Decodable {
        let past: [Frame]
    }

    let host: String
    let radar: Radar?
}
