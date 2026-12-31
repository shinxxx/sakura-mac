// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib

import AppKit
import EditorBridge

/// 起動時のコマンドライン引数（计划第 63 步。原版 _main/CCommandLine.cpp と CNormalProcess::InitializeProcess の適用）。
///
/// 解析は原版と同じ：
/// - オプションは「-」で始まり大文字小文字を区別しない。値を取るものは「-X=値」か「-X:値」。値の前後の「"」は取り除く。
///   値が空のときはオプションとして扱わない（-GREPR・-PROF を除く）。知らないオプションは読み飛ばす。
/// - 「--」より後ろはすべてファイル名。「"-…"」と引用符で囲んだオプションも使える。
/// - ファイル名の「""」は「"」、先頭の「file:///」は取り除き、相対パスはカレントディレクトリから。2 つ目以降のファイルも開く。
/// - -@=ファイル は応答ファイル：中の行をつなげて、もう一度解析する（原版 ParseCommandLine の bResponse。応答ファイルの中の -@ は無視）。
///
/// Mac 版の違い：
/// - 引数は OS が空白で分けたもの（原版は 1 本の文字列を自分で分ける。応答ファイルは原版と同じく自分で分ける）。
/// - App のコマンドライン引数を受け取るのは起動するときだけ（`open -a "Sakura Editor" --args -Y=10 file.txt`、
///   または App の中の実行ファイルを直接起動）。起動済みのときは OS が新しく起動しない（-n で別に起動したときは別の App）。
/// - AppKit・XCTest が付ける「-NSxxx 値」「-Apple… 値」「-com.apple… 値」「-XC… 値」と、テスト用の「-Sakura… 値」の組は読み飛ばす。
/// - 沙盒：引数で渡したファイルは許可がないと開けない（Finder・`open` で渡したファイルは許可がある）。開けないときはふつうのエラー。
///   引数のオプションは `open` で渡したファイルにも使う（起動のときに開いたファイル）。
/// - -WX・-WY は画面の左上から（原版と同じ向き）、-SX・-SY は窓口の大きさ（ポイント。原版と同じく 1 引いた値）。
/// - -GROUP は起動のときにはまだ窓口がないので何もしない（原版はほかのエディタの窓口のグループに入る）。
/// - -NOWIN は窓口を開かずに起動する（原版はタスクトレイだけで起動）。
/// - -GOPT の U（標準出力）は Grep の結果を標準出力に書いて App を終える（原版と同じ）。
struct CommandLineOptions: Equatable {
    // 原版 EditInfo（m_fi）
    var path = ""						// 1 つ目のファイル（原版 m_fi.m_szPath）
    var files: [String] = []			// 2 つ目以降（原版 m_vFiles）
    var cursorX = -1, cursorY = -1		// -X・-Y（0 開始）
    var viewLeftCol = -1, viewTopLine = -1	// -VX・-VY（0 開始）
    var windowSizeX = -1, windowSizeY = -1	// -SX・-SY（原版と同じく値 − 1）
    var windowOriginX: Int?, windowOriginY: Int?	// -WX・-WY（なしは nil。原版 CW_USEDEFAULT）
    var charCode = 99					// -CODE（原版 CODE_AUTODETECT）
    var docType = ""					// -TYPE（拡張子。最大 MAX_DOCTYPE_LEN 7 文字）
    // 原版 GrepInfo（m_gi）
    var grepKey = "", grepReplacement = "", grepFile = "", grepFolder = ""
    var grepReplace = false
    var grepCurFolder = false, grepStdout = false, grepHeader = true, grepSubFolder = false
    var grepMatchCase = false, grepRegularExpression = false, grepWholeWord = false
    var grepCharSet = 0					// -GCODE（原版 m_gi.nGrepCharSet の初期値 CODE_SJIS）
    var grepOutputLineType = 0, grepOutputStyle = 1
    var grepFileOnly = false, grepBaseFolder = false, grepSeparateFolder = false
    var grepPaste = false, grepBackup = false, grepExceptFileRegexp = false
    // フラグ
    var viewMode = false				// -R
    var noWindow = false				// -NOWIN
    var grepMode = false				// -GREPMODE
    var grepDialog = false				// -GREPDLG
    /// -GOPT=U：結果を標準出力に出したら終わる（ダイアログを出すときは、ふつうに使い続ける）
    var quitsAfterGrep: Bool { grepMode && grepStdout && !grepDialog }
    var debugMode = false				// -DEBUGMODE
    var profileManager = false			// -PROFMGR
    var profileName: String?			// -PROF（なしは nil）
    var group = -1						// -GROUP
    var macro = "", macroType = ""		// -M・-MTYPE

