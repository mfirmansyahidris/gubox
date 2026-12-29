import AppKit
import AVFoundation
import GuBoxKit
import SwiftUI

/// The Island page: a preview of the notch at the top, then three tabs for how the
/// island looks, what it holds and how it behaves.
struct IslandFeatureView: View {
    enum Page: String, CaseIterable, Identifiable {
        case appearance, content, behavior, alerts
        var id: String { rawValue }

        var title: String {
            switch self {
            case .appearance: L10n.Island.pageAppearance
            case .content: L10n.Island.pageContent
            case .behavior: L10n.Island.pageBehavior
            case .alerts: L10n.Alerts.page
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
            switch page {
            case .appearance: IslandAppearanceForm().frame(maxWidth: 680).frame(maxWidth: .infinity)
            // Content fills the page: the features on the left, the focused one's
            // settings in a panel on the right, as on the Menu bar page.
            case .content: IslandContentForm()
            case .behavior: IslandBehaviorForm().frame(maxWidth: 680).frame(maxWidth: .infinity)
            case .alerts: IslandAlertsForm().frame(maxWidth: 680).frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(L10n.Section.island)
    }
}

// MARK: - Preview

/// The top of the screen, where the notch is dragged to its place, and a button that opens
/// and closes the notch there.
private struct IslandPreview: View {
    @State private var isPlaying = false

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            NotchPositionStrip(isPlaying: $isPlaying)
            VStack(alignment: .leading, spacing: 6) {
                Button(L10n.Island.tryAnimation, systemImage: "play.fill") { isPlaying = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(isPlaying)
                PanelCaption(L10n.Island.tryAnimationCaption)
            }
            .frame(width: 200, alignment: .leading)
        }
        .frame(maxWidth: 860)
        .frame(maxWidth: .infinity)
    }
}

/// The top of the screen made small, over its whole width, with the camera if it has one.
/// The real notch follows the one here.
struct NotchPositionStrip: View {
    @Binding var isPlaying: Bool
    @Environment(AppSettings.self) private var settings
    /// How far from the middle the notch is held, in the strip, and where that began.
    @State private var held: CGFloat?
    @State private var start: CGFloat = 0

    var body: some View {
        let place = NotchPlace(settings.island)
        VStack(spacing: 8) {
            GeometryReader { strip in
                let small = strip.size.width / place.screenSize.width
                ZStack(alignment: .top) {
                    menuBar(place, small: small)
                    notch(place, small: small)
                    NotchStage(island: settings.island, place: place, isPlaying: $isPlaying)
                        .allowsHitTesting(false)
                }
            }
            // As high as the open panel, with a little of the screen below it.
            .aspectRatio(place.screenSize.width / (place.panelSize(for: settings.island).height + 40), contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityElement()
            .accessibilityLabel(L10n.Island.position)
            .accessibilityValue(L10n.Island.position(place.percent))
            .accessibilityAdjustableAction { direction in
                settings.island.position = place.next(direction == .increment ? 1 : -1)
            }
            HStack {
                Text(L10n.Island.position(place.percent))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.Island.center) {
                    withAnimation(.snappy) { settings.island.position = 0 }
                }
                .controlSize(.small)
                .disabled(place.offset == 0)
            }
            .font(.callout)
        }
    }

    /// The top of the screen, with the camera in its middle.
    @ViewBuilder
    private func menuBar(_ place: NotchPlace, small: CGFloat) -> some View {
        let height = place.size.height * small
        Rectangle().fill(.quaternary)
        Rectangle().fill(.tertiary).frame(height: height)
        if let camera = place.camera {
            shape(10 * small).fill(.secondary).frame(width: camera * small, height: height)
        }
        // The middle.
        Path { $0.addLines([CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 24)]) }
            .stroke(.secondary, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .frame(width: 1, height: 24)
            .padding(.top, height + 4)
        Text(L10n.Island.positionHint)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 10)
            .opacity(isPlaying ? 0 : 1)
            .animation(.easeInOut(duration: 0.2), value: isPlaying)
    }

    private func notch(_ place: NotchPlace, small: CGFloat) -> some View {
        let outline = shape(settings.island.bottomRadius * small)
        return outline
            .fill(Color(nsColor: settings.island.color.nsColor))
            .overlay { outline.strokeBorder(.white.opacity(0.3), lineWidth: 0.5) }
            .frame(width: place.size.width * small, height: place.size.height * small)
            // More to take hold of than what shows.
            .padding(.horizontal, 12)
            .padding(.bottom, 16)
            .contentShape(Rectangle())
            .offset(x: held ?? place.offset * small)
            // Away from the camera the real one shows only when something opens there.
            .opacity(isPlaying && (place.camera == nil || place.offset != 0) ? 0 : 1)
            .animation(.easeInOut(duration: 0.2), value: isPlaying)
            .gesture(drag(from: place.offset * small, furthest: place.furthest * small))
    }

