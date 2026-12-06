// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 77 步（第 6 次全面对照）：折り返し（指定桁 10・17・40）での各レイアウト行の範囲と、行頭・行末・上下・左右の移動。英文・日本語（禁則）・TAB・全角半角・サロゲート・結合文字・URL・連続空白
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare77）が実行して compare77-mac/macros/ に書く。
// Windows：CI の compare77-windows が windows-macro.ps1 で実行して compare77-windows/macros/ に書く。比べるのは compare77/compare77.py。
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

var TEXTS = [
	["en", "The quick brown fox jumps over the lazy dog, again and again. 0123456789012345 end"],
	["ja", "日本語の文章です。句読点、括弧「かぎ」（まる）が行頭に来ないように禁則処理をする。ちょっとーっゃ。"],
	["tab", "a\tbb\tccc\tdddd\t\t末尾\tx\ty\tzzzzzzzz"],
	["mix", "ａｂｃabc漢字ｶﾀｶﾅﾞ😀🌸éX　Y葛󠄀Z"],
	["url", "see https://example.com/a/very/long/path?query=string&x=1 ok"],
	["sp", "word                    spaces      end"],
	["two", "short\r\n0123456789abcdefghijklmnopqrstuvwxyz\r\nlast line here"]
];
var WIDTHS = [10, 17, 40];

function moves(cmd, n) {
	var a = [];
	for (var i = 0; i < n; i++) {
		var before = caret();
		Editor[cmd]();
		var now = caret();
		if (now == before) break;
		a.push(now);
	}
	return a.join(" ");
}
for (var w = 0; w < WIDTHS.length; w++) {
	for (var t = 0; t < TEXTS.length; t++) {
		var name = TEXTS[t][0] + "@" + WIDTHS[w];
		progress("section " + name);
		setText(TEXTS[t][1]);
		tryPut(name + ".method", function () { Editor.TextWrapMethod(1); return "ok"; });	// 指定桁で折り返す
		tryPut(name + ".wrap", function () { Editor.ChangeWrapColumn(WIDTHS[w]); return Editor.ChangeWrapColumn(0); });
		var rows = 0;
		// レイアウト行の数（GetLineCount(1) は原版でエラーになるので下へ移動して数える）
		tryPut(name + ".rows", function () {
			Editor.GoFileTop();
			rows = 1;
			for (var i = 0; i < 200; i++) {
				var before = caret();
				Editor.Down();
				if (caret() == before) break;
				rows++;
			}
			return rows;
		});
		// 各レイアウト行の行頭・行末（GoLineEnd）
		tryPut(name + ".layout", function () {
			var a = [];
			for (var r = 1; r <= rows; r++) {
				Editor.MoveCursorLayout(r, 1, 0);
				var top = caret();
				Editor.GoLineEnd();
				a.push(top + "-" + caret());
			}
			return a.join(" ");
		});
		// 5 文字目から上下
		tryPut(name + ".down", function () {
			Editor.GoFileTop();
			for (var i = 0; i < 4; i++) Editor.Right();
			return caret() + " " + moves("Down", rows + 1);
		});
		tryPut(name + ".up", function () { return moves("Up", rows + 1); });
		// 右へ一文字ずつ（折り返し位置・サロゲート・結合文字）・左へ
		tryPut(name + ".right", function () { Editor.GoFileTop(); return moves("Right", 120); });
		tryPut(name + ".left", function () { return moves("Left", 120); });
		tryPut(name + ".word", function () { Editor.GoFileTop(); return moves("WordRight", 60); });
		// 1 行目の折り返しの行末で 1 文字入力（折り返し位置の変化）
		tryPut(name + ".insAtWrap", function () {
			Editor.GoFileTop();
			Editor.GoLineEnd();
			Editor.InsText("X");
			return docText() + " @" + caret();
		});
	}
}
Editor.ChangeWrapColumn(120);
finish();
