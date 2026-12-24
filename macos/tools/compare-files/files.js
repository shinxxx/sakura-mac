// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// でたらめなファイルの対照（第 8 次の全面重測）：いろいろな文字コードの文字・壊れたバイト・混じったバイトのファイルを、自動判別と文字コードの指定で開いて
// 文字コード・改行・文字を書き、そのまま保存する（保存したバイトは「file=」の行で足す）。Windows 版（公式の sakura.exe v2.4.3）と Mac 版で比べる。
// ファイルは macos/tools/compare-files/make_files.py が作る。JScript（ES3）で書く。
var R = [], DATA = "%DATA%", OUT = "%OUT%", SEP = DATA.indexOf("\\") >= 0 ? "\\" : "/", DIR = DATA + SEP + "rand%SEED%" + SEP;
function progress(s) {	// Windows だけ：止まったときにどこまで進んだか分かるように
	if (typeof ActiveXObject == "undefined") return;
	try {
		var f = new ActiveXObject("Scripting.FileSystemObject").OpenTextFile(OUT + SEP + "progress.log", 8, true, -1);
		f.WriteLine(s);
		f.Close();
	} catch (e) {
	}
}
function esc(s) {
	s = String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>").replace(/　/g, "<ZSP>");
	var o = "", h;
	for (var i = 0; i < s.length; i++) {
		var c = s.charCodeAt(i);
		if (c < 0x20 || c == 0x7F || (c >= 0x80 && c < 0xA1) || (c >= 0x2000 && c < 0x2070) || (c >= 0xD800 && c < 0xF900) || c >= 0xFFF0 || c == 0xFEFF) { h = c.toString(16).toUpperCase(); while (h.length < 4) h = "0" + h; o += "<U+" + h + ">"; }
		else o += s.charAt(i);
	}
	return o;
}
function docText() {
	var n = Editor.GetLineCount(0), a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return a.join("");
}
function show() {
	var t = docText(), h = 7;
	for (var i = 0; i < t.length; i++) h = (h * 31 + t.charCodeAt(i)) % 1000003;
	return Editor.GetCharCode() + " " + Editor.GetLineCode() + " " + t.length + " " + h + " " + esc(t.substr(0, 260)) + (t.length > 260 ? "..." + esc(t.substr(t.length - 40)) : "");
}
Editor.FileClose();
Editor.FileOpen(DIR + "codes.txt");
var codes = [], i, k, n = Editor.GetLineCount(0);
for (i = 1; i <= n; i++) if (/^\d+/.test(Editor.GetLineStr(i))) codes.push(Number(String(Editor.GetLineStr(i)).replace(/[\r\n]+$/, "")));
for (i = 0; i < codes.length; i++) {
	for (k = 0; k < 2; k++) {
		var name = "f" + i + (k ? ".b" : ".a"), line = name + (k ? "(" + codes[i] + ")" : "") + "=";
		progress(line);
		try {
			Editor.FileClose();
			if (k) Editor.FileOpen(DIR + name, codes[i]);
			else Editor.FileOpen(DIR + name);
			line += show();
			Editor.FileSaveAs(OUT + SEP + name, -1, 0);
		} catch (e) {
			line += "error " + e.message;
		}
		R.push(line);
	}
}
progress("end");
Editor.FileClose();
Editor.ChangeType(2);
Editor.InsText(R.join("\r\n"));
