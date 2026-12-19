import AppKit
import Observation
import PulseCore

enum DashboardPage: String, CaseIterable, Identifiable {
    case overview, cpu, memory, gpu, sensors, power, network, disk, processes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .cpu: "CPU"
        case .memory: "Memory"
        case .gpu: "GPU"
        case .sensors: "Sensors & Fans"
        case .power: "Power & Battery"
        case .network: "Network"
        case .disk: "Disk"
        case .processes: "Processes"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .gpu: "square.stack.3d.up"
        case .sensors: "thermometer.medium"
        case .power: "bolt"
        case .network: "network"
        case .disk: "internaldrive"
        case .processes: "list.bullet"
        }
    }
}

/// Latest values and history for the UI. Sampling itself runs on a background queue.
@MainActor @Observable
final class MetricsStore {
    private(set) var snapshot = Snapshot()
    /// Bumped on every tick so views that draw history redraw; the history itself is
    /// not observed so appending to it never copies the buffers.
    private(set) var historyVersion = 0
    @ObservationIgnored private(set) var history = History()

    var dropdownOpen = false { didSet { if dropdownOpen != oldValue { pushOptions() } } }
    var dashboardVisible = false { didSet { if dashboardVisible != oldValue { pushOptions() } } }
    var dashboardPage: DashboardPage = .overview { didSet { if dashboardPage != oldValue { pushOptions() } } }
    /// The menu bar item whose hover card is showing.
    var hoverReading: Reading? { didSet { if hoverReading != oldValue { pushOptions() } } }

    /// The menu bar items update from here, without SwiftUI observation.
    @ObservationIgnored var onTick: ((Snapshot) -> Void)?

    @ObservationIgnored private let prefs: Preferences
    @ObservationIgnored private let sampler = BackgroundSampler()
    @ObservationIgnored private var screenAsleep = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(prefs: Preferences) {
        self.prefs = prefs
        sampler.onSnapshot = { [weak self] s in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.apply(s) }
            }
        }
        observeSystem()
    }

    func start() { pushOptions() }

    private func apply(_ s: Snapshot) {
        snapshot = s
        history.append(s)
        historyVersion &+= 1
        onTick?(s)
    }

    /// Recomputes what to sample from what is visible right now.
    func pushOptions() {
        let dashboardProcesses = dashboardVisible && (dashboardPage == .processes
            || (dashboardPage == .overview && prefs.setting(.processes)?.dashboard == true))
        let demand = ReadingSetting.demand(for: prefs.readings, dropdownOpen: dropdownOpen,
                                           dashboardOpen: dashboardVisible,
                                           dashboardNeedsProcesses: dashboardProcesses)
        let options = SamplingEngine.Options(
            demand: demand,
            includeSensorNames: dashboardVisible && dashboardPage == .sensors,
            processLimit: dashboardVisible && dashboardPage == .processes ? 40 : (dashboardVisible ? 8 : 5),
            detailedPower: dropdownOpen || dashboardVisible || hoverReading == .power
        )
        var interval = prefs.refreshInterval
        if ProcessInfo.processInfo.isLowPowerModeEnabled { interval = max(interval, 3) }
        sampler.configure(options, interval: interval, paused: screenAsleep)
    }

    /// Pause while the screen sleeps or is locked; slow down in Low Power Mode.
    private func observeSystem() {
        let ws = NSWorkspace.shared.notificationCenter
        let dnc = DistributedNotificationCenter.default()
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ asleep: Bool?) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let asleep { self.screenAsleep = asleep }
                    self.pushOptions()
                }
            })
        }
        on(ws, NSWorkspace.screensDidSleepNotification, true)
        on(ws, NSWorkspace.screensDidWakeNotification, false)
        on(dnc, Notification.Name("com.apple.screenIsLocked"), true)
        on(dnc, Notification.Name("com.apple.screenIsUnlocked"), false)
        on(NotificationCenter.default, .NSProcessInfoPowerStateDidChange, nil)
    }
}

/// One timer on a utility-QoS queue; every sampler runs on it.
final class BackgroundSampler: @unchecked Sendable {
    var onSnapshot: ((Snapshot) -> Void)?

    private let queue = DispatchQueue(label: "app.pulse.sampler", qos: .utility)
    // Everything below is only touched on `queue`.
    private lazy var engine = SamplingEngine()
    private var timer: DispatchSourceTimer?
    private var options = SamplingEngine.Options(demand: [])
    private var interval: Double = 0

    func configure(_ newOptions: SamplingEngine.Options, interval newInterval: Double, paused: Bool) {
        queue.async { [self] in
            let needsMore = !options.demand.isSuperset(of: newOptions.demand)
                || (newOptions.includeSensorNames && !options.includeSensorNames)
                || newOptions.processLimit > options.processLimit
            options = newOptions

            if paused || newOptions.demand.isEmpty {
                timer?.cancel()
                timer = nil
                return
            }
            if timer == nil || newInterval != interval {
                interval = newInterval
                timer?.cancel()
                let t = DispatchSource.makeTimerSource(queue: queue)
                t.schedule(deadline: .now(), repeating: newInterval,
                           leeway: .milliseconds(Int(newInterval * 100)))
                t.setEventHandler { [weak self] in self?.tick() }
                t.resume()
                timer = t
            } else if needsMore {
                // Something new became visible: fill it now instead of on the next tick.
                tick()
            }
        }
    }

    private func tick() {
        let s = engine.sample(options)
        onSnapshot?(s)
    }
}
