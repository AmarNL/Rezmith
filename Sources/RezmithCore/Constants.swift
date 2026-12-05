import Foundation

/// A style flag used to decompose numeric styles into symbolic names.
public struct StyleFlag {
    public let name: String
    public let value: UInt32
    public let mask: UInt32
    public let emitZero: Bool
    init(_ name: String, _ value: UInt32, mask: UInt32? = nil, emitZero: Bool = false) {
        self.name = name; self.value = value; self.mask = mask ?? value; self.emitZero = emitZero
    }
}

public enum StyleTables {
    public static let ws: [StyleFlag] = [
        StyleFlag("WS_POPUP", 0x8000_0000), StyleFlag("WS_CHILD", 0x4000_0000), StyleFlag("WS_MINIMIZE", 0x2000_0000),
        StyleFlag("WS_VISIBLE", 0x1000_0000), StyleFlag("WS_DISABLED", 0x0800_0000), StyleFlag("WS_CLIPSIBLINGS", 0x0400_0000),
        StyleFlag("WS_CLIPCHILDREN", 0x0200_0000), StyleFlag("WS_MAXIMIZE", 0x0100_0000), StyleFlag("WS_CAPTION", 0x00C0_0000),
        StyleFlag("WS_BORDER", 0x0080_0000), StyleFlag("WS_DLGFRAME", 0x0040_0000), StyleFlag("WS_VSCROLL", 0x0020_0000),
        StyleFlag("WS_HSCROLL", 0x0010_0000), StyleFlag("WS_SYSMENU", 0x0008_0000), StyleFlag("WS_THICKFRAME", 0x0004_0000),
    ]
    public static let wsWindow: [StyleFlag] = ws + [StyleFlag("WS_MINIMIZEBOX", 0x0002_0000), StyleFlag("WS_MAXIMIZEBOX", 0x0001_0000)]
    public static let wsControl: [StyleFlag] = ws + [StyleFlag("WS_GROUP", 0x0002_0000), StyleFlag("WS_TABSTOP", 0x0001_0000)]

    public static let ds: [StyleFlag] = [
        StyleFlag("DS_SHELLFONT", 0x48), StyleFlag("DS_ABSALIGN", 0x01), StyleFlag("DS_SYSMODAL", 0x02), StyleFlag("DS_3DLOOK", 0x04),
        StyleFlag("DS_FIXEDSYS", 0x08), StyleFlag("DS_NOFAILCREATE", 0x10), StyleFlag("DS_LOCALEDIT", 0x20),
        StyleFlag("DS_SETFONT", 0x40), StyleFlag("DS_MODALFRAME", 0x80), StyleFlag("DS_NOIDLEMSG", 0x100),
        StyleFlag("DS_SETFOREGROUND", 0x200), StyleFlag("DS_CONTROL", 0x400), StyleFlag("DS_CENTER", 0x800),
        StyleFlag("DS_CENTERMOUSE", 0x1000), StyleFlag("DS_CONTEXTHELP", 0x2000), StyleFlag("DS_USEPIXELS", 0x8000),
    ]

    public static let wsEx: [StyleFlag] = [
        StyleFlag("WS_EX_DLGMODALFRAME", 0x1), StyleFlag("WS_EX_NOPARENTNOTIFY", 0x4), StyleFlag("WS_EX_TOPMOST", 0x8),
        StyleFlag("WS_EX_ACCEPTFILES", 0x10), StyleFlag("WS_EX_TRANSPARENT", 0x20), StyleFlag("WS_EX_MDICHILD", 0x40),
        StyleFlag("WS_EX_TOOLWINDOW", 0x80), StyleFlag("WS_EX_WINDOWEDGE", 0x100), StyleFlag("WS_EX_CLIENTEDGE", 0x200),
        StyleFlag("WS_EX_CONTEXTHELP", 0x400), StyleFlag("WS_EX_RIGHT", 0x1000), StyleFlag("WS_EX_RTLREADING", 0x2000),
        StyleFlag("WS_EX_LEFTSCROLLBAR", 0x4000), StyleFlag("WS_EX_CONTROLPARENT", 0x10000), StyleFlag("WS_EX_STATICEDGE", 0x20000),
        StyleFlag("WS_EX_APPWINDOW", 0x40000), StyleFlag("WS_EX_LAYERED", 0x80000), StyleFlag("WS_EX_NOINHERITLAYOUT", 0x100000),
        StyleFlag("WS_EX_NOREDIRECTIONBITMAP", 0x200000), StyleFlag("WS_EX_LAYOUTRTL", 0x400000),
        StyleFlag("WS_EX_COMPOSITED", 0x2000000), StyleFlag("WS_EX_NOACTIVATE", 0x8000000),
    ]