    private func shape(_ radius: CGFloat) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
    }

    /// The one here follows the pointer; the real one goes to the place it will have.
    private func drag(from place: CGFloat, furthest: CGFloat) -> some Gesture {
        DragGesture(coordinateSpace: .global)
            .onChanged { drag in
                if held == nil { start = place }
                isPlaying = false
                let now = min(max(start + drag.translation.width, -furthest), furthest)
                held = now
                let position = NotchPlace.position(now / max(furthest, 1))
                if position != settings.island.position { settings.island.position = position }
            }
            .onEnded { _ in withAnimation(.snappy) { held = nil } }
    }
}

/// Where the notch is on this Mac's screen, in points from the middle.
struct NotchPlace {
    let size: CGSize
    let camera: CGFloat?
    let screenSize: CGSize
    let furthest: CGFloat
    let offset: CGFloat

    @MainActor
    init(_ island: IslandSettings) {
        self.init(size: NotchGeometry.size(for: island), camera: NotchGeometry.detectedSize()?.width,
                  screen: NotchGeometry.screen?.frame.size ?? CGSize(width: 1512, height: 982), position: island.position)
    }

    init(size: CGSize, camera: CGFloat?, screen: CGSize, position: Double) {
        self.size = size
        self.camera = camera
        screenSize = screen
        furthest = NotchGeometry.furthest(width: size.width, screen: screen.width)
        offset = NotchGeometry.offset(for: position, width: size.width, camera: camera, screen: screen.width)
    }

    /// The open panel's size, with the notch's row.
    func panelSize(for island: IslandSettings) -> CGSize {
        NotchGeometry.panelSize(for: island, notch: size, screen: screenSize)
    }

    /// Below 0 to the left of the middle.
    var percent: Int { Int((offset / max(furthest, 1) * 100).rounded()) }

    /// In whole percents, as every change goes to the real notch at once; the middle is easy
    /// to find.
    static func position(_ fraction: Double) -> Double {
        let position = (fraction * 100).rounded() / 100
        return abs(position) < 0.04 ? 0 : position
    }

    /// The position one step of 5% to the right (1) or left (-1); the camera is passed in one.
    func next(_ direction: Int) -> Double {
        var beside = 5
        if let camera, furthest > 0 {
            beside = Int((((camera + size.width) / 2 + NotchGeometry.side) / furthest * 100).rounded(.up))
        }
        var next = percent + 5 * direction
        if percent == 0 {
            next = direction * beside
        } else if abs(next) < beside {
            next = percent * direction < 0 ? 0 : percent
        }
        return Double(min(max(next, -100), 100)) / 100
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
                Toggle(L10n.Island.curvedTop, isOn: $settings.island.curvedTop)
                HStack {
                    ColorPicker(L10n.Island.color, selection: color(\.color), supportsOpacity: false)
                    Button(L10n.Island.resetColor) { settings.island.color = .black }
                        .disabled(settings.island.color == .black)
                }
            }

            Section {
                SliderRow(
                    title: L10n.Island.windowWidth, value: $settings.island.windowWidth,
                    range: IslandSettings.windowWidthRange, step: 10, text: L10n.Island.points
                )
                SliderRow(
                    title: L10n.Island.windowHeight, value: $settings.island.windowHeight,
                    range: IslandSettings.windowHeightRange, step: 10, text: L10n.Island.points
                )
                Button(L10n.Island.resetSize) {
                    settings.island.windowWidth = IslandSettings().windowWidth
                    settings.island.windowHeight = IslandSettings().windowHeight
                }
                .disabled(settings.island.windowWidth == IslandSettings().windowWidth
                          && settings.island.windowHeight == IslandSettings().windowHeight)
            } header: {
                Text(L10n.Island.window)
            } footer: {
                Text(L10n.Island.windowCaption).foregroundStyle(.secondary)
            }

