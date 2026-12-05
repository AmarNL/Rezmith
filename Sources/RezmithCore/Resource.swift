import Foundation

/// A resource identifier: either a 16-bit ordinal or a string name.
public enum ResID: Hashable, CustomStringConvertible, Comparable {
    case ordinal(UInt16)
    case name(String)

    public var description: String {
        switch self {
        case .ordinal(let n): return String(n)
        case .name(let s): return s
        }
    }

    public var ordinal: UInt16? { if case .ordinal(let n) = self { return n }; return nil }
    public var isOrdinal: Bool { ordinal != nil }

    /// PE ordering: names first (case-insensitive), then ordinals ascending.
    public static func < (a: ResID, b: ResID) -> Bool {
        switch (a, b) {
        case (.name(let x), .name(let y)):
            let ux = Array(x.uppercased().utf16), uy = Array(y.uppercased().utf16)
            return ux.lexicographicallyPrecedes(uy)
        case (.name, .ordinal): return true
        case (.ordinal, .name): return false
        case (.ordinal(let x), .ordinal(let y)): return x < y
        }
    }

    public func matches(_ other: ResID) -> Bool {
        switch (self, other) {
        case (.ordinal(let x), .ordinal(let y)): return x == y
        case (.name(let x), .name(let y)): return x.caseInsensitiveCompare(y) == .orderedSame
        default: return false
        }
    }

    /// Text used in scripts: ordinals as numbers; names bare if they are valid identifiers, otherwise quoted.
    public var scriptText: String {
        switch self {
        case .ordinal(let n): return String(n)
        case .name(let s):
            let ok = !s.isEmpty && s.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "_" }
                && !(s.first!.isNumber) && RCKeywords.resourceTypeKeyword(s) == nil
            return ok ? s : "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
    }

    /// Text used when building file names.
    public var fileSafe: String {
        let s = description
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|")
        return String(s.unicodeScalars.map { bad.contains($0) ? "_" : Character($0) })
    }
}

/// Well known resource types.
public enum RT {
    public static let cursor: UInt16 = 1
    public static let bitmap: UInt16 = 2
    public static let icon: UInt16 = 3
    public static let menu: UInt16 = 4
    public static let dialog: UInt16 = 5
    public static let string: UInt16 = 6
    public static let fontDir: UInt16 = 7
    public static let font: UInt16 = 8
    public static let accelerator: UInt16 = 9
    public static let rcdata: UInt16 = 10
    public static let messageTable: UInt16 = 11
    public static let groupCursor: UInt16 = 12
    public static let groupIcon: UInt16 = 14
    public static let version: UInt16 = 16
    public static let dlgInclude: UInt16 = 17
    public static let plugPlay: UInt16 = 19
    public static let vxd: UInt16 = 20
    public static let aniCursor: UInt16 = 21
    public static let aniIcon: UInt16 = 22
    public static let html: UInt16 = 23
    public static let manifest: UInt16 = 24
    public static let dlgInit: UInt16 = 240
    public static let toolbar: UInt16 = 241

    /// Display names shown in the resource tree.
    public static func displayName(_ t: ResID) -> String {
        guard case .ordinal(let n) = t else { return t.description }
        switch n {
        case cursor: return "Cursor"
        case bitmap: return "Bitmap"
        case icon: return "Icon"
        case menu: return "Menu"
        case dialog: return "Dialog"
        case string: return "String Table"
        case fontDir: return "Font Directory"
        case font: return "Font"
        case accelerator: return "Accelerators"
        case rcdata: return "RCData"
        case messageTable: return "Message Table"
        case groupCursor: return "Cursor Group"
        case groupIcon: return "Icon Group"
        case version: return "Version Info"
        case dlgInclude: return "DlgInclude"
        case plugPlay: return "Plug and Play"
        case vxd: return "VXD"
        case aniCursor: return "Animated Cursor"
        case aniIcon: return "Animated Icon"
        case html: return "HTML"
        case manifest: return "Manifest"
        case dlgInit: return "DlgInit"
        case toolbar: return "Toolbar"
        default: return String(n)
        }
    }

