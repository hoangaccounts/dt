// Change History: 2026-12-12 — Native macOS cross-project clipboard browser.
// No server, no network, no third-party dependencies.
import AppKit
import SwiftUI
import Darwin

struct Capture: Identifiable {
    let url: URL
    let project: String
    let slot: String
    let bytes: Int64
    let modified: Date
    var id: String { url.path }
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
        func add(_ file: URL, project: String, slot: String) {
            guard let info = statInfo(file, directory: false) else { return }
            entries.append(Capture(url: file, project: project, slot: slot, bytes: Int64(info.st_size),
                                   modified: Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec))))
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
                    if validSlot(slot) { add(file, project: project, slot: slot) }
                }
            }
        }
        add(root.appendingPathComponent("dt-copy.log"), project: "Legacy unscoped capture", slot: "default")
        return entries.sorted {
            if $0.modified != $1.modified { return $0.modified > $1.modified }
            return $0.id < $1.id
        }
    }
    func openCapture(_ item: Capture) throws -> FileHandle {
        // Recheck parent directories and use O_NOFOLLOW for the final file.
        let parent = item.url.deletingLastPathComponent()
        let projects = root.appendingPathComponent("projects", isDirectory: true)
        guard statInfo(root, directory: true) != nil,
              parent.path == root.path || (parent.deletingLastPathComponent().path == projects.path &&
                  statInfo(projects, directory: true) != nil && statInfo(parent, directory: true) != nil) else {
            throw CocoaError(.fileReadNoPermission)
        }
        let fd = open(item.url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw CocoaError(.fileReadNoSuchFile) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(),
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            close(fd)
            throw CocoaError(.fileReadNoPermission)
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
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
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("DT Clipboard").font(.title2.bold())
                    Text("\(items.count) saved captures across projects").foregroundColor(.secondary)
                }
                Spacer()
                Button("Refresh") { refresh() }.keyboardShortcut("r")
            }.padding(16)
            Divider()
            HSplitView {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Filter projects or slots", text: $search)
                    List(selection: $selected) {
                        ForEach(filtered) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name).font(.headline).lineLimit(1)
                                    Text(item.slot + "  ·  " + ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file))
                                        .font(.caption).foregroundColor(.secondary)
                                    Text(item.modified, style: .relative).font(.caption2).foregroundColor(.secondary)
                                }
                                Spacer()
                                Button("Copy") { copy(item) }.buttonStyle(.borderless)
                            }.padding(.vertical, 4).tag(item.id)
                        }
                    }
                }.padding(12).frame(minWidth: 260, idealWidth: 320)
                VStack(alignment: .leading, spacing: 10) {
                    if let item = current {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.slot).font(.headline)
                                Text(item.project).font(.caption).foregroundColor(.secondary).textSelection(.enabled)
                            }
                            Spacer()
                            Button("Copy") { copy(item) }.keyboardShortcut("c", modifiers: [.command, .shift])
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
    func refresh() {
        items = store.captures()
        if current == nil { selected = filtered.first?.id }
        loadPreview()
    }
    func loadPreview() {
        guard let item = current else { preview = ""; return }
        do { preview = try store.preview(item) }
        catch { preview = "Capture unavailable. Refresh to reload."; status = error.localizedDescription }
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
