import Foundation

/// How a resource is presented/edited.
public enum ResourceView {
    case script(String)                       // editable resource script; compile to replace
    case text(String, TextEncodingKind)       // raw text (manifest, html, ...)
    case dfm(String)                          // Delphi form in text format
    case image(ImageKind)                     // png/jpg/gif/bmp... held directly in data
    case bitmap                               // BITMAP resource (DIB)
    case iconGroup(isCursor: Bool)            // ICON/CURSOR group
    case iconImage(isCursor: Bool)            // a single ICON/CURSOR image
    case animatedCursor                       // .ani
    case media(ImageKind)                     // wav / midi / avi
    case binary                               // hex view only

    public var isEditableText: Bool {
        switch self {
        case .script, .text, .dfm: return true
        default: return false
        }
    }
}

public enum Decompiler {
    // MARK: Strings

    public static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\0": out += "\\0"
            default:
                if u.value < 0x20 || u.value == 0x7F {
                    out += "\\x" + String(format: "%02X", u.value)
                } else if (0x80...0x9F).contains(u.value) || u.value == 0xFEFF || (0xD800...0xDFFF).contains(u.value) || u.value == 0xFFFD {
                    out += "\\u" + String(format: "%04X", u.value)
                } else {
                    out.unicodeScalars.append(u)
                }
            }
        }
        return out + "\""
    }

    /// Quote a byte string (each byte as Latin-1, non printable as \xHH).
    public static func quoteBytes(_ b: [UInt8]) -> String {
        var out = "\""
        for c in b {
            switch c {
            case 0x5C: out += "\\\\"
            case 0x22: out += "\\\""
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x20...0x7E: out.unicodeScalars.append(UnicodeScalar(c))
            default: out += "\\x" + String(format: "%02X", c)
            }
        }
        return out + "\""
    }

    static func langLine(_ lang: UInt16) -> String { "LANGUAGE " + Languages.rcText(lang) }

    // MARK: Classification

    public static func view(for r: Resource, in set: ResourceSet?) -> ResourceView {
        let d = r.data
        if case .ordinal(let t) = r.type {
            switch t {
            case RT.menu, RT.dialog, RT.string, RT.accelerator, RT.messageTable, RT.version, RT.toolbar, RT.dlgInit:
                if let s = try? script(for: r, includeLanguage: true) { return .script(s) }
                return .binary
            case RT.bitmap:
                return .bitmap
            case RT.groupIcon: return .iconGroup(isCursor: false)
            case RT.groupCursor: return .iconGroup(isCursor: true)
            case RT.icon: return .iconImage(isCursor: false)
            case RT.cursor: return .iconImage(isCursor: true)
            case RT.aniCursor, RT.aniIcon:
                return ImageUtil.parseANI(d) != nil ? .animatedCursor : .binary
            case RT.manifest, RT.html, RT.dlgInclude:
                if let (s, e) = detectTextEncoding(d) { return .text(s, e) }
                return .binary
            case RT.font, RT.fontDir, RT.plugPlay, RT.vxd:
                return .binary
            case RT.rcdata:
                if d.hasPrefix("TPF0"), let s = try? DFM.binaryToText(d) { return .dfm(s) }
            default: break
            }
        }
        if let k = ImageUtil.detect(d) {
            switch k {
            case .ani: return .animatedCursor
            case .wav, .midi, .avi, .mp3: return .media(k)
            default: return .image(k)
            }
        }
        if d.hasPrefix("TPF0"), let s = try? DFM.binaryToText(d) { return .dfm(s) }
        if d.count > 0, d.count < 4_000_000, let (s, e) = detectTextEncoding(d), looksLikeText(s, d) { return .text(s, e) }
        return .binary
    }

    static func looksLikeText(_ s: String, _ d: [UInt8]) -> Bool {
        if s.isEmpty { return false }
        // Require a minimal amount of letters for very small blobs
        let letters = s.unicodeScalars.filter { CharacterSet.letters.contains($0) || $0 == " " }.count
        return d.count >= 4 && letters * 2 >= s.unicodeScalars.count / 2
    }

    // MARK: Scripts

    /// Returns an RC script for script-type resources.
    public static func script(for r: Resource, includeLanguage: Bool) throws -> String {
        guard case .ordinal(let t) = r.type else { throw RHError("No script representation") }
        let name = r.name.scriptText
        let lang = includeLanguage ? langLine(r.lang) + "\n" : ""
        switch t {
        case RT.dialog:
            return dialogScript(try DialogTemplate.parse(r.data), name: r.name, lang: includeLanguage ? r.lang : nil)
        case RT.menu:
            return menuScript(try MenuTemplate.parse(r.data), name: r.name, lang: includeLanguage ? r.lang : nil)
        case RT.string:
            guard let block = r.name.ordinal else { throw RHError("Invalid string table name") }
            var s = "STRINGTABLE\n" + lang + "{\n"
            for (id, text) in StringTableBlock.parse(r.data, blockID: block) {
                s += "\(id), \t\(quote(text))\n"
            }
            return s + "}\n"
        case RT.accelerator:
            var s = "\(name) ACCELERATORS\n" + lang + "{\n"
            for a in Accelerator.parse(r.data) { s += "  " + accelLine(a) + "\n" }
            return s + "}\n"
        case RT.messageTable:
            var s = "\(name) MESSAGETABLE\n" + lang + "{\n"
            for (id, text) in MessageTable.parse(r.data, codePage: Languages.codePage(r.lang)) {
                s += "  " + (id > 0xFFFF ? hex(id, digits: 8) : String(id)) + ", \t" + quote(text) + "\n"
            }
            return s + "}\n"
        case RT.version:
            return versionScript(try VersionInfo.parse(r.data), name: r.name, lang: includeLanguage ? r.lang : nil)
        case RT.toolbar:
            guard let tb = ToolbarResource.parse(r.data) else { throw RHError("Invalid toolbar resource") }
            var s = "\(name) TOOLBAR \(tb.width), \(tb.height)\n" + lang + "{\n"
            for i in tb.items { s += i == 0 ? "  SEPARATOR\n" : "  BUTTON \(i)\n" }
            return s + "}\n"
        case RT.dlgInit:
            return "\(name) DLGINIT\n" + lang + rawBlock(r.data)
        default:
            throw RHError("No script representation")
        }
    }

    /// Generic raw data block for binary data in RC syntax.
    public static func rawBlock(_ d: [UInt8]) -> String {
        var s = "{\n"
        var words: [String] = []
        var i = 0
        while i + 1 < d.count {
            words.append(String(format: "0x%04X", Int(d[i]) | Int(d[i + 1]) << 8))
            i += 2
        }
        if i < d.count { words.append(quoteBytes([d[i]])) }
        for chunk in stride(from: 0, to: words.count, by: 8) {
            s += "  " + words[chunk..<min(chunk + 8, words.count)].joined(separator: ", ")
            s += chunk + 8 < words.count ? ",\n" : "\n"
        }
        return s + "}\n"
    }

    public static func accelLine(_ a: Accelerator) -> String {
        var parts: [String] = []
        if a.flags & 1 != 0 {
            parts.append(VirtualKeys.name(Int(a.key)) ?? String(a.key))
        } else if a.key < 32 && a.key > 0 {
            parts.append("\"^" + String(UnicodeScalar(UInt8(a.key + 64))) + "\"")
        } else if a.key >= 32 && a.key < 127 {
            parts.append(quote(String(UnicodeScalar(UInt8(a.key)))))
        } else {
            parts.append(String(a.key))
        }
        parts.append(String(a.id))
        parts.append(a.flags & 1 != 0 ? "VIRTKEY" : "ASCII")
        if a.flags & 2 != 0 { parts.append("NOINVERT") }
        if a.flags & 4 != 0 { parts.append("SHIFT") }
        if a.flags & 8 != 0 { parts.append("CONTROL") }
        if a.flags & 0x10 != 0 { parts.append("ALT") }
        return parts.joined(separator: ", ")
    }

    // MARK: Dialogs

    public static func controlStyleText(_ c: DialogControl) -> String {
        var names = StyleTables.decompose(c.style, tables: [StyleTables.table(forClass: c.className), StyleTables.wsControl])
        if c.style & 0x4000_0000 == 0 { names.append("NOT WS_CHILD") }
        if c.style & 0x1000_0000 == 0 { names.append("NOT WS_VISIBLE") }
        if names.first?.hasPrefix("NOT ") ?? true { names.insert("0x00000000", at: 0) }
        return names.joined(separator: " | ")
    }

    public static func styleText(_ v: UInt32, tables: [[StyleFlag]]) -> String {
        let n = StyleTables.decompose(v, tables: tables)
        return n.isEmpty ? "0x00000000" : n.joined(separator: " | ")
    }

    public static func dialogStyleText(_ v: UInt32) -> String { styleText(v, tables: [StyleTables.ds, StyleTables.wsWindow]) }
    public static func exStyleText(_ v: UInt32) -> String { v == 0 ? "0x00000000" : styleText(v, tables: [StyleTables.wsEx]) }

    public static func controlLine(_ c: DialogControl, isEx: Bool) -> String {
        let text: String
        switch c.title {
        case .ordinal(let n)?: text = String(n)
        case .name(let s)?: text = quote(s)
        case nil: text = "\"\""
        }
        let cls: String
        if case .ordinal(let n) = c.windowClass, (0x80...0x85).contains(n) { cls = c.className } else { cls = quote(c.className) }
        var s = "   CONTROL \(text), \(c.id), \(cls), \(controlStyleText(c)), \(c.x), \(c.y), \(c.cx), \(c.cy)"
        if isEx || c.exStyle != 0 || c.helpID != 0 { s += ", " + exStyleText(c.exStyle) }
        if isEx && c.helpID != 0 { s += ", \(c.helpID)" }
        if !c.extra.isEmpty {
            var words: [String] = []
            var i = 0
            while i + 1 < c.extra.count { words.append(String(format: "0x%04X", Int(c.extra[i]) | Int(c.extra[i + 1]) << 8)); i += 2 }
            if i < c.extra.count { words.append(quoteBytes([c.extra[i]])) }
            s += "\n   {\n      " + words.joined(separator: ", ") + "\n   }"
        }
        return s
    }

    public static func dialogScript(_ d: DialogTemplate, name: ResID, lang: UInt16?) -> String {
        var s = "\(name.scriptText) \(d.isEx ? "DIALOGEX" : "DIALOG") \(d.x), \(d.y), \(d.cx), \(d.cy)"
        if d.isEx && d.helpID != 0 { s += ", \(d.helpID)" }
        s += "\nSTYLE " + dialogStyleText(d.style) + "\n"
        if d.exStyle != 0 { s += "EXSTYLE " + exStyleText(d.exStyle) + "\n" }
        if !d.caption.isEmpty || d.style & 0x00C0_0000 == 0x00C0_0000 { s += "CAPTION " + quote(d.caption) + "\n" }
        if let m = d.menu { s += "MENU " + m.scriptText + "\n" }
        if let c = d.windowClass {
            switch c {
            case .ordinal(let n): s += "CLASS \(n)\n"
            case .name(let n): s += "CLASS " + quote(n) + "\n"
            }
        }
        if let l = lang { s += langLine(l) + "\n" }
        if d.hasFont {
            s += "FONT \(d.pointSize), " + quote(d.typeface)
            if d.isEx && (d.weight != 0 || d.italic != 0 || d.charset != 0) {
                s += ", \(d.weight), \(d.italic), " + hex(UInt32(d.charset))
            }
            s += "\n"
        }
        s += "{\n"
        for c in d.controls { s += controlLine(c, isEx: d.isEx) + "\n" }
        return s + "}\n"
    }

    // MARK: Menus

    static let mftFlags: [StyleFlag] = [
        StyleFlag("MFT_SEPARATOR", 0x800), StyleFlag("MFT_BITMAP", 4), StyleFlag("MFT_MENUBARBREAK", 0x20),
        StyleFlag("MFT_MENUBREAK", 0x40), StyleFlag("MFT_OWNERDRAW", 0x100), StyleFlag("MFT_RADIOCHECK", 0x200),
        StyleFlag("MFT_RIGHTORDER", 0x2000), StyleFlag("MFT_RIGHTJUSTIFY", 0x4000),
    ]
    static let mfsFlags: [StyleFlag] = [
        StyleFlag("MFS_GRAYED", 3), StyleFlag("MFS_CHECKED", 8), StyleFlag("MFS_HILITE", 0x80), StyleFlag("MFS_DEFAULT", 0x1000),
    ]

    static func menuOptions(_ f: UInt16) -> [String] {
        var o: [String] = []
        if f & 0x8 != 0 { o.append("CHECKED") }
        if f & 0x1 != 0 { o.append("GRAYED") }
        if f & 0x2 != 0 { o.append("INACTIVE") }
        if f & 0x4000 != 0 { o.append("HELP") }
        if f & 0x20 != 0 { o.append("MENUBARBREAK") }
        if f & 0x40 != 0 { o.append("MENUBREAK") }
        if f & 0x4 != 0 { o.append("BITMAP") }
        if f & 0x100 != 0 { o.append("OWNERDRAW") }
        if f & 0x200 != 0 { o.append("RADIOCHECK") }
        let rest = f & ~UInt16(0x436F)
        if rest != 0 { o.append(hex(UInt32(rest))) }
        return o
    }

    public static func menuScript(_ m: MenuTemplate, name: ResID, lang: UInt16?) -> String {
        var s = "\(name.scriptText) \(m.isEx ? "MENUEX" : "MENU")\n"
        if let l = lang { s += langLine(l) + "\n" }
        s += "{\n"
        func emit(_ items: [MenuItem], _ indent: String) {
            for it in items {
                if m.isEx {
                    let type = it.type == 0 ? "" : Decompiler.styleText(it.type, tables: [mftFlags])
                    let state = it.state == 0 ? "" : Decompiler.styleText(it.state, tables: [mfsFlags])
                    if let ch = it.children {
                        var line = indent + "POPUP " + quote(it.text)
                        var params = [String(it.id), type.isEmpty ? "0" : type, state.isEmpty ? "0" : state, String(it.helpID)]
                        while let last = params.last, last == "0", params.count > 0 { params.removeLast() }
                        if !params.isEmpty { line += ", " + params.joined(separator: ", ") }
                        s += line + "\n" + indent + "{\n"
                        emit(ch, indent + "  ")
                        s += indent + "}\n"
                    } else {
                        var line = indent + "MENUITEM " + quote(it.text)
                        var params = [String(it.id), type.isEmpty ? "0" : type, state.isEmpty ? "0" : state]
                        while let last = params.last, last == "0", params.count > 1 { params.removeLast() }
                        line += ", " + params.joined(separator: ", ")
                        s += line + "\n"
                    }
                } else {
                    if let ch = it.children {
                        let opts = menuOptions(it.flags)
                        s += indent + "POPUP " + quote(it.text) + (opts.isEmpty ? "" : ", " + opts.joined(separator: ", ")) + "\n"
                        s += indent + "{\n"
                        emit(ch, indent + "  ")
                        s += indent + "}\n"
                    } else if it.text.isEmpty && it.id == 0 && it.flags == 0x800 {
                        s += indent + "MENUITEM SEPARATOR\n"
                    } else {
                        let opts = menuOptions(it.flags)
                        s += indent + "MENUITEM " + quote(it.text) + ", \(it.id)" + (opts.isEmpty ? "" : ", " + opts.joined(separator: ", ")) + "\n"
                    }
                }
            }
        }
        emit(m.items, "  ")
        return s + "}\n"
    }

    // MARK: Version info

    public static func versionScript(_ v: VersionInfo, name: ResID, lang: UInt16?) -> String {
        var s = "\(name.scriptText) VERSIONINFO\n"
        s += "FILEVERSION " + v.fileVersion.map(String.init).joined(separator: ",") + "\n"
        s += "PRODUCTVERSION " + v.productVersion.map(String.init).joined(separator: ",") + "\n"
        s += "FILEOS " + hex(v.fileOS) + "\n"
        s += "FILETYPE " + hex(v.fileType) + "\n"
        if v.fileSubtype != 0 { s += "FILESUBTYPE " + hex(v.fileSubtype) + "\n" }
        if v.fileFlagsMask != 0x3F { s += "FILEFLAGSMASK " + hex(v.fileFlagsMask) + "\n" }
        if v.fileFlags != 0 { s += "FILEFLAGS " + hex(v.fileFlags) + "\n" }
        if let l = lang { s += langLine(l) + "\n" }
        s += "{\n"
        func emit(_ nodes: [VersionNode], _ indent: String, depth: Int) {
            for (i, n) in nodes.enumerated() {
                let isBlock = !n.children.isEmpty || (n.textValue == nil && n.binaryValue == nil)
                if isBlock {
                    s += indent + "BLOCK " + quote(n.key) + "\n" + indent + "{\n"
                    emit(n.children, indent + "\t", depth: depth + 1)
                    s += indent + "}\n"
                    if depth == 0 && i < nodes.count - 1 { s += "\n" }
                } else if let t = n.textValue {
                    s += indent + "VALUE " + quote(n.key) + ", " + quote(t) + "\n"
                } else if let b = n.binaryValue {
                    var words: [String] = []
                    var j = 0
                    while j + 1 < b.count { words.append(String(format: "0x%04X", Int(b[j]) | Int(b[j + 1]) << 8)); j += 2 }
                    if j < b.count { words.append(quoteBytes([b[j]])) }
                    s += indent + "VALUE " + quote(n.key) + ", " + words.joined(separator: " ") + "\n"
                }
            }
        }
        emit(v.children, "", depth: 0)
        return s + "}\n"
    }

    // MARK: Export to RC file

    public struct ExternalFile {
        public var fileName: String
        public var data: [UInt8]
    }

    /// Decompiles resources into a complete RC script. Binary resources are referenced as external files.
    public static func rcFile(_ resources: [Resource], set: ResourceSet, baseName: String = "") -> (script: String, files: [ExternalFile]) {
        var out = ""
        var files: [ExternalFile] = []
        var usedNames = Set<String>()
        var currentLang: UInt16? = nil
        let groupMembers: Set<String> = {
            var s = Set<String>()
            for r in set.items {
                if r.type == .ordinal(RT.groupIcon) { for id in GroupIconDir.memberIDs(r.data) { s.insert("3:\(id)") } }
                if r.type == .ordinal(RT.groupCursor) { for id in GroupIconDir.memberIDs(r.data) { s.insert("1:\(id)") } }
            }
            return s
        }()
        let selectedGroups = resources.filter { $0.type == .ordinal(RT.groupIcon) || $0.type == .ordinal(RT.groupCursor) }

        func uniqueName(_ base: String, _ ext: String) -> String {
            var n = base + "." + ext
            var i = 2
            while usedNames.contains(n.lowercased()) { n = base + "_\(i)." + ext; i += 1 }
            usedNames.insert(n.lowercased())
            return n
        }
        let multiLang = Set(resources.map { $0.lang }).count > 1

        for r in resources {
            // Skip icon/cursor images that belong to an exported group
            if let t = r.type.ordinal, t == RT.icon || t == RT.cursor, let id = r.name.ordinal {
                if groupMembers.contains("\(t):\(id)") && !selectedGroups.isEmpty { continue }
            }
            if currentLang != r.lang {
                out += "LANGUAGE " + Languages.rcText(r.lang) + "\n\n"
                currentLang = r.lang
            }
            let v = view(for: r, in: set)
            let fileBase = (baseName.isEmpty ? "" : baseName + "_") + RT.displayName(r.type).replacingOccurrences(of: " ", with: "")
                + "_" + r.name.fileSafe + (multiLang ? "_\(r.lang)" : "")
            switch v {
            case .script:
                if let s = try? script(for: r, includeLanguage: false) { out += s + "\n"; continue }
            default: break
            }
            var typeText = r.type.ordinal.map { String($0) } ?? r.type.scriptText
            var data = r.data
            var ext = "bin"
            switch r.type.ordinal {
            case RT.groupIcon?:
                guard let f = ImageUtil.iconFile(group: r, in: set) else { continue }
                data = f; ext = "ico"; typeText = "ICON"
            case RT.groupCursor?:
                guard let f = ImageUtil.iconFile(group: r, in: set) else { continue }
                data = f; ext = "cur"; typeText = "CURSOR"
            case RT.bitmap?:
                data = ImageUtil.bmpFile(fromDIB: r.data); ext = "bmp"; typeText = "BITMAP"
            case RT.html?: ext = "htm"; typeText = "HTML"
            case RT.manifest?: ext = "manifest"; typeText = "24"
            case RT.rcdata?:
                typeText = "RCDATA"
                if r.data.hasPrefix("TPF0") { ext = "dfm" } else if let k = ImageUtil.detect(r.data) { ext = k.fileExtension }
                else if case .text = v { ext = "txt" }
            case RT.font?: ext = "fnt"; typeText = "FONT"
            case RT.aniCursor?: ext = "ani"; typeText = "ANICURSOR"
            case RT.aniIcon?: ext = "ani"; typeText = "ANIICON"
            case RT.icon?, RT.cursor?: ext = "bin"
            default:
                if let k = ImageUtil.detect(r.data) { ext = k.fileExtension }
                else if case .text = v { ext = "txt" }
            }
            let fn = uniqueName(fileBase, ext)
            files.append(ExternalFile(fileName: fn, data: data))
            out += "\(r.name.scriptText) \(typeText) " + quote(fn) + "\n\n"
        }
        if out.unicodeScalars.contains(where: { $0.value > 0x7F }) {
            out = "#pragma code_page(65001)\n\n" + out
        }
        return (out, files)
    }
}
