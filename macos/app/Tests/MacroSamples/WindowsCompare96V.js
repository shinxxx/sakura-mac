// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 96 步（第 15 次全面対照）：画面のスクロールと 2 行ずつの移動。
// カーソル行をウィンドウ上部・中央・下部へ（CurLineTop・CurLineCenter・CurLineBottom：MoveViewTopLine）、
// ホイール（WheelUp・WheelDown・WheelPageUp・WheelPageDown：OnMOUSEWHEEL2。引数は zDelta、0 は 120。120 で WheelScrollLines 行、
// 余りは次に持ち越す。ページは表示の行数 - 1）、カーソル上下移動（2 行ずつ）（Up2・Down2：Cursor_UPDOWN(±2)）。
// 画面は 27 行（Mac は Step64DumpTests が Windows の CI と同じにする）。表示の一番上の行（GetViewTop）とキャレットを記録する。
// 横のスクロールはマクロで読めないので、横のホイールはキャレットが動かないことだけ。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare96V）が実行して compare96-mac/macros/ に書く。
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

function view() {
	return "top=" + Editor.GetViewTop() + " " + caret();
}
// 200 行の見本（行の長さはいろいろ。50 行目は短い、51 行目は長い）
var a = [];
for (var i = 1; i <= 200; i++) a.push("line" + (i < 10 ? "00" : i < 100 ? "0" : "") + i + " abcdefghijklmnopqrstuvwxyz");
a[49] = "s50";
a[50] = "line051 " + new Array(30).join("long ");
var LONG = a.join("\r\n");
// ホイールの持ち越しを 0 にする（違う命令にすると持ち越しは消える。左のホイールは左端では動かない）
function resetWheel() {
	Editor.WheelLeft(120);
}
var loaded = false;	// 文書が LONG のまま（変えた項目は loaded = false にする）
function load(top, line, col) {
	if (!loaded || Editor.GetLineCount(0) != 200) {
		Editor.ChangeWrapColumn(120);
		setText(LONG);
		loaded = true;
	}
	at(line, col);
	Editor.SetViewTop(top);
	resetWheel();
}

// 1. CurLineTop・CurLineCenter・CurLineBottom
section("curLine", function () {
	var CMDS = ["CurLineTop", "CurLineCenter", "CurLineBottom"];
	var POS = [[1, 1, 1], [5, 1, 1], [13, 1, 1], [14, 1, 1], [30, 1, 1], [100, 90, 1], [100, 100, 1], [100, 120, 1], [180, 185, 1], [180, 199, 1], [180, 200, 5]];
	for (var c = 0; c < CMDS.length; c++) {
		for (var p = 0; p < POS.length; p++) {
			tryPut(CMDS[c] + ".top" + POS[p][0] + ".at" + POS[p][1], function () {
				load(POS[p][0], POS[p][1], POS[p][2]);
				var b = view();
				Editor[CMDS[c]]();
				return b + " -> " + view();
			});
		}
	}
	tryPut("CurLineTop.twice", function () { load(1, 60, 1); Editor.CurLineTop(); Editor.CurLineTop(); return view(); });
	tryPut("CurLineCenter.wrap", function () {
		load(1, 1, 1); loaded = false; Editor.ChangeWrapColumn(10); at(40, 20); var b = view(); Editor.CurLineCenter(); var r = b + " -> " + view(); Editor.ChangeWrapColumn(120); return r;
	});
	tryPut("CurLineBottom.wrap", function () {
		load(1, 1, 1); loaded = false; Editor.ChangeWrapColumn(10); at(40, 20); Editor.CurLineBottom(); var r = view(); Editor.ChangeWrapColumn(120); return r;
	});
	tryPut("CurLineTop.short", function () { loaded = false; setText("a\r\nb\r\nc"); at(3, 1); Editor.CurLineTop(); return view(); });
	tryPut("CurLineBottom.sel", function () { load(1, 50, 1); Editor.MoveCursor(60, 3, 1); Editor.CurLineBottom(); return view() + " " + sel(); });
});

