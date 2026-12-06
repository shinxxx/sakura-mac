// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 75 步（第 5 次全面对照）：変換の命令（大文字・小文字、全角・半角、ひらがな・カタカナ、TAB・空白）を、文字の表（ASCII・全角英数・半角カナ・ひらがな・カタカナ・記号・ラテン文字など）の各行に実行して比べる。
// Mac：App 単元テスト Step64DumpTests.testMacros（SAKURA_STEP64_MACROS=WindowsCompare75）が実行して compare75-mac/macros/ に書く。
// Windows：CI の compare75-windows が windows-macro.ps1 で実行して compare75-windows/macros/ に書く。比べるのは compare75/compare75.py。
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

// 1 行に 1 種類の文字（ASCII 以外は \u で書く）
var LINES = [
	"!\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~",
	"\uFF01\uFF02\uFF03\uFF04\uFF05\uFF06\uFF07\uFF08\uFF09\uFF0A\uFF0B\uFF0C\uFF0D\uFF0E\uFF0F\uFF10\uFF11\uFF12\uFF13\uFF14\uFF15\uFF16\uFF17\uFF18\uFF19\uFF1A\uFF1B\uFF1C\uFF1D\uFF1E\uFF1F\uFF20\uFF21\uFF22\uFF23\uFF24\uFF25\uFF26\uFF27\uFF28\uFF29\uFF2A\uFF2B\uFF2C\uFF2D\uFF2E\uFF2F\uFF30\uFF31\uFF32\uFF33\uFF34\uFF35\uFF36\uFF37\uFF38\uFF39\uFF3A\uFF3B\uFF3C\uFF3D\uFF3E\uFF3F\uFF40\uFF41\uFF42\uFF43\uFF44\uFF45\uFF46\uFF47\uFF48\uFF49\uFF4A\uFF4B\uFF4C\uFF4D\uFF4E\uFF4F\uFF50\uFF51\uFF52\uFF53\uFF54\uFF55\uFF56\uFF57\uFF58\uFF59\uFF5A\uFF5B\uFF5C\uFF5D\uFF5E",
	"\uFF61\uFF62\uFF63\uFF64\uFF65\uFF66\uFF67\uFF68\uFF69\uFF6A\uFF6B\uFF6C\uFF6D\uFF6E\uFF6F\uFF70\uFF71\uFF72\uFF73\uFF74\uFF75\uFF76\uFF77\uFF78\uFF79\uFF7A\uFF7B\uFF7C\uFF7D\uFF7E\uFF7F\uFF80\uFF81\uFF82\uFF83\uFF84\uFF85\uFF86\uFF87\uFF88\uFF89\uFF8A\uFF8B\uFF8C\uFF8D\uFF8E\uFF8F\uFF90\uFF91\uFF92\uFF93\uFF94\uFF95\uFF96\uFF97\uFF98\uFF99\uFF9A\uFF9B\uFF9C\uFF9D\uFF9E\uFF9F\uFF76\uFF9E\uFF77\uFF9E\uFF8A\uFF9F\uFF8B\uFF9F\uFF73\uFF9E\uFF9C\uFF9E\uFF66\uFF9E\uFF8E\uFF9F",
	"\u3041\u3042\u3043\u3044\u3045\u3046\u3047\u3048\u3049\u304A\u304B\u304C\u304D\u304E\u304F\u3050\u3051\u3052\u3053\u3054\u3055\u3056\u3057\u3058\u3059\u305A\u305B\u305C\u305D\u305E\u305F\u3060\u3061\u3062\u3063\u3064\u3065\u3066\u3067\u3068\u3069\u306A\u306B\u306C\u306D\u306E\u306F\u3070\u3071\u3072\u3073\u3074\u3075\u3076\u3077\u3078\u3079\u307A\u307B\u307C\u307D\u307E\u307F\u3080\u3081\u3082\u3083\u3084\u3085\u3086\u3087\u3088\u3089\u308A\u308B\u308C\u308D\u308E\u308F\u3090\u3091\u3092\u3093\u3094\u3095\u3096\u309D\u309E",
	"\u30A1\u30A2\u30A3\u30A4\u30A5\u30A6\u30A7\u30A8\u30A9\u30AA\u30AB\u30AC\u30AD\u30AE\u30AF\u30B0\u30B1\u30B2\u30B3\u30B4\u30B5\u30B6\u30B7\u30B8\u30B9\u30BA\u30BB\u30BC\u30BD\u30BE\u30BF\u30C0\u30C1\u30C2\u30C3\u30C4\u30C5\u30C6\u30C7\u30C8\u30C9\u30CA\u30CB\u30CC\u30CD\u30CE\u30CF\u30D0\u30D1\u30D2\u30D3\u30D4\u30D5\u30D6\u30D7\u30D8\u30D9\u30DA\u30DB\u30DC\u30DD\u30DE\u30DF\u30E0\u30E1\u30E2\u30E3\u30E4\u30E5\u30E6\u30E7\u30E8\u30E9\u30EA\u30EB\u30EC\u30ED\u30EE\u30EF\u30F0\u30F1\u30F2\u30F3\u30F4\u30F5\u30F6\u30F7\u30F8\u30F9\u30FA\u30FD\u30FE\u30FC",
	"\u3000\u3001\u3002\u30FB\u30FC\u301C\uFF5E\u300C\u300D\u300E\u300F\u3010\u3011\uFFE5\uFF04\uFF3C\uFFE3\u2018\u2019\u201C\u201D\u301D\u301F\u309B\u309C",
	"\u00E0\u00E9\u00EE\u00F5\u00FC\u00DF\u00C0\u00C9\u00CE\u00D5\u00DC\u0100\u0101\u0152\u0153 \u0391\u0392\u0393\u03B1\u03B2\u03B3 \u0410\u0411\u0412\u0430\u0431\u0432 \u01C5 \uFB01 \u2160\u2171 \u2460",
	"Tab\u0009here  two  spaces\u0009\u0009x   \u0009 end",
	"ab\u0009c\u0009  d\u3000\u0009e"
];
// 論理行 l の全体を選ぶ（折り返しがあっても行全体。MoveCursor は論理位置、3 番目の引数 1 は選択）
function selectLine(l) {
	Editor.MoveCursor(l, 1, 0);
	Editor.MoveCursor(l, LINES[l - 1].length + 1, 1);
}
var CV = ["ToLower", "ToUpper", "ToHankaku", "ToHankata", "ToZenEi", "ToHanEi", "ToZenKata", "ToZenHira",
	"HanKataToZenKata", "HanKataToZenHira", "TABToSPACE", "SPACEToTAB"];

