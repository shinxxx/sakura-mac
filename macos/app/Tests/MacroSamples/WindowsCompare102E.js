// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 102 步（第 18 次全面対照）：ExpandParameter（原版 CSakuraEnvironment::ExpandParameter。タイトルバー・印刷のヘッダー／フッター・
// 外部コマンド・マクロで使う「$」の特殊文字）を全部の文字で比べる。
// ・書き方：$$・末尾の $・知らない文字・条件分岐 ${c?a$:b$:c$}（R・w・M・U・N・I・知らない条件・空の条件・入れ子・閉じない・部分の数）・
//   $<profile>（大文字小文字・知らない名前・閉じない）
// ・$A〜$Z・$a〜$z・$/ などの 1 文字を、文書の状態（無題・無題で変更あり・名前あり・名前ありで変更あり・上書き禁止・ビューモード・C/C++）ごとに
// ・ファイル名の形（拡張子なし・ドット 2 つ・先頭がドット・日本語と空白・大文字の拡張子・.c・.html・.pl）ごとの $F $f $g $/ $e $b $B $N $E・GetFilename・GetSaveFilename
// ・変更あり（${U?}）になるかどうか：保存後の編集・取り消し・やり直し・同じ文字への置換・選択だけ・コピー・入力改行コードの変更・文字コードの変更・
//   ブックマーク・変換で変わらない文字・該当なしのすべて置換など
// パスは <DATA>・<OUT> に、区切りは / に置き換える。日付・時刻の数字は 9 にする。$S・$I・$M はファイル名の終わりだけ書く。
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
// パスを <DATA>・<OUT> に、区切りを / にする（$F と $/ は同じ形になる）
function norm(s) {
	s = esc(s).replace(/\\/g, "/");
	var d = DATA.replace(/\\/g, "/").replace(/\/+$/, ""), o = OUT.replace(/\\/g, "/").replace(/\/+$/, "");
	// Mac の一時フォルダーは /var と /private/var の両方の書き方がある（長い方から置き換える）
	// 置き換えた後の名前は <DATA>・<OUT>（「％DATA％」と書くと CI がマクロの中の文字も置き換えてしまう）
	var forms = [["/private" + d, "<DATA>"], ["/private" + o, "<OUT>"], [d, "<DATA>"], [o, "<OUT>"]];
	for (var i = 0; i < forms.length; i++) {
		s = s.split(forms[i][0]).join(forms[i][1]);	// JScript の replace(文字列) は使わない（原版で止まった）
	}
	return s;
}
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return esc(a.join(""));
}
function caret() {
	return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
}
// $e は原版ではフォルダーの後に前の展開の残りの文字が続く（原版の bug。残りは実行ごとに変わる）ので、フォルダーの後ろは「…」にする
function folderOnly(s) {
	var d = "<DATA>/";
	return (s.indexOf(d) == 0 && s.length > d.length) ? d + "…" : s;
}
function ex(s) {
	var t = norm(Editor.ExpandParameter(s));
	return s == "$e" ? folderOnly(t) : t;
}
function v(name, f) {
	progress("call " + name);
	try {
		put(name, f());
	} catch (e) {
		put(name, "error=" + e.message);
	}
}
// 変更のある文書は閉じる前に DATA の下へ保存する（無題の変更を閉じると原版は保存の確認と名前を付けて保存の窓口を出し、止まることがある）
var SCRATCH = 0;
function closeClean() {
	Editor.CancelMode();
	if (Editor.ExpandParameter("${R?V$:L$:W$}") == "V") Editor.ViewMode();
	if (Editor.ExpandParameter("${R?V$:L$:W$}") == "L") Editor.ReadOnly();
	if (Editor.ExpandParameter("${U?1$:0$}") == "1") Editor.FileSaveAs(DATA + SEP + "scratch102e" + (++SCRATCH) + ".txt", -1, 0);
	Editor.FileClose();
}
function openFile(p) {
	progress("open " + p);
	closeClean();
	Editor.FileOpen(p);
}
function path(name) {
	return DATA + SEP + name;
}
// 新しい名前で保存した文書を作る（無題の文書に text を入れて FileSaveAs。文字コード UTF-8・改行 CRLF。
// SJIS で保存すると、ASCII だけのファイルを開き直すたびに自動判別（UTF-8）と前回の文字コードが違うという問い合わせが出る）
function makeFile(name, text) {
	closeClean();
	if (text != "") Editor.InsText(text);
	Editor.FileSaveAs(path(name), 4, 1);
}

