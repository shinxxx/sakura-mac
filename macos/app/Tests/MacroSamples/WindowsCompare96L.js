// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 96 步（第 15 次全面対照）：選択・選択のロック・矩形選択のロックの中で「移動する命令」を実行したときの選択。
// 原版は ブックマーク次/前・対括弧・変更行次/前・移動履歴 前/次・検索開始位置へ戻る・指定行へジャンプ・2 行ずつの上下 を
// MoveCursorSelecting(…, m_bSelectingLock)（Up2・Down2 は Cursor_UPDOWN(±2, m_bSelectingLock)）で動かす。ロック中は選択を広げ、
// 矩形選択のロック中は矩形を広げる。ロックしていない選択は解除する（第 95 步の審査で見つけた、矩形のときの違いを確かめる）。
// それぞれ 6 つの始めの状態（選択なし・ロックしない選択・ロック・幅 0 のロック・矩形のロック・幅 0 の矩形のロック）から 1 回動かし、
// そのあと Down で選択がまだ広がるか（ロックが残るか）も記録する。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare96L）が実行して compare96-mac/macros/ に書く。
// Windows：CI の compare96-windows が windows-macro.ps1 で実行して compare96-windows/macros/ に書く。比べるのは compare96/compare96.py。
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
function tryPut(name, f) {
	try {
		put(name, f());
	} catch (e) {
		put(name, "error=" + e.message);
	}
}
function esc(s) {
	return String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>");
}
function caret() {
	return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
}
function sel() {
	var t = Editor.IsTextSelected();
	if (t == 0) return "nosel";
	return "sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + Editor.GetSelectColmFrom() + "-" + Editor.GetSelectLineTo() + ":" + Editor.GetSelectColmTo() + ")";
}
function state() {
	return caret() + " " + sel();
}
function at(line, col) {
	Editor.CancelMode();
	Editor.MoveCursor(line, col, 0);
}
// 文書を text にする（テキストのタイプ、挿入モード）
function setText(text) {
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
	setText("");
	Editor.SetDrawSwitch(1);
	Editor.InsText(R.join("\r\n"));
}
Editor.ChangeType(2);	// テキスト（Types(1)）
Editor.ChangeTabWidth(4);
Editor.ChangeWrapColumn(120);
Editor.SetDrawSwitch(0);

// 見本：20 行。3 行目の { と 5 行目の } が対、1 行目に ( [ ] )。ブックマークは 8・14 行目、保存のあと 11・12 行目を変える。15 行目に needle
var LINES = [];
for (var i = 1; i <= 20; i++) LINES.push("line" + (i < 10 ? "0" : "") + i + " text abcdef");
LINES[0] = "line01 (alpha [beta] gamma)";
LINES[2] = "line03 {brace open";
LINES[4] = "line05 } brace close";
LINES[14] = "line15 needle here";
var FILE = DATA + SEP + "lock96.txt";
var KEEP = 0x1000 | 0x800;	// 検索オプションを元に戻す・履歴に登録しない
function load() {
	setText(LINES.join("\r\n"));
	Editor.BookmarkReset();
	at(8, 1); Editor.BookmarkSet();
	at(14, 1); Editor.BookmarkSet();
	Editor.FileSaveAs(FILE, -1, 0);
	at(11, 3); Editor.InsText("X");
	at(12, 3); Editor.InsText("Y");
	at(1, 1);
}

// 始めの状態：(line, col) にキャレットがある状態にする
var STATES = [
	["none", function (l, c) { at(l, c); }],
	["sel", function (l, c) { at(l - 1, c); Editor.MoveCursor(l, c, 1); }],
	["lock", function (l, c) { at(l - 1, c); Editor.BeginSelect(); Editor.Down(); }],
	["lock0", function (l, c) { at(l, c); Editor.BeginSelect(); }],
	["box", function (l, c) { at(l - 1, c - 1); Editor.BeginBoxSelect(); Editor.Down(); Editor.Right(); }],
	["box0", function (l, c) { at(l, c); Editor.BeginBoxSelect(); }]
];
// 命令：[名前, 始めの行, 桁, 前の準備（状態を作る前）, 実行]
var CMDS = [
	["BookmarkNext", 4, 3, null, function () { Editor.BookmarkNext(); }],
	["BookmarkPrev", 17, 3, null, function () { Editor.BookmarkPrev(); }],
	["BracketPairFwd", 3, 8, null, function () { Editor.BracketPair(); }],
	["BracketPairBack", 5, 8, null, function () { Editor.BracketPair(); }],
	["BracketPairAfter", 5, 9, null, function () { Editor.BracketPair(); }],
	["GoModifyLineNext", 4, 3, null, function () { Editor.GoModifyLineNext(); }],
	["GoModifyLinePrev", 17, 3, null, function () { Editor.GoModifyLinePrev(); }],
	["Up2", 17, 5, null, function () { Editor.Up2(); }],
	["Down2", 4, 5, null, function () { Editor.Down2(); }],
	["MoveHistPrev", 4, 3, function () { at(17, 2); Editor.MoveHistSet(); }, function () { Editor.MoveHistPrev(); }],
	["MoveHistNext", 4, 3, function () { at(17, 2); Editor.MoveHistSet(); at(9, 4); Editor.MoveHistSet(); Editor.MoveHistPrev(); Editor.MoveHistPrev(); },
		function () { Editor.MoveHistNext(); }],
	["SearchStartPos", 17, 3, function () { at(4, 3); Editor.SearchNext("needle", KEEP); }, function () { Editor.SearchStartPos(); }],
	["Jump", 4, 3, null, function () { Editor.Jump(9, 1); }],
	["JumpBack", 17, 3, null, function () { Editor.Jump(9, 1); }]
];

section("lock", function () {
	load();
	for (var c = 0; c < CMDS.length; c++) {
		for (var s = 0; s < STATES.length; s++) {
			tryPut(CMDS[c][0] + "." + STATES[s][0], function () {
				Editor.CancelMode();
				if (CMDS[c][3]) CMDS[c][3]();
				STATES[s][1](CMDS[c][1], CMDS[c][2]);
				var before = state();
				CMDS[c][4]();
				var a = state();
				Editor.Down();
				var b = state();
				Editor.CancelMode();
				return before + " -> " + a + " | down " + b;
			});
		}
	}
	Editor.CancelMode();
});

// 見つからないとき（動かない命令）：ロック・矩形がそのまま残るか
section("notFound", function () {
	load();
	var NF = [
		["BookmarkNext", 16, 3, function () { Editor.BookmarkNext(); }],
		["BracketPair", 2, 3, function () { Editor.BracketPair(); }],
		["Up2", 1, 3, function () { Editor.Up2(); }],
		["Down2", 20, 3, function () { Editor.Down2(); }]
	];
	for (var n = 0; n < NF.length; n++) {
		for (var s = 2; s < STATES.length; s++) {
			tryPut("nf." + NF[n][0] + "." + STATES[s][0], function () {
				if (NF[n][1] == 1 && (s == 2 || s == 4)) return "skip";
				STATES[s][1](NF[n][1], NF[n][2]);
				var before = state();
				NF[n][3]();
				var a = state();
				Editor.Left();
				var b = state();
				Editor.CancelMode();
				return before + " -> " + a + " | left " + b;
			});
		}
	}
	Editor.CancelMode();
});

finish();
