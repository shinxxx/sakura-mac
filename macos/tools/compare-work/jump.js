// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// タグジャンプの対照（第 8 次の全面重測）：Grep の結果・コンパイラーのメッセージなどの行と、ダイレクトタグジャンプ（tags ファイル）を、
// Windows 版（公式の sakura.exe v2.4.3）と Mac 版で比べる。make_work.py が作る（手で直さない）。JScript（ES3）で書く。
var SEED = %SEED%, COUNT = %COUNT%;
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
// 自分のファイルを指す行だけを作り、飛んだあとのこの窓口のキャレットの位置を書く（ほかの窓口は開かない）
var OUT = "%OUT%", SEP = OUT.indexOf("\\") >= 0 ? "\\" : "/", CUT = OUT.lastIndexOf(SEP);
var BASE = OUT.substring(0, CUT), SUB = OUT.substring(CUT + 1), SELF = "%SELF%", FULL = OUT + SEP + SELF;
function at() { return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x"); }
function show(s) { return esc(s.split(OUT).join("{OUT}").split(BASE).join("{BASE}").split(SUB).join("{SUB}").split(OUT.toUpperCase()).join("{OUT^}").replace(/\\/g, "/")); }
function num() { return pick(["" + (1 + rnd(34)), "" + (1 + rnd(34)), "" + (1 + rnd(34)), "0", "  " + (1 + rnd(30)), " " + (1 + rnd(30)) + " ", "99999", "012", "-3", "12a"]); }
function place() {
	var a = num(), b = pick(["" + (1 + rnd(12)), "" + (1 + rnd(12)), " " + rnd(12), rnd(3) + "   ", "0", "200"]);
	return pick(["(" + a + "," + b + ")", "(" + a + "," + b + ")", "(" + a + "," + b + "): str", "(" + a + "," + b + ")  [UTF-8]: str", "(" + a + ")", "(" + a + ") : error C2065: 'x'", "(" + a + ", " + b + ")", " (" + a + "," + b + ")", ":" + a, ":" + a + ":" + b, ":" + a + ":" + b + ": error: x", ":" + a + ":",
		": " + a, " line " + a, ", line " + a, "\", line " + a, "\" line " + a, " " + a, "", "\"", "(" + a + ":" + b + ")", "(" + a, "," + a, "#" + a, "[" + a + "]", "\t" + a, "\t" + a + "\t" + b, "\"(" + a + "," + b + ")", ">(" + a + ")", " :" + a, "(" + b + "," + a + ")(" + a + ")"]);
}
function path() { return pick([FULL, FULL, FULL, FULL, SELF, SELF, SUB + SEP + SELF, "." + SEP + SELF, ".." + SEP + SUB + SEP + SELF, FULL.toUpperCase(), FULL + "x", "none.txt", FULL.replace(/\\/g, "/"), OUT, BASE + SEP + SELF]); }
function front() { return pick(["", "", "", "\"", "・", "  ", "\t", "error: ", "In file included from ", "    at ", "File \"", "  File \"", "1>", "日本語 ", "日本語", "■\"", "<", "(", "'", ">", "- ", "#include \"", "a b c ", "a,", "=", "file:", "[", "Error E2034 "]); }
function headLine() { return pick(["◎\"" + BASE + "\"", "◎\"" + BASE + SEP + "\"", "■\"" + OUT + "\"", "■\"" + OUT + SEP + "\"", "■\"" + SUB + "\"", "■\"" + FULL + "\"", "■\"" + FULL + "\"  [UTF-8]", "■", "■\"" + SELF + "\"", "■\"" + SUB + SEP + SELF + "\"", "◆\"" + SELF + "\"", "◆\"" + SELF + "\"  [UTF-8]", "◎\"" + OUT + "\"", "", "・none.txt(1,1): x"]); }
function under() { return "・" + pick(["(  " + num() + "," + (1 + rnd(9)) + "   ): str", "(" + num() + "," + (1 + rnd(9)) + "): str", SELF + place(), SELF + place(), SUB + SEP + SELF + place(), FULL + place(), "(" + num() + ")", SELF]); }
Editor.SetDrawSwitch(0);
var FILL = [], WORDS = ["alpha beta", "\tint x;", "あいう えお", "x", "", "word word word word", "( )"];
for (var i = 0; i < 24; i++) FILL.push(WORDS[i % WORDS.length] + (i % 5 == 0 ? "" : " " + (i + 1)));
Editor.InsText("x\r\n");
Editor.FileSaveAs(FULL, 4, 1);
R.push("file=" + show(Editor.GetFilename()));
for (var seq = 0; seq < COUNT; seq++) {
	S = (SEED * 1000 + seq) * 7919 % 2147483646 + 1;
	rnd(2); rnd(2);
	var a = [], grep = rnd(2) == 0, row, text;
	if (grep) {
		for (var i = rnd(4); i >= 0; i--) { a.push(headLine()); if (rnd(4) == 0) a.push(under()); }
		a.push(under());
	} else a.push(front() + path() + place());
	row = 5 + a.length; text = a[a.length - 1];
	var col = rnd(3) == 0 ? 1 : 1 + rnd(text.length + 1);
	if (DONE["j" + SEED + "." + seq]) continue;
	begin("j" + SEED + "." + seq);
	Editor.SelectAll();
	Editor.Delete();
	Editor.InsText(FILL.slice(0, 5).concat(a, FILL.slice(5)).join("\r\n"));
	Editor.MoveCursor(row, col, 0);
	var from = at(), line = "j" + SEED + "." + seq + "=" + show(a.join("⏎"));
	try { Editor.TagJump(); line += " -> " + from + " → " + at(); } catch (e) { line += " -> error"; }
	try { Editor.TagJumpBack(); line += " → " + at(); } catch (e) { line += " -> error"; }
	R.push(line);
	finish(R.length - 1);
}
// ダイレクトタグジャンプ：tags ファイルを同じフォルダーに作り、キーワードの上で飛ぶ（見つかるのは 1 つだけの名前）
SELF = "self2.c";
FULL = OUT + SEP + SELF;
var NAMES = ["alpha", "beta", "Alpha", "foo_bar", "x1", "~Dtor", "operator", "日本語関数", "main", "B", "zeta9", "Alph", "alphabet", "ns::f", "_t"];
var BODY = [], TAGS = ["!_TAG_FILE_FORMAT\t2\t/extended format/", "!_TAG_FILE_SORTED\t%SORTED%\t/0=unsorted, 1=sorted, 2=foldcase/"], rows = [];
for (var i = 0; i < NAMES.length; i++) {
	var def = pick(["int ", "void ", "\tstatic ", "  ", "", "/* ", "  日本 "]) + NAMES[i] + pick(["(void)", " = 1;", "", "(int a, char *b) {", " \\ x", " /* $ ^ */", "\t/x/"]);
	BODY.push(def, pick(["{", "}", "", "\tx;"]));
	var pat = def.replace(/\\/g, "\\\\").replace(/\//g, "\\/"), no = BODY.length - 1;
	var adr = pick([no + "", no + ";\"", "/^" + pat + "$/;\"", "/^" + pat + "$/;\"", "/^" + pat + "/;\"", "?^" + pat + "$?;\"", "/^" + pat + "$/", no + ";/^" + pat + "$/;\"", "/^none$/;\""]);
	rows.push(NAMES[i] + "\t" + pick([SELF, SELF, SELF, "." + SEP + SELF, FULL]) + "\t" + adr + pick(["\tf", "\tf\tline:" + no, "\tkind:function\tline:" + no + "\tclass:A", "", "\td\tfile:", "\tv\tstruct:x\tfile:"]));
}
if ("%SORTED%" == "1") rows.sort();
Editor.SelectAll();
Editor.Delete();
Editor.InsText(TAGS.concat(rows).join("\r\n") + "\r\n");
Editor.FileSaveAs(OUT + SEP + "tags", %TAGCODE%, 1);
Editor.FileSaveAs(FULL, 4, 1);
for (var seq = 0; seq < NAMES.length * 2; seq++) {
	S = (SEED * 77 + seq) * 7919 % 2147483646 + 1;
	rnd(2); rnd(2);
	var k = NAMES[seq % NAMES.length], pre = pick(["", "  ", "x = ", "(", "日本 ", "\t"]);
	if (DONE["t" + SEED + "." + seq]) continue;
	begin("t" + SEED + "." + seq);
	Editor.SelectAll();
	Editor.Delete();
	Editor.InsText(BODY.concat(["", pre + k + pick(["", "();", " y", ")"])]).join("\r\n"));
	Editor.MoveCursor(BODY.length + 2, pre.length + 1 + (seq < NAMES.length ? 0 : rnd(k.length + 1)), 0);
	var from = at(), line = "t" + SEED + "." + seq + "=" + esc(k);
	try { Editor.DirectTagJump(); line += " -> " + from + " → " + at(); } catch (e) { line += " -> error"; }
	try { Editor.TagJumpBack(); line += " → " + at(); } catch (e) { line += " -> error"; }
	R.push(line);
	finish(R.length - 1);
}
R.push("tags=" + show(rows.join("⏎")));
Editor.SelectAll();
Editor.Delete();
Editor.SetDrawSwitch(1);
Editor.InsText(R.join("\r\n"));
