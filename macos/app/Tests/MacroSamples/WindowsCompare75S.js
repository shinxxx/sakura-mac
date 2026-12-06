// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 75 步（第 5 次全面对照）：正規表現（Onigmo の書き方）・検索の条件・置換文字列の書き方を、いろいろな文字の文書で比べる。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare75）が実行して compare75-mac/macros/ に書く。
// Windows：CI の compare75-windows が windows-macro.ps1 で実行して compare75-windows/macros/ に書く。比べるのは compare75/compare75.py。
// JScript（ES3）で書く。命令がないとき・失敗したときは「error=」を書いて続ける。
var R = [];
var DATA = "%DATA%", OUT = "%OUT%";
var SEP = DATA.indexOf("\\") >= 0 ? "\\" : "/";
function section(name, f) {
	progress("section " + name);
	try {
		f();
	} catch (e) {
		put("error." + name, e.message);
	}
}
function put(name, value) {
	R.push(name + "=" + value);
}
function progress(s) {
	if (typeof ActiveXObject == "undefined") return;
	try {
		var f = new ActiveXObject("Scripting.FileSystemObject").OpenTextFile(OUT + SEP + "progress.log", 8, true, -1);
		f.WriteLine(s);
		f.Close();
	} catch (e) {
	}
}
function esc(s) {
	return String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>")
		.replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/g, function (c) { return "<" + c.charCodeAt(0) + ">"; });
}
function caret() {
	return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
}
function sel() {
	var t = Editor.IsTextSelected();
	if (t == 0) return "nosel";
	return "sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + Editor.GetSelectColmFrom() + "-" + Editor.GetSelectLineTo() + ":" + Editor.GetSelectColmTo() + ")";
}
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return esc(a.join(""));
}
function lineText(n) {
	return esc(String(Editor.GetLineStr(n)).replace(/[\r\n]+$/, ""));
}
function call(f, args) {
	if (args === undefined) args = [];
	if (args.length == 0) Editor[f]();
	else if (args.length == 1) Editor[f](args[0]);
	else if (args.length == 2) Editor[f](args[0], args[1]);
	else Editor[f](args[0], args[1], args[2]);
}
function tryPut(name, f) {
	try {
		put(name, f());
	} catch (e) {
		put(name, "error=" + e.message);
	}
}
// 文書を text にする（テキストのタイプ、挿入モード）
function setText(text) {
	Editor.CancelMode();
	if (!Editor.IsInsMode()) Editor.ChgmodINS();
	Editor.SelectAll();
	Editor.Delete();
	if (text != "") Editor.InsText(text);
	Editor.GoFileTop();
	Editor.CancelMode();
}
function finish() {
	setText("");
	Editor.SetDrawSwitch(1);
	Editor.InsText(R.join("\r\n"));
}
Editor.ChangeType(2);	// テキスト（Types(1)）
Editor.ChangeTabWidth(4);
Editor.SetDrawSwitch(0);

// 結果の名前に使う文字（compare_macro.py は最初の「=」で名前と値を分けるので「=」は <EQ>）
function nm(s) {
	return esc(s).replace(/=/g, "<EQ>");
}
var DOC = [
	"The quick brown fox jumps over the lazy dog. THE END.",
	"foo123bar 456 7.89 -10 0x1F",
	"日本語テキスト　漢字かなカナｶﾅ ＡＢＣ１２３ａｂｃ",
	"aaa aab abb bbb  tab\there",
	"email: a.b@example.com url: https://example.org/x?y=1",
	"(nested (paren) [bracket] {brace})",
	"repeat repeat repeated Repeat",
	"",
	"last line"
].join("\r\n");

