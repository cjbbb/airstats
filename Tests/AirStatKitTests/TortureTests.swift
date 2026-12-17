import Testing
import Foundation
import SwiftUI
import AppKit
@testable import AirStatKit
@testable import AirStatUI

@MainActor
@Suite("Torture")
struct TortureTests {

    private func dir() -> URL {
        let d = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirStatTorture-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private func decode(_ json: String) throws -> AirStatKit.Settings {
        try JSONDecoder().decode(AirStatKit.Settings.self, from: Data(json.utf8))
    }

    // MARK: Settings fuzz

    @Test("a settings file that is a directory, empty, or binary garbage still opens")
    func hostileSettingsFile() {
        for payload in [Data(), Data([0xff, 0xfe, 0x00]), Data("{".utf8), Data("null".utf8)] {
            let d = dir()
            try? payload.write(to: d.appendingPathComponent("settings.json"))
            let store = SettingsStore(directory: d)
            #expect(store.settings.general.updateInterval > 0, "a bad file cost the defaults")
        }
    }

    @Test("importing hostile JSON never throws past the caller or wipes the store")
    func hostileImport() {
        let store = SettingsStore(directory: dir())
        let before = store.settings.general.updateInterval
        for payload in ["[]", "null", "{\"overlay\":[]}", String(repeating: "{", count: 5_000)] {
            _ = try? store.importJSON(Data(payload.utf8))
        }
        #expect(store.settings.general.updateInterval == before)
    }

    @Test("an exported file round-trips through import unchanged")
    func exportImportRoundTrip() throws {
        let store = SettingsStore(directory: dir())
        store.update {
            $0.general.updateInterval = 5
        }
        let data = try store.exportJSON()
        let other = SettingsStore(directory: dir())
        try other.importJSON(data)
        #expect(other.settings.general.updateInterval == 5)
    }

    @Test("truncated and non-object JSON is survivable")
    func brokenJSON() {
        #expect(throws: (any Error).self) { try decode(#"{"overlay":"#) }
        #expect(throws: (any Error).self) { try decode("[]") }
        #expect((try? decode("{}")) != nil)
    }

    @Test("every module has a distinct raw value and survives a round trip")
    func moduleRawValues() throws {
        for m in PanelModule.allCases {
            #expect(PanelModule(rawValue: m.rawValue) == m)
        }
        #expect(Set(PanelModule.allCases.map(\.rawValue)).count == PanelModule.allCases.count)
    }
}

/// Serialized, and yielding between cycles.
///
/// Building and tearing down an AppKit window is synchronous main-actor work, and the
/// rest of the package's tests run concurrently with this suite. Held without a break,
/// the main actor starves every other main-actor test — including the ones that assert
/// a settings change is delivered within half a second, which then fail for reasons
/// that have nothing to do with settings.
@MainActor
@Suite("Torture: windows", .serialized)
struct WindowTortureTests {

    private func store() -> SettingsStore {
        let d = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirStatTorture-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return SettingsStore(directory: d)
    }

    @Test("hiding a panel that was never shown, twice, is harmless")
    func redundantHide() {
        let s = store()
        let controller = PanelController(engine: MetricsEngine(settingsStore: s), settings: s)
        controller.hide()
        controller.hide()
        #expect(controller.isVisible == false)
        #expect(controller.activeEventMonitorCount == 0)
    }

