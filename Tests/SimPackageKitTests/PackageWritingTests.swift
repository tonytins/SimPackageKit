import Foundation
import Testing
@testable import SimPackageKit

private let directoryType = CompressedFileList.type
private let directoryGroup = CompressedFileList.group
private let directoryInstance = CompressedFileList.instance
private let literalFive: [UInt8] = [0xE0, 1, 2, 3, 4, 0xFD, 5]

private struct DirectoryEntry {
    var type: UInt32
    var group: UInt32
    var instance: UInt32
    var subtype: UInt32 = 0
    var size: UInt32
}

private func compressedResource(_ body: [UInt8], uncompressedSize: UInt32) -> [UInt8] {
    var bytes: [UInt8] = []
    bytes.appendLittleEndian(UInt32(9 + body.count))
    bytes.append(0x10)
    bytes.append(0xFB)
    bytes.append(UInt8((uncompressedSize >> 16) & 0xFF))
    bytes.append(UInt8((uncompressedSize >> 8) & 0xFF))
    bytes.append(UInt8(uncompressedSize & 0xFF))
    bytes.append(contentsOf: body)
    return bytes
}

private func directoryResource(_ data: [UInt8]) -> TestResource {
    TestResource(
        type: directoryType,
        group: directoryGroup,
        instance: directoryInstance,
        data: data
    )
}

private func directoryData(_ entries: [DirectoryEntry], long: Bool) -> [UInt8] {
    var bytes: [UInt8] = []
    for entry in entries {
        bytes.appendLittleEndian(entry.type)
        bytes.appendLittleEndian(entry.group)
        bytes.appendLittleEndian(entry.instance)
        if long {
            bytes.appendLittleEndian(entry.subtype)
        }
        bytes.appendLittleEndian(entry.size)
    }
    return bytes
}

private func compressibleBytes(_ count: Int = 128) -> [UInt8] {
    (0..<count).map { UInt8(truncatingIfNeeded: $0 % 8) }
}

@Test func compressesResourceAndWritesDirectory() throws {
    let compressedBody = compressibleBytes()
    let plainBody: [UInt8] = Array("plain resource".utf8)
    let input = makePackage(
        resources: [
            TestResource(
                type: 0x1111,
                group: 0x2222,
                instance: 0x3333,
                subtype: 0x4444,
                data: compressedBody
            ),
            TestResource(
                type: 0x5555,
                group: 0x6666,
                instance: 0x7777,
                subtype: 0x8888,
                data: plainBody
            ),
        ],
        reserved00: [7, 8, 9],
        created: 0x11111111,
        modified: 0x22222222,
        reserved02: [1, 2, 3, 4, 5, 6, 7, 8]
    )
    let package = try PackageFile(data: input)

    let output = try package.encoded(compressing: [0])
    let written = try PackageFile(data: output)

    #expect(written.index.count == 3)
    let first = written.index[0]
    let second = written.index[1]
    let directory = written.index[2]

    #expect(first.type == 0x1111)
    #expect(first.group == 0x2222)
    #expect(first.instance == 0x3333)
    #expect(first.subtype == 0x4444)
    #expect(second.type == 0x5555)
    #expect(second.group == 0x6666)
    #expect(second.instance == 0x7777)
    #expect(second.subtype == 0x8888)

    #expect(first.offset == UInt32(written.header.headerLength))
    #expect(second.offset == first.offset + first.size)
    #expect(directory.offset == second.offset + second.size)
    #expect(directory.type == directoryType)
    #expect(directory.group == directoryGroup)
    #expect(directory.instance == directoryInstance)
    #expect(directory.subtype == 0)

    let expectedCompressed = try RefPack.compress(Data(compressedBody))
    let firstFile = try written.packedFile(at: 0)
    #expect(firstFile.isCompressed)
    #expect(firstFile.uncompressedSize == UInt32(compressedBody.count))
    #expect(firstFile.uncompressedData == Data(compressedBody))
    #expect(firstFile.storedData == expectedCompressed)

    let secondFile = try written.packedFile(at: 1)
    #expect(!secondFile.isCompressed)
    #expect(secondFile.storedData == Data(plainBody))
    #expect(secondFile.uncompressedData == Data(plainBody))

    let expectedDirectory = directoryData(
        [DirectoryEntry(
            type: first.type,
            group: first.group,
            instance: first.instance,
            subtype: first.subtype,
            size: UInt32(compressedBody.count)
        )],
        long: true
    )
    #expect(try written.storedData(for: directory) == Data(expectedDirectory))
    #expect(directory.size == 20)
    #expect(written.compressedFileList.uncompressedSize(for: ResourceKey(first))
        == UInt32(compressedBody.count))

    #expect(written.header.holeCount == 0)
    #expect(written.header.holeOffset == 0)
    #expect(written.header.holeSize == 0)
    #expect(written.header.indexCount == 3)
    #expect(written.header.indexOffset == directory.offset + directory.size)
    #expect(written.header.indexSize == UInt32(3 * written.header.indexEntryLength))
    #expect(written.header.indexSize == 3 * 24)
    #expect(written.header.reserved00 == [7, 8, 9])
    #expect(written.header.created == 0x11111111)
    #expect(written.header.modified == 0x22222222)
    #expect(written.header.reserved02 == [1, 2, 3, 4, 5, 6, 7, 8])
    #expect(written.majorVersion == 1)
    #expect(written.minorVersion == 1)
    #expect(written.header.indexMinorVersion == 2)
    #expect(written.header.indexMajorVersion == 7)
    #expect(written.encoded() == output)
}

