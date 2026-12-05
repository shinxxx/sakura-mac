// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 第 68 步：対話框・設定画面の原版との違い（第 64 步の差異表 31〜50）。
/// 対話框全体の比べ（Windows 版・Mac 版のダンプ）は compare64-check（check_fixed.py の check_dialogs）でも確かめる
final class Step68Tests: XCTestCase {
    private var store: CommonSettingsTests.FakeStore!
    private var documents: [SakuraDocument] = []

    override func setUp() {
        _ = TestCore.home
        _ = NSApplication.shared
        store = CommonSettingsTests.FakeStore()
    }

    override func tearDown() {
        for document in documents { document.close() }
        documents = []
    }

    private func makeView() throws -> EditorTextView {
        let document = SakuraDocument()
        NSDocumentController.shared.addDocument(document)
        document.makeWindowControllers()
        documents.append(document)
        document.showWindows()
        let view = try XCTUnwrap(document.editorWindowController?.textView)
        view.window?.makeFirstResponder(view)
        return view
    }

    private func openCommon(_ pageName: String) throws -> (CommonSettingsWindowController, PropPage) {
        let probe = try XCTUnwrap(CommonSettingsWindowController(store: store))
        let index = try XCTUnwrap(probe.pageIndex(named: pageName))
        probe.cancel(nil)
        let controller = try XCTUnwrap(CommonSettingsWindowController(store: store, page: index))
        return (controller, controller.page(index))
    }

    /// 窓口の中のボタン・ラベルの文字
    private static func texts(_ root: NSView) -> Set<String> {
        var result = Set<String>()
        for view in LicenseTests.allSubviews(root) {
            if let button = view as? NSButton, !button.title.isEmpty { result.insert(button.title) }
            if let field = view as? NSTextField, !field.isEditable, !field.stringValue.isEmpty { result.insert(field.stringValue) }
            if let box = view as? NSBox, !box.title.isEmpty { result.insert(box.title) }
        }
        return result
    }

    private static func field(_ root: NSView, _ text: String) -> NSTextField? {
        LicenseTests.allSubviews(root).compactMap { $0 as? NSTextField }.first { !$0.isEditable && $0.stringValue == text }
    }

    // MARK: - 31：検索・置換・指定行へジャンプのアクセスキー（原版「(&W)」→「(W)」）

    func testSearchDialogMnemonics() throws {
        let view = try makeView()
        let find = FindPanelController(view: view)
        let findTexts = Self.texts(try XCTUnwrap(find.window?.contentView))
        for text in ["単語単位で探す(W)", "英大文字と小文字を区別する(C)", "正規表現(E)", "上検索(U)", "下検索(D)",
                     "該当行マーク(B)", "見つからないときにメッセージを表示(M)", "検索ダイアログを自動的に閉じる(L)",
                     "先頭（末尾）から再検索する(Z)", "キャンセル(X)", "ヘルプ(H)"] {
            XCTAssertTrue(findTexts.contains(text), "IDD_FIND \(text)：\(findTexts.sorted())")
        }
        find.close()

        let replace = ReplacePanelController(view: view)
        let replaceTexts = Self.texts(try XCTUnwrap(replace.window?.contentView))
        for text in ["置換(R)", "すべて置換(A)", "「すべて置換」は置換の繰返し(I)", "置換ダイアログを自動的に閉じる(L)",
                     "選択文字(0)", "選択始点(1)挿入", "選択終点(2)追加", "行削除(3)", "選択範囲(S)", "ファイル全体(O)",
                     "キャンセル(X)", "ヘルプ(H)"] {
            XCTAssertTrue(replaceTexts.contains(text), "IDD_REPLACE \(text)：\(replaceTexts.sorted())")
        }
        replace.close()
    }

    // MARK: - 31・33・34：指定行へジャンプ（上下ボタン、PL/SQL の灰色のラベル）

