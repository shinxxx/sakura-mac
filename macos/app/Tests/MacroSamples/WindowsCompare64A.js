// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 64 步（和 Windows 版全面对照）：カーソル移動・選択・矩形選択の命令を Windows 版（官方发布的 sakura.exe）と Mac 版で実行して比べる。
// 各命令の後のキャレット（$y:$x）・選択（IsTextSelected と範囲）・表示の一番上の行（GetViewTop）を書く。
// 画面の行数（GetViewLines）は窓口の大きさで違うので、ページ・半ページの移動量は L（画面の行数）を使った式で書く。
// Mac：App 単元テスト Step64DumpTests.testMacros が実行して compare64-mac/macros/ に書く。
// Windows：CI の compare64-windows が windows-macro.ps1 で実行して compare64-windows/macros/ に書く。比べるのは compare.py。
// JScript（ES3）で書く。命令がないときは「error=」を書いて続ける。
var R = [];
// 各部分は section() で実行する（失敗しても次の部分を続け、「error.<部分>=」を書く）
function section(name, f) {
	try {
		f();
	} catch (e) {
		put("error." + name, e.message);
	}
}
var lines, MOVES, STARTS, TOPARGS, SCROLLS, SELS, BOXES, MODS;

function put(name, value) {
	R.push(name + "=" + value);
}
function esc(s) {
	return String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>");
}
function L() {
	return Editor.GetViewLines();
}
//! 移動量を画面の行数 L の式で（小さいときは数のまま）
function sym(d) {
	var l = L();
	if (d >= -6 && d <= 6) return String(d);
	var c = [["L", l], ["L-1", l - 1], ["L-2", l - 2], ["L+1", l + 1], ["L/2", Math.floor(l / 2)], ["L/2-1", Math.floor(l / 2) - 1],
		["L/2+1", Math.floor(l / 2) + 1], ["(L-1)/2", Math.floor((l - 1) / 2)], ["(L+1)/2", Math.floor((l + 1) / 2)]];
	for (var i = 0; i < c.length; i++) {
		if (d == c[i][1]) return c[i][0];
		if (d == -c[i][1]) return "-" + c[i][0];
	}
	return "?" + d + "/L" + l;
}
function caret() {
	return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
}
function sel() {
	var t = Editor.IsTextSelected();
	if (t == 0) return "nosel";
	return "sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + Editor.GetSelectColmFrom() + "-" + Editor.GetSelectLineTo() + ":" + Editor.GetSelectColmTo() + ")";
}
var lastTop = 0, lastLine = 0;
function mark() {
	lastTop = Editor.GetViewTop();
	lastLine = Number(Editor.ExpandParameter("$y"));
}
//! キャレット・選択・表示の一番上（前の mark() からの移動量）
function state(name) {
	var top = Editor.GetViewTop();
	var line = Number(Editor.ExpandParameter("$y"));
	put(name, caret() + " " + sel() + " dline=" + sym(line - lastLine) + " dtop=" + sym(top - lastTop) + " lock=" + Editor.IsTextSelectingLock());
}
function call(f, args) {
	try {
		if (args === undefined) Editor[f]();
		else if (args.length == 1) Editor[f](args[0]);
		else Editor[f](args[0], args[1]);
		return true;
	} catch (e) {
		put(f, "error=" + e.message);
		return false;
	}
}
function clear() {
	Editor.SelectAll();
	Editor.Delete();
}
function moveTo(y, x) {
	Editor.CancelMode();
	Editor.MoveCursor(y, x, 0);
}

// ----- 文書：300 行。単語・全角・TAB・空行（段落）・折り返す長い行 -----
section("文書：300 行。単語・全角・TAB・空行（段落）・折り返す長い行", function () {
call("ChangeTabWidth", [4]);
call("ChangeWrapColm", [40]);
clear();
lines = [];
for (var i = 1; i <= 300; i++) {
	if (i % 7 == 0) lines.push("");
	else if (i % 11 == 0) lines.push("long line " + i + " abcdefghij klmnopqrst uvwxyz0123 456789ABCD EFGHIJKLMN OPQRSTUVWX");
	else if (i % 5 == 0) lines.push("\tindent " + i + "\tあいう 漢字かな カタカナ, foo_bar(baz);");
	else lines.push("line " + i + " word_one wordTwo  三つ目 four.five");
}
Editor.InsText(lines.join("\r\n"));
put("viewlines", L() > 20 ? "L>20" : "L=" + L());
put("linecount", Editor.GetLineCount(0) + "/" + Editor.GetLineCount(1));
});