    /// Keyword used for the type in masks / scripts.
    public static func keyword(_ t: ResID) -> String {
        guard case .ordinal(let n) = t else { return t.scriptText }
        switch n {
        case cursor: return "CURSOR"
        case bitmap: return "BITMAP"
        case icon: return "ICON"
        case menu: return "MENU"
        case dialog: return "DIALOG"
        case string: return "STRINGTABLE"
        case fontDir: return "FONTDIR"
        case font: return "FONT"
        case accelerator: return "ACCELERATORS"
        case rcdata: return "RCDATA"
        case messageTable: return "MESSAGETABLE"
        case groupCursor: return "CURSORGROUP"
        case groupIcon: return "ICONGROUP"
        case version: return "VERSIONINFO"
        case dlgInclude: return "DLGINCLUDE"
        case plugPlay: return "PLUGPLAY"
        case vxd: return "VXD"
        case aniCursor: return "ANICURSOR"
        case aniIcon: return "ANIICON"
        case html: return "HTML"
        case manifest: return "MANIFEST"
        case dlgInit: return "DLGINIT"
        case toolbar: return "TOOLBAR"
        default: return String(n)
        }
    }
}

/// A single resource (one type/name/language combination).
public struct Resource: Equatable {
    public var type: ResID
    public var name: ResID
    public var lang: UInt16
    public var data: [UInt8]
    public var codePage: UInt32

    public init(type: ResID, name: ResID, lang: UInt16, data: [UInt8], codePage: UInt32 = 0) {
        self.type = type; self.name = name; self.lang = lang; self.data = data; self.codePage = codePage
    }

    public var key: ResourceKey { ResourceKey(type: type, name: name, lang: lang) }
    public var typeName: String { RT.displayName(type) }
    public var label: String { "\(RT.displayName(type)) : \(name) : \(lang)" }
}

public struct ResourceKey: Hashable, CustomStringConvertible {
    public var type: ResID
    public var name: ResID
    public var lang: UInt16
    public init(type: ResID, name: ResID, lang: UInt16) { self.type = type; self.name = name; self.lang = lang }
    public var description: String { "\(RT.keyword(type)),\(name),\(lang)" }

    func matches(_ k: ResourceKey) -> Bool { type.matches(k.type) && name.matches(k.name) && lang == k.lang }
}

/// A Type,Name,Language mask with optional components.
public struct ResourceMask: CustomStringConvertible {
    public var type: ResID?
    public var name: ResID?
    public var lang: UInt16?

    public init(type: ResID? = nil, name: ResID? = nil, lang: UInt16? = nil) {
        self.type = type; self.name = name; self.lang = lang
    }

    public static let all = ResourceMask()

    /// Parses "Type,Name,Language". Commas are mandatory but each element is optional.
    public static func parse(_ text: String) throws -> ResourceMask {
        var parts: [String] = []
        var cur = ""
        var inQuote = false
        for ch in text {
            if ch == "\"" { inQuote.toggle(); cur.append(ch); continue }
            if ch == "," && !inQuote { parts.append(cur); cur = ""; continue }
            cur.append(ch)
        }
        parts.append(cur)
        parts = parts.map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count < 3 {
            if parts.count == 1 && parts[0].isEmpty { return ResourceMask() }
            throw RHError("Invalid resource mask '\(text)' (expected Type,Name,Language)")
        }
        // A 4th empty part is tolerated (",,," means everything)
        if parts.count > 3 && parts[3...].contains(where: { !$0.isEmpty }) {
            throw RHError("Invalid resource mask '\(text)'")
        }
        var m = ResourceMask()
        if !parts[0].isEmpty { m.type = parseType(parts[0]) }
        if !parts[1].isEmpty { m.name = parseName(parts[1]) }
        if !parts[2].isEmpty {
            guard let l = parseInteger(parts[2]), l >= 0, l <= 0xFFFF else { throw RHError("Invalid language id '\(parts[2])' in mask") }
            m.lang = UInt16(l)
        }
        return m
    }

