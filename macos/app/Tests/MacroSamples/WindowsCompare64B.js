// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 64 步（和 Windows 版全面对照）：検索・マーク・モード・マクロ専用の命令と関数を Windows 版と Mac 版で比べる。
// ブックマーク・対括弧・検索開始位置・DIFF・挿入／上書き・入力改行コード・引用符・折り返し方法・矩形テキスト挿入・
// 取り消しのまとまり（OpeBlK）・クリップボード・タブ幅・折り返し桁・再描画スイッチ・メッセージボックス（文字はテストの側が「dialog=」で足す）。
var R = [];
// 各部分は section() で実行する（失敗しても次の部分を続け、「error.<部分>=」を書く）
function section(name, f) {
	progress("section " + name);
	try {
		f();
	} catch (e) {
		put("error." + name, e.message);
	}
}
var DOC, BR, EOLS;
var DATA = "%DATA%", OUT = "%OUT%";
var SEP = DATA.indexOf("\\") >= 0 ? "\\" : "/";

function put(name, value) {
	R.push(name + "=" + value);
	progress(name + "=" + value);
}
//! Windows だけ：途中経過を %OUT%/progress.log に足す（止まったときにどこまで進んだか分かるように。CI がログに出す）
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
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return esc(a.join(""));
}
function state(name) {
	put(name, docText() + " @" + caret() + " " + sel());
}
function attrs(kind) {
	var a = [];
	for (var i = 1; i <= Editor.GetLineCount(0); i++) {
		var v = Editor.GetLineAttribute(i, kind);
		if (v != 0) a.push(i + (v == 1 ? "" : "=" + v));
	}
	return a.join(",");
}
function call(name, f) {
	try {
		f();
	} catch (e) {
		put(name, "error=" + e.message);
	}
}
function clear() {
	Editor.SelectAll();
	Editor.Delete();
}
function setup(lines) {
	clear();
	Editor.InsText(lines.join("\r\n"));
	Editor.MoveCursor(1, 1, 0);
}

// ----- ブックマーク -----
section("ブックマーク", function () {
DOC = ["int main(void)", "{", "\tif (a[1] == (b + 2)) {", "\t\treturn 0; // TODO", "\t}", "\tfoo(\"(\", ')');", "}", "", "TODO end"];
setup(DOC);
Editor.MoveCursor(2, 1, 0); Editor.BookmarkSet();
Editor.MoveCursor(5, 1, 0); Editor.BookmarkSet();
Editor.MoveCursor(9, 1, 0); Editor.BookmarkSet();
put("bookmarks", attrs(2));
Editor.MoveCursor(1, 3, 0);
call("BookmarkNext", function () { Editor.BookmarkNext(); state("BookmarkNext1"); Editor.BookmarkNext(); state("BookmarkNext2"); Editor.BookmarkNext(); state("BookmarkNext3"); Editor.BookmarkNext(); state("BookmarkNext4.wrap"); });
call("BookmarkPrev", function () { Editor.BookmarkPrev(); state("BookmarkPrev1"); Editor.BookmarkPrev(); state("BookmarkPrev2"); });
Editor.MoveCursor(5, 1, 0); Editor.BookmarkSet(); put("bookmark.toggle", attrs(2));
call("BookmarkReset", function () { Editor.BookmarkReset(); put("BookmarkReset", attrs(2)); });
call("BookmarkPattern", function () {
	Editor.BookmarkPattern("TODO", 0); put("BookmarkPattern(TODO,0)", attrs(2));
	Editor.BookmarkReset();
	Editor.BookmarkPattern("todo", 0); put("BookmarkPattern(todo,0)", attrs(2));
	Editor.BookmarkReset();
	Editor.BookmarkPattern("todo", 2); put("BookmarkPattern(todo,2)", attrs(2));
	Editor.BookmarkReset();
	Editor.BookmarkPattern("^\\t+[a-z]", 4); put("BookmarkPattern(regex,4)", attrs(2));
	Editor.BookmarkReset();
});
// 行を足す・消すとブックマークがついていく
Editor.MoveCursor(4, 1, 0); Editor.BookmarkSet();
Editor.MoveCursor(1, 1, 0); Editor.InsText("new\r\n");
put("bookmark.afterInsert", attrs(2));
Editor.MoveCursor(1, 1, 0); Editor.DeleteLine();
put("bookmark.afterDelete", attrs(2));
Editor.BookmarkReset();
});