    @Test("a disclosure resizes once while keeping the panel's top edge anchored")
    func disclosureResizesFromTopEdge() async throws {
        let s = store()
        let engine = MetricsEngine(settingsStore: s)
        engine.loadFixture(snapshot: SnapshotFixtures.nominal,
                           history: MetricHistory(capacity: 60, sampleInterval: 1))
        let controller = PanelController(engine: engine, settings: s)
        controller.show(anchoredTo: nil, on: NSScreen.main)
        let window = try #require(NSApp.windows.first { $0.isVisible })
        let before = window.frame

        controller.toggleModule(.memory)
        try await Task.sleep(for: .milliseconds(250))

        #expect(window.frame.height > before.height,
                "panel did not grow from \(before.height): \(window.frame.height)")
        #expect(abs(window.frame.maxY - before.maxY) < 1,
                "panel top moved from \(before.maxY) to \(window.frame.maxY)")
        controller.hide()
    }

    @Test("network disclosure ignores a placeholder fit and recovers on reopen")
    func networkDisclosureSurvivesPlaceholder() async throws {
        let s = store()
        let engine = MetricsEngine(settingsStore: s)
        engine.loadFixture(snapshot: SnapshotFixtures.nominal, history: MetricHistory())
        let controller = PanelController(engine: engine, settings: s)
        let existing = Set(NSApplication.shared.windows.map(ObjectIdentifier.init))
        controller.show(anchoredTo: nil, on: NSScreen.main)
        defer { controller.hide() }
        let window = try #require(NSApp.windows.first {
            $0 is PanelWindow && $0.isVisible && !existing.contains(ObjectIdentifier($0))
        })
        let before = window.frame
        let content = try #require(window.contentView)

        // Model the one-point hidden SwiftUI tree during a sizing pass.
        final class Placeholder: NSView {
            override var fittingSize: NSSize { NSSize(width: PanelSettings.width, height: 1) }
        }
        window.contentView = Placeholder(frame: content.frame)
        controller.reanchor(to: nil, on: NSScreen.main)
        #expect(window.frame == before)
        window.contentView = content
        controller.toggleModule(.network)
        try await Task.sleep(for: .milliseconds(500))
        #expect(window.frame.height > before.height, "before \(before), after \(window.frame)")
        #expect(abs(window.frame.maxY - before.maxY) < 1)
        controller.hide()
        try await Task.sleep(for: .milliseconds(200))
        controller.show(anchoredTo: nil, on: NSScreen.main)
        #expect(s.settings.panel.collapsedModules == PanelSettings.defaultCollapsed)
        try await Task.sleep(for: .milliseconds(250))
        #expect(window.frame == before)
    }

    /// Anchors off the bottom, off the side, and on no screen at all. The placement
    /// clamps rather than producing a window nobody can reach.
    ///
    /// This also carries the panel's monitor-leak check, rather than a second test
    /// doing its own show/hide loop. Presenting the panel runs a fade through
    /// `NSAnimationContext`, which pumps CoreAnimation on the main run loop, and a
    /// dedicated loop of those starved the main-actor tests running beside this suite
    /// until they timed out. Five cycles happen here anyway; a monitor that leaks
    /// leaks on the first of them.
    @Test("an impossible anchor still lands the panel on screen")
    func hostileAnchors() async throws {
        let s = store()
        let controller = PanelController(engine: MetricsEngine(settingsStore: s), settings: s)
        let screen = try #require(NSScreen.main)
        let anchors: [NSRect?] = [
            nil,
            NSRect(x: -50_000, y: -50_000, width: 30, height: 22),
            NSRect(x: 50_000, y: 50_000, width: 30, height: 22),
            NSRect(x: screen.frame.midX, y: screen.visibleFrame.minY, width: 30, height: 22),
            NSRect(x: 0, y: 0, width: 0, height: 0),
        ]
        for anchor in anchors {
            controller.show(anchoredTo: anchor, on: nil)
            let frame = try #require(NSApp.windows.first { $0.isVisible }?.frame)
            #expect(frame.width > 0 && frame.height > 0, "degenerate frame for \(String(describing: anchor))")
            #expect(NSScreen.screens.contains { $0.frame.intersects(frame) },
                    "panel landed on no screen for \(String(describing: anchor))")
            controller.hide()
            await Task.yield()
        }
        #expect(controller.activeEventMonitorCount == 0,
                "\(controller.activeEventMonitorCount) monitors survived")
    }

    @Test("quick reopen and switching menu items both start collapsed")
    func freshPanelPresentation() async throws {
        let s = store()
        let controller = PanelController(engine: MetricsEngine(settingsStore: s), settings: s)
        controller.show(anchoredTo: nil, on: NSScreen.main)
        defer { controller.hide() }
        controller.toggleModule(.cpu)
        controller.hide()
        controller.show(anchoredTo: nil, on: NSScreen.main)
        #expect(s.settings.panel.collapsedModules == PanelSettings.defaultCollapsed)
        controller.toggleModule(.memory)
        #expect(!s.settings.panel.collapsedModules.contains(.memory))
        try await Task.sleep(for: .milliseconds(500))
        controller.show(anchoredTo: nil, on: NSScreen.main)
        #expect(s.settings.panel.collapsedModules == PanelSettings.defaultCollapsed)
        #expect(controller.isVisible)
    }

    @Test("sensor rows arriving during disclosure keep the content inside the panel")
    func sensorRowsDuringDisclosure() async throws {
        let s = store()
        let engine = MetricsEngine(settingsStore: s)
        var snapshot = SnapshotFixtures.nominal
        var thermal = try #require(snapshot.thermal.value)
        thermal.sensors = []
        snapshot.thermal = .value(thermal)
        engine.loadFixture(snapshot: snapshot, history: MetricHistory())

        let controller = PanelController(engine: engine, settings: s)
        let existing = Set(NSApplication.shared.windows.map(ObjectIdentifier.init))
        controller.show(anchoredTo: nil, on: NSScreen.main)
        defer { controller.hide() }
        let window = try #require(NSApp.windows.first {
            $0 is PanelWindow && $0.isVisible && !existing.contains(ObjectIdentifier($0))
        })
        controller.toggleModule(.battery)
        try await Task.sleep(for: .milliseconds(500))
        let before = window.frame
        controller.toggleModule(.thermal)
        // Detailed sensors are sampled on demand, after the initial height measurement.
        try await Task.sleep(for: .milliseconds(75))
        engine.loadFixture(snapshot: SnapshotFixtures.nominal, history: MetricHistory())
        try await Task.sleep(for: .milliseconds(500))

        let content = try #require(window.contentView)
        #expect(window.frame.height > before.height)
        #expect(abs(window.frame.maxY - before.maxY) < 1)
        #expect(content.frame == NSRect(origin: .zero, size: window.frame.size))
    }
}

