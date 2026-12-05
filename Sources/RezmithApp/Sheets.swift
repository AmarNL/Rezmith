import AppKit
import RezmithCore

// MARK: - Generic form sheet

/// A small modal sheet with labelled rows and OK / Cancel buttons.
class FormSheet: NSObject, NSWindowDelegate {
    static var active: Set<FormSheet> = []
    let panel: NSPanel
    let grid = NSGridView()
    let stack = NSStackView()
    let okButton = NSButton(title: "OK", target: nil, action: nil)
    let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private var onClose: ((Bool) -> Void)?
    var validate: () -> Bool = { true }

    init(title: String, width: CGFloat = 420) {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 200), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        super.init()
        panel.title = title
        grid.rowSpacing = 8
        grid.columnSpacing = 10
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        stack.addArrangedSubview(grid)
        okButton.keyEquivalent = "\r"
        okButton.target = self; okButton.action = #selector(ok)
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.target = self; cancelButton.action = #selector(cancel)
        let buttons = NSStackView(views: [NSView(), cancelButton, okButton])
        buttons.orientation = .horizontal
        stack.addArrangedSubview(buttons)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        okButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 80).isActive = true
        cancelButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 80).isActive = true
        panel.contentView = stack
        stack.widthAnchor.constraint(greaterThanOrEqualToConstant: width).isActive = true
    }

    @discardableResult
    func row(_ label: String, _ view: NSView, width: CGFloat? = nil) -> NSView {
        let l = NSTextField(labelWithString: label.isEmpty ? "" : label + ":")
        l.alignment = .right
        grid.addRow(with: [l, view])
        grid.cell(for: l)?.xPlacement = .trailing
        grid.cell(for: l)?.rowAlignment = .firstBaseline
        if let w = width { view.widthAnchor.constraint(equalToConstant: w).isActive = true }
        return view
    }

    func field(_ value: String, width: CGFloat = 260) -> NSTextField {
        let f = NSTextField(string: value)
        f.widthAnchor.constraint(greaterThanOrEqualToConstant: width).isActive = true
        return f
    }

    func addFull(_ v: NSView) {
        stack.insertArrangedSubview(v, at: stack.arrangedSubviews.count - 1)
    }

    func begin(on parent: NSWindow?, _ done: @escaping (Bool) -> Void) {
        onClose = done
        FormSheet.active.insert(self)
        panel.layoutIfNeeded()
        panel.setContentSize(stack.fittingSize)
        if let p = parent, p.frame.width >= panel.frame.width + 40, p.frame.height >= panel.frame.height + 60 {
            p.beginSheet(panel) { _ in }
        } else {
            // Parent too small for a sheet (e.g. the designer panels): show a centred modal window instead.
            if let p = parent {
                let f = p.frame
                panel.setFrameOrigin(NSPoint(x: f.midX - panel.frame.width / 2, y: max(40, f.maxY - panel.frame.height - 40)))
            } else {
                panel.center()
            }
            panel.makeKeyAndOrderFront(nil)
            NSApp.runModal(for: panel)
        }
    }

    private func close(_ result: Bool) {
        if let p = panel.sheetParent { p.endSheet(panel) } else { NSApp.stopModal(); panel.orderOut(nil) }
        FormSheet.active.remove(self)
        let cb = onClose
        onClose = nil
        cb?(result)
    }

    @objc func ok() { if validate() { close(true) } }
    @objc func cancel() { close(false) }
}

// MARK: - Language

enum LanguagePicker {
    static func items(including current: UInt16?) -> [String] {
        var list = Languages.common
        if let c = current, !list.contains(c) { list.insert(c, at: 0) }
        return list.map { "\($0) - \(Languages.displayName($0))" }
    }

    static func parse(_ s: String) -> UInt16? {
        let t = s.trimmingCharacters(in: .whitespaces)
        let head = t.split(separator: " ").first.map(String.init) ?? t
        if let v = parseInteger(head), v >= 0, v <= 0xFFFF { return UInt16(v) }
        // "LANG_X, SUBLANG_Y" or "LANG_X"
        let parts = t.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        if let p = parts.first, let pv = RCConstants.value(p) {
            let sv = parts.count > 1 ? (RCConstants.value(parts[1]) ?? 1) : 1
            return UInt16(truncatingIfNeeded: pv | (sv << 10))
        }
        return nil
    }

    static func combo(_ current: UInt16?) -> NSComboBox {
        let c = NSComboBox()
        c.addItems(withObjectValues: items(including: current))
        c.numberOfVisibleItems = 20
        c.completes = true
        if let cur = current { c.stringValue = "\(cur) - \(Languages.displayName(cur))" }
        c.widthAnchor.constraint(greaterThanOrEqualToConstant: 280).isActive = true
        return c
    }

    /// Asks for a language id.
    static func ask(title: String, message: String, current: UInt16?, on window: NSWindow?, _ done: @escaping (UInt16) -> Void) {
        let s = FormSheet(title: title)
        let info = NSTextField(wrappingLabelWithString: message)
        info.preferredMaxLayoutWidth = 380
        s.stack.insertArrangedSubview(info, at: 0)
        let c = combo(current)
        s.row("Language", c)
        s.validate = {
            if parse(c.stringValue) == nil { UI.alert("Invalid language", info: "Enter a language ID (e.g. 1033) or pick one from the list."); return false }
            return true
        }
        s.begin(on: window) { ok in if ok, let v = parse(c.stringValue) { done(v) } }
    }
}

