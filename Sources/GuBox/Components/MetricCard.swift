import GuBoxKit
import SwiftUI

/// Card shell for a metric: title, a display style menu and the content.
struct MetricCard<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    @Binding var style: MetricDisplayStyle
    let supportedStyles: [MetricDisplayStyle]
    @ViewBuilder let content: (MetricDisplayStyle) -> Content

    var body: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    CardTitle(title: title, symbol: symbol, tint: tint)
                    Spacer()
                    if supportedStyles.count > 1 {
                        stylePicker
                    }
                }
                content(effectiveStyle)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    /// Falls back to the first supported style if a stored value no longer applies.
    private var effectiveStyle: MetricDisplayStyle {
        supportedStyles.contains(style) ? style : supportedStyles[0]
    }

    private var stylePicker: some View {
        Menu {
            Picker(L10n.Style.label, selection: $style) {
                ForEach(supportedStyles) { option in
                    Label(option.title, systemImage: option.symbol).tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: effectiveStyle.symbol)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.Style.label)
    }
}

/// Rounded card background used by every card in the app.
struct CardContainer<Content: View>: View {
    var minHeight: CGFloat = Layout.cardMinHeight
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(Layout.cardPadding)
            .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Layout.cardCornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Layout.cardCornerRadius)
                    .strokeBorder(Palette.cardBorder, lineWidth: 0.5)
            }
    }
}

struct CardTitle: View {
    let title: String
    let symbol: String
    let tint: Color

    var body: some View {
        Label {
            Text(title).font(.headline)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
    }
}
