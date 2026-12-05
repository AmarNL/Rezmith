import Foundation

public enum DocumentKind: String {
    case pe = "Windows PE file"
    case res = "Compiled resource file"
    case rc = "Resource script"
    case text = "Text file"
    case new = "New"
}

/// An opened file: its resources and enough information to save them back.
public final class ResourceDocument {
    public private(set) var url: URL?
    public private(set) var kind: DocumentKind
    public var resources: ResourceSet
    public private(set) var pe: PEFile?
    public var originalBytes: [UInt8] = []
    public var scriptText: String?          // for .rc/.txt documents: the script/text itself
    public var warnings: [String] = []
    public var isReadOnly = false

    public init() {
        kind = .new
        resources = ResourceSet()
    }

    public init(url: URL) throws {
        self.url = url
        let bytes = [UInt8](try Data(contentsOf: url))
        originalBytes = bytes
        resources = ResourceSet()
        if PEFile.isPE(bytes) {
            kind = .pe
            let p = try PEFile(bytes: bytes)
            pe = p
            let list = try p.readResources()
            resources = ResourceSet(list)
            warnings = p.warnings
            if p.isPacked {
                isReadOnly = true
                warnings.append("This file appears to be packed/compressed. It can be viewed but not modified.")
            }
        } else if RESFile.isRES(bytes) {
            kind = .res
            resources = ResourceSet(try RESFile.read(bytes))
        } else if ["rc", "rc2", "dlg"].contains(url.pathExtension.lowercased()) {
            kind = .rc
            scriptText = RCCompiler.decodeText(bytes)
        } else if bytes.hasPrefix("MZ") {
            throw RHError("'\(url.lastPathComponent)' is a 16-bit or unsupported executable. Only 32bit and 64bit Windows PE files are supported.")
        } else if let (s, _) = detectTextEncoding(bytes, requirePrintable: false), isMostlyPrintable(s) || bytes.isEmpty {
            kind = .text
            scriptText = s
        } else {
            throw RHError("'\(url.lastPathComponent)' is not a recognised resource file (*.exe, *.dll, *.res, *.rc, etc.)")
        }
    }

    /// Compiles the script of an .rc document into `resources`.
    @discardableResult
    public func compileScript(compiler: RCCompiler = RCCompiler()) throws -> CompileResult {
        guard let s = scriptText else { throw RHError("No script to compile") }
        let r = try compiler.compile(text: s, fileName: url?.path ?? "", directory: url?.deletingLastPathComponent(), defaultLanguage: 0)
        resources = r.resources
        return r
    }

    public var displayName: String { url?.lastPathComponent ?? "[ New ]" }

    // MARK: Saving

    public enum SaveFormat { case pe, res, rc }

    public static func format(for url: URL, sourceKind: DocumentKind) -> SaveFormat {
        switch url.pathExtension.lowercased() {
        case "res": return .res
        case "rc", "rc2": return .rc
        default: return sourceKind == .pe ? .pe : (url.pathExtension.isEmpty ? .res : .pe)
        }
    }

    /// Writes the document. Returns warnings. When `backup` is true and the target exists, a "_original" copy is kept.
    @discardableResult
    public func save(to target: URL, format: SaveFormat? = nil, backup: Bool = false) throws -> [String] {
        let fmt = format ?? ResourceDocument.format(for: target, sourceKind: kind)
        var warn: [String] = []
        let data: [UInt8]
        switch fmt {
        case .pe:
            guard let p = pe else { throw RHError("Only resources from a Windows PE file can be saved as an executable. Save as *.res or *.rc instead.") }
            if isReadOnly { throw RHError("This file is packed/compressed and cannot be modified.") }
            data = try p.withResources(resources.items)
            warn += p.warnings
        case .res:
            data = RESFile.write(resources.items)
        case .rc:
            let base = target.deletingPathExtension().lastPathComponent
            let (script, files) = Decompiler.rcFile(resources.items, set: resources, baseName: base)
            let dir = target.deletingLastPathComponent()
            for f in files { try Data(f.data).write(to: dir.appendingPathComponent(f.fileName)) }
            data = Array(script.utf8)
        }
        let fm = FileManager.default
        if backup && fm.fileExists(atPath: target.path) && fmt == .pe {
            let ext = target.pathExtension
            let b = target.deletingPathExtension().appendingPathExtension("").path.dropLast()
            let backupURL = URL(fileURLWithPath: String(b) + "_original" + (ext.isEmpty ? "" : "." + ext))
            if !fm.fileExists(atPath: backupURL.path) { try? fm.copyItem(at: target, to: backupURL) }
        }
        try Data(data).write(to: target, options: .atomic)
        if fmt == .pe, let p = pe, target == url {
            // re-read so subsequent saves use the new layout
            pe = try PEFile(bytes: data)
            _ = p
            originalBytes = data
        }
        if url == nil || (fmt == .res && kind != .pe) { url = target; if fmt == .res { kind = .res } }
        return warn
    }
}

