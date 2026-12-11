// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 62 步：右クリックメニュー（F_MENU_RBUTTON）・カスタムメニュー1〜23・タブメニュー（カスタムメニュー24）。
///
/// 原版 CEditView::CreatePopUpMenu_R・CreatePopUpMenuSub、CViewCommander::Command_CUSTMENU と同じく、
/// 共通設定『カスタムメニュー』（第 41 步）の項目を順に並べる：
/// - 機能 0 は区切線
/// - カスタムメニュー（右クリックメニューも）の項目は、そのメニューが「サブメニューとして表示」で、親にまだ出ていなければ
///   サブメニュー。そうでなければふつうの項目（選ぶとそのメニューを出す。項目がなければ灰色）
/// - 特別機能（ウィンドウリスト・最近使ったファイル・フォルダー・カスタムメニューリスト・登録済みマクロリスト）はその場に並べる
/// - 文字は原版の GetMenuLabel（「名前(&K)」と「\t」キーの名前）。Mac では「&」を取り（Windows の画面と同じく「(K)」は残す）、
///   キーは菜单の快捷键（⌘X 等。主菜单と同じ）で出す
/// - 使える／使えない・打勾・状態で変わる名前は主菜单と同じ判定（各画面の validateMenuItem）
/// - 右クリックメニューはタイプ別設定「右クリックメニュー」でキーワードヘルプの 2 項目を先頭か末尾に足す（原版 AddKeyHelpMenu）
///
/// 出す位置はマウスの位置（原版 GetCursorPos、y − 4）。選んだ機能はキー・主菜单と同じ CommandTable で実行する。
enum CustomMenus {
    static let rbuttonCode = 31580		// F_MENU_RBUTTON
    static let firstCode = 31501		// F_CUSTMENU_1
    static let lastCode = 31524			// F_CUSTMENU_24
    static let tabMenuIndex = 24		// CUSTMENU_INDEX_FOR_TABWND
    static let copyDicInfoID = -1		// IDM_COPYDICINFO
    static let jumpDictID = -2			// IDM_JUMPDICT

    /// 特別機能（原版 F_SPECIAL_FIRST〜）
    enum Special {
        static let windowList = 29001, recentFiles = 29002, recentFolders = 29003
        static let customMenuList = 29004, userMacroList = 29005, pluginList = 29006
        static let all = windowList...pluginList
    }

    /// 機能番号 → カスタムメニューの番号（0 が右クリックメニュー）。カスタムメニューでなければ nil
    static func index(ofCode code: Int) -> Int? {
        if code == rbuttonCode { return 0 }
        if (firstCode...lastCode).contains(code) { return code - firstCode + 1 }
        return nil
    }

    static func code(ofIndex index: Int) -> Int {
        index == 0 ? rbuttonCode : firstCode + index - 1
    }

    /// 今の共通設定（作るたびに核心库から複製する。共通設定を OK したらすぐ反映）
    static func settings() -> EditorCommandSettingsEditor? {
        EditorCommandSettingsEditor()
    }

    /// 表示する名前（原版 Custmenu2Name：設定した名前か「右クリックメニュー」「メニュー1」等）
    static func displayName(_ index: Int, _ editor: EditorCommandSettingsEditor? = settings()) -> String {
        editor?.displayName(ofCustomMenu: index) ?? ""
    }

    /// 項目の数
    static func itemCount(_ index: Int, _ editor: EditorCommandSettingsEditor? = settings()) -> Int {
        editor?.codes(ofCustomMenu: index).count ?? 0
    }

    // MARK: - 作る

    /// メニューの項目に付ける情報。label は Windows のメニューの文字（「切り取り(&T)\tCtrl+X」。Windows 版との比較に使う）
    final class Info: NSObject {
        let code: Int
        let accessKey: String
        /// 名前（空なら機能の名前）。状態で変わる名前は判定の後に入る
        var name: String
        var label = ""
        var radio = false
        var menuBreak = false
        weak var view: EditorTextView?

