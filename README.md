# SkyTV

Live aircraft on a full-screen map on Apple TV. Data comes from the dump1090-mutability
receiver on the Raspberry Pi and from free internet feeds (adsb.fi, airplanes.live and
adsb.lol, each switchable in Settings). While the Pi has a fresh position for an aircraft,
its data is used instead of the internet feeds'; between feeds, the newest report wins.

- adsb.fi: `https://opendata.adsb.fi/api/v2/lat/{lat}/lon/{lon}/dist/{nm}`, polled every 2 s (their limit is 1 request/s, non-commercial use). It can be turned off in Settings.
- airplanes.live: `https://api.airplanes.live/v2/point/{lat}/{lon}/{nm}`, polled every 2 s (on by default, non-commercial use, unfiltered, includes MLAT)
- adsb.lol: `https://api.adsb.lol/v2/point/{lat}/{lon}/{nm}`, polled every 2 s (off by default)
- ADS-B Exchange (globe.adsbexchange.com) is not used: it has no free API, only a paid one via RapidAPI.
- Ships (AIS): optional, off by default. Streams from aisstream.io over a WebSocket (`wss://stream.aisstream.io/v0/stream`) for a box around the antenna, using the same radius as the internet feeds. The map shows each ship's trail for up to the previous two hours. Needs a free API key from aisstream.io: either copy `Secrets.example.plist` to `SkyTV/Secrets.plist` (git-ignored, picked up by the folder-synced group, baked into the app at build time) and paste the key there, or type it in Settings, which overrides the file. The service is in beta with no guarantees.
- **Personal config**: To preserve your receiver URL and home coordinates across builds without committing them, add `ReceiverURL` (string), `DefaultLatitude` (number), and `DefaultLongitude` (number) keys to `SkyTV/Secrets.plist`. See `Secrets.example.plist` for the format. When missing, the app falls back to placeholder values (users enter their own in Settings).
- Rain radar (optional, off by default): Israel Meteorological Service radar, newest frame every 5 minutes, from the JSON behind its radar page (`https://ims.gov.il/he/radar_satellite`, not an official API). The frame is a 940 px PNG over Israel and its neighbours, placed with the bounds from ims.gov.il's own map. If IMS fails or its newest frame is over 30 minutes old, RainViewer's free public API (`https://api.rainviewer.com/public/weather-maps.json`) is used instead: its tiles only go up to zoom 7 and are enlarged beyond that. The on-screen credit names whichever source is shown. Under the credit, a small mm:ss stopwatch shows how long ago a new radar frame appeared on the map, and restarts at 00:00 with each new frame (on both Apple TV and iPhone).
- Receiver feed: `http://your-dump1090-host.local/dump1090/data/aircraft.json`, polled every second
- Antenna location: in order of priority, the location set in Settings, then
  `http://your-dump1090-host.local/dump1090/data/receiver.json` (saved on the Apple TV), then a built-in
  default of 32.0853, 34.7818 (Tel Aviv). The map and adsb.fi work even while the Pi is off.

Requires tvOS 17 or later.

## Project layout

```
SkyTV/
  SkyTVApp.swift              App entry; creates settings + store
  Models/
    Aircraft.swift            Tracked aircraft, merges reports, keeps the trail
    Aircraft+Display.swift    Altitude colors and formatted text
    AppSettings.swift         Preferences (UserDefaults)
  Services/
    FeedModels.swift          JSON decoding for dump1090 and adsb.fi (readsb) formats
    VesselStore.swift         aisstream.io WebSocket, ships
    FeedClient.swift          URLs + HTTP fetching
    AircraftStore.swift       Polling loops, merging, pruning
  Views/
    ContentView.swift         Main screen, Siri Remote handling, overlays
    AircraftMapView.swift     Map, range rings, trails, aircraft icons
    CameraState.swift         Pan/zoom math
    AircraftListView.swift    Side list
    AircraftDetailCard.swift  Selected aircraft details
    StatusViews.swift         Status HUD, altitude legend, remote hint
    SettingsView.swift        Settings screen
Info.plist                    ATS exception (plain HTTP to the Pi)
```

The project uses Xcode's folder-synced groups, so new `.swift` files inside `SkyTV/` are
picked up automatically.

## Siri Remote

| Where | Button | Action |
|---|---|---|
| Map | Click ▲ ▼ ◀ ▶ (edge of the clickpad) | Pan |
| Map | Play/Pause | Toggle zoom mode (▲/▶ zoom in, ▼/◀ zoom out) |
| Map | Click center | Select the aircraft under the crosshair |
| Map | Back | Leave zoom mode, then clear selection, then go to the menu bar |
| Menu bar | ✥ / List / ◎ / ⚙ | Control map / aircraft list / re-center / Settings |
| List | Click a row | Select and center on that aircraft |
| List | Back | Close the list |
| Menu bar | Back | Exit to the Home screen |

