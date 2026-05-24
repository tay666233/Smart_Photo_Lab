import Foundation

enum PhotoSimilarityAlgorithm: String, CaseIterable, Hashable, Identifiable, Sendable {
    case perceptualHash
    case visionFeaturePrint

    var id: String { rawValue }

    var title: String {
        switch self {
        case .perceptualHash:
            return "Hash"
        case .visionFeaturePrint:
            return "Vision"
        }
    }

    var detail: String {
        switch self {
        case .perceptualHash:
            return "Perceptual Hash"
        case .visionFeaturePrint:
            return "Feature Print"
        }
    }
}

enum MatchKind: String, Sendable {
    case exact = "Exact"
    case nearDuplicate = "Near Duplicate"
    case similar = "Similar"

    var systemImage: String {
        switch self {
        case .exact:
            return "equal.square"
        case .nearDuplicate:
            return "photo.on.rectangle"
        case .similar:
            return "square.stack.3d.up"
        }
    }
}

enum PhotoReviewStatus: String, Sendable {
    case candidate = "Candidate"
    case keep = "Keep"
    case trashed = "Trashed"
}

struct SimilarPhoto: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let fileName: String
    let fileSize: Int64
    let modifiedAt: Date?
    let pixelWidth: Int
    let pixelHeight: Int
    let perceptualHash: UInt64
    let contentHash: String
    var status: PhotoReviewStatus
    var trashedURL: URL?

    init(
        url: URL,
        fileSize: Int64,
        modifiedAt: Date?,
        pixelWidth: Int,
        pixelHeight: Int,
        perceptualHash: UInt64,
        contentHash: String,
        status: PhotoReviewStatus = .candidate,
        trashedURL: URL? = nil
    ) {
        self.id = url.path
        self.url = url
        self.fileName = url.lastPathComponent
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.perceptualHash = perceptualHash
        self.contentHash = contentHash
        self.status = status
        self.trashedURL = trashedURL
    }

    var pixelCount: Int {
        pixelWidth * pixelHeight
    }

    var revealURL: URL? {
        status == .trashed ? trashedURL : url
    }
}

struct SimilarityGroup: Identifiable, Hashable, Sendable {
    let id: UUID
    let title: String
    let kind: MatchKind
    let averageSimilarity: Double
    let minimumSimilarity: Double
    let reclaimableBytes: Int64
    let suggestedKeepID: SimilarPhoto.ID
    var photos: [SimilarPhoto]

    var activePhotos: [SimilarPhoto] {
        photos.filter { $0.status != .trashed }
    }

    var keptPhotos: [SimilarPhoto] {
        photos.filter { $0.status == .keep }
    }

    var displaySimilarity: Double {
        max(0, min(1, averageSimilarity))
    }
}

enum PhotoScanPhase: Sendable {
    case discovering
    case fingerprinting
    case matching

    var title: String {
        switch self {
        case .discovering:
            return "Finding photos"
        case .fingerprinting:
            return "Scanning photos"
        case .matching:
            return "Comparing photos"
        }
    }
}

struct PhotoScanProgress: Sendable {
    let phase: PhotoScanPhase
    let completedUnitCount: Int
    let totalUnitCount: Int
    let scannedPhotoCount: Int
    let skippedFileCount: Int
    let currentItemName: String?

    var fractionCompleted: Double? {
        guard totalUnitCount > 0 else { return nil }
        return max(0, min(1, Double(completedUnitCount) / Double(totalUnitCount)))
    }
}

enum PhotoScanEvent: Sendable {
    case progress(PhotoScanProgress)
    case result(PhotoScanResult)
}

struct PhotoScanResult: Sendable {
    let scannedPhotoCount: Int
    let skippedFileCount: Int
    let groups: [SimilarityGroup]

    var matchedPhotoCount: Int {
        groups.reduce(0) { $0 + $1.photos.count }
    }

    var reclaimableBytes: Int64 {
        groups.reduce(0) { $0 + $1.reclaimableBytes }
    }
}