    static let maxDocTypeLength = 7

    /// 全部のファイル（1 つ目と 2 つ目以降）
    var allFiles: [String] { path.isEmpty ? files : [path] + files }

    /// 何か指定があったか（Mac 版：起動時に開いたファイルにも使うか）
    var hasFileOptions: Bool {
        cursorX >= 0 || cursorY >= 0 || viewLeftCol >= 0 || viewTopLine >= 0 || charCode != 99 || !docType.isEmpty || viewMode
            || windowSizeX >= 0 || windowSizeY >= 0 || windowOriginX != nil || windowOriginY != nil
    }

    // MARK: - 解析

    /// 値を取らないオプション（原版 _COptWoA）
    private static let withoutArgument = ["R", "-", "NOWIN", "GREPMODE", "GREPDLG", "DEBUGMODE", "PROFMGR"]
    /// 値を取るオプション（原版 _COptWithA。bLen0：値が空でもよい）
    private static let withArgument: [(name: String, allowsEmpty: Bool)] = [
        ("@", false), ("X", false), ("Y", false), ("VX", false), ("VY", false), ("SX", false), ("SY", false),
        ("WX", false), ("WY", false), ("CODE", false), ("TYPE", false), ("GKEY", false), ("GREPR", true), ("GFILE", false),
        ("GFOLDER", false), ("GOPT", false), ("GCODE", false), ("GROUP", false), ("M", false), ("MTYPE", false), ("PROF", true),
    ]

    /// オプションの名前と値（原版 CheckCommandLine。str は先頭の「-」を除いたもの）。該当しないときは nil
    static func checkOption(_ str: String) -> (name: String, value: String)? {
        let chars = Array(str)
        for option in withArgument {
            let n = option.name.count
            guard chars.count > n, chars[n] == "=" || chars[n] == ":",
                  String(chars[0..<n]).caseInsensitiveCompare(option.name) == .orderedSame else { continue }
            var value = String(chars[(n + 1)...])
            if value.hasPrefix("\"") {
                value.removeFirst()
                if value.hasSuffix("\"") { value.removeLast() }
            }
            if value.isEmpty && !option.allowsEmpty { return nil }	// 値なしはオプションとして認めない
            return (option.name, value)
        }
        for name in withoutArgument where str.caseInsensitiveCompare(name) == .orderedSame {
            return (name, "")
        }
        return nil
    }

    /// 原版 AtoiOptionInt（先頭の「"」「'」を飛ばして _wtoi）
    static func atoi(_ s: String) -> Int {
        var t = Substring(s)
        if t.first == "\"" || t.first == "'" { t = t.dropFirst() }
        t = t.drop { $0 == " " || $0 == "\t" }
        var sign = 1
        if t.first == "-" || t.first == "+" {
            if t.first == "-" { sign = -1 }
            t = t.dropFirst()
        }
        var n = 0
        for c in t {
            guard let d = c.wholeNumberValue, c.isASCII else { break }
            n = n &* 10 &+ d
            if n > Int(Int32.max) { return sign == 1 ? Int(Int32.max) : Int(Int32.min) }
        }
        return sign * n
    }

