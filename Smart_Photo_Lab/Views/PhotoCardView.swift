import AppKit
import SwiftUI

struct PhotoCardView: View {
    let photo: SimilarPhoto
    let suggestedKeepID: SimilarPhoto.ID
    let isMovingToTrash: Bool
    let markKeep: () -> Void
    let markCandidate: () -> Void
    let moveToTrash: () -> Void
    let reveal: () -> Void

    @State private var thumbnail: NSImage?

    private let thumbnailHeight: CGFloat = 156

    private var isSuggested: Bool {
        photo.id == suggestedKeepID && photo.status != .trashed
    }

    private var canReveal: Bool {
        photo.revealURL != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            thumbnailContainer

            HStack {
                if isMovingToTrash {
                    MovingBadge()
                } else {
                    StatusBadge(status: photo.status)
                }
                Spacer()
                Button {
                    reveal()
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .help(photo.status == .trashed ? "Reveal in Trash" : "Reveal in Finder")
                .disabled(!canReveal)
            }

            Text(photo.fileName)
                .font(.headline)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Text(photo.metadataLine)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Button {
                    photo.status == .keep ? markCandidate() : markKeep()
                } label: {
                    Label(photo.status == .keep ? "Unkeep" : "Keep", systemImage: photo.status == .keep ? "xmark.circle" : "checkmark.circle")
                }
                .buttonStyle(.borderedProminent)
                .tint(photo.status == .keep ? .secondary : .green)
                .disabled(photo.status == .trashed || isMovingToTrash)

                Button(role: .destructive) {
                    moveToTrash()
                } label: {
                    Label(isMovingToTrash ? "Moving" : "Trash", systemImage: isMovingToTrash ? "hourglass" : "trash")
                }
                .disabled(photo.status == .trashed || isMovingToTrash)
            }
            .font(.caption.weight(.semibold))
            .controlSize(.regular)
        }
        .padding(12)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 318, alignment: .top)
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(borderColor, lineWidth: photo.status == .keep ? 2 : 1)
                .allowsHitTesting(false)
        }
        .task(id: photo.id) {
            thumbnail = nil
            thumbnail = await ThumbnailProvider.thumbnail(for: photo.url, size: CGSize(width: 420, height: 280))
        }
    }

    private var thumbnailContainer: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topTrailing) {
                thumbnailView
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()

                if isSuggested {
                    Label("Suggested", systemImage: "sparkle.magnifyingglass")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule(style: .continuous))
                        .padding(8)
                }

                if photo.status == .trashed {
                    Rectangle()
                        .fill(.black.opacity(0.36))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .allowsHitTesting(false)
                    Label("Moved to Trash", systemImage: "trash.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(.black.opacity(0.28), in: Capsule(style: .continuous))
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: thumbnailHeight)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .allowsHitTesting(false)
    }

    private var thumbnailView: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [Color.blue.opacity(0.16), Color.teal.opacity(0.14), Color.orange.opacity(0.12)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "photo")
                        .font(.system(size: 38, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var borderColor: Color {
        switch photo.status {
        case .candidate:
            return .secondary.opacity(0.18)
        case .keep:
            return .green.opacity(0.8)
        case .trashed:
            return .red.opacity(0.45)
        }
    }
}

private struct MovingBadge: View {
    var body: some View {
        Label("Moving", systemImage: "hourglass")
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(.blue)
            .background {
                Capsule(style: .continuous)
                    .fill(Color.blue.opacity(0.12))
            }
    }
}
