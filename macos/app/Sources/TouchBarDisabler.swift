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
    ///
    /// 只用 Objective-C 运行时的 C 函数看继承关系，不给类发消息。类的一览先当作裸指针读：
    /// 直接用 Swift 的 AnyClass 读 objc_copyClassList 的结果时，Swift 会检查每个类，
    /// 遇到不正常的类（系统里的私有类）就停下（2026-12-01 第一版在 App 启动时崩溃：EXC_BREAKPOINT）
    static func responderClasses() -> [AnyClass] {
        let root = unsafeBitCast(NSResponder.self as AnyClass, to: UnsafeRawPointer.self)
        var count: UInt32 = 0
        guard let list = objc_copyClassList(&count) else { return [NSResponder.self] }
        let raw = UnsafeMutableRawPointer(list)
        defer { free(raw) }
        let pointers = UnsafeBufferPointer(start: raw.assumingMemoryBound(to: UnsafeRawPointer.self), count: Int(count))
        var result: [AnyClass] = []
        for pointer in pointers {
            var current: UnsafeRawPointer? = pointer
            while let p = current {
                if p == root {
                    result.append(unsafeBitCast(pointer, to: AnyClass.self))
                    break
                }
                current = class_getSuperclass(unsafeBitCast(p, to: AnyClass.self)).map { unsafeBitCast($0, to: UnsafeRawPointer.self) }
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
