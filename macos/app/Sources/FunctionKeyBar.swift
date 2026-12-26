// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// ファンクションキー（计划第 63 步。原版 func/CFuncKeyWnd.cpp と CEditWnd::OnSize の並び）。
///
/// - F1〜F12 の 12 個のボタン。文字は今押している Shift・Ctrl・Alt と F1〜F12 に割り当てた機能の名前（原版 CKeyBind::GetFuncCode・
///   Funccode2Name）。割り当てがないボタンは空で押せない。Mac 版の Ctrl は今のキー割り当ての方式に合わせる（Mac 方式は ⌘、Windows 方式は control）。
/// - ボタンの幅は原版 CalcButtonSize：(幅 − 12 − グループの間の数 × 12) ÷ 12。m_nFUNCKEYWND_GroupNum 個ごとに 12 の隙間
///   （1〜12 以外は 4）。ボタンの間は 1。原版の右端のサイズボックスの分は Mac の窓口の角の分として残す。
/// - 0.1 秒ごとに修飾キーを調べて文字を変え、0.3 秒ごとに使えるかを調べる（原版のタイマー：TIMER_TIMEOUT 100、TIMER_CHECKFUNCENABLE 300）。
///   窓口がアクティブでないときは調べない（原版 OnTimer の GetActiveWindow）。
/// - 押すとその機能を実行して編集画面にフォーカスを戻す（原版 OnCommand）。
/// - 表示するかは共通設定「ファンクションキーを表示する」（bDispFUNCKEYWND）と 設定 > ファンクションキーの表示（F_SHOWFUNCKEY）、
///   位置は「上」「下」（nFUNCKEYWND_Place。上はツールバーの下、下はステータスバーの上。原版と同じ）
final class FunctionKeyBarView: NSView, WindowBarSizing {
    static let settingKey = "bDispFUNCKEYWND"
    static let buttonCount = 12
    /// 高さ（原版 SM_CYMENU）
    static let height: CGFloat = 22
    /// グループの間の隙間（原版 12）
    static let groupGap: CGFloat = 12
    /// 右端の空き（原版のサイズボックスの分）
    static let rightMargin: CGFloat = 12

    weak var textView: EditorTextView?
    private(set) var buttons: [NSButton] = []
    /// 今のボタンの機能（原版 m_nFuncCodeArr）
    private(set) var codes: [Int] = Array(repeating: -1, count: buttonCount)
    /// 今の修飾キー（原版 m_nCurrentKeyState。-1 は未取得）
    private(set) var currentModifiers: Int = -1
    private var timer: Timer?
    private var tick = 0
    /// 使えるかを調べるのは何回に 1 回か（原版の TIMER_CHECKFUNCENABLE 300 ÷ TIMER_TIMEOUT 100）
    private static let enabledCheckInterval = 3

