import Foundation
import Testing
@testable import SimPackageKit

private let directoryType: UInt32 = 0xE86B1EEF
private let directoryGroup: UInt32 = 0xE86B1EEF
private let directoryInstance: UInt32 = 0x286B1F03

private let literalFive: [UInt8] = [0xE0, 1, 2, 3, 4, 0xFD, 5]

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

private func stored(_ body: [UInt8], uncompressedSize: UInt32) -> Data {
    Data(compressedResource(body, uncompressedSize: uncompressedSize))
}

private func directoryEntry(
    type: UInt32,
    group: UInt32,
    instance: UInt32,
    subtype: UInt32 = 0,
    uncompressedSize: UInt32,
    long: Bool
) -> [UInt8] {
    var bytes: [UInt8] = []
    bytes.appendLittleEndian(type)
    bytes.appendLittleEndian(group)
    bytes.appendLittleEndian(instance)
    if long {
        bytes.appendLittleEndian(subtype)
    }
    bytes.appendLittleEndian(uncompressedSize)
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

@Test func readsPlainResource() throws {
    let input = makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, subtype: 4, data: [5, 6, 7]),
        ]
    )
    let package = try PackageFile(data: input)
    let descriptor = try #require(package.index.first)

    #expect(try package.storedData(for: descriptor) == Data([5, 6, 7]))

    let file = try package.packedFile(for: descriptor)
    #expect(file.descriptor == descriptor)
    #expect(!file.isCompressed)
    #expect(file.uncompressedSize == 3)
    #expect(file.storedData == Data([5, 6, 7]))
    #expect(file.uncompressedData == Data([5, 6, 7]))
    #expect(package.encoded() == input)
}

@Test func readsCompressedResourceWithHeaderSize() throws {
    let input = makePackage(
        resources: [
            TestResource(
                type: 1,
                group: 2,
                instance: 3,
                subtype: 4,
                data: compressedResource(literalFive, uncompressedSize: 5)
            ),
        ]
    )
    let package = try PackageFile(data: input)
    let descriptor = try #require(package.index.first)

    let file = try package.packedFile(for: descriptor)
    #expect(file.isCompressed)
    #expect(file.uncompressedSize == 5)
    #expect(file.storedData.count == 9 + literalFive.count)
    #expect(file.uncompressedData == Data([1, 2, 3, 4, 5]))
    #expect(package.encoded() == input)
}

@Test func readsVersion11LongDirectory() throws {
    let resource = TestResource(
        type: 1,
        group: 2,
        instance: 3,
        subtype: 4,
        data: compressedResource(literalFive, uncompressedSize: 4)
    )
    let directory = directoryResource(directoryEntry(
        type: 1,
        group: 2,
        instance: 3,
        subtype: 4,
        uncompressedSize: 5,
        long: true
    ))
    let package = try PackageFile(data: makePackage(resources: [resource, directory]))
    let descriptor = try #require(package.index.first)

    let file = try package.packedFile(for: descriptor)
    #expect(file.uncompressedSize == 5)
    #expect(file.uncompressedData == Data([1, 2, 3, 4, 5]))
}

@Test func readsVersion11ShortDirectory() throws {
    let resource = TestResource(
        type: 1,
        group: 2,
        instance: 3,
        subtype: 4,
        data: compressedResource(literalFive, uncompressedSize: 4)
    )
    let directory = directoryResource(directoryEntry(
        type: 1,
        group: 2,
        instance: 3,
        uncompressedSize: 5,
        long: false
    ))
    let package = try PackageFile(
        data: makePackage(indexMinor: 1, resources: [resource, directory])
    )
    let descriptor = try #require(package.index.first)

    let file = try package.packedFile(for: descriptor)
    #expect(file.uncompressedSize == 5)
    #expect(file.uncompressedData == Data([1, 2, 3, 4, 5]))
}