    func testJumpDialogSteppersAndDisabledLabels() throws {
        let view = try makeView()
        let window = try XCTUnwrap(view.window)
        JumpDialogController.shared.begin(for: view, in: window)
        defer {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            let deadline = Date().addingTimeInterval(2)
            while window.attachedSheet != nil && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        }
        let content = try XCTUnwrap(JumpDialogController.shared.content)
        let texts = Self.texts(content)
        for text in ["行番号(N)", "折り返し単位の行番号(R)", "改行単位の行番号(W)", "ジャンプ(J)", "キャンセル(X)", "ヘルプ(H)"] {
            XCTAssertTrue(texts.contains(text), "IDD_JUMP \(text)：\(texts.sorted())")
        }
        let line = try XCTUnwrap(JumpDialogController.shared.steppers.line)
        let plsql = try XCTUnwrap(JumpDialogController.shared.steppers.plsql)
        XCTAssertTrue(line.isEnabled, "IDC_SPIN_LINENUM")
        XCTAssertFalse(plsql.isEnabled, "IDC_SPIN_PLSQL_E1：PL/SQL がオフのときは灰色")
        XCTAssertEqual(line.minValue, 1)
        XCTAssertEqual(line.maxValue, Double(Int32.max))
        // 上下ボタンは数値欄の右（原版 UDS_ALIGNRIGHT：数値欄の元の右端の内側）、重ならない
        let lineField = try XCTUnwrap(LicenseTests.allSubviews(content).first { $0.accessibilityIdentifier() == "jumpLine" })
        XCTAssertGreaterThanOrEqual(line.frame.minX, lineField.frame.maxX - 0.5)
        XCTAssertEqual(line.frame.maxX, DialogBuilder.rect(40, 4, 50, 0).maxX, accuracy: 1)
        XCTAssertEqual(LicenseTests.layoutProblems(content), [])
        // PL/SQL がオフのときはラベルも灰色（原版 EnableWindow）
        for text in ["テキストの", "行目をブロックの1行目とする", "検出されたPL/SQLパッケージのブロックから選択(S)"] {
            let label = try XCTUnwrap(Self.field(content, text), text)
            XCTAssertFalse(label.isEnabled, text)
        }
        // 上下ボタンを押すと数値欄に入る
        line.integerValue = 5
        NSApp.sendAction(try XCTUnwrap(line.action), to: line.target, from: line)
        XCTAssertEqual((lineField as? NSTextField)?.stringValue, "5")
    }

    // MARK: - 35：ウィンドウの位置と大きさ

    func testWinSizeDialogShowsOriginalValues() throws {
        XCTAssertEqual(WinSizeDialog.dlgItemIntText(Int(Int32.min)), "-0", "CW_USEDEFAULT は原版も「-0」")
        XCTAssertEqual(WinSizeDialog.dlgItemIntText(-10), "-10")
        let base = WinSizeDialog.Values(saveSize: 1, savePosition: 0, sizeType: 0, width: 0, height: 0, x: Int(Int32.min), y: 0)
        let current = WinSizeDialog.withCurrentWindow(base, frame: NSRect(x: 100, y: 200, width: 768, height: 519))
        XCTAssertEqual(current.width, 768, "継承する：今の編集窓口の幅")
        XCTAssertEqual(current.height, 519)
        XCTAssertEqual(current.x, Int(Int32.min), "位置は指定しない：そのまま")
        XCTAssertEqual(WinSizeDialog.withCurrentWindow(base, frame: nil), base)
        var unspecified = base
        unspecified.saveSize = 0
        XCTAssertEqual(WinSizeDialog.withCurrentWindow(unspecified, frame: NSRect(x: 0, y: 0, width: 10, height: 10)), unspecified)

        let dialog = try XCTUnwrap(WinSizeDialog(values: current))
        let page = dialog.page
        XCTAssertEqual(page.text("IDC_EDIT_WX"), "-0")
        XCTAssertEqual(page.text("IDC_EDIT_SX"), "768")
        XCTAssertFalse(page.isEnabled("IDC_EDIT_WX"))
        // 原版は数値欄だけ灰色にして、上下ボタンはいつも使える
        for id in ["IDC_EDIT_SX", "IDC_EDIT_SY", "IDC_EDIT_WX", "IDC_EDIT_WY"] {
            XCTAssertEqual(page.stepper(id)?.isEnabled, true, id)
        }
    }

