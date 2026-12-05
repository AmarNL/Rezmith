import Foundation

/// Minimal PE (Portable Executable) reader/writer focused on the resource section.
public final class PEFile {
    public struct Section {
        public var name: String
        public var virtualSize: UInt32
        public var virtualAddress: UInt32
        public var sizeOfRawData: UInt32
        public var pointerToRawData: UInt32
        public var characteristics: UInt32
        var headerOffset: Int
    }

    public private(set) var bytes: [UInt8]
    public let peOffset: Int
    public let is64: Bool
    public let machine: UInt16
    public private(set) var sections: [Section]
    let optOffset: Int
    let sizeOfOptionalHeader: Int
    let dataDirOffset: Int
    let numberOfRvaAndSizes: Int
    public let isPacked: Bool
    public var warnings: [String] = []

    public static func isPE(_ b: [UInt8]) -> Bool {
        guard b.count > 0x40, b[0] == 0x4D, b[1] == 0x5A else { return false }
        let o = Int(ByteReader.u32(b, 0x3C))
        return o > 0 && o + 4 < b.count && b[o] == 0x50 && b[o + 1] == 0x45 && b[o + 2] == 0 && b[o + 3] == 0
    }

    public init(bytes: [UInt8]) throws {
        guard PEFile.isPE(bytes) else { throw RHError("Not a valid 32bit or 64bit Windows PE file") }
        self.bytes = bytes
        peOffset = Int(ByteReader.u32(bytes, 0x3C))
        machine = ByteReader.u16(bytes, peOffset + 4)
        let nsec = Int(ByteReader.u16(bytes, peOffset + 6))
        sizeOfOptionalHeader = Int(ByteReader.u16(bytes, peOffset + 20))
        optOffset = peOffset + 24
        let magic = ByteReader.u16(bytes, optOffset)
        switch magic {
        case 0x10B: is64 = false
        case 0x20B: is64 = true
        default: throw RHError("Unsupported PE optional header (magic 0x\(String(magic, radix: 16)))")
        }
        numberOfRvaAndSizes = Int(ByteReader.u32(bytes, optOffset + (is64 ? 108 : 92)))
        dataDirOffset = optOffset + (is64 ? 112 : 96)
        var secs: [Section] = []
        let secTable = optOffset + sizeOfOptionalHeader
        for i in 0..<nsec {
            let o = secTable + i * 40
            guard o + 40 <= bytes.count else { throw RHError("Corrupt section table") }
            let nameBytes = bytes[o..<o + 8].prefix { $0 != 0 }
            secs.append(Section(
                name: String(decoding: nameBytes, as: UTF8.self),
                virtualSize: ByteReader.u32(bytes, o + 8),
                virtualAddress: ByteReader.u32(bytes, o + 12),
                sizeOfRawData: ByteReader.u32(bytes, o + 16),
                pointerToRawData: ByteReader.u32(bytes, o + 20),
                characteristics: ByteReader.u32(bytes, o + 36),
                headerOffset: o))
        }
        sections = secs
        isPacked = secs.contains { s in
            let n = s.name.uppercased()
            return n.hasPrefix("UPX") || n == ".ASPACK" || n == ".PETITE" || n == "PEC2" || n == ".MPRESS1" || n == ".NSP0"
        }
    }

    public convenience init(url: URL) throws {
        try self.init(bytes: [UInt8](try Data(contentsOf: url)))
    }

    public var fileAlignment: Int { Int(ByteReader.u32(bytes, optOffset + 36)) }
    public var sectionAlignment: Int { Int(ByteReader.u32(bytes, optOffset + 32)) }
    public var sizeOfHeaders: Int { Int(ByteReader.u32(bytes, optOffset + 60)) }

    public var machineName: String {
        switch machine {
        case 0x14C: return "x86"
        case 0x8664: return "x64"
        case 0x1C0, 0x1C4: return "ARM"
        case 0xAA64: return "ARM64"
        case 0x200: return "IA64"
        default: return "0x" + String(machine, radix: 16)
        }
    }

    public func dataDirectory(_ i: Int) -> (rva: UInt32, size: UInt32) {
        guard i < numberOfRvaAndSizes else { return (0, 0) }
        return (ByteReader.u32(bytes, dataDirOffset + i * 8), ByteReader.u32(bytes, dataDirOffset + i * 8 + 4))
    }

