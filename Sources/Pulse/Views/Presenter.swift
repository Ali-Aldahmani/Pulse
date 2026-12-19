import AppKit
import PulseCore
import SwiftUI

enum Level {
    case normal, warning, critical

    var color: Color {
        switch self {
        case .normal: .primary
        case .warning: .orange
        case .critical: .red
        }
    }

    var accent: Color {
        switch self {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }

    /// nil = the menu bar's own text color.
    var nsColor: NSColor? {
        switch self {
        case .normal: nil
        case .warning: .systemOrange
        case .critical: .systemRed
        }
    }

    static func percent(_ v: Double) -> Level { v >= 85 ? .critical : v >= 60 ? .warning : .normal }
    static func temperature(_ c: Double) -> Level { c >= 95 ? .critical : c >= 80 ? .warning : .normal }

    /// Word for the level in a hover card, or nil where a level word would say nothing useful.
    func word(for r: Reading) -> String? {
        switch r {
        case .cpu, .gpu, .memory:
            switch self { case .normal: "Normal"; case .warning: "Elevated"; case .critical: "High" }
        case .cpuTemp:
            switch self { case .normal: "Normal"; case .warning: "Warm"; case .critical: "Hot" }
        case .battery:
            switch self { case .normal: nil; case .warning: "Low"; case .critical: "Very low" }
        case .fan:
            self == .normal ? nil : "Running hot"
        default:
            nil
        }
    }
}

extension Reading {
    /// Each reading's own quiet color. Orange and red are kept for warnings.
    var tint: Color {
        switch self {
        case .cpu: .blue
        case .memory, .pressure, .swap: .cyan
        case .cpuTemp: .orange
        case .gpu: .purple
        case .power: .yellow
        case .fan: .gray
        case .battery: .green
        case .network: .mint
        case .disk: .teal
        case .processes: .gray
        }
    }
}

extension MemoryPressure {
    /// Pressure is a state, not a load, so normal is shown green.
    var color: Color {
        switch self {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }
}

/// Turns a snapshot into the text shown for each reading.
@MainActor
struct Presenter {
    let prefs: Preferences

    private func temp(_ c: Double?, compact: Bool = false) -> String? {
        c.map { Fmt.temperature($0, fahrenheit: prefs.fahrenheit, compact: compact) }
    }

    func menuText(_ r: Reading, _ s: Snapshot, style: MenuBarStyle) -> String {
        let v = menuValue(r, s)
        return style == .label ? "\(r.shortLabel) \(v)" : v
    }

    func menuValue(_ r: Reading, _ s: Snapshot) -> String {
        switch r {
        case .cpuTemp: return temp(s.temps?.cpu, compact: true) ?? "–"
        case .network:
            guard let n = s.network else { return "–" }
            return "↓\(Fmt.rate(n.inRate, compact: true)) ↑\(Fmt.rate(n.outRate, compact: true))"
        case .disk:
            guard let d = s.disk else { return "–" }
            return "R\(Fmt.rate(d.readRate, compact: true)) W\(Fmt.rate(d.writeRate, compact: true))"
        default: return value(r, s)
        }
    }

    func value(_ r: Reading, _ s: Snapshot) -> String {
        switch r {
        case .cpu: return s.cpu.map { Fmt.percent($0.total) } ?? "–"
        case .memory:
            guard let m = s.memory else { return "–" }
            return prefs.memoryAsPercent ? Fmt.percent(m.usedPercent) : Fmt.bytes(m.used)
        case .pressure: return s.memory?.pressure.title ?? "–"
        case .swap: return s.memory.map { Fmt.bytes($0.swapUsed) } ?? "–"
        case .cpuTemp: return temp(s.temps?.cpu) ?? "–"
        case .gpu: return s.gpu.map { Fmt.percent($0.utilization) } ?? "–"
        case .power:
            guard let p = s.power, let w = p.system ?? p.package else { return "–" }
            return Fmt.watts(w)
        case .fan:
            guard let f = s.fans else { return "–" }
            guard let first = f.fans.first else { return "No fan" }
            return first.rpm < 1 ? "Off" : Fmt.rpm(first.rpm)
        case .battery:
            guard let b = s.battery else { return s.power == nil ? "–" : "None" }
            return Fmt.percent(b.percent) + (b.isCharging ? " ⚡︎" : "")
        case .network:
            guard let n = s.network else { return "–" }
            return "↓ \(Fmt.rate(n.inRate))  ↑ \(Fmt.rate(n.outRate))"
        case .disk:
            guard let d = s.disk else { return "–" }
            return "R \(Fmt.rate(d.readRate))  W \(Fmt.rate(d.writeRate))"
        case .processes: return ""
        }
    }

