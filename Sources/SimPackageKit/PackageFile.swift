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
    let compressedFileList: CompressedFileList
    let storage: Data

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
        let compressedFileList = CompressedFileList.read(in: data, header: header, index: index)

        self.majorVersion = header.majorVersion
        self.minorVersion = header.minorVersion
        self.index = index
        self.header = header
        self.holes = holes
        self.compressedFileList = compressedFileList
        self.storage = data
    }

    /// Returns the package's bytes.
    ///
    /// The header and index are written from the parsed values. Every other
    /// byte, including resource data, holes, and reserved words, stays as it
    /// was read. To lay the resources out again with compression, use
    /// ``encoded(compressing:)``.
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

    /// Writes the package with its resources laid out again, compressing the
    /// resources at the given positions in ``index``.
    ///
    /// Resources stay in index order, holes are omitted, and every offset and
    /// size is recalculated. Resources not listed in `positions` keep their
    /// stored bytes, compressed or plain. Existing directory resources are
    /// dropped and replaced by a new directory listing every compressed
    /// resource in a version 1.1 package; version 1.0 packages get no
    /// directory.
    ///
    /// - Parameter positions: Positions in ``index`` whose resources should be
    ///   encoded with RefPack. Directory positions are ignored.
    /// - Returns: The rebuilt package bytes.
    /// - Throws: ``PackageError/indexOutOfRange(position:count:)`` when a
    ///   position is outside ``index``,
    ///   ``PackageError/sizeTooLarge(field:value:maximum:)`` when a size or
    ///   offset does not fit a 32-bit field, or a ``PackedFileError`` when a
    ///   selected resource cannot be decoded or is too large to encode.
    public func encoded(compressing positions: [Int]) throws -> Data {
        try PackageWriter.encode(self, compressing: positions)
    }

    /// Returns the bytes a resource occupies in the package.
    ///
    /// The bytes are returned exactly as stored, including the 9-byte RefPack
    /// header when the resource is compressed.
    ///
    /// - Parameter descriptor: A descriptor from ``index``.
    /// - Returns: The resource's stored bytes.
    /// - Throws: ``PackageError/outOfRange(field:offset:length:fileSize:)``
    ///   when the descriptor points outside the package.
    public func storedData(for descriptor: PackedFileDescriptor) throws -> Data {
        let start = UInt64(descriptor.offset)
        let end = start + UInt64(descriptor.size)
        guard end <= UInt64(storage.count) else {
            throw PackageError.outOfRange(
                field: "resource",
                offset: descriptor.offset,
                length: UInt64(descriptor.size),
                fileSize: storage.count
            )
        }
        let lower = storage.startIndex + Int(descriptor.offset)
        return storage[lower..<(lower + Int(descriptor.size))]
    }

    /// Returns a resource with its compressed data decoded.
    ///
    /// Package version 1.1 takes the uncompressed size from the compressed
    /// file directory when it has an entry; otherwise the 3-byte header is
    /// used. Version 1.0 always uses the 3-byte header, as SimPE does.
    ///
    /// - Parameter descriptor: A descriptor from ``index``.
    /// - Returns: The resource and its decoded bytes.
    /// - Throws: A ``PackageError`` when the descriptor points outside the
    ///   package, or a ``PackedFileError`` when the compressed stream is
    ///   malformed.
    public func packedFile(for descriptor: PackedFileDescriptor) throws -> PackedFile {
        let stored = try storedData(for: descriptor)
        let declared: UInt32?
        if majorVersion == 1 && minorVersion == 1 {
            declared = compressedFileList.uncompressedSize(for: ResourceKey(descriptor))
        } else {
            declared = nil
        }
        return try PackedFile(descriptor: descriptor, storedData: stored, declaredSize: declared)
    }

    /// Returns the resource at a position in ``index``.
    ///
    /// - Parameter position: A position in ``index``.
    /// - Returns: The resource and its decoded bytes.
    /// - Throws: ``PackageError/indexOutOfRange(position:count:)`` when the
    ///   position is outside the index, or the errors from
    ///   ``packedFile(for:)``.
    public func packedFile(at position: Int) throws -> PackedFile {
        guard index.indices.contains(position) else {
            throw PackageError.indexOutOfRange(position: position, count: index.count)
        }
        return try packedFile(for: index[position])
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

extension Data {
    /// Returns the bytes a descriptor points at, or nil when they are outside
    /// the data.
    func resourceSlice(for descriptor: PackedFileDescriptor) -> Data? {
        let start = UInt64(descriptor.offset)
        let end = start + UInt64(descriptor.size)
        guard end <= UInt64(count) else { return nil }
        let lower = startIndex + Int(descriptor.offset)
        return self[lower..<(lower + Int(descriptor.size))]
    }
}
