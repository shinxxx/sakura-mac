// 第 92 步：入力補完の「強調キーワードから補完」を ON にした。macos/tools/compare92/make92.py が WindowsCompare92H.js から作った（手で直さない）
// SAKURA-INI: Types(1)	bUseHokanByKeyword	1
// SAKURA-INI: Types(2)	bUseHokanByKeyword	1
// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 92 步（第 13 次全面対照）：入力補完（Complete＝F_HOKAN）。
// 原版 CViewCommander::Command_HOKAN → CEditView::ShowHokanMgr（候補が 1 つなら単語の頭まで消してその候補を入れる）・
// HokanSearchByFile（開いている文書の単語から候補を探す：文字の種類の切れ目、漢字の送り仮名、$@#\ で始まる単語、
// カーソルの単語は除く）・CViewParser::GetLeftWord（キャレットの左の単語。折り返しの行頭では前のレイアウト行の終わり）。
// 候補が 2 つ以上のときは一覧が出るだけで文書は変わらない（マクロからは一覧の中身は見えない）。
// 結果は補完のあとの行・キャレット・選択と、元に戻した（Undo）あとの行・キャレット。
// WindowsCompare92H.js（既定の設定）が元。92HC（英大文字小文字を同一視）・92HK（強調キーワードから補完）は
// macos/tools/compare92/make92.py がこれから作る（頭の SAKURA-INI だけ違う）。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare92H）が実行して compare92-mac/macros/ に書く。
// Windows：CI の compare92-windows が windows-macro.ps1 で実行して compare92-windows/macros/ に書く。比べるのは compare92/compare92.py。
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
	Editor.ChangeType(2);
	Editor.ChangeWrapColumn(120);
	setText("");
	Editor.SetDrawSwitch(1);
	Editor.InsText(R.join("\r\n"));
}
function at(line, col) {
	Editor.CancelMode();
	Editor.MoveCursor(line, col, 0);
}
function lineText(n) {
	return esc(String(Editor.GetLineStr(n)).replace(/[\r\n]+$/, ""));
}

Editor.ChangeType(2);	// テキスト（Types(1)）
Editor.ChangeTabWidth(4);
Editor.SetDrawSwitch(0);

// 候補を探す文書（1〜12 行目）。13 行目からが試す行
var CORPUS = [
	"apple application apply appendix",
	"Banana bandana BANANA band",
	"日本語 日本 日本人 にほんご 日曜日",
	"書き込み 書く 書いた かきこみ 読み込み",
	"$value $var @array #define \\section",
	"foo_bar foo123 foo-baz foo.qux",
	"ＡＢＣ全角 ＡＢＣＤ ｱｲｳｴｵ ｱｲｳ",
	"unique_word_xyz",
	"camelCase CamelCaseWord camel",
	"カタカナ カタログ カタ ラーメン",
	"123abc 4.5e10 0x1F",
	"Ünïcödé ünique éclair"
];
var TOP = CORPUS.length + 1;

// lines（13 行目から）を入れて、(TOP + line, col) で補完する。col を省くとその行の終わり
function hokan(name, lines, line, col, prepare) {
	tryPut("h." + name, function () {
		setText(CORPUS.join("\r\n") + "\r\n" + lines.join("\r\n"));
		var y = TOP + (line || 0);
		var x = col || String(lines[line || 0]).length + 1;
		at(y, x);
		if (prepare) prepare();
		var before = state();
		var text = lineText(y) + " " + Editor.GetLineCount(0);
		Editor.Complete();
		var after = lineText(y) + " @" + state() + " lines=" + Editor.GetLineCount(0);
		var undo = "";
		// 補完で文書が変わったときだけ元に戻す（変わらないときの Undo は文書を作った InsText を戻してしまう）
		if (lineText(y) + " " + Editor.GetLineCount(0) != text && Editor.IsPossibleUndo()) {
			Editor.Undo();
			undo = " undo=" + lineText(y) + " @" + state() + " more=" + Editor.IsPossibleUndo();
		}
		return before + " -> " + after + undo;
	});
}

// 1. 候補の数（1 つなら決まる、0 か 2 つ以上なら変わらない）と単語の切れ目
section("basic", function () {
	var keys = ["appe", "appl", "app", "apple", "a", "uniq", "unique_word_xyz", "unique_word_xyzz", "Ban", "BANA", "ban", "band", "bandan",
		"日本", "日本語", "日本人", "日", "日曜", "書", "書き", "書き込", "読", "読み", "にほ", "かき", "かきこ",
		"$va", "$valu", "$", "@arr", "@", "#def", "\\sec", "\\", "va", "val", "arr", "def", "sec",
		"foo", "foo_", "foo1", "foo-", "baz", "qux", "ＡＢＣ", "ＡＢＣ全", "全", "ｱｲｳｴ", "ｱｲ", "camelC", "Camel", "camel", "CamelCaseW",
		"カタ", "カタロ", "カタカ", "ラー", "ラ", "123", "123a", "4", "0x", "1F", "Ünï", "ün", "éc", "zzz", "ap", "Ap", "APP", "bAn"];
	for (var i = 0; i < keys.length; i++) hokan("key." + keys[i], [keys[i]]);
});

