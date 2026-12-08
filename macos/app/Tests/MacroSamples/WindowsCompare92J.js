// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 92 步（第 13 次全面対照）：タグジャンプ（TagJump）・タグジャンプバック（TagJumpBack）。
// 原版 CViewCommander_TagJump.cpp の Command_TagJumpNoMessage：Grep の結果の全部の形（ノーマル・ファイル毎（WZ 風）、
// ベースフォルダー・フォルダー毎、[文字コード] 付き）と「ファイル名(行,桁)」・Borland・gcc・Python・#include の書き方を、
// 自分自身（%OUT% に保存したこの文書）を指す行で試す（ほかのファイルへのジャンプは窓口が増えてマクロから見えないので使わない）。
// 結果はジャンプ後のキャレット（論理）・選択・画面の一番上の行。パスは結果に書かない（Windows と Mac で違うので）。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare92J）が実行して compare92-mac/macros/ に書く。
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
	setText("");
	Editor.SetDrawSwitch(1);
	Editor.InsText(R.join("\r\n"));
}
function at(line, col) {
	Editor.CancelMode();
	Editor.MoveCursor(line, col, 0);
}

Editor.ChangeType(2);	// テキスト（Types(1)）
Editor.ChangeTabWidth(4);
Editor.SetDrawSwitch(0);

// この文書を保存するファイル（%OUT%\tj92.txt）。ジャンプ先はいつもこのファイル
var NAME = "tj92.txt";
var DIR = OUT;
var FULL = DIR + SEP + NAME;
var PAR = OUT.substring(0, OUT.lastIndexOf(SEP));	// %OUT% の親フォルダー
var SUB = OUT.substring(OUT.lastIndexOf(SEP) + 1);	// %OUT% のフォルダー名
function q(s) {
	return "\"" + s + "\"";
}

// ジャンプ先の 8 行（9 行目は空、10 行目からがタグの行）
var TARGET = ["first line", "second 日本語 line", "\tthird\twith tabs", "fourth", "", "sixth line is a bit longer than the others",
	"seventh", "eighth last"];
var TAGTOP = TARGET.length + 2;

Editor.InsText(TARGET.join("\r\n"));
Editor.FileSaveAs(FULL, 4, 1);	// UTF-8、CRLF
put("saved", Editor.GetFilename() == FULL ? "same" : "different");

// tags：タグの行（10 行目から）。jump：ジャンプする行（tags の何番目か、0 から）。col：その行のキャレットの桁
function doc(tags) {
	setText(TARGET.join("\r\n") + "\r\n\r\n" + tags.join("\r\n"));
}
function jumpCase(name, tags, jump, col) {
	tryPut("j." + name, function () {
		doc(tags);
		at(TAGTOP + jump, col || 1);
		Editor.TagJump();
		return state() + " top=" + Editor.GetViewTop();
	});
}

// 1. 戻り先がないときのタグジャンプバック（最初に。ジャンプの戻り先は共有メモリにたまるので）
section("back0", function () {
	doc([FULL + "(3,5): x"]);
	at(2, 3);
	Editor.TagJumpBack();
	put("back0", state());
});

