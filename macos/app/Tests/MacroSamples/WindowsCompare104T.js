// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 104 步（第 19 次全面対照）：文字ごとの変換表を比べる。
// ・10 種の文字の変換（ToLower・ToUpper・ToHankaku・ToHankata・ToZenKata・ToZenHira・HanKataToZenKata・HanKataToZenHira・
//   ToZenEi・ToHanEi。原版 CConvert_*）を、対象になりそうな文字（ASCII・Latin-1・ラテン拡張・ギリシャ・キリル・記号・
//   CJK の記号・ひらがな・カタカナ・カタカナ拡張・半角／全角形）1 字ずつに当てる（TAB で区切って 1 行に並べ、全部選択して変換）。
//   変わった字だけ「元>後」（16 進）を 32 字ごとの項目に書く。
// ・濁点・半濁点の組み合わせ（ｶﾞ・ﾊﾟ・ｳﾞ・ﾜﾞ・単独の ﾞﾟ・結合文字の U+3099・U+309A・ヴヷヺ・ゔ・ゝゞヽヾ 等）の文字列を 10 種で。
// ・コード変換 11 種（AutoToSJIS・JIStoSJIS・EUCtoSJIS・CodeCnvUNICODEtoSJIS・CodeCnvUNICODEBEtoSJIS・UTF8toSJIS・UTF7toSJIS・
//   SJIStoJIS・SJIStoEUC・SJIStoUTF8・SJIStoUTF7）を、日本語・英数・半角カナ・記号・SJIS にない字・サロゲートペアの文字列に。
//   SJISto* の結果をそのまま *toSJIS に戻したもの（往復）も。結果は 16 進。
// ・ソートの順（SortAsc・SortDesc：原版 CStringRef_comp）とマージ（Merge）を、1 字の行・大文字小文字・数字・空白・TAB・日本語・
//   サロゲートペア・空行の並びで。
// ・TAB→空白・空白→TAB を、TAB の前に幅の違う字（全角・半角カナ・あいまい幅・サロゲートペア・制御文字）がある行で（TAB 幅 4・8）。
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
// 文字列を UTF-16 の 16 進で（空は「-」）
function hexs(s) {
	s = String(s);
	if (s.length == 0) return "-";
	var a = [];
	for (var i = 0; i < s.length; i++) a.push(hex4(s.charCodeAt(i)));
	return a.join(" ");
}
function setText(text) {
	Editor.CancelMode();
	Editor.ChangeType(2);
	Editor.SelectAll();
	Editor.Delete();
	if (text != "") Editor.InsText(text);
	Editor.GoFileTop();
	Editor.CancelMode();
}
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return a.join("");
}
function caret() {
	return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
}
function sel() {
	var t = Editor.IsTextSelected();
	if (t == 0) return "nosel";
	return "sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + Editor.GetSelectColmFrom() + "-" + Editor.GetSelectLineTo() + ":" + Editor.GetSelectColmTo() + ")";
}
function run(cmd) {
	Editor[cmd]();
}

// ----- 対象の文字 -----
var RANGES = [
	[0x20, 0x7E], [0xA0, 0xFF], [0x100, 0x17F], [0x391, 0x3C9], [0x400, 0x45F],
	[0x2010, 0x2027], [0x2030, 0x203E], [0x2190, 0x2193], [0x2212, 0x2212], [0x2460, 0x2473], [0x2160, 0x216F],
	[0x3000, 0x303F], [0x3041, 0x309F], [0x30A0, 0x30FF], [0x31F0, 0x31FF], [0x3300, 0x3303],
	[0xFF01, 0xFF9F], [0xFFE0, 0xFFEE]
];
var CHARS = [];
for (var r = 0; r < RANGES.length; r++) {
	for (var c = RANGES[r][0]; c <= RANGES[r][1]; c++) CHARS.push(c);
}
var CONVS = ["ToLower", "ToUpper", "ToHankaku", "ToHankata", "ToZenKata", "ToZenHira",
	"HanKataToZenKata", "HanKataToZenHira", "ToZenEi", "ToHanEi"];

section("chars", function () {
	var src = [];
	for (var i = 0; i < CHARS.length; i++) src.push(String.fromCharCode(CHARS[i]));
	var line = src.join("\t");
	for (var k = 0; k < CONVS.length; k++) {
		var name = CONVS[k];
		try {
			setText(line);
			Editor.SelectAll();
			run(name);
			var out = docText().split("\t");
			if (out.length != src.length) {
				put("char." + name, "count " + out.length + "/" + src.length);
			}
			for (var b = 0; b < src.length; b += 32) {
				var d = [];
				for (var j = b; j < b + 32 && j < src.length; j++) {
					var o = j < out.length ? out[j] : "(none)";
					if (o !== src[j]) d.push(hex4(CHARS[j]) + ">" + (j < out.length ? hexs(o).replace(/ /g, "+") : o));
				}
				put("char." + name + "." + hex4(CHARS[b]), d.length ? d.join(" ") : "same");
			}
		} catch (e) {
			put("char." + name, "error=" + e.message);
		}
	}
});

