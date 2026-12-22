import AppKit
import LookoutKit
import SwiftUI

/// The Island page: a preview of the notch at the top, then three tabs for how the
/// island looks, what it holds and how it behaves.
struct IslandFeatureView: View {
    enum Page: String, CaseIterable, Identifiable {
        case appearance, content, behavior
        var id: String { rawValue }

        var title: String {
            switch self {
            case .appearance: L10n.Island.pageAppearance
            case .content: L10n.Island.pageContent
            case .behavior: L10n.Island.pageBehavior
            }
        }
    }

    @State private var page: Page = .appearance

    var body: some View {
        VStack(spacing: 0) {
            IslandPreview()
                .padding([.horizontal, .top], 20)
                .padding(.bottom, 12)
            Picker(L10n.Island.pageAppearance, selection: $page) {
                ForEach(Page.allCases) { page in
                    Text(page.title).tag(page)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.bottom, 8)
            Divider()
            Group {
                switch page {
                case .appearance: IslandAppearanceForm()
                case .content: IslandContentForm()
                case .behavior: IslandBehaviorForm()
                }
            }
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(L10n.Section.island)
    }
}

// MARK: - Preview

/// The top of the screen with the island's closed shape, and a button that opens the
/// real island so animation and light can be seen where they happen.
private struct IslandPreview: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let island = settings.island
        let size = NotchGeometry.size(for: island)
        HStack(alignment: .center, spacing: 16) {
            ZStack(alignment: .top) {
                Rectangle()
                    .fill(.quaternary)
                Rectangle()
                    .fill(.tertiary)
                    .frame(height: size.height)
                UnevenRoundedRectangle(
                    bottomLeadingRadius: island.bottomRadius,
                    bottomTrailingRadius: island.bottomRadius
                )
                .fill(Color(nsColor: island.color.nsColor))
                .frame(width: size.width, height: size.height)
                .overlay {
                    UnevenRoundedRectangle(
                        bottomLeadingRadius: island.bottomRadius,
                        bottomTrailingRadius: island.bottomRadius
                    )
                    .strokeBorder(.white.opacity(0.15), lineWidth: 0.5)
                }
            }
            .frame(height: size.height + 36)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel(L10n.Island.preview)

            VStack(alignment: .leading, spacing: 6) {
                Button(L10n.Island.tryIt, systemImage: "play.fill", action: toggleIsland)
                    .buttonStyle(.borderedProminent)
                PanelCaption(L10n.Island.tryItCaption)
            }
            .frame(width: 200, alignment: .leading)
        }
    }

    private func toggleIsland() {
        if LookoutProcess.isRunning(LookoutProcess.islandID) {
            LookoutMessage.toggleIsland.post(to: LookoutProcess.islandID)
        } else if let url = LookoutFeature.island.appURL {
            LookoutProcess.launch(url)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                LookoutMessage.toggleIsland.post(to: LookoutProcess.islandID)
            }
        }
    }
}

// MARK: - Appearance

