import AppKit
import RezmithCore

/// Renders a DialogTemplate the way Windows would (approximately) and lets the user edit it.
final class DialogCanvas: NSView, NSMenuItemValidation {
    var template = DialogTemplate() { didSet { computeMetrics(); updateSize(); needsDisplay = true } }
    weak var resources: ResourceSet?
    var selection: [Int] = [] { didSet { needsDisplay = true; onSelectionChange?() } }
    var showGrid = Prefs.showGrid { didSet { needsDisplay = true } }
    var gridSize: Int { Prefs.designerGrid }
    var onChange: ((DialogTemplate, String) -> Void)?
    var onSelectionChange: (() -> Void)?
    var onHide: (() -> Void)?

    private(set) var baseX: CGFloat = 7
    private(set) var baseY: CGFloat = 15
    private(set) var dlgFont = NSFont.systemFont(ofSize: 12)
    let margin: CGFloat = 20
    var titleHeight: CGFloat { template.style & 0x00C0_0000 == 0x00C0_0000 ? 26 : 0 }
    var border: CGFloat { (template.style & 0x00C0_0000) != 0 || template.style & 0x80 != 0 || template.style & 0x40000 != 0 ? 3 : 0 }

    static var clipboard: [DialogControl] = []

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    // MARK: Metrics

    static func mapFont(_ name: String, size: CGFloat) -> NSFont {
        let n = name.lowercased()
        var candidates: [String] = [name]
        if n.contains("shell dlg") || n.contains("sans serif") || n == "system" || n.isEmpty { candidates = ["Tahoma", "Verdana"] }
        if n.contains("segoe") { candidates = ["Segoe UI", ".AppleSystemUIFont"] }
        if n.contains("simsun") || n.contains("宋体") || n.contains("nsimsun") { candidates = ["Songti SC", "STSong"] }
        if n.contains("gothic") || n.contains("meiryo") || n.contains("ｍｓ") { candidates = ["Hiragino Sans", "Hiragino Kaku Gothic ProN"] }
        if n.contains("gulim") || n.contains("dotum") || n.contains("malgun") { candidates = ["Apple SD Gothic Neo"] }
        if n.contains("mingliu") || n.contains("jhenghei") { candidates = ["PingFang TC"] }
        if n.contains("yahei") { candidates = ["PingFang SC"] }
        for c in candidates {
            if c == ".AppleSystemUIFont" { return .systemFont(ofSize: size) }
            if let f = NSFont(name: c, size: size) { return f }
        }
        return .systemFont(ofSize: size)
    }

    func computeMetrics() {
        let pt = template.hasFont && template.pointSize > 0 ? CGFloat(template.pointSize) : 8
        let face = template.hasFont ? template.typeface : "MS Shell Dlg"
        var f = DialogCanvas.mapFont(face, size: pt * 96 / 72)
        if template.weight >= 600 { f = NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask) }
        if template.italic != 0 { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
        dlgFont = f
        let w = ("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz" as NSString).size(withAttributes: [.font: f]).width
        baseX = max(1, ((w / 26) + 1) / 2).rounded()
        baseY = max(1, (f.ascender - f.descender + f.leading).rounded())
    }

    func px(_ x: Int16, _ y: Int16, _ w: Int16, _ h: Int16) -> NSRect {
        NSRect(x: (CGFloat(x) * baseX / 4).rounded(), y: (CGFloat(y) * baseY / 8).rounded(),
               width: (CGFloat(w) * baseX / 4).rounded(), height: (CGFloat(h) * baseY / 8).rounded())
    }

    var clientOrigin: NSPoint { NSPoint(x: margin + border, y: margin + border + titleHeight) }
    var clientRect: NSRect {
        let r = px(0, 0, template.cx, template.cy)
        return NSRect(origin: clientOrigin, size: r.size)
    }
    var frameRect: NSRect {
        let c = clientRect
        return NSRect(x: margin, y: margin, width: c.width + border * 2, height: c.height + titleHeight + border * 2)
    }

    func controlRect(_ c: DialogControl) -> NSRect {
        var r = px(c.x, c.y, c.cx, c.cy)
        if isRTL { r.origin.x = clientRect.width - r.origin.x - r.width }
        r.origin.x += clientOrigin.x; r.origin.y += clientOrigin.y
        if c.windowClass == .ordinal(0x85) && (c.style & 3) != 1 {
            r.size.height = min(r.height, (baseY * 14 / 8).rounded())   // drop-down combos show the edit part only
        }
        return r
    }

    func updateSize() {
        let f = frameRect
        setFrameSize(NSSize(width: max(f.maxX + margin, superview?.bounds.width ?? 0), height: max(f.maxY + margin, superview?.bounds.height ?? 0)))
    }

    /// WS_EX_LAYOUTRTL dialogs are mirrored horizontally.
    var isRTL: Bool { template.exStyle & 0x0040_0000 != 0 }