// ----- 書き方（無題・変更なしの文書で） -----
var SYNTAX = [
	["empty", ""], ["plain", "abc"], ["dollar2", "$$"], ["dollarEnd", "$"], ["aDollarEnd", "a$"], ["dollar3", "$$$"],
	["dollar4", "$$$$"], ["unknownZ", "$z"], ["digit", "$1"], ["space", "$ x"], ["kanji", "$漢"], ["colon", "$:"],
	["colonText", "a$:b$}c"], ["close", "$}"], ["closeText", "a$}b"], ["open", "${"], ["openText", "a${b"],
	["uMod", "${U?mod$:clean$}"], ["uOne", "${U?mod$}"], ["uEmpty", "${U?$:clean$}"], ["uThree", "${U?a$:b$:c$}"],
	["uNoClose", "${U?a$:b"], ["uNoQ", "${Uabc"], ["uOnly", "${U"], ["uAfter", "x${U?a$:b$}y"],
	["rThree", "${R?view$:ro$:rw$}"], ["rTwo", "${R?view$:ro$}"], ["rFour", "${R?a$:b$:c$:d$}"],
	["wThree", "${w?grep$:out$:normal$}"], ["mTwo", "${M?rec$:norec$}"], ["nTwo", "${N?new$:named$}"], ["iTwo", "${I?icon$:noicon$}"],
	["unknownCond", "${X?a$:b$}"], ["emptyCond", "${?a$:b$}"], ["lowerU", "${u?a$:b$}"], ["condWord", "${Uxyz?a$:b$}"],
	["nest1", "${U?a${N?x$:y$}b$:c${N?p$:q$}d$}"], ["nest2", "${N?${U?1$:2$}$:3$}"], ["nest3", "${N?${N?${N?deep$:n3$}$:n2$}$:n1$}"],
	["twoConds", "x${U?a$:b$}y${N?c$:d$}z"], ["condDollar", "${U?$$$:x$}"], ["condCode", "${N?[$f]$:[$F]$}"], ["condCurly", "${{?a$:b$}"],
	["condDollarEnd", "${N?a$"], ["condColonEnd", "${N?a$:"], ["textAfterClose", "${N?a$:b$}$}tail"],
	["profile", "$<profile>"], ["profileUpper", "$<PROFILE>"], ["profileMixed", "[$<Profile>]x"], ["profileUnknown", "[$<foo>]x"],
	["profileEmpty", "[$<>]x"], ["profileNoClose", "[$<profile"], ["lt", "[$<]"], ["profileText", "a$<profile>b$<foo>c"],
	["title", "${w?$h$:アウトプット$:${I?$f$n$:$N$n$}$}${U?(更新)$} - $A $V ${R?(ビューモード)$:(上書き禁止)$}${M?  【キーマクロの記録中】$} $<profile>"],
	["titleInactive", "${w?$h$:アウトプット$:$f$n$}${U?(更新)$} - $A $V ${R?(ビューモード)$:(上書き禁止)$}${M?  【キーマクロの記録中】$} $<profile>"],
	["header", "$f"], ["footer", "- $p -"], ["footer2", "$p/$P"], ["mixed", "$y:$x/$$/$A"]
];
// 1 文字の特殊文字。日付・時刻は数字を 9 に、$S・$I・$M はファイル名の終わりだけにする
var CODES = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz/!#%&()*+,-.0;>?@[]^_`|~";
function codeValue(c) {
	var s = Editor.ExpandParameter("$" + c);
	if (c == "d" || c == "t" || c == "D" || c == "T") return norm(s).replace(/[0-9]+/g, "9");
	if (c == "e") return folderOnly(norm(s));
	if (c == "S" || c == "I" || c == "M") {
		var t = s.replace(/\\/g, "/");
		return t == "" ? "" : "…" + t.substring(t.lastIndexOf("/")).replace(/[0-9]+/g, "9");
	}
	return norm(s);
}
function allCodes(prefix) {
	for (var i = 0; i < CODES.length; i++) {
		var c = CODES.charAt(i);
		v(prefix + ".$" + c, function () { return codeValue(c); });
	}
	var CONDS = ["R", "w", "M", "U", "N", "I"];
	for (var k = 0; k < CONDS.length; k++) {
		var cond = CONDS[k];
		v(prefix + ".cond" + cond, function () { return ex("${" + cond + "?0$:1$:2$:3$}"); });
	}
	v(prefix + ".GetFilename", function () { return norm(Editor.GetFilename()); });
	v(prefix + ".GetSaveFilename", function () { return norm(Editor.GetSaveFilename()); });
}

