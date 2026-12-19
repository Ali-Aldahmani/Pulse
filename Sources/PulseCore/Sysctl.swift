import Darwin

enum Sysctl {
    static func int(_ name: String) -> Int? {
        var v: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &v, &size, nil, 0) == 0 else { return nil }
        if size == 4 { return Int(Int32(truncatingIfNeeded: v)) }
        return Int(v)
    }

    static func get<T>(_ name: String, _ value: inout T) -> Bool {
        var size = MemoryLayout<T>.size
        return withUnsafeMutableBytes(of: &value) { sysctlbyname(name, $0.baseAddress, &size, nil, 0) } == 0
    }
}

@inline(__always)
func monotonicNanos() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
}

/// Delta-based samplers drop the baseline after a long pause so the first
/// value after resuming isn't an average over minutes.
let maxSampleGap: UInt64 = 10_000_000_000