// 2. 「ファイル名(行,桁)」と Borland・gcc・Python・#include の書き方（Grep の「・」「■」「◎」「◆」で始まらない行）
section("normal", function () {
	jumpCase("basic", [FULL + "(3,5): x"], 0);
	jumpCase("basicCaretMid", [FULL + "(3,5): x"], 0, 12);
	jumpCase("basicCaretEnd", [FULL + "(3,5): x"], 0, 200);
	jumpCase("noCol", [FULL + "(6): x"], 0);
	jumpCase("col0", [FULL + "(6,0): x"], 0);
	jumpCase("zero", [FULL + "(0,0): x"], 0);
	jumpCase("noNumber", [FULL + ": x"], 0);
	jumpCase("pathOnly", [FULL], 0);
	jumpCase("enc", [FULL + "(4,3)  [UTF-8]: x"], 0);
	jumpCase("encSJIS", [FULL + "(2,8)  [SJIS]: x"], 0);
	jumpCase("beyondLine", [FULL + "(4,99): x"], 0);
	jumpCase("beyondEOF", [FULL + "(50,2): x"], 0);
	jumpCase("lastLineEnd", [FULL + "(8,12): x"], 0);
	jumpCase("wideChar", [FULL + "(2,9): x"], 0);
	jumpCase("afterWide", [FULL + "(2,11): x"], 0);
	jumpCase("tabCol", [FULL + "(3,2): x"], 0);
	jumpCase("tabCol3", [FULL + "(3,3): x"], 0);
	jumpCase("emptyLine", [FULL + "(5,3): x"], 0);
	jumpCase("tagLineItself", [FULL + "(10,4): x"], 0);
	jumpCase("noSpaceAfter", [FULL + "(3,5):x"], 0);
	jumpCase("noColon", [FULL + "(3,5) x"], 0);
	jumpCase("leadingSpace", ["   " + FULL + "(3,5): x"], 0);
	jumpCase("leadingTab", ["\t" + FULL + "(3,5)"], 0);
	jumpCase("spaceBeforeParen", [FULL + " (3,5): x"], 0);
	jumpCase("bigNumbers", [FULL + "(0007,0003): x"], 0);
	jumpCase("negative", [FULL + "(-3,5): x"], 0);
	jumpCase("borland", ["Error E2451 " + FULL + " 7: Undefined symbol"], 0);
	jumpCase("borlandWarn", ["Warning W8004 " + FULL + " 6: 'x' is assigned"], 0);
	jumpCase("gcc", [FULL + ":6:3: error: x"], 0);
	jumpCase("gccNoCol", [FULL + ":4: warning"], 0);
	jumpCase("python", ["  File " + q(FULL) + ", line 4, in <module>"], 0);
	jumpCase("include", ["#include " + q(FULL)], 0);
	jumpCase("includeAngle", ["#include <" + FULL + ">"], 0);
	jumpCase("quoted", [q(FULL) + "(2,3): x"], 0);
	jumpCase("twoPaths", ["see " + FULL + "(2,3) and " + FULL + "(7,1)"], 0);
	jumpCase("wordsBefore", ["in file " + FULL + "(6,4): x"], 0);
	jumpCase("notExist", [DIR + SEP + "nofile92.txt(3,5): x"], 0);
	jumpCase("dirOnly", [DIR + "(3,5): x"], 0);
	jumpCase("upper", [FULL.toUpperCase() + "(3,5): x"], 0);
	jumpCase("dotdot", [DIR + SEP + ".." + SEP + SUB + SEP + NAME + "(3,5): x"], 0);
	jumpCase("dot", [DIR + SEP + "." + SEP + NAME + "(4,2): x"], 0);
	jumpCase("emptyTagLine", [""], 0);
	jumpCase("textOnly", ["no path here"], 0);
	jumpCase("relative", [NAME + "(3,5): x"], 0);
});

