// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

final class AppDelegate: NSObject, NSApplicationDelegate {
    // 在打开文件、新建无题文档之前启动核心库和建立菜单
    func applicationWillFinishLaunching(_ notification: Notification) {
        // 自动界面测试时用临时的设置和剪贴板（UITesting.swift）
        LaunchTrace.mark("will_finish")
        LastWindowCheck.isBusy = {
            // 第 63 步：引数のファイルを開いている途中（文字コードの確認の窓口を閉じたときなど、まだ編集の窓口がない）も終わらない
            // 性能第 5 步：大きいファイルを読み込んでいる途中（まだ窓口がない）も終わらない
            SettingsImporter.shared.isImporting || SettingsResetter.shared.isResetting
                || LaunchOptions.openingCount != 0 || !LongOperationProgress.active.isEmpty
        }
        UITesting.prepare()
        AlertEscape.install()	// 第 7 次全面重测（S93）
        // Touch Bar を使わない（2026-12-01。原版にない機能）
        TouchBarDisabler.install()
        // 界面的语言：系统的语言设置里日文、英文、简体中文中最合适的（第 48 步）。核心库的字符串表也用这个语言
        EditorCore.uiLanguage = L10n.coreLanguage
        // 第 63 步：コマンドライン引数とプロファイル（核心库の起動前。原版 CProcessFactory::Create・TrySelectProfile）
        LaunchOptions.prepare()
        if !ProfileManagerDialog.selectAtStartup(LaunchOptions.current) {
            exit(0)	// プロファイルマネージャの「閉じる」：起動しない
        }
        // 第 8 次全面测试（D5）：続けて起動の途中で終わっていたら、設定を初期値にするか聞く
        if UITesting.checksFailedStarts { StartGuard.begin(asks: !LaunchOptions.current.grepStdout) }
        // 核心库：建立共通设置，读入 sakura.ini（第 24 步）
        LaunchTrace.mark("core_begin")
        if !EditorCore.startup() {
            NSLog("Sakura core startup failed")
        }
        LaunchTrace.mark("core_end")
        // 第 8 次全面测试（D4）：履歴・設定が変わったら、少しあとに書く
        if UITesting.savesSettings { SettingsSaver.start() }
        // 排版的文字宽度用 Core Text 测，字体与绘制相同（第 27 步）
        EditorCore.useCoreTextMeasurement()
        // 核心库のエラーメッセージ（コード変換の失敗など）を NSAlert で（第 58 步）
        EditorCore.setMessageBoxHandler { text, caption, type in
            EditorTextView.receiveCoreMessage(text, caption: caption, type: type) { EditorTextView.showCoreMessage($0, caption: $1, type: $2) }
        }
        // 以前的默认字体 Menlo 13 点被保存着时换回默认（2026-12-01）
        BundledFonts.register()	// 同梱の更紗黒体（ATSApplicationFontsPath で登録済みなら何もしない）
        EditorTextView.migrateOldDefaultFont()
        EditorCore.setLayoutFont(name: EditorTextView.fontName, size: EditorTextView.fontSize)
        LaunchTrace.mark("font_end")
        NSApp.mainMenu = MainMenuBuilder.build()
        LaunchTrace.mark("menu_end")
        // 共通設定 > メインメニュー を OK したら菜单栏を作り直す（第 41 步）
        NotificationCenter.default.addObserver(forName: MainMenuBuilder.mainMenuDidChangeNotification, object: nil, queue: .main) { _ in
            NSApp.mainMenu = MainMenuBuilder.build()
        }
        UITesting.prepareSettingsImport()
        UITesting.applyTestSettings()
        if UserDefaults.standard.string(forKey: "SakuraUITestingSettings") != nil {
            NotificationCenter.default.post(name: EditorTextView.commonSettingsDidChangeNotification, object: nil)
        }
        // 1.0.2：前回、保存の途中で終わったファイルを元に戻すか聞く（このあと開くファイルが、それかもしれない）
        if !LaunchOptions.current.grepStdout { SaveProtection.offerToRestore() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        LaunchTrace.mark("did_finish")
        NSApp.activate(ignoringOtherApps: true)
        DarkModeSetting.startObserving()	// 第 72 步（差異表 31）
        // 第 49 步：ヘルプメニューの検索欄でヘルプのキーワードも探す
        NSApp.registerUserInterfaceItemSearchHandler(HelpMenuSearch.shared)
        UITesting.openTestFileIfRequested()
        // 第 63 步：引数のファイルを開く・-GREPMODE・-DEBUGMODE・-M など（原版 CNormalProcess::InitializeProcess）
        LaunchOptions.opensTestFile = UITesting.opensTestFile
        LaunchOptions.finishLaunching()
        LaunchTrace.mark("did_finish_end")
        StartGuard.launched()
        // 性能测量（`-SakuraUITesting YES -SakuraPerfBench 场面`。PerfBench.swift）。普通启动时什么也不做
        PerfBench.startIfRequested()
    }

    // 界面测试打开测试用的文件时不另外开无题窗口（键盘输入要进那个文件的窗口）
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        LaunchOptions.shouldAppKitOpenUntitled(opens: !UITesting.opensTestFile && LaunchOptions.opensUntitledWindow && LaunchOptions.opensUntitledByAppKit)
    }