// MARK: - Operations

public enum ResourceOps {
    /// Natural file representation for a single resource (used for "Save resource" / extract).
    public static func exportFile(_ r: Resource, in set: ResourceSet) -> (ext: String, data: [UInt8]) {
        switch r.type.ordinal {
        case RT.groupIcon?: return ("ico", ImageUtil.iconFile(group: r, in: set) ?? [])
        case RT.groupCursor?: return ("cur", ImageUtil.iconFile(group: r, in: set) ?? [])
        case RT.icon?: return ("ico", ImageUtil.iconFile(single: r))
        case RT.cursor?: return ("cur", ImageUtil.iconFile(single: r))
        case RT.bitmap?: return ("bmp", ImageUtil.bmpFile(fromDIB: r.data))
        case RT.aniCursor?, RT.aniIcon?: return ("ani", r.data)
        case RT.manifest?: return ("manifest", r.data)
        case RT.html?: return ("htm", r.data)
        case RT.font?: return ("fnt", r.data)
        case RT.menu?, RT.dialog?, RT.string?, RT.accelerator?, RT.version?, RT.messageTable?, RT.toolbar?, RT.dlgInit?:
            if let s = try? Decompiler.script(for: r, includeLanguage: true) { return ("rc", Array(s.utf8)) }
            return ("bin", r.data)
        default:
            if let k = ImageUtil.detect(r.data) { return (k.fileExtension, r.data) }
            if r.data.hasPrefix("TPF0") { return ("dfm", r.data) }
            if case .text = Decompiler.view(for: r, in: set) { return ("txt", r.data) }
            return ("bin", r.data)
        }
    }

    /// Resources needed to export `list` as a self-contained set (adds icon/cursor images of groups).
    public static func withGroupMembers(_ list: [Resource], from set: ResourceSet) -> [Resource] {
        var out: [Resource] = []
        var keys = Set<ResourceKey>()
        func push(_ r: Resource) { if !keys.contains(r.key) { keys.insert(r.key); out.append(r) } }
        for r in list {
            if let t = r.type.ordinal, t == RT.groupIcon || t == RT.groupCursor {
                let mt: UInt16 = t == RT.groupIcon ? RT.icon : RT.cursor
                for id in GroupIconDir.memberIDs(r.data) {
                    if let m = set.get(type: .ordinal(mt), name: .ordinal(id), lang: r.lang) ?? set.get(type: .ordinal(mt), name: .ordinal(id)) {
                        push(m)
                    }
                }
            }
            push(r)
        }
        return out
    }

    /// Loads resources from a container file (.res, .exe, .dll, .mui, .rc).
    public static func loadContainer(_ url: URL, compiler: RCCompiler = RCCompiler()) throws -> ResourceSet? {
        let ext = url.pathExtension.lowercased()
        if ["rc", "rc2", "dlg"].contains(ext) {
            return try compiler.compile(file: url).resources
        }
        let bytes = [UInt8](try Data(contentsOf: url))
        if RESFile.isRES(bytes) { return ResourceSet(try RESFile.read(bytes)) }
        if PEFile.isPE(bytes) { return ResourceSet(try PEFile(bytes: bytes).readResources()) }
        return nil
    }

