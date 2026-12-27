#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

// Writing ropes to disk (docs/decisions/0003-saving.md).
//
// There are two ways, with very different promises. `write(to:replacing:)` makes a new file, and the caller swaps it with
// the old one: whatever goes wrong, one good copy remains. `writeInPlace(to:)` is for disks, which cannot be swapped.
//
// Both skip pieces that are already where they belong. That is safe because a `FileSource` reads its file as it is now:
// a skipped piece holds exactly the bytes that reading and writing it back would have put there.

extension ByteRope {
    /// Writes a new file with these bytes.
    ///
    /// When the rope is an edited version of an existing file, name that file as `original`. On APFS the new file then
    /// starts as a clone of it, which takes no time and no space, and only the differences are written: changing one
    /// byte of a 100 GB file writes one byte. On other volumes everything is written.
    ///
    /// - Parameters:
    ///   - path: The file to create. An existing file is an error, so nothing is ever overwritten by accident. If this
    ///     throws after creating the file, an incomplete file stays behind; removing it is up to the caller.
    ///   - original: The file this rope was opened from.
    ///   - progress: Called now and then with the number of bytes dealt with so far.
    public func write(
        to path: String, replacing original: String? = nil, progress: (Int) -> Void = { _ in }
    ) throws(ByteError) {
        let clone = original.flatMap { self.clone($0, to: path) }
        let descriptor: Int32
        if let clone {
            descriptor = clone.descriptor
        } else {
            descriptor = try posix("save", path) { unsafe open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o666) }
        }
        let file = OutputFile(descriptor: descriptor, path: path)
        try file.write(self, skippingUnmovedPiecesOf: clone?.identity, progress: progress)
        try file.truncate(to: count)  // a clone may have been longer
        // Before the caller swaps the files: the name must not reach the disk ahead of the bytes.
        try file.synchronize()
    }

    /// Overwrites a file or device with these bytes where it stands.
    ///
    /// This is the only way to write to a disk, and it is not atomic: a failure halfway leaves a mixture. Ropes read
    /// from the same file before the save, including an undo history, no longer hold what they did.
    ///
    /// - Parameters:
    ///   - path: The file or device, which must have exactly as many bytes as this rope.
    ///   - progress: Called now and then with the number of bytes dealt with so far.
    public func writeInPlace(to path: String, progress: (Int) -> Void = { _ in }) throws(ByteError) {
        try writeInPlace(
            takingOwnershipOf: try posix("save", path) { unsafe open(path, O_RDWR | O_CLOEXEC) }, path: path,
            progress: progress)
    }

    /// Overwrites a file or device that is already open, such as a disk that an authorization service opened.
    ///
    /// The same as ``writeInPlace(to:progress:)`` otherwise.
    ///
    /// - Parameters:
    ///   - descriptor: Open for reading and writing. It is closed in the end, whatever happens.
    ///   - path: The name to show in messages.
    ///   - progress: Called now and then with the number of bytes dealt with so far.
    public func writeInPlace(
        takingOwnershipOf descriptor: Int32, path: String, progress: (Int) -> Void = { _ in }
    ) throws(ByteError) {
        let file = OutputFile(descriptor: descriptor, path: path)
        let current = try FileSource(
            takingOwnershipOf: try posix("save", path) { fcntl(descriptor, F_DUPFD_CLOEXEC, 0) }, path: path)
        guard current.count == count else {
            throw ByteError(operation: "save", path: path, reason: "The number of bytes cannot change.")
        }
        // Bytes that moved within the file must be in memory before anything is written over them.
        let settled = try loadingMovedPieces(of: current.identity)
        try file.write(settled, skippingUnmovedPiecesOf: current.identity, progress: progress)
        try file.synchronize()
    }

    /// Clones `original` to `path`, and returns the open clone and the identity whose pieces it already holds.
    ///
    /// Returns `nil`, leaving nothing at `path`, when there is nothing to gain or the volume cannot clone, and also when
    /// the file has changed since this rope was opened: the clone would then hold someone else's bytes where we would skip
    /// writing ours. No error is reported because writing everything works in all of these cases, or fails with a better
    /// message.
    private func clone(_ original: String, to path: String) -> (descriptor: Int32, identity: FileIdentity)? {
        #if canImport(Darwin)
            guard let current = try? FileIdentity(path: original),
                pieces().contains(where: { ($0.piece.source as? FileSource)?.identity == current }),
                unsafe clonefile(original, path, 0) == 0
            else { return nil }
            let descriptor = unsafe open(path, O_WRONLY | O_CLOEXEC)
            guard descriptor >= 0 else {
                // The clone of a read-only file is read-only as well (clonefile(2)), even for whoever just made it.
                unsafe unlink(path)
                return nil
            }
            return (descriptor, current)
        #else
            return nil  // Linux has reflinks, but the app this is for does not run there
        #endif
    }

    /// This rope with the pieces of `file` that are out of place read into memory.
    private func loadingMovedPieces(of file: FileIdentity) throws(ByteError) -> ByteRope {
        /// The most we are willing to hold in memory to rearrange a disk.
        let limit = 1 << 30
        var result = self
        var loaded = 0
        for (position, piece) in pieces() where piece.isPart(of: file) && piece.range.lowerBound != position {
            loaded += piece.range.count
            guard loaded <= limit else {
                throw ByteError(operation: "save", reason: "Too many bytes have moved to rearrange them in place.")
            }
            let range = position..<position + piece.range.count
            result.replaceSubrange(range, with: ByteRope(try read(range)))
        }
        return result
    }
}