    public static let button: [StyleFlag] = [
        StyleFlag("BS_PUSHBUTTON", 0, mask: 0xF, emitZero: true), StyleFlag("BS_DEFPUSHBUTTON", 1, mask: 0xF), StyleFlag("BS_CHECKBOX", 2, mask: 0xF),
        StyleFlag("BS_AUTOCHECKBOX", 3, mask: 0xF), StyleFlag("BS_RADIOBUTTON", 4, mask: 0xF), StyleFlag("BS_3STATE", 5, mask: 0xF),
        StyleFlag("BS_AUTO3STATE", 6, mask: 0xF), StyleFlag("BS_GROUPBOX", 7, mask: 0xF), StyleFlag("BS_USERBUTTON", 8, mask: 0xF),
        StyleFlag("BS_AUTORADIOBUTTON", 9, mask: 0xF), StyleFlag("BS_PUSHBOX", 0xA, mask: 0xF), StyleFlag("BS_OWNERDRAW", 0xB, mask: 0xF),
        StyleFlag("BS_SPLITBUTTON", 0xC, mask: 0xF), StyleFlag("BS_DEFSPLITBUTTON", 0xD, mask: 0xF),
        StyleFlag("BS_COMMANDLINK", 0xE, mask: 0xF), StyleFlag("BS_DEFCOMMANDLINK", 0xF, mask: 0xF),
        StyleFlag("BS_LEFTTEXT", 0x20), StyleFlag("BS_ICON", 0x40), StyleFlag("BS_BITMAP", 0x80),
        StyleFlag("BS_CENTER", 0x300, mask: 0x300), StyleFlag("BS_LEFT", 0x100, mask: 0x300), StyleFlag("BS_RIGHT", 0x200, mask: 0x300),
        StyleFlag("BS_VCENTER", 0xC00, mask: 0xC00), StyleFlag("BS_TOP", 0x400, mask: 0xC00), StyleFlag("BS_BOTTOM", 0x800, mask: 0xC00),
        StyleFlag("BS_PUSHLIKE", 0x1000), StyleFlag("BS_MULTILINE", 0x2000), StyleFlag("BS_NOTIFY", 0x4000), StyleFlag("BS_FLAT", 0x8000),
    ]
    public static let edit: [StyleFlag] = [
        StyleFlag("ES_LEFT", 0, mask: 3, emitZero: true), StyleFlag("ES_CENTER", 1, mask: 3), StyleFlag("ES_RIGHT", 2, mask: 3),
        StyleFlag("ES_MULTILINE", 4), StyleFlag("ES_UPPERCASE", 8), StyleFlag("ES_LOWERCASE", 0x10), StyleFlag("ES_PASSWORD", 0x20),
        StyleFlag("ES_AUTOVSCROLL", 0x40), StyleFlag("ES_AUTOHSCROLL", 0x80), StyleFlag("ES_NOHIDESEL", 0x100),
        StyleFlag("ES_OEMCONVERT", 0x400), StyleFlag("ES_READONLY", 0x800), StyleFlag("ES_WANTRETURN", 0x1000), StyleFlag("ES_NUMBER", 0x2000),
    ]
    public static let richEdit: [StyleFlag] = [
        StyleFlag("ES_LEFT", 0, mask: 3, emitZero: true), StyleFlag("ES_CENTER", 1, mask: 3), StyleFlag("ES_RIGHT", 2, mask: 3),
        StyleFlag("ES_MULTILINE", 4), StyleFlag("ES_NOOLEDRAGDROP", 8), StyleFlag("ES_PASSWORD", 0x20),
        StyleFlag("ES_AUTOVSCROLL", 0x40), StyleFlag("ES_AUTOHSCROLL", 0x80), StyleFlag("ES_NOHIDESEL", 0x100),
        StyleFlag("ES_READONLY", 0x800), StyleFlag("ES_WANTRETURN", 0x1000), StyleFlag("ES_DISABLENOSCROLL", 0x2000),
        StyleFlag("ES_SUNKEN", 0x4000), StyleFlag("ES_SAVESEL", 0x8000), StyleFlag("ES_SELECTIONBAR", 0x0100_0000),
    ]
    public static let staticCtl: [StyleFlag] = {
        let types = ["SS_LEFT", "SS_CENTER", "SS_RIGHT", "SS_ICON", "SS_BLACKRECT", "SS_GRAYRECT", "SS_WHITERECT", "SS_BLACKFRAME",
                     "SS_GRAYFRAME", "SS_WHITEFRAME", "SS_USERITEM", "SS_SIMPLE", "SS_LEFTNOWORDWRAP", "SS_OWNERDRAW", "SS_BITMAP",
                     "SS_ENHMETAFILE", "SS_ETCHEDHORZ", "SS_ETCHEDVERT", "SS_ETCHEDFRAME"]
        var t = types.enumerated().map { StyleFlag($0.element, UInt32($0.offset), mask: 0x1F, emitZero: $0.offset == 0) }
        t += [StyleFlag("SS_REALSIZECONTROL", 0x40), StyleFlag("SS_NOPREFIX", 0x80), StyleFlag("SS_NOTIFY", 0x100),
              StyleFlag("SS_CENTERIMAGE", 0x200), StyleFlag("SS_RIGHTJUST", 0x400), StyleFlag("SS_REALSIZEIMAGE", 0x800),
              StyleFlag("SS_SUNKEN", 0x1000), StyleFlag("SS_EDITCONTROL", 0x2000),
              StyleFlag("SS_WORDELLIPSIS", 0xC000, mask: 0xC000), StyleFlag("SS_ENDELLIPSIS", 0x4000, mask: 0xC000),
              StyleFlag("SS_PATHELLIPSIS", 0x8000, mask: 0xC000)]
        return t
    }()
    public static let listbox: [StyleFlag] = [
        StyleFlag("LBS_NOTIFY", 1), StyleFlag("LBS_SORT", 2), StyleFlag("LBS_NOREDRAW", 4), StyleFlag("LBS_MULTIPLESEL", 8),
        StyleFlag("LBS_OWNERDRAWFIXED", 0x10), StyleFlag("LBS_OWNERDRAWVARIABLE", 0x20), StyleFlag("LBS_HASSTRINGS", 0x40),
        StyleFlag("LBS_USETABSTOPS", 0x80), StyleFlag("LBS_NOINTEGRALHEIGHT", 0x100), StyleFlag("LBS_MULTICOLUMN", 0x200),
        StyleFlag("LBS_WANTKEYBOARDINPUT", 0x400), StyleFlag("LBS_EXTENDEDSEL", 0x800), StyleFlag("LBS_DISABLENOSCROLL", 0x1000),
        StyleFlag("LBS_NODATA", 0x2000), StyleFlag("LBS_NOSEL", 0x4000), StyleFlag("LBS_COMBOBOX", 0x8000),
    ]
    public static let combobox: [StyleFlag] = [
        StyleFlag("CBS_DROPDOWNLIST", 3, mask: 3), StyleFlag("CBS_SIMPLE", 1, mask: 3), StyleFlag("CBS_DROPDOWN", 2, mask: 3),
        StyleFlag("CBS_OWNERDRAWFIXED", 0x10), StyleFlag("CBS_OWNERDRAWVARIABLE", 0x20), StyleFlag("CBS_AUTOHSCROLL", 0x40),
        StyleFlag("CBS_OEMCONVERT", 0x80), StyleFlag("CBS_SORT", 0x100), StyleFlag("CBS_HASSTRINGS", 0x200),
        StyleFlag("CBS_NOINTEGRALHEIGHT", 0x400), StyleFlag("CBS_DISABLENOSCROLL", 0x800), StyleFlag("CBS_UPPERCASE", 0x2000),
        StyleFlag("CBS_LOWERCASE", 0x4000),
    ]
    public static let scrollbar: [StyleFlag] = [
        StyleFlag("SBS_SIZEGRIP", 0x10), StyleFlag("SBS_SIZEBOX", 0x8),
        StyleFlag("SBS_VERT", 1, mask: 1), StyleFlag("SBS_HORZ", 0, mask: 1, emitZero: true),
        StyleFlag("SBS_TOPALIGN", 2), StyleFlag("SBS_BOTTOMALIGN", 4),
    ]
    public static let ccs: [StyleFlag] = [
        StyleFlag("CCS_BOTTOM", 3, mask: 3), StyleFlag("CCS_TOP", 1, mask: 3), StyleFlag("CCS_NOMOVEY", 2, mask: 3),
        StyleFlag("CCS_NORESIZE", 4), StyleFlag("CCS_NOPARENTALIGN", 8), StyleFlag("CCS_ADJUSTABLE", 0x20),
        StyleFlag("CCS_NODIVIDER", 0x40), StyleFlag("CCS_VERT", 0x80),
    ]
    public static let listview: [StyleFlag] = [
        StyleFlag("LVS_ICON", 0, mask: 3, emitZero: true), StyleFlag("LVS_REPORT", 1, mask: 3), StyleFlag("LVS_SMALLICON", 2, mask: 3),
        StyleFlag("LVS_LIST", 3, mask: 3), StyleFlag("LVS_SINGLESEL", 4), StyleFlag("LVS_SHOWSELALWAYS", 8),
        StyleFlag("LVS_SORTASCENDING", 0x10), StyleFlag("LVS_SORTDESCENDING", 0x20), StyleFlag("LVS_SHAREIMAGELISTS", 0x40),
        StyleFlag("LVS_NOLABELWRAP", 0x80), StyleFlag("LVS_AUTOARRANGE", 0x100), StyleFlag("LVS_EDITLABELS", 0x200),
        StyleFlag("LVS_OWNERDRAWFIXED", 0x400), StyleFlag("LVS_ALIGNLEFT", 0x800), StyleFlag("LVS_OWNERDATA", 0x1000),
        StyleFlag("LVS_NOSCROLL", 0x2000), StyleFlag("LVS_NOCOLUMNHEADER", 0x4000), StyleFlag("LVS_NOSORTHEADER", 0x8000),
    ]
    public static let treeview: [StyleFlag] = [
        StyleFlag("TVS_HASBUTTONS", 1), StyleFlag("TVS_HASLINES", 2), StyleFlag("TVS_LINESATROOT", 4), StyleFlag("TVS_EDITLABELS", 8),
        StyleFlag("TVS_DISABLEDRAGDROP", 0x10), StyleFlag("TVS_SHOWSELALWAYS", 0x20), StyleFlag("TVS_RTLREADING", 0x40),
        StyleFlag("TVS_NOTOOLTIPS", 0x80), StyleFlag("TVS_CHECKBOXES", 0x100), StyleFlag("TVS_TRACKSELECT", 0x200),
        StyleFlag("TVS_SINGLEEXPAND", 0x400), StyleFlag("TVS_INFOTIP", 0x800), StyleFlag("TVS_FULLROWSELECT", 0x1000),
        StyleFlag("TVS_NOSCROLL", 0x2000), StyleFlag("TVS_NONEVENHEIGHT", 0x4000), StyleFlag("TVS_NOHSCROLL", 0x8000),
    ]
    public static let tab: [StyleFlag] = [
        StyleFlag("TCS_SCROLLOPPOSITE", 1), StyleFlag("TCS_BOTTOM", 2), StyleFlag("TCS_MULTISELECT", 4), StyleFlag("TCS_FLATBUTTONS", 8),
        StyleFlag("TCS_FORCEICONLEFT", 0x10), StyleFlag("TCS_FORCELABELLEFT", 0x20), StyleFlag("TCS_HOTTRACK", 0x40),
        StyleFlag("TCS_VERTICAL", 0x80), StyleFlag("TCS_BUTTONS", 0x100), StyleFlag("TCS_MULTILINE", 0x200),
        StyleFlag("TCS_FIXEDWIDTH", 0x400), StyleFlag("TCS_RAGGEDRIGHT", 0x800), StyleFlag("TCS_FOCUSONBUTTONDOWN", 0x1000),
        StyleFlag("TCS_OWNERDRAWFIXED", 0x2000), StyleFlag("TCS_TOOLTIPS", 0x4000), StyleFlag("TCS_FOCUSNEVER", 0x8000),
    ]
    public static let progress: [StyleFlag] = [StyleFlag("PBS_SMOOTH", 1), StyleFlag("PBS_VERTICAL", 4), StyleFlag("PBS_MARQUEE", 8), StyleFlag("PBS_SMOOTHREVERSE", 0x10)]
    public static let trackbar: [StyleFlag] = [
        StyleFlag("TBS_AUTOTICKS", 1), StyleFlag("TBS_VERT", 2), StyleFlag("TBS_TOP", 4), StyleFlag("TBS_BOTH", 8), StyleFlag("TBS_NOTICKS", 0x10),
        StyleFlag("TBS_ENABLESELRANGE", 0x20), StyleFlag("TBS_FIXEDLENGTH", 0x40), StyleFlag("TBS_NOTHUMB", 0x80), StyleFlag("TBS_TOOLTIPS", 0x100),
        StyleFlag("TBS_REVERSED", 0x200), StyleFlag("TBS_DOWNISLEFT", 0x400), StyleFlag("TBS_NOTIFYBEFOREMOVE", 0x800),
        StyleFlag("TBS_TRANSPARENTBKGND", 0x1000),
    ]
    public static let updown: [StyleFlag] = [
        StyleFlag("UDS_WRAP", 1), StyleFlag("UDS_SETBUDDYINT", 2), StyleFlag("UDS_ALIGNRIGHT", 4), StyleFlag("UDS_ALIGNLEFT", 8),
        StyleFlag("UDS_AUTOBUDDY", 0x10), StyleFlag("UDS_ARROWKEYS", 0x20), StyleFlag("UDS_HORZ", 0x40), StyleFlag("UDS_NOTHOUSANDS", 0x80),
        StyleFlag("UDS_HOTTRACK", 0x100),
    ]
    public static let animate: [StyleFlag] = [StyleFlag("ACS_CENTER", 1), StyleFlag("ACS_TRANSPARENT", 2), StyleFlag("ACS_AUTOPLAY", 4), StyleFlag("ACS_TIMER", 8)]
    public static let datetime: [StyleFlag] = [
        StyleFlag("DTS_TIMEFORMAT", 9, mask: 0xD), StyleFlag("DTS_SHORTDATECENTURYFORMAT", 0xC, mask: 0xC), StyleFlag("DTS_LONGDATEFORMAT", 4, mask: 0xC),
        StyleFlag("DTS_UPDOWN", 1), StyleFlag("DTS_SHOWNONE", 2), StyleFlag("DTS_APPCANPARSE", 0x10), StyleFlag("DTS_RIGHTALIGN", 0x20),
    ]
    public static let monthcal: [StyleFlag] = [
        StyleFlag("MCS_DAYSTATE", 1), StyleFlag("MCS_MULTISELECT", 2), StyleFlag("MCS_WEEKNUMBERS", 4), StyleFlag("MCS_NOTODAYCIRCLE", 8),
        StyleFlag("MCS_NOTODAY", 0x10), StyleFlag("MCS_NOTRAILINGDATES", 0x40), StyleFlag("MCS_SHORTDAYSOFWEEK", 0x80),
        StyleFlag("MCS_NOSELCHANGEONNAV", 0x100),
    ]
    public static let header: [StyleFlag] = [
        StyleFlag("HDS_BUTTONS", 2), StyleFlag("HDS_HOTTRACK", 4), StyleFlag("HDS_HIDDEN", 8), StyleFlag("HDS_DRAGDROP", 0x40),
        StyleFlag("HDS_FULLDRAG", 0x80), StyleFlag("HDS_FILTERBAR", 0x100), StyleFlag("HDS_FLAT", 0x200), StyleFlag("HDS_CHECKBOXES", 0x400),
        StyleFlag("HDS_NOSIZING", 0x800), StyleFlag("HDS_OVERFLOW", 0x1000),
    ]
    public static let statusbar: [StyleFlag] = [StyleFlag("SBARS_SIZEGRIP", 0x100), StyleFlag("SBARS_TOOLTIPS", 0x800)] + ccs
    public static let toolbar: [StyleFlag] = [
        StyleFlag("TBSTYLE_TOOLTIPS", 0x100), StyleFlag("TBSTYLE_WRAPABLE", 0x200), StyleFlag("TBSTYLE_ALTDRAG", 0x400),
        StyleFlag("TBSTYLE_FLAT", 0x800), StyleFlag("TBSTYLE_LIST", 0x1000), StyleFlag("TBSTYLE_CUSTOMERASE", 0x2000),
        StyleFlag("TBSTYLE_REGISTERDROP", 0x4000), StyleFlag("TBSTYLE_TRANSPARENT", 0x8000),
    ] + ccs
    public static let syslink: [StyleFlag] = [
        StyleFlag("LWS_TRANSPARENT", 1), StyleFlag("LWS_IGNORERETURN", 2), StyleFlag("LWS_NOPREFIX", 4),
        StyleFlag("LWS_USEVISUALSTYLE", 8), StyleFlag("LWS_USECUSTOMTEXT", 0x10), StyleFlag("LWS_RIGHT", 0x20),
    ]
    public static let rebar: [StyleFlag] = [
        StyleFlag("RBS_TOOLTIPS", 0x100), StyleFlag("RBS_VARHEIGHT", 0x200), StyleFlag("RBS_BANDBORDERS", 0x400),
        StyleFlag("RBS_FIXEDORDER", 0x800), StyleFlag("RBS_REGISTERDROP", 0x1000), StyleFlag("RBS_AUTOSIZE", 0x2000),
        StyleFlag("RBS_VERTICALGRIPPER", 0x4000), StyleFlag("RBS_DBLCLKTOGGLE", 0x8000),
    ] + ccs

