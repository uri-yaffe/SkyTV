import MapKit
import SwiftUI

/// The map, built on MKMapView because SwiftUI's Map can't show custom tiles.
/// Display only: the remote drives `region` from ContentView.
struct AircraftMapView: UIViewRepresentable {
    let aircraft: [Aircraft]
    let vessels: [Vessel]
    let radar: RadarLayer?              // nil: radar layer off
    let receiver: CLLocationCoordinate2D
    let region: MKCoordinateRegion
    let selectedID: String?
    let style: MapStyleOption
    let colorOption: AircraftColorOption
    let labelFields: LabelFields
    let routes: [String: FlightRoute]   // by callsign
    let logos: [String: UIImage]        // by airline IATA code
    let dimLevel: Int                   // percent; darkens the map under the aircraft

    func makeCoordinator() -> MapCoordinator { MapCoordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.isUserInteractionEnabled = false
        map.overrideUserInterfaceStyle = .dark
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.update(map, with: self)
    }
}

/// Keeps the MKMapView's overlays and annotations in sync with the SwiftUI state.
@MainActor
final class MapCoordinator: NSObject, MKMapViewDelegate {
    /// Range ring radii in nautical miles.
    private static let rings: [Double] = [25, 50, 100, 150, 200]

    private var style: MapStyleOption?
    private var tileOverlays: [MKTileOverlay] = []
    private var lastRegion: MKCoordinateRegion?
    private var receiver: CLLocationCoordinate2D?
    private var receiverItems: (overlays: [MKOverlay], annotations: [MKAnnotation]) = ([], [])
    private var runwaysAdded = false
    private var planes: [String: AircraftAnnotation] = [:]
    private var trails: [String: TrailPolyline] = [:]
    private var ships: [Int: VesselAnnotation] = [:]
    private var vesselTrails: [Int: VesselTrailPolyline] = [:]
    private var dimOverlay: DimOverlay?
    private var radarOverlay: MKOverlay?
    private var radarLayer: RadarLayer?

    func update(_ map: MKMapView, with view: AircraftMapView) {
        applyStyle(view.style, to: map)
        applyDim(view.dimLevel, to: map)
        applyRadar(view.radar, to: map)
        applyRegion(view.region, to: map)
        applyRunways(to: map)
        applyReceiver(view.receiver, to: map)
        applyVessels(view.vessels, to: map)
        applyAircraft(view, to: map)
    }

    // MARK: - Sync

    private func applyStyle(_ newStyle: MapStyleOption, to map: MKMapView) {
        guard newStyle != style else { return }
        style = newStyle
        map.removeOverlays(tileOverlays)
        tileOverlays = []
        switch newStyle {
        case .darkGray:
            // Inserted at the bottom, in order, so runways, rings, and trails stay on top.
            for (index, url) in MapStyleOption.darkGrayTileURLs.enumerated() {
                let tiles = MKTileOverlay(urlTemplate: url)
                tiles.canReplaceMapContent = true
                tiles.maximumZ = 16
                map.insertOverlay(tiles, at: index, level: .aboveLabels)
                tileOverlays.append(tiles)
            }
        case .appleDark:
            let config = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
            config.pointOfInterestFilter = .excludingAll
            map.preferredConfiguration = config
        case .satellite:
            map.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        case .satelliteLabels:
            let config = MKHybridMapConfiguration(elevationStyle: .flat)
            config.pointOfInterestFilter = .excludingAll
            map.preferredConfiguration = config
        }
    }

    private func applyDim(_ level: Int, to map: MKMapView) {
        guard level != dimOverlay?.level ?? 0 else { return }
        if let dimOverlay { map.removeOverlay(dimOverlay) }
        dimOverlay = nil
        guard level > 0 else { return }
        // Just above the map tiles, below runways, rings, and trails; annotations always draw above overlays.
        let overlay = DimOverlay(level: level)
        map.insertOverlay(overlay, at: tileOverlays.count, level: .aboveLabels)
        dimOverlay = overlay
    }

    /// The radar sits just above the map and the dimming, so it stays bright, and below runways,
    /// rings and trails. A new RainViewer frame swaps the URL in place and reloads the tiles; a new
    /// IMS frame gets a new overlay, added before the old one is removed so the radar never blinks.
    private func applyRadar(_ layer: RadarLayer?, to map: MKMapView) {
        guard layer != radarLayer else { return }
        radarLayer = layer
        let old = radarOverlay
        switch layer {
        case nil:
            radarOverlay = nil
        case .tiles(let template):
            if let tiles = old as? RadarTileOverlay {
                tiles.template = template
                (map.renderer(for: tiles) as? MKTileOverlayRenderer)?.reloadData()
                return
            }
            radarOverlay = RadarTileOverlay(template: template)
        case .image(let frame):
            radarOverlay = RadarImageOverlay(frame: frame)
        }
        if let radarOverlay {
            map.insertOverlay(radarOverlay, at: tileOverlays.count + (dimOverlay == nil ? 0 : 1), level: .aboveLabels)
        }
        if let old { map.removeOverlay(old) }
    }