@Suite("Torture: formatting")
struct FormattingTortureTests {

    private static let hostile: [Double] = [
        .nan, .infinity, -.infinity, .greatestFiniteMagnitude, -.greatestFiniteMagnitude,
        .leastNonzeroMagnitude, 0, -0, -1, 1e300, -1e300, 9_007_199_254_740_992,
    ]

    /// Every one of these ends up inside a `String(format:)` or an `Int(_:)`, and
    /// `Int(_:)` traps on values a sensor can genuinely report after a bad read.
    @Test("no hostile double crashes a formatter or produces an empty string")
    func hostileDoubles() {
        let f = MetricFormatter(settings: GeneralSettings())
        for v in Self.hostile {
            let probes: [(String, () -> String)] = [
                ("percent", { f.percent(v) }), ("percentValue", { f.percentValue(v) }),
                ("unclampedPercent", { f.unclampedPercent(v) }),
                ("memory", { f.memory(v) }), ("storage", { f.storage(v) }), ("bytes", { f.bytes(v) }),
                ("networkRate", { f.networkRate(v) }), ("networkRateCompact", { f.networkRate(v, compact: true) }),
                ("diskRate", { f.diskRate(v) }), ("diskRateCompact", { f.diskRate(v, compact: true) }),
                ("temperature", { f.temperature(v) }), ("temperatureValue", { f.temperatureValue(v) }),
                ("duration", { f.duration(v) }), ("uptime", { f.uptime(v) }),
                ("compactUptime", { f.compactUptime(v) }),
                ("rpm", { f.rpm(v) }), ("watts", { f.watts(v) }), ("frequency", { f.frequency(v) }),
                ("fixed", { f.fixed(v, decimals: 2) }), ("byteValue", { f.byteValue(v, unitIndex: 0) }),
            ]
            for (name, probe) in probes {
                let out = probe()
                #expect(!out.isEmpty, "\(name) returned empty for \(v)")
                #expect(out.count < 200, "\(name) returned \(out.count) chars for \(v)")
            }
        }
    }

