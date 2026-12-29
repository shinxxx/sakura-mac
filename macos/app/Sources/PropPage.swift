// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 原版の対話框模板（sakura_rc.rc の IDD_*）から画面を作る仕組み：模板（PropDialogs）、1 ページ（PropPage）、
/// 一覧（PropList）、ツリー（PropTree）。共通設定・タイプ別設定のほか、検索・Grep・DIFF など 30 ほどのダイアログが使う。
///
/// 第 110 步までは CommonSettingsWindow.swift の中にあった（第 39 步で共通設定のために作ったため）。
/// 第 111 步（代码整理第 5 轮）で内容はそのまま、このファイルに移した。パネルなどの決まった書き方は PropDialogPanel.swift。

// MARK: - 对话框模板

/// 原版的对话框模板（Resources/CommonSettingsDialogs.json）
struct PropDialogs: Decodable {
    struct Control: Decodable {
        let id: String
        let kind: String
        let frame: [Double]
        let text: String?
        let flags: [String]?
        /// IDC_STATIC 的标签的日文的文字（英文、中文的布局。按文字找标签时用，第 48 步）
        let key: String?

        func has(_ flag: String) -> Bool { flags?.contains(flag) ?? false }
    }

    struct Page: Decodable {
        /// 固定的日文名（找页、辅助功能的标识用）
        let name: String
        /// 显示的页名（原版 STR_PROPCOMMON_* 等，界面的语言。第 48 步）
        let title: String?
        let dialog: String
        let size: [Double]
        let controls: [Control]
    }

    let pages: [Page]
    /// 从页打开的对话框（ウィンドウの位置と大きさ 等）
    let dialogs: [Page]?

    func dialog(_ name: String) -> Page? {
        dialogs?.first { $0.dialog == name }
    }

    /// resource：共通設定是 CommonSettingsDialogs，タイプ別設定是 TypeSettingsDialogs（第 40 步）
    static func load(_ resource: String = "CommonSettingsDialogs") -> PropDialogs? {
        // 第 48 步：界面的语言的布局（Resources/<语言>.lproj/）
        guard let url = L10n.resourceURL(resource, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PropDialogs.self, from: data)
    }
}

/// 左上是原点的视图（对话框的坐标）
final class PropFlippedView: NSView {
    override var isFlipped: Bool { true }

    /// 控件的说明（第 49 步：原版 HELP_CONTEXTMENU，右键显示 Cshelp.txt 的说明）。nil 时没有说明
    var contextHelpText: ((NSView) -> String?)?

    override func rightMouseDown(with event: NSEvent) {
        if let text = contextHelpText, ContextHelp.handleRightClick(in: self, event: event, text: text) { return }
        super.rightMouseDown(with: event)
    }
}

/// ラジオボタンの組の入れ物（見えない）。ボタンのない所のクリックは下の控件に通す
/// （第 8 次全面测试 B11：組の外接の四角がほかの控件を覆って、クリックできなくなっていた。例：共通設定『バックアップ』の世代数・日付）
final class PropRadioGroupView: NSView {
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

/// 説明の文字。クリックするものではないので、重なっている控件に通す（第 8 次全面测试 B11：文字のない説明が控件を覆っていた）
final class PropLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { isSelectable && !stringValue.isEmpty ? super.hitTest(point) : nil }
}

// MARK: - 一页

