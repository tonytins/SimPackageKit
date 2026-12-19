/// A resource's key and location in a package's index.
///
/// A descriptor carries the resource's type, group, and instance, and where its
/// stored data starts and how long it is. Long index entries in package version
/// 1.1 also carry a subtype, the second instance word. DBPF 2.0 splits a 64-bit
/// instance into a high and a low word; `subtype` lines up with the high word.
public struct PackedFileDescriptor: Sendable, Equatable, Hashable {
    /// The resource type.
    public let type: UInt32

    /// The resource group.
    public let group: UInt32

    /// The resource instance, the low word of a long instance key.
    public let instance: UInt32

    /// The second instance word from a long index entry, zero for a short entry.
    public let subtype: UInt32

    /// The byte offset where the resource data starts.
    public let offset: UInt32

    /// The stored size of the resource in bytes.
    public let size: UInt32

    /// Creates a descriptor.
    ///
    /// - Parameters:
    ///   - type: The resource type.
    ///   - group: The resource group.
    ///   - instance: The resource instance.
    ///   - subtype: The second instance word. Defaults to zero.
    ///   - offset: The byte offset where the resource data starts.
    ///   - size: The stored size of the resource in bytes.
    public init(
        type: UInt32,
        group: UInt32,
        instance: UInt32,
        subtype: UInt32 = 0,
        offset: UInt32,
        size: UInt32
    ) {
        self.type = type
        self.group = group
        self.instance = instance
        self.subtype = subtype
        self.offset = offset
        self.size = size
    }
}
