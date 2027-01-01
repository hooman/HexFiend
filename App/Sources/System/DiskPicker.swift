import HexFiend
import SwiftUI

/// The window for opening a disk.
///
/// Read-only unless someone says otherwise each time (docs/decisions/0011-permissions.md): a wrong byte can cost a whole disk.
struct DiskPicker: View {
    @State private var disks: [Disk] = []
    @State private var selected: Disk.ID?
    @State private var canWrite = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            List(disks, selection: $selected) { disk in
                HStack {
                    Image(systemName: symbol(for: disk)).foregroundStyle(.secondary).frame(width: 20)
                    VStack(alignment: .leading) {
                        Text(disk.name)
                        Text(disk.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Int64(disk.size), format: .byteCount(style: .file)).foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .padding(.leading, disk.isWhole ? 0 : 18)
            }
            .contextMenu(forSelectionType: Disk.ID.self) { _ in
            } primaryAction: { ids in
                selected = ids.first
                open()
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            HStack {
                Toggle("Allow changes", isOn: $canWrite)
                    .help("Without this, the disk opens read-only and nothing can go wrong.")
                Spacer()
                Button("Open", action: open).keyboardShortcut(.defaultAction).disabled(selected == nil)
            }
        }
        .padding(16)
        .frame(width: 460, height: 420)
        .onAppear { Task { disks = await Disk.all() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            Task { disks = await Disk.all() }
        }
    }

    private func symbol(for disk: Disk) -> String {
        !disk.isWhole ? "square.split.bottomrightquarter" : disk.isInternal ? "internaldrive" : "externaldrive"
    }

    private func open() {
        guard let disk = disks.first(where: { $0.id == selected }) else { return }
        let window = NSApp.keyWindow
        Task {
            do {
                let isWriting = canWrite && disk.isWritable
                let source = try FileSource(
                    takingOwnershipOf: await disk.open(forWriting: isWriting), path: disk.path)
                let documents = NSDocumentController.shared
                let document =
                    try (documents as? DocumentController)?.blankDocument
                    ?? documents.openUntitledDocumentAndDisplay(true)
                (document as? Document)?.open(disk, source, canWrite: isWriting)
                window?.close()
                problem = nil
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
