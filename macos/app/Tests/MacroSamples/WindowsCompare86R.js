// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 86 步（第 10 次全面对照）：置換の範囲・置換対象・連続置換・クリップボードから貼り付け。
// ReplaceAll の「選択範囲」（0x80）をいろいろな選択（行の途中・複数行・行単位・最後まで・逆向き・全部・矩形 3 種）で、
// 置換対象（0x100 前に挿入・0x200 後に追加・0x300 行削除）、「すべて置換は置換の繰返し」（0x400）、クリップボードから貼り付け（0x40、通常・複数行・矩形・行モード）、
// Replace（1 つ置換）を続けて押したとき。それぞれ全文・キャレット・選択を記録し、1 回取り消す（.undo）。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare86）が実行して compare86-mac/macros/ に書く。
// Windows：CI の compare86-windows が windows-macro.ps1 で実行して compare86-windows/macros/ に書く。比べるのは compare86/compare86.py。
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
	return docText() + " @" + caret() + " " + sel();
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
// 1:半角 2:TAB と全角 3:空行 4:x で囲む 5:半角カナと全角・続けて abcabc 6:aaaa（連続置換） 7:最後の行（改行なし）
var BASE = "abc abc ABC\r\n\tabc あいう abc\r\n\r\nxabcx abc\r\nｱｲｳ abc ＡＢＣ abcabc\r\naaaa abc\r\nlast abc";
// 置換・検索のオプションに 0x1000（マクロ専用：検索オプションを元に戻す）を足す（第 84 步の代码审查と同じ）
var KEEP = 0x1000;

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
// 選択の作り方：[名前, 種類, 行, 桁, 行, 桁]。
// 種類 file＝選択なしで「ファイル全体」（0x80 を付けない）、none＝選択なしで 0x80、sel＝通常の選択（桁は論理の桁）、all＝すべて選択、box＝矩形（桁はレイアウトの半角の桁）
var SELS = [
	["file", "file"],
	["none", "none"],
	["inLine", "sel", 1, 5, 1, 8],
	["cutMatch", "sel", 1, 5, 1, 7],
	["midToMid", "sel", 1, 6, 4, 4],
	["lines", "sel", 2, 1, 5, 1],
	["lineMid", "sel", 4, 2, 4, 10],
	["toEOF", "sel", 5, 1, 7, 9],
	["reverse", "sel", 4, 4, 1, 6],
	["all", "all"],
	["box", "box", 1, 2, 6, 8],
	["boxCut", "box", 2, 3, 5, 12],
	["boxWide", "box", 1, 9, 7, 30]
];
function makeSel(s) {
	Editor.CancelMode();
	if (s[1] == "file" || s[1] == "none") {
		at(1, 1);
	} else if (s[1] == "sel") {
		at(s[2], s[3]);
		Editor.BeginSelect();
		Editor.MoveCursor(s[4], s[5], 1);
	} else if (s[1] == "all") {
		Editor.SelectAll();
	} else {
		goLayout(s[2], s[3]);
		Editor.BeginBoxSelect();
		Editor.MoveCursorLayout(s[4], 1 + (s[5] - 1) * U, 2);	// 2：矩形選択
	}
	return s[1] == "file" ? 0 : 0x80;
}
// text にして、選択を作って ReplaceAll。そのあとの状態と、1 回取り消したあと
// （何も置換しなかったときは取り消しが setText の挿入を戻して空の文書になる。原版は何も置換しないと取り消しの単位を作らないので、それも比べている）
function replaceAll(name, s, key, rep, flags, text) {
	tryPut(name, function () {
		setText(text === undefined ? BASE : text);
		var area = makeSel(s);
		Editor.ReplaceAll(key, rep, flags | area | KEEP);
		return state();
	});
	tryPut(name + ".undo", function () {
		Editor.Undo();
		return state();
	});
}

