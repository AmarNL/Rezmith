import AppKit
import RezmithCore

// MARK: - Images

extension RGBAImage {
    var cgImage: CGImage? {
        guard width > 0, height > 0 else { return nil }
        let cs = CGColorSpaceCreateDeviceRGB()
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: cs,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }

    var nsImage: NSImage? {
        guard let cg = cgImage else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: width, height: height))
    }
}

struct DisplayImage {
    var image: NSImage
    var caption: String
    var pixelSize: NSSize
    var isAnimatedGIF = false
}

enum ImageFactory {
    /// Decodes an icon/cursor image blob (PNG or DIB).
    static func iconImage(_ data: [UInt8], isCursor: Bool) -> NSImage? {
        var d = data
        if isCursor && d.count > 4 && !d.hasPrefix([0x89, 0x50]) && ByteReader.u32(d, 0) != 40 && ByteReader.u32(d, 0) != 12 {
            d = Array(d[4...])
        }
        if d.hasPrefix([0x89, 0x50, 0x4E, 0x47]) { return NSImage(data: Data(d)) }
        return ImageUtil.decodeDIB(d, isIcon: true)?.nsImage
    }

    static func images(for r: Resource, in set: ResourceSet) -> [DisplayImage] {
        switch r.type.ordinal {
        case RT.groupIcon?, RT.groupCursor?:
            let (isCursor, entries) = GroupIconDir.parse(r.data)
            let mt: UInt16 = isCursor ? RT.cursor : RT.icon
            var out: [DisplayImage] = []
            for e in entries {
                guard let m = set.get(type: .ordinal(mt), name: .ordinal(e.id), lang: r.lang) ?? set.get(type: .ordinal(mt), name: .ordinal(e.id)),
                      let img = iconImage(m.data, isCursor: isCursor) else { continue }
                let px = img.representations.first.map { NSSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? img.size
                let bits = e.bitCount > 0 ? "\(e.bitCount) bit" : (m.data.hasPrefix([0x89, 0x50]) ? "PNG" : "")
                out.append(DisplayImage(image: img, caption: "\(Int(px.width)) x \(Int(px.height))\(bits.isEmpty ? "" : ", " + bits)  [\(e.id)]", pixelSize: px))
            }
            return out
        case RT.icon?, RT.cursor?:
            let isCursor = r.type.ordinal == RT.cursor
            guard let img = iconImage(r.data, isCursor: isCursor) else { return [] }
            let px = img.representations.first.map { NSSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? img.size
            var cap = "\(Int(px.width)) x \(Int(px.height))"
            if isCursor && r.data.count >= 4 { cap += ", hotspot \(ByteReader.u16(r.data, 0)),\(ByteReader.u16(r.data, 2))" }
            return [DisplayImage(image: img, caption: cap, pixelSize: px)]
        case RT.bitmap?:
            if let rgba = ImageUtil.decodeDIB(r.data), let img = rgba.nsImage {
                return [DisplayImage(image: img, caption: rgba.info, pixelSize: NSSize(width: rgba.width, height: rgba.height))]
            }
            if let img = NSImage(data: Data(ImageUtil.bmpFile(fromDIB: r.data))) {
                return [DisplayImage(image: img, caption: "\(Int(img.size.width)) x \(Int(img.size.height))", pixelSize: img.size)]
            }
            return []
        default:
            let k = ImageUtil.detect(r.data)
            if k == .bmp, let dib = try? ImageUtil.dib(fromBMPFile: r.data), let rgba = ImageUtil.decodeDIB(dib), let img = rgba.nsImage {
                return [DisplayImage(image: img, caption: rgba.info, pixelSize: NSSize(width: rgba.width, height: rgba.height))]
            }
            if k == .ico || k == .cur, let (isCur, imgs) = try? ImageUtil.parseIconFile(r.data) {
                return imgs.compactMap { im in
                    guard let img = iconImage(im.data, isCursor: false) else { return nil }
                    return DisplayImage(image: img, caption: "\(im.width) x \(im.height), \(im.bitCount) bit" + (isCur ? " (cursor)" : ""),
                                        pixelSize: NSSize(width: im.width, height: im.height))
                }
            }
            guard let img = NSImage(data: Data(r.data)) else { return [] }
            let rep = img.representations.first
            let px = rep.map { NSSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? img.size
            img.size = px
            return [DisplayImage(image: img, caption: "\(k?.rawValue.uppercased() ?? "Image"), \(Int(px.width)) x \(Int(px.height))",
                                 pixelSize: px, isAnimatedGIF: k == .gif)]
        }
    }

    /// Image used for SS_ICON / SS_BITMAP statics in the dialog designer.
    static func controlImage(_ title: ResID?, isIcon: Bool, set: ResourceSet?) -> NSImage? {
        guard let set = set, let t = title else { return nil }
        var name = t
        if case .name(let s) = t, s.hasPrefix("#"), let n = UInt16(s.dropFirst()) { name = .ordinal(n) }
        if isIcon {
            if let g = set.get(type: .ordinal(RT.groupIcon), name: name) {
                let imgs = images(for: g, in: set)
                return imgs.max(by: { abs($0.pixelSize.width - 32) > abs($1.pixelSize.width - 32) })?.image
            }
        } else if let b = set.get(type: .ordinal(RT.bitmap), name: name) {
            return images(for: b, in: set).first?.image
        }
        return nil
    }
}

// MARK: - Alerts and prompts

enum UI {
    static func alert(_ message: String, info: String = "", style: NSAlert.Style = .warning, window: NSWindow? = nil) {
        let a = NSAlert()
        a.messageText = message
        a.informativeText = info
        a.alertStyle = style
        a.runModal()
    }

    static func error(_ e: Error, title: String = "Error") {
        alert(title, info: "\(e)", style: .critical)
    }

    /// Returns index of chosen button.
    static func ask(_ message: String, info: String = "", buttons: [String], style: NSAlert.Style = .warning) -> Int {
        let a = NSAlert()
        a.messageText = message
        a.informativeText = info
        a.alertStyle = style
        for b in buttons { a.addButton(withTitle: b) }
        let r = a.runModal()
        return r.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }

    static func prompt(_ message: String, info: String = "", defaultValue: String = "") -> String? {
        let a = NSAlert()
        a.messageText = message
        a.informativeText = info
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: "Cancel")
        let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        tf.stringValue = defaultValue
        a.accessoryView = tf
        a.window.initialFirstResponder = tf
        return a.runModal() == .alertFirstButtonReturn ? tf.stringValue : nil
    }

    static func label(_ s: String, bold: Bool = false, size: CGFloat = 0) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        if bold { l.font = .boldSystemFont(ofSize: size > 0 ? size : NSFont.systemFontSize) }
        else if size > 0 { l.font = .systemFont(ofSize: size) }
        return l
    }
}

// MARK: - Preferences

enum Prefs {
    static let d = UserDefaults.standard
    static var editorFontName: String {
        get { d.string(forKey: "editorFontName") ?? "Menlo" }
        set { d.set(newValue, forKey: "editorFontName") }
    }
    static var editorFontSize: CGFloat {
        get { let v = d.double(forKey: "editorFontSize"); return v > 0 ? CGFloat(v) : 12 }
        set { d.set(Double(newValue), forKey: "editorFontSize") }
    }
    static var editorFont: NSFont {
        NSFont(name: editorFontName, size: editorFontSize) ?? .monospacedSystemFont(ofSize: editorFontSize, weight: .regular)
    }
    static var syntaxHighlighting: Bool {
        get { d.object(forKey: "syntaxHighlighting") as? Bool ?? true }
        set { d.set(newValue, forKey: "syntaxHighlighting") }
    }
    static var createBackup: Bool {
        get { d.object(forKey: "createBackup") as? Bool ?? true }
        set { d.set(newValue, forKey: "createBackup") }
    }
    static var showDesigners: Bool {
        get { d.object(forKey: "showDesigners") as? Bool ?? true }
        set { d.set(newValue, forKey: "showDesigners") }
    }
    static var designerGrid: Int {
        get { let v = d.integer(forKey: "designerGrid"); return v > 0 ? v : 4 }
        set { d.set(newValue, forKey: "designerGrid") }
    }
    static var showGrid: Bool {
        get { d.object(forKey: "showGrid") as? Bool ?? false }
        set { d.set(newValue, forKey: "showGrid") }
    }
    static var wordWrap: Bool {
        get { d.object(forKey: "wordWrap") as? Bool ?? false }
        set { d.set(newValue, forKey: "wordWrap") }
    }
}

extension NSMenu {
    @discardableResult
    func add(_ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command, target: AnyObject? = nil, tag: Int = 0) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.keyEquivalentModifierMask = mods
        i.target = target
        i.tag = tag
        addItem(i)
        return i
    }
    func sep() { addItem(.separator()) }
}

extension String {
    /// Removes Windows mnemonic ampersands ("&&" -> "&").
    var strippingMnemonics: String {
        var out = ""
        var it = makeIterator()
        while let c = it.next() {
            if c == "&" {
                if let n = it.next() { out.append(n) }
            } else { out.append(c) }
        }
        return out
    }
}

func fkey(_ n: Int) -> String { String(Character(UnicodeScalar(UInt32(NSF1FunctionKey + n - 1))!)) }
