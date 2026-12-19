import Foundation
import Testing
@testable import SimPackageKit

private func pseudoRandomBytes(count: Int, seed: UInt32 = 1) -> [UInt8] {
    var state = seed
    return (0..<count).map { _ in
        state = state &* 1_664_525 &+ 1_013_904_223
        return UInt8(truncatingIfNeeded: state >> 24)
    }
}

private let shortLimitPrefix = pseudoRandomBytes(count: 0x400, seed: 17)
private let shortLimitRepeat = shortLimitPrefix + Array(shortLimitPrefix[0..<8])
private let overShortLimitPrefix = pseudoRandomBytes(count: 0x401, seed: 19)
private let overShortLimitRepeat = overShortLimitPrefix + Array(overShortLimitPrefix[0..<8])
private let mediumLimitPrefix = pseudoRandomBytes(count: 0x4000, seed: 11)
private let mediumLimitRepeat = mediumLimitPrefix + Array(mediumLimitPrefix[0..<8])
private let overMediumLimitPrefix = pseudoRandomBytes(count: 0x4001, seed: 13)
private let overMediumLimitRepeat = overMediumLimitPrefix + Array(overMediumLimitPrefix[0..<8])
private let maximumDistancePrefix = pseudoRandomBytes(count: 0x20000, seed: 29)
private let maximumDistanceRepeat = maximumDistancePrefix + Array(maximumDistancePrefix[0..<8])
private let overMaximumDistancePrefix = pseudoRandomBytes(count: 0x20001, seed: 31)
private let overMaximumDistanceRepeat = overMaximumDistancePrefix + Array(overMaximumDistancePrefix[0..<8])
private let longMatchBase = pseudoRandomBytes(count: 80, seed: 23)
private let longMatch = longMatchBase + longMatchBase + longMatchBase

struct RoundTripCase: CustomTestStringConvertible {
    let name: String
    let input: [UInt8]

    var testDescription: String { name }
}

private let roundTripCases: [RoundTripCase] = [
    RoundTripCase(name: "empty", input: []),
    RoundTripCase(name: "one byte", input: [0x41]),
    RoundTripCase(name: "two bytes", input: [0x41, 0x42]),
    RoundTripCase(name: "three bytes", input: [0x41, 0x42, 0x43]),
    RoundTripCase(name: "four bytes", input: [0x41, 0x42, 0x43, 0x44]),
    RoundTripCase(name: "single literal run", input: pseudoRandomBytes(count: 112, seed: 3)),
    RoundTripCase(name: "literal run and tail", input: pseudoRandomBytes(count: 115, seed: 5)),
    RoundTripCase(name: "random data", input: pseudoRandomBytes(count: 4096, seed: 9)),
    RoundTripCase(name: "repeated byte", input: Array(repeating: UInt8(0x41), count: 1000)),
    RoundTripCase(
        name: "repeated pattern",
        input: Array(repeating: [UInt8(1), 2, 3, 4], count: 258).flatMap { $0 }
    ),
    RoundTripCase(name: "maximum match length", input: Array(repeating: UInt8(0x41), count: 2000)),
    RoundTripCase(name: "distance at short limit", input: shortLimitRepeat),
    RoundTripCase(name: "distance past short limit", input: overShortLimitRepeat),
    RoundTripCase(name: "distance at medium limit", input: mediumLimitRepeat),
    RoundTripCase(name: "distance past medium limit", input: overMediumLimitRepeat),
    RoundTripCase(name: "distance at maximum", input: maximumDistanceRepeat),
    RoundTripCase(name: "distance past maximum", input: overMaximumDistanceRepeat),
    RoundTripCase(name: "long match", input: longMatch),
]

@Test func compressesEmptyData() throws {
    let compressed = try RefPack.compress(Data())
    #expect(compressed == Data([10, 0, 0, 0, 0x10, 0xFB, 0, 0, 0, 0xFC]))
    #expect(try RefPack.decompress(compressed, uncompressedSize: 0) == Data())
}

@Test func compressesLiteralOnlyData() throws {
    let compressed = try RefPack.compress(Data([1, 2, 3, 4]))
    #expect(compressed == Data([15, 0, 0, 0, 0x10, 0xFB, 0, 0, 4, 0xE0, 1, 2, 3, 4, 0xFC]))
    #expect(try RefPack.decompress(compressed, uncompressedSize: 4) == Data([1, 2, 3, 4]))
}

@Test func compressesShortCopy() throws {
    let input = Data([1, 2, 3, 4, 1, 2, 3, 4])
    let compressed = try RefPack.compress(input)
    #expect(compressed == Data([
        17, 0, 0, 0, 0x10, 0xFB, 0, 0, 8,
        0xE0, 1, 2, 3, 4,
        0x04, 0x03,
        0xFC,
    ]))
    #expect(try RefPack.isCompressed(compressed))
    #expect(RefPack.uncompressedSize(in: compressed) == 8)
    #expect(try RefPack.decompress(compressed, uncompressedSize: 8) == input)
}

@Test(arguments: roundTripCases)
func roundTripsInput(_ testCase: RoundTripCase) throws {
    let data = Data(testCase.input)
    let compressed = try RefPack.compress(data)
    #expect(RefPack.isCompressed(compressed))
    #expect(RefPack.uncompressedSize(in: compressed) == UInt32(data.count))
    #expect(try RefPack.decompress(compressed, uncompressedSize: UInt32(data.count)) == data)
}

@Test func compressesRepeatedDataSmaller() throws {
    let input = Data(repeating: 0x41, count: 1000)
    let compressed = try RefPack.compress(input)
    #expect(compressed.count < 100)
    #expect(try RefPack.decompress(compressed, uncompressedSize: 1000) == input)
}

@Test func rejectsOversizedInput() {
    let data = Data(count: 0xFFFFFF + 1)
    #expect(throws: PackedFileError.sizeTooLarge(declared: 0x1000000, maximum: 0xFFFFFF)) {
        try RefPack.compress(data)
    }
}
