// 第 73 步：KinsokuKutoHide（ぶら下げを隠す）。macos/tools/compare73/make_variants73.py が probe73.js から作った（手で直さない）
// SAKURA-INI: Types(1)	nTextWrapMethod	1
// SAKURA-INI: Types(1)	nInts	1,20,0,4,-1,-1,0,1,1,0,0,0
// SAKURA-INI: Types(1)	bKinsokuKuto	1
// SAKURA-INI: Types(1)	bKinsokuHide	1
// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 73 步（第 4 次全面对照）：設定を 1 つ変えた sakura.ini で、同じ操作（入力・コピー貼り付け・カーソル移動・上書き・
// 折り返しと禁則・色分け HTML・日付時刻・改行コード）を実行して結果を書く。
// このファイルはひな形。macos/tools/compare73/make_variants73.py が設定ごとに
// app/Tests/MacroSamples/WindowsCompare73V_<名前>.js を作る（頭の「// SAKURA-INI: 節<TAB>キー<TAB>値」が変える設定）。
// Windows：compare73-windows が windows-default.ini にその設定を入れた sakura.ini で sakura.exe を起動して実行。
// Mac：Step64DumpTests.testMacros がその設定を EditorCore.setCommonSetting で入れて実行（終わったら戻す）。
// 比べるのは compare73.py（Windows と Mac の値、それと「設定を変えて結果が変わったか」が両方で同じか）。
// JScript（ES3）で書く。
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
		.replace(/\u0085/g, "<NEL>").replace(/\u2028/g, "<LS>").replace(/\u2029/g, "<PS>")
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
function digits(s) {
	return String(s).replace(/[0-9]/g, "9");
}
// 文字を 1 つずつ入力（Char。改行は 13、TAB は 9）
function type(s) {
	for (var i = 0; i < s.length; i++) {
		var c = s.charCodeAt(i);
		Editor.Char(c == 10 ? 13 : c);
	}
}
// タイプ（ChangeType は Types(N) の N+1）を変えて文書を text にする
function setText(typeIndex, text) {
	Editor.CancelMode();
	if (!Editor.IsInsMode()) Editor.ChgmodINS();
	Editor.ChangeType(typeIndex + 1);
	Editor.SelectAll();
	Editor.Delete();
	if (text != "") Editor.InsText(text);
	Editor.GoFileTop();
	Editor.CancelMode();
}
// レイアウト行の数（原版の GetLineCount はレイアウト行(1)を返さないので、最後の行の終わりのレイアウト行番号）
function layoutCount() {
	var n = Editor.GetLineCount(0);
	var s = String(Editor.GetLineStr(n)).replace(/[\r\n]+$/, "");
	return Editor.LogicToLayoutLineNum(n, s.length + 1);
}
// レイアウト行ごとの文字（MoveCursorLayout + GoLineEnd_Sel）
function layoutLines(prefix) {
	var n = layoutCount();
	put(prefix + ".count", Editor.GetLineCount(0) + "/" + n);
	for (var l = 1; l <= n && l <= 40; l++) {
		Editor.CancelMode();
		Editor.MoveCursorLayout(l, 1, 0);
		var from = caret();
		Editor.GoLineEnd_Sel(0);
		put(prefix + "." + l, from + " " + esc(Editor.GetSelectedString(0)));
	}
	Editor.CancelMode();
}
function colorHtml(prefix, withLineNumber) {
	Editor.SetClipboard(0, "EMPTY");
	Editor.SelectAll();
	if (withLineNumber) Editor.CopyColorHtmlWithLineNumber(); else Editor.CopyColorHtml();
	Editor.CancelMode();
	var lines = String(Editor.GetClipboard(0)).split("\r\n");
	for (var i = 0; i < lines.length; i++) put(prefix + "." + (i + 1), esc(lines[i]));
}
function tryPut(name, f) {
	try {
		put(name, f());
	} catch (e) {
		put(name, "error=" + e.message);
	}
}

put("variant", "KinsokuKutoHide");
Editor.SetDrawSwitch(0);

// ----- 1. テキストでの入力（自動インデント・全角空白・TAB・末尾空白・インデント文字・SPACE の挿入） -----
section("入力テキスト", function () {
	setText(1, "");
	put("text.tab", Editor.ChangeTabWidth(0));
	type("abc  \n  ind\nx\n\tt\ny\n\u3000z\nw\n*> q\nr\n");
	put("text.typed", docText() + " @" + caret());
	setText(1, "ab\ncd");
	Editor.MoveCursor(1, 2, 0);
	type("\t");
	put("text.tabkey", docText() + " @" + caret());
});