    /// AppKit・XCTest・テスト用の引数（「-NSxxx 値」等）か
    static func isSystemArgument(_ arg: String) -> Bool {
        ["-NS", "-Apple", "-com.apple.", "-XC", "-Sakura", "-_NS"].contains { arg.hasPrefix($0) }
    }

    /// 起動時の引数（argv[0] を除く）を解析する。currentDirectory：相対パスの起点
    static func parse(_ arguments: [String], currentDirectory: String = FileManager.default.currentDirectoryPath,
                      readFile: (String) -> String? = { try? String(contentsOfFile: $0, encoding: .utf8) }) -> CommandLineOptions {
        var result = CommandLineOptions()
        // システムの「-key 値」の組と、プロセス番号（古い -psn_）を除く
        var args: [String] = []
        var i = 0
        var noMoreOptions = false
        while i < arguments.count {
            let arg = arguments[i]
            if arg == "--" { noMoreOptions = true }
            if !noMoreOptions && isSystemArgument(arg) {
                i += 2
                continue
            }
            if !noMoreOptions && arg.hasPrefix("-psn_") {
                i += 1
                continue
            }
            args.append(arg)
            i += 1
        }
        result.parse(tokens: args, currentDirectory: currentDirectory, response: true, readFile: {
            // 頭の BOM は中身ではない（第 9 次全面测试 D51：macOS 15 の String(contentsOfFile:) は残すので、最初のオプションがファイル名になった）
            readFile($0).map { $0.hasPrefix("\u{FEFF}") ? String($0.unicodeScalars.dropFirst()) : $0 }
        })
        return result
    }