    func setDataDirectory(_ i: Int, rva: UInt32, size: UInt32, in b: inout [UInt8]) {
        guard i < numberOfRvaAndSizes else { return }
        put32(&b, dataDirOffset + i * 8, rva)
        put32(&b, dataDirOffset + i * 8 + 4, size)
    }

    public func rvaToOffset(_ rva: UInt32) -> Int? {
        for s in sections {
            let size = max(s.virtualSize, s.sizeOfRawData)
            if rva >= s.virtualAddress && rva < s.virtualAddress &+ size {
                let off = Int(rva - s.virtualAddress)
                if off >= Int(s.sizeOfRawData) { return nil }
                return Int(s.pointerToRawData) + off
            }
        }
        if Int(rva) < sizeOfHeaders { return Int(rva) }
        return nil
    }

    // MARK: Reading resources

    public func readResources() throws -> [Resource] {
        let dir = dataDirectory(2)
        if dir.rva == 0 || dir.size == 0 { return [] }
        guard let base = rvaToOffset(dir.rva) else { throw RHError("Resource directory is outside the file (packed or compressed file?)") }
        var out: [Resource] = []
        var visited = Set<Int>()

        func readName(_ v: UInt32) -> ResID {
            if v & 0x8000_0000 != 0 {
                let o = base + Int(v & 0x7FFF_FFFF)
                let n = Int(ByteReader.u16(bytes, o))
                var units: [UInt16] = []
                for i in 0..<n {
                    let p = o + 2 + i * 2
                    if p + 2 > bytes.count { break }
                    units.append(ByteReader.u16(bytes, p))
                }
                return .name(String(decoding: units, as: UTF16.self))
            }
            return .ordinal(UInt16(truncatingIfNeeded: v))
        }

        func entries(_ off: Int) throws -> [(ResID, UInt32)] {
            guard off >= 0, off + 16 <= bytes.count else { throw RHError("Corrupt resource directory") }
            if visited.contains(off) { throw RHError("Circular resource directory") }
            visited.insert(off)
            let nNamed = Int(ByteReader.u16(bytes, off + 12)), nId = Int(ByteReader.u16(bytes, off + 14))
            var res: [(ResID, UInt32)] = []
            for i in 0..<(nNamed + nId) {
                let e = off + 16 + i * 8
                guard e + 8 <= bytes.count else { break }
                res.append((readName(ByteReader.u32(bytes, e)), ByteReader.u32(bytes, e + 4)))
            }
            return res
        }

        for (type, t) in try entries(base) where t & 0x8000_0000 != 0 {
            for (name, n) in try entries(base + Int(t & 0x7FFF_FFFF)) {
                if n & 0x8000_0000 == 0 { continue }
                for (langID, l) in try entries(base + Int(n & 0x7FFF_FFFF)) {
                    if l & 0x8000_0000 != 0 { continue }
                    let de = base + Int(l)
                    guard de + 16 <= bytes.count else { continue }
                    let rva = ByteReader.u32(bytes, de), size = Int(ByteReader.u32(bytes, de + 4))
                    let cp = ByteReader.u32(bytes, de + 8)
                    var data: [UInt8] = []
                    if size > 0 {
                        guard let o = rvaToOffset(rva), o + size <= bytes.count else {
                            warnings.append("Resource \(RT.keyword(type)),\(name) data lies outside the file")
                            continue
                        }
                        data = Array(bytes[o..<o + size])
                    }
                    let lang: UInt16 = langID.ordinal ?? 0
                    out.append(Resource(type: type, name: name, lang: lang, data: data, codePage: cp))
                }
            }
        }
        return out
    }

    // MARK: Writing resources

