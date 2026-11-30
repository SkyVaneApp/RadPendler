import SwiftUI

/// Ein Hinweis aus `FeatureHints`, als schmale Karte über den Verkehrsmitteln:
/// Zeichen, Titel, ein Satz, ein Knopf und das Kreuz. Klein genug, dass die Karte
/// darüber kaum Platz verliert.
struct FeatureHintCard: View {
    let hint: FeatureHint
    var onAction: () -> Void
    var onClose: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: hint.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(hint == .heatmap ? AnyShapeStyle(LinearGradient(colors: [.yellow, .orange, .red],
                                                                                startPoint: .bottom, endPoint: .top))
                                                  : AnyShapeStyle(Theme.accent))
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.accent.opacity(0.14)))
            VStack(alignment: .leading, spacing: 1) {
                Text(hint.title).font(.system(.subheadline, design: .rounded, weight: .semibold))
                Text(hint.text)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let action = hint.action {
                Button(action, action: onAction)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .font(.system(.caption, design: .rounded, weight: .semibold))
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Hinweis schließen"))
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .card()
        .accessibilityElement(children: .contain)
    }
}
