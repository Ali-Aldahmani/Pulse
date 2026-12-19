import PulseCore
import SwiftUI

struct DashboardView: View {
    @Bindable var store: MetricsStore
    let prefs: Preferences

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<DashboardPage?>(
                get: { store.dashboardPage },
                set: { if let p = $0 { store.dashboardPage = p } }
            )) {
                ForEach(DashboardPage.allCases) { page in
                    Label(page.title, systemImage: page.symbol).tag(page)
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            ScrollView {
                DashboardPageView(page: store.dashboardPage, store: store, prefs: prefs)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(store.dashboardPage.title)
        }
    }
}

struct DashboardPageView: View {
    let page: DashboardPage
    let store: MetricsStore
    let prefs: Preferences
    @State private var byMemory = false

    private let grid = [GridItem(.adaptive(minimum: 150), spacing: 10)]

    var body: some View {
        let s = store.snapshot
        let _ = store.historyVersion
        let h = store.history
        let p = Presenter(prefs: prefs)
        VStack(alignment: .leading, spacing: 18) {
            switch page {
            case .overview: overview(s, h, p)
            case .cpu: cpu(s, h)
            case .memory: memory(s, h)
            case .gpu: gpu(s, h)
            case .sensors: sensors(s, h)
            case .power: power(s, h, p)
            case .network: network(s, h)
            case .disk: disk(s, h)
            case .processes: processes(s)
            }
        }
    }

