#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

/// The bytes of an open file or device, read on demand.
///
/// Two choices matter to anyone reading a very large or misbehaving file:
///
/// - **`pread`, not `mmap`.** If another program truncates a mapped file, touching the missing page kills the process
///   with `SIGBUS`. A failed `pread` is an error we can show (docs/decisions/0004-reading-files.md).
/// - **The descriptor stays open.** When a save replaces the file on disk, this source still reads the old contents, so
///   everything in the undo history stays valid.
public final class FileSource: ByteSource {
    /// Where the file was when it was opened. Informational: reads go through the descriptor.
    public let path: String
    /// The size of the file when it was opened.
    public let count: Int
    /// Which file this is, independent of its path.
    public let identity: FileIdentity

    let descriptor: Int32

    /// Opens the file or device at `path` for reading.
    ///
    /// Throws for folders, pipes and sockets, which have no bytes that could be read twice.
    public convenience init(path: String) throws(ByteError) {
        guard !path.utf8.contains(0) else {
            throw ByteError(.open, path: path, .zeroInName)
        }
        // Opening a named pipe waits until someone writes to it; `O_NONBLOCK` makes it return, so that `size` can refuse
        // the pipe. It makes no difference for files and disks (POSIX, open).
        let descriptor = try posix(.open, path) { unsafe open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK) }
        try self.init(takingOwnershipOf: descriptor, path: path)
    }

    /// Adopts a descriptor that is already open, such as one handed over by an authorization service.
    ///
    /// - Parameters:
    ///   - descriptor: An open, readable descriptor. It is closed with this source, or before throwing.
    ///   - path: The name to show in messages.
    public init(takingOwnershipOf descriptor: Int32, path: String) throws(ByteError) {
        do throws(ByteError) {
            var status = stat()
            try posix(.open, path) { unsafe fstat(descriptor, &status) }
            count = try Self.size(of: descriptor, status: status, path: path)
            identity = FileIdentity(status)
        } catch {
            close(descriptor)  // `deinit` does not run for an object that was never finished
            throw error
        }
        self.path = path
        self.descriptor = descriptor
    }

    deinit { close(descriptor) }

    /// The size of a file from its status, or of a disk by asking the driver, because `st_size` is 0 for devices.
    private static func size(of descriptor: Int32, status: stat, path: String) throws(ByteError) -> Int {
        switch status.st_mode & S_IFMT {
        case S_IFREG:
            return Int(status.st_size)
        case S_IFDIR:
            throw ByteError(.open, path: path, .folder)
        case S_IFBLK, S_IFCHR:
            #if canImport(Darwin)
                // `DKIOCGETBLOCKSIZE` and `DKIOCGETBLOCKCOUNT` are function-like macros Swift cannot import; these are
                // `_IOR('d', 24, uint32_t)` and `_IOR('d', 25, uint64_t)` from <sys/disk.h>.
                var blockSize: UInt32 = 0
                var blockCount: UInt64 = 0
                try posix(.open, path) { unsafe ioctl(descriptor, 0x4004_6418, &blockSize) }
                try posix(.open, path) { unsafe ioctl(descriptor, 0x4008_6419, &blockCount) }
                guard let size = size(ofDiskWith: blockCount, blocksOf: blockSize) else {
                    throw ByteError(.open, path: path, .system(EOVERFLOW))
                }
                return size
            #else
                return Int(try posix(.open, path) { lseek(descriptor, 0, SEEK_END) })
            #endif
        default:
            throw ByteError(.open, path: path, .notAFile)
        }
    }

    /// The size of a disk, or `nil` if it is more than a file on this system can have.
    ///
    /// Both numbers come from the disk, and somebody can build a USB stick that lies.
    package static func size(ofDiskWith blockCount: UInt64, blocksOf blockSize: UInt32) -> Int? {
        let (size, overflow) = blockCount.multipliedReportingOverflow(by: UInt64(blockSize))
        return overflow ? nil : Int(exactly: size)
    }

    /// Reads from the file; a file that has shrunk since it was opened is reported, never padded with made-up bytes.
    ///
    /// A file changed in place by another program reads as it is now, not as it was: only a copy of the whole file could
    /// prevent that. ``FileIdentity`` tells when it has happened.
    public func read(
        _ range: Range<Int>, into buffer: inout MutableRawSpan, at position: Int
    ) throws(ByteError) {
        var done = 0
        while done < range.count {
            let count = try posix(.read, path) {
                unsafe buffer.withUnsafeMutableBytes { bytes in
                    // `rebasing` checks the bounds, so a caller's mistake traps here instead of overwriting memory.
                    let rest = unsafe UnsafeMutableRawBufferPointer(
                        rebasing: bytes[position + done..<position + range.count])
                    return unsafe pread(descriptor, rest.baseAddress, rest.count, off_t(range.lowerBound + done))
                }
            }
            guard count > 0 else {
                throw ByteError(.read, path: path, .fileIsShorter)
            }
            done += count
        }
    }
}

/// Identifies a file on this machine, and notices when its contents may have changed.
public struct FileIdentity: Equatable, Sendable {
    /// The volume.
    public let device: UInt64
    /// The file within the volume.
    public let inode: UInt64
    /// The size in bytes, as the file system reports it.
    public let size: Int
    /// The time of the last change to the contents, in nanoseconds since 1970. Wraps around after the year 2262.
    public let modified: Int

    init(_ status: stat) {
        // The width of these fields differs between platforms; they are only ever compared, so the bits are enough.
        device = UInt64(truncatingIfNeeded: status.st_dev)
        inode = UInt64(truncatingIfNeeded: status.st_ino)
        size = Int(status.st_size)
        #if canImport(Darwin)
            let time = status.st_mtimespec
        #else
            let time = status.st_mtim
        #endif
        // Wrapping, because a file system may hand us any 64-bit number of seconds, and a file with a nonsensical date
        // must still open. The result is only compared.
        modified = Int(time.tv_sec) &* 1_000_000_000 &+ Int(time.tv_nsec)
    }

    /// Reads the identity of whatever is at `path` now.
    public init(path: String) throws(ByteError) {
        var status = stat()
        try posix(.open, path) { unsafe stat(path, &status) }
        self.init(status)
    }

    /// Whether both describe the same file, even if its contents changed in between.
    public func isSameFile(as other: FileIdentity) -> Bool {
        device == other.device && inode == other.inode
    }
}
