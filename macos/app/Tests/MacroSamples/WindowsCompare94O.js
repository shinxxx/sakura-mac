// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 94 步（第 14 次全面対照）：アウトライン解析（Outline）で付く「関数リストマーク」の行。
// 原版 CDlgFuncList::SetDocLineFuncList は解析した項目の行（m_nFuncLineCRLF）に印を付け、マクロの GetLineAttribute(行, 4) で読める。
// 第 42 步は言語ごとに 1 つの見本で木（名前・階層）を比べた。ここは言語ごとに書き方の細かいところを増やした見本で「どの行が項目になるか」を比べる。
// 解析は毎回「別の種類のタイプで一度解析 → 目的のタイプで解析」（Outline(0) は開いている種類が同じなら解析し直さないので）。
// 結果は印の付いた行の番号の並び。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare94O）が実行して compare94-mac/macros/ に書く。
// Windows：CI の compare94-windows が windows-macro.ps1 で実行して compare94-windows/macros/ に書く。比べるのは compare94/compare94.py。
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
function tryPut(name, f) {
	try {
		put(name, f());
	} catch (e) {
		put(name, "error=" + e.message);
	}
}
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
	Editor.ChangeType(2);
	setText("");
	Editor.SetDrawSwitch(1);
	Editor.InsText(R.join("\r\n"));
}
// 印の付いた行（GetLineAttribute(行, 4)）
function marks() {
	var n = Editor.GetLineCount(0), a = [];
	for (var i = 1; i <= n; i++) {
		if (Editor.GetLineAttribute(i, 4) == 1) a.push(i);
	}
	return a.length + ":" + a.join(",");
}
// 型 type（ChangeType の引数＝Types の番号 + 1）で解析する。前に別のタイプ（dummy）で一度解析する
function analyze(type) {
	var dummy = type == 15 ? 2 : 15;	// Visual Basic（Types(14)）、VB のときはテキスト
	Editor.ChangeType(dummy);
	Editor.Outline(0);
	Editor.ChangeType(type);
	Editor.Outline(0);
}
function sample(name, type, lines) {
	tryPut("o." + name, function () {
		setText(lines.join("\r\n"));
		analyze(type);
		return marks();
	});
}

var T_TEXT = 2, T_CPP = 3, T_HTML = 4, T_SQL = 5, T_COBOL = 6, T_JAVA = 7, T_ASM = 8, T_AWK = 9, T_TEX = 12, T_PERL = 13, T_PY = 14, T_VB = 15;

Editor.ChangeType(T_TEXT);
Editor.ChangeTabWidth(4);
Editor.SetDrawSwitch(0);

// 1. テキスト（見出し記号）
section("text", function () {
	sample("text.basic", T_TEXT, ["■第一章", "本文", "□節", "　▲字下げ（全角空格）", "  ◆半角空格", "\t◇TAB", "本文■途中", "", "■第二章"]);
	sample("text.digits", T_TEXT, ["１．全角数字", "1. 半角数字", "(1) 半角括弧数字", "(a) 小文字", "(A) 大文字", "(あ) かな", "( ) 空", "(", "（１）全角括弧"]);
	sample("text.circled", T_TEXT, ["①丸数字", "⑳丸二十", "\u24ea丸零", "\u3251丸二十一", "\u32b1丸三十六", "Ⅰローマ", "ⅰ小ローマ", "\u2474括弧1", "\u2488数字点", "\u249c括弧a",
		"\u24b6丸A", "\u24d0丸a", "\u24eb黒丸11", "\u24f5二重丸1", "\u2776黒丸1", "\u2780丸1", "\u278a黒丸SS", "\u24eb黒丸11の後", "\u3220括弧一", "\u3280丸一", "\u32d0丸ア"]);
	sample("text.kanji", T_TEXT, ["一、漢数字", "十", "百は見出し記号にない", "壱", "弐", "参", "伍", "〇", "零", "第1章", "第１節", "※注", "☆星", "★黒星", "§節", "・中黒", "【括弧】", "「かぎ」", "『二重』", "［角］", "[半角角]"]);
	sample("text.notHead", T_TEXT, ["a■", " x■", "", "   ", "\t", "＊", "*", "-", "#", "○", "◎", "●"]);
	sample("text.long", T_TEXT, ["■" + new Array(60).join("長"), "■ab", "■" + new Array(300).join("x")]);
	sample("text.crOnly", T_TEXT, ["■1\r■2\n■3", "本文"]);
	sample("text.empty", T_TEXT, [""]);
	sample("text.onlyHead", T_TEXT, ["■"]);
	sample("text.awk", T_AWK, ["■awk タイプもテキスト", "BEGIN {", "}"]);
});

