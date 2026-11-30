// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 56 步：単語・行単位の編集を Windows 版サクラエディタ（官方发布的 sakura.exe）と Mac 版で実行して結果を比べる。
// WordDeleteToStart・WordDeleteToEnd・WordCut・WordDelete・LineCutToStart・LineCutToEnd・LineDeleteToStart・LineDeleteToEnd・
// CutLine・DeleteLine・DuplicateLine・IndentSpace・UnindentSpace・LTrim・RTrim・SortAsc・SortDesc・Merge。
// 折り返し（ChangeWrapColumn）、矩形選択（MoveCursor の 2）、全角・半角カナ・漢字の文書で、文書（改行を <CRLF> で）・カーソル・
// 選択・クリップボードを書く。
// Mac：App 単元テスト JSMacroTests.testWindowsCompare56 が実行し、文書を WindowsCompare56.txt と比べる。
// Windows：CI の macro-windows が macos/tools/macro/windows-macro.ps1 で sakura.exe -M= で実行し、文書を同じファイルと比べる。
// Merge は結果をメッセージボックスで出す。Windows は windows-macro.ps1 が閉じて文字を「dialog=」の行で最後に足す。
// Mac はテストが同じ行を足す。ほかのメッセージボックスが出ることはしない（CI が止まる）。
// Undo はマクロ全体が一つの操作になるので、ここでは比べない（App・核心库の単元テストで確かめる）。
var R = [];

function put(name, value) {
	R.push(name + "=" + value);
}
function esc(s) {
	return s.replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>");
}
function clear() {
	Editor.SelectAll();
	Editor.Delete();
}
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return esc(a.join(""));
}
function caret() {
	return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
}
function sel() {
	return Editor.IsTextSelected() + "[" + esc(Editor.GetSelectedString(0)) + "]";
}
//! 文書・カーソル・選択
function state(name) {
	put(name, docText() + " @" + caret() + " " + sel());
}
function clip(name) {
	put(name + ".clip", "[" + esc(Editor.GetClipboard(0)) + "]");
}
//! 文書を作る（行の配列。最後の行は改行なし）。カーソルは先頭。改行は InsText で入れる（Char(13) の自動インデントを避ける）
function setup(lines) {
	clear();
	Editor.InsText(lines.join("\r\n"));
	Editor.MoveCursor(1, 1, 0);
}
function resetClip() {
	Editor.SetClipboard(0, "-");
}
function box(y1, x1, y2, x2) {
	Editor.MoveCursor(y1, x1, 0);
	Editor.MoveCursor(y2, x2, 2);
}
function select(y1, x1, y2, x2) {
	Editor.MoveCursor(y1, x1, 0);
	Editor.MoveCursor(y2, x2, 1);
}

Editor.ChangeWrapColumn(10);
var WORD = ["abc def.ghi 漢字かなカナ", "ｱｲｳ xyz"];

// ----- 単語 -----
setup(WORD); Editor.MoveCursor(1, 6, 0); Editor.WordDeleteToStart(); state("wordstart.mid");
setup(WORD); Editor.MoveCursor(1, 6, 0); Editor.WordDeleteToEnd(); state("wordend.mid");
setup(WORD); Editor.MoveCursor(1, 15, 0); Editor.WordDeleteToStart(); state("wordstart.kana");
setup(WORD); Editor.MoveCursor(1, 13, 0); Editor.WordDeleteToEnd(); state("wordend.kanji");
setup(WORD); Editor.MoveCursor(2, 1, 0); Editor.WordDeleteToStart(); state("wordstart.linetop");
setup(WORD); Editor.MoveCursor(1, 19, 0); Editor.WordDeleteToEnd(); state("wordend.lineend");
setup(WORD); select(1, 1, 1, 3); Editor.WordDeleteToEnd(); state("wordend.selected");
setup(WORD); box(1, 2, 2, 4); Editor.WordDeleteToStart(); state("wordstart.box");
setup(WORD); resetClip(); Editor.MoveCursor(1, 14, 0); Editor.WordCut(); state("wordcut.kanji"); clip("wordcut.kanji");
setup(WORD); resetClip(); Editor.MoveCursor(1, 8, 0); Editor.WordCut(); state("wordcut.dot"); clip("wordcut.dot");
setup(WORD); resetClip(); select(1, 5, 1, 10); Editor.WordCut(); state("wordcut.selected"); clip("wordcut.selected");
setup(WORD); resetClip(); box(1, 2, 2, 4); Editor.WordCut(); state("wordcut.box"); clip("wordcut.box");
setup(WORD); Editor.MoveCursor(2, 2, 0); Editor.WordDelete(); state("worddelete.hankana");
setup(WORD); Editor.MoveCursor(1, 4, 0); Editor.WordDelete(); state("worddelete.space");
setup(WORD); select(1, 2, 2, 2); Editor.WordDelete(); state("worddelete.selected");
setup(WORD); box(1, 2, 2, 4); Editor.WordDelete(); state("worddelete.box");

