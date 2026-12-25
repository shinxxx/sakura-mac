// マウスの対照：状態の文字（Windows 版・Mac 版とも同じ。windows-mouse.ps1 と Mac 版の台本が cmd の前に付ける）
function esc(s) {
	return String(s).replace(/\\/g, "\\\\").replace(/\r/g, "\\r").replace(/\n/g, "\\n").replace(/\t/g, "\\t");
}
function docText() {
	var n = Editor.GetLineCount(0), a = [];
	for (var i = 1; i <= n; i++) a.push(Editor.GetLineStr(i));
	return a.join("");
}
var U = Editor.GetDefaultCharLength();
function column(x) { return Math.round(((x - 1) / U + 1) * 100) / 100; }
function state() {
	var t = Editor.IsTextSelected(), s = Editor.ExpandParameter("$y") + ":" + Editor.ExpandParameter("$x");
	if (t != 0) s += " sel" + t + "(" + Editor.GetSelectLineFrom() + ":" + Editor.GetSelectColmFrom() + "[" + column(Editor.GetSelectColumnFrom()) + "]-"
		+ Editor.GetSelectLineTo() + ":" + Editor.GetSelectColmTo() + "[" + column(Editor.GetSelectColumnTo()) + "])";
	return s + (Editor.IsTextSelectingLock() != 0 ? " lock" : "") + " | " + esc(docText());
}
function newDoc(type, wrap, tab, text) {
	Editor.CancelMode();
	if (!Editor.IsInsMode()) Editor.ChgmodINS();
	Editor.ChangeType(type);
	Editor.SelectAll();
	Editor.Delete();
	if (text != "") Editor.InsText(text);
	Editor.ChangeWrapColumn(wrap);
	Editor.ChangeTabWidth(tab);
	Editor.SearchClearMark();
	Editor.SetClipboard(0, "CL1\r\nCL2");
	Editor.GoFileTop();
}
function at(y, x) {
	Editor.CancelMode();
	Editor.MoveCursor(y, x, 0);
}
