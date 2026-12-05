import AppKit
import RezmithCore

enum SyntaxMode { case rc, dfm, xml, plain }

final class LineNumberRuler: NSRulerView {
    weak var textView: NSTextView?
    var errorLine: Int? { didSet { needsDisplay = true } }

    init(textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 44
    }
    required init(coder: NSCoder) { fatalError() }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        NSColor.controlBackgroundColor.blended(withFraction: 0.04, of: .labelColor)?.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height).fill()
        let text = tv.string as NSString
        let font = NSFont.monospacedDigitSystemFont(ofSize: max(9, (tv.font?.pointSize ?? 12) - 2), weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        let errAttrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let visible = tv.visibleRect
        let glyphRange = lm.glyphRange(forBoundingRect: visible, in: tc)
        let charRange = lm.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        // line number of first visible char
        var lineNo = 1
        if charRange.location > 0 {
            var idx = 0
            let limit = charRange.location
            while idx < limit {
                let r = text.lineRange(for: NSRange(location: idx, length: 0))
                idx = NSMaxRange(r)
                if idx <= limit { lineNo += 1 }
            }
        }
        let inset = tv.textContainerInset.height
        var idx = charRange.location
        let relativeY = convert(NSPoint.zero, from: tv).y
        repeat {
            let lineRange = text.lineRange(for: NSRange(location: idx, length: 0))
            let gr = lm.glyphRange(forCharacterRange: NSRange(location: lineRange.location, length: 0), actualCharacterRange: nil)
            var lineRect = lm.lineFragmentRect(forGlyphAt: min(gr.location, max(0, lm.numberOfGlyphs - 1)), effectiveRange: nil)
            if lm.numberOfGlyphs == 0 { lineRect = NSRect(x: 0, y: 0, width: 10, height: font.pointSize + 4) }
            let y = lineRect.minY + inset + relativeY
            let s = "\(lineNo)" as NSString
            let size = s.size(withAttributes: attrs)
            if lineNo == errorLine {
                NSColor.systemRed.setFill()
                NSRect(x: 0, y: y, width: bounds.width - 1, height: lineRect.height).fill()
                s.draw(at: NSPoint(x: bounds.width - size.width - 6, y: y + (lineRect.height - size.height) / 2), withAttributes: errAttrs)
            } else {
                s.draw(at: NSPoint(x: bounds.width - size.width - 6, y: y + (lineRect.height - size.height) / 2), withAttributes: attrs)
            }
            lineNo += 1
            idx = NSMaxRange(lineRange)
            if lineRange.length == 0 { break }
        } while idx < NSMaxRange(charRange)
        // ensure width fits
        let needed = ("\(max(lineNo, 100))" as NSString).size(withAttributes: attrs).width + 14
        if abs(needed - ruleThickness) > 1 { ruleThickness = needed }
    }
}

final class CodeEditor: NSView, NSTextViewDelegate {
    let scrollView: NSScrollView
    let textView: NSTextView
    let ruler: LineNumberRuler
    let errorLabel = NSTextField(wrappingLabelWithString: "")
    var errorHeight: NSLayoutConstraint!
    var onChange: (() -> Void)?
    var onSelectionChange: ((Int, Int) -> Void)?
    var syntax: SyntaxMode = .rc { didSet { highlight() } }
    private var suppress = false
    private var highlightWork: DispatchWorkItem?

    override init(frame: NSRect) {
        scrollView = NSTextView.scrollableTextView()
        textView = scrollView.documentView as! NSTextView
        ruler = LineNumberRuler(textView: textView)
        super.init(frame: frame)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.font = Prefs.editorFont
        textView.textContainerInset = NSSize(width: 4, height: 4)
        textView.delegate = self
        scrollView.hasVerticalRuler = true
        scrollView.verticalRulerView = ruler
        scrollView.rulersVisible = true
        scrollView.hasHorizontalScroller = true
        setWordWrap(Prefs.wordWrap)

        errorLabel.textColor = .systemRed
        errorLabel.font = .boldSystemFont(ofSize: 12)
        errorLabel.isSelectable = true
        errorLabel.backgroundColor = NSColor.systemRed.withAlphaComponent(0.08)
        errorLabel.drawsBackground = true

        for v in [scrollView, errorLabel] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        errorHeight = errorLabel.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor), scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            errorLabel.topAnchor.constraint(equalTo: scrollView.bottomAnchor),
            errorLabel.leadingAnchor.constraint(equalTo: leadingAnchor), errorLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            errorLabel.bottomAnchor.constraint(equalTo: bottomAnchor), errorHeight,
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(boundsChanged), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        scrollView.contentView.postsBoundsChangedNotifications = true
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc func boundsChanged() { ruler.needsDisplay = true }

