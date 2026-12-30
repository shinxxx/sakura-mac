// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit

/// 最后一个窗口关掉时 App 退出（和原版相同），但打开文件的途中不退出（1.0.2）。
///
/// 没有别的窗口时打开大文件：进度的小窗口关掉以后、文件的窗口出来以前，一个窗口也没有。
/// 窗口关掉时 AppKit 设一个定时器，时间到了来问 applicationShouldTerminateAfterLastWindowClosed。
/// 刚好在这期间来问时，以前回答「退出」，App 就自己退出了（打开前的确认・编码的询问的对话框关掉以后也一样）。
///
/// 从 openDocument 开始、到窗口出来（completionHandler 也做完）为止算「打开的途中」，这期间回答「不退出」。
/// AppKit 问过一次就不再问，所以途中问过、打开又失败或取消了、一个窗口也没有留下时，结束的时候自己再判断一次。
///
/// 还有文档的时候也不退出（1.0.2）：标签页成组时，没选中的标签页的窗口是隐藏的。关掉看得见的那个、下一个还没出来的
/// 一瞬间，一个看得见的窗口也没有，AppKit 也会来问。以前回答「退出」，剩下的标签页也跟着 App 一起关了。
/// 来问的时候正在关的那个文档可能还在列表里，所以文档从列表里去掉以后（documentRemoved）自己再判断一次。
enum LastWindowCheck {
    /// 正在打开的文件的数
    private(set) static var openingCount = 0
    /// AppKit 来问过，因为正在打开文件・还有文档回答了「不退出」（以后要自己再判断）
    private(set) static var needsRecheck = false

    /// 单元测试里换掉
    static var terminate: () -> Void = { NSApp.terminate(nil) }
    /// 还有打开着的文档（窗口隐藏着也算：成组的标签页、⌘H）
    static var hasDocuments: () -> Bool = { !NSDocumentController.shared.documents.isEmpty }
    /// 还有文档，或者看得见的窗口（对话框等）。帮助等小窗口（NSPanel）和 AppKit 一样不算：只剩它们时也退出
    static var hasWindows: () -> Bool = {
        hasDocuments() || NSApp.modalWindow != nil
            || NSApp.windows.contains { $0.isVisible && $0.canBecomeKey && (!($0 is NSPanel) || $0 is NSSavePanel) }
    }
    /// 别的不能退出的理由（AppDelegate 设置：设置的导入途中等）
    static var isBusy: () -> Bool = { false }

    /// applicationShouldTerminateAfterLastWindowClosed 的回答
    static func shouldTerminate() -> Bool {
        if openingCount > 0 || hasDocuments() {
            needsRecheck = true
            return false
        }
        return !isBusy()
    }

    static func beginOpening() { openingCount += 1 }

    static func endOpening() {
        openingCount = max(0, openingCount - 1)
        recheckLater()
    }

    /// 最小化した窓口が閉じる：見えている窓口ではないので AppKit は聞きに来ない。文書が一覧からなくなったら自分で判断する
    static func miniaturizedWindowClosed() { needsRecheck = true }

    /// 文档关掉了、从列表里去掉了（SakuraDocumentController.removeDocument）
    static func documentRemoved() { recheckLater() }

    /// AppKit 来问过的话再判断一次。现在的处理（completionHandler 的调用处等）做完以后再看
    private static func recheckLater() {
        guard needsRecheck else { return }
        DispatchQueue.main.async {
            // 又开始打开别的文件了・还有文档・别的操作途中：打开结束、文档关掉时再判断
            guard needsRecheck, openingCount == 0, !hasDocuments(), !isBusy() else { return }
            needsRecheck = false
            if !hasWindows() { terminate() }
        }
    }
}
