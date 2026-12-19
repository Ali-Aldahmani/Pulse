import XCTest
@testable import PulseCore

final class CPUMathTests: XCTestCase {
    func testBusyPercentPerCore() {
        // user, system, idle, nice for two cores
        let prev: [UInt32] = [100, 50, 800, 0, 0, 0, 0, 0]
        let cur: [UInt32] = [130, 60, 860, 0, 10, 10, 80, 0]
        let t = CPUMath.coreTicks(prev: prev, cur: cur)
        XCTAssertEqual(t.count, 2)
        XCTAssertEqual(CPUMath.percent(t[0].busy, of: t[0].total), 40, accuracy: 0.001)
        XCTAssertEqual(CPUMath.percent(t[1].busy, of: t[1].total), 20, accuracy: 0.001)
    }

    func testCountersThatWrapAround() {
        let prev: [UInt32] = [UInt32.max - 9, 0, 0, 0]
        let cur: [UInt32] = [10, 0, 20, 0]
        let t = CPUMath.coreTicks(prev: prev, cur: cur)
        XCTAssertEqual(t[0].user, 20)
        XCTAssertEqual(CPUMath.percent(t[0].busy, of: t[0].total), 50, accuracy: 0.001)
    }

    func testIdleCoreIsZeroAndNoTicksIsZero() {
        XCTAssertEqual(CPUMath.percent(0, of: 0), 0)
        XCTAssertEqual(CPUMath.percent(5, of: 0), 0)
    }

    func testClusters() {
        let s = CPUStats(total: 0, user: 0, system: 0, perCore: [10, 20, 30, 40, 100, 100],
                         efficiencyCores: 4, performanceCores: 2, loadAverage: [])
        XCTAssertEqual(s.eCluster!, 25, accuracy: 0.001)
        XCTAssertEqual(s.pCluster!, 100, accuracy: 0.001)
    }
}

final class MemoryTests: XCTestCase {
    func testActivityMonitorBreakdown() {
        let page: UInt64 = 16384
        let total: UInt64 = 8 * 1024 * 1024 * 1024
        let c = MemoryStats.compute(pageSize: page, total: total, internalPages: 100_000, purgeablePages: 10_000,
                                    wiredPages: 50_000, compressedPages: 20_000, externalPages: 30_000)
        XCTAssertEqual(c.app, 90_000 * page)
        XCTAssertEqual(c.used, (90_000 + 50_000 + 20_000) * page)
        XCTAssertEqual(c.cached, 40_000 * page)
        XCTAssertEqual(c.free, total - c.used - c.cached)
    }

    func testFreeNeverUnderflows() {
        let c = MemoryStats.compute(pageSize: 1, total: 10, internalPages: 20, purgeablePages: 0,
                                    wiredPages: 0, compressedPages: 0, externalPages: 0)
        XCTAssertEqual(c.free, 0)
    }
}

final class RingBufferTests: XCTestCase {
    func testKeepsMostRecentInOrder() {
        var r = RingBuffer(capacity: 3)
        XCTAssertNil(r.last)
        [1, 2, 3, 4, 5].forEach { r.append(Double($0)) }
        XCTAssertEqual(r.count, 3)
        XCTAssertEqual(r.values, [3, 4, 5])
        XCTAssertEqual(r.suffix(2), [4, 5])
        XCTAssertEqual(r.suffix(10), [3, 4, 5])
        XCTAssertEqual(r.last, 5)
    }
}

final class FormatTests: XCTestCase {
    func testBytes() {
        XCTAssertEqual(Fmt.bytes(UInt64(8) * 1024 * 1024 * 1024), "8.0 GB")
        XCTAssertEqual(Fmt.bytes(UInt64(512) * 1024 * 1024), "512 MB")
        XCTAssertEqual(Fmt.bytes(UInt64(65_900_000_000), base: 1000), "65.9 GB")
    }

    func testRates() {
        XCTAssertEqual(Fmt.rate(1_200_000), "1.2 MB/s")
        XCTAssertEqual(Fmt.rate(1_200_000, compact: true), "1.2M")
        XCTAssertEqual(Fmt.rate(30_000, compact: true), "30K")
        XCTAssertEqual(Fmt.rate(-5), "0 B/s")
    }

