// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 69 步（再一次全面对照）：ファイルの読み書きの続き（第 64 步の WindowsCompare64F.js にないもの）を Windows 版と Mac 版で比べる。
// F3：PutFile・InsFile（第 69 步 CI：Mac 版で止まったので F3〜F5 に分けた）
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

closeClean();
Editor.InsText(R.join("\r\n"));
