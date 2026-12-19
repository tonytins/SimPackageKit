import Foundation

/// The compressed file directory, a DIR resource that lists the uncompressed
/// size of each compressed resource in a package.
///
/// The directory is keyed like the package index. Package version 1.1 uses its
/// sizes as the authoritative uncompressed size; version 1.0 does not. A
/// directory that cannot be read is ignored, and the 3-byte header remains the
/// fallback.
struct CompressedFileList: Sendable {
    static let type: UInt32 = 0xE86B1EEF
    static let group: UInt32 = 0xE86B1EEF
    static let instance: UInt32 = 0x286B1F03

    private let sizes: [ResourceKey: UInt32]
    private let usesSubtype: Bool

    init(sizes: [ResourceKey: UInt32] = [:], usesSubtype: Bool = true) {
        self.sizes = sizes
        self.usesSubtype = usesSubtype
    }

    func uncompressedSize(for key: ResourceKey) -> UInt32? {
        if usesSubtype {
            return sizes[key]
        }
        return sizes[ResourceKey(type: key.type, group: key.group, instance: key.instance)]
    }

    /// Reads the directory from a package.
    ///
    /// Entries are written in the package's index layout, short or long. Some
    /// packages use the other layout, so both are parsed and the one matching
    /// more compressed resources wins.
    static func read(
        in data: Data,
        header: PackageHeader,
        index: [PackedFileDescriptor]
    ) -> CompressedFileList {
        let compressedKeys = Set(index.compactMap { descriptor -> ResourceKey? in
            guard let stored = data.resourceSlice(for: descriptor),
                  RefPack.isCompressed(stored) else {
                return nil
            }
            return ResourceKey(descriptor)
        })
        guard !compressedKeys.isEmpty else {
            return CompressedFileList()
        }

        guard let descriptor = index.first(where: {
            $0.type == type && $0.group == group && $0.instance == instance && $0.subtype == 0
        }), let raw = data.resourceSlice(for: descriptor) else {
            return CompressedFileList()
        }

        let body: Data
        if RefPack.isCompressed(raw) {
            guard let size = RefPack.uncompressedSize(in: raw),
                  let decoded = try? RefPack.decompress(raw, uncompressedSize: size) else {
                return CompressedFileList()
            }
            body = decoded
        } else {
            body = raw
        }

        let bytes = Array(body)
        let expectedLong = header.usesLongIndex
        let expected = parse(bytes, longEntries: expectedLong)
        let alternate = parse(bytes, longEntries: !expectedLong)
        let expectedMatches = matchCount(expected, longEntries: expectedLong, compressedKeys: compressedKeys)
        let alternateMatches = matchCount(alternate, longEntries: !expectedLong, compressedKeys: compressedKeys)
        if alternateMatches > expectedMatches {
            return CompressedFileList(sizes: alternate, usesSubtype: !expectedLong)
        }
        return CompressedFileList(sizes: expected, usesSubtype: expectedLong)
    }

    private static func matchCount(
        _ sizes: [ResourceKey: UInt32],
        longEntries: Bool,
        compressedKeys: Set<ResourceKey>
    ) -> Int {
        if longEntries {
            return sizes.keys.filter(compressedKeys.contains).count
        }
        let shortKeys = Set(compressedKeys.map {
            ResourceKey(type: $0.type, group: $0.group, instance: $0.instance)
        })
        return sizes.keys.filter(shortKeys.contains).count
    }

    private static func parse(_ bytes: [UInt8], longEntries: Bool) -> [ResourceKey: UInt32] {
        let entryLength = longEntries ? 20 : 16
        guard bytes.count >= entryLength else {
            return [:]
        }
        let count = bytes.count / entryLength
        var sizes: [ResourceKey: UInt32] = [:]
        sizes.reserveCapacity(count)
        for position in 0..<count {
            let start = position * entryLength
            let type = readUInt32(bytes, at: start)
            let group = readUInt32(bytes, at: start + 4)
            let instance = readUInt32(bytes, at: start + 8)
            let subtype: UInt32
            let sizeOffset: Int
            if longEntries {
                subtype = readUInt32(bytes, at: start + 12)
                sizeOffset = start + 16
            } else {
                subtype = 0
                sizeOffset = start + 12
            }
            let size = readUInt32(bytes, at: sizeOffset)
            let key = ResourceKey(
                type: type,
                group: group,
                instance: instance,
                subtype: subtype
            )
            if sizes[key] == nil {
                sizes[key] = size
            }
        }
        return sizes
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | UInt32(bytes[offset + 1]) << 8
            | UInt32(bytes[offset + 2]) << 16
            | UInt32(bytes[offset + 3]) << 24
    }
}
