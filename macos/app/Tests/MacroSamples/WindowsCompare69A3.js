// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 69 步（再一次全面对照）：編集・変換・クリップボード・選択・検索置換の命令を、いくつかの始める状態から
// Windows 版（官方发布的 sakura.exe v2.4.3）と Mac 版で実行して比べる。
// 各命令の後の文書全体・キャレット・選択・クリップボード・取り消しできるか、1 回取り消した後の文書とキャレットを書く。
// 始める状態：行の途中（全角の中）・行頭・行末・文書の最後・複数行の選択・矩形選択・1 行の選択。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare69）が実行して compare69-mac/macros/ に書く。
// Windows：CI の compare69-windows が windows-macro.ps1 で実行して compare69-windows/macros/ に書く。比べるのは compare64/compare_macro.py。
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
	progress(name + "=" + value);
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
function clip() {
	try {
		return esc(Editor.GetClipboard(0));
	} catch (e) {
		return "error=" + e.message;
	}
}
// 日付・時刻（InsertDate 等）は数字を 9 にして形だけ比べる
function digits(s) {
	return String(s).replace(/[0-9]/g, "9");
}
function call(f, args) {
	if (args === undefined) args = [];
	if (args.length == 0) Editor[f]();
	else if (args.length == 1) Editor[f](args[0]);
	else if (args.length == 2) Editor[f](args[0], args[1]);
	else Editor[f](args[0], args[1], args[2]);
}

// 文書：前後の空白・TAB・全角／半角カナ・同じ行・空行・括弧・URL・Base64・最後の行に改行なし
var DOC = [
	"  Hello World  foo_bar(baz);  ",
	"\tTAB\tline\twith tabs",
	"日本語のテキスト　全角スペース　ｶﾀｶﾅ ＡＢＣ abc",
	"zeta",
	"alpha",
	"alpha",
	"Beta 123 ４５６",
	"",
	"x = (a + [b * {c}]);  // comment",
	"http://example.com/path?q=1 mail@example.com",
	"ｶﾞｷﾞｸﾞ ﾊﾟﾋﾟﾌﾟ がぎぐ ぱぴぷ ガギグ パピプ ヴ",
	"last line no eol"
];
var CLIP = "CLIP1\r\nCLIP2";

function reset() {
	Editor.CancelMode();
	if (!Editor.IsInsMode()) Editor.ChgmodINS();
	Editor.SelectAll();
	Editor.Delete();
	Editor.InsText(DOC.join("\r\n"));
	Editor.SetClipboard(0, CLIP);
	Editor.GoFileTop();
	Editor.CancelMode();
}
// 始める状態
var STARTS = [
	["mid", function () { Editor.MoveCursor(3, 4, 0); }],
	["top", function () { Editor.MoveCursor(1, 1, 0); }],
	["eol", function () { Editor.MoveCursor(2, 1, 0); Editor.GoLineEnd(0); }],
	["eof", function () { Editor.GoFileEnd(); }],
	["sel", function () { Editor.MoveCursor(4, 2, 0); Editor.MoveCursor(7, 3, 1); }],
	["box", function () { Editor.MoveCursor(1, 3, 0); Editor.Down_BoxSel(); Editor.Down_BoxSel(); Editor.Right_BoxSel(); Editor.Right_BoxSel(); Editor.Right_BoxSel(); }],
	["line", function () { Editor.MoveCursor(9, 1, 0); Editor.SelectLine(0); }]
];
var ORIGINAL;
// JScript（ES3）には Array.indexOf がない
function has(a, x) {
	for (var i = 0; i < a.length; i++) if (a[i] == x) return true;
	return false;
}
// 命令を実行して状態を書く。1 回取り消して、元に戻ったか（same）と取り消し後のキャレット
function run(label, f, args, starts) {
	for (var s = 0; s < STARTS.length; s++) {
		if (starts && !has(starts, STARTS[s][0])) continue;
		var name = label + "@" + STARTS[s][0];
		try {
			reset();
			STARTS[s][1]();
		} catch (e) {
			put(name, "error(start)=" + e.message);
			continue;
		}
		try {
			call(f, args);
		} catch (e) {
			put(name, "error=" + e.message);
			continue;
		}
		var text = docText();
		put(name, (text == ORIGINAL ? "(unchanged)" : text) + " @" + caret() + " " + sel() + " clip=" + clip() + " undo=" + Editor.IsPossibleUndo() + " redo=" + Editor.IsPossibleRedo());
		if (Editor.IsPossibleUndo()) {
			try {
				Editor.CancelMode();
				Editor.Undo();
				var after = docText();
				put(name + ".undo", (after == ORIGINAL ? "same" : after) + " @" + caret());
			} catch (e) {
				put(name + ".undo", "error=" + e.message);
			}
		}
	}
}

