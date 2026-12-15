import LookoutKit
import SwiftUI

/// Circular gauge for a 0...1 value with the percentage in the middle.
struct RingGauge: View {
    let value: Double
    let tint: Color
    var lineWidth: CGFloat = 10

    var body: some View {
        ZStack {
            Circle()
                .stroke(Palette.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(Formatters.percent(clamped))
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit()
        }
        .padding(lineWidth / 2)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Formatters.percent(clamped))
    }

    private var clamped: Double { min(max(value, 0), 1) }
}
