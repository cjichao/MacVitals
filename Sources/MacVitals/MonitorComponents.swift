import SwiftUI

struct ReadingRow: View {
    let label: String
    let value: String
    let palette: Palette
    var spacing: CGFloat = 8

    var body: some View {
        HStack(spacing: spacing) {
            Text(label)
                .foregroundStyle(palette.secondary)
                .fixedSize()
            Spacer(minLength: 0)
            Text(value)
                .fontDesign(.monospaced)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }
}
