// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// オートスクロール的状态（第 55 步。原版 CEditView 的 m_nAutoScrollMode 等）
final class AutoScrollState {
    /// 0：不在オートスクロール，1：按下了中ボタン（还没有开始），2：オートスクロール中（原版 m_nAutoScrollMode）
    var mode = 0
    /// 开始的位置（屏幕坐标。原版 m_cAutoScrollMousePos 是客户区坐标）
    var origin = NSPoint.zero
    /// 按着中ボタン拖动开始的（放开时结束。原版 m_bAutoScrollDragMode）
    var dragMode = false
    var vertical = false
    var horizontal = false
    var timer: Timer?
    /// 开始位置的图标（原版 CAutoScrollWnd：32×32 的子窗口）
    var marker: NSImageView?
}

/// オートスクロール（第 55 步。原版 CEditView::OnMBUTTONDOWN・OnMBUTTONUP・OnMOUSEMOVE 的オートスクロール部分、
/// AutoScrollEnter・AutoScrollExit・AutoScrollMove・AutoScrollOnTimer、CAutoScrollWnd、Command_AUTOSCROLL）。
///
/// - 共通設定 > キー割り当て 的「中クリック」分配的是オートスクロール（原版的默认）时：
///   点一下中ボタン开始，再点一下（或点左・右ボタン、执行别的命令）结束；按着中ボタン拖动时放开就结束。
/// - 0.2 秒一次（原版 SetTimer 200ms），按鼠标离开始位置的距离滚动：每 8 点 1 行（横是 1 桁），减去 1（原版 relPos / 8 再向 0 减 1）。
///   离开始位置 16 点以内光标是中间的形状。光标和开始位置的图标用原版的（src/main/resources/images/auto_scroll_*）。
/// - 内容比画面小的方向不滚动（原版 m_bAutoScrollVertical・Horizontal），两个方向都不能滚动时不开始。
/// - 「中クリック」分配了别的功能时，放开中ボタン时执行那个功能（原版 OnMBUTTONUP）。
extension EditorTextView {
    static let autoScrollCode = 30384	// F_AUTOSCROLL

    /// 鼠标的位置（屏幕坐标）。界面测试换成模拟的位置（UITesting 的鼠标通道）
    static var autoScrollMouseLocation: () -> NSPoint = { NSEvent.mouseLocation }
    /// 界面测试・单元测试用：不用计时器，自己调用 autoScrollTick
    static var autoScrollUsesTimer = true
    /// 界面测试用：滚动了几次（autoScrollTick 的次数）
    static var autoScrollTickCount = 0

    /// 中ボタン的修饰键 → 原版的 Shift・Ctrl・Alt（Mac 方案 ⌘ 是 Ctrl，Windows 方案 Control 是 Ctrl）
    static func mouseModifiers(_ flags: NSEvent.ModifierFlags) -> EditorKeyModifiers {
        var mods: EditorKeyModifiers = []
        if flags.contains(.shift) { mods.insert(.shift) }
        if flags.contains(.command) || flags.contains(.control) { mods.insert(.ctrl) }
        if flags.contains(.option) { mods.insert(.alt) }
        return mods
    }

    /// 中クリック分配的功能（原版 m_pKeyNameArr[MOUSEFUNCTION_CENTER]）
    static func middleButtonCommand(_ flags: NSEvent.ModifierFlags) -> Int {
        EditorCore.command(forMouseButton: 2, modifiers: mouseModifiers(flags))
    }

    /// 共通設定『全般』の「マウスボタン＋ホイールでページ・横スクロール」にこのボタンを選んでいる
    private static func scrollsWithWheel(button: Int) -> Bool {
        Ini.common.int("nPageScrollByWheel", default: 0) == button || Ini.common.int("nHorizontalScrollByWheel", default: 0) == button
    }

