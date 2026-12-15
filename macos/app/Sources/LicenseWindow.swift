// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit

/// App に含まれるソフトウェア（サクラエディタと第三方のライブラリ）とそのライセンス（计划第 51 步）。
///
/// 许可证的原文放在 Resources/Licenses/（仓库里的 LICENSE 和各子模块的许可证文件的副本。
/// 单元测试确认与原文件逐字节相同、链接进 App 的库都在这里）。
struct LicenseComponent {
    /// 识别用（界面测试按这个找行）
    let id: String
    let name: String
    let version: String
    let license: String
    let url: URL
    /// Resources/Licenses/ 里的文件
    let files: [String]
    /// 仓库里的原文件（相对仓库根目录。测试用）
    let upstream: [String]
    /// 链接进 App 的静态库（project.yml 的 OTHER_LDFLAGS 的 -l 名字。测试用）
    let libraries: [String]

    /// 说明（用途、选的许可证等）
    var note: String {
        switch id {
        case "sakura":
            return L10n.tr("このアプリはサクラエディタを macOS 用に移植・改変したものです。サクラエディタの公式版ではありません。\n", comment: "バージョン情報（Mac 版）")
        case "onigmo":
            return L10n.tr("正規表現エンジン。", comment: "ライセンス情報")
        case "bregonig":
            return L10n.tr("正規表現ライブラリ（BREGEXP 互換）。GNU General Public License と Artistic License のどちらかを選べるライセンスで、このアプリは Artistic License を選んでいます。ソースコードは変更せずに使っています（入手先は上の URL）。", comment: "ライセンス情報")
        case "sarasa":
            return L10n.tr("エディタの既定のフォント（更紗黒体 Mono の SC・J・TC。漢字の字形が大陸・日本・台湾向け）。フォントのファイルは変更せずに同梱しています。", comment: "ライセンス情報")
        case "cmigemo":
            return L10n.tr("Migemo 検索のエンジン。Migemo の辞書（SKK 辞書、GPL）は同梱していません。辞書は共通設定で指定したフォルダから読み込みます。", comment: "ライセンス情報")
        default:
            return ""
        }
    }

    static let all: [LicenseComponent] = [
        LicenseComponent(id: "sakura", name: "Sakura Editor", version: "", license: "zlib License",
                         url: URL(string: "https://github.com/sakura-editor/sakura")!,
                         files: ["SakuraEditor-LICENSE.txt"], upstream: ["LICENSE"], libraries: ["sakura_core_api", "sakura_core"]),
        LicenseComponent(id: "onigmo", name: "Onigmo", version: "6.2.0", license: "BSD 2-Clause License",
                         url: URL(string: "https://github.com/k-takata/Onigmo")!,
                         files: ["Onigmo-COPYING.txt"], upstream: ["externals/Onigmo/COPYING"], libraries: ["onigmo"]),
        LicenseComponent(id: "bregonig", name: "bregonig", version: "4.20", license: "Artistic License",
                         url: URL(string: "https://github.com/k-takata/bregonig")!,
                         files: ["bregonig-perl_license.txt", "bregonig-bsd_license.txt"],
                         upstream: ["externals/bregonig/perl_license.txt", "externals/bregonig/bsd_license.txt"], libraries: ["bregonig"]),
        LicenseComponent(id: "cmigemo", name: "C/Migemo", version: "1.3e", license: "MIT License",
                         url: URL(string: "https://github.com/koron/cmigemo")!,
                         files: ["cmigemo-LICENSE_MIT.txt"], upstream: ["externals/cmigemo/doc/LICENSE_MIT.txt"], libraries: ["cmigemo"]),
        LicenseComponent(id: "sarasa", name: "Sarasa Gothic", version: "1.0.44", license: "SIL Open Font License 1.1",
                         url: URL(string: "https://github.com/be5invis/Sarasa-Gothic")!,
                         files: ["SarasaGothic-LICENSE.txt"], upstream: ["macos/app/Resources/Fonts/LICENSE.txt"], libraries: []),
    ]

    /// 一覧に出す名前
    var title: String { version.isEmpty ? name : "\(name) \(version)" }

    /// 许可证文件的内容（没有 BOM）。找不到时 nil
    static func fileText(_ file: String) -> String? {
        guard let url = L10n.bundle.resourceURL?.appendingPathComponent("Licenses/\(file)"),
              var text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        return expandTabs(text.replacingOccurrences(of: "\r\n", with: "\n"))
    }

    /// タブを 8 桁ごとの空白に（原文の桁揃えを等幅で保つ）
    static func expandTabs(_ text: String) -> String {
        guard text.contains("\t") else { return text }
        return text.components(separatedBy: "\n").map { line -> String in
            var out = ""
            for ch in line {
                if ch == "\t" {
                    out += String(repeating: " ", count: 8 - out.count % 8)
                } else {
                    out.append(ch)
                }
            }
            return out
        }.joined(separator: "\n")
    }

    /// 原文の一番長い行の桁数（窓の幅はこれが折り返さずに入るようにする）
    static var longestLine: Int {
        all.flatMap(\.files).compactMap(fileText).flatMap { $0.components(separatedBy: "\n") }.map(\.count).max() ?? 80
    }

    /// 右側に出す文字：名前・ライセンス・URL・説明、そのあと許可证的原文
    var text: String {
        var lines = [title, license, url.absoluteString]
        if !note.isEmpty { lines += ["", note.trimmingCharacters(in: .newlines)] }
        var result = lines.joined(separator: "\n") + "\n"
        for file in files {
            result += "\n" + String(repeating: "-", count: 72) + "\n\n"
            result += Self.fileText(file) ?? String(format: L10n.tr("（%@ が見つかりません）", comment: "ライセンス情報"), file)
        }
        return result
    }
}