        init(code: Int, accessKey: String = "", name: String = "", view: EditorTextView? = nil) {
            self.code = code
            self.accessKey = accessKey
            self.name = name
            self.view = view
        }
    }

    /// カスタムメニュー index のメニュー。view：機能の宛先と使える／使えないの判定。
    /// keyHelpType：キーワードヘルプの項目（0 なし、1 先頭、2 末尾。右クリックメニューだけ）
    static func makeMenu(index: Int, view: EditorTextView?, keyHelpType: Int = 0) -> NSMenu {
        let menu = NSMenu(title: displayName(index))
        menu.autoenablesItems = false
        guard let editor = settings() else { return menu }
        var parents: [Int] = []
        let keyHelp = keyHelpType != 0 ? view?.keywordHelpForMenu() : nil
        if keyHelpType == 1, let keyHelp, let view { addKeyHelpItems(menu, help: keyHelp, top: true, view: view, editor: editor) }
        fill(menu, index: index, parents: &parents, view: view, editor: editor)
        if keyHelpType == 2, let keyHelp, let view { addKeyHelpItems(menu, help: keyHelp, top: false, view: view, editor: editor) }
        validate(menu, view: view, editor: editor)
        return menu
    }

    /// 原版 CreatePopUpMenuSub の項目の並べ方
    private static func fill(_ menu: NSMenu, index: Int, parents: inout [Int], view: EditorTextView?, editor: EditorCommandSettingsEditor) {
        parents.append(code(ofIndex: index))
        defer { parents.removeLast() }
        let codes = editor.codes(ofCustomMenu: index).map(\.intValue)
        let keys = editor.accessKeys(ofCustomMenu: index)
        for (i, code) in codes.enumerated() {
            let key = i < keys.count ? keys[i] : ""
            if code == 0 {
                menu.addItem(.separator())
                continue
            }
            if let sub = Self.index(ofCode: code), editor.customMenuIsSubmenu(sub), !parents.contains(code) {
                // サブメニュー（原版 MF_POPUP。文字は名前とアクセスキー）
                let name = editor.displayName(ofCustomMenu: sub)
                let info = Info(code: code, accessKey: key, name: name, view: view)
                info.label = editor.menuLabel(function: 0, name: name, accessKey: key, withKeyString: false)
                let submenu = NSMenu(title: name)
                submenu.autoenablesItems = false
                fill(submenu, index: sub, parents: &parents, view: view, editor: editor)
                let item = NSMenuItem(title: macTitle(info.label), action: nil, keyEquivalent: "")
                item.representedObject = info
                item.submenu = submenu
                menu.addItem(item)
                continue
            }
            if Special.all.contains(code) {
                addSpecialItems(menu, code: code, view: view, editor: editor)
                continue
            }
            let name = Self.index(ofCode: code).map { editor.displayName(ofCustomMenu: $0) } ?? ""
            menu.addItem(commandItem(Info(code: code, accessKey: key, name: name, view: view)))
        }
    }