// ----- 行頭・行末まで（改行単位。折り返しても論理行） -----
var WRAP = ["あいうえおかきくけこさし", "xyz"];
setup(WRAP); resetClip(); Editor.MoveCursor(1, 8, 0); Editor.LineCutToStart(); state("linecutstart"); clip("linecutstart");
setup(WRAP); resetClip(); Editor.MoveCursor(1, 8, 0); Editor.LineCutToEnd(); state("linecutend"); clip("linecutend");
setup(WRAP); Editor.MoveCursor(1, 8, 0); Editor.LineDeleteToStart(); state("linedeletestart");
setup(WRAP); Editor.MoveCursor(1, 8, 0); Editor.LineDeleteToEnd(); state("linedeleteend");
setup(WRAP); Editor.MoveCursor(2, 1, 0); Editor.LineDeleteToStart(); state("linedeletestart.top");
setup(WRAP); Editor.MoveCursor(2, 4, 0); Editor.LineDeleteToEnd(); state("linedeleteend.end");
setup(WRAP); Editor.MoveCursor(1, 13, 0); Editor.LineDeleteToEnd(); state("linedeleteend.eol");
setup(WRAP); resetClip(); select(1, 2, 1, 4); Editor.LineCutToEnd(); state("linecutend.selected"); clip("linecutend.selected");
setup(WRAP); box(1, 2, 2, 3); Editor.LineDeleteToStart(); state("linedeletestart.box");

// ----- 行（折り返し単位） -----
setup(WRAP); resetClip(); Editor.MoveCursor(1, 8, 0); Editor.CutLine(); state("cutline.wrap2"); clip("cutline.wrap2");
setup(WRAP); resetClip(); Editor.MoveCursor(1, 12, 0); Editor.CutLine(); state("cutline.wrap3"); clip("cutline.wrap3");
setup(WRAP); resetClip(); Editor.MoveCursor(2, 3, 0); Editor.CutLine(); state("cutline.last"); clip("cutline.last");
setup(WRAP); resetClip(); select(1, 1, 1, 2); Editor.CutLine(); state("cutline.selected"); clip("cutline.selected");
setup(WRAP); Editor.MoveCursor(1, 3, 0); Editor.DeleteLine(); state("deleteline.wrap1");
setup(WRAP); Editor.MoveCursor(1, 8, 0); Editor.DeleteLine(); state("deleteline.wrap2");
setup(WRAP); Editor.MoveCursor(2, 2, 0); Editor.DeleteLine(); state("deleteline.last");
setup(WRAP); Editor.MoveCursor(1, 3, 0); Editor.DuplicateLine(); state("duplicate.wrap1");
setup(WRAP); Editor.MoveCursor(1, 12, 0); Editor.DuplicateLine(); state("duplicate.wrap3");
setup(WRAP); Editor.MoveCursor(2, 2, 0); Editor.DuplicateLine(); state("duplicate.last");
setup(WRAP); select(1, 1, 2, 2); Editor.DuplicateLine(); state("duplicate.selected");