private struct IslandAppearanceForm: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section(L10n.Island.shape) {
                Toggle(isOn: matchesNotch) {
                    Text(L10n.Island.matchNotch)
                    Text(NotchGeometry.detectedSize() == nil ? L10n.Island.noNotch : L10n.Island.matchNotchCaption)
                }
                SliderRow(
                    title: L10n.Island.width, value: dimension(\.notchWidth, \.width),
                    range: IslandSettings.widthRange, step: 1, text: L10n.Island.points
                )
                .disabled(matchesNotch.wrappedValue)
                SliderRow(
                    title: L10n.Island.height, value: dimension(\.notchHeight, \.height),
                    range: IslandSettings.heightRange, step: 1, text: L10n.Island.points
                )
                .disabled(matchesNotch.wrappedValue)
                SliderRow(
                    title: L10n.Island.bottomRadius, value: $settings.island.bottomRadius,
                    range: IslandSettings.radiusRange, step: 1, text: L10n.Island.points
                )
                HStack {
                    ColorPicker(L10n.Island.color, selection: color(\.color), supportsOpacity: false)
                    Button(L10n.Island.resetColor) { settings.island.color = .black }
                        .disabled(settings.island.color == .black)
                }
            }

            Section {
                Picker(L10n.Island.animationStyle, selection: $settings.island.openAnimation) {
                    ForEach(IslandAnimation.allCases) { Text($0.title).tag($0) }
                }
            } header: {
                Text(L10n.Island.animation)
            } footer: {
                Text(L10n.Island.animationCaption)
                    .foregroundStyle(.secondary)
            }

            Section(L10n.Island.light) {
                Toggle(L10n.Island.lightEnabled, isOn: $settings.island.lightEnabled)
                Group {
                    Picker(L10n.Island.lightStyle, selection: $settings.island.lightStyle) {
                        ForEach(IslandLightStyle.allCases) { Text($0.title).tag($0) }
                    }
                    Picker(L10n.Island.lightColor, selection: $settings.island.lightColor) {
                        ForEach(IslandLightColor.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if settings.island.lightColor == .custom {
                        ColorPicker(L10n.Island.colorCustom, selection: color(\.lightCustomColor), supportsOpacity: false)
                    }
                    SliderRow(
                        title: L10n.Island.lightWidth, value: $settings.island.lightWidth,
                        range: IslandSettings.lightWidthRange, step: 0.25, text: L10n.Island.pointsFine
                    )
                }
                .disabled(!settings.island.lightEnabled)
            }
        }
        .formStyle(.grouped)
    }

    /// On while width and height follow the notch. Switching it off keeps the current
    /// size as a starting point.
    private var matchesNotch: Binding<Bool> {
        Binding(
            get: { settings.island.notchWidth == nil && settings.island.notchHeight == nil },
            set: { matches in
                if matches {
                    settings.island.notchWidth = nil
                    settings.island.notchHeight = nil
                } else {
                    let size = NotchGeometry.size(for: settings.island)
                    settings.island.notchWidth = size.width
                    settings.island.notchHeight = size.height
                }
            }
        )
    }

    private func dimension(_ keyPath: WritableKeyPath<IslandSettings, Double?>, _ sizeKey: KeyPath<NSSize, CGFloat>) -> Binding<Double> {
        Binding(
            get: { settings.island[keyPath: keyPath] ?? NotchGeometry.size(for: settings.island)[keyPath: sizeKey] },
            set: { settings.island[keyPath: keyPath] = $0 }
        )
    }

    private func color(_ keyPath: WritableKeyPath<IslandSettings, HexColor>) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: settings.island[keyPath: keyPath].nsColor) },
            set: { color in
                guard let hex = NSColor(color).hexString, let value = HexColor(hex: hex) else { return }
                settings.island[keyPath: keyPath] = value
            }
        )
    }
}

/// A labelled slider with its value on the right.
private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let text: (Double) -> String

    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range, step: step)
                    .labelsHidden()
                    .frame(minWidth: 160)
                Text(text(value))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 56, alignment: .trailing)
            }
        }
    }
}

// MARK: - Content

