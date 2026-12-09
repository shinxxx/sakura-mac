// 第 98 步：IgnoreOff（文字列・コメントの括弧も数える）。macos/tools/compare98/make_variants98.py が probe98.js から作った（手で直さない）
// SAKURA-INI: Types(2)	bIndentCppStringIgnore	0
// SAKURA-INI: Types(2)	bIndentCppCommentIgnore	0
// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 98 步（第 16 次全面対照）：C/C++ のスマートインデント（原版 CEditView::SmartIndent_CPP）を文字の入力（Char）で細かく比べる。
// このファイルはひな形。macos/tools/compare98/make_variants98.py が設定ごとに
// app/Tests/MacroSamples/WindowsCompare98I_<番号><名前>.js を作る（頭の「// SAKURA-INI: 節<TAB>キー<TAB>値」が変える設定）。
// きっかけの文字 6 種（改行・{・}・(・)・:）× 置く場所（行頭・文字の後・空白だけの行・EOF の行・文字列・コメント・文字定数の中）、
// 対応する括弧を探す範囲（入れ子・同じ行・前の行・閉じていない文字列・ブロックコメントの続き・'}' のような文字定数）、
// case・default・public・private・protected のラベル、#if・#define の行、上書きモード・選択・矩形選択・行末より右・折り返し、
// Java（スマートインデントあり）とテキスト（なし）。それぞれ入力後の全文・キャレット・選択と、取り消し 1 回後の全文・キャレットを書く。
// Windows：compare98-windows が windows-default.ini にその設定を入れた sakura.ini で sakura.exe を起動して実行。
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

