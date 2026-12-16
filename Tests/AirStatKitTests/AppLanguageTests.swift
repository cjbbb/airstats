import AppKit
import Foundation
import Testing
@testable import AirStatKit
@testable import AirStatUI

struct AppLanguageTests {
    @Test func chineseIsTheDefaultForNewAndExistingUsers() throws {
        #expect(Settings().general.language == .simplifiedChinese)
        for json in [#"{"general":{"updateInterval":2}}"#, #"{"general":{"language":"unknown"}}"#] {
            let decoded = try JSONDecoder().decode(Settings.self, from: Data(json.utf8))
            #expect(decoded.general.language == .simplifiedChinese)
        }
    }

    @Test func englishIsRetainedAcrossLaunches() throws {
        var settings = Settings()
        settings.general.language = .english
        let data = try JSONEncoder().encode(settings)
        let restored = try JSONDecoder().decode(Settings.self, from: data)
        #expect(restored.general.language == .english)
        #expect(restored.menuBar == settings.menuBar)
    }

    @MainActor @Test func fixedColumnsHandlePressureTransitionsAndLayoutChanges() {
        let view = MenuBarContentView(frame: NSRect(x: 0, y: 0, width: 120, height: 22))
        var settings = Settings()
        var snapshot = SnapshotFixtures.nominal
        func render() -> Bool {
            view.update(with: MenuBarRenderModel(snapshot: snapshot, history: MetricHistory(),
                                                 settings: settings, isStale: false))
        }
        #expect(render())
        let width = view.intrinsicContentSize.width
        snapshot.cpu = .value(SnapshotFixtures.cpu(busy: 1))
        #expect(render())
        #expect(view.intrinsicContentSize.width == width)
        #expect(!render())
        settings.menuBar.items.removeLast()
        #expect(render())
        #expect(view.intrinsicContentSize.width < width)
    }
}
