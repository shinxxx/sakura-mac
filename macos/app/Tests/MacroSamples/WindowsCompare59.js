// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 59 步：コピーの各種（折り返し位置に改行をつけてコピー・CRLF改行でコピー・選択範囲内全行コピー・引用符付き・行番号付き・
// 色付きHTMLコピー・行番号色付きHTMLコピー・パス名とカーソル位置・キー割り当て一覧）と、マクロのクリップボード形式の関数
// （IsIncludeClipboardFormat・GetClipboardByFormat・SetClipboardByFormat）を Windows 版サクラエディタ（官方发布的 sakura.exe）と
// Mac 版で実行して結果を比べる。クリップボードの文字（改行を <CRLF> で、制御文字を <n> で）・選択・文書を書く。
// Mac：App 単元テスト JSMacroTests.testWindowsCompare59 が実行し、文書を WindowsCompare59.txt と比べる。
// Windows：CI の macro-windows が macos/tools/macro/windows-macro.ps1 で sakura.exe -M= で実行し、文書を同じファイルと比べる。
// CF_TEXT・CF_OEMTEXT は Windows が CF_UNICODETEXT から ANSI・OEM コードページ（CI は英語版）で作るので、ASCII だけで比べる。
// 同名のC/C++ヘッダー(ソース)を開く・ブラウズ・ファイルの場所を開く・編集の全終了は窓口・アプリを開くので、App の単元テストと
// 界面测试で確かめる。
var R = [];