    func detail(_ r: Reading, _ s: Snapshot) -> String {
        switch r {
        case .cpu:
            guard let c = s.cpu else { return "" }
            if let p = c.pCluster, let e = c.eCluster { return "P \(Fmt.percent(p)) · E \(Fmt.percent(e))" }
            return "user \(Fmt.percent(c.user)) · sys \(Fmt.percent(c.system))"
        case .memory:
            guard let m = s.memory else { return "" }
            return "\(Fmt.bytes(m.used)) of \(Fmt.bytes(m.total))"
        case .pressure:
            guard let m = s.memory else { return "" }
            return "Compressed \(Fmt.bytes(m.compressed))"
        case .swap:
            guard let m = s.memory else { return "" }
            return m.swapTotal > 0 ? "of \(Fmt.bytes(m.swapTotal)) swap file" : "No swap in use"
        case .cpuTemp:
            if let g = temp(s.temps?.gpu) { return "GPU \(g) · \(s.thermal == .nominal ? "no throttling" : s.thermal.title)" }
            return s.thermal.title
        case .gpu:
            guard let g = s.gpu else { return "" }
            return "Memory \(Fmt.bytes(g.memoryInUse))"
        case .power:
            guard let p = s.power else { return "" }
            if let c = p.cpu, let g = p.gpu { return "CPU \(Fmt.watts(c)) · GPU \(Fmt.watts(g))" }
            return p.system != nil ? "Whole Mac" : ""
        case .fan:
            guard let f = s.fans else { return "" }
            if let first = f.fans.first, let mx = first.maxRPM { return "max \(Fmt.rpm(mx)) · \(s.thermal.title)" }
            return s.thermal.title
        case .battery:
            guard let b = s.battery else { return "" }
            var parts: [String] = []
            if b.isCharging { parts.append("Charging") }
            else if b.isPluggedIn { parts.append(b.isFullyCharged ? "Charged" : "Plugged in") }
            else if let m = b.minutesRemaining { parts.append("\(Fmt.duration(minutes: m)) left") }
            else { parts.append("On battery") }
            if let w = b.watts, abs(w) >= 0.1 { parts.append(Fmt.watts(abs(w))) }
            return parts.joined(separator: " · ")
        case .network:
            guard let n = s.network else { return "" }
            return "Since boot ↓\(Fmt.bytes(n.totalIn, base: 1000)) ↑\(Fmt.bytes(n.totalOut, base: 1000))"
        case .disk:
            guard let d = s.disk, let free = d.freeBytes else { return "" }
            return "\(Fmt.bytes(free, base: 1000)) free"
        case .processes: return ""
        }
    }

    func level(_ r: Reading, _ s: Snapshot) -> Level {
        switch r {
        case .cpu: return s.cpu.map { Level.percent($0.total) } ?? .normal
        case .memory: return s.memory.map { Level.percent($0.usedPercent) } ?? .normal
        case .pressure:
            switch s.memory?.pressure {
            case .critical: return .critical
            case .warning: return .warning
            default: return .normal
            }
        case .cpuTemp: return s.temps?.cpu.map(Level.temperature) ?? .normal
        case .gpu: return s.gpu.map { Level.percent($0.utilization) } ?? .normal
        case .battery:
            guard let b = s.battery, !b.isPluggedIn else { return .normal }
            return b.percent <= 10 ? .critical : b.percent <= 20 ? .warning : .normal
        case .fan:
            return s.thermal.rawValue >= ThermalLevel.serious.rawValue ? .warning : .normal
        default: return .normal
        }
    }

    /// History for a reading, plus the range to draw it in.
    func series(_ r: Reading, _ h: History, count: Int = 60) -> (values: [Double], range: ClosedRange<Double>?) {
        func sum(_ a: RingBuffer, _ b: RingBuffer) -> [Double] {
            let x: [Double] = a.suffix(count), y: [Double] = b.suffix(count)
            let n = min(x.count, y.count)
            let xs = x.suffix(n), ys = y.suffix(n)
            var out: [Double] = []
            out.reserveCapacity(n)
            for (p, q) in zip(xs, ys) { out.append(p + q) }
            return out
        }
        switch r {
        case .cpu: return (h.cpu.suffix(count), 0...100)
        case .memory, .pressure: return (h.memory.suffix(count), 0...100)
        case .swap: return (h.swap.suffix(count), nil)
        case .cpuTemp: return (h.cpuTemp.suffix(count), nil)
        case .gpu: return (h.gpu.suffix(count), 0...100)
        case .power: return (h.power.suffix(count), nil)
        case .fan: return (h.fan.suffix(count), nil)
        case .battery: return (h.battery.suffix(count), 0...100)
        case .network: return (sum(h.netIn, h.netOut), nil)
        case .disk: return (sum(h.diskRead, h.diskWrite), nil)
        case .processes: return ([], nil)
        }
    }
}

extension ClosedRange where Bound == Double {
    /// Range for auto-scaled data: starts at 0 for rates, hugs the values otherwise.
    static func auto(_ values: [Double], fromZero: Bool) -> ClosedRange<Double> {
        let hi = values.max() ?? 1
        let lo = fromZero ? 0 : (values.min() ?? 0)
        let pad = Swift.max((hi - lo) * 0.1, fromZero ? Swift.max(hi * 0.1, 1e-9) : 2)
        return (fromZero ? 0 : lo - pad)...(hi + pad)
    }
}
