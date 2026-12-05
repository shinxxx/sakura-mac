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

// ----- 削除・行の編集 -----
section("削除・行の編集", function () {
	var EDIT = ["Delete", "DeleteBack", "WordDeleteToStart", "WordDeleteToEnd", "WordCut", "WordDelete",
		"LineCutToStart", "LineCutToEnd", "LineDeleteToStart", "LineDeleteToEnd", "CutLine", "DeleteLine", "DuplicateLine",
		"IndentTab", "UnindentTab", "IndentSpace", "UnindentSpace", "LTrim", "RTrim", "SortAsc", "SortDesc", "Merge"];
	for (var i = 0; i < EDIT.length; i++) run(EDIT[i], EDIT[i]);
});

// ----- クリップボード -----
section("クリップボード", function () {
	var CB = ["Cut", "Copy", "CopyAddCRLF", "CopyCRLF", "CopyLines", "CopyLinesAsPassage", "CopyLinesWithLineNumber", "CopyTag"];
	for (var i = 0; i < CB.length; i++) run(CB[i], CB[i]);
	run("Paste(0)", "Paste", [0]);
	run("PasteBox(0)", "PasteBox", [0]);
	// 矩形のクリップボード（SetClipboard の 1）を貼る
	for (var s = 0; s < 3; s++) {
		reset();
		Editor.SetClipboard(1, "B1\r\nB2");
		Editor.MoveCursor(3 + s, 3, 0);
		try {
			Editor.Paste(0);
			put("Paste.boxclip@" + (3 + s), docText() + " @" + caret() + " " + sel());
		} catch (e) {
			put("Paste.boxclip@" + (3 + s), "error=" + e.message);
		}
	}
	// 行のクリップボード（SetClipboard の 2：行選択のコピー）を行の途中に貼る
	reset();
	Editor.SetClipboard(2, "LINE\r\n");
	Editor.MoveCursor(3, 3, 0);
	try { Editor.Paste(0); put("Paste.lineclip", docText() + " @" + caret()); } catch (e) { put("Paste.lineclip", "error=" + e.message); }
	reset();
	Editor.SetMsgQuoteStr("# ");
	Editor.MoveCursor(4, 1, 0); Editor.MoveCursor(6, 1, 1);
	Editor.CopyLinesAsPassage();
	put("SetMsgQuoteStr.CopyLinesAsPassage", clip());
	Editor.SetMsgQuoteStr("> ");
	reset();
	Editor.ClipboardEmpty();
	put("ClipboardEmpty", "[" + clip() + "]");
	run("InsBoxText", "InsBoxText", ["XY\r\nZ"]);
	run("InsText", "InsText", ["ins\r\nx"]);
	run("AddTail", "AddTail", ["tail\r\nT2"]);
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

// ----- 変換 -----
section("変換", function () {
	var CV = ["ToLower", "ToUpper", "ToHankaku", "ToHankata", "ToZenEi", "ToHanEi", "ToZenKata", "ToZenHira",
		"HanKataToZenKata", "HanKataToZenHira", "TABToSPACE", "SPACEToTAB",
		"AutoToSJIS", "JIStoSJIS", "EUCtoSJIS", "CodeCnvUNICODEtoSJIS", "CodeCnvUNICODEBEtoSJIS", "UTF8toSJIS", "UTF7toSJIS",
		"SJIStoJIS", "SJIStoEUC", "SJIStoUTF8", "SJIStoUTF7"];
	for (var i = 0; i < CV.length; i++) run(CV[i], CV[i], [], ["sel", "box", "line", "mid"]);
	// 全部選択して変換（全角・半角カナを含む行全体）
	var ALL = ["ToHankaku", "ToZenEi", "ToZenKata", "ToZenHira", "ToHanEi", "HanKataToZenKata", "SPACEToTAB", "TABToSPACE"];
	for (var j = 0; j < ALL.length; j++) {
		reset();
		Editor.SelectAll();
		try { call(ALL[j]); put(ALL[j] + "@all", docText() + " " + sel()); } catch (e) { put(ALL[j] + "@all", "error=" + e.message); }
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

// ----- 検索・置換（オプションの組み合わせ） -----
section("検索", function () {
	var SN = [["alpha", 0], ["ALPHA", 0], ["ALPHA", 2], ["alph", 1], ["alpha", 1], ["al.+a", 4], ["^a", 4], ["$", 4], ["\\d+", 4],
		["[ａ-ｚＡ-Ｚ]+", 4], ["(?i)beta", 4], ["\\t", 4], ["　", 0], ["ｶﾀｶﾅ", 0], ["かたかな", 0], ["nomatch", 0], ["nomatch", 8], ["zeta", 0x20]];
	for (var i = 0; i < SN.length; i++) {
		var label = esc(SN[i][0]) + "/" + SN[i][1];
		reset();
		Editor.MoveCursor(4, 3, 0);
		try { Editor.SearchNext(SN[i][0], SN[i][1]); put("SearchNext(" + label + ")", caret() + " " + sel()); } catch (e) { put("SearchNext(" + label + ")", "error=" + e.message); }
		try { Editor.SearchNext(SN[i][0], SN[i][1]); put("SearchNext2(" + label + ")", caret() + " " + sel()); } catch (e) { put("SearchNext2(" + label + ")", "error=" + e.message); }
		reset();
		Editor.MoveCursor(6, 3, 0);
		try { Editor.SearchPrev(SN[i][0], SN[i][1]); put("SearchPrev(" + label + ")", caret() + " " + sel()); } catch (e) { put("SearchPrev(" + label + ")", "error=" + e.message); }
	}
	// 文書の最後から先頭へ回る（0x20）・回らない
	reset(); Editor.GoFileEnd();
	try { Editor.SearchNext("Hello", 0x20); put("SearchNext.wrap", caret() + " " + sel()); } catch (e) { put("SearchNext.wrap", "error=" + e.message); }
	reset(); Editor.GoFileEnd();
	try { Editor.SearchNext("Hello", 0); put("SearchNext.nowrap", caret() + " " + sel()); } catch (e) { put("SearchNext.nowrap", "error=" + e.message); }
	// 検索マーク・検索開始位置
	reset(); Editor.SearchNext("alpha", 0); Editor.SearchClearMark(); put("SearchClearMark", caret() + " " + sel());
	reset(); Editor.MoveCursor(2, 2, 0); Editor.SearchNext("alpha", 0); Editor.SearchStartPos(); put("SearchStartPos", caret() + " " + sel());
});

section("置換", function () {
	var RP = [["alpha", "AL", 0], ["ALPHA", "AL", 2], ["alph", "AL", 1], ["a(l)(p)", "$2$1", 4], ["a(l)(p)", "\\2\\1", 4],
		["(\\w+) (\\d+)", "$2 $1", 4], ["^", ">", 4], ["$", "<", 4], ["\\t", "    ", 4], ["　", "_", 0], ["l", "L", 0x100], ["l", "L", 0x200],
		["a", "b", 0x80], ["a", "b", 0x400], ["x", "CLIPPED", 0x40], ["\\n", "", 4], ["\\r\\n", "|", 4], ["e", "E", 0x20]];
	for (var i = 0; i < RP.length; i++) {
		var label = esc(RP[i][0]) + "/" + esc(RP[i][1]) + "/" + RP[i][2];
		reset();
		Editor.MoveCursor(4, 1, 0);
		if (RP[i][2] & 0x80) Editor.MoveCursor(6, 3, 1);
		try { Editor.Replace(RP[i][0], RP[i][1], RP[i][2]); put("Replace(" + label + ")", docText() + " @" + caret() + " " + sel()); } catch (e) { put("Replace(" + label + ")", "error=" + e.message); }
		reset();
		Editor.MoveCursor(4, 1, 0);
		if (RP[i][2] & 0x80) Editor.MoveCursor(6, 3, 1);
		try {
			Editor.ReplaceAll(RP[i][0], RP[i][1], RP[i][2]);
			put("ReplaceAll(" + label + ")", docText() + " @" + caret() + " " + sel());
			Editor.Undo();
			put("ReplaceAll(" + label + ").undo", (docText() == ORIGINAL ? "same" : docText()) + " @" + caret());
		} catch (e) { put("ReplaceAll(" + label + ")", "error=" + e.message); }
	}
	// 矩形選択の中だけ置換
	reset();
	Editor.MoveCursor(4, 1, 0); Editor.Down_BoxSel(); Editor.Down_BoxSel(); Editor.Right_BoxSel(); Editor.Right_BoxSel();
	try { Editor.ReplaceAll("a", "#", 0x80); put("ReplaceAll.box", docText() + " @" + caret() + " " + sel()); } catch (e) { put("ReplaceAll.box", "error=" + e.message); }
});

// ----- 移動・ジャンプ（小さい文書で） -----
section("移動", function () {
	var MV = ["Up", "Down", "Left", "Right", "Up2", "Down2", "WordLeft", "WordRight", "GoFileTop", "GoFileEnd",
		"GoNextParagraph", "GoPrevParagraph", "Up_Sel", "Down_Sel", "Left_Sel", "Right_Sel", "WordLeft_Sel", "WordRight_Sel",
		"GoFileTop_Sel", "GoFileEnd_Sel", "GoNextParagraph_Sel", "GoPrevParagraph_Sel", "CancelMode", "BeginSelect", "BeginBoxSelect"];
	for (var i = 0; i < MV.length; i++) run(MV[i], MV[i], [], ["mid", "eol", "eof", "sel", "box"]);
	var MA = [["GoLineTop", 0], ["GoLineEnd", 0], ["1PageUp", 0], ["1PageDown", 0], ["1PageUp_Sel", 0], ["1PageDown_Sel", 0],
		["GoLineTop_Sel", 0], ["GoLineEnd_Sel", 0], ["HalfPageUp", 0], ["HalfPageDown", 0]];
	for (var j = 0; j < MA.length; j++) run(MA[j][0] + "(" + MA[j][1] + ")", MA[j][0], [MA[j][1]], ["mid", "eol", "sel"]);
	run("1PageUp_BoxSel", "1PageUp_BoxSel", [0, 0], ["mid", "box"]);
	run("1PageDown_BoxSel", "1PageDown_BoxSel", [0, 0], ["mid", "box"]);
	var JP = [[7, 0], [0, 0], [99, 0], [-1, 0], [3, 1]];
	for (var k = 0; k < JP.length; k++) {
		reset();
		try { Editor.Jump(JP[k][0], JP[k][1]); put("Jump(" + JP[k][0] + "," + JP[k][1] + ")", caret() + " " + sel()); } catch (e) { put("Jump(" + JP[k][0] + "," + JP[k][1] + ")", "error=" + e.message); }
	}
});

// ----- モード -----
section("モード", function () {
	// 折り返し方法（0 折り返さない・1 指定桁・2 右端）とレイアウト行数
	for (var m = 0; m <= 2; m++) {
		reset();
		try { Editor.TextWrapMethod(m); put("TextWrapMethod(" + m + ")", Editor.GetLineCount(1) + " lines"); } catch (e) { put("TextWrapMethod(" + m + ")", "error=" + e.message); }
	}
	Editor.TextWrapMethod(1);
	Editor.ChangeWrapColm(40);
	// 入力改行コード
	var EOLS = [1, 2, 3, 0];
	for (var e = 0; e < EOLS.length; e++) {
		reset();
		Editor.ChgmodEOL(EOLS[e]);
		Editor.MoveCursor(4, 3, 0);
		Editor.Char(13);
		put("ChgmodEOL(" + EOLS[e] + ").enter", esc(Editor.GetLineStr(4)) + " code=" + Editor.GetLineCode());
	}
	Editor.ChgmodEOL(1);
	// タイプの変更と拡張子の判定
	var TY = [0, 1, 2, 3, 99];
	for (var t = 0; t < TY.length; t++) {
		try {
			Editor.ChangeType(TY[t]);
			put("ChangeType(" + TY[t] + ")", "txt=" + Editor.IsCurTypeExt("txt") + " cpp=" + Editor.IsCurTypeExt("cpp") + " html=" + Editor.IsCurTypeExt("html") + " tab=" + Editor.ChangeTabWidth(0));
		} catch (e2) { put("ChangeType(" + TY[t] + ")", "error=" + e2.message); }
	}
	Editor.ChangeType(0);
	Editor.ChangeTabWidth(4);
	// 入力補完の文字列設定以外：SPACE の挿入
	try { put("ChangeInsertSpace(-1)", Editor.ChangeInsertSpace(-1)); put("ChangeInsertSpace(1)", Editor.ChangeInsertSpace(1)); put("ChangeInsertSpace(0)", Editor.ChangeInsertSpace(0)); } catch (e3) { put("ChangeInsertSpace", "error=" + e3.message); }
	reset(); Editor.ChangeInsertSpace(1); Editor.MoveCursor(4, 1, 0); Editor.Char(9); put("InsertSpace.TAB", esc(Editor.GetLineStr(4))); Editor.ChangeInsertSpace(0);
	reset(); Editor.MoveCursor(4, 1, 0); Editor.MoveCursor(6, 1, 1); Editor.Char(9); put("TAB.withSelection", docText() + " " + sel());
	reset(); Editor.MoveCursor(4, 1, 0); Editor.MoveCursor(6, 1, 1); Editor.Char(32); put("SPACE.withSelection", docText() + " " + sel());
});

// ----- 日付・時刻（形） -----
section("日付・時刻", function () {
	reset(); Editor.MoveCursor(4, 1, 0); Editor.InsertDate(); put("InsertDate", digits(esc(Editor.GetLineStr(4))));
	reset(); Editor.MoveCursor(4, 1, 0); Editor.InsertTime(); put("InsertTime", digits(esc(Editor.GetLineStr(4))));
});

// ----- 取り消し・やり直しの連続 -----
section("取り消し", function () {
	reset();
	Editor.MoveCursor(4, 1, 0);
	Editor.InsText("a"); Editor.InsText("b"); Editor.Char(65); Editor.Char(66); Editor.Char(13); Editor.DeleteBack(); Editor.Delete();
	var log = [];
	for (var u = 0; u < 9; u++) { if (!Editor.IsPossibleUndo()) break; Editor.Undo(); log.push(esc(Editor.GetLineStr(4)) + "@" + caret()); }
	put("Undo.sequence", log.join(" | "));
	log = [];
	for (var r = 0; r < 9; r++) { if (!Editor.IsPossibleRedo()) break; Editor.Redo(); log.push(esc(Editor.GetLineStr(4)) + "@" + caret()); }
	put("Redo.sequence", log.join(" | "));
});

reset();
Editor.SetDrawSwitch(1);
Editor.SelectAll();
Editor.Delete();
Editor.InsText(R.join("\r\n"));