// ----- 対括弧 -----
section("対括弧", function () {
BR = [[3, 5], [3, 8], [3, 11], [3, 21], [3, 23], [1, 9], [1, 14], [6, 6], [6, 11], [2, 1], [7, 1], [4, 3]];
for (var b = 0; b < BR.length; b++) {
	setup(DOC);
	Editor.MoveCursor(BR[b][0], BR[b][1], 0);
	call("BracketPair", function () { Editor.BracketPair(); state("BracketPair@" + BR[b][0] + ":" + BR[b][1]); });
}
});

// ----- 検索開始位置へ戻る・検索マーク -----
section("検索開始位置へ戻る・検索マーク", function () {
setup(DOC);
Editor.MoveCursor(2, 1, 0);
Editor.SearchNext("TODO", 0);
state("SearchNext.TODO");
Editor.SearchNext("TODO", 0);
state("SearchNext.TODO2");
call("SearchStartPos", function () { Editor.SearchStartPos(); state("SearchStartPos"); });
call("SearchClearMark", function () { Editor.SearchClearMark(); state("SearchClearMark"); });
});

// ----- DIFF -----
section("DIFF", function () {
setup(["line 1", "line 2", "line 3", "line 4", "line 5"]);
call("Diff", function () {
	Editor.Diff(DATA + SEP + "diff-b.txt", 0);
	put("Diff.marks", attrs(3));
	Editor.MoveCursor(1, 1, 0);
	Editor.DiffNext(); state("DiffNext1");
	Editor.DiffNext(); state("DiffNext2");
	Editor.DiffNext(); state("DiffNext3");
	Editor.DiffPrev(); state("DiffPrev1");
	Editor.DiffReset(); put("DiffReset", attrs(3));
});
});

// ----- 挿入／上書き -----
section("挿入／上書き", function () {
setup(["abcdef", "あいうえ"]);
put("IsInsMode.default", Editor.IsInsMode());
Editor.ChgmodINS();
put("IsInsMode.after", Editor.IsInsMode());
Editor.MoveCursor(1, 2, 0); Editor.InsText("XY"); state("overwrite.InsText");
Editor.MoveCursor(1, 2, 0); Editor.Char(0x5A); state("overwrite.Char");
Editor.MoveCursor(2, 2, 0); Editor.Char(0x41); state("overwrite.zenkaku");
Editor.MoveCursor(1, 6, 0); Editor.Char(0x51); Editor.Char(0x52); state("overwrite.lineend");
Editor.ChgmodINS();
put("IsInsMode.back", Editor.IsInsMode());
});

// ----- 入力改行コード -----
section("入力改行コード", function () {
EOLS = [1, 2, 3, 4, 5, 6, 7, 0, 9];
for (var e = 0; e < EOLS.length; e++) {
	setup(["a", "b"]);
	call("ChgmodEOL", function () { Editor.ChgmodEOL(EOLS[e]); Editor.MoveCursor(1, 2, 0); Editor.Char(13); put("ChgmodEOL(" + EOLS[e] + ")", docText() + " code=" + Editor.GetLineCode()); });
}
Editor.ChgmodEOL(1);
});

// ----- 引用符（SetMsgQuoteStr）と引用符付きコピー -----
section("引用符（SetMsgQuoteStr）と引用符付きコピー", function () {
setup(["one", "two"]);
call("SetMsgQuoteStr", function () {
	Editor.SetMsgQuoteStr("# ");
	Editor.SelectAll(); Editor.CopyLinesAsPassage(); put("CopyLinesAsPassage(#)", esc(Editor.GetClipboard(0)));
	Editor.SetMsgQuoteStr("> ");
});
});

