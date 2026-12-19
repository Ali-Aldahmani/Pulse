import Charts
import PulseCore
import SwiftUI

extension EnvironmentValues {
    /// Seconds of history the dashboard's charts show, chosen in its toolbar.
    @Entry var chartWindow: Int = 300
}

/// The rounded panel every dashboard block sits on.
struct DashboardCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

extension View {
    func dashboardCard() -> some View { modifier(DashboardCard()) }
}

struct StatTile: View {
    let title: String
    let value: String
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct ChartSeries: Identifiable {
    let name: String
    let values: [Double]
    let color: Color
    var id: String { name }
}

/// History chart in a card: title and current value on top, a line with a fading
/// area under it, and the value under the pointer while hovering.
struct HistoryChart: View {
    let title: String
    let series: [ChartSeries]
    var range: ClosedRange<Double>? = nil
    let format: (Double) -> String

    @Environment(\.chartWindow) private var window
    @State private var selectedX: Double?

    private struct Point: Identifiable {
        let series: String
        let x: Double
        let y: Double
        var id: String { "\(series)-\(x)" }
    }

    var body: some View {
        let points = series.map { s in
            Self.downsample(Array(s.values.suffix(window)), to: 150).map { Point(series: s.name, x: $0.0, y: $0.1) }
        }
        let domain = range ?? .auto(series.flatMap { $0.values.suffix(window) }, fromZero: true)
        let floor = domain.lowerBound
        let selected = selectedX.map { x in points.map { $0.min { abs($0.x - x) < abs($1.x - x) } } }

        VStack(alignment: .leading, spacing: 10) {
            header(points: points, selected: selected)

            Chart {
                ForEach(Array(zip(series, points)), id: \.0.id) { s, pts in
                    ForEach(pts) { p in
                        AreaMark(x: .value("Seconds ago", p.x),
                                 yStart: .value("Floor", floor),
                                 yEnd: .value("Value", p.y),
                                 series: .value("Series", s.name))
                            .foregroundStyle(LinearGradient(colors: [s.color.opacity(series.count > 1 ? 0.18 : 0.32),
                                                                     s.color.opacity(0)],
                                                            startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Seconds ago", p.x), y: .value("Value", p.y),
                                 series: .value("Series", s.name))
                            .foregroundStyle(s.color)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.monotone)
                    }
                }
                if let selectedX, let selected {
                    RuleMark(x: .value("Selected", selected.compactMap { $0?.x }.first ?? selectedX))
                        .foregroundStyle(Color.secondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                    ForEach(Array(zip(series, selected)), id: \.0.id) { s, p in
                        if let p {
                            PointMark(x: .value("Seconds ago", p.x), y: .value("Value", p.y))
                                .foregroundStyle(s.color)
                                .symbolSize(50)
                        }
                    }
                }
            }
            .chartLegend(.hidden)
            .chartYScale(domain: domain)
            .chartXScale(domain: -Double(window)...0)
            .chartXSelection(value: $selectedX)
            .chartXAxis {
                AxisMarks(values: Self.ticks(window)) { v in
                    AxisGridLine()
                    AxisValueLabel {
                        if let s = v.as(Double.self) { Text(Self.ago(s, short: true)) }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine()
                    AxisValueLabel { if let d = v.as(Double.self) { Text(format(d)) } }
                }
            }
            .frame(height: 170)
        }
        .dashboardCard()
    }

    private func header(points: [[Point]], selected: [Point?]?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.headline)
            Text(selected?.compactMap { $0 }.first.map { Self.ago($0.x, short: false) } ?? Self.windowTitle(window))
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer(minLength: 8)
            ForEach(Array(series.enumerated()), id: \.element.id) { i, s in
                let value = selected?[i]?.y ?? points[i].last?.y
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if series.count > 1 {
                        Circle().fill(s.color).frame(width: 7, height: 7)
                        Text(s.name).font(.callout).foregroundStyle(.secondary)
                    }
                    Text(value.map(format) ?? "–")
                        .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(series.count > 1 ? Color.primary : s.color)
                        .contentTransition(.numericText())
                }
            }
        }
    }

    static func windowTitle(_ window: Int) -> String {
        window < 60 ? "Last \(window) s" : "Last \(window / 60) min"
    }

    /// "now", "45 s ago", "2 min 30 s ago"; `short` drops the seconds after whole minutes ("2m ago").
    static func ago(_ x: Double, short: Bool) -> String {
        let s = Int(-x.rounded())
        if s <= 0 { return "now" }
        if short { return s % 60 == 0 ? "\(s / 60)m ago" : "\(s)s ago" }
        if s < 60 { return "\(s) s ago" }
        return s % 60 == 0 ? "\(s / 60) min ago" : "\(s / 60) min \(s % 60) s ago"
    }

    static func ticks(_ window: Int) -> [Double] {
        let step = window <= 60 ? 15 : window <= 120 ? 30 : window <= 300 ? 60 : 120
        return stride(from: -window, through: 0, by: step).map(Double.init)
    }

    /// x = seconds ago (negative), values averaged into buckets.
    static func downsample(_ values: [Double], to maxPoints: Int) -> [(Double, Double)] {
        let n = values.count
        guard n > maxPoints else { return values.enumerated().map { (Double($0.offset - n + 1), $0.element) } }
        let bucket = Double(n) / Double(maxPoints)
        return (0..<maxPoints).map { b in
            let lo = Int(Double(b) * bucket), hi = max(lo + 1, Int(Double(b + 1) * bucket))
            let slice = values[lo..<min(hi, n)]
            return (Double(hi - 1 - n + 1), slice.reduce(0, +) / Double(slice.count))
        }
    }
}
