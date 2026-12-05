// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 69 步（再一次全面対照）：マクロの命令・関数 1 回にかかる時間（ミリ秒）を Windows 版と Mac 版で測る。
// 値は機械で違うので比べる表では「速さ」の参考として並べる（差異表の性能の項目）。
// JScript（ES3）で書く。
var R = [];
function put(name, value) {
	R.push(name + "=" + value);
}
var DOC = [];
for (var d = 0; d < 12; d++) DOC.push("line " + d + " abc def ghi jkl");
function time(name, n, f) {
	var t0 = new Date().getTime();
	for (var i = 0; i < n; i++) f(i);
	var ms = new Date().getTime() - t0;
	put(name, "n=" + n + " total=" + ms + "ms per=" + (Math.round(ms * 100 / n) / 100) + "ms");
}
Editor.SetDrawSwitch(0);
Editor.InsText(DOC.join("\r\n"));
time("GetLineStr", 200, function (i) { Editor.GetLineStr(1 + i % 12); });
time("GetLineCount", 200, function () { Editor.GetLineCount(0); });
time("ExpandParameter($y)", 200, function () { Editor.ExpandParameter("$y"); });
time("IsTextSelected", 200, function () { Editor.IsTextSelected(); });
time("MoveCursor", 200, function (i) { Editor.MoveCursor(1 + i % 12, 3, 0); });
time("InsText+DeleteBack", 100, function () { Editor.InsText("a"); Editor.DeleteBack(); });
time("SelectAll+Delete+InsText", 20, function () { Editor.SelectAll(); Editor.Delete(); Editor.InsText(DOC.join("\r\n")); });
time("SetClipboard", 50, function () { Editor.SetClipboard(0, "x"); });
time("GetClipboard", 50, function () { Editor.GetClipboard(0); });
time("Undo+Redo", 50, function () { Editor.Undo(); Editor.Redo(); });
Editor.SetDrawSwitch(1);
time("MoveCursor(draw)", 100, function (i) { Editor.MoveCursor(1 + i % 12, 3, 0); });
time("InsText+DeleteBack(draw)", 50, function () { Editor.InsText("a"); Editor.DeleteBack(); });
Editor.SelectAll();
Editor.Delete();
Editor.InsText(R.join("\r\n"));
