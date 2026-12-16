import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AirStatKit

struct AboutPane: View {
    let settings: SettingsStore
    let engine: MetricsEngine?

    @State private var transferResult: String?
    @State private var transferFailed = false
    @State private var isConfirmingFullReset = false

    /// Live identity when the app is running; the render harness has no engine, so
    /// it shows the same fixture machine every other rendered surface shows.
    private var systemState: MetricState<SystemInfoSnapshot> {
        engine?.system ?? .value(SnapshotFixtures.system())
    }

    private var formatter: MetricFormatter {
        MetricFormatter(settings: settings.settings.general)
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: Design.Space.xl) {
                    LogoMark(size: 52)
                        .foregroundStyle(Design.Palette.primaryText)
                    VStack(alignment: .leading, spacing: Design.Space.xxs) {
                        Text("AirStats").font(.title2.weight(.medium))
                        Text(versionText).foregroundStyle(Design.Palette.secondaryText)
                    }
                    Spacer()
                }
                .padding(.vertical, Design.Space.xs)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("AirStats, \(versionText)")
                Link(tr("GitHub 发布页", "GitHub Releases"), destination: URL(string: "https://github.com/cjbbb/airstats/releases")!)
            }

            Section {
                MetricContent(systemState) { system in
                    Group {
                        LabeledContent(tr("电脑名称", "Computer"), value: system.computerName)
                        LabeledContent(tr("机型", "Model"), value: system.modelName)
                        LabeledContent(tr("芯片", "Chip"), value: system.chipName)
                        LabeledContent(tr("核心", "Cores"), value: coreText(system))
                        LabeledContent(tr("内存", "Memory"), value: formatter.memory(system.totalMemoryBytes))
                        LabeledContent(tr("系统", "System"), value: "\(system.osName) \(system.osVersion) (\(system.osBuild))")
                        LabeledContent(tr("运行时间", "Uptime"), value: formatter.compactUptime(system.uptime))
                    }
                }
            } header: {
                Text(tr("这台 Mac", "This Mac"))
            }

            Section {
                HStack(spacing: Design.Space.l) {
                    Button(tr("导出…", "Export…")) { export() }
                        .accessibilityHint(tr("将设置保存为 JSON 文件", "Writes your settings to a JSON file"))
                    Button(tr("导入…", "Import…")) { importSettings() }
                        .accessibilityHint(tr("用 JSON 文件中的设置替换现有设置", "Replaces your settings from a JSON file"))
                    Spacer()
                }
                if let transferResult {
                    if transferFailed {
                        SettingsCaution(transferResult)
                    } else {
                        SettingsFootnote(transferResult)
                    }
                }
                LabeledContent(tr("位置", "Location"), value: settings.settingsFileURL.path)
                    .font(.callout)
                    .foregroundStyle(Design.Palette.secondaryText)
                    .textSelection(.enabled)
                Button(tr("在访达中显示", "Show in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([settings.settingsFileURL])
                }
            } header: {
                Text(tr("设置文件", "Settings File"))
            }

            // One section's defaults are restored from the bar under that section's
            // own pane, where the user can see what is about to change. This is the
            // only reset that reaches settings you are not looking at, so it is the
            // only one that belongs here.
            Section {
                Button(tr("重置所有设置…", "Restore All Settings…"), role: .destructive) { isConfirmingFullReset = true }
                    .confirmationDialog(tr("将所有设置恢复为默认值？", "Restore every setting to its defaults?"),
                                        isPresented: $isConfirmingFullReset) {
                        Button(tr("重置所有设置", "Restore All Settings"), role: .destructive) {
                            settings.resetToDefaults()
                        }
                        Button(tr("取消", "Cancel"), role: .cancel) {}
                    } message: {
                        Text(tr("菜单栏、颜色、通知规则和快捷键都将恢复为初始设置。", "Your menu bar readouts, colours, notification rules and shortcuts all go back to how AirStats shipped."))
                    }
            } header: {
                Text(tr("重置", "Reset"))
            } footer: {
                if let diagnostic = settings.loadDiagnostic {
                    SettingsCaution(diagnostic)
                }
            }
        }
        .settingsFormStyle()
    }

    private var versionText: String {
        guard let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else {
            // Running the bare SwiftPM binary rather than the assembled .app.
            return tr("开发版", "Development build")
        }
        return tr("版本 \(short)", "Version \(short)")
    }

    private func coreText(_ system: SystemInfoSnapshot) -> String {
        var text = "\(system.logicalCores)"
        if system.performanceCores > 0 || system.efficiencyCores > 0 {
            text += tr("（\(system.performanceCores) 个性能核，\(system.efficiencyCores) 个能效核）", " (\(system.performanceCores) performance, \(system.efficiencyCores) efficiency)")
        }
        if let gpu = system.gpuCoreCount {
            text += tr(" · \(gpu) 核 GPU", " · \(gpu) GPU")
        }
        return text
    }

    // MARK: Import / export

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = tr("AirStats 设置.json", "AirStats Settings.json")
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try settings.exportJSON().write(to: url, options: .atomic)
            transferFailed = false
            transferResult = tr("已导出到 \(url.lastPathComponent)。", "Exported to \(url.lastPathComponent).")
        } catch {
            transferFailed = true
            transferResult = tr("导出失败，\(error.localizedDescription)", "Could not export: \(error.localizedDescription)")
        }
    }

    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try settings.importJSON(Data(contentsOf: url))
            transferFailed = false
            transferResult = tr("已从 \(url.lastPathComponent) 导入。", "Imported from \(url.lastPathComponent).")
        } catch {
            transferFailed = true
            transferResult = tr("无法读取 \(url.lastPathComponent)，原有设置未更改。", "\(url.lastPathComponent) is not a settings file AirStats can read. Your settings are unchanged.")
        }
    }
}
