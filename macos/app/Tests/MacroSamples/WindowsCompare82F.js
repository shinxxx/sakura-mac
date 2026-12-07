// 第 82 步：フリーカーソル（bIsFreeCursorMode）。macos/tools/compare82/make82.py が WindowsCompare82N.js から作った（手で直さない）
// SAKURA-INI: Common	bIsFreeCursorMode	1
// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 82 步（第 8 次全面对照）：矩形選択の編集。TAB・全角・半角カナの途中で切る矩形、行末より右だけの矩形、一部が行末より右の矩形、幅 0 の矩形、
// 最後の行を含む矩形、逆向き（右下から左上）の矩形で、コピー・切り取り・削除・入力・貼り付け・変換・インデント・空白の削除・並べ替え・連結・
// 上書き・移動と、その取り消し・やり直し。キーボードの矩形選択（*_BoxSel）の伸ばし方も。
// WindowsCompare82N（既定の設定）と WindowsCompare82F（フリーカーソル）は同じ中身（82F は macos/tools/compare82/make82.py が 82N から作る。手で直さない）。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare82）が実行して compare82-mac/macros/ に書く。
// Windows：CI の compare82-windows が windows-macro.ps1 で実行して compare82-windows/macros/ に書く。比べるのは compare82/compare82.py。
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
// 1:TAB の途中で切れる 2:全角 3:短い 4:空行 5:TAB と空白（行末の空白も） 6:半角だけ 7:半角カナと全角 8:最後の行（改行なし）
var BASE = "abc\tdef\r\nあいうえお\r\n12\r\n\r\n\tTAB  x \r\nABCDEFGHIJ\r\nｱｲｳ全角z\r\nlast";
// レイアウトの (行, 桁) にキャレットを置く（行末より右でも：矩形選択を始めてから MoveCursorLayout オプション 0 で選択を解き、そこに残す）
function goLayout(line, col) {
	Editor.CancelMode();
	Editor.MoveCursor(line, 1, 0);
	Editor.BeginBoxSelect();
	Editor.MoveCursorLayout(line, 1 + (col - 1) * U, 0);
}
// 矩形 (行, 桁) から (行, 桁) まで（桁はレイアウトの半角の桁、1 から）
function box(b) {
	goLayout(b[1], b[2]);
	Editor.BeginBoxSelect();
	Editor.MoveCursorLayout(b[3], 1 + (b[4] - 1) * U, 2);	// 2：矩形選択
}
// [名前, 行, 桁, 行, 桁]
var BOXES = [
	["inside", 1, 2, 3, 3],
	["tabMid", 1, 4, 6, 6],
	["fullMid", 2, 2, 7, 5],
	["beyond", 3, 5, 4, 9],
	["partBeyond", 1, 6, 3, 10],
	["zero", 1, 3, 4, 3],
	["toLast", 5, 3, 8, 6],
	["reverse", 6, 8, 2, 3],
	["wide", 1, 1, 8, 20],
	["oneLine", 6, 3, 6, 6],
	["emptyTop", 4, 1, 6, 4]
];
// [名前, 操作]。操作のあとの文書・キャレット・選択・クリップボードを書く
var OPS = [
	["Copy", "Copy"], ["CopyAddCRLF", "CopyAddCRLF"], ["CopyCRLF", "CopyCRLF"], ["CopyLines", "CopyLines"],
	["Cut", "Cut"], ["Delete", "Delete"], ["DeleteBack", "DeleteBack"],
	["charZ", function () { Editor.Char(0x5A); }],
	["charZZ", function () { Editor.Char(0x5A); Editor.Char(0x5A); }],
	["charA", function () { Editor.Char(0x3042); }],
	["charTab", function () { Editor.Char(9); }],
	["charCR", function () { Editor.Char(13); }],
	["charSp", function () { Editor.Char(0x20); }],
	["insText", function () { Editor.InsText("Q"); }],
	["insText2", function () { Editor.InsText("Q1\r\nQ2"); }],
	["paste", function () { Editor.SetClipboard(0, "C"); Editor.Paste(); }],
	["paste2", function () { Editor.SetClipboard(0, "C1\r\nC2"); Editor.Paste(); }],
	["pasteBox", function () { Editor.SetClipboard(1, "B1\r\nB2"); Editor.Paste(); }],
	["pasteBoxCmd", function () { Editor.SetClipboard(0, "P1\r\nP2"); Editor.PasteBox(); }],
	["pasteLine", function () { Editor.SetClipboard(2, "L\r\n"); Editor.Paste(); }],
	["insBoxText", function () { Editor.InsBoxText("B1\r\nB2\r\nB3"); }],
	["ToUpper", "ToUpper"], ["ToLower", "ToLower"], ["ToZenEi", "ToZenEi"], ["ToHanEi", "ToHanEi"],
	["ToZenKata", "ToZenKata"], ["ToHankaku", "ToHankaku"], ["TABToSPACE", "TABToSPACE"], ["SPACEToTAB", "SPACEToTAB"],
	["IndentTab", "IndentTab"], ["IndentSpace", "IndentSpace"], ["UnindentTab", "UnindentTab"], ["UnindentSpace", "UnindentSpace"],
	["LTrim", "LTrim"], ["RTrim", "RTrim"], ["SortAsc", "SortAsc"], ["SortDesc", "SortDesc"], ["Merge", "Merge"],
	["over.charZ", function () { Editor.ChgmodINS(); try { Editor.Char(0x5A); } finally { Editor.ChgmodINS(); } }],
	["over.charA", function () { Editor.ChgmodINS(); try { Editor.Char(0x3042); } finally { Editor.ChgmodINS(); } }],
	["over.insText", function () { Editor.ChgmodINS(); try { Editor.InsText("IJ"); } finally { Editor.ChgmodINS(); } }],
	["over.paste", function () { Editor.SetClipboard(0, "C"); Editor.ChgmodINS(); try { Editor.Paste(); } finally { Editor.ChgmodINS(); } }],
	["over.Delete", function () { Editor.ChgmodINS(); try { Editor.Delete(); } finally { Editor.ChgmodINS(); } }]
];
// 選択を解く移動（キャレットの行き先）
var MOVES = ["CancelMode", "Left", "Right", "Up", "Down", "GoLineTop", "GoLineEnd", "WordLeft", "WordRight",
	"Left_Sel", "Right_Sel", "Up_Sel", "Down_Sel", "BeginBoxSelect"];

