import Foundation

public enum CPUMath {
    public struct CoreTicks: Equatable {
        public var busy: Double
        public var user: Double
        public var system: Double
        public var total: Double
    }

    /// `prev`/`cur` hold 4 tick counters per core (user, system, idle, nice), as
    /// returned by host_processor_info. Counters may wrap, so subtraction wraps too.
    public static func coreTicks(prev: [UInt32], cur: [UInt32]) -> [CoreTicks] {
        precondition(prev.count == cur.count && cur.count % 4 == 0)
        var out: [CoreTicks] = []
        out.reserveCapacity(cur.count / 4)
        var i = 0
        while i < cur.count {
            let user = Double(cur[i + Int(CPU_STATE_USER)] &- prev[i + Int(CPU_STATE_USER)])
                + Double(cur[i + Int(CPU_STATE_NICE)] &- prev[i + Int(CPU_STATE_NICE)])
            let system = Double(cur[i + Int(CPU_STATE_SYSTEM)] &- prev[i + Int(CPU_STATE_SYSTEM)])
            let idle = Double(cur[i + Int(CPU_STATE_IDLE)] &- prev[i + Int(CPU_STATE_IDLE)])
            out.append(CoreTicks(busy: user + system, user: user, system: system, total: user + system + idle))
            i += 4
        }
        return out
    }

    public static func percent(_ part: Double, of total: Double) -> Double {
        total > 0 ? min(100, max(0, part / total * 100)) : 0
    }
}

public final class CPUSampler {
    private let host = mach_host_self()
    private let eCount: Int
    private let pCount: Int
    private var prev: [UInt32] = []
    private var cur: [UInt32] = []
    private var prevTime: UInt64 = 0

    public init() {
        let total = ProcessInfo.processInfo.activeProcessorCount
        if let e = Sysctl.int("hw.perflevel1.logicalcpu"), let p = Sysctl.int("hw.perflevel0.logicalcpu") {
            eCount = e
            pCount = p
        } else {
            eCount = 0
            pCount = total
        }
    }

    public func sample() -> CPUStats? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }

        let n = Int(count) * Int(CPU_STATE_MAX)
        if cur.count != n { cur = Array(repeating: 0, count: n) }
        for i in 0..<n { cur[i] = UInt32(bitPattern: info[i]) }
        vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                      vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))

        let now = monotonicNanos()
        defer {
            swap(&prev, &cur)
            prevTime = now
        }
        guard prev.count == n, now - prevTime < maxSampleGap else { return nil }

        let ticks = CPUMath.coreTicks(prev: prev, cur: cur)
        var busy = 0.0, user = 0.0, system = 0.0, total = 0.0
        var perCore: [Double] = []
        perCore.reserveCapacity(ticks.count)
        for t in ticks {
            busy += t.busy
            user += t.user
            system += t.system
            total += t.total
            perCore.append(CPUMath.percent(t.busy, of: t.total))
        }

        var load = [Double](repeating: 0, count: 3)
        getloadavg(&load, 3)

        return CPUStats(
            total: CPUMath.percent(busy, of: total),
            user: CPUMath.percent(user, of: total),
            system: CPUMath.percent(system, of: total),
            perCore: perCore,
            efficiencyCores: eCount,
            performanceCores: pCount,
            loadAverage: load
        )
    }
}
