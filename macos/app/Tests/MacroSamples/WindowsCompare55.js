// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 55 步：宏用的小命令を Windows 版サクラエディタ（官方发布的 sakura.exe）と Mac 版で実行して結果を比べる。
// PutFile・InsFile・FileSaveAs・IsCurTypeExt・IsSameTypeExt・GetStrWidth・GetStrLayoutLength・GetDefaultCharLength・
// GetLineAttribute・ChangeInsertSpace・SelectCountMode・ReDraw。
// ファイルはマクロと同じフォルダー（ExpandParameter("$M") のフォルダー）に書く。書いたファイルは InsFile の Latin1（8）で読んで
// 文字の番号を 16 進で並べる（バイト列。0x80～0x9F は Windows-1252 の文字の番号になるが、両方同じ変換）。
// Mac：App 単元テスト JSMacroTests.testWindowsCompare55 が一時フォルダーにコピーして実行し、文書を WindowsCompare55.txt と比べる。
// Windows：CI の macro-windows が macos/tools/macro/windows-macro.ps1 で sakura.exe -M= で実行し、文書を同じファイルと比べる。
// JScript（ES3）で書く。メッセージボックスが出ること（ないファイルの InsFile、関数の失敗）はしない（CI が止まる）。
var R = [];

function put(name, value) {
	R.push(name + "=" + value);
}
function clear() {
	Editor.SelectAll();
	Editor.Delete();
}
function lineText(n) {
	return Editor.GetLineStr(n).replace(/[\r\n]+$/, "");
}
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(lineText(i));
	return a.join("|");
}
function caret() {
	return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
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
var dir = Editor.ExpandParameter("$M").replace(/[^\\\/]*$/, "");
//! ファイルのバイト列（Latin1 で読む）。文書は空になる
function fileHex(name) {
	clear();
	Editor.InsFile(dir + name, 8, 0);
	Editor.SelectAll();
	var s = Editor.GetSelectedString(0);
	clear();
	return hex(s);
}
function setup() {
	clear();
	Editor.InsText("abc あいう");
	Editor.Char(13);
	Editor.InsText("ｱｲｳ\t漢字");
	Editor.Char(13);
	Editor.InsText("end");
}

// ----- PutFile（作業中ファイルの一時出力） -----
setup();
put("charcode", Editor.GetCharCode());
put("linecode", Editor.GetLineCode());
Editor.PutFile(dir + "put-sjis.txt", 0, 0);
Editor.PutFile(dir + "put-utf8.txt", 4, 0);
Editor.PutFile(dir + "put-auto.txt", 99, 0);
Editor.MoveCursor(1, 5, 0);
Editor.MoveCursor(2, 3, 1);
put("put.selection", "[" + Editor.GetSelectedString(0).replace(/\r\n|\r|\n/g, "<EOL>") + "]");
Editor.PutFile(dir + "put-sel-sjis.txt", 0, 1);
Editor.PutFile(dir + "put-sel-utf8.txt", 4, 1);
put("put.filename", "[" + Editor.GetFilename() + "]");
put("put.modified", Editor.GetLineAttribute(1, 0));
// BOM：文書に BOM があれば、BOM のある文字コードだけ BOM を付ける
Editor.ChgCharset(4, 1);
Editor.PutFile(dir + "put-bom-utf8.txt", 99, 0);
Editor.PutFile(dir + "put-bom-sjis.txt", 0, 0);
Editor.ChgCharset(4, 0);
put("put-sjis", fileHex("put-sjis.txt"));
put("put-utf8", fileHex("put-utf8.txt"));
put("put-auto", fileHex("put-auto.txt"));
put("put-sel-sjis", fileHex("put-sel-sjis.txt"));
put("put-sel-utf8", fileHex("put-sel-utf8.txt"));
put("put-bom-utf8", fileHex("put-bom-utf8.txt"));
put("put-bom-sjis", fileHex("put-bom-sjis.txt"));

// ----- InsFile（キャレット位置にファイル挿入） -----
clear();
Editor.InsText("XY");
Editor.MoveCursor(1, 2, 0);
Editor.InsFile(dir + "put-sjis.txt", 0, 0);
put("insfile.sjis", docText());
put("insfile.caret", caret());
put("insfile.selected", Editor.IsTextSelected());
clear();
Editor.InsText("12345");
Editor.MoveCursor(1, 2, 0);
Editor.MoveCursor(1, 4, 1);
Editor.InsFile(dir + "put-sel-utf8.txt", 4, 0);
put("insfile.replace", docText());
put("insfile.replace.selected", Editor.IsTextSelected() + " [" + Editor.GetSelectedString(0).replace(/\r\n|\r|\n/g, "<EOL>") + "]");
put("insfile.replace.caret", caret());

// ----- タイプ別設定の拡張子 -----
put("curtype", Editor.IsCurTypeExt("txt") + "," + Editor.IsCurTypeExt("c") + "," + Editor.IsCurTypeExt(""));
put("sametype", Editor.IsSameTypeExt("c", "cpp") + "," + Editor.IsSameTypeExt("c", "txt") + "," + Editor.IsSameTypeExt("TXT", "txt") + "," +
	Editor.IsSameTypeExt("html", "htm") + "," + Editor.IsSameTypeExt("zzz", "yyy"));

// ----- 文字列の幅 -----
put("strwidth", Editor.GetStrWidth("ab\tあ") + "," + Editor.GetStrWidth("ab\tあ", 3) + "," + Editor.GetStrWidth("𠮷ｱ") + "," +
	Editor.GetStrWidth("abc\r\n") + "," + Editor.GetStrWidth("") + "," + Editor.GetStrWidth("\t", 2));
var dw = Editor.GetDefaultCharLength();
// 2 つ目の引数（開始位置）はレイアウトの単位（点）なので比べない（Windows は一文字 7 点）
put("strlayout", (Editor.GetStrLayoutLength("abc") / dw) + "," + (Editor.GetStrLayoutLength("ab\tあ") / dw));

// ----- 行属性 -----
setup();
put("attr.modified", Editor.GetLineAttribute(1, 0) + "," + Editor.GetLineAttribute(3, 0));
Editor.MoveCursor(2, 1, 0);
Editor.BookmarkSet();
put("attr.bookmark", Editor.GetLineAttribute(1, 2) + "," + Editor.GetLineAttribute(2, 2) + "," + Editor.GetLineAttribute(0, 2));
put("attr.diff", Editor.GetLineAttribute(1, 3) + "," + Editor.GetLineAttribute(2, 3));
put("attr.funclist", Editor.GetLineAttribute(1, 4));

// ----- SPACEの挿入（TAB インデント IndentTab に効く。Char(9) はいつも TAB の文字） -----
clear();
put("insspace.old", Editor.ChangeInsertSpace(1));
Editor.IndentTab();
Editor.InsText("x");
Editor.IndentTab();
Editor.Char(9);
put("insspace.on", "[" + docText().replace(/\t/g, "<TAB>") + "]");
put("insspace.get", Editor.ChangeInsertSpace(2));
put("insspace.off", Editor.ChangeInsertSpace(0));
Editor.IndentTab();
Editor.InsText("y");
put("insspace.after", "[" + docText().replace(/\t/g, "<TAB>") + "]");

// ----- 文字カウント方法・再描画（ステータスバーだけが変わる。止まらないこと） -----
Editor.SelectCountMode(2);
Editor.SelectCountMode(1);
Editor.SelectCountMode(0);
Editor.ReDraw();
put("selectcount", "ok");

// ----- FileSaveAs（名前を付けて保存） -----
setup();
Editor.FileSaveAs(dir + "saveas-sjis-lf.txt", 0, 2);
put("saveas.filename", Editor.GetFilename().replace(dir, ""));
put("saveas.code", Editor.GetCharCode() + "," + Editor.GetLineCode());
put("saveas.modified", Editor.GetLineAttribute(1, 0));
put("saveas.curtype", Editor.IsCurTypeExt("txt"));
put("saveas.text", docText());
put("saveas-sjis-lf", fileHex("saveas-sjis-lf.txt"));
setup();
// 文字コードを変えるときの BOM は変える前の文字コードの既定（SJIS → BOM なし）
Editor.FileSaveAs(dir + "saveas-utf8-crlf.txt", 4, 1);
put("saveas2.code", Editor.GetCharCode() + "," + Editor.GetLineCode());
put("saveas-utf8-crlf", fileHex("saveas-utf8-crlf.txt"));
setup();
Editor.FileSaveAs(dir + "saveas-keep.txt");
put("saveas3.code", Editor.GetCharCode() + "," + Editor.GetLineCode());
put("saveas-keep", fileHex("saveas-keep.txt"));

// ----- 結果を文書に書く -----
clear();
for (var j = 0; j < R.length; j++) {
	Editor.InsText(R[j]);
	Editor.Char(13);
}
