import SwiftUI
import AirStatKit

/// The second-look content of every module.
///
/// Split from `PanelModuleView` so the module shell — header, disclosure, hover,
/// accessibility — stays readable next to eight bodies of metric-specific layout.
extension PanelModuleView {

    @ViewBuilder
    var detail: some View {
        switch module {
        case .cpu:       cpuDetail
        case .memory:    memoryDetail
        case .gpu:       gpuDetail
        case .network:   networkDetail
        case .disk:      diskDetail
        case .battery:   batteryDetail
        case .thermal:   thermalDetail
        case .system:    systemDetail
        }
    }

    /// The history chart under a module's rows, when the module has a series and the
    /// user has not switched the charts off.
    ///
    /// Under the rows rather than over them: the rows are what the module is for, and
    /// the chart is the same headline value the header already shows, spread over
    /// time. `available` lets a module withhold the chart when the series behind it
    /// cannot exist on this machine, a battery chart on a desktop being the case.
    @ViewBuilder
    func history(available: Bool = true) -> some View {
        if available, settings.settings.panel.showsHistoryChart,
           let series = module.historySeries {
            HistoryChart(series,
                         history: engine.history,
                         day: engine.dayHistory,
                         settings: settings.settings.charts,
                         tint: chartTint,
                         band: bandTint,
                         range: $historyRange)

                .padding(.top, Design.Space.s)
        }
    }

    /// Detail when the module is open, and the reason when the metric is unavailable.
    ///
    /// A failure is shown whether or not the module is collapsed: for a module that
    /// has no value, the explanation *is* the summary, and hiding it would leave a
    /// header with a blank space where the number belongs.
    @ViewBuilder
    private func section<V: Sendable & Equatable, C: View>(
        _ state: MetricState<V>,
        @ViewBuilder content: @escaping (V) -> C
    ) -> some View {
        if isExpanded {
            // The transition lives here, on the view that is actually inserted and
            // removed. On the container in `PanelModuleView` it applied to nothing.
            MetricContent(state) { content($0) }
                .transition(.disclosure)
        } else if let failure = state.failure {
            UnavailableNote(failure)
        }
    }

    private var cpuDetail: some View {
        section(engine.cpu) { _ in
            VStack(alignment: .leading, spacing: 0) {
                processList
                history()
            }
        }
    }

    // MARK: Memory

    private var memoryDetail: some View {
        section(engine.memory) { memory in
            let segments = Self.readableSegments(CompositionSegment.memory(memory))
            VStack(alignment: .leading, spacing: Design.Space.xs) {
                StackedCompositionBar(segments, format: .memoryBytes,
                                      title: tr("内存构成", "Memory composition"),
                                      barHeight: Design.Space.s, showsLegend: false)
                PanelSegmentLegend(segments: segments, format: .memoryBytes)
                PanelBarRow(label: tr("压力", "Pressure"),
                            value: "\(memory.memoryPressure.label) · \(formatter.percent(memory.pressureFraction))",
                            fraction: memory.pressureFraction,
                            tint: PanelModuleView.barTint)
                PanelDetailGrid(entries: [
                    PanelDetailEntry(tr("交换空间", "Swap"), formatter.memory(memory.swapUsedBytes)),
                    PanelDetailEntry(tr("总计", "Total"), formatter.memory(memory.totalBytes)),
                ])
                processList.padding(.top, Design.Space.xs)
                history()
            }
        }
    }

    /// Composition shades, re-tinted so every segment can actually be read.
    ///
    /// Measured against a light panel: `systemGreen` itself is 1.97:1, so the metric
    /// hue cannot carry a segment no matter how the segments are ordered, and
    /// `ChartPalette.composition` ramps down to 28% opacity, which is fainter still.
    /// Apple's system hues are all in that range in light mode, so "use distinct hues"
    /// cannot meet a 3:1 bar either. Four compressed steps of the label colour can:
    /// they land at 13.7, 8.9, 5.8 and 3.9:1, roughly 30 RGB apart from each other, and
    /// the palest still reads against the track.
    private static let compositionShades: [Double] = [1.0, 0.85, 0.70, 0.55]

