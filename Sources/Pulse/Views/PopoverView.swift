import AppKit
import PulseCore
import SwiftUI

/// The dropdown shown when clicking any menu bar item.
struct PopoverView: View {
    let store: MetricsStore
    let prefs: Preferences
    let openDashboard: () -> Void
    let openSettings: () -> Void
    @State private var byMemory = false

    var body: some View {
        let s = store.snapshot
        let _ = store.historyVersion
        let presenter = Presenter(prefs: prefs)
        let cards = prefs.readings.filter { $0.dropdown && $0.reading != .processes }.map(\.reading)
        let showProcesses = prefs.setting(.processes)?.dropdown == true

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Pulse").font(.headline)
                Spacer()
                if s.thermal != .nominal {
                    Label(s.thermal.title, systemImage: "thermometer.sun.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            if cards.isEmpty && !showProcesses {
                Text("No readings are turned on for the dropdown. Choose them in Settings → Readings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(cards) { r in
                    ReadingCard(reading: r, snapshot: s, history: store.history, presenter: presenter)
                }
            }

            if showProcesses {
                ProcessListView(list: s.processes, byMemory: $byMemory, limit: 5)
            }

            Divider()
            HStack {
                Button("Dashboard", action: openDashboard)
                Button("Settings…", action: openSettings)
                Spacer()
                Button("Quit Pulse") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(12)
        .frame(width: 380)
    }
}
