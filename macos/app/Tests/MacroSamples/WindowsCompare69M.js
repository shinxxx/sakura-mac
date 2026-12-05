// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 69 步（再一次全面对照）：マクロ関数の返す値を Windows 版と Mac 版で比べる。
// 原版 CSMacroMgr の関数の表（m_MacroFuncInfoArr）の全部を、ふつうの引数・範囲外の引数・引数なしで呼ぶ。
// 窓口の大きさで変わる値（GetViewLines 等）は「>0」のように形だけ、日付は数字を 9 にして書く。
// パスは %DATA%・%OUT%・<HOME> に置き換える。
// JScript（ES3）で書く。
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
	progress(name + "=" + value);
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
function norm(s) {
	s = esc(s);
	var d = DATA.replace(/[\/\\]+$/, ""), o = OUT.replace(/[\/\\]+$/, "");
	while (s.indexOf(d) >= 0) s = s.replace(d, "%DATA%");
	while (s.indexOf(o) >= 0) s = s.replace(o, "%OUT%");
	return s.replace(/\\/g, "/");
}
// f を呼んで値（または error=）を書く。値は typeof も（数と文字の違いを見る）
function v(name, f) {
	progress("call " + name);
	try {
		var r = f();
		put(name, (typeof r) + ":" + norm(r));
	} catch (e) {
		put(name, "error=" + e.message);
	}
}
function caret() {
	return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
}

section("文書", function () {
	Editor.ChangeTabWidth(4);
	Editor.ChangeWrapColm(20);
	Editor.SelectAll();
	Editor.Delete();
	Editor.InsText("abc あいう\tdef\r\nline2 word\r\n\r\n長い行 0123456789 0123456789 0123456789\r\nlast");
	Editor.MoveCursor(2, 3, 0);
});

section("基本", function () {
	v("GetFilename", function () { return Editor.GetFilename(); });
	v("GetSaveFilename", function () { return Editor.GetSaveFilename(); });
	v("GetLineCount(0)", function () { return Editor.GetLineCount(0); });
	v("GetLineCount(1)", function () { return Editor.GetLineCount(1); });
	v("GetLineCount(2)", function () { return Editor.GetLineCount(2); });
	v("GetLineStr(0)", function () { return Editor.GetLineStr(0); });
	v("GetLineStr(1)", function () { return Editor.GetLineStr(1); });
	v("GetLineStr(5)", function () { return Editor.GetLineStr(5); });
	v("GetLineStr(6)", function () { return Editor.GetLineStr(6); });
	v("GetLineStr(-1)", function () { return Editor.GetLineStr(-1); });
	v("GetLineStr()", function () { return Editor.GetLineStr(); });
	v("IsTextSelected", function () { return Editor.IsTextSelected(); });
	v("GetSelectedString(0).nosel", function () { return Editor.GetSelectedString(0); });
	Editor.MoveCursor(1, 2, 0); Editor.MoveCursor(2, 4, 1);
	v("GetSelectedString(0)", function () { return Editor.GetSelectedString(0); });
	v("GetSelectedString(1)", function () { return Editor.GetSelectedString(1); });
	v("GetSelectLineFrom", function () { return Editor.GetSelectLineFrom(); });
	v("GetSelectColmFrom", function () { return Editor.GetSelectColmFrom(); });
	v("GetSelectColumnFrom", function () { return Editor.GetSelectColumnFrom(); });
	v("GetSelectLineTo", function () { return Editor.GetSelectLineTo(); });
	v("GetSelectColmTo", function () { return Editor.GetSelectColmTo(); });
	v("GetSelectColumnTo", function () { return Editor.GetSelectColumnTo(); });
	Editor.CancelMode();
	v("GetSelectLineFrom.nosel", function () { return Editor.GetSelectLineFrom(); });
	v("GetSelectColmTo.nosel", function () { return Editor.GetSelectColmTo(); });
	v("IsInsMode", function () { return Editor.IsInsMode(); });
	v("GetCharCode", function () { return Editor.GetCharCode(); });
	v("GetLineCode", function () { return Editor.GetLineCode(); });
	v("IsPossibleUndo", function () { return Editor.IsPossibleUndo(); });
	v("IsPossibleRedo", function () { return Editor.IsPossibleRedo(); });
	v("IsTextSelectingLock", function () { return Editor.IsTextSelectingLock(); });
	v("GetViewTop", function () { return Editor.GetViewTop(); });
	v("GetViewLines>0", function () { return Editor.GetViewLines() > 0; });
	v("GetViewColumns>0", function () { return Editor.GetViewColumns() > 0; });
	v("GetDefaultCharLength", function () { return Editor.GetDefaultCharLength(); });
	v("IsShownStatus", function () { return Editor.IsShownStatus(); });
	v("GetDrawSwitch", function () { return Editor.GetDrawSwitch(); });
	v("SetDrawSwitch(0)", function () { return Editor.SetDrawSwitch(0); });
	v("GetDrawSwitch.after0", function () { return Editor.GetDrawSwitch(); });
	v("SetDrawSwitch(1)", function () { return Editor.SetDrawSwitch(1); });
	v("SetDrawSwitch(5)", function () { return Editor.SetDrawSwitch(5); });
	v("GetDrawSwitch.after5", function () { return Editor.GetDrawSwitch(); });
	Editor.SetDrawSwitch(1);
});

