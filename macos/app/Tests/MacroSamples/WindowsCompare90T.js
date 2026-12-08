// 第 90 步：TSV モード。macos/tools/compare90/make90.py が WindowsCompare90N.js から作った（手で直さない）
// SAKURA-INI: Types(1)	nInts	1,120,0,4,-1,-1,0,1,1,0,0,1
// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 90 步（第 12 次全面对照）：TSV モード・CSV モード（タイプ別設定の「TSVモード」）のレイアウト。
// TAB（CSV ではカンマも）の幅が列の一番長い欄に合わせて決まる。各行のレイアウトの幅（GetStrLayoutLength）、
// 1 字ずつ右・行末・上下・単語の移動のレイアウトの桁、MoveCursorLayout で TAB の途中へ、編集して欄が長く・短くなったとき
// （原版は編集しても TAB 位置を計算し直さない：レイアウトを変える操作のときだけ）、矩形選択、TAB→空白、インデント、折り返し。
// WindowsCompare90N.js（TSV モードなし）が元。90T（TSV）・90C（CSV）は macos/tools/compare90/make90.py がこれから作る（頭の SAKURA-INI だけ違う）。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare90）が実行して compare90-mac/macros/ に書く。
// Windows：CI の compare90-windows が windows-macro.ps1 で実行して compare90-windows/macros/ に書く。比べるのは compare90/compare90.py。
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
function state() {
	return caret() + " " + sel();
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
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return esc(a.join(""));
}
Editor.ChangeType(2);	// テキスト（Types(1)。90T・90C ではここで TSV・CSV モードになる）
Editor.ChangeTabWidth(4);
Editor.SetDrawSwitch(0);

var U = Editor.GetDefaultCharLength();	// 半角 1 桁のレイアウトの単位
// 1〜3:TAB 区切り（全角を含む） 4:空の欄 5:欄の中にカンマ 6:TAB なし 7:行頭に TAB 3 つ 8〜10:カンマ区切り（半角カナ・全角） 11:最後の行（改行なし）
var LINES = ["id\tname\tvalue", "1\tapple\t100", "22\tバナナ\t2000", "333\t\tempty", "4\tkiwi,fig\t5,6",
	"no tab line", "\t\t\tlast", "a,b,c", "longer,x,yy", "ｱｲｳ,全角,end", "z\tz"];
var BASE = LINES.join("\r\n");

// 原版は TSV の TAB 位置を TSV モードが変わったとき（タイプの変更）とファイルを読んだときにだけ計算する（編集では計算し直さない）。
// それで文書を作るときは TSV モードなしのタイプ（基本）で入れてからテキストのタイプに戻す
function tsvText(text) {
	Editor.ChangeType(1);
	setText(text);
	Editor.ChangeType(2);
}
function at(line, col) {
	Editor.CancelMode();
	Editor.MoveCursor(line, col, 0);
}
// キャレットのレイアウトの位置（行:半角の桁）。BeginSelect の幅 0 の選択の始まりを読んで、選択をやめる
function lpos() {
	Editor.BeginSelect();
	var s = Editor.GetSelectLineFrom() + ":" + ((Editor.GetSelectColmFrom() - 1) / U + 1);
	Editor.CancelMode();
	return s;
}
// 各行のレイアウトの幅（半角の桁）
function widths() {
	var a = [];
	var n = Editor.GetLineCount(0);
	for (var i = 1; i <= n; i++) {
		var s = String(Editor.GetLineStr(i)).replace(/[\r\n]+$/, "");
		a.push(Editor.GetStrLayoutLength(s) / U);
	}
	return a.join(",");
}
// line 行の頭から cmd を繰り返して、そのたびのキャレット（論理）とレイアウトの位置。行が変わったら止める
function walk(line, cmd, max) {
	at(line, 1);
	var a = [];
	for (var i = 0; i < max; i++) {
		var before = caret();
		Editor[cmd]();
		var now = caret();
		if (now == before) break;
		a.push(now + "=" + lpos());
		if (Number(Editor.ExpandParameter("$y")) != line) break;
	}
	return a.join(" ");
}

