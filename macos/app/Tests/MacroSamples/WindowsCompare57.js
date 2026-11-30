// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 57 步：大文字・小文字、全角・半角、TAB・空白の変換と挿入を Windows 版サクラエディタ（官方发布的 sakura.exe）と
// Mac 版で実行して結果を比べる。
// ToLower・ToUpper・ToHankaku・ToHankata・ToZenKata・ToZenHira・HanKataToZenKata・HanKataToZenHira・
// ToZenEi・ToHanEi・TABToSPACE・SPACEToTAB（普通の選択・後ろからの選択・複数行・折り返し・矩形選択・選択なし）、
// InsertDate・InsertTime（書式は共通設定なので、ExpandParameter の $d・$t と同じ文字かを書く）、CtrlCode。
// 文書（改行を <CRLF> で）・カーソル・選択を書く。
// Mac：App 単元テスト JSMacroTests.testWindowsCompare57 が実行し、文書を WindowsCompare57.txt と比べる。
// Windows：CI の macro-windows が macos/tools/macro/windows-macro.ps1 で sakura.exe -M= で実行し、文書を同じファイルと比べる。
// 最近使ったファイル・フォルダー挿入は履歴が環境ごとに違うので、ここでは比べない（App 単元テスト ConvertCommandTests）。
// コントロールコードの入力(ダイアログ) は対話なので、入力の部分（CtrlCode）だけを比べる。
var R = [];

function put(name, value) {
	R.push(name + "=" + value);
}
function esc(s) {
	return s.replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>")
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
	return Editor.IsTextSelected() + "[" + esc(Editor.GetSelectedString(0)) + "]";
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
function box(y1, x1, y2, x2) {
	Editor.MoveCursor(y1, x1, 0);
	Editor.MoveCursor(y2, x2, 2);
}
function select(y1, x1, y2, x2) {
	Editor.MoveCursor(y1, x1, 0);
	Editor.MoveCursor(y2, x2, 1);
}

Editor.ChangeWrapColumn(20);

// ----- 12 の変換：一行の文字（英数・全角英数・カナ・ひらがな・半角カナ・濁点・ギリシャ・キリル・ラテン 1・記号） -----
var MIX = ["AbＣｄ12３ カナかなｶﾅｶﾞﾊﾟヴ", "ΑβЁжÀé!＃"];
// 矩形は桁で選ぶので、幅がフォントで違う文字（ギリシャ・キリル・ラテン 1：Windows の MS ゴシックは全角幅、Mac は半角幅）を使わない
var MIXBOX = ["AbＣｄ12３ カナかなｶﾅｶﾞﾊﾟヴ", "ｶﾞａB!＃かナ"];
var CONV = ["ToLower", "ToUpper", "ToHankaku", "ToHankata", "ToZenKata", "ToZenHira",
	"HanKataToZenKata", "HanKataToZenHira", "ToZenEi", "ToHanEi"];
for (var k = 0; k < CONV.length; k++) {
	var f = CONV[k];
	setup(MIX); Editor.SelectAll(); Editor[f](); state(f + ".all");
	setup(MIX); select(2, 2, 1, 3); Editor[f](); state(f + ".backward");
	setup(MIXBOX); box(1, 3, 2, 9); Editor[f](); state(f + ".box");
}
// 選択なし：何もしない
setup(MIX); Editor.MoveCursor(1, 2, 0); Editor.ToUpper(); state("toupper.none");
setup(MIX); Editor.MoveCursor(1, 9, 0); Editor.ToHankaku(); state("tohankaku.none");
// 折り返し（20 桁）をまたぐ選択
var LONG = ["abcdefghijklmnopqrstuvwxyzかなカナ", "end"];
setup(LONG); select(1, 15, 1, 30); Editor.ToUpper(); state("toupper.wrap");
setup(LONG); select(1, 25, 2, 2); Editor.ToHankaku(); state("tohankaku.wrap");
// 全角→半角で文字が増える矩形
setup(["xガギy", "xカキy"]); box(1, 2, 2, 6); Editor.ToHankaku(); state("tohankaku.box.width");
setup(["xｶﾞｷﾞy", "xｶｷy"]); box(1, 2, 2, 6); Editor.HanKataToZenKata(); state("hankata.box.width");

// ----- TAB・空白（選択の始まりの桁） -----
var TABS = ["ab\tc\td", "\tx  y", "abc     z"];
setup(TABS); Editor.SelectAll(); Editor.TABToSPACE(); state("tabtospace.all");
setup(TABS); select(1, 2, 2, 3); Editor.TABToSPACE(); state("tabtospace.part");
setup(TABS); box(1, 2, 3, 7); Editor.TABToSPACE(); state("tabtospace.box");
var SPACES = ["ab      c d", "    x", "a   b    c", "全角    x"];
setup(SPACES); Editor.SelectAll(); Editor.SPACEToTAB(); state("spacetotab.all");
setup(SPACES); select(1, 2, 3, 3); Editor.SPACEToTAB(); state("spacetotab.part");
setup(SPACES); box(1, 3, 4, 10); Editor.SPACEToTAB(); state("spacetotab.box");
setup(SPACES); Editor.MoveCursor(2, 1, 0); Editor.SPACEToTAB(); state("spacetotab.none");

// ----- 日付・時刻（書式は環境の共通設定。$d・$t と同じ文字が入ったかを比べ、文字はその名前に置き換えて書く） -----
function stateWith(name, value, label) {
	var d = docText().split(esc(value)).join(label);
	var s = Editor.IsTextSelected() + "[" + esc(Editor.GetSelectedString(0)).split(esc(value)).join(label) + "]";
	// カーソルの桁は挿入した文字の長さ（環境で違う）を引いて書く
	var y = Number(Editor.ExpandParameter("$y")), x = Number(Editor.ExpandParameter("$x"));
	var at = Editor.GetLineStr(y).indexOf(value);
	if (at >= 0 && at < x - 1) x -= value.length;
	put(name, d + " @" + y + ":" + x + "(-" + label + ") " + s + " same=" + (docText().indexOf(esc(value)) >= 0));
}
//! 挿入の前と後の $d・$t（秒が変わる境目でも、どちらかと同じなら同じ文字）
function now(param) {
	var before = Editor.ExpandParameter(param);
	return function () {
		var after = Editor.ExpandParameter(param);
		return docText().indexOf(esc(before)) >= 0 ? before : after;
	};
}
var d = now("$d"); setup(["[]", "ab"]); Editor.MoveCursor(1, 2, 0); Editor.InsertDate(); stateWith("insdate", d(), "<DATE>");
var t = now("$t"); setup(["[]", "ab"]); select(1, 1, 1, 3); Editor.InsertTime(); stateWith("instime.selected", t(), "<TIME>");
d = now("$d"); setup(["ab", "cd", "ef"]); box(1, 2, 3, 2); Editor.InsertDate(); stateWith("insdate.box", d(), "<DATE>");

// ----- コントロールコード（F_CTRL_CODE：CR・LF も改行にしない） -----
setup(["ab"]); Editor.MoveCursor(1, 2, 0); Editor.CtrlCode(13); Editor.CtrlCode(10); Editor.CtrlCode(1); Editor.CtrlCode(127); state("ctrlcode");

// ----- 結果を文書に書く -----
Editor.ChangeWrapColumn(120);
clear();
for (var j = 0; j < R.length; j++) {
	Editor.InsText(R[j]);
	Editor.Char(13);
}
