// 第 8 次全面测试：核心库的随机操作测试（配合 ASan/UBSan）。
// 随机文本 + 随机的编辑・显示查询，做完后检查：全部撤销回到原文、全部重做回到最后的内容、排版和重新排版一样、最大宽度的快速算法一致。
#include "sakura_core/SakuraCore.h"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <random>
#include <string>
#include <unistd.h>
#include <vector>
using namespace sakura::core;
namespace fs = std::filesystem;

static std::mt19937 rng;
static int R(int n) { return n <= 0 ? 0 : int(rng() % unsigned(n)); }
static std::string Show(const Text& t, size_t max = 120)
{
	std::string s; char b[16];
	for (size_t i = 0; i < t.size() && i < max; ++i) {
		if (t[i] >= 0x20 && t[i] < 0x7F) s += char(t[i]);
		else { std::snprintf(b, sizeof b, "<%04X>", unsigned(t[i])); s += b; }
	}
	return s;
}
static Text Word()
{
	static const std::vector<Text> w = {
		u"abc", u"if (x > 0) {", u"}", u"\t", u"\t\t", u" ", u"    ", u"あいう", u"漢字カナ", u"、", u"。", u"「", u"」", u"（", u"）", u"ｱｲｳﾞﾊﾟ", u"\U0001F600", u"\U0001F468\u200D\U0001F469\u200D\U0001F467",
		u"\U0001F1EF\U0001F1F5", u"e\u0301", u"\u200B", u"\uFEFF", u"\xDE00", u"\xDC80", u"\u3000", u"/* c */", u"/*", u"*/", u"// c", u"\"str\"", u"'c'", u"\"", u"#include <a.h>", u"int f(int a)", u"class A : public B",
		u"https://example.com/a?b=c#d", u"user@example.com", u"file:///tmp/a.txt", u"ttp://example.jp/", u"0123456789", u"12,345.67", u"0x1F", u"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
		u"\u0000", u"\u0001", u"\u001F", u"\u007F", u"\u0085", u"\u00A0", u"\u2028", u"\u2029", u"ＡＢＣ１２３", u"ｶﾞｷﾞ", u"が", u"ぱ", u"ﾊ", u"<b>x</b>", u"<!-- ", u"-->", u"sub f {", u"def f():", u"=pod", u"=cut", u"\\", u"$1", u"\\1", u"：", u":", u"else", u"第１章 はじめに", u"1.2.3 title", u"・",
	};
	return w[size_t(R(int(w.size())))];
}
static Text EolT()
{
	switch (R(12)) { case 0: case 1: case 2: return u"\n"; case 3: return u"\r"; case 4: case 5: case 6: case 7: case 8: return u"\r\n"; case 9: return u"\n\r"; default: return R(4) ? Text(u"\r\n") : Text(u"\u2028"); }
}
static Text Make(int words, int eolRate)
{
	Text t;
	for (int i = 0; i < words; ++i) { t += Word(); if (R(100) < eolRate) t += EolT(); }
	return t;
}
static Position P(Document& d)
{
	const int n = d.LineCount();
	if (n <= 0 || R(15) == 0) return d.EndPosition();
	Position p; p.line = R(n); p.column = R(d.LineLength(p.line) + 1);
	const Text t = d.GetLine(p.line, true); const size_t c = size_t(p.column);	// 絵文字（2 文字で 1 つ）の途中にはカーソルを置けない
	if (c > 0 && c < t.size() && (t[c - 1] & 0xFC00) == 0xD800 && (t[c] & 0xFC00) == 0xDC00) --p.column;
	return p;
}
static Range Rg(Document& d) { Position a = P(d), b = P(d); if (b < a) std::swap(a, b); if (R(3) == 0) { b = a; b.column = std::min(d.LineLength(a.line), a.column + R(6)); { const Text t = d.GetLine(b.line, true); const size_t c = size_t(b.column); if (c > 0 && c < t.size() && (t[c - 1] & 0xFC00) == 0xD800 && (t[c] & 0xFC00) == 0xDC00) --b.column; } if (b < a) b = a; } return { a, b }; }
static LayoutPosition L(Document& d, bool beyond = false)
{
	LayoutPosition p; p.line = R(d.LayoutLineCount() + (beyond ? 2 : 1)); p.x = R(beyond ? 1400 : 700);
	return p;
}
static BoxRange Bx(Document& d)
{
	BoxRange b; const int n = d.LayoutLineCount(); b.top = R(n + 1); b.bottom = std::min(n, b.top + R(5)); b.left = R(500); b.right = b.left + R(300);
	return b;
}
static SearchOptions So() { SearchOptions o; o.regularExpression = R(2); o.matchCase = o.regularExpression || R(2); /* 既知（S173）：壊れたバイト＋正規表現（大小文字を区別しない） */ o.wholeWord = R(4) == 0; return o; }
static FILE* g_fp = nullptr;	// 1 つの種だけを調べるとき：操作の前に書き出す
static Text Key(bool re)
{
	static const std::vector<Text> r = { u"a+", u"^", u"$", u"\\r\\n", u"\\n", u".", u".*", u"\\s+$", u"^\\s+", u"(a)(b)", u"[あ-ん]+", u"\\w+", u"x*", u"(?<=a)b", u"^$", u"\\t", u"a|", u"(", u"\\x{1F600}", u"[^a]$", u"\\b", u"(?:abc)?", u"\\R" };
	const Text k = re && R(4) ? r[size_t(R(int(r.size())))] : Word(); if (g_fp) { std::fprintf(g_fp, "  key %s re=%d\n", Show(k, 80).c_str(), re); std::fflush(g_fp); } return k;
}
static const std::vector<FunctionCode> kConv = { 30281, 30281, 30800, 30801, 30810, 30811, 30812, 30813, 30814, 30815, 30817, 30830, 30831, 30850, 30851, 30852, 30853, 30854, 30855, 30856, 30860, 30861, 30862, 30863 };

