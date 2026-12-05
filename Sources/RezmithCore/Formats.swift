import Foundation

// MARK: - Dialog

public struct DialogControl: Equatable {
    public var helpID: UInt32 = 0
    public var exStyle: UInt32 = 0
    public var style: UInt32 = 0x5000_0000
    public var x: Int16 = 0, y: Int16 = 0, cx: Int16 = 0, cy: Int16 = 0
    public var id: Int32 = 0
    public var windowClass: ResID = .ordinal(0x82)
    public var title: ResID? = .name("")
    public var extra: [UInt8] = []
    public init() {}

    public var className: String {
        switch windowClass {
        case .ordinal(0x80): return "BUTTON"
        case .ordinal(0x81): return "EDIT"
        case .ordinal(0x82): return "STATIC"
        case .ordinal(0x83): return "LISTBOX"
        case .ordinal(0x84): return "SCROLLBAR"
        case .ordinal(0x85): return "COMBOBOX"
        case .ordinal(let n): return String(n)
        case .name(let s): return s
        }
    }

    public var text: String {
        switch title {
        case .name(let s)?: return s
        case .ordinal(let n)?: return "#\(n)"
        case nil: return ""
        }
    }

    public static func classID(_ name: String) -> ResID {
        switch name.uppercased() {
        case "BUTTON": return .ordinal(0x80)
        case "EDIT": return .ordinal(0x81)
        case "STATIC": return .ordinal(0x82)
        case "LISTBOX": return .ordinal(0x83)
        case "SCROLLBAR": return .ordinal(0x84)
        case "COMBOBOX": return .ordinal(0x85)
        default: return .name(name)
        }
    }
}

public struct DialogTemplate: Equatable {
    public var isEx: Bool = true
    public var helpID: UInt32 = 0
    public var exStyle: UInt32 = 0
    public var style: UInt32 = 0x80C8_0088
    public var x: Int16 = 0, y: Int16 = 0, cx: Int16 = 250, cy: Int16 = 100
    public var menu: ResID? = nil
    public var windowClass: ResID? = nil
    public var caption: String = ""
    public var pointSize: UInt16 = 9
    public var weight: UInt16 = 0
    public var italic: UInt8 = 0
    public var charset: UInt8 = 0
    public var typeface: String = "Segoe UI"
    public var controls: [DialogControl] = []
    public init() {}

    public var hasFont: Bool { style & 0x40 != 0 }

    public static func parse(_ data: [UInt8]) throws -> DialogTemplate {
        var r = ByteReader(data)
        var d = DialogTemplate()
        let first = try r.u16(), second = try r.u16()
        var count: Int
        if first == 1 && second == 0xFFFF {
            d.isEx = true
            d.helpID = try r.u32()
            d.exStyle = try r.u32()
            d.style = try r.u32()
        } else {
            d.isEx = false
            r.pos = 0
            d.style = try r.u32()
            d.exStyle = try r.u32()
        }
        count = Int(try r.u16())
        d.x = try r.i16(); d.y = try r.i16(); d.cx = try r.i16(); d.cy = try r.i16()
        d.menu = try r.szOrOrd()
        d.windowClass = try r.szOrOrd()
        d.caption = try r.wstringZ()
        if d.hasFont {
            d.pointSize = try r.u16()
            if d.isEx {
                d.weight = try r.u16()
                d.italic = try r.u8()
                d.charset = try r.u8()
            }
            d.typeface = try r.wstringZ()
        } else {
            d.typeface = ""
        }
        for _ in 0..<count {
            r.align(4)
            if r.atEnd { break }
            var c = DialogControl()
            if d.isEx {
                c.helpID = try r.u32()
                c.exStyle = try r.u32()
                c.style = try r.u32()
            } else {
                c.style = try r.u32()
                c.exStyle = try r.u32()
            }
            c.x = try r.i16(); c.y = try r.i16(); c.cx = try r.i16(); c.cy = try r.i16()
            if d.isEx { c.id = try r.i32() } else { let v = try r.u16(); c.id = v == 0xFFFF ? -1 : Int32(v) }
            c.windowClass = try r.szOrOrd() ?? .name("")
            c.title = try r.szOrOrd() ?? .name("")
            let extraCount = Int(try r.u16())
            if extraCount > 0 {
                // For DIALOG templates the count includes the 2-byte size word itself in some compilers.
                let n = min(extraCount, r.remaining)
                c.extra = try r.bytes(n)
            }
            d.controls.append(c)
        }
        return d
    }

