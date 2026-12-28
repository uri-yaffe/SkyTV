import MapKit
import SwiftUI

#if os(iOS)
/// Main screen for iOS: full-screen map with touch gestures.
struct ContentView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AircraftStore.self) private var store
    @Environment(VesselStore.self) private var vesselStore
    @Environment(RadarStore.self) private var radarStore
    @Environment(FlightInfoStore.self) private var flightInfo

    @State private var camera = CameraState.saved() ?? CameraState()
    @State private var selectedID: String?
    @State private var showList = false
    @State private var showSettings = false
    @State private var userLocation: CLLocationCoordinate2D?

    private var selected: Aircraft? { selectedID.flatMap { store.aircraft[$0] } }

    var body: some View {
        ZStack {
            AircraftMapViewiOS(
                aircraft: mapAircraft,
                vessels: mapVessels,
                radar: settings.radarEnabled ? radarStore.layer : nil,
                receiver: store.receiverLocation,
                camera: $camera,
                selectedID: $selectedID,
                style: settings.mapStyle,
                colorOption: settings.aircraftColor,
                labelFields: settings.labelFields,
                routes: flightInfo.routes,
                logos: flightInfo.logos,
                dimLevel: settings.dimLevel,
                onTapAircraft: selectAircraft,
                onUserLocation: { userLocation = $0 }
            )
            .ignoresSafeArea()

            overlays
        }
        .task(id: settings.receiverURL) {
            await store.pollLocal(baseURL: settings.receiverURL)
        }
        .task(id: openWatersKey) {
            if let url = FeedClient.openWatersURL(center: store.receiverLocation, radiusNM: settings.adsbfiRadiusNM),
               openWatersKey != nil {
                await vesselStore.runOpenWaters(url: url)
            }
        }
        .task(id: settings.radarEnabled) {
            if settings.radarEnabled { await radarStore.run() }
        }
        .task(id: vesselKey) {
            if vesselKey != nil {
                await vesselStore.run(apiKey: settings.effectiveAISKey, center: store.receiverLocation,
                                      radiusNM: settings.adsbfiRadiusNM)
            }
        }
        .task(id: openFeedURL(.adsbfi)) {
            if let url = openFeedURL(.adsbfi) { await store.pollOpenFeed(.adsbfi, url: url) }
        }
        .task(id: openFeedURL(.airplanesLive)) {
            if let url = openFeedURL(.airplanesLive) { await store.pollOpenFeed(.airplanesLive, url: url) }
        }
        .task(id: openFeedURL(.adsbLol)) {
            if let url = openFeedURL(.adsbLol) { await store.pollOpenFeed(.adsbLol, url: url) }
        }
        .onChange(of: receiverKey) { recenter() }
        .onChange(of: camera.values) { camera.save() }
        .onChange(of: Set(store.aircraft.values.compactMap(\.callsign)), initial: true) { _, callsigns in
            flightInfo.request(callsigns)
        }
        .onAppear {
            if CameraState.saved() == nil { recenter() }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    private var mapAircraft: [Aircraft] { store.positionedAircraft.filter(isShown) }

    private func isShown(_ plane: Aircraft) -> Bool {
        !settings.hideStationary || !plane.isStationary || plane.id == selectedID
    }

    private var mapVessels: [Vessel] {
        guard settings.vesselsEnabled else { return [] }
        return vesselStore.positionedVessels
    }

    private var openWatersKey: String? {
        guard settings.vesselsEnabled, settings.openWatersEnabled else { return nil }
        let center = store.receiverLocation
        return "\(center.latitude),\(center.longitude)|\(settings.adsbfiRadiusNM)"
    }

    private var vesselKey: String? {
        guard settings.vesselsEnabled, !settings.effectiveAISKey.isEmpty else { return nil }
        let center = store.receiverLocation
        return "\(settings.effectiveAISKey)|\(center.latitude),\(center.longitude)|\(settings.adsbfiRadiusNM)"
    }

    private func openFeedURL(_ source: Aircraft.Source) -> URL? {
        guard settings.isEnabled(source) else { return nil }
        return FeedClient.openFeedURL(source, center: store.receiverLocation, radiusNM: settings.adsbfiRadiusNM)
    }

    private var receiverKey: String {
        "\(store.receiverLocation.latitude),\(store.receiverLocation.longitude)"
    }

    private func selectAircraft(_ plane: Aircraft) {
        selectedID = plane.id
    }

    private func recenter() {
        withAnimation(.easeInOut(duration: 0.4)) {
            camera.center = store.receiverLocation
            camera.span = CameraState.defaultSpan
        }
    }

    private func centerOnUser() {
        guard let userLocation else { return }
        withAnimation(.easeInOut(duration: 0.4)) {
            camera.center = userLocation
        }
    }

    private var overlays: some View {
        VStack {
            HStack {
                VStack(alignment: .leading, spacing: 12) {
                    if settings.showStatusPanel {
                        StatusHUD(store: store, vesselStore: vesselStore, radarStore: radarStore,
                                  onMapCount: mapAircraft.count, settings: settings)
                            .padding(.horizontal, 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 8) {
                    if settings.radarEnabled {
                        Text(radarStore.attribution)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.5))
                        if let updatedAt = radarStore.updatedAt {
                            RadarAgeView(since: updatedAt, fontSize: 12)
                        }
                    }
                    if settings.mapStyle == .darkGray {
                        Text(MapStyleOption.darkGrayAttribution)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .padding(.horizontal, 8)
            }
            .padding(.top, 8)

            Spacer()

            HStack(spacing: 16) {
                Button {
                    showList.toggle()
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 20))
                        .padding(12)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }

                Button(action: recenter) {
                    Image(systemName: "scope")
                        .font(.system(size: 20))
                        .padding(12)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }

                if userLocation != nil {
                    Button(action: centerOnUser) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 20))
                            .padding(12)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                    }
                }

                Button {
                    settings.cycleDimLevel()
                } label: {
                    Image(systemName: settings.dimLevel > 0 ? "moon.fill" : "moon")
                        .font(.system(size: 20))
                        .padding(12)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }

                Button {
                    settings.radarEnabled.toggle()
                } label: {
                    Image(systemName: settings.radarEnabled ? "cloud.rain.fill" : "cloud.rain")
                        .font(.system(size: 20))
                        .padding(12)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 20))
                        .padding(12)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }
            }
            .padding(.bottom, 20)

            if let selected {
                let route = flightInfo.route(for: selected)
                AircraftDetailCard(plane: selected, distanceNM: store.distanceNM(to: selected),
                                   route: route, logo: flightInfo.logo(for: route))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
            }
        }
        .sheet(isPresented: $showList) {
            NavigationStack {
                AircraftListView(aircraft: store.sortedAircraft.filter(isShown),
                                 distance: store.distanceNM(to:),
                                 onSelect: { plane in
                    selectedID = plane.id
                    if let coordinate = plane.coordinate {
                        withAnimation(.easeInOut(duration: 0.4)) {
                            camera.center = coordinate
                        }
                    }
                    showList = false
                })
                .navigationTitle("Aircraft")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { showList = false }
                    }
                }
            }
        }
    }
}

