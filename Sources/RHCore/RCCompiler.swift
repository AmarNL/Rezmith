import Foundation

public struct CompileResult {
    public var resources: ResourceSet
    /// Keys of the resources the script defined, in order (icon/cursor images excluded).
    public var defined: [ResourceKey]
    public var warnings: [String]
}

/// Resource script (*.rc) compiler.
public final class RCCompiler {
    public var includePaths: [URL] = []
    public var fileReader: (URL) throws -> String = { url in try RCCompiler.readTextFile(url) }
    public var binaryReader: (URL) throws -> [UInt8] = { url in [UInt8](try Data(contentsOf: url)) }

    public init() {}

    public static func readTextFile(_ url: URL) throws -> String {
        let d = [UInt8](try Data(contentsOf: url))
        return decodeText(d)
    }

    public static func decodeText(_ d: [UInt8]) -> String {
        if d.hasPrefix([0xEF, 0xBB, 0xBF]) { return String(decoding: d[3...], as: UTF8.self) }
        if d.hasPrefix([0xFF, 0xFE]) {
            let u = stride(from: 2, to: d.count - 1, by: 2).map { UInt16(d[$0]) | UInt16(d[$0 + 1]) << 8 }
            return String(decoding: u, as: UTF16.self)
        }
        if d.hasPrefix([0xFE, 0xFF]) {
            let u = stride(from: 2, to: d.count - 1, by: 2).map { UInt16(d[$0]) << 8 | UInt16(d[$0 + 1]) }
            return String(decoding: u, as: UTF16.self)
        }
        if d.count >= 4 && d[1] == 0 && d[3] == 0 && d[0] != 0 {
            let u = stride(from: 0, to: d.count - 1, by: 2).map { UInt16(d[$0]) | UInt16(d[$0 + 1]) << 8 }
            return String(decoding: u, as: UTF16.self)
        }
        if let s = String(bytes: d, encoding: .utf8) { return s }
        return ansiDecode(d)
    }

    public func compile(file url: URL, defaultLanguage: UInt16 = 0) throws -> CompileResult {
        let text: String
        do { text = try fileReader(url) } catch { throw RCError("Cannot read '\(url.path)'") }
        return try compile(text: text, fileName: url.path, directory: url.deletingLastPathComponent(), defaultLanguage: defaultLanguage)
    }

    public func compile(text: String, fileName: String = "", directory: URL? = nil, defaultLanguage: UInt16 = 0) throws -> CompileResult {
        let pre = RCPreprocessor(includePaths: includePaths, fileReader: fileReader)
        try pre.process(text: text, displayName: fileName, directory: directory)
        let p = RCParser(pre: pre, defaultLanguage: defaultLanguage, binaryReader: binaryReader)
        try p.parseAll()
        return CompileResult(resources: p.out, defined: p.defined, warnings: pre.warnings + p.warnings)
    }
}

final class RCParser {
    let pre: RCPreprocessor
    var toks: [Token]
    var pos = 0
    var lang: UInt16
    let out = ResourceSet()
    var defined: [ResourceKey] = []
    var warnings: [String] = []
    let binaryReader: (URL) throws -> [UInt8]

    init(pre: RCPreprocessor, defaultLanguage: UInt16, binaryReader: @escaping (URL) throws -> [UInt8]) {
        self.pre = pre
        self.toks = pre.tokens
        self.lang = defaultLanguage
        self.binaryReader = binaryReader
    }

    // MARK: Token helpers

    var cur: Token {
        if pos < toks.count { return toks[pos] }
        let last = toks.last
        return Token(kind: .eof, text: "", fileIndex: last?.fileIndex ?? 0, line: last?.line ?? 1, col: (last?.col ?? 0) + (last?.text.count ?? 0))
    }
    var next: Token { pos + 1 < toks.count ? toks[pos + 1] : Token(kind: .eof, text: "") }
    func err(_ m: String, _ t: Token? = nil) -> RCError { RCError(m, pre.loc(t ?? cur)) }
    func advance() { pos += 1 }
    func accept(_ p: String) -> Bool { if cur.isPunct(p) { advance(); return true }; return false }
    func expect(_ p: String) throws {
        guard cur.isPunct(p) else { throw err("'\(p)' expected" + (cur.kind == .eof ? " but end of script found" : " but found '\(cur.text)'")) }
        advance()
    }
    func skipComma() { _ = accept(",") }