// MARK: - Add binary / image resource

enum ResourceTypeChoices {
    static let standard: [String] = ["BITMAP", "ICON", "CURSOR", "RCDATA", "HTML", "24 (MANIFEST)", "AVI", "PNG", "WAVE", "MIDI", "TYPELIB",
                                     "REGISTRY", "FONT", "MESSAGETABLE", "ANICURSOR", "ANIICON"]
    static func parse(_ s: String) -> ResID {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("24 ") { return .ordinal(24) }
        return ResourceMask.parseType(t)
    }

    static func suggestedType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "bmp", "dib": return "BITMAP"
        case "ico": return "ICON"
        case "cur": return "CURSOR"
        case "ani": return "ANICURSOR"
        case "avi": return "AVI"
        case "png": return "PNG"
        case "wav": return "WAVE"
        case "mid", "midi", "rmi": return "MIDI"
        case "htm", "html", "css", "js": return "HTML"
        case "manifest": return "24 (MANIFEST)"
        case "tlb": return "TYPELIB"
        case "rgs": return "REGISTRY"
        case "ttf", "fnt", "fon", "otf": return "FONT"
        case "mc", "bin": return "RCDATA"
        default: return "RCDATA"
        }
    }
}

struct AddResourceRequest { var type: ResID; var name: ResID; var lang: UInt16; var mode: AddMode }

enum AddBinarySheet {
    static func ask(file: URL, set: ResourceSet, defaultLang: UInt16, on window: NSWindow?, _ done: @escaping (AddResourceRequest) -> Void) {
        let s = FormSheet(title: "Add Binary or Image Resource")
        let info = NSTextField(wrappingLabelWithString: "File: \(file.path)")
        info.preferredMaxLayoutWidth = 380
        info.textColor = .secondaryLabelColor
        s.stack.insertArrangedSubview(info, at: 0)
        let typeBox = NSComboBox()
        typeBox.addItems(withObjectValues: ResourceTypeChoices.standard)
        typeBox.stringValue = ResourceTypeChoices.suggestedType(for: file)
        typeBox.widthAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true
        s.row("Resource Type", typeBox)
        func defaultName() -> String {
            let t = ResourceTypeChoices.parse(typeBox.stringValue)
            let groupType: UInt16? = t == .ordinal(RT.icon) ? RT.groupIcon : (t == .ordinal(RT.cursor) ? RT.groupCursor : t.ordinal)
            if let g = groupType { return String(set.nextFreeID(type: g)) }
            return "1"
        }
        let nameField = s.field(defaultName())
        s.row("Resource Name", nameField)
        let lang = LanguagePicker.combo(defaultLang)
        s.row("Language", lang)
        let overwrite = NSButton(checkboxWithTitle: "Overwrite an existing resource with the same type, name and language", target: nil, action: nil)
        overwrite.state = .on
        s.row("", overwrite)
        s.validate = {
            if typeBox.stringValue.trimmingCharacters(in: .whitespaces).isEmpty || nameField.stringValue.trimmingCharacters(in: .whitespaces).isEmpty {
                UI.alert("Both resource type and resource name must be specified."); return false
            }
            if LanguagePicker.parse(lang.stringValue) == nil { UI.alert("Invalid language"); return false }
            return true
        }
        s.begin(on: window) { ok in
            guard ok else { return }
            done(AddResourceRequest(type: ResourceTypeChoices.parse(typeBox.stringValue), name: ResourceMask.parseName(nameField.stringValue.trimmingCharacters(in: .whitespaces)),
                                    lang: LanguagePicker.parse(lang.stringValue) ?? 0, mode: overwrite.state == .on ? .addOverwrite : .add))
        }
    }
}

// MARK: - Script templates

