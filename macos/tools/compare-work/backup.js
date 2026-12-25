// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// バックアップの対照（第 8 次の全面重測）：保存のときに作るバックアップの名前・世代・中身を、
// Windows 版（公式の sakura.exe v2.4.3）と Mac 版で比べる。make_work.py が作る（手で直さない）。JScript（ES3）で書く。
var SEED = %SEED%;
var R = [];
var S = SEED;
function rnd(n) { S = (S * 16807) % 2147483647; return S % n; }
function pick(a) { return a[rnd(a.length)]; }
function hex4(c) {
	var h = c.toString(16).toUpperCase();
	while (h.length < 4) h = "0" + h;
	return h;
}
function esc(s) {
	s = String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>").replace(/　/g, "<ZSP>");
	var o = "";
	for (var i = 0; i < s.length; i++) {
		var c = s.charCodeAt(i);
		if (c < 0x20 || c == 0x7F || (c >= 0x80 && c < 0xA0) || (c >= 0x2000 && c < 0x2070) || (c >= 0xD800 && c < 0xE000) || c == 0xFFFD) o += "<U+" + hex4(c) + ">";
		else o += s.charAt(i);
	}
	return o;
}
// 名前ごとに「新しく保存 → 何回か書き足して保存」。できたファイルの名前と中身は外から一覧にして比べる（make_work.py list）
var OUT = "%OUT%", SEP = OUT.indexOf("\\") >= 0 ? "\\" : "/";
var NAMES = ["a.txt", "noext", ".dot", "a.b.c", "日本語.txt", "sp ace.txt", "x.tar.gz", "p$1.txt", "q%d.txt", "UP.TXT", "k[1].c"], SAVES = %SAVES%;
Editor.SetDrawSwitch(0);
function put(name, text) { Editor.SelectAll(); Editor.Delete(); Editor.InsText(text); Editor.FileSaveAs(OUT + SEP + name, 4, 1); }
var PRE = %PRE%;
for (var i = 0; i < PRE.length; i++) put(PRE[i], "old " + PRE[i]);
for (var i = 0; i < NAMES.length; i++) {
	put(NAMES[i], NAMES[i] + " 1");
	for (var k = 2; k <= SAVES + 1; k++) { Editor.GoFileEnd(); Editor.InsText("," + k); Editor.FileSave(); }
	R.push(NAMES[i] + " modified=" + Editor.ExpandParameter("${M?1$:0$}"));
}
// 既にあるほかのファイルへ「名前を付けて保存」：上書きされる側のバックアップができる
put("other.txt", "other 1");
put("own.txt", "own 1");
Editor.FileSaveAs(OUT + SEP + "other.txt", 4, 1);
put("result-dummy.txt", "end");
Editor.SelectAll();
Editor.Delete();
Editor.SetDrawSwitch(1);
Editor.InsText(R.join("\r\n"));