@Test func writesShortDirectoryForShortIndex() throws {
    let body = compressibleBytes()
    let input = makePackage(
        indexMinor: 1,
        resources: [
            TestResource(type: 1, group: 2, instance: 3, subtype: 4, data: body),
        ]
    )
    let package = try PackageFile(data: input)
    let output = try package.encoded(compressing: [0])
    let written = try PackageFile(data: output)

    #expect(!written.header.usesLongIndex)
    #expect(written.index.count == 2)
    let resource = written.index[0]
    let directory = written.index[1]
    #expect(resource.subtype == 0)
    #expect(directory.type == directoryType)
    #expect(directory.subtype == 0)

    let expectedDirectory = directoryData(
        [DirectoryEntry(
            type: 1,
            group: 2,
            instance: 3,
            size: UInt32(body.count)
        )],
        long: false
    )
    #expect(try written.storedData(for: directory) == Data(expectedDirectory))
    #expect(directory.size == 16)
    #expect(written.compressedFileList.uncompressedSize(for: ResourceKey(resource))
        == UInt32(body.count))
    #expect(written.header.indexSize == UInt32(2 * 20))
    #expect(written.header.indexOffset == directory.offset + directory.size)

    let file = try written.packedFile(at: 0)
    #expect(file.isCompressed)
    #expect(file.uncompressedData == Data(body))
}

@Test func recompressesSelectedCompressedResource() throws {
    let resource = TestResource(
        type: 0x10,
        group: 0x20,
        instance: 0x30,
        data: compressedResource(literalFive, uncompressedSize: 5)
    )
    let input = makePackage(resources: [resource])
    let package = try PackageFile(data: input)

    let output = try package.encoded(compressing: [0])
    let written = try PackageFile(data: output)

    #expect(written.index.count == 2)
    let expectedCompressed = try RefPack.compress(Data([1, 2, 3, 4, 5]))
    let file = try written.packedFile(at: 0)
    #expect(file.isCompressed)
    #expect(file.uncompressedSize == 5)
    #expect(file.uncompressedData == Data([1, 2, 3, 4, 5]))
    #expect(file.storedData == expectedCompressed)

    let directory = written.index[1]
    #expect(directory.type == directoryType)
    let expectedDirectory = directoryData(
        [DirectoryEntry(
            type: resource.type,
            group: resource.group,
            instance: resource.instance,
            subtype: resource.subtype,
            size: 5
        )],
        long: true
    )
    #expect(try written.storedData(for: directory) == Data(expectedDirectory))
}

@Test func writesVersion10WithoutDirectory() throws {
    let body = compressibleBytes()
    let plainBody: [UInt8] = [9, 8, 7]
    let input = makePackage(
        major: 1,
        minor: 0,
        resources: [
            TestResource(type: 1, group: 2, instance: 3, data: body),
            TestResource(type: 4, group: 5, instance: 6, data: plainBody),
        ]
    )
    let package = try PackageFile(data: input)
    let output = try package.encoded(compressing: [0])
    let written = try PackageFile(data: output)

    #expect(written.majorVersion == 1)
    #expect(written.minorVersion == 0)
    #expect(!written.header.isExtended)
    #expect(written.header.indexMinorVersion == nil)
    #expect(written.index.count == 2)
    #expect(written.index.allSatisfy { $0.type != directoryType })
    #expect(written.header.holeCount == 0)
    #expect(written.header.holeOffset == 0)
    #expect(written.header.holeSize == 0)
    #expect(written.header.indexOffset == written.index[1].offset + written.index[1].size)
    #expect(written.header.indexSize == 2 * 20)
    #expect(written.header.headerLength == 92)

    let compressedFile = try written.packedFile(at: 0)
    #expect(compressedFile.isCompressed)
    #expect(compressedFile.uncompressedSize == UInt32(body.count))
    #expect(compressedFile.uncompressedData == Data(body))

    let plainFile = try written.packedFile(at: 1)
    #expect(!plainFile.isCompressed)
    #expect(plainFile.uncompressedData == Data(plainBody))
    #expect(written.encoded() == output)
}

