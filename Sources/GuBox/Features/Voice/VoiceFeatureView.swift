import AppKit
import GuBoxKit
import SwiftUI

/// The Voice page: three steps the first time, then how the voice is recognised, live, with a
/// settings panel on the right.
struct VoiceFeatureView: View {
    @State private var model = VoicePageModel()

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                    if model.isReady {
                        // In sight while it asks for something.
                        if model.status.isRecording { VoiceRecordCard(model: model) }
                        VoiceLiveCards(model: model)
                        if !model.status.isRecording { VoiceRecordCard(model: model) }
                        Text(L10n.Voice.hint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        microphoneStep
                        driverStep
                        VoiceRecordCard(model: model)
                            .disabled(model.status.microphone != .allowed)
                    }
                    VoiceUninstallCard()
                }
                .padding(20)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            if model.isReady {
                Divider()
                VoiceSettingsPanel(microphones: model.microphones)
                    .frame(width: 250)
            }
        }
        .navigationTitle(L10n.Section.voice)
        .onAppear { model.appear() }
        .onDisappear { model.disappear() }
    }

    private var problem: String? {
        switch model.status.problem {
        case .noMicrophone: L10n.Voice.problemNoMicrophone
        case .models: L10n.Voice.problemModels
        case nil: nil
        }
    }

    private var microphoneStep: some View {
        let isDenied = model.status.microphone == .denied
        return VoiceCard(
            symbol: "mic", isDone: model.status.microphone == .allowed, title: L10n.Voice.stepMicrophone,
            caption: isDenied ? L10n.Voice.stepMicrophoneDenied : L10n.Voice.stepMicrophoneDetail
        ) {
            if isDenied {
                Button(L10n.Voice.openSettings) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                }
            } else if model.status.microphone == .notAsked {
                Button(L10n.Voice.allow) { VoiceCommand.requestMicrophone.send() }
            }
        }
    }

    private var driverStep: some View {
        VoiceCard(
            symbol: "waveform.badge.plus", isDone: model.driver == .installed, title: L10n.Voice.stepDriver,
            caption: model.driverFailed ? L10n.Voice.driverFailed
                : model.driver == .outdated ? L10n.Voice.stepDriverOutdated : L10n.Voice.stepDriverDetail
        ) {
            if model.isChangingDriver {
                ProgressView().controlSize(.small)
            } else if model.driver != .installed {
                Button(model.driver == .outdated ? L10n.Voice.update : L10n.Voice.install) { Task { await model.changeDriver() } }
            }
        }
    }
}

/// One row: icon or a tick, title, caption and what to do.
private struct VoiceCard<Action: View>: View {
    let symbol: String
    var isDone = false
    let title: String
    let caption: String
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isDone ? "checkmark.circle" : symbol)
                .font(.title2)
                .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            action
        }
        .padding(12)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Records the user's voice, the first time and again later.
private struct VoiceRecordCard: View {
    let model: VoicePageModel
    @State private var isAsking = false

    var body: some View {
        let status = model.status
        if status.isRecording {
            VoiceRecordingCard(recording: model.recording)
        } else {
            VoiceCard(symbol: "person.wave.2", isDone: status.hasVoice, title: L10n.Voice.yourVoice, caption: caption) {
                if status.hasVoice { Button(L10n.Voice.deleteVoice) { isAsking = true } }
                Button(status.hasVoice ? L10n.Voice.recordAgain : L10n.Voice.record) { model.startRecording() }
            }
            .alert(L10n.Voice.deleteVoiceTitle, isPresented: $isAsking) {
                Button(L10n.Voice.deleteVoiceConfirm, role: .destructive) { VoiceCommand.forgetVoice.send() }
                Button(L10n.Removal.cancel, role: .cancel) {}
            } message: {
                Text(L10n.Voice.deleteVoiceDetail)
            }
        }
    }

    private var caption: String {
        guard model.status.hasVoice else { return L10n.Voice.yourVoiceMissing }
        return model.status.tones < VoiceTone.allCases.count ? L10n.Voice.yourVoiceFewTones : L10n.Voice.yourVoiceSaved
    }
}

/// Takes Voice off this Mac, with the driver, the permission and the saved voice.
private struct VoiceUninstallCard: View {
    @Environment(AppSettings.self) private var settings
    @Environment(FeatureCatalog.self) private var catalog
    @State private var isAsking = false
    @State private var isWorking = false
    @State private var hasFailed = false

    var body: some View {
        VoiceCard(symbol: "trash", title: L10n.Voice.uninstall, caption: hasFailed ? L10n.Voice.uninstallFailed : L10n.Voice.uninstallCaption) {
            if isWorking {
                ProgressView().controlSize(.small)
            } else {
                Button(L10n.Voice.uninstallButton) { isAsking = true }
            }
        }
        .alert(L10n.Voice.uninstallTitle, isPresented: $isAsking) {
            Button(L10n.Voice.uninstallConfirm, role: .destructive) { Task { await uninstall() } }
            Button(L10n.Removal.cancel, role: .cancel) {}
        } message: {
            Text(L10n.Voice.uninstallDetail)
        }
    }

    private func uninstall() async {
        isWorking = true
        hasFailed = !(await catalog.uninstallVoice())
        if !hasFailed { settings.reload() }
        isWorking = false
    }
}

/// The right-hand panel of the Voice page.
private struct VoiceSettingsPanel: View {
    @Environment(AppSettings.self) private var settings
    @Environment(FeatureCatalog.self) private var catalog
    let microphones: [AudioInputs.Input]

    var body: some View {
        @Bindable var settings = settings
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PanelHeader(L10n.Section.voice)
                StartAtLoginControl(loginItem: catalog.loginItem(for: .voice), caption: L10n.Voice.startAtLoginCaption)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Voice.microphone)
                    Picker(L10n.Voice.microphone, selection: $settings.voice.microphone) {
                        Text(L10n.Voice.microphoneAuto).tag(String?.none)
                        ForEach(microphones) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .labelsHidden()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: $settings.voice.onlyMyVoice) {
                        Text(L10n.Voice.onlyMyVoice)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    PanelCaption(L10n.Voice.onlyMyVoiceCaption)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: $settings.voice.reducesNoise) {
                        Text(L10n.Voice.reduceNoise)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    PanelCaption(L10n.Voice.reduceNoiseCaption)
                    if settings.voice.reducesNoise {
                        HStack {
                            Text(L10n.Voice.noiseStrength)
                            Spacer()
                            Text("\(Int((settings.voice.noiseStrength * 100).rounded()))%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 6)
                        Slider(value: $settings.voice.noiseStrength, in: VoiceSettings.noiseStrengthRange)
                            .controlSize(.small)
                            .accessibilityLabel(L10n.Voice.noiseStrength)
                        PanelCaption(L10n.Voice.noiseStrengthCaption)
                    }
                }
            }
            .padding(14)
        }
        .background(.quaternary.opacity(0.25))
    }
}