// 2. C/C++（無題：C/C++ 自動認識）
section("cpp", function () {
	sample("c.basic", T_CPP, [
		"#include <stdio.h>", "static int x;", "int main(void)", "{", "\treturn 0;", "}", "void f(int a,", "       int b)", "{", "}",
		"int g(void);", "struct S { int a; };", "int (*fp)(int);", "/* int h(void) { } */", "// int k(void) { }", "#define M(x) ((x)+1)",
		"#if 0", "int dead(void) { return 0; }", "#endif", "int last(void) { return 1; }"]);
	sample("c.kr", T_CPP, ["int old(a, b)", "int a;", "char *b;", "{", "\treturn a;", "}", "main()", "{", "}"]);
	sample("cpp.class", T_CPP, [
		"namespace N {", "class A {", "public:", "\tA();", "\tvoid m() const { }", "\tvirtual ~A() {}", "\tint operator()(int) { return 0; }", "};", "}",
		"N::A::A() {}", "template <typename T>", "T tf(T v) { return v; }", "struct B : public N::A {", "\tvoid n() override;", "};", "void B::n() {", "}",
		"enum E { E1, E2 };", "union U { int i; };", "auto lam = [](int a) { return a; };", "int main() {", "\tif (1) {", "\t}", "\tfor (;;) { break; }", "}"]);
	sample("cpp.macro", T_CPP, ["#define BEGIN_NS namespace X {", "BEGIN_NS", "int a() { return 1; }", "}", "extern \"C\" {", "int b(void) { return 2; }", "}",
		"#ifdef __cplusplus", "class C { };", "#else", "struct C { };", "#endif", "int c() try { return 0; } catch (...) { return 1; }"]);
	sample("cpp.strings", T_CPP, ["const char *s = \"{ int f() { }\";", "char c = '{';", "int g() {", "\tconst char *t = \"}\";", "}", "int h() { return '}'; }",
		"R\"(int raw() { })\";", "int i() { }"]);
	sample("cpp.nested", T_CPP, ["class Outer {", "\tclass Inner {", "\t\tvoid deep() { }", "\t};", "\tstruct {", "\t\tint anon;", "\t} v;", "\tvoid out() { }", "};",
		"void Outer::Inner::deep2() { }", "int ::global() { return 0; }"]);
});

// 3. C/C++ を拡張子で（.c は C、.cpp は C++、.h は自動認識）
section("cppExt", function () {
	// 大域の宣言（int proto(int a);）・K&R の定義・const の付いた宣言は、C++ では項目になり C では飛ばす（原版 MakeFuncList_C）
	var body = ["class K {", "\tint m();", "};", "int K::m() { return 0; }", "int plain(void)", "{", "\treturn 0;", "}", "struct T { int a; };",
		"int proto(int a);", "int kr(a)", "int a;", "{", "\treturn a;", "}", "int K::cm() const;", "void thr() throw(int);"];
	var ext = ["c", "cpp", "h", "hpp", "cxx"];
	for (var i = 0; i < ext.length; i++) {
		(function (e) {
			tryPut("o.ext." + e, function () {
				setText(body.join("\r\n"));
				Editor.FileSaveAs(OUT + SEP + "o94." + e, 4, 1);
				analyze(T_CPP);	// 保存で決まるタイプによらず C/C++ に一時適用（アウトラインの C・C++ は拡張子で決まる）
				return marks();
			});
		})(ext[i]);
	}
});

