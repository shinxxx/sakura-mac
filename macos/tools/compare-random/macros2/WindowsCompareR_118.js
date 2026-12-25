// SAKURA-INI: Common	bAddCRLFWhenCopy	1
// SAKURA-INI: Common	bConvertEOLPaste	1
// SAKURA-INI: Common	bNotOverWriteCRLF	0
// SAKURA-INI: Common	bStopsBothEndsWhenSearchParagraph	1
// SAKURA-INI: Types(1)	bAutoIndent_ZENSPACE	0
// SAKURA-INI: Types(1)	bRTrimPrevLine	1
// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// でたらめな順番の対照（第 8 次の全面重測）：編集・移動・選択・矩形選択・変換・検索置換・取り消しの命令を、種から決まるでたらめな順番・引数で
// Windows 版（公式の sakura.exe v2.4.3）と Mac 版で実行し、1 命令ごとのキャレット・選択・文書を書いて比べる（比べるのは compare_random.py）。
// macos/tools/compare-random/make_random.py が作る（手で直さない）。JScript（ES3）で書く。
// 2 回目（template2.js）：1 回目で原因が分かった違い（幅 0 の選択・矩形選択のあとの普通の命令・行末より右のキャレット・絵文字の幅・前の並びまで戻る取り消し）に
// 隠れて見えなかった違いを探すため、そうした状態になったら選択をやめて続ける（settle）。
var SEED = 118, COUNT = 100, STEPS = 14;
var R = [];
var S = SEED;
function rnd(n) { S = (S * 16807) % 2147483647; return S % n; }
function pick(a) { return a[rnd(a.length)]; }
function hex4(c) {
	var h = c.toString(16).toUpperCase();
	while (h.length < 4) h = "0" + h;
	return h;
}
function esc(s) {
	s = String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>").replace(/　/g, "<ZSP>");
	var o = "";
	for (var i = 0; i < s.length; i++) {
		var c = s.charCodeAt(i);
		if (c < 0x20 || c == 0x7F || (c >= 0x80 && c < 0xA0) || (c >= 0x2000 && c < 0x2070) || (c >= 0xD800 && c < 0xE000) || c == 0xFFFD) o += "<U+" + hex4(c) + ">";
		else o += s.charAt(i);
	}
	return o;
}
function docText() {
	var n = Editor.GetLineCount(0), a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return a.join("");
}
// レイアウトの桁（1 始まり）を半角 1 文字の幅で割った桁にする（字の幅はフォントで違うので）
var U = Editor.GetDefaultCharLength();
function column(x) { return Math.round(((x - 1) / U + 1) * 100) / 100; }
function state() {
	var t = Editor.IsTextSelected(), s = Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
	if (t != 0) s += " sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + Editor.GetSelectColmFrom() + "[" + column(Editor.GetSelectColumnFrom()) + "]-"
		+ Editor.GetSelectLineTo() + ":" + Editor.GetSelectColmTo() + "[" + column(Editor.GetSelectColumnTo()) + "])";
	return s + (Editor.IsPossibleUndo() ? " U" : "") + (Editor.IsPossibleRedo() ? " R" : "");
}
var LINES = ["", "", "a", "abc def", "\tif (a) {", "  x = foo(b, c);", "日本語のテキスト", "ｱｲｳ カナ ＡＢＣ", "a.b,c", "word word word word", "1234567890", "  ", "\t",
	"(a[b{c}])", "あいうabcえお", "「引用」　全角", "}", "x", "AbC aBc", "\t\tabc\tdef", "長い行は折り返します。long lines are wrapped here. 折り返しのテスト", "ﾊﾟﾋﾟﾌﾟ ｶﾞ", "// comment", "/* c */ \"s\"", "http://a.invalid/x", "\t\treturn 0;"];