// 0. ファイルを読んだとき：保存して開き直す（原版 CLoadAgent は読んだあと TAB 位置を計算する）。編集したあと上書き保存して開き直す
section("load", function () {
	setText(BASE);
	tryPut("load.before", widths);
	Editor.FileSaveAs(OUT + SEP + "tsv90.txt", 4, 1);	// UTF-8、CRLF
	Editor.FileReopen(4);
	tryPut("load", function () { return Editor.GetLineCount(0) + " " + widths(); });
	tryPut("load.right3", function () { return walk(3, "Right", 20); });
	tryPut("load.edit", function () { at(2, 7); Editor.InsText("YYYYYY"); return widths(); });
	tryPut("load.save", function () { Editor.FileSave(); return widths(); });
	tryPut("load.reopen", function () { Editor.FileReopen(4); return widths(); });
	Editor.FileClose();
	Editor.ChangeType(2);
	Editor.ChangeTabWidth(4);
});

// 1. 各行の幅（TSV 対応の GetStrLayoutLength・TSV を見ない GetStrWidth）
section("width", function () {
	tsvText(BASE);
	tryPut("layout", widths);
	tryPut("strWidth", function () {
		var a = [];
		for (var i = 0; i < LINES.length; i++) a.push(Editor.GetStrWidth(LINES[i]));
		return a.join(",");
	});
	tryPut("layoutAt5", function () { return Editor.GetStrLayoutLength("a\tb,c", 5) / U; });
});

// 2. 1 字ずつ右・左、行末、単語の移動
section("walk", function () {
	tsvText(BASE);
	for (var i = 1; i <= LINES.length; i++) {
		tryPut("right." + i, function () { return walk(i, "Right", 40); });
		tryPut("end." + i, function () { at(i, 1); Editor.GoLineEnd(); return caret() + "=" + lpos(); });
		tryPut("word." + i, function () { return walk(i, "WordRight", 20); });
	}
	tryPut("left.3", function () {
		at(3, 1); Editor.GoLineEnd();
		var a = [];
		for (var k = 0; k < 15; k++) { Editor.Left(); a.push(caret() + "=" + lpos()); if (Number(Editor.ExpandParameter("$x")) == 1) break; }
		return a.join(" ");
	});
});

// 3. 上下の移動（覚えている桁）と、MoveCursorLayout で TAB の途中へ
section("updown", function () {
	tsvText(BASE);
	var COLS = [2, 4, 6, 9, 12, 15, 20];
	for (var c = 0; c < COLS.length; c++) {
		tryPut("mcl@" + COLS[c], function () {
			Editor.CancelMode();
			Editor.MoveCursorLayout(1, 1 + (COLS[c] - 1) * U, 0);
			return caret() + "=" + lpos();
		});
		tryPut("down@" + COLS[c], function () {
			Editor.CancelMode();
			Editor.MoveCursorLayout(1, 1 + (COLS[c] - 1) * U, 0);
			var a = [];
			for (var k = 0; k < 11; k++) { Editor.Down(); a.push(caret() + "=" + lpos()); }
			return a.join(" ");
		});
	}
	tryPut("up@lastEnd", function () {
		Editor.GoFileEnd();
		var a = [];
		for (var k = 0; k < 11; k++) { Editor.Up(); a.push(caret() + "=" + lpos()); }
		return a.join(" ");
	});
});

// 4. 編集で欄の長さが変わる：そのままの幅、レイアウトを変える操作（TAB 幅を変えて戻す）の後の幅、取り消しの後
var EDITS = [
	["longer", function () { at(2, 7); Editor.InsText("XXXXXXXXXX"); }],
	["shorter", function () { at(3, 4); Editor.MoveCursor(3, 7, 1); Editor.Delete(); }],
	["newField", function () { at(6, 3); Editor.InsText("\tNEW\tFIELD\tMORE"); }],
	["newLine", function () { Editor.GoFileEnd(); Editor.InsText("\r\nvery long first field\tx"); }],
	["charTab", function () { at(6, 4); Editor.Char(9); }],
	["delTab", function () { at(1, 3); Editor.DeleteBack(); }],
	["comma", function () { at(8, 2); Editor.InsText(",,"); }],
	["replaceAll", function () { Editor.ReplaceAll("a", "AAAA", 0x1000 | 0x800); }]
];
section("edit", function () {
	for (var e = 0; e < EDITS.length; e++) {
		var name = "edit." + EDITS[e][0];
		tsvText(BASE);
		tryPut(name, function () { EDITS[e][1](); return caret() + "=" + lpos() + " " + widths(); });
		tryPut(name + ".right2", function () { return walk(2, "Right", 40); });
		tryPut(name + ".relayout", function () { Editor.ChangeTabWidth(8); Editor.ChangeTabWidth(4); return caret() + "=" + lpos() + " " + widths(); });
		tryPut(name + ".retype", function () { Editor.ChangeType(1); Editor.ChangeType(2); return caret() + "=" + lpos() + " " + widths(); });
		tryPut(name + ".undo", function () { Editor.Undo(); return docText() + " " + caret() + "=" + lpos() + " " + widths(); });
	}
});

