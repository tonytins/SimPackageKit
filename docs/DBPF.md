# DBPF format overview

DatabasePackedFile (DBPF) is the archive format used by The Sims 2, SimCity 4, The Sims Online, Spore, The Sims 3, and other Maxis games. The versions share the `DBPF` magic and broadly the same shape, but their headers, index layouts, and chunk compression differ.

SimPackageKit reads and writes the DBPF 1.0 and 1.1 container used by The Sims 2. This page records what is known about the other versions and the differences between them. Descriptions of what the library actually reads and writes live beside the types that implement it.

## At a glance

| | DBPF 1.x (The Sims 2, SimCity 4, TSO) | DBPF 2.0 (The Sims 3) | Spore |
|---|---|---|---|
| Magic | `DBPF` | `DBPF` | `DBPF` |
| Major / minor | 1.0, 1.1 | 2.0 | 2.0 |
| Header | 96 bytes for 1.1, 92 for 1.0 per SimPE | 96 bytes | 96 bytes |
| Index offset | word at `0x28` | absolute offset at `0x40` | absolute offset at `0x40` |
| Index layout marker | `0x3C` index minor in 1.1 (1 short, 2 long) | `0x3C` index version 3, plus index type at the index start | `0x3C` reads 3, plus index type at the index start |
| Index entries | fixed 20 or 24 bytes | variable DWORD fields selected by an index type bitfield | variable DWORD fields per index type 4 to 7 |
| Instance key | 32-bit, with a second instance word in long entries | split into InstanceHi and InstanceLo | 32-bit |
| Compression | Indicated by a DIR resource, not the index; 9-byte chunk header with the bytes `10 FB` (little-endian WORD `0xFB10`) | Sizes and compression flag sit in each index entry; compression is documented separately | Sizes and compression flag sit in each index entry; 5-byte chunk header with the bytes `10 FB` or `50 FB` |
| Holes | Hole table in header and body | Not in the header | Old hole fields remain, role unclear |

## DBPF 1.x (The Sims 2)

All fields are little-endian.

| Offset | Field |
|---|---|
| `0x00` | `DBPF` |
| `0x04` | major version |
| `0x08` | minor version |
| `0x0C` | 3 reserved words |
| `0x18` | created |
| `0x1C` | modified |
| `0x20` | index major version (7 in The Sims 2) |
| `0x24` | index entry count |
| `0x28` | index offset |
| `0x2C` | index size |
| `0x30` | hole count |
| `0x34` | hole offset |
| `0x38` | hole size |
| `0x3C` | index minor version (1.1 only): 1 short, 2 long |
| `0x40` | 8 reserved words after the index minor field |

SimPE reads and writes eight reserved words at the tail, which makes the 1.1 header 96 bytes and the 1.0 header 92 bytes. The SimsWiki page describes the reserved tail as 24 bytes, so its tail length does not match SimPE. Real packages follow the SimPE layout.

Index entries:

- Short, 20 bytes: Type, Group, Instance, Offset, Size. Version 1.0 always uses this layout.
- Long, 24 bytes: Type, Group, Instance, Second Instance (also called SubType), Offset, Size. Version 1.1 with index minor 2.
- Hole entry, 8 bytes: offset, size. Holes are junk data left where a resource was deleted.

Compression is recorded per resource in a DIR resource, not in the index. A compressed chunk has a 9-byte header: a DWORD compressed size, a two-byte compression ID stored as the bytes `10 FB` (a little-endian WORD of `0xFB10`, as SimPE defines it), and 3 bytes for the uncompressed size. Some references write the ID as `0x10FB` by reading the stored bytes in order.

In practice, an install of The Sims 2 can hold a mix of versions and layouts. The 666 packages checked from one install contained 661 version 1.1 packages and 5 version 1.0 packages. Among the 1.1 packages, 220 used short entries and 441 used long entries.

SimsWiki notes that some shipped game files carry index minor 0 (described there as index table 7.-1) with a structure that has not been documented. Those files do not appear in the install checked above. The library rejects index minor values other than 1 and 2 rather than guessing at the layout.

## DBPF 2.0 (The Sims 3)

The header is 96 bytes:

| Offset | Field |
|---|---|
| `0x00` | `DBPF` |
| `0x04` | major version (2) |
| `0x08` | minor version |
| `0x0C` | 24 unknown bytes |
| `0x24` | index entry count (zero means index size and position are zero too) |
| `0x28` | 4 unknown bytes |
| `0x2C` | index size |
| `0x30` | 12 unknown bytes |
| `0x3C` | index version (always 3) |
| `0x40` | absolute index position |
| `0x44` | 28 unknown bytes |

