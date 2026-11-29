import MapKit
import UIKit

/// How one aircraft is drawn.
struct AircraftMarker {
    var shape: AircraftShape
    var color: UIColor
    var logo: UIImage?
    var label: String?
    var rotation: Double        // radians
    var isSelected: Bool
}

final class AircraftAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var marker: AircraftMarker

    init(coordinate: CLLocationCoordinate2D, marker: AircraftMarker) {
        self.coordinate = coordinate
        self.marker = marker
    }
}

/// A ship on the map.
final class VesselAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var shape: VesselShape
    var category: VesselCategory
    var label: String?          // nil: icon only
    var rotation: Double        // radians

    init(coordinate: CLLocationCoordinate2D, shape: VesselShape, category: VesselCategory, label: String?, rotation: Double) {
        self.coordinate = coordinate
        self.shape = shape
        self.category = category
        self.label = label
        self.rotation = rotation
    }
}

final class RingLabelAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let text: String

    init(coordinate: CLLocationCoordinate2D, text: String) {
        self.coordinate = coordinate
        self.text = text
    }
}

final class ReceiverAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D

    init(coordinate: CLLocationCoordinate2D) {
        self.coordinate = coordinate
    }
}

/// One paved runway, drawn end to end. `ends` are the two published ends of the pavement.
struct AirportRunway {
    let ends: [CLLocationCoordinate2D]

    /// Fields inside the antenna's coverage.
    ///
    /// LLBG, LLER, and LLHA are Israel AIP AD 2.12, AIRAC 6 Aug 2026. Where a threshold
    /// is displaced, the line uses the published runway ends so it follows the pavement.
    /// LLOV has no civil AD 2 (LLOV* is military). Its ends are OurAirports `runways.csv`
    /// (public domain), which still lists them as 02L/20R and 02R/20L; they are marked
    /// 03L/21R and 03R/21L. Each threshold is displaced 492 ft, and the end-to-end
    /// distance matches the published length, so these points are the pavement.
    static let all: [AirportRunway] = [
        // TLV / LLBG 03/21. Thresholds are the runway ends.
        // 315946.38N 0345309.89E — 320105.25N 0345400.81E
        AirportRunway(ends: [
            CLLocationCoordinate2D(latitude: 31.99621667, longitude: 34.88608056),
            CLLocationCoordinate2D(latitude: 32.01812500, longitude: 34.90022500),
        ]),
        // TLV / LLBG 08/26. Ends, not the inset thresholds
        // (THR 08 320046.29N 0345139.14E, THR 26 320103.83N 0345333.88E).
        // 320043.97N 0345124.02E — 320106.82N 0345353.47E
        AirportRunway(ends: [
            CLLocationCoordinate2D(latitude: 32.01221389, longitude: 34.85667222),
            CLLocationCoordinate2D(latitude: 32.01856111, longitude: 34.89818611),
        ]),
        // TLV / LLBG 12/30. THR 12 is also the runway end of 30; THR 30 is inset
        // (315959.88N 0345339.12E). 320051.14N 0345200.56E — 315958.21N 0345342.31E
        AirportRunway(ends: [
            CLLocationCoordinate2D(latitude: 32.01420556, longitude: 34.86682222),
            CLLocationCoordinate2D(latitude: 31.99950278, longitude: 34.89508611),
        ]),
        // ETM / LLER 01/19. Thresholds are the runway ends.
        // 294241.03N 0350034.77E — 294434.61N 0350106.55E
        AirportRunway(ends: [
            CLLocationCoordinate2D(latitude: 29.71139722, longitude: 35.00965833),
            CLLocationCoordinate2D(latitude: 29.74294722, longitude: 35.01848611),
        ]),
        // HFA / LLHA 15/33. Ends; both thresholds are displaced
        // (THR 15 324855.55N 0350229.26E, THR 33 324821.41N 0350244.14E).
        // 324857.04N 0350228.58E — 324817.81N 0350245.71E
        AirportRunway(ends: [
            CLLocationCoordinate2D(latitude: 32.81584444, longitude: 35.04127222),
            CLLocationCoordinate2D(latitude: 32.80494722, longitude: 35.04603056),
        ]),
        // VDA / LLOV 03L/21R (OurAirports 02L/20R). 29.930000, 34.929100 — 29.951700, 34.939200
        AirportRunway(ends: [
            CLLocationCoordinate2D(latitude: 29.930000, longitude: 34.929100),
            CLLocationCoordinate2D(latitude: 29.951700, longitude: 34.939200),
        ]),
        // VDA / LLOV 03R/21L (OurAirports 02R/20L). 29.927200, 34.931700 — 29.952200, 34.943300
        AirportRunway(ends: [
            CLLocationCoordinate2D(latitude: 29.927200, longitude: 34.931700),
            CLLocationCoordinate2D(latitude: 29.952200, longitude: 34.943300),
        ]),
    ]
}

