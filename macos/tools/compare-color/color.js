// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// でたらめな文書の色分けの対照（第 8 次の全面重測）：タイプ（17 種）ごとの書き方の部品を並べた文書を、色付き HTML コピー（CopyColorHtml）で
// Windows 版（公式の sakura.exe v2.4.3）と Mac 版で書き出して比べる。macos/tools/compare-color/make_color.py が作る（手で直さない）。JScript（ES3）で書く。
var DOCS = [
//DOCS//
];
var R = [];
function esc(s) {
	s = String(s).replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>").replace(/　/g, "<ZSP>");
	var o = "", h;
	for (var i = 0; i < s.length; i++) {
		var c = s.charCodeAt(i);
		if (c < 0x20 || c == 0x7F || (c >= 0x80 && c < 0xA0) || (c >= 0xD800 && c < 0xE000) || c == 0xFFFD) { h = c.toString(16).toUpperCase(); while (h.length < 4) h = "0" + h; o += "<U+" + h + ">"; }
		else o += s.charAt(i);
	}
	return o;
}
Editor.SetDrawSwitch(0);
var shown = -1;	// 最後に描いたタイプ
for (var i = 0; i < DOCS.length; i++) {
	var line = "d" + i + ".t" + DOCS[i][0] + "=";
	try {
		Editor.CancelMode();
		if (!Editor.IsInsMode()) Editor.ChgmodINS();
		Editor.ChangeType(DOCS[i][0] + 1);
		Editor.SelectAll();
		Editor.Delete();
		if (DOCS[i][1] != "") Editor.InsText(DOCS[i][1]);
		if (shown != DOCS[i][0]) {	// 原版は正規表現キーワードを画面を描くときに用意する（CEditView::OnPaint2）。タイプを変えたら 1 回描く
			Editor.SetDrawSwitch(1);
			Editor.ReDraw();
			Editor.SetDrawSwitch(0);
			shown = DOCS[i][0];
		}
		Editor.SetClipboard(0, "EMPTY");
		Editor.SelectAll();
		Editor.CopyColorHtml();
		Editor.CancelMode();
		line += esc(Editor.GetClipboard(0));
	} catch (e) {
		line += "error " + e.message;
	}
	R.push(line);
}
Editor.CancelMode();
Editor.ChangeType(2);
Editor.ChangeWrapColumn(10240);
Editor.SelectAll();
Editor.Delete();
Editor.SetDrawSwitch(1);
Editor.InsText(R.join("\r\n"));
