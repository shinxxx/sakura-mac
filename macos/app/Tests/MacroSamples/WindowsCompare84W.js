// 第 84 步：先頭（末尾）から再検索（bSearchAll）。macos/tools/compare84/make84.py が WindowsCompare84N.js から作った（手で直さない）
// SAKURA-INI: Common	bSearchAll	1
// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 84 步（第 9 次全面对照）：行の印（ブックマーク・変更行）。保存してから編集したときにブックマークと変更行の印がどの行に付くか
// （文字の入力・改行・行の連結・行の削除・複写・複数行の挿入・貼り付け・選択の削除・並べ替え・インデント・変換・置換・矩形の削除・上書き）、
// その取り消し・やり直し・保存のあと、ブックマーク・変更行への移動（BookmarkNext/Prev・GoModifyLineNext/Prev(_Sel)）、
// BookmarkPattern・BookmarkSet の細かいところ、GetLineAttribute の引数、再読み込み・閉じて開き直したときのブックマークの復元。
// WindowsCompare84N（既定の設定）と WindowsCompare84W（「先頭（末尾）から再検索」bSearchAll）は同じ中身（84W は macos/tools/compare84/make84.py が 84N から作る。手で直さない）。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare84）が実行して compare84-mac/macros/ に書く。
// Windows：CI の compare84-windows が windows-macro.ps1 で実行して compare84-windows/macros/ に書く。比べるのは compare84/compare84.py。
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
function call(f) {
	Editor[f]();
}
function tryPut(name, f) {
	try {
		put(name, f());
	} catch (e) {
		put(name, "error=" + e.message);
	}
}
function attr(line, type) {
	try {
		return String(Editor.GetLineAttribute(line, type));
	} catch (e) {
		return "E";
	}
}
// 行の印：B＝ブックマークの行、M＝変更行（保存のあと変えた行）。文書の変更（mod）も
function marks() {
	var n = Editor.GetLineCount(0);
	var b = [], m = [];
	for (var i = 1; i <= n; i++) {
		if (attr(i, 2) == "1") b.push(i);
		if (attr(i, 0) == "1") m.push(i);
	}
	return "B[" + b.join(",") + "] M[" + m.join(",") + "] mod=" + Editor.ExpandParameter("${U?1$:0$}");
}
// 変更行の番号（GetLineAttribute の 1：その行を最後に変えた取り消しの番号）。番号の付け方そのものが違うと全部違って見えるので別の項目にする
function seqs() {
	var n = Editor.GetLineCount(0);
	var s = [];
	for (var i = 1; i <= n; i++) s.push(attr(i, 1));
	return s.join(",");
}
function state() {
	return docText() + " @" + caret() + " " + sel() + " " + marks();
}
function at(line, col) {
	Editor.CancelMode();
	Editor.MoveCursor(line, col, 0);
}
function atEnd(line) {
	at(line, 1);
	Editor.GoLineEnd();
}
function selRange(l1, c1, l2, c2) {
	at(l1, c1);
	Editor.BeginSelect();
	Editor.MoveCursor(l2, c2, 1);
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

// 1:半角 2:TODO（ブックマーク） 3:空行 4:全角 5:todo（ブックマーク） 6:TAB 7:短い 8:空行 9:TODO（ブックマーク） 10:最後の行（改行なし）
var BASE = "line1 alpha\r\nline2 TODO beta\r\n\r\nline4 あいう\r\nline5 todo\r\nline6\tgamma\r\nline7\r\n\r\nline9 TODO\r\nlast";
var FILE = DATA + SEP + "marks84.txt";
var saved = false;
function save() {
	if (!saved) {
		Editor.FileSaveAs(FILE, -1, 0);
		saved = true;
	} else {
		Editor.FileSave();
	}
}
// BASE にして、ブックマークを lines に付けて保存する（保存したので変更行の印はない）
function prep(lines, text) {
	setText(text === undefined ? BASE : text);
	Editor.BookmarkReset();
	for (var i = 0; i < lines.length; i++) {
		Editor.MoveCursor(lines[i], 1, 0);
		Editor.BookmarkSet();
	}
	save();
	Editor.GoFileTop();
	Editor.CancelMode();
}
var BM = [2, 5, 9];
// 置換・BookmarkPattern のオプションに 0x1000（マクロ専用：検索オプションを元に戻す）を足す。足さないと原版は共通設定の
// 「先頭（末尾）から再検索」などをオプションの値で上書きしたままにするので、84W の設定が後ろの移動の項目まで残らない（第 84 步の代码审查）
var KEEP = 0x1000;

// 保存のあとの編集：[名前, 操作]
var OPS = [
	["charMid", function () { at(2, 3); Editor.Char(0x5A); }],
	["charHead", function () { at(2, 1); Editor.Char(0x5A); }],
	["charEOF", function () { atEnd(10); Editor.Char(0x5A); }],
	["enterHead", function () { at(2, 1); Editor.Char(13); }],
	["enterMid", function () { at(2, 4); Editor.Char(13); }],
	["enterEnd", function () { atEnd(2); Editor.Char(13); }],
	["enterEmpty", function () { at(3, 1); Editor.Char(13); }],
	["enterEnd9", function () { atEnd(9); Editor.Char(13); }],
	["enterEOF", function () { atEnd(10); Editor.Char(13); }],
	["bsHead2", function () { at(2, 1); Editor.DeleteBack(); }],
	["bsHead3", function () { at(3, 1); Editor.DeleteBack(); }],
	["bsHead6", function () { at(6, 1); Editor.DeleteBack(); }],
	["bsMid", function () { at(5, 3); Editor.DeleteBack(); }],
	["delEnd1", function () { atEnd(1); Editor.Delete(); }],
	["delEnd2", function () { atEnd(2); Editor.Delete(); }],
	["delEnd9", function () { atEnd(9); Editor.Delete(); }],
	["delEmpty3", function () { at(3, 1); Editor.Delete(); }],
	["DeleteLine2", function () { at(2, 3); Editor.DeleteLine(); }],
	["DeleteLine4", function () { at(4, 3); Editor.DeleteLine(); }],
	["DeleteLine10", function () { at(10, 1); Editor.DeleteLine(); }],
	["CutLine5", function () { at(5, 1); Editor.CutLine(); }],
	["DuplicateLine2", function () { at(2, 3); Editor.DuplicateLine(); }],
	["DuplicateLine10", function () { at(10, 2); Editor.DuplicateLine(); }],
	["LineCutToEnd2", function () { at(2, 6); Editor.LineCutToEnd(); }],
	["LineDeleteToStart2", function () { at(2, 6); Editor.LineDeleteToStart(); }],
	["insText2", function () { at(2, 3); Editor.InsText("X\r\nY"); }],
	["insTextHead", function () { at(2, 1); Editor.InsText("X\r\nY\r\n"); }],
	["insTextEnd1", function () { atEnd(1); Editor.InsText("\r\nN"); }],
	["insTextSame", function () { at(2, 1); Editor.InsText(""); }],
	["pasteLine2", function () { Editor.SetClipboard(2, "L\r\n"); at(2, 3); Editor.Paste(); }],
	["paste2", function () { Editor.SetClipboard(0, "P1\r\nP2"); at(5, 1); Editor.Paste(); }],
	["selDelMid", function () { selRange(2, 3, 5, 3); Editor.Delete(); }],
	["selDelLines", function () { selRange(2, 1, 4, 1); Editor.Delete(); }],
	["selDelTail", function () { selRange(8, 1, 10, 5); Editor.Delete(); }],
	["selDelAll", function () { Editor.SelectAll(); Editor.Delete(); }],
	["selReplace", function () { selRange(4, 1, 6, 1); Editor.InsText("R\r\n"); }],
	["selCharLine", function () { selRange(5, 1, 6, 1); Editor.Char(0x5A); }],
	["SortAscAll", function () { Editor.SelectAll(); Editor.SortAsc(); }],
	["SortDesc2to6", function () { selRange(2, 1, 7, 1); Editor.SortDesc(); }],
	["MergeAll", function () { setText("a\r\nb\r\nb\r\nc"); Editor.BookmarkReset(); Editor.MoveCursor(3, 1, 0); Editor.BookmarkSet(); save(); Editor.SelectAll(); Editor.Merge(); }],
	["IndentTab", function () { selRange(2, 1, 6, 1); Editor.IndentTab(); }],
	["UnindentNone", function () { selRange(2, 1, 6, 1); Editor.UnindentTab(); }],
	["ToUpperAll", function () { Editor.SelectAll(); Editor.ToUpper(); }],
	["ToUpperLine5", function () { selRange(5, 1, 5, 11); Editor.ToUpper(); }],
	["RTrimNone", function () { Editor.SelectAll(); Editor.RTrim(); }],
	["TABToSPACE", function () { Editor.SelectAll(); Editor.TABToSPACE(); }],
	["ReplaceAll", function () { Editor.ReplaceAll("TODO", "DONE", KEEP); }],
	["ReplaceAllNone", function () { Editor.ReplaceAll("zzz", "y", KEEP); }],
	["ReplaceAllRegex", function () { Editor.ReplaceAll("^line", "L", 4 | KEEP); }],
	["ReplaceAllSame", function () { Editor.ReplaceAll("TODO", "TODO", KEEP); }],
	["Replace1", function () { Editor.GoFileTop(); Editor.Replace("todo", "XX", KEEP); }],
	["boxDel", function () { at(2, 2); Editor.BeginBoxSelect(); Editor.MoveCursor(5, 4, 2); Editor.Delete(); }],
	["boxIns", function () { at(2, 2); Editor.BeginBoxSelect(); Editor.MoveCursor(5, 2, 2); Editor.InsText("Q"); }],
	["overChar", function () { Editor.ChgmodINS(); try { at(2, 3); Editor.Char(0x5A); } finally { Editor.ChgmodINS(); } }],
	["overSame", function () { Editor.ChgmodINS(); try { at(2, 1); Editor.Char(0x6C); } finally { Editor.ChgmodINS(); } }],
	["charThenBack", function () { at(2, 3); Editor.Char(0x5A); Editor.DeleteBack(); }],
	["twoLines", function () { at(5, 2); Editor.Char(0x5A); at(9, 2); Editor.Char(0x5A); }]
];

section("edit", function () {
	for (var o = 0; o < OPS.length; o++) {
		var name = OPS[o][0];
		progress("op " + name);
		try { prep(BM); } catch (ex) { put(name, "error(prep)=" + ex.message); continue; }
		tryPut(name, function () { OPS[o][1](); return state(); });
		tryPut(name + ".seq", seqs);
		tryPut(name + ".undo", function () { Editor.Undo(); return state(); });
		tryPut(name + ".redo", function () { Editor.Redo(); return state(); });
		tryPut(name + ".save", function () { save(); return state(); });
		tryPut(name + ".saveUndo", function () { Editor.Undo(); return state(); });
	}
});

// 保存・取り消しの組み合わせ
section("save", function () {
	prep(BM);
	tryPut("save.twice", function () {
		at(2, 3); Editor.Char(0x5A); save(); at(5, 3); Editor.Char(0x5A);
		return state();
	});
	tryPut("save.twice.undo", function () { Editor.Undo(); return state(); });
	tryPut("save.twice.undo2", function () { Editor.Undo(); return state(); });
	tryPut("save.twice.redo2", function () { Editor.Redo(); Editor.Redo(); return state(); });
	prep(BM);
	tryPut("undo.toSaved", function () { at(2, 3); Editor.Char(0x5A); Editor.Char(0x5A); Editor.Undo(); Editor.Undo(); return state(); });
	tryPut("undo.toSaved.edit", function () { at(7, 1); Editor.Char(0x5A); return state(); });
	tryPut("undo.toSaved.seq", seqs);
	// 保存しないで（無題でなくなったあと）まとめて入れた文書：全部の行が変更行
	setText(BASE);
	tryPut("unsaved", function () { return state(); });
	tryPut("unsaved.seq", seqs);
});

// ブックマーク・変更行への移動：ブックマークは 2・5・9、変更行は 3・6・7（保存のあと変えた）
section("move", function () {
	prep(BM);
	at(3, 1); Editor.Char(0x5A);
	at(6, 1); Editor.Char(0x5A);
	at(7, 1); Editor.Char(0x5A);
	put("move.marks", marks());
	var CMDS = ["BookmarkNext", "BookmarkPrev", "GoModifyLineNext", "GoModifyLinePrev", "GoModifyLineNext_Sel", "GoModifyLinePrev_Sel"];
	var STARTS = [[1, 1], [2, 1], [2, 3], [3, 1], [5, 4], [6, 1], [7, 3], [8, 1], [9, 1], [10, 1], [10, 5]];
	for (var c = 0; c < CMDS.length; c++) {
		for (var s = 0; s < STARTS.length; s++) {
			var name = CMDS[c] + "@" + STARTS[s][0] + ":" + STARTS[s][1];
			tryPut(name, function () {
				at(STARTS[s][0], STARTS[s][1]);
				call(CMDS[c]);
				return caret() + " " + sel();
			});
		}
		// 選択があるとき（3 行目の途中から 4 行目まで選んでから）
		tryPut(CMDS[c] + "@sel", function () {
			selRange(3, 1, 4, 3);
			call(CMDS[c]);
			return caret() + " " + sel();
		});
		// 2 回続けて
		tryPut(CMDS[c] + "@twice", function () {
			at(4, 1);
			call(CMDS[c]);
			call(CMDS[c]);
			return caret() + " " + sel();
		});
	}
	// 印がないとき
	prep([]);
	for (var c2 = 0; c2 < CMDS.length; c2++) {
		tryPut(CMDS[c2] + "@none", function () { at(4, 3); call(CMDS[c2]); return caret() + " " + sel(); });
	}
	// 折り返した長い行（1 行目、300 字）：2 行目のレイアウト行から
	var LONG = "";
	for (var i = 0; i < 30; i++) LONG += "abcdefghi ";
	prep([1, 3], LONG + "\r\nx\r\ny\r\nz");
	at(4, 1); Editor.Char(0x5A);
	tryPut("wrap.lines", function () { return Editor.GetLineCount(0) + "/" + Editor.GetLineCount(1); });
	tryPut("wrap.BookmarkPrev", function () { at(3, 1); Editor.BookmarkPrev(); return caret(); });
	tryPut("wrap.BookmarkNext", function () { at(1, 1); Editor.MoveCursorLayout(2, 3, 0); Editor.BookmarkNext(); return caret(); });
	tryPut("wrap.BookmarkPrevFrom2", function () { at(1, 1); Editor.MoveCursorLayout(2, 3, 0); Editor.BookmarkPrev(); return caret(); });
	tryPut("wrap.GoModifyLinePrev", function () { Editor.GoFileEnd(); Editor.GoModifyLinePrev(); return caret(); });
	tryPut("wrap.BookmarkSet", function () {
		Editor.BookmarkReset();
		at(1, 1); Editor.MoveCursorLayout(2, 3, 0); Editor.BookmarkSet();
		return marks();
	});
});

// BookmarkPattern・BookmarkSet の細かいところ
section("pattern", function () {
	var P = [
		["TODO", 0], ["TODO", 2], ["todo", 2], ["todo", 1], ["TOD", 1], ["^$", 4], ["^line[0-9]$", 4], ["o", 0], ["\\t", 4],
		["あい", 0], ["a$", 4], ["^", 4], ["", 0], ["TODO|todo", 4], ["TODO|todo", 0]
	];
	for (var i = 0; i < P.length; i++) {
		tryPut("BookmarkPattern(" + esc(P[i][0]) + "," + P[i][1] + ")", function () {
			prep([]);
			at(4, 3);
			Editor.BookmarkPattern(P[i][0], P[i][1] | KEEP);
			return marks() + " @" + caret();
		});
	}
	// すでに付いている行に：付けたまま？外す？
	tryPut("BookmarkPattern.onMarked", function () { prep([2, 3]); Editor.BookmarkPattern("TODO", KEEP); return marks(); });
	tryPut("BookmarkPattern.twice", function () { prep([]); Editor.BookmarkPattern("TODO", KEEP); Editor.BookmarkPattern("TODO", KEEP); return marks(); });
	tryPut("BookmarkPattern.undo", function () { prep([]); at(2, 3); Editor.Char(0x5A); Editor.BookmarkPattern("TODO", KEEP); Editor.Undo(); return marks() + " " + docText(); });
	// BookmarkSet：複数行の選択・空行・最後の行・付けたり外したり
	tryPut("BookmarkSet.sel", function () { prep([]); selRange(2, 3, 4, 2); Editor.BookmarkSet(); return marks() + " @" + caret() + " " + sel(); });
	tryPut("BookmarkSet.selUp", function () { prep([]); selRange(6, 2, 4, 2); Editor.BookmarkSet(); return marks() + " @" + caret() + " " + sel(); });
	tryPut("BookmarkSet.toggle", function () { prep([]); at(3, 1); Editor.BookmarkSet(); Editor.BookmarkSet(); return marks(); });
	tryPut("BookmarkSet.eofLine", function () { prep([], "a\r\nb\r\n"); Editor.GoFileEnd(); Editor.BookmarkSet(); return marks() + " @" + caret() + " lines=" + Editor.GetLineCount(0); });
	tryPut("BookmarkSet.empty", function () { prep([], ""); Editor.BookmarkSet(); return marks() + " @" + caret(); });
	tryPut("BookmarkSet.undo", function () { prep([]); at(2, 3); Editor.Char(0x5A); Editor.BookmarkSet(); Editor.Undo(); return marks() + " " + docText(); });
	tryPut("BookmarkReset.undo", function () { prep(BM); at(2, 3); Editor.Char(0x5A); Editor.BookmarkReset(); Editor.Undo(); return marks(); });
	tryPut("BookmarkSet.notModified", function () { prep([]); at(4, 1); Editor.BookmarkSet(); return marks(); });
});

// GetLineAttribute の引数：0 行目（キャレットの行）・範囲の外・種類 3（DIFF）・4（関数リスト）・範囲の外の種類
section("attr", function () {
	prep(BM);
	at(5, 2); Editor.Char(0x5A);
	var A = [[0, 0], [0, 2], [5, 1], [10, 2], [11, 2], [12, 2], [-1, 2], [2, 3], [2, 4], [2, 5], [2, -1]];
	for (var i = 0; i < A.length; i++) {
		tryPut("GetLineAttribute(" + A[i][0] + "," + A[i][1] + ")", function () { return String(Editor.GetLineAttribute(A[i][0], A[i][1])); });
	}
	prep(BM, "a\r\nb\r\n");
	tryPut("GetLineAttribute.eofLine", function () { return attr(3, 2) + "/" + attr(3, 0) + " lines=" + Editor.GetLineCount(0); });
});

// 再読み込み・閉じて開き直したとき（原版は「ブックマークの復元」m_bRestoreBookmarks＝既定で入：閉じるとき履歴に覚えて、開くとき戻す）
section("reopen", function () {
	prep(BM);
	tryPut("FileReopen", function () { Editor.FileReopen(); return state(); });
	prep([3, 7]);
	tryPut("FileClose", function () { Editor.FileClose(); return marks() + " lines=" + Editor.GetLineCount(0); });
	tryPut("FileOpen", function () { Editor.FileOpen(FILE); return state(); });
	tryPut("FileOpen.edit", function () { at(3, 1); Editor.Char(0x5A); return marks(); });
	Editor.Undo();
	tryPut("FileOpen.undo", function () { return state(); });
});

finish();
