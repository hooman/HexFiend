import DiskArbitration
import Foundation
import HexFiend
import IOKit.storage

/// A disk or a part of one, as the system describes it, and how to get at its bytes.
nonisolated struct Disk: Identifiable, Hashable, Sendable {
    /// The name in `/dev`, such as `disk4s1`.
    let id: String
    /// What people call it.
    let name: String
    let size: Int
    let isWhole: Bool
    let isWritable: Bool
    let isInternal: Bool

    /// The device. The raw one beside it, `/dev/rdisk…`, is faster but reads and writes nothing except whole sectors.
    var path: String { "/dev/\(id)" }

    /// All disks that are connected now, or none if the system does not say.
    @concurrent
    static func all() async -> [Disk] {
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOMediaClass), &iterator)
                == KERN_SUCCESS,
            let session = DASessionCreate(nil)
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var disks: [Disk] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let disk = DADiskCreateFromIOMedia(nil, session, service),
                let facts = DADiskCopyDescription(disk) as? [CFString: Any],
                let id = facts[kDADiskDescriptionMediaBSDNameKey] as? String,
                let size = facts[kDADiskDescriptionMediaSizeKey] as? Int, size > 0
            else { continue }
            let names = [
                kDADiskDescriptionVolumeNameKey, kDADiskDescriptionMediaNameKey, kDADiskDescriptionDeviceModelKey,
            ]
            let name = names.lazy.compactMap { facts[$0] as? String }.first { !$0.isEmpty }
            disks.append(
                Disk(
                    id: id, name: name ?? id, size: size,
                    isWhole: facts[kDADiskDescriptionMediaWholeKey] as? Bool ?? false,
                    isWritable: facts[kDADiskDescriptionMediaWritableKey] as? Bool ?? false,
                    isInternal: facts[kDADiskDescriptionDeviceInternalKey] as? Bool ?? true))
        }
        return disks.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    /// Opens the disk, after the system has asked for an administrator's password.
    ///
    /// The app never has more rights than any other app. `authopen`, a part of macOS, asks and then sends us an open
    /// file descriptor for this one device. The caller owns it.
    @concurrent
    func open(forWriting isWriting: Bool) async throws -> Int32 {
        var sockets: [Int32] = [0, 0]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets) == 0 else {
            throw failure(String(cString: strerror(errno)))
        }
        defer { close(sockets[0]) }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/libexec/authopen")
        process.arguments = ["-stdoutpipe", "-o", "\(isWriting ? O_RDWR : O_RDONLY)", path]
        process.standardOutput = FileHandle(fileDescriptor: sockets[1], closeOnDealloc: false)
        do {
            try process.run()
        } catch {
            close(sockets[1])
            throw error
        }
        // Close our copy before waiting. The other side must be the only one, or a refusal would leave us waiting forever.
        close(sockets[1])
        let descriptor = Self.receiveDescriptor(from: sockets[0])
        process.waitUntilExit()
        guard let descriptor else {
            throw failure(String(localized: "You need an administrator’s permission to do that."))
        }
        return descriptor
    }

    private func failure(_ reason: String) -> ByteError { ByteError(operation: "open", path: path, reason: reason) }

    /// Receives a file descriptor that another process sends through a socket.
    private static func receiveDescriptor(from socket: Int32) -> Int32? {
        // The macros that take a control message apart do not exist in Swift. In Darwin's `sys/socket.h` they round up to
        // 4 bytes, so after the 12 of the header, the descriptor comes at once.
        let headerSize = MemoryLayout<cmsghdr>.size
        let controlSize = headerSize + MemoryLayout<Int32>.size
        return withUnsafeTemporaryAllocation(byteCount: controlSize, alignment: MemoryLayout<cmsghdr>.alignment) {
            control in
            withUnsafeTemporaryAllocation(byteCount: 64, alignment: 1) { data in
                var part = iovec(iov_base: data.baseAddress, iov_len: data.count)
                return withUnsafeMutablePointer(to: &part) { part in
                    var message = msghdr()
                    (message.msg_iov, message.msg_iovlen) = (part, 1)
                    (message.msg_control, message.msg_controllen) = (control.baseAddress, socklen_t(controlSize))
                    guard recvmsg(socket, &message, 0) > 0, message.msg_controllen >= controlSize else { return nil }
                    let header = control.load(as: cmsghdr.self)
                    guard header.cmsg_level == SOL_SOCKET, header.cmsg_type == SCM_RIGHTS else { return nil }
                    return control.load(fromByteOffset: headerSize, as: Int32.self)
                }
            }
        }
    }
}