enum ScriptTemplates {
    static let all: [(String, String)] = [
        ("DIALOGEX", """
        100 DIALOGEX 0, 0, 240, 120
        STYLE DS_SETFONT | DS_MODALFRAME | DS_CENTER | WS_POPUP | WS_CAPTION | WS_SYSMENU
        CAPTION "New Dialog"
        FONT 9, "Segoe UI", 400, 0, 1
        {
           CONTROL "OK", IDOK, BUTTON, BS_DEFPUSHBUTTON | WS_CHILD | WS_VISIBLE | WS_TABSTOP, 128, 98, 50, 14
           CONTROL "Cancel", IDCANCEL, BUTTON, BS_PUSHBUTTON | WS_CHILD | WS_VISIBLE | WS_TABSTOP, 184, 98, 50, 14
           CONTROL "Static text", -1, STATIC, SS_LEFT | WS_CHILD | WS_VISIBLE | WS_GROUP, 10, 10, 200, 8
        }
        """),
        ("DIALOG", """
        100 DIALOG 0, 0, 240, 120
        STYLE DS_SETFONT | DS_MODALFRAME | WS_POPUP | WS_CAPTION | WS_SYSMENU
        CAPTION "New Dialog"
        FONT 8, "MS Shell Dlg"
        {
           DEFPUSHBUTTON "OK", IDOK, 128, 98, 50, 14
           PUSHBUTTON "Cancel", IDCANCEL, 184, 98, 50, 14
           LTEXT "Static text", -1, 10, 10, 200, 8
        }
        """),
        ("MENU", """
        100 MENU
        {
           POPUP "&File"
           {
              MENUITEM "&Open...\\tCtrl+O", 101
              MENUITEM "&Save\\tCtrl+S", 102
              MENUITEM SEPARATOR
              MENUITEM "E&xit", 103
           }
           POPUP "&Help"
           {
              MENUITEM "&About...", 201
           }
        }
        """),
        ("MENUEX", """
        100 MENUEX
        {
           POPUP "&File", 0, MFT_STRING, MFS_ENABLED, 0
           {
              MENUITEM "&Open...\\tCtrl+O", 101, MFT_STRING, MFS_ENABLED
              MENUITEM "", 0, MFT_SEPARATOR, MFS_ENABLED
              MENUITEM "E&xit", 103, MFT_STRING, MFS_ENABLED
           }
        }
        """),
        ("ACCELERATORS", """
        100 ACCELERATORS
        {
           "O", 101, VIRTKEY, CONTROL
           "S", 102, VIRTKEY, CONTROL
           VK_F1, 201, VIRTKEY
        }
        """),
        ("STRINGTABLE", """
        STRINGTABLE
        {
           1, "First string"
           2, "Second string"
        }
        """),
        ("VERSIONINFO", """
        1 VERSIONINFO
        FILEVERSION 1,0,0,0
        PRODUCTVERSION 1,0,0,0
        FILEOS 0x4
        FILETYPE 0x1
        {
        BLOCK "StringFileInfo"
        {
           BLOCK "040904B0"
           {
              VALUE "CompanyName", "Company"
              VALUE "FileDescription", "Description"
              VALUE "FileVersion", "1.0.0.0"
              VALUE "InternalName", "app"
              VALUE "LegalCopyright", "Copyright"
              VALUE "OriginalFilename", "app.exe"
              VALUE "ProductName", "Product"
              VALUE "ProductVersion", "1.0.0.0"
           }
        }

        BLOCK "VarFileInfo"
        {
           VALUE "Translation", 0x0409, 0x04B0
        }
        }
        """),
        ("MANIFEST", """
        1 24
        {
        "<?xml version=""1.0"" encoding=""UTF-8"" standalone=""yes""?>\\r\\n"
        "<assembly xmlns=""urn:schemas-microsoft-com:asm.v1"" manifestVersion=""1.0"">\\r\\n"
        "  <dependency>\\r\\n"
        "    <dependentAssembly>\\r\\n"
        "      <assemblyIdentity type=""win32"" name=""Microsoft.Windows.Common-Controls"" version=""6.0.0.0"" processorArchitecture=""*"" publicKeyToken=""6595b64144ccf1df"" language=""*""/>\\r\\n"
        "    </dependentAssembly>\\r\\n"
        "  </dependency>\\r\\n"
        "  <trustInfo xmlns=""urn:schemas-microsoft-com:asm.v3"">\\r\\n"
        "    <security><requestedPrivileges><requestedExecutionLevel level=""asInvoker"" uiAccess=""false""/></requestedPrivileges></security>\\r\\n"
        "  </trustInfo>\\r\\n"
        "</assembly>\\r\\n"
        }
        """),
        ("MESSAGETABLE", """
        1 MESSAGETABLE
        {
           0x00000001, "First message\\r\\n"
           0x00000002, "Second message\\r\\n"
        }
        """),
        ("TOOLBAR", """
        100 TOOLBAR 16, 15
        {
           BUTTON 101
           BUTTON 102
           SEPARATOR
           BUTTON 103
        }
        """),
        ("HTML", """
        HELP.HTM HTML
        {
        "<html><body><h1>Hello</h1></body></html>"
        }
        """),
        ("RCDATA", """
        100 RCDATA
        {
           "text\\0", 0x1234, 1L
        }
        """),
    ]

    static func ask(on window: NSWindow?, _ done: @escaping (String) -> Void) {
        let s = FormSheet(title: "Add Using Script Template", width: 520)
        let list = NSPopUpButton()
        list.addItems(withTitles: all.map { $0.0 })
        s.row("Template", list)
        let preview = NSTextView()
        preview.isEditable = false
        preview.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        let sc = NSScrollView()
        sc.documentView = preview
        sc.hasVerticalScroller = true
        sc.borderType = .bezelBorder
        preview.autoresizingMask = [.width]
        preview.isVerticallyResizable = true
        sc.translatesAutoresizingMaskIntoConstraints = false
        sc.widthAnchor.constraint(equalToConstant: 520).isActive = true
        sc.heightAnchor.constraint(equalToConstant: 260).isActive = true
        s.addFull(sc)
        let h = Handler { preview.string = all[list.indexOfSelectedItem].1 }
        list.target = h; list.action = #selector(Handler.fire)
        h.fire()
        s.begin(on: window) { ok in
            _ = h
            if ok { done(all[list.indexOfSelectedItem].1) }
        }
    }
}

/// Closure-based target for controls.
final class Handler: NSObject {
    let block: () -> Void
    init(_ b: @escaping () -> Void) { block = b }
    @objc func fire() { block() }
}

