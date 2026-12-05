import Foundation

/// A decoded image in 8-bit RGBA (non-premultiplied), top-down rows.
public struct RGBAImage {
    public var width: Int
    public var height: Int
    public var pixels: [UInt8]
    public var info: String = ""
    public init(width: Int, height: Int, pixels: [UInt8]) { self.width = width; self.height = height; self.pixels = pixels }
}

public enum ImageKind: String {
    case png, jpeg, gif, bmp, ico, cur, ani, tiff, webp
    case wav, midi, avi, mp3

    public var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .midi: return "mid"
        default: return rawValue
        }
    }
    public var isAudio: Bool { self == .wav || self == .midi || self == .mp3 }
    public var isImage: Bool { !isAudio && self != .avi }
}

public enum ImageUtil {
    /// Sniffs a file/resource blob.
    public static func detect(_ d: [UInt8]) -> ImageKind? {
        if d.hasPrefix([0x89, 0x50, 0x4E, 0x47]) { return .png }
        if d.hasPrefix([0xFF, 0xD8, 0xFF]) { return .jpeg }
        if d.hasPrefix("GIF8") { return .gif }
        if d.hasPrefix("BM") && d.count > 26 && Int(ByteReader.u32(d, 2)) <= d.count + 16 { return .bmp }
        if d.hasPrefix("RIFF") && d.count >= 12 {
            let f = String(decoding: d[8..<12], as: UTF8.self)
            if f == "ACON" { return .ani }
            if f == "WAVE" { return .wav }
            if f == "AVI " { return .avi }
            if f == "WEBP" { return .webp }
        }
        if d.hasPrefix("MThd") { return .midi }
        if d.hasPrefix("ID3") || (d.count > 2 && d[0] == 0xFF && (d[1] & 0xE0) == 0xE0 && d[1] != 0xFF && false) { return .mp3 }
        if d.hasPrefix([0x49, 0x49, 0x2A, 0x00]) || d.hasPrefix([0x4D, 0x4D, 0x00, 0x2A]) { return .tiff }
        if d.count > 6 && ByteReader.u16(d, 0) == 0 && (ByteReader.u16(d, 2) == 1 || ByteReader.u16(d, 2) == 2) {
            let n = Int(ByteReader.u16(d, 4))
            if n > 0 && n < 512 && d.count >= 6 + 16 * n {
                let off = Int(ByteReader.u32(d, 6 + 12))
                if off >= 6 + 16 * n && off < d.count { return ByteReader.u16(d, 2) == 1 ? .ico : .cur }
            }
        }
        return nil
    }

    // MARK: DIB