@Test func usesHeaderSizeForVersion10() throws {
    let resource = TestResource(
        type: 1,
        group: 2,
        instance: 3,
        data: compressedResource(literalFive, uncompressedSize: 5)
    )
    let directory = directoryResource(directoryEntry(
        type: 1,
        group: 2,
        instance: 3,
        uncompressedSize: 4,
        long: false
    ))
    let package = try PackageFile(
        data: makePackage(major: 1, minor: 0, resources: [resource, directory])
    )
    let descriptor = try #require(package.index.first)

    let file = try package.packedFile(for: descriptor)
    #expect(file.uncompressedSize == 5)
    #expect(file.uncompressedData == Data([1, 2, 3, 4, 5]))
}

@Test func fallsBackWhenDirectoryIsMissing() throws {
    let input = makePackage(
        resources: [
            TestResource(
                type: 1,
                group: 2,
                instance: 3,
                data: compressedResource(literalFive, uncompressedSize: 5)
            ),
        ]
    )
    let package = try PackageFile(data: input)
    let descriptor = try #require(package.index.first)

    let file = try package.packedFile(for: descriptor)
    #expect(file.uncompressedSize == 5)
    #expect(file.uncompressedData == Data([1, 2, 3, 4, 5]))
}

@Test func ignoresMalformedDirectory() throws {
    let resource = TestResource(
        type: 1,
        group: 2,
        instance: 3,
        data: compressedResource(literalFive, uncompressedSize: 5)
    )
    let directory = directoryResource([1, 2, 3])
    let package = try PackageFile(data: makePackage(resources: [resource, directory]))
    let descriptor = try #require(package.index.first)

    let file = try package.packedFile(for: descriptor)
    #expect(file.uncompressedSize == 5)
    #expect(file.uncompressedData == Data([1, 2, 3, 4, 5]))
}

@Test func readsCompressedDirectory() throws {
    let entry = directoryEntry(
        type: 1,
        group: 2,
        instance: 3,
        subtype: 4,
        uncompressedSize: 5,
        long: true
    )
    let directoryData = compressedResource(
        [0xE4] + entry + [0xFC],
        uncompressedSize: 20
    )
    let resource = TestResource(
        type: 1,
        group: 2,
        instance: 3,
        subtype: 4,
        data: compressedResource(literalFive, uncompressedSize: 4)
    )
    let directory = directoryResource(directoryData)
    let package = try PackageFile(data: makePackage(resources: [resource, directory]))
    let descriptor = try #require(package.index.first)

    let file = try package.packedFile(for: descriptor)
    #expect(file.uncompressedSize == 5)
    #expect(file.uncompressedData == Data([1, 2, 3, 4, 5]))
}

@Test func switchesDirectoryLayoutWhenEntriesDoNotMatch() throws {
    let resources = (0..<5).map { index in
        TestResource(
            type: UInt32(index + 1),
            group: 2,
            instance: 3,
            subtype: 4,
            data: compressedResource(literalFive, uncompressedSize: 4)
        )
    }
    let entries = resources.flatMap { resource in
        directoryEntry(
            type: resource.type,
            group: resource.group,
            instance: resource.instance,
            subtype: resource.subtype,
            uncompressedSize: 5,
            long: false
        )
    }
    let package = try PackageFile(
        data: makePackage(resources: resources + [directoryResource(entries)])
    )

    for descriptor in package.index where descriptor.type != directoryType {
        let file = try package.packedFile(for: descriptor)
        #expect(file.uncompressedSize == 5)
        #expect(file.uncompressedData == Data([1, 2, 3, 4, 5]))
    }
}

@Test func reportsPositionOutOfRange() throws {
    let input = makePackage(
        resources: [
            TestResource(type: 1, group: 2, instance: 3, data: [4]),
        ]
    )
    let package = try PackageFile(data: input)

    #expect(throws: PackageError.indexOutOfRange(position: 1, count: 1)) {
        try package.packedFile(at: 1)
    }
    #expect(throws: PackageError.indexOutOfRange(position: -1, count: 1)) {
        try package.packedFile(at: -1)
    }
}