// MARK: - Import from resource file

enum ImportSheet {
    static func ask(source: ResourceSet, fileName: String, on window: NSWindow?, _ done: @escaping ([Resource], AddMode) -> Void) {
        let s = FormSheet(title: "Import Resources from \(fileName)", width: 480)
        let visible = source.items.filter { r in
            !(r.type == .ordinal(RT.icon) || r.type == .ordinal(RT.cursor)) || !source.items.contains { g in
                (g.type == .ordinal(RT.groupIcon) || g.type == .ordinal(RT.groupCursor)) && GroupIconDir.memberIDs(g.data).contains(r.name.ordinal ?? 0)
            }
        }
        let checks = visible.map { r -> NSButton in
            let b = NSButton(checkboxWithTitle: "\(RT.displayName(r.type))  :  \(r.name)  :  \(r.lang)", target: nil, action: nil)
            b.state = .on
            return b
        }
        let col = NSStackView(views: checks)
        col.orientation = .vertical
        col.alignment = .leading
        col.spacing = 4
        col.edgeInsets = NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
        let doc = FlippedView()
        doc.addSubview(col)
        col.frame.origin = .zero
        col.setFrameSize(col.fittingSize)
        doc.frame = NSRect(origin: .zero, size: NSSize(width: max(460, col.fittingSize.width), height: col.fittingSize.height))
        let sc = NSScrollView()
        sc.documentView = doc
        sc.hasVerticalScroller = true
        sc.borderType = .bezelBorder
        sc.translatesAutoresizingMaskIntoConstraints = false
        sc.widthAnchor.constraint(equalToConstant: 480).isActive = true
        sc.heightAnchor.constraint(equalToConstant: min(320, max(80, col.fittingSize.height + 4))).isActive = true
        let all = Handler { checks.forEach { $0.state = .on } }
        let none = Handler { checks.forEach { $0.state = .off } }
        let bAll = NSButton(title: "Select All", target: all, action: #selector(Handler.fire))
        let bNone = NSButton(title: "Select None", target: none, action: #selector(Handler.fire))
        s.addFull(NSStackView(views: [bAll, bNone]))
        s.addFull(sc)
        let mode = NSPopUpButton()
        mode.addItems(withTitles: ["Overwrite existing resources", "Skip existing resources", "Fail if a resource already exists"])
        s.row("If exists", mode)
        s.begin(on: window) { ok in
            _ = (all, none)
            guard ok else { return }
            let chosen = zip(visible, checks).filter { $0.1.state == .on }.map { $0.0 }
            let m: AddMode = [.addOverwrite, .addSkip, .add][mode.indexOfSelectedItem]
            done(ResourceOps.withGroupMembers(chosen, from: source), m)
        }
    }
}

// MARK: - Find

struct FindOptions { var text: String; var matchCase: Bool; var wholeWord: Bool; var searchAll: Bool }

enum FindSheet {
    static var last = FindOptions(text: "", matchCase: false, wholeWord: false, searchAll: true)
    static func ask(on window: NSWindow?, _ done: @escaping (FindOptions) -> Void) {
        let s = FormSheet(title: "Find")
        let f = s.field(last.text)
        s.row("Find what", f)
        let mc = NSButton(checkboxWithTitle: "Match case", target: nil, action: nil); mc.state = last.matchCase ? .on : .off
        let ww = NSButton(checkboxWithTitle: "Whole words only", target: nil, action: nil); ww.state = last.wholeWord ? .on : .off
        let all = NSButton(checkboxWithTitle: "Search all resources (not just the current editor)", target: nil, action: nil); all.state = last.searchAll ? .on : .off
        s.row("", mc); s.row("", ww); s.row("", all)
        s.okButton.title = "Find"
        s.begin(on: window) { ok in
            guard ok, !f.stringValue.isEmpty else { return }
            last = FindOptions(text: f.stringValue, matchCase: mc.state == .on, wholeWord: ww.state == .on, searchAll: all.state == .on)
            done(last)
        }
    }

    static func matches(_ hay: String, _ o: FindOptions) -> NSRange? {
        var opts: NSString.CompareOptions = o.matchCase ? [] : [.caseInsensitive]
        if o.wholeWord {
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: o.text) + "\\b"
            guard let re = try? NSRegularExpression(pattern: pattern, options: o.matchCase ? [] : [.caseInsensitive]) else { return nil }
            return re.firstMatch(in: hay, range: NSRange(location: 0, length: (hay as NSString).length))?.range
        }
        opts.insert(.literal)
        let r = (hay as NSString).range(of: o.text, options: opts)
        return r.location == NSNotFound ? nil : r
    }
}

// MARK: - Control / dialog property sheets

private func flagChecks(_ tables: [[StyleFlag]], value: UInt32, onToggle: @escaping (StyleFlag, Bool) -> Void) -> (NSView, (UInt32) -> Void, [Handler]) {
    var seen = Set<String>()
    var buttons: [(NSButton, StyleFlag)] = []
    var handlers: [Handler] = []
    for t in tables {
        for f in t where !seen.contains(f.name) && f.value != 0 && f.value.nonzeroBitCount <= 2 {
            seen.insert(f.name)
            let b = NSButton(checkboxWithTitle: f.name, target: nil, action: nil)
            b.font = .systemFont(ofSize: 11)
            let h = Handler { [weak b] in onToggle(f, b?.state == .on) }
            b.target = h; b.action = #selector(Handler.fire)
            handlers.append(h)
            buttons.append((b, f))
        }
    }
    let update: (UInt32) -> Void = { v in
        for (b, f) in buttons { b.state = (v & f.mask) == f.value ? .on : .off }
    }
    update(value)
    // grid of 3 columns
    let g = NSGridView()
    g.rowSpacing = 2
    g.columnSpacing = 12
    var row: [NSView] = []
    for (b, _) in buttons {
        row.append(b)
        if row.count == 3 { g.addRow(with: row); row = [] }
    }
    if !row.isEmpty { while row.count < 3 { row.append(NSView()) }; g.addRow(with: row) }
    let doc = FlippedView()
    doc.addSubview(g)
    let sz = g.fittingSize
    g.frame = NSRect(origin: NSPoint(x: 4, y: 4), size: sz)
    doc.frame = NSRect(x: 0, y: 0, width: sz.width + 8, height: sz.height + 8)
    let sc = NSScrollView()
    sc.documentView = doc
    sc.hasVerticalScroller = true
    sc.borderType = .bezelBorder
    sc.translatesAutoresizingMaskIntoConstraints = false
    sc.widthAnchor.constraint(equalToConstant: max(520, sz.width + 24)).isActive = true
    sc.heightAnchor.constraint(equalToConstant: min(200, sz.height + 12)).isActive = true
    return (sc, update, handlers)
}

final class ControlPropertiesSheet {
    var control: DialogControl
    let isEx: Bool
    init(control: DialogControl, isEx: Bool) { self.control = control; self.isEx = isEx }

