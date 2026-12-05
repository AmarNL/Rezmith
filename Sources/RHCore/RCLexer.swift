import Foundation

public struct SourceLocation: CustomStringConvertible {
    public var file: String     // display path
    public var line: Int        // 1-based
    public var column: Int      // 1-based
    public var description: String { "\(file.isEmpty ? "" : (file as NSString).lastPathComponent + " ")line \(line):\(column)" }
}

public struct RCError: Error, CustomStringConvertible, LocalizedError {
    public var message: String
    public var location: SourceLocation?
    public init(_ message: String, _ loc: SourceLocation? = nil) { self.message = message; self.location = loc }
    public var description: String {
        if let l = location { return "Error compiling script at line \(l.line):\(l.column)" + (l.file.isEmpty ? "" : " in \((l.file as NSString).lastPathComponent)") + " - " + message }
        return message
    }
    public var errorDescription: String? { description }
}

enum TokKind: Equatable { case ident, number, string, punct, eof }

struct Token {
    var kind: TokKind
    var text: String            // identifier / punct / string value
    var num: Int64 = 0
    var isLong = false
    var isWide = false
    var codePage: UInt32 = 1252
    var fileIndex: Int = 0
    var line: Int = 0           // 1-based line in file
    var col: Int = 0            // 0-based column (characters)
    var lineID: Int = -1        // global raw line index

    func isIdent(_ s: String) -> Bool { kind == .ident && text.caseInsensitiveCompare(s) == .orderedSame }
    func isPunct(_ s: String) -> Bool { kind == .punct && text == s }
}

struct Macro {
    var params: [String]?
    var body: [Token]
}

/// C-like preprocessor + tokenizer for resource scripts.
final class RCPreprocessor {
    var files: [String] = []                 // display paths
    var fileDirs: [URL?] = []
    var rawLines: [String] = []
    var tokens: [Token] = []
    var macros: [String: Macro] = [:]
    var includePaths: [URL]
    var codePage: UInt32 = 1252
    var warnings: [String] = []
    let fileReader: (URL) throws -> String
    var includeDepth = 0

    static let systemHeaders: Set<String> = [
        "windows.h", "winres.h", "afxres.h", "winresrc.h", "winuser.h", "commctrl.h", "richedit.h", "winver.h", "dlgs.h",
        "winnt.h", "ntverp.h", "common.ver", "verrsrc.h", "winbase.h", "afxres.rc", "prsht.h", "shellapi.h", "dde.h",
        "winnls.h", "wingdi.h", "afxprint.rc", "afxolecl.rc", "afxolesv.rc", "afxdb.rc", "atlres.h", "atlbase.h",
        "sdkddkver.h", "targetver.h", "ole2.h", "commdlg.h", "cderr.h", "mmsystem.h",
    ]

    init(includePaths: [URL], fileReader: @escaping (URL) throws -> String) {
        self.includePaths = includePaths
        self.fileReader = fileReader
    }

    func loc(_ t: Token) -> SourceLocation {
        SourceLocation(file: t.fileIndex < files.count ? files[t.fileIndex] : "", line: t.line, column: t.col + 1)
    }

    // MARK: Driver

    func process(text: String, displayName: String, directory: URL?) throws {
        try processFile(text: text, displayName: displayName, directory: directory, headerOnly: false)
    }

    struct CondState { var active: Bool; var taken: Bool; var parentActive: Bool }

    func processFile(text: String, displayName: String, directory: URL?, headerOnly: Bool) throws {
        let fileIndex = files.count
        files.append(displayName)
        fileDirs.append(directory)
        var conds: [CondState] = []
        var inBlockComment = false
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var i = 0
        func active() -> Bool { conds.last?.active ?? true }
        while i < lines.count {
            var line = lines[i]
            let startLine = i + 1
            // line continuation
            while line.hasSuffix("\\") && i + 1 < lines.count && !line.hasSuffix("\\\\") {
                line.removeLast()
                i += 1
                line += lines[i]
            }
            i += 1
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !inBlockComment && trimmed.hasPrefix("#") {
                try directive(trimmed, fileIndex: fileIndex, line: startLine, conds: &conds, directory: directory)
                continue
            }
            if !active() || headerOnly {
                // still need to track block comments in skipped lines
                if line.contains("/*") || inBlockComment { _ = tokenizeLine(line, fileIndex: fileIndex, lineNo: startLine, inBlockComment: &inBlockComment, emit: false) }
                continue
            }
            let lineTokens = tokenizeLine(line, fileIndex: fileIndex, lineNo: startLine, inBlockComment: &inBlockComment, emit: true)
            tokens += try expand(lineTokens)
        }
        if !conds.isEmpty {
            throw RCError("Missing #endif", SourceLocation(file: displayName, line: lines.count, column: 1))
        }
    }

