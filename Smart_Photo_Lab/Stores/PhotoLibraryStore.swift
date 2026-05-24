import AppKit
import Combine
import Foundation

@MainActor
final class PhotoLibraryStore: ObservableObject {
    @Published var selectedFolder: URL?
    @Published var similarityThreshold: Double = 0.88
    @Published var similarityAlgorithm: PhotoSimilarityAlgorithm = .perceptualHash
    @Published var groups: [SimilarityGroup] = []
    @Published var selectedGroupID: SimilarityGroup.ID?
    @Published var isScanning = false
    @Published var scanProgress: PhotoScanProgress?
    @Published var scannedPhotoCount = 0
    @Published var skippedFileCount = 0
    @Published var lastMessage: String?
    @Published var errorMessage: String?
    @Published var pendingTrashPhotoIDs: Set<SimilarPhoto.ID> = []

    private var scopedFolder: URL?
    private var scanTask: Task<Void, Never>?

    deinit {
        scanTask?.cancel()
        scopedFolder?.stopAccessingSecurityScopedResource()
    }

    var selectedGroup: SimilarityGroup? {
        if let selectedGroupID,
           let group = groups.first(where: { $0.id == selectedGroupID }) {
            return group
        }
        return groups.first
    }

    var totalReclaimableBytes: Int64 {
        groups.reduce(0) { total, group in
            total + group.photos
                .filter { $0.status != .keep && $0.status != .trashed }
                .reduce(Int64(0)) { $0 + $1.fileSize }
        }
    }

    var activeMatchCount: Int {
        groups.reduce(0) { $0 + $1.activePhotos.count }
    }

    var selectedFolderLabel: String {
        selectedFolder?.lastPathComponent ?? "No folder selected"
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Choose"
        panel.message = "Choose a folder that contains the photos you want to review."
        panel.directoryURL = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first

        guard panel.runModal() == .OK, let url = panel.url else { return }
        setSelectedFolder(url)
    }

    func setSelectedFolder(_ url: URL) {
        scanTask?.cancel()
        scanTask = nil
        scopedFolder?.stopAccessingSecurityScopedResource()
        _ = url.startAccessingSecurityScopedResource()
        scopedFolder = url
        selectedFolder = url
        groups = []
        selectedGroupID = nil
        isScanning = false
        scanProgress = nil
        pendingTrashPhotoIDs = []
        scannedPhotoCount = 0
        skippedFileCount = 0
        lastMessage = "Ready to scan \(url.lastPathComponent)."
        errorMessage = nil
    }

    func startScan() {
        guard let folder = selectedFolder else {
            errorMessage = "Choose a folder first."
            return
        }
        guard !isScanning else { return }

        let threshold = similarityThreshold
        let algorithm = similarityAlgorithm
        isScanning = true
        scanProgress = PhotoScanProgress(
            phase: .discovering,
            completedUnitCount: 0,
            totalUnitCount: 0,
            scannedPhotoCount: 0,
            skippedFileCount: 0,
            currentItemName: nil
        )
        groups = []
        selectedGroupID = nil
        scannedPhotoCount = 0
        skippedFileCount = 0
        lastMessage = "Scanning photos..."
        errorMessage = nil

        scanTask = Task { [weak self] in
            do {
                for try await event in PhotoScanner.scan(
                    folder: folder,
                    similarityThreshold: threshold,
                    algorithm: algorithm
                ) {
                    guard let self else { return }
                    try Task.checkCancellation()
                    switch event {
                    case .progress(let progress):
                        updateScanProgress(progress)
                    case .result(let result):
                        apply(result)
                    }
                }
            } catch {
                guard let self else { return }
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                isScanning = false
                scanProgress = nil
                scanTask = nil
                errorMessage = error.localizedDescription
                lastMessage = "Scan failed."
            }
        }
    }

    func markKeep(photoID: SimilarPhoto.ID) {
        updatePhoto(photoID) { photo in
            guard photo.status != .trashed else { return }
            photo.status = .keep
        }
    }

    func markCandidate(photoID: SimilarPhoto.ID) {
        updatePhoto(photoID) { photo in
            guard photo.status != .trashed else { return }
            photo.status = .candidate
        }
    }

    func keepSuggested(in groupID: SimilarityGroup.ID) {
        guard let groupIndex = groups.firstIndex(where: { $0.id == groupID }) else { return }
        let suggestedID = groups[groupIndex].suggestedKeepID
        for photoIndex in groups[groupIndex].photos.indices {
            guard groups[groupIndex].photos[photoIndex].status != .trashed else { continue }
            groups[groupIndex].photos[photoIndex].status = groups[groupIndex].photos[photoIndex].id == suggestedID ? .keep : .candidate
        }
        lastMessage = "Suggested keeper selected."
    }

    func moveToTrash(photoID: SimilarPhoto.ID) {
        Task {
            _ = await moveToTrash(photoID: photoID, shouldReport: true)
        }
    }

