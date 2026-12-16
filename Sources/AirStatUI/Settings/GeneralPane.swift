import SwiftUI
import AppKit
import AirStatKit

struct GeneralPane: View {
    let settings: SettingsStore

    /// `LoginItem.synchronize` reports a real failure — a missing bundle, a
    /// revoked approval — and the toggle is worthless if that is swallowed.
    @State private var loginItemError: String?

    var body: some View {
        Form {
            Section {
                Picker(tr("语言", "Language"), selection: settings.binding(\.general.language)) {
                    Text("简体中文").tag(AppLanguage.simplifiedChinese)
                    Text("English").tag(AppLanguage.english)
                }
            }

            Section {
                Toggle(tr("登录时打开 AirStats", "Open AirStats at login"),
                       isOn: settings.binding(\.general.launchAtLogin, onChange: applyLoginItem))
                if let loginItemError {
                    SettingsCaution(loginItemError)
                }
                Toggle(tr("在程序坞显示图标", "Show icon in the Dock"),
                       isOn: settings.binding(\.general.showsDockIcon, onChange: applyDockIcon))
            } header: {
                Text(tr("启动", "Startup"))
            }

            Section {
                Picker(tr("刷新间隔", "Update interval"), selection: settings.binding(\.general.updateInterval)) {
                    ForEach(GeneralSettings.allowedIntervals, id: \.self) { interval in
                        Text(SettingsLabels.interval(interval)).tag(interval)
                    }
                }
                Toggle(tr("隐藏菜单栏项目时降低刷新频率", "Slow down when the menu bar is hidden"),
                       isOn: settings.binding(\.general.throttlesWhenOccluded))
                Toggle(tr("低电量模式下暂停采样", "Pause sampling on Low Power Mode"),
                       isOn: settings.binding(\.general.pausesOnLowPower))
            } header: {
                Text(tr("采样", "Sampling"))
            }

            Section {
                Picker(tr("温度", "Temperature"), selection: settings.binding(\.general.temperatureUnit)) {
                    ForEach(TemperatureUnit.allCases, id: \.self) { unit in
                        Text(unit.label).tag(unit)
                    }
                }
                Picker(tr("网络速率", "Network rate"), selection: settings.binding(\.general.networkRateUnit)) {
                    ForEach(NetworkRateUnit.allCases, id: \.self) { unit in
                        Text(unit.label).tag(unit)
                    }
                }
                Picker(tr("存储容量", "Storage sizes"), selection: settings.binding(\.general.byteUnitStyle)) {
                    ForEach(ByteUnitStyle.allCases, id: \.self) { style in
                        Text(style.label).tag(style)
                    }
                }
                Toggle(tr("显示百分号", "Show the percent sign"), isOn: settings.binding(\.general.showsPercentSign))
            } header: {
                Text(tr("单位", "Units"))
            }

            Section {
                Toggle(tr("查询我的公网 IP 地址", "Look up my public IP address"),
                       isOn: settings.binding(\.general.fetchesPublicIP))
            } header: {
                Text(tr("隐私", "Privacy"))
            } footer: {
                SettingsFootnote(tr("关闭后仅显示本地地址，", "Left off, the Network module shows your local ")
                                 + tr("AirStats 不会访问外部网络。", "addresses only and AirStats contacts nothing."))
            }
        }
        .settingsFormStyle()
    }

    // MARK: Side effects

    /// Process-level state rather than a stored preference, so the store's value alone
    /// would change nothing until the next launch.
    private func applyDockIcon(_ shows: Bool) {
        NSApp.setActivationPolicy(shows ? .regular : .accessory)
        // Switching policy drops key window status; take it back so the settings
        // window the user is standing in does not slide behind everything.
        NSApp.activate(ignoringOtherApps: true)
    }

    private func applyLoginItem(_ enabled: Bool) {
        if let error = LoginItem.synchronize(enabled: enabled) {
            loginItemError = tr("macOS 无法更改登录项，\(error.localizedDescription)", "macOS refused to \(enabled ? "register" : "remove") the login item: \(error.localizedDescription)")
            // The stored preference must not claim something the system rejected.
            settings.update { $0.general.launchAtLogin = LoginItem.isEnabled }
        } else {
            loginItemError = nil
        }
    }
}