    // MARK: Directives

    func directive(_ text: String, fileIndex: Int, line: Int, conds: inout [CondState], directory: URL?) throws {
        var body = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
        // strip comments
        body = stripComments(body)
        let nameEnd = body.firstIndex(where: { !($0.isLetter || $0 == "_") }) ?? body.endIndex
        let name = body[..<nameEnd].lowercased()
        let rest = String(body[nameEnd...]).trimmingCharacters(in: .whitespaces)
        let location = SourceLocation(file: files[fileIndex], line: line, column: 1)
        let isActive = conds.last?.active ?? true

        switch name {
        case "if":
            let v = isActive ? try evalCondition(rest, fileIndex: fileIndex, line: line) : false
            conds.append(CondState(active: isActive && v, taken: v, parentActive: isActive))
        case "ifdef":
            let v = macros[firstWord(rest)] != nil
            conds.append(CondState(active: isActive && v, taken: v, parentActive: isActive))
        case "ifndef":
            let v = macros[firstWord(rest)] == nil
            conds.append(CondState(active: isActive && v, taken: v, parentActive: isActive))
        case "elif":
            guard var c = conds.popLast() else { throw RCError("#elif without #if", location) }
            if c.taken || !c.parentActive { c.active = false }
            else {
                let v = try evalCondition(rest, fileIndex: fileIndex, line: line)
                c.active = v; c.taken = v
            }
            conds.append(c)
        case "else":
            guard var c = conds.popLast() else { throw RCError("#else without #if", location) }
            c.active = c.parentActive && !c.taken
            c.taken = true
            conds.append(c)
        case "endif":
            guard conds.popLast() != nil else { throw RCError("#endif without #if", location) }
        default:
            guard isActive else { return }
            switch name {
            case "define":
                try define(rest, fileIndex: fileIndex, line: line)
            case "undef":
                macros.removeValue(forKey: firstWord(rest))
            case "include":
                try include(rest, fileIndex: fileIndex, line: line, directory: directory)
            case "pragma":
                let lower = rest.lowercased()
                if lower.hasPrefix("code_page") {
                    let digits = rest.filter { $0.isNumber }
                    if let cp = UInt32(digits) { codePage = cp }
                    else if lower.contains("default") { codePage = 1252 }
                }
            case "error":
                throw RCError("#error " + rest, location)
            case "line", "warning", "":
                break
            default:
                throw RCError("Unknown preprocessor directive '#\(name)'", location)
            }
        }
    }