/// 一页（原版 IDD_PROP_* 的对话框）。控件按 ID（IDC_…）找，与原版的 GetDlgItem 相同
final class PropPage: NSObject, NSTextFieldDelegate, NSComboBoxDelegate {
    /// 对话框单位 → 点（縦）
    static let scale: CGFloat = 1.6
    /// 横は少し広く：Mac の文字は原版（Windows）の文字より幅があるので、原版の枠のままだと文字が切れる（第 41 步）。
    /// 英語・中国語は原版の語言包の枠（日本語と同じ大きさ）に長い文字が入るので、もっと広く（第 48 步）
    static var scaleX: CGFloat { L10n.language == "ja" ? 1.95 : 2.3 }
    static let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)

    let definition: PropDialogs.Page
    let view: PropFlippedView
    private var controls: [String: NSView] = [:]
    private var labels: [String: NSTextField] = [:]
    /// 组框（日本語の文字 → 组框。第 67 步：隠す項目を探す）
    private var groups: [String: NSBox] = [:]
    /// 数值框 → 旁边的上下按钮（原版 UDS_AUTOBUDDY 的 Spin）
    private var steppers: [String: NSStepper] = [:]
    /// 入力できる文字数（UTF-16）の上限（1.0.2）。初めの値は原版 EditCtl_LimitText（設定の欄の大きさ − 1）：
    /// これより長い字は sakura.ini から読むときに捨てられて、何も知らせずに前の値のまま（コメントの記号は空）になる
    private var textLimits: [String: Int] = [
        "IDC_WINCAPTION_ACTIVE": 255, "IDC_WINCAPTION_INACTIVE": 255, "IDC_TABWND_CAPTION": 255, "IDC_EDIT_FILEOPENDIR": 259,
        "IDC_EDIT_DFORM": 99, "IDC_EDIT_TFORM": 99, "IDC_EDIT_MIDASHIKIGOU": 255, "IDC_EDIT_INYOUKIGOU": 31, "IDC_EDIT_MIGEMO_DICT": 259,
        "IDC_EDIT_TYPENAME": 63, "IDC_EDIT_TYPEEXTS": 63, "IDC_EDIT_INDENTCHARS": 63, "IDC_EDIT_OUTLINERULEFILE": 259,
        "IDC_EDIT_KINSOKUKUTO": 199, "IDC_EDIT_KINSOKUHEAD": 199, "IDC_EDIT_KINSOKUTAIL": 199, "IDC_EDIT_BACKIMG_PATH": 259, "IDC_EDIT_HOKANFILE": 259,
        "IDC_EDIT_BLOCKCOMMENT_FROM": 15, "IDC_EDIT_BLOCKCOMMENT_TO": 15, "IDC_EDIT_BLOCKCOMMENT_FROM2": 15, "IDC_EDIT_BLOCKCOMMENT_TO2": 15,
        "IDC_EDIT_LINECOMMENT": 15, "IDC_EDIT_LINECOMMENT2": 15, "IDC_EDIT_LINECOMMENT3": 15,
        "IDC_EDIT_FNAME_FROM": 259, "IDC_EDIT_FNAME_TO": 259, "IDC_MACRONAME": 63, "IDC_MACROPATH": 259, "IDC_MACRODIR": 258 /* 最後に「/」を付ける */,
        "IDC_EDIT_REGEX": 999, "IDC_EDIT_KEYHELP": 259,
        "IDC_EDIT_DEFINI": 259, "IDC_EDIT_PATH": 259, "IDC_EDIT_LABEL": 259, "IDC_EDIT_FILE": 259,	// ファイルツリー設定
    ]
    /// 数字だけの欄（原版 ES_NUMBER）
    private var numberFields: Set<String> = []
    private var stepperBuddies: [ObjectIdentifier: String] = [:]
    /// Mac 版不能用的控件（一直变灰）
    private var unavailable: Set<String> = []
    /// 列表（原版 ListBox、ListView）
    private var lists: [String: PropList] = [:]
    /// ツリー（原版 TreeView。第 41 步）
    private var trees: [String: PropTree] = [:]
    /// 负数也可以的数值框（上下按钮的范围的下限是负数）
    private var signedFields: Set<String> = []

    /// 复选框、单选按钮、组合框、数值框变了（原版 WM_COMMAND 的 BN_CLICKED、CBN_SELCHANGE、EN_CHANGE）
    var onChange: ((String) -> Void)?
    /// 按钮按了
    var onButton: ((String) -> Void)?
    /// 欄を離れた（原版 EN_KILLFOCUS）
    var onEndEditing: ((String) -> Void)?

    init(definition: PropDialogs.Page) {
        self.definition = definition
        view = PropFlippedView(frame: NSRect(x: 0, y: 0,
                                             width: Self.pointsX(definition.size[0]), height: Self.points(definition.size[1])))
        super.init()
        build()
        view.contextHelpText = { [weak self] view in
            view.identifier.flatMap { self?.contextHelpText($0.rawValue) }
        }
    }

    static func points(_ units: Double) -> CGFloat {
        (CGFloat(units) * scale).rounded()
    }

    /// 横の対話框単位 → 点
    static func pointsX(_ units: Double) -> CGFloat {
        (CGFloat(units) * scaleX).rounded()
    }

    private static func rect(_ frame: [Double]) -> NSRect {
        NSRect(x: pointsX(frame[0]), y: points(frame[1]), width: pointsX(frame[2]), height: points(frame[3]))
    }

    // MARK: 生成

    /// 第 74 步（第 73 步差異表 9）：組枠の外にあって、すぐ下の組枠と左がそろっている見出し（タイプ別設定 > ウィンドウ の
    /// 「入力モード」「ウィンドウ」）は、組枠の題名と左をそろえる（原版は見出しと題名がほぼ同じ位置。Mac の組枠の題名は内側に寄る）
    private func sectionTitleX(_ frame: [Double]) -> CGFloat? {
        let boxes = definition.controls.filter { $0.kind == "group" && !($0.text ?? "").isEmpty }
        let inside = boxes.contains { box in
            frame[0] >= box.frame[0] && frame[0] < box.frame[0] + box.frame[2] && frame[1] >= box.frame[1] && frame[1] < box.frame[1] + box.frame[3]
        }
        // 同じ行にほかの部品がある（「セット名(N)」＋組み合わせボックスなど）ときは項目名なので動かさない
        let sameRow = definition.controls.contains { c in
            c.kind != "group" && c.frame[0] > frame[0] + 1 && c.frame[1] < frame[1] + frame[3] && frame[1] < c.frame[1] + min(c.frame[3], 14)
        }
        guard !inside, !sameRow, frame[0] <= 10,
              let below = boxes.filter({ $0.frame[1] > frame[1] && $0.frame[1] - frame[1] <= 30 && abs($0.frame[0] - frame[0]) <= 3 })
                .min(by: { $0.frame[1] < $1.frame[1] }),
              let box = view.subviews.compactMap({ $0 as? NSBox }).first(where: { $0.frame == Self.rect(below.frame) })
        else { return nil }
        // 組枠の題名は titleRect の中でさらに右に寄せて描かれる（ユーザーの Mac の 2x 截图で測ると、titleRect に合わせても
        // 見出しの文字が 3〜4.5 点左だった）。その分を足す
        return box.frame.minX + box.titleRect.minX + Self.boxTitleTextInset - 2	// 2 はラベルの文字の左の余白
    }

    /// 組枠の題名の文字の、titleRect の左端からの位置（点）
    static let boxTitleTextInset: CGFloat = 3.5

    /// 1 行の説明（同じ行の欄・ボタンと上下をそろえる。alignLabels）
    private var oneLineLabels: [(label: NSTextField, control: PropDialogs.Control)] = []

    /// 1 行の文字の高さ
    private static func lineHeight(of label: NSTextField) -> CGFloat { ceil(label.cell?.cellSize.height ?? label.fittingSize.height) }

    /// 第 8 次全面测试（D14）：原版で同じ行の欄・ボタンと上下の真ん中がそろっている 1 行の説明は、Mac でもそろえる。
    /// Mac の欄・ボタンは原版の枠より高いので、原版の位置のままの説明は 3〜7 点上に見えた。
    /// 動かすとほかの部品に重なるときは動かさない
    private func alignLabels() {
        func height(_ c: PropDialogs.Control) -> Double { c.kind == "combo" ? 12 : c.frame[3] }	// 下拉框の枠は開いたリストの分まで
        /// 文字のある所：1 行の説明の枠は、文字より高いことがある（次の行の説明の枠と重なっていても、文字は重ならない）
        func shown(_ part: NSView) -> NSRect {
            guard let label = part as? NSTextField, oneLineLabels.contains(where: { $0.0 === label }) else { return part.frame }
            return NSRect(x: label.frame.minX, y: label.frame.minY, width: label.frame.width, height: min(Self.lineHeight(of: label), label.frame.height))
        }
        for (label, x) in oneLineLabels {
            let middle = x.has("vcenter") ? x.frame[1] + x.frame[3] / 2 : x.frame[1] + 4	// 原版の文字の高さは 8 単位
            func distance(_ y: PropDialogs.Control) -> Double {
                max(y.frame[0] - (x.frame[0] + x.frame[2]), x.frame[0] - (y.frame[0] + y.frame[2]))
            }
            let row = definition.controls.filter { y in
                ["edit", "combo", "button", "hotkey", "check", "radio"].contains(y.kind) && y.id != "IDC_STATIC" && y.frame[2] > 0
                    && !(y.kind == "edit" && y.has("multiline")) && abs(y.frame[1] + height(y) / 2 - middle) <= 2
                    && distance(y) > -3 && distance(y) < 25
            }
            guard let nearest = row.min(by: { distance($0) < distance($1) }), let other = controls[nearest.id], other.superview != nil else { continue }
            let target = view.convert(other.bounds, from: other).midY
            let old = shown(label), move = (target - old.midY).rounded()
            guard abs(move) >= 1, abs(move) <= 10 else { continue }
            let new = old.offsetBy(dx: 0, dy: move)
            let covers = view.subviews.contains { $0 !== label && !($0 is NSBox) && shown($0).intersects(new) && !shown($0).intersects(old) }
            if !covers && new.minY >= 0 && new.maxY <= view.frame.height { label.frame = new }
        }
    }

    private func build() {
        // 组框先放（在下面），不挡住里面的控件
        for control in definition.controls where control.kind == "group" {
            let box = NSBox(frame: Self.rect(control.frame))
            box.boxType = .primary
            box.titleFont = Self.font
            box.title = control.text ?? ""
            box.titlePosition = (control.text ?? "").isEmpty ? .noTitle : .atTop
            view.addSubview(box)
            register(box, control)
            if let text = control.key ?? control.text, !text.isEmpty { groups[text] = box }
        }

        // 单选按钮的组（原版 WS_GROUP：有这个样式的控件开始新的组）。每组放进一个透明的视图，Mac 的单选按钮按视图分组
        var group = 0
        var radioGroups: [Int: [(NSButton, NSRect)]] = [:]
        var lastEdit: (String, NSTextField)?

        for control in definition.controls {
            if control.has("group") { group += 1 }
            let frame = Self.rect(control.frame)
            let text = control.text ?? ""
            switch control.kind {
            case "group":
                continue
            case "check":
                let button = NSButton(checkboxWithTitle: text, target: self, action: #selector(controlClicked(_:)))
                setUpButton(button, multiline: text.contains("\n") || control.has("multiline"))
                button.frame = widened(frame, for: button, multiline: text.contains("\n") || control.has("multiline"))
                // Mac のチェックボックスは文字のない所をクリックしても変わらないので、1 行のものは文字の幅にする
                if !text.contains("\n") && !control.has("multiline") {
                    button.frame.size.width = min(button.frame.width, ceil(button.fittingSize.width) + 2)
                }
                view.addSubview(button)
                register(button, control)
            case "radio":
                let button = NSButton(radioButtonWithTitle: text, target: self, action: #selector(controlClicked(_:)))
                setUpButton(button, multiline: text.contains("\n") || control.has("multiline"))
                radioGroups[group, default: []].append((button, frame))
                register(button, control)
            case "button":
                let button = NSButton(title: text, target: self, action: #selector(pushButtonClicked(_:)))
                button.bezelStyle = .rounded
                button.controlSize = .small
                button.font = Self.font
                // Mac 的按钮比 Windows 高：上下居中
                let height = max(frame.height, 22)
                // Mac のボタンは枠の内側に余白があるので左右に 4 点広げる。ただし隣のボタンと重ならないように（第 41 步）
                let (left, right) = buttonMargins(frame, id: control.id)
                button.frame = NSRect(x: frame.minX - left, y: frame.midY - height / 2, width: frame.width + left + right, height: height)
                // 文字が入らないときは空いているほうへ広げる（第 41 步）
                if button.fittingSize.width > button.frame.width {
                    button.frame = widened(button.frame, original: frame, needed: ceil(button.fittingSize.width))
                }
                view.addSubview(button)
                register(button, control)
            case "label":
                // SS_CENTERIMAGE：1 行の文字を枠の上下の真ん中に（第 8 次全面测试 D2。前は左右の真ん中と取り違えていた）
                let centered = control.has("vcenter") && !text.contains("\n")
                let multiline = !centered && (text.contains("\n") || frame.height > Self.points(12))
                let label = multiline ? PropLabel(wrappingLabelWithString: text) : PropLabel(labelWithString: text)
                label.font = Self.font
                if control.has("right") { label.alignment = .right }
                if control.has("center") { label.alignment = .center }
                // 左寄せの 1 行の説明は、Mac の文字が原版より広いとき切れないように広げる（第 41 步）
                label.frame = control.has("right") || control.has("center") ? frame : widened(frame, for: label, multiline: multiline)
                if let titleX = sectionTitleX(control.frame) { label.frame.origin.x = titleX }
                if multiline { label.frame = heightened(label, original: frame) }
                if centered {
                    label.lineBreakMode = .byTruncatingTail	// 長いフォント名など
                    label.frame.size.height = Self.lineHeight(of: label)
                    label.frame.origin.y = (frame.midY - label.frame.height / 2).rounded()
                }
                // 枠が 1 行より少し高いだけの 1 行の説明（強調キーワードの設定の「強調キーワード1」等、13 単位）も
                let line = Self.lineHeight(of: label)
                let fitsOneLine = !multiline || (!text.contains("\n") && label.frame.height < 2 * line
                    && ceil(label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: 10_000)).height ?? 0) <= line)
                if fitsOneLine && !text.isEmpty { oneLineLabels.append((label, control)) }
                view.addSubview(label)
                register(label, control)
                if !text.isEmpty { labels[text] = label }
                if let key = control.key { labels[key] = label }	// 英文、中文也能用日文的文字找（第 48 步）
            case "edit":
                let field = control.has("multiline") ? NSTextField(frame: frame) : SingleLineTextField(frame: frame)
                field.font = Self.font
                field.controlSize = .small
                field.delegate = self
                field.isEditable = !control.has("readonly")
                if control.has("number") { numberFields.insert(control.id) }
                if control.has("readonly") { field.drawsBackground = false }
                if control.has("right") { field.alignment = .right }
                if control.has("multiline") {
                    field.usesSingleLineMode = false
                    field.cell?.wraps = true
                    field.cell?.isScrollable = false
                } else {
                    field.cell?.isScrollable = true
                }
                view.addSubview(field)
                register(field, control)
                lastEdit = (control.id, field)
            case "combo" where !control.has("dropdownlist"):
                // 原版 CBS_DROPDOWN：入力できるコンボボックス（Grep ダイアログの条件・フォルダー 等。第 43 步）
                let box = SingleLineComboBox(frame: NSRect(x: frame.minX, y: frame.minY - 1, width: frame.width, height: 22))
                box.controlSize = .small
                box.font = Self.font
                box.completes = false
                box.usesDataSource = false
                box.numberOfVisibleItems = 15
                box.delegate = self
                box.target = self
                box.action = #selector(controlClicked(_:))
                view.addSubview(box)
                register(box, control)
            case "combo":
                let popup = NSPopUpButton(frame: NSRect(x: frame.minX, y: frame.minY - 1, width: frame.width, height: 22),
                                          pullsDown: false)
                popup.controlSize = .small
                popup.font = Self.font
                popup.target = self
                popup.action = #selector(controlClicked(_:))
                view.addSubview(popup)
                register(popup, control)
            case "spin":
                // 原版的 Spin 跟在前一个数值框的右边（UDS_AUTOBUDDY | UDS_ALIGNRIGHT）
                guard let edit = lastEdit else { continue }
                let buddyID = edit.0, buddy = edit.1
                // 第 68 步：原版 UDS_ALIGNRIGHT は数値欄の右端の内側に上下ボタンを置き、数値欄をその分縮める。
                // 同じように、上下ボタンの右端を元の数値欄の右端にそろえる（右隣の「分ごと」等が原版の位置のまま）
                if buddy.frame.width - 16 >= 24 {
                    buddy.frame.size.width -= 16
                } else {
                    // 分组框の枠線・ページの端からはみ出すときは、数値欄を縮めて中に収める（第 41 步）
                    let edge = (enclosingGroup(buddy.frame).map { $0.maxX - Self.groupMargin } ?? view.frame.width)
                    let overflow = buddy.frame.maxX + 1 + 15 - edge
                    if overflow > 0 && buddy.frame.width - overflow >= 24 { buddy.frame.size.width -= overflow }
                }
                let stepper = NSStepper(frame: NSRect(x: buddy.frame.maxX + 1, y: buddy.frame.minY - 2, width: 15, height: buddy.frame.height + 4))
                stepper.controlSize = .small
                stepper.valueWraps = false
                stepper.minValue = 0
                stepper.maxValue = Double(Int32.max)
                stepper.target = self
                stepper.action = #selector(stepperClicked(_:))
                view.addSubview(stepper)
                steppers[buddyID] = stepper
                stepperBuddies[ObjectIdentifier(stepper)] = buddyID
                if control.id != "IDC_STATIC" { controls[control.id] = stepper }
            case "tree":
                // 原版 SysTreeView32（共通設定 > メインメニュー，第 41 步）
                let scroll = NSScrollView(frame: frame)
                scroll.borderType = .bezelBorder
                scroll.hasVerticalScroller = true
                let tree = PropTree()
                tree.outline.tableColumns.first?.width = frame.width - 4	// 列は枠の幅いっぱい
                tree.outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
                tree.onSelect = { [weak self] in self?.onChange?(control.id) }
                trees[control.id] = tree
                scroll.documentView = tree.outline
                view.addSubview(scroll)
                register(scroll, control)
                tree.outline.setAccessibilityIdentifier(control.id + "_outline")
            case "list", "listview":
                let scroll = PropListScrollView(frame: frame)
                scroll.borderType = .bezelBorder
                scroll.hasVerticalScroller = true
                let list = PropList(header: control.kind == "listview")
                if control.kind == "list" { list.table.tableColumns.first?.width = frame.width - 4 }	// ListBox の列は枠の幅いっぱい
                list.keepsSelection = control.kind == "list"
                list.onSelect = { [weak self] in self?.onChange?(control.id) }
                lists[control.id] = list
                scroll.documentView = list.table
                view.addSubview(scroll)
                register(scroll, control)
                list.table.setAccessibilityIdentifier(control.id + "_table")
            case "slider":
                // 原版 msctls_trackbar32（タイプ別設定 > ウィンドウ の背景画像の透明度，第 40 步）
                let slider = NSSlider(value: 0, minValue: 0, maxValue: 100, target: self, action: #selector(controlClicked(_:)))
                slider.controlSize = .small
                slider.frame = NSRect(x: frame.minX, y: frame.midY - 10, width: frame.width, height: 20)
                view.addSubview(slider)
                register(slider, control)
            case "progress":
                // 第 76 步：原版 msctls_progress32（すべて置換の「置換中」）。値は 0〜100
                let bar = NSProgressIndicator(frame: NSRect(x: frame.minX, y: frame.midY - 6, width: frame.width, height: 12))
                bar.style = .bar
                bar.isIndeterminate = false
                bar.minValue = 0
                bar.maxValue = 100
                bar.controlSize = .small
                view.addSubview(bar)
                register(bar, control)
            case "hotkey":
                let field = NSTextField(frame: frame)
                field.font = Self.font
                field.controlSize = .small
                field.isEditable = false
                view.addSubview(field)
                register(field, control)
            default:
                continue	// アイコン等
            }
        }

        for (_, radios) in radioGroups.sorted(by: { $0.key < $1.key }) {
            let union = radios.map { $0.1 }.reduce(radios[0].1) { $0.union($1) }
            let container = PropRadioGroupView(frame: union)
            for (button, frame) in radios {
                button.frame = frame.offsetBy(dx: -union.minX, dy: -union.minY)
                if !button.title.contains("\n") && button.cell?.wraps != true {	// 文字の幅に（チェックボックスと同じ）
                    button.frame.size.width = min(button.frame.width, ceil(button.fittingSize.width) + 2)
                }
                container.addSubview(button)
            }
            view.addSubview(container)
        }

        // それでも文字が入らないボタン（「(1)...」等）は、左隣の入力欄を少し縮めて場所を作る（第 41 步）
        for case let button as NSButton in view.subviews where button.bezelStyle == .rounded && button.fittingSize.width > button.frame.width {
            let shortage = ceil(button.fittingSize.width - button.frame.width)
            guard let field = view.subviews.compactMap({ $0 as? NSTextField }).first(where: {
                $0.isEditable && abs($0.frame.midY - button.frame.midY) < 6 && $0.frame.maxX <= button.frame.minX + 6
                    && button.frame.minX - $0.frame.maxX < 12 && $0.frame.width > shortage * 4 }) else { continue }
            field.frame.size.width -= shortage
            button.frame.origin.x -= shortage
            button.frame.size.width += shortage
        }

        // それでも文字が入らない 1 行の説明（中国語「DLL文件(M)」等）は、右隣の入力欄の左端を右へずらす。
        // 同じ列（左端と幅が同じ）の入力欄も一緒にずらして揃える（第 48 步）
        let fields = view.subviews.compactMap { $0 as? NSTextField }.filter { $0.isEditable }
        for label in view.subviews.compactMap({ $0 as? NSTextField }) where !label.isEditable && !label.isHidden
            && label.cell?.wraps == false && (label.alignment == .left || label.alignment == .natural)
            && label.fittingSize.width > label.frame.width + 0.5 {
            let shortage = ceil(label.fittingSize.width - label.frame.width)
            guard let field = fields.first(where: { abs($0.frame.midY - label.frame.midY) < 6 && $0.frame.minX >= label.frame.maxX - 2
                && $0.frame.minX - label.frame.maxX < 12 && $0.frame.width > shortage * 4 }) else { continue }
            let column = fields.filter { abs($0.frame.minX - field.frame.minX) < 1 && abs($0.frame.width - field.frame.width) < 1 }
            for f in column {
                f.frame.origin.x += shortage
                f.frame.size.width -= shortage
            }
            label.frame.size.width += shortage
        }

        // 横に並んだボタンの間を 4 点以上あける（余白のあるほうを縮める）（第 41 步）
        let pushButtons = view.subviews.compactMap { $0 as? NSButton }.filter { $0.bezelStyle == .rounded }.sorted { $0.frame.minX < $1.frame.minX }
        for (i, left) in pushButtons.enumerated() {
            for right in pushButtons[(i + 1)...] where abs(left.frame.midY - right.frame.midY) < 6 && right.frame.minX >= left.frame.minX {
                let deficit = 4 - (right.frame.minX - left.frame.maxX)
                guard deficit > 0, right.frame.minX - left.frame.maxX < 20 else { continue }
                let rightSlack = right.frame.width - ceil(right.fittingSize.width)
                let leftSlack = left.frame.width - ceil(left.fittingSize.width)
                let fromRight = min(deficit, max(0, rightSlack))
                right.frame.origin.x += fromRight
                right.frame.size.width -= fromRight
                let rest = deficit - fromRight
                if rest > 0 { left.frame.size.width -= min(rest, max(0, leftSlack)) }
            }
        }

        // 上下ボタン（原版は数値の欄の中に描く）に重なった右隣の説明（「ドット」等）は、ボタンの右へずらす（第 41 步）
        for stepper in steppers.values {
            for label in view.subviews.compactMap({ $0 as? NSTextField }) where !label.isEditable && label.frame.intersects(stepper.frame)
                && label.frame.minX > stepper.frame.minX - 8 {
                label.frame.origin.x = stepper.frame.maxX + 2
            }
        }

        // 場所を作り終わっても字が切れるボタン（途中で見ると、後で広がる「(1)...」なども小さくしてしまう）
        for case let button as NSButton in view.subviews where button.bezelStyle == .rounded && !(button is NSPopUpButton)
            && button.fittingSize.width > button.frame.width {
            Self.shrinkCutTitle(button)
        }

        alignLabels()

        // 模板里的初始状态
        for control in definition.controls where control.id != "IDC_STATIC" {
            if control.has("hidden") { controls[control.id]?.isHidden = true }
            if control.has("disabled") { setEnabled(control.id, false) }
        }
        for control in definition.controls where control.id == "IDC_STATIC" && control.has("hidden") {
            if let text = control.key ?? control.text, let label = labels[text] { label.isHidden = true }
        }
    }

    /// 1 行の文字が枠に入らないときは右に広げる（原版の対話框単位は Windows の文字の幅で、Mac の文字は少し広い）。ページの外には出さない
    private func widened(_ frame: NSRect, for control: NSControl, multiline: Bool) -> NSRect {
        guard !multiline else { return frame }
        return widened(frame, original: frame, needed: ceil(control.fittingSize.width))
    }

    /// 広げる所がなくて字が切れるボタンは、字を少し小さくする（第 9 次全面测试 D52：macOS 15 のボタンは左右の余白が広く、中国語の
    /// 「底部添加(B)」が切れた）。ボタンがほしがる幅（fittingSize。余白も入る）ではなく、字を描く所の幅で見る：余白が狭いだけのボタンはそのまま
    static func shrinkCutTitle(_ button: NSButton) {
        guard let cell = button.cell as? NSButtonCell else { return }
        let room = cell.titleRect(forBounds: button.bounds).width	// 切れているときは、字を描ける幅いっぱい
        guard cell.attributedTitle.size().width > room + 0.5 else { return }	// 入っている（切れているときは 2 点以上足りない）
        var size = font.pointSize
        while size > 9, cell.attributedTitle.size().width > room {
            size -= 0.5
            button.font = NSFont(descriptor: font.fontDescriptor, size: size) ?? font
        }
    }

    /// frame（original は原版の枠）を needed の幅まで広げる。右は同じ高さの右隣の控件の手前・ページの右端まで。
    /// それでも足りないときは、左に空きがあれば左へずらす（ほかの控件と重ならない範囲で）
    private func widened(_ frame: NSRect, original: NSRect, needed: CGFloat) -> NSRect {
        guard needed > frame.width else { return frame }
        var result = frame
        var limit = view.frame.width
        var leftLimit: CGFloat = 0
        if let group = enclosingGroup(original) {
            limit = group.maxX - Self.groupMargin
            leftLimit = group.minX + Self.groupMargin
        }
        for other in definition.controls where other.kind != "group" {
            let r = Self.rect(other.frame)
            guard r != original, r.maxY > original.minY, r.minY < original.maxY else { continue }
            if r.minX >= original.maxX - 1 { limit = min(limit, r.minX - 4) }
            if r.maxX <= original.minX + 1 {
                // 左隣のチェックボックスは文字の幅に縮めてあるので、その右端まで使える（第 48 步：中国語「Tab键(T)」）
                var edge = r.maxX
                if other.kind == "check", let left = controls[other.id], left.superview === view { edge = min(edge, left.frame.maxX) }
                if other.kind == "radio", let left = controls[other.id] as? NSButton, !left.title.contains("\n") {
                    // ラジオボタンも文字の幅に縮める（下の radioGroups）
                    edge = min(edge, r.minX + ceil(left.fittingSize.width) + 2)
                }
                leftLimit = max(leftLimit, edge + 4)
            }
        }
        result.size.width = min(needed, max(frame.width, limit - frame.minX))
        let shortage = needed - result.width
        if shortage > 0 && result.minX > leftLimit {
            let move = min(shortage, result.minX - leftLimit)
            result.origin.x -= move
            result.size.width += move
        }
        return result
    }

    /// 第 113 步（全面重测）：何行かの説明が全部見えるように高さを足す。英語・中国語の語言包の枠は日本語より低いことがあり
    /// （共通設定 > ウィンドウ「NB: Tab-Bar display / is in the tab bar tab」は 17 単位）、Mac の文字では 2 行目が切れていた。
    /// 下の控件・分组框の枠の手前まで下へ伸ばし、それでも足りないときは上の控件の手前まで上へずらす
    private func heightened(_ label: NSTextField, original: NSRect) -> NSRect {
        var result = label.frame
        guard let cell = label.cell else { return result }
        let needed = ceil(cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: result.width, height: 10_000)).height)
        guard needed > result.height else { return result }
        var bottom = view.frame.height, top: CGFloat = 0
        if let group = enclosingGroup(original) {
            bottom = group.maxY - Self.groupMargin
            top = group.minY + Self.points(9)	// 組枠の題名の下
        }
        for other in definition.controls where other.kind != "group" {
            let r = Self.rect(other.frame)
            guard r != original, r.minX < result.maxX - 1, r.maxX > result.minX + 1 else { continue }
            if r.minY >= original.maxY - 1 {
                // 広げた・作り直した控件は Mac での本当の枠で（code-review）
                let minY = controls[other.id].flatMap { $0.superview === view ? $0.frame.minY : nil }.map { min($0, r.minY) } ?? r.minY
                bottom = min(bottom, minY)
            }
            if r.maxY <= original.minY + 1 {
                // チェックボックスの本当の高さ（原版の枠より低いことがある）
                let maxY = controls[other.id].map { min($0.frame.maxY, r.maxY) } ?? r.maxY
                top = max(top, maxY)
            }
        }
        result.size.height = max(result.height, min(needed, bottom - result.minY))
        if result.height < needed {
            let move = min(needed - result.height, max(0, result.minY - top))
            result.origin.y -= move
            result.size.height += move
        }
        return result
    }

    /// 項目を入れた下拉框が全部の項目を見せられるように広げる（第 41 步）
    private func fitPopup(_ id: String) {
        guard let popup = controls[id] as? NSPopUpButton, let control = definition.controls.first(where: { $0.id == id }) else { return }
        // 原版の高さは開いたリストの分まで含むので、分组框・隣の控件は閉じたときの高さで探す（第 48 步：分组框からはみ出さない）
        var original = Self.rect(control.frame)
        original.size.height = min(original.height, popup.frame.height)
        let base = NSRect(x: original.minX, y: popup.frame.minY, width: original.width, height: popup.frame.height)
        popup.frame = widened(base, original: original, needed: ceil(popup.fittingSize.width))
    }

    /// ボタンの左右の余白：4 点まで。同じ高さにある隣の控件との間の半分を超えない
    /// 分组框の枠線と中の控件の間（点）
    static let groupMargin: CGFloat = 6

    /// この枠（原版の位置）を中に含む一番小さい分组框
    private func enclosingGroup(_ original: NSRect) -> NSRect? {
        definition.controls.filter { $0.kind == "group" }.map { Self.rect($0.frame) }
            .filter { $0.contains(original.insetBy(dx: 1, dy: 1)) }
            .min { $0.width * $0.height < $1.width * $1.height }
    }

    private func buttonMargins(_ frame: NSRect, id: String) -> (CGFloat, CGFloat) {
        var left: CGFloat = 4, right: CGFloat = 4
        if let group = enclosingGroup(frame) {
            left = min(left, max(0, frame.minX - (group.minX + Self.groupMargin)))
            right = min(right, max(0, group.maxX - Self.groupMargin - frame.maxX))
        }
        // ページの右端・左端の外には出さない（第 57 步：IDD_CTRLCODE のヘルプは右端から 2 単位）
        left = min(left, max(0, frame.minX))
        right = min(right, max(0, view.frame.width - frame.maxX))
        for other in definition.controls where other.id != id && other.kind != "group" {
            let r = Self.rect(other.frame)
            guard r.maxY > frame.minY, r.minY < frame.maxY else { continue }
            // 隣との間は 4 点以上残す
            if r.maxX <= frame.minX { left = min(left, max(0, (frame.minX - r.maxX - 4) / 2)) }
            if r.minX >= frame.maxX { right = min(right, max(0, (r.minX - frame.maxX - 4) / 2)) }
        }
        return (left, right)
    }

    private func setUpButton(_ button: NSButton, multiline: Bool) {
        button.controlSize = .small
        button.font = Self.font
        if multiline {
            button.cell?.wraps = true
            button.cell?.lineBreakMode = .byWordWrapping
        }
    }

    private func register(_ view: NSView, _ control: PropDialogs.Control) {
        guard control.id != "IDC_STATIC" else { return }
        controls[control.id] = view
        view.identifier = NSUserInterfaceItemIdentifier(control.id)
        view.setAccessibilityIdentifier(control.id)
    }

    // MARK: 动作

    @objc private func controlClicked(_ sender: NSView) {
        guard let id = sender.identifier?.rawValue else { return }
        if let button = sender as? NSButton, isRadio(button), button.state == .on { uncheckSiblings(of: button) }
        onChange?(id)
        // 第 4 次全面重测：入力できるコンボボックスで Return を押すと動作（ここ）が呼ばれるだけで、既定のボタンに届かない。
        // 原版は Return で DEFPUSHBUTTON（Grep の「検索」等）。一覧を開いているときの Return は項目を選ぶだけ（原版も同じ）
        if let box = sender as? NSComboBox, Self.returnPressesDefault(event: NSApp.currentEvent, listWasOpen: comboListOpen.contains(id)) {
            if let cell = box.window?.defaultButtonCell {
                cell.performClick(box)
            } else if let ok = controls["IDOK"] as? NSButton, ok.keyEquivalent == "\r" {
                ok.performClick(box)
            }
        }
    }

    /// 一覧を開いているコンボボックス（Return が項目を選ぶだけのときを見分ける）
    private var comboListOpen: Set<String> = []

    /// コンボボックスの動作が Return・Enter で呼ばれ、一覧を開いていなければ既定のボタンを押す
    static func returnPressesDefault(event: NSEvent?, listWasOpen: Bool) -> Bool {
        guard let event, event.type == .keyDown, !listWasOpen else { return false }
        return event.keyCode == 36 || event.keyCode == 76
    }

    func comboBoxWillDismiss(_ notification: Notification) {
        guard let box = notification.object as? NSComboBox, let id = box.identifier?.rawValue else { return }
        // 閉じた直後の動作（同じ Return）まで「開いていた」とする
        DispatchQueue.main.async { [weak self] in self?.comboListOpen.remove(id) }
    }

    @objc private func pushButtonClicked(_ sender: NSView) {
        guard let id = sender.identifier?.rawValue else { return }
        // 第 49 步：「ヘルプ」（原版 IDC_BUTTON_HELP → MyWinHelp(HELP_CONTEXT)）
        if id == "IDC_BUTTON_HELP", HelpViewer.show(dialog: definition.dialog) { return }
        onButton?(id)
    }

    /// 控件的说明（第 49 步。原版的 p_helpids + Cshelp.txt）
    func contextHelpText(_ id: String) -> String? {
        HelpBook.shared?.popupText(dialog: definition.dialog, control: id)
    }

    @objc private func stepperClicked(_ sender: NSStepper) {
        guard let id = stepperBuddies[ObjectIdentifier(sender)] else { return }
        setText(id, String(sender.integerValue))
        onChange?(id)
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, let id = field.identifier?.rawValue else { return }
        if textLimits[id] != nil, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            let limited = text(id)
            if limited != field.stringValue { field.stringValue = limited }
        }
        if numberFields.contains(id) { Self.keepDigits(field, signed: signedFields.contains(id)) }
        if let stepper = steppers[id] { stepper.integerValue = stepperValue(id) }
        onChange?(id)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        if let id = (notification.object as? NSTextField)?.identifier?.rawValue { onEndEditing?(id) }
    }

    /// 数字の欄（原版 ES_NUMBER。欄に入ると IME も閉じる）：日本語入力のまま打った全角の数字は半角に、ほかの字は捨てる
    static func keepDigits(_ field: NSTextField, signed: Bool = false) {
        guard (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        let digits = halfWidth(field.stringValue).filter { ($0.isASCII && $0.isNumber) || (signed && $0 == "-") }
        if digits != field.stringValue { field.stringValue = digits }
    }

    static func halfWidth(_ text: String) -> String { text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text }

    /// 入力できる文字数（UTF-16）の上限（原版 EditCtl_LimitText。1.0.2）
    func setTextLimit(_ id: String, _ limit: Int) {
        textLimits[id] = limit
    }

    private func isRadio(_ button: NSButton) -> Bool {
        button.superview is PropRadioGroupView
    }

    private func uncheckSiblings(of button: NSButton) {
        for case let other as NSButton in button.superview?.subviews ?? [] where other !== button {
            other.state = .off
        }
    }

    // MARK: Tab キー

    /// Tab で移る順番を模板の順番（原版と同じ）にする。previous の次から始めて、最後の控件を返す
    /// （隠れている・灰色の控件は AppKit がとばす。ボタン・チェックボックスは macOS の「キーボードナビゲーション」が ON のとき）
    func linkKeyViews(after previous: NSView) -> NSView {
        var last = previous
        for control in definition.controls where control.kind != "group" && control.kind != "label" && control.id != "IDC_STATIC" {
            guard let target = controls[control.id] else { continue }
            let next = (target as? NSScrollView)?.documentView ?? target
            last.nextKeyView = next
            last = next
        }
        return last
    }

    // MARK: 原版的 Dlg 函数

    func control(_ id: String) -> NSView? {
        controls[id]
    }

    func label(_ text: String) -> NSTextField? {
        labels[text]
    }

    /// IsDlgButtonChecked
    func isChecked(_ id: String) -> Bool {
        (controls[id] as? NSButton)?.state == .on
    }

    /// CheckDlgButton
    func setChecked(_ id: String, _ on: Bool) {
        guard let button = controls[id] as? NSButton else { return }
        button.state = on ? .on : .off
        if on && isRadio(button) { uncheckSiblings(of: button) }
    }

    /// GetDlgItemInt(…, FALSE)：没有符号的数字。数字以外的文字时是 0
    func int(_ id: String) -> Int {
        let text = Self.halfWidth(self.text(id)).trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }), let value = UInt32(text) else { return 0 }
        return Int(value)
    }

    /// SetDlgItemInt
    func setInt(_ id: String, _ value: Int) {
        setText(id, String(value))
        steppers[id]?.integerValue = value
    }

    /// GetDlgItemText
    func text(_ id: String) -> String {
        let text = (controls[id] as? NSTextField)?.stringValue ?? ""
        guard let limit = textLimits[id], text.utf16.count > limit else { return text }
        let string = text as NSString
        return string.substring(to: string.rangeOfComposedCharacterSequence(at: limit).location)	// 字の途中では切らない
    }

    /// SetDlgItemText
    func setText(_ id: String, _ text: String) {
        (controls[id] as? NSTextField)?.stringValue = text
    }

    /// 「参照」で選んだファイル・フォルダー。長すぎて欄に入らなければ、知らせて前のまま（切れたパスを書かない）
    func setPath(_ id: String, _ path: String, isFolder: Bool = false) {
        if fits(id, path, isFolder: isFolder) { setText(id, path) }
    }

    /// 選んだパスが欄に入るか。長すぎれば知らせる
    func fits(_ id: String, _ path: String, isFolder: Bool = false) -> Bool {
        if let limit = textLimits[id], path.utf16.count > limit {
            EditorTextView.showMessage(isFolder ? L10n.tr("フォルダーのパスが長すぎます。もっと浅い場所のフォルダーを選んでください。", comment: "バックアップ（Mac 版）")
                                                : L10n.tr("ファイルのパスが長すぎます。もっと浅い場所のファイルを選んでください。", comment: "設定の「参照」（Mac 版）"), style: .warning)
            return false
        }
        return true
    }

    /// GetDlgItemInt(…, TRUE)：有符号的数字。数字以外的文字时是 0
    func signedInt(_ id: String) -> Int {
        let text = Self.halfWidth(self.text(id)).trimmingCharacters(in: .whitespaces)
        let digits = text.hasPrefix("-") ? String(text.dropFirst()) : text
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int32(text) else { return 0 }
        return Int(value)
    }

    /// 列表（原版 ListView 的 LVS_REPORT。测试也用）
    func tree(_ id: String) -> PropTree? {
        trees[id]
    }

    func list(_ id: String) -> PropList? {
        lists[id]
    }

    /// Combo_ResetContent、Combo_InsertString、Combo_SetCurSel
    func setItems(_ id: String, _ titles: [String], selected: Int) {
        if let box = controls[id] as? NSComboBox {	// 入力できるコンボボックス：一覧だけ入れ替える（文字はそのまま。第 43 步）
            box.removeAllItems()
            box.addItems(withObjectValues: titles)
            return
        }
        guard let popup = controls[id] as? NSPopUpButton else { return }
        popup.removeAllItems()
        popup.addItems(withTitles: titles)
        if titles.indices.contains(selected) { popup.selectItem(at: selected) }
        fitPopup(id)
    }

    /// Combo_GetCurSel
    func selectedIndex(_ id: String) -> Int {
        max(0, (controls[id] as? NSPopUpButton)?.indexOfSelectedItem ?? 0)
    }

    /// Combo_SetCurSel
    func select(_ id: String, _ index: Int) {
        (controls[id] as? NSPopUpButton)?.selectItem(at: index)
    }

    /// 每项带值的组合框（原版 Combo_AddString + Combo_SetItemData）。名字相同的项也都放进去。
    /// selectedValue 的项选上，没有时选 selectIfMissing（nil 时什么也不选）。选上了时 true
    @discardableResult
    func setTaggedItems(_ id: String, _ items: [(value: Int, title: String)], selectedValue: Int?, selectIfMissing: Int? = 0) -> Bool {
        guard let popup = controls[id] as? NSPopUpButton else { return false }
        popup.removeAllItems()
        return appendTaggedItems(id, items, selectedValue: selectedValue, selectIfMissing: selectIfMissing)
    }

    /// 在后面追加带值的项（原版 CCodePage::AddComboCodePages 等）。selectedValue 的项选上了时 true
    @discardableResult
    func appendTaggedItems(_ id: String, _ items: [(value: Int, title: String)], selectedValue: Int?, selectIfMissing: Int? = nil) -> Bool {
        guard let popup = controls[id] as? NSPopUpButton, let menu = popup.menu else { return false }
        var found = false
        for item in items {
            let menuItem = NSMenuItem(title: item.title, action: nil, keyEquivalent: "")
            menuItem.tag = item.value
            menu.addItem(menuItem)
            if !found, let selectedValue, item.value == selectedValue {
                popup.select(menuItem)
                found = true
            }
        }
        if !found, let selectIfMissing, popup.numberOfItems > selectIfMissing {
            popup.selectItem(at: selectIfMissing)
        }
        fitPopup(id)
        return found
    }

    /// 选中的项的值（原版 Combo_GetItemData(Combo_GetCurSel)）。没有选中时 nil
    func selectedTag(_ id: String) -> Int? {
        (controls[id] as? NSPopUpButton)?.selectedItem?.tag
    }

    /// 组合框的项的名字（测试用）
    func itemTitles(_ id: String) -> [String] {
        if let box = controls[id] as? NSComboBox {	// 入力できるコンボボックスの一覧（第 68 步）
            return (0..<box.numberOfItems).map { "\(box.itemObjectValue(at: $0))" }
        }
        return (controls[id] as? NSPopUpButton)?.itemTitles ?? []
    }

    /// トラックバーの位置（原版 SetTrackBarPos / GetTrackBarPos）
    func sliderValue(_ id: String) -> Int {
        (controls[id] as? NSSlider)?.integerValue ?? 0
    }

    func setSliderValue(_ id: String, _ value: Int) {
        (controls[id] as? NSSlider)?.integerValue = value
    }

    /// トラックバーの範囲（原版 SetTrackBarRange）
    func setSliderRange(_ id: String, _ range: ClosedRange<Int>) {
        guard let slider = controls[id] as? NSSlider else { return }
        slider.minValue = Double(range.lowerBound)
        slider.maxValue = Double(range.upperBound)
    }

    /// 上下按钮的范围（原版 SetUpDownRange）
    func setRange(_ id: String, _ range: ClosedRange<Int>) {
        guard let stepper = steppers[id] else { return }
        stepper.minValue = Double(range.lowerBound)
        stepper.maxValue = Double(range.upperBound)
        if range.lowerBound < 0 { signedFields.insert(id) }
        stepper.integerValue = stepperValue(id)
    }

    private func stepperValue(_ id: String) -> Int {
        signedFields.contains(id) ? signedInt(id) : int(id)
    }

    /// Mac 版不能用的控件：一直变灰
    func setUnavailable(_ ids: Set<String>, reason: String) {
        unavailable.formUnion(ids)
        for id in ids {
            applyEnabled(id, false)
            controls[id]?.toolTip = reason
            labels[id]?.toolTip = reason
        }
    }

    func isUnavailable(_ id: String) -> Bool {
        unavailable.contains(id)
    }

    /// EnableWindow。id 是控件的 ID，或者 IDC_STATIC 的标签的文字
    func setEnabled(_ id: String, _ on: Bool) {
        applyEnabled(id, on && !unavailable.contains(id))
    }

    /// 是否可用（测试用）
    func isEnabled(_ id: String) -> Bool {
        if let control = controls[id] as? NSControl { return control.isEnabled }
        if let scroll = controls[id] as? NSScrollView { return (scroll.documentView as? NSControl)?.isEnabled ?? false }
        if let label = labels[id] { return label.isEnabled }
        return false
    }

    /// 是否显示（测试用）。id は控件の ID、ラベル・组框の日本語の文字
    func isShown(_ id: String) -> Bool {
        guard let view = controls[id] ?? labels[id] ?? groups[id] else { return false }
        return !view.isHidden
    }

    /// 控件・ラベル・组框の位置（测试用。ページの座標、上が 0）
    func frame(of id: String) -> NSRect? {
        (controls[id] ?? labels[id] ?? groups[id])?.frame
    }

    /// 第 67 步：Mac 版にない機能の設定を隠す（差異表「做不到」：外部ヘルプ・排他制御）。ids は控件の ID、ラベル・组框の日本語の文字。
    /// 隠した所は詰める：下にある控件（横に重なるもの。within の组框があればその中だけ）を、隠した一番上の位置まで上げる
    func hideAndCollapse(_ ids: [String], within group: String? = nil) {
        var hidden: [NSView] = []
        for id in ids {
            for case let target? in [controls[id], labels[id], groups[id], steppers[id]] as [NSView?] {
                target.isHidden = true
                hidden.append(target)
            }
        }
        guard let top = hidden.map(\.frame.minY).min(), let bottom = hidden.map(\.frame.maxY).max(),
              let left = hidden.map(\.frame.minX).min(), let right = hidden.map(\.frame.maxX).max() else { return }
        let box = group.flatMap { groups[$0] }
        let area = box?.frame ?? view.bounds
        let below = view.subviews.filter { target in
            !target.isHidden && target !== box && target.frame.minY >= bottom - 2
                && target.frame.maxX > left && target.frame.minX < right
                && area.contains(NSPoint(x: target.frame.midX, y: target.frame.midY))
        }
        guard let next = below.map(\.frame.minY).min(), next > top else { return }
        // 第 68 步：上下ボタン（数値欄より 2 点上から始まる）は数値欄と一緒に動かす
        var moving = below
        for (id, stepper) in steppers where !moving.contains(where: { $0 === stepper }) {
            if let buddy = controls[id], moving.contains(where: { $0 === buddy }) { moving.append(stepper) }
        }
        for target in moving { target.frame.origin.y -= next - top }
        // 第 68 步の確認：组框の中を詰めたら组框も縮める（下に空白を残さない）
        if let box { box.frame.size.height -= next - top }
    }

    /// 组框の題（key は原版の題）
    func groupTitle(_ key: String) -> String? { groups[key]?.title }

    func setGroupTitle(_ key: String, _ title: String) { groups[key]?.title = title }

    /// ShowWindow + EnableWindow（原版 CPropBackup 的 ShowEnable）
    func showEnable(_ id: String, show: Bool, enable: Bool) {
        let target = controls[id] ?? labels[id]
        target?.isHidden = !show
        if let stepper = steppers[id] { stepper.isHidden = !show }
        setEnabled(id, enable && show)
    }

    /// 页里的全部控件变灰（以后的步骤移植的页）
    func disableAll(reason: String) {
        setUnavailable(Set(controls.keys).union(labels.keys), reason: reason)
    }

    private func applyEnabled(_ id: String, _ on: Bool) {
        let target = controls[id] ?? labels[id]
        if let field = target as? NSTextField, !field.isEditable, !field.isBezeled {
            // 标签：文字变灰
            field.isEnabled = on
            field.textColor = on ? .labelColor : .disabledControlTextColor
        } else if let control = target as? NSControl {
            control.isEnabled = on
        } else if let scroll = target as? NSScrollView {
            (scroll.documentView as? NSControl)?.isEnabled = on
            // 第 68 步：原版の無効なリストは文字が灰色
            // （reloadData は選択が消えることがあるので、表示中の文字の色だけ換える）
            if let table = scroll.documentView as? NSTableView { Self.setTableTextEnabled(table, on) }
        } else if let box = target as? NSBox {
            // 第 68 步：原版の無効な组框（「辞書ファイル一覧」等）は見出しが灰色
            Self.setBoxEnabled(box, on)
        }
        steppers[id]?.isEnabled = on
    }

    /// 表示中の行の文字（選んだ項目の反転表示は除く）を灰色に・元に
    static func setTableTextEnabled(_ table: NSTableView, _ on: Bool) {
        table.enumerateAvailableRowViews { rowView, _ in
            for case let label as NSTextField in rowView.subviews where !label.drawsBackground {
                label.textColor = on ? .labelColor : .disabledControlTextColor
            }
        }
    }

    /// 组框の見出しを灰色に（原版 EnableWindow(组框)）。isBoxEnabled で読める
    static func setBoxEnabled(_ box: NSBox, _ on: Bool) {
        guard let cell = box.titleCell as? NSCell else { return }
        cell.isEnabled = on
        (cell as? NSTextFieldCell)?.textColor = on ? .labelColor : .disabledControlTextColor
        box.needsDisplay = true
    }

    static func isBoxEnabled(_ box: NSBox) -> Bool {
        (box.titleCell as? NSCell)?.isEnabled ?? true
    }

    /// 第 68 步：上下ボタンだけ使える・使えないにする（原版は数値欄だけ EnableWindow して、上下ボタンはそのままのことがある）
    func setStepperEnabled(_ buddyID: String, _ on: Bool) {
        steppers[buddyID]?.isEnabled = on
    }

    /// 数値欄の上下ボタン（测试用）
    func stepper(_ buddyID: String) -> NSStepper? {
        steppers[buddyID]
    }

    /// 第 68 步：入力できるコンボボックスの一覧を開く直前（原版 CBN_DROPDOWN）
    var onDropDown: ((String) -> Void)?

    func comboBoxWillPopUp(_ notification: Notification) {
        guard let box = notification.object as? NSComboBox, let id = box.identifier?.rawValue else { return }
        comboListOpen.insert(id)
        onDropDown?(id)
    }
}

