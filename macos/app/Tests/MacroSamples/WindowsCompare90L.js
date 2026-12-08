// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 90 步（第 12 次全面对照）：レイアウトを変える操作（折り返し方法・折り返し桁・TAB 幅・タイプの変更）の後のキャレット・選択・選択のロック・矩形選択・
// 表示の一番上の行（原版 CEditWnd::ChangeLayoutParam が SavePhysPosOfAllView で論理の位置にして、RestorePhysPosOfAllView で戻す）と、
// そのあとの上下の移動（覚えている桁）・右（ロックが残るか）・入力・取り消し。
// マクロの戻り値（ChangeWrapColumn・ChangeTabWidth は前の値、範囲外のときは変えない）も見る。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare90）が実行して compare90-mac/macros/ に書く。
// Windows：CI の compare90-windows が windows-macro.ps1 で実行して compare90-windows/macros/ に書く。比べるのは compare90/compare90.py。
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
function esc(s) {
	return String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>")
		.replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/g, function (c) { return "<" + c.charCodeAt(0) + ">"; });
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
function tryPut(name, f) {
	try {
		put(name, f());
	} catch (e) {
		put(name, "error=" + e.message);
	}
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
	setText("");
	Editor.SetDrawSwitch(1);
	Editor.InsText(R.join("\r\n"));
}
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return esc(a.join(""));
}
Editor.ChangeType(2);	// テキスト（Types(1)）
Editor.ChangeTabWidth(4);
Editor.SetDrawSwitch(0);

var U = Editor.GetDefaultCharLength();	// 半角 1 桁のレイアウトの単位
// 1:英数 46 字 2:全角 37 字 3:TAB と全角 4:空行 5:短い行 6:TAB の多い行 7:最後の行（改行なし）
var BASE = ["0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJ",
	"日本語の長い行です。折り返しの位置が変わるとキャレットの位置も変わります。",
	"\tTAB\t\tの行\tx", "", "short", "a\tb\tc\td\te\tf\tg\th\ti\tj\tk\tl",
	"last line without eol 0123456789012345678901234567890"].join("\r\n");

function at(line, col) {
	Editor.CancelMode();
	Editor.MoveCursor(line, col, 0);
}
// レイアウトの (行, 半角の桁) にキャレットを置く（行末より右でも。矩形選択の開始（幅 0・ロック中）のまま。第 82・88 步と同じ）
function goLayout(line, col) {
	Editor.CancelMode();
	Editor.MoveCursorLayout(line, 1, 0);
	Editor.BeginBoxSelect();
	Editor.MoveCursorLayout(line, 1 + (col - 1) * U, 0);
}
// 始めのレイアウト：指定桁 20 で折り返し、TAB 幅 4
function base() {
	Editor.CancelMode();
	Editor.ChangeType(2);
	setText(BASE);
	Editor.TextWrapMethod(1);
	Editor.ChangeWrapColumn(20);
	Editor.ChangeTabWidth(4);
	Editor.GoFileTop();
}
// 開始状態：[名前, 種類, 行, 桁, 行, 桁]（at・sel・lock は論理の (行, 桁)、layout・box・beyond はレイアウトの (行, 半角の桁)。
// 桁 20 の折り返しでレイアウトの行は 1〜3＝1 行目、4〜7＝2 行目、8〜9＝3 行目（TAB）、10＝空行、11＝short、12〜14＝TAB の多い行、15〜17＝最後の行。beyond は空行の行末より右）
var STARTS = [
	["row2", "at", 1, 25],
	["wrapEdge", "at", 1, 21],
	["ja", "at", 2, 15],
	["afterTab", "at", 3, 2],
	["tabs", "at", 6, 9],
	["last", "at", 7, 30],
	["eof", "eof"],
	["tabMid", "layout", 8, 3],
	["sel", "sel", 1, 5, 2, 12],
	["selRev", "sel", 2, 12, 1, 5],
	["lock", "lock", 1, 3, 1, 30],
	["lockEmpty", "lock", 2, 5, 2, 5],
	["box", "box", 1, 3, 4, 8],
	["beyond", "beyond", 10, 15]
];
function start(s) {
	Editor.CancelMode();
	if (s[1] == "at") {
		at(s[2], s[3]);
	} else if (s[1] == "eof") {
		Editor.GoFileEnd();
	} else if (s[1] == "layout") {
		Editor.MoveCursorLayout(s[2], 1 + (s[3] - 1) * U, 0);
	} else if (s[1] == "sel") {
		at(s[2], s[3]);
		Editor.MoveCursor(s[4], s[5], 1);
	} else if (s[1] == "lock") {
		at(s[2], s[3]);
		Editor.BeginSelect();
		if (s[4] != s[2] || s[5] != s[3]) Editor.MoveCursor(s[4], s[5], 1);
	} else if (s[1] == "box") {
		goLayout(s[2], s[3]);
		Editor.BeginBoxSelect();
		Editor.MoveCursorLayout(s[4], 1 + (s[5] - 1) * U, 2);	// 2：矩形選択
	} else {
		goLayout(s[2], s[3]);
	}
}
// レイアウトを変える操作：[名前, 操作（戻り値を返す）]
var CHANGES = [
	["wrap10", function () { return Editor.ChangeWrapColumn(10); }],
	["wrap40", function () { return Editor.ChangeWrapColumn(40); }],
	["wrap20same", function () { return Editor.ChangeWrapColumn(20); }],
	["wrap9", function () { return Editor.ChangeWrapColumn(9); }],
	["wrap0", function () { return Editor.ChangeWrapColumn(0); }],
	["noWrap", function () { Editor.TextWrapMethod(0); return "-"; }],
	["noWrapBack", function () { Editor.TextWrapMethod(0); Editor.TextWrapMethod(1); return "-"; }],
	["tab8", function () { return Editor.ChangeTabWidth(8); }],
	["tab2", function () { return Editor.ChangeTabWidth(2); }],
	["tab4same", function () { return Editor.ChangeTabWidth(4); }],
	["tab0", function () { return Editor.ChangeTabWidth(0); }],
	["type", function () { Editor.ChangeType(1); return "-"; }]
];

