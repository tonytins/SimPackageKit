import Foundation

/// Errors reported while reading or writing a package.
public enum PackageError: Error, Equatable, Sendable {
    /// The data does not start with the `DBPF` identifier.
    case notAPackage(found: [UInt8])

    /// The data ends before a field could be read.
    case truncated(field: String, offset: Int, needed: Int, available: Int)

    /// The package version is not one the library reads.
    case unsupportedVersion(major: UInt32, minor: UInt32)

    /// The header names an index layout the library does not know.
    case unsupportedIndexVersion(minor: UInt32)

    /// A table or resource extends past the end of the file.
    case outOfRange(field: String, offset: UInt32, length: UInt64, fileSize: Int)

    /// A position is outside the package's resource index.
    case indexOutOfRange(position: Int, count: Int)

    /// A size or offset does not fit a 32-bit field in the package format.
    case sizeTooLarge(field: String, value: UInt64, maximum: UInt32)
}

extension PackageError: LocalizedError {
    /// A description naming what failed and where.
    public var errorDescription: String? {
        switch self {
        case .notAPackage(let found):
            let hex = found.map { String(format: "%02X", $0) }.joined(separator: " ")
            return "Not a package: expected DBPF at offset 0, found \(hex)."
        case .truncated(let field, let offset, let needed, let available):
            return "Truncated \(field) at offset \(offset): \(needed) bytes needed, \(available) available."
        case .unsupportedVersion(let major, let minor):
            return "Unsupported package version \(major).\(minor)."
        case .unsupportedIndexVersion(let minor):
            return "Unsupported index version \(minor)."
        case .outOfRange(let field, let offset, let length, let fileSize):
            return "Out of range: \(field) at offset \(offset) with length \(length), file is \(fileSize) bytes."
        case .indexOutOfRange(let position, let count):
            return "Index position \(position) is out of range for \(count) resources."
        case .sizeTooLarge(let field, let value, let maximum):
            return "Size too large: \(field) is \(value), maximum is \(maximum)."
        }
    }
}
