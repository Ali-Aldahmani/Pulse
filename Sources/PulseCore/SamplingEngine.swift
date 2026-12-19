import Foundation

/// Owns every sampler. Not thread-safe: call it from one serial queue.
public final class SamplingEngine {
    public let cpu = CPUSampler()
    public let memory = MemorySampler()
    public let gpu = GPUSampler()
    public let temps = TemperatureSampler()
    public let power = PowerSampler()
    public let fans = FanSampler()
    public let battery = BatterySampler()
    public let network = NetworkSampler()
    public let disk = DiskSampler()
    public let processes = ProcessSampler()

    private var last = Snapshot()
    private var tick = 0
    private var lastProcessLimit = 0

    public init() {}

    public struct Options: Sendable, Equatable {
        public var demand: Demand
        public var includeSensorNames: Bool
        public var processLimit: Int
        public var detailedPower: Bool

        public init(demand: Demand, includeSensorNames: Bool = false, processLimit: Int = 5, detailedPower: Bool = false) {
            self.demand = demand
            self.includeSensorNames = includeSensorNames
            self.processLimit = processLimit
            self.detailedPower = detailedPower
        }
    }

    public func sample(_ o: Options) -> Snapshot {
        tick += 1
        let d = o.demand
        var s = Snapshot()
        s.thermal = ThermalLevel(ProcessInfo.processInfo.thermalState)

        if d.contains(.cpu) { s.cpu = cpu.sample() }
        if d.contains(.memory) { s.memory = memory.sample() }
        if d.contains(.gpu) { s.gpu = gpu.sample() }
        if d.contains(.temps) { s.temps = temps.sample(includeSensors: o.includeSensorNames) }
        if d.contains(.power) { s.power = power.sample(detailed: o.detailedPower) }
        if d.contains(.fans) { s.fans = fans.sample() }
        if d.contains(.network) { s.network = network.sample() }
        if d.contains(.disk) { s.disk = disk.sample() }
        // Slow-changing or expensive readings run less often and carry the last value.
        if d.contains(.battery) {
            s.battery = (last.battery == nil || tick % 5 == 0) ? battery.sample() : last.battery
        }
        if d.contains(.processes) {
            let refresh = last.processes?.measured != true || tick % 2 == 0 || o.processLimit != lastProcessLimit
            s.processes = refresh ? processes.sample(limit: o.processLimit) : last.processes
            lastProcessLimit = o.processLimit
        }

        last = s
        return s
    }
}