    func expr() throws -> RCValue {
        var p = RCExprParser(tokens: toks, pre: pre)
        p.pos = pos
        let v = try p.parseExpression()
        pos = p.pos
        return v
    }

    func number() throws -> Int64 {
        let t = cur
        let v = try expr()
        if v.isString { throw err("Numeric value expected", t) }
        return v.number
    }

    func string() throws -> String {
        let t = cur
        let v = try expr()
        guard case .str(let s, _, _) = v else { throw err("String value expected", t) }
        return s
    }

    /// Style expression: terms separated by '|', each optionally preceded by NOT (which clears bits).
    func style(start: UInt32) throws -> UInt32 {
        var acc = Int64(start)
        repeat {
            if cur.isIdent("NOT") {
                advance()
                var p = RCExprParser(tokens: toks, pre: pre); p.pos = pos
                let v = try p.binary(3) // xor level and above
                pos = p.pos
                acc &= ~v.number
            } else {
                var p = RCExprParser(tokens: toks, pre: pre); p.pos = pos
                let v = try p.binary(3)
                pos = p.pos
                if v.isString { throw err("Numeric style expected") }
                acc |= v.number
            }
        } while accept("|")
        return UInt32(truncatingIfNeeded: acc)
    }

    func startsExpression(_ t: Token) -> Bool {
        switch t.kind {
        case .number, .string: return true
        case .punct: return ["(", "-", "~", "!", "+"].contains(t.text)
        case .ident: return t.isIdent("NOT") || RCConstants.value(t.text) != nil
        case .eof: return false
        }
    }

    // MARK: Top level

    func parseAll() throws {
        while cur.kind != .eof {
            let t = cur
            if t.isIdent("LANGUAGE") {
                advance()
                lang = try parseLanguageArgs()
                continue
            }
            if t.isIdent("STRINGTABLE") {
                advance()
                try parseStringTable()
                continue
            }
            if t.isIdent("VERSION") || t.isIdent("CHARACTERISTICS") {
                advance(); _ = try number(); continue
            }
            if t.isPunct("{") { throw err("Unexpected '{'") }
            try parseResource()
        }
    }

    func parseLanguageArgs() throws -> UInt16 {
        let p = try number()
        var s: Int64 = 0
        if accept(",") { s = try number() } else if startsExpression(cur) && cur.line == toks[pos - 1].line { s = try number() }
        return UInt16(truncatingIfNeeded: (s << 10) | (p & 0x3FF))
    }

    func parseName() throws -> ResID {
        let t = cur
        switch t.kind {
        case .number, .punct:
            let v = try expr()
            switch v {
            case .num(let n, _):
                guard n >= 0 && n <= 0xFFFF else { throw err("Resource ID out of range", t) }
                return .ordinal(UInt16(n))
            case .str(let s, _, _): return .name(s)
            }
        case .string:
            advance()
            return .name(t.text)
        case .ident:
            advance()
            return .name(t.text.uppercased())
        case .eof:
            throw err("Unexpected end of script")
        }
    }

    struct ResOptions { var lang: UInt16 }

    func parseOptions() throws -> ResOptions {
        var o = ResOptions(lang: lang)
        while cur.kind == .ident {
            let u = cur.text.uppercased()
            switch u {
            case "LANGUAGE": advance(); o.lang = try parseLanguageArgs()
            case "CHARACTERISTICS", "VERSION": advance(); _ = try number()
            case "PRELOAD", "LOADONCALL", "FIXED", "MOVEABLE", "DISCARDABLE", "PURE", "IMPURE", "SHARED", "NONSHARED": advance()
            default: return o
            }
        }
        return o
    }

    func add(_ r: Resource, defines: Bool = true) throws {
        if out.get(r.key) != nil {
            warnings.append("Duplicate resource \(RT.keyword(r.type)),\(r.name),\(r.lang) – the later definition was used")
        }
        try out.add(r, mode: .addOverwrite)
        if defines && !defined.contains(where: { $0 == r.key }) { defined.append(r.key) }
    }

