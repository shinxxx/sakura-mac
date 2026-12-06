// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 75 步（第 5 次全面对照）：行の命令（並べ替え・重複削除・インデント・空白の削除）を、大文字小文字・数字・全角・日本語・空行・重複・TAB と空白の混じった行で、選択の仕方を変えて比べる。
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

var SORT = ["banana", "Apple", "apple", "10", "9", "\uFF11\uFF10", "\u3042\u3044\u3046", "\u30A2\u30A4\u30A6", "", "  indented",
	"banana", "Zebra", "_under", "\uFF41\uFF42\uFF43", "\tTAB", "apple", "a", "A", "\u6F22\u5B57", "~tilde", "last"];
var DUP = ["a", "a", "b", "", "", "b", "B", "c ", "c", "c", "\u3000", "\u3000", "end", "end"];
var IND = ["\t  mixed", "    four", "\u3000full", "", "plain", "  two", "\t\ttabs", "last"];
var TRIM = ["  \t lead", "trail \t  ", "\u3000\u3000full\u3000\u3000", "\t", "", "  both  ", "mid  dle"];
function lines(a) { return a.join("\r\n"); }
var CMD = ["SortAsc", "SortDesc", "Merge", "IndentTab", "UnindentTab", "IndentSpace", "UnindentSpace", "LTrim", "RTrim"];
var DOCS = [["sort", SORT], ["dup", DUP], ["ind", IND], ["trim", TRIM]];

// 選択の仕方：全部、2〜5 行目、2 行目途中〜5 行目途中、3 行目〜5 行目の先頭（最後の行は含まない）、選択なし（3 行目）、矩形（2〜6 行目の 2〜4 桁）
var STARTS = [
	["all", function (n) { Editor.SelectAll(); }],
	["2-5", function (n) { Editor.MoveCursor(2, 1, 0); Editor.MoveCursor(6, 1, 1); }],
	["mid", function (n) { Editor.MoveCursor(2, 2, 0); Editor.MoveCursor(5, 2, 1); }],
	["toLineTop", function (n) { Editor.MoveCursor(3, 1, 0); Editor.MoveCursor(5, 1, 1); }],
	["nosel", function (n) { Editor.MoveCursor(3, 2, 0); }],
	["box", function (n) { Editor.MoveCursor(2, 2, 0); Editor.BeginBoxSelect(); Editor.MoveCursor(6, 4, 0); }]
];

section("行の命令", function () {
	for (var d = 0; d < DOCS.length; d++) {
		setText(lines(DOCS[d][1]));
		put(DOCS[d][0] + ".doc", docText());
		for (var c = 0; c < CMD.length; c++) {
			for (var s = 0; s < STARTS.length; s++) {
				var name = CMD[c] + "@" + DOCS[d][0] + "." + STARTS[s][0];
				setText(lines(DOCS[d][1]));
				try { STARTS[s][1](); } catch (e) { put(name, "error(start)=" + e.message); continue; }
				tryPut(name, function () {
					var before = docText();
					call(CMD[c]);
					var r = docText() + " @" + caret() + " " + sel();
					// 変わらなかったときは取り消さない（取り消すと setText の挿入が消える）
					if (docText() == before) return r + " undo=noop";
					Editor.Undo();
					return r + " undo=" + (docText() == before ? "same" : docText());
				});
			}
		}
	}
});

// TAB 幅 8 でのインデント
section("TAB幅8", function () {
	Editor.ChangeTabWidth(8);
	var cmd = ["IndentTab", "UnindentTab", "IndentSpace", "UnindentSpace"];
	for (var c = 0; c < cmd.length; c++) {
		setText(lines(IND));
		Editor.SelectAll();
		tryPut(cmd[c] + "@tab8", function () { call(cmd[c]); return docText(); });
	}
	Editor.ChangeTabWidth(4);
});

finish();
