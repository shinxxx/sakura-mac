// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import XCTest

/// 共通設定の窓口の「すべて初期設定に戻す…」（Mac 版独有。SettingsReset.swift）的测试。
///
/// 对话框、关闭窗口、重新启动、核心库的恢复换成测试用的（SettingsResetter・SettingsImporter 的 static 钩子）。
/// sakura.ini 的全部的值恢复默认由核心库的测试（test-mac-reset.cpp）确认，真的点按钮到重新启动后是默认值由界面测试
/// （testResetAllSettings）确认；这里确认 App 的部分：按钮、步骤（确认 → 关闭窗口 → 恢复 → 重新启动）、
/// sakura.ini 以外的设置（App 的设置、文件的权限）也清掉。
final class SettingsResetTests: XCTestCase {
    private var savedConfirm: ((String) -> Bool)!
    private var savedShowError: ((String) -> Void)!
    private var savedResetCore: ((String) -> Bool)!
    private var savedDefaults: UserDefaults!
    private var savedNow: (() -> Date)!
    private var savedCloseAll: ((@escaping (Bool) -> Void) -> Void)!
    private var savedRelaunch: (() -> Void)!
    private var savedLanguage: String!
    private var defaults: UserDefaults!
    private let suiteName = "SettingsResetTests-\(UUID().uuidString)"

    // 各钩子被调用的记录
    private var confirmed: [String] = []
    private var errors: [String] = []
    private var coreBackups: [String] = []
    private var closeAllCount = 0
    private var relaunchCount = 0

    override func setUpWithError() throws {
        _ = TestCore.home
        _ = NSApplication.shared
        savedConfirm = SettingsResetter.confirm
        savedShowError = SettingsResetter.showError
        savedResetCore = SettingsResetter.resetCore
        savedDefaults = SettingsResetter.defaults
        savedNow = SettingsResetter.now
        savedCloseAll = SettingsImporter.closeAllDocuments
        savedRelaunch = SettingsImporter.relaunch
        savedLanguage = L10n.language
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        SettingsResetter.defaults = defaults
        SettingsResetter.confirm = { [unowned self] in confirmed.append($0); return true }
        SettingsResetter.showError = { [unowned self] in errors.append($0) }
        // 核心库是整个测试进程共用的：不真的删 sakura.ini（核心库的测试确认）
        SettingsResetter.resetCore = { [unowned self] in coreBackups.append($0); return true }
        SettingsImporter.closeAllDocuments = { [unowned self] completion in closeAllCount += 1; completion(true) }
        SettingsImporter.relaunch = { [unowned self] in relaunchCount += 1 }
    }

    override func tearDown() {
        SettingsResetter.confirm = savedConfirm
        SettingsResetter.showError = savedShowError
        SettingsResetter.resetCore = savedResetCore
        SettingsResetter.defaults = savedDefaults
        SettingsResetter.now = savedNow
        SettingsImporter.closeAllDocuments = savedCloseAll
        SettingsImporter.relaunch = savedRelaunch
        L10n.language = savedLanguage
        defaults.removePersistentDomain(forName: suiteName)
        CommonSettingsWindowController.shared?.cancel(nil)
    }

    /// App 的设置、文件的权限里放上东西
    private func fillAppState() throws {
        for key in SettingsResetter.appDefaultsKeys { defaults.set("x", forKey: key) }
        let file = TestCore.home.appendingPathComponent("reset-\(UUID().uuidString).txt")
        try "a\n".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertTrue(BookmarkStore.shared.remember(file))
        XCTAssertTrue(BookmarkStore.settingFiles.remember(file))
        XCTAssertTrue(FolderAccess.shared.store.remember(TestCore.home))
    }

