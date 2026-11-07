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

final class ReceiverView: MKAnnotationView {
    init(annotation: MKAnnotation) {
        super.init(annotation: annotation, reuseIdentifier: nil)
        let symbol = UIImage.SymbolConfiguration(pointSize: 30, weight: .regular)
        image = UIImage(systemName: "antenna.radiowaves.left.and.right", withConfiguration: symbol)?
            .withTintColor(.systemCyan, renderingMode: .alwaysOriginal)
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