    // MARK: - 36・49：無効なリスト・组框は灰色

    func testDisabledListAndGroupBox() throws {
        let (controller, page) = try openCommon("強調キーワード")
        defer { controller.cancel(nil) }
        let list = try XCTUnwrap(page.list("IDC_LIST_KEYWORD"))
        page.setEnabled("IDC_LIST_KEYWORD", false)
        XCTAssertFalse(list.table.isEnabled)
        XCTAssertFalse(page.isEnabled("IDC_LIST_KEYWORD"))
        page.setEnabled("IDC_LIST_KEYWORD", true)
        XCTAssertTrue(list.table.isEnabled)

        let box = NSBox()
        box.title = "辞書ファイル一覧"
        PropPage.setBoxEnabled(box, false)
        XCTAssertFalse(PropPage.isBoxEnabled(box))
        XCTAssertEqual((box.titleCell as? NSTextFieldCell)?.textColor, .disabledControlTextColor)
        PropPage.setBoxEnabled(box, true)
        XCTAssertTrue(PropPage.isBoxEnabled(box))
    }

    // MARK: - 44・45：共通設定の上下ボタン

    func testCommonSettingsSteppers() throws {
        let (windowController, window) = try openCommon("ウィンドウ")
        // ファンクションキーのグループのボタン数：原版は上下ボタンをいつも使える
        XCTAssertEqual(window.stepper("IDC_EDIT_FUNCKEYWND_GROUPNUM")?.isEnabled, true)
        windowController.cancel(nil)

        let (fileController, file) = try openCommon("ファイル")
        defer { fileController.cancel(nil) }
        // 上下ボタンは数値欄の元の右端の内側（原版 UDS_ALIGNRIGHT）。後ろのラベルは原版の位置のまま
        for (edit, label, x) in [("IDC_EDIT_AUTOBACKUP_INTERVAL", "分ごと", 250.0), ("IDC_EDIT_nDropFileNumMax", "個までとする", 151.0)] {
            let stepper = try XCTUnwrap(file.stepper(edit), edit)
            let field = try XCTUnwrap(file.frame(of: edit), edit)
            let text = try XCTUnwrap(file.label(label), label)
            XCTAssertGreaterThanOrEqual(stepper.frame.minX, field.maxX - 0.5, edit)
            XCTAssertLessThanOrEqual(stepper.frame.maxX, text.frame.minX + 0.5, "\(edit) と \(label) が重ならない")
            XCTAssertEqual(text.frame.minX / PropPage.scaleX, x, accuracy: 1.5, label)
            XCTAssertEqual(stepper.frame.midY, field.midY, accuracy: 6, edit)
        }
        // 隠した行を詰めても上下ボタンは数値欄と同じ行（第 67 步で 1 行下に残っていた）
        let delay = try XCTUnwrap(file.stepper("IDC_EDIT_AUTOLOAD_DELAY"))
        let delayField = try XCTUnwrap(file.frame(of: "IDC_EDIT_AUTOLOAD_DELAY"))
        if !delay.isHidden {
            XCTAssertEqual(delay.frame.midY, delayField.midY, accuracy: 6)
        }
    }

    // MARK: - 46：強調キーワードの一覧は LVS_LIST（上から下へ並べて右の列へ）

    func testKeywordListIsMultiColumn() throws {
        let (controller, page) = try openCommon("強調キーワード")
        defer { controller.cancel(nil) }
        let list = try XCTUnwrap(page.list("IDC_LIST_KEYWORD"))
        XCTAssertTrue(list.isMultiColumn)
        XCTAssertNil(list.table.headerView)
        let count = list.rows.count
        guard count > list.rowsPerColumn else { return }
        XCTAssertGreaterThanOrEqual(list.displayColumnCount, 2, "\(count) 個")
        XCTAssertEqual(list.displayColumnCount, (count + list.rowsPerColumn - 1) / list.rowsPerColumn)
        XCTAssertEqual(list.item(row: 0, column: 1), list.rowsPerColumn, "2 列目の先頭は 1 列目の続き")
        XCTAssertNil(list.item(row: list.rowsPerColumn, column: 0))
    }
}
