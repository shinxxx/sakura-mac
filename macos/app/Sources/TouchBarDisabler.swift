// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import ObjectiveC

/// 不使用 Touch Bar（shin 2026-12-01 决定）。
///
/// 原版 Windows 没有这个功能，2023 年以后的新 Mac 也都没有 Touch Bar。Mac 版自己没有写 Touch Bar 的代码，
/// 但 AppKit 会自动给文字输入的部件（对话框的输入框用的 NSTextView 等）在 Touch Bar 上放候选词、表情符号、
/// 文字格式的按钮。这里在 App 启动时把这些全部关掉：
/// - 所有响应者（NSResponder 和自己实现了 Touch Bar 的子类，例如 NSTextView）的 `touchBar`・`makeTouchBar()` 一律返回 nil
/// - 菜单里不出现「Touch Bar 的自定义」
enum TouchBarDisabler {
    /// 已经换过（重复调用时不再换）
    private(set) static var installed = false

    /// 换掉的方法：Touch Bar 的取得和生成
    static let selectors: [Selector] = [#selector(getter: NSResponder.touchBar), #selector(NSResponder.makeTouchBar)]

    static func install() {
        NSApplication.shared.isAutomaticCustomizeTouchBarMenuItemEnabled = false
        guard !installed else { return }
        installed = true
        let none: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
        let imp = imp_implementationWithBlock(none)
        for cls in responderClasses() {
            replaceOwnMethods(cls, imp)
        }
    }

    /// NSResponder 和它的全部子类（含 AppKit 内部的类，例如字段编辑器）。
    /// 只看类的继承关系，不给类发消息（不触发 +initialize）
    static func responderClasses() -> [AnyClass] {
        let root: AnyClass = NSResponder.self
        var count: UInt32 = 0
        guard let list = objc_copyClassList(&count) else { return [root] }
        defer { free(UnsafeMutableRawPointer(list)) }
        var result: [AnyClass] = []
        for i in 0..<Int(count) {
            var cls: AnyClass? = list[i]
            while let current = cls {
                if current == root { result.append(list[i]); break }
                cls = class_getSuperclass(current)
            }
        }
        return result
    }

    /// 类自己（不是从父类继承来）有这些方法时才换。没覆盖的子类用父类的，父类已经换过
    private static func replaceOwnMethods(_ cls: AnyClass, _ imp: IMP) {
        var count: UInt32 = 0
        guard let methods = class_copyMethodList(cls, &count) else { return }
        defer { free(methods) }
        for i in 0..<Int(count) where selectors.contains(method_getName(methods[i])) {
            method_setImplementation(methods[i], imp)
        }
    }
}