// 1. 選択範囲 × 検索・置換の文字：[名前, 検索, 置換後, オプション]
section("area", function () {
	var P = [
		["plain", "abc", "X", 0], ["delete", "abc", "", 0], ["longer", "abc", "LONG_", 0], ["crlf", "abc", "1\r\n2", 0],
		["case", "ABC", "U", 2], ["word", "abc", "W", 1], ["reHead", "^", ">", 4], ["reTail", "$", "<", 4],
		["reHeadAbc", "^abc", "S", 4], ["reTailC", "c$", "E", 4], ["reGreedy", "a.*c", "G", 4], ["reSpace", "\\s+", "_", 4],
		["reEol", "c\\r\\n", "c|", 4], ["reBehind", "(?<=x)abc", "L", 4], ["reGroup", "(a)(b)", "$2$1", 4], ["reZero", "x*", "-", 4],
		["notFound", "zzz", "Y", 0x08]
	];
	for (var i = 0; i < P.length; i++) {
		for (var j = 0; j < SELS.length; j++) {
			replaceAll("ReplaceAll." + P[i][0] + "@" + SELS[j][0], SELS[j], P[i][1], P[i][2], P[i][3]);
		}
	}
});

// 2. 置換対象：0x100 見つかった文字列の前に挿入・0x200 後に追加・0x300 行削除
section("target", function () {
	var T = [["insert", 0x100], ["append", 0x200], ["deleteLine", 0x300]];
	var P = [["plain", "abc", "[", 0], ["reHead", "^", "#", 4], ["reTailC", "c$", "]", 4]];
	for (var t = 0; t < T.length; t++) {
		for (var i = 0; i < P.length; i++) {
			for (var j = 0; j < SELS.length; j++) {
				replaceAll("ReplaceAll." + T[t][0] + "." + P[i][0] + "@" + SELS[j][0], SELS[j], P[i][1], P[i][2], P[i][3] | T[t][1]);
			}
		}
	}
});

// 3. クリップボードから貼り付ける（0x40）：クリップボードの種類 × 選択。置換後の文字（引数）は使わない
section("paste", function () {
	var C = [["normal", 0, "P"], ["multi", 0, "P1\r\nP2"], ["box", 1, "B1\r\nB2"], ["line", 2, "L\r\n"], ["empty", 0, ""]];
	var S = [SELS[0], SELS[2], SELS[4], SELS[10]];
	var T = [["", 0], [".insert", 0x100], [".append", 0x200], [".deleteLine", 0x300]];
	for (var c = 0; c < C.length; c++) {
		for (var t = 0; t < T.length; t++) {
			for (var j = 0; j < S.length; j++) {
				var name = "ReplaceAll.paste." + C[c][0] + T[t][0] + "@" + S[j][0];
				Editor.SetClipboard(C[c][1], C[c][2]);
				replaceAll(name, S[j], "abc", "IGNORED", 0x40 | T[t][1]);
				tryPut(name + ".clip", function () { return esc(Editor.GetClipboard(0)); });
			}
		}
	}
});

// 4. 「すべて置換」は置換の繰返し（0x400）：一括置換と連続置換で結果が変わる検索
section("consecutive", function () {
	var P = [
		["behind", "(?<=a)a", "b", 4], ["headA", "^a", "", 4], ["double", "a", "aa", 0], ["half", "aa", "a", 0],
		["head", "^", "#", 4], ["anchorG", "\\Ga", "b", 4], ["tail", "a$", "", 4], ["empty", "a*", "-", 4]
	];
	var S = [SELS[0], SELS[5], SELS[9], SELS[10], ["line6", "sel", 6, 1, 6, 5]];
	for (var i = 0; i < P.length; i++) {
		for (var j = 0; j < S.length; j++) {
			replaceAll("ReplaceAll.batch." + P[i][0] + "@" + S[j][0], S[j], P[i][1], P[i][2], P[i][3]);
			replaceAll("ReplaceAll.consecutive." + P[i][0] + "@" + S[j][0], S[j], P[i][1], P[i][2], P[i][3] | 0x400);
		}
	}
});