    func firstWord(_ s: String) -> String {
        String(s.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
    }

    func stripComments(_ s: String) -> String {
        var out = ""
        var inStr = false
        var chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\"" { inStr.toggle() }
            if !inStr {
                if c == "/" && i + 1 < chars.count && chars[i + 1] == "/" { break }
                if c == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                    if let end = s.range(of: "*/", range: s.index(s.startIndex, offsetBy: i + 2)..<s.endIndex) {
                        let j = s.distance(from: s.startIndex, to: end.upperBound)
                        out += " "
                        i = j
                        continue
                    }
                    break
                }
            }
            out.append(c)
            i += 1
        }
        chars = []
        return out
    }

    func define(_ rest: String, fileIndex: Int, line: Int) throws {
        let name = firstWord(rest)
        guard !name.isEmpty else { throw RCError("Invalid #define", SourceLocation(file: files[fileIndex], line: line, column: 1)) }
        var after = String(rest.dropFirst(name.count))
        var params: [String]? = nil
        if after.hasPrefix("(") {
            if let close = after.firstIndex(of: ")") {
                let p = after[after.index(after: after.startIndex)..<close]
                params = p.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                after = String(after[after.index(after: close)...])
            }
        }
        var dummy = false
        var body = tokenizeLine(after, fileIndex: fileIndex, lineNo: line, inBlockComment: &dummy, emit: true)
        let offset = rest.count - after.count + 1
        for k in body.indices { body[k].col += offset; body[k].lineID = -1 }
        macros[name] = Macro(params: params, body: body)
    }

    func include(_ rest: String, fileIndex: Int, line: Int, directory: URL?) throws {
        var fname = rest.trimmingCharacters(in: .whitespaces)
        var system = false
        if fname.hasPrefix("\"") {
            fname = String(fname.dropFirst())
            if let e = fname.firstIndex(of: "\"") { fname = String(fname[..<e]) }
        } else if fname.hasPrefix("<") {
            system = true
            fname = String(fname.dropFirst())
            if let e = fname.firstIndex(of: ">") { fname = String(fname[..<e]) }
        } else {
            fname = String(fname.prefix { !$0.isWhitespace })
        }
        fname = fname.replacingOccurrences(of: "\\", with: "/")
        let location = SourceLocation(file: files[fileIndex], line: line, column: 1)
        guard let url = resolve(fname, relativeTo: directory) else {
            if system || RCPreprocessor.systemHeaders.contains((fname as NSString).lastPathComponent.lowercased()) {
                return // system header: constants are built in
            }
            throw RCError("Cannot find include file '\(fname)'", location)
        }
        includeDepth += 1
        defer { includeDepth -= 1 }
        if includeDepth > 32 { throw RCError("#include nested too deeply", location) }
        let text: String
        do { text = try fileReader(url) } catch { throw RCError("Cannot read include file '\(fname)'", location) }
        let ext = url.pathExtension.lowercased()
        let headerOnly = ["h", "hh", "hpp", "hxx", "c", "cpp", "cxx", "cs"].contains(ext)
        let saveCP = codePage
        try processFile(text: text, displayName: url.path, directory: url.deletingLastPathComponent(), headerOnly: headerOnly)
        codePage = saveCP
    }

    func resolve(_ name: String, relativeTo dir: URL?) -> URL? {
        let fm = FileManager.default
        if name.hasPrefix("/") { return fm.fileExists(atPath: name) ? URL(fileURLWithPath: name) : nil }
        var candidates: [URL] = []
        if let d = dir { candidates.append(d.appendingPathComponent(name)) }
        for d in fileDirs.compactMap({ $0 }) { candidates.append(d.appendingPathComponent(name)) }
        for d in includePaths { candidates.append(d.appendingPathComponent(name)) }
        for c in candidates where fm.fileExists(atPath: c.path) { return c.standardizedFileURL }
        // case-insensitive fallback
        for c in candidates {
            let parent = c.deletingLastPathComponent()
            if let items = try? fm.contentsOfDirectory(atPath: parent.path),
               let m = items.first(where: { $0.caseInsensitiveCompare(c.lastPathComponent) == .orderedSame }) {
                return parent.appendingPathComponent(m)
            }
        }
        return nil
    }

    func resolveResourceFile(_ name: String, from t: Token) -> URL? {
        let n = name.replacingOccurrences(of: "\\", with: "/")
        let dir = t.fileIndex < fileDirs.count ? fileDirs[t.fileIndex] : nil
        return resolve(n, relativeTo: dir)
    }

    // MARK: #if evaluation

    func evalCondition(_ expr: String, fileIndex: Int, line: Int) throws -> Bool {
        var dummy = false
        var toks = tokenizeLine(expr, fileIndex: fileIndex, lineNo: line, inBlockComment: &dummy, emit: true)
        // handle defined(X) / defined X
        var out: [Token] = []
        var i = 0
        while i < toks.count {
            let t = toks[i]
            if t.isIdent("defined") {
                var name = ""
                if i + 1 < toks.count && toks[i + 1].isPunct("(") && i + 2 < toks.count {
                    name = toks[i + 2].text; i += 4
                } else if i + 1 < toks.count {
                    name = toks[i + 1].text; i += 2
                } else { i += 1 }
                var n = t; n.kind = .number; n.num = macros[name] != nil ? 1 : 0
                out.append(n)
                continue
            }
            out.append(t)
            i += 1
        }
        toks = try expand(out)
        // undefined identifiers evaluate to 0 (but built-in constants are known)
        for k in toks.indices where toks[k].kind == .ident {
            toks[k].kind = .number
            toks[k].num = RCConstants.value(toks[k].text) ?? 0
        }
        var p = RCExprParser(tokens: toks, pre: self)
        let v = try p.parseExpression()
        return v.number != 0
    }

    // MARK: Macro expansion

    func expand(_ input: [Token], depth: Int = 0, hide: Set<String> = []) throws -> [Token] {
        if depth > 64 { return input }
        var out: [Token] = []
        var i = 0
        while i < input.count {
            let t = input[i]
            if t.kind == .ident, !hide.contains(t.text), let m = macros[t.text] {
                if let params = m.params {
                    // function-like macro: needs '('
                    guard i + 1 < input.count, input[i + 1].isPunct("(") else { out.append(t); i += 1; continue }
                    var args: [[Token]] = [[]]
                    var depthP = 0
                    var j = i + 2
                    while j < input.count {
                        let a = input[j]
                        if a.isPunct("(") { depthP += 1 }
                        if a.isPunct(")") { if depthP == 0 { break }; depthP -= 1 }
                        if a.isPunct(",") && depthP == 0 { args.append([]) } else { args[args.count - 1].append(a) }
                        j += 1
                    }
                    var body: [Token] = []
                    for b in m.body {
                        if b.kind == .ident, let idx = params.firstIndex(of: b.text), idx < args.count {
                            body += args[idx]
                        } else { body.append(b) }
                    }
                    body = body.map { var x = $0; x.fileIndex = t.fileIndex; x.line = t.line; x.col = t.col; x.lineID = t.lineID; return x }
                    out += try expand(body, depth: depth + 1, hide: hide.union([t.text]))
                    i = j + 1
                    continue
                }
                let body = m.body.map { b -> Token in
                    var x = b; x.fileIndex = t.fileIndex; x.line = t.line; x.col = t.col; x.lineID = t.lineID; return x
                }
                out += try expand(body, depth: depth + 1, hide: hide.union([t.text]))
                i += 1
                continue
            }
            out.append(t)
            i += 1
        }
        return out
    }

    // MARK: Tokenizer

    func tokenizeLine(_ line: String, fileIndex: Int, lineNo: Int, inBlockComment: inout Bool, emit: Bool) -> [Token] {
        let chars = Array(line)
        var out: [Token] = []
        var i = 0
        var lineID = -1
        if emit {
            lineID = rawLines.count
            rawLines.append(line)
        }
        func tok(_ k: TokKind, _ text: String, at col: Int) -> Token {
            Token(kind: k, text: text, codePage: codePage, fileIndex: fileIndex, line: lineNo, col: col, lineID: lineID)
        }
        while i < chars.count {
            let c = chars[i]
            if inBlockComment {
                if c == "*" && i + 1 < chars.count && chars[i + 1] == "/" { inBlockComment = false; i += 2 } else { i += 1 }
                continue
            }
            if c == " " || c == "\t" || c == "\u{0C}" || c == "\u{FEFF}" { i += 1; continue }
            if c == "/" && i + 1 < chars.count && chars[i + 1] == "/" { break }
            if c == "/" && i + 1 < chars.count && chars[i + 1] == "*" { inBlockComment = true; i += 2; continue }
            if c == ";" { break }
            let start = i
            // Wide string L"..."
            if (c == "L" || c == "l") && i + 1 < chars.count && chars[i + 1] == "\"" {
                i += 1
                var t = tok(.string, readString(chars, &i), at: start)
                t.isWide = true
                out.append(t)
                continue
            }
            if c == "\"" {
                out.append(tok(.string, readString(chars, &i), at: start))
                continue
            }
            if c == "'" && i + 2 < chars.count {
                // character constant
                i += 1
                var v: Int64 = 0
                if chars[i] == "\\" && i + 1 < chars.count {
                    i += 1
                    switch chars[i] {
                    case "n": v = 10; case "r": v = 13; case "t": v = 9; case "0": v = 0; case "\\": v = 92; case "'": v = 39
                    default: v = Int64(chars[i].unicodeScalars.first!.value)
                    }
                } else { v = Int64(chars[i].unicodeScalars.first!.value) }
                i += 1
                if i < chars.count && chars[i] == "'" { i += 1 }
                var t = tok(.number, String(v), at: start); t.num = v
                out.append(t)
                continue
            }
            if c.isLetter || c == "_" {
                var id = ""
                while i < chars.count && (chars[i].isLetter || chars[i].isNumber || chars[i] == "_") { id.append(chars[i]); i += 1 }
                let up = id.uppercased()
                if up == "BEGIN" { out.append(tok(.punct, "{", at: start)) }
                else if up == "END" { out.append(tok(.punct, "}", at: start)) }
                else { out.append(tok(.ident, id, at: start)) }
                continue
            }
            if c.isNumber {
                var s = ""
                while i < chars.count && (chars[i].isHexDigit || chars[i] == "x" || chars[i] == "X") { s.append(chars[i]); i += 1 }
                var isLong = false
                while i < chars.count && "lLuU".contains(chars[i]) { if "lL".contains(chars[i]) { isLong = true }; i += 1 }
                var v: Int64 = 0
                let lower = s.lowercased()
                if lower.hasPrefix("0x") { v = Int64(bitPattern: UInt64(lower.dropFirst(2), radix: 16) ?? 0) }
                else if lower.count > 1 && lower.hasPrefix("0") && lower.allSatisfy({ ("0"..."7").contains($0) }) { v = Int64(lower.dropFirst(), radix: 8) ?? 0 }
                else { v = Int64(lower) ?? 0 }
                var t = tok(.number, s, at: start); t.num = v; t.isLong = isLong
                out.append(t)
                continue
            }
            // punctuation
            let two = i + 1 < chars.count ? String([c, chars[i + 1]]) : ""
            if ["<<", ">>", "<=", ">=", "==", "!=", "&&", "||", "##"].contains(two) {
                out.append(tok(.punct, two, at: start)); i += 2; continue
            }
            out.append(tok(.punct, String(c), at: start))
            i += 1
        }
        return out
    }

    /// Reads a quoted string starting at chars[i] == '"'. Handles escapes and doubled quotes.
    func readString(_ chars: [Character], _ i: inout Int) -> String {
        var s = ""
        i += 1
        while i < chars.count {
            let c = chars[i]
            if c == "\"" {
                if i + 1 < chars.count && chars[i + 1] == "\"" { s.append("\""); i += 2; continue }
                i += 1
                return s
            }
            if c == "\\" && i + 1 < chars.count {
                i += 1
                let e = chars[i]
                switch e {
                case "n": s.append("\n"); i += 1
                case "r": s.append("\r"); i += 1
                case "t": s.append("\t"); i += 1
                case "a": s.append("\u{07}"); i += 1
                case "b": s.append("\u{08}"); i += 1
                case "f": s.append("\u{0C}"); i += 1
                case "v": s.append("\u{0B}"); i += 1
                case "\\": s.append("\\"); i += 1
                case "\"": s.append("\""); i += 1
                case "'": s.append("'"); i += 1
                case "?": s.append("?"); i += 1
                case "x", "X":
                    i += 1
                    var h = ""
                    while i < chars.count && chars[i].isHexDigit && h.count < 2 { h.append(chars[i]); i += 1 }
                    if let v = UInt32(h, radix: 16), let u = UnicodeScalar(v) { s.unicodeScalars.append(u) }
                case "u", "U":
                    i += 1
                    var h = ""
                    while i < chars.count && chars[i].isHexDigit && h.count < 4 { h.append(chars[i]); i += 1 }
                    if let v = UInt32(h, radix: 16), let u = UnicodeScalar(v) { s.unicodeScalars.append(u) }
                case "0"..."7":
                    var o = ""
                    while i < chars.count && ("0"..."7").contains(chars[i]) && o.count < 3 { o.append(chars[i]); i += 1 }
                    if let v = UInt32(o, radix: 8), let u = UnicodeScalar(v) { s.unicodeScalars.append(u) }
                default:
                    s.append("\\"); s.append(e); i += 1
                }
                continue
            }
            s.append(c)
            i += 1
        }
        return s
    }
}

