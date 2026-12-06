// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 73 步（第 4 次全面对照）：既定の 17 個のタイプ（Types(0)〜Types(16)）で、同じ文書の色分け（CopyColorHtml）と
// 同じ文字の入力（自動インデント・スマートインデント）を Windows 版と Mac 版で比べる。
// Mac：Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare73）。Windows：CI の compare73-windows。比べるのは compare73/compare73.py。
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

Editor.SetDrawSwitch(0);

// 全部の言語の書き方を混ぜた文書（どのタイプでもコメント・文字列・キーワード・数値・URL の色分けが出る）
var SAMPLE = [
	"// line comment /* block */ -- sql ; asm # hash ' vb % tex",
	"REM batch remark",
	"/* multi",
	"line */ { pascal } (* pas *) <!-- html --> x",
	"int main(void) { return 0x1F + 12.5e3 + 077; } if else while for begin end select from where",
	"\"double \\\"esc\\\" str\" 'single ''sq'' str' `back` \"open",
	"<a href=\"http://example.com/x\">link</a> &amp; mail@example.com",
	"\\section{Title} $x^2$ \\begin{document}",
	"def f(self): print(\"x\") ; my $v = @a; sub name {} %hash",
	"Dim x As Integer : MsgBox \"hi\" ' comment",
	"[section] key=value ; ini comment",
	"　全角スペース\tTAB 末尾空白   ",
	"SELECT * FROM t WHERE a = 'x'; -- end",
	"       IDENTIFICATION DIVISION.",
	"      * cobol comment",
	"mov eax, 1 ; asm comment",
	"{\\rtf1\\ansi hello} BEGIN END",
	"@echo off & set X=1 & goto :label",
	"TODO FIXME 123 4.5 -6 1e10 0b101 abc_def"
].join("\r\n");

// 入力（自動インデント・スマートインデント・括弧）
var SEQ = "int f() {\nif (a) {\nb;\n}\ns = \"{\";\n}\n  sp\n\ttab\n　zen\nend\n";

section("タイプ", function () {
	for (var t = 0; t <= 16; t++) {
		try {
			setText(t, SAMPLE);
			put("t" + t + ".info", "tab=" + Editor.ChangeTabWidth(0) + " lines=" + Editor.GetLineCount(0) + "/" + layoutCount()
				+ " txt=" + Editor.IsCurTypeExt("txt") + " cpp=" + Editor.IsCurTypeExt("cpp"));
			colorHtml("t" + t + ".color", false);
			setText(t, "");
			type(SEQ);
			put("t" + t + ".typed", docText() + " @" + caret());
		} catch (e) {
			put("t" + t + ".error", e.message);
		}
	}
});

setText(1, "");
Editor.SetDrawSwitch(1);
Editor.InsText(R.join("\r\n"));
