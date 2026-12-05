import AppKit
import RezmithCore
import UniformTypeIdentifiers

// MARK: - Tree model

final class TreeNode: NSObject {
    enum Kind: Equatable { case script, type(ResID), resource(ResourceKey) }
    let kind: Kind
    var title: String
    var children: [TreeNode] = []
    weak var parent: TreeNode?
    init(_ kind: Kind, title: String) { self.kind = kind; self.title = title }
    var key: ResourceKey? { if case .resource(let k) = kind { return k }; return nil }
}

final class DropOutlineView: NSOutlineView {
    var onDrop: (([URL]) -> Void)?
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ? .copy : []
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
    }
}

// MARK: - Main window

final class MainWindowController: NSWindowController, NSWindowDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate, NSToolbarDelegate, NSMenuItemValidation, NSToolbarItemValidation {
    private(set) var doc: ResourceDocument
    private var root: [TreeNode] = []
    private let outline = DropOutlineView()
    private let editor = CodeEditor(frame: .zero)
    private let imageViewer = ImageViewer(frame: .zero)
    private let hexContainer = HexContainer(frame: .zero)
    private let placeholder = NSTextField(labelWithString: "")
    private let contentBox = NSView()
    private let viewSwitch = NSSegmentedControl(labels: ["Editor", "Binary"], trackingMode: .selectOne, target: nil, action: nil)
    private let compileButton = NSButton(title: "Compile Script", target: nil, action: nil)
    private let headerLabel = NSTextField(labelWithString: "")
    private let statusLeft = NSTextField(labelWithString: "")
    private let statusRight = NSTextField(labelWithString: "")
    private lazy var dialogPanel = DialogDesignerPanel()
    private lazy var menuPanel = MenuDesignerPanel()

    enum Context { case none, script, resource(ResourceKey, ResourceView), template }
    private var context: Context = .none
    private var editorDirty = false { didSet { updateCompileButton() } }
    private var canCompile = false
    private var showBinary = false
    /// For .rc / text documents: true while doc.scriptText exactly describes the resources.
    private var scriptAuthoritative = false
    private var history: [ResourceKey?] = []
    private var historyIndex = -1
    private var navigatingHistory = false
    private var suppressSelection = false
    private var lastFind: FindOptions?

    var isDirty = false { didSet { window?.isDocumentEdited = isDirty } }
    var onClose: ((MainWindowController) -> Void)?