    func parseResource() throws {
        let nameTok = cur
        let name = try parseName()
        let typeTok = cur
        guard typeTok.kind != .eof else { throw err("Resource type expected after '\(nameTok.text)'") }
        var typeID: ResID
        var keyword = ""
        if typeTok.kind == .ident {
            keyword = typeTok.text.uppercased()
            if let k = RCKeywords.resourceTypeKeyword(keyword) {
                typeID = .ordinal(k)
                if keyword == "ICONGROUP" || keyword == "GROUP_ICON" || keyword == "GROUPICON" { keyword = "ICON" }
                if keyword == "CURSORGROUP" || keyword == "GROUP_CURSOR" || keyword == "GROUPCURSOR" { keyword = "CURSOR" }
            } else if let v = RCConstants.value(keyword), keyword.hasPrefix("RT_") {
                typeID = .ordinal(UInt16(truncatingIfNeeded: v)); keyword = ""
            } else {
                typeID = .name(keyword)
                if ["DESIGNINFO", "TEXTINCLUDE"].contains(keyword) == false { keyword = "" }
            }
            advance()
        } else if typeTok.kind == .number || typeTok.isPunct("(") {
            let n = try number()
            typeID = .ordinal(UInt16(truncatingIfNeeded: n))
        } else if typeTok.kind == .string {
            advance()
            typeID = .name(typeTok.text)
        } else {
            throw err("Resource type expected", typeTok)
        }

        switch keyword {
        case "DIALOG", "DIALOGEX": try parseDialog(name: name, isEx: keyword == "DIALOGEX")
        case "MENU", "MENUEX": try parseMenu(name: name, isEx: keyword == "MENUEX")
        case "ACCELERATORS", "ACCELERATOR": try parseAccelerators(name: name)
        case "VERSIONINFO", "VERSION": try parseVersionInfo(name: name)
        case "TOOLBAR": try parseToolbar(name: name)
        case "MESSAGETABLE": try parseMessageTable(name: name)
        case "DESIGNINFO":
            _ = try parseOptions()
            try skipBlock()
        case "ICON", "CURSOR":
            let o = try parseOptions()
            let (url, ftok) = try parseFileName()
            let data = try readFile(url, ftok)
            if case .ordinal(let t) = typeID, t == RT.icon || t == RT.cursor || t == RT.groupIcon || t == RT.groupCursor {
                do {
                    let tmp = ResourceSet()
                    _ = try ImageUtil.addIconGroup(file: data, name: name, lang: o.lang, to: tmp, mode: .addOverwrite)
                    // Renumber images so they don't collide with earlier icons in this script
                    for g in tmp.items where g.type == .ordinal(RT.groupIcon) || g.type == .ordinal(RT.groupCursor) {
                        if let f = ImageUtil.iconFile(group: g, in: tmp) {
                            _ = try ImageUtil.addIconGroup(file: f, name: name, lang: o.lang, to: out, mode: .addOverwrite)
                            defined.append(g.key)
                        }
                    }
                } catch {
                    throw err("Invalid icon/cursor file: \(url.lastPathComponent)", ftok)
                }
            }
        case "BITMAP":
            let o = try parseOptions()
            let (url, ftok) = try parseFileName()
            let data = try readFile(url, ftok)
            let dib: [UInt8]
            do { dib = try ImageUtil.dib(fromBMPFile: data) } catch { throw err("Invalid bitmap file: \(url.lastPathComponent)", ftok) }
            try add(Resource(type: typeID, name: name, lang: o.lang, data: dib))
        default:
            // RCDATA, HTML, MANIFEST, FONT, DLGINIT, ANICURSOR, user-defined ...
            let o = try parseOptions()
            var data: [UInt8]
            if cur.isPunct("{") {
                data = try parseRawBlock()
            } else {
                if case .ordinal(let t) = typeID, t == RT.dlgInclude, cur.kind == .string {
                    let s = cur.text; advance()
                    data = Array(s.utf8) + [0]
                } else {
                    let (url, ftok) = try parseFileName()
                    data = try readFile(url, ftok)
                }
            }
            try add(Resource(type: typeID, name: name, lang: o.lang, data: data))
        }
    }

    func skipBlock() throws {
        try expect("{")
        var depth = 1
        while depth > 0 {
            if cur.kind == .eof { throw err("'}' expected") }
            if cur.isPunct("{") { depth += 1 }
            if cur.isPunct("}") { depth -= 1 }
            advance()
        }
    }

    // MARK: Files

    func parseFileName() throws -> (URL, Token) {
        let t = cur
        var name: String
        if t.kind == .string {
            name = t.text
            advance()
            while cur.kind == .string && cur.line == t.line { name += cur.text; advance() }
        } else if t.kind == .eof {
            throw err("Filename expected")
        } else {
            // unquoted file name: take the rest of the raw line
            guard t.lineID >= 0 && t.lineID < pre.rawLines.count else { throw err("Filename expected", t) }
            let raw = Array(pre.rawLines[t.lineID])
            var s = String(raw[min(t.col, raw.count)...])
            if let r = s.range(of: "//") { s = String(s[..<r.lowerBound]) }
            if let r = s.range(of: ";") { s = String(s[..<r.lowerBound]) }
            name = s.trimmingCharacters(in: .whitespaces)
            while pos < toks.count && toks[pos].lineID == t.lineID { advance() }
        }
        guard !name.isEmpty else { throw err("Filename expected", t) }
        guard let url = pre.resolveResourceFile(name, from: t) else { throw err("Cannot find file '\(name)'", t) }
        return (url, t)
    }

