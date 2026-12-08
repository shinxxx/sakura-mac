// 第 94 步：「先頭（末尾）から再検索する」を ON にした。macos/tools/compare94/make94.py が WindowsCompare94F.js から作った（手で直さない）
// SAKURA-INI: Common	bSearchAll	1
// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 94 步（第 14 次全面対照）：次・前の関数リストマーク（FuncListNext・FuncListPrev）と、編集したあとの関数リストマーク。
// 原版 Command_FUNCLIST_NEXT/PREV：キャレットの行の次（前）の印の行の行頭へ（選択のロック中は選択しながら）。見つからないときは
// 「先頭（末尾）から再検索する」（bSearchAll）なら反対の端から探し直す。見つからなければメッセージ。印は行（CDocLine）に付いていて、編集で行と一緒に動く。
// 原版 CDlgFuncList::SetDocLineFuncList は解析した項目の行（m_nFuncLineCRLF）に印を付け、マクロの GetLineAttribute(行, 4) で読める。
// 第 42 步は言語ごとに 1 つの見本で木（名前・階層）を比べた。ここは言語ごとに書き方の細かいところを増やした見本で「どの行が項目になるか」を比べる。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare94F）が実行して compare94-mac/macros/ に書く。
// Windows：CI の compare94-windows が windows-macro.ps1 で実行して compare94-windows/macros/ に書く。比べるのは compare94/compare94.py。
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
function tryPut(name, f) {
	try {
		put(name, f());
	} catch (e) {
		put(name, "error=" + e.message);
	}
}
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
	Editor.ChangeType(2);
	setText("");
	Editor.SetDrawSwitch(1);
	Editor.InsText(R.join("\r\n"));
}
// 印の付いた行（GetLineAttribute(行, 4)）
function marks() {
	var n = Editor.GetLineCount(0), a = [];
	for (var i = 1; i <= n; i++) {
		if (Editor.GetLineAttribute(i, 4) == 1) a.push(i);
	}
	return a.length + ":" + a.join(",");
}
// 型 type（ChangeType の引数＝Types の番号 + 1）で解析する。前に別のタイプ（dummy）で一度解析する
function analyze(type) {
	var dummy = type == 15 ? 2 : 15;	// Visual Basic（Types(14)）、VB のときはテキスト
	Editor.ChangeType(dummy);
	Editor.Outline(0);
	Editor.ChangeType(type);
	Editor.Outline(0);
}
function sample(name, type, lines) {
	tryPut("o." + name, function () {
		setText(lines.join("\r\n"));
		analyze(type);
		return marks();
	});
}

var T_TEXT = 2, T_CPP = 3, T_HTML = 4, T_SQL = 5, T_COBOL = 6, T_JAVA = 7, T_ASM = 8, T_AWK = 9, T_TEX = 12, T_PERL = 13, T_PY = 14, T_VB = 15;

Editor.ChangeType(T_TEXT);
Editor.ChangeTabWidth(4);
Editor.SetDrawSwitch(0);

function esc(s) {
	return String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>");
}
function caret() {
	return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
}
function sel() {
	var t = Editor.IsTextSelected();
	if (t == 0) return "nosel";
	return "sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + Editor.GetSelectColmFrom() + "-" + Editor.GetSelectLineTo() + ":" + Editor.GetSelectColmTo() + ")";
}
function state() {
	return caret() + " " + sel();
}
function at(line, col) {
	Editor.CancelMode();
	Editor.MoveCursor(line, col, 0);
}

var T_TEXT = 2;
Editor.ChangeType(T_TEXT);
Editor.ChangeTabWidth(4);
Editor.SetDrawSwitch(0);

// 見本：30 行。見出し（■）は 3・8・9・15・22・30 行目（9 行目は字下げ、22 行目は長い行のあと）
var LINES = [];
for (var i = 1; i <= 30; i++) LINES.push("line " + i + " text");
LINES[2] = "■three";
LINES[7] = "■eight";
LINES[8] = "  ■nine indented";
LINES[14] = "■fifteen 日本語";
LINES[20] = "long " + new Array(40).join("abcd ");
LINES[21] = "■twentytwo";
LINES[29] = "■thirty";
function load() {
	setText(LINES.join("\r\n"));
	analyze(T_TEXT);
}
// from から cmd を n 回（毎回のキャレットの位置）
function walk(cmd, line, col, n) {
	at(line, col);
	var a = [];
	for (var i = 0; i < n; i++) {
		Editor[cmd]();
		a.push(caret());
	}
	return a.join(" ");
}

// 1. 印の行
section("marks", function () {
	tryPut("marks.load", function () { load(); return marks(); });
	tryPut("marks.caretLine", function () { at(8, 3); return Editor.GetLineAttribute(0, 4) + "/" + Editor.GetLineAttribute(9, 4) + "/" + Editor.GetLineAttribute(10, 4); });
	tryPut("marks.outOfRange", function () { return Editor.GetLineAttribute(31, 4) + "/" + Editor.GetLineAttribute(999, 4); });
});

