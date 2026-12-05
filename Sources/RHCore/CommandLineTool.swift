import Foundation

/// Implements Resource Hacker's command-line switches and script files.
public final class RHCommandLine {
    public static let version = "5.2.8-mac"

    static let switches = ["open", "save", "resource", "action", "mask", "log", "script", "help"]

    /// True when the arguments look like a command-line request (rather than files to open in the GUI).
    public static func isCommandLineInvocation(_ args: [String]) -> Bool {
        args.contains { a in
            guard a.hasPrefix("-") && a.count > 1 else { return false }
            return matchSwitch(String(a.dropFirst())) != nil
        }
    }

    static func matchSwitch(_ s: String) -> String? {
        let l = s.lowercased()
        if l == "script" { return "script" }
        if l.isEmpty { return nil }
        for sw in switches where sw != "script" && sw.hasPrefix(l) { return sw }
        return nil
    }

    // MARK: Logging

    final class Log {
        var lines: [String] = []
        var toConsole = false
        var file: URL?
        var silent = false
        func add(_ s: String) {
            lines.append(s)
            if toConsole { print(s) }
        }
        func flush() {
            guard let f = file, !silent else { return }
            let text = lines.joined(separator: "\n") + "\n"
            try? Data(text.utf8).write(to: f)
        }
    }

    static func configureLog(_ log: Log, _ value: String?) {
        switch value?.uppercased() {
        case nil:
            log.file = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("resourcehacker.log")
        case "CONSOLE"?, "CON"?:
            log.toConsole = true
        case "NUL"?, "NULL"?, "NONE"?:
            log.silent = true
        default:
            log.file = url(value!)
        }
    }

    static func url(_ path: String, base: URL? = nil) -> URL {
        var p = path.trimmingCharacters(in: .whitespaces)
        if p.hasPrefix("\"") && p.hasSuffix("\"") && p.count >= 2 { p = String(p.dropFirst().dropLast()) }
        p = p.replacingOccurrences(of: "\\", with: "/")
        if p.hasPrefix("~") { p = (p as NSString).expandingTildeInPath }
        if p.hasPrefix("/") { return URL(fileURLWithPath: p) }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let candidate = cwd.appendingPathComponent(p).standardizedFileURL
        if let b = base, !FileManager.default.fileExists(atPath: candidate.path) {
            let alt = b.appendingPathComponent(p).standardizedFileURL
            if FileManager.default.fileExists(atPath: alt.path) { return alt }
        }
        return candidate
    }