// ----- SPACE インデント -----
var IND = ["a", "  b", "\tc", "あ", "d"];
setup(IND); select(1, 1, 4, 1); Editor.IndentSpace(); state("indentspace.lines");
setup(IND); select(1, 1, 4, 1); Editor.UnindentSpace(); state("unindentspace.lines");
Editor.UnindentSpace(); state("unindentspace.lines2");
setup(IND); select(2, 2, 3, 2); Editor.UnindentSpace(); state("unindentspace.partial");
setup(IND); select(1, 1, 1, 2); Editor.IndentSpace(); state("indentspace.oneline");
setup(IND); Editor.MoveCursor(4, 2, 0); Editor.IndentSpace(); state("indentspace.none");
setup(IND); Editor.MoveCursor(2, 3, 0); Editor.UnindentSpace(); state("unindentspace.none");
setup(IND); box(1, 1, 3, 2); Editor.IndentSpace(); state("indentspace.box");
setup(IND); box(2, 1, 3, 2); Editor.UnindentSpace(); state("unindentspace.box");

// ----- TRIM -----
var TRIM = ["  ab  ", "\t c\t", " 　全角　 ", "x"];
setup(TRIM); Editor.SelectAll(); Editor.LTrim(); state("ltrim.all");
setup(TRIM); Editor.SelectAll(); Editor.RTrim(); state("rtrim.all");
setup(TRIM); Editor.MoveCursor(2, 2, 0); Editor.RTrim(); state("rtrim.none");
setup(TRIM); Editor.MoveCursor(3, 2, 0); Editor.LTrim(); state("ltrim.none");
setup(TRIM); select(1, 2, 2, 2); Editor.LTrim(); state("ltrim.partial");
setup(TRIM); box(1, 1, 3, 4); Editor.LTrim(); state("ltrim.box");
setup(TRIM); box(1, 3, 3, 7); Editor.RTrim(); state("rtrim.box");

// ----- ソート -----
// 全体の選択は、カーソルを先頭にして選択する（原版の SelectAll はカーソルを動かさないが、Mac 版はカーソルが選択の端なので）
var SORT = ["b", "a1", "C", "あ", "a", "ｱ", "z"];
setup(SORT); select(7, 2, 1, 1); Editor.SortAsc(); state("sortasc.all");
setup(SORT); select(7, 2, 1, 1); Editor.SortDesc(); state("sortdesc.all");
setup(SORT); select(2, 1, 5, 1); Editor.SortAsc(); state("sortasc.part");
setup(SORT); select(2, 2, 5, 1); Editor.SortDesc(); state("sortdesc.part");
setup(SORT); Editor.MoveCursor(2, 1, 0); Editor.SortAsc(); state("sortasc.none");
var BOXSORT = ["x3 b", "y1 a", "z2 cc", "w1 d"];
setup(BOXSORT); box(1, 2, 4, 3); Editor.SortAsc(); state("sortasc.box");
setup(BOXSORT); box(1, 2, 4, 3); Editor.SortDesc(); state("sortdesc.box");
setup(BOXSORT); box(1, 4, 4, 6); Editor.SortAsc(); state("sortasc.box2");

// ----- マージ -----
var MERGE = ["a", "a", "b", "b", "b", "a", "c"];
setup(MERGE); select(7, 2, 1, 1); Editor.Merge(); state("merge.all");
setup(MERGE); select(3, 1, 5, 1); Editor.Merge(); state("merge.part");
setup(["x", "y"]); select(2, 2, 1, 1); Editor.Merge(); state("merge.none");
setup(MERGE); Editor.MoveCursor(2, 1, 0); Editor.Merge(); state("merge.noselection");

// ----- 結果を文書に書く -----
Editor.ChangeWrapColumn(120);
clear();
for (var j = 0; j < R.length; j++) {
	Editor.InsText(R[j]);
	Editor.Char(13);
}
