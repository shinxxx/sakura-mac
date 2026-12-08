// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 94 步（第 14 次全面対照）：アウトライン解析（Outline）で付く「関数リストマーク」の行（既定のタイプにない解析方法・見出し記号の変更）。
// 頭の SAKURA-INI でタイプの「アウトライン解析方法」（nDefaultOutline）を変える：awk＝階層付きテキスト（WZ）、MS-DOS バッチ＝Erlang、
// Pascal＝XML、リッチテキスト＝C、設定ファイル＝C++。共通設定の見出し記号（szMidashiKigou）も変える。
// SAKURA-INI: Types(8)	nDefaultOutline	9
// SAKURA-INI: Types(9)	nDefaultOutline	14
// SAKURA-INI: Types(10)	nDefaultOutline	15
// SAKURA-INI: Types(15)	nDefaultOutline	0
// SAKURA-INI: Types(16)	nDefaultOutline	16
// SAKURA-INI: Common	szMidashiKigou	#＃>■a
// 原版 CDlgFuncList::SetDocLineFuncList は解析した項目の行（m_nFuncLineCRLF）に印を付け、マクロの GetLineAttribute(行, 4) で読める。
// 第 42 步は言語ごとに 1 つの見本で木（名前・階層）を比べた。ここは言語ごとに書き方の細かいところを増やした見本で「どの行が項目になるか」を比べる。
// 解析は毎回「別の種類のタイプで一度解析 → 目的のタイプで解析」（Outline(0) は開いている種類が同じなら解析し直さないので）。
// 結果は印の付いた行の番号の並び。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare94X）が実行して compare94-mac/macros/ に書く。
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

var T_TEXT = 2;

Editor.ChangeType(T_TEXT);
Editor.ChangeTabWidth(4);
Editor.SetDrawSwitch(0);

var T_WZ = 9, T_ERL = 10, T_XML = 11, T_C = 16, T_CPPONLY = 17;

// 1. 見出し記号を「#＃>■a」に変えたテキスト
section("midashi", function () {
	sample("text.custom", T_TEXT, ["# 半角シャープ", "＃全角", "> 引用", "■四角", "a 英字", "abc", "A 大文字", "□もう見出しでない", "１．数字も", "(1) 括弧は残る？", "第1章", "  # 字下げ"]);
});

// 2. 階層付きテキスト（WZ）：行頭の「.」の数が階層
section("wz", function () {
	sample("wz.basic", T_WZ, [".第一", "本文", "..第一の一", "...第一の一の一", ".第二", " .字下げ", "．全角", "..", ".", "....深い", "本文.途中", "\t.TAB"]);
	sample("wz.only", T_WZ, ["本文だけ", "見出しなし"]);
});

// 3. Erlang
section("erlang", function () {
	sample("erl.basic", T_ERL, [
		"-module(m).", "-export([f/1, g/0]).", "f(0) ->", "    zero;", "f(N) when N > 0 ->", "    N.", "g() -> ok.", "% h() -> comment.", "'quoted atom'(X) -> X.",
		"  indented() -> no.", "h(A,", "  B) -> A + B.", "i() ->", "    fun(X) -> X end.", "j(\"str(\") -> s.", "-record(r, {a}).", "k(#r{a = A}) -> A.", "Upper() -> var.",
		"l() -> case 1 of 1 -> a end."]);
});

// 4. XML（HTML の解析と同じ関数で bXml）
section("xml", function () {
	sample("xml.basic", T_XML, [
		"<?xml version=\"1.0\"?>", "<root>", "  <a id=\"1\">", "    <b/>", "    <c>text</c>", "  </a>", "  <!-- <d/> -->", "  <e><f><g/></f></e>", "  <h", "    attr=\"x\">",
		"  </h>", "  <![CDATA[<i/>]]>", "  <ns:j/>", "  <k>multi", "  line</k>", "</root>"]);
});

// 5. C（.c と同じ）・C++ だけ
section("cOnly", function () {
	var body = ["class K {", "\tint m();", "};", "int K::m() { return 0; }", "int plain(void)", "{", "\treturn 0;", "}", "struct T { int a; };", "namespace N { void n() { } }",
		"int proto(int a);", "int kr(a)", "int a;", "{", "\treturn a;", "}", "int K::cm() const;", "void thr() throw(int);"];	// 大域の宣言・K&R・const 付きの宣言は C と C++ で違う
	sample("c.only", T_C, body);
	sample("cpp.only", T_CPPONLY, body);
});

finish();