    static func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "dd MMM yyyy, HH:mm:ss"
        return "[" + f.string(from: Date()) + "]"
    }

    // MARK: Entry point

    public static func run(_ args: [String]) -> Int32 {
        // group args into switch -> value
        var params: [String: String] = [:]
        var current: String? = nil
        var order: [String] = []
        for a in args {
            if a.hasPrefix("-") && a.count > 1, let sw = matchSwitch(String(a.dropFirst())) {
                current = sw
                if params[sw] == nil { params[sw] = ""; order.append(sw) }
                continue
            }
            guard let c = current else { continue }
            params[c] = params[c]!.isEmpty ? a : params[c]! + " " + a
        }
        let log = Log()

        if let h = params["help"] {
            log.toConsole = true
            switch h.lowercased() {
            case "commandline", "command-line", "cmdline": log.add(Help.commandLine)
            case "script", "scripts": log.add(Help.script)
            default: log.add(Help.main)
            }
            return 0
        }

        if let s = params["script"] {
            return runScript(url(s))
        }

        configureLog(log, params["log"].flatMap { $0.isEmpty ? nil : $0 })
        log.add(timestamp())
        log.add("")
        log.add("Current Directory:\n\(FileManager.default.currentDirectoryPath)")
        log.add("")
        log.add("Commandline:\n" + args.map { $0.contains(" ") ? "\"\($0)\"" : $0 }.joined(separator: " "))
        log.add("")
        defer { log.flush() }

        guard let open = params["open"], !open.isEmpty else {
            log.add("Error: No file was specified with the -open switch.")
            return 1
        }
        let actionText = (params["action"] ?? "").trimmingCharacters(in: .whitespaces)
        guard !actionText.isEmpty else {
            log.add("Error: No action was specified with the -action switch.")
            return 1
        }
        let openURL = url(open)
        let saveURL = params["save"].flatMap { $0.isEmpty ? nil : url($0) }
        let resURL = params["resource"].flatMap { $0.isEmpty ? nil : url($0) }
        log.add("Open    : \(openURL.path)")
        if let s = saveURL { log.add("Save    : \(s.path)") }
        if let r = resURL { log.add("Resource: \(r.path)") }
        log.add("")

        do {
            let mask = try ResourceMask.parse(params["mask"] ?? ",,")
            let ok = try perform(action: actionText, open: openURL, save: saveURL, resource: resURL, mask: mask, log: log)
            log.add("")
            log.add(ok ? "Success!" : "Failed!")
            return ok ? 0 : 1
        } catch {
            log.add("Error: \(error)")
            log.add("")
            log.add("Failed!")
            return 1
        }
    }

    static func parseAction(_ s: String) throws -> (String, UInt16?) {
        let l = s.lowercased().replacingOccurrences(of: " ", with: "")
        if l.hasPrefix("changelanguage") {
            guard let open = l.firstIndex(of: "("), let close = l.firstIndex(of: ")"), open < close,
                  let n = parseInteger(String(l[l.index(after: open)..<close])), n >= 0, n <= 0xFFFF else {
                throw RHError("Invalid changelanguage action - expected changelanguage(langID)")
            }
            return ("changelanguage", UInt16(n))
        }
        return (l, nil)
    }

    static func perform(action: String, open: URL, save: URL?, resource: URL?, mask: ResourceMask, log: Log) throws -> Bool {
        let (act, langArg) = try parseAction(action)
        let compiler = RCCompiler()
        if act == "compile" {
            let r = try compiler.compile(file: open)
            for w in r.warnings { log.add("Warning: \(w)") }
            let target = save ?? open.deletingPathExtension().appendingPathExtension("res")
            let doc = ResourceDocument()
            doc.resources = r.resources
            try doc.save(to: target, format: target.pathExtension.lowercased() == "rc" ? .rc : .res)
            log.add("Compiled: \(open.lastPathComponent) -> \(target.lastPathComponent) (\(r.resources.count) resources)")
            return true
        }
        let doc = try ResourceDocument(url: open)
        if doc.kind == .rc { try doc.compileScript(compiler: compiler) }
        if doc.kind == .text { throw RHError("'\(open.lastPathComponent)' does not contain resources") }
        for w in doc.warnings { log.add("Warning: \(w)") }

        var modified = false
        switch act {
        case "add", "addoverwrite", "addskip", "modify":
            guard let res = resource else { throw RHError("No resource file was specified with the -resource switch") }
            let mode: AddMode = act == "add" ? .add : (act == "addskip" ? .addSkip : .addOverwrite)
            let keys = try ResourceOps.addFile(res, mask: mask, to: doc.resources, mode: mode, compiler: compiler, mustExist: act == "modify")
            if keys.isEmpty { log.add(act == "addskip" ? "Skipped: resource already exists" : "No resources were added") }
            for k in keys { log.add((act == "modify" ? "Modified: " : "Added: ") + k.description) }
            modified = !keys.isEmpty
        case "delete":
            let victims = doc.resources.matching(mask)
            let n = doc.resources.remove(matching: mask)
            for v in victims { log.add("Deleted: \(v.key)") }
            if n == 0 { log.add("No resources match the mask '\(mask)'") }
            modified = n > 0
        case "extract":
            guard let target = save else { throw RHError("No target was specified with the -save switch") }
            let files = try ResourceOps.extract(from: doc.resources, mask: mask, to: target)
            for f in files { log.add("Extracted: \(f)") }
            return true
        case "changelanguage":
            doc.resources.changeAllLanguages(to: langArg!)
            log.add("Changed language of all resources to \(langArg!)")
            modified = true
        default:
            throw RHError("Unknown action '\(action)'")
        }
        if modified || save != nil {
            let target = save ?? open
            if save == nil { log.add("Warning: no -save target was given; the opened file will be overwritten") }
            let warnings = try doc.save(to: target)
            for w in warnings { log.add("Warning: \(w)") }
            log.add("Saved: \(target.path)")
        }
        return true
    }

    // MARK: Scripts

    public static func runScript(_ scriptURL: URL) -> Int32 {
        let log = Log()
        guard let text = try? RCCompiler.readTextFile(scriptURL) else {
            print("Error: cannot read script file '\(scriptURL.path)'")
            return 1
        }
        let base = scriptURL.deletingLastPathComponent()
        var section = ""
        var openPath: String?, savePath: String?, logPath: String?
        var commands: [(Int, String)] = []
        for (i, rawLine) in text.components(separatedBy: .newlines).enumerated() {
            var line = rawLine
            if let r = line.range(of: "//") {
                // keep '//' inside quotes
                let before = line[..<r.lowerBound]
                if before.filter({ $0 == "\"" }).count % 2 == 0 { line = String(before) }
            }
            line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") { section = line.uppercased(); continue }
            if section == "[FILENAMES]" {
                guard let eq = line.firstIndex(of: "=") else { continue }
                let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
                let val = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                switch key {
                case "open", "exe": openPath = val
                case "save", "saveas": savePath = val
                case "log": logPath = val
                default: break
                }
            } else if section == "[COMMANDS]" {
                commands.append((i + 1, line))
            }
        }
        configureLog(log, logPath.flatMap { $0.isEmpty ? nil : $0 })
        defer { log.flush() }
        log.add(timestamp())
        log.add("")
        log.add("Script: \(scriptURL.path)")
        log.add("")
        guard let op = openPath else { log.add("Error: no Open= filename in the [FILENAMES] section"); log.add("Failed!"); return 1 }
        let openURL = url(op, base: base)
        let saveURL = savePath.flatMap { $0.isEmpty ? nil : url($0, base: base) }
        log.add("Open    : \(openURL.path)")
        if let s = saveURL { log.add("Save    : \(s.path)") }
        log.add("")
        do {
            let compiler = RCCompiler()
            let doc = try ResourceDocument(url: openURL)
            if doc.kind == .rc { try doc.compileScript(compiler: compiler) }
            var modified = false
            for (lineNo, cmd) in commands {
                do {
                    modified = try runScriptCommand(cmd, doc: doc, base: base, compiler: compiler, log: log) || modified
                } catch {
                    log.add("Error (line \(lineNo)): \(cmd)\n  \(error)")
                    log.add("")
                    log.add("Failed!")
                    return 1
                }
            }
            if modified {
                let target = saveURL ?? openURL
                let w = try doc.save(to: target)
                for x in w { log.add("Warning: \(x)") }
                log.add("Saved: \(target.path)")
            }
            log.add("")
            log.add("Success!")
            return 0
        } catch {
            log.add("Error: \(error)")
            log.add("Failed!")
            return 1
        }
    }

    static func splitFirstArg(_ s: String) -> (String, String) {
        var inQ = false
        for (i, c) in s.enumerated() {
            if c == "\"" { inQ.toggle() }
            if c == "," && !inQ {
                let idx = s.index(s.startIndex, offsetBy: i)
                return (String(s[..<idx]).trimmingCharacters(in: .whitespaces), String(s[s.index(after: idx)...]).trimmingCharacters(in: .whitespaces))
            }
        }
        return (s.trimmingCharacters(in: .whitespaces), "")
    }

    static func runScriptCommand(_ line: String, doc: ResourceDocument, base: URL, compiler: RCCompiler, log: Log) throws -> Bool {
        guard line.hasPrefix("-") else { throw RHError("Commands must start with '-'") }
        let body = String(line.dropFirst())
        let nameEnd = body.firstIndex(where: { !$0.isLetter }) ?? body.endIndex
        let name = body[..<nameEnd].lowercased()
        let rest = String(body[nameEnd...]).trimmingCharacters(in: .whitespaces)
        switch name {
        case "add", "addoverwrite", "addskip", "modify":
            let (file, maskText) = splitFirstArg(rest)
            let mask = try ResourceMask.parse(maskText.isEmpty ? ",," : maskText)
            let mode: AddMode = name == "add" ? .add : (name == "addskip" ? .addSkip : .addOverwrite)
            let keys = try ResourceOps.addFile(url(file, base: base), mask: mask, to: doc.resources, mode: mode, compiler: compiler, mustExist: name == "modify")
            for k in keys { log.add((name == "modify" ? "Modified: " : "Added: ") + k.description) }
            if keys.isEmpty { log.add("Nothing added: \(line)") }
            return !keys.isEmpty
        case "delete":
            let mask = try ResourceMask.parse(rest.isEmpty ? ",," : rest)
            let victims = doc.resources.matching(mask)
            let n = doc.resources.remove(matching: mask)
            for v in victims { log.add("Deleted: \(v.key)") }
            return n > 0
        case "extract":
            let (file, maskText) = splitFirstArg(rest)
            let mask = try ResourceMask.parse(maskText.isEmpty ? ",," : maskText)
            for f in try ResourceOps.extract(from: doc.resources, mask: mask, to: url(file, base: base)) { log.add("Extracted: \(f)") }
            return false
        case "changelanguage":
            let (_, l) = try parseAction("changelanguage" + rest)
            doc.resources.changeAllLanguages(to: l!)
            log.add("Changed language of all resources to \(l!)")
            return true
        default:
            throw RHError("Unknown command '-\(name)'")
        }
    }
}

