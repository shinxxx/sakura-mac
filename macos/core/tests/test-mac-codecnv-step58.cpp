/*! @file
	@brief 第 58 步：コード変換（選択範囲）と Base64・uudecode の测试

	原版 CViewCommander_Convert.cpp の Command_CODECNV_* は CEditView::ConvSelectedArea（核心库 Document::ConvertRange・ConvertBox）、
	Command_BASE64DECODE・Command_UUDECODE は CDecode_Base64Decode・CDecode_UuDecode（核心库 Base64Decode・UuDecode）。
	- 11 のコード変換（期待値は原版 tests1 の ConvTest と同じ文字。Mac の CP_ACP は UTF-8 だが、原版と同じく SJIS で変換する）
	- 変換は撤销の一步
	- デコードの結果とファイル名、失敗（原版 tests1 の test-cdecode.cpp と同じ例）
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

// 功能编号（Funccode_x.hsrc）
constexpr FunctionCode kAuto2Sjis = 30850, kEmail = 30851, kEuc2Sjis = 30852, kUnicode2Sjis = 30853;
constexpr FunctionCode kUtf82Sjis = 30854, kUtf72Sjis = 30855, kUnicodeBe2Sjis = 30856;
constexpr FunctionCode kSjis2Jis = 30860, kSjis2Euc = 30861, kSjis2Utf8 = 30862, kSjis2Utf7 = 30863;

class MacCodeConvertTest : public ::testing::Test {
protected:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		SetLayoutFont(u"TestMono", kFontSize);
		ASSERT_TRUE(CDocTypeManager().GetTypeConfig(CTypeConfig(0), m_type));
		m_type.m_nTextWrapMethod = WRAP_NO_TEXT_WRAP;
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

} // namespace

TEST_F(MacCodeConvertTest, ToSjis)
{
	EXPECT_EQ(u"化けラッタ!!", ConvertAll(u"\x1b$B2=$1%i%C%?\x1b(B!!", kEmail));
	EXPECT_EQ(u"化けラッタ!!", ConvertAll(u"ｲｽ､ｱ･鬣ﾃ･ｿ!!", kEuc2Sjis));
	EXPECT_EQ(u"化けラッタ!!", ConvertAll(u"+UxYwUTDpMMMwvwAhACE-", kUtf72Sjis));
	EXPECT_EQ(u"化けラッタ!!", ConvertAll(u"化けラッタ!!", kAuto2Sjis));
	EXPECT_EQ(u"化けラッタ!!", ConvertAll(u"\x1b$B2=$1%i%C%?\x1b(B!!", kAuto2Sjis));
	EXPECT_EQ(u"化けラッタ!!", ConvertAll(u"ｲｽ､ｱ･鬣ﾃ･ｿ!!", kAuto2Sjis));
	// 原版 tests1 でも「機能しないため、呼出確認のみ」：空は空
	EXPECT_EQ(u"", ConvertAll(u"", kUnicode2Sjis));
	EXPECT_EQ(u"", ConvertAll(u"", kUnicodeBe2Sjis));
	EXPECT_EQ(u"", ConvertAll(u"", kUtf82Sjis));
}

TEST_F(MacCodeConvertTest, FromSjis)
{
	EXPECT_EQ(u"\x1b$B2=$1%i%C%?\x1b(B!!", ConvertAll(u"化けラッタ!!", kSjis2Jis));
	EXPECT_EQ(u"ｲｽ､ｱ･鬣ﾃ･ｿ!!", ConvertAll(u"化けラッタ!!", kSjis2Euc));
	EXPECT_EQ(u"+UxYwUTDpMMMwvwAhACE-", ConvertAll(u"化けラッタ!!", kSjis2Utf7));
	EXPECT_EQ(u"", ConvertAll(u"", kSjis2Utf8));
}

TEST_F(MacCodeConvertTest, RoundTripIsOneUndoEach)
{
	SetText(u"a化け\r\nb");
	m_doc->ConvertRange(Range{ Position{}, m_doc->EndPosition() }, kSjis2Euc);
	EXPECT_EQ(u"aｲｽ､ｱ\r\nb", m_doc->GetText());
	UndoOnce(u"a化け\r\nb");
	m_doc->ConvertRange(Range{ Position{}, m_doc->EndPosition() }, kSjis2Utf7);
	m_doc->ConvertRange(Range{ Position{}, m_doc->EndPosition() }, kUtf72Sjis);
	EXPECT_EQ(u"a化け\r\nb", m_doc->GetText());
}

// ---------------------------------------------------------------------------
// Base64・uudecode（原版 tests1 の test-cdecode.cpp と同じ例）
// ---------------------------------------------------------------------------

TEST(MacDecodeTest, Base64)
{
	EXPECT_EQ(std::optional<std::string>(""), Base64Decode(u""));
	EXPECT_EQ(std::optional<std::string>("s"), Base64Decode(u"cw=="));
	EXPECT_EQ(std::optional<std::string>("sakura"), Base64Decode(u"c2FrdXJh"));
	EXPECT_EQ(std::optional<std::string>("saku"), Base64Decode(u"c2Fr \t dQ=="));	// 空白は無視
	EXPECT_EQ(std::optional<std::string>("saku"), Base64Decode(u"c2Fr\r\ndQ=="));	// 改行も
	EXPECT_EQ(std::nullopt, Base64Decode(u"c2Fr?dQ=="));	// 異常な文字
	// バイナリ（0 も 0x80 以上も）
	const auto binary = Base64Decode(u"AP+AAQ==");
	ASSERT_TRUE(binary.has_value());
	EXPECT_EQ(std::string("\x00\xff\x80\x01", 4), *binary);
}

TEST(MacDecodeTest, UuDecode)
{
	auto r = UuDecode(u"begin 666 test\r\n&<V%K=7)A\r\n \r\nend\r\n");
	ASSERT_TRUE(r.has_value());
	EXPECT_EQ("sakura", r->data);
	EXPECT_EQ(u"test", r->fileName);
	r = UuDecode(u"  begin 644 a b.txt\r\n!<P  \r\n \r\nend\r\n");
	ASSERT_TRUE(r.has_value());
	EXPECT_EQ("s", r->data);
	EXPECT_EQ(u"a", r->fileName);	// 原版 CheckUUHeader：ファイル名は空白で区切られる（空白を含む名前は最初の語だけ）
	EXPECT_EQ(std::nullopt, UuDecode(u""));
	EXPECT_EQ(std::nullopt, UuDecode(u"begin 666 test\n!<P  \n \nend\n"));	// 改行が CRLF でない
	EXPECT_EQ(std::nullopt, UuDecode(u"begin 666 test\r\n!<P  \r\n \r\nen"));	// end がない
}