    public func build() -> [UInt8] {
        var w = ByteWriter()
        if isEx {
            w.u16(1); w.u16(0xFFFF)
            w.u32(helpID); w.u32(exStyle); w.u32(style)
        } else {
            w.u32(style); w.u32(exStyle)
        }
        w.u16(UInt16(controls.count))
        w.i16(Int(x)); w.i16(Int(y)); w.i16(Int(cx)); w.i16(Int(cy))
        w.szOrOrd(menu)
        w.szOrOrd(windowClass)
        w.wstring(caption)
        if hasFont {
            w.u16(pointSize)
            if isEx { w.u16(weight); w.u8(italic); w.u8(charset) }
            w.wstring(typeface)
        }
        for c in controls {
            w.align(4)
            if isEx { w.u32(c.helpID); w.u32(c.exStyle); w.u32(c.style) }
            else { w.u32(c.style); w.u32(c.exStyle) }
            w.i16(Int(c.x)); w.i16(Int(c.y)); w.i16(Int(c.cx)); w.i16(Int(c.cy))
            if isEx { w.u32(UInt32(bitPattern: c.id)) } else { w.u16(UInt16(truncatingIfNeeded: c.id)) }
            w.szOrOrd(c.windowClass)
            switch c.title {
            case nil: w.u16(0)
            case .name(let s)?: w.wstring(s)
            case .ordinal(let n)?: w.u16(0xFFFF); w.u16(n)
            }
            w.u16(UInt16(c.extra.count))
            w.bytes(c.extra)
        }
        return w.data
    }
}

// MARK: - Menu

public struct MenuItem: Equatable {
    public var text: String = ""
    public var id: UInt32 = 0
    public var flags: UInt16 = 0       // MENU: MF_* option flags (without POPUP/END)
    public var type: UInt32 = 0        // MENUEX: MFT_*
    public var state: UInt32 = 0       // MENUEX: MFS_*
    public var helpID: UInt32 = 0      // MENUEX popups
    public var children: [MenuItem]? = nil
    public init() {}
    public init(text: String, id: UInt32 = 0, children: [MenuItem]? = nil) {
        self.text = text; self.id = id; self.children = children
    }

    public var isPopup: Bool { children != nil }
    public var isSeparator: Bool {
        if children != nil { return false }
        return (type & 0x800) != 0 || (flags & 0x800) != 0 || (text.isEmpty && id == 0 && (flags & 0x904) == 0 && type & 0x104 == 0)
    }
}

public struct MenuTemplate: Equatable {
    public var isEx = false
    public var helpID: UInt32 = 0
    public var items: [MenuItem] = []
    public init() {}

    public static func parse(_ data: [UInt8]) throws -> MenuTemplate {
        var r = ByteReader(data)
        var m = MenuTemplate()
        let version = try r.u16()
        let offset = try r.u16()
        if version == 1 {
            m.isEx = true
            r.pos = 4
            if offset >= 4 { m.helpID = try r.u32() }
            r.pos = 4 + Int(offset)
            m.items = try parseEx(&r, depth: 0)
        } else {
            r.pos = 4 + Int(offset)
            m.items = try parseStd(&r, depth: 0)
        }
        return m
    }

    static func parseStd(_ r: inout ByteReader, depth: Int) throws -> [MenuItem] {
        var items: [MenuItem] = []
        if depth > 32 { throw RHError("Menu nesting too deep") }
        while !r.atEnd {
            let flags = try r.u16()
            var item = MenuItem()
            item.flags = flags & ~UInt16(0x90)
            if flags & 0x10 != 0 {
                item.text = try r.wstringZ()
                item.children = try parseStd(&r, depth: depth + 1)
            } else {
                item.id = UInt32(try r.u16())
                item.text = try r.wstringZ()
            }
            items.append(item)
            if flags & 0x80 != 0 { break }
        }
        return items
    }

    static func parseEx(_ r: inout ByteReader, depth: Int) throws -> [MenuItem] {
        var items: [MenuItem] = []
        if depth > 32 { throw RHError("Menu nesting too deep") }
        while !r.atEnd {
            r.align(4)
            var item = MenuItem()
            item.type = try r.u32()
            item.state = try r.u32()
            item.id = try r.u32()
            let flags = try r.u16()
            item.text = try r.wstringZ()
            r.align(4)
            if flags & 0x01 != 0 {
                item.helpID = try r.u32()
                item.children = try parseEx(&r, depth: depth + 1)
            }
            items.append(item)
            if flags & 0x80 != 0 { break }
        }
        return items
    }

