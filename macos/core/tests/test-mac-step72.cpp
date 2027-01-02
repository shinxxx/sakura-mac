/*! @file
	@brief 第 72 步：第 71 步の差異表の修正（核心库の部分）

	- 8：ファイル読み込み時にインデントスタイルを検出する（原版 CDocEditor::OnAfterLoad）
	- 9：C/C++スマートインデント（原版 CEditView::SmartIndent_CPP）
	- 12：改行時に末尾の空白を削除（原版 CEditView::RTrimPrevLine）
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

namespace fs = std::filesystem;
using namespace sakura::core;

namespace {

class MacStep72Test : public ::testing::Test {
protected:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		m_dir = fs::path(std::getenv("HOME")) / "step72-work";
		fs::remove_all(m_dir);
		fs::create_directories(m_dir);
		m_doc = Document::Create();
		ASSERT_NE(nullptr, m_doc);
	}
	void TearDown() override
	{
		m_doc.reset();
		Shutdown(false);
		std::error_code ec;
		fs::remove_all(m_dir, ec);
	}
	//! ファイルを書いて開く
	void OpenWith(const std::string& name, const std::string& bytes)
	{
		const fs::path path = m_dir / name;
		{
			std::ofstream out(path, std::ios::binary);
			out.write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
		}
		ASSERT_EQ(Result::Ok, m_doc->Open(path.u16string(), OpenOptions{ encoding::UTF8 }));
	}
	//! 文字を入れて（Command_WCHAR）スマートインデント。1 回の編集
	Position Type(const Position& at, const Text& text, char16_t ch)
	{
		m_doc->BeginEdit();
		Position end;
		EXPECT_EQ(Result::Ok, m_doc->Replace(Range{ at, at }, text, &end));
		if (auto p = m_doc->SmartIndentCpp(end, ch)) end = *p;
		m_doc->EndEdit();
		return end;
	}

	fs::path m_dir;
	std::unique_ptr<Document> m_doc;
};

} // namespace

// ---------------------------------------------------------------------------
// 8：インデントスタイルの検出
// ---------------------------------------------------------------------------

TEST_F(MacStep72Test, DetectSpaceIndentTurnsOnInsertSpaceAndTabWidth)
{
	// 2 桁の空白でインデントしたファイル：スペースの挿入が有効、TAB 幅は 2（一時設定）
	OpenWith("space.txt", "a\n  b\n    c\n  d\ne\n  f\n");
	EXPECT_TRUE(m_doc->InsertSpace());
	EXPECT_TRUE(m_doc->GetEditSettings().insertSpacesForTab);
	EXPECT_EQ(2, m_doc->TabWidth());
	EXPECT_EQ(Text(u"  "), m_doc->TabText(0));
}

TEST_F(MacStep72Test, DetectTabIndentTurnsOffInsertSpace)
{
	// TAB でインデントしたファイル：スペースの挿入が無効、TAB 幅はそのまま
	OpenWith("tab.txt", "a\n\tb\n\t\tc\n\td\n");
	const std::int32_t typeTab = m_doc->TabWidth();
	m_doc->SetInsertSpace(true);
	OpenWith("tab2.txt", "a\n\tb\n\t\tc\n\td\n");
	EXPECT_FALSE(m_doc->InsertSpace());
	EXPECT_EQ(typeTab, m_doc->TabWidth());
}

TEST_F(MacStep72Test, DetectEditorConfig)
{
	// .editorconfig があればそれに従う（原版 ReadEditorConfig）
	{
		std::ofstream out(m_dir / ".editorconfig", std::ios::binary);
		out << "root = true\n[*.txt]\nindent_style = space\nindent_size = 3\n";
	}
	OpenWith("ec.txt", "a\n\tb\n\tc\n");
	EXPECT_TRUE(m_doc->InsertSpace());
	EXPECT_EQ(3, m_doc->TabWidth());
}

TEST_F(MacStep72Test, EditorConfigWithZeroWidthIsIgnored)
{
	// 1.0.2（卡死测试）：「indent_style = tab」で幅が 0 のとき、TAB 幅が 0 になり、TAB を使う処理が終わらなくなったり異常終了したりした
	for (const std::string lines : { "indent_style = tab\ntab_width = 0\n", "indent_style = tab\nindent_size = 0\n", "indent_style = tab\nindent_size = 0\ntab_width = 0\n",
									 "indent_style = tab\nindent_size = tab\ntab_width = 0\n", "indent_style = space\nindent_size = 0\n" }) {
		SCOPED_TRACE(lines);
		{
			std::ofstream out(m_dir / ".editorconfig", std::ios::binary);
			out << "root = true\n[*.txt]\n" << lines;
		}
		OpenWith("ec.txt", "a\n\tb\n\tc\td\n");
		EXPECT_FALSE(m_doc->InsertSpace());
		EXPECT_EQ(4, m_doc->TabWidth());
		// TAB の幅を使うもの
		EXPECT_EQ((LayoutPosition{ 1, 4 * m_doc->CharWidth() }), m_doc->LogicToLayout(Position{ 1, 1 }));
		m_doc->ConvertRange(Range{ Position{}, m_doc->EndPosition() }, 30830);	// TAB→空白
		EXPECT_EQ(Text(u"a\n    b\n    c   d\n"), m_doc->GetText());
	}
}

TEST_F(MacStep72Test, NoIndentKeepsTypeSettings)
{
	OpenWith("plain.txt", "a\nb\nc\n");
	EXPECT_FALSE(m_doc->InsertSpace());	// テキストの既定
	EXPECT_EQ(4, m_doc->TabWidth());
}

TEST_F(MacStep72Test, DetectionCanBeTurnedOff)
{
	// タイプ別設定「ファイル読み込み時にインデントスタイルを検出する」を外すと検出しない
	STypeConfig type{};
	ASSERT_TRUE(CDocTypeManager().GetTypeConfig(CTypeConfig(0), type));
	type.m_bDetectIndentationStyleOnFileLoad = false;
	ASSERT_TRUE(CDocTypeManager().SetTypeConfig(CTypeConfig(0), type));
	m_doc = Document::Create();
	OpenWith("space.zzz", "a\n  b\n    c\n  d\n");	// 拡張子のないタイプ（基本）
	EXPECT_EQ(0, m_doc->GetFileInfo().typeIndex);
	EXPECT_FALSE(m_doc->InsertSpace());
	EXPECT_EQ(4, m_doc->TabWidth());
}

// ---------------------------------------------------------------------------
// 9：C/C++スマートインデント
// ---------------------------------------------------------------------------

TEST_F(MacStep72Test, SmartIndentEnabledForCpp)
{
	OpenWith("a.cpp", "int f()\n");
	EXPECT_TRUE(m_doc->GetEditSettings().smartIndentCpp);
	OpenWith("a.txt", "x\n");
	EXPECT_FALSE(m_doc->GetEditSettings().smartIndentCpp);
}

TEST_F(MacStep72Test, SmartIndentNewLineAfterBrace)
{
	// 「{」の次の行で改行すると、その行のインデント＋TAB
	OpenWith("a.cpp", "int f()\n{");
	const Position end = Type(Position{ 1, 1 }, u"\n", u'\r');
	EXPECT_EQ(Text(u"int f()\n{\n\t"), m_doc->GetText());
	EXPECT_EQ(2, end.line);
	EXPECT_EQ(1, end.column);
	// 1 回の取り消しで元に戻る
	ASSERT_EQ(Result::Ok, m_doc->Undo());
	EXPECT_EQ(Text(u"int f()\n{"), m_doc->GetText());
}

TEST_F(MacStep72Test, SmartIndentCloseBraceAlignsWithOpenLine)
{
	// 「}」を入れると対応する「{」の行のインデントに合わせる
	OpenWith("a.cpp", "void f()\n{\n\tif (x) {\n\t\tg();\n\t\t");
	const Position end = Type(Position{ 4, 2 }, u"}", u'}');
	EXPECT_EQ(Text(u"void f()\n{\n\tif (x) {\n\t\tg();\n\t}"), m_doc->GetText());
	EXPECT_EQ(4, end.line);
	EXPECT_EQ(2, end.column);
}

TEST_F(MacStep72Test, SmartIndentCloseBraceAfterTextDoesNothing)
{
	// 行の途中（前に文字がある）の「}」は調整しない
	OpenWith("a.cpp", "{\n\tg();");
	const Position end = Type(Position{ 1, 5 }, u"}", u'}');
	EXPECT_EQ(Text(u"{\n\tg();}"), m_doc->GetText());
	EXPECT_EQ(6, end.column);
}

TEST_F(MacStep72Test, SmartIndentUsesSpacesWhenInsertSpace)
{
	// スペースの挿入のときは追加のインデントも空白（TAB 幅 4）
	OpenWith("a.cpp", "int f()\n{");
	m_doc->SetInsertSpace(true);
	Type(Position{ 1, 1 }, u"\n", u'\r');
	EXPECT_EQ(Text(u"int f()\n{\n    "), m_doc->GetText());
}

TEST_F(MacStep72Test, SmartIndentIgnoresBraceInString)
{
	// 文字列・コメントの中の括弧は数えない（m_bIndentCppStringIgnore・m_bIndentCppCommentIgnore 既定 ON）
	OpenWith("a.cpp", "{\n\tputs(\"}\");\n\t\t");
	Type(Position{ 2, 2 }, u"}", u'}');
	EXPECT_EQ(Text(u"{\n\tputs(\"}\");\n}"), m_doc->GetText());
}

TEST_F(MacStep72Test, SmartIndentCaseLabel)
{
	// case ラベルの「:」は switch の「{」の行に合わせる
	OpenWith("a.cpp", "\tswitch (x) {\n\t\tcase 1");
	Type(Position{ 1, 8 }, u":", u':');
	EXPECT_EQ(Text(u"\tswitch (x) {\n\tcase 1:"), m_doc->GetText());
}

// ---------------------------------------------------------------------------
// 12：改行時に末尾の空白を削除
// ---------------------------------------------------------------------------

TEST_F(MacStep72Test, RTrimPrevLine)
{
	OpenWith("a.txt", "abc \t ");
	m_doc->BeginEdit();
	Position end;
	ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ Position{ 0, 6 }, Position{ 0, 6 } }, u"\n", &end));
	EXPECT_TRUE(m_doc->RTrimPrevLine(end));
	m_doc->EndEdit();
	EXPECT_EQ(Text(u"abc\n"), m_doc->GetText());
	EXPECT_FALSE(m_doc->RTrimPrevLine(end));	// もう空白はない
	EXPECT_FALSE(m_doc->RTrimPrevLine(Position{ 0, 0 }));	// 最初の行には前の行がない
	ASSERT_EQ(Result::Ok, m_doc->Undo());
	EXPECT_EQ(Text(u"abc \t "), m_doc->GetText());
}

TEST_F(MacStep72Test, RTrimPrevLineSetting)
{
	OpenWith("a.zzz", "x");
	EXPECT_FALSE(m_doc->GetEditSettings().rtrimPrevLine);	// 既定は OFF
	STypeConfig type{};
	ASSERT_TRUE(CDocTypeManager().GetTypeConfig(CTypeConfig(0), type));
	type.m_bRTrimPrevLine = true;
	ASSERT_TRUE(CDocTypeManager().SetTypeConfig(CTypeConfig(0), type));
	m_doc = Document::Create();
	EXPECT_TRUE(m_doc->GetEditSettings().rtrimPrevLine);
}

// ---------------------------------------------------------------------------
// 1：読み込み時の変換で文字が失われたとき（原版 CCodeChecker::OnFinalLoad の LOADED_LOSESOME）
// ---------------------------------------------------------------------------

TEST_F(MacStep72Test, LostSomeWhenReadingUtf8AsJis)
{
	// compare64 の utf8-crlf.txt と同じ内容を各文字コードで読む。原版 v2.4.3：JIS だけ「ロード時の変換により失われました」
	const fs::path path = m_dir / "utf8-crlf.txt";
	{
		std::ofstream out(path, std::ios::binary);
		out << "ASCII abc 123 ~\\ !\"#$%&'()*+,-./\r\n"
			   "\xE6\x97\xA5\xE6\x9C\xAC\xE8\xAA\x9E\xE3\x81\xB2\xE3\x82\x89\xE3\x81\x8C\xE3\x81\xAA\r\n"
			   "\xE7\xB5\xB5\xE6\x96\x87\xE5\xAD\x97\xF0\x9F\x98\x80 \xC3\xA9 \xC3\x9F\r\n";
	}
	EXPECT_EQ(Result::Ok, m_doc->Open(path.u16string(), OpenOptions{ encoding::SJIS, false }));
	EXPECT_EQ(Result::LostSome, m_doc->Open(path.u16string(), OpenOptions{ encoding::JIS, false }));
	EXPECT_EQ(Result::Ok, m_doc->Open(path.u16string(), OpenOptions{ encoding::EUC, false }));
	EXPECT_EQ(Result::Ok, m_doc->Open(path.u16string(), OpenOptions{ encoding::UTF8, false }));
}
