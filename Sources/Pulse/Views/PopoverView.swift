import AppKit
import PulseCore
import SwiftUI

/// The dropdown shown when clicking any menu bar item.
struct PopoverView: View {
    let store: MetricsStore
    let prefs: Preferences
    let openDashboard: () -> Void
    let openSettings: () -> Void
    /// Room on screen under the menu bar. The cards and processes scroll if they need more.
    var maxHeight: CGFloat = .infinity
    @State private var byMemory = false

    var body: some View {
        let s = store.snapshot
        let _ = store.historyVersion
        let presenter = Presenter(prefs: prefs)
        let cards = prefs.readings.filter { $0.dropdown && $0.reading != .processes }.map(\.reading)
        let showProcesses = prefs.setting(.processes)?.dropdown == true

        VStack(alignment: .leading, spacing: 10) {
            header(s)

            if cards.isEmpty && !showProcesses {
                Text("No readings are turned on for the dropdown. Choose them in Settings → Readings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if maxHeight.isFinite {
                ScrollView { middle(cards, s, presenter, showProcesses) }
                    .scrollBounceBehavior(.basedOnSize)
                    // Header and footer take about 140 pt; the middle gets the rest and scrolls past it.
                    .frame(maxHeight: max(200, maxHeight - 140))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // Preview images: ImageRenderer can't draw a scroll view.
                middle(cards, s, presenter, showProcesses)
            }

            Divider().padding(.horizontal, -12)

            VStack(spacing: 0) {
                Button(action: openDashboard) { MenuRowLabel(title: "Open Dashboard…", shortcut: "⌘D") }
                    .keyboardShortcut("d", modifiers: .command)
                Button(action: openSettings) { MenuRowLabel(title: "Pulse Settings…", shortcut: "⌘,") }
                    .keyboardShortcut(",", modifiers: .command)
            }
            .buttonStyle(MenuRowButtonStyle())
            .padding(.horizontal, -6)
            .padding(.top, -4)
        }
        .padding(12)
        .frame(width: 380)
    }

    private func middle(_ cards: [Reading], _ s: Snapshot, _ presenter: Presenter, _ showProcesses: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(cards) { r in
                    ReadingCard(reading: r, snapshot: s, history: store.history, presenter: presenter)
                }
            }
            if showProcesses {
                ProcessListView(list: s.processes, byMemory: $byMemory, limit: 5)
            }
        }
    }

    private func header(_ s: Snapshot) -> some View {
        HStack(spacing: 8) {
            Text("Pulse").font(.title3.weight(.semibold))
            if s.thermal != .nominal {
                Label(s.thermal.title, systemImage: "thermometer.sun.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
            Spacer()
            Button(action: openDashboard) { Image(systemName: "chart.bar.xaxis") }
                .buttonStyle(CircleIconButtonStyle())
                .help("Open Dashboard")
                .accessibilityLabel("Open Dashboard")
            Button(action: openSettings) { Image(systemName: "gearshape") }
                .buttonStyle(CircleIconButtonStyle())
                .help("Pulse Settings")
                .accessibilityLabel("Pulse Settings")
            Menu {
                Button("Open Dashboard…", action: openDashboard)
                Button("Pulse Settings…", action: openSettings)
                Divider()
                Button("Quit Pulse") { NSApp.terminate(nil) }
                    .keyboardShortcut("q", modifiers: .command)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .background(.quaternary, in: Circle())
                    .contentShape(Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
            .accessibilityLabel("More")
        }
    }
}

/// A row like the ones at the bottom of the system's own menu bar extras.
private struct MenuRowLabel: View {
    let title: String
    let shortcut: String

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(shortcut).foregroundStyle(.secondary)
        }
    }
}

/// Full-width row that fills with the accent color under the pointer.
struct MenuRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.body)
                .foregroundStyle(hovering ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(hovering ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .opacity(configuration.isPressed ? 0.8 : 1)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

/// Round icon button for the dropdown's header.
struct CircleIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        IconCircle(configuration: configuration)
    }

    private struct IconCircle: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(hovering ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.quaternary), in: Circle())
                .opacity(configuration.isPressed ? 0.7 : 1)
                .contentShape(Circle())
                .onHover { hovering = $0 }
        }
    }
}