    private func temp(_ c: Double?) -> String {
        c.map { Fmt.temperature($0, fahrenheit: prefs.fahrenheit) } ?? "–"
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.headline)
    }

    // MARK: Pages

    @ViewBuilder
    private func overview(_ s: Snapshot, _ h: History, _ p: Presenter) -> some View {
        let cards = prefs.readings.filter { $0.dashboard && $0.reading != .processes }.map(\.reading)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
            ForEach(cards) { r in ReadingCard(reading: r, snapshot: s, history: h, presenter: p) }
        }
        if prefs.setting(.processes)?.dashboard == true {
            ProcessListView(list: s.processes, byMemory: $byMemory, limit: 8)
                .padding(12)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        }
        if cards.isEmpty {
            Text("Turn readings on for the dashboard in Settings → Readings.").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func cpu(_ s: Snapshot, _ h: History) -> some View {
        if let c = s.cpu {
            LazyVGrid(columns: grid, spacing: 10) {
                StatTile(title: "Total", value: Fmt.percent(c.total), color: Level.percent(c.total).color)
                StatTile(title: "User", value: Fmt.percent(c.user))
                StatTile(title: "System", value: Fmt.percent(c.system))
                if let pc = c.pCluster { StatTile(title: "Performance cores", value: Fmt.percent(pc)) }
                if let ec = c.eCluster { StatTile(title: "Efficiency cores", value: Fmt.percent(ec)) }
                StatTile(title: "Load average", value: c.loadAverage.map { String(format: "%.2f", $0) }.joined(separator: " "))
            }
            section("History")
            HistoryChart(series: [ChartSeries(name: "CPU", values: h.cpu.values, color: .blue)], range: 0...100, format: Fmt.percent)
            section("Cores")
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(c.perCore.enumerated()), id: \.offset) { i, v in
                    let isE = i < c.efficiencyCores
                    VStack(spacing: 4) {
                        Text(Fmt.percent(v)).font(.caption2).monospacedDigit()
                        GeometryReader { geo in
                            VStack {
                                Spacer(minLength: 0)
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Level.percent(v).accent.opacity(isE ? 0.6 : 0.9))
                                    .frame(height: max(2, geo.size.height * v / 100))
                            }
                        }
                        .frame(height: 90)
                        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 3))
                        Text(isE ? "E\(i + 1)" : "P\(i - c.efficiencyCores + 1)").font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 44)
                }
            }
        } else {
            ProgressView()
        }
    }

    @ViewBuilder
    private func memory(_ s: Snapshot, _ h: History) -> some View {
        if let m = s.memory {
            LazyVGrid(columns: grid, spacing: 10) {
                StatTile(title: "Used", value: "\(Fmt.bytes(m.used)) · \(Fmt.percent(m.usedPercent))", color: Level.percent(m.usedPercent).color)
                StatTile(title: "Pressure", value: m.pressure.title,
                         color: m.pressure == .normal ? .green : m.pressure == .warning ? .orange : .red)
                StatTile(title: "App memory", value: Fmt.bytes(m.app))
                StatTile(title: "Wired", value: Fmt.bytes(m.wired))
                StatTile(title: "Compressed", value: Fmt.bytes(m.compressed))
                StatTile(title: "Cached files", value: Fmt.bytes(m.cached))
                StatTile(title: "Swap used", value: Fmt.bytes(m.swapUsed))
                StatTile(title: "Physical memory", value: Fmt.bytes(m.total))
            }
            section("Breakdown")
            let parts: [(String, UInt64, Color)] = [("App", m.app, .blue), ("Wired", m.wired, .orange),
                                                    ("Compressed", m.compressed, .purple), ("Cached", m.cached, .gray),
                                                    ("Free", m.free, .green.opacity(0.4))]
            GeometryReader { geo in
                HStack(spacing: 1) {
                    ForEach(parts, id: \.0) { name, bytes, color in
                        color.frame(width: max(0, geo.size.width * CGFloat(bytes) / CGFloat(max(m.total, 1)) - 1))
                    }
                }
            }
            .frame(height: 18)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            HStack(spacing: 14) {
                ForEach(parts, id: \.0) { name, bytes, color in
                    HStack(spacing: 4) {
                        Circle().fill(color).frame(width: 8, height: 8)
                        Text("\(name) \(Fmt.bytes(bytes))").font(.caption)
                    }
                }
            }
            section("History")
            HistoryChart(series: [ChartSeries(name: "Memory used", values: h.memory.values, color: .blue)], range: 0...100, format: Fmt.percent)
        } else {
            ProgressView()
        }
    }

    @ViewBuilder
    private func gpu(_ s: Snapshot, _ h: History) -> some View {
        if let g = s.gpu {
            LazyVGrid(columns: grid, spacing: 10) {
                StatTile(title: "Utilization", value: Fmt.percent(g.utilization), color: Level.percent(g.utilization).color)
                StatTile(title: "Renderer", value: Fmt.percent(g.renderer))
                StatTile(title: "Tiler", value: Fmt.percent(g.tiler))
                StatTile(title: "Memory in use", value: Fmt.bytes(g.memoryInUse))
                StatTile(title: "Temperature", value: temp(s.temps?.gpu))
                StatTile(title: "Power", value: s.power?.gpu.map(Fmt.watts) ?? "–")
            }
            section("History")
            HistoryChart(series: [ChartSeries(name: "GPU", values: h.gpu.values, color: .purple)], range: 0...100, format: Fmt.percent)
        } else {
            Text("GPU statistics are not available on this Mac.").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func sensors(_ s: Snapshot, _ h: History) -> some View {
        LazyVGrid(columns: grid, spacing: 10) {
            StatTile(title: "CPU average", value: temp(s.temps?.cpu), color: s.temps?.cpu.map { Level.temperature($0).color } ?? .primary)
            StatTile(title: "CPU hottest", value: temp(s.temps?.cpuMax))
            StatTile(title: "GPU", value: temp(s.temps?.gpu))
            StatTile(title: "Thermal state", value: s.thermal.title, color: s.thermal == .nominal ? .green : .orange)
        }
        section("Fans")
        if let fans = s.fans?.fans, !fans.isEmpty {
            LazyVGrid(columns: grid, spacing: 10) {
                ForEach(fans) { f in
                    StatTile(title: "Fan \(f.id + 1)" + (f.maxRPM.map { " (max \(Fmt.rpm($0)))" } ?? ""),
                             value: f.rpm < 1 ? "Off" : Fmt.rpm(f.rpm))
                }
            }
        } else {
            Text(s.fans == nil ? "–" : "This Mac has no fans.").foregroundStyle(.secondary)
        }
        section("History")
        let fToC: (Double) -> String = { Fmt.temperature($0, fahrenheit: prefs.fahrenheit) }
        HistoryChart(series: [ChartSeries(name: "CPU", values: h.cpuTemp.values, color: .orange),
                              ChartSeries(name: "GPU", values: h.gpuTemp.values, color: .purple)],
                     range: 20...110, format: fToC)
        section("All sensors")
        let list = s.temps?.sensors ?? []
        if list.isEmpty {
            Text("Reading sensors…").foregroundStyle(.secondary)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 6)], alignment: .leading, spacing: 4) {
                ForEach(list) { sensor in
                    HStack {
                        Text(sensor.name).font(.callout)
                        Spacer()
                        Text(temp(sensor.value)).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 5))
                }
            }
        }
    }

    @ViewBuilder
    private func power(_ s: Snapshot, _ h: History, _ p: Presenter) -> some View {
        LazyVGrid(columns: grid, spacing: 10) {
            StatTile(title: "Whole Mac", value: s.power?.system.map(Fmt.watts) ?? "–")
            StatTile(title: "CPU", value: s.power?.cpu.map(Fmt.watts) ?? "–")
            StatTile(title: "GPU", value: s.power?.gpu.map(Fmt.watts) ?? "–")
            StatTile(title: "Neural Engine", value: s.power?.ane.map(Fmt.watts) ?? "–")
            StatTile(title: "Memory (DRAM)", value: s.power?.dram.map(Fmt.watts) ?? "–")
        }
        section("History")
        HistoryChart(series: [ChartSeries(name: "Power", values: h.power.values, color: .yellow)], format: Fmt.watts)
        section("Battery")
        if let b = s.battery {
            LazyVGrid(columns: grid, spacing: 10) {
                StatTile(title: "Charge", value: Fmt.percent(b.percent), color: p.level(.battery, s).color)
                StatTile(title: "State", value: p.detail(.battery, s))
                StatTile(title: "Health", value: b.health.map(Fmt.percent) ?? "–")
                StatTile(title: "Cycles", value: b.cycleCount.map(String.init) ?? "–")
                if let w = b.watts {
                    StatTile(title: w >= 0 ? "Charging power" : "Battery drain", value: Fmt.watts(abs(w)))
                }
            }
        } else {
            Text("This Mac has no battery.").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func network(_ s: Snapshot, _ h: History) -> some View {
        if let n = s.network {
            LazyVGrid(columns: grid, spacing: 10) {
                StatTile(title: "Download", value: Fmt.rate(n.inRate))
                StatTile(title: "Upload", value: Fmt.rate(n.outRate))
                StatTile(title: "Received since boot", value: Fmt.bytes(n.totalIn, base: 1000))
                StatTile(title: "Sent since boot", value: Fmt.bytes(n.totalOut, base: 1000))
            }
        }
        section("History")
        HistoryChart(series: [ChartSeries(name: "Download", values: h.netIn.values, color: .blue),
                              ChartSeries(name: "Upload", values: h.netOut.values, color: .red)],
                     format: { Fmt.rate($0) })
    }

    @ViewBuilder
    private func disk(_ s: Snapshot, _ h: History) -> some View {
        if let d = s.disk {
            LazyVGrid(columns: grid, spacing: 10) {
                StatTile(title: "Read", value: Fmt.rate(d.readRate))
                StatTile(title: "Write", value: Fmt.rate(d.writeRate))
                if let free = d.freeBytes { StatTile(title: "Free space", value: Fmt.bytes(free, base: 1000)) }
                if let total = d.totalBytes { StatTile(title: "Disk size", value: Fmt.bytes(total, base: 1000)) }
            }
            if let free = d.freeBytes, let total = d.totalBytes, total > 0 {
                ProgressView(value: Double(total - min(free, total)), total: Double(total)) {
                    Text("Startup disk: \(Fmt.bytes(total - min(free, total), base: 1000)) used of \(Fmt.bytes(total, base: 1000))")
                        .font(.caption)
                }
            }
        }
        section("History")
        HistoryChart(series: [ChartSeries(name: "Read", values: h.diskRead.values, color: .blue),
                              ChartSeries(name: "Write", values: h.diskWrite.values, color: .red)],
                     format: { Fmt.rate($0) })
    }

    @ViewBuilder
    private func processes(_ s: Snapshot) -> some View {
        Text("Your processes, updated every 2 seconds. System processes owned by other users are not listed.")
            .font(.caption)
            .foregroundStyle(.secondary)
        ProcessListView(list: s.processes, byMemory: $byMemory, limit: 40)
    }
}