private struct IslandContentForm: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                ForEach(Array(settings.island.buttons.enumerated()), id: \.element.id) { index, button in
                    IslandItemRow(
                        symbol: button.kind.symbol, title: button.kind.title, caption: button.kind.caption,
                        isVisible: Binding(get: { button.isVisible }, set: { settings.island.buttons[index].isVisible = $0 }),
                        isFirst: index == 0, isLast: index == settings.island.buttons.count - 1,
                        move: { offset in move(&settings.island.buttons, index, by: offset) }
                    )
                }
            } header: {
                Text(L10n.Island.buttons)
            } footer: {
                Text(L10n.Island.buttonsCaption).foregroundStyle(.secondary)
            }

            Section {
                ForEach(Array(settings.island.tabs.enumerated()), id: \.element.id) { index, tab in
                    IslandItemRow(
                        symbol: tab.kind.symbol, title: tab.kind.title,
                        caption: tab.kind.permission.map { "\(tab.kind.caption) \(L10n.Island.needsPermission($0.title))." } ?? tab.kind.caption,
                        isVisible: Binding(get: { tab.isVisible }, set: { settings.island.tabs[index].isVisible = $0 }),
                        isFirst: index == 0, isLast: index == settings.island.tabs.count - 1,
                        move: { offset in move(&settings.island.tabs, index, by: offset) },
                        side: Binding(get: { tab.side }, set: { settings.island.tabs[index].side = $0 })
                    )
                }
            } header: {
                Text(L10n.Island.tabs)
            } footer: {
                Text(settings.island.visibleTabs.isEmpty ? L10n.Island.noTabs : L10n.Island.tabsCaption)
                    .foregroundStyle(.secondary)
            }

            Section(L10n.Island.terminal) {
                SliderRow(
                    title: L10n.Island.fontSize, value: $settings.island.terminalFontSize,
                    range: IslandSettings.fontSizeRange, step: 1, text: L10n.Island.points
                )
                Picker(selection: $settings.island.terminalScrollback) {
                    ForEach(IslandSettings.scrollbackChoices, id: \.self) { lines in
                        Text(lines.formatted()).tag(lines)
                    }
                } label: {
                    Text(L10n.Island.scrollback)
                    Text(L10n.Island.scrollbackCaption)
                }
            }
            .disabled(!settings.island.visibleTabs.contains(.terminal))
        }
        .formStyle(.grouped)
        .disabled(!settings.island.isEnabled)
    }

    private func move<Item>(_ items: inout [Item], _ index: Int, by offset: Int) {
        let target = index + offset
        guard items.indices.contains(target) else { return }
        items.swapAt(index, target)
    }
}

/// One button or tab: icon, name, what it does, order, and whether it shows.
private struct IslandItemRow: View {
    let symbol: String
    let title: String
    let caption: String
    @Binding var isVisible: Bool
    let isFirst: Bool
    let isLast: Bool
    let move: (Int) -> Void
    /// Tabs only: which side of the camera the icon sits on.
    var side: Binding<IslandSide>?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .frame(width: 22)
                .foregroundStyle(isVisible ? .primary : .tertiary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let side {
                Picker(L10n.Island.side, selection: side) {
                    ForEach(IslandSide.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .controlSize(.small)
            }
            HStack(spacing: 2) {
                Button(L10n.Island.moveUp, systemImage: "chevron.up") { move(-1) }
                    .disabled(isFirst)
                Button(L10n.Island.moveDown, systemImage: "chevron.down") { move(1) }
                    .disabled(isLast)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            Toggle(title, isOn: $isVisible)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

// MARK: - Behaviour

private struct IslandBehaviorForm: View {
    @Environment(AppSettings.self) private var settings
    @Environment(FeatureCatalog.self) private var catalog

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                StartAtLoginControl(loginItem: catalog.loginItem(for: .island), caption: L10n.Island.startAtLoginCaption)
            }
            Section {
                Toggle(isOn: $settings.island.isEnabled) {
                    Text(L10n.Island.enabled)
                    Text(L10n.Island.enabledCaption)
                }
            }
            Section(L10n.Island.opening) {
                Picker(L10n.Island.trigger, selection: $settings.island.trigger) {
                    ForEach(IslandTrigger.allCases) { Text($0.title).tag($0) }
                }
                Toggle(isOn: $settings.island.hoverHint) {
                    Text(L10n.Island.hoverHint)
                    Text(L10n.Island.hoverHintCaption)
                }
                .disabled(settings.island.trigger != .click || !settings.island.lightEnabled)
                SliderRow(
                    title: L10n.Island.hoverDelay, value: $settings.island.hoverDelay,
                    range: IslandSettings.hoverDelayRange, step: 0.05, text: L10n.Island.seconds
                )
                .disabled(settings.island.trigger == .click && !settings.island.hoverHint)
                Toggle(L10n.Island.closeOnFocusLoss, isOn: $settings.island.closeOnFocusLoss)
                Toggle(isOn: $settings.island.hotkeyEnabled) {
                    Text(L10n.Island.hotkey)
                    Text(L10n.Island.hotkeyCaption)
                }
            }
            .disabled(!settings.island.isEnabled)
        }
        .formStyle(.grouped)
    }
}
