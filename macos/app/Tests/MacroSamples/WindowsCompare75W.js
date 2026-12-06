// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 75 步（第 5 次全面对照）：単語の区切り（WordRight・WordLeft・SelectWord・単語の削除）と括弧の対応（BracketPair）を、日本語の混じった文書で比べる。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare75）が実行して compare75-mac/macros/ に書く。
// Windows：CI の compare75-windows が windows-macro.ps1 で実行して compare75-windows/macros/ に書く。比べるのは compare75/compare75.py。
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
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return esc(a.join(""));
}
function lineText(n) {
	return esc(String(Editor.GetLineStr(n)).replace(/[\r\n]+$/, ""));
}
function call(f, args) {
	if (args === undefined) args = [];
	if (args.length == 0) Editor[f]();
	else if (args.length == 1) Editor[f](args[0]);
	else if (args.length == 2) Editor[f](args[0], args[1]);
	else Editor[f](args[0], args[1], args[2]);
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
Editor.ChangeType(2);	// テキスト（Types(1)）
Editor.ChangeTabWidth(4);
Editor.SetDrawSwitch(0);

var LINES = [
	"abc_def ghi123 \u65E5\u672C\u8A9E\u30C6\u30AD\u30B9\u30C8\u3067\u3059\u3002\u30AB\u30BF\u30AB\u30CAABC\uFF11\uFF12\uFF13\uFF71\uFF72\uFF73\u3000\u5168\u89D2\u3000foo.bar(baz) x+=y; \"str\" 'c' -1.5e3 $var @at #hash",
	"\u6F22\u5B57\u3072\u3089\u304C\u306A\u30AB\u30BF\u30AB\u30CA\uFF76\uFF80\uFF76\uFF85\uFF21\uFF22\uFF23abc\uFF11\uFF12\uFF13123\u3001\u3002\uFF01\uFF1F\u30FC\u301C\u3005\u3006\u30F6\u309D",
	"  \u0009indent  trailing\u0009 ",
	"(a[b{c}d]e) \u300C\u304B\u304E\u300D\u300E\u4E8C\u91CD\u300F\u3010\u9685\u3011\uFF08\u5168\u89D2\uFF09<ang> \uFF62\u534A\u89D2\uFF63 \u3014\u4E80\u3015\uFF3B\u5927\uFF3D\uFF5B\u6CE2\uFF5D\u3008\u5C71\u3009\u300A\u4E8C\u5C71\u300B",
	"((()) unbalanced ) ]",
	"",
	"end"
];
function reset() { setText(LINES.join("\r\n")); }

// 行頭から WordRight を繰り返したキャレットの列、行末から WordLeft
section("単語移動", function () {
	for (var l = 1; l <= LINES.length; l++) {
		reset();
		Editor.MoveCursor(l, 1, 0);
		var a = [];
		for (var k = 0; k < 60; k++) {
			var before = caret();
			Editor.WordRight();
			a.push(Editor.ExpandParameter("$y") == l ? Editor.ExpandParameter("$x") : caret());
			if (caret() == before || Editor.ExpandParameter("$y") != l) break;
		}
		put("WordRight." + l, a.join(","));
		Editor.MoveCursor(l, LINES[l - 1].length + 1, 0);
		a = [];
		for (var k2 = 0; k2 < 60; k2++) {
			var before2 = caret();
			Editor.WordLeft();
			a.push(Editor.ExpandParameter("$y") == l ? Editor.ExpandParameter("$x") : caret());
			if (caret() == before2 || Editor.ExpandParameter("$y") != l) break;
		}
		put("WordLeft." + l, a.join(","));
		// 選択しながら（WordRight_Sel）2 回
		Editor.MoveCursor(l, 1, 0);
		tryPut("WordRight_Sel." + l, function () { Editor.WordRight_Sel(); Editor.WordRight_Sel(); return caret() + " " + sel() + " " + esc(Editor.GetSelectedString(0)); });
	}
});

// 各桁で SelectWord（ダブルクリックと同じ）した文字
section("単語選択", function () {
	for (var l = 1; l <= 3; l++) {
		reset();
		var a = [];
		for (var c = 1; c <= LINES[l - 1].length + 1; c++) {
			Editor.CancelMode();
			Editor.MoveCursor(l, c, 0);
			try { Editor.SelectWord(); a.push(c + ":" + esc(Editor.GetSelectedString(0))); } catch (e) { a.push(c + ":error"); }
		}
		put("SelectWord." + l, a.join(" "));
	}
});

// 単語の削除（WordDeleteToEnd・WordDeleteToStart・WordCut・WordDelete）
section("単語削除", function () {
	var F = ["WordDeleteToEnd", "WordDeleteToStart", "WordCut", "WordDelete"];
	var at = [[1, 1], [1, 5], [1, 9], [1, 16], [1, 22], [1, 34], [2, 3], [2, 9], [2, 20], [3, 1], [3, 7], [3, 18]];
	for (var f = 0; f < F.length; f++) {
		for (var i = 0; i < at.length; i++) {
			reset();
			Editor.MoveCursor(at[i][0], at[i][1], 0);
			tryPut(F[f] + "@" + at[i][0] + ":" + at[i][1], function () { call(F[f]); return lineText(at[i][0]) + " @" + caret(); });
		}
	}
});

// 括弧の上（と直後）で BracketPair
section("括弧", function () {
	var open = "([{「『【（<｢〔［｛〈《)]}」』】）>｣〕］｝〉》";
	for (var l = 4; l <= 5; l++) {
		var s = LINES[l - 1];
		for (var c = 1; c <= s.length; c++) {
			if (open.indexOf(s.charAt(c - 1)) < 0) continue;
			reset();
			Editor.MoveCursor(l, c, 0);
			tryPut("BracketPair@" + l + ":" + c, function () { Editor.BracketPair(); return caret(); });
			reset();
			Editor.MoveCursor(l, c + 1, 0);
			tryPut("BracketPair@" + l + ":" + c + "+1", function () { Editor.BracketPair(); return caret(); });
		}
	}
});

finish();