    static let classes = ["BUTTON", "EDIT", "STATIC", "LISTBOX", "SCROLLBAR", "COMBOBOX", "msctls_progress32", "msctls_trackbar32",
                          "msctls_updown32", "SysListView32", "SysTreeView32", "SysTabControl32", "SysDateTimePick32", "SysMonthCal32",
                          "SysLink", "RichEdit20W", "msctls_hotkey32", "SysIPAddress32", "SysAnimate32", "ComboBoxEx32", "SysHeader32",
                          "msctls_statusbar32", "ToolbarWindow32", "ReBarWindow32"]

    func begin(on window: NSWindow, _ done: @escaping (DialogControl?) -> Void) {
        let c = control
        let s = FormSheet(title: "Control Properties", width: 540)
        let cls = NSComboBox()
        cls.addItems(withObjectValues: ControlPropertiesSheet.classes)
        cls.stringValue = c.className
        cls.widthAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true
        s.row("Class", cls)
        let caption = s.field(c.title?.ordinal.map { String($0) } ?? c.text)
        s.row("Caption / Image", caption)
        let idf = s.field(String(c.id), width: 120)
        s.row("ID", idf)
        let pos = NSStackView(views: [])
        let fx = s.field(String(c.x), width: 50), fy = s.field(String(c.y), width: 50), fw = s.field(String(c.cx), width: 50), fh = s.field(String(c.cy), width: 50)
        for (l, f) in [("X", fx), ("Y", fy), ("Width", fw), ("Height", fh)] { pos.addArrangedSubview(NSTextField(labelWithString: l)); pos.addArrangedSubview(f) }
        s.row("Position (DLU)", pos)
        let style = s.field(Decompiler.controlStyleText(c), width: 420)
        s.row("Style", style)
        let ex = s.field(Decompiler.exStyleText(c.exStyle), width: 420)
        s.row("Extended Style", ex)
        let help = s.field(String(c.helpID), width: 120)
        if isEx { s.row("Help ID", help) }
        var current = c.style
        var updater: ((UInt32) -> Void)?
        let (checks, upd, handlers) = flagChecks([StyleTables.table(forClass: c.className), StyleTables.wsControl], value: c.style) { f, on in
            if let v = try? RCCompiler.evaluateStyle(style.stringValue) { current = v }
            current = on ? ((current & ~f.mask) | f.value) : (current & ~f.mask)
            var tmp = c; tmp.style = current; tmp.windowClass = DialogControl.classID(cls.stringValue)
            style.stringValue = Decompiler.controlStyleText(tmp)
            updater?(current)
        }
        updater = upd
        let lab = NSTextField(labelWithString: "Style flags (click to toggle):")
        lab.font = .systemFont(ofSize: 11)
        s.addFull(lab)
        s.addFull(checks)
        var result = c
        s.validate = {
            do {
                result.windowClass = DialogControl.classID(cls.stringValue.trimmingCharacters(in: .whitespaces))
                let t = caption.stringValue
                let isImageStatic = result.className == "STATIC" && [3, 0xE].contains(Int(result.style & 0x1F))
                if (c.title?.ordinal != nil || isImageStatic), let n = parseInteger(t), n >= 0, n <= 0xFFFF { result.title = .ordinal(UInt16(n)) }
                else { result.title = .name(t) }
                result.id = Int32(truncatingIfNeeded: try RCCompiler.evaluateNumber(idf.stringValue))
                result.x = Int16(truncatingIfNeeded: try RCCompiler.evaluateNumber(fx.stringValue))
                result.y = Int16(truncatingIfNeeded: try RCCompiler.evaluateNumber(fy.stringValue))
                result.cx = Int16(truncatingIfNeeded: try RCCompiler.evaluateNumber(fw.stringValue))
                result.cy = Int16(truncatingIfNeeded: try RCCompiler.evaluateNumber(fh.stringValue))
                result.style = try RCCompiler.evaluateStyle(style.stringValue)
                result.exStyle = try RCCompiler.evaluateStyle(ex.stringValue)
                if self.isEx { result.helpID = UInt32(truncatingIfNeeded: try RCCompiler.evaluateNumber(help.stringValue)) }
                return true
            } catch {
                UI.alert("Invalid value", info: "\(error)")
                return false
            }
        }
        s.begin(on: window) { ok in
            _ = handlers
            done(ok ? result : nil)
        }
    }
}

final class DialogPropertiesSheet {
    let template: DialogTemplate
    init(template: DialogTemplate) { self.template = template }