function put(name, value) {
	R.push(name + "=" + value);
}
function esc(s) {
	return s.replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>")
		.replace(/[\x00-\x1f\x7f]/g, function (c) { return "<" + c.charCodeAt(0) + ">"; });
}
function hex(s) {
	var a = [];
	for (var i = 0; i < s.length; i++) {
		var h = s.charCodeAt(i).toString(16).toUpperCase();
		while (h.length < 2) h = "0" + h;
		a.push(h);
	}
	return a.join(" ");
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
//! クリップボードの文字と、カーソル・選択
function clip(name) {
	put(name, esc(Editor.GetClipboard(0)) + " @" + caret() + " " + sel());
}
//! 文書を作る（行の配列。最後の行は改行なし）。カーソルは先頭。改行は InsText で入れる（Char(13) の自動インデントを避ける）
function setup(lines) {
	clear();
	Editor.InsText(lines.join("\r\n"));
	Editor.MoveCursor(1, 1, 0);
}
//! 全体を選択（原版の SelectAll はカーソルを動かさないが Mac 版は末尾へ動かすので、カーソルの位置が同じになる選び方にする）
function selAll() {
	Editor.GoFileTop();
	Editor.GoFileEnd_Sel();
}
function box(y1, x1, y2, x2) {
	Editor.MoveCursor(y1, x1, 0);
	Editor.MoveCursor(y2, x2, 2);
}
function select(y1, x1, y2, x2) {
	Editor.MoveCursor(y1, x1, 0);
	Editor.MoveCursor(y2, x2, 1);
}
var dir = Editor.ExpandParameter("$M").replace(/[^\\\/]*$/, "");

Editor.ChangeWrapColumn(10);

// ----- 折り返し位置に改行をつけてコピー・CRLF改行でコピー（普通のコピーと比べる） -----
var WRAP = ["abcdefghijklmnopqrstuvw", "xyz", "end"];
var COPIES = ["Copy", "CopyAddCRLF", "CopyCRLF"];
for (var k = 0; k < COPIES.length; k++) {
	setup(WRAP); selAll(); Editor[COPIES[k]](); clip(COPIES[k] + ".all");
	setup(WRAP); select(1, 3, 2, 2); Editor[COPIES[k]](); clip(COPIES[k] + ".part");
	setup(WRAP); select(1, 5, 1, 15); Editor[COPIES[k]](); clip(COPIES[k] + ".wrapped");
	setup(WRAP); box(1, 2, 2, 4); Editor[COPIES[k]](); clip(COPIES[k] + ".box");
	setup(WRAP); Editor.MoveCursor(1, 3, 0); Editor[COPIES[k]](); clip(COPIES[k] + ".none.wrapline");
	setup(WRAP); Editor.MoveCursor(3, 2, 0); Editor[COPIES[k]](); clip(COPIES[k] + ".none.lastline");
}
// 改行コードの混ざった文書（LF・CR）
setup(["a"]); Editor.GoFileEnd(); Editor.InsText("\nb\rc\r\nd");
selAll(); Editor.CopyCRLF(); clip("CopyCRLF.mixed");
selAll(); Editor.CopyAddCRLF(); clip("CopyAddCRLF.mixed");

// ----- 選択範囲内全行コピー・引用符付き・行番号付き -----
var LINES = ["abcdefghijklmnopqrstuvw", "xyz", "12345", "end"];
var ALL = ["CopyLines", "CopyLinesAsPassage", "CopyLinesWithLineNumber"];
for (var k = 0; k < ALL.length; k++) {
	setup(LINES); select(1, 3, 2, 2); Editor[ALL[k]](); clip(ALL[k] + ".part");
	setup(LINES); select(2, 2, 3, 1); Editor[ALL[k]](); clip(ALL[k] + ".tolinehead");
	setup(LINES); select(3, 4, 2, 1); Editor[ALL[k]](); clip(ALL[k] + ".backward");
	setup(LINES); select(1, 12, 1, 14); Editor[ALL[k]](); clip(ALL[k] + ".wrapline");
	setup(LINES); select(4, 2, 4, 3); Editor[ALL[k]](); clip(ALL[k] + ".lastline");
	setup(LINES); box(2, 2, 3, 3); Editor[ALL[k]](); clip(ALL[k] + ".box");
	setup(LINES); Editor.MoveCursor(2, 2, 0); Editor[ALL[k]](); clip(ALL[k] + ".none");
}
Editor.SetClipboard(0, "");
setup(["x1", "x2"]); Editor.MoveCursor(1, 1, 0); Editor.CopyLinesAsPassage(); clip("CopyLinesAsPassage.noselection");

// ----- 色付きHTMLコピー・行番号色付きHTMLコピー -----
Editor.ChangeWrapColumn(40);
var HTML = ["a<b> & \"c\"", "  tab\there", "end"];
setup(HTML); selAll(); Editor.CopyColorHtml(); clip("CopyColorHtml.text.all");
setup(HTML); select(1, 2, 2, 4); Editor.CopyColorHtml(); clip("CopyColorHtml.text.part");
setup(HTML); box(1, 2, 3, 4); Editor.CopyColorHtml(); clip("CopyColorHtml.text.box");
setup(HTML); selAll(); Editor.CopyColorHtmlWithLineNumber(); clip("CopyColorHtmlWithLineNumber.text.all");
setup(HTML); select(2, 1, 3, 1); Editor.CopyColorHtmlWithLineNumber(); clip("CopyColorHtmlWithLineNumber.text.tolinehead");
// C/C++（タイプ別設定 3 番目）：キーワード・コメント・文字列・数値・括弧の色
Editor.ChangeType(3);
var CPP = ["#include <stdio.h>", "int main(void) { // entry", "\treturn printf(\"%d\\n\", 42); /* x", "y */ }"];
setup(CPP); selAll(); Editor.CopyColorHtml(); clip("CopyColorHtml.cpp.all");
setup(CPP); select(2, 5, 3, 10); Editor.CopyColorHtml(); clip("CopyColorHtml.cpp.part");
setup(CPP); select(3, 25, 4, 3); Editor.CopyColorHtmlWithLineNumber(); clip("CopyColorHtmlWithLineNumber.cpp.comment");
setup(CPP); box(2, 1, 3, 8); Editor.CopyColorHtmlWithLineNumber(); clip("CopyColorHtmlWithLineNumber.cpp.box");
Editor.ChangeWrapColumn(10);
setup(CPP); select(2, 1, 3, 1); Editor.CopyColorHtmlWithLineNumber(); clip("CopyColorHtmlWithLineNumber.cpp.wrap");
Editor.ChangeWrapColumn(40);
// 「HTML Format」（CF_HTML。UTF-8 を 1 バイト 1 文字で）
setup(["x<y>", "あ"]); selAll(); Editor.CopyColorHtml();
put("html.include", Editor.IsIncludeClipboardFormat("HTML Format") + "," + Editor.IsIncludeClipboardFormat("CF_UNICODETEXT"));
put("html.cfhtml", esc(Editor.GetClipboardByFormat("HTML Format", -1, 1)));
put("html.utf8", esc(Editor.GetClipboardByFormat("HTML Format", 4, -1)));
Editor.ChangeType(1);

// ----- キー割り当て一覧をコピー（行数と全体のハッシュ、最初の行） -----
Editor.CopyKeyBindList();
var list = Editor.GetClipboard(0);
var h = 0;
for (var i = 0; i < list.length; i++) h = (h * 31 + list.charCodeAt(i)) % 2147483647;
var rows = list.split("\r\n");
put("keybind.count", rows.length + " len=" + list.length + " hash=" + h);
for (var i = 0; i < 3 && i < rows.length; i++) put("keybind." + i, esc(rows[i]));

// ----- このファイルのパス名とカーソル位置をコピー（パスは <PATH>） -----
setup(["abc", "def\tghi", "end"]);
Editor.SetClipboard(0, "before");
Editor.CopyTag(); put("CopyTag.untitled", esc(Editor.GetClipboard(0)));	// 無題は何もしない
Editor.FileSaveAs(dir + "copytag59.txt", 4, 1);
Editor.MoveCursor(2, 6, 0); Editor.CopyTag();
put("CopyTag.saved", esc(Editor.GetClipboard(0).replace(Editor.GetFilename(), "<PATH>")));
select(1, 2, 2, 2); Editor.CopyTag();
put("CopyTag.selection", esc(Editor.GetClipboard(0).replace(Editor.GetFilename(), "<PATH>")) + " " + sel());

// ----- IsIncludeClipboardFormat・GetClipboardByFormat・SetClipboardByFormat -----
function formats(name) {
	var names = ["CF_UNICODETEXT", "SAKURAClipW", "CF_TEXT", "CF_OEMTEXT", "13", "cf_unicodetext", "HTML Format", "CF_BITMAP", "CF_HDROP",
		"MSDEVColumnSelect", "MSDEVLineSelect", "SakuraTest59", ""];
	var a = [];
	for (var i = 0; i < names.length; i++) a.push(Editor.IsIncludeClipboardFormat(names[i]));
	put(name, a.join(","));
}
Editor.SetClipboard(0, "abc");
formats("include.text");
put("get.unicode.-2", esc(Editor.GetClipboardByFormat("CF_UNICODETEXT", -2)));
put("get.sakura.-2", esc(Editor.GetClipboardByFormat("SAKURAClipW", -2, -1)));
put("get.oem.-2", esc(Editor.GetClipboardByFormat("CF_OEMTEXT", -2, -1)));
put("get.text.-2", esc(Editor.GetClipboardByFormat("CF_TEXT", -2, -1)));
put("get.unicode.-1", hex(Editor.GetClipboardByFormat("CF_UNICODETEXT", -1, -1)));
put("get.unicode.-1.wcs", hex(Editor.GetClipboardByFormat("CF_UNICODETEXT", -1, 2)));
put("get.sakura.-1", hex(Editor.GetClipboardByFormat("SAKURAClipW", -1, -1)));
put("get.text.-1.str", hex(Editor.GetClipboardByFormat("CF_TEXT", -1, 1)));
put("get.unicode.3", esc(Editor.GetClipboardByFormat("CF_UNICODETEXT", 3, -1)));
put("get.text.0", esc(Editor.GetClipboardByFormat("CF_TEXT", 0, -1)));
put("get.text.4", esc(Editor.GetClipboardByFormat("CF_TEXT", 4, -1)));
put("get.text.99", esc(Editor.GetClipboardByFormat("CF_TEXT", 99, -1)));
put("get.bitmap", "[" + Editor.GetClipboardByFormat("CF_BITMAP", -1, -1) + "]");
put("get.none", "[" + Editor.GetClipboardByFormat("SakuraTest59", -1, -1) + "]");
Editor.SetClipboard(0, "日本語");
put("get.unicode.-2.ja", esc(Editor.GetClipboardByFormat("CF_UNICODETEXT", -2, -1)));
put("get.unicode.-1.ja", hex(Editor.GetClipboardByFormat("CF_UNICODETEXT", -1, -1)));
Editor.SetClipboard(1, "col");
formats("include.column");
Editor.SetClipboard(2, "line");
formats("include.line");
// 設定：空にしないで足す
Editor.SetClipboard(0, "base");
put("set.custom", Editor.SetClipboardByFormat("qéÿ", "SakuraTest59", -1, -1));
formats("include.custom");
put("get.custom.-1", hex(Editor.GetClipboardByFormat("SakuraTest59", -1, -1)) + " " + esc(Editor.GetClipboard(0)));
put("set.custom.utf8", Editor.SetClipboardByFormat("あい", "SakuraTest59", 4, -1));
put("get.custom.utf8", hex(Editor.GetClipboardByFormat("SakuraTest59", -1, -1)) + " " + esc(Editor.GetClipboardByFormat("SakuraTest59", 4, -1)));
put("set.custom.utf8.end4", Editor.SetClipboardByFormat("い", "SakuraTest59", 4, 4));
put("get.custom.utf8.end4", hex(Editor.GetClipboardByFormat("SakuraTest59", -1, -1)));
put("set.custom.sjis", Editor.SetClipboardByFormat("あい", "SakuraTest59", 0, -1));
put("get.custom.sjis", hex(Editor.GetClipboardByFormat("SakuraTest59", -1, -1)) + " " + esc(Editor.GetClipboardByFormat("SakuraTest59", 0, -1))
	+ " " + esc(Editor.GetClipboardByFormat("SakuraTest59", 99, -1)));
put("set.custom.utf16", Editor.SetClipboardByFormat("あい", "SakuraTest59", 3, -1));
put("get.custom.utf16", hex(Editor.GetClipboardByFormat("SakuraTest59", -1, -1)) + " " + esc(Editor.GetClipboardByFormat("SakuraTest59", 3, -1)));
put("set.custom.utf16be", Editor.SetClipboardByFormat("あい", "SakuraTest59", 6, 0));
put("get.custom.utf16be", hex(Editor.GetClipboardByFormat("SakuraTest59", -1, -1)) + " " + esc(Editor.GetClipboardByFormat("SakuraTest59", 6, 0)));
put("set.custom.euc", Editor.SetClipboardByFormat("あい", "SakuraTest59", 2, -1));
put("get.custom.euc", hex(Editor.GetClipboardByFormat("SakuraTest59", -1, -1)) + " " + esc(Editor.GetClipboardByFormat("SakuraTest59", 2, -1)));
put("set.custom.jis", Editor.SetClipboardByFormat("あい", "SakuraTest59", 1, -1));
put("get.custom.jis", hex(Editor.GetClipboardByFormat("SakuraTest59", -1, -1)) + " " + esc(Editor.GetClipboardByFormat("SakuraTest59", 1, -1)));
put("set.custom.utf7", Editor.SetClipboardByFormat("あい", "SakuraTest59", 5, -1));
put("get.custom.utf7", hex(Editor.GetClipboardByFormat("SakuraTest59", -1, -1)) + " " + esc(Editor.GetClipboardByFormat("SakuraTest59", 5, -1)));
put("set.custom.binary.fail", Editor.SetClipboardByFormat("あ", "SakuraTest59", -1, -1));
put("set.custom.code.fail", Editor.SetClipboardByFormat("a", "SakuraTest59", 77, -1));
put("set.empty.fail", Editor.SetClipboardByFormat("a", "", 4, -1));
put("set.custom.-2.fail", Editor.SetClipboardByFormat("a", "SakuraTest59", -2, -1));
put("set.text.-2.fail", Editor.SetClipboardByFormat("a", "CF_TEXT", -2, -1));
put("after.fail", hex(Editor.GetClipboardByFormat("SakuraTest59", -1, -1)) + " " + esc(Editor.GetClipboard(0)));
// CF_UNICODETEXT・SAKURAClipW を設定（mode -2 は普通の文字、それ以外はバイト列）
// （Windows は CF_UNICODETEXT と SAKURAClipW を別々に持つ。Mac 版は文字は一つなので、設定した形式だけを読んで比べる）
put("set.unicode.-2", Editor.SetClipboardByFormat("uni", "CF_UNICODETEXT", -2, -1));
put("get.after.unicode.-2", esc(Editor.GetClipboardByFormat("CF_UNICODETEXT", -2, -1)));
Editor.SetClipboard(0, "base");
put("set.unicode.3", Editor.SetClipboardByFormat("w16", "CF_UNICODETEXT", 3, -1));
put("get.after.unicode.3", esc(Editor.GetClipboardByFormat("CF_UNICODETEXT", -2, -1)));
put("set.sakura.-2", Editor.SetClipboardByFormat("skr", "SAKURAClipW", -2, -1));
put("get.after.sakura.-2", esc(Editor.GetClipboardByFormat("SAKURAClipW", -2, -1)) + " " + hex(Editor.GetClipboardByFormat("SAKURAClipW", -1, -1)));
// 「HTML Format」を設定（原版 SetHtmlText と同じ形の CF_HTML。Mac 版は目印の間の HTML を public.html に入れ、読むときは CF_HTML に戻す）
Editor.SetClipboard(0, "plain");
put("set.html", Editor.SetClipboardByFormat(
	"Version:0.9\r\nStartHTML:00000097\r\nEndHTML:00000178\r\nStartFragment:00000134\r\nEndFragment:00000142\r\n"
	+ "<html><body>\r\n<!--StartFragment -->\r\n<i>h</i>\r\n<!--EndFragment-->\r\n</body></html>\r\n", "HTML Format", 4, -1));
put("get.html", esc(Editor.GetClipboardByFormat("HTML Format", 4, -1)) + " " + esc(Editor.GetClipboard(0)));

// ----- 文書は変わらない（コピーは撤销の履歴を作らない） -----
// Mac 版はマクロ全体を一つの取り消し単位にする（原版は命令ごと）ので、ここで区切って同じ単位にする（clear の削除は Undo・Redo で区切りの前へ）
clear();
Editor.Undo(); Editor.Redo();
Editor.InsText("keep");
Editor.MoveCursor(1, 1, 0);
selAll();
var u0 = Editor.IsPossibleUndo();
Editor.CopyAddCRLF(); Editor.CopyCRLF(); Editor.CopyLines(); Editor.CopyLinesAsPassage(); Editor.CopyLinesWithLineNumber();
Editor.CopyColorHtml(); Editor.CopyColorHtmlWithLineNumber(); Editor.CopyKeyBindList(); Editor.CopyTag();
put("undo.after", docText() + " " + u0 + "," + Editor.IsPossibleUndo() + "," + Editor.IsPossibleRedo());
Editor.Undo();
put("undo.undo", docText() + " " + Editor.IsPossibleUndo() + "," + Editor.IsPossibleRedo());
Editor.Redo();
put("undo.redo", docText() + " " + Editor.IsPossibleUndo() + "," + Editor.IsPossibleRedo());

// ----- 結果を文書に書く -----
Editor.ChangeWrapColumn(1000);
clear();
for (var j = 0; j < R.length; j++) {
	Editor.InsText(R[j]);
	Editor.Char(13);
}
