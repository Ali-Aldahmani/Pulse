import Foundation

public struct CPUStats: Sendable, Equatable {
    /// 0...100
    public var total: Double
    public var user: Double
    public var system: Double
    /// Per logical core, 0...100. Efficiency cores come first on Apple Silicon.
    public var perCore: [Double]
    public var efficiencyCores: Int
    public var performanceCores: Int
    public var loadAverage: [Double]

    public var eCluster: Double? {
        guard efficiencyCores > 0, perCore.count >= efficiencyCores else { return nil }
        return perCore.prefix(efficiencyCores).reduce(0, +) / Double(efficiencyCores)
    }

    public var pCluster: Double? {
        let p = perCore.dropFirst(efficiencyCores)
        guard !p.isEmpty else { return nil }
        return p.reduce(0, +) / Double(p.count)
    }

    public init(total: Double, user: Double, system: Double, perCore: [Double],
                efficiencyCores: Int, performanceCores: Int, loadAverage: [Double]) {
        self.total = total
        self.user = user
        self.system = system
        self.perCore = perCore
        self.efficiencyCores = efficiencyCores
        self.performanceCores = performanceCores
        self.loadAverage = loadAverage
    }
}

public enum MemoryPressure: Int, Sendable, Equatable {
    case normal = 1, warning = 2, critical = 4

    public var title: String {
        switch self {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }
}

public struct MemoryStats: Sendable, Equatable {
    public var total: UInt64
    public var used: UInt64
    public var app: UInt64
    public var wired: UInt64
    public var compressed: UInt64
    public var cached: UInt64
    public var free: UInt64
    public var swapUsed: UInt64
    public var swapTotal: UInt64
    public var pressure: MemoryPressure

    public var usedPercent: Double { total > 0 ? Double(used) / Double(total) * 100 : 0 }

    /// Same breakdown as Activity Monitor: used = app + wired + compressed.
    public static func compute(pageSize: UInt64, total: UInt64, internalPages: UInt64,
                               purgeablePages: UInt64, wiredPages: UInt64, compressedPages: UInt64,
                               externalPages: UInt64) -> (used: UInt64, app: UInt64, wired: UInt64,
                                                          compressed: UInt64, cached: UInt64, free: UInt64) {
        let app = (internalPages > purgeablePages ? internalPages - purgeablePages : 0) * pageSize
        let wired = wiredPages * pageSize
        let compressed = compressedPages * pageSize
        let cached = (externalPages + purgeablePages) * pageSize
        let used = app + wired + compressed
        let free = total > used + cached ? total - used - cached : 0
        return (used, app, wired, compressed, cached, free)
    }
}

public struct GPUStats: Sendable, Equatable {
    public var utilization: Double
    public var renderer: Double
    public var tiler: Double
    public var memoryInUse: UInt64
}

public struct Sensor: Sendable, Equatable, Identifiable {
    public var name: String
    public var value: Double
    public var id: String { name }
}

public struct TempStats: Sendable, Equatable {
    public var cpu: Double?
    public var cpuMax: Double?
    public var gpu: Double?
    /// Only filled when asked for (the dashboard's Sensors page).
    public var sensors: [Sensor]
}

public struct PowerStats: Sendable, Equatable {
    public var cpu: Double?
    public var gpu: Double?
    public var ane: Double?
    public var dram: Double?
    /// Whole Mac, from the SMC (PSTR). Not every model has it.
    public var system: Double?

    public var package: Double? {
        guard let cpu, let gpu else { return nil }
        return cpu + gpu + (ane ?? 0)
    }
}

public struct Fan: Sendable, Equatable, Identifiable {
    public var id: Int
    public var rpm: Double
    public var maxRPM: Double?
}

public struct FanStats: Sendable, Equatable {
    public var fans: [Fan]
}

public struct BatteryStats: Sendable, Equatable {
    public var percent: Double
    public var isCharging: Bool
    public var isPluggedIn: Bool
    public var isFullyCharged: Bool
    public var cycleCount: Int?
    /// Max capacity vs design capacity, 0...100.
    public var health: Double?
    /// Positive = charging, negative = discharging.
    public var watts: Double?
    public var minutesRemaining: Int?
}

public struct NetStats: Sendable, Equatable {
    public var inRate: Double
    public var outRate: Double
    public var totalIn: UInt64
    public var totalOut: UInt64
}

public struct DiskStats: Sendable, Equatable {
    public var readRate: Double
    public var writeRate: Double
    public var freeBytes: UInt64?
    public var totalBytes: UInt64?
}

public struct ProcessRow: Sendable, Equatable, Identifiable {
    public var pid: Int32
    public var name: String
    /// Path of the .app bundle when the process is an app.
    public var bundlePath: String?
    public var cpu: Double
    public var memory: UInt64
    public var id: Int32 { pid }
}

public struct ProcessList: Sendable, Equatable {
    public var byCPU: [ProcessRow]
    public var byMemory: [ProcessRow]
    /// False on the first pass, which only records a baseline: CPU % is not known yet.
    public var measured: Bool
}

public enum ThermalLevel: Int, Sendable, Equatable {
    case nominal, fair, serious, critical

    public init(_ s: ProcessInfo.ThermalState) {
        switch s {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .nominal
        }
    }

    public var title: String {
        switch self {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious (throttling)"
        case .critical: "Critical (throttling)"
        }
    }
}

public struct Snapshot: Sendable, Equatable {
    public var time = Date()
    public var cpu: CPUStats?
    public var memory: MemoryStats?
    public var gpu: GPUStats?
    public var temps: TempStats?
    public var power: PowerStats?
    public var fans: FanStats?
    public var battery: BatteryStats?
    public var network: NetStats?
    public var disk: DiskStats?
    public var processes: ProcessList?
    public var thermal: ThermalLevel = .nominal

    public init() {}
}
