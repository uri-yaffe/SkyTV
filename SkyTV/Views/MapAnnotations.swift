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

/// An airport marker. `coordinate` is the aerodrome reference point.
struct Airport {
    let iata: String
    let coordinate: CLLocationCoordinate2D

    /// Fields inside the antenna's coverage.
    /// TLV and ETM are Israel AIP ARPs (320034N 0345308E, 294338N 0350051E).
    /// HFA and VDA are surveyed reference points on the field.
    /// Ovda (VDA) no longer takes civil flights; Ramon replaced it in 2019.
    static let all: [Airport] = [
        Airport(iata: "TLV", coordinate: CLLocationCoordinate2D(latitude: 32.009444, longitude: 34.885556)),
        Airport(iata: "ETM", coordinate: CLLocationCoordinate2D(latitude: 29.727222, longitude: 35.014167)),
        Airport(iata: "HFA", coordinate: CLLocationCoordinate2D(latitude: 32.810219, longitude: 35.043719)),
        Airport(iata: "VDA", coordinate: CLLocationCoordinate2D(latitude: 29.940300, longitude: 34.935799)),
    ]
}

final class AirportAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let code: String

    init(airport: Airport) {
        coordinate = airport.coordinate
        code = airport.iata
    }
}

/// A trail colored by altitude along its length; remembers its newest point so unchanged trails aren't redrawn.
final class TrailPolyline: MKPolyline {
    var colors: [UIColor] = []
    var end = CLLocationCoordinate2D()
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
        let size = (selected ? 44 : 34) * shape.scale
        let key = "\(shape)-\(selected)"
        if let image = cache[key] { return image }
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { context in
            let cg = context.cgContext
            cg.scaleBy(x: size, y: size)
            for part in shape.parts {
                cg.addPath(part)
                cg.fillPath()
            }
        }.withRenderingMode(.alwaysTemplate)
        cache[key] = image
        return image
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

