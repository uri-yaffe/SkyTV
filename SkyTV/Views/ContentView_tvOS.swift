#if os(tvOS)
import MapKit
import SwiftUI

/// Main screen: full-screen map plus overlays.
///
/// Remote controls: while the map has focus, arrows pan (or zoom in zoom mode), Play/Pause
/// toggles zoom mode, a click selects the aircraft under the crosshair, and Back steps out
/// to the menu bar (Map, List, Center, Dim, Settings). Back from the menu bar leaves the app.
struct ContentView: View {
    private enum Focus: Hashable {
        case map, menu
    }

    @Environment(AppSettings.self) private var settings
    @Environment(AircraftStore.self) private var store
    @Environment(VesselStore.self) private var vesselStore
    @Environment(RadarStore.self) private var radarStore
    @Environment(FlightInfoStore.self) private var flightInfo

    @State private var camera = CameraState.saved() ?? CameraState()
    @State private var selectedID: String?
    @State private var showList = false
    @State private var showSettings = false
    @State private var zoomMode = false
    @FocusState private var focus: Focus?

    private var mapActive: Bool { focus == .map }
    private var selected: Aircraft? { selectedID.flatMap { store.aircraft[$0] } }

    var body: some View {
        ZStack {
            AircraftMapView(
                aircraft: mapAircraft,
                vessels: mapVessels,
                radar: settings.radarEnabled ? radarStore.layer : nil,
                receiver: store.receiverLocation,
                region: camera.region,
                selectedID: selectedID,
                style: settings.mapStyle,
                colorOption: settings.aircraftColor,
                labelFields: settings.labelFields,
                routes: flightInfo.routes,
                logos: flightInfo.logos,
                dimLevel: settings.dimLevel
            )
            .ignoresSafeArea()
            .disabled(true)

            remoteSurface

            if mapActive {
                Crosshair()
            }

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
        // Opens where the last session left off; a new receiver location re-centers.
        .onChange(of: receiverKey) { recenter() }
        .onChange(of: camera.values) { camera.save() }
        .onChange(of: Set(store.aircraft.values.compactMap(\.callsign)), initial: true) { _, callsigns in
            flightInfo.request(callsigns)
        }
        .onAppear {
            focus = .map
            if CameraState.saved() == nil { recenter() }
        }
        .fullScreenCover(isPresented: $showSettings) { SettingsView() }
    }

    private var mapAircraft: [Aircraft] { store.positionedAircraft.filter(isShown) }

    /// Hides aircraft standing still when that setting is on; the selected one always stays.
    private func isShown(_ plane: Aircraft) -> Bool {
        !settings.hideStationary || !plane.isStationary || plane.id == selectedID
    }

    /// Ships to draw: all of them, from both sources. Unlike aircraft, ships are often at anchor or moored.
    private var mapVessels: [Vessel] {
        guard settings.vesselsEnabled else { return [] }
        return vesselStore.positionedVessels
    }

    /// Changes whenever Open Waters must restart; nil when it is off.
    private var openWatersKey: String? {
        guard settings.vesselsEnabled, settings.openWatersEnabled else { return nil }
        let center = store.receiverLocation
        return "\(center.latitude),\(center.longitude)|\(settings.adsbfiRadiusNM)"
    }

    /// Changes whenever the aisstream.io stream must restart; nil when it is off or has no key.
    private var vesselKey: String? {
        guard settings.vesselsEnabled, !settings.effectiveAISKey.isEmpty else { return nil }
        let center = store.receiverLocation
        return "\(settings.effectiveAISKey)|\(center.latitude),\(center.longitude)|\(settings.adsbfiRadiusNM)"
    }

    /// nil when that internet feed is switched off.
    private func openFeedURL(_ source: Aircraft.Source) -> URL? {
        guard settings.isEnabled(source) else { return nil }
        return FeedClient.openFeedURL(source, center: store.receiverLocation, radiusNM: settings.adsbfiRadiusNM)
    }

    /// Changes whenever the receiver location does, so the map re-centers.
    private var receiverKey: String {
        "\(store.receiverLocation.latitude),\(store.receiverLocation.longitude)"
    }

    // MARK: - Remote handling

    /// An invisible full-screen button that receives the remote while the map has focus.
    /// Nothing focusable lies outside its frame, so arrow presses never move focus away.
    private var remoteSurface: some View {
        Button(action: selectAtCrosshair) {
            Color.clear.contentShape(.rect)
        }
        .buttonStyle(InvisibleButtonStyle())
        .ignoresSafeArea()
        .focused($focus, equals: .map)
        .onMoveCommand(perform: handleMove)
        .onPlayPauseCommand { zoomMode.toggle() }
        .onExitCommand(perform: handleBackOnMap)
    }

    private func handleMove(_ direction: MoveCommandDirection) {
        withAnimation(.easeInOut(duration: 0.3)) {
            switch (zoomMode, direction) {
            case (true, .up), (true, .right): camera.zoom(by: 1 / 1.6)
            case (true, .down), (true, .left): camera.zoom(by: 1.6)
            case (false, .up): camera.pan(dx: 0, dy: 0.25)
            case (false, .down): camera.pan(dx: 0, dy: -0.25)
            case (false, .left): camera.pan(dx: -0.25, dy: 0)
            case (false, .right): camera.pan(dx: 0.25, dy: 0)
            default: break
            }
        }
    }

    private func handleBackOnMap() {
        if zoomMode {
            zoomMode = false
        } else if selectedID != nil {
            selectedID = nil
        } else {
            focus = .menu
        }
    }

    /// Selects the aircraft nearest the crosshair, if one is close enough; otherwise deselects.
    private func selectAtCrosshair() {
        let maxDistanceNM = camera.span * 0.06 / metersPerNM
        let nearest = mapAircraft
            .compactMap { plane in plane.coordinate.map { (plane, $0.distanceNM(to: camera.center)) } }
            .min { $0.1 < $1.1 }
        if let (plane, distance) = nearest, distance < maxDistanceNM {
            selectedID = plane.id
        } else {
            selectedID = nil
        }
    }

    private func select(_ plane: Aircraft) {
        selectedID = plane.id
        if let coordinate = plane.coordinate {
            withAnimation(.easeInOut(duration: 0.4)) { camera.center = coordinate }
        }
    }

    private func recenter() {
        withAnimation(.easeInOut(duration: 0.4)) {
            camera.center = store.receiverLocation
            camera.span = CameraState.defaultSpan
        }
    }

    // MARK: - Overlays

    private var overlays: some View {
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 24) {
                menuBar
                // Hidden unless turned back on in Settings. Feed status is still tracked.
                if settings.showStatusPanel {
                    StatusHUD(store: store, vesselStore: vesselStore, radarStore: radarStore, onMapCount: mapAircraft.count, settings: settings)
                }
                if showList {
                    AircraftListView(aircraft: store.sortedAircraft.filter(isShown), distance: store.distanceNM(to:), onSelect: select)
                        .onExitCommand {
                            showList = false
                            focus = .menu
                        }
                } else {
                    Spacer(minLength: 0)
                }
                AltitudeLegend()   // trails are always colored by altitude
            }
            .frame(width: 640, alignment: .leading)

            Spacer()

            VStack(alignment: .trailing, spacing: 16) {
                ClockView()
                Spacer()
                if let selected {
                    let route = flightInfo.route(for: selected)
                    AircraftDetailCard(plane: selected, distanceNM: store.distanceNM(to: selected),
                                       route: route, logo: flightInfo.logo(for: route))
                }
                if settings.radarEnabled {
                    Text(radarStore.attribution)
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.5))
                    if let updatedAt = radarStore.updatedAt {
                        RadarAgeView(since: updatedAt, fontSize: 16)
                    }
                }
                if settings.mapStyle == .darkGray {
                    Text(MapStyleOption.darkGrayAttribution)
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .overlay(alignment: .bottom) {
            RemoteHint(mapActive: mapActive, zoomMode: zoomMode)
        }
    }

    private var menuBar: some View {
        HStack(spacing: 16) {
            Button { focus = .map } label: {
                Label("Map", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
            }
            .focused($focus, equals: .menu)
            Button { showList.toggle() } label: {
                Label(showList ? "Hide list" : "List", systemImage: "list.bullet")
            }
            Button(action: recenter) {
                Label("Center", systemImage: "scope")
            }
            Button { settings.cycleDimLevel() } label: {
                Label("Dim", systemImage: settings.dimLevel > 0 ? "moon.fill" : "moon")
            }
            Button { settings.radarEnabled.toggle() } label: {
                Label("Rain radar", systemImage: settings.radarEnabled ? "cloud.rain.fill" : "cloud.rain")
            }
            Button { showSettings = true } label: {
                Label("Settings", systemImage: "gearshape")
            }
        }
        .labelStyle(.iconOnly)
        .focusSection()
    }
}

private struct InvisibleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

private struct Crosshair: View {
    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: 44, weight: .light))
            .foregroundStyle(.white.opacity(0.8))
            .shadow(color: .black, radius: 2)
            .allowsHitTesting(false)
    }
}
#endif