@Test func reportsStoredDataOutOfRange() throws {
    let input = makePackage()
    let package = try PackageFile(data: input)
    let descriptor = PackedFileDescriptor(
        type: 1,
        group: 2,
        instance: 3,
        offset: UInt32(input.count),
        size: 1
    )

    #expect(throws: PackageError.outOfRange(
        field: "resource",
        offset: UInt32(input.count),
        length: 1,
        fileSize: input.count
    )) {
        try package.storedData(for: descriptor)
    }
}

@Test func decodesCommandBranches() throws {
    let shortCopy: [UInt8] = [0x03, 0x02, 0x41, 0x42, 0x43, 0xFC]
    let threeByteCopy: [UInt8] = [0xE0, 0x41, 0x41, 0x41, 0x41, 0x80, 0x00, 0x00, 0xFC]
    let fourByteCopy: [UInt8] = [0xE0, 0x41, 0x41, 0x41, 0x41, 0xC0, 0x00, 0x00, 0x00, 0xFC]
    let overlap: [UInt8] = [0xE0, 0x41, 0x41, 0x41, 0x41, 0x1C, 0x00, 0xFC]

    #expect(try RefPack.decompress(stored(literalFive, uncompressedSize: 5), uncompressedSize: 5)
        == Data([1, 2, 3, 4, 5]))
    #expect(try RefPack.decompress(stored(shortCopy, uncompressedSize: 6), uncompressedSize: 6)
        == Data([0x41, 0x42, 0x43, 0x41, 0x42, 0x43]))
    #expect(try RefPack.decompress(stored(threeByteCopy, uncompressedSize: 8), uncompressedSize: 8)
        == Data(repeating: 0x41, count: 8))
    #expect(try RefPack.decompress(stored(fourByteCopy, uncompressedSize: 9), uncompressedSize: 9)
        == Data(repeating: 0x41, count: 9))
    #expect(try RefPack.decompress(stored(overlap, uncompressedSize: 14), uncompressedSize: 14)
        == Data(repeating: 0x41, count: 14))
}

@Test func decodesShortCopyWithWideOffset() throws {
    let literals = (0..<516).map { UInt8(truncatingIfNeeded: $0) }
    var body: [UInt8] = []
    var offset = 0
    for count in [112, 112, 112, 112, 68] {
        body.append(0xDF + UInt8(count / 4))
        body.append(contentsOf: literals[offset..<(offset + count)])
        offset += count
    }
    body.append(contentsOf: [0x20, 0x00, 0x40, 0x00, 0xFC])

    var expected = literals
    expected.append(contentsOf: expected[259...261])
    expected.append(contentsOf: expected[6...8])
    #expect(try RefPack.decompress(
        stored(body, uncompressedSize: UInt32(expected.count)),
        uncompressedSize: UInt32(expected.count)
    ) == Data(expected))
}

@Test func decodesTerminators() throws {
    let cases: [(body: [UInt8], size: UInt32, expected: Data)] = [
        ([0xFC], 0, Data()),
        ([0xFD, 0x41], 1, Data([0x41])),
        ([0xFE, 0x41, 0x42], 2, Data([0x41, 0x42])),
        ([0xFF, 0x41, 0x42, 0x43], 3, Data([0x41, 0x42, 0x43])),
    ]
    for item in cases {
        #expect(try RefPack.decompress(stored(item.body, uncompressedSize: item.size), uncompressedSize: item.size)
            == item.expected)
    }
}

@Test func decodesWithoutTerminator() throws {
    let body: [UInt8] = [0xE0, 1, 2, 3, 4]
    #expect(try RefPack.decompress(stored(body, uncompressedSize: 4), uncompressedSize: 4)
        == Data([1, 2, 3, 4]))
}