/// Runway centerline. `isCasing` is the wider dark copy drawn under the white stroke.
final class RunwayPolyline: MKPolyline {
    var isCasing = false
}

extension VesselCategory {
    /// Cyan: cargo and tankers. Red: military and law enforcement. Magenta: passenger and civilian.
    /// None resembles the yellow aircraft or the sea and desert underneath.
    var uiColor: UIColor {
        switch self {
        case .commercial: UIColor(red: 0.2, green: 0.85, blue: 1, alpha: 1)
        case .military: UIColor(red: 1, green: 0.2, blue: 0.2, alpha: 1)
        case .civilian: UIColor(red: 1, green: 0.3, blue: 0.85, alpha: 1)
        }
    }
}

/// A ship's trail; fades from old to new in the ship's color. Remembers its newest point and
/// color so unchanged trails aren't redrawn.
final class VesselTrailPolyline: MKPolyline {
    var color = UIColor.white
    var end = CLLocationCoordinate2D()
}

/// A trail colored by altitude along its length; remembers its newest point so unchanged trails aren't redrawn.
final class TrailPolyline: MKPolyline {
    var colors: [UIColor] = []
    var end = CLLocationCoordinate2D()
}

/// Rain radar tiles. The URL template changes with each new frame, so it is read at load time.
/// RainViewer serves tiles only up to `RadarStore.maxZoom`, and MapKit draws nothing past an
/// overlay's maximumZ, so deeper tiles are cut out of their ancestor at that zoom and enlarged.
final class RadarTileOverlay: MKTileOverlay {
    var template: String
    private static let tileSide = 256

    init(template: String) {
        self.template = template
        super.init(urlTemplate: nil)
        tileSize = CGSize(width: Self.tileSide, height: Self.tileSide)
        canReplaceMapContent = false
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        let url = template
            .replacingOccurrences(of: "{z}", with: "\(path.z)")
            .replacingOccurrences(of: "{x}", with: "\(path.x)")
            .replacingOccurrences(of: "{y}", with: "\(path.y)")
        return URL(string: url) ?? URL(fileURLWithPath: "/")
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let depth = max(0, path.z - RadarStore.maxZoom)
        var source = path
        source.z = path.z - depth
        source.x = path.x >> depth
        source.y = path.y >> depth
        RadarTileCache.shared.data(for: url(forTilePath: source)) { data, error in
            guard let data, depth > 0 else { return result(data, error) }
            let parts = 1 << depth
            result(Self.enlarge(data, part: CGPoint(x: path.x % parts, y: path.y % parts), of: parts), nil)
        }
    }

    /// Cuts cell `part` out of a parts x parts grid over the tile and scales it to a full tile.
    private static func enlarge(_ data: Data, part: CGPoint, of parts: Int) -> Data? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let side = CGFloat(image.width) / CGFloat(parts)
        let crop = CGRect(x: part.x * side, y: part.y * side, width: side, height: side).integral
        guard let piece = image.cropping(to: crop) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let size = CGSize(width: tileSide, height: tileSide)
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            context.cgContext.interpolationQuality = .high
            UIImage(cgImage: piece).draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

/// One IMS radar frame stretched over its fixed area, the same way ims.gov.il's own Leaflet map
/// places it. Immutable: a new frame gets a new overlay, so background drawing never sees a swap.
final class RadarImageOverlay: NSObject, MKOverlay {
    // From RADAR_IMAGE_BOUNDS.IMSRadar in ims.gov.il's radar-satellite.controller.js.
    private static let north = 34.5318966003582659
    private static let south = 29.4468656950938161
    private static let west = 31.7662931774178858
    private static let east = 37.864813247553009