        [ring, icon, logo, label].forEach(addSubview)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func configure(_ marker: AircraftMarker) {
        icon.image = AircraftIcons.image(for: marker.shape, selected: marker.isSelected)
        icon.tintColor = marker.color
        icon.transform = CGAffineTransform(rotationAngle: marker.rotation)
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

/// Home antenna: a gold badge with a white rim and a glow, large enough to see from the couch.
/// The previous marker was a thin cyan antenna symbol, which read as black on the dark map.
final class ReceiverView: MKAnnotationView {
    /// One flat color, so every layer of the symbol stays dark against the gold fill.
    private static let glyph: UIImage? = {
        let symbol = UIImage.SymbolConfiguration(pointSize: 28, weight: .bold)
        guard let image = UIImage(systemName: "antenna.radiowaves.left.and.right", withConfiguration: symbol) else { return nil }
        let tint = UIColor(white: 0.08, alpha: 1)
        let rect = CGRect(origin: .zero, size: image.size)
        return UIGraphicsImageRenderer(size: image.size).image { renderer in
            renderer.cgContext.setFillColor(tint.cgColor)
            renderer.cgContext.fill(rect)
            image.withRenderingMode(.alwaysOriginal).draw(in: rect, blendMode: .destinationIn, alpha: 1)
        }
    }()

    init(annotation: MKAnnotation) {
        super.init(annotation: annotation, reuseIdentifier: nil)
        let fill = MapBadge.antennaFill
        let badge = MapBadge.circle(diameter: 50, fill: fill, glyph: Self.glyph)
        frame = CGRect(origin: .zero, size: badge.size)
        let icon = UIImageView(image: badge)
        icon.frame = bounds
        MapBadge.applyGlow(icon, color: fill)
        addSubview(icon)
        // Above unselected aircraft; a selected aircraft still wins.
        zPriority = .defaultSelected
        clipsToBounds = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
}

/// Airport: same rim-and-glow treatment as the antenna, as a cyan diamond with its IATA code.
final class AirportAnnotationView: MKAnnotationView {
    init(annotation: MKAnnotation, code: String) {
        super.init(annotation: annotation, reuseIdentifier: nil)
        let fill = MapBadge.airportFill
        let badge = MapBadge.diamond(diameter: 28, fill: fill)
        let icon = UIImageView(image: badge)
        icon.frame = CGRect(origin: .zero, size: badge.size)
        MapBadge.applyGlow(icon, color: fill)

        let label = UILabel()
        label.text = code
        label.font = .monospacedSystemFont(ofSize: 22, weight: .bold)
        label.textColor = .white
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 1
        label.layer.shadowRadius = 3
        label.layer.shadowOffset = .zero
        label.sizeToFit()

        let width = max(badge.size.width, label.bounds.width)
        label.frame.origin = CGPoint(x: (width - label.bounds.width) / 2, y: badge.size.height + 2)
        icon.frame.origin.x = (width - badge.size.width) / 2
        frame = CGRect(x: 0, y: 0, width: width, height: label.frame.maxY)
        addSubview(icon)
        addSubview(label)
        // The diamond, not the label under it, sits on the aerodrome.
        centerOffset = CGPoint(x: 0, y: (frame.height - badge.size.height) / 2)
        // Above unselected aircraft so the code stays readable in traffic; a selected aircraft still wins.
        zPriority = .defaultSelected
        clipsToBounds = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
}

/// Bright fill, white rim, dark edge. Readable on the dark map and on satellite.
private enum MapBadge {
    static let antennaFill = UIColor(red: 1, green: 0.84, blue: 0.05, alpha: 1)
    static let airportFill = UIColor(red: 0.15, green: 0.86, blue: 1, alpha: 1)

    static func applyGlow(_ view: UIView, color: UIColor) {
        view.layer.shadowColor = color.cgColor
        view.layer.shadowOpacity = 1
        view.layer.shadowRadius = 10
        view.layer.shadowOffset = .zero
    }

    static func circle(diameter: CGFloat, fill: UIColor, glyph: UIImage?) -> UIImage {
        image(diameter: diameter, fill: fill, glyph: glyph) { context, rect in
            context.fillEllipse(in: rect)
        }
    }

    static func diamond(diameter: CGFloat, fill: UIColor) -> UIImage {
        image(diameter: diameter, fill: fill, glyph: nil) { context, rect in
            context.addPath(diamondPath(in: rect))
            context.fillPath()
        }
    }

    private static func diamondPath(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        path.closeSubpath()
        return path
    }

    private static func image(diameter: CGFloat, fill: UIColor, glyph: UIImage?,
                              shape: (CGContext, CGRect) -> Void) -> UIImage {
        let rim: CGFloat = 3.5
        let edge: CGFloat = 4
        let pad: CGFloat = 1     // keeps the outer edge from being clipped at the image bounds
        let side = diameter + 2 * (rim + edge + pad)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { renderer in
            let context = renderer.cgContext
            let center = CGPoint(x: side / 2, y: side / 2)
            func box(_ extra: CGFloat) -> CGRect {
                let length = diameter + 2 * extra
                return CGRect(x: center.x - length / 2, y: center.y - length / 2, width: length, height: length)
            }

            context.setFillColor(UIColor(white: 0.05, alpha: 1).cgColor)
            shape(context, box(rim + edge))
            context.setFillColor(UIColor.white.cgColor)
            shape(context, box(rim))
            context.setFillColor(fill.cgColor)
            shape(context, box(0))

            guard let glyph, glyph.size.width > 0, glyph.size.height > 0 else { return }
            let maxSide = diameter * 0.62
            let scale = min(maxSide / glyph.size.width, maxSide / glyph.size.height)
            let fitted = CGSize(width: glyph.size.width * scale, height: glyph.size.height * scale)
            glyph.draw(in: CGRect(x: center.x - fitted.width / 2, y: center.y - fitted.height / 2,
                                  width: fitted.width, height: fitted.height))
        }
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