    /// 応答ファイル・文字列の分け方（原版 SplitCommandLine の簡略：空白で分け、引用符の中の空白は分けない。「""」は引用符の中の「"」）
    static func split(_ line: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuote = false
        var hasToken = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\"" {
                if inQuote && i + 1 < chars.count && chars[i + 1] == "\"" {
                    current += "\"\""
                    i += 2
                    continue
                }
                inQuote.toggle()
                current.append(c)
                hasToken = true
            } else if c == " " && !inQuote {
                if hasToken { tokens.append(current) }
                current = ""
                hasToken = false
            } else {
                current.append(c)
                hasToken = true
            }
            i += 1
        }
        if hasToken { tokens.append(current) }
        return tokens
    }

    /// 原版 ParseCommandLine の本体
    private mutating func parse(tokens: [String], currentDirectory: String, response: Bool, readFile: (String) -> String?) {
        var parseDisabled = false
        var responseFile = ""
        for token in tokens {
            let isOption = !parseDisabled && (token.hasPrefix("-") || token.hasPrefix("\"-"))
            if !isOption {
                addFile(token, currentDirectory: currentDirectory)
                continue
            }
            var str = token
            if str.hasPrefix("\"") {
                str.removeFirst()
                if str.hasSuffix("\"") { str.removeLast() }
            }
            str.removeFirst()	// 先頭の「-」
            guard let (name, value) = Self.checkOption(str) else { continue }
            switch name {
            case "@": responseFile = value
            case "X": cursorX = Self.atoi(value) - 1
            case "Y": cursorY = Self.atoi(value) - 1
            case "VX": viewLeftCol = Self.atoi(value) - 1
            case "VY": viewTopLine = Self.atoi(value) - 1
            case "SX": windowSizeX = Self.atoi(value) - 1
            case "SY": windowSizeY = Self.atoi(value) - 1
            case "WX": windowOriginX = Self.atoi(value)
            case "WY": windowOriginY = Self.atoi(value)
            case "TYPE": setDocType(value)
            case "CODE": charCode = Self.atoi(value)
            case "R": viewMode = true
            case "NOWIN": noWindow = true
            case "GREPMODE":
                grepMode = true
                if docType.isEmpty { setDocType("grepout") }
            case "GREPDLG": grepDialog = true
            case "GKEY": grepKey = value.replacingOccurrences(of: "\"\"", with: "\"")
            case "GREPR":
                grepReplacement = value.replacingOccurrences(of: "\"\"", with: "\"")
                grepReplace = true
            case "GFILE": grepFile = value.replacingOccurrences(of: "\"\"", with: "\"")
            case "GFOLDER": grepFolder = value.replacingOccurrences(of: "\"\"", with: "\"")
            case "GOPT": parseGrepOptions(value)
            case "GCODE": grepCharSet = Self.atoi(value)
            case "GROUP": group = Self.atoi(value)
            case "DEBUGMODE":
                debugMode = true
                if docType.isEmpty { setDocType("output") }
            case "-": parseDisabled = true
            case "M": macro = value.replacingOccurrences(of: "\"\"", with: "\"")
            case "MTYPE": macroType = value
            case "PROF": profileName = value
            case "PROFMGR": profileManager = true
            default: break
            }
        }
        // 応答ファイル（原版：行をつなげてもう一度。応答ファイルの中の -@ は無視）
        if !responseFile.isEmpty && response {
            let file = (responseFile as NSString).isAbsolutePath ? responseFile : (currentDirectory as NSString).appendingPathComponent(responseFile)
            guard let text = readFile(file) else { return }
            let joined = text.components(separatedBy: .newlines).joined()
            parse(tokens: Self.split(joined), currentDirectory: currentDirectory, response: false, readFile: readFile)
        }
    }

    private mutating func setDocType(_ type: String) {
        docType = String(type.prefix(Self.maxDocTypeLength))
    }

    /// -GOPT（原版：1 文字ずつ）
    private mutating func parseGrepOptions(_ value: String) {
        for c in value {
            switch c {
            case "X": grepCurFolder = true
            case "U": grepStdout = true
            case "H": grepHeader = false
            case "S": grepSubFolder = true
            case "L": grepMatchCase = true
            case "R": grepRegularExpression = true
            case "K": grepCharSet = 99	// CODE_AUTODETECT
            case "P": grepOutputLineType = 1
            case "N": grepOutputLineType = 2
            case "W": grepWholeWord = true
            case "1": grepOutputStyle = 1
            case "2": grepOutputStyle = 2
            case "3": grepOutputStyle = 3
            case "F": grepFileOnly = true
            case "B": grepBaseFolder = true
            case "D": grepSeparateFolder = true
            case "C": grepPaste = true
            case "O": grepBackup = true
            case "E": grepExceptFileRegexp = true
            default: break
            }
        }
    }

    /// ファイル名（原版：前後の「"」、「""」、file:///、ResolvePath）
    private mutating func addFile(_ token: String, currentDirectory: String) {
        var name = token
        if name.hasPrefix("\"") {
            name.removeFirst()
            if name.hasSuffix("\"") { name.removeLast() }
            name = name.replacingOccurrences(of: "\"\"", with: "\"")
        }
        if name.hasPrefix("file:///") {
            // Mac 版：file:///Users/… は /Users/…（原版は 8 文字飛ばして C:/…）。% の符号も戻す
            name = String(name.dropFirst(7))
            name = name.removingPercentEncoding ?? name
        }
        guard !name.isEmpty else { return }
        if name.hasPrefix("~") { name = (name as NSString).expandingTildeInPath }
        if !(name as NSString).isAbsolutePath { name = (currentDirectory as NSString).appendingPathComponent(name) }
        name = (name as NSString).standardizingPath
        if path.isEmpty {
            path = name
        } else {
            files.append(name)
        }
    }

    // MARK: - Grep

    /// -GREPMODE・-GREPDLG の Grep の条件（原版 GrepInfo → DoGrep）
    func grepOptions(baseFolder: String) -> GrepOptions {
        let options = GrepOptions()
        options.key = grepKey
        options.files = grepFile.isEmpty ? "*.*" : grepFile
        var folders = GrepCore.splitFolders(grepFolder, base: baseFolder)
        if folders.isEmpty || grepCurFolder && grepFolder.isEmpty { folders = [baseFolder] }
        options.folders = GrepCore.joinFolders(folders)
        options.subFolder = grepSubFolder
        options.matchCase = grepMatchCase
        options.regularExpression = grepRegularExpression
        options.wholeWord = grepWholeWord
        options.charSet = EditorEncoding(grepCharSet)
        options.outputLineType = grepOutputLineType
        options.outputStyle = grepOutputStyle
        options.fileOnly = grepFileOnly
        options.baseFolder = grepBaseFolder
        options.separateFolder = grepSeparateFolder
        options.exceptFileRegexp = grepExceptFileRegexp
        options.header = grepHeader
        if grepReplace {
            options.replace = true
            options.replacement = grepReplacement
            options.paste = grepPaste
            options.backup = grepBackup
        }
        return options
    }
}