    func dluDelta(_ dx: CGFloat, _ dy: CGFloat) -> (Int, Int) { (Int((dx * 4 / baseX).rounded()), Int((dy * 8 / baseY).rounded())) }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSColor.underPageBackgroundColor.setFill()
        bounds.fill()
        let fr = frameRect
        // shadow
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow(); sh.shadowBlurRadius = 10; sh.shadowColor = NSColor.black.withAlphaComponent(0.3); sh.shadowOffset = NSSize(width: 0, height: -3)
        sh.set()
        NSColor.white.setFill(); fr.fill()
        NSGraphicsContext.restoreGraphicsState()
        // frame
        NSColor(calibratedRed: 0.94, green: 0.94, blue: 0.94, alpha: 1).setFill()
        fr.fill()
        NSColor(calibratedWhite: 0.55, alpha: 1).setStroke()
        NSBezierPath(rect: fr.insetBy(dx: 0.5, dy: 0.5)).stroke()
        if titleHeight > 0 {
            let tb = NSRect(x: fr.minX + 1, y: fr.minY + 1, width: fr.width - 2, height: titleHeight + border - 1)
            NSColor.white.setFill(); tb.fill()
            let cap = template.caption as NSString
            let tf = NSFont.systemFont(ofSize: 12)
            var tx = tb.minX + 8
            if template.style & 0x80000 != 0, template.exStyle & 0x80 == 0 {
                if let icon = NSImage(named: NSImage.applicationIconName) {
                    icon.draw(in: NSRect(x: tx, y: tb.midY - 8, width: 16, height: 16))
                    tx += 22
                }
            }
            cap.draw(at: NSPoint(x: tx, y: tb.midY - 8), withAttributes: [.font: tf, .foregroundColor: NSColor.black])
            if template.style & 0x80000 != 0 { // WS_SYSMENU: close button
                let x = NSRect(x: tb.maxX - 40, y: tb.minY, width: 40, height: tb.height)
                let p = NSBezierPath()
                p.move(to: NSPoint(x: x.midX - 5, y: x.midY - 5)); p.line(to: NSPoint(x: x.midX + 5, y: x.midY + 5))
                p.move(to: NSPoint(x: x.midX + 5, y: x.midY - 5)); p.line(to: NSPoint(x: x.midX - 5, y: x.midY + 5))
                NSColor.black.setStroke(); p.lineWidth = 1; p.stroke()
                if template.style & 0x20000 != 0 || template.style & 0x10000 != 0 {
                    let m = NSRect(x: tb.maxX - 120, y: tb.minY, width: 80, height: tb.height)
                    NSColor.darkGray.setStroke()
                    let q = NSBezierPath(); q.move(to: NSPoint(x: m.minX + 15, y: m.midY)); q.line(to: NSPoint(x: m.minX + 25, y: m.midY)); q.stroke()
                    NSBezierPath(rect: NSRect(x: m.maxX - 25, y: m.midY - 5, width: 10, height: 10)).stroke()
                }
            }
        }
        let client = clientRect
        NSColor(calibratedRed: 0.94, green: 0.94, blue: 0.94, alpha: 1).setFill()
        client.fill()
        if showGrid {
            NSColor(calibratedWhite: 0.75, alpha: 1).setFill()
            let gx = CGFloat(gridSize) * baseX / 4, gy = CGFloat(gridSize) * baseY / 8
            if gx >= 3 && gy >= 3 {
                var y = client.minY
                while y < client.maxY {
                    var x = client.minX
                    while x < client.maxX { NSRect(x: x, y: y, width: 1, height: 1).fill(); x += gx }
                    y += gy
                }
            }
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: client).addClip()
        for (i, c) in template.controls.enumerated() {
            let r = controlRect(c)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: r.insetBy(dx: -1, dy: -1)).addClip()
            ControlPainter.draw(c, in: r, font: dlgFont, resources: resources, baseY: baseY)
            NSGraphicsContext.restoreGraphicsState()
            if c.style & 0x1000_0000 == 0 {
                NSColor.systemOrange.withAlphaComponent(0.6).setStroke()
                let p = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)); p.setLineDash([2, 2], count: 2, phase: 0); p.stroke()
            }
            _ = i
        }
        NSGraphicsContext.restoreGraphicsState()
        // selection
        for (n, i) in selection.enumerated() where i < template.controls.count {
            let r = controlRect(template.controls[i])
            let primary = n == 0
            NSColor.systemBlue.setStroke()
            let p = NSBezierPath(rect: r.insetBy(dx: -1.5, dy: -1.5)); p.lineWidth = 1
            p.setLineDash([3, 2], count: 2, phase: 0)
            p.stroke()
            if selection.count == 1 {
                for h in handleRects(r) {
                    (primary ? NSColor.white : NSColor.systemBlue).setFill(); h.fill()
                    NSColor.systemBlue.setStroke(); NSBezierPath(rect: h.insetBy(dx: 0.5, dy: 0.5)).stroke()
                }
            }
        }
        if let rb = rubberBand {
            NSColor.selectedControlColor.withAlphaComponent(0.25).setFill(); rb.fill()
            NSColor.selectedControlColor.setStroke(); NSBezierPath(rect: rb).stroke()
        }
    }

    func handleRects(_ r: NSRect) -> [NSRect] {
        let s: CGFloat = 6
        let xs = [r.minX - s / 2 - 1, r.midX - s / 2, r.maxX - s / 2 + 1]
        let ys = [r.minY - s / 2 - 1, r.midY - s / 2, r.maxY - s / 2 + 1]
        var out: [NSRect] = []
        for (yi, y) in ys.enumerated() {
            for (xi, x) in xs.enumerated() where !(xi == 1 && yi == 1) { out.append(NSRect(x: x, y: y, width: s, height: s)) }
        }
        return out  // order: TL, T, TR, L, R, BL, B, BR
    }

    // MARK: Hit testing

    func controlIndex(at p: NSPoint) -> Int? {
        var best: (Int, CGFloat)? = nil
        for (i, c) in template.controls.enumerated() {
            let r = controlRect(c).insetBy(dx: -2, dy: -2)
            if r.contains(p) {
                let area = r.width * r.height
                if best == nil || area <= best!.1 { best = (i, area) }
            }
        }
        return best?.0
    }

    // MARK: Mouse

    enum DragMode { case none, move, resize(Int), rubber, dialogResize }
    private var drag: DragMode = .none
    private var dragStart = NSPoint.zero
    private var original: DialogTemplate?
    private var rubberBand: NSRect?

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        dragStart = p
        original = template
        if event.clickCount == 2 {
            if let i = controlIndex(at: p) { selection = [i]; editControl(i) } else if frameRect.contains(p) { editDialogProperties() }
            drag = .none
            return
        }
        if selection.count == 1, selection[0] < template.controls.count {
            let r = controlRect(template.controls[selection[0]])
            for (hi, h) in handleRects(r).enumerated() where h.insetBy(dx: -2, dy: -2).contains(p) {
                drag = .resize(hi); return
            }
        }
        // dialog bottom-right corner resize
        let fr = frameRect
        if NSRect(x: fr.maxX - 8, y: fr.maxY - 8, width: 12, height: 12).contains(p) { drag = .dialogResize; return }
        if let i = controlIndex(at: p) {
            if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.command) {
                if let k = selection.firstIndex(of: i) { selection.remove(at: k) } else { selection.append(i) }
            } else if !selection.contains(i) {
                selection = [i]
            } else if let k = selection.firstIndex(of: i), k != 0 {
                selection.remove(at: k); selection.insert(i, at: 0)
            }
            drag = .move
        } else {
            if !event.modifierFlags.contains(.shift) { selection = [] }
            drag = .rubber
            rubberBand = NSRect(origin: p, size: .zero)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let orig = original else { return }
        var (dx, dy) = dluDelta(p.x - dragStart.x, p.y - dragStart.y)
        if isRTL, case .dialogResize = drag {} else if isRTL { dx = -dx }
        switch drag {
        case .move:
            if showGrid { dx = dx / gridSize * gridSize; dy = dy / gridSize * gridSize }
            var t = orig
            for i in selection where i < t.controls.count {
                t.controls[i].x = Int16(clamping: Int(orig.controls[i].x) + dx)
                t.controls[i].y = Int16(clamping: Int(orig.controls[i].y) + dy)
                if showGrid && selection.count == 1 {
                    t.controls[i].x = Int16(Int(t.controls[i].x) / gridSize * gridSize)
                    t.controls[i].y = Int16(Int(t.controls[i].y) / gridSize * gridSize)
                }
            }
            template = t
        case .resize(var h):
            guard let i = selection.first, i < orig.controls.count else { return }
            if isRTL { h = [0: 2, 2: 0, 3: 4, 4: 3, 5: 7, 7: 5][h] ?? h }
            var c = orig.controls[i]
            var x = Int(c.x), y = Int(c.y), w = Int(c.cx), hh = Int(c.cy)
            if [0, 3, 5].contains(h) { x += dx; w -= dx }
            if [2, 4, 7].contains(h) { w += dx }
            if [0, 1, 2].contains(h) { y += dy; hh -= dy }
            if [5, 6, 7].contains(h) { hh += dy }
            c.x = Int16(clamping: x); c.y = Int16(clamping: y); c.cx = Int16(clamping: max(1, w)); c.cy = Int16(clamping: max(1, hh))
            var t = orig; t.controls[i] = c
            template = t
        case .dialogResize:
            var t = orig
            t.cx = Int16(clamping: max(20, Int(orig.cx) + dx)); t.cy = Int16(clamping: max(10, Int(orig.cy) + dy))
            template = t
        case .rubber:
            rubberBand = NSRect(x: min(p.x, dragStart.x), y: min(p.y, dragStart.y), width: abs(p.x - dragStart.x), height: abs(p.y - dragStart.y))
            if let rb = rubberBand {
                selection = template.controls.indices.filter { rb.intersects(controlRect(template.controls[$0])) }
            }
        case .none: break
        }
        autoscroll(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        defer { drag = .none; rubberBand = nil; needsDisplay = true }
        switch drag {
        case .move: commit("Move Controls")
        case .resize: commit("Resize Control")
        case .dialogResize: commit("Resize Dialog")
        default: break
        }
    }

    /// Reports an edit (with undo support).
    func commit(_ actionName: String, from before: DialogTemplate? = nil) {
        let old = before ?? original ?? template
        original = nil
        if old == template { return }
        let new = template
        registerUndo(old: old, new: new, name: actionName)
        onChange?(template, actionName)
    }

    private func registerUndo(old: DialogTemplate, new: DialogTemplate, name: String) {
        guard let um = window?.undoManager else { return }
        um.registerUndo(withTarget: self) { [weak self] target in
            guard let self = self else { return }
            target.template = old
            self.selection = self.selection.filter { $0 < old.controls.count }
            self.registerUndo(old: new, new: old, name: name)
            self.onChange?(old, name)
        }
        um.setActionName(name)
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        guard let chars = event.charactersIgnoringModifiers?.unicodeScalars.first else { super.keyDown(with: event); return }
        let shift = event.modifierFlags.contains(.shift)
        let step = showGrid ? gridSize : 1
        var dx = 0, dy = 0
        switch Int(chars.value) {
        case NSLeftArrowFunctionKey: dx = isRTL ? step : -step
        case NSRightArrowFunctionKey: dx = isRTL ? -step : step
        case NSUpArrowFunctionKey: dy = -step
        case NSDownArrowFunctionKey: dy = step
        case 127, NSDeleteFunctionKey: deleteControls(nil); return
        case 13, 3: if let i = selection.first { editControl(i) } else { editDialogProperties() }; return
        case 9:
            let n = template.controls.count
            guard n > 0 else { return }
            let cur = selection.first ?? -1
            selection = [((cur + (shift ? -1 : 1)) % n + n) % n]
            return
        default: super.keyDown(with: event); return
        }
        guard !selection.isEmpty else { return }
        let before = template
        var t = template
        for i in selection where i < t.controls.count {
            if shift {
                t.controls[i].cx = Int16(clamping: max(1, Int(t.controls[i].cx) + dx))
                t.controls[i].cy = Int16(clamping: max(1, Int(t.controls[i].cy) + dy))
            } else {
                t.controls[i].x = Int16(clamping: Int(t.controls[i].x) + dx)
                t.controls[i].y = Int16(clamping: Int(t.controls[i].y) + dy)
            }
        }
        template = t
        commit(shift ? "Resize Controls" : "Move Controls", from: before)
    }

    // MARK: Commands

    override func selectAll(_ sender: Any?) { selection = Array(template.controls.indices) }

    @objc func copy(_ sender: Any?) {
        let cs = selection.filter { $0 < template.controls.count }.map { template.controls[$0] }
        guard !cs.isEmpty else { return }
        DialogCanvas.clipboard = cs
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cs.map { Decompiler.controlLine($0, isEx: template.isEx) }.joined(separator: "\n"), forType: .string)
    }

    @objc func cut(_ sender: Any?) { copy(sender); deleteControls(sender) }

    @objc func paste(_ sender: Any?) {
        guard !DialogCanvas.clipboard.isEmpty else { return }
        let before = template
        var t = template
        var newSel: [Int] = []
        for var c in DialogCanvas.clipboard {
            c.x = Int16(clamping: Int(c.x) + 8); c.y = Int16(clamping: Int(c.y) + 8)
            if c.id != -1 && t.controls.contains(where: { $0.id == c.id }) { c.id = nextID(t) }
            t.controls.append(c)
            newSel.append(t.controls.count - 1)
        }
        template = t
        selection = newSel
        commit("Paste Controls", from: before)
    }

    @objc func deleteControls(_ sender: Any?) {
        guard !selection.isEmpty else { return }
        let before = template
        var t = template
        for i in selection.sorted(by: >) where i < t.controls.count { t.controls.remove(at: i) }
        template = t
        selection = []
        commit("Delete Controls", from: before)
    }

    @objc func delete(_ sender: Any?) { deleteControls(sender) }

    func nextID(_ t: DialogTemplate) -> Int32 {
        let ids = t.controls.map { $0.id }.filter { $0 > 0 && $0 < 0xFFFF }
        return max(1000, (ids.max() ?? 999) + 1)
    }

    @objc func toggleGrid(_ sender: Any?) {
        showGrid.toggle()
        Prefs.showGrid = showGrid
    }

    @objc func align(_ sender: NSMenuItem) {
        let sel = selection.filter { $0 < template.controls.count }
        guard let first = sel.first else { return }
        let before = template
        var t = template
        let ref = t.controls[first]
        for i in sel {
            switch sender.tag {
            case 0: t.controls[i].x = ref.x
            case 1: t.controls[i].y = ref.y
            case 2: t.controls[i].x = ref.x + ref.cx - t.controls[i].cx
            case 3: t.controls[i].y = ref.y + ref.cy - t.controls[i].cy
            case 4: t.controls[i].x = (t.cx - t.controls[i].cx) / 2
            case 5: t.controls[i].y = (t.cy - t.controls[i].cy) / 2
            case 6: t.controls[i].cx = ref.cx
            case 7: t.controls[i].cy = ref.cy
            case 8: t.controls[i].cx = ref.cx; t.controls[i].cy = ref.cy
            default: break
            }
        }
        if sender.tag == 9 || sender.tag == 10 {
            // distribute evenly
            let horizontal = sender.tag == 9
            let sorted = sel.sorted { horizontal ? t.controls[$0].x < t.controls[$1].x : t.controls[$0].y < t.controls[$1].y }
            if sorted.count > 2 {
                let firstC = t.controls[sorted.first!], lastC = t.controls[sorted.last!]
                let total = sorted.reduce(0) { $0 + Int(horizontal ? t.controls[$1].cx : t.controls[$1].cy) }
                let span = horizontal ? Int(lastC.x + lastC.cx - firstC.x) : Int(lastC.y + lastC.cy - firstC.y)
                let gap = (span - total) / (sorted.count - 1)
                var pos = Int(horizontal ? firstC.x : firstC.y)
                for i in sorted {
                    if horizontal { t.controls[i].x = Int16(clamping: pos); pos += Int(t.controls[i].cx) + gap }
                    else { t.controls[i].y = Int16(clamping: pos); pos += Int(t.controls[i].cy) + gap }
                }
            }
        }
        template = t
        commit("Align Controls", from: before)
    }

    @objc func bringToFront(_ sender: NSMenuItem) {
        guard selection.count == 1, let i = selection.first, i < template.controls.count else { return }
        let before = template
        var t = template
        let c = t.controls.remove(at: i)
        if sender.tag == 0 { t.controls.append(c); template = t; selection = [t.controls.count - 1] }
        else { t.controls.insert(c, at: 0); template = t; selection = [0] }
        commit("Change Tab Order", from: before)
    }

    struct ControlKind { let title: String; let cls: String; let style: UInt32; let text: String; let w: Int16; let h: Int16 }
    static let insertable: [ControlKind] = [
        ControlKind(title: "Push Button", cls: "BUTTON", style: 0x5001_0000, text: "Button", w: 50, h: 14),
        ControlKind(title: "Default Push Button", cls: "BUTTON", style: 0x5001_0001, text: "OK", w: 50, h: 14),
        ControlKind(title: "Check Box", cls: "BUTTON", style: 0x5001_0003, text: "Check", w: 60, h: 10),
        ControlKind(title: "Radio Button", cls: "BUTTON", style: 0x5000_0009, text: "Radio", w: 60, h: 10),
        ControlKind(title: "Group Box", cls: "BUTTON", style: 0x5000_0007, text: "Group", w: 100, h: 60),
        ControlKind(title: "Static Text (Left)", cls: "STATIC", style: 0x5002_0000, text: "Static", w: 60, h: 8),
        ControlKind(title: "Static Text (Center)", cls: "STATIC", style: 0x5002_0001, text: "Static", w: 60, h: 8),
        ControlKind(title: "Static Text (Right)", cls: "STATIC", style: 0x5002_0002, text: "Static", w: 60, h: 8),
        ControlKind(title: "Edit Box", cls: "EDIT", style: 0x5081_0080, text: "", w: 80, h: 12),
        ControlKind(title: "Multi-line Edit", cls: "EDIT", style: 0x50A1_1044, text: "", w: 100, h: 40),
        ControlKind(title: "Combo Box (drop-down list)", cls: "COMBOBOX", style: 0x5021_0003, text: "", w: 80, h: 60),
        ControlKind(title: "Combo Box (drop-down)", cls: "COMBOBOX", style: 0x5021_0042, text: "", w: 80, h: 60),
        ControlKind(title: "List Box", cls: "LISTBOX", style: 0x50A1_0001, text: "", w: 80, h: 50),
        ControlKind(title: "Horizontal Scroll Bar", cls: "SCROLLBAR", style: 0x5000_0000, text: "", w: 80, h: 10),
        ControlKind(title: "Vertical Scroll Bar", cls: "SCROLLBAR", style: 0x5000_0001, text: "", w: 10, h: 60),
        ControlKind(title: "Icon", cls: "STATIC", style: 0x5000_0003, text: "", w: 21, h: 20),
        ControlKind(title: "Bitmap", cls: "STATIC", style: 0x5000_000E, text: "", w: 40, h: 40),
        ControlKind(title: "Etched Horizontal Line", cls: "STATIC", style: 0x5000_0010, text: "", w: 100, h: 1),
        ControlKind(title: "Frame (Etched)", cls: "STATIC", style: 0x5000_0012, text: "", w: 80, h: 40),
        ControlKind(title: "Progress Bar", cls: "msctls_progress32", style: 0x5080_0000, text: "", w: 80, h: 10),
        ControlKind(title: "Trackbar (Slider)", cls: "msctls_trackbar32", style: 0x5001_0001, text: "", w: 80, h: 15),
        ControlKind(title: "Up-Down (Spin)", cls: "msctls_updown32", style: 0x5000_00B6, text: "", w: 11, h: 14),
        ControlKind(title: "List View", cls: "SysListView32", style: 0x5081_0001, text: "", w: 120, h: 60),
        ControlKind(title: "Tree View", cls: "SysTreeView32", style: 0x5081_0027, text: "", w: 100, h: 60),
        ControlKind(title: "Tab Control", cls: "SysTabControl32", style: 0x5001_0000, text: "", w: 120, h: 80),
        ControlKind(title: "Date/Time Picker", cls: "SysDateTimePick32", style: 0x5001_0000, text: "", w: 80, h: 14),
        ControlKind(title: "Month Calendar", cls: "SysMonthCal32", style: 0x5001_0000, text: "", w: 140, h: 100),
        ControlKind(title: "SysLink", cls: "SysLink", style: 0x5001_0000, text: "<a>link</a>", w: 60, h: 10),
        ControlKind(title: "Rich Edit", cls: "RichEdit20W", style: 0x5081_1044, text: "", w: 100, h: 40),
        ControlKind(title: "Hot Key", cls: "msctls_hotkey32", style: 0x5081_0000, text: "", w: 80, h: 14),
        ControlKind(title: "IP Address", cls: "SysIPAddress32", style: 0x5001_0000, text: "", w: 100, h: 14),
        ControlKind(title: "Animation", cls: "SysAnimate32", style: 0x5000_0000, text: "", w: 40, h: 30),
        ControlKind(title: "Custom Control", cls: "CustomClass", style: 0x5001_0000, text: "", w: 60, h: 20),
    ]

    var insertPoint: NSPoint?

    @objc func insertControl(_ sender: NSMenuItem) {
        let k = DialogCanvas.insertable[sender.tag]
        var c = DialogControl()
        c.windowClass = DialogControl.classID(k.cls)
        c.style = k.style
        c.title = .name(k.text)
        c.cx = k.w; c.cy = k.h
        c.id = k.cls == "STATIC" && k.text.isEmpty == false ? -1 : nextID(template)
        var x = Int(template.cx) / 2 - Int(k.w) / 2, y = Int(template.cy) / 2 - Int(k.h) / 2
        if let p = insertPoint, clientRect.contains(p) {
            let (dx, dy) = dluDelta(isRTL ? clientRect.maxX - p.x : p.x - clientOrigin.x, p.y - clientOrigin.y)
            x = isRTL ? dx - Int(k.w) : dx; y = dy
        }
        if showGrid { x = x / gridSize * gridSize; y = y / gridSize * gridSize }
        c.x = Int16(clamping: max(0, x)); c.y = Int16(clamping: max(0, y))
        let before = template
        template.controls.append(c)
        selection = [template.controls.count - 1]
        commit("Insert Control", from: before)
    }

    // MARK: Property editing

    func editControl(_ i: Int) {
        guard i < template.controls.count, let w = window else { return }
        let sheet = ControlPropertiesSheet(control: template.controls[i], isEx: template.isEx)
        sheet.begin(on: w) { [weak self] newControl in
            guard let self = self, let nc = newControl, i < self.template.controls.count else { return }
            let before = self.template
            self.template.controls[i] = nc
            self.commit("Edit Control", from: before)
        }
    }

    @objc func editSelectedControl(_ sender: Any?) {
        if let i = selection.first { editControl(i) } else { editDialogProperties() }
    }

    @objc func editDialogProperties() {
        guard let w = window else { return }
        let sheet = DialogPropertiesSheet(template: template)
        sheet.begin(on: w) { [weak self] newT in
            guard let self = self, let t = newT else { return }
            let before = self.template
            self.template = t
            self.commit("Edit Dialog", from: before)
        }
    }

    @objc func hideDialog(_ sender: Any?) { onHide?() }

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = convert(event.locationInWindow, from: nil)
        insertPoint = p
        if let i = controlIndex(at: p), !selection.contains(i) { selection = [i] }
        let m = NSMenu()
        m.add("Hide Dialog", #selector(hideDialog(_:)), "", [], target: self)
        m.add("Edit Dialog Properties…", #selector(editDialogProperties), "", [], target: self)
        if !selection.isEmpty { m.add("Edit Control…", #selector(editSelectedControl(_:)), "", [], target: self) }
        m.sep()
        let ins = NSMenu()
        for (n, k) in DialogCanvas.insertable.enumerated() { ins.add(k.title, #selector(insertControl(_:)), "", [], target: self, tag: n) }
        let insItem = m.add("Insert Control", nil, "", [])
        m.setSubmenu(ins, for: insItem)
        let al = NSMenu()
        for (n, t) in ["Align Left", "Align Top", "Align Right", "Align Bottom", "Center Horizontally in Dialog", "Center Vertically in Dialog",
                       "Same Width", "Same Height", "Same Size", "Space Evenly Across", "Space Evenly Down"].enumerated() {
            al.add(t, #selector(align(_:)), "", [], target: self, tag: n)
        }
        let alItem = m.add("Align Selected Controls", nil, "", [])
        m.setSubmenu(al, for: alItem)
        alItem.isEnabled = !selection.isEmpty
        let order = NSMenu()
        order.add("Move to End of Tab Order", #selector(bringToFront(_:)), "", [], target: self, tag: 0)
        order.add("Move to Start of Tab Order", #selector(bringToFront(_:)), "", [], target: self, tag: 1)
        let orderItem = m.add("Tab Order", nil, "", [])
        m.setSubmenu(order, for: orderItem)
        orderItem.isEnabled = selection.count == 1
        m.sep()
        m.add("Select All", #selector(selectAll(_:)), "a", .command, target: self)
        m.add("Cut Controls", #selector(cut(_:)), "x", .command, target: self).isEnabled = !selection.isEmpty
        m.add("Copy Controls", #selector(copy(_:)), "c", .command, target: self).isEnabled = !selection.isEmpty
        m.add("Paste Controls", #selector(paste(_:)), "v", .command, target: self).isEnabled = !DialogCanvas.clipboard.isEmpty
        m.add("Delete Controls", #selector(deleteControls(_:)), "", [], target: self).isEnabled = !selection.isEmpty
        m.sep()
        m.add(showGrid ? "Hide Grid" : "Show Grid", #selector(toggleGrid(_:)), "g", .command, target: self)
        return m
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(copy(_:)), #selector(cut(_:)), #selector(deleteControls(_:)), #selector(delete(_:)): return !selection.isEmpty
        case #selector(paste(_:)): return !DialogCanvas.clipboard.isEmpty
        default: return true
        }
    }
}

// MARK: - Control painting

enum ControlPainter {
    static let face = NSColor(calibratedRed: 0.94, green: 0.94, blue: 0.94, alpha: 1)
    static let border = NSColor(calibratedRed: 0.68, green: 0.68, blue: 0.68, alpha: 1)
    static let btnBorder = NSColor(calibratedRed: 0.68, green: 0.68, blue: 0.68, alpha: 1)
    static let blue = NSColor(calibratedRed: 0.0, green: 0.47, blue: 0.84, alpha: 1)

    static func text(_ s: String, font: NSFont, color: NSColor = .black, align: NSTextAlignment = .left, wrap: Bool = true, mnemonic: Bool = true) -> NSAttributedString {
        let para = NSMutableParagraphStyle()
        para.alignment = align
        para.lineBreakMode = wrap ? .byWordWrapping : .byClipping
        let out = NSMutableAttributedString()
        var chars = Array(s)
        var i = 0
        let base: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: para]
        while i < chars.count {
            let c = chars[i]
            if mnemonic && c == "&" && i + 1 < chars.count {
                i += 1
                if chars[i] == "&" { out.append(NSAttributedString(string: "&", attributes: base)) }
                else {
                    var a = base; a[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    out.append(NSAttributedString(string: String(chars[i]), attributes: a))
                }
            } else if c == "\t" {
                out.append(NSAttributedString(string: "    ", attributes: base))
            } else {
                out.append(NSAttributedString(string: String(c), attributes: base))
            }
            i += 1
        }
        chars = []
        return out
    }

    static func drawText(_ s: String, in r: NSRect, font: NSFont, color: NSColor = .black, align: NSTextAlignment = .left, vcenter: Bool = false, wrap: Bool = true, mnemonic: Bool = true) {
        let a = text(s, font: font, color: color, align: align, wrap: wrap, mnemonic: mnemonic)
        var rr = r
        if vcenter {
            let h = a.boundingRect(with: NSSize(width: r.width, height: 10000), options: [.usesLineFragmentOrigin]).height
            rr.origin.y = r.midY - h / 2
            rr.size.height = h + 2
        }
        a.draw(with: rr, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    static func box(_ r: NSRect, fill: NSColor = .white, stroke: NSColor = border) {
        fill.setFill(); r.fill()
        stroke.setStroke(); NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }

    static func arrowButton(_ r: NSRect, down: Bool = true, dir: Int? = nil) {
        // dir: 0 up, 1 down, 2 left, 3 right
        let d = dir ?? (down ? 1 : 0)
        let c = NSPoint(x: r.midX, y: r.midY)
        let s: CGFloat = min(r.width, r.height) * 0.18 + 1
        let p = NSBezierPath()
        switch d {
        case 0: p.move(to: NSPoint(x: c.x - s, y: c.y + s / 2)); p.line(to: NSPoint(x: c.x, y: c.y - s / 2)); p.line(to: NSPoint(x: c.x + s, y: c.y + s / 2))
        case 1: p.move(to: NSPoint(x: c.x - s, y: c.y - s / 2)); p.line(to: NSPoint(x: c.x, y: c.y + s / 2)); p.line(to: NSPoint(x: c.x + s, y: c.y - s / 2))
        case 2: p.move(to: NSPoint(x: c.x + s / 2, y: c.y - s)); p.line(to: NSPoint(x: c.x - s / 2, y: c.y)); p.line(to: NSPoint(x: c.x + s / 2, y: c.y + s))
        default: p.move(to: NSPoint(x: c.x - s / 2, y: c.y - s)); p.line(to: NSPoint(x: c.x + s / 2, y: c.y)); p.line(to: NSPoint(x: c.x - s / 2, y: c.y + s))
        }
        NSColor.darkGray.setStroke(); p.lineWidth = 1.2; p.stroke()
    }

    static func draw(_ c: DialogControl, in r: NSRect, font: NSFont, resources: ResourceSet?, baseY: CGFloat) {
        let disabled = c.style & 0x0800_0000 != 0
        let textColor: NSColor = disabled ? .gray : .black
        let cls = c.className.uppercased()
        let s = c.style
        let hasBorder = s & 0x0080_0000 != 0 || c.exStyle & 0x200 != 0 || c.exStyle & 0x20000 != 0
        func whiteBox() { box(r, fill: disabled ? face : .white, stroke: hasBorder ? border : .clear) }
        switch cls {
        case "BUTTON":
            let type = s & 0xF
            switch type {
            case 2, 3, 5, 6: // checkbox
                let bs: CGFloat = min(13, r.height)
                let leftText = s & 0x20 != 0
                let bx = NSRect(x: leftText ? r.maxX - bs : r.minX, y: r.midY - bs / 2, width: bs, height: bs)
                box(bx, fill: .white, stroke: NSColor(calibratedWhite: 0.2, alpha: 1))
                let tr = NSRect(x: leftText ? r.minX : bx.maxX + 4, y: r.minY, width: r.width - bs - 4, height: r.height)
                drawText(c.text, in: tr, font: font, color: textColor, align: leftText ? .right : .left, vcenter: s & 0x2000 == 0 || true, wrap: s & 0x2000 != 0)
            case 4, 9: // radio
                let bs: CGFloat = min(13, r.height)
                let leftText = s & 0x20 != 0
                let bx = NSRect(x: leftText ? r.maxX - bs : r.minX, y: r.midY - bs / 2, width: bs, height: bs)
                NSColor.white.setFill(); NSBezierPath(ovalIn: bx).fill()
                NSColor(calibratedWhite: 0.2, alpha: 1).setStroke(); NSBezierPath(ovalIn: bx.insetBy(dx: 0.5, dy: 0.5)).stroke()
                let tr = NSRect(x: leftText ? r.minX : bx.maxX + 4, y: r.minY, width: r.width - bs - 4, height: r.height)
                drawText(c.text, in: tr, font: font, color: textColor, align: leftText ? .right : .left, vcenter: true, wrap: s & 0x2000 != 0)
            case 7: // group box
                let a = text(c.text, font: font, color: textColor, wrap: false)
                let th = a.size().height
                let fr = NSRect(x: r.minX, y: r.minY + th / 2, width: r.width, height: r.height - th / 2)
                NSColor(calibratedWhite: 0.8, alpha: 1).setStroke()
                NSBezierPath(rect: fr.insetBy(dx: 0.5, dy: 0.5)).stroke()
                if !c.text.isEmpty {
                    let tw = min(a.size().width, r.width - 16)
                    face.setFill(); NSRect(x: r.minX + 7, y: r.minY, width: tw + 4, height: th).fill()
                    a.draw(with: NSRect(x: r.minX + 9, y: r.minY, width: tw, height: th), options: [.usesLineFragmentOrigin])
                }
            case 0xB, 8: // owner draw / user
                box(r, fill: face, stroke: NSColor.gray)
                drawText(c.text.isEmpty ? "(owner draw)" : c.text, in: r, font: font, color: .gray, align: .center, vcenter: true)
            case 0xE, 0xF: // command link
                box(r, fill: face, stroke: .clear)
                drawText("➜ " + c.text, in: r.insetBy(dx: 6, dy: 2), font: font, color: blue, vcenter: true)
            default: // push buttons
                let isDef = type == 1 || type == 0xD
                let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 2, yRadius: 2)
                NSColor(calibratedRed: 0.88, green: 0.88, blue: 0.88, alpha: 1).setFill(); path.fill()
                (isDef ? blue : btnBorder).setStroke(); path.lineWidth = isDef ? 2 : 1; path.stroke()
                if s & 0x40 != 0 || s & 0x80 != 0 {
                    if let img = FactoryBridge.image(for: c, resources: resources, icon: s & 0x40 != 0) {
                        let sz = img.size
                        img.draw(in: NSRect(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2, width: sz.width, height: sz.height))
                        break
                    }
                }
                var tr = r.insetBy(dx: 4, dy: 1)
                if type == 0xC || type == 0xD {
                    tr.size.width -= 14
                    NSColor.gray.setStroke(); NSBezierPath.strokeLine(from: NSPoint(x: r.maxX - 16, y: r.minY + 3), to: NSPoint(x: r.maxX - 16, y: r.maxY - 3))
                    arrowButton(NSRect(x: r.maxX - 16, y: r.minY, width: 16, height: r.height))
                }
                let align: NSTextAlignment = (s & 0x300) == 0x100 ? .left : ((s & 0x300) == 0x200 ? .right : .center)
                drawText(c.text, in: tr, font: font, color: textColor, align: align, vcenter: true, wrap: s & 0x2000 != 0)
            }
        case "EDIT", "RICHEDIT", "RICHEDIT20A", "RICHEDIT20W", "RICHEDIT50W", "RICHEDIT60W", "MSCTLS_HOTKEY32":
            whiteBox()
            let align: NSTextAlignment = (s & 3) == 1 ? .center : ((s & 3) == 2 ? .right : .left)
            var t = c.text
            if cls == "MSCTLS_HOTKEY32" { t = "None" }
            if s & 0x20 != 0 && !t.isEmpty { t = String(repeating: "•", count: t.count) }
            drawText(t, in: r.insetBy(dx: 3, dy: 2), font: font, color: textColor, align: align, vcenter: s & 4 == 0, wrap: s & 4 != 0, mnemonic: false)
            if s & 0x0020_0000 != 0 { scrollbar(NSRect(x: r.maxX - 17, y: r.minY + 1, width: 16, height: r.height - 2), vertical: true) }
        case "STATIC":
            let type = s & 0x1F
            switch type {
            case 3, 0xE: // icon / bitmap
                if let img = FactoryBridge.image(for: c, resources: resources, icon: type == 3) {
                    var sz = img.size
                    if s & 0x40 != 0 || s & 0x800 == 0, type == 0xE, s & 0x200 == 0 { sz = img.size }
                    if s & 0x200 != 0 { img.draw(in: NSRect(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2, width: sz.width, height: sz.height)) }
                    else { img.draw(in: NSRect(x: r.minX, y: r.minY, width: sz.width, height: sz.height)) }
                } else {
                    NSColor.gray.setStroke()
                    let p = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)); p.setLineDash([2, 2], count: 2, phase: 0); p.stroke()
                    drawText(type == 3 ? "icon" : "bitmap", in: r, font: .systemFont(ofSize: 9), color: .gray, align: .center, vcenter: true)
                }
            case 4: NSColor.black.setFill(); r.fill()
            case 5: NSColor.gray.setFill(); r.fill()
            case 6: NSColor.white.setFill(); r.fill()
            case 7: NSColor.black.setStroke(); NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
            case 8: NSColor.gray.setStroke(); NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
            case 9: NSColor.white.setStroke(); NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
            case 0x10:
                NSColor(calibratedWhite: 0.63, alpha: 1).setFill(); NSRect(x: r.minX, y: r.minY, width: r.width, height: 1).fill()
                NSColor.white.setFill(); NSRect(x: r.minX, y: r.minY + 1, width: r.width, height: 1).fill()
            case 0x11:
                NSColor(calibratedWhite: 0.63, alpha: 1).setFill(); NSRect(x: r.minX, y: r.minY, width: 1, height: r.height).fill()
                NSColor.white.setFill(); NSRect(x: r.minX + 1, y: r.minY, width: 1, height: r.height).fill()
            case 0x12:
                NSColor(calibratedWhite: 0.63, alpha: 1).setStroke(); NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
                NSColor.white.setStroke(); NSBezierPath(rect: r.insetBy(dx: 1.5, dy: 1.5)).stroke()
            case 0xD, 0xA, 0xF:
                NSColor.gray.setStroke()
                let p = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)); p.setLineDash([2, 2], count: 2, phase: 0); p.stroke()
            default:
                let align: NSTextAlignment = type == 1 ? .center : (type == 2 ? .right : .left)
                if s & 0x1000 != 0 { box(r, fill: face, stroke: NSColor.gray) }
                drawText(c.text, in: r, font: font, color: textColor, align: align, vcenter: s & 0x200 != 0, wrap: type != 0xB && type != 0xC, mnemonic: s & 0x80 == 0)
            }
        case "LISTBOX":
            whiteBox()
            if s & 0x0020_0000 != 0 { scrollbar(NSRect(x: r.maxX - 17, y: r.minY + 1, width: 16, height: r.height - 2), vertical: true) }
        case "COMBOBOX", "COMBOBOXEX32":
            let type = s & 3
            if type == 1 {
                let eh = min(r.height, (baseY * 12 / 8).rounded())
                box(NSRect(x: r.minX, y: r.minY, width: r.width, height: eh))
                box(NSRect(x: r.minX, y: r.minY + eh, width: r.width, height: r.height - eh))
            } else {
                box(r, fill: type == 3 ? NSColor(calibratedWhite: 0.9, alpha: 1) : .white)
                arrowButton(NSRect(x: r.maxX - 17, y: r.minY, width: 17, height: r.height))
                drawText(c.text, in: r.insetBy(dx: 3, dy: 1), font: font, color: textColor, vcenter: true, wrap: false, mnemonic: false)
            }
        case "SCROLLBAR":
            if s & 8 != 0 || s & 0x10 != 0 { face.setFill(); r.fill(); break }
            scrollbar(r, vertical: s & 1 != 0)
        case "MSCTLS_PROGRESS32":
            box(r, fill: NSColor(calibratedWhite: 0.9, alpha: 1))
            let vertical = s & 4 != 0
            NSColor(calibratedRed: 0.02, green: 0.69, blue: 0.14, alpha: 1).setFill()
            if vertical { NSRect(x: r.minX + 1, y: r.maxY - r.height * 0.4, width: r.width - 2, height: r.height * 0.4 - 1).fill() }
            else { NSRect(x: r.minX + 1, y: r.minY + 1, width: (r.width - 2) * 0.4, height: r.height - 2).fill() }
        case "MSCTLS_TRACKBAR32":
            let vertical = s & 2 != 0
            NSColor(calibratedWhite: 0.85, alpha: 1).setFill()
            if vertical {
                NSRect(x: r.midX - 2, y: r.minY + 6, width: 4, height: r.height - 12).fill()
                blue.setFill(); NSBezierPath(roundedRect: NSRect(x: r.midX - 8, y: r.minY + 4, width: 16, height: 8), xRadius: 2, yRadius: 2).fill()
            } else {
                NSRect(x: r.minX + 6, y: r.midY - 2, width: r.width - 12, height: 4).fill()
                blue.setFill(); NSBezierPath(roundedRect: NSRect(x: r.minX + 4, y: r.midY - 8, width: 8, height: 16), xRadius: 2, yRadius: 2).fill()
                if s & 1 != 0 && s & 0x10 == 0 {
                    NSColor.darkGray.setFill()
                    var x = r.minX + 8
                    while x < r.maxX - 6 { NSRect(x: x, y: r.maxY - 4, width: 1, height: 3).fill(); x += max(6, (r.width - 16) / 10) }
                }
            }
        case "MSCTLS_UPDOWN32":
            let horz = s & 0x40 != 0
            if horz {
                box(NSRect(x: r.minX, y: r.minY, width: r.width / 2, height: r.height), fill: face); arrowButton(NSRect(x: r.minX, y: r.minY, width: r.width / 2, height: r.height), dir: 2)
                box(NSRect(x: r.midX, y: r.minY, width: r.width / 2, height: r.height), fill: face); arrowButton(NSRect(x: r.midX, y: r.minY, width: r.width / 2, height: r.height), dir: 3)
            } else {
                box(NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height / 2), fill: face); arrowButton(NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height / 2), dir: 0)
                box(NSRect(x: r.minX, y: r.midY, width: r.width, height: r.height / 2), fill: face); arrowButton(NSRect(x: r.minX, y: r.midY, width: r.width, height: r.height / 2), dir: 1)
            }
        case "SYSLISTVIEW32":
            whiteBox()
            if s & 3 == 1 && s & 0x4000 == 0 {
                let hr = NSRect(x: r.minX + 1, y: r.minY + 1, width: r.width - 2, height: 18)
                face.setFill(); hr.fill()
                NSColor(calibratedWhite: 0.85, alpha: 1).setFill()
                var x = r.minX + 80
                while x < r.maxX { NSRect(x: x, y: r.minY + 2, width: 1, height: 16).fill(); x += 80 }
            }
        case "SYSTREEVIEW32":
            whiteBox()
            if s & 2 != 0 {
                NSColor.lightGray.setStroke()
                let p = NSBezierPath(); p.setLineDash([1, 1], count: 2, phase: 0)
                p.move(to: NSPoint(x: r.minX + 10, y: r.minY + 8)); p.line(to: NSPoint(x: r.minX + 10, y: min(r.maxY - 4, r.minY + 40)))
                p.stroke()
            }
        case "SYSTABCONTROL32":
            let th: CGFloat = 20
            NSColor.white.setFill(); NSRect(x: r.minX, y: r.minY + th, width: r.width, height: r.height - th).fill()
            border.setStroke(); NSBezierPath(rect: NSRect(x: r.minX, y: r.minY + th, width: r.width, height: r.height - th).insetBy(dx: 0.5, dy: 0.5)).stroke()
            for (k, name) in ["Tab 1", "Tab 2"].enumerated() {
                let tr = NSRect(x: r.minX + CGFloat(k) * 50 + 2, y: r.minY + 2, width: 48, height: th - 1)
                box(tr, fill: k == 0 ? .white : face)
                drawText(name, in: tr, font: font, align: .center, vcenter: true, wrap: false)
            }
        case "SYSDATETIMEPICK32":
            box(r)
            drawText(s & 9 == 9 ? "12:00:00" : "01/01/2025", in: r.insetBy(dx: 3, dy: 1), font: font, vcenter: true, wrap: false, mnemonic: false)
            if s & 1 == 0 { arrowButton(NSRect(x: r.maxX - 17, y: r.minY, width: 17, height: r.height)) }
        case "SYSMONTHCAL32":
            box(r)
            let hr = NSRect(x: r.minX + 1, y: r.minY + 1, width: r.width - 2, height: min(20, r.height / 5))
            drawText("January 2025", in: hr, font: font, align: .center, vcenter: true, wrap: false)
            NSColor(calibratedWhite: 0.85, alpha: 1).setFill()
            let gy = hr.maxY + 4, cw = (r.width - 8) / 7, chh = (r.maxY - gy - 4) / 6
            if cw > 4 && chh > 4 {
                for row in 0..<6 { for col in 0..<7 where (row + col) % 2 == 0 { NSRect(x: r.minX + 4 + CGFloat(col) * cw + cw / 2 - 1, y: gy + CGFloat(row) * chh + chh / 2 - 1, width: 2, height: 2).fill() } }
            }
        case "SYSLINK":
            let plain = c.text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            let a = NSMutableAttributedString(attributedString: text(plain, font: font, color: blue, mnemonic: false))
            a.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: a.length))
            a.draw(with: r, options: [.usesLineFragmentOrigin])
        case "SYSIPADDRESS32":
            box(r)
            for k in 1...3 { drawText(".", in: NSRect(x: r.minX + r.width * CGFloat(k) / 4 - 3, y: r.minY, width: 6, height: r.height), font: font, align: .center, vcenter: true, wrap: false, mnemonic: false) }
        case "SYSANIMATE32":
            NSColor.gray.setStroke()
            let p = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)); p.setLineDash([2, 2], count: 2, phase: 0); p.stroke()
            drawText("animation", in: r, font: .systemFont(ofSize: 9), color: .gray, align: .center, vcenter: true)
        case "MSCTLS_STATUSBAR32":
            face.setFill(); r.fill()
            drawText(c.text, in: r.insetBy(dx: 4, dy: 1), font: font, vcenter: true, wrap: false)
        default:
            NSColor(calibratedWhite: 0.97, alpha: 1).setFill(); r.fill()
            NSColor.gray.setStroke()
            let p = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)); p.setLineDash([3, 2], count: 2, phase: 0); p.stroke()
            drawText(c.className + (c.text.isEmpty ? "" : "\n" + c.text), in: r.insetBy(dx: 2, dy: 1), font: .systemFont(ofSize: 9), color: .darkGray, align: .center, vcenter: true, mnemonic: false)
        }
    }

    static func scrollbar(_ r: NSRect, vertical: Bool) {
        NSColor(calibratedWhite: 0.94, alpha: 1).setFill(); r.fill()
        if vertical {
            arrowButton(NSRect(x: r.minX, y: r.minY, width: r.width, height: min(17, r.height / 2)), dir: 0)
            arrowButton(NSRect(x: r.minX, y: r.maxY - min(17, r.height / 2), width: r.width, height: min(17, r.height / 2)), dir: 1)
            NSColor(calibratedWhite: 0.8, alpha: 1).setFill()
            if r.height > 50 { NSRect(x: r.minX + 3, y: r.minY + 18, width: r.width - 6, height: min(30, r.height - 36)).fill() }
        } else {
            arrowButton(NSRect(x: r.minX, y: r.minY, width: min(17, r.width / 2), height: r.height), dir: 2)
            arrowButton(NSRect(x: r.maxX - min(17, r.width / 2), y: r.minY, width: min(17, r.width / 2), height: r.height), dir: 3)
            NSColor(calibratedWhite: 0.8, alpha: 1).setFill()
            if r.width > 50 { NSRect(x: r.minX + 18, y: r.minY + 3, width: min(30, r.width - 36), height: r.height - 6).fill() }
        }
    }
}

enum FactoryBridge {
    static func image(for c: DialogControl, resources: ResourceSet?, icon: Bool) -> NSImage? {
        ImageFactory.controlImage(c.title, isIcon: icon, set: resources)
    }
}

// MARK: - Designer panel

final class DialogDesignerPanel: NSPanel {
    let canvas = DialogCanvas(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    let scroll = NSScrollView()

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 560, height: 420), styleMask: [.titled, .closable, .resizable, .utilityWindow],
                   backing: .buffered, defer: true)
        title = "Dialog"
        isFloatingPanel = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        scroll.documentView = canvas
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .underPageBackgroundColor
        let help = NSTextField(labelWithString: "Double-click to edit • Right-click for more options • Arrows move, ⇧-arrows resize")
        help.font = .systemFont(ofSize: 10)
        help.textColor = .secondaryLabelColor
        let content = NSView()
        for v in [scroll, help] { v.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(v) }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor), scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor), scroll.bottomAnchor.constraint(equalTo: help.topAnchor, constant: -3),
            help.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8), help.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -4),
        ])
        contentView = content
    }

    func load(_ t: DialogTemplate, name: String, resources: ResourceSet?) {
        canvas.resources = resources
        canvas.selection = canvas.selection.filter { $0 < t.controls.count }
        canvas.template = t
        title = "Dialog - \(name)"
        let f = canvas.frameRect
        let desired = NSSize(width: min(1200, f.maxX + canvas.margin + 4), height: min(900, f.maxY + canvas.margin + 24))
        if !isVisible { setContentSize(desired) }
        canvas.updateSize()
    }
}
