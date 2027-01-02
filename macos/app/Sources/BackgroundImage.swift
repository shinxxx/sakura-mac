// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import Carbon.HIToolbox
import EditorBridge

/// 第 72 步（差異表 14）：タイプ別設定『ウィンドウ』の背景画像（原版 CEditDoc::SetBackgroundImage・CEditView::DrawBackImage）。
/// 第 72 步（差異表 15）：起動時のIME（原版 CDocEditor::SetImeMode）。
extension EditorTextView {
    /// 読んだ画像（パスごと。ファイルが変わったら更新日時で、読めなかったものは新しい許可があったら読み直す）
    private static var imageCache: [String: (date: Date?, generation: Int, image: NSImage?)] = [:]

    /// 背景画像のファイル（相対パスは設定ファイルのフォルダーから。原版 GetInidirOrExedir）
    static func backgroundImageURL(_ setting: String) -> URL? {
        guard !setting.isEmpty else { return nil }
        if setting.hasPrefix("/") { return URL(fileURLWithPath: setting) }
        let iniFolder = (EditorCore.settingsFilePath as NSString).deletingLastPathComponent
        return URL(fileURLWithPath: (iniFolder as NSString).appendingPathComponent(setting))
    }

    static func backgroundImage(_ setting: String) -> NSImage? {
        guard let url = backgroundImageURL(setting) else { return nil }
        let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        if let cached = imageCache[url.path], cached.date == date, cached.image != nil || cached.generation == BookmarkStore.generation { return cached.image }
        // 沙盒：再起動のあとは、選んだときに残した書签（またはフォルダーの許可）で権限を取り戻して読む（第 8 次全面测试 B21）
        // 1.0.2（卡死测试）：描いている途中なので、外れているネットワークのボリュームにはつなぎに行かない（描くたびに何十秒も止まった）。
        // 裏でつないで、つながったら描き直す
        FolderAccess.shared.startAccess(file: url.path, mounting: false)
        let image = BookmarkStore.settingFiles.withAccess(path: url.path, mounting: false) { (try? Data(contentsOf: url)).flatMap { NSImage(data: $0) } }
        if let image { useSizeInPixels(image) }
        imageCache[url.path] = (date, BookmarkStore.generation, image)
        if image == nil {
            BookmarkStore.settingFiles.connect(path: url.path) { connected in
                guard connected else { return }
                imageCache[url.path] = nil
                for controller in EditorWindowController.allControllers { controller.panes.forEach { $0.needsDisplay = true } }
            }
        }
        return image
    }

    /// 第 8 次全面测试（C12）：画像の 1 画素を 1 点で描く（原版は画素の大きさ。解像度（dpi）の情報で大きさを変えない）
    static func useSizeInPixels(_ image: NSImage) {
        guard let rep = image.representations.max(by: { $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh }),
              rep.pixelsWide > 0, rep.pixelsHigh > 0, rep.size.width > 0, rep.size.height > 0 else { return }	// PDF などは画素がない
        image.size = NSSize(width: image.size.width * CGFloat(rep.pixelsWide) / rep.size.width,
                            height: image.size.height * CGFloat(rep.pixelsHigh) / rep.size.height)
    }

    /// 第 8 次全面测试（C36）：スクロールに付いて動かない背景画像があれば、スクロールしたら全部描き直す
    /// （原版 CEditView::ScrollDraw の bBackImgFixed。macOS は描いてある画面をそのまま動かすので、画像も一緒に動いていた）
    func redrawFixedBackgroundImage() {
        let origin = visibleRect.origin, old = backgroundScrollOrigin
        backgroundScrollOrigin = origin
        guard origin != old, !settings.backgroundImagePath.isEmpty, !isMiniMapRenderer else { return }
        if (origin.x != old.x && !settings.backgroundImageScrollX) || (origin.y != old.y && !settings.backgroundImageScrollY) {
            needsDisplay = true
        }
    }

