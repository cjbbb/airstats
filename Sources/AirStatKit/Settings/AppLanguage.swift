import Foundation
import os

public enum AppLanguage: String, Codable, Sendable, CaseIterable {
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    // Library consumers and the diagnostic probe keep English until the app
    // loads its preferences. Only the live store controls the UI language.
    private static let active = OSAllocatedUnfairLock(initialState: AppLanguage.english)

    public static var current: AppLanguage {
        get { active.withLock { $0 } }
        set { active.withLock { $0 = newValue } }
    }
}

/// Evaluate only the selected interpolation, outside the lock so labels can nest.
public func tr(_ chinese: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String {
    AppLanguage.current == .simplifiedChinese ? chinese() : english()
}
