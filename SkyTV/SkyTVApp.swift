import SwiftUI

@main
struct SkyTVApp: App {
    // The App struct is created once, so plain constants are enough here.
    private let settings: AppSettings
    private let store: AircraftStore
    private let vesselStore = VesselStore()
    private let radarStore = RadarStore()
    private let flightInfo = FlightInfoStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        settings = AppSettings()
        store = AircraftStore(settings: settings)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(settings)
                .environment(store)
                .environment(vesselStore)
                .environment(radarStore)
                .environment(flightInfo)
                .preferredColorScheme(.dark)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    // No screensaver or sleep while SkyTV is on screen; normal again once it's closed.
                    UIApplication.shared.isIdleTimerDisabled = phase == .active
                }
        }
    }
}