    let frame: RadarImage
    let coordinate = CLLocationCoordinate2D(latitude: (north + south) / 2, longitude: (west + east) / 2)
    let boundingMapRect: MKMapRect = {
        let topLeft = MKMapPoint(CLLocationCoordinate2D(latitude: north, longitude: west))
        let bottomRight = MKMapPoint(CLLocationCoordinate2D(latitude: south, longitude: east))
        return MKMapRect(x: topLeft.x, y: topLeft.y,
                         width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
    }()

    init(frame: RadarImage) { self.frame = frame }
}

final class RadarImageRenderer: MKOverlayRenderer {
    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        guard let overlay = overlay as? RadarImageOverlay, let image = overlay.frame.image.cgImage else { return }
        let rect = self.rect(for: overlay.boundingMapRect)
        context.saveGState()
        context.interpolationQuality = .high
        // The context's y axis points down; CGImage draws bottom-up, so flip it.
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }
}

/// Radar tiles by URL. Many enlarged tiles share one source tile, so requests for the same URL
/// are joined and the result kept in memory.
final class RadarTileCache: @unchecked Sendable {
    static let shared = RadarTileCache()
    typealias Completion = (Data?, Error?) -> Void

    private let cache = NSCache<NSURL, NSData>()
    private let lock = NSLock()
    private var waiting: [URL: [Completion]] = [:]

    private init() { cache.countLimit = 200 }

    func data(for url: URL, completion: @escaping Completion) {
        if let hit = cache.object(forKey: url as NSURL) { return completion(hit as Data, nil) }
        lock.lock()
        if waiting[url] != nil {
            waiting[url]?.append(completion)
            lock.unlock()
            return
        }
        waiting[url] = [completion]
        lock.unlock()
        URLSession.shared.dataTask(with: url) { [self] data, response, error in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let body = ok ? data : nil
            if let body { cache.setObject(body as NSData, forKey: url as NSURL) }
            lock.lock()
            let callbacks = waiting.removeValue(forKey: url) ?? []
            lock.unlock()
            let failure = body == nil ? (error ?? URLError(.badServerResponse)) : nil
            callbacks.forEach { $0(body, failure) }
        }.resume()
    }
}

/// Translucent black over the whole world, between the map imagery and what's drawn on it.
final class DimOverlay: NSObject, MKOverlay {
    let level: Int      // percent
    let coordinate = CLLocationCoordinate2D(latitude: 0, longitude: 0)
    let boundingMapRect = MKMapRect.world

    init(level: Int) {
        self.level = level
    }
}

final class DimRenderer: MKOverlayRenderer {
    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        context.setFillColor(UIColor.black.cgColor)
        context.fill(rect(for: mapRect))
    }
}

// MARK: - Views

/// Silhouettes as template images (tinted per aircraft), drawn once per shape and size.
@MainActor
enum AircraftIcons {
    private static var cache: [String: UIImage] = [:]

    static func image(for shape: AircraftShape, selected: Bool) -> UIImage {
        render(shape, selected: selected, outline: false)
    }

    /// The black outline that sits behind `image(for:selected:)`.
    static func outline(for shape: AircraftShape, selected: Bool) -> UIImage {
        render(shape, selected: selected, outline: true)
    }

    private static func render(_ shape: AircraftShape, selected: Bool, outline: Bool) -> UIImage {
        let key = "\(shape)-\(selected)-\(outline)"
        if let image = cache[key] { return image }
        let image = Silhouette.image(shape.parts, size: (selected ? 44 : 34) * shape.scale, outline: outline)
        cache[key] = image
        return image
    }
}

/// Draws a silhouette from unit-square paths, either filled (a template image, tinted when shown)
/// or as a black outline. The outline goes behind the fill, which covers the inner half of its
/// stroke, so exactly one pixel of black shows around the edge. Both share a canvas with room
/// for the stroke, so they line up when centered.
enum Silhouette {
    private static let visibleOutline: CGFloat = 1      // points; 1 pixel on a 1080p Apple TV
    private static let padding: CGFloat = 2