    func moveUnkeptToTrash(in groupID: SimilarityGroup.ID) {
        guard let groupIndex = groups.firstIndex(where: { $0.id == groupID }) else { return }
        guard pendingTrashPhotoIDs.isEmpty else { return }

        if groups[groupIndex].keptPhotos.isEmpty {
            let suggestedID = groups[groupIndex].suggestedKeepID
            for photoIndex in groups[groupIndex].photos.indices where groups[groupIndex].photos[photoIndex].id == suggestedID {
                groups[groupIndex].photos[photoIndex].status = .keep
            }
        }

        let trashIDs = groups[groupIndex].photos
            .filter { $0.status != .keep && $0.status != .trashed }
            .map(\.id)

        guard !trashIDs.isEmpty else {
            lastMessage = "Nothing to move."
            return
        }

        Task {
            var moved = 0
            var failed = 0

            for id in trashIDs {
                if await moveToTrash(photoID: id, shouldReport: false) {
                    moved += 1
                } else {
                    failed += 1
                }
            }

            if failed > 0 {
                lastMessage = "Moved \(moved) photo\(moved == 1 ? "" : "s"); \(failed) could not be moved."
            } else {
                lastMessage = "Moved \(moved) photo\(moved == 1 ? "" : "s") to Trash."
            }
        }
    }

    func reveal(photoID: SimilarPhoto.ID) {
        guard let revealURL = photo(for: photoID)?.revealURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([revealURL])
    }

    func revealSelectedFolder() {
        guard let selectedFolder else { return }
        NSWorkspace.shared.activateFileViewerSelecting([selectedFolder])
    }

    private func apply(_ result: PhotoScanResult) {
        scannedPhotoCount = result.scannedPhotoCount
        skippedFileCount = result.skippedFileCount
        groups = result.groups
        selectedGroupID = result.groups.first?.id
        isScanning = false
        scanProgress = nil
        scanTask = nil

        if result.groups.isEmpty {
            lastMessage = "No duplicate or similar photos found."
        } else {
            lastMessage = "Found \(result.groups.count) match group\(result.groups.count == 1 ? "" : "s")."
        }
    }

    private func updateScanProgress(_ progress: PhotoScanProgress) {
        scanProgress = progress
        scannedPhotoCount = progress.scannedPhotoCount
        skippedFileCount = progress.skippedFileCount
        lastMessage = sidebarMessage(for: progress)
    }

    private func sidebarMessage(for progress: PhotoScanProgress) -> String {
        switch progress.phase {
        case .discovering:
            if progress.scannedPhotoCount > 0 {
                return "\(progress.scannedPhotoCount) photos found..."
            }
            return "Finding photos..."
        case .fingerprinting:
            guard progress.totalUnitCount > 0 else { return "No readable photos found yet." }
            return "\(progress.completedUnitCount)/\(progress.totalUnitCount) photos scanned."
        case .matching:
            guard progress.totalUnitCount > 0 else { return "Preparing matches..." }
            return "\(progress.completedUnitCount)/\(progress.totalUnitCount) comparisons checked."
        }
    }

    private func moveToTrash(photoID: SimilarPhoto.ID, shouldReport: Bool) async -> Bool {
        guard let location = photoLocation(for: photoID) else { return false }
        let photo = groups[location.groupIndex].photos[location.photoIndex]
        guard photo.status != .trashed else { return false }
        guard !pendingTrashPhotoIDs.contains(photoID) else { return false }

        pendingTrashPhotoIDs.insert(photoID)

        do {
            let trashedURL = try await recycleItem(at: photo.url)
            pendingTrashPhotoIDs.remove(photoID)

            if let updatedLocation = photoLocation(for: photoID) {
                groups[updatedLocation.groupIndex].photos[updatedLocation.photoIndex].status = .trashed
                groups[updatedLocation.groupIndex].photos[updatedLocation.photoIndex].trashedURL = trashedURL
            }

            if shouldReport {
                lastMessage = trashSuccessMessage(fileName: photo.fileName, trashedURL: trashedURL)
            }
            return true
        } catch {
            pendingTrashPhotoIDs.remove(photoID)
            errorMessage = "Could not move \(photo.fileName) to Trash: \(error.localizedDescription)"
            return false
        }
    }

    private func recycleItem(at url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            NSWorkspace.shared.recycle([url]) { newURLs, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                if let trashedURL = newURLs[url] ?? newURLs.first?.value {
                    continuation.resume(returning: trashedURL)
                    return
                }

                continuation.resume(throwing: TrashError.missingResult(url))
            }
        }
    }

    private func trashSuccessMessage(fileName: String, trashedURL: URL?) -> String {
        guard let trashedURL else {
            return "Moved \(fileName) to Trash."
        }

        let volumeName = try? trashedURL.resourceValues(forKeys: [.volumeNameKey]).volumeName
        if let volumeName {
            return "Moved \(fileName) to Trash on \(volumeName)."
        }
        return "Moved \(fileName) to Trash."
    }

    private func photo(for id: SimilarPhoto.ID) -> SimilarPhoto? {
        guard let location = photoLocation(for: id) else { return nil }
        return groups[location.groupIndex].photos[location.photoIndex]
    }

    private func updatePhoto(_ id: SimilarPhoto.ID, update: (inout SimilarPhoto) -> Void) {
        guard let location = photoLocation(for: id) else { return }
        update(&groups[location.groupIndex].photos[location.photoIndex])
    }

    private func photoLocation(for id: SimilarPhoto.ID) -> (groupIndex: Int, photoIndex: Int)? {
        for groupIndex in groups.indices {
            if let photoIndex = groups[groupIndex].photos.firstIndex(where: { $0.id == id }) {
                return (groupIndex, photoIndex)
            }
        }
        return nil
    }
}

private enum TrashError: LocalizedError {
    case missingResult(URL)

    var errorDescription: String? {
        switch self {
        case .missingResult(let url):
            return "macOS did not report a Trash location for \(url.lastPathComponent). The original file was not marked as trashed."
        }
    }
}
