import CPulse
import Foundation
import IOKit
import IOKit.ps

private func registryNumber(_ entry: io_registry_entry_t, _ key: String) -> NSNumber? {
    IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue() as? NSNumber
}

// MARK: - GPU

public final class GPUSampler {
    private let service: io_service_t

    public init() {
        service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
    }

    deinit { if service != 0 { IOObjectRelease(service) } }

    public func sample() -> GPUStats? {
        guard service != 0,
              let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString,
                                                          kCFAllocatorDefault, 0)?
                  .takeRetainedValue() as? [String: Any] else { return nil }
        func num(_ k: String) -> Double { (stats[k] as? NSNumber)?.doubleValue ?? 0 }
        return GPUStats(
            utilization: num("Device Utilization %"),
            renderer: num("Renderer Utilization %"),
            tiler: num("Tiler Utilization %"),
            memoryInUse: (stats["In use system memory"] as? NSNumber)?.uint64Value ?? 0
        )
    }
}

// MARK: - Temperatures

/// CPU/GPU temperature. SMC keys are about 0.2 ms each and IOHID sensors about 1.4 ms,
/// so the SMC is used when it has temperature keys, reading a few keys per tick in
/// rotation and averaging the latest value of every key.
public final class TemperatureSampler {
    private struct Key {
        let name: String
        let isGPU: Bool
        var value: Double?
    }

    private var keys: [Key] = []
    private var enumerated = false
    private var cursor = 0
    private let keysPerTick = 4
    private var hid = [PulseSensor](repeating: PulseSensor(), count: 128)
    private var sensors: [Sensor] = []
    private var sensorsAge = 0

    public init() {}

    public func sample(includeSensors: Bool) -> TempStats {
        if !enumerated { enumerateSMC() }
        var stats = keys.contains(where: { !$0.isGPU }) ? sampleSMC() : sampleHID()

        // The full list is only for the Sensors page; it is slow, so refresh it every 5 calls.
        if includeSensors {
            if sensors.isEmpty || sensorsAge >= 5 {
                sensors = readAllHID()
                sensorsAge = 0
            }
            sensorsAge += 1
            stats.sensors = sensors
        } else {
            sensors = []
        }
        return stats
    }

    private func sampleSMC() -> TempStats {
        let all = keys.allSatisfy { $0.value == nil }
        let count = all ? keys.count : min(keysPerTick, keys.count)
        for _ in 0..<count {
            var v = 0.0
            let ok = pulse_smc_read(keys[cursor].name, &v) == 1 && v > 0 && v < 150
            keys[cursor].value = ok ? v : nil
            cursor = (cursor + 1) % keys.count
        }
        var cpuSum = 0.0, cpuN = 0.0, cpuMax = 0.0, gpuSum = 0.0, gpuN = 0.0
        for k in keys {
            guard let v = k.value else { continue }
            if k.isGPU { gpuSum += v; gpuN += 1 } else { cpuSum += v; cpuN += 1; cpuMax = max(cpuMax, v) }
        }
        return TempStats(cpu: cpuN > 0 ? cpuSum / cpuN : nil, cpuMax: cpuN > 0 ? cpuMax : nil,
                         gpu: gpuN > 0 ? gpuSum / gpuN : nil, sensors: [])
    }

    private func sampleHID() -> TempStats {
        let mask: Int32 = (1 << PULSE_SENSOR_CPU) | (1 << PULSE_SENSOR_GPU) | (1 << PULSE_SENSOR_SOC)
        let n = hid.withUnsafeMutableBufferPointer { Int(pulse_hid_temperatures($0.baseAddress, Int32($0.count), mask)) }
        var cpu = (sum: 0.0, n: 0.0, max: 0.0), soc = (sum: 0.0, n: 0.0, max: 0.0), gpu = (sum: 0.0, n: 0.0)
        for i in 0..<n {
            let s = hid[i]
            switch s.kind {
            case Int32(PULSE_SENSOR_CPU): cpu.sum += s.value; cpu.n += 1; cpu.max = max(cpu.max, s.value)
            case Int32(PULSE_SENSOR_SOC): soc.sum += s.value; soc.n += 1; soc.max = max(soc.max, s.value)
            case Int32(PULSE_SENSOR_GPU): gpu.sum += s.value; gpu.n += 1
            default: break
            }
        }
        let c = cpu.n > 0 ? cpu : soc
        return TempStats(cpu: c.n > 0 ? c.sum / c.n : nil, cpuMax: c.n > 0 ? c.max : nil,
                         gpu: gpu.n > 0 ? gpu.sum / gpu.n : nil, sensors: [])
    }

