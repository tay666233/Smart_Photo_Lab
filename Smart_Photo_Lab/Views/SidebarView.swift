import SwiftUI

struct SidebarView: View {
    @ObservedObject var store: PhotoLibraryStore

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $store.selectedGroupID) {
                Section {
                    folderSummary
                }

                if !store.groups.isEmpty {
                    Section("Matches") {
                        ForEach(store.groups) { group in
                            SimilarityGroupRow(group: group)
                                .tag(group.id)
                        }
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            thresholdPanel
        }
    }

    private var folderSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(store.selectedFolderLabel, systemImage: "folder")
                .font(.headline)
                .lineLimit(1)

            if let lastMessage = store.lastMessage {
                Text(lastMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if store.isScanning {
                scanProgress
            }

            HStack(spacing: 8) {
                MetricTile(value: "\(store.groups.count)", label: "Groups", tint: .blue)
                MetricTile(value: PhotoFormatters.fileSize(store.totalReclaimableBytes), label: "Can Trash", tint: .teal)
            }
        }
        .padding(.vertical, 8)
    }

    private var thresholdPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Algorithm", systemImage: "switch.2")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(store.similarityAlgorithm.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Picker("Algorithm", selection: $store.similarityAlgorithm) {
                ForEach(PhotoSimilarityAlgorithm.allCases) { algorithm in
                    Text(algorithm.title).tag(algorithm)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(store.isScanning)
            .help("Choose the visual similarity algorithm for the next scan.")

            Divider()

            HStack {
                Label("Similarity", systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(PhotoFormatters.percent(store.similarityThreshold))
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.tint)
            }

            Slider(value: $store.similarityThreshold, in: 0...1, step: 0.01)
                .disabled(store.isScanning)

            HStack {
                Text("Loose")
                Spacer()
                Text("Strict")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(.regularMaterial)
    }

    @ViewBuilder
    private var scanProgress: some View {
        if let progress = store.scanProgress,
           let fractionCompleted = progress.fractionCompleted {
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: fractionCompleted)

                HStack {
                    Text(progress.phase.title)
                    Spacer()
                    Text(PhotoFormatters.percent(fractionCompleted))
                        .monospacedDigit()
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        } else {
            ProgressView()
                .controlSize(.small)
        }
    }
}

private struct SimilarityGroupRow: View {
    let group: SimilarityGroup

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: group.kind.systemImage)
                .foregroundStyle(iconColor)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 3) {
                Text(group.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Text("\(group.photos.count) photos - \(PhotoFormatters.percent(group.displaySimilarity)) - \(group.kind.rawValue)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }

    private var iconColor: Color {
        switch group.kind {
        case .exact:
            return .blue
        case .nearDuplicate:
            return .teal
        case .similar:
            return .orange
        }
    }
}