// 2. 次・前（開始位置）
section("move", function () {
	load();
	tryPut("next.fromTop", function () { return walk("FuncListNext", 1, 1, 8); });
	tryPut("prev.fromEnd", function () { return walk("FuncListPrev", 30, 5, 8); });
	tryPut("next.fromMarkMid", function () { return walk("FuncListNext", 3, 4, 1); });
	tryPut("prev.fromMarkMid", function () { return walk("FuncListPrev", 15, 6, 1); });
	tryPut("next.fromLastMark", function () { return walk("FuncListNext", 30, 3, 1); });
	tryPut("prev.fromFirstMark", function () { return walk("FuncListPrev", 3, 1, 1); });
	tryPut("prev.fromFirstMarkMid", function () { return walk("FuncListPrev", 3, 5, 1); });
	tryPut("next.fromLine2", function () { return walk("FuncListNext", 2, 7, 1); });
	tryPut("prev.fromLine1", function () { return walk("FuncListPrev", 1, 1, 1); });
	tryPut("next.indented", function () { return walk("FuncListNext", 8, 1, 1); });
	tryPut("next.afterLong", function () { return walk("FuncListNext", 21, 50, 1); });
	tryPut("next.fromEOF", function () { Editor.GoFileEnd(); Editor.FuncListNext(); return caret(); });
	tryPut("prev.fromEOF", function () { Editor.GoFileEnd(); Editor.FuncListPrev(); return caret(); });
});

// 3. 選択・選択のロック・矩形
section("select", function () {
	load();
	tryPut("sel.normal", function () { at(4, 2); Editor.MoveCursor(5, 4, 1); Editor.FuncListNext(); return state(); });
	tryPut("sel.normalPrev", function () { at(12, 2); Editor.MoveCursor(10, 4, 1); Editor.FuncListPrev(); return state(); });
	tryPut("sel.lock", function () {
		at(4, 2); Editor.BeginSelect(); Editor.FuncListNext(); var a = state(); Editor.FuncListNext(); var b = state(); Editor.Down(); var c = state();
		Editor.CancelMode(); return a + " | " + b + " | " + c;
	});
	tryPut("sel.lockPrev", function () { at(20, 6); Editor.BeginSelect(); Editor.FuncListPrev(); var a = state(); Editor.CancelMode(); return a; });
	tryPut("sel.box", function () { at(4, 2); Editor.BeginBoxSelect(); Editor.Down(); Editor.Right(); Editor.FuncListNext(); var a = state(); Editor.CancelMode(); return a; });
	tryPut("sel.boxPrev", function () { at(13, 3); Editor.BeginBoxSelect(); Editor.FuncListPrev(); var a = state(); Editor.CancelMode(); return a; });
	tryPut("sel.overwrite", function () { at(4, 2); Editor.ChgmodINS(); Editor.FuncListNext(); var a = state() + " ins=" + Editor.IsInsMode(); Editor.ChgmodINS(); return a; });
});

// 4. 折り返し（10 桁）：印の行は論理行。行頭（レイアウトの行）へ
section("wrap", function () {
	tryPut("wrap.next", function () {
		load();
		Editor.ChangeWrapColumn(10);
		var a = walk("FuncListNext", 1, 1, 7);
		var b = walk("FuncListPrev", 30, 1, 3);
		var c = "layout=" + Editor.LogicToLayoutLineNum(22, 1) + " mark22=" + Editor.GetLineAttribute(22, 4);
		Editor.ChangeWrapColumn(120);
		return a + " | " + b + " | " + c;
	});
	tryPut("wrap.fromWrappedRow", function () {
		load();
		Editor.ChangeWrapColumn(10);
		at(21, 120);	// 長い行の最後の折り返しの中
		Editor.FuncListPrev();
		var a = caret();
		at(15, 12);	// 印の行の 2 段目
		Editor.FuncListPrev();
		var b = caret();
		Editor.ChangeWrapColumn(120);
		return a + " " + b;
	});
});

