// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 106 步（第 21 次全面対照）：文字ごとの単語の区切りを比べる（原版 CWordParse::WhatKindOfChar・WhatKindOfTwoChars）。
// 対象の文字 c（ASCII・Latin-1・ラテン拡張・ギリシャ・キリル・記号・CJK の記号・ひらがな・カタカナ・半角／全角形・漢字・
// 結合文字・ゼロ幅の字・サロゲートペア）1 字ずつに、いろいろな種類の字と並べた 1 行
//   c c a c あ c 漢 c ア c ｱ c １ c (空白) c (TAB) c _ c ー c
// を作り、
//   del: 行の頭から WordDeleteToEnd（単語の右端まで削除＝WordRight の区切り）をくり返したときの、残った行の長さ（UTF-16）
//   bs : 行の末から WordDeleteToStart（単語の左端まで削除＝WordLeft の区切り）をくり返したときの、残った行の長さ
//   sel: 2 字目（c）で SelectWord（現在位置の単語選択）したときの選択の文字列（16 進）
// を「w.<16 進>」に書く。桁は幅の違い（あいまい幅）に左右されないように文字の数で数える。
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
function hex4(c) {
	var h = c.toString(16).toUpperCase();
	while (h.length < 4) h = "0" + h;
	return h;
}
// 文字列を UTF-16 の 16 進で（空は「-」）
function hexs(s) {
	s = String(s);
	if (s.length == 0) return "-";
	var a = [];
	for (var i = 0; i < s.length; i++) a.push(hex4(s.charCodeAt(i)));
	return a.join(" ");
}
function setText(text) {
	Editor.CancelMode();
	Editor.ChangeType(2);
	Editor.SelectAll();
	Editor.Delete();
	if (text != "") Editor.InsText(text);
	Editor.GoFileTop();
	Editor.CancelMode();
}
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return a.join("");
}
function caret() {
	return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
}
function sel() {
	var t = Editor.IsTextSelected();
	if (t == 0) return "nosel";
	return "sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + Editor.GetSelectColmFrom() + "-" + Editor.GetSelectLineTo() + ":" + Editor.GetSelectColmTo() + ")";
}
function run(cmd) {
	Editor[cmd]();
}

// ----- 対象の文字 -----
var RANGES = [
	[0x21, 0x7E], [0xA0, 0xFF], [0x100, 0x17F], [0x300, 0x30F], [0x391, 0x3C9], [0x400, 0x45F],
	[0x2000, 0x200F], [0x2010, 0x2027], [0x2030, 0x203E], [0x2190, 0x2193], [0x2212, 0x2212], [0x2460, 0x2473], [0x2160, 0x216F],
	[0x3000, 0x303F], [0x3041, 0x309F], [0x30A0, 0x30FF], [0x31F0, 0x31FF], [0x3300, 0x3303],
	[0x4E00, 0x4E0F], [0x9FA0, 0x9FA5], [0xF900, 0xF903], [0xFEFF, 0xFEFF],
	[0xFF01, 0xFF9F], [0xFFE0, 0xFFEE]
];
var CHARS = [];
for (var r = 0; r < RANGES.length; r++) {
	for (var c = RANGES[r][0]; c <= RANGES[r][1]; c++) CHARS.push(String.fromCharCode(c));
}
// サロゲートペア（𠮷・😀・𩸽）
CHARS.push("\uD842\uDFB7", "\uD83D\uDE00", "\uD867\uDE3D");
var OTHERS = ["a", "\u3042", "\u6F22", "\u30A2", "\uFF71", "\uFF11", " ", "\t", "_", "\u30FC"];

function lineLen() {
	return String(Editor.GetLineStr(1)).replace(/[\r\n]+$/, "").length;
}
// くり返して長さの並びを返す（変わらなくなったら・40 回で止める）
function repeat(cmd) {
	var a = [];
	var prev = lineLen();
	for (var k = 0; k < 40 && prev > 0; k++) {
		run(cmd);
		var n = lineLen();
		if (n == prev) { a.push("stop"); break; }
		a.push(n);
		prev = n;
	}
	return a.join(",");
}

section("words", function () {
	for (var i = 0; i < CHARS.length; i++) {
		var c = CHARS[i];
		var name = "w." + hexs(c).replace(/ /g, "+");
		try {
			var parts = [c, c];
			for (var k = 0; k < OTHERS.length; k++) parts.push(OTHERS[k], c);
			var line = parts.join("");
			setText(line);
			Editor.GoFileTop();
			var del = repeat("WordDeleteToEnd");
			setText(line);
			Editor.GoFileEnd();
			var bs = repeat("WordDeleteToStart");
			setText(line);
			Editor.GoFileTop();
			Editor.Right();
			Editor.SelectWord();
			var s = Editor.IsTextSelected() ? hexs(Editor.GetSelectedString(0)).replace(/ /g, "") : "nosel";
			put(name, "del=" + del + " bs=" + bs + " sel=" + s);
		} catch (e) {
			put(name, "error=" + e.message);
		}
	}
});

setText("");
Editor.InsText(R.join("\r\n"));
