import Foundation

/// Converts Delphi/C++Builder form resources (binary "TPF0" streams) to and from their text representation.
public enum DFM {
    enum VT: UInt8 {
        case null = 0, list, int8, int16, int32, extended, string, ident, false_, true_, binary, set, lString, nil_,
             collection, single, currency, date, wString, int64, utf8String, double
    }

    // MARK: Binary -> Text

    /// True if the form stores non-ASCII strings as UTF-8 (Delphi 2009+).
    public static func usesUTF8Strings(_ d: [UInt8]) -> Bool {
        var found = false
        var r = ByteReader(d, pos: 4)
        var out = ""
        utf8Probe = { found = true }
        defer { utf8Probe = nil }
        _ = try? readObject(&r, &out, indent: "")
        return found
    }
    nonisolated(unsafe) static var utf8Probe: (() -> Void)?

    public static func binaryToText(_ d: [UInt8]) throws -> String {
        guard d.hasPrefix("TPF0") else { throw RHError("Not a Delphi form resource") }
        var r = ByteReader(d, pos: 4)
        var out = ""
        try readObject(&r, &out, indent: "")
        return out
    }

    static func shortString(_ r: inout ByteReader) throws -> String {
        let n = Int(try r.u8())
        let b = try r.bytes(n)
        return String(bytes: b, encoding: .utf8) ?? String(b.map { Character(UnicodeScalar($0)) })
    }

    static func peek(_ r: ByteReader) throws -> UInt8 {
        guard r.pos < r.data.count else { throw RHError("Unexpected end of form data") }
        return r.data[r.pos]
    }

    static func readObject(_ r: inout ByteReader, _ out: inout String, indent: String) throws {
        var flags: UInt8 = 0
        var childPos: Int64? = nil
        let b = try peek(r)
        if b & 0xF0 == 0xF0 {
            flags = b & 0x0F
            r.pos += 1
            if flags & 2 != 0 { childPos = try readInt(&r) }
        }
        let cls = try shortString(&r)
        let name = try shortString(&r)
        let kw = flags & 1 != 0 ? "inherited" : (flags & 4 != 0 ? "inline" : "object")
        out += indent + kw + " " + (name.isEmpty ? "" : name + ": ") + cls
        if let p = childPos { out += " [\(p)]" }
        out += "\n"
        while try peek(r) != 0 {
            let prop = try shortString(&r)
            out += indent + "  " + prop + " = "
            try readValue(&r, &out, indent: indent + "  ")
            out += "\n"
        }
        r.pos += 1
        while try peek(r) != 0 {
            try readObject(&r, &out, indent: indent + "  ")
        }
        r.pos += 1
        out += indent + "end\n"
    }

    static func readInt(_ r: inout ByteReader) throws -> Int64 {
        let t = try r.u8()
        switch t {
        case VT.int8.rawValue: return Int64(try r.i8())
        case VT.int16.rawValue: return Int64(try r.i16())
        case VT.int32.rawValue: return Int64(try r.i32())
        case VT.int64.rawValue: return try r.i64()
        default: throw RHError("Expected integer in form data")
        }
    }

    static func quoteString(_ s: String, latin1: Bool) -> String {
        // Delphi style: 'abc'#13#10'def'
        var out = ""
        var inQuote = false
        var lineLen = 0
        for u in s.unicodeScalars {
            let printable = u.value >= 32 && u.value != 127 && (u.value < 128 || (!latin1 && u.value > 255))
            if printable {
                if !inQuote { out += "'"; inQuote = true }
                out += u == "'" ? "''" : String(u)
            } else {
                if inQuote { out += "'"; inQuote = false }
                out += "#\(u.value)"
            }
            lineLen += 1
            if lineLen >= 64 && s.unicodeScalars.count > 72 {
                if inQuote { out += "'"; inQuote = false }
                out += " +\n"
                lineLen = 0
            }
        }
        if inQuote { out += "'" }
        if out.isEmpty { out = "''" }
        if out.hasSuffix(" +\n") { out.removeLast(3) }
        return out
    }