// MARK: - 列表

/// 原版的 ListView（LVS_REPORT | LVS_SINGLESEL）：几列的文字，一次选一行
final class PropList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let table = PropTableView()
    /// 每行的文字（列的顺序）
    private(set) var rows: [[String]] = []
    /// 选择变了（原版 LVN_ITEMCHANGED）
    var onSelect: (() -> Void)?
    /// 自己画的格子（原版 LBS_OWNERDRAWFIXED。タイプ別設定 > カラー 的色指定列表等，第 40 步）。nil 时是文字
    var cellView: ((_ row: Int, _ column: Int) -> NSView?)?
    /// 点了格子（原版的 WM_LBUTTONUP）、双击（WM_LBUTTONDBLCLK）、右键（WM_RBUTTONDOWN）
    var onClick: ((_ row: Int, _ column: Int) -> Void)?
    var onDoubleClick: ((_ row: Int, _ column: Int) -> Void)?
    var onRightClick: ((_ row: Int, _ column: Int) -> Void)?
    /// 列の文字の寄せ（原版 LVCFMT_LEFT・CENTER・RIGHT。指定のない列は左）
    var columnAlignments: [NSTextAlignment] = []
    /// 空いた所を押しても選択を残す（原版の ListBox。ListView は選択がなくなる）
    var keepsSelection = false
    private var notifying = true

    init(header: Bool) {
        super.init()
        if !header { table.headerView = nil }
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.rowHeight = 17
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("0"))
        column.title = ""	// 既定の「Field」を出さない（第 48 步）
        table.addTableColumn(column)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked(_:))
        table.doubleAction = #selector(doubleClicked(_:))
        table.onRightClick = { [weak self] row, column in self?.onRightClick?(row, column) }
        table.onMoveKey = { [weak self] key in self?.moveSelection(key) ?? false }
    }

    /// 第 7 次全面重测（S60）：LVS_LIST の一覧で矢印・Home・End・Page Up・Page Down の選択の移動
    /// （ほかの一覧は NSTableView が動かす）。処理したら true
    private func moveSelection(_ key: NSEvent.SpecialKey) -> Bool {
        let moves: [NSEvent.SpecialKey] = [.upArrow, .downArrow, .leftArrow, .rightArrow, .home, .end, .pageUp, .pageDown]
        guard isMultiColumn, moves.contains(key) else { return false }
        guard !rows.isEmpty else { return true }
        let last = rows.count - 1
        guard multiSelected >= 0 else {
            select(key == .end ? last : 0)
            return true
        }
        let target: Int
        switch key {
        case .upArrow: target = multiSelected - 1
        case .downArrow: target = multiSelected + 1
        case .leftArrow, .pageUp: target = multiSelected - rowsPerColumn
        case .rightArrow, .pageDown: target = multiSelected + rowsPerColumn
        case .home: target = 0
        case .end: target = last
        default: return false
        }
        // 左右で外に出るときは動かない（原版 LVS_LIST）。Page Up・Page Down は端まで
        let page = key == .pageUp || key == .pageDown
        guard page || rows.indices.contains(target) else { return true }
        let index = min(max(0, target), last)
        if index != multiSelected { select(index) }
        return true
    }

    @objc private func clicked(_ sender: Any?) {
        guard table.clickedRow >= 0 else { return }
        if isMultiColumn {
            guard let item = item(row: table.clickedRow, column: table.clickedColumn) else { return }
            select(item)
            onClick?(item, 0)
            return
        }
        onClick?(table.clickedRow, table.clickedColumn)
    }

    @objc private func doubleClicked(_ sender: Any?) {
        guard table.clickedRow >= 0 else { return }
        if isMultiColumn {
            guard let item = item(row: table.clickedRow, column: table.clickedColumn) else { return }
            onDoubleClick?(item, 0)
            return
        }
        onDoubleClick?(table.clickedRow, table.clickedColumn)
    }

    // MARK: 第 68 步：LVS_LIST（項目を上から下へ並べ、下まで来たら右の列へ。横にスクロール。共通設定 > 強調キーワード の一覧）

    /// LVS_LIST の表示
    private(set) var isMultiColumn = false
    /// 1 列の項目数（一覧の高さに入る数）
    private(set) var rowsPerColumn = 1
    /// LVS_LIST で選んでいる項目（-1 はなし）
    private var multiSelected = -1
    private var scrollerStyleObserver: NSObjectProtocol?

    deinit {
        if let scrollerStyleObserver { NotificationCenter.default.removeObserver(scrollerStyleObserver) }
    }

    func setMultiColumn() {
        isMultiColumn = true
        table.headerView = nil
        table.style = .plain
        table.selectionHighlightStyle = .none
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.allowsColumnReordering = false
        table.allowsColumnResizing = false
        table.usesAlternatingRowBackgroundColors = false
        table.enclosingScrollView?.hasHorizontalScroller = true
        table.enclosingScrollView?.autohidesScrollers = true
        // 第 74 步（第 73 步差異表 8）：列が入りきらないときの横のスクロールバーはいつも出す形（原版 LVS_LIST。
        // 重ねて出す形だとスクロール中しか出ず、右にまだ列があることが分からない）。マウスをつなぐ・外すと macOS が戻すので、そのたびに入れ直す
        (table.enclosingScrollView as? PropListScrollView)?.keepsLegacyScrollers = true
        layoutColumns()
    }

    /// 表示の列数（LVS_LIST のとき）
    var displayColumnCount: Int { isMultiColumn ? table.numberOfColumns : 1 }

    /// 表示の行・列 → 項目の番号（無ければ nil）
    func item(row: Int, column: Int) -> Int? {
        guard row >= 0, column >= 0, row < rowsPerColumn else { return nil }
        let index = column * rowsPerColumn + row
        return rows.indices.contains(index) ? index : nil
    }

    /// 列の数・幅を項目に合わせる（原版 LVS_LIST：列の幅は一番長い項目の幅）
    private func layoutColumns() {
        guard isMultiColumn else { return }
        let rowHeight = table.rowHeight + table.intercellSpacing.height
        // 横のスクロールバーの分を除いた高さ（バーが出ているかどうかに関係なく同じ行数）
        var area = NSSize(width: 0, height: 200)
        if let scroll = table.enclosingScrollView {
            area = NSScrollView.contentSize(forFrameSize: scroll.frame.size, horizontalScrollerClass: NSScroller.self,
                                            verticalScrollerClass: nil, borderType: scroll.borderType,
                                            controlSize: .regular, scrollerStyle: .legacy)
        }
        let height = area.height
        rowsPerColumn = max(1, Int(height / rowHeight))
        let font = PropPage.font
        var width: CGFloat = 60
        for row in rows { width = max(width, ceil(((row.first ?? "") as NSString).size(withAttributes: [.font: font]).width) + 16) }
        let count = max(1, (rows.count + rowsPerColumn - 1) / rowsPerColumn)
        // 第 72 步（差異表 40）：見えている幅に入る列は切れずに出るように、見える列の数で幅を割り振る（右端で列が途中で切れない）
        let visibleWidth = area.width - table.intercellSpacing.width
        let spacing = table.intercellSpacing.width
        if visibleWidth > width {
            let fit = max(1, Int((visibleWidth + spacing) / (width + spacing)))
            width = floor((visibleWidth + spacing) / CGFloat(fit) - spacing)
        }
        for column in table.tableColumns { table.removeTableColumn(column) }
        for index in 0..<count {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(String(index)))
            column.title = ""
            column.width = width
            column.resizingMask = []
            table.addTableColumn(column)
        }
    }

    func tableView(_ tableView: NSTableView, selectionIndexesForProposedSelection proposed: IndexSet) -> IndexSet {
        // これがあると shouldSelectRow は呼ばれない（macOS の決まり）ので、isMultiColumn もここで見る
        isMultiColumn || (keepsSelection && proposed.isEmpty) ? tableView.selectedRowIndexes : proposed
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        !isMultiColumn
    }

    private func multiColumnCell(row: Int, column: Int) -> NSView {
        let index = item(row: row, column: column)
        let label = NSTextField(labelWithString: index.map { rows[$0].first ?? "" } ?? "")
        label.font = PropPage.font
        label.lineBreakMode = .byClipping
        if let index, index == multiSelected {
            label.drawsBackground = true
            label.backgroundColor = .selectedContentBackgroundColor
            label.textColor = .alternateSelectedControlTextColor
        } else if !table.isEnabled {
            label.textColor = .disabledControlTextColor
        }
        return label
    }

    /// 一行重画（自己画的格子的内容变了）
    func reloadRow(_ row: Int) {
        guard rows.indices.contains(row) else { return }
        if isMultiColumn {
            table.reloadData()
            return
        }
        table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
    }

    /// 列（原版 ListView_InsertColumn）。widths 是宽度（点）
    func setColumns(_ titles: [String], widths: [CGFloat]) {
        for column in table.tableColumns { table.removeTableColumn(column) }
        for (index, title) in titles.enumerated() {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(String(index)))
            column.title = title
            column.headerCell.font = PropPage.font
            if widths.indices.contains(index) { column.width = widths[index] }
            table.addTableColumn(column)
        }
    }

    /// 换掉全部的行。选择没有了（不通知）
    func setRows(_ rows: [[String]]) {
        self.rows = rows
        multiSelected = -1
        layoutColumns()
        notifying = false
        table.reloadData()
        table.deselectAll(nil)
        notifying = true
    }

    /// 选中的行。没有时 -1（原版 ListView_GetNextItem(…, LVNI_SELECTED)）
    var selectedRow: Int { isMultiColumn ? multiSelected : table.selectedRow }

    /// 选这一行（原版 ListView_SetItemState(…, LVIS_SELECTED)）。没有这行时什么也不做
    func select(_ row: Int) {
        guard rows.indices.contains(row) else { return }
        if isMultiColumn {
            multiSelected = row
            table.reloadData()
            table.scrollColumnToVisible(row / rowsPerColumn)
            if notifying { onSelect?() }
            return
        }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        isMultiColumn ? min(rows.count, rowsPerColumn) : rows.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let column = Int(tableColumn?.identifier.rawValue ?? "0") ?? 0
        if isMultiColumn { return multiColumnCell(row: row, column: column) }
        if let cellView, let view = cellView(row, column) { return view }
        let text = rows.indices.contains(row) && rows[row].indices.contains(column) ? rows[row][column] : ""
        let label = NSTextField(labelWithString: text)
        label.font = PropPage.font
        label.lineBreakMode = .byClipping	// 原版の ListBox・TreeView は省略記号を付けず切る
        if columnAlignments.indices.contains(column) { label.alignment = columnAlignments[column] }
        if !table.isEnabled { label.textColor = .disabledControlTextColor }	// 第 68 步：無効なリストは灰色
        return label
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if notifying { onSelect?() }
    }

    /// 見出しを押した（第 63 步：履歴とお気に入りの管理の並べ替え。原版 LVN_COLUMNCLICK）
    var onHeaderClick: ((_ column: Int) -> Void)?

    func tableView(_ tableView: NSTableView, didClick tableColumn: NSTableColumn) {
        guard let onHeaderClick, let column = Int(tableColumn.identifier.rawValue) else { return }
        onHeaderClick(column)
    }
}