    /// 画像を置く枠（原版 DrawBackImage）。area は文字の領域（画面に見えている部分）、scroll は横・縦のスクロール量（点）
    static func backgroundImageOrigins(area: NSRect, imageSize: NSSize, position: Int, offset: NSPoint,
                                       repeatX: Bool, repeatY: Bool, scrollX: Bool, scrollY: Bool, scroll: NSPoint,
                                       tileX: Int = 1, tileY: Int = 1, cover: NSRect? = nil) -> [NSPoint] {
        let cover = cover ?? area
        let w = max(1, imageSize.width), h = max(1, imageSize.height)
        var left: CGFloat, top: CGFloat
        switch position {
        case 1, 3, 8: left = area.maxX - w				// 右
        case 4, 5, 6: left = area.minX + floor(area.width / 2) - floor(w / 2)	// 中央
        default: left = area.minX						// 左
        }
        switch position {
        case 2, 3, 6: top = area.maxY - h				// 下
        case 4, 7, 8: top = area.minY + floor(area.height / 2) - floor(h / 2)	// 中央
        default: top = area.minY						// 上
        }
        left += offset.x
        top += offset.y
        // スクロールに合わせて動かす
        if scrollX { left -= repeatX ? scroll.x.truncatingRemainder(dividingBy: w) : scroll.x }
        if scrollY { top -= repeatY ? scroll.y.truncatingRemainder(dividingBy: h) : scroll.y }
        // 繰り返すときは領域の左上より前から並べる
        if repeatX && left > cover.minX { left = cover.minX + (left - cover.minX).truncatingRemainder(dividingBy: w) - w }
        if repeatY && top > cover.minY { top = cover.minY + (top - cover.minY).truncatingRemainder(dividingBy: h) - h }
        let stepX = w * CGFloat(tileX), stepY = h * CGFloat(tileY)
        // 1.0.2：領域より前の見えない分は飛ばす（位置のずれが大きな負の数だと、1 回描くのに何億回も回って止まった。卡死测试）
        if repeatX && left + stepX <= cover.minX { left += ((cover.minX - left) / stepX).rounded(.down) * stepX }
        if repeatY && top + stepY <= cover.minY { top += ((cover.minY - top) / stepY).rounded(.down) * stepY }
        var result: [NSPoint] = []
        var y = top
        repeat {
            var x = left
            repeat {
                if x + stepX > cover.minX && y + stepY > cover.minY { result.append(NSPoint(x: x, y: y)) }
                x += stepX
            } while repeatX && x < cover.maxX
            y += stepY
        } while repeatY && y < cover.maxY
        return result
    }

    /// 小さい画像を繰り返すときの枚数：256 点くらいまでまとめた 1 枚にして、描く回数を減らす
    /// （1×1 の画像では 1 回描くのに数十万枚になり、キーを押すたびに数秒止まった）
    static func backgroundTileCount(_ length: CGFloat, repeats: Bool) -> Int {
        repeats && length > 0 && length < 128 ? Int((256 / max(1, length)).rounded(.up)) : 1
    }

    private static var tileCache: (image: NSImage, x: Int, y: Int, tile: NSImage)?