// MARK: - 起動時の適用（原版 CNormalProcess::InitializeProcess）

enum LaunchOptions {
    /// 起動時の引数（applicationWillFinishLaunching で解析）
    static var current = CommandLineOptions()
    /// 起動中（起動時に開いたファイルにも引数の指定を使う）
    static var isLaunching = false
    /// 界面测试がテスト用のファイルを開くとき（AppDelegate が UITesting.opensTestFile を入れる。单元测试の対象に UITesting.swift はない）
    static var opensTestFile = false
    /// 起動中に開き始めたファイルの数（開き終わるまでに無題の窓口を作らない）
    static var openingCount = 0
    /// 引数のファイルを開いているところ（SakuraDocumentController が二重に指定を使わないように）
    static var openingOwnFile = false
    /// 標準出力（単体テストで差し替える）
    static var writeStandardOutput: (String) -> Void = { text in
        FileHandle.standardOutput.write(text.data(using: .utf8) ?? Data())
    }
    /// 標準エラー出力・終了（単体テストで差し替える）
    static var writeStandardError: (String) -> Void = { text in
        FileHandle.standardError.write(text.data(using: .utf8) ?? Data())
    }
    static var terminate: () -> Void = { NSApp.terminate(nil) }
    /// 結果を出した：終わる。「終了時の確認をする」でキャンセルしたら、ふつうの App として使い続ける
    private static func quitAfterGrep() {
        terminate()
        current.grepStdout = false
    }

    /// AppKit に引数のファイルを開かせない（自分で開く。-X=… などを AppKit がファイル名とみなさないように）
    static func registerDefaults() {
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
    }

    /// 起動の最初（核心库の起動前）：引数を解析してプロファイルを決める
    static func prepare(arguments: [String] = Array(CommandLine.arguments.dropFirst())) {
        current = CommandLineOptions.parse(arguments)
        isLaunching = true
    }

    /// App が無題の窓口を開くか
    static var opensUntitledWindow: Bool {
        let o = current
        return !(o.noWindow || o.grepMode || o.debugMode || !o.allFiles.isEmpty)
    }

    /// AppKit が開くはずだった無題の窓口を起動の終わりに開く
    static var untitledDeferred = false

    /// applicationShouldOpenUntitledFile：起動時のプロファイルマネージャ（核心库の起動前のモーダル）が閉じるときに AppKit が無題を開こうとする。
    /// まだ書類を作れない（核心库が起動していない）ので、起動の終わり（finishLaunching）で開く
    static func shouldAppKitOpenUntitled(opens: Bool, coreStarted: Bool = EditorCore.isStarted) -> Bool {
        if opens && !coreStarted {
            untitledDeferred = true
            return false
        }
        return opens
    }

