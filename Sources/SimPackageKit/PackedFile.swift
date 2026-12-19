// SimPE designed this as an interface, but it's usage
// is more similar to a struct.
struct Alias {
    
    var id: UInt
    
    /// The long name
    var name: String
    
    
    /// Can be used to store meta information with alias entry\
    // Rough equivalent of object[] in SimPE's IAlias
    var tag: [Any]
}

protocol PackedFile {
    
    /// Return true if the packed file is compressed
    var isCompressed: Bool { get set }
    
    /// Returns the size of the file
    var size: Int { get }
    
    /// Returns the file's signature
    // Original implementation says that this
    // also returns the size of the file?
    var signature: UInt16 { get set }
    
    /// Returns the uncompressed file size
    var uncompressedSize: UInt8 { get set }
    
    /// Returns the plain file data (might be compressed)
    var data: [UInt8] { get set }
    
    /// Returns the plain file data (might be compressed)
    var plainData: [UInt8] { get set }
    
    /// Returns the plain file data. If the packed file is compressed it will be decompressed.
    var uncompressedData: [UInt8] { get set }
    
    /// Returns the uncompressed data
    /// - Parameter maxSize: Maximum number of bytes that should be returned
    func uncompressedData(maxSize: Int) -> Array<UInt8>
    
    /// Returns part of a decompressed file
    /// - Parameter size: Max number of bytes to decompress
    func decompress(size: Float) -> Array<UInt8>
}

/// The protocol implmenets methods that must be provided by a PackedFile wrapped
protocol PackedFileName {
    
    var resourceName: String { get set }
    
    /// Description for this package
    var description: String { get set }
    
    /// Header for this descrption
    var descriptionHeader: String { get set }
}
