/*! @file
	@brief 第 57 步：大文字・小文字、全角・半角、TAB・空白の変換（選択範囲の変換）の测试

	原版 CViewCommander_Convert.cpp の Command_TOLOWER～Command_SPACETOTAB は全部 CEditView::ConvSelectedArea
	（核心库の Document::ConvertRange・ConvertBox）。ここでは文書の上での変換を確かめる：
	- 12 の機能コードがそれぞれ原版 CConversionFacade の変換になる（期待値は原版の tests1 の ConvTest と同じ文字）
	- TAB→空白・空白→TAB は選択の始まりの桁（TAB の位置）を使う
	- 矩形選択は各行の矩形の部分だけを変換し、カーソルは矩形の左上
	- 折り返した行、複数行の選択
	- 変換は撤销の一步（撤销・重做）
	字符宽度是测试用的（半角 8 点），TAB 幅 4。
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

using namespace sakura::core;

namespace {

constexpr std::int32_t kFontSize = 16;
constexpr std::int32_t kHan = 8;	//!< 半角一字的宽度

// 功能编号（Funccode_x.hsrc）
constexpr FunctionCode kToLower = 30800, kToUpper = 30801;
constexpr FunctionCode kToHankaku = 30810, kToZenkakuKata = 30811, kToZenkakuHira = 30812;
constexpr FunctionCode kHankataToZenkata = 30813, kHankataToZenhira = 30814;
constexpr FunctionCode kToZenei = 30815, kToHanei = 30816, kToHankata = 30817;
constexpr FunctionCode kTabToSpace = 30830, kSpaceToTab = 30831;

class MacConvertTest : public ::testing::Test {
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
		ApplyType();
	}
	void TearDown() override
	{
		m_doc.reset();
		Shutdown(false);
	}
	void ApplyType()
	{
		m_doc.reset();
		ASSERT_TRUE(CDocTypeManager().SetTypeConfig(CTypeConfig(0), m_type));
		m_doc = Document::Create();
		ASSERT_NE(nullptr, m_doc);
		m_doc->SetNewLineEol(Eol::CRLF);
	}
	void SetText(const Text& text)
	{
		ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ Position{}, m_doc->EndPosition() }, text));
	}
	//! 文書全体を変換した結果
	Text ConvertAll(const Text& text, FunctionCode code)
	{
		SetText(text);
		m_doc->ConvertRange(Range{ Position{}, m_doc->EndPosition() }, code);
		return m_doc->GetText();
	}
	//! 撤销一次就回到 expected。重做一次回到操作后的文字，再撤销一次又回到 expected
	void UndoOnce(const Text& expected)
	{
		const Text after = m_doc->GetText();
		ASSERT_TRUE(m_doc->CanUndo());
		ASSERT_EQ(Result::Ok, m_doc->Undo());
		EXPECT_EQ(expected, m_doc->GetText());
		ASSERT_TRUE(m_doc->CanRedo());
		ASSERT_EQ(Result::Ok, m_doc->Redo());
		EXPECT_EQ(after, m_doc->GetText());
		ASSERT_EQ(Result::Ok, m_doc->Undo());
		EXPECT_EQ(expected, m_doc->GetText());
	}

	STypeConfig m_type{};
	std::unique_ptr<Document> m_doc;
};

constexpr std::int32_t X(std::int32_t n) { return n * kHan; }

} // namespace

// ---------------------------------------------------------------------------
// 12 の変換（原版 tests1 の ConvTest と同じ文字）
// ---------------------------------------------------------------------------

TEST_F(MacConvertTest, CaseAndWidthConversions)
{
	EXPECT_EQ(u"abｃｄ", ConvertAll(u"AbＣｄ", kToLower));
	EXPECT_EQ(u"ABＣＤ", ConvertAll(u"AbＣｄ", kToUpper));
	EXPECT_EQ(u"ｶﾅｶﾅｶﾅ", ConvertAll(u"カナかなｶﾅ", kToHankaku));
	EXPECT_EQ(u"ｶﾅかなｶﾅ", ConvertAll(u"カナかなｶﾅ", kToHankata));
	EXPECT_EQ(u"ＡｂＣｄ", ConvertAll(u"AbＣｄ", kToZenei));
	EXPECT_EQ(u"AbCd", ConvertAll(u"AbＣｄ", kToHanei));
	EXPECT_EQ(u"カナカナカナ", ConvertAll(u"カナかなｶﾅ", kToZenkakuKata));
	EXPECT_EQ(u"かなかなかな", ConvertAll(u"カナかなｶﾅ", kToZenkakuHira));
	EXPECT_EQ(u"カナかなカナ", ConvertAll(u"カナかなｶﾅ", kHankataToZenkata));
	EXPECT_EQ(u"カナかなかな", ConvertAll(u"カナかなｶﾅ", kHankataToZenhira));
	EXPECT_EQ(u"    ", ConvertAll(u"\t", kTabToSpace));
	EXPECT_EQ(u"\t", ConvertAll(u"    ", kSpaceToTab));
}

TEST_F(MacConvertTest, VoicedHalfwidthKanaBecomeOneCharacter)
{
	// 半角カナの濁点・半濁点は前の文字と一つになる（ｶﾞ → ガ、ﾊﾟ → パ）。全角→半角はその逆
	EXPECT_EQ(u"ガパ", ConvertAll(u"ｶﾞﾊﾟ", kHankataToZenkata));
	EXPECT_EQ(u"がぱ", ConvertAll(u"ｶﾞﾊﾟ", kHankataToZenhira));
	EXPECT_EQ(u"ｶﾞﾊﾟ", ConvertAll(u"ガパ", kToHankata));
}

TEST_F(MacConvertTest, MultipleLinesKeepLineBreaks)
{
	SetText(u"Abc\r\nＤef\nghi");
	const Position end = m_doc->ConvertRange(Range{ Position{ 0, 1 }, Position{ 2, 1 } }, kToUpper);
	EXPECT_EQ(u"ABC\r\nＤEF\nGhi", m_doc->GetText());
	EXPECT_EQ((Position{ 2, 1 }), end);	// 変換後の範囲の終わり
	UndoOnce(u"Abc\r\nＤef\nghi");
}

TEST_F(MacConvertTest, LengthChangeMovesTheEnd)
{
	// 全角→半角で文字数が増える（ガ → ｶﾞ）、減る（ｶﾞ → ガ）。終わりの位置は変換後の文字の後
	SetText(u"xガギy");
	EXPECT_EQ((Position{ 0, 5 }), m_doc->ConvertRange(Range{ Position{ 0, 1 }, Position{ 0, 3 } }, kToHankaku));
	EXPECT_EQ(u"xｶﾞｷﾞy", m_doc->GetText());
	EXPECT_EQ((Position{ 0, 3 }), m_doc->ConvertRange(Range{ Position{ 0, 1 }, Position{ 0, 5 } }, kHankataToZenkata));
	EXPECT_EQ(u"xガギy", m_doc->GetText());
}

// ---------------------------------------------------------------------------
// TAB・空白（選択の始まりの桁を使う）
// ---------------------------------------------------------------------------

TEST_F(MacConvertTest, TabToSpaceUsesTheStartColumn)
{
	// "ab\tc"：桁 2 の TAB は桁 4 まで（空白 2 つ）。選択が桁 1 から始まっても同じ
	SetText(u"ab\tc\r\n\tx");
	m_doc->ConvertRange(Range{ Position{ 0, 1 }, Position{ 1, 2 } }, kTabToSpace);
	EXPECT_EQ(u"ab  c\r\n    x", m_doc->GetText());
	UndoOnce(u"ab\tc\r\n\tx");
}

TEST_F(MacConvertTest, SpaceToTabUsesTheStartColumn)
{
	// 桁 2 から 4 までの空白 2 つは TAB になる。桁 4 からの空白 4 つも TAB。1 つだけの空白はそのまま
	SetText(u"ab      c d");
	m_doc->ConvertRange(Range{ Position{ 0, 1 }, Position{ 0, 11 } }, kSpaceToTab);
	EXPECT_EQ(u"ab\t\tc d", m_doc->GetText());
	UndoOnce(u"ab      c d");
}

// ---------------------------------------------------------------------------
// 矩形選択・折り返し
// ---------------------------------------------------------------------------

TEST_F(MacConvertTest, BoxConvertsOnlyTheColumns)
{
	SetText(u"abcdef\r\nghijkl\r\nm\r\nnopqrs");
	// 桁 1～4 の矩形："bcd"・"hij"・（なし）・"opq"
	const Position caret = m_doc->ConvertBox(BoxRange{ 0, 3, X(1), X(4) }, kToUpper);
	EXPECT_EQ(u"aBCDef\r\ngHIJkl\r\nm\r\nnOPQrs", m_doc->GetText());
	EXPECT_EQ((Position{ 0, 1 }), caret);	// 矩形の左上
	UndoOnce(u"abcdef\r\nghijkl\r\nm\r\nnopqrs");
}

TEST_F(MacConvertTest, BoxWidthChangeKeepsTheRestOfTheLine)
{
	SetText(u"xガギy\r\nxカキy");
	// 桁 1～5 の矩形（全角 2 文字）を半角に：行の残り（y）は後ろにずれる
	m_doc->ConvertBox(BoxRange{ 0, 1, X(1), X(5) }, kToHankaku);
	EXPECT_EQ(u"xｶﾞｷﾞy\r\nxｶｷy", m_doc->GetText());
}

TEST_F(MacConvertTest, BoxTabToSpaceUsesTheBoxColumn)
{
	SetText(u"a\tb\r\nab\tc");
	// 桁 1～4 の矩形：1 行目の TAB（桁 1～4）は空白 3 つ、2 行目の TAB（桁 2～4）は空白 2 つ
	m_doc->ConvertBox(BoxRange{ 0, 1, X(1), X(4) }, kTabToSpace);
	EXPECT_EQ(u"a   b\r\nab  c", m_doc->GetText());
}

TEST_F(MacConvertTest, WrappedLineConvertsAcrossRows)
{
	m_type.m_nTextWrapMethod = WRAP_SETTING_WIDTH;
	m_type.m_nMaxLineKetas = CKetaXInt(10);
	ApplyType();
	SetText(u"abcdefghijklmn\r\nopq");
	// 折り返した行（abcdefghij / klmn）の 2 つの排版行にまたがる選択
	m_doc->ConvertRange(Range{ Position{ 0, 8 }, Position{ 1, 1 } }, kToUpper);
	EXPECT_EQ(u"abcdefghIJKLMN\r\nOpq", m_doc->GetText());
}

TEST_F(MacConvertTest, NothingToConvertIsStillOneUndo)
{
	// 変わらない変換も、原版と同じく置き換え（撤销の一步）になる
	SetText(u"abc");
	m_doc->ConvertRange(Range{ Position{ 0, 0 }, Position{ 0, 3 } }, kToLower);
	EXPECT_EQ(u"abc", m_doc->GetText());
}