// 5. Replace（1 つ置換）を 3 回続けて：始め方 × 置換対象（・クリップボード）。1 回ごとに状態、最後に取り消し
section("replace", function () {
	var START = [
		["caret", function () { at(1, 1); }],
		["caretMid", function () { at(1, 6); }],
		["selMatch", function () { at(1, 5); Editor.BeginSelect(); Editor.MoveCursor(1, 8, 1); }],
		["selOther", function () { at(1, 2); Editor.BeginSelect(); Editor.MoveCursor(1, 4, 1); }],
		["selMulti", function () { at(1, 6); Editor.BeginSelect(); Editor.MoveCursor(4, 4, 1); }],
		["box", function () { makeSel(SELS[10]); }],
		["lastLine", function () { at(7, 3); }]
	];
	var T = [["", 0], [".insert", 0x100], [".append", 0x200], [".deleteLine", 0x300], [".paste", 0x40], [".wrap", 0x20]];
	var P = [["plain", "abc", "X", 0], ["reHead", "^", ">", 4]];
	for (var p = 0; p < P.length; p++) {
		for (var t = 0; t < T.length; t++) {
			for (var s = 0; s < START.length; s++) {
				var name = "Replace." + P[p][0] + T[t][0] + "@" + START[s][0];
				Editor.SetClipboard(0, "C");
				// .1 が失敗したら（前の項目の文書のまま続けないように）.2 から後は書かない（第 86 步の代码审查）
				var ok = false;
				tryPut(name + ".1", function () {
					setText(BASE);
					START[s][1]();
					Editor.Replace(P[p][1], P[p][2], P[p][3] | T[t][1] | KEEP);
					ok = true;
					return state();
				});
				if (!ok) continue;
				tryPut(name + ".2", function () { Editor.Replace(P[p][1], P[p][2], P[p][3] | T[t][1] | KEEP); return state(); });
				tryPut(name + ".3", function () { Editor.Replace(P[p][1], P[p][2], P[p][3] | T[t][1] | KEEP); return state(); });
				tryPut(name + ".undo", function () { Editor.Undo(); return state(); });
			}
		}
	}
});

// 6. 置換のあとの検索（置換で検索文字列が変わる・検索オプションは KEEP で戻る）と、選択範囲の置換を 2 回続けたとき
section("after", function () {
	tryPut("afterReplaceAll.SearchNext", function () {
		setText(BASE);
		makeSel(SELS[4]);
		Editor.ReplaceAll("abc", "X", 0x80 | KEEP);
		Editor.SearchNext("abc", KEEP);
		return state();
	});
	tryPut("ReplaceAll.twice@midToMid", function () {
		setText(BASE);
		makeSel(SELS[4]);
		Editor.ReplaceAll("abc", "abcd", 0x80 | KEEP);
		Editor.ReplaceAll("abcd", "Z", 0x80 | KEEP);
		return state();
	});
	tryPut("ReplaceAll.twice@box", function () {
		setText(BASE);
		makeSel(SELS[10]);
		Editor.ReplaceAll("abc", "abcd", 0x80 | KEEP);
		Editor.ReplaceAll("abcd", "Z", 0x80 | KEEP);
		return state();
	});
	tryPut("ReplaceAll.twice@box.undo", function () { Editor.Undo(); return state(); });
	tryPut("ReplaceAll.twice@box.undo2", function () { Editor.Undo(); return state(); });
	tryPut("ReplaceAll.empty", function () {
		setText("");
		Editor.ReplaceAll("^", "#", 4 | KEEP);
		return state();
	});
	// 幅 0 の選択（BeginSelect だけ）で 0x80
	tryPut("ReplaceAll.emptySel", function () {
		setText(BASE);
		at(1, 5);
		Editor.BeginSelect();
		Editor.ReplaceAll("abc", "X", 0x80 | KEEP);
		return state();
	});
});

finish();
