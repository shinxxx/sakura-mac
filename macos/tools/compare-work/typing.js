// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 打鍵の対照（第 8 次の全面重測）：コードを 1 文字ずつ打ったとき（Editor.Char）の自動インデント・スマートインデントを、
// Windows 版（公式の sakura.exe v2.4.3）と Mac 版で比べる。make_work.py が作る（手で直さない）。JScript（ES3）で書く。
var SEED = %SEED%, COUNT = %COUNT%, STEPS = %STEPS%, TYPES = %TYPES%;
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
// Windows だけ：1 件ごとに進み具合（progress.log）と結果（results.log）を書く。原版が途中で落ちたときは、やり直して続きから始め、
// 落ちた 1 件は CRASH と書いて飛ばす（でたらめな数は件ごとに種を入れ直すので、飛ばしても残りは変わらない）
var FSO = null;
try { FSO = new ActiveXObject("Scripting.FileSystemObject"); } catch (e) {}
var DONE = {}, LOG = "%OUT%" + ("%OUT%".indexOf("\\") >= 0 ? "\\" : "/") + "results.log", PROG = LOG.replace("results.log", "progress.log");
function append(path, s) {
	var f = FSO.OpenTextFile(path, 8, true, -1);
	f.WriteLine(s);
	f.Close();
}
function readLines(path) {
	var a = [];
	if (!FSO.FileExists(path)) return a;
	var f = FSO.OpenTextFile(path, 1, false, -1);
	while (!f.AtEndOfStream) a.push(f.ReadLine());
	f.Close();
	return a;
}
function keyOf(line) { return /^[a-z]\d+\.\d+/.exec(line)[0]; }
function begin(key) {
	if (FSO) append(PROG, key);
}
function finish(from) {	// R の from 番目からあとが、済んだ 1 件の結果
	DONE[keyOf(R[from])] = 1;
	if (FSO) append(LOG, R.slice(from).join("\r\n"));
}
if (FSO) {
	var old = readLines(LOG), seen = readLines(PROG);
	for (var q = 0; q < old.length; q++) if (/^[a-z]\d+\.\d+/.test(old[q])) { R.push(old[q]); DONE[keyOf(old[q])] = 1; }
	if (seen.length > 0 && !DONE[seen[seen.length - 1]]) { R.push(seen[seen.length - 1] + "=CRASH"); finish(R.length - 1); }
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
var STARTS = ["", "int main()", "\tint a;", "\tif (a) {", "\t\tb = 1;", "    if (c)", "    {", "  x = foo(b,", "}", "\t}", "// comment {", "/* { */", "\t\"str{\";", "class A {", "public:", "\tcase 1:", "　全角の行", " \t mixed", "*  item", "# title", "\t\t", "  ", "switch (x) {", "日本語(", "\t{", "foo(", "  )", "if (a) { b(); }", "'}'", "a = \"x\\\"{\";"];
var TOKENS = ["if (a) {", "for (int i = 0; i < 3; i++) {", "}", "}", "} else {", "case 1:", "default:", "break;", "switch (x) {", "public:", "private:", "class A {", "foo(a,", "b);", ")", "/* comment", " * x", " */", "// note {", "\"str{\"", "'}'", "#define X(a) \\",
	"return x;", "a = b +", "日本語", "　", "\t", " ", "{", "(", "{ x }", "(a)(b)", ":", "a:", "a ? b : c;", "* item", "> quote", "# head", "if (a)", "else", "do {", "} while (0);", "struct S {", "};", "x[1] = {1, 2};", "\\", "'{", "\"(", "あ{", "}}", "))", "{{", "/*{*/", "*/ }", "end", "<li>"];
var OPS = "DeleteBack DeleteBack Delete Up Down Left Right GoLineTop GoLineEnd GoLineEnd IndentTab UnindentTab Undo Undo Redo ChgmodINS Down_Sel SelectLine Paste Enter Enter Enter InsText WordDeleteToStart GoFileEnd CharIme".split(" ");
function typing(s) { for (var i = 0; i < s.length; i++) Editor.Char(s.charCodeAt(i)); }
Editor.SetDrawSwitch(0);
for (var seq = 0; seq < COUNT; seq++) {
	S = (SEED * 1000 + seq) * 7919 % 2147483646 + 1;
	rnd(2); rnd(2);
	var n = rnd(8), a = [], type = pick(TYPES), wrap = pick([120, 120, 120, 40, 20]), tab = pick([4, 4, 8, 2]);
	for (var i = 0; i < n; i++) a.push(pick(STARTS));
	var before = a.join("\r\n"), last, id = "v" + SEED + "." + seq;
	if (DONE[id]) continue;
	begin(id);
	var first = R.length;
	Editor.CancelMode();
	if (!Editor.IsInsMode()) Editor.ChgmodINS();
	Editor.ChangeType(type);
	Editor.SelectAll();
	Editor.Delete();
	if (before != "") Editor.InsText(before);
	Editor.ChangeWrapColumn(wrap);
	Editor.ChangeTabWidth(tab);
	Editor.SetClipboard(0, pick(["CL1\r\nCL2", "  {\r\n", "x"]));
	if (rnd(2) == 0) Editor.GoFileEnd(); else { Editor.GoFileTop(); Editor.MoveCursor(1 + rnd(n + 1), 1 + rnd(12), 0); }
	last = docText();
	R.push(id + ".0=start type=" + type + " wrap=" + wrap + " tab=" + tab + " -> " + state() + " | " + esc(last));
	for (var step = 1; step <= STEPS; step++) {
		var line = id + "." + step + "=";
		try {
			if (rnd(5) < 3) {
				var tk = pick(TOKENS), cr = rnd(5) < 3;
				line += "type('" + esc(tk) + "'" + (cr ? "+CR" : "") + ")";
				typing(tk);
				if (cr) Editor.Char(13);
			} else {
				var f = pick(OPS);
				line += f;
				if (f == "Enter") Editor.Char(13);
				else if (f == "InsText") Editor.InsText(pick(TOKENS));
				else if (f == "CharIme") Editor.CharIme(pick([0x3042, 0x7D, 0x28]));
				else if (/^(GoLine|SelectLine|Paste)/.test(f)) Editor[f](0);
				else Editor[f]();
			}
			var now = docText();
			line += " -> " + state() + " | " + (now == last ? "=" : esc(now));
			last = now;
		} catch (e) {
			line += " -> error";
		}
		R.push(line);
	}
	Editor.CancelMode();
	var u = 0;
	while (Editor.IsPossibleUndo() && docText() != before && u < 90) { Editor.Undo(); u++; }
	R.push(id + ".u=undo " + u + " -> " + state() + " | " + (docText() == before ? "same" : esc(docText())));
	u = 0;
	while (Editor.IsPossibleRedo() && u < 90) { Editor.Redo(); u++; }
	R.push(id + ".r=redo " + u + " -> " + state() + " | " + (docText() == last ? "same" : esc(docText())));
	finish(first);
}
Editor.CancelMode();
if (!Editor.IsInsMode()) Editor.ChgmodINS();
Editor.ChangeType(2);
Editor.ChangeWrapColumn(10240);
Editor.SelectAll();
Editor.Delete();
Editor.SetDrawSwitch(1);
Editor.InsText(R.join("\r\n"));