    // 原版在最后一个编辑窗口关闭时退出（不常驻任务托盘），这里保持一致。
    // 设置的导入途中（关闭所有窗口以后导入、重新启动）不结束（第 35 步）
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // 1.0.2：ファイルを開いている途中（進捗の小窗口が閉じてから編集の窓口が出るまでなど）も終わらない（LastWindowCheck.swift）
        LastWindowCheck.shouldTerminate()
    }

    /// 第 72 步（差異表 29）：サクラエディタの全終了（⌘Q・F_EXITALL）の確認（共通設定『全般』の「終了時の確認をする」bExitConfirm。
    /// 原版 CControlTray::TerminateApplication：編集の窓口があるときに STR_TRAY_EXITALL）
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // 性能第 5 步：読み込み・保存などの途中：取り消せるものは取り消して、終わってからもう一度終了する
        if LongOperationProgress.deferTerminateIfBusy() { return .terminateCancel }
        // 「閉じる」の保存の確認を取り消したあとの終了では、窓口が閉じても(無題)を残さない
        for controller in EditorWindowController.allControllers { controller.closingByCommand = false }
        guard EditorCore.isStarted, Ini.common.bool("bExitConfirm"),
              !EditorTextView.openDocuments().isEmpty else { return .terminateNow }
        return EditorTextView.confirmCloseAll(EditorCore.resourceString(34305)) ? .terminateNow : .terminateCancel
    }

    // macOS の窓口の復元：まとめて隠れているタブのファイルも（TabGroups.swift の HiddenTabs）
    func application(_ app: NSApplication, willEncodeRestorableState coder: NSCoder) { HiddenTabs.encode(with: coder) }
    func application(_ app: NSApplication, didDecodeRestorableState coder: NSCoder) { HiddenTabs.restore(from: coder) }

    // 原版在控制进程结束时写出 sakura.ini（导入了设置、重新启动之前不写出：核心库判断）
    func applicationWillTerminate(_ notification: Notification) {
        SettingsSaver.stop()	// ここで全部書く
        StartGuard.finished()
        if EditorCore.isStarted {
            DialogRectMemory.saveOpenDialogs()
            // 结束时还开着的文件也登记到「最近使ったファイル」（原版是每个窗口关闭时，第 31 步）
            // 設定をインポートした・初期設定に戻したあと（再起動の前）は履歴も書かない
            if !EditorCore.isSettingsImportPending {
                FavoriteDialog.current?.getData()	// 第 8 次全面测试（C2）：「履歴の管理」を開いたまま終了しても、チェックを書く
                for case let document as SakuraDocument in NSDocumentController.shared.documents {
                    document.addToRecent()
                }
                BookmarkStore.shared.pruneToRecentFiles()
            }
            // 设定只写出，不收拾：macOS 在这之后才关窗口，停靠的アウトライン收起来时正文重新排版、读设定（第 8 次全面重测 A1）
            EditorCore.prepareForExit(savingSettings: UITesting.savesSettings)
        }
    }

    // MARK: - ウィンドウ > 次のウィンドウ / 前のウィンドウ（F_NEXTWINDOW / F_PREVWINDOW）

    /// 按打开的顺序排列的编辑窗口（标签也算一个窗口，与原版的窗口一览相同）
    static func editorWindows() -> [NSWindow] {
        NSDocumentController.shared.documents.flatMap { $0.windowControllers.compactMap(\.window) }
    }

    @objc func activateNextWindow(_ sender: Any?) {
        activateWindow(offset: 1)
    }

    @objc func activatePreviousWindow(_ sender: Any?) {
        activateWindow(offset: -1)
    }

    private func activateWindow(offset: Int) {
        let windows = Self.editorWindows()
        // ヘルプなどが手前のときは、いちばん手前の編集の窓口から数える
        let front = NSApp.mainWindow.flatMap { main in windows.first { $0 === main } }
            ?? NSApp.orderedWindows.first { window in windows.contains { $0 === window } }
        guard let controller = (front ?? windows.first)?.windowController as? EditorWindowController else { return }
        TabGroup.activateNeighborWindow(of: controller, offset: offset)
    }
}
