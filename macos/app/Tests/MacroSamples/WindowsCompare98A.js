// SAKURA-INI: Types(1)	szIndentChars	＞>*
// SAKURA-INI: Types(0)	bRTrimPrevLine	1
// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 98 步（第 16 次全面対照）：オートインデント（原版 Command_WCHAR の改行）と「改行時に末尾の空白を削除」（RTrimPrevLine）を
// 文字の入力（Char）で細かく比べる。インデントにする文字（TAB・空白・全角空白・その他のインデント対象文字）、キャレットの位置
// （インデントの中・行頭・文字の間・EOF の行・行末より右・折り返し行）、選択・矩形選択・上書きモードでの改行。
// テキスト（Types(1)）は「その他のインデント対象文字」を「＞>*」、基本（Types(0)）は「改行時に末尾の空白を削除」をオンにして実行する。
// それぞれ入力後の全文・キャレット・選択と、取り消し 1 回後の全文・キャレット、入力前に戻るまでの取り消しの回数を書く。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare98A）が実行して compare98-mac/macros/ に書く。
// Windows：CI の compare98-windows が windows-macro.ps1 で実行して compare98-windows/macros/ に書く。比べるのは compare98/compare98.py。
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
		.replace(/　/g, "<ZSP>");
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
// 文字を 1 つずつ入力（Char。改行は 13）
function type(s) {
	for (var i = 0; i < s.length; i++) {
		var c = s.charCodeAt(i);
		Editor.Char(c == 10 ? 13 : c);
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

var BASE = 1, TEXT = 2;	// ChangeType の番号（Types(0) 基本：改行時に末尾の空白を削除、Types(1) テキスト：その他のインデント対象文字）
// [名前, タイプ, 文書, 行, 桁（0：行末）, 入力, 追加]
// 追加：ovr＝上書きモード、sel:行:桁:行:桁＝選択、box:行:桁:行:桁＝矩形選択（レイアウト桁）、
// lay＝桁をレイアウトの桁として MoveCursorLayout（行末より右）、wrap:N＝折り返し桁、tab:N＝TAB 幅
var CASES = [
	// ----- オートインデント（テキスト） -----
	["ai.tab", TEXT, "\tabc", 1, 0, "\n", ""],
	["ai.spaces", TEXT, "    abc", 1, 0, "\n", ""],
	["ai.mixed", TEXT, " \t \tabc", 1, 0, "\n", ""],
	["ai.zen", TEXT, "　　abc", 1, 0, "\n", ""],
	["ai.zenTab", TEXT, "\t　 abc", 1, 0, "\n", ""],
	["ai.caretInIndent", TEXT, "\t\tabc", 1, 2, "\n", ""],
	["ai.caretTop", TEXT, "\t\tabc", 1, 1, "\n", ""],
	["ai.wsOnly", TEXT, "\t\t", 1, 0, "\n", ""],
	["ai.wsOnlyTwice", TEXT, "\t\t", 1, 0, "\n\n", ""],
	["ai.emptyLine", TEXT, "", 1, 1, "\n", ""],
	["ai.eofLine", TEXT, "abc\n", 2, 1, "\n", ""],
	["ai.midText", TEXT, "\tabc def", 1, 5, "\n", ""],
	["ai.midTextSpaces", TEXT, "\tabc   def", 1, 5, "\n", ""],
	["ai.beforeIndentText", TEXT, "\tabc", 1, 2, "x\n", ""],
	["ai.surrogate", TEXT, "\t𠀋abc", 1, 0, "\n", ""],
	["ai.chars.gt", TEXT, "> > quote", 1, 0, "\n", ""],
	["ai.chars.zen", TEXT, "＞＞引用", 1, 0, "\n", ""],
	["ai.chars.star", TEXT, "* item", 1, 0, "\n", ""],
	["ai.chars.gtTab", TEXT, ">\tx", 1, 0, "\n", ""],
	["ai.chars.gtText", TEXT, ">abc>", 1, 0, "\n", ""],
	["ai.chars.mid", TEXT, ">> abc", 1, 2, "\n", ""],
	["ai.chars.notIndent", TEXT, "# abc", 1, 0, "\n", ""],
	["ai.typed", TEXT, "", 1, 1, "\tabc\ndef\n\n  x\n> y\nz", ""],
	["ai.selection", TEXT, "\tabc\n\t\tdef", 1, 3, "\n", "sel:1:3:2:4"],
	["ai.selectionIntoIndent", TEXT, "\tabc\n\t\tdef", 1, 1, "\n", "sel:1:1:2:2"],
	["ai.selectionBackward", TEXT, "\tabc\n\t\tdef", 2, 4, "\n", "sel:2:4:1:3"],
	["ai.box", TEXT, "\tab\n\tcd", 1, 1, "\n", "box:1:5:2:6"],
	["ai.overwrite", TEXT, "\tabc", 1, 3, "\n", "ovr"],
	["ai.overwriteEnd", TEXT, "\tabc\n\tdef", 1, 0, "\n", "ovr"],
	["ai.beyondEol", TEXT, "\tab", 1, 12, "\n", "lay"],
	["ai.beyondEolEof", TEXT, "\tab\n", 2, 5, "\n", "lay"],
	["ai.wrapped", TEXT, "\taaaaaaaaaaaaaaaaaaaaaaaaaaa bbb", 1, 0, "\n", "wrap:20"],
	["ai.wrappedSecond", TEXT, "\taaaaaaaaaaaaaaaaaaaaaaaaaaa bbb", 1, 25, "\n", "wrap:20"],
	["ai.tab8", TEXT, "\t  abc", 1, 0, "\n", "tab:8"],
	// ----- 改行時に末尾の空白を削除（基本） -----
	["rt.spaces", BASE, "abc   ", 1, 0, "\n", ""],
	["rt.tabs", BASE, "abc\t \t", 1, 0, "\n", ""],
	["rt.zen", BASE, "abc　", 1, 0, "\n", ""],
	["rt.zenSpace", BASE, "abc 　 ", 1, 0, "\n", ""],
	["rt.mid", BASE, "abc   def", 1, 5, "\n", ""],
	["rt.midText", BASE, "abc  def  ", 1, 7, "\n", ""],
	["rt.wsOnly", BASE, "\t\t", 1, 0, "\n", ""],
	["rt.indented", BASE, "\tabc  ", 1, 0, "\n", ""],
	["rt.twice", BASE, "\tabc", 1, 0, "\n\n", ""],
	["rt.typed", BASE, "", 1, 1, "abc  \n  def \n\n\tx\t\n", ""],
	["rt.lineTop", BASE, "  abc  ", 1, 1, "\n", ""],
	["rt.selection", BASE, "abc  def", 1, 4, "\n", "sel:1:4:1:6"],
	["rt.box", BASE, "ab  \ncd  ", 1, 1, "\n", "box:1:3:2:4"],
	["rt.overwrite", BASE, "abc  def", 1, 5, "\n", "ovr"],
	["rt.beyondEol", BASE, "abc", 1, 10, "\n", "lay"],
	["rt.wrapped", BASE, "aaaaaaaaaaaaaaaaaaaaaaaaaaa   ", 1, 0, "\n", "wrap:20"],
	["rt.prevLineOnly", BASE, "abc  \ndef  ", 2, 0, "\n", ""]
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
			type(c[5]);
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