// MARK: - Expression evaluation

enum RCValue {
    case num(Int64, long: Bool)
    case str(String, wide: Bool, codePage: UInt32)

    var number: Int64 { if case .num(let n, _) = self { return n }; return 0 }
    var isString: Bool { if case .str = self { return true }; return false }
    var asText: String {
        switch self {
        case .num(let n, _): return String(n)
        case .str(let s, _, _): return s
        }
    }
}

/// Expression parser over a token array (used for #if and by the main parser).
struct RCExprParser {
    var tokens: [Token]
    var pos = 0
    unowned let pre: RCPreprocessor

    init(tokens: [Token], pre: RCPreprocessor) { self.tokens = tokens; self.pre = pre }

    var cur: Token {
        pos < tokens.count ? tokens[pos] : Token(kind: .eof, text: "", line: tokens.last?.line ?? 0, col: tokens.last?.col ?? 0)
    }

    mutating func parseExpression() throws -> RCValue { try binary(0) }

    static let levels: [[String]] = [["||"], ["&&"], ["|"], ["^"], ["&"], ["==", "!="], ["<", ">", "<=", ">="], ["<<", ">>"], ["+", "-"], ["*", "/", "%"]]

    mutating func binary(_ level: Int, stopAtPipe: Bool = false) throws -> RCValue {
        if level >= RCExprParser.levels.count { return try unary() }
        var lhs = try binary(level + 1)
        while cur.kind == .punct && RCExprParser.levels[level].contains(cur.text) {
            let op = cur.text
            let opTok = cur
            pos += 1
            let rhs = try binary(level + 1)
            lhs = try apply(op, lhs, rhs, opTok)
        }
        return lhs
    }

