# SimPackageKit roadmap

> **Last reviewed:** 2026-12-19 · **Last updated:** 2026-12-19 · **Change:** patch (Strangetown phase 3) · **Stage:** pre-alpha

Forward-looking: where the library stands and what comes next. The rules are in [AGENTS.md](../AGENTS.md); the code and its tests show what works today.

Keep it current: when a piece of work lands, tick it or take it off the list, and add a line to the revision history.

## Scope

SimPackageKit is a Swift port of [SimPE](https://github.com/frankwilco/SimPE), the .NET editor for The Sims 2's `.package` files. In scope is the part of SimPE that reads and writes a package:

- The package container: the header, the resource index, holes, and the descriptor for each resource.
- Packed resources: compression, sizes, and the raw data SimPE keeps for each one.
- The typed resources SimPE wraps, one type at a time.

Out of scope for now:

- SimPE's windows, wizards, and plugin host. An editor is a client of this library, not part of it.
- Neighborhoods, lots, and Sims built out of packages. Those belong to whatever sits above the library.

Milestones are named after The Sims 2's [neighborhoods](https://sims.fandom.com/wiki/Neighborhood): the premade ones and their sub-neighborhoods. The names are labels, not an order. This roadmap is deliberately loose and nonlinear: take up whichever milestone the work needs, and only the package container has to come first, since everything else reads and writes through it. Riverblossom Hills, Desiderata Valley, the vacation destinations, and the other names are kept for milestones not named yet.

## Where it stands

The package container works for DBPF 1.0 and 1.1. `PackageFile` reads the header, the short and long index layouts, the hole table, and a descriptor for each resource. It reports bad or out-of-range data as a `PackageError`, and writes the header and index back unchanged. The container tests are in `Tests/SimPackageKitTests/PackageFileTests.swift`. A one-off check of this machine's 666 installed packages parsed all 185,698 resources and round-tripped every file byte for byte.

Packed resources can be read and decoded. `PackedFile` holds a resource's descriptor, stored bytes, and decoded bytes. `PackageFile` returns stored bytes with `storedData(for:)` and a decoded `PackedFile` with `packedFile(for:)` or `packedFile(at:)`. Version 1.1 packages take the uncompressed size from the compressed file directory when it has an entry; otherwise, and for version 1.0, the 3-byte RefPack header supplies it. A malformed RefPack stream throws `PackedFileError` instead of allocating what it claims. A one-off check of the installed packages decoded all 151,785 compressed resources with no failures, and every decoded resource matched an independent port of SimPE's decoder byte for byte. The tests are in `Tests/SimPackageKitTests/PackedFileTests.swift`.

`RefPack.compress(_:)` encodes RefPack streams, including the 9-byte header, for data up to the 24-bit header limit. It uses greedy match finding with a 64K hash table and bounded hash chains, covering all copy and literal commands. A one-off check recompressed all 570,593,252 decoded bytes from the 151,785 compressed resources in the local install; an independent port of SimPE's decoder accepted every stream and reproduced each resource byte for byte. The encoder tests are in `Tests/SimPackageKitTests/RefPackTests.swift`.

`PackageFile.encoded(compressing:)` rebuilds a package with the selected resources compressed. Resources stay in index order, holes are omitted, offsets and sizes are recalculated, existing directory resources are replaced, and version 1.1 packages get an uncompressed directory matching the short or long index layout. Version 1.0 packages get no directory. Resources that are not selected keep their stored bytes, with preserved compressed resources taking their directory size from the existing directory when present, otherwise from the 3-byte header. A one-off check wrote rebuilt packages from all 666 installed packages, covering 185,033 resources and 660 directories, and an independent parser and decoder verified the layout, directories, and every decoded resource with no failures. The tests are in `Tests/SimPackageKitTests/PackageWritingTests.swift`.

The game check for compressed streams is next. Typed resources remain draft protocols.

`Example/` is a client package that looks up The Sims 2 through the `TS2_PATH` environment variable, using [swift-configuration](https://github.com/apple/swift-configuration).

## Milestones

"Done" is the share of the milestone's checklist below that's complete.

| Neighborhood | Scope | Done | Notes |
|---|---|---:|---|
| [Pleasantview](https://sims.fandom.com/wiki/Pleasantview) | The package container: header, index, descriptors | 100% | Reads and writes DBPF 1.0 and 1.1 containers |
| [Strangetown](https://sims.fandom.com/wiki/Strangetown) | Packed files and RefPack compression | 80% | Decoding and package writing done; game check remains |
| [Veronaville](https://sims.fandom.com/wiki/Veronaville) | Finding resources in the index | 0% | |
| [Downtown](https://sims.fandom.com/wiki/Downtown_(The_Sims_2)) | Changing a package and writing it back | 0% | |
| [Bluewater Village](https://sims.fandom.com/wiki/Bluewater_Village) | The game's own packages | 0% | |
| [Sim State University](https://sims.fandom.com/wiki/Sim_State_University) | Typed resources, one at a time | 0% | |
| [La Fiesta Tech](https://sims.fandom.com/wiki/La_Fiesta_Tech) | Repairing a damaged package | 0% | |
| [Belladonna Cove](https://sims.fandom.com/wiki/Belladonna_Cove) | Resource types a client adds | 0% | |
| [Académie Le Tour](https://sims.fandom.com/wiki/Académie_Le_Tour) | Cache files | 0% | `CacheFileTest` protocol only |

## Milestone checklists

### Pleasantview: The package container

- [x] Sketch the types SimPE has: `PackageFile`, `PackedFile`, `PackedFileDescriptor`, and `Alias`.
- [x] Read the header: the DBPF identifier, major and minor versions, the index's count, offset, and size, and the hole table.
- [x] Read both index layouts, short and long, and the extra fields package version 1.1 carries.
- [x] A descriptor for each resource: type, group, instance, subtype where there is one, and where its data starts and how long it is.
- [x] Write the header and index back unchanged, so a package opened and saved again comes out byte for byte the same.
- [x] Report a file that isn't a package, is cut short, or is a version the library doesn't know, naming what's wrong.

### Strangetown: Packed files

- [x] A packed file's signature and uncompressed size, with the bytes `10 FB` (little-endian WORD `0xFB10`) marking a compressed resource as SimPE reads it.
- [x] Decompress RefPack/QFS streams, agreeing with SimPE and the game on real resources.
- [ ] Compress resources so the game opens what the library writes.
- [x] Hand back compressed or plain data on request, decompressing once.
- [x] A resource whose stored size is wrong fails with an error instead of allocating what it claims.

### Veronaville: Finding resources

- [ ] Look up resources by type, group, and instance, including the lookups that ignore the group or the type, as SimPE's `ResourceIndex` does.
- [ ] Handle a package that holds more than one resource under the same key.
- [ ] The next free offset, as the index tracks it.

### Downtown: Changing a package

- [ ] Add a resource, replace one, and remove one, with SimPE's mark-for-deletion and `removeMarked` as the way marked ones go.
- [ ] Offsets and sizes follow the change, and holes are kept or reclaimed the way SimPE does it.
- [ ] Clone a package, descriptor and data together.
- [ ] A write that fails partway leaves the package on disk as it was.
- [ ] The game and SimPE both open what the library writes.

### Bluewater Village: The game's own packages

- [ ] Small synthetic packages in the repository for CI, with no game data.
- [ ] Tests that read `TS2_PATH`, skipped when it isn't set, as SimPE's own checks against the game's files are.
- [ ] Open every `.package` in an install: every index, every descriptor, no failures.
- [ ] An install with a problem package reports it by file and carries on with the rest.

### Sim State University: Typed resources

- [ ] A registry from resource type to a Swift type that reads and writes its bytes.
- [ ] The first wrappers, chosen from what an editor needs first to list and identify what's in a package.
- [ ] Each wrapper round-trips every real resource of its type in an install unchanged.
- [ ] A wrapper that doesn't know a field keeps it and writes it back.
- [ ] A resource with no wrapper stays as bytes and is written back unchanged.

### La Fiesta Tech: Repair

- [ ] Find the index when the header points at the wrong place, as SimPE's `PackageRepair` does.
- [ ] Report what's damaged: the index, the holes, or a descriptor pointing past the data.
- [ ] Rebuild an index from the resources that are still there.
- [ ] Run against damaged packages from a real downloads folder, with SimPE's result beside it.

### Belladonna Cove: Resource types a client adds

- [ ] A public registry, so a client such as an editor adds its own resource types without changing this package.
- [ ] The library works with no wrappers registered.

### Académie Le Tour: Cache files

- [ ] The game's cache files, the ones SimPE's `CacheFileTest` covers.

## Risks

- SimPE holds years of fixes for packages the game and mod tools write. Each quirk has to be found and ported, not guessed.
- Synthetic fixtures pass while a player's downloads folder holds variants only real files show. The `TS2_PATH` tests are the check.
- RefPack streams come from more than one tool. A decoder that's too strict, or too loose, fails on real packages.
- Writing is only known to be right when the game opens the result. Until then, a round-trip proves only that the library agrees with itself.
- One person's evenings.

## Revision history

| Date | Change | Summary |
|---|---|---|
| 2026-12-19 | major | First roadmap. SimPackageKit is a Swift port of SimPE, with milestones named after The Sims 2 neighborhoods and no fixed order. The `Example` package looks up The Sims 2 through `TS2_PATH` with swift-configuration, and requires macOS 15 to do it. |
| 2026-12-19 | minor | Pleasantview's package container: header, index, holes, descriptors, byte-for-byte round-trip, and `PackageError` for bad or out-of-range data. |
| 2026-12-19 | patch | Document the DBPF header, index, hole, and compression differences across DBPF 1.x, DBPF 2.0 (The Sims 3), and Spore in `docs/DBPF.md`. |
| 2026-12-19 | patch | Strangetown phase 1: read and decode packed resources. `PackedFile` with stored and decoded bytes, `PackedFileError`, a bounded RefPack decoder, and compressed file directory lookups. |
| 2026-12-19 | patch | Strangetown phase 2: internal RefPack encoder with round-trip tests, checked against an independent decoder over the local install's compressed resources. |
| 2026-12-19 | patch | Strangetown phase 3: `PackageFile.encoded(compressing:)` writes compressed resources with rebuilt layout and directories, checked against an independent parser and decoder over the local install. Game check remains open. |