    public static func table(forClass cls: String) -> [StyleFlag] {
        switch cls.uppercased() {
        case "BUTTON": return button
        case "EDIT": return edit
        case "STATIC": return staticCtl
        case "LISTBOX": return listbox
        case "COMBOBOX", "COMBOBOXEX32": return combobox
        case "SCROLLBAR": return scrollbar
        case "RICHEDIT", "RICHEDIT20A", "RICHEDIT20W", "RICHEDIT50W", "RICHEDIT60W": return richEdit
        case "SYSLISTVIEW32": return listview
        case "SYSTREEVIEW32": return treeview
        case "SYSTABCONTROL32": return tab
        case "MSCTLS_PROGRESS32": return progress
        case "MSCTLS_TRACKBAR32": return trackbar
        case "MSCTLS_UPDOWN32": return updown
        case "SYSANIMATE32": return animate
        case "SYSDATETIMEPICK32": return datetime
        case "SYSMONTHCAL32": return monthcal
        case "SYSHEADER32": return header
        case "MSCTLS_STATUSBAR32": return statusbar
        case "TOOLBARWINDOW32": return toolbar
        case "SYSLINK": return syslink
        case "REBARWINDOW32": return rebar
        default: return []
        }
    }

    /// Decomposes `style` using the given tables. Returns the list of names (plus a hex remainder if needed).
    public static func decompose(_ style: UInt32, tables: [[StyleFlag]]) -> [String] {
        var rem = style
        var names: [String] = []
        for table in tables {
            var usedMasks: UInt32 = 0
            for f in table {
                if f.mask != f.value || f.value == 0 {
                    // enumerated field
                    if usedMasks & f.mask != 0 { continue }
                    if (style & f.mask) == f.value {
                        if f.value != 0 || f.emitZero { names.append(f.name) }
                        rem &= ~f.mask
                        usedMasks |= f.mask
                    }
                } else if (rem & f.value) == f.value {
                    names.append(f.name); rem &= ~f.value
                }
            }
        }
        if rem != 0 { names.append(hex(rem, digits: 8)) }
        return names
    }
}