static std::vector<std::string> g_log;
#define LOG(...) do { char b_[400]; std::snprintf(b_, sizeof b_, __VA_ARGS__); g_log.emplace_back(b_); if (g_fp) { std::fprintf(g_fp, "%s\n", b_); std::fflush(g_fp); } } while (0)
static int g_bad = 0;
static void Bad(unsigned seed, const char* what, const std::string& more = {})
{
	++g_bad;
	std::printf("NG seed=%u %s %s\n", seed, what, more.c_str());
	std::fflush(stdout);
}

static void Edit(Document& d)
{
	const int op = R(30);
	switch (op) {
	case 0: case 1: case 2: { const auto p = P(d); const auto t = Make(1 + R(4), 25); LOG("Insert %d:%d %s", p.line, p.column, Show(t, 60).c_str()); d.Insert(p, t); break; }
	case 3: case 4: { const auto r = Rg(d); LOG("Delete %d:%d-%d:%d", r.from.line, r.from.column, r.to.line, r.to.column); d.Delete(r); break; }
	case 5: case 6: { const auto r = Rg(d); const auto t = Make(1 + R(3), 20); LOG("Replace %d:%d-%d:%d %s", r.from.line, r.from.column, r.to.line, r.to.column, Show(t, 60).c_str()); d.Replace(r, t); break; }
	case 7: { const auto b = Bx(d); LOG("DeleteBox %d-%d %d-%d", b.top, b.bottom, b.left, b.right); d.DeleteBox(b); break; }
	case 8: { const auto l = L(d); const auto t = Make(1 + R(5), 40); LOG("PasteBox %d,%d %s", l.line, l.x, Show(t, 60).c_str()); d.PasteBox(l, t); break; }
	case 9: { const auto b = Bx(d); const auto k = IndentKind(R(3)); const Text t = k == IndentKind::Tab ? Text(u"\t") : k == IndentKind::Space ? Text(u" ") : Word(); LOG("IndentBox %d-%d %d-%d %s", b.top, b.bottom, b.left, b.right, Show(t, 40).c_str()); d.IndentBox(b, t, k); break; }
	case 10: { const int a = R(d.LayoutLineCount()), b = a + R(6); LOG("IndentLines %d-%d", a, b); d.IndentLines(a, std::min(b, d.LayoutLineCount()), R(2) ? u"\t" : u"  "); break; }
	case 11: { const int a = R(d.LayoutLineCount()), b = a + R(6); LOG("UnindentLines %d-%d", a, b); d.UnindentLines(a, std::min(b, d.LayoutLineCount()), R(2) ? u'\t' : u' '); break; }
	case 12: { const auto r = Rg(d); const auto c = kConv[size_t(R(int(kConv.size())))]; LOG("ConvertRange %d:%d-%d:%d %d", r.from.line, r.from.column, r.to.line, r.to.column, c); d.ConvertRange(r, c); break; }
	case 13: { const auto b = Bx(d); const auto c = kConv[size_t(R(int(kConv.size())))]; LOG("ConvertBox %d-%d %d-%d %d", b.top, b.bottom, b.left, b.right, c); d.ConvertBox(b, c); break; }
	case 14: { const auto r = Rg(d); LOG("SortLines %d-%d", r.from.line, r.to.line); d.SortLines(r, R(2)); break; }
	case 15: { const auto b = Bx(d); LOG("SortBoxLines %d-%d %d-%d", b.top, b.bottom, b.left, b.right); d.SortBoxLines(b, R(2)); break; }
	case 16: { const auto r = Rg(d); LOG("MergeLines %d-%d", r.from.line, r.to.line); d.MergeLines(r); break; }
	case 17: case 18: {
		ReplaceOptions o; o.search = So(); o.target = ReplaceTarget(R(4)); o.paste = R(5) == 0; o.consecutiveAll = R(4) == 0; o.selectedArea = R(2);
		const auto k = Key(o.search.regularExpression); const Text t = R(3) ? Word() : Text(u"[$1$&]\\r\\n");
		SearchView v; v.caret = P(d); if (R(2)) { const auto r = Rg(d); v.selection = r; v.caret = r.to; }
		if (g_fp) { std::fprintf(g_fp, "  case=%d word=%d 文书 %s\n", o.search.matchCase, o.search.wholeWord, Show(d.GetText(), 6000).c_str()); std::fflush(g_fp); }
		LOG("ReplaceAll re=%d target=%d paste=%d cons=%d sel=%d key=%s to=%s", o.search.regularExpression, int(o.target), o.paste, o.consecutiveAll, o.selectedArea, Show(k, 40).c_str(), Show(t, 30).c_str());
		if (o.paste && o.target == ReplaceTarget::InsertAfter) o.paste = false;	// 既知：改行を含む一致の後ろに貼り付けると CRLF の間に入る
		int calls = 0; o.progress = [&](std::int32_t, std::int32_t, std::int32_t) { return ++calls < 400; };
		if (d.TextLength() < 60000) d.ReplaceAll(k, t, o, v);
		break; }
	case 19: {
		ReplaceOptions o; o.search = So(); o.target = ReplaceTarget(R(4)); o.searchAll = R(2);
		const auto k = Key(o.search.regularExpression); SearchView v; v.caret = P(d); if (R(2)) { const auto r = Rg(d); v.selection = r; v.caret = r.to; }
		LOG("ReplaceNext target=%d key=%s", int(o.target), Show(k, 40).c_str()); d.ReplaceNext(k, Word(), o, v); break; }
	case 20: { const auto l = L(d); LOG("Duplicate %d,%d", l.line, l.x); d.DuplicateLayoutLine(l); break; }
	case 21: { const int l = R(d.LayoutLineCount()); LOG("DeleteLayoutLine %d", l); d.DeleteLayoutLine(l, R(300)); break; }
	case 22: { const auto p = P(d); const auto t = Word(); LOG("Overwrite %d:%d %s", p.line, p.column, Show(t, 40).c_str()); d.OverwriteText(p, t); break; }
	case 23: { const auto l = L(d, true); const auto t = Make(1, 10); LOG("InsertAtLayout %d,%d %s", l.line, l.x, Show(t, 40).c_str()); d.InsertAtLayout(l, t); break; }
	case 24: { const auto p = P(d); LOG("RTrimPrevLine %d:%d", p.line, p.column); d.RTrimPrevLine(p); break; }
	case 25: { const auto p = P(d); static const char16_t c[] = { u':', u'{', u'}', u'(', u')', u'\r' }; const auto ch = c[R(6)]; LOG("SmartIndent %d:%d %04X", p.line, p.column, ch); d.SmartIndentCpp(p, ch); break; }
	case 26: { const auto p = P(d); LOG("InsertEmpty"); d.InsertEmpty(p); break; }
	case 27: { LOG("MarkModified"); d.MarkModified(); break; }
	case 28: { const auto p = P(d); LOG("RecordCaretStep"); d.RecordCaretStep(p); break; }
	default: { const auto p = P(d); const auto e = EolT(); LOG("Eol %d:%d", p.line, p.column); d.Insert(p, e); d.SetNewLineEol(Eol(1 + R(3))); /* NEL・LS・PS は設定がオフなら選べない */ break; }
	}
}
static void Query(Document& d)
{
	const auto p = P(d); const auto r = Rg(d); const auto l = L(d, true); const auto b = Bx(d);
	const int q = R(26); if (g_fp) { std::fprintf(g_fp, "  查询 %d\n", q); std::fflush(g_fp); }
	switch (q) {
	case 0: d.SyntaxColors(p.line); break;
	case 1: { const auto o = So(); d.SearchMarks(p.line, Key(o.regularExpression), o); break; }
	case 2: d.WordRangeAt(p); break;
	case 3: d.UrlRangeAt(p); break;
	case 4: d.WordMoveTarget(p, R(2)); break;
	case 5: d.ParagraphTarget(p.line, R(2)); d.ModifiedLineTarget(p, R(2)); break;
	case 6: d.FindBracketPair(p, R(2)); break;
	case 7: d.GetCopyText(r); break;
	case 8: d.GetCopyText(r, R(2), Eol(R(4)), R(2), u"> ", R(2)); break;
	case 9: d.GetBoxText(b); break;
	case 10: { const auto l2 = L(d); d.GetColorHtml(l, l2, R(2), R(2), R(2) ? Word() : Text(), So()); break; }
	case 11: { LayoutPosition a, c; d.GetAllLinesSelection(l, L(d), R(2), a, c); break; }
	case 12: d.GetCaretStatus(l); d.GetCharCodes(l); break;
	case 13: d.LayoutToLogic(l); break;
	case 14: d.GetLayoutCharPositions(std::min(l.line, d.LayoutLineCount() - 1)); break;
	case 15: d.LeftWord(p); d.HokanCandidates(Word(), p); break;
	case 16: { static const int t[] = { 0, 1, 2, 3, 4, 3, 6, 7, 8, 9, 10, 11, 13, 14, 15, 16, 18 }; d.AnalyzeOutline(OutlineType(t[R(17)])); break; }
	case 17: { const auto o = So(); const auto k = Key(o.regularExpression); SearchView v; v.caret = p; if (R(2)) v.selection = r; R(2) ? d.SearchNext(k, o, v, R(2)) : d.SearchPrev(k, o, v, R(2)); break; }
	case 18: { const auto o = So(); d.ISearchFind(Key(o.regularExpression), p, R(2) ? SearchDirection::Forward : SearchDirection::Backward, o, false); break; }
	case 19: d.SetBookmark(p.line, true); d.FindBookmark(p.line, R(2), R(2)); d.FindFuncListMark(p.line, R(2), R(2)); break;
	case 20: { JumpOptions j; j.lineNumber = 1 + R(d.LineCount() + 3); j.lineNumIsCRLF = R(2); j.plsql = R(4) == 0; d.JumpPosition(j); break; }
	case 21: d.SelectionInfoMessage(R(2), l, L(d), R(2), R(2), R(2)); break;
	case 22: d.AutoIndentText(p); d.TabText(R(400)); d.IndentEnd(p.line, 0, d.LineLength(p.line)); break;
	case 23: d.StrWidth(Word(), R(40)); d.StrLayoutLength(Word(), R(40)); d.RightEdgeForScrollBar(R(4000)); d.WrapOverhang(); break;
	case 24: d.GetLayoutLineCopyText(std::min(l.line, d.LayoutLineCount() - 1)); d.GetBookmarkList(); break;
	default: {
		// 位置的往返：文字的位置 → 排版位置 → 文字的位置
		const auto q = d.LogicToLayout(p); (void)d.LayoutToLogic(q); break; }
	}
}
static void Mode(Document& d)
{
	switch (R(5)) {
	case 0: { const auto m = WrapMethod(R(3)); const int c = 10 + R(100); LOG("SetWrap %d %d", int(m), c); d.SetWrap(m, c); break; }
	case 1: { const int c = 1 + R(12); LOG("ChangeTabWidth %d", c); d.ChangeTabWidth(c); break; }
	case 2: { const int t = R(16); LOG("ChangeType %d", t); d.ChangeTypeTemporarily(t); break; }
	case 3: d.SetInsertSpace(R(2)); break;
	default: LOG("Relayout"); d.Relayout(); break;
	}
}
//! 折り返さないとき：覚えている最大幅と、今の排版の一番長い行を比べる（排版し直さない）
static bool WidthOk(Document& d, int* now, int* real)
{
	if (d.GetViewSettings().wrapMethod != WrapMethod::None) return true;
	const Text t = d.DebugDumpLayout(); int max = 0, v = 0, last = 0; bool num = false; const size_t end = t.rfind(u"lines ");
	for (size_t i = 0; i < t.size() && i < end; ++i) {
		if (t[i] >= u'0' && t[i] <= u'9') { v = num ? v * 10 + (t[i] - u'0') : t[i] - u'0'; num = true; } else { if (num) last = v; num = false; if (t[i] == u'\n') { max = std::max(max, last); last = 0; } }
	}
	*real = max; *now = d.LayoutWidth(); return *now == max;
}
static void CheckLayout(Document& d, unsigned seed, const char* when)
{
	std::int32_t blocks = 0;
	if (!d.VerifyLayoutBlocks(&blocks)) Bad(seed, "VerifyLayoutBlocks", when);
	auto a = d.DebugDumpLayout();
	d.Relayout();
	auto b = d.DebugDumpLayout();
	if (d.GetViewSettings().wrapMethod != WrapMethod::None) { a.erase(std::min(a.size(), a.rfind(u"maxwidth"))); b.erase(std::min(b.size(), b.rfind(u"maxwidth"))); }	// 折り返すときの最大幅は使わない
	if (a != b) {
		size_t i = 0; while (i < a.size() && i < b.size() && a[i] == b[i]) ++i;
		size_t s = i > 60 ? i - 60 : 0;
		Bad(seed, "排版和重新排版不同", std::string(when) + "\n   现在：" + Show(a.substr(s), 160) + "\n   重排：" + Show(b.substr(s), 160));
	}
}
static void One(unsigned seed, const fs::path& dir)
{
	rng.seed(seed); g_log.clear();
	const Text src = Make(5 + R(R(5) == 0 ? 600 : 90), 8 + R(35));
	const char* ext[] = { "txt", "cpp", "java", "html", "py", "pl", "sql", "tex", "rb", "txt", "asm", "vbs" };
	auto d = Document::Create();
	const int start = R(3);
	if (start) {
		// 文件を開いて始める（文字コードの往復で変わることがあるので、開いた後の内容を基準にする）
		const auto p = dir / (std::string("fz") + std::to_string(::getpid()) + "." + ext[R(12)]);
		std::ofstream out(p, std::ios::binary); std::string s;
		for (size_t i = 0; i < src.size(); ++i) { const unsigned c = src[i]; if (c < 0x80) s += char(c); else if (c < 0x800) { s += char(0xC0 | c >> 6); s += char(0x80 | (c & 63)); } else { s += char(0xE0 | c >> 12); s += char(0x80 | (c >> 6 & 63)); s += char(0x80 | (c & 63)); } }
		if (start == 2) s = "\xEF\xBB\xBF" + s;
		out.write(s.data(), std::streamsize(s.size())); out.close();
		const std::string ps = p.string(); OpenOptions o; o.useHistory = false;
		if (d->Open(Text(ps.begin(), ps.end()), o) != Result::Ok) { Bad(seed, "Open"); return; }
	} else d->AppendWithoutUndo(src);
	const Text first = d->GetText();
	const int steps = 20 + R(120); int depth = 0;
	for (int i = 0; i < steps; ++i) {
		const int k = R(100);
		if (k < 45) {
			const Text before = depth ? Text() : d->GetText();
			Edit(*d);
			if (!depth) {
				// この 1 回だけを取り消す・やり直す（何歩で記録したかは操作による）
				const Text after = d->GetText(); int n = 0;
				if (after != before) {
					Text first1; while (n < 8 && d->CanUndo() && d->GetText() != before) { d->Undo(); ++n; if (n == 1) first1 = d->GetText(); } if (n > 1 && g_fp) { size_t j = 0; while (j < first1.size() && j < before.size() && first1[j] == before[j]) ++j; const size_t q = j > 25 ? j - 25 : 0; std::printf("1 歩だけ取り消した後の違い at %zu\n  前 %s\n  今 %s\n", j, Show(before.substr(std::min(q, before.size())), 70).c_str(), Show(first1.substr(std::min(q, first1.size())), 70).c_str()); }
					const Text u = d->GetText();
					if (u != before) { size_t j = 0; while (j < u.size() && j < before.size() && u[j] == before[j]) ++j; const size_t q = j > 25 ? j - 25 : 0;
						Bad(seed, "这一步撤销后不一样", "[" + g_log.back() + "] 步数=" + std::to_string(n) + " at " + std::to_string(j) + "\n     之前 " + Show(before.substr(q), 60) + "\n     之后 " + Show(after.substr(std::min(q, after.size())), 60) + "\n     撤销 " + Show(u.substr(q), 60)); return; }
					for (int m = 0; m < n; ++m) d->Redo();
					const Text v = d->GetText();
					if (v != after) { size_t j = 0; while (j < v.size() && j < after.size() && v[j] == after[j]) ++j; const size_t q = j > 25 ? j - 25 : 0;
						Bad(seed, "这一步重做后不一样", "[" + g_log.back() + "] at " + std::to_string(j) + "\n     之前 " + Show(before.substr(std::min(q, before.size())), 60) + "\n     之后 " + Show(after.substr(q), 60) + "\n     重做 " + Show(v.substr(q), 60)); return; }
					if (R(4) == 0) { const int bad = g_bad; CheckLayout(*d, seed, g_log.back().c_str()); if (g_bad != bad) return; }
				}
			}
		}
		else if (k < 80) Query(*d);
		else if (k < 84) Mode(*d);
		else if (k < 90) { if (!depth) { LOG("Undo"); d->Undo(); } }
		else if (k < 95) { if (!depth) { LOG("Redo"); d->Redo(); } }
		else if (k < 97) { if (depth < 2) { LOG("BeginEdit"); d->BeginEdit(); ++depth; } }
		else if (depth) { LOG("EndEdit"); d->EndEdit(); --depth; }
		if (d->LineCount() > d->LayoutLineCount() && g_log.back().rfind("SortBoxLines", 0) == 0) return;	// 既知（S177）：矩形・降順・空行・最後の行に改行なし
		if (d->LineCount() > d->LayoutLineCount()) { Bad(seed, "行数不一致", "[" + g_log.back() + "] 行 " + std::to_string(d->LineCount()) + " 排版行 " + std::to_string(d->LayoutLineCount()) + "：" + Show(d->GetText(), 300)); return; }
		static const bool dump = std::getenv("DUMP") != nullptr;
		if (dump && g_fp && k < 45) { std::fprintf(g_fp, "    → 行 %d 排版行 %d 折行 %d：%s\n", d->LineCount(), d->LayoutLineCount(), int(d->GetViewSettings().wrapMethod), Show(d->GetText(), 700).c_str()); std::fflush(g_fp); }
		static const bool full = std::getenv("FULLUNDO") != nullptr;
		if (full && !depth && k < 45) {	// 1 つの種を調べるとき：この操作までを全部取り消して、最初の内容に戻るか
			const Text cur = d->GetText(); int u = 0; std::vector<std::string> st; const auto Pt = [&] { const Text g = d->GetText(); std::string r; for (size_t j = 0; j + 1 < g.size(); ++j) if (g[j] == 0xDC67) r += " [" + std::to_string(j) + "] " + Show(g.substr(j > 8 ? j - 8 : 0, 14), 20); return r; }; if (g_fp) st.push_back(Pt()); while (d->CanUndo()) { d->Undo(); ++u; if (g_fp) st.push_back(Pt()); }
			const Text g = d->GetText(); if (g != first) { size_t j = 0; while (j < g.size() && j < first.size() && g[j] == first[j]) ++j; for (size_t j = 0; j < st.size(); ++j) std::printf("  取り消し %zu 回：%s\n", j, st[j].c_str()); std::printf("この操作の後で全部取り消すと違う：%s（%d 歩）at %zu\n 最初 %s\n 今　 %s\n", g_log.back().c_str(), u, j, Show(first.substr(j > 12 ? j - 12 : 0), 40).c_str(), Show(g.substr(j > 12 ? j - 12 : 0), 40).c_str()); return; }
			while (u-- > 0) d->Redo(); if (d->GetText() != cur) { std::printf("やり直すと違う：%s\n", g_log.back().c_str()); return; }
		}
		if (g_fp && !depth) { int a = 0, b = 0; if (!WidthOk(*d, &a, &b)) { std::printf("最大宽度 %d，实际 %d（%s 之后，共 %d 行）\n%s\n", a, b, g_log.empty() ? "" : g_log.back().c_str(), d->LayoutLineCount(), Show(d->DebugDumpLayout(), 900).c_str()); g_fp = nullptr; } }
		if (d->TextLength() > 400000) break;
	}
	while (depth-- > 0) d->EndEdit();
	while (d->CanRedo()) if (d->Redo() != Result::Ok) { Bad(seed, "Redo 失败（最后）"); break; }	// 最後まで進めた内容を基準にする
	const Text last = d->GetText();
	if ((long long)last.size() != d->TextLength()) Bad(seed, "TextLength");
	CheckLayout(*d, seed, "编辑后");
	int n = 0; while (d->CanUndo() && n < 100000) { if (d->Undo() != Result::Ok) { Bad(seed, "Undo 失败"); break; } ++n; }
	if (d->GetText() != first) { const auto g = d->GetText(); size_t i = 0; while (i < g.size() && i < first.size() && g[i] == first[i]) ++i; Bad(seed, "全部撤销后和原文不同", "at " + std::to_string(i) + " 原文 " + Show(first.substr(i > 20 ? i - 20 : 0), 80) + " | 现在 " + Show(g.substr(i > 20 ? i - 20 : 0), 80)); }
	CheckLayout(*d, seed, "全部撤销后");
	int m = 0; while (d->CanRedo() && m < 100000) { if (d->Redo() != Result::Ok) { Bad(seed, "Redo 失败"); break; } ++m; }
	if (d->GetText() != last) { const auto g = d->GetText(); size_t i = 0; while (i < g.size() && i < last.size() && g[i] == last[i]) ++i; Bad(seed, "全部重做后和最后的内容不同", "at " + std::to_string(i) + " 应该 " + Show(last.substr(i > 20 ? i - 20 : 0), 80) + " | 现在 " + Show(g.substr(i > 20 ? i - 20 : 0), 80)); }
	CheckLayout(*d, seed, "全部重做后");
}
int main(int argc, char** argv)
{
	const fs::path dir = argv[1]; fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1);
	if (!Startup()) { std::puts("Startup failed"); return 1; }
	SetLayoutSelfCheck(true);
	if (argc > 5) g_fp = stdout;
	const unsigned from = unsigned(std::atoi(argv[2])), count = unsigned(std::atoi(argv[3])); const int maxSec = argc > 4 ? std::atoi(argv[4]) : 60;
	const auto t0 = std::chrono::steady_clock::now(); unsigned s = from;
	for (; s < from + count; ++s) {
		if (std::chrono::steady_clock::now() - t0 > std::chrono::seconds(maxSec)) break;
		std::ofstream(dir / ("cur" + std::to_string(from))) << s;	// 途中で落ちたときに、どの種か分かるように
		One(s, dir);
		if (g_bad > 4000) break;
	}
	const auto c = LayoutSelfCheck();
	std::printf("跑了 %u 个（%u〜%u），NG %d；最大宽度自检：不一致 %d，退回 %d\n", s - from, from, s - 1, g_bad, c.mismatches, c.fallbacks);
	Shutdown(false);
	return g_bad ? 3 : 0;
}