    func setWordWrap(_ on: Bool) {
        if on {
            textView.isHorizontallyResizable = false
            textView.textContainer?.widthTracksTextView = true
            textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: .greatestFiniteMagnitude)
            textView.frame.size.width = scrollView.contentSize.width
        } else {
            textView.isHorizontallyResizable = true
            textView.textContainer?.widthTracksTextView = false
            textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
            textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
            textView.autoresizingMask = [.width, .height]
        }
    }

    var text: String {
        get { textView.string }
        set {
            suppress = true
            textView.string = newValue
            textView.undoManager?.removeAllActions()
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.scroll(.zero)
            suppress = false
            clearError()
            highlight()
            ruler.needsDisplay = true
        }
    }

    var isEditable: Bool {
        get { textView.isEditable }
        set { textView.isEditable = newValue; textView.backgroundColor = newValue ? .textBackgroundColor : NSColor.textBackgroundColor.blended(withFraction: 0.04, of: .gray) ?? .textBackgroundColor }
    }

    func applyFont() {
        textView.font = Prefs.editorFont
        setWordWrap(Prefs.wordWrap)
        highlight()
        ruler.needsDisplay = true
    }

    func textDidChange(_ notification: Notification) {
        if suppress { return }
        ruler.needsDisplay = true
        if ruler.errorLine != nil { clearError() }
        onChange?()
        highlightWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.highlight() }
        highlightWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        let loc = textView.selectedRange().location
        let s = textView.string as NSString
        let limit = min(loc, s.length)
        let prefix = s.substring(to: limit)
        let line = prefix.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        let lastNL = (prefix as NSString).range(of: "\n", options: .backwards)
        let col = lastNL.location == NSNotFound ? limit : limit - lastNL.location - 1
        onSelectionChange?(line, col)
    }

    // MARK: Errors

    func showError(_ message: String, line: Int?, column: Int?) {
        errorLabel.stringValue = message
        errorHeight.constant = max(22, min(80, errorLabel.intrinsicContentSize.height + 6))
        ruler.errorLine = line
        if let l = line { select(line: l, column: column ?? 1) }
    }

    func clearError() {
        errorLabel.stringValue = ""
        errorHeight.constant = 0
        ruler.errorLine = nil
    }

    func select(line: Int, column: Int) {
        let s = textView.string as NSString
        var idx = 0
        var current = 1
        while current < line && idx < s.length {
            idx = NSMaxRange(s.lineRange(for: NSRange(location: idx, length: 0)))
            current += 1
        }
        let lineRange = s.lineRange(for: NSRange(location: min(idx, s.length), length: 0))
        let loc = min(lineRange.location + max(0, column - 1), NSMaxRange(lineRange))
        textView.setSelectedRange(NSRange(location: loc, length: 0))
        textView.scrollRangeToVisible(lineRange)
        textView.showFindIndicator(for: lineRange.length > 0 ? lineRange : NSRange(location: loc, length: 0))
        window?.makeFirstResponder(textView)
    }

    // MARK: Highlighting

    static let rcKeywords: Set<String> = [
        "ACCELERATORS", "BITMAP", "CURSOR", "DIALOG", "DIALOGEX", "FONT", "HTML", "ICON", "MENU", "MENUEX", "MESSAGETABLE",
        "RCDATA", "STRINGTABLE", "VERSIONINFO", "TOOLBAR", "DLGINIT", "MANIFEST", "ANICURSOR", "ANIICON", "LANGUAGE", "STYLE",
        "EXSTYLE", "CAPTION", "CLASS", "CHARACTERISTICS", "VERSION", "BEGIN", "END", "POPUP", "MENUITEM", "SEPARATOR",
        "CONTROL", "LTEXT", "RTEXT", "CTEXT", "PUSHBUTTON", "DEFPUSHBUTTON", "CHECKBOX", "AUTOCHECKBOX", "RADIOBUTTON",
        "AUTORADIOBUTTON", "GROUPBOX", "EDITTEXT", "COMBOBOX", "LISTBOX", "SCROLLBAR", "STATE3", "AUTO3STATE", "PUSHBOX",
        "BLOCK", "VALUE", "FILEVERSION", "PRODUCTVERSION", "FILEFLAGSMASK", "FILEFLAGS", "FILEOS", "FILETYPE", "FILESUBTYPE",
        "NOT", "VIRTKEY", "ASCII", "NOINVERT", "ALT", "SHIFT", "CHECKED", "GRAYED", "INACTIVE", "HELP", "MENUBREAK",
        "MENUBARBREAK", "BUTTON", "EDIT", "STATIC", "BUTTON", "ICONGROUP", "CURSORGROUP",
    ]
    static let dfmKeywords: Set<String> = ["object", "inherited", "inline", "end", "item", "True", "False", "nil"]

    static let stringRE = try! NSRegularExpression(pattern: "L?\"(?:[^\"\\\\\\n]|\\\\.|\"\")*\"?", options: [])
    static let dfmStringRE = try! NSRegularExpression(pattern: "'(?:[^'\\n]|'')*'?|#\\d+", options: [])
    static let numberRE = try! NSRegularExpression(pattern: "\\b(?:0[xX][0-9A-Fa-f]+|\\d+)[LlUu]?\\b", options: [])
    static let identRE = try! NSRegularExpression(pattern: "\\b[A-Za-z_][A-Za-z0-9_]*\\b", options: [])
    static let lineCommentRE = try! NSRegularExpression(pattern: "//[^\\n]*", options: [])
    static let blockCommentRE = try! NSRegularExpression(pattern: "/\\*[\\s\\S]*?(?:\\*/|$)", options: [])
    static let directiveRE = try! NSRegularExpression(pattern: "^[ \\t]*#[A-Za-z]+[^\\n]*", options: [.anchorsMatchLines])
    static let xmlTagRE = try! NSRegularExpression(pattern: "</?[A-Za-z_:][^>\\s]*|/?>", options: [])
    static let xmlAttrRE = try! NSRegularExpression(pattern: "\\b[A-Za-z_:][-A-Za-z0-9_:.]*(?==)", options: [])
    static let xmlCommentRE = try! NSRegularExpression(pattern: "<!--[\\s\\S]*?(?:-->|$)", options: [])

    func highlight() {
        guard let ts = textView.textStorage else { return }
        let full = NSRange(location: 0, length: ts.length)
        let font = Prefs.editorFont
        ts.beginEditing()
        ts.setAttributes([.font: font, .foregroundColor: NSColor.textColor], range: full)
        if Prefs.syntaxHighlighting && ts.length < 400_000 {
            let s = ts.string
            let kw = NSColor.systemBlue, str = NSColor.systemRed.blended(withFraction: 0.2, of: .systemBrown) ?? .systemRed
            let num = NSColor.systemPurple, com = NSColor.systemGreen.blended(withFraction: 0.3, of: .gray) ?? .systemGreen
            let const = NSColor.systemTeal.blended(withFraction: 0.35, of: .textColor) ?? .systemTeal
            let dir = NSColor.systemOrange
            func color(_ re: NSRegularExpression, _ c: NSColor, bold: Bool = false, filter: ((String) -> Bool)? = nil) {
                re.enumerateMatches(in: s, options: [], range: full) { m, _, _ in
                    guard let r = m?.range else { return }
                    if let f = filter, !f((s as NSString).substring(with: r)) { return }
                    ts.addAttribute(.foregroundColor, value: c, range: r)
                    if bold { ts.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask), range: r) }
                }
            }
            switch syntax {
            case .rc:
                color(CodeEditor.identRE, kw, bold: true) { CodeEditor.rcKeywords.contains($0.uppercased()) && $0 == $0.uppercased() }
                color(CodeEditor.identRE, const) { $0.contains("_") && $0 == $0.uppercased() && RCConstants.value($0) != nil }
                color(CodeEditor.numberRE, num)
                color(CodeEditor.directiveRE, dir)
                color(CodeEditor.stringRE, str)
                color(CodeEditor.lineCommentRE, com)
                color(CodeEditor.blockCommentRE, com)
            case .dfm:
                color(CodeEditor.identRE, kw, bold: true) { CodeEditor.dfmKeywords.contains($0) }
                color(CodeEditor.numberRE, num)
                color(CodeEditor.dfmStringRE, str)
            case .xml:
                color(CodeEditor.xmlTagRE, kw)
                color(CodeEditor.xmlAttrRE, const)
                color(CodeEditor.stringRE, str)
                color(CodeEditor.xmlCommentRE, com)
            case .plain: break
            }
        }
        ts.endEditing()
        textView.typingAttributes = [.font: font, .foregroundColor: NSColor.textColor]
    }
}
