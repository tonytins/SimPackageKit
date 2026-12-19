import Foundation

/// Lays out a package from its resources.
struct PackageWriter {
    static func encode(_ package: PackageFile, compressing positions: [Int]) throws -> Data {
        for position in positions where !package.index.indices.contains(position) {
            throw PackageError.indexOutOfRange(position: position, count: package.index.count)
        }
        let selected = Set(positions)
        let header = package.header
        let usesLongIndex = header.usesLongIndex

        var output = Data(repeating: 0, count: header.headerLength)
        var descriptors: [PackedFileDescriptor] = []
        var compressedEntries: [(key: ResourceKey, size: UInt32)] = []

        for (position, descriptor) in package.index.enumerated() {
            guard descriptor.type != CompressedFileList.type else { continue }

            let offset = try uint32(UInt64(output.count), field: "resource offset")
            let stored: Data
            var compressedSize: UInt32?

            if selected.contains(position) {
                let packed = try package.packedFile(for: descriptor)
                stored = try RefPack.compress(packed.uncompressedData)
                compressedSize = try uint32(
                    UInt64(packed.uncompressedData.count),
                    field: "resource uncompressed size"
                )
            } else {
                guard let slice = package.storage.resourceSlice(for: descriptor) else {
                    throw PackageError.outOfRange(
                        field: "resource \(position)",
                        offset: descriptor.offset,
                        length: UInt64(descriptor.size),
                        fileSize: package.storage.count
                    )
                }
                stored = slice
                if RefPack.isCompressed(stored) {
                    compressedSize = try uncompressedSize(for: descriptor, stored: stored, in: package)
                }
            }

            let size = try uint32(UInt64(stored.count), field: "resource size")
            descriptors.append(PackedFileDescriptor(
                type: descriptor.type,
                group: descriptor.group,
                instance: descriptor.instance,
                subtype: descriptor.subtype,
                offset: offset,
                size: size
            ))
            output.append(stored)
            if let compressedSize {
                compressedEntries.append((key: ResourceKey(descriptor), size: compressedSize))
            }
        }

        if header.isExtended, !compressedEntries.isEmpty {
            let directory = encodeDirectory(compressedEntries, longEntries: usesLongIndex)
            let offset = try uint32(UInt64(output.count), field: "directory offset")
            let size = try uint32(UInt64(directory.count), field: "directory size")
            descriptors.append(PackedFileDescriptor(
                type: CompressedFileList.type,
                group: CompressedFileList.group,
                instance: CompressedFileList.instance,
                offset: offset,
                size: size
            ))
            output.append(directory)
        }

        let indexOffset = try uint32(UInt64(output.count), field: "index offset")
        let indexCount = try uint32(UInt64(descriptors.count), field: "index count")
        let indexSize = try uint32(
            UInt64(descriptors.count) * UInt64(header.indexEntryLength),
            field: "index size"
        )
        var indexBytes: [UInt8] = []
        indexBytes.reserveCapacity(descriptors.count * header.indexEntryLength)
        for descriptor in descriptors {
            indexBytes.appendUInt32(descriptor.type)
            indexBytes.appendUInt32(descriptor.group)
            indexBytes.appendUInt32(descriptor.instance)
            if usesLongIndex {
                indexBytes.appendUInt32(descriptor.subtype)
            }
            indexBytes.appendUInt32(descriptor.offset)
            indexBytes.appendUInt32(descriptor.size)
        }
        output.append(contentsOf: indexBytes)

        let headerBytes = header.encoded(
            indexCount: indexCount,
            indexOffset: indexOffset,
            indexSize: indexSize
        )
        let start = output.startIndex
        output.replaceSubrange(start..<(start + headerBytes.count), with: headerBytes)
        return output
    }

    static func uint32(_ value: UInt64, field: String) throws -> UInt32 {
        guard let converted = UInt32(exactly: value) else {
            throw PackageError.sizeTooLarge(field: field, value: value, maximum: UInt32.max)
        }
        return converted
    }

    private static func uncompressedSize(
        for descriptor: PackedFileDescriptor,
        stored: Data,
        in package: PackageFile
    ) throws -> UInt32 {
        guard let headerSize = RefPack.uncompressedSize(in: stored) else {
            throw PackedFileError.truncatedHeader(available: stored.count)
        }
        if package.majorVersion == 1, package.minorVersion == 1,
           let directorySize = package.compressedFileList.uncompressedSize(for: ResourceKey(descriptor)) {
            return directorySize
        }
        return headerSize
    }

    private static func encodeDirectory(
        _ entries: [(key: ResourceKey, size: UInt32)],
        longEntries: Bool
    ) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(entries.count * (longEntries ? 20 : 16))
        for entry in entries {
            bytes.appendUInt32(entry.key.type)
            bytes.appendUInt32(entry.key.group)
            bytes.appendUInt32(entry.key.instance)
            if longEntries {
                bytes.appendUInt32(entry.key.subtype)
            }
            bytes.appendUInt32(entry.size)
        }
        return Data(bytes)
    }
}