    public func build() -> [UInt8] {
        var w = ByteWriter()
        if isEx {
            w.u16(1); w.u16(4); w.u32(helpID)
            buildEx(&w, items)
        } else {
            w.u16(0); w.u16(0)
            buildStd(&w, items)
        }
        return w.data
    }

    func buildStd(_ w: inout ByteWriter, _ items: [MenuItem]) {
        for (i, it) in items.enumerated() {
            var f = it.flags & ~UInt16(0x90)
            if i == items.count - 1 { f |= 0x80 }
            if let ch = it.children {
                w.u16(f | 0x10)
                w.wstring(it.text)
                buildStd(&w, ch)
            } else {
                w.u16(f)
                w.u16(UInt16(truncatingIfNeeded: it.id))
                w.wstring(it.text)
            }
        }
    }

    func buildEx(_ w: inout ByteWriter, _ items: [MenuItem]) {
        for (i, it) in items.enumerated() {
            w.align(4)
            w.u32(it.type); w.u32(it.state); w.u32(it.id)
            var f: UInt16 = 0
            if it.children != nil { f |= 0x01 }
            if i == items.count - 1 { f |= 0x80 }
            w.u16(f)
            w.wstring(it.text)
            w.align(4)
            if let ch = it.children {
                w.u32(it.helpID)
                buildEx(&w, ch)
            }
        }
    }
}

// MARK: - Accelerators

public struct Accelerator: Equatable {
    public var flags: UInt16   // FVIRTKEY 1, FNOINVERT 2, FSHIFT 4, FCONTROL 8, FALT 0x10
    public var key: UInt16
    public var id: UInt16
    public init(flags: UInt16, key: UInt16, id: UInt16) { self.flags = flags; self.key = key; self.id = id }

    public static func parse(_ data: [UInt8]) -> [Accelerator] {
        var out: [Accelerator] = []
        var o = 0
        while o + 8 <= data.count {
            let f = ByteReader.u16(data, o)
            out.append(Accelerator(flags: f & 0x7F, key: ByteReader.u16(data, o + 2), id: ByteReader.u16(data, o + 4)))
            o += 8
            if f & 0x80 != 0 { break }
        }
        return out
    }

    public static func build(_ list: [Accelerator]) -> [UInt8] {
        var w = ByteWriter()
        for (i, a) in list.enumerated() {
            w.u16(a.flags | (i == list.count - 1 ? 0x80 : 0))
            w.u16(a.key); w.u16(a.id); w.u16(0)
        }
        return w.data
    }

    /// Text such as "Ctrl+Shift+O"
    public var shortcutText: String {
        var s = ""
        if flags & 0x08 != 0 { s += "Ctrl+" }
        if flags & 0x04 != 0 { s += "Shift+" }
        if flags & 0x10 != 0 { s += "Alt+" }
        if flags & 1 != 0 { s += VirtualKeys.displayName(Int(key)) }
        else if key < 32 { s = "Ctrl+" + String(UnicodeScalar(UInt8(key + 64))) }
        else { s += String(UnicodeScalar(UInt8(truncatingIfNeeded: key))) }
        return s
    }
}

// MARK: - String table

public enum StringTableBlock {
    /// Parses a string table block. Returns (stringID, text) for non-empty strings.
    public static func parse(_ data: [UInt8], blockID: UInt16) -> [(UInt16, String)] {
        var out: [(UInt16, String)] = []
        var r = ByteReader(data)
        let base = (Int(blockID) - 1) * 16
        for i in 0..<16 {
            guard let len = try? r.u16() else { break }
            if len == 0 { continue }
            var units: [UInt16] = []
            for _ in 0..<Int(len) { if let c = try? r.u16() { units.append(c) } }
            out.append((UInt16(truncatingIfNeeded: base + i), String(decoding: units, as: UTF16.self)))
        }
        return out
    }

    public static func build(_ strings: [Int: String]) -> [UInt8] {
        var w = ByteWriter()
        for i in 0..<16 {
            let s = strings[i] ?? ""
            let u = Array(s.utf16)
            w.u16(UInt16(u.count))
            for c in u { w.u16(c) }
        }
        return w.data
    }
}

// MARK: - Message table