section("元", function () {
	setText(LINES.join("\r\n"));
	for (var l = 1; l <= LINES.length; l++) put("line" + l, lineText(l));
});

// 行ごとに選んで変換（変換した行の文字・キャレット・選択、取り消しで戻るか）
section("変換", function () {
	setText(LINES.join("\r\n"));
	var orig = docText();
	for (var c = 0; c < CV.length; c++) {
		for (var l = 1; l <= LINES.length; l++) {
			tryPut(CV[c] + "@" + l, function () {
				Editor.CancelMode();
				selectLine(l);
				call(CV[c]);
				var r = lineText(l) + " @" + caret() + " " + sel();
				Editor.Undo();
				if (docText() != orig) { r += " undo=" + lineText(l); setText(LINES.join("\r\n")); }
				return r;
			});
		}
	}
});

// 選択なし（原版は何もしない／キャレットの所の文字？）と全部選択
section("選択なし・全部", function () {
	for (var c = 0; c < CV.length; c++) {
		setText(LINES.join("\r\n"));
		Editor.MoveCursor(3, 3, 0);
		tryPut(CV[c] + "@nosel", function () { call(CV[c]); return lineText(3) + " @" + caret() + " " + sel(); });
		setText(LINES.join("\r\n"));
		Editor.SelectAll();
		tryPut(CV[c] + "@all", function () { call(CV[c]); return Editor.GetLineCount(0) + " " + lineText(8) + " " + lineText(9) + " @" + caret() + " " + sel(); });
	}
});

// TAB 幅 8 で TAB・空白の変換
section("TAB幅8", function () {
	Editor.ChangeTabWidth(8);
	var cv = ["TABToSPACE", "SPACEToTAB"];
	for (var c = 0; c < cv.length; c++) {
		for (var l = 8; l <= 9; l++) {
			setText(LINES.join("\r\n"));
			selectLine(l);
			tryPut(cv[c] + "@tab8." + l, function () { call(cv[c]); return lineText(l); });
		}
	}
	Editor.ChangeTabWidth(4);
});

finish();