// ----- カーソル移動（範囲選択なし） -----
section("カーソル移動（範囲選択なし）", function () {
MOVES = ["Up", "Down", "Left", "Right", "Up2", "Down2", "WordLeft", "WordRight", "GoLineTop", "GoLineEnd",
	"HalfPageUp", "HalfPageDown", "PageUp", "PageDown", "GoFileTop", "GoFileEnd",
	"GoNextParagraph", "GoPrevParagraph"];
// 始める位置：行頭・単語の中・全角の中・TAB の後・折り返した行の 2 行目・行末・文書の先頭・最後
STARTS = [[150, 1], [151, 9], [155, 15], [155, 2], [154, 50], [152, 100], [1, 1], [300, 1]];
for (var m = 0; m < MOVES.length; m++) {
	for (var s = 0; s < STARTS.length; s++) {
		moveTo(STARTS[s][0], STARTS[s][1]);
		Editor.SetViewTop(Math.max(1, STARTS[s][0] - 10));
		mark();
		if (call(MOVES[m])) state(MOVES[m] + "@" + STARTS[s][0] + ":" + STARTS[s][1]);
	}
}
// 繰り返し（同じ行の中を行き来する：上下で元の桁に戻るか）
moveTo(154, 50); mark();
call("Up"); call("Up"); call("Down"); call("Down"); state("updown.keepcolumn");
moveTo(155, 15); mark();
call("Down"); call("Down"); call("Up"); state("down.zenkaku");
// GoLineTop の引数（原版：0 空白を飛ばす・1 改行単位・4 選択・8 先頭へ戻らない 等）
TOPARGS = [0, 1, 2, 4, 8, 9];
for (var a = 0; a < TOPARGS.length; a++) {
	moveTo(155, 12); mark(); call("GoLineTop", [TOPARGS[a]]); state("GoLineTop(" + TOPARGS[a] + ")");
	moveTo(155, 12); mark(); call("GoLineTop", [TOPARGS[a]]); call("GoLineTop", [TOPARGS[a]]); state("GoLineTop(" + TOPARGS[a] + ")x2");
	moveTo(154, 45); mark(); call("GoLineEnd", [TOPARGS[a]]); state("GoLineEnd(" + TOPARGS[a] + ")");
}
});

// ----- 画面のスクロール -----
section("画面のスクロール", function () {
SCROLLS = ["CurLineCenter", "CurLineTop", "CurLineBottom", "F_WndScrollDown", "F_WndScrollUp",
	"WheelUp", "WheelDown", "WheelPageUp", "WheelPageDown", "WheelLeft", "WheelRight", "WheelPageLeft", "WheelPageRight"];
for (var k = 0; k < SCROLLS.length; k++) {
	moveTo(150, 3);
	Editor.SetViewTop(140);
	mark();
	if (call(SCROLLS[k])) state(SCROLLS[k]);
}
Editor.SetViewTop(100); mark(); state("SetViewTop(100)");
put("GetViewTop", Editor.GetViewTop());
Editor.SetViewLeft(5); put("SetViewLeft(5)", Editor.ExpandParameter("$x"));
Editor.SetViewLeft(0);
put("GetViewColumns", Editor.GetViewColumns() > 30 ? "C>30" : "C=" + Editor.GetViewColumns());
});

// ----- 移動履歴 -----
section("移動履歴", function () {
moveTo(10, 1); call("MoveHistSet");
moveTo(200, 3); call("MoveHistSet");
moveTo(250, 5);
mark(); call("MoveHistPrev"); state("MoveHistPrev1");
mark(); call("MoveHistPrev"); state("MoveHistPrev2");
mark(); call("MoveHistNext"); state("MoveHistNext1");
mark(); call("MoveHistNext"); state("MoveHistNext2");
// 大きく移動すると自動で登録（原版 m_nCaretPosX_Prev／AddCaretPosToMoveHistory）
moveTo(20, 1); call("GoFileEnd"); call("GoFileTop");
mark(); call("MoveHistPrev"); state("MoveHistAuto1");
mark(); call("MoveHistPrev"); state("MoveHistAuto2");
});

// ----- 範囲選択（_Sel） -----
section("範囲選択（_Sel）", function () {
SELS = ["Up_Sel", "Down_Sel", "Left_Sel", "Right_Sel", "Up2_Sel", "Down2_Sel", "WordLeft_Sel", "WordRight_Sel",
	"GoLineTop_Sel", "GoLineEnd_Sel", "HalfPageUp_Sel", "HalfPageDown_Sel", "PageUp_Sel", "PageDown_Sel",
	"GoFileTop_Sel", "GoFileEnd_Sel", "GoNextParagraph_Sel", "GoPrevParagraph_Sel"];
for (var q = 0; q < SELS.length; q++) {
	moveTo(151, 9); Editor.SetViewTop(140); mark();
	if (call(SELS[q])) state(SELS[q]);
	// 続けてもう一度（選択を広げる）・逆向き
	if (call(SELS[q])) state(SELS[q] + "x2");
	Editor.CancelMode();
}
// 選択を始めてから普通の移動（BeginSelect：選択状態のロック）
moveTo(151, 9); mark(); call("BeginSelect"); state("BeginSelect");
call("Down"); call("Right"); call("Right"); state("BeginSelect.Down.Right2");
call("WordRight"); state("BeginSelect.WordRight");
call("BeginSelect"); state("BeginSelect.again");
call("Down"); state("BeginSelect.again.Down");
Editor.CancelMode(); state("CancelMode");
// 選択の後の普通の移動（選択の端へ）
moveTo(151, 9); call("Right_Sel"); call("Right_Sel"); call("Down_Sel"); call("Left"); state("sel.Left");
moveTo(151, 9); call("Right_Sel"); call("Right_Sel"); call("Down_Sel"); call("Right"); state("sel.Right");
moveTo(151, 9); call("Right_Sel"); call("Right_Sel"); call("Down_Sel"); call("Up"); state("sel.Up");
moveTo(151, 9); call("Right_Sel"); call("Right_Sel"); call("Down_Sel"); call("Down"); state("sel.Down");
moveTo(151, 9); call("Down_Sel"); call("Up_Sel"); state("sel.back");
});