section("タブ幅・折り返し桁・SPACE", function () {
	var TABS = [0, 1, 2, 4, 8, 64, 65, 100, -1];
	for (var i = 0; i < TABS.length; i++) {
		var a = TABS[i];
		v("ChangeTabWidth(" + a + ")", function () { return Editor.ChangeTabWidth(a) + " now=" + Editor.ChangeTabWidth(0); });
	}
	Editor.ChangeTabWidth(4);
	var WRAPS = [0, 1, 9, 10, 11, 40, 10240, 10241, 99999, -1];
	for (var j = 0; j < WRAPS.length; j++) {
		var w = WRAPS[j];
		v("ChangeWrapColm(" + w + ")", function () { return Editor.ChangeWrapColm(w) + " now=" + Editor.ChangeWrapColumn(0) + " layout=" + Editor.GetLineCount(1); });
	}
	Editor.ChangeWrapColm(20);
	v("ChangeInsertSpace(-1)", function () { return Editor.ChangeInsertSpace(-1); });
	v("ChangeInsertSpace(2)", function () { return Editor.ChangeInsertSpace(2) + " now=" + Editor.ChangeInsertSpace(-1); });
	Editor.ChangeInsertSpace(0);
});

section("位置の変換", function () {
	var LN = [1, 2, 4, 5, 6, 7, 8, 9, 0, 99];
	for (var i = 0; i < LN.length; i++) {
		var n = LN[i];
		v("LayoutToLogicLineNum(" + n + ")", function () { return Editor.LayoutToLogicLineNum(n); });
	}
	var LC = [[1, 1], [1, 5], [4, 1], [4, 15], [4, 25], [4, 40], [5, 5], [6, 1], [0, 0], [99, 1]];
	for (var j = 0; j < LC.length; j++) {
		var y = LC[j][0], x = LC[j][1];
		v("LogicToLayoutLineNum(" + y + "," + x + ")", function () { return Editor.LogicToLayoutLineNum(y, x); });
		v("LineColumnToIndex(" + y + "," + x + ")", function () { return Editor.LineColumnToIndex(y, x); });
		v("LineIndexToColumn(" + y + "," + x + ")", function () { return Editor.LineIndexToColumn(y, x); });
	}
});

section("文字の幅", function () {
	var S = ["", "a", "あ", "ｱ", "\t", "a\tb", "あ\tb", "😀", "𠮷", "é", "́", "ab\r\ncd"];
	for (var i = 0; i < S.length; i++) {
		var s = S[i];
		v("GetStrWidth(" + esc(s) + ",0)", function () { return Editor.GetStrWidth(s, 0); });
		v("GetStrWidth(" + esc(s) + ",3)", function () { return Editor.GetStrWidth(s, 3); });
		v("GetStrLayoutLength(" + esc(s) + ",0)", function () { return Editor.GetStrLayoutLength(s, 0); });
		v("GetStrLayoutLength(" + esc(s) + ",3)", function () { return Editor.GetStrLayoutLength(s, 3); });
	}
});

section("拡張子", function () {
	var E = ["txt", "TXT", ".txt", "cpp", "c", "h", "html", "", "*", "log"];
	for (var i = 0; i < E.length; i++) {
		var e = E[i];
		v("IsCurTypeExt(" + e + ")", function () { return Editor.IsCurTypeExt(e); });
	}
	var P = [["txt", "log"], ["cpp", "h"], ["cpp", "c"], ["html", "htm"], ["txt", "txt"], ["txt", "TXT"], ["", ""], ["xyz", "abc"], ["js", "java"], ["pl", "pm"]];
	for (var j = 0; j < P.length; j++) {
		var a = P[j][0], b = P[j][1];
		v("IsSameTypeExt(" + a + "," + b + ")", function () { return Editor.IsSameTypeExt(a, b); });
	}
});

