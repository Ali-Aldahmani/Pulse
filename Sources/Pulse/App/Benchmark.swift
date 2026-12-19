import Foundation
import PulseCore

/// `Pulse --benchmark [seconds]`: times every sampler, prints what it read, then exits.
enum Benchmark {
    static func run(seconds: Int) {
        let e = SamplingEngine()
        var timings: [String: [Double]] = [:]

        func time<T>(_ name: String, _ body: () -> T) -> T {
            let start = DispatchTime.now().uptimeNanoseconds
            let r = body()
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            timings[name, default: []].append(ms)
            return r
        }

        var last = Snapshot()
        let startUsage = cpuTimeOfThisProcess()
        let wallStart = Date()
        for i in 0...seconds {
            last.cpu = time("cpu") { e.cpu.sample() }
            last.memory = time("memory") { e.memory.sample() }
            last.gpu = time("gpu") { e.gpu.sample() }
            last.temps = time("temperature") { e.temps.sample(includeSensors: false) }
            last.power = time("power") { e.power.sample(detailed: true) }
            last.fans = time("fans") { e.fans.sample() }
            last.battery = time("battery") { e.battery.sample() }
            last.network = time("network") { e.network.sample() }
            last.disk = time("disk") { e.disk.sample() }
            last.processes = time("processes") { e.processes.sample(limit: 5) }
            if i < seconds { Thread.sleep(forTimeInterval: 1) }
        }
        let cpuSeconds = cpuTimeOfThisProcess() - startUsage
        let wall = Date().timeIntervalSince(wallStart)
        last.temps?.sensors = e.temps.sample(includeSensors: true).sensors

        print("Sampler timings over \(seconds + 1) runs (first run includes setup):")
        for (name, t) in timings.sorted(by: { $0.key < $1.key }) {
            let steady = t.count > 1 ? Array(t.dropFirst()) : t
            let avg = steady.reduce(0, +) / Double(steady.count)
            print(String(format: "  %-12@ avg %6.3f ms   max %6.3f ms   first %7.3f ms",
                         name as NSString, avg, steady.max() ?? 0, t.first ?? 0))
        }
        print(String(format: "Benchmark CPU use (all samplers every second): %.2f%%", cpuSeconds / wall * 100))
        print("\nLast values:")
        print("  CPU", last.cpu.map { "\(Fmt.percent($0.total)) E \($0.eCluster.map(Fmt.percent) ?? "-") P \($0.pCluster.map(Fmt.percent) ?? "-") cores \($0.perCore.count)" } ?? "nil")
        print("  Memory", last.memory.map { "\(Fmt.bytes($0.used)) of \(Fmt.bytes($0.total)) (\(Fmt.percent($0.usedPercent))), pressure \($0.pressure.title), swap \(Fmt.bytes($0.swapUsed))" } ?? "nil")
        print("  GPU", last.gpu.map { "\(Fmt.percent($0.utilization)) mem \(Fmt.bytes($0.memoryInUse))" } ?? "nil")
        if let t = last.temps {
            print("  Temps CPU \(t.cpu.map { Fmt.temperature($0, fahrenheit: false) } ?? "nil") max \(t.cpuMax.map { Fmt.temperature($0, fahrenheit: false) } ?? "nil") GPU \(t.gpu.map { Fmt.temperature($0, fahrenheit: false) } ?? "nil"), \(t.sensors.count) sensors")
            for s in t.sensors { print("    \(s.name): \(String(format: "%.1f", s.value))") }
        }
        if let p = last.power {
            print("  Power CPU \(p.cpu.map(Fmt.watts) ?? "nil") GPU \(p.gpu.map(Fmt.watts) ?? "nil") ANE \(p.ane.map(Fmt.watts) ?? "nil") DRAM \(p.dram.map(Fmt.watts) ?? "nil") system \(p.system.map(Fmt.watts) ?? "nil")")
        }
        print("  Fans", last.fans.map { $0.fans.isEmpty ? "none" : $0.fans.map { Fmt.rpm($0.rpm) }.joined(separator: ", ") } ?? "nil")
        print("  Battery", last.battery.map { "\(Fmt.percent($0.percent)) charging \($0.isCharging) plugged \($0.isPluggedIn) cycles \($0.cycleCount ?? -1) health \($0.health.map(Fmt.percent) ?? "-") watts \($0.watts.map(Fmt.watts) ?? "-")" } ?? "nil")
        print("  Network", last.network.map { "in \(Fmt.rate($0.inRate)) out \(Fmt.rate($0.outRate))" } ?? "nil")
        print("  Disk", last.disk.map { "read \(Fmt.rate($0.readRate)) write \(Fmt.rate($0.writeRate)) free \($0.freeBytes.map { Fmt.bytes($0, base: 1000) } ?? "-")" } ?? "nil")
        print("  Top processes:")
        for p in last.processes?.byCPU ?? [] {
            print("    \(p.name) (\(p.pid)) \(String(format: "%.1f", p.cpu))% \(Fmt.bytes(p.memory))")
        }
    }

    private static func cpuTimeOfThisProcess() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }
}