    /// Builds a complete .rsrc section image for the given resources at the given RVA.
    public static func buildResourceSection(_ resources: [Resource], rva: UInt32) -> [UInt8] {
        // Group: type -> name -> lang
        let set = ResourceSet(resources)
        let types = set.types
        struct NameGroup { var name: ResID; var langs: [Resource] }
        var tree: [(ResID, [NameGroup])] = []
        for t in types {
            var groups: [NameGroup] = []
            for r in set.resources(ofType: t) {
                if let i = groups.firstIndex(where: { $0.name.matches(r.name) }) { groups[i].langs.append(r) }
                else { groups.append(NameGroup(name: r.name, langs: [r])) }
            }
            groups.sort { $0.name < $1.name }
            for i in groups.indices { groups[i].langs.sort { $0.lang < $1.lang } }
            tree.append((t, groups))
        }

        func dirSize(_ n: Int) -> Int { 16 + 8 * n }
        // Layout: root dir, type dirs, name dirs, data entries, strings, data.
        var offset = dirSize(tree.count)
        var typeDirOff: [Int] = []
        for (_, groups) in tree { typeDirOff.append(offset); offset += dirSize(groups.count) }
        var nameDirOff: [[Int]] = []
        for (_, groups) in tree {
            var row: [Int] = []
            for g in groups { row.append(offset); offset += dirSize(g.langs.count) }
            nameDirOff.append(row)
        }
        var dataEntryOff: [[[Int]]] = []
        for (_, groups) in tree {
            var row: [[Int]] = []
            for g in groups {
                var r2: [Int] = []
                for _ in g.langs { r2.append(offset); offset += 16 }
                row.append(r2)
            }
            dataEntryOff.append(row)
        }
        // Strings
        var stringOff: [String: Int] = [:]
        var strings = ByteWriter()
        let stringsBase = offset
        func addString(_ s: String) {
            if stringOff[s] != nil { return }
            stringOff[s] = stringsBase + strings.count
            let u = Array(s.utf16)
            strings.u16(UInt16(u.count))
            for c in u { strings.u16(c) }
        }
        for (t, groups) in tree {
            if case .name(let s) = t { addString(s) }
            for g in groups { if case .name(let s) = g.name { addString(s) } }
        }
        offset += strings.count
        offset = alignUp(offset, 8)
        var dataOff: [[[Int]]] = []
        for (_, groups) in tree {
            var row: [[Int]] = []
            for g in groups {
                var r2: [Int] = []
                for r in g.langs { r2.append(offset); offset += r.data.count; offset = alignUp(offset, 8) }
                row.append(r2)
            }
            dataOff.append(row)
        }
        var out = [UInt8](repeating: 0, count: offset)

        func writeDir(_ at: Int, entries: [(ResID, UInt32)]) {
            let named = entries.filter { !$0.0.isOrdinal }.count
            put16(&out, at + 12, UInt16(named))
            put16(&out, at + 14, UInt16(entries.count - named))
            for (i, e) in entries.enumerated() {
                let nameField: UInt32
                switch e.0 {
                case .ordinal(let n): nameField = UInt32(n)
                case .name(let s): nameField = UInt32(stringOff[s]!) | 0x8000_0000
                }
                put32(&out, at + 16 + i * 8, nameField)
                put32(&out, at + 16 + i * 8 + 4, e.1)
            }
        }
        writeDir(0, entries: tree.enumerated().map { ($0.element.0, UInt32(typeDirOff[$0.offset]) | 0x8000_0000) })
        for (ti, (_, groups)) in tree.enumerated() {
            writeDir(typeDirOff[ti], entries: groups.enumerated().map { ($0.element.name, UInt32(nameDirOff[ti][$0.offset]) | 0x8000_0000) })
            for (ni, g) in groups.enumerated() {
                writeDir(nameDirOff[ti][ni], entries: g.langs.enumerated().map { (.ordinal($0.element.lang), UInt32(dataEntryOff[ti][ni][$0.offset])) })
                for (li, r) in g.langs.enumerated() {
                    let de = dataEntryOff[ti][ni][li]
                    put32(&out, de, rva + UInt32(dataOff[ti][ni][li]))
                    put32(&out, de + 4, UInt32(r.data.count))
                    put32(&out, de + 8, r.codePage)
                    let d = dataOff[ti][ni][li]
                    out.replaceSubrange(d..<d + r.data.count, with: r.data)
                }
            }
        }
        out.replaceSubrange(stringsBase..<stringsBase + strings.count, with: strings.data)
        return out
    }