    init(document: ResourceDocument) {
        doc = document
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.minSize = NSSize(width: 640, height: 400)
        w.setFrameAutosaveName("RHMainWindow")
        super.init(window: w)
        w.delegate = self
        w.tabbingMode = .disallowed
        buildUI()
        buildToolbar()
        loadDocument()
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: UI construction

    private func buildUI() {
        guard let w = window else { return }
        let split = NSSplitView()
        split.isVertical = true
        split.dividerStyle = .thin
        split.autosaveName = "RHMainSplit"

        // left: outline
        let col = NSTableColumn(identifier: .init("name"))
        col.title = "Resources"
        outline.addTableColumn(col)
        outline.outlineTableColumn = col
        outline.headerView = nil
        outline.dataSource = self
        outline.delegate = self
        outline.rowSizeStyle = .default
        outline.style = .sourceList
        outline.autoresizesOutlineColumn = true
        outline.registerForDraggedTypes([.fileURL])
        outline.onDrop = { urls in (NSApp.delegate as? AppDelegate)?.open(urls: urls) }
        outline.menu = treeContextMenu()
        outline.target = self
        outline.doubleAction = #selector(treeDoubleClick)
        let leftScroll = NSScrollView()
        leftScroll.documentView = outline
        leftScroll.hasVerticalScroller = true
        leftScroll.drawsBackground = false
        let left = NSVisualEffectView()
        left.material = .sidebar
        left.blendingMode = .behindWindow
        leftScroll.translatesAutoresizingMaskIntoConstraints = false
        left.addSubview(leftScroll)
        NSLayoutConstraint.activate([
            leftScroll.topAnchor.constraint(equalTo: left.safeAreaLayoutGuide.topAnchor), leftScroll.bottomAnchor.constraint(equalTo: left.bottomAnchor),
            leftScroll.leadingAnchor.constraint(equalTo: left.leadingAnchor), leftScroll.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            left.widthAnchor.constraint(greaterThanOrEqualToConstant: 180),
        ])

        // right: header + content
        let right = NSView()
        viewSwitch.target = self
        viewSwitch.action = #selector(viewSwitchChanged)
        viewSwitch.selectedSegment = 0
        viewSwitch.controlSize = .small
        compileButton.target = self
        compileButton.action = #selector(compileScript(_:))
        compileButton.bezelStyle = .rounded
        compileButton.controlSize = .small
        compileButton.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)
        compileButton.imagePosition = .imageLeading
        compileButton.toolTip = "Compile the script and replace the resource (F5)"
        headerLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        headerLabel.lineBreakMode = .byTruncatingMiddle
        headerLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let header = NSStackView(views: [headerLabel, NSView(), compileButton, viewSwitch])
        header.orientation = .horizontal
        header.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        let sep = NSBox(); sep.boxType = .separator
        placeholder.alignment = .center
        placeholder.textColor = .secondaryLabelColor
        placeholder.font = .systemFont(ofSize: 13)
        let status = NSStackView(views: [statusLeft, NSView(), statusRight])
        status.orientation = .horizontal
        status.edgeInsets = NSEdgeInsets(top: 3, left: 10, bottom: 3, right: 10)
        for l in [statusLeft, statusRight] { l.font = .systemFont(ofSize: 11); l.textColor = .secondaryLabelColor; l.lineBreakMode = .byTruncatingMiddle }
        statusLeft.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let sep2 = NSBox(); sep2.boxType = .separator
        for v in [header, sep, contentBox, sep2, status] { v.translatesAutoresizingMaskIntoConstraints = false; right.addSubview(v) }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: right.safeAreaLayoutGuide.topAnchor), header.leadingAnchor.constraint(equalTo: right.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: right.trailingAnchor),
            sep.topAnchor.constraint(equalTo: header.bottomAnchor), sep.leadingAnchor.constraint(equalTo: right.leadingAnchor), sep.trailingAnchor.constraint(equalTo: right.trailingAnchor),
            contentBox.topAnchor.constraint(equalTo: sep.bottomAnchor), contentBox.leadingAnchor.constraint(equalTo: right.leadingAnchor),
            contentBox.trailingAnchor.constraint(equalTo: right.trailingAnchor), contentBox.bottomAnchor.constraint(equalTo: sep2.topAnchor),
            sep2.leadingAnchor.constraint(equalTo: right.leadingAnchor), sep2.trailingAnchor.constraint(equalTo: right.trailingAnchor),
            sep2.bottomAnchor.constraint(equalTo: status.topAnchor),
            status.leadingAnchor.constraint(equalTo: right.leadingAnchor), status.trailingAnchor.constraint(equalTo: right.trailingAnchor),
            status.bottomAnchor.constraint(equalTo: right.bottomAnchor),
        ])
        split.addArrangedSubview(left)
        split.addArrangedSubview(right)
        split.setHoldingPriority(.defaultLow + 10, forSubviewAt: 0)
        w.contentView = split
        split.setPosition(260, ofDividerAt: 0)

        editor.onChange = { [weak self] in self?.editorChanged() }
        editor.onSelectionChange = { [weak self] line, col in self?.statusRight.stringValue = "Line \(line), Col \(col)" }
        editor.setWordWrap(Prefs.wordWrap)
        editor.textView.usesFindBar = true
        editor.textView.isIncrementalSearchingEnabled = true
        hexContainer.hex.onSelection = { [weak self] start, len in
            self?.statusRight.stringValue = "Offset 0x\(String(start, radix: 16, uppercase: true)), \(len) byte\(len == 1 ? "" : "s") selected"
        }
        dialogPanel.canvas.onChange = { [weak self] t, name in self?.designerChangedDialog(t, name) }
        dialogPanel.canvas.onHide = { [weak self] in self?.dialogPanel.orderOut(nil) }
        menuPanel.canvas.onChange = { [weak self] m, name in self?.designerChangedMenu(m, name) }
        setContent(placeholder)
    }

    private func setContent(_ v: NSView) {
        if v.superview === contentBox { return }
        contentBox.subviews.forEach { $0.removeFromSuperview() }
        v.translatesAutoresizingMaskIntoConstraints = false
        contentBox.addSubview(v)
        if v === placeholder {
            NSLayoutConstraint.activate([v.centerXAnchor.constraint(equalTo: contentBox.centerXAnchor), v.centerYAnchor.constraint(equalTo: contentBox.centerYAnchor),
                                         v.widthAnchor.constraint(lessThanOrEqualTo: contentBox.widthAnchor, constant: -40)])
        } else {
            NSLayoutConstraint.activate([v.topAnchor.constraint(equalTo: contentBox.topAnchor), v.bottomAnchor.constraint(equalTo: contentBox.bottomAnchor),
                                         v.leadingAnchor.constraint(equalTo: contentBox.leadingAnchor), v.trailingAnchor.constraint(equalTo: contentBox.trailingAnchor)])
        }
    }

    // MARK: Toolbar

    private let toolbarItems: [(String, String, String, Selector)] = [
        ("open", "Open", "folder", #selector(AppDelegate.openDocument(_:))),
        ("save", "Save", "square.and.arrow.down", #selector(saveDocument(_:))),
        ("back", "Back", "chevron.left", #selector(goBack(_:))),
        ("forward", "Forward", "chevron.right", #selector(goForward(_:))),
        ("compile", "Compile", "play.fill", #selector(compileScript(_:))),
        ("addbinary", "Add Resource", "plus.square.on.square", #selector(addBinaryResource(_:))),
        ("template", "Template", "doc.badge.plus", #selector(addFromTemplate(_:))),
        ("import", "Import", "square.and.arrow.down.on.square", #selector(addFromResourceFile(_:))),
        ("replace", "Replace", "arrow.triangle.2.circlepath", #selector(replaceResource(_:))),
        ("replaceicon", "Replace Icon", "app.badge", #selector(replaceIcon(_:))),
        ("external", "Edit Externally", "arrow.up.forward.app", #selector(editExternally(_:))),
        ("export", "Save Resource", "square.and.arrow.up", #selector(saveResourceAs(_:))),
        ("delete", "Delete", "trash", #selector(deleteResource(_:))),
        ("designer", "Designer", "rectangle.3.group", #selector(toggleDesigner(_:))),
        ("find", "Find", "magnifyingglass", #selector(find(_:))),
    ]

    private func buildToolbar() {
        let tb = NSToolbar(identifier: "RHToolbar")
        tb.delegate = self
        tb.displayMode = .iconOnly
        tb.allowsUserCustomization = true
        tb.autosavesConfiguration = true
        window?.toolbar = tb
        window?.toolbarStyle = .unified
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let t = toolbarItems.first(where: { $0.0 == id.rawValue }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = t.1
        item.paletteLabel = t.1
        item.toolTip = t.1
        item.image = NSImage(systemSymbolName: t.2, accessibilityDescription: t.1)
        item.action = t.3
        item.isBordered = true
        if t.0 == "open" { item.target = NSApp.delegate } else { item.target = self }
        return item
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        ["open", "save", "back", "forward", "compile"].map { .init($0) } + [.flexibleSpace] +
        ["addbinary", "template", "import", "replace", "replaceicon", "external", "export", "delete", "designer", "find"].map { .init($0) }
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarItems.map { .init($0.0) } + [.flexibleSpace, .space]
    }

    // MARK: Document loading

    private func loadDocument() {
        window?.title = doc.displayName
        if let u = doc.url { window?.representedURL = u; window?.subtitle = doc.kind.rawValue }
        if isScriptDocument {
            do { try compileWholeScript(doc.scriptText ?? "") } catch { /* shown when script selected */ }
            scriptAuthoritative = true
        }
        rebuildTree()
        if isScriptDocument {
            selectNode(kind: .script)
        } else {
            placeholder.stringValue = doc.resources.isEmpty ? "This file contains no resources.\nUse the Action menu to add resources." : "Select a resource in the tree."
        }
        updateStatus()
        updateCompileButton()
        if !doc.warnings.isEmpty {
            DispatchQueue.main.async { UI.alert("Note", info: self.doc.warnings.joined(separator: "\n"), style: .informational) }
        }
    }

    var isScriptDocument: Bool { doc.kind == .rc || doc.kind == .text }
    var isEmptyUntitled: Bool { doc.kind == .new && doc.resources.isEmpty && !isDirty }

    private var scriptCompileError: Error?

    private func compileWholeScript(_ text: String) throws {
        doc.scriptText = text
        let compiler = RCCompiler()
        if let u = doc.url { compiler.includePaths = [u.deletingLastPathComponent()] }
        do {
            let r = try doc.compileScript(compiler: compiler)
            scriptCompileError = nil
            if !r.warnings.isEmpty { statusLeft.stringValue = r.warnings.joined(separator: "; ") }
        } catch {
            scriptCompileError = error
            throw error
        }
    }

    // MARK: Tree

    func rebuildTree(select key: ResourceKey? = nil) {
        let selected = key ?? selectedKey
        let expanded = Set(root.filter { outline.isItemExpanded($0) }.map { $0.title })
        var nodes: [TreeNode] = []
        if isScriptDocument {
            nodes.append(TreeNode(.script, title: doc.url?.lastPathComponent ?? "Script"))
        }
        for t in doc.resources.types {
            let n = TreeNode(.type(t), title: RT.displayName(t))
            for r in doc.resources.resources(ofType: t) {
                let c = TreeNode(.resource(r.key), title: "\(r.name) : \(r.lang)")
                c.parent = n
                n.children.append(c)
            }
            nodes.append(n)
        }
        root = nodes
        suppressSelection = true
        outline.reloadData()
        for n in root where expanded.contains(n.title) { outline.expandItem(n) }
        suppressSelection = false
        if let k = selected { selectNode(kind: .resource(k), notify: false) }
        updateStatus()
    }

    private func findNode(_ kind: TreeNode.Kind) -> TreeNode? {
        for n in root {
            if n.kind == kind { return n }
            if case .resource(let k) = kind, let c = n.children.first(where: { $0.key.map { $0.type.matches(k.type) && $0.name.matches(k.name) && $0.lang == k.lang } ?? false }) { return c }
        }
        return nil
    }

    func selectNode(kind: TreeNode.Kind, notify: Bool = true) {
        guard let n = findNode(kind) else { return }
        if let p = n.parent { outline.expandItem(p) }
        let row = outline.row(forItem: n)
        guard row >= 0 else { return }
        if !notify { suppressSelection = true }
        outline.selectRowIndexes([row], byExtendingSelection: false)
        outline.scrollRowToVisible(row)
        suppressSelection = false
    }

    var selectedNode: TreeNode? { outline.selectedRow >= 0 ? outline.item(atRow: outline.selectedRow) as? TreeNode : nil }
    var selectedKey: ResourceKey? { selectedNode?.key }
    var selectedResource: Resource? { selectedKey.flatMap { doc.resources.get($0) } }
    var selectedType: ResID? {
        guard let n = selectedNode else { return nil }
        switch n.kind {
        case .type(let t): return t
        case .resource(let k): return k.type
        case .script: return nil
        }
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? TreeNode)?.children.count ?? root.count
    }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? TreeNode)?.children[index] ?? root[index]
    }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { !((item as? TreeNode)?.children.isEmpty ?? true) }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let n = item as? TreeNode else { return nil }
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = (outlineView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView) ?? {
            let c = NSTableCellView()
            c.identifier = id
            let iv = NSImageView()
            let tf = NSTextField(labelWithString: "")
            tf.lineBreakMode = .byTruncatingTail
            for v in [iv, tf] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; c.addSubview(v) }
            c.imageView = iv
            c.textField = tf
            NSLayoutConstraint.activate([
                iv.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 2), iv.centerYAnchor.constraint(equalTo: c.centerYAnchor),
                iv.widthAnchor.constraint(equalToConstant: 16), iv.heightAnchor.constraint(equalToConstant: 16),
                tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 5), tf.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -2),
                tf.centerYAnchor.constraint(equalTo: c.centerYAnchor),
            ])
            return c
        }()
        cell.textField?.stringValue = n.title
        cell.imageView?.image = NSImage(systemSymbolName: symbol(for: n), accessibilityDescription: nil)
        cell.imageView?.contentTintColor = n.children.isEmpty && n.key != nil ? .secondaryLabelColor : .controlAccentColor
        return cell
    }

    private func symbol(for n: TreeNode) -> String {
        switch n.kind {
        case .script: return "doc.text"
        case .resource: return "doc"
        case .type(let t):
            switch t.ordinal {
            case RT.dialog?: return "macwindow"
            case RT.menu?: return "menubar.rectangle"
            case RT.string?: return "textformat"
            case RT.bitmap?, RT.icon?, RT.groupIcon?: return "photo"
            case RT.cursor?, RT.groupCursor?, RT.aniCursor?: return "cursorarrow"
            case RT.version?: return "info.circle"
            case RT.accelerator?: return "keyboard"
            case RT.manifest?, RT.html?: return "chevron.left.forwardslash.chevron.right"
            case RT.messageTable?: return "text.bubble"
            default: return "folder"
            }
        }
    }

    private var lastSelectionRow = -1

    func outlineViewSelectionDidChange(_ notification: Notification) {
        if suppressSelection { return }
        if !confirmLeaveEditor() {
            suppressSelection = true
            if lastSelectionRow >= 0 { outline.selectRowIndexes([lastSelectionRow], byExtendingSelection: false) } else { outline.deselectAll(nil) }
            suppressSelection = false
            return
        }
        lastSelectionRow = outline.selectedRow
        showSelection()
        if !navigatingHistory, let k = selectedKey {
            if historyIndex < history.count - 1 { history.removeSubrange((historyIndex + 1)...) }
            if history.last.flatMap({ $0 }) != k { history.append(k); historyIndex = history.count - 1 }
        }
    }

    @objc func treeDoubleClick() {
        guard let n = selectedNode else { return }
        if !n.children.isEmpty {
            if outline.isItemExpanded(n) { outline.collapseItem(n) } else { outline.expandItem(n) }
        } else if n.key != nil, let r = selectedResource, r.type == .ordinal(RT.dialog) || r.type == .ordinal(RT.menu) {
            toggleDesigner(nil)
        }
    }

    /// Asks to compile pending editor changes. Returns false when the user cancels.
    private func confirmLeaveEditor() -> Bool {
        guard editorDirty else { return true }
        let choice = UI.ask("The script has been modified. Compile the changes?", info: "If you don't compile, your edits in the editor will be lost.",
                            buttons: ["Compile", "Discard", "Cancel"])
        switch choice {
        case 0: return compileCurrent()
        case 1: editorDirty = false; return true
        default: return false
        }
    }

    // MARK: Showing resources

    func showSelection() {
        editor.clearError()
        editorDirty = false
        guard let n = selectedNode else {
            context = .none
            headerLabel.stringValue = ""
            placeholder.stringValue = doc.resources.isEmpty ? "No resources." : "Select a resource in the tree."
            setContent(placeholder)
            hideDesigners()
            updateCompileButton()
            return
        }
        switch n.kind {
        case .script:
            context = .script
            headerLabel.stringValue = "Resource script: \(n.title)"
            if !scriptAuthoritative { doc.scriptText = Decompiler.rcFile(doc.resources.items, set: doc.resources, baseName: doc.url?.deletingPathExtension().lastPathComponent ?? "").script }
            editor.syntax = .rc
            editor.isEditable = true
            editor.text = doc.scriptText ?? ""
            setContent(editor)
            viewSwitch.setEnabled(false, forSegment: 1)
            hideDesigners()
            if let e = scriptCompileError { showCompileError(e) }
        case .type(let t):
            context = .none
            let list = doc.resources.resources(ofType: t)
            headerLabel.stringValue = "\(RT.displayName(t)) — \(list.count) resource\(list.count == 1 ? "" : "s")"
            if t.ordinal == RT.groupIcon || t.ordinal == RT.groupCursor || t.ordinal == RT.bitmap || t.ordinal == RT.icon {
                var imgs: [DisplayImage] = []
                for r in list.prefix(200) {
                    if let first = ImageFactory.images(for: r, in: doc.resources).max(by: { $0.pixelSize.width < $1.pixelSize.width && $1.pixelSize.width <= 256 }) {
                        var d = first; d.caption = "\(r.name)"; imgs.append(d)
                    }
                }
                imageViewer.show(images: imgs, autoZoom: false)
                setContent(imageViewer)
            } else {
                placeholder.stringValue = "\(list.count) \(RT.displayName(t)) resource\(list.count == 1 ? "" : "s").\nExpand the node to select a resource."
                setContent(placeholder)
            }
            hideDesigners()
        case .resource(let k):
            guard let r = doc.resources.get(k) else { return }
            headerLabel.stringValue = "\(RT.displayName(r.type)) : \(r.name) : \(r.lang)  (\(Languages.displayName(r.lang)))"
            let v = Decompiler.view(for: r, in: doc.resources)
            context = .resource(k, v)
            viewSwitch.setEnabled(true, forSegment: 1)
            if showBinary { showHex(r) } else { show(r, v) }
            showDesigners(for: r)
        }
        viewSwitch.selectedSegment = showBinary && selectedKey != nil ? 1 : 0
        updateCompileButton()
        updateStatus()
    }

    private func showHex(_ r: Resource) {
        hexContainer.hex.data = r.data
        setContent(hexContainer)
        hexContainer.hex.updateSize()
    }

    private func show(_ r: Resource, _ v: ResourceView) {
        imageViewer.clear()
        switch v {
        case .script(let s):
            editor.syntax = .rc; editor.isEditable = !doc.isReadOnly; editor.text = s; setContent(editor)
        case .text(let s, _):
            editor.syntax = s.contains("<") ? .xml : .plain
            editor.isEditable = !doc.isReadOnly; editor.text = s; setContent(editor)
        case .dfm(let s):
            editor.syntax = .dfm; editor.isEditable = !doc.isReadOnly; editor.text = s; setContent(editor)
        case .image, .bitmap, .iconGroup, .iconImage:
            imageViewer.show(images: ImageFactory.images(for: r, in: doc.resources))
            setContent(imageViewer)
        case .animatedCursor:
            if let (f, d) = Animations.ani(r.data) { imageViewer.show(animation: f, delays: d, caption: "Animated cursor, \(f.count) frames") ; setContent(imageViewer) }
            else { showHex(r) }
        case .media(let k):
            if k == .avi {
                if let (f, d, cap) = Animations.avi(r.data) { imageViewer.show(animation: f, delays: d, caption: cap); setContent(imageViewer) }
                else { placeholder.stringValue = "AVI clip (\(r.data.count) bytes) – this compression format can't be previewed.\nUse the Binary view or save the resource to a file."; setContent(placeholder) }
            } else {
                imageViewer.show(media: r.data, kind: k)
                setContent(imageViewer)
            }
        case .binary:
            showHex(r)
        }
    }

    @objc func viewSwitchChanged() {
        if viewSwitch.selectedSegment == 1 && editorDirty && !confirmLeaveEditor() { viewSwitch.selectedSegment = 0; return }
        showBinary = viewSwitch.selectedSegment == 1
        showSelection()
    }

    @objc func showEditorView(_ sender: Any?) { viewSwitch.selectedSegment = 0; viewSwitchChanged() }
    @objc func showBinaryView(_ sender: Any?) { viewSwitch.selectedSegment = 1; viewSwitchChanged() }

    private func editorChanged() {
        switch context {
        case .script, .template: editorDirty = true
        case .resource(_, let v) where v.isEditableText: editorDirty = true
        default: break
        }
    }

    private func updateCompileButton() {
        let editable: Bool
        switch context {
        case .script, .template: editable = true
        case .resource(_, let v): editable = v.isEditableText && !showBinary
        case .none: editable = false
        }
        compileButton.isHidden = !editable
        compileButton.isEnabled = editable && !doc.isReadOnly
        canCompile = editable && !doc.isReadOnly
        compileButton.keyEquivalent = ""
        compileButton.bezelColor = editorDirty ? .controlAccentColor : nil
    }

    private func updateStatus() {
        let n = doc.resources.count
        statusLeft.stringValue = "\(doc.kind.rawValue)" + (doc.url.map { " — \($0.path)" } ?? "") + "   •   \(n) resource\(n == 1 ? "" : "s")" + (doc.isReadOnly ? "   •   read-only" : "")
    }

    private func showCompileError(_ e: Error) {
        if let rc = e as? RCError, let loc = rc.location, loc.file.isEmpty || loc.file == (doc.url?.path ?? "") || isTemplateOrResourceScript {
            editor.showError(rc.description, line: loc.line, column: loc.column)
        } else {
            editor.showError("\(e)", line: nil, column: nil)
        }
    }

    private var isTemplateOrResourceScript: Bool {
        if case .script = context { return false }
        return true
    }

    // MARK: Designers

    private func showDesigners(for r: Resource) {
        guard Prefs.showDesigners, !showBinary else { hideDesigners(); return }
        if r.type == .ordinal(RT.dialog), let t = try? DialogTemplate.parse(r.data) {
            menuPanel.orderOut(nil)
            dialogPanel.load(t, name: "\(r.name)", resources: doc.resources)
            presentPanel(dialogPanel)
        } else if r.type == .ordinal(RT.menu), let m = try? MenuTemplate.parse(r.data) {
            dialogPanel.orderOut(nil)
            menuPanel.load(m, name: "\(r.name)")
            presentPanel(menuPanel)
        } else {
            hideDesigners()
        }
    }

    private func presentPanel(_ p: NSPanel) {
        guard let w = window else { return }
        if !p.isVisible {
            if p.parent == nil { w.addChildWindow(p, ordered: .above) }
            let f = w.frame
            let screen = w.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? f
            if f.maxX + p.frame.width + 8 <= screen.maxX {
                p.setFrameTopLeftPoint(NSPoint(x: f.maxX + 8, y: f.maxY - 60))
            } else if f.minX - p.frame.width - 8 >= screen.minX {
                p.setFrameTopLeftPoint(NSPoint(x: f.minX - p.frame.width - 8, y: f.maxY - 60))
            } else {
                p.setFrameTopLeftPoint(NSPoint(x: max(screen.minX, screen.maxX - p.frame.width - 10), y: f.maxY - 60))
            }
        }
        p.orderFront(nil)
    }

    private func hideDesigners() {
        dialogPanel.orderOut(nil)
        menuPanel.orderOut(nil)
    }

    @objc func toggleDesigner(_ sender: Any?) {
        guard let r = selectedResource else { return }
        if dialogPanel.isVisible || menuPanel.isVisible { hideDesigners(); return }
        let old = Prefs.showDesigners
        Prefs.showDesigners = true
        showDesigners(for: r)
        Prefs.showDesigners = old
    }

    private func designerChangedDialog(_ t: DialogTemplate, _ name: String) {
        guard let k = selectedKey, k.type == .ordinal(RT.dialog) else { return }
        doc.resources.setData(k, t.build())
        resourcesChanged(reloadTree: false)
        if let r = doc.resources.get(k), !showBinary, let s = try? Decompiler.script(for: r, includeLanguage: true) {
            editor.text = s
            context = .resource(k, .script(s))
            editorDirty = false
        }
    }

    private func designerChangedMenu(_ m: MenuTemplate, _ name: String) {
        guard let k = selectedKey, k.type == .ordinal(RT.menu) else { return }
        doc.resources.setData(k, m.build())
        resourcesChanged(reloadTree: false)
        if let r = doc.resources.get(k), !showBinary, let s = try? Decompiler.script(for: r, includeLanguage: true) {
            editor.text = s
            context = .resource(k, .script(s))
            editorDirty = false
        }
    }

    // MARK: Mutations & undo

    private func resourcesChanged(reloadTree: Bool = true, select: ResourceKey? = nil) {
        isDirty = true
        if isScriptDocument { scriptAuthoritative = false }
        if reloadTree { rebuildTree(select: select) }
        updateStatus()
    }

    /// Runs a mutation of the resource set with undo support.
    private func mutate(_ name: String, select: ResourceKey? = nil, _ f: () throws -> Void) {
        let before = doc.resources.copy()
        let wasDirty = isDirty, wasAuth = scriptAuthoritative, oldScript = doc.scriptText
        do {
            try f()
        } catch {
            doc.resources = before
            UI.error(error)
            return
        }
        registerUndo(before, name: name, wasDirty: wasDirty, auth: wasAuth, script: oldScript)
        resourcesChanged(select: select)
        showSelection()
    }

    private func registerUndo(_ set: ResourceSet, name: String, wasDirty: Bool, auth: Bool, script: String?) {
        guard let um = window?.undoManager else { return }
        let current = doc.resources.copy()
        let curDirty = isDirty, curAuth = scriptAuthoritative, curScript = doc.scriptText
        um.registerUndo(withTarget: self) { t in
            t.registerUndo(current, name: name, wasDirty: curDirty, auth: curAuth, script: curScript)
            t.doc.resources = set
            t.doc.scriptText = script
            t.rebuildTree()
            t.isDirty = wasDirty || true
            t.scriptAuthoritative = auth
            t.showSelection()
        }
        um.setActionName(name)
    }

    // MARK: Compile

    @objc func compileScript(_ sender: Any?) { _ = compileCurrent() }

    @discardableResult
    private func compileCurrent() -> Bool {
        if doc.isReadOnly { UI.alert("This file is read-only", info: "Packed or compressed executables can't be modified."); return false }
        let text = editor.text
        switch context {
        case .script:
            let before = doc.resources.copy()
            let oldScript = doc.scriptText
            let wasDirty = isDirty
            do {
                try compileWholeScript(text)
                editor.clearError()
                registerUndo(before, name: "Compile Script", wasDirty: wasDirty, auth: true, script: oldScript)
                isDirty = true
                scriptAuthoritative = true
                editorDirty = false
                rebuildTree()
                selectNode(kind: .script, notify: false)
                statusLeft.stringValue = "Script compiled successfully — \(doc.resources.count) resources."
                return true
            } catch {
                showCompileError(error)
                NSSound.beep()
                return false
            }
        case .template:
            do {
                let compiler = RCCompiler()
                if let u = doc.url { compiler.includePaths = [u.deletingLastPathComponent()] }
                let res = try compiler.compile(text: text, fileName: "", directory: doc.url?.deletingLastPathComponent(), defaultLanguage: 0)
                let existing = res.resources.items.filter { doc.resources.get($0.key) != nil }
                if !existing.isEmpty, UI.ask("Replace existing resources?", info: existing.map { $0.key.description }.joined(separator: "\n"), buttons: ["Replace", "Cancel"]) != 0 { return false }
                editorDirty = false
                let first = res.resources.items.first?.key
                mutate("Add Resource", select: first) {
                    for r in res.resources.items { _ = try doc.resources.add(r, mode: .addOverwrite) }
                }
                return true
            } catch {
                showCompileError(error)
                NSSound.beep()
                return false
            }
        case .resource(let k, let v):
            guard let r = doc.resources.get(k) else { return false }
            do {
                switch v {
                case .script:
                    let compiler = RCCompiler()
                    if let u = doc.url { compiler.includePaths = [u.deletingLastPathComponent()] }
                    let res = try compiler.compile(text: text, fileName: "", directory: doc.url?.deletingLastPathComponent(), defaultLanguage: r.lang)
                    guard !res.resources.isEmpty else { throw RHError("The script doesn't define any resources.") }
                    editorDirty = false
                    let newKey = res.resources.items.first?.key
                    mutate("Compile Script", select: newKey) {
                        _ = doc.resources.remove(k, includeGroupMembers: false)
                        for nr in res.resources.items { _ = try doc.resources.add(nr, mode: .addOverwrite) }
                    }
                case .text(_, let enc):
                    let data = enc.encode(text, codePage: Languages.codePage(r.lang))
                    editorDirty = false
                    mutate("Compile Text", select: k) { doc.resources.setData(k, data) }
                case .dfm:
                    let data = try DFM.textToBinary(text, utf8Strings: DFM.usesUTF8Strings(r.data))
                    editorDirty = false
                    mutate("Compile Form", select: k) { doc.resources.setData(k, data) }
                default:
                    return true
                }
                editor.clearError()
                statusLeft.stringValue = "Compiled successfully."
                return true
            } catch {
                showCompileError(error)
                NSSound.beep()
                return false
            }
        case .none:
            return true
        }
    }

    // MARK: Saving

    @objc func saveDocument(_ sender: Any?) { _ = save() }

    @discardableResult
    func save() -> Bool {
        if editorDirty && !confirmLeaveEditor() { return false }
        guard let url = doc.url, doc.kind != .new else { return saveAs() }
        return write(to: url, format: nil)
    }

    @objc func saveDocumentAs(_ sender: Any?) { _ = saveAs() }

    @discardableResult
    func saveAs() -> Bool {
        if editorDirty && !confirmLeaveEditor() { return false }
        let p = NSSavePanel()
        p.canCreateDirectories = true
        p.isExtensionHidden = false
        let fmt = NSPopUpButton()
        var choices: [(String, String)] = []
        if doc.kind == .pe { choices.append(("Windows executable (same type as original)", doc.url?.pathExtension ?? "exe")) }
        choices += [("Compiled resources (*.res)", "res"), ("Resource script (*.rc)", "rc")]
        fmt.addItems(withTitles: choices.map { $0.0 })
        let h = Handler { [weak p, weak fmt] in
            guard let p = p, let fmt = fmt else { return }
            let ext = choices[fmt.indexOfSelectedItem].1
            p.nameFieldStringValue = ((p.nameFieldStringValue as NSString).deletingPathExtension as NSString).appendingPathExtension(ext) ?? p.nameFieldStringValue
        }
        fmt.target = h; fmt.action = #selector(Handler.fire)
        let acc = NSStackView(views: [NSTextField(labelWithString: "Format:"), fmt])
        acc.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        p.accessoryView = acc
        p.nameFieldStringValue = doc.url?.lastPathComponent ?? "Untitled.res"
        if doc.kind == .rc || doc.kind == .text { fmt.selectItem(at: choices.count - 1) }
        else if doc.kind != .pe { fmt.selectItem(at: 0) }
        if let d = doc.url?.deletingLastPathComponent() { p.directoryURL = d }
        guard p.runModal() == .OK, let url = p.url else { return false }
        _ = h
        let ext = url.pathExtension.lowercased()
        let format: ResourceDocument.SaveFormat = ext == "res" ? .res : (ext == "rc" || ext == "rc2" ? .rc : (doc.kind == .pe ? .pe : .res))
        let ok = write(to: url, format: format)
        if ok {
            window?.title = url.lastPathComponent
            window?.representedURL = url
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        }
        return ok
    }

    private func write(to url: URL, format: ResourceDocument.SaveFormat?) -> Bool {
        do {
            let fmt = format ?? ResourceDocument.format(for: url, sourceKind: doc.kind)
            if fmt == .rc && isScriptDocument && scriptAuthoritative, let s = doc.scriptText, url == doc.url {
                try Data(s.utf8).write(to: url, options: .atomic)
            } else {
                let warnings = try doc.save(to: url, format: fmt, backup: Prefs.createBackup)
                if !warnings.isEmpty { statusLeft.stringValue = warnings.joined(separator: "; ") }
            }
            if url == doc.url || doc.url == nil { isDirty = false }
            else if fmt != .pe || doc.kind == .pe { isDirty = false }
            updateStatus()
            statusLeft.stringValue = "Saved \(url.lastPathComponent)"
            return true
        } catch {
            UI.error(error, title: "Unable to save \(url.lastPathComponent)")
            return false
        }
    }

    // MARK: Window delegate

    func windowShouldClose(_ sender: NSWindow) -> Bool { confirmClose() }

    func confirmClose() -> Bool {
        if editorDirty {
            switch UI.ask("Compile changes in the editor before closing?", buttons: ["Compile", "Discard", "Cancel"]) {
            case 0: if !compileCurrent() { return false }
            case 1: editorDirty = false
            default: return false
            }
        }
        guard isDirty else { return true }
        switch UI.ask("Save changes to \"\(doc.displayName)\"?", info: "Your changes will be lost if you don't save them.", buttons: ["Save", "Don't Save", "Cancel"]) {
        case 0: return save()
        case 1: return true
        default: return false
        }
    }

    func windowWillClose(_ notification: Notification) {
        externalEdits.forEach { $0.stop() }
        externalEdits = []
        imageViewer.clear()
        dialogPanel.orderOut(nil)
        menuPanel.orderOut(nil)
        onClose?(self)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        PreferencesWindow.shared.onChange = { [weak self] in self?.preferencesChanged() }
    }

    func preferencesChanged() {
        editor.applyFont()
        editor.setWordWrap(Prefs.wordWrap)
        editor.highlight()
        dialogPanel.canvas.showGrid = Prefs.showGrid
    }

    // MARK: Action menu commands

    private func requireResource() -> Resource? {
        guard let r = selectedResource else { NSSound.beep(); return nil }
        return r
    }

    private func requireWritable() -> Bool {
        if doc.isReadOnly { UI.alert("This file is read-only", info: "Packed or compressed executables can't be modified."); return false }
        return true
    }

    @objc func saveResourceAs(_ sender: Any?) {
        guard let r = requireResource() else { return }
        let (ext, data) = ResourceOps.exportFile(r, in: doc.resources)
        let p = NSSavePanel()
        let base = (doc.url?.deletingPathExtension().lastPathComponent ?? "resource") + "_" + r.name.fileSafe
        p.nameFieldStringValue = base + "." + ext
        p.message = "Save the resource as .\(ext), or use the extension .res, .rc or .bin."
        guard p.runModal() == .OK, let url = p.url else { return }
        do {
            switch url.pathExtension.lowercased() {
            case "res": try Data(RESFile.write(ResourceOps.withGroupMembers([r], from: doc.resources))).write(to: url)
            case "rc":
                let list = ResourceOps.withGroupMembers([r], from: doc.resources)
                let (s, files) = Decompiler.rcFile(list, set: doc.resources, baseName: url.deletingPathExtension().lastPathComponent)
                for f in files { try Data(f.data).write(to: url.deletingLastPathComponent().appendingPathComponent(f.fileName)) }
                try Data(s.utf8).write(to: url)
            case "bin": try Data(r.data).write(to: url)
            default: try Data(data).write(to: url)
            }
            statusLeft.stringValue = "Saved \(url.lastPathComponent)"
        } catch { UI.error(error) }
    }

    @objc func saveTypeGroup(_ sender: Any?) {
        guard let t = selectedType else { NSSound.beep(); return }
        saveResources(doc.resources.resources(ofType: t), suggested: RT.displayName(t).replacingOccurrences(of: " ", with: "_"))
    }

    @objc func saveAllResources(_ sender: Any?) {
        saveResources(doc.resources.items, suggested: doc.url?.deletingPathExtension().lastPathComponent ?? "resources")
    }

    private func saveResources(_ list: [Resource], suggested: String) {
        guard !list.isEmpty else { NSSound.beep(); return }
        let p = NSSavePanel()
        p.nameFieldStringValue = suggested + ".rc"
        p.message = "Save as a resource script (*.rc) with separate binary files, or as compiled resources (*.res)."
        guard p.runModal() == .OK, let url = p.url else { return }
        do {
            let full = ResourceOps.withGroupMembers(list, from: doc.resources)
            if url.pathExtension.lowercased() == "res" {
                try Data(RESFile.write(full)).write(to: url)
            } else {
                let (s, files) = Decompiler.rcFile(full, set: doc.resources, baseName: url.deletingPathExtension().lastPathComponent)
                for f in files { try Data(f.data).write(to: url.deletingLastPathComponent().appendingPathComponent(f.fileName)) }
                try Data(s.utf8).write(to: url)
            }
            statusLeft.stringValue = "Saved \(full.count) resources to \(url.lastPathComponent)"
        } catch { UI.error(error) }
    }

    @objc func replaceResource(_ sender: Any?) {
        guard requireWritable(), let r = requireResource() else { return }
        let p = NSOpenPanel()
        p.message = "Choose a file to replace \(RT.displayName(r.type)) \(r.name) (language \(r.lang))"
        guard p.runModal() == .OK, let url = p.url else { return }
        // A container (res/exe/rc) replaces with the resource of the same type & name if present.
        mutate("Replace Resource", select: r.key) {
            let mask = ResourceMask(type: r.type, name: r.name, lang: r.lang)
            let keys = try ResourceOps.addFile(url, mask: mask, to: doc.resources, mode: .addOverwrite)
            if keys.isEmpty { throw RHError("No matching resource found in \(url.lastPathComponent).") }
        }
    }

    @objc func addBinaryResource(_ sender: Any?) {
        guard requireWritable() else { return }
        let p = NSOpenPanel()
        p.message = "Choose an image or binary file to add as a resource"
        guard p.runModal() == .OK, let url = p.url else { return }
        AddBinarySheet.ask(file: url, set: doc.resources, defaultLang: selectedResource?.lang ?? 1033, on: window) { [weak self] req in
            guard let self = self else { return }
            var key = ResourceKey(type: req.type, name: req.name, lang: req.lang)
            if req.type == .ordinal(RT.icon) { key.type = .ordinal(RT.groupIcon) }
            if req.type == .ordinal(RT.cursor) { key.type = .ordinal(RT.groupCursor) }
            self.mutate("Add Resource", select: key) {
                let keys = try ResourceOps.addFile(url, mask: ResourceMask(type: req.type, name: req.name, lang: req.lang), to: self.doc.resources, mode: req.mode)
                if keys.isEmpty { throw RHError("A resource \(RT.displayName(req.type)) \(req.name) with language \(req.lang) already exists.") }
            }
        }
    }

    @objc func addFromResourceFile(_ sender: Any?) {
        guard requireWritable() else { return }
        let p = NSOpenPanel()
        p.message = "Choose a resource file (*.res, *.rc, *.exe, *.dll …)"
        guard p.runModal() == .OK, let url = p.url else { return }
        do {
            let compiler = RCCompiler()
            compiler.includePaths = [url.deletingLastPathComponent()]
            guard let set = try ResourceOps.loadContainer(url, compiler: compiler), !set.isEmpty else {
                UI.alert("No resources found", info: "\(url.lastPathComponent) doesn't contain resources, or isn't a resource container. Use Add Binary or Image Resource to add arbitrary files.")
                return
            }
            ImportSheet.ask(source: set, fileName: url.lastPathComponent, on: window) { [weak self] list, mode in
                guard let self = self, !list.isEmpty else { return }
                let src = ResourceSet(list)
                self.mutate("Import Resources", select: list.first?.key) {
                    let added = try ResourceOps.merge(src, into: self.doc.resources, mode: mode)
                    self.statusLeft.stringValue = "Imported \(added.count) resources."
                }
            }
        } catch { UI.error(error) }
    }

    @objc func addFromTemplate(_ sender: Any?) {
        guard requireWritable(), confirmLeaveEditor() else { return }
        ScriptTemplates.ask(on: window) { [weak self] text in
            guard let self = self else { return }
            self.suppressSelection = true
            self.outline.deselectAll(nil)
            self.suppressSelection = false
            self.hideDesigners()
            self.context = .template
            self.showBinary = false
            self.viewSwitch.selectedSegment = 0
            self.headerLabel.stringValue = "New resource from template — edit, then press Compile Script (F5) to add it"
            self.editor.syntax = .rc
            self.editor.isEditable = true
            self.editor.text = text
            self.setContent(self.editor)
            self.editorDirty = true
            self.window?.makeFirstResponder(self.editor.textView)
        }
    }

    @objc func addBlankDialog(_ sender: Any?) { addTemplateNamed("DIALOGEX") }
    @objc func addBlankMenu(_ sender: Any?) { addTemplateNamed("MENU") }

    private func addTemplateNamed(_ name: String) {
        guard requireWritable(), let tpl = ScriptTemplates.all.first(where: { $0.0 == name })?.1 else { return }
        do {
            let res = try RCCompiler().compile(text: tpl, defaultLanguage: selectedResource?.lang ?? 1033)
            guard var r = res.resources.items.first else { return }
            r.name = .ordinal(doc.resources.nextFreeID(type: r.type.ordinal ?? 0, after: 100))
            mutate("Add \(name)", select: r.key) { _ = try doc.resources.add(r, mode: .add) }
        } catch { UI.error(error) }
    }

    @objc func deleteResource(_ sender: Any?) {
        guard requireWritable(), let n = selectedNode else { NSSound.beep(); return }
        switch n.kind {
        case .resource(let k):
            guard UI.ask("Delete \(RT.displayName(k.type)) \(k.name) (language \(k.lang))?", buttons: ["Delete", "Cancel"]) == 0 else { return }
            let row = outline.selectedRow
            mutate("Delete Resource") { _ = doc.resources.remove(k) }
            let r = min(row, outline.numberOfRows - 1)
            if r >= 0 { outline.selectRowIndexes([r], byExtendingSelection: false) }
        case .type(let t):
            deleteAllOfType(t)
        case .script: NSSound.beep()
        }
    }

    @objc func deleteTypeGroup(_ sender: Any?) {
        guard requireWritable(), let t = selectedType else { NSSound.beep(); return }
        deleteAllOfType(t)
    }

    private func deleteAllOfType(_ t: ResID) {
        let n = doc.resources.resources(ofType: t).count
        guard UI.ask("Delete all \(n) \(RT.displayName(t)) resources?", buttons: ["Delete", "Cancel"]) == 0 else { return }
        mutate("Delete Resources") { _ = doc.resources.remove(matching: ResourceMask(type: t)) }
    }

    @objc func renameResource(_ sender: Any?) {
        guard requireWritable(), let r = requireResource() else { return }
        guard let s = UI.prompt("Rename \(RT.displayName(r.type)) \(r.name)", info: "Enter a new name (an integer ID or text):", defaultValue: "\(r.name)") else { return }
        let t = s.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        let newName = ResourceMask.parseName(t)
        mutate("Rename Resource", select: ResourceKey(type: r.type, name: newName, lang: r.lang)) { try doc.resources.rename(r.key, to: newName) }
    }

    @objc func changeLanguage(_ sender: Any?) {
        guard requireWritable(), let r = requireResource() else { return }
        LanguagePicker.ask(title: "Change Language", message: "Change the language of \(RT.displayName(r.type)) \(r.name):", current: r.lang, on: window) { [weak self] lang in
            guard let self = self else { return }
            self.mutate("Change Language", select: ResourceKey(type: r.type, name: r.name, lang: lang)) { try self.doc.resources.changeLanguage(of: r.key, to: lang) }
        }
    }

    @objc func changeLanguageOfType(_ sender: Any?) {
        guard requireWritable(), let t = selectedType else { NSSound.beep(); return }
        LanguagePicker.ask(title: "Change Language", message: "Change the language of all \(RT.displayName(t)) resources:", current: selectedResource?.lang, on: window) { [weak self] lang in
            guard let self = self else { return }
            self.mutate("Change Language") {
                for r in self.doc.resources.resources(ofType: t) { try self.doc.resources.changeLanguage(of: r.key, to: lang) }
            }
        }
    }

    @objc func changeAllLanguages(_ sender: Any?) {
        guard requireWritable(), !doc.resources.isEmpty else { return }
        LanguagePicker.ask(title: "Change Language of All Resources", message: "Change the language of every resource in this file:", current: selectedResource?.lang, on: window) { [weak self] lang in
            guard let self = self else { return }
            self.mutate("Change All Languages") { self.doc.resources.changeAllLanguages(to: lang) }
        }
    }

    @objc func changeTextFormat(_ sender: Any?) {
        guard requireWritable(), let r = requireResource(), case .resource(_, .text(let s, let enc)) = context else {
            UI.alert("Change Text Format", info: "Select a text resource (for example a manifest or HTML resource) first."); return
        }
        let sheet = FormSheet(title: "Change Text Format")
        let pop = NSPopUpButton()
        pop.addItems(withTitles: TextEncodingKind.allCases.map { $0.rawValue })
        pop.selectItem(withTitle: enc.rawValue)
        sheet.row("Encoding", pop)
        sheet.begin(on: window) { [weak self] ok in
            guard ok, let self = self, let newEnc = TextEncodingKind(rawValue: pop.titleOfSelectedItem ?? "") else { return }
            let text = self.editorDirty ? self.editor.text : s
            self.editorDirty = false
            self.mutate("Change Text Format", select: r.key) { self.doc.resources.setData(r.key, newEnc.encode(text, codePage: Languages.codePage(r.lang))) }
        }
    }

    // MARK: Replace icon / external editing / find in script

    @objc func replaceIcon(_ sender: Any?) {
        guard requireWritable() else { return }
        let p = NSOpenPanel()
        p.message = "Choose the new icon (*.ico, *.cur, or an image such as PNG)"
        p.allowedContentTypes = [.ico, .png, .jpeg, .tiff, .bmp, .heic, .image, .data]
        guard p.runModal() == .OK, let url = p.url else { return }
        do {
            let icon = try IconFiles.load(url)
            var pre = selectedKey
            if let k = pre, k.type != .ordinal(RT.groupIcon) && k.type != .ordinal(RT.groupCursor) { pre = nil }
            ReplaceIconSheet.ask(set: doc.resources, newIcon: icon, fileName: url.lastPathComponent, preselect: pre, on: window) { [weak self] g in
                guard let self = self else { return }
                self.mutate("Replace Icon", select: g.key) {
                    _ = try ImageUtil.addIconGroup(file: icon, name: g.name, lang: g.lang, to: self.doc.resources, mode: .addOverwrite)
                }
                self.statusLeft.stringValue = "Replaced \(RT.displayName(g.type)) \(g.name) with \(url.lastPathComponent)"
            }
        } catch { UI.error(error) }
    }

    private var externalEdits: [ExternalEditSession] = []

    @objc func editExternally(_ sender: Any?) {
        guard requireWritable(), let r = requireResource() else { return }
        if editorDirty && !confirmLeaveEditor() { return }
        let (ext, data) = ResourceOps.exportFile(r, in: doc.resources)
        let url = ExternalEditSession.temporaryURL(for: r, ext: ext, docName: doc.displayName)
        do { try Data(data).write(to: url) } catch { UI.error(error); return }
        externalEdits.removeAll { $0.key == r.key }
        let key = r.key
        let session = ExternalEditSession(key: key, url: url) { [weak self] changed in self?.reimportExternal(changed, key: key) }
        externalEdits.append(session)
        let opened: Bool
        if let app = (sender as? NSMenuItem)?.representedObject as? URL {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            opened = true
        } else {
            opened = NSWorkspace.shared.open(url)
        }
        if !opened { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        statusLeft.stringValue = "Editing \(url.lastPathComponent) externally — saved changes are imported automatically."
    }

    @objc func editExternallyWith(_ sender: Any?) {
        guard selectedResource != nil else { NSSound.beep(); return }
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.application]
        p.message = "Choose the app to edit the resource with"
        guard p.runModal() == .OK, let app = p.url else { return }
        let item = NSMenuItem()
        item.representedObject = app
        editExternally(item)
    }

    private func reimportExternal(_ url: URL, key: ResourceKey) {
        guard doc.resources.get(key) != nil else { return }
        let mask = ResourceMask(type: key.type, name: key.name, lang: key.lang)
        mutate("Edit Externally", select: key) {
            if key.type == .ordinal(RT.groupIcon) || key.type == .ordinal(RT.groupCursor) {
                _ = try ImageUtil.addIconGroup(file: try IconFiles.load(url), name: key.name, lang: key.lang, to: doc.resources, mode: .addOverwrite)
            } else {
                let keys = try ResourceOps.addFile(url, mask: mask, to: doc.resources, mode: .addOverwrite)
                if keys.isEmpty { throw RHError("Nothing could be imported from \(url.lastPathComponent).") }
            }
        }
        statusLeft.stringValue = "Imported changes from \(url.lastPathComponent)"
    }

    @objc func findInScript(_ sender: Any?) {
        guard contentBox.subviews.first === editor else { NSSound.beep(); return }
        window?.makeFirstResponder(editor.textView)
        let item = NSMenuItem()
        item.tag = (sender as? NSMenuItem)?.tag ?? NSTextFinder.Action.showReplaceInterface.rawValue
        editor.textView.performTextFinderAction(item)
    }

    // MARK: Navigation

    @objc func goBack(_ sender: Any?) { navigate(-1) }
    @objc func goForward(_ sender: Any?) { navigate(1) }

    private func navigate(_ d: Int) {
        var i = historyIndex + d
        while i >= 0 && i < history.count {
            if let k = history[i], findNode(.resource(k)) != nil {
                historyIndex = i
                navigatingHistory = true
                selectNode(kind: .resource(k))
                navigatingHistory = false
                return
            }
            i += d
        }
        NSSound.beep()
    }

    @objc func expandAll(_ sender: Any?) { outline.expandItem(nil, expandChildren: true) }
    @objc func collapseAll(_ sender: Any?) { outline.collapseItem(nil, collapseChildren: true) }

    // MARK: Find

    @objc func find(_ sender: Any?) {
        FindSheet.ask(on: window) { [weak self] o in self?.lastFind = o; self?.performFind(o, fromStart: true) }
    }

    @objc func findNext(_ sender: Any?) {
        guard let o = lastFind else { find(sender); return }
        performFind(o, fromStart: false)
    }

    private func performFind(_ o: FindOptions, fromStart: Bool) {
        // 1. within the current editor, after the current selection
        if contentBox.subviews.first === editor {
            let tv = editor.textView
            let hay = tv.string as NSString
            let start = fromStart && o.searchAll ? 0 : NSMaxRange(tv.selectedRange())
            if start < hay.length, let r = FindSheet.matches(hay.substring(from: start), o) {
                let range = NSRange(location: start + r.location, length: r.length)
                tv.setSelectedRange(range); tv.scrollRangeToVisible(range); tv.showFindIndicator(for: range)
                window?.makeFirstResponder(tv)
                return
            }
            if !o.searchAll { NSSound.beep(); statusLeft.stringValue = "\"\(o.text)\" not found."; return }
        }
        // 2. subsequent resources (names and decompiled text)
        let items = doc.resources.items
        guard !items.isEmpty else { NSSound.beep(); return }
        let currentIdx = selectedKey.flatMap { k in items.firstIndex { $0.key == k } } ?? -1
        for step in 1...items.count {
            let r = items[(currentIdx + step + items.count) % items.count]
            if currentIdx >= 0 && step == items.count && !fromStart { break }
            let nameHit = FindSheet.matches("\(r.name)", o) != nil
            var text: String?
            switch Decompiler.view(for: r, in: doc.resources) {
            case .script(let s), .text(let s, _), .dfm(let s): text = s
            default: text = nil
            }
            if nameHit || (text.flatMap { FindSheet.matches($0, o) } != nil) {
                if !confirmLeaveEditor() { return }
                selectNode(kind: .resource(r.key))
                if let t = text, let range = FindSheet.matches(t, o), contentBox.subviews.first === editor {
                    let tv = editor.textView
                    tv.setSelectedRange(range); tv.scrollRangeToVisible(range); tv.showFindIndicator(for: range)
                }
                statusLeft.stringValue = "Found \"\(o.text)\" in \(RT.displayName(r.type)) \(r.name)"
                return
            }
        }
        NSSound.beep()
        statusLeft.stringValue = "\"\(o.text)\" not found."
    }

    // MARK: Context menu & validation

    private func treeContextMenu() -> NSMenu {
        let m = NSMenu()
        m.add("Save Resource as…", #selector(saveResourceAs(_:)), "", [], target: self)
        m.add("Replace Resource…", #selector(replaceResource(_:)), "", [], target: self)
        m.add("Edit Externally", #selector(editExternally(_:)), "", [], target: self)
        m.add("Edit Externally With…", #selector(editExternallyWith(_:)), "", [], target: self)
        m.sep()
        m.add("Rename Resource…", #selector(renameResource(_:)), "", [], target: self)
        m.add("Change Language…", #selector(changeLanguage(_:)), "", [], target: self)
        m.add("Delete Resource", #selector(deleteResource(_:)), "", [], target: self)
        m.sep()
        m.add("Save Type Group as…", #selector(saveTypeGroup(_:)), "", [], target: self)
        m.add("Change Language of Type Group…", #selector(changeLanguageOfType(_:)), "", [], target: self)
        m.add("Delete Type Group", #selector(deleteTypeGroup(_:)), "", [], target: self)
        m.sep()
        m.add("Show Designer", #selector(toggleDesigner(_:)), "", [], target: self)
        m.add("Expand All", #selector(expandAll(_:)), "", [], target: self)
        m.add("Collapse All", #selector(collapseAll(_:)), "", [], target: self)
        return m
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool { validate(item.action) }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { validate(item.action) }

    private func validate(_ action: Selector?) -> Bool {
        let hasRes = selectedResource != nil
        let writable = !doc.isReadOnly
        switch action {
        case #selector(saveResourceAs(_:)), #selector(renameResource(_:)), #selector(changeLanguage(_:)), #selector(replaceResource(_:)):
            return hasRes && (action == #selector(saveResourceAs(_:)) || writable)
        case #selector(deleteResource(_:)): return writable && selectedType != nil
        case #selector(replaceIcon(_:)): return writable && doc.resources.items.contains { $0.type == .ordinal(RT.groupIcon) || $0.type == .ordinal(RT.groupCursor) }
        case #selector(editExternally(_:)), #selector(editExternallyWith(_:)): return writable && hasRes
        case #selector(findInScript(_:)): return contentBox.subviews.first === editor
        case #selector(saveTypeGroup(_:)): return selectedType != nil
        case #selector(deleteTypeGroup(_:)), #selector(changeLanguageOfType(_:)): return writable && selectedType != nil
        case #selector(saveAllResources(_:)): return !doc.resources.isEmpty
        case #selector(changeAllLanguages(_:)): return writable && !doc.resources.isEmpty
        case #selector(compileScript(_:)): return canCompile
        case #selector(addBinaryResource(_:)), #selector(addFromResourceFile(_:)), #selector(addFromTemplate(_:)), #selector(addBlankDialog(_:)), #selector(addBlankMenu(_:)):
            return writable
        case #selector(changeTextFormat(_:)):
            if case .resource(_, .text) = context { return writable }
            return false
        case #selector(toggleDesigner(_:)):
            return selectedResource.map { $0.type == .ordinal(RT.dialog) || $0.type == .ordinal(RT.menu) } ?? false
        case #selector(goBack(_:)): return historyIndex > 0
        case #selector(goForward(_:)): return historyIndex < history.count - 1
        case #selector(showBinaryView(_:)): return hasRes
        case #selector(saveDocument(_:)): return isDirty || doc.kind == .new
        default: return true
        }
    }
}