    private func assertAppStateKept(file: StaticString = #filePath, line: UInt = #line) {
        for key in SettingsResetter.appDefaultsKeys {
            XCTAssertEqual(defaults.string(forKey: key), "x", key, file: file, line: line)
        }
        XCTAssertFalse(BookmarkStore.shared.paths.isEmpty, file: file, line: line)
        XCTAssertFalse(BookmarkStore.settingFiles.paths.isEmpty, file: file, line: line)
        XCTAssertFalse(FolderAccess.shared.store.paths.isEmpty, file: file, line: line)
    }

    // MARK: - 按钮

    /// 共通設定窗口左下、「?」的右边。三种语言都不截断、不和别的控件重叠
    func testButtonInCommonSettingsWindow() throws {
        let titles = ["ja": "すべて初期設定に戻す…", "en": "Restore All Defaults…", "zh-Hans": "全部恢复默认…"]
        for language in L10n.languages {
            L10n.language = language
            let controller = try XCTUnwrap(CommonSettingsWindowController(store: CommonSettingsTests.FakeStore()))
            let content = try XCTUnwrap(controller.window?.contentView)
            let button = controller.resetAllButton
            XCTAssertTrue(button.superview === content, language)
            XCTAssertEqual(button.title, titles[language], language)
            XCTAssertEqual(button.accessibilityIdentifier(), "CommonSettingsResetAll")
            XCTAssertTrue(button.target === SettingsResetter.shared)
            XCTAssertEqual(button.action, #selector(SettingsResetter.resetAllSettings(_:)))
            XCTAssertTrue(button.isEnabled)
            XCTAssertNotEqual(button.keyEquivalent, "\r", "Return 不会点到")

            // 文字放得下
            XCTAssertGreaterThanOrEqual(button.frame.width, button.intrinsicContentSize.width, language)
            XCTAssertGreaterThanOrEqual(button.frame.height, button.intrinsicContentSize.height - 1, language)
            // 在窗口里，「?」的右边，离 キャンセル・OK 远
            XCTAssertTrue(content.bounds.contains(button.frame), language)
            let buttons = content.subviews.compactMap { $0 as? NSButton }
            let help = try XCTUnwrap(buttons.first { $0.accessibilityIdentifier() == "CommonSettingsHelp" })
            let cancel = try XCTUnwrap(buttons.first { $0.accessibilityIdentifier() == "CommonSettingsCancel" })
            let ok = try XCTUnwrap(buttons.first { $0.accessibilityIdentifier() == "CommonSettingsOK" })
            XCTAssertGreaterThanOrEqual(button.frame.minX, help.frame.maxX + 4, language)
            XCTAssertEqual(button.frame.midY, cancel.frame.midY, accuracy: 1, language)
            XCTAssertLessThan(button.frame.maxX + 100, cancel.frame.minX, "\(language)：离 キャンセル 至少 100 点")
            XCTAssertLessThan(cancel.frame.maxX, ok.frame.maxX)
            // 不和任何别的控件重叠（页、列表、说明）
            for view in content.subviews where view !== button {
                XCTAssertFalse(view.frame.intersects(button.frame),
                               "\(language)：和 \(view.accessibilityIdentifier().isEmpty ? String(describing: type(of: view)) : view.accessibilityIdentifier()) 重叠")
            }
        }
    }

    /// タイプ別設定窗口没有这个按钮（恢复的是全部的设置，放在共通設定）
    func testNoButtonInTypeSettingsWindow() throws {
        let controller = try XCTUnwrap(TypeSettingsWindowController(store: CommonSettingsTests.FakeStore(), typeIndex: 0))
        let buttons = try XCTUnwrap(controller.window?.contentView).subviews.compactMap { $0 as? NSButton }
        XCTAssertFalse(buttons.contains { $0.action == #selector(SettingsResetter.resetAllSettings(_:)) })
    }

    // MARK: - 不恢复的情况

    /// 确认时取消：什么也不做
    func testCancelConfirmation() throws {
        try fillAppState()
        SettingsResetter.confirm = { [unowned self] in confirmed.append($0); return false }
        let resetter = SettingsResetter()
        resetter.resetAllSettings(nil)
        XCTAssertEqual(confirmed.count, 1)
        XCTAssertEqual(closeAllCount, 0)
        XCTAssertTrue(coreBackups.isEmpty)
        XCTAssertEqual(relaunchCount, 0)
        XCTAssertFalse(resetter.isResetting)
        assertAppStateKept()
    }

    /// 关闭窗口时取消（修改过的文件的确认里取消）：不恢复，可以再执行
    func testCancelWhileClosingWindows() throws {
        try fillAppState()
        SettingsImporter.closeAllDocuments = { [unowned self] completion in closeAllCount += 1; completion(false) }
        let resetter = SettingsResetter()
        resetter.resetAllSettings(nil)
        XCTAssertEqual(closeAllCount, 1)
        XCTAssertTrue(coreBackups.isEmpty)
        XCTAssertEqual(relaunchCount, 0)
        XCTAssertFalse(resetter.isResetting)
        assertAppStateKept()
        resetter.resetAllSettings(nil)
        XCTAssertEqual(confirmed.count, 2, "可以再执行")
    }

    /// 核心库恢复不了（备份做不了等）：错误的消息，App 的设置不动，不重新启动
    func testCoreFailure() throws {
        try fillAppState()
        SettingsResetter.resetCore = { [unowned self] in coreBackups.append($0); return false }
        let resetter = SettingsResetter()
        resetter.resetAllSettings(nil)
        XCTAssertEqual(coreBackups.count, 1)
        XCTAssertEqual(errors.count, 1)
        XCTAssertTrue(errors.first?.hasPrefix("設定を初期設定に戻せませんでした。") ?? false)
        XCTAssertTrue(errors.first?.contains(EditorCore.settingsFilePath) ?? false)
        XCTAssertEqual(relaunchCount, 0)
        XCTAssertFalse(resetter.isResetting)
        assertAppStateKept()
    }

    // MARK: - 恢复

    /// 确认 → 设置窗口和全部文档关闭 → 恢复（sakura.ini、App 的设置、文件的权限）→ 重新启动
    func testResetThenRelaunch() throws {
        try fillAppState()
        try Data().write(to: OpenFileRecords.fileURL)
        SettingsResetter.now = { Date(timeIntervalSince1970: 1_797_412_852) }
        CommonSettingsWindowController.show(page: 0)
        XCTAssertNotNil(CommonSettingsWindowController.shared)

        let resetter = SettingsResetter()
        var resettingWhileClosing = false
        SettingsImporter.closeAllDocuments = { [unowned self] completion in
            closeAllCount += 1
            resettingWhileClosing = resetter.isResetting
            XCTAssertNil(CommonSettingsWindowController.shared, "设置窗口先关掉")
            XCTAssertTrue(coreBackups.isEmpty, "窗口关闭以后才恢复")
            assertAppStateKept()
            completion(true)
        }
        resetter.resetAllSettings(nil)

        XCTAssertTrue(errors.isEmpty)
        XCTAssertEqual(closeAllCount, 1)
        XCTAssertTrue(resettingWhileClosing, "关闭窗口的途中最后一个窗口关闭也不结束 App")
        XCTAssertEqual(relaunchCount, 1)
        XCTAssertTrue(resetter.isResetting, "重新启动之前不能再执行")
        resetter.resetAllSettings(nil)
        XCTAssertEqual(confirmed.count, 1)

        // 备份：sakura.ini 的旁边，名字里有日期和时刻；确认里显示的就是这个
        XCTAssertEqual(coreBackups.count, 1)
        XCTAssertEqual(confirmed.first, coreBackups.first)
        let backup = try XCTUnwrap(coreBackups.first)
        XCTAssertTrue(backup.hasPrefix(EditorCore.settingsFilePath + ".before-reset-"), backup)
        let stamp = String(backup.dropFirst((EditorCore.settingsFilePath + ".before-reset-").count))
        XCTAssertNotNil(stamp.range(of: #"^\d{8}-\d{6}$"#, options: .regularExpression), stamp)

        // sakura.ini 以外的设置也清掉
        for key in SettingsResetter.appDefaultsKeys {
            XCTAssertNil(defaults.persistentDomain(forName: suiteName)?[key], key)	// App 自己的部分（object(forKey:) 也会读到系统全体的设定）
        }
        XCTAssertTrue(BookmarkStore.shared.paths.isEmpty)
        XCTAssertTrue(BookmarkStore.settingFiles.paths.isEmpty)
        XCTAssertTrue(FolderAccess.shared.store.paths.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: OpenFileRecords.fileURL.path), "上次开着的文件的位置")
        // 写到文件里的也是空的（重新启动后读的是文件）
        for store in [BookmarkStore.shared, BookmarkStore.settingFiles, FolderAccess.shared.store] {
            XCTAssertTrue(BookmarkStore(fileURL: store.fileURL).paths.isEmpty, store.fileURL.lastPathComponent)
        }
    }

    /// 备份的名字：同名的文件已经有时在后面加 -2、-3
    func testBackupPath() {
        let date = Date(timeIntervalSince1970: 0)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let base = "/a/sakura.ini.before-reset-" + formatter.string(from: date)
        XCTAssertEqual(SettingsResetter.backupPath(settingsPath: "/a/sakura.ini", date: date, exists: { _ in false }), base)
        XCTAssertEqual(SettingsResetter.backupPath(settingsPath: "/a/sakura.ini", date: date, exists: { $0 == base }), base + "-2")
        XCTAssertEqual(SettingsResetter.backupPath(settingsPath: "/a/sakura.ini", date: date, exists: { $0 == base || $0 == base + "-2" }), base + "-3")
    }

    // MARK: - 没有漏掉的设置

    /// Sources 里写进 UserDefaults 的项目全部在 appDefaultsKeys 里（以后加了新的 App 的设置而忘了在这里清掉时发现）
    func testEveryAppDefaultIsReset() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 50)
        let write = try NSRegularExpression(pattern: #"efaults[A-Za-z.]*\.set\([^\n]*forKey:\s*([A-Za-z_][A-Za-z0-9_.]*|"[^"]+")\s*\)"#)
        var written: [String: String] = [:]	// 项目 → 文件
        for file in files {
            let name = file.lastPathComponent
            // 测试・性能测量用的开关不是用户的设置
            if ["UITesting.swift", "PerfBench.swift", "PerfBenchMore.swift"].contains(name) { continue }
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in write.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                var key = String(text[try XCTUnwrap(Range(match.range(at: 1), in: text))])
                if key.hasPrefix("\"") {
                    key = String(key.dropFirst().dropLast())
                } else {
                    // 常量：在同一个文件里找它的值（`let fontNameKey = "EditorFontName"`）
                    let constant = key.split(separator: ".").last.map(String.init) ?? key
                    let definition = try NSRegularExpression(pattern: "\\b\(constant)\\s*=\\s*\"([^\"]+)\"")
                    let found = try XCTUnwrap(definition.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                                              "\(name)：找不到 \(key) 的值")
                    key = String(text[try XCTUnwrap(Range(found.range(at: 1), in: text))])
                }
                written[key] = name
            }
        }
        // 确实找到了现有的几项（正则没有失效）
        for key in ["EditorFontName", "EditorFontSize", "SakuraKeyScheme", "SakuraShowWindowMenuBar"] {
            XCTAssertNotNil(written[key], "\(key) 没有找到")
        }
        for (key, file) in written.sorted(by: { $0.key < $1.key }) {
            XCTAssertTrue(SettingsResetter.appDefaultsKeys.contains(key),
                          "\(file) 写进 UserDefaults 的 \(key) 不在 SettingsResetter.appDefaultsKeys 里：「すべて初期設定に戻す…」不会清掉它")
        }
    }
}