/// ツリーの一項目（原版 TreeView の HTREEITEM）
class PropTreeNode {
    var title: String
    /// 下位項目を持てる（原版 cChildren：子菜单は空でも開ける）
    var canHaveChildren: Bool
    var children: [PropTreeNode] = []
    weak var parent: PropTreeNode?

    init(title: String, canHaveChildren: Bool) {
        self.title = title
        self.canHaveChildren = canHaveChildren
    }

    /// 同じ階層の兄弟（親が無いときはツリーの最上位）
    func siblings(in tree: PropTree) -> [PropTreeNode] {
        parent?.children ?? tree.roots
    }
}

/// ツリー（原版 SysTreeView32。共通設定 > メインメニュー，第 41 步）
final class PropTree: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let outline = PropOutlineView()
    var roots: [PropTreeNode] = []
    /// 選択が変わった（原版 TVN_SELCHANGED）
    var onSelect: (() -> Void)?
    /// ダブルクリック（原版 NM_DBLCLK）
    var onDoubleClick: ((PropTreeNode) -> Void)?
    private var notifying = true

    override init() {
        super.init()
        outline.headerView = nil
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("0"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.rowHeight = 17
        outline.allowsMultipleSelection = false
        outline.allowsEmptySelection = true
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.doubleAction = #selector(doubleClicked(_:))
    }

    @objc private func doubleClicked(_ sender: Any?) {
        guard let node = outline.item(atRow: outline.clickedRow) as? PropTreeNode else { return }
        onDoubleClick?(node)
    }

    /// 全部を描き直す（選択はそのまま、通知しない）
    func reload() {
        let selected = selectedNode
        notifying = false
        outline.reloadData()
        if let selected { select(selected, notify: false) }
        notifying = true
    }

    /// 一項目の表示を更新
    func reloadNode(_ node: PropTreeNode) {
        outline.reloadItem(node, reloadChildren: false)
    }

    var selectedNode: PropTreeNode? {
        outline.item(atRow: outline.selectedRow) as? PropTreeNode
    }

    /// この項目を選ぶ（親を開く）。nil は選択を外す
    func select(_ node: PropTreeNode?, notify: Bool = true) {
        let saved = notifying
        notifying = notify
        defer { notifying = saved }
        guard let node else {
            outline.deselectAll(nil)
            return
        }
        var ancestors: [PropTreeNode] = []
        var parent = node.parent
        while let p = parent {
            ancestors.insert(p, at: 0)
            parent = p.parent
        }
        for ancestor in ancestors { outline.expandItem(ancestor) }
        let row = outline.row(forItem: node)
        guard row >= 0 else { return }
        outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        outline.scrollRowToVisible(row)
    }

    func expand(_ node: PropTreeNode) {
        outline.expandItem(node)
    }

    /// 全開・全閉（原版 TreeView_ExpandAll）
    func expandAll(_ expand: Bool) {
        if expand {
            outline.expandItem(nil, expandChildren: true)
        } else {
            outline.collapseItem(nil, collapseChildren: true)
        }
    }

    func isExpanded(_ node: PropTreeNode) -> Bool {
        outline.isItemExpanded(node)
    }

    /// 見えている項目の題名（テスト用）
    var visibleTitles: [String] {
        (0..<outline.numberOfRows).compactMap { (outline.item(atRow: $0) as? PropTreeNode)?.title }
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? PropTreeNode)?.children.count ?? roots.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? PropTreeNode)?.children[index] ?? roots[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? PropTreeNode)?.canHaveChildren ?? false
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        let label = NSTextField(labelWithString: (item as? PropTreeNode)?.title ?? "")
        label.font = PropPage.font
        label.lineBreakMode = .byClipping	// 原版の ListBox・TreeView は省略記号を付けず切る
        return label
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        if notifying { onSelect?() }
    }
}

