
// MARK: - Dock の見張り（第 9 次）

/// 画面の外の位置を押すと、macOS はマウスを画面の下の端で止める → 隠れている Dock が出て、利用者のアイコンに触ってしまう
/// （第 8 次：ドラッグでアイコンが動いた。第 9 次：6,000 行の一覧の「上から 10%」が画面の外で、Dock の上で右クリックしていた）。
/// XCUICoordinate のマウスの操作は全部ここで位置を確かめる：指すだけなら画面の中へ寄せる。押す・ドラッグするのはやめて、結果の表に NG で残す
enum EdgeGuard {
    weak static var test: R6UITests?
    static var stopped = 0
    /// 押す・ドラッグするとき、画面の下の端からこれだけは離す（Dock は端の 1 点に触れると出る）
    static let margin: CGFloat = 4

    static let install: Void = {
        let pairs: [(Selector, Selector)] = [
            (#selector(XCUICoordinate.hover), #selector(XCUICoordinate.edge_hover)), (#selector(XCUICoordinate.click as (XCUICoordinate) -> () -> Void), #selector(XCUICoordinate.edge_click)),
            (#selector(XCUICoordinate.doubleClick), #selector(XCUICoordinate.edge_doubleClick)), (#selector(XCUICoordinate.rightClick), #selector(XCUICoordinate.edge_rightClick)),
            (#selector(XCUICoordinate.scroll(byDeltaX:deltaY:)), #selector(XCUICoordinate.edge_scroll(byDeltaX:deltaY:))),
            (#selector(XCUICoordinate.click(forDuration:thenDragTo:)), #selector(XCUICoordinate.edge_drag(_:to:))),
            (#selector(XCUICoordinate.click(forDuration:thenDragTo:withVelocity:thenHoldForDuration:)), #selector(XCUICoordinate.edge_drag(_:to:velocity:hold:)))]
        for (a, b) in pairs {
            guard let m = class_getInstanceMethod(XCUICoordinate.self, a), let n = class_getInstanceMethod(XCUICoordinate.self, b) else { print("EDGE 見張れない操作：\(a)"); continue }
            method_exchangeImplementations(m, n)
        }
    }()

    /// 画面の中か（座標は左上が 0,0）。位置が分からないとき（対象がない）は XCTest にまかせる
    static func inside(_ p: CGPoint) -> Bool {
        let area = screens; guard p.x.isFinite, p.y.isFinite, !area.isEmpty else { return true }
        return p.x >= area.minX && p.x < area.maxX && p.y >= area.minY && p.y < area.maxY - margin
    }

    static var screens: CGRect {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), n: UInt32 = 0; CGGetActiveDisplayList(8, &ids, &n)
        return ids.prefix(Int(n)).reduce(CGRect.null) { $0.union(CGDisplayBounds($1)) }
    }

    /// 画面の中へ寄せた位置（下の端からは 60 点離す）
    static func moved(_ c: XCUICoordinate) -> XCUICoordinate {
        let p = c.screenPoint, a = screens.insetBy(dx: 2, dy: 2); print("EDGE 画面の中へ寄せた \(Int(p.x)),\(Int(p.y))")
        return c.withOffset(CGVector(dx: min(max(p.x, a.minX), a.maxX) - p.x, dy: min(max(p.y, a.minY), a.maxY - 60) - p.y))
    }

    static func stop(_ what: String, _ c: XCUICoordinate) {
        stopped += 1; let p = c.screenPoint; print("EDGE \(what)をやめた \(Int(p.x)),\(Int(p.y))")
        _ = test?.rec("（Dock の見張り）\(what)の位置", "画面の中", "\(Int(p.x)),\(Int(p.y)) は画面の外か下の端なので、しなかった（テストの位置の計算を直す）", false)
    }
}

extension XCUICoordinate {
    @objc func edge_hover() { (EdgeGuard.inside(screenPoint) ? self : EdgeGuard.moved(self)).edge_hover() }
    @objc func edge_click() { EdgeGuard.inside(screenPoint) ? edge_click() : EdgeGuard.stop("クリック", self) }
    @objc func edge_doubleClick() { EdgeGuard.inside(screenPoint) ? edge_doubleClick() : EdgeGuard.stop("ダブルクリック", self) }
    @objc func edge_rightClick() { EdgeGuard.inside(screenPoint) ? edge_rightClick() : EdgeGuard.stop("右クリック", self) }
    @objc func edge_scroll(byDeltaX x: CGFloat, deltaY y: CGFloat) { (EdgeGuard.inside(screenPoint) ? self : EdgeGuard.moved(self)).edge_scroll(byDeltaX: x, deltaY: y) }
    @objc func edge_drag(_ duration: TimeInterval, to other: XCUICoordinate) {
        guard EdgeGuard.inside(screenPoint) else { return EdgeGuard.stop("ドラッグの始め", self) }
        edge_drag(duration, to: EdgeGuard.inside(other.screenPoint) ? other : EdgeGuard.moved(other))
    }
    @objc func edge_drag(_ duration: TimeInterval, to other: XCUICoordinate, velocity: XCUIGestureVelocity, hold: TimeInterval) {
        guard EdgeGuard.inside(screenPoint) else { return EdgeGuard.stop("ドラッグの始め", self) }
        edge_drag(duration, to: EdgeGuard.inside(other.screenPoint) ? other : EdgeGuard.moved(other), velocity: velocity, hold: hold)
    }
}
