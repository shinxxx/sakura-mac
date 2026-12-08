// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 88 步（第 11 次全面对照）：検索の開始位置・選択との関係・折り返し再検索・幅 0 のマッチ・ジャンプ・移動履歴。
// SearchNext／SearchPrev をいろいろな開始状態（行頭・マッチの中・マッチの先頭・マッチの直後・行末・空行・TAB の前・EOF・最後の行、
// 選択（マッチと同じ・逆向き・マッチの一部・別の文字・複数行・逆向き複数行）、選択のロック（BeginSelect、順・逆・幅 0）、矩形、行末より右）から、
// いろいろな検索（通常・大小区別・単語・全角・正規表現の ^ $ x* \b 行をまたぐ 後読み 欲張り 空行、見つからない）で 1 回・2 回。
// 先頭（末尾）から再検索（0x20）、幅 0 のマッチを続けて検索、折り返した行の上の検索、空の検索文字列（前の検索を使う）・0x1000、
// 見つからないときのメッセージ（0x08）、Jump（折り返し単位・改行単位・範囲外・選択中・ロック中・矩形）、移動履歴（MoveHistPrev/Next）、SearchStartPos。
// それぞれキャレット・選択を記録する（文書は変えない）。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare88）が実行して compare88-mac/macros/ に書く。
// Windows：CI の compare88-windows が windows-macro.ps1 で実行して compare88-windows/macros/ に書く。比べるのは compare88/compare88.py。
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
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return esc(a.join(""));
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
Editor.ChangeType(2);	// テキスト（Types(1)）
Editor.ChangeTabWidth(4);
Editor.SetDrawSwitch(0);

var U = Editor.GetDefaultCharLength();	// 半角 1 桁のレイアウトの単位
// 1:半角 2:TAB と全角 3:空行 4:x で囲む・_ でつなぐ 5:半角カナと全角・続けて abcabc 6:aaaa 7:最後の行（改行なし）
var BASE = "abc abc ABC\r\n\tabc あいう abc\r\n\r\nxabcx abc_abc\r\nｱｲｳ abc ＡＢＣ abcabc\r\naaaa abc\r\nlast abc";
// 検索のオプションに 0x1000（マクロ専用：検索オプションを元に戻す）と 0x800（履歴に登録しない）を足す
var KEEP = 0x1000 | 0x800;