// 2. キャレットの位置・前の文字
section("position", function () {
	hokan("afterSpace", ["apple "]);
	hokan("lineStart", ["appe"], 0, 1);
	hokan("emptyLine", [""]);
	hokan("midWord", ["appeXYZ"], 0, 5);
	hokan("midWord2", ["uniqXYZ more"], 0, 5);
	hokan("afterSymbol", ["x=(appe"]);
	hokan("afterTab", ["\tappe"]);
	hokan("afterZenSpace", ["　appe"]);
	hokan("afterKanji", ["漢字appe"]);
	hokan("afterHira", ["ひらがなappe"]);
	hokan("afterDot", ["obj.appe"]);
	hokan("afterHyphen", ["a-appe"]);
	hokan("afterUnderscore", ["x_appe"]);
	hokan("afterDigit", ["9appe"]);
	hokan("secondWord", ["one two appe"]);
	hokan("prevLine", ["appe", ""], 1, 1);
	hokan("corpusLine", [], -12 + 0, 5);	// 1 行目の「appl」の後ろ（application の途中）
	hokan("corpusWordEnd", [], -12 + 7, 16);	// 8 行目 unique_word_xyz の終わり（同じ単語がほかにない）
	hokan("corpusCamel", [], -12 + 8, 6);	// 9 行目 camel の後ろ
	hokan("sameLineBefore", ["zebra_unique ze"]);
	hokan("sameLineAfter", ["ze zebra_unique"], 0, 3);
	hokan("sameLineTouching", ["zebra_uniquez"], 0, 14);
	hokan("twice", ["xylo_phone xyl"]);
	hokan("long", [new Array(31).join("lonGword") + " lon"]);
	hokan("longKey", [new Array(31).join("lonGword") + " " + new Array(15).join("lonGword") + "lo"]);
	hokan("longKey2", [new Array(31).join("lonGword") + " " + new Array(15).join("lonGword")]);
	hokan("surrogate", ["𠮷野家 𠮷"]);
	hokan("surrogate2", ["𠮷野家 𠮷野"]);
	hokan("combining", ["かﾞき かﾞ"]);
});

// 3. 選択中・選択の固定中・矩形・上書きモード・連続
section("mode", function () {
	hokan("selection", ["appe"], 0, 1, function () { Editor.MoveCursor(TOP, 5, 1); });
	hokan("selectionRev", ["appe"], 0, 5, function () { Editor.MoveCursor(TOP, 2, 1); });
	hokan("selectionOther", ["appe and more"], 0, 10, function () { Editor.MoveCursor(TOP, 6, 1); Editor.MoveCursor(TOP, 5, 1); });
	hokan("lock", ["appe"], 0, 1, function () { Editor.BeginSelect(); Editor.GoLineEnd(); });
	hokan("box", ["appe", "appe"], 0, 1, function () { Editor.BeginBoxSelect(); Editor.Down_BoxSel(); Editor.Right_BoxSel(); Editor.Right_BoxSel(); Editor.Right_BoxSel(); Editor.Right_BoxSel(); });
	hokan("overwrite", ["appeXYZ"], 0, 5, function () { Editor.ChgmodINS(); });
	hokan("overwriteEnd", ["appe"], 0, 5, function () { Editor.ChgmodINS(); });
	tryPut("h.twiceInRow", function () {
		setText(CORPUS.join("\r\n") + "\r\nappe");
		at(TOP, 5);
		Editor.Complete();
		var a = lineText(TOP) + " @" + state();
		Editor.Complete();
		var b = lineText(TOP) + " @" + state();
		Editor.Undo();
		var c = lineText(TOP) + " @" + state();
		Editor.Undo();
		return a + " " + b + " undo1=" + c + " undo2=" + lineText(TOP) + " @" + state();
	});
	tryPut("h.thenType", function () {
		setText(CORPUS.join("\r\n") + "\r\nappe");
		at(TOP, 5);
		Editor.Complete();
		Editor.Char(65);
		Editor.InsText("b");
		return lineText(TOP) + " @" + state();
	});
	tryPut("h.multiThenType", function () {
		// 候補が 2 つ以上（一覧が出る）のあとに文字を入れる
		setText(CORPUS.join("\r\n") + "\r\nappl");
		at(TOP, 5);
		Editor.Complete();
		Editor.Char(105);	// i
		var a = lineText(TOP) + " @" + state();
		Editor.Complete();	// appli → application だけ
		return a + " " + lineText(TOP) + " @" + state();
	});
	tryPut("h.multiThenMove", function () {
		setText(CORPUS.join("\r\n") + "\r\nappl");
		at(TOP, 5);
		Editor.Complete();
		Editor.Left();
		Editor.Complete();	// app → 4 つ
		return lineText(TOP) + " @" + state();
	});
	tryPut("h.multiThenDelete", function () {
		setText(CORPUS.join("\r\n") + "\r\nappli");
		at(TOP, 6);
		Editor.Complete();	// 1 つ
		var a = lineText(TOP);
		at(TOP, 5);
		Editor.DeleteBack();
		Editor.Complete();
		return a + " " + lineText(TOP) + " @" + state();
	});
});

// 4. 折り返し（キャレットが折り返しの行頭：前のレイアウト行の終わりの単語）
section("wrap", function () {
	Editor.ChangeWrapColumn(10);
	hokan("wrapStart", ["12345678appe more"], 0, 11);
	hokan("wrapStartSpace", ["1234567 appe more"], 0, 9);
	hokan("wrapStartWord", ["123456789 appe"], 0, 11);
	hokan("wrapMid", ["12345678appe more"], 0, 13);
	hokan("wrapLong", ["xx " + new Array(4).join("unique_") + "uniq"]);
	Editor.ChangeWrapColumn(120);
});

// 5. C/C++ のタイプ（92HK は強調キーワードからも補完）
section("cpp", function () {
	Editor.ChangeType(3);	// C/C++（Types(2)）
	var keys = ["whil", "retu", "stat", "unsig", "nullp", "#incl", "inc", "appe", "Ban", "swi", "defau", "co", "templat"];
	for (var i = 0; i < keys.length; i++) hokan("cpp." + keys[i], [keys[i]]);
	Editor.ChangeType(2);
});

finish();
