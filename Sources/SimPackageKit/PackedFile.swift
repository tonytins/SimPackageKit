import Foundation

// SimPE designed this as an interface, but its use is more like a struct.
struct Alias {
    var id: UInt

    /// The long name.
    var name: String

    /// Stores meta information with the alias entry.
    // Rough equivalent of object[] in SimPE's IAlias.
    var tag: [Any]
}

/// A resource's stored bytes and, when compressed, its decoded bytes.
///
/// A compressed resource's ``storedData`` includes the 9-byte RefPack header.
/// ``uncompressedData`` is decoded once, when the packed file is created, and
/// is the same bytes as ``storedData`` for a plain resource.
public struct PackedFile: Sendable, Equatable {
    /// The resource's key and location in the package.
    public let descriptor: PackedFileDescriptor

    /// Whether the resource is stored as a RefPack stream.
    public let isCompressed: Bool

    /// The uncompressed size the package declares for the resource.
    public let uncompressedSize: UInt32

    /// The bytes exactly as stored in the package.
    public let storedData: Data

    /// The resource's decoded bytes.
    public let uncompressedData: Data

    init(
        descriptor: PackedFileDescriptor,
        storedData: Data,
        declaredSize: UInt32?
    ) throws {
        let compressed = RefPack.isCompressed(storedData)
        let size: UInt32
        if compressed {
            guard let headerSize = RefPack.uncompressedSize(in: storedData) else {
                throw PackedFileError.truncatedHeader(available: storedData.count)
            }
            size = declaredSize ?? headerSize
        } else {
            // The package slices by the descriptor's UInt32 size.
            size = UInt32(storedData.count)
        }

        self.descriptor = descriptor
        self.isCompressed = compressed
        self.uncompressedSize = size
        self.storedData = storedData
        if compressed {
            self.uncompressedData = try RefPack.decompress(storedData, uncompressedSize: size)
        } else {
            self.uncompressedData = storedData
        }
    }
}

/// The protocol implements methods that must be provided by a PackedFile wrapper.
protocol PackedFileName {
    var resourceName: String { get set }

    /// Description for this package.
    var description: String { get set }

    /// Header for this description.
    var descriptionHeader: String { get set }
}
