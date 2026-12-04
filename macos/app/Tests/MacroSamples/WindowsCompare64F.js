// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 64 步（和 Windows 版全面对照）：ファイルの読み書き（文字コード・改行・BOM）を Windows 版と Mac 版で比べる。
// compare64-data/io/ の各ファイル（make_data.py が作る）を自動判別で開き、読んだ文字（改行を <CRLF> 等で）と行数を書き、
// そのまま（文字コード・改行を変えずに）%OUT% に保存する。いくつかのファイルは全部の文字コード・改行で保存する。
// 保存したファイルのバイトはテストの側（Step64DumpTests.testMacros・compare64-windows）が「file=」の行で結果に足す。
// 各ファイルは FileClose（閉じて(無題)）してから同じ窓口に開く。
var R = [];
// 各部分は section() で実行する（失敗しても次の部分を続け、「error.<部分>=」を書く）
function section(name, f) {
	progress("section " + name);
	try {
		f();
	} catch (e) {
		put("error." + name, e.message);
	}
}
var FORCE, SOURCES, REOPEN;
var DATA = "%DATA%", OUT = "%OUT%";
var SEP = DATA.indexOf("\\") >= 0 ? "\\" : "/";

function put(name, value) {
	R.push(name + "=" + value);
	progress(name + "=" + value);
}
//! Windows だけ：途中経過を %OUT%/progress.log に足す（止まったときにどこまで進んだか分かるように。CI がログに出す）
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
		.replace(/\u0085/g, "<NEL>").replace(/\u2028/g, "<LS>").replace(/\u2029/g, "<PS>").replace(/\uFEFF/g, "<BOM>")
		.replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/g, function (c) { return "<" + c.charCodeAt(0) + ">"; });
}
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return esc(a.join(""));
}
function openFile(p, code) {
	progress("open " + p + " " + code);
	Editor.FileClose();
	if (code === undefined) Editor.FileOpen(p);
	else Editor.FileOpen(p, code);
}
function io(name) {
	return DATA + SEP + "io" + SEP + name;
}

openFile(DATA + SEP + "io-list.txt");
var names = [];
for (var i = 1; i <= Editor.GetLineCount(0); i++) {
	var s = Editor.GetLineStr(i).replace(/[\r\n]+$/, "");
	if (s != "") names.push(s);
}
put("files", names.length);

// 自動判別で開いて、そのまま保存
section("自動判別", function () {
for (var k = 0; k < names.length; k++) {
	openFile(io(names[k]));
	put(names[k] + ".text", docText());
	put(names[k] + ".lines", Editor.GetLineCount(0));
	progress("save " + OUT + SEP + names[k] + ".same");
	Editor.FileSaveAs(OUT + SEP + names[k] + ".same", -1, 0);
}
});

// 文字コードを指定して開く（自動判別しない）
section("文字コードを指定", function () {
FORCE = [["sjis-crlf.txt", 4], ["utf8-crlf.txt", 0], ["utf8-crlf.txt", 9], ["euc-crlf.txt", 0], ["utf16le-crlf.txt", 4], ["latin1-crlf.txt", 0]];
for (var f = 0; f < FORCE.length; f++) {
	openFile(io(FORCE[f][0]), FORCE[f][1]);
	put(FORCE[f][0] + ".open(" + FORCE[f][1] + ")", docText());
}
});

// 全部の文字コード（0 SJIS・1 JIS・2 EUC・3 UTF-16LE・4 UTF-8・5 UTF-7・6 UTF-16BE・7 CESU-8・8 Latin1）× 改行
section("全部の文字コード", function () {
SOURCES = ["utf8-crlf.txt", "sjis-crlf.txt", "mixed-eol.txt"];
for (var s2 = 0; s2 < SOURCES.length; s2++) {
	for (var code = 0; code <= 8; code++) {
		openFile(io(SOURCES[s2]));
		progress("save " + OUT + SEP + SOURCES[s2] + ".code" + code);
		Editor.FileSaveAs(OUT + SEP + SOURCES[s2] + ".code" + code, code, 0);
	}
	for (var eol = 1; eol <= 3; eol++) {
		openFile(io(SOURCES[s2]));
		progress("save " + OUT + SEP + SOURCES[s2] + ".eol" + eol);
		Editor.FileSaveAs(OUT + SEP + SOURCES[s2] + ".eol" + eol, -1, eol);
	}
}
});

// 編集して保存（入力した改行は文書の改行コード、最後の行に改行を足さない）
section("編集して保存", function () {
openFile(io("sjis-lf.txt"));
Editor.GoFileEnd();
Editor.InsText("added");
Editor.Char(13);
Editor.InsText("末尾");
progress("save " + OUT + SEP + "sjis-lf.txt.edited");
Editor.FileSaveAs(OUT + SEP + "sjis-lf.txt.edited", -1, 0);
openFile(io("noeol.txt"));
Editor.GoFileEnd();
Editor.InsText("+");
Editor.FileSave();
put("noeol.FileSave", "saved");
});

// 開き直す（FileReopen*：今の文書を別の文字コードで読み直す）
section("開き直す", function () {
REOPEN = ["FileReopenSJIS", "FileReopenJIS", "FileReopenEUC", "FileReopenUNICODE", "FileReopenUNICODEBE",
	"FileReopenUTF8", "FileReopenCESU8", "FileReopenUTF7", "FileReopenLatin1", "FileReopen"];
for (var r = 0; r < REOPEN.length; r++) {
	// v2.4.3 の Windows 版は utf8-crlf.txt を FileReopenUTF7 すると止まる（窓が消えて先に進まない）ので飛ばす
	if (REOPEN[r] == "FileReopenUTF7" && typeof ActiveXObject != "undefined") { put(REOPEN[r], "skipped(windows hangs)"); continue; }
	openFile(io("utf8-crlf.txt"));
	try {
		Editor[REOPEN[r]](0);
		put(REOPEN[r], docText().substring(0, 200));
	} catch (e) {
		put(REOPEN[r], "error=" + e.message);
	}
}
});

Editor.FileClose();
Editor.InsText(R.join("\r\n"));
