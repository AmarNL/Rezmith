import AppKit
import RezmithCore

/// WYSIWYG menu designer: a menu bar with drop-down columns for the selected path.
final class MenuCanvas: NSView, NSMenuItemValidation {
    var tmpl = MenuTemplate() { didSet { clampSelection(); needsDisplay = true } }
    /// Path of the selected item; a final index equal to the child count refers to the "[+]" placeholder.
    var selection: [Int] = [] { didSet { needsDisplay = true } }
    var onChange: ((MenuTemplate, String) -> Void)?

    private let font = NSFont(name: "Segoe UI", size: 12) ?? NSFont(name: "Tahoma", size: 12) ?? .systemFont(ofSize: 12)
    private let barHeight: CGFloat = 22
    private let itemHeight: CGFloat = 22
    private let sepHeight: CGFloat = 9
    private var hitAreas: [(NSRect, [Int])] = []

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    // MARK: Model helpers

    func items(at path: [Int]) -> [MenuItem]? {
        var list = tmpl.items
        for i in path {
            guard i < list.count, let ch = list[i].children else { return nil }
            list = ch
        }
        return list
    }

    func item(at path: [Int]) -> MenuItem? {
        guard let last = path.last, let list = items(at: Array(path.dropLast())), last < list.count else { return nil }
        return list[last]
    }

    private func modify(_ path: [Int], _ list: inout [MenuItem], _ f: (inout [MenuItem]) -> Void) {
        if path.isEmpty { f(&list); return }
        let i = path[0]
        guard i < list.count else { return }
        var ch = list[i].children ?? []
        modify(Array(path.dropFirst()), &ch, f)
        list[i].children = ch
    }

    /// Applies `f` to the list that contains the item at `parentPath`.
    func edit(listAt parentPath: [Int], _ name: String, _ f: (inout [MenuItem]) -> Void) {
        let before = tmpl
        var m = tmpl
        modify(parentPath, &m.items, f)
        tmpl = m
        commit(name, before: before)
    }

    func commit(_ name: String, before: MenuTemplate) {
        guard before != tmpl else { return }
        let new = tmpl
        registerUndo(old: before, new: new, name: name)
        onChange?(tmpl, name)
    }

    private func registerUndo(old: MenuTemplate, new: MenuTemplate, name: String) {
        guard let um = window?.undoManager else { return }
        um.registerUndo(withTarget: self) { [weak self] t in
            t.tmpl = old
            self?.registerUndo(old: new, new: old, name: name)
            self?.onChange?(old, name)
        }
        um.setActionName(name)
    }

    private func clampSelection() {
        var p: [Int] = []
        var list: [MenuItem]? = tmpl.items
        for i in selection {
            guard let l = list, i <= l.count else { break }
            p.append(i)
            list = i < l.count ? l[i].children : nil
        }
        if p != selection { selection = p }
    }

    // MARK: Drawing

    func caption(_ it: MenuItem) -> (String, String) {
        let parts = it.text.components(separatedBy: "\t")
        return (parts[0], parts.count > 1 ? parts[1...].joined(separator: " ") : "")
    }

    private func attr(_ s: String, color: NSColor) -> NSAttributedString {
        ControlPainter.text(s, font: font, color: color, wrap: false)
    }

    func isGrayed(_ it: MenuItem) -> Bool { tmpl.isEx ? it.state & 3 != 0 : it.flags & 3 != 0 }
    func isChecked(_ it: MenuItem) -> Bool { tmpl.isEx ? it.state & 8 != 0 : it.flags & 8 != 0 }
    func isRadio(_ it: MenuItem) -> Bool { tmpl.isEx && it.type & 0x200 != 0 }
    func isBreak(_ it: MenuItem) -> Bool { (tmpl.isEx ? it.type : UInt32(it.flags)) & 0x60 != 0 }