    /// 起動の終わり（applicationDidFinishLaunching）：ファイルを開き、モードを実行する
    static func finishLaunching() {
        defer {
            isLaunching = false
            untitledDeferred = false
        }
        let o = current
        if o.noWindow { return }
        if o.debugMode {
            // 原版：アウトプット用の窓口として起動（-TYPE=output 扱い）
            if let view = OutputWindow.open(activate: true) { apply(to: view, isNew: true) }
            return
        }
        if o.grepMode {
            runGrep()
            return
        }
        let files = o.allFiles
        if files.isEmpty {
            // 起動時に Finder・open から開いたファイルがないとき（AppKit は無題を開かない：applicationShouldOpenUntitledFile）
            if NSDocumentController.shared.documents.isEmpty && openingCount == 0 && LastWindowCheck.openingCount == 0
                && (!opensUntitledByAppKit || untitledDeferred) && !opensTestFile {
                if let document = try? NSDocumentController.shared.openUntitledDocumentAndDisplay(true) as? SakuraDocument,
                   let view = document.editorWindowController?.textView {
                    apply(to: view, isNew: true)
                    runMacro(in: view)
                }
                return
            }
            // Finder・open から開いたファイルか、AppKit が開く無題の窓口で -M を実行する（開き終わった後）
            if !o.macro.isEmpty { runMacroWhenOpened(tries: 50) }
            return
        }
        // ファイルを開く（原版：1 つ目は自分の窓口、2 つ目以降は OpenFiles で同じ指定）
        var first = true
        for path in files {
            open(path) { view in
                guard let view else { return }
                if first {
                    first = false
                    runMacro(in: view)
                }
            }
        }
    }

    /// AppKit が無題の窓口を開くとき（オプションが窓口に関係しないとき）は自分で作らない
    static var opensUntitledByAppKit: Bool {
        !current.hasFileOptions && current.macro.isEmpty && !current.grepDialog
    }

    /// ファイルを開いて指定を使う
    static func open(_ path: String, completion: @escaping (EditorTextView?) -> Void) {
        let url = URL(fileURLWithPath: path)
        let o = current
        // 第 72 步（差異表 26）：存在しないファイルは新しい文書として開く（原版：保存したときに作る。設定によっては知らせる）
        if !FileManager.default.fileExists(atPath: url.path), NSDocumentController.shared.document(for: url) == nil {
            guard let view = SakuraDocument.openNonexistent(url).editorWindowController?.textView else { completion(nil); return }
            apply(to: view, isNew: true)
            completion(view)
            return
        }
        // 沙盒：許可を覚えているフォルダー（Grep・タグジャンプと同じ）か、最近使ったファイルの書類の許可があれば使う
        FolderAccess.shared.startAccess(file: path)
        let scoped = BookmarkStore.shared.resolve(path: path)
        let accessing = scoped?.startAccessingSecurityScopedResource() ?? false
        if o.charCode != 99 { SakuraDocument.requestedEncodings[SakuraDocument.encodingKey(url)] = EditorEncoding(o.charCode) }
        openingCount += 1
        openingOwnFile = true
        defer { openingOwnFile = false }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { document, alreadyOpen, error in
            openingCount -= 1
            if accessing, let scoped {
                if let document = document as? SakuraDocument, !alreadyOpen {
                    document.holdSecurityScope(scoped)	// 閉じるときに返す
                } else {
                    scoped.stopAccessingSecurityScopedResource()
                }
            }
            guard let view = (document as? SakuraDocument)?.editorWindowController?.textView else {
                if let error { NSApp.presentError(error) }
                completion(nil)
                return
            }
            apply(to: view, isNew: !alreadyOpen)
            completion(view)
        }
    }

