import Foundation
@testable import SimPackageKit

struct TestResource {
    var type: UInt32
    var group: UInt32
    var instance: UInt32
    var subtype: UInt32 = 0
    var data: [UInt8]
}

func makePackage(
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

func patching(_ data: Data, at offset: Int, with value: UInt32) -> Data {
    var bytes = Array(data)
    bytes.writeLittleEndian(value, at: offset)
    return Data(bytes)
}

extension Array where Element == UInt8 {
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