    /// Returns new file bytes with the resource section replaced by `resources`.
    public func withResources(_ resources: [Resource]) throws -> [UInt8] {
        if isPacked { throw RHError("This file appears to be packed/compressed and cannot be modified") }
        var b = bytes
        let fa = max(fileAlignment, 1), sa = max(sectionAlignment, 1)
        var secs = sections
        let rsrcDir = dataDirectory(2)
        var warnings: [String] = []

        // Strip the Authenticode signature (it lives in the overlay and would become invalid).
        let sec = dataDirectory(4)
        var overlayEnd = b.count
        if sec.rva != 0 && sec.size != 0 && Int(sec.rva) + Int(sec.size) <= b.count && Int(sec.rva) >= endOfSections(secs) {
            overlayEnd = Int(sec.rva)
            setDataDirectory(4, rva: 0, size: 0, in: &b)
            warnings.append("The file's digital signature has been removed (it would no longer be valid).")
        }
        let rawEnd = endOfSections(secs)
        let overlay: [UInt8] = rawEnd < overlayEnd ? Array(b[rawEnd..<overlayEnd]) : []

        // Find the section holding the resources.
        var rsrcIndex: Int? = nil
        if rsrcDir.rva != 0 {
            rsrcIndex = secs.firstIndex { $0.virtualAddress == rsrcDir.rva }
        }
        // Sections following rsrc (in VA order) must be movable (only .reloc) for in-place resizing.
        let vaOrder = secs.indices.sorted { secs[$0].virtualAddress < secs[$1].virtualAddress }
        var inPlace = false
        var movable: [Int] = []
        if let ri = rsrcIndex, let pos = vaOrder.firstIndex(of: ri) {
            let after = Array(vaOrder[(pos + 1)...])
            let relocDir = dataDirectory(5)
            let okAfter = after.allSatisfy { i in
                let s = secs[i]
                let isReloc = s.name == ".reloc" && relocDir.rva >= s.virtualAddress && relocDir.rva < s.virtualAddress + max(s.virtualSize, 1)
                return isReloc
            }
            // also must be the last in file-offset order among those
            let rawAfterOK = secs.indices.allSatisfy { i in
                i == ri || after.contains(i) || secs[i].pointerToRawData <= secs[ri].pointerToRawData || secs[i].sizeOfRawData == 0
            }
            if okAfter && rawAfterOK { inPlace = true; movable = after }
        }

        var newSectionAdded = false
        let targetIndex: Int
        if inPlace, let ri = rsrcIndex {
            targetIndex = ri
        } else {
            // Append a new section.
            let secTable = optOffset + sizeOfOptionalHeader
            let newHdr = secTable + secs.count * 40
            let rawStarts: [Int] = secs.filter { $0.sizeOfRawData > 0 }.map { Int($0.pointerToRawData) }
            let firstRaw: Int = rawStarts.min() ?? Int(sizeOfHeaders)
            if newHdr + 40 > min(sizeOfHeaders, firstRaw) {
                throw RHError("There is no room in the PE header for a new resource section")
            }
            // Bound imports often live right after the section table – drop them (they are optional).
            let bound = dataDirectory(11)
            if bound.rva != 0 && Int(bound.rva) < newHdr + 40 {
                setDataDirectory(11, rva: 0, size: 0, in: &b)
            }
            let lastVA = secs.map { alignUp(Int($0.virtualAddress) + Int(max($0.virtualSize, $0.sizeOfRawData)), sa) }.max() ?? alignUp(sizeOfHeaders, sa)
            secs.append(Section(name: rsrcIndex == nil ? ".rsrc" : ".rsrc2", virtualSize: 0, virtualAddress: UInt32(lastVA),
                                sizeOfRawData: 0, pointerToRawData: UInt32(alignUp(rawEnd, fa)),
                                characteristics: 0x4000_0040, headerOffset: newHdr))
            put16(&b, peOffset + 6, UInt16(secs.count))
            targetIndex = secs.count - 1
            newSectionAdded = true
            if rsrcIndex != nil { warnings.append("Resources were moved to a new section (.rsrc2)") }
        }

        // Build new resource data.
        let rva = secs[targetIndex].virtualAddress
        let rsrc = PEFile.buildResourceSection(resources, rva: rva)
        let rawSize = alignUp(rsrc.count, fa)
        let rawPtr = Int(secs[targetIndex].pointerToRawData)

        // Save the bytes of movable sections before truncating.
        var movedData: [(Int, [UInt8])] = []
        for i in movable {
            let s = secs[i]
            let start = Int(s.pointerToRawData), end = min(b.count, start + Int(s.sizeOfRawData))
            movedData.append((i, start < end ? Array(b[start..<end]) : []))
        }

        // Truncate at the resource section and write new data.
        var newFile = Array(b[0..<min(rawPtr, b.count)])
        if newFile.count < rawPtr { newFile += [UInt8](repeating: 0, count: rawPtr - newFile.count) }
        newFile += rsrc
        newFile += [UInt8](repeating: 0, count: rawSize - rsrc.count)
        secs[targetIndex].virtualSize = UInt32(rsrc.count)
        secs[targetIndex].sizeOfRawData = UInt32(rawSize)

        var nextVA = alignUp(Int(rva) + rsrc.count, sa)
        for (i, data) in movedData {
            let oldVA = secs[i].virtualAddress
            secs[i].pointerToRawData = UInt32(newFile.count)
            secs[i].virtualAddress = UInt32(nextVA)
            newFile += data
            newFile += [UInt8](repeating: 0, count: alignUp(data.count, fa) - data.count)
            secs[i].sizeOfRawData = UInt32(alignUp(data.count, fa))
            // Update data directories pointing into the moved section.
            for d in 0..<min(numberOfRvaAndSizes, 16) where d != 4 {
                let dd = dataDirectory(d)
                if dd.rva >= oldVA && dd.rva < oldVA + max(secs[i].virtualSize, 1) {
                    setDataDirectory(d, rva: dd.rva - oldVA + UInt32(nextVA), size: dd.size, in: &newFile)
                }
            }
            nextVA = alignUp(nextVA + Int(max(secs[i].virtualSize, UInt32(data.count))), sa)
        }
        newFile += overlay

        // Write section headers.
        for s in secs {
            let o = s.headerOffset
            var nameBytes = Array(s.name.utf8.prefix(8))
            nameBytes += [UInt8](repeating: 0, count: 8 - nameBytes.count)
            newFile.replaceSubrange(o..<o + 8, with: nameBytes)
            put32(&newFile, o + 8, s.virtualSize)
            put32(&newFile, o + 12, s.virtualAddress)
            put32(&newFile, o + 16, s.sizeOfRawData)
            put32(&newFile, o + 20, s.pointerToRawData)
            if newSectionAdded && o == secs[targetIndex].headerOffset {
                put32(&newFile, o + 24, 0); put32(&newFile, o + 28, 0); put32(&newFile, o + 32, 0)
                put32(&newFile, o + 36, s.characteristics)
            }
        }
        setDataDirectory(2, rva: resources.isEmpty ? 0 : rva, size: resources.isEmpty ? 0 : UInt32(rsrc.count), in: &newFile)

        // SizeOfImage and SizeOfInitializedData
        let sizeOfImage = secs.map { alignUp(Int($0.virtualAddress) + Int(max($0.virtualSize, 1)), sa) }.max() ?? 0
        put32(&newFile, optOffset + 56, UInt32(sizeOfImage))
        let initData = secs.filter { $0.characteristics & 0x40 != 0 }.reduce(0) { $0 + Int($1.sizeOfRawData) }
        put32(&newFile, optOffset + 8, UInt32(truncatingIfNeeded: initData))

        // Checksum
        put32(&newFile, optOffset + 64, 0)
        put32(&newFile, optOffset + 64, PEFile.checksum(newFile, checksumOffset: optOffset + 64))
        self.warnings = warnings
        return newFile
    }