    func apply(_ op: String, _ a: RCValue, _ b: RCValue, _ t: Token) throws -> RCValue {
        if op == "+" && (a.isString || b.isString) {
            var wide = false, cp: UInt32 = 1252
            if case .str(_, let w, let c) = a { wide = wide || w; cp = c }
            if case .str(_, let w, let c) = b { wide = wide || w; cp = c }
            return .str(a.asText + b.asText, wide: wide, codePage: cp)
        }
        if a.isString || b.isString { throw RCError("Invalid operation on a string value", pre.loc(t)) }
        var la = false, lb = false
        if case .num(_, let l) = a { la = l }
        if case .num(_, let l) = b { lb = l }
        let x = a.number, y = b.number
        let r: Int64
        switch op {
        case "||": r = (x != 0 || y != 0) ? 1 : 0
        case "&&": r = (x != 0 && y != 0) ? 1 : 0
        case "|": r = x | y
        case "^": r = x ^ y
        case "&": r = x & y
        case "==": r = x == y ? 1 : 0
        case "!=": r = x != y ? 1 : 0
        case "<": r = x < y ? 1 : 0
        case ">": r = x > y ? 1 : 0
        case "<=": r = x <= y ? 1 : 0
        case ">=": r = x >= y ? 1 : 0
        case "<<": r = x << y
        case ">>": r = x >> y
        case "+": r = x &+ y
        case "-": r = x &- y
        case "*": r = x &* y
        case "/": if y == 0 { throw RCError("Division by zero", pre.loc(t)) }; r = x / y
        case "%": if y == 0 { throw RCError("Division by zero", pre.loc(t)) }; r = x % y
        default: r = 0
        }
        return .num(r, long: la || lb)
    }

