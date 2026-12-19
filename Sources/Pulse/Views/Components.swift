import AppKit
import Charts
import PulseCore
import SwiftUI

/// Cheap line graph: one Path, no Charts.
struct Sparkline: View {
    let values: [Double]
    let range: ClosedRange<Double>
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let pts = points(in: geo.size)
            ZStack {
                if pts.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: geo.size.height))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: geo.size.height))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
                    Path { p in p.addLines(pts) }
                        .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }

    private func points(in size: CGSize) -> [CGPoint] {
        guard values.count > 1 else { return [] }
        let span = max(range.upperBound - range.lowerBound, 1e-9)
        let step = size.width / CGFloat(values.count - 1)
        return values.enumerated().map { i, v in
            let t = (min(max(v, range.lowerBound), range.upperBound) - range.lowerBound) / span
            return CGPoint(x: CGFloat(i) * step, y: size.height - CGFloat(t) * (size.height - 2) - 1)
        }
    }
}

struct ReadingCard: View {
    let reading: Reading
    let snapshot: Snapshot
    let history: History
    let presenter: Presenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let level = presenter.level(reading, snapshot)
        let (values, range) = presenter.series(reading, history)
        let value = presenter.value(reading, snapshot)
        // Pressure is a state: green when normal, like the hover card.
        let valueColor = reading == .pressure ? (snapshot.memory?.pressure.color ?? .primary) : level.color
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Circle().fill(reading.tint).frame(width: 7, height: 7)
                Text(reading.title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // Fixed height: a long value that shrinks to fit must not make its card shorter.
                .frame(height: 27, alignment: .leading)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: value)
            Text(presenter.detail(reading, snapshot))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Sparkline(values: values,
                      range: range ?? .auto(values, fromZero: reading != .cpuTemp),
                      color: level == .normal ? reading.tint : level.color)
                .frame(height: 20)
                .padding(.top, 3)
                .accessibilityHidden(true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Processes

@MainActor
enum ProcessActions {
    private static var icons: [String: NSImage] = [:]

    static func icon(for row: ProcessRow) -> NSImage {
        let key = row.bundlePath ?? "__exec"
        if let i = icons[key] { return i }
        let icon = row.bundlePath.map { NSWorkspace.shared.icon(forFile: $0) }
            ?? NSWorkspace.shared.icon(for: .unixExecutable)
        icons[key] = icon
        return icon
    }

    /// Apps are asked to quit normally (they can still ask to save). Other processes
    /// get SIGTERM after a confirmation.
    static func quit(_ row: ProcessRow) {
        if let app = NSRunningApplication(processIdentifier: row.pid), app.activationPolicy != .prohibited {
            app.terminate()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Quit “\(row.name)”?"
        alert.informativeText = "Pulse will send a quit signal (SIGTERM) to process \(row.pid). Unsaved work in it may be lost."
        alert.addButton(withTitle: "Quit Process")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            kill(row.pid, SIGTERM)
        }
    }
}

struct ProcessListView: View {
    let list: ProcessList?
    @Binding var byMemory: Bool
    let limit: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Top processes").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $byMemory) {
                    Text("CPU").tag(false)
                    Text("Memory").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 130)
                .controlSize(.small)
            }
            let rows = Array((byMemory ? list?.byMemory : list?.byCPU)?.prefix(limit) ?? [])
            if rows.isEmpty {
                Text("Loading…").font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    ProcessRowView(row: row, measured: list?.measured ?? false)
                }
            }
            .padding(.horizontal, -6)
        }
    }
}

struct ProcessRowView: View {
    let row: ProcessRow
    let measured: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: ProcessActions.icon(for: row))
                .resizable()
                .frame(width: 16, height: 16)
            Text(row.name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Text(measured ? String(format: "%.1f%%", row.cpu) : "…")
                .monospacedDigit()
                .frame(width: 52, alignment: .trailing)
            Text(Fmt.bytes(row.memory))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
            Button {
                ProcessActions.quit(row)
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .help("Quit \(row.name)")
            .opacity(hovering ? 1 : 0)
        }
        .font(.body)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}
