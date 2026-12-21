import LookoutKit
import SwiftUI

/// Everything Lookout does in the menu bar, on one page: start at login and collapsing
/// other apps' icons as rows at the top, the system indicators below.
struct MenuBarView: View {
    @Environment(FeatureCatalog.self) private var catalog

    var body: some View {
        VStack(spacing: 8) {
            StartAtLoginRow(loginItem: catalog.loginItem(for: .menuBar), footer: L10n.Settings.openAtLoginFooter)
            CollapseRow()
            StatusItemSettingsView()
        }
        .padding(.top, 12)
        .navigationTitle(L10n.Section.menuBar)
    }
}

/// A compact settings row: title and caption on the left, controls on the right.
struct SettingRow<Accessory: View, Trailing: View>: View {
    let title: String
    let caption: String
    @ViewBuilder let accessory: () -> Accessory
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title)
                    accessory()
                }
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            trailing()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
    }
}

extension SettingRow where Accessory == EmptyView {
    init(title: String, caption: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.init(title: title, caption: caption, accessory: { EmptyView() }, trailing: trailing)
    }
}

/// A feature's own "start at login" switch, shown above its settings. Each feature app
/// starts at login on its own.
struct StartAtLoginRow: View {
    let loginItem: LoginItem
    let footer: String

    var body: some View {
        SettingRow(
            title: L10n.Settings.openAtLogin,
            caption: loginItem.needsApproval ? L10n.Settings.openAtLoginApproval : footer
        ) {
            Toggle(L10n.Settings.openAtLogin, isOn: Binding(
                get: { loginItem.isEnabled },
                set: { loginItem.setEnabled($0) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
        }
    }
}

/// Hide the icons left of Lookout's divider behind an arrow. How to choose what hides
/// is behind the info button.
private struct CollapseRow: View {
    @Environment(AppSettings.self) private var settings
    @State private var showsHowTo = false

    var body: some View {
        @Bindable var settings = settings

        SettingRow(
            title: L10n.MenuBar.collapse,
            caption: L10n.MenuBar.collapseCaption,
            accessory: { infoButton }
        ) {
            HStack(spacing: 10) {
                Text(L10n.MenuBar.autoCollapse)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker(L10n.MenuBar.autoCollapse, selection: $settings.menuBarAutoCollapse) {
                    ForEach(AutoCollapseDelay.allCases) { delay in
                        Text(delay.title).tag(delay)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .disabled(!settings.menuBarCollapseEnabled)
                Toggle(L10n.MenuBar.collapse, isOn: $settings.menuBarCollapseEnabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
        }
    }

    private var infoButton: some View {
        Button {
            showsHowTo.toggle()
        } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(L10n.MenuBar.howTo)
        .popover(isPresented: $showsHowTo, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.MenuBar.howTo).font(.headline)
                MenuBarDiagram()
                    .frame(maxWidth: .infinity)
                Text(L10n.MenuBar.howToSteps)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L10n.MenuBar.collapseFooter)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(width: 340)
        }
    }
}

/// A sketch of the menu bar: hidden icons, the divider, visible icons, the arrow.
private struct MenuBarDiagram: View {
    var body: some View {
        HStack(spacing: 10) {
            ForEach(["cloud", "person.2", "hammer"], id: \.self) { symbol in
                Image(systemName: symbol).foregroundStyle(.tertiary)
            }
            Capsule().frame(width: 2, height: 16).foregroundStyle(.secondary)
            ForEach(["gauge.with.dots.needle.67percent", "wifi"], id: \.self) { symbol in
                Image(systemName: symbol)
            }
            Image(systemName: "chevron.left").fontWeight(.semibold)
            Image(systemName: "battery.75percent")
        }
        .font(.system(size: 14))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar, in: RoundedRectangle(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.cardBorder, lineWidth: 0.5) }
    }
}
