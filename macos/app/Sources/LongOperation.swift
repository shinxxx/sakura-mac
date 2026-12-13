// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 时间长的操作的进度和取消（性能第 5 步）：打开大文件（读文件、排版）、改折り返し（重新排版）、保存。
///
/// 原版：状态栏里的进度条先为读文件走一遍、再为排版走一遍（CVisualProgress），期间用 BlockingHook 处理窗口的消息，
/// 所以界面不会卡死。Mac 版打开文件时窗口还没有，改成一个浮动的小窗口：文件名、进行到哪一步、进度条、「キャンセル」。
///
/// - 不到 showDelay 秒就做完的操作什么也不出、不处理事件，和以前完全一样
/// - 超过以后才出窗口，并且在每次进度回调里处理界面的事件：
///   - `.allWindows`（打开新的文件：文档还没有交给任何窗口）：读文件的期间所有窗口照常使用。
///     排版的期间别的文档不能动（色分け的对象是全局的、排版的工作线程正在用：原版一个窗口一个进程，没有这个问题），
///     所以排版的期间只处理小窗口的输入，别的窗口的事件先留着，排完以后按顺序补上（100 万行大约 0.4 秒）。
///     补的时候：按键送回它原来的窗口（新打开的文档的窗口这时还没有出来；等它出来再处理的话，
///     给别的窗口打的字、⌘W、⌘S 会落到新文档上），原来的窗口已经关了就丢掉；鼠标等别的事件按顺序放回队列的最前面
///   - `.panelOnly`（正在操作的文档已经在窗口里：改折り返し、保存、读进现有的窗口）：只处理这个小窗口的输入，
///     别的窗口的输入丢掉（和「置換中」ReplaceRunningPanel 相同。文档在操作的中途，不能画也不能编辑）
/// - 操作中退出 App：先取消（能取消的），等操作结束后再退出
final class LongOperationProgress: NSObject {
    enum EventPolicy {
        case allWindows
        case panelOnly
    }

    /// 出窗口之前的秒数（测试里是 0）
    static var showDelay: TimeInterval = 0.3
    /// 读新文件时开始处理别的窗口的事件之前的秒数（比 showDelay 短。很快读完的文件和以前完全一样）
    static var pumpDelay: TimeInterval = 0.05
    /// 每次更新之后调用（测试用：按取消等）
    static var onUpdate: ((LongOperationProgress) -> Void)?
    /// 结束时（补上留着的事件之前）调用（测试用）
    static var onFinish: ((LongOperationProgress) -> Void)?
    /// 小窗口出来之前处理事件的时候调用（测试用）
    static var onEarlyPump: ((LongOperationProgress) -> Void)?
    /// 最后一个（测试用）
    static var last: LongOperationProgress?
    /// 正在进行的（嵌套时后面的是里面的）
    private(set) static var active: [LongOperationProgress] = []
    /// 操作中要求退出了：全部结束后再退出
    private(set) static var terminatePending = false
    /// 只处理小窗口的输入时用的实行循环模式
    static let runLoopMode = RunLoop.Mode("jp.sakura-editor.LongOperation")
    /// 操作结束后再退出时调用的（测试里换掉）
    static var terminate: () -> Void = { NSApp.terminate(nil) }
    /// 正在读的文件（同一个文件不重复打开）
    static var loadingPaths: Set<String> = []

    private static let userInputTypes: Set<NSEvent.EventType> = [
        .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
        .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .mouseMoved, .mouseEntered, .mouseExited,
        .scrollWheel, .keyDown, .keyUp, .flagsChanged, .magnify, .swipe, .rotate, .gesture, .beginGesture, .endGesture,
        .smartMagnify, .pressure, .directTouch, .tabletPoint, .tabletProximity, .cursorUpdate,
    ]

    let title: String
    let cancellable: Bool
    let policy: EventPolicy
    private weak var parent: NSWindow?
    private(set) var window: NSPanel?
    private(set) var canceled = false
    private(set) var phase: EditorProgressPhase = .reading
    private(set) var percent = 0
    /// 回调的次数、处理了事件的次数（测试用）
    private(set) var updateCount = 0
    private(set) var pumpCount = 0
    /// 小窗口出来之前处理了事件的次数（测试用）
    private(set) var earlyPumpCount = 0
    private let start = Date()
    private var messageLabel: NSTextField?
    private var bar: NSProgressIndicator?
    private var cancelButton: NSButton?
    private var finished = false
    /// 排版的期间留着的别的窗口的事件（结束后补上）
    private var deferredEvents: [NSEvent] = []

    var isShown: Bool { window != nil }
    var messageText: String { messageLabel?.stringValue ?? "" }
    var barValue: Double { bar?.doubleValue ?? -1 }

    /// - Parameters:
    ///   - title: 小窗口的标题（文件名）
    ///   - parent: `.panelOnly` 时正在操作的文档的窗口（小窗口出在它的中间）
    init(title: String, cancellable: Bool, policy: EventPolicy, parent: NSWindow? = nil) {
        self.title = title
        self.cancellable = cancellable
        self.policy = policy
        self.parent = parent
        super.init()
        Self.last = self
        Self.active.append(self)
    }

