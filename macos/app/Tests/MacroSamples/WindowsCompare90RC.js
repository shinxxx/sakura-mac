// 第 90 步：CSV モード。macos/tools/compare90/make90.py が WindowsCompare90R0.js から作った（手で直さない）
// SAKURA-INI: Types(1)	nInts	1,120,0,4,-1,-1,0,1,1,0,0,2
// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 90 步（第 12 次全面对照）：TSV モード・CSV モードのファイルを保存して開き直したとき（原版 CLoadAgent は読んだあと TAB 位置を計算する）。
// WindowsCompare90N.js と同じ文書・同じ関数。第 90 步の最初の CI で原版が TSV・CSV モードのとき止まったので別のマクロにした。
// 以下は 90N の説明：TSV モード・CSV モード（タイプ別設定の「TSVモード」）のレイアウト。
// TAB（CSV ではカンマも）の幅が列の一番長い欄に合わせて決まる。各行のレイアウトの幅（GetStrLayoutLength）、
// 1 字ずつ右・行末・上下・単語の移動のレイアウトの桁、MoveCursorLayout で TAB の途中へ、編集して欄が長く・短くなったとき
// （原版は編集しても TAB 位置を計算し直さない：レイアウトを変える操作のときだけ）、矩形選択、TAB→空白、インデント、折り返し。
// WindowsCompare90R0.js（TSV モードなし）が元。90RT（TSV）・90RC（CSV）は macos/tools/compare90/make90.py がこれから作る（頭の SAKURA-INI だけ違う）。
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
// 数を小数 3 桁までにする（半角の桁にならない値の書き方を JScript と Mac の JavaScript で同じにする）
function num(x) {
	return Math.round(x * 1000) / 1000;
}
// キャレットのレイアウトの位置（行:半角の桁）。BeginSelect の幅 0 の選択の始まりを読んで、選択をやめる
function lpos() {
	Editor.BeginSelect();
	var s = Editor.GetSelectLineFrom() + ":" + num((Editor.GetSelectColmFrom() - 1) / U + 1);
	Editor.CancelMode();
	return s;
}
// 各行のレイアウトの幅（半角の桁）
function widths() {
	var a = [];
	var n = Editor.GetLineCount(0);
	for (var i = 1; i <= n; i++) {
		var s = String(Editor.GetLineStr(i)).replace(/[\r\n]+$/, "");
		a.push(num(Editor.GetStrLayoutLength(s) / U));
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

// ファイルを読んだとき：保存して開き直す（原版 CLoadAgent は読んだあと TAB 位置を計算する）。編集したあと上書き保存して開き直す
section("load", function () {
	setText(BASE);
	tryPut("load.before", widths);
	progress("save");
	Editor.FileSaveAs(OUT + SEP + "tsv90.txt", 4, 1);	// UTF-8、CRLF
	progress("reopen");
	Editor.FileReopen(4);
	progress("reopened");
	tryPut("load", function () { return Editor.GetLineCount(0) + " " + widths(); });
	tryPut("load.right3", function () { return walk(3, "Right", 20); });
	tryPut("load.edit", function () { at(2, 7); Editor.InsText("YYYYYY"); return widths(); });
	tryPut("load.save", function () { Editor.FileSave(); return widths(); });
	progress("reopen2");
	tryPut("load.reopen", function () { Editor.FileReopen(4); return widths(); });
	Editor.FileClose();
	Editor.ChangeType(2);
	Editor.ChangeTabWidth(4);
});


finish();
