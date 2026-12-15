import LookoutKit
import SwiftUI

/// One colored part of a `BarMeter`.
struct BarSegment: Identifiable {
    let id: String
    let label: String
    let value: Double
    let tint: Color
    var detail: String?
}

/// Horizontal stacked bar with a legend underneath. Values are fractions of the whole bar.
struct BarMeter: View {
    let segments: [BarSegment]
    var height: CGFloat = 10
    var showsLegend = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(segments) { segment in
                        Rectangle()
                            .fill(segment.tint)
                            .frame(width: max(0, proxy.size.width * clamp(segment.value) - 2))
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.track)
                .clipShape(RoundedRectangle(cornerRadius: height / 2))
            }
            .frame(height: height)

            if showsLegend {
                legend
            }
        }
    }

    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { legendItems }
            VStack(alignment: .leading, spacing: 4) { legendItems }
        }
        .font(.caption)
    }

    @ViewBuilder
    private var legendItems: some View {
        ForEach(segments) { segment in
            HStack(spacing: 5) {
                Circle().fill(segment.tint).frame(width: 7, height: 7)
                Text(segment.label).foregroundStyle(.secondary)
                if let detail = segment.detail {
                    Text(detail).monospacedDigit()
                }
            }
        }
    }

    private func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }
}