    func readFile(_ url: URL, _ t: Token) throws -> [UInt8] {
        do { return try binaryReader(url) } catch { throw err("Cannot read file '\(url.lastPathComponent)'", t) }
    }

    // MARK: Raw data

    func encodeNarrow(_ s: String, codePage: UInt32) -> [UInt8] {
        var out: [UInt8] = []
        for u in s.unicodeScalars {
            if u.value <= 0xFF { out.append(UInt8(u.value)) }
            else if codePage == 65001 { out += Array(String(u).utf8) }
            else { out += ansiEncode(String(u), codePage: codePage) }
        }
        return out
    }

    func parseRawBlock() throws -> [UInt8] {
        try expect("{")
        var w = ByteWriter()
        while !cur.isPunct("}") {
            if cur.kind == .eof { throw err("'}' expected") }
            if accept(",") { continue }
            let t = cur
            let v = try expr()
            switch v {
            case .num(let n, let long):
                if long { w.u32(UInt32(truncatingIfNeeded: n)) } else { w.u16(UInt16(truncatingIfNeeded: n)) }
            case .str(let s, let wide, let cp):
                if wide || t.isWide { w.wstring(s, terminate: false) } else { w.bytes(encodeNarrow(s, codePage: cp)) }
            }
        }
        advance()
        return w.data
    }

    // MARK: String tables

    func parseStringTable() throws {
        let o = try parseOptions()
        try expect("{")
        var entries: [(Int, String)] = []
        while !cur.isPunct("}") {
            if cur.kind == .eof { throw err("'}' expected") }
            let idTok = cur
            let id = try number()
            guard id >= 0 && id <= 0xFFFF else { throw err("String ID out of range", idTok) }
            skipComma()
            let s = try string()
            entries.append((Int(id), s))
        }
        advance()
        var blocks: [Int: [Int: String]] = [:]
        for (id, s) in entries { blocks[id >> 4 + 1, default: [:]][id & 15] = s }
        for (b, strs) in blocks.sorted(by: { $0.key < $1.key }) {
            let key = ResourceKey(type: .ordinal(RT.string), name: .ordinal(UInt16(b)), lang: o.lang)
            var merged = strs
            if let existing = out.get(key) {
                for (id, s) in StringTableBlock.parse(existing.data, blockID: UInt16(b)) where merged[Int(id) & 15] == nil {
                    merged[Int(id) & 15] = s
                }
            }
            try out.add(Resource(type: .ordinal(RT.string), name: .ordinal(UInt16(b)), lang: o.lang,
                                 data: StringTableBlock.build(merged)), mode: .addOverwrite)
            if !defined.contains(key) { defined.append(key) }
        }
    }

    // MARK: Message tables

    func parseMessageTable(name: ResID) throws {
        let o = try parseOptions()
        if cur.isPunct("{") {
            advance()
            var msgs: [(UInt32, String)] = []
            while !cur.isPunct("}") {
                if cur.kind == .eof { throw err("'}' expected") }
                let id = try number()
                skipComma()
                let s = try string()
                msgs.append((UInt32(truncatingIfNeeded: id), s))
                skipComma()
            }
            advance()
            try add(Resource(type: .ordinal(RT.messageTable), name: name, lang: o.lang, data: MessageTable.build(msgs)))
        } else {
            let (url, t) = try parseFileName()
            try add(Resource(type: .ordinal(RT.messageTable), name: name, lang: o.lang, data: try readFile(url, t)))
        }
    }

    // MARK: Accelerators