/// Symbolic constants known to the resource compiler.
public enum RCConstants {
    static let table: [String: Int64] = {
        var t: [String: Int64] = [:]
        func add(_ flags: [StyleFlag]) { for f in flags where t[f.name] == nil { t[f.name] = Int64(f.value) } }
        add(StyleTables.wsWindow); add(StyleTables.wsControl); add(StyleTables.ds); add(StyleTables.wsEx)
        add(StyleTables.button); add(StyleTables.edit); add(StyleTables.richEdit); add(StyleTables.staticCtl)
        add(StyleTables.listbox); add(StyleTables.combobox); add(StyleTables.scrollbar); add(StyleTables.ccs)
        add(StyleTables.listview); add(StyleTables.treeview); add(StyleTables.tab); add(StyleTables.progress)
        add(StyleTables.trackbar); add(StyleTables.updown); add(StyleTables.animate); add(StyleTables.datetime)
        add(StyleTables.monthcal); add(StyleTables.header); add(StyleTables.statusbar); add(StyleTables.toolbar)
        add(StyleTables.syslink); add(StyleTables.rebar)
        let extra: [(String, Int64)] = [
            ("WS_OVERLAPPED", 0), ("WS_TILED", 0), ("WS_ICONIC", 0x2000_0000), ("WS_SIZEBOX", 0x40000),
            ("WS_OVERLAPPEDWINDOW", 0xCF0000), ("WS_TILEDWINDOW", 0xCF0000), ("WS_POPUPWINDOW", 0x8088_0000), ("WS_CHILDWINDOW", 0x4000_0000),
            ("WS_EX_LEFT", 0), ("WS_EX_LTRREADING", 0), ("WS_EX_RIGHTSCROLLBAR", 0), ("WS_EX_OVERLAPPEDWINDOW", 0x300),
            ("WS_EX_PALETTEWINDOW", 0x188), ("BS_TEXT", 0), ("BS_RIGHTBUTTON", 0x20), ("ES_DISABLENOSCROLL", 0x2000),
            ("SBS_LEFTALIGN", 2), ("SBS_RIGHTALIGN", 4), ("SBS_SIZEBOXTOPLEFTALIGN", 2), ("SBS_SIZEBOXBOTTOMRIGHTALIGN", 4),
            ("LBS_STANDARD", 0xA00003), ("LVS_ALIGNTOP", 0), ("LVS_TYPEMASK", 3), ("TCS_TABS", 0), ("TCS_SINGLELINE", 0),
            ("TCS_RIGHTJUSTIFY", 0), ("TCS_RIGHT", 2), ("TBS_HORZ", 0), ("TBS_BOTTOM", 0), ("TBS_LEFT", 4), ("TBS_RIGHT", 0),
            ("DTS_SHORTDATEFORMAT", 0), ("HDS_HORZ", 0), ("SS_TYPEMASK", 0x1F), ("SS_ELLIPSISMASK", 0xC000), ("DS_MODALFRAME", 0x80),
            // menus
            ("MF_INSERT", 0), ("MF_CHANGE", 0x80), ("MF_APPEND", 0x100), ("MF_DELETE", 0x200), ("MF_REMOVE", 0x1000),
            ("MF_BYCOMMAND", 0), ("MF_BYPOSITION", 0x400), ("MF_SEPARATOR", 0x800), ("MF_ENABLED", 0), ("MF_GRAYED", 1),
            ("MF_DISABLED", 2), ("MF_UNCHECKED", 0), ("MF_CHECKED", 8), ("MF_USECHECKBITMAPS", 0x200), ("MF_STRING", 0),
            ("MF_BITMAP", 4), ("MF_OWNERDRAW", 0x100), ("MF_POPUP", 0x10), ("MF_MENUBARBREAK", 0x20), ("MF_MENUBREAK", 0x40),
            ("MF_UNHILITE", 0), ("MF_HILITE", 0x80), ("MF_DEFAULT", 0x1000), ("MF_SYSMENU", 0x2000), ("MF_HELP", 0x4000),
            ("MF_RIGHTJUSTIFY", 0x4000), ("MF_MOUSESELECT", 0x8000), ("MF_END", 0x80),
            ("MFT_STRING", 0), ("MFT_BITMAP", 4), ("MFT_MENUBARBREAK", 0x20), ("MFT_MENUBREAK", 0x40), ("MFT_OWNERDRAW", 0x100),
            ("MFT_RADIOCHECK", 0x200), ("MFT_SEPARATOR", 0x800), ("MFT_RIGHTORDER", 0x2000), ("MFT_RIGHTJUSTIFY", 0x4000),
            ("MFS_GRAYED", 3), ("MFS_DISABLED", 3), ("MFS_CHECKED", 8), ("MFS_HILITE", 0x80), ("MFS_ENABLED", 0),
            ("MFS_UNCHECKED", 0), ("MFS_UNHILITE", 0), ("MFS_DEFAULT", 0x1000),
            // version info
            ("VS_VERSION_INFO", 1), ("VS_USER_DEFINED", 100), ("VS_FFI_SIGNATURE", 0xFEEF04BD), ("VS_FFI_STRUCVERSION", 0x10000),
            ("VS_FFI_FILEFLAGSMASK", 0x3F), ("VS_FF_DEBUG", 1), ("VS_FF_PRERELEASE", 2), ("VS_FF_PATCHED", 4),
            ("VS_FF_PRIVATEBUILD", 8), ("VS_FF_INFOINFERRED", 0x10), ("VS_FF_SPECIALBUILD", 0x20),
            ("VOS_UNKNOWN", 0), ("VOS_DOS", 0x10000), ("VOS_OS216", 0x20000), ("VOS_OS232", 0x30000), ("VOS_NT", 0x40000),
            ("VOS_WINCE", 0x50000), ("VOS__BASE", 0), ("VOS__WINDOWS16", 1), ("VOS__PM16", 2), ("VOS__PM32", 3), ("VOS__WINDOWS32", 4),
            ("VOS_DOS_WINDOWS16", 0x10001), ("VOS_DOS_WINDOWS32", 0x10004), ("VOS_OS216_PM16", 0x20002), ("VOS_OS232_PM32", 0x30003),
            ("VOS_NT_WINDOWS32", 0x40004),
            ("VFT_UNKNOWN", 0), ("VFT_APP", 1), ("VFT_DLL", 2), ("VFT_DRV", 3), ("VFT_FONT", 4), ("VFT_VXD", 5), ("VFT_STATIC_LIB", 7),
            ("VFT2_UNKNOWN", 0), ("VFT2_DRV_PRINTER", 1), ("VFT2_DRV_KEYBOARD", 2), ("VFT2_DRV_LANGUAGE", 3), ("VFT2_DRV_DISPLAY", 4),
            ("VFT2_DRV_MOUSE", 5), ("VFT2_DRV_NETWORK", 6), ("VFT2_DRV_SYSTEM", 7), ("VFT2_DRV_INSTALLABLE", 8), ("VFT2_DRV_SOUND", 9),
            ("VFT2_DRV_COMM", 10), ("VFT2_DRV_INPUTMETHOD", 11), ("VFT2_DRV_VERSIONED_PRINTER", 12),
            ("VFT2_FONT_RASTER", 1), ("VFT2_FONT_VECTOR", 2), ("VFT2_FONT_TRUETYPE", 3),
            // dialog ids
            ("IDOK", 1), ("IDCANCEL", 2), ("IDABORT", 3), ("IDRETRY", 4), ("IDIGNORE", 5), ("IDYES", 6), ("IDNO", 7),
            ("IDCLOSE", 8), ("IDHELP", 9), ("IDTRYAGAIN", 10), ("IDCONTINUE", 11), ("IDC_STATIC", -1),
            // accelerators / misc
            ("ASCII", 0), ("VIRTKEY", 1), ("NOINVERT", 2), ("SHIFT", 4), ("CONTROL", 8), ("ALT", 0x10),
            ("TRUE", 1), ("FALSE", 0), ("NULL", 0), ("RC_INVOKED", 1),
            ("FW_DONTCARE", 0), ("FW_THIN", 100), ("FW_EXTRALIGHT", 200), ("FW_LIGHT", 300), ("FW_NORMAL", 400), ("FW_REGULAR", 400),
            ("FW_MEDIUM", 500), ("FW_SEMIBOLD", 600), ("FW_DEMIBOLD", 600), ("FW_BOLD", 700), ("FW_EXTRABOLD", 800), ("FW_HEAVY", 900),
            ("ANSI_CHARSET", 0), ("DEFAULT_CHARSET", 1), ("SYMBOL_CHARSET", 2), ("SHIFTJIS_CHARSET", 128), ("HANGUL_CHARSET", 129),
            ("GB2312_CHARSET", 134), ("CHINESEBIG5_CHARSET", 136), ("OEM_CHARSET", 255), ("GREEK_CHARSET", 161), ("TURKISH_CHARSET", 162),
            ("HEBREW_CHARSET", 177), ("ARABIC_CHARSET", 178), ("BALTIC_CHARSET", 186), ("RUSSIAN_CHARSET", 204), ("THAI_CHARSET", 222),
            ("EASTEUROPE_CHARSET", 238),
            ("RT_CURSOR", 1), ("RT_BITMAP", 2), ("RT_ICON", 3), ("RT_MENU", 4), ("RT_DIALOG", 5), ("RT_STRING", 6), ("RT_FONTDIR", 7),
            ("RT_FONT", 8), ("RT_ACCELERATOR", 9), ("RT_RCDATA", 10), ("RT_MESSAGETABLE", 11), ("RT_GROUP_CURSOR", 12),
            ("RT_GROUP_ICON", 14), ("RT_VERSION", 16), ("RT_DLGINCLUDE", 17), ("RT_PLUGPLAY", 19), ("RT_VXD", 20),
            ("RT_ANICURSOR", 21), ("RT_ANIICON", 22), ("RT_HTML", 23), ("RT_MANIFEST", 24), ("RT_DLGINIT", 240), ("RT_TOOLBAR", 241),
            ("CREATEPROCESS_MANIFEST_RESOURCE_ID", 1), ("ISOLATIONAWARE_MANIFEST_RESOURCE_ID", 2),
            ("ISOLATIONAWARE_NOSTATICIMPORT_MANIFEST_RESOURCE_ID", 3),
            ("SUBLANG_NEUTRAL", 0), ("SUBLANG_DEFAULT", 1), ("SUBLANG_SYS_DEFAULT", 2), ("SUBLANG_CUSTOM_DEFAULT", 3),
            ("SUBLANG_CUSTOM_UNSPECIFIED", 4), ("SUBLANG_UI_CUSTOM_DEFAULT", 5),
        ]
        for (k, v) in extra where t[k] == nil { t[k] = v }
        for (k, v) in VirtualKeys.list { t[k] = Int64(v) }
        for (k, v) in Languages.primary where t["LANG_" + k] == nil { t["LANG_" + k] = Int64(v) }
        for s in Languages.sub where t[s.name] == nil { t[s.name] = Int64(s.sub) }
        return t
    }()

