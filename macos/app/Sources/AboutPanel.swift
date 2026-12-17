// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit

/// バージョン情報（计划第 34 步。原版 CDlgAbout、IDD_ABOUT）。
///
/// 与原版的对话框相同的内容：图标、版本、原作者、版权、Project URL、说明（IDS_ABOUT_DESCRIPTION），
/// 「OK」和「情報をコピー」，另有 Mac 版的「ライセンス情報…」（第 51 步：第三方库的许可证，LicenseWindow.swift）。说明里加上 zlib 许可证的全文和「这是修改过的版本」的声明
/// （zlib 许可证第 2、3 条：修改过的版本要明确标出，许可证的声明不能去掉）。
/// App 菜单的「について」和ヘルプ > バージョン情報 都打开这里。
final class AboutPanel: NSObject, NSWindowDelegate {
    static let shared = AboutPanel()

    /// App 的名字（原版 STR_DLGABOUT_APPNAME 的位置：バージョン情報の 1 行目、メッセージの題）。
    /// 2026-12-17：自己的名字「Sakura Note」（Config/App.xcconfig 的 APP_DISPLAY_NAME）。原版的名字不用在 App 的名字里（App 审核指南 4.1(c)）
    static var appName: String { CommonSettingsPages.appName }
    /// 原版 S_COPYRIGHT（sakura_rc.rc2）
    static let copyright = "Copyright (C) 1998-2022  by Norio Nakatani & Collaborators"
    static var originalAuthor: String { L10n.tr("原作者: たけ(竹パンダ) さん", comment: "IDD_ABOUT") }
    /// Mac 版的署名（用户 2026-12-12 要求。原版的版权信息下面一行）
    static var macPortCredit: String { L10n.tr("macOS 版: shin", comment: "バージョン情報（Mac 版）：Mac 版の作者") }
    static let projectURL = URL(string: "https://sakura-editor.github.io/")!

    /// 版本的部分（原版 IDC_EDIT_VER。「情報をコピー」复制这一段）
    static var versionText: String { versionText(info: Bundle.main.infoDictionary ?? [:]) }

    static func versionText(info: [String: Any], timeZone: TimeZone = .current) -> String {
        let version = info["CFBundleShortVersionString"] as? String ?? "0"
        let build = info["CFBundleVersion"] as? String ?? "0"
        var lines = ["\(appName) Ver. \(version) (\(build))"]
        // 第 66 步（用户 2026-12-04 要求）：构建的日期时间和提交编号，一眼看出装的是不是最新版
        // （原版の Last Modified・GitHash の行にあたる。Scripts/stamp-build-info.sh が Info.plist に書く）
        lines.append(L10n.tr("ビルド", comment: "バージョン情報（Mac 版）") + ": " + buildDateText(info: info, timeZone: timeZone))
        lines.append(L10n.tr("コミット", comment: "バージョン情報（Mac 版）") + ": " + (info[commitKey] as? String ?? "?"))
        lines.append("")
        lines.append("      \(osVersion)")
        lines.append("      Architecture: arm64")	// 只支持 Apple 芯片（Config/App.xcconfig 的 ARCHS）
        return lines.joined(separator: "\n") + "\n"
    }

    /// Info.plist のキー（Scripts/stamp-build-info.sh）
    static let buildDateKey = "SakuraBuildDate"	//!< 构建的时刻（ISO 8601、UTC）
    static let commitKey = "SakuraCommit"		//!< 提交编号（短哈希。未提交的改动があれば「+」）

    /// 构建的时刻（ISO 8601）
    static func buildDate(info: [String: Any]) -> Date? {
        guard let text = info[buildDateKey] as? String else { return nil }
        return ISO8601DateFormatter().date(from: text)
    }