    /// Decodes a DIB (BITMAPINFOHEADER + palette + bits). If `isIcon`, height is doubled and the AND mask follows.
    public static func decodeDIB(_ d: [UInt8], isIcon: Bool = false, offBits: Int? = nil) -> RGBAImage? {
        guard d.count >= 12 else { return nil }
        let hdrSize = Int(ByteReader.u32(d, 0))
        var width: Int, height: Int, bpp: Int, compression: UInt32 = 0, clrUsed = 0
        var paletteEntrySize = 4
        if hdrSize == 12 {
            width = Int(ByteReader.u16(d, 4)); height = Int(Int16(bitPattern: ByteReader.u16(d, 6)))
            bpp = Int(ByteReader.u16(d, 10)); paletteEntrySize = 3
        } else if hdrSize >= 40 {
            width = Int(Int32(bitPattern: ByteReader.u32(d, 4))); height = Int(Int32(bitPattern: ByteReader.u32(d, 8)))
            bpp = Int(ByteReader.u16(d, 14)); compression = ByteReader.u32(d, 16); clrUsed = Int(ByteReader.u32(d, 32))
        } else { return nil }
        var topDown = false
        if height < 0 { height = -height; topDown = true }
        if isIcon { height /= 2 }
        guard width > 0, height > 0, width <= 16384, height <= 16384 else { return nil }
        var masks: (UInt32, UInt32, UInt32, UInt32) = (0, 0, 0, 0)
        var pos = hdrSize
        if compression == 3 || compression == 6 {
            if hdrSize >= 52 {
                masks = (ByteReader.u32(d, 40), ByteReader.u32(d, 44), ByteReader.u32(d, 48), hdrSize >= 56 ? ByteReader.u32(d, 52) : 0)
            } else {
                masks = (ByteReader.u32(d, pos), ByteReader.u32(d, pos + 4), ByteReader.u32(d, pos + 8), compression == 6 ? ByteReader.u32(d, pos + 12) : 0)
                pos += compression == 6 ? 16 : 12
            }
        } else if bpp == 16 {
            masks = (0x7C00, 0x03E0, 0x001F, 0)
        } else if bpp == 32 {
            masks = (0xFF0000, 0xFF00, 0xFF, 0)
        }
        var palette: [(UInt8, UInt8, UInt8)] = []
        if bpp <= 8 {
            let n = clrUsed > 0 ? min(clrUsed, 256) : (1 << bpp)
            for i in 0..<n {
                let o = pos + i * paletteEntrySize
                if o + 3 > d.count { palette.append((0, 0, 0)); continue }
                palette.append((d[o + 2], d[o + 1], d[o]))
            }
            pos += n * paletteEntrySize
        }
        if let ob = offBits { pos = ob }
        if compression == 4 || compression == 5 { return nil } // embedded JPEG/PNG handled elsewhere
        var px = [UInt8](repeating: 0, count: width * height * 4)
        let rowStride = ((width * bpp + 31) / 32) * 4

        func setPixel(_ x: Int, _ y: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) {
            let row = topDown ? y : (height - 1 - y)
            guard x < width, row >= 0, row < height else { return }
            let o = (row * width + x) * 4
            px[o] = r; px[o + 1] = g; px[o + 2] = b; px[o + 3] = a
        }

        if compression == 1 || compression == 2 {
            // RLE8 / RLE4 (bottom-up rows)
            var x = 0, y = 0, p = pos
            let rle4 = compression == 2
            func put(_ idx: Int) {
                let c = idx < palette.count ? palette[idx] : (0, 0, 0)
                setPixel(x, y, c.0, c.1, c.2, 255); x += 1
            }
            loop: while p + 1 < d.count {
                let n = Int(d[p]), v = Int(d[p + 1]); p += 2
                if n > 0 {
                    for i in 0..<n { put(rle4 ? (i % 2 == 0 ? v >> 4 : v & 0xF) : v) }
                } else {
                    switch v {
                    case 0: x = 0; y += 1
                    case 1: break loop
                    case 2: if p + 1 < d.count { x += Int(d[p]); y += Int(d[p + 1]); p += 2 }
                    default:
                        if rle4 {
                            let bytes = (v + 1) / 2
                            for i in 0..<v { let b = p + i / 2 < d.count ? Int(d[p + i / 2]) : 0; put(i % 2 == 0 ? b >> 4 : b & 0xF) }
                            p += bytes; if bytes % 2 == 1 { p += 1 }
                        } else {
                            for i in 0..<v { put(p + i < d.count ? Int(d[p + i]) : 0) }
                            p += v; if v % 2 == 1 { p += 1 }
                        }
                    }
                }
                if y >= height { break }
            }
            var img = RGBAImage(width: width, height: height, pixels: px)
            img.info = "\(width) x \(height), \(bpp) bit (RLE)"
            return img
        }

        func maskShift(_ m: UInt32) -> (Int, Int) {
            if m == 0 { return (0, 0) }
            var s = 0; var mm = m
            while mm & 1 == 0 { mm >>= 1; s += 1 }
            var bits = 0
            while mm & 1 == 1 { mm >>= 1; bits += 1 }
            return (s, bits)
        }
        let rs = maskShift(masks.0), gs = maskShift(masks.1), bs = maskShift(masks.2), as_ = maskShift(masks.3)
        func scale(_ v: UInt32, _ bits: Int) -> UInt8 {
            if bits == 0 { return 0 }
            if bits >= 8 { return UInt8(truncatingIfNeeded: v >> UInt32(bits - 8)) }
            let maxv = (1 << bits) - 1
            return UInt8(Int(v) * 255 / maxv)
        }
        var anyAlpha = false
        for y in 0..<height {
            let rowStart = pos + y * rowStride
            for x in 0..<width {
                switch bpp {
                case 1, 2, 4, 8:
                    let bitPos = x * bpp
                    let bo = rowStart + bitPos / 8
                    guard bo < d.count else { continue }
                    let shift = 8 - bpp - (bitPos % 8)
                    let idx = (Int(d[bo]) >> shift) & ((1 << bpp) - 1)
                    let c = idx < palette.count ? palette[idx] : (0, 0, 0)
                    setPixel(x, y, c.0, c.1, c.2, 255)
                case 16:
                    let o = rowStart + x * 2
                    guard o + 2 <= d.count else { continue }
                    let v = UInt32(ByteReader.u16(d, o))
                    setPixel(x, y, scale((v & masks.0) >> UInt32(rs.0), rs.1), scale((v & masks.1) >> UInt32(gs.0), gs.1),
                             scale((v & masks.2) >> UInt32(bs.0), bs.1), masks.3 != 0 ? scale((v & masks.3) >> UInt32(as_.0), as_.1) : 255)
                case 24:
                    let o = rowStart + x * 3
                    guard o + 3 <= d.count else { continue }
                    setPixel(x, y, d[o + 2], d[o + 1], d[o], 255)
                case 32:
                    let o = rowStart + x * 4
                    guard o + 4 <= d.count else { continue }
                    if compression == 3 || compression == 6 {
                        let v = ByteReader.u32(d, o)
                        setPixel(x, y, scale((v & masks.0) >> UInt32(rs.0), rs.1), scale((v & masks.1) >> UInt32(gs.0), gs.1),
                                 scale((v & masks.2) >> UInt32(bs.0), bs.1), masks.3 != 0 ? scale((v & masks.3) >> UInt32(as_.0), as_.1) : 255)
                    } else {
                        if d[o + 3] != 0 { anyAlpha = true }
                        setPixel(x, y, d[o + 2], d[o + 1], d[o], d[o + 3])
                    }
                default: return nil
                }
            }
        }
        if bpp == 32 && compression == 0 && !anyAlpha && !isIcon {
            for i in stride(from: 3, to: px.count, by: 4) { px[i] = 255 }
        }
        if isIcon {
            let maskStride = ((width + 31) / 32) * 4
            let maskPos = pos + rowStride * height
            let hasMask = maskPos + maskStride * height <= d.count
            if bpp == 32 && anyAlpha {
                // alpha channel already present
            } else if bpp == 32 && !anyAlpha {
                for i in stride(from: 3, to: px.count, by: 4) { px[i] = 255 }
            }
            if hasMask && !(bpp == 32 && anyAlpha) {
                for y in 0..<height {
                    for x in 0..<width {
                        let bo = maskPos + y * maskStride + x / 8
                        let bit = (d[bo] >> (7 - UInt8(x % 8))) & 1
                        if bit == 1 {
                            let row = height - 1 - y
                            let o = (row * width + x) * 4
                            // Inverted pixels (non-black under mask) shown as is with alpha; transparent otherwise
                            if bpp == 1 && (px[o] != 0 || px[o + 1] != 0 || px[o + 2] != 0) { px[o + 3] = 255 } else { px[o + 3] = 0 }
                        }
                    }
                }
            }
        }
        var img = RGBAImage(width: width, height: height, pixels: px)
        img.info = "\(width) x \(height), \(bpp) bit" + (bpp <= 8 ? " (\(palette.count) colors)" : "")
        return img
    }

