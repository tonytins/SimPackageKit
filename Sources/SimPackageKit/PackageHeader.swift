import Foundation

/// The DBPF 1.x header.
///
/// Version 1.0 has a 92-byte header. Version 1.1 adds the index minor version
/// at offset `0x3C` and has a 96-byte header. Reserved words are kept raw.
struct PackageHeader: Equatable, Sendable {
    static let identifier: [UInt8] = Array("DBPF".utf8)

    let majorVersion: UInt32
    let minorVersion: UInt32
    let reserved00: [UInt32]
    let created: UInt32
    let modified: UInt32
    let indexMajorVersion: UInt32
    let indexCount: UInt32
    let indexOffset: UInt32
    let indexSize: UInt32
    let holeCount: UInt32
    let holeOffset: UInt32
    let holeSize: UInt32
    let indexMinorVersion: UInt32?
    let reserved02: [UInt32]

    var isExtended: Bool {
        majorVersion > 1 || (majorVersion == 1 && minorVersion >= 1)
    }

    var headerLength: Int {
        isExtended ? 96 : 92
    }

    var usesLongIndex: Bool {
        isExtended && indexMinorVersion == 2
    }

    var indexEntryLength: Int {
        usesLongIndex ? 24 : 20
    }

    init(reading data: Data) throws {
        let magic = try Binary.bytes(in: data, at: 0, count: 4, field: "identifier")
        guard magic == Self.identifier else {
            throw PackageError.notAPackage(found: magic)
        }

        let major = try Binary.uint32(in: data, at: 4, field: "major version")
        let minor = try Binary.uint32(in: data, at: 8, field: "minor version")
        guard major == 1, minor == 0 || minor == 1 else {
            throw PackageError.unsupportedVersion(major: major, minor: minor)
        }

        var reserved00: [UInt32] = []
        reserved00.reserveCapacity(3)
        for index in 0..<3 {
            reserved00.append(try Binary.uint32(in: data, at: 0x0C + index * 4, field: "reserved word"))
        }

        let created = try Binary.uint32(in: data, at: 0x18, field: "created")
        let modified = try Binary.uint32(in: data, at: 0x1C, field: "modified")
        let indexMajorVersion = try Binary.uint32(in: data, at: 0x20, field: "index major version")
        let indexCount = try Binary.uint32(in: data, at: 0x24, field: "index count")
        let indexOffset = try Binary.uint32(in: data, at: 0x28, field: "index offset")
        let indexSize = try Binary.uint32(in: data, at: 0x2C, field: "index size")
        let holeCount = try Binary.uint32(in: data, at: 0x30, field: "hole count")
        let holeOffset = try Binary.uint32(in: data, at: 0x34, field: "hole offset")
        let holeSize = try Binary.uint32(in: data, at: 0x38, field: "hole size")

        let extended = major > 1 || (major == 1 && minor >= 1)
        let indexMinorVersion: UInt32?
        let reservedStart: Int
        if extended {
            let indexMinor = try Binary.uint32(in: data, at: 0x3C, field: "index minor version")
            guard indexMinor == 1 || indexMinor == 2 else {
                throw PackageError.unsupportedIndexVersion(minor: indexMinor)
            }
            indexMinorVersion = indexMinor
            reservedStart = 0x40
        } else {
            indexMinorVersion = nil
            reservedStart = 0x3C
        }

        var reserved02: [UInt32] = []
        reserved02.reserveCapacity(8)
        for index in 0..<8 {
            reserved02.append(try Binary.uint32(in: data, at: reservedStart + index * 4, field: "reserved word"))
        }

        self.majorVersion = major
        self.minorVersion = minor
        self.reserved00 = reserved00
        self.created = created
        self.modified = modified
        self.indexMajorVersion = indexMajorVersion
        self.indexCount = indexCount
        self.indexOffset = indexOffset
        self.indexSize = indexSize
        self.holeCount = holeCount
        self.holeOffset = holeOffset
        self.holeSize = holeSize
        self.indexMinorVersion = indexMinorVersion
        self.reserved02 = reserved02
    }

    func encoded() -> [UInt8] {
        encoded(
            indexCount: indexCount,
            indexOffset: indexOffset,
            indexSize: indexSize,
            holeCount: holeCount,
            holeOffset: holeOffset,
            holeSize: holeSize
        )
    }

    func encoded(indexCount: UInt32, indexOffset: UInt32, indexSize: UInt32) -> [UInt8] {
        encoded(
            indexCount: indexCount,
            indexOffset: indexOffset,
            indexSize: indexSize,
            holeCount: 0,
            holeOffset: 0,
            holeSize: 0
        )
    }

    private func encoded(
        indexCount: UInt32,
        indexOffset: UInt32,
        indexSize: UInt32,
        holeCount: UInt32,
        holeOffset: UInt32,
        holeSize: UInt32
    ) -> [UInt8] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(headerLength)
        bytes.append(contentsOf: Self.identifier)
        bytes.appendUInt32(majorVersion)
        bytes.appendUInt32(minorVersion)
        for word in reserved00 {
            bytes.appendUInt32(word)
        }
        bytes.appendUInt32(created)
        bytes.appendUInt32(modified)
        bytes.appendUInt32(indexMajorVersion)
        bytes.appendUInt32(indexCount)
        bytes.appendUInt32(indexOffset)
        bytes.appendUInt32(indexSize)
        bytes.appendUInt32(holeCount)
        bytes.appendUInt32(holeOffset)
        bytes.appendUInt32(holeSize)
        if let indexMinorVersion {
            bytes.appendUInt32(indexMinorVersion)
        }
        for word in reserved02 {
            bytes.appendUInt32(word)
        }
        return bytes
    }
}
