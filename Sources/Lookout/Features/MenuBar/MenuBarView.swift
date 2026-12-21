import LookoutKit
import SwiftUI

/// Everything Lookout does in the menu bar, one tab per feature: system indicators,
/// collapsing other apps' icons, and (later) grouping them.
struct MenuBarView: View {
    @Environment(FeatureCatalog.self) private var catalog

    var body: some View {
        VStack(spacing: 0) {
            StartAtLoginRow(loginItem: catalog.loginItem(for: .menuBar), footer: L10n.Settings.openAtLoginFooter)
                .padding(.horizontal, 20)
                .padding(.top, 12)
            tabs
        }
    }

    private var tabs: some View {
        TabView {
            StatusItemSettingsView()
                .tabItem { Text(L10n.MenuBar.tabIndicators) }
                .navigationTitle(L10n.Section.menuBar)
            CollapseSettingsView()
                .tabItem { Text(L10n.MenuBar.tabCollapse) }
                .navigationTitle(L10n.Section.menuBar)
            GroupingPlaceholderView()
                .tabItem { Text(L10n.MenuBar.tabGrouping) }
                .navigationTitle(L10n.Section.menuBar)
        }
        .padding(.top, 8)
    }
}

/// A feature's own "start at login" switch, shown above its settings. Each feature app
/// starts at login on its own.
struct StartAtLoginRow: View {
    let loginItem: LoginItem
    let footer: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.Settings.openAtLogin)
                Text(loginItem.needsApproval ? L10n.Settings.openAtLoginApproval : footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle(L10n.Settings.openAtLogin, isOn: Binding(
                get: { loginItem.isEnabled },
                set: { loginItem.setEnabled($0) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }
}

/// Grouping other apps' icons is planned; this tab says so.
private struct GroupingPlaceholderView: View {
    var body: some View {
        ContentUnavailableView {
            Label(L10n.MenuBar.tabGrouping, systemImage: "square.stack.3d.up")
        } description: {
            Text(L10n.MenuBar.groupingSummary)
        } actions: {
            SoonBadge()
        }
    }
}

/// Hide the icons left of Lookout's divider behind an arrow.
private struct CollapseSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                Toggle(L10n.MenuBar.collapse, isOn: $settings.menuBarCollapseEnabled)
                Picker(L10n.MenuBar.autoCollapse, selection: $settings.menuBarAutoCollapse) {
                    ForEach(AutoCollapseDelay.allCases) { delay in
                        Text(delay.title).tag(delay)
                    }
                }
                .disabled(!settings.menuBarCollapseEnabled)
            } footer: {
                Text(L10n.MenuBar.collapseFooter)
                    .foregroundStyle(.secondary)
            }

            Section(L10n.MenuBar.howTo) {
                MenuBarDiagram()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                Text(L10n.MenuBar.howToSteps)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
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
