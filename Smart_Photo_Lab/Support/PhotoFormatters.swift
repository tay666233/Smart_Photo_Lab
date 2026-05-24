import Foundation

enum PhotoFormatters {
    static let fileByteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter
    }()

    static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    static let percentFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    static func fileSize(_ bytes: Int64) -> String {
        fileByteFormatter.string(fromByteCount: bytes)
    }

    static func date(_ date: Date?) -> String {
        guard let date else { return "Unknown date" }
        return shortDateFormatter.string(from: date)
    }

    static func percent(_ value: Double) -> String {
        percentFormatter.string(from: NSNumber(value: value)) ?? "\(Int(value * 100))%"
    }

    static func integer(_ value: Int) -> String {
        NumberFormatter.localizedString(from: NSNumber(value: value), number: .decimal)
    }
}

extension SimilarPhoto {
    var metadataLine: String {
        let dimensions = "\(pixelWidth) x \(pixelHeight)"
        let size = PhotoFormatters.fileSize(fileSize)
        return "\(dimensions) - \(size) - \(PhotoFormatters.date(modifiedAt))"
    }
}