    @Test("a hostile unit index or decimal count does not trap")
    func hostileIndices() {
        let f = MetricFormatter(settings: GeneralSettings())
        for index in [-1_000, -1, 0, 5, 99, Int.max] {
            #expect(!f.byteValue(1024, unitIndex: index).isEmpty)
            #expect(!f.bytes(Double(1024), forceUnit: index).isEmpty)
        }
        for decimals in [-5, 0, 3, 40] {
            #expect(!f.fixed(1.5, decimals: decimals).isEmpty)
            #expect(!f.percent(0.5, decimals: decimals).isEmpty)
        }
    }

    @Test("UInt64.max bytes formats without overflowing")
    func hugeByteCounts() {
        let f = MetricFormatter(settings: GeneralSettings())
        for v in [UInt64.max, UInt64.max / 2, 0, 1] {
            #expect(!f.memory(v).isEmpty)
            #expect(!f.storage(v).isEmpty)
            #expect(!f.bytes(v).isEmpty)
        }
    }

    @Test("a negative or absurd count still renders")
    func hostileCounts() {
        let f = MetricFormatter(settings: GeneralSettings())
        for v in [Int.min, -1, 0, Int.max] {
            #expect(!f.count(v).isEmpty)
        }
    }

    @Test("nil sensor readings never render as a bare zero")
    func nilReadings() {
        let f = MetricFormatter(settings: GeneralSettings())
        #expect(f.temperature(Double?.none) == MetricFormatter.unavailable)
        #expect(f.rpm(Double?.none) == MetricFormatter.unavailable)
        #expect(f.watts(Double?.none) == MetricFormatter.unavailable)
        #expect(f.frequency(Double?.none) == MetricFormatter.unavailable)
        #expect(f.duration(TimeInterval?.none) == MetricFormatter.unavailable)
    }
}

@MainActor
@Suite("Torture: hostile strings")
struct HostileStringTests {

    private func store() -> SettingsStore {
        let d = FileManager.default.temporaryDirectory
            .appendingPathComponent("AirStatTorture-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return SettingsStore(directory: d)
    }

    /// A process name, a computer name and a Wi-Fi SSID are all attacker- or
    /// user-supplied. None of them is length-limited by the system in any way this app
    /// controls, and both windows are laid out from their content's fitting size.
    private func hostileSnapshot() -> SystemSnapshot {
        // Long enough to be absurd, short enough that laying it out does not hold the
        // main actor away from every test running beside this one.
        let long = String(repeating: "W", count: 600)
        let emoji = String(repeating: "👨‍👩‍👧‍👦🇦🇶", count: 60)
        let rtl = String(repeating: "مرحبا", count: 60)
        var s = SystemSnapshot.empty
        s.processes = .value(ProcessSnapshot(
            processes: [
                ProcessRow(pid: 1, name: long, cpuPercent: 99),
                ProcessRow(pid: 2, name: emoji, cpuPercent: 50),
                ProcessRow(pid: 3, name: rtl, cpuPercent: 25),
                ProcessRow(pid: 4, name: "\u{202E}reversed", cpuPercent: 10),
            ],
            totalProcessCount: 4, totalThreadCount: 8))
        s.system = .value(SystemInfoSnapshot(hostName: long, computerName: emoji,
                                             chipName: rtl, osVersion: long, uptime: 1_000))
        return s
    }

    private func fittingSize(of view: some View) -> NSSize {
        let host = NSHostingView(rootView: view)
        host.sizingOptions = [.intrinsicContentSize]
        host.layoutSubtreeIfNeeded()
        return host.fittingSize
    }

    @Test("a five-thousand-character process name cannot widen the panel")
    func panelWidthHolds() {
        let s = store()
        let engine = MetricsEngine(settingsStore: s)
        engine.loadFixture(snapshot: hostileSnapshot(), history: MetricHistory(capacity: 60, sampleInterval: 1))
        let size = fittingSize(of: PanelRootView(engine: engine, settings: s))
        #expect(abs(size.width - PanelSettings.width) < 0.5, "panel grew to \(size.width)")
        #expect(size.height.isFinite && size.height < 20_000, "panel grew to \(size.height) tall")
    }

}