    func begin(on window: NSWindow, _ done: @escaping (DialogTemplate?) -> Void) {
        let t = template
        let s = FormSheet(title: "Dialog Properties", width: 540)
        let caption = s.field(t.caption, width: 360)
        s.row("Caption", caption)
        let pos = NSStackView(views: [])
        let fx = s.field(String(t.x), width: 50), fy = s.field(String(t.y), width: 50), fw = s.field(String(t.cx), width: 50), fh = s.field(String(t.cy), width: 50)
        for (l, f) in [("X", fx), ("Y", fy), ("Width", fw), ("Height", fh)] { pos.addArrangedSubview(NSTextField(labelWithString: l)); pos.addArrangedSubview(f) }
        s.row("Position (DLU)", pos)
        let fontName = NSComboBox()
        fontName.addItems(withObjectValues: ["MS Shell Dlg", "MS Shell Dlg 2", "MS Sans Serif", "Segoe UI", "Tahoma", "Microsoft Sans Serif", "Arial", "Courier New", "SimSun", "MS UI Gothic", "Meiryo UI", "Gulim", "PMingLiU", "Microsoft YaHei UI"])
        fontName.stringValue = t.typeface
        fontName.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
        let fontSize = s.field(String(t.pointSize), width: 50)
        let fontRow = NSStackView(views: [fontName, NSTextField(labelWithString: "Size"), fontSize])
        s.row("Font", fontRow)
        let weight = s.field(String(t.weight), width: 60)
        let italic = NSButton(checkboxWithTitle: "Italic", target: nil, action: nil); italic.state = t.italic != 0 ? .on : .off
        let charset = s.field(String(t.charset), width: 50)
        let wRow = NSStackView(views: [weight, italic, NSTextField(labelWithString: "Charset"), charset])
        if t.isEx { s.row("Weight", wRow) }
        let menu = s.field(t.menu.map { $0.scriptText } ?? "", width: 160)
        s.row("Menu", menu)
        let cls = s.field(t.windowClass.map { $0.scriptText } ?? "", width: 160)
        s.row("Class", cls)
        let style = s.field(Decompiler.dialogStyleText(t.style), width: 420)
        s.row("Style", style)
        let ex = s.field(Decompiler.exStyleText(t.exStyle), width: 420)
        s.row("Extended Style", ex)
        let ext = NSButton(checkboxWithTitle: "Extended dialog (DIALOGEX)", target: nil, action: nil); ext.state = t.isEx ? .on : .off
        s.row("", ext)
        var current = t.style
        var updater: ((UInt32) -> Void)?
        let (checks, upd, handlers) = flagChecks([StyleTables.ds, StyleTables.wsWindow], value: t.style) { f, on in
            if let v = try? RCCompiler.evaluateStyle(style.stringValue) { current = v }
            current = on ? ((current & ~f.mask) | f.value) : (current & ~f.mask)
            style.stringValue = Decompiler.dialogStyleText(current)
            updater?(current)
        }
        updater = upd
        s.addFull(checks)
        var result = t
        s.validate = {
            do {
                result.caption = caption.stringValue
                result.x = Int16(truncatingIfNeeded: try RCCompiler.evaluateNumber(fx.stringValue))
                result.y = Int16(truncatingIfNeeded: try RCCompiler.evaluateNumber(fy.stringValue))
                result.cx = Int16(truncatingIfNeeded: try RCCompiler.evaluateNumber(fw.stringValue))
                result.cy = Int16(truncatingIfNeeded: try RCCompiler.evaluateNumber(fh.stringValue))
                result.typeface = fontName.stringValue
                result.pointSize = UInt16(truncatingIfNeeded: try RCCompiler.evaluateNumber(fontSize.stringValue))
                if t.isEx {
                    result.weight = UInt16(truncatingIfNeeded: try RCCompiler.evaluateNumber(weight.stringValue))
                    result.italic = italic.state == .on ? 1 : 0
                    result.charset = UInt8(truncatingIfNeeded: try RCCompiler.evaluateNumber(charset.stringValue))
                }
                let m = menu.stringValue.trimmingCharacters(in: .whitespaces)
                result.menu = m.isEmpty ? nil : ResourceMask.parseName(m)
                let c = cls.stringValue.trimmingCharacters(in: .whitespaces)
                result.windowClass = c.isEmpty ? nil : ResourceMask.parseName(c)
                result.style = try RCCompiler.evaluateStyle(style.stringValue)
                result.exStyle = try RCCompiler.evaluateStyle(ex.stringValue)
                result.isEx = ext.state == .on
                return true
            } catch {
                UI.alert("Invalid value", info: "\(error)")
                return false
            }
        }
        s.begin(on: window) { ok in
            _ = handlers
            done(ok ? result : nil)
        }
    }
}

// MARK: - Preferences

final class PreferencesWindow: NSObject {
    static let shared = PreferencesWindow()
    var window: NSWindow?
    var onChange: (() -> Void)?
    private var handlers: [Handler] = []