    private static func readableSegments(_ segments: [CompositionSegment]) -> [CompositionSegment] {
        var index = 0
        return segments.map { segment in
            guard !segment.isRemainder else { return segment }
            defer { index += 1 }
            let shade = compositionShades[min(index, compositionShades.count - 1)]
            return CompositionSegment(id: segment.id, label: segment.label,
                                      shortLabel: segment.shortLabel,
                                      value: segment.value,
                                      tint: Design.Palette.primaryText.opacity(shade),
                                      isRemainder: false)
        }
    }

    private var gpuDetail: some View {
        section(engine.gpu) { _ in
            VStack(alignment: .leading, spacing: 0) {
                processList
                history()
            }
        }
    }

    // MARK: Network

    private var networkDetail: some View {
        section(engine.network) { network in
            VStack(alignment: .leading, spacing: Design.Space.xs) {
                PanelDetailGrid(entries: networkEntries(network))
                if let publicIP = publicIPValue(network.publicIP) {
                    // Full width rather than a grid cell, the way the battery's adapter
                    // row is: a grid cell is half of 340pt and truncated "203.0.113…"
                    // after the label, and an IPv6 answer is three times longer again.
                    ReadoutRow(tr("公网 IP", "Public IP"), publicIP)
                }
                if let wifi = network.wifi, let quality = wifi.signalQuality {
                    // The network's name labels its own signal bar; a row that said
                    // "Signal" and a row that said "Network" would be two lines
                    // saying one thing.
                    PanelBarRow(label: wifi.ssid ?? tr("信号", "Signal"), value: signalValue(wifi),
                                fraction: quality, tint: tint)
                }
                history()
            }
        }
    }

    private func networkEntries(_ network: NetworkSnapshot) -> [PanelDetailEntry] {
        var entries = [
            PanelDetailEntry(tr("上传", "Upload"), formatter.networkRate(network.uploadBytesPerSecond)),
        ]
        if let ip = network.localIPv4 {
            entries.append(PanelDetailEntry(tr("本地 IP", "Local IP"), ip))
        } else if let name = network.primaryInterfaceName {
            entries.append(PanelDetailEntry(tr("接口", "Interface"), name))
        }
        return entries
    }

    /// What the public IP row says, or nil when there should be no row at all.
    ///
    /// The fetcher reports `.unsupported` while the toggle is off, and that is the one
    /// state with no row: a permanently empty field would read as a lookup that keeps
    /// failing rather than a feature nobody asked for. The fetcher's failure text is a
    /// sentence and this line holds a value, so the row says only which of the three
    /// things is true: an address, a lookup in flight, or one that did not answer.
    private func publicIPValue(_ state: MetricState<String>) -> String? {
        switch state {
        case .value(let address): return address
        case .failure(.unsupported): return nil
        case .failure(.pending): return tr("查询中…", "Looking up…")
        case .failure: return MetricFormatter.unavailable
        }
    }

    /// Signal strength with the negotiated rate beside it: the two together are what
    /// answer "is my Wi-Fi the problem", and neither is worth a row of its own.
    private func signalValue(_ wifi: WiFiInfo) -> String {
        var text = wifi.rssi.map { "\($0) dBm" } ?? MetricFormatter.unavailable
        if let rate = wifi.transmitRateMbps {
            text += " · \(formatter.fixed(rate, decimals: 0)) Mbps"
        }
        return text
    }

    // MARK: Disk

    private var diskDetail: some View {
        section(engine.disk) { disk in
            VStack(alignment: .leading, spacing: Design.Space.xs) {
                ForEach(disk.volumes) { volume in
                    volumeRow(volume)
                }
                PanelDetailGrid(entries: [
                    PanelDetailEntry(tr("读取", "Read"), formatter.diskRate(disk.readBytesPerSecond)),
                    PanelDetailEntry(tr("写入", "Write"), formatter.diskRate(disk.writeBytesPerSecond)),
                ])
                history()
            }
        }
    }