    /// ふつうの機能の項目（判定は validate で）
    static func commandItem(_ info: Info) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: #selector(CustomMenuRunner.run(_:)), keyEquivalent: "")
        item.target = CustomMenuRunner.shared
        item.tag = info.code
        item.representedObject = info
        if let key = KeyCommands.menuKeyEquivalent(for: info.code) {
            item.keyEquivalent = key.key
            item.keyEquivalentModifierMask = key.modifiers
        }
        return item
    }

    /// 特別機能（原版 CEditWnd::InitMenu_Special）：その場に並べる
    private static func addSpecialItems(_ menu: NSMenu, code: Int, view: EditorTextView?, editor: EditorCommandSettingsEditor) {
        switch code {
        case Special.windowList:
            let current = view?.window?.windowController as? EditorWindowController
            for item in WindowListMenu.items(current: current) { menu.addItem(item) }
        case Special.recentFiles, Special.recentFolders:
            let entries = code == Special.recentFiles
                ? EditorCore.recentFiles.map { ($0.menuLabel, $0.path) }
                : EditorCore.recentFolders.map { ($0.menuLabel, $0.path) }
            for (label, path) in entries {
                let item = NSMenuItem(title: RecentMenu.labelWithoutMnemonic(label),
                                      action: code == Special.recentFiles ? #selector(CustomMenuRunner.openRecentFile(_:))
                                                                          : #selector(CustomMenuRunner.openRecentFolder(_:)),
                                      keyEquivalent: "")
                item.target = CustomMenuRunner.shared
                item.representedObject = path
                item.toolTip = path
                menu.addItem(item)
            }
        case Special.customMenuList:
            for item in customMenuListItems(view: view, editor: editor) { menu.addItem(item) }
        case Special.userMacroList:
            for (i, entry) in MacroCommands.entries.enumerated() where entry.isEnabled {
                let info = Info(code: MacroCommands.userMacroCode + i, name: entry.name.isEmpty ? entry.file : entry.name, view: view)
                menu.addItem(commandItem(info))
            }
        default:
            break	// プラグインコマンドリスト：Mac 版にプラグインはない
        }
    }

    /// カスタムメニューリスト（原版 F_CUSTMENU_LIST）：項目のある右クリックメニュー・カスタムメニュー
    static func customMenuListItems(view: EditorTextView?, editor: EditorCommandSettingsEditor) -> [NSMenuItem] {
        let count = editor.customMenuCount
        return (0..<count).filter { !editor.codes(ofCustomMenu: $0).isEmpty }.map { index in
            commandItem(Info(code: code(ofIndex: index), name: editor.displayName(ofCustomMenu: index), view: view))
        }
    }

    /// キーワードヘルプの項目（原版 AddKeyHelpMenu）
    private static func addKeyHelpItems(_ menu: NSMenu, help: KeywordHelp, top: Bool, view: EditorTextView, editor: EditorCommandSettingsEditor) {
        if !top { menu.addItem(.separator()) }
        let entries = [
            (copyDicInfoID, L10n.tr("キーワードの説明をクリップボードにコピー", comment: "STR_MENU_KEYWORDINFO"), "K"),
            (jumpDictID, L10n.tr("キーワード辞書を開く", comment: "STR_MENU_OPENKEYWORDDIC"), "L"),
        ]
        for (id, name, key) in entries {
            let info = Info(code: id, accessKey: key, name: name, view: view)
            info.label = editor.menuLabel(function: 0, name: name, accessKey: key, withKeyString: false)
            let item = NSMenuItem(title: macTitle(info.label), action: #selector(CustomMenuRunner.keyHelp(_:)), keyEquivalent: "")
            item.target = CustomMenuRunner.shared
            item.representedObject = info
            CustomMenuRunner.shared.keyHelpResult = help
            menu.addItem(item)
        }
        if top { menu.addItem(.separator()) }
    }

    // MARK: - 使える／使えない（主菜单と同じ判定）

    /// 項目の使える／使えない・打勾・状態で変わる名前を決め、文字を作る
    static func validate(_ menu: NSMenu, view: EditorTextView?, editor: EditorCommandSettingsEditor) {
        validate(items: menu.items, view: view, editor: editor)
    }

    static func validate(items: [NSMenuItem], view: EditorTextView?, editor: EditorCommandSettingsEditor) {
        for item in items {
            if let submenu = item.submenu {
                validate(submenu, view: view, editor: editor)
                continue
            }
            guard let info = item.representedObject as? Info, item.action == #selector(CustomMenuRunner.run(_:)) else { continue }
            var name = info.name.isEmpty ? editor.name(ofFunction: info.code) : info.name
            var enabled = true
            var state: NSControl.StateValue = .off
            if let index = index(ofCode: info.code) {
                enabled = !editor.codes(ofCustomMenu: index).isEmpty	// 原版 InitMenu_Function：項目がなければ MF_GRAYED
            } else if let selector = CommandTable.selector(for: info.code) {
                let probe = NSMenuItem(title: name, action: selector, keyEquivalent: "")
                probe.tag = info.code
                if let target = target(for: selector, from: view) {
                    if target is NSDocumentController,
                       [#selector(NSDocumentController.newDocument(_:)), #selector(NSDocumentController.openDocument(_:))].contains(selector) {
                        enabled = true	// 新規作成・開くはいつでも使える（原版も。App の書類の種類に頼らない）
                    } else if let v = target as? NSMenuItemValidation {
                        enabled = v.validateMenuItem(probe)
                    } else if let v = target as? NSUserInterfaceValidations {
                        enabled = v.validateUserInterfaceItem(probe)
                    }
                } else {
                    enabled = false
                }
                state = probe.state
                name = probe.title	// 状態で変わる名前（原版 SetMenuFuncSel）
            } else {
                enabled = false		// Mac 版にない機能（主菜单と同じく灰色）
            }
            info.name = name
            info.label = editor.menuLabel(function: info.code, name: name, accessKey: info.accessKey, withKeyString: true)
            item.title = macTitle(info.label)
            item.isEnabled = enabled
            item.state = state
        }
    }

    /// 機能を受ける相手（主菜单と同じ順：画面から窓口・窓口の管理・文書、App、App の delegate、文書の管理）
    static func target(for selector: Selector, from view: NSView?) -> AnyObject? {
        var responder: NSResponder? = view ?? (NSApp.keyWindow?.firstResponder)
        var window: NSWindow? = view?.window ?? NSApp.keyWindow
        while let current = responder {
            if current.responds(to: selector) { return current }
            if let w = current as? NSWindow { window = w }
            responder = current.nextResponder
        }
        if let window {
            if let delegate = window.delegate as AnyObject?, delegate.responds(to: selector) { return delegate }
            if let document = window.windowController?.document as AnyObject?, document.responds(to: selector) { return document }
        }
        if NSApp.responds(to: selector) { return NSApp }
        if let delegate = NSApp.delegate as AnyObject?, delegate.responds(to: selector) { return delegate }
        if NSDocumentController.shared.responds(to: selector) { return NSDocumentController.shared }
        return nil
    }

    /// Windows のメニューの文字 → Mac の項目の文字：「\t」から後（キーの名前）を取り、「&x」を「x」に
    static func macTitle(_ label: String) -> String {
        let head = label.components(separatedBy: "\t").first ?? label
        return RecentMenu.labelWithoutMnemonic(head)
    }

    // MARK: - 出す

    /// メニューを出す（単体テストで差し替える）。point は画面座標。項目を選んだら、その動作が終わってから戻る
    /// 窓口があれば右クリックのメニュー（popUpContextMenu）として出す（アクセシビリティでも窓口のメニューとして見える。界面测试で読める）
    static var present: (_ menu: NSMenu, _ screenPoint: NSPoint) -> Void = { menu, point in
        menu.allowsContextMenuPlugIns = false	// サービス等の項目を足さない
        if let window = NSApp.keyWindow ?? NSApp.mainWindow, let view = window.contentView,
           let event = NSEvent.mouseEvent(with: .rightMouseDown, location: window.convertPoint(fromScreen: point),
                                          modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                          clickCount: 1, pressure: 1) {
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        } else {
            menu.popUp(positioning: nil, at: point, in: nil)
        }
    }

    /// 原版の位置：マウスの位置（GetCursorPos）から 4 ドット上
    static var mouseLocation: NSPoint {
        let p = NSEvent.mouseLocation
        return NSPoint(x: p.x, y: p.y + 4)
    }

    // MARK: - Windows 版と比べる形

    /// メニューの項目を Windows 版の CI（windows-contextmenu.ps1）と同じ形で：区切線は「----」、
    /// ほかは文字（「\t」は「\\t」）、[grayed] [checked] [radio] [break]、サブメニューは「 >」と中身（2 つ下げる）、それ以外は「 #番号」
    static func dump(_ menu: NSMenu, indent: String = "") -> [String] {
        var lines: [String] = []
        for item in menu.items where !item.isHidden {
            if item.isSeparatorItem {
                lines.append(indent + "----")
                continue
            }
            let info = item.representedObject as? Info
            var line = indent + (info?.label ?? item.title).replacingOccurrences(of: "\t", with: "\\t")
            if !item.isEnabled { line += " [grayed]" }
            if item.state == .on { line += " [checked]" }
            if info?.radio == true { line += " [radio]" }
            if info?.menuBreak == true { line += " [break]" }
            if let submenu = item.submenu {
                lines.append(line + " >")
                lines += dump(submenu, indent: indent + "  ")
            } else {
                lines.append(line + " #\(info?.code ?? item.tag)")
            }
        }
        return lines
    }
}