    func show() {
        if let w = window { w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        w.title = "Preferences"
        w.isReleasedWhenClosed = false
        let grid = NSGridView()
        grid.rowSpacing = 10
        grid.columnSpacing = 10
        func row(_ l: String, _ v: NSView) {
            let lab = NSTextField(labelWithString: l.isEmpty ? "" : l + ":")
            grid.addRow(with: [lab, v])
            grid.cell(for: lab)?.xPlacement = .trailing
        }
        let fontLabel = NSTextField(labelWithString: "\(Prefs.editorFontName) \(Int(Prefs.editorFontSize))")
        let fontBtn = NSButton(title: "Choose…", target: self, action: #selector(chooseFont))
        row("Editor font", NSStackView(views: [fontLabel, fontBtn]))
        self.fontLabel = fontLabel
        func check(_ title: String, _ get: Bool, _ set: @escaping (Bool) -> Void) -> NSButton {
            let b = NSButton(checkboxWithTitle: title, target: nil, action: nil)
            b.state = get ? .on : .off
            let h = Handler { [weak b, weak self] in set(b?.state == .on); self?.onChange?() }
            b.target = h; b.action = #selector(Handler.fire)
            handlers.append(h)
            return b
        }
        row("Editor", check("Syntax highlighting", Prefs.syntaxHighlighting) { Prefs.syntaxHighlighting = $0 })
        row("", check("Word wrap", Prefs.wordWrap) { Prefs.wordWrap = $0 })
        row("Saving", check("Keep a backup (*_original) when overwriting executables", Prefs.createBackup) { Prefs.createBackup = $0 })
        row("Designers", check("Show dialog and menu designers automatically", Prefs.showDesigners) { Prefs.showDesigners = $0 })
        row("", check("Show grid in dialog designer", Prefs.showGrid) { Prefs.showGrid = $0 })
        let grid2 = NSPopUpButton()
        grid2.addItems(withTitles: ["2", "3", "4", "5", "6", "8", "10"])
        grid2.selectItem(withTitle: String(Prefs.designerGrid))
        let gh = Handler { [weak grid2] in Prefs.designerGrid = Int(grid2?.titleOfSelectedItem ?? "4") ?? 4 }
        grid2.target = gh; grid2.action = #selector(Handler.fire)
        handlers.append(gh)
        row("Grid size (DLU)", grid2)
        let content = NSView()
        grid.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 20), grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -20), grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
        ])
        w.contentView = content
        w.center()
        window = w
        w.makeKeyAndOrderFront(nil)
    }

    private var fontLabel: NSTextField?

    @objc func chooseFont() {
        let fm = NSFontManager.shared
        fm.target = self
        fm.action = #selector(changeFontAction(_:))
        fm.setSelectedFont(Prefs.editorFont, isMultiple: false)
        fm.orderFrontFontPanel(self)
    }

    @objc func changeFontAction(_ sender: NSFontManager) {
        let f = sender.convert(Prefs.editorFont)
        Prefs.editorFontName = f.fontName
        Prefs.editorFontSize = f.pointSize
        fontLabel?.stringValue = "\(f.fontName) \(Int(f.pointSize))"
        onChange?()
    }
}

// MARK: - About & Help

enum AboutBox {
    static let author = "Amar Rassam"
    static let projectURL = URL(string: "https://github.com/AmarNL/Rezmith")!
    private static var window: NSWindow?
    private static var linkHandler: Handler?