// ----- 折り返し方法（TextWrapMethod）・折り返し桁・タブ幅・現在のウィンドウ幅で折り返し -----
section("折り返し方法（TextWrapMethod）・折り返し桁・タブ幅・現在のウィンドウ幅で折り返し", function () {
setup(["0123456789012345678901234567890123456789012345678901234567890123456789", "\tx"]);
call("ChangeWrapColm(get)", function () { put("ChangeWrapColm(get)", Editor.ChangeWrapColm(0)); });
call("ChangeWrapColm(30)", function () { put("ChangeWrapColm(30)", Editor.ChangeWrapColm(30) + " layout=" + Editor.GetLineCount(1)); });
call("ChangeWrapColm(1)", function () { put("ChangeWrapColm(1)", Editor.ChangeWrapColm(1) + " now=" + Editor.ChangeWrapColm(0)); });
call("ChangeWrapColm(9999)", function () { put("ChangeWrapColm(9999)", Editor.ChangeWrapColm(9999) + " now=" + Editor.ChangeWrapColm(0)); });
call("ChangeWrapColm", function () { Editor.ChangeWrapColm(30); });
call("TextWrapMethod", function () {
	Editor.TextWrapMethod(0); put("TextWrapMethod(0)", Editor.GetLineCount(1) + " wrap=" + Editor.ChangeWrapColm(0));
	Editor.TextWrapMethod(1); put("TextWrapMethod(1)", Editor.GetLineCount(1) + " wrap=" + Editor.ChangeWrapColm(0));
	Editor.TextWrapMethod(2); put("TextWrapMethod(2)", "wrap=" + (Editor.ChangeWrapColm(0) == Editor.GetViewColumns() ? "C" : Editor.ChangeWrapColm(0) + "/C" + Editor.GetViewColumns()));
	Editor.TextWrapMethod(1);
});
call("WrapWindowWidth", function () {
	Editor.ChangeWrapColm(30);
	Editor.WrapWindowWidth(); var w = Editor.ChangeWrapColm(0);
	put("WrapWindowWidth", w == Editor.GetViewColumns() ? "C" : w + "/C" + Editor.GetViewColumns());
	Editor.WrapWindowWidth(); put("WrapWindowWidth.again", Editor.ChangeWrapColm(0) == w ? "same" : "changed:" + Editor.ChangeWrapColm(0));
});
call("ChangeTabWidth(get)", function () { put("ChangeTabWidth(get)", Editor.ChangeTabWidth(0)); });
call("ChangeTabWidth(8)", function () { put("ChangeTabWidth(8)", Editor.ChangeTabWidth(8) + " now=" + Editor.ChangeTabWidth(0)); });
call("tab8.caret", function () { Editor.MoveCursor(2, 2, 0); put("tab8.caret", caret()); });
call("ChangeTabWidth(0x41)", function () { put("ChangeTabWidth(0x41)", Editor.ChangeTabWidth(65) + " now=" + Editor.ChangeTabWidth(0)); });
call("ChangeTabWidth", function () { Editor.ChangeTabWidth(4); });
});

// ----- 矩形テキスト挿入（InsBoxText） -----
section("矩形テキスト挿入（InsBoxText）", function () {
setup(["abcdef", "ghijkl", "mn", "opqrstu"]);
Editor.MoveCursor(1, 3, 0);
call("InsBoxText", function () { Editor.InsBoxText("XX\r\nYY\r\nZZZ\r\n"); state("InsBoxText"); });
Editor.MoveCursor(3, 4, 0);
call("InsBoxText.short", function () { Editor.InsBoxText("1\r\n2\r\n3\r\n"); state("InsBoxText.beyond"); });
});

// ----- 逆TABインデント -----
section("逆TABインデント", function () {
setup(["\t\tab", "    cd", "  \tef", "gh"]);
Editor.SelectAll(); Editor.UnindentTab(); state("UnindentTab");
Editor.UnindentTab(); state("UnindentTab2");
Editor.MoveCursor(1, 1, 0); Editor.UnindentTab(); state("UnindentTab.nosel");
});

// ----- 取り消しのまとまり（OpeBlK） -----
section("取り消しのまとまり（OpeBlK）", function () {
setup(["base"]);
Editor.MoveCursor(1, 5, 0);
call("UndoBuffer", function () {
	Editor.AddRefUndoBuffer();
	Editor.InsText("1"); Editor.InsText("2");
	Editor.AppendUndoBufferCursor();
	Editor.SetUndoBuffer();
	Editor.InsText("3");
	Editor.CommitUndoBuffer();
	Editor.InsText("4");
	state("undo.before");
	Editor.Undo(); state("undo1");
	Editor.Undo(); state("undo2");
	Editor.Undo(); state("undo3");
	Editor.Redo(); state("redo1");
	put("IsPossibleUndo", Editor.IsPossibleUndo() + " redo=" + Editor.IsPossibleRedo());
});
});