// 5. 編集すると印は行と一緒に動く
section("edit", function () {
	tryPut("edit.insertAbove", function () { load(); at(1, 1); Editor.InsText("new\r\nnew\r\n"); return marks(); });
	tryPut("edit.insertAbove.undo", function () { Editor.Undo(); return marks(); });
	tryPut("edit.insertAbove.redo", function () { Editor.Redo(); return marks(); });
	tryPut("edit.deleteMarkLine", function () { load(); at(8, 1); Editor.DeleteLine(); return marks(); });
	tryPut("edit.deleteMarkLine.undo", function () { Editor.Undo(); return marks(); });
	tryPut("edit.joinIntoMark", function () { load(); at(3, 1); Editor.DeleteBack(); return marks() + " " + esc(Editor.GetLineStr(2)); });
	tryPut("edit.joinIntoMark.undo", function () { Editor.Undo(); return marks(); });
	tryPut("edit.joinMarkNext", function () { load(); at(3, 1); Editor.GoLineEnd(); Editor.Delete(); return marks() + " " + esc(Editor.GetLineStr(3)); });
	tryPut("edit.splitMarkHead", function () { load(); at(3, 1); Editor.Char(13); return marks(); });
	tryPut("edit.splitMarkMid", function () { load(); at(3, 3); Editor.Char(13); return marks(); });
	tryPut("edit.splitMarkEnd", function () { load(); at(3, 1); Editor.GoLineEnd(); Editor.Char(13); return marks(); });
	tryPut("edit.typeInMark", function () { load(); at(15, 3); Editor.InsText("xyz"); return marks(); });
	tryPut("edit.removeHead", function () { load(); at(22, 1); Editor.Delete(); return marks() + " " + esc(Editor.GetLineStr(22)); });
	tryPut("edit.duplicateMark", function () { load(); at(8, 1); Editor.DuplicateLine(); return marks(); });
	tryPut("edit.moveLines", function () { load(); at(8, 1); Editor.Cut(); at(1, 1); Editor.Paste(); return marks(); });
	tryPut("edit.cutMarkLine", function () { load(); at(15, 1); Editor.CutLine(); return marks(); });
	tryPut("edit.pasteLineMode", function () { at(1, 1); Editor.Paste(); return marks(); });
	tryPut("edit.replaceAll", function () { load(); Editor.ReplaceAll("line", "LINE", 0); return marks(); });
	tryPut("edit.replaceAllEol", function () { load(); Editor.ReplaceAll("\\n", "\\n", 4); return marks(); });
	tryPut("edit.sort", function () { load(); Editor.SelectAll(); Editor.SortAsc(); return marks(); });
	tryPut("edit.indent", function () { load(); at(2, 1); Editor.MoveCursor(10, 1, 1); Editor.IndentTab(); return marks(); });
	tryPut("edit.lowerUpper", function () { load(); Editor.SelectAll(); Editor.ToUpper(); return marks(); });
	tryPut("edit.selectAllReplace", function () { load(); Editor.SelectAll(); Editor.InsText("■a\r\n■b"); return marks(); });
	tryPut("edit.next.afterInsert", function () { load(); at(1, 1); Editor.InsText("new\r\n"); return walk("FuncListNext", 1, 1, 3); });
	tryPut("edit.lastLineMark.deleteEnd", function () { load(); Editor.GoFileEnd(); Editor.GoLineTop(0); Editor.DeleteBack(); return marks(); });
});

// 6. 解析し直す・しない
section("reanalyze", function () {
	tryPut("re.typed", function () { load(); at(5, 1); Editor.InsText("■new\r\n"); return marks(); });	// 新しい見出しには印がない
	tryPut("re.outline0", function () { Editor.Outline(0); return marks(); });	// 開いていて同じ種類：解析しない
	tryPut("re.outline1", function () { Editor.Outline(1); return marks(); });	// SHOW_RELOAD：解析し直す
	tryPut("re.outline2", function () { load(); at(5, 1); Editor.InsText("■new\r\n"); Editor.Outline(2); var a = marks(); Editor.Outline(2); return a + " / " + marks(); });	// 2 回の Outline(2)（閉じる・開く／解析し直すかどうか）
	tryPut("re.changeType", function () { load(); at(5, 1); Editor.InsText("■new\r\n"); Editor.ChangeType(15); return marks(); });	// タイプを変えたとき
	tryPut("re.changeTypeBack", function () { Editor.ChangeType(T_TEXT); return marks(); });
	tryPut("re.bookmarkView", function () {
		load(); at(5, 1); Editor.InsText("■new\r\n"); at(2, 1); Editor.BookmarkSet(); Editor.BookmarkView(); var a = marks(); Editor.BookmarkReset(); return a;	// ブックマークの一覧は印を変えない
	});
	tryPut("re.noHeadings", function () { setText("a\r\nb\r\nc"); analyze(T_TEXT); return marks(); });
});

// 7. 印がないとき（メッセージ）
section("none", function () {
	tryPut("none.next", function () { setText("a\r\nb\r\nc"); analyze(T_TEXT); at(2, 2); Editor.FuncListNext(); return state(); });
	tryPut("none.prev", function () { at(2, 2); Editor.FuncListPrev(); return state(); });
	tryPut("none.selNext", function () { at(1, 1); Editor.MoveCursor(2, 1, 1); Editor.FuncListNext(); return state(); });
	tryPut("none.emptyDoc", function () { setText(""); analyze(T_TEXT); Editor.FuncListNext(); return state(); });
});

finish();