    // MARK: - 中ボタン（原版 OnMBUTTONDOWN・OnMBUTTONUP）

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2 else {
            if autoScroll.mode != 0 { autoScrollExit() }	// サイドボタン（原版 OnXLBUTTONDOWN）
            super.otherMouseDown(with: event)
            return
        }
        if Self.middleButtonCommand(event.modifierFlags) == Self.autoScrollCode {
            if autoScroll.mode != 0 {
                autoScrollExit()
                return
            }
            autoScroll.mode = 1
            autoScroll.origin = Self.autoScrollMouseLocation()
        }
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard event.buttonNumber == 2 else { return super.otherMouseDragged(with: event) }
        autoScrollMouseMoved()
    }

    override func otherMouseUp(with event: NSEvent) {
        // ボタンを押したままホイールでページ・横スクロールした後は、ボタンの機能をしない（原版 IsPageScrollByWheel・IsHScrollByWheel）
        if wheelScrolledWithButton, Self.scrollsWithWheel(button: event.buttonNumber) {
            wheelScrolledWithButton = false
            if autoScroll.mode == 1 { autoScroll.mode = 0 }
            return
        }
        guard event.buttonNumber == 2 else {
            // サイドボタン（原版 OnXLBUTTONUP・OnXRBUTTONUP。第 8 次全面测试 B16：前は割り当てた機能をしなかった）
            if event.buttonNumber == 3 || event.buttonNumber == 4 {
                let code = EditorCore.command(forMouseButton: event.buttonNumber, modifiers: Self.mouseModifiers(event.modifierFlags))
                if code != 0 {
                    CommandTable.perform(code, from: self)
                    return
                }
            }
            return super.otherMouseUp(with: event)
        }
        let code = Self.middleButtonCommand(event.modifierFlags)
        if code == Self.autoScrollCode {
            if autoScroll.mode == 1 {
                autoScroll.dragMode = false
                autoScrollEnter()
                return
            } else if autoScroll.mode == 2 && autoScroll.dragMode {
                autoScrollExit()
                return
            }
        } else if code != 0 {
            _ = CommandTable.perform(code, from: self)	// 原版 PostMessageCmd（CMD_FROM_MOUSE）
        }
        if autoScroll.mode != 0 { autoScrollExit() }
    }

    /// 鼠标移动（原版 OnMOUSEMOVE 的オートスクロール部分）。处理了时 true
    @discardableResult
    func autoScrollMouseMoved() -> Bool {
        switch autoScroll.mode {
        case 1:
            // 动得比双击的范围大（原版 SM_CXDOUBLECLK・SM_CYDOUBLECLK，Windows 是 4 像素）：拖动开始
            let p = Self.autoScrollMouseLocation()
            if 4 < abs(p.x - autoScroll.origin.x) || 4 < abs(p.y - autoScroll.origin.y) {
                autoScroll.dragMode = true
                autoScrollEnter()
            }
            return true
        case 2:
            autoScrollUpdateCursor()
            return true
        default:
            return false
        }
    }

    // MARK: - 命令（原版 Command_AUTOSCROLL）

    /// F_AUTOSCROLL：键盘・菜单・宏执行时，以现在的鼠标位置开始；オートスクロール中时结束
    @objc func autoScrollCommand(_ sender: Any?) {
        if autoScroll.mode == 0 {
            autoScroll.origin = Self.autoScrollMouseLocation()
            autoScroll.dragMode = false
            autoScrollEnter()
        } else {
            autoScrollExit()
        }
    }

    // MARK: - 开始・结束（原版 AutoScrollEnter・AutoScrollExit）

    func autoScrollEnter() {
        autoScroll.vertical = viewRowCount < displayLineCount + 2
        autoScroll.horizontal = visibleRect.width < bounds.width
        if !autoScroll.vertical && !autoScroll.horizontal {
            autoScroll.mode = 0
            return
        }
        autoScroll.mode = 2
        showAutoScrollMarker()
        if Self.autoScrollUsesTimer {
            let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.autoScrollTick() }
            RunLoop.main.add(timer, forMode: .common)
            autoScroll.timer = timer
        }
        Self.autoScrollCursor(autoScroll.vertical && autoScroll.horizontal ? "center" : (autoScroll.vertical ? "vertical" : "horizontal")).set()
    }

    func autoScrollExit() {
        if autoScroll.mode == 2 {
            autoScroll.timer?.invalidate()
            autoScroll.timer = nil
            autoScroll.marker?.removeFromSuperview()
            autoScroll.marker = nil
            NSCursor.iBeam.set()
        }
        autoScroll.mode = 0
    }

    /// 开始位置的图标（原版 CAutoScrollWnd：IDB_SCROLL_CENTER・VERTICAL・HORIZONTAL，开始位置在中间）
    private func showAutoScrollMarker() {
        autoScroll.marker?.removeFromSuperview()
        let name = autoScroll.vertical ? (autoScroll.horizontal ? "auto_scroll_center" : "auto_scroll_vertical") : "auto_scroll_horizontal"
        guard let host = enclosingScrollView ?? superview, let window,
              let url = Bundle(for: EditorTextView.self).url(forResource: name, withExtension: "bmp"),
              let image = NSImage(contentsOf: url) else { return }
        image.size = NSSize(width: 32, height: 32)	// BMP は 96 DPI（そのままだと 24 点になる）。原版と同じ 32
        let inWindow = window.convertPoint(fromScreen: autoScroll.origin)
        let center = host.convert(inWindow, from: nil)
        let marker = NSImageView(frame: NSRect(x: center.x - 16, y: center.y - 16, width: 32, height: 32))
        marker.image = image
        marker.imageScaling = .scaleNone
        marker.setAccessibilityIdentifier("autoScrollMarker")
        marker.setAccessibilityElement(true)
        marker.setAccessibilityRole(.image)
        marker.setAccessibilityLabel(name)
        host.addSubview(marker, positioned: .above, relativeTo: nil)
        autoScroll.marker = marker
    }

    // MARK: - 滚动（原版 AutoScrollOnTimer・AutoScrollMove）

    /// 鼠标离开始位置的距离（原版的客户区坐标：右、下是正）
    var autoScrollOffset: (x: Int, y: Int) {
        let p = Self.autoScrollMouseLocation()
        return (Int((p.x - autoScroll.origin.x).rounded(.towardZero)), Int((autoScroll.origin.y - p.y).rounded(.towardZero)))
    }

    /// 一次滚动的量（原版：relPos / 8，再向 0 靠近 1）。x 是桁，y 是行
    static func autoScrollStep(_ offset: (x: Int, y: Int)) -> (x: Int, y: Int) {
        func step(_ v: Int) -> Int {
            let s = v / 8	// C++ の整数除算と同じく 0 方向に切り捨て
            return s < 0 ? s + 1 : (s > 0 ? s - 1 : 0)
        }
        return (step(offset.x), step(offset.y))
    }

    /// 0.2 秒一次的滚动（原版 AutoScrollOnTimer）
    func autoScrollTick() {
        guard autoScroll.mode == 2 else { return }
        Self.autoScrollTickCount += 1
        let s = Self.autoScrollStep(autoScrollOffset)
        var x = visibleRect.minX
        var y = visibleRect.minY
        if autoScroll.horizontal {
            let maxX = max(0, bounds.width - visibleRect.width)
            x = min(max(0, x + CGFloat(s.x) * charWidth), maxX)
        }
        if autoScroll.vertical {
            let top = max(0, topVisibleRow + s.y)
            let maxY = max(0, bounds.height - visibleRect.height)
            y = min(max(0, lineTop(top) - topMargin), maxY)
        }
        if x != visibleRect.minX || y != visibleRect.minY { scroll(NSPoint(x: x, y: y)) }
        autoScrollUpdateCursor()
    }

    /// 光标的形状（原版 AutoScrollMove：16 点以内是中间）
    func autoScrollUpdateCursor() {
        Self.autoScrollCursor(autoScrollCursorName).set()
    }

    /// 现在的光标的名字（原版 IDC_CURSOR_AUTOSCROLL_*：center、up、down、left、right、up_left 等）
    var autoScrollCursorName: String {
        let rel = autoScrollOffset
        let ix = (!autoScroll.horizontal || abs(rel.x) < 16) ? 0 : (rel.x < 0 ? 1 : 2)
        let iy = (!autoScroll.vertical || abs(rel.y) < 16) ? 0 : (rel.y < 0 ? 1 : 2)
        let names = [["center", "up", "down"], ["left", "up_left", "down_left"], ["right", "up_right", "down_right"]]
        var name = names[ix][iy]
        if name == "center" {
            if !autoScroll.vertical {
                name = "horizontal"
            } else if !autoScroll.horizontal {
                name = "vertical"
            }
        }
        return name
    }

    // MARK: - 原版的光标（.cur）

    private static var cursorCache: [String: NSCursor] = [:]

    /// 原版的光标 auto_scroll_<name>.cur。读不了时用十字
    static func autoScrollCursor(_ name: String) -> NSCursor {
        originalCursor("auto_scroll_" + name) ?? .crosshair
    }

    /// 原版的光标（Resources/AutoScroll の <resource>.cur）
    static func originalCursor(_ resource: String) -> NSCursor? {
        if let cursor = cursorCache[resource] { return cursor }
        let cursor = Bundle(for: EditorTextView.self).url(forResource: resource, withExtension: "cur")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap(WindowsCursor.init(data:))
            .map { NSCursor(image: $0.image, hotSpot: NSPoint(x: $0.hotSpotX, y: $0.hotSpotY)) }
        cursorCache[resource] = cursor
        return cursor
    }
}