/// iOS version of the map view with touch gesture support.
struct AircraftMapViewiOS: UIViewRepresentable {
    let aircraft: [Aircraft]
    let vessels: [Vessel]
    let radar: RadarLayer?
    let receiver: CLLocationCoordinate2D
    @Binding var camera: CameraState
    @Binding var selectedID: String?
    let style: MapStyleOption
    let colorOption: AircraftColorOption
    let labelFields: LabelFields
    let routes: [String: FlightRoute]
    let logos: [String: UIImage]
    let dimLevel: Int
    let onTapAircraft: (Aircraft) -> Void
    /// Called when the phone's own location moves noticeably (or first becomes known).
    let onUserLocation: (CLLocationCoordinate2D) -> Void

    func makeCoordinator() -> MapCoordinatoriOS {
        MapCoordinatoriOS(parent: self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.isRotateEnabled = false
        map.overrideUserInterfaceStyle = .dark

        // Show the phone's own location (the blue dot). Asks for "While Using" permission once.
        context.coordinator.locationManager.requestWhenInUseAuthorization()
        map.showsUserLocation = true

        let tapGesture = UITapGestureRecognizer(target: context.coordinator, action: #selector(MapCoordinatoriOS.handleTap))
        map.addGestureRecognizer(tapGesture)
        
        // Custom gesture recognizers to track user interaction properly
        let pinchGesture = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(MapCoordinatoriOS.handlePinchPan))
        pinchGesture.delegate = context.coordinator
        map.addGestureRecognizer(pinchGesture)
        
        let panGesture = UIPanGestureRecognizer(target: context.coordinator, action: #selector(MapCoordinatoriOS.handlePinchPan))
        panGesture.delegate = context.coordinator
        map.addGestureRecognizer(panGesture)

        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.update(map, with: self)
    }

    @MainActor
    final class MapCoordinatoriOS: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var parent: AircraftMapViewiOS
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
        private var isProgrammaticUpdate = false
        private var activeGestureCount = 0
        private var lastRegionChangeTime: Date?
        private var lastAppliedCamera: CameraState?
        private static let updateCooldown: TimeInterval = 0.5
        let locationManager = CLLocationManager()
        private var lastReportedUserLocation: CLLocationCoordinate2D?
        /// Report the user's location to SwiftUI only after moving this far, so the
        /// screen isn't redrawn on every GPS update.
        private static let userLocationReportNM = 0.01

        init(parent: AircraftMapViewiOS) {
            self.parent = parent
        }
        
        private func coordinatesEqual(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D, epsilon: Double = 1e-6) -> Bool {
            return abs(a.latitude - b.latitude) < epsilon && abs(a.longitude - b.longitude) < epsilon
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let map = gesture.view as? MKMapView else { return }
            let point = gesture.location(in: map)
            let coordinate = map.convert(point, toCoordinateFrom: map)

            let maxDistanceNM = parent.camera.span * 0.06 / metersPerNM
            let tapped = parent.aircraft
                .compactMap { plane in
                    plane.coordinate.map { (plane, $0.distanceNM(to: coordinate)) }
                }
                .min { $0.1 < $1.1 }

            if let (plane, distance) = tapped, distance < maxDistanceNM {
                parent.onTapAircraft(plane)
            } else {
                parent.selectedID = nil
            }
        }
        
        @objc func handlePinchPan(_ gesture: UIGestureRecognizer) {
            switch gesture.state {
            case .began:
                activeGestureCount += 1
            case .ended, .cancelled, .failed:
                activeGestureCount = max(0, activeGestureCount - 1)
                if activeGestureCount == 0 {
                    lastRegionChangeTime = Date()
                }
            default:
                break
            }
        }
        
        func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
            guard let location = userLocation.location else { return }
            let coordinate = location.coordinate
            if let last = lastReportedUserLocation,
               last.distanceNM(to: coordinate) < Self.userLocationReportNM {
                return
            }
            lastReportedUserLocation = coordinate
            parent.onUserLocation(coordinate)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            return true
        }

        func update(_ map: MKMapView, with view: AircraftMapViewiOS) {
            applyStyle(view.style, to: map)
            applyDim(view.dimLevel, to: map)
            applyRadar(view.radar, to: map)
            
            // Skip region updates during user interaction or cooldown to prevent snap-back
            let isUserInteracting = activeGestureCount > 0
            let inCooldown = lastRegionChangeTime.map { Date().timeIntervalSince($0) < Self.updateCooldown } ?? false
            if !isUserInteracting && !inCooldown {
                applyRegion(view.camera, mapBounds: map.bounds, to: map)
            }
            
            applyRunways(to: map)
            applyReceiver(view.receiver, to: map)
            
            // Skip annotation/overlay updates during interaction + cooldown
            if !isUserInteracting && !inCooldown {
                applyVessels(view.vessels, to: map)
                applyAircraft(view, to: map)
            }
        }

        private func applyStyle(_ newStyle: MapStyleOption, to map: MKMapView) {
            guard newStyle != style else { return }
            style = newStyle
            map.removeOverlays(tileOverlays)
            tileOverlays = []
            switch newStyle {
            case .darkGray:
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
            let overlay = DimOverlay(level: level)
            map.insertOverlay(overlay, at: tileOverlays.count, level: .aboveLabels)
            dimOverlay = overlay
        }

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

        private func applyRegion(_ camera: CameraState, mapBounds: CGRect, to map: MKMapView) {
            // Skip if map not laid out yet
            guard mapBounds.width >= 1, mapBounds.height >= 1 else { return }
            
            // Compare CameraState, not MKCoordinateRegion to avoid snap-back
            if let last = lastAppliedCamera,
               abs(camera.center.latitude - last.center.latitude) < 1e-5,
               abs(camera.center.longitude - last.center.longitude) < 1e-5,
               abs(camera.span - last.span) / max(camera.span, 1) < 0.01 {
                return
            }
            
            let aspect = mapBounds.width / mapBounds.height
            let latMeters = camera.span
            let lonMeters = camera.span * aspect
            let newRegion = MKCoordinateRegion(
                center: camera.center,
                latitudinalMeters: latMeters,
                longitudinalMeters: lonMeters
            )
            
            isProgrammaticUpdate = true
            map.setRegion(newRegion, animated: false)
            lastAppliedCamera = camera
            
            // Reset isProgrammaticUpdate async in case regionDidChange doesn't fire
            DispatchQueue.main.async { [weak self] in
                self?.isProgrammaticUpdate = false
            }
        }

        private func applyRunways(to map: MKMapView) {
            guard !runwaysAdded else { return }
            runwaysAdded = true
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

        private func applyAircraft(_ view: AircraftMapViewiOS, to map: MKMapView) {
            let visible = view.aircraft.filter { $0.coordinate != nil }
            let ids = Set(visible.map(\.id))

            // Remove aircraft that are no longer visible
            for (id, annotation) in planes where !ids.contains(id) {
                map.removeAnnotation(annotation)
                planes[id] = nil
            }
            for (id, trail) in trails where !ids.contains(id) {
                map.removeOverlay(trail)
                trails[id] = nil
            }

            // Update or add visible aircraft
            for plane in visible {
                guard let coordinate = plane.coordinate else { continue }
                let isSelected = plane.id == view.selectedID
                
                if let annotation = planes[plane.id] {
                    // Update existing annotation in place
                    let coordinateChanged = annotation.coordinate.latitude != coordinate.latitude ||
                                          annotation.coordinate.longitude != coordinate.longitude
                    if coordinateChanged {
                        annotation.coordinate = coordinate
                    }
                    
                    // Only rebuild marker if relevant properties changed
                    let selectionChanged = annotation.marker.isSelected != isSelected
                    if selectionChanged || coordinateChanged {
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
                        annotation.marker = marker
                        (map.view(for: annotation) as? AircraftAnnotationView)?.configure(marker)
                    }
                } else {
                    // Add new annotation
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
                    let annotation = AircraftAnnotation(coordinate: coordinate, marker: marker)
                    planes[plane.id] = annotation
                    map.addAnnotation(annotation)
                }
                updateTrail(for: plane, on: map)
            }
        }

        private func applyVessels(_ vessels: [Vessel], to map: MKMapView) {
            let ids = Set(vessels.map(\.id))
            
            // Remove vessels that are no longer visible
            for (id, annotation) in ships where !ids.contains(id) {
                map.removeAnnotation(annotation)
                ships[id] = nil
            }
            for (id, trail) in vesselTrails where !ids.contains(id) {
                map.removeOverlay(trail)
                vesselTrails[id] = nil
            }
            
            // Update or add visible vessels
            for vessel in vessels {
                guard let coordinate = vessel.coordinate else { continue }
                let rotation = (vessel.rotationDegrees ?? 0) * .pi / 180
                
                if let annotation = ships[vessel.id] {
                    // Update existing annotation in place
                    let coordinateChanged = annotation.coordinate.latitude != coordinate.latitude ||
                                          annotation.coordinate.longitude != coordinate.longitude
                    if coordinateChanged {
                        annotation.coordinate = coordinate
                    }
                    
                    // Update properties if changed
                    annotation.shape = vessel.shape
                    annotation.category = vessel.category
                    annotation.label = vessel.mapLabel
                    annotation.rotation = rotation
                    
                    // Only reconfigure view if something meaningful changed
                    if coordinateChanged {
                        (map.view(for: annotation) as? VesselAnnotationView)?.configure(annotation)
                    }
                } else {
                    // Add new annotation
                    let annotation = VesselAnnotation(coordinate: coordinate, shape: vessel.shape, category: vessel.category, label: vessel.mapLabel, rotation: rotation)
                    ships[vessel.id] = annotation
                    map.addAnnotation(annotation)
                }
                updateVesselTrail(for: vessel, on: map)
            }
        }

        private func updateVesselTrail(for vessel: Vessel, on map: MKMapView) {
            let old = vesselTrails[vessel.id]
            guard vessel.trail.count > 1, 
                  let start = vessel.trail.first?.coordinate,
                  let end = vessel.trail.last?.coordinate else {
                if let old { map.removeOverlay(old) }
                vesselTrails[vessel.id] = nil
                return
            }
            let color = vessel.category.uiColor
            
            // Skip if unchanged: count + first + last + color (detects sliding window)
            if let old, old.pointCount == vessel.trail.count, old.color == color {
                let oldStart = old.points()[0].coordinate
                if coordinatesEqual(oldStart, start) && coordinatesEqual(old.end, end) {
                    return
                }
            }
            
            let trail = VesselTrailPolyline(coordinates: vessel.trail.map(\.coordinate), count: vessel.trail.count)
            trail.color = color
            trail.end = end
            
            // Always remove old and add new when path changed
            if let old {
                map.removeOverlay(old)
            }
            map.addOverlay(trail, level: .aboveLabels)
            vesselTrails[vessel.id] = trail
        }

        private func updateTrail(for plane: Aircraft, on map: MKMapView) {
            let old = trails[plane.id]
            guard plane.trail.count > 1, 
                  let start = plane.trail.first?.coordinate,
                  let end = plane.trail.last?.coordinate else {
                if let old { map.removeOverlay(old) }
                trails[plane.id] = nil
                return
            }
            
            // Skip if unchanged: count + first + last (detects sliding window)
            if let old, old.pointCount == plane.trail.count {
                let oldStart = old.points()[0].coordinate
                if coordinatesEqual(oldStart, start) && coordinatesEqual(old.end, end) {
                    return
                }
            }
            
            // Simplified trail on iOS: single color polyline instead of gradient
            let coordinates = plane.trail.map(\.coordinate)
            let trail = TrailPolyline(coordinates: coordinates, count: coordinates.count)
            trail.colors = plane.trailColors.map { UIColor($0) }
            trail.end = end
            
            // Always remove old and add new when path changed
            if let old {
                map.removeOverlay(old)
            }
            map.addOverlay(trail, level: .aboveLabels)
            trails[plane.id] = trail
        }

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
            case is MKUserLocation:
                return nil  // system blue dot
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
                let renderer = MKGradientPolylineRenderer(polyline: trail)
                let last = CGFloat(max(trail.pointCount - 1, 1))
                let steps = (0..<trail.pointCount).map { CGFloat($0) / last }
                renderer.setColors(steps.map { trail.color.withAlphaComponent(0.15 + 0.75 * $0) }, locations: steps)
                renderer.lineWidth = 3
                return renderer
            case let trail as TrailPolyline:
                let renderer = MKGradientPolylineRenderer(polyline: trail)
                let last = CGFloat(max(trail.colors.count - 1, 1))
                renderer.setColors(trail.colors.map { $0.withAlphaComponent(0.85) },
                                   locations: trail.colors.indices.map { CGFloat($0) / last })
                renderer.lineWidth = 3
                return renderer
            case let runway as RunwayPolyline:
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

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            // Clear isProgrammaticUpdate unconditionally
            let wasProgrammatic = isProgrammaticUpdate
            isProgrammaticUpdate = false
            
            if wasProgrammatic {
                return
            }
            
            // Skip if still interacting (gesture ongoing)
            if activeGestureCount > 0 {
                return
            }
            
            // User-initiated change: update camera and remember what we set
            let region = mapView.region
            let span = min(max(region.span.latitudeDelta * 111_320.0, CameraState.minSpan), CameraState.maxSpan)
            let newCamera = CameraState(center: region.center, span: span)
            
            parent.camera = newCamera
            lastAppliedCamera = newCamera
            lastRegionChangeTime = Date()
        }
    }
}
#endif
