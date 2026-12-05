import Foundation

public struct RHError: Error, CustomStringConvertible, LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
    public var errorDescription: String? { message }
}

/// Little-endian reader over a byte array.
public struct ByteReader {
    public let data: [UInt8]
    public var pos: Int

    public init(_ data: [UInt8], pos: Int = 0) {
        self.data = data
        self.pos = pos
    }

    public var remaining: Int { data.count - pos }
    public var atEnd: Bool { pos >= data.count }

    @inline(__always) func need(_ n: Int) throws {
        if n < 0 || pos < 0 || pos + n > data.count { throw RHError("Unexpected end of data (offset \(pos), need \(n) bytes)") }
    }

    public mutating func u8() throws -> UInt8 { try need(1); defer { pos += 1 }; return data[pos] }
    public mutating func u16() throws -> UInt16 {
        try need(2); defer { pos += 2 }
        return UInt16(data[pos]) | UInt16(data[pos + 1]) << 8
    }
    public mutating func u32() throws -> UInt32 {
        try need(4); defer { pos += 4 }
        return UInt32(data[pos]) | UInt32(data[pos + 1]) << 8 | UInt32(data[pos + 2]) << 16 | UInt32(data[pos + 3]) << 24
    }
    public mutating func u64() throws -> UInt64 {
        let lo = UInt64(try u32()); let hi = UInt64(try u32())
        return lo | hi << 32
    }
    public mutating func i8() throws -> Int8 { Int8(bitPattern: try u8()) }
    public mutating func i16() throws -> Int16 { Int16(bitPattern: try u16()) }
    public mutating func i32() throws -> Int32 { Int32(bitPattern: try u32()) }
    public mutating func i64() throws -> Int64 { Int64(bitPattern: try u64()) }

    public mutating func bytes(_ n: Int) throws -> [UInt8] {
        try need(n); defer { pos += n }
        return Array(data[pos..<pos + n])
    }
    public mutating func skip(_ n: Int) throws { try need(n); pos += n }
    public mutating func align(_ a: Int) { let r = pos % a; if r != 0 { pos += a - r } }

    /// Null terminated UTF-16LE string.
    public mutating func wstringZ() throws -> String {
        var units: [UInt16] = []
        while true {
            let c = try u16()
            if c == 0 { break }
            units.append(c)
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// sz_Or_Ord field used in dialog/menu templates and .res headers.
    public mutating func szOrOrd() throws -> ResID? {
        let first = try u16()
        if first == 0xFFFF { return .ordinal(try u16()) }
        if first == 0 { return nil }
        var units: [UInt16] = [first]
        while true {
            let c = try u16()
            if c == 0 { break }
            units.append(c)
        }
        return .name(String(decoding: units, as: UTF16.self))
    }

    public static func u16(_ d: [UInt8], _ o: Int) -> UInt16 {
        guard o >= 0, o + 2 <= d.count else { return 0 }
        return UInt16(d[o]) | UInt16(d[o + 1]) << 8
    }
    public static func u32(_ d: [UInt8], _ o: Int) -> UInt32 {
        guard o >= 0, o + 4 <= d.count else { return 0 }
        return UInt32(d[o]) | UInt32(d[o + 1]) << 8 | UInt32(d[o + 2]) << 16 | UInt32(d[o + 3]) << 24
    }
}

/// Little-endian writer.
public struct ByteWriter {
    public var data: [UInt8] = []
    public init() {}
    public var count: Int { data.count }

    public mutating func u8(_ v: UInt8) { data.append(v) }
    public mutating func u16(_ v: UInt16) { data.append(UInt8(v & 0xFF)); data.append(UInt8(v >> 8)) }
    public mutating func u32(_ v: UInt32) {
        data.append(UInt8(v & 0xFF)); data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8((v >> 16) & 0xFF)); data.append(UInt8(v >> 24))
    }
    public mutating func u64(_ v: UInt64) { u32(UInt32(v & 0xFFFF_FFFF)); u32(UInt32(v >> 32)) }
    public mutating func i16(_ v: Int) { u16(UInt16(truncatingIfNeeded: v)) }
    public mutating func i32(_ v: Int) { u32(UInt32(truncatingIfNeeded: v)) }
    public mutating func bytes(_ b: [UInt8]) { data.append(contentsOf: b) }
    public mutating func zeros(_ n: Int) { if n > 0 { data.append(contentsOf: [UInt8](repeating: 0, count: n)) } }
    public mutating func align(_ a: Int) { let r = data.count % a; if r != 0 { zeros(a - r) } }

    public mutating func wstring(_ s: String, terminate: Bool = true) {
        for u in s.utf16 { u16(u) }
        if terminate { u16(0) }
    }
    public mutating func szOrOrd(_ id: ResID?) {
        switch id {
        case nil: u16(0)
        case .ordinal(let n)?: u16(0xFFFF); u16(n)
        case .name(let s)?: wstring(s)
        }
    }
    public mutating func patchU16(at o: Int, _ v: UInt16) { data[o] = UInt8(v & 0xFF); data[o + 1] = UInt8(v >> 8) }
    public mutating func patchU32(at o: Int, _ v: UInt32) {
        data[o] = UInt8(v & 0xFF); data[o + 1] = UInt8((v >> 8) & 0xFF)
        data[o + 2] = UInt8((v >> 16) & 0xFF); data[o + 3] = UInt8(v >> 24)
    }
}

extension Array where Element == UInt8 {
    public func hasPrefix(_ p: [UInt8]) -> Bool {
        count >= p.count && Array(self[0..<p.count]) == p
    }
    public func hasPrefix(_ s: String) -> Bool { hasPrefix(Array(s.utf8)) }
}

public func alignUp(_ v: Int, _ a: Int) -> Int { a <= 1 ? v : (v + a - 1) / a * a }

public func hex(_ v: UInt32, digits: Int = 0) -> String {
    let s = String(v, radix: 16, uppercase: true)
    return "0x" + String(repeating: "0", count: max(0, digits - s.count)) + s
}

// MARK: - Text encodings

public enum TextEncodingKind: String, CaseIterable, Codable {
    case utf8 = "UTF-8"
    case utf8BOM = "UTF-8 (with BOM)"
    case utf16 = "Unicode (UTF-16LE)"
    case utf16BOM = "Unicode (UTF-16LE with BOM)"
    case ansi = "ANSI"