    /// 「2026-12-04 20:47」（这台 Mac 的时区）
    static func buildDateText(info: [String: Any], timeZone: TimeZone = .current) -> String {
        guard let date = buildDate(info: info) else { return "?" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    /// App の图标（AppIcon。2026-12-17 から自分で描いた图标：tools/icon/make_app_icon.py）。NSApp.applicationIconImage は界面测试などで
    /// 灰色の占位图标を返すことがある（同じ Bundle ID の App が LaunchServices に複数登録されているとき）ので、
    /// App の中の AppIcon を先に使う
    static var appIcon: NSImage {
        if let icon = NSImage(named: "AppIcon") { return icon }
        let path = Bundle.main.bundlePath
        if path.hasSuffix(".app") { return NSWorkspace.shared.icon(forFile: path) }
        return NSApp.applicationIconImage ?? NSImage()
    }

    /// 「macOS 27.0.1 (26A434)」：原版的 Compile Info 等の行と同じく、界面の語言によらない英数字だけ
    /// （operatingSystemVersionString は系统的语言で「バージョン」「版本」などが入る）
    static var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        var size = 0
        var build = ""
        if sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 1 {
            var buffer = [CChar](repeating: 0, count: size)
            if sysctlbyname("kern.osversion", &buffer, &size, nil, 0) == 0 { build = String(cString: buffer) }
        }
        return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" + (build.isEmpty ? "" : " (\(build))")
    }

    /// 说明的部分（原版 IDC_EDIT_ABOUT 的 IDS_ABOUT_DESCRIPTION），后面是修改版的声明和许可证
    static var descriptionText: String {
        let description = L10n.tr(
            "このソフトウェアは「テキストエディタ(共同開発版)」を改称したものです。\n商用・非商用を問わず無償で利用できますが、ソースコードの著作権は各箇所を記述した人が留保しています。\nこのソフトウェアは無保証です。\n",
            comment: "IDS_ABOUT_DESCRIPTION")
        let modified = L10n.tr(
            "このアプリはサクラエディタを macOS 用に移植・改変したものです。サクラエディタの公式版ではありません。\n",
            comment: "バージョン情報（Mac 版）")
        return description + "\n" + modified + "\n" + license
    }

    /// zlib 许可证（仓库的 LICENSE 文件）
    static let license = """
        zlib License

        Copyright (C) 2018-2022, Sakura Editor Organization

        This software is provided 'as-is', without any express or implied
        warranty.  In no event will the authors be held liable for any damages
        arising from the use of this software.

        Permission is granted to anyone to use this software for any purpose,
        including commercial applications, and to alter it and redistribute it
        freely, subject to the following restrictions:

        1. The origin of this software must not be misrepresented; you must not
           claim that you wrote the original software. If you use this software
           in a product, an acknowledgment in the product documentation would be
           appreciated but is not required.
        2. Altered source versions must be plainly marked as such, and must not be
           misrepresented as being the original software.
        3. This notice may not be removed or altered from any source distribution.

        """

    private(set) var window: NSPanel?

    /// 显示（已经显示时拿到前面）
    func show() {
        let panel = window ?? makePanel()
        window = panel
        panel.center()
        panel.makeKeyAndOrderFront(nil)
    }

    /// 情報をコピー：版本的部分放到剪贴板（原版 IDC_BUTTON_COPY）
    @objc func copyInfo(_ sender: Any?) {
        Self.pasteboard.clearContents()
        Self.pasteboard.setString(Self.versionText, forType: .string)
    }

    /// 剪贴板（单元测试换成别的）
    static var pasteboard: NSPasteboard = .general

    @objc func closePanel(_ sender: Any?) {
        window?.close()
    }

    /// ライセンス情報…（第 51 步）
    @objc func showLicenses(_ sender: Any?) {
        LicenseWindowController.shared.show()
    }

    /// URL を開く（既定のブラウザー。測試モードではブラウザーを開かずに記録する：UITesting.prepare）
    static var openURL: (URL) -> Void = { NSWorkspace.shared.open($0) }

    @objc private func openProjectURL(_ sender: Any?) {
        Self.openURL(Self.projectURL)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 500),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = L10n.tr("バージョン情報", comment: "IDD_ABOUT")
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.setAccessibilityIdentifier("about")

        let icon = NSImageView(image: Self.appIcon)
        icon.setAccessibilityIdentifier("aboutIcon")
        icon.imageScaling = .scaleProportionallyUpOrDown
        let version = NSTextField(wrappingLabelWithString: Self.versionText)
        version.isSelectable = true
        version.setAccessibilityIdentifier("version")
        let author = NSTextField(labelWithString: Self.originalAuthor)
        let copyright = NSTextField(labelWithString: Self.copyright)
        copyright.setAccessibilityIdentifier("aboutCopyright")
        copyright.identifier = NSUserInterfaceItemIdentifier("aboutCopyright")
        let credit = NSTextField(labelWithString: Self.macPortCredit)
        credit.setAccessibilityIdentifier("aboutMacPortCredit")
        credit.identifier = NSUserInterfaceItemIdentifier("aboutMacPortCredit")
        let urlCaption = NSTextField(labelWithString: "Project URL:")
        let urlButton = NSButton(title: Self.projectURL.absoluteString, target: self, action: #selector(openProjectURL(_:)))
        urlButton.isBordered = false
        urlButton.contentTintColor = .linkColor

        let scroll = DialogTextView.makeScrollable()	// Return で OK（原版 DEFPUSHBUTTON）
        if let text = scroll.documentView as? NSTextView {
            text.string = Self.descriptionText
            text.isEditable = false
            text.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            text.setAccessibilityIdentifier("description")
        }
        scroll.borderType = .bezelBorder

        let ok = NSButton(title: L10n.tr("OK", comment: "IDD_ABOUT"), target: self, action: #selector(closePanel(_:)))
        ok.keyEquivalent = "\r"
        ok.setAccessibilityIdentifier("aboutOK")
        let copy = NSButton(title: L10n.tr("情報をコピー(C)", comment: "IDD_ABOUT"), target: self, action: #selector(copyInfo(_:)))
        copy.setAccessibilityIdentifier("copyInfo")
        // 第 51 步：第三方库的许可证（LicenseWindow.swift）
        let licenses = NSButton(title: L10n.tr("ライセンス情報…", comment: "バージョン情報（Mac 版）"), target: self, action: #selector(showLicenses(_:)))
        licenses.setAccessibilityIdentifier("showLicenses")

        let urlRow = NSStackView(views: [urlCaption, urlButton])
        let info = NSStackView(views: [version, author, copyright, credit, urlRow])
        info.orientation = .vertical
        info.alignment = .leading
        info.spacing = 4
        let top = NSStackView(views: [icon, info])
        top.alignment = .top
        let buttons = NSStackView(views: [ok, copy, licenses])
        let all = NSStackView(views: [top, scroll, buttons])
        all.orientation = .vertical
        all.alignment = .centerX
        all.spacing = 12
        all.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        all.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(all)
        NSLayoutConstraint.activate([
            all.topAnchor.constraint(equalTo: content.topAnchor),
            all.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            all.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            all.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            icon.widthAnchor.constraint(equalToConstant: 48),
            icon.heightAnchor.constraint(equalToConstant: 48),
            top.widthAnchor.constraint(equalTo: all.widthAnchor, constant: -32),
            scroll.widthAnchor.constraint(equalTo: all.widthAnchor, constant: -32),
            scroll.heightAnchor.constraint(equalToConstant: 220),
        ])
        panel.contentView = content
        return panel
    }
}

extension NSApplication {
    /// バージョン情報（F_ABOUT）
    @objc func showSakuraAbout(_ sender: Any?) {
        AboutPanel.shared.show()
    }
}