    /// Every figure in this module is derived from `availableBytes`, including the
    /// headline.
    ///
    /// Mixing bases is what made the old row unreconcilable: the headline said
    /// "185 GB free" from `availableBytes` while the row said "71% of 494 GB" from
    /// `freeBytes`, and 29% of 494 is 143, not 185. The two differ by purgeable space,
    /// which macOS counts as available and the filesystem counts as used. Following
    /// Finder and reporting one of them everywhere means free + used = total, on screen,
    /// with no footnote.
    private func volumeRow(_ volume: VolumeInfo) -> some View {
        let total = Double(volume.totalBytes)
        let remaining = total > 0 ? Double(volume.availableBytes) / total : 0
        let occupied = volume.totalBytes > volume.availableBytes
            ? volume.totalBytes - volume.availableBytes : 0
        return VStack(alignment: .leading, spacing: Design.Space.xs) {
            HStack(spacing: Design.Space.xs) {
                Text(volume.name)
                    .font(Design.Text.label)
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if volume.isEjectable {
                    Image(systemName: "eject.fill")
                        .font(Design.Text.micro)
                        .foregroundStyle(Design.Palette.tertiaryText)
                }
                Spacer(minLength: Design.Space.m)
                Text(tr("\(formatter.storage(occupied)) / \(formatter.storage(volume.totalBytes))", "\(formatter.storage(occupied)) of \(formatter.storage(volume.totalBytes))"))
                    .font(Design.Text.caption.monospacedDigit())
                    .foregroundStyle(Design.Palette.secondaryText)
                    .lineLimit(1)
            }
            CapacityBar(fraction: 1 - remaining, tint: PanelModuleView.barTint)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Battery

    private var batteryDetail: some View {
        section(engine.power) { power in
            VStack(alignment: .leading, spacing: Design.Space.xs) {
                if power.hasBattery, let percentage = power.percentage {
                    CapacityBar(fraction: percentage / 100, tint: PanelModuleView.barTint)
                }
                if let adapter = adapterSummary(power) {
                    ReadoutRow(tr("电源适配器", "Adapter"), adapter)
                }
                let entries = powerEntries(power)
                if !entries.isEmpty { PanelDetailGrid(entries: entries) }
                ForEach(power.accessories) { accessory in
                    accessoryRow(accessory)
                }
                history(available: power.hasBattery && power.percentage != nil)
            }
        }
    }

    /// Laid out like a disk volume, name over its bar, rather than as a bar row:
    /// a bar row keeps 58 points for the label, and "AirPods Pro" with three part
    /// figures beside it needs the whole width.
    private func accessoryRow(_ accessory: AccessoryBattery) -> some View {
        VStack(alignment: .leading, spacing: Design.Space.xs) {
            HStack(spacing: Design.Space.xs) {
                Text(accessory.name)
                    .font(Design.Text.label)
                    .foregroundStyle(Design.Palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: Design.Space.m)
                Text(accessoryValue(accessory))
                    .font(Design.Text.caption.monospacedDigit())
                    .foregroundStyle(Design.Palette.secondaryText)
                    .lineLimit(1)
            }
            CapacityBar(fraction: accessory.percent / 100, tint: PanelModuleView.barTint)
        }
        .accessibilityElement(children: .combine)
    }

    /// "64%", or for earbuds each part in turn, "L 64%  R 71%  Case 90%", with
    /// "charging" after whatever is on power. The parts are what the user needs to
    /// know, since one flat bud is the one that gets swapped into the case.
    private func accessoryValue(_ accessory: AccessoryBattery) -> String {

        guard !accessory.parts.isEmpty else {
            let charge = formatter.percentValue(accessory.percent)
            return accessory.isCharging ? tr("\(charge) · 充电中", "\(charge) · charging") : charge
        }
        return accessory.parts.map { part in
            let label: String
            switch part.name.lowercased() {
            case "left": label = tr("左", "L")
            case "right": label = tr("右", "R")
            case "case": label = tr("充电盒", part.name)
            default: label = part.name
            }
            let charge = formatter.percentValue(part.percent)
            return part.isCharging ? "\(label) \(charge)⚡︎" : "\(label) \(charge)"
        }.joined(separator: "  ")
    }

    private func adapterSummary(_ power: PowerSnapshot) -> String? {

        if let name = power.adapterName { return name }
        if let watts = power.adapterWatts { return formatter.count(watts) + " W" }
        return nil
    }

    /// Only what the platform actually reported. A battery that does not publish a
    /// cycle count gets no cycle row, rather than a zero. A machine with no battery
    /// has nothing to say here that the header and the adapter row have not said.
    private func powerEntries(_ power: PowerSnapshot) -> [PanelDetailEntry] {
        guard power.hasBattery else { return [] }
        var entries: [PanelDetailEntry] = []
        if power.isCharging, let toFull = power.timeToFull {
            entries.append(PanelDetailEntry(tr("距充满", "Full in"), formatter.duration(toFull)))
        } else if let toEmpty = power.timeToEmpty {
            entries.append(PanelDetailEntry(tr("剩余时间", "Time left"), formatter.duration(toEmpty)))
        } else if power.isFullyCharged {
            entries.append(PanelDetailEntry(tr("状态", "State"), tr("已充满", "Charged")))
        }
        if let health = power.healthPercent {
            entries.append(PanelDetailEntry(tr("健康度", "Health"), formatter.percentValue(health)))
        }
        if let cycles = power.cycleCount {
            entries.append(PanelDetailEntry(tr("循环次数", "Cycles"), formatter.count(cycles)))
        }
        if let condition = power.condition {
            entries.append(PanelDetailEntry(tr("电池状况", "Condition"), batteryCondition(condition)))
        }
        if power.isLowPowerMode {
            entries.append(PanelDetailEntry(tr("低电量模式", "Low Power"), tr("已开启", "On")))
        }
        return entries
    }

    private func batteryCondition(_ condition: String) -> String {
        switch condition {
        case "Normal", "Good": return tr("正常", condition)
        case "Service Recommended", "Check Battery": return tr("建议维修", condition)
        case "Replace Soon": return tr("建议尽快更换", condition)
        case "Replace Now": return tr("建议立即更换", condition)
        default: return condition
        }
    }

    // MARK: Thermal

    private var thermalDetail: some View {
        section(engine.thermal) { thermal in
            VStack(alignment: .leading, spacing: Design.Space.xs) {
                PanelDetailGrid(entries: thermalEntries(thermal))
                if let reason = thermal.sensorsUnavailableReason {
                    UnavailableNote(.unsupported(reason))
                }
                history(available: thermal.cpuCelsius != nil)
            }
        }
    }

    private func thermalEntries(_ thermal: ThermalSnapshot) -> [PanelDetailEntry] {
        var entries = [PanelDetailEntry(tr("压力", "Pressure"), thermal.pressure.label)]
        if let gpu = thermal.gpuCelsius {
            entries.append(PanelDetailEntry("GPU", formatter.temperature(gpu)))
        }
        let groups: [(SensorCategory, String)] = [
            (.memory, tr("内存", "Memory")), (.storage, tr("存储", "Storage")),
            (.battery, tr("电池", "Battery")), (.ambient, tr("机身", "Enclosure")),
            (.power, tr("电源", "Power"))
        ]
        for (category, label) in groups {
            let values = thermal.sensors.filter { $0.category == category }.map(\.celsius)
            if !values.isEmpty {
                entries.append(PanelDetailEntry(label, formatter.temperature(values.reduce(0, +) / Double(values.count))))
            } else if category == .battery, let battery = engine.power.value?.temperatureCelsius {
                entries.append(PanelDetailEntry(label, formatter.temperature(battery)))
            }
        }
        if let peak = thermal.sensors.filter({ $0.category == .cpu }).map(\.celsius).max() {
            entries.append(PanelDetailEntry(tr("CPU 最高", "CPU peak"), formatter.temperature(peak)))
        }
        // Fans are read out rather than gauged: a stopped fan is a normal state on a
        // Mac that is not working hard, and an empty dial next to a healthy machine
        // reads as a broken sensor. "0 RPM" cannot be misread.
        for fan in thermal.fans {
            entries.append(PanelDetailEntry(tr("风扇 \(fan.id + 1)", fan.name), formatter.rpm(fan.currentRPM)))
        }
        return entries
    }

    // MARK: Processes

    private var processList: some View {
        MetricContent(engine.processes) { snapshot in
            let rows = snapshot.topRows(for: module)
            VStack(alignment: .leading, spacing: 0) {
                if let selected = selectedProcess {
                    Text("\(selected.name) · PID \(selected.pid)").font(Design.Text.body).lineLimit(1)
                    HStack {
                        Button(tr("取消", "Cancel")) { selectedProcess = nil }
                        Spacer()
                        Button(tr("结束", "End")) { end(selected, force: false) }
                        Button(tr("强制结束", "Force Quit"), role: .destructive) { end(selected, force: true) }
                    }
                    .controlSize(.small).padding(.top, Design.Space.xs)
                } else {
                    if let processError {
                        Text(processError).font(Design.Text.caption).foregroundStyle(.red)
                    }
                    if rows.isEmpty {
                        Text(module == .gpu && !snapshot.gpuAvailable
                             ? tr("无法读取 GPU 进程用量", "GPU process usage unavailable")
                             : tr("暂无活跃进程", "No active processes"))
                            .font(Design.Text.label).foregroundStyle(Design.Palette.secondaryText)
                    }
                    ForEach(rows) { process in
                        processRow(process, value: processValue(process))
                    }
                }
            }
            .onDisappear { selectedProcess = nil; processError = nil }
        }
    }

    private func end(_ process: ProcessRow, force: Bool) {
        processError = process.terminate(force: force) ? nil :
            tr("无法结束该进程，可能已退出或权限不足", "Process exited or permission denied")
        selectedProcess = nil
    }

    private func processValue(_ process: ProcessRow) -> String {
        switch module {
        case .memory: return formatter.memory(process.memoryBytes)
        case .gpu: return formatter.unclampedPercent(process.gpuPercent ?? 0)
        default: return formatter.unclampedPercent(process.cpuPercent)
        }
    }

    private func processRow(_ process: ProcessRow, value: String) -> some View {
        HStack(spacing: Design.Space.s) {
            Button {
                processError = nil
                selectedProcess = process
            } label: {
                Image(systemName: "xmark").font(Design.Text.micro.weight(.semibold))
                    .frame(width: 20, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Design.Palette.secondaryText)
            .help(tr("结束", "End") + " \(process.name) (\(process.pid))")
            .disabled(!process.canTerminate)
            processIcon(process)
            Text(process.name)
                .font(Design.Text.body)
                .foregroundStyle(Design.Palette.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Design.Space.m)
            Text(value)
                .font(Design.Text.value)
                .foregroundStyle(Design.Palette.primaryText)
                .lineLimit(1)
                .frame(width: PanelModuleView.processValueWidth, alignment: .trailing)
        }
        .accessibilityElement(children: .contain)
    }

    /// A real icon for anything with a bundle, a symbol for everything else.
    ///
    /// Not `NSWorkspace.icon(for: .unixExecutable)`, which is what Activity Monitor
    /// uses: that icon is a black tile with "exec" written on it in small green type,
    /// and at the 12pt this row can afford the type disappears and it renders as a
    /// solid block. A symbol stays a symbol at any size.
    @ViewBuilder
    private func processIcon(_ process: ProcessRow) -> some View {
        switch PanelAppIcon.icon(for: process) {
        case .bundle(let image):
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: Design.Space.l, height: Design.Space.l)
        case .executable:
            Image(systemName: "gearshape.fill")
                .font(Design.Text.caption)
                .foregroundStyle(Design.Palette.secondaryText)
                .frame(width: Design.Space.l, height: Design.Space.l)
        }
    }

    // MARK: System

    private var systemDetail: some View {
        section(engine.system) { system in
            VStack(alignment: .leading, spacing: Design.Space.xxs) {
                ReadoutRow(tr("机型", "Model"), system.modelName)
                PanelDetailGrid(entries: [
                    PanelDetailEntry(tr("芯片", "Chip"), system.chipName),
                    PanelDetailEntry(system.osName, system.osVersion),
                ])
            }
        }
    }

}