function at(line, col) {
	Editor.CancelMode();
	Editor.MoveCursor(line, col, 0);
}
// レイアウトの (行, 桁) にキャレットを置く（行末より右でも。第 82 步と同じ）
function goLayout(line, col) {
	Editor.CancelMode();
	Editor.MoveCursor(line, 1, 0);
	Editor.BeginBoxSelect();
	Editor.MoveCursorLayout(line, 1 + (col - 1) * U, 0);
}
// 開始状態：[名前, 種類, 行, 桁, 行, 桁]。
// at＝キャレットだけ（論理の桁）、eof＝GoFileEnd、sel＝通常の選択、lock＝BeginSelect してから移動（選択のロック。桁が同じなら幅 0）、
// box＝矩形（レイアウトの半角の桁）、beyond＝行末より右（レイアウトの半角の桁）
var STARTS = [
	["top", "at", 1, 1],
	["inMatch", "at", 1, 2],
	["atMatch", "at", 1, 5],
	["afterMatch", "at", 1, 8],
	["eol", "at", 1, 12],
	["tabLine", "at", 2, 1],
	["afterTab", "at", 2, 2],
	["emptyLine", "at", 3, 1],
	["kana", "at", 5, 3],
	["lastLine", "at", 7, 6],
	["eof", "eof"],
	["selMatch", "sel", 1, 5, 1, 8],
	["selMatchRev", "sel", 1, 8, 1, 5],
	["selPart", "sel", 1, 6, 1, 7],
	["selOther", "sel", 4, 2, 4, 10],
	["selMulti", "sel", 1, 6, 4, 4],
	["selMultiRev", "sel", 4, 4, 1, 6],
	["lockFwd", "lock", 1, 2, 1, 3],
	["lockBack", "lock", 4, 4, 4, 2],
	["lockEmpty", "lock", 2, 3, 2, 3],
	["box", "box", 1, 2, 4, 8],
	["beyond", "beyond", 1, 20]
];
function start(s) {
	Editor.CancelMode();
	if (s[1] == "at") {
		at(s[2], s[3]);
	} else if (s[1] == "eof") {
		Editor.GoFileEnd();
	} else if (s[1] == "sel") {
		// MoveCursor の 1（選択して移動）だけで選択する：ロックしない（BeginSelect は使わない）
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
// 検索：[名前, 検索文字列, オプション]
var KEYS = [
	["plain", "abc", 0],
	["case", "ABC", 2],
	["word", "abc", 1],
	["zen", "あいう", 0],
	["reHead", "^", 4],
	["reTail", "$", 4],
	["reZero", "x*", 4],
	["reB", "\\b", 4],
	["reCross", "c\\r\\n", 4],
	["reLook", "(?<=a)a", 4],
	["reGreedy", "a.*c", 4],
	["reEmpty", "^$", 4],
	["last", "last", 0],
	["none", "zzz", 0]
];

// 1. 開始状態 × 検索 × 次・前（1 回目・2 回目）。選択のロックからはそのあと Right で、ロックが残るかを見る
section("start", function () {
	setText(BASE);
	var DIRS = ["SearchNext", "SearchPrev"];
	for (var k = 0; k < KEYS.length; k++) {
		for (var s = 0; s < STARTS.length; s++) {
			for (var d = 0; d < DIRS.length; d++) {
				var name = DIRS[d] + "." + KEYS[k][0] + "@" + STARTS[s][0];
				var ok = true;
				tryPut(name, function () {
					start(STARTS[s]);
					Editor[DIRS[d]](KEYS[k][1], KEYS[k][2] | KEEP);
					return state();
				});
				tryPut(name + ".2", function () {
					Editor[DIRS[d]](KEYS[k][1], KEYS[k][2] | KEEP);
					return state();
				});
				if (STARTS[s][1] == "lock") {
					tryPut(name + ".right", function () {
						Editor.Right();
						return state();
					});
				}
			}
		}
	}
	Editor.CancelMode();
});

// 2. 先頭（末尾）から再検索（0x20）：端の近くから
section("wrap", function () {
	setText(BASE);
	var WK = [KEYS[0], KEYS[4], KEYS[5], KEYS[12], KEYS[13]];
	var WS = [STARTS[0], STARTS[9], STARTS[10], STARTS[11], STARTS[17], STARTS[20]];
	var DIRS = ["SearchNext", "SearchPrev"];
	for (var k = 0; k < WK.length; k++) {
		for (var s = 0; s < WS.length; s++) {
			for (var d = 0; d < DIRS.length; d++) {
				var name = "wrap." + DIRS[d] + "." + WK[k][0] + "@" + WS[s][0];
				tryPut(name, function () {
					start(WS[s]);
					Editor[DIRS[d]](WK[k][1], WK[k][2] | 0x20 | KEEP);
					return state();
				});
				tryPut(name + ".2", function () {
					Editor[DIRS[d]](WK[k][1], WK[k][2] | 0x20 | KEEP);
					return state();
				});
			}
		}
	}
	Editor.CancelMode();
});

// 3. 続けて検索（幅 0 のマッチが進むか）：先頭から次へ 12 回・最後から前へ 12 回（止まったら終わり）
function repeat(cmd, key, flags, n) {
	var a = [];
	var prev = "";
	for (var i = 0; i < n; i++) {
		Editor[cmd](key, flags | KEEP);
		var now = state();
		a.push(now);
		if (now == prev) break;
		prev = now;
	}
	return a.join(" | ");
}
section("repeat", function () {
	setText(BASE);
	var RK = [["plain", "abc", 0], ["reHead", "^", 4], ["reTail", "$", 4], ["reZero", "x*", 4], ["reB", "\\b", 4], ["reEmpty", "^$", 4],
		["reLook", "(?<=a)a", 4], ["reAhead", "a(?=a)", 4], ["reOpt", "a?", 4], ["reNl", "\\n", 4], ["reEnd", "\\z", 4], ["reStart", "\\A", 4]];
	for (var k = 0; k < RK.length; k++) {
		tryPut("repeat.next." + RK[k][0], function () { at(1, 1); return repeat("SearchNext", RK[k][1], RK[k][2], 12); });
		tryPut("repeat.prev." + RK[k][0], function () { Editor.CancelMode(); Editor.GoFileEnd(); return repeat("SearchPrev", RK[k][1], RK[k][2], 12); });
		tryPut("repeat.wrap." + RK[k][0], function () { at(6, 1); return repeat("SearchNext", RK[k][1], RK[k][2] | 0x20, 8); });
	}
	Editor.CancelMode();
});

// 4. 折り返した行の上の検索（指定桁 10 で折り返す）
section("wrapped", function () {
	var TEXT = "abc def abc ghi abc jkl\r\nあいうえおabcかきくけこabc\r\n\tabc\tabc\tabc\r\nend";
	setText(TEXT);
	tryPut("wrapped.method", function () { Editor.TextWrapMethod(1); return "ok"; });
	tryPut("wrapped.wrap", function () { Editor.ChangeWrapColumn(10); return Editor.ChangeWrapColumn(0); });
	// レイアウトの行頭から（2・3・4 行目は 1 行目の折り返し）
	var LS = [[1, 1], [2, 1], [2, 3], [3, 1], [4, 1], [5, 1], [6, 1], [7, 1], [8, 1]];
	for (var i = 0; i < LS.length; i++) {
		var name = "wrapped@L" + LS[i][0] + "." + LS[i][1];
		tryPut(name + ".pos", function () { Editor.CancelMode(); Editor.MoveCursorLayout(LS[i][0], 1 + (LS[i][1] - 1) * U, 0); return state(); });
		tryPut(name + ".next", function () { Editor.CancelMode(); Editor.MoveCursorLayout(LS[i][0], 1 + (LS[i][1] - 1) * U, 0); Editor.SearchNext("abc", KEEP); return state(); });
		tryPut(name + ".prev", function () { Editor.CancelMode(); Editor.MoveCursorLayout(LS[i][0], 1 + (LS[i][1] - 1) * U, 0); Editor.SearchPrev("abc", KEEP); return state(); });
		tryPut(name + ".head", function () { Editor.CancelMode(); Editor.MoveCursorLayout(LS[i][0], 1 + (LS[i][1] - 1) * U, 0); Editor.SearchNext("^", 4 | KEEP); return state(); });
		tryPut(name + ".tail", function () { Editor.CancelMode(); Editor.MoveCursorLayout(LS[i][0], 1 + (LS[i][1] - 1) * U, 0); Editor.SearchPrev("$", 4 | KEEP); return state(); });
	}
	tryPut("wrapped.repeat", function () { at(1, 1); return repeat("SearchNext", "abc", 0, 12); });
	tryPut("wrapped.repeatHead", function () { at(1, 1); return repeat("SearchNext", "^", 4, 12); });
	tryPut("wrapped.repeatPrev", function () { Editor.CancelMode(); Editor.GoFileEnd(); return repeat("SearchPrev", "abc", 0, 12); });
	// 折り返しをまたぐマッチ（"c def a" は 1 行目の 1 つ目の折り返しをまたぐ）
	tryPut("wrapped.across", function () { at(1, 1); Editor.SearchNext("c def a", KEEP); return state(); });
	tryPut("wrapped.across2", function () { at(1, 1); Editor.SearchNext("おabcか", KEEP); return state(); });
	Editor.ChangeWrapColumn(120);
	Editor.CancelMode();
});

// 5. 空の検索文字列（前の検索を使う）・0x1000 で戻したオプション・見つからないときのメッセージ・正しくない正規表現
section("key", function () {
	setText(BASE);
	tryPut("key.first", function () { at(1, 1); Editor.SearchNext("abc", 0); return state(); });
	tryPut("key.emptyNext", function () { Editor.SearchNext("", 0); return state(); });
	tryPut("key.emptyPrev", function () { Editor.SearchPrev("", 0); return state(); });
	tryPut("key.keepThenEmpty", function () { at(1, 1); Editor.SearchNext("ABC", 2 | 0x1000); Editor.SearchNext("", 0); return state(); });
	tryPut("key.regexThenEmpty", function () { at(1, 1); Editor.SearchNext("a+", 4); Editor.SearchNext("", 0); return state(); });
	tryPut("key.emptyWithFlags", function () { at(1, 1); Editor.SearchNext("ABC", 2); at(1, 1); Editor.SearchNext("", 0); return state(); });
	tryPut("key.wordThenEmpty", function () { at(4, 1); Editor.SearchNext("abc", 1); Editor.SearchNext("", 0); return state(); });
	tryPut("key.notFoundMsg", function () { at(1, 1); Editor.SearchNext("zzz", 8 | KEEP); return state(); });
	tryPut("key.notFoundMsgPrev", function () { at(1, 1); Editor.SearchPrev("zzz", 8 | KEEP); return state(); });
	tryPut("key.notFoundMsgSel", function () { start(STARTS[11]); Editor.SearchNext("zzz", 8 | KEEP); return state(); });
	tryPut("key.notFoundMsgLock", function () { start(STARTS[17]); Editor.SearchNext("zzz", 8 | KEEP); return state(); });
	tryPut("key.badRegex", function () { at(1, 1); Editor.SearchNext("(abc", 4 | KEEP); return state(); });
	tryPut("key.badRegexThenEmpty", function () { Editor.SearchNext("", 0); return state(); });
	Editor.CancelMode();
});

// 6. Jump（折り返し単位 0・改行単位 1・PL/SQL 2・3）× 行 × 開始状態（キャレット・選択・ロック・矩形）
section("jump", function () {
	var TEXT = "line1\r\nabcdefghijklmnopqrstuvwxyz\r\nline3\r\nあいうえおかきくけこさしすせそ\r\nline5\r\n\r\nline7\r\n0123456789012345678901234567890\r\nline9\r\nlast";
	setText(TEXT);
	tryPut("jump.method", function () { Editor.TextWrapMethod(1); return "ok"; });
	tryPut("jump.wrap", function () { Editor.ChangeWrapColumn(10); return Editor.ChangeWrapColumn(0); });
	var JL = [-1, 0, 1, 2, 3, 4, 5, 7, 9, 10, 12, 16, 17, 20, 99];
	var JS = [["caret", "at", 5, 3], ["sel", "sel", 1, 2, 1, 4], ["lock", "lock", 1, 2, 1, 4], ["box", "box", 1, 2, 3, 4]];
	for (var o = 0; o < 2; o++) {
		for (var j = 0; j < JL.length; j++) {
			for (var s = 0; s < JS.length; s++) {
				if (s > 0 && j != 0 && j != 4 && j != 10 && j != 14) continue;	// 選択・ロック・矩形は行を絞る
				tryPut("Jump(" + JL[j] + "," + o + ")@" + JS[s][0], function () {
					start(JS[s]);
					Editor.Jump(JL[j], o);
					return state();
				});
			}
		}
	}
	tryPut("Jump(3,2)", function () { at(1, 1); Editor.Jump(3, 2); return state(); });
	tryPut("Jump(3,3)", function () { at(1, 1); Editor.Jump(3, 3); return state(); });
	tryPut("Jump(5)", function () { at(1, 1); Editor.Jump(5); return state(); });
	Editor.ChangeWrapColumn(120);
	Editor.CancelMode();
});

// 7. 移動履歴（検索・ジャンプで積まれる位置）と SearchStartPos
section("hist", function () {
	setText(BASE);
	tryPut("hist.build", function () {
		at(1, 1);
		Editor.MoveHistSet();
		Editor.SearchNext("abc", KEEP);
		Editor.SearchNext("abc", KEEP);
		Editor.Jump(6, 1);
		Editor.SearchNext("abc", KEEP);
		Editor.SearchPrev("x", KEEP);
		return state();
	});
	tryPut("hist.prev", function () {
		var a = [];
		for (var i = 0; i < 7; i++) { Editor.MoveHistPrev(); a.push(state()); }
		return a.join(" | ");
	});
	tryPut("hist.next", function () {
		var a = [];
		for (var i = 0; i < 7; i++) { Editor.MoveHistNext(); a.push(state()); }
		return a.join(" | ");
	});
	tryPut("hist.notFound", function () {
		at(2, 3);
		Editor.MoveHistSet();
		at(4, 2);
		Editor.SearchNext("zzz", KEEP);
		Editor.MoveHistPrev();
		return state();
	});
	var SP = [
		["afterNext", function () { at(2, 3); Editor.SearchNext("abc", KEEP); }],
		["afterNext2", function () { at(2, 3); Editor.SearchNext("abc", KEEP); Editor.SearchNext("abc", KEEP); }],
		["afterPrev", function () { at(4, 4); Editor.SearchPrev("abc", KEEP); }],
		["afterSel", function () { start(STARTS[14]); Editor.SearchNext("abc", KEEP); }],
		["afterLock", function () { start(STARTS[18]); Editor.SearchNext("abc", KEEP); }],
		["afterWrap", function () { at(7, 6); Editor.SearchNext("abc", 0x20 | KEEP); Editor.SearchNext("abc", 0x20 | KEEP); }],
		["afterNotFound", function () { at(3, 1); Editor.SearchNext("zzz", KEEP); }],
		["afterMove", function () { at(2, 3); Editor.SearchNext("abc", KEEP); at(6, 2); }],
		["afterJump", function () { at(2, 3); Editor.SearchNext("abc", KEEP); Editor.Jump(5, 1); }]
	];
	for (var i = 0; i < SP.length; i++) {
		tryPut("SearchStartPos." + SP[i][0], function () {
			SP[i][1]();
			Editor.SearchStartPos();
			return state();
		});
	}
	Editor.CancelMode();
});

finish();
