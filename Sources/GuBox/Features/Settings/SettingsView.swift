import GuBoxKit
import SwiftUI

/// App-wide settings. Each feature keeps its own settings on its own page.
/// Used both in the dashboard and in the ⌘, Settings window.
struct SettingsView: View {
    var body: some View {
        GeneralSettingsView()
            .padding(.top, 8)
            .navigationTitle(L10n.Section.settings)
    }
}

struct GeneralSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(UpdateCenter.self) private var updates

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section(L10n.Settings.appearance) {
                Picker(L10n.Settings.appearance, selection: $settings.appearance) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Section {
                Picker(L10n.Settings.refreshInterval, selection: $settings.refreshInterval) {
                    ForEach(RefreshInterval.allCases) { interval in
                        Text(interval.title).tag(interval)
                    }
                }
                Picker(L10n.Settings.temperatureUnit, selection: $settings.temperatureUnit) {
                    ForEach(TemperatureUnit.allCases) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text(L10n.Settings.monitoring)
            } footer: {
                Text(L10n.Settings.refreshIntervalFooter)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent(L10n.Settings.language, value: currentLanguageName)
            } footer: {
                Text(L10n.Settings.languageFooter)
                    .foregroundStyle(.secondary)
            }

            Section(L10n.Updates.title) {
                LabeledContent(L10n.Updates.version(updates.version)) {
                    HStack {
                        if let updateStatus {
                            Text(updateStatus)
                                .foregroundStyle(.secondary)
                        }
                        if updates.isEnabled {
                            Button(L10n.Updates.checkNow) { Task { await updates.check() } }
                        }
                    }
                }
            }

            UninstallSection()
        }
        .formStyle(.grouped)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    private var updateStatus: String? {
        switch updates.checkResult {
        case .checking: L10n.Updates.checking
        case .upToDate: L10n.Updates.upToDate
        case .failed: L10n.Updates.checkFailed
        case nil: updates.availableVersion.map(L10n.Updates.availableShort)
        }
    }

    private var currentLanguageName: String {
        let code = ResourceBundle.current.preferredLocalizations.first ?? "en"
        return Locale.current.localizedString(forIdentifier: code) ?? code
    }
}
