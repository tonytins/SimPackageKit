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
    private static let maximumEncodableSize = 0xFFFFFF
    private static let maximumDistance = 0x20000
    private static let maximumMatchLength = 0x404
    private static let maximumLiteralRun = 112
    private static let maximumChain = 128
    private static let hashTableSize = 1 << 16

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

    /// Encodes data as a RefPack stream.
    ///
    /// - Parameter data: The uncompressed bytes to encode.
    /// - Returns: The stream, including its 9-byte header.
    /// - Throws: A ``PackedFileError`` when the data is too large for the
    ///   24-bit uncompressed size in the header.
    static func compress(_ data: Data) throws -> Data {
        guard data.count <= maximumEncodableSize else {
            throw PackedFileError.sizeTooLarge(
                declared: UInt32(clamping: data.count),
                maximum: maximumEncodableSize
            )
        }

        let input = [UInt8](data)
        var output = [UInt8](repeating: 0, count: headerLength)
        let estimatedSize = headerLength + input.count + input.count / maximumLiteralRun + 16
        output.reserveCapacity(estimatedSize)

        var head = [Int32](repeating: -1, count: hashTableSize)
        var previous = [Int32](repeating: -1, count: input.count)
        var literalStart = 0
        var position = 0

        func insert(_ index: Int) {
            guard index + 2 < input.count else { return }
            let key = tableIndex(for: input, at: index)
            previous[index] = head[key]
            head[key] = Int32(index)
        }

        while position + 2 < input.count {
            let key = tableIndex(for: input, at: position)
            var candidate = Int(head[key])
            var checked = 0
            var bestLength = 0
            var bestDistance = 0
            let limit = min(maximumMatchLength, input.count - position)

            while candidate >= 0 && checked < maximumChain {
                let distance = position - candidate
                if distance > maximumDistance { break }
                checked += 1

                let minimumLength = if distance <= 0x400 {
                    3
                } else if distance <= 0x4000 {
                    4
                } else {
                    5
                }
                let matches = input[candidate] == input[position]
                    && input[candidate + 1] == input[position + 1]
                    && input[candidate + 2] == input[position + 2]
                if matches && limit >= minimumLength {
                    var length = 3
                    while length < limit && input[candidate + length] == input[position + length] {
                        length += 1
                    }
                    if length >= minimumLength && length > bestLength {
                        bestLength = length
                        bestDistance = distance
                        if length == limit { break }
                    }
                }
                candidate = Int(previous[candidate])
            }

            if bestLength == 0 {
                insert(position)
                position += 1
                continue
            }

            let pending = position - literalStart
            let literals = appendLiteralRuns(
                input,
                from: literalStart,
                count: pending,
                into: &output
            )
            appendCopy(
                bestLength: bestLength,
                bestDistance: bestDistance,
                literals: literals,
                input: input,
                literalStart: position - literals,
                into: &output
            )

            for index in position..<(position + bestLength) {
                insert(index)
            }
            position += bestLength
            literalStart = position
        }

        let remaining = appendLiteralRuns(
            input,
            from: literalStart,
            count: input.count - literalStart,
            into: &output
        )
        output.append(0xFC + UInt8(remaining))
        if remaining > 0 {
            output.append(contentsOf: input[(input.count - remaining)..<input.count])
        }

        guard let storedSize = UInt32(exactly: output.count) else {
            throw PackedFileError.sizeTooLarge(
                declared: UInt32(clamping: output.count),
                maximum: maximumEncodableSize
            )
        }
        output[0] = UInt8(truncatingIfNeeded: storedSize)
        output[1] = UInt8(truncatingIfNeeded: storedSize >> 8)
        output[2] = UInt8(truncatingIfNeeded: storedSize >> 16)
        output[3] = UInt8(truncatingIfNeeded: storedSize >> 24)
        output[4] = 0x10
        output[5] = 0xFB
        output[6] = UInt8((input.count >> 16) & 0xFF)
        output[7] = UInt8((input.count >> 8) & 0xFF)
        output[8] = UInt8(input.count & 0xFF)
        return Data(output)
    }

    private static func tableIndex(for bytes: [UInt8], at position: Int) -> Int {
        let value = (UInt32(bytes[position]) << 16)
            | (UInt32(bytes[position + 1]) << 8)
            | UInt32(bytes[position + 2])
        return Int((value &* 2_654_435_761) >> 16) & (hashTableSize - 1)
    }

    private static func appendLiteralRuns(
        _ input: [UInt8],
        from start: Int,
        count: Int,
        into output: inout [UInt8]
    ) -> Int {
        var cursor = start
        var remaining = count
        while remaining > 3 {
            let run = min(remaining & ~3, maximumLiteralRun)
            output.append(0xDF + UInt8(run / 4))
            output.append(contentsOf: input[cursor..<(cursor + run)])
            cursor += run
            remaining -= run
        }
        return remaining
    }

    private static func appendCopy(
        bestLength: Int,
        bestDistance: Int,
        literals: Int,
        input: [UInt8],
        literalStart: Int,
        into output: inout [UInt8]
    ) {
        let offset = bestDistance - 1
        let literalBits = UInt8(literals)
        if bestLength <= 10 && bestDistance <= 0x400 {
            let command = UInt8((offset >> 3) & 0x60)
                | UInt8((bestLength - 3) << 2)
                | literalBits
            output.append(command)
            output.append(UInt8(offset & 0xFF))
        } else if bestLength <= 67 && bestDistance <= 0x4000 {
            output.append(0x80 | UInt8(bestLength - 4))
            output.append((literalBits << 6) | UInt8((offset >> 8) & 0x3F))
            output.append(UInt8(offset & 0xFF))
        } else {
            let command = 0xC0
                | UInt8((offset >> 12) & 0x10)
                | UInt8(((bestLength - 5) >> 6) & 0x0C)
                | literalBits
            output.append(command)
            output.append(UInt8((offset >> 8) & 0xFF))
            output.append(UInt8(offset & 0xFF))
            output.append(UInt8((bestLength - 5) & 0xFF))
        }
        if literals > 0 {
            output.append(contentsOf: input[literalStart..<(literalStart + literals)])
        }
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
