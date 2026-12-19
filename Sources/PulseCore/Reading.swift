import Foundation

/// Which samplers need to run.
public struct Demand: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let cpu = Demand(rawValue: 1 << 0)
    public static let memory = Demand(rawValue: 1 << 1)
    public static let temps = Demand(rawValue: 1 << 2)
    public static let gpu = Demand(rawValue: 1 << 3)
    public static let power = Demand(rawValue: 1 << 4)
    public static let fans = Demand(rawValue: 1 << 5)
    public static let battery = Demand(rawValue: 1 << 6)
    public static let network = Demand(rawValue: 1 << 7)
    public static let disk = Demand(rawValue: 1 << 8)
    public static let processes = Demand(rawValue: 1 << 9)

    public static let allButProcesses: Demand = [.cpu, .memory, .temps, .gpu, .power, .fans, .battery, .network, .disk]
}

/// One thing the user can show or hide.
public enum Reading: String, CaseIterable, Codable, Identifiable, Sendable {
    case cpu, memory, pressure, swap, cpuTemp, gpu, power, fan, battery, network, disk, processes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .pressure: "Memory Pressure"
        case .swap: "Swap"
        case .cpuTemp: "CPU Temperature"
        case .gpu: "GPU"
        case .power: "Power"
        case .fan: "Fans"
        case .battery: "Battery"
        case .network: "Network"
        case .disk: "Disk"
        case .processes: "Top Processes"
        }
    }

    /// Text used by the "label" menu bar style.
    public var shortLabel: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "RAM"
        case .pressure: "MEM"
        case .swap: "SWP"
        case .cpuTemp: "TMP"
        case .gpu: "GPU"
        case .power: "PWR"
        case .fan: "FAN"
        case .battery: "BAT"
        case .network: "NET"
        case .disk: "DSK"
        case .processes: "TOP"
        }
    }

    /// SF Symbol name.
    public var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .pressure: "gauge.with.dots.needle.67percent"
        case .swap: "arrow.left.arrow.right"
        case .cpuTemp: "thermometer.medium"
        case .gpu: "square.stack.3d.up"
        case .power: "bolt"
        case .fan: "fan"
        case .battery: "battery.75percent"
        case .network: "network"
        case .disk: "internaldrive"
        case .processes: "list.bullet"
        }
    }

    public var supportsMenuBar: Bool { self != .processes }

    public var demand: Demand {
        switch self {
        case .cpu: .cpu
        case .memory, .pressure, .swap: .memory
        case .cpuTemp: .temps
        case .gpu: .gpu
        case .power: .power
        case .fan: .fans
        case .battery: .battery
        case .network: .network
        case .disk: .disk
        case .processes: .processes
        }
    }
}

public enum MenuBarStyle: String, Codable, CaseIterable, Sendable {
    case icon, label, value, graph

    public var title: String {
        switch self {
        case .icon: "Icon + value"
        case .label: "Label + value"
        case .value: "Value only"
        case .graph: "Mini graph"
        }
    }
}

/// Where a reading is shown. The array order is the display order everywhere.
public struct ReadingSetting: Codable, Identifiable, Equatable, Sendable {
    public var reading: Reading
    public var menuBar: Bool
    public var dropdown: Bool
    public var dashboard: Bool
    public var style: MenuBarStyle

    public var id: Reading { reading }

    public init(_ reading: Reading, menuBar: Bool, dropdown: Bool, dashboard: Bool, style: MenuBarStyle = .icon) {
        self.reading = reading
        self.menuBar = menuBar && reading.supportsMenuBar
        self.dropdown = dropdown
        self.dashboard = dashboard
        self.style = style
    }

    public static let defaults: [ReadingSetting] = [
        .init(.cpu, menuBar: true, dropdown: true, dashboard: true),
        .init(.memory, menuBar: true, dropdown: true, dashboard: true),
        .init(.cpuTemp, menuBar: true, dropdown: true, dashboard: true),
        .init(.gpu, menuBar: true, dropdown: true, dashboard: true),
        .init(.pressure, menuBar: false, dropdown: true, dashboard: true),
        .init(.swap, menuBar: false, dropdown: false, dashboard: true),
        .init(.power, menuBar: false, dropdown: true, dashboard: true),
        .init(.fan, menuBar: false, dropdown: false, dashboard: true),
        .init(.battery, menuBar: false, dropdown: true, dashboard: true),
        .init(.network, menuBar: false, dropdown: true, dashboard: true),
        .init(.disk, menuBar: false, dropdown: false, dashboard: true),
        .init(.processes, menuBar: false, dropdown: true, dashboard: true),
    ]

    /// Keeps the saved order and choices, drops unknown entries and appends readings
    /// added in newer versions.
    public static func merged(saved: [ReadingSetting]) -> [ReadingSetting] {
        var seen = Set<Reading>()
        var result: [ReadingSetting] = []
        for var s in saved where !seen.contains(s.reading) {
            seen.insert(s.reading)
            if !s.reading.supportsMenuBar { s.menuBar = false }
            result.append(s)
        }
        for d in defaults where !seen.contains(d.reading) {
            result.append(d)
        }
        return result
    }

    /// What must be sampled for the places that are currently visible.
    public static func demand(for settings: [ReadingSetting], dropdownOpen: Bool, dashboardOpen: Bool,
                              dashboardNeedsProcesses: Bool) -> Demand {
        var d: Demand = []
        for s in settings {
            if s.menuBar && s.reading.supportsMenuBar { d.formUnion(s.reading.demand) }
            if dropdownOpen && s.dropdown { d.formUnion(s.reading.demand) }
        }
        if dashboardOpen {
            d.formUnion(.allButProcesses)
            if dashboardNeedsProcesses { d.insert(.processes) }
        }
        return d
    }
}