public enum MessageTable {
    public static func parse(_ data: [UInt8], codePage: UInt32) -> [(UInt32, String)] {
        var out: [(UInt32, String)] = []
        let nBlocks = Int(ByteReader.u32(data, 0))
        guard nBlocks < 100_000 else { return out }
        for b in 0..<nBlocks {
            let bo = 4 + b * 12
            guard bo + 12 <= data.count else { break }
            let low = ByteReader.u32(data, bo), high = ByteReader.u32(data, bo + 4)
            var o = Int(ByteReader.u32(data, bo + 8))
            guard high >= low, high - low < 1_000_000 else { continue }
            for id in low...high {
                guard o + 4 <= data.count else { break }
                let len = Int(ByteReader.u16(data, o)), flags = ByteReader.u16(data, o + 2)
                guard len >= 4, o + len <= data.count else { break }
                let body = Array(data[(o + 4)..<(o + len)])
                var s: String
                if flags & 1 != 0 {
                    var units = stride(from: 0, to: body.count - 1, by: 2).map { UInt16(body[$0]) | UInt16(body[$0 + 1]) << 8 }
                    if let z = units.firstIndex(of: 0) { units = Array(units[..<z]) }
                    s = String(decoding: units, as: UTF16.self)
                } else if flags & 2 != 0 {
                    var bb = body; if let z = bb.firstIndex(of: 0) { bb = Array(bb[..<z]) }
                    s = String(decoding: bb, as: UTF8.self)
                } else {
                    var bb = body; if let z = bb.firstIndex(of: 0) { bb = Array(bb[..<z]) }
                    s = ansiDecode(bb, codePage: codePage)
                }
                out.append((id, s))
                o += len
            }
        }
        return out
    }

    public static func build(_ messages: [(UInt32, String)]) -> [UInt8] {
        let sorted = messages.sorted { $0.0 < $1.0 }
        // Group consecutive IDs into blocks
        var blocks: [[(UInt32, String)]] = []
        for m in sorted {
            if var last = blocks.last, let prev = last.last, prev.0 + 1 == m.0 {
                last.append(m); blocks[blocks.count - 1] = last
            } else if let last = blocks.last, let prev = last.last, prev.0 == m.0 {
                continue
            } else {
                blocks.append([m])
            }
        }
        var w = ByteWriter()
        w.u32(UInt32(blocks.count))
        var entryOffset = 4 + blocks.count * 12
        var entries = ByteWriter()
        for b in blocks {
            w.u32(b.first!.0); w.u32(b.last!.0); w.u32(UInt32(entryOffset + entries.count))
            for (_, s) in b {
                var t = ByteWriter()
                t.wstring(s)
                t.align(4)
                entries.u16(UInt16(4 + t.count)); entries.u16(1)
                entries.bytes(t.data)
            }
        }
        _ = entryOffset
        entryOffset = 0
        w.bytes(entries.data)
        return w.data
    }
}

// MARK: - Version info

public struct VersionNode: Equatable {
    public var key: String
    public var isText: Bool
    public var textValue: String?
    public var binaryValue: [UInt8]?
    public var children: [VersionNode] = []
    public init(key: String, isText: Bool = true, textValue: String? = nil, binaryValue: [UInt8]? = nil, children: [VersionNode] = []) {
        self.key = key; self.isText = isText; self.textValue = textValue; self.binaryValue = binaryValue; self.children = children
    }
}

public struct VersionInfo: Equatable {
    public var fileVersion: [UInt16] = [1, 0, 0, 0]
    public var productVersion: [UInt16] = [1, 0, 0, 0]
    public var fileFlagsMask: UInt32 = 0x3F
    public var fileFlags: UInt32 = 0
    public var fileOS: UInt32 = 0x40004
    public var fileType: UInt32 = 1
    public var fileSubtype: UInt32 = 0
    public var fileDateMS: UInt32 = 0
    public var fileDateLS: UInt32 = 0
    public var hasFixed = true
    public var children: [VersionNode] = []
    public init() {}

