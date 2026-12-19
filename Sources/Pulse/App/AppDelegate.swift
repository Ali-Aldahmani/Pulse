import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let prefs = Preferences()
    private lazy var store = MetricsStore(prefs: prefs)
    private lazy var windows = WindowController(store: store, prefs: prefs)
    private lazy var statusBar = StatusBarController(store: store, prefs: prefs, windows: windows)

    func applicationDidFinishLaunching(_ notification: Notification) {
        prefs.onChange = { [weak self] in
            guard let self else { return }
            self.statusBar.rebuildIfNeeded()
            self.store.pushOptions()
        }
        store.onTick = { [weak self] s in self?.statusBar.update(s) }
        statusBar.rebuildIfNeeded()
        store.start()

        if Previews.folder != nil {
            Previews.after(4) {
                self.statusBar.savePreviews {
                    self.windows.savePreviews(pages: DashboardPage.allCases) { NSApp.terminate(nil) }
                }
            }
        }
    }

    /// Opening Pulse again from Finder or Launchpad shows the dashboard.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windows.showDashboard()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
