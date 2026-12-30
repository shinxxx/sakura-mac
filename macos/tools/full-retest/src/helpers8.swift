// ===== 第 8 次全面测试：suspects8・pinch8・effect8 共用的辅助函数 =====
extension R6UITests {
    /// 窗格，从上到下、从左到右（辅助功能里的顺序是后加的窗格在前面，所以按位置排）
    var panes8: [XCUIElement] {
        app.textViews.matching(identifier: "editor").allElementsBoundByIndex.map { ($0, $0.frame) }
            .sorted { $0.1.minY != $1.1.minY ? $0.1.minY < $1.1.minY : $0.1.minX < $1.1.minX }.map(\.0)
    }
    /// 标签栏打开、文件都开成同一个窗口的标签
    static let tabs8 = "Common/bDispTabWnd=1;Common/bDispTabWndMultiWin=0"
    /// 大纲停靠在左边
    static let dock8 = "Common/bOutlineDockDisp=0;Common/eOutlineDockSide=1"	// 0 フローティング、1 左、2 上、3 右、4 下

    /// 中键・捏合的命令（UITesting.swift 的 .mouse 剪贴板）。焦点要在编辑区
    @discardableResult
    func mouse(_ command: String, timeout: TimeInterval = 8) -> [String: String] {
        let board = NSPasteboard(name: NSPasteboard.Name("jp.sakura-editor.uitesting.mouse"))
        board.clearContents(); board.setString(command, forType: .string)
        let done = waitFor(timeout: timeout) { board.string(forType: .string)?.hasPrefix("DONE") == true }
        let result = board.string(forType: .string) ?? ""
        var v: [String: String] = done ? [:] : ["error": "没有回答：\(result)"]
        for part in result.split(separator: " ").dropFirst() {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { v[kv[0]] = kv[1] }
        }
        return v
    }
    var zoomText8: String { (app.staticTexts["statusBar.zoom"].firstMatch.value as? String ?? "?").replacingOccurrences(of: " ", with: "") }
    /// 从 100 % 放大到大约 percent（150・200・300・500）
    @discardableResult
    func zoomIn(_ percent: Int) -> String {
        let n = percent >= 500 ? 45 : (percent >= 300 ? 24 : (percent >= 200 ? 16 : 10))
        return mouse("pinch " + Array(repeating: "0.05", count: n).joined(separator: " "))["zoom"] ?? "?"
    }
    @discardableResult
    func zoomOut() -> String { mouse("pinch " + Array(repeating: "-0.05", count: 60).joined(separator: " "))["zoom"] ?? "?" }

    // MARK: 图的比较