## Fix the Pi's antenna location

`receiver.json` might report placeholder coordinates. dump1090 discards decoded positions
that are more than about 300 nm from the configured location, so with lat 0 it most likely
throws away every position, and the app shows "Receiver is sending no positions". On the Pi:

```sh
sudo nano /etc/default/dump1090-mutability     # set LAT="32.xxxx" and LON="34.xxxx"
sudo systemctl restart dump1090-mutability
```

(Or run `sudo dpkg-reconfigure dump1090-mutability`.) Until then, you can enter the location
under Settings → Antenna location. That centers the map and the adsb.fi layer, but it doesn't
bring back the Pi's discarded positions.

## Install on Apple TV with a free Apple ID

1. **Install Xcode** from the Mac App Store and open it once. When it asks which platforms to
   install, include **tvOS**. If you skip that, add it later in Xcode → Settings → Components.
2. **Add your Apple ID:** Xcode → Settings → Accounts → **+** → Apple ID. A free account shows
   up as "*Your Name* (Personal Team)".
3. **Open `SkyTV.xcodeproj`**, select the **SkyTV** target → **Signing & Capabilities** →
   Team: your Personal Team. If Xcode says the bundle identifier isn't available, change
   `com.uyaffe.skytv` to something unique.
4. **Pair the Apple TV** (the Mac and Apple TV must be on the same network):
   - On the Apple TV: Settings → Remotes and Devices → **Remote App and Devices**. Leave this screen open.
   - On the Mac: Xcode → Window → **Devices and Simulators**. The Apple TV appears under
     *Discovered*. Click **Pair** and enter the code shown on the TV.
   - The first time, Xcode copies debug support files to the Apple TV, which can take several minutes.
5. **Run:** choose the Apple TV as the run destination in the Xcode toolbar and press **⌘R**.
   - If Xcode asks you to enable Developer Mode, turn it on in the Apple TV's Settings
     (Privacy & Security → Developer Mode) and restart the Apple TV.
   - If the app installs but won't open because the developer isn't trusted, approve your
     Apple ID's profile under the Apple TV's Settings → General → Device Management
     (on some tvOS versions it's under Profiles).

**Free-account limits:** the app stops launching after **7 days**. Reconnect and press ⌘R in
Xcode to re-sign it; your settings are kept. A free team can have up to 3 apps installed per
device.

The app has no icon yet, so it shows a blank tile on the Home screen. A tvOS icon is an
"App Icon & Top Shelf Image" set in an asset catalog. You can add one later.

## Install on iPhone with a free Apple ID

The iOS version (`SkyTV_iOS` target) shares most code with tvOS but adapts the UI for touch:
pinch to zoom, drag to pan, tap a plane to select it, and floating buttons for settings.
It also shows your own location as a blue dot (iOS asks for location permission on first
launch), and a location button re-centers the map on you. The Apple TV version is unchanged.

1. **Install Xcode** from the Mac App Store and open it once (iOS platform is included by default).
2. **Add your Apple ID:** Xcode → Settings → Accounts → **+** → Apple ID (same as above for tvOS).
3. **Open `SkyTV.xcodeproj`**, select the **SkyTV_iOS** target → **Signing & Capabilities** →
   Team: your Personal Team. The bundle identifier is `com.uyaffe.skytv.ios`.
4. **Connect your iPhone** via USB or Wi-Fi:
   - On the iPhone: Settings → Privacy & Security → **Developer Mode** → turn it on and restart.
   - Trust the Mac if prompted on the iPhone.
5. **Run:** choose your iPhone as the run destination in the Xcode toolbar and press **⌘R**.
   - If the app installs but won't open because the developer isn't trusted, approve your
     Apple ID's profile under Settings → General → VPN & Device Management → Developer App
     → Trust.

**Renewing both apps:** The 7-day renewal script can build and install both tvOS and iOS apps. For
the iOS version, add this to the end of the script (after the tvOS install):

```sh
# Build and install iOS version
xcodebuild \
  -project SkyTV.xcodeproj \
  -scheme SkyTV_iOS \
  -configuration Release \
  -destination "generic/platform=iOS" \
  clean build

# Install to connected iPhone (replace with your iPhone's device ID)
xcrun devicectl device install app \
  --device <iPhone-device-id> \
  build/Release-iphoneos/SkyTV_iOS.app
```

Find the iPhone's device ID with `xcrun devicectl list devices`.