    // MARK: Bitmap files

    /// Converts a BITMAP resource (DIB) to a .bmp file.
    public static func bmpFile(fromDIB d: [UInt8]) -> [UInt8] {
        let hdrSize = Int(ByteReader.u32(d, 0))
        var palette = 0
        if hdrSize >= 40 {
            let bpp = Int(ByteReader.u16(d, 14)), comp = ByteReader.u32(d, 16), used = Int(ByteReader.u32(d, 32))
            if bpp <= 8 { palette = (used > 0 ? used : 1 << bpp) * 4 }
            if (comp == 3 || comp == 6) && hdrSize == 40 { palette += comp == 6 ? 16 : 12 }
        } else if hdrSize == 12 {
            let bpp = Int(ByteReader.u16(d, 10))
            if bpp <= 8 { palette = (1 << bpp) * 3 }
        }
        var w = ByteWriter()
        w.bytes([0x42, 0x4D]); w.u32(UInt32(14 + d.count)); w.u32(0); w.u32(UInt32(14 + hdrSize + palette))
        w.bytes(d)
        return w.data
    }

    /// Converts a .bmp file to a BITMAP resource.
    public static func dib(fromBMPFile f: [UInt8]) throws -> [UInt8] {
        guard f.hasPrefix("BM"), f.count > 14 else { throw RHError("Not a valid bitmap file") }
        let offBits = Int(ByteReader.u32(f, 10))
        var dib = Array(f[14...])
        // If the pixel data isn't right after the header+palette, normalize it.
        let hdrSize = Int(ByteReader.u32(dib, 0))
        var palette = 0
        if hdrSize >= 40 {
            let bpp = Int(ByteReader.u16(dib, 14)), comp = ByteReader.u32(dib, 16), used = Int(ByteReader.u32(dib, 32))
            if bpp <= 8 { palette = (used > 0 ? used : 1 << bpp) * 4 }
            if (comp == 3 || comp == 6) && hdrSize == 40 { palette += comp == 6 ? 16 : 12 }
        }
        let expected = 14 + hdrSize + palette
        if offBits > expected && offBits <= f.count {
            dib = Array(f[14..<expected]) + Array(f[offBits...])
        }
        return dib
    }

