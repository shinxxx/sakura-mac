// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// ウィンドウ一覧（第 61 步。原版 CDlgWindowList・IDD_WINLIST）。
///
/// 開いている窓口を「1 パス」（原版 GetMenuFullLabel_WinListNoEscape）で並べ、チェックした窓口を
/// 「ウィンドウを閉じる」（保存の確認あり）・「上書き保存」する。OK で閉じる。手前に来るたびに一覧を作り直す（原版 OnActivate → SetData）。
/// - 原版はトレイのプロセスが出すモーダルの対話框。Mac 版はモーダルにしない（閉じる・保存のときに各窓口の保存の確認を出すため）。
///   一つだけ開く（もう開いていれば手前に）。
/// - 大きさは変えられる（原版 WS_THICKFRAME。一覧は四方に、ボタンは下に付いていく。最小は最初の大きさ）。
final class WindowListDialog: NSObject, NSWindowDelegate {
    static private(set) var current: WindowListDialog?

    let window: NSPanel
    let page: PropPage
    /// 一覧の窓口（一覧の順）とチェック
    private(set) var entries: [(id: ObjectIdentifier, label: String)] = []
    private(set) var checked: Set<ObjectIdentifier> = []

    /// ウィンドウ > ウィンドウ一覧表示（F_DLGWINLIST）
    @discardableResult
    static func show(parent: NSWindow?) -> WindowListDialog? {
        if let current {
            current.reload()
            current.window.makeKeyAndOrderFront(nil)
            return current
        }
        guard let dialog = WindowListDialog() else { return nil }
        current = dialog
        DialogRectMemory.place(dialog.window, key: "rcWindowListDialog", parent: parent, saveOnClose: false)	// 第 72 步（差異表 32）
        dialog.window.makeKeyAndOrderFront(nil)
        return dialog
    }

    init?(dialogID: String = "IDD_WINLIST") {
        guard let definition = PropDialogs.load("EditSupportDialogs")?.dialog(dialogID) else { return nil }
        page = PropPage(definition: definition)
        window = page.makePanel(title: definition.name, styleMask: [.titled, .closable, .resizable])
        window.hidesOnDeactivate = false
        window.identifier = NSUserInterfaceItemIdentifier("WindowListDialog")
        window.contentMinSize = page.view.frame.size	// 原版 OnMinMaxInfo：最初の大きさより小さくしない
        window.contentMaxSize = NSSize(width: page.view.frame.width * 3, height: page.view.frame.height * 3)
        super.init()
        window.delegate = self
        // 原版 anchorList：一覧は四方（ANCHOR_ALL）、ボタンは下（ANCHOR_BOTTOM：左右の位置はそのまま）
        page.view.autoresizesSubviews = true
        for view in page.view.subviews {
            view.autoresizingMask = view is NSScrollView ? [.width, .height] : [.maxXMargin, .minYMargin]
        }
        (page.control("IDOK") as? NSButton)?.keyEquivalent = "\r"
        page.onButton = { [weak self] id in self?.buttonClicked(id) }
        if let list {
            list.table.identifier = NSUserInterfaceItemIdentifier("WindowList")
            list.setColumns([""], widths: [max(60, (page.control("IDC_LIST_WINDOW")?.frame.width ?? 400) - 20)])
            list.table.headerView = nil
            list.table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
            // チェックボックスと文字（原版 LVS_EX_CHECKBOXES・LVS_EX_FULLROWSELECT）
            list.cellView = { [weak self] row, _ in
                guard let self, self.entries.indices.contains(row) else { return nil }
                let entry = self.entries[row]
                let check = NSButton(checkboxWithTitle: entry.label, target: self, action: #selector(self.checkClicked(_:)))
                check.font = PropPage.font
                check.controlSize = .small
                check.tag = row
                check.state = self.checked.contains(entry.id) ? .on : .off
                // 第 112 步：長いパスは真ん中を省く（ファイル名が見えるように）。チェックボックスの title は lineBreakMode が効かないので段落の書式で
                let paragraph = NSMutableParagraphStyle()
                paragraph.lineBreakMode = .byTruncatingMiddle
                check.attributedTitle = NSAttributedString(string: entry.label, attributes: [.font: PropPage.font, .paragraphStyle: paragraph, .foregroundColor: NSColor.controlTextColor])
                check.lineBreakMode = .byTruncatingMiddle
                check.setAccessibilityIdentifier("WindowList.check.\(row)")
                return check
            }
        }
        reload()
    }

    var list: PropList? { page.list("IDC_LIST_WINDOW") }

    /// 一覧を作り直す（原版 SetData：GetOpenedWindowArr(bSort=TRUE) の順）。チェックは残っている窓口だけ残す
    func reload() {
        let controllers = WindowListMenu.orderedControllers()
        entries = controllers.enumerated().map { index, controller in
            (id: ObjectIdentifier(controller), label: WindowListMenu.label(controller, index: index))
        }
        checked.formIntersection(Set(entries.map(\.id)))
        list?.setRows(entries.map { [$0.label] })
    }

    @objc private func checkClicked(_ sender: NSButton) {
        setChecked(sender.tag, sender.state == .on)
    }

    /// 行のチェック
    func setChecked(_ row: Int, _ on: Bool) {
        guard entries.indices.contains(row) else { return }
        if on { checked.insert(entries[row].id) } else { checked.remove(entries[row].id) }
    }

    /// チェックした窓口（一覧の順。原版 GetDataListView）
    var checkedControllers: [EditorWindowController] {
        TabGroup.controllers(entries.map(\.id).filter { checked.contains($0) })
    }

    func buttonClicked(_ id: String) {
        switch id {
        case "IDC_BUTTON_CLOSE":
            // 原版 CommandClose：チェックした窓口へ MYWM_CLOSE（保存の確認は各窓口）。確認なし
            TabGroup.requestClose(checkedControllers.map { ObjectIdentifier($0) }, checkConfirm: false) { [weak self] _ in
                self?.reload()
                self?.window.makeKeyAndOrderFront(nil)
            }
        case "IDC_BUTTON_SAVE":
            // 原版 CommandSave：チェックした窓口へ F_FILESAVE（上書き保存）
            for controller in checkedControllers {
                Self.save(controller)
            }
            reload()
        case "IDOK", "IDCANCEL":
            close()
        case "IDC_BUTTON_HELP":
            _ = HelpViewer.show(dialog: page.definition.dialog)
        default:
            break
        }
    }

    /// 上書き保存（単体テストで差し替える）
    static var save: (EditorWindowController) -> Void = { controller in
        guard let document = controller.document as? NSDocument else { return }
        if document.isDocumentEdited || document.fileURL == nil { controller.window?.bringToUser() }
        document.save(nil)
    }

    func close() {
        // 第 7 次全面重测（S34・S65）：orderOut では willClose の通知が来ないので、ここで位置と大きさを覚える（原版 OnDestroy）
        if window.isVisible { DialogRectMemory.save(window, key: "rcWindowListDialog") }
        window.orderOut(nil)
        if Self.current === self { Self.current = nil }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        close()
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) {
        reload()	// 原版 OnActivate（WA_ACTIVE）
    }
}