    private func readAllHID() -> [Sensor] {
        let n = hid.withUnsafeMutableBufferPointer { Int(pulse_hid_temperatures($0.baseAddress, Int32($0.count), ~0)) }
        var out: [Sensor] = []
        for i in 0..<n {
            let name = withUnsafeBytes(of: hid[i].name) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            out.append(Sensor(name: name, value: hid[i].value))
        }
        // Several sensors can share a name; keep names unique for the list.
        var seen: [String: Int] = [:]
        for i in out.indices {
            let c = seen[out[i].name, default: 0]
            seen[out[i].name] = c + 1
            if c > 0 { out[i].name += " #\(c + 1)" }
        }
        return out.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Done once (about 0.7 s on an M2, on the sampling queue): CPU keys start with Tp/Te, GPU keys with Tg.
    private func enumerateSMC() {
        enumerated = true
        var key = [CChar](repeating: 0, count: 5)
        var type = [CChar](repeating: 0, count: 5)
        for i in 0..<Int(pulse_smc_key_count()) {
            guard pulse_smc_key_at(Int32(i), &key, &type) == 1, String(cString: type) == "flt " else { continue }
            let k = String(cString: key)
            if k.hasPrefix("Tp") || k.hasPrefix("Te") { keys.append(Key(name: k, isGPU: false)) }
            else if k.hasPrefix("Tg") { keys.append(Key(name: k, isGPU: true)) }
        }
    }
}

// MARK: - Power and fans

public final class PowerSampler {
    private var hasSystemPower = true

    public init() {}

    /// `detailed` adds the CPU/GPU/ANE/DRAM split from IOReport (about 3 ms);
    /// the whole-Mac figure from the SMC costs about 0.2 ms.
    public func sample(detailed: Bool) -> PowerStats {
        var stats = PowerStats()
        if detailed {
            var p = PulsePower()
            if pulse_power_sample(&p) == 1 {
                stats.cpu = p.cpu_w
                stats.gpu = p.gpu_w
                stats.ane = p.ane_w
                stats.dram = p.dram_w
            }
        }
        if hasSystemPower {
            var w = 0.0
            if pulse_smc_read("PSTR", &w) == 1, w > 0 { stats.system = w } else { hasSystemPower = false }
        }
        return stats
    }
}

public final class FanSampler {
    private lazy var count: Int = {
        var n = 0.0
        return pulse_smc_read("FNum", &n) == 1 ? Int(n) : 0
    }()

    public init() {}

    public func sample() -> FanStats {
        var fans: [Fan] = []
        for i in 0..<count {
            var rpm = 0.0, mx = 0.0
            guard pulse_smc_read("F\(i)Ac", &rpm) == 1 else { continue }
            let hasMax = pulse_smc_read("F\(i)Mx", &mx) == 1
            fans.append(Fan(id: i, rpm: rpm, maxRPM: hasMax ? mx : nil))
        }
        return FanStats(fans: fans)
    }
}

// MARK: - Battery

public final class BatterySampler {
    private let service: io_service_t

    public init() {
        service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    }

    deinit { if service != 0 { IOObjectRelease(service) } }