    public static func parse(_ data: [UInt8]) throws -> VersionInfo {
        var v = VersionInfo()
        var r = ByteReader(data)
        let total = Int(try r.u16())
        let valueLen = Int(try r.u16())
        _ = try r.u16() // type
        let key = try r.wstringZ()
        if key != "VS_VERSION_INFO" { throw RHError("Invalid version info resource") }
        r.align(4)
        if valueLen >= 52 {
            let start = r.pos
            let sig = try r.u32()
            if sig == 0xFEEF04BD {
                _ = try r.u32()
                let fvMS = try r.u32(), fvLS = try r.u32(), pvMS = try r.u32(), pvLS = try r.u32()
                v.fileVersion = [UInt16(fvMS >> 16), UInt16(fvMS & 0xFFFF), UInt16(fvLS >> 16), UInt16(fvLS & 0xFFFF)]
                v.productVersion = [UInt16(pvMS >> 16), UInt16(pvMS & 0xFFFF), UInt16(pvLS >> 16), UInt16(pvLS & 0xFFFF)]
                v.fileFlagsMask = try r.u32(); v.fileFlags = try r.u32(); v.fileOS = try r.u32()
                v.fileType = try r.u32(); v.fileSubtype = try r.u32(); v.fileDateMS = try r.u32(); v.fileDateLS = try r.u32()
            }
            r.pos = start + valueLen
        } else {
            v.hasFixed = valueLen != 0
            r.pos += valueLen
        }
        r.align(4)
        let end = min(total, data.count)
        while r.pos + 6 < end {
            let (node, next) = try parseNode(data, r.pos, end: end, depth: 0)
            v.children.append(node)
            if next <= r.pos { break }
            r.pos = alignUp(next, 4)
        }
        return v
    }

    static func parseNode(_ data: [UInt8], _ start: Int, end: Int, depth: Int, parentKey: String = "") throws -> (VersionNode, Int) {
        var r = ByteReader(data, pos: start)
        let len = Int(try r.u16())
        let valueLen = Int(try r.u16())
        let type = try r.u16()
        let key = try r.wstringZ()
        r.align(4)
        let nodeEnd = min(start + max(len, 6), end)
        var node = VersionNode(key: key, isText: type == 1)
        if depth > 8 { return (node, nodeEnd) }
        let isBlock = (depth == 0 && (key == "StringFileInfo" || key == "VarFileInfo")) || (depth == 1 && parentKey == "StringFileInfo")
        if !isBlock {
            if type == 1 || (valueLen > 0 && parentKey.count == 8 && depth == 2) {
                var units: [UInt16] = []
                var n = 0
                while r.pos + 2 <= nodeEnd && (valueLen == 0 ? false : true) {
                    let c = try r.u16()
                    n += 1
                    if c == 0 { break }
                    units.append(c)
                }
                node.textValue = String(decoding: units, as: UTF16.self)
                node.isText = true
            } else {
                let n = max(0, min(valueLen, nodeEnd - r.pos))
                node.binaryValue = try r.bytes(n)
            }
            return (node, nodeEnd)
        }
        if valueLen > 0 { r.pos += valueLen * (type == 1 ? 2 : 1); r.align(4) }
        var p = r.pos
        while p + 6 <= nodeEnd {
            let clen = Int(ByteReader.u16(data, p))
            if clen == 0 { p += 2; continue }
            let (c, n2) = try parseNode(data, p, end: nodeEnd, depth: depth + 1, parentKey: key)
            node.children.append(c)
            if n2 <= p { break }
            p = alignUp(n2, 4)
        }
        return (node, nodeEnd)
    }

    public func build() -> [UInt8] {
        var w = ByteWriter()
        w.u16(0) // length placeholder
        w.u16(hasFixed ? 52 : 0)
        w.u16(0)
        w.wstring("VS_VERSION_INFO")
        w.align(4)
        if hasFixed {
            w.u32(0xFEEF04BD); w.u32(0x10000)
            func v(_ a: [UInt16], _ i: Int) -> UInt32 { i < a.count ? UInt32(a[i]) : 0 }
            w.u32(v(fileVersion, 0) << 16 | v(fileVersion, 1)); w.u32(v(fileVersion, 2) << 16 | v(fileVersion, 3))
            w.u32(v(productVersion, 0) << 16 | v(productVersion, 1)); w.u32(v(productVersion, 2) << 16 | v(productVersion, 3))
            w.u32(fileFlagsMask); w.u32(fileFlags); w.u32(fileOS); w.u32(fileType); w.u32(fileSubtype)
            w.u32(fileDateMS); w.u32(fileDateLS)
        }
        for c in children {
            w.align(4)
            w.bytes(VersionInfo.buildNode(c))
        }
        w.patchU16(at: 0, UInt16(w.count))
        return w.data
    }

