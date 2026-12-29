// cmdclose：機能（メニュー・キー・マクロの番号）を全部 1 つずつ動かし、出てきた対話框・窓口を「赤い閉じるボタン」か Esc で閉じる。
// 閉じられない・戻って来ない・モーダルが残る・やめたのに本文や選択が変わった、を「NG」にする。
// ふつうは close（赤いボタン。ないときは「キャンセル」）。esc は、前面でない App では文字の欄に Esc が届かないので、欄のない対話框だけの確認に使う。
// 使い方：cmdclose <close|esc> [最初の番号＝0] [最後の番号]。LIST=1 で全部の機能の結果を書く
// POS=1：モーダルの対話框の位置も書く
// TOP=1：編集の窓口を「常に手前に表示」にしてから開き、出てきた対話框が編集の窓口の後ろに隠れていないかも見る（窓口は透明なので画面には見えない）
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); LastWindowCheck.terminate = { }; LaunchOptions.terminate = { }; OutlineWindowController.hidesOnDeactivate = false
_ = SakuraDocumentController(); L10n.language = "ja"; EditorCore.uiLanguage = L10n.coreLanguage
let how = CommandLine.arguments.dropFirst().first ?? "close", first = Int(CommandLine.arguments.dropFirst(2).first ?? "") ?? 0, last = Int(CommandLine.arguments.dropFirst(3).first ?? "") ?? Int.max
let posMode = ProcessInfo.processInfo.environment["POS"] != nil	// POS=1：モーダルの対話框が、編集の窓口の真ん中に出たか
let topMost = ProcessInfo.processInfo.environment["TOP"] != nil; var editorWindow: NSWindow?
/// WindowServer に聞いた、手前からの順番で、編集の窓口より後ろか
func behind(_ w: NSWindow) -> String? {
    guard topMost, let e = editorWindow else { return nil }
    var order: [Int] = []
    for _ in 0..<20 {	// 出したばかりの窓口は、一覧に載るまで少し掛かることがある
        order = ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).compactMap { $0[kCGWindowNumber as String] as? Int }
        if order.contains(w.windowNumber) { break }; CATransaction.flush(); usleep(20_000)
    }
    guard let a = order.firstIndex(of: w.windowNumber), let b = order.firstIndex(of: e.windowNumber) else { return "順番が分からない（\(order.contains(w.windowNumber))・\(order.contains(e.windowNumber))）" }
    return a < b ? nil : "★後ろ（段 \(w.level.rawValue)、編集 \(e.level.rawValue)、重なり \(w.frame.intersects(e.frame))）"
}
let listAll = ProcessInfo.processInfo.environment["LIST"] != nil
var messages: [String] = []; EditorTextView.messageHandler = { messages.append($0 ?? "beep") }
EditorTextView.selectImeTarget = { _ in }; EditorTextView.sendReconvertKeys = { _ in }; EditorTextView.caretBlinks = { _ in false }; EditorTextView.orderFrontFontPanel = { _, _ in }
// macOS のパネル・メニュー（別のプロセスが描く・画面に出る）は使わない
CommonSettingsPages.chooseFolder = { _, _ in nil }; DiffDialogController.chooseFile = { _, _ in nil }; GrepDialogController.chooseFolderPanel = { _, _ in nil }
EditorTextView.chooseDecodeSaveURL = { _, _, _ in nil }; EditorTextView.chooseKeyMacroSaveURL = { _, _ in nil }; EditorTextView.chooseKeyMacroOpenURL = { _, _ in nil }; CustomMenus.present = { _, _ in messages.append("メニュー") }
EditorTextView.presentCodeBox = { _, _ in messages.append("文字コードの枠") }

