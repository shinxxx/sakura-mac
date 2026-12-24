// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// でたらめな入力の対照（第 8 次の全面重測）：折り返しの位置（w）・検索と置換（x）・アウトライン解析の印（o）を Windows 版（公式の sakura.exe v2.4.3）と
// Mac 版で書き出して比べる。macos/tools/compare-more/make_more.py が作る（手で直さない）。JScript（ES3）で書く。
var WRAP = [
//WRAP//
];
var SEARCH = [
//SEARCH//
];
var OUTLINE = [
//OUTLINE//
];
var R = [], OUT = "%OUT%", SEP = OUT.indexOf("\\") >= 0 ? "\\" : "/";
// Windows だけ：1 件ごとに進み具合（progress.log）と結果（results.log）を書く。原版が途中で落ちる（「実行に失敗しました」）ことがあるので、
// やり直したときは済んだ分を読み込んで続きから始め、落ちた 1 件は CRASH と書いて飛ばす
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
function begin(key) {
	if (DONE[key]) return false;
	if (FSO) append(PROG, key);
	return true;
}
function emit(line) {
	R.push(line);
	DONE[/^[a-z]\d+/.exec(line)[0]] = 1;
	if (FSO) append(LOG, line);
}
if (FSO) {
	var old = readLines(LOG), seen = readLines(PROG);
	for (var q = 0; q < old.length; q++) if (/^[a-z]\d+/.test(old[q])) { R.push(old[q]); DONE[/^[a-z]\d+/.exec(old[q])[0]] = 1; }
	if (seen.length > 0 && !DONE[seen[seen.length - 1]]) emit(seen[seen.length - 1] + "=CRASH");
}
function esc(s) {
	s = String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>").replace(/　/g, "<ZSP>");
	var o = "", h;
	for (var i = 0; i < s.length; i++) {
		var c = s.charCodeAt(i);
		if (c < 0x20 || c == 0x7F || (c >= 0x80 && c < 0xA0) || (c >= 0xD800 && c < 0xE000) || c == 0xFFFD) { h = c.toString(16).toUpperCase(); while (h.length < 4) h = "0" + h; o += "<U+" + h + ">"; }
		else o += s.charAt(i);
	}
	return o;
}
function docText() {
	var n = Editor.GetLineCount(0), a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return a.join("");
}
function setText(type, text) {
	Editor.CancelMode();
	if (!Editor.IsInsMode()) Editor.ChgmodINS();
	Editor.ChangeType(type);
	Editor.SelectAll();
	Editor.Delete();
	if (text != "") Editor.InsText(text);
	Editor.GoFileTop();
	Editor.CancelMode();
}
var U = Editor.GetDefaultCharLength();
// 半角 1 文字の幅で割った桁（1 始まり）。半端な幅（改行など）は「+」だけ付ける（幅の画素はフォントで違う）
function column(x) { var c = Math.floor((x - 1) / U); return (c + 1) + ((x - 1) % U ? "+" : ""); }
function sel() {
	var t = Editor.IsTextSelected();
	return t == 0 ? "-" : Editor.GetSelectLineFrom() + ":" + column(Editor.GetSelectColumnFrom()) + "-" + Editor.GetSelectLineTo() + ":" + column(Editor.GetSelectColumnTo());
}
// 論理の位置（y 行 x 文字目）のレイアウトの桁
function layoutColumn(y, x) {
	Editor.MoveCursor(y, x, 0);
	Editor.BeginSelect();
	var c = column(Editor.GetSelectColumnFrom());
	Editor.CancelMode();
	return c;
}
Editor.SetDrawSwitch(0);
var i, j, k, line, n, m, y, x, rows, last;
for (i = 0; i < WRAP.length; i++) {
	if (!begin("w" + i)) continue;
	line = "w" + i + ".t" + WRAP[i][0] + "." + WRAP[i][1] + "=";
	try {
		Editor.ChangeWrapColumn(10240);
		setText(17, WRAP[i][2]);
		Editor.ChangeType(WRAP[i][0]);	// 原版は TSV モードの列の幅をタイプを変えたとき（とファイルを開いたとき）だけ計算する
		Editor.ChangeWrapColumn(WRAP[i][1]);
		n = Editor.GetLineCount(0);
		for (j = 1; j <= n; j++) {
			m = String(Editor.GetLineStr(j)).replace(/[\r\n]+$/, "").length;
			rows = [];
			last = -1;
			for (k = 1; k <= m + 1; k++) {
				y = Editor.LogicToLayoutLineNum(j, k);
				if (y != last) { rows.push(y + "@" + k + "/" + layoutColumn(j, k)); last = y; }
			}
			line += "[" + rows.join(" ") + " ~" + layoutColumn(j, m + 1) + "]";
		}
	} catch (e) {
		line += "error " + e.message;
	}
	emit(line);
}
Editor.ChangeWrapColumn(10240);
for (i = 0; i < SEARCH.length; i++) {
	if (!begin("x" + i)) continue;
	line = "x" + i + "=";
	try {
		setText(17, SEARCH[i][0]);
		for (j = 0; j < SEARCH[i][5]; j++) { Editor.SearchNext(SEARCH[i][1], SEARCH[i][2]); line += sel() + " "; }
		Editor.CancelMode();
		Editor.GoFileEnd();
		line += "| ";
		for (j = 0; j < SEARCH[i][5]; j++) { Editor.SearchPrev(SEARCH[i][1], SEARCH[i][2]); line += sel() + " "; }
		Editor.CancelMode();
		Editor.GoFileTop();
		Editor.ReplaceAll(SEARCH[i][1], SEARCH[i][3], SEARCH[i][2] | SEARCH[i][4]);
		line += "| " + Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x") + " " + esc(docText());
	} catch (e) {
		line += "error " + e.message;
	}
	emit(line);
}
Editor.SearchClearMark();
for (i = 0; i < OUTLINE.length; i++) {
	if (!begin("o" + i)) continue;
	line = "o" + i + ".t" + OUTLINE[i][0] + "=";
	try {
		setText(OUTLINE[i][0], OUTLINE[i][1]);
		Editor.ChangeType(OUTLINE[i][0] == 15 ? 2 : 15);	// 別のタイプで一度解析してから（同じ種類のままだと解析し直さない）
		Editor.Outline(0);
		Editor.ChangeType(OUTLINE[i][0]);
		Editor.Outline(0);
		n = Editor.GetLineCount(0);
		rows = [];
		for (j = 1; j <= n; j++) if (Editor.GetLineAttribute(j, 4) == 1) rows.push(j);
		line += rows.length + ":" + rows.join(",");
	} catch (e) {
		line += "error " + e.message;
	}
	emit(line);
}
Editor.CancelMode();
Editor.ChangeType(2);
Editor.ChangeWrapColumn(10240);
Editor.SelectAll();
Editor.Delete();
Editor.SetDrawSwitch(1);
Editor.InsText(R.join("\r\n"));
