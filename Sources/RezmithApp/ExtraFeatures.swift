import AppKit
import RezmithCore

// MARK: - Icon file helpers

enum IconFiles {
    /// Loads a file usable as a new icon/cursor: .ico/.cur as-is, PNG (any size ≤ 256) wrapped in a one-image .ico,
    /// and other images (JPEG, TIFF, BMP, HEIC …) converted to PNG first.
    static func load(_ url: URL) throws -> [UInt8] {
        let data = [UInt8](try Data(contentsOf: url))
        if let k = ImageUtil.detect(data), k == .ico || k == .cur { return data }
        guard let img = NSImage(data: Data(data)), let rep = img.representations.first else {
            throw RHError("\(url.lastPathComponent) is not an icon, cursor or image file.")
        }
        var w = rep.pixelsWide, h = rep.pixelsHigh
        var png: [UInt8]
        if ImageUtil.detect(data) == .png && w <= 256 && h <= 256 {
            png = data
        } else {
            // Scale down to fit 256×256 and re-encode as PNG.
            let scale = min(1, 256 / CGFloat(max(w, h)))
            w = max(1, Int(CGFloat(w) * scale)); h = max(1, Int(CGFloat(h) * scale))
            guard let bmp = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
                throw RHError("Unable to convert \(url.lastPathComponent).")
            }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bmp)
            NSGraphicsContext.current?.imageInterpolation = .high
            img.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
            NSGraphicsContext.restoreGraphicsState()
            guard let d = bmp.representation(using: .png, properties: [:]) else { throw RHError("Unable to convert \(url.lastPathComponent).") }
            png = [UInt8](d)
        }
        var ico: [UInt8] = [0, 0, 1, 0, 1, 0]                       // ICONDIR, 1 image
        ico += [UInt8(w >= 256 ? 0 : w), UInt8(h >= 256 ? 0 : h), 0, 0, 1, 0, 32, 0]
        let size = UInt32(png.count), offset = UInt32(6 + 16)
        ico += withUnsafeBytes(of: size.littleEndian, Array.init)
        ico += withUnsafeBytes(of: offset.littleEndian, Array.init)
        return ico + png
    }
}

// MARK: - Replace Icon

