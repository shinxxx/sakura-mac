/*! @file
	@brief 第 59 步：复制的各种方式、剪贴板格式的测试

	原版 CViewCommander_Clipboard.cpp・CEditView.cpp・CClipboard.cpp の移植（核心库）：
	- Document::GetCopyText（CEditView::GetSelectedData：折り返し位置に改行、改行コードの指定、引用符、行番号）
	- Document::GetLayoutLineCopyText（CEditView::CopyCurLine）
	- Document::GetAllLinesSelection（CEditView::CopySelectedAllLines の選択範囲）
	- Document::GetColorHtml（Command_COPY_COLOR_HTML：色・太字・下線、行番号、矩形、検索文字列の色）
	- CfHtmlFromFragment・FragmentFromCfHtml（CClipboard::SetHtmlText の CF_HTML）
	- ClipboardEncode・Document::ClipboardDecode（CClipboard::SetClipboardByFormat・GetClipboardByFormat のモード）
	- KeyBindListText（CKeyBind::CreateKeyBindList）
	コピーは文書を変えない（撤销・重做の履歴も変わらない）。
	Windows 原版との対照はマクロ WindowsCompare59（App の JSMacroTests と CI の macro-windows）。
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

class MacCopyStep59Test : public ::testing::Test {
protected:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		SetLayoutFont(u"TestMono", kFontSize);
		ASSERT_TRUE(CDocTypeManager().GetTypeConfig(CTypeConfig(0), m_type));
		m_type.m_nTextWrapMethod = WRAP_SETTING_WIDTH;
		m_type.m_nMaxLineKetas = CKetaXInt(10);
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
	Range All() const { return Range{ Position{}, m_doc->EndPosition() }; }
	//! 論理位置の排版位置（横は点）
	LayoutPosition L(std::int32_t line, std::int32_t column) const { return m_doc->LogicToLayout(Position{ line, column }); }
	//! 排版位置の選択から HTML
	Text Html(LayoutPosition from, LayoutPosition to, bool box = false, bool lineNumber = false, const Text& key = {})
	{
		return m_doc->GetColorHtml(from, to, box, lineNumber, key, SearchOptions{});
	}

	STypeConfig m_type{};
	std::unique_ptr<Document> m_doc;
};

} // namespace

// ---------------------------------------------------------------------------
// GetSelectedData の選択範囲のコピー
// ---------------------------------------------------------------------------

TEST_F(MacCopyStep59Test, CopyTextWrapAndEol)
{
	SetText(u"abcdefghijklmno\r\nxyz\npq");
	// 普通のコピー（折り返しはそのまま）
	EXPECT_EQ(u"abcdefghijklmno\r\nxyz\npq", m_doc->GetCopyText(All(), false, Eol::None, false, u"", false));
	// 折り返し位置に改行をつけてコピー（F_COPY_ADDCRLF）：折り返しと改行のない最後の行には入力用の改行（CRLF。原版と同じ）
	EXPECT_EQ(u"abcdefghij\r\nklmno\r\nxyz\npq\r\n", m_doc->GetCopyText(All(), true, Eol::None, false, u"", false));
	// CRLF改行でコピー（F_COPY_CRLF）：行末の改行は全部 CRLF
	EXPECT_EQ(u"abcdefghijklmno\r\nxyz\r\npq", m_doc->GetCopyText(All(), false, Eol::CRLF, false, u"", false));
	EXPECT_EQ(u"abcdefghij\r\nklmno\r\nxyz\r\npq\r\n", m_doc->GetCopyText(All(), true, Eol::CRLF, false, u"", false));
	// 改行コードの指定は LF も
	EXPECT_EQ(u"abcdefghij\nklmno\nxyz\npq\n", m_doc->GetCopyText(All(), true, Eol::LF, false, u"", false));
	// 入力用の改行が LF なら折り返しの改行も LF
	m_doc->SetNewLineEol(Eol::LF);
	EXPECT_EQ(u"abcdefghij\nklmno\r\nxyz\npq\n", m_doc->GetCopyText(All(), true, Eol::None, false, u"", false));
	// 途中から途中まで
	EXPECT_EQ(u"cdefghij\r\nklmno\r\nx", m_doc->GetCopyText(Range{ Position{ 0, 2 }, Position{ 1, 1 } }, true, Eol::CRLF, false, u"", false));
	// 選択がない
	EXPECT_EQ(u"", m_doc->GetCopyText(Range{ Position{ 0, 2 }, Position{ 0, 2 } }, true, Eol::CRLF, false, u"", false));
}

TEST_F(MacCopyStep59Test, CopyTextQuoteAndLineNumber)
{
	SetText(u"abcdefghijklmno\r\nxyz\r\n");
	// 引用符付き（折り返し位置にも改行と引用符）
	EXPECT_EQ(u"> abcdefghij\r\n> klmno\r\n> xyz\r\n", m_doc->GetCopyText(All(), false, Eol::None, true, u"> ", false));
	// 引用符が空なら付けない（改行は付く）
	EXPECT_EQ(u"abcdefghij\r\nklmno\r\nxyz\r\n", m_doc->GetCopyText(All(), false, Eol::None, true, u"", false));
	// 行番号付き：排版行の番号（" %d:" を行番号の幅＋1 に右寄せ。3 行なら幅は 3）
	EXPECT_EQ(u"  1:abcdefghij\r\n  2:klmno\r\n  3:xyz\r\n", m_doc->GetCopyText(All(), false, Eol::None, false, u"", true));
	// 両方（引用符が先）
	EXPECT_EQ(u">  3:xyz\r\n", m_doc->GetCopyText(Range{ Position{ 1, 0 }, Position{ 2, 0 } }, false, Eol::None, true, u">", true));
}

TEST_F(MacCopyStep59Test, CopyCurrentLine)
{
	SetText(u"abcdefghijklmno\nxyz");
	// 折り返しの行：改行なし、折り返し位置に改行をつけるなら CRLF（改行コードの指定があればそれ）
	EXPECT_EQ(u"abcdefghij", m_doc->GetLayoutLineCopyText(0, false, Eol::None));
	EXPECT_EQ(u"abcdefghij\r\n", m_doc->GetLayoutLineCopyText(0, true, Eol::None));
	EXPECT_EQ(u"abcdefghij\n", m_doc->GetLayoutLineCopyText(0, true, Eol::LF));
	// 改行のある行：その改行、指定があればそれ
	EXPECT_EQ(u"klmno\n", m_doc->GetLayoutLineCopyText(1, false, Eol::None));
	EXPECT_EQ(u"klmno\r\n", m_doc->GetLayoutLineCopyText(1, false, Eol::CRLF));
	// 最後の行（改行なし）
	EXPECT_EQ(u"xyz", m_doc->GetLayoutLineCopyText(2, false, Eol::CRLF));
	EXPECT_EQ(u"", m_doc->GetLayoutLineCopyText(3, true, Eol::CRLF));
}

TEST_F(MacCopyStep59Test, AllLinesSelection)
{
	SetText(u"abcdefghijklmno\r\nxyz\r\nlast");
	// 排版行：0 abcdefghij、1 klmno、2 xyz、3 last
	LayoutPosition f, t;
	// 行の途中から途中まで → 先頭行の頭から、最後の行の次の行頭まで
	m_doc->GetAllLinesSelection(L(0, 3), L(1, 1), false, f, t);
	EXPECT_EQ((LayoutPosition{ 0, 0 }), f);
	EXPECT_EQ((LayoutPosition{ 3, 0 }), t);
	// 終わりが行頭なら、その行は含めない
	m_doc->GetAllLinesSelection(L(0, 12), L(1, 0), false, f, t);
	EXPECT_EQ((LayoutPosition{ 1, 0 }), f);	// 折り返しの行の頭
	EXPECT_EQ((LayoutPosition{ 2, 0 }), t);
	// 矩形は行頭でも次の行まで
	m_doc->GetAllLinesSelection(L(0, 12), L(1, 0), true, f, t);
	EXPECT_EQ((LayoutPosition{ 3, 0 }), t);
	// 最後の行（改行なし）は行末まで
	m_doc->GetAllLinesSelection(L(2, 1), L(2, 2), false, f, t);
	EXPECT_EQ((LayoutPosition{ 3, 0 }), f);
	EXPECT_EQ(L(2, 4), t);
	// 最後が改行で終わるなら EOF だけの行の頭
	SetText(u"ab\r\ncd\r\n");
	m_doc->GetAllLinesSelection(L(1, 1), L(1, 2), false, f, t);
	EXPECT_EQ((LayoutPosition{ 1, 0 }), f);
	EXPECT_EQ((LayoutPosition{ 2, 0 }), t);
}

TEST_F(MacCopyStep59Test, CopyDoesNotChangeDocumentOrUndo)
{
	SetText(u"abc\r\n");
	ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ Position{ 0, 3 }, Position{ 0, 3 } }, u"d"));
	const Text before = m_doc->GetText();
	(void)m_doc->GetCopyText(All(), true, Eol::LF, true, u"> ", true);
	(void)m_doc->GetLayoutLineCopyText(0, true, Eol::LF);
	(void)Html(L(0, 0), L(1, 0), false, true, u"b");
	EXPECT_EQ(before, m_doc->GetText());
	EXPECT_FALSE(m_doc->CanRedo());
	ASSERT_TRUE(m_doc->CanUndo());
	ASSERT_EQ(Result::Ok, m_doc->Undo());
	EXPECT_EQ(u"abc\r\n", m_doc->GetText());
	ASSERT_EQ(Result::Ok, m_doc->Redo());
	EXPECT_EQ(before, m_doc->GetText());
}

//! 編集のまとまりの中の操作（マクロの IsPossibleUndo・IsPossibleRedo）
TEST_F(MacCopyStep59Test, HasOpenEdit)
{
	SetText(u"abc");
	EXPECT_FALSE(m_doc->HasOpenEdit());
	m_doc->BeginEdit();
	EXPECT_FALSE(m_doc->HasOpenEdit());	// まだ操作がない
	ASSERT_EQ(Result::Ok, m_doc->Replace(Range{ Position{ 0, 3 }, Position{ 0, 3 } }, u"d"));
	EXPECT_TRUE(m_doc->HasOpenEdit());
	EXPECT_EQ(Result::InvalidArgument, m_doc->Undo());	// まとまりを閉じるまで取り消せない
	(void)m_doc->GetCopyText(All(), true, Eol::LF, false, u"", false);
	EXPECT_TRUE(m_doc->HasOpenEdit());
	m_doc->EndEdit();
	EXPECT_FALSE(m_doc->HasOpenEdit());
	EXPECT_TRUE(m_doc->CanUndo());
	ASSERT_EQ(Result::Ok, m_doc->Undo());
	EXPECT_EQ(u"abc", m_doc->GetText());
	EXPECT_TRUE(m_doc->CanRedo());
}

// ---------------------------------------------------------------------------
// 色付きHTMLコピー
// ---------------------------------------------------------------------------

TEST_F(MacCopyStep59Test, ColorHtmlPlainText)
{
	m_type.m_nTextWrapMethod = WRAP_NO_TEXT_WRAP;
	ApplyType();
	SetText(u"a<b>&c\r\nxyz\r\n");
	// 背景は「テキスト」の背景色（既定 RGB(255,251,240)）。色の変わらない文字は <span> なし（原版と同じ）
	const Text pre = u"<pre style=\"background-color:#fffbf0\">";
	EXPECT_EQ(pre + u"a&lt;b&gt;&amp;c\r\nxyz\r\n</pre>", Html(L(0, 0), L(2, 0)));
	// 行の途中
	EXPECT_EQ(pre + u"b&gt;</pre>", Html(L(0, 2), L(0, 4)));
	// 選択がない
	EXPECT_EQ(u"", Html(L(0, 2), L(0, 2)));
}

TEST_F(MacCopyStep59Test, ColorHtmlLineNumber)
{
	m_type.m_nTextWrapMethod = WRAP_NO_TEXT_WRAP;
	ApplyType();
	SetText(u"ab\r\ncd\r\n");
	// 行番号は最後の行の番号の桁数で右寄せ。最後の改行の次の行番号は付けない
	EXPECT_EQ(u"<pre style=\"background-color:#fffbf0\">1:ab\r\n2:cd\r\n</pre>", Html(L(0, 0), L(2, 0), false, true));
	SetText(u"1\r\n2\r\n3\r\n4\r\n5\r\n6\r\n7\r\n8\r\n9\r\n10\r\n11");
	EXPECT_EQ(u"<pre style=\"background-color:#fffbf0\"> 9:9\r\n10:10\r\n11:1</pre>", Html(L(8, 0), L(10, 1), false, true));
}

TEST_F(MacCopyStep59Test, ColorHtmlBox)
{
	m_type.m_nTextWrapMethod = WRAP_NO_TEXT_WRAP;
	ApplyType();
	SetText(u"abcd\r\nefgh\r\n");
	// 矩形：各行の列の範囲、行ごとに CRLF
	EXPECT_EQ(u"<pre style=\"background-color:#fffbf0\">bc\r\nfg\r\n</pre>", Html(L(0, 1), L(1, 3), true));
}

TEST_F(MacCopyStep59Test, ColorHtmlSyntaxAndSearch)
{
	ApplyType();
	ASSERT_TRUE(m_doc->ChangeTypeTemporarily(TypeIndexOfExtension(u"cpp")));
	SetText(u"int a; // x\r\n");
	const Text html = Html(L(0, 0), L(1, 0));
	// キーワード（int）とコメントは別の色、全体は <pre>…</pre>
	EXPECT_EQ(0u, html.find(u"<pre style=\"background-color:#"));
	EXPECT_NE(Text::npos, html.find(u">int</span>")) << std::string(html.begin(), html.end());
	EXPECT_NE(Text::npos, html.find(u"#008000;background-color:#fffbf0\">// x</span>")) << std::string(html.begin(), html.end());
	EXPECT_EQ(html.size() - 6, html.rfind(u"</pre>"));
	// 検索文字列の色（a）
	const Text marked = Html(L(0, 0), L(1, 0), false, false, u"a");
	EXPECT_NE(html, marked);
	EXPECT_NE(Text::npos, marked.find(u">a</span>")) << std::string(marked.begin(), marked.end());
}

// ---------------------------------------------------------------------------
// CF_HTML・クリップボードのモード・キー割り当て一覧
// ---------------------------------------------------------------------------

TEST(MacClipboardStep59Test, CfHtml)
{
	// 原版 CClipboard::SetHtmlText と同じヘッダー（EndHTML・EndFragment の数は原版のまま）
	const std::string expected =
		"Version:0.9\r\n"
		"StartHTML:00000097\r\n"
		"EndHTML:00000176\r\n"
		"StartFragment:00000134\r\n"
		"EndFragment:00000140\r\n"
		"<html><body>\r\n"
		"<!--StartFragment -->\r\n"
		"\xe3\x81\x82<b>\r\n"
		"<!--EndFragment-->\r\n"
		"</body></html>\r\n";
	EXPECT_EQ(expected + std::string(1, '\0'), CfHtmlFromFragment(u"あ<b>"));
	// 読むときは目印の間
	EXPECT_EQ(u"あ<b>", FragmentFromCfHtml(CfHtmlFromFragment(u"あ<b>")));
	EXPECT_EQ(u"x", FragmentFromCfHtml("<html><body><!--StartFragment-->x<!--EndFragment--></body></html>"));
	// 目印がなければ全体
	EXPECT_EQ(u"<p>y</p>", FragmentFromCfHtml("<p>y</p>"));
}

TEST(MacClipboardStep59Test, EncodeModes)
{
	ASSERT_TRUE(Startup());
	// バイナリ（U+00～U+FF → 1 バイト、終端なし）
	EXPECT_EQ(std::optional<std::string>(std::string("a\xff\x00", 3)), ClipboardEncode(Text(u"aÿ\0", 3), -1, -1));
	EXPECT_EQ(std::nullopt, ClipboardEncode(u"あ", -1, -1));
	// SJIS（終端 NUL 1 つ）、UTF-16LE（NUL 2 つ）、UTF-8、終端の指定
	EXPECT_EQ(std::optional<std::string>(std::string("\x82\xa0\0", 3)), ClipboardEncode(u"あ", 0, -1));
	EXPECT_EQ(std::optional<std::string>(std::string("B0\0\0", 4)), ClipboardEncode(u"あ", 3, -1));
	EXPECT_EQ(std::optional<std::string>(std::string("\xe3\x81\x82\0", 4)), ClipboardEncode(u"あ", 4, -1));
	EXPECT_EQ(std::optional<std::string>(std::string("\xe3\x81\x82\0\0\0\0", 7)), ClipboardEncode(u"あ", 4, 4));
	EXPECT_EQ(std::optional<std::string>(std::string("\xe3\x81\x82", 3)), ClipboardEncode(u"あ", 4, 0));
	// 無効な文字コード
	EXPECT_EQ(std::nullopt, ClipboardEncode(u"a", 77, -1));
	Shutdown(false);
}

TEST_F(MacCopyStep59Test, DecodeModes)
{
	// バイナリ：終端は GlobalSize（全部）
	EXPECT_EQ(Text(u"aÿ\0b", 4), m_doc->ClipboardDecode(std::string("a\xff\0b", 4), -1, -1));
	// SJIS：strlen まで
	EXPECT_EQ(u"あ", m_doc->ClipboardDecode(std::string("\x82\xa0\0zz", 5), 0, -1));
	// UTF-16LE：wcslen まで
	EXPECT_EQ(u"あ", m_doc->ClipboardDecode(std::string("B0\0\0z\0", 6), 3, -1));
	// UTF-8 で終端 0（全部）
	EXPECT_EQ(Text(u"あ\0", 2), m_doc->ClipboardDecode(std::string("\xe3\x81\x82\0", 4), 4, 0));
	// 自動判別（99）
	EXPECT_EQ(u"あいう", m_doc->ClipboardDecode(std::string("\xe3\x81\x82\xe3\x81\x84\xe3\x81\x86"), 99, -1));
	// エンコードとデコードの往復
	for (std::int32_t mode : { 0, 1, 2, 3, 4, 6, 7, 8 }) {
		const auto bytes = ClipboardEncode(u"ab", mode, -1);
		ASSERT_TRUE(bytes.has_value()) << mode;
		EXPECT_EQ(u"ab", m_doc->ClipboardDecode(*bytes, mode, -1)) << mode;
	}
}

TEST_F(MacCopyStep59Test, KeyBindList)
{
	const Text list = KeyBindListText();
	// 原版 CKeyBind::CreateKeyBindList：「キー\t機能名\t…」の一覧（CRLF 区切り）。Ctrl+C はコピー
	ASSERT_FALSE(list.empty());
	EXPECT_NE(Text::npos, list.find(u"\r\n"));
	EXPECT_NE(Text::npos, list.find(u"コピー"));
	EXPECT_NE(Text::npos, list.find(u"Ctrl+"));
}
