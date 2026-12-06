// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 77 步（第 6 次全面对照）：貼り付けとコピー。クリップボードの種類（普通・矩形・行）× 貼り付けの命令（Paste・PasteBox・InsBoxText）× 位置（行の途中・行末・最後の行・TAB の中・全角の中）と、選択・矩形選択の上への貼り付け、TAB・全角を桁の途中で切る矩形のコピー・削除・入力
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare77）が実行して compare77-mac/macros/ に書く。
// Windows：CI の compare77-windows が windows-macro.ps1 で実行して compare77-windows/macros/ に書く。比べるのは compare77/compare77.py。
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
function lineText(n) {
	return esc(String(Editor.GetLineStr(n)).replace(/[\r\n]+$/, ""));
}
function call(f, args) {
	if (args === undefined) args = [];
	if (args.length == 0) Editor[f]();
	else if (args.length == 1) Editor[f](args[0]);
	else if (args.length == 2) Editor[f](args[0], args[1]);
	else Editor[f](args[0], args[1], args[2]);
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

var BASE = "ab\tcdあいef\r\n12345678\r\n漢字かな\r\nx\r\nlast";
var CLIPS = [["n1", 0, "XY"], ["n2", 0, "L1\r\nL2"], ["n2e", 0, "L1\r\nL2\r\n"], ["box", 1, "B1\r\nB2\r\nB3"], ["line", 2, "LINE\r\n"]];
// [名前, 準備]
var AT = [
	["mid", function () { Editor.MoveCursor(2, 3, 0); }],
	["eol", function () { Editor.MoveCursor(1, 1, 0); Editor.GoLineEnd(); }],
	["last", function () { Editor.MoveCursor(5, 3, 0); }],
	["tabMid", function () { Editor.MoveCursorLayout(1, 1 + 3 * Editor.GetDefaultCharLength(), 0); }],
	["sel", function () { Editor.MoveCursor(2, 2, 0); Editor.MoveCursor(3, 2, 1); }],
	["boxSel", function () { Editor.MoveCursor(1, 2, 0); Editor.BeginBoxSelect(); Editor.MoveCursor(3, 3, 2); }]
];
var CMDS = [["Paste", function (s) { Editor.Paste(); }], ["PasteBox", function (s) { Editor.PasteBox(); }], ["InsBoxText", function (s) { Editor.InsBoxText(s); }]];

section("paste", function () {
	for (var k = 0; k < CLIPS.length; k++) {
		for (var a = 0; a < AT.length; a++) {
			for (var m = 0; m < CMDS.length; m++) {
				var name = CMDS[m][0] + "." + CLIPS[k][0] + "@" + AT[a][0];
				setText(BASE);
				Editor.SetClipboard(CLIPS[k][1], CLIPS[k][2]);
				try { AT[a][1](); } catch (e) { put(name, "error(start)=" + e.message); continue; }
				tryPut(name, function () {
					CMDS[m][1](CLIPS[k][2]);
					var r = docText() + " @" + caret() + " " + sel();
					Editor.CancelMode();
					return r;
				});
			}
		}
	}
});

var U = Editor.GetDefaultCharLength();	// 半角 1 桁のレイアウトの単位

// 桁で切る矩形（TAB・全角の途中）
section("box", function () {
	var BOX = [[1, 2, 3, 4], [1, 3, 3, 6], [1, 4, 4, 8], [1, 6, 3, 9], [2, 1, 5, 2], [3, 2, 3, 5]];	// 行, 桁(レイアウト), 行, 桁
	var OPS = [
		["sel", function () { return esc(Editor.GetSelectedString(0)); }],
		["copy", function () { Editor.Copy(); return esc(Editor.GetClipboard(0)); }],
		["delete", function () { Editor.Delete(); return docText() + " @" + caret(); }],
		["cut", function () { Editor.Cut(); return docText() + " @" + caret() + " clip=" + esc(Editor.GetClipboard(0)); }],
		["char", function () { Editor.Char(0x5A); return docText() + " @" + caret() + " " + sel(); }],
		["indentSp", function () { Editor.IndentSpace(); return docText() + " @" + caret() + " " + sel(); }],
		["insText", function () { Editor.InsText("Q"); return docText() + " @" + caret() + " " + sel(); }]
	];
	for (var b = 0; b < BOX.length; b++) {
		for (var o = 0; o < OPS.length; o++) {
			var bx = BOX[b];
			var name = "box" + bx.join("_") + "." + OPS[o][0];
			setText(BASE);
			Editor.MoveCursorLayout(bx[0], 1 + (bx[1] - 1) * U, 0);
			Editor.BeginBoxSelect();
			Editor.MoveCursorLayout(bx[2], 1 + (bx[3] - 1) * U, 2);	// 2：矩形選択
			put(name + ".range", sel());
			tryPut(name, OPS[o][1]);
			Editor.CancelMode();
		}
	}
});

// 行末より右のキャレット（矩形選択の開始の後の移動。選択は解除される）での削除・切り取り・入力
section("beyond", function () {
	var OPS = ["Delete", "DeleteBack", "Cut", "CutLine", "LineDeleteToEnd", "Paste", "InsText"];
	for (var o = 0; o < OPS.length; o++) {
		var name = "beyond." + OPS[o];
		setText(BASE);
		Editor.SetClipboard(0, "C");
		Editor.MoveCursor(4, 1, 0);
		Editor.BeginBoxSelect();
		Editor.MoveCursorLayout(4, 1 + 6 * U, 0);
		put(name + ".start", caret() + " " + sel());
		tryPut(name, function () {
			if (OPS[o] == "InsText") Editor.InsText("I"); else call(OPS[o]);
			return docText() + " @" + caret() + " clip=" + esc(Editor.GetClipboard(0));
		});
		// キャレットの横位置（$x は行末より右を表さない）：そこに「|」を入れて、補った空白で見る
		tryPut(name + ".probe", function () { Editor.InsText("|"); return docText(); });
		Editor.CancelMode();
	}
});

// 普通の選択のコピー（行末・最後の行・行全体）
section("copy", function () {
	var SELS = [["line2", 2, 1, 3, 1], ["toEol", 1, 3, 1, 20], ["toLast", 4, 1, 5, 5], ["all", 0, 0, 0, 0], ["none", 2, 3, 2, 3]];
	var CMD = ["Copy", "CopyLines", "CopyLinesWithLineNumber", "CopyLinesAsPassage", "CopyAddCRLF", "CopyCRLF", "Cut"];
	for (var s = 0; s < SELS.length; s++) {
		for (var c = 0; c < CMD.length; c++) {
			var x = SELS[s];
			var name = CMD[c] + "@" + x[0];
			setText(BASE);
			Editor.SetClipboard(0, "(empty)");
			if (x[0] == "all") Editor.SelectAll();
			else { Editor.MoveCursor(x[1], x[2], 0); Editor.MoveCursor(x[3], x[4], 1); }
			tryPut(name, function () {
				call(CMD[c]);
				return esc(Editor.GetClipboard(0)) + " doc=" + docText() + " @" + caret() + " " + sel();
			});
			Editor.CancelMode();
		}
	}
});
finish();
