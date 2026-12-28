// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// プロファイルマネージャ（计划第 63 步。原版 dlg/CDlgProfileMgr.cpp・IDD_PROFILEMGR、F_PROFILEMGR Command_PROFILEMGR）。
///
/// プロファイルは設定（sakura.ini と履歴など）を分けて持つ仕組み。原版と同じく、設定フォルダーの下の「プロファイル名/」に
/// sakura.ini を置き、一覧・デフォルトは設定フォルダーの sakura_prof.ini（[Profile] nCount・P[n]・nDefaultIndex・bDefaultSelect）。
///
/// - 一覧の先頭は「(default)」（ふつうの設定フォルダー）。デフォルトのプロファイルの後ろに「*」。
/// - 新規作成・名前変更は汎用入力ダイアログ（使えない文字・同じ名前・同じ名前のファイルは原版と同じエラー）。
///   名前変更は設定フォルダーの名前も変える。削除は一覧から消すだけ（フォルダーは残す。原版と同じ）。
/// - 「デフォルト設定にして起動」：起動するときに選んだプロファイルをデフォルトにする。
///
/// Mac 版の違い：
/// - 起動のとき：-PROFMGR か、sakura_prof.ini のデフォルトがない（デフォルト解除した）ときにこのダイアログを出す（原版と同じ）。
///   「起動」で選んだプロファイルで起動し、「閉じる」で App を終える。デフォルトが (default) のときは出さない（原版は出す。
///   Mac 版は一覧を作っていない人にもダイアログが出ないように）。原版の szDllLanguage（言語）は使わない（Mac 版はシステムの言語）。
/// - 設定 > プロファイルマネージャ（F_PROFILEMGR）から「起動」：今と同じプロファイルなら新しい無題の窓口、
///   違うプロファイルなら App をもう一つ起動する（-PROF=名前。原版は別のエディタのプロセス）。
///   一つの App の中ではプロファイルは一つ（設定は App 全体のもの）。
final class ProfileManagerDialog: NSObject, NSWindowDelegate {
    static let defaultName = "(default)"

