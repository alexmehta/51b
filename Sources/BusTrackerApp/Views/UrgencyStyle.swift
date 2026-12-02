import BusTrackerCore
import SwiftUI

enum UrgencyStyle {
    static func swiftUIColor(for level: UrgencyLevel) -> Color {
        switch level {
        case .normal:
            return .primary
        case .tooClose:
            return .secondary
        case .urgent:
            return Color(nsColor: .systemRed)
        case .soon:
            return Color(nsColor: .systemOrange)
        case .calm:
            return Color(nsColor: .systemGreen)
        }
    }

    static func nsColor(for level: UrgencyLevel) -> NSColor {
        switch level {
        case .normal:
            return .labelColor
        case .tooClose:
            return .tertiaryLabelColor
        case .urgent:
            return .systemRed
        case .soon:
            return .systemOrange
        case .calm:
            return .systemGreen
        }
    }
}

struct RouteBadge: View {
    let route: String
    var fontSize: CGFloat = 10

    var body: some View {
        Text(route)
            .font(.system(size: fontSize, weight: .bold, design: .rounded))
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Color.accentColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 0.6)
            )
            .fixedSize(horizontal: true, vertical: true)
    }
}