// ----- 2. C/C++ での入力（スマートインデント・文字列とコメントの中の括弧・取り消しの区切り） -----
section("入力C", function () {
	setText(2, "");
	type("int f() {\nif (a) {\nb;\n}\ns = \"{\";\n/* {\n*/\nswitch (x) {\ncase 1:\nbreak;\n}\n}\n");
	put("cpp.typed", docText() + " @" + caret());
	var n = 0;
	while (Editor.IsPossibleUndo() && n < 300) { Editor.Undo(); n++; }
	put("cpp.undos", n + " " + docText());
});

// ----- 3. コピー・貼り付け -----
var DOC3 = "alpha beta\r\ngamma\r\ndelta epsilon\r\nzeta";
section("コピー", function () {
	setText(1, DOC3); Editor.SetClipboard(0, "CLIP"); Editor.MoveCursor(1, 3, 0); Editor.Copy();
	put("copy.nosel", clip() + " @" + caret() + " " + sel());
	setText(1, DOC3); Editor.SetClipboard(0, "CLIP"); Editor.MoveCursor(1, 1, 0); Editor.MoveCursor(1, 6, 1); Editor.Copy();
	put("copy.sel", clip() + " @" + caret() + " " + sel());
	setText(1, DOC3); Editor.SetClipboard(0, "CLIP"); Editor.MoveCursor(2, 2, 0); Editor.Cut();
	put("cut.nosel", docText() + " clip=" + clip() + " @" + caret());
	setText(1, DOC3); Editor.MoveCursor(3, 2, 0); Editor.Copy(); Editor.MoveCursor(1, 3, 0); Editor.Paste(0);
	put("paste.linemode", docText() + " @" + caret());
	setText(1, DOC3); Editor.SetClipboard(0, "p\nq\nr"); Editor.MoveCursor(2, 1, 0); Editor.Paste(0);
	put("paste.lf", docText() + " @" + caret());
	setText(1, DOC3); Editor.MoveCursor(1, 1, 0); Editor.Down_BoxSel(); Editor.Down_BoxSel(); Editor.Right_BoxSel(); Editor.Right_BoxSel(); Editor.Copy();
	put("copy.box", clip());
	Editor.CancelMode(); Editor.MoveCursor(4, 2, 0); Editor.Paste(0);
	put("paste.box", docText() + " @" + caret());
	setText(1, DOC3); Editor.MoveCursor(1, 3, 0); Editor.MoveCursor(3, 3, 1); Editor.CopyLinesAsPassage();
	put("copy.passage", clip());
	setText(1, DOC3); Editor.MoveCursor(1, 3, 0); Editor.MoveCursor(3, 3, 1); Editor.CopyLinesWithLineNumber();
	put("copy.linenumber", clip());
	setText(1, DOC3); Editor.MoveCursor(1, 3, 0); Editor.MoveCursor(3, 3, 1); Editor.CopyLines();
	put("copy.lines", clip());
	setText(1, DOC3); Editor.MoveCursor(1, 3, 0); Editor.MoveCursor(3, 3, 1); Editor.CopyColorHtml();
	put("copy.colorhtml", clip());
});

// ----- 4. カーソル移動（単語・段落・行末より右・上下の桁） -----
var DOC4 = "foo_bar  baz.qux(1, 2)  日本語テキスト\u3000ｶﾀｶﾅ end\r\n\r\npara2 line1\r\npara2 line2\r\n\r\n\r\npara3 x";
section("移動", function () {
	var log;
	setText(1, DOC4); Editor.MoveCursor(1, 1, 0); log = [];
	for (var i = 0; i < 12; i++) { Editor.WordRight(); log.push(caret()); }
	put("move.wordright", log.join(" "));
	setText(1, DOC4); Editor.MoveCursor(1, 1, 0); Editor.GoLineEnd(0); log = [];
	for (var j = 0; j < 12; j++) { Editor.WordLeft(); log.push(caret()); }
	put("move.wordleft", log.join(" "));
	setText(1, DOC4); Editor.MoveCursor(1, 1, 0); log = [];
	for (var k = 0; k < 5; k++) { Editor.GoNextParagraph(); log.push(caret()); }
	put("move.nextpara", log.join(" "));
	setText(1, DOC4); Editor.GoFileEnd(); log = [];
	for (var m = 0; m < 5; m++) { Editor.GoPrevParagraph(); log.push(caret()); }
	put("move.prevpara", log.join(" "));
	setText(1, DOC4); Editor.MoveCursor(3, 1, 0); Editor.GoLineEnd(0); Editor.Right(); log = [caret()];
	Editor.Right(); log.push(caret()); Editor.Down(); log.push(caret()); Editor.Down(); log.push(caret());
	Editor.InsText("X");
	put("move.free", log.join(" ") + " " + docText());
	setText(1, DOC4); Editor.MoveCursor(1, 30, 0); log = [caret()];
	Editor.Down(); log.push(caret()); Editor.Down(); log.push(caret()); Editor.Down(); log.push(caret()); Editor.Up(); log.push(caret());
	put("move.updown", log.join(" "));
	setText(1, DOC4); Editor.MoveCursor(2, 5, 0); put("move.beyond", caret());
});