    /// エラー（原版 ErrorMessage）。単体テストで差し替える
    static var showError: (String, NSWindow?) -> Void = { message, _ in
        EditorTextView.showMessage(message, style: .critical)
    }
    /// 表示して結果を返す（単体テストで差し替える：ダイアログを操作して OK なら true）
    static var runModalHook: ((ProfileManagerDialog) -> Bool)?
    /// 違うプロファイルの App を起動する（単体テストで差し替える）
    static var launchApp: (String) -> Void = { name in
        // 第 8 次全面测试（C19）：沙盒の App から起動すると、macOS は引数を渡さない。名前をファイルにも書いておく
        ProfileHandoff.write(name)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["-PROF=\(name)"]
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            if let error {
                DispatchQueue.main.async {
                    _ = ProfileHandoff.take()	// 起動できなかった：次のふつうの起動で使わない
                    NSApp.presentError(error)
                }
            }
        }
    }

    // 文字（sakura_rc.h の STR_DLGPROFILE_*）
    enum Str {
        static let errWrite = 34973, newTitle = 34974, newMessage = 34975, errInvalidChar = 34976, errAlready = 34977
        static let errFile = 34978, renameTitle = 34979, renameMessage = 34980, errRename = 34981
    }

    let page: PropPage
    let window: NSPanel
    /// 一覧の行（「*」付き。原版 ListBox の文字そのまま）
    private(set) var items: [String] = []
    /// 選んだプロファイル（原版 m_ProfileName。(default) は空）
    private(set) var profileName = ""
    private var result = false

    init?(dialogID: String = "IDD_PROFILEMGR") {
        guard let definition = PropDialogs.load("EditSupportDialogs")?.dialog(dialogID) else { return nil }
        page = PropPage(definition: definition)
        window = page.makePanel(title: definition.name, styleMask: [.titled, .closable])
        window.identifier = NSUserInterfaceItemIdentifier("ProfileManagerDialog")
        super.init()
        window.delegate = self
        (page.control("IDOK") as? NSButton)?.keyEquivalent = "\r"
        page.onButton = { [weak self] id in self?.buttonClicked(id) }
        if let list {
            list.table.identifier = NSUserInterfaceItemIdentifier("ProfileList")
            list.setColumns([""], widths: [max(40, (page.control("IDC_LIST_PROFILE")?.frame.width ?? 200) - 4)])
            list.onSelect = { [weak self] in self?.selectionChanged() }
            list.onDoubleClick = { [weak self] _, _ in self?.buttonClicked("IDOK") }
        }
        setData(-1)
    }

    var list: PropList? { page.list("IDC_LIST_PROFILE") }

    /// 選んでいる行
    var selectedIndex: Int {
        get { list?.selectedRow ?? -1 }
        set { list?.select(newValue) }
    }

    /// 行の文字から「*」を除いた名前と、デフォルトか（原版 MyList_GetText）
    static func name(of item: String) -> (name: String, isDefault: Bool) {
        if let star = item.firstIndex(of: "*") { return (String(item[..<star]), true) }
        return (item, false)
    }

    var names: [String] { items.map { Self.name(of: $0).name } }

    // MARK: - データ（原版 SetData・GetData・UpdateIni）

    /// 一覧を sakura_prof.ini から作る（原版 SetData）。selected：選ぶ行（-1 はデフォルトの行）
    func setData(_ selected: Int) {
        let loaded = EditorCore.readProfileSettings()
        let settings = loaded ?? ProfileSettings()
        // 第 68 步：sakura_prof.ini が無いとき、対照の原版（v2.4.3）は「(default)*」と表示し「デフォルト解除」も使える
        // （v2.4.3 の SProfileSettings::m_nDefaultIndex は初期化されず、実際は 0 になる）。それと同じにする
        if loaded == nil { settings.defaultIndex = 0 }
        var rows = [Self.defaultName + (settings.defaultIndex == 0 ? "*" : "")]
        for (i, name) in settings.profiles.enumerated() {
            rows.append(name + (settings.defaultIndex == i + 1 ? "*" : ""))
        }
        items = rows
        list?.setRows(rows.map { [$0] })
        var index = selected == -1 ? settings.defaultIndex : selected
        if index < 0 { index = 0 }
        selectedIndex = index
        page.setEnabled("IDC_BUTTON_PROF_DELETE", index != 0)
        page.setEnabled("IDC_BUTTON_PROF_RENAME", index != 0)
        page.setEnabled("IDC_BUTTON_PROF_DEFCLEAR", settings.defaultIndex != -1)
        page.setChecked("IDC_CHECK_PROF_DEFSTART", settings.defaultSelect)
    }

    private func selectionChanged() {
        let index = selectedIndex
        page.setEnabled("IDC_BUTTON_PROF_DELETE", index != 0)
        page.setEnabled("IDC_BUTTON_PROF_RENAME", index != 0)
    }

    /// 一覧を sakura_prof.ini に書く（原版 UpdateIni）
    func updateIni() {
        let settings = EditorCore.readProfileSettings() ?? ProfileSettings()
        var profiles: [String] = []
        settings.defaultIndex = -1
        for (i, item) in items.enumerated() {
            let (name, isDefault) = Self.name(of: item)
            if isDefault { settings.defaultIndex = i }
            if i > 0 { profiles.append(name) }
        }
        settings.profiles = profiles
        settings.defaultSelect = page.isChecked("IDC_CHECK_PROF_DEFSTART")
        if !EditorCore.writeProfileSettings(settings) {
            Self.showError(EditorCore.resourceString(Str.errWrite), window)
        }
    }

    /// 閉じるとき（原版 GetData）。start：「起動」
    func getData(start: Bool) {
        let index = max(0, selectedIndex)
        let name = items.indices.contains(index) ? Self.name(of: items[index]).name : Self.defaultName
        profileName = name == Self.defaultName ? "" : name
        let defaultSelect = page.isChecked("IDC_CHECK_PROF_DEFSTART")
        let settings = EditorCore.readProfileSettings()
        var write = settings?.defaultSelect != defaultSelect
        if defaultSelect && start {
            write = true
            setDefault(index)
        }
        if write { updateIni() }
    }

    // MARK: - ボタン（原版 OnBnClicked）

    func buttonClicked(_ id: String) {
        switch id {
        case "IDC_BUTTON_PROF_CREATE": createProfile()
        case "IDC_BUTTON_PROF_RENAME": renameProfile()
        case "IDC_BUTTON_PROF_DELETE": deleteProfile()
        case "IDC_BUTTON_PROF_DEFSET":
            guard !refusesTooLongName() else { return }
            let index = selectedIndex
            setDefault(index)
            updateIni()
            selectedIndex = index
            page.setEnabled("IDC_BUTTON_PROF_DEFCLEAR", true)
        case "IDC_BUTTON_PROF_DEFCLEAR":
            let index = selectedIndex
            clearDefault()
            updateIni()
            selectedIndex = index
            page.setEnabled("IDC_BUTTON_PROF_DEFCLEAR", false)
        case "IDC_BUTTON_HELP":
            _ = HelpViewer.show(dialog: page.definition.dialog)
        case "IDOK":
            guard !refusesTooLongName() else { return }
            getData(start: true)
            finish(true)
        case "IDCANCEL":
            getData(start: false)
            finish(false)
        default:
            break
        }
    }

    /// 選んでいるプロファイルの名前が長すぎて使えない（前の版で作ったもの。1.0.2，卡死测试）：知らせて true
    private func refusesTooLongName() -> Bool {
        let index = selectedIndex
        guard index > 0, items.indices.contains(index), EditorCore.isProfileNameTooLong(Self.name(of: items[index]).name) else { return false }
        showResultError(.tooLong)
        return true
    }

    private func showResultError(_ result: ProfileNameResult) {
        let id: Int
        switch result {
        case .tooLong:	// 1.0.2（卡死测试）：設定ファイルのパスが長すぎて、使うと終了した
            Self.showError(L10n.tr("名前が長すぎます。もっと短い名前にしてください。", comment: "プロファイルマネージャ（Mac 版）"), window)
            return
        case .invalidChar: id = Str.errInvalidChar
        case .already: id = Str.errAlready
        case .fileExists: id = Str.errFile
        case .renameFailed: id = Str.errRename
        default: return
        }
        Self.showError(EditorCore.resourceString(id), window)
    }

    /// 新規作成（原版 CreateProf）
    func createProfile() {
        guard let text = InputDialog.run(title: EditorCore.resourceString(Str.newTitle), message: EditorCore.resourceString(Str.newMessage),
                                         maxLength: 259, parent: window), !text.isEmpty else { return }
        let check = EditorCore.checkProfileName(text, names: names, skipIndex: -1)
        guard check == .ok else {
            showResultError(check)
            return
        }
        items.append(text)
        let selected = selectedIndex
        updateIni()
        setData(selected)
    }

    /// 削除（原版 DeleteProf：一覧から消すだけ）
    func deleteProfile() {
        var index = selectedIndex
        guard index > 0, index < items.count else { return }
        items.remove(at: index)
        updateIni()
        if items.count <= index { index -= 1 }
        setData(index)
    }

    /// 名前変更（原版 RenameProf：設定フォルダーの名前も変える）
    func renameProfile() {
        let index = selectedIndex
        guard index > 0, index < items.count else { return }
        let (old, isDefault) = Self.name(of: items[index])
        guard let text = InputDialog.run(title: EditorCore.resourceString(Str.renameTitle),
                                         message: EditorCore.resourceString(Str.renameMessage),
                                         text: old, maxLength: 259, parent: window), !text.isEmpty, text != old else { return }
        let result = EditorCore.renameProfile(old, to: text, names: names, index: index)
        guard result == .ok else {
            showResultError(result)
            return
        }
        items[index] = text + (isDefault ? "*" : "")
        updateIni()
        setData(index)
    }

    /// デフォルトにする（原版 SetDefaultProf）
    func setDefault(_ index: Int) {
        clearDefault()
        guard items.indices.contains(index) else { return }
        items[index] = Self.name(of: items[index]).name + "*"
        list?.setRows(items.map { [$0] })
    }

    /// デフォルトをやめる（原版 ClearDefaultProf）
    func clearDefault() {
        items = items.map { Self.name(of: $0).name }
        let index = selectedIndex
        list?.setRows(items.map { [$0] })
        selectedIndex = index
    }

    // MARK: - 表示

    private func finish(_ ok: Bool) {
        result = ok
        if NSApp.modalWindow === window { NSApp.stopModal() }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        buttonClicked("IDCANCEL")	// [X] は閉じる
        return false
    }

    /// 原版 DoModal：「起動」なら true（profileName が選んだプロファイル）
    func runModal() -> Bool {
        if let hook = Self.runModalHook { return hook(self) }
        window.center()
        NSApp.activate(ignoringOtherApps: true)	// 起動のとき（まだ App が手前にない）
        window.makeKeyAndOrderFront(nil)
        NSApp.runModal(for: window)
        window.orderOut(nil)
        return result
    }

    // MARK: - 起動のとき（原版 CProcessFactory・CDlgProfileMgr::TrySelectProfile）

    /// 核心库の起動前に起動するプロファイルを決める。false：「閉じる」（App を終える）
    static func selectAtStartup(_ options: CommandLineOptions) -> Bool {
        let handed = ProfileHandoff.take()	// 引数があるときも、残さないように取り出しておく
        let argument = options.profileManager ? nil : options.profileName ?? handed
        if let name = EditorCore.selectStartupProfile(showManager: options.profileManager, profileArgument: argument) {
            EditorCore.profileName = name
            return true
        }
        guard let dialog = ProfileManagerDialog(), dialog.runModal() else { return false }
        EditorCore.profileName = dialog.profileName
        return true
    }

    /// 設定 > プロファイルマネージャ（F_PROFILEMGR。原版 Command_PROFILEMGR）
    static func showFromMenu() {
        guard let dialog = ProfileManagerDialog(), dialog.runModal() else { return }
        if dialog.profileName == EditorCore.profileName {
            // 同じプロファイル：この App で新しい窓口（原版は同じプロファイルの新しいエディタ）
            _ = try? NSDocumentController.shared.openUntitledDocumentAndDisplay(true)
        } else {
            launchApp(dialog.profileName)
        }
    }
}

/// もう一つ起動する App に、使うプロファイルの名前を渡す（第 8 次全面测试 C19）。
/// 設定フォルダーの小さいファイルに書き、起動した App が最初に 1 回だけ読んで消す
enum ProfileHandoff {
    static let fileName = "sakura_prof_start.txt"
    /// これより古いものは使わない（起動に失敗して残っていたとき、後のふつうの起動が別のプロファイルにならないように）
    static let lifetime: TimeInterval = 60

    static var file: URL {
        URL(fileURLWithPath: EditorCore.profileSettingsFilePath).deletingLastPathComponent().appendingPathComponent(fileName)
    }

    static func write(_ name: String) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(name.utf8).write(to: file, options: .atomic)
    }

    /// 渡された名前（(default) は空）。なければ nil。読んだら消す
    static func take(now: Date = Date()) -> String? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        let written = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        try? FileManager.default.removeItem(at: file)
        guard let written, abs(now.timeIntervalSince(written)) <= lifetime else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

extension NSApplication {
    /// 設定 > プロファイルマネージャ（F_PROFILEMGR）
    @objc func showProfileManager(_ sender: Any?) {
        ProfileManagerDialog.showFromMenu()
    }
}