public enum Help {
    public static let main = """
    ==================================
    Resource Hacker Command Line Help:
    ==================================

    -help             : displays these abbreviated help instructions.
    -help commandline : displays help for single commandline instructions
    -help script      : displays help for script file instructions.
    """

    public static let commandLine = """
    ====================================
    Resource Hacker Command Line Syntax:
    ====================================

    Switch     Parameter
    =========  ====================================================================
    -open    : filename - the file to be modified or read.
               Windows PE file (*.exe, *.dll etc) or resource file (*.res or *.rc)
    -save    : filename - the name of the modified or newly created file, or the
               folder/file that extracted resources are saved to.
    -resource: filename - contains a resource being added to the opened file.
    -action  : action to be performed on the opened file
               add            - add a resource, fails if it already exists
               addoverwrite   - add a resource, overwrites if it already exists
               addskip        - add a resource, skips if it already exists
               compile        - compiles a resource script (*.rc) to *.res
               delete         - delete resource(s)
               extract        - extract resource(s)
               modify         - modify (replace) an existing resource
               changelanguage(langID) - changes the language of ALL resources
    -mask    : resource mask - Type,Name,Language
               commas are mandatory but each of type, name & language are optional
    -log     : filename or CONSOLE or NUL (CONSOLE can be abbreviated to CON)
               optional - if omitted, defaults to resourcehacker.log
    -script  : filename - a multi-command script file, NOT a resource script
               (see -help script). Other switches are ignored.
    -help    : options - commandline or script (always written to the console)
    =========  ====================================================================

    Notes:
    1. Switch identifiers (except -script) may be abbreviated to one char (eg -res or -r).
    2. Switch instructions do not have to be in any particular order.
    3. File names that contain spaces must be enclosed within double quotes.

    Examples:
      reshacker -open resources.rc -save resources.res -action compile -log NUL
      reshacker -open old.exe -save new.exe -action addskip -res my.ico -mask ICONGROUP,MAINICON,
      reshacker -open source.exe -save ./icons -action extract -mask ICONGROUP,, -log CON
      reshacker -open source.exe -save dialogs.rc -action extract -mask DIALOG,,
      reshacker -script myscript.txt
    """

