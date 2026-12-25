/*! @file
	@brief 第 87 步：レイアウト位置での置換（原版 Command_REPLACE・Command_REPLACE_ALL の bFastMode でない処理）の测试

	第 86 步对照（WindowsCompare86R）找到的差异：矩形选择里的すべて置換（撤销后的光标、^ 和零宽匹配、行数变化）、
	剪贴板是矩形・行模式・空的时候的「クリップボードから貼り付ける」、普通选择的光标・选择终点、
	「置換」在矩形选择时从矩形的开头找、「前に挿入」后找不到时的光标（逻辑位置留在插入的文字后面）。
	期待值取自 Windows 原版 v2.4.3 的输出（macos/tools/compare86/windows-reference/）。
	字符宽度是测试用的（半角 8 点），TAB 幅 4；选择的位置写成「行:半角的桁」（从 1 开始，原版的输出换算过来）。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"
#include "sakura_core/SakuraCore.h"

#include "env/CDocTypeManager.h"
#include "env/DLLSHAREDATA.h"
#include "types/CType.h"

#include <cstdio>
#include <string>

using namespace sakura::core;

namespace {

constexpr std::int32_t kFontSize = 16;
constexpr std::int32_t kHan = 8;	//!< 半角一字的宽度

//! 对照用的文档（WindowsCompare86R.js 的 BASE）
const Text kBase = u"abc abc ABC\r\n\tabc あいう abc\r\n\r\nxabcx abc\r\nｱｲｳ abc ＡＢＣ abcabc\r\naaaa abc\r\nlast abc";

std::string Utf8(const Text& t)
{
	std::string s;
	for (std::size_t i = 0; i < t.size(); ++i) {
		std::uint32_t c = t[i];
		if (0xD800 <= c && c < 0xDC00 && i + 1 < t.size()) {
			c = 0x10000 + ((c - 0xD800) << 10) + (t[++i] - 0xDC00);
		}
		if (c < 0x80) {
			s += static_cast<char>(c);
		} else if (c < 0x800) {
			s += static_cast<char>(0xC0 | (c >> 6));
			s += static_cast<char>(0x80 | (c & 0x3F));
		} else if (c < 0x10000) {
			s += static_cast<char>(0xE0 | (c >> 12));
			s += static_cast<char>(0x80 | ((c >> 6) & 0x3F));
			s += static_cast<char>(0x80 | (c & 0x3F));
		} else {
			s += static_cast<char>(0xF0 | (c >> 18));
			s += static_cast<char>(0x80 | ((c >> 12) & 0x3F));
			s += static_cast<char>(0x80 | ((c >> 6) & 0x3F));
			s += static_cast<char>(0x80 | (c & 0x3F));
		}
	}
	return s;
}

//! マクロの esc（WindowsCompare86R.js）
std::string Esc(const Text& t)
{
	std::string s;
	for (std::size_t i = 0; i < t.size(); ++i) {
		const char16_t c = t[i];
		if (c == u'\r' && i + 1 < t.size() && t[i + 1] == u'\n') {
			s += "<CRLF>";
			++i;
		} else if (c == u'\r') {
			s += "<CR>";
		} else if (c == u'\n') {
			s += "<LF>";
		} else if (c == u'\t') {
			s += "<TAB>";
		} else {
			s += Utf8(Text(1, c));
		}
	}
	return s;
}

//! レイアウト位置を「行:半角の桁」に（半角の途中は「桁+点」）
std::string Lay(const LayoutPosition& p)
{
	std::string s = std::to_string(p.line + 1) + ":" + std::to_string(p.x / kHan + 1);
	if (p.x % kHan) s += "+" + std::to_string(p.x % kHan);
	return s;
}

class MacReplaceStep87Test : public ::testing::Test {
protected:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		SetLayoutFont(u"TestMono", kFontSize);
		ASSERT_TRUE(CDocTypeManager().GetTypeConfig(CTypeConfig(0), m_type));
		m_type.m_nTextWrapMethod = WRAP_NO_TEXT_WRAP;
		m_type.m_nTabSpace = CKetaXInt(4);
		m_type.m_nColumnSpace = 0;
		m_type.m_nIndentLayout = 0;
		ASSERT_TRUE(CDocTypeManager().SetTypeConfig(CTypeConfig(0), m_type));
		m_doc = Document::Create();
		ASSERT_NE(nullptr, m_doc);
		m_base = Document::Create();	// 選択の位置を求める文書（いつも kBase）
		ASSERT_EQ(Result::Ok, m_base->Replace(Range{ Position{}, m_base->EndPosition() }, kBase));
	}
	void TearDown() override
	{
		m_doc.reset();
		m_base.reset();
		Shutdown(false);
	}
	void SetText(const Text& text)
	{
		m_doc = Document::Create();	// 取り消しは文書を作ったところまで（setText の挿入を取り消すと空の文書。原版の対照と同じ）
		ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ Position{}, m_doc->EndPosition() }, text));
	}
	LayoutPosition L(std::int32_t line, std::int32_t col) const { return LayoutPosition{ line - 1, (col - 1) * kHan }; }
	LayoutPosition LogicL(std::int32_t line, std::int32_t col) const { return m_base->LogicToLayout(Position{ line - 1, col - 1 }); }
	//! 普通の選択（WindowsCompare86R.js の sel：論理の行・桁。キャレットは終わり）
	ReplaceLayoutView Sel(std::int32_t l1, std::int32_t c1, std::int32_t l2, std::int32_t c2) const
	{
		ReplaceLayoutView v;
		const LayoutPosition a = LogicL(l1, c1), b = LogicL(l2, c2);
		const bool forward = a.line < b.line || (a.line == b.line && a.x <= b.x);
		v.selected = true;
		v.selectFrom = forward ? a : b;
		v.selectTo = forward ? b : a;
		v.caret = b;
		v.caretLogic = m_base->LayoutToLogic(b);
		return v;
	}
	//! 矩形選択（桁はレイアウトの半角の桁）
	ReplaceLayoutView Box(std::int32_t l1, std::int32_t c1, std::int32_t l2, std::int32_t c2) const
	{
		ReplaceLayoutView v;
		v.selected = true;
		v.box = true;
		v.selectFrom = L(l1, c1);
		v.selectTo = L(l2, c2);
		v.caret = v.selectTo;
		v.caretLogic = m_base->LayoutToLogic(v.caret);
		return v;
	}
	std::string State(const ReplaceLayoutView& v) const
	{
		std::string s = Esc(m_doc->GetText()) + " @" + std::to_string(v.caretLogic.line + 1) + ":" + std::to_string(v.caretLogic.column + 1);
		if (v.selected) {
			s += std::string(" sel") + (v.box ? "2" : "1") + "(" + Lay(v.selectFrom) + "-" + Lay(v.selectTo) + ")";
		} else {
			s += " nosel";
		}
		return s;
	}
	std::string UndoState()
	{
		Position caret;
		if (m_doc->Undo(&caret) != Result::Ok) return "undo-failed";
		return Esc(m_doc->GetText()) + " @" + std::to_string(caret.line + 1) + ":" + std::to_string(caret.column + 1) + " nosel";
	}
	ReplaceOptions Opt(std::uint32_t flags) const
	{
		ReplaceOptions o;
		o.search.wholeWord = (flags & 0x01) != 0;
		o.search.matchCase = (flags & 0x02) != 0;
		o.search.regularExpression = (flags & 0x04) != 0;
		o.searchAll = (flags & 0x20) != 0;
		o.paste = (flags & 0x40) != 0;
		o.selectedArea = (flags & 0x80) != 0;
		o.target = static_cast<ReplaceTarget>((flags >> 8) & 3);
		o.consecutiveAll = (flags & 0x400) != 0;
		return o;
	}
	std::string ReplaceAll(const ReplaceLayoutView& view, const Text& key, const Text& rep, std::uint32_t flags,
						   ClipboardKind clip = ClipboardKind::Normal)
	{
		SetText(kBase);
		const ReplaceLayoutResult r = m_doc->ReplaceAllLayout(key, rep, Opt(flags), view, clip);
		return State(r.view);
	}

	STypeConfig m_type{};
	std::unique_ptr<Document> m_doc;
	std::unique_ptr<Document> m_base;
};

} // namespace

// 番号 1：行単位の選択（2:1〜5:1）の後の選択の終わりは 5:1 のまま
TEST_F(MacReplaceStep87Test, LinesSelectionKeepsEndAtLineTop)
{
	EXPECT_EQ("abc abc ABC<CRLF><TAB>X あいう X<CRLF><CRLF>xXx X<CRLF>ｱｲｳ abc ＡＢＣ abcabc<CRLF>aaaa abc<CRLF>last abc @5:1 sel1(2:1-5:1)",
			  ReplaceAll(Sel(2, 1, 5, 1), u"abc", u"X", 0x80));
}

// 番号 2：選択の終わりの行が置換で複数行になったとき、キャレットは置換後の選択の終わり（行末より右：ロジック位置は改行の前）
TEST_F(MacReplaceStep87Test, CaretAtSelectionEndAfterLineSplit)
{
	EXPECT_EQ("abc 1<CRLF>2 1<CRLF>2<CRLF><TAB>abc あいう abc<CRLF><CRLF>xabcx abc<CRLF>ｱｲｳ abc ＡＢＣ abcabc<CRLF>aaaa abc<CRLF>last abc @3:3 sel1(1:5-3:2+1)",
			  ReplaceAll(Sel(1, 5, 1, 8), u"abc", u"1\r\n2", 0x80));
}

// 番号 3：矩形の中のすべて置換を取り消すと、最初に置換した位置
TEST_F(MacReplaceStep87Test, BoxUndoReturnsToFirstReplacement)
{
	EXPECT_EQ("abc X ABC<CRLF><TAB>X あいう abc<CRLF><CRLF>xXx abc<CRLF>ｱｲｳ X ＡＢＣ abcabc<CRLF>aaaa abc<CRLF>last abc @6:8 sel2(1:2-6:8)",
			  ReplaceAll(Box(1, 2, 6, 8), u"abc", u"X", 0x80));
	EXPECT_EQ(Esc(kBase) + " @1:5 nosel", UndoState());
}

// 番号 7：置換（1 つ）は矩形の始めから探す
TEST_F(MacReplaceStep87Test, ReplaceNextFromBoxStart)
{
	SetText(kBase);
	ReplaceLayoutResult r = m_doc->ReplaceNextLayout(u"abc", u"X", Opt(0), Box(1, 2, 6, 8), ClipboardKind::Normal);
	EXPECT_EQ("abc X ABC<CRLF><TAB>abc あいう abc<CRLF><CRLF>xabcx abc<CRLF>ｱｲｳ abc ＡＢＣ abcabc<CRLF>aaaa abc<CRLF>last abc @1:7 sel1(1:7-1:10)",
			  State(r.view));
}

// 番号 8：矩形のクリップボードは矩形貼り付け
TEST_F(MacReplaceStep87Test, PasteBoxClipboard)
{
	EXPECT_EQ("abc B1 ABC<CRLF><TAB>B2abc あいう abc<CRLF><CRLF>xabcx abc<CRLF>ｱｲｳ abc ＡＢＣ abcabc<CRLF>aaaa abc<CRLF>last abc @1:5 nosel",
			  ReplaceAll(Sel(1, 5, 1, 8), u"abc", u"B1\r\nB2", 0x80 | 0x40, ClipboardKind::Box));
}

// 番号 9：行モードのクリップボードは一致した行の上に挿入
TEST_F(MacReplaceStep87Test, PasteLineClipboard)
{
	EXPECT_EQ("L<CRLF>L<CRLF>abc  <CRLF><TAB>abc あいう abc<CRLF><CRLF>xabcx abc<CRLF>ｱｲｳ abc ＡＢＣ abcabc<CRLF>aaaa abc<CRLF>last abc @3:7 sel1(1:5-3:6+1)",
			  ReplaceAll(Sel(1, 5, 1, 8), u"abc", u"L\r\n", 0x80 | 0x40, ClipboardKind::Line));
}

// 番号 10：空のクリップボードは空の文字列として置換（挿入・追加は文書が変わらないが取り消しの 1 歩）
TEST_F(MacReplaceStep87Test, PasteEmptyClipboard)
{
	EXPECT_EQ("abc  ABC<CRLF><TAB>abc あいう abc<CRLF><CRLF>xabcx abc<CRLF>ｱｲｳ abc ＡＢＣ abcabc<CRLF>aaaa abc<CRLF>last abc @1:5 nosel",
			  ReplaceAll(Sel(1, 5, 1, 8), u"abc", u"", 0x80 | 0x40));
	EXPECT_EQ(Esc(kBase) + " @7:9 nosel", ReplaceAll(ReplaceLayoutView{}, u"abc", u"", 0x40 | 0x100));
	EXPECT_EQ(Esc(kBase) + " @1:1 nosel", UndoState());
}

// 番号 12：「前に挿入」で最後の一致を置換して次が見つからないとき、キャレットのロジック位置は挿入した文字の後ろ
TEST_F(MacReplaceStep87Test, InsertBeforeLastMatchKeepsLogicCaret)
{
	SetText(kBase);
	ReplaceLayoutView v;
	v.caret = LogicL(7, 3);
	v.caretLogic = Position{ 6, 2 };
	ReplaceLayoutResult r = m_doc->ReplaceNextLayout(u"abc", u"X", Opt(0x100), v, ClipboardKind::Normal);
	EXPECT_EQ("abc abc ABC<CRLF><TAB>abc あいう abc<CRLF><CRLF>xabcx abc<CRLF>ｱｲｳ abc ＡＢＣ abcabc<CRLF>aaaa abc<CRLF>last Xabc @7:7 nosel",
			  State(r.view));
	EXPECT_EQ(L(7, 10), r.view.caret);
}

// 移動履歴に入る位置（第 8 次全面测试 の対照 r122.95。原版 Command_SEARCH_NEXT の AddCurrentLineToHistory）：
// 探し始めた所（選択があればその始め）と、置き換えた文字の後ろ
TEST_F(MacReplaceStep87Test, TellsWhereTheSearchesStarted)
{
	SetText(kBase);
	const ReplaceLayoutResult r = m_doc->ReplaceNextLayout(u"abc", u"XY", Opt(0), Sel(1, 3, 1, 6), ClipboardKind::Normal);
	EXPECT_EQ(SearchStatus::Found, r.status);
	EXPECT_EQ((Position{ 0, 2 }), r.searchedFrom);
	EXPECT_EQ(SearchStatus::Found, r.next);
	EXPECT_EQ((Position{ 0, 6 }), r.searchedAgainFrom);
	// 「前に挿入」では、一致した文字の後ろ
	SetText(kBase);
	const ReplaceLayoutResult b = m_doc->ReplaceNextLayout(u"abc", u"XY", Opt(0x100), Sel(1, 3, 1, 6), ClipboardKind::Normal);
	EXPECT_EQ((Position{ 0, 9 }), b.searchedAgainFrom);
}

// 番号 13：幅 0 の選択の選択範囲置換は何も置換しない
TEST_F(MacReplaceStep87Test, EmptySelectionReplacesNothing)
{
	ReplaceLayoutView v;
	v.selected = true;
	v.selectFrom = v.selectTo = v.caret = LogicL(1, 5);
	v.caretLogic = Position{ 0, 4 };
	EXPECT_EQ(Esc(kBase) + " @1:5 nosel", ReplaceAll(v, u"abc", u"X", 0x80));
}

// 対照の表を作る（SAKURA_STEP87_DUMP=出力ファイル のときだけ）：WindowsCompare86R.js の ReplaceAll の項目を核心库で
TEST_F(MacReplaceStep87Test, DumpForCompare)
{
	const char* out = std::getenv("SAKURA_STEP87_DUMP");
	if (!out) GTEST_SKIP();
	std::FILE* f = std::fopen(out, "w");
	ASSERT_NE(nullptr, f);
	auto put = [&](const std::string& name, const std::string& value) { std::fprintf(f, "%s=%s\n", name.c_str(), value.c_str()); };
	struct SelDef { const char* name; char kind; int l1, c1, l2, c2; };
	const SelDef sels[] = {
		{ "file", 'f', 0, 0, 0, 0 }, { "none", 'n', 0, 0, 0, 0 }, { "inLine", 's', 1, 5, 1, 8 }, { "cutMatch", 's', 1, 5, 1, 7 },
		{ "midToMid", 's', 1, 6, 4, 4 }, { "lines", 's', 2, 1, 5, 1 }, { "lineMid", 's', 4, 2, 4, 10 }, { "toEOF", 's', 5, 1, 7, 9 },
		{ "reverse", 's', 4, 4, 1, 6 }, { "all", 'a', 0, 0, 0, 0 }, { "box", 'b', 1, 2, 6, 8 }, { "boxCut", 'b', 2, 3, 5, 12 },
		{ "boxWide", 'b', 1, 9, 7, 30 },
	};
	auto makeView = [&](const SelDef& s) {
		if (s.kind == 's') return Sel(s.l1, s.c1, s.l2, s.c2);
		if (s.kind == 'b') return Box(s.l1, s.c1, s.l2, s.c2);
		ReplaceLayoutView v;
		if (s.kind == 'a') {
			v.selected = true;
			v.selectFrom = LayoutPosition{};
			v.selectTo = m_base->LogicToLayout(m_base->EndPosition());
		}
		return v;
	};
	auto run = [&](const std::string& name, const SelDef& s, const Text& key, const Text& rep, std::uint32_t flags,
				   ClipboardKind clip = ClipboardKind::Normal) {
		SetText(kBase);
		const std::uint32_t area = s.kind == 'f' ? 0 : 0x80;
		const ReplaceLayoutView v = makeView(s);
		std::string st;
		if ((area && v.selected) || (flags & 0x40)) {
			st = State(m_doc->ReplaceAllLayout(key, rep, Opt(flags | area), v, clip).view);
		} else {
			const ReplaceResult r = m_doc->ReplaceAll(key, rep, Opt(flags | area), SearchView{});
			ReplaceLayoutView rv;
			rv.caretLogic = r.view.caret;
			st = State(rv);
		}
		put(name, st);
		put(name + ".undo", UndoState());
	};
	struct P { const char* name; const char16_t* key; const char16_t* rep; std::uint32_t flags; };
	const P area[] = {
		{ "plain", u"abc", u"X", 0 }, { "delete", u"abc", u"", 0 }, { "longer", u"abc", u"LONG_", 0 }, { "crlf", u"abc", u"1\r\n2", 0 },
		{ "case", u"ABC", u"U", 2 }, { "word", u"abc", u"W", 1 }, { "reHead", u"^", u">", 4 }, { "reTail", u"$", u"<", 4 },
		{ "reHeadAbc", u"^abc", u"S", 4 }, { "reTailC", u"c$", u"E", 4 }, { "reGreedy", u"a.*c", u"G", 4 }, { "reSpace", u"\\s+", u"_", 4 },
		{ "reEol", u"c\\r\\n", u"c|", 4 }, { "reBehind", u"(?<=x)abc", u"L", 4 }, { "reGroup", u"(a)(b)", u"$2$1", 4 }, { "reZero", u"x*", u"-", 4 },
		{ "notFound", u"zzz", u"Y", 0x08 },
	};
	for (const P& p : area) {
		for (const SelDef& s : sels) run(std::string("ReplaceAll.") + p.name + "@" + s.name, s, p.key, p.rep, p.flags);
	}
	const std::pair<const char*, std::uint32_t> targets[] = { { "insert", 0x100 }, { "append", 0x200 }, { "deleteLine", 0x300 } };
	const P tp[] = { { "plain", u"abc", u"[", 0 }, { "reHead", u"^", u"#", 4 }, { "reTailC", u"c$", u"]", 4 } };
	for (const auto& t : targets) {
		for (const P& p : tp) {
			for (const SelDef& s : sels) run(std::string("ReplaceAll.") + t.first + "." + p.name + "@" + s.name, s, p.key, p.rep, p.flags | t.second);
		}
	}
	struct C { const char* name; ClipboardKind kind; const char16_t* text; };
	const C clips[] = { { "normal", ClipboardKind::Normal, u"P" }, { "multi", ClipboardKind::Normal, u"P1\r\nP2" },
						{ "box", ClipboardKind::Box, u"B1\r\nB2" }, { "line", ClipboardKind::Line, u"L\r\n" }, { "empty", ClipboardKind::Normal, u"" } };
	const SelDef pasteSels[] = { sels[0], sels[2], sels[4], sels[10] };
	const std::pair<const char*, std::uint32_t> pt[] = { { "", 0 }, { ".insert", 0x100 }, { ".append", 0x200 }, { ".deleteLine", 0x300 } };
	for (const C& c : clips) {
		for (const auto& t : pt) {
			for (const SelDef& s : pasteSels) {
				run(std::string("ReplaceAll.paste.") + c.name + t.first + "@" + s.name, s, u"abc", c.text, 0x40 | t.second, c.kind);
			}
		}
	}
	const P cons[] = {
		{ "behind", u"(?<=a)a", u"b", 4 }, { "headA", u"^a", u"", 4 }, { "double", u"a", u"aa", 0 }, { "half", u"aa", u"a", 0 },
		{ "head", u"^", u"#", 4 }, { "anchorG", u"\\Ga", u"b", 4 }, { "tail", u"a$", u"", 4 }, { "empty", u"a*", u"-", 4 },
	};
	const SelDef consSels[] = { sels[0], sels[5], sels[9], sels[10], { "line6", 's', 6, 1, 6, 5 } };
	for (const P& p : cons) {
		for (const SelDef& s : consSels) {
			run(std::string("ReplaceAll.batch.") + p.name + "@" + s.name, s, p.key, p.rep, p.flags);
			run(std::string("ReplaceAll.consecutive.") + p.name + "@" + s.name, s, p.key, p.rep, p.flags | 0x400);
		}
	}
	// 5. Replace（1 つ置換）を 3 回続けて、最後に取り消し
	struct Start { const char* name; ReplaceLayoutView view; };
	ReplaceLayoutView caretMid, lastLine;
	caretMid.caret = LogicL(1, 6);
	caretMid.caretLogic = Position{ 0, 5 };
	lastLine.caret = LogicL(7, 3);
	lastLine.caretLogic = Position{ 6, 2 };
	const Start starts[] = {
		{ "caret", ReplaceLayoutView{} }, { "caretMid", caretMid }, { "selMatch", Sel(1, 5, 1, 8) }, { "selOther", Sel(1, 2, 1, 4) },
		{ "selMulti", Sel(1, 6, 4, 4) }, { "box", Box(1, 2, 6, 8) }, { "lastLine", lastLine },
	};
	const std::pair<const char*, std::uint32_t> rt[] = { { "", 0 }, { ".insert", 0x100 }, { ".append", 0x200 }, { ".deleteLine", 0x300 },
														  { ".paste", 0x40 }, { ".wrap", 0x20 } };
	const P rp[] = { { "plain", u"abc", u"X", 0 }, { "reHead", u"^", u">", 4 } };
	for (const P& p : rp) {
		for (const auto& t : rt) {
			for (const Start& st : starts) {
				const std::string name = std::string("Replace.") + p.name + t.first + "@" + st.name;
				SetText(kBase);
				ReplaceLayoutView v = st.view;
				for (int i = 1; i <= 3; ++i) {
					const Text rep = (t.second & 0x40) ? Text(u"C") : Text(p.rep);
					v = m_doc->ReplaceNextLayout(p.key, rep, Opt(p.flags | t.second), v, ClipboardKind::Normal).view;
					put(name + "." + std::to_string(i), State(v));
				}
				put(name + ".undo", UndoState());
			}
		}
	}
	std::fclose(f);
}