section("文書", function () {
	// 描画しない（速くするため。原版 SetDrawSwitch。最後に戻す）
	Editor.SetDrawSwitch(0);
	Editor.ChangeTabWidth(4);
	Editor.ChangeWrapColm(40);
	reset();
	ORIGINAL = docText();
	put("doc", ORIGINAL);
	put("lines", Editor.GetLineCount(0) + "/" + Editor.GetLineCount(1));
});

// ----- 文字の入力 -----
section("文字の入力", function () {
	var CH = [["Char(A)", "Char", [65]], ["Char(あ)", "Char", [0x3042]], ["Char(CR)", "Char", [13]], ["Char(TAB)", "Char", [9]],
		["Char(SP)", "Char", [32]], ["Char(BS)", "Char", [8]], ["Char(()", "Char", [40]], ["CharIme(あ)", "CharIme", [0x3042]],
		["CtrlCode(9)", "CtrlCode", [9]], ["CtrlCode(27)", "CtrlCode", [27]]];
	for (var i = 0; i < CH.length; i++) run(CH[i][0], CH[i][1], CH[i][2]);
	// 上書きモード：行の途中・行末・全角の上・TAB の上
	var OV = [[3, 2], [2, 1], [4, 5], [1, 1]];
	for (var o = 0; o < OV.length; o++) {
		reset();
		Editor.ChgmodINS();
		Editor.MoveCursor(OV[o][0], OV[o][1], 0);
		if (OV[o][0] == 4) Editor.GoLineEnd(0);
		Editor.Char(65); Editor.Char(0x3042);
		put("overwrite@" + OV[o][0] + ":" + OV[o][1], docText() + " @" + caret() + " ins=" + Editor.IsInsMode());
		Editor.ChgmodINS();
	}
	// Enter のオートインデント（TAB 行・空白行・括弧の後）
	var AI = [[2, 5], [1, 3], [9, 20]];
	for (var a = 0; a < AI.length; a++) {
		reset();
		Editor.MoveCursor(AI[a][0], AI[a][1], 0);
		Editor.Char(13);
		put("Enter@" + AI[a][0] + ":" + AI[a][1], docText() + " @" + caret());
	}
});

// ----- 選択・括弧 -----
section("選択・括弧", function () {
	run("SelectWord", "SelectWord");
	run("SelectAll", "SelectAll", [], ["mid", "box"]);
	run("SelectLine(0)", "SelectLine", [0], ["mid", "eof", "sel"]);
	run("SelectLine(1)", "SelectLine", [1], ["mid", "eof"]);
	// 括弧の上・後ろ・中から
	var BP = [[9, 5], [9, 6], [9, 10], [9, 11], [9, 16], [9, 19], [9, 20], [1, 20], [1, 24]];
	for (var b = 0; b < BP.length; b++) {
		reset();
		Editor.MoveCursor(BP[b][0], BP[b][1], 0);
		try { Editor.BracketPair(); put("BracketPair@" + BP[b][0] + ":" + BP[b][1], caret() + " " + sel()); } catch (e) { put("BracketPair@" + BP[b][0] + ":" + BP[b][1], "error=" + e.message); }
	}
	// 単語の区切り（英数・全角・カナ・記号・URL）
	var SW = [[1, 9], [1, 18], [3, 2], [3, 10], [3, 22], [10, 10], [10, 30], [11, 3], [11, 20]];
	for (var w = 0; w < SW.length; w++) {
		reset();
		Editor.MoveCursor(SW[w][0], SW[w][1], 0);
		try { Editor.SelectWord(); put("SelectWord@" + SW[w][0] + ":" + SW[w][1], esc(Editor.GetSelectedString(0)) + " " + sel()); } catch (e) { put("SelectWord@" + SW[w][0] + ":" + SW[w][1], "error=" + e.message); }
		reset();
		Editor.MoveCursor(SW[w][0], SW[w][1], 0);
		Editor.WordRight(); var r1 = caret(); Editor.WordRight(); var r2 = caret(); Editor.WordLeft(); var l1 = caret();
		put("WordRightLeft@" + SW[w][0] + ":" + SW[w][1], r1 + " " + r2 + " " + l1);
	}
});

reset();
Editor.SetDrawSwitch(1);
Editor.SelectAll();
Editor.Delete();
Editor.InsText(R.join("\r\n"));
