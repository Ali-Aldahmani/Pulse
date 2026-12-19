import CPulse
import Foundation

/// Lists processes this user can inspect (others' processes need root and are skipped).
public final class ProcessSampler {
    private var pids = [Int32](repeating: 0, count: 8192)
    private var prevCPU: [Int32: UInt64] = [:]
    private var prevTime: UInt64 = 0
    private var names: [Int32: (name: String, bundle: String?)] = [:]
    private var pathBuffer = [CChar](repeating: 0, count: 4 * 1024)

    public init() {}

    public func sample(limit: Int) -> ProcessList {
        let now = monotonicNanos()
        let n = pids.withUnsafeMutableBufferPointer { Int(pulse_proc_list($0.baseAddress, Int32($0.count))) }
        let dt = Double(now &- prevTime)
        let hasBaseline = prevTime > 0 && now - prevTime < maxSampleGap

        var rows: [(pid: Int32, cpu: Double, mem: UInt64)] = []
        rows.reserveCapacity(n)
        var next: [Int32: UInt64] = [:]
        next.reserveCapacity(n)

        for i in 0..<n {
            let pid = pids[i]
            guard pid > 0 else { continue }
            var cpu: UInt64 = 0, mem: UInt64 = 0
            guard pulse_proc_usage(pid, &cpu, &mem) == 1 else { continue }
            next[pid] = cpu
            var pct = 0.0
            if hasBaseline, let p = prevCPU[pid], cpu >= p { pct = Double(cpu - p) / dt * 100 }
            rows.append((pid, pct, mem))
        }
        prevCPU = next
        prevTime = now
        names = names.filter { next[$0.key] != nil }

        let byCPU = rows.sorted { $0.cpu > $1.cpu }.prefix(limit).map { row($0.pid, $0.cpu, $0.mem) }
        let byMem = rows.sorted { $0.mem > $1.mem }.prefix(limit).map { row($0.pid, $0.cpu, $0.mem) }
        return ProcessList(byCPU: hasBaseline ? byCPU : byMem, byMemory: byMem, measured: hasBaseline)
    }

    private func row(_ pid: Int32, _ cpu: Double, _ mem: UInt64) -> ProcessRow {
        let n = names[pid] ?? resolveName(pid)
        names[pid] = n
        return ProcessRow(pid: pid, name: n.name, bundlePath: n.bundle, cpu: cpu, memory: mem)
    }

    /// Apps are shown by their bundle name ("Safari"), other processes by executable name.
    private func resolveName(_ pid: Int32) -> (name: String, bundle: String?) {
        let len = pathBuffer.withUnsafeMutableBufferPointer { pulse_proc_path(pid, $0.baseAddress, Int32($0.count)) }
        if len > 0 {
            let path = String(cString: pathBuffer)
            return Self.displayName(forExecutablePath: path)
        }
        var short = [CChar](repeating: 0, count: 64)
        _ = pulse_proc_name(pid, &short, 64)
        let s = String(cString: short)
        return (s.isEmpty ? "pid \(pid)" : s, nil)
    }

    public static func displayName(forExecutablePath path: String) -> (name: String, bundle: String?) {
        if let r = path.range(of: ".app/Contents/MacOS/", options: .backwards) {
            let bundle = String(path[..<r.lowerBound]) + ".app"
            let appName = (bundle as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")
            // Helpers inside other apps keep their own name ("Safari Web Content" etc.).
            let exe = (path as NSString).lastPathComponent
            if bundle.contains(".app/") { return (exe, nil) }
            return (appName, bundle)
        }
        return ((path as NSString).lastPathComponent, nil)
    }
}
