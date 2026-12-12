// Change History: 2026-12-12 — Match preview title typography to 20-point bold project headings.
// Change History: 2026-12-12 — Add confirmed deletion of individual GUI captures using validated directory-relative access.
// Change History: 2026-12-12 — Replace muted native sidebar sections with prominent project headings and simple indented rows.
// Change History: 2026-12-12 — Group captures by project, improve slot hierarchy, and open files relative to validated directory descriptors.
// Change History: 2026-12-12 — Native macOS cross-project clipboard browser.
// No server, no network, no third-party dependencies.
import AppKit
import SwiftUI
import Darwin

struct Capture: Identifiable {
    let url: URL
    let project: String
    let scopeID: String?
    let slot: String
    let bytes: Int64
    let modified: Date
    let device: dev_t
    let inode: ino_t
    let modifiedNanoseconds: Int
    var id: String { (scopeID ?? "legacy") + "/" + slot }
    var name: String { (project as NSString).lastPathComponent }
}

struct CaptureStore {
    let root: URL
    func statInfo(_ url: URL, directory: Bool) -> stat? {
        var info = stat()
        guard lstat(url.path, &info) == 0,
              info.st_uid == getuid(),
              (info.st_mode & mode_t(S_IFMT)) == mode_t(directory ? S_IFDIR : S_IFREG) else { return nil }
        return info
    }
    func children(_ url: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
    }
    func validSlot(_ slot: String) -> Bool {
        slot.range(of: "^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$", options: .regularExpression) != nil
    }
    func captures() -> [Capture] {
        guard statInfo(root, directory: true) != nil else { return [] }
        var entries = [Capture]()
        func add(_ file: URL, project: String, scopeID: String?, slot: String) {
            guard let info = statInfo(file, directory: false) else { return }
            entries.append(Capture(url: file, project: project, scopeID: scopeID, slot: slot, bytes: Int64(info.st_size),
                                   modified: Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec)),
                                   device: info.st_dev, inode: info.st_ino,
                                   modifiedNanoseconds: info.st_mtimespec.tv_nsec))
        }
        let projects = root.appendingPathComponent("projects", isDirectory: true)
        if statInfo(projects, directory: true) != nil {
            for folder in children(projects) {
                let hash = folder.lastPathComponent
                guard hash.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil,
                      statInfo(folder, directory: true) != nil else { continue }
                let label = folder.appendingPathComponent("scope.path")
                let fallback = "Unknown project (" + hash.prefix(12) + ")"
                let project: String
                if let info = statInfo(label, directory: false), info.st_size <= 16384,
                   let name = try? String(contentsOf: label, encoding: .utf8), !name.isEmpty {
                    project = name
                } else { project = fallback }
                for file in children(folder) where file.pathExtension == "log" {
                    let slot = file.deletingPathExtension().lastPathComponent
                    if validSlot(slot) { add(file, project: project, scopeID: hash, slot: slot) }
                }
            }
        }
        add(root.appendingPathComponent("dt-copy.log"), project: "Legacy unscoped capture", scopeID: nil, slot: "default")
        return entries.sorted {
            if $0.modified != $1.modified { return $0.modified > $1.modified }
            return $0.id < $1.id
        }
    }
    private func checkedDirectory(_ fd: Int32) throws -> Int32 {
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(),
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else {
            Darwin.close(fd)
            throw CocoaError(.fileReadNoPermission)
        }
        return fd
    }

    private func withCaptureParent<T>(_ item: Capture, _ action: (Int32, String) throws -> T) throws -> T {
        // Walk trusted relative components, rejecting symlinks and foreign owners.
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW
        let rootFD = try checkedDirectory(Darwin.open(root.path, flags))
        defer { Darwin.close(rootFD) }
        if let hash = item.scopeID {
            guard hash.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil,
                  validSlot(item.slot) else { throw CocoaError(.fileReadNoPermission) }
            let projectsFD = try checkedDirectory(openat(rootFD, "projects", flags))
            defer { Darwin.close(projectsFD) }
            let scopeFD = try checkedDirectory(openat(projectsFD, hash, flags))
            defer { Darwin.close(scopeFD) }
            return try action(scopeFD, item.slot + ".log")
        }
        guard item.slot == "default" else { throw CocoaError(.fileReadNoPermission) }
        return try action(rootFD, "dt-copy.log")
    }

    func openCapture(_ item: Capture) throws -> FileHandle {
        try withCaptureParent(item) { parent, name in
            let fd = openat(parent, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_uid == getuid(),
                  (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
                Darwin.close(fd)
                throw CocoaError(.fileReadNoPermission)
            }
            return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        }
    }

    func delete(_ item: Capture) throws {
        try withCaptureParent(item) { parent, name in
            var info = stat()
            guard fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            guard info.st_uid == getuid(),
                  (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
                throw CocoaError(.fileWriteNoPermission)
            }
            // Refuse to delete a slot that has been replaced since the catalog was loaded.
            guard info.st_dev == item.device, info.st_ino == item.inode,
                  Int64(info.st_size) == item.bytes,
                  Double(info.st_mtimespec.tv_sec) == item.modified.timeIntervalSince1970,
                  info.st_mtimespec.tv_nsec == item.modifiedNanoseconds else {
                throw NSError(domain: "DTClipboard", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "This capture changed. Refresh and select it again."
                ])
            }
            guard unlinkat(parent, name, 0) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
    }

    func preview(_ item: Capture) throws -> String {
        let file = try openCapture(item)
        defer { try? file.close() }
        let limit = 128 * 1024
        let data = try file.read(upToCount: limit + 1) ?? Data()
        let text = String(decoding: data.prefix(limit), as: UTF8.self)
        return text + (data.count > limit ? "\n\n[Preview limited to 128 KiB. Copy includes the full capture.]" : "")
    }
    func copy(_ item: Capture) throws {
        let file = try openCapture(item)
        defer { try? file.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pbcopy")
        process.standardInput = file
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}

struct CaptureGroup: Identifiable {
    let id: String
    let project: String
    let items: [Capture]
    var title: String { (project as NSString).lastPathComponent }
}

struct ClipboardBrowser: View {
    let store: CaptureStore
    @State private var items: [Capture] = []
    @State private var selected: String?
    @State private var search = ""
    @State private var preview = ""
    @State private var status = ""
    var filtered: [Capture] {
        search.isEmpty ? items : items.filter {
            ($0.project + " " + $0.slot).localizedCaseInsensitiveContains(search)
        }
    }
    var current: Capture? { filtered.first { $0.id == selected } }
    var groups: [CaptureGroup] {
        Dictionary(grouping: filtered, by: { $0.scopeID ?? "legacy" }).map { id, captures in
            CaptureGroup(id: id, project: captures[0].project, items: captures)
        }.sorted {
            if ($0.id == "legacy") != ($1.id == "legacy") { return $1.id == "legacy" }
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }
    private var projectCount: Int { Set(items.map { $0.scopeID ?? "legacy" }).count }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("DT Clipboard").font(.title2.bold())
                    Text("\(items.count) captures · \(projectCount) groups").foregroundColor(.secondary)
                }
                Spacer()
                Button("Refresh") { refresh() }.keyboardShortcut("r")
            }.padding(16)
            Divider()
            HSplitView {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Filter projects or slots", text: $search)
                    if filtered.isEmpty {
                        Text(search.isEmpty ? "No saved captures" : "No matching captures")
                            .font(.callout).foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 20) {
                                ForEach(groups) { group in
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                                            Text(group.id == "legacy" ? "Legacy" : group.title)
                                                .font(.system(size: 20, weight: .bold))
                                                .foregroundColor(.primary)
                                                .lineLimit(2)
                                            Spacer(minLength: 4)
                                            Text(String(group.items.count))
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                        .help(group.project)
                                        Divider()
                                        VStack(alignment: .leading, spacing: 3) {
                                            ForEach(group.items) { item in
                                                captureRow(item)
                                            }
                                        }.padding(.leading, 8)
                                    }
                                }
                            }.padding(.vertical, 8).padding(.trailing, 4)
                        }
                    }
                }.padding(12).frame(minWidth: 240, idealWidth: 300, maxWidth: 380)
                VStack(alignment: .leading, spacing: 10) {
                    if let item = current {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name + " / " + item.slot)
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(.primary)
                                Text(item.project).font(.caption).foregroundColor(.secondary).textSelection(.enabled)
                                Text(ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file) + " · " + item.modified.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button { confirmDelete(item) } label: {
                                Label("Delete", systemImage: "trash")
                            }.help("Delete this saved capture")
                            Button { copy(item) } label: {
                                Label("Copy", systemImage: "doc.on.doc")
                            }.keyboardShortcut("c", modifiers: [.command, .shift])
                        }
                        ScrollView([.vertical, .horizontal]) {
                            Text(preview).font(.system(.body, design: .monospaced))
                                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                        }.background(Color(nsColor: .textBackgroundColor))
                    } else {
                        Spacer()
                        Text("Select a saved capture to preview it.")
                            .foregroundColor(.secondary).frame(maxWidth: .infinity)
                        Spacer()
                    }
                }.padding(16).frame(minWidth: 340)
            }
            Divider()
            HStack {
                Text(status.isEmpty ? "Saved locally by DT · Copy changes the macOS clipboard" : status)
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
            }.padding(10)
        }
        .frame(minWidth: 700, minHeight: 430)
        .onAppear { refresh() }
        .onChange(of: selected) { _ in loadPreview() }
        .onChange(of: search) { _ in
            if current == nil { selected = filtered.first?.id }
            loadPreview()
        }
    }
    private func captureRow(_ item: Capture) -> some View {
        HStack(spacing: 4) {
            Button {
                selected = item.id
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "doc.text")
                        .foregroundColor(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.slot)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            Text(ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file))
                            Text("·")
                            Text(item.modified, style: .relative)
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .padding(.vertical, 7)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected == item.id ? .isSelected : [])
            Button { copy(item) } label: {
                Image(systemName: "doc.on.doc")
                    .foregroundColor(.secondary)
                    .padding(7)
            }
            .buttonStyle(.borderless)
            .help("Copy " + item.slot)
            .accessibilityLabel("Copy " + item.slot)
        }
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(selected == item.id ? Color.accentColor.opacity(0.12) : Color.clear)
        )
    }
    func refresh() {
        status = ""
        items = store.captures()
        if current == nil { selected = filtered.first?.id }
        loadPreview()
    }
    func loadPreview() {
        status = ""
        guard let item = current else { preview = ""; return }
        do { preview = try store.preview(item) }
        catch { preview = "Capture unavailable. Refresh to reload."; status = error.localizedDescription }
    }
    func confirmDelete(_ item: Capture) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Delete " + item.name + " / " + item.slot + "?"
        alert.informativeText = "This permanently removes the saved DT capture. Your macOS clipboard and other captures will not change."
        alert.addButton(withTitle: "Cancel")
        let deleteButton = alert.addButton(withTitle: "Delete")
        deleteButton.hasDestructiveAction = true
        deleteButton.keyEquivalent = ""
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        do {
            try store.delete(item)
            refresh()
        } catch {
            let failure = NSAlert(error: error)
            failure.runModal()
            refresh()
        }
    }
    func copy(_ item: Capture) {
        do { try store.copy(item); status = "Copied " + item.name + " / " + item.slot + " to clipboard." }
        catch { status = "Copy failed: " + error.localizedDescription }
    }
}

final class BrowserDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store: CaptureStore
    var window: NSWindow?
    init(store: CaptureStore) { self.store = store }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 580),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "DT Clipboard"
        window.contentView = NSHostingView(rootView: ClipboardBrowser(store: store))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: dt cb --gui\n", stderr)
    exit(2)
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = BrowserDelegate(store: CaptureStore(root: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)))
app.delegate = delegate
app.run()
