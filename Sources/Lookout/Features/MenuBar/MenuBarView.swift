import LookoutKit
import SwiftUI

/// Everything Lookout does in the menu bar, on one page: a live preview, then the
/// items, the selected item's options, and a settings panel on the right with start at
/// login, collapse and how the items are laid out.
struct MenuBarView: View {
    var body: some View {
        StatusItemSettingsView {
            MenuBarSettingsPanel()
        }
        .navigationTitle(L10n.Section.menuBar)
    }
}

/// The right-hand panel of the Menu bar page.
private struct MenuBarSettingsPanel: View {
    @Environment(FeatureCatalog.self) private var catalog

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PanelHeader(L10n.Section.menuBar)
                StartAtLoginControl(loginItem: catalog.loginItem(for: .menuBar), caption: L10n.Settings.openAtLoginFooter)
                CollapseControls()
                Divider()
                PanelHeader(L10n.MenuBar.items)
                StatusItemLayoutControls()
            }
            .padding(14)
        }
        .background(.quaternary.opacity(0.25))
    }
}

/// A section title in a settings panel.
struct PanelHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }
}

/// A short explanation under a control in a settings panel.
struct PanelCaption: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A feature's own "start at login" switch. Each feature app starts at login on its own.
struct StartAtLoginControl: View {
    let loginItem: LoginItem
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(
                get: { loginItem.isEnabled },
                set: { loginItem.setEnabled($0) }
            )) {
                Text(L10n.Settings.openAtLogin)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            PanelCaption(loginItem.needsApproval ? L10n.Settings.openAtLoginApproval : caption)
        }
    }
}

/// Hide the icons left of Lookout's divider behind an arrow. How to choose what hides
/// is behind the info button.
private struct CollapseControls: View {
    @Environment(AppSettings.self) private var settings
    @State private var showsHowTo = false

    var body: some View {
        @Bindable var settings = settings

        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $settings.menuBarCollapseEnabled) {
                HStack(spacing: 4) {
                    Text(L10n.MenuBar.collapse)
                    infoButton
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            PanelCaption(L10n.MenuBar.collapseCaption)
            HStack {
                Text(L10n.MenuBar.autoCollapse)
                Spacer()
                Picker(L10n.MenuBar.autoCollapse, selection: $settings.menuBarAutoCollapse) {
                    ForEach(AutoCollapseDelay.allCases) { delay in
                        Text(delay.title).tag(delay)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            .disabled(!settings.menuBarCollapseEnabled)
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
        .popover(isPresented: $showsHowTo, arrowEdge: .leading) {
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