/// 第 62 步：マクロ関数 CreateMenu（原版 CMacro::HandleFunction F_CREATEMENU）。
///
/// 文字列を「,」で区切って（「"」の中の「,」は区切らない。「"」は残る。空の項目は飛ばす）項目にする。
/// 先頭の「[...]」は印：S サブメニューの見出し（後の項目はその中）、E 項目の後でサブメニューを 1 つ閉じる、
/// C 打勾、D 灰色、R ラジオの印、B 段を変える（Mac のメニューにはないので印だけ）。ちょうど「-」なら区切線。
/// ふつうの項目に 1 から番号を振り、選んだ項目の番号を返す（選ばなければ 0）。
enum MacroMenu {
    /// 原版 my_strtok（区切り文字 ","）
    static func tokens(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var quoted = false
        for ch in text {
            if ch == "\"" { quoted.toggle() }
            if !quoted && ch == "," {
                if !current.isEmpty { result.append(current) }
                current = ""
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    static func make(_ text: String) -> NSMenu {
        let root = NSMenu(title: "")
        root.autoenablesItems = false
        var stack = [root]
        var number = 1
        for token in tokens(text) {
            var body = Substring(token)
            var submenu = false, checked = false, disabled = false, radio = false, menuBreak = false
            var closeCount = 0
            if body.first == "[" {
                body = body.dropFirst()
                while let ch = body.first, ch != "]" {
                    switch ch {
                    case "S": submenu = true
                    case "E": closeCount += 1
                    case "C": checked = true
                    case "D": disabled = true
                    case "R": radio = true
                    case "B": menuBreak = true
                    default: break
                    }
                    body = body.dropFirst()
                }
                if body.first == "]" { body = body.dropFirst() }
            }
            let current = stack[stack.count - 1]
            let label = String(body)
            if submenu {
                let info = CustomMenus.Info(code: 0, name: label)
                info.label = label
                info.menuBreak = menuBreak
                let item = NSMenuItem(title: CustomMenus.macTitle(label), action: nil, keyEquivalent: "")
                item.representedObject = info
                let sub = NSMenu(title: label)
                sub.autoenablesItems = false
                item.submenu = sub
                item.isEnabled = !disabled
                current.addItem(item)
                stack.append(sub)
            } else if token == "-" {
                current.addItem(.separator())
            } else {
                let info = CustomMenus.Info(code: number, name: label)
                info.label = label
                info.radio = radio
                info.menuBreak = menuBreak
                let item = NSMenuItem(title: CustomMenus.macTitle(label), action: #selector(MacroMenuChooser.choose(_:)), keyEquivalent: "")
                item.target = MacroMenuChooser.shared
                item.tag = number
                item.representedObject = info
                item.isEnabled = !disabled
                // 原版 CheckMenuRadioItem：ラジオの印で打勾
                item.state = checked || radio ? .on : .off
                if radio { item.onStateImage = MacroMenu.radioImage }
                current.addItem(item)
                number += 1
            }
            for _ in 0..<closeCount where stack.count > 1 { stack.removeLast() }
        }
        return root
    }

    /// ラジオの印（Windows の「●」）
    static let radioImage: NSImage? = {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 3.5, dy: 3.5)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    /// メニューを出し、選んだ項目の番号（選ばなければ 0）。pointType 1 はキャレットの位置（画面の外ならマウスの位置）
    static func run(_ text: String, pointType: Int, view: EditorTextView) -> Int {
        let menu = make(text)
        var point = NSEvent.mouseLocation
        if pointType == 1, let caret = view.caretScreenPointForMenu() { point = caret }
        MacroMenuChooser.shared.chosen = 0
        CustomMenus.present(menu, point)
        let chosen = MacroMenuChooser.shared.chosen
        MacroMenuChooser.shared.chosen = 0
        return chosen
    }
}

final class MacroMenuChooser: NSObject {
    static let shared = MacroMenuChooser()
    var chosen = 0
    @objc func choose(_ sender: NSMenuItem) { chosen = sender.tag }
}

/// メニューの項目を選んだ
final class CustomMenuRunner: NSObject {
    static let shared = CustomMenuRunner()
    /// キーワードヘルプの項目の検索結果（原版 m_cTipWnd）
    var keyHelpResult: KeywordHelp?

    /// 機能を実行（原版 PostMessageCmd(WM_COMMAND) → HandleCommand。キー・主菜单と同じ）
    @objc func run(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? CustomMenus.Info else { return }
        let responder: NSResponder? = info.view ?? NSApp.keyWindow?.firstResponder
        CommandTable.perform(info.code, from: responder)
    }

    @objc func openRecentFile(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String,
              let controller = NSDocumentController.shared as? SakuraDocumentController else { return }
        controller.openRecentFile(path: path)
    }

    @objc func openRecentFolder(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String,
              let controller = NSDocumentController.shared as? SakuraDocumentController else { return }
        controller.openRecentFolder(path: path)
    }

    /// キーワードヘルプ（原版 Command_MENU_RBUTTON の IDM_COPYDICINFO・IDM_JUMPDICT）
    @objc func keyHelp(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? CustomMenus.Info, let help = keyHelpResult, let view = info.view else { return }
        if info.code == CustomMenus.copyDicInfoID {
            // 貼り付けで扱いやすいように、改行記号を CR+LF に（原版）
            let text = help.info.replacingOccurrences(of: "\n", with: "\r\n")
            view.setClipboard(text)
        } else {
            view.openKeywordDictionary(help)
        }
    }
}

/// 主菜单の「ツール > カスタムメニュー」のカスタムメニューリスト（原版 F_CUSTMENU_LIST）。開くたびに作り直す
final class CustomMenuListUpdater: NSObject, NSMenuDelegate {
    static let shared = CustomMenuListUpdater()
    /// 前に足した項目（開くたびに入れ替える）
    private var inserted: [ObjectIdentifier: [NSMenuItem]] = [:]

    /// 主菜单を作るとき：特別機能の位置に見えない印の項目を置く（その後ろに並べる）
    static func placeholder() -> NSMenuItem {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        item.tag = CustomMenus.Special.customMenuList
        item.isHidden = true
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in inserted[ObjectIdentifier(menu)] ?? [] where item.menu === menu { menu.removeItem(item) }
        inserted[ObjectIdentifier(menu)] = nil
        guard let place = menu.items.firstIndex(where: { $0.tag == CustomMenus.Special.customMenuList && $0.isHidden }),
              let editor = CustomMenus.settings() else { return }
        let view = NSApp.keyWindow?.firstResponder as? EditorTextView
        let list = CustomMenus.customMenuListItems(view: nil, editor: editor)
        CustomMenus.validate(items: list, view: view, editor: editor)
        InjectedMenuItemFilter.shared.adopt(list, in: menu)	// 第 112 步：macOS が足した項目と間違えて外さない
        for (i, item) in list.enumerated() { menu.insertItem(item, at: place + 1 + i) }
        inserted[ObjectIdentifier(menu)] = list
    }
}

extension EditorTextView {
    /// 右クリックメニュー（F_MENU_RBUTTON）・カスタムメニュー1〜24（F_CUSTMENU_1〜24）：メニューを出す
    /// （原版 Command_MENU_RBUTTON・Command_CUSTMENU）
    @objc func customMenuCommand(_ sender: Any?) {
        guard let code = Self.commandCode(of: sender), let index = CustomMenus.index(ofCode: code) else { return }
        let keyHelp = index == 0 ? document.keyHelpRMenuType : 0
        // 原版 Command_CUSTMENU：項目がなければ出さない（右クリックメニューはキーワードヘルプだけでも出す）
        let menu = CustomMenus.makeMenu(index: index, view: self, keyHelpType: keyHelp)
        guard menu.numberOfItems > 0 else { return }
        CustomMenus.present(menu, CustomMenus.mouseLocation)
    }

    /// 主菜单の右クリックメニュー・カスタムメニューの項目：名前（原版 Custmenu2Name）、項目がなければ灰色（原版 InitMenu_Function）
    func validateCustomMenuItem(_ item: NSMenuItem) -> Bool? {
        guard item.action == #selector(customMenuCommand(_:)), let index = CustomMenus.index(ofCode: item.tag) else { return nil }
        let editor = CustomMenus.settings()
        let name = CustomMenus.displayName(index, editor)
        if !name.isEmpty && item.title != name { item.title = name }
        return CustomMenus.itemCount(index, editor) > 0
    }

    /// 右クリックメニューのキーワードヘルプ（原版 KeyWordHelpSearchDict(LID_SKH_POPUPMENU_R)）：
    /// キーワードヘルプを使う、フォーカスがある、マウスが画面の中、選択範囲（複数行なら先頭の行）かキャレットの単語が辞書にある
    func keywordHelpForMenu() -> KeywordHelp? {
        guard document.usesKeywordHelp, window?.firstResponder === self, let window,
              NSMouseInRect(NSEvent.mouseLocation, window.convertToScreen(convert(visibleRect, to: nil)), false),
              let key = keywordHelpKey(), !key.isEmpty else { return nil }
        return withSupportFileAccess { document.lookupKeywordHelp(key) }
    }

    /// キャレットの左上（画面座標）。キャレットが見えていなければ nil（原版 CalcCaretDrawPos がテキストの範囲の外）
    func caretScreenPointForMenu() -> NSPoint? {
        let ri = caretRowAndIndex
        let point = NSPoint(x: displayX(row: ri.row, index: ri.index), y: lineTop(ri.row))
        var area = visibleRect
        area.origin.x += textOriginX
        area.size.width -= textOriginX
        guard area.contains(point), let window else { return nil }
        return window.convertToScreen(convert(NSRect(origin: point, size: .zero), to: nil)).origin
    }

    // MARK: - マウスの右ボタン（原版 OnRBUTTONUP。WM_RBUTTONDOWN は原版で使われていない：押してもキャレットも選択範囲も変わらない）

    /// 右ボタンを押した：この画面を手前にするだけ（キャレット・選択範囲はそのまま。Windows 版 v2.4.3 で確かめた）。
    /// 第 55 步：オートスクロール中なら終わる
    func rightButtonDown() {
        if autoScroll.mode != 0 { autoScrollExit() }
        window?.makeFirstResponder(self)
    }

    /// 右ボタンを離した：マウスで選択中ならそれを終え、共通設定『キー割り当て』の「右クリック」の機能（初期設定は右クリックメニュー）
    func rightButtonUp(flags: NSEvent.ModifierFlags) {
        let code = EditorCore.command(forMouseButton: 1, modifiers: Self.mouseModifiers(flags))
        if code != 0 { CommandTable.perform(code, from: self) }
    }
}