    public static func value(_ name: String) -> Int64? { table[name] ?? table[name.uppercased()] }
    public static var allNames: [String] { Array(table.keys) }
}

public enum VirtualKeys {
    public static let list: [(String, Int)] = {
        var l: [(String, Int)] = [
            ("VK_LBUTTON", 1), ("VK_RBUTTON", 2), ("VK_CANCEL", 3), ("VK_MBUTTON", 4), ("VK_XBUTTON1", 5), ("VK_XBUTTON2", 6),
            ("VK_BACK", 8), ("VK_TAB", 9), ("VK_CLEAR", 0xC), ("VK_RETURN", 0xD), ("VK_SHIFT", 0x10), ("VK_CONTROL", 0x11),
            ("VK_MENU", 0x12), ("VK_PAUSE", 0x13), ("VK_CAPITAL", 0x14), ("VK_KANA", 0x15), ("VK_HANGUL", 0x15), ("VK_JUNJA", 0x17),
            ("VK_FINAL", 0x18), ("VK_HANJA", 0x19), ("VK_KANJI", 0x19), ("VK_ESCAPE", 0x1B), ("VK_CONVERT", 0x1C),
            ("VK_NONCONVERT", 0x1D), ("VK_ACCEPT", 0x1E), ("VK_MODECHANGE", 0x1F), ("VK_SPACE", 0x20), ("VK_PRIOR", 0x21),
            ("VK_NEXT", 0x22), ("VK_END", 0x23), ("VK_HOME", 0x24), ("VK_LEFT", 0x25), ("VK_UP", 0x26), ("VK_RIGHT", 0x27),
            ("VK_DOWN", 0x28), ("VK_SELECT", 0x29), ("VK_PRINT", 0x2A), ("VK_EXECUTE", 0x2B), ("VK_SNAPSHOT", 0x2C),
            ("VK_INSERT", 0x2D), ("VK_DELETE", 0x2E), ("VK_HELP", 0x2F), ("VK_LWIN", 0x5B), ("VK_RWIN", 0x5C), ("VK_APPS", 0x5D),
            ("VK_SLEEP", 0x5F), ("VK_MULTIPLY", 0x6A), ("VK_ADD", 0x6B), ("VK_SEPARATOR", 0x6C), ("VK_SUBTRACT", 0x6D),
            ("VK_DECIMAL", 0x6E), ("VK_DIVIDE", 0x6F), ("VK_NUMLOCK", 0x90), ("VK_SCROLL", 0x91), ("VK_LSHIFT", 0xA0),
            ("VK_RSHIFT", 0xA1), ("VK_LCONTROL", 0xA2), ("VK_RCONTROL", 0xA3), ("VK_LMENU", 0xA4), ("VK_RMENU", 0xA5),
            ("VK_BROWSER_BACK", 0xA6), ("VK_BROWSER_FORWARD", 0xA7), ("VK_BROWSER_REFRESH", 0xA8), ("VK_BROWSER_STOP", 0xA9),
            ("VK_BROWSER_SEARCH", 0xAA), ("VK_BROWSER_FAVORITES", 0xAB), ("VK_BROWSER_HOME", 0xAC), ("VK_VOLUME_MUTE", 0xAD),
            ("VK_VOLUME_DOWN", 0xAE), ("VK_VOLUME_UP", 0xAF), ("VK_MEDIA_NEXT_TRACK", 0xB0), ("VK_MEDIA_PREV_TRACK", 0xB1),
            ("VK_MEDIA_STOP", 0xB2), ("VK_MEDIA_PLAY_PAUSE", 0xB3), ("VK_LAUNCH_MAIL", 0xB4), ("VK_LAUNCH_MEDIA_SELECT", 0xB5),
            ("VK_LAUNCH_APP1", 0xB6), ("VK_LAUNCH_APP2", 0xB7), ("VK_OEM_1", 0xBA), ("VK_OEM_PLUS", 0xBB), ("VK_OEM_COMMA", 0xBC),
            ("VK_OEM_MINUS", 0xBD), ("VK_OEM_PERIOD", 0xBE), ("VK_OEM_2", 0xBF), ("VK_OEM_3", 0xC0), ("VK_OEM_4", 0xDB),
            ("VK_OEM_5", 0xDC), ("VK_OEM_6", 0xDD), ("VK_OEM_7", 0xDE), ("VK_OEM_8", 0xDF), ("VK_OEM_102", 0xE2),
            ("VK_PROCESSKEY", 0xE5), ("VK_PACKET", 0xE7), ("VK_ATTN", 0xF6), ("VK_CRSEL", 0xF7), ("VK_EXSEL", 0xF8),
            ("VK_EREOF", 0xF9), ("VK_PLAY", 0xFA), ("VK_ZOOM", 0xFB), ("VK_NONAME", 0xFC), ("VK_PA1", 0xFD), ("VK_OEM_CLEAR", 0xFE),
        ]
        for i in 0...9 { l.append(("VK_\(i)", 0x30 + i)) }
        for c in UnicodeScalar("A").value...UnicodeScalar("Z").value { l.append(("VK_" + String(UnicodeScalar(c)!), Int(c))) }
        for i in 0...9 { l.append(("VK_NUMPAD\(i)", 0x60 + i)) }
        for i in 1...24 { l.append(("VK_F\(i)", 0x6F + i)) }
        return l
    }()

