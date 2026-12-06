// 第 79 步：フリーカーソル（bIsFreeCursorMode）。macos/tools/compare79/make79.py が WindowsCompare79N.js から作った（手で直さない）
// SAKURA-INI: Common	bIsFreeCursorMode	1
// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 79 步（第 7 次全面对照）：キャレットが TAB・全角の途中、行末・空行・最後の行の右（行末より右）にあるときと、選択・矩形選択のときの
// 編集（入力・貼り付け・削除・切り取り・行と単語の命令・インデント）、上書きモードの入力・貼り付け・削除、カーソル移動（選択を伸ばす移動も）。
// WindowsCompare79N（既定の設定）と WindowsCompare79F（フリーカーソル）は同じ中身（79F は macos/tools/compare79/make79.py が 79N から作る。手で直さない）。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare79）が実行して compare79-mac/macros/ に書く。
// Windows：CI の compare79-windows が windows-macro.ps1 で実行して compare79-windows/macros/ に書く。比べるのは compare79/compare79.py。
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


var U = Editor.GetDefaultCharLength();	// 半角 1 桁のレイアウトの単位
var BASE = "ab\tcdあいef\r\n12345678\r\n漢字かな\r\n\r\nx\r\nlast";
// 行末より右：矩形選択を始めてから MoveCursorLayout（オプション 0。選択は解除され、キャレットはそのレイアウト位置に残る）
function beyond(line, col) {
	Editor.MoveCursor(line, 1, 0);
	Editor.BeginBoxSelect();
	Editor.MoveCursorLayout(line, 1 + (col - 1) * U, 0);
}
// [名前, 準備]
var AT = [
	["half", function () { Editor.MoveCursor(2, 3, 0); }],
	["full", function () { Editor.MoveCursor(1, 6, 0); }],
	["tab", function () { Editor.MoveCursor(1, 3, 0); }],
	["tabMid", function () { Editor.MoveCursorLayout(1, 1 + 3 * U, 0); }],
	["fullMid", function () { Editor.MoveCursorLayout(3, 1 + 1 * U, 0); }],
	["eol", function () { Editor.MoveCursor(2, 9, 0); }],
	["empty", function () { Editor.MoveCursor(4, 1, 0); }],
	["lastEnd", function () { Editor.MoveCursor(6, 5, 0); }],
	["beyond", function () { beyond(5, 7); }],
	["beyondEmpty", function () { beyond(4, 4); }],
	["beyondLast", function () { beyond(6, 8); }],
	["sel", function () { Editor.MoveCursor(2, 2, 0); Editor.MoveCursor(2, 5, 1); }],
	["box", function () { Editor.MoveCursor(1, 2, 0); Editor.BeginBoxSelect(); Editor.MoveCursor(3, 3, 2); }]
];
// [名前, 操作]。操作のあとの文書・キャレット・選択・クリップボードを書く
var EDITS = [
	["charZ", function () { Editor.Char(0x5A); }],
	["charA", function () { Editor.Char(0x3042); }],
	["charTab", function () { Editor.Char(9); }],
	["charCR", function () { Editor.Char(13); }],
	["insText", function () { Editor.InsText("I"); }],
	["insText2", function () { Editor.InsText("I1\r\nI2"); }],
	["paste", function () { Editor.SetClipboard(0, "C"); Editor.Paste(); }],
	["pasteBox", function () { Editor.SetClipboard(1, "B1\r\nB2"); Editor.Paste(); }],
	["pasteLine", function () { Editor.SetClipboard(2, "L\r\n"); Editor.Paste(); }],
	["insBoxText", function () { Editor.InsBoxText("B1\r\nB2"); }],
	["Delete", "Delete"], ["DeleteBack", "DeleteBack"], ["Cut", "Cut"], ["Copy", "Copy"],
	["CutLine", "CutLine"], ["DeleteLine", "DeleteLine"], ["DuplicateLine", "DuplicateLine"],
	["LineDeleteToEnd", "LineDeleteToEnd"], ["LineCutToEnd", "LineCutToEnd"],
	["LineDeleteToStart", "LineDeleteToStart"], ["LineCutToStart", "LineCutToStart"],
	["WordDeleteToEnd", "WordDeleteToEnd"], ["WordDeleteToStart", "WordDeleteToStart"], ["WordDelete", "WordDelete"], ["WordCut", "WordCut"],
	["IndentTab", "IndentTab"], ["IndentSpace", "IndentSpace"], ["UnindentTab", "UnindentTab"],
	["SelectWord", "SelectWord"],
	["overwrite", function () { Editor.ChgmodINS(); try { Editor.Char(0x5A); } finally { Editor.ChgmodINS(); } }]
];
var MOVES = ["Up", "Down", "Left", "Right", "WordLeft", "WordRight", "GoLineTop", "GoLineEnd",
	"Up_Sel", "Down_Sel", "Left_Sel", "Right_Sel", "GoLineTop_Sel", "GoLineEnd_Sel"];

