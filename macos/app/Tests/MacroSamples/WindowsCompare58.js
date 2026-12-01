// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 58 步：コード変換（自動判別・E-Mail(JIS)・EUC・Unicode・UnicodeBE・UTF-8・UTF-7 → SJIS、SJIS → JIS・EUC・UTF-8・UTF-7）と
// ビューモード（書き換えの機能が何もしないこと）を Windows 版サクラエディタ（官方发布的 sakura.exe）と Mac 版で実行して結果を比べる。
// 文書（改行を <CRLF> で、制御文字を <n> で）・カーソル・選択を書く。
// Mac：App 単元テスト JSMacroTests.testWindowsCompare58 が実行し、文書を WindowsCompare58.txt と比べる。
// Windows：CI の macro-windows が macos/tools/macro/windows-macro.ps1 で sakura.exe -M= で実行し、文書を同じファイルと比べる。
// Base64デコード・uudecode は保存ダイアログ、ファイルのプロパティはダイアログなので、ここでは比べない
// （デコードは核心库のテストが原版 tests1 の test-cdecode.cpp と同じ例で確かめる）。
// コード変換の失敗（原版 ConvMemory の「変換でエラーが発生しました」）のダイアログは、Mac・Windows とも最後に「dialog=<文字>」で足す。
var R = [];

function put(name, value) {
	R.push(name + "=" + value);
}
function esc(s) {
	return s.replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>")
		.replace(/[\x00-\x1f\x7f]/g, function (c) { return "<" + c.charCodeAt(0) + ">"; })
		// 対になっていないサロゲート（変換できないバイト。原版は U+DC00＋バイトで持つ）は UTF-8 で書けないので <U+DCxx> で
		.replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]|[\uD800-\uDFFF]/g, function (c) {
			return c.length == 2 ? c : "<U+" + c.charCodeAt(0).toString(16).toUpperCase() + ">";
		});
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

Editor.ChangeWrapColumn(40);

// ----- コード変換：11 の機能を、それぞれの元になる文字（原版 tests1 の ConvTest の例）と、ほかの文字にも -----
var SAMPLES = [
	"化けラッタ!!",							// SJIS（Unicode）の文字
	"\x1b$B2=$1%i%C%?\x1b(B!!",				// JIS（E-Mail）の「化けラッタ!!」
	"ｲｽ､ｱ･鬣ﾃ･ｿ!!",						// EUC の「化けラッタ!!」を SJIS で読んだ文字
	"+UxYwUTDpMMMwvwAhACE-",				// UTF-7 の「化けラッタ!!」
	"ABCD",									// Unicode・UnicodeBE（2 バイトずつ）
	"ｱｲｳ ｶﾞﾊﾟ 漢字 ①Ⅱ㈱",					// 半角カナ・機種依存文字
	"Ωé한😀"								// SJIS にない文字（変換で失われる）。末尾に「,」を付けない（WSH の JScript は空の要素を 1 つ足す）
];
var CNV = ["AutoToSJIS", "JIStoSJIS", "EUCtoSJIS", "CodeCnvUNICODEtoSJIS", "CodeCnvUNICODEBEtoSJIS", "UTF8toSJIS", "UTF7toSJIS",
	"SJIStoJIS", "SJIStoEUC", "SJIStoUTF8", "SJIStoUTF7"];
for (var k = 0; k < CNV.length; k++) {
	for (var i = 0; i < SAMPLES.length; i++) {
		setup([SAMPLES[i], "end"]);
		Editor.GoLineEnd_Sel(0);	// 1 行目を全部選ぶ（桁は文字の幅で違うので、行末への選択で）
		Editor[CNV[k]]();
		state(CNV[k] + "." + i);
	}
}
// 往復：SJIS → 各コード → SJIS で元に戻るか
var BACK = [["SJIStoJIS", "JIStoSJIS"], ["SJIStoEUC", "EUCtoSJIS"], ["SJIStoUTF8", "UTF8toSJIS"], ["SJIStoUTF7", "UTF7toSJIS"],
	["SJIStoJIS", "AutoToSJIS"], ["SJIStoEUC", "AutoToSJIS"], ["SJIStoUTF8", "AutoToSJIS"], ["SJIStoUTF7", "AutoToSJIS"]];
for (var b = 0; b < BACK.length; b++) {
	setup(["化けラッタ!! ｶﾅ ABC"]);
	Editor.SelectAll(); Editor[BACK[b][0]](); Editor.SelectAll(); Editor[BACK[b][1]]();
	state("round." + BACK[b][0] + "." + BACK[b][1]);
}
// 選択の形：全体・後ろから・複数行・矩形・なし
var LINES = ["化けラッタ", "ABC化け", "end"];
setup(LINES); Editor.SelectAll(); Editor.SJIStoEUC(); state("sjis2euc.all");
setup(LINES); select(2, 3, 1, 2); Editor.SJIStoEUC(); state("sjis2euc.backward");
setup(LINES); box(1, 3, 2, 7); Editor.SJIStoEUC(); state("sjis2euc.box");
setup(LINES); Editor.MoveCursor(1, 3, 0); Editor.SJIStoEUC(); state("sjis2euc.none");
setup(LINES); select(1, 1, 3, 1); Editor.SJIStoJIS(); state("sjis2jis.lines");
setup(["ABCDEFGHIJKLMNOPQRSTUVWXYZ漢字かなカナ漢字かなカナ漢字", "x"]); select(1, 20, 1, 34); Editor.SJIStoUTF7(); state("sjis2utf7.wrap");

// ----- ビューモード：書き換えの機能は何もしない（原版 IsModificationForbidden）。移動・選択・コピーはできる -----
function viewState(name) {
	put(name, docText() + " @" + caret() + " " + sel() + " R=" + Editor.ExpandParameter("${R?view$:edit$}"));
}
setup(["abc def", "ghi"]);
Editor.ViewMode();
viewState("view.on");
Editor.MoveCursor(1, 2, 0); Editor.Char(65); viewState("view.char");
Editor.InsText("XYZ"); viewState("view.instext");
Editor.AddTail("TAIL"); viewState("view.addtail");
Editor.Delete(); Editor.DeleteBack(); viewState("view.delete");
Editor.LineCutToEnd(); Editor.DeleteLine(); Editor.DuplicateLine(); viewState("view.lines");
select(1, 1, 1, 4); Editor.ToUpper(); Editor.ToZenEi(); Editor.SJIStoEUC(); Editor.TABToSPACE(); viewState("view.convert");
Editor.IndentTab(); Editor.UnindentSpace(); Editor.LTrim(); Editor.SortAsc(); Editor.Merge(); viewState("view.edit");
Editor.InsertDate(); Editor.InsertTime(); viewState("view.insert");
Editor.ReplaceAll("a", "Q", 0); viewState("view.replaceall");
Editor.Undo(); Editor.Redo(); viewState("view.undo");
Editor.CtrlCode(1); viewState("view.ctrlcode");	// 原版の表に F_CTRL_CODE はない
Editor.GoLineEnd(0); Editor.Right(); viewState("view.move");
Editor.ViewMode();
viewState("view.off");
Editor.MoveCursor(1, 1, 0); Editor.Char(65); viewState("view.off.char");

// ----- 結果を文書に書く -----
Editor.ChangeWrapColumn(120);
clear();
for (var j = 0; j < R.length; j++) {
	Editor.InsText(R[j]);
	Editor.Char(13);
}