    // MARK: Icons and cursors

    public struct IconImage {
        public var width: Int
        public var height: Int
        public var colorCount: UInt8
        public var planes: UInt16
        public var bitCount: UInt16
        public var hotspotX: UInt16 = 0
        public var hotspotY: UInt16 = 0
        public var data: [UInt8]
    }

    /// Parses an .ico or .cur file into images.
    public static func parseIconFile(_ f: [UInt8]) throws -> (isCursor: Bool, images: [IconImage]) {
        guard f.count >= 6, ByteReader.u16(f, 0) == 0 else { throw RHError("Not a valid icon/cursor file") }
        let type = ByteReader.u16(f, 2)
        guard type == 1 || type == 2 else { throw RHError("Not a valid icon/cursor file") }
        let n = Int(ByteReader.u16(f, 4))
        var images: [IconImage] = []
        for i in 0..<n {
            let o = 6 + i * 16
            guard o + 16 <= f.count else { throw RHError("Corrupt icon file") }
            let size = Int(ByteReader.u32(f, o + 8)), off = Int(ByteReader.u32(f, o + 12))
            guard off + size <= f.count else { throw RHError("Corrupt icon file") }
            let data = Array(f[off..<off + size])
            var w = Int(f[o]), h = Int(f[o + 1])
            if w == 0 { w = 256 }; if h == 0 { h = 256 }
            var planes = ByteReader.u16(f, o + 4), bitCount = ByteReader.u16(f, o + 6)
            var hx: UInt16 = 0, hy: UInt16 = 0
            if type == 2 { hx = planes; hy = bitCount; planes = 1; bitCount = 0 }
            // Fill in from actual image data
            if data.hasPrefix([0x89, 0x50, 0x4E, 0x47]), data.count > 24 {
                if w == 256 && h == 256 {
                    w = Int(ByteReader.u32(data, 16).byteSwapped); h = Int(ByteReader.u32(data, 20).byteSwapped)
                }
            } else if data.count >= 40 && type == 2 {
                bitCount = ByteReader.u16(data, 14)
            }
            images.append(IconImage(width: w, height: h, colorCount: f[o + 2], planes: planes, bitCount: bitCount,
                                    hotspotX: hx, hotspotY: hy, data: data))
        }
        return (type == 2, images)
    }