// 3. Grep の結果の形（ノーマル・ファイル毎、ベースフォルダー・フォルダー毎）
section("grep", function () {
	// ノーマル/ベースフォルダー（■"フォルダー" の下の ・相対パス(行,桁)）
	jumpCase("normalBase", ["■" + q(DIR), "・" + NAME + "(3,5): x"], 1);
	jumpCase("normalBaseEnc", ["■" + q(DIR), "・" + NAME + "(3,5)  [UTF-8]: x"], 1);
	jumpCase("normalBaseSub", ["■" + q(PAR), "・" + SUB + SEP + NAME + "(4,2): x"], 1);
	jumpCase("normalBaseSecond", ["■" + q(DIR), "・" + NAME + "(1,2): a", "・" + NAME + "(6,8): b"], 2);
	jumpCase("normalBaseHeaderLine", ["■" + q(DIR), "・" + NAME + "(3,5): x"], 0);
	jumpCase("normalBaseCaretMid", ["■" + q(DIR), "・" + NAME + "(3,5): x"], 1, 6);
	// ノーマル/ベースフォルダー/フォルダー毎（◎"ベース" ■"サブフォルダー" ・ファイル(行,桁)）
	jumpCase("baseFolderPer", ["◎" + q(PAR), "■" + q(SUB), "・" + NAME + "(6,3): x"], 2);
	jumpCase("baseFolderRoot", ["◎" + q(DIR), "■", "・" + NAME + "(7,2): x"], 2);
	jumpCase("baseFolderMulti", ["◎" + q(PAR), "■", "・other92.txt(1,1): y", "■" + q(SUB), "・" + NAME + "(2,4): x", "・" + NAME + "(3,3): z"], 5);
	jumpCase("baseFolderMultiFirst", ["◎" + q(PAR), "■", "・other92.txt(1,1): y", "■" + q(SUB), "・" + NAME + "(2,4): x", "・" + NAME + "(3,3): z"], 4);
	jumpCase("baseFolderMultiOther", ["◎" + q(PAR), "■", "・other92.txt(1,1): y", "■" + q(SUB), "・" + NAME + "(2,4): x"], 2);
	jumpCase("baseFolderHeaderLine", ["◎" + q(PAR), "■" + q(SUB), "・" + NAME + "(6,3): x"], 1);
	jumpCase("baseLineItself", ["◎" + q(PAR), "■" + q(SUB), "・" + NAME + "(6,3): x"], 0);
	// ノーマル/フォルダー毎（■"フルパスのフォルダー" ・ファイル(行,桁)）
	jumpCase("folderPer", ["■" + q(PAR), "・a92.txt(1,1): q", "■" + q(DIR), "・" + NAME + "(8,4): x"], 3);
	// ファイル毎（WZ 風）：■"フルパス" ・(行,桁)
	jumpCase("wz", ["■" + q(FULL), "・(     3,5    ): x"], 1);
	jumpCase("wzEnc", ["■" + q(FULL) + "  [UTF-8]", "・(  6,7   ): x"], 1);
	jumpCase("wzMulti", ["■" + q(FULL), "・(1,2): a", "・(4,3): b", "・(7,4): c"], 3);
	jumpCase("wzHeader", ["■" + q(FULL), "・(4,3): b"], 0);
	jumpCase("wzHeaderNumbers", ["■" + q(FULL) + " (4,3)", "・(4,3): b"], 0);
	jumpCase("wzBeyondEOF", ["■" + q(FULL), "・(   40,1   ): x"], 1);
	jumpCase("wzNoCol", ["■" + q(FULL), "・(   6    ): x"], 1);
	jumpCase("wzUpper", ["■" + q(FULL.toUpperCase()), "・(3,5): x"], 1);
	// ファイル毎/ベースフォルダー：◎"ベース" ■"相対パス" ・(行,桁)
	jumpCase("wzBase", ["◎" + q(DIR), "■" + q(NAME), "・(5,1): x"], 2);
	jumpCase("wzBaseEnc", ["◎" + q(DIR), "■" + q(NAME) + "  [UTF-8]", "・(6,4): x"], 2);
	jumpCase("wzBaseSub", ["◎" + q(PAR), "■" + q(SUB + SEP + NAME), "・(2,5): x"], 2);
	jumpCase("wzBaseFileLine", ["◎" + q(DIR), "■" + q(NAME), "・(5,1): x"], 1);
	// ファイル毎/ベースフォルダー/フォルダー毎：◎"ベース" ■"サブフォルダー"（ルートは ■ だけ） ◆"ファイル" ・(行,桁)
	jumpCase("wzBaseFolderPer", ["◎" + q(PAR), "■" + q(SUB), "◆" + q(NAME), "・(6,10): x"], 3);
	jumpCase("wzBaseFolderRoot", ["◎" + q(DIR), "■", "◆" + q(NAME), "・(3,4): x"], 3);
	jumpCase("wzBaseFolderPerEnc", ["◎" + q(PAR), "■" + q(SUB), "◆" + q(NAME) + "  [UTF-8]", "・(2,2): x"], 3);
	jumpCase("wzBaseFolderMulti", ["◎" + q(PAR), "■" + q(SUB), "◆\"other92.txt\"", "・(1,1): a", "◆" + q(NAME), "・(7,3): b", "・(8,2): c"], 6);
	// ファイル毎/フォルダー毎：■"フルパスのフォルダー" ◆"ファイル" ・(行,桁)
	jumpCase("wzFolderPer", ["■" + q(DIR), "◆" + q(NAME), "・(4,4): x"], 2);
	jumpCase("wzFolderPerDiamond", ["■" + q(DIR), "◆" + q(NAME), "・(4,4): x"], 1);
	// 失敗するはずの形
	jumpCase("folderHeaderLine", ["◎" + q(PAR), "■" + q(SUB), "・" + NAME + "(6,3): x"], 1);
	jumpCase("gap", ["■" + q(DIR), "", "・" + NAME + "(3,5): x"], 2);
	jumpCase("noHeader", ["・" + NAME + "(3,5): x"], 0);
	jumpCase("wrongName", ["■" + q(DIR), "・nofile92.txt(3,5): x"], 1);
	jumpCase("wzNoHeader", ["・(3,5): x"], 0);
	jumpCase("wzRelNoBase", ["■" + q(NAME), "・(3,5): x"], 1);
	jumpCase("normalNoColon", ["■" + q(DIR), "・" + NAME + "(3,5) x"], 1);
	jumpCase("normalNoNumber", ["■" + q(DIR), "・" + NAME + ": x"], 1);
	jumpCase("diamondNoHeader", ["◆" + q(NAME), "・(4,4): x"], 1);
	jumpCase("baseMissingFile", ["◎" + q(DIR), "■" + q("nofile92.txt"), "・(5,1): x"], 2);
	jumpCase("textBetween", ["■" + q(DIR), "some text", "・" + NAME + "(3,5): x"], 2);
});