    /// 修飾キーの状態を返す（単体テストで差し替える）
    static var currentModifierFlags: () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }

    /// グループのボタンの数（原版 m_nFUNCKEYWND_GroupNum。1〜12 以外は 4）
    static var groupNum: Int {
        let n = Ini.common.int("nFUNCKEYWND_GroupNum", default: 4)
        return (1...12).contains(n) ? n : 4
    }

    /// 位置：下（原版 m_nFUNCKEYWND_Place 1）
    static var atBottom: Bool {
        Ini.common.bool("nFUNCKEYWND_Place", default: true)
    }

    let groupNum: Int

    override init(frame frameRect: NSRect) {
        groupNum = Self.groupNum
        super.init(frame: NSRect(x: frameRect.minX, y: frameRect.minY, width: frameRect.width, height: Self.height))
        setAccessibilityElement(true)	// ふつうの NSView はアクセシビリティの要素にならない（界面测试で見つけるため）
        setAccessibilityRole(.group)
        setAccessibilityIdentifier("functionKeyBar")
        for i in 0..<Self.buttonCount {
            let button = NSButton(title: "", target: self, action: #selector(buttonPressed(_:)))
            button.bezelStyle = .smallSquare
            button.setButtonType(.momentaryPushIn)
            button.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            button.lineBreakMode = .byTruncatingTail
            button.cell?.lineBreakMode = .byTruncatingTail
            button.tag = i
            button.isEnabled = false
            button.refusesFirstResponder = true
            button.setAccessibilityIdentifier("functionKey.F\(i + 1)")
            addSubview(button)
            buttons.append(button)
        }
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        timer?.invalidate()
    }

    override var isFlipped: Bool { true }

    func fittingHeight(forWidth width: CGFloat) -> CGFloat { Self.height }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.removeObserver(self, name: name, object: nil)
            if let window { center.addObserver(self, selector: #selector(keyWindowChanged(_:)), name: name, object: window) }
        }
        watchModifiers(window?.isKeyWindow == true)
        if window != nil { update() }
    }

    @objc private func keyWindowChanged(_ notification: Notification) {
        watchModifiers(notification.name == NSWindow.didBecomeKeyNotification)
    }

    /// 修飾キーを調べているか（単体テスト用）
    var isWatchingModifiers: Bool { timer != nil }

    /// 100 ミリ秒ごとに調べ始める・やめる（原版 Timer_ONOFF）。窓口がアクティブな間だけ：原版の OnTimer もアクティブでない窓口では
    /// 何もしないが、タイマーが動いているだけで、開いている窓口（隠れているタブも）の数だけ 1 秒に 10 回 CPU が起きていた。
    /// 始めるときはすぐ新しくする（アクティブでない間に押した・離したキー、使えるかどうか）
    private func watchModifiers(_ on: Bool) {
        guard on != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard on else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.timerFired() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick = Self.enabledCheckInterval
        update()
    }

    /// ボタンの幅（原版 CalcButtonSize）
    static func buttonWidth(forWidth width: CGFloat, groupNum: Int) -> CGFloat {
        let groups = (buttonCount + groupNum - 1) / groupNum
        let w = (width - rightMargin - CGFloat(groups - 1) * groupGap) / CGFloat(buttonCount)
        return max(0, floor(w))
    }

    /// ボタンの位置（原版 OnSize：左 1、ボタンの間 1、グループの間 12）
    static func buttonFrames(forWidth width: CGFloat, groupNum: Int) -> [NSRect] {
        let w = buttonWidth(forWidth: width, groupNum: groupNum)
        var x: CGFloat = 1
        var frames: [NSRect] = []
        for i in 0..<buttonCount {
            if i > 0 && i % groupNum == 0 { x += groupGap }
            frames.append(NSRect(x: x, y: 1, width: max(0, w - 1), height: height - 2))
            x += w
        }
        return frames
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        layoutButtons()
    }

    override func layout() {
        super.layout()
        layoutButtons()
    }

    private func layoutButtons() {
        for (button, frame) in zip(buttons, Self.buttonFrames(forWidth: bounds.width, groupNum: groupNum)) {
            button.frame = frame
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        // 編集画面との境目
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: Self.atBottom ? 0 : bounds.height - 1, width: bounds.width, height: 1).fill()
    }

    /// 今の修飾キー（原版 getCtrlKeyState：Shift 1、Ctrl 2、Alt 4）
    static func modifierState(_ flags: NSEvent.ModifierFlags, scheme: KeyScheme = .current) -> Int {
        var n = 0
        if flags.contains(.shift) { n |= 1 }
        switch scheme {
        case .mac: if flags.contains(.command) { n |= 2 }
        case .windows: if flags.contains(.control) { n |= 2 }
        }
        if flags.contains(.option) { n |= 4 }
        return n
    }

    /// F1〜F12（VK_F1 = 0x70）と修飾キーに割り当てた機能（原版 CKeyBind::GetFuncCode）
    static func command(forKey index: Int, modifiers: Int) -> Int {
        KeyCommands.command(for: KeyStroke(0x70 + index, EditorKeyModifiers(rawValue: UInt(modifiers))))
    }

    private func timerFired() {
        guard window?.isKeyWindow == true else { return }	// 原版：窓口がアクティブでないときは何もしない
        update()
    }

    /// 文字と使えるかを新しくする（原版 OnTimer）
    func update(force: Bool = false) {
        let mods = Self.modifierState(Self.currentModifierFlags())
        let changed = mods != currentModifiers || force
        if changed {
            for i in 0..<Self.buttonCount {
                let code = Self.command(forKey: i, modifiers: mods)
                if code != codes[i] || force {
                    codes[i] = code
                    buttons[i].title = code == 0 ? "" : RecentMenu.labelWithoutMnemonic(EditorCore.name(ofCommand: code))
                    buttons[i].toolTip = buttons[i].title.isEmpty ? nil : buttons[i].title
                }
            }
        }
        tick += 1
        if tick >= Self.enabledCheckInterval || changed {
            tick = 0
            for i in 0..<Self.buttonCount {
                buttons[i].isEnabled = codes[i] != 0 && CommandTable.validate(codes[i], from: textView).enabled
            }
        }
        currentModifiers = mods
    }

    /// 押したとき（原版 OnCommand）：機能を実行して編集画面にフォーカスを戻す
    @objc private func buttonPressed(_ sender: NSButton) {
        let i = sender.tag
        guard (0..<Self.buttonCount).contains(i), let textView else { return }
        if codes[i] != 0 { CommandTable.perform(codes[i], from: textView) }
        textView.window?.makeFirstResponder(textView)
    }
}
