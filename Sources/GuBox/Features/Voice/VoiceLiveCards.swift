import AppKit
import GuBoxKit
import SwiftUI

/// How a voice is recognised, live: the spectrum of the sound, the voice in it next to the
/// saved one, and how well they match. Blue passes, gray is muted.
struct VoiceLiveCards: View {
    @Environment(AppSettings.self) private var settings
    let model: VoicePageModel

    var body: some View {
        card {
            header
            VStack(alignment: .leading, spacing: 4) {
                caption(L10n.Voice.spectrum)
                SpectrumPicture(frames: frames)
                    .frame(height: 110)
                HStack {
                    caption(L10n.Voice.spectrumStart)
                    Spacer()
                    caption(L10n.Voice.spectrumEnd)
                }
            }
        }
        if settings.voice.onlyMyVoice {
            card {
                VStack(alignment: .leading, spacing: 4) {
                    caption(L10n.Voice.savedVoice)
                    FeatureStrip(values: model.compared?.saved ?? [])
                }
                VStack(alignment: .leading, spacing: 4) {
                    caption(L10n.Voice.heardNow)
                    FeatureStrip(values: model.frames.last?.frame.heard ?? [])
                }
            }
            matchCard
        }
    }

    private var frames: [VoicePageModel.Entry] {
        settings.voice.onlyMyVoice ? model.frames(limit: settings.voice.matching) : model.frames
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(state)
                    .font(.headline)
                Spacer()
                if model.status.isTesting {
                    Button(L10n.Voice.stopTest) { VoiceCommand.stopTest.send() }
                } else if model.status.isPlaying {
                    Button(L10n.Voice.stopTest) { VoiceCommand.stopPlaying.send() }
                } else {
                    if model.status.hasTest {
                        Button(L10n.Voice.playAgain) { VoiceCommand.playTest.send() }
                    }
                    if !model.status.isInUse {
                        Button(L10n.Voice.test) { model.startTest() }
                    }
                }
            }
            if !model.status.isInUse { caption(L10n.Voice.testCaption) }
        }
    }

    private var matchCard: some View {
        @Bindable var settings = settings
        return card {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    caption(L10n.Voice.match)
                    Spacer()
                    Text(model.frames.last?.frame.likeness.map(percent) ?? "–")
                        .monospacedDigit()
                }
                MatchLine(frames: frames, limit: settings.voice.matching, label: L10n.Voice.limit(percent(settings.voice.matching)))
                    .frame(height: 100)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(L10n.Voice.matching)
                    caption(L10n.Voice.relaxed)
                    Slider(value: $settings.voice.matching, in: VoiceSettings.matchingRange)
                        .controlSize(.small)
                        .accessibilityLabel(L10n.Voice.matching)
                    caption(L10n.Voice.strict)
                }
                HStack {
                    caption(L10n.Voice.matchingCaption)
                    Spacer()
                    Button(L10n.Voice.reset) { settings.voice.matching = VoiceSettings.defaultMatching }
                        .controlSize(.small)
                        .disabled(settings.voice.matching == VoiceSettings.defaultMatching)
                }
            }
        }
    }

    private var state: String {
        if model.status.isPlaying { return L10n.Voice.playing }
        guard model.isLive else { return L10n.Voice.idle }
        if !settings.voice.onlyMyVoice { return L10n.Voice.everyone }
        guard let last = model.frames.last?.frame, last.isSpeech else { return L10n.Voice.quiet }
        return last.passed ? L10n.Voice.passing : L10n.Voice.muted
    }

    private func percent(_ share: Double) -> String { "\(Int((max(0, share) * 100).rounded()))%" }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Low tones at the bottom, the newest sound on the right. One small picture, stretched, so
/// that thousands of tones cost no more than an image.
private struct SpectrumPicture: View {
    let frames: [VoicePageModel.Entry]

    var body: some View {
        Canvas { context, size in
            guard let picture = Self.picture(of: frames.map(\.frame)) else { return }
            context.draw(Image(decorative: picture, scale: 1), in: CGRect(origin: .zero, size: size))
        }
        .accessibilityHidden(true)
    }

    private static func picture(of frames: [VoiceFrame]) -> CGImage? {
        let width = VoicePageModel.shown * VoiceFrame.columns, height = VoiceFrame.bands
        let passed = parts(of: .controlAccentColor), muted = parts(of: .systemGray)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let first = width - frames.count * VoiceFrame.columns
        for (index, frame) in frames.enumerated() where frame.spectrum.count == VoiceFrame.columns * height {
            let color = frame.passed ? passed : muted
            for (offset, loudness) in frame.spectrum.enumerated() {
                let x = first + index * VoiceFrame.columns + offset / height, y = height - 1 - offset % height
                let pixel = (y * width + x) * 4, alpha = Double(loudness)
                for part in 0..<3 { pixels[pixel + part] = UInt8(color[part] * alpha) }
                pixels[pixel + 3] = loudness
            }
        }
        guard let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }

    private static func parts(of color: NSColor) -> [Double] {
        let color = color.usingColorSpace(.sRGB) ?? .gray
        return [color.redComponent, color.greenComponent, color.blueComponent].map { min(1, max(0, $0)) }
    }
}

/// A voice as a row of bars: stronger the further a number is from zero, blue above and orange
/// below. Alike rows are alike voices; a single bar means nothing.
private struct FeatureStrip: View {
    let values: [Int8]

    var body: some View {
        Canvas { context, size in
            let width = size.width / Double(VoiceFrame.features)
            for index in 0..<VoiceFrame.features {
                let value = index < values.count ? Double(values[index]) / 127 : 0
                let bar = CGRect(x: Double(index) * width, y: 0, width: width - 1, height: size.height)
                context.fill(Path(bar), with: .color((value < 0 ? Color.orange : .accentColor).opacity(0.08 + 0.92 * abs(value))))
            }
        }
        .frame(height: 30)
        .accessibilityHidden(true)
    }
}

/// The match over time, with the limit as a dashed line.
private struct MatchLine: View {
    let frames: [VoicePageModel.Entry]
    let limit: Double
    let label: String

    var body: some View {
        Canvas { context, size in
            func y(_ share: Double) -> Double { size.height - 4 - min(1, max(0, share)) * (size.height - 8) }
            let step = size.width / Double(VoicePageModel.shown - 1), first = VoicePageModel.shown - frames.count
            var dashes = Path()
            dashes.move(to: CGPoint(x: 0, y: y(limit)))
            dashes.addLine(to: CGPoint(x: size.width, y: y(limit)))
            context.stroke(dashes, with: .color(.secondary), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            context.draw(Text(label).font(.caption).foregroundStyle(.secondary), at: CGPoint(x: 0, y: y(limit) - 3), anchor: .bottomLeading)
            for index in frames.indices {
                guard let share = frames[index].frame.likeness else { continue }
                let point = CGPoint(x: Double(first + index) * step, y: y(share))
                // A pause leaves a gap; a moment alone is still a dot.
                let before = index > 0 ? frames[index - 1].frame.likeness : nil
                var line = Path()
                line.move(to: before.map { CGPoint(x: point.x - step, y: y($0)) } ?? point)
                line.addLine(to: point)
                context.stroke(
                    line, with: .color(frames[index].frame.passed ? .accentColor : .gray), style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )
            }
        }
        .accessibilityHidden(true)
    }
}
