// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import CoreText
import EditorBridge

/// 自绘的文本视图（原版的 CEditView）。
///
/// - 第 25 步：输入法（NSTextInputClient）。
/// - 第 27 步：按核心库的排版（原版的 CLayoutMgr）显示：自动换行、TAB 的展开、
///   TAB・全角空白・改行・折り返し・EOF 的记号、行号。字符放在核心库算出的位置上
///   （与原版用 ExtTextOut 的文字间隔数组逐字放置相同），所以换行位置、TAB 位置与原版一致。
///
/// - 第 28 步：按类型别设置的颜色绘制（与原版相同，深色模式下编辑区也用设置的颜色），
///   光标（闪烁、输入法打开时的颜色）、カーソル行アンダーライン、选择范围（普通和矩形）、字体的选择。
///
/// 未确定文字（marked text）不放进文档，只在画面上插在光标的位置显示，确定时才写进文档。
/// 这样输入中的变化不进撤销记录，与原版相同（原版在确定时才收到文字）。
/// 未确定文字显示在光标所在的排版行里，后面的文字往右让开（不重新换行）。
///
/// NSTextInputClient 用的位置是“虚拟文字”里的 UTF-16 下标：文档全文在光标的位置插入未确定文字。
/// 没有未确定文字时就是文档全文的下标。
final class EditorTextView: NSView, NSTextInputClient, NSMenuItemValidation, NSFontChanging {
    /// 默认的字体（第 27 步，2026-12-01 改）。原版的默认是「ＭＳ ゴシック」10 点（13 像素）。
    ///
    /// Mac 版最初用 Menlo 13 点，日文・中文由系统换成苹方、ヒラギノ显示。但 Menlo 的英文一个字约 0.6 个字号宽，
    /// 汉字 1 个字号宽，比 2 个英文字窄：照原样画汉字之间像夹着空格，放大填满又显得大（shin 2026-12-01）。
    /// 现在默认用 App 同梱的「更纱黑体 Mono SC」（Sarasa Mono SC，BundledFonts.swift）：英文正好是汉字的一半宽，
    /// 汉字・假名・英文都不用放大，也没有空隙；0 带点、1 l I 好区分，适合写代码。
    /// 同一个字体里有大陆・台湾・日本的字形，按行切换（textLanguage(_:)）；编程用的连字（== -> 等）关掉（textAttributes）。
    /// 大小是 14 点：核心库的排版按整数点算宽度，13 点时英文 6.5 点会算成 7 点，汉字之间多出 1 点（CI 2026-12-01）。
    /// 14 点时英文正好 7 点、汉字正好 14 点
    static let defaultFontName = "Sarasa-Mono-SC-Regular"
    static let defaultFontSize = 14
    /// 默认字体没有时（App 的 Fonts/ 被删掉等）：Osaka−等幅（已经下载好时），最后是系统自带的 Menlo
    static let fallbackFontNames = ["Osaka-Mono", "Menlo"]

    /// 这台 Mac 上能用的默认字体（defaultFontName、fallbackFontNames 里第一个已经装好的）
    static var availableDefaultFontName: String {
        ([defaultFontName] + fallbackFontNames).first { isFontInstalled($0) } ?? "Menlo"
    }

    /// 这个字体现在已经能用吗（只看已经启用的字体，不会引起下载）。
    /// 可下载字体还没下载时不能用 `NSFont(name:)` 试：系统（FontRegistryUIAgent）会弹出“要下载字体吗”的对话框，
    /// 挡住 App 的画面（CI 2026-12-01，界面测试 6 个因此失败）
    static func isFontInstalled(_ name: String) -> Bool {
        installedFontNames.contains(name)
    }

    /// 已经启用的字体的名字。每开一个窗口都问系统要一遍很慢（性能第 4 步），记下来；字体装了・删了时（系统的通知）作废
    static var installedFontNames: Set<String> {
        if let cached = installedFontNamesCache { return cached }
        if fontsChangedObserver == nil {
            fontsChangedObserver = NotificationCenter.default.addObserver(
                forName: kCTFontManagerRegisteredFontsChangedNotification as NSNotification.Name, object: nil, queue: nil) { _ in
                installedFontNamesCache = nil
            }
        }
        let names = Set(CTFontManagerCopyAvailablePostScriptNames() as? [String] ?? [])
        installedFontNamesCache = names
        return names
    }
    static var installedFontNamesCache: Set<String>?
    private static var fontsChangedObserver: NSObjectProtocol?

    /// 用户自己选过字体吗（没选过时用默认字体）
    static var hasUserFont: Bool {
        UserDefaults.standard.string(forKey: fontNameKey) != nil
    }

    /// 现在的字体（第 28 步：設定 > フォント設定）。排版（核心库）和绘制必须用同一个字体。
    /// 共通设置窗口（第 39 步）之前，暂时存在 UserDefaults 里
    static var fontName: String {
        UserDefaults.standard.string(forKey: fontNameKey) ?? availableDefaultFontName
    }
    static var fontSize: Int {
        let size = UserDefaults.standard.integer(forKey: fontSizeKey)
        return size > 0 ? size : defaultFontSize
    }
    private static let fontNameKey = "EditorFontName"
    private static let fontSizeKey = "EditorFontSize"

    /// フォントサイズ拡大／縮小（第 34 步）的倍率（原版 CEditDoc::m_nCurrentZoom）。不保存，字体设置改变时回到 1
    private(set) static var fontZoom: Double = 1.0
    /// 拡大／縮小后的大小（点）。没有拡大／縮小时 nil
    private(set) static var zoomedFontSize: Int?
    /// 显示用的大小：拡大／縮小中是那个大小，否则是设置的大小
    static var displayFontSize: Int { zoomedFontSize ?? fontSize }

    /// フォントサイズ拡大／縮小：按原版的倍率表移动 steps 级（Mac 版的排版字体只能用整数点，按 1 点取整）。
    /// 不能再变时返回 false
    @discardableResult
    static func zoomFont(steps: Int) -> Bool {
        var size = 0.0
        var zoom = 1.0
        guard EditorCore.zoomFontSize(Double(fontSize), zoom: fontZoom, steps: steps, unit: 1,
                                      size: &size, newZoom: &zoom) else { return false }
        fontZoom = zoom
        let points = max(1, Int(size))
        zoomedFontSize = (zoom == 1.0 && points == fontSize) ? nil : points
        changeLayoutFont(name: fontName, size: displayFontSize)
        return true
    }

    /// 第 55 步：宏 SetFontSize の一時的な大きさ（mode 2。原版 m_lfCur・m_nPointSizeCur、倍率は 1 に戻る）
    static func setTemporaryFontSize(_ points: Int) {
        fontZoom = 1.0
        zoomedFontSize = points == fontSize ? nil : max(1, points)
        changeLayoutFont(name: fontName, size: displayFontSize)
    }

    /// 现在的字体
    static var currentFont: NSFont {
        NSFont(name: fontName, size: CGFloat(displayFontSize))
            ?? NSFont(name: availableDefaultFontName, size: CGFloat(defaultFontSize))
            ?? NSFont.monospacedSystemFont(ofSize: CGFloat(defaultFontSize), weight: .regular)
    }

    /// 拡大・縮小する前の共通のフォント（原版 Command_FONT の m_lf・m_nPointSize）
    static var unzoomedFont: NSFont { NSFont(name: currentFont.fontName, size: CGFloat(fontSize)) ?? currentFont }

    /// この文書を表示するフォント（第 8 次全面测试 C9）：タイプ別設定『スクリーン』のタイプ別フォントを使うタイプならそのフォント、
    /// ほかは共通のフォント（原版 CEditWnd::GetLogfont）。拡大・縮小の倍率は全部の窓口で共通。
    /// 設定のフォントがこの Mac にないとき（Windows の設定を読み込んだ等）は、大きさだけ使う
    static func font(for document: EditorDocument) -> NSFont {
        guard let type = document.typeFont else { return currentFont }
        let base = max(1, (Double(type.pointSize) / 10).rounded())	// 排版字体只能用整数点
        var points = base
        if let zoomed = zoomedFontSize { points = fontZoom == 1.0 ? Double(zoomed) : max(1, (base * fontZoom).rounded(.down)) }
        return LogFontSetting.installedFont(face: type.faceName, pointSize: Int(points) * 10, bold: type.bold, italic: type.italic)
            ?? NSFont(name: fontName, size: points) ?? currentFont
    }

    /// 字体改变后通知所有编辑视图（各自重新排版）
    static let fontDidChangeNotification = Notification.Name("EditorFontDidChange")
    /// 字体改变之前：各编辑视图先记住光标・选择・显示的第一行（字宽变了以后就换算不出来了。第 8 次全面测试 B8）
    static let fontWillChangeNotification = Notification.Name("EditorFontWillChange")

    /// 告诉核心库排版用的字体，所有窗口重新排版
    private static func changeLayoutFont(name: String, size: Int) {
        NotificationCenter.default.post(name: fontWillChangeNotification, object: nil)
        EditorCore.setLayoutFont(name: name, size: size)
        NotificationCenter.default.post(name: fontDidChangeNotification, object: nil)
    }

    /// 改变字体：保存，告诉核心库，所有窗口重新排版（原版 CEditWnd::OnChangeSetting）
    static func setFont(_ font: NSFont) {
        let size = max(6, min(72, Int(font.pointSize.rounded())))
        UserDefaults.standard.set(font.fontName, forKey: fontNameKey)
        UserDefaults.standard.set(size, forKey: fontSizeKey)
        fontZoom = 1.0
        zoomedFontSize = nil
        changeLayoutFont(name: font.fontName, size: size)
    }

    /// 键盘的设置：关掉「按住字母键弹出重音字符」（ApplePressAndHoldEnabled），按住键时连续输入（原版相同）。
    /// 放在注册域里：用户在终端里明确设置过时，按用户的设置
    static func registerInputDefaults() {
        // 検索・置換・Grep などの入力欄に打った字を macOS に変えさせない（空白 2 つ→「. 」など）。
        // システム設定の値は register より先に使われるので、App の設定に書く
        UserDefaults.standard.set(false, forKey: "NSAutomaticPeriodSubstitutionEnabled")
        UserDefaults.standard.set(false, forKey: "NSUserDictionaryReplacementItemsEnabled")
        UserDefaults.standard.set(false, forKey: "NSAutomaticSpellingCorrectionEnabled")
        UserDefaults.standard.register(defaults: ["ApplePressAndHoldEnabled": false,
                                                  // 編集メニューに「音声入力を開始…」を足させない（MainMenuBuilder.swift の InjectedMenuItemFilter。1.0.2）
                                                  "NSDisabledDictationMenuItem": true])
    }