    static func show() {
        if let w = window { w.makeKeyAndOrderFront(nil); return }
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"

        let icon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 96).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 96).isActive = true

        let title = NSTextField(labelWithString: "Rezmith")
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        let version = NSTextField(labelWithString: "Version \(v)")
        version.textColor = .secondaryLabelColor
        let madeBy = NSTextField(labelWithString: "Made by \(author)")
        madeBy.font = .systemFont(ofSize: 13, weight: .medium)

        let info = NSTextField(wrappingLabelWithString: "A native macOS resource editor, compiler and decompiler for Windows 32-bit and 64-bit executables (*.exe, *.dll, *.mui, *.scr, *.cpl, *.ocx …), compiled resource files (*.res) and resource scripts (*.rc).")
        info.font = .systemFont(ofSize: 11)
        info.alignment = .center
        info.preferredMaxLayoutWidth = 340

        let h = Handler { NSWorkspace.shared.open(projectURL) }
        linkHandler = h
        let link = NSButton(title: "github.com/AmarNL/Rezmith", target: h, action: #selector(Handler.fire))
        link.isBordered = false
        link.contentTintColor = .linkColor
        link.font = .systemFont(ofSize: 11)

        let note = NSTextField(wrappingLabelWithString: "Command lines and scripts are compatible with Resource Hacker™ by Angus Johnson. Rezmith is an independent project, not affiliated with or endorsed by its author.")
        note.font = .systemFont(ofSize: 10)
        note.textColor = .tertiaryLabelColor
        note.alignment = .center
        note.preferredMaxLayoutWidth = 340

        let copyright = NSTextField(labelWithString: "© \(Calendar.current.component(.year, from: Date())) \(author)")
        copyright.font = .systemFont(ofSize: 10)
        copyright.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [icon, title, version, madeBy, info, link, note, copyright])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6
        stack.setCustomSpacing(12, after: icon)
        stack.setCustomSpacing(12, after: madeBy)
        stack.setCustomSpacing(12, after: link)
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 30, bottom: 22, right: 30)

        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 380), styleMask: [.titled, .closable, .fullSizeContentView],
                         backing: .buffered, defer: true)
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.contentView = stack
        w.setContentSize(stack.fittingSize)
        w.center()
        window = w
        w.makeKeyAndOrderFront(nil)
    }
}

final class HelpWindow: NSObject {
    static let shared = HelpWindow()
    private var window: NSWindow?
    private var textView: NSTextView?

    static let guiHelp = """
    REZMITH – USER GUIDE

    OPENING FILES
      File ▸ Open (⌘O) or drag a file onto the window or the Dock icon. Supported: Windows PE files (exe, dll, mui, scr, cpl, ocx, sys, …), compiled resource files (*.res) and resource scripts (*.rc). The resource tree on the left lists resources grouped by type; each leaf is "name : language".

    VIEWING AND EDITING
      • Dialogs, menus, string tables, accelerators, version info, message tables, toolbars and similar resources are shown as resource script in the editor pane. Edit the script and choose Action ▸ Compile Script (F5) to replace the resource.
      • Dialogs and menus also open a WYSIWYG designer. In the dialog designer, drag controls to move them, drag the handles to resize, use arrow keys to nudge (⇧-arrows to resize), double-click to edit properties and right-click to insert, align, copy, paste or delete controls. Changes update the script and the resource immediately. Undo with ⌘Z.
      • In the menu designer click an item to edit it, click [+] placeholders to add new items, and use the context menu to insert, delete or move items.
      • Images (bitmaps, icons, cursors, PNG, JPEG, GIF, animated cursors and AVI clips) are previewed with a scale slider. WAVE and MIDI resources can be played.
      • Text resources (manifests, HTML, XML, …) are edited directly; compile to save them back. Action ▸ Change Text Format chooses UTF-8 / UTF-16 / ANSI encoding.
      • Delphi forms (RCDATA TPF0) are decompiled to text DFM format and recompiled on compile.
      • The Binary view (⌘2) shows a hex dump of any resource. Right-click for Copy and Show INT Value.

    ACTIONS (Action menu)
      Save Resource as… (⌘⇧R): saves the selected resource as a .ico/.cur/.bmp/.png/.res/.rc/.bin file.
      Save [type] group: saves every resource of a type to *.res or *.rc.
      Save All Resources to a RES / RC file.
      Replace Icon (⌘R): choose which icon or cursor group to replace (with previews) using an .ico, .cur or any image file.
      Replace Resource: replaces the selected resource with data from a file.
      Edit Externally (⇧⌘E): opens the resource in its default app (or any app with ⌥⇧⌘E); each save is imported back automatically.
      Add from a Resource file (*.res, *.exe, *.dll, *.rc) with a selection list.
      Add Binary or Image resource from any file.
      Add Using Script Template: dialog, menu, string table, version info, manifest, …
      Delete Resource (⌘⌫), Delete All [type], Rename (F2), Change Language (F6), Change Language of all resources.
      Find (⌘F) / Find Next (⌘G) search resource names and decompiled text; Find in Script (⌥⌘F) and Find and Replace (⇧⌥⌘F) work inside the editor.

    SAVING
      File ▸ Save writes back to the original file. When overwriting an executable, an "_original" backup is kept (see Preferences). Saving an executable removes any Authenticode signature, as the signature becomes invalid once resources change. Save As can write *.exe/*.dll, *.res or *.rc.

    COMMAND LINE
      The command-line tool "rezmith" (inside Rezmith.app/Contents/MacOS/ and installable via Help ▸ Install Command Line Tool) accepts the same command lines and script files as Resource Hacker™ on Windows.

    """

    func show() {
        if let w = window { w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 640), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: true)
        w.title = "Rezmith Help"
        w.isReleasedWhenClosed = false
        let sc = NSTextView.scrollableTextView()
        let tv = sc.documentView as! NSTextView
        tv.isEditable = false
        tv.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.textContainerInset = NSSize(width: 12, height: 12)
        tv.string = HelpWindow.guiHelp + "\n" + Help.main + "\n\n" + Help.commandLine + "\n\n" + Help.script
        w.contentView = sc
        w.center()
        window = w
        textView = tv
        w.makeKeyAndOrderFront(nil)
    }
}