// [検索文字列, 置換文字列, 条件]（条件：1 単語単位、2 英大文字と小文字を区別、4 正規表現）
var P = [
	["(?<=quick )brown", "RED", 4], ["fox(?= jumps)", "cat", 4], ["(?<!re)peat", "X", 4], ["repeat(?!ed)", "R", 4],
	["\\b\\w{3}\\b", "[$&]", 4], ["\\b\\w{3}\\b", "[\\0]", 4], ["(a+)(b+)", "\\2\\1", 4], ["(a+)(b+)", "$2$1", 4],
	["a+?", "-", 4], ["a*", "-", 4], ["b*$", "!", 4],
	["\\p{Han}+", "H", 4], ["\\p{Hiragana}+", "h", 4], ["\\p{Katakana}+", "k", 4], ["[[:upper:]]+", "U", 4], ["[[:digit:]]+", "#", 4],
	["\\x{65E5}", "D", 4], ["(?<w>repeat) \\k<w>", "R2", 4], ["(repeat) \\1", "R2", 4], ["\\s+", "_", 4], ["\\S+", "x", 4],
	["^\\s*$", "EMPTY", 4], ["\\.", "!", 4], ["(\\d+)\\.(\\d+)", "$2,$1", 4], ["END", "E\\nD", 4], ["END", "E\\tD", 4],
	["END", "$$", 4], ["END", "\\\\", 4], ["$", ";", 4], ["^", ">", 4], ["\\A", "<<", 4], ["\\z", ">>", 4], ["\\Z", ">>", 4],
	["[^\\x00-\\x7F]+", "J", 4], ["(?i)the", "t", 4], ["the", "t", 6], ["a{2,}", "A", 4], ["\\d{2,3}", "N", 4],
	["[ａ-ｚ]+", "z", 4], ["[Ａ-Ｚ]+", "Z", 4], ["[ｱ-ﾝ]+", "K", 4], ["\\w+@\\w+\\.\\w+", "MAIL", 4], ["https?://[^ ]+", "URL", 4],
	["\\(([^()]*)\\)", "<$1>", 4], ["\\[|\\]", "|", 4], ["\\h+", "H", 4], ["\\R", "/", 4], ["\\n", "/", 4], ["e\\r\\nr", "E R", 4],
	["the", "t", 0], ["the", "t", 2], ["THE", "t", 1], ["repeat", "R", 1], ["repeat", "R", 3], ["rep\\w*", "R", 5],
	["ａｂｃ", "z", 0], ["ａｂｃ", "z", 2], ["ABC", "z", 0], ["ｶﾅ", "z", 0], ["カナ", "z", 0], ["かな", "z", 0],
	["　", "_", 0], ["\t", "<T>", 0], ["o", "0", 0], ["", "x", 0], ["(", "[", 0], ["(", "[", 4]
];

section("ReplaceAll", function () {
	for (var i = 0; i < P.length; i++) {
		var label = nm(P[i][0]) + "/" + nm(P[i][1]) + "/" + P[i][2];
		setText(DOC);
		tryPut("ReplaceAll(" + label + ")", function () {
			Editor.ReplaceAll(P[i][0], P[i][1], P[i][2]);
			return docText() + " @" + caret();
		});
	}
});

section("SearchNext", function () {
	var done = {};
	for (var i = 0; i < P.length; i++) {
		var label = nm(P[i][0]) + "/" + P[i][2];
		if (done[label]) continue;	// 置換文字列だけ違う組は 1 回
		done[label] = true;
		setText(DOC);
		tryPut("SearchNext(" + label + ")", function () {
			Editor.SearchNext(P[i][0], P[i][2]);
			var first = caret() + " " + sel() + " " + esc(Editor.GetSelectedString(0));
			Editor.SearchNext(P[i][0], P[i][2]);
			return first + " | " + caret() + " " + sel() + " " + esc(Editor.GetSelectedString(0));
		});
		Editor.GoFileEnd();
		tryPut("SearchPrev(" + label + ")", function () {
			Editor.SearchPrev(P[i][0], P[i][2]);
			return caret() + " " + sel() + " " + esc(Editor.GetSelectedString(0));
		});
	}
});

// 1 回ずつの置換（Replace：見つけた所を置き換えて次を選ぶ）
section("Replace", function () {
	var Q = [["a+", "A", 4], ["\\b\\w", "_", 4], ["$", ";", 4], ["repeat", "R", 1]];
	for (var i = 0; i < Q.length; i++) {
		var label = nm(Q[i][0]) + "/" + nm(Q[i][1]) + "/" + Q[i][2];
		setText(DOC);
		Editor.MoveCursor(4, 1, 0);
		tryPut("Replace(" + label + ")", function () {
			var a = [];
			for (var k = 0; k < 3; k++) {
				Editor.Replace(Q[i][0], Q[i][1], Q[i][2]);
				a.push(caret() + " " + sel());
			}
			return lineText(4) + " / " + lineText(7) + " @" + a.join(" ");
		});
	}
});

finish();