// 4. Java
section("java", function () {
	sample("java.basic", T_JAVA, [
		"package p;", "import java.util.*;", "public class A extends B implements C {", "\tprivate int x;", "\tpublic A() {", "\t}", "\tpublic static void main(String[] args) {",
		"\t\tif (x > 0) {", "\t\t}", "\t}", "\t@Override", "\tpublic String toString() { return \"\"; }", "\tabstract void abs();", "\tinterface I {", "\t\tvoid im();", "\t}",
		"\tclass Inner {", "\t\tvoid in() { }", "\t}", "\tenum E { X, Y; void em() { } }", "\t<T> T gen(T t) { return t; }", "\tint[] arr() { return null; }",
		"\tvoid thr() throws Exception {", "\t}", "\tRunnable r = new Runnable() {", "\t\tpublic void run() { }", "\t};", "\tvoid lam() { Runnable q = () -> { }; }", "}",
		"/* class Comment { void c() { } } */", "// void line() { }", "record Rec(int a) { }", "class Last { }"]);
});

// 5. Python
section("python", function () {
	sample("py.basic", T_PY, [
		"import os", "def f(a, b):", "    return a", "", "class C(object):", "    def m(self):", "        def inner():", "            pass", "        return 1",
		"    @property", "    def p(self): return 2", "    async def am(self):", "        pass", "async def af():", "    pass", "def  spaced  ( x ):", "    pass",
		"\"\"\"", "def in_string():", "\"\"\"", "'''", "class InString:", "'''", "# def comment():", "x = 'def nope():'", "def multi(a,", "          b):", "    pass",
		"if True:", "    def cond(): pass", "class D: pass", "def\ttab(): pass", "def 日本語(): pass", "lambda: 0", "def", "class"]);
	sample("py.cont", T_PY, ["x = [", "def no():", "]", "y = 1 + \\", "def no2(): pass", "def yes(): pass", "s = \"\"\"a", "class No: pass", "b\"\"\"", "class Yes: pass",
		"r'''", "def no3(): pass", "'''", "def yes2(): pass"]);
});

// 6. Perl
section("perl", function () {
	sample("perl.basic", T_PERL, [
		"#!/usr/bin/perl", "package Foo;", "use strict;", "sub new {", "    my $c = shift;", "}", "sub  spaced {", "}", "sub\ttab { }", "  sub indented { }",
		"# sub comment { }", "my $s = 'sub nope { }';", "sub with_proto($$) { }", "sub Foo::Bar::q { }", "sub", "sub {", "subroutine();", "package Bar::Baz;", "sub baz { }",
		"__END__", "sub after_end { }", "=pod", "sub in_pod { }", "=cut"]);
});

// 7. Visual Basic
section("vb", function () {
	sample("vb.basic", T_VB, [
		"Option Explicit", "Public Sub Main()", "End Sub", "Private Function F(ByVal a As Integer) As Integer", "End Function", "Sub NoScope()", "End Sub",
		"Public Property Get P() As Long", "End Property", "Property Let P(v As Long)", "End Property", "Friend Property Set Q(o As Object)", "End Property",
		"Declare Function GetTickCount Lib \"kernel32\" () As Long", "Private Declare Sub Sleep Lib \"kernel32\" (ByVal ms As Long)", "' Sub Comment()", "Rem Sub Rem()",
		"Static Sub St()", "End Sub", "Public Static Function SF()", "End Function", "Class Cls", "  Public Sub Method()", "  End Sub", "End Class", "Module Md", "End Module",
		"Public Event Ev()", "Private Type T", "End Type", "Enum En", "End Enum", "Sub Under _", "  ()", "End Sub", "sub lower()", "end sub", "Exit Sub", "Call Sub1()",
		"Public Shared Function Sh() As Integer", "End Function", "Protected Overrides Sub Ov()", "End Sub", "Interface IFace", "End Interface", "Structure St2", "End Structure"]);
});

