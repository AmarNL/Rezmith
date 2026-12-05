import Foundation

/// 32-bit compiled resource (*.res) file reader/writer.
public enum RESFile {
    public static func isRES(_ b: [UInt8]) -> Bool {
        // The first entry is an empty header: DataSize 0, HeaderSize 32, type/name 0xFFFF 0
        b.count >= 32 && ByteReader.u32(b, 0) == 0 && ByteReader.u32(b, 4) == 32
            && ByteReader.u16(b, 8) == 0xFFFF && ByteReader.u16(b, 12) == 0xFFFF
    }

    public static func read(_ b: [UInt8]) throws -> [Resource] {
        var r = ByteReader(b)
        var out: [Resource] = []
        while r.remaining >= 8 {
            let start = r.pos
            let dataSize = Int(try r.u32())
            let headerSize = Int(try r.u32())
            guard headerSize >= 16, start + headerSize + dataSize <= b.count else {
                if r.remaining < 8 { break }
                throw RHError("Corrupt .res file at offset \(start)")
            }
            guard let type = try r.szOrOrd(), let name = try r.szOrOrd() else {
                // empty/null entry
                r.pos = start + headerSize + dataSize
                r.align(4)
                continue
            }
            r.align(4)
            _ = try r.u32() // DataVersion
            _ = try r.u16() // MemoryFlags
            let lang = try r.u16()
            r.pos = start + headerSize
            let data = try r.bytes(dataSize)
            r.align(4)
            if case .ordinal(0) = type, dataSize == 0 { continue }
            out.append(Resource(type: type, name: name, lang: lang, data: data))
        }
        return out
    }

    public static func write(_ resources: [Resource]) -> [UInt8] {
        var w = ByteWriter()
        // Null header
        w.u32(0); w.u32(32); w.u16(0xFFFF); w.u16(0); w.u16(0xFFFF); w.u16(0)
        w.u32(0); w.u16(0); w.u16(0); w.u32(0); w.u32(0)
        for r in resources {
            var h = ByteWriter()
            h.szOrOrd(r.type)
            h.szOrOrd(r.name)
            h.align(4)
            h.u32(0) // DataVersion
            let flags: UInt16
            switch r.type.ordinal {
            case RT.icon?, RT.cursor?: flags = 0x1010
            case RT.groupIcon?, RT.groupCursor?, RT.string?, RT.menu?, RT.dialog?: flags = 0x1030
            default: flags = 0x0030
            }
            h.u16(flags)
            h.u16(r.lang)
            h.u32(0) // Version
            h.u32(0) // Characteristics
            w.u32(UInt32(r.data.count))
            w.u32(UInt32(8 + h.count))
            w.bytes(h.data)
            w.bytes(r.data)
            w.align(4)
        }
        return w.data
    }
}
