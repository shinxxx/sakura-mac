// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 第 59 步：マクロの IsIncludeClipboardFormat・GetClipboardByFormat・SetClipboardByFormat（原版 CMacro.cpp →
/// CClipboard::IsIncludeClipboardFormat・GetClipboardByFormat・SetClipboardByFormat）。
///
/// 原版の引数は Windows のクリップボード形式の名前（「CF_UNICODETEXT」等の標準形式、数値、RegisterClipboardFormat の名前）。
/// Mac 版は NSPasteboard の型に対応させる：
///
/// | 原版の形式 | Mac の型 | バイト列（mode -1 以上） |
/// | --- | --- | --- |
/// | CF_UNICODETEXT (13) | public.utf8-plain-text（文字） | UTF-16LE＋NUL 2 バイト（Windows と同じ） |
/// | CF_TEXT (1)・CF_OEMTEXT (7) | 文字 | Shift_JIS＋NUL（日本語版 Windows が CF_UNICODETEXT から作るのと同じ） |
/// | SAKURAClipW | 文字（読めないバイトがあるときは rawTextType も） | 文字数（int32）＋UTF-16LE＋NUL 2 バイト（原版 SetText と同じ） |
/// | HTML Format | public.html | 原版 SetHtmlText と同じ CF_HTML（ヘッダー＋UTF-8＋NUL） |
/// | CF_HDROP (15) | ファイルの URL | 文字（mode -2）だけ：パス（複数なら各行に改行） |
/// | MSDEVColumnSelect・MSDEVLineSelect 等 | Sakura の矩形・行コピーの印 | そのまま |
/// | その他の名前 | 「.」を含めばその型（Mac の UTI）、含まなければ jp.sakura-editor.clipboard.名前（小文字） | そのまま |
///
/// CF_BITMAP 等の Mac に対応のない標準形式は「ない」（取得は空、設定は失敗）。
extension EditorTextView {
    /// 形式の種類
    enum ClipboardFormat: Equatable {
        case unicodeText			// CF_UNICODETEXT
        case ansiText				// CF_TEXT
        case oemText				// CF_OEMTEXT
        case sakura					// SAKURAClipW
        case html					// HTML Format
        case fileList				// CF_HDROP
        case custom(NSPasteboard.PasteboardType)
        case unsupported			// Mac に対応のない標準形式
        case invalid				// 名前が空（原版 (CLIPFORMAT)-1）
    }

    /// 原版 sClipFormatNames（CClipboard.cpp）と標準形式の番号
    static let standardClipboardFormats: [(name: String, id: Int)] = [
        ("CF_TEXT", 1), ("CF_BITMAP", 2), ("CF_METAFILEPICT", 3), ("CF_SYLK", 4), ("CF_DIF", 5), ("CF_TIFF", 6),
        ("CF_OEMTEXT", 7), ("CF_DIB", 8), ("CF_PALETTE", 9), ("CF_PENDATA", 10), ("CF_RIFF", 11), ("CF_WAVE", 12),
        ("CF_UNICODETEXT", 13), ("CF_ENHMETAFILE", 14), ("CF_HDROP", 15), ("CF_LOCALE", 16), ("CF_DIBV5", 17),
    ]

