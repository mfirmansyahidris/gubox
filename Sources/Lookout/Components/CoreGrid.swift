import LookoutKit
import SwiftUI

/// Heat grid with one cell per logical core. Darker cells are busier.
struct CoreGrid: View {
    let values: [Double]
    let tint: Color

    private let columns = [GridItem(.adaptive(minimum: 18, maximum: 28), spacing: 4)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
            ForEach(values.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: 3)
                    .fill(tint.opacity(0.12 + 0.88 * min(max(values[index], 0), 1)))
                    .frame(height: 16)
                    .help("\(index + 1): \(Formatters.percent(values[index]))")
            }
        }
    }
}