// 5. 矩形選択（欄をまたぐ）：選択範囲・選択文字列・削除・入力
section("box", function () {
	var BOXES = [["b1", 1, 3, 4, 10], ["b2", 2, 1, 5, 6], ["b3", 7, 2, 9, 14]];
	for (var b = 0; b < BOXES.length; b++) {
		var B = BOXES[b];
		var name = "box." + B[0];
		tsvText(BASE);
		var make = function () {
			Editor.CancelMode();
			Editor.MoveCursorLayout(B[1], 1 + (B[2] - 1) * U, 0);
			Editor.BeginBoxSelect();
			Editor.MoveCursorLayout(B[3], 1 + (B[4] - 1) * U, 2);
		};
		tryPut(name, function () { make(); return caret() + " " + sel() + " [" + esc(Editor.GetSelectedString(0)) + "]"; });
		tryPut(name + ".delete", function () { Editor.Delete(); var s = docText() + " " + caret() + " " + widths(); Editor.Undo(); return s; });
		tryPut(name + ".char", function () { make(); Editor.Char(0x5A); var s = docText() + " " + caret() + " " + sel(); Editor.CancelMode(); Editor.Undo(); return s; });
		tryPut(name + ".copy", function () { make(); Editor.Copy(); Editor.CancelMode(); return esc(Editor.GetClipboard(0)); });
	}
});

// 6. 変換・インデント・TAB 幅の変更
section("convert", function () {
	var CMDS = [["TABToSPACE", "TABToSPACE"], ["SPACEToTAB", "SPACEToTAB"], ["IndentTab", "IndentTab"], ["UnindentTab", "UnindentTab"]];
	for (var c = 0; c < CMDS.length; c++) {
		tsvText(BASE);
		tryPut("conv." + CMDS[c][0] + ".all", function () { Editor.SelectAll(); Editor[CMDS[c][1]](); return docText() + " " + caret() + " " + sel(); });
		tsvText(BASE);
		tryPut("conv." + CMDS[c][0] + ".lines", function () { at(2, 3); Editor.MoveCursor(4, 2, 1); Editor[CMDS[c][1]](); return docText() + " " + caret() + " " + sel() + " " + widths(); });
	}
	tsvText(BASE);
	tryPut("tab8", function () { var r = Editor.ChangeTabWidth(8); return r + " " + widths() + " " + walk(3, "Right", 20); });
	tryPut("tab2", function () { var r = Editor.ChangeTabWidth(2); return r + " " + widths(); });
	Editor.ChangeTabWidth(4);
});

// 7. 折り返し（指定桁 10）：レイアウトの行の数と各行の頭
section("wrap", function () {
	tsvText(BASE);
	tryPut("wrap10", function () {
		Editor.TextWrapMethod(1);
		Editor.ChangeWrapColumn(10);
		Editor.GoFileTop();
		var a = [lpos()];
		for (var k = 0; k < 40; k++) {
			var before = lpos();
			Editor.Down();
			Editor.GoLineTop(0);
			var now = lpos();
			if (now == before) break;
			a.push(caret() + "=" + now);
		}
		return a.join(" ");
	});
	tryPut("wrap10.widths", widths);
	tryPut("wrap10.right3", function () { return walk(3, "Right", 20); });
	Editor.TextWrapMethod(0);
	tryPut("nowrap.widths", widths);
});

// 8. 全選択・ファイルの最後
section("misc", function () {
	tsvText(BASE);
	tryPut("selectAll", function () { Editor.SelectAll(); var s = sel(); Editor.CancelMode(); return s; });
	tryPut("fileEnd", function () { Editor.GoFileEnd(); return caret() + "=" + lpos(); });
	tryPut("lineCount", function () { return Editor.GetLineCount(0); });
});

finish();