    /// Merges resources from `source` that match `mask` into `target`. Icon/cursor groups are renumbered as needed.
    /// Returns the keys that were added/replaced.
    @discardableResult
    public static func merge(_ source: ResourceSet, mask: ResourceMask = .all, into target: ResourceSet, mode: AddMode,
                             overrideLanguage: UInt16? = nil) throws -> [ResourceKey] {
        var added: [ResourceKey] = []
        let groups = source.items.filter { ($0.type == .ordinal(RT.groupIcon) || $0.type == .ordinal(RT.groupCursor)) && mask.matches($0) }
        var memberKeys = Set<String>()
        for g in groups {
            let mt: UInt16 = g.type == .ordinal(RT.groupIcon) ? RT.icon : RT.cursor
            for id in GroupIconDir.memberIDs(g.data) { memberKeys.insert("\(mt):\(id):\(g.lang)") }
        }
        for g in groups {
            guard let file = ImageUtil.iconFile(group: g, in: source) else { continue }
            let lang = overrideLanguage ?? g.lang
            if try ImageUtil.addIconGroup(file: file, name: g.name, lang: lang, to: target, mode: mode) {
                added.append(ResourceKey(type: g.type, name: g.name, lang: lang))
            }
        }
        for var r in source.items where mask.matches(r) {
            if r.type == .ordinal(RT.groupIcon) || r.type == .ordinal(RT.groupCursor) { continue }
            if let t = r.type.ordinal, t == RT.icon || t == RT.cursor, let id = r.name.ordinal,
               memberKeys.contains("\(t):\(id):\(r.lang)") { continue }
            if let l = overrideLanguage { r.lang = l }
            if try target.add(r, mode: mode) { added.append(r.key) }
        }
        return added
    }

    /// Adds a single file (image, binary, .res, .rc, .exe ...) to `target`.
    /// For container files, the mask filters the source resources. For other files, type & name are required.
    @discardableResult
    public static func addFile(_ url: URL, mask: ResourceMask, to target: ResourceSet, mode: AddMode,
                               compiler: RCCompiler = RCCompiler(), mustExist: Bool = false) throws -> [ResourceKey] {
        if let container = try loadContainer(url, compiler: compiler) {
            if mustExist {
                // modify: only replace existing resources
                let filtered = ResourceSet(container.items.filter { r in target.get(type: r.type, name: r.name, lang: r.lang) != nil || r.type.ordinal == RT.icon || r.type.ordinal == RT.cursor })
                return try merge(filtered, mask: mask, into: target, mode: .addOverwrite)
            }
            return try merge(container, mask: mask, into: target, mode: mode)
        }
        guard let type = mask.type, let name = mask.name else {
            throw RHError("Both resource type and resource name must be specified")
        }
        let data = [UInt8](try Data(contentsOf: url))
        var langs: [UInt16]
        if let l = mask.lang { langs = [l] }
        else {
            let existing = target.items.filter { $0.type.matches(type) && $0.name.matches(name) }.map { $0.lang }
            langs = existing.isEmpty ? [0] : existing
        }
        if mustExist {
            let existing = target.items.filter { $0.type.matches(type) && $0.name.matches(name) && langs.contains($0.lang) }
            if existing.isEmpty { throw RHError("Resource \(RT.keyword(type)),\(name),\(mask.lang.map(String.init) ?? "") does not exist") }
        }
        var added: [ResourceKey] = []
        let ext = url.pathExtension.lowercased()
        for lang in langs {
            switch type.ordinal {
            case RT.groupIcon?, RT.icon?, RT.groupCursor?, RT.cursor?:
                guard ImageUtil.detect(data) == .ico || ImageUtil.detect(data) == .cur else {
                    throw RHError("Inappropriate file extension for this resource type (an .ico or .cur file is required)")
                }
                if try ImageUtil.addIconGroup(file: data, name: name, lang: lang, to: target, mode: mode) {
                    let isCur = ImageUtil.detect(data) == .cur
                    added.append(ResourceKey(type: .ordinal(isCur ? RT.groupCursor : RT.groupIcon), name: name, lang: lang))
                }
            case RT.bitmap?:
                guard ext == "bmp" || ImageUtil.detect(data) == .bmp else {
                    throw RHError("Inappropriate file extension for this resource type (a .bmp file is required)")
                }
                let dib = try ImageUtil.dib(fromBMPFile: data)
                if try target.add(Resource(type: type, name: name, lang: lang, data: dib), mode: mode) {
                    added.append(ResourceKey(type: type, name: name, lang: lang))
                }
            case RT.menu?, RT.dialog?, RT.string?, RT.accelerator?, RT.version?, RT.messageTable?:
                if ext == "rc" || ext == "txt" {
                    let r = try compiler.compile(file: url, defaultLanguage: lang)
                    added += try merge(r.resources, mask: ResourceMask(type: type), into: target, mode: mode)
                } else {
                    if try target.add(Resource(type: type, name: name, lang: lang, data: data), mode: mode) {
                        added.append(ResourceKey(type: type, name: name, lang: lang))
                    }
                }
            default:
                if try target.add(Resource(type: type, name: name, lang: lang, data: data), mode: mode) {
                    added.append(ResourceKey(type: type, name: name, lang: lang))
                }
            }
        }
        return added
    }

