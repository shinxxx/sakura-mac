// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 100 步（第 17 次全面対照）：特別な文字の上での編集と移動。
// サロゲートペア（😀・𠮷）・異体字セレクタ（葛󠄀 U+E0100・❤️ U+FE0F）・結合文字（か゚・é＝e+U+0301）・ZWJ の絵文字（👨‍👩‍👧）・国旗（🇯🇵）・
// 半角カナの濁点（ｶﾞ）・制御文字（U+0001）・幅のない文字（U+200B・U+FEFF）・TAB の混じった行、改行コードの混じった文書（CR・LF・CRLF）で、
// 論理桁 1〜行末＋1（UTF-16 の単位。サロゲートの間も）に MoveCursor して、着いた位置・Delete・DeleteBack・Right・Left・Right_Sel（選んだ文字）・
// SelectWord・上書きモードの Char(x)・InsText(|) の結果（全文・キャレット）を書く。
// 第 77 步は折り返しとキャレット移動（全角半角の混じり・結合文字・IVS を一部）を比べた。今回は 1 桁ずつ全部の編集を比べる。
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
// 見えない文字・サロゲート・結合文字などは <U+XXXX> で書く（両方で同じ形になるように）
function esc(s) {
	s = String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>")
		.replace(/　/g, "<ZSP>");
	var o = "";
	for (var i = 0; i < s.length; i++) {
		var c = s.charCodeAt(i);
		if (c < 0x20 || c == 0x7F || (c >= 0x80 && c < 0xA0) || (c >= 0x0300 && c < 0x0370) || (c >= 0x2000 && c < 0x2070)
			|| (c >= 0xD800 && c < 0xE000) || (c >= 0xFE00 && c < 0xFE10) || c == 0xFEFF || c == 0x3099 || c == 0x309A || c == 0xFFFD)
			o += "<U+" + hex4(c) + ">";
		else
			o += s.charAt(i);
	}
	return o;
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
function setRaw(text) {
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
	Editor.ChangeTabWidth(4);
	Editor.ChangeType(2);
	setRaw("");
	Editor.SetDrawSwitch(1);
	Editor.InsText(R.join("\r\n"));
}

// [名前, 文書（改行コードはそのまま）, 調べる行の数]
var S = [
	["sur", "a😀b𠮷c\r\nEND", 1],
	["ivs", "葛󠄀x葛y\r\nEND", 1],
	["comb", "か゚éx\r\nEND", 1],
	["zwj", "👨‍👩‍👧y\r\nEND", 1],
	["flag", "🇯🇵z\r\nEND", 1],
	["vs16", "❤️w❤v\r\nEND", 1],
	["kana", "ｶﾞｷﾟq\r\nEND", 1],
	["ctrl", "a\u0001b​c﻿d\r\nEND", 1],
	["tab", "\t😀\tあ\r\nEND", 1],
	["eol", "ab\rcd\nef\r\ngh", 4]
];
// 各位置での操作
var OPS = [
	["del", function () { Editor.Delete(); }],
	["bs", function () { Editor.DeleteBack(); }],
	["right", function () { Editor.Right(); }],
	["left", function () { Editor.Left(); }],
	["rsel", function () { Editor.Right_Sel(); return esc(Editor.GetSelectedString(0)); }],
	["word", function () { Editor.SelectWord(); return esc(Editor.GetSelectedString(0)); }],
	["ovr", function () { Editor.ChgmodINS(); Editor.Char(120); Editor.ChgmodINS(); }],
	["ins", function () { Editor.InsText("|"); }],
	["cr", function () { Editor.Char(13); }]
];

Editor.SetDrawSwitch(0);
Editor.ChangeType(2);
Editor.ChangeWrapColumn(120);
Editor.ChangeTabWidth(4);
section("chars", function () {
	for (var i = 0; i < S.length; i++) {
		var s = S[i];
		progress(s[0]);
		setRaw(s[1]);
		var lines = [];
		for (var l = 1; l <= s[2]; l++) lines.push(Editor.GetLineStr(l).replace(/[\r\n]+$/, ""));
		put(s[0] + ".text", docText());
		for (l = 1; l <= s[2]; l++) {
			for (var x = 1; x <= lines[l - 1].length + 1; x++) {
				var key = s[0] + "." + l + ":" + x;
				try {
					setRaw(s[1]);
					Editor.MoveCursor(l, x, 0);
					put(key + ".pos", caret());
				} catch (e) {
					put(key + ".pos", "error=" + e.message);
				}
				for (var k = 0; k < OPS.length; k++) {
					try {
						setRaw(s[1]);
						Editor.MoveCursor(l, x, 0);
						var r = OPS[k][1]();
						put(key + "." + OPS[k][0], (r === undefined ? "" : "[" + r + "] ") + docText() + " @" + caret() + " " + sel());
					} catch (e) {
						put(key + "." + OPS[k][0], "error=" + e.message);
					}
					if (!Editor.IsInsMode()) Editor.ChgmodINS();
				}
			}
		}
	}
});

finish();