    func parseAccelerators(name: ResID) throws {
        let o = try parseOptions()
        try expect("{")
        var list: [Accelerator] = []
        while !cur.isPunct("}") {
            if cur.kind == .eof { throw err("'}' expected") }
            let evTok = cur
            var key: Int64 = 0
            var keyString: String? = nil
            if evTok.kind == .string { keyString = evTok.text; advance() }
            else { key = try number() }
            skipComma()
            let id = try number()
            var flags: UInt16 = 0
            let opts: [String: UInt16] = ["VIRTKEY": 1, "ASCII": 0, "NOINVERT": 2, "SHIFT": 4, "CONTROL": 8, "ALT": 0x10]
            while true {
                if cur.isPunct(",") {
                    advance()
                    guard cur.kind == .ident, let f = opts[cur.text.uppercased()] else { throw err("Invalid accelerator option '\(cur.text)'") }
                    flags |= f; advance()
                } else if cur.kind == .ident, cur.line == evTok.line, let f = opts[cur.text.uppercased()] {
                    flags |= f; advance()
                } else { break }
            }
            if let s = keyString {
                let scalars = Array(s.unicodeScalars)
                if scalars.count == 2 && scalars[0] == "^" {
                    let c = Character(scalars[1]).uppercased().unicodeScalars.first!.value
                    key = Int64(c) - 64
                    flags &= ~1
                } else if let f = scalars.first {
                    if flags & 1 != 0 { key = Int64(Character(f).uppercased().unicodeScalars.first!.value) }
                    else { key = Int64(f.value) }
                } else { throw err("Invalid accelerator key", evTok) }
            }
            list.append(Accelerator(flags: flags, key: UInt16(truncatingIfNeeded: key), id: UInt16(truncatingIfNeeded: id)))
        }
        advance()
        try add(Resource(type: .ordinal(RT.accelerator), name: name, lang: o.lang, data: Accelerator.build(list)))
    }

    // MARK: Toolbar

    func parseToolbar(name: ResID) throws {
        var tb = ToolbarResource()
        tb.width = UInt16(truncatingIfNeeded: try number())
        skipComma()
        tb.height = UInt16(truncatingIfNeeded: try number())
        let o = try parseOptions()
        try expect("{")
        while !cur.isPunct("}") {
            if cur.kind == .eof { throw err("'}' expected") }
            if cur.isIdent("SEPARATOR") { advance(); tb.items.append(0) }
            else if cur.isIdent("BUTTON") { advance(); tb.items.append(UInt16(truncatingIfNeeded: try number())) }
            else { throw err("BUTTON or SEPARATOR expected") }
        }
        advance()
        try add(Resource(type: .ordinal(RT.toolbar), name: name, lang: o.lang, data: tb.build()))
    }

    // MARK: Menus

    func parseMenu(name: ResID, isEx: Bool) throws {
        let o = try parseOptions()
        var m = MenuTemplate()
        m.isEx = isEx
        m.items = try parseMenuItems(isEx: isEx, depth: 0)
        try add(Resource(type: .ordinal(RT.menu), name: name, lang: o.lang, data: m.build()))
    }

    static let menuOptionFlags: [String: UInt16] = [
        "CHECKED": 0x8, "GRAYED": 0x1, "INACTIVE": 0x2, "HELP": 0x4000, "MENUBARBREAK": 0x20, "MENUBREAK": 0x40,
        "BITMAP": 0x4, "OWNERDRAW": 0x100, "RADIOCHECK": 0x200, "SEPARATOR": 0x800,
    ]

    func parseMenuItems(isEx: Bool, depth: Int) throws -> [MenuItem] {
        if depth > 32 { throw err("Menu nesting too deep") }
        try expect("{")
        var items: [MenuItem] = []
        while !cur.isPunct("}") {
            if cur.kind == .eof { throw err("'}' expected") }
            let t = cur
            if t.isIdent("MENUITEM") {
                advance()
                var it = MenuItem()
                if cur.isIdent("SEPARATOR") {
                    advance()
                    if isEx { it.type = 0x800 } else { it.flags = 0x800 }
                    items.append(it)
                    continue
                }
                it.text = try string()
                if isEx {
                    if accept(",") {
                        if !cur.isPunct(",") { it.id = UInt32(truncatingIfNeeded: try number()) }
                        if accept(",") {
                            if !cur.isPunct(",") { it.type = UInt32(truncatingIfNeeded: try number()) }
                            if accept(",") { it.state = UInt32(truncatingIfNeeded: try number()) }
                        }
                    }
                } else {
                    skipComma()
                    it.id = UInt32(truncatingIfNeeded: try number())
                    it.flags = try menuOptions()
                }
                items.append(it)
            } else if t.isIdent("POPUP") {
                advance()
                var it = MenuItem()
                it.text = try string()
                if isEx {
                    if accept(",") {
                        if !cur.isPunct(",") && !cur.isPunct("{") { it.id = UInt32(truncatingIfNeeded: try number()) }
                        if accept(",") {
                            if !cur.isPunct(",") { it.type = UInt32(truncatingIfNeeded: try number()) }
                            if accept(",") {
                                if !cur.isPunct(",") { it.state = UInt32(truncatingIfNeeded: try number()) }
                                if accept(",") { it.helpID = UInt32(truncatingIfNeeded: try number()) }
                            }
                        }
                    }
                } else {
                    it.flags = try menuOptions()
                }
                it.children = try parseMenuItems(isEx: isEx, depth: depth + 1)
                items.append(it)
            } else {
                throw err("MENUITEM or POPUP expected but found '\(t.text)'")
            }
        }
        advance()
        return items
    }

