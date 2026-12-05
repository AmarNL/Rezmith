import AppKit
import RezmithCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var controllers: [MainWindowController] = []
    private var pendingOpen: [URL] = []
    private var launched = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildMainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        launched = true
        // Files passed as plain arguments (e.g. `open -a Rezmith file.exe --args` or direct execution)
        let args = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-") }
        var urls = pendingOpen
        for a in args where FileManager.default.fileExists(atPath: a) { urls.append(URL(fileURLWithPath: a)) }
        pendingOpen = []
        if urls.isEmpty { newDocument(nil) } else { open(urls: urls) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if launched { open(urls: urls) } else { pendingOpen += urls }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        for c in controllers where c.isDirty {
            c.window?.makeKeyAndOrderFront(nil)
            if !c.confirmClose() { return .terminateCancel }
            c.isDirty = false
        }
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { newDocument(nil) }
        return true
    }

    // MARK: Documents

    func open(urls: [URL]) {
        for u in urls { open(url: u) }
    }

    func open(url: URL) {
        if let existing = controllers.first(where: { $0.doc.url?.standardizedFileURL == url.standardizedFileURL }) {
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        do {
            let d = try ResourceDocument(url: url)
            // Replace an untouched empty window instead of stacking a new one.
            if let empty = controllers.first(where: { $0.isEmptyUntitled }), controllers.count == 1 {
                empty.window?.close()
            }
            present(MainWindowController(document: d))
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        } catch {
            UI.alert("Unable to open \(url.lastPathComponent)", info: "\(error)", style: .critical)
        }
    }

    private func present(_ c: MainWindowController) {
        c.onClose = { [weak self] wc in
            DispatchQueue.main.async { self?.controllers.removeAll { $0 === wc } }
        }
        controllers.append(c)
        if let front = NSApp.keyWindow, front !== c.window, controllers.count > 1 {
            c.window?.setFrameTopLeftPoint(NSPoint(x: front.frame.minX + 24, y: front.frame.maxY - 24))
        } else if c.window?.frameAutosaveName.isEmpty ?? true || controllers.count == 1 {
            if !(c.window?.setFrameUsingName("RHMainWindow") ?? false) { c.window?.center() }
        }
        c.showWindow(nil)
    }

    @objc func newDocument(_ sender: Any?) {
        present(MainWindowController(document: ResourceDocument()))
    }

    @objc func openDocument(_ sender: Any?) {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = false
        p.message = "Open a Windows executable (*.exe, *.dll, *.mui, *.scr, *.cpl, *.ocx …), resource file (*.res) or resource script (*.rc)"
        guard p.runModal() == .OK else { return }
        open(urls: p.urls)
    }

    @objc func showPreferences(_ sender: Any?) { PreferencesWindow.shared.show() }
    @objc func showHelp(_ sender: Any?) { HelpWindow.shared.show() }
    @objc func showAbout(_ sender: Any?) { AboutBox.show() }

    @objc func installCommandLineTool(_ sender: Any?) {
        let cli = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/rezmith")
        guard FileManager.default.fileExists(atPath: cli.path) else {
            UI.alert("Command line tool not found", info: "The rezmith tool should be at \(cli.path)."); return
        }
        let dest = URL(fileURLWithPath: "/usr/local/bin/rezmith")
        let cmd = "ln -sf '\(cli.path)' '\(dest.path)'"
        let choice = UI.ask("Install the command line tool?",
                            info: "A link named \"rezmith\" will be created in /usr/local/bin pointing to:\n\(cli.path)\n\nAlternatively, run this in Terminal:\n\(cmd)",
                            buttons: ["Copy Command", "Cancel"], style: .informational)
        if choice == 0 {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("sudo mkdir -p /usr/local/bin && sudo " + cmd, forType: .string)
            UI.alert("Command copied", info: "Paste it into Terminal and enter your password to install.", style: .informational)
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { true }

    // MARK: Menu bar

    private func buildMainMenu() -> NSMenu {
        let main = NSMenu()
        func top(_ title: String) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let m = NSMenu(title: title)
            item.submenu = m
            main.addItem(item)
            return m
        }
        let appName = "Rezmith"
        let app = top(appName)
        app.add("About \(appName)", #selector(showAbout(_:)), "", [], target: self)
        app.sep()
        app.add("Settings…", #selector(showPreferences(_:)), ",", .command, target: self)
        app.add("Install Command Line Tool…", #selector(installCommandLineTool(_:)), "", [], target: self)
        app.sep()
        let services = NSMenu()
        let si = app.add("Services", nil, "", [])
        app.setSubmenu(services, for: si)
        NSApp.servicesMenu = services
        app.sep()
        app.add("Hide \(appName)", #selector(NSApplication.hide(_:)), "h")
        app.add("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
        app.add("Show All", #selector(NSApplication.unhideAllApplications(_:)), "")
        app.sep()
        app.add("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q")

        let file = top("File")
        file.add("New", #selector(newDocument(_:)), "n", .command, target: self)
        file.add("Open…", #selector(openDocument(_:)), "o", .command, target: self)
        let recent = NSMenu(title: "Open Recent")
        recent.add("Clear Menu", #selector(NSDocumentController.clearRecentDocuments(_:)), "", [])
        let ri = file.add("Open Recent", nil, "", [])
        file.setSubmenu(recent, for: ri)
        recent.perform(NSSelectorFromString("_setMenuName:"), with: "NSRecentDocumentsMenu")
        file.sep()
        file.add("Close", #selector(NSWindow.performClose(_:)), "w")
        file.add("Save", #selector(MainWindowController.saveDocument(_:)), "s")
        file.add("Save As…", #selector(MainWindowController.saveDocumentAs(_:)), "s", [.command, .shift])
        file.sep()
        file.add("Save All Resources to a RES or RC File…", #selector(MainWindowController.saveAllResources(_:)), "")

        let edit = top("Edit")
        edit.add("Undo", Selector(("undo:")), "z")
        edit.add("Redo", Selector(("redo:")), "z", [.command, .shift])
        edit.sep()
        edit.add("Cut", #selector(NSText.cut(_:)), "x")
        edit.add("Copy", #selector(NSText.copy(_:)), "c")
        edit.add("Paste", #selector(NSText.paste(_:)), "v")
        edit.add("Delete", #selector(NSText.delete(_:)), "")
        edit.add("Select All", #selector(NSText.selectAll(_:)), "a")
        edit.sep()
        edit.add("Find…", #selector(MainWindowController.find(_:)), "f")
        edit.add("Find Next", #selector(MainWindowController.findNext(_:)), "g")
        edit.sep()
        edit.add("Find in Script…", #selector(MainWindowController.findInScript(_:)), "f", [.command, .option]).tag = NSTextFinder.Action.showFindInterface.rawValue
        edit.add("Find and Replace in Script…", #selector(MainWindowController.findInScript(_:)), "f", [.command, .option, .shift]).tag = NSTextFinder.Action.showReplaceInterface.rawValue

        let action = top("Action")
        action.add("Compile Script", #selector(MainWindowController.compileScript(_:)), fkey(5), [])
        action.sep()
        action.add("Save Resource as…", #selector(MainWindowController.saveResourceAs(_:)), "r", [.command, .shift])
        action.add("Save Type Group as…", #selector(MainWindowController.saveTypeGroup(_:)), "")
        action.add("Save All Resources…", #selector(MainWindowController.saveAllResources(_:)), "")
        action.sep()
        action.add("Replace Resource…", #selector(MainWindowController.replaceResource(_:)), "r", [.command, .option])
        action.add("Replace Icon…", #selector(MainWindowController.replaceIcon(_:)), "r", .command)
        action.sep()
        action.add("Edit Externally", #selector(MainWindowController.editExternally(_:)), "e", [.command, .shift])
        action.add("Edit Externally With…", #selector(MainWindowController.editExternallyWith(_:)), "e", [.command, .shift, .option])
        action.sep()
        let add = NSMenu()
        add.add("From a Resource File (*.res, *.rc, *.exe, *.dll)…", #selector(MainWindowController.addFromResourceFile(_:)), "i", [.command, .shift])
        add.add("Binary or Image Resource…", #selector(MainWindowController.addBinaryResource(_:)), "m", [.command, .shift])
        add.add("Using a Script Template…", #selector(MainWindowController.addFromTemplate(_:)), "t", [.command, .shift])
        add.sep()
        add.add("Blank Dialog", #selector(MainWindowController.addBlankDialog(_:)), "")
        add.add("Blank Menu", #selector(MainWindowController.addBlankMenu(_:)), "")
        let addItem = action.add("Add Resource", nil, "", [])
        action.setSubmenu(add, for: addItem)
        action.sep()
        action.add("Delete Resource", #selector(MainWindowController.deleteResource(_:)), "\u{8}", .command)
        action.add("Delete Type Group", #selector(MainWindowController.deleteTypeGroup(_:)), "")
        action.add("Rename Resource…", #selector(MainWindowController.renameResource(_:)), fkey(2), [])
        action.sep()
        action.add("Change Language…", #selector(MainWindowController.changeLanguage(_:)), fkey(6), [])
        action.add("Change Language of Type Group…", #selector(MainWindowController.changeLanguageOfType(_:)), "")
        action.add("Change Language of All Resources…", #selector(MainWindowController.changeAllLanguages(_:)), fkey(6), [.shift])
        action.add("Change Text Format…", #selector(MainWindowController.changeTextFormat(_:)), "")

        let view = top("View")
        view.add("Editor", #selector(MainWindowController.showEditorView(_:)), "1")
        view.add("Binary", #selector(MainWindowController.showBinaryView(_:)), "2")
        view.sep()
        view.add("Show / Hide Designer", #selector(MainWindowController.toggleDesigner(_:)), "d", [.command, .shift])
        view.sep()
        view.add("Back", #selector(MainWindowController.goBack(_:)), "[")
        view.add("Forward", #selector(MainWindowController.goForward(_:)), "]")
        view.add("Expand All", #selector(MainWindowController.expandAll(_:)), "")
        view.add("Collapse All", #selector(MainWindowController.collapseAll(_:)), "")
        view.sep()
        view.add("Show Toolbar", #selector(NSWindow.toggleToolbarShown(_:)), "t", [.command, .option])
        view.add("Customize Toolbar…", #selector(NSWindow.runToolbarCustomizationPalette(_:)), "")
        view.add("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])

        let win = top("Window")
        win.add("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
        win.add("Zoom", #selector(NSWindow.performZoom(_:)), "")
        win.sep()
        win.add("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)), "")
        NSApp.windowsMenu = win

        let help = top("Help")
        help.add("Rezmith Help", #selector(showHelp(_:)), "?", .command, target: self)
        NSApp.helpMenu = help
        return main
    }
}