final class Closer: NSObject {
    var seen: ObjectIdentifier?, since = Date(), log: [String] = [], stuck = 0, tries = 0
    func esc(_ w: NSWindow) {
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) else { return }
        NSApp.postEvent(e, atStart: false)
    }
    static func buttons(_ v: NSView) -> [NSButton] { (v as? NSButton).map { [$0] } ?? v.subviews.flatMap(buttons) }
    static func cancelButton(_ w: NSWindow) -> NSButton? { buttons(w.contentView!).first { b in !b.isHidden && b.isEnabled && ["キャンセル", "閉じる", "いいえ"].contains { b.title.hasPrefix($0) } } }
    @objc func tick() {
        guard let w = NSApp.modalWindow else { seen = nil; return }
        let button = w.standardWindowButton(.closeButton), hasButton = button != nil && button!.isEnabled && !button!.isHidden && w.styleMask.contains(.closable)
        if seen != ObjectIdentifier(w) {
            seen = ObjectIdentifier(w); since = Date(); tries = 0; log.append("「\(w.title.isEmpty ? "\(type(of: w))" : w.title)」\(hasButton ? "" : "（閉じるボタンなし）")"); if let b = behind(w) { log.append(b) }
            if posMode, let e = editorWindow { log.append("真ん中とのずれ \(Int(w.frame.midX - e.frame.midX)), \(Int(w.frame.midY - e.frame.midY))（大きさ \(Int(w.frame.width))×\(Int(w.frame.height))、画面の真ん中とのずれ \(Int(w.frame.midX - (w.screen?.frame.midX ?? 0)))）") }
        }
        let time = Date().timeIntervalSince(since)
        if time < 0.05 { return }
        if time > 2 { stuck += 1; log.append("★2 秒たっても閉じない"); since = Date(); if stuck > 2 { NSApp.abortModal() } else { NSApp.stopModal(withCode: .cancel) }; return }
        tries += 1
        if how == "close", hasButton { w.performClose(nil) } else if how == "close", let b = Self.cancelButton(w) { log.append("→「\(b.title)」"); b.performClick(nil) } else if tries % 4 == 1 { esc(w) }
        // 「はい・いいえ」だけの確認（Esc のボタンがない）：最後のボタン
        if time > 0.6, !hasButton || how == "esc" {
            if let b = Self.buttons(w.contentView!).filter({ !$0.isHidden && $0.isEnabled && !$0.title.isEmpty }).last { log.append("Esc で閉じない →「\(b.title)」"); b.performClick(nil) }
        }
    }
}
let closer = Closer(); let timer = Timer(timeInterval: 0.02, target: closer, selector: #selector(Closer.tick), userInfo: nil, repeats: true)
for m in [RunLoop.Mode.default, .modalPanel, .eventTracking] { RunLoop.main.add(timer, forMode: m) }

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("probe9-close-\(getpid())"); try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let text = "#include <a.h>\r\nint main() {\r\n\treturn 0;\r\n}\r\nApple apple あいう\r\n(x(y)z)\r\n"
var count = 0
func open() -> SakuraDocument { count += 1; let u = folder.appendingPathComponent("c\(count).cpp"); try! Data(text.utf8).write(to: u); let d = try! NSDocumentController.shared.makeDocument(withContentsOf: u, ofType: "public.plain-text") as! SakuraDocument; NSDocumentController.shared.addDocument(d); d.makeWindowControllers(); d.showWindows(); spin(0.02); return d }
let names = EditorCommandSettingsEditor()!
let codes = Array(Set((0..<names.functionCategories.count).flatMap { names.functionCodes(inCategory: $0).map { Int(truncating: $0) } })).sorted().filter { $0 > 0 && $0 >= first && $0 <= last }
/// 使わない：開く・保存（macOS のパネル）、終了、IME、印刷のページ設定、ヘルプ（別の窓口。links で確かめた）
let exclude: Set<Int> = Set(30111...30122).union([30370, 30371, 30372, 30102, 30103, 30104, 30107, 30108, 30150, 30192, 30194, 30195, 30196, 30197, 30620, 30621, 30622, 30631, 30790, 30791, 30794, 30795, 30911, 30940, 30941, 31010, 31144, 31254, 31334, 31370, 30975])
var opened = 0, d = open()
for code in codes where !exclude.contains(code) {
    let name = names.name(ofFunction: code); closer.log = []; messages = []
    if d.editorWindowController?.window?.isVisible != true { d = open() }
    let c = d.editorWindowController!, v = c.textView; editorWindow = c.window; if posMode { c.window?.setFrameOrigin(NSPoint(x: 40, y: 60)) }; if topMost { c.setTopMost(1) }; v.setCaret(EditorPosition(line: 4, column: 5)); v.setSelection(from: EditorPosition(line: 4, column: 0), to: EditorPosition(line: 4, column: 5))
    let before = d.editor.text, selection = "\(String(describing: v.selection))", windows = Set(NSApp.windows.filter(\.isVisible).map(ObjectIdentifier.init))
    let start = Date(); autoreleasepool { _ = CommandTable.perform(code, from: v); spin(0.03) }
    let modal = !closer.log.isEmpty; if modal { opened += 1 }
    if NSApp.modalWindow != nil { out("NG \(code) \(name)：モーダルが残っている \(NSApp.modalWindow!.title)"); NSApp.abortModal(); spin(0.05) }
    // 新しく開いた、モーダルでない窓口（検索・アウトラインなど）
    var extra: [String] = []
    for w in NSApp.windows where w.isVisible && !windows.contains(ObjectIdentifier(w)) && !(w.windowController is EditorWindowController) && w.styleMask.contains(.titled) {
        extra.append(w.title + (behind(w).map { b in out("NG \(code) \(name)：窓口「\(w.title)」が編集の窓口の\(b)"); return b } ?? "")); if how == "close" { if w.styleMask.contains(.closable) { w.performClose(nil) } else { Closer.cancelButton(w)?.performClick(nil) } } else { w.makeFirstResponder(w.contentView); closer.esc(w); if let e = NSApp.nextEvent(matching: .keyDown, until: Date().addingTimeInterval(0.1), inMode: .default, dequeue: true) { w.sendEvent(e) } }
        spin(0.05); if w.isVisible { out("NG \(code) \(name)：窓口「\(w.title)」が\(how == "close" ? "閉じるボタン" : "Esc")で閉じない"); w.close() }
    }
    // 枠のない窓口（入力補完・キーワードヘルプなど）も、編集の窓口より前か
    if topMost { for w in NSApp.windows where w.isVisible && !windows.contains(ObjectIdentifier(w)) && !(w.windowController is EditorWindowController) && !w.styleMask.contains(.titled) { if let b = behind(w) { out("NG \(code) \(name)：\(type(of: w)) が編集の窓口の\(b)") } else { out("  \(code) \(name)：\(type(of: w)) は前（段 \(w.level.rawValue)）") } } }
    let changed = d.editor.text != before, moved = "\(String(describing: v.selection))" != selection
    if closer.log.contains(where: { $0.contains("★") }) { out("NG \(code) \(name)：\(closer.log.joined(separator: " → "))") }
    else if modal, changed { out("NG \(code) \(name)：やめたのに本文が変わった \(closer.log.joined(separator: " → "))") }
    else if modal, moved { out("  \(code) \(name)：選択が変わった \(closer.log.joined(separator: " → "))") }
    if listAll || (modal || !extra.isEmpty) { out("  \(code) \(name)：\(closer.log.joined(separator: " → "))\(extra.isEmpty ? "" : " 窓口 \(extra)")\(messages.isEmpty ? "" : " ［\(messages.joined(separator: "｜").prefix(60))］") \(String(format: "%.1f 秒", Date().timeIntervalSince(start)))") }
    if changed || d.isDocumentEdited || !modal { d.updateChangeCount(.changeCleared); for x in NSDocumentController.shared.documents { x.updateChangeCount(.changeCleared); (x as? SakuraDocument)?.close() }; spin(0.01); d = open() }
}
out("\(how)：機能 \(codes.filter { !exclude.contains($0) }.count) 個、対話框が出た \(opened) 個")
finishHost()