@Test func ignoresBytesAfterTerminator() throws {
    let body: [UInt8] = [0xE0, 1, 2, 3, 4, 0xFC, 0xAA, 0xBB]
    #expect(try RefPack.decompress(stored(body, uncompressedSize: 4), uncompressedSize: 4)
        == Data([1, 2, 3, 4]))
}

@Test func rejectsSizeTooLarge() {
    let data = stored([0xE0, 1, 2, 3, 4], uncompressedSize: 5)
    #expect(throws: PackedFileError.sizeTooLarge(declared: 2000, maximum: 5 * 257)) {
        try RefPack.decompress(data, uncompressedSize: 2000)
    }
}

@Test func rejectsTruncatedHeader() {
    #expect(throws: PackedFileError.truncatedHeader(available: 2)) {
        try RefPack.decompress(Data([0xFB, 0x10]), uncompressedSize: 0)
    }
}

@Test func rejectsTruncatedCommand() {
    let data = stored([0x80], uncompressedSize: 10)
    #expect(throws: PackedFileError.truncatedCommand(offset: 1, needed: 2, available: 0)) {
        try RefPack.decompress(data, uncompressedSize: 10)
    }
}

@Test func rejectsInvalidCopy() {
    let body: [UInt8] = [0xE0, 0x41, 0x42, 0x43, 0x44, 0x1C, 0x04]
    let data = stored(body, uncompressedSize: 14)
    #expect(throws: PackedFileError.invalidCopy(offset: 7, distance: 5, outputSize: 4)) {
        try RefPack.decompress(data, uncompressedSize: 14)
    }
}

@Test func rejectsSizeMismatch() {
    let short: [UInt8] = [0xE0, 1, 2, 3, 4, 0xFC]
    #expect(throws: PackedFileError.sizeMismatch(declared: 5, decoded: 4)) {
        try RefPack.decompress(stored(short, uncompressedSize: 5), uncompressedSize: 5)
    }

    let long: [UInt8] = [0xE0, 1, 2, 3, 4, 0xFD, 5]
    #expect(throws: PackedFileError.sizeMismatch(declared: 4, decoded: 5)) {
        try RefPack.decompress(stored(long, uncompressedSize: 4), uncompressedSize: 4)
    }
}

@Test func recognizesHeader() throws {
    #expect(!RefPack.isCompressed(Data()))
    #expect(!RefPack.isCompressed(Data([0x10, 0xFB])))
    #expect(!RefPack.isCompressed(Data([0, 0, 0, 0, 0, 0, 0, 0, 0])))

    let data = stored([0xFC], uncompressedSize: 0x123456)
    #expect(RefPack.isCompressed(data))
    #expect(RefPack.uncompressedSize(in: data) == 0x123456)
    #expect(RefPack.uncompressedSize(in: Data()) == nil)
}

@Test func describesPackedFileErrors() {
    #expect(
        PackedFileError.truncatedHeader(available: 2).errorDescription
            == "Truncated compression header: 9 bytes needed, 2 available."
    )
    #expect(
        PackedFileError.truncatedCommand(offset: 4, needed: 2, available: 1).errorDescription
            == "Truncated compression command at offset 4: 2 bytes needed, 1 available."
    )
    #expect(
        PackedFileError.invalidCopy(offset: 9, distance: 12, outputSize: 4).errorDescription
            == "Invalid copy at offset 9: distance 12 with 4 bytes decoded."
    )
    #expect(
        PackedFileError.sizeTooLarge(declared: 2000, maximum: 1028).errorDescription
            == "Uncompressed size 2000 exceeds the maximum of 1028 bytes."
    )
    #expect(
        PackedFileError.sizeMismatch(declared: 5, decoded: 4).errorDescription
            == "Uncompressed size mismatch: 5 declared, 4 decoded."
    )
}
