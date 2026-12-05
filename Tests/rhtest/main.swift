import Foundation
import RezmithCore

// Round-trip self tests. Usage: rhtest <file.exe|dll|res> ...
var failures = 0
var checks = 0
func check(_ ok: Bool, _ msg: @autoclosure () -> String) {
    checks += 1
    if !ok { failures += 1; print("FAIL: " + msg()) }
}

func firstDiff(_ a: [UInt8], _ b: [UInt8]) -> String {
    let n = min(a.count, b.count)
    for i in 0..<n where a[i] != b[i] { return "offset \(i): \(a[i]) vs \(b[i]) (sizes \(a.count)/\(b.count))" }
    return "sizes \(a.count)/\(b.count)"
}

for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    print("== \(url.lastPathComponent)")
    let doc: ResourceDocument
    do { doc = try ResourceDocument(url: url) } catch { print("open failed: \(error)"); failures += 1; continue }
    if doc.kind == .rc { do { try doc.compileScript() } catch { print("compile failed: \(error)"); failures += 1; continue } }
    let set = doc.resources
    print("   \(set.count) resources, types: \(set.types.map { RT.displayName($0) }.joined(separator: ", "))")
    let compiler = RCCompiler()
    var scripted = 0, dfms = 0
    for r in set.items {
        let v = Decompiler.view(for: r, in: set)
        switch v {
        case .script(let s):
            scripted += 1
            do {
                let res = try compiler.compile(text: s, defaultLanguage: r.lang)
                guard let out = res.resources.get(r.key) else {
                    check(false, "\(r.key): recompiled resource missing; got \(res.resources.items.map { $0.key })"); continue
                }
                var expected = r.data
                if r.type == .ordinal(RT.string) || r.type == .ordinal(RT.version) || r.type == .ordinal(RT.messageTable) {
                    // compare via decompiled text (padding / layout may legitimately differ)
                    let s2 = try Decompiler.script(for: out, includeLanguage: true)
                    check(s2 == s, "\(r.key): script round trip differs\n--- original\n\(s)\n--- recompiled\n\(s2)")
                    continue
                }
                if r.type == .ordinal(RT.dialog) || r.type == .ordinal(RT.menu) {
                    // trailing padding may differ
                    while expected.count > out.data.count && expected.last == 0 { expected.removeLast() }
                }
                check(out.data == expected, "\(r.key): binary differs after round trip: \(firstDiff(expected, out.data))\n\(s)")
            } catch {
                check(false, "\(r.key): compile error \(error)\n\(s)")
            }
        case .dfm(let text):
            dfms += 1
            do {
                let bin = try DFM.textToBinary(text, utf8Strings: DFM.usesUTF8Strings(r.data))
                let text2 = try DFM.binaryToText(bin)
                check(text2 == text, "\(r.key): DFM text round trip differs")
                if bin != r.data { print("   note: \(r.key) DFM binary differs (\(firstDiff(r.data, bin)))") }
            } catch { check(false, "\(r.key): DFM error \(error)") }
        default: break
        }
    }
    print("   scripts: \(scripted), forms: \(dfms)")

    // RES round trip
    let resBytes = RESFile.write(set.items)
    if let back = try? RESFile.read(resBytes) {
        check(back == set.items.map { var x = $0; x.codePage = 0; return x }, "RES round trip differs")
    } else { check(false, "RES read failed") }

    // PE rewrite
    if doc.kind == .pe, let pe = doc.pe {
        do {
            let rewritten = try pe.withResources(set.items)
            let pe2 = try PEFile(bytes: rewritten)
            let items2 = ResourceSet(try pe2.readResources()).items
            check(items2 == set.items, "PE rewrite: resources differ")
            // add a resource and delete one
            let s2 = set.copy()
            try s2.add(Resource(type: .name("TEST"), name: .ordinal(1), lang: 1033, data: Array("hello world".utf8)), mode: .add)
            let big = Resource(type: .ordinal(RT.rcdata), name: .name("BIG"), lang: 0, data: [UInt8](repeating: 7, count: 300_000))
            try s2.add(big, mode: .add)
            let rewritten2 = try pe.withResources(s2.items)
            let items3 = ResourceSet(try PEFile(bytes: rewritten2).readResources()).items
            check(items3 == s2.items, "PE rewrite after add: resources differ")
            print("   PE rewrite ok (\(pe.bytes.count) -> \(rewritten.count) / \(rewritten2.count) bytes), warnings: \(pe.warnings)")
        } catch { check(false, "PE rewrite error \(error)") }
    }

    // Export to RC and recompile
    if set.isEmpty { continue }
    let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("rhtest_\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let rcURL = tmp.appendingPathComponent("all.rc")
    do {
        _ = try ResourceOps.extract(from: set, mask: .all, to: rcURL)
        let res = try compiler.compile(file: rcURL)
        var missing: [String] = []
        for r in set.items where r.type != .ordinal(RT.icon) && r.type != .ordinal(RT.cursor) {
            guard let o = res.resources.get(r.key) else {
                if r.type == .ordinal(RT.icon) || r.type == .ordinal(RT.cursor) { continue }
                missing.append(r.key.description); continue
            }
            if r.type == .ordinal(RT.groupIcon) || r.type == .ordinal(RT.groupCursor) {
                // compare as icon files
                let a = ImageUtil.iconFile(group: r, in: set), b = ImageUtil.iconFile(group: o, in: res.resources)
                check(a == b, "\(r.key): icon group differs after RC export/import")
            } else if [RT.string, RT.version, RT.messageTable, RT.dialog, RT.menu].contains(r.type.ordinal ?? 0) {
                let a = try? Decompiler.script(for: r, includeLanguage: true), b = try? Decompiler.script(for: o, includeLanguage: true)
                check(a == b, "\(r.key): differs after RC export/import")
            } else {
                check(o.data == r.data, "\(r.key): data differs after RC export/import: \(firstDiff(r.data, o.data))")
            }
        }
        check(missing.isEmpty, "RC export/import missing: \(missing)")
    } catch { check(false, "RC export/import error: \(error)") }
    try? FileManager.default.removeItem(at: tmp)
}
print("\(checks) checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