    mutating func unary() throws -> RCValue {
        let t = cur
        if t.isPunct("-") { pos += 1; let v = try unary(); return .num(-v.number, long: false) }
        if t.isPunct("+") { pos += 1; return try unary() }
        if t.isPunct("~") { pos += 1; let v = try unary(); return .num(~v.number, long: false) }
        if t.isPunct("!") { pos += 1; let v = try unary(); return .num(v.number == 0 ? 1 : 0, long: false) }
        if t.isIdent("NOT") { pos += 1; let v = try unary(); return .num(~v.number, long: false) }
        return try primary()
    }

    mutating func primary() throws -> RCValue {
        let t = cur
        switch t.kind {
        case .number:
            pos += 1
            return .num(t.num, long: t.isLong)
        case .string:
            pos += 1
            var s = t.text
            var wide = t.isWide
            // implicit concatenation of adjacent string literals
            while cur.kind == .string { s += cur.text; wide = wide || cur.isWide; pos += 1 }
            return .str(s, wide: wide, codePage: t.codePage)
        case .punct where t.text == "(":
            pos += 1
            let v = try parseExpression()
            guard cur.isPunct(")") else { throw RCError("')' expected", pre.loc(cur)) }
            pos += 1
            return v
        case .ident:
            if let v = RCConstants.value(t.text) { pos += 1; return .num(v, long: false) }
            throw RCError("Undefined identifier '\(t.text)'", pre.loc(t))
        case .eof:
            throw RCError("Unexpected end of script", pre.loc(t))
        default:
            throw RCError("Unexpected '\(t.text)'", pre.loc(t))
        }
    }
}