// ----- 5. 上書きモード -----
section("上書き", function () {
	setText(1, "abc\r\n全角文字\r\nxyz\r\nuvw");
	Editor.ChgmodINS();
	Editor.MoveCursor(1, 2, 0); type("QRS");
	put("ovr.eol", docText() + " @" + caret());
	Editor.MoveCursor(2, 1, 0); type("ab");
	put("ovr.zen", docText() + " @" + caret());
	Editor.MoveCursor(3, 1, 0); Editor.Down_BoxSel(); Editor.Right_BoxSel(); Editor.Right_BoxSel(); type("Q");
	put("ovr.box", docText() + " @" + caret());
	Editor.CancelMode();
	if (!Editor.IsInsMode()) Editor.ChgmodINS();
});

// ----- 6. 折り返しと禁則（タイプの折り返し方法・桁数のまま） -----
var DOC6 = "これは、禁則処理の「テスト」です。句読点、。が行頭に来るかどうか（確認）する！ＡＢＣ…終わり。\r\n" +
	"The quick brown fox jumps over the lazy dog, again and again until wrapped.\r\n" +
	"    indented line that is long enough to wrap around twice or more ok\r\n" +
	"abc（def）ghi「jkl」mno、pqr。stu,vwx.yz!?\r\n" +
	"\u3000\u3000全角空白で始まる長い行です。ここでも折り返しがどうなるかを見ます。";
section("折り返し", function () {
	setText(1, DOC6);
	layoutLines("wrap");
});
section("折り返し.caret", function () {
	setText(1, DOC6);
	Editor.MoveCursor(3, 50, 0);
	put("wrap.caret", caret());
	put("wrap.layoutline", Editor.LogicToLayoutLineNum(3, 50));
});
section("折り返し.copy", function () {
	setText(1, DOC6);
	Editor.SelectAll(); Editor.CopyAddCRLF(); Editor.CancelMode();
	put("wrap.copyaddcrlf", clip());
});
section("折り返し.html", function () {
	setText(1, DOC6);
	colorHtml("wrap.htmlnum", true);
});

// ----- 7. 色分け（C/C++ とテキスト） -----
var DOC7C = "#include <stdio.h> // comment\r\n/* block\r\n comment */ int main(void) {\r\n" +
	"\tchar *s = \"str \\\"esc\\\" {\"; char c = '\\'';\r\n\tINT Return = 0x1F + 12.5e3 + 077; // TODO fix\r\n" +
	"\tprintf(\"multi\r\nline\"); /* (* pas *) */ (* x *) # hash\r\n\treturn 0; } http://example.com/x mail@example.com\r\n\u3000全角\t";
var DOC7T = "text http://example.com/a?b=c mail@example.com\r\n\u3000全角\tTAB  末尾  \r\n\"quoted\" 'single' 123 // not comment\r\nTODO";
section("色分け", function () {
	setText(2, DOC7C);
	colorHtml("color.cpp", false);
	setText(1, DOC7T);
	colorHtml("color.text", false);
});

// ----- 8. 日付・時刻、改行コード -----
section("その他", function () {
	setText(1, "");
	Editor.InsertDate(); Editor.InsText(" "); Editor.InsertTime();
	put("datetime", digits(docText()));
	setText(1, "");
	Editor.InsText("a\u0085b\u2028c\u2029d\re\nf");
	tryPut("exteol.lines", function () { return Editor.GetLineCount(0) + "/" + layoutCount(); });
	tryPut("exteol.line1", function () { return esc(Editor.GetLineStr(1)); });
	tryPut("exteol.line2", function () { return esc(Editor.GetLineStr(2)); });
});

setText(1, "");
Editor.SetDrawSwitch(1);
Editor.InsText(R.join("\r\n"));
