import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Vision

enum PhotoScanner {
    typealias ProgressHandler = @Sendable (PhotoScanProgress) -> Void

    private static let supportedExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "bmp", "gif", "webp"
    ]

    nonisolated static func scan(
        folder: URL,
        similarityThreshold: Double,
        algorithm: PhotoSimilarityAlgorithm
    ) -> AsyncThrowingStream<PhotoScanEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                do {
                    let result = try scanResult(
                        folder: folder,
                        similarityThreshold: similarityThreshold,
                        algorithm: algorithm
                    ) { progress in
                        continuation.yield(.progress(progress))
                    }
                    continuation.yield(.result(result))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    nonisolated private static func scanResult(
        folder: URL,
        similarityThreshold: Double,
        algorithm: PhotoSimilarityAlgorithm,
        progressHandler: ProgressHandler?
    ) throws -> PhotoScanResult {
        progressHandler?(
            PhotoScanProgress(
                phase: .discovering,
                completedUnitCount: 0,
                totalUnitCount: 0,
                scannedPhotoCount: 0,
                skippedFileCount: 0,
                currentItemName: nil
            )
        )

        let imageURLs = try collectImageURLs(in: folder, progressHandler: progressHandler)
        var fingerprints: [PhotoFingerprint] = []
        var skipped = 0
        let fingerprintProgressStep = progressStep(total: imageURLs.count)

        progressHandler?(
            PhotoScanProgress(
                phase: .fingerprinting,
                completedUnitCount: 0,
                totalUnitCount: imageURLs.count,
                scannedPhotoCount: 0,
                skippedFileCount: 0,
                currentItemName: nil
            )
        )

        for (index, url) in imageURLs.enumerated() {
            try Task.checkCancellation()
            do {
                fingerprints.append(try fingerprint(url: url, algorithm: algorithm))
            } catch {
                skipped += 1
            }

            let completed = index + 1
            if shouldReportProgress(completed: completed, total: imageURLs.count, step: fingerprintProgressStep) {
                progressHandler?(
                    PhotoScanProgress(
                        phase: .fingerprinting,
                        completedUnitCount: completed,
                        totalUnitCount: imageURLs.count,
                        scannedPhotoCount: fingerprints.count,
                        skippedFileCount: skipped,
                        currentItemName: url.lastPathComponent
                    )
                )
            }
        }

        let groups = try makeGroups(
            from: fingerprints,
            threshold: similarityThreshold,
            algorithm: algorithm,
            skippedFileCount: skipped,
            progressHandler: progressHandler
        )
        return PhotoScanResult(scannedPhotoCount: fingerprints.count, skippedFileCount: skipped, groups: groups)
    }

    nonisolated private static func collectImageURLs(
        in folder: URL,
        progressHandler: ProgressHandler?
    ) throws -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        var urls: [URL] = []
        var inspectedFileCount = 0
        for case let url as URL in enumerator {
            try Task.checkCancellation()
            inspectedFileCount += 1
            guard supportedExtensions.contains(url.pathExtension.lowercased()) else { continue }
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            urls.append(url)

            if inspectedFileCount.isMultiple(of: 100) {
                progressHandler?(
                    PhotoScanProgress(
                        phase: .discovering,
                        completedUnitCount: inspectedFileCount,
                        totalUnitCount: 0,
                        scannedPhotoCount: urls.count,
                        skippedFileCount: 0,
                        currentItemName: url.lastPathComponent
                    )
                )
            }
        }

        progressHandler?(
            PhotoScanProgress(
                phase: .discovering,
                completedUnitCount: inspectedFileCount,
                totalUnitCount: 0,
                scannedPhotoCount: urls.count,
                skippedFileCount: 0,
                currentItemName: nil
            )
        )

        return urls.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    nonisolated private static func fingerprint(
        url: URL,
        algorithm: PhotoSimilarityAlgorithm
    ) throws -> PhotoFingerprint {
        let resourceValues = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let fileSize = Int64(resourceValues.fileSize ?? 0)
        let modifiedAt = resourceValues.contentModificationDate

        guard let source = CGImageSourceCreateWithURL(
            url as CFURL,
            [kCGImageSourceShouldCache: false] as CFDictionary
        ) else {
            throw ScannerError.unreadableImage
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: false,
            kCGImageSourceThumbnailMaxPixelSize: 64
        ]

        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            throw ScannerError.unreadableImage
        }

        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = intValue(properties?[kCGImagePropertyPixelWidth]) ?? thumbnail.width
        let height = intValue(properties?[kCGImagePropertyPixelHeight]) ?? thumbnail.height
        let perceptualHash = try averageHash(for: thumbnail)
        let contentHash = try sha256(for: url)
        let featurePrint = try algorithm == .visionFeaturePrint ? visionFeaturePrint(for: url) : nil

        let photo = SimilarPhoto(
            url: url,
            fileSize: fileSize,
            modifiedAt: modifiedAt,
            pixelWidth: width,
            pixelHeight: height,
            perceptualHash: perceptualHash,
            contentHash: contentHash
        )
        return PhotoFingerprint(photo: photo, featurePrint: featurePrint)
    }

    nonisolated private static func intValue(_ value: Any?) -> Int? {
        if let value = value as? Int {
            return value
        }
        return (value as? NSNumber)?.intValue
    }

    nonisolated private static func sha256(for url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", Int($0)) }.joined()
    }

    nonisolated private static func averageHash(for image: CGImage) throws -> UInt64 {
        var pixels = [UInt8](repeating: 0, count: 64)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let didDraw = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: 8,
                height: 8,
                bitsPerComponent: 8,
                bytesPerRow: 8,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else {
                return false
            }

            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: 8, height: 8))
            return true
        }

        guard didDraw else { throw ScannerError.hashFailed }
        let average = pixels.reduce(0) { $0 + Int($1) } / max(pixels.count, 1)
        return pixels.enumerated().reduce(UInt64(0)) { partial, item in
            let (index, pixel) = item
            guard Int(pixel) >= average else { return partial }
            return partial | (UInt64(1) << UInt64(index))
        }
    }

    nonisolated private static func visionFeaturePrint(for url: URL) throws -> VNFeaturePrintObservation {
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(url: url)
        try handler.perform([request])

        guard let observation = request.results?.first as? VNFeaturePrintObservation else {
            throw ScannerError.featurePrintFailed
        }
        return observation
    }

    nonisolated private static func makeGroups(
        from fingerprints: [PhotoFingerprint],
        threshold: Double,
        algorithm: PhotoSimilarityAlgorithm,
        skippedFileCount: Int,
        progressHandler: ProgressHandler?
    ) throws -> [SimilarityGroup] {
        guard fingerprints.count > 1 else { return [] }

        var unionFind = UnionFind(count: fingerprints.count)
        let totalPairs = fingerprints.count * (fingerprints.count - 1) / 2
        let matchProgressStep = progressStep(total: totalPairs)
        var completedPairs = 0

        progressHandler?(
            PhotoScanProgress(
                phase: .matching,
                completedUnitCount: 0,
                totalUnitCount: totalPairs,
                scannedPhotoCount: fingerprints.count,
                skippedFileCount: skippedFileCount,
                currentItemName: nil
            )
        )

        for index in fingerprints.indices {
            for otherIndex in fingerprints.index(after: index)..<fingerprints.count {
                try Task.checkCancellation()
                if fingerprints[index].photo.contentHash == fingerprints[otherIndex].photo.contentHash {
                    unionFind.union(index, otherIndex)
                } else if try similarity(fingerprints[index], fingerprints[otherIndex], algorithm: algorithm) >= threshold {
                    unionFind.union(index, otherIndex)
                }

                completedPairs += 1
                if shouldReportProgress(completed: completedPairs, total: totalPairs, step: matchProgressStep) {
                    progressHandler?(
                        PhotoScanProgress(
                            phase: .matching,
                            completedUnitCount: completedPairs,
                            totalUnitCount: totalPairs,
                            scannedPhotoCount: fingerprints.count,
                            skippedFileCount: skippedFileCount,
                            currentItemName: nil
                        )
                    )
                }
            }
        }

        var buckets: [Int: [Int]] = [:]
        for index in fingerprints.indices {
            buckets[unionFind.find(index), default: []].append(index)
        }

        return try buckets.values
            .filter { $0.count > 1 }
            .map { indexes in
                let groupedFingerprints = indexes.map { fingerprints[$0] }
                return try makeGroup(from: groupedFingerprints, algorithm: algorithm)
            }
            .sorted {
                if $0.kind != $1.kind {
                    return $0.kind.rawValue < $1.kind.rawValue
                }
                return $0.reclaimableBytes > $1.reclaimableBytes
            }
            .enumerated()
            .map { offset, group in
                SimilarityGroup(
                    id: group.id,
                    title: "Group \(String(format: "%02d", offset + 1))",
                    kind: group.kind,
                    averageSimilarity: group.averageSimilarity,
                    minimumSimilarity: group.minimumSimilarity,
                    reclaimableBytes: group.reclaimableBytes,
                    suggestedKeepID: group.suggestedKeepID,
                    photos: group.photos
                )
            }
    }

    nonisolated private static func makeGroup(
        from fingerprints: [PhotoFingerprint],
        algorithm: PhotoSimilarityAlgorithm
    ) throws -> SimilarityGroup {
        let photos = fingerprints.map(\.photo)
        let suggested = photos.max {
            if $0.pixelCount != $1.pixelCount {
                return $0.pixelCount < $1.pixelCount
            }
            if $0.fileSize != $1.fileSize {
                return $0.fileSize < $1.fileSize
            }
            return ($0.modifiedAt ?? .distantPast) < ($1.modifiedAt ?? .distantPast)
        } ?? photos[0]

        var reviewedPhotos = photos
            .sorted {
                if $0.id == suggested.id { return true }
                if $1.id == suggested.id { return false }
                return $0.fileName.localizedStandardCompare($1.fileName) == .orderedAscending
            }
        for index in reviewedPhotos.indices {
            reviewedPhotos[index].status = reviewedPhotos[index].id == suggested.id ? .keep : .candidate
        }

        let sortedFingerprints = reviewedPhotos.compactMap { photo in
            fingerprints.first { $0.photo.id == photo.id }
        }
        let similarities = try pairSimilarities(for: sortedFingerprints, algorithm: algorithm)
        let minimumSimilarity = similarities.min() ?? 1
        let averageSimilarity = similarities.isEmpty ? 1 : similarities.reduce(0, +) / Double(similarities.count)
        let exact = Set(reviewedPhotos.map(\.contentHash)).count == 1
        let kind: MatchKind
        if exact {
            kind = .exact
        } else if minimumSimilarity >= 0.94 {
            kind = .nearDuplicate
        } else {
            kind = .similar
        }

        let reclaimableBytes = reviewedPhotos
            .filter { $0.id != suggested.id }
            .reduce(Int64(0)) { $0 + $1.fileSize }

        return SimilarityGroup(
            id: UUID(),
            title: "",
            kind: kind,
            averageSimilarity: averageSimilarity,
            minimumSimilarity: minimumSimilarity,
            reclaimableBytes: reclaimableBytes,
            suggestedKeepID: suggested.id,
            photos: reviewedPhotos
        )
    }

    nonisolated private static func pairSimilarities(
        for fingerprints: [PhotoFingerprint],
        algorithm: PhotoSimilarityAlgorithm
    ) throws -> [Double] {
        guard fingerprints.count > 1 else { return [] }
        var scores: [Double] = []
        for index in fingerprints.indices {
            for otherIndex in fingerprints.index(after: index)..<fingerprints.count {
                if fingerprints[index].photo.contentHash == fingerprints[otherIndex].photo.contentHash {
                    scores.append(1)
                } else {
                    scores.append(try similarity(fingerprints[index], fingerprints[otherIndex], algorithm: algorithm))
                }
            }
        }
        return scores
    }

    nonisolated private static func similarity(
        _ lhs: PhotoFingerprint,
        _ rhs: PhotoFingerprint,
        algorithm: PhotoSimilarityAlgorithm
    ) throws -> Double {
        switch algorithm {
        case .perceptualHash:
            return averageHashSimilarity(lhs.photo.perceptualHash, rhs.photo.perceptualHash)
        case .visionFeaturePrint:
            guard let lhsPrint = lhs.featurePrint, let rhsPrint = rhs.featurePrint else {
                throw ScannerError.featurePrintFailed
            }
            var distance = Float(0)
            try lhsPrint.computeDistance(&distance, to: rhsPrint)
            return featurePrintSimilarity(for: distance)
        }
    }

    nonisolated private static func averageHashSimilarity(_ lhs: UInt64, _ rhs: UInt64) -> Double {
        1 - (Double((lhs ^ rhs).nonzeroBitCount) / 64)
    }

    nonisolated private static func featurePrintSimilarity(for distance: Float) -> Double {
        let clampedDistance = max(0, Double(distance))
        return max(0, min(1, 1 / (1 + clampedDistance)))
    }

    nonisolated private static func progressStep(total: Int) -> Int {
        max(1, total / 100)
    }

    nonisolated private static func shouldReportProgress(completed: Int, total: Int, step: Int) -> Bool {
        completed == total || completed.isMultiple(of: step)
    }
}

private struct PhotoFingerprint: @unchecked Sendable {
    let photo: SimilarPhoto
    let featurePrint: VNFeaturePrintObservation?
}

private enum ScannerError: Error {
    case unreadableImage
    case hashFailed
    case featurePrintFailed
}

private struct UnionFind {
    private var parents: [Int]
    private var ranks: [Int]

    init(count: Int) {
        parents = Array(0..<count)
        ranks = Array(repeating: 0, count: count)
    }

    mutating func find(_ index: Int) -> Int {
        if parents[index] != index {
            parents[index] = find(parents[index])
        }
        return parents[index]
    }

    mutating func union(_ lhs: Int, _ rhs: Int) {
        let lhsRoot = find(lhs)
        let rhsRoot = find(rhs)
        guard lhsRoot != rhsRoot else { return }

        if ranks[lhsRoot] < ranks[rhsRoot] {
            parents[lhsRoot] = rhsRoot
        } else if ranks[lhsRoot] > ranks[rhsRoot] {
            parents[rhsRoot] = lhsRoot
        } else {
            parents[rhsRoot] = lhsRoot
            ranks[lhsRoot] += 1
        }
    }
}