// 4. 選択中・選択の固定中・上書きモードのタグジャンプ
section("select", function () {
	tryPut("sel.normal", function () {
		doc([FULL + "(3,5): x"]);
		at(TAGTOP, 2);
		Editor.MoveCursor(TAGTOP, 6, 1);
		var before = state();
		Editor.TagJump();
		return before + " -> " + state();
	});
	tryPut("sel.lock", function () {
		doc([FULL + "(3,5): x"]);
		at(TAGTOP, 2);
		Editor.BeginSelect();
		Editor.Right();
		var before = state();
		Editor.TagJump();
		var after = state();
		Editor.Down();
		return before + " -> " + after + " down=" + state();
	});
	tryPut("sel.box", function () {
		doc([FULL + "(3,5): x"]);
		at(TAGTOP, 2);
		Editor.BeginBoxSelect();
		Editor.Right_BoxSel();
		var before = state();
		Editor.TagJump();
		return before + " -> " + state();
	});
	tryPut("sel.overwrite", function () {
		doc([FULL + "(4,2): x"]);
		at(TAGTOP, 1);
		Editor.ChgmodINS();
		Editor.TagJump();
		var s = state() + " ins=" + Editor.IsInsMode();
		Editor.ChgmodINS();
		return s;
	});
	tryPut("sel.jumpThenType", function () {
		doc([FULL + "(2,8): x"]);
		at(TAGTOP, 1);
		Editor.TagJump();
		Editor.InsText("@");
		return state() + " " + esc(Editor.GetLineStr(2));
	});
	tryPut("sel.jumpThenUpDown", function () {
		doc([FULL + "(6,30): x"]);
		at(TAGTOP, 1);
		Editor.TagJump();
		var a = state();
		Editor.Down();
		var b = state();
		Editor.Down();
		return a + " " + b + " " + state();
	});
});