    private func applyRegion(_ region: MKCoordinateRegion, to map: MKMapView) {
        if let last = lastRegion,
           last.center.latitude == region.center.latitude,
           last.center.longitude == region.center.longitude,
           last.span.latitudeDelta == region.span.latitudeDelta {
            return
        }
        map.setRegion(region, animated: lastRegion != nil)
        lastRegion = region
    }

    private func applyRunways(to map: MKMapView) {
        guard !runwaysAdded else { return }
        runwaysAdded = true
        // Casings first, then every white stroke, so a crossing runway doesn't cut a dark gap.
        let casings = AirportRunway.all.map { runway -> RunwayPolyline in
            let line = RunwayPolyline(coordinates: runway.ends, count: runway.ends.count)
            line.isCasing = true
            return line
        }
        let strokes = AirportRunway.all.map { runway in
            RunwayPolyline(coordinates: runway.ends, count: runway.ends.count)
        }
        map.addOverlays(casings + strokes, level: .aboveLabels)
    }

    private func applyReceiver(_ location: CLLocationCoordinate2D, to map: MKMapView) {
        if let receiver, receiver.latitude == location.latitude, receiver.longitude == location.longitude {
            return
        }
        receiver = location
        map.removeOverlays(receiverItems.overlays)
        map.removeAnnotations(receiverItems.annotations)

        let circles = Self.rings.map { MKCircle(center: location, radius: $0 * metersPerNM) }
        var annotations: [MKAnnotation] = Self.rings.map {
            RingLabelAnnotation(coordinate: location.moved(northNM: $0), text: "\(Int($0)) nm")
        }
        annotations.append(ReceiverAnnotation(coordinate: location))
        map.addOverlays(circles, level: .aboveLabels)
        map.addAnnotations(annotations)
        receiverItems = (circles, annotations)
    }

    private func applyAircraft(_ view: AircraftMapView, to map: MKMapView) {
        let visible = view.aircraft.filter { $0.coordinate != nil }
        let ids = Set(visible.map(\.id))

        for (id, annotation) in planes where !ids.contains(id) {
            map.removeAnnotation(annotation)
            planes[id] = nil
        }
        for (id, trail) in trails where !ids.contains(id) {
            map.removeOverlay(trail)
            trails[id] = nil
        }

        for plane in visible {
            guard let coordinate = plane.coordinate else { continue }
            let isSelected = plane.id == view.selectedID
            let color = UIColor(plane.markerColor(view.colorOption))
            let route = plane.callsign.flatMap { view.routes[$0] }
            let logo = view.labelFields.logo
                ? route?.airline?.iata.flatMap { iata in view.logos[iata].map { OutlinedLogos.image($0, airline: iata) } }
                : nil
            let marker = AircraftMarker(
                shape: plane.shape,
                color: color,
                logo: logo,
                label: plane.labelText(view.labelFields, route: route?.shortText)
                    ?? (isSelected ? plane.displayName : nil),
                rotation: plane.mapIconRotation.radians,
                isSelected: isSelected
            )

            if let annotation = planes[plane.id] {
                annotation.coordinate = coordinate
                annotation.marker = marker
                (map.view(for: annotation) as? AircraftAnnotationView)?.configure(marker)
            } else {
                let annotation = AircraftAnnotation(coordinate: coordinate, marker: marker)
                planes[plane.id] = annotation
                map.addAnnotation(annotation)
            }
            updateTrail(for: plane, on: map)
        }
    }

    private func applyVessels(_ vessels: [Vessel], to map: MKMapView) {
        let ids = Set(vessels.map(\.id))
        for (id, annotation) in ships where !ids.contains(id) {
            map.removeAnnotation(annotation)
            ships[id] = nil
        }
        for (id, trail) in vesselTrails where !ids.contains(id) {
            map.removeOverlay(trail)
            vesselTrails[id] = nil
        }
        for vessel in vessels {
            guard let coordinate = vessel.coordinate else { continue }
            let rotation = (vessel.rotationDegrees ?? 0) * .pi / 180
            if let annotation = ships[vessel.id] {
                annotation.coordinate = coordinate
                annotation.shape = vessel.shape
                annotation.category = vessel.category
                annotation.label = vessel.mapLabel
                annotation.rotation = rotation
                (map.view(for: annotation) as? VesselAnnotationView)?.configure(annotation)
            } else {
                let annotation = VesselAnnotation(coordinate: coordinate, shape: vessel.shape, category: vessel.category, label: vessel.mapLabel, rotation: rotation)
                ships[vessel.id] = annotation
                map.addAnnotation(annotation)
            }
            updateVesselTrail(for: vessel, on: map)
        }
    }