// 1. 開始状態 × レイアウトの変更：変更直後、Down、Right、入力、取り消し
section("change", function () {
	for (var c = 0; c < CHANGES.length; c++) {
		for (var s = 0; s < STARTS.length; s++) {
			var name = CHANGES[c][0] + "@" + STARTS[s][0];
			base();
			start(STARTS[s]);
			tryPut(name + ".before", state);
			tryPut(name, function () { var r = CHANGES[c][1](); return r + " " + state(); });
			tryPut(name + ".down", function () { Editor.Down(); return state(); });
			tryPut(name + ".right", function () { Editor.Right(); return state(); });
			base();
			start(STARTS[s]);
			CHANGES[c][1]();
			tryPut(name + ".ins", function () { Editor.InsText("Z"); return state() + " " + esc(Editor.GetLineStr(Number(Editor.ExpandParameter("$y")))); });
			tryPut(name + ".undo", function () { Editor.Undo(); return state(); });
		}
	}
	Editor.CancelMode();
});

// 2. 表示の一番上の行（画面は 27 行）：長い文書をスクロールしてからレイアウトを変える
section("viewTop", function () {
	var a = [];
	for (var i = 1; i <= 60; i++) a.push("line" + (i < 10 ? "0" : "") + i + " abcdefghijklmnopqrstuvwxyz0123456789");
	var LONG = a.join("\r\n");
	var VC = [["wrap40", function () { Editor.ChangeWrapColumn(40); }], ["wrap10", function () { Editor.ChangeWrapColumn(10); }],
		["noWrap", function () { Editor.TextWrapMethod(0); }], ["tab8", function () { Editor.ChangeTabWidth(8); }]];
	var TOPS = [1, 50, 61, 100];
	for (var v = 0; v < VC.length; v++) {
		for (var t = 0; t < TOPS.length; t++) {
			var name = "viewTop." + VC[v][0] + "@" + TOPS[t];
			tryPut(name, function () {
				Editor.ChangeType(2);
				setText(LONG);
				Editor.TextWrapMethod(1);
				Editor.ChangeWrapColumn(20);
				at(30, 25);
				Editor.SetViewTop(TOPS[t]);
				var before = Editor.GetViewTop() + " " + state();
				VC[v][1]();
				return before + " -> " + Editor.GetViewTop() + " " + state();
			});
		}
	}
});

// 3. 戻り値と、続けて変えたとき
section("values", function () {
	base();
	tryPut("seq.wrap", function () {
		var a = [];
		var W = [10, 15, 9, 1000, 10240, 10241, -1, 40];
		for (var i = 0; i < W.length; i++) a.push(Editor.ChangeWrapColumn(W[i]));
		return a.join(",");
	});
	tryPut("seq.tab", function () {
		var a = [];
		var T = [8, 2, 1, 64, 65, -1, 0, 4];
		for (var i = 0; i < T.length; i++) a.push(Editor.ChangeTabWidth(T[i]));
		return a.join(",");
	});
	tryPut("seq.afterNoWrap", function () { Editor.TextWrapMethod(0); return Editor.ChangeWrapColumn(0); });
	tryPut("seq.afterType", function () { Editor.ChangeType(1); var w = Editor.ChangeWrapColumn(0); var t = Editor.ChangeTabWidth(0); Editor.ChangeType(2); return w + "," + t + "," + Editor.ChangeWrapColumn(0) + "," + Editor.ChangeTabWidth(0); });
});

finish();