    /// 文書の指定（-TYPE・-R・-X・-Y・-VX・-VY）と窓口の位置・大きさ（-WX・-WY・-SX・-SY）
    static func apply(to view: EditorTextView, isNew: Bool, options: CommandLineOptions? = nil) {
        let o = options ?? current
        if isNew {
            if !o.docType.isEmpty {
                let type = EditorCore.typeIndex(ofExtension: o.docType)
                if type >= 0, view.document.changeTypeTemporarily(type) { view.typeSettingsReloaded() }
            }
            // 第 9 次全面测试（D85）：まだ中身のない文書の文字コード（原版 CEditWnd::SetDocumentTypeWhenCreate・CLoadAgent::OnLoad の「存在しないとき」）
            if o.charCode != 99 { view.document.setEncodingWhenCreate(EditorEncoding(o.charCode)) }
            if o.viewMode {
                view.sakuraDocument?.viewModeForLostSome = false	// 頼まれたビューモード：開き直してもそのまま
                if !view.document.viewMode { view.document.viewMode = true; view.sakuraDocument?.contentDidChange() }
            }
            applyWindowFrame(view.window, options: o)
        }
        // 原版：表示位置は -VX・-VY の両方があって行が範囲内のとき
        if o.viewTopLine >= 0 && o.viewLeftCol >= 0 && o.viewTopLine < view.displayLineCount {
            view.scrollRow(toTop: o.viewTopLine)
            view.scroll(NSPoint(x: CGFloat(o.viewLeftCol) * view.charWidth, y: view.visibleRect.minY))
        }
        // 原版：カーソルは -X・-Y のどちらかがあるとき（ないほうは 0）。改行の真ん中には置かない
        if o.cursorX >= 0 || o.cursorY >= 0 {
            let line = min(max(0, o.cursorY), max(0, view.document.lineCount - 1))
            let length = view.document.lineLength(at: line)
            let column = min(max(0, o.cursorX), length)
            view.setCaret(EditorPosition(line: line, column: column))
            if !(o.viewTopLine >= 0 && o.viewLeftCol >= 0) { view.scrollCaretToVisible() }
        }
        view.needsDisplay = true
    }

    /// 起動の引数で指定できるいちばん小さい窓口（原版は Windows が SM_CXMINTRACK などで制限する）
    static let minimumWindowSize = NSSize(width: 200, height: 120)

    /// 窓口の位置と大きさ（原版 _GetWindowRectForInit：指定のあるものだけ。位置は画面の左上から）。
    /// 第 7 次全面重测（S72）：小さすぎて見えない・画面より大きい窓口にはしない。
    /// 第 8 次全面测试（C16）：画面の外に出ないように作業領域の中へ戻す（原版 _AdjustInMonitor）
    static func applyWindowFrame(_ window: NSWindow?, options o: CommandLineOptions) {
        guard let window, o.windowSizeX >= 0 || o.windowSizeY >= 0 || o.windowOriginX != nil || o.windowOriginY != nil else { return }
        let screen = (window.screen ?? NSScreen.main)?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var frame = window.frame
        if o.windowSizeX >= 0 { frame.size.width = min(max(CGFloat(o.windowSizeX), minimumWindowSize.width), screen.width) }
        if o.windowSizeY >= 0 { frame.size.height = min(max(CGFloat(o.windowSizeY), minimumWindowSize.height), screen.height) }
        let left = o.windowOriginX.map { CGFloat($0) } ?? frame.minX - screen.minX
        let top = o.windowOriginY.map { CGFloat($0) } ?? screen.maxY - window.frame.maxY
        frame.origin = NSPoint(x: screen.minX + left, y: screen.maxY - top - frame.height)
        if let work = WindowArrange.nearestWorkArea(to: frame) { frame = WindowArrange.adjustedInWorkArea(frame, work: work) }
        window.setFrame(frame, display: true)
    }

    /// -M（原版：F_EXECEXTMACRO。-MTYPE が空か file 以外ならマクロのコード）
    static func runMacro(in view: EditorTextView) {
        let o = current
        guard !o.macro.isEmpty else { return }
        let type: String? = o.macroType.isEmpty || o.macroType.caseInsensitiveCompare("file") == .orderedSame ? nil : o.macroType
        var path = o.macro
        if type == nil, !(path as NSString).isAbsolutePath {
            path = (FileManager.default.currentDirectoryPath as NSString).appendingPathComponent(path)
        }
        view.execExternalMacro(path: path, type: type)
    }

