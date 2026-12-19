import AppKit
import PulseCore
import SwiftUI

/// Dashboard and Settings windows. Their views exist only while the window is open,
/// and the Dock icon shows only while one of them is open.
@MainActor
final class WindowController: NSObject, NSWindowDelegate {
    private let store: MetricsStore
    private let prefs: Preferences
    private var dashboard: NSWindow?
    private var settings: NSWindow?
    private var occlusionObserver: NSObjectProtocol?

    init(store: MetricsStore, prefs: Preferences) {
        self.store = store
        self.prefs = prefs
    }

    func showDashboard() {
        if dashboard == nil {
            let host = NSHostingController(rootView: DashboardView(store: store, prefs: prefs))
            // Let SwiftUI's .toolbar and navigation title reach this AppKit window.
            host.sceneBridgingOptions = [.toolbars, .title]
            let w = NSWindow(contentViewController: host)
            w.toolbarStyle = .unified
            w.title = "Pulse"
            w.styleMask.insert([.resizable, .fullSizeContentView])
            w.setContentSize(NSSize(width: 960, height: 640))
            w.contentMinSize = NSSize(width: 760, height: 480)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.setFrameAutosaveName("PulseDashboard")
            if !w.setFrameUsingName("PulseDashboard") { w.center() }
            // Sample for the dashboard only while some of it is actually on screen.
            occlusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: w, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let w = self.dashboard else { return }
                    self.store.dashboardVisible = w.occlusionState.contains(.visible)
                }
            }
            dashboard = w
        }
        store.dashboardVisible = true
        present(dashboard!)
    }

    func showSettings() {
        if settings == nil {
            // Toolbar tabs, like the system's own Settings windows. Each pane sizes itself.
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            for (title, symbol, view) in [("Readings", "chart.bar.xaxis", AnyView(ReadingsSettings(prefs: prefs))),
                                          ("General", "gearshape", AnyView(GeneralSettings(prefs: prefs)))] {
                let host = NSHostingController(rootView: view)
                host.sizingOptions = .preferredContentSize
                host.title = title
                let item = NSTabViewItem(viewController: host)
                item.label = title
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
                tabs.addTabViewItem(item)
            }
            let w = NSWindow(contentViewController: tabs)
            w.toolbarStyle = .preference
            w.styleMask.remove(.resizable)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            settings = w
        }
        present(settings!)
    }

    func savePreviews(pages: [DashboardPage], then next: @escaping @MainActor () -> Void) {
        showDashboard()
        var remaining = pages
        func step() {
            guard let page = remaining.first else {
                // The dashboard samples everything, so every hover card has data now.
                for r in Reading.allCases {
                    if let card = HoverCard.make(r, store.snapshot, prefs: prefs) {
                        Previews.render(card, "hover-\(r.rawValue)", width: 290, dark: true)
                    }
                }
                // Each card with its screenshot button showing, and what the button saves for RAM.
                for r in Reading.allCases {
                    guard var card = HoverCard.make(r, store.snapshot, prefs: prefs) else { continue }
                    card.action = HoverCard.HeaderAction(symbol: "camera", help: "", perform: {})
                    Previews.render(card, "hover-\(r.rawValue)-camera", width: 290, dark: true)
                }
                if let card = HoverCard.make(.memory, store.snapshot, prefs: prefs), let folder = Previews.folder {
                    for dark in [true, false] {
                        if let png = CardSnapshot.image(card, dark: dark, scale: 2)?.representation(using: .png, properties: [:]) {
                            try? png.write(to: folder.appendingPathComponent("snapshot-memory-\(dark ? "dark" : "light").png"))
                        }
                    }
                }
                if let w = dashboard {
                    print("dashboard title='\(w.title)' toolbar items=\(w.toolbar?.items.map { $0.label.isEmpty ? $0.itemIdentifier.rawValue : $0.label } ?? [])")
                }
                dashboard?.close()
                showSettings()
                Previews.after(1) {
                    if let w = self.settings {
                        let screen = w.screen?.visibleFrame ?? .zero
                        print("settings frame height=\(Int(w.frame.height)) title='\(w.title)' toolbar items=\(w.toolbar?.items.map(\.label) ?? []); screen visible height=\(Int(screen.height))")
                    }
                    if let v = self.settings?.contentView { Previews.save(v, "settings") }
                    self.settings?.close()
                    next()
                }
                return
            }
            remaining.removeFirst()
            store.dashboardPage = page
            Previews.after(2.5) {
                Previews.render(DashboardPageView(page: page, store: self.store, prefs: self.prefs),
                                "dashboard-\(page.rawValue)", width: 760, dark: page != .overview)
                step()
            }
        }
        Previews.after(1) { step() }
    }

    private func present(_ w: NSWindow) {
        NSApp.setActivationPolicy(.regular)
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow else { return }
        if w === dashboard {
            if let o = occlusionObserver { NotificationCenter.default.removeObserver(o) }
            occlusionObserver = nil
            store.dashboardVisible = false
            DispatchQueue.main.async { [weak self] in self?.dashboard = nil }
        } else if w === settings {
            DispatchQueue.main.async { [weak self] in self?.settings = nil }
        }
        let otherOpen = [dashboard, settings].contains { $0 != nil && $0 !== w && $0!.isVisible }
        if !otherOpen { NSApp.setActivationPolicy(.accessory) }
    }
}
