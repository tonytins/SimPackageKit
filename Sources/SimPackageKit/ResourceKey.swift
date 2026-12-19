/// The four words that identify a resource in a package.
struct ResourceKey: Hashable, Sendable {
    let type: UInt32
    let group: UInt32
    let instance: UInt32
    let subtype: UInt32

    init(type: UInt32, group: UInt32, instance: UInt32, subtype: UInt32 = 0) {
        self.type = type
        self.group = group
        self.instance = instance
        self.subtype = subtype
    }

    init(_ descriptor: PackedFileDescriptor) {
        self.init(
            type: descriptor.type,
            group: descriptor.group,
            instance: descriptor.instance,
            subtype: descriptor.subtype
        )
    }
}
