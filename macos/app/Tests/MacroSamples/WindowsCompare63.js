// Copyright (C) 2026, Sakura Editor Organization
//
// SPDX-License-Identifier: Zlib
//
// 第 63 步：マクロ用アウトプットウインドウに出力（TraceOut）を Windows 版サクラエディタ（官方发布的 sakura.exe）と Mac 版で実行して
// アウトプットウィンドウの文字を比べる。マクロの文書には TraceOut の後の文書・カーソル（アウトプットに書いても変わらない）を書く。
// Mac：App 単元テスト JSMacroTests.testWindowsCompare63 が実行し、文書と、アウトプットウィンドウの文字（output= の行）を
// WindowsCompare63.txt と比べる。
// Windows：CI の macro-windows が macos/tools/macro/windows-macro.ps1 -OutputWindow で sakura.exe -M= で実行し、
// アウトプットウィンドウ（タイトル「アウトプット」）をすべて選択・コピーしてクリップボードの文字を output= の行に書く。
var R = [];

function put(name, value) {
	R.push(name + "=" + value);
}
function esc(s) {
	return s.replace(/\r\n/g, "<CRLF>").replace(/\r/g, "<CR>").replace(/\n/g, "<LF>").replace(/\t/g, "<TAB>")
		.replace(/[\x00-\x1f\x7f]/g, function (c) { return "<" + c.charCodeAt(0) + ">"; });
}
function caret() {
	return Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
}
function docText() {
	var n = Editor.GetLineCount(0);
	var a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return esc(a.join(""));
}

Editor.SelectAll();
Editor.Delete();
Editor.InsText("abc\r\ndef");
Editor.MoveCursor(2, 2, 0);

// ----- TraceOut（第 2 引数：0x01 展開する、0x02 改行を付けない） -----
Editor.TraceOut("plain");
Editor.TraceOut("no-newline", 2);
Editor.TraceOut("|after");
Editor.TraceOut("");
Editor.TraceOut("tab\there\nlf\rcr");
Editor.TraceOut("日本語・ｶﾀｶﾅ・😀");
Editor.TraceOut("expand [$x:$y] $$ <$<profile>>", 1);
Editor.TraceOut("noexpand [$x:$y] $$", 0);
Editor.TraceOut("both [$y]", 3);
Editor.TraceOut("|end");
// 展開すると 2047 文字まで（原版 Command_TRACEOUT の CNativeW の大きさ）
var long = "";
for (var i = 0; i < 2100; i++) long += String.fromCharCode(0x41 + i % 26);
Editor.TraceOut(long, 1);
// 展開しないときは長さそのまま
Editor.TraceOut(long, 0);
Editor.TraceOut("last", 2);

put("doc", docText());
put("caret", caret());
put("modified", Editor.IsTextSelected() + "," + Editor.IsPossibleUndo());

// ----- 結果を文書に書く -----
Editor.ChangeWrapColumn(1000);
Editor.SelectAll();
Editor.Delete();
for (var j = 0; j < R.length; j++) {
	Editor.InsText(R[j]);
	Editor.Char(13);
}
