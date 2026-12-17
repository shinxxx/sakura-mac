/*! @file
	@brief 排版（计划第 27 步）的测试

	排版是原版 doc/layout 的代码原样编译的，换行的位置由同一段代码按同样的规则决定。
	与 Windows 版可能不同的只有字符宽度：Windows 用 GDI 测，Mac 用 Core Text 测。
	等宽字体时两边都按“半角一格、比半角宽的字符两格”（CCharWidthCache::QueryPixelWidth），
	所以只要半角宽度相同，换行位置就相同。

	这里用测试用的字符宽度（半角 8 点、全角 16 点，sakura_platform_hooks 的默认测量函数），
	按原版的规则写出期待的换行位置：
	- 折り返し桁数、全角字符、TAB 的展开
	- 改行文字をぶら下げる、英文ワードラップ、行頭禁則、行末禁則、句読点ぶら下げ
	- 折り返さない、右端で折り返す（窗口宽度 → 桁数）
	- 逻辑位置和排版位置的换算
	- 编辑后逐段更新的排版与从头重新排版的结果相同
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

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>
#include <set>
#include <thread>
#include "mem/CPoolResource.h"

using namespace sakura::core;

namespace {

//! 测试用的字体：默认的测量函数按字体大小的一半算半角宽度（16 → 半角 8 点、全角 16 点）
constexpr std::int32_t kFontSize = 16;
constexpr std::int32_t kHan = 8;

class MacLayoutTest : public ::testing::Test {
protected:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		SetLayoutFont(u"TestMono", kFontSize);
		// 「基本」的类型别设置：先关掉所有禁则，每个测试按需要打开
		ASSERT_TRUE(CDocTypeManager().GetTypeConfig(CTypeConfig(0), m_type));
		m_type.m_nTextWrapMethod = WRAP_SETTING_WIDTH;
		m_type.m_nMaxLineKetas = CKetaXInt(10);
		m_type.m_nTabSpace = CKetaXInt(4);
		m_type.m_nColumnSpace = 0;
		m_type.m_nIndentLayout = 0;
		m_type.m_bWordWrap = false;
		m_type.m_bKinsokuHead = false;
		m_type.m_bKinsokuTail = false;
		m_type.m_bKinsokuRet = false;
		m_type.m_bKinsokuKuto = false;
		m_type.m_bKinsokuHide = false;
		ApplyType();
	}
	void TearDown() override
	{
		m_doc.reset();
		SetTextMeasureFunction(nullptr);
		Shutdown(false);
	}

	//! 改过的类型别设置写回共通设置，重新建立文档（与原版改了タイプ別設定后重新打开相同）
	void ApplyType()
	{
		m_doc.reset();
		ASSERT_TRUE(CDocTypeManager().SetTypeConfig(CTypeConfig(0), m_type));
		m_doc = Document::Create();
		ASSERT_NE(nullptr, m_doc);
	}

	void SetText(const Text& text)
	{
		ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ Position{}, m_doc->EndPosition() }, text));
	}

	//! 排版行的文字（不含换行符）。带换行符的行在后面加 "↵"
	std::vector<Text> Rows() const
	{
		std::vector<Text> rows;
		for (std::int32_t i = 0; i < m_doc->LayoutLineCount(); i++) {
			const LayoutLine l = m_doc->GetLayoutLine(i);
			Text row = m_doc->GetLine(l.start.line).substr(l.start.column, l.length);
			if (l.eol != Eol::None) row += u"↵";
			rows.push_back(row);
		}
		return rows;
	}

	STypeConfig m_type{};
	std::unique_ptr<Document> m_doc;
};

using RowList = std::vector<Text>;

} // namespace

// ---------------------------------------------------------------------------
// 折り返し桁数、字符宽度
// ---------------------------------------------------------------------------

TEST_F(MacLayoutTest, CharWidthFollowsFont)
{
	// 半角宽度与 CTextMetrics::Update 相同：52 个英文字母的宽度 / 26 再四舍五入到一半
	EXPECT_EQ(kHan, m_doc->CharWidth());
	EXPECT_EQ(10 * kHan, m_doc->LayoutWidth());
	const ViewSettings v = m_doc->GetViewSettings();
	EXPECT_EQ(WrapMethod::SettingWidth, v.wrapMethod);
	EXPECT_EQ(10, v.wrapColumns);
	EXPECT_EQ(10, v.typeWrapColumns);
	EXPECT_EQ(4, v.tabColumns);
}

//! 界面层登记的测量函数收到的字体
std::u16string g_measuredFace;
std::int32_t g_measuredSize = 0;

TEST_F(MacLayoutTest, RegisteredMeasureFunctionIsUsed)
{
	// 每个 UTF-16 单位 10 点、宽字符 15 点的“字体”：等宽字体按原版的规则，比半角宽的字符算 2 倍（20 点）
	SetTextMeasureFunction([](const char16_t* face, std::int32_t size, const char16_t* text, std::size_t length) -> std::int32_t {
		g_measuredFace = face;
		g_measuredSize = size;
		std::int32_t width = 0;
		for (std::size_t i = 0; i < length; i++) width += text[i] < 0x1100 ? 10 : 15;
		return width;
	});
	SetLayoutFont(u"Menlo", 13);
	m_doc->Relayout();
	EXPECT_EQ(u"Menlo", g_measuredFace);
	EXPECT_EQ(13, g_measuredSize);
	EXPECT_EQ(10, m_doc->CharWidth());
	SetText(u"aあb");
	EXPECT_EQ((std::vector<std::int32_t>{ 0, 10, 30, 40 }), m_doc->GetLayoutCharPositions(0));
}

TEST_F(MacLayoutTest, EmptyDocumentHasNoLayoutLines)
{
	EXPECT_EQ(0, m_doc->LayoutLineCount());
	EXPECT_EQ((LayoutPosition{ 0, 0 }), m_doc->LogicToLayout(Position{ 0, 0 }));
}

TEST_F(MacLayoutTest, WrapsAtSettingWidth)
{
	SetText(u"0123456789ABCDEFGHIJKLMN\r\nshort\r\n");
	EXPECT_EQ((RowList{ u"0123456789", u"ABCDEFGHIJ", u"KLMN↵", u"short↵" }), Rows());
	// 折り返した行的开始位置
	EXPECT_EQ((Position{ 0, 10 }), m_doc->GetLayoutLine(1).start);
	EXPECT_EQ(Eol::None, m_doc->GetLayoutLine(1).eol);
	EXPECT_EQ(Eol::CRLF, m_doc->GetLayoutLine(2).eol);
}

TEST_F(MacLayoutTest, FullWidthCharactersTakeTwoColumns)
{
	// 全角 5 个正好 10 桁；前面有半角时第 5 个全角放不下，移到下一行
	SetText(u"あいうえおかきく\naあいうえおか");
	EXPECT_EQ((RowList{ u"あいうえお", u"かきく↵", u"aあいうえ", u"おか" }), Rows());
	const auto x = m_doc->GetLayoutCharPositions(2);
	EXPECT_EQ((std::vector<std::int32_t>{ 0, 8, 24, 40, 56, 72 }), x);
}

TEST_F(MacLayoutTest, EolAtFullLineGoesToNextLineUnlessHanging)
{
	// 正好 10 桁的行：换行符也占宽度（1 点），所以只有换行符到了下一行（与原版相同）
	SetText(u"0123456789\nX");
	EXPECT_EQ((RowList{ u"0123456789", u"↵", u"X" }), Rows());

	// 「改行文字をぶら下げる」：换行符留在同一行
	m_type.m_bKinsokuRet = true;
	ApplyType();
	SetText(u"0123456789\nX");
	EXPECT_EQ((RowList{ u"0123456789↵", u"X" }), Rows());
}

TEST_F(MacLayoutTest, TabExpandsToNextTabStop)
{
	// TAB 幅 4：到下一个 4 桁的边界
	SetText(u"\tA\nab\tc\nabcd\te");
	EXPECT_EQ((std::vector<std::int32_t>{ 0, 4 * kHan, 5 * kHan }), m_doc->GetLayoutCharPositions(0));
	EXPECT_EQ((std::vector<std::int32_t>{ 0, kHan, 2 * kHan, 4 * kHan, 5 * kHan }), m_doc->GetLayoutCharPositions(1));
	EXPECT_EQ((std::vector<std::int32_t>{ 0, kHan, 2 * kHan, 3 * kHan, 4 * kHan, 8 * kHan, 9 * kHan }), m_doc->GetLayoutCharPositions(2));
}

TEST_F(MacLayoutTest, TabWrapsWhenItDoesNotFit)
{
	// 第 8 桁的 TAB 要到第 12 桁，10 桁里放不下，到下一行的开头（宽 4 桁）
	SetText(u"01234567\tX");
	EXPECT_EQ((RowList{ u"01234567", u"\tX" }), Rows());
	EXPECT_EQ((std::vector<std::int32_t>{ 0, 4 * kHan, 5 * kHan }), m_doc->GetLayoutCharPositions(1));
}

TEST_F(MacLayoutTest, SurrogatePairIsNotSplit)
{
	// U+20B9F（𠮟）是一个全角字
	SetText(u"012345678\U00020B9F");
	EXPECT_EQ((RowList{ u"012345678", u"\U00020B9F" }), Rows());
	EXPECT_EQ((std::vector<std::int32_t>{ 0, 0, 2 * kHan }), m_doc->GetLayoutCharPositions(1));
}

// ---------------------------------------------------------------------------
// 禁則
// ---------------------------------------------------------------------------

TEST_F(MacLayoutTest, WordWrapKeepsEnglishWords)
{
	m_type.m_bWordWrap = true;
	ApplyType();
	SetText(u"hello world foobar");
	EXPECT_EQ((RowList{ u"hello ", u"world ", u"foobar" }), Rows());

	// 不做英文ワードラップ时在第 10 桁切开
	m_type.m_bWordWrap = false;
	ApplyType();
	SetText(u"hello world foobar");
	EXPECT_EQ((RowList{ u"hello worl", u"d foobar" }), Rows());
}

TEST_F(MacLayoutTest, KinsokuHeadMovesPreviousCharacter)
{
	// 行頭禁則：「。」不能在行首，和前一个字一起到下一行
	m_type.m_bKinsokuHead = true;
	m_type.m_szKinsokuHead = u"。、";
	ApplyType();
	SetText(u"あいうえお。かき");
	EXPECT_EQ((RowList{ u"あいうえ", u"お。かき" }), Rows());
}

TEST_F(MacLayoutTest, KinsokuTailMovesOpeningBracket)
{
	// 行末禁則：「「」不能在行末，到下一行
	m_type.m_bKinsokuTail = true;
	m_type.m_szKinsokuTail = u"「";
	ApplyType();
	SetText(u"あいうえ「お」");
	EXPECT_EQ((RowList{ u"あいうえ", u"「お」" }), Rows());
}

TEST_F(MacLayoutTest, KutoBurasageHangsPunctuation)
{
	// 句読点ぶら下げ：「。」超出折り返し桁，留在同一行
	m_type.m_bKinsokuKuto = true;
	m_type.m_szKinsokuKuto = u"、。";
	ApplyType();
	SetText(u"あいうえお。かき");
	EXPECT_EQ((RowList{ u"あいうえお。", u"かき" }), Rows());
}

// ---------------------------------------------------------------------------
// 折り返し方法
// ---------------------------------------------------------------------------

TEST_F(MacLayoutTest, NoWrapKeepsLogicalLines)
{
	SetText(u"0123456789ABCDEFGHIJ\nあい");
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::None, 0));
	EXPECT_EQ((RowList{ u"0123456789ABCDEFGHIJ↵", u"あい" }), Rows());
	EXPECT_EQ(WrapMethod::None, m_doc->GetViewSettings().wrapMethod);
	// 宽度是最长的行（包括换行符的部分，CLayoutMgr::CalculateTextWidth）
	EXPECT_LE(20 * kHan, m_doc->LayoutWidth());
	// 设置相同时什么也不做
	EXPECT_FALSE(m_doc->SetWrap(WrapMethod::None, 0));

	// 回到「指定桁で折り返す」
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::SettingWidth, m_doc->GetViewSettings().typeWrapColumns));
	EXPECT_EQ((RowList{ u"0123456789", u"ABCDEFGHIJ", u"↵", u"あい" }), Rows());
}

TEST_F(MacLayoutTest, WindowWidthWrap)
{
	// 右端で折り返す：宽度减去折り返し記号 1 桁后的桁数（CEditView::ViewColNumToWrapColNum）
	EXPECT_EQ(15, m_doc->WrapColumnsForWidth(16 * kHan));
	EXPECT_EQ(15, m_doc->WrapColumnsForWidth(16 * kHan + kHan - 1));
	EXPECT_EQ(10, m_doc->WrapColumnsForWidth(3 * kHan));	// 最小 10 桁
	SetText(u"0123456789ABCDEFGHIJ");
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::WindowWidth, m_doc->WrapColumnsForWidth(16 * kHan)));
	EXPECT_EQ((RowList{ u"0123456789ABCDE", u"FGHIJ" }), Rows());
	EXPECT_EQ(15 * kHan, m_doc->LayoutWidth());

	// 有ぶら下げ时也减去它的宽度
	m_type.m_bKinsokuRet = true;
	m_type.m_bKinsokuKuto = true;
	ApplyType();
	EXPECT_EQ(12, m_doc->WrapColumnsForWidth(16 * kHan));
}

// 第 5 次全面重测 NG-2：横スクロールの右端（原版 CEditView::GetRightEdgeForScrollBar・GetWrapOverhang）
TEST_F(MacLayoutTest, RightEdgeForScrollBar)
{
	SetText(u"0123456789ABCDEFGHIJ0123456789\nab");	// 30 桁の行
	EXPECT_EQ(kHan, m_doc->WrapOverhang()) << "折り返し記号 1 桁";

	// 折り返さない：テキストの最大幅＋3 桁
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::None, 0));
	EXPECT_EQ(m_doc->LayoutWidth() + 3 * kHan, m_doc->RightEdgeForScrollBar(0));
	EXPECT_EQ(43 * kHan, m_doc->RightEdgeForScrollBar(40 * kHan)) << "選択の右端・フリーカーソルのキャレットがテキストより右";

	// 指定桁で折り返す（20 桁）：最も長いレイアウト行＋ぶら下げ余白
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::SettingWidth, 20));
	EXPECT_EQ(21 * kHan, m_doc->RightEdgeForScrollBar(0));
	EXPECT_EQ(21 * kHan, m_doc->RightEdgeForScrollBar(40 * kHan)) << "折り返すときはキャレットは関係ない";

	// ぶら下げがあるとその分広い
	m_type.m_bKinsokuRet = true;
	m_type.m_bKinsokuKuto = true;
	ApplyType();
	EXPECT_EQ(4 * kHan, m_doc->WrapOverhang());
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::SettingWidth, 20) || m_doc->GetViewSettings().wrapMethod == WrapMethod::SettingWidth);
	EXPECT_EQ(24 * kHan, m_doc->RightEdgeForScrollBar(0));
	m_type.m_bKinsokuHide = true;
	ApplyType();
	EXPECT_EQ(kHan, m_doc->WrapOverhang()) << "ぶら下げを隠すときは記号だけ";
}

// ---------------------------------------------------------------------------
// 位置的换算
// ---------------------------------------------------------------------------

TEST_F(MacLayoutTest, LogicAndLayoutPositions)
{
	SetText(u"0123456789ABCDE\nあいうえおか");
	EXPECT_EQ((LayoutPosition{ 0, 3 * kHan }), m_doc->LogicToLayout(Position{ 0, 3 }));
	EXPECT_EQ((LayoutPosition{ 1, 5 * kHan }), m_doc->LogicToLayout(Position{ 0, 15 }));
	EXPECT_EQ((LayoutPosition{ 3, 2 * kHan }), m_doc->LogicToLayout(Position{ 1, 6 }));
	EXPECT_EQ((Position{ 0, 12 }), m_doc->LayoutToLogic(LayoutPosition{ 1, 2 * kHan }));
	EXPECT_EQ((Position{ 1, 5 }), m_doc->LayoutToLogic(LayoutPosition{ 3, 0 }));
	// 往復
	for (std::int32_t line = 0; line < m_doc->LineCount(); line++) {
		const auto length = static_cast<std::int32_t>(m_doc->GetLine(line).size());
		for (std::int32_t column = 0; column <= length; column++) {
			const Position p{ line, column };
			EXPECT_EQ(p, m_doc->LayoutToLogic(m_doc->LogicToLayout(p))) << line << "," << column;
		}
	}
}

// ---------------------------------------------------------------------------
// 编辑
// ---------------------------------------------------------------------------

TEST_F(MacLayoutTest, IncrementalLayoutMatchesFullLayout)
{
	m_type.m_bWordWrap = true;
	m_type.m_bKinsokuHead = true;
	m_type.m_szKinsokuHead = u"。、";
	ApplyType();
	SetText(u"hello world\nあいうえお。かき\n\tTAB\n");
	struct Edit { Range range; Text text; };
	const std::vector<Edit> edits = {
		{ { { 0, 5 }, { 0, 5 } }, u" big" },					// 在行的中间插入
		{ { { 1, 2 }, { 1, 2 } }, u"XYZ\nabc" },				// 插入带换行的文字
		{ { { 0, 0 }, { 1, 1 } }, u"" },						// 跨行删除
		{ { { 0, 0 }, { 0, 0 } }, u"0123456789012345678901234" },	// 长行
		{ { { 2, 0 }, { 2, 0 } }, u"あああああああああああ" },
	};
	for (const auto& e : edits) {
		ASSERT_EQ(Result::Ok, m_doc->Replace(e.range, e.text));
		const RowList incremental = Rows();
		m_doc->Relayout();
		EXPECT_EQ(Rows(), incremental);
	}
	// 撤销、重做也一样
	while (m_doc->CanUndo()) {
		ASSERT_EQ(Result::Ok, m_doc->Undo());
		const RowList incremental = Rows();
		m_doc->Relayout();
		EXPECT_EQ(Rows(), incremental);
	}
	EXPECT_EQ((RowList{}), Rows());
	while (m_doc->CanRedo()) {
		ASSERT_EQ(Result::Ok, m_doc->Redo());
		const RowList incremental = Rows();
		m_doc->Relayout();
		EXPECT_EQ(Rows(), incremental);
	}
}

TEST_F(MacLayoutTest, OpenRelayoutsWithTypeSetting)
{
	const auto path = std::filesystem::path(std::getenv("HOME")) / "layout.zzz";	// 不属于任何类型的扩展名（「基本」）
	{
		std::ofstream out(path, std::ios::binary);
		out << "0123456789ABC\r\n";
	}
	// 临时改成折り返さない，重新打开后回到类型别设置（CLoadAgent::OnAfterLoad）
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::None, 0));
	ASSERT_EQ(Result::Ok, m_doc->Open(path.u16string()));
	EXPECT_EQ(WrapMethod::SettingWidth, m_doc->GetViewSettings().wrapMethod);
	EXPECT_EQ((RowList{ u"0123456789", u"ABC↵" }), Rows());
}

// ---------------------------------------------------------------------------
// 性能第 5 步：最大宽度用按宽度计数的表快速算出，结果和逐行扫描相同
// ---------------------------------------------------------------------------

namespace {

//! 「折り返さない」的新文档里同样的文字的宽度（打开时逐行算出来的）
std::int32_t FreshNoWrapWidth(const Text& text)
{
	auto doc = Document::Create();
	EXPECT_TRUE(doc->SetWrap(WrapMethod::None, 0));
	EXPECT_EQ(Result::Ok, doc->Replace(Range{ Position{}, doc->EndPosition() }, text));
	// 整个重新排版（CalculateTextWidth 逐行重算）
	doc->SetWrap(WrapMethod::SettingWidth, 80);
	doc->SetWrap(WrapMethod::None, 0);
	return doc->LayoutWidth();
}

} // namespace

TEST_F(MacLayoutTest, MaxWidthFastPathMatchesFullScan)
{
	SetLayoutSelfCheck(true);
	const LayoutSelfCheckResult before = LayoutSelfCheck();
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::None, 0));

	// 很多行宽度相同（最宽的行有好几行）、偶尔有更宽的
	std::uint32_t seed = 12345;
	const auto rnd = [&seed](std::uint32_t n) {
		seed = seed * 1664525u + 1013904223u;
		return (seed >> 8) % n;
	};
	Text text;
	for (int i = 0; i < 200; i++) {
		text += Text(8 + rnd(4) * 4, u'a' + static_cast<char16_t>(i % 26));
		text += u"\n";
	}
	SetText(text);
	EXPECT_EQ(FreshNoWrapWidth(m_doc->GetText()), m_doc->LayoutWidth());

	int undoable = 0;
	for (int step = 0; step < 1500; step++) {
		const std::int32_t lines = m_doc->LineCount();
		const std::int32_t line = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(std::max(1, lines))));
		const std::int32_t len = static_cast<std::int32_t>(m_doc->GetLine(line).size());
		const std::int32_t col = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(len + 1)));
		switch (rnd(10)) {
		case 0: case 1: case 2:	// 打字（有时让这一行变成最宽）
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col }, { line, col } }, Text(1 + rnd(3) * rnd(8), u'x')));
			break;
		case 3: case 4:	// 删掉几个字
			if (len > 0) {
				const std::int32_t from = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(len)));
				const std::int32_t to = std::min(len, from + 1 + static_cast<std::int32_t>(rnd(6)));
				ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, from }, { line, to } }, u""));
			}
			break;
		case 5:	// 回车
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col }, { line, col } }, u"\n"));
			break;
		case 6:	// 和下一行连起来
			if (line + 1 < lines) ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, len }, { line + 1, 0 } }, u""));
			break;
		case 7:	// 删掉几行
			if (line + 1 < lines) {
				const std::int32_t to = std::min(lines - 1, line + 1 + static_cast<std::int32_t>(rnd(4)));
				ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col }, { to, 0 } }, u""));
			}
			break;
		case 8:	// 贴进几行（有的很宽）
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col }, { line, col } },
				Text(rnd(40), u'p') + u"\n" + Text(rnd(3) == 0 ? 60 + rnd(30) : rnd(20), u'q') + u"\nr"));
			break;
		default:	// 撤销・重做
			if (undoable > 0 && m_doc->CanUndo()) {
				ASSERT_EQ(Result::Ok, m_doc->Undo());
				if (rnd(2) == 0 && m_doc->CanRedo()) ASSERT_EQ(Result::Ok, m_doc->Redo());
			}
			break;
		}
		undoable++;
		if (m_doc->LineCount() < 20) {
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ m_doc->EndPosition(), m_doc->EndPosition() }, text));
		}
		if (step % 25 == 0 || step > 1450) {
			ASSERT_EQ(FreshNoWrapWidth(m_doc->GetText()), m_doc->LayoutWidth()) << "step " << step;
		}
	}
	const LayoutSelfCheckResult after = LayoutSelfCheck();
	SetLayoutSelfCheck(false);
	EXPECT_EQ(before.mismatches, after.mismatches);
	EXPECT_EQ(before.fallbacks, after.fallbacks);
	EXPECT_GT(after.fastScans, before.fastScans + 50) << "编辑最宽的行时用了快速方法";
}

// 性能第 8 步：最宽的行在文件的后面时（带行号的大文件），编辑前面的最宽的行不再从头看到那一行：
// 按块记着最宽的宽度，没有那个宽度的块跳过去。结果和全部行都看一遍的相同（自检开着：不一样时 mismatches 增加）
TEST_F(MacLayoutTest, MaxWidthSkipsBlocksWithoutTheWidestLine)
{
	SetLayoutSelfCheck(true);
	const LayoutSelfCheckResult before = LayoutSelfCheck();
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::None, 0));
	const int kLines = 12000;	// 6 个块以上
	Text text;
	for (int i = 0; i < kLines; i++) {
		// 第 5 行和第 11000 行最宽（一样宽），别的行短
		text += (i == 5 || i == 11000) ? Text(60, u'w') : Text(10 + i % 7, u'a');
		text += u"\n";
	}
	SetText(text);
	const std::int32_t wide = m_doc->LayoutWidth();
	std::int32_t blocks = 0;
	ASSERT_TRUE(m_doc->VerifyLayoutBlocks(&blocks));
	ASSERT_GE(blocks, 6);

	// 在第 5 行（最宽的行）的中间回车再撤销：最宽的变成第 11000 行，再变回来
	const LayoutSelfCheckResult warm = LayoutSelfCheck();
	for (int step = 0; step < 200; step++) {
		ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { 5, 30 }, { 5, 30 } }, u"\n"));
		ASSERT_EQ(wide, m_doc->LayoutWidth()) << "step " << step;
		ASSERT_EQ(Result::Ok, m_doc->Undo());
		ASSERT_EQ(wide, m_doc->LayoutWidth()) << "step " << step;
	}
	const LayoutSelfCheckResult afterHead = LayoutSelfCheck();
	// 每次只重看编辑过的那个块（第一次要把每个块看一遍）
	EXPECT_LT(afterHead.scannedLines - warm.scannedLines, kLines + 400 * 2100) << "不是每次都看全部的行";
	EXPECT_LT(afterHead.scannedLines - warm.scannedLines, 400 * kLines / 4);

	// 到处编辑：打字、回车、删行、把后面那行最宽的缩短・加宽、撤销
	std::uint32_t seed = 777;
	const auto rnd = [&seed](std::uint32_t n) {
		seed = seed * 1664525u + 1013904223u;
		return (seed >> 8) % n;
	};
	int edits = 0;	// 这一段里做了的编辑（撤销不撤到这一段以前）
	for (int step = 0; step < 600; step++) {
		const std::int32_t lines = m_doc->LineCount();
		const std::int32_t line = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(lines)));
		const std::int32_t len = static_cast<std::int32_t>(m_doc->GetLine(line).size());
		switch (rnd(8)) {
		case 0: case 1:
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, 0 }, { line, 0 } }, Text(1 + rnd(70), u'x')));
			break;
		case 2:
			if (len > 2) ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, 0 }, { line, len / 2 } }, u""));
			break;
		case 3:
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, len / 2 }, { line, len / 2 } }, u"\n")) << "step " << step << " line " << line << " len " << len << " lines " << lines;
			break;
		case 4:
			if (line + 40 < lines) ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, 0 }, { line + 1 + static_cast<std::int32_t>(rnd(30)), 0 } }, u""));
			break;
		case 5: {	// 贴进很多行（块会分开）
			Text many;
			for (int k = 0; k < 300; k++) many += Text(rnd(50) == 0 ? 80 + rnd(10) : 5 + rnd(20), u'p') + u"\n";
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, 0 }, { line, 0 } }, many));
			break;
		}
		default:
			if (edits > 0 && m_doc->CanUndo()) {
				ASSERT_EQ(Result::Ok, m_doc->Undo());
				edits -= 2;
			}
			break;
		}
		edits++;
		if (step % 40 == 0 || step > 580) {
			ASSERT_EQ(FreshNoWrapWidth(m_doc->GetText()), m_doc->LayoutWidth()) << "step " << step;
		}
	}
	ASSERT_TRUE(m_doc->VerifyLayoutBlocks(&blocks));
	const LayoutSelfCheckResult after = LayoutSelfCheck();
	SetLayoutSelfCheck(false);
	EXPECT_EQ(before.mismatches, after.mismatches);
	EXPECT_EQ(before.fallbacks, after.fallbacks);
}

TEST_F(MacLayoutTest, MaxWidthAfterWrapChangesAndClear)
{
	SetLayoutSelfCheck(true);
	const LayoutSelfCheckResult before = LayoutSelfCheck();
	SetText(u"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\nbb\ncccccccccccccccccccccccccccccc\n");
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::None, 0));
	const std::int32_t wide = m_doc->LayoutWidth();
	// 折り返す ↔ 折り返さない 来回切换后，表也跟着重建
	for (int i = 0; i < 3; i++) {
		ASSERT_TRUE(m_doc->SetWrap(WrapMethod::SettingWidth, 10));
		ASSERT_TRUE(m_doc->SetWrap(WrapMethod::None, 0));
		EXPECT_EQ(wide, m_doc->LayoutWidth());
	}
	// 最宽的两行里删掉第一行：第二行还在，宽度不变
	ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { 0, 0 }, { 1, 0 } }, u""));
	EXPECT_EQ(wide, m_doc->LayoutWidth());
	// 再把剩下的最宽行缩短：宽度变成新的最宽
	ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { 1, 5 }, { 1, 30 } }, u""));
	EXPECT_EQ(FreshNoWrapWidth(m_doc->GetText()), m_doc->LayoutWidth());
	EXPECT_LT(m_doc->LayoutWidth(), wide);
	// 全部删掉
	ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ Position{}, m_doc->EndPosition() }, u""));
	EXPECT_EQ(FreshNoWrapWidth(u""), m_doc->LayoutWidth());
	ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ Position{}, m_doc->EndPosition() }, u"xyz"));
	EXPECT_EQ(FreshNoWrapWidth(u"xyz"), m_doc->LayoutWidth());
	const LayoutSelfCheckResult after = LayoutSelfCheck();
	SetLayoutSelfCheck(false);
	EXPECT_EQ(before.mismatches, after.mismatches);
	EXPECT_EQ(before.fallbacks, after.fallbacks);
}

// ---------------------------------------------------------------------------
// 性能第 5 步：逻辑行号 = 排版行记着的值 + 所在块的偏移（增删行时不再改写后面所有的排版行）
// ---------------------------------------------------------------------------

namespace {

//! 从头重新排版的文档的排版行（逻辑行、列、长度）
std::vector<std::tuple<int, int, int>> LayoutLinesOf(const Document& doc)
{
	std::vector<std::tuple<int, int, int>> rows;
	for (std::int32_t i = 0; i < doc.LayoutLineCount(); i++) {
		const LayoutLine l = doc.GetLayoutLine(i);
		rows.emplace_back(l.start.line, l.start.column, l.length);
	}
	return rows;
}

} // namespace

TEST_F(MacLayoutTest, LayoutBlocksKeepLogicalLineNumbers)
{
	// 每行 12〜40 字，10 桁折り返し：一个逻辑行有几个排版行。行数多到分成很多块
	std::uint32_t seed = 777;
	const auto rnd = [&seed](std::uint32_t n) {
		seed = seed * 1664525u + 1013904223u;
		return (seed >> 8) % n;
	};
	Text text;
	for (int i = 0; i < 6000; i++) {
		text += Text(1 + rnd(40), u'a' + static_cast<char16_t>(i % 26));
		text += u"\n";
	}
	SetText(text);
	std::int32_t blocks = 0;
	ASSERT_TRUE(m_doc->VerifyLayoutBlocks(&blocks));
	EXPECT_GT(blocks, 4) << "分成了好几块";

	for (int step = 0; step < 3000; step++) {
		const std::int32_t lines = m_doc->LineCount();
		// 开头・末尾・中间都改
		std::int32_t line = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(lines)));
		if (rnd(8) == 0) line = 0;
		if (rnd(8) == 0) line = lines - 1;
		const std::int32_t len = static_cast<std::int32_t>(m_doc->GetLine(line).size());
		const std::int32_t col = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(len + 1)));
		switch (rnd(9)) {
		case 0: case 1:	// 回车
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col }, { line, col } }, u"\n"));
			break;
		case 2:	// 和下一行连起来
			if (line + 1 < lines) ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, len }, { line + 1, 0 } }, u""));
			break;
		case 3:	// 删掉很多行（跨块）
			if (line + 1 < lines) {
				const std::int32_t to = std::min(lines - 1, line + 1 + static_cast<std::int32_t>(rnd(rnd(4) == 0 ? 900 : 5)));
				ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col }, { to, 0 } }, u""));
			}
			break;
		case 4:	// 贴进很多行
			{
				Text paste;
				const int n = static_cast<int>(rnd(rnd(4) == 0 ? 700 : 4));
				for (int i = 0; i < n; i++) paste += Text(rnd(30), u'p') + u"\n";
				ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col }, { line, col } }, paste + u"z"));
			}
			break;
		case 5: case 6:	// 打字
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col }, { line, col } }, Text(1 + rnd(15), u'x')));
			break;
		default:	// 撤销・重做
			if (m_doc->CanUndo()) {
				ASSERT_EQ(Result::Ok, m_doc->Undo());
				if (rnd(2) == 0 && m_doc->CanRedo()) ASSERT_EQ(Result::Ok, m_doc->Redo());
			}
			break;
		}
		ASSERT_TRUE(m_doc->VerifyLayoutBlocks()) << "step " << step;
		if (m_doc->LineCount() < 500) {
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ m_doc->EndPosition(), m_doc->EndPosition() }, text));
			ASSERT_TRUE(m_doc->VerifyLayoutBlocks()) << "step " << step;
		}
		if (step % 300 == 0 || step == 2999) {
			// 和从头排版的新文档完全一样
			auto fresh = Document::Create();
			ASSERT_EQ(Result::Ok, fresh->Replace(Range{ Position{}, fresh->EndPosition() }, m_doc->GetText()));
			ASSERT_EQ(LayoutLinesOf(*fresh), LayoutLinesOf(*m_doc)) << "step " << step;
		}
	}
	// 全部删掉后没有块；再输入又有
	ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ Position{}, m_doc->EndPosition() }, u""));
	ASSERT_TRUE(m_doc->VerifyLayoutBlocks(&blocks));
	ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ Position{}, m_doc->EndPosition() }, u"a\nb"));
	ASSERT_TRUE(m_doc->VerifyLayoutBlocks(&blocks));
	EXPECT_EQ(1, blocks);
	// 改折り返し（整个重新排版，多线程）后也完好
	SetText(text);
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::None, 0));
	ASSERT_TRUE(m_doc->VerifyLayoutBlocks());
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::SettingWidth, 7));
	ASSERT_TRUE(m_doc->VerifyLayoutBlocks(&blocks));
	EXPECT_GT(blocks, 4);
}

// ---------------------------------------------------------------------------
// 性能第 5 步：全文字数・某位置的偏移・偏移对应的位置，用行的块算（不再从第一行数起）
// ---------------------------------------------------------------------------

TEST_F(MacLayoutTest, OffsetsFromLineBlocksMatchWalkingAllLines)
{
	std::uint32_t seed = 4242;
	const auto rnd = [&seed](std::uint32_t n) {
		seed = seed * 1664525u + 1013904223u;
		return (seed >> 8) % n;
	};
	Text text;
	for (int i = 0; i < 7000; i++) {
		text += Text(rnd(30), u'a' + static_cast<char16_t>(i % 26));
		text += (i % 7 == 0) ? u"\r\n" : u"\n";
	}
	SetText(text);

	// 以前的算法：从第一行数起
	const auto check = [&](int step) {
		ASSERT_TRUE(m_doc->VerifyLayoutBlocks()) << "step " << step;
		const std::int32_t lines = m_doc->LineCount();
		std::vector<std::int64_t> starts(static_cast<size_t>(lines) + 1, 0);
		for (std::int32_t i = 0; i < lines; i++) {
			starts[static_cast<size_t>(i) + 1] = starts[static_cast<size_t>(i)]
				+ static_cast<std::int64_t>(m_doc->GetLine(i).size()) + (m_doc->GetLineEol(i) == Eol::None ? 0 : m_doc->GetLineEol(i) == Eol::CRLF ? 2 : 1);
		}
		const std::int64_t total = starts[static_cast<size_t>(lines)];
		ASSERT_EQ(total, m_doc->TextLength()) << "step " << step;
		const auto oldOffsetOf = [&](const Position& pos) -> std::int64_t {
			if (pos.line < 0 || pos.line >= lines) return total;
			return starts[static_cast<size_t>(pos.line)]
				+ std::clamp<std::int64_t>(pos.column, 0, static_cast<std::int64_t>(m_doc->GetLine(pos.line).size()));
		};
		const auto oldPositionAt = [&](std::int64_t offset) -> Position {
			std::int64_t rest = std::max<std::int64_t>(0, offset);
			for (std::int32_t i = 0; i < lines; i++) {
				const std::int64_t body = static_cast<std::int64_t>(m_doc->GetLine(i).size());
				if (rest <= body) return Position{ i, static_cast<std::int32_t>(rest) };
				const std::int64_t whole = starts[static_cast<size_t>(i) + 1] - starts[static_cast<size_t>(i)];
				if (rest < whole) return Position{ i, static_cast<std::int32_t>(body) };
				rest -= whole;
			}
			return m_doc->EndPosition();
		};
		for (int k = 0; k < 40; k++) {
			Position pos{ static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(lines + 3))) - 1,
				static_cast<std::int32_t>(rnd(40)) - 2 };
			if (k == 0) pos = Position{ 0, 0 };
			if (k == 1) pos = m_doc->EndPosition();
			if (k == 2) pos = Position{ lines - 1, 1000 };
			ASSERT_EQ(oldOffsetOf(pos), m_doc->OffsetOf(pos)) << "step " << step << " line " << pos.line << " col " << pos.column;
			std::int64_t offset = static_cast<std::int64_t>(rnd(static_cast<std::uint32_t>(total + 5))) - 2;
			if (k == 0) offset = 0;
			if (k == 1) offset = total;
			if (k == 2) offset = total - 1;
			if (k == 3) offset = total + 100;
			const Position expected = oldPositionAt(offset);
			const Position actual = m_doc->PositionAtOffset(offset);
			ASSERT_EQ(expected.line, actual.line) << "step " << step << " offset " << offset;
			ASSERT_EQ(expected.column, actual.column) << "step " << step << " offset " << offset;
		}
	};
	check(-1);

	for (int step = 0; step < 1200; step++) {
		const std::int32_t lines = m_doc->LineCount();
		std::int32_t line = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(lines)));
		if (rnd(8) == 0) line = 0;
		if (rnd(8) == 0) line = lines - 1;
		const std::int32_t len = static_cast<std::int32_t>(m_doc->GetLine(line).size());
		const std::int32_t col = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(len + 1)));
		switch (rnd(10)) {
		case 0: case 1:
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col }, { line, col } }, u"\n"));
			break;
		case 2:
			if (line + 1 < lines) ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, len }, { line + 1, 0 } }, u""));
			break;
		case 3:
			if (line + 1 < lines) {
				const std::int32_t to = std::min(lines - 1, line + 1 + static_cast<std::int32_t>(rnd(rnd(4) == 0 ? 2500 : 5)));
				ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col }, { to, 0 } }, u""));
			}
			break;
		case 4:
			{
				Text paste;
				const int n = static_cast<int>(rnd(rnd(4) == 0 ? 2500 : 4));
				for (int i = 0; i < n; i++) paste += Text(rnd(30), u'p') + u"\n";
				ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col }, { line, col } }, paste + u"z"));
			}
			break;
		case 5: case 6:
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col }, { line, col } }, Text(1 + rnd(15), u'x')));
			break;
		case 7:	// 删掉行里的几个字
			if (len > 0) ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { line, col / 2 }, { line, col } }, u""));
			break;
		default:
			if (m_doc->CanUndo()) {
				ASSERT_EQ(Result::Ok, m_doc->Undo());
				if (rnd(2) == 0 && m_doc->CanRedo()) ASSERT_EQ(Result::Ok, m_doc->Redo());
			}
			break;
		}
		if (m_doc->LineCount() < 500) {
			ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ m_doc->EndPosition(), m_doc->EndPosition() }, text));
		}
		check(step);
		if (HasFatalFailure()) return;
	}
	// 全部替换（一次改很多行）后也一样
	EXPECT_GT(m_doc->ReplaceAll(u"x", u"yy"), 0);
	check(9001);
	// 空文档
	ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ Position{}, m_doc->EndPosition() }, u""));
	EXPECT_EQ(0, m_doc->TextLength());
	EXPECT_EQ(0, m_doc->OffsetOf(Position{ 3, 3 }));
	EXPECT_EQ(0, m_doc->PositionAtOffset(10).line);
}

// 性能第 5 步：离开头・末尾・上次看的行都很远的行，用块的行数跳过去（结果和一行一行走过去相同）
TEST_F(MacLayoutTest, FarLineLookupsJumpByBlocks)
{
	std::uint32_t seed = 99;
	const auto rnd = [&seed](std::uint32_t n) {
		seed = seed * 1664525u + 1013904223u;
		return (seed >> 8) % n;
	};
	Text text;
	for (int i = 0; i < 30000; i++) {
		text += Text(rnd(25), u'a' + static_cast<char16_t>(i % 26)) + u"#" + Text(1 + i % 3, u'0' + static_cast<char16_t>(i % 10));
		text += u"\n";
	}
	SetText(text);
	for (int round = 0; round < 4; round++) {
		// 按顺序走一遍记下来（每次只走一行）
		const std::int32_t lines = m_doc->LineCount();
		const std::int32_t rows = m_doc->LayoutLineCount();
		std::vector<Text> lineTexts;
		for (std::int32_t i = 0; i < lines; i++) lineTexts.push_back(m_doc->GetLine(i));
		const auto layoutRows = LayoutLinesOf(*m_doc);
		ASSERT_EQ(static_cast<size_t>(rows), layoutRows.size());
		// 乱跳
		for (int k = 0; k < 3000; k++) {
			std::int32_t line = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(lines)));
			std::int32_t row = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(rows)));
			if (k % 50 == 0) { line = 0; row = rows - 1; }
			if (k % 50 == 1) { line = lines - 1; row = 0; }
			if (k % 50 == 2) { line = lines / 2; row = rows / 2; }
			ASSERT_EQ(lineTexts[static_cast<size_t>(line)], m_doc->GetLine(line)) << "round " << round << " line " << line;
			const LayoutLine l = m_doc->GetLayoutLine(row);
			ASSERT_EQ(layoutRows[static_cast<size_t>(row)], std::make_tuple(l.start.line, l.start.column, l.length))
				<< "round " << round << " row " << row;
		}
		// 范围外
		EXPECT_EQ(Text(), m_doc->GetLine(lines + 5));
		// 改一改再来：中间加行、删行
		const std::int32_t at = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(lines - 6000)));
		ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { at, 0 }, { at + 5000, 0 } }, u"new\nlines\n"));
		ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ { 3, 0 }, { 3, 0 } }, text.substr(0, 40000)));
		ASSERT_TRUE(m_doc->VerifyLayoutBlocks());
		if (round == 1) ASSERT_TRUE(m_doc->SetWrap(WrapMethod::SettingWidth, 12));
	}
}

// 性能第 5 步：GetCaretStatus 的桁数用记下的各排版行的桁数，结果和每次从行首量相同
TEST_F(MacLayoutTest, CaretColumnCacheMatchesMeasuringFromLineStart)
{
	std::uint32_t seed = 2468;
	const auto rnd = [&seed](std::uint32_t n) {
		seed = seed * 1664525u + 1013904223u;
		return (seed >> 8) % n;
	};
	// 很长的一行：半角、TAB、全角、补充平面的字混在一起；后面再跟几行普通的行
	const char16_t* const pieces[] = { u"abc ", u"\t", u"日本語", u"x", u"\U0001F600", u"word1234 ", u"ｱｲｳ", u"  ", u"e\u0301" };
	Text text;
	for (int i = 0; i < 4000; i++) text += pieces[rnd(static_cast<std::uint32_t>(std::size(pieces)))];
	text += u"\nshort line\n";
	for (int i = 0; i < 600; i++) text += pieces[rnd(static_cast<std::uint32_t>(std::size(pieces)))];
	SetText(text);
	ASSERT_TRUE(m_doc->SetWrap(WrapMethod::SettingWidth, 40));
	ASSERT_GT(m_doc->LayoutLineCount(), 150);

	const auto statusAt = [&](std::int32_t row, std::int32_t x) {
		const CaretStatus s = m_doc->GetCaretStatus(LayoutPosition{ row, x });
		return std::make_tuple(s.line, s.column, s.charCode);
	};
	const auto check = [&](int step) {
		const std::int32_t rows = m_doc->LayoutLineCount();
		for (int k = 0; k < 12; k++) {
			std::int32_t row = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(rows)));
			if (k == 0) row = rows - 1;
			if (k == 1) row = 0;
			const std::int32_t x = static_cast<std::int32_t>(rnd(45)) * m_doc->CharWidth();
			m_doc->SetCaretColumnCacheEnabled(true);
			// 连着问两次（第二次全部用记下的值），再和不用记下的值的结果比
			const auto first = statusAt(row, x);
			const auto second = statusAt(row, x);
			m_doc->SetCaretColumnCacheEnabled(false);
			const auto plain = statusAt(row, x);
			ASSERT_EQ(plain, first) << "step " << step << " row " << row << " x " << x;
			ASSERT_EQ(plain, second) << "step " << step << " row " << row << " x " << x;
		}
		m_doc->SetCaretColumnCacheEnabled(true);
	};
	check(-1);
	EXPECT_GT(m_doc->CaretColumnCacheHits(), 100);

	// 像打字那样：问一次，改一点，再问（记下的值跨过编辑继续用），每次都和重新量的比
	std::int32_t hitsBefore = m_doc->CaretColumnCacheHits();
	for (int step = 0; step < 400; step++) {
		const std::int32_t line = rnd(5) == 0 ? 2 : 0;
		const std::int32_t len = static_cast<std::int32_t>(m_doc->GetLine(line).size());
		std::int32_t col = static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(len + 1)));
		if (rnd(3) == 0) col = len;
		if (rnd(6) == 0) col = 0;
		Position at{ line, col };
		// 不切在代理对中间
		if (col > 0 && col < len && (m_doc->GetLine(line)[static_cast<size_t>(col)] & 0xFC00) == 0xDC00) at.column--;
		// 先问一次（记下各排版行的桁数），再改，再问：记下的值跨过这次编辑继续用
		m_doc->SetCaretColumnCacheEnabled(true);
		(void)statusAt(m_doc->LogicToLayout(Position{ line, len }).line, 0);
		switch (rnd(7)) {
		case 0: ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ at, at }, u"\t")); break;
		case 1: ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ at, at }, u"漢")); break;
		case 2:
			if (at.column + 3 <= len) {
				Position to{ line, at.column + 3 };
				if (to.column < len && (m_doc->GetLine(line)[static_cast<size_t>(to.column)] & 0xFC00) == 0xDC00) to.column++;
				ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ at, to }, u""));
			}
			break;
		case 3: if (m_doc->CanUndo()) ASSERT_EQ(Result::Ok, m_doc->Undo()); break;
		case 4: ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ at, at }, Text(30 + rnd(60), u'W'))); break;	// 很长的一个词：前面的折り返し位置也会变
		default: ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ at, at }, Text(1 + rnd(3), u'k'))); break;
		}
		// 编辑后的各处：行尾、编辑的地方、随便几处
		const std::int32_t newLen = static_cast<std::int32_t>(m_doc->GetLine(line).size());
		std::vector<LayoutPosition> carets{
			m_doc->LogicToLayout(Position{ line, newLen }),
			m_doc->LogicToLayout(Position{ line, std::min(at.column, newLen) }),
		};
		const LayoutPosition last = carets[0];
		for (int k = 0; k < 3; k++) carets.push_back(LayoutPosition{ static_cast<std::int32_t>(rnd(static_cast<std::uint32_t>(last.line + 1))), 0 });
		std::vector<std::tuple<std::int32_t, std::int32_t, Text>> cached;
		for (const auto& caret : carets) cached.push_back(statusAt(caret.line, caret.x));
		m_doc->SetCaretColumnCacheEnabled(false);
		for (size_t k = 0; k < carets.size(); k++) {
			ASSERT_EQ(statusAt(carets[k].line, carets[k].x), cached[k]) << "step " << step << " caret " << k << " row " << carets[k].line;
		}
		m_doc->SetCaretColumnCacheEnabled(true);
		check(step);
		if (HasFatalFailure()) return;
		if (step == 200) {
			// 折り返し、TAB 幅变了以后记下的值不能再用
			ASSERT_TRUE(m_doc->SetWrap(WrapMethod::SettingWidth, 33));
			check(step);
		}
	}
	EXPECT_GT(m_doc->CaretColumnCacheHits(), hitsBefore + 1000);
}

// 性能第 5 步：光标处文字的代码（状态栏）。异体字选择符的判断只看后面两个字，不再数到行尾；结果不变
TEST_F(MacLayoutTest, CaretCharCodeWithVariationSelector)
{
	// 葛 + 异体字选择符（U+E0100 = DB40 DD00）、普通的字、代理对、行尾前的一两个字
	SetText(u"\u845B\U000E0100a\U0001F600b\u845B\ncd");
	const auto codeAt = [&](std::int32_t column) {
		const LayoutPosition p = m_doc->LogicToLayout(Position{ 0, column });
		return m_doc->GetCaretStatus(p).charCode;
	};
	const Text ivs = codeAt(0);
	EXPECT_NE(Text::npos, ivs.find(u"845B")) << "异体字：基底字和选择符一起显示";
	EXPECT_NE(Text::npos, ivs.find(u','));
	EXPECT_EQ(u"U+0061", codeAt(3));
	EXPECT_EQ(u"U+1F600", codeAt(4));
	EXPECT_EQ(u"U+0062", codeAt(6));
	EXPECT_EQ(u"U+845B", codeAt(7)) << "后面只有换行符：不是异体字";
	// 文档的最后两个字（后面没有字了）
	const LayoutPosition last = m_doc->LogicToLayout(Position{ 1, 0 });
	EXPECT_EQ(u"U+0063", m_doc->GetCaretStatus(last).charCode);
	EXPECT_EQ(u"U+0064", m_doc->GetCaretStatus(LayoutPosition{ last.line, last.x + m_doc->CharWidth() }).charCode);
}

/*!
	性能第 8 步：CPoolResource::CBulkScope（排版的并行处理里每个线程成批地取）。
	取到的地址互不相同、可以写；出了范围多取的还给池子（下次从池子里取到的是还回来的）；
	范围以外、别的池子不受影响
*/
TEST(MacPoolResourceTest, BulkScopeGivesDistinctNodesAndReturnsTheRest)
{
	struct Item { std::uint64_t a[5]; };
	CPoolResource<Item> pool, other;
	std::pmr::memory_resource& res = pool;
	std::pmr::memory_resource& otherRes = other;
	std::set<void*> all;
	// 范围以外
	for (int i = 0; i < 10; i++) EXPECT_TRUE(all.insert(res.allocate(sizeof(Item), alignof(Item))).second);
	// 8 个线程，各取 5000 个（跨过很多个块）
	std::vector<std::vector<void*>> taken(8);
	{
		std::vector<std::thread> threads;
		for (int t = 0; t < 8; t++) {
			threads.emplace_back([&, t] {
				CPoolResource<Item>::CBulkScope scope(pool);
				for (int i = 0; i < 5000 + t; i++) {
					auto* p = static_cast<Item*>(res.allocate(sizeof(Item), alignof(Item)));
					for (auto& v : p->a) v = static_cast<std::uint64_t>(t) * 1000000 + i;
					taken[t].push_back(p);
					// 别的池子不走这个范围
					if (i == 3) otherRes.deallocate(otherRes.allocate(sizeof(Item), alignof(Item)), sizeof(Item), alignof(Item));
					// 中途还回去再取
					if (i % 97 == 0) {
						res.deallocate(p, sizeof(Item), alignof(Item));
						taken[t].pop_back();
					}
				}
			});
		}
		for (auto& th : threads) th.join();
	}
	for (int t = 0; t < 8; t++) {
		for (void* p : taken[t]) {
			EXPECT_TRUE(all.insert(p).second) << "同一个地址给了两次";
			EXPECT_EQ(static_cast<std::uint64_t>(t), static_cast<Item*>(p)->a[4] / 1000000);
		}
	}
	// 出了范围：多取的（每个线程最多 127 个）还给了池子，接下来取到的不和正在用的重复
	std::set<void*> later;
	for (int i = 0; i < 2000; i++) {
		void* p = res.allocate(sizeof(Item), alignof(Item));
		EXPECT_TRUE(all.count(p) == 0);
		EXPECT_TRUE(later.insert(p).second);
	}
	// 嵌套（同一个线程）：里面的范围结束后外面的照常
	{
		CPoolResource<Item>::CBulkScope outer(pool);
		void* a = res.allocate(sizeof(Item), alignof(Item));
		{
			CPoolResource<Item>::CBulkScope inner(other);
			void* b = res.allocate(sizeof(Item), alignof(Item));
			void* c = otherRes.allocate(sizeof(Item), alignof(Item));
			EXPECT_NE(a, b);
			EXPECT_NE(b, c);
			EXPECT_TRUE(all.count(b) == 0 && later.count(b) == 0);
		}
		void* d = res.allocate(sizeof(Item), alignof(Item));
		EXPECT_NE(a, d);
		EXPECT_TRUE(all.count(d) == 0 && later.count(d) == 0);
	}
}

