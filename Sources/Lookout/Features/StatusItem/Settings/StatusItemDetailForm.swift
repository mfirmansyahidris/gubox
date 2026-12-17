import AppKit
import LookoutKit
import SwiftUI

/// All options for one metric in the menu bar item.
struct StatusItemDetailForm: View {
    @Environment(AppSettings.self) private var settings
    let metric: StatusMetric

    private var config: StatusItemConfig { settings.statusConfig(for: metric) }

    var body: some View {
        Form {
            Section(L10n.StatusItem.content) {
                Toggle(L10n.StatusItem.showLabel, isOn: binding(\.showsLabel))
                Toggle(L10n.StatusItem.showNumber, isOn: binding(\.showsNumber))
                Picker(L10n.StatusItem.visualization, selection: binding(\.visualization)) {
                    ForEach(metric.supportedVisualizations) { visualization in
                        Text(visualization.title).tag(visualization)
                    }
                }
            }

            if showsSwap {
                Section {
                    LabeledContent(L10n.StatusItem.swapLimit) {
                        HStack(spacing: 6) {
                            TextField(L10n.StatusItem.swapLimit, value: swapLimitBinding,
                                      format: .number.precision(.fractionLength(0...1)))
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                                .frame(width: 60)
                            Text(L10n.StatusItem.gigabytes)
                                .foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text(L10n.StatusItem.swapLimitFooter)
                        .foregroundStyle(.secondary)
                }
            }

            Section(L10n.StatusItem.display) {
                Picker(L10n.StatusItem.size, selection: binding(\.size)) {
                    ForEach(StatusItemSize.allCases) { size in
                        Text(size.title).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                Picker(L10n.StatusItem.textSize, selection: binding(\.textSize)) {
                    Text(L10n.StatusItem.textSizeAutomatic).tag(Int?.none)
                    ForEach(StatusItemConfig.textSizes, id: \.self) { size in
                        Text(L10n.StatusItem.points(size)).tag(Int?.some(size))
                    }
                }
                Picker(L10n.StatusItem.hover, selection: binding(\.hover)) {
                    ForEach(StatusHoverStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
            }

            Section {
                colorRow(L10n.StatusItem.numberColor, keyPath: \.numberColor, fallback: .labelColor)
                if metric.unit == .celsius {
                    Toggle(L10n.StatusItem.followsTemperature, isOn: binding(\.followsTemperature))
                }
                if !(metric.unit == .celsius && config.followsTemperature) {
                    colorRow(visualizationColorTitle, keyPath: \.visualizationColor,
                             fallback: PaletteColor.color(for: metric))
                }
                if metric.unit == .rate {
                    colorRow(metric == .network ? L10n.StatusItem.uploadColor : L10n.StatusItem.writeColor,
                             keyPath: \.secondaryColor, fallback: PaletteColor.secondary(for: metric))
                }
                if showsSwap {
                    colorRow(L10n.StatusItem.swapColor, keyPath: \.swapColor, fallback: PaletteColor.swap)
                    colorRow(L10n.StatusItem.swapOverlapColor, keyPath: \.swapOverlapColor,
                             fallback: PaletteColor.memorySwapOverlap)
                }
            } header: {
                Text(L10n.StatusItem.colors)
            } footer: {
                if metric.unit == .celsius, config.followsTemperature {
                    Text(L10n.StatusItem.followsTemperatureFooter)
                        .foregroundStyle(.secondary)
                }
            }

            Section(L10n.StatusItem.spacing) {
                marginRow(L10n.StatusItem.leadingMargin, keyPath: \.leadingMargin)
                marginRow(L10n.StatusItem.trailingMargin, keyPath: \.trailingMargin)
                marginRow(L10n.StatusItem.partSpacing, keyPath: \.partSpacing, range: StatusItemConfig.partSpacingRange)
            }

            Section {
                Toggle(L10n.StatusItem.warnAbove, isOn: binding(\.thresholdEnabled))
                thresholdValueRow
                ColorPicker(L10n.StatusItem.warningColor, selection: hexColorBinding(\.thresholdColor),
                            supportsOpacity: false)
            } header: {
                Text(L10n.StatusItem.threshold)
            } footer: {
                Text(thresholdFooter)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Button(L10n.StatusItem.reset) { settings.resetStatusConfig(for: metric) }
                    Spacer()
                    Button(L10n.StatusItem.removeItem, role: .destructive) { settings.removeStatusItem(metric) }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Rows

    private var visualizationColorTitle: String {
        switch metric {
        case .network: L10n.StatusItem.downloadColor
        case .diskActivity: L10n.StatusItem.readColor
        case .memory where showsSwap: L10n.StatusItem.memoryColor
        default: L10n.StatusItem.visualizationColor
        }
    }

    /// Every memory visualization also draws swap.
    private var showsSwap: Bool {
        metric == .memory && config.resolvedVisualization(for: metric) != .none
    }

    private var thresholdFooter: String {
        switch metric.unit {
        case .fraction: L10n.StatusItem.thresholdFooter
        case .rate: L10n.StatusItem.thresholdFooterRate
        case .celsius: L10n.StatusItem.thresholdFooterTemperature
        }
    }

    @ViewBuilder
    private var thresholdValueRow: some View {
        switch metric.unit {
        case .rate:
            Picker(L10n.StatusItem.thresholdValue, selection: binding(\.threshold)) {
                ForEach(StatusMetricUnit.rateThresholds, id: \.self) { rate in
                    Text(Formatters.compactRate(rate)).tag(rate)
                }
            }
        case .fraction:
            sliderRow(range: 0.05...1, step: 0.05, label: Formatters.percent(config.threshold))
        case .celsius:
            sliderRow(range: StatusMetricUnit.celsiusRange, step: 1,
                      label: L10n.StatusItem.celsius(Int(config.threshold.rounded())))
        }
    }

    private func sliderRow(range: ClosedRange<Double>, step: Double, label: String) -> some View {
        LabeledContent(L10n.StatusItem.thresholdValue) {
            HStack {
                Slider(value: binding(\.threshold), in: range, step: step)
                    .frame(width: 160)
                Text(label)
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }

    private func colorRow(_ title: String, keyPath: WritableKeyPath<StatusItemConfig, String?>,
                          fallback: NSColor) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                if config[keyPath: keyPath] != nil {
                    Button(L10n.StatusItem.useDefault) {
                        settings.updateStatusConfig(for: metric) { $0[keyPath: keyPath] = nil }
                    }
                    .controlSize(.small)
                } else {
                    Text(L10n.StatusItem.defaultColor)
                        .foregroundStyle(.secondary)
                }
                ColorPicker(title, selection: optionalColorBinding(keyPath, fallback: fallback), supportsOpacity: false)
                    .labelsHidden()
            }
        }
    }

    private func marginRow(_ title: String, keyPath: WritableKeyPath<StatusItemConfig, Double>,
                           range: ClosedRange<Double> = StatusItemConfig.marginRange) -> some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                Text(L10n.StatusItem.points(Int(config[keyPath: keyPath])))
                    .monospacedDigit()
                Stepper(title, value: binding(keyPath), in: range, step: 1)
                    .labelsHidden()
            }
        }
    }

    // MARK: - Bindings

    private var swapLimitBinding: Binding<Double> {
        Binding(
            get: { config.swapLimit },
            set: { value in
                let range = StatusItemConfig.swapLimitRange
                settings.updateStatusConfig(for: metric) {
                    $0.swapLimit = min(max(value, range.lowerBound), range.upperBound)
                }
            }
        )
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<StatusItemConfig, Value>) -> Binding<Value> {
        Binding(
            get: { config[keyPath: keyPath] },
            set: { value in settings.updateStatusConfig(for: metric) { $0[keyPath: keyPath] = value } }
        )
    }

    private func optionalColorBinding(_ keyPath: WritableKeyPath<StatusItemConfig, String?>,
                                      fallback: NSColor) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: config[keyPath: keyPath].flatMap(NSColor.init(hexString:)) ?? fallback) },
            set: { color in
                settings.updateStatusConfig(for: metric) { $0[keyPath: keyPath] = NSColor(color).hexString }
            }
        )
    }

    private func hexColorBinding(_ keyPath: WritableKeyPath<StatusItemConfig, String>) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: NSColor(hexString: config[keyPath: keyPath]) ?? .systemRed) },
            set: { color in
                guard let hex = NSColor(color).hexString else { return }
                settings.updateStatusConfig(for: metric) { $0[keyPath: keyPath] = hex }
            }
        )
    }
}