    static func indentMultiline(_ s: String, _ indent: String) -> String {
        s.replacingOccurrences(of: "\n", with: "\n" + indent + "  ")
    }

    static func readValue(_ r: inout ByteReader, _ out: inout String, indent: String) throws {
        let t = try r.u8()
        guard let vt = VT(rawValue: t) else { throw RHError("Unknown value type \(t) in form data") }
        switch vt {
        case .null: out += "Null"
        case .list:
            out += "("
            while try peek(r) != 0 {
                out += "\n" + indent + "  "
                try readValue(&r, &out, indent: indent + "  ")
            }
            r.pos += 1
            out += ")"
        case .int8: out += String(try r.i8())
        case .int16: out += String(try r.i16())
        case .int32: out += String(try r.i32())
        case .int64: out += String(try r.i64())
        case .extended: out += formatFloat(extendedToDouble(try r.bytes(10)))
        case .single: out += formatFloat(Double(Float(bitPattern: try r.u32()))) + "s"
        case .double: out += formatFloat(Double(bitPattern: try r.u64()))
        case .currency: out += formatFloat(Double(try r.i64()) / 10000.0) + "c"
        case .date: out += formatFloat(Double(bitPattern: try r.u64())) + "d"
        case .string:
            let n = Int(try r.u8())
            let b = try r.bytes(n)
            out += indentMultiline(quoteString(String(b.map { Character(UnicodeScalar($0)) }), latin1: true), indent)
        case .lString:
            let n = Int(try r.u32())
            let b = try r.bytes(n)
            out += indentMultiline(quoteString(String(b.map { Character(UnicodeScalar($0)) }), latin1: true), indent)
        case .wString:
            let n = Int(try r.u32())
            var units: [UInt16] = []
            for _ in 0..<n { units.append(try r.u16()) }
            out += indentMultiline(quoteString(String(decoding: units, as: UTF16.self), latin1: false), indent)
        case .utf8String:
            utf8Probe?()
            let n = Int(try r.u32())
            let b = try r.bytes(n)
            out += indentMultiline(quoteString(String(decoding: b, as: UTF8.self), latin1: false), indent)
        case .ident: out += try shortString(&r)
        case .false_: out += "False"
        case .true_: out += "True"
        case .nil_: out += "nil"
        case .binary:
            let n = Int(try r.u32())
            let b = try r.bytes(n)
            out += "{"
            let hexs = b.map { String(format: "%02X", $0) }.joined()
            var i = hexs.startIndex
            while i < hexs.endIndex {
                let j = hexs.index(i, offsetBy: 64, limitedBy: hexs.endIndex) ?? hexs.endIndex
                out += "\n" + indent + "  " + hexs[i..<j]
                i = j
            }
            out += "}"
        case .set:
            var items: [String] = []
            while true {
                let s = try shortString(&r)
                if s.isEmpty { break }
                items.append(s)
            }
            out += "[" + items.joined(separator: ", ") + "]"
        case .collection:
            out += "<"
            while try peek(r) != 0 {
                out += "\n" + indent + "  item"
                let nb = try peek(r)
                if nb == VT.int8.rawValue || nb == VT.int16.rawValue || nb == VT.int32.rawValue {
                    out += " [\(try readInt(&r))]"
                }
                out += "\n"
                while try peek(r) != 0 {
                    let prop = try shortString(&r)
                    out += indent + "    " + prop + " = "
                    try readValue(&r, &out, indent: indent + "    ")
                    out += "\n"
                }
                r.pos += 1
                out += indent + "  end"
            }
            r.pos += 1
            out += ">"
        }
    }

    static func formatFloat(_ v: Double) -> String {
        if v == v.rounded() && abs(v) < 1e15 { return String(format: "%.1f", v) }
        var s = String(v)
        if s.contains("e") { s = String(format: "%.17g", v) }
        return s
    }

