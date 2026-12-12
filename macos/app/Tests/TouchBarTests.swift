// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge
import ObjectiveC
import XCTest

/// 不使用 Touch Bar（2026-12-01。TouchBarDisabler.swift）
final class TouchBarTests: XCTestCase {
    override func setUp() {
        super.setUp()
        TouchBarDisabler.install()
    }

    /// AppKit 自己覆盖了 touchBar・makeTouchBar 的类（NSTextView 等）也在换的范围里
    func testResponderClassesIncludeAppKitTextClasses() {
        let classes = TouchBarDisabler.responderClassNames()
        for name in ["NSResponder", "NSView", "NSTextView", "NSTextField", "NSWindow", "NSApplication"] {
            XCTAssertTrue(classes.contains(name), name)
        }
        XCTAssertFalse(classes.contains("NSObject"))
        XCTAssertFalse(classes.contains("NSString"))
        // NSTextView 本来自己生成 Touch Bar（文字格式、候选词、表情符号）：换掉的对象里确实有它自己的方法
        XCTAssertTrue(ownSelectors(NSTextView.self).contains(where: { TouchBarDisabler.selectors.contains($0) }),
                      "NSTextView 没有自己的 touchBar/makeTouchBar：测试没有意义了")
    }

    /// 性能第 6 步：只找 NSResponder 的子类的新做法，换掉的对象（自己有 touchBar・makeTouchBar 的类）和
    /// 「全部的类一个一个看」的旧做法一样
    func testFastEnumerationFindsTheSameMethodOwners() {
        let fast = Set(EditorTouchBar.methodOwnerNames(byFullList: false))
        let full = Set(EditorTouchBar.methodOwnerNames(byFullList: true))
        XCTAssertTrue(fast.contains("NSTextView"))
        XCTAssertTrue(fast.contains("NSTextField"))
        XCTAssertEqual(fast.subtracting(full).sorted(), [])
        // 旧做法多找到的只有 SwiftUI 的泛型的实例（NSHostingView<某个 SwiftUI 画面>。名字以 _TtG 开头）：
        // 这种类是用到时才一个一个做出来的，旧做法也只碰巧换到启动时已经有的那一个（系统的摘要动画用的），
        // 本 App 不用 SwiftUI 的画面，换不换都不会出现 Touch Bar
        XCTAssertEqual(full.subtracting(fast).filter { !$0.hasPrefix("_TtG") }.sorted(), [])
        // 类的一览：新做法找不到的只有运行中才做出来的 Swift 的类（泛型的实例等），没有 AppKit 自己的类
        let names = Set(TouchBarDisabler.responderClassNames())
        let missing = Set(EditorTouchBar.responderClassNamesByFullList()).subtracting(names)
        XCTAssertGreaterThan(names.count, 500)
        XCTAssertEqual(missing.filter { $0.hasPrefix("NS") || $0.hasPrefix("_NS") }.sorted(), [])
    }

    /// 文字输入的部件不在 Touch Bar 上放任何东西
    func testTextViewHasNoTouchBar() {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        XCTAssertNil(textView.makeTouchBar())
        XCTAssertNil(textView.touchBar)
        textView.touchBar = NSTouchBar()
        XCTAssertNil(textView.touchBar, "明确设置了也不显示")
    }

    /// 对话框的输入框：编辑时用窗口的字段编辑器（NSTextView）
    func testFieldEditorHasNoTouchBar() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        let field = NSTextField(frame: NSRect(x: 10, y: 10, width: 200, height: 24))
        window.contentView?.addSubview(field)
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = window.fieldEditor(true, for: field)
        XCTAssertNotNil(editor)
        XCTAssertNil(editor?.touchBar)
        XCTAssertNil(field.touchBar)
        XCTAssertNil(window.touchBar)
        let search = NSSearchField(frame: NSRect(x: 10, y: 40, width: 200, height: 24))
        window.contentView?.addSubview(search)
        XCTAssertTrue(window.makeFirstResponder(search))
        XCTAssertNil(window.fieldEditor(true, for: search)?.touchBar)
        XCTAssertNil(search.touchBar)
    }

    /// 编辑画面（自绘的 NSView）和窗口、App
    func testEditorViewWindowAndAppHaveNoTouchBar() throws {
        _ = TestCore.home
        let view = EditorTextView(document: try XCTUnwrap(EditorDocument()))
        XCTAssertNil(view.touchBar)
        XCTAssertNil(view.makeTouchBar())
        XCTAssertNil(NSApplication.shared.touchBar)
        XCTAssertNil(NSColorPanel.shared.touchBar)
    }

    /// 菜单里不出现「Touch Bar 的自定义」
    func testNoCustomizeTouchBarMenuItem() {
        XCTAssertFalse(NSApplication.shared.isAutomaticCustomizeTouchBarMenuItemEnabled)
        let menu = MainMenuBuilder.build()
        XCTAssertFalse(contains(menu, #selector(NSApplication.toggleTouchBarCustomizationPalette(_:))))
    }

    private func contains(_ menu: NSMenu, _ action: Selector) -> Bool {
        menu.items.contains { $0.action == action || ($0.submenu.map { contains($0, action) } ?? false) }
    }

    private func ownSelectors(_ cls: AnyClass) -> [Selector] {
        var count: UInt32 = 0
        guard let methods = class_copyMethodList(cls, &count) else { return [] }
        defer { free(methods) }
        return (0..<Int(count)).map { method_getName(methods[$0]) }
    }
}