// ----- 矩形選択（_BoxSel） -----
section("矩形選択（_BoxSel）", function () {
BOXES = ["Up_BoxSel", "Down_BoxSel", "Left_BoxSel", "Right_BoxSel", "Up2_BoxSel", "Down2_BoxSel",
	"WordLeft_BoxSel", "WordRight_BoxSel", "GoLogicalLineTop_BoxSel", "GoLineTop_BoxSel", "GoLineEnd_BoxSel",
	"HalfPageUp_BoxSel", "HalfPageDown_BoxSel", "PageUp_BoxSel", "PageDown_BoxSel", "GoFileTop_BoxSel", "GoFileEnd_BoxSel"];
for (var b = 0; b < BOXES.length; b++) {
	moveTo(152, 9); Editor.SetViewTop(140); mark();
	if (call(BOXES[b])) state(BOXES[b]);
	if (call(BOXES[b])) state(BOXES[b] + "x2");
	put(BOXES[b] + ".text", esc(Editor.GetSelectedString(0)).substring(0, 80));
	Editor.CancelMode();
}
moveTo(152, 9); mark(); call("BeginBoxSelect"); state("BeginBoxSelect");
call("Down"); call("Down"); call("Right"); call("Right"); call("Right"); state("BeginBoxSelect.move");
put("BeginBoxSelect.text", esc(Editor.GetSelectedString(0)));
Editor.CancelMode();
// 全角の途中・TAB の上で矩形
moveTo(155, 16); call("Down_BoxSel"); call("Right_BoxSel"); call("Right_BoxSel"); state("box.zenkaku");
put("box.zenkaku.text", esc(Editor.GetSelectedString(0)));
Editor.CancelMode();
moveTo(154, 1); call("Down_BoxSel"); call("Right_BoxSel"); call("Right_BoxSel"); state("box.tab");
put("box.tab.text", esc(Editor.GetSelectedString(0)));
Editor.CancelMode();
});

// ----- 変更行へ（GoModifyLineNext／Prev） -----
section("変更行へ（GoModifyLineNext／Prev）", function () {
moveTo(30, 1); Editor.InsText("X");
moveTo(60, 1); Editor.InsText("Y");
moveTo(90, 1); Editor.InsText("Z");
moveTo(1, 1);
MODS = ["GoModifyLineNext", "GoModifyLineNext", "GoModifyLineNext", "GoModifyLineNext", "GoModifyLinePrev", "GoModifyLinePrev"];
for (var n = 0; n < MODS.length; n++) { mark(); call(MODS[n]); state(MODS[n] + n); }
moveTo(1, 1); mark(); call("GoModifyLineNext_Sel"); state("GoModifyLineNext_Sel");
call("GoModifyLineNext_Sel"); state("GoModifyLineNext_Selx2");
moveTo(100, 1); mark(); call("GoModifyLinePrev_Sel"); state("GoModifyLinePrev_Sel");
Editor.CancelMode();
});

// ----- MoveCursorLayout（レイアウト単位：折り返した行の 2 行目） -----
section("MoveCursorLayout（レイアウト単位：折り返した行の 2 行目）", function () {
moveTo(1, 1); Editor.MoveCursorLayout(11, 3, 0); state("MoveCursorLayout(11,3)");
Editor.MoveCursorLayout(13, 2, 1); state("MoveCursorLayout(13,2,sel)");
Editor.CancelMode();
put("LayoutToLogicLineNum(13)", Editor.LayoutToLogicLineNum(13));
put("LogicToLayoutLineNum(11,45)", Editor.LogicToLayoutLineNum(11, 45));
put("LineColumnToIndex(11,45)", Editor.LineColumnToIndex(11, 45));
put("LineIndexToColumn(11,45)", Editor.LineIndexToColumn(11, 45));
put("LineIndexToColumn(5,3)", Editor.LineIndexToColumn(5, 3));
});

// 結果で文書を置き換える
clear();
Editor.InsText(R.join("\r\n"));
