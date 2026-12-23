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
///   - `.otherWindows`（性能第 10 步：保存。写出在别的线程做，只读这个文档的行数据）：别的窗口照常显示、滚动，
///     别的文档的编辑画面里可以打字、移动光标、用鼠标选择；这个文档的输入和别的输入（菜单、快捷键的命令、别的种类的窗口等）
///     留着，保存完以后按顺序补上。见 `runInBackground`
/// - 操作中退出 App：先取消（能取消的），等操作结束后再退出
final class LongOperationProgress: NSObject {
    enum EventPolicy {
        case allWindows
        case panelOnly
        case otherWindows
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

    fileprivate static let userInputTypes: Set<NSEvent.EventType> = [
        .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
        .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .mouseMoved, .mouseEntered, .mouseExited,
        .scrollWheel, .keyDown, .keyUp, .flagsChanged, .magnify, .swipe, .rotate, .gesture, .beginGesture, .endGesture,
        .smartMagnify, .pressure, .directTouch, .tabletPoint, .tabletProximity, .cursorUpdate,
    ]

    // 性能第 10 步（runInBackground）
    /// 别的线程里 work 之前等的秒数（测试用：让保存慢下来）
    static var backgroundWorkDelay: TimeInterval = 0
    /// 等别的线程的期间每一轮调用（测试用：往队列里放事件、看状态）。参数：这个进度、第几轮
    static var onBackgroundPump: ((LongOperationProgress, Int) -> Void)?
    /// 1 以上的期间别的窗口也不接受输入（一个接一个地保存・关闭全部・退出的途中：SakuraDocument.saveAndWait）
    static var exclusiveDepth = 0
    fileprivate static let backgroundQueue = DispatchQueue(label: "jp.sakura-editor.BackgroundSave", qos: .userInitiated, attributes: .concurrent)
    fileprivate static let wakeSubtype: Int16 = 0x5342
    fileprivate static let backgroundGroup = DispatchGroup()
    /// 保存期间别的文档的编辑画面可以执行的按键的功能：只动那个画面自己的文档和光标的
    /// （文字输入・撤销・删除・缩进等 F_WCHAR〜F_RECONVERT、光标移动 F_UP〜F_MODIFYLINE_PREV（移动履历除外）、
    /// 选择 F_SELECTWORD〜F_MODIFYLINE_PREV_SEL、剪切・复制・粘贴、Esc）
    static func isSafeWhileSaving(command code: Int) -> Bool {
        switch code {
        case 30200...30285, 30311...30362, 30380...30394, 30400...30485, 30601...30605, 31099: return true
        default: return false
        }
    }

    /// 正在保存的文档（`.otherWindows`）
    weak var savingDocument: SakuraDocument?
    /// 保存期间别的文档的编辑画面接受打字等输入（上書き保存的命令・自动保存开始的保存）。
    /// false（关闭前的确认・退出・全部关闭・宏等开始的保存：后面还接着别的处理）：输入全部留到保存完
    var allowsOtherWindowInput = false
    /// 别的线程正在写（runInBackground 的期间）
    fileprivate(set) var isRunningInBackground = false
    /// 这次保存里放行给别的窗口的输入事件、留下的事件的个数（测试用）
    fileprivate(set) var dispatchedInputCount = 0
    var deferredEventCount: Int { Self.heldEvents.count }
    /// 放行了鼠标按下的窗口（拖动和抬起跟着放行）
    fileprivate weak var mouseSessionWindow: NSWindow?

    let title: String
    let cancellable: Bool
    let policy: EventPolicy
    fileprivate weak var parent: NSWindow?
    fileprivate(set) var window: NSPanel?
    private(set) var canceled = false
    fileprivate(set) var phase: EditorProgressPhase = .reading
    fileprivate(set) var percent = 0
    /// 回调的次数、处理了事件的次数（测试用）
    fileprivate(set) var updateCount = 0
    private(set) var pumpCount = 0
    /// 小窗口出来之前处理了事件的次数（测试用）
    private(set) var earlyPumpCount = 0
    fileprivate let start = Date()
    fileprivate var messageLabel: NSTextField?
    fileprivate var bar: NSProgressIndicator?
    private var cancelButton: NSButton?
    private var finished = false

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
        EditorWindowController.endAllPinches()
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
        // 小窗口的事件丢掉（窗口已经关了）。留着的事件补上（保存的后处理还没做完・还有文档在写时，等那之后）
        if let panel { Self.heldEvents.removeAll { $0.window === panel } }
        Self.replayHeldEventsIfIdle()
        if Self.active.isEmpty && Self.terminatePending {
            Self.terminatePending = false
            DispatchQueue.main.async { Self.terminate() }
        }
    }