    public func sample() -> BatteryStats? {
        guard service != 0,
              let current = registryNumber(service, "CurrentCapacity")?.doubleValue,
              let maxCap = registryNumber(service, "MaxCapacity")?.doubleValue, maxCap > 0 else { return nil }

        var health: Double?
        if let raw = registryNumber(service, "AppleRawMaxCapacity")?.doubleValue,
           let design = registryNumber(service, "DesignCapacity")?.doubleValue, design > 0 {
            health = min(100, raw / design * 100)
        }

        var watts: Double?
        if let mv = registryNumber(service, "Voltage")?.doubleValue,
           let ma = registryNumber(service, "Amperage")?.int64Value {
            watts = mv * Double(ma) / 1_000_000
        }

        var minutes: Int?
        if let t = registryNumber(service, "TimeRemaining")?.intValue, t > 0, t < 0xFFFF { minutes = t }

        return BatteryStats(
            percent: min(100, current / maxCap * 100),
            isCharging: registryNumber(service, "IsCharging")?.boolValue ?? false,
            isPluggedIn: registryNumber(service, "ExternalConnected")?.boolValue ?? false,
            isFullyCharged: registryNumber(service, "FullyCharged")?.boolValue ?? false,
            cycleCount: registryNumber(service, "CycleCount")?.intValue,
            health: health,
            watts: watts,
            minutesRemaining: minutes
        )
    }
}

// MARK: - Disk

public final class DiskSampler {
    private var drivers: [io_object_t] = []
    private var lastDriverRefresh: UInt64 = 0
    private var prev: (read: UInt64, write: UInt64, time: UInt64)?
    private var space: (free: UInt64, total: UInt64)?
    private var lastSpaceRefresh: UInt64 = 0

    public init() {}

    deinit { drivers.forEach { IOObjectRelease($0) } }

    /// Driver handles are kept; the list is refreshed every minute to pick up new disks.
    private func refreshDrivers(now: UInt64) {
        drivers.forEach { IOObjectRelease($0) }
        drivers.removeAll()
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iter)
                == KERN_SUCCESS else { return }
        while case let s = IOIteratorNext(iter), s != 0 { drivers.append(s) }
        IOObjectRelease(iter)
        lastDriverRefresh = now
    }

    public func sample() -> DiskStats {
        let now = monotonicNanos()
        if drivers.isEmpty || now - lastDriverRefresh > 60_000_000_000 { refreshDrivers(now: now) }

        var read: UInt64 = 0, write: UInt64 = 0
        for d in drivers {
            guard let stats = IORegistryEntryCreateCFProperty(d, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] else { continue }
            read += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            write += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }

        var stats = DiskStats(readRate: 0, writeRate: 0)
        if let p = prev, now - p.time < maxSampleGap, now > p.time {
            let dt = Double(now - p.time) / 1e9
            stats.readRate = read >= p.read ? Double(read - p.read) / dt : 0
            stats.writeRate = write >= p.write ? Double(write - p.write) / dt : 0
        }
        prev = (read, write, now)

        // Free space changes slowly and this call is comparatively slow: every 30 s.
        if space == nil || now - lastSpaceRefresh > 30_000_000_000 {
            let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
            if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
               let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity {
                space = (UInt64(max(0, free)), UInt64(max(0, total)))
            }
            lastSpaceRefresh = now
        }
        stats.freeBytes = space?.free
        stats.totalBytes = space?.total
        return stats
    }
}

// MARK: - Network

public final class NetworkSampler {
    private var prev: (i: UInt64, o: UInt64, time: UInt64)?

    public init() {}

    public func sample() -> NetStats? {
        var i: UInt64 = 0, o: UInt64 = 0
        guard pulse_net_bytes(&i, &o) == 1 else { return nil }
        let now = monotonicNanos()
        var stats = NetStats(inRate: 0, outRate: 0, totalIn: i, totalOut: o)
        if let p = prev, now - p.time < maxSampleGap, now > p.time {
            let dt = Double(now - p.time) / 1e9
            stats.inRate = i >= p.i ? Double(i - p.i) / dt : 0
            stats.outRate = o >= p.o ? Double(o - p.o) / dt : 0
        }
        prev = (i, o, now)
        return stats
    }
}