section("syntax", function () {
	closeClean();
	for (var i = 0; i < SYNTAX.length; i++) {
		var s = SYNTAX[i][1];
		v("syntax." + SYNTAX[i][0], function () { return "[" + ex(s) + "]"; });
	}
});

// ----- 文書の状態ごとの全部の文字 -----
section("untitled", function () {
	closeClean();
	allCodes("untitled");
});
section("untitledMod", function () {
	closeClean();
	Editor.InsText("abc\r\nあいう");
	Editor.MoveCursor(2, 2, 0);
	allCodes("untitledMod");
});
section("named", function () {
	makeFile("x102named.txt", "abc\r\nあいう");
	Editor.MoveCursor(2, 3, 0);
	allCodes("named");
});
section("namedMod", function () {
	openFile(path("x102named.txt"));
	Editor.MoveCursor(1, 2, 0);
	Editor.InsText("Z");
	allCodes("namedMod");
});
section("readOnly", function () {
	openFile(path("x102named.txt"));
	Editor.ReadOnly();
	allCodes("readOnly");
	v("readOnly.InsText", function () { Editor.InsText("Q"); return docText() + " U=" + ex("${U?1$:0$}"); });
	Editor.ReadOnly();
});
section("viewMode", function () {
	openFile(path("x102named.txt"));
	Editor.ViewMode();
	allCodes("viewMode");
	v("viewMode.InsText", function () { Editor.InsText("Q"); return docText() + " U=" + ex("${U?1$:0$}"); });
	Editor.ReadOnly();
	v("viewMode+readOnly.R", function () { return ex("${R?view$:ro$:rw$}"); });
	Editor.ReadOnly();
	Editor.ViewMode();
	v("viewMode.off.R", function () { return ex("${R?view$:ro$:rw$}"); });
});
section("cpp", function () {
	makeFile("x102.cpp", "int main() {\r\n}\r\n");
	allCodes("cpp");
});

// ----- ファイル名の形 -----
var NAMES = ["x102noext", "x102.two.dots.cpp", ".x102hidden", "x102 日本語 名前.TXT", "x102.c", "x102.html", "x102.pl", "x102.", "x102.h.bak", "x102_a-b.java"];
section("names", function () {
	for (var i = 0; i < NAMES.length; i++) {
		var name = NAMES[i];
		progress("name " + name);
		try {
			makeFile(name, "x");
		} catch (e) {
			put("name[" + name + "].save", "error=" + e.message);
			continue;
		}
		var KEYS = ["F", "f", "g", "/", "e", "b", "B", "N", "E"];
		var a = [];
		for (var k = 0; k < KEYS.length; k++) a.push("$" + KEYS[k] + "=" + ex("$" + KEYS[k]));
		put("name[" + name + "]", a.join(" | "));
		v("name[" + name + "].GetFilename", function () { return norm(Editor.GetFilename()); });
		v("name[" + name + "].GetSaveFilename", function () { return norm(Editor.GetSaveFilename()); });
	}
});