// ----- 濁点・半濁点の組み合わせ -----
var COMBOS = [
	["kaDaku", "ｶﾞ"], ["haHandaku", "ﾊﾟ"], ["uDaku", "ｳﾞ"], ["waDaku", "ﾜﾞ"], ["woDaku", "ｦﾞ"], ["aDaku", "ｱﾞ"],
	["haDaku", "ﾊﾞ"], ["kaHandaku", "ｶﾟ"], ["daku", "ﾞ"], ["handaku", "ﾟ"], ["kaDakuDaku", "ｶﾞﾞ"], ["dakuKa", "ﾞｶ"],
	["kaSpDaku", "ｶ ﾞ"], ["choon", "ｰｰ"], ["kaComb", "が"], ["kataComb", "ガ"], ["hanComb", "ｶ゙"],
	["haComb2", "ぱ"], ["vu", "ヴ"], ["vuHira", "ゔ"], ["va", "ヷ"], ["vo", "ヺ"], ["iter", "ゝゞヽヾ"],
	["small", "ヵヶゕゖ"], ["fullDaku", "゛゜"], ["kanaMix", "ガギグゲゴパピプペポ"], ["hiraMix", "がぎぐげごぱぴぷぺぽ"],
	["tsu", "ッっｯ"], ["wi", "ヰヱヮゐゑゎ"], ["latin", "ÀÉÎÕÜ àéîõü ß ÿ Ÿ"], ["greek", "ΑΒΓ αβγ ς"], ["kana2", "アイウエオ・ー「」、。"],
	["yen", "\\¥￥＼"], ["tilde", "~〜～￣‾"], ["quote", "'\"‘’“”＇＂"], ["dash", "-‐−－―ー─"], ["space", " 　"],
	["sur", "𠮷あ😀ｱ"]
];
section("combo", function () {
	for (var i = 0; i < COMBOS.length; i++) {
		for (var k = 0; k < CONVS.length; k++) {
			var name = "combo." + COMBOS[i][0] + "." + CONVS[k];
			try {
				setText(COMBOS[i][1]);
				Editor.SelectAll();
				run(CONVS[k]);
				put(name, hexs(docText()) + " @" + caret() + " " + sel());
			} catch (e) {
				put(name, "error=" + e.message);
			}
		}
	}
});

// ----- コード変換 -----
var CODES = [
	["jp", "日本語ABC漢字です。"], ["ascii", "Hello, world! 123"], ["hankana", "ｶﾀｶﾅｰ｡｢｣"], ["kigou", "①Ⅱ㈱～∥－￢"],
	["nonSjis", "é€€丂𠮷"], ["mixed", "a\tb　c\\d~e"], ["empty", ""]
];
var TO = ["SJIStoJIS", "SJIStoEUC", "SJIStoUTF8", "SJIStoUTF7"];
var BACK = { SJIStoJIS: "JIStoSJIS", SJIStoEUC: "EUCtoSJIS", SJIStoUTF8: "UTF8toSJIS", SJIStoUTF7: "UTF7toSJIS" };
var FROM = ["AutoToSJIS", "JIStoSJIS", "EUCtoSJIS", "CodeCnvUNICODEtoSJIS", "CodeCnvUNICODEBEtoSJIS", "UTF8toSJIS", "UTF7toSJIS"];
section("code", function () {
	for (var i = 0; i < CODES.length; i++) {
		for (var k = 0; k < TO.length; k++) {
			var name = "code." + CODES[i][0] + "." + TO[k];
			try {
				setText(CODES[i][1]);
				Editor.SelectAll();
				run(TO[k]);
				var t = docText();
				put(name, hexs(t));
				// 往復
				Editor.SelectAll();
				run(BACK[TO[k]]);
				put(name + ".back", hexs(docText()));
				// 自動判別で戻す
				setText(t);
				Editor.SelectAll();
				Editor.AutoToSJIS();
				put(name + ".auto", hexs(docText()));
			} catch (e) {
				put(name, "error=" + e.message);
			}
		}
		// SJIS の文字列にそのまま *toSJIS を当てる
		for (var k = 0; k < FROM.length; k++) {
			var name = "code." + CODES[i][0] + "." + FROM[k];
			try {
				setText(CODES[i][1]);
				Editor.SelectAll();
				run(FROM[k]);
				put(name, hexs(docText()));
			} catch (e) {
				put(name, "error=" + e.message);
			}
		}
	}
	// 一部だけ選んで変換（選択の後ろ・キャレット）
	try {
		setText("abc日本語def\r\nghi");
		Editor.MoveCursor(1, 3, 0);
		Editor.MoveCursor(1, 7, 1);
		Editor.SJIStoUTF8();
		put("code.part.SJIStoUTF8", hexs(docText()) + " @" + caret() + " " + sel());
		Editor.Undo();
		put("code.part.undo", hexs(docText()) + " @" + caret() + " " + sel());
		Editor.CancelMode();
		Editor.MoveCursor(1, 2, 0);
		Editor.SJIStoUTF8();
		put("code.nosel.SJIStoUTF8", hexs(docText()) + " @" + caret() + " " + sel());
	} catch (e) {
		put("code.part", "error=" + e.message);
	}
});

