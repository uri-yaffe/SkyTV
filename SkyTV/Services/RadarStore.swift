import Foundation
import Observation

/// Rain radar from RainViewer's free public API: a manifest lists the recent radar frames
/// (past two hours, every 10 minutes), and each frame is a set of 256 px map tiles.
/// Personal, non-commercial use; "Weather data by RainViewer" must stay on screen.
@MainActor
@Observable
final class RadarStore {
    /// The free tier serves tiles up to this zoom; MapKit enlarges them beyond it.
    static let maxZoom = 7
    static let attribution = "Weather data by RainViewer"
    private static let refreshInterval: Duration = .seconds(300)

    private(set) var status: FeedStatus = .off
    /// Tile URL template of the newest frame, with {z}/{x}/{y}; nil until the first manifest arrives.
    private(set) var tileTemplate: String?
    /// When the newest frame was recorded.
    private(set) var frameTime: Date?

    /// Reloads the manifest every few minutes until cancelled, and clears the layer when it stops.
    func run() async {
        status = .connecting
        while !Task.isCancelled {
            do {
                let manifest = try await FeedClient.rainViewerManifest()
                if let frame = manifest.radar?.past.last {
                    tileTemplate = Self.template(host: manifest.host, path: frame.path)
                    frameTime = Date(timeIntervalSince1970: TimeInterval(frame.time))
                    status = .live
                } else {
                    status = .failed("No radar frames")
                }
            } catch {
                if Task.isCancelled { break }
                status = .failed(error.localizedDescription)
            }
            try? await Task.sleep(for: Self.refreshInterval)
        }
        status = .off
        tileTemplate = nil
        frameTime = nil
    }

    /// {host}{path}/{size}/{z}/{x}/{y}/{color}/{smooth}_{snow}.png. Color 2 is the blue-to-red
    /// scheme, smoothed, without snow coloring.
    static func template(host: String, path: String) -> String {
        "\(host)\(path)/256/{z}/{x}/{y}/2/1_0.png"
    }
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