@Test func preservesCompressedResourcesAndRebuildsDirectory() throws {
    let firstBody = compressibleBytes(100)
    let secondBody = compressibleBytes(80)
    let firstStored = try RefPack.compress(Data(firstBody))
    let staleDirectory = directoryData(
        [
            DirectoryEntry(
                type: 1,
                group: 2,
                instance: 3,
                subtype: 4,
                size: UInt32(firstBody.count)
            ),
            DirectoryEntry(
                type: 9,
                group: 9,
                instance: 9,
                subtype: 9,
                size: 123
            ),
        ],
        long: true
    )
    let input = makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, subtype: 4, data: Array(firstStored)),
            TestResource(type: 5, group: 6, instance: 7, subtype: 8, data: secondBody),
            directoryResource(staleDirectory),
        ]
    )
    let package = try PackageFile(data: input)

    let output = try package.encoded(compressing: [1])
    let written = try PackageFile(data: output)

    let expectedSecondStored = try RefPack.compress(Data(secondBody))
    #expect(written.index.count == 3)
    #expect(try written.storedData(for: written.index[0]) == firstStored)
    #expect(try written.packedFile(at: 0).uncompressedData == Data(firstBody))
    #expect(try written.packedFile(at: 1).uncompressedData == Data(secondBody))
    #expect(try written.storedData(for: written.index[1]) == expectedSecondStored)

    let directory = written.index[2]
    #expect(directory.type == directoryType)
    let expectedDirectory = directoryData(
        [
            DirectoryEntry(
                type: 1,
                group: 2,
                instance: 3,
                subtype: 4,
                size: UInt32(firstBody.count)
            ),
            DirectoryEntry(
                type: 5,
                group: 6,
                instance: 7,
                subtype: 8,
                size: UInt32(secondBody.count)
            ),
        ],
        long: true
    )
    #expect(try written.storedData(for: directory) == Data(expectedDirectory))
    #expect(written.index.filter { $0.type == directoryType }.count == 1)
    #expect(written.compressedFileList.uncompressedSize(for: ResourceKey(written.index[0]))
        == UInt32(firstBody.count))
    #expect(written.compressedFileList.uncompressedSize(for: ResourceKey(written.index[1]))
        == UInt32(secondBody.count))
}

@Test func keepsDirectorySizeOverHeaderSizeWhenPreserving() throws {
    let resourceData = compressedResource(literalFive, uncompressedSize: 4)
    let resource = TestResource(
        type: 1,
        group: 2,
        instance: 3,
        subtype: 4,
        data: resourceData
    )
    let directory = directoryResource(directoryData(
        [DirectoryEntry(
            type: 1,
            group: 2,
            instance: 3,
            subtype: 4,
            size: 5
        )],
        long: true
    ))
    let package = try PackageFile(data: makePackage(resources: [resource, directory]))

    let output = try package.encoded(compressing: [])
    let written = try PackageFile(data: output)

    #expect(written.index.count == 2)
    #expect(try written.storedData(for: written.index[0]) == Data(resourceData))
    let file = try written.packedFile(at: 0)
    #expect(file.uncompressedSize == 5)
    #expect(file.uncompressedData == Data([1, 2, 3, 4, 5]))

    let writtenDirectory = written.index[1]
    #expect(writtenDirectory.type == directoryType)
    let expectedDirectory = directoryData(
        [DirectoryEntry(
            type: 1,
            group: 2,
            instance: 3,
            subtype: 4,
            size: 5
        )],
        long: true
    )
    #expect(try written.storedData(for: writtenDirectory) == Data(expectedDirectory))
}