    /// 进度的回调（EditorDocument.progressHandler）。false：取消
    func update(phase: EditorProgressPhase, percent: Int) -> Bool {
        updateCount += 1
        self.phase = phase
        self.percent = percent
        if window == nil {
            // 还没到出窗口的时候：和以前一样一口气做，不处理事件
            let elapsed = Date().timeIntervalSince(start)
            guard elapsed >= Self.showDelay else {
                // 性能第 8 步：小窗口出来之前，读新文件超过 pumpDelay 就开始处理滚轮等不改变焦点的事件
                // （以前到 showDelay 为止完全不处理：连着打开中等大小的文件时已经打开的窗口每次卡 0.1–0.3 秒）
                if policy == .allWindows, phase == .reading, elapsed >= Self.pumpDelay { pumpBeforePanel() }
                return !canceled || !cancellable
            }
            show()
        }
        messageLabel?.stringValue = Self.message(phase)
        bar?.doubleValue = Double(min(max(percent, 0), 100))
        window?.displayIfNeeded()
        Self.onUpdate?(self)
        processEvents()
        return !(canceled && cancellable)
    }

    /// 操作结束（成功、失败、取消都要调用）
    func finish() {
        guard !finished else { return }
        finished = true
        Self.onFinish?(self)
        Self.active.removeAll { $0 === self }
        if let window {
            parent?.removeChildWindow(window)
            window.orderOut(nil)
            if policy == .panelOnly { parent?.makeKey() }
        }
        let panel = window
        window = nil
        replayDeferredEvents(panel: panel)
        if Self.active.isEmpty && Self.terminatePending {
            Self.terminatePending = false
            DispatchQueue.main.async { Self.terminate() }
        }
    }