    private func updateVesselTrail(for vessel: Vessel, on map: MKMapView) {
        let old = vesselTrails[vessel.id]
        guard vessel.trail.count > 1, let end = vessel.trail.last?.coordinate else {
            if let old { map.removeOverlay(old) }
            vesselTrails[vessel.id] = nil
            return
        }
        let color = vessel.category.uiColor
        if let old, old.pointCount == vessel.trail.count, old.color == color,
           old.end.latitude == end.latitude, old.end.longitude == end.longitude {
            return
        }
        let trail = VesselTrailPolyline(coordinates: vessel.trail.map(\.coordinate), count: vessel.trail.count)
        trail.color = color
        trail.end = end
        if let old { map.removeOverlay(old) }
        map.addOverlay(trail, level: .aboveLabels)
        vesselTrails[vessel.id] = trail
    }

    private func updateTrail(for plane: Aircraft, on map: MKMapView) {
        let old = trails[plane.id]
        guard plane.trail.count > 1, let end = plane.trail.last?.coordinate else {
            if let old { map.removeOverlay(old) }
            trails[plane.id] = nil
            return
        }
        if let old, old.end.latitude == end.latitude, old.end.longitude == end.longitude {
            return
        }
        let coordinates = plane.trail.map(\.coordinate)
        let trail = TrailPolyline(coordinates: coordinates, count: coordinates.count)
        trail.colors = plane.trailColors.map { UIColor($0) }
        trail.end = end
        if let old { map.removeOverlay(old) }
        map.addOverlay(trail, level: .aboveLabels)
        trails[plane.id] = trail
    }

    // MARK: - MKMapViewDelegate

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        switch annotation {
        case let plane as AircraftAnnotation:
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: AircraftAnnotationView.reuseID)
                as? AircraftAnnotationView
                ?? AircraftAnnotationView(annotation: plane, reuseIdentifier: AircraftAnnotationView.reuseID)
            view.annotation = plane
            view.configure(plane.marker)
            return view
        case let ship as VesselAnnotation:
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: VesselAnnotationView.reuseID)
                as? VesselAnnotationView
                ?? VesselAnnotationView(annotation: ship, reuseIdentifier: VesselAnnotationView.reuseID)
            view.annotation = ship
            view.configure(ship)
            return view
        case let ring as RingLabelAnnotation:
            return RingLabelView(annotation: ring, text: ring.text)
        case is ReceiverAnnotation:
            return ReceiverView(annotation: annotation)
        default:
            return nil
        }
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        switch overlay {
        case let dim as DimOverlay:
            let renderer = DimRenderer(overlay: dim)
            renderer.alpha = CGFloat(dim.level) / 100
            return renderer
        case let radar as RadarTileOverlay:
            let renderer = MKTileOverlayRenderer(tileOverlay: radar)
            renderer.alpha = 0.75
            return renderer
        case let radar as RadarImageOverlay:
            let renderer = RadarImageRenderer(overlay: radar)
            renderer.alpha = 0.75
            return renderer
        case let tiles as MKTileOverlay:
            return MKTileOverlayRenderer(tileOverlay: tiles)
        case let trail as VesselTrailPolyline:
            // Fades in from the oldest point to the newest.
            let renderer = MKGradientPolylineRenderer(polyline: trail)
            let last = CGFloat(max(trail.pointCount - 1, 1))
            let steps = (0..<trail.pointCount).map { CGFloat($0) / last }
            renderer.setColors(steps.map { trail.color.withAlphaComponent(0.15 + 0.75 * $0) }, locations: steps)
            renderer.lineWidth = 3
            return renderer
        case let trail as TrailPolyline:
            // One color per point, spaced evenly along the line.
            let renderer = MKGradientPolylineRenderer(polyline: trail)
            let last = CGFloat(max(trail.colors.count - 1, 1))
            renderer.setColors(trail.colors.map { $0.withAlphaComponent(0.85) },
                               locations: trail.colors.indices.map { CGFloat($0) / last })
            renderer.lineWidth = 3
            return renderer
        case let runway as RunwayPolyline:
            // Screen points, not meters: a real 45 m runway is sub-pixel at the usual zoom.
            let renderer = MKPolylineRenderer(polyline: runway)
            renderer.lineCap = .butt
            if runway.isCasing {
                renderer.strokeColor = UIColor(white: 0, alpha: 0.8)
                renderer.lineWidth = 13
            } else {
                renderer.strokeColor = UIColor.white
                renderer.lineWidth = 8
            }
            return renderer
        case let circle as MKCircle:
            let renderer = MKCircleRenderer(circle: circle)
            renderer.strokeColor = UIColor.white.withAlphaComponent(0.25)
            renderer.lineWidth = 1.5
            return renderer
        default:
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}