/// "Replace Icon…": choose which icon (or cursor) group in the file gets the new icon, with previews.
final class ReplaceIconSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private let groups: [Resource]
    private let thumbs: [NSImage?]
    private let set: ResourceSet
    private let table = NSTableView()
    private static var active: ReplaceIconSheet?

    init(set: ResourceSet) {
        self.set = set
        groups = set.items.filter { $0.type == .ordinal(RT.groupIcon) || $0.type == .ordinal(RT.groupCursor) }
        thumbs = groups.map { g in
            ImageFactory.images(for: g, in: set).min(by: { abs($0.pixelSize.width - 32) < abs($1.pixelSize.width - 32) })?.image
        }
    }

    static func ask(set: ResourceSet, newIcon: [UInt8], fileName: String, preselect: ResourceKey?, on window: NSWindow?,
                    _ done: @escaping (Resource) -> Void) {
        let me = ReplaceIconSheet(set: set)
        guard !me.groups.isEmpty else { UI.alert("This file has no icons or cursors to replace."); return }
        active = me
        let s = FormSheet(title: "Replace Icon", width: 520)
        let info = NSTextField(wrappingLabelWithString: "Select the icon to replace with \"\(fileName)\":")
        s.stack.insertArrangedSubview(info, at: 0)

        let col = NSTableColumn(identifier: .init("icon"))
        me.table.addTableColumn(col)
        me.table.headerView = nil
        me.table.rowHeight = 40
        me.table.dataSource = me
        me.table.delegate = me
        me.table.style = .inset
        let sc = NSScrollView()
        sc.documentView = me.table
        sc.hasVerticalScroller = true
        sc.borderType = .bezelBorder
        sc.translatesAutoresizingMaskIntoConstraints = false
        sc.widthAnchor.constraint(equalToConstant: 300).isActive = true
        sc.heightAnchor.constraint(equalToConstant: 280).isActive = true

        // New icon preview
        let preview = NSStackView()
        preview.orientation = .vertical
        preview.alignment = .centerX
        preview.addArrangedSubview(UI.label("New icon", bold: true))
        if let (_, imgs) = try? ImageUtil.parseIconFile(newIcon) {
            for im in imgs.sorted(by: { $0.width > $1.width }).prefix(4) {
                if let ni = ImageFactory.iconImage(im.data, isCursor: false) {
                    let iv = NSImageView(image: ni)
                    let side = CGFloat(min(64, im.width))
                    iv.imageScaling = .scaleProportionallyUpOrDown
                    iv.widthAnchor.constraint(equalToConstant: side).isActive = true
                    iv.heightAnchor.constraint(equalToConstant: side).isActive = true
                    preview.addArrangedSubview(iv)
                    preview.addArrangedSubview(UI.label("\(im.width) × \(im.height)", size: 10))
                }
            }
        }
        let row = NSStackView(views: [sc, preview])
        row.alignment = .top
        row.spacing = 20
        s.addFull(row)
        s.okButton.title = "Replace"

        let idx = preselect.flatMap { k in me.groups.firstIndex { $0.key == k } } ?? 0
        me.table.reloadData()
        me.table.selectRowIndexes([idx], byExtendingSelection: false)
        me.table.scrollRowToVisible(idx)
        s.validate = { me.table.selectedRow >= 0 }
        s.begin(on: window) { ok in
            defer { active = nil }
            if ok, me.table.selectedRow >= 0 { done(me.groups[me.table.selectedRow]) }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { groups.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let g = groups[row]
        let iv = NSImageView(image: thumbs[row] ?? NSImage(systemSymbolName: "questionmark.square", accessibilityDescription: nil)!)
        iv.imageScaling = .scaleProportionallyUpOrDown
        iv.widthAnchor.constraint(equalToConstant: 32).isActive = true
        iv.heightAnchor.constraint(equalToConstant: 32).isActive = true
        let kind = g.type == .ordinal(RT.groupCursor) ? "Cursor" : "Icon"
        let label = NSTextField(labelWithString: "\(kind)  \(g.name)  :  \(g.lang)")
        let count = GroupIconDir.parse(g.data).entries.count
        let sub = NSTextField(labelWithString: "\(count) image\(count == 1 ? "" : "s")")
        sub.font = .systemFont(ofSize: 10)
        sub.textColor = .secondaryLabelColor
        let texts = NSStackView(views: [label, sub])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 1
        let st = NSStackView(views: [iv, texts])
        st.spacing = 10
        st.edgeInsets = NSEdgeInsets(top: 4, left: 6, bottom: 4, right: 6)
        return st
    }
}

// MARK: - Edit externally

/// Exports a resource to a temporary file, opens it in another app and re-imports it whenever that file is saved.
final class ExternalEditSession {
    let key: ResourceKey
    let url: URL
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private var lastStamp: Date?
    private let onChange: (URL) -> Void

    init(key: ResourceKey, url: URL, onChange: @escaping (URL) -> Void) {
        self.key = key
        self.url = url
        self.onChange = onChange
        lastStamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        watch()
    }

    deinit { stop() }

    func stop() {
        source?.cancel()
        source = nil
        pending?.cancel()
    }

    private func watch() {
        source?.cancel()
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            // The editor may have replaced the file atomically; try again shortly.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.watch() }
            return
        }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .attrib], queue: .main)
        src.setEventHandler { [weak self] in
            guard let self = self else { return }
            let ev = src.data
            self.scheduleReload()
            if ev.contains(.rename) || ev.contains(.delete) {
                // Atomic save: re-open the new file.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.watch() }
            }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    private func scheduleReload() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self = self, FileManager.default.fileExists(atPath: self.url.path) else { return }
            let stamp = (try? self.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if stamp == self.lastStamp { return }
            self.lastStamp = stamp
            self.onChange(self.url)
        }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    static func temporaryURL(for r: Resource, ext: String, docName: String) -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Rezmith-Edits", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = (docName as NSString).deletingPathExtension + "_" + RT.displayName(r.type).replacingOccurrences(of: " ", with: "") + "_" + r.name.fileSafe
        return dir.appendingPathComponent(base).appendingPathExtension(ext)
    }
}
