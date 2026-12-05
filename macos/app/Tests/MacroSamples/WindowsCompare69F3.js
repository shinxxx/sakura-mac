// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 69 步（再一次全面对照）：ファイルの読み書きの続き（第 64 步の WindowsCompare64F.js にないもの）を Windows 版と Mac 版で比べる。
// ・compare64-data/io69/ の各ファイル（make_data69.py が作る：文字コードの宣言・短い文字・NUL・UTF-32・CR だけの改行・長い行等）を
//   自動判別で開き、文字・行数・文字コード・改行コードを書いてそのまま保存
// ・BOM の有無（ChgCharSet の 2 番目の引数）× Unicode 系の文字コードで保存
// ・PutFile（選択範囲・文字コード）・InsFile
// ・ファイルのパスを使う命令（GetFilename・ExpandParameter・CopyPath 等・最近使ったファイル挿入）
// ・読み取り専用（ReadOnly・ViewMode）での編集
// 保存したファイルのバイトはテストの側が「file=」の行で結果に足す。パスは %DATA%・%OUT% に置き換える。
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
	progress(name + "=" + value);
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
		.replace(/\u0085/g, "<NEL>").replace(/\u2028/g, "<LS>").replace(/\u2029/g, "<PS>").replace(/\uFEFF/g, "<BOM>")
		.replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/g, function (c) { return "<" + c.charCodeAt(0) + ">"; });
}
function norm(s) {
	s = esc(s);
	var d = DATA.replace(/[\/\\]+$/, ""), o = OUT.replace(/[\/\\]+$/, "");
	// Mac の一時フォルダーは /var と /private/var の両方の書き方がある（長い方から置き換える）
	var forms = [["/private" + d, "%DATA%"], ["/private" + o, "%OUT%"], [d, "%DATA%"], [o, "%OUT%"]];
	for (var i = 0; i < forms.length; i++) {
		s = s.split(forms[i][0]).join(forms[i][1]);	// JScript の replace(文字列) は使わない（原版で止まった）
	}
	return s.replace(/\\/g, "/");
}
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return esc(a.join(""));
}
// 変更のある文書は閉じる前に DATA の下へ保存する（無題の変更を閉じると原版は保存の確認と名前を付けて保存の窓口を出し、止まることがある）
var SCRATCH = 0;
function closeClean() {
	if (Editor.ExpandParameter("${U?1$:0$}") == "1") Editor.FileSaveAs(DATA + SEP + "scratch" + (++SCRATCH) + ".txt", -1, 0);
	Editor.FileClose();
}
function openFile(p, code) {
	progress("open " + p + " " + code);
	closeClean();
	if (code === undefined) Editor.FileOpen(p);
	else Editor.FileOpen(p, code);
}
function io(name) {
	return DATA + SEP + "io69" + SEP + name;
}
function out(name) {
	return OUT + SEP + name;
}
function v(name, f) {
	progress("call " + name);
	try {
		put(name, norm(f()));
	} catch (e) {
		put(name, "error=" + e.message);
	}
}

