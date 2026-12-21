import AppKit
import LookoutCore
import LookoutKit
import SwiftUI

/// The Scroll page: Accessibility status, a direction per device and a place to try
/// it, with a settings panel on the right.
struct ScrollFeatureView: View {
    @Environment(AppSettings.self) private var settings
    @State private var devices: [PointingDeviceReader.Device] = []

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    AccessibilityStatusCard(feature: .scroll)
                    directions
                    ScrollTestArea()
                }
                .padding(20)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            Divider()
            ScrollSettingsPanel()
                .frame(width: 250)
        }
        .navigationTitle(L10n.Section.scroll)
        .onAppear { devices = PointingDeviceReader.connected() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            devices = PointingDeviceReader.connected()
        }
    }

    private var directions: some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 8) {
            DeviceDirectionRow(
                symbol: "computermouse",
                title: L10n.Scroll.mouse,
                caption: mouseCaption,
                direction: $settings.scroll.mouse
            )
            DeviceDirectionRow(
                symbol: "rectangle.and.hand.point.up.left",
                title: L10n.Scroll.trackpad,
                caption: trackpadCaption,
                direction: $settings.scroll.trackpad
            )
            Text(L10n.Scroll.directionsFooter)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var mouseCaption: String {
        let names = devices.filter { $0.kind == .mouse }.map(\.name)
        return names.isEmpty ? L10n.Scroll.noMouse : names.joined(separator: ", ")
    }

    private var trackpadCaption: String {
        let names = devices.filter { $0.kind == .trackpad }.map(\.name)
        return (names + [L10n.Scroll.trackpadCaption]).joined(separator: ". ")
    }
}

/// One device: icon, name, what is connected, and its direction.
private struct DeviceDirectionRow: View {
    let symbol: String
    let title: String
    let caption: String
    @Binding var direction: ScrollDirection

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Picker(title, selection: $direction) {
                ForEach(ScrollDirection.allCases) { direction in
                    Text(direction.title).tag(direction)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .padding(12)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Whether the feature's helper has Accessibility access, and how to give it.
struct AccessibilityStatusCard: View {
    @Environment(FeatureCatalog.self) private var catalog
    let feature: LookoutFeature

    var body: some View {
        switch catalog.accessibility[feature] {
        case true?:
            Label(L10n.Scroll.accessGranted, systemImage: "checkmark.shield")
                .foregroundStyle(.green)
                .font(.callout)
        case false?:
            needsAccess
        case nil:
            Label(L10n.Scroll.accessChecking, systemImage: "shield")
                .foregroundStyle(.secondary)
                .font(.callout)
        }
    }

    private var needsAccess: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L10n.Scroll.accessTitle, systemImage: "exclamationmark.shield")
                .font(.headline)
                .foregroundStyle(.orange)
            Text(L10n.Scroll.accessNeeded)
                .fixedSize(horizontal: false, vertical: true)
            Text(L10n.Scroll.accessSteps)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L10n.Scroll.accessRequest) { catalog.requestAccessibility(for: feature) }
                    .buttonStyle(.borderedProminent)
                Button(L10n.Scroll.accessOpenSettings) {
                    NSWorkspace.shared.open(FeaturePermission.accessibilitySettingsURL)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.orange.opacity(0.35), lineWidth: 0.5) }
    }
}

/// Lines to scroll through with each device.
private struct ScrollTestArea: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.Scroll.testArea)
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(1...60, id: \.self) { number in
                        Text(L10n.Scroll.testLine(number))
                            .monospacedDigit()
                            .foregroundStyle(number.isMultiple(of: 10) ? .primary : .secondary)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 180)
            .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

/// The right-hand panel of the Scroll page.
private struct ScrollSettingsPanel: View {
    @Environment(AppSettings.self) private var settings
    @Environment(FeatureCatalog.self) private var catalog

    var body: some View {
        @Bindable var settings = settings
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PanelHeader(L10n.Section.scroll)
                StartAtLoginControl(loginItem: catalog.loginItem(for: .scroll), caption: L10n.Scroll.startAtLoginCaption)
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: $settings.scroll.reverseHorizontal) {
                        Text(L10n.Scroll.reverseHorizontal)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    PanelCaption(L10n.Scroll.reverseHorizontalCaption)
                }
            }
            .padding(14)
        }
        .background(.quaternary.opacity(0.25))
    }
}
