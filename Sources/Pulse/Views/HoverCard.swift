import PulseCore
import SwiftUI

/// Small detail card shown while the pointer is over a menu bar item.
struct HoverCard: View {
    struct Row: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    struct Bar {
        /// 0...1
        let fraction: Double
        var low = "0%"
        let mid: String
        var high = "100%"
    }

    let symbol: String
    let title: String
    let badge: String
    let level: Level
    let rows: [Row]
    var bar: Bar? = nil
    /// Optional small button after the badge (the screenshot camera). Never drawn in screenshots.
    var action: HeaderAction? = nil

    struct HeaderAction {
        let symbol: String
        var tint: Color? = nil
        let help: String
        let perform: () -> Void
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .regular))
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 12)
                Text(badge)
                    .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(level.accent)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(level.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 7))
                    .fixedSize()
                    .layoutPriority(1)
                if let action {
                    Button(action: action.perform) {
                        Image(systemName: action.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(action.tint ?? .secondary)
                            .frame(width: 26, height: 26)
                            .background(.quaternary, in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(action.help)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .animation(.easeOut(duration: 0.15), value: action?.symbol)

            Divider()

            VStack(spacing: 6) {
                ForEach(rows) { row in
                    HStack {
                        Text(row.label).foregroundStyle(.secondary)
                        Spacer(minLength: 12)
                        Text(row.value).monospacedDigit().lineLimit(1)
                    }
                    .font(.system(size: 13))
                }
            }

            if let bar {
                VStack(spacing: 5) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.quaternary)
                            Capsule()
                                .fill(level.accent.gradient)
                                .frame(width: max(8, geo.size.width * min(max(bar.fraction, 0), 1)))
                        }
                    }
                    .frame(height: 8)
                    HStack {
                        Text(bar.low).foregroundStyle(.secondary)
                        Spacer()
                        Text(bar.mid).foregroundStyle(level.accent).fontWeight(.semibold)
                        Spacer()
                        Text(bar.high).foregroundStyle(.secondary)
                    }
                    .font(.system(size: 11).monospacedDigit())
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .frame(width: 290)
    }
}

// MARK: - Cards per reading