    static func buildNode(_ n: VersionNode) -> [UInt8] {
        var w = ByteWriter()
        w.u16(0)
        if let t = n.textValue {
            w.u16(UInt16(t.utf16.count + 1))
            w.u16(1)
        } else if let b = n.binaryValue {
            w.u16(UInt16(b.count))
            w.u16(0)
        } else {
            w.u16(0)
            w.u16(n.isText ? 1 : 0)
        }
        w.wstring(n.key)
        w.align(4)
        if let t = n.textValue { w.wstring(t) }
        else if let b = n.binaryValue { w.bytes(b) }
        for c in n.children {
            w.align(4)
            w.bytes(buildNode(c))
        }
        w.patchU16(at: 0, UInt16(w.count))
        return w.data
    }

    /// Convenience accessor for string values (first string table).
    public func stringValue(_ key: String) -> String? {
        for c in children where c.key == "StringFileInfo" {
            for t in c.children { for s in t.children where s.key == key { return s.textValue } }
        }
        return nil
    }

    public static func versionString(_ v: [UInt16]) -> String { v.map(String.init).joined(separator: ".") }
}

// MARK: - Icon / cursor groups

public struct GroupIconEntry: Equatable {
    public var width: Int
    public var height: Int
    public var colorCount: UInt8
    public var planes: UInt16
    public var bitCount: UInt16
    public var bytesInRes: UInt32
    public var id: UInt16
}

public enum GroupIconDir {
    public static func parse(_ data: [UInt8]) -> (isCursor: Bool, entries: [GroupIconEntry]) {
        guard data.count >= 6 else { return (false, []) }
        let type = ByteReader.u16(data, 2)
        let count = Int(ByteReader.u16(data, 4))
        var out: [GroupIconEntry] = []
        for i in 0..<count {
            let o = 6 + i * 14
            guard o + 14 <= data.count else { break }
            if type == 2 {
                out.append(GroupIconEntry(width: Int(ByteReader.u16(data, o)), height: Int(ByteReader.u16(data, o + 2)) / 2,
                                          colorCount: 0, planes: ByteReader.u16(data, o + 4), bitCount: ByteReader.u16(data, o + 6),
                                          bytesInRes: ByteReader.u32(data, o + 8), id: ByteReader.u16(data, o + 12)))
            } else {
                let w = Int(data[o]), h = Int(data[o + 1])
                out.append(GroupIconEntry(width: w == 0 ? 256 : w, height: h == 0 ? 256 : h, colorCount: data[o + 2],
                                          planes: ByteReader.u16(data, o + 4), bitCount: ByteReader.u16(data, o + 6),
                                          bytesInRes: ByteReader.u32(data, o + 8), id: ByteReader.u16(data, o + 12)))
            }
        }
        return (type == 2, out)
    }

    public static func memberIDs(_ data: [UInt8]) -> [UInt16] { parse(data).entries.map { $0.id } }

    public static func build(isCursor: Bool, entries: [GroupIconEntry]) -> [UInt8] {
        var w = ByteWriter()
        w.u16(0); w.u16(isCursor ? 2 : 1); w.u16(UInt16(entries.count))
        for e in entries {
            if isCursor {
                w.u16(UInt16(e.width)); w.u16(UInt16(e.height * 2))
            } else {
                w.u8(e.width >= 256 ? 0 : UInt8(e.width)); w.u8(e.height >= 256 ? 0 : UInt8(e.height))
                w.u8(e.colorCount); w.u8(0)
            }
            w.u16(e.planes); w.u16(e.bitCount); w.u32(e.bytesInRes); w.u16(e.id)
        }
        return w.data
    }
}

// MARK: - Toolbar (MFC)

public struct ToolbarResource: Equatable {
    public var width: UInt16 = 16
    public var height: UInt16 = 15
    public var items: [UInt16] = []

    public static func parse(_ d: [UInt8]) -> ToolbarResource? {
        guard d.count >= 8, ByteReader.u16(d, 0) == 1 else { return nil }
        var t = ToolbarResource()
        t.width = ByteReader.u16(d, 2); t.height = ByteReader.u16(d, 4)
        let n = Int(ByteReader.u16(d, 6))
        guard d.count >= 8 + n * 2 else { return nil }
        t.items = (0..<n).map { ByteReader.u16(d, 8 + $0 * 2) }
        return t
    }

    public func build() -> [UInt8] {
        var w = ByteWriter()
        w.u16(1); w.u16(width); w.u16(height); w.u16(UInt16(items.count))
        for i in items { w.u16(i) }
        return w.data
    }
}