/// キー入力も通知するツリー（原版 CPropMainMenu::TreeViewProc の WM_KEYDOWN）
final class PropOutlineView: NSOutlineView {
    /// 文字キー（アクセスキーの設定）。処理したら true
    var onCharacter: ((String) -> Bool)?
    /// Delete・BackSpace（削除）
    var onDelete: (() -> Void)?
    /// F2（名前の編集）
    var onRename: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option])
        if flags.isEmpty, let chars = event.charactersIgnoringModifiers, let scalar = chars.unicodeScalars.first {
            switch Int(scalar.value) {
            case NSDeleteCharacter, NSBackspaceCharacter, NSDeleteFunctionKey:
                onDelete?()
                return
            case NSF2FunctionKey:
                onRename?()
                return
            default:
                if scalar.value > 0x20 && scalar.value < 0xF700, let onCharacter, onCharacter(String(scalar).uppercased()) { return }
            }
        }
        super.keyDown(with: event)
    }
}

/// 右键也通知的表（原版的 WM_RBUTTONDOWN）
final class PropTableView: NSTableView {
    var onRightClick: ((_ row: Int, _ column: Int) -> Void)?
    /// 文字キー（第 57 步：コントロールコードの入力の表記のキー。原版 LVN_KEYDOWN）。処理したら true
    var onCharacter: ((String) -> Bool)?
    /// Delete キー（第 63 步：履歴とお気に入りの管理の「選択項目削除」。原版 LVN_KEYDOWN の VK_DELETE）。処理したら true
    var onDeleteKey: (() -> Bool)?
    /// Space キー（原版 LVN_KEYDOWN・WM_KEYUP の VK_SPACE：強調キーワードの編集、文字色統一のチェック）。処理したら true
    var onSpaceKey: (() -> Bool)?
    /// 矢印・Home・End・Page Up・Page Down（第 7 次全面重测 S60：LVS_LIST の一覧）。処理したら true
    var onMoveKey: ((NSEvent.SpecialKey) -> Bool)?