            Section {
                Picker(L10n.Island.animationStyle, selection: $settings.island.openAnimation) {
                    ForEach(IslandAnimation.choices) { Text($0.title).tag($0) }
                }
                if settings.island.openAnimation == .zoom {
                    Picker(L10n.Island.zoomStart, selection: $settings.island.zoomStart) {
                        ForEach(IslandZoomStart.allCases) { Text($0.title).tag($0) }
                    }
                }
                SliderRow(
                    title: L10n.Island.animationPace, value: $settings.island.animationPace,
                    range: IslandSettings.animationPaceRange, step: 0.25, text: L10n.Island.pace
                )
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

// MARK: - Alerts

/// Which alerts the notch shows, how, and their levels. Each kind has a button that
/// shows a sample on the notch.
private struct IslandAlertsForm: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        let alerts = $settings.island.alerts
        Form {
            Section {
                Picker(L10n.Alerts.showAs, selection: alerts.style) {
                    ForEach(NotchAlertStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle(L10n.Alerts.lightEdge, isOn: alerts.lightEdge)
                IntSliderRow(title: L10n.Alerts.showFor, value: alerts.seconds,
                             range: NotchAlertSettings.secondsRange, text: L10n.Alerts.seconds)
            } header: {
                Text(L10n.Alerts.display)
            } footer: {
                Text(L10n.Alerts.displayCaption).foregroundStyle(.secondary)
            }
            Section(L10n.Alerts.timerSection) {
                AlertToggle(kind: .timer, isOn: alerts.timer, title: L10n.Alerts.timerDone, caption: L10n.Alerts.timerCaption)
                Toggle(L10n.Alerts.timerRepeat, isOn: alerts.timerRepeat)
                    .disabled(!settings.island.alerts.timer)
            }
            Section(L10n.Island.buttonKeepAwake) {
                AlertToggle(kind: .keepAwake, isOn: alerts.keepAwake, title: L10n.Alerts.awakeEnded,
                            caption: L10n.Alerts.awakeCaption)
            }
            Section(L10n.Alerts.battery) {
                AlertToggle(kind: .batteryLow, isOn: alerts.batteryLow,
                            title: L10n.Alerts.batteryLow, caption: L10n.Alerts.batteryLowCaption)
                BatteryLevels(levels: alerts.batteryLevels)
                    .disabled(!settings.island.alerts.batteryLow)
                AlertToggle(kind: .charger, isOn: alerts.charger,
                            title: L10n.Alerts.charger, caption: L10n.Alerts.chargerCaption)
                AlertToggle(kind: .charged, isOn: alerts.charged,
                            title: L10n.Alerts.charged, caption: L10n.Alerts.chargedCaption)
            }
            Section(L10n.Alerts.system) {
                AlertToggle(kind: .hot, isOn: alerts.hot, title: L10n.Alerts.hot, caption: L10n.Alerts.hotCaption)
                AlertToggle(kind: .cpu, isOn: alerts.cpu, title: L10n.Alerts.cpu,
                            caption: L10n.Alerts.cpuCaption(settings.island.alerts.cpuPercent))
                IntSliderRow(title: L10n.Alerts.cpuThreshold, value: alerts.cpuPercent,
                             range: NotchAlertSettings.cpuRange, step: 5, text: L10n.Alerts.percent)
                    .disabled(!settings.island.alerts.cpu)
                AlertToggle(kind: .memory, isOn: alerts.memory,
                            title: L10n.Alerts.memory, caption: L10n.Alerts.memoryCaption)
                AlertToggle(kind: .disk, isOn: alerts.disk, title: L10n.Alerts.disk,
                            caption: L10n.Alerts.diskCaption(settings.island.alerts.diskGB))
                IntSliderRow(title: L10n.Alerts.diskThreshold, value: alerts.diskGB,
                             range: NotchAlertSettings.diskRange, text: L10n.Alerts.gigabytes)
                    .disabled(!settings.island.alerts.disk)
            }
            Section(L10n.Alerts.others) {
                Toggle(isOn: alerts.otherApps) {
                    Text(L10n.Alerts.othersAllow)
                    Text(L10n.Alerts.othersCaption)
                }
            }
        }
        .formStyle(.grouped)
        .disabled(!settings.island.isEnabled)
    }
}

/// An alert's switch, with a button that shows a sample of it on the notch.
private struct AlertToggle: View {
    let kind: NotchAlertKind
    @Binding var isOn: Bool
    let title: String
    let caption: String

    var body: some View {
        HStack {
            Toggle(isOn: $isOn) {
                Text(title)
                Text(caption)
            }
            Button(L10n.Island.tryIt, systemImage: "play.fill") {
                GuBoxMessage.previewAlert.post(section: kind.rawValue, to: GuBoxProcess.islandID)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help(L10n.Island.tryIt)
        }
    }
}

/// The battery levels that each raise an alert: a stepper for each, add and remove.
private struct BatteryLevels: View {
    @Binding var levels: [Int]

    var body: some View {
        LabeledContent(L10n.Alerts.levels) {
            HStack(spacing: 6) {
                ForEach(Array(levels.enumerated()), id: \.offset) { index, level in
                    HStack(spacing: 2) {
                        Text(L10n.Alerts.percent(level))
                            .monospacedDigit()
                        Stepper(L10n.Alerts.percent(level), value: Binding(
                            get: { level },
                            set: { value in
                                var copy = levels
                                copy[index] = value
                                levels = NotchAlertSettings.tidyLevels(copy)
                            }
                        ), in: NotchAlertSettings.batteryLevelRange, step: 5)
                        .labelsHidden()
                        if levels.count > 1 {
                            Button(L10n.Alerts.removeLevel, systemImage: "xmark.circle.fill") {
                                levels.remove(at: index)
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                if levels.count < NotchAlertSettings.maxBatteryLevels {
                    Button(L10n.Alerts.addLevel, systemImage: "plus") {
                        let next = max(5, (levels.min() ?? 20) - 5)
                        levels = NotchAlertSettings.tidyLevels(levels + [levels.contains(next) ? 30 : next])
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help(L10n.Alerts.addLevel)
                }
            }
        }
    }
}

private struct IntSliderRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step: Int = 1
    let text: (Int) -> String

    var body: some View {
        SliderRow(
            title: title,
            value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }),
            range: Double(range.lowerBound)...Double(range.upperBound),
            step: Double(step),
            text: { text(Int($0.rounded())) }
        )
    }
}

// MARK: - Content

private struct IslandContentForm: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        FeaturePlacementEditor(island: $settings.island)
            .disabled(!settings.island.isEnabled)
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
            Section {
                Picker(L10n.Island.screenShowOn, selection: $settings.island.screen) {
                    ForEach(IslandScreen.allCases) { Text($0.title).tag($0) }
                }
                Picker(L10n.Island.noNotchSetting, selection: $settings.island.noNotch) {
                    ForEach(IslandNoNotch.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(L10n.Island.screen)
            } footer: {
                Text(L10n.Island.screenCaption).foregroundStyle(.secondary)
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
                    if settings.island.trigger == .click { Text(L10n.Island.hotkeyCaption) }
                }
            }
            .disabled(!settings.island.isEnabled)
        }
        .formStyle(.grouped)
    }
}

// MARK: - Feature placement

/// Every feature as an icon: in the island (a tab beside the camera, or a round button
/// inside Features) it is on; on the shelf below, off. Icons move by dragging, and while
/// one is dragged the others make room where it would land. Holding it on the Features
/// icon for a second opens Features to place it among the others. The panel on the right
/// shows the focused feature's settings.
private struct FeaturePlacementEditor: View {
    @Binding var island: IslandSettings
    @State private var focus: IslandTabKind = .terminal
    @State private var featuresOpen = false
    @State private var message = ""
    /// The feature being dragged, and where it would land.
    @State private var dragging: IslandTabKind?
    @State private var hover: Hover?
    @State private var holding = false
    @State private var holdTask: Task<Void, Never>?
    @State private var widths: [IslandPlace: CGFloat] = [:]

    /// Where a dragged feature would land: `index` among the place's other features
    /// (nil: no gap shown), or refused there.
    struct Hover: Equatable {
        var place: IslandPlace
        var index: Int?
        var refused = false
        /// Over the Features icon itself.
        var onFeatures = false
    }

    private static let tabSize: CGFloat = 26
    private static let tabGap: CGFloat = 8
    private static let zonePadding: CGFloat = 4
    private static let roundSize: CGFloat = 34
    private static let roundCell: CGFloat = 50
    private static let roundRowGap: CGFloat = 8
    private static let roundInset: CGFloat = 8

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    PanelHeader(L10n.Island.featuresHeader)
                    islandView
                    tray
                    Text(message.isEmpty ? L10n.Island.placementHint : message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    PanelCaption(L10n.Island.placementCaption(IslandItem.maxTabs, IslandItem.maxPerSide))
                }
                .padding(20)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            Divider()
            ScrollView {
                FeatureSettingsPanel(island: $island, kind: focus) { kind, place, target in
                    move(kind, place, target)
                }
            }
            .frame(width: 270)
            .background(.quaternary.opacity(0.25))
        }
        .animation(.easeOut(duration: 0.16), value: hover)
        .animation(.easeOut(duration: 0.16), value: dragging)
    }

    private var showsFeatures: Bool { featuresOpen && island.visibleTabs.contains(.features) }

    /// What a place shows: its features, without the dragged one while it is over a place
    /// that takes it, and with a gap where it would land.
    private func slots(_ place: IslandPlace) -> [IslandTabKind?] {
        var kinds: [IslandTabKind?] = island.kinds(in: place)
        guard let dragging, let hover, !hover.refused else { return kinds }
        kinds.removeAll { $0 == dragging }
        if hover.place == place, let index = hover.index {
            kinds.insert(nil, at: min(index, kinds.count))
        }
        return kinds
    }

    // MARK: The island

    private var islandView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                zone(.left)
                UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9)
                    .strokeBorder(.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .frame(width: 96, height: 26)
                    .frame(maxHeight: .infinity, alignment: .top)
                zone(.right)
            }
            .frame(height: 40)
            if showsFeatures { featuresContainer }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, showsFeatures ? 12 : 4)
        .background(UnevenRoundedRectangle(bottomLeadingRadius: 16, bottomTrailingRadius: 16).fill(.black))
        .animation(.easeInOut(duration: 0.25), value: showsFeatures)
    }

    private func zone(_ place: IslandPlace) -> some View {
        HStack(spacing: Self.tabGap) {
            if place == .right { Spacer(minLength: 0) }
            ForEach(slots(place), id: \.self) { kind in
                if let kind {
                    if kind == .features { featuresIcon } else { icon(kind, size: Self.tabSize) }
                } else {
                    gap(width: Self.tabSize, height: Self.tabSize, round: false)
                }
            }
            if place == .left { Spacer(minLength: 0) }
        }
        .padding(.horizontal, Self.zonePadding)
        .frame(maxWidth: .infinity, minHeight: 32)
        .background(zoneFill(place, cornerRadius: 7))
        .background(GeometryReader { proxy in
            Color.clear.onAppear { widths[place] = proxy.size.width }
                .onChange(of: proxy.size.width) { _, width in widths[place] = width }
        })
        .contentShape(Rectangle())
        .onDrop(of: [.text], delegate: PlaceDrop(
            update: { point in tabHover(place, at: point) }, exit: { leave(place) }, perform: { finishDrop() }
        ))
    }

    /// The Features icon, with a ring that fills while a dragged feature rests on it.
    private var featuresIcon: some View {
        icon(.features, size: Self.tabSize)
            .overlay {
                Circle()
                    .trim(from: 0, to: holding ? 1 : 0)
                    .stroke(Color.accentColor, lineWidth: 2)
                    .rotationEffect(.degrees(-90))
                    .padding(-4)
                    .animation(holding ? .linear(duration: 1) : .none, value: holding)
            }
            .scaleEffect(hover?.onFeatures == true ? 1.15 : 1)
    }

    /// Features as the island shows it: round buttons in rows of the set number of columns.
    private var featuresContainer: some View {
        let kinds = slots(.features)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: max(1, island.featuresColumns))
        return VStack(spacing: 6) {
            Text(L10n.Island.tabFeatures)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.45))
            Group {
                if kinds.isEmpty {
                    Text(L10n.Island.dropHere)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.4))
                        .frame(maxWidth: .infinity, minHeight: Self.roundCell)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: Self.roundRowGap) {
                        ForEach(kinds, id: \.self) { kind in
                            VStack(spacing: 3) {
                                if let kind {
                                    icon(kind, size: Self.roundSize, round: true)
                                    Text(kind.title)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.white.opacity(0.7))
                                        .lineLimit(1)
                                } else {
                                    gap(width: Self.roundSize, height: Self.roundSize, round: true)
                                    Text(" ").font(.system(size: 9))
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: Self.roundCell, alignment: .top)
                        }
                    }
                }
            }
            .padding(.horizontal, Self.roundInset)
            .background(GeometryReader { proxy in
                Color.clear.onAppear { widths[.features] = proxy.size.width }
                    .onChange(of: proxy.size.width) { _, width in widths[.features] = width }
            })
            .contentShape(Rectangle())
            .onDrop(of: [.text], delegate: PlaceDrop(
                update: { point in roundHover(at: point) }, exit: { leave(.features) }, perform: { finishDrop() }
            ))
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(zoneFill(.features, cornerRadius: 10))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    // MARK: The shelf of features that are off

    private var tray: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Island.offFeatures)
                .font(.caption)
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 38), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(slots(.off), id: \.self) { kind in
                    if let kind { icon(kind, size: 34, onShelf: true) } else { gap(width: 34, height: 34, round: false) }
                }
            }
            .frame(minHeight: 38, alignment: .topLeading)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(hover?.place == .off ? 1 : 0.5)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(Color.accentColor.opacity(hover?.place == .off ? 0.8 : 0), lineWidth: 1.5))
        .contentShape(Rectangle())
        .onDrop(of: [.text], delegate: PlaceDrop(
            update: { _ in
                guard let dragging else { return }
                setHover(Hover(place: .off, index: island.kinds(in: .off).filter { $0 != dragging }.count))
            },
            exit: { leave(.off) }, perform: { finishDrop() }
        ))
    }

    // MARK: Pieces

    /// Where the dragged feature would land.
    private func gap(width: CGFloat, height: CGFloat, round: Bool) -> some View {
        Group {
            if round {
                Circle().strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .background(Circle().fill(Color.accentColor.opacity(0.18)))
            } else {
                RoundedRectangle(cornerRadius: 7).strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.18)))
            }
        }
        .frame(width: width, height: height)
        .transition(.scale.combined(with: .opacity))
    }

    @ViewBuilder private func zoneFill(_ place: IslandPlace, cornerRadius: CGFloat) -> some View {
        let here = hover?.place == place && hover?.onFeatures == false
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(Color.accentColor.opacity(here && hover?.refused == false ? 0.14 : 0))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius)
                .strokeBorder(Color.orange, lineWidth: here && hover?.refused == true ? 1.5 : 0))
    }

    private func icon(_ kind: IslandTabKind, size: CGFloat, round: Bool = false, onShelf: Bool = false) -> some View {
        let focused = kind == focus
        let lifted = kind == dragging
        return Image(systemName: kind.symbol)
            .font(.system(size: size * (round ? 0.42 : 0.5)))
            .foregroundStyle(onShelf ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.white.opacity(focused || round ? 0.9 : 0.55)))
            .frame(width: size, height: size)
            .background {
                if round {
                    Circle().fill(.white.opacity(0.09))
                } else if onShelf {
                    RoundedRectangle(cornerRadius: 8).fill(.background)
                } else {
                    RoundedRectangle(cornerRadius: 7).fill(.white.opacity(focused ? 0.14 : 0))
                }
            }
            .overlay {
                if round {
                    Circle().strokeBorder(Color.accentColor, lineWidth: focused ? 2 : 0)
                } else if onShelf {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: focused ? 2 : 0)
                }
            }
            .opacity(lifted ? 0.3 : 1)
            .contentShape(Rectangle())
            .help(kind.title)
            .onTapGesture {
                focus = kind
                message = ""
                if kind == .features { featuresOpen.toggle() }
            }
            .onDrag {
                startDrag(kind)
                return NSItemProvider(object: kind.rawValue as NSString)
            } preview: {
                Image(systemName: kind.symbol)
                    .font(.system(size: 16))
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.black))
                    .foregroundStyle(.white)
            }
    }

    // MARK: Dragging

    private func startDrag(_ kind: IslandTabKind) {
        dragging = kind
        focus = kind
        message = ""
        // macOS says nothing when a drag ends outside every drop area: watch the button.
        Task { @MainActor in
            while dragging == kind {
                try? await Task.sleep(for: .milliseconds(150))
                if NSEvent.pressedMouseButtons == 0 {
                    try? await Task.sleep(for: .milliseconds(200))
                    if dragging == kind { endDrag() }
                }
            }
        }
    }

    private func endDrag() {
        dragging = nil
        hover = nil
        endHold()
    }

    private func setHover(_ new: Hover) {
        guard dragging != nil else { return }
        if hover != new { hover = new }
        // A place that takes the icon: the warning from a full one no longer applies.
        if !new.refused { message = "" }
    }

    private func leave(_ place: IslandPlace) {
        if hover?.place == place || (place != .features && hover?.onFeatures == true) {
            hover = nil
            endHold()
        }
    }

    /// The pointer over a side of the camera: over the Features icon, or between icons.
    private func tabHover(_ place: IslandPlace, at point: CGPoint) {
        guard let dragging else { return }
        let others = island.kinds(in: place).filter { $0 != dragging }
        let step = Self.tabSize + Self.tabGap
        // Icons are packed against the island's edge: count from that edge.
        let fromEdge = place == .right ? (widths[place] ?? 0) - Self.zonePadding - point.x : point.x - Self.zonePadding
        let ordered = place == .right ? Array(others.reversed()) : others
        let slot = Int(max(0, fromEdge) / step)
        let within = max(0, fromEdge) - CGFloat(slot) * step
        if slot < ordered.count, ordered[slot] == .features, dragging != .features, within <= Self.tabSize {
            setHover(Hover(place: place, index: nil, onFeatures: true))
            startHold()
            return
        }
        endHold()
        guard island.canMove(dragging, to: place) else {
            setHover(Hover(place: place, index: nil, refused: true))
            message = L10n.Island.tabsFull(IslandItem.maxTabs, IslandItem.maxPerSide)
            return
        }
        // The dragged icon takes the place under the pointer: the icon there, and those
        // after it, move along to make room.
        let edgeIndex = min(others.count, slot)
        setHover(Hover(place: place, index: place == .right ? others.count - edgeIndex : edgeIndex))
    }

    /// The pointer inside Features: the round buttons share its width evenly.
    private func roundHover(at point: CGPoint) {
        guard let dragging else { return }
        endHold()
        guard island.canMove(dragging, to: .features) else {
            setHover(Hover(place: .features, index: nil, refused: true))
            message = L10n.Island.featuresInFeatures
            return
        }
        // The cell under the pointer: the button there, and those after it, move along.
        let count = island.kinds(in: .features).filter { $0 != dragging }.count
        let columns = max(1, island.featuresColumns)
        let column = (max(1, (widths[.features] ?? 1) - 2 * Self.roundInset)) / CGFloat(columns)
        let col = min(columns - 1, max(0, Int((point.x - Self.roundInset) / column)))
        let row = max(0, Int(point.y / (Self.roundCell + Self.roundRowGap)))
        setHover(Hover(place: .features, index: min(count, row * columns + col)))
    }

    private func startHold() {
        guard holdTask == nil, !showsFeatures else { return }
        holding = true
        holdTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, holding else { return }
            holding = false
            holdTask = nil
            featuresOpen = true
            message = L10n.Island.featuresOpened
        }
    }

    private func endHold() {
        holdTask?.cancel()
        holdTask = nil
        holding = false
    }

    private func finishDrop() -> Bool {
        defer { endDrag() }
        guard let dragging, let hover, !hover.refused else { return false }
        if hover.onFeatures {
            return move(dragging, .features, nil)
        }
        let others = island.kinds(in: hover.place).filter { $0 != dragging }
        let target = hover.index.flatMap { $0 < others.count ? others[$0] : nil }
        return move(dragging, hover.place, target)
    }

    @discardableResult
    private func move(_ kind: IslandTabKind, _ place: IslandPlace, _ target: IslandTabKind?) -> Bool {
        guard island.canMove(kind, to: place) else {
            message = place == .features
                ? (kind == .features ? L10n.Island.featuresInFeatures : L10n.Island.addFeaturesFirst)
                : L10n.Island.tabsFull(IslandItem.maxTabs, IslandItem.maxPerSide)
            return false
        }
        island.move(kind, to: place, before: target)
        focus = kind
        message = place == .off ? L10n.Island.featureOff(kind.title) : L10n.Island.featureOn(kind.title)
        return true
    }
}