    static let byValue: [Int: String] = {
        var d: [Int: String] = [:]
        for (k, v) in list where d[v] == nil { d[v] = k }
        return d
    }()

    public static func name(_ v: Int) -> String? { byValue[v] }

    /// Short human readable name for menu captions / designer.
    public static func displayName(_ v: Int) -> String {
        switch v {
        case 0x30...0x39, 0x41...0x5A: return String(UnicodeScalar(UInt8(v)))
        case 0x70...0x87: return "F\(v - 0x6F)"
        case 0x09: return "Tab"
        case 0x1B: return "Esc"
        case 0x2E: return "Del"
        case 0x2D: return "Ins"
        case 0x0D: return "Enter"
        case 0x08: return "BkSp"
        case 0x20: return "Space"
        case 0x21: return "PgUp"
        case 0x22: return "PgDn"
        case 0x23: return "End"
        case 0x24: return "Home"
        case 0x25: return "Left"
        case 0x26: return "Up"
        case 0x27: return "Right"
        case 0x28: return "Down"
        case 0x6B: return "Num +"
        case 0x6D: return "Num -"
        case 0x6A: return "Num *"
        case 0x6F: return "Num /"
        case 0xBB: return "="
        case 0xBD: return "-"
        case 0xBC: return ","
        case 0xBE: return "."
        case 0xBA: return ";"
        case 0xBF: return "/"
        case 0xC0: return "`"
        case 0xDB: return "["
        case 0xDC: return "\\"
        case 0xDD: return "]"
        case 0xDE: return "'"
        default: return name(v).map { String($0.dropFirst(3)) } ?? "0x" + String(v, radix: 16)
        }
    }
}

public struct SubLang { let primary: Int; let sub: Int; let name: String }

public enum Languages {
    static let primary: [(String, Int)] = [
        ("NEUTRAL", 0x00), ("INVARIANT", 0x7F), ("AFRIKAANS", 0x36), ("ALBANIAN", 0x1C), ("ALSATIAN", 0x84), ("AMHARIC", 0x5E),
        ("ARABIC", 0x01), ("ARMENIAN", 0x2B), ("ASSAMESE", 0x4D), ("AZERI", 0x2C), ("AZERBAIJANI", 0x2C), ("BENGALI", 0x45),
        ("BANGLA", 0x45), ("BASHKIR", 0x6D), ("BASQUE", 0x2D), ("BELARUSIAN", 0x23), ("BRETON", 0x7E), ("CROATIAN", 0x1A),
        ("BOSNIAN", 0x1A), ("SERBIAN", 0x1A), ("BULGARIAN", 0x02), ("CATALAN", 0x03), ("VALENCIAN", 0x03), ("CENTRAL_KURDISH", 0x92),
        ("CHEROKEE", 0x5C), ("CHINESE", 0x04), ("CORSICAN", 0x83), ("CZECH", 0x05), ("DANISH", 0x06), ("DARI", 0x8C),
        ("DIVEHI", 0x65), ("DUTCH", 0x13), ("ENGLISH", 0x09), ("ESTONIAN", 0x25), ("FAEROESE", 0x38), ("FARSI", 0x29),
        ("PERSIAN", 0x29), ("FILIPINO", 0x64), ("FINNISH", 0x0B), ("FRENCH", 0x0C), ("FRISIAN", 0x62), ("FULAH", 0x67),
        ("GALICIAN", 0x56), ("GEORGIAN", 0x37), ("GERMAN", 0x07), ("GREEK", 0x08), ("GREENLANDIC", 0x6F), ("GUJARATI", 0x47),
        ("HAUSA", 0x68), ("HAWAIIAN", 0x75), ("HEBREW", 0x0D), ("HINDI", 0x39), ("HUNGARIAN", 0x0E), ("ICELANDIC", 0x0F),
        ("IGBO", 0x70), ("INDONESIAN", 0x21), ("INUKTITUT", 0x5D), ("IRISH", 0x3C), ("ITALIAN", 0x10), ("JAPANESE", 0x11),
        ("KANNADA", 0x4B), ("KASHMIRI", 0x60), ("KAZAK", 0x3F), ("KHMER", 0x53), ("KICHE", 0x86), ("KINYARWANDA", 0x87),
        ("KONKANI", 0x57), ("KOREAN", 0x12), ("KYRGYZ", 0x40), ("LAO", 0x54), ("LATVIAN", 0x26), ("LITHUANIAN", 0x27),
        ("LOWER_SORBIAN", 0x2E), ("UPPER_SORBIAN", 0x2E), ("LUXEMBOURGISH", 0x6E), ("MACEDONIAN", 0x2F), ("MALAY", 0x3E),
        ("MALAYALAM", 0x4C), ("MALTESE", 0x3A), ("MANIPURI", 0x58), ("MAORI", 0x81), ("MAPUDUNGUN", 0x7A), ("MARATHI", 0x4E),
        ("MOHAWK", 0x7C), ("MONGOLIAN", 0x50), ("NEPALI", 0x61), ("NORWEGIAN", 0x14), ("OCCITAN", 0x82), ("ORIYA", 0x48),
        ("ODIA", 0x48), ("PASHTO", 0x63), ("POLISH", 0x15), ("PORTUGUESE", 0x16), ("PULAR", 0x67), ("PUNJABI", 0x46),
        ("QUECHUA", 0x6B), ("ROMANIAN", 0x18), ("ROMANSH", 0x17), ("RUSSIAN", 0x19), ("SAKHA", 0x85), ("YAKUT", 0x85),
        ("SAMI", 0x3B), ("SANSKRIT", 0x4F), ("SCOTTISH_GAELIC", 0x91), ("SINDHI", 0x59), ("SINHALESE", 0x5B), ("SLOVAK", 0x1B),
        ("SLOVENIAN", 0x24), ("SOTHO", 0x6C), ("SPANISH", 0x0A), ("SWAHILI", 0x41), ("SWEDISH", 0x1D), ("SYRIAC", 0x5A),
        ("TAJIK", 0x28), ("TAMAZIGHT", 0x5F), ("TAMIL", 0x49), ("TATAR", 0x44), ("TELUGU", 0x4A), ("THAI", 0x1E),
        ("TIBETAN", 0x51), ("TIGRIGNA", 0x73), ("TIGRINYA", 0x73), ("TSWANA", 0x32), ("TURKISH", 0x1F), ("TURKMEN", 0x42),
        ("UIGHUR", 0x80), ("UKRAINIAN", 0x22), ("URDU", 0x20), ("UZBEK", 0x43), ("VIETNAMESE", 0x2A), ("WELSH", 0x52),
        ("WOLOF", 0x88), ("XHOSA", 0x34), ("YI", 0x78), ("YORUBA", 0x6A), ("ZULU", 0x35),
    ]