// キャレットの横位置（$x は行末より右を表さない）：そこに「|」を入れて、その行を見る（入れたら取り消す）
function probe() {
	Editor.CancelMode();
	var y = Number(Editor.ExpandParameter("$y"));
	Editor.InsText("|");
	var t = lineText(y);
	Editor.Undo();
	return t;
}
function state() {
	return docText() + " @" + caret() + " " + sel();
}
// 命令の取り消しとやり直し。命令が取り消しの 1 歩を作らなかったら、取り消したのは準備（setText の InsText）なので戻して「none」
function undoRedo() {
	Editor.Undo();
	if (docText() == "") {
		Editor.Redo();
		return "none";
	}
	var u = state();
	Editor.Redo();
	return u + " redo=" + state();
}

section("range", function () {
	for (var b = 0; b < BOXES.length; b++) {
		setText(BASE);
		try { box(BOXES[b]); } catch (ex) { put(BOXES[b][0], "error(start)=" + ex.message); continue; }
		tryPut(BOXES[b][0], function () { return sel() + " @" + caret() + " text=" + esc(Editor.GetSelectedString(0)); });
	}
});

section("edit", function () {
	for (var b = 0; b < BOXES.length; b++) {
		for (var o = 0; o < OPS.length; o++) {
			var name = OPS[o][0] + "@" + BOXES[b][0];
			setText(BASE);
			Editor.SetClipboard(0, "(empty)");
			try { box(BOXES[b]); } catch (ex) { put(name, "error(start)=" + ex.message); continue; }
			tryPut(name, function () {
				if (typeof OPS[o][1] == "string") call(OPS[o][1]); else OPS[o][1]();
				return state() + " clip=" + esc(Editor.GetClipboard(0));
			});
			tryPut(name + ".probe", probe);
			tryPut(name + ".undo", undoRedo);
		}
	}
});

section("move", function () {
	for (var b = 0; b < BOXES.length; b++) {
		for (var m = 0; m < MOVES.length; m++) {
			var name = MOVES[m] + "@" + BOXES[b][0];
			setText(BASE);
			try { box(BOXES[b]); } catch (ex) { put(name, "error(start)=" + ex.message); continue; }
			tryPut(name, function () {
				call(MOVES[m]);
				var s = Editor.IsTextSelected() ? " text=" + esc(Editor.GetSelectedString(0)) : "";
				return "@" + caret() + " " + sel() + s;
			});
			tryPut(name + ".probe", probe);
		}
	}
});

// キーボードで矩形選択を伸ばす（*_BoxSel）：始めの位置 × 動かし方
var KSTART = [["half", 1, 2], ["tabMid", 1, 4], ["full", 2, 3], ["fullMid", 2, 4], ["eol", 3, 3], ["beyond", 3, 6], ["empty", 4, 1], ["lastEnd", 8, 5]];
var KSEQ = [
	["Down2", ["Down_BoxSel", "Down_BoxSel"]],
	["Up2", ["Up_BoxSel", "Up_BoxSel"]],
	["Right3", ["Right_BoxSel", "Right_BoxSel", "Right_BoxSel"]],
	["Left2", ["Left_BoxSel", "Left_BoxSel"]],
	["DownRight", ["Down_BoxSel", "Right_BoxSel", "Right_BoxSel"]],
	["DownLeft", ["Down_BoxSel", "Down_BoxSel", "Left_BoxSel"]],
	["UpRight", ["Up_BoxSel", "Right_BoxSel"]],
	["LineEnd", ["Down_BoxSel", "GoLineEnd_BoxSel"]],
	["LineTop", ["Down_BoxSel", "GoLineTop_BoxSel"]],
	["WordRight", ["Down_BoxSel", "WordRight_BoxSel"]],
	["WordLeft", ["Down_BoxSel", "WordLeft_BoxSel"]],
	["FileEnd", ["GoFileEnd_BoxSel"]],
	["FileTop", ["GoFileTop_BoxSel"]]
];
section("kbd", function () {
	for (var s = 0; s < KSTART.length; s++) {
		for (var q = 0; q < KSEQ.length; q++) {
			var name = "kbd." + KSEQ[q][0] + "@" + KSTART[s][0];
			setText(BASE);
			try { goLayout(KSTART[s][1], KSTART[s][2]); } catch (ex) { put(name, "error(start)=" + ex.message); continue; }
			tryPut(name, function () {
				for (var i = 0; i < KSEQ[q][1].length; i++) call(KSEQ[q][1][i]);
				var t = Editor.IsTextSelected() ? " text=" + esc(Editor.GetSelectedString(0)) : "";
				return "@" + caret() + " " + sel() + t;
			});
			tryPut(name + ".delete", function () { Editor.Delete(); return state(); });
		}
	}
});
finish();
