// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 変換の対照（第 8 次の全面重測）：「変換」の命令を、BMP の全部の文字（1 文字ずつ）とでたらめな文字の並びに使って、Windows 版（公式の sakura.exe v2.4.3）と
// Mac 版の結果を比べる。32 行ごとのハッシュを書き、Mac 版の値（EXPECT）と違うところだけ中身も書く。macos/tools/compare-more/make_convert.py が作る。JScript（ES3）で書く。
var EXPECT = {
	"CodeCnvUNICODEBEtoSJIS.a0.0": 301298956,
	"CodeCnvUNICODEBEtoSJIS.a1.0": 425897994,
	"CodeCnvUNICODEBEtoSJIS.a2.0": 2181969726,
	"CodeCnvUNICODEBEtoSJIS.a3.0": 1001449951,
	"CodeCnvUNICODEBEtoSJIS.a4.0": 1875492985,
	"CodeCnvUNICODEBEtoSJIS.a5.0": 2991525776,
	"CodeCnvUNICODEBEtoSJIS.a6.0": 1232430506,
	"CodeCnvUNICODEBEtoSJIS.a7.0": 2011871517,
	"CodeCnvUNICODEBEtoSJIS.a8.0": 2961488489,
	"CodeCnvUNICODEBEtoSJIS.a9.0": 270399628,
	"CodeCnvUNICODEBEtoSJIS.a10.0": 425897994,
	"CodeCnvUNICODEBEtoSJIS.a11.0": 425897994,
	"CodeCnvUNICODEBEtoSJIS.a12.0": 425897994,
	"CodeCnvUNICODEBEtoSJIS.a13.0": 3271419321,
	"CodeCnvUNICODEBEtoSJIS.a14.0": 2282830928,
	"CodeCnvUNICODEBEtoSJIS.a15.0": 1109487180,
	"CodeCnvUNICODEBEtoSJIS.b0.0": 561192097,
	"CodeCnvUNICODEBEtoSJIS.b1.0": 1642466180,
	"CodeCnvUNICODEBEtoSJIS.b2.0": 2655150166,
	"CodeCnvUNICODEBEtoSJIS.s0.0": 2378893298,
	"__on": 1
};
var SEED = 1;
var CMDS = [
	["CodeCnvUNICODEBEtoSJIS", [["a", 16], ["b", 3], ["s", 1]], ""]
];
var R = [], OUT = "%OUT%", SEP = OUT.indexOf("\\") >= 0 ? "\\" : "/";
var FSO = null;
try { FSO = new ActiveXObject("Scripting.FileSystemObject"); } catch (e) {}
var DONE = {}, LOG = OUT + SEP + "results.log", PROG = OUT + SEP + "progress.log";
function append(path, s) {
	var f = FSO.OpenTextFile(path, 8, true, -1);
	f.WriteLine(s);
	f.Close();
}
function readLines(path) {
	var a = [];
	if (!FSO.FileExists(path)) return a;
	var f = FSO.OpenTextFile(path, 1, false, -1);
	while (!f.AtEndOfStream) a.push(f.ReadLine());
	f.Close();
	return a;
}
if (FSO) {
	var old = readLines(LOG), seen = readLines(PROG), z;
	for (z = 0; z < old.length; z++) { R.push(old[z]); if (old[z].indexOf("DONE ") == 0) DONE[old[z].substring(5)] = 1; }
	if (seen.length > 0 && !DONE[seen[seen.length - 1]]) { z = seen[seen.length - 1]; R.push(z + "=CRASH"); append(LOG, z + "=CRASH"); append(LOG, "DONE " + z); DONE[z] = 1; }
}
var seed = SEED;
function rnd(n) { seed = (seed * 1103 + 12347) % 1048573; return seed % n; }
function hex(s) {
	var o = [], i, h;
	for (i = 0; i < s.length; i++) { h = s.charCodeAt(i).toString(16).toUpperCase(); while (h.length < 4) h = "0" + h; o.push(h); }
	return o.join(" ");
}
function hash(h, s) {
	for (var i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) % 4294967291;
	return (h * 31 + 65537) % 4294967291;
}
// でたらめな文字：[重み, 始め, 終わり]
var RANGES = [
	[6, 0xFF61, 0xFF9F], [4, 0xFF9E, 0xFF9F], [5, 0x3041, 0x3096], [5, 0x30A1, 0x30FE], [3, 0x3099, 0x309E], [4, 0x21, 0x7E], [4, 0xFF01, 0xFF5E], [2, 0x20, 0x20], [2, 0x3000, 0x3000],
	[2, 0x09, 0x09], [2, 0x3000, 0x303F], [2, 0xFFE0, 0xFFEE], [4, 0x4E00, 0x9FFF], [2, 0xA0, 0xFF], [1, 0x100, 0x24F], [1, 0x370, 0x4FF], [1, 0x2010, 0x2312], [1, 0x2460, 0x25FF],
	[1, 0xE000, 0xE0FF], [1, 0xF900, 0xFAFF], [1, 0x31F0, 0x33FF], [1, 0x2, 0x1F], [1, 0x7F, 0x9F]
];
var total = 0, q;
for (q = 0; q < RANGES.length; q++) total += RANGES[q][0];
function one() {
	var k = rnd(total), i, c;
	for (i = 0; k >= RANGES[i][0]; i++) k -= RANGES[i][0];
	c = RANGES[i][1] + rnd(RANGES[i][2] - RANGES[i][1] + 1);
	if (c == 10 || c == 13) c = 9;
	if (rnd(60) == 0) return String.fromCharCode(0xD83D, 0xDE00 + rnd(60));
	if (rnd(90) == 0) return String.fromCharCode(0xD842, 0xDFB7);
	return String.fromCharCode(c);
}
// 行の集まり（kind：a 全部の文字、l 文字＋a、r a＋文字、s でたらめ、t 空白と TAB、m 重複のある短い行、b バイトの並び、z 逆向きの変換の結果）
function units(kind, chunk) {
	var a = [], c, i, n, s;
	if (kind == "a" || kind == "l" || kind == "r") {
		for (c = chunk * 4096; c < chunk * 4096 + 4096; c++) {
			s = c == 0 || c == 10 || c == 13 || (c >= 0xD800 && c < 0xE000) ? "x" : String.fromCharCode(c);
			a.push(kind == "a" ? s : kind == "l" ? s + "a" + s : "a" + s + s);
		}
		return a;
	}
	seed = (SEED * 7919 + chunk * 104729 + kind.charCodeAt(0) * 31) % 1048573;
	for (i = 0; i < 2048; i++) {
		n = 1 + rnd(7);
		s = "";
		while (n-- > 0) {
			if (kind == "t") s += rnd(3) == 0 ? one() : ["\t", " ", "  ", "　", "    ", "\t ", " \t"][rnd(7)];
			else if (kind == "m") s += ["a", "A", "b", "あ", "ア", "ｱ", "1", "10", "2", " ", "漢", "", "é", "-", "\t"][rnd(15)];
			else if (kind == "b") s += String.fromCharCode([0x80 + rnd(128), 0x20 + rnd(95), 0x1B, 0xFF61 + rnd(63), 0x24, 0x28, 0x42, 0x2B, 0x2D, 0x4E00 + rnd(2000)][rnd(10)]);
			else s += one();
		}
		a.push(s);
	}
	return a;
}
function setText(s) {
	Editor.CancelMode();
	Editor.SelectAll();
	Editor.Delete();
	Editor.InsText(s);
}
function getText() {
	Editor.CancelMode();
	Editor.SelectAll();
	return String(Editor.GetSelectedString(0));
}
function report(name, text) {
	var L = text.split("\r\n"), b, i, h, key, d, bad = 0, lines = [];
	lines.push(name + ".n=" + L.length + " " + text.length);
	for (b = 0; b * 32 < L.length; b++) {
		h = 7;
		for (i = b * 32; i < L.length && i < b * 32 + 32; i++) h = hash(h, L[i]);
		key = name + "." + b;
		if (EXPECT[key] === h) continue;
		lines.push(key + "=" + h);
		if (EXPECT.__on && bad++ < 6) {
			d = [];
			for (i = b * 32; i < L.length && i < b * 32 + 32; i++) d.push(hex(L[i].substring(0, 200)));
			lines.push(key + ".D=" + d.join("|"));
		}
	}
	if (FSO) append(LOG, lines.join("\r\n"));
	R.push(lines.join("\r\n"));
}
Editor.SetDrawSwitch(0);
Editor.ChangeType(17);
Editor.ChangeWrapColumn(10240);
var i, j, k, key, back;
for (i = 0; i < CMDS.length; i++) {
	for (j = 0; j < CMDS[i][1].length; j++) {
		for (k = 0; k < CMDS[i][1][j][1]; k++) {
			key = CMDS[i][0] + "." + CMDS[i][1][j][0] + k;
			if (DONE[key]) continue;
			if (FSO) append(PROG, key);
			try {
				setText(units(CMDS[i][1][j][0], k).join("\r\n"));
				Editor.SelectAll();
				Editor[CMDS[i][0]]();
				report(key, getText());
				if (CMDS[i][2]) {	// 逆向きの変換
					Editor.SelectAll();
					Editor[CMDS[i][2]]();
					report(key + "+" + CMDS[i][2], getText());
					Editor.Undo();
					Editor.SelectAll();
					Editor.AutoToSJIS();
					report(key + "+AutoToSJIS", getText());
				}
			} catch (e) {
				R.push(key + "=error " + e.message);
				if (FSO) append(LOG, key + "=error " + e.message);
			}
			if (FSO) append(LOG, "DONE " + key);
		}
	}
}
Editor.CancelMode();
Editor.SelectAll();
Editor.Delete();
Editor.SetDrawSwitch(1);
Editor.InsText(R.join("\r\n") + "\r\nend\r\n");
