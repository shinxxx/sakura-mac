// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 主菜单（第 34 步）。
///
/// 按原版的 MainMenu.ini（核心库的 EditorCore.mainMenu，共通設定 > メインメニュー）生成：
/// 顶层菜单、子菜单、分隔线的顺序和名字与原版相同。各项目的 tag 是功能编号，
/// 动作和快捷键按 CommandTable、KeyCommands。还没有移植的功能没有动作，自动变灰。
///
/// 与原版不同的地方（macOS 的规矩）：
/// - 最前面加 App 菜单（已确认的偏离项 1）
/// - 「ウィンドウ」的开头加「しまう」（⌘M）；「ウィンドウ一覧」的子菜单由 macOS 自动列出窗口（原版的 29001 ウィンドウリスト）
/// - 「設定」的最后加「Windows のキー割り当てを使う」（KeyScheme）和「Windows 版の設定をインポート…」（第 35 步）
/// - 菜单的「&」快捷字母（m_sKey）不显示
enum MainMenuBuilder {
    /// installingAppMenus：false 时不设 NSApp 的 windowsMenu・helpMenu・servicesMenu（测试只看菜单的内容时）
    static func build(installingAppMenus: Bool = true) -> NSMenu {
        installing = installingAppMenus
        defer { (installing, recentMenus) = (true, []) }
        let mainMenu = MainMenu()
        mainMenu.addItem(submenuItem(appMenu()))
        var stack: [NSMenu] = [mainMenu]		// stack[level] 是 level 这一层的项目放进去的菜单
        var skipDeeperThan: Int?				// 换成 Mac 的菜单的子菜单：原版的子项目不要
        for entry in EditorCore.mainMenu {
            let level = entry.level
            if let skip = skipDeeperThan {
                if level > skip { continue }
                skipDeeperThan = nil
            }
            guard level < stack.count else { continue }	// 层次跳了（MainMenu.ini 写错了）
            stack.removeSubrange((level + 1)...)
            let parent = stack[level]
            switch entry.type {
            case .submenu:
                let item = submenu(for: entry, level: level)
                parent.addItem(item)
                if let menu = item.submenu, !isReplaced(entry.command) {
                    stack.append(menu)
                } else {
                    skipDeeperThan = level
                }
            case .command:
                parent.addItem(level == 0 ? topCommandItem(entry) : commandItem(entry))
            case .separator:
                parent.addItem(.separator())
            case .special where level == 0:
                if let item = topSpecialItem(entry) { parent.addItem(item) }
            case .special:
                // 29001 ウィンドウリスト 由 macOS 列出；29005 登録済みマクロリスト は開くときに作る（第 45 步）；
                // 29004 カスタムメニューリスト も開くときに作る（第 62 步）；29006 プラグイン は Mac 版にない
                if entry.command == 29005 {
                    parent.delegate = UserMacroMenu.shared
                    // 第 67 步：登録済みマクロがないときは子菜单の項目を灰色に（原版 CheckFreeSubMenu）
                    if level > 0, let item = stack[level - 1].items.last(where: { $0.submenu === parent }) {
                        UserMacroMenu.shared.attach(to: item)
                    }
                }
                if entry.command == CustomMenus.Special.customMenuList {
                    parent.addItem(CustomMenuListUpdater.placeholder())
                    parent.delegate = CustomMenuListUpdater.shared
                }
            @unknown default:
                break
            }
        }
        applyKeyEquivalents(mainMenu)
        // 第 112 步：macOS が勝手に足す項目（原版にない）を外す
        for item in mainMenu.items where [MenuCode.file, MenuCode.edit].contains(item.tag) {
            if let menu = item.submenu { InjectedMenuItemFilter.shared.watch(menu) }
        }
        mainMenu.companions = recentMenus + [KeyEquivalentUpdater(mainMenu)]
        return mainMenu
    }

