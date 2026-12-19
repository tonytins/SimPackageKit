import Foundation

/// Bounds-checked little-endian reads and writes.
enum Binary {
    static func bytes(in data: Data, at offset: Int, count: Int, field: String) throws -> [UInt8] {
        let available = offset >= 0 && offset <= data.count ? data.count - offset : 0
        guard offset >= 0, available >= count else {
            throw PackageError.truncated(field: field, offset: offset, needed: count, available: available)
        }
        let start = data.startIndex + offset
        return Array(data[start..<(start + count)])
    }

    static func uint32(in data: Data, at offset: Int, field: String) throws -> UInt32 {
        let bytes = try bytes(in: data, at: offset, count: 4, field: field)
        return UInt32(bytes[0])
            | UInt32(bytes[1]) << 8
            | UInt32(bytes[2]) << 16
            | UInt32(bytes[3]) << 24
    }
}

extension Array where Element == UInt8 {
    mutating func appendUInt32(_ value: UInt32) {
        append(UInt8(truncatingIfNeeded: value))
        append(UInt8(truncatingIfNeeded: value >> 8))
        append(UInt8(truncatingIfNeeded: value >> 16))
        append(UInt8(truncatingIfNeeded: value >> 24))
    }
}