    static let sub: [SubLang] = {
        var s: [SubLang] = []
        func a(_ p: Int, _ list: [(String, Int)]) { for (n, v) in list { s.append(SubLang(primary: p, sub: v, name: "SUBLANG_" + n)) } }
        a(0x01, [("ARABIC_SAUDI_ARABIA", 1), ("ARABIC_IRAQ", 2), ("ARABIC_EGYPT", 3), ("ARABIC_LIBYA", 4), ("ARABIC_ALGERIA", 5),
                 ("ARABIC_MOROCCO", 6), ("ARABIC_TUNISIA", 7), ("ARABIC_OMAN", 8), ("ARABIC_YEMEN", 9), ("ARABIC_SYRIA", 10),
                 ("ARABIC_JORDAN", 11), ("ARABIC_LEBANON", 12), ("ARABIC_KUWAIT", 13), ("ARABIC_UAE", 14), ("ARABIC_BAHRAIN", 15),
                 ("ARABIC_QATAR", 16)])
        a(0x04, [("CHINESE_TRADITIONAL", 1), ("CHINESE_SIMPLIFIED", 2), ("CHINESE_HONGKONG", 3), ("CHINESE_SINGAPORE", 4), ("CHINESE_MACAU", 5)])
        a(0x13, [("DUTCH", 1), ("DUTCH_BELGIAN", 2)])
        a(0x09, [("ENGLISH_US", 1), ("ENGLISH_UK", 2), ("ENGLISH_AUS", 3), ("ENGLISH_CAN", 4), ("ENGLISH_NZ", 5), ("ENGLISH_EIRE", 6),
                 ("ENGLISH_SOUTH_AFRICA", 7), ("ENGLISH_JAMAICA", 8), ("ENGLISH_CARIBBEAN", 9), ("ENGLISH_BELIZE", 10),
                 ("ENGLISH_TRINIDAD", 11), ("ENGLISH_ZIMBABWE", 12), ("ENGLISH_PHILIPPINES", 13), ("ENGLISH_INDIA", 16),
                 ("ENGLISH_MALAYSIA", 17), ("ENGLISH_SINGAPORE", 18)])
        a(0x0C, [("FRENCH", 1), ("FRENCH_BELGIAN", 2), ("FRENCH_CANADIAN", 3), ("FRENCH_SWISS", 4), ("FRENCH_LUXEMBOURG", 5), ("FRENCH_MONACO", 6)])
        a(0x07, [("GERMAN", 1), ("GERMAN_SWISS", 2), ("GERMAN_AUSTRIAN", 3), ("GERMAN_LUXEMBOURG", 4), ("GERMAN_LIECHTENSTEIN", 5)])
        a(0x10, [("ITALIAN", 1), ("ITALIAN_SWISS", 2)])
        a(0x12, [("KOREAN", 1)])
        a(0x14, [("NORWEGIAN_BOKMAL", 1), ("NORWEGIAN_NYNORSK", 2)])
        a(0x16, [("PORTUGUESE_BRAZILIAN", 1), ("PORTUGUESE", 2)])
        a(0x0A, [("SPANISH", 1), ("SPANISH_MEXICAN", 2), ("SPANISH_MODERN", 3), ("SPANISH_GUATEMALA", 4), ("SPANISH_COSTA_RICA", 5),
                 ("SPANISH_PANAMA", 6), ("SPANISH_DOMINICAN_REPUBLIC", 7), ("SPANISH_VENEZUELA", 8), ("SPANISH_COLOMBIA", 9),
                 ("SPANISH_PERU", 10), ("SPANISH_ARGENTINA", 11), ("SPANISH_ECUADOR", 12), ("SPANISH_CHILE", 13), ("SPANISH_URUGUAY", 14),
                 ("SPANISH_PARAGUAY", 15), ("SPANISH_BOLIVIA", 16), ("SPANISH_EL_SALVADOR", 17), ("SPANISH_HONDURAS", 18),
                 ("SPANISH_NICARAGUA", 19), ("SPANISH_PUERTO_RICO", 20), ("SPANISH_US", 21)])
        a(0x1D, [("SWEDISH", 1), ("SWEDISH_FINLAND", 2)])
        a(0x1A, [("CROATIAN_CROATIA", 1), ("SERBIAN_LATIN", 2), ("SERBIAN_CYRILLIC", 3), ("CROATIAN_BOSNIA_HERZEGOVINA_LATIN", 4),
                 ("BOSNIAN_BOSNIA_HERZEGOVINA_LATIN", 5), ("SERBIAN_BOSNIA_HERZEGOVINA_LATIN", 6),
                 ("SERBIAN_BOSNIA_HERZEGOVINA_CYRILLIC", 7), ("BOSNIAN_BOSNIA_HERZEGOVINA_CYRILLIC", 8)])
        a(0x2C, [("AZERI_LATIN", 1), ("AZERI_CYRILLIC", 2)])
        a(0x43, [("UZBEK_LATIN", 1), ("UZBEK_CYRILLIC", 2)])
        a(0x3E, [("MALAY_MALAYSIA", 1), ("MALAY_BRUNEI_DARUSSALAM", 2)])
        a(0x20, [("URDU_PAKISTAN", 1), ("URDU_INDIA", 2)])
        a(0x27, [("LITHUANIAN", 1)])
        a(0x29, [("PERSIAN_IRAN", 1)])
        let simple: [(Int, String)] = [
            (0x36, "AFRIKAANS_SOUTH_AFRICA"), (0x1C, "ALBANIAN_ALBANIA"), (0x2B, "ARMENIAN_ARMENIA"), (0x2D, "BASQUE_BASQUE"),
            (0x23, "BELARUSIAN_BELARUS"), (0x02, "BULGARIAN_BULGARIA"), (0x03, "CATALAN_CATALAN"), (0x05, "CZECH_CZECH_REPUBLIC"),
            (0x06, "DANISH_DENMARK"), (0x25, "ESTONIAN_ESTONIA"), (0x38, "FAEROESE_FAROE_ISLANDS"), (0x0B, "FINNISH_FINLAND"),
            (0x37, "GEORGIAN_GEORGIA"), (0x08, "GREEK_GREECE"), (0x0D, "HEBREW_ISRAEL"), (0x39, "HINDI_INDIA"),
            (0x0E, "HUNGARIAN_HUNGARY"), (0x0F, "ICELANDIC_ICELAND"), (0x21, "INDONESIAN_INDONESIA"), (0x11, "JAPANESE_JAPAN"),
            (0x3F, "KAZAK_KAZAKHSTAN"), (0x26, "LATVIAN_LATVIA"), (0x2F, "MACEDONIAN_MACEDONIA"), (0x15, "POLISH_POLAND"),
            (0x18, "ROMANIAN_ROMANIA"), (0x19, "RUSSIAN_RUSSIA"), (0x1B, "SLOVAK_SLOVAKIA"), (0x24, "SLOVENIAN_SLOVENIA"),
            (0x1E, "THAI_THAILAND"), (0x1F, "TURKISH_TURKEY"), (0x22, "UKRAINIAN_UKRAINE"), (0x2A, "VIETNAMESE_VIETNAM"),
            (0x49, "TAMIL_INDIA"), (0x4A, "TELUGU_INDIA"), (0x4B, "KANNADA_INDIA"), (0x4C, "MALAYALAM_INDIA"), (0x4E, "MARATHI_INDIA"),
            (0x47, "GUJARATI_INDIA"), (0x45, "BENGALI_INDIA"), (0x46, "PUNJABI_INDIA"), (0x56, "GALICIAN_GALICIAN"),
            (0x41, "SWAHILI_KENYA"), (0x52, "WELSH_UNITED_KINGDOM"), (0x3A, "MALTESE_MALTA"), (0x3C, "IRISH_IRELAND"),
            (0x50, "MONGOLIAN_CYRILLIC_MONGOLIA"), (0x53, "KHMER_CAMBODIA"), (0x54, "LAO_LAO"), (0x5B, "SINHALESE_SRI_LANKA"),
            (0x40, "KYRGYZ_KYRGYZSTAN"), (0x44, "TATAR_RUSSIA"), (0x42, "TURKMEN_TURKMENISTAN"), (0x28, "TAJIK_TAJIKISTAN"),
            (0x6E, "LUXEMBOURGISH_LUXEMBOURG"), (0x17, "ROMANSH_SWITZERLAND"), (0x34, "XHOSA_SOUTH_AFRICA"), (0x35, "ZULU_SOUTH_AFRICA"),
        ]
        for (p, n) in simple { s.append(SubLang(primary: p, sub: 1, name: "SUBLANG_" + n)) }
        return s
    }()