@MainActor
extension HoverCard {
    /// The card for a reading, or nil until its data has been sampled.
    static func make(_ r: Reading, _ s: Snapshot, prefs: Preferences) -> HoverCard? {
        let p = Presenter(prefs: prefs)
        func temp(_ c: Double?) -> String { c.map { Fmt.temperature($0, fahrenheit: prefs.fahrenheit) } ?? "–" }
        let level = p.level(r, s)

        switch r {
        case .cpu:
            guard let c = s.cpu else { return nil }
            var rows = [Row(label: "User", value: Fmt.percent(c.user)),
                        Row(label: "System", value: Fmt.percent(c.system))]
            if let pc = c.pCluster { rows.append(Row(label: "Performance cores", value: Fmt.percent(pc))) }
            if let ec = c.eCluster { rows.append(Row(label: "Efficiency cores", value: Fmt.percent(ec))) }
            rows.append(Row(label: "Load average", value: c.loadAverage.map { String(format: "%.2f", $0) }.joined(separator: "  ")))
            return HoverCard(symbol: r.symbol, title: "CPU", badge: Fmt.percent(c.total), level: level, rows: rows,
                             bar: Bar(fraction: c.total / 100, mid: Fmt.percent(c.total)))

        case .memory:
            guard let m = s.memory else { return nil }
            let available = m.total > m.used ? m.total - m.used : 0
            return HoverCard(symbol: r.symbol, title: "RAM", badge: Fmt.percent(m.usedPercent), level: level,
                             rows: [Row(label: "Total", value: Fmt.bytes(m.total)),
                                    Row(label: "Used", value: Fmt.bytes(m.used)),
                                    Row(label: "Available", value: Fmt.bytes(available))],
                             bar: Bar(fraction: m.usedPercent / 100, mid: Fmt.percent(m.usedPercent)))

        case .pressure:
            guard let m = s.memory else { return nil }
            return HoverCard(symbol: r.symbol, title: "Pressure", badge: m.pressure.title, level: level,
                             rows: [Row(label: "Memory used", value: "\(Fmt.bytes(m.used)) of \(Fmt.bytes(m.total))"),
                                    Row(label: "Compressed", value: Fmt.bytes(m.compressed)),
                                    Row(label: "Swap used", value: Fmt.bytes(m.swapUsed))])

        case .swap:
            guard let m = s.memory else { return nil }
            var card = HoverCard(symbol: r.symbol, title: "Swap", badge: Fmt.bytes(m.swapUsed), level: level,
                                 rows: [Row(label: "Swap used", value: Fmt.bytes(m.swapUsed)),
                                        Row(label: "Swap file size", value: Fmt.bytes(m.swapTotal)),
                                        Row(label: "Compressed memory", value: Fmt.bytes(m.compressed))])
            if m.swapTotal > 0 {
                let f = Double(m.swapUsed) / Double(m.swapTotal)
                card.bar = Bar(fraction: f, mid: Fmt.percent(f * 100))
            }
            return card

        case .cpuTemp:
            guard let t = s.temps, let cpu = t.cpu else { return nil }
            // Scale from 20 °C to 110 °C.
            return HoverCard(symbol: r.symbol, title: "Temperature", badge: temp(cpu), level: level,
                             rows: [Row(label: "CPU average", value: temp(cpu)),
                                    Row(label: "CPU hottest", value: temp(t.cpuMax)),
                                    Row(label: "GPU", value: temp(t.gpu)),
                                    Row(label: "Thermal state", value: s.thermal.title)],
                             bar: Bar(fraction: (cpu - 20) / 90, low: temp(20), mid: temp(cpu), high: temp(110)))

        case .gpu:
            guard let g = s.gpu else { return nil }
            return HoverCard(symbol: r.symbol, title: "GPU", badge: Fmt.percent(g.utilization), level: level,
                             rows: [Row(label: "Renderer", value: Fmt.percent(g.renderer)),
                                    Row(label: "Tiler", value: Fmt.percent(g.tiler)),
                                    Row(label: "Memory in use", value: Fmt.bytes(g.memoryInUse)),
                                    Row(label: "Temperature", value: temp(s.temps?.gpu))],
                             bar: Bar(fraction: g.utilization / 100, mid: Fmt.percent(g.utilization)))

        case .power:
            guard let pw = s.power, let total = pw.system ?? pw.package else { return nil }
            func w(_ v: Double?) -> String { v.map(Fmt.watts) ?? "–" }
            return HoverCard(symbol: r.symbol, title: "Power", badge: Fmt.watts(total), level: level,
                             rows: [Row(label: "Whole Mac", value: w(pw.system)),
                                    Row(label: "CPU", value: w(pw.cpu)),
                                    Row(label: "GPU", value: w(pw.gpu)),
                                    Row(label: "Neural Engine", value: w(pw.ane)),
                                    Row(label: "Memory (DRAM)", value: w(pw.dram))])

        case .fan:
            guard let f = s.fans else { return nil }
            guard let first = f.fans.first else {
                return HoverCard(symbol: r.symbol, title: "Fans", badge: "None", level: level,
                                 rows: [Row(label: "This Mac has no fans", value: ""),
                                        Row(label: "Thermal state", value: s.thermal.title)])
            }
            var rows = f.fans.map { fan in
                Row(label: "Fan \(fan.id + 1)", value: fan.rpm < 1 ? "Off" : Fmt.rpm(fan.rpm))
            }
            if let mx = first.maxRPM { rows.append(Row(label: "Maximum", value: Fmt.rpm(mx))) }
            rows.append(Row(label: "Thermal state", value: s.thermal.title))
            var card = HoverCard(symbol: r.symbol, title: "Fans", badge: first.rpm < 1 ? "Off" : Fmt.rpm(first.rpm),
                                 level: level, rows: rows)
            if let mx = first.maxRPM, mx > 0 {
                card.bar = Bar(fraction: first.rpm / mx, low: "0", mid: Fmt.rpm(first.rpm), high: Fmt.rpm(mx))
            }
            return card

        case .battery:
            guard let b = s.battery else { return nil }
            var rows = [Row(label: "State", value: p.detail(.battery, s))]
            if let h = b.health { rows.append(Row(label: "Health", value: Fmt.percent(h))) }
            if let c = b.cycleCount { rows.append(Row(label: "Cycles", value: "\(c)")) }
            if let w = b.watts, abs(w) >= 0.1 {
                rows.append(Row(label: w >= 0 ? "Charging power" : "Battery drain", value: Fmt.watts(abs(w))))
            }
            return HoverCard(symbol: r.symbol, title: "Battery", badge: Fmt.percent(b.percent), level: level,
                             rows: rows, bar: Bar(fraction: b.percent / 100, mid: Fmt.percent(b.percent)))

        case .network:
            guard let n = s.network else { return nil }
            return HoverCard(symbol: r.symbol, title: "Network", badge: Fmt.rate(n.inRate + n.outRate), level: level,
                             rows: [Row(label: "Download", value: Fmt.rate(n.inRate)),
                                    Row(label: "Upload", value: Fmt.rate(n.outRate)),
                                    Row(label: "Received since boot", value: Fmt.bytes(n.totalIn, base: 1000)),
                                    Row(label: "Sent since boot", value: Fmt.bytes(n.totalOut, base: 1000))])

        case .disk:
            guard let d = s.disk else { return nil }
            var rows = [Row(label: "Read", value: Fmt.rate(d.readRate)),
                        Row(label: "Write", value: Fmt.rate(d.writeRate))]
            if let free = d.freeBytes { rows.append(Row(label: "Free space", value: Fmt.bytes(free, base: 1000))) }
            if let total = d.totalBytes { rows.append(Row(label: "Disk size", value: Fmt.bytes(total, base: 1000))) }
            var card = HoverCard(symbol: r.symbol, title: "Disk", badge: Fmt.rate(d.readRate + d.writeRate),
                                 level: level, rows: rows)
            if let free = d.freeBytes, let total = d.totalBytes, total > 0 {
                let used = Double(total - min(free, total)) / Double(total)
                card.bar = Bar(fraction: used, mid: "\(Fmt.percent(used * 100)) full")
            }
            return card

        case .processes:
            return nil
        }
    }
}

/// Live wrapper: redraws with each new snapshot while shown.
struct ReadingHoverView: View {
    let reading: Reading
    let store: MetricsStore
    let prefs: Preferences
    var state: HoverCardState? = nil

    var body: some View {
        content
    }

    private var content: AnyView {
        if var card = HoverCard.make(reading, store.snapshot, prefs: prefs) {
            if let state, state.canSnapshot, state.pointerInside || state.saved {
                let plain = card
                card.action = HoverCard.HeaderAction(
                    symbol: state.saved ? "checkmark" : "camera",
                    tint: state.saved ? .green : nil,
                    help: "Save a screenshot of this card and copy it",
                    perform: { state.snapshot(plain) })
            }
            return AnyView(card)
        } else {
            return AnyView(ProgressView().padding(20).frame(width: 290))
        }
    }
}
