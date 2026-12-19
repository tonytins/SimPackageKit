import Foundation

/// Errors reported while reading a packed resource.
public enum PackedFileError: Error, Equatable, Sendable {
    /// The stored data is shorter than the 9-byte RefPack header.
    case truncatedHeader(available: Int)

    /// A RefPack command needs more bytes than the stored data has.
    case truncatedCommand(offset: Int, needed: Int, available: Int)

    /// A copy points before the start of the decoded data.
    case invalidCopy(offset: Int, distance: Int, outputSize: Int)

    /// The declared uncompressed size is larger than the stream can produce.
    case sizeTooLarge(declared: UInt32, maximum: Int)

    /// The stream produced a different size than the package declares.
    case sizeMismatch(declared: UInt32, decoded: Int)
}

extension PackedFileError: LocalizedError {
    /// A description naming what failed and where.
    public var errorDescription: String? {
        switch self {
        case .truncatedHeader(let available):
            return "Truncated compression header: 9 bytes needed, \(available) available."
        case .truncatedCommand(let offset, let needed, let available):
            return "Truncated compression command at offset \(offset): \(needed) bytes needed, \(available) available."
        case .invalidCopy(let offset, let distance, let outputSize):
            return "Invalid copy at offset \(offset): distance \(distance) with \(outputSize) bytes decoded."
        case .sizeTooLarge(let declared, let maximum):
            return "Uncompressed size \(declared) exceeds the maximum of \(maximum) bytes."
        case .sizeMismatch(let declared, let decoded):
            return "Uncompressed size mismatch: \(declared) declared, \(decoded) decoded."
        }
    }
}
