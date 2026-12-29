// iniset：窓や命令が直接書く設定（Ini.common.set 等）を、本物の核心に 1 つずつ書いて、断られないか・読み直すと同じか・再起動のあとも同じかを調べる（第 9 次全面測試）
// 使い方：iniset
import AppKit
import EditorBridge
startHost(); LaunchOptions.registerDefaults(); _ = SakuraDocumentController()
let flags = ["0", "1"], small = ["0", "1", "2", "3"], pos = ["-20000", "-1", "0", "1", "1680", "20000"], len = ["1", "100", "1680", "10000"]
let texts = ["", " ", "> ", ">", "＞", "|", "\"", "'", "//", "a=b", "[x]", ";", "%", "\\", "\t", "。", "𠮷", "👍🏽", "12345678901234567890"]
let common: [(String, [String])] = [
    ("bGrepSubFolder", flags), ("nGrepCharSet", ["0", "1", "2", "3", "4", "5", "6", "7", "8", "99", "12000", "12001"]), ("bGrepOutputLine", small), ("nGrepOutputStyle", ["1", "2", "3"]),
    ("bCompareAndTileHorz", flags), ("bGrepDefaultFolder", flags), ("bGrepBackup", flags), ("bGrepOutputFileOnly", flags), ("bGrepOutputBaseFolder", flags), ("bGrepSeparateFolder", flags),
    ("bGrepExceptFileRegexp", flags), ("szInyouKigou", texts), ("nOutlineDockSet", ["0", "1"]), ("bOutlineDockSync", flags), ("bRememberOutlineWindowPos", flags), ("bAutoCloseDlgFuncList", flags),
    ("bMarkUpBlankLineEnable", flags), ("bFunclistSetFocusOnJump", flags), ("bTab_ListFull", flags), ("bDispTabWndMultiWin", flags),
    ("bDispTOOLBAR", flags), ("bDispFUNCKEYWND", flags), ("bDispSTATUSBAR", flags), ("bDispTabWnd", flags), ("bDispMiniMap", flags),
    ("bOutlineDockDisp", flags), ("eOutlineDockSide", ["0", "1", "2", "3", "4"]), ("xyOutlineDock", ["0,0,0,0", "200,100,300,150", "1,1,1,1"]),
    ("xOutlineWindowPos", pos), ("yOutlineWindowPos", pos), ("widthOutlineWindow", len), ("heightOutlineWindow", len),
    ("nWinSizeType", ["0", "1", "2"]), ("nWinSizeCX", len), ("nWinSizeCY", len), ("nWinPosX", pos), ("nWinPosY", pos),
    ("rcWindowListDialog", ["0,0,0,0", "100,100,500,400", "-1500,-900,-900,-500"]), ("rcFavoriteDialog", ["0,0,0,0", "100,100,500,400", "-1500,-900,-900,-500"]),
]
let other: [(String, [String])] = [("nDiffFlgOpt", (0..<64).map(String.init)), ("m_bTagJumpICase", flags), ("m_bTagJumpAnyWhere", flags)]
let type: [(String, [String])] = [("nOutlineSortType", ["0", "1", "2", "3", "4"]), ("nOutlineSortCol", ["0", "1", "2", "3"]), ("bOutlineSortDesc", flags),
                                  ("bOutlineDockDisp", flags), ("eOutlineDockSide", ["0", "1", "2", "3", "4"]), ("xyOutlineDock", ["0,0,0,0", "200,100,300,150"])]
var tried = 0, refused = 0, differ = 0, last: [(Ini.Section, String, String)] = []
func all(_ s: Ini.Section, _ list: [(String, [String])]) {
    for (key, values) in list {
        guard s.string(key) != nil else { out("NG この項目がない \(s.name) \(key)"); refused += 1; continue }
        for v in values {
            tried += 1; let ok = s.set(key, v), now = s.string(key) ?? "なし"
            if !ok { refused += 1; out("NG 断られた \(s.name) \(key)=「\(v)」 今は「\(now)」") } else if now != v { differ += 1; out("違う値になった \(s.name) \(key)=「\(v)」 → 「\(now)」") }
        }
        last.append((s, key, s.string(key) ?? "なし"))
    }
}
func after(_ name: String) {
    let want = last; EditorCore.shutdown(savingSettings: true); guard EditorCore.startup() else { out("NG 起動しない"); return }
    for (s, k, v) in want where s.string(k) != v { differ += 1; out("\(name)：再起動のあと違う \(s.name) \(k)=「\(v)」 → 「\(s.string(k) ?? "なし")」") }
}
all(Ini.common, common); all(Ini.other, other); for t in [0, 3, EditorCore.typeSettings.count - 1] { all(Ini.type(t), type) }
after("全部の最後の値")
// 引用符は 1 つずつ再起動して確かめる
last = []; for t in texts { tried += 1; if Ini.common.set("szInyouKigou", t) { last = [(Ini.common, "szInyouKigou", Ini.common.string("szInyouKigou") ?? "なし")]; after("引用符「\(t)」") } }
// 1.0.1 からの項目名の一覧は Sources の中から（このファイルに書き忘れがないか）
if CommandLine.arguments.count > 1 {
    let known = Set(common.map(\.0) + other.map(\.0) + type.map(\.0)); var missing: Set<String> = []
    for f in try! FileManager.default.contentsOfDirectory(atPath: CommandLine.arguments[1]) where f.hasSuffix(".swift") {
        let s = try! String(contentsOfFile: CommandLine.arguments[1] + "/" + f, encoding: .utf8), re = try! NSRegularExpression(pattern: #"Ini\.[a-z]+(?:\([^)]*\))?\.set\("([A-Za-z_]+)""#)
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) { let k = String(s[Range(m.range(at: 1), in: s)!]); if !known.contains(k) { missing.insert(k) } }
    }
    out("このファイルにない項目：\(missing.isEmpty ? "なし" : missing.sorted().joined(separator: "・"))")
}
out("書いた \(tried) 回、断られた \(refused)、違う値 \(differ)"); finishHost()