    public static let script = """
    ====================================
    Resource Hacker Script Syntax:
    ====================================

    reshacker -script filename

    A script file is a text file with the following layout:

      //comments are preceded by double slashes
      [FILENAMES]
      Open=
      Save=
      Log=

      [COMMANDS]
      //one or more of the following commands ...
      -add          ResourceSrc, ResourceMask
      -addskip      ResourceSrc, ResourceMask
      -addoverwrite ResourceSrc, ResourceMask
      -modify       ResourceSrc, ResourceMask
      -extract      ResourceTgt, ResourceMask
      -delete       ResourceMask
      -changelanguage(langID)

    Notes:
      Filenames that include spaces must be enclosed within double quotes.
      ResourceMask format is Type,Name,Language - each part is optional but both
      commas are required. 'Type' may be an integer, a predefined type name
      (eg ICONGROUP, BITMAP, DIALOG, MENU, STRINGTABLE, VERSIONINFO, RCDATA ...)
      or a custom type name in double quotes. 'Language' must be an integer.
      Exe= and SaveAs= are accepted as aliases for Open= and Save=.

    Example:
      [FILENAMES]
      Open = MyProg.exe
      Save = MyProg_Rus.exe
      Log  = CONSOLE
      [COMMANDS]
      -delete  MENU,,0
      -delete  DIALOG,,0
      -add     MyProg_Rus.res, MENU,,
      -add     MyProg_Rus.res, DIALOG,,
      -changelanguage(1049)
    """
}
