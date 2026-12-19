import Foundation
import Testing
@testable import SimPackageKit

private struct TestResource {
    var type: UInt32
    var group: UInt32
    var instance: UInt32
    var subtype: UInt32 = 0
    var data: [UInt8]
}

private func makePackage(
    major: UInt32 = 1,
    minor: UInt32 = 1,
    indexMinor: UInt32 = 2,
    indexMajor: UInt32 = 7,
    resources: [TestResource] = [],
    holes: [PackageHole] = [],
    reserved00: [UInt32] = [0, 0, 0],
    created: UInt32 = 0,
    modified: UInt32 = 0,
    reserved02: [UInt32] = Array(repeating: 0, count: 8)
) -> Data {
    let extended = major > 1 || (major == 1 && minor >= 1)
    let headerLength = extended ? 96 : 92
    var bytes = Array(repeating: UInt8(0), count: headerLength)

    var descriptors: [PackedFileDescriptor] = []
    for resource in resources {
        let offset = UInt32(bytes.count)
        bytes.append(contentsOf: resource.data)
        descriptors.append(PackedFileDescriptor(
            type: resource.type,
            group: resource.group,
            instance: resource.instance,
            subtype: resource.subtype,
            offset: offset,
            size: UInt32(resource.data.count)
        ))
    }

    let indexOffset = UInt32(bytes.count)
    let usesLongIndex = extended && indexMinor == 2
    for descriptor in descriptors {
        bytes.appendLittleEndian(descriptor.type)
        bytes.appendLittleEndian(descriptor.group)
        bytes.appendLittleEndian(descriptor.instance)
        if usesLongIndex {
            bytes.appendLittleEndian(descriptor.subtype)
        }
        bytes.appendLittleEndian(descriptor.offset)
        bytes.appendLittleEndian(descriptor.size)
    }
    let indexSize = UInt32(bytes.count) - indexOffset

    let holeOffset = UInt32(bytes.count)
    for hole in holes {
        bytes.appendLittleEndian(hole.offset)
        bytes.appendLittleEndian(hole.size)
    }
    let holeSize = UInt32(bytes.count) - holeOffset

    bytes.replaceSubrange(0..<4, with: Array("DBPF".utf8))
    bytes.writeLittleEndian(major, at: 4)
    bytes.writeLittleEndian(minor, at: 8)
    for (index, word) in reserved00.enumerated() {
        bytes.writeLittleEndian(word, at: 0x0C + index * 4)
    }
    bytes.writeLittleEndian(created, at: 0x18)
    bytes.writeLittleEndian(modified, at: 0x1C)
    bytes.writeLittleEndian(indexMajor, at: 0x20)
    bytes.writeLittleEndian(UInt32(descriptors.count), at: 0x24)
    bytes.writeLittleEndian(indexOffset, at: 0x28)
    bytes.writeLittleEndian(indexSize, at: 0x2C)
    bytes.writeLittleEndian(UInt32(holes.count), at: 0x30)
    bytes.writeLittleEndian(holeOffset, at: 0x34)
    bytes.writeLittleEndian(holeSize, at: 0x38)
    if extended {
        bytes.writeLittleEndian(indexMinor, at: 0x3C)
    }
    let reservedStart = extended ? 0x40 : 0x3C
    for (index, word) in reserved02.enumerated() {
        bytes.writeLittleEndian(word, at: reservedStart + index * 4)
    }
    return Data(bytes)
}

private func patching(_ data: Data, at offset: Int, with value: UInt32) -> Data {
    var bytes = Array(data)
    bytes.writeLittleEndian(value, at: offset)
    return Data(bytes)
}

private extension Array where Element == UInt8 {
    mutating func appendLittleEndian(_ value: UInt32) {
        append(UInt8(truncatingIfNeeded: value))
        append(UInt8(truncatingIfNeeded: value >> 8))
        append(UInt8(truncatingIfNeeded: value >> 16))
        append(UInt8(truncatingIfNeeded: value >> 24))
    }