    static let primaryByValue: [Int: String] = {
        var d: [Int: String] = [:]
        for (k, v) in primary where d[v] == nil { d[v] = "LANG_" + k }
        return d
    }()

    /// "LANG_ENGLISH, SUBLANG_ENGLISH_US" style text for a language id.
    public static func rcText(_ lang: UInt16) -> String {
        let p = Int(lang & 0x3FF), s = Int(lang >> 10)
        let pn = primaryByValue[p] ?? hex(UInt32(p))
        let sn: String
        if let m = sub.first(where: { $0.primary == p && $0.sub == s }) { sn = m.name }
        else {
            switch s {
            case 0: sn = "SUBLANG_NEUTRAL"
            case 1: sn = "SUBLANG_DEFAULT"
            case 2: sn = "SUBLANG_SYS_DEFAULT"
            default: sn = hex(UInt32(s))
            }
        }
        return "\(pn), \(sn)"
    }

    /// Human readable language name.
    public static func displayName(_ lang: UInt16) -> String {
        switch lang {
        case 0: return "Language Neutral"
        case 0x400: return "Process Default Language"
        case 0x800: return "System Default Language"
        case 0x7F: return "Invariant Language"
        default: break
        }
        let id = Locale.identifier(fromWindowsLocaleCode: Int(lang)) ?? ""
        if !id.isEmpty, let n = Locale(identifier: "en_US").localizedString(forIdentifier: id) { return n }
        if let p = primaryByValue[Int(lang & 0x3FF)] {
            return String(p.dropFirst(5)).capitalized
        }
        return "Unknown"
    }

    /// ANSI code page for a language id.
    public static func codePage(_ lang: UInt16) -> UInt32 {
        let p = Int(lang & 0x3FF), s = Int(lang >> 10)
        switch p {
        case 0x05, 0x0E, 0x15, 0x18, 0x1B, 0x24, 0x1C: return 1250
        case 0x1A: return (s == 3 || s == 7 || s == 8) ? 1251 : 1250
        case 0x19, 0x22, 0x23, 0x02, 0x2F, 0x3F, 0x40, 0x44, 0x50, 0x28, 0x6D, 0x85: return 1251
        case 0x08: return 1253
        case 0x1F, 0x2C, 0x43: return (p == 0x2C || p == 0x43) && s == 2 ? 1251 : 1254
        case 0x0D: return 1255
        case 0x01, 0x29, 0x20, 0x63, 0x8C, 0x92, 0x80: return 1256
        case 0x25, 0x26, 0x27: return 1257
        case 0x2A: return 1258
        case 0x1E: return 874
        case 0x11: return 932
        case 0x04: return (s == 2 || s == 4) ? 936 : 950
        case 0x12: return 949
        default: return 1252
        }
    }

    /// Commonly used languages for pickers.
    public static var common: [UInt16] {
        [0, 1033, 2057, 1031, 1036, 1040, 3082, 1034, 1046, 2070, 1043, 1049, 1041, 2052, 1028, 1042, 1045, 1029, 1038,
         1053, 1030, 1044, 1035, 1032, 1055, 1037, 1025, 1054, 1058, 1048, 1051, 1060, 1050, 2074, 1026, 1061, 1062, 1063,
         1066, 1057, 1086, 1081, 1065, 1027, 1069, 1110, 1039, 3081, 4105, 1024, 2048]
    }
}

public enum RCKeywords {
    public static func resourceTypeKeyword(_ s: String) -> UInt16? {
        switch s.uppercased() {
        case "CURSOR": return RT.cursor
        case "BITMAP": return RT.bitmap
        case "ICON": return RT.icon
        case "MENU", "MENUEX": return RT.menu
        case "DIALOG", "DIALOGEX": return RT.dialog
        case "STRINGTABLE", "STRING": return RT.string
        case "FONTDIR": return RT.fontDir
        case "FONT": return RT.font
        case "ACCELERATORS", "ACCELERATOR": return RT.accelerator
        case "RCDATA": return RT.rcdata
        case "MESSAGETABLE": return RT.messageTable
        case "CURSORGROUP", "GROUP_CURSOR", "GROUPCURSOR": return RT.groupCursor
        case "ICONGROUP", "GROUP_ICON", "GROUPICON": return RT.groupIcon
        case "VERSIONINFO", "VERSION": return RT.version
        case "DLGINCLUDE": return RT.dlgInclude
        case "PLUGPLAY": return RT.plugPlay
        case "VXD": return RT.vxd
        case "ANICURSOR": return RT.aniCursor
        case "ANIICON": return RT.aniIcon
        case "HTML": return RT.html
        case "MANIFEST": return RT.manifest
        case "DLGINIT": return RT.dlgInit
        case "TOOLBAR": return RT.toolbar
        default: return nil
        }
    }
}
