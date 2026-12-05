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
section("BOM", function () {
	// 3 UTF-16LE・4 UTF-8・5 UTF-7・6 UTF-16BE・7 CESU-8
	var CODES = [3, 4, 5, 6, 7];
	for (var c = 0; c < CODES.length; c++) {
		var code = CODES[c];
		openFile(DATA + SEP + "io" + SEP + "utf8-crlf.txt");
		Editor.FileSaveAs(out("bom.code" + code + ".default"), code, 0);
		put("bom.code" + code + ".default", "code=" + Editor.GetCharCode() + " bom=" + Editor.ExpandParameter("$b"));
		Editor.ChgCharSet(code, 1);
		Editor.FileSaveAs(out("bom.code" + code + ".on"), -1, 0);
		put("bom.code" + code + ".on", "code=" + Editor.GetCharCode() + " bom=" + Editor.ExpandParameter("$b"));
		Editor.ChgCharSet(code, 0);
		Editor.FileSaveAs(out("bom.code" + code + ".off"), -1, 0);
		put("bom.code" + code + ".off", "code=" + Editor.GetCharCode() + " bom=" + Editor.ExpandParameter("$b"));
	}
	// BOM のない文字コード（SJIS 等）で BOM を付けようとする
	openFile(DATA + SEP + "io" + SEP + "utf8-crlf.txt");
	Editor.ChgCharSet(0, 1);
	put("bom.sjis.on", "code=" + Editor.GetCharCode() + " bom=" + Editor.ExpandParameter("$b"));
	Editor.FileSaveAs(out("bom.code0.on"), -1, 0);
	// 文字コードを変えないで ChgCharSet（-1・空）
	openFile(DATA + SEP + "io" + SEP + "utf8-crlf.txt");
	try { Editor.ChgCharSet(-1, 1); put("ChgCharSet(-1,1)", "code=" + Editor.GetCharCode() + " bom=" + Editor.ExpandParameter("$b")); } catch (e) { put("ChgCharSet(-1,1)", "error=" + e.message); }
	try { Editor.ChgCharSet(99, 0); put("ChgCharSet(99,0)", "code=" + Editor.GetCharCode() + " bom=" + Editor.ExpandParameter("$b")); } catch (e2) { put("ChgCharSet(99,0)", "error=" + e2.message); }
	try { Editor.ChgCharSet(12000, 1); put("ChgCharSet(12000,1)", "code=" + Editor.GetCharCode() + " bom=" + Editor.ExpandParameter("$b")); Editor.FileSaveAs(out("bom.code12000.on"), -1, 0); } catch (e3) { put("ChgCharSet(12000,1)", "error=" + e3.message); }
});

closeClean();
Editor.InsText(R.join("\r\n"));