    func testTemperature() {
        XCTAssertEqual(Fmt.temperature(50, fahrenheit: false), "50°C")
        XCTAssertEqual(Fmt.temperature(50, fahrenheit: true), "122°F")
        XCTAssertEqual(Fmt.temperature(49.6, fahrenheit: false, compact: true), "50°")
    }

    func testOther() {
        XCTAssertEqual(Fmt.watts(4.25), "4.2 W")
        XCTAssertEqual(Fmt.watts(15.4), "15 W")
        XCTAssertEqual(Fmt.duration(minutes: 125), "2:05")
    }
}

final class ReadingSettingTests: XCTestCase {
    func testMergeKeepsOrderAndAddsNewReadings() {
        let saved = [ReadingSetting(.gpu, menuBar: true, dropdown: false, dashboard: true),
                     ReadingSetting(.cpu, menuBar: false, dropdown: true, dashboard: true),
                     ReadingSetting(.gpu, menuBar: false, dropdown: false, dashboard: false)]
        let merged = ReadingSetting.merged(saved: saved)
        XCTAssertEqual(merged.first?.reading, .gpu)
        XCTAssertEqual(merged.first?.menuBar, true)
        XCTAssertEqual(merged[1].reading, .cpu)
        XCTAssertEqual(merged.count, Reading.allCases.count)
        XCTAssertEqual(Set(merged.map(\.reading)), Set(Reading.allCases))
    }

    func testProcessesNeverInMenuBar() {
        XCTAssertFalse(ReadingSetting(.processes, menuBar: true, dropdown: true, dashboard: true).menuBar)
    }

    func testDemandFollowsWhatIsVisible() {
        let settings = [ReadingSetting(.cpu, menuBar: true, dropdown: true, dashboard: true),
                        ReadingSetting(.network, menuBar: false, dropdown: true, dashboard: true),
                        ReadingSetting(.processes, menuBar: false, dropdown: true, dashboard: true)]
        let closed = ReadingSetting.demand(for: settings, dropdownOpen: false, dashboardOpen: false, dashboardNeedsProcesses: false)
        XCTAssertEqual(closed, .cpu)
        let open = ReadingSetting.demand(for: settings, dropdownOpen: true, dashboardOpen: false, dashboardNeedsProcesses: false)
        XCTAssertEqual(open, [.cpu, .network, .processes])
        let dash = ReadingSetting.demand(for: settings, dropdownOpen: false, dashboardOpen: true, dashboardNeedsProcesses: false)
        XCTAssertTrue(dash.isSuperset(of: .allButProcesses))
        XCTAssertFalse(dash.contains(.processes))
    }

    func testNothingVisibleMeansNoSampling() {
        let settings = ReadingSetting.defaults.map {
            ReadingSetting($0.reading, menuBar: false, dropdown: true, dashboard: true)
        }
        XCTAssertEqual(ReadingSetting.demand(for: settings, dropdownOpen: false, dashboardOpen: false, dashboardNeedsProcesses: false), [])
    }
}

final class ProcessNameTests: XCTestCase {
    func testAppBundleName() {
        let r = ProcessSampler.displayName(forExecutablePath: "/Applications/Safari.app/Contents/MacOS/Safari")
        XCTAssertEqual(r.name, "Safari")
        XCTAssertEqual(r.bundle, "/Applications/Safari.app")
    }

    func testHelperInsideAppKeepsOwnName() {
        let r = ProcessSampler.displayName(forExecutablePath:
            "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper")
        XCTAssertEqual(r.name, "Google Chrome Helper")
        XCTAssertNil(r.bundle)
    }

    func testPlainExecutable() {
        XCTAssertEqual(ProcessSampler.displayName(forExecutablePath: "/usr/sbin/cfprefsd").name, "cfprefsd")
    }
}

/// Smoke test against the real machine: every sampler returns without crashing.
final class LiveSamplerTests: XCTestCase {
    func testEngineSamplesEverything() {
        let e = SamplingEngine()
        let all: Demand = [.allButProcesses, .processes]
        _ = e.sample(.init(demand: all, detailedPower: true))
        Thread.sleep(forTimeInterval: 0.3)
        let s = e.sample(.init(demand: all, detailedPower: true))
        XCTAssertNotNil(s.cpu)
        XCTAssertNotNil(s.memory)
        XCTAssertGreaterThan(s.memory?.total ?? 0, 0)
        XCTAssertNotNil(s.network)
        XCTAssertNotNil(s.processes)
    }
}
