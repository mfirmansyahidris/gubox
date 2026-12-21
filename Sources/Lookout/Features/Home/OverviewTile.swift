import LookoutKit
import SwiftUI

/// Compact live metric on the home page: value, caption and a small graph.
struct OverviewTile: View {
    let title: String
    let symbol: String
    let tint: Color
    let value: String
    let caption: String
    let series: [SparklineSeries]
    let maximum: Double?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CardContainer(minHeight: 150) {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(title: title, symbol: symbol, tint: tint)
                    Text(value)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(caption)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Sparkline(series: series, maximum: maximum)
                        .frame(height: 36)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: Layout.cardCornerRadius))
        }
        .buttonStyle(.plain)
    }
}

/// Home page tile that opens a feature.
struct FeatureTile: View {
    let section: AppSection
    var isInstalled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CardContainer(minHeight: 130) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: section.symbol)
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !section.isAvailable {
                            SoonBadge()
                        } else if !isInstalled {
                            SoonBadge(text: L10n.Sidebar.notInstalledBadge)
                        }
                    }
                    Text(section.title).font(.headline)
                    Text(section.summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: Layout.cardCornerRadius))
        }
        .buttonStyle(.plain)
    }
}
