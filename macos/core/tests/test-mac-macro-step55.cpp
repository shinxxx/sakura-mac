/*! @file
	@brief 宏用的小命令（计划第 55 步）の核心库の部分の测试

	- PutFile（原版 Command_PUTFILE）：全体・選択範囲、文字コード、BOM、空の選択範囲はファイルを作らない、ファイル名・変更は変わらない
	- ReadFileForInsert（原版 Command_INSFILE の読み込み）：文字コード指定、AutoDetect は文書の文字コード、開けないとき
	- GetLineAttributes（原版 GetLineAttribute）、InsertSpace（ChangeInsertSpace）
	- StrWidth・StrLayoutLength（GetStrWidth・GetStrLayoutLength）、TypeIndexOfExtension（IsCurTypeExt・IsSameTypeExt）
	- FunctionForMouse（中ボタン = オートスクロール）、SelectionInfoMessage（PrintSelectionInfoMsg と SelectCountMode）
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "sakura_core/SakuraCore.h"

#include <gtest/gtest.h>

#include <filesystem>
#include <fstream>
#include <iterator>
#include <string>

using namespace sakura::core;

namespace {

class MacMacroStep55Test : public ::testing::Test {
protected:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		m_dir = std::filesystem::temp_directory_path() / (std::string("sakura-mac-step55-") + ::testing::UnitTest::GetInstance()->current_test_info()->name());
		std::filesystem::remove_all(m_dir);
		std::filesystem::create_directories(m_dir);
		m_doc = Document::Create();
		ASSERT_TRUE(m_doc);
	}
	void TearDown() override
	{
		m_doc.reset();
		std::filesystem::remove_all(m_dir);
		Shutdown(false);
	}
	Text PathOf(const std::string& name) const
	{
		const auto s = (m_dir / name).u8string();
		return Text(s.begin(), s.end());	// ASCII だけ
	}
	std::string Bytes(const std::string& name) const
	{
		std::ifstream in(m_dir / name, std::ios::binary);
		return std::string(std::istreambuf_iterator<char>(in), {});
	}
	void WriteBytes(const std::string& name, const std::string& bytes) const
	{
		std::ofstream(m_dir / name, std::ios::binary) << bytes;
	}
	void Load(const Text& text)
	{
		ASSERT_EQ(Result::Ok, m_doc->Insert(Position{ 0, 0 }, text));
	}
	LayoutPosition L(std::int32_t line, std::int32_t column) const
	{
		return m_doc->LogicToLayout(Position{ line, column });
	}
	std::filesystem::path m_dir;
	std::unique_ptr<Document> m_doc;
};

// 「あい」の Shift_JIS・UTF-8
const std::string kAiSjis = "\x82\xA0\x82\xA2";
const std::string kAiUtf8 = "\xE3\x81\x82\xE3\x81\x84";

TEST_F(MacMacroStep55Test, PutFileWholeDocument)
{
	Load(u"abc\r\nあい\nxyz");
	m_doc->SetEncoding(encoding::UTF8, false);
	EXPECT_EQ(Result::Ok, m_doc->PutFile(PathOf("sjis.txt"), encoding::SJIS));
	EXPECT_EQ("abc\r\n" + kAiSjis + "\nxyz", Bytes("sjis.txt"));	// 改行コードは変換しない
	// AutoDetect は文書の文字コード。BOM は文書の BOM
	EXPECT_EQ(Result::Ok, m_doc->PutFile(PathOf("auto.txt"), encoding::AutoDetect));
	EXPECT_EQ("abc\r\n" + kAiUtf8 + "\nxyz", Bytes("auto.txt"));
	m_doc->SetEncoding(encoding::UTF8, true);
	EXPECT_EQ(Result::Ok, m_doc->PutFile(PathOf("bom.txt"), encoding::UTF8));
	EXPECT_EQ("\xEF\xBB\xBF" "abc\r\n" + kAiUtf8 + "\nxyz", Bytes("bom.txt"));
	// SJIS には BOM がない
	EXPECT_EQ(Result::Ok, m_doc->PutFile(PathOf("sjis2.txt"), encoding::SJIS));
	EXPECT_EQ("abc\r\n" + kAiSjis + "\nxyz", Bytes("sjis2.txt"));
	// 文書のファイル名・変更は変わらない
	EXPECT_TRUE(m_doc->GetFileInfo().path.empty());
	EXPECT_TRUE(m_doc->IsModified());
	// 書けないところ
	EXPECT_EQ(Result::Failed, m_doc->PutFile(PathOf("no/such/dir.txt"), encoding::UTF8));
	EXPECT_EQ(Result::InvalidArgument, m_doc->PutFile(Text(), encoding::UTF8));
}

TEST_F(MacMacroStep55Test, PutFileSelection)
{
	Load(u"abc\r\nあい");
	m_doc->SetEncoding(encoding::SJIS, false);
	EXPECT_EQ(Result::Ok, m_doc->PutFile(PathOf("sel.txt"), encoding::AutoDetect, Text(u"c\r\nあ")));
	EXPECT_EQ("c\r\n\x82\xA0", Bytes("sel.txt"));
	// 選択範囲が空：0 バイトなのでファイルを作らない（原版も cDst が 0 バイトなら書かない）
	EXPECT_EQ(Result::Ok, m_doc->PutFile(PathOf("empty.txt"), encoding::UTF8, Text()));
	EXPECT_FALSE(std::filesystem::exists(m_dir / "empty.txt"));
	// BOM 付きなら BOM だけのファイル
	m_doc->SetEncoding(encoding::UTF8, true);
	EXPECT_EQ(Result::Ok, m_doc->PutFile(PathOf("empty-bom.txt"), encoding::UTF8, Text()));
	EXPECT_EQ("\xEF\xBB\xBF", Bytes("empty-bom.txt"));
}

TEST_F(MacMacroStep55Test, ReadFileForInsert)
{
	WriteBytes("sjis.txt", "1\r\n" + kAiSjis + "\n2");
	Result r = Result::Failed;
	auto text = m_doc->ReadFileForInsert(PathOf("sjis.txt"), encoding::SJIS, &r);
	ASSERT_TRUE(text);
	EXPECT_EQ(Result::Ok, r);
	EXPECT_EQ(Text(u"1\r\nあい\n2"), *text);	// 改行はそのまま
	// AutoDetect：履歴になければ文書の文字コード（自動判別はしない）
	WriteBytes("utf8.txt", kAiUtf8);
	m_doc->SetEncoding(encoding::UTF8, false);
	text = m_doc->ReadFileForInsert(PathOf("utf8.txt"), encoding::AutoDetect);
	ASSERT_TRUE(text);
	EXPECT_EQ(Text(u"あい"), *text);
	m_doc->SetEncoding(encoding::SJIS, false);
	text = m_doc->ReadFileForInsert(PathOf("sjis.txt"), encoding::AutoDetect);
	ASSERT_TRUE(text);
	EXPECT_EQ(Text(u"1\r\nあい\n2"), *text);
	// BOM 付き UTF-8 は BOM を読まない
	WriteBytes("bom.txt", "\xEF\xBB\xBF" "x");
	text = m_doc->ReadFileForInsert(PathOf("bom.txt"), encoding::UTF8);
	ASSERT_TRUE(text);
	EXPECT_EQ(Text(u"x"), *text);
	EXPECT_FALSE(m_doc->ReadFileForInsert(PathOf("none.txt"), encoding::UTF8));
	EXPECT_FALSE(m_doc->ReadFileForInsert(Text(), encoding::UTF8));
}

TEST_F(MacMacroStep55Test, LineAttributes)
{
	Load(u"a\nb\nc");
	ASSERT_EQ(Result::Ok, m_doc->SaveAs(PathOf("attr.txt")));
	auto a = m_doc->GetLineAttributes(1);
	ASSERT_TRUE(a);
	EXPECT_FALSE(a->modified);
	EXPECT_FALSE(a->bookmarked);
	EXPECT_EQ(DiffMark::None, a->diff);
	EXPECT_FALSE(a->funcListMark);
	ASSERT_EQ(Result::Ok, m_doc->Insert(Position{ 1, 1 }, u"x"));
	m_doc->SetBookmark(2, true);
	a = m_doc->GetLineAttributes(1);
	ASSERT_TRUE(a);
	EXPECT_TRUE(a->modified);
	EXPECT_LT(0, a->modifiedSeq);
	EXPECT_FALSE(m_doc->GetLineAttributes(0)->modified);
	EXPECT_TRUE(m_doc->GetLineAttributes(2)->bookmarked);
	EXPECT_FALSE(m_doc->GetLineAttributes(3));
	EXPECT_FALSE(m_doc->GetLineAttributes(-1));
}

//! 保存すると全部の行の変更の印が消える（原版 CModifyManager::OnAfterSave の ResetAllModifyFlag）。そのあと変えた行だけが変更行
TEST_F(MacMacroStep55Test, SaveResetsLineModified)
{
	Load(u"a\nb\nc");
	ASSERT_EQ(Result::Ok, m_doc->Insert(Position{ 0, 1 }, u"x"));
	EXPECT_TRUE(m_doc->GetLineAttributes(0)->modified);
	ASSERT_EQ(Result::Ok, m_doc->SaveAs(PathOf("reset.txt")));
	EXPECT_FALSE(m_doc->GetLineAttributes(0)->modified);
	EXPECT_FALSE(m_doc->IsLineModified(0));
	ASSERT_EQ(Result::Ok, m_doc->Insert(Position{ 2, 1 }, u"y"));
	EXPECT_FALSE(m_doc->GetLineAttributes(0)->modified);
	EXPECT_FALSE(m_doc->IsLineModified(0));
	EXPECT_TRUE(m_doc->GetLineAttributes(2)->modified);
	EXPECT_TRUE(m_doc->IsLineModified(2));
}

TEST_F(MacMacroStep55Test, InsertSpace)
{
	const bool original = m_doc->InsertSpace();
	m_doc->SetInsertSpace(!original);
	EXPECT_EQ(!original, m_doc->InsertSpace());
	EXPECT_EQ(!original, m_doc->GetEditSettings().insertSpacesForTab);
	m_doc->SetInsertSpace(original);
	EXPECT_EQ(original, m_doc->GetEditSettings().insertSpacesForTab);
}

TEST_F(MacMacroStep55Test, StrWidth)
{
	// 基本の TAB 幅は 4
	EXPECT_EQ(0, m_doc->StrWidth(Text(), 1));
	EXPECT_EQ(2, m_doc->StrWidth(u"ab", 1));
	EXPECT_EQ(6, m_doc->StrWidth(u"ab\tあ", 1));		// a b → 2、TAB → 4、あ → 6
	EXPECT_EQ(8, m_doc->StrWidth(u"ab\tあ", 3));		// 3 桁目から：a b → 4、TAB → 8、あ → 10、引く 2
	EXPECT_EQ(m_doc->StrWidth(u"abc\r", 1), m_doc->StrWidth(u"abc\r\n", 1));	// 最後の CRLF は一文字
	EXPECT_EQ(2, m_doc->StrWidth(u"\U0001F600", 1));		// サロゲートペアは一文字
}

TEST_F(MacMacroStep55Test, StrLayoutLength)
{
	const int w = m_doc->CharWidth();
	ASSERT_LT(0, w);
	EXPECT_EQ(0, m_doc->StrLayoutLength(Text(), 1));
	EXPECT_EQ(4 * w, m_doc->StrLayoutLength(u"abあ", 1));
	EXPECT_EQ(6 * w, m_doc->StrLayoutLength(u"ab\tあ", 1));
}

TEST_F(MacMacroStep55Test, TypeIndexOfExtension)
{
	EXPECT_EQ(TypeIndexOfExtension(u"c"), TypeIndexOfExtension(u"cpp"));
	EXPECT_NE(TypeIndexOfExtension(u"c"), TypeIndexOfExtension(u"txt"));
	EXPECT_NE(0, TypeIndexOfExtension(u"txt"));
	EXPECT_EQ(0, TypeIndexOfExtension(u"zzqqxx"));
	EXPECT_EQ(TypeIndexOfExtension(u"txt"), TypeIndexOfExtension(u"TXT"));	// 大文字小文字は区別しない
}

TEST_F(MacMacroStep55Test, FunctionForMouse)
{
	constexpr FunctionCode F_AUTOSCROLL = 30384;
	EXPECT_EQ(F_AUTOSCROLL, FunctionForMouse(2, 0));	// 中クリック（原版の既定）
	EXPECT_EQ(0, FunctionForMouse(2, 1));				// Shift+中クリックは割り当てなし
	EXPECT_EQ(0, FunctionForMouse(3, 0));				// 左サイドボタン
	EXPECT_EQ(0, FunctionForMouse(-1, 0));
	EXPECT_EQ(0, FunctionForMouse(2, 8));
}

TEST_F(MacMacroStep55Test, SelectionInfoMessage)
{
	Load(u"abc\r\nあい\r\nxyz");
	m_doc->SetEncoding(encoding::SJIS, false);
	// 選択なし
	EXPECT_EQ(Text(), m_doc->SelectionInfoMessage(false, {}, {}, false, false, false));
	EXPECT_EQ(Text(u"box selecting"), m_doc->SelectionInfoMessage(false, {}, {}, true, false, false));
	EXPECT_EQ(Text(u"selecting"), m_doc->SelectionInfoMessage(false, {}, {}, false, true, false));
	// 1 行の中
	EXPECT_EQ(Text(u"2 chars (1 lines) selected."), m_doc->SelectionInfoMessage(true, L(0, 1), L(0, 3), false, false, false));
	// 複数行：abc CRLF あい CRLF x → 10 文字、3 行
	EXPECT_EQ(Text(u"10 chars (3 lines) selected."), m_doc->SelectionInfoMessage(true, L(0, 0), L(2, 1), false, false, false));
	// バイト数（Shift_JIS）：3 + 2 + 4 + 2 + 1 = 12
	EXPECT_EQ(Text(u"12 bytes (3 lines) selected."), m_doc->SelectionInfoMessage(true, L(0, 0), L(2, 1), false, false, true));
	// 最終行の先頭まで：その行は数えない
	EXPECT_EQ(Text(u"9 chars (2 lines) selected."), m_doc->SelectionInfoMessage(true, L(0, 0), L(2, 0), false, false, false));
	EXPECT_EQ(Text(u"11 bytes (2 lines) selected."), m_doc->SelectionInfoMessage(true, L(0, 0), L(2, 0), false, false, true));
	// 矩形：幅（桁と点）と行数
	const int w = m_doc->CharWidth();
	const Text box = m_doc->SelectionInfoMessage(true, LayoutPosition{ 0, 0 }, LayoutPosition{ 1, 3 * w }, true, false, false);
	const std::string px = std::to_string(3 * w);
	EXPECT_EQ(Text(u"3 col (") + Text(px.begin(), px.end()) + Text(u"px) * 2 lines selected."), box);
}

} // namespace