    // MARK: 留着的输入

    /// 留着的事件：全 App 一个列表，按来的先后（排版的期间别的窗口的事件、保存的写出在别的线程做的期间留下的输入）
    fileprivate static var heldEvents: [NSEvent] = []
    /// 保存的流程（NSDocument 的收尾、保存后的宏等）还没有做完的个数：做完以前不补
    private static var holdCount = 0
    private static var replaying = false
    /// 现在的 key 窗口（测试里 App 不在前面时换掉）
    static var currentKeyWindow: () -> NSWindow? = { NSApp.keyWindow ?? NSApp.mainWindow }
    static var heldEventCount: Int { heldEvents.count }
    /// 保存的流程还没有做完，或者正在补留着的输入：这期间不开始自动保存，开始的保存也不交给别的线程
    /// （再转一个事件循环的话，放回队列还没有处理的事件会被收到列表的最后，顺序就乱了）
    static var isHoldingInput: Bool { replaying || holdCount > 0 }
    static var isReplayingHeldInput: Bool { replaying }

    /// 保存的流程开始・结束（SakuraDocument.save(to:ofType:for:completionHandler:)）：
    /// 留着的输入等最外层的保存的后处理全部做完才补上
    static func beginHold() { holdCount += 1 }
    static func endHold() {
        holdCount = max(0, holdCount - 1)
        replayHeldEventsIfIdle()
    }

    /// 有文档的保存的写出正在别的线程做（runInBackground 的期间）。同时只有一个
    static var isWritingInBackground: Bool { active.contains { $0.isRunningInBackground } }