// ----- クリップボード -----
section("クリップボード", function () {
Editor.SetClipboard(0, "clip text");
put("GetClipboard", esc(Editor.GetClipboard(0)));
call("ClipboardEmpty", function () { Editor.ClipboardEmpty(); put("ClipboardEmpty", "[" + esc(Editor.GetClipboard(0)) + "]"); });
Editor.SetClipboard(1, "box\r\ntext\r\n"); setup(["12345", "67890"]); Editor.MoveCursor(1, 2, 0); Editor.Paste(); state("Paste.boxclip");
Editor.SetClipboard(2, "line\r\n"); setup(["12345", "67890"]); Editor.MoveCursor(2, 3, 0); Editor.Paste(); state("Paste.lineclip");
Editor.SetClipboard(0, "a\r\nb"); setup(["12345", "67890", "abcde"]); Editor.MoveCursor(1, 2, 0); Editor.PasteBox(); state("PasteBox");
setup(["12345", "67890"]); Editor.MoveCursor(1, 2, 0); Editor.MoveCursor(2, 4, 1); Editor.Cut(); state("Cut"); put("Cut.clip", esc(Editor.GetClipboard(0)));
setup(["12345", "67890"]); Editor.MoveCursor(1, 2, 0); Editor.MoveCursor(2, 4, 2); Editor.Copy(); put("Copy.box", esc(Editor.GetClipboard(0)));
setup(["12345", "67890"]); Editor.MoveCursor(1, 2, 0); Editor.Copy(); put("Copy.nosel", esc(Editor.GetClipboard(0)));
setup(["12345", "67890"]); Editor.MoveCursor(1, 2, 0); Editor.Cut(); state("Cut.nosel"); put("Cut.nosel.clip", esc(Editor.GetClipboard(0)));
});

// ----- 再描画スイッチ・ステータス・Cookie・その他の関数 -----
section("再描画スイッチ・ステータス・Cookie・その他の関数", function () {
put("GetDrawSwitch", Editor.GetDrawSwitch());
put("SetDrawSwitch(0)", Editor.SetDrawSwitch(0) + " now=" + Editor.GetDrawSwitch());
Editor.SetDrawSwitch(1);
put("IsShownStatus", Editor.IsShownStatus());
call("StatusMsg", function () { Editor.StatusMsg("status message", 0); put("StatusMsg", "ok"); });
call("MsgBeep", function () { Editor.MsgBeep(-1); put("MsgBeep", "ok"); });
put("GetSaveFilename", "[" + Editor.GetSaveFilename() + "]");
put("GetFilename", "[" + Editor.GetFilename() + "]");
put("ExpandParameter($N)", Editor.ExpandParameter("$N"));
put("ExpandParameter($A)", Editor.ExpandParameter("$A"));
put("ExpandParameter($B)", Editor.ExpandParameter("$B"));
put("ExpandParameter($R$w$M$U$I)", Editor.ExpandParameter("[$R][$w][$M][$U][$I]"));
put("Sleep", Editor.Sleep(10));
});

// ----- メッセージボックス（Windows は CI が最初のボタンで閉じる。Mac はテストが同じ答えを返す） -----
section("メッセージボックス（Windows は CI が最初のボタンで閉じる。Mac はテストが同じ答えを返す）", function () {
put("MessageBox", Editor.MessageBox("MessageBox text", 0));
put("MessageBox(OKCANCEL|ICONQUESTION)", Editor.MessageBox("question", 0x21));
put("MessageBox(YESNOCANCEL)", Editor.MessageBox("yes no cancel", 3));
put("ErrorMsg", Editor.ErrorMsg("error message"));
put("WarnMsg", Editor.WarnMsg("warning message"));
put("InfoMsg", Editor.InfoMsg("info message"));
put("OkCancelBox", Editor.OkCancelBox("ok cancel"));
put("YesNoBox", Editor.YesNoBox("yes no"));
put("InputBox", Editor.InputBox("input message", "default", 5));
put("InputBox.long", Editor.InputBox("input long", "0123456789", 4));
});

clear();
Editor.InsText(R.join("\r\n"));
