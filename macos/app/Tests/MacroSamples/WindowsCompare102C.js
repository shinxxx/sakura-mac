// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 102 步（第 18 次全面対照）：ExpandParameter の $C（原版 CEditView::GetCurrentTextForSearch。検索・置換・Grep の窓口の
// 初めの文字、キーワードヘルプ、タグジャンプ、外部コマンドの $C でも使う「カーソル位置の単語か選択範囲」）を比べる。
// ・選択なし：各行の 1 桁ずつ（英数・記号・空白・TAB・日本語（漢字・ひらがな・カタカナ・長音・々）・全角英数・半角カナ・空行・行末・
//   折り返した長い行のレイアウト行の境目）
// ・選択あり：行の中・後ろからの選択・複数行（改行までで切る）・改行から始まる選択・1 行の選択・矩形選択・TAB と空白・300 文字（長さの制限）・
//   U+2028・U+0085（拡張改行は既定ではオフ）
// それぞれ $C の値と、そのあとのキャレット・選択（$C で選択が変わらないか）を書く。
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
function esc(s) {
	var n = String(s).length;	// 置き換える前の長さ
	s = String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>")
		.replace(/　/g, "<ZSP>");
	var o = "";
	for (var i = 0; i < s.length; i++) {
		var c = s.charCodeAt(i);
		if (c < 0x20 || c == 0x7F || (c >= 0x80 && c < 0xA0) || (c >= 0x2000 && c < 0x2070) || c == 0xFEFF)
			o += "<U+" + hex4(c) + ">";
		else
			o += s.charAt(i);
	}
	// 長い文字は長さと始め・終わりだけ書く
	if (o.length > 60) o = "len" + n + ":" + o.substring(0, 8) + "…" + o.substring(o.length - 8);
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
function setText(text) {
	Editor.CancelMode();
	Editor.ChangeType(2);
	Editor.SelectAll();
	Editor.Delete();
	if (text != "") Editor.InsText(text.replace(/\n/g, "\r\n"));
	Editor.GoFileTop();
	Editor.CancelMode();
}
function current() {
	var c = Editor.ExpandParameter("$C");
	return "[" + esc(c) + "] @" + caret() + " " + sel();
}

var LONG = "";
for (var i = 0; i < 300; i++) LONG += "a";
var LINES = [
	"foo bar_baz 123 x",
	"日本語テキストです。カタカナとひらがな",
	"  indented\tword  ",
	"a.b-c(d)=e;f",
	"",
	"ｶﾀｶﾅ ＡＢＣ１２３ abc",
	"サーバー々時々ABCabc＿全角",
	"$x @y #z %w",
	LONG,
	"p\u2028q\u0085r",
	"end"
];
var TEXT = LINES.join("\n");

section("caret", function () {
	setText(TEXT);
	for (var l = 1; l <= LINES.length; l++) {
		var len = LINES[l - 1].length;
		var cols = [];
		if (len > 30) cols = [1, 2, 119, 120, 121, 122, 150, 240, 241, 300, 301];
		else for (var c = 1; c <= len + 1; c++) cols.push(c);
		for (var k = 0; k < cols.length; k++) {
			var name = "caret." + l + ":" + cols[k];
			try {
				Editor.CancelMode();
				Editor.MoveCursor(l, cols[k], 0);
				put(name, current());
			} catch (e) {
				put(name, "error=" + e.message);
			}
		}
	}
});

// [名前, 始めの行, 桁, 終わりの行, 桁, 選び方（0：普通・2：矩形・"line"：SelectLine・"all"：SelectAll・"word"：SelectWord）]
var SELS = [
	["inLine", 1, 5, 1, 12, 0],
	["backward", 1, 12, 1, 5, 0],
	["multiLine", 1, 5, 2, 4, 0],
	["fromEol", 1, 18, 2, 4, 0],
	["fromEolBack", 2, 4, 1, 18, 0],
	["toEol", 1, 13, 1, 18, 0],
	["toNextTop", 1, 13, 2, 1, 0],
	["emptyLine", 5, 1, 6, 3, 0],
	["leadingSpace", 3, 1, 3, 11, 0],
	["withTab", 3, 3, 3, 15, 0],
	["trailingSpace", 3, 12, 3, 19, 0],
	["japanese", 2, 2, 2, 8, 0],
	["box", 1, 5, 2, 8, 2],
	["boxBack", 2, 8, 1, 5, 2],
	["boxFromEmpty", 5, 1, 6, 4, 2],
	["long300", 9, 1, 9, 301, 0],
	["long300PlusNext", 9, 1, 10, 2, 0],
	["long259", 9, 1, 9, 260, 0],
	["long260", 9, 1, 9, 261, 0],
	["ls", 10, 1, 10, 6, 0],
	["nel", 10, 3, 10, 6, 0],
	["line", 1, 3, 0, 0, "line"],
	["lineEmpty", 5, 1, 0, 0, "line"],
	["all", 1, 1, 0, 0, "all"],
	["word", 1, 6, 0, 0, "word"],
	["wordJp", 2, 2, 0, 0, "word"]
];
section("selection", function () {
	for (var i = 0; i < SELS.length; i++) {
		var s = SELS[i], name = "sel." + s[0];
		try {
			setText(TEXT);
			Editor.MoveCursor(s[1], s[2], 0);
			if (s[5] === "line") Editor.SelectLine();
			else if (s[5] === "all") Editor.SelectAll();
			else if (s[5] === "word") Editor.SelectWord();
			else Editor.MoveCursor(s[3], s[4], s[5] == 2 ? 2 : 1);
			var before = sel();
			put(name, before + " -> " + current());
		} catch (e) {
			put(name, "error=" + e.message);
		}
	}
});

// 折り返し桁を変えたとき（レイアウト行の境目の単語）と、選択の中のキャレット
section("wrap", function () {
	setText("hello world foobar baz\nあいうえおかきくけこ");
	Editor.ChangeWrapColumn(10);
	var P = [[1, 1], [1, 6], [1, 7], [1, 10], [1, 11], [1, 12], [1, 13], [1, 18], [1, 19], [1, 20], [2, 5], [2, 6], [2, 7]];
	for (var i = 0; i < P.length; i++) {
		var name = "wrap." + P[i][0] + ":" + P[i][1];
		try {
			Editor.CancelMode();
			Editor.MoveCursor(P[i][0], P[i][1], 0);
			put(name, current());
		} catch (e) {
			put(name, "error=" + e.message);
		}
	}
	Editor.ChangeWrapColumn(120);
});

setText("");
Editor.InsText(R.join("\r\n"));
