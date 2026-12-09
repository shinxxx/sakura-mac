// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 96 步（第 15 次全面対照）：対括弧の検索（BracketPair）の細かいところ。
// 原版 Command_BRACKETPAIR → CEditView::SearchBracket（mode 3：表示領域外も調べる・前の文字も調べる）。キャレットの文字が括弧なら
// それから、違えばキャレットの直前の文字（1 単位の文字だけ）から探す。括弧は半角 5 種・全角 13 種（g_aKakkos）。
// 同じ種類の括弧だけを数え、サロゲートペアの文字は飛ばす。改行・TAB・折り返し・行をまたぐ・画面の外・閉じていない括弧・最後の行。
// それぞれキャレットの位置から 1 回・2 回実行したキャレットを記録する。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare96B）が実行して compare96-mac/macros/ に書く。
// Windows：CI の compare96-windows が windows-macro.ps1 で実行して compare96-windows/macros/ に書く。比べるのは compare96/compare96.py。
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
function esc(s) {
	return String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>");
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
function at(line, col) {
	Editor.CancelMode();
	Editor.MoveCursor(line, col, 0);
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
	Editor.ChangeWrapColumn(120);
	setText("");
	Editor.SetDrawSwitch(1);
	Editor.InsText(R.join("\r\n"));
}
Editor.ChangeType(2);	// テキスト（Types(1)）
Editor.ChangeTabWidth(4);
Editor.ChangeWrapColumn(120);
Editor.SetDrawSwitch(0);

// [名前, 文書, 行, 桁]（桁はキャレットを置く論理の桁、MoveCursor の桁）
var CASES = [
	["simple.open", "x(abc)y", 1, 2],
	["simple.close", "x(abc)y", 1, 6],
	["simple.afterClose", "x(abc)y", 1, 7],
	["simple.afterOpen", "x(abc)y", 1, 3],
	["simple.inside", "x(abc)y", 1, 4],
	["simple.lineTop", "(abc)", 1, 1],
	["simple.lineEnd", "(abc)", 1, 6],
	["noBracket", "abc def", 1, 3],
	["noBracket.top", "abc", 1, 1],
	["nested.outer", "((a)(b))", 1, 1],
	["nested.inner1", "((a)(b))", 1, 2],
	["nested.inner2close", "((a)(b))", 1, 7],
	["nested.outerClose", "((a)(b))", 1, 8],
	["nested.afterAll", "((a)(b))", 1, 9],
	["nested.between", "((a)(b))", 1, 5],
	["mixed.paren", "([)]", 1, 1],
	["mixed.square", "([)]", 1, 2],
	["mixed.closeParen", "([)]", 1, 3],
	["mixed.closeSquare", "([)]", 1, 4],
	["unclosed.open", "(abc", 1, 1],
	["unclosed.close", "abc)", 1, 4],
	["unclosed.after", "abc)", 1, 5],
	["both.curAndPrev", "()(x)", 1, 2],
	["both.closeThenOpen", ")(x)", 1, 2],
	["tab.before", "\t(a)", 1, 2],
	["tab.inside", "(\ta\t)", 1, 1],
	["tab.closeBack", "(\ta\t)", 1, 5],
	["zen.inside", "（あいう）", 1, 1],
	["zen.close", "（あいう）", 1, 5],
	["zen.afterClose", "（あいう）", 1, 6],
	["zen.mixHan", "(（)）", 1, 1],
	["zen.mixZen", "(（)）", 1, 2],
	["surrogate.inside", "(𠮷)", 1, 1],
	["surrogate.back", "(𠮷)", 1, 4],
	["surrogate.afterSur", "𠮷(a)", 1, 3],
	["surrogate.prevSur", "(a𠮷", 1, 5],
	["multi.fwd", "a(\r\nb\r\nc)", 1, 2],
	["multi.back", "a(\r\nb\r\nc)", 3, 2],
	["multi.afterBack", "a(\r\nb\r\nc)", 3, 3],
	["multi.emptyLines", "{\r\n\r\n\r\n}", 1, 1],
	["multi.emptyBack", "{\r\n\r\n\r\n}", 4, 1],
	["eol.openAtEnd", "abc(\r\n)", 1, 4],
	["eol.afterOpenEnd", "abc(\r\n)", 1, 5],
	["eol.closeAtEndCRLF", "(\r\nabc)\r\nx", 2, 5],
	["eol.lf", "(\nabc)\ny", 2, 4],
	["eol.lastNoEol", "x\r\n(a)", 2, 4],
	["eof.line", "(a)\r\n", 2, 1],
	["string", "f(\"(\", ')')", 1, 2],
	["comment", "a( /* ) */ b)", 1, 2]
];
// 全部の括弧の種類（開き・閉じ）
var PAIRS = [["(", ")"], ["[", "]"], ["{", "}"], ["<", ">"], ["｢", "｣"],
	["【", "】"], ["『", "』"], ["「", "」"], ["＜", "＞"], ["≪", "≫"], ["《", "》"],
	["（", "）"], ["〈", "〉"], ["｛", "｝"], ["〔", "〕"], ["［", "］"], ["“", "”"], ["〝", "〟"],
	// 括弧ではない（g_aKakkos にない）
	["〖", "〗"], ["‘", "’"], ["«", "»"], ["「", "｣"]];
for (var p = 0; p < PAIRS.length; p++) {
	var t = "x" + PAIRS[p][0] + "a" + PAIRS[p][0] + "b" + PAIRS[p][1] + PAIRS[p][1] + "y";
	CASES.push(["kind" + p + ".open", t, 1, 2]);
	CASES.push(["kind" + p + ".close", t, 1, 7]);
	CASES.push(["kind" + p + ".after", t, 1, 8]);
}

function run(name, text, line, col) {
	tryPut(name, function () {
		setText(text);
		at(line, col);
		var a = caret();
		Editor.BracketPair();
		var b = caret();
		Editor.BracketPair();
		return a + " -> " + b + " -> " + caret() + " " + sel();
	});
}

section("cases", function () {
	for (var i = 0; i < CASES.length; i++) run(CASES[i][0], CASES[i][1], CASES[i][2], CASES[i][3]);
});

// 画面の外まで（mode の bit0＝1：表示領域外も調べる）。300 行離れた対
section("far", function () {
	var a = ["begin {"];
	for (var i = 0; i < 300; i++) a.push("  line " + i + (i % 7 == 0 ? " (x)" : ""));
	a.push("} end");
	var T = a.join("\r\n");
	run("far.fwd", T, 1, 7);
	run("far.back", T, 302, 1);
	tryPut("far.viewTop", function () {
		setText(T); at(1, 7); Editor.BracketPair(); return caret() + " top=" + Editor.GetViewTop();
	});
});

// 折り返し（10 桁）：括弧が折り返しの 2 段目以降にある
section("wrap", function () {
	var T = "abcdefgh(ijklmnopqrstuvwxyz)0123\r\n[aaaaaaaaaaaaaaaaaaaaaaaaaaaa]";
	Editor.ChangeWrapColumn(10);
	run("wrap.fwd", T, 1, 9);
	run("wrap.back", T, 1, 28);
	run("wrap.after", T, 1, 29);
	run("wrap.line2", T, 2, 1);
	run("wrap.line2back", T, 2, 30);
	Editor.ChangeWrapColumn(120);
});

// C/C++ のタイプでも文字列・コメントは区別しない
section("cpp", function () {
	Editor.ChangeType(3);
	run("cpp.string", "f(\"(\", ')');", 1, 2);
	run("cpp.comment", "g( // )\r\n  x)", 1, 2);
	Editor.ChangeType(2);
});

// 上書きモード・選択中（ロックしない選択は解除）
section("misc", function () {
	tryPut("overwrite", function () {
		setText("x(abc)y"); at(1, 2); Editor.ChgmodINS(); Editor.BracketPair(); var a = caret() + " ins=" + Editor.IsInsMode(); Editor.ChgmodINS(); return a;
	});
	tryPut("selection", function () {
		setText("x(abc)y"); at(1, 1); Editor.MoveCursor(1, 2, 1); Editor.BracketPair(); return state();
	});
	tryPut("selectAll", function () {
		setText("(abc)\r\nxyz"); Editor.SelectAll(); Editor.BracketPair(); return state();
	});
	tryPut("empty", function () { setText(""); Editor.BracketPair(); return state(); });
});

finish();