@Test func ignoresSelectedDirectoryAndRemovesStaleOne() throws {
    let body = compressibleBytes()
    let directory = directoryResource(directoryData(
        [DirectoryEntry(
            type: 1,
            group: 2,
            instance: 3,
            subtype: 4,
            size: 100
        )],
        long: true
    ))
    let input = makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, subtype: 4, data: body),
            directory,
        ]
    )
    let package = try PackageFile(data: input)

    let onlyDirectorySelected = try package.encoded(compressing: [1])
    let withoutCompressed = try PackageFile(data: onlyDirectorySelected)
    #expect(withoutCompressed.index.count == 1)
    #expect(withoutCompressed.index.allSatisfy { $0.type != directoryType })
    #expect(try withoutCompressed.packedFile(at: 0).uncompressedData == Data(body))
    #expect(!(try withoutCompressed.packedFile(at: 0).isCompressed))

    let bothSelected = try package.encoded(compressing: [0, 1])
    let withCompressed = try PackageFile(data: bothSelected)
    #expect(withCompressed.index.count == 2)
    #expect(withCompressed.index.filter { $0.type == directoryType }.count == 1)
    #expect(withCompressed.index[1].type == directoryType)
    #expect(try withCompressed.packedFile(at: 0).isCompressed)
    #expect(try withCompressed.packedFile(at: 0).uncompressedData == Data(body))
}

@Test func omitsHolesAndCompactsLayout() throws {
    let first: [UInt8] = [1, 2, 3, 4]
    let second: [UInt8] = [5, 6, 7]
    var bytes = Array(makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, data: first),
            TestResource(type: 4, group: 5, instance: 6, data: second),
        ],
        holes: [PackageHole(offset: 100, size: 8)]
    ))
    let secondDescriptorStart = 96 + first.count + second.count + 24
    let secondOffsetField = secondDescriptorStart + 16
    #expect(bytes[secondOffsetField] == 100)
    #expect(bytes[secondOffsetField + 1] == 0)

    bytes.insert(contentsOf: [UInt8](repeating: 0xEE, count: 8), at: 100)
    bytes.writeLittleEndian(
        UInt32(96 + first.count + 8),
        at: secondOffsetField + 8
    )
    bytes.writeLittleEndian(UInt32(96 + first.count + 8 + second.count), at: 0x28)
    bytes.writeLittleEndian(UInt32(96 + first.count + 8 + second.count + 48), at: 0x34)
    let input = Data(bytes)

    let package = try PackageFile(data: input)
    #expect(package.holes == [PackageHole(offset: 100, size: 8)])
    #expect(package.index[1].offset == 108)

    let output = try package.encoded(compressing: [])
    let written = try PackageFile(data: output)

    #expect(written.holes.isEmpty)
    #expect(written.header.holeCount == 0)
    #expect(written.header.holeOffset == 0)
    #expect(written.header.holeSize == 0)
    #expect(written.index[0].offset == 96)
    #expect(written.index[1].offset == 96 + UInt32(first.count))
    #expect(written.header.indexOffset == 96 + UInt32(first.count + second.count))
    #expect(written.header.indexSize == 48)
    #expect(output.count == 96 + first.count + second.count + 48)
    #expect(!output.contains(0xEE))
    #expect(try written.packedFile(at: 0).uncompressedData == Data(first))
    #expect(try written.packedFile(at: 1).uncompressedData == Data(second))
}

@Test func rebuildsEmptyPackage() throws {
    let package = try PackageFile(data: makePackage())
    let output = try package.encoded(compressing: [])
    let written = try PackageFile(data: output)

    #expect(written.index.isEmpty)
    #expect(written.header.indexCount == 0)
    #expect(written.header.indexOffset == 96)
    #expect(written.header.indexSize == 0)
    #expect(output.count == 96)
    #expect(written.encoded() == output)
}

@Test func rejectsOutOfRangePositions() throws {
    let package = try PackageFile(data: makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, data: [4]),
        ]
    ))

    #expect(throws: PackageError.indexOutOfRange(position: 1, count: 1)) {
        try package.encoded(compressing: [1])
    }
    #expect(throws: PackageError.indexOutOfRange(position: -1, count: 1)) {
        try package.encoded(compressing: [-1])
    }
    #expect(throws: PackageError.indexOutOfRange(position: 2, count: 1)) {
        try package.encoded(compressing: [0, 2])
    }
}

@Test func rejectsMalformedSelectedResource() throws {
    let malformed = compressedResource([0x80], uncompressedSize: 10)
    let package = try PackageFile(data: makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, data: malformed),
        ]
    ))

    #expect(throws: PackedFileError.truncatedCommand(offset: 1, needed: 2, available: 0)) {
        try package.encoded(compressing: [0])
    }
}

@Test func validatesUInt32Fields() throws {
    #expect(try PackageWriter.uint32(0, field: "resource size") == 0)
    #expect(try PackageWriter.uint32(UInt64(UInt32.max), field: "resource size") == UInt32.max)
    #expect(throws: PackageError.sizeTooLarge(
        field: "resource size",
        value: UInt64(UInt32.max) + 1,
        maximum: UInt32.max
    )) {
        try PackageWriter.uint32(UInt64(UInt32.max) + 1, field: "resource size")
    }
}