    struct Img8 {
        let w: Int, h: Int, px: [UInt8]
        func rgb(_ x: Int, _ y: Int) -> (Int, Int, Int) { let i = (y * w + x) * 4; return (Int(px[i]), Int(px[i + 1]), Int(px[i + 2])) }
        /// 和这个颜色差不多的像素：个数和范围
        func find(_ c: (Int, Int, Int), tolerance t: Int = 40) -> (count: Int, box: CGRect) {
            var n = 0, x0 = w, y0 = h, x1 = -1, y1 = -1
            for y in 0..<h { for x in 0..<w { let p = rgb(x, y); if abs(p.0 - c.0) <= t && abs(p.1 - c.1) <= t && abs(p.2 - c.2) <= t { n += 1; x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } } }
            return (n, x1 < 0 ? .zero : CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1))
        }
        func crop(_ r: CGRect) -> Img8 {
            let x0 = max(0, Int(r.minX)), y0 = max(0, Int(r.minY)), x1 = min(w, Int(r.maxX)), y1 = min(h, Int(r.maxY))
            guard x1 > x0, y1 > y0 else { return Img8(w: 0, h: 0, px: []) }
            var out: [UInt8] = []; out.reserveCapacity((x1 - x0) * (y1 - y0) * 4)
            for y in y0..<y1 { out += px[(y * w + x0) * 4 ..< (y * w + x1) * 4] }
            return Img8(w: x1 - x0, h: y1 - y0, px: out)
        }
    }
    func img8(_ cg: CGImage) -> Img8 {
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return Img8(w: w, h: h, px: px)
    }
    func img8(_ e: XCUIElement) -> Img8? {
        guard e.exists, let cg = e.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return img8(cg)
    }
    /// 不同的像素的个数和范围
    func diff8(_ a: Img8, _ b: Img8, tolerance t: Int = 24) -> (count: Int, box: CGRect) {
        guard a.w == b.w, a.h == b.h else { return (Int.max, .zero) }
        var n = 0, x0 = a.w, y0 = a.h, x1 = -1, y1 = -1
        for y in 0..<a.h { for x in 0..<a.w {
            let i = (y * a.w + x) * 4
            if abs(Int(a.px[i]) - Int(b.px[i])) > t || abs(Int(a.px[i + 1]) - Int(b.px[i + 1])) > t || abs(Int(a.px[i + 2]) - Int(b.px[i + 2])) > t {
                n += 1; x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
            }
        } }
        return (n, x1 < 0 ? .zero : CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1))
    }
    /// 做 action 前后，元素的画面有多少像素不同（光标闪烁：前后各拍 3 张，取差别最小的一对）
    func changed8(_ e: XCUIElement, tolerance: Int = 24, _ action: () -> Void) -> (count: Int, box: CGRect) {
        func take() -> [Img8] { (0..<3).compactMap { _ in usleep(330_000); return img8(e) } }
        let a = take(); action(); let b = take()
        var best: (count: Int, box: CGRect) = (Int.max, .zero)
        for x in a { for y in b { let d = diff8(x, y, tolerance: tolerance); if d.count < best.count { best = d; Self.before8 = x } } }
        return best
    }
    /// changed8 で比べた、前のほうの絵（差があったときに残す）
    static var before8: Img8?
    func keepBefore8(_ name: String) {
        guard let i = Self.before8, i.w > 0, var px = Optional(i.px) else { return }
        let cg = px.withUnsafeMutableBytes { raw in CGContext(data: raw.baseAddress, width: i.w, height: i.h, bitsPerComponent: 8, bytesPerRow: i.w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage() }
        if let cg { try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: Self.shotDir.appendingPathComponent(name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: " ", with: "_") + "-前.png")) }
    }
    /// 强制全部重画（看有没有残影）：再描画
    func redraw8() { _ = menu(["ウィンドウ", "再描画"]); usleep(400_000) }

    // MARK: 设定画面：按控件的编号改・读

    func ctl8(_ w: XCUIElement, _ id: String) -> (kind: String, e: XCUIElement)? {
        for (k, q) in [("check", w.checkBoxes), ("radio", w.radioButtons), ("popup", w.popUpButtons), ("text", w.textFields), ("combo", w.comboBoxes), ("textview", w.textViews), ("label", w.staticTexts)] {
            let e = q[id].firstMatch; if e.exists { return (k, e) }
        }
        return nil
    }
    func read8(_ w: XCUIElement, _ id: String) -> String {
        guard let c = ctl8(w, id) else { return "（没有）" }
        switch c.kind {
        case "check", "radio": return (c.e.value as? Int) == 1 ? "on" : "off"
        default: return (c.e.value as? String) ?? "\(c.e.value ?? "")"
        }
    }
    /// 改成 v（on／off／下拉的项目名／文字）。改不了时返回原因
    @discardableResult
    func put8(_ w: XCUIElement, _ id: String, _ v: String) -> String {
        guard let c = ctl8(w, id) else { return "\(id) 没有" }
        guard c.e.isEnabled else { return "\(id) 灰" }
        switch c.kind {
        case "check": toggle(c.e, to: v == "on")
        case "radio": if (c.e.value as? Int) != 1 { c.e.click(); usleep(200_000) }
        case "popup":
            c.e.click(); usleep(300_000)
            let i = c.e.menuItems[v].firstMatch
            guard i.waitForExistence(timeout: 2) else { let all = c.e.menuItems.allElementsBoundByIndex.map(\.title); esc(); return "\(id) 没有「\(v)」：\(all.prefix(12))" }
            i.click(); usleep(200_000)
        default:
            c.e.click(); usleep(150_000); c.e.typeKey("a", modifierFlags: .command); c.e.typeKey(.delete, modifierFlags: [])
            if !v.isEmpty { c.e.typeText(v) }
            key(XCUIKeyboardKey.tab.rawValue); usleep(200_000)
        }
        return ""
    }
    /// 打开设定的一页
    @discardableResult
    func page8(_ kind: String, _ page: String) -> XCUIElement {
        let w = openSettings(kind); w.staticTexts["\(kind)Page_\(page)"].click(); usleep(500_000); return w
    }
    /// 改几项 → OK → 再打开核对。返回是否都存住了
    @discardableResult
    func set8(_ kind: String, _ page: String, _ changes: [(String, String)], _ name: String = "") -> Bool {
        var w = page8(kind, page), notes: [String] = []
        for (id, v) in changes { let n = put8(w, id, v); if !n.isEmpty { notes.append(n) } }
        _ = shot("set8-\(page)-\(name.isEmpty ? changes[0].0 : name)", w)
        w.buttons["\(kind)OK"].click(); usleep(700_000)
        w = page8(kind, page)
        let now = changes.map { ($0.0, $0.1, read8(w, $0.0)) }
        esc(); usleep(500_000)
        let ok = now.allSatisfy { $0.1 == $0.2 || $0.1.trimmingCharacters(in: CharacterSet(charactersIn: " /")) == $0.2.trimmingCharacters(in: CharacterSet(charactersIn: " /")) }	// 文件夹的最后会加上「/」
        return rec("存住 \(page) \(name)", changes.map { "\($0.0)=\($0.1)" }.joined(separator: " "),
                   now.map { "\($0.0)=\($0.2)" }.joined(separator: " ") + (notes.isEmpty ? "" : " 备注：\(notes)"), ok)
    }

    /// 单色的 PNG（可以写 DPI）
    func png8(_ name: String, _ w: Int, _ h: Int, _ c: (CGFloat, CGFloat, CGFloat), dpi: Double? = nil) -> URL {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let u = write(name, Data()), d = CGImageDestinationCreateWithURL(u as CFURL, "public.png" as CFString, 1, nil)!
        let props: [CFString: Any] = dpi.map { [kCGImagePropertyDPIWidth: $0, kCGImagePropertyDPIHeight: $0] } ?? [:]
        CGImageDestinationAddImage(d, ctx.makeImage()!, props as CFDictionary); CGImageDestinationFinalize(d)
        return u
    }
    /// 窗口在哪一层（0 普通、3 常に手前）。CGWindowList 的窗口名要「画面収録」的权限才有，所以按位置对照（重叠的窗口先用 apart8 挪开）
    func layer8(_ name: String) -> Int? {
        let f = documentWindow(name).frame
        return cgWindows().first { abs($0.frame.minX - f.minX) < 2 && abs($0.frame.minY - f.minY) < 2 && abs($0.frame.width - f.width) < 2 && abs($0.frame.height - f.height) < 2 }?.layer
    }
    /// 把前面的窗口往右下挪开（看得见后面的窗口）
    func apart8(_ name: String, dx: CGFloat = 90, dy: CGFloat = -70) {
        let c = documentWindow(name).coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0)).withOffset(CGVector(dx: 0, dy: 12))
        c.click(forDuration: 0.3, thenDragTo: c.withOffset(CGVector(dx: dx, dy: dy))); usleep(500_000)
    }
    /// 前面的提示／对话框全部关掉
    func dismiss8() { for _ in 0..<3 where app.dialogs.count > 0 || app.sheets.count > 0 { if !clickButton(["OK", "いいえ", "キャンセル"]) { esc() }; usleep(400_000) } }
}

