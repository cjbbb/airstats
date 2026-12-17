import Foundation
import Testing
@testable import AirStatKit
@testable import AirStatUI

@Suite("Panel process controls")
struct PanelProcessTests {
    @Test func independentRankings() {
        let snapshot = ProcessSnapshot(processes: [
            ProcessRow(pid: 7, name: "CPU", cpuPercent: 150, memoryBytes: 2),
            ProcessRow(pid: 8, name: "Memory", memoryBytes: 100),
            ProcessRow(pid: 9, name: "GPU", cpuPercent: 1, gpuPercent: 25)
        ])
        #expect(snapshot.topRows(for: .cpu).map(\.pid) == [7, 9])
        #expect(snapshot.topRows(for: .memory).map(\.pid) == [8, 7])
        #expect(snapshot.topRows(for: .gpu).map(\.pid) == [9])
        #expect(SnapshotFixtures.processes().topRows(for: .cpu).count == 5)
    }

    @Test func gpuDeltas() {
        var sample = GPUProcessUsage()
        let first: [UInt64: GPUProcessUsage.Reading] = [
            1: .init(pid: 5, nanoseconds: 1), 2: .init(pid: 5, nanoseconds: 2),
            3: .init(pid: 5, nanoseconds: 10), 4: .init(pid: 6, nanoseconds: 10)
        ]
        #expect(sample.update(first, elapsed: 0).isEmpty)
        let result = sample.update([
            1: .init(pid: 5, nanoseconds: 100_000_001),
            2: .init(pid: 5, nanoseconds: 200_000_002),
            3: .init(pid: 5, nanoseconds: 1),
            4: .init(pid: 7, nanoseconds: 50),
            5: .init(pid: 8, nanoseconds: 50)
        ], elapsed: 2)
        #expect(result == [5: 15])
    }

    @Test(arguments: [false, true])
    func signalOnlyVerifiedChild(force: Bool) throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["5"]
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        let pid = child.processIdentifier
        try #require(proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size)
        var row = ProcessRow(pid: pid, name: "sleep", startTime: .distantPast)
        #expect(!row.terminate(force: force))
        #expect(child.isRunning)
        row.startTime = Date(timeIntervalSince1970: Double(info.pbi_start_tvsec)
                             + Double(info.pbi_start_tvusec) / 1_000_000)
        try #require(row.terminate(force: force))
        child.waitUntilExit()
        #expect(child.terminationStatus == (force ? SIGKILL : SIGTERM))
        #expect(!row.terminate(force: force))
        #expect(!ProcessRow(pid: getpid(), name: "self", startTime: Date()).canTerminate)
    }
}

@MainActor
@Suite("Panel summaries and disclosure persistence")
struct PanelPreferenceTests {
    @Test func restoreAfterRelaunch() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(directory: dir)
        for module in [PanelModule.cpu, .memory, .thermal, .gpu, .memory] {
            store.update { $0.panel.collapsedModules = $0.panel.collapsedModules(toggling: module) }
        }
        store.flush()
        let restored = SettingsStore(directory: dir).settings.panel
        #expect(Set(restored.visibleModules).subtracting(restored.collapsedModules) == [.cpu, .gpu, .thermal])
    }

    @Test func signedBatteryPowerAndTemperature() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = MetricsEngine(settingsStore: SettingsStore(directory: dir))
        let formatter = MetricFormatter()
        var sample = SnapshotFixtures.nominal
        engine.ingest(sample)
        let discharge = PanelSummary.make(for: .battery, engine: engine, formatter: formatter)
        #expect(discharge.value == "11.7 W")
        #expect(discharge.caption == "｜76%")
        #expect(discharge.prefix == tr("放电", "Discharging"))
        let temperature = PanelSummary.make(for: .thermal, engine: engine, formatter: formatter)
        #expect(temperature.prefix == tr("CPU 平均", "CPU avg."))
        #expect(temperature.value == formatter.temperature(52))
        engine.ingest(SnapshotFixtures.charging)
        let charge = PanelSummary.make(for: .battery, engine: engine, formatter: formatter)
        #expect(charge.value == "23.4 W")
        #expect(charge.prefix == tr("充电", "Charging"))
        var power = try #require(sample.power.value)
        power.batteryWatts = nil
        sample.power = .value(power)
        engine.ingest(sample)
        #expect(PanelSummary.make(for: .battery, engine: engine, formatter: formatter).value == "76%")
    }
}