    func endOfSections(_ secs: [Section]) -> Int {
        let e = secs.map { Int($0.pointerToRawData) + Int($0.sizeOfRawData) }.max() ?? sizeOfHeaders
        return min(max(e, sizeOfHeaders), bytes.count)
    }

    public static func checksum(_ b: [UInt8], checksumOffset: Int) -> UInt32 {
        var sum: UInt64 = 0
        var i = 0
        let n = b.count
        while i + 1 < n {
            if i == checksumOffset || i == checksumOffset + 2 { i += 2; continue }
            sum += UInt64(b[i]) | UInt64(b[i + 1]) << 8
            sum = (sum & 0xFFFF) + (sum >> 16)
            i += 2
        }
        if n % 2 == 1 { sum += UInt64(b[n - 1]); sum = (sum & 0xFFFF) + (sum >> 16) }
        sum = (sum & 0xFFFF) + (sum >> 16)
        return UInt32(sum) &+ UInt32(n)
    }
}

@inline(__always) func put16(_ b: inout [UInt8], _ o: Int, _ v: UInt16) {
    b[o] = UInt8(v & 0xFF); b[o + 1] = UInt8(v >> 8)
}
@inline(__always) func put32(_ b: inout [UInt8], _ o: Int, _ v: UInt32) {
    b[o] = UInt8(v & 0xFF); b[o + 1] = UInt8((v >> 8) & 0xFF); b[o + 2] = UInt8((v >> 16) & 0xFF); b[o + 3] = UInt8(v >> 24)
}
