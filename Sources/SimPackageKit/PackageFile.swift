import Foundation

/// A hole in a package, left where a resource was removed.
struct PackageHole: Equatable, Sendable {
    let offset: UInt32
    let size: UInt32
}

/// A package container: header, hole table, and resource index.
///
/// Open a package with ``init(data:)`` and write the container back with
/// ``encoded()``. The initializer validates the header, the index, the hole
/// table, and each resource's range in the file.
public struct PackageFile: Sendable {
    /// The package format's major version.
    public let majorVersion: UInt32

    /// The package format's minor version.
    public let minorVersion: UInt32

    /// The resource descriptors in index order.
    public let index: [PackedFileDescriptor]

    let header: PackageHeader
    let holes: [PackageHole]
    private let storage: Data

    /// Opens a package from its bytes.
    ///
    /// - Parameter data: The bytes of a DBPF package.
    /// - Throws: A ``PackageError`` when the data is not a package, is cut
    ///   short, uses a version the library does not read, or points a table or
    ///   resource outside the file.
    public init(data: Data) throws {
        let header = try PackageHeader(reading: data)
        let fileSize = data.count
        let index = try Self.readIndex(in: data, header: header, fileSize: fileSize)
        let holes = try Self.readHoles(in: data, header: header, fileSize: fileSize)
        try Self.validateResources(index, fileSize: fileSize)

        self.majorVersion = header.majorVersion
        self.minorVersion = header.minorVersion
        self.index = index
        self.header = header
        self.holes = holes
        self.storage = data
    }

    /// Returns the package's bytes.
    ///
    /// The header and index are written from the parsed values. Every other
    /// byte, including resource data, holes, and reserved words, stays as it
    /// was read.
    public func encoded() -> Data {
        var output = storage
        let entries = encodedIndex()
        if !entries.isEmpty {
            let start = output.startIndex + Int(header.indexOffset)
            output.replaceSubrange(start..<(start + entries.count), with: entries)
        }
        let headerBytes = header.encoded()
        let start = output.startIndex
        output.replaceSubrange(start..<(start + headerBytes.count), with: headerBytes)
        return output
    }

    private func encodedIndex() -> [UInt8] {
        guard !index.isEmpty else {
            return []
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(index.count * header.indexEntryLength)
        for descriptor in index {
            bytes.appendUInt32(descriptor.type)
            bytes.appendUInt32(descriptor.group)
            bytes.appendUInt32(descriptor.instance)
            if header.usesLongIndex {
                bytes.appendUInt32(descriptor.subtype)
            }
            bytes.appendUInt32(descriptor.offset)
            bytes.appendUInt32(descriptor.size)
        }
        return bytes
    }

    private static func readIndex(
        in data: Data,
        header: PackageHeader,
        fileSize: Int
    ) throws -> [PackedFileDescriptor] {
        let entryLength = header.indexEntryLength
        let length = UInt64(header.indexCount) * UInt64(entryLength)
        try checkRange(field: "index", offset: header.indexOffset, length: length, fileSize: fileSize)
        guard header.indexCount > 0 else {
            return []
        }

        let base = Int(header.indexOffset)
        let count = Int(header.indexCount)
        var descriptors: [PackedFileDescriptor] = []
        descriptors.reserveCapacity(count)
        for index in 0..<count {
            let start = base + index * entryLength
            let field = "index entry \(index)"
            let type = try Binary.uint32(in: data, at: start, field: field)
            let group = try Binary.uint32(in: data, at: start + 4, field: field)
            let instance = try Binary.uint32(in: data, at: start + 8, field: field)
            let subtype: UInt32
            let offsetPosition: Int
            if header.usesLongIndex {
                subtype = try Binary.uint32(in: data, at: start + 12, field: field)
                offsetPosition = start + 16
            } else {
                subtype = 0
                offsetPosition = start + 12
            }
            let offset = try Binary.uint32(in: data, at: offsetPosition, field: field)
            let size = try Binary.uint32(in: data, at: offsetPosition + 4, field: field)
            descriptors.append(PackedFileDescriptor(
                type: type,
                group: group,
                instance: instance,
                subtype: subtype,
                offset: offset,
                size: size
            ))
        }
        return descriptors
    }

    private static func readHoles(
        in data: Data,
        header: PackageHeader,
        fileSize: Int
    ) throws -> [PackageHole] {
        let length = UInt64(header.holeCount) * 8
        try checkRange(field: "hole table", offset: header.holeOffset, length: length, fileSize: fileSize)
        guard header.holeCount > 0 else {
            return []
        }

        let base = Int(header.holeOffset)
        let count = Int(header.holeCount)
        var holes: [PackageHole] = []
        holes.reserveCapacity(count)
        for index in 0..<count {
            let start = base + index * 8
            let field = "hole entry \(index)"
            let offset = try Binary.uint32(in: data, at: start, field: field)
            let size = try Binary.uint32(in: data, at: start + 4, field: field)
            holes.append(PackageHole(offset: offset, size: size))
        }
        return holes
    }

    private static func validateResources(
        _ index: [PackedFileDescriptor],
        fileSize: Int
    ) throws {
        for (position, descriptor) in index.enumerated() {
            let length = UInt64(descriptor.size)
            let end = UInt64(descriptor.offset) + length
            guard end <= UInt64(fileSize) else {
                throw PackageError.outOfRange(
                    field: "resource \(position)",
                    offset: descriptor.offset,
                    length: length,
                    fileSize: fileSize
                )
            }
        }
    }

    private static func checkRange(
        field: String,
        offset: UInt32,
        length: UInt64,
        fileSize: Int
    ) throws {
        let end = UInt64(offset) + length
        guard end <= UInt64(fileSize) else {
            throw PackageError.outOfRange(field: field, offset: offset, length: length, fileSize: fileSize)
        }
    }
}