    override func keyDown(with event: NSEvent) {
        if isEnabled, event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]),
           let key = event.specialKey, let onMoveKey, onMoveKey(key) { return }
        // ⌫（51）・⌦（117）
        if event.keyCode == 51 || event.keyCode == 117, let onDeleteKey, onDeleteKey() { return }
        if event.keyCode == 49, event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]), let onSpaceKey, onSpaceKey() { return }
        let flags = event.modifierFlags.intersection([.command, .control, .option])
        if flags.isEmpty, let onCharacter, let chars = event.charactersIgnoringModifiers, let scalar = chars.unicodeScalars.first,
           scalar.value > 0x20 && scalar.value < 0x7F, onCharacter(String(scalar).uppercased()) {
            return
        }
        super.keyDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point), column = self.column(at: point)
        if row >= 0, let onRightClick {
            // 第 7 次全面重测（S64）：選んでいる項目の上なら、複数の選択はそのまま（原版の ListView）
            if !selectedRowIndexes.contains(row) { selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
            onRightClick(row, column)
        } else {
            super.rightMouseDown(with: event)
        }
    }
}

/// スクロールバーをいつも出す形に固定できる一覧：マウスをつなぐ・外すときに macOS が形を変えようとしても受けつけない
final class PropListScrollView: NSScrollView {
    var keepsLegacyScrollers = false {
        didSet { if keepsLegacyScrollers { super.scrollerStyle = .legacy } }
    }
    override var scrollerStyle: NSScroller.Style {
        get { super.scrollerStyle }
        set { super.scrollerStyle = keepsLegacyScrollers ? .legacy : newValue }
    }
}