// ----- 変更あり（${U?}）になるか -----
function st() {
	return "U=" + ex("${U?1$:0$}") + " undo=" + (Editor.IsPossibleUndo() ? 1 : 0) + " redo=" + (Editor.IsPossibleRedo() ? 1 : 0) + " " + docText() + " @" + caret();
}
var MODS = [
	["open", function () {}],
	["insert", function () { Editor.InsText("x"); }],
	["insertUndo", function () { Editor.InsText("x"); Editor.Undo(); }],
	["insertUndoRedo", function () { Editor.InsText("x"); Editor.Undo(); Editor.Redo(); }],
	["insertUndoRedoUndo", function () { Editor.InsText("x"); Editor.Undo(); Editor.Redo(); Editor.Undo(); }],
	["charBack", function () { Editor.Char(120); Editor.DeleteBack(); }],
	["charBackUndo1", function () { Editor.Char(120); Editor.DeleteBack(); Editor.Undo(); }],
	["charBackUndo2", function () { Editor.Char(120); Editor.DeleteBack(); Editor.Undo(); Editor.Undo(); }],
	["move", function () { Editor.MoveCursor(2, 2, 0); Editor.Right(); Editor.GoFileEnd(); }],
	["selectCopy", function () { Editor.SelectAll(); Editor.Copy(); }],
	["replaceNoHit", function () { Editor.ReplaceAll("zzz", "y", 0); }],
	["replaceSame", function () { Editor.ReplaceAll("abc", "abc", 0); }],
	["replaceSameUndo", function () { Editor.ReplaceAll("abc", "abc", 0); Editor.Undo(); }],
	["toLowerSame", function () { Editor.SelectLine(); Editor.ToLower(); }],
	["toUpper", function () { Editor.SelectLine(); Editor.ToUpper(); }],
	["tabToSpaceNoTab", function () { Editor.SelectAll(); Editor.TABToSPACE(); }],
	["sortSorted", function () { Editor.SelectAll(); Editor.SortAsc(); }],
	["chgmodEOL", function () { Editor.ChgmodEOL(3); }],
	// 文字コードだけ変えた文書は、閉じるときに原版は「テキストの変更は有りませんが、文字コードセットが変更されています。」と聞く（closeClean の FileClose）
	["chgCharSet", function () { Editor.ChgCharSet(0, 0); }],
	["chgCharSetSame", function () { Editor.ChgCharSet(4, 0); }],
	["chgCharSetBom", function () { Editor.ChgCharSet(4, 1); Editor.ChgCharSet(4, 0); }],
	["bookmark", function () { Editor.BookmarkSet(); }],
	["tabWidth", function () { Editor.ChangeTabWidth(8); Editor.ChangeTabWidth(4); }],
	["wrap", function () { Editor.ChangeWrapColumn(10); Editor.ChangeWrapColumn(120); }],
	["insEmpty", function () { Editor.InsText(""); }],
	["deleteEof", function () { Editor.GoFileEnd(); Editor.Delete(); }],
	["backTop", function () { Editor.GoFileTop(); Editor.DeleteBack(); }],
	["undoNothing", function () { Editor.Undo(); }],
	["pasteEmpty", function () { Editor.SetClipboard(0, ""); Editor.Paste(); }],
	["deleteSelectionEmpty", function () { Editor.MoveCursor(1, 2, 0); Editor.BeginSelect(); Editor.Delete(); }],
	["cutPaste", function () { Editor.SelectLine(); Editor.Cut(); Editor.Paste(); }],
	["indentNoSel", function () { Editor.IndentTab(); }],
	["unindentNothing", function () { Editor.SelectAll(); Editor.UnindentTab(); }],
	["trimNothing", function () { Editor.SelectAll(); Editor.RTrim(); }],
	["typeChange", function () { Editor.ChangeType(3); Editor.ChangeType(2); }],
	["saveAfterEdit", function () { Editor.InsText("x"); Editor.FileSave(); }],
	["saveThenUndo", function () { Editor.InsText("x"); Editor.FileSave(); Editor.Undo(); }],
	["saveThenUndoRedo", function () { Editor.InsText("x"); Editor.FileSave(); Editor.Undo(); Editor.Redo(); }],
	["editUndoSaveRedo", function () { Editor.InsText("x"); Editor.Undo(); Editor.FileSave(); Editor.Redo(); }],
	["reopen", function () { Editor.InsText("x"); Editor.FileSave(); Editor.FileReopen(); }]
];
section("modified", function () {
	for (var i = 0; i < MODS.length; i++) {
		// 毎回同じ中身のファイルを作り直して開く
		makeFile("x102mod.txt", "abc\r\nabc\r\ndef");
		closeClean();
		Editor.FileOpen(path("x102mod.txt"));
		var name = MODS[i][0];
		progress("mod " + name);
		try {
			MODS[i][1]();
			put("mod." + name, st());
		} catch (e) {
			put("mod." + name, "error=" + e.message);
		}
		Editor.ChgmodEOL(1);
	}
});

closeClean();
Editor.InsText(R.join("\r\n"));