var CPP = 3, TEXT = 2, JAVA = 7;	// ChangeType の番号（Types(2)・Types(1)・Types(6)）
// [名前, タイプ, 文書, 行, 桁（0：行末）, 入力, 追加]
// 追加：ovr＝上書きモード、sel:行:桁:行:桁＝選択、box:行:桁:行:桁＝矩形選択（レイアウト桁）、
// lay＝桁をレイアウトの桁として MoveCursorLayout（行末より右）、wrap:N＝折り返し桁、tab:N＝TAB 幅
var F = "int f() {\n";
var CASES = [
	// ----- 改行 -----
	["cr.afterOpen", CPP, "int f() {", 1, 0, "\n", ""],
	["cr.afterOpenType", CPP, "int f() {", 1, 0, "\nx;\ny;", ""],
	["cr.nested", CPP, F + "\tif (a) {", 2, 0, "\n", ""],
	["cr.inBlock", CPP, F + "\tif (a) {\n\t\tb;", 3, 0, "\n", ""],
	["cr.afterClose", CPP, F + "\tif (a) {\n\t\tb;\n\t}", 4, 0, "\n", ""],
	["cr.closeType", CPP, F + "\tx;", 2, 0, "\n}", ""],
	["cr.betweenBraces", CPP, "int f() {}", 1, 10, "\n", ""],
	["cr.beforeSpacesClose", CPP, F + "\tx;   }", 2, 4, "\n", ""],
	["cr.beforeCloseParen", CPP, "foo(a,\n\tb)", 2, 3, "\n", ""],
	["cr.openParen", CPP, "\tfoo(a,", 1, 0, "\n", ""],
	["cr.parenNested", CPP, F + "\tfoo(bar(1,", 2, 0, "\n", ""],
	["cr.parenClosed", CPP, F + "\tfoo(bar(1), 2,", 2, 0, "\n", ""],
	["cr.midIndent", CPP, F + "\t\tfoo();", 2, 2, "\n", ""],
	["cr.lineTop", CPP, F + "\tfoo();", 2, 1, "\n", ""],
	["cr.beforeText", CPP, F + "\tfoo(); bar();", 2, 8, "\n", ""],
	["cr.noBrace", CPP, "x = 1;\n\t\ty = 2;", 2, 0, "\n", ""],
	["cr.eofLine", CPP, "int f() {\n", 2, 1, "\n", ""],
	["cr.emptyDoc", CPP, "", 1, 1, "\n", ""],
	["cr.twice", CPP, "int f() {", 1, 0, "\n\n", ""],
	["cr.zenkaku", CPP, F + "\tあ = \"い\";", 2, 0, "\n", ""],
	["cr.zenIndent", CPP, F + "　if (a) {", 2, 0, "\n", ""],
	["cr.mixedIndent", CPP, F + "  \t if (a) {", 2, 0, "\n", ""],
	["cr.spaceIndent", CPP, F + "    if (a) {", 2, 0, "\n", ""],
	["cr.spaceIndentTab8", CPP, F + "    if (a) {", 2, 0, "\n", "tab:8"],
	["cr.strUntermStart", CPP, F + "\"abc{", 2, 0, "\n", ""],
	["cr.strUntermMid", CPP, F + "\tx = \"abc{", 2, 0, "\n", ""],
	["cr.strClosed", CPP, F + "\tx = \"abc{\";", 2, 0, "\n", ""],
	["cr.strEscaped", CPP, F + "\ts = \"\\\"{\";", 2, 0, "\n", ""],
	["cr.blockComment", CPP, F + "/*\n{\n*/", 4, 0, "\n", ""],
	["cr.blockCommentOneLine", CPP, F + "\tx; /* { */", 2, 0, "\n", ""],
	["cr.lineComment", CPP, F + "\tx; // {", 2, 0, "\n", ""],
	["cr.charLit", CPP, F + "\tc = '{';", 2, 0, "\n", ""],
	["cr.charLitParen", CPP, F + "\tc = '(';", 2, 0, "\n", ""],
	["cr.hashLine", CPP, F + "#if (A", 2, 0, "\n", ""],
	["cr.selection", CPP, F + "\tabc\n\tdef", 2, 2, "\n", "sel:2:2:3:3"],
	["cr.selectionWhole", CPP, F + "\tabc\n\tdef", 2, 1, "\n", "sel:2:1:3:5"],
	["cr.box", CPP, F + "\tab\n\tcd", 2, 2, "\n", "box:2:5:3:6"],
	["cr.overwrite", CPP, F + "\tabc", 2, 3, "\n", "ovr"],
	["cr.beyondEol", CPP, F + "\tx;", 2, 12, "\n", "lay"],
	["cr.wrapped", CPP, F + "\taaaaaaaaaaaaaaaaaaaaaaaa {", 2, 0, "\n", "wrap:20"],
	["cr.wrappedMid", CPP, F + "\taaaaaaaaaaaaaaaaaaaaaaaa bbb;", 2, 26, "\n", "wrap:20"],
	// ----- } -----
	["close.own", CPP, F + "\tif (a) {\n\t\tb;\n\t\t", 4, 0, "}", ""],
	["close.outer", CPP, F + "\tif (a) {\n\t\tb;\n\t}\n\t", 5, 0, "}", ""],
	["close.ownNoIndent", CPP, F + "\tif (a) {\n\t\tb;\n", 4, 1, "}", ""],
	["close.twoLevels", CPP, F + "\tif (a) {\n\t\tb;\n\t\t", 4, 0, "}\n}", ""],
	["close.afterText", CPP, F + "\t\tx; ", 2, 0, "}", ""],
	["close.noOpen", CPP, "\t\t", 1, 0, "}", ""],
	["close.eofLine", CPP, "int f() {\n", 2, 1, "}", ""],
	["close.inString", CPP, F + "\ts = \"", 2, 0, "}", ""],
	["close.inLineComment", CPP, F + "\t// ", 2, 0, "}", ""],
	["close.inBlockCommentCont", CPP, F + "/*\n\t\t", 3, 0, "}", ""],
	["close.inBlockCommentClosed", CPP, F + "/*\n\t\t */", 3, 3, "}", ""],
	["close.quoteBrace", CPP, F + "\tif (c == '}') {\n\t\tx;\n\t\t", 4, 0, "}", ""],
	["close.stringBrace", CPP, F + "\tif (s == \"}\") {\n\t\tx;\n\t\t", 4, 0, "}", ""],
	["close.commentBrace", CPP, F + "\tif (a) { // }\n\t\tx;\n\t\t", 4, 0, "}", ""],
	["close.blockCommentBrace", CPP, F + "/*\n}\n*/\n\tif (a) {\n\t\tx;\n\t\t", 7, 0, "}", ""],
	["close.zenkakuBefore", CPP, F + "\tあ {\n\t\t", 3, 0, "}", ""],
	["close.paren", CPP, "foo(a,\n\t\tb,\n\t\t", 3, 0, ")", ""],
	["close.parenNested", CPP, F + "\tfoo(a,\n\t\tbar(b,\n\t\t\t", 4, 0, ")\n)", ""],
	["close.parenAfterText", CPP, "foo(a,\n\t\tb", 2, 0, ")", ""],
	["close.selection", CPP, F + "\t\t\tabc", 2, 4, "}", "sel:2:4:2:7"],
	["close.box", CPP, F + "\tab\n\tcd", 2, 2, "}", "box:2:5:3:6"],
	["close.overwrite", CPP, F + "\t\t\tx", 2, 4, "}", "ovr"],
	["close.overwriteTab", CPP, F + "\t\t\t", 2, 3, "}", "ovr"],
	["close.beyondEol", CPP, F + "\t", 2, 9, "}", "lay"],
	["close.beyondEolEof", CPP, "int f() {\n", 2, 5, "}", "lay"],
	// ----- { -----
	["open.ownLine", CPP, F + "\tif (a)\n\t\t\t", 3, 0, "{", ""],
	["open.ownLineTop", CPP, "if (a)\n\t\t", 2, 0, "{", ""],
	["open.afterText", CPP, F + "\t\t\tif (a) ", 2, 0, "{", ""],
	["open.afterTextTop", CPP, "\t\tif (a) ", 1, 0, "{", ""],
	["open.sameLineOpen", CPP, F + "\tif (a) { b; ", 2, 0, "{", ""],
	["open.afterElse", CPP, F + "\tif (a) {\n\t\tx;\n\t\t} else ", 4, 0, "{", ""],
	["open.hash", CPP, "\t#if X ", 1, 0, "{", ""],
	["open.hashIndented", CPP, F + "\t\t#define X ", 2, 0, "{", ""],
	["open.inString", CPP, F + "\t\t\ts = \"", 2, 0, "{", ""],
	["open.inLineComment", CPP, F + "\t\t\t// ", 2, 0, "{", ""],
	["open.thenBlock", CPP, F + "\tif (a)", 2, 0, " {\nx;\n}", ""],
	["open.midLine", CPP, F + "\t\t\tif (a)  x;", 2, 11, "{", ""],
	["open.selection", CPP, F + "\t\t\tif (a) abc", 2, 11, "{", "sel:2:11:2:14"],
	["open.overwrite", CPP, F + "\tif (a)\n\t\t\tx", 3, 4, "{", "ovr"],
	["open.beyondEol", CPP, F + "\tif (a)\n", 3, 9, "{", "lay"],
	// ----- ( -----
	["paren.afterText", CPP, F + "\t\t\tfoo", 2, 0, "(", ""],
	["paren.top", CPP, "\t\tfoo", 1, 0, "(", ""],
	["paren.hash", CPP, "\t#define M", 1, 0, "(", ""],
	["paren.sameLine", CPP, F + "\t\t\tfoo(a, bar", 2, 0, "(", ""],
	["paren.ownLine", CPP, F + "\t\t\t", 2, 0, "(", ""],
	["paren.afterClose", CPP, F + "\t\t\tfoo(a) + bar", 2, 0, "(", ""],
	["paren.inParen", CPP, "foo(a,\n\t\t\tbar", 2, 0, "(", ""],
	["paren.call", CPP, F + "\t\t\tfoo", 2, 0, "(a, b);", ""],
	// ----- : -----
	["colon.case", CPP, F + "\tswitch (x) {\n\t\t\tcase 1", 3, 0, ":", ""],
	["colon.default", CPP, F + "\tswitch (x) {\n\t\t\tdefault", 3, 0, ":", ""],
	["colon.public", CPP, "class A {\n\t\tpublic", 2, 0, ":", ""],
	["colon.private", CPP, "class A {\n\t\tprivate", 2, 0, ":", ""],
	["colon.protected", CPP, "class A {\n\t\tprotected", 2, 0, ":", ""],
	["colon.label", CPP, F + "\t\tlabel", 2, 0, ":", ""],
	["colon.caseX", CPP, F + "\tswitch (x) {\n\t\t\tcaseX", 3, 0, ":", ""],
	["colon.defaultSpace", CPP, F + "\tswitch (x) {\n\t\t\tdefault ", 3, 0, ":", ""],
	["colon.scope", CPP, F + "\tswitch (x) {\n\t\t\tcase A", 3, 0, "::B:", ""],
	["colon.first", CPP, F + "\t\t", 2, 0, ":", ""],
	["colon.ternary", CPP, F + "\t\t\tx = a ? b ", 2, 0, ":", ""],
	["colon.caseTop", CPP, "\t\tcase 1", 1, 0, ":", ""],
	["colon.caseInString", CPP, F + "\tswitch (x) {\n\t\t\tcase \"a", 3, 0, ":", ""],
	// ----- その他 -----
	["java.close", JAVA, "class A {\n\tvoid f() {\n\t\tx;\n\t\t", 4, 0, "}", ""],
	["java.cr", JAVA, "class A {", 1, 0, "\n", ""],
	["text.close", TEXT, F + "\tif (a) {\n\t\tb;\n\t\t", 4, 0, "}", ""],
	["text.cr", TEXT, "int f() {", 1, 0, "\n", ""],
	["full.typed", CPP, "", 1, 1, "int f() {\nif (a) {\nb;\n}\nelse\n{\nc;\n}\nswitch (x) {\ncase 1:\nbreak;\ndefault:\nbreak;\n}\nfoo(a,\nb);\n}\n", ""],
	["full.class", CPP, "", 1, 1, "class A {\npublic:\nA();\nprivate:\nint x;\n};\n", ""],
	["full.tab8", CPP, "", 1, 1, "int f() {\nif (a) {\nb;\n}\n}\n", "tab:8"]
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