    /// 原版 GetClipFormat：標準形式の名前（大文字小文字を区別しない）、数字だけなら番号、ほかは登録形式の名前
    static func clipboardFormat(named name: String) -> ClipboardFormat {
        if name.isEmpty { return .invalid }
        var id: Int?
        if let standard = standardClipboardFormats.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            id = standard.id
        } else if name.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) }) {
            id = Int(name).map { $0 & 0xFFFF } ?? -1	// (CLIPFORMAT)_wtoi
        }
        if let id {
            switch id {
            case 13: return .unicodeText
            case 1: return .ansiText
            case 7: return .oemText
            case 15: return .fileList
            default: return .unsupported
            }
        }
        // RegisterClipboardFormat の名前（大文字小文字を区別しない）
        switch name.lowercased() {
        case "sakuraclipw": return .sakura
        case "html format": return .html
        case "msdevcolumnselect": return .custom(columnSelectType)
        case "msdevlineselect", "visualstudioeditoroperationslinecutcopyclipboardtag": return .custom(lineSelectType)
        default: break
        }
        if name.contains(".") { return .custom(NSPasteboard.PasteboardType(name)) }	// Mac の型（UTI）
        return .custom(NSPasteboard.PasteboardType("jp.sakura-editor.clipboard." + name.lowercased()))	// 原版の登録形式も大文字小文字を区別しない
    }

    /// 文字（原版 CF_UNICODETEXT・SAKURAClipW・CF_OEMTEXT）があるか
    private var pasteboardHasText: Bool {
        pasteboard.types?.contains(.string) ?? false
    }

    private var pasteboardFileURLs: [URL] {
        (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    // MARK: - 読めないバイトのある文字（第 8 次全面测试 B23）

    /// 文字コードで読めないバイト（原版と同じで、対になっていないサロゲート U+DC80〜DCFF の 1 文字）が 1 つでもある文字は UTF-8 に
    /// できないので、macOS のクリップボードでは丸ごと空になる（setString は true を返す。NSPasteboardItem では例外）。
    /// ほかの App のためには U+FFFD に変えた文字を、Sakura のためにはそのままの文字（UTF-16LE。原版の SAKURAClipW に当たる）を入れる
    static let rawTextType = NSPasteboard.PasteboardType("jp.sakura-editor.SAKURAClipW")

    /// クリップボードに入れる中身。raw は読めないバイトがあるときだけ（rawTextType に入れる）
    static func pasteboardContents(_ text: String) -> (text: String, raw: Data?) {
        guard hasLoneSurrogate(text) else { return (text, nil) }
        let units = utf16Units(text)
        return (String(decoding: units, as: UTF16.self), units.withUnsafeBytes { Data($0) })
    }

    /// クリップボードの文字。読めないバイトも元のまま
    static func text(on pasteboard: NSPasteboard) -> String? {
        guard let data = pasteboard.data(forType: rawTextType) else { return pasteboard.string(forType: .string) }
        let units = [unichar](unsafeUninitializedCapacity: data.count / 2) { buffer, count in
            count = data.copyBytes(to: UnsafeMutableRawBufferPointer(buffer)) / 2
        }
        return NSString(characters: units, length: units.count) as String	// String(utf16CodeUnits:) 等では U+FFFD になることがある
    }

    /// 文字だけを入れる（ほかの形式は残す）
    static func addText(_ text: String, to pasteboard: NSPasteboard) -> Bool {
        let contents = pasteboardContents(text)
        guard contents.raw != nil || pasteboard.types?.contains(rawTextType) == true else {
            pasteboard.addTypes([.string], owner: nil)
            return pasteboard.setString(text, forType: .string)
        }
        // 前のそのままの文字が残っていると、貼り付けで前の文字になるので、一緒に入れ替える
        pasteboard.addTypes([.string, rawTextType], owner: nil)
        let ok = pasteboard.setString(contents.text, forType: .string)
        return pasteboard.setData(contents.raw ?? utf16Units(text).withUnsafeBytes { Data($0) }, forType: rawTextType) && ok
    }

    /// ドラッグする文字（矩形なら、落とした所で矩形貼り付けになる目印も。原版 CDataObject( …, IsBoxSelecting() )）
    static func dragWriter(_ text: String, box: Bool) -> NSPasteboardWriting {
        let contents = pasteboardContents(text)
        if contents.raw == nil && !box { return text as NSString }
        let writer = NSPasteboardItem()
        writer.setString(contents.text, forType: .string)
        if let raw = contents.raw { writer.setData(raw, forType: rawTextType) }
        if box { writer.setData(Data(), forType: columnSelectType) }
        return writer
    }

    private static func utf16Units(_ text: String) -> [unichar] {
        let string = text as NSString
        return [unichar](unsafeUninitializedCapacity: string.length) { buffer, count in
            count = string.length
            if let base = buffer.baseAddress { string.getCharacters(base, range: NSRange(location: 0, length: count)) }
        }
    }

    /// 対になっていないサロゲートがあるか。大きい文字でも遅くならないように、サロゲートのない部分はまとめて調べる
    static func hasLoneSurrogate(_ text: String) -> Bool {
        let string = text as NSString, length = string.length
        var index = 0, lead = false
        return withUnsafeTemporaryAllocation(of: unichar.self, capacity: max(1, min(length, 1 << 15))) { buffer in
            guard let base = buffer.baseAddress else { return false }
            while index < length {
                let count = min(buffer.count, length - index)
                string.getCharacters(base, range: NSRange(location: index, length: count))
                index += count
                var surrogates: UInt16 = 0
                for i in 0..<count { surrogates |= base[i] & 0xF800 == 0xD800 ? 1 : 0 }
                if surrogates == 0 {
                    if lead { return true }
                    continue
                }
                for i in 0..<count {
                    let kind = base[i] & 0xFC00
                    if lead != (kind == 0xDC00) { return true }	// 前半の後が後半でない・前半なしの後半
                    lead = kind == 0xD800
                }
            }
            return lead
        }
    }

    /// 貼り付ける文字（原版 CClipboard::GetText）。文字がなくてもファイルがあれば、ファイルのパス（2 つ以上なら 1 つごとに改行。CF_HDROP）。
    /// Finder はファイルと一緒にファイル名だけの文字も入れるので、文字がファイル名のときもパスにする（前はファイル名が貼り付いた）。
    /// ほかの App がファイルと一緒に入れた別の文字は、その文字のまま（第 8 次全面测试 D32）
    var pasteboardText: String? {
        let text = Self.text(on: pasteboard), urls = pasteboardFileURLs
        guard !urls.isEmpty, text.map({ Self.isFileNames($0, of: urls) }) ?? true else { return text }
        let eol = EditorCore.text(ofEol: document.newLineEol)
        return urls.map { $0.path + (urls.count > 1 ? eol : "") }.joined()
    }

    /// 貼り付ける文字（空の文字列も）があるか（メニュー・ツールバーの有効・無効）。中身は読まない：ツールバーは 1 字打つごとに調べるので、
    /// 大きい文字がクリップボードにあると打鍵が遅くなる（20 MB で 1 回 65 ms。第 8 次全面测试 D36）
    static func hasPasteText(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.availableType(from: [.string]) != nil || pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    /// 文字がこれらのファイルの名前だけか（順番通り、1 行に 1 つ）。Finder の表示名（「:」は「/」、拡張子を隠した名前、日本語のフォルダー名）も
    static func isFileNames(_ text: String, of urls: [URL]) -> Bool {
        let lines = text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline).map(String.init)
        return lines.count == urls.count && zip(lines, urls).allSatisfy { line, url in
            let name = url.lastPathComponent
            return line == name || line == name.replacingOccurrences(of: ":", with: "/") || line == FileManager.default.displayName(atPath: url.path)
        }
    }

    /// IsIncludeClipboardFormat（原版 IsClipboardFormatAvailable）
    func macroIsIncludeClipboardFormat(_ name: String) -> Bool {
        switch Self.clipboardFormat(named: name) {
        case .unicodeText, .ansiText, .oemText, .sakura: return pasteboardHasText
        case .html: return pasteboard.types?.contains(Self.htmlType) ?? false
        case .fileList: return !pasteboardFileURLs.isEmpty
        case .custom(let type): return pasteboard.types?.contains(type) ?? false
        case .unsupported, .invalid: return false
        }
    }

    /// 形式のバイト列（Windows のクリップボードの GlobalLock の中身に相当）。ないときは nil
    func clipboardData(_ format: ClipboardFormat) -> Data? {
        switch format {
        case .unicodeText:
            guard let text = Self.text(on: pasteboard) else { return nil }
            return Self.utf16le(text) + Data([0, 0])
        case .ansiText, .oemText:
            guard let text = pasteboard.string(forType: .string) else { return nil }
            return (EditorCore.clipboardEncode(text, mode: Int(ECEncodingSJIS), endMode: 1)) ?? Data([0])
        case .sakura:
            guard let text = Self.text(on: pasteboard) else { return nil }
            var length = Int32(text.utf16.count).littleEndian
            return Data(bytes: &length, count: 4) + Self.utf16le(text) + Data([0, 0])
        case .html:
            guard let data = pasteboard.data(forType: Self.htmlType) else { return nil }
            return EditorCore.cfHtml(fromFragment: EditorCore.fragment(fromCfHtml: data))
        case .custom(let type):
            return pasteboard.data(forType: type)
        case .fileList, .unsupported, .invalid:
            return nil
        }
    }

    static func utf16le(_ text: String) -> Data {
        var data = Data()
        for unit in text.utf16 { data.append(UInt8(unit & 0xFF)); data.append(UInt8(unit >> 8)) }
        return data
    }

    /// GetClipboardByFormat（原版 CClipboard::GetClipboardByFormat）。mode -2 は通常のサクラの処理（文字）、
    /// -1 はバイナリ（1 バイト → U+00～U+FF）、ほかは文字コード（ECodeType。無効な値は自動判別）
    func macroGetClipboardByFormat(_ name: String, mode: Int, endMode: Int) -> String {
        let format = Self.clipboardFormat(named: name)
        guard macroIsIncludeClipboardFormat(name) else { return "" }
        if mode == -2 {
            // 原版 GetText（uGetFormat の形式だけ）：SAKURAClipW・CF_UNICODETEXT・CF_OEMTEXT・CF_HDROP（CF_TEXT 等は空）
            switch format {
            case .unicodeText, .sakura, .oemText:
                return Self.text(on: pasteboard) ?? ""
            case .fileList:
                let urls = pasteboardFileURLs
                let eol = EditorCore.text(ofEol: document.newLineEol)
                return urls.map { $0.path + (urls.count > 1 ? eol : "") }.joined()
            default:
                return ""
            }
        }
        guard let data = clipboardData(format) else { return "" }
        return document.clipboardDecode(data, mode: mode, endMode: endMode) ?? ""
    }

    /// SetClipboardByFormat（原版 CClipboard::SetClipboardByFormat）。クリップボードは空にしないで、この形式を足す（置き換える）
    func macroSetClipboardByFormat(_ text: String, name: String, mode: Int, endMode: Int) -> Bool {
        let format = Self.clipboardFormat(named: name)
        if format == .invalid { return false }
        if mode == -2 {
            // CF_UNICODETEXT・SAKURAClipW だけ
            guard format == .unicodeText || format == .sakura else { return false }
            _ = Self.addText(text, to: pasteboard)
            // 原版 SetText は形式を一つに限ると、もう片方（CF_UNICODETEXT・SAKURAClipW）を作らないので失敗を返す（設定はされる）
            return false
        }
        guard let data = EditorCore.clipboardEncode(text, mode: mode, endMode: endMode) else { return false }
        switch format {
        case .unicodeText:
            // バイト列を CF_UNICODETEXT として読む（Windows は wcsnlen で読む）
            let units = stride(from: 0, to: data.count - 1, by: 2).map { UInt16(data[data.startIndex + $0]) | UInt16(data[data.startIndex + $0 + 1]) << 8 }
            let end = units.firstIndex(of: 0) ?? units.count
            return Self.addText(NSString(characters: units, length: end) as String, to: pasteboard)
        case .ansiText, .oemText:
            let bytes = data.prefix(while: { $0 != 0 })
            let decoded = document.clipboardDecode(Data(bytes), mode: Int(ECEncodingSJIS), endMode: 0) ?? ""
            return Self.addText(decoded, to: pasteboard)
        case .sakura:
            // 文字数（int32）＋UTF-16LE
            guard data.count >= 4 else { return false }
            let count = data.prefix(4).withUnsafeBytes { Int(Int32(littleEndian: $0.loadUnaligned(as: Int32.self))) }
            let body = data.dropFirst(4)
            let units = stride(from: 0, to: body.count - 1, by: 2).map { UInt16(body[body.startIndex + $0]) | UInt16(body[body.startIndex + $0 + 1]) << 8 }
            return Self.addText(NSString(characters: units, length: max(0, min(count, units.count))) as String, to: pasteboard)
        case .html:
            // CF_HTML（または HTML そのもの）→ public.html は文書（StartFragment・EndFragment の目印つき）
            pasteboard.addTypes([Self.htmlType], owner: nil)
            return pasteboard.setData(Data(Self.htmlDocument(fragment: EditorCore.fragment(fromCfHtml: data)).utf8), forType: Self.htmlType)
        case .custom(let type):
            pasteboard.addTypes([type], owner: nil)
            return pasteboard.setData(data, forType: type)
        case .fileList, .unsupported, .invalid:
            return false
        }
    }
}