    public static func parseType(_ s: String) -> ResID {
        if s.hasPrefix("\"") && s.hasSuffix("\"") && s.count >= 2 { return .name(String(s.dropFirst().dropLast())) }
        if let n = parseInteger(s), n >= 0, n <= 0xFFFF { return .ordinal(UInt16(n)) }
        if let t = RCKeywords.resourceTypeKeyword(s) { return .ordinal(t) }
        if let v = RCConstants.value(s.uppercased()), s.uppercased().hasPrefix("RT_") { return .ordinal(UInt16(truncatingIfNeeded: v)) }
        return .name(s.uppercased())
    }

    public static func parseName(_ s: String) -> ResID {
        if s.hasPrefix("\"") && s.hasSuffix("\"") && s.count >= 2 { return .name(String(s.dropFirst().dropLast())) }
        if let n = parseInteger(s), n >= 0, n <= 0xFFFF { return .ordinal(UInt16(n)) }
        return .name(s)
    }

    public func matches(_ r: Resource) -> Bool {
        if let t = type, !t.matches(r.type) { return false }
        if let n = name, !n.matches(r.name) { return false }
        if let l = lang, l != r.lang { return false }
        return true
    }

    public var description: String {
        "\(type.map { RT.keyword($0) } ?? ""),\(name?.description ?? ""),\(lang.map { String($0) } ?? "")"
    }
}

public func parseInteger(_ s: String) -> Int? {
    var t = s.trimmingCharacters(in: .whitespaces)
    var neg = false
    if t.hasPrefix("-") { neg = true; t.removeFirst() }
    if t.hasSuffix("L") || t.hasSuffix("l") { t.removeLast() }
    if t.hasSuffix("U") || t.hasSuffix("u") { t.removeLast() }
    var v: Int?
    if t.lowercased().hasPrefix("0x") { v = Int(t.dropFirst(2), radix: 16) }
    else if t.count > 1 && t.hasPrefix("0") && t.allSatisfy({ $0.isNumber }) { v = Int(t.dropFirst(), radix: 8) }
    else { v = Int(t) }
    guard let r = v else { return nil }
    return neg ? -r : r
}

public enum AddMode { case add, addOverwrite, addSkip }

/// An ordered collection of resources (the in-memory content of a PE/RES/RC file).
public final class ResourceSet {
    public private(set) var items: [Resource] = []

    public init(_ items: [Resource] = []) {
        for r in items { _ = try? add(r, mode: .addOverwrite) }
    }

    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    public func copy() -> ResourceSet { let s = ResourceSet(); s.items = items; return s }

    public func index(of key: ResourceKey) -> Int? { items.firstIndex { $0.key.matches(key) } }
    public func get(_ key: ResourceKey) -> Resource? { index(of: key).map { items[$0] } }
    public func get(type: ResID, name: ResID, lang: UInt16? = nil) -> Resource? {
        items.first { $0.type.matches(type) && $0.name.matches(name) && (lang == nil || $0.lang == lang!) }
    }

    public func matching(_ m: ResourceMask) -> [Resource] { items.filter { m.matches($0) } }

    public var types: [ResID] {
        var seen: [ResID] = []
        for r in items where !seen.contains(where: { $0.matches(r.type) }) { seen.append(r.type) }
        return seen.sorted()
    }

    public func resources(ofType t: ResID) -> [Resource] { items.filter { $0.type.matches(t) } }

    private func sortItems() {
        items.sort { a, b in
            if !a.type.matches(b.type) { return a.type < b.type }
            if !a.name.matches(b.name) { return a.name < b.name }
            return a.lang < b.lang
        }
    }

    /// Adds a raw resource. Returns false if skipped.
    @discardableResult
    public func add(_ r: Resource, mode: AddMode) throws -> Bool {
        if let i = index(of: r.key) {
            switch mode {
            case .add: throw RHError("Resource \(RT.keyword(r.type)),\(r.name),\(r.lang) already exists")
            case .addSkip: return false
            case .addOverwrite: items[i] = r; return true
            }
        }
        items.append(r)
        sortItems()
        return true
    }

    public func replace(_ key: ResourceKey, with r: Resource) {
        if let i = index(of: key) { items.remove(at: i) }
        if let j = index(of: r.key) { items[j] = r } else { items.append(r) }
        sortItems()
    }