var TEXTS = ["a", "b c", "あ", "漢字", "\r\n", "x\r\ny", "\t", " ", "　", "}", "1\r\n22\r\n333", "}\r\n", "ab\r\n", "\r\nz", "あ\r\nいう\r\n"];
var CODES = [97, 65, 32, 9, 13, 0x3042, 0x7D, 0x29, 0x22, 0x3000, 98];
var KEYS = ["a", "あ", "b", "word", "[a-z]+", "^", "$", "\\s", "(a)(b)", "\\r\\n", "[ぁ-ん]+", "abc", " ", "\\t", "[^a-z]", "a|b", "(?<=a)b", "\\bword\\b", ".+", "\\d+", "\\w+$", "^\\s+", "x*"];
var REPS = ["", "Z", "あ", "$&$&", "a", "\\r\\n", "$1"];
function none() { return []; }
function flag() { return [rnd(2)]; }
function zero() { return [0]; }
function code() { return [pick(CODES)]; }
function text() { return [pick(TEXTS)]; }
function width(y) { return String(Editor.GetLineStr(y)).replace(/[\r\n]+$/, "").length; }
// 行末より右へは行かない
function pos() {
	var y = 1 + rnd(Math.max(1, Editor.GetLineCount(0))), x = rnd(24), w = Editor.GetLineCount(0) ? width(y) : 0;
	return [y, 1 + (x > w ? w : x), rnd(3) == 0 ? 1 : 0];
}
function layoutPos() { return [1 + rnd(Math.max(1, Editor.GetLineCount(0))), 1, rnd(3) == 0 ? 1 : 0]; }
function find() { var k = pick(KEYS); return [k, k.length > 2 && k != "word" && k != "abc" || k == "^" || k == "$" || rnd(3) == 0 ? 4 : pick([0, 0, 2, 1])]; }
function repl() { var f = find(); return [f[0], pick(REPS), f[1] | pick([0, 0, 0, 0x80, 0x100, 0x200, 0x300])]; }
// 重み, 引数を作る関数, 命令の名前
var TABLE = [
	[6, none, "Up Down Left Right"], [2, none, "Up2 Down2 WordLeft WordRight GoFileTop GoFileEnd GoNextParagraph GoPrevParagraph"],
	[3, flag, "GoLineTop GoLineEnd"], [1, zero, "HalfPageUp HalfPageDown PageUp PageDown 1PageUp 1PageDown"], [4, pos, "MoveCursor"], [2, layoutPos, "MoveCursorLayout"],
	[1, none, "SelectWord SelectAll BeginSelect CancelMode"], [2, flag, "SelectLine"],
	[4, none, "Up_Sel Down_Sel Left_Sel Right_Sel"], [2, none, "WordLeft_Sel WordRight_Sel Up2_Sel Down2_Sel"], [1, none, "GoFileTop_Sel GoFileEnd_Sel GoNextParagraph_Sel GoPrevParagraph_Sel GoModifyLineNext_Sel GoModifyLinePrev_Sel"],
	[2, flag, "GoLineTop_Sel GoLineEnd_Sel"], [1, zero, "HalfPageUp_Sel HalfPageDown_Sel PageUp_Sel PageDown_Sel 1PageUp_Sel 1PageDown_Sel"],
	[4, none, "BeginBoxSelect"], [5, zero, "Up_BoxSel Down_BoxSel Left_BoxSel Right_BoxSel"], [1, zero, "WordLeft_BoxSel WordRight_BoxSel Up2_BoxSel Down2_BoxSel GoFileTop_BoxSel GoFileEnd_BoxSel"],
	[1, function () { return [0, 0]; }, "GoLineTop_BoxSel GoLineEnd_BoxSel GoLogicalLineTop_BoxSel HalfPageDown_BoxSel HalfPageUp_BoxSel PageUp_BoxSel PageDown_BoxSel"],
	[8, code, "Char"], [4, code, "CharIme"], [8, text, "InsText"], [2, text, "InsBoxText"], [1, text, "AddTail"],
	[5, none, "Delete DeleteBack"], [2, none, "WordDeleteToStart WordDeleteToEnd WordCut WordDelete LineCutToStart LineCutToEnd LineDeleteToStart LineDeleteToEnd CutLine DeleteLine DuplicateLine"],
	[3, none, "IndentTab UnindentTab IndentSpace UnindentSpace"], [1, none, "LTrim RTrim SortAsc SortDesc Merge"],
	[1, none, "ToLower ToUpper ToHankaku ToHankata ToZenEi ToHanEi ToZenKata ToZenHira HanKataToZenKata HanKataToZenHira TABToSPACE SPACEToTAB"],
	[3, none, "Cut Copy"], [4, zero, "Paste"], [2, zero, "PasteBox"], [1, none, "CopyAddCRLF CopyCRLF CopyLines CopyLinesAsPassage CopyLinesWithLineNumber"],
	[2, find, "SearchNext SearchPrev"], [2, repl, "ReplaceAll Replace"], [1, none, "SearchClearMark GoModifyLineNext GoModifyLinePrev MoveHistSet MoveHistPrev MoveHistNext"], [3, none, "BracketPair"], [1, none, "BookmarkSet BookmarkNext BookmarkPrev"], [1, find, "BookmarkPattern"],
	[8, none, "Undo"], [4, none, "Redo"], [1, none, "ChgmodINS"], [1, function () { return [pick([2, 4, 8])]; }, "ChangeTabWidth"], [1, function () { return [pick([10, 16, 20, 40, 120])]; }, "ChangeWrapColumn"], [1, function () { return [rnd(2)]; }, "TextWrapMethod"], [1, function () { return [pick([1, 1, 2, 3])]; }, "ChgmodEOL"], [1, function () { return [pick([1, 9, 12, 27, 127])]; }, "CtrlCode"],
	[1, function () { return [1 + rnd(Math.max(1, Editor.GetLineCount(0))), 0]; }, "Jump"]
];
var OPS = [];
(function () {
	for (var i = 0; i < TABLE.length; i++) {
		var names = TABLE[i][2].split(" ");
		for (var j = 0; j < names.length; j++) for (var k = 0; k < TABLE[i][0]; k++) OPS.push([names[j], TABLE[i][1]]);
	}
})();
function call(f, a) {
	if (a.length == 0) Editor[f]();
	else if (a.length == 1) Editor[f](a[0]);
	else if (a.length == 2) Editor[f](a[0], a[1]);
	else Editor[f](a[0], a[1], a[2]);
}
function show(f, a) {
	var o = [];
	if (f == "MoveCursorLayout") return a[0] + "," + column(a[1]) + "," + a[2];
	for (var i = 0; i < a.length; i++) o.push(typeof a[i] == "string" ? "'" + esc(a[i]) + "'" : String(a[i]));
	return o.join(",");
}
var MOVE = /^(Up|Down|Left|Right|Up2|Down2|WordLeft|WordRight|GoFileTop|GoFileEnd|GoLineTop|GoLineEnd|HalfPageUp|HalfPageDown|PageUp|PageDown|1PageUp|1PageDown)$/;
function empty() {
	return Editor.IsTextSelected() == 0 || Editor.GetSelectLineFrom() == Editor.GetSelectLineTo() && Editor.GetSelectColumnFrom() == Editor.GetSelectColumnTo();
}
// 選択をやめて、上下の移動のために覚えている桁も今の場所にする（どちらの版でも同じ状態から続ける）
function settle() {
	Editor.CancelMode();
	Editor.MoveCursor(Number(Editor.ExpandParameter("$y")), Number(Editor.ExpandParameter("$x")), 0);
}
// 命令の前：原因の分かっている組み合わせだけ選択をやめてから行う
function prepare(f, lastOp) {
	var t = Editor.IsTextSelected(), lock = Editor.IsTextSelectingLock() != 0, sel = /_Sel$/.test(f), box = /_BoxSel$/.test(f), move = MOVE.test(f);
	if (lock) { if (sel || box || /^Begin/.test(f) || !move && empty()) settle(); return; }
	if (t == 2 && (sel || /^(Search|Begin|GoNextP|GoPrevP|SelectLine|SelectWord|SelectAll)/.test(f))) settle();
	else if (t == 1 && (box || /^(GoNextParagraph|GoPrevParagraph|BeginBoxSelect)$/.test(f) || sel && /^(Indent|Unindent|SelectLine|SearchPrev)/.test(lastOp))) settle();
}
// 命令のあと：幅 0 の選択・矩形選択のあとの普通の命令は、選択をやめてから次へ
function finish(f, wasBox) {
	if (Editor.IsTextSelectingLock() != 0) return;
	if (/Sel$/.test(f)) { if (empty()) settle(); return; }
	if (wasBox || /^[LR]Trim$/.test(f)) settle();
	else if (Editor.IsTextSelected() != 0 && empty()) settle();
}
Editor.SetDrawSwitch(0);
for (var seq = 0; seq < COUNT; seq++) {
	S = (SEED * 1000 + seq) * 7919 % 2147483646 + 1;
	rnd(2); rnd(2);
	var n = rnd(8), a = [], type = pick([2, 2, 2, 3, 1, 5]), wrap = pick([120, 120, 40, 20, 16, 10]), tab = pick([4, 4, 8, 2]);
	for (var i = 0; i < n; i++) a.push(pick(LINES));
	var before = a.join("\r\n"), last, id = "r" + SEED + "." + seq, args, depth, lastOp;
	Editor.CancelMode();
	if (!Editor.IsInsMode()) Editor.ChgmodINS();
	Editor.ChangeType(type);
	Editor.SelectAll();
	Editor.Delete();
	if (before != "") Editor.InsText(before);
	Editor.ChangeWrapColumn(wrap);
	Editor.ChangeTabWidth(tab);
	Editor.BookmarkReset();
	Editor.SearchClearMark();
	Editor.SetClipboard(0, "CL1\r\nCL2");
	Editor.ChgmodEOL(1);
	Editor.GoFileTop();
	args = pos();
	Editor.MoveCursor(args[0], args[1], 0);
	depth = 0;
	lastOp = "";
	last = docText();
	R.push(id + ".0=start type=" + type + " wrap=" + wrap + " tab=" + tab + " -> " + state() + " | " + esc(last));
	for (var step = 1; step <= STEPS; step++) {
		var op = pick(OPS);
		args = op[1]();
		if (op[0] == "Undo" && depth <= 0 || /^[LR]Trim$/.test(op[0]) && Editor.IsPossibleRedo()) op = ["GoFileTop", none], args = [];
		if (/^GoLineEnd/.test(lastOp) && /^Right/.test(op[0])) op = ["Left", none], args = [];
		var line = id + "." + step + "=" + op[0] + "(" + show(op[0], args) + ")";
		try {
			prepare(op[0], lastOp);
			var wasBox = Editor.IsTextSelected() == 2;
			call(op[0], args);
			finish(op[0], wasBox);
			lastOp = op[0];
			var now = docText();
			if (now != last) depth += op[0] == "Undo" ? -1 : 1;
			line += " -> " + state() + " | " + (now == last ? "=" : esc(now));
			if (/^(Cut|Copy|WordCut|LineCut)/.test(op[0])) line += " | clip=" + esc(Editor.GetClipboard(0));
			last = now;
		} catch (e) {
			line += " -> error";
		}
		R.push(line);
	}
	Editor.CancelMode();
	var u = 0;
	while (Editor.IsPossibleUndo() && docText() != before && u < 60) { Editor.Undo(); u++; }
	R.push(id + ".u=undo " + u + " -> " + state() + " | " + (docText() == before ? "same" : esc(docText())));
	u = 0;
	while (Editor.IsPossibleRedo() && u < 60) { Editor.Redo(); u++; }
	R.push(id + ".r=redo " + u + " -> " + state() + " | " + (docText() == last ? "same" : esc(docText())));
}
Editor.CancelMode();
if (!Editor.IsInsMode()) Editor.ChgmodINS();
Editor.ChangeType(2);
Editor.ChangeWrapColumn(10240);
Editor.SelectAll();
Editor.Delete();
Editor.SetDrawSwitch(1);
Editor.InsText(R.join("\r\n"));
