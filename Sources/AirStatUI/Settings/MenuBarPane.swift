import SwiftUI
import AppKit
import AirStatKit

struct MenuBarPane: View {
    let settings: SettingsStore
    let engine: MetricsEngine?

    @State private var dropTarget: MenuBarItemConfig.ID?

    private var items: [MenuBarItemConfig] { settings.settings.menuBar.items }
    private var isVisible: Bool { settings.settings.menuBar.isVisible }

    private var availability: MetricAvailability {
        MetricAvailability(snapshot: SettingsPreview.snapshot(engine))
    }

    var body: some View {
        Form {
            Section {
                Toggle(tr("在菜单栏显示", "Show in the menu bar"), isOn: settings.binding(\.menuBar.isVisible))
            }

            Section {
                MenuBarPreviewStrip(model: previewModel, isEmpty: previewModel.items.isEmpty)
                    .listRowInsets(EdgeInsets())
            } header: {
                Text(tr("预览", "Preview"))
            }

            Section {
                readoutList
                readoutListControls
                Toggle(tr("按负载为 CPU、GPU、内存和功率着色", "Colour CPU, GPU, memory and power by load"),
                       isOn: settings.binding(\.menuBar.usesLoadColors))
                    .help(tr("CPU 和 GPU 达到 60% 时变黄，达到 85% 时变红。功率达到 10 W 时变黄，达到 20 W 时变红。内存颜色跟随 macOS 内存压力。", "CPU and GPU turn yellow at 60% and red at 85%. Power turns yellow at 10 W and red at 20 W. Memory follows macOS pressure."))
            } header: {
                Text(tr("显示项目", "Readouts"))
            }
            .disabled(!isVisible)

            Section {
                Toggle(tr("合并为一个菜单栏项目", "Combine into one menu bar item"),
                       isOn: settings.binding(\.menuBar.usesCombinedItem))
            } header: {
                Text(tr("布局", "Layout"))
            } footer: {
                Text(tr("合并后各项保持固定顺序。", "One item keeps the readouts together and in order. Separate items ")
                     + tr("分开显示时可以单独拖动排序，", "can be rearranged among your other menu bar icons, and macOS ")
                     + tr("空间不足时 macOS 会逐个隐藏。", "hides them one at a time when the bar runs out of room."))
                .font(.callout)
                .foregroundStyle(Design.Palette.secondaryText)
            }
            .disabled(!isVisible)

        }
        .settingsFormStyle()
    }

    // MARK: Readout list