// 8. PL/SQL
section("plsql", function () {
	sample("sql.basic", T_SQL, [
		"CREATE OR REPLACE PACKAGE pkg IS", "  PROCEDURE p1(a NUMBER);", "  FUNCTION f1 RETURN NUMBER;", "END pkg;", "/", "CREATE OR REPLACE PACKAGE BODY pkg IS",
		"  PROCEDURE p1(a NUMBER) IS", "  BEGIN", "    NULL;", "  END p1;", "  FUNCTION f1 RETURN NUMBER IS", "  BEGIN", "    RETURN 1;", "  END;", "END pkg;", "/",
		"create procedure lower_p as", "begin", "  null;", "end;", "/", "-- PROCEDURE comment IS", "/* FUNCTION block IS */", "CREATE FUNCTION",
		"  split_name", "  RETURN NUMBER", "IS", "BEGIN", "  RETURN 0;", "END;", "/", "DECLARE", "  PROCEDURE local_p IS BEGIN NULL; END;", "BEGIN", "  NULL;", "END;", "/",
		"SELECT 'PROCEDURE x IS' FROM dual;", "CREATE TRIGGER trg BEFORE INSERT ON t BEGIN NULL; END;", "/"]);
});

// 9. COBOL
section("cobol", function () {
	sample("cobol.basic", T_COBOL, [
		"000100 IDENTIFICATION DIVISION.", "000200 PROGRAM-ID. SAMPLE.", "000300 ENVIRONMENT DIVISION.", "000400 DATA DIVISION.", "000500 WORKING-STORAGE SECTION.",
		"000600 01  WS-A PIC X.", "000700 PROCEDURE DIVISION.", "000800 MAIN-PARA.", "000900     DISPLAY 'X'.", "001000     PERFORM SUB-PARA.", "001100 SUB-PARA.",
		"001200     EXIT.", "001300*COMMENT-PARA.", "001400 MY-SECTION SECTION.", "001500 PARA-IN-SEC.", "001600     STOP RUN.", "      NO-SEQ-PARA.", "short",
		"001700  B-AREA-PARA.", "001800 LOWER-para.", "001900 日本語-PARA.", "002000 END PROGRAM SAMPLE."]);
});

// 10. アセンブラ
section("asm", function () {
	sample("asm.basic", T_ASM, [
		"\t.model small", "start:", "\tmov ax, bx", "main proc", "\tret", "main endp", "sub1 PROC near", "sub1 ENDP", "label2:\tnop", "\tjmp start ; comment: here",
		"; commented: label", "x:", "a:b", "str: db \"x:\"", "q: db 'a'", "\\esc: nop", "  indented:", "Long_Label_Name_1234:", "proc", "name proc"]);
});

// 11. HTML
section("html", function () {
	sample("html.basic", T_HTML, [
		"<!DOCTYPE html>", "<html>", "<head>", "<title>T</title>", "</head>", "<body>", "<h1>Head 1</h1>", "<p>text</p>", "<h2 class=\"x\">Head 2</h2>",
		"<H3>UPPER</H3>", "<div>", "  <h4>in div</h4>", "</div>", "<!-- <h1>comment</h1> -->", "<h5>multi", "line</h5>", "<h6></h6>", "<h7>no</h7>", "<hr>",
		"<table><tr><td>cell</td></tr></table>", "<ul><li>item</li></ul>", "<script>var h1 = '<h1>s</h1>';</script>", "<h1>a</h1><h2>b</h2>", "</body>", "</html>"]);
});

// 12. TeX
section("tex", function () {
	sample("tex.basic", T_TEX, [
		"\\documentclass{article}", "\\begin{document}", "\\part{P}", "\\chapter{C}", "\\section{S1}", "text", "\\subsection{SS}", "\\subsubsection{SSS}",
		"\\paragraph{Pa}", "\\subparagraph{SPa}", "\\section*{Star}", "% \\section{comment}", "\\section[short]{Long}", "  \\section{indented}",
		"text \\section{middle}", "\\section", "{Next line}", "\\appendix", "\\section{App}", "\\begin{figure}", "\\caption{Cap}", "\\end{figure}", "\\end{document}"]);
});

finish();