// 2. ホイール
section("wheel", function () {
	var W = [
		["down0", function () { Editor.WheelDown(0); }],
		["down120", function () { Editor.WheelDown(120); }],
		["down240", function () { Editor.WheelDown(240); }],
		["down360", function () { Editor.WheelDown(360); }],
		["down40", function () { Editor.WheelDown(40); }],
		["down60", function () { Editor.WheelDown(60); }],
		["down60x2", function () { Editor.WheelDown(60); Editor.WheelDown(60); }],
		["down60x4", function () { Editor.WheelDown(60); Editor.WheelDown(60); Editor.WheelDown(60); Editor.WheelDown(60); }],
		["down30x4", function () { Editor.WheelDown(30); Editor.WheelDown(30); Editor.WheelDown(30); Editor.WheelDown(30); }],
		["down-120", function () { Editor.WheelDown(-120); }],
		["down1200", function () { Editor.WheelDown(1200); }],
		["down12000", function () { Editor.WheelDown(12000); }],
		["up0", function () { Editor.WheelUp(0); }],
		["up120", function () { Editor.WheelUp(120); }],
		["up240", function () { Editor.WheelUp(240); }],
		["up60x2", function () { Editor.WheelUp(60); Editor.WheelUp(60); }],
		["up-120", function () { Editor.WheelUp(-120); }],
		["down60up60", function () { Editor.WheelDown(60); Editor.WheelUp(60); }],
		["down60up60down60", function () { Editor.WheelDown(60); Editor.WheelUp(60); Editor.WheelDown(60); }],
		["pageDown0", function () { Editor.WheelPageDown(0); }],
		["pageDown120", function () { Editor.WheelPageDown(120); }],
		["pageDown240", function () { Editor.WheelPageDown(240); }],
		["pageDown60", function () { Editor.WheelPageDown(60); }],
		["pageDown60x2", function () { Editor.WheelPageDown(60); Editor.WheelPageDown(60); }],
		["pageUp0", function () { Editor.WheelPageUp(0); }],
		["pageUp240", function () { Editor.WheelPageUp(240); }],
		["down60page60", function () { Editor.WheelDown(60); Editor.WheelPageDown(60); }],
		["left0", function () { Editor.WheelLeft(0); }],
		["right0", function () { Editor.WheelRight(0); }],
		["pageRight0", function () { Editor.WheelPageRight(0); }],
		["pageLeft0", function () { Editor.WheelPageLeft(0); }]
	];
	var TOPS = [[50, 60], [1, 5], [3, 5], [170, 180], [175, 199], [190, 200]];
	for (var w = 0; w < W.length; w++) {
		for (var t = 0; t < TOPS.length; t++) {
			tryPut("wheel." + W[w][0] + ".top" + TOPS[t][0], function () {
				load(TOPS[t][0], TOPS[t][1], 3);
				var b = view();
				W[w][1]();
				return b + " -> " + view() + " " + sel();
			});
		}
	}
	tryPut("wheel.selection", function () { load(50, 60, 3); Editor.MoveCursor(62, 5, 1); Editor.WheelDown(0); return view() + " " + sel(); });
	tryPut("wheel.lock", function () { load(50, 60, 3); Editor.BeginSelect(); Editor.WheelDown(0); var r = view() + " " + sel(); Editor.Down(); r += " | " + view() + " " + sel(); Editor.CancelMode(); return r; });
	tryPut("wheel.wrap", function () {
		load(1, 1, 1); loaded = false; Editor.ChangeWrapColumn(10); Editor.SetViewTop(30); resetWheel(); Editor.WheelDown(0); var r = view(); Editor.ChangeWrapColumn(120); return r;
	});
	tryPut("wheel.short", function () { loaded = false; setText("a\r\nb\r\nc"); resetWheel(); Editor.WheelDown(0); var r = view(); Editor.WheelPageDown(0); return r + " " + view(); });
});

// 3. Up2・Down2
section("updown2", function () {
	var P = [
		["down2.top", 1, 1, "Down2", 1], ["down2.col", 48, 20, "Down2", 1], ["down2.toShort", 48, 20, "Down2", 2], ["down2.toLong", 49, 20, "Down2", 2],
		["down2.end", 198, 5, "Down2", 1], ["down2.end2", 199, 5, "Down2", 1], ["down2.last", 200, 5, "Down2", 1], ["down2.scroll", 32, 5, "Down2", 4, 10],
		["up2.top", 1, 5, "Up2", 1], ["up2.second", 2, 5, "Up2", 1], ["up2.third", 3, 5, "Up2", 1], ["up2.col", 53, 20, "Up2", 2],
		["up2.scroll", 60, 5, "Up2", 6, 50], ["mix", 60, 20, "Up2Down2", 1]
	];
	for (var i = 0; i < P.length; i++) {
		tryPut(P[i][0], function () {
			// 6 番目は表示の一番上（scroll：キャレットが表示の外に出る。描画を止めていると原版はスクロールしない）
			load(P[i].length > 5 ? P[i][5] : Math.max(1, P[i][1] - 10), P[i][1], P[i][2]);
			var r = [];
			for (var n = 0; n < P[i][4]; n++) {
				if (P[i][3] == "Up2Down2") { Editor.Up2(); r.push(view()); Editor.Down2(); r.push(view()); Editor.Down2(); r.push(view()); }
				else { Editor[P[i][3]](); r.push(view()); }
			}
			return r.join(" ");
		});
	}
	tryPut("down2.wrap", function () {
		load(1, 1, 1); loaded = false; Editor.ChangeWrapColumn(10); at(51, 3); var r = [];
		for (var n = 0; n < 4; n++) { Editor.Down2(); r.push(caret()); }
		Editor.ChangeWrapColumn(120); return r.join(" ");
	});
	tryPut("up2.wrap", function () {
		load(1, 1, 1); loaded = false; Editor.ChangeWrapColumn(10); at(52, 3); var r = [];
		for (var n = 0; n < 4; n++) { Editor.Up2(); r.push(caret()); }
		Editor.ChangeWrapColumn(120); return r.join(" ");
	});
	tryPut("down2.tab", function () { loaded = false; setText("\tab\r\nx\r\nabcdefgh\r\n\t\tz"); at(1, 2); Editor.Down2(); var a = caret(); Editor.Down(); return a + " " + caret(); });
	tryPut("down2.zen", function () { loaded = false; setText("あいうえお\r\nx\r\nabcdefghij"); at(1, 3); Editor.Down2(); var a = caret(); Editor.Up2(); return a + " " + caret(); });
	tryPut("down2.sel", function () { load(1, 5, 3); Editor.MoveCursor(5, 6, 1); Editor.Down2(); return state(); });
	tryPut("down2.overwrite", function () { load(1, 5, 3); Editor.ChgmodINS(); Editor.Down2(); var r = view() + " ins=" + Editor.IsInsMode(); Editor.ChgmodINS(); return r; });
});

finish();
