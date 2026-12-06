// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 77 步（第 6 次全面对照）：取り消し・やり直しの単位。続けて入力・改行・BackSpace・Delete・上書き・貼り付け・カーソル移動をはさむ入力・選択の置き換え・行の命令・矩形・すべて置換の後で、1 回ずつ取り消して文書とカーソル、そのあと全部やり直す
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare77）が実行して compare77-mac/macros/ に書く。
// Windows：CI の compare77-windows が windows-macro.ps1 で実行して compare77-windows/macros/ に書く。比べるのは compare77/compare77.py。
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

function chars(s) {
	for (var i = 0; i < s.length; i++) Editor.Char(s.charCodeAt(i));
}
var BASE = "first line\r\nsecond line here\r\n\tindented\r\nlast";
// [名前, 始めの位置（行, 桁）, 操作]
var CASES = [
	["type", 2, 1, function () { chars("abc def"); }],
	["typeEnter", 2, 1, function () { chars("ab"); Editor.Char(13); chars("cd"); Editor.Char(13); }],
	["typeJa", 2, 1, function () { chars("あい う"); }],
	["typeMove", 2, 1, function () { chars("ab"); Editor.Right(); chars("cd"); Editor.Left(); Editor.Left(); chars("e"); }],
	["back3", 2, 8, function () { Editor.DeleteBack(); Editor.DeleteBack(); Editor.DeleteBack(); }],
	["del3", 2, 1, function () { Editor.Delete(); Editor.Delete(); Editor.Delete(); }],
	["typeBack", 2, 1, function () { chars("xyz"); Editor.DeleteBack(); chars("w"); }],
	["overwrite", 1, 1, function () { Editor.ChgmodINS(); chars("FIRST LINE!!"); Editor.ChgmodINS(); }],
	["insText2", 1, 6, function () { Editor.InsText("A"); Editor.InsText("B\r\nC"); }],
	["paste2", 3, 1, function () { Editor.SetClipboard(0, "P1"); Editor.Paste(); Editor.Paste(); }],
	["selType", 1, 1, function () { Editor.MoveCursor(1, 7, 1); chars("NEW"); }],
	["selPaste", 2, 1, function () { Editor.MoveCursor(3, 1, 1); Editor.SetClipboard(0, "Q"); Editor.Paste(); }],
	["indent", 1, 1, function () { Editor.MoveCursor(4, 1, 1); Editor.IndentTab(); Editor.IndentSpace(); }],
	["lineCmds", 2, 3, function () { Editor.DuplicateLine(); Editor.DeleteLine(); Editor.LineDeleteToEnd(); Editor.CutLine(); }],
	["words", 2, 8, function () { Editor.WordDeleteToEnd(); Editor.WordDeleteToStart(); Editor.WordDelete(); }],
	["box", 1, 2, function () { Editor.BeginBoxSelect(); Editor.MoveCursor(3, 4, 0); Editor.Delete(); }],
	["boxType", 1, 2, function () { Editor.BeginBoxSelect(); Editor.MoveCursor(3, 4, 0); chars("Z"); }],
	["replaceAll", 1, 1, function () { Editor.ReplaceAll("line", "L", 0); }],
	["convert", 1, 1, function () { Editor.SelectAll(); Editor.ToUpper(); Editor.TABToSPACE(); }],
	["tail", 1, 1, function () { Editor.AddTail("+tail"); Editor.AddTail("\r\n+2"); }],
	["undoThenEdit", 2, 1, function () { chars("ab"); Editor.Undo(); chars("c"); }]
];

for (var c = 0; c < CASES.length; c++) {
	var name = CASES[c][0];
	section(name, function () {
		setText(BASE);
		var base = docText();
		Editor.MoveCursor(CASES[c][1], CASES[c][2], 0);
		CASES[c][3]();
		Editor.CancelMode();
		put(name + ".after", docText() + " @" + caret());
		var steps = [];
		for (var i = 0; i < 30 && Editor.IsPossibleUndo() && docText() != base; i++) {
			Editor.Undo();
			steps.push(docText() + " @" + caret());
		}
		put(name + ".undo", steps.length + " | " + steps.join(" | "));
		var redo = [];
		for (var i = 0; i < 30 && Editor.IsPossibleRedo(); i++) {
			Editor.Redo();
			redo.push(docText() + " @" + caret());
		}
		put(name + ".redo", redo.length + " | " + redo.join(" | "));
	});
}
finish();