    /// Builds an .ico or .cur file from images.
    public static func buildIconFile(isCursor: Bool, images: [IconImage]) -> [UInt8] {
        var w = ByteWriter()
        w.u16(0); w.u16(isCursor ? 2 : 1); w.u16(UInt16(images.count))
        var off = 6 + 16 * images.count
        for im in images {
            w.u8(im.width >= 256 ? 0 : UInt8(im.width)); w.u8(im.height >= 256 ? 0 : UInt8(im.height))
            w.u8(im.colorCount); w.u8(0)
            if isCursor { w.u16(im.hotspotX); w.u16(im.hotspotY) } else { w.u16(im.planes); w.u16(im.bitCount) }
            w.u32(UInt32(im.data.count)); w.u32(UInt32(off))
            off += im.data.count
        }
        for im in images { w.bytes(im.data) }
        return w.data
    }

    /// Builds an .ico/.cur file from an icon/cursor group resource.
    public static func iconFile(group: Resource, in set: ResourceSet) -> [UInt8]? {
        let (isCursor, entries) = GroupIconDir.parse(group.data)
        let memberType: UInt16 = isCursor ? RT.cursor : RT.icon
        var images: [IconImage] = []
        for e in entries {
            guard let m = set.get(type: .ordinal(memberType), name: .ordinal(e.id), lang: group.lang)
                    ?? set.get(type: .ordinal(memberType), name: .ordinal(e.id)) else { continue }
            var data = m.data
            var hx: UInt16 = 0, hy: UInt16 = 0
            if isCursor && data.count >= 4 { hx = ByteReader.u16(data, 0); hy = ByteReader.u16(data, 2); data = Array(data[4...]) }
            images.append(IconImage(width: e.width, height: e.height, colorCount: e.colorCount, planes: e.planes,
                                    bitCount: e.bitCount, hotspotX: hx, hotspotY: hy, data: data))
        }
        if images.isEmpty { return nil }
        return buildIconFile(isCursor: isCursor, images: images)
    }

    /// Wraps a single ICON/CURSOR resource into a .ico/.cur file.
    public static func iconFile(single r: Resource) -> [UInt8] {
        let isCursor = r.type == .ordinal(RT.cursor)
        var data = r.data
        var hx: UInt16 = 0, hy: UInt16 = 0
        if isCursor && data.count >= 4 { hx = ByteReader.u16(data, 0); hy = ByteReader.u16(data, 2); data = Array(data[4...]) }
        var w = 0, h = 0, bc: UInt16 = 0
        if data.hasPrefix([0x89, 0x50, 0x4E, 0x47]), data.count > 24 {
            w = Int(ByteReader.u32(data, 16).byteSwapped); h = Int(ByteReader.u32(data, 20).byteSwapped); bc = 32
        } else if data.count >= 40 {
            w = Int(Int32(bitPattern: ByteReader.u32(data, 4))); h = abs(Int(Int32(bitPattern: ByteReader.u32(data, 8)))) / 2
            bc = ByteReader.u16(data, 14)
        }
        let colors: UInt8 = bc < 8 ? UInt8(1 << bc) : 0
        return buildIconFile(isCursor: isCursor, images: [IconImage(width: w, height: h, colorCount: colors, planes: 1, bitCount: bc,
                                                                    hotspotX: hx, hotspotY: hy, data: data)])
    }

    /// Decodes a single icon/cursor image blob (DIB with mask or PNG). PNG returns nil (callers should use platform decoders).
    public static func decodeIconImage(_ data: [UInt8], isCursor: Bool) -> RGBAImage? {
        var d = data
        if isCursor && d.count >= 4 && !d.hasPrefix([0x89, 0x50]) && ByteReader.u32(d, 0) != 40 { d = Array(d[4...]) }
        if d.hasPrefix([0x89, 0x50, 0x4E, 0x47]) { return nil }
        return decodeDIB(d, isIcon: true)
    }