    /// キーの割り当てが変わったら、メニューの快捷键を付け直す。メニューが持つ（MainMenu.companions）：共通設定 > メインメニュー で
    /// OK を押すたびにメニューを作り直すので、前のメニューの分が残ると、そのたびに遅くなる（第 9 次全面测试 D42）
    private final class KeyEquivalentUpdater {
        private var tokens: [NSObjectProtocol] = []

        init(_ menu: NSMenu) {
            // 全面重测 4 の差 ④：Ctrl+F4・Alt+F4 のデフォルト機能はタブバーの設定で変わる（原版 GetDefFuncCode）ので、共通設定・まとめて表示が変わったときも
            for name in [KeyScheme.didChangeNotification, keyBindingsDidChangeNotification, WindowBarSettings.didChangeNotification,
                         EditorTextView.commonSettingsDidChangeNotification] {
                tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak menu] _ in
                    if let menu { applyKeyEquivalents(menu) }
                })
            }
        }

        deinit { tokens.forEach(NotificationCenter.default.removeObserver) }
    }

    /// 作っているメニューの「最近使った…」（build の間だけ。メニューができたら、メニューが持つ）
    private static var recentMenus: [RecentMenu] = []

    private static func recentItem(_ kind: RecentMenu.Kind, title: String? = nil, alwaysSubmenu: Bool = false) -> NSMenuItem {
        let recent = RecentMenu(kind: kind, title: title, alwaysSubmenu: alwaysSubmenu)
        recentMenus.append(recent)
        return recent.item
    }

    /// 共通設定 > キー割り当て を OK した（第 41 步）：菜单的快捷键按新的分配
    static let keyBindingsDidChangeNotification = Notification.Name("SakuraKeyBindingsDidChange")
    /// 共通設定 > メインメニュー を OK した（第 41 步）：菜单栏を作り直す（AppDelegate）
    static let mainMenuDidChangeNotification = Notification.Name("SakuraMainMenuDidChange")

    /// 原版的顶层菜单、子菜单的功能编号（Funccode_x.hsrc 的 F_*_TOPMENU 等）
    enum MenuCode {
        static let file = 34052, edit = 34053, settings = 34057, window = 34058, help = 34059
        static let recentFiles = 34006, recentFolders = 34007, windowList = 34060
    }

    /// 子项目由 Mac 的菜单做的子菜单
    private static var installing = true

    private static func isReplaced(_ code: Int) -> Bool {
        [MenuCode.recentFiles, MenuCode.recentFolders, MenuCode.windowList].contains(code)
    }

    private static func submenu(for entry: EditorMenuItem, level: Int) -> NSMenuItem {
        let title = RecentMenu.labelWithoutMnemonic(entry.name)
        let item: NSMenuItem
        switch entry.command {
        case MenuCode.recentFiles:
            // 第 31 步：最近使ったファイル（29002）
            item = recentItem(.files)
        case MenuCode.recentFolders:
            item = recentItem(.folders)
        case MenuCode.windowList:
            let menu = NSMenu(title: title)
            // 第 61 步：編集窓口は原版 WinListMenu と同じ「1 パス」で並べる（まとめて隠れているタブも。TabGroups.swift）
            menu.delegate = WindowListMenuUpdater.shared
            item = submenuItem(menu)
        default:
            let menu = NSMenu(title: title)
            item = submenuItem(menu)
            if level == 0 { decorateTopMenu(menu, code: entry.command) }
        }
        item.tag = entry.command
        return item
    }

    /// 顶层菜单的 Mac 的追加
    private static func decorateTopMenu(_ menu: NSMenu, code: Int) {
        switch code {
        case MenuCode.file:
            menu.delegate = FileMenuUpdater.shared	// 打开时更新历史的子菜单（第 31 步）
        case MenuCode.window:
            // 第 112 步（全面重测）：macOS が windowsMenu に足す「画面全体に表示」「移動とサイズ変更」・タブの項目は
            // トップの ウィンドウ メニューの最後に入れる（以前は ウィンドウ一覧 のサブメニューで、ファイルの一覧と混ざっていた）
            if installing { NSApp.windowsMenu = menu }
            menu.addItem(withTitle: L10n.tr("しまう", comment: "ウィンドウ > しまう（macOS）"),
                         action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
            menu.addItem(.separator())
        case MenuCode.help:
            if installing { NSApp.helpMenu = menu }
        default:
            break
        }
    }

    /// 第 8 次全面测试（C10）：最上位に直接置いた機能（原版 LayoutMainMenu の T_LEAF）。
    /// macOS のメニューバーは子菜单のない項目を出さないので、その機能だけの子菜单にする。
    /// 窓口の中のメニューバー（WindowMenuBarView）では原版と同じく、押すとすぐ実行する
    final class TopCommandMenu: NSMenu {
        var command: NSMenuItem? { items.first }
    }

    private static func topCommandItem(_ entry: EditorMenuItem) -> NSMenuItem {
        let command = commandItem(entry)
        let menu = TopCommandMenu(title: command.title)
        menu.addItem(command)
        let item = submenuItem(menu)
        item.tag = entry.command
        return item
    }

    /// 最上位に置いた特別機能（原版 LayoutMainMenu の T_SPECIAL：その名前の菜单）。プラグインは Mac 版にない
    private static func topSpecialItem(_ entry: EditorMenuItem) -> NSMenuItem? {
        typealias Special = CustomMenus.Special
        let title = RecentMenu.labelWithoutMnemonic(entry.name)
        let item: NSMenuItem
        switch entry.command {
        case Special.recentFiles, Special.recentFolders:
            item = recentItem(entry.command == Special.recentFiles ? .files : .folders, title: title, alwaysSubmenu: true)
        case Special.windowList, Special.customMenuList, Special.userMacroList:
            let menu = NSMenu(title: title)
            item = submenuItem(menu)
            switch entry.command {
            case Special.windowList:
                menu.delegate = WindowListMenuUpdater.shared
            case Special.customMenuList:
                menu.addItem(CustomMenuListUpdater.placeholder())
                menu.delegate = CustomMenuListUpdater.shared
            default:
                menu.delegate = UserMacroMenu.shared
            }
        default:
            return nil
        }
        item.tag = entry.command
        return item
    }

    /// メニューバーに項目を作る最上位の項目か（WindowMenuBarView が名前を同じ順で取る）
    static func makesTopItem(_ entry: EditorMenuItem) -> Bool {
        entry.level == 0 && !(entry.type == .special && entry.command == CustomMenus.Special.pluginList)
    }

    private static func commandItem(_ entry: EditorMenuItem) -> NSMenuItem {
        let item = NSMenuItem(title: RecentMenu.labelWithoutMnemonic(entry.name),
                              action: CommandTable.selector(for: entry.command), keyEquivalent: "")
        item.tag = entry.command
        return item
    }

    /// 设定的最后加的 Mac 版的项目（顶层菜单全部做好以后）
    private static func addSettingsExtras(_ mainMenu: NSMenu) {
        guard let settings = mainMenu.items.first(where: { $0.tag == MenuCode.settings })?.submenu,
              !settings.items.contains(where: { $0.action == #selector(KeySchemeToggle.toggleKeyScheme(_:)) }) else { return }
        settings.addItem(.separator())
        let toggle = NSMenuItem(title: L10n.tr("Windows のキー割り当てを使う", comment: "設定 > キーの方案（Mac 版）"),
                                action: #selector(KeySchemeToggle.toggleKeyScheme(_:)), keyEquivalent: "")
        toggle.target = KeySchemeToggle.shared
        settings.addItem(toggle)
        // 第 35 步：Windows 版的 sakura.ini 的导入
        let importItem = NSMenuItem(title: L10n.tr("Windows 版の設定をインポート…", comment: "設定 > 設定のインポート（Mac 版）"),
                                    action: #selector(SettingsImporter.importWindowsSettings(_:)), keyEquivalent: "")
        importItem.target = SettingsImporter.shared
        settings.addItem(importItem)
    }

    /// 全部的菜单项按现在的方案设快捷键（方案改变时重新设）
    static func applyKeyEquivalents(_ menu: NSMenu) {
        if menu.supermenu == nil { addSettingsExtras(menu) }
        for item in menu.items {
            if let submenu = item.submenu {
                applyKeyEquivalents(submenu)
            } else if item.tag > 0 && item.target == nil {
                if let key = KeyCommands.menuKeyEquivalent(for: item.tag) {
                    item.keyEquivalent = key.key
                    item.keyEquivalentModifierMask = key.modifiers
                } else {
                    item.keyEquivalent = ""
                    item.keyEquivalentModifierMask = []
                }
            }
        }
    }

    /// App 菜单：macOS 必备，原版没有（已确认的偏离项 1）。
    private static func appMenu() -> NSMenu {
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Sakura Note"
        let menu = NSMenu(title: name)
        menu.addItem(withTitle: String(format: L10n.tr("%@ について", comment: "App 菜单（macOS）"), name), action: #selector(NSApplication.showSakuraAbout(_:)), keyEquivalent: "")	// 原版のバージョン情報
        menu.addItem(withTitle: L10n.tr("ライセンス情報…", comment: "バージョン情報（Mac 版）"), action: #selector(NSApplication.showSakuraLicenses(_:)), keyEquivalent: "")	// 第 51 步：第三方库的许可证
        menu.addItem(.separator())
        // 共通設定（第 39 步：CommonSettingsWindow.swift。与 設定 > 共通設定 相同，打开上次的页）。
        // tag 不设功能编号：⌘, 是 macOS 的设置的键，不按键位方案换
        let settings = NSMenuItem(title: L10n.tr("設定…", comment: "App 菜单（macOS）"),
                                  action: #selector(NSApplication.showCommonSettings(_:)), keyEquivalent: ",")
        menu.addItem(settings)
        menu.addItem(.separator())
        let services = NSMenuItem(title: L10n.tr("サービス", comment: "App 菜单（macOS）"), action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(title: L10n.tr("サービス", comment: "App 菜单（macOS）"))
        services.submenu = servicesMenu
        if installing { NSApp.servicesMenu = servicesMenu }
        menu.addItem(services)
        menu.addItem(.separator())
        menu.addItem(withTitle: String(format: L10n.tr("%@ を隠す", comment: "App 菜单（macOS）"), name), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: L10n.tr("ほかを隠す", comment: "App 菜单（macOS）"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(hideOthers)
        menu.addItem(withTitle: L10n.tr("すべてを表示", comment: "App 菜单（macOS）"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: String(format: L10n.tr("%@ を終了", comment: "App 菜单（macOS）"), name), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    private static func submenuItem(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

/// 菜单栏的菜单。文字のキーだけ（⌘・⌃・⌥・fn なし）ではメニューの項目を実行しない（1.0.2，卡死测试）。
///
/// アウトライン・印刷プレビューなど、文字を打てない所で文字のキーを押すと、AppKit はそのキーをメニューのキーと比べる。このとき fn（🌐）が
/// 違っていても一致とみなすので、macOS が「編集」メニューに足す「絵文字と記号」（🌐E）が E だけで、「音声入力を開始…」（🌐D）が D だけで動いた
final class MainMenu: NSMenu {
    /// メニューがなくなるまで残すもの（MainMenuBuilder.build）
    var companions: [AnyObject] = []

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        !Self.isPlainCharacter(event) && super.performKeyEquivalent(with: event)
    }

    /// 修飾キー（⇧ は別）を押していない、文字のキーか。機能キー・矢印等（U+F700〜F8FF）と、Tab・Return・Esc 等の制御文字は文字ではない
    static func isPlainCharacter(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.modifierFlags.isDisjoint(with: [.command, .control, .option, .function]),
              let c = event.charactersIgnoringModifiers?.unicodeScalars.first?.value else { return false }
        return c >= 0x20 && c != 0x7F && !(0xF700...0xF8FF).contains(c)
    }
}

/// 設定 >「Windows のキー割り当てを使う」：打勾时用原版的 Windows 键位（⌃ 是 Ctrl），否则 ⌘ 当作 Ctrl
final class KeySchemeToggle: NSObject, NSMenuItemValidation {
    static let shared = KeySchemeToggle()

    @objc func toggleKeyScheme(_ sender: Any?) {
        KeyScheme.current = KeyScheme.current == .mac ? .windows : .mac
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.state = KeyScheme.current == .windows ? .on : .off
        return true
    }
}

/// 第 112 步（全面重测）：macOS が ファイル・編集 メニューに自分で足す項目を外す。原版になく、サクラの項目と重なるか使えないもの：
/// - ファイル：「最近使った項目を開く」（NSDocumentController。サクラの「最近使ったファイル」と重なる）・「すべてを閉じる」
/// - 編集：「自動入力」（連絡先・パスワード・クレジットカード。押すと Touch ID を求められる）・「音声入力を開始…」
/// 「絵文字と記号」は文字の入力に使えるので残す。サクラが作った項目は作ったときに覚えておき、それ以外を外す。
/// 「音声入力を開始…」は、キーを押したときなど、外したあとにまた足されることがあるので、AppKit に足させない
/// （EditorTextView.registerInputDefaults の NSDisabledDictationMenuItem。1.0.2）
final class InjectedMenuItemFilter: NSObject {
    static let shared = InjectedMenuItemFilter()
    /// 残す macOS の項目
    static let kept: Set<Selector> = [#selector(NSApplication.orderFrontCharacterPalette(_:))]
    /// 見張るメニューとサクラの項目。メニューは弱く持ち、=== で比べる（作り直したメニューの番地が別のメニューに使い回されても取り違えない）
    private final class Watched {
        weak var menu: NSMenu?
        var mine: Set<ObjectIdentifier>
        init(_ menu: NSMenu) { self.menu = menu; mine = Set(menu.items.map(ObjectIdentifier.init)) }
    }
    private var watched: [Watched] = []
    private var observer: NSObjectProtocol?

    func watch(_ menu: NSMenu) {
        watched.removeAll { $0.menu == nil || $0.menu === menu }
        watched.append(Watched(menu))
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: NSMenu.didAddItemNotification, object: nil, queue: .main) { [weak self] note in
                guard let menu = note.object as? NSMenu else { return }
                // 足している途中で消さない
                DispatchQueue.main.async { self?.prune(menu) }
            }
        }
        prune(menu)
    }

    /// サクラがあとから足す項目（カスタムメニューリストなど）を覚える
    func adopt(_ items: [NSMenuItem], in menu: NSMenu) {
        guard let entry = watched.first(where: { $0.menu === menu }) else { return }
        entry.mine.formUnion(items.map(ObjectIdentifier.init))
    }

    /// 覚えていない項目を外す。テストからも呼ぶ
    func prune(_ menu: NSMenu) {
        guard let mine = watched.first(where: { $0.menu === menu })?.mine else { return }
        for item in menu.items where !mine.contains(ObjectIdentifier(item)) {
            if let action = item.action, Self.kept.contains(action) { continue }
            if item.tag != 0 { continue }	// サクラの機能番号を持つ項目（macOS の項目は 0）
            if item.isSeparatorItem, let next = menu.items.drop(while: { $0 !== item }).dropFirst().first,
               let action = next.action, Self.kept.contains(action) { continue }	// 残す項目の前の区切り
            menu.removeItem(item)
        }
        // 最後に残った区切りは外す（サクラの区切りは残す）
        while let last = menu.items.last, last.isSeparatorItem, !mine.contains(ObjectIdentifier(last)) {
            menu.removeItem(last)
        }
    }
}