    func menuOptions() throws -> UInt16 {
        var f: UInt16 = 0
        while true {
            if accept(",") { continue }
            if cur.kind == .ident, let v = RCParser.menuOptionFlags[cur.text.uppercased()] { f |= v; advance(); continue }
            if cur.kind == .number { f |= UInt16(truncatingIfNeeded: cur.num); advance(); continue }
            break
        }
        return f
    }

    // MARK: Dialogs

    func parseDialog(name: ResID, isEx: Bool) throws {
        var d = DialogTemplate()
        d.isEx = isEx
        d.x = Int16(truncatingIfNeeded: try number()); skipComma()
        d.y = Int16(truncatingIfNeeded: try number()); skipComma()
        d.cx = Int16(truncatingIfNeeded: try number()); skipComma()
        d.cy = Int16(truncatingIfNeeded: try number())
        if isEx && accept(",") { d.helpID = UInt32(truncatingIfNeeded: try number()) }
        var resLang = lang
        var styleGiven = false
        var style: UInt32 = 0x8088_0000 // WS_POPUP | WS_BORDER | WS_SYSMENU
        var hasCaption = false
        var hasFont = false
        d.typeface = ""
        d.pointSize = 0
        optionLoop: while cur.kind == .ident {
            switch cur.text.uppercased() {
            case "STYLE":
                advance()
                style = try self.style(start: 0)
                styleGiven = true
            case "EXSTYLE":
                advance()
                d.exStyle = try self.style(start: 0)
            case "CAPTION":
                advance()
                d.caption = try string()
                hasCaption = true
            case "MENU":
                advance()
                d.menu = try parseName()
            case "CLASS":
                advance()
                if cur.kind == .string { d.windowClass = .name(cur.text); advance() }
                else { d.windowClass = .ordinal(UInt16(truncatingIfNeeded: try number())) }
            case "FONT":
                advance()
                d.pointSize = UInt16(truncatingIfNeeded: try number())
                skipComma()
                d.typeface = try string()
                if isEx && accept(",") {
                    d.weight = UInt16(truncatingIfNeeded: try number())
                    if accept(",") {
                        d.italic = UInt8(truncatingIfNeeded: try number())
                        if accept(",") { d.charset = UInt8(truncatingIfNeeded: try number()) }
                    }
                }
                hasFont = true
            case "LANGUAGE":
                advance()
                resLang = try parseLanguageArgs()
            case "CHARACTERISTICS", "VERSION":
                advance(); _ = try number()
            case "PRELOAD", "LOADONCALL", "FIXED", "MOVEABLE", "DISCARDABLE", "PURE", "IMPURE":
                advance()
            default:
                break optionLoop
            }
        }
        if hasCaption && !styleGiven { style |= 0x00C0_0000 }
        if hasFont { style |= 0x40 } else { style &= ~UInt32(0x40) }
        d.style = style
        try expect("{")
        while !cur.isPunct("}") {
            if cur.kind == .eof { throw err("'}' expected") }
            d.controls.append(try parseControl(isEx: isEx))
        }
        advance()
        try add(Resource(type: .ordinal(RT.dialog), name: name, lang: resLang, data: d.build()))
    }