/// ライセンス情報の窓（バージョン情報の「ライセンス情報…」、App 菜单）。左が一覧、右が許可证的原文
final class LicenseWindowController: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    static let shared = LicenseWindowController()

    let components = LicenseComponent.all
    private(set) var window: NSWindow?
    private(set) var table: NSTableView?
    private(set) var textView: NSTextView?

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
    }

    /// 一覧で選んでいるもの
    var selectedIndex: Int {
        get { table?.selectedRow ?? -1 }
        set {
            table?.selectRowIndexes(IndexSet(integer: newValue), byExtendingSelection: false)
            showSelected()
        }
    }

    @objc func closeWindow(_ sender: Any?) {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        table = nil
        textView = nil
    }

    // MARK: - 一覧

    func numberOfRows(in tableView: NSTableView) -> Int { components.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let component = components[row]
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: component.title)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        let license = NSTextField(labelWithString: component.license)
        license.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        license.textColor = .secondaryLabelColor
        license.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        cell.addSubview(license)
        cell.textField = label
        cell.setAccessibilityIdentifier("license_\(component.id)")
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            label.topAnchor.constraint(equalTo: cell.topAnchor, constant: 3),
            license.leadingAnchor.constraint(equalTo: label.leadingAnchor),
            license.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            license.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 1),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        showSelected()
    }

    private func showSelected() {
        guard let textView, let index = table?.selectedRow, components.indices.contains(index) else { return }
        textView.string = components[index].text
        textView.scrollToBeginningOfDocument(nil)
    }

    // MARK: - 窓

    static let listWidth: CGFloat = 200
    static let rowHeight: CGFloat = 38
    static var textFont: NSFont { NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular) }
    static let textInset: CGFloat = 6
    /// 折り返さない行の長さの上限。これより長い行（更紗黒体の著作権表示の 1 行、118 字）は折り返す：窓が画面からはみ出さないように
    static let maxColumns = 80
    /// 右の文字の欄の幅：原文の一番長い行（と区切りの線）が折り返さずに入る幅（maxColumns まで）
    static var textWidth: CGFloat {
        let columns = CGFloat(min(max(LicenseComponent.longestLine, 72), maxColumns) + 2)
        let advance = ("0" as NSString).size(withAttributes: [.font: textFont]).width
        return ceil(columns * advance + textInset * 2 + 10 + NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy))
    }

    private func makeWindow() -> NSWindow {
        let width = 16 + Self.listWidth + 12 + Self.textWidth + 16
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 520),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L10n.tr("ライセンス情報", comment: "ライセンス情報")
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.identifier = NSUserInterfaceItemIdentifier("licenses")
        window.setAccessibilityIdentifier("licenses")
        window.contentMinSize = NSSize(width: width, height: 320)

        let table = NSTableView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = Self.rowHeight
        table.allowsEmptySelection = false
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityIdentifier("licenseList")
        let listScroll = NSScrollView()
        listScroll.documentView = table
        listScroll.hasVerticalScroller = true
        listScroll.borderType = .bezelBorder
        listScroll.translatesAutoresizingMaskIntoConstraints = false

        let textScroll = DialogTextView.makeScrollable()
        textScroll.borderType = .bezelBorder
        textScroll.translatesAutoresizingMaskIntoConstraints = false
        let text = textScroll.documentView as? NSTextView
        text?.isEditable = false
        text?.isSelectable = true
        text?.font = Self.textFont
        text?.textContainerInset = NSSize(width: Self.textInset, height: Self.textInset)
        text?.setAccessibilityIdentifier("licenseText")

        let ok = NSButton(title: L10n.tr("OK", comment: "IDD_ABOUT"), target: self, action: #selector(closeWindow(_:)))
        ok.keyEquivalent = "\r"
        ok.setAccessibilityIdentifier("licensesOK")
        ok.translatesAutoresizingMaskIntoConstraints = false

        // 第 4 次全面重测：Esc でも閉じる（ほかのダイアログと同じ）。見えない大きさ 0 のボタンに Esc を割り当てる
        let escape = NSButton(title: "", target: self, action: #selector(closeWindow(_:)))
        escape.keyEquivalent = "\u{1b}"
        escape.isBordered = false
        escape.refusesFirstResponder = true
        escape.frame = .zero
        escape.setAccessibilityElement(false)
        escape.identifier = NSUserInterfaceItemIdentifier("licensesEscape")

        let content = NSView()
        content.addSubview(escape)
        content.addSubview(listScroll)
        content.addSubview(textScroll)
        content.addSubview(ok)
        NSLayoutConstraint.activate([
            listScroll.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            listScroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            listScroll.widthAnchor.constraint(equalToConstant: Self.listWidth),
            listScroll.bottomAnchor.constraint(equalTo: ok.topAnchor, constant: -12),
            textScroll.topAnchor.constraint(equalTo: listScroll.topAnchor),
            textScroll.leadingAnchor.constraint(equalTo: listScroll.trailingAnchor, constant: 12),
            textScroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            textScroll.bottomAnchor.constraint(equalTo: listScroll.bottomAnchor),
            ok.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            ok.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            ok.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
        ])
        window.contentView = content
        self.table = table
        self.textView = text
        table.reloadData()
        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        showSelected()
        return window
    }
}

extension NSApplication {
    /// ライセンス情報（バージョン情報の「ライセンス情報…」、App 菜单）
    @objc func showSakuraLicenses(_ sender: Any?) {
        LicenseWindowController.shared.show()
    }
}