// キャレットの横位置（$x は行末より右を表さない）：そこに「|」を入れて、その行を見る（入れたら取り消す）
function probe() {
	Editor.CancelMode();
	var y = Number(Editor.ExpandParameter("$y"));
	Editor.InsText("|");
	var t = lineText(y);
	Editor.Undo();
	return t;
}
// 命令の取り消し。命令が取り消しの 1 歩を作らなかったら、取り消したのは準備（setText の InsText）なので戻して「none」
function undoState() {
	Editor.Undo();
	if (docText() == "") {
		Editor.Redo();
		return "none";
	}
	return state();
}
function state() {
	return docText() + " @" + caret() + " " + sel();
}

section("edit", function () {
	for (var a = 0; a < AT.length; a++) {
		for (var e = 0; e < EDITS.length; e++) {
			var name = EDITS[e][0] + "@" + AT[a][0];
			setText(BASE);
			Editor.SetClipboard(0, "(empty)");
			try { AT[a][1](); } catch (ex) { put(name, "error(start)=" + ex.message); continue; }
			tryPut(name, function () {
				if (typeof EDITS[e][1] == "string") call(EDITS[e][1]); else EDITS[e][1]();
				return state() + " clip=" + esc(Editor.GetClipboard(0));
			});
			tryPut(name + ".probe", probe);
			tryPut(name + ".undo", undoState);
		}
	}
});

// 上書きモード
var OVER = [
	["charZ", function () { Editor.Char(0x5A); }],
	["charA", function () { Editor.Char(0x3042); }],
	["charTab", function () { Editor.Char(9); }],
	["charCR", function () { Editor.Char(13); }],
	["charZZZ", function () { Editor.Char(0x5A); Editor.Char(0x5A); Editor.Char(0x5A); }],
	["insText", function () { Editor.InsText("IJ"); }],
	["paste", function () { Editor.SetClipboard(0, "C"); Editor.Paste(); }],
	["pasteBox", function () { Editor.SetClipboard(1, "B1\r\nB2"); Editor.Paste(); }],
	["Delete", function () { Editor.Delete(); }],
	["DeleteBack", function () { Editor.DeleteBack(); }]
];
section("over", function () {
	for (var a = 0; a < AT.length; a++) {
		for (var o = 0; o < OVER.length; o++) {
			var name = "over." + OVER[o][0] + "@" + AT[a][0];
			setText(BASE);
			try { AT[a][1](); } catch (ex) { put(name, "error(start)=" + ex.message); continue; }
			tryPut(name, function () {
				Editor.ChgmodINS();
				try { OVER[o][1](); } finally { Editor.ChgmodINS(); }
				return state();
			});
			tryPut(name + ".probe", probe);
			tryPut(name + ".undo", undoState);
		}
	}
});

section("move", function () {
	for (var a = 0; a < AT.length; a++) {
		for (var m = 0; m < MOVES.length; m++) {
			var name = MOVES[m] + "@" + AT[a][0];
			setText(BASE);
			try { AT[a][1](); } catch (ex) { put(name, "error(start)=" + ex.message); continue; }
			tryPut(name, function () {
				call(MOVES[m]);
				var s = Editor.IsTextSelected() ? " text=" + esc(Editor.GetSelectedString(0)) : "";
				return "@" + caret() + " " + sel() + s;
			});
			tryPut(name + ".probe", probe);
		}
	}
});
finish();