    /// 以前的默认字体（Menlo 13 点）被保存成了“用户选的字体”时，换回默认（2026-12-01，只做一次）。
    /// 以前的版本在字体设置等处会把当时的字体原样保存，这样默认字体改了也换不过去（shin 的 Mac 上确认）。
    /// 真的特意选了 Menlo 13 点的人要再选一次
    static let oldDefaultMigrationKey = "EditorFontMigratedFromMenlo13"
    static func migrateOldDefaultFont(_ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: oldDefaultMigrationKey) else { return }
        defaults.set(true, forKey: oldDefaultMigrationKey)
        guard let name = defaults.string(forKey: fontNameKey), ["Menlo", "Menlo-Regular"].contains(name),
              defaults.integer(forKey: fontSizeKey) == 13 else { return }
        defaults.removeObject(forKey: fontNameKey)
        defaults.removeObject(forKey: fontSizeKey)
    }

    /// 编辑器的字体：关掉连字（更纱黑体把 == != -> => 等画成一个字形，字的位置就和核心库的排版对不上了）。
    /// 只设 kCTLigatureAttribute 关不掉更纱的 calt，要用字体的 OpenType 特性关（2026-12-01 在 Mac 上确认）
    static func withoutLigatures(_ font: NSFont) -> NSFont {
        let tag = NSFontDescriptor.FeatureKey(rawValue: kCTFontOpenTypeFeatureTag as String)
        let value = NSFontDescriptor.FeatureKey(rawValue: kCTFontOpenTypeFeatureValue as String)
        let settings: [[NSFontDescriptor.FeatureKey: Any]] = ["calt", "liga", "dlig", "clig"].map { [tag: $0, value: 0] }
        let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: settings])
        return NSFont(descriptor: descriptor, size: font.pointSize) ?? font
    }

    /// 字形の幅を排版の桁に合わせる字体（2026-12-01）。核心库按原版ＭＳ ゴシックの桁数で排（EditorBridge.mm）、
    /// 更纱黑体的字形比桁窄时：WWID（罫線・ローマ数字・℃ № 等を全角の字形に。罫線がつながる）。没有这个特性的字体（Menlo 等）不变。
    /// 反过来字形比桁宽的字（↔ ▶ ☺ — 等，原版で半角）は NWID の半角字形を使わない：☺ が θ のように見えるなど形が変わるので、
    /// 普通の字形を横に縮めて 1 桁に収める（2026-12-02、shin さんの確認）
    static func wideForm(_ font: NSFont) -> NSFont { withFeature(font, "WWID") }
    private static func withFeature(_ font: NSFont, _ feature: String) -> NSFont {
        let tag = NSFontDescriptor.FeatureKey(rawValue: kCTFontOpenTypeFeatureTag as String)
        let value = NSFontDescriptor.FeatureKey(rawValue: kCTFontOpenTypeFeatureValue as String)
        var settings = font.fontDescriptor.object(forKey: .featureSettings) as? [[NSFontDescriptor.FeatureKey: Any]] ?? []
        settings.append([tag: feature, value: 1])
        let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: settings])
        return NSFont(descriptor: descriptor, size: font.pointSize) ?? font
    }

    /// 一个字用这个字体排出来的宽度（含 OpenType 特性的替换）。字体里没有这个字时 nil
    static func shapedAdvance(_ c: unichar, _ font: NSFont) -> CGFloat? {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(utf16CodeUnits: [c], count: 1),
                                                                       attributes: [.font: font]))
        guard let run = (CTLineGetGlyphRuns(line) as? [CTRun])?.first,
              let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String].map({ $0 as! CTFont }),
              CTFontCopyPostScriptName(runFont) as String == font.fontName else { return nil }
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// 字形与排版的宽度（cell）不同时用哪个字形
    enum GlyphForm { case normal, wide }
    static func glyphForm(_ c: unichar, cell: CGFloat, font: NSFont, wide: NSFont) -> GlyphForm {
        guard let advance = shapedAdvance(c, font) else { return .normal }
        if advance < cell - 0.5, let w = shapedAdvance(c, wide), abs(w - cell) < 0.5 { return .wide }
        return .normal
    }

    /// 汉字的写法（地区）对应的字体：更紗黒体は地区ごとに別のフォント（SC＝大陆、J＝日本、TC＝台湾。字的宽度全部相同）。
    /// 同一个字体里的 locl 只换很少的字（2026-12-01 CI で確認：骨 直 令 海 刃 は変わらない）、所以按地区换字体。
    /// 更紗黒体 SC 以外の字体（用户选的字体）はそのまま
    static func regionalFont(_ font: NSFont, language: String) -> NSFont {
        let name = font.fontName
        guard name.hasPrefix("Sarasa-Mono-SC-") else { return font }
        let region: String
        switch language {
        case "zh-Hans": return font
        case "zh-Hant": region = "TC"
        default: region = "J"	// 日文・韩文・其他
        }
        let regional = name.replacingOccurrences(of: "-SC-", with: "-\(region)-")
        guard isFontInstalled(regional) else { return font }
        guard let base = NSFont(name: regional, size: font.pointSize) else { return font }
        // 連字を切った設定などの OpenType 特性はそのまま
        guard let settings = font.fontDescriptor.object(forKey: .featureSettings) else { return base }
        return NSFont(descriptor: base.fontDescriptor.addingAttributes([.featureSettings: settings]), size: font.pointSize) ?? base
    }

    /// 编辑器的粗体（语法高亮的「太字」），同样关掉连字
    static func boldFont(of font: NSFont) -> NSFont {
        withoutLigatures(NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask))
    }

    /// 画文字用的属性：字体、不用连字、字形的地区（同一个汉字大陆・台湾・日本写法不同，更纱黑体按这个切换）
    static func textAttributes(_ font: NSFont, text: String) -> [NSAttributedString.Key: Any] {
        textAttributes(font, language: textLanguage(text))
    }

    /// 同上，地区已经判断过时（性能第 6 步：画一行时不重复判断）
    static func textAttributes(_ font: NSFont, language: String) -> [NSAttributedString.Key: Any] {
        [.font: font,
         NSAttributedString.Key(kCTLigatureAttributeName as String): 0,
         NSAttributedString.Key(kCTLanguageAttributeName as String): language]
    }

    // MARK: - 对不上的代用对的半边（用不对的文字コード读进来的字节）

    /// 关掉时不先指字体、让 Core Text 自己找（测试用：确认排出来的字体・字形・间距完全相同）
    static var loneSurrogateFontEnabled = true
    private static var lastResortFonts: [CGFloat: CTFont] = [:]
    private static var lastResortMissing = false

    /// 系统的 LastResort 字体（哪个字体都没有的字，Core Text 最后用它画）。
    ///
    /// 用不对的文字コード读文件时，解不出来的字节在文字里是对不上的代用对的半边（U+DC80–DCFF，原版相同）。
    /// 哪个字体都没有这种字：Core Text 每排一个（不是每种，是每一个，结果也不记）都把登记的字体挨个查一遍，
    /// 约 9 ms，最后用 LastResort。一行里有 80 个就是 0.7 秒，一屏几秒（卡死测试后的补测，2026-12-18）。
    /// 所以先把这些字的字体指成 LastResort：Core Text 不用找了，排出来的字体・字形・间距和它自己找到的完全相同
    /// （`TypesetCacheTests` 逐项对比）。别的字（对得上的代用对、没有分配的码位等）照旧由 Core Text 找。
    static func lastResortFont(size: CGFloat) -> CTFont? {
        if let font = lastResortFonts[size] { return font }
        guard !lastResortMissing else { return nil }
        let font = CTFontCreateWithName("LastResort" as CFString, size, nil)
        // 系统里没有这个名字时 Core Text 给别的字体：那就不指，照旧
        guard CTFontCopyPostScriptName(font) as String == "LastResort" else {
            lastResortMissing = true
            return nil
        }
        lastResortFonts[size] = font
        return font
    }

    // MARK: - どのフォントにもない字（1.0.2，卡死测试）

    /// 关掉时不先指字体、让 Core Text 自己找（测试用，同 loneSurrogateFontEnabled）
    static var missingFontEnabled = true

    /// 代用对 → 字的编号
    static func scalar(_ lead: unichar, _ trail: unichar) -> UInt32 {
        0x10000 + ((UInt32(lead) & 0x3FF) << 10) + (UInt32(trail) & 0x3FF)
    }

    private static var lastResortFallbacks: [NSFont: NSFont] = [:]

    /// font のまま、代わりのフォントの一覧を LastResort だけにしたもの
    private static func lastResortFallback(_ font: NSFont) -> NSFont {
        if let made = lastResortFallbacks[font] { return made }
        let list = [kCTFontCascadeListAttribute: [CTFontDescriptorCreateWithNameAndSize("LastResort" as CFString, 0)]] as CFDictionary
        let made = CTFontCreateCopyWithAttributes(font as CTFont, font.pointSize, nil, CTFontDescriptorCreateWithAttributes(list)) as NSFont
        lastResortFallbacks[font] = made
        return made
    }

    /// font 自身に、string の range の 1 字（代用对は 2 つ）の字形があるか（代わりのフォントは見ない）。
    /// 覚えた字（表ができるまで）は、別のフォントで組んだときに見つけたものかもしれないので、先に LastResort を指す前に確かめる
    private static func hasOwnGlyph(_ font: NSFont, _ string: NSString, _ range: NSRange) -> Bool {
        withUnsafeTemporaryAllocation(of: unichar.self, capacity: range.length) { units in
            withUnsafeTemporaryAllocation(of: CGGlyph.self, capacity: range.length) { glyphs in
                string.getCharacters(units.baseAddress!, range: range)
                return CTFontGetGlyphsForCharacters(font, units.baseAddress!, glyphs.baseAddress!, range.length)
            }
        }
    }

    /// text の、どのフォントにもない字（珍しい漢字など）が、すぐ LastResort になるようにした文字。そういう字がなければ nil。
    /// Core Text は、組むたびに 1 字ずつ全部のフォントを調べる（5〜20 ms）：アウトラインの列の幅を測るだけで何秒も止まった。
    /// LastResort を直に指すと、システムフォントのとき、漢字・仮名との間の空き（1/8 字）と行の高さが Core Text に任せたときと変わる。
    /// フォントはそのままで、代わりのフォントの一覧だけを換える
    static func markingMissingCharacters(_ text: String, font: NSFont) -> NSMutableAttributedString? {
        let string = text as NSString
        guard missingFontEnabled, (0..<string.length).contains(where: { string.character(at: $0) >= 0x3400 }) else { return nil }
        let plain = NSAttributedString(string: text, attributes: [.font: font])
        let marked = pointingAtLastResort(plain, fallbackOnly: true)
        // 全部のフォントの字の表ができるまでは、組んでみて、本文にまだ出てきていない字があれば覚える
        let typeset = marked ?? plain
        guard !EditorCore.hasMissingCharacterTable, EditorCore.learnMissingCharacters(in: CTLineCreateWithAttributedString(typeset), text: typeset) else { return marked }
        return pointingAtLastResort(plain, fallbackOnly: true)
    }

    /// text の中の、どのフォントにもないと分かっている字（と、対にならない代用对）に、先に LastResort を指したもの。そういう字がなければ nil。
    /// fallbackOnly：フォントはそのままで、代わりのフォントの一覧だけを換える
    private static func pointingAtLastResort(_ text: NSAttributedString, fallbackOnly: Bool) -> NSMutableAttributedString? {
        let string = text.string as NSString
        var result: NSMutableAttributedString?
        var i = 0
        while i < string.length {
            let c = string.character(at: i)
            let paired = UTF16.isLeadSurrogate(c) && i + 1 < string.length && UTF16.isTrailSurrogate(string.character(at: i + 1))
            let range = NSRange(location: i, length: paired ? 2 : 1)
            i += range.length
            let missing = paired ? EditorCore.isMissingCharacter(scalar(c, string.character(at: range.location + 1)))
                : c & 0xF800 == 0xD800 || (c >= 0x3400 && EditorCore.isMissingCharacter(UInt32(c)))
            guard missing, let font = text.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont,
                  let lastResort = lastResortFont(size: font.pointSize), !hasOwnGlyph(font, string, range) else { continue }
            if result == nil { result = NSMutableAttributedString(attributedString: text) }
            result?.addAttribute(.font, value: fallbackOnly ? lastResortFallback(font) : lastResort, range: range)
        }
        return result
    }

    // MARK: - 排好的行的缓存（性能第 6 步）

    /// 关掉时每次都重新排、用原来的画法（测试用：确认画出来的每个点都和原来一样）
    static var typesetCacheEnabled = true
    /// 排好的行（CTLine）。键是带属性的文字本身（文字、字体、地区、粗体的位置都相同才用），所以结果和每次重新排完全一样。
    /// 滚动、打字时画面上大部分的行和上一帧相同：以前每帧每行都重新选字形、算间距（整屏重画的四成）
    private static var typesetCache: [NSAttributedString: CTLine] = [:]
    /// 上一代（性能第 8 步）。新的一代放满一半时把上一代整个丢掉、新的一代变成上一代：
    /// 最近用过的行总是留着（命中上一代的搬到新的一代），合计不超过 typesetCacheLimit。
    /// 丢掉的一代交给别的线程释放（一次释放两千个 CTLine 要几毫秒，不放在画的那一帧里）。
    /// 以前满了整个清空：清空的那一帧约 13 ms，而且画面上的行全部要重新排；
    /// 一条一条地丢（Dictionary.remove(at: startIndex)）在表满的时候每次都很慢，带着ミニマップ改窗口大小时一帧 65 ms
    private static var typesetCacheOld: [NSAttributedString: CTLine] = [:]
    private static let typesetCacheLimit = 4096
    private static let typesetCacheReleaseQueue = DispatchQueue(label: "jp.sakura-editor.typeset-cache-release", qos: .utility)
    /// 命中・没命中的次数（测试用）
    private(set) static var typesetCacheHits = 0
    private(set) static var typesetCacheMisses = 0

    static func typesetLine(_ attributed: NSAttributedString) -> CTLine {
        guard typesetCacheEnabled else { return CTLineCreateWithAttributedString(attributed) }
        if let line = typesetCache[attributed] {
            typesetCacheHits += 1
            return line
        }
        let key = attributed.copy() as! NSAttributedString	// 调用方的是可变的
        var line: CTLine
        if let old = typesetCacheOld[key] {
            typesetCacheHits += 1
            line = old
        } else {
            typesetCacheMisses += 1
            line = CTLineCreateWithAttributedString(key)
            // 1.0.2（卡死测试）：初めて出てきた、どのフォントにもない字を覚える。次に描くときは LastResort を指して組むので、今回もそうする
            // （後ろに結合文字が付いていると、Core Text に任せたときと絵が違う：phase2-drawing.md）
            if EditorCore.learnMissingCharacters(in: line, text: key), missingFontEnabled, let marked = pointingAtLastResort(key, fallbackOnly: false) {
                line = CTLineCreateWithAttributedString(marked)
            }
        }
        if typesetCache.count >= typesetCacheLimit / 2 {
            let dropped = typesetCacheOld
            typesetCacheOld = typesetCache
            typesetCache = [:]
            typesetCache.reserveCapacity(typesetCacheLimit / 2)
            typesetCacheEpoch &+= 1
            typesetCacheReleaseQueue.async { _ = dropped.count }
        }
        typesetCache[key] = line
        return line
    }

    static var typesetCacheCountForTesting: Int { typesetCache.count + typesetCacheOld.count }

    /// 性能第 11 步：文档关闭时把排版缓存放掉（里面多半是刚关的文档的行：100 万行的文件翻过以后约 16 MB，
    /// 以前要等别的文档的行把它们挤出去）。放掉的交给别的线程释放。画面不变（还开着的窗口下次画的时候重新排）
    static func releaseTypesetCache() {
        guard !typesetCache.isEmpty || !typesetCacheOld.isEmpty else { return }
        let dropped = (typesetCache, typesetCacheOld)
        typesetCache = [:]
        typesetCacheOld = [:]
        typesetCacheEpoch &+= 1
        typesetCacheReleaseQueue.async { _ = dropped.0.count + dropped.1.count }
    }

    /// 缓存里的行被丢掉过的次数（性能第 11 步：「已经排好的行」的记录跟着作废）
    private(set) static var typesetCacheEpoch = 0

    static func clearTypesetCache() {
        typesetCacheEpoch &+= 1
        typesetCache.removeAll()
        typesetCacheOld.removeAll()
        baselineOffsets.removeAll()
    }

    /// NSString.draw(at:) 把基线放在上边往下这么多的地方（NSLayoutManager.defaultBaselineOffset）
    private static var baselineOffsets: [NSFont: CGFloat] = [:]
    private static let baselineLayoutManager = NSLayoutManager()

    /// 记号的文字（行号、TAB 的文字指定、半角空白的「o」、「･」、「<」、[EOF]）：画在正文的基线上
    /// （第 8 次全面测试 D17：以前用下面那个，由系统决定基线，换了字号・字体以后和正文差 1〜6 点）。
    /// cell：放在这么宽的正中
    static func drawMarkString(_ text: String, x: CGFloat, baseline: CGFloat, font: NSFont, color: NSColor, centeredIn cell: CGFloat? = nil) {
        guard !text.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        let line = typesetLine(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
        var left = x
        if let cell { left += (cell - CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))) / 2 }
        context.saveGState()
        context.translateBy(x: 0, y: baseline)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: left, y: 0)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    /// 性能第 8 步：drawMarkString が排版する行を先に排版しておく（同じ键。条件も同じ：ASCII だけ）
    static func prewarmMarkString(_ text: String, font: NSFont, color: NSColor) {
        guard typesetCacheEnabled, !text.isEmpty, text.utf8.allSatisfy({ $0 > 0x20 && $0 < 0x7F }) else { return }
        _ = typesetLine(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
    }

    /// 行号、TAB 記号等短的记号文字。和 `(text as NSString).draw(at:withAttributes:)` 画出来的每个点都相同
    /// （基线的位置相同，字形和间距都是 Core Text 排的），但是排好的行留着重复用：
    /// NSString.draw 每次都从头建排版的对象，整屏重画时行号和 TAB 記号占了四分之一。
    /// 只用于这个字体里有的 ASCII 字符（别的字、带下划线的仍然用 NSString.draw：换字体时行高不一样）
    static func drawMarkString(_ text: String, at point: NSPoint, font: NSFont, color: NSColor, underline: Bool = false) {
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        guard typesetCacheEnabled, !underline, !text.isEmpty, text.utf8.allSatisfy({ $0 > 0x20 && $0 < 0x7F }),
              let context = NSGraphicsContext.current?.cgContext else {
            if underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            (text as NSString).draw(at: point, withAttributes: attributes)
            return
        }
        let line = typesetLine(NSAttributedString(string: text, attributes: attributes))
        // 这个字体里没有的字（Core Text 换了别的字体）：照原来的画法
        if let runs = CTLineGetGlyphRuns(line) as? [CTRun], runs.count == 1,
           let runFont = (CTRunGetAttributes(runs[0]) as NSDictionary)[kCTFontAttributeName as String],
           CFEqual(runFont as CFTypeRef, font as CTFont) {
            let offset = baselineOffsets[font] ?? {
                let value = baselineLayoutManager.defaultBaselineOffset(for: font)
                baselineOffsets[font] = value
                return value
            }()
            context.saveGState()
            context.translateBy(x: 0, y: point.y + offset)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: point.x, y: 0)
            CTLineDraw(line, context)
            context.restoreGState()
        } else {
            (text as NSString).draw(at: point, withAttributes: attributes)
        }
    }

    /// 这段文字用哪个地区的字形：有假名（平假名・片假名，不算「・」「ー」）就是日文，否则跟系统的语言
    static func textLanguage(_ text: String) -> String { hasKana(text) ? "ja" : defaultTextLanguage }

    static func hasKana(_ text: String) -> Bool {
        text.unicodeScalars.contains { u in
            let v = u.value
            return ((0x3041...0x309F).contains(v) || (0x30A0...0x30FF).contains(v) || (0x31F0...0x31FF).contains(v)
                    || (0xFF66...0xFF9D).contains(v)) && v != 0x30FB && v != 0x30FC && v != 0xFF70
        }
    }

    /// 没有假名的文字用的地区：系统的首选语言是中文时用那个地区的写法，韩文用韩文，其他（日文・英文等）用日文写法
    /// （原版是日本的编辑器）
    /// 性能第 6 步：画每一行都要用，系统的首选语言每次去问很慢（整屏重画的 5%）：记住，系统的语言设置变了再问
    static var defaultTextLanguage: String {
        if let cached = cachedDefaultTextLanguage { return cached }
        if localeObserver == nil {
            localeObserver = NotificationCenter.default.addObserver(forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: nil) { _ in
                cachedDefaultTextLanguage = nil
            }
        }
        let language = textLanguage(preferredLanguages: Locale.preferredLanguages)
        cachedDefaultTextLanguage = language
        return language
    }
    private static var cachedDefaultTextLanguage: String?
    private static var localeObserver: NSObjectProtocol?
    static func textLanguage(preferredLanguages: [String]) -> String {
        guard let first = preferredLanguages.first?.lowercased() else { return "ja" }
        if first.hasPrefix("zh") {
            return ["hant", "-tw", "-hk", "-mo"].contains { first.contains($0) } ? "zh-Hant" : "zh-Hans"
        }
        return first.hasPrefix("ko") ? "ko" : "ja"
    }

    /// 字体面板の「既定のフォントに戻す」（2026-12-01。原版にはない）：保存した字体・大小を消して、
    /// 同梱の更紗黒体 14 点に戻す。所有窗口重新排版
    static func restoreDefaultFont() {
        UserDefaults.standard.removeObject(forKey: fontNameKey)
        UserDefaults.standard.removeObject(forKey: fontSizeKey)
        fontZoom = 1.0
        zoomedFontSize = nil
        changeLayoutFont(name: fontName, size: fontSize)
    }

    /// 测试用：回到默认的字体
    static func resetFont() {
        UserDefaults.standard.removeObject(forKey: fontNameKey)
        UserDefaults.standard.removeObject(forKey: fontSizeKey)
        fontZoom = 1.0
        zoomedFontSize = nil
        EditorCore.setLayoutFont(name: availableDefaultFontName, size: defaultFontSize)
    }

    let document: EditorDocument
    /// 内容变化时调用（窗口用来更新标题的「(更新)」）
    var onChange: (() -> Void)?

    /// 光标（逻辑位置：行号和行内的 UTF-16 下标）
    private(set) var caret = EditorPosition(line: 0, column: 0) {
        didSet {
            caretLayoutOverride = nil
            staleCaretLogic = nil	// 第 87 步（代码审查）：キャレットが動いたら原版も MoveCursor でロジック位置を作り直す
            rulerView?.caretMayHaveMoved()
            if !followsAnotherPane { document.setUndoCaret(caret) }	// 第 70 步：取り消したあとのカーソル（原版 ReplaceData_CEditView の CMoveCaretOpe）
            selectAllEnd = nil
            lockSearchSelection = nil	// 第 89 步
            lockSearchSelectionEndLayout = nil
        }
    }
    /// 作業中のペインに合わせて位置を直している間：このペイン・ミニマップのカーソルは「取り消した後の位置」にしない（第 8 次全面测试 D39）
    private var followsAnotherPane = false

    /// 第 66 步：原版のキャレットはレイアウト位置（CCaret::GetCaretLayoutPos）で、行末より右・文字の途中にも置ける
    /// （マクロの MoveCursor・MoveCursorLayout、矩形選択で行末を越えた上下・左右）。そのときのレイアウト位置。
    /// caret はその位置を文書の中に収めた位置。caret が変わると消える
    var caretLayoutOverride: EditorLayoutPosition? {
        didSet {
            if caretLayoutOverride != nil || oldValue != nil { rulerView?.caretMayHaveMoved() }
            staleCaretLogic = nil	// 第 87 步（代码审查）
        }
    }
    /// 第 66 步：選択の起点のレイアウト位置（起点が caretLayoutOverride だったとき。原版 m_sSelectBgn）
    var selectionAnchorLayout: EditorLayoutPosition?
    /// 窓口の大きさが変わる前の表示の先頭の行（折り返しが変わったらこの行に戻す。第 8 次全面测试 D1）
    var topRowBeforeResize: Int?
    /// フォントが変わる直前に覚えた位置（変わった後に戻す。第 8 次全面测试 B8）
    var positionsBeforeFontChange: SavedLayoutPositions?
    /// 光标正好在折り返し的位置时，显示在上一排版行的末尾（End 键、点在行末的右边）。
    /// 原版的光标用排版位置记录，所以能区分这两个位置
    var caretAtLineEnd = false
    /// 上下移动时想保持的横向位置（视图坐标）
    var preferredX: CGFloat?

    private var markedText = NSAttributedString() {
        didSet {
            // 没有未确定文字 → 没有未确定文字（每次确定的输入都会设一次）：什么都不用做（性能第 3 步）
            if markedText.length == 0 && oldValue.length == 0 && markedWidth == 0 { return }
            markedLine = CTLineCreateWithAttributedString(NSAttributedString(string: markedText.string,
                                                                                         attributes: Self.textAttributes(fontSet(language: Self.textLanguage(markedText.string)).regular, text: markedText.string)))
            markedWidth = markedText.length > 0 ? CGFloat(CTLineGetTypographicBounds(markedLine, nil, nil, nil)) : 0
        }
    }
    /// 未确定文字（一行，不换行）和它的宽度
    private var markedLine: CTLine = CTLineCreateWithAttributedString(NSAttributedString())
    private var markedWidth: CGFloat = 0
    /// 未确定文字里输入法选中的部分（正在转换的文节），相对于未确定文字的开头
    private var markedSelection = NSRange(location: 0, length: 0)
    /// 再変換（第 57 步）：输入法用 replacementRange 删掉的文档文字（位置、原来的文字、删后的 changeCount）。
    /// 确定时把「删除」撤销，再把原来的文字换成确定的文字，撤销一次就回到再変換之前（原版：再変換的结果是一次操作）
    private var reconvertDeletion: (from: EditorPosition, text: String, changeCount: UInt)?
    /// 第 58 步：ビューモードでも入力する文字（原版 F_CTRL_CODE は EIsModificationForbidden にないので、マクロの CtrlCode は入る）
    var viewModeInputAllowed = false
    /// 第 8 次全面测试（C33）：マクロの Char・CtrlCode（コントロールコードの入力）を入れている間だけ true（キーで打ったコントロールコードは入れない）
    var controlCodeAllowed = false
    /// 第 101 步：マクロの Char・CharIme で入れたサロゲートの前半（文書には U+FFFD で入れてある）と、入れる前のキャレット・入れた後のキャレット・changeCount。
    /// 次の Char・CharIme が後半なら 1 字（サロゲートペア）に入れ直す（MacroHost.swift の macroInsertCharacter）
    var pendingHighSurrogate: (unit: UInt16, before: EditorPosition, after: EditorPosition, insertMode: Bool, changeCount: UInt)?

    /// 前にスクロールの知らせを受けたときの位置（第 8 次全面测试 C36。BackgroundImage.swift）
    var backgroundScrollOrigin = NSPoint.zero

    private(set) var font: NSFont
    private var boldFont: NSFont
    /// 字形の幅を桁に合わせる字体（更紗黒体の WWID）と、字ごとの選択のキャッシュ（字体が変わったら消す）
    private var wideFont: NSFont
    private var wideBoldFont: NSFont
    /// 地区ごとの字体（普通・太字・全角字形）。字体が変わったら作り直す
    struct FontSet {
        let regular, bold, wide, wideBold: NSFont
        init(_ font: NSFont, bold: NSFont) {
            regular = font
            self.bold = bold
            wide = EditorTextView.wideForm(font)
            wideBold = EditorTextView.wideForm(bold)
        }
    }
    private var fontSets: [String: FontSet] = [:]
    func fontSet(language: String) -> FontSet {
        if let set = fontSets[language] { return set }
        let set = FontSet(Self.regionalFont(font, language: language), bold: Self.regionalFont(boldFont, language: language))
        fontSets[language] = set
        return set
    }
    private var glyphForms: [Int: GlyphForm] = [:]
    /// 显示设置（类型别设置）。内容变化时重新取得（折り返し方法可能变了）
    private(set) var settings: EditorViewSettings
    let topMargin: CGFloat = 2
    /// 行的高度：文字的高度 + 行間（原版 CTextMetrics 的 GetHankakuDy）
    private(set) var lineHeight: CGFloat = 0
    /// 文字的高度（原版的 GetHankakuHeight）
    private var charHeight: CGFloat = 0
    private var ascent: CGFloat = 0

    /// 类型别设置的颜色（第 28 步）。下标是 EditorColorIndex 的数值
    var colors: [EditorColorSetting] = []
    /// 逻辑行的语法颜色（第 33 步）。内容、设置变化时清除（编辑会改变后面各行的颜色，比如块注释）
    /// 逻辑行 → 语法颜色的段，和算到了行内的哪里（upTo。整行都算了时是 Int.max。性能第 5 步）
    private var syntaxCache: [Int: (runs: [EditorSyntaxColorRun], upTo: Int)] = [:]
    /// 测试用：语法颜色算到了行内哪里（没算过是 nil）
    func syntaxScannedLimitForTesting(line: Int) -> Int? { syntaxCache[line]?.upTo }
    /// 時間がかかりすぎる正規表現キーワードの色付けをやめたことを知らせた（1.0.2）
    private var slowRegexKeywordNoticed = false

    /// 选择的起点（逻辑位置）。nil 时没有选择。普通选择是起点到光标之间（原版 CViewSelect）
    var selectionAnchor: EditorPosition? {
        didSet {
            selectionAnchorLayout = nil; emptySelectionKept = false; selectAllEnd = nil; lockedSelectionCleared = false
            selectionEndBeyondText = nil	// 第 76 步：前の命令の値が残って、たまたま同じ起点・キャレットで使われないように
            replaceSelectionLayout = nil
            lockSearchSelection = nil	// 第 89 步
            lockSearchSelectionEndLayout = nil
            selectionBase = nil
        }
    }
    /// 第 8 次全面测试（B18）：選択の起点の範囲（原版 m_sSelectBgn）。ダブルクリックの単語・1 行選択・行番号のクリックではその全体、
    /// 検索で見つけたときはその始めの 1 点。起点が 1 点（selectionAnchor と同じ）なら nil。
    /// 選択を広げるとき（modifySelection）、起点はキャレットがこの範囲の始め以前なら終わり、後ろなら始め（原版
    /// ChangeSelectAreaByCurrentCursorTEST：最初に選んだ単語・行はいつも選んだまま）。selectionAnchor が変わると消える
    var selectionBase: EditorRange?
    /// 第 89 步：選択のロック中の検索の後の選択（原版 m_sSelect。起点〜キャレットではなく、起点〜マッチの終わり・マッチの始め〜起点、
    /// 見つからないときは元の選択の始め〜検索前のキャレット。始め＝終わりなら幅 0 の選択）。キャレット・起点が変わると消える
    /// （そのあとはロック中の移動なので起点〜キャレット。原版 ChangeSelectAreaByCurrentCursor）
    var lockSearchSelection: EditorRange? {
        didSet { lockSearchSelectionChangeCount = document.changeCount }
    }
    /// 第 89 步（代码审查）：lockSearchSelection を作ったときの文書の変更回数。文書が変わったら（別の分割画面での編集など）使わない
    var lockSearchSelectionChangeCount: UInt = 0
    /// 文書が変わっていなければ lockSearchSelection
    var validLockSearchSelection: EditorRange? {
        guard let s = lockSearchSelection, lockSearchSelectionChangeCount == document.changeCount, selectionAnchor != nil, !isBoxSelection else { return nil }
        return s
    }
    /// 第 89 步：lockSearchSelection の終わりが改行の後で終わる一致の終わりのとき、原版のレイアウト位置（同じ行の改行の後。
    /// マクロの GetSelectLineTo 等用）
    var lockSearchSelectionEndLayout: EditorLayoutPosition?
    /// 第 87 步：置換の後の選択の始点・終点（原版 m_sSelect のまま。逆向きのこともある）。マクロの GetSelectLineFrom 等が使う。
    /// 起点・キャレットが変わると使わない
    var replaceSelectionLayout: (anchor: EditorPosition, caret: EditorPosition, from: EditorLayoutPosition, to: EditorLayoutPosition)?
    /// 第 87 步：置換の後の矩形選択の始点・終点（原版 m_sSelect のまま。行削除の後は始点の行が終点の行より後のこともある）。
    /// 矩形の 2 点が変わると使わない
    var replaceBoxSelection: (from: EditorLayoutPosition, to: EditorLayoutPosition)?
    /// 第 87 步：原版のキャレットのロジック位置がレイアウト位置と合わないまま残っているとき（置換の「前に挿入」で次が見つからなかったとき。
    /// 原版は SetCaretLayoutPos だけ動かす）。マクロの $x・$y 等が使う。キャレット・文書が変わると使わない
    var staleCaretLogic: (layout: EditorLayoutPosition, logic: EditorPosition, changeCount: UInt)?
    /// 第 70 步（差異表 10）：すべて選択の終わり。原版 Command_SELECTALL は選択を文書全体にして、キャレットは動かさない。
    /// キャレット・起点が変わると消える（そのあとは起点〜キャレットの普通の選択）
    var selectAllEnd: EditorPosition?
    /// 第 70 步：幅 0 の選択が有効（原版 m_sSelect が始点＝終点のまま IsValid。文書の最後での Down_Sel、正規表現の幅 0 の一致）。
    /// マクロの IsTextSelected・GetSelectLineFrom 等が使う。起点が変わると消える
    var emptySelectionKept = false
    /// 第 85 步：選択中にキャレットが起点に戻って選択が解除された（原版 m_sSelect.Clear(-1)）。範囲選択の固定（F6）が続いていても
    /// マクロの IsTextSelected は 0。起点が変わると消える
    var lockedSelectionCleared = false
    /// 第 65 步：選択の終わりが文書の外（最後の行の次の行の先頭）になったとき（selectRows）
    var selectionEndBeyondText: (anchor: EditorPosition, caret: EditorPosition, to: EditorLayoutPosition)?
    /// 矩形选择（原版 Alt+拖动，Mac 版 Option+拖动）
    var isBoxSelection = false
    /// 矩形选择的起点和终点：画面上的行和横向位置（文字区域里的点，按桁对齐）
    var boxAnchor = BoxPoint(row: 0, x: 0)
    var boxEnd = BoxPoint(row: 0, x: 0)
    /// 第 83 步：矩形選択の起点と終点が同じ点のとき、選択として扱わない（原版 ChangeSelectAreaByCurrentCursor がキャレットが起点に戻ったので
    /// m_sSelect を Clear した状態。矩形選択モードのまま IsTextSelected は偽）。false なら点の矩形も選択（原版 BeginSelectArea の直後：
    /// BeginBoxSelect のすぐ後、動けなかった上下・左の移動の後。マクロの IsTextSelected は 2、Delete は何も消さない）。
    /// マウスの Option＋クリックは true（原版 OnLBUTTONUP：m_sSelect.IsOne() なら DisableSelectArea）
    var boxSelectionCleared = false
    struct BoxPoint: Equatable {
        var row: Int
        var x: CGFloat
    }
    /// 選択状態のロック（第 34 步：原版 m_bSelectingLock。範囲選択開始（F6）后光标移动扩展选择）
    var selectingLock = false
    /// マクロの引数で渡されたページ移動の行数（0 は画面の行数から。原版 Command_HalfPageUp・1PageUp の nScrollNum）
    var macroPageRows = 0
    /// 第 62 步：右ボタンで選択を始めた（原版 IsMouseSelecting）、⌃クリックを右クリックとして扱っている
    var controlClickAsRight = false
    /// 第 72 步（差異表 22）：選択範囲の中を押した位置（ドラッグが始まるまで。TextDragDrop.swift）
    var pendingTextDrag: NSPoint?
    /// 同じ文書の中（同じ画面・分割したほかのペイン）で移動し終わった印（ドラッグの終わりに元を二度消さない）
    var textDragMovedInside = false
    /// 第 72 步（差異表 2）：マクロの実行中の深さと、終わってから画面を直すか
    var macroBatchDepth = 0
    /// マクロの実行中だけ付ける、実行ループの見張り（beginMacroBatch）
    private var macroBatchObserver: CFRunLoopObserver?
    /// 第 97 步：最後のページより先までスクロールしている表示の先頭の行（0：していない。原版 MoveViewTopLine）
    var overscrollTopRow = 0
    /// 第 97 步：moveViewTopLine の中（frame を伸ばしてからスクロールするまで）
    var movingViewTopLine = false
    /// 矩形選択から選択をやめて下へ動くとき：[EOF] だけの行には入らない（CursorCommands.swift の cursorCommand）
    var staysAboveEndOfFileRow = false
    /// 第 97 步：ホイールのコマンドの持ち越し（原版 CEditView の m_eWheelScroll・m_nWheelDelta）
    var wheelScrollCommand = 0
    var wheelScrollDelta = 0
    /// 第 8 次全面测试（B16）：ホイールに割り当てた機能の、まだ 1 刻みにならない分（機能の番号・点）
    var wheelCommandRest: (code: Int, points: CGFloat) = (0, 0)
    /// トラックパッドで動かし始めたときの修飾キー（途中・慣性の間に押したキーで機能が変わらないように）
    var wheelGestureFlags: NSEvent.ModifierFlags?
    /// ボタンを押したままホイールでページ・横スクロールした（原版 m_bPageScrollByWheel・m_bHorizontalScrollByWheel）
    var wheelScrolledWithButton = false
    var pendingMacroContentUpdate = false
    /// ドロップする位置（ドラッグ中に縦線を描く）
    var textDropPosition: EditorPosition? {
        didSet { if oldValue != nil || textDropPosition != nil { needsDisplay = true } }
    }
    /// 矩形の文字がドラッグされてきたときは、ここ（行末より右のこともある。第 8 次全面测试 D30）
    var textDropBoxPoint: BoxPoint?
    /// 移動履歴（第 34 步：原版 CEditView::m_cHistory，CursorCommands.swift）
    var jumpHistory = JumpHistory()

    /// 查找的状态（第 32 步。原版 CEditView 的 m_strCurSearchKey 等。SearchCommands.swift）
    var searchState = SearchState()
    /// 強調表示中の対括弧（第 44 步，原版 m_ptBracketPairPos_PHY、m_ptBracketCaretPos_PHY）
    var bracketHighlight: (pair: EditorPosition, bracket: EditorPosition)?
    /// カーソルが動いた・選択が終わった：次に描くときに対括弧を探し直す
    var bracketHighlightDirty = true
    /// インクリメンタルサーチ（第 44 步，ISearch.swift）
    var isearch = ISearchState()
    /// ステータスメッセージ（第 44 步，StatusMessage.swift）
    var statusLabel: StatusMessageLabel?
    var statusTimer: Timer?
    /// 入力補完（第 44 步，Hokan.swift。原版 m_bHokan と CEditWnd::m_cHokanMgr）
    var hokanActive = false
    var hokanWindow: HokanWindowController?
    /// キーワードヘルプ（第 44 步，KeywordHelp.swift。原版 m_cTipWnd・m_dwTipTimer）
    var keywordTip: KeywordTipWindow?
    var keywordTipTimer: Timer?
    var keywordTipKey: String?
    var keywordTipHit = false
    private var keywordTrackingArea: NSTrackingArea?
    /// スクロールが止まってからマウスカーソルの形を合わせるタイマー（PointerShape.swift）
    var pointerTimer: Timer?
    /// 窗格の外で止めている間の選択とスクロール（startDragScroll）
    private var dragScrollTimer: Timer?
    private var dragScrollEvent: NSEvent?
    static let dragScrollInterval: TimeInterval = 0.033
    /// 左のボタンが押されているか（mouseUp が来ないまま終わったときの用心。単体テストで差し替える）
    static var isMouseButtonDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }
    /// 第 55 步：オートスクロール（AutoScroll.swift）
    let autoScroll = AutoScrollState()
    /// 第 55 步：選択範囲情報メッセージ（原版 PrintSelectionInfoMsg）を出しているときの文字。選択がなくなったら消す
    var selectionInfoShown: String?
    /// 最後に数えた選択範囲情報メッセージ（MacroFileCommands.swift の selectionInfoMessage）
    var selectionInfoCache: (key: SelectionInfoKey, message: String)?
    /// 窓口に一つのもの（原版 CEditWnd が持つもの）。第 60 步：分割した窓格（ペイン）は全部同じものを使う（SplitPanes.swift）
    var windowShared = EditorWindowShared()

    /// この窓口が印刷プレビュー中か（原版 CEditWnd::m_pPrintPreview）
    var isPrintPreview: Bool { windowShared.controller?.printPreview != nil }
    /// 第 55 步：文字カウント方法（原版 CEditWnd::m_nSelectCountMode。0 共通設定のまま、1 文字数、2 バイト数）。設定には保存しない
    var selectCountMode: Int {
        get { windowShared.selectCountMode }
        set { windowShared.selectCountMode = newValue }
    }
    /// 查找、置换对话框（第 32 步。原版的 CEditWnd::m_cDlgFind、m_cDlgReplace，一个窗口一个）
    var findPanel: FindPanelController? {
        get { windowShared.findPanel }
        set { windowShared.findPanel = newValue }
    }
    /// アウトライン解析（第 42 步。原版 CEditWnd::m_cDlgFuncList）
    var outlinePanel: OutlineWindowController? {
        get { windowShared.outlinePanel }
        set { windowShared.outlinePanel = newValue }
    }
    /// アウトラインの配置を変えている途中（原版 m_bInChangeLayout：開く・閉じるで表示の設定を変えない）
    var outlineChangingLayout: Bool {
        get { windowShared.outlineChangingLayout }
        set { windowShared.outlineChangingLayout = newValue }
    }
    var replacePanel: ReplacePanelController? {
        get { windowShared.replacePanel }
        set { windowShared.replacePanel = newValue }
    }
    /// Grep・Grep置換 対話框の記憶（第 43 步。原版 CEditWnd::m_cDlgGrep、m_cDlgGrepReplace）
    var grepDialogState: GrepDialogState { windowShared.grepDialogState }
    var grepReplaceDialogState: GrepDialogState { windowShared.grepReplaceDialogState }
    /// 第 60 步：ミニマップの描画用（MiniMap.swift）。nil でないときこのビューはミニマップの絵を描くだけ：
    /// 返すのは作業中のペインの表示範囲（ミニマップの「表示範囲」の色の行）
    var miniMapPageRows: (() -> Range<Int>)?
    var isMiniMapRenderer: Bool { miniMapPageRows != nil }
    /// ミニマップの左の余白（原版 4 ドット）を描画の座標で
    var miniMapGutter: CGFloat = 4

    /// 光标的闪烁
    private var caretBlinkTimer: Timer?
    private var caretBlinkOn = true
    /// 光标现在亮着（单元测试用）
    var isCaretBlinkOn: Bool { caretBlinkOn }

    init(document: EditorDocument, font: NSFont? = nil) {
        self.document = document
        if font == nil && document.usesTypeFont {
            // 第 8 次全面测试（C9）：タイプ別フォント
            shownTypeFont = document.typeFont
            let typeFont = Self.font(for: document)
            if document.setOwnLayoutFont(name: typeFont.fontName, size: Int(typeFont.pointSize)) { document.relayout() }
            self.font = Self.withoutLigatures(typeFont)
        } else {
            self.font = Self.withoutLigatures(font ?? Self.currentFont)
        }
        boldFont = Self.boldFont(of: self.font)
        wideFont = Self.wideForm(self.font)
        wideBoldFont = Self.wideForm(boldFont)
        settings = document.viewSettings
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        // 大きさが変わったときに整个重画するかどうかは自分で決める（setFrameSize。性能第 3 步）。
        // すでに画いてある部分は左上に合わせてそのまま残す
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layerContentsPlacement = .topLeft
        updateFontMetrics()
        reloadColors()
        NotificationCenter.default.addObserver(self, selector: #selector(fontWillChange(_:)),
                                               name: Self.fontWillChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(fontDidChange(_:)),
                                               name: Self.fontDidChangeNotification, object: nil)
        // 性能第 4 步：光标只在 key 窗口闪
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowKeyStateChanged(_:)), name: name, object: nil)
        }
        // 第 39 步：共通設定窗口按了 OK（原版 MYWM_CHANGESETTING 时各窗口的 OnChangeSetting）
        NotificationCenter.default.addObserver(self, selector: #selector(commonSettingsDidChange(_:)),
                                               name: Self.commonSettingsDidChangeNotification, object: nil)
        // 第 44 步：メニューの機能を実行する前にインクリメンタルサーチを抜ける（原版 TranslateCommand_isearch）
        NotificationCenter.default.addObserver(self, selector: #selector(menuWillSendAction(_:)),
                                               name: NSMenu.willSendActionNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuWillSendActionForHokan(_:)),
                                               name: NSMenu.willSendActionNotification, object: nil)
        // メニューを開いたとき（原版 WM_ENTERMENULOOP）
        NotificationCenter.default.addObserver(self, selector: #selector(menuDidBeginTracking(_:)),
                                               name: NSMenu.didBeginTrackingNotification, object: nil)
        // 第 40 步：タイプ別設定窗口按了 OK（原版 MYWM_CHANGESETTING の PM_CHANGESETTING_TYPE）
        NotificationCenter.default.addObserver(self, selector: #selector(typeSettingsDidChange(_:)),
                                               name: TypeSettingsWindowController.didChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(typeListDidChange(_:)),
                                               name: TypeSettingsWindowController.listDidChangeNotification, object: nil)
        // 输入法打开、关闭时，光标的颜色跟着变
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardInputSourceDidChange(_:)),
                                               name: NSTextInputContext.keyboardSelectionDidChangeNotification, object: nil)
        // 辅助功能：编辑区是一个文本区域，值是全文（旁白和自动界面测试读取）
        setAccessibilityElement(true)
        setAccessibilityRole(.textArea)
        setAccessibilityIdentifier("editor")
        if Self.romanInputOnly {
            inputContext?.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier]
        }
        // 从 Finder 拖进来的文件打开（第 31 步。原版 CDropTarget 的文件拖放）
        registerForDraggedTypes([.fileURL, .string])	// 第 72 步（差異表 22）：文字も
    }

    override func accessibilityValue() -> Any? {
        document.text
    }

    /// 自动界面测试（第 50 步，真的日文・中文输入法）：未确定文字作为占位文字公开（测试用 placeholderValue 读）。
    /// 未确定文字不进文档，所以 accessibilityValue 里没有
    override func accessibilityPlaceholderValue() -> String? {
        UserDefaults.standard.bool(forKey: "SakuraUITesting") ? markedText.string : nil	// 单元测试の対象に UITesting.swift はない
    }

    deinit {
        caretBlinkTimer?.invalidate()
        dragScrollTimer?.invalidate()
        pointerTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    private func updateFontMetrics() {
        // 字体自己的上下（ascender − descender）比字号的 1.2 倍窄时，
        // 上下平分加宽到 1.2 倍，免得行和行贴在一起（Menlo 本来就超过 1.2 倍，不变）
        let natural = font.ascender - font.descender
        let height = max(natural, font.pointSize * Self.minLineHeightRatio)
        ascent = ceil(font.ascender + (height - natural) / 2)
        charHeight = ceil(height)
        lineHeight = charHeight + CGFloat(max(0, settings.lineSpacing))
    }

    /// 文字的高度至少是字号的多少倍
    static let minLineHeightRatio: CGFloat = 1.2

    /// 共通設定窗口按了 OK 时发出（第 39 步）
    static let commonSettingsDidChangeNotification = Notification.Name("SakuraCommonSettingsDidChange")

    /// 共通設定变了：重新读设置，重画（原版 CEditWnd::OnChangeSetting → CEditView::OnChangeSetting）
    @objc private func commonSettingsDidChange(_ notification: Notification) {
        settings = document.viewSettings
        lineNumberRightSpace = Self.readLineNumberRightSpace()
        updateFontMetrics()
        reloadColors()
        // 行番号の幅（すき間）が変わると、右端で折り返す桁も変わる（原版 OnChangeSetting → ChangeLayoutParam）
        if settings.wrapMethod == .windowWidth && !isMiniMapRenderer && paneForWindowWrap === self {
            _ = changeLayout { document.setWrap(.windowWidth, columns: windowWrapColumns) }
        }
        contentDidChange(scrollsToCaret: false)	// 第 8 次全面测试（B8）：見ている所はそのまま（原版 OnChangeSetting）
        applyHorizontalScrollerSetting()
    }

    /// 第 72 步（差異表 20）：共通設定『ウィンドウ』の「水平スクロールバー」（原版 m_bScrollBarHorz）。OFF なら横のスクロールバーを出さない
    func applyHorizontalScrollerSetting() {
        guard let scrollView = enclosingScrollView, !(scrollView is MiniMapScrollView) else { return }
        let show = Ini.common.bool("bScrollBarHorz", default: true)
        if scrollView.hasHorizontalScroller != show { scrollView.hasHorizontalScroller = show }
    }

    /// メニューの機能の実行の前（第 44 步）：インクリメンタルサーチ以外の機能ならインクリメンタルサーチを抜ける
    @objc private func menuWillSendAction(_ notification: Notification) {
        guard isearch.isActive || mouseSelecting || pendingTextDrag != nil, window?.isKeyWindow == true, window?.firstResponder === self,
              let item = notification.userInfo?["MenuItem"] as? NSMenuItem else { return }
        stopMouseSelecting(for: item.tag)	// ⌘X・⌘V・⌘Z など（D80）
        if isearch.isActive, Self.isearchCommands[item.tag] == nil { isearchExit() }
    }

    /// メニューを開いた：オートスクロール・補完・辞書 Tip を終わる（原版 WM_ENTERMENULOOP）
    @objc private func menuDidBeginTracking(_ notification: Notification) {
        guard window?.isKeyWindow == true else { return }
        endFloatingThings()
    }

    /// 画面に一時的に出しているもの（オートスクロール・補完の一覧・辞書 Tip）を終わる
    private func endFloatingThings() {
        if autoScroll.mode != 0 { autoScrollExit() }
        if hokanActive { hokanHide() }
        keywordTipTimer?.invalidate()
        hideKeywordTip()
    }

    /// メニューの機能の前（第 44 步）：入力補完以外は補完ウィンドウを消す
    @objc private func menuWillSendActionForHokan(_ notification: Notification) {
        guard hokanActive, let item = notification.userInfo?["MenuItem"] as? NSMenuItem, item.tag != 31430 else { return }
        hokanHide()
    }

    /// タイプ別設定变了：这个文档的类型（或按文件名决定的类型）是那个类型时，读新的设置，重新排版、重画
    /// （原版 CEditWnd::OnChangeSetting の PM_CHANGESETTING_TYPE → CEditDoc::OnChangeSetting）
    @objc private func typeSettingsDidChange(_ notification: Notification) {
        // -1 は全部のタイプ（強調キーワードが変わったとき）
        guard let changed = notification.userInfo?["index"] as? Int else { return }
        let index = changed == -1 ? document.typeIndex : changed
        // 第 91 步：キャレット・選択・表示の先頭は保つ（原版 CEditDoc::OnChangeSetting の SavePhysPosOfAllView・RestorePhysPosOfAllView）
        let relaid = changeLayout {
            guard document.applyTypeSettingChange(index) else { return false }
            typeSettingsReloaded(keepSelection: true)
            return true
        }
        guard relaid else { return }
        outlineTypeSettingsChanged()
    }

    /// タイプ別設定一覧で一覧が変わった（第 40 步。原版 PM_CHANGESETTING_TYPE2・ALL）：番号を直し、タイプが消えたら読み直す
    @objc private func typeListDidChange(_ notification: Notification) {
        // 第 8 次全面测试（B8）：キャレット・選択・表示の先頭は保つ（typeSettingsDidChange と同じ）
        changeLayout {
            guard document.applyTypeListChange() else { return false }
            typeSettingsReloaded(keepSelection: true)
            return true
        }
    }

    /// 文書のタイプ別設定が変わった後：新しい設定で排版・重画。
    /// keepSelection：選択を解除しない（第 91 步：changeLayout の中で呼ぶとき。位置は changeLayout が戻す）
    func typeSettingsReloaded(keepSelection: Bool = false) {
        if typeFontChanged && adoptDocumentFont() { document.relayout() }
        settings = document.viewSettings
        updateFontMetrics()
        reloadColors()
        if !keepSelection { clearSelection() }
        if settings.wrapMethod == .windowWidth && !isMiniMapRenderer {
            _ = document.setWrap(.windowWidth, columns: windowWrapColumns)
        }
        contentDidChange()
    }

    /// 字体变了（設定 > フォント設定）：重新排版，重新计算行高
    /// 第 8 次全面测试（B8）：キャレット・選択・表示の先頭は保つ（原版 PM_CHANGESETTING_FONT → CEditDoc::OnChangeSetting の
    /// SavePhysPosOfAllView・RestorePhysPosOfAllView）。以前は選択が消えて、キャレットの所へ飛んでいた
    @objc private func fontDidChange(_ notification: Notification) {
        guard !isMiniMapRenderer else { return applyFontChange() }
        changeLayout {
            applyFontChange()
            return true
        }
    }

    @objc private func fontWillChange(_ notification: Notification) {
        guard !isMiniMapRenderer else { return }
        positionsBeforeFontChange = nil
        positionsBeforeFontChange = saveLayoutPositions()
    }

    /// 今表示しているタイプ別フォント（第 8 次全面测试 C9。共通のフォントなら nil）
    private var shownTypeFont: EditorTypeFont?

    /// 文書のタイプ別フォントが、今表示しているものと違う（タイプ・その設定が変わった）
    private var typeFontChanged: Bool {
        (shownTypeFont != nil || document.usesTypeFont) && document.typeFont != shownTypeFont
    }

    /// 文書のフォント（font(for:)）で表示する。排版し直すのは呼ぶほう。
    /// 戻り値：文書の排版のフォントも替わった（同じ文書のほかのペインが先に替えて、もう排版し直してあるなら false）
    @discardableResult
    private func adoptDocumentFont() -> Bool {
        shownTypeFont = document.typeFont
        let documentFont = Self.font(for: document)
        let layoutFontChanged = document.setOwnLayoutFont(name: shownTypeFont == nil ? nil : documentFont.fontName, size: Int(documentFont.pointSize))
        font = Self.withoutLigatures(documentFont)
        boldFont = Self.boldFont(of: font)
        wideFont = Self.wideForm(font)
        wideBoldFont = Self.wideForm(boldFont)
        glyphForms.removeAll()
        fontSets.removeAll()
        return layoutFontChanged
    }

    private func applyFontChange() {
        adoptDocumentFont()
        document.relayout()
        settings = document.viewSettings
        updateFontMetrics()
        if settings.wrapMethod == .windowWidth && !isMiniMapRenderer {
            _ = document.setWrap(.windowWidth, columns: windowWrapColumns)
        }
        let markedString = markedText
        markedText = markedString	// 未确定文字也用新的字体
        contentDidChange(scrollsToCaret: false)
    }

    @objc private func keyboardInputSourceDidChange(_ notification: Notification) {
        needsDisplay = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    /// 行番号とテキストの隙間（点。共通設定が変わったら読み直す）
    var lineNumberRightSpace: CGFloat = EditorTextView.readLineNumberRightSpace()
    /// 今の描画で背景画像を描いたか
    var hasBackgroundImage = false

    /// 第 72 步（差異表 17）：窓口を有効にするクリックでもキャレットを動かす（原版の既定）。
    /// 共通設定『全般』の「マウスクリックでのアクティブ化ではカーソルを移動しない」が ON なら、そのクリックは窓口を有効にするだけ（原版 WM_MOUSEACTIVATE の MA_ACTIVATEANDEAT）
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        !Ini.common.bool("NoCaretMoveByActivation")
    }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    // MARK: - 逻辑位置的换算

    private var lineCount: Int { document.lineCount }

    func lineText(_ line: Int) -> NSString {
        line < lineCount ? document.line(at: line) as NSString : ""
    }

    /// 逻辑行里 column 处的一个字（原版的一个字：补充平面字符、字＋IVS 算一个字。第 78 步起结合字符・半角浊点是另一个字）的范围。
    /// 只取出前后的一点文字（第 36 步：超长行里移动光标、删除一个字时不取出整行）
    func composedCharacterRange(line: Int, at column: Int) -> NSRange {
        let window = 64
        let from = max(0, column - window)
        let to = min(lineLength(line), column + window)
        guard from < to else { return NSRange(location: column, length: 0) }
        let text = document.text(in: EditorRange(from: EditorPosition(line: line, column: from),
                                                 to: EditorPosition(line: line, column: to))) as NSString
        let range = Self.originalCharacterRange(text, at: min(max(0, column - from), text.length - 1))
        return NSRange(location: range.location + from, length: range.length)
    }

    /// 第 78 步：原版の一文字（CNativeW::GetSizeOfChar）。サロゲートペアは 2、字＋IVS 異体字セレクタ（U+E0100〜E01EF）は 3、
    /// ほかは UTF-16 の 1 字ずつ（半角の濁点 ﾞ・結合文字も別の字。macOS の書記素クラスタとは違う）
    static func originalCharacterRange(_ text: NSString, at index: Int) -> NSRange {
        let n = text.length
        guard n > 0 else { return NSRange(location: 0, length: 0) }
        func high(_ i: Int) -> Bool { i >= 0 && i < n && (0xD800...0xDBFF).contains(text.character(at: i)) }
        func low(_ i: Int) -> Bool { i >= 0 && i < n && (0xDC00...0xDFFF).contains(text.character(at: i)) }
        func ivs(_ i: Int) -> Bool { i >= 0 && i + 1 < n && text.character(at: i) == 0xDB40 && (0xDD00...0xDDEF).contains(text.character(at: i + 1)) }
        var s = min(max(0, index), n - 1)
        if low(s) && high(s - 1) { s -= 1 }
        // IVS の前が普通の字（サロゲートでない）ならその字と一緒
        if ivs(s), s > 0, !low(s - 1), !high(s - 1) { s -= 1 }
        if high(s) && low(s + 1) { return NSRange(location: s, length: 2) }
        if ivs(s + 1) { return NSRange(location: s, length: 3) }
        return NSRange(location: s, length: 1)
    }

    /// 一行的长度（不含换行符）。不取出文字（第 36 步：超长行里每次移动光标都复制整行会很慢）
    func lineLength(_ line: Int) -> Int {
        line < lineCount ? document.lineLength(at: line) : 0
    }

    static func same(_ a: EditorPosition, _ b: EditorPosition) -> Bool {
        a.line == b.line && a.column == b.column
    }

    /// 逻辑位置 → 文档全文的下标（第 36 步：核心库按行的长度计算，不取出每行的文字）
    func offset(of position: EditorPosition) -> Int {
        document.offset(of: position)
    }

    /// 文档全文的下标 → 逻辑位置（落在换行符中间时取换行符之前）
    func position(ofOffset offset: Int) -> EditorPosition {
        document.position(atOffset: offset)
    }

    /// 文档全文的一部分（range 是全文的下标）。只取出涉及的行（第 36 步：大文件里不做出全文）
    func documentSubstring(_ range: NSRange) -> String {
        guard range.length > 0 else { return "" }
        // 两端都是字符的边界（不在换行符的中间）时直接取这一段：超长行里不取出整行
        let start = position(ofOffset: range.location)
        let stop = position(ofOffset: range.location + range.length)
        if offset(of: start) == range.location && offset(of: stop) == range.location + range.length {
            return document.text(in: EditorRange(from: start, to: stop))
        }
        let first = start.line
        let last = stop.line
        let from = EditorPosition(line: first, column: 0)
        let end = document.endPosition
        let to = last + 1 < lineCount ? EditorPosition(line: last + 1, column: 0) : end
        let text = document.text(in: EditorRange(from: from, to: to)) as NSString
        let base = offset(of: from)
        let lo = min(max(0, range.location - base), text.length)
        let hi = min(max(lo, range.location + range.length - base), text.length)
        return text.substring(with: NSRange(location: lo, length: hi - lo))
    }

    private var markedStart: Int { offset(of: caret) }
    private var markedLength: Int { markedText.length }

    /// 虚拟文字的下标 → 文档全文的下标（未确定文字里的位置都算在光标处）
    private func documentOffset(fromVirtual v: Int) -> Int {
        guard hasMarkedText() else { return v }
        let start = markedStart
        if v <= start { return v }
        if v < start + markedLength { return start }
        return v - markedLength
    }

    // MARK: - 排版行（核心库的排版，第 27 步）

    /// 画面上的一行：一个排版行，或者文档末尾的空行（最后一行以换行结束时放光标和 [EOF] 的行）
    struct Row {
        let start: EditorPosition       //!< 在逻辑行里的开始位置
        let text: NSString              //!< 这一段的文字（不含换行符）
        let eol: EditorEol              //!< 带的换行符（逻辑行的最后一段）
        let xs: [CGFloat]               //!< 每个字符的左端（相对文字区域的左端），最后多一个
        let isLayoutLine: Bool          //!< false：文档末尾的空行
        private let kana = Kana()

        /// 整行里有没有假名（字形的地区按整行判断）。很长的行不能每次重画都数一遍，记住
        var hasKana: Bool {
            if let known = kana.found { return known }
            let found = EditorTextView.hasKana(text as String)
            kana.found = found
            return found
        }
        private final class Kana { var found: Bool? }
    }

    private var rowCache: [Int: Row] = [:]
    /// 缓存做出来时文档的 changeCount
    private var cachedChangeCount: UInt = .max

    /// 画面上的行数
    var displayLineCount: Int {
        let count = document.layoutLineCount
        if count == 0 { return 1 }
        return document.layoutLine(at: count - 1).eol != .none ? count + 1 : count
    }

    /// 排版行里每个字的左端（性能第 5 步：不经过 NSNumber 的数组）
    static func charPositions(_ document: EditorDocument, layoutLine index: Int) -> [CGFloat] {
        document.charPositionData(ofLayoutLine: index).withUnsafeBytes { raw in
            raw.bindMemory(to: Int32.self).map { CGFloat($0) }
        }
    }

    func row(_ index: Int) -> Row {
        if let cached = rowCache[index] { return cached }
        let row: Row
        if index >= 0 && index < document.layoutLineCount {
            let layout = document.layoutLine(at: index)
            // 只取出这一段（第 36 步：很长的逻辑行折り返し成很多排版行时，不取出整行）
            let end = EditorPosition(line: layout.start.line, column: layout.start.column + layout.length)
            row = Row(start: layout.start,
                      text: document.text(in: EditorRange(from: layout.start, to: end)) as NSString,
                      eol: layout.eol,
                      xs: Self.charPositions(document, layoutLine: index),
                      isLayoutLine: true)
        } else {
            row = Row(start: document.endPosition, text: "", eol: .none, xs: [0], isLayoutLine: false)
        }
        rowCache[index] = row
        return row
    }

    /// 这一行之后接着同一逻辑行的下一段（折り返した行）
    func isWrapped(_ index: Int) -> Bool {
        let r = row(index)
        return r.isLayoutLine && r.eol == .none && index + 1 < document.layoutLineCount
    }

    /// 逻辑位置 → 画面上的行和行内下标。preferLineEnd 时，折り返し的位置算上一行的末尾
    func rowAndIndex(of position: EditorPosition, preferLineEnd: Bool = false) -> (row: Int, index: Int) {
        Self.layoutPositionQueriesForTesting &+= 1
        let layout = document.layoutPosition(of: position)
        var r = min(max(0, layout.line), displayLineCount - 1)
        if preferLineEnd && r > 0 && isWrapped(r - 1) && Self.same(row(r).start, position) {
            r -= 1
            return (r, row(r).text.length)
        }
        let current = row(r)
        let index = position.line == current.start.line ? position.column - current.start.column : 0
        return (r, min(max(0, index), current.text.length))
    }

    /// 光标所在的行和行内下标
    var caretRowAndIndex: (row: Int, index: Int) {
        // 画面的每个字都要用（未确定文字让开的位置）：光标、文档都没变时用上次的结果（第 36 步）
        if let cached = caretRowCache, Self.same(cached.caret, caret), cached.atLineEnd == caretAtLineEnd,
           cached.changeCount == cachedChangeCount, cachedChangeCount == document.changeCount {
            return cached.value
        }
        let value = rowAndIndex(of: caret, preferLineEnd: caretAtLineEnd)
        caretRowCache = (caret, caretAtLineEnd, cachedChangeCount, value)
        return value
    }
    private var caretRowCache: (caret: EditorPosition, atLineEnd: Bool, changeCount: UInt, value: (row: Int, index: Int))?

    /// 第 66 步：キャレットのレイアウト位置（原版 GetCaretLayoutPos。x は排版単位 = 点）
    var caretLayout: EditorLayoutPosition {
        if let o = caretLayoutOverride { return o }
        let c = caretRowAndIndex
        let xs = row(c.row).xs
        return EditorLayoutPosition(line: c.row, x: Int(xs[min(max(0, c.index), xs.count - 1)]))
    }

    /// 第 66 步：キャレットのロジック位置（原版 GetCaretLogicPos：レイアウト位置から求めるので、行末より右のこともある）
    var caretLogicRaw: EditorPosition {
        if let stale = staleCaretLogic {
            let c = caretLayout
            if stale.changeCount == document.changeCount && stale.layout.line == c.line && stale.layout.x == c.x { return stale.logic }
            staleCaretLogic = nil
        }
        guard let o = caretLayoutOverride else { return caret }
        return document.logicPosition(of: o)
    }

    /// 選択の起点にするとき覚えるレイアウト位置：行末より右・文字の途中と、折り返した行の行末（ロジック位置は次の行の頭と同じ。
    /// 覚えないと、そこをクリックしただけでマクロの IsTextSelected が 1 になった。第 8 次全面测试 D21）。ほかは nil（ロジック位置から求める）
    var caretLayoutForAnchor: EditorLayoutPosition? { caretLayoutOverride ?? (caretAtLineEnd ? caretLayout : nil) }

    /// 第 66 步：選択の起点のレイアウト位置
    var selectionAnchorLayoutPosition: EditorLayoutPosition? {
        guard let anchor = selectionAnchor, !isBoxSelection else { return nil }
        if let layout = selectionAnchorLayout { return layout }
        return document.layoutPosition(of: anchor)
    }

    /// 第 66 步：レイアウト位置にキャレットを置く（原版 CCaret::MoveCursor：レイアウト位置のまま置き、ロジック位置はそこから求める）。
    /// 文書の中の普通の位置（文字の境目）なら caretLayoutOverride は使わない
    func setCaretLayout(_ layout: EditorLayoutPosition, keepPreferredX: Bool = false) {
        var p = layout
        // 原版 GetAdjustCursorPos：最後の行より下は最後の位置
        if p.line >= displayLineCount || (p.line >= document.layoutLineCount && displayLineCount <= document.layoutLineCount) {
            setCaret(document.endPosition, keepPreferredX: keepPreferredX)
            return
        }
        p.line = max(0, p.line)
        p.x = max(0, p.x)
        let current = row(p.line)
        let xs = current.xs
        let width = Int(xs[xs.count - 1])
        if !current.isLayoutLine {
            setCaret(current.start, keepPreferredX: keepPreferredX)	// [EOF] だけの行は 0 桁目だけ
            return
        }
        let wrapped = isWrapped(p.line)
        // 文字の境目なら普通の位置
        if p.x <= width, let i = xs.firstIndex(where: { Int($0) == p.x }) {
            setCaret(position(row: p.line, index: i), keepPreferredX: keepPreferredX, atLineEnd: wrapped && i == current.text.length)
            return
        }
        let logic = document.logicPosition(of: p)
        let clamped = EditorPosition(line: logic.line, column: min(logic.column, lineLength(logic.line)))
        // 第 9 次全面测试（D92）：行末に置いただけの所へはスクロールしない（横にスクロールしているとき、1 桁動くたびに画面も動いた）
        placeCaret(clamped, keepPreferredX: keepPreferredX, atLineEnd: wrapped && p.x >= width)
        caretLayoutOverride = p
        contentDidChange(keepCaches: true)
    }

    /// 画面上的行和行内下标 → 逻辑位置
    func position(row r: Int, index: Int) -> EditorPosition {
        let current = row(r)
        if !current.isLayoutLine { return current.start }
        return EditorPosition(line: current.start.line, column: current.start.column + min(max(0, index), current.text.length))
    }

    // MARK: - 坐标

    /// 一个半角字的宽度（核心库的排版单位）
    var charWidth: CGFloat { CGFloat(max(1, document.charWidth)) }

    /// 行号的位数（原版 CTextArea::DetectWidthOfLineNumberArea_calculate）
    var lineNumberDigits: Int {
        let count = settings.lineNumberPerLogicalLine ? lineCount : document.layoutLineCount
        return max(settings.lineNumberMinDigits, String(max(1, count)).count)
    }

    /// 行号区域的宽度：位数 + 前面的空白 1 字 + 右边的间隔 1 字（原版的 m_nViewAlignLeftCols）。
    /// 不显示行号时 8 点（与原版相同）
    var gutterWidth: CGFloat {
        if isMiniMapRenderer { return miniMapGutter }	// 第 60 步：ミニマップは行番号なし 4 ドット（原版 CTextArea::UpdateAreaMetrics）
        return settings.showLineNumbers ? charWidth * CGFloat(lineNumberDigits + 2) : 8
    }

    /// 第 72 步（差異表 21）：行番号とテキストの隙間（原版 CTextArea の LeftYohaku＝m_nLineNumRightSpace）。ミニマップはなし
    var textOriginX: CGFloat { gutterWidth + (isMiniMapRenderer ? 0 : lineNumberRightSpace) }

    /// 行番号の区域の左端（文書の座標）。横にスクロールしても画面の左端から動かない（原版：動くのは本文だけ。
    /// 第 8 次全面测试 B9：以前は本文と一緒に画面の外へ出て、行番号が見えなくなった）
    var gutterLeft: CGFloat {
        guard !isMiniMapRenderer, let clip = enclosingScrollView?.contentView, clip.documentView === self else { return 0 }
        return max(0, clip.bounds.minX)
    }

    /// 本文の見える所の左端（行番号と隙間の右。文書の座標）。原版 CTextArea::GetAreaLeft
    var textAreaLeft: CGFloat { gutterLeft + textOriginX }

    /// 行番号を描いてある所（gutterLeft）
    private var drawnGutterLeft: CGFloat = 0

    /// 横にスクロールした：行番号の前の所（本文が見えるようになる）と今の所を描き直す。
    /// 見えない行も：AppKit は描いたものを取っておいて、スクロールで戻ってきたときに描き直さないことがある
    @objc private func clipViewBoundsDidChange(_ notification: Notification) {
        refreshPointerSoon()	// PointerShape.swift
        let left = gutterLeft
        guard left != drawnGutterLeft else { return }
        // 左へ戻ったとき：右へ動いている間に描いた行は、行番号より左の字を描いていない。AppKit はそこも描いたものとして取っておき、
        // 見えてきても描き直さないことがある（窓口に収まる短い文書）。見えてくる所も描き直す（S388）
        if left < drawnGutterLeft {
            setNeedsDisplay(pixelAligned(NSRect(x: left - 1, y: 0, width: drawnGutterLeft - left + textOriginX + 2, height: bounds.height)))
        } else {
            for x in [drawnGutterLeft, left] {
                setNeedsDisplay(pixelAligned(NSRect(x: x - 1, y: 0, width: textOriginX + 2, height: bounds.height)))
            }
        }
        drawnGutterLeft = left
    }

    /// 描き直すことにした範囲（単体テスト用。nil のときは記録しない）
    var invalidatedRects: [NSRect]?
    override func setNeedsDisplay(_ invalidRect: NSRect) {
        invalidatedRects?.append(invalidRect)
        super.setNeedsDisplay(invalidRect)
    }

    /// 共通設定『ウィンドウ』の「行番号とテキストの隙間」（sakura.ini nLineNumberRightSpace）
    static func readLineNumberRightSpace() -> CGFloat {
        CGFloat(min(32, max(0, Ini.common.int("nLineNumberRightSpace", default: 0))))
    }

    func lineTop(_ row: Int) -> CGFloat {
        topMargin + CGFloat(row) * lineHeight
    }

    func rowIndex(atY y: CGFloat) -> Int {
        let r = floor((y - topMargin) / lineHeight)
        // 第 66 步：窓口に入っていないビューの visibleRect は無限大のことがある（Int にできず止まっていた）
        guard r.isFinite else { return r > 0 ? max(0, displayLineCount - 1) : 0 }
        return min(max(0, Int(max(-1, min(r, CGFloat(Int32.max))))), displayLineCount - 1)
    }

    /// 行内下标的横向位置（视图坐标）。光标所在的行里，光标之后的文字让开未确定文字的宽度
    func displayX(row r: Int, index: Int) -> CGFloat {
        let xs = row(r).xs
        var x = textOriginX + xs[min(max(0, index), xs.count - 1)]
        if hasMarkedText() {
            let c = caretRowAndIndex
            if r == c.row && index >= c.index { x += markedWidth }
        }
        return x
    }

    /// 横向位置 → 行内下标（最近的字符边界，不落在补充平面字符的中间）
    func index(row r: Int, x: CGFloat) -> Int {
        let current = row(r)
        let length = current.text.length
        let xs = current.xs
        // 与 displayX 相同（光标之后让开未确定文字的宽度）。很长的排版行也快：二分查找（第 36 步）
        var shiftFrom = Int.max
        if hasMarkedText() {
            let c = caretRowAndIndex
            if c.row == r { shiftFrom = c.index }
        }
        func dx(_ i: Int) -> CGFloat {
            textOriginX + xs[min(max(0, i), xs.count - 1)] + (i >= shiftFrom ? markedWidth : 0)
        }
        // 第一个右端超过 x 的字
        var lo = 0, hi = length
        while lo < hi {
            let mid = (lo + hi) / 2
            if x < dx(mid + 1) { hi = mid } else { lo = mid + 1 }
        }
        var result = length
        if lo < length {
            let left = dx(lo), right = dx(lo + 1)
            result = (x - left) > (right - left) / 2 ? lo + 1 : lo
        }
        if result < length {
            result = Self.originalCharacterRange(current.text, at: result).location	// 第 78 步：原版の文字の単位（←→ と同じ）
        }
        return result
    }

    /// 最後の行より下の何もない所か。原版はそこを押すと文書の終わり（CCaret::GetAdjustCursorPos。第 8 次全面测试 B12：
    /// 以前は最後の行の、マウスの真上の字だった）
    func isBelowText(_ point: NSPoint) -> Bool { point.y >= lineTop(displayLineCount) }

    /// 行番号の所か（B9：横にスクロールしていても画面の左端）
    func isOnLineNumber(_ point: NSPoint) -> Bool { point.x < textAreaLeft }

    /// 押した所。行番号の所なら行の先頭（原版 OnLBUTTONDOWN の GetDocumentLeftClientPointX。そこに隠れている字ではない）
    func pressedPoint(_ point: NSPoint) -> NSPoint {
        isOnLineNumber(point) ? NSPoint(x: min(point.x, textOriginX), y: point.y) : point
    }

    /// 视图坐标里的一点 → 逻辑位置。行末的右边是那一行的末尾（折り返した行也一样）
    func position(at point: NSPoint) -> EditorPosition {
        if isBelowText(point) { return document.endPosition }
        let r = rowIndex(atY: point.y)
        return position(row: r, index: index(row: r, x: point.x))
    }

    /// 光标在视图坐标里的矩形（有未确定文字时在输入法选中的位置）
    var caretRect: NSRect {
        if let o = caretLayoutOverride, !hasMarkedText() {
            // 第 66 步：行末より右・文字の途中のキャレット（原版 CalcCaretDrawPos）
            return NSRect(x: textOriginX + CGFloat(o.x), y: lineTop(o.line), width: overwriteCaretWidth ?? 2, height: lineHeight)
        }
        let c = caretRowAndIndex
        var x = displayX(row: c.row, index: c.index)
        if hasMarkedText() {
            x = textOriginX + row(c.row).xs[c.index] + CTLineGetOffsetForStringIndex(markedLine, markedSelection.location, nil)
        }
        // 上書きモード时是一个字的宽度（第 34 步）
        return NSRect(x: x, y: lineTop(c.row), width: overwriteCaretWidth ?? 2, height: lineHeight)
    }

    // MARK: - 颜色（第 28 步）

    /// 重新取得类型别设置的颜色
    func reloadColors() {
        // 第 32 步：検索文字列の色（search〜search5），第 33 步：语法颜色（comment〜pageView）也
        colors = (0...EditorColorIndex.pageView.rawValue).map {
            document.color(for: EditorColorIndex(rawValue: $0) ?? .text)
        }
    }

    static func sameColors(_ a: [EditorColorSetting], _ b: [EditorColorSetting]) -> Bool {
        a.count == b.count && !zip(a, b).contains {
            $0.text != $1.text || $0.back != $1.back || $0.display != $1.display || $0.bold != $1.bold || $0.underline != $1.underline
        }
    }

    func color(_ index: EditorColorIndex) -> EditorColorSetting {
        index.rawValue < colors.count ? colors[index.rawValue] : document.color(for: index)
    }

    /// 0xRRGGBB → NSColor（原版的 COLORREF 是 sRGB）
    static func nsColor(_ rgb: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
                green: CGFloat((rgb >> 8) & 0xFF) / 255,
                blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }

    /// 同じ色の CGColor（性能第 6 步：画每一行的每种颜色都要一个，每次新建占了画字时间的一成）
    static func cgColor(_ rgb: UInt32) -> CGColor {
        if let cached = cgColors[rgb] { return cached }
        let color = nsColor(rgb).cgColor
        if cgColors.count >= 1024 { cgColors.removeAll(keepingCapacity: true) }
        cgColors[rgb] = color
        return color
    }
    private static var cgColors: [UInt32: CGColor] = [:]

    /// 文字的背景色（原版的 m_crBack）
    private var textBack: UInt32 { color(.text).back }

    /// 原版 MakeColor2：a 占 alpha/256，b 占其余
    static func mix(_ a: UInt32, _ b: UInt32, alpha: UInt32 = 255 * 30 / 100) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            (((a >> shift) & 0xFF) * alpha + ((b >> shift) & 0xFF) * (256 - alpha)) / 256
        }
        return (channel(16) << 16) | (channel(8) << 8) | channel(0)
    }

    /// 原版 CEditView::GetTextColorByColorInfo2：info（选择范围等）叠在 base 上时的文字色。
    /// 文字色和背景色相同时是「反転表示」（背景是文字的背景色时）或 30% 的半透明
    func overlayTextColor(_ info: EditorColorSetting, on base: UInt32) -> UInt32 {
        if info.text != info.back { return info.text }
        if info.back == textBack { return base ^ 0xFFFFFF }
        return Self.mix(info.text, base)
    }

    /// 原版 CEditView::GetBackColorByColorInfo2：叠在 base 上时的背景色
    func overlayBackColor(_ info: EditorColorSetting, on base: UInt32) -> UInt32 {
        if info.text != info.back { return info.back }
        if info.back == textBack { return base ^ 0xFFFFFF }
        return Self.mix(info.back, base)
    }

    /// 行的背景色（原版：カーソル行背景色 > 奇数行の背景色 > テキスト）
    func rowBackColor(_ r: Int) -> UInt32 {
        if let pageRows = miniMapPageRows {
            // 第 60 步：ミニマップはカーソル行・奇数行の色なし、作業中のペインの表示範囲の行は「ミニマップの表示範囲」の色
            // （原版 CColorStrategyPool::OnChangeColor... COLORIDX_PAGEVIEW、CEditView::DispLineNew）
            let page = color(.pageView)
            return page.display && pageRows().contains(r) ? page.back : textBack
        }
        let caretLine = color(.caretLineBackground)
        if caretLine.display && r == caretRowAndIndex.row { return caretLine.back }
        let even = color(.evenLineBackground)
        if even.display && r % 2 == 1 { return even.back }
        return textBack
    }

    /// 记号等的背景色：与文字的背景色相同时用行的背景色（原版的「透過」）
    private func backColor(_ info: EditorColorSetting, rowBack: UInt32) -> UInt32 {
        info.back == textBack ? rowBack : info.back
    }

    // MARK: - 选择（第 28 步）

    static func less(_ a: EditorPosition, _ b: EditorPosition) -> Bool {
        a.line < b.line || (a.line == b.line && a.column < b.column)
    }

    /// 普通的选择范围（从前到后）。没有选择或矩形选择时 nil
    var selection: EditorRange? {
        if let s = validLockSearchSelection {
            return Self.same(s.from, s.to) ? nil : (Self.less(s.to, s.from) ? EditorRange(from: s.to, to: s.from) : s)
        }
        if let end = selectAllEnd, let anchor = selectionAnchor, !isBoxSelection {
            return Self.same(anchor, end) ? nil : EditorRange(from: anchor, to: end)
        }
        guard let anchor = selectionAnchor, !isBoxSelection else { return nil }
        // 第 78・80 步：改行のある行の行末より右のキャレット・選択の起点は、原版ではロジック位置が改行の後ろ（次の行の頭）。
        // 選択は改行を含む（上・行頭へ伸ばすと改行から、下へ伸ばすと次の行の頭から。コピーは改行で終わる・切り取りは次の行とつながる）。
        // クリック・F6 の直後は起点もキャレットも行末より右の同じ所で、選択はない
        // 改行文字の上（行の幅 + 1 点など。MoveCursor の行末より右の桁）は、選択の終わりなら改行を含め、始まりなら行末（その行も選択に入る。第 76 步）
        var caretLater = true
        if selectionAnchorLayout != nil || caretLayoutOverride != nil, let a = selectionAnchorLayoutPosition {
            let c = caretLayout
            if a.line == c.line && a.x == c.x { return nil }	// 改行の上（行末より 1 点右など）で始めただけ：改行も選ばない
            caretLater = a.line < c.line || (a.line == c.line && a.x < c.x)
        }
        let from = effectiveSelectionEnd(selectionAnchorLayout, anchor, later: !caretLater)
        let to = effectiveSelectionEnd(caretLayoutOverride, caret, later: caretLater)
        guard !Self.same(from, to) else { return nil }
        return Self.less(from, to) ? EditorRange(from: from, to: to) : EditorRange(from: to, to: from)
    }

    /// 第 80 步：選択の端のロジック位置。改行のある行の行末より右なら改行の後ろ（改行文字の上で選択の始まりのときは行末）
    private func effectiveSelectionEnd(_ layout: EditorLayoutPosition?, _ logic: EditorPosition, later: Bool) -> EditorPosition {
        guard let layout, let next = afterEolPosition(layout) else { return logic }
        if later || layout.x >= Int(row(layout.line).xs.last ?? 0) + layoutUnit { return next }
        return logic
    }

    /// 第 80 步：改行のある行の行末より右のレイアウト位置のロジック位置（原版 LayoutToLogic：改行の後ろ = 次の行の頭）。
    /// そうでない位置は nil（行の中・改行のない行は文書の中に収めた位置を使う）
    func afterEolPosition(_ o: EditorLayoutPosition) -> EditorPosition? {
        guard o.line < document.layoutLineCount, isBeyondLineEnd(o) else { return nil }
        let r = row(o.line)
        guard r.isLayoutLine, r.eol != .none else { return nil }
        return EditorPosition(line: r.start.line + 1, column: 0)
    }

    /// 第 80 步：原版 CEditView::IsEmptyArea（1 点）：そのレイアウト位置に文字がない（改行のある行は行末より右、改行のない行は行末から右）
    func isEmptyArea(_ p: EditorLayoutPosition) -> Bool {
        guard p.line < document.layoutLineCount else { return true }
        let r = row(p.line)
        guard r.isLayoutLine else { return true }
        let width = Int(r.xs.last ?? 0)
        return r.eol == .none ? p.x >= width : p.x > width
    }

    /// 第 80 步：選択の起点とキャレットのレイアウト位置は違うのに、ロジック位置では空の選択（行末より右・文字の途中）を消す・切り取る
    /// （原版 Command_CUT → DeleteData：クリップボードは空。1 行の中で文字のない所なら選択を解除して左上へ（取り消しの 1 歩なし）、
    /// そうでなければ何も消さないが取り消しの 1 歩（undoCaret：取り消したときのカーソル。省略はキャレットのロジック位置））。そうでなければ false
    func deleteEmptyLayoutSelection(cut isCut: Bool, undoCaret: EditorPosition? = nil) -> Bool {
        guard selection == nil, !isBoxSelection, selectionAnchor != nil, let a = selectionAnchorLayoutPosition else { return false }
        let c = caretLayout
        guard a.line != c.line || a.x != c.x else { return false }
        if isCut { setClipboard("") }
        let raw = caretLogicRaw
        clearSelection()
        let topLeft = EditorLayoutPosition(line: min(a.line, c.line), x: min(a.x, c.x))
        let empty = a.line == c.line && isEmptyArea(topLeft)
        if empty { setCaretLayout(topLeft) }
        if !empty || undoCaret != nil { document.recordCaretStep(undoCaret ?? raw) }
        return true
    }

    /// 幅 0 の選択が有効か（原版の m_sSelect が始点＝終点のまま IsValid：範囲選択の固定中、先頭の行の ⇧↑・最後の行の ⇧↓、
    /// 正規表現の幅 0 の一致）。原版は「選択あり」なので、切り取り・削除などはカーソル行や次の文字には働かない（第 8 次全面测试 D20）
    var isEmptySelectionValid: Bool {
        selection == nil && !isBoxSelection && selectionAnchor != nil && ((selectingLock && !lockedSelectionCleared) || emptySelectionKept)
    }

    /// 第 103 步：幅 0 の選択で Delete・BackSpace：原版は選択ありとして空の範囲を消す（DeleteData）。
    /// 文字は消さないが取り消しの 1 歩になり変更あり、選択は解除。テキストのないところ（行末より右）なら選択の解除だけ。処理したら true
    @discardableResult
    func deleteEmptyLockedSelection() -> Bool {
        guard isEmptySelectionValid, let a = selectionAnchorLayoutPosition else { return false }
        let c = caretLayout
        guard a.line == c.line && a.x == c.x else { return false }
        let raw = caretLogicRaw
        let at = caret
        clearSelection()
        if isEmptyArea(c) { return true }
        document.beginEdit()
        document.appendMoveCaret(raw)
        document.insertEmpty(at: at)
        document.endEdit()
        textChanged()
        return true
    }

    /// 第 80 步：選択範囲を消す。キャレットが行末より右・文字の途中なら、取り消したらそのロジック位置へ
    /// （原版 DeleteData の CMoveCaretOpe(GetCaretLogicPos())）
    func deleteSelected(_ range: EditorRange) {
        guard caretLayoutOverride != nil else {
            replace(range, with: "")
            return
        }
        let raw = caretLogicRaw
        document.beginEdit()
        document.appendMoveCaret(raw)
        replace(range, with: "")
        document.endEdit()
    }

    /// 矩形选择的范围：画面上的行（top...bottom）和横向位置（文字区域里的点，left..<right）
    var boxSelection: (top: Int, bottom: Int, left: CGFloat, right: CGFloat)? {
        guard isBoxSelection, boxAnchor != boxEnd else { return nil }
        return (min(boxAnchor.row, boxEnd.row), max(boxAnchor.row, boxEnd.row),
                min(boxAnchor.x, boxEnd.x), max(boxAnchor.x, boxEnd.x))
    }

    var hasSelection: Bool { selection != nil || boxSelection != nil }

    /// 第 83 步：有効な矩形選択（原版 IsBoxSelecting() && IsTextSelected()）。起点と終点が同じ点の矩形も、選択が解除されていなければ含む
    var validBoxRange: EditorBoxRange? {
        guard isBoxSelection, boxAnchor != boxEnd || !boxSelectionCleared else { return nil }
        return EditorBoxRange(top: min(boxAnchor.row, boxEnd.row), bottom: max(boxAnchor.row, boxEnd.row),
                              left: Int(min(boxAnchor.x, boxEnd.x)), right: Int(max(boxAnchor.x, boxEnd.x)))
    }

    /// 第 83 步：矩形選択の終わりをキャレットの位置にする（原版 ChangeSelectAreaByCurrentCursor）。キャレットが起点に戻ったら選択なし
    func changeBoxSelectionToCaret() {
        boxEnd = caretBoxPoint
        boxSelectionCleared = boxEnd == boxAnchor
        needsDisplay = true
    }

    /// 第 83 步：矩形選択の移動の始め（原版 Command_UP 等の BeginSelectArea：選択がなければキャレットから選択を始める）
    func beginBoxSelectAreaIfCleared() {
        guard isBoxSelection, boxSelectionCleared, boxAnchor == boxEnd else { return }
        boxAnchor = caretBoxPoint
        boxEnd = boxAnchor
        boxSelectionCleared = false
    }

    /// 第 83 步：矩形選択の削除（原版 CEditView::DeleteData の矩形選択）。どの行も矩形の左端に文字がなければ選択を解いて
    /// キャレットを左上へ（行末より右でもそのまま。取り消しの 1 歩はない）。そうでなければ各行の矩形の部分を消し、キャレットは左上
    /// （行の中なら文字の先頭にそろえる）。取り消すと命令の前のキャレット（ロジック位置）、やり直すと左上（前後の CMoveCaretOpe）
    func deleteBoxSelection(_ box: EditorBoxRange) {
        let topLeft = EditorLayoutPosition(line: box.top, x: box.left)
        let raw = caretLogicRaw
        clearSelection()
        if (box.top...box.bottom).allSatisfy({ isEmptyArea(EditorLayoutPosition(line: $0, x: box.left)) }) {
            setCaretLayout(topLeft)
            return
        }
        document.beginEdit()
        document.appendMoveCaret(raw)
        let at = document.deleteBox(box)
        textChanged()
        if box.top < document.layoutLineCount, row(box.top).isLayoutLine, box.left <= Int(row(box.top).xs.last ?? 0) {
            setCaret(at)
        } else {
            setCaretLayout(topLeft)
        }
        document.appendMoveCaret(caretLogicRaw)
        document.endEdit()
    }

    /// 第 83 步：矩形の命令の終わり（原版 ConvSelectedArea・Command_PASTEBOX・Command_INDENT 等）：キャレットをそのレイアウト位置へ
    /// （行末より右・文字の途中でもそのまま）。やり直したときにそこへ戻る CMoveCaretOpe を入れる。編集のまとまりの中で呼ぶ
    func finishBoxCommand(caretAt layout: EditorLayoutPosition) {
        textChanged()
        setCaretLayout(layout)
        document.appendMoveCaret(caretLogicRaw)
    }

    func clearSelection() {
        if selectionAnchor != nil || isBoxSelection {
            needsDisplay = true
            bracketHighlightDirty = true	// 原版 CViewSelect：選択の終了で SetBracketPairPos(true)
        }
        selectionAnchor = nil
        selectionAnchorLayout = nil
        isBoxSelection = false
        boxSelectionCleared = false
        replaceBoxSelection = nil
        selectingLock = false	// 原版 DisableSelectArea 也解除选择的锁定
    }

    /// 普通选择时，这一行里被选中的字符（行内下标）和是否选中了换行符
    private func selectedIndices(row r: Int) -> (range: Range<Int>, eol: Bool)? {
        guard let sel = selection else { return nil }
        let current = row(r)
        guard current.isLayoutLine else { return nil }
        let line = current.start.line
        if line < sel.from.line || line > sel.to.line { return nil }
        let rowStart = current.start.column
        let length = current.text.length
        let from = line == sel.from.line ? sel.from.column - rowStart : Int.min / 2
        let to = line == sel.to.line ? sel.to.column - rowStart : Int.max / 2
        let lo = min(max(0, from), length)
        let hi = max(lo, min(length, to))
        let eol = current.eol != .none && line < sel.to.line && from <= length
        if lo == hi && !eol { return nil }
        return (lo..<hi, eol)
    }

    /// 原版 IsTextSelected：行末より右の文字のない所だけの選択（フリーカーソル）も含む
    private var isSelectingAnything: Bool { hasSelection || selectionLayoutRange != nil }

    /// 普通の選択の、行末より右（文字のない所）の部分。レイアウト単位（フリーカーソル。第 8 次全面测试 C26）。
    /// 原版 DrawLayoutLine の「テキストのない部分の矩形選択を作画」は普通の選択でも塗る：選択の終わりの行だけ（それより上の行は INT_MAX なので塗らない）
    private func selectedEmptyArea(row r: Int) -> Range<Int>? {
        guard !isBoxSelection, selectionAnchorLayout != nil || caretLayoutOverride != nil,
              let (from, to) = selectionLayoutRange, r == to.line else { return nil }
        let current = row(r)
        let left = max(current.isLayoutLine ? Int(current.xs.last ?? 0) : 0, from.line == r ? from.x : 0)
        return left < to.x ? left..<to.x : nil
    }

    /// 这一行的这个字符是否被选中
    private func isSelected(row r: Int, index i: Int, indices: (range: Range<Int>, eol: Bool)?) -> Bool {
        if let indices { return indices.range.contains(i) }
        if let box = boxSelection, r >= box.top && r <= box.bottom {
            let x = row(r).xs[min(i, row(r).xs.count - 1)]
            return x >= box.left && x < box.right
        }
        return false
    }

    // MARK: - 绘制

    /// 画了几次（性能测量 PerfBench：输入之后这一帧真的画了没有）
    static var drawPasses = 0
    /// 画了几行的合计（性能测量 PerfBench：慢的一帧是不是整屏重画）
    static var drawnRowsForPerf = 0

    /// 单元测试用：这一次 draw 要画的几块（代替 getRectsBeingDrawn）
    var drawRectsOverride: [NSRect]?

    /// 这一次 draw 真正要画的几块（AppKit 把画的范围剪成这几块）。只有一块、块数太多时就是 dirtyRect
    private func rectsBeingDrawn(_ dirtyRect: NSRect) -> [NSRect] {
        if let drawRectsOverride { return drawRectsOverride }
        var rects: UnsafePointer<NSRect>?
        var count = 0
        getRectsBeingDrawn(&rects, count: &count)
        guard let rects, count > 1, count <= 32 else { return [dirtyRect] }
        return Array(UnsafeBufferPointer(start: rects, count: count))
    }

    // MARK: - 性能第 8 步：上下各一页预先排版

    /// 翻页、拖滚动条跳一页时整屏都是新的行，一半的时间花在排版（选字形、算间距）上。
    /// 画完以后，趁空闲把下一页和上一页的行先排好放进排版缓存（typesetCache）：真的翻过去时只剩下画。
    /// 缓存的键是带属性的文字本身，所以预先排的和画的时候排的完全一样（对不上时只是没用上，画面不会不同）。
    /// 只在看得见的范围变了（滚动了）以后做；每一轮事件处理只做几行，有输入时先处理输入
    static var typesetPrewarmEnabled = true
    private(set) static var typesetPrewarmedRows = 0
    /// 安排了还没有做完（或者还没有发现不用做了）的次数（测试用：等到 0 再看结果）
    private(set) static var typesetPrewarmPending = 0
    /// 这么短的时间里又跳得很远就算「连着跳」（测试里改）
    static var typesetPrewarmFarJumpInterval: CFTimeInterval = 0.1
    private var prewarmedTop = Int.min
    private var prewarmGeneration = 0
    private var prewarmX: (min: CGFloat, max: CGFloat) = (0, 0)
    private var prewarmLastFarJump: CFTimeInterval = 0
    /// 性能第 11 步：上一次画的时候的内容（changeCount）、已经排好的行（内容・横向的范围没变的期间有效）
    private var prewarmDrawnChangeCount: UInt = .max
    private var prewarmDoneRows = IndexSet()
    private var prewarmDoneX: (min: CGFloat, max: CGFloat) = (0, 0)
    private var prewarmDoneEpoch = 0

    private func schedulePrewarmTypeset(_ dirtyRect: NSRect) {
        guard Self.typesetPrewarmEnabled, Self.typesetCacheEnabled, !isMiniMapRenderer, window != nil, lineHeight > 0 else { return }
        let visible = visibleRect
        // 整屏重画时的横向范围（预先排的行用同一个范围，键才相同）
        if dirtyRect.minY <= visible.minY && dirtyRect.maxY >= visible.maxY { prewarmX = (dirtyRect.minX, dirtyRect.maxX) }
        let top = topVisibleRow
        // 性能第 11 步：内容变了（打字・撤销等）以后的这一次画：以前排好的行不算数
        let edited = cachedChangeCount != prewarmDrawnChangeCount
        prewarmDrawnChangeCount = cachedChangeCount
        if edited || prewarmDoneX != prewarmX || prewarmDoneEpoch != Self.typesetCacheEpoch || prewarmDoneRows.count > 20_000 {
            prewarmDoneRows.removeAll()
            prewarmDoneX = prewarmX
            prewarmDoneEpoch = Self.typesetCacheEpoch
        }
        guard top != prewarmedTop, prewarmX.max > prewarmX.min else { return }
        let previousTop = prewarmedTop
        prewarmedTop = top
        prewarmGeneration &+= 1
        let generation = prewarmGeneration
        let page = max(1, Int(ceil(visible.height / lineHeight)) + 1)
        // 性能第 11 步：预先排是为翻页・滚动准备的。编辑带来的滚动（回车到了最下面一行、撤销跳到别处等）不做：
        // 每次编辑都把上下两页重新过一遍，打字・撤销的时候白占主线程（回车 +2 ms、大的撤销 +7 ms）。
        // 之后真的滚动了（内容没有再变）才做
        if edited, previousTop != Int.min { return }
        // 看得见的行刚画过（已经在缓存里）
        prewarmDoneRows.insert(integersIn: top..<top + page)
        // 连着跳得很远（拖着滚动条快速移动）：下一次去哪儿不知道，预先排的用不上，还和下一帧抢时间。不做
        if previousTop != Int.min, abs(top - previousTop) > page {
            let now = CACurrentMediaTime()
            defer { prewarmLastFarJump = now }
            if now - prewarmLastFarJump < Self.typesetPrewarmFarJumpInterval { return }
        }
        let lineCount = displayLineCount
        // 下一页（从近到远），然后上一页
        var rows: [Int] = []
        let below = top + page
        // （性能第 11 步：内容没变的期间排过的行不再排。滚轮一次动 3 行时只排新进来的 3 行，不是每次两页）
        rows.append(contentsOf: (below..<below + page).filter { $0 < lineCount && !prewarmDoneRows.contains($0) })
        rows.append(contentsOf: stride(from: top - 1, to: top - 1 - page, by: -1).filter { $0 >= 0 && !prewarmDoneRows.contains($0) })
        guard !rows.isEmpty else { return }
        let changeCount = cachedChangeCount
        // 稍后再开始：不挤在刚画完的这一帧送去显示之前
        Self.typesetPrewarmPending += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(20)) { [weak self] in
            guard let self else {
                Self.typesetPrewarmPending -= 1
                return
            }
            self.prewarmTypeset(rows[...], generation: generation, changeCount: changeCount)
        }
    }

    private func prewarmTypeset(_ rows: ArraySlice<Int>, generation: Int, changeCount: UInt) {
        // 又滚动了・内容变了・窗口关了：不做了（新的一次会重新安排）
        guard generation == prewarmGeneration, changeCount == cachedChangeCount, changeCount == document.changeCount,
              window != nil, !rows.isEmpty else {
            Self.typesetPrewarmPending -= 1
            return
        }
        let lineCount = displayLineCount
        document.beginColoring()
        for r in rows.prefix(6) where r < lineCount {
            prewarmDoneRows.insert(r)
            let current = row(r)
            Self.typesetPrewarmedRows &+= 1
            // 行号（drawLineNumber 相同的文字・字体・颜色）
            if settings.showLineNumbers, current.isLayoutLine {
                let (info, _) = lineNumberColor(line: current.start.line)
                let number = lineNumberText(current, row: r).text
                Self.prewarmMarkString(number, font: info.bold ? boldFont : font, color: Self.nsColor(info.text))
            }
            let visible = visibleIndices(row: r, minX: prewarmX.min, maxX: prewarmX.max)
            guard !visible.isEmpty else { continue }
            _ = Self.typesetLine(attributedText(current, row: r, visible: visible, marks: charColors(row: r)))
        }
        let rest = rows.dropFirst(6)
        guard !rest.isEmpty else {
            Self.typesetPrewarmPending -= 1
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                Self.typesetPrewarmPending -= 1
                return
            }
            self.prewarmTypeset(rest, generation: generation, changeCount: changeCount)
        }
    }

    /// 拡大した（100 % でない）画面を描いている間だけ true（NSRect.fillPixels。PinchZoom.swift）
    static var isDrawingZoomed = false

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        Self.isDrawingZoomed = paneZoom != 1
        defer { Self.isDrawingZoomed = false }
        Self.drawPasses &+= 1
        document.beginColoring()
        HiddenTabImages.viewWasDrawn(in: window)
        // 整体是文字的背景色。没有行的地方（[EOF] 的下面）行号区域也是这个颜色（原版 DispLineNumber）
        Self.nsColor(textBack).setFill()
        dirtyRect.fillPixels()
        drawBackgroundImage(dirtyRect)	// 第 72 步（差異表 14）
        if !settings.showLineNumbers {
            // 不显示行号时左边 8 点的空白：行号的背景色（原版相同）
            fillGutter(backColor(color(.lineNumber), rowBack: textBack), NSRect(x: gutterLeft, y: dirtyRect.minY, width: gutterWidth, height: dirtyRect.height))
        }

        if bracketHighlightDirty {
            bracketHighlightDirty = false
            updateBracketHighlight()
        }
        // 上下各多画一行（只画进 dirtyRect 的部分）：比行高的字形（代わりのフォント的字、叠在一起的记号）伸到邻行的部分，
        // 只重画几行时也和整个重画时一样（性能第 2 步）
        let lineCount = displayLineCount
        let first = max(0, rowIndex(atY: dirtyRect.minY) - 1)
        let last = min(lineCount, Int((dirtyRect.maxY - topMargin) / lineHeight) + 2)
        if first < last {
            Self.drawnRowsForPerf &+= last - first
            // AppKit 一次让画几块时（变了的行 + 视图变宽后新增加的右边一条等），dirtyRect 是把它们包起来的大范围，
            // 真正画得进去的只有那几块：每一行只画碰到的那几块的横向范围，碰不到的行不画（性能第 3 步）
            let pieces = rectsBeingDrawn(dirtyRect)
            if gutterLeft <= 0 {
                drawRows(first..<last, pieces: pieces, context: context)
            } else {
                // 横にスクロールしている（B9）：本文は行番号の区域の右だけに描き、行番号は画面の左端に描く
                let strip = fixedStrip(dirtyRect)
                let text = NSRect(x: strip.maxX, y: dirtyRect.minY, width: max(0, dirtyRect.maxX - strip.maxX), height: dirtyRect.height)
                context.saveGState()
                context.clip(to: text)
                drawRows(first..<last, pieces: pieces.map { $0.intersection(text) }.filter { !$0.isEmpty }, part: .text, context: context)
                context.restoreGState()
                context.saveGState()
                context.clip(to: strip)
                context.translateBy(x: gutterLeft, y: 0)
                drawRows(first..<last, pieces: pieces.map { $0.intersection(strip) }.filter { !$0.isEmpty }, part: .gutter, context: context)
                context.restoreGState()
            }
        }
        recordDrawnRows(dirtyRect, lineCount: lineCount)
        LaunchTrace.mark("first_draw")
        schedulePrewarmTypeset(dirtyRect)

        // 第 70 步（差異表 36〜38）：[EOF] より下の行の背景、ノート線・指定桁縦線・折り返し桁縦線（原版は画面の下まで 1 行ずつ描く）
        fillRowsBelowText(dirtyRect)
        // 第 8 次全面测试（D34）：今見えている右端までではなく、描くところまで（macOS は見えていない右側も先に描いておくことがある）
        drawGuideLines(dirtyRect, areaRight: dirtyRect.maxX)

        // カーソル位置縦線（原版 CEditView::CaretUnderLineON。默认不显示）：キャレットの左（−1）。
        // 第 70 步（差異表 39）：行番号との隙間がないので、0 桁目のキャレットでは引かない（原版 IsDrawCursorVLinePos）
        let columnLine = color(.cursorColumnLine)
        let columnLineX = caretRect.minX - 1
        if columnLine.display && !hasMarkedText() && Self.drawsCursorColumnLine(x: columnLineX, areaLeft: textAreaLeft) {
            Self.nsColor(columnLine.text).setFill()
            NSRect(x: columnLineX, y: dirtyRect.minY, width: 1, height: dirtyRect.height).fillPixels()
            if columnLine.bold && Self.drawsCursorColumnLine(x: columnLineX - 1, areaLeft: textAreaLeft) {
                NSRect(x: columnLineX - 1, y: dirtyRect.minY, width: 1, height: dirtyRect.height).fillPixels()
            }
        }

        // 行番号の下に潜っているキャレットは描かない（原版 ShowEditCaret：テキストの範囲の外なら隠す）
        if window?.firstResponder === self && caretBlinkOn && (gutterLeft <= 0 || caretDrawRect.minX >= textAreaLeft - 1) {
            // 上書きモードの光标盖住一个字：半透明，下面的字也看得见（原版的光标是反转显示）
            let color = Self.nsColor(caretDrawColor)
            // 第 72 步（差異表 16）：MS-DOS 風のカーソル形状
            (overwriteCaretWidth == nil && !isDosCaret ? color : color.withAlphaComponent(0.5)).setFill()
            let rect = caretDrawRect
            rect.fillPixels()
            if recordsDrawnRows { drawnCaretRect = rect }
        }
        drawTextDropIndicator()	// 第 72 步（差異表 22）
    }

    /// 横にスクロールしているときの行番号の区域（隙間も）。拡大しているときは画面の点に揃える（端の点が 2 回薄く塗られないように）
    private func fixedStrip(_ rect: NSRect) -> NSRect {
        let strip = NSRect(x: gutterLeft, y: rect.minY, width: textOriginX, height: rect.height)
        return paneZoom == 1 || window == nil ? strip : backingAlignedRect(strip, options: [.alignMinXNearest, .alignMaxXNearest, .alignMinYOutward, .alignMaxYOutward])
    }

    /// 1 行のどこを描くか（B9：横にスクロールしているときは、本文と行番号を別々に描く）
    private enum RowPart { case all, text, gutter }

    /// 行を描く。pieces：描き直す範囲（性能第 3 步：各行は自分にかかる範囲の横幅だけ描く。かからない行は描かない）
    private func drawRows(_ rows: Range<Int>, pieces: [NSRect], part: RowPart = .all, context: CGContext) {
        guard let whole = pieces.first else { return }
        for r in rows {
            if pieces.count <= 1 {
                drawRow(r, context: context, minX: whole.minX, maxX: whole.maxX, part: part)
                continue
            }
            // 伸到上下邻行的字形：上下各多算一行
            let top = lineTop(r) - lineHeight, bottom = lineTop(r) + lineHeight * 2
            var minX = CGFloat.greatestFiniteMagnitude, maxX = -CGFloat.greatestFiniteMagnitude
            for piece in pieces where piece.maxY > top && piece.minY < bottom {
                minX = min(minX, piece.minX)
                maxX = max(maxX, piece.maxX)
            }
            if minX < maxX { drawRow(r, context: context, minX: minX, maxX: maxX, part: part) }
        }
    }

    /// ブックマーク・DIFF など行の印が変わった：分割しているときはほかのペインも描き直す
    /// （原版 Views_Redraw。第 8 次全面测试 B14：前は作業中のペインだけだった）
    func redrawAllPanes() {
        needsDisplay = true
        paneController?.redrawAllPanes()
    }

    // MARK: - 只重画变了的行（性能第 2 步）
    //
    // 以前每按一键、每动一次光标都把看得见的行全部重画（约 13 ms，几乎就是一帧）。
    // 现在：draw 画完一整行时记下那一行「画出来的样子」的摘要（rowSignature：drawRow 用到的全部东西），
    // 打字・移动光标之后（contentDidChange(redrawAll: false)）把现在的摘要和记下的比，只让不一样的行重画。
    // 行以外的东西（光标、カーソル位置縦線、背景画像、行的位置・大小）变了时照旧整个重画。

    /// 关掉时和以前一样每次整个重画（单元测试用来对照）
    static var partialRedrawEnabled = true
    /// draw 是否记下画了的行。不是画到画面（cacheDisplay 等）时关掉
    var recordsDrawnRows = true
    /// 画在画面上的行的摘要（行 → 摘要）。上一次整个重画之后画过的行都记着，看不见的（滚动出去的）也记：
    /// AppKit 把画过的东西留着，滚动回来时不一定再画（性能第 3 步：以前只管 visibleRect 和 preparedContentRect 里的行，
    /// 横向滚动后回来时，留着的旧的光标・下划线露了出来）。
    /// 没有记的行：AppKit 那里也没有画好的东西（露出来时会画）
    private var drawnRowSignatures: [Int: Int] = [:]
    /// 画过、但下一次一定要重画的行：不算摘要的行（很长的排版行），和画的时候摘要已经和记下的不一样的行
    /// （样子变了、还没轮到 invalidateChangedRows 就先画了一部分：这一行别的部分还是旧的）
    private var drawnStaleRows: Set<Int> = []
    /// 画的时候行的位置・大小（变了就整个重画）
    private var drawnGeometry: [CGFloat] = []
    /// 画在画面上的光标的位置
    private var drawnCaretRect: NSRect?
    /// 上一次 contentDidChange(redrawAll: false) 让哪些行重画（nil：整个。单元测试・性能测量用）
    private(set) var lastRedrawnRows: [Int]?
    /// 同上，让重画的范围（nil：整个）
    private(set) var lastRedrawRects: [NSRect]?

    /// 整个重画的次数（needsDisplay = true。单元测试用）
    private(set) var fullInvalidationCount = 0
    override var needsDisplay: Bool {
        get { super.needsDisplay }
        set {
            if newValue {
                fullInvalidationCount &+= 1
                // 整个都要重画：以前画的都不算数了
                drawnRowSignatures.removeAll(keepingCapacity: true)
                drawnStaleRows.removeAll(keepingCapacity: true)
            }
            super.needsDisplay = newValue
        }
    }

    private var rowGeometry: [CGFloat] {
        [gutterWidth, textOriginX, lineHeight, charWidth, topMargin, paneZoom]	// ピンチで倍率が変わっても描き直す
    }

    /// 重画的范围：拡大しているときは画面の点に合わせて外へ広げる（点の途中で切ると、端に前の絵が薄く残る）
    private func pixelAligned(_ rect: NSRect) -> NSRect {
        paneZoom == 1 ? rect : backingAlignedRect(rect, options: .alignAllEdgesOutward)
    }

    /// ピンチの途中の大きさの調整。「右端で折り返す」は指を離してから折り返し直すので、それまでは始めの幅より狭くしない
    /// （狭くすると横にスクロールできず、指の下の文字が動く）。keepsContent：拡大中は描いてある絵をそのまま使う
    func resizeForPinch(keepsContent: Bool) {
        keepsContentOnResize = keepsContent
        fitFrameToContent()
        keepsContentOnResize = false
    }
    /// ピンチを始めたときの幅（ピンチの途中でないとき 0）
    var pinchStartWidth: CGFloat = 0

    /// contentDidChange(redrawAll: false) が大きさを直している間だけ true：大きさが変わっても整个重画にしない（性能第 3 步）
    private var keepsContentOnResize = false

    /// 大きさが変わったら整个重画（AppKit は layerContentsRedrawPolicy = .onSetNeedsDisplay なので自分では重画しない）。
    /// 打字・移动光标で文書の幅・高さが変わったとき（最も宽的行が伸びる、回车で 1 行増える）だけは、
    /// invalidateChangedRows が変わった行と新しく増えた部分だけを重画する
    override func setFrameSize(_ newSize: NSSize) {
        let old = frame.size
        super.setFrameSize(newSize)
        guard frame.size != old else { return }
        if !keepsContentOnResize { needsDisplay = true }
        refreshPointerSoon()	// 行が増えた・減った：マウスの下の内容が変わったかもしれない
    }

    /// 比这个长的排版行、比 rowSignatureMaxLineLength 长的逻辑行的排版行不算摘要，每次都重画
    /// （一行 200 万字时，算整行的摘要・整个逻辑行的颜色比画看得见的部分慢得多）
    static let rowSignatureMaxLength = 4096
    static let rowSignatureMaxLineLength = 65536

    /// 一行画出来的样子的摘要：drawRow（和 fillRowsBelowText）用到的东西全部算进去。两次的摘要相同，画出来就相同。
    /// nil：不算摘要的行（很长的排版行），每次都重画
    func rowSignature(_ r: Int, lineCount: Int) -> Int? {
        var h = Hasher()
        h.combine(rowBackColor(r))
        guard r < lineCount else { return h.finalize() }	// 文档的行的下面：只有行的背景色
        let current = row(r)
        if current.text.length > Self.rowSignatureMaxLength { return nil }
        if current.isLayoutLine && lineLength(current.start.line) > Self.rowSignatureMaxLineLength { return nil }
        h.combine(current.isLayoutLine)
        h.combine(current.start.line)
        h.combine(current.start.column)
        h.combine(current.eol.rawValue)
        h.combine(isWrapped(r))
        let length = current.text.length
        h.combine(length)
        if length > 0 {
            var buffer = [unichar](repeating: 0, count: length)
            current.text.getCharacters(&buffer, range: NSRange(location: 0, length: length))
            buffer.withUnsafeBytes { h.combine(bytes: $0) }
        }
        current.xs.withUnsafeBytes { h.combine(bytes: $0) }
        // 颜色（色分け・検索文字列・対括弧）
        let marks = charColors(row: r)
        h.combine(marks.count)
        for mark in marks {
            if let mark {
                h.combine(mark.text)
                h.combine(mark.back)
                h.combine((mark.display ? 1 : 0) | (mark.bold ? 2 : 0) | (mark.underline ? 4 : 0) | 8)
            } else {
                h.combine(0)
            }
        }
        // 选择范围
        if let indices = selectedIndices(row: r) {
            h.combine(indices.range.lowerBound)
            h.combine(indices.range.upperBound)
            h.combine(indices.eol)
        } else {
            h.combine(-1)
        }
        if let box = boxSelection, r >= box.top && r <= box.bottom {
            h.combine(box.left)
            h.combine(box.right)
        }
        if let empty = selectedEmptyArea(row: r) { h.combine(empty) }
        // 行号
        if current.isLayoutLine {
            let (info, markBar) = lineNumberColor(line: current.start.line)
            h.combine(info.text)
            h.combine(info.back)
            h.combine((info.display ? 1 : 0) | (info.bold ? 2 : 0) | (info.underline ? 4 : 0) | (markBar ? 8 : 0))
            h.combine(document.diffMark(current.start.line))
        }
        // 光标所在的行：カーソル行アンダーライン、未确定文字
        let c = caretRowAndIndex
        if r == c.row {
            h.combine(isSelectingAnything)
            if hasMarkedText() {
                h.combine(c.index)
                h.combine(markedText.string)
                h.combine(markedWidth)
                h.combine(markedSelection.location)
                h.combine(markedSelection.length)
                for segment in markedSegments() {
                    h.combine(segment.location)
                    h.combine(segment.length)
                }
            }
        }
        return h.finalize()
    }

    /// draw 的最后：记下这次画了的行（只画了一部分的行也记）
    private func recordDrawnRows(_ dirtyRect: NSRect, lineCount: Int) {
        guard recordsDrawnRows, !isMiniMapRenderer, lineHeight > 0, dirtyRect.minY.isFinite, dirtyRect.height.isFinite else { return }
        let geometry = rowGeometry
        if geometry != drawnGeometry {
            drawnGeometry = geometry
            drawnRowSignatures.removeAll()
            drawnStaleRows.removeAll()
        }
        let first = max(0, Int(floor((dirtyRect.minY - topMargin) / lineHeight)))
        let last = Int(ceil((dirtyRect.maxY - topMargin) / lineHeight))
        guard first < last, last - first <= 4096 else {
            // 记不下：下一次整个重画
            drawnOverflow = true
            return
        }
        for r in first..<last where !drawnStaleRows.contains(r) {
            guard let signature = rowSignature(r, lineCount: lineCount) else {
                drawnRowSignatures[r] = nil
                drawnStaleRows.insert(r)
                continue
            }
            if let recorded = drawnRowSignatures[r] {
                if recorded != signature {
                    drawnRowSignatures[r] = nil
                    drawnStaleRows.insert(r)
                }
            } else {
                drawnRowSignatures[r] = signature
            }
        }
    }

    /// 看得见的范围上下各这么多行以内的行还比摘要，更远的忘掉（invalidateChangedRows）
    static let awayMargin = 16

    /// recordDrawnRows 记不下（一次画的行太多）：下一次整个重画
    private var drawnOverflow = false

    /// 打字・移动光标之后：只让画出来会不一样的行重画
    private func invalidateChangedRows(oldSize: NSSize) {
        lastRedrawnRows = nil
        lastRedrawRects = nil
        let visible = visibleRect
        guard Self.partialRedrawEnabled, window != nil, !isMiniMapRenderer, lineHeight > 0, !drawnOverflow,
              visible.minY.isFinite, visible.height.isFinite, visible.height > 0,
              rowGeometry == drawnGeometry,
              !color(.cursorColumnLine).display,	// カーソル位置縦線は全部の行にかかる
              textDropPosition == nil,
              Self.backgroundImage(settings.backgroundImagePath) == nil else {
            drawnOverflow = false
            needsDisplay = true
            return
        }
        if bracketHighlightDirty {
            bracketHighlightDirty = false
            updateBracketHighlight()
        }
        // 看得见的行和它上下各 awayMargin 行：比摘要。
        // 更远的还记着的行（滚动出去的）：不比（算摘要要排版，行多了比重画还慢），直接让它重画并忘掉。
        // 它们现在看不见，滚动回来时才画。离看得见的范围有一段距离，所以让它重画不会连累看得见的行
        // （AppKit 把要重画的几块包成一个大范围来画：紧挨着画面上边的行和画面下边变了的行一起重画，就成了整个画面）
        let visibleFirst = Int(floor((visible.minY - topMargin) / lineHeight))
        let visibleLast = Int(ceil((visible.maxY - topMargin) / lineHeight))
        let first = visibleFirst - Self.awayMargin, last = visibleLast + Self.awayMargin
        let recorded = drawnRowSignatures.count + drawnStaleRows.count
        guard visibleFirst < visibleLast, visibleLast - visibleFirst <= 1024, recorded <= 8192 else {
            needsDisplay = true
            return
        }
        let lineCount = displayLineCount
        document.beginColoring()
        var changed = Array(drawnStaleRows)
        var away: [Int] = []
        for (r, signature) in drawnRowSignatures {
            if r < first || r >= last {
                away.append(r)
            } else if rowSignature(r, lineCount: lineCount) != signature {
                changed.append(r)
            }
        }
        changed.sort()
        guard changed.count * 2 <= visibleLast - visibleFirst else {
            needsDisplay = true
            return
        }
        // 光标：以前画着的行和现在的行也整行重画（性能第 3 步）。
        // 只重画光标那一小块的话，紧挨着光标的字的边缘（抗锯齿的那一列点）被重画范围的边切到，
        // Core Graphics 画出来的浓度和整行一起画时差一点（单元测试里差到 15/255），和整个重画时不完全一样
        var redrawRows = Set(changed)
        redrawRows.formUnion(away)
        var caretRects: [NSRect] = []	// 行的范围以外的光标（不该有；有的话照以前只重画那一块）
        for rect in [drawnCaretRect, caretRect.union(caretDrawRect)] {
            guard let rect else { continue }
            guard rect.minY.isFinite, rect.maxY.isFinite, rect.height <= lineHeight * 4 else {
                caretRects.append(rect.insetBy(dx: -1, dy: -1))
                continue
            }
            let from = Int(floor((rect.minY - topMargin) / lineHeight)), to = Int(floor((rect.maxY - 1 - topMargin) / lineHeight))
            for r in from...max(from, to) { redrawRows.insert(r) }
        }
        let rows = redrawRows.sorted()
        // 要重画的行和它上下的行（伸到邻行的字形）。横向是整个视图的宽度：看不见的部分 AppKit 也可能留着以前画的
        let width = bounds.width
        var rects: [NSRect] = []
        var i = 0
        while i < rows.count {
            var j = i
            while j + 1 < rows.count && rows[j + 1] <= rows[j] + 3 { j += 1 }
            let top = lineTop(rows[i] - 1), bottom = lineTop(rows[j] + 2)
            rects.append(NSRect(x: 0, y: top, width: width, height: bottom - top))
            // 这些行（和上下的行）AppKit 那里没有画好的东西了：画的时候再记
            for r in (rows[i] - 1)...(rows[j] + 1) {
                drawnRowSignatures[r] = nil
                drawnStaleRows.remove(r)
            }
            i = j + 1
        }
        // 大きさが変わった（性能第 3 步）：新しく増えた部分（右・下）はまだ何も画いていない。
        // 行の位置は上・左から決まるので、すでに画いてある部分は大きさが変わっても同じ（変わった行は上で入れた）
        let size = frame.size
        if size.width > oldSize.width {
            rects.append(NSRect(x: oldSize.width, y: 0, width: size.width - oldSize.width, height: size.height))
        }
        if size.height > oldSize.height {
            rects.append(NSRect(x: 0, y: oldSize.height, width: size.width, height: size.height - oldSize.height))
        }
        rects.append(contentsOf: caretRects)
        for rect in rects { setNeedsDisplay(pixelAligned(rect)) }
        lastRedrawnRows = changed
        lastRedrawRects = rects
    }

    /// 第 60 步：ミニマップの絵（MiniMap.swift が縮小した座標系で呼ぶ）。rect はこのビューの座標。
    /// 普通の描画と同じ行の描き方で、キャレット・行番号・対括弧・カーソル位置縦線は描かない（原版 m_bMiniMap の CEditView）
    func drawMiniMap(_ rect: NSRect, context: CGContext) {
        Self.nsColor(textBack).setFill()
        rect.fillPixels()
        let number = color(.lineNumber)
        Self.nsColor(backColor(number, rowBack: textBack)).setFill()
        NSRect(x: 0, y: rect.minY, width: gutterWidth, height: rect.height).fillPixels()
        guard lineHeight > 0 else { return }
        defer { finishMiniMap(rect) }
        let first = rowIndex(atY: rect.minY)
        let last = min(displayLineCount, Int((rect.maxY - topMargin) / lineHeight) + 1)
        guard first < last else { return }
        // 上下各多画一行（伸到邻行的字形。画的范围以外的被剪掉：只重画一部分的行时和整个重画时相同。性能第 6 步）
        for r in max(0, first - 1)..<min(displayLineCount, last + 1) {
            drawRow(r, context: context, minX: rect.minX, maxX: rect.maxX)
        }
    }

    /// 第 70 步：ミニマップの [EOF] より下（差異表 40：表示範囲の色は画面の高さ分。原版はミニマップも下まで 1 行ずつ描く）と指定桁縦線
    private func finishMiniMap(_ rect: NSRect) {
        fillRowsBelowText(rect)
        drawGuideLines(rect, areaRight: rect.maxX)
    }

    /// 文書の行がない所（[EOF] の行の次から）の行の背景：奇数行の背景色・ミニマップの表示範囲の色（原版 DispEmptyLine の行背景）
    private func fillRowsBelowText(_ rect: NSRect) {
        guard lineHeight > 0, rect.minY.isFinite, rect.maxY.isFinite else { return }
        let from = max(displayLineCount, rowIndex(atY: rect.minY))
        let to = Int(ceil((rect.maxY - topMargin) / lineHeight))
        guard from < to else { return }
        for r in from..<to {
            let back = rowBackColor(r)
            guard back != textBack else { continue }
            Self.nsColor(back).setFill()
            // 行番号の所も同じ色（原版 DispLineNumber：行がないときは行の背景色で塗る）。ミニマップは本文だけ
            let left = isMiniMapRenderer ? textOriginX : rect.minX
            NSRect(x: left, y: lineTop(r), width: max(0, rect.maxX - left), height: lineHeight).fillPixels()
        }
    }

    /// 指定桁縦線を引く桁（1 から数える。原版 CTextDrawer::DispVerticalLines）。
    /// 負の値は「−開始桁, 終了桁, 間隔」の繰り返し。折り返し桁より右は引かない
    static func verticalLineColumns(_ values: [Int], wrapColumns: Int, limit: Int = 10240) -> [Int] {
        var result: [Int] = []
        var k = 0
        while k < values.count {
            var column = values[k], end = values[k], step = 1
            if column < 0 {
                column = -column
                end = k + 1 < values.count ? values[k + 1] : 0
                step = k + 2 < values.count ? values[k + 2] : 0
                k += 2
            }
            k += 1
            guard end >= column && step > 0 else { continue }
            while column <= end && column <= wrapColumns && column <= limit {
                result.append(column)
                column += step
            }
        }
        return result
    }

    /// カーソル位置縦線を引くか（原版 IsDrawCursorVLinePos。Mac 版は行番号の右の隙間 nLineNumRightSpace が 0）
    static func drawsCursorColumnLine(x: CGFloat, areaLeft: CGFloat) -> Bool {
        x >= areaLeft - 2 && x > areaLeft
    }

    /// 折り返し桁（ルーラーと同じ。折り返さないときは最大の桁）
    var layoutWrapColumns: Int {
        settings.wrapMethod == .none ? 10240 : max(1, settings.wrapColumns)
    }

    /// ノート線・指定桁縦線・折り返し桁縦線（原版 CEditView::DrawLogicLine の後半。ミニマップは指定桁縦線だけ）
    private func drawGuideLines(_ rect: NSRect, areaRight: CGFloat) {
        guard lineHeight > 0, rect.minY.isFinite, rect.maxY.isFinite, charWidth > 0 else { return }
        let right = min(rect.maxX, areaRight)
        // ノート線（原版 DispNoteLine）：各行の上端 + オフセット − 1 に横線。文書の行がない所・行番号の背景が透過のときは左端から
        let note = color(.noteLine)
        if note.display && !isMiniMapRenderer {
            Self.nsColor(note.text).setFill()
            let h = Int(lineHeight.rounded())
            let offset = CGFloat(((settings.noteLineOffset - 1) % max(1, h) + max(1, h)) % max(1, h))
            let numberTrans = !settings.showLineNumbers || color(.lineNumber).back == textBack
            let first = max(0, rowIndex(atY: rect.minY) - 1)
            let last = Int(ceil((rect.maxY - topMargin) / lineHeight))
            if first <= last {
                for r in first...last {
                    let y = lineTop(r) + offset
                    guard y + 1 > rect.minY && y < rect.maxY else { continue }
                    let left = numberTrans || r >= document.layoutLineCount ? 0 : textAreaLeft
                    NSRect(x: max(rect.minX, left), y: y, width: max(0, right - max(rect.minX, left)), height: 1).fillPixels()
                }
            }
        }
        // 指定桁縦線（原版 DispVerticalLines）：桁の左 + nVertLineOffset。太字は左にもう 1 本、下線は点線
        let vertical = color(.verticalLine)
        if vertical.display && !settings.verticalLines.isEmpty {
            let wrapRight = min(right, textOriginX + CGFloat(layoutWrapColumns) * charWidth)
            let offset = CGFloat(settings.verticalLineOffset)
            Self.nsColor(vertical.text).setFill()
            let lastColumn = Int(ceil((right - textOriginX) / charWidth)) + 1
            for column in Self.verticalLineColumns(settings.verticalLines.map { $0.intValue }, wrapColumns: layoutWrapColumns, limit: lastColumn) {
                let x = textOriginX + CGFloat(column - 1) * charWidth + offset
                for lineX in vertical.bold ? [x, x - 1] : [x] {
                    guard lineX >= textAreaLeft && lineX < wrapRight && lineX + 1 > rect.minX else { continue }
                    if vertical.underline {
                        var y = floor(rect.minY / 2) * 2
                        while y < rect.maxY {
                            NSRect(x: lineX, y: y, width: 1, height: 1).fillPixels()
                            y += 2
                        }
                    } else {
                        NSRect(x: lineX, y: rect.minY, width: 1, height: rect.height).fillPixels()
                    }
                }
            }
        }
        // 折り返し桁縦線（原版 DispWrapLine）：「折り返し記号」の色で折り返し桁に
        let wrap = color(.wrapMark)
        if wrap.display && !isMiniMapRenderer {
            let x = textOriginX + CGFloat(layoutWrapColumns) * charWidth
            if textAreaLeft < x && x < areaRight && x + 1 > rect.minX && x < rect.maxX {
                Self.nsColor(wrap.text).setFill()
                NSRect(x: x, y: rect.minY, width: 1, height: rect.height).fillPixels()
            }
        }
    }

    /// 光标的颜色：输入法打开时用「IMEキャレット」的颜色（原版 CCaret::ShowEditCaret）
    var caretColor: UInt32 {
        // 原版 CCaret::ShowEditCaret：IME が開いていて、かつ「IMEキャレット」の色を表示する設定のとき
        isInputMethodOn && color(.caretIme).display ? color(.caretIme).text : color(.caret).text
    }

    /// 光标是不是在 [EOF] 的记号上（文档最后一行的末尾，显示 EOF 时）
    var isCaretOnEofMark: Bool {
        guard settings.showEof, !hasMarkedText() else { return false }
        let c = caretRowAndIndex
        let current = row(c.row)
        guard current.eol == .none, !isWrapped(c.row), c.index == current.text.length else { return false }
        // 行末より右に置いたキャレット（caretLayoutOverride）は記号の幅の中にあるときだけ
        let rect = caretRect, endX = displayX(row: c.row, index: current.text.length)
        return rect.minY == lineTop(c.row) && rect.minX >= endX && rect.minX < endX + CGFloat("[EOF]".count) * charWidth
    }

    /// 画光标用的颜色。原版的光标是和画面 XOR（CCaret::CreateEditCaret：光标色 XOR 本文的背景色 的位图），
    /// 本文的背景色上是光标色，别的背景色上变成别的颜色。Mac 版以前一律用光标色，空文档里黑色的光标落在 [EOF] 的黑色背景上看不见
    /// （全面重测第 2 次）。光标下面的背景色（カーソル行背景・奇数行背景・[EOF] 的背景）不是本文的背景色时，照 XOR 算
    var caretDrawColor: UInt32 {
        let rowBack = rowBackColor(caretRowAndIndex.row)
        guard isCaretOnEofMark else { return Self.xorCaretColor(caret: caretColor, textBack: textBack, under: rowBack) }
        let eof = color(.eof)
        return Self.eofCaretColor(caret: caretColor, textBack: textBack, rowBack: rowBack,
                                  eofBack: backColor(eof, rowBack: rowBack), eofText: eof.text, overwrite: !document.insertMode)
    }

    /// [EOF] の左端の光标の色。左隣が行の背景色、下が [EOF] の背景色。XOR の色が行の背景色に近いと（既定の配色：黒い光标 →
    /// 本文の背景色そのもの）黒い枠が 2 点狭くなっただけに見えて、光标がないのと同じ（shin 2026-12-14）。
    /// そのときは [EOF] の文字色にする。それも行の背景・[EOF] の背景に近い配色なら、行の背景を反転した色。
    /// 上書きモードの光标は 1 文字ぶんの幅で [EOF] の背景の上に見えるので XOR のまま（文字色にすると「[」が隠れる）
    static func eofCaretColor(caret: UInt32, textBack: UInt32, rowBack: UInt32, eofBack: UInt32, eofText: UInt32, overwrite: Bool) -> UInt32 {
        let xor = xorCaretColor(caret: caret, textBack: textBack, under: eofBack)
        if overwrite || !colorsAreClose(xor, rowBack) { return xor }
        if !colorsAreClose(eofText, rowBack) && !colorsAreClose(eofText, eofBack) { return eofText }
        return ~rowBack & 0xFFFFFF
    }

    /// 2 つの色（0xRRGGBB）が見分けにくいほど近いか（各成分の差の合計）
    static func colorsAreClose(_ a: UInt32, _ b: UInt32) -> Bool {
        var sum = 0
        for shift in [16, 8, 0] { sum += abs(Int((a >> UInt32(shift)) & 0xFF) - Int((b >> UInt32(shift)) & 0xFF)) }
        return sum < 96
    }

    static func xorCaretColor(caret: UInt32, textBack: UInt32, under: UInt32) -> UInt32 {
        (caret ^ textBack ^ under) & 0xFFFFFF
    }

    /// 输入法是否打开（日文、中文等的输入方式，罗马字输入的「英字」不算）
    var isInputMethodOn: Bool {
        guard let source = inputContext?.selectedKeyboardInputSource else { return false }
        return source.contains(".inputmethod.") && !source.hasSuffix(".Roman")
    }

    /// 这一行里横向范围 [minX, maxX]（视图坐标）涉及的字符下标（第 36 步：很长的排版行只画看得见的部分）。
    /// 两边多留几个字（组合字符、补充平面字符不从中间切开），画到外面的部分被裁掉
    func visibleIndices(row r: Int, minX: CGFloat, maxX: CGFloat) -> Range<Int> {
        let current = row(r)
        let length = current.text.length
        guard length > 0 else { return 0..<0 }
        let xs = current.xs
        // 未确定文字让开的宽度也算进去
        let left = minX - textOriginX - (hasMarkedText() ? markedWidth : 0)
        let right = maxX - textOriginX
        // xs 是递增的：第一个右端（xs[i + 1]）到 left 的字、第一个左端超过 right 的字
        func firstIndex(_ predicate: (CGFloat) -> Bool) -> Int {
            var lo = 0, hi = length
            while lo < hi {
                let mid = (lo + hi) / 2
                if predicate(xs[min(mid + 1, xs.count - 1)]) { hi = mid } else { lo = mid + 1 }
            }
            return lo
        }
        let margin = 8
        let from = max(0, firstIndex { $0 >= left } - margin)
        var lo = 0, hi = length
        while lo < hi {
            let mid = (lo + hi) / 2
            if xs[min(mid, xs.count - 1)] > right { hi = mid } else { lo = mid + 1 }
        }
        let to = min(length, lo + margin)
        return from < to ? from..<to : from..<from
    }

    /// part が .gutter のときは、座標を行番号の区域の左端に移してから呼ぶ（行番号は x = 0 から描く）
    private func drawRow(_ r: Int, context: CGContext, minX: CGFloat = -.greatestFiniteMagnitude, maxX: CGFloat = .greatestFiniteMagnitude,
                         part: RowPart = .all) {
        let current = row(r)
        let top = lineTop(r)
        let baseline = top + ascent
        let rowBack = rowBackColor(r)
        let textArea = NSRect(x: textOriginX, y: top, width: max(0, bounds.width - textOriginX), height: lineHeight)
        if part != .gutter && rowBack != textBack {
            Self.nsColor(rowBack).setFill()
            textArea.fillPixels()
        }

        // 行号（原版 CTextDrawer::DispLineNumber）：按逻辑行数时，折り返した行不显示行号。EOF 的空行没有行号
        if part != .text {
            if current.isLayoutLine {
                drawLineNumber(current, row: r, top: top, rowBack: rowBack)
            } else if settings.showLineNumbers && rowBack != textBack {
                Self.nsColor(rowBack).setFill()
                NSRect(x: 0, y: top, width: gutterWidth, height: lineHeight).fillPixels()
            }
        }
        if part == .gutter { return }
        let visible = visibleIndices(row: r, minX: minX, maxX: maxX)

        // 语法颜色（第 33 步）和検索文字列（第 32 步）的背景。与文字的背景色相同时透過（原版 SetCurrentColor）
        let marks = charColors(row: r)
        for i in visible where i < marks.count {
            guard let info = marks[i] else { continue }
            let back = backColor(info, rowBack: rowBack)
            if back != rowBack {
                Self.nsColor(back).setFill()
                NSRect(x: displayX(row: r, index: i), y: top,
                       width: displayX(row: r, index: i + 1) - displayX(row: r, index: i), height: lineHeight).fillPixels()
            }
        }

        // 选择范围的背景
        let indices = selectedIndices(row: r)
        let select = color(.select)
        let selectBack = Self.nsColor(overlayBackColor(select, on: rowBack))
        if select.display {
            selectBack.setFill()
            if let indices, !indices.range.isEmpty {
                let x0 = displayX(row: r, index: indices.range.lowerBound)
                let x1 = displayX(row: r, index: indices.range.upperBound)
                NSRect(x: x0, y: top, width: x1 - x0, height: lineHeight).fillPixels()
            }
            if let box = boxSelection, r >= box.top && r <= box.bottom {
                // 矩形选择：没有文字的部分也涂（原版「テキストのない部分の矩形選択を作画」）
                NSRect(x: textOriginX + box.left, y: top, width: box.right - box.left, height: lineHeight).fillPixels()
            }
            if let empty = selectedEmptyArea(row: r) {
                NSRect(x: textOriginX + CGFloat(empty.lowerBound), y: top, width: CGFloat(empty.count), height: lineHeight).fillPixels()
            }
            // 選択範囲が検索文字列・色分けに重なる部分は、その背景色に重ねる（原版 GetBackColorByColorInfo2）
            for i in visible where i < marks.count {
                guard let info = marks[i], isSelected(row: r, index: i, indices: indices) else { continue }
                Self.nsColor(overlayBackColor(select, on: backColor(info, rowBack: rowBack))).setFill()
                NSRect(x: displayX(row: r, index: i), y: top,
                       width: displayX(row: r, index: i + 1) - displayX(row: r, index: i), height: lineHeight).fillPixels()
            }
        }

        // 記号で描く文字（TAB・空白・コントロールコード。第 8 次全面测试 C23・C24）。
        // 背景色は選択範囲より後に塗る（記号の側で指定した色が優先。原版 DrawImp_StyleSelect）
        var figures: [(index: Int, kind: EditorColorIndex, style: MarkStyle)] = []
        for i in visible {
            guard let kind = figure(for: current.text.character(at: i)) else { continue }
            let selected = select.display && isSelected(row: r, index: i, indices: indices)
            let style = markStyle(kind, around: i < marks.count ? marks[i] : nil, selected: selected, rowBack: rowBack)
            figures.append((i, kind, style))
            if color(kind).back != textBack {
                Self.nsColor(style.back).setFill()
                NSRect(x: displayX(row: r, index: i), y: top,
                       width: displayX(row: r, index: i + 1) - displayX(row: r, index: i), height: lineHeight).fillPixels()
            }
        }

        // 選択範囲の文字は「選択範囲」の太字・下線（C24。文字色と背景色が同じ＝混ぜて描くときは、下の色のほうの太字・下線。原版 CFigure_Text）
        var glyphMarks = marks
        if select.display && select.text != select.back {
            for i in visible where isSelected(row: r, index: i, indices: indices) {
                if glyphMarks.isEmpty { glyphMarks = [EditorColorSetting?](repeating: nil, count: current.text.length) }
                glyphMarks[i] = select
            }
        }
        drawGlyphs(current, row: r, visible: visible, baseline: baseline, rowBack: rowBack, indices: indices, marks: glyphMarks, context: context)

        // 空白、TAB 的记号
        for (i, kind, style) in figures {
            let x = displayX(row: r, index: i)
            let width = displayX(row: r, index: i + 1) - x
            drawFigure(kind, character: current.text.character(at: i), x: x, width: width, top: top, baseline: baseline, style: style)
            if style.underline { drawUnderline(x: x, width: width, baseline: baseline, rgb: style.text) }
        }

        // 行末：改行記号、折り返し記号、[EOF]（原版 CEditView::DrawLayoutLine）
        let endX = displayX(row: r, index: current.text.length)
        if current.eol != .none {
            let eolSelected = select.display && (indices?.eol ?? false)
            let style = eolStyle(selected: eolSelected, rowBack: rowBack)
            // 「表示」がオフなら幅は 2 点（原版 _DispEOL）
            let eolWidth = settings.showEol ? charWidth + 4 : 2
            if style.back != rowBack {
                Self.nsColor(style.back).setFill()
                NSRect(x: endX, y: top, width: eolWidth, height: lineHeight).fillPixels()
            }
            if settings.showEol {
                drawEol(current.eol, rect: NSRect(x: endX + 1, y: top, width: charWidth, height: charHeight),
                        color: Self.nsColor(style.text), bold: style.bold)
            }
            if let rgb = eolUnderline(style, selected: eolSelected) { drawUnderline(x: endX, width: eolWidth, baseline: baseline, rgb: rgb) }
        } else if isWrapped(r) {
            if settings.showWrapMark {
                drawMarkText("<", x: endX, top: top, info: color(.wrapMark), rowBack: rowBack)
            }
        } else if settings.showEof {
            drawMarkText("[EOF]", x: endX, top: top, info: color(.eof), rowBack: rowBack)
        }

        // カーソル行アンダーライン（原版 CCaretUnderLine）：选择中不画
        let underline = color(.caretLineUnderline)
        if underline.display && r == caretRowAndIndex.row && !isSelectingAnything && !isMiniMapRenderer {
            Self.nsColor(underline.text).setFill()
            NSRect(x: textOriginX, y: top + lineHeight - 1, width: textArea.width, height: 1).fillPixels()
        }

        // 未确定文字
        if hasMarkedText() && r == caretRowAndIndex.row {
            let x = textOriginX + current.xs[caretRowAndIndex.index]
            Self.nsColor(rowBack).setFill()
            NSRect(x: x, y: top, width: markedWidth, height: lineHeight).fillPixels()
            context.saveGState()
            context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)	// 视图是上下翻转的，Core Text 的文字要再翻回来
            let line = CTLineCreateWithAttributedString(NSAttributedString(
                string: markedText.string,
                attributes: Self.textAttributes(fontSet(language: Self.textLanguage(markedText.string)).regular, text: markedText.string).merging([.foregroundColor: Self.nsColor(color(.text).text)]) { $1 }))
            context.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(line, context)
            context.restoreGState()
            drawMarkedUnderlines(x: x, baseline: baseline)
        }
    }

    /// 这一行的每个字符的颜色（第 33 步）：検索文字列的颜色优先，其次是语法颜色，都不是时 nil（「テキスト」）。
    /// 原版 SColorStrategyInfo::DoChangeColor 的 eColorIndex2（选择以外的颜色：CColor_Found > 色分け）。
    /// 没有任何颜色时是空的数组
    func charColors(row r: Int) -> [EditorColorSetting?] {
        let current = row(r)
        guard current.isLayoutLine, current.text.length > 0 else { return [] }
        let search = searchMarkColors(row: r)
        let syntax = syntaxColors(row: r)
        var result: [EditorColorSetting?]
        if syntax.isEmpty {
            result = search
        } else if search.isEmpty {
            result = syntax
        } else {
            result = zip(search, syntax).map { $0 ?? $1 }
        }
        // 対括弧の強調表示（第 44 步）はいちばん上に描く（原版 DrawBracketPair は描画のあと）
        let brackets = bracketHighlightIndices(row: r)
        if !brackets.isEmpty {
            if result.isEmpty { result = [EditorColorSetting?](repeating: nil, count: current.text.length) }
            let info = color(.bracketPair)
            for i in brackets { result[i] = info }
        }
        return result
    }

    /// 这一行的每个字符的语法颜色（第 33 步，原版的色分け：注释、字符串、关键字、数字、URL 等）。
    /// 普通文字是 nil，整行都是普通文字时是空的数组
    func syntaxColors(row r: Int) -> [EditorColorSetting?] {
        let current = row(r)
        guard current.isLayoutLine, current.text.length > 0 else { return [] }
        let line = current.start.line
        let runs: [EditorSyntaxColorRun]
        let needEnd = current.start.column + current.text.length
        if let cached = syntaxCache[line], cached.upTo >= needEnd {
            runs = cached.runs
        } else {
            // 性能第 5 步：颜色从行首按顺序判断，超长的一行（200 万字）每次打字都算整行要 50 ms。
            // 只算到画面上这个逻辑行的最后一个排版行为止（算到的部分和算整行相同）。普通的行一次就算完整行
            // 已经算过一部分还不够（在这一行里往后滚动了）：这次算整行，以后滚动不用再算
            var scanned = 0
            let limit = syntaxCache[line] == nil ? syntaxScanLimit(row: r, line: line, needEnd: needEnd) : -1
            runs = document.syntaxColors(line: line, limit: limit, scannedTo: &scanned)
            syntaxCache[line] = (runs, scanned)
            noticeSlowRegexKeyword()
        }
        guard !runs.isEmpty else { return [] }
        var result = [EditorColorSetting?](repeating: nil, count: current.text.length)
        let rowStart = current.start.column
        for run in runs {
            let lo = max(0, run.from - rowStart)
            let hi = min(current.text.length, run.to - rowStart)
            let info = color(run.color)
            if lo < hi && info.display {
                for i in lo..<hi { result[i] = info }
            }
        }
        return result
    }

    /// 1.0.2（卡死测试）：時間がかかりすぎる正規表現キーワードは、色を付けるのをやめる（核心库）。やめたときに 1 回だけ知らせる。
    /// タイプ別設定を変えたら、また使ってみる
    private func noticeSlowRegexKeyword() {
        let slow = document.hasSlowRegexKeyword
        guard slow != slowRegexKeywordNoticed else { return }
        slowRegexKeywordNoticed = slow
        guard slow else { return }
        DispatchQueue.main.async { [weak self] in	// 今は描いている途中
            self?.sendStatusMessage(L10n.tr("時間がかかりすぎる正規表現キーワードがあるので、その色付けをやめました", comment: "正規表現キーワード（Mac 版）"))
        }
    }

    /// 行内不到这么多字的部分总是一次算完（普通的行都是整行）
    static let syntaxScanChunk = 65536

    /// 测试用：语法颜色的范围用这个值当作可见范围的下边（平时 nil：visibleRect。
    /// 窗口没有显示出来的机器上 visibleRect 可能是整个视图，测试自己定）
    var syntaxScanVisibleMaxY: CGFloat?

    /// 语法颜色要算到行内的哪里：画面上（可见范围里）这个逻辑行的最后一个排版行的末尾，至少 syntaxScanChunk
    private func syntaxScanLimit(row r: Int, line: Int, needEnd: Int) -> Int {
        var end = needEnd
        // ミニマップを描くための視図は画面に出ていない（visibleRect は意味がなく、とても大きい値にもなる：
        // Int にできずに落ちた。第 69 步の対照の F_SHOWMINIMAP）。必要なところまでにして、足りなくなったら行全体を数える
        let bottom = ((syntaxScanVisibleMaxY ?? visibleRect.maxY) / max(1, lineHeight)).rounded(.up)
        guard !isMiniMapRenderer, !bottom.isNaN else { return max(end, Self.syntaxScanChunk) }
        let lastVisible = Int(min(max(bottom, 0), Double(max(0, displayLineCount - 1))))
        var k = r + 1
        while k <= lastVisible {
            let next = row(k)
            guard next.isLayoutLine, next.start.line == line else { break }
            end = next.start.column + next.text.length
            k += 1
        }
        return max(end, Self.syntaxScanChunk)
    }

    /// 这一行的每个字符的検索文字列的颜色（不是查找文字的字符是 nil。第 32 步，原版 CColor_Found）。
    /// 检索标记关着、没有查找文字时是空的数组
    func searchMarkColors(row r: Int) -> [EditorColorSetting?] {
        let current = row(r)
        guard current.isLayoutLine, current.text.length > 0, searchState.markOn, !searchState.key.isEmpty else { return [] }
        let line = current.start.line
        let marks: [EditorSearchMark]
        if let cached = searchState.markCache[line] {
            marks = cached
        } else {
            marks = document.searchMarks(line: line, key: searchState.key, options: searchState.options)
            searchState.markCache[line] = marks
        }
        guard !marks.isEmpty else { return [] }
        var result = [EditorColorSetting?](repeating: nil, count: current.text.length)
        let rowStart = current.start.column
        for mark in marks {
            let lo = max(0, mark.from - rowStart)
            let hi = min(current.text.length, mark.to - rowStart)
            if lo < hi {
                let info = color(mark.color)
                for i in lo..<hi { result[i] = info }
            }
        }
        return result
    }

    /// 行号（原版 CTextDrawer::DispLineNumber）。改过的行用「行番号（変更行）」的颜色、粗体
    /// 第 44 步：ブックマーク（DIFF）の行は「ブックマーク」の色（Bookmark.swift の lineNumberColor）。
    /// 行番号を表示しないときも左の 8 点をその背景色で塗る（原版 DispLineNumber の「行番号エリアの背景描画」）
    /// 行番号の文字と、位置を決める桁数（原版 CTextDrawer::DispLineNumber の szLineNum・nLineNumCols）。
    /// 全面重测 4 の差 ③：行番号区切り 0=なし 1=縦線 2=任意。
    /// 任意の文字は、原版 v2.4.3 では画面に出ない：szLineNum の後ろに付けるが、ExtTextOut に渡す文字数 nLineCols は
    /// 付ける前の番号の桁数のまま（2010.08.17 Moca の「位置決定に行番号区切りは含めない」）。だから「任意」は縦線も文字もない。
    /// Mac 版も原版に合わせて描かない。改行単位のとき折り返し行は " "。行番号の幅は区切りで変わらない（原版も同じ）
    func lineNumberText(_ current: Row, row r: Int) -> (text: String, columns: Int) {
        let number: String
        if settings.lineNumberPerLogicalLine {
            number = current.start.column == 0 ? String(current.start.line + 1) : " "
        } else {
            number = String(r + 1)
        }
        return (number, number.count)
    }

    /// 行番号の所の背景。背景画像があって、本文の背景と同じ色なら塗らない（画像が見える。原版 DispLineNumber の bTrans）
    private func fillGutter(_ back: UInt32, _ rect: NSRect) {
        guard back != textBack || !hasBackgroundImage else { return }
        Self.nsColor(back).setFill()
        rect.fillPixels()
    }

    private func drawLineNumber(_ current: Row, row r: Int, top: CGFloat, rowBack: UInt32) {
        let (info, markBar) = lineNumberColor(line: current.start.line)
        let fg = Self.nsColor(info.text)
        fillGutter(backColor(info, rowBack: rowBack), NSRect(x: 0, y: top, width: gutterWidth, height: lineHeight))
        defer {
            // 「ブックマーク」を表示しないときのブックマークの縦線（原版：幅 2 のペンで x = 1）
            if markBar {
                fg.setFill()
                NSRect(x: 0, y: top, width: isMiniMapRenderer ? miniMapGutter / 2 : 2, height: lineHeight).fillPixels()
            }
            if !isMiniMapRenderer { drawDiffMark(line: current.start.line, top: top, color: fg) }	// DIFFマーク描画（第 44 步。ミニマップにはない）
        }
        guard settings.showLineNumbers && !isMiniMapRenderer else { return }
        let (number, numberColumns) = lineNumberText(current, row: r)
        let x = CGFloat(lineNumberDigits + 2 - numberColumns - 1) * charWidth
        Self.drawMarkString(number, x: x, baseline: top + ascent, font: info.bold ? boldFont : font, color: fg)
        if info.underline { drawUnderline(x: x, width: CGFloat(numberColumns) * charWidth, baseline: top + ascent, rgb: info.text) }
        if settings.lineTermType == 1 {
            // 縦線：行番号の文字色（原版 rc.left = nLineNumAreaWidth − 2、幅 1）
            fg.setFill()
            NSRect(x: gutterWidth - 2, y: top, width: 1, height: lineHeight).fillPixels()
        }
    }

    /// 記号の描き方（第 8 次全面测试 C24。前は文字色だけだった）
    struct MarkStyle {
        var text: UInt32
        var back: UInt32
        var bold: Bool
        var underline: Bool		// 記号の色で引く下線。false でも、周りの文字に下線があれば drawUnderlines が周りの色で引く
    }

    /// その文字を記号で描くなら、記号の色の種類（原版 CFigureManager：TAB はいつも、ほかは「表示」のときだけ）
    private func figure(for c: unichar) -> EditorColorIndex? {
        switch c {
        case 0x09: return .tab
        case 0x20: return settings.showSpace ? .space : nil
        case 0x3000: return settings.showFullWidthSpace ? .fullWidthSpace : nil
        case 0x2C: return settings.commaIsSeparator && settings.showTab ? .tab : nil	// CSV モードのカンマ（原版 CFigure_Comma）
        default: return Self.isControlCode(c) && color(.controlCode).display ? .controlCode : nil	// C23
        }
    }

    /// 原版 WCODE::IsControlCode（TAB・改行は除く）
    static func isControlCode(_ c: unichar) -> Bool {
        (c < 0x20 && c != 0x09 && c != 0x0A && c != 0x0D) || c == 0x7F
    }

    /// 記号の色・太字・下線（原版 CFigureSpace::DrawImp_StyleSelect）：記号の側で普通の文字と違う色を指定してあればその色、
    /// 同じなら周りの色（色分け・検索文字列・選択範囲）。太字は記号・周りのどちらかが太字なら。around：その文字の、選択以外の色
    private func markStyle(_ kind: EditorColorIndex, around: EditorColorSetting?, selected: Bool, rowBack: UInt32) -> MarkStyle {
        let text = color(.text), select = color(.select), info = color(kind)
        let blended = selected && select.text == select.back	// 選択範囲の色を下の色と混ぜる
        let near = selected && !blended ? select : around ?? text
        var fore = info.text == text.text ? near.text : info.text
        var back = info.back == text.back ? backColor(near, rowBack: rowBack) : info.back
        if blended {
            fore = overlayTextColor(select, on: fore)
            back = overlayBackColor(select, on: back)
        }
        return MarkStyle(text: fore, back: back, bold: info.bold || near.bold, underline: info.underline)
    }

    /// 改行記号の色（原版 CFigure_Eol::DrawImp）：空白の記号と同じ。ただし、選択範囲の色を混ぜないときは、いつも選択範囲の色
    private func eolStyle(selected: Bool, rowBack: UInt32) -> MarkStyle {
        var style = markStyle(.eol, around: nil, selected: selected, rowBack: rowBack)
        let select = color(.select)
        if selected && select.text != select.back {
            style.text = select.text
            style.back = select.back
        }
        return style
    }

    /// 改行の所の下線の色。記号に下線がなければ、周り（普通の文字か選択範囲）の下線（原版 DrawImp_DrawUnderline）。下線なしは nil
    private func eolUnderline(_ style: MarkStyle, selected: Bool) -> UInt32? {
        if style.underline { return style.text }
        let text = color(.text), select = color(.select)
        if selected && select.text != select.back { return select.underline ? select.text : nil }
        guard text.underline else { return nil }
        return selected ? overlayTextColor(select, on: text.text) : text.text
    }

    /// 文字的记号（折り返し記号「<」、[EOF]）：记号的文字色、背景色、太字、下線
    private func drawMarkText(_ text: String, x: CGFloat, top: CGFloat, info: EditorColorSetting, rowBack: UInt32) {
        let back = backColor(info, rowBack: rowBack)
        let width = CGFloat((text as NSString).length) * charWidth
        if back != rowBack {
            Self.nsColor(back).setFill()
            NSRect(x: x, y: top, width: width, height: lineHeight).fillPixels()
        }
        Self.drawMarkString(text, x: x, baseline: top + ascent, font: info.bold ? boldFont : font, color: Self.nsColor(info.text))
        if info.underline { drawUnderline(x: x, width: width, baseline: top + ascent, rgb: info.text) }
    }

    private func drawUnderline(x: CGFloat, width: CGFloat, baseline: CGFloat, rgb: UInt32) {
        Self.nsColor(rgb).setFill()
        NSRect(x: x, y: baseline + max(1, floor(-font.underlinePosition)), width: width, height: 1).fillPixels()
    }

    private func drawFigure(_ kind: EditorColorIndex, character c: unichar, x: CGFloat, width: CGFloat, top: CGFloat, baseline: CGFloat,
                            style: MarkStyle) {
        let color = Self.nsColor(style.text)
        switch kind {
        case .tab where c == 0x2C:
            Self.drawMarkString(",", x: x, baseline: baseline, font: style.bold ? boldFont : font, color: color)
        case .tab where settings.showTab:
            drawTab(x: x, width: width, top: top, baseline: baseline, color: color, bold: style.bold)
        case .fullWidthSpace:
            drawFullWidthSpace(x: x, width: width, top: top, color: color, bold: style.bold)
        case .space:
            drawHalfWidthSpace(x: x, width: width, top: top, baseline: baseline, color: color, bold: style.bold)
        case .controlCode:	// 原版 CFigure_CtrlCode：「･」
            Self.drawMarkString("\u{FF65}", x: x, baseline: baseline, font: style.bold ? boldFont : font, color: color,
                                centeredIn: width - CGFloat(settings.columnSpacing))
        default:
            break	// 「表示」がオフの TAB：背景色・下線だけ
        }
    }

    /// 一行里看得见的那一段的带属性的文字（字体・粗体・全角字形的替换）。drawGlyphs 用它排版；
    /// 性能第 8 步：滚动停下来以后先把上下各一页排好（prewarmTypeset）也用它，所以两边的键完全相同
    private func attributedText(_ current: Row, row r: Int, visible: Range<Int>, marks: [EditorColorSetting?]) -> NSMutableAttributedString {
        let text = color(.text)
        let base = visible.lowerBound
        let part = current.text.substring(with: NSRange(location: base, length: visible.count))
        // 太字（第 33 步：色分けの「太字」。原版 SetCurrentColor：选择范围的文字色和背景色相同时用下面的颜色的设置）
        // 字形的地区按整行判断（里面有假名时汉字也用日本写法）。只看画的部分的话，横向滚动时同一行里会混着两种写法（S383）
        let language = (visible.count < current.text.length ? current.hasKana : Self.hasKana(part)) ? "ja" : Self.defaultTextLanguage
        let fonts = fontSet(language: language)
        let attributed = NSMutableAttributedString(string: part, attributes: Self.textAttributes(text.bold ? fonts.bold : fonts.regular, language: language))
        for i in visible where i < marks.count {
            if let info = marks[i], info.bold != text.bold {
                attributed.addAttribute(.font, value: info.bold ? fonts.bold : fonts.regular, range: NSRange(location: i - base, length: 1))
            }
        }
        // 1.0.2（卡死测试）：どのフォントにもない字（珍しい漢字など）も、先に LastResort を指す。画面を描くたびに 1 字 5〜20 ms かかった
        let marksMissing = Self.missingFontEnabled && EditorCore.hasFoundMissingCharacters
        func useLastResort(_ i: Int, length: Int, unlessInFont: Bool = true) -> Bool {
            guard let own = attributed.attribute(.font, at: i - base, effectiveRange: nil) as? NSFont,
                  let lastResort = Self.lastResortFont(size: own.pointSize) else { return false }
            if unlessInFont, Self.hasOwnGlyph(own, current.text, NSRange(location: i, length: length)) { return false }
            attributed.addAttribute(.font, value: lastResort, range: NSRange(location: i - base, length: length))
            return true
        }
        // 字形が桁より窄い字（更紗黒体で半角、原版ＭＳ ゴシックで全角の罫線など）：全角の字形に換える
        for i in visible {
            let c = current.text.character(at: i)
            if c >= 0xD800, c <= 0xDFFF {
                // 对不上的代用对的半边（用不对的文字コード读进来的字节 U+DC80–DCFF 等）：先指好 LastResort（见 lastResortFont）
                let paired = UTF16.isLeadSurrogate(c)
                    ? i + 1 < visible.upperBound && UTF16.isTrailSurrogate(current.text.character(at: i + 1))
                    : i > base && UTF16.isLeadSurrogate(current.text.character(at: i - 1))
                if !paired {
                    if Self.loneSurrogateFontEnabled { _ = useLastResort(i, length: 1, unlessInFont: false) }
                } else if marksMissing, UTF16.isLeadSurrogate(c), EditorCore.isMissingCharacter(Self.scalar(c, current.text.character(at: i + 1))) {
                    _ = useLastResort(i, length: 2)
                }
                continue
            }
            guard c >= 0x80 else { continue }
            if marksMissing, c >= 0x3400, EditorCore.isMissingCharacter(UInt32(c)), useLastResort(i, length: 1) { continue }
            let cell = cellWidth(row: r, index: i, next: i + 1)
            guard cell > 0 else { continue }
            let key = Int(c) << 16 | Int((cell * 4).rounded())
            let form = glyphForms[key] ?? {
                let f = Self.glyphForm(c, cell: cell, font: font, wide: wideFont)
                glyphForms[key] = f
                return f
            }()
            guard form != .normal else { continue }
            let bold = (i < marks.count ? marks[i]?.bold : nil) ?? text.bold
            let replacement = bold ? fonts.wideBold : fonts.wide
            attributed.addAttribute(.font, value: replacement, range: NSRange(location: i - base, length: 1))
        }
        return attributed
    }

    /// 测试用：这一行（整行）交给 Core Text 排版的带属性的文字
    func attributedTextForTesting(row r: Int) -> NSAttributedString {
        let current = row(r)
        return attributedText(current, row: r, visible: 0..<current.text.length, marks: charColors(row: r))
    }

    /// 文字：Core Text 选字形（没有的字由系统换成其他字体），位置用核心库的排版结果。
    /// 选中的字用选择范围的颜色
    /// 画字形。只排、只画 visible 的部分（第 36 步：很长的排版行）
    private func drawGlyphs(_ current: Row, row r: Int, visible: Range<Int>, baseline: CGFloat, rowBack: UInt32,
                            indices: (range: Range<Int>, eol: Bool)?, marks: [EditorColorSetting?], context: CGContext) {
        guard !visible.isEmpty else { return }
        let text = color(.text)
        let select = color(.select)
        let base = visible.lowerBound
        let attributed = attributedText(current, row: r, visible: visible, marks: marks)
        let line = Self.typesetLine(attributed)
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return }
        context.saveGState()
        // 视图是上下翻转的：以基线为原点再翻回来，字形才是正的
        context.translateBy(x: 0, y: baseline)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        for run in runs {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var indicesInRun = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &indicesInRun)
            // 这一段的字体（这个字体里没有的字，Core Text 换成了其他字体）
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont: CTFont = attributes[kCTFontAttributeName as String].map { $0 as! CTFont } ?? (font as CTFont)
            // 字形比排版的宽度窄时（代わりのフォント的汉字、更纱黑体里半角字形的 × α “ 等）：照原来的大小，
            // 放在排版的宽度（全角＝半角的 2 倍）里（见 cellOffset）
            var advances = [CGSize](repeating: .zero, count: count)
            CTRunGetAdvances(run, CFRange(location: 0, length: 0), &advances)
            // 文字色・字体ごとにまとめて描く（第 32 步：検索文字列の色）
            var groups: [UInt32: ([CGGlyph], [CGPoint])] = [:]
            // 字形比排版的宽度宽的字（更纱黑体的 ↔ ▶ ☺ — 等，原版ＭＳ ゴシックでは半角）：横に縮めて桁に収める
            var squeezed: [(glyph: CGGlyph, x: CGFloat, scale: CGFloat, rgb: UInt32)] = []
            for k in 0..<count {
                let index = base + indicesInRun[k]
                let c = current.text.character(at: index)
                // TAB、全角空白等（显示记号时）不画字形
                if figure(for: c) != nil { continue }
                var point = CGPoint(x: displayX(row: r, index: index), y: 0)
                // 下一个字的下标（补充平面的字是 2 个 UTF-16）
                let next = index + (UTF16.isLeadSurrogate(c) ? 2 : 1)
                let cell = cellWidth(row: r, index: index, next: next)
                point.x += Self.cellOffset(advance: advances[k].width, cell: cell, character: c)
                var rgb = index < marks.count ? marks[index]?.text ?? text.text : text.text
                if select.display && isSelected(row: r, index: index, indices: indices) {
                    rgb = overlayTextColor(select, on: rgb)
                }
                if cell > 0, advances[k].width > cell + 1 {
                    squeezed.append((glyphs[k], point.x, cell / advances[k].width, rgb))
                    continue
                }
                groups[rgb, default: ([], [])].0.append(glyphs[k])
                groups[rgb, default: ([], [])].1.append(point)
            }
            for (rgb, group) in groups.sorted(by: { $0.key < $1.key }) {
                context.setFillColor(Self.cgColor(rgb))
                CTFontDrawGlyphs(runFont, group.0, group.1, group.0.count, context)
            }
            for item in squeezed {
                context.saveGState()
                context.setFillColor(Self.cgColor(item.rgb))
                context.translateBy(x: item.x, y: 0)
                context.scaleBy(x: item.scale, y: 1)
                var glyph = item.glyph
                var origin = CGPoint.zero
                CTFontDrawGlyphs(runFont, &glyph, &origin, 1, context)
                context.restoreGState()
            }
        }
        context.restoreGState()
        drawUnderlines(current, row: r, visible: visible, baseline: baseline, indices: indices, marks: marks)
    }

    /// 排版上一个字占的宽度（不含文字間隔）。next 是下一个字的下标
    private func cellWidth(row r: Int, index: Int, next: Int) -> CGFloat {
        let xs = row(r).xs
        guard index >= 0, next > index, next < xs.count else { return 0 }
        return xs[next] - xs[index] - CGFloat(max(0, settings.columnSpacing))
    }

    /// 代わりのフォントの字形放在排版的宽度里的位置（左边的余白）。
    ///
    /// 原版的排版：等宽字体里比半角宽的字算半角的 2 倍（CCharWidthCache::QueryPixelWidth）。
    /// Mac 的 Menlo 没有汉字，Core Text 换成的字体（苹方、ヒラギノ等）13 点的汉字比 Menlo 半角的 2 倍窄（13 点对 16 点）。
    /// - 最早照原样靠左画，每个汉字右边空出 3 点，「申哲」看起来像夹着空格（shin 2026-11-29）
    /// - 2026-11-29 改成放大到填满一格（约 1.23 倍），汉字・假名又比英文显得大（shin 2026-12-01）
    /// - 现在：Mac 的字体照原来的大小（shin 2026-12-01：用 Mac 的字体就好，不必和 Windows 一模一样），
    ///   放在两格的正中，空隙左右平分。半角的字（排版宽度不比字形宽）原样
    /// - 2026-12-01：编辑器字体自己的字也一样（更纱黑体里半角字形的 × ° α 等，原版是全角）。
    ///   开引号 “ ‘ 靠右、闭引号 ” ’ 靠左（与ＭＳ ゴシック相同，引号贴着里面的字）
    static func cellOffset(advance: CGFloat, cell: CGFloat, character: unichar = 0) -> CGFloat {
        guard advance > 0, cell > advance + 0.5 else { return 0 }
        switch character {
        case 0x2018, 0x201C: return cell - advance
        case 0x2019, 0x201D: return 0
        default: return (cell - advance) / 2
        }
    }

    /// 下線（第 33 步：色分けの「下線」，URL 的默认值）。文字色的线，画在基线下面
    private func drawUnderlines(_ current: Row, row r: Int, visible: Range<Int>, baseline: CGFloat,
                                indices: (range: Range<Int>, eol: Bool)?, marks: [EditorColorSetting?]) {
        let text = color(.text)
        let select = color(.select)
        let y = baseline + max(1, floor(-font.underlinePosition))
        for i in visible {
            let info = i < marks.count ? marks[i] ?? text : text
            guard info.underline else { continue }
            // 記号に下線があるときは、記号のほうの色で引く（C24）
            if let kind = figure(for: current.text.character(at: i)), color(kind).underline { continue }
            var rgb = info.text
            if select.display && isSelected(row: r, index: i, indices: indices) {
                rgb = overlayTextColor(select, on: rgb)
            }
            Self.nsColor(rgb).setFill()
            let x0 = displayX(row: r, index: i)
            NSRect(x: x0, y: y, width: displayX(row: r, index: i + 1) - x0, height: 1).fillPixels()
        }
    }

    /// TAB 記号（原版 CFigure_Tab）
    private func drawTab(x: CGFloat, width: CGFloat, top: CGFloat, baseline: CGFloat, color: NSColor, bold: Bool) {
        switch settings.tabMark {
        case .string:
            // 文字指定：一个字占一桁，只画 TAB 宽度里放得下的部分
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath.clip(NSRect(x: x, y: top, width: width, height: lineHeight))
            let string = settings.tabString as NSString
            for i in 0..<string.length {
                let cx = x + CGFloat(i) * charWidth
                if cx >= x + width { break }
                let c = string.substring(with: NSRange(location: i, length: 1))
                if c != " " { Self.drawMarkString(c, x: cx, baseline: baseline, font: bold ? boldFont : font, color: color) }
            }
            NSGraphicsContext.restoreGraphicsState()
        case .shortArrow:
            drawTabArrow(x: x, width: charWidth, top: top, color: color, bold: bold)
        case .longArrow:
            drawTabArrow(x: x, width: width, top: top, color: color, bold: bold)
        @unknown default:
            break
        }
    }

    /// 原版 _DrawTabArrow：横线和箭头。太字は 1 点下にもう一度
    private func drawTabArrow(x: CGFloat, width: CGFloat, top: CGFloat, color: NSColor, bold: Bool) {
        let sx = x + width - 2
        let sy = top + floor(charHeight / 2) + 0.5
        let sa = floor(charHeight / 4)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x, y: sy))
        path.line(to: NSPoint(x: sx, y: sy))
        path.line(to: NSPoint(x: sx - sa, y: sy + sa))
        path.move(to: NSPoint(x: sx, y: sy))
        path.line(to: NSPoint(x: sx - sa, y: sy - sa))
        strokeMark(path, color: color, boldOffset: bold ? NSSize(width: 0, height: 1) : nil)
    }

    /// 日本語空白（原版 CFigure_ZenSpace）：「□」。太字は線を内側に 2 点で
    private func drawFullWidthSpace(x: CGFloat, width: CGFloat, top: CGFloat, color: NSColor, bold: Bool) {
        let rect = NSRect(x: x + 1.5, y: top + 1.5,
                          width: max(1, width - CGFloat(settings.columnSpacing) - 3), height: max(1, charHeight - 3))
        strokeMark(NSBezierPath(rect: rect), color: color)
        if bold && rect.width > 3 && rect.height > 3 { strokeMark(NSBezierPath(rect: rect.insetBy(dx: 1, dy: 1)), color: color) }
    }

    /// 半角空白（原版 CFigure_HanSpace）：「o」的下半部分
    private func drawHalfWidthSpace(x: CGFloat, width: CGFloat, top: CGFloat, baseline: CGFloat, color: NSColor, bold: Bool) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath.clip(NSRect(x: x, y: top + floor(charHeight / 2), width: width, height: lineHeight))
        Self.drawMarkString("o", x: x, baseline: baseline, font: bold ? boldFont : font, color: color)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// 改行記号（原版 _DrawEOL）。换行符的种类不同，形状不同。太字は 1 点ずらしてもう一度（C24）
    private func drawEol(_ eol: EditorEol, rect: NSRect, color: NSColor, bold: Bool) {
        let path = NSBezierPath()
        var boldOffset: NSSize? = NSSize(width: 0, height: 1)
        let side = NSBezierPath()	// 太字のとき、ずらし方が違う線
        let w = rect.width, h = rect.height
        let q = floor(h / 4)
        switch eol {
        case .crlf:     // 向下再向左的箭头
            let sx = rect.minX, sy = rect.minY + floor(h / 2) + 0.5
            path.move(to: NSPoint(x: sx + w, y: sy - q))
            path.line(to: NSPoint(x: sx + w, y: sy))
            path.line(to: NSPoint(x: sx, y: sy))
            path.move(to: NSPoint(x: sx + q, y: sy + q))
            path.line(to: NSPoint(x: sx, y: sy))
            path.line(to: NSPoint(x: sx + q, y: sy - q))
            side.move(to: NSPoint(x: sx + w + 1, y: sy - q))
            side.line(to: NSPoint(x: sx + w + 1, y: sy + 1))
            side.line(to: NSPoint(x: sx + w, y: sy + 1))
        case .cr:       // 向左的箭头
            let sx = rect.minX, sy = rect.minY + floor(h / 2) + 0.5
            path.move(to: NSPoint(x: sx + w, y: sy))
            path.line(to: NSPoint(x: sx, y: sy))
            path.line(to: NSPoint(x: sx + q, y: sy + q))
            path.move(to: NSPoint(x: sx, y: sy))
            path.line(to: NSPoint(x: sx + q, y: sy - q))
        case .lf:       // 向下的箭头
            boldOffset = NSSize(width: 1, height: 0)
            let sx = rect.minX + floor(w / 2) + 0.5, sy = rect.minY + floor(h * 3 / 4)
            path.move(to: NSPoint(x: sx, y: rect.minY + q + 1))
            path.line(to: NSPoint(x: sx, y: sy))
            path.line(to: NSPoint(x: sx - q, y: sy - q))
            path.move(to: NSPoint(x: sx, y: sy))
            path.line(to: NSPoint(x: sx + q, y: sy - q))
        case .nel, .lineSeparator, .paragraphSeparator:   // 向左下的箭头（不拐弯）
            let sx = rect.minX + 0.5, sy = rect.minY + floor(h * 3 / 4) + 0.5
            let n = min(w, floor(h / 2))
            path.move(to: NSPoint(x: sx + n, y: sy - n))
            path.line(to: NSPoint(x: sx, y: sy))
            path.move(to: NSPoint(x: sx + n, y: sy))
            path.line(to: NSPoint(x: sx, y: sy))
            path.line(to: NSPoint(x: sx, y: sy - n))
            boldOffset = nil	// 線ごとに違う方へずらす
            side.move(to: NSPoint(x: sx + n, y: sy - n + 1))
            side.line(to: NSPoint(x: sx, y: sy + 1))
            side.move(to: NSPoint(x: sx + n, y: sy - 1))
            side.line(to: NSPoint(x: sx + 1, y: sy - 1))
            side.line(to: NSPoint(x: sx + 1, y: sy - n))
        default:
            return
        }
        strokeMark(path, color: color, boldOffset: bold ? boldOffset : nil)
        if bold && !side.isEmpty { strokeMark(side, color: color) }
    }

    /// boldOffset：太字の記号は、これだけずらしてもう一度描く
    private func strokeMark(_ path: NSBezierPath, color: NSColor, boldOffset: NSSize? = nil) {
        path.lineWidth = 1
        color.setStroke()
        path.stroke()
        if let boldOffset {
            path.transform(using: AffineTransform(translationByX: boldOffset.width, byY: boldOffset.height))
            path.stroke()
        }
    }

    /// 未确定文字的下划线：文节分开画，正在转换的文节用粗线
    private func drawMarkedUnderlines(x: CGFloat, baseline: CGFloat) {
        let line = markedLine
        for segment in markedSegments() {
            let x0 = x + CTLineGetOffsetForStringIndex(line, segment.location, nil)
            let x1 = x + CTLineGetOffsetForStringIndex(line, NSMaxRange(segment), nil)
            let selected = markedSelection.length > 0 && NSIntersectionRange(segment, markedSelection).length > 0
            let thickness: CGFloat = selected ? 2 : 1
            Self.nsColor(color(.text).text).setFill()
            NSRect(x: x0 + 1, y: baseline + 2, width: max(0, x1 - x0 - 2), height: thickness).fillPixels()
        }
    }

    /// 输入法给的文节（NSMarkedClauseSegment）。没有时整个未确定文字算一个文节
    func markedSegments() -> [NSRange] {
        var segments: [NSRange] = []
        let whole = NSRange(location: 0, length: markedText.length)
        markedText.enumerateAttribute(.markedClauseSegment, in: whole) { _, range, _ in
            segments.append(range)
        }
        return segments.isEmpty ? [whole] : segments
    }

    // MARK: - 内容的变化

    /// 内容、光标、排版变化后：重新取得排版，决定视图的大小，让光标可见
    /// 文档的文字、排版、设置变了：清除缓存，重新计算大小。
    /// keepCaches：只是光标、未确定文字变了时，文档没有变（changeCount 相同）就留着缓存
    /// （第 36 步：超长行里每次移动光标都重新计算整行的颜色会很慢）
    /// redrawAll：false 时只重画变了的行（打字・移动光标・未确定文字。见 invalidateChangedRows）
    /// scrollsToCaret：false 时不滚动到光标（只是设置变了、重画的时候。原版也不动。第 8 次全面测试 B8）
    func contentDidChange(keepCaches: Bool = false, redrawAll: Bool = true, scrollsToCaret: Bool = true) {
        if typeFontChanged {
            // 第 8 次全面测试（C9）：読み直し・名前を付けて保存などでタイプが変わり、フォントも変わった
            if adoptDocumentFont() { document.relayout() }
            settings = document.viewSettings	// 折り返し方法・行間は新しいタイプのもの（前のタイプの「右端で折り返す」を付けない）
            updateFontMetrics()
            if settings.wrapMethod == .windowWidth && !isMiniMapRenderer {
                _ = document.setWrap(.windowWidth, columns: windowWrapColumns)
            }
            // 行末より右・矩形の位置は前のフォントの幅で数えたもの
            caretLayoutOverride = nil
            selectionAnchorLayout = nil
            if isBoxSelection { clearSelection() }
            return contentDidChange(keepCaches: false, redrawAll: true, scrollsToCaret: scrollsToCaret)
        }
        let cachesCleared = !keepCaches || cachedChangeCount != document.changeCount
        if cachesCleared {
            // 性能第 11 步：「预先排过的行」的记录也作废。只改显示的设置（字体・折り返し・行号・颜色等）时文字没有变
            // （changeCount 相同），但行的内容・带属性的文字变了：留着记录的话，之后滚动时那些行被当成排过而跳过
            prewarmDoneRows.removeAll()
            rowCache.removeAll()
            searchState.markCache.removeAll()
            syntaxCache.removeAll()
            caretRowCache = nil
            cachedChangeCount = document.changeCount
        }
        settings = document.viewSettings
        // 第 72 步（差異表 2）：マクロの実行中は、スクロール位置に関係するもの以外（色・ルーラー・キャレットの点滅・
        // ほかのペイン・ステータスバー等）を終わってからまとめて直す（原版も SetDrawSwitch(false) で描画を止める）
        // マクロがほかのペインへ移った後はまとめない（作業中のペインのキャレットを、いつも今の文書に合わせておく）
        if macroBatchDepth > 0 && (paneController?.textView ?? self) === self {
            pendingMacroContentUpdate = true
            // ルーラーが出たり消えたりすると見えている行の数が変わる（タイプを替える命令の後の GetViewLines）
            if redrawAll && !keepCaches { (enclosingScrollView as? EditorPaneScrollView)?.setRuler(visible: rulerShouldBeVisible) }
            fitFrameToContent()
            if scrollsToCaret && !suppressCaretScroll { scrollCaretToVisible() }
            bracketHighlightDirty = true
            return
        }
        windowShared.controller?.windowBarsAreStale()	// 第 8 次全面测试（D37）：イベントではない変化でもバーを新しくする
        defer {
            // 第 60 步：分割したほかのペイン・ミニマップも新しい文書で描き直す（原版 CEditWnd::RedrawAllViews）
            if cachesCleared { paneController?.paneContentDidChange(self, rowsOnly: !redrawAll) }
        }
        let oldColors = colors
        reloadColors()
        // 滚动到头时露出的部分也是文字的背景色
        let background = Self.nsColor(textBack)
        if enclosingScrollView?.backgroundColor != background { enclosingScrollView?.backgroundColor = background }
        updateRuler()	// 第 66 步：ルーラー
        restartCaretBlink()
        let oldSize = frame.size
        // 打字・移动光标で大きさが変わっても整个重画にしない（性能第 3 步。setFrameSize）
        let partial = !redrawAll && Self.partialRedrawEnabled
        keepsContentOnResize = partial
        fitFrameToContent()
        if scrollsToCaret && !suppressCaretScroll { scrollCaretToVisible() }
        keepsContentOnResize = false
        bracketHighlightDirty = true
        // 窗口の幅で折り返すときに幅が変わったら行が並び直る：整个重画
        let rewrapped = settings.wrapMethod == .windowWidth && frame.size.width != oldSize.width
        if !partial || rewrapped || !Self.sameColors(oldColors, colors) {
            lastRedrawnRows = nil
            lastRedrawRects = nil
            needsDisplay = true
        } else {
            invalidateChangedRows(oldSize: oldSize)
        }
        inputContext?.invalidateCharacterCoordinates()
        // アウトライン解析の選択はキャレットに付いていく（原版 CCaret::ShowCaretPosInfo → NotifyCaretMovement）
        if let outlinePanel {
            let p = document.layoutPosition(of: caret)
            outlinePanel.notifyCaretMovement(line: p.line + 1, column: p.x + 1)
        }
    }

    /// 第 60 步：ほかのペインで文書・排版が変わった（原版 RedrawAllViews：作業中でないペインは Redraw と AdjustScrollBars）。
    /// キャッシュを捨て、大きさを直し、描き直す。スクロールはしない。キャレット・選択の起点は文書の範囲に収める
    /// 性能第 8 步：rowsOnly（打字など、作業中のペインが変わった行だけ描き直したとき）は、ここも変わった行だけ描き直す
    /// （4 つに分割していると 1 回の打鍵で 4 画面を全部描き直していた。画面は全部描き直したときと同じ）
    func otherPaneDidChangeContent(rowsOnly: Bool = false) {
        rowCache.removeAll()
        searchState.markCache.removeAll()
        syntaxCache.removeAll()
        caretRowCache = nil
        let textChanged = cachedChangeCount != document.changeCount
        cachedChangeCount = document.changeCount
        settings = document.viewSettings
        if typeFontChanged {	// 第 8 次全面测试（C9）：同じ文書のほかのペインが排版のフォントを替えた
            adoptDocumentFont()
            updateFontMetrics()
        }
        let oldColors = colors
        reloadColors()
        if textChanged {	// 文字が同じなら位置はそのまま（すべて選択などの選択も残す）
            followsAnotherPane = true
            caret = clamped(caret)
            followsAnotherPane = false
            if let anchor = selectionAnchor { selectionAnchor = clamped(anchor) }
        }
        enclosingScrollView?.backgroundColor = Self.nsColor(textBack)
        updateRuler()
        let oldSize = frame.size
        let partial = rowsOnly && Self.partialRedrawEnabled
        keepsContentOnResize = partial
        fitFrameToContent()
        keepsContentOnResize = false
        bracketHighlightDirty = true
        let rewrapped = settings.wrapMethod == .windowWidth && frame.size.width != oldSize.width
        if !partial || rewrapped || !Self.sameColors(oldColors, colors) {
            lastRedrawnRows = nil
            lastRedrawRects = nil
            needsDisplay = true
        } else {
            invalidateChangedRows(oldSize: oldSize)
        }
    }

    /// 文書の大きさと見えている大きさから frame を決める（見えている方が大きければ見えている大きさまで広げる）
    func fitFrameToContent(keepOverscroll: Bool = false) {
        // 第 97 步：最後のページより先から限りの中へ戻ったら、伸ばした分をやめる
        if overscrollTopRow > 0 && !keepOverscroll && !movingViewTopLine && topVisibleRow <= scrollTopLimit { overscrollTopRow = 0 }
        let visible = visibleContentSize
        // 文字部分的宽度 + 行末的记号（改行記号 1 桁 + 4 点，[EOF] 5 桁）
        let width = settings.wrapMethod == .windowWidth ? max(visible.width, pinchStartWidth) : max(visible.width, scrollableWidth)
        // 縦：原版 ScrollAtV と同じく、表示の先頭はレイアウト行数 + 2 − 画面の行数まで（第 66 步）
        let rows = max(displayLineCount + 1, document.layoutLineCount + 2)
        var height = Self.documentHeight(content: topMargin * 2 + CGFloat(rows) * lineHeight, visible: visible.height, lineHeight: lineHeight)
        // 第 97 步：CurLineTop・CurLineCenter で最後のページより先まで（原版 MoveViewTopLine）
        // （rowOriginY と同じく visibleRect の高さで。ルーラーがあると contentSize より大きいことがある）
        if overscrollTopRow > 0 {
            let shown = visibleRect.height.isFinite ? max(visible.height, visibleRect.height) : visible.height
            height = max(height, CGFloat(overscrollTopRow) * lineHeight + shown)
        }
        let size = NSSize(width: width, height: height)
        // ピンチで拡大しているときは visibleRect の高さが計算の誤差（1e-12 点くらい）で揺れる。完全に同じかで比べると、
        // 大きさを変える → macOS がスクロールし直す → ここが呼ばれる、が止まらず、スタックが溢れて落ちる（S385）
        if abs(frame.width - size.width) > 0.001 || abs(frame.height - size.height) > 0.001 { setFrameSize(size) }
        // 横のスクロールバーの溝を押したときの 1 ページ：動かない行番号の下に隠れる分と 1 桁を残す（読めない桁ができないように）
        let overlap = textOriginX + charWidth
        if !isMiniMapRenderer, let scrollView = enclosingScrollView, scrollView.horizontalPageScroll != overlap { scrollView.horizontalPageScroll = overlap }
    }

    /// 横にスクロールできる幅。「折り返さない」では、本文より右にある矩形選択・フリーカーソルのキャレットまで
    /// （第 9 次全面测试 D92。原版 GetRightEdgeForScrollBar）。左へ戻るときは、全部が画面に収まるまで見えている所より狭くしない
    /// （狭くすると画面が動く。原版 AdjustScrollBars）
    private var scrollableWidth: CGFloat {
        var right = document.layoutWidth, shown: CGFloat = 0
        if settings.wrapMethod == .none, isFreeCursorMode || isBoxSelection {
            right = max(right, horizontalScrollExtraRight)
            if let limit = horizontalScrollLimit, limit > 0 { shown = visibleRect.maxX }
        }
        return max(shown, textOriginX + CGFloat(right) + charWidth * 6 + markedWidth)
    }

    /// キャレットや矩形選択が動いたとき、幅をそこまで広げる
    private func widenForCaret() {
        guard settings.wrapMethod == .none, !isMiniMapRenderer else { return }
        let width = max(visibleContentSize.width, scrollableWidth)
        if abs(width - frame.width) > 0.001 { setFrameSize(NSSize(width: width, height: frame.height)) }	// 拡大中の計算の誤差では変えない（fitFrameToContent と同じ）
    }

    /// 縦の大きさ。スクロールできる量（大きさ − 見えている高さ）を行の高さの倍数にする：いちばん下までスクロールしても
    /// 表示の先頭が行の先頭になる（2026-12-03。原版は行単位でスクロールし、最後の行を表示したときも先頭の行が切れない）
    static func documentHeight(content: CGFloat, visible: CGFloat, lineHeight: CGFloat) -> CGFloat {
        guard content > visible, lineHeight > 0 else { return max(visible, content) }
        return visible + ceil((content - visible) / lineHeight - 0.001) * lineHeight
    }

    /// キャレットが見えるようにスクロールする（原版 CCaret::MoveCursor のスクロール）。
    /// 縦は原版と同じ行単位の決まり（caretMarginRate：画面の行数 ÷ これ が上下の余白。既定 _CARETMARGINRATE 20。
    /// 第 66 步：以前はキャレットがちょうど見える位置までだったので、下へ動いたときの表示の先頭が原版より 2 行少なかった）。
    /// マウスで選択中は以前と同じ（見えるところまで）
    func scrollCaretToVisible(caretMarginRate: Int = 20) {
        widenForCaret()
        let rect = caretRect.insetBy(dx: -8, dy: 0)
        let visible = visibleRect
        guard !mouseTracking, window != nil, lineHeight > 0, visible.height > 0, visible.minY.isFinite, visible.height.isFinite else {
            scrollToVisibleByLines(rect)
            return
        }
        var target = Self.lineAlignedOrigin(for: rect, visible: visibleRect, bounds: bounds.size, lineHeight: lineHeight,
                                            fixedLeft: textOriginX)
        // 横：第 9 次全面测试（D86）。左右に 4 桁の余白を残す
        let left = Self.caretScrollLeft(caretX: caretRect.minX - textOriginX, left: visible.minX, viewColumns: viewColumnCount,
                                        wrapColumns: layoutWrapColumns, charWidth: charWidth)
        if left != visible.minX { target.x = min(left, max(0, bounds.width - visible.width)) }
        let top = topVisibleRow
        let newTop = Self.caretScrollTop(caretRow: caretLayout.line, top: top, viewRows: viewRowCount,
                                         lineCount: document.layoutLineCount, marginRate: caretMarginRate)
        target.y = newTop == top ? visibleRect.minY : rowOriginY(newTop)
        if target != visibleRect.origin { scroll(target) }
        dropOverscrollIfNeeded()
    }

    /// 第 9 次全面测试（D86）：キャレットが x（本文の左端から）に移った後の表示の左端（原版 CCaret::MoveCursor の「水平スクロール量の算出」：
    /// 左右に SCROLLMARGIN_LEFT・RIGHT の 4 桁を残す。表示の幅が狭いときは余白を減らし、2 桁も取れなければ 0）
    static func caretScrollLeft(caretX x: CGFloat, left: CGFloat, viewColumns: Int, wrapColumns: Int, charWidth: CGFloat) -> CGFloat {
        guard x.isFinite, left.isFinite, charWidth > 0 else { return left }
        let half = (viewColumns - 4) / 2	// 原版 SCROLLMARGIN_NOMOVE：キャレットが真ん中にあるときに左右にぶれないように
        let margin = CGFloat(half >= 2 ? min(4, half) : 0) * charWidth, width = CGFloat(viewColumns) * charWidth
        if wrapColumns > viewColumns && x > left + width - margin { return x - width + margin }
        if left > 0 && x < left + margin { return max(0, x - margin) }
        return left
    }

    /// 行 r が表示の先頭になるときの表示の上端（点）。スクロールできる範囲に収める
    func rowOriginY(_ r: Int) -> CGFloat {
        let maxY = max(0, bounds.height - visibleRect.height)
        return min(max(0, lineTop(max(0, r)) - topMargin), maxY)
    }

    /// 第 66 步：キャレットが caretRow に移った後の表示の先頭の行（原版 CCaret::MoveCursor の「垂直スクロール量（行数）の算出」）。
    /// lineCount はレイアウト行数（原版 m_cLayoutMgr.GetLineCount）
    static func caretScrollTop(caretRow y: Int, top: Int, viewRows: Int, lineCount: Int, marginRate: Int = 20) -> Int {
        let margin = max(1, viewRows / max(1, marginRate))
        var scroll = 0	// 原版 nScrollRowNum（正は上へ戻す）
        if viewRows <= 3 {
            // 画面が 3 行以下
            if y - top < margin {
                if y < margin {
                    scroll = top
                } else if viewRows <= 2 {
                    scroll = top - y
                } else {
                    scroll = top - y + 1
                }
            } else if y - top >= viewRows - margin - 2 {
                if lineCount - y < margin + 1 && lineCount - top < viewRows {
                } else if viewRows <= 2 {
                    scroll = top - y
                } else {
                    scroll = top - y + 1
                }
            }
        } else if y - top < margin {
            // 移動先は、画面のスクロールラインより上（up キー）
            scroll = y < margin ? top : -(y - top) + margin
        } else if y - top >= viewRows - margin - 2 {
            // 移動先は、画面の最大行数 − 2 より下（down キー）
            if lineCount - y < margin + 1 && lineCount - top < viewRows {
            } else {
                scroll = -(y - top) + (viewRows - margin - 2)
            }
        }
        return max(0, top - scroll)
    }

    /// マウスのボタンを押している間（原版 IsMouseSelecting）：キャレットのスクロールは見えるところまで
    var mouseTracking = false
    /// マウスで選んでいる途中（ボタンを押してから離すまで。原版 IsMouseSelecting）
    private var mouseSelecting = false
    /// 選んでいる途中に文書を変えた：離すまで、動かしても選ばない
    private var mouseSelectingStopped = false

    /// 第 9 次全面测试（D80）：マウスで選んでいる途中に、文字を打つ・切り取る・元に戻すなど：選ぶのはそこで終わり。
    /// 前は、打った後に少し動かすとまた選ばれて、次に打つとそこが消えた（単語・行の単位なら、選択が文書の外に出ることもあった）。
    /// 原版は、離すまで断る（ErrorBeep）。Mac では断らない：トラックパッドの「3 本指のドラッグ」は、指を離した後も 1 秒ほどボタンを
    /// 押したままの扱いなので、断ると、選んですぐに打った字や ⌘X が消えてしまう。
    /// code：実行する機能の番号（文書を変えない機能なら、選ぶのは続ける）
    func stopMouseSelecting(for code: Int = MacroHost.Code.wchar) {
        guard mouseSelecting || pendingTextDrag != nil, Self.modificationForbiddenCodes.contains(code) else { return }
        stopDragScroll()
        mouseSelecting = false
        pendingTextDrag = nil	// 離したときに、押した所へキャレットを動かさない
        mouseSelectingStopped = true
    }
    /// 第 8 次全面测试（D7）：マウスのボタンを押した所（窓口の座標）。2 点より遠くへ動いたら nil（原版 m_cMouseDownPos）
    private var mouseDownLocation: NSPoint?
    /// 第 7 次全面重测（S28・S29）：マウスで選ぶ単位（原版 m_bBeginWordSelect・m_bBeginLineSelect。MouseSelection.swift）
    var mouseSelectUnit = MouseSelectUnit.character
    /// 最初に選んだ単語・行（原版 m_sSelectBgn。ドラッグしてもここは選んだまま）
    var mouseSelectBase = EditorRange()
    /// 第 91 步：レイアウトを変えた後の位置の復元中（原版 RestorePhysPosOfAllView の MoveCursor(…, false)）：キャレットへスクロールしない
    var suppressCaretScroll = false

    /// rect が見えるようにスクロールする。縦は行単位：表示の先頭が行の先頭に揃う（2026-12-03。原版は表示の先頭が m_nViewTopLine の行。
    /// 以前は scrollToVisible で半端な位置に止まり、すべて選択でファイルの末尾へ移ったとき先頭の行が半分だけ見えていた）。
    /// もう見えていれば動かさない
    func scrollToVisibleByLines(_ rect: NSRect) {
        let visible = visibleRect
        guard lineHeight > 0, visible.height > 0 else {
            scrollToVisible(rect)
            return
        }
        let target = Self.lineAlignedOrigin(for: rect, visible: visible, bounds: bounds.size, lineHeight: lineHeight, fixedLeft: textOriginX)
        if target != visible.origin { scroll(target) }
    }

    /// rect が見える表示の左上（単体テスト用に分けた）。縦は rect の上が見えていなければ rect の上の行が先頭、
    /// 下が見えていなければ rect の下が入るいちばん上の行が先頭。行 k の先頭の位置は k × 行の高さ
    /// fixedLeft：左端に固定された行番号の区域の幅（第 8 次全面测试 B9）。その下に潜ったものは見えていない
    static func lineAlignedOrigin(for rect: NSRect, visible: NSRect, bounds: NSSize, lineHeight: CGFloat,
                                  fixedLeft: CGFloat = 0) -> NSPoint {
        var x = visible.minX, y = visible.minY
        if rect.width > visible.width - fixedLeft || rect.minX < visible.minX + fixedLeft {
            x = rect.minX - fixedLeft
        } else if rect.maxX > visible.maxX {
            x = rect.maxX - visible.width
        }
        if rect.minY < visible.minY || rect.height > visible.height {
            y = floor(rect.minY / lineHeight + 0.001) * lineHeight
        } else if rect.maxY > visible.maxY {
            y = ceil((rect.maxY - visible.height) / lineHeight - 0.001) * lineHeight
        }
        x = min(max(0, x), max(0, bounds.width - visible.width))
        y = min(max(0, y), max(0, bounds.height - visible.height))
        return NSPoint(x: x, y: y)
    }

    /// 文書の範囲に収めた位置（setCaret と同じ決まり）
    func clamped(_ position: EditorPosition) -> EditorPosition {
        let end = document.endPosition
        let line = min(max(0, position.line), end.line)
        if line == end.line && line >= lineCount { return EditorPosition(line: line, column: 0) }
        return EditorPosition(line: line, column: min(max(0, position.column), lineLength(line)))
    }

    /// 第 60 步：ペインの表示状態を写す（原版 CEditView::CopyViewStatus：キャレット、選択、表示位置）
    /// origin：写す表示位置（省略時は今の表示位置。分割を並べ直した後はこのペインが隠れていることがあるので、並べ直す前の位置を渡す）
    func copyViewStatus(to other: EditorTextView, origin: NSPoint? = nil) {
        guard other !== self else { return }
        other.followsAnotherPane = true
        other.caret = other.clamped(caret)
        other.followsAnotherPane = false
        other.caretAtLineEnd = caretAtLineEnd
        other.preferredX = preferredX
        other.caretLayoutOverride = caretLayoutOverride
        other.selectionAnchor = selectionAnchor
        other.selectionAnchorLayout = selectionAnchorLayout
        other.selectionBase = selectionBase
        other.selectAllEnd = selectAllEnd
        other.boxSelectionCleared = boxSelectionCleared
        other.emptySelectionKept = emptySelectionKept
        other.isBoxSelection = isBoxSelection
        other.boxAnchor = boxAnchor
        other.boxEnd = boxEnd
        other.selectingLock = selectingLock
        other.lockedSelectionCleared = lockedSelectionCleared
        other.lockSearchSelection = lockSearchSelection
        other.lockSearchSelectionEndLayout = lockSearchSelectionEndLayout
        other.contentDidChange(keepCaches: true)
        other.scroll(origin ?? visibleRect.origin)
        other.needsDisplay = true
    }

    func textChanged() {
        outlinePanel?.notifyDocModification()	// 原版 CDocEditor::SetModified → NotifyDocModification
        searchState.zeroMatch = nil
        preferredX = nil
        caretAtLineEnd = false
        clearSelection()
        contentDidChange(redrawAll: false)
        if macroBatchDepth > 0 {	// 第 72 步：マクロが終わってから
            pendingMacroContentUpdate = true	// 作業中でないペインでも、後で onChange を忘れない
            return
        }
        onChange?()
    }

    /// 第 85 步：文字は変わらず、文書の変更の印だけが変わったとき（タイトルの「(更新)」）。選択はそのまま
    func notifyModifiedOnly() {
        if macroBatchDepth > 0 {
            pendingMacroContentUpdate = true
            return
        }
        onChange?()
    }

    /// 第 72 步（差異表 2）：マクロの実行中（画面の更新をまとめる）
    /// 途中でメッセージ・ファイルのダイアログ・シート・メニューなどが出ると、その間は実行ループが回って画面が描かれる。
    /// どの命令が何を出すかを一つずつ書くと漏れるので、実行ループが回り始めるところで、ためた更新を先にする
    func beginMacroBatch() {
        macroBatchDepth += 1
        guard macroBatchObserver == nil else { return }
        let activities: CFRunLoopActivity = [.entry, .beforeWaiting]
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, 0) { [weak self] _, _ in
            self?.flushMacroBatch()
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        macroBatchObserver = observer
    }

    /// マクロの途中で、ためた画面の更新を今する。スクロールは命令ごとに済んでいるので、ここではキャレットへ動かさない
    /// （SetViewTop などで動かした表示の先頭を変えない）
    func flushMacroBatch() {
        guard macroBatchDepth > 0, pendingMacroContentUpdate else { return }
        let depth = macroBatchDepth
        macroBatchDepth = 0
        defer { macroBatchDepth = depth }
        pendingMacroContentUpdate = false
        contentDidChange(scrollsToCaret: false)
        onChange?()
    }

    func endMacroBatch() {
        macroBatchDepth = max(0, macroBatchDepth - 1)
        guard macroBatchDepth == 0 else { return }
        if let macroBatchObserver { CFRunLoopObserverInvalidate(macroBatchObserver) }
        macroBatchObserver = nil
        guard pendingMacroContentUpdate else { return }
        pendingMacroContentUpdate = false
        contentDidChange()
        onChange?()
    }

    func setCaret(_ position: EditorPosition, keepPreferredX: Bool = false, atLineEnd: Bool = false) {
        placeCaret(position, keepPreferredX: keepPreferredX, atLineEnd: atLineEnd)
        contentDidChange(keepCaches: true, redrawAll: false)
    }

    /// キャレットの位置だけを変える（スクロール・描き直しは呼んだ側で）
    private func placeCaret(_ position: EditorPosition, keepPreferredX: Bool, atLineEnd: Bool) {
        let end = document.endPosition
        var line = min(max(0, position.line), end.line)
        var column = max(0, position.column)
        if line == end.line && line >= lineCount {
            column = 0
        } else {
            column = min(column, lineLength(line))
        }
        if line < 0 { line = 0 }
        caret = EditorPosition(line: line, column: column)
        caretAtLineEnd = atLineEnd
        if !keepPreferredX { preferredX = nil }
        if !extendingSelection { clearSelection() }
    }

    /// 选择范围扩展中（Shift+方向键等）：移动光标时不取消选择
    var extendingSelection = false

    /// 移动光标并扩展选择范围（原版 Shift+移动：起点不动，光标移动）。原版と同じ順：選択がなければキャレットから始め
    /// （BeginSelectArea）、動いてから、選択の終わりをキャレットにする（ChangeSelectAreaByCurrentCursor）。
    /// always = false：動けなければ選択を変えない移動（上下・左など。原版 Cursor_UPDOWN・Command_LEFT は動けないとき
    /// ChangeSelectAreaByCurrentCursor を呼ばない）：検索で見つけた文字・ダブルクリックの単語・全選択などもそのまま
    func modifySelection(always: Bool = true, _ move: () -> Void) {
        let selecting = !isBoxSelection && macroIsTextSelected != 0
        // 第 66 步：起点はキャレットのレイアウト位置（行末より右のこともある）
        let start = caret, startLayout = caretLayoutForAnchor, before = caretLayout
        isBoxSelection = false
        extendingSelection = true
        move()
        extendingSelection = false
        needsDisplay = true
        if !selecting {
            selectionAnchor = start
            selectionAnchorLayout = startLayout
        }
        let after = caretLayout
        guard always || after.line != before.line || after.x != before.x else {
            if !selecting { emptySelectionKept = true }	// 始めただけの幅 0 の選択（第 70 步・第 8 次全面测试 D20）
            return
        }
        // 起点が範囲（単語・行）か、検索で見つけた文字の始め（B18）。レイアウト位置で比べる（空の行の行末より右は、その行の頭より後ろ）
        if let base = selectionBase {
            let from = document.layoutPosition(of: base.from)
            selectionAnchor = from.line < after.line || (from.line == after.line && from.x < after.x) ? base.from : base.to
            selectionBase = base
        } else {
            let anchor = selectionAnchor, layout = selectionAnchorLayout
            selectionAnchor = anchor	// 前の命令の印（全選択・幅 0 の選択など）を消す
            selectionAnchorLayout = layout
        }
        // 第 85 步：キャレットが起点にあれば選択なし（原版 ChangeSelectAreaByCurrentCursorTEST の Clear(-1)）。
        // 範囲選択の固定（F6）中でもマクロの IsTextSelected は 0
        if let a = selectionAnchorLayoutPosition, a.line == after.line, a.x == after.x { lockedSelectionCleared = true }
    }

    // MARK: - 光标的闪烁

    /// 光标亮（灭）多少秒。periodOn 是系统的设置 NSTextInsertionPointBlinkPeriodOn（毫秒）。
    /// 系统平时没有这个设置（读到 0）：用 0.53 秒（Windows 的默认 530 ms，和 macOS 标准的文本框差不多。
    /// 以前读到 0 时当成了下限 0.2 秒，闪得太快）。设了的值照用，下限 0.2 秒；5 秒以上、无效的值也用 0.53 秒
    static func caretBlinkInterval(_ periodOn: Double) -> TimeInterval {
        guard periodOn.isFinite, periodOn > 0, periodOn < 5000 else { return 0.53 }
        return max(0.2, periodOn / 1000)
    }

    /// 现在的闪烁间隔（不在闪时 nil。测试用）
    var caretBlinkIntervalForTesting: TimeInterval? {
        guard let timer = caretBlinkTimer, timer.isValid else { return nil }
        return timer.timeInterval
    }

    /// 光标移动、输入后重新开始闪烁（先显示）
    private func restartCaretBlink() {
        caretBlinkOn = true
        // 闪烁只在 key 窗口（性能第 4 步）：开着 50 个窗口时每个窗口的光标都在闪，App 放着不动也一直在重画。
        // 不是 key 的窗口的光标不闪，一直亮着（画法和以前一样：firstResponder 的光标照画）
        guard window?.firstResponder === self, Self.caretBlinks(window) else {
            caretBlinkTimer?.invalidate()
            caretBlinkTimer = nil
            return
        }
        let interval = Self.caretBlinkInterval(UserDefaults.standard.double(forKey: "NSTextInsertionPointBlinkPeriodOn"))
        // 定时器还在走：只把下一次闪烁推到一个间隔之后（和重新建一个的结果一样。性能第 3 步：每按一键都重建定时器要花时间）
        if let timer = caretBlinkTimer, timer.isValid, timer.timeInterval == interval {
            timer.fireDate = Date(timeIntervalSinceNow: interval)
            return
        }
        caretBlinkTimer?.invalidate()
        caretBlinkTimer = nil
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self, !self.isPinching else { return }	// ピンチの途中は描き直さない（離したときに全部描く）
            self.caretBlinkOn.toggle()
            self.setNeedsDisplay(self.pixelAligned(self.caretRect.union(self.caretDrawRect).insetBy(dx: -1, dy: 0)))
        }
        // 性能第 6 步：少しのずれは許す（系统がほかのタイマーとまとめて起こせる。目には見えない幅）
        timer.tolerance = Self.caretBlinkTolerance
        RunLoop.main.add(timer, forMode: .common)
        caretBlinkTimer = timer
    }
    static let caretBlinkTolerance: TimeInterval = 0.03

    // MARK: - 折り返し方法（第 27 步：設定 > 折り返し方法。原版 F_TMPWRAPNOWRAP 等）

    /// 折り返さない
    @objc func wrapNone(_ sender: Any?) {
        applyWrap(.none)
    }

    /// 指定桁で折り返す（类型别设置的桁数）
    @objc func wrapSettingWidth(_ sender: Any?) {
        applyWrap(.settingWidth)
    }

    /// 右端で折り返す
    @objc func wrapWindowWidth(_ sender: Any?) {
        applyWrap(.windowWidth)
    }

    private func applyWrap(_ method: EditorWrapMethod) {
        let columns: Int
        switch method {
        case .settingWidth: columns = settings.typeWrapColumns
        case .windowWidth: columns = windowWrapColumns
        default: columns = 0
        }
        // 第 91 步：キャレット・選択（矩形も）・表示の先頭は論理の位置で保つ（原版 Command_TEXTWRAPMETHOD → ChangeLayoutParam）
        changeLayout(progress: true) { document.setWrap(method, columns: columns) }
    }

    /// 「右端で折り返す」の幅を決めるペイン：左上のペイン。原版 CEditView::OnSize の「左上隅のビューのサイズ変更時のみ処理する」、
    /// Command_TEXTWRAPMETHOD の「左側のウィンドウ幅を使用する」。前は大きさが変わったペインがそれぞれ自分の幅で折り返し直していて、
    /// 分割すると、まだ並べていない新しいペインの幅（最小の桁数）で折り返し、先頭の行がわからなくなっていた（第 8 次全面测试 D1）
    private var paneForWindowWrap: EditorTextView { windowShared.controller?.panes.first ?? self }

    /// 「右端で折り返す」的桁数：看得见的宽度减去行号的宽度
    var windowWrapColumns: Int {
        document.wrapColumns(forWidth: Int(max(0, paneForWindowWrap.visibleContentSize.width - textOriginX)))
    }

    @objc private func visibleSizeDidChange(_ notification: Notification) {
        if (enclosingScrollView as? EditorPaneScrollView)?.isTiling == true { return }	// 並べ終わってから（tile が呼ぶ）
        visibleSizeDidChange(from: nil)
    }

    /// 窗口的大小变了：「右端で折り返す」时让折り返し桁数跟着变（原版 CEditWnd::WrapWindowWidth）。
    /// top：変わる前の表示の上端（途中で AppKit が動かしているので戻す。第 8 次全面测试 D1）
    func visibleSizeDidChange(from top: CGFloat?) {
        if isPinching { return }	// ピンチの途中（ルーラーの高さが変わる）：指を離してから（finishZoomChange）
        topRowBeforeResize = top.map { rowIndex(atY: $0 + lineHeight / 2) }
        defer { topRowBeforeResize = nil }
        if settings.wrapMethod == .windowWidth && !isMiniMapRenderer && paneForWindowWrap === self
            && changeLayout({ document.setWrap(.windowWidth, columns: windowWrapColumns) }) {
            // 第 91 步：位置は changeLayout が保つ（原版 CEditWnd::WrapWindowWidth → ChangeLayoutParam）
        } else {
            // 窓口が広がったときも右端まで描く（キャレット行の下線など。frame が前の幅のままだと途中で切れる）
            if !isMiniMapRenderer {
                fitFrameToContent()
                if let top, let clip = enclosingScrollView?.contentView {
                    let y = min(top, max(0, frame.height - clip.bounds.height))
                    if abs(clip.bounds.minY - y) > 0.01 { scroll(NSPoint(x: clip.bounds.minX, y: y)) }
                }
                adjustHorizontalScroll()	// 第 5 次全面重测 NG-2：広げて横スクロールが要らなくなったら左端へ（原版 OnSize → AdjustScrollBars）
            }
            needsDisplay = true
        }
        if !isMiniMapRenderer { paneController?.paneDidResize(self) }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        NotificationCenter.default.removeObserver(self, name: NSView.frameDidChangeNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        if let clipView = enclosingScrollView?.contentView {
            clipView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(clipViewBoundsDidChange(_:)),
                                                   name: NSView.boundsDidChangeNotification, object: clipView)
            clipView.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(visibleSizeDidChange(_:)),
                                                   name: NSView.frameDidChangeNotification, object: clipView)
        }
        // 类型别设置是「右端で折り返す」时，按现在的宽度排版（分割で増えたペインは、左上のペインの折り返しのまま）
        // 1.0.2（卡死测试）：外れたとき（窓口を閉じた）は折り返し直さない：捨てる文書を全部並べ直して、大きいファイルを閉じると少し止まった
        if superview != nil, settings.wrapMethod == .windowWidth, paneForWindowWrap === self {
            _ = document.setWrap(.windowWidth, columns: windowWrapColumns)
            contentDidChange()
        }
    }

    // MARK: - 上次的位置（第 31 步：最近使ったファイル）

    /// 表示域的第一行（画面上的行。原版 EditInfo::m_nViewTopLine）
    var topVisibleRow: Int {
        guard lineHeight > 0 else { return 0 }
        return rowIndex(atY: visibleRect.minY + lineHeight / 2)
    }

    /// 打开时恢复上次的位置（原版 CMruListener::OnAfterLoad）：表示域的第一行放到最上面，再放光标。
    /// toEnd 时（上次的位置超过了现在的文件末尾）移到文件末尾
    func restoreView(caret position: EditorPosition, topRow: Int, toEnd: Bool) {
        if toEnd {
            setCaret(document.endPosition)
            return
        }
        setCaret(position)
        let top = min(max(0, topRow), displayLineCount - 1)
        scroll(NSPoint(x: visibleRect.minX, y: lineTop(top) - topMargin))
        scrollCaretToVisible()
    }

    // MARK: - 文件的拖放（第 31 步）

    /// 拖进来的东西里的文件
    static func droppedFileURLs(_ pasteboard: NSPasteboard) -> [URL] {
        (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if !Self.droppedFileURLs(sender.draggingPasteboard).isEmpty { return .copy }
        return textDraggingUpdated(sender)	// 第 72 步（差異表 22）：文字のドロップ
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        textDropPosition = nil
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        textDropPosition = nil
    }

    /// 第 72 步（差異表 35）：ファイルをドロップしたらメニュー（パス名貼り付け・ファイル名貼り付け・ファイルを開く・キャンセル）を出す
    /// （原版 CEditView::OnDropFiles）。沙盒里拖放的文件可以读写，打开后 SakuraDocument 记下书签。DropFiles.swift
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = Self.droppedFileURLs(sender.draggingPasteboard)
        guard !urls.isEmpty else { return performTextDrop(sender) }
        dropFiles(urls, at: convert(sender.draggingLocation, from: nil))
        return true
    }

    // MARK: - 键盘和鼠标

    /// 这个窗口的光标闪不闪：只有 key 窗口闪（单元测试换成别的判断）
    static var caretBlinks: (NSWindow?) -> Bool = { $0?.isKeyWindow == true }
    /// 闪烁的定时器在走吗（单元测试用）
    var isCaretBlinking: Bool { caretBlinkTimer?.isValid == true }

    /// 窗口成为 key・不再是 key：开始・停止闪烁。停的时候光标正好灭着的话让它亮
    @objc private func windowKeyStateChanged(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
        if notification.name == NSWindow.didBecomeKeyNotification {	// 第 8 次全面测试（B3）
            DispatchQueue.main.async { [weak self] in self?.refreshPointer() }
        } else {
            // ほかのタブ・窓口・App へ移った：原版 OnKillFocus はここでオートスクロール・補完・辞書 Tip を終わる。
            // macOS では窓口の中の入力先（firstResponder）はそのままなので、resignFirstResponder は来ない
            endFloatingThings()
        }
        guard window.firstResponder === self else { return }
        let wasOn = caretBlinkOn
        restartCaretBlink()
        if !wasOn { setNeedsDisplay(pixelAligned(caretRect.union(caretDrawRect).insetBy(dx: -1, dy: 0))) }
    }

    override func becomeFirstResponder() -> Bool {
        needsDisplay = true
        DispatchQueue.main.async { [weak self] in self?.restartCaretBlink() }
        paneController?.paneBecameFirstResponder(self)	// 第 60 步：分割したペインのうち作業中のもの（原版 OnSetFocus → SetActivePane）
        return true
    }

    override func resignFirstResponder() -> Bool {
        needsDisplay = true
        if autoScroll.mode != 0 { autoScrollExit() }	// 第 55 步（原版 OnKILLFOCUS）
        if hokanActive { hokanHide() }	// 第 44 步：フォーカスを失ったら補完ウィンドウを消す（原版 OnKillFocus）
        hideKeywordTip()
        commitMarkedText()	// 変換中に別のペイン・検索ボックスへ移ったら、そこで確定する（残すと、保存されず、次の変換で消える）
        caretBlinkTimer?.invalidate()
        caretBlinkTimer = nil
        return true
    }

    /// 第 44 步：マウスの動きを受ける（キーワードヘルプ：マウスが止まってから辞書 Tip を出す）
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let keywordTrackingArea { removeTrackingArea(keywordTrackingArea) }
        // .cursorUpdate はここではなくペインのスクロールビューに付ける（EditorPaneScrollView.updateTrackingAreas）
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        keywordTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        if autoScrollMouseMoved() { return }	// 第 55 步：オートスクロール中は光标の形だけ（原版 OnMOUSEMOVE）
        super.mouseMoved(with: event)
        updatePointer(event)	// 第 8 次全面测试（B3）
        restartKeywordTipTimer()
    }

    override func keyDown(with event: NSEvent) {
        // 第 34 步：原版的按键分配表里有、并且已经移植了的功能直接执行（KeyCommands、CommandTable）。
        // 输入法输入中（有未确定文字）的键全部交给输入法
        restartKeywordTipTimer()	// 第 44 步：キーを押したら辞書 Tip を消す
        // 第 55 步：キーを押したらオートスクロールを終わる（原版 HandleCommand：F_AUTOSCROLL 以外の命令）
        if autoScroll.mode != 0 && KeyCommands.command(for: event) != Self.autoScrollCode { autoScrollExit() }
        // 第 107 步：キー割り当て・補完ウィンドウ・入力メソッドの順番は KeyInput.swift の handleKeyBeforeInputMethod
        if handleKeyBeforeInputMethod(event) { return }
        // 其它交给输入法；输入法不要的键变成 insertText(_:replacementRange:) 或 doCommand(by:)
        interpretKeyEvents([event])
    }

    /// 日本語入力などの入力メソッドが文字を変換するモードか。単体テストで差し替える
    static var inputMethodActiveOverride: Bool?
    var isInputMethodActive: Bool {
        if let value = Self.inputMethodActiveOverride { return value }
        guard let source = inputContext?.selectedKeyboardInputSource else { return false }
        return Self.isConvertingInputSource(source)
    }

    /// 入力ソースの ID が変換する入力メソッドか。キーボード配列（com.apple.keylayout.ABC 等）と、
    /// 入力メソッドの英字モード（…Kotoeri.RomajiTyping.Roman、Google 日本語入力の …Japanese.Roman 等。原版の IME OFF・半角英数）は変換しない
    static func isConvertingInputSource(_ id: String) -> Bool {
        !id.hasPrefix("com.apple.keylayout.") && !id.hasSuffix(".Roman")
    }

    /// 入力メソッドが変換するモードのとき、⌘・⌃・⌥なしの文字のキー（スペース含む）は入力メソッドに渡す。
    /// 原版は IME が受け取ったキーを WM_KEYDOWN の VK_PROCESSKEY にするので、キー割り当て（アクセラレーター。
    /// 既定では Space = F_INDENT_SPACE）にならず、IME の文字（ひらがなモードのスペースは全角スペース）が入る
    func passesKeyToInputMethod(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.isDisjoint(with: [.command, .control, .option]),
              let scalar = event.charactersIgnoringModifiers?.unicodeScalars.first else { return false }
        // 制御文字（Tab・Return・Esc・Delete）と矢印・ファンクションキー（U+F700〜）は割り当てのまま
        guard scalar.value >= 0x20, scalar.value != 0x7F, !(0xF700...0xF8FF).contains(scalar.value) else { return false }
        return isInputMethodActive
    }

    /// 第 62 步：右ボタン。メニューは離したときに出す（原版 OnRBUTTONUP → 共通設定『キー割り当て』の右クリックの機能。CustomMenus.swift）
    override func rightMouseDown(with event: NSEvent) {
        rightButtonDown()
    }

    override func rightMouseUp(with event: NSEvent) {
        rightButtonUp(flags: event.modifierFlags)
    }

    /// AppKit のメニューは出さない（右ボタンを離したときに原版と同じメニューを出す）
    override func menu(for event: NSEvent) -> NSMenu? { nil }

    override func mouseUp(with event: NSEvent) {
        stopDragScroll()
        mouseSelecting = false
        mouseSelectingStopped = false
        defer { updatePointer(event) }
        // ⌃クリックは右クリック（macOS の決まり）
        if controlClickAsRight {
            controlClickAsRight = false
            rightButtonUp(flags: event.modifierFlags.subtracting(.control))
            return
        }
        if endPendingTextDrag(at: convert(event.locationInWindow, from: nil)) { return }	// 第 72 步（差異表 22）
        // ⌥クリックして動かさずに離したら、矩形選択は終わり（原版 OnLBUTTONUP：m_sSelect.IsOne() なら DisableSelectArea）
        if isBoxSelection && boxAnchor == boxEnd { clearSelection() }
        super.mouseUp(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        stopDragScroll()
        mouseSelecting = false
        mouseSelectingStopped = false
        if event.modifierFlags.contains(.control) {
            controlClickAsRight = true
            rightButtonDown()
            return
        }
        if inputContext?.handleEvent(event) == true { return }
        // 第 72 步（差異表 22）：選択範囲の中を押したらドラッグ＆ドロップの元（原版 OnLBUTTONDOWN の DragSelection）
        if beginTextDragIfNeeded(event) { return }
        let point = convert(event.locationInWindow, from: nil)
        mouseTracking = true
        defer { mouseTracking = false }
        mouseDownLocation = event.locationInWindow	// 第 8 次全面测试（D7）
        // 第 7 次全面重测（S28）：ダブルクリック・トリプルクリック・クアドラプルクリック
        if !multiClick(event.clickCount, at: point, flags: event.modifierFlags) { beginMouseSelection(at: point, flags: event.modifierFlags) }
        mouseSelecting = mouseSelectUnit != .none
    }

    /// マウスのボタンを押した位置からの選択（原版 OnLBUTTONDOWN）。selectsRow：行番号の所なら 1 行選択する
    func beginMouseSelection(at pressed: NSPoint, flags: NSEvent.ModifierFlags, selectsRow: Bool = true) {
        mouseSelectUnit = .character
        prepareMouseDown()
        // moveCaret が横にスクロールすることがあるので、行番号の所かは先に見る
        let point = pressedPoint(pressed), onLineNumber = isOnLineNumber(pressed)
        if flags.contains(.option) {
            // 矩形选择（原版 Alt+拖动）
            clearSelection()
            moveCaret(to: point)
            isBoxSelection = true
            boxAnchor = caretBoxPoint	// クリックと同じ決まり（行末より右は行末、最後の行より下は文書の終わり。原版 BeginSelectArea）
            boxEnd = boxAnchor
            boxSelectionCleared = true	// 第 83 步：動かさずに離したら選択なし（原版 OnLBUTTONUP の IsOne）
        } else if flags.contains([.shift, .command]) {
            extendSelectionByWords(to: point)	// 第 8 次全面测试（C27）
        } else if flags.contains(.shift) {
            // Shift+点击：从原来的起点（没有选择时是光标）选择到点击的位置
            modifySelection { moveCaret(to: point) }
        } else if flags.contains(.command) && !(selectsRow && onLineNumber) {
            selectClickedWord(at: point)	// C27
            selectClickedURL()
        } else {
            moveCaret(to: point)
            selectionAnchor = caret		// 拖动时从这里开始选择
            selectionAnchorLayout = caretLayoutForAnchor	// 第 78 步：行末より右をクリックしたら起点もそこ（選択にはならない）
            if selectsRow && onLineNumber {
                selectClickedRow(at: point)	// 第 7 次全面重测（S29）：行番号をクリックした
            } else {
                selectClickedURL()
            }
        }
        needsDisplay = true
    }

    /// マウスのボタンを押したときの後始末（インクリメンタルサーチ・オートスクロール・補完・変換中の文字）
    func prepareMouseDown() {
        isearchExit()	// 第 44 步：クリックでインクリメンタルサーチを抜ける（原版 OnLBUTTONDOWN）
        if autoScroll.mode != 0 { autoScrollExit() }	// 第 55 步（原版 OnLBUTTONDOWN）
        if hokanActive { hokanHide() }
        window?.makeFirstResponder(self)
        if hasMarkedText() {
            commitMarkedText()	// Return で確定したときと同じ所を通す（矩形選択の各行・上書きモード・行末より右）
        }
    }

    /// 第 72 步（差異表 24）：共通設定『編集』の「クリックでURLを選択する」（原版 OnLBUTTONDOWN の m_bSelectClickedURL）：
    /// クリックした所が URL なら URL 全体を選択する（第 7 次全面重测：コメント・文字列の中の URL も。原版 IsCurrentPositionURL）
    func selectClickedURL() {
        let clicks = NSApp.currentEvent.map { [.leftMouseDown, .leftMouseUp].contains($0.type) ? $0.clickCount : 1 } ?? 1
        guard clicks <= 1, Ini.common.bool("bSelectClickedURL"),
              caretLayoutOverride == nil, caret.line < document.lineCount else { return }
        var range = EditorRange()
        guard document.url(at: caret, range: &range) != nil else { return }
        setSelection(from: range.from, to: range.to)
        selectionBase = range	// 原版 m_sSelectBgn = sRangeB
    }

    override func mouseDragged(with event: NSEvent) {
        if controlClickAsRight { return }	// 第 62 步：⌃クリック（右クリック）
        if inputContext?.handleEvent(event) == true { return }
        if mouseSelectingStopped { return }	// 第 9 次全面测试（D80）
        if continueTextDrag(event) { return }	// 第 72 步（差異表 22）
        // 第 8 次全面测试（D7）：押した所から 2 点以内は、動かしたことにしない（原版 OnMOUSEMOVE の「遊びは 2px固定」。
        // 一度動いたら、戻ってきても動かしたことになる）
        if let down = mouseDownLocation {
            if abs(event.locationInWindow.x - down.x) <= 2 && abs(event.locationInWindow.y - down.y) <= 2 { return }
            mouseDownLocation = nil
        }
        extendSelection(toMouse: event)
        dragScrollEvent = event
        let outside = !visibleRect.contains(convert(event.locationInWindow, from: nil))
        if !outside { stopDragScroll() } else if dragScrollTimer == nil { startDragScroll() }
    }

    /// 第 8 次全面测试（B4）：選択のドラッグで窗格の外へ出て止めている間も、選択を広げながらスクロールし続ける
    /// （原版 CEditView::OnTimer：マウスが窓の外なら OnMOUSEMOVE を繰り返す。間隔は Windows の既定のキーリピートで 33 ミリ秒）
    private func startDragScroll() {
        let timer = Timer(timeInterval: Self.dragScrollInterval, repeats: true) { [weak self] timer in
            guard let self, let event = self.dragScrollEvent, self.window != nil, Self.isMouseButtonDown() else { return timer.invalidate() }
            self.extendSelection(toMouse: event)
        }
        RunLoop.main.add(timer, forMode: .common)
        dragScrollTimer = timer
    }

    private func stopDragScroll() {
        dragScrollTimer?.invalidate()
        dragScrollTimer = nil
        dragScrollEvent = nil
    }

    /// マウスの位置まで選択を広げる（見えない所ならスクロールする）
    private func extendSelection(toMouse event: NSEvent) {
        mouseTracking = true
        defer { mouseTracking = false }
        autoscroll(with: event)
        let point = convert(event.locationInWindow, from: nil)
        if mouseSelectUnit != .character {
            extendMouseSelection(to: point)	// 第 7 次全面重测（S28・S29）：単語・行の単位で選ぶ
        } else if isBoxSelection {
            // キャレットも矩形の角（行末より右のことも。原版 MoveCursorProperly）：文字の所に置くと、次の ⇧← が別の位置から始まった（D21）
            let end = boxPoint(at: point)
            extendingSelection = true
            setCaretLayout(EditorLayoutPosition(line: end.row, x: Int(end.x)))
            extendingSelection = false
            boxEnd = end
        } else {
            modifySelection { moveCaret(to: point) }	// 起点は ⇧＋移動と同じ決まり（B18）
        }
        needsDisplay = true
    }

    /// 视图坐标里的一点 → 光标。点在折り返した行的右边时，光标在这一行的末尾（不是下一行的开头）
    func moveCaret(to point: NSPoint) {
        if isBelowText(point) { return setCaret(document.endPosition) }	// B12
        let r = rowIndex(atY: point.y)
        let i = index(row: r, x: point.x)
        // 第 72 步（差異表 11）：フリーカーソルモードでは行末より右にも置ける（原版 MoveCursorToClientPoint。桁に合わせる）。
        // ドラッグ・⇧クリックで選択を広げるときも（第 8 次全面测试 C26。矩形選択は boxPoint が決める）
        let current = row(r)
        if !isBoxSelection && current.isLayoutLine && i == current.text.length && isFreeCursorMode {
            let width = Int(current.xs[current.text.length])
            let column = Int(max(0, ((point.x - textOriginX) / charWidth).rounded()))
            let x = column * Int(charWidth)
            let maxLayout = (document.viewSettings.wrapMethod == .none ? 10240 : document.viewSettings.wrapColumns) * Int(charWidth)
            if x > width && !(isWrapped(r) && r + 1 < displayLineCount) {
                setCaretLayout(EditorLayoutPosition(line: r, x: min(x, max(width, maxLayout))))
                return
            }
        }
        setCaret(position(row: r, index: i), atLineEnd: isWrapped(r) && i == row(r).text.length)
    }

    /// 矩形選択のドラッグの先（原版 OnMOUSEMOVE → MoveCursorProperly。第 8 次全面测试 D21：Windows 版の 156 回のドラッグと比べた）：
    /// 文字の上ならいちばん近い文字の境目（全角の途中には止まらない）、行末より右なら半角の桁に合わせて折り返し桁まで。
    /// 最後の行より下は最後の行（[EOF] だけの行は 0 桁目だけ）
    func boxPoint(at point: NSPoint) -> BoxPoint {
        let rows = document.layoutLineCount, column = max(0, ((point.x - textOriginX) / charWidth).rounded())
        var r = isBelowText(point) ? displayLineCount : rowIndex(atY: point.y)
        if r >= rows {
            if rows == 0 || (r == rows && displayLineCount > rows && column == 0) { return BoxPoint(row: min(r, rows), x: 0) }
            r = rows - 1
        }
        let xs = row(r).xs, width = xs[xs.count - 1]
        if point.x - textOriginX <= width { return BoxPoint(row: r, x: xs[min(index(row: r, x: point.x), xs.count - 1)]) }
        let wrap = CGFloat(document.viewSettings.wrapMethod == .none ? 10240 : document.viewSettings.wrapColumns) * charWidth
        return BoxPoint(row: r, x: max(width, min(column * charWidth, wrap)))
    }

    /// 编辑 > すべて選択（F_SELECTALL）
    override func selectAll(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        addCurrentLineToHistory()	// 原版 Command_SELECTALL（第 34 步）
        // 第 70 步（差異表 10）：キャレットは動かさない（原版 SetSelectArea だけ）
        clearSelection()
        preferredX = nil	// 原版：m_nCaretPosX_Prev = キャレットの桁（D20）
        selectionAnchor = EditorPosition(line: 0, column: 0)
        selectAllEnd = document.endPosition
        needsDisplay = true
    }

    /// Esc：取消选择和选择的锁定（原版 F_CANCEL_MODE）
    override func cancelOperation(_ sender: Any?) {
        // 第 80 步：矩形選択の解除では、フリーカーソルでなければ行末より右のキャレットを行末へ（原版 Command_CANCEL_MODE）
        let clamp = validBoxRange != nil && !isFreeCursorMode
        let selected = macroIsTextSelected != 0
        // 原版 Command_CANCEL_MODE：[EOF] だけの行なら「ファイルの最後へ」（動かないが、移動履歴に入る）
        if selected && caretLayout.line >= document.layoutLineCount { addCurrentLineToHistory() }
        clearSelection()
        if clamp, let o = caretLayoutOverride, isBeyondLineEnd(o) { setCaret(caret) }
        // 第 91 步：選択（BeginSelect の幅 0 も）があったときは、上下の移動で保つ横位置を今の位置にする（原版 m_nCaretPosX_Prev）
        if selected { preferredX = nil }
    }

    /// 输入法和 macOS 的按键把方向键、Backspace 等变成选择子。
    /// 第 107 步：有对应功能编号的选择子和按键分配走同一个入口（KeyInput.swift 的 runKeyCommand）
    override func doCommand(by selector: Selector) {
        if let code = keySelectorCode(selector) {
            if selector == #selector(deleteToEndOfParagraph(_:)) { killToLineEnd(code: code) } else { runKeyCommand(code) }
        } else if Self.newlineSelectors.contains(selector) {
            typeNewline()
        } else if let text = Self.characterSelectors[selector] {
            insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        } else {
            // 機能番号のない動き（段落の先頭・末尾への移動など。書き換えない）
            if isearch.isActive { isearchExit() }	// 第 44 步：インクリメンタルサーチを抜ける
            if hokanActive { hokanHide() }	// 原版 PreprocessCommand_hokan
            if selector == #selector(transpose(_:)) {
                transposeCharacters()
            } else if selector == #selector(yank(_:)) {
                yankKilledText()
            } else if responds(to: selector) {
                perform(selector, with: nil)
            }
        }
    }

    func replace(_ range: EditorRange, with text: String) {
        var end = EditorPosition()
        guard document.replace(range, with: text, newEnd: &end) == .success else {
            NSSound.beep()
            return
        }
        caret = end
        textChanged()
    }

    /// 上書きモードでの入力（第 34 步。原版 DelCharForOverwrite → InsertData）
    private func overwrite(_ text: String) {
        var end = EditorPosition()
        guard document.overwrite(text, at: caret, newCaret: &end) == .success else {
            NSSound.beep()
            return
        }
        caret = end
        textChanged()
    }

    /// 行末より右（フリーカーソル）への入力：空白で埋めてから入れる（原版 InsertData_CEditView）。
    /// 第 101 步（第 100 步差異表 4）：上書きモードで「改行は上書きしない」が切なら、1 字目で改行を上書きして次の行をつなげ
    /// （原版 Command_WCHAR → DelCharForOverwrite の bEol → Command_DELETE）、2 字目からはつながった文字を上書きする。取り消しは 1 回
    func insertBeyondLineEnd(_ text: String, at o: EditorLayoutPosition) -> EditorLayoutPosition {
        let string = text as NSString	// utf16 では読めないバイトが U+FFFD になる
        guard !document.insertMode, !Ini.common.bool("bNotOverWriteCRLF"), string.length > 0,
              case let first = string.character(at: 0), first != 0x0A, first != 0x0D else {
            return document.insert(text, atLayout: o)
        }
        // 1 字目（サロゲートペアは 2 単位。原版 CNativeW::GetSizeOfChar）
        let n = string.length >= 2 && UTF16.isLeadSurrogate(first) && UTF16.isTrailSurrogate(string.character(at: 1)) ? 2 : 1
        let head = string.substring(to: n)
        let rest = string.substring(from: n)
        document.beginEdit()
        defer { document.endEdit() }
        var end = document.logicPosition(of: document.insert(head, atLayout: o))
        if end.line < document.lineCount, end.column == document.lineLength(at: end.line), document.eol(ofLine: end.line) != .none {
            document.delete(EditorRange(from: end, to: EditorPosition(line: end.line + 1, column: 0)))
        }
        if !rest.isEmpty {
            var newEnd = EditorPosition()
            if document.overwrite(rest, at: end, newCaret: &newEnd) == .success { end = newEnd }
        }
        return document.layoutPosition(of: end)
    }

    /// 输入的文字放到哪里：有选择时替换选择范围，否则插在光标处（矩形选择由 insertText 另外处理）
    private var insertionRange: EditorRange {
        if let selection { return selection }
        return EditorRange(from: caret, to: caret)
    }

    // MARK: - 基本编辑（第 29 步。原版 CViewCommander_Edit.cpp、CViewCommander_Clipboard.cpp）

    /// 新视图用的剪贴板。自动界面测试时换成测试专用的（UITesting.swift）
    static var defaultPasteboard: NSPasteboard = .general
    /// 只用英文输入（自动界面测试时：日文、中文输入法打开时，测试输入的字母会变成未确定文字）
    static var romanInputOnly = false

    /// 剪贴板（单元测试时换成别的）
    var pasteboard: NSPasteboard = EditorTextView.defaultPasteboard

    /// 矩形选择的复制（原版 Windows 剪贴板的 MSDEVColumnSelect 形式）。贴付时按矩形贴付
    static let columnSelectType = NSPasteboard.PasteboardType("jp.sakura-editor.MSDEVColumnSelect")
    /// 没有选择时复制的一行（原版的 MSDEVLineSelect 形式）。贴付时贴在行首（ラインモード貼り付け）
    static let lineSelectType = NSPasteboard.PasteboardType("jp.sakura-editor.MSDEVLineSelect")

    /// 矩形选择范围（核心库的形式）。宽度 0 的矩形（几行的同一位置）也算选择，输入时每行插入
    var boxRange: EditorBoxRange? {
        guard isBoxSelection, boxAnchor != boxEnd else { return nil }
        return EditorBoxRange(top: min(boxAnchor.row, boxEnd.row), bottom: max(boxAnchor.row, boxEnd.row),
                              left: Int(min(boxAnchor.x, boxEnd.x)), right: Int(max(boxAnchor.x, boxEnd.x)))
    }

    /// 设置普通的选择范围：from 是起点，光标在 to（原版 SetSelectArea。宏、测试用）
    func setSelection(from: EditorPosition, to: EditorPosition) {
        extendingSelection = true
        setCaret(to)
        extendingSelection = false
        isBoxSelection = false
        selectionAnchor = from
        needsDisplay = true
    }

    /// 设置矩形选择（编辑之后保留选择时）
    func setBoxSelection(_ box: EditorBoxRange) {
        selectionAnchor = nil
        isBoxSelection = true
        boxSelectionCleared = false
        boxAnchor = BoxPoint(row: box.top, x: CGFloat(box.left))
        boxEnd = BoxPoint(row: box.bottom, x: CGFloat(box.right))
        needsDisplay = true
    }

    /// 排版位置 → 逻辑位置（光标用：不放在行末之后）
    func logicPosition(row r: Int, x: Int) -> EditorPosition {
        if r >= document.layoutLineCount { return document.endPosition }
        let p = document.logicPosition(of: EditorLayoutPosition(line: r, x: x))
        return EditorPosition(line: p.line, column: min(p.column, lineLength(p.line)))
    }

    /// 光标的排版位置
    var caretLayoutPosition: EditorLayoutPosition {
        let c = caretRowAndIndex
        return EditorLayoutPosition(line: c.row, x: Int(row(c.row).xs[min(c.index, row(c.row).xs.count - 1)]))
    }

    /// 几个编辑合成撤销的一步，之后光标放在 body 返回的位置
    func edit(_ body: () -> EditorPosition) {
        document.beginEdit()
        let position = body()
        document.endEdit()
        caret = EditorPosition(line: position.line, column: min(position.column, lineLength(position.line)))
        textChanged()
    }

    static func isLineDelimiter(_ c: unichar) -> Bool {
        c == 0x0D || c == 0x0A
    }

    /// 到第一个换行为止（原版 Command_INSTEXT 的矩形选择：改行までを抜き出す）。utf16 では読めないバイトが U+FFFD になるので NSString で切る
    static func firstLine(_ text: String) -> String {
        let string = text as NSString
        let end = string.rangeOfCharacter(from: CharacterSet(charactersIn: "\r\n")).location
        return end == NSNotFound ? text : string.substring(to: end)
    }

    /// 第 103 步：limit（UTF-16 の数）以内に切り詰める。サロゲートペアは分けない（原版 LimitStringLengthW）
    static func limitStringLength(_ text: String, _ limit: Int) -> String {
        let string = text as NSString
        guard string.length > limit else { return text }
        guard limit > 0 else { return "" }
        let splits = UTF16.isLeadSurrogate(string.character(at: limit - 1)) && UTF16.isTrailSurrogate(string.character(at: limit))
        return string.substring(to: splits ? limit - 1 : limit)
    }

    /// 写进剪贴板（原版 MySetClipboardData）
    /// 1.0.2：大きすぎて入らないとき（macOS は 256 MB ほどで断る）は知らせて false。クリップボードは元のまま
    @discardableResult
    func setClipboard(_ text: String, column: Bool = false, line: Bool = false, cut: Bool = false) -> Bool {
        let ok = Self.writeText(text, column: column, line: line, on: pasteboard)
        if !ok { Self.showClipboardError(cut: cut) }
        return ok
    }

    /// 文字と、矩形・行のコピーの目印を剪贴板に書く（入らなければ false で、中身は元のまま）
    static func writeText(_ text: String, column: Bool, line: Bool, on pasteboard: NSPasteboard) -> Bool {
        let contents = pasteboardContents(text)	// 第 8 次全面测试（B23）：読めないバイトがあっても空にならないように
        var types: [NSPasteboard.PasteboardType] = [.string]
        if contents.raw != nil { types.append(rawTextType) }
        if column { types.append(columnSelectType) }
        if line { types.append(lineSelectType) }
        return writeClipboard(types: types, size: clipboardSize(text) + (contents.raw?.count ?? 0), on: pasteboard) { board in
            var ok = board.setString(contents.text, forType: .string)
            if let raw = contents.raw { ok = board.setData(raw, forType: rawTextType) && ok }
            if column { ok = board.setData(Data(), forType: columnSelectType) && ok }
            if line { ok = board.setData(Data(), forType: lineSelectType) && ok }
            return ok
        }
    }

    /// UTF-8 のバイト数。limit より小さいと分かったら途中でやめて、そこまでの数＋残りの文字数を返す（limit より小さい）。
    /// 全部数えると 100 万行のコピーが 0.1 秒遅くなる
    static func clipboardSize(_ text: String, limit: Int = clipboardSizeLimitForTesting.map { $0 + 1 } ?? clipboardProbeSize) -> Int {
        let string = text as NSString
        let length = string.length
        var size = 0, index = 0
        var previous: unichar = 0
        var buffer = [unichar](repeating: 0, count: min(length, 1 << 16))
        // 残りが全部 3 バイトでも limit に届かないなら、もう数えなくていい
        while index < length, size + (length - index) * 3 >= limit {
            let count = min(buffer.count, length - index)
            string.getCharacters(&buffer, range: NSRange(location: index, length: count))
            var bytes = count
            for c in buffer[..<count] {
                // 代用対は 2 つで 4 バイト。片方だけ（文字コードで解けなかったバイト）は 3 バイト
                bytes &+= (c >= 0x80 ? 1 : 0) &+ (c >= 0x800 ? 1 : 0)
                    &- (previous & 0xFC00 == 0xD800 && c & 0xFC00 == 0xDC00 ? 2 : 0)
                previous = c
            }
            size += bytes
            index += count
        }
        return size + (length - index)
    }

    /// これより大きい内容（バイト。200 MB までは入る）は、先に別の剪贴板で入るか試す（試さずに消すと、入らなかったとき前の内容もなくなる）
    static let clipboardProbeSize = 192 << 20
    /// 単体テスト用：これより大きい内容は入らないことにする
    static var clipboardSizeLimitForTesting: Int?

    /// 1.0.2：剪贴板に書く共通の部分。大きすぎて入らないときは、剪贴板の中身を変えずに false
    static func writeClipboard(types: [NSPasteboard.PasteboardType], size: Int, on pasteboard: NSPasteboard,
                               fill: (NSPasteboard) -> Bool) -> Bool {
        if let limit = clipboardSizeLimitForTesting, size > limit { return false }
        if size >= clipboardProbeSize {
            let probe = NSPasteboard.withUniqueName()
            probe.declareTypes(types, owner: nil)
            let fits = fill(probe)
            probe.releaseGlobally()
            guard fits else { return false }
        }
        pasteboard.clearContents()
        pasteboard.declareTypes(types, owner: nil)
        return fill(pasteboard)
    }

    static func showClipboardError(cut: Bool) {
        MacroHost.showError(AboutPanel.appName, cut
            ? L10n.tr("切り取る内容が大きすぎるため、クリップボードに入れられませんでした。\n文書は変更していません。", comment: "切り取り（Mac 版）")
            : L10n.tr("コピーする内容が大きすぎるため、クリップボードに入れられませんでした。", comment: "コピー（Mac 版）"))
    }

    /// 選択範囲（矩形も）を切り取る前に剪贴板へ。入らなければ false（呼ぶ側は何も消さない）
    func copySelectionForCut() -> Bool {
        if let box = validBoxRange { return setClipboard(document.boxText(box), column: true, cut: true) }
        if let selection {
            if isTooLargeToCopy(selection) {
                Self.showClipboardError(cut: true)
                return false
            }
            return setClipboard(document.copyText(in: selection), cut: true)
        }
        return false
    }

    /// macOS の剪贴板が断る大きさ（UTF-8 のバイト数）。2026-12-26 に量った：これより 1 バイト小さければ入り、これからは入らない
    static let clipboardRefusedSize = 256 << 20
    /// この macOS も本当に断るか。版によって違うかもしれないので、別の剪贴板で 1 回だけ試す（断るときはすぐ返ってくる）
    static let refusesClipboardSize: Bool = {
        let probe = NSPasteboard.withUniqueName()
        defer { probe.releaseGlobally() }
        probe.declareTypes([.string], owner: nil)
        return !probe.setData(Data(count: clipboardRefusedSize), forType: .string)
    }()

    /// 選択範囲の文字が多すぎて、クリップボードに入らないと分かっているか。取り出す前に、行のデータのまま UTF-8 のバイト数を数えて調べる
    /// （500 万行を取り出してから断られると、2 秒近く待たせて 1.5 GB 使う）。
    /// 数えるのは少なめ（初めと終わりの行・CRLF の LF は入れない）なので、true なら必ず入らない。ぎりぎりのときは false：
    /// 前と同じように、取り出した後に writeClipboard が試す
    func isTooLargeToCopy(_ selection: EditorRange) -> Bool {
        if let limit = Self.clipboardSizeLimitForTesting { return document.copyText(in: selection, reaches: limit + 1) }
        return document.copyText(in: selection, reaches: Self.clipboardRefusedSize) && Self.refusesClipboardSize
    }

    /// 切り取りの削除の部分
    func deleteSelectionForCut() {
        if let box = validBoxRange {
            deleteBoxSelection(box)	// 第 83 步
        } else if let selection {
            deleteSelected(selection)
        }
    }

    /// 剪贴板里的文字
    var clipboardText: String? {
        guard let text = pasteboardText, !text.isEmpty else { return nil }
        return text
    }

    /// 編集 > コピー（F_COPY）。没有选择时复制光标所在的一行（「選択なしでコピーを可能にする」）
    @objc func copy(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        let settings = document.editSettings
        if let box = validBoxRange {	// 第 83 步：点の矩形選択（解除されていない）も選択あり
            guard setClipboard(document.boxText(box), column: true) else { return }
        } else if let selection {
            if isTooLargeToCopy(selection) { return Self.showClipboardError(cut: false) }
            guard setClipboard(document.copyText(in: selection)) else { return }
        } else if macroIsTextSelected != 0 {
            guard setClipboard("") else { return }	// 第 8 次全面测试（D20）：文字のない選択（原版は空の文字列。カーソル行ではない）
        } else {
            guard settings.copyWithoutSelection else { return }
            let text = document.copyText(ofLayoutLine: caretRowAndIndex.row)
            if !text.isEmpty { setClipboard(text, line: settings.lineModePaste) }
            selectingLock = false
            return
        }
        selectingLock = false	// 第 8 次全面测试（B19）：選択のロックは解く（原版 Command_COPY。ほかのコピーと同じ）
        if settings.clearSelectionAfterCopy {	// コピーしたら選択解除（上下で保つ横位置も今の位置に。原版 DisableSelectArea）
            clearSelection()
            preferredX = nil
        }
    }

    /// 編集 > 切り取り（F_CUT）。没有选择时切り取り光标所在的一行（原版 Command_CUT_LINE）
    @objc func cut(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        let settings = document.editSettings
        if validBoxRange != nil || selection != nil {
            guard copySelectionForCut() else { return }	// 1.0.2：剪贴板に入らなかったら消さない
            deleteSelectionForCut()
        } else if deleteEmptyLayoutSelection(cut: true) {
            return	// 第 80 步：行末より右だけの選択（code-review）
        } else if isEmptySelectionValid {
            // 第 8 次全面测试（D20）：幅 0 の選択。前は選択なしとして、カーソル行を切り取っていた
            if setClipboard("", cut: true) { deleteEmptyLockedSelection() }
        } else {
            guard settings.copyWithoutSelection else { return }
            let position = caretLayout	// 第 78 步：行末より右のキャレットの桁のまま（原版 Command_DELETE_LINE の LineColumnToIndex2）
            let text = document.copyText(ofLayoutLine: position.line)
            guard !text.isEmpty else {
                NSSound.beep()
                return
            }
            guard setClipboard(text, line: settings.lineModePaste, cut: true) else { return }
            deleteLayoutLineKeepingCaret(position)
        }
    }

    /// 編集 > 貼り付け（F_PASTE）。矩形复制的文字按矩形贴付，一行复制的文字贴在行首
    @objc func paste(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        // 第 103 步：空の文字列も貼り付ける（原版 MyGetClipboardData はテキストがあれば空でも成功し、Command_INSTEXT で取り消しの 1 歩・変更あり）
        guard var text = pasteboardText else {
            NSSound.beep()
            return
        }
        let settings = document.editSettings
        // マクロの引数（原版 Command_PASTE の option）：1・2 改行コード変換、4・8 ラインモード、16・32 矩形の有効・無効。なければ共通設定
        let option = (sender as? CommandSender)?.option ?? 0
        func enabled(_ setting: Bool, _ on: Int) -> Bool { option & on != 0 || setting && option & (on << 1) == 0 }
        let types = pasteboard.types ?? []
        // 矩形コピーのテキストは常に矩形貼り付け
        if enabled(settings.autoColumnPaste, 16) && types.contains(Self.columnSelectType) {
            pasteBoxText(text)
            return
        }
        // 行コピーのテキストで末尾が改行になっていなければ改行を追加する
        let linePaste = enabled(settings.lineModePaste, 4) && types.contains(Self.lineSelectType)
        if linePaste, let last = text.utf16.last, !Self.isLineDelimiter(last) {
            text = (text as NSString).appending(EditorCore.text(ofEol: document.newLineEol))	// += では読めないバイトが U+FFFD になる
        }
        if enabled(settings.convertEolOnPaste, 1) {
            text = document.convertEolToNewLine(text)
        }
        if text.isEmpty {
            macroInsertText("", recordEmpty: true)	// 第 103 步
            return
        }
        insertClipboardText(text, linePaste: linePaste)
    }

    /// 編集 > 矩形貼り付け（F_PASTEBOX）：剪贴板的文字每行贴在同一横向位置
    @objc func pasteAsBox(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        guard let text = clipboardText else {
            NSSound.beep()
            return
        }
        pasteBoxText(text)
    }

    /// 第 65 步：矩形テキスト挿入（マクロ InsBoxText。原版 Command_INSBOXTEXT → Command_PASTEBOX）
    func insertBoxText(_ text: String) {
        guard !hasMarkedText() else { return }
        pasteBoxText(text)
    }

    /// 原版 Command_PASTEBOX：先删除选择范围，从光标的位置矩形贴付，光标留在开始的位置
    private func pasteBoxText(_ text: String) {
        let box = validBoxRange
        let selected = selection
        // 第 78 步：選択がなければ TAB の途中・行末より右のキャレットもそのレイアウト位置から貼り付け、
        // キャレットもそこに残す（原版 Command_PASTEBOX は GetCaretLayoutPos をそのまま使う）。
        // 第 83 步：矩形選択は DeleteData（deleteBoxSelection）のあとのキャレットから。最後にキャレットを貼り付けた先頭へ戻し、
        // やり直したときもそこ（原版の最後の CMoveCaretOpe）
        var at = caretLayout
        document.beginEdit()
        if let box {
            deleteBoxSelection(box)
            at = caretLayout
        } else if let selected {
            document.delete(selected)
            at = document.layoutPosition(of: selected.from)
        }
        document.pasteBox(text, at: at)
        finishBoxCommand(caretAt: at)
        document.endEdit()
    }

    /// 原版 Command_INSTEXT → Command_INDENT：矩形選択の各行に text の最初の行を入れる。最初の行が空なら何も入れず、選択もそのまま
    /// （原版 Command_INDENT は 0 文字なら何もしない。変更ありにはなる。第 8 次全面测试 D20）
    func insertFirstLine(of text: String, into box: EditorBoxRange) {
        let line = Self.firstLine(text)
        guard !line.isEmpty else {
            document.markModified()
            notifyModifiedOnly()
            return
        }
        indentBox(box, text: line, kind: .none)
    }

    /// 原版 Command_INSTEXT：矩形选择时每行插入第一行，普通选择时替换。
    /// ラインモード貼り付け时贴在光标所在排版行的行首，光标回到原来的位置
    func insertClipboardText(_ text: String, linePaste: Bool) {
        if let box = boxRange {
            insertFirstLine(of: text, into: box)
            return
        }
        guard linePaste else {
            insertClipboardTextBody(text, linePaste: false)
            return
        }
        // 第 85 步：ラインモード貼り付けは最後にキャレット位置（原版 Command_INSTEXT の 2 つ目の CMoveCaretOpe）。
        // やり直すと元の桁（貼り付けた行の次の行）
        document.beginEdit()
        insertClipboardTextBody(text, linePaste: true)
        document.appendMoveCaret(caretLogicRaw)
        document.endEdit()
    }

    private func insertClipboardTextBody(_ text: String, linePaste: Bool) {
        if !linePaste { collapseEmptyLayoutSelection() }	// C26
        // 第 78 步：行末より右のキャレット（フリーカーソル）では空白で埋めてから貼り付け（原版 Command_INSTEXT → InsertData_CEditView）
        if !linePaste, selection == nil, let o = caretLayoutOverride, isBeyondLineEnd(o) {
            let end = document.insert(text, atLayout: o)
            textChanged()
            setCaretLayout(end)
            return
        }
        // 第 80 步：行末より右のキャレットでのラインモード貼り付け：行頭に貼り付けて、キャレットはロジック位置の桁のまま
        // （原版 Command_INSTEXT：LogicToLayout(元のロジック位置 + 行の差)。行末より右に残る）。取り消したら元のロジック位置
        if linePaste, selection == nil, let o = caretLayoutOverride, isBeyondLineEnd(o) {
            let raw = caretLogicRaw
            let lineTop = position(row: caretRowAndIndex.row, index: 0)
            let delta = raw.column - lineTop.column
            var target = EditorPosition()
            edit {
                document.appendMoveCaret(raw)
                var end = EditorPosition()
                document.replace(EditorRange(from: lineTop, to: lineTop), with: text, newEnd: &end)
                target = EditorPosition(line: end.line, column: end.column + delta)
                return target
            }
            if target.line < lineCount, target.column > lineLength(target.line) { setCaretLayout(document.layoutPosition(of: target)) }
            return
        }
        let selected = selection
        let start = caret
        edit {
            var at = start
            if let selected {
                if !linePaste {
                    var end = EditorPosition()
                    document.replace(selected, with: text, newEnd: &end)
                    return end
                }
                // 行コピーの貼り付けでは選択範囲は削除（後で行頭に貼り付ける）
                document.delete(selected)
                at = selected.from
            }
            var end = EditorPosition()
            if linePaste {
                // 挿入ポイント（折り返し単位行頭）に貼り付けて、元の位置へカーソルを戻す
                let lineTop = position(row: rowAndIndex(of: at).row, index: 0)
                let delta = at.column - lineTop.column
                document.replace(EditorRange(from: lineTop, to: lineTop), with: text, newEnd: &end)
                return EditorPosition(line: end.line, column: end.column + delta)
            }
            document.replace(EditorRange(from: at, to: at), with: text, newEnd: &end)
            return end
        }
    }

    /// 矩形选择中的输入、TAB（原版 Command_INDENT）：每行插入，之后矩形往右移
    func indentBox(_ box: EditorBoxRange, text: String, kind: EditorIndentKind) {
        var newCaret = caret
        var newBox = box
        // 第 72 步（差異表 23）：共通設定『編集』の「矩形入力で選択範囲を削除する」：上書きモードなら先に矩形の中を消す
        // （原版 Command_INDENT の m_bOverWriteBoxDelete。範囲はそのまま）
        let deleteFirst = !document.insertMode && Ini.common.bool("bOverWriteBoxDelete")
        // 第 83 步：キャレットは新しい矩形の左上のレイアウト位置（行末より右・文字の途中でもそのまま。原版 MoveCursor( rcSel.GetFrom() )）
        document.beginEdit()
        if deleteFirst {
            // 第 101 步（第 100 步差異表 7）：取り消したらキャレットは命令の前の位置（原版 DeleteData の矩形：先に CMoveCaretOpe を足す。幅 0 の矩形で何も消さなくても）
            document.appendMoveCaret(caret)
            _ = document.deleteBox(box)
        }
        newBox = document.indentBox(box, text: text, kind: kind, caret: &newCaret)
        finishBoxCommand(caretAt: EditorLayoutPosition(line: newBox.top, x: newBox.left))	// 第 78 步：やり直したらここへ（原版 Command_INDENT の最後の CMoveCaretOpe）
        document.endEdit()
        setBoxSelection(newBox)
    }

    /// 普通选择的范围，用排版的位置（原版 GetSelect()）。没有选择・矩形选择时 nil。
    /// 第 8 次全面测试（C26）：フリーカーソルで起点・キャレットが行末より右にあるとき、selection ではその位置が次の行の頭になる。
    /// 行を数えるときはレイアウト位置のまま（前は 1 行だけの選択に見えて、選んだ文字が TAB に置き換わっていた）。
    /// 折り返した行の行末・見つけた改行の後・文書の外の終わり（逆インデントのあと）も、次の行の頭ではなくその位置（macroLayoutSelection）
    var selectionLayoutRange: (from: EditorLayoutPosition, to: EditorLayoutPosition)? {
        guard !isBoxSelection, macroIsTextSelected != 0 else { return nil }
        var (from, to) = macroLayoutSelection
        guard from.line != to.line || from.x != to.x else { return nil }
        if to.line < from.line || (to.line == from.line && to.x < from.x) { swap(&from, &to) }	// 置換のあとは逆向きのこともある
        return (from, to)
    }

    /// 普通选择的多行范围：排版行 top～bottom（不包括 bottom）。终点在行首时不包括那一行（原版相同）。没有选择时 nil
    /// 幅 0 の選択（isEmptySelectionValid）はカーソル行（原版 Command_UNINDENT はその行を逆インデントする。D20）
    func selectedRows() -> (top: Int, bottom: Int, isMultiple: Bool)? {
        guard let (from, to) = selectionLayoutRange ?? (isEmptySelectionValid ? (caretLayout, caretLayout) : nil) else { return nil }
        return (from.line, to.x > 0 ? to.line + 1 : to.line, from.line != to.line)
    }

    /// 第 8 次全面测试（C26）：行末より右だけの選択（消す文字がない）に入力する：原版は選択範囲を消す代わりに、その左端へ動いて入れる
    /// （DeleteData の IsEmptyArea）。前はキャレットの所に入り、文字の前の空白が多かった
    func collapseEmptyLayoutSelection() {
        guard selection == nil, let (from, to) = selectionLayoutRange, from.line == to.line, isEmptyArea(from) else { return }
        clearSelection()
        setCaretLayout(from)
    }

    /// 第 78 步：選択した行のインデント・逆インデント。やり直したときもカーソルは終点（原版 Command_INDENT・Command_UNINDENT の最後の CMoveCaretOpe）。
    /// 何も変えなかったら false
    @discardableResult
    func indentRows(top: Int, _ body: () -> Int) -> Bool {
        let changeCount = document.changeCount
        document.beginEdit()
        let bottom = body()
        selectRows(top: top, bottom: bottom)
        let changed = document.changeCount != changeCount
        if changed { document.appendMoveCaret(caret) }
        document.endEdit()
        return changed
    }

    /// 缩进之后选择整行（原版：行頭から行頭まで、カーソルは終点）
    func selectRows(top: Int, bottom: Int) {
        let anchor = logicPosition(row: top, x: 0)
        caret = logicPosition(row: bottom, x: 0)
        textChanged()
        selectionAnchor = anchor
        // 折り返しの字下げがある行でも、選択の始めの桁は 0（原版 sSelectOld）
        if (row(top).xs.first ?? 0) != 0 { selectionAnchorLayout = EditorLayoutPosition(line: top, x: 0) }
        if top == bottom { emptySelectionKept = true }	// 幅 0 の選択（⇧↑ が動けなかったあとなど）はそのまま（原版 Command_UNINDENT）
        // 第 65 步：選択の終わりが最後の行の次の行の先頭（文書の外）のとき、原版は選択範囲をそのまま持ち、カーソルだけ文書の終わりに収める
        // （Command_INDENT・Command_UNINDENT の GetSelect() = sSelectOld）。マクロの GetSelectLineTo・GetSelectColmTo はその位置を返す
        // 終わりの行に折り返しの字下げがあるときも、桁は 0 のまま
        if !Self.same(anchor, caret), bottom >= document.layoutLineCount || row(bottom).xs.first != 0 {
            selectionEndBeyondText = (anchor: anchor, caret: caret, to: EditorLayoutPosition(line: bottom, x: 0))
        }
        needsDisplay = true
    }

    /// 第 65 步：文書の外の選択の終わり（selectRows）。カーソル・選択の起点が変わったら使わない
    var macroSelectionEndBeyondText: EditorLayoutPosition? {
        guard let beyond = selectionEndBeyondText, let anchor = selectionAnchor, !isBoxSelection,
              Self.same(anchor, beyond.anchor), Self.same(caret, beyond.caret) else { return nil }
        return beyond.to
    }

    /// Enter（原版 Command_WCHAR の改行）：选择范围删除后，插入输入用的换行符和オートインデント
    override func insertNewline(_ sender: Any?) {
        // 第 43 步：Grep の窓口ではタグジャンプ（共通設定「エンターキーでタグジャンプ」。Ctrl+Enter は閉じてタグジャンプ。原版 TranslateCommand_grep）
        if isGrepMode && Ini.common.bool("bGTJW_RETURN") {
            tagJump(close: NSApp.currentEvent?.modifierFlags.contains(.control) == true)
            return
        }
        collapseEmptyLayoutSelection()	// C26
        // 第 83 步：矩形選択は先に DeleteData（deleteBoxSelection：左上が行末より右ならキャレットはそこ）、それから改行（原版 Command_WCHAR）
        if let box = validBoxRange {
            document.beginEdit()
            deleteBoxSelection(box)
            insertNewline(sender)
            document.endEdit()
            return
        }
        let selected = selection
        let start = caret
        // 第 80 步：行末より右のキャレットでは空白で埋めてから改行（原版 Command_WCHAR → InsertData_CEditView）。
        // 新しい行のインデントは埋める前の行で決める（埋めた空白はインデントにしない）
        if selected == nil, let o = caretLayoutOverride, isBeyondLineEnd(o) {
            inputWithSmartIndent(0x0D) {
                let indent = document.autoIndentText(at: start)
                let at = document.logicPosition(of: document.insert("", atLayout: o))
                var end = EditorPosition()
                document.replace(EditorRange(from: at, to: at), with: EditorCore.text(ofEol: document.newLineEol) + indent, newEnd: &end)
                return end
            }
            return
        }
        inputWithSmartIndent(0x0D) {
            var at = start
            if let selected {
                document.delete(selected)
                at = selected.from
            }
            let text = EditorCore.text(ofEol: document.newLineEol) + document.autoIndentText(at: at)
            var end = EditorPosition()
            document.replace(EditorRange(from: at, to: at), with: text, newEnd: &end)
            return end
        }
    }

    /// 第 72 步（差異表 9・12）：文字入力（原版 Command_WCHAR）の後半。入れた後にスマートインデント（C/C++）、
    /// 改行なら「改行時に末尾の空白を削除」。「キー入力とインデントを別のアンドゥバッファにする」ときは入力とインデントを別の 1 歩にする
    /// insert が nil を返したとき（入力に失敗）はスマートインデントもしない（code-review）
    func inputWithSmartIndent(_ character: unichar, insert: () -> EditorPosition?) {
        let settings = document.editSettings
        let isNewline = character == 0x0D || character == 0x0A
        let smart = settings.smartIndentCpp && (isNewline || Self.smartIndentCharacters.contains(character))
        let rtrim = isNewline && settings.rtrimPrevLine
        guard smart || rtrim else {
            edit { insert() ?? caret }
            return
        }
        let after: (EditorPosition) -> EditorPosition = { [self] end in
            var position = end
            if smart {
                var adjusted = EditorPosition()
                if document.smartIndentCpp(at: position, character: isNewline ? 0x0D : character, newCaret: &adjusted) {
                    position = adjusted
                }
            }
            if rtrim { _ = document.rtrimPrevLine(at: position) }
            return position
        }
        if smart && settings.smartIndentUndoSeparate {
            var inserted = true
            edit {
                guard let end = insert() else { inserted = false; return caret }
                return end
            }
            guard inserted else { return }
            let end = caret
            edit { after(end) }
        } else {
            edit {
                guard let end = insert() else { return caret }
                return after(end)
            }
        }
    }

    /// スマートインデントのきっかけになる文字（原版 SmartIndent_CPP の「:{}()」）
    static let smartIndentCharacters: Set<unichar> = Set(":{}()".utf16)

    /// 一文字の入力がスマートインデントのきっかけ（C/C++ のスマートインデントが有効で「:{}()」の一文字）ならその文字
    func smartIndentCharacter(_ text: String) -> unichar? {
        let utf16 = Array(text.utf16)
        guard utf16.count == 1, Self.smartIndentCharacters.contains(utf16[0]), document.editSettings.smartIndentCpp else { return nil }
        return utf16[0]
    }

    /// TAB（原版 F_INDENT_TAB）：多行选择时每行行首插入 TAB，矩形选择时每行插入，
    /// 否则与输入 TAB 相同（「スペースの挿入」时插入到下一个 TAB 位置的空白）
    override func insertTab(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        if let box = boxRange {
            if box.left == box.right {
                // 宽度 0 时右端扩展到最大，不插入（原版 Command_INDENT ver1）
                setBoxSelection(document.indentBox(box, text: "\t", kind: .tab, caret: nil))
                return
            }
            indentBox(box, text: "\t", kind: .tab)
            return
        }
        // 通常選択(複数行)：排版上不在同一行时
        if let rows = selectedRows(), rows.isMultiple {
            indentRows(top: rows.top) { document.indentLines(from: rows.top, to: rows.bottom, text: document.tabText(at: 0)) }
            return
        }
        collapseEmptyLayoutSelection()	// C26
        // 第 8 次全面测试（D19）：上書きモードで選択がなければ、次の 1 字を消してから入れる（原版 Command_INDENT → Command_WCHAR。
        // 「スペースの挿入」でも消すのは 1 字：DelCharForOverwrite( TAB )）
        let overwrites = shouldOverwrite(replacementRange: NSRange(location: NSNotFound, length: 0)) && macroIsTextSelected == 0
        // 第 76 步：行末より右のキャレット（矩形選択の開始後のマクロ MoveCursor 等）では空白で埋めてから TAB（原版 Command_WCHAR → InsertData_CEditView）
        if selection == nil, let o = caretLayoutOverride, isBeyondLineEnd(o) {
            let text = document.tabText(at: o.x)
            var end: EditorLayoutPosition
            if overwrites {
                document.beginEdit()
                end = insertBeyondLineEnd("\t", at: o)
                let to = document.logicPosition(of: end)
                var newEnd = to
                replaceTypedTab(EditorRange(from: EditorPosition(line: to.line, column: to.column - 1), to: to), with: text, newEnd: &newEnd)
                end = document.layoutPosition(of: newEnd)
                document.endEdit()
            } else {
                end = document.insert(text, atLayout: o)
            }
            textChanged()
            setCaretLayout(end)
            return
        }
        let selected = selection
        let start = caret
        edit {
            var at = start
            if let selected {
                document.delete(selected)
                at = selected.from
            }
            var end = EditorPosition()
            let text = document.tabText(at: document.layoutPosition(of: at).x)
            if overwrites {
                guard document.overwrite("\t", at: at, newCaret: &end) == .success else {
                    NSSound.beep()
                    return at
                }
                replaceTypedTab(EditorRange(from: at, to: end), with: text, newEnd: &end)
                return end
            }
            document.replace(EditorRange(from: at, to: at), with: text, newEnd: &end)
            return end
        }
    }

    /// 上書きで入れた TAB を「スペースの挿入」の空白に換える（TAB のままなら何もしない）
    private func replaceTypedTab(_ range: EditorRange, with text: String, newEnd: inout EditorPosition) {
        if text != "\t" { document.replace(range, with: text, newEnd: &newEnd) }
    }

    /// Shift+TAB（原版 F_UNINDENT_TAB）：选择范围的每行删除行首的一个 TAB（或 TAB 幅以内的空白）。
    /// 没有选择时与原版相同，当作 TAB 输入；矩形选择时不能执行
    override func insertBacktab(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        unindent(character: 0x09)	// 第 56 步：逆SPACEインデントと共通（LineEditCommands.swift）。選択なしは「★逆インデントは選択時のみ」
    }

    /// BackSpace（F_DELETE_BACK）：有选择时删除选择范围，否则删除光标前的一个字
    override func deleteBackward(_ sender: Any?) {
        defer { hokanPostprocess() }	// 第 44 步：補完ウィンドウが出ていれば候補を出し直す
        if let box = validBoxRange {
            deleteBoxSelection(box)	// 第 83 步
            return
        }
        if let selection {
            deleteSelected(selection)
            return
        }
        if deleteEmptyLayoutSelection(cut: false) { return }	// 第 80 步：行末より右だけの選択は消す文字がない（原版 DeleteData。code-review）
        if deleteEmptyLockedSelection() { return }	// 第 103 步
        isBoxSelection = false	// 起点に戻って選択がない矩形選択はここで終わり（原版 Command_DELETE_BACK → Command_LEFT の SetBoxSelect(false)）
        // 第 78 步：行末より右のキャレットでは消さずに左へ 1 桁（原版 Command_DELETE_BACK：Command_LEFT のあと、行末より右だったなら削除しない）
        if let o = caretLayoutOverride, isBeyondLineEnd(o) {
            layoutLeft(box: false)
            return
        }
        // 第 80 步：TAB・全角の途中のキャレットでは、その文字の先頭へ戻ってその文字を消す
        // （原版 Command_DELETE_BACK：Command_LEFT のあと、行の中なら CMoveCaretOpe(前の位置) と DeleteData）
        if caretLayoutOverride != nil {
            let oldRaw = caretLogicRaw
            layoutLeft(box: false)
            guard caretLayoutOverride == nil, caret.line < lineCount, caret.column < lineLength(caret.line) else { return }
            let at = caret
            let end = EditorPosition(line: at.line, column: NSMaxRange(composedCharacterRange(line: at.line, at: at.column)))
            edit {
                document.appendMoveCaret(oldRaw)
                document.delete(EditorRange(from: at, to: end))
                return at
            }
            return
        }
        let start: EditorPosition
        if caret.column > 0 {
            start = EditorPosition(line: caret.line, column: composedCharacterRange(line: caret.line, at: caret.column - 1).location)
        } else if caret.line > 0 {
            start = EditorPosition(line: caret.line - 1, column: lineLength(caret.line - 1))
        } else {
            return
        }
        replace(EditorRange(from: start, to: caret), with: "")
    }

    /// Delete（F_DELETE）：有选择时删除选择范围，否则删除光标处的一个字（行末时与下一行连接）
    override func deleteForward(_ sender: Any?) {
        if let box = validBoxRange {
            deleteBoxSelection(box)	// 第 83 步
            return
        }
        if let selection {
            deleteSelected(selection)
            return
        }
        if deleteEmptyLayoutSelection(cut: false) { return }	// 第 80 步：行末より右だけの選択は消す文字がない（原版 DeleteData。code-review）
        if deleteEmptyLockedSelection() { return }	// 第 103 步
        // 第 78 步：行末より右のキャレットでは空白で埋めてから改行を消す（原版 Command_DELETE → DeleteData）。
        // 第 80 步：改行のない行（最後の行・折り返し）では空白で埋めるだけ。折り返しで次の行があればその先頭の文字を消す
        if let o = caretLayoutOverride, isBeyondLineEnd(o) {
            guard o.line < document.layoutLineCount else { return }
            let hasEol = row(o.line).eol != .none
            let hasNext = o.line + 1 < document.layoutLineCount
            edit {
                let padded = document.logicPosition(of: document.insert("", atLayout: o))
                if hasEol {
                    document.delete(EditorRange(from: padded, to: EditorPosition(line: padded.line + 1, column: 0)))
                } else if hasNext, padded.column < lineLength(padded.line) {
                    let end = EditorPosition(line: padded.line, column: NSMaxRange(composedCharacterRange(line: padded.line, at: padded.column)))
                    document.delete(EditorRange(from: padded, to: end))
                }
                return padded
            }
            return
        }
        // 文字の途中（正字だけに一致した検索の後等）なら、その文字の後ろから（原版：レイアウト位置にすると文字の後ろになる）
        var start = caret
        if start.column < lineLength(start.line) {
            let character = composedCharacterRange(line: start.line, at: start.column)
            if character.location < start.column { start.column = NSMaxRange(character) }
        }
        let end: EditorPosition
        if start.column < lineLength(start.line) {
            end = EditorPosition(line: start.line, column: NSMaxRange(composedCharacterRange(line: start.line, at: start.column)))
        } else if start.line < document.endPosition.line {
            end = EditorPosition(line: start.line + 1, column: 0)
        } else {
            return
        }
        replace(EditorRange(from: start, to: end), with: "")
    }

    /// 編集 > 削除（F_DELETE）
    @objc func delete(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        deleteForward(sender)
    }

    /// 編集 > カーソル前を削除（F_DELETE_BACK）
    @objc func deleteBack(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        deleteBackward(sender)
    }

    /// 編集 > 高度な操作 > TABインデント（F_INDENT_TAB）
    @objc func indentTab(_ sender: Any?) { insertTab(sender) }

    /// 編集 > 高度な操作 > 逆TABインデント（F_UNINDENT_TAB）
    @objc func unindentTab(_ sender: Any?) { insertBacktab(sender) }

    /// 原版 Command_LEFT / Command_RIGHT：有选择时这一次只取消选择（Command_CANCEL_MODE），
    /// 光标移到选择范围的开头（←）或末尾（→）。Shift+方向键扩展选择时不取消
    func cancelSelectionBeforeMove(toEnd: Bool) -> Bool {
        guard !extendingSelection else { return false }
        var target: EditorLayoutPosition
        if let range = selectionLayoutRange {
            // 文字のない所だけの選択（行末より右・TAB の中）でも、その端へ。見つけた改行だけは、改行の後ではなく次の行の頭へ
            target = toEnd ? range.to : range.from
            if toEnd, let selection, macroSelectionEndBeyondText != nil { target = document.layoutPosition(of: selection.to) }
        } else if let box = validBoxRange {
            // 矩形選択：← は左上、→ は右下の角へ（フリーカーソルでなければ行末まで）。前はキャレットが動かなかった
            target = EditorLayoutPosition(line: toEnd ? box.bottom : box.top, x: toEnd ? box.right : box.left)
            if !isFreeCursorMode, target.line < document.layoutLineCount { target.x = min(target.x, Int(row(target.line).xs.last ?? 0)) }
        } else {
            return false
        }
        // 原版：行き先が [EOF] だけの行なら「ファイルの最後へ」なので、移動履歴に今の位置が入る
        if target.line >= document.layoutLineCount { addCurrentLineToHistory() }
        clearSelection()
        setCaretLayout(target)
        return true
    }

    // 第 34 步：光标移动的命令按原版的形式整理在 CursorCommands.swift。
    // macOS 的按键（方向键、⌥←、⌘↑ 等）经过 interpretKeyEvents 来到这里的 NSResponder 的方法，执行同样的命令
    override func moveLeft(_ sender: Any?) { cursorCommand(.left, .normal) }
    override func moveRight(_ sender: Any?) { cursorCommand(.right, .normal) }
    override func moveUp(_ sender: Any?) { cursorCommand(.up, .normal) }
    override func moveDown(_ sender: Any?) { cursorCommand(.down, .normal) }
    /// 行首、行末是排版行的开头、末尾（与原版相同，折り返した行里就在这一段里）
    override func moveToBeginningOfLine(_ sender: Any?) { cursorCommand(.lineTop, .normal) }
    override func moveToEndOfLine(_ sender: Any?) { cursorCommand(.lineEnd, .normal) }
    override func moveToBeginningOfDocument(_ sender: Any?) { cursorCommand(.fileTop, .normal) }
    override func moveToEndOfDocument(_ sender: Any?) { cursorCommand(.fileEnd, .normal) }
    override func moveToLeftEndOfLine(_ sender: Any?) { cursorCommand(.lineTop, .normal) }
    override func moveToRightEndOfLine(_ sender: Any?) { cursorCommand(.lineEnd, .normal) }
    override func moveWordLeft(_ sender: Any?) { cursorCommand(.wordLeft, .normal) }
    override func moveWordRight(_ sender: Any?) { cursorCommand(.wordRight, .normal) }
    override func moveWordBackward(_ sender: Any?) { cursorCommand(.wordLeft, .normal) }
    override func moveWordForward(_ sender: Any?) { cursorCommand(.wordRight, .normal) }
    override func moveParagraphBackwardAndModifySelection(_ sender: Any?) { cursorCommand(.prevParagraph, .select) }
    override func moveParagraphForwardAndModifySelection(_ sender: Any?) { cursorCommand(.nextParagraph, .select) }
    override func moveToBeginningOfParagraph(_ sender: Any?) { cursorCommand(.logicalLineTop, .normal) }
    override func moveToEndOfParagraph(_ sender: Any?) { cursorCommand(.logicalLineEnd, .normal) }
    override func pageUp(_ sender: Any?) { cursorCommand(.pageUp, .normal) }
    override func pageDown(_ sender: Any?) { cursorCommand(.pageDown, .normal) }
    // 第 8 次全面测试（B2）：PageUp・PageDown・Home・End・⌃B・⌃F の選択子
    override func scrollPageUp(_ sender: Any?) { cursorCommand(.pageUp, .normal) }
    override func scrollPageDown(_ sender: Any?) { cursorCommand(.pageDown, .normal) }
    override func scrollToBeginningOfDocument(_ sender: Any?) { cursorCommand(.lineTop, .normal) }
    override func scrollToEndOfDocument(_ sender: Any?) { cursorCommand(.lineEnd, .normal) }
    override func moveBackward(_ sender: Any?) { cursorCommand(.left, .normal) }
    override func moveForward(_ sender: Any?) { cursorCommand(.right, .normal) }

    // Shift+移动：扩展选择范围（原版 F_LEFT_SEL 等）
    override func moveLeftAndModifySelection(_ sender: Any?) { cursorCommand(.left, .select) }
    override func moveRightAndModifySelection(_ sender: Any?) { cursorCommand(.right, .select) }
    override func moveBackwardAndModifySelection(_ sender: Any?) { cursorCommand(.left, .select) }
    override func moveForwardAndModifySelection(_ sender: Any?) { cursorCommand(.right, .select) }
    override func moveUpAndModifySelection(_ sender: Any?) { cursorCommand(.up, .select) }
    override func moveDownAndModifySelection(_ sender: Any?) { cursorCommand(.down, .select) }
    override func moveToBeginningOfLineAndModifySelection(_ sender: Any?) { cursorCommand(.lineTop, .select) }
    override func moveToEndOfLineAndModifySelection(_ sender: Any?) { cursorCommand(.lineEnd, .select) }
    override func moveToLeftEndOfLineAndModifySelection(_ sender: Any?) { cursorCommand(.lineTop, .select) }
    override func moveToRightEndOfLineAndModifySelection(_ sender: Any?) { cursorCommand(.lineEnd, .select) }
    override func moveToBeginningOfDocumentAndModifySelection(_ sender: Any?) { cursorCommand(.fileTop, .select) }
    override func moveToEndOfDocumentAndModifySelection(_ sender: Any?) { cursorCommand(.fileEnd, .select) }
    override func moveWordLeftAndModifySelection(_ sender: Any?) { cursorCommand(.wordLeft, .select) }
    override func moveWordRightAndModifySelection(_ sender: Any?) { cursorCommand(.wordRight, .select) }
    override func moveWordBackwardAndModifySelection(_ sender: Any?) { cursorCommand(.wordLeft, .select) }
    override func moveWordForwardAndModifySelection(_ sender: Any?) { cursorCommand(.wordRight, .select) }
    override func moveToBeginningOfParagraphAndModifySelection(_ sender: Any?) { cursorCommand(.logicalLineTop, .select) }
    override func moveToEndOfParagraphAndModifySelection(_ sender: Any?) { cursorCommand(.logicalLineEnd, .select) }
    override func pageUpAndModifySelection(_ sender: Any?) { cursorCommand(.pageUp, .select) }
    override func pageDownAndModifySelection(_ sender: Any?) { cursorCommand(.pageDown, .select) }
    override func centerSelectionInVisibleArea(_ sender: Any?) { curLineCenter(sender) }
    override func scrollLineUp(_ sender: Any?) { wndScrollDown(sender) }
    override func scrollLineDown(_ sender: Any?) { wndScrollUp(sender) }
    override func selectWord(_ sender: Any?) { selectCurrentWord(sender) }
    override func selectLine(_ sender: Any?) { selectCurrentLine(sender) }
    // ⌥⌫・⌥⌦・⌘⌫・⌃K・⌃⌫・⌥Tab の選択子（第 8 次全面测试 B2）
    override func deleteWordBackward(_ sender: Any?) { wordDeleteToStart(sender) }
    override func deleteWordForward(_ sender: Any?) { wordDeleteToEnd(sender) }
    override func deleteToBeginningOfLine(_ sender: Any?) { lineDeleteToStart(sender) }
    override func deleteToEndOfParagraph(_ sender: Any?) { lineDeleteToEnd(sender) }
    override func deleteBackwardByDecomposingPreviousCharacter(_ sender: Any?) { deleteBack(sender) }
    override func insertTabIgnoringFieldEditor(_ sender: Any?) { indentTab(sender) }

    // MARK: - 字体（第 28 步：設定 > フォント設定。原版 F_FONT）

    /// 出す（単体テストで差し替える）
    static var orderFrontFontPanel: (NSFontManager, Any?) -> Void = { $0.orderFrontFontPanel($1) }

    /// 打开字体面板。下面放「既定のフォントに戻す」按钮（换了字体、显示变差时一下回到更紗黒体。2026-12-01）
    /// 変えるのは共通のフォント（原版 Command_FONT の m_sView.m_lf）。この窓口がタイプ別フォントで表示していても、そのフォントではない
    @objc func showFontPanel(_ sender: Any?) {
        let manager = NSFontManager.shared
        manager.target = FontPanelAccessory.shared
        manager.setSelectedFont(Self.unzoomedFont, isMultiple: false)
        let panel = manager.fontPanel(true)
        panel?.appearance = NSApp.appearance	// D31：フォントのパネルは App の外観（ダークモードの設定）に自分では合わせない
        panel?.accessoryView = FontPanelAccessory.shared.view
        Self.orderFrontFontPanel(manager, sender)
    }

    func changeFont(_ sender: NSFontManager?) {
        FontPanelAccessory.shared.changeFont(sender)
    }

    // 編集 > 元に戻す / やり直し（F_UNDO / F_REDO）
    // 第 4 次全面重测：メニューの動作は undoCommand・redoCommand。動作が undo:・redo: の項目は AppKit が名前を
    // 「取り消す」「やり直す」に書き換えてしまう（原版は「元に戻す(U)」「やり直し(R)」）。undo:・redo: はキーの既定の動き用に残す
    @objc func undoCommand(_ sender: Any?) { undo(sender) }
    @objc func redoCommand(_ sender: Any?) { redo(sender) }

    @objc func undo(_ sender: Any?) {
        guard !hasMarkedText(), document.canUndo else { return }
        var moved = EditorPosition()
        if document.undo(caret: &moved) == .success { afterUndoRedo(moved) }
    }

    @objc func redo(_ sender: Any?) {
        guard !hasMarkedText(), document.canRedo else { return }
        var moved = EditorPosition()
        if document.redo(caret: &moved) == .success { afterUndoRedo(moved) }
    }

    /// 第 65 步：原版 Command_UNDO・Command_REDO と同じく、選択を解除して（Command_CANCEL_MODE）カーソルを
    /// 取り消した最初の操作の前（やり直しは最後の操作の後）へ移す。範囲の外なら範囲の中に収める
    private func afterUndoRedo(_ moved: EditorPosition) {
        clearSelection()
        let end = document.endPosition
        if moved.line > end.line || (moved.line == end.line && moved.column > end.column) {
            caret = end
        } else {
            let line = max(0, moved.line)
            caret = EditorPosition(line: line, column: min(max(0, moved.column), lineLength(line)))
            // 第 80 步：命令の前のキャレットが行末より右（ロジック位置が改行の中・後ろ）なら、そのレイアウト位置へ（原版 LogicToLayout）
            if line < lineCount, moved.column > lineLength(line) {
                textChanged()
                setCaretLayout(document.layoutPosition(of: moved))
                return
            }
        }
        textChanged()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        // 第 58 步：ビューモードでは書き換えの機能は使えない（原版 IsFuncEnable → IsModificationForbidden）。
        // 第 70 步（差異表 34）：使えなくても印は付ける（原版 IsFuncChecked は別に判定する。読み取り専用の「挿入／上書きモード切り替え」）
        let forbidden = Self.commandCode(of: menuItem).map { isModificationForbidden($0) } ?? false
        let enabled = validateMenuItemState(menuItem)
        return enabled && !forbidden
    }

    /// メニューの項目が使えるか（印・名前もここで付ける）
    private func validateMenuItemState(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(selectAll(_:)): return !hasMarkedText()
        // 第 29 步（原版 IsFuncEnable：选择范围、「選択なしでコピーを可能にする」、剪贴板）
        case #selector(cut(_:)), #selector(copy(_:)):	// 第 83 步：起点と終点が同じ点の矩形選択も選択あり（原版 IsTextSelected）
            return !hasMarkedText() && (hasSelection || validBoxRange != nil || document.editSettings.copyWithoutSelection)
        case #selector(paste(_:)):	// 第 103 步：空の文字列も貼り付けられる（原版 IsEnablePaste はテキストの形式があるか）
            return !hasMarkedText() && Self.hasPasteText(pasteboard)
        case #selector(pasteAsBox(_:)):
            return !hasMarkedText() && Self.hasPasteText(pasteboard)
        case #selector(delete(_:)), #selector(deleteBack(_:)), #selector(indentTab(_:)), #selector(unindentTab(_:)):
            return !hasMarkedText()
        // 第 70 步（差異表 32）：ファイル名がない（無題）ときは使えない（原版 IsFuncEnable F_COPYPATH・F_COPYFNAME・F_COPYDIRPATH：IsValidPath）
        case #selector(copyPathCommand(_:)): return !document.path.isEmpty
        case #selector(undo(_:)), #selector(undoCommand(_:)): return !hasMarkedText() && document.canUndo
        case #selector(redo(_:)), #selector(redoCommand(_:)): return !hasMarkedText() && document.canRedo
        // 折り返し方法：现在的方法打勾（原版 IsFuncChecked）
        case #selector(wrapNone(_:)):
            menuItem.state = settings.wrapMethod == .none ? .on : .off
            return !hasMarkedText()
        case #selector(wrapSettingWidth(_:)):
            menuItem.state = settings.wrapMethod == .settingWidth ? .on : .off
            return !hasMarkedText()
        case #selector(wrapWindowWidth(_:)):
            menuItem.state = settings.wrapMethod == .windowWidth ? .on : .off
            return !hasMarkedText()
        // 第 32 步：検索メニュー（SearchCommands.swift）、第 34 步：移動・選択（CursorCommands.swift）、モード・設定（ModeCommands.swift）
        default:
            return validateSearchMenuItem(menuItem) ?? validateCursorMenuItem(menuItem) ?? validateModeMenuItem(menuItem)
                ?? validateISearchMenuItem(menuItem) ?? validateDiffMenuItem(menuItem) ?? validateKeywordHelpMenuItem(menuItem)
                ?? validateTagJumpMenuItem(menuItem) ?? validateKeyMacroMenuItem(menuItem)
                ?? validateWindowBarMenuItem(menuItem) ?? validateStep55MenuItem(menuItem) ?? validateLineEditMenuItem(menuItem)
                ?? validateConvertMenuItem(menuItem) ?? validateViewModeMenuItem(menuItem)
                ?? validateCopyMenuItem(menuItem) ?? validateFileOperationMenuItem(menuItem)
                ?? validateSplitMenuItem(menuItem) ?? validateWindowArrangeMenuItem(menuItem)
                ?? validateTabGroupMenuItem(menuItem) ?? validateCustomMenuItem(menuItem) ?? true
        }
    }

    // MARK: - NSTextInputClient

    private static func plainString(_ string: Any) -> String {
        if let attributed = string as? NSAttributedString { return attributed.string }
        return string as? String ?? ""
    }

    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = Self.plainString(string)
        // 第 8 次全面测试（C33）：キーで打ったコントロールコード（⌃⌥A 等）は入れない（原版 CEditView::DispatchEvent の WM_CHAR
        // 「コントロールコード入力禁止」）。テンキーの ⇧Enter（U+0003）は改行。マクロの Char・CtrlCode は入る
        if !controlCodeAllowed, let c = text.utf16.first, text.utf16.count == 1, Self.isControlCode(c) {
            if c == 0x03 { typeNewline() } else { Self.beep() }
            return
        }
        // 第 58 步：ビューモードでは入力しない（原版 F_WCHAR・F_IME_CHAR は IsModificationForbidden）。入力法の未確定文字も捨てる
        if !isDocumentEditable && !isearch.isActive && !viewModeInputAllowed {
            clearMarkedText()
            contentDidChange(keepCaches: true)
            return
        }
        // 没有未确定文字时的空确定（例：日文输入法把「かな」键当作确定空文字）不删除选择范围（也不算命令）
        if text.isEmpty && !hasMarkedText() && replacementRange.location == NSNotFound && reconvertDeletion == nil { return }
        // 第 65 步：選択範囲があるときの変換を空で確定（取り消し）：選択範囲はそのまま（原版は確定まで選択範囲を残す）
        if text.isEmpty && hasMarkedText() && selection != nil && replacementRange.location == NSNotFound && reconvertDeletion == nil {
            clearMarkedText()
            contentDidChange(keepCaches: true)
            return
        }
        stopMouseSelecting()	// 第 9 次全面测试（D80）
        document.commandExecCount += 1	// 原版 F_WCHAR・F_IME_CHAR も HandleCommand で ++m_nCommandExecNum
        // 第 101 步（第 100 步差異表 1・2）：挿入モードで入力法の未確定文字を確定したら原版は F_INSTEXT_W（Command_INSTEXT）：
        // スマートインデントしない、キーマクロは確定 1 回で InsText 1 つ。上書きモードは一字ずつ WM_IME_CHAR → F_IME_CHAR（今まで通り）
        let committedAsInsText = hasMarkedText() && document.insertMode
        recordKeyMacro(typed: text, fromInputMethod: hasMarkedText(), asInsText: committedAsInsText)	// 第 45 步：キーマクロの記録（Char・CharIme）
        // 第 44 步：インクリメンタルサーチ中の文字入力は検索文字列に（原版 F_WCHAR、F_IME_CHAR → F_ISEARCH_ADD_CHAR）
        if isearch.isActive {
            clearMarkedText()
            isearchAdd(text)
            return
        }
        if replacementRange.location == NSNotFound, commitReconversion(text) { return }
        defer { hokanPostprocess() }	// 第 44 步：補完ウィンドウが出ていれば候補を出し直す（原版 PostprocessCommand_hokan）
        if replacementRange.location == NSNotFound { collapseEmptyLayoutSelection() }	// 第 8 次全面测试（C26）
        // 矩形选择中的输入：每行的选择范围之前插入（原版 Command_WCHAR → Command_INDENT、Command_INSTEXT）
        if let box = boxRange, replacementRange.location == NSNotFound {
            clearMarkedText()
            indentBox(box, text: Self.firstLine(text), kind: .none)
            return
        }
        // 第 72 步（差異表 11）：行末より右のキャレット（フリーカーソル）での入力は空白で埋めてから（原版 InsertData_CEditView）。
        // 第 80 步：上書きモードも同じ（原版 Command_WCHAR：行末より右には上書きする文字がない）
        if let o = caretLayoutOverride, selection == nil, replacementRange.location == NSNotFound, isBeyondLineEnd(o) {
            clearMarkedText()
            // 第 99 步（第 98 步差異表 2）：埋めた空白もインデントとして、スマートインデントする（原版 Command_WCHAR → SmartIndent_CPP）
            if !committedAsInsText, let c = smartIndentCharacter(text) {
                inputWithSmartIndent(c) { document.logicPosition(of: insertBeyondLineEnd(text, at: o)) }
                return
            }
            let end = insertBeyondLineEnd(text, at: o)
            textChanged()
            setCaretLayout(end)
            return
        }
        // 上書きモード（第 34 步）：输入法确定的文字也一个字一个字地上書き（原版 WM_IME_CHAR → F_IME_CHAR）
        if shouldOverwrite(replacementRange: replacementRange) {
            clearMarkedText()
            // 第 99 步（第 98 步差異表 1）：上書きのあともスマートインデント（原版 Command_WCHAR：DelCharForOverwrite → InsertData → SmartIndent_CPP）
            if let c = smartIndentCharacter(text) {
                inputWithSmartIndent(c) {
                    var end = EditorPosition()
                    guard document.overwrite(text, at: caret, newCaret: &end) == .success else {
                        NSSound.beep()
                        return nil
                    }
                    return end
                }
                return
            }
            overwrite(text)
            return
        }
        // 第 65 步：変換の確定も選択範囲を置き換える（変換を始めたときには消さない。原版 WM_IME_COMPOSITION の確定 → Command_IME_CHAR）
        var range = insertionRange
        if replacementRange.location != NSNotFound {
            let from = position(ofOffset: documentOffset(fromVirtual: replacementRange.location))
            let to = position(ofOffset: documentOffset(fromVirtual: NSMaxRange(replacementRange)))
            range = EditorRange(from: from, to: to)
        }
        clearMarkedText()
        // 第 72 步（差異表 9）：一文字の入力はスマートインデントする（原版 Command_WCHAR）。挿入モードの確定（Command_INSTEXT）はしない（第 101 步）
        if !committedAsInsText, let c = smartIndentCharacter(text) {
            inputWithSmartIndent(c) {
                var end = EditorPosition()
                guard document.replace(range, with: text, newEnd: &end) == .success else {
                    NSSound.beep()
                    return nil
                }
                return end
            }
            return
        }
        replace(range, with: text)
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        // 第 58 步：ビューモードでは入力しない（確定しても入らない文字を未確定で見せない。再変換も文書を変えない）
        if !isDocumentEditable && !isearch.isActive {
            inputContext?.discardMarkedText()
            return
        }
        stopMouseSelecting()	// 第 9 次全面测试（D80）
        // 第 65 步：开始输入时有选择范围：不删掉，确定时再用确定的文字替换（撤销一次就恢复）。Esc 取消转换时选择范围不变（原版相同）。
        // 未确定文字显示在选择范围的后面（光标放到选择范围的末尾）。矩形选择也保留，确定后每行插入（insertText）
        if !hasMarkedText() && replacementRange.location == NSNotFound, let selection, !Self.same(caret, selection.to) {
            selectionAnchor = selection.from
            caret = selection.to
        }
        // 重新转换等：输入法要求把文档里的一段换成未确定文字
        if replacementRange.location != NSNotFound {
            let from = position(ofOffset: documentOffset(fromVirtual: replacementRange.location))
            let to = position(ofOffset: documentOffset(fromVirtual: NSMaxRange(replacementRange)))
            if replacementRange.length > 0 {
                clearMarkedText()
                let range = EditorRange(from: from, to: to)
                let removed = document.text(in: range)
                let pending = reconvertDeletion
                let before = document.changeCount
                replace(range, with: "")
                // 一次再変換只删一段时才合并（输入法又删别的地方时，照原样分成几步撤销）
                reconvertDeletion = pending == nil && document.changeCount != before && !removed.isEmpty
                    ? (from, removed, document.changeCount) : nil
            }
            caret = from
        }
        let attributed: NSAttributedString
        if let string = string as? NSAttributedString {
            attributed = string
        } else {
            attributed = NSAttributedString(string: Self.plainString(string))
        }
        // 未确定文字里的换行不显示成换行（换成空格，长度不变，下标和输入法的一致）
        let mutable = NSMutableAttributedString(attributedString: attributed)
        let chars = mutable.mutableString
        for i in 0..<chars.length where chars.character(at: i) == 0x0A || chars.character(at: i) == 0x0D {
            chars.replaceCharacters(in: NSRange(location: i, length: 1), with: " ")
        }
        markedText = mutable
        let length = markedText.length
        let location = min(max(0, selectedRange.location), length)
        markedSelection = NSRange(location: location, length: min(selectedRange.length, length - location))
        contentDidChange(keepCaches: true, redrawAll: false)
    }

    /// 再変換的确定（第 57 步）：撤销输入法删掉原来文字的那一步，再把原来的文字换成 text（撤销一次回到原来）。
    /// 不能合并时返回 false（照普通的确定处理）
    private func commitReconversion(_ text: String) -> Bool {
        guard let pending = reconvertDeletion else { return false }
        reconvertDeletion = nil
        // 删除之后文档变过、光标离开了删除的位置（未确定文字不在那里）时不合并
        guard document.changeCount == pending.changeCount, Self.same(caret, pending.from),
              document.canUndo, document.undo() == .success else { return false }
        let start = offset(of: pending.from)
        let end = position(ofOffset: start + (pending.text as NSString).length)
        let range = EditorRange(from: pending.from, to: end)
        guard document.text(in: range) == pending.text else {
            _ = document.redo()	// 撤销的不是那次删除：恢复，照普通的确定处理
            return false
        }
        clearMarkedText()
        replace(range, with: text)
        return true
    }

    /// 変換中の文字を今の形で確定する（保存の前）。再変換・「絵文字と記号」では、選んでいた文字が文書から外れているので、
    /// そのまま保存するとファイルから消える。
    /// endsInput：「絵文字と記号」の小さい一覧も閉じる。その一覧は、確定しただけでは残り、変換中ではなくなるので Esc でも消せなくなる
    /// （Esc はキー割り当てのほうへ行く）。入力をいったん終わらせると、macOS が選んでいた文字を文書に戻して、一覧を閉じる
    func commitMarkedText(endsInput: Bool = false) {
        guard hasMarkedText() else { return }
        if isearch.isActive { discardMarkedTextForISearch(); return }	// 検索の文字：文書には入れない
        if endsInput, reconvertDeletion != nil, let context = inputContext, context === NSTextInputContext.current {
            context.deactivate()
            context.activate()
            guard hasMarkedText() else { return }
        }
        insertText(markedText.string, replacementRange: NSRange(location: NSNotFound, length: 0))
        inputContext?.discardMarkedText()
    }

    /// インクリメンタルサーチを抜けるとき：変換中の文字を捨てる
    func discardMarkedTextForISearch() {
        guard hasMarkedText() else { return }
        clearMarkedText()
        inputContext?.discardMarkedText()
        contentDidChange(keepCaches: true)
    }

    private func clearMarkedText() {
        markedText = NSAttributedString()
        markedSelection = NSRange(location: 0, length: 0)
    }

    /// 输入法要求确定：未确定文字照原样写进文档
    func unmarkText() {
        guard hasMarkedText() else { return }
        let text = markedText.string
        if commitReconversion(text) { return }
        clearMarkedText()
        replace(insertionRange, with: text)	// 第 65 步：選択範囲があれば置き換える
    }

    func selectedRange() -> NSRange {
        if hasMarkedText() {
            return NSRange(location: markedStart + markedSelection.location, length: markedSelection.length)
        }
        if let selection {
            let from = offset(of: selection.from)
            return NSRange(location: from, length: offset(of: selection.to) - from)
        }
        return NSRange(location: offset(of: caret), length: 0)
    }

    func markedRange() -> NSRange {
        hasMarkedText() ? NSRange(location: markedStart, length: markedLength) : NSRange(location: NSNotFound, length: 0)
    }

    func hasMarkedText() -> Bool {
        markedText.length > 0
    }

    /// 虚拟文字（文档全文 + 未确定文字）的一部分。只取出需要的部分（第 36 步）
    private func virtualSubstring(_ range: NSRange) -> String {
        guard hasMarkedText() else { return documentSubstring(range) }
        let start = markedStart
        let markedEnd = start + markedLength
        var result = ""
        // 未确定文字之前、未确定文字、之后（之后的部分在全文里往前移 markedLength）
        let before = NSIntersectionRange(range, NSRange(location: 0, length: start))
        if before.length > 0 { result += documentSubstring(before) }
        let marked = NSIntersectionRange(range, NSRange(location: start, length: markedLength))
        if marked.length > 0 {
            result += (markedText.string as NSString).substring(with: NSRange(location: marked.location - start, length: marked.length))
        }
        let afterStart = max(range.location, markedEnd)
        let afterEnd = range.location + range.length
        if afterEnd > afterStart {
            result += documentSubstring(NSRange(location: afterStart - markedLength, length: afterEnd - afterStart))
        }
        return result
    }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        let length = virtualLength
        guard range.location != NSNotFound, range.location <= length else { return nil }
        let actual = NSRange(location: range.location, length: min(range.length, length - range.location))
        actualRange?.pointee = actual
        return NSAttributedString(string: virtualSubstring(actual), attributes: [.font: font])
    }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] {
        [.underlineStyle, .underlineColor, .markedClauseSegment]
    }

    /// 虚拟文字的下标 → 画面上的行和横向位置（视图坐标）。
    /// preferLineEnd 时，折り返し的位置算上一行的末尾（范围的终点用）
    private func displayPoint(ofVirtual v: Int, preferLineEnd: Bool = false) -> (row: Int, x: CGFloat) {
        if hasMarkedText() {
            let start = markedStart
            if v >= start && v <= start + markedLength {
                let c = caretRowAndIndex
                return (c.row, textOriginX + row(c.row).xs[c.index] + CTLineGetOffsetForStringIndex(markedLine, v - start, nil))
            }
        }
        let ri = rowAndIndex(ofVirtual: v, preferLineEnd: preferLineEnd)
        return (ri.row, displayX(row: ri.row, index: ri.index))
    }

    /// 虚拟文字的下标（不在未确定文字里的）→ 画面上的行和行内下标
    private func rowAndIndex(ofVirtual v: Int, preferLineEnd: Bool) -> (row: Int, index: Int) {
        let p = position(ofOffset: documentOffset(fromVirtual: v))
        return Self.same(p, caret) ? caretRowAndIndex : rowAndIndex(of: p, preferLineEnd: preferLineEnd)
    }

    /// firstRect 的终点一个字一个字找（原来的做法）。只在测试里用来和新的做法对比
    static var firstRectStepsEveryCharacterForTesting = false
    /// 问了几次排版位置（逻辑位置 → 排版位置。很长的一行里每次都要从行头数）。测试用
    static var layoutPositionQueriesForTesting = 0

    /// 输入法问一段文字在屏幕上的位置（候选窗口放在它下面）。跨行时只回答第一行的部分
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        let location = range.location == NSNotFound ? selectedRange().location : range.location
        let start = displayPoint(ofVirtual: location)
        // 终点：同一行里能到的最远的位置
        var endLocation = location
        var endX = start.x
        // 位置＋长度超出 Int 的范围（长度是 Int.max 等）当成到文末（卡死测试：原来在这里闪退）
        let sum = location.addingReportingOverflow(max(0, range.length))
        let limit = sum.overflow ? virtualLength : min(sum.partialValue, virtualLength)
        if location < limit && !hasMarkedText() && !Self.firstRectStepsEveryCharacterForTesting {
            // 卡死测试后的修正：同一行里的字是连着的，终点直接算，不一个字一个字问排版。
            // 系统的输入法界面（光标旁边的输入法标记）会问很长的范围，一行 200 万字时原来每问一次 0.3 秒、连问 5 次
            let s = rowAndIndex(ofVirtual: location, preferLineEnd: false)
            var count = min(limit - location, row(s.row).text.length - s.index)
            // 只有最后一个位置（行的末尾）可能算到下一行（折り返し的位置・光标在那里而不算行末时）
            if count > 0 && displayPoint(ofVirtual: location + count, preferLineEnd: true).row != start.row {
                count -= 1
            } else {
                // 行末之后：换行符中间的位置（CR 和 LF 之间）也算在这一行的末尾，最多再走 2 个
                for _ in 0..<2 where location + count < limit {
                    if displayPoint(ofVirtual: location + count + 1, preferLineEnd: true).row != start.row { break }
                    count += 1
                }
            }
            if count > 0 {
                endLocation = location + count
                endX = displayX(row: s.row, index: s.index + count)
            }
        } else if location < limit {
            for v in (location + 1)...limit {
                let p = displayPoint(ofVirtual: v, preferLineEnd: true)
                if p.row != start.row { break }
                endLocation = v
                endX = p.x
            }
        }
        actualRange?.pointee = NSRange(location: location, length: endLocation - location)
        let rect = NSRect(x: start.x, y: lineTop(start.row), width: max(0, endX - start.x), height: lineHeight)
        guard let window else { return .zero }
        return window.convertToScreen(convert(rect, to: nil))
    }

    /// 虚拟文字的长度
    private var virtualLength: Int {
        document.textLength + markedLength
    }

    /// 屏幕上的一点 → 虚拟文字的下标
    func characterIndex(for point: NSPoint) -> Int {
        guard let window else { return NSNotFound }
        let local = convert(window.convertPoint(fromScreen: point), from: nil)
        let r = rowIndex(atY: local.y)
        if hasMarkedText() {
            // 未确定文字的上面
            let c = caretRowAndIndex
            let x0 = textOriginX + row(c.row).xs[c.index]
            if r == c.row && local.x >= x0 && local.x < x0 + markedWidth {
                let index = CTLineGetStringIndexForPosition(markedLine, CGPoint(x: local.x - x0, y: 0))
                return markedStart + min(max(0, index == kCFNotFound ? 0 : index), markedLength)
            }
        }
        let p = position(row: r, index: index(row: r, x: local.x))
        let documentOffset = offset(of: p)
        // 光标之后的文字：虚拟文字里在未确定文字的后面
        if hasMarkedText() && (p.line > caret.line || (p.line == caret.line && p.column > caret.column)) {
            return documentOffset + markedLength
        }
        return documentOffset
    }

    func windowLevel() -> Int {
        window?.level.rawValue ?? NSWindow.Level.normal.rawValue
    }
}