    mutating func writeLittleEndian(_ value: UInt32, at offset: Int) {
        self[offset] = UInt8(truncatingIfNeeded: value)
        self[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
        self[offset + 2] = UInt8(truncatingIfNeeded: value >> 16)
        self[offset + 3] = UInt8(truncatingIfNeeded: value >> 24)
    }
}

@Test func readsVersion11LongIndex() throws {
    let input = makePackage(
        resources: [
            TestResource(
                type: 0x12345678,
                group: 0xFFFFFFFF,
                instance: 0x9ABCDEF0,
                subtype: 0x11223344,
                data: [1, 2, 3, 4]
            ),
            TestResource(
                type: 0x00000002,
                group: 0x00000003,
                instance: 0x00000004,
                subtype: 0x00000005,
                data: [9, 8, 7]
            ),
        ],
        holes: [
            PackageHole(offset: 0, size: 16),
            PackageHole(offset: 100, size: 4),
        ],
        reserved00: [7, 8, 9],
        created: 0x11111111,
        modified: 0x22222222,
        reserved02: [1, 2, 3, 4, 5, 6, 7, 8]
    )

    let package = try PackageFile(data: input)

    #expect(package.majorVersion == 1)
    #expect(package.minorVersion == 1)
    #expect(package.index == [
        PackedFileDescriptor(
            type: 0x12345678,
            group: 0xFFFFFFFF,
            instance: 0x9ABCDEF0,
            subtype: 0x11223344,
            offset: 96,
            size: 4
        ),
        PackedFileDescriptor(
            type: 2,
            group: 3,
            instance: 4,
            subtype: 5,
            offset: 100,
            size: 3
        ),
    ])
    #expect(package.holes == [
        PackageHole(offset: 0, size: 16),
        PackageHole(offset: 100, size: 4),
    ])
    #expect(package.header.indexMajorVersion == 7)
    #expect(package.header.created == 0x11111111)
    #expect(package.header.modified == 0x22222222)
    #expect(package.header.reserved00 == [7, 8, 9])
    #expect(package.header.reserved02 == [1, 2, 3, 4, 5, 6, 7, 8])
    #expect(package.encoded() == input)
}

@Test func readsVersion11ShortIndex() throws {
    let input = makePackage(
        indexMinor: 1,
        resources: [
            TestResource(type: 1, group: 2, instance: 3, subtype: 99, data: [10, 20]),
        ]
    )

    let package = try PackageFile(data: input)

    #expect(package.majorVersion == 1)
    #expect(package.minorVersion == 1)
    #expect(package.header.indexMinorVersion == 1)
    #expect(package.index == [
        PackedFileDescriptor(type: 1, group: 2, instance: 3, offset: 96, size: 2),
    ])
    #expect(package.encoded() == input)
}

@Test func readsVersion10ShortIndex() throws {
    let input = makePackage(
        major: 1,
        minor: 0,
        indexMinor: 2,
        resources: [
            TestResource(type: 0xAA, group: 0xBB, instance: 0xCC, subtype: 0xDD, data: [1, 2, 3]),
        ],
        reserved02: [11, 12, 13, 14, 15, 16, 17, 18]
    )

    let package = try PackageFile(data: input)

    #expect(package.majorVersion == 1)
    #expect(package.minorVersion == 0)
    #expect(package.header.indexMinorVersion == nil)
    #expect(package.header.reserved02 == [11, 12, 13, 14, 15, 16, 17, 18])
    #expect(package.index == [
        PackedFileDescriptor(type: 0xAA, group: 0xBB, instance: 0xCC, offset: 92, size: 3),
    ])
    #expect(package.encoded() == input)
}

@Test func roundTripsEmptyPackages() throws {
    for minor: UInt32 in [0, 1] {
        for indexMinor: UInt32 in [1, 2] {
            let input = makePackage(major: 1, minor: minor, indexMinor: indexMinor)
            let package = try PackageFile(data: input)
            #expect(package.index.isEmpty)
            #expect(package.holes.isEmpty)
            #expect(package.encoded() == input)
        }
    }
}

@Test func readsSlicedData() throws {
    let input = makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, subtype: 4, data: [5, 6, 7]),
        ]
    )
    var full = Data([0xAA, 0xBB, 0xCC])
    full.append(input)
    full.append(contentsOf: [0xDD, 0xEE])

    let slice = full[3..<(3 + input.count)]
    let package = try PackageFile(data: slice)

    #expect(package.index == [
        PackedFileDescriptor(type: 1, group: 2, instance: 3, subtype: 4, offset: 96, size: 3),
    ])
    #expect(package.encoded() == input)
}

@Test func rejectsNonPackage() {
    let input = Data("NOPE".utf8)
    #expect(throws: PackageError.notAPackage(found: Array("NOPE".utf8))) {
        try PackageFile(data: input)
    }
}

@Test func reportsTruncatedIdentifier() {
    #expect(throws: PackageError.truncated(field: "identifier", offset: 0, needed: 4, available: 2)) {
        try PackageFile(data: Data([0x44, 0x42]))
    }
    #expect(throws: PackageError.truncated(field: "identifier", offset: 0, needed: 4, available: 0)) {
        try PackageFile(data: Data())
    }
}

@Test func reportsTruncatedHeader() {
    let input = makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, data: [4]),
        ]
    )
    #expect(throws: PackageError.truncated(field: "index offset", offset: 0x28, needed: 4, available: 0)) {
        try PackageFile(data: input.prefix(0x28))
    }
    #expect(throws: PackageError.truncated(field: "reserved word", offset: 88, needed: 4, available: 2)) {
        try PackageFile(data: input.prefix(90))
    }
}