    struct ControlDef { var cls: String; var style: UInt32; var hasText: Bool }
    static let controlDefs: [String: ControlDef] = [
        "LTEXT": ControlDef(cls: "STATIC", style: 0x0002_0000, hasText: true),
        "RTEXT": ControlDef(cls: "STATIC", style: 0x0002_0002, hasText: true),
        "CTEXT": ControlDef(cls: "STATIC", style: 0x0002_0001, hasText: true),
        "PUSHBUTTON": ControlDef(cls: "BUTTON", style: 0x0001_0000, hasText: true),
        "DEFPUSHBUTTON": ControlDef(cls: "BUTTON", style: 0x0001_0001, hasText: true),
        "PUSHBOX": ControlDef(cls: "BUTTON", style: 0x0001_000A, hasText: true),
        "CHECKBOX": ControlDef(cls: "BUTTON", style: 0x0001_0002, hasText: true),
        "AUTOCHECKBOX": ControlDef(cls: "BUTTON", style: 0x0001_0003, hasText: true),
        "STATE3": ControlDef(cls: "BUTTON", style: 0x0001_0005, hasText: true),
        "AUTO3STATE": ControlDef(cls: "BUTTON", style: 0x0001_0006, hasText: true),
        "RADIOBUTTON": ControlDef(cls: "BUTTON", style: 0x0000_0004, hasText: true),
        "AUTORADIOBUTTON": ControlDef(cls: "BUTTON", style: 0x0000_0009, hasText: true),
        "GROUPBOX": ControlDef(cls: "BUTTON", style: 0x0000_0007, hasText: true),
        "EDITTEXT": ControlDef(cls: "EDIT", style: 0x0081_0000, hasText: false),
        "COMBOBOX": ControlDef(cls: "COMBOBOX", style: 0x0001_0001, hasText: false),
        "LISTBOX": ControlDef(cls: "LISTBOX", style: 0x0080_0001, hasText: false),
        "SCROLLBAR": ControlDef(cls: "SCROLLBAR", style: 0x0000_0000, hasText: false),
        "ICON": ControlDef(cls: "STATIC", style: 0x0000_0003, hasText: true),
    ]

    func parseControlText() throws -> ResID? {
        let t = cur
        let v = try expr()
        switch v {
        case .num(let n, _):
            return .ordinal(UInt16(truncatingIfNeeded: n))
        case .str(let s, _, _):
            _ = t
            return .name(s)
        }
    }

    func parseControl(isEx: Bool) throws -> DialogControl {
        let t = cur
        guard t.kind == .ident else { throw err("Control statement expected but found '\(t.text)'") }
        let kw = t.text.uppercased()
        advance()
        var c = DialogControl()
        let base: UInt32 = 0x5000_0000 // WS_CHILD | WS_VISIBLE
        if kw == "CONTROL" {
            c.title = try parseControlText()
            skipComma()
            c.id = Int32(truncatingIfNeeded: try number())
            skipComma()
            let ct = cur
            if ct.kind == .string { c.windowClass = DialogControl.classID(ct.text); advance() }
            else if ct.kind == .ident { c.windowClass = DialogControl.classID(ct.text); advance() }
            else { c.windowClass = .ordinal(UInt16(truncatingIfNeeded: try number())) }
            skipComma()
            c.style = try style(start: base)
            skipComma()
            c.x = Int16(truncatingIfNeeded: try number()); skipComma()
            c.y = Int16(truncatingIfNeeded: try number()); skipComma()
            c.cx = Int16(truncatingIfNeeded: try number()); skipComma()
            c.cy = Int16(truncatingIfNeeded: try number())
            if accept(",") {
                c.exStyle = try style(start: 0)
                if isEx && accept(",") { c.helpID = UInt32(truncatingIfNeeded: try number()) }
            }
        } else if let def = RCParser.controlDefs[kw] {
            c.windowClass = DialogControl.classID(def.cls)
            if def.hasText {
                c.title = try parseControlText()
                skipComma()
            } else {
                c.title = .name("")
            }
            c.id = Int32(truncatingIfNeeded: try number()); skipComma()
            c.x = Int16(truncatingIfNeeded: try number()); skipComma()
            c.y = Int16(truncatingIfNeeded: try number())
            var st = base | def.style
            if kw == "ICON" {
                if accept(",") {
                    c.cx = Int16(truncatingIfNeeded: try number()); skipComma()
                    c.cy = Int16(truncatingIfNeeded: try number())
                    if accept(",") { st = try style(start: st) }
                    if accept(",") { c.exStyle = try style(start: 0) }
                }
            } else {
                skipComma()
                c.cx = Int16(truncatingIfNeeded: try number()); skipComma()
                c.cy = Int16(truncatingIfNeeded: try number())
                if accept(",") {
                    st = try style(start: st)
                    if accept(",") {
                        c.exStyle = try style(start: 0)
                        if isEx && accept(",") { c.helpID = UInt32(truncatingIfNeeded: try number()) }
                    }
                }
            }
            c.style = st
        } else {
            throw err("Unknown control type '\(t.text)'", t)
        }
        if cur.isPunct("{") {
            c.extra = try parseRawBlock()
        }
        return c
    }

