import Testing
import Foundation
@testable import AirStatKit
@testable import AirStatUI

struct MenuBarLoadColorTests {
    private func items(_ snapshot: SystemSnapshot, settings: Settings = Settings()) -> [MenuBarItemRender] {
        MenuBarRenderModel(snapshot: snapshot, history: MetricHistory(), settings: settings,
                           isStale: false).items
    }

    @Test func utilizationThresholds() {
        for (value, color) in [(0.59, MenuBarItemRender.LoadColor.green), (0.60, .yellow),
                               (0.84, .yellow), (0.85, .red)] {
            var snapshot = SnapshotFixtures.nominal
            snapshot.cpu = .value(SnapshotFixtures.cpu(busy: value))
            snapshot.gpu = .value(SnapshotFixtures.gpu(utilization: value))
            let rendered = items(snapshot)
            #expect(rendered[0].loadColor == color)
            #expect(rendered[1].loadColor == color)
        }
    }

    @Test func kernelPressureWinsEvenWhenPercentageIsUnchanged() {
        var snapshot = SnapshotFixtures.nominal
        var memory = SnapshotFixtures.memory(usedFraction: 0.90, pressure: 0.20)
        for (pressure, color) in [(MemoryPressureLevel.normal, MenuBarItemRender.LoadColor.green),
                                  (.warning, .yellow), (.critical, .red)] {
            memory.memoryPressure = pressure
            snapshot.memory = .value(memory)
            #expect(items(snapshot)[2].loadColor == color)
            var settings = Settings()
            settings.menuBar.items = [MenuBarItemConfig(metric: .memoryUsage)]
            #expect(items(snapshot, settings: settings)[0].loadColor == color)
        }
    }

    @Test func powerColorsFollowDisplayedWatts() {
        var snapshot = SnapshotFixtures.nominal
        var power = PowerSnapshot()
        for (watts, color) in [(9.94, MenuBarItemRender.LoadColor.green), (9.99, .yellow),
                               (10.0, .yellow), (19.94, .yellow), (20.0, .red)] {
            power.systemWatts = watts
            snapshot.power = .value(power)
            #expect(items(snapshot).last?.loadColor == color)
        }
        snapshot.power = .pending
        #expect(items(snapshot).last?.loadColor == nil)
    }

    @Test func unavailableAndOptOut() {
        var snapshot = SnapshotFixtures.nominal
        snapshot.gpu = .pending
        #expect(items(snapshot)[1].loadColor == nil)
        var settings = Settings()
        settings.menuBar.usesLoadColors = false
        #expect(items(snapshot, settings: settings).allSatisfy { $0.loadColor == nil })
    }

    @Test func oldSettingsKeepWorkingShortcuts() throws {
        let data = Data("""
        {"overlay":{"isEnabled":true},"general":{"updateInterval":0.5},
         "shortcuts":{"bindings":["toggleOverlay",{"keyCode":7,"modifierFlags":1,"characters":"x"},
                                   "openSettings",{"keyCode":8,"modifierFlags":1,"characters":"c"}]}}
        """.utf8)
        let settings = try JSONDecoder().decode(Settings.self, from: data)
        #expect(settings.shortcuts.bindings[.openSettings]?.keyCode == 8)
        #expect(settings.general.updateInterval == 1)
        #expect(!String(decoding: try JSONEncoder().encode(settings), as: UTF8.self).contains("overlay"))
    }
}
