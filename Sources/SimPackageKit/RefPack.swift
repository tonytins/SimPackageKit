import Foundation

/// RefPack, the compression The Sims 2 uses for packed resources.
///
/// A compressed resource starts with a 9-byte header: a 32-bit stored size
/// that includes the header, the 16-bit signature `0xFB10` (bytes `10 FB`),
/// and a 24-bit big-endian uncompressed size. The body is a sequence of commands. Each
/// command carries 0 to 3 literal bytes, or a literal run, and then an
/// optional copy from earlier in the decoded data.
///
/// | Command | Bytes | Copy count | Copy distance |
/// |---|---|---|---|
/// | `0x00...0x7F` | 2 | 3 to 10 | 1 to 1024 |
/// | `0x80...0xBF` | 3 | 4 to 67 | 1 to 16384 |
/// | `0xC0...0xDF` | 4 | 5 to 1028 | 1 to 131072 |
/// | `0xE0...0xFB` | 1 | none | literal run of 4 to 112 |
/// | `0xFC...0xFF` | 1 | none | terminator with 0 to 3 literals |
///
/// A long copy is four bytes and produces at most 1028 bytes, so a stream
/// cannot expand by more than 257 times its body.
enum RefPack {
    static let signature: UInt16 = 0xFB10
    static let headerLength = 9
    static let maximumExpansion = 257
    static let maximumUncompressedSize = 256 * 1024 * 1024

    /// Returns true when the data starts with a RefPack header and is long
    /// enough to hold one.
    static func isCompressed(_ data: Data) -> Bool {
        guard data.count >= headerLength else { return false }
        return signature(in: data) == signature
    }

    /// Returns the 3-byte big-endian uncompressed size from the header.
    static func uncompressedSize(in data: Data) -> UInt32? {
        guard data.count >= headerLength else { return nil }
        let start = data.startIndex
        return UInt32(data[start + 6]) << 16
            | UInt32(data[start + 7]) << 8
            | UInt32(data[start + 8])
    }

    /// Decodes a RefPack stream.
    ///
    /// - Parameters:
    ///   - data: The stored bytes, including the 9-byte header.
    ///   - uncompressedSize: The size the package declares for the decoded
    ///     data. The stream must produce exactly this many bytes.
    /// - Returns: The decoded bytes.
    /// - Throws: A ``PackedFileError`` when the stream is malformed or does
    ///   not produce the declared size.
    static func decompress(_ data: Data, uncompressedSize: UInt32) throws -> Data {
        guard data.count >= headerLength else {
            throw PackedFileError.truncatedHeader(available: data.count)
        }

        let body = Array(data[(data.startIndex + headerLength)...])
        let (expanded, overflow) = body.count.multipliedReportingOverflow(by: maximumExpansion)
        let limit = overflow ? maximumUncompressedSize : min(expanded, maximumUncompressedSize)
        guard UInt64(uncompressedSize) <= UInt64(limit) else {
            throw PackedFileError.sizeTooLarge(declared: uncompressedSize, maximum: limit)
        }

        let declared = Int(uncompressedSize)
        var output: [UInt8] = []
        output.reserveCapacity(declared)
        var position = 0

        while position < body.count {
            let command = body[position]
            position += 1

            if command >= 0xFC {
                let literals = Int(command & 0x03)
                try require(literals, at: position, in: body)
                try requireOutput(literals, declared: uncompressedSize, produced: output.count)
                output.append(contentsOf: body[position..<(position + literals)])
                position += literals
                break
            }

            let literals: Int
            let copyCount: Int
            let copyOffset: Int

            switch command {
            case 0x00...0x7F:
                try require(1, at: position, in: body)
                let cc1 = body[position]
                position += 1
                literals = Int(command & 0x03)
                copyCount = Int((command & 0x1C) >> 2) + 3
                copyOffset = (Int(command & 0x60) << 3) + Int(cc1) + 1
            case 0x80...0xBF:
                try require(2, at: position, in: body)
                let cc1 = body[position]
                let cc2 = body[position + 1]
                position += 2
                literals = Int((cc1 & 0xC0) >> 6)
                copyCount = Int(command & 0x3F) + 4
                copyOffset = (Int(cc1 & 0x3F) << 8) + Int(cc2) + 1
            case 0xC0...0xDF:
                try require(3, at: position, in: body)
                let cc1 = body[position]
                let cc2 = body[position + 1]
                let cc3 = body[position + 2]
                position += 3
                literals = Int(command & 0x03)
                copyCount = (Int(command & 0x0C) << 6) + Int(cc3) + 5
                copyOffset = (Int(command & 0x10) << 12) + (Int(cc1) << 8) + Int(cc2) + 1
            default:
                literals = (Int(command) - 0xDF) << 2
                copyCount = 0
                copyOffset = 0
            }

            try require(literals, at: position, in: body)
            try requireOutput(literals, declared: uncompressedSize, produced: output.count)
            output.append(contentsOf: body[position..<(position + literals)])
            position += literals

            guard copyCount > 0 else { continue }
            guard copyOffset <= output.count else {
                throw PackedFileError.invalidCopy(
                    offset: position,
                    distance: copyOffset,
                    outputSize: output.count
                )
            }
            try requireOutput(copyCount, declared: uncompressedSize, produced: output.count)
            let source = output.count - copyOffset
            for index in 0..<copyCount {
                output.append(output[source + index])
            }
        }

        guard output.count == declared else {
            throw PackedFileError.sizeMismatch(declared: uncompressedSize, decoded: output.count)
        }
        return Data(output)
    }

    private static func signature(in data: Data) -> UInt16 {
        let start = data.startIndex
        return UInt16(data[start + 4]) | UInt16(data[start + 5]) << 8
    }

    private static func require(_ count: Int, at offset: Int, in body: [UInt8]) throws {
        guard offset + count <= body.count else {
            throw PackedFileError.truncatedCommand(
                offset: offset,
                needed: count,
                available: body.count - offset
            )
        }
    }

    private static func requireOutput(
        _ count: Int,
        declared: UInt32,
        produced: Int
    ) throws {
        guard produced + count <= Int(declared) else {
            throw PackedFileError.sizeMismatch(
                declared: declared,
                decoded: produced + count
            )
        }
    }
}
