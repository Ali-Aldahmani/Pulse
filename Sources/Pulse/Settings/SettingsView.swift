import PulseCore
import ServiceManagement
import SwiftUI

/// Readings pane: one row per reading, like System Settings. The switch puts it in the
/// menu bar; the menu on the row chooses the other places and the menu bar style.
struct ReadingsSettings: View {
    @Bindable var prefs: Preferences

    var body: some View {
        Form {
            Section {
                ForEach($prefs.readings) { $s in
                    ReadingRow(setting: $s,
                               moveUp: index(of: s.reading).map { $0 > 0 } == true ? { move(s.reading, by: -1) } : nil,
                               moveDown: index(of: s.reading).map { $0 < prefs.readings.count - 1 } == true
                                   ? { move(s.reading, by: 1) } : nil)
                }
                .onMove { from, to in prefs.readings.move(fromOffsets: from, toOffset: to) }
            } header: {
                Text("Readings")
            } footer: {
                HStack(alignment: .top) {
                    Text("The switch shows a reading in the menu bar. The menu on each row picks the dropdown, the dashboard and the menu bar style. Drag rows to change the order.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 16)
                    Button("Restore Defaults") { prefs.readings = ReadingSetting.defaults }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 680)
    }

    private func index(of r: Reading) -> Int? { prefs.readings.firstIndex { $0.reading == r } }

    private func move(_ r: Reading, by offset: Int) {
        guard let i = index(of: r) else { return }
        let j = i + offset
        guard prefs.readings.indices.contains(j) else { return }
        prefs.readings.swapAt(i, j)
    }
}

private struct ReadingRow: View {
    @Binding var setting: ReadingSetting
    let moveUp: (() -> Void)?
    let moveDown: (() -> Void)?

    var body: some View {
        let r = setting.reading
        HStack(spacing: 10) {
            Image(systemName: r.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(r.tint.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .accessibilityHidden(true)
            Text(r.title)
            Spacer(minLength: 12)
            Menu {
                Toggle("Show in Dropdown", isOn: $setting.dropdown)
                Toggle("Show in Dashboard", isOn: $setting.dashboard)
                if r.supportsMenuBar {
                    Divider()
                    Picker("Menu Bar Style", selection: $setting.style) {
                        ForEach(MenuBarStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                Divider()
                Button("Move Up") { moveUp?() }.disabled(moveUp == nil)
                Button("Move Down") { moveDown?() }.disabled(moveDown == nil)
            } label: {
                Text(places)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .foregroundStyle(.secondary)
            .help("Where \(r.title) also appears")
            if r.supportsMenuBar {
                Toggle("Show \(r.title) in the menu bar", isOn: $setting.menuBar)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            } else {
                // Keeps the menus lined up with the rows that have a switch.
                Color.clear.frame(width: 32, height: 1)
            }
        }
        .padding(.vertical, 1)
    }

    /// Short summary for the row's menu, such as "Dropdown, Dashboard".
    private var places: String {
        var p: [String] = []
        if setting.dropdown { p.append("Dropdown") }
        if setting.dashboard { p.append("Dashboard") }
        if !p.isEmpty { return p.joined(separator: ", ") }
        return setting.menuBar ? "Menu bar only" : "Hidden"
    }
}

struct GeneralSettings: View {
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
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
    }
}
