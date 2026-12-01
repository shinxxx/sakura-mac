// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 不使用 Touch Bar（shin 2026-12-01 决定）。
///
/// 原版 Windows 没有这个功能，2023 年以后的新 Mac 也都没有 Touch Bar。Mac 版自己没有写 Touch Bar 的代码，
/// 但 AppKit 会自动给文字输入的部件（对话框的输入框用的 NSTextView 等）在 Touch Bar 上放候选词、表情符号、
/// 文字格式的按钮。这里在 App 启动时把这些全部关掉：
/// - 所有响应者（NSResponder 和自己实现了 Touch Bar 的子类，例如 NSTextView）的 `touchBar`・`makeTouchBar()` 一律返回 nil。
///   换方法的部分在桥接层（TouchBarSupport.mm）用 Objective-C 写：Swift 里遍历全部的类会崩溃（见 EditorBridge.h）
/// - 菜单里不出现「Touch Bar 的自定义」
enum TouchBarDisabler {
    /// 换掉的方法：Touch Bar 的取得和生成
    static let selectors: [Selector] = [#selector(getter: NSResponder.touchBar), #selector(NSResponder.makeTouchBar)]

    static func install() {
        NSApplication.shared.isAutomaticCustomizeTouchBarMenuItemEnabled = false
        EditorTouchBar.disableAll()
    }

    /// NSResponder 和它全部子类的类名
    static func responderClassNames() -> [String] {
        EditorTouchBar.responderClassNames()
    }
}