    static func image(_ parts: [CGPath], size: CGFloat, outline: Bool) -> UIImage {
        let canvas = CGSize(width: size + padding * 2, height: size + padding * 2)
        let image = UIGraphicsImageRenderer(size: canvas).image { context in
            let cg = context.cgContext
            cg.translateBy(x: padding, y: padding)
            cg.scaleBy(x: size, y: size)
            parts.forEach(cg.addPath)
            if outline {
                cg.setStrokeColor(UIColor.black.cgColor)
                cg.setLineWidth(visibleOutline * 2 / size)
                cg.setLineJoin(.round)
                cg.strokePath()
            } else {
                cg.fillPath()
            }
        }
        return outline ? image : image.withRenderingMode(.alwaysTemplate)
    }
}

/// Airline logos with a thin white outline traced around their shape, so dark logos
/// stand out on the map without a background box. Made once per airline.
@MainActor
enum OutlinedLogos {
    private static var cache: [String: UIImage] = [:]

    static func image(_ logo: UIImage, airline: String) -> UIImage {
        if let image = cache[airline] { return image }
        let width = logo.size.height * 0.05     // about 1.5 pt once scaled to the label height
        let canvas = CGSize(width: logo.size.width + 2 * width, height: logo.size.height + 2 * width)
        let rect = CGRect(origin: .zero, size: logo.size)

        // The logo's shape in solid white.
        let silhouette = UIGraphicsImageRenderer(size: logo.size).image { context in
            logo.draw(in: rect)
            UIColor.white.setFill()
            context.fill(rect, blendMode: .sourceIn)
        }
        // The silhouette stamped in a small circle around the logo, then the logo on top.
        let image = UIGraphicsImageRenderer(size: canvas).image { _ in
            for step in 0..<16 {
                let angle = CGFloat(step) * .pi / 8
                silhouette.draw(at: CGPoint(x: width + cos(angle) * width, y: width + sin(angle) * width))
            }
            logo.draw(at: CGPoint(x: width, y: width))
        }
        cache[airline] = image
        return image
    }
}

/// Rotated aircraft silhouette, a ring when selected, and underneath an optional airline logo and label.
final class AircraftAnnotationView: MKAnnotationView {
    static let reuseID = "aircraft"
    private static let size: CGFloat = 60

    private static let logoHeight: CGFloat = 28

    private let ring = UIView()
    private let outline = UIImageView()
    private let icon = UIImageView()
    private let logo = UIImageView()
    private let label = PaddedLabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)

        ring.frame = bounds
        ring.layer.cornerRadius = Self.size / 2
        ring.layer.borderColor = UIColor.white.cgColor
        ring.layer.borderWidth = 3

        outline.frame = bounds
        outline.contentMode = .center
        icon.frame = bounds
        icon.contentMode = .center
        icon.layer.shadowColor = UIColor.black.cgColor
        icon.layer.shadowOpacity = 1
        icon.layer.shadowRadius = 2
        icon.layer.shadowOffset = .zero

        logo.contentMode = .scaleAspectFit

        // No background: a dark glow keeps the text readable over any map.
        label.font = .monospacedSystemFont(ofSize: 18, weight: .bold)
        label.textColor = .white
        label.numberOfLines = 0
        label.textAlignment = .center
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 1
        label.layer.shadowRadius = 2.5
        label.layer.shadowOffset = .zero

        [ring, outline, icon, logo, label].forEach(addSubview)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func configure(_ marker: AircraftMarker) {
        icon.image = AircraftIcons.image(for: marker.shape, selected: marker.isSelected)
        icon.tintColor = marker.color
        icon.transform = CGAffineTransform(rotationAngle: marker.rotation)
        outline.image = AircraftIcons.outline(for: marker.shape, selected: marker.isSelected)
        outline.transform = icon.transform
        ring.isHidden = !marker.isSelected

        var top = bounds.height - 6
        logo.image = marker.logo
        logo.isHidden = marker.logo == nil
        if let image = marker.logo, image.size.height > 0 {
            let width = Self.logoHeight * image.size.width / image.size.height
            logo.frame = CGRect(x: (bounds.width - width) / 2, y: top, width: width, height: Self.logoHeight)
            top = logo.frame.maxY + 2
        }

        label.text = marker.label
        label.isHidden = marker.label == nil
        let size = label.intrinsicContentSize
        label.frame = CGRect(x: (bounds.width - size.width) / 2, y: top,
                             width: size.width, height: size.height)
        zPriority = marker.isSelected ? .max : .defaultUnselected
    }
}