    // MARK: Version info

    func parseVersionInfo(name: ResID) throws {
        var v = VersionInfo()
        var resLang = lang
        func four() throws -> [UInt16] {
            var a: [UInt16] = []
            a.append(UInt16(truncatingIfNeeded: try number()))
            while accept(",") { a.append(UInt16(truncatingIfNeeded: try number())) }
            while a.count < 4 { a.append(0) }
            return Array(a.prefix(4))
        }
        loop: while cur.kind == .ident {
            switch cur.text.uppercased() {
            case "FILEVERSION": advance(); v.fileVersion = try four()
            case "PRODUCTVERSION": advance(); v.productVersion = try four()
            case "FILEFLAGSMASK": advance(); v.fileFlagsMask = UInt32(truncatingIfNeeded: try number())
            case "FILEFLAGS": advance(); v.fileFlags = UInt32(truncatingIfNeeded: try number())
            case "FILEOS": advance(); v.fileOS = UInt32(truncatingIfNeeded: try number())
            case "FILETYPE": advance(); v.fileType = UInt32(truncatingIfNeeded: try number())
            case "FILESUBTYPE": advance(); v.fileSubtype = UInt32(truncatingIfNeeded: try number())
            case "LANGUAGE": advance(); resLang = try parseLanguageArgs()
            case "CHARACTERISTICS", "VERSION": advance(); _ = try number()
            default: break loop
            }
        }
        v.children = try parseVersionBlock(depth: 0)
        try add(Resource(type: .ordinal(RT.version), name: name, lang: resLang, data: v.build()))
    }

    func parseVersionBlock(depth: Int) throws -> [VersionNode] {
        if depth > 8 { throw err("VERSIONINFO nesting too deep") }
        try expect("{")
        var nodes: [VersionNode] = []
        while !cur.isPunct("}") {
            if cur.kind == .eof { throw err("'}' expected") }
            if cur.isIdent("BLOCK") {
                advance()
                let key = try string()
                let ch = try parseVersionBlock(depth: depth + 1)
                nodes.append(VersionNode(key: key, isText: true, children: ch))
            } else if cur.isIdent("VALUE") {
                advance()
                let key = try string()
                skipComma()
                var parts: [RCValue] = []
                while !cur.isPunct("}") && !cur.isIdent("VALUE") && !cur.isIdent("BLOCK") && cur.kind != .eof {
                    if accept(",") { continue }
                    parts.append(try expr())
                }
                if parts.contains(where: { $0.isString }) || parts.isEmpty {
                    let text = parts.map { $0.asText }.joined()
                    nodes.append(VersionNode(key: key, isText: true, textValue: text))
                } else {
                    var w = ByteWriter()
                    for p in parts {
                        if case .num(let n, let long) = p {
                            if long { w.u32(UInt32(truncatingIfNeeded: n)) } else { w.u16(UInt16(truncatingIfNeeded: n)) }
                        }
                    }
                    nodes.append(VersionNode(key: key, isText: false, binaryValue: w.data))
                }
            } else {
                throw err("BLOCK or VALUE expected but found '\(cur.text)'")
            }
        }
        advance()
        return nodes
    }
}

extension RCCompiler {
    /// Evaluates a style expression such as "WS_CHILD | WS_VISIBLE | NOT WS_TABSTOP".
    public static func evaluateStyle(_ text: String, start: UInt32 = 0) throws -> UInt32 {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return start }
        let pre = RCPreprocessor(includePaths: [], fileReader: { _ in "" })
        try pre.process(text: t, displayName: "", directory: nil)
        let p = RCParser(pre: pre, defaultLanguage: 0, binaryReader: { _ in [] })
        let v = try p.style(start: start)
        if p.cur.kind != .eof { throw RCError("Unexpected '\(p.cur.text)' in expression") }
        return v
    }

    /// Evaluates a numeric expression (constants and arithmetic allowed).
    public static func evaluateNumber(_ text: String) throws -> Int64 {
        let pre = RCPreprocessor(includePaths: [], fileReader: { _ in "" })
        try pre.process(text: text, displayName: "", directory: nil)
        let p = RCParser(pre: pre, defaultLanguage: 0, binaryReader: { _ in [] })
        let v = try p.number()
        if p.cur.kind != .eof { throw RCError("Unexpected '\(p.cur.text)' in expression") }
        return v
    }
}
