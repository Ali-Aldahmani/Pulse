import PulseCore
import SwiftUI

/// Small detail card shown while the pointer is over a menu bar item.
/// The card draws no background of its own: `HoverGlass` adds the glass on screen,
/// and `CardSnapshot` adds a solid one for saved screenshots.
struct HoverCard: View {
    struct Row: Identifiable {
        let label: String
        let value: String
        /// nil = primary text color.
        var color: Color? = nil
        var id: String { label }
    }

    let title: String
    let value: String
    var valueColor: Color = .primary
    var subtitle: String = ""
    /// "Normal", "Elevated"… nil hides it.
    var levelWord: String? = nil
    var levelColor: Color = .secondary
    let tint: Color
    let rows: [Row]
    /// 0...1, drawn as a thin bar under the value.
    var bar: Double? = nil
    var barColor: Color = .accentColor
    /// Tint for the glass at warning or critical levels.
    var glassTint: Color? = nil
    /// Optional small button at the end of the header (the screenshot camera). Never drawn in screenshots.
    var action: HeaderAction? = nil

    struct HeaderAction {
        let symbol: String
        var tint: Color? = nil
        let help: String
        let perform: () -> Void
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)

            if let bar {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule()
                            .fill(barColor)
                            .frame(width: max(6, geo.size.width * min(max(bar, 0), 1)))
                    }
                }
                .frame(height: 6)
                .accessibilityHidden(true)
            }

            VStack(spacing: 6) {
                ForEach(rows) { row in
                    HStack {
                        Text(row.label).foregroundStyle(.secondary)
                        Spacer(minLength: 12)
                        Text(row.value)
                            .monospacedDigit()
                            .foregroundStyle(row.color ?? .primary)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.body)
        }
        .padding(16)
        .frame(width: 264, alignment: .leading)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: value)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 8, height: 8)
            Text(title)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let levelWord {
                Text(levelWord)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(levelColor)
            }
            if let action {
                Button(action: action.perform) {
                    Image(systemName: action.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(action.tint ?? .primary)
                        .frame(width: 24, height: 24)
                        .background(.quaternary, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(action.help)
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        // Same height with or without the camera, so the card doesn't jump.
        .frame(minHeight: 24)
        .animation(.easeOut(duration: 0.15), value: action?.symbol)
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

        /// The parts every card shares: title, colors by level, the detail line.
        func card(_ value: String, rows: [Row], bar: Double? = nil, subtitle: String? = nil) -> HoverCard {
            HoverCard(title: r.title,
                      value: value,
                      valueColor: level.color,
                      subtitle: subtitle ?? p.detail(r, s),
                      levelWord: level.word(for: r),
                      levelColor: level == .normal ? .secondary : level.color,
                      tint: r.tint,
                      rows: rows,
                      bar: bar,
                      barColor: level == .normal ? r.tint : level.color,
                      glassTint: level == .normal ? nil : level.color)
        }

        switch r {
        case .cpu:
            guard let c = s.cpu else { return nil }
            return card(Fmt.percent(c.total),
                        rows: [Row(label: "User", value: Fmt.percent(c.user)),
                               Row(label: "System", value: Fmt.percent(c.system)),
                               Row(label: "Load average",
                                   value: c.loadAverage.map { String(format: "%.2f", $0) }.joined(separator: "  "))],
                        bar: c.total / 100)

        case .memory:
            guard let m = s.memory else { return nil }
            let available = m.total > m.used ? m.total - m.used : 0
            return card(Fmt.percent(m.usedPercent),
                        rows: [Row(label: "Available", value: Fmt.bytes(available)),
                               Row(label: "Compressed", value: Fmt.bytes(m.compressed)),
                               Row(label: "Pressure", value: m.pressure.title, color: m.pressure.color)],
                        bar: m.usedPercent / 100)

        case .pressure:
            guard let m = s.memory else { return nil }
            var c = card(m.pressure.title,
                         rows: [Row(label: "Compressed", value: Fmt.bytes(m.compressed)),
                                Row(label: "Swap used", value: Fmt.bytes(m.swapUsed))],
                         subtitle: "\(Fmt.bytes(m.used)) of \(Fmt.bytes(m.total)) used")
            c.valueColor = m.pressure.color
            return c

        case .swap:
            guard let m = s.memory else { return nil }
            return card(Fmt.bytes(m.swapUsed),
                        rows: [Row(label: "Swap file size", value: Fmt.bytes(m.swapTotal)),
                               Row(label: "Compressed memory", value: Fmt.bytes(m.compressed))],
                        bar: m.swapTotal > 0 ? Double(m.swapUsed) / Double(m.swapTotal) : nil)

        case .cpuTemp:
            guard let t = s.temps, let cpu = t.cpu else { return nil }
            // Bar scale: 20 °C to 110 °C.
            return card(temp(cpu),
                        rows: [Row(label: "CPU hottest", value: temp(t.cpuMax)),
                               Row(label: "GPU", value: temp(t.gpu)),
                               Row(label: "Thermal state", value: s.thermal.title,
                                   color: s.thermal == .nominal ? nil : .orange)],
                        bar: (cpu - 20) / 90)

        case .gpu:
            guard let g = s.gpu else { return nil }
            return card(Fmt.percent(g.utilization),
                        rows: [Row(label: "Renderer", value: Fmt.percent(g.renderer)),
                               Row(label: "Tiler", value: Fmt.percent(g.tiler)),
                               Row(label: "Temperature", value: temp(s.temps?.gpu))],
                        bar: g.utilization / 100)

        case .power:
            guard let pw = s.power, let total = pw.system ?? pw.package else { return nil }
            func w(_ v: Double?) -> String { v.map(Fmt.watts) ?? "–" }
            return card(Fmt.watts(total),
                        rows: [Row(label: "CPU", value: w(pw.cpu)),
                               Row(label: "GPU", value: w(pw.gpu)),
                               Row(label: "Neural Engine", value: w(pw.ane)),
                               Row(label: "Memory (DRAM)", value: w(pw.dram))])

        case .fan:
            guard let f = s.fans else { return nil }
            let thermal = Row(label: "Thermal state", value: s.thermal.title,
                              color: s.thermal == .nominal ? nil : .orange)
            guard let first = f.fans.first else {
                return card("None", rows: [thermal], subtitle: "This Mac has no fans")
            }
            var rows = f.fans.count > 1
                ? f.fans.map { Row(label: "Fan \($0.id + 1)", value: $0.rpm < 1 ? "Off" : Fmt.rpm($0.rpm)) }
                : []
            if let mx = first.maxRPM { rows.append(Row(label: "Maximum", value: Fmt.rpm(mx))) }
            rows.append(thermal)
            let fraction = first.maxRPM.flatMap { $0 > 0 ? first.rpm / $0 : nil }
            return card(first.rpm < 1 ? "Off" : Fmt.rpm(first.rpm), rows: rows, bar: fraction)

        case .battery:
            guard let b = s.battery else { return nil }
            var rows: [Row] = []
            if let h = b.health { rows.append(Row(label: "Health", value: Fmt.percent(h))) }
            if let c = b.cycleCount { rows.append(Row(label: "Cycles", value: "\(c)")) }
            if let w = b.watts, abs(w) >= 0.1 {
                rows.append(Row(label: w >= 0 ? "Charging power" : "Battery drain", value: Fmt.watts(abs(w))))
            }
            return card(Fmt.percent(b.percent), rows: rows, bar: b.percent / 100)

        case .network:
            guard let n = s.network else { return nil }
            return card(Fmt.rate(n.inRate + n.outRate),
                        rows: [Row(label: "Received since boot", value: Fmt.bytes(n.totalIn, base: 1000)),
                               Row(label: "Sent since boot", value: Fmt.bytes(n.totalOut, base: 1000))],
                        subtitle: p.value(.network, s))

        case .disk:
            guard let d = s.disk else { return nil }
            var rows: [Row] = []
            if let free = d.freeBytes { rows.append(Row(label: "Free space", value: Fmt.bytes(free, base: 1000))) }
            if let total = d.totalBytes { rows.append(Row(label: "Disk size", value: Fmt.bytes(total, base: 1000))) }
            var used: Double?
            if let free = d.freeBytes, let total = d.totalBytes, total > 0 {
                used = Double(total - min(free, total)) / Double(total)
            }
            return card(Fmt.rate(d.readRate + d.writeRate), rows: rows, bar: used, subtitle: p.value(.disk, s))

        case .processes:
            return nil
        }
    }
}

/// Live wrapper: redraws with each new snapshot while shown, on a glass background.
struct ReadingHoverView: View {
    let reading: Reading
    let store: MetricsStore
    let prefs: Preferences
    var state: HoverCardState? = nil

    var body: some View {
        if var card = HoverCard.make(reading, store.snapshot, prefs: prefs) {
            if let state, state.canSnapshot, state.pointerInside || state.saved {
                let plain = card
                card.action = HoverCard.HeaderAction(
                    symbol: state.saved ? "checkmark" : "camera",
                    tint: state.saved ? .green : nil,
                    help: "Save a screenshot of this card and copy it",
                    perform: { state.snapshot(plain) })
            }
            return AnyView(HoverGlass(tint: card.glassTint) { card }.fixedSize())
        } else {
            return AnyView(HoverGlass(tint: nil) { ProgressView().padding(20).frame(width: 264) }.fixedSize())
        }
    }
}