The index starts with an index type DWORD used as a bitfield. Each set bit means that field appears once in the index header and is shared by every entry. Each unset bit means the field appears in every entry. The entry count in the header excludes the index header.

| Bit | Field |
|---|---|
| 0 | ResourceType |
| 1 | ResourceGroup (the top byte carries flags) |
| 2 | InstanceHi |
| 3 | InstanceLo |
| 4 | ChunkOffset |
| 5 | FileSize in the low 31 bits, one unknown bit in the high bit |
| 6 | MemSize (uncompressed size) |
| 7 | Compressed in the low WORD (0 or `0xFFFF`), unknown in the high WORD |

Sims 3 packages use the `.package`, `.world`, and `.dbc` extensions. A `.dbc` file is a collection of DBPF archives. Sims 3 chunk compression is [documented separately](https://simswiki.info/wiki.php?title=Sims_3:DBPF/Compression) on SimsWiki.

## Spore

Spore uses a DBPF 2.0 header of the same 96-byte shape with major version 2 and minor version 0. The old 1.x hole fields remain in place with unclear roles. The index offset lives at `0x40` as in The Sims 3, the word at `0x3C` reads 3, and the tail is padding.

The index begins with an index type DWORD. SimsWiki documents four cases:

| Index type | Size | Shared prefix |
|---|---|---|
| 4 | `8 + count * 28` | one zero DWORD |
| 5 | `12 + count * 24` | type, zero DWORD |
| 6 | `12 + count * 24` | type, zero DWORD |
| 7 | `16 + count * 20` | type, group, zero DWORD |

Per-entry fields are group and instance (or just instance for type 7), chunk offset, disk size with bit `0x80000000`, memory size (uncompressed), a compressed WORD (0 or `0xFFFF`), and an unknown WORD. SimsWiki presents 4 to 7 as separate cases. The pattern of sharing type and group in a prefix is the same idea The Sims 3 expresses with a bitfield.

Compressed chunks use a 5-byte header: a two-byte compression type stored as `10 FB` or `50 FB` (SimsWiki writes these as `0x10FB` and `0x50FB`), followed by a 3-byte big-endian uncompressed size. The 5 bytes count toward the compressed size in the index. The compression itself is compatible with DBPF 1.

## What the library supports today

- DBPF 1.0 and 1.1 packages can be opened, validated, and written back byte for byte. See `PackageFile`, `PackageHeader`, and `PackedFileDescriptor` for the implemented rules.
- `PackageFile.encoded(compressing:)` rebuilds a package with selected resources encoded as RefPack streams. Resources stay in index order, holes are omitted, and offsets and sizes are recalculated. Existing directory resources are dropped; a new uncompressed directory lists every compressed resource for version 1.1 packages, matching the short or long index layout. Version 1.0 packages get no directory. Resources not selected keep their stored bytes, and their directory size comes from the existing directory when present, otherwise the 3-byte header.
- Compressed resources can be read and decoded. `PackedFile` carries the stored bytes and the decoded bytes, taking the declared size from the compressed file directory for version 1.1 or from the 3-byte header otherwise.
- RefPack encoding covers the 9-byte header and the 24-bit uncompressed size limit. Its output was checked against an independent port of SimPE's decoder for every compressed resource in the local install. A second check wrote rebuilt packages from all 666 installed packages and verified their headers, indexes, directories, and every decoded resource with an independent parser and decoder; the game check remains open.
- DBPF 2.0 shares the `DBPF` magic, so a version 2.0 file reports `PackageError.unsupportedVersion(major: 2, minor: 0)` rather than `notAPackage`.
- Unknown index layouts report `PackageError.unsupportedIndexVersion(minor:)`.
- `PackedFileDescriptor.subtype` is the second instance word from a long index entry. In DBPF 2.0 terms, it lines up with InstanceHi.
- Reserved and unknown header words are preserved raw, which keeps round-trips exact and leaves room for other versions later.

## Sources and credits

- SimsWiki: [DatabasePackedFile](https://simswiki.info/wiki.php?title=DBPF), [Sims 3:DBPF](https://simswiki.info/Sims_3:DBPF), and [Spore:DBPF](https://simswiki.info/wiki.php?title=Spore:DBPF).
- [SimPE](https://github.com/frankwilco/SimPE): `SimPe Packages/HeaderData.cs`, `HeaderIndex.cs`, `GeneratableFile.cs`, `PackedFileDescription.cs`, and `File.cs`.
- The installed The Sims 2 packages used for the counts and verification.