    public func setData(_ key: ResourceKey, _ data: [UInt8]) {
        if let i = index(of: key) { items[i].data = data }
    }

    @discardableResult
    public func remove(_ key: ResourceKey, includeGroupMembers: Bool = true) -> Int {
        guard let i = index(of: key) else { return 0 }
        let r = items.remove(at: i)
        var n = 1
        if includeGroupMembers { n += removeOrphanedGroupMembers(of: r) }
        return n
    }

    /// Removes all resources matching a mask (icon/cursor group members are removed with their groups).
    @discardableResult
    public func remove(matching m: ResourceMask) -> Int {
        let victims = matching(m)
        var n = 0
        for v in victims where index(of: v.key) != nil { n += remove(v.key) }
        return n
    }

    private func removeOrphanedGroupMembers(of r: Resource) -> Int {
        guard let t = r.type.ordinal, t == RT.groupIcon || t == RT.groupCursor else { return 0 }
        let memberType: UInt16 = t == RT.groupIcon ? RT.icon : RT.cursor
        let ids = GroupIconDir.memberIDs(r.data)
        var n = 0
        for id in ids {
            // Only remove if no other group still references this image.
            let stillUsed = items.contains { o in
                o.type == .ordinal(t) && GroupIconDir.memberIDs(o.data).contains(id) && o.lang == r.lang
            }
            if stillUsed { continue }
            let k = ResourceKey(type: .ordinal(memberType), name: .ordinal(id), lang: r.lang)
            if let i = index(of: k) { items.remove(at: i); n += 1 }
            else if let i = items.firstIndex(where: { $0.type == .ordinal(memberType) && $0.name == .ordinal(id) }),
                    !items.contains(where: { $0.type == .ordinal(t) && GroupIconDir.memberIDs($0.data).contains(id) }) {
                items.remove(at: i); n += 1
            }
        }
        return n
    }

    public func changeLanguage(of key: ResourceKey, to lang: UInt16) throws {
        guard let i = index(of: key) else { return }
        var r = items[i]
        if r.lang == lang { return }
        if index(of: ResourceKey(type: r.type, name: r.name, lang: lang)) != nil {
            throw RHError("A resource \(RT.keyword(r.type)),\(r.name),\(lang) already exists")
        }
        // Move group member images too.
        if let t = r.type.ordinal, t == RT.groupIcon || t == RT.groupCursor {
            let memberType: UInt16 = t == RT.groupIcon ? RT.icon : RT.cursor
            for id in GroupIconDir.memberIDs(r.data) {
                if let j = index(of: ResourceKey(type: .ordinal(memberType), name: .ordinal(id), lang: r.lang)),
                   index(of: ResourceKey(type: .ordinal(memberType), name: .ordinal(id), lang: lang)) == nil {
                    items[j].lang = lang
                }
            }
        }
        r.lang = lang
        items[i] = r
        sortItems()
    }

    public func changeAllLanguages(to lang: UInt16) {
        var seen = Set<ResourceKey>()
        var out: [Resource] = []
        for var r in items {
            r.lang = lang
            let k = ResourceKey(type: r.type, name: r.name.isOrdinal ? r.name : .name(r.name.description.uppercased()), lang: lang)
            if seen.contains(k) { continue }
            seen.insert(k)
            out.append(r)
        }
        items = out
        sortItems()
    }

    public func rename(_ key: ResourceKey, to newName: ResID) throws {
        guard let i = index(of: key) else { return }
        if index(of: ResourceKey(type: key.type, name: newName, lang: key.lang)) != nil {
            throw RHError("A resource named \(newName) already exists")
        }
        items[i].name = newName
        sortItems()
    }

    /// Next free ordinal ID for the given type (used for icon/cursor images).
    public func nextFreeID(type: UInt16, after start: UInt16 = 1) -> UInt16 {
        let used = Set(items.compactMap { $0.type == .ordinal(type) ? $0.name.ordinal : nil })
        var n = max(start, 1)
        while used.contains(n) { n += 1 }
        return n
    }
}
