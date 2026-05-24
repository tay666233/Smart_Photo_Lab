import SwiftUI

struct MetricTile: View {
    let value: String
    let label: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(.separator.opacity(0.35), lineWidth: 1)
        }
    }
}

struct StatusBadge: View {
    let status: PhotoReviewStatus

    var body: some View {
        Label(status.rawValue, systemImage: imageName)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(foreground)
            .background {
                Capsule(style: .continuous)
                    .fill(background)
            }
    }

    private var imageName: String {
        switch status {
        case .candidate:
            return "circle.dashed"
        case .keep:
            return "checkmark.circle.fill"
        case .trashed:
            return "trash.fill"
        }
    }

    private var foreground: Color {
        switch status {
        case .candidate:
            return .orange
        case .keep:
            return .green
        case .trashed:
            return .red
        }
    }

    private var background: Color {
        foreground.opacity(0.12)
    }
}