/// Reports a drag over a place as it moves, so the place can make room.
private struct PlaceDrop: DropDelegate {
    let update: (CGPoint) -> Void
    let exit: () -> Void
    let perform: () -> Bool

    func dropEntered(info: DropInfo) { update(info.location) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info.location)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { exit() }

    func performDrop(info: DropInfo) -> Bool { perform() }
}

/// The focused feature: where it is, what it does, and its settings.
private struct FeatureSettingsPanel: View {
    @Binding var island: IslandSettings
    let kind: IslandTabKind
    let move: (IslandTabKind, IslandPlace, IslandTabKind?) -> Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: kind.symbol).frame(width: 20)
                Text(kind.title).font(.headline)
            }
            Text(status)
                .font(.caption)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(island.isActive(kind) ? Color.green.opacity(0.18) : Color.secondary.opacity(0.15)))
                .foregroundStyle(island.isActive(kind) ? Color.green : Color.secondary)
            Text(kind.caption)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let permission = kind.permission {
                Label(L10n.Island.needsPermission(permission.title), systemImage: "lock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            settings
            Menu(L10n.Island.moveTo) {
                ForEach(IslandPlace.allCases, id: \.self) { place in
                    Button(title(of: place)) { _ = move(kind, place, nil) }
                        .disabled(island.place(of: kind) == place || !island.canMove(kind, to: place))
                }
            }
            .fixedSize()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Cameras other than the Mac's own: external, iPhone (Continuity) and virtual ones.
    private static var cameras: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.external, .continuityCamera], mediaType: .video,
                                         position: .unspecified).devices
    }

    private var status: String {
        let place = island.place(of: kind)
        if place == .features, !island.visibleTabs.contains(.features) { return L10n.Island.placeOff }
        return switch place {
        case .left: L10n.Island.placeLeft
        case .right: L10n.Island.placeRight
        case .features: L10n.Island.placeFeatures
        case .off: L10n.Island.placeOff
        }
    }

    private func title(of place: IslandPlace) -> String {
        switch place {
        case .left: L10n.Island.moveLeft
        case .right: L10n.Island.moveRight
        case .features: L10n.Island.moveFeatures
        case .off: L10n.Island.moveOff
        }
    }

    @ViewBuilder private var settings: some View {
        switch kind {
        case .terminal:
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Island.fontSize).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Slider(value: $island.terminalFontSize, in: IslandSettings.fontSizeRange, step: 1)
                    Text(L10n.Island.points(island.terminalFontSize)).monospacedDigit().font(.caption)
                }
                Picker(L10n.Island.scrollback, selection: $island.terminalScrollback) {
                    ForEach(IslandSettings.scrollbackChoices, id: \.self) { lines in
                        Text(lines.formatted()).tag(lines)
                    }
                }
            }
        case .mirror:
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Island.mirrorCamera).font(.caption).foregroundStyle(.secondary)
                Picker(L10n.Island.mirrorCamera, selection: $island.mirrorCamera) {
                    Text(L10n.Island.mirrorBuiltIn).tag("")
                    ForEach(Self.cameras, id: \.uniqueID) { camera in
                        Text(camera.localizedName).tag(camera.uniqueID)
                    }
                    // A camera that was chosen and is unplugged now.
                    if !island.mirrorCamera.isEmpty, !Self.cameras.contains(where: { $0.uniqueID == island.mirrorCamera }) {
                        Text(island.mirrorCamera).tag(island.mirrorCamera)
                    }
                }
                .labelsHidden()
                Text(L10n.Island.mirrorCameraCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .keepAwake:
            TimeChoicesEditor(
                seconds: Binding(get: { island.keepAwakeMinutes.map { $0 * 60 } },
                                 set: { island.keepAwakeMinutes = IslandSettings.tidyMinutes($0.map { $0 / 60 }) }),
                units: [.minutes, .hours],
                range: (IslandSettings.minuteChoiceRange.lowerBound * 60)...(IslandSettings.minuteChoiceRange.upperBound * 60),
                caption: L10n.Island.timesCaption(IslandSettings.maxMinuteChoices),
                tidy: { IslandSettings.tidyMinutes($0.map { $0 / 60 }).map { $0 * 60 } }
            )
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Island.awakeWarning).font(.caption).foregroundStyle(.secondary)
                Picker(L10n.Island.awakeWarning, selection: $island.keepAwakeWarning) {
                    ForEach(IslandSettings.keepAwakeWarnings, id: \.self) { seconds in
                        Text(seconds == 0 ? L10n.Island.awakeWarningOff : TimeChoice.label(seconds: seconds)).tag(seconds)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(L10n.Island.awakeWarningCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .timer:
            TimeChoicesEditor(
                seconds: $island.timerSeconds,
                units: [.seconds, .minutes, .hours],
                range: IslandSettings.secondChoiceRange,
                caption: L10n.Island.timerTimesCaption(IslandSettings.maxMinuteChoices),
                tidy: IslandSettings.tidySeconds
            )
        case .shelf:
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Island.shelfDrop).font(.caption).foregroundStyle(.secondary)
                Picker(L10n.Island.shelfDrop, selection: $island.shelfMode) {
                    ForEach(IslandShelfMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(island.shelfMode.caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .features:
            VStack(alignment: .leading, spacing: 6) {
                Stepper(value: $island.featuresColumns, in: IslandSettings.featuresColumnsRange) {
                    HStack {
                        Text(L10n.Island.featuresColumns)
                        Spacer()
                        Text("\(island.featuresColumns)").monospacedDigit()
                    }
                }
                Text(L10n.Island.featuresHolds(island.kinds(in: .features).count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        default:
            Text(L10n.Island.noSettings)
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }
}

/// The times a quick action offers: each as a chip that a click on × removes, and a field
/// to add one.
/// The times a feature offers, in seconds: chips to remove, and an amount with a unit
/// to add one.
private struct TimeChoicesEditor: View {
    @Binding var seconds: [Int]
    let units: [TimeChoice.Unit]
    let range: ClosedRange<Int>
    let caption: String
    let tidy: ([Int]) -> [Int]
    @State private var entry = ""
    @State private var unit: TimeChoice.Unit = .minutes

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Island.timesHeader).font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(seconds, id: \.self) { value in
                    HStack(spacing: 4) {
                        Text(TimeChoice.label(seconds: value)).font(.caption).monospacedDigit().lineLimit(1)
                        Button {
                            seconds.removeAll { $0 == value }
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .disabled(seconds.count == 1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(.quaternary))
                }
            }
            HStack(spacing: 6) {
                TextField(L10n.Island.timesAmount, text: $entry, prompt: Text(L10n.Island.timesAmount))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 64)
                    .onSubmit(add)
                Picker(L10n.Island.timesUnit, selection: $unit) {
                    ForEach(units) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Button(L10n.Island.timesAdd, action: add)
                    .disabled(value == nil || seconds.count >= IslandSettings.maxMinuteChoices)
            }
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { if !units.contains(unit) { unit = units.first ?? .minutes } }
    }

    private var value: Int? {
        Int(entry.trimmingCharacters(in: .whitespaces)).flatMap { amount in
            let total = amount * unit.rawValue
            return range.contains(total) && !seconds.contains(total) ? total : nil
        }
    }

    private func add() {
        guard let value, seconds.count < IslandSettings.maxMinuteChoices else { return }
        seconds = tidy(seconds + [value])
        entry = ""
    }
}