    /// Adds an .ico/.cur file to the resource set as a group (replacing an existing group's images if present).
    public static func addIconGroup(file: [UInt8], name: ResID, lang: UInt16, to set: ResourceSet, mode: AddMode) throws -> Bool {
        let (isCursor, images) = try parseIconFile(file)
        let groupType: UInt16 = isCursor ? RT.groupCursor : RT.groupIcon
        let memberType: UInt16 = isCursor ? RT.cursor : RT.icon
        let key = ResourceKey(type: .ordinal(groupType), name: name, lang: lang)
        var reuse: [UInt16] = []
        if let existing = set.get(key) {
            switch mode {
            case .add: throw RHError("Resource \(RT.keyword(.ordinal(groupType))),\(name),\(lang) already exists")
            case .addSkip: return false
            case .addOverwrite:
                reuse = GroupIconDir.memberIDs(existing.data)
                set.remove(key)
            }
        }
        var entries: [GroupIconEntry] = []
        var next: UInt16 = 1
        for (i, im) in images.enumerated() {
            let id: UInt16
            if i < reuse.count && set.get(ResourceKey(type: .ordinal(memberType), name: .ordinal(reuse[i]), lang: lang)) == nil
                && set.get(type: .ordinal(memberType), name: .ordinal(reuse[i])) == nil {
                id = reuse[i]
            } else {
                id = set.nextFreeID(type: memberType, after: next)
            }
            next = id + 1
            var data = im.data
            if isCursor {
                var w = ByteWriter(); w.u16(im.hotspotX); w.u16(im.hotspotY); data = w.data + data
            }
            try set.add(Resource(type: .ordinal(memberType), name: .ordinal(id), lang: lang, data: data), mode: .addOverwrite)
            let colors: UInt8 = im.bitCount > 0 && im.bitCount < 8 ? UInt8(1 << im.bitCount) : im.colorCount
            entries.append(GroupIconEntry(width: im.width, height: im.height, colorCount: isCursor ? 0 : colors,
                                          planes: isCursor ? 1 : max(im.planes, 1), bitCount: im.bitCount,
                                          bytesInRes: UInt32(data.count), id: id))
        }
        try set.add(Resource(type: .ordinal(groupType), name: name, lang: lang,
                             data: GroupIconDir.build(isCursor: isCursor, entries: entries)), mode: .addOverwrite)
        return true
    }

    // MARK: Animated cursors

    public struct AniInfo {
        public var frames: [[UInt8]] = []   // each an .ico/.cur file
        public var rates: [Int] = []        // jiffies (1/60 s) per step
        public var sequence: [Int] = []
        public var defaultRate = 10
    }

    public static func parseANI(_ d: [UInt8]) -> AniInfo? {
        guard d.hasPrefix("RIFF"), d.count >= 12, String(decoding: d[8..<12], as: UTF8.self) == "ACON" else { return nil }
        var info = AniInfo()
        func walk(_ start: Int, _ end: Int) {
            var p = start
            while p + 8 <= end {
                let id = String(decoding: d[p..<p + 4], as: UTF8.self)
                let size = Int(ByteReader.u32(d, p + 4))
                let body = p + 8
                let bodyEnd = min(body + size, end)
                switch id {
                case "LIST":
                    if body + 4 <= bodyEnd { walk(body + 4, bodyEnd) }
                case "anih":
                    if size >= 36 { info.defaultRate = Int(ByteReader.u32(d, body + 28)) }
                case "rate":
                    info.rates = stride(from: body, to: bodyEnd - 3, by: 4).map { Int(ByteReader.u32(d, $0)) }
                case "seq ":
                    info.sequence = stride(from: body, to: bodyEnd - 3, by: 4).map { Int(ByteReader.u32(d, $0)) }
                case "icon":
                    info.frames.append(Array(d[body..<bodyEnd]))
                default: break
                }
                p = body + size + (size & 1)
            }
        }
        walk(12, d.count)
        return info.frames.isEmpty ? nil : info
    }
}