// ----- ソートの順・マージ -----
function lines() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(hexs(Editor.GetLineStr(i).replace(/\r?\n$|\r$/, "")));
	return a;
}
function putLines(name, a) {
	for (var b = 0; b < a.length; b += 24) put(name + "." + b, a.slice(b, b + 24).join("|"));
	put(name + ".n", a.length + " @" + caret() + " " + sel());
}
var SORT1 = [];
for (var c = 0x20; c <= 0x7E; c++) SORT1.push(String.fromCharCode(c));
SORT1 = SORT1.concat(["あ", "ア", "ｱ", "Ａ", "ａ", "１", "亜", "一", "　", "¥", "é", "𠮷", "😀", "～", "〜", "ー", "ｰ"]);
var SORT2 = ["b", "B", "a", "A", "aa", "a", "a ", "a\t", "ab", "Ab", "10", "9", "09", "1", "", "", " b", "\tb", "a b", "a\tb",
	"あい", "アイ", "あ", "いあ", "漢字", "かんじ", "ｶﾝｼﾞ", "𠮷", "�", "z", "end"];
section("sort", function () {
	var cases = [["single", SORT1], ["words", SORT2]];
	for (var i = 0; i < cases.length; i++) {
		var cmds = ["SortAsc", "SortDesc"];
		for (var k = 0; k < cmds.length; k++) {
			var name = "sort." + cases[i][0] + "." + cmds[k];
			try {
				setText(cases[i][1].join("\r\n") + "\r\n");
				Editor.SelectAll();
				run(cmds[k]);
				putLines(name, lines());
				Editor.SelectAll();
				Editor.Merge();
				putLines(name + ".merge", lines());
			} catch (e) {
				put(name, "error=" + e.message);
			}
		}
	}
	// 最後の行に改行がないとき（原版：最終行はソートの対象外）
	try {
		setText("c\r\nb\r\na");
		Editor.SelectAll();
		Editor.SortAsc();
		putLines("sort.noEol", lines());
		setText("c\r\nb\r\na");
		Editor.MoveCursor(1, 1, 0);
		Editor.MoveCursor(3, 2, 1);
		Editor.SortAsc();
		putLines("sort.noEolPart", lines());
	} catch (e) {
		put("sort.noEol", "error=" + e.message);
	}
	// 改行コードの違う行（ソートで改行コードはその行についていく）
	try {
		setText("c\r\nb\na\rd\r\n");
		Editor.SelectAll();
		Editor.SortAsc();
		var n = Editor.GetLineCount(0), a = [];
		for (var j = 1; j <= n; j++) a.push(hexs(Editor.GetLineStr(j)));
		put("sort.eol", a.join("|") + " @" + caret() + " " + sel());
	} catch (e) {
		put("sort.eol", "error=" + e.message);
	}
});

// ----- TAB→空白・空白→TAB と文字の幅（TAB の前の字の幅で空白の数が変わる） -----
var WIDTHS = ["a", "あ", "ｱ", "Ａ", "é", "①", "─", "※", "〜", "\uD842\uDFB7", "\uD83D\uDE00", "\u0001", "\u00A0", "　", "ｶﾞ", "abcd", "あいう", "abc"];
section("tabs", function () {
	var t = [], s = [];
	for (var i = 0; i < WIDTHS.length; i++) {
		t.push(WIDTHS[i] + "\tb\t" + WIDTHS[i] + "\tc");
		s.push(WIDTHS[i] + "     b" + WIDTHS[i] + "        c   ");
	}
	try {
		setText(t.join("\r\n"));
		Editor.SelectAll();
		Editor.TABToSPACE();
		putLines("tabs.TABToSPACE", lines());
		setText(s.join("\r\n"));
		Editor.SelectAll();
		Editor.SPACEToTAB();
		putLines("tabs.SPACEToTAB", lines());
		Editor.ChangeTabWidth(8);
		setText(s.join("\r\n"));
		Editor.SelectAll();
		Editor.SPACEToTAB();
		putLines("tabs.SPACEToTAB8", lines());
		setText(t.join("\r\n"));
		Editor.SelectAll();
		Editor.TABToSPACE();
		putLines("tabs.TABToSPACE8", lines());
		Editor.ChangeTabWidth(4);
	} catch (e) {
		put("tabs", "error=" + e.message);
	}
});

setText("");
Editor.InsText(R.join("\r\n"));