    private var readoutList: some View {
        SettingsListBox {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                SettingsListRow(isFirst: index == 0,
                                isDropTarget: item.id == dropTarget) {
                    readoutRow(item, index: index)
                }
                .draggable(item.id.uuidString) {
                    Text(item.metric.label).padding(Design.Space.xs)
                }
                .dropDestination(for: String.self) { payload, _ in
                    dropTarget = nil
                    guard let dragged = payload.first else { return false }
                    return move(idString: dragged, to: index)
                } isTargeted: { targeted in
                    dropTarget = targeted ? item.id : (dropTarget == item.id ? nil : dropTarget)
                }
            }
        }
        .accessibilityLabel(tr("菜单栏项目", "Menu bar readouts"))
    }

    /// Everything a readout has, on the readout's own row.
    ///
    /// The metric and style used to live in an "Editing …" section below the list,
    /// reached by selecting a row. That put the control you wanted somewhere other
    /// than the thing you wanted to change — and once the list ran past four readouts
    /// the section fell below the fold, so clicking a row appeared to do nothing at
    /// all. The style also sat in the row already, right-aligned exactly where a popup
    /// menu's value sits, as text that did not respond to a click.
    private func readoutRow(_ item: MenuBarItemConfig, index: Int) -> some View {
        HStack(spacing: Design.Space.m) {
            Toggle("", isOn: enabledBinding(for: item))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(isLastEnabled(item))
                .help(isLastEnabled(item)
                      ? tr("请至少保留一项，以便点击打开面板。", "At least one readout must stay visible so the menu bar item remains clickable.")
                      : tr("在菜单栏显示\(item.metric.label)", "Show \(item.metric.label) in the menu bar"))
                .accessibilityLabel(tr("显示\(item.metric.label)", "Show \(item.metric.label)"))

            RowMenu(title: item.metric.label,
                    width: Self.metricColumn,
                    label: tr("\(item.metric.label)指标", "\(item.metric.label) metric")) {
                Picker(tr("指标", "Metric"), selection: metricBinding(for: item)) {
                    ForEach(MenuBarMetric.allCases, id: \.self) { metric in
                        Text(metric.label).tag(metric)
                    }
                }
                .pickerStyle(.inline)
            }

            Spacer(minLength: Design.Space.s)

            // The badge stands in for the style control rather than joining it: a
            // readout this Mac cannot serve has no style worth choosing, and the two
            // together do not fit the row.
            if let reason = availability.note(for: item.metric) {
                UnavailableBadge(reason: reason)
            } else {
                styleMenu(item)
            }

            ReorderControls(canMoveUp: index > 0,
                            canMoveDown: index < items.count - 1,
                            itemLabel: item.metric.label) { offset in
                move(item, by: offset)
            }

            // Deleting belongs on the row it deletes. As a button under the list it
            // acted on "the selected readout", and the only thing naming that readout
            // was a tint on one row — a destructive control whose target you had to
            // infer.
            RowIconButton(systemName: "trash",
                          help: items.count <= 1
                              ? tr("请至少保留一项。", "The last readout cannot be removed.")
                              : tr("从菜单栏移除\(item.metric.label)", "Remove \(item.metric.label) from the menu bar"),
                          label: tr("移除\(item.metric.label)", "Remove \(item.metric.label)")) {
                remove(item)
            }
            .disabled(items.count <= 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.metric.label)
        .accessibilityValue(tr("\(item.isEnabled ? "显示" : "隐藏")，\(item.style.label)样式", "\(item.isEnabled ? "Shown" : "Hidden"), \(item.style.label) style"))
    }

    /// The style popup, carrying the caption toggle with it.
    ///
    /// The caption is a property of the style — only three of the five can show one —
    /// so it belongs behind the same control rather than as a second checkbox
    /// competing with the one that means "shown".
    private func styleMenu(_ item: MenuBarItemConfig) -> some View {
        RowMenu(title: item.style.label,
                label: tr("\(item.metric.label)显示样式", "\(item.metric.label) display style")) {
            Picker(tr("显示方式", "Display as"), selection: styleBinding(for: item)) {
                ForEach(item.metric.supportedStyles, id: \.self) { style in
                    Text(style.label).tag(style)
                }
            }
            .pickerStyle(.inline)

            if item.style.supportsCaption {
                Divider()
                Toggle(captionToggleTitle(for: item), isOn: captionBinding(for: item))
            }
        }
    }

    /// Wide enough for "Battery Time Remaining", the longest metric name. The style
    /// beside it needs no column: it is the last thing in the row and sits against the
    /// trailing edge, where a fixed box would only add a gap.
    private static let metricColumn: CGFloat = 175

    private var readoutListControls: some View {
        HStack(spacing: Design.Space.m) {
            Menu {
                ForEach(MenuBarMetric.allCases, id: \.self) { metric in
                    Button {
                        add(metric)
                    } label: {
                        // Still selectable: a settings file travels between Macs, and
                        // a readout this machine cannot serve may work on the next.
                        Text(availability.note(for: metric) == nil
                             ? metric.label
                             : tr("\(metric.label)（当前不可用）", "\(metric.label) (unavailable here)"))
                    }
                }
            } label: {
                Label(tr("添加项目", "Add Readout"), systemImage: "plus")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(tr("添加显示项目", "Add a readout"))

            Spacer()
        }
    }

    /// The label the menu bar would draw for this readout, quoted back so the toggle
    /// says what it will actually put on screen, and where: a bar stacks its caption
    /// beside it, the rest put it above the number.
    private func captionToggleTitle(for item: MenuBarItemConfig) -> String {
        if item.style == .bar {
            let label = MenuBarRenderModel.sideCaptionText(for: item.metric) ?? item.metric.label
            return tr("在条形图旁显示“\(label)”", "Show \"\(label)\" beside the bar")
        }
        let label = MenuBarRenderModel.captionText(for: item.metric) ?? item.metric.label
        return tr("在数值上方显示“\(label)”", "Show \"\(label)\" above the value")
    }

    // MARK: Model access

    /// Bindings carry the item's id rather than its position, so a rename or reorder
    /// cannot silently write to whichever readout now sits at that index.
    ///
    /// The getters answer from the captured item instead of going back to the array.
    /// SwiftUI reads a `Picker`'s selection during the same update pass that replaces
    /// the list, before the pane's body has had a chance to drop the editing section,
    /// so a getter that subscripted by index would trap on anything that shortens
    /// `menuBar.items` under the editor: Restore Defaults, or an import. The metric,
    /// style and caption factories are internal rather than private so the regression
    /// test can hold a binding across exactly that reset.
    private func mutate(_ item: MenuBarItemConfig,
                        _ body: @escaping (inout MenuBarItemConfig) -> Void) {
        settings.update { s in
            guard let index = s.menuBar.items.firstIndex(where: { $0.id == item.id }) else { return }
            body(&s.menuBar.items[index])
        }
    }

    private func enabledBinding(for item: MenuBarItemConfig) -> Binding<Bool> {
        Binding(get: { item.isEnabled },
                set: { isOn in mutate(item) { $0.isEnabled = isOn } })
    }

    func metricBinding(for item: MenuBarItemConfig) -> Binding<MenuBarMetric> {
        Binding(get: { item.metric },
                set: { metric in
                    mutate(item) { config in
                        config.metric = metric
                        // `sanitized()` in the store will clamp an unsupported style,
                        // but doing it here keeps the picker from flashing a value it
                        // is about to lose.
                        if !metric.supportedStyles.contains(config.style) {
                            config.style = metric.supportedStyles.first ?? .text
                        }
                    }
                })
    }

    func styleBinding(for item: MenuBarItemConfig) -> Binding<MenuBarDisplayStyle> {
        Binding(get: { item.style },
                set: { style in mutate(item) { $0.style = style } })
    }

    func captionBinding(for item: MenuBarItemConfig) -> Binding<Bool> {
        Binding(get: { item.showsCaption },
                set: { shows in mutate(item) { $0.showsCaption = shows } })
    }

    /// The item the store would refuse to disable, or nil when more than one is on.
    private var lastEnabledItem: MenuBarItemConfig? {
        let enabled = items.filter(\.isEnabled)
        return enabled.count == 1 ? enabled.first : nil
    }

    private func isLastEnabled(_ item: MenuBarItemConfig) -> Bool {
        lastEnabledItem?.id == item.id
    }

    /// Drop handler. Returns false for a payload that is not one of our rows, so a
    /// stray drag from another app is refused rather than silently ignored.
    private func move(idString: String, to destination: Int) -> Bool {
        guard let id = UUID(uuidString: idString),
              let source = items.firstIndex(where: { $0.id == id }),
              source != destination else { return false }
        settings.update { s in
            guard s.menuBar.items.indices.contains(source),
                  s.menuBar.items.indices.contains(destination) else { return }
            let moved = s.menuBar.items.remove(at: source)
            s.menuBar.items.insert(moved, at: destination)
        }
        return true
    }

    private func move(_ item: MenuBarItemConfig, by offset: Int) {
        settings.update { s in
            guard let index = s.menuBar.items.firstIndex(where: { $0.id == item.id }) else { return }
            let target = index + offset
            guard s.menuBar.items.indices.contains(target) else { return }
            s.menuBar.items.swapAt(index, target)
        }
    }

    private func add(_ metric: MenuBarMetric) {
        let config = MenuBarItemConfig(metric: metric,
                                       style: metric.supportedStyles.first ?? .text)
        settings.update { $0.menuBar.items.append(config) }
    }

    /// Removed by identity rather than by position, for the same reason the row's
    /// bindings are: the row a user pressed is the row that goes, whatever the array
    /// has done since.
    private func remove(_ item: MenuBarItemConfig) {
        settings.update { s in
            guard s.menuBar.items.count > 1 else { return }
            s.menuBar.items.removeAll { $0.id == item.id }
        }
    }

    // MARK: Preview

    /// Built from live data when the app is running and from fixtures when it is
    /// not, but through the same model either way — the preview never invents a
    /// value, it renders whatever the metric actually reports.
    private var previewModel: MenuBarRenderModel {
        MenuBarRenderModel(snapshot: SettingsPreview.snapshot(engine),
                           history: SettingsPreview.history(engine),
                           settings: settings.settings,
                           // Never stale-dimmed. This preview answers "what will my
                           // menu bar look like", and greying it because the last
                           // sample is a few seconds old would read as the setting
                           // being broken. The real menu bar still dims.
                           isStale: false)
    }
}
