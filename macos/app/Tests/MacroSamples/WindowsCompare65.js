// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 65 步：第 64 步の差異表の「要修的问题」14〜17 を Windows 版サクラエディタ（官方发布的 sakura.exe）と Mac 版で比べる。
// 14 取り消しのまとまり（命令ごとの取り消し単位、AddRefUndoBuffer・SetUndoBuffer・CommitUndoBuffer・AppendUndoBufferCursor）、
// 15 ChgmodEOL（NEL・LS・PS、0・9 は前のまま）、16 InsBoxText（矩形テキスト挿入）、17 逆TABインデント・TABインデントの後の選択範囲。
// 文書（改行を <CRLF> で）・カーソル・選択を書く。
// Mac：App 単元テスト JSMacroTests.testWindowsCompare65 が実行し、文書を WindowsCompare65.txt と比べる。
// Windows：CI の macro-windows が macos/tools/macro/windows-macro.ps1 で sakura.exe -M= で実行し、文書を同じファイルと比べる。
// ファイルの読み書き（18〜21）は文字にパスが入る対話があるので、第 64 步の対照（compare64-check）と App 単元テスト Step65Tests で確かめる。
var R = [];

function put(name, value) {
	R.push(name + "=" + value);
}
function esc(s) {
	return String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>")
		.replace(/\u0085/g, "<NEL>").replace(/\u2028/g, "<LS>").replace(/\u2029/g, "<PS>")
		.replace(/[\x00-\x1f\x7f]/g, function (c) { return "<" + c.charCodeAt(0) + ">"; });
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
	var t = Editor.IsTextSelected();
	if (t == 0) return "nosel";
	return "sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + Editor.GetSelectColmFrom() + "-" + Editor.GetSelectLineTo() + ":" + Editor.GetSelectColmTo() + ")";
}
//! 文書・カーソル・選択
function state(name) {
	put(name, docText() + " @" + caret() + " " + sel());
}
//! 文書を作る（行の配列。最後の行は改行なし）。カーソルは先頭。改行は InsText で入れる（Char(13) の自動インデントを避ける）
function setup(lines) {
	clear();
	Editor.InsText(lines.join("\r\n"));
	Editor.MoveCursor(1, 1, 0);
}
function undoState() {
	return "undo=" + Editor.IsPossibleUndo() + " redo=" + Editor.IsPossibleRedo();
}

// ----- 14 取り消しのまとまり -----
// 命令ごとに一つの取り消し単位
setup(["base"]);
Editor.MoveCursor(1, 5, 0);
Editor.InsText("1"); Editor.InsText("2"); Editor.Char(51);
state("each.before");
Editor.Undo(); state("each.undo1");
Editor.Undo(); state("each.undo2");
Editor.Redo(); state("each.redo1");
put("each.possible", undoState());

// AddRefUndoBuffer〜SetUndoBuffer は一つ、AppendUndoBufferCursor はカーソルの位置を足す、CommitUndoBuffer は閉じて開き直す
setup(["base"]);
Editor.MoveCursor(1, 5, 0);
Editor.AddRefUndoBuffer();
Editor.InsText("1"); Editor.InsText("2");
Editor.AppendUndoBufferCursor();
Editor.SetUndoBuffer();
Editor.InsText("3");
Editor.CommitUndoBuffer();
Editor.InsText("4");
state("block.before");
Editor.Undo(); state("block.undo1");
Editor.Undo(); state("block.undo2");
Editor.Undo(); state("block.undo3");
Editor.Redo(); state("block.redo1");
Editor.Redo(); state("block.redo2");
put("block.possible", undoState());

// 入れ子の AddRefUndoBuffer：SetUndoBuffer 1 回では閉じない。CommitUndoBuffer は開いたまま途中で区切る
setup(["n"]);
Editor.MoveCursor(1, 2, 0);
Editor.AddRefUndoBuffer();
Editor.AddRefUndoBuffer();
Editor.InsText("a");
Editor.SetUndoBuffer();
Editor.InsText("b");
Editor.CommitUndoBuffer();
Editor.InsText("c");
Editor.InsText("d");
Editor.SetUndoBuffer();
Editor.InsText("e");
state("nest.before");
Editor.Undo(); state("nest.undo1");
Editor.Undo(); state("nest.undo2");
Editor.Undo(); state("nest.undo3");
put("nest.possible", undoState());

// AppendUndoBufferCursor だけ（カーソルの移動も取り消しの一つ）
setup(["xyz"]);
Editor.MoveCursor(1, 3, 0);
Editor.AppendUndoBufferCursor();
Editor.MoveCursor(1, 1, 0);
Editor.InsText("Q");
state("cursor.before");
Editor.Undo(); state("cursor.undo1");
Editor.Undo(); state("cursor.undo2");

// ----- 15 入力改行コード（ChgmodEOL） -----
var EOLS = [1, 3, 4, 5, 6, 7, 0, 9, 2];
for (var e = 0; e < EOLS.length; e++) {
	setup(["a", "b"]);
	Editor.ChgmodEOL(EOLS[e]);
	Editor.MoveCursor(1, 2, 0);
	Editor.Char(13);
	put("ChgmodEOL(" + EOLS[e] + ")", docText() + " code=" + Editor.GetLineCode() + " lines=" + Editor.GetLineCount(0));
}
Editor.ChgmodEOL(1);

// ----- 16 矩形テキスト挿入（InsBoxText） -----
setup(["abcdef", "ghijkl", "mn", "opqrstu"]);
Editor.MoveCursor(1, 3, 0);
Editor.InsBoxText("XX\r\nYY\r\nZZZ\r\n"); state("InsBoxText");
Editor.MoveCursor(3, 4, 0);
Editor.InsBoxText("1\r\n2\r\n3\r\n"); state("InsBoxText.beyond");
setup(["abc", "def"]);
Editor.MoveCursor(1, 2, 0); Editor.MoveCursor(2, 3, 1);
Editor.InsBoxText("P\r\nQ"); state("InsBoxText.selected");
setup(["abc", "def"]);
Editor.MoveCursor(1, 2, 0);
Editor.InsBoxText("あ\r\nい"); state("InsBoxText.zenkaku");
Editor.Undo(); state("InsBoxText.undo");

// ----- 17 TABインデント・逆TABインデントの後の選択範囲 -----
setup(["\t\tab", "    cd", "  \tef", "gh"]);
Editor.SelectAll(); Editor.UnindentTab(); state("UnindentTab.all");
Editor.UnindentTab(); state("UnindentTab.all2");
Editor.MoveCursor(1, 1, 0); Editor.MoveCursor(3, 2, 1); Editor.UnindentTab(); state("UnindentTab.part");
setup(["ab", "cd", "ef"]);
Editor.SelectAll(); Editor.IndentTab(); state("IndentTab.all");
Editor.IndentTab(); state("IndentTab.all2");
Editor.UnindentTab(); Editor.UnindentTab(); state("IndentTab.back");
setup(["ab", "cd", "ef", ""]);
Editor.SelectAll(); Editor.UnindentTab(); state("UnindentTab.lastEmpty");
setup([" a", " b", "c"]);
Editor.SelectAll(); Editor.UnindentSpace(); state("UnindentSpace.all");
Editor.IndentSpace(); state("IndentSpace.all");

// ----- 結果を文書に書く -----
Editor.ChgmodEOL(1);
clear();
for (var j = 0; j < R.length; j++) {
	Editor.InsText(R[j]);
	Editor.Char(13);
}
