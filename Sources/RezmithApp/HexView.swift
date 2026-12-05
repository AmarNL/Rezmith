import AppKit
import RezmithCore

/// Read-only hex + ASCII viewer with selection.
final class HexView: NSView {
    var data: [UInt8] = [] { didSet { selStart = 0; selLength = 0; updateSize(); needsDisplay = true } }
    var selStart = 0
    var selLength = 0
    var onSelection: ((Int, Int) -> Void)?
    private var anchor = 0
    private let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private var charW: CGFloat { ("0" as NSString).size(withAttributes: [.font: font]).width }
    private var lineH: CGFloat { ceil(font.ascender - font.descender + font.leading) + 2 }
    private let bytesPerRow = 16

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    var hexX: CGFloat { 10 + charW * 10 }
    var asciiX: CGFloat { hexX + charW * CGFloat(bytesPerRow * 3 + 2) }

    func updateSize() {
        let rows = max(1, (data.count + bytesPerRow - 1) / bytesPerRow)
        let w = asciiX + charW * CGFloat(bytesPerRow) + 20
        let h = CGFloat(rows) * lineH + 10
        setFrameSize(NSSize(width: max(w, superview?.bounds.width ?? w), height: max(h, superview?.bounds.height ?? h)))
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
        let gutter = NSRect(x: 0, y: dirtyRect.minY, width: hexX - charW, height: dirtyRect.height)
        NSColor.controlBackgroundColor.blended(withFraction: 0.05, of: .labelColor)?.setFill()
        gutter.fill()
        let first = max(0, Int((dirtyRect.minY - 5) / lineH))
        let last = min((data.count + bytesPerRow - 1) / bytesPerRow, Int(dirtyRect.maxY / lineH) + 1)
        let off: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        let normal: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.textColor]
        let dim: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.tertiaryLabelColor]
        let selColor = NSColor.selectedTextBackgroundColor
        if first >= last && data.isEmpty {
            ("(empty)" as NSString).draw(at: NSPoint(x: hexX, y: 5), withAttributes: dim)
            return
        }
        guard first < last else { return }
        for row in first..<last {
            let y = 5 + CGFloat(row) * lineH
            let base = row * bytesPerRow
            (String(format: "%08X", base) as NSString).draw(at: NSPoint(x: 10, y: y), withAttributes: off)
            for i in 0..<bytesPerRow {
                let idx = base + i
                guard idx < data.count else { break }
                let b = data[idx]
                let hx = hexX + CGFloat(i * 3) * charW + (i >= 8 ? charW : 0)
                let ax = asciiX + CGFloat(i) * charW
                if idx >= selStart && idx < selStart + selLength {
                    selColor.setFill()
                    NSRect(x: hx - 1, y: y, width: charW * 2 + 2, height: lineH).fill()
                    NSRect(x: ax, y: y, width: charW, height: lineH).fill()
                }
                (String(format: "%02X", b) as NSString).draw(at: NSPoint(x: hx, y: y), withAttributes: b == 0 ? dim : normal)
                let ch = (b >= 0x20 && b < 0x7F) ? String(UnicodeScalar(b)) : "·"
                (ch as NSString).draw(at: NSPoint(x: ax, y: y), withAttributes: b >= 0x20 && b < 0x7F ? normal : dim)
            }
        }
    }

    func index(at p: NSPoint) -> Int {
        let row = max(0, Int((p.y - 5) / lineH))
        var col: Int
        if p.x >= asciiX { col = Int((p.x - asciiX) / charW) }
        else {
            var x = p.x - hexX
            if x > CGFloat(8 * 3) * charW { x -= charW }
            col = Int(x / (charW * 3))
        }
        col = max(0, min(bytesPerRow - 1, col))
        return max(0, min(data.count - 1, row * bytesPerRow + col))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard !data.isEmpty else { return }
        let i = index(at: convert(event.locationInWindow, from: nil))
        if event.modifierFlags.contains(.shift) {
            setSelection(min(anchor, i), abs(i - anchor) + 1)
        } else {
            anchor = i
            setSelection(i, 1)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !data.isEmpty else { return }
        let i = index(at: convert(event.locationInWindow, from: nil))
        setSelection(min(anchor, i), abs(i - anchor) + 1)
        autoscroll(with: event)
    }

    func setSelection(_ start: Int, _ len: Int) {
        selStart = start; selLength = len
        needsDisplay = true
        onSelection?(start, len)
    }

    override func selectAll(_ sender: Any?) { setSelection(0, data.count) }

    var selectedBytes: [UInt8] {
        guard selLength > 0, selStart + selLength <= data.count else { return data }
        return Array(data[selStart..<selStart + selLength])
    }

    @objc func copy(_ sender: Any?) {
        let hex = selectedBytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hex, forType: .string)
    }

    @objc func copyAsText(_ sender: Any?) {
        let s = String(decoding: selectedBytes.map { ($0 >= 0x20 && $0 < 0x7F) || $0 == 10 || $0 == 13 || $0 == 9 ? $0 : 0x2E }, as: UTF8.self)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }

    @objc func showIntValue(_ sender: Any?) {
        let b = selectedBytes
        guard !b.isEmpty else { return }
        var lines: [String] = []
        lines.append("Offset: \(selStart) (0x\(String(selStart, radix: 16, uppercase: true))), Length: \(b.count)")
        if b.count >= 1 { lines.append("Byte: \(b[0])  (signed \(Int8(bitPattern: b[0])))") }
        if b.count >= 2 { let v = ByteReader.u16(b, 0); lines.append("Word (LE): \(v)  (signed \(Int16(bitPattern: v)))  0x\(String(v, radix: 16, uppercase: true))") }
        if b.count >= 4 { let v = ByteReader.u32(b, 0); lines.append("DWord (LE): \(v)  (signed \(Int32(bitPattern: v)))  0x\(String(v, radix: 16, uppercase: true))") }
        if b.count >= 8 { var r = ByteReader(b); if let v = try? r.u64() { lines.append("QWord (LE): \(v)") } }
        if b.count >= 2, b.count % 2 == 0 {
            let units = stride(from: 0, to: b.count, by: 2).map { UInt16(b[$0]) | UInt16(b[$0 + 1]) << 8 }
            lines.append("As UTF-16: " + String(decoding: units.prefix(64), as: UTF16.self))
        }
        UI.alert("Value of selection", info: lines.joined(separator: "\n"), style: .informational)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        m.add("Copy as Hex", #selector(copy(_:)), "", [], target: self)
        m.add("Copy as Text", #selector(copyAsText(_:)), "", [], target: self)
        m.add("Select All", #selector(selectAll(_:)), "", [], target: self)
        m.sep()
        m.add("Show INT Value", #selector(showIntValue(_:)), "", [], target: self)
        return m
    }
}

final class HexContainer: NSScrollView {
    let hex = HexView(frame: .zero)
    override init(frame: NSRect) {
        super.init(frame: frame)
        hasVerticalScroller = true
        hasHorizontalScroller = true
        documentView = hex
        hex.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        autohidesScrollers = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); hex.updateSize() }
}