    /// 留着的事件补上：严格按来的先后。保存的流程还没有做完、还有文档在别的线程写、正在补的途中（补的事件里又开始了保存等）时不做
    /// （那些结束的时候再来）。
    ///
    /// - 按键：直接交给窗口，前一个处理完才轮到下一个。交给按下的时候的 key 窗口（操作的途中新出来的窗口抢不走）；
    ///   但前面补了鼠标按下（点了哪个窗口）・换了 key 窗口（关了窗口等）以后，还有那个窗口已经关了・看不见时，
    ///   交给那时的 key 窗口（和没有卡住时相同）
    /// - 鼠标等：放回事件队列，当场处理掉以后才轮到后面的按键（拖动的循环要从队列里拿后续的事件）。
    ///   后面没有按键时放回队列就结束（由主循环照常处理）
    static func replayHeldEventsIfIdle() {
        guard !replaying, holdCount == 0, !isWritingInBackground, !heldEvents.isEmpty else { return }
        replaying = true
        defer { replaying = false }
        // 最后一次处理事件以后才来的还在队列里：也收进来，保持先后的顺序
        while let event = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: runLoopMode, dequeue: true) {
            heldEvents.append(event)
        }
        var followKeyWindow = false
        var clickedWindow: NSWindow?
        while !heldEvents.isEmpty, holdCount == 0, !isWritingInBackground {
            let before = currentKeyWindow()
            let event = heldEvents.removeFirst()
            if isKeyEvent(event) {
                dispatchHeldKey(event, toCurrentKeyWindow: followKeyWindow, clicked: clickedWindow)
            } else {
                var run = [event]
                while let next = heldEvents.first, !isKeyEvent(next) { run.append(heldEvents.removeFirst()) }
                run.removeAll { $0.windowNumber != 0 && $0.window == nil }	// 窗口已经关了的鼠标事件丢掉
                // 点了窗口：后面的键是打给点过以后的 key 窗口的（按下的时候点击还留着，事件里记的是原来的窗口）
                if let down = run.last(where: { mouseDownTypes.contains($0.type) && $0.window != nil }) {
                    followKeyWindow = true
                    clickedWindow = down.window
                }
                for posted in run.reversed() { NSApp.postEvent(posted, atStart: true) }
                if heldEvents.isEmpty { return }
                // 后面还有按键：这一段先处理掉。这期间新来的输入排到最后
                while !run.isEmpty, let next = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true) {
                    if let index = run.firstIndex(where: { isSame($0, next) }) {
                        run.remove(at: index)
                        NSApp.sendEvent(next)
                    } else if userInputTypes.contains(next.type) {
                        heldEvents.append(next)
                    } else {
                        NSApp.sendEvent(next)
                    }
                }
            }
            if currentKeyWindow() !== before { followKeyWindow = true }
        }
    }

    private static let mouseDownTypes: Set<NSEvent.EventType> = [.leftMouseDown, .rightMouseDown, .otherMouseDown]

    private static func isKeyEvent(_ event: NSEvent) -> Bool {
        event.type == .keyDown || event.type == .keyUp || event.type == .flagsChanged
    }

    private static func isSame(_ a: NSEvent, _ b: NSEvent) -> Bool {
        a === b || (a.type == b.type && a.timestamp == b.timestamp && a.windowNumber == b.windowNumber)
    }

    private static func dispatchHeldKey(_ event: NSEvent, toCurrentKeyWindow: Bool, clicked: NSWindow?) {
        let isShortcut = event.type == .keyDown && event.modifierFlags.contains(.command)
        // 按下的时候的窗口已经关了・看不见了（保存完关掉的文档等）：也交给现在的 key 窗口
        // （App 不在前面等、没有 key 窗口时：点过的窗口，再没有就是按下的时候的窗口）
        var target = toCurrentKeyWindow ? (currentKeyWindow() ?? clicked ?? event.window) : event.window
        if !toCurrentKeyWindow, target?.isVisible != true { target = currentKeyWindow() }
        guard let target, target.isVisible else {
            // 没有 key 窗口了：菜单的快捷键还是有效
            if isShortcut { _ = NSApp.mainMenu?.performKeyEquivalent(with: event) }
            return
        }
        if isShortcut {
            // 快捷键：和 NSApplication.sendEvent 一样先问窗口，再问菜单（菜单的命令发给现在的 key 窗口：新文档的窗口还没有出来）
            if !target.performKeyEquivalent(with: event) { _ = NSApp.mainMenu?.performKeyEquivalent(with: event) }
        } else {
            target.sendEvent(event)
        }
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

    fileprivate func show() {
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
        } else if policy == .otherWindows {
            // 性能第 10 步：出在保存的窗口上，不抢输入（别的窗口正在打字时也不抢）
            parent?.addChildWindow(panel, ordered: .above)
            panel.orderFront(nil)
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
            // 性能第 10 步：有文档的保存正在别的线程写（它的循环里开始读新文件）：输入照它的规则（正在写的文档的输入留着）
            if let writer = Self.active.first(where: { $0.isRunningInBackground }) {
                writer.handleWhileBackground(event)
            } else {
                NSApp.sendEvent(event)
            }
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
                if event.window === window { window.sendEvent(event) } else { Self.heldEvents.append(event) }
            }
            window.displayIfNeeded()
        case .otherWindows:
            // runInBackground 之前（写出还在主线程的最初 50 ms）不处理事件；之后由 runInBackground 处理
            break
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

// MARK: - 性能第 10 步：保存的写出放到别的线程

extension LongOperationProgress {
    /// 在别的线程做 work（保存的写出：只读文档的行数据），做完才返回。等的期间主线程照常转：
    /// 所有窗口的重画・定时器・系统的事件照常；输入的事件按下面的规则。
    ///
    /// - 小窗口（超过 showDelay 才出，出在保存的窗口上，不抢输入）的事件：照常
    /// - 滚轮・鼠标移动等不改变焦点的事件：照常（正在保存的窗口的丢掉，和以前的 `.panelOnly` 相同）
    /// - 别的文档的编辑画面里的打字、只动那个画面的按键（isSafeWhileSaving）、文字区里的鼠标左键：照常
    /// - 其余的输入（正在保存的窗口的、菜单和别的命令的快捷键、别的种类的窗口的、右键等）：留着，保存完按顺序补上
    ///   （`replayHeldEventsIfIdle`）。有一个留下以后，后面的输入全部留下：先后的顺序和按键的去向不变
    /// - 不是上書き保存的命令・自动保存开始的保存（allowsOtherWindowInput 为 false：关闭前的确认、退出、宏等，后面还接着别的处理）、
    ///   有模态的对话框、一个接一个地保存的途中（exclusiveDepth）：输入全部留下
    func runInBackground(_ work: @escaping () -> Void, percent: () -> Int) {
        precondition(Thread.isMainThread)
        final class Flag {
            private let lock = NSLock()
            private var value = false
            func set() { lock.lock(); value = true; lock.unlock() }
            func get() -> Bool { lock.lock(); defer { lock.unlock() }; return value }
        }
        // 同时只让一个保存在别的线程写（留着的输入只有一个列表、一个循环在分）：已经有的话等它写完，这一个当场写
        if Self.isWritingInBackground {
            Self.waitForBackgroundWork()
            work()
            return
        }
        // 正在补留着的输入的途中开始的保存：当场写（这里不再转事件循环）
        if Self.isReplayingHeldInput {
            work()
            return
        }
        let done = Flag()
        let delay = Self.backgroundWorkDelay
        isRunningInBackground = true
        Self.backgroundGroup.enter()
        Self.backgroundQueue.async {
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            work()
            Self.backgroundGroup.leave()
            // 先叫醒主线程（它拿到这个事件时 done 可能还没有设置：再等一轮），再设置 done
            if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                             windowNumber: 0, context: nil, subtype: Self.wakeSubtype, data1: 0, data2: 0) {
                NSApp.postEvent(wake, atStart: true)
            }
            done.set()
        }
        var round = 0
        while !done.get() {
            round += 1
            Self.onBackgroundPump?(self, round)
            updateWhileBackground(percent: percent())
            // 等事件（最多 20 ms）。等的期间定时器・重画照常
            var next = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true)
            var handled = 0
            while let event = next {
                handleWhileBackground(event)
                handled += 1
                if handled >= 200 { break }
                next = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true)
            }
        }
        isRunningInBackground = false
        // 叫醒用的事件还在队列里的话拿掉
        while let event = NSApp.nextEvent(matching: .applicationDefined, until: .distantPast, inMode: .default, dequeue: true) {
            if !isWake(event) {
                NSApp.postEvent(event, atStart: true)
                break
            }
        }
    }

    /// 别的线程的写出做完为止等着（主线程不处理事件）。保存的途中又开始保存时用：两个保存不同时写
    static func waitForBackgroundWork() {
        backgroundGroup.wait()
    }

    private func isWake(_ event: NSEvent) -> Bool {
        event.type == .applicationDefined && event.subtype.rawValue == Self.wakeSubtype
    }

    /// 小窗口：超过 showDelay 才出，之后更新进度
    private func updateWhileBackground(percent: Int) {
        updateCount += 1
        phase = .writing
        self.percent = percent
        if window == nil {
            guard Date().timeIntervalSince(start) >= Self.showDelay else { return }
            show()
        }
        messageLabel?.stringValue = Self.message(phase)
        bar?.doubleValue = Double(min(max(percent, 0), 100))
        window?.displayIfNeeded()
        Self.onUpdate?(self)
    }

    fileprivate func handleWhileBackground(_ event: NSEvent) {
        if isWake(event) { return }
        if let window, event.window === window {
            window.sendEvent(event)
            return
        }
        guard Self.userInputTypes.contains(event.type) else {
            NSApp.sendEvent(event)	// 窗口的激活、系统的通知等照常处理
            return
        }
        let ownWindow = event.window.map { isSavingWindow($0) } ?? false
        if Self.harmlessTypes.contains(event.type) {
            if !ownWindow { NSApp.sendEvent(event) }	// 正在保存的窗口的滚轮等丢掉（和 .panelOnly 相同）
            return
        }
        // 有输入留下了：之后的输入全部留下（先后的顺序、按键的去向不变）
        if Self.heldEvents.isEmpty, canDispatchWhileBackground(event) {
            dispatchedInputCount += 1
            switch event.type {
            case .keyDown where event.modifierFlags.contains(.command):
                // 快捷键：和 NSApplication.sendEvent 一样先问窗口，再问菜单（canDispatch 确认过是 key 窗口的、只动那个画面的功能）
                if let target = event.window, !target.performKeyEquivalent(with: event),
                   NSApp.mainMenu?.performKeyEquivalent(with: event) != true {
                    target.sendEvent(event)
                }
            case .keyDown, .keyUp, .flagsChanged:
                event.window?.sendEvent(event)	// 按下的时候的 key 窗口
            default:
                NSApp.sendEvent(event)
            }
        } else {
            Self.heldEvents.append(event)
        }
    }

    private static let harmlessTypes: Set<NSEvent.EventType> = [
        .scrollWheel, .mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate,
        .gesture, .beginGesture, .endGesture, .magnify, .swipe, .rotate, .smartMagnify, .pressure,
    ]

    /// 正在保存的文档的窗口（和它的子窗口・sheet）
    private func isSavingWindow(_ window: NSWindow) -> Bool {
        var current: NSWindow? = window
        var depth = 0
        while let w = current, depth < 8 {
            if w === parent { return true }
            if let document = w.windowController?.document as? SakuraDocument, document === savingDocument { return true }
            if let view = w.firstResponder as? EditorTextView, view.document === savingDocument?.editor { return true }
            current = w.parent ?? w.sheetParent
            depth += 1
        }
        return false
    }

    /// 写出正在别的线程进行的文档（嵌套的保存也算）
    private static func isBeingWritten(_ document: EditorDocument) -> Bool {
        active.contains { $0.isRunningInBackground && $0.savingDocument?.editor === document }
    }

    /// 这个输入事件现在可以交给别的窗口（见 runInBackground 的说明）
    func canDispatchWhileBackground(_ event: NSEvent) -> Bool {
        guard allowsOtherWindowInput, Self.exclusiveDepth == 0, NSApp.modalWindow == nil,
              let target = event.window, target.attachedSheet == nil, !isSavingWindow(target) else { return false }
        switch event.type {
        case .keyDown, .keyUp, .flagsChanged:
            // 按键：编辑画面有焦点的窗口
            guard let view = target.firstResponder as? EditorTextView, !Self.isBeingWritten(view.document) else { return false }
            guard event.type == .keyDown else { return true }
            if view.hasMarkedText() || view.passesKeyToInputMethod(event) { return true }	// 输入法的键
            let code = KeyCommands.command(for: event)
            if event.modifierFlags.contains(.command) {
                // 带 ⌘ 的：菜单的快捷键也会接。只有分配了「只动那个画面」的功能、并且那个窗口是 key 窗口时
                return code != 0 && Self.isSafeWhileSaving(command: code) && target.isKeyWindow
            }
            // 没有分配功能的键：打字、macOS 默认的移动・删除
            return code == 0 || Self.isSafeWhileSaving(command: code)
        case .leftMouseDown:
            // 鼠标左键：编辑画面的文字区里的（标题栏、工具栏、标签等不算）
            guard !event.modifierFlags.contains(.control),
                  let hit = target.contentView?.hitTest(target.contentView?.superview?.convert(event.locationInWindow, from: nil)
                                                        ?? event.locationInWindow) else { return false }
            var view: NSView? = hit
            while let v = view {
                if let text = v as? EditorTextView {
                    guard !Self.isBeingWritten(text.document) else { return false }
                    mouseSessionWindow = target
                    return true
                }
                view = v.superview
            }
            return false
        case .leftMouseDragged, .leftMouseUp:
            return target === mouseSessionWindow
        default:
            return false
        }
    }
}

extension EditorDocument {
    /// 带进度地保存（性能第 10 步）：写出超过 50 ms 时，剩下的在别的线程做，主线程照常转（progress.runInBackground）
    func withBackgroundSave<T>(_ progress: LongOperationProgress, _ body: () -> T) -> T {
        backgroundSaveHandler = { work, percent in progress.runInBackground(work, percent: { percent() }) }
        defer { backgroundSaveHandler = nil }
        return withProgress(progress, body)
    }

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
