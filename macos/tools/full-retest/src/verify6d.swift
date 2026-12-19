
extension R6UITests {
    /// 只确认了保存、没核对行为的 3 个设定：开和关各启动一次看行为
    func testV6_SaveOnlyBehavior() {
        continueAfterFailure = true
        area = "verify-行为"
        // 1) 単語単位で移動するときに単語の両端に止まる（Common/bStopsBothEndsWhenSearchWord）
        var res: [String: [String]] = [:]
        for v in ["1", "0"] {
            launch(["-SakuraUITestingSettings", "Common/bStopsBothEndsWhenSearchWord=\(v)"], newHome: true)
            editor.typeText("abc def ghi"); key(XCUIKeyboardKey.leftArrow.rawValue, .command); usleep(300_000)
            var cols: [String] = []
            for _ in 0..<3 { _ = menu(["編集", "移動", "単語の右端に移動"]); usleep(300_000); cols.append(rowCol) }
            res[v] = cols
            if v == "1" { _ = shot("verify-行为-単語の両端-ON") }
            quit()
        }
        // 原版 CSearchAgent::NextWord：ON 时在单词结尾也停（abc| def），OFF 时只停在下一个单词开头
        let on = res["1"] ?? [], off = res["0"] ?? []
        _ = rec("共通設定 全般 IDC_CHECK_STOPS_BOTH_ENDS_WHEN_SEARCH_WORD", "ON：単語の右端に移動 在单词两端都停（4,5,8 桁）；OFF：只停在单词开头（5,9 桁）",
                "ON=\(on) OFF=\(off)", on != off && (on.first ?? "").contains("4 桁") && (off.first ?? "").contains("5 桁"), shot: false)
        // 2) 自動インデント・全角空白も（Types(0)/bAutoIndent, bAutoIndent_ZENSPACE）
        for (ai, zen) in [("1", "1"), ("0", "1"), ("1", "0")] {
            launch(["-SakuraUITestingSettings", "Types(0)/bAutoIndent=\(ai);Types(0)/bAutoIndent_ZENSPACE=\(zen);Types(.txt)/bAutoIndent=\(ai);Types(.txt)/bAutoIndent_ZENSPACE=\(zen)"], newHome: true)
            editor.typeText("  a\n"); editor.typeText("b"); usleep(400_000)
            let t1 = text.components(separatedBy: "\n")
            let bLine = t1.count > 1 ? t1[1] : ""
            key("a", .command); key(XCUIKeyboardKey.delete.rawValue); usleep(300_000)
            editor.typeText("\u{3000}c\n"); editor.typeText("d"); usleep(400_000)
            let t2 = text.components(separatedBy: "\n")
            let dLine = t2.count > 1 ? t2[1] : ""
            let item = ai == "0" ? "タイプ別設定 スクリーン IDC_CHECK_INDENT（关）" : (zen == "1" ? "タイプ別設定 スクリーン IDC_CHECK_INDENT／INDENT_WSPACE（都开）" : "タイプ別設定 スクリーン IDC_CHECK_INDENT_WSPACE（关）")
            let expect: (String, String) = ai == "0" ? ("b", "d") : (zen == "1" ? ("  b", "\u{3000}d") : ("  b", "d"))
            _ = rec(item, "自動インデント=\(ai) 全角空白も=\(zen)：b 行=\(expect.0.debugDescription) d 行=\(expect.1.debugDescription)",
                    "b 行=\(bLine.debugDescription) d 行=\(dLine.debugDescription)", bLine == expect.0 && dLine == expect.1, shot: true)
            quit()
        }
    }
}
