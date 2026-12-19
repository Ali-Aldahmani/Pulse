import Charts
import PulseCore
import SwiftUI

extension DashboardPage {
    /// Sidebar sections, in order.
    static let groups: [(title: String, pages: [DashboardPage])] = [
        ("Summary", [.overview]),
        ("Compute", [.cpu, .gpu, .memory]),
        ("Thermal & Power", [.sensors, .power]),
        ("Input & Output", [.network, .disk]),
        ("Apps", [.processes]),
    ]

    var tint: Color {
        switch self {
        case .overview: .secondary
        case .cpu: Reading.cpu.tint
        case .gpu: Reading.gpu.tint
        case .memory: Reading.memory.tint
        case .sensors: Reading.cpuTemp.tint
        case .power: Reading.power.tint
        case .network: Reading.network.tint
        case .disk: Reading.disk.tint
        case .processes: .secondary
        }
    }

    var hasCharts: Bool { self != .overview && self != .processes }
}

/// What the dashboard shows while paused: the moment Pause was pressed.
struct FrozenMetrics {
    let snapshot: Snapshot
    let history: History
}

struct DashboardView: View {
    @Bindable var store: MetricsStore
    let prefs: Preferences
    @AppStorage("dashboardChartWindow") private var chartWindow = 300
    @State private var frozen: FrozenMetrics?

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<DashboardPage?>(
                get: { store.dashboardPage },
                set: { if let p = $0 { store.dashboardPage = p } }
            )) {
                ForEach(DashboardPage.groups, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.pages) { page in
                            Label {
                                Text(page.title)
                            } icon: {
                                Image(systemName: page.symbol).foregroundStyle(page.tint)
                            }
                            .tag(page)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            Group {
                if store.dashboardPage == .processes {
                    ProcessTable(list: (frozen?.snapshot ?? store.snapshot).processes)
                        .padding(20)
                } else {
                    ScrollView {
                        DashboardPageView(page: store.dashboardPage, store: store, prefs: prefs, frozen: frozen)
                            .padding(20)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .environment(\.chartWindow, chartWindow)
            .navigationTitle(store.dashboardPage.title)
            .navigationSubtitle(frozen == nil ? "" : "Paused")
            .toolbar {
                ToolbarItem {
                    Picker("Time Range", selection: $chartWindow) {
                        Text("1 min").tag(60)
                        Text("5 min").tag(300)
                        Text("10 min").tag(600)
                    }
                    .pickerStyle(.segmented)
                    .disabled(!store.dashboardPage.hasCharts)
                    .help("How much history the charts show")
                }
                ToolbarItem {
                    Button {
                        frozen = frozen == nil ? FrozenMetrics(snapshot: store.snapshot, history: store.history) : nil
                    } label: {
                        Label(frozen == nil ? "Pause" : "Resume", systemImage: frozen == nil ? "pause.fill" : "play.fill")
                    }
                    .help(frozen == nil ? "Pause the dashboard to look at a moment" : "Resume live updates")
                }
            }
        }
    }
}

struct DashboardPageView: View {
    let page: DashboardPage
    let store: MetricsStore
    let prefs: Preferences
    var frozen: FrozenMetrics? = nil
    @State private var byMemory = false

    private let grid = [GridItem(.adaptive(minimum: 150), spacing: 10)]

    var body: some View {
        let _ = store.historyVersion
        let s = frozen?.snapshot ?? store.snapshot
        let h = frozen?.history ?? store.history
        let p = Presenter(prefs: prefs)
        VStack(alignment: .leading, spacing: 14) {
            switch page {
            case .overview: overview(s, h, p)
            case .cpu: cpu(s, h)
            case .memory: memory(s, h)
            case .gpu: gpu(s, h)
            case .sensors: sensors(s, h)
            case .power: power(s, h, p)
            case .network: network(s, h)
            case .disk: disk(s, h)
            case .processes: ProcessListView(list: s.processes, byMemory: $byMemory, limit: 40)
            }
        }
    }

    private func temp(_ c: Double?) -> String {
        c.map { Fmt.temperature($0, fahrenheit: prefs.fahrenheit) } ?? "–"
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.headline).padding(.top, 4)
    }

    private var waiting: some View {
        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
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
                .dashboardCard()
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
            HistoryChart(title: "CPU usage", series: [ChartSeries(name: "CPU", values: h.cpu.values, color: Reading.cpu.tint)],
                         range: 0...100, format: Fmt.percent)
            CoresChart(cpu: c)
        } else {
            waiting
        }
    }

    @ViewBuilder
    private func memory(_ s: Snapshot, _ h: History) -> some View {
        if let m = s.memory {
            LazyVGrid(columns: grid, spacing: 10) {
                StatTile(title: "Used", value: "\(Fmt.bytes(m.used)) · \(Fmt.percent(m.usedPercent))",
                         color: Level.percent(m.usedPercent).color)
                StatTile(title: "Pressure", value: m.pressure.title, color: m.pressure.color)
                StatTile(title: "App memory", value: Fmt.bytes(m.app))
                StatTile(title: "Wired", value: Fmt.bytes(m.wired))
                StatTile(title: "Compressed", value: Fmt.bytes(m.compressed))
                StatTile(title: "Cached files", value: Fmt.bytes(m.cached))
                StatTile(title: "Swap used", value: Fmt.bytes(m.swapUsed))
                StatTile(title: "Physical memory", value: Fmt.bytes(m.total))
            }
            MemoryBreakdown(memory: m)
            HistoryChart(title: "Memory used",
                         series: [ChartSeries(name: "Memory used", values: h.memory.values, color: Reading.memory.tint)],
                         range: 0...100, format: Fmt.percent)
        } else {
            waiting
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
            HistoryChart(title: "GPU usage", series: [ChartSeries(name: "GPU", values: h.gpu.values, color: Reading.gpu.tint)],
                         range: 0...100, format: Fmt.percent)
        } else {
            Text("GPU statistics are not available on this Mac.").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func sensors(_ s: Snapshot, _ h: History) -> some View {
        LazyVGrid(columns: grid, spacing: 10) {
            StatTile(title: "CPU average", value: temp(s.temps?.cpu),
                     color: s.temps?.cpu.map { Level.temperature($0).color } ?? .primary)
            StatTile(title: "CPU hottest", value: temp(s.temps?.cpuMax))
            StatTile(title: "GPU", value: temp(s.temps?.gpu))
            StatTile(title: "Thermal state", value: s.thermal.title, color: s.thermal == .nominal ? .green : .orange)
        }
        let fToC: (Double) -> String = { Fmt.temperature($0, fahrenheit: prefs.fahrenheit) }
        HistoryChart(title: "Temperature",
                     series: [ChartSeries(name: "CPU", values: h.cpuTemp.values, color: .orange),
                              ChartSeries(name: "GPU", values: h.gpuTemp.values, color: .purple)],
                     range: 20...110, format: fToC)
        sectionTitle("Fans")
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
        sectionTitle("All sensors")
        let list = s.temps?.sensors ?? []
        if list.isEmpty {
            Text("Reading sensors…").foregroundStyle(.secondary)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], alignment: .leading, spacing: 6) {
                ForEach(list) { sensor in
                    HStack {
                        Text(sensor.name).lineLimit(1)
                        Spacer()
                        Text(temp(sensor.value)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
            }
            .dashboardCard()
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
        HistoryChart(title: "Power", series: [ChartSeries(name: "Power", values: h.power.values, color: Reading.power.tint)],
                     format: Fmt.watts)
        sectionTitle("Battery")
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
        HistoryChart(title: "Network",
                     series: [ChartSeries(name: "Download", values: h.netIn.values, color: .blue),
                              ChartSeries(name: "Upload", values: h.netOut.values, color: .orange)],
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
                let used = total - min(free, total)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Startup disk").font(.headline)
                        Spacer()
                        Text("\(Fmt.bytes(used, base: 1000)) used of \(Fmt.bytes(total, base: 1000))")
                            .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                    }
                    ProgressView(value: Double(used), total: Double(total))
                        .tint(Reading.disk.tint)
                }
                .dashboardCard()
            }
        }
        HistoryChart(title: "Disk activity",
                     series: [ChartSeries(name: "Read", values: h.diskRead.values, color: .blue),
                              ChartSeries(name: "Write", values: h.diskWrite.values, color: .orange)],
                     format: { Fmt.rate($0) })
    }
}

// MARK: - CPU cores

struct CoresChart: View {
    let cpu: CPUStats

    private struct Core: Identifiable {
        let id: Int
        let label: String
        let value: Double
        let kind: String
    }

    var body: some View {
        let cores = cpu.perCore.enumerated().map { i, v in
            let isE = i < cpu.efficiencyCores
            return Core(id: i, label: isE ? "E\(i + 1)" : "P\(i - cpu.efficiencyCores + 1)", value: v,
                        kind: isE ? "Efficiency" : "Performance")
        }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Cores").font(.headline)
                Spacer()
                if cpu.efficiencyCores > 0 {
                    legend("Performance", Reading.cpu.tint)
                    legend("Efficiency", .cyan)
                }
            }
            Chart(cores) { c in
                BarMark(x: .value("Core", c.label), y: .value("Usage", c.value), width: .ratio(0.6))
                    .foregroundStyle(by: .value("Kind", c.kind))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .annotation(position: .top, spacing: 2) {
                        Text(Fmt.percent(c.value)).font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                    }
            }
            .chartForegroundStyleScale(["Performance": Reading.cpu.tint, "Efficiency": Color.cyan])
            .chartLegend(.hidden)
            .chartYScale(domain: 0...100)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 50, 100]) { v in
                    AxisGridLine()
                    AxisValueLabel { if let d = v.as(Double.self) { Text(Fmt.percent(d)) } }
                }
            }
            .frame(height: 150)
        }
        .dashboardCard()
    }

    private func legend(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(name).font(.callout).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Memory breakdown

struct MemoryBreakdown: View {
    let memory: MemoryStats

    var body: some View {
        let m = memory
        let parts: [(String, UInt64, Color)] = [("App", m.app, .blue), ("Wired", m.wired, .orange),
                                                ("Compressed", m.compressed, .purple), ("Cached", m.cached, .gray),
                                                ("Free", m.free, .green.opacity(0.45))]
        VStack(alignment: .leading, spacing: 10) {
            Text("Breakdown").font(.headline)
            Chart(parts, id: \.0) { name, bytes, _ in
                BarMark(x: .value("Bytes", Double(bytes)), y: .value("Memory", "Memory"), height: .fixed(18))
                    .foregroundStyle(by: .value("Part", name))
            }
            .chartForegroundStyleScale(domain: parts.map(\.0), range: parts.map(\.2))
            .chartXScale(domain: 0...Double(max(m.total, 1)))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .frame(height: 18)
            HStack(spacing: 16) {
                ForEach(parts, id: \.0) { name, bytes, color in
                    HStack(spacing: 5) {
                        Circle().fill(color).frame(width: 8, height: 8)
                        Text(name).foregroundStyle(.secondary)
                        Text(Fmt.bytes(bytes)).monospacedDigit()
                    }
                    .font(.callout)
                }
            }
        }
        .dashboardCard()
    }
}

// MARK: - Processes

/// Native sortable table of processes. Quit from the context menu or the button below.
struct ProcessTable: View {
    let list: ProcessList?
    @State private var sortOrder = [KeyPathComparator(\ProcessRow.cpu, order: .reverse)]
    @State private var selection = Set<ProcessRow.ID>()

    var body: some View {
        // The sampler keeps two top lists; merge them so either sort has its leaders.
        var seen = Set<Int32>()
        let rows = ((list?.byCPU ?? []) + (list?.byMemory ?? []))
            .filter { seen.insert($0.pid).inserted }
            .sorted(using: sortOrder)
        let measured = list?.measured ?? false

        VStack(alignment: .leading, spacing: 10) {
            Table(rows, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Process", value: \.name) { row in
                    HStack(spacing: 8) {
                        Image(nsImage: ProcessActions.icon(for: row)).resizable().frame(width: 16, height: 16)
                        Text(row.name).lineLimit(1).truncationMode(.middle)
                    }
                }
                .width(min: 180, ideal: 280)
                TableColumn("% CPU", value: \.cpu) { row in
                    Text(measured ? String(format: "%.1f", row.cpu) : "…")
                        .monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 60, ideal: 80)
                TableColumn("Memory", value: \.memory) { row in
                    Text(Fmt.bytes(row.memory)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 70, ideal: 90)
                TableColumn("PID", value: \.pid) { row in
                    Text(String(row.pid)).monospacedDigit().foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 50, ideal: 70)
            }
            .contextMenu(forSelectionType: ProcessRow.ID.self) { ids in
                let chosen = rows.filter { ids.contains($0.pid) }
                if chosen.count == 1, let row = chosen.first {
                    Button("Quit “\(row.name)”") { ProcessActions.quit(row) }
                }
            }
            HStack {
                Text("Your processes, updated every 2 seconds. System processes owned by other users are not listed.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit Process") {
                    if let row = rows.first(where: { selection.contains($0.pid) }) { ProcessActions.quit(row) }
                }
                .disabled(selection.count != 1)
            }
        }
    }
}
