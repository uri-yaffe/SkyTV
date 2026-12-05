import SwiftUI

/// Settings on a dark full-screen page. Rows are custom buttons rather than Form toggles and
/// pickers, whose focused state on tvOS 26 showed white text on a white row.
/// Clicking a toggle flips it; clicking a choice steps to the next option.
struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AircraftStore.self) private var store

    var body: some View {
        @Bindable var settings = settings

        ScrollView {
            VStack(alignment: .leading, spacing: 56) {
                Text("Settings")
                    .font(.largeTitle.bold())

                SettingsSection("Receiver URL", footer: "The dump1090 folder that contains data/aircraft.json.") {
                    TextField(AppSettings.defaultReceiverURL, text: $settings.receiverURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    ActionRow("Reset to \(AppSettings.defaultReceiverURL)") {
                        settings.receiverURL = AppSettings.defaultReceiverURL
                    }
                }

                SettingsSection("Antenna location", footer: "Leave empty to use receiver.json from the Pi (\(reportedText)).") {
                    TextField("Latitude, e.g. 32.0853", text: $settings.manualLatitude)
                        .keyboardType(.numbersAndPunctuation)
                    TextField("Longitude, e.g. 34.7818", text: $settings.manualLongitude)
                        .keyboardType(.numbersAndPunctuation)
                }

                SettingsSection("Internet feeds", footer: "Adds aircraft your receiver doesn't hear from free open-data APIs (non-commercial use). Each feed covers different receivers, so enabling more than one shows more aircraft. airplanes.live is unfiltered and includes MLAT-located aircraft.") {
                    ToggleRow("adsb.fi", isOn: $settings.adsbfiEnabled)
                    ToggleRow("airplanes.live", isOn: $settings.airplanesLiveEnabled)
                    ToggleRow("adsb.lol", isOn: $settings.adsbLolEnabled)
                    ChoiceRow("Radius", selection: $settings.adsbfiRadiusNM, options: AppSettings.radiusOptions) { "\($0) nm" }
                }

                SettingsSection("Weather", footer: "Rain radar from the Israel Meteorological Service: the newest frame, updated every 5 minutes, over Israel and its neighbours. If IMS is unavailable, RainViewer (free, personal use, blurrier when zoomed in) is used instead. The cloud button in the menu bar toggles it too.") {
                    ToggleRow("Rain radar", isOn: $settings.radarEnabled)
                }

                SettingsSection("Ships (AIS)", footer: "Two free open sources, merged with the newest position winning. Open Waters needs no key and also relays aisstream.io and AISHub (credit: Open Waters AIS, openwaters.io; AISHub, aishub.net). aisstream.io needs its own free API key from aisstream.io: put it in Secrets.plist before building (see the README) or type it here, where it wins. Both use the same radius as the internet feeds. Coverage depends on volunteer receivers near the coast, and nothing is guaranteed.") {
                    ToggleRow("Show ships", isOn: $settings.vesselsEnabled)
                    ToggleRow("Open Waters (no key needed)", isOn: $settings.openWatersEnabled)
                    TextField(AppSettings.bundledAISKey.isEmpty ? "aisstream.io API key" : "Using the key from Secrets.plist", text: $settings.aisstreamKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                SettingsSection("Map", footer: "Trails are always colored by altitude. Standing still means on the ground at under 5 kt, e.g. parked at the gate. Airborne aircraft are always shown. The status panel shows whether the receiver and the internet feeds are connected. Dark gray map: \(MapStyleOption.darkGrayAttribution).") {
                    ChoiceRow("Map style", selection: $settings.mapStyle, options: MapStyleOption.allCases) { $0.title }
                    ChoiceRow("Aircraft color", selection: $settings.aircraftColor, options: AircraftColorOption.allCases) { $0.title }
                    ToggleRow("Hide aircraft standing still", isOn: $settings.hideStationary)
                    ToggleRow("Show status panel", isOn: $settings.showStatusPanel)
                }

                SettingsSection("Night", footer: "Darkens the map only; aircraft, trails and the clock stay bright. The moon button in the menu bar steps through the same levels.") {
                    ChoiceRow("Dim map", selection: $settings.dimLevel, options: AppSettings.dimLevels) { $0 == 0 ? "Off" : "\($0)%" }
                }

                SettingsSection("Aircraft label", footer: "Shown next to each aircraft. Routes and airlines come from adsbdb.com, a community database that can be incomplete or out of date. Aircraft type comes from the internet feeds only. The selected aircraft always shows its callsign.") {
                    ToggleRow("Airline logo", isOn: $settings.labelLogo)
                    ToggleRow("Route (from – to)", isOn: $settings.labelRoute)
                    ToggleRow("Callsign", isOn: $settings.labelCallsign)
                    ToggleRow("Aircraft type", isOn: $settings.labelType)
                    ToggleRow("Altitude", isOn: $settings.labelAltitude)
                    ToggleRow("Speed", isOn: $settings.labelSpeed)
                }
            }
            #if os(tvOS)
            .frame(width: 1100, alignment: .leading)
            #elseif os(iOS)
            .frame(maxWidth: 1100, alignment: .leading)
            .padding(.horizontal, 16)
            #endif
            .padding(.vertical, 80)
            .frame(maxWidth: .infinity)
        }
        .background(Color(white: 0.08).ignoresSafeArea())
        .foregroundStyle(.white)
    }

    private var reportedText: String {
        guard let location = store.reportedLocation else { return "not set there" }
        return String(format: "%.2f, %.2f", location.latitude, location.longitude)
    }
}

// MARK: - Building blocks

private struct SettingsSection<Content: View>: View {
    let title: String
    let footer: String
    @ViewBuilder let content: Content

    init(_ title: String, footer: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title.uppercased())
                .font(.callout)
                .foregroundStyle(.secondary)
            content
            Text(footer)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ActionRow: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) { Text(title) }
            .buttonStyle(SettingsRowStyle())
    }
}

private struct ToggleRow: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack {
                Text(title)
                Spacer()
                Text(isOn ? "On" : "Off").foregroundStyle(.secondary)
            }
        }
        .buttonStyle(SettingsRowStyle())
    }
}

private struct ChoiceRow<Value: Equatable>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String

    init(_ title: String, selection: Binding<Value>, options: [Value], label: @escaping (Value) -> String) {
        self.title = title
        _selection = selection
        self.options = options
        self.label = label
    }

    var body: some View {
        Button {
            let index = options.firstIndex(of: selection) ?? -1
            selection = options[(index + 1) % options.count]
        } label: {
            HStack {
                Text(title)
                Spacer()
                Text(label(selection)).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
        }
        .buttonStyle(SettingsRowStyle())
    }
}

/// A full-width row: dark when idle, white with black text when focused.
private struct SettingsRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .font(.headline)
                .foregroundStyle(isFocused ? .black : .white)
                .padding(.horizontal, 32)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(isFocused ? Color.white : Color.white.opacity(0.1), in: .rect(cornerRadius: 16))
                .scaleEffect(configuration.isPressed ? 0.98 : isFocused ? 1.03 : 1)
                .shadow(color: .black.opacity(isFocused ? 0.4 : 0), radius: 16, y: 8)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
}
