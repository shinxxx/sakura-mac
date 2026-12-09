// 第 100 步：FixMode（文字幅に合わせてスペースを詰める（上書き））。macos/tools/compare100/make_variants100.py が probe100.js から作った（手で直さない）
// SAKURA-INI: Common	bOverWriteFixMode	1
// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 100 步（第 17 次全面対照）：入力の通り道の違い（Char＝原版 Command_WCHAR・CharIme＝Command_IME_CHAR・
// InsText＝Command_INSTEXT。原版では挿入モードの入力法の確定は WM_IME_COMPOSITION → F_INSTEXT_W、
// 上書きモードの入力法の確定は WM_IME_CHAR → F_IME_CHAR）を、置く場所・選択・矩形選択・上書き・行末より右・折り返しで比べる。
// CharIme の上位バイトが 0 の文字（}・é・改行など）は原版では Command_WCHAR に回る（スマートインデント・オートインデントも）。
// サロゲートペアの半分ずつの Char・CharIme、全角の ｝・全角空白、取り消しの単位も。
// このファイルはひな形。macos/tools/compare100/make_variants100.py が設定ごとに
// app/Tests/MacroSamples/WindowsCompare100I_<番号><名前>.js を作る（頭の「// SAKURA-INI: 節<TAB>キー<TAB>値」が変える設定）。
// それぞれ入力後の全文・キャレット・選択と、取り消し 1 回後の全文・キャレット、入力前に戻るまでの取り消しの回数を書く。
// Windows：compare100-windows が windows-default.ini にその設定を入れた sakura.ini で sakura.exe を起動して実行。
// Mac：Step64DumpTests.testMacros がその設定を EditorCore.setCommonSetting で入れて実行（終わったら戻す）。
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
function hex4(c) {
	var h = c.toString(16).toUpperCase();
	while (h.length < 4) h = "0" + h;
	return h;
}
// 見えない文字・サロゲート・結合文字などは <U+XXXX> で書く（両方で同じ形になるように）
function esc(s) {
	s = String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>")
		.replace(/　/g, "<ZSP>");
	var o = "";
	for (var i = 0; i < s.length; i++) {
		var c = s.charCodeAt(i);
		if (c < 0x20 || c == 0x7F || (c >= 0x80 && c < 0xA0) || (c >= 0x0300 && c < 0x0370) || (c >= 0x2000 && c < 0x2070)
			|| (c >= 0xD800 && c < 0xE000) || (c >= 0xFE00 && c < 0xFE10) || c == 0xFEFF || c == 0x3099 || c == 0x309A || c == 0xFFFD)
			o += "<U+" + hex4(c) + ">";
		else
			o += s.charAt(i);
	}
	return o;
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
// 入力。op は「c:文字列」（Char を 1 文字ずつ。\n は 13）・「i:文字列」（CharIme を 1 文字ずつ）・
// 「t:文字列」（InsText 1 回）・「C:16 進,16 進」「I:16 進,16 進」（コードを直に Char・CharIme）。「|」で区切って続ける
function input(ops) {
	var list = ops.split("|");
	for (var k = 0; k < list.length; k++) {
		var op = list[k], kind = op.charAt(0), s = op.substring(2);
		var i;
		if (kind == "c" || kind == "i") {
			for (i = 0; i < s.length; i++) {
				var c = s.charCodeAt(i);
				if (c == 10) c = 13;
				if (kind == "c") Editor.Char(c); else Editor.CharIme(c);
			}
		} else if (kind == "t") {
			Editor.InsText(s.replace(/\n/g, "\r\n"));
		} else if (kind == "C" || kind == "I") {
			var codes = s.split(",");
			for (i = 0; i < codes.length; i++) {
				if (kind == "C") Editor.Char(parseInt(codes[i], 16)); else Editor.CharIme(parseInt(codes[i], 16));
			}
		}
	}
}
// タイプ（ChangeType の番号）を変えて文書を text にする（改行は CRLF）
function setText(typeNo, text) {
	Editor.CancelMode();
	if (!Editor.IsInsMode()) Editor.ChgmodINS();
	Editor.ChangeType(typeNo);
	Editor.SelectAll();
	Editor.Delete();
	if (text != "") Editor.InsText(text.replace(/\n/g, "\r\n"));
	Editor.GoFileTop();
	Editor.CancelMode();
}
function finish() {
	Editor.ChangeWrapColumn(120);
	Editor.ChangeTabWidth(4);
	setText(2, "");
	Editor.SetDrawSwitch(1);
	Editor.InsText(R.join("\r\n"));
}

var CPP = 3, TEXT = 2;	// ChangeType の番号（Types(2)・Types(1)）
// [名前, タイプ, 文書, 行, 桁（0：行末）, 入力, 追加]
// 追加：ovr＝上書きモード、sel:行:桁:行:桁＝選択、box:行:桁:行:桁＝矩形選択（レイアウト桁）、
// lay＝桁をレイアウトの桁として MoveCursorLayout（行末より右）、wrap:N＝折り返し桁、tab:N＝TAB 幅
var F = "int f() {\n";
var T2 = "abcdef\nあいうえ\n\tx\ny";
var CASES = [
	// ----- 全角の CharIme（原版 Command_IME_CHAR）・同じ文字の InsText（挿入モードの入力法の確定）・Char -----
	["ime.mid", TEXT, T2, 1, 3, "i:あ", ""],
	["ime.lineEnd", TEXT, T2, 1, 0, "i:あ", ""],
	["ime.lineTop", TEXT, T2, 2, 1, "i:あ", ""],
	["ime.beforeTab", TEXT, T2, 3, 1, "i:あ", ""],
	["ime.eofLine", TEXT, T2, 4, 0, "i:あ", ""],
	["ime.emptyDoc", TEXT, "", 1, 1, "i:あ", ""],
	["ime.three", TEXT, T2, 1, 3, "i:あいう", ""],
	["ime.sel", TEXT, T2, 1, 1, "i:あ", "sel:1:2:1:5"],
	["ime.selRev", TEXT, T2, 1, 1, "i:あ", "sel:1:5:1:2"],
	["ime.selLines", TEXT, T2, 1, 1, "i:あ", "sel:1:3:2:3"],
	["ime.box", TEXT, T2, 1, 1, "i:あ", "box:1:2:2:4"],
	["ime.boxZero", TEXT, T2, 1, 1, "i:あ", "box:1:3:3:3"],
	["ime.boxShort", TEXT, T2, 1, 1, "i:あ", "box:1:5:4:6"],
	["ime.beyondEol", TEXT, T2, 1, 10, "i:あ", "lay"],
	["ime.beyondEolEof", TEXT, T2, 4, 5, "i:あ", "lay"],
	["ime.wrap", TEXT, "abcdefghij\nx", 1, 10, "i:あ", "wrap:10"],
	["ime.wrapZen", TEXT, "あいうえおかきくけこ\nx", 1, 5, "i:さ", "wrap:10"],
	["ins.mid", TEXT, T2, 1, 3, "t:あ", ""],
	["ins.three", TEXT, T2, 1, 3, "t:あいう", ""],
	["ins.sel", TEXT, T2, 1, 1, "t:あ", "sel:1:2:1:5"],
	["ins.box", TEXT, T2, 1, 1, "t:あ", "box:1:2:2:4"],
	["ins.boxLines", TEXT, T2, 1, 1, "t:あ\nい", "box:1:2:2:4"],
	["ins.beyondEol", TEXT, T2, 1, 10, "t:あ", "lay"],
	["ins.twice", TEXT, T2, 1, 3, "t:あ|t:い", ""],
	["char.zen", TEXT, T2, 1, 3, "c:あ", ""],
	["char.zenThree", TEXT, T2, 1, 3, "c:あいう", ""],
	["char.zenBox", TEXT, T2, 1, 1, "c:あ", "box:1:2:2:4"],
	// ----- 上書きモード -----
	["ovr.imeOnHan", TEXT, T2, 1, 2, "i:あ", "ovr"],
	["ovr.imeOnHanEnd", TEXT, T2, 1, 6, "i:あ", "ovr"],
	["ovr.imeOnZen", TEXT, T2, 2, 2, "i:か", "ovr"],
	["ovr.imeOnTab", TEXT, T2, 3, 1, "i:あ", "ovr"],
	["ovr.imeAtEol", TEXT, T2, 1, 0, "i:あ", "ovr"],
	["ovr.imeAtEof", TEXT, T2, 4, 0, "i:あ", "ovr"],
	["ovr.imeThree", TEXT, T2, 1, 2, "i:あいう", "ovr"],
	["ovr.imeHanBeforeTab", TEXT, "a\tb", 1, 1, "i:あ", "ovr"],
	["ovr.imeHanBeforeEol", TEXT, "ab\ncd", 1, 2, "i:あ", "ovr"],
	["ovr.imeSel", TEXT, T2, 1, 1, "i:あ", "ovr|sel:1:2:1:5"],
	["ovr.imeBox", TEXT, T2, 1, 1, "i:あ", "ovr|box:1:2:2:4"],
	["ovr.charBox", TEXT, T2, 1, 1, "c:x", "ovr|box:1:2:2:4"],
	["ovr.charBoxZero", TEXT, T2, 1, 1, "c:x", "ovr|box:1:3:3:3"],
	["ovr.insBox", TEXT, T2, 1, 1, "t:xy", "ovr|box:1:2:2:4"],
	["ovr.imeBeyondEol", TEXT, T2, 1, 10, "i:あ", "ovr|lay"],
	["ovr.charHanOnZen", TEXT, T2, 2, 2, "c:x", "ovr"],
	["ovr.charZenOnHan", TEXT, T2, 1, 2, "c:あ", "ovr"],
	["ovr.charAtEol", TEXT, T2, 1, 0, "c:x", "ovr"],
	["ovr.ins", TEXT, T2, 1, 2, "t:あ", "ovr"],
	["ovr.insThree", TEXT, T2, 1, 2, "t:xyz", "ovr"],
	["ovr.zspOnHan", TEXT, T2, 1, 2, "i:　", "ovr"],
	// ----- CharIme の上位バイトが 0 の文字（原版 Command_WCHAR に回る） -----
	["ime.ascii", TEXT, T2, 1, 3, "i:x", ""],
	["ime.latin1", TEXT, T2, 1, 3, "I:E9", ""],
	["ime.latinExt", TEXT, T2, 1, 3, "I:101", ""],
	["ime.cr", TEXT, "\tabc", 1, 0, "I:D", ""],
	["ime.lf", TEXT, "\tabc", 1, 0, "I:A", ""],
	["ime.tab", TEXT, T2, 1, 3, "I:9", ""],
	["ime.crSel", TEXT, T2, 1, 1, "I:D", "sel:1:2:1:5"],
	["ime.asciiBox", TEXT, T2, 1, 1, "i:x", "box:1:2:2:4"],
	["ime.asciiOvr", TEXT, T2, 2, 2, "i:x", "ovr"],
	// ----- C/C++：} などのきっかけの文字を CharIme・InsText・全角で -----
	["cpp.charClose", CPP, F + "\tif (a) {\n\t\tb;\n\t\t", 4, 0, "c:}", ""],
	["cpp.imeClose", CPP, F + "\tif (a) {\n\t\tb;\n\t\t", 4, 0, "i:}", ""],
	["cpp.insClose", CPP, F + "\tif (a) {\n\t\tb;\n\t\t", 4, 0, "t:}", ""],
	["cpp.zenClose", CPP, F + "\tif (a) {\n\t\tb;\n\t\t", 4, 0, "i:｝", ""],
	["cpp.imeCloseOvr", CPP, F + "\t\t\tx", 2, 4, "i:}", "ovr"],
	["cpp.insCloseOvr", CPP, F + "\t\t\tx", 2, 4, "t:}", "ovr"],
	["cpp.imeOpen", CPP, F + "\tif (a)\n\t\t\t", 3, 0, "i:{", ""],
	["cpp.insOpen", CPP, F + "\tif (a)\n\t\t\t", 3, 0, "t:{", ""],
	["cpp.imeColon", CPP, F + "\tswitch (x) {\n\t\t\tcase 1", 3, 0, "i::", ""],
	["cpp.insColon", CPP, F + "\tswitch (x) {\n\t\t\tcase 1", 3, 0, "t::", ""],
	["cpp.imeCr", CPP, "int f() {", 1, 0, "I:D", ""],
	["cpp.insCr", CPP, "int f() {", 1, 0, "t:\n", ""],
	["cpp.insCrIndent", CPP, F + "\t\tx;", 2, 0, "t:\n", ""],
	["text.insCrIndent", TEXT, "\t\tx;", 1, 0, "t:\n", ""],
	["cpp.insCloseBeyond", CPP, F + "\t", 2, 9, "t:}", "lay"],
	["cpp.insWord", CPP, F + "\tif (a) {\n\t\tb;\n\t\t", 4, 0, "t:}x", ""],
	// ----- サロゲートペアの半分ずつ -----
	["sur.charPair", TEXT, T2, 1, 3, "C:D83D,DE00", ""],
	["sur.imePair", TEXT, T2, 1, 3, "I:D83D,DE00", ""],
	["sur.charHigh", TEXT, T2, 1, 3, "C:D83D", ""],
	["sur.imeHigh", TEXT, T2, 1, 3, "I:D83D", ""],
	["sur.imeLow", TEXT, T2, 1, 3, "I:DE00", ""],
	["sur.ins", TEXT, T2, 1, 3, "t:😀", ""],
	["sur.imePairOvr", TEXT, T2, 1, 2, "I:D83D,DE00", "ovr"],
	["sur.insOvr", TEXT, T2, 1, 2, "t:😀", "ovr"],
	["sur.imeOnPairOvr", TEXT, "a😀b", 1, 2, "i:あ", "ovr"],
	["sur.charOnPairOvr", TEXT, "a😀b", 1, 2, "c:x", "ovr"],
	// ----- 取り消しの単位 -----
	["undo.imeMixed", TEXT, T2, 1, 3, "i:あ|c:x|i:い|t:う|c:y", ""],
	["undo.imeThenCr", TEXT, T2, 1, 3, "i:あい|I:D|i:う", ""],
	["undo.insThenChar", TEXT, T2, 1, 3, "t:abc|c:d|t:e", ""],
	["undo.imeOvr", TEXT, T2, 1, 1, "i:あいう", "ovr"]
];

var U = Editor.GetDefaultCharLength();	// 半角 1 桁のレイアウトの単位（MoveCursorLayout の桁）
Editor.SetDrawSwitch(0);
section("cases", function () {
	for (var i = 0; i < CASES.length; i++) {
		var c = CASES[i];
		var name = c[0], opt = c[6];
		try {
			progress(name);
			var wrap = 120, tab = 4;
			var m = /wrap:(\d+)/.exec(opt);
			if (m) wrap = Number(m[1]);
			m = /tab:(\d+)/.exec(opt);
			if (m) tab = Number(m[1]);
			setText(c[1], c[2]);
			Editor.ChangeWrapColumn(wrap);
			Editor.ChangeTabWidth(tab);
			Editor.CancelMode();
			if (opt.indexOf("lay") >= 0) {
				// 行末より右：矩形選択を始めてから MoveCursorLayout（オプション 0。選択は解除され、キャレットはそのレイアウト位置に残る。第 79 步と同じ）
				Editor.MoveCursor(c[3], 1, 0);
				Editor.BeginBoxSelect();
				Editor.MoveCursorLayout(c[3], 1 + (c[4] - 1) * U, 0);
			} else {
				Editor.MoveCursor(c[3], c[4] == 0 ? 1 : c[4], 0);
				if (c[4] == 0) Editor.GoLineEnd();
			}
			m = /sel:(\d+):(\d+):(\d+):(\d+)/.exec(opt);
			if (m) {
				Editor.MoveCursor(Number(m[1]), Number(m[2]), 0);
				Editor.MoveCursor(Number(m[3]), Number(m[4]), 1);
			}
			m = /box:(\d+):(\d+):(\d+):(\d+)/.exec(opt);
			if (m) {
				Editor.MoveCursorLayout(Number(m[1]), 1 + (Number(m[2]) - 1) * U, 0);
				Editor.BeginBoxSelect();
				Editor.MoveCursorLayout(Number(m[3]), 1 + (Number(m[4]) - 1) * U, 2);
			}
			if (opt.indexOf("ovr") >= 0 && Editor.IsInsMode()) Editor.ChgmodINS();
			var initial = docText();
			var before = caret() + " " + sel();
			input(c[5]);
			var after = docText() + " @" + caret() + " " + sel();
			Editor.CancelMode();
			Editor.Undo();
			var undo1 = docText() + " @" + caret();
			// 入力前の文書に戻るまでの取り消しの回数
			var n = 1;
			while (docText() != initial && Editor.IsPossibleUndo() && n < 40) { Editor.Undo(); n++; }
			put(name, before + " -> " + after + " | undo " + undo1 + " | undos " + n);
		} catch (e) {
			put(name, "error=" + e.message);
		}
		if (!Editor.IsInsMode()) Editor.ChgmodINS();
	}
});

finish();
