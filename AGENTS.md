# Project Guidelines

## Project structure

SimPackageKit is a Swift port of [SimPE](https://github.com/frankwilco/SimPE), the .NET editor for The Sims 2's `.package` files, by Tony Bark. SimPE is a reference only: it is never a runtime dependency, and this project's decisions win where the two disagree. Where the two disagree on a file, the game wins.

At the root:

- `Sources/SimPackageKit/` holds the library. `PackageFile.swift` covers the package container, with its header in `PackageHeader.swift`, descriptors in `PackedFileDescriptor.swift`, and errors in `PackageError.swift`; `PackageWriter.swift` rebuilds package layout and writes compressed resources; `Binary.swift` reads and writes little-endian words; `PackedFile.swift` covers packed files and aliases; `RefPack.swift` decodes and encodes compressed resources; `CompressedFileList.swift` reads the DIR resource's uncompressed sizes; `ResourceKey.swift` identifies a resource; `PackedFileError.swift` reports stream failures; `SimPackageKit.swift` holds the draft protocols.
- `Tests/SimPackageKitTests/` covers it with Swift Testing. `TestSupport.swift` holds shared package fixtures, `RefPackTests.swift` covers RefPack encoding including round trips through the decoder, and `PackageWritingTests.swift` covers rebuilt packages, compression, and directories.
- `Package.swift` defines the `SimPackageKit` library product and its targets.
- `Example/` is a separate SwiftPM package that consumes the library through a local path dependency (`..`). It exists to check the library from a client's side, and must never become part of the library itself. It finds The Sims 2 through the `TS2_PATH` environment variable using [swift-configuration](https://github.com/apple/swift-configuration).
- `docs/ROADMAP.md` holds the milestones, named after The Sims 2 neighborhoods, and the revision history. `docs/DBPF.md` describes the DBPF format across versions and the differences between them.
- SimPE lives on [GitHub](https://github.com/frankwilco/SimPE). A local checkout, when there is one, is listed in `AGENTS.local.md`; read that before searching for SimPE's code.

### Compatibility and platforms

The library's public API and the files it writes are the compatibility promise. The game and other tools read these packages, so a change that only this library understands is a breaking change.

Favor forward compatibility: older readers should safely handle what newer writers produce. That is what gives the best backwards compatibility, since newer versions can evolve without breaking existing consumers.

- Keep existing meaning stable. Add new behavior as optional, named extensions instead of changing what existing fields, values, or operations mean.
- Let readers skip, ignore, or preserve what they don't know. Give each extension a clear boundary or marker, and state whether an unknown one is optional or required.
- Keep a complete core that older readers understand on their own; additions enrich it rather than becoming required.
- Move the version or format only for a change older readers can't safely handle, and reject unsupported versions or required features with a clear error.
- Test both directions: old data with the new reader, and new optional data with a reader that doesn't know it.
- Add only the compatibility behavior the format needs, without speculative extension machinery.
- Port what the format does, not how SimPE's code did it, and match the behavior tools and the game rely on.
- The library declares no platform minimums beyond SwiftPM's defaults and imports only the standard library and Foundation, for `Data`. Keep it that way unless a requirement needs more. Linux is expected to work; Windows and the Apple mobile platforms are untested, and nothing may claim otherwise.
- `Example` requires macOS 15, because swift-configuration does. Dependencies a client needs don't raise the library's own minimums.

## Build and test

```sh
swift build # must build with no new warnings
swift test  # the tests
swift package generate-documentation --target SimPackageKit --warnings-as-errors
cd Example && swift run Example # the library as a client sees it
```

`Example` reads `TS2_PATH` for The Sims 2's folder and says plainly when it's unset or not a folder. When it's set, it runs against a real install; leave it unset on a machine without the game.

The build must finish without new warnings, and the package's tests must pass. Passing tests do not prove the product works.

- Run the tests when a change affects how a package is read, indexed, or written.
- Run the `Example` package when a change touches the public API or how a target is declared.
- Report checks that ran and anything important that could not be checked. Do not turn an unchecked test into a completed result.
- The library has no debug switches and no scripted scenarios. Don't add either without a reason a user would recognise.

## Swift

- Follow the `swift-guidelines` and `swift-docc` skills in `.agents/skills`. Where they disagree with this file, this file wins.
- Match the package's Swift 6 language mode (`swiftLanguageModes: [.v6]`) and its existing naming and formatting.
- Use the resolved toolchain's standard library and Swift Testing as the reference for their APIs. Don't reach for a dependency when the standard library has the tool.
- Keep state changes separate from output: validate input before changing a package's index or header, and let callers read from it without changing it.
- Read lazily. A package file is large, so don't load or decompress its contents until a caller asks for them, and don't hold more than one copy of the data.
- Keep dependencies few.

## Dependencies

Approved:

- Tony Bark's packages, once one fits.
- Apple's packages: `swift-configuration` in `Example`, and such as `swift-argument-parser` and `swift-log` for a tool built on this library. Swift Testing ships with the toolchain.
- Every Swift package: the `swiftlang/swift-docc-plugin` build-tool plugin for generating documentation. It is not a runtime dependency.
- SimPE and the game's own files remain references, not runtime dependencies.

Anything else needs Tony Bark's approval and must build on the supported platforms with pinned constraints. A dependency addition or version bump belongs in a change of its own and must be called out in the summary or commit message.

## Public API

- Keep the public surface small: what a client needs to open, read, change, and write a package, and nothing about how that is done.
- Document every public symbol with a DocC comment. The `swift-docc` skill covers how, and `swift package generate-documentation` must stay warning-free.
- Keep internal helpers internal. A type that leaks a dependency or an implementation detail is not public.
- Text a client shows, such as a file's name or description, comes from the package itself; don't invent display text in the library.

## Golden Rules

### Design Process

- **Iterate.** A first design or name is a draft. Rebuild clumsy parts as understanding improves.
- **Ask when a decision is open**, and explain the reasoning behind what you suggest. A request that starts a discussion ("discuss", "brainstorm", a question) gets an answer, not code.
- **Do one thing.** Give each function, type, or file one clear purpose. Split separate jobs instead of growing an old one with unrelated options.
- **Make the pieces work together.** Prefer clear boundaries, simple inputs and outputs, and composition over monolithic machinery. Keep output free of extras and don't require interaction when composition can work.
- **Start small and try it.** Build a prototype early, keep it portable and understandable, and rebuild the clumsy parts. Prefer reuse and plain formats over local efficiency or custom interfaces that trap the work.
- **Keep it simple.** When approaches meet the same need, prefer the one with fewer parts, assumptions, and special cases. Don't mistake less code or a direct first version for simplicity: choose the shape that is easiest to understand, change, and get right, such as an interface that keeps policy apart from mechanism or a table in place of a branch chain. Keep complexity when a real requirement needs it; don't add machinery for a feature the project doesn't need yet.
- **Say what you're unsure of**: assumptions, unverified behavior, and what needs testing.

### Never crash (Outranks Feature Work)

A crash loses the user's work, and a package holds the only copy of it. Stability outranks features.

- Handle errors where they happen. A bad file, a truncated index, or a size that overflows is reported to the caller, and the library goes on. Don't swallow a failure, substitute a silent default, or show success for a step that was skipped.
- File contents, arguments, and settings must not reach code that assumes they are valid.
- A failure stays local to its boundary. Report it plainly, leave the package's data unchanged where possible, and keep the process running. A new kind of failure needs a focused test that triggers it.
- Validate everything that crosses a boundary: file contents, offsets, indices, and sizes. Check sizes before converting or slicing, and check an offset against the data before reading from it.
- Bound every loop that depends on the outside world, including a length read from the file.
- Don't force-unwrap or trap on anything that comes from a file. A malformed package is an error, not a crash.

### Reduce Cognitive Complexity

- Write code so a reader can understand its behavior without carrying excessive detail in mind.
- Make the flow of behavior easy to follow; avoid unnecessary nesting, hidden control flow, or compressed logic that forces readers to reconstruct what happens.
- Keep necessary complexity visible rather than disguising it through indirection or shorter syntax.
- Refactor when the result is easier to understand in context, not merely shorter or different, and preserve behavior.

### Voice

Trust the reader. Lead with the outcome or decision, explain only what matters, and stop. Use clear, direct language and avoid padding.

- State what happened. Don't add a reason when the fact already says it.
- Give a remedy only when it is not obvious and the reader needs it.
- Explain uncertainty and trade-offs when they affect a decision.
- Keep questions for decisions the reader must make.
- Don't make software or an agent talk about itself.
- Don't explain what the reader already knows. Assume they know the basics of the product, field, or setting, and define a term only when they're meeting it for the first time and need it.
- Don't over-explain the work to prove it's thorough. Trust that what's shown is enough, and explain only what the reader needs to follow what happens.

#### User-facing text

The library's errors and documentation are what a client's users end up seeing. Tony Bark and other developers write documentation however they like.

Favor descriptive writing unless something requires a prescriptive position.

**Errors** name what failed and where, such as the offset, field, or file, and stop there.

- Keep it tight: no padding, no remedies, and no advice.
- Say what the code can see, and add only the context the caller can't see.
- Use the format's own words where they're part of the format, such as calling a descriptor a descriptor.
- Name things the way a Sims modder knows them.

### Credits

Document software in its own terms. Describe what it does and why it exists without repeatedly naming larger works that inspired it.

- If another work is a meaningful inspiration, give it credit once in a dedicated `Credits` section or changelog.
- Do not repeat that credit throughout documentation or code unless it remains necessary for context.
- Credit directly derived code at the relevant place, such as beside the implementation in a comment.
- Credit a comparison or adaptation separately when it is useful for understanding an edge case or a direct relationship to the larger work.

## Keeping docs current

Describe only what works today.

- `README.md` when setup or build steps change, and this file when the layout or rules change.
- `docs/ROADMAP.md`: tick what landed or take it off the open list, with evidence, and add a revision-history line. Leave scope decisions to Tony Bark.
- `docs/DBPF.md`: the format overview across DBPF versions and their differences. Update it when a version difference is discovered or checked.
- Per-type format notes belong beside the type that implements them, so a reader meets the rule where it applies.
- State breaking changes, new dependencies, and anything you couldn't verify in the summary or commit message. If you notice a risk outside your task, report it rather than fixing it quietly.

## Personal Configuration

Keep personal preferences and machine-specific guidance in git-ignored `*.local` files or directories, such as `AGENTS.local.md` or `SimPE.local/`, rather than in shared project instructions.