    public func encode(_ s: String, codePage: UInt32 = 1252) -> [UInt8] {
        switch self {
        case .utf8: return Array(s.utf8)
        case .utf8BOM: return [0xEF, 0xBB, 0xBF] + Array(s.utf8)
        case .utf16, .utf16BOM:
            var w = ByteWriter()
            if self == .utf16BOM { w.u16(0xFEFF) }
            w.wstring(s, terminate: false)
            return w.data
        case .ansi: return ansiEncode(s, codePage: codePage)
        }
    }
}

public func windowsEncoding(codePage: UInt32) -> String.Encoding {
    if codePage == 65001 { return .utf8 }
    let cf = CFStringConvertWindowsCodepageToEncoding(codePage)
    if cf == kCFStringEncodingInvalidId { return .windowsCP1252 }
    return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
}

public func ansiDecode(_ bytes: [UInt8], codePage: UInt32 = 1252) -> String {
    if let s = String(bytes: bytes, encoding: windowsEncoding(codePage: codePage)) { return s }
    return String(bytes.map { Character(Unicode.Scalar($0)) })
}

public func ansiEncode(_ s: String, codePage: UInt32 = 1252) -> [UInt8] {
    if let d = s.data(using: windowsEncoding(codePage: codePage), allowLossyConversion: true) { return [UInt8](d) }
    return s.unicodeScalars.map { $0.value < 256 ? UInt8($0.value) : 0x3F }
}

/// Detect the text encoding of a byte buffer. Returns nil if the data does not look like text.
public func detectTextEncoding(_ b: [UInt8], requirePrintable: Bool = true) -> (String, TextEncodingKind)? {
    if b.isEmpty { return ("", .utf8) }
    if b.hasPrefix([0xEF, 0xBB, 0xBF]) {
        return String(bytes: b[3...], encoding: .utf8).map { ($0, .utf8BOM) }
    }
    if b.hasPrefix([0xFF, 0xFE]) {
        let units = stride(from: 2, to: b.count - 1, by: 2).map { UInt16(b[$0]) | UInt16(b[$0 + 1]) << 8 }
        return (String(decoding: units, as: UTF16.self), .utf16BOM)
    }
    // UTF-16LE without BOM: many zero high bytes at odd offsets
    if b.count >= 4 && b.count % 2 == 0 {
        var zeroOdd = 0, pairs = 0
        for i in stride(from: 1, to: b.count, by: 2) { pairs += 1; if b[i] == 0 { zeroOdd += 1 } }
        if zeroOdd * 10 >= pairs * 7 {
            var units = stride(from: 0, to: b.count - 1, by: 2).map { UInt16(b[$0]) | UInt16(b[$0 + 1]) << 8 }
            while units.last == 0 { units.removeLast() }
            if units.contains(0) && requirePrintable { return nil }
            let s = String(decoding: units, as: UTF16.self)
            if !requirePrintable || isMostlyPrintable(s) { return (s, .utf16) }
            return nil
        }
    }
    var body = b
    while body.last == 0 { body.removeLast() }
    if body.contains(0) { return nil }
    if let s = String(bytes: body, encoding: .utf8) {
        if !requirePrintable || isMostlyPrintable(s) { return (s, body.contains(where: { $0 >= 0x80 }) ? .utf8 : .utf8) }
        return nil
    }
    let s = ansiDecode(body)
    if !requirePrintable || isMostlyPrintable(s) { return (s, .ansi) }
    return nil
}

func isMostlyPrintable(_ s: String) -> Bool {
    var bad = 0, total = 0
    for u in s.unicodeScalars {
        total += 1
        if u.value < 32 && u != "\n" && u != "\r" && u != "\t" && u != "\u{0C}" { bad += 1 }
        if u.value == 0xFFFD { bad += 1 }
    }
    return total == 0 || bad * 50 <= total
}
