import SwiftUI

struct PhotoReviewDetailView: View {
    @ObservedObject var store: PhotoLibraryStore

    private let cardMinimumWidth: CGFloat = 320
    private let gridSpacing: CGFloat = 16

    private var columns: [GridItem] {
        [
            GridItem(.adaptive(minimum: cardMinimumWidth), spacing: gridSpacing, alignment: .top)
        ]
    }

    var body: some View {
        Group {
            if store.selectedFolder == nil {
                emptyState(
                    title: "Choose a Photo Folder",
                    systemImage: "photo.stack",
                    description: "Select a folder to find duplicate and visually similar photos."
                )
            } else if store.isScanning {
                scanningState
            } else if store.groups.isEmpty && store.scannedPhotoCount == 0 {
                emptyState(
                    title: "Ready to Scan",
                    systemImage: "viewfinder",
                    description: "Run a scan when you are ready to compare this folder."
                )
            } else if store.groups.isEmpty {
                emptyState(
                    title: "No Matches Found",
                    systemImage: "checkmark.seal",
                    description: "\(store.scannedPhotoCount) photos scanned. Try lowering the similarity threshold for looser matches."
                )
            } else if let group = store.selectedGroup {
                groupReview(group)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var scanningState: some View {
        VStack(spacing: 14) {
            if let progress = store.scanProgress,
               let fractionCompleted = progress.fractionCompleted {
                ProgressView(value: fractionCompleted)
                    .frame(width: 340)
            } else {
                ProgressView()
                    .controlSize(.large)
            }

            Text(store.scanProgress?.phase.title ?? "Scanning photos")
                .font(.title3.weight(.semibold))

            if let progress = store.scanProgress {
                Text(progressDescription(for: progress))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Text(store.selectedFolder?.path ?? "")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 560)
        }
        .padding()
    }

    private func progressDescription(for progress: PhotoScanProgress) -> String {
        switch progress.phase {
        case .discovering:
            if progress.scannedPhotoCount > 0 {
                return "\(PhotoFormatters.integer(progress.scannedPhotoCount)) photos found"
            }
            return "Looking through the selected folder"
        case .fingerprinting:
            guard progress.totalUnitCount > 0 else { return "No photos discovered yet" }
            let completed = PhotoFormatters.integer(progress.completedUnitCount)
            let total = PhotoFormatters.integer(progress.totalUnitCount)
            let skipped = progress.skippedFileCount > 0 ? " - \(PhotoFormatters.integer(progress.skippedFileCount)) skipped" : ""
            return "\(completed) of \(total) files processed\(skipped)"
        case .matching:
            guard progress.totalUnitCount > 0 else { return "Preparing matches" }
            let completed = PhotoFormatters.integer(progress.completedUnitCount)
            let total = PhotoFormatters.integer(progress.totalUnitCount)
            let percent = progress.fractionCompleted.map(PhotoFormatters.percent) ?? ""
            return "\(completed) of \(total) comparisons checked - \(percent)"
        }
    }

    private func emptyState(title: String, systemImage: String, description: String) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(description)
        } actions: {
            HStack {
                Button {
                    store.chooseFolder()
                } label: {
                    Label("Choose Folder", systemImage: "folder.badge.plus")
                }
                .frame(minWidth: 128)

                Button {
                    store.startScan()
                } label: {
                    Label("Scan", systemImage: "viewfinder")
                }
                .frame(minWidth: 82)
                .disabled(store.selectedFolder == nil)
            }
        }
    }

    private func groupReview(_ group: SimilarityGroup) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                summaryBar(for: group)

                LazyVGrid(columns: columns, alignment: .leading, spacing: gridSpacing) {
                    ForEach(group.photos) { photo in
                        PhotoCardView(
                            photo: photo,
                            suggestedKeepID: group.suggestedKeepID,
                            isMovingToTrash: store.pendingTrashPhotoIDs.contains(photo.id),
                            markKeep: { store.markKeep(photoID: photo.id) },
                            markCandidate: { store.markCandidate(photoID: photo.id) },
                            moveToTrash: { store.moveToTrash(photoID: photo.id) },
                            reveal: { store.reveal(photoID: photo.id) }
                        )
                    }
                }

                evidencePanel(for: group)
            }
            .padding(24)
            .frame(maxWidth: 1180, alignment: .leading)
        }
    }

    private func summaryBar(for group: SimilarityGroup) -> some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: group.kind.systemImage)
                        .foregroundStyle(.tint)
                    Text("\(group.title): \(group.kind.rawValue)")
                        .font(.title2.weight(.bold))
                        .lineLimit(1)
                }

                Text("\(group.photos.count) photos - \(PhotoFormatters.percent(group.displaySimilarity)) average match - \(PhotoFormatters.fileSize(group.reclaimableBytes)) recoverable")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 12)

            HStack(spacing: 10) {
                Button {
                    store.keepSuggested(in: group.id)
                } label: {
                    Label("Keep Suggested", systemImage: "checkmark.seal")
                }
                .disabled(hasPendingTrash(in: group))

                Button(role: .destructive) {
                    store.moveUnkeptToTrash(in: group.id)
                } label: {
                    Label("Trash Unkept", systemImage: "trash")
                }
                .disabled(hasPendingTrash(in: group))
            }
            .controlSize(.regular)
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(.separator.opacity(0.35), lineWidth: 1)
        }
    }

    private func evidencePanel(for group: SimilarityGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Similarity Evidence")
                .font(.headline)

            HStack(spacing: 12) {
                MetricTile(value: PhotoFormatters.percent(group.minimumSimilarity), label: "Closest Edge", tint: .orange)
                MetricTile(value: PhotoFormatters.percent(group.averageSimilarity), label: "Average", tint: .blue)
                MetricTile(value: "\(group.keptPhotos.count)", label: "Kept", tint: .green)
                MetricTile(value: PhotoFormatters.fileSize(store.totalReclaimableBytes), label: "Queue", tint: .teal)
            }
        }
        .padding(.top, 8)
    }

    private func hasPendingTrash(in group: SimilarityGroup) -> Bool {
        group.photos.contains { store.pendingTrashPhotoIDs.contains($0.id) }
    }
}