    static func extendedToDouble(_ b: [UInt8]) -> Double {
        var mant: UInt64 = 0
        for i in (0..<8).reversed() { mant = mant << 8 | UInt64(b[i]) }
        let se = UInt16(b[8]) | UInt16(b[9]) << 8
        let sign: FloatingPointSign = se & 0x8000 != 0 ? .minus : .plus
        let exp = Int(se & 0x7FFF)
        if exp == 0 && mant == 0 { return sign == .minus ? -0.0 : 0.0 }
        if exp == 0x7FFF { return mant << 1 == 0 ? (sign == .minus ? -.infinity : .infinity) : .nan }
        return Double(sign: sign, exponent: exp - 16383, significand: Double(mant) / 9223372036854775808.0)
    }

    static func doubleToExtended(_ v: Double) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 10)
        if v == 0 { if v.sign == .minus { b[9] = 0x80 }; return b }
        var exp: Int, mant: UInt64
        if v.isInfinite { exp = 0x7FFF; mant = 1 << 63 }
        else if v.isNaN { exp = 0x7FFF; mant = 0xC000_0000_0000_0000 }
        else {
            exp = Int(v.exponent) + 16383
            let sig = v.significand // [1, 2)
            mant = UInt64(sig * 9223372036854775808.0)
        }
        for i in 0..<8 { b[i] = UInt8((mant >> (8 * UInt64(i))) & 0xFF) }
        let se = UInt16(exp) | (v.sign == .minus ? 0x8000 : 0)
        b[8] = UInt8(se & 0xFF); b[9] = UInt8(se >> 8)
        return b
    }

    // MARK: Text -> Binary

    enum Tok: Equatable {
        case ident(String), int(Int64), float(Double, Character?), string(String), sym(Character), eof
    }

    struct Lexer {
        let s: [Character]
        var i = 0
        var line = 1
        init(_ text: String) { s = Array(text) }

        mutating func skipWS() {
            while i < s.count {
                if s[i] == "\n" { line += 1; i += 1 }
                else if s[i].isWhitespace { i += 1 }
                else if s[i] == "/" && i + 1 < s.count && s[i + 1] == "/" { while i < s.count && s[i] != "\n" { i += 1 } }
                else { break }
            }
        }

        mutating func next() throws -> Tok {
            skipWS()
            guard i < s.count else { return .eof }
            let c = s[i]
            if c.isLetter || c == "_" {
                var id = ""
                while i < s.count && (s[i].isLetter || s[i].isNumber || s[i] == "_" || s[i] == ".") { id.append(s[i]); i += 1 }
                return .ident(id)
            }
            if c.isNumber || ((c == "-" || c == "+") && i + 1 < s.count && (s[i + 1].isNumber || s[i + 1] == "$")) || c == "$" {
                var t = ""
                if c == "-" || c == "+" { t.append(c); i += 1 }
                if i < s.count && s[i] == "$" {
                    i += 1
                    var h = ""
                    while i < s.count && s[i].isHexDigit { h.append(s[i]); i += 1 }
                    let v = Int64(bitPattern: UInt64(h, radix: 16) ?? 0)
                    return .int(t == "-" ? -v : v)
                }
                var isFloat = false
                while i < s.count && (s[i].isNumber || s[i] == "." || s[i] == "e" || s[i] == "E" ||
                                      ((s[i] == "-" || s[i] == "+") && (t.last == "e" || t.last == "E"))) {
                    if s[i] == "." || s[i] == "e" || s[i] == "E" { isFloat = true }
                    t.append(s[i]); i += 1
                }
                var suffix: Character? = nil
                if i < s.count, "scdSCD".contains(s[i]) { suffix = Character(s[i].lowercased()); i += 1; isFloat = true }
                if isFloat { return .float(Double(t) ?? 0, suffix) }
                return .int(Int64(t) ?? 0)
            }
            if c == "'" || c == "#" {
                var str = ""
                while true {
                    skipInline()
                    guard i < s.count else { break }
                    if s[i] == "'" {
                        i += 1
                        while i < s.count {
                            if s[i] == "'" {
                                if i + 1 < s.count && s[i + 1] == "'" { str.append("'"); i += 2; continue }
                                i += 1; break
                            }
                            str.append(s[i]); i += 1
                        }
                    } else if s[i] == "#" {
                        i += 1
                        var n = ""
                        if i < s.count && s[i] == "$" {
                            i += 1
                            while i < s.count && s[i].isHexDigit { n.append(s[i]); i += 1 }
                            if let v = UInt32(n, radix: 16), let u = UnicodeScalar(v) { str.unicodeScalars.append(u) }
                        } else {
                            while i < s.count && s[i].isNumber { n.append(s[i]); i += 1 }
                            if let v = UInt32(n), let u = UnicodeScalar(v) { str.unicodeScalars.append(u) }
                        }
                    } else if s[i] == "+" {
                        // concatenation across lines
                        let save = i, saveLine = line
                        i += 1
                        skipWS()
                        if i < s.count && (s[i] == "'" || s[i] == "#") { continue }
                        i = save; line = saveLine
                        break
                    } else { break }
                }
                return .string(str)
            }
            i += 1
            return .sym(c)
        }

        mutating func skipInline() { while i < s.count && (s[i] == " " || s[i] == "\t") { i += 1 } }
    }

    public static func textToBinary(_ text: String, utf8Strings: Bool = true) throws -> [UInt8] {
        var lx = Lexer(text)
        var tok = try lx.next()
        var w = ByteWriter()
        w.bytes(Array("TPF0".utf8))

        func advance() throws { tok = try lx.next() }
        func fail(_ m: String) -> RHError { RHError("Line \(lx.line): \(m)") }
        func writeShort(_ s: String) {
            let b = Array(s.utf8.prefix(255))
            w.u8(UInt8(b.count)); w.bytes(b)
        }
        func writeInt(_ v: Int64) {
            if v >= -128 && v <= 127 { w.u8(VT.int8.rawValue); w.u8(UInt8(bitPattern: Int8(v))) }
            else if v >= -32768 && v <= 32767 { w.u8(VT.int16.rawValue); w.i16(Int(v)) }
            else if v >= Int64(Int32.min) && v <= Int64(Int32.max) { w.u8(VT.int32.rawValue); w.i32(Int(v)) }
            else { w.u8(VT.int64.rawValue); w.u64(UInt64(bitPattern: v)) }
        }
        func writeString(_ s: String) {
            let scalars = s.unicodeScalars
            if utf8Strings && scalars.contains(where: { $0.value > 0x7F }) {
                let b = Array(s.utf8)
                w.u8(VT.utf8String.rawValue); w.u32(UInt32(b.count)); w.bytes(b)
            } else if scalars.allSatisfy({ $0.value <= 0xFF }) {
                let b = scalars.map { UInt8($0.value) }
                if b.count <= 255 { w.u8(VT.string.rawValue); w.u8(UInt8(b.count)) }
                else { w.u8(VT.lString.rawValue); w.u32(UInt32(b.count)) }
                w.bytes(b)
            } else {
                let u = Array(s.utf16)
                w.u8(VT.wString.rawValue); w.u32(UInt32(u.count))
                for c in u { w.u16(c) }
            }
        }

        func parseValue() throws {
            switch tok {
            case .int(let v): writeInt(v); try advance()
            case .float(let v, let suffix):
                switch suffix {
                case "s"?: w.u8(VT.single.rawValue); w.u32(Float(v).bitPattern)
                case "c"?: w.u8(VT.currency.rawValue); w.u64(UInt64(bitPattern: Int64((v * 10000).rounded())))
                case "d"?: w.u8(VT.date.rawValue); w.u64(v.bitPattern)
                default: w.u8(VT.extended.rawValue); w.bytes(doubleToExtended(v))
                }
                try advance()
            case .string(let s): writeString(s); try advance()
            case .ident(let id):
                switch id.lowercased() {
                case "true": w.u8(VT.true_.rawValue)
                case "false": w.u8(VT.false_.rawValue)
                case "nil": w.u8(VT.nil_.rawValue)
                case "null": w.u8(VT.null.rawValue)
                default: w.u8(VT.ident.rawValue); writeShort(id)
                }
                try advance()
            case .sym("["):
                w.u8(VT.set.rawValue)
                try advance()
                while tok != .sym("]") {
                    guard case .ident(let id) = tok else { throw fail("Identifier expected in set") }
                    writeShort(id)
                    try advance()
                    if tok == .sym(",") { try advance() }
                }
                w.u8(0)
                try advance()
            case .sym("("):
                w.u8(VT.list.rawValue)
                try advance()
                while tok != .sym(")") {
                    if tok == .eof { throw fail("')' expected") }
                    try parseValue()
                }
                w.u8(0)
                try advance()
            case .sym("{"):
                // hex data: read raw characters up to '}'
                var hexs = ""
                while lx.i < lx.s.count && lx.s[lx.i] != "}" {
                    let ch = lx.s[lx.i]
                    if ch.isHexDigit { hexs.append(ch) } else if ch == "\n" { lx.line += 1 }
                    lx.i += 1
                }
                lx.i += 1
                var bytes: [UInt8] = []
                var it = hexs.makeIterator()
                while let a = it.next(), let b = it.next() { bytes.append(UInt8(String([a, b]), radix: 16) ?? 0) }
                w.u8(VT.binary.rawValue); w.u32(UInt32(bytes.count)); w.bytes(bytes)
                try advance()
            case .sym("<"):
                w.u8(VT.collection.rawValue)
                try advance()
                while tok != .sym(">") {
                    guard case .ident(let id) = tok, id.lowercased() == "item" else { throw fail("'item' expected") }
                    try advance()
                    if tok == .sym("[") {
                        try advance()
                        guard case .int(let n) = tok else { throw fail("Integer expected") }
                        writeInt(n)
                        try advance()
                        guard tok == .sym("]") else { throw fail("']' expected") }
                        try advance()
                    }
                    while true {
                        guard case .ident(let p) = tok else { throw fail("Property name expected") }
                        if p.lowercased() == "end" { try advance(); break }
                        writeShort(p)
                        try advance()
                        guard tok == .sym("=") else { throw fail("'=' expected") }
                        try advance()
                        try parseValue()
                    }
                    w.u8(0)
                }
                w.u8(0)
                try advance()
            case .sym("-"):
                try advance()
                if case .int(let v) = tok { writeInt(-v); try advance() }
                else if case .float(let v, _) = tok { w.u8(VT.extended.rawValue); w.bytes(doubleToExtended(-v)); try advance() }
                else { throw fail("Number expected") }
            default:
                throw fail("Invalid property value")
            }
        }

        func parseObject() throws {
            guard case .ident(let kw) = tok, ["object", "inherited", "inline"].contains(kw.lowercased()) else {
                throw fail("'object' expected")
            }
            try advance()
            guard case .ident(let first) = tok else { throw fail("Identifier expected") }
            try advance()
            var name = "", cls = first
            if tok == .sym(":") {
                try advance()
                guard case .ident(let c) = tok else { throw fail("Class name expected") }
                name = first; cls = c
                try advance()
            }
            var flags: UInt8 = kw.lowercased() == "inherited" ? 1 : (kw.lowercased() == "inline" ? 4 : 0)
            var pos: Int64? = nil
            if tok == .sym("[") {
                try advance()
                guard case .int(let n) = tok else { throw fail("Integer expected") }
                pos = n; flags |= 2
                try advance()
                guard tok == .sym("]") else { throw fail("']' expected") }
                try advance()
            }
            if flags != 0 {
                w.u8(0xF0 | flags)
                if let p = pos { writeInt(p) }
            }
            writeShort(cls)
            writeShort(name)
            // properties
            while true {
                guard case .ident(let p) = tok else { throw fail("Property or 'end' expected") }
                let pl = p.lowercased()
                if pl == "end" || pl == "object" || pl == "inherited" || pl == "inline" { break }
                writeShort(p)
                try advance()
                guard tok == .sym("=") else { throw fail("'=' expected after \(p)") }
                try advance()
                try parseValue()
            }
            w.u8(0)
            while case .ident(let p) = tok, p.lowercased() != "end" {
                try parseObject()
            }
            w.u8(0)
            guard case .ident(let e) = tok, e.lowercased() == "end" else { throw fail("'end' expected") }
            try advance()
        }

        try parseObject()
        return w.data
    }
}