// 第 4 次全面重测の補测（P0192 タイプ別 スクリーン「折り返し行インデント」）：原版 CLayoutMgr::SetLayoutInfo の m_nIndentLayout
// 0 なし（getIndentOffset_Normal）、1 tx2x（getIndentOffset_Tx2x：前の行の最後の TAB の後ろ）、2 論理行先頭（getIndentOffset_LeftSpace：行頭の空白の後ろ）
TEST_F(MacLayoutTest, WrapIndentFollowsIndentLayout)
{
	const auto indents = [&](const Text& text) {
		SetText(text);
		std::vector<std::int32_t> v;
		for (std::int32_t i = 0; i < m_doc->LayoutLineCount(); i++) v.push_back(m_doc->GetLayoutLine(i).indent);
		return v;
	};
	m_type.m_nIndentLayout = 0;
	ApplyType();
	EXPECT_EQ(0, indents(u"a\tbcdefghijkl")[1]);
	EXPECT_EQ(0, indents(u"  abcdefghijklmn")[1]);

	m_type.m_nIndentLayout = 1;
	ApplyType();
	EXPECT_EQ(4 * kHan, indents(u"a\tbcdefghijkl")[1]) << "TAB の後ろ（4 桁）";
	EXPECT_EQ(0, indents(u"  abcdefghijklmn")[1]) << "TAB がなければ字下げしない";

	m_type.m_nIndentLayout = 2;
	ApplyType();
	EXPECT_EQ(2 * kHan, indents(u"  abcdefghijklmn")[1]) << "行頭の空白の後ろ（2 桁）";
	EXPECT_EQ(0, indents(u"a\tbcdefghijkl")[1]) << "行頭に空白がなければ字下げしない";
}