var names = [];
section("PutFile・InsFile", function () {
	openFile(DATA + SEP + "io" + SEP + "utf8-crlf.txt");
	var PF = [[4, 0], [0, 0], [3, 0], [6, 0], [4, 1], [99, 0]];	// -1 は原版が止まる（第 69 步 CI）
	for (var i = 0; i < PF.length; i++) {
		try { Editor.PutFile(out("put.code" + PF[i][0] + ".opt" + PF[i][1]), PF[i][0], PF[i][1]); put("PutFile(" + PF[i][0] + "," + PF[i][1] + ")", "ok"); } catch (e) { put("PutFile(" + PF[i][0] + "," + PF[i][1] + ")", "error=" + e.message); }
	}
	// 選択範囲だけ（0x01）
	Editor.MoveCursor(1, 3, 0); Editor.MoveCursor(2, 4, 1);
	try { Editor.PutFile(out("put.sel"), 4, 1); put("PutFile.sel", "ok"); } catch (e2) { put("PutFile.sel", "error=" + e2.message); }
	Editor.CancelMode();
	try { Editor.PutFile(out("put.nosel"), 4, 1); put("PutFile.nosel", "ok"); } catch (e3) { put("PutFile.nosel", "error=" + e3.message); }
	// InsFile：文字コード指定・自動判別（99）、行の途中・選択中
	var IF = [["sjis-crlf.txt", 0], ["sjis-crlf.txt", 99], ["utf16le-crlf.txt", 99], ["euc-crlf.txt", 2], ["utf8-crlf.txt", 0]];
	for (var j = 0; j < IF.length; j++) {
		closeClean();
		Editor.InsText("head|tail");
		Editor.MoveCursor(1, 6, 0);
		try { Editor.InsFile(DATA + SEP + "io" + SEP + IF[j][0], IF[j][1], 0); put("InsFile(" + IF[j][0] + "," + IF[j][1] + ")", docText().substring(0, 200) + " @" + Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x")); } catch (e4) { put("InsFile(" + IF[j][0] + "," + IF[j][1] + ")", "error=" + e4.message); }
	}
	closeClean();
	Editor.InsText("abc\r\ndef");
	Editor.MoveCursor(1, 2, 0); Editor.MoveCursor(2, 2, 1);
	try { Editor.InsFile(io("ascii.txt"), 0, 0); put("InsFile.withSelection", docText()); } catch (e5) { put("InsFile.withSelection", "error=" + e5.message); }
	try { Editor.InsFile(io("not-exist.txt"), 0, 0); put("InsFile.missing", docText()); } catch (e6) { put("InsFile.missing", "error=" + e6.message); }
});

section("パス", function () {
	openFile(io("path-test.txt"));
	v("GetFilename", function () { return Editor.GetFilename(); });
	v("GetSaveFilename", function () { return Editor.GetSaveFilename(); });
	var P = ["$F", "$f", "$g", "$/", "$N", "$n", "$E", "$e", "$b", "${N?NAMED$:NONAME$}", "${U?MOD$:CLEAN$}", "${R?RO$:RW$}"];
	for (var i = 0; i < P.length; i++) {
		var p = P[i];
		v("ExpandParameter(" + p + ")", function () { return Editor.ExpandParameter(p); });
	}
	var C = ["CopyPath", "CopyDirPath", "CopyFilename", "CopyTag"];
	for (var j = 0; j < C.length; j++) {
		var c = C[j];
		Editor.MoveCursor(1, 3, 0);
		v(c, function () { Editor.SetClipboard(0, "-"); Editor[c](); return Editor.GetClipboard(0); });
	}
	Editor.MoveCursor(1, 1, 0);
	v("InsertFileUsedRecently", function () { Editor.InsertFileUsedRecently(); return Editor.GetLineStr(1); });
	Editor.Undo();
	Editor.MoveCursor(1, 1, 0);
	v("InsertFolderUsedRecently", function () { Editor.InsertFolderUsedRecently(); return Editor.GetLineStr(1); });
	Editor.Undo();
	// 変更してから
	Editor.InsText("x");
	v("ExpandParameter.modified", function () { return Editor.ExpandParameter("${U?MOD$:CLEAN$}"); });
	Editor.Undo();
	v("ExpandParameter.undone", function () { return Editor.ExpandParameter("${U?MOD$:CLEAN$}"); });
	// 無題
	closeClean();
	var Q = ["$F", "$f", "$g", "$/", "$N", "$n", "$E", "$e"];
	for (var k = 0; k < Q.length; k++) {
		var q = Q[k];
		v("untitled.ExpandParameter(" + q + ")", function () { return Editor.ExpandParameter(q); });
	}
	v("untitled.GetFilename", function () { return Editor.GetFilename(); });
	v("untitled.CopyPath", function () { Editor.SetClipboard(0, "-"); Editor.CopyPath(); return Editor.GetClipboard(0); });
	v("untitled.CopyFilename", function () { Editor.SetClipboard(0, "-"); Editor.CopyFilename(); return Editor.GetClipboard(0); });
});

section("読み取り専用", function () {
	openFile(io("path-test.txt"));
	Editor.ViewMode();
	v("ViewMode.R", function () { return Editor.ExpandParameter("${R?RO$:RW$}"); });
	Editor.InsText("ZZ");
	v("ViewMode.InsText", function () { return docText(); });
	Editor.ViewMode();
	Editor.ReadOnly();
	v("ReadOnly.R", function () { return Editor.ExpandParameter("${R?RO$:RW$}"); });
	Editor.InsText("YY");
	v("ReadOnly.InsText", function () { return docText(); });
	Editor.ReadOnly();
	v("ReadOnly.off", function () { return Editor.ExpandParameter("${R?RO$:RW$}"); });
});

section("改行コードの変換して保存", function () {
	openFile(DATA + SEP + "io" + SEP + "mixed-eol.txt");
	var EO = [0, 1, 2, 3, 4, -1];
	for (var e = 0; e < EO.length; e++) {
		try { Editor.FileSaveAs(out("mixed.eolarg" + EO[e]), -1, EO[e]); put("FileSaveAs.eol(" + EO[e] + ")", "ok"); } catch (ex) { put("FileSaveAs.eol(" + EO[e] + ")", "error=" + ex.message); }
		openFile(DATA + SEP + "io" + SEP + "mixed-eol.txt");
	}
	// 文字コードの引数が範囲外
	var CO = [9, 10, 98, 99, 12000, 65001, 932];
	for (var c = 0; c < CO.length; c++) {
		openFile(DATA + SEP + "io" + SEP + "utf8-crlf.txt");
		try { Editor.FileSaveAs(out("utf8.codearg" + CO[c]), CO[c], 0); put("FileSaveAs.code(" + CO[c] + ")", "code=" + Editor.GetCharCode()); } catch (ex2) { put("FileSaveAs.code(" + CO[c] + ")", "error=" + ex2.message); }
	}
});

closeClean();
Editor.InsText(R.join("\r\n"));
