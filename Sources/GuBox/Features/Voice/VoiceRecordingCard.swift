import GuBoxKit
import SwiftUI

/// Records the voice tone after tone, like a finger that is laid on a reader from several
/// sides: the print fills up with each one.
struct VoiceRecordingCard: View {
    let recording: VoiceRecording

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 20) {
                Fingerprint(recording: recording)
                    .frame(width: 140, height: 140)
                VStack(alignment: .leading, spacing: 4) {
                    caption(L10n.Voice.toneCount(recording.tone.rawValue + 1, VoiceTone.allCases.count))
                    Text(recording.tone.prompt)
                        .font(.headline)
                    Text(recording.tone.hint)
                        .foregroundStyle(.secondary)
                    ProgressView(value: recording.progress)
                        .padding(.vertical, 4)
                    advice
                    HStack {
                        Button(L10n.Voice.cancel) { VoiceCommand.cancelRecording.send() }
                        if recording.tone != .normal {
                            Button(L10n.Voice.skipTone) { VoiceCommand.skipTone.send() }
                        }
                    }
                    .padding(.top, 4)
                }
                ToneScale(tone: recording.tone, offset: recording.offset)
                    .frame(width: 80, height: 150)
            }
            HStack(alignment: .top, spacing: 8) {
                ForEach(VoiceTone.allCases, id: \.self, content: step)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
    }

    private var advice: some View {
        let range = recording.tone.range
        let (text, isGood): (String, Bool) = switch recording.offset {
        case nil: (L10n.Voice.recordingPause, false)
        case let offset? where recording.tone == .normal || range.contains(offset): (L10n.Voice.toneGood, true)
        case let offset?: (offset < range.lowerBound ? L10n.Voice.toneTooLow : L10n.Voice.toneTooHigh, false)
        }
        return Text(text)
            .font(.caption)
            .foregroundStyle(isGood ? AnyShapeStyle(.green) : recording.offset == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
    }

    private func step(_ tone: VoiceTone) -> some View {
        let isDone = recording.finished.contains(tone), isNow = tone == recording.tone
        return VStack(alignment: .leading, spacing: 6) {
            Capsule()
                .fill(isDone ? AnyShapeStyle(.green) : isNow ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                .frame(height: 3)
            HStack(spacing: 4) {
                if isDone { Image(systemName: "checkmark") }
                Text(tone.name)
            }
            .font(.caption)
            .foregroundStyle(isNow ? .primary : .secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

private extension VoiceTone {
    var name: String {
        switch self {
        case .normal: L10n.Voice.toneNormal
        case .higher: L10n.Voice.toneHigher
        case .high: L10n.Voice.toneHigh
        case .lower: L10n.Voice.toneLower
        }
    }

    var prompt: String {
        switch self {
        case .normal: L10n.Voice.toneNormalPrompt
        case .higher: L10n.Voice.toneHigherPrompt
        case .high: L10n.Voice.toneHighPrompt
        case .lower: L10n.Voice.toneLowerPrompt
        }
    }

    var hint: String {
        switch self {
        case .normal: L10n.Voice.toneNormalHint
        case .higher: L10n.Voice.toneHigherHint
        case .high: L10n.Voice.toneHighHint
        case .lower: L10n.Voice.toneLowerHint
        }
    }
}

/// Two ridges for each tone, from the middle outwards.
private struct Fingerprint: View {
    let recording: VoiceRecording

    var body: some View {
        ZStack {
            ForEach(0..<2 * VoiceTone.allCases.count, id: \.self) { index in
                Ridge(index: index)
                    .stroke(.quaternary, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                Ridge(index: index)
                    .trim(from: 0, to: filled(index))
                    .stroke(.tint, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .opacity(filled(index) > 0 ? 1 : 0)
            }
        }
        .animation(.linear(duration: 0.25), value: recording.progress)
        .accessibilityHidden(true)
    }

    private func filled(_ index: Int) -> Double {
        let tone = VoiceTone.allCases[index / 2]
        if recording.finished.contains(tone) { return 1 }
        return tone == recording.tone ? min(1, max(0, recording.progress * 2 - Double(index % 2))) : 0
    }

    private struct Ridge: Shape {
        let index: Int

        func path(in rect: CGRect) -> Path {
            let count = Double(2 * VoiceTone.allCases.count), share = 0.16 + 0.84 * Double(index) / (count - 1)
            // Open at the bottom, and filled from there clockwise.
            var path = Path()
            path.addArc(
                center: CGPoint(x: rect.midX, y: rect.midY), radius: (min(rect.width, rect.height) / 2 - 2) * share,
                startAngle: .degrees(110), endAngle: .degrees(70), clockwise: false
            )
            return path
        }
    }
}

/// The tone now, next to the one that is asked for.
private struct ToneScale: View {
    let tone: VoiceTone
    let offset: Double?

    private static let shown = -8.0...16.0

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let top = y(tone.range.upperBound, height), bottom = y(tone.range.lowerBound, height)
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(.quaternary)
                    .frame(width: 4, height: height)
                    .offset(x: 8)
                RoundedRectangle(cornerRadius: 4)
                    .fill(.tint.opacity(0.3))
                    .frame(width: 16, height: bottom - top)
                    .offset(x: 2, y: top)
                if let offset {
                    let isGood = tone == .normal || tone.range.contains(offset)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(isGood ? .green : .orange)
                            .frame(width: 12, height: 12)
                        Text(L10n.Voice.toneYou)
                            .font(.caption)
                    }
                    .frame(height: 14)
                    .offset(x: 4, y: y(offset, height) - 7)
                    .animation(.linear(duration: 0.25), value: offset)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func y(_ offset: Double, _ height: Double) -> Double {
        let share = (offset - Self.shown.lowerBound) / (Self.shown.upperBound - Self.shown.lowerBound)
        return height * (1 - min(1, max(0, share)))
    }
}