    /// 開き終わった窓口で -M を実行する（0.1 秒ごとに見る）
    private static func runMacroWhenOpened(tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            let view = (NSApp.mainWindow?.windowController as? EditorWindowController)?.textView
                ?? EditorWindowController.allControllers.first?.textView
            let opening = openingCount > 0 || LastWindowCheck.openingCount > 0
            if let view, !opening {
                runMacro(in: view)
            } else if opening || tries > 0 {
                runMacroWhenOpened(tries: opening ? tries : tries - 1)
            }
        }
    }

    /// -GREPMODE（原版：Grep の窓口として起動して DoGrep。-GREPDLG はダイアログを出して OK なら Grep）
    static func runGrep() {
        let o = current
        guard let document = EditorTextView.makeGrepDocument(), let view = document.editorWindowController?.textView else { return }
        applyWindowFrame(view.window, options: o)
        let base = FileManager.default.currentDirectoryPath
        if o.grepDialog {
            // 原版：引数を履歴とダイアログに入れて、検索の条件を共通設定に
            if (o.grepKey as NSString).length < 260 { EditorCore.addSearchKey(o.grepKey) }
            if !o.grepFile.isEmpty { GrepCore.addHistory(o.grepFile, kind: .file) }
            if !o.grepFolder.isEmpty { GrepCore.addHistory(o.grepFolder, kind: .folder) }
            let state = o.grepReplace ? view.grepReplaceDialogState : view.grepDialogState
            state.text = o.grepKey
            state.setText = true
            state.text2 = o.grepReplacement
            state.file = o.grepFile
            state.folder = o.grepFolder.isEmpty ? base : o.grepFolder
            Ini.common.set("bGrepSubFolder", o.grepSubFolder)
            Ini.common.set("nGrepCharSet", o.grepCharSet)
            Ini.common.set("bGrepOutputLine", o.grepOutputLineType)
            Ini.common.set("nGrepOutputStyle", o.grepOutputStyle)
            let search = EditorCore.searchSettings
            var searchOptions: EditorSearchOptions = []
            if o.grepMatchCase { searchOptions.insert(.matchCase) }
            if o.grepWholeWord { searchOptions.insert(.wholeWord) }
            if o.grepRegularExpression { searchOptions.insert(.regularExpression) }
            search.options = searchOptions
            EditorCore.searchSettings = search
            if o.grepReplace { view.showGrepReplaceDialog(nil) } else { view.showGrepDialog(nil) }
            return
        }
        let options = o.grepOptions(baseFolder: base)
        let folders = GrepCore.splitFolders(options.folders, base: base)
        if !folders.isEmpty && !FolderAccess.shared.ensureAccess(paths: folders, parent: view.window) {
            // 第 8 次全面测试（D6）：-GOPT=U は終わるのを待っている命令があるので、許可がなければ理由を書いて終わる
            // （前は空の Grep の窓口が残って、命令がいつまでも戻らなかった）
            if o.grepStdout {
                writeStandardError(L10n.tr("フォルダーを読む許可がないので、Grep をしないで終わりました。", comment: "コマンドラインの Grep（標準エラー出力）") + "\n")
                view.sakuraDocument?.updateChangeCount(.changeCleared)
                quitAfterGrep()
            }
            return
        }
        if view.document.changeTypeTemporarily(GrepCore.outputTypeIndex) { view.typeSettingsReloaded() }
        let runner = GrepRunner(view: view, options: options, sources: [])
        if o.grepStdout {
            // 原版 -GOPT=U：結果を標準出力に出して終える
            runner.onFinish = { [weak view] _ in
                writeStandardOutput(view?.document.text ?? "")
                view?.sakuraDocument?.updateChangeCount(.changeCleared)
                quitAfterGrep()
            }
        }
        runner.start()
    }
}