section("版の比較", function () {
	var C = [["2.4.3", "2.4.10"], ["2.4.10", "2.4.3"], ["1.0", "1.0.0"], ["1.0.0.0", "1"], ["a", "b"], ["2.4.3.7173", "2.4.3"],
		["2.4.3alpha", "2.4.3"], ["2.4.3", "2.4.3beta"], ["2.4.3rc", "2.4.3pl"], ["", ""], ["1.2", "1,2"], ["1.10", "1.9"]];
	for (var i = 0; i < C.length; i++) {
		var a = C[i][0], b = C[i][1];
		v("CompareVersion(" + a + "," + b + ")", function () { return Editor.CompareVersion(a, b); });
	}
	v("Sleep(1)", function () { return Editor.Sleep(1); });
	v("Sleep(0)", function () { return Editor.Sleep(0); });
});

section("ExpandParameter", function () {
	Editor.MoveCursor(2, 3, 0);
	var P = ["$F", "$f", "$g", "$/", "$N", "$n", "$E", "$e", "$C", "$x", "$y", "$d", "$t", "$p", "$P", "$D", "$T", "$V", "$h", "$S",
		"$I", "$A", "$b", "$Z", "$R", "$w", "$U", "$X", "$Y", "$Q", "$q", "$u", "$j", "$J", "$K", "$k", "$c", "$m", "$a", "$B", "$z",
		"$$", "$", "$1", "abc", "", "${R?RO$:RW$}", "${w?GREP$:NORMAL$}", "${M?REC$:NOREC$}", "${U?MOD$:CLEAN$}", "${N?NAMED$:NONAME$}",
		"${I?A$:B$}", "${x?A$:B$}", "${R?A$}", "${R?$}", "${", "${R", "$C$C", "日本$x語"];
	for (var i = 0; i < P.length; i++) {
		var p = P[i];
		v("ExpandParameter(" + p + ")", function () { return Editor.ExpandParameter(p).replace(/[0-9]{4}\/[0-9]{2}\/[0-9]{2}|[0-9]{2}:[0-9]{2}:[0-9]{2}/g, function (m) { return m.replace(/[0-9]/g, "9"); }); });
	}
	Editor.MoveCursor(1, 1, 0); Editor.MoveCursor(1, 4, 1);
	v("ExpandParameter($C).sel", function () { return Editor.ExpandParameter("$C"); });
	Editor.CancelMode();
	Editor.MoveCursor(2, 2, 0);
	v("ExpandParameter($C).word", function () { return Editor.ExpandParameter("$C"); });
});

section("クリップボード", function () {
	v("SetClipboard(0)", function () { return Editor.SetClipboard(0, "plain\r\ntext"); });
	v("GetClipboard(0)", function () { return Editor.GetClipboard(0); });
	v("IsIncludeClipboardFormat(MSDEVColumnSelect).0", function () { return Editor.IsIncludeClipboardFormat("MSDEVColumnSelect"); });
	v("IsIncludeClipboardFormat(MSDEVLineSelect).0", function () { return Editor.IsIncludeClipboardFormat("MSDEVLineSelect"); });
	v("SetClipboard(1)", function () { return Editor.SetClipboard(1, "box\r\ntext"); });
	v("IsIncludeClipboardFormat(MSDEVColumnSelect).1", function () { return Editor.IsIncludeClipboardFormat("MSDEVColumnSelect"); });
	v("SetClipboard(2)", function () { return Editor.SetClipboard(2, "line\r\n"); });
	v("IsIncludeClipboardFormat(MSDEVLineSelect).2", function () { return Editor.IsIncludeClipboardFormat("MSDEVLineSelect"); });
	v("SetClipboard(3)", function () { return Editor.SetClipboard(3, "three"); });
	v("GetClipboard(1)", function () { return Editor.GetClipboard(1); });
	v("SetClipboard(-1)", function () { return Editor.SetClipboard(-1, "minus"); });
	v("GetClipboard(-1)", function () { return Editor.GetClipboard(-1); });
	var F = ["CF_UNICODETEXT", "CF_TEXT", "CF_OEMTEXT", "CF_HDROP", "HTML Format", "SAKURAClip", "SAKURAClipW", "Unknown Format", "", "13", "1"];
	for (var i = 0; i < F.length; i++) {
		var f = F[i];
		v("IsIncludeClipboardFormat(" + f + ")", function () { return Editor.IsIncludeClipboardFormat(f); });
	}
	Editor.ClipboardEmpty();
	v("GetClipboard.empty", function () { return Editor.GetClipboard(0); });
	v("IsIncludeClipboardFormat(CF_UNICODETEXT).empty", function () { return Editor.IsIncludeClipboardFormat("CF_UNICODETEXT"); });
});