    /// Extracts resources matching a mask. `target` may be a folder, an .rc, a .res, or a single file.
    @discardableResult
    public static func extract(from set: ResourceSet, mask: ResourceMask, to target: URL) throws -> [String] {
        var matches = set.matching(mask)
        // When extracting groups, don't separately export their images.
        let hasGroups = matches.contains { $0.type == .ordinal(RT.groupIcon) || $0.type == .ordinal(RT.groupCursor) }
        if hasGroups && mask.type != nil {
            matches = matches.filter { $0.type != .ordinal(RT.icon) && $0.type != .ordinal(RT.cursor) }
        }
        guard !matches.isEmpty else { throw RHError("No resources match the mask '\(mask)'") }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        let exists = fm.fileExists(atPath: target.path, isDirectory: &isDir)
        let ext = target.pathExtension.lowercased()
        var written: [String] = []
        if (exists && isDir.boolValue) || (!exists && ext.isEmpty) || target.hasDirectoryPath {
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
            var used = Set<String>()
            let multiLang = Set(matches.map { $0.lang }).count > 1
            for r in matches {
                let (e, data) = exportFile(r, in: set)
                var base = r.name.fileSafe + (multiLang ? "_\(r.lang)" : "")
                if mask.type == nil { base = RT.displayName(r.type).replacingOccurrences(of: " ", with: "") + "_" + base }
                var fn = base + "." + e
                var i = 2
                while used.contains(fn.lowercased()) { fn = base + "_\(i)." + e; i += 1 }
                used.insert(fn.lowercased())
                try Data(data).write(to: target.appendingPathComponent(fn))
                written.append(fn)
            }
            return written
        }
        switch ext {
        case "rc", "rc2":
            let (script, files) = Decompiler.rcFile(matches, set: set, baseName: target.deletingPathExtension().lastPathComponent)
            let dir = target.deletingLastPathComponent()
            for f in files { try Data(f.data).write(to: dir.appendingPathComponent(f.fileName)); written.append(f.fileName) }
            try Data(script.utf8).write(to: target)
            written.append(target.lastPathComponent)
        case "res":
            try Data(RESFile.write(withGroupMembers(matches, from: set))).write(to: target)
            written.append(target.lastPathComponent)
        default:
            if matches.count > 1 { throw RHError("Multiple resources can only be extracted to RES or RC files (or a folder)!") }
            let r = matches[0]
            let data = ext == "bin" ? r.data : exportFile(r, in: set).data
            try Data(data).write(to: target)
            written.append(target.lastPathComponent)
        }
        return written
    }
}