@Test func rejectsUnsupportedPackageVersion() {
    var sporeStyle: [UInt8] = Array("DBPF".utf8)
    sporeStyle.appendLittleEndian(2)
    sporeStyle.appendLittleEndian(0)
    #expect(throws: PackageError.unsupportedVersion(major: 2, minor: 0)) {
        try PackageFile(data: Data(sporeStyle))
    }

    var newer: [UInt8] = Array("DBPF".utf8)
    newer.appendLittleEndian(1)
    newer.appendLittleEndian(2)
    #expect(throws: PackageError.unsupportedVersion(major: 1, minor: 2)) {
        try PackageFile(data: Data(newer))
    }
}

@Test func rejectsUnsupportedIndexVersion() {
    let input = makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, data: []),
        ]
    )
    #expect(throws: PackageError.unsupportedIndexVersion(minor: 3)) {
        try PackageFile(data: patching(input, at: 0x3C, with: 3))
    }
    #expect(throws: PackageError.unsupportedIndexVersion(minor: 0)) {
        try PackageFile(data: patching(input, at: 0x3C, with: 0))
    }
}

@Test func reportsIndexOutOfRange() throws {
    let input = makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, data: [4, 5]),
        ]
    )
    let package = try PackageFile(data: input)
    let indexOffset = package.header.indexOffset
    let fileSize = input.count
    #expect(indexOffset == 98)
    #expect(fileSize == 122)

    let hugeCount = patching(input, at: 0x24, with: 0xFFFFFFFF)
    #expect(throws: PackageError.outOfRange(
        field: "index",
        offset: indexOffset,
        length: UInt64(UInt32.max) * 24,
        fileSize: fileSize
    )) {
        try PackageFile(data: hugeCount)
    }

    let offsetPastEnd = patching(input, at: 0x28, with: UInt32(fileSize + 1))
    #expect(throws: PackageError.outOfRange(
        field: "index",
        offset: UInt32(fileSize + 1),
        length: 24,
        fileSize: fileSize
    )) {
        try PackageFile(data: offsetPastEnd)
    }
}

@Test func reportsHoleTableOutOfRange() throws {
    let input = makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, data: [4]),
        ],
        holes: [
            PackageHole(offset: 0, size: 8),
        ]
    )
    let package = try PackageFile(data: input)
    let holeOffset = package.header.holeOffset
    let fileSize = input.count
    #expect(holeOffset == 121)
    #expect(fileSize == 129)

    let hugeCount = patching(input, at: 0x30, with: 100)
    #expect(throws: PackageError.outOfRange(
        field: "hole table",
        offset: holeOffset,
        length: 800,
        fileSize: fileSize
    )) {
        try PackageFile(data: hugeCount)
    }
}

@Test func reportsResourceOutOfRange() throws {
    let input = makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, data: [4]),
            TestResource(type: 5, group: 6, instance: 7, data: [8, 9]),
        ]
    )
    let package = try PackageFile(data: input)
    let secondEntry = Int(package.header.indexOffset) + 24
    let fileSize = input.count
    #expect(package.header.indexOffset == 99)
    #expect(fileSize == 147)

    let oversized = patching(
        patching(input, at: secondEntry + 16, with: 100),
        at: secondEntry + 20,
        with: 100
    )
    #expect(throws: PackageError.outOfRange(
        field: "resource 1",
        offset: 100,
        length: 100,
        fileSize: fileSize
    )) {
        try PackageFile(data: oversized)
    }

    let wrapped = patching(
        patching(input, at: secondEntry + 16, with: 0xFFFFFFF0),
        at: secondEntry + 20,
        with: 0x20
    )
    #expect(throws: PackageError.outOfRange(
        field: "resource 1",
        offset: 0xFFFFFFF0,
        length: 0x20,
        fileSize: fileSize
    )) {
        try PackageFile(data: wrapped)
    }
}

@Test func describesErrors() {
    #expect(
        PackageError.notAPackage(found: [0x00, 0x01, 0x02, 0x03]).errorDescription
            == "Not a package: expected DBPF at offset 0, found 00 01 02 03."
    )
    #expect(
        PackageError.truncated(field: "index offset", offset: 40, needed: 4, available: 0).errorDescription
            == "Truncated index offset at offset 40: 4 bytes needed, 0 available."
    )
    #expect(
        PackageError.unsupportedVersion(major: 2, minor: 0).errorDescription
            == "Unsupported package version 2.0."
    )
    #expect(
        PackageError.unsupportedIndexVersion(minor: 3).errorDescription
            == "Unsupported index version 3."
    )
    #expect(
        PackageError.outOfRange(field: "index", offset: 96, length: 48, fileSize: 120).errorDescription
            == "Out of range: index at offset 96 with length 48, file is 120 bytes."
    )
}
