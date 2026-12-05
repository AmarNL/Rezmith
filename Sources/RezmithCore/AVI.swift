import Foundation

/// Minimal AVI decoder for the simple animations typically stored in Windows resources
/// (uncompressed or RLE4/RLE8 compressed video, e.g. the "file copy" animations).
public struct AVIClip {
    public var width = 0
    public var height = 0
    public var microSecPerFrame = 66_666
    public var frames: [RGBAImage] = []
    public var codec = ""

    public static func decode(_ d: [UInt8], maxFrames: Int = 2000) -> AVIClip? {
        guard d.hasPrefix("RIFF"), d.count > 12, String(decoding: d[8..<12], as: UTF8.self) == "AVI " else { return nil }
        var clip = AVIClip()
        var bmpHeader: [UInt8] = []
        var palette: [UInt8] = []
        var rawFrames: [[UInt8]] = []

        func walk(_ start: Int, _ end: Int) {
            var p = start
            while p + 8 <= end {
                let id = String(decoding: d[p..<p + 4], as: UTF8.self)
                let size = Int(ByteReader.u32(d, p + 4))
                let body = p + 8
                let bodyEnd = min(body + size, end)
                if id == "LIST" || id == "RIFF" {
                    if body + 4 <= bodyEnd { walk(body + 4, bodyEnd) }
                } else if id == "avih", size >= 40 {
                    clip.microSecPerFrame = max(1, Int(ByteReader.u32(d, body)))
                    clip.width = Int(ByteReader.u32(d, body + 32)); clip.height = Int(ByteReader.u32(d, body + 36))
                } else if id == "strh", size >= 8 {
                    let type = String(decoding: d[body..<body + 4], as: UTF8.self)
                    if type == "vids" { clip.codec = String(decoding: d[body + 4..<body + 8], as: UTF8.self) }
                } else if id == "strf", bmpHeader.isEmpty, size >= 40 {
                    bmpHeader = Array(d[body..<bodyEnd])
                } else if id.count == 4, id.hasSuffix("db") || id.hasSuffix("dc") {
                    if rawFrames.count < maxFrames { rawFrames.append(Array(d[body..<bodyEnd])) }
                } else if id.hasSuffix("pc"), size >= 4 {
                    // palette change: ignore (rare)
                }
                p = body + size + (size & 1)
            }
        }
        walk(12, d.count)
        guard bmpHeader.count >= 40 else { return nil }
        let hdrSize = Int(ByteReader.u32(bmpHeader, 0))
        let bpp = Int(ByteReader.u16(bmpHeader, 14))
        let compression = ByteReader.u32(bmpHeader, 16)
        guard compression == 0 || compression == 1 || compression == 2 else { return nil }
        if bpp <= 8 { palette = Array(bmpHeader[min(hdrSize, bmpHeader.count)...]) }
        let w = Int(Int32(bitPattern: ByteReader.u32(bmpHeader, 4)))
        let h = Int(Int32(bitPattern: ByteReader.u32(bmpHeader, 8)))
        clip.width = w; clip.height = abs(h)
        var previous: RGBAImage? = nil
        for f in rawFrames {
            if f.isEmpty {
                if let p = previous { clip.frames.append(p) }
                continue
            }
            // Build a DIB: header (with size fixed) + palette + data
            var hdr = Array(bmpHeader[0..<min(hdrSize, bmpHeader.count)])
            put32(&hdr, 20, UInt32(f.count))
            var dib = hdr + palette + f
            let off = hdr.count + palette.count
            if compression != 0, let prev = previous {
                // RLE deltas apply on top of the previous frame: decode then merge
                guard var img = ImageUtil.decodeDIB(dib, offBits: off) else { continue }
                // decodeDIB leaves skipped pixels transparent-black; fill them from previous frame
                let mask = rleCoverage(f, width: w, height: abs(h), rle4: compression == 2)
                for i in 0..<(img.width * img.height) where !mask[i] {
                    img.pixels[i * 4] = prev.pixels[i * 4]; img.pixels[i * 4 + 1] = prev.pixels[i * 4 + 1]
                    img.pixels[i * 4 + 2] = prev.pixels[i * 4 + 2]; img.pixels[i * 4 + 3] = prev.pixels[i * 4 + 3]
                }
                clip.frames.append(img); previous = img
            } else {
                if compression == 0 { put32(&dib, 16, 0) }
                guard let img = ImageUtil.decodeDIB(dib, offBits: off) else { continue }
                clip.frames.append(img); previous = img
            }
        }
        return clip.frames.isEmpty ? nil : clip
    }

    /// Which pixels an RLE frame actually paints (rows are bottom-up; returned mask is top-down).
    static func rleCoverage(_ d: [UInt8], width: Int, height: Int, rle4: Bool) -> [Bool] {
        var m = [Bool](repeating: false, count: width * height)
        var x = 0, y = 0, p = 0
        func mark() {
            let row = height - 1 - y
            if x < width && row >= 0 && row < height { m[row * width + x] = true }
            x += 1
        }
        loop: while p + 1 < d.count {
            let n = Int(d[p]), v = Int(d[p + 1]); p += 2
            if n > 0 { for _ in 0..<n { mark() } }
            else {
                switch v {
                case 0: x = 0; y += 1
                case 1: break loop
                case 2: if p + 1 < d.count { x += Int(d[p]); y += Int(d[p + 1]); p += 2 }
                default:
                    for _ in 0..<v { mark() }
                    let bytes = rle4 ? (v + 1) / 2 : v
                    p += bytes + (bytes & 1)
                }
            }
            if y >= height { break }
        }
        return m
    }
}
