/*! @file
	@brief 第 56 步：单词・行单位的编辑、ソート、トリム、マージ 的测试

	原版 CViewCommander_Edit_word_line.cpp・CViewCommander_Edit_advanced.cpp、CEditView::ConvSelectedArea 在核心库里的移植：
	- 行の二重化（Command_DUPLICATELINE）
	- 左(先頭)・右(末尾)の空白を削除（Command_TRIM → ConvSelectedArea → CConvert_Trim）：普通选择、矩形选择
	- 選択行の昇順・降順ソート（Command_SORT）：普通选择、矩形选择（矩形的范围是键）
	- 選択行のマージ（Command_MERGE）
	每个处理都是撤销的一步。字符宽度是测试用的（半角 8 点），TAB 幅 4。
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
constexpr FunctionCode kLTrim = 30280;	//!< F_LTRIM
constexpr FunctionCode kRTrim = 30281;	//!< F_RTRIM

class MacLineEditTest : public ::testing::Test {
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
	//! 撤销一次就回到 expected。重做一次回到操作后的文字，再撤销一次又回到 expected（撤销・重做都是一步）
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
// 行の二重化
// ---------------------------------------------------------------------------

TEST_F(MacLineEditTest, DuplicateLineInsertsTheLineAbove)
{
	SetText(u"abc\r\ndef");
	Position caret;
	ASSERT_TRUE(m_doc->DuplicateLayoutLine(LayoutPosition{ 0, X(2) }, &caret));
	EXPECT_EQ(u"abc\r\nabc\r\ndef", m_doc->GetText());
	EXPECT_EQ((Position{ 1, 2 }), caret);	// 次の行の同じ桁
	UndoOnce(u"abc\r\ndef");
}

TEST_F(MacLineEditTest, DuplicateLastLineWithoutEolAddsNewLineCode)
{
	SetText(u"abc\r\ndef");
	m_doc->SetNewLineEol(Eol::LF);
	Position caret;
	ASSERT_TRUE(m_doc->DuplicateLayoutLine(LayoutPosition{ 1, X(3) }, &caret));
	// 改行のない最後の行：入力改行コードを付けて前に入れる
	EXPECT_EQ(u"abc\r\ndef\ndef", m_doc->GetText());
	EXPECT_EQ((Position{ 2, 3 }), caret);
	UndoOnce(u"abc\r\ndef");
}

TEST_F(MacLineEditTest, DuplicateKeepsTheLinesOwnEol)
{
	SetText(u"a\nb\r");
	ASSERT_TRUE(m_doc->DuplicateLayoutLine(LayoutPosition{ 0, 0 }));
	EXPECT_EQ(u"a\na\nb\r", m_doc->GetText());
}

TEST_F(MacLineEditTest, DuplicateEofLineFails)
{
	SetText(u"abc\r\n");
	EXPECT_FALSE(m_doc->DuplicateLayoutLine(LayoutPosition{ 1, 0 }));
	EXPECT_EQ(u"abc\r\n", m_doc->GetText());
	EXPECT_FALSE(m_doc->DuplicateLayoutLine(LayoutPosition{ -1, 0 }));
}

TEST_F(MacLineEditTest, DuplicateWrappedRowDuplicatesOnlyThatRow)
{
	m_type.m_nTextWrapMethod = WRAP_SETTING_WIDTH;
	m_type.m_nMaxLineKetas = CKetaXInt(10);
	ApplyType();
	SetText(u"0123456789abcd\r\nxyz");
	// 最初の排版行（折り返し、改行なし）：改行を付けずにその前に入れる
	Position caret;
	ASSERT_TRUE(m_doc->DuplicateLayoutLine(LayoutPosition{ 0, X(1) }, &caret));
	EXPECT_EQ(u"01234567890123456789abcd\r\nxyz", m_doc->GetText());
	UndoOnce(u"0123456789abcd\r\nxyz");
	// 折り返しの続きの排版行 "abcd\r\n"（論理行の改行はこの排版行にある）：その行の先頭に入れる
	ASSERT_TRUE(m_doc->DuplicateLayoutLine(LayoutPosition{ 1, X(1) }, &caret));
	EXPECT_EQ(u"0123456789abcd\r\nabcd\r\nxyz", m_doc->GetText());
	EXPECT_EQ((Position{ 1, 1 }), caret);
}

// ---------------------------------------------------------------------------
// TRIM（ConvSelectedArea）
// ---------------------------------------------------------------------------

TEST_F(MacLineEditTest, LTrimRange)
{
	SetText(u"  a b  \r\n\t　x \r\n   \r\nend");
	const Position end = m_doc->ConvertRange(Range{ Position{ 0, 0 }, Position{ 3, 0 } }, kLTrim);
	// 半角空白・TAB・全角空白（IsBlank）を行頭から消す。空白だけの行は空になる
	EXPECT_EQ(u"a b  \r\nx \r\n\r\nend", m_doc->GetText());
	EXPECT_EQ((Position{ 3, 0 }), end);
	UndoOnce(u"  a b  \r\n\t　x \r\n   \r\nend");
}

TEST_F(MacLineEditTest, RTrimRange)
{
	SetText(u"  a b  \r\n\t　x 　\t\r\n   \r\nend  ");
	const Position end = m_doc->ConvertRange(Range{ Position{ 0, 0 }, m_doc->EndPosition() }, kRTrim);
	EXPECT_EQ(u"  a b\r\n\t　x\r\n\r\nend", m_doc->GetText());
	EXPECT_EQ((Position{ 3, 3 }), end);
	UndoOnce(u"  a b  \r\n\t　x 　\t\r\n   \r\nend  ");
}

TEST_F(MacLineEditTest, TrimPartOfLine)
{
	// 選択範囲の部分だけが対象（行の途中から）
	SetText(u"ab   cd  ");
	EXPECT_EQ((Position{ 0, 4 }), m_doc->ConvertRange(Range{ Position{ 0, 2 }, Position{ 0, 7 } }, kLTrim));
	EXPECT_EQ(u"abcd  ", m_doc->GetText());
}

TEST_F(MacLineEditTest, TrimBox)
{
	SetText(u"x  ab  y\r\nx   c   y\r\nx\r\nx d     y");
	// 桁 1～6 の矩形：各行のその部分（"  ab "・"   c "・" d   "）の先頭の空白を消す
	const Position caret = m_doc->ConvertBox(BoxRange{ 0, 3, X(1), X(6) }, kLTrim);
	EXPECT_EQ(u"xab  y\r\nxc   y\r\nx\r\nxd     y", m_doc->GetText());
	EXPECT_EQ((Position{ 0, 1 }), caret);	// 矩形の左上
	UndoOnce(u"x  ab  y\r\nx   c   y\r\nx\r\nx d     y");
	m_doc->ConvertBox(BoxRange{ 0, 3, X(1), X(6) }, kRTrim);
	EXPECT_EQ(u"x  ab y\r\nx   c  y\r\nx\r\nx d  y", m_doc->GetText());
}

// ---------------------------------------------------------------------------
// ソート
// ---------------------------------------------------------------------------

TEST_F(MacLineEditTest, SortAscendingAndDescending)
{
	SetText(u"c\r\na\r\nb\r\nz");
	auto block = m_doc->SortLines(Range{ Position{ 0, 0 }, Position{ 3, 0 } }, true);
	ASSERT_TRUE(block);
	EXPECT_EQ(0, block->fromLine);
	EXPECT_EQ(3, block->toLine);
	EXPECT_EQ(u"a\r\nb\r\nc\r\nz", m_doc->GetText());
	UndoOnce(u"c\r\na\r\nb\r\nz");
	// 終点が行の途中：その行も入れる
	block = m_doc->SortLines(Range{ Position{ 0, 1 }, Position{ 2, 1 } }, false);
	ASSERT_TRUE(block);
	EXPECT_EQ(3, block->toLine);
	EXPECT_EQ(u"c\r\nb\r\na\r\nz", m_doc->GetText());
}

TEST_F(MacLineEditTest, SortExcludesLastLineWithoutEol)
{
	SetText(u"c\r\nb\r\na");
	// 改行のない最終行はソートの対象外（原版の仕様）
	const auto block = m_doc->SortLines(Range{ Position{ 0, 0 }, m_doc->EndPosition() }, true);
	ASSERT_TRUE(block);
	EXPECT_EQ(2, block->toLine);
	EXPECT_EQ(u"b\r\nc\r\na", m_doc->GetText());
}

TEST_F(MacLineEditTest, SortComparesWholeLineWithEolAsUtf16)
{
	// 改行を含めて比べる："ab\r\n" < "abc\r\n"（CR が c より小さい）。全角は後ろ。大文字が先
	SetText(u"abc\r\nab\r\nあ\r\nB\r\nb\r\n");
	ASSERT_TRUE(m_doc->SortLines(Range{ Position{ 0, 0 }, Position{ 5, 0 } }, true));
	EXPECT_EQ(u"B\r\nab\r\nabc\r\nb\r\nあ\r\n", m_doc->GetText());
}

TEST_F(MacLineEditTest, SortIsStable)
{
	// 改行コードが違う同じ文字の行："a\n" < "a\r\n"（LF < CR）。同じ行の順は変わらない
	SetText(u"a\r\nb\na\n");
	ASSERT_TRUE(m_doc->SortLines(Range{ Position{ 0, 0 }, Position{ 3, 0 } }, true));
	EXPECT_EQ(u"a\na\r\nb\n", m_doc->GetText());
}

TEST_F(MacLineEditTest, SortOneLineSelectionDoesNothing)
{
	SetText(u"b\r\na");
	// 改行のない最終行の中だけ：行選択されてない
	EXPECT_FALSE(m_doc->SortLines(Range{ Position{ 1, 0 }, Position{ 1, 1 } }, true));
	// 終点が行頭：その行は入らない
	EXPECT_FALSE(m_doc->SortLines(Range{ Position{ 0, 0 }, Position{ 0, 0 } }, true));
	EXPECT_EQ(u"b\r\na", m_doc->GetText());
}

TEST_F(MacLineEditTest, SortBoxUsesTheColumnsAsKey)
{
	SetText(u"x3 c\r\ny1 a\r\nz2 b");
	// 桁 1～2 の矩形：キーは "3"・"1"・"2"。最終行の改行の扱い（付けてソートし、最後の行から取る）
	const auto block = m_doc->SortBoxLines(BoxRange{ 0, 2, X(1), X(2) }, true);
	ASSERT_TRUE(block);
	EXPECT_EQ(0, block->fromLine);
	EXPECT_EQ(3, block->toLine);
	EXPECT_EQ(u"y1 a\r\nz2 b\r\nx3 c", m_doc->GetText());
	UndoOnce(u"x3 c\r\ny1 a\r\nz2 b");
	// 降順
	ASSERT_TRUE(m_doc->SortBoxLines(BoxRange{ 0, 2, X(3), X(4) }, false));
	EXPECT_EQ(u"x3 c\r\nz2 b\r\ny1 a", m_doc->GetText());
}

TEST_F(MacLineEditTest, SortBoxZeroWidthUsesToLineEnd)
{
	SetText(u"ab\r\naa\r\nb\r\n");
	// 幅 0 の矩形：右端は折り返し桁。桁 1 から行末までがキー（"b"・"a"・""）
	ASSERT_TRUE(m_doc->SortBoxLines(BoxRange{ 0, 2, X(1), X(1) }, true));
	EXPECT_EQ(u"b\r\naa\r\nab\r\n", m_doc->GetText());
}

TEST_F(MacLineEditTest, SortBoxBelowEofDoesNotCrash)
{
	SetText(u"b\r\na\r\n");
	ASSERT_TRUE(m_doc->SortBoxLines(BoxRange{ 0, 5, 0, X(1) }, true));
	EXPECT_EQ(u"a\r\nb\r\n", m_doc->GetText());
}

// ---------------------------------------------------------------------------
// マージ
// ---------------------------------------------------------------------------

TEST_F(MacLineEditTest, MergeConsecutiveSameLines)
{
	SetText(u"a\r\na\r\nb\r\nb\r\nb\r\na\r\nc");
	const auto block = m_doc->MergeLines(Range{ Position{ 0, 0 }, Position{ 6, 0 } });
	ASSERT_TRUE(block);
	EXPECT_EQ(3, block->removed);
	EXPECT_EQ(0, block->fromLine);
	EXPECT_EQ(3, block->toLine);
	EXPECT_EQ(u"a\r\nb\r\na\r\nc", m_doc->GetText());
	UndoOnce(u"a\r\na\r\nb\r\nb\r\nb\r\na\r\nc");
}

TEST_F(MacLineEditTest, MergeComparesEolToo)
{
	SetText(u"a\r\na\na\n");
	const auto block = m_doc->MergeLines(Range{ Position{ 0, 0 }, Position{ 3, 0 } });
	ASSERT_TRUE(block);
	EXPECT_EQ(1, block->removed);
	EXPECT_EQ(u"a\r\na\n", m_doc->GetText());
}

TEST_F(MacLineEditTest, MergeWithoutSameLinesChangesNothing)
{
	SetText(u"a\r\nb\r\na\r\n");
	const auto block = m_doc->MergeLines(Range{ Position{ 0, 0 }, Position{ 3, 0 } });
	ASSERT_TRUE(block);
	EXPECT_EQ(0, block->removed);
	EXPECT_EQ(3, block->toLine);
	EXPECT_EQ(u"a\r\nb\r\na\r\n", m_doc->GetText());
	// 1 行だけ：何もしない
	EXPECT_FALSE(m_doc->MergeLines(Range{ Position{ 1, 0 }, Position{ 1, 0 } }));
}