/// Windows 的光标文件（.cur）：单色（1 bpp。第 55 步：オートスクロール的光标）和 16 色（4 bpp。インクリメンタルサーチ的光标）的 XOR・AND 掩码
struct WindowsCursor {
    let width: Int
    let height: Int
    let hotSpotX: Int
    let hotSpotY: Int
    /// 每个点：nil 透明，true 白，false 黑（XOR・AND 都是 1 的反转显示也画成黑）。从上到下
    var pixels: [[Bool?]] { colors.map { $0.map { color in color.map { $0 == 0xffffff } } } }
    /// 每个点的颜色（0xRRGGBB）。nil 透明
    let colors: [[UInt32?]]

    init?(data: Data) {
        let b = [UInt8](data)
        func u16(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        // ICONDIR（reserved 0、type 2 = カーソル、个数）+ ICONDIRENTRY（宽、高、色数、0、hotspot x・y、大小、位置）
        guard b.count >= 22, u16(0) == 0, u16(2) == 2, u16(4) >= 1 else { return nil }
        let w = b[6] == 0 ? 256 : Int(b[6]), h = b[7] == 0 ? 256 : Int(b[7])
        let offset = u32(18)
        // BITMAPINFOHEADER（高是 XOR + AND 的 2 倍）、调色板（2 色或 16 色，B G R 0）、XOR 掩码、AND 掩码（都是从下往上，一行 4 字节对齐）
        guard b.count >= offset + 40, u32(offset) == 40, [1, 4].contains(u16(offset + 14)) else { return nil }
        let bits = u16(offset + 14), palette = offset + 40
        let xorStride = (w * bits + 31) / 32 * 4, andStride = (w + 31) / 32 * 4
        let xorStart = palette + 4 << bits, andStart = xorStart + xorStride * h
        guard b.count >= andStart + andStride * h else { return nil }
        /// 1 个点的值（从下往上，左边是高位）
        func value(_ start: Int, _ stride: Int, _ bits: Int, _ x: Int, _ y: Int) -> Int {
            Int(b[start + (h - 1 - y) * stride + x * bits / 8]) >> (8 - bits - x * bits % 8) & (1 << bits - 1)
        }
        var colors: [[UInt32?]] = []
        for y in 0..<h {
            var line: [UInt32?] = []
            for x in 0..<w {
                let color = palette + value(xorStart, xorStride, bits, x, y) * 4
                let rgb = UInt32(b[color + 2]) << 16 | UInt32(b[color + 1]) << 8 | UInt32(b[color])
                if value(andStart, andStride, 1, x, y) != 0 {
                    line.append(rgb == 0 ? nil : 0)
                } else {
                    line.append(rgb)
                }
            }
            colors.append(line)
        }
        width = w
        height = h
        hotSpotX = u16(10)
        hotSpotY = u16(12)
        self.colors = colors
    }

    var image: NSImage {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: width * 4, bitsPerPixel: 32)!
        let data = rep.bitmapData!
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let color = colors[y][x], rgb = color ?? 0
                data[i] = UInt8(rgb >> 16 & 255); data[i + 1] = UInt8(rgb >> 8 & 255); data[i + 2] = UInt8(rgb & 255)
                data[i + 3] = color == nil ? 0 : 255
            }
        }
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(rep)
        return image
    }
}