/// Ship hulls as template images (tinted when shown), drawn once per shape.
@MainActor
enum VesselIcons {
    private static var cache: [VesselShape: UIImage] = [:]

    private static var outlines: [VesselShape: UIImage] = [:]

    static func image(for shape: VesselShape) -> UIImage {
        if let image = cache[shape] { return image }
        let image = Silhouette.image(shape.parts, size: 34 * shape.scale, outline: false)
        cache[shape] = image
        return image
    }

    /// The black outline that sits behind `image(for:)`.
    static func outline(for shape: VesselShape) -> UIImage {
        if let image = outlines[shape] { return image }
        let image = Silhouette.image(shape.parts, size: 34 * shape.scale, outline: true)
        outlines[shape] = image
        return image
    }
}

/// A ship: a silhouette pointing along its heading, colored by category; moving ships also show their name.
final class VesselAnnotationView: MKAnnotationView {
    static let reuseID = "vessel"
    private static let size: CGFloat = 60
    private let outline = UIImageView()
    private let icon = UIImageView()
    private let label = PaddedLabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
        outline.frame = bounds
        outline.contentMode = .center
        icon.frame = bounds
        icon.contentMode = .center
        icon.layer.shadowColor = UIColor.black.cgColor
        icon.layer.shadowOpacity = 1
        icon.layer.shadowRadius = 2
        icon.layer.shadowOffset = .zero

        label.font = .monospacedSystemFont(ofSize: 18, weight: .bold)
        label.textAlignment = .center
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 1
        label.layer.shadowRadius = 2.5
        label.layer.shadowOffset = .zero

        [outline, icon, label].forEach(addSubview)
        zPriority = .min    // ships never cover aircraft
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func configure(_ vessel: VesselAnnotation) {
        let color = vessel.category.uiColor
        icon.tintColor = color
        label.textColor = color
        icon.image = VesselIcons.image(for: vessel.shape)
        icon.transform = CGAffineTransform(rotationAngle: vessel.rotation)
        outline.image = VesselIcons.outline(for: vessel.shape)
        outline.transform = icon.transform
        label.text = vessel.label
        label.isHidden = vessel.label == nil
        let size = label.intrinsicContentSize
        label.frame = CGRect(x: (bounds.width - size.width) / 2, y: bounds.height - 6,
                             width: size.width, height: size.height)
    }
}

/// "25 nm" etc., sitting just above the ring's northern edge.
final class RingLabelView: MKAnnotationView {
    init(annotation: MKAnnotation, text: String) {
        super.init(annotation: annotation, reuseIdentifier: nil)
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 20)
        label.textColor = UIColor.white.withAlphaComponent(0.6)
        label.sizeToFit()
        frame = label.bounds
        addSubview(label)
        centerOffset = CGPoint(x: 0, y: -frame.height / 2)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
}

/// Home antenna. Same SF Symbol, point size, and weight as the original marker.
/// systemCyan read as black on the dark map, so the glyph is bright yellow, with a
/// soft shadow baked into the image so the thin strokes still show on pale ground.
final class ReceiverView: MKAnnotationView {
    private static let color = UIColor(red: 1, green: 0.93, blue: 0.22, alpha: 1)

    init(annotation: MKAnnotation) {
        super.init(annotation: annotation, reuseIdentifier: nil)
        let symbol = UIImage.SymbolConfiguration(pointSize: 30, weight: .regular)
        if let glyph = UIImage(systemName: "antenna.radiowaves.left.and.right", withConfiguration: symbol)?
            .withTintColor(Self.color, renderingMode: .alwaysOriginal) {
            let blur: CGFloat = 2
            let pad = blur * 3
            let canvas = CGSize(width: glyph.size.width + pad * 2, height: glyph.size.height + pad * 2)
            let format = UIGraphicsImageRendererFormat()
            format.opaque = false
            format.scale = glyph.scale
            image = UIGraphicsImageRenderer(size: canvas, format: format).image { renderer in
                renderer.cgContext.setShadow(offset: .zero, blur: blur, color: UIColor.black.cgColor)
                glyph.draw(at: CGPoint(x: pad, y: pad))
            }
        }
        // Above unselected aircraft; a selected aircraft still wins.
        zPriority = .defaultSelected
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
}

final class PaddedLabel: UILabel {
    private let insets = UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right,
                      height: size.height + insets.top + insets.bottom)
    }
}