extension ByteRope.Piece {
    /// Whether these bytes belong to a file, whichever ``FileSource`` reads them and whenever it was opened.
    fileprivate func isPart(of file: FileIdentity?) -> Bool {
        guard let file, let source = source as? FileSource else { return false }
        return source.identity.isSameFile(as: file)
    }
}

/// An open file that is written once and closed when it goes out of scope.
private struct OutputFile: ~Copyable {
    let descriptor: Int32
    let path: String

    deinit { close(descriptor) }

    /// Large enough that the system calls do not matter, small enough to report progress smoothly.
    private static let chunkSize = 4 << 20

    borrowing func write(
        _ rope: ByteRope, skippingUnmovedPiecesOf base: FileIdentity?, progress: (Int) -> Void
    ) throws(ByteError) {
        for (position, piece) in rope.pieces() {
            let end = position + piece.range.count
            guard !(piece.isPart(of: base) && piece.range.lowerBound == position) else {
                progress(end)
                continue
            }
            for start in stride(from: position, to: end, by: Self.chunkSize) {
                let bytes = try rope.read(start..<min(start + Self.chunkSize, end))
                try write(bytes, at: start)
                progress(start + bytes.count)
            }
        }
    }

    borrowing func truncate(to count: Int) throws(ByteError) {
        try posix("save", path) { ftruncate(descriptor, off_t(count)) }
    }

    /// Hands everything to the drive. Its own cache may still be volatile; `F_FULLFSYNC` would wait for that too, but
    /// takes many times as long, and Apple reserves it for databases (fsync(2)).
    borrowing func synchronize() throws(ByteError) {
        try posix("save", path) { fsync(descriptor) }
    }

    private borrowing func write(_ bytes: [UInt8], at offset: Int) throws(ByteError) {
        var done = 0
        while done < bytes.count {
            let count = try posix("save", path) {
                unsafe bytes.withUnsafeBytes { buffer in
                    let rest = unsafe UnsafeRawBufferPointer(rebasing: buffer[done...])
                    return unsafe pwrite(descriptor, rest.baseAddress, rest.count, off_t(offset + done))
                }
            }
            // A driver that accepts nothing and reports no error would keep us here forever.
            guard count > 0 else { throw ByteError(operation: "save", path: path, reason: "Nothing was written.") }
            done += count
        }
    }
}