section("クッキー", function () {
	v("SetCookie(window,a,1)", function () { return Editor.SetCookie("window", "a", "1"); });
	v("SetCookie(document,b,2)", function () { return Editor.SetCookie("document", "b", "2"); });
	v("SetCookie(window,a,3)", function () { return Editor.SetCookie("window", "a", "3"); });
	v("SetCookie(bad,a,1)", function () { return Editor.SetCookie("bad", "a", "1"); });
	v("SetCookie(window,,1)", function () { return Editor.SetCookie("window", "", "1"); });
	v("SetCookie(window,日本,値)", function () { return Editor.SetCookie("window", "日本", "値"); });
	v("SetCookie(window,a b,1)", function () { return Editor.SetCookie("window", "a b", "1"); });
	v("GetCookie(window,a)", function () { return Editor.GetCookie("window", "a"); });
	v("GetCookie(document,b)", function () { return Editor.GetCookie("document", "b"); });
	v("GetCookie(window,none)", function () { return Editor.GetCookie("window", "none"); });
	v("GetCookie(bad,a)", function () { return Editor.GetCookie("bad", "a"); });
	v("GetCookieDefault(window,none,def)", function () { return Editor.GetCookieDefault("window", "none", "def"); });
	v("GetCookieDefault(window,a,def)", function () { return Editor.GetCookieDefault("window", "a", "def"); });
	v("GetCookieNames(window)", function () { return Editor.GetCookieNames("window"); });
	v("GetCookieNames(document)", function () { return Editor.GetCookieNames("document"); });
	v("GetCookieNames(bad)", function () { return Editor.GetCookieNames("bad"); });
	v("DeleteCookie(window,a)", function () { return Editor.DeleteCookie("window", "a"); });
	v("DeleteCookie(window,a).again", function () { return Editor.DeleteCookie("window", "a"); });
	v("DeleteCookie(bad,a)", function () { return Editor.DeleteCookie("bad", "a"); });
	v("GetCookieNames(window).after", function () { return Editor.GetCookieNames("window"); });
});

section("行の属性", function () {
	Editor.MoveCursor(2, 1, 0);
	Editor.BookmarkSet();
	Editor.MoveCursor(4, 1, 0);
	Editor.InsText("X");
	for (var n = 0; n <= 6; n++) {
		var line = n;
		for (var k = 0; k <= 3; k++) {
			var kind = k;
			v("GetLineAttribute(" + line + "," + kind + ")", function () { return Editor.GetLineAttribute(line, kind); });
		}
	}
});

section("メッセージ", function () {
	v("InputBox", function () { return Editor.InputBox("message", "default", 3); });
	v("InputBox(0)", function () { return Editor.InputBox("message", "default", 0); });
	v("ErrorMsg", function () { return Editor.ErrorMsg("e"); });
	v("WarnMsg", function () { return Editor.WarnMsg("w"); });
	v("InfoMsg", function () { return Editor.InfoMsg("i"); });
	v("OkCancelBox", function () { return Editor.OkCancelBox("o"); });
	v("YesNoBox", function () { return Editor.YesNoBox("y"); });
	v("MessageBox(0x40)", function () { return Editor.MessageBox("m", 0x40); });
	v("StatusMsg", function () { return Editor.StatusMsg("status", 0); });
	v("MsgBeep", function () { return Editor.MsgBeep(-1); });
	v("CreateMenu.notexist", function () { return typeof Editor.CreateMenu; });
});

section("命令の戻り値", function () {
	v("Up()", function () { return Editor.Up(); });
	v("InsText()", function () { return Editor.InsText(""); });
	v("Undo()", function () { return Editor.Undo(); });
	v("ReDraw()", function () { return Editor.ReDraw(); });
	v("MoveCursor.noargs", function () { return Editor.MoveCursor(); });
	v("Jump.noargs", function () { return Editor.Jump(); });
	v("InsText.number", function () { Editor.MoveCursor(5, 1, 0); Editor.InsText(123); return Editor.GetLineStr(5); });
	v("Char.string", function () { Editor.MoveCursor(5, 1, 0); Editor.Char("66"); return Editor.GetLineStr(5); });
	v("GetLineStr.string", function () { return Editor.GetLineStr("2"); });
	v("NotAFunction", function () { return Editor.NotAFunction(); });
});

Editor.SelectAll();
Editor.Delete();
Editor.InsText(R.join("\r\n"));