    override func draw(_ dirtyRect: NSRect) {
        hitAreas = []
        NSColor.underPageBackgroundColor.setFill(); bounds.fill()
        let origin = NSPoint(x: 20, y: 20)
        // menu bar
        var x = origin.x
        let barItems = tmpl.items
        var barRects: [NSRect] = []
        let widths = barItems.map { attr(caption($0).0, color: .black).size().width + 18 } + [34]
        let barWidth = max(300, widths.reduce(0, +) + 20)
        let bar = NSRect(x: origin.x, y: origin.y, width: barWidth, height: barHeight)
        NSColor.white.setFill(); bar.fill()
        NSColor(calibratedWhite: 0.85, alpha: 1).setStroke(); NSBezierPath(rect: bar.insetBy(dx: 0.5, dy: 0.5)).stroke()
        for (i, it) in barItems.enumerated() {
            let r = NSRect(x: x, y: origin.y, width: widths[i], height: barHeight)
            barRects.append(r)
            let sel = selection.first == i
            if sel {
                NSColor(calibratedRed: 0.8, green: 0.91, blue: 0.99, alpha: 1).setFill(); r.fill()
                NSColor(calibratedRed: 0.6, green: 0.82, blue: 0.98, alpha: 1).setStroke(); NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
            }
            let a = attr(caption(it).0, color: isGrayed(it) ? .gray : .black)
            a.draw(at: NSPoint(x: r.minX + 9, y: r.midY - a.size().height / 2))
            hitAreas.append((r, [i]))
            x += widths[i]
        }
        let plus = NSRect(x: x, y: origin.y, width: 34, height: barHeight)
        drawPlaceholder(plus, selected: selection == [barItems.count])
        hitAreas.append((plus, [barItems.count]))

        // drop-down columns along the selected path
        var path: [Int] = []
        var anchor = NSPoint(x: barRects.first?.minX ?? plus.minX, y: bar.maxY)
        for (depth, idx) in selection.enumerated() {
            path.append(idx)
            guard let it = item(at: path), let children = it.children else { break }
            if depth == 0 { anchor = NSPoint(x: barRects[idx].minX, y: bar.maxY) }
            let col = drawColumn(children, parent: path, at: anchor)
            // next column anchors to the selected child row
            if depth + 1 < selection.count, let rowRect = hitAreas.first(where: { $0.1 == path + [selection[depth + 1]] })?.0 {
                anchor = NSPoint(x: col.maxX - 2, y: rowRect.minY - 3)
            }
        }
        if selection.isEmpty && barItems.isEmpty {
            let hint = NSAttributedString(string: "Click [+] to add a menu item. Double-click an item to edit it, right-click for more options.",
                                          attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
            hint.draw(at: NSPoint(x: origin.x, y: bar.maxY + 12))
        }
    }

    private func drawPlaceholder(_ r: NSRect, selected: Bool) {
        if selected { NSColor(calibratedRed: 0.8, green: 0.91, blue: 0.99, alpha: 1).setFill(); r.fill() }
        NSColor.gray.setStroke()
        let p = NSBezierPath(rect: r.insetBy(dx: 3.5, dy: 3.5)); p.setLineDash([2, 2], count: 2, phase: 0); p.stroke()
        let a = NSAttributedString(string: "+", attributes: [.font: NSFont.boldSystemFont(ofSize: 12), .foregroundColor: NSColor.gray])
        a.draw(at: NSPoint(x: r.midX - a.size().width / 2, y: r.midY - a.size().height / 2))
    }

    @discardableResult
    private func drawColumn(_ items: [MenuItem], parent: [Int], at p: NSPoint) -> NSRect {
        var labelW: CGFloat = 80, keyW: CGFloat = 0
        for it in items where !it.isSeparator {
            let (c, k) = caption(it)
            labelW = max(labelW, attr(c, color: .black).size().width)
            if !k.isEmpty { keyW = max(keyW, attr(k, color: .black).size().width) }
        }
        let width = 28 + labelW + (keyW > 0 ? keyW + 30 : 0) + 30
        var h: CGFloat = 6
        for it in items { h += it.isSeparator ? sepHeight : itemHeight }
        h += itemHeight
        let r = NSRect(x: p.x, y: p.y, width: width, height: h)
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow(); sh.shadowBlurRadius = 6; sh.shadowOffset = NSSize(width: 2, height: -2); sh.shadowColor = NSColor.black.withAlphaComponent(0.3); sh.set()
        NSColor(calibratedWhite: 0.98, alpha: 1).setFill(); r.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor(calibratedWhite: 0.8, alpha: 1).setStroke(); NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)).stroke()
        var y = r.minY + 3
        for (i, it) in items.enumerated() {
            let path = parent + [i]
            let rh = it.isSeparator ? sepHeight : itemHeight
            let row = NSRect(x: r.minX + 2, y: y, width: r.width - 4, height: rh)
            let sel = selection.count >= path.count && Array(selection.prefix(path.count)) == path
            if sel {
                NSColor(calibratedRed: 0.8, green: 0.91, blue: 0.99, alpha: 1).setFill(); row.fill()
                if selection == path { NSColor(calibratedRed: 0.4, green: 0.7, blue: 0.95, alpha: 1).setStroke(); NSBezierPath(rect: row.insetBy(dx: 0.5, dy: 0.5)).stroke() }
            }
            if it.isSeparator {
                NSColor(calibratedWhite: 0.82, alpha: 1).setFill()
                NSRect(x: row.minX + 26, y: row.midY, width: row.width - 30, height: 1).fill()
            } else {
                let (c, k) = caption(it)
                let col: NSColor = isGrayed(it) ? .gray : .black
                let a = attr(c, color: col)
                a.draw(at: NSPoint(x: row.minX + 26, y: row.midY - a.size().height / 2))
                if !k.isEmpty {
                    let ka = attr(k, color: col)
                    ka.draw(at: NSPoint(x: row.minX + 26 + labelW + 30, y: row.midY - ka.size().height / 2))
                }
                if isChecked(it) {
                    let m = NSAttributedString(string: isRadio(it) ? "●" : "✓", attributes: [.font: NSFont.systemFont(ofSize: isRadio(it) ? 8 : 12), .foregroundColor: col])
                    m.draw(at: NSPoint(x: row.minX + 8, y: row.midY - m.size().height / 2))
                }
                if it.isPopup {
                    ControlPainter.arrowButton(NSRect(x: row.maxX - 18, y: row.minY, width: 14, height: row.height), dir: 3)
                }
                if isBreak(it) {
                    NSColor.systemOrange.setFill(); NSRect(x: row.minX, y: row.minY + 2, width: 2, height: row.height - 4).fill()
                }
            }
            hitAreas.append((row, path))
            y += rh
        }
        let prow = NSRect(x: r.minX + 2, y: y, width: r.width - 4, height: itemHeight)
        drawPlaceholder(NSRect(x: prow.minX, y: prow.minY, width: 40, height: prow.height), selected: selection == parent + [items.count])
        hitAreas.append((NSRect(x: prow.minX, y: prow.minY, width: prow.width, height: prow.height), parent + [items.count]))
        if r.maxX + 40 > frame.width || r.maxY + 40 > frame.height {
            setFrameSize(NSSize(width: max(frame.width, r.maxX + 40), height: max(frame.height, r.maxY + 40)))
        }
        return r
    }

    // MARK: Interaction

    func path(at p: NSPoint) -> [Int]? {
        hitAreas.reversed().first(where: { $0.0.contains(p) })?.1
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        guard let path = path(at: p) else { return }
        selection = path
        let isPlaceholder = item(at: path) == nil
        if isPlaceholder {
            if event.clickCount >= 1 { insertItem(at: path, kind: 0) }
        } else if event.clickCount == 2 {
            editSelected(nil)
        }
    }

    override func keyDown(with event: NSEvent) {
        guard let ch = event.charactersIgnoringModifiers?.unicodeScalars.first else { return }
        switch Int(ch.value) {
        case 127, NSDeleteFunctionKey: deleteItem(nil)
        case 13, 3: editSelected(nil)
        case NSUpArrowFunctionKey: step(-1, vertical: true)
        case NSDownArrowFunctionKey: step(1, vertical: true)
        case NSLeftArrowFunctionKey: step(-1, vertical: false)
        case NSRightArrowFunctionKey: step(1, vertical: false)
        default: super.keyDown(with: event)
        }
    }

    private func step(_ d: Int, vertical: Bool) {
        guard !selection.isEmpty else { selection = [0]; return }
        if selection.count == 1 {
            if vertical { if d > 0, item(at: selection)?.children != nil { selection.append(0) } }
            else { selection[0] = max(0, min(tmpl.items.count, selection[0] + d)) }
            return
        }
        if vertical {
            let n = items(at: Array(selection.dropLast()))?.count ?? 0
            selection[selection.count - 1] = max(0, min(n, selection.last! + d))
        } else if d > 0, item(at: selection)?.children != nil {
            selection.append(0)
        } else if d < 0 {
            selection.removeLast()
        }
    }

    // MARK: Commands

    /// kind: 0 = normal item, 1 = popup, 2 = separator
    func insertItem(at path: [Int], kind: Int) {
        guard let idx = path.last else { return }
        let parent = Array(path.dropLast())
        var it = MenuItem()
        switch kind {
        case 1: it = MenuItem(text: "&Popup", id: 0, children: [])
        case 2:
            if tmpl.isEx { it.type = 0x800 } else { it.flags = 0x800 }
        default: it = MenuItem(text: "&Item", id: nextID())
        }
        if parent.isEmpty && kind == 0 { it = MenuItem(text: "&Menu", id: 0, children: []) }
        edit(listAt: parent, "Insert Menu Item") { list in list.insert(it, at: min(idx, list.count)) }
        selection = path
        if kind != 2 { editSelected(nil) }
    }

    func nextID() -> UInt32 {
        var maxID: UInt32 = 100
        func walk(_ l: [MenuItem]) { for i in l { if i.children == nil, i.id < 0xFFFF { maxID = max(maxID, i.id) }; if let c = i.children { walk(c) } } }
        walk(tmpl.items)
        return maxID + 1
    }

    @objc func insertNormal(_ s: Any?) { insertItem(at: selection.isEmpty ? [tmpl.items.count] : selection, kind: 0) }
    @objc func insertPopup(_ s: Any?) { insertItem(at: selection.isEmpty ? [tmpl.items.count] : selection, kind: 1) }
    @objc func insertSeparator(_ s: Any?) { if selection.count > 1 { insertItem(at: selection, kind: 2) } }

    @objc func deleteItem(_ s: Any?) {
        guard item(at: selection) != nil, let idx = selection.last else { return }
        let parent = Array(selection.dropLast())
        edit(listAt: parent, "Delete Menu Item") { list in list.remove(at: idx) }
    }

    @objc func moveItem(_ sender: NSMenuItem) {
        guard item(at: selection) != nil, let idx = selection.last else { return }
        let parent = Array(selection.dropLast())
        let n = items(at: parent)?.count ?? 0
        let to = idx + sender.tag
        guard to >= 0, to < n else { return }
        edit(listAt: parent, "Move Menu Item") { list in list.swapAt(idx, to) }
        selection[selection.count - 1] = to
    }

    @objc func editSelected(_ s: Any?) {
        guard let it = item(at: selection), let w = window, let idx = selection.last else { return }
        let parent = Array(selection.dropLast())
        MenuItemSheet(item: it, isEx: tmpl.isEx, topLevel: parent.isEmpty).begin(on: w) { [weak self] newItem in
            guard let self = self, let ni = newItem else { return }
            self.edit(listAt: parent, "Edit Menu Item") { list in if idx < list.count { list[idx] = ni } }
        }
    }

    @objc func copy(_ sender: Any?) {
        guard let it = item(at: selection) else { return }
        MenuCanvas.clipboard = it
    }
    @objc func cut(_ sender: Any?) { copy(sender); deleteItem(sender) }
    @objc func paste(_ sender: Any?) {
        guard let it = MenuCanvas.clipboard, let idx = selection.last else { return }
        let parent = Array(selection.dropLast())
        edit(listAt: parent, "Paste Menu Item") { list in list.insert(it, at: min(idx, list.count)) }
    }
    static var clipboard: MenuItem?

    override func menu(for event: NSEvent) -> NSMenu? {
        let p = convert(event.locationInWindow, from: nil)
        if let path = path(at: p) { selection = path }
        let m = NSMenu()
        let has = item(at: selection) != nil
        m.add("Edit Item…", #selector(editSelected(_:)), "", [], target: self).isEnabled = has
        m.sep()
        m.add("Insert Item", #selector(insertNormal(_:)), "", [], target: self)
        m.add("Insert Popup (sub-menu)", #selector(insertPopup(_:)), "", [], target: self)
        m.add("Insert Separator", #selector(insertSeparator(_:)), "", [], target: self).isEnabled = selection.count > 1
        m.sep()
        m.add("Move Up / Left", #selector(moveItem(_:)), "", [], target: self, tag: -1).isEnabled = has
        m.add("Move Down / Right", #selector(moveItem(_:)), "", [], target: self, tag: 1).isEnabled = has
        m.sep()
        m.add("Cut", #selector(cut(_:)), "", [], target: self).isEnabled = has
        m.add("Copy", #selector(copy(_:)), "", [], target: self).isEnabled = has
        m.add("Paste", #selector(paste(_:)), "", [], target: self).isEnabled = MenuCanvas.clipboard != nil
        m.add("Delete", #selector(deleteItem(_:)), "", [], target: self).isEnabled = has
        return m
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(copy(_:)), #selector(cut(_:)): return item(at: selection) != nil
        case #selector(paste(_:)): return MenuCanvas.clipboard != nil && !selection.isEmpty
        default: return true
        }
    }
}

// MARK: - Menu item editor

final class MenuItemSheet {
    let item: MenuItem
    let isEx: Bool
    let topLevel: Bool
    init(item: MenuItem, isEx: Bool, topLevel: Bool) { self.item = item; self.isEx = isEx; self.topLevel = topLevel }

    static let keys: [(String, String)] = {
        var k: [(String, String)] = [("(none)", "")]
        for c in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789" { k.append((String(c), String(c))) }
        for i in 1...12 { k.append(("F\(i)", "F\(i)")) }
        for n in ["Del", "Ins", "Home", "End", "PgUp", "PgDn", "Tab", "Enter", "Esc", "Space", "Backspace", "Left", "Right", "Up", "Down", "+", "-", "Num +", "Num -"] { k.append((n, n)) }
        return k
    }()

    func begin(on window: NSWindow, _ done: @escaping (MenuItem?) -> Void) {
        let it = item
        let s = FormSheet(title: "Menu Item", width: 460)
        let parts = it.text.components(separatedBy: "\t")
        let captionF = s.field(parts[0], width: 280)
        s.row("Caption", captionF)
        // parse shortcut "Ctrl+Shift+X"
        var shortcut = parts.count > 1 ? parts[1...].joined(separator: "\t") : ""
        let ctrl = NSButton(checkboxWithTitle: "Ctrl", target: nil, action: nil)
        let shift = NSButton(checkboxWithTitle: "Shift", target: nil, action: nil)
        let alt = NSButton(checkboxWithTitle: "Alt", target: nil, action: nil)
        for (b, p) in [(ctrl, "Ctrl+"), (shift, "Shift+"), (alt, "Alt+")] {
            if let r = shortcut.range(of: p, options: .caseInsensitive) { b.state = .on; shortcut.removeSubrange(r) }
        }
        let keyBox = NSComboBox()
        keyBox.addItems(withObjectValues: MenuItemSheet.keys.map { $0.0 })
        keyBox.stringValue = shortcut.isEmpty ? "(none)" : shortcut
        keyBox.widthAnchor.constraint(equalToConstant: 110).isActive = true
        let isSep = it.isSeparator
        if !topLevel { s.row("Shortcut", NSStackView(views: [ctrl, shift, alt, keyBox])) }
        let idF = s.field(String(it.id), width: 120)
        if !it.isPopup || isEx { s.row(it.isPopup ? "ID" : "Command ID", idF) }
        let helpF = s.field(String(it.helpID), width: 120)
        if isEx && it.isPopup { s.row("Help ID", helpF) }
        let sep = NSButton(checkboxWithTitle: "Separator", target: nil, action: nil); sep.state = isSep ? .on : .off
        if !it.isPopup && !topLevel { s.row("Type", sep) }
        let opt = isEx ? it.state : UInt32(it.flags)
        let typ = isEx ? it.type : UInt32(it.flags)
        let checked = NSButton(checkboxWithTitle: "Checked", target: nil, action: nil); checked.state = opt & 8 != 0 ? .on : .off
        let grayed = NSButton(checkboxWithTitle: isEx ? "Disabled (grayed)" : "Grayed", target: nil, action: nil); grayed.state = opt & 1 != 0 ? .on : .off
        let inactive = NSButton(checkboxWithTitle: "Inactive", target: nil, action: nil); inactive.state = (!isEx && opt & 2 != 0) ? .on : .off
        let radio = NSButton(checkboxWithTitle: "Radio check", target: nil, action: nil); radio.state = typ & 0x200 != 0 && isEx ? .on : .off
        let deflt = NSButton(checkboxWithTitle: "Default", target: nil, action: nil); deflt.state = isEx && opt & 0x1000 != 0 ? .on : .off
        let hilite = NSButton(checkboxWithTitle: "Highlighted", target: nil, action: nil); hilite.state = isEx && opt & 0x80 != 0 ? .on : .off
        let right = NSButton(checkboxWithTitle: "Right justify (HELP)", target: nil, action: nil); right.state = typ & 0x4000 != 0 ? .on : .off
        let owner = NSButton(checkboxWithTitle: "Owner drawn", target: nil, action: nil); owner.state = typ & 0x100 != 0 ? .on : .off
        let rtl = NSButton(checkboxWithTitle: "Right-to-left order", target: nil, action: nil); rtl.state = isEx && typ & 0x2000 != 0 ? .on : .off
        let brk = NSPopUpButton()
        brk.addItems(withTitles: ["No break", "MENUBREAK (new column)", "MENUBARBREAK (new column with bar)"])
        brk.selectItem(at: typ & 0x40 != 0 ? 1 : (typ & 0x20 != 0 ? 2 : 0))
        var opts: [NSView] = [checked, grayed]
        if !isEx { opts.append(inactive) }
        if isEx { opts += [radio, deflt, hilite] }
        let g = NSGridView()
        var rowViews: [NSView] = []
        for v in opts + [right, owner] + (isEx ? [rtl] : []) {
            rowViews.append(v)
            if rowViews.count == 3 { g.addRow(with: rowViews); rowViews = [] }
        }
        if !rowViews.isEmpty { while rowViews.count < 3 { rowViews.append(NSView()) }; g.addRow(with: rowViews) }
        s.row("Options", g)
        s.row("Break", brk)
        var result = it
        s.validate = {
            do {
                var text = captionF.stringValue
                let key = keyBox.stringValue.trimmingCharacters(in: .whitespaces)
                if !self.topLevel, !key.isEmpty, key != "(none)" {
                    var sc = ""
                    if ctrl.state == .on { sc += "Ctrl+" }
                    if shift.state == .on { sc += "Shift+" }
                    if alt.state == .on { sc += "Alt+" }
                    text += "\t" + sc + key
                }
                let sepOn = sep.state == .on && !it.isPopup
                result.text = sepOn ? "" : text
                result.id = sepOn ? 0 : UInt32(truncatingIfNeeded: try RCCompiler.evaluateNumber(idF.stringValue))
                if self.isEx {
                    var t: UInt32 = 0, st: UInt32 = 0
                    if sepOn { t |= 0x800 }
                    if radio.state == .on { t |= 0x200 }
                    if right.state == .on { t |= 0x4000 }
                    if owner.state == .on { t |= 0x100 }
                    if rtl.state == .on { t |= 0x2000 }
                    t |= [0, 0x40, 0x20][brk.indexOfSelectedItem]
                    t |= it.type & 0x4   // keep bitmap flag
                    if checked.state == .on { st |= 8 }
                    if grayed.state == .on { st |= 3 }
                    if deflt.state == .on { st |= 0x1000 }
                    if hilite.state == .on { st |= 0x80 }
                    result.type = t; result.state = st
                    if it.isPopup { result.helpID = UInt32(truncatingIfNeeded: try RCCompiler.evaluateNumber(helpF.stringValue)) }
                } else {
                    var f: UInt16 = 0
                    if sepOn { f = 0x800 } else {
                        if checked.state == .on { f |= 8 }
                        if grayed.state == .on { f |= 1 }
                        if inactive.state == .on { f |= 2 }
                        if right.state == .on { f |= 0x4000 }
                        if owner.state == .on { f |= 0x100 }
                        f |= [0, 0x40, 0x20][brk.indexOfSelectedItem]
                        f |= it.flags & 0x4
                    }
                    result.flags = f
                }
                return true
            } catch {
                UI.alert("Invalid value", info: "\(error)")
                return false
            }
        }
        s.begin(on: window) { ok in done(ok ? result : nil) }
    }
}

final class MenuDesignerPanel: NSPanel {
    let canvas = MenuCanvas(frame: NSRect(x: 0, y: 0, width: 700, height: 420))
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 620, height: 380), styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: true)
        title = "Menu"
        hidesOnDeactivate = false
        let sc = NSScrollView()
        sc.documentView = canvas
        sc.hasVerticalScroller = true
        sc.hasHorizontalScroller = true
        sc.autohidesScrollers = true
        contentView = sc
    }
    func load(_ m: MenuTemplate, name: String) {
        canvas.tmpl = m
        title = "Menu - \(name)"
    }
}