// 标签：每个标签在 XCUITest 里看不见（S148），所以按坐标点、用 ▼ 的菜单看名字
extension R6UITests {
    private var bar8: XCUIElement { app.descendants(matching: .any)["tabBar"].firstMatch }
    /// 手前の窓口の名前（「 – UTF-8」より前）
    var tabTitle8: String { (titles.first ?? "").components(separatedBy: " – ").first ?? "" }
    func clickTabAt8(_ x: CGFloat) {
        let b = bar8; guard b.exists else { return }
        b.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: min(b.frame.height / 2, 14))).click(); usleep(750_000)
    }
    /// 从左到右隔 26 点点一次，标题变了就是下一个标签（返回名字和点的位置）
    func scanTabs8(_ maxX: CGFloat = 900) -> [(name: String, x: CGFloat)] {
        guard bar8.exists else { return [] }
        var out: [(name: String, x: CGFloat)] = [], x: CGFloat = 14, miss = 0
        let end = min(bar8.frame.width - 60, maxX)
        while x < end, miss < 5 {
            clickTabAt8(x); let t = tabTitle8
            if out.last?.name != t { out.append((name: t, x: x)); miss = 0 } else { miss += 1 }
            x += 26
        }
        return out
    }
    /// 名前に name を含む窓口（タブ）を手前に（「ウィンドウ」メニューの一覧から。「次のウィンドウ」は 1.0.2 から同じグループの中だけを回る）
    func front8(_ name: String) {
        if !tabTitle8.contains(name) {
            let top = app.menuBars.menuBarItems["ウィンドウ"]; top.click()
            let item = top.menuItems.matching(NSPredicate(format: "title CONTAINS %@", name)).firstMatch
            if item.waitForExistence(timeout: 3) { item.click() } else { print("FRONT8 一覧に \(name) がない"); closeMenu(top) }; usleep(900_000)
        }
        // 「常に手前に表示」の窓口はいつも先頭に並ぶので、名前で探す
        let named = app.windows.matching(NSPredicate(format: "title CONTAINS %@", name)).firstMatch, e = (named.exists ? named : app.windows.firstMatch).textViews["editor"].firstMatch; if e.exists, e.isHittable { e.click() }
    }
    /// ▼ の一覧に出る名前（並べ替えの設定どおり）
    func tabList8() -> [String] {
        let l = app.descendants(matching: .any)["tabBar.list"].firstMatch; guard l.exists else { return [] }
        l.click(); usleep(600_000); let m = popup()
        let r = m.exists ? m.menuItems.allElementsBoundByIndex.map(\.title).filter { $0.contains(".") || $0.contains("(無題)") } : []
        esc(); usleep(400_000); return r
    }
}
