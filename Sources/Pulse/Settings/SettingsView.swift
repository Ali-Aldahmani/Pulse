import PulseCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var prefs: Preferences

    var body: some View {
        TabView {
            ReadingsSettings(prefs: prefs)
                .tabItem { Label("Readings", systemImage: "list.bullet") }
            GeneralSettings(prefs: prefs)
                .tabItem { Label("General", systemImage: "gearshape") }
        }
        .padding(16)
        .frame(width: 640, height: 520)
    }
}

/// Show or hide each reading in each place, and drag rows to reorder.
private struct ReadingsSettings: View {
    @Bindable var prefs: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Turn each reading on or off. Drag rows to change their order: menu bar items appear side by side in this order.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("Reading").frame(maxWidth: .infinity, alignment: .leading)
                Text("Menu bar").frame(width: 70)
                Text("Dropdown").frame(width: 70)
                Text("Dashboard").frame(width: 76)
                Text("Menu bar style").frame(width: 140, alignment: .leading)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)

            List {
                ForEach($prefs.readings) { $s in
                    HStack {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                        Image(systemName: s.reading.symbol).frame(width: 20)
                        Text(s.reading.title).frame(maxWidth: .infinity, alignment: .leading)
                        Toggle("", isOn: $s.menuBar)
                            .disabled(!s.reading.supportsMenuBar)
                            .frame(width: 70)
                        Toggle("", isOn: $s.dropdown).frame(width: 70)
                        Toggle("", isOn: $s.dashboard).frame(width: 76)
                        Picker("", selection: $s.style) {
                            ForEach(MenuBarStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .labelsHidden()
                        .disabled(!s.menuBar)
                        .opacity(s.reading.supportsMenuBar ? 1 : 0)
                        .frame(width: 140)
                    }
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                }
                .onMove { from, to in prefs.readings.move(fromOffsets: from, toOffset: to) }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))

            HStack {
                Spacer()
                Button("Restore Defaults") { prefs.readings = ReadingSetting.defaults }
            }
        }
    }
}

private struct GeneralSettings: View {
    @Bindable var prefs: Preferences
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Picker("Refresh every", selection: $prefs.refreshInterval) {
                Text("1 second").tag(1.0)
                Text("2 seconds").tag(2.0)
                Text("5 seconds").tag(5.0)
            }
            Text("In Low Power Mode Pulse refreshes at most every 3 seconds, and it pauses while the screen is off or locked.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Picker("Temperature", selection: $prefs.fahrenheit) {
                Text("Celsius (°C)").tag(false)
                Text("Fahrenheit (°F)").tag(true)
            }
            Picker("Memory", selection: $prefs.memoryAsPercent) {
                Text("Percent used").tag(true)
                Text("GB used").tag(false)
            }

            Toggle("Open Pulse at login", isOn: Binding(
                get: { launchAtLogin },
                set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        launchAtLogin = on
                        loginError = nil
                    } catch {
                        loginError = "Couldn’t change this: \(error.localizedDescription) Move Pulse to Applications and try again."
                    }
                }
            ))
            if let loginError {
                Text(loginError).font(.caption).foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
    }
}