    /// 排版的期间留着的事件补上（见类的说明）
    private func replayDeferredEvents(panel: NSWindow?) {
        guard !deferredEvents.isEmpty else { return }
        // 最后一次处理事件以后才来的还在队列里：也收进来，保持先后的顺序
        while let event = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: Self.runLoopMode, dequeue: true) {
            if panel == nil || event.window !== panel { deferredEvents.append(event) }
        }
        let events = deferredEvents
        deferredEvents = []
        var others: [NSEvent] = []
        for event in events {
            switch event.type {
            case .keyDown, .keyUp, .flagsChanged:
                // 原来的窗口（按下的时候的 key 窗口）
                guard let target = event.window, target.isVisible else { continue }
                if event.type == .keyDown, event.modifierFlags.contains(.command) {
                    // 快捷键：和 NSApplication.sendEvent 一样先问窗口，再问菜单（菜单的命令发给现在的 key 窗口：新文档的窗口还没有出来）
                    if !target.performKeyEquivalent(with: event) { _ = NSApp.mainMenu?.performKeyEquivalent(with: event) }
                } else {
                    target.sendEvent(event)
                }
            default:
                // 窗口已经关了的鼠标事件丢掉
                if event.windowNumber != 0 && event.window == nil { continue }
                others.append(event)
            }
        }
        for event in others.reversed() { NSApp.postEvent(event, atStart: true) }
    }

    /// 按了取消（按钮、Esc、测试）
    func cancel() {
        guard cancellable else { return }
        canceled = true
        cancelButton?.isEnabled = false
    }

    /// App 要退出时调用。有操作在进行时返回 true：先取消，全部结束后自动再退出（这一次不要退出）
    static func deferTerminateIfBusy() -> Bool {
        guard !active.isEmpty else { return false }
        terminatePending = true
        active.forEach { $0.cancel() }
        return true
    }

    static func message(_ phase: EditorProgressPhase) -> String {
        switch phase {
        case .layout: return L10n.tr("レイアウト情報を作成しています…", comment: "性能第 5 步：大きなファイルを開く・折り返しを変えるときの進捗")
        case .writing: return L10n.tr("ファイルを保存しています…", comment: "性能第 5 步：大きなファイルを保存するときの進捗")
        default: return L10n.tr("ファイルを読み込んでいます…", comment: "性能第 5 步：大きなファイルを開くときの進捗")
        }
    }

    // MARK: - 窗口

    private func show() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: cancellable ? 104 : 72),
                            styleMask: [.titled, .utilityWindow, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = title
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        let content = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        let top = content.bounds.height
        let label = NSTextField(labelWithString: Self.message(phase))
        label.frame = NSRect(x: 16, y: top - 30, width: content.bounds.width - 32, height: 18)
        label.lineBreakMode = .byTruncatingTail
        label.identifier = NSUserInterfaceItemIdentifier("longOperationMessage")
        let bar = NSProgressIndicator(frame: NSRect(x: 16, y: top - 54, width: content.bounds.width - 32, height: 16))
        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 100
        bar.identifier = NSUserInterfaceItemIdentifier("longOperationBar")
        content.addSubview(label)
        content.addSubview(bar)
        if cancellable {
            let button = NSButton(title: L10n.tr("キャンセル", comment: "共通設定的确认"), target: self, action: #selector(cancelClicked(_:)))
            button.sizeToFit()
            let width = max(88, button.frame.width + 16)
            button.frame = NSRect(x: content.bounds.width - 16 - width, y: 12, width: width, height: button.frame.height)
            button.keyEquivalent = "\u{1b}"
            button.identifier = NSUserInterfaceItemIdentifier("longOperationCancel")
            content.addSubview(button)
            cancelButton = button
        }
        panel.contentView = content
        messageLabel = label
        self.bar = bar
        window = panel
        // 出在正在操作的窗口（没有时是主窗口、屏幕）的中间
        let anchor = parent ?? NSApp.mainWindow ?? NSApp.keyWindow
        if let frame = anchor?.frame ?? NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.midY - panel.frame.height / 2))
        }
        if policy == .panelOnly, let parent {
            parent.addChildWindow(panel, ordered: .above)
            panel.makeKeyAndOrderFront(nil)
        } else if NSApp.keyWindow == nil {
            panel.makeKeyAndOrderFront(nil)	// 没有别的窗口：Esc 可以取消
        } else {
            panel.orderFront(nil)	// 不抢别的窗口的输入
        }
    }

    @objc private func cancelClicked(_ sender: Any?) {
        cancel()
    }

    /// 小窗口出来之前可以提前处理的事件：不会改变 key 窗口・焦点的（滚轮、触控板的手势、鼠标的移动）。
    /// 除此以外的（按键、鼠标的按下・抬起・拖动、窗口的激活等系统的事件、App 自己的事件）都不提前处理
    private static let harmlessEvents: NSEvent.EventTypeMask = [
        .scrollWheel, .mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate, .periodic,
        .gesture, .beginGesture, .endGesture, .magnify, .swipe, .rotate, .smartMagnify, .pressure,
    ]

    /// 小窗口出来之前（读新文件超过 pumpDelay、不到 showDelay）：只处理不会改变 key 窗口・焦点的事件
    /// （滚轮、鼠标的移动；重画和定时器跟着实行循环走：别的窗口能滚动、能刷新）。
    /// 按键的去向和以前完全一样：按键、鼠标的按下・抬起等别的事件都留在队列里不动，文件开完以后照原来的顺序处理
    /// （例：读的期间先点了别的窗口再打字 → 开完后新窗口先成为 key，然后点击让那个窗口成为 key，字进那个窗口）。
    /// 队列里已经有这样的事件等着时什么也不提前处理（它和它后面的事件的先后也不变）
    private func pumpBeforePanel() {
        Self.onEarlyPump?(self)
        let others = NSEvent.EventTypeMask.any.subtracting(Self.harmlessEvents)
        guard NSApp.nextEvent(matching: others, until: .distantPast, inMode: .default, dequeue: false) == nil else { return }
        earlyPumpCount += 1
        var handled = 0
        while handled < 200,
              let event = NSApp.nextEvent(matching: Self.harmlessEvents, until: .distantPast, inMode: .default, dequeue: true) {
            NSApp.sendEvent(event)
            handled += 1
            // 处理的中途来了别的事件：到此为止
            if NSApp.nextEvent(matching: others, until: .distantPast, inMode: .default, dequeue: false) != nil { break }
        }
    }

    /// 读新文件的期间（小窗口出来以后）：等着的事件都处理掉（一次最多 200 个）
    private func pumpAllWindows() {
        var handled = 0
        while handled < 200, let event = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true) {
            NSApp.sendEvent(event)
            handled += 1
        }
    }

    private func processEvents() {
        pumpCount += 1
        guard let window else { return }
        switch policy {
        case .allWindows where phase == .reading:
            // 别的窗口照常使用（原版 BlockingHook：把等着的消息都处理掉）。正在读的文档还没有交给任何窗口
            pumpAllWindows()
        case .allWindows:
            // 排版中：别的文档不能动。小窗口的输入照常，别的事件留到结束
            while let event = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: Self.runLoopMode, dequeue: true) {
                if event.window === window { window.sendEvent(event) } else { deferredEvents.append(event) }
            }
            window.displayIfNeeded()
        case .panelOnly:
            while let event = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: Self.runLoopMode, dequeue: true) {
                if event.window === window || (cancellable && event.type == .keyDown && event.keyCode == 53) {
                    if event.window === window { window.sendEvent(event) } else { cancel() }
                } else if !Self.userInputTypes.contains(event.type) {
                    NSApp.sendEvent(event)	// 窗口的激活、系统的通知等照常处理
                }
            }
            window.displayIfNeeded()
        }
    }
}

extension EditorDocument {
    /// 带进度地做 body（性能第 5 步）。body 里调用 open / save / setWrap
    func withProgress<T>(_ progress: LongOperationProgress, _ body: () -> T) -> T {
        progressHandler = { phase, percent in progress.update(phase: phase, percent: percent) }
        defer {
            progressHandler = nil
            progress.finish()
        }
        return body()
    }
}