// 5. タグジャンプバック（ジャンプした元の位置に戻る。戻り先は積まれる）
section("back", function () {
	tryPut("back.one", function () {
		doc([FULL + "(3,5): x", FULL + "(6,2): y"]);
		at(TAGTOP, 7);
		Editor.TagJump();
		var a = state();
		Editor.TagJumpBack();
		return a + " back=" + state();
	});
	tryPut("back.two", function () {
		doc([FULL + "(3,5): x", FULL + "(11,3): y"]);
		at(TAGTOP + 1, 4);
		Editor.TagJump();	// 11:3（2 つ目のタグの行の上）
		var a = state();
		at(TAGTOP, 2);
		Editor.TagJump();	// 1 つ目のタグ → 3:5
		var b = state();
		Editor.TagJumpBack();
		var c = state();
		Editor.TagJumpBack();
		return a + " " + b + " back1=" + c + " back2=" + state();
	});
	tryPut("back.afterEdit", function () {
		doc([FULL + "(3,5): x"]);
		at(TAGTOP, 9);
		Editor.TagJump();
		Editor.GoFileTop();
		Editor.InsText("new1\r\nnew2\r\n");
		Editor.TagJumpBack();
		return state();
	});
	tryPut("back.afterDelete", function () {
		doc([FULL + "(3,5): x"]);
		at(TAGTOP, 20);
		Editor.TagJump();
		Editor.GoFileEnd();
		Editor.SelectLine();
		Editor.Delete();
		Editor.TagJumpBack();
		return state();
	});
	tryPut("back.withSelection", function () {
		doc([FULL + "(3,5): x"]);
		at(TAGTOP, 2);
		Editor.MoveCursor(TAGTOP, 6, 1);
		Editor.TagJump();
		Editor.MoveCursor(4, 3, 1);
		var a = state();
		Editor.TagJumpBack();
		return a + " back=" + state();
	});
	tryPut("back.failedJump", function () {
		doc([FULL + "(3,5): x", "no path here"]);
		at(TAGTOP, 3);
		Editor.TagJump();
		var a = state();
		at(TAGTOP + 1, 2);
		Editor.TagJump();	// 失敗：戻り先は積まれない
		var b = state();
		Editor.TagJumpBack();
		return a + " " + b + " back=" + state();
	});
	tryPut("back.noMove", function () {
		doc([FULL + "(0,0): x"]);
		at(TAGTOP, 5);
		Editor.TagJump();	// 行の指定なし：自分にジャンプするが動かない（戻り先は積まれる）
		var a = state();
		Editor.GoFileTop();
		Editor.TagJumpBack();
		return a + " back=" + state();
	});
	tryPut("back.three", function () {
		doc([FULL + "(11,2): a", FULL + "(12,3): b", FULL + "(2,4): c"]);	// 10 行 → 11 行 → 12 行 → 2 行
		at(TAGTOP, 1);
		Editor.TagJump();
		Editor.TagJump();
		Editor.TagJump();
		var a = state();
		Editor.TagJumpBack();
		var b = state();
		Editor.TagJumpBack();
		var c = state();
		Editor.TagJumpBack();
		return a + " " + b + " " + c + " " + state();
	});
	tryPut("back.emptyAgain", function () {
		at(1, 2);
		Editor.TagJumpBack();
		return state();
	});
});

// 6. 長い文書：ジャンプしたあとの画面の一番上の行（画面は 27 行）
section("view", function () {
	var lines = [];
	for (var i = 1; i <= 200; i++) lines.push("line " + i);
	var marks = [150, 10, 100, 190, 27, 28, 200, 14, 140, 1];
	var tags = [];
	for (var k = 0; k < marks.length; k++) tags.push(FULL + "(" + marks[k] + ",3): v");
	setText(lines.join("\r\n") + "\r\n" + tags.join("\r\n"));
	var top = 201;
	for (var k = 0; k < marks.length; k++) {
		tryPut("view." + marks[k], function () {
			at(top + k, 1);
			Editor.TagJump();
			return state() + " top=" + Editor.GetViewTop();
		});
	}
	// 画面の中にある行へ：スクロールしない？（タグの行と飛び先が同じ画面の中）
	tryPut("view.inside", function () {
		setText(FULL + "(20,3): v\r\n" + lines.join("\r\n"));
		at(1, 1);
		var before = Editor.GetViewTop();
		Editor.TagJump();
		var r = "before=" + before + " " + state() + " top=" + Editor.GetViewTop();
		setText(lines.join("\r\n") + "\r\n" + tags.join("\r\n"));
		return r;
	});
	tryPut("view.back", function () {
		at(top + 1, 1);	// 10 行目へのタグ
		Editor.TagJump();
		var a = Editor.GetViewTop();
		Editor.TagJumpBack();
		return "jumpTop=" + a + " back=" + state() + " top=" + Editor.GetViewTop();
	});
});

// 7. 折り返しのある文書（ジャンプ先の桁が折り返しの後ろ）
section("wrap", function () {
	tryPut("wrap.col", function () {
		Editor.ChangeWrapColumn(10);
		doc([FULL + "(6,25): x", FULL + "(2,13): y"]);
		at(TAGTOP + 0, 1);
		Editor.TagJump();
		var a = state() + " layout=" + Editor.LogicToLayoutLineNum(6, 25);
		at(TAGTOP + 1, 1);
		Editor.TagJump();
		var b = state();
		Editor.ChangeWrapColumn(120);
		return a + " " + b;
	});
});

finish();