    static func backgroundTile(_ image: NSImage, x: Int, y: Int) -> NSImage {
        if x == 1 && y == 1 { return image }
        if let cache = tileCache, cache.image === image, cache.x == x, cache.y == y { return cache.tile }
        let w = max(1, image.size.width), h = max(1, image.size.height), size = image.size
        let tile = NSImage(size: NSSize(width: w * CGFloat(x), height: h * CGFloat(y)), flipped: true) { _ in
            for row in 0..<y {
                for column in 0..<x {
                    image.draw(in: NSRect(origin: NSPoint(x: CGFloat(column) * w, y: CGFloat(row) * h), size: size),
                               from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
                }
            }
            return true
        }
        tileCache = (image, x, y, tile)
        return tile
    }

    /// 背景画像を描く（文字の背景色で塗った後）
    func drawBackgroundImage(_ dirtyRect: NSRect) {
        hasBackgroundImage = false
        guard !isMiniMapRenderer, let image = Self.backgroundImage(settings.backgroundImagePath) else { return }
        let visible = enclosingScrollView?.contentView.bounds ?? visibleRect	// 窓口の下にはみ出したペインでも、原版と同じくペインの大きさで決める
        let area = NSRect(x: visible.minX + textOriginX, y: visible.minY, width: max(0, visible.width - textOriginX), height: visible.height)
        guard area.width > 0, area.height > 0 else { return }
        hasBackgroundImage = true
        // macOS は、文書が窓口より少しだけ長いとき、見えていない所も先に描いておき、スクロールしても描き直さない。
        // 見えている領域だけに描くと、スクロールして見えてきた行に画像がない（S386）。描くところ全部に描く
        let top = min(area.minY, dirtyRect.minY), bottom = max(area.maxY, dirtyRect.maxY)
        // 行番号の所も（原版は左を切らない。行番号に背景色があれば、その上から塗られる）
        let cover = NSRect(x: visible.minX, y: top, width: max(area.maxX, dirtyRect.maxX) - visible.minX, height: bottom - top)
        let tileX = Self.backgroundTileCount(image.size.width, repeats: settings.backgroundImageRepeatX)
        let tileY = Self.backgroundTileCount(image.size.height, repeats: settings.backgroundImageRepeatY)
        let tile = Self.backgroundTile(image, x: tileX, y: tileY), size = tile.size
        let origins = Self.backgroundImageOrigins(
            area: area, imageSize: image.size, position: settings.backgroundImagePosition,
            offset: NSPoint(x: settings.backgroundImageOffsetX, y: settings.backgroundImageOffsetY),
            repeatX: settings.backgroundImageRepeatX, repeatY: settings.backgroundImageRepeatY,
            scrollX: settings.backgroundImageScrollX, scrollY: settings.backgroundImageScrollY,
            scroll: NSPoint(x: visible.minX, y: visible.minY), tileX: tileX, tileY: tileY, cover: cover)
        let fraction = CGFloat(max(0, min(255, settings.backgroundImageOpacity))) / 255
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: cover.intersection(dirtyRect)).addClip()
        for origin in origins {
            let rect = NSRect(origin: origin, size: size)
            guard rect.intersects(dirtyRect) else { continue }
            tile.draw(in: rect, from: .zero, operation: .sourceOver, fraction: fraction, respectFlipped: true, hints: nil)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: - 起動時のIME

    /// 起動時のIME で選ぶ入力ソース（原版 SetImeMode）。nil は変えない。
    /// ON/OFF（下位 2 ビット）：OFF は英字、ON は日本語。入力モード（上位）：1 全角英字 2 ひらがな 3 カタカナ 4 無変換（英字）。
    /// 入力モードだけの指定は、今が日本語入力のときだけ切り替える（原版は IME を開かずに変換モードだけ変える）
    enum ImeTarget: Equatable {
        case ascii, hiragana, katakana, fullWidthRoman
    }

    static func imeTarget(state: Int, japaneseActive: Bool) -> ImeTarget? {
        let onOff = state & 3
        let mode = state >> 2
        if onOff == 2 { return .ascii }
        let modeTarget: ImeTarget?
        switch mode {
        case 1: modeTarget = .fullWidthRoman
        case 2: modeTarget = .hiragana
        case 3: modeTarget = .katakana
        case 4: modeTarget = .ascii
        default: modeTarget = nil
        }
        if onOff == 1 { return modeTarget == .ascii ? .ascii : (modeTarget ?? .hiragana) }
        return japaneseActive ? modeTarget : nil
    }

    /// 単体テストで入力ソースを変えないように差し替える
    static var selectImeTarget: (ImeTarget) -> Void = { target in
        let properties = [kTISPropertyInputSourceIsEnabled as String: true] as CFDictionary
        guard let list = TISCreateInputSourceList(properties, false)?.takeRetainedValue() as? [TISInputSource] else { return }
        func identifier(_ source: TISInputSource) -> String {
            guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return "" }
            return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
        }
        let suffix: String
        switch target {
        case .ascii:
            if let ascii = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() { TISSelectInputSource(ascii) }
            return
        case .hiragana: suffix = ".Japanese"
        case .katakana: suffix = ".Japanese.Katakana"
        case .fullWidthRoman: suffix = ".Japanese.FullWidthRoman"
        }
        if let source = list.first(where: { let id = identifier($0); return id.contains("Kotoeri") && id.hasSuffix(suffix) }) {
            TISSelectInputSource(source)
        }
    }

    /// 今の入力ソースが日本語入力か
    static var isJapaneseInputActive: Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return false }
        let id = Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
        return id.contains("Kotoeri") && id.contains(".Japanese")
    }

    /// 起動時のIME を適用する（原版 CDocEditor::OnAfterLoad・CEditWnd の SetImeMode）
    func applyStartupIme() {
        guard !EditorTextView.romanInputOnly,
              let target = Self.imeTarget(state: settings.imeState, japaneseActive: Self.isJapaneseInputActive) else { return }
        Self.selectImeTarget(target)
    }
}