/// 字体面板（設定 > フォント設定）の下の「既定のフォントに戻す」按钮（2026-12-01）と、パネルで選んだフォントの受け取り。
/// 受け取るのは窓口ではなく、いつもいるこれ：パネルを出した窓口は先に閉じることがあり、macOS 15 までの NSFontManager は
/// なくなった target を忘れない（パネルで選ぶ・設定画面の「フォント...」を押すと App が落ちた。第 9 次全面测试の修正の確認で見つけた）
@MainActor
final class FontPanelAccessory: NSObject, NSFontChanging {
    static let shared = FontPanelAccessory()
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 40))
    let button: NSButton

    override init() {
        button = NSButton(title: L10n.tr("既定のフォントに戻す", comment: "フォント設定"), target: nil, action: nil)
        super.init()
        button.target = self
        button.action = #selector(restoreDefault(_:))
        button.setAccessibilityIdentifier("restoreDefaultFont")
        button.sizeToFit()
        button.frame.origin = NSPoint(x: max(8, (view.frame.width - button.frame.width) / 2), y: 6)
        button.autoresizingMask = [.minXMargin, .maxXMargin]
        view.addSubview(button)
    }

    func changeFont(_ sender: NSFontManager?) {
        guard let sender else { return }
        EditorTextView.setFont(sender.convert(EditorTextView.unzoomedFont))
    }

    @objc func restoreDefault(_ sender: Any?) {
        EditorTextView.restoreDefaultFont()
        NSFontManager.shared.setSelectedFont(EditorTextView.currentFont, isMultiple: false)
    }
}
