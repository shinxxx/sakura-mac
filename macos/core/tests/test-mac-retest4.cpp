/*! @file
	@brief 第 4 次全面重测で「保存しか確かめていない」設定の補测（動作が設定に従うこと）

	期待値は原版 sakura_core の実装から取る（各テストのコメントに原版の場所）。
	- 全般「フォルダーの履歴MAX」（CMRUFolder::CreateMenu：GetViewCount まで）
	- ファイル「MIME エンコードされたヘッダーをデコードする」（CCodeFactory::CreateCodeBase → CJis の MIMEHeaderDecode。原版では開くときは効かない）
	- タイプ別 ウィンドウ「CESU-8 を優先する」（CESI::GuessUtf8OrCesu8）
	- ステータスバー「JIS・EUC で文字コード値を Unicode で表示」「サロゲートペアをコードポイントで表示」
	  （CJis・CEuc の UnicodeToHex、CCodeBase::UnicodeToHex）
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"
#include "sakura_core/SakuraCore.h"
#include "env/DLLSHAREDATA.h"

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>

namespace fs = std::filesystem;
using namespace sakura::core;

namespace {

void WriteBytes(const fs::path& path, const std::string& bytes)
{
	std::ofstream out(path, std::ios::binary);
	out.write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
}

class MacRetest4Test : public ::testing::Test {
protected:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		m_dir = fs::path(std::getenv("HOME")) / "retest4-work";
		fs::remove_all(m_dir);
		fs::create_directories(m_dir);
		m_common = GetDllShareData().m_Common;
	}
	void TearDown() override
	{
		GetDllShareData().m_Common = m_common;
		for (const auto& r : RecentFiles()) RemoveRecentFile(r.path);
		ClearRecentFolders();
		Shutdown(false);
		std::error_code ec;
		fs::remove_all(m_dir, ec);
	}
	fs::path File(const fs::path& name, const std::string& bytes)
	{
		const auto path = m_dir / name;
		fs::create_directories(path.parent_path());
		WriteBytes(path, bytes);
		return path;
	}
	static std::unique_ptr<Document> Open(const fs::path& path, Encoding code, bool useHistory = false)
	{
		auto doc = Document::Create();
		EXPECT_NE(nullptr, doc);
		OpenOptions options;
		options.encoding = code;
		options.useHistory = useHistory;
		EXPECT_EQ(Result::Ok, doc->Open(path.u16string(), options));
		return doc;
	}

	fs::path m_dir;
	CommonSetting m_common;
};

} // namespace

// P0019 全般「フォルダーの履歴MAX」：メニュー（RecentFolders）はその数まで（原版 CMRUFolder::CreateMenu の GetViewCount）
TEST_F(MacRetest4Test, RecentFolderMaxLimitsTheMenu)
{
	ClearRecentFolders();
	for (int i = 0; i < 5; ++i) {
		Open(File(fs::path("d" + std::to_string(i)) / "a.txt", "x\n"), encoding::UTF8, true);
	}
	EXPECT_EQ(5u, RecentFolders().size()) << "既定の 15 なら全部";
	ASSERT_TRUE(SetCommonSetting(u"Common", u"nOPENFOLDERArrNum_MAX", u"3"));
	const auto folders = RecentFolders();
	ASSERT_EQ(3u, folders.size());
	EXPECT_NE(Text::npos, folders[0].path.find(u"/d4")) << "新しいものから";
	ASSERT_TRUE(SetCommonSetting(u"Common", u"nOPENFOLDERArrNum_MAX", u"0"));
	EXPECT_TRUE(RecentFolders().empty());
}

// P0100 ファイル「MIMEエンコードされたヘッダーをデコードする」（原版 m_sFile.GetAutoMIMEdecode()）
// 原版 v2.4.3 で効くのは CCodeFactory::CreateCodeBase(eMode, GetAutoMIMEdecode()) に渡す所：マクロ GetClipboardByFormat の
// JIS（CClipboard::GetClipboardByFormat → CJis(bBase64Decode)）。ファイルを開くときは CFileLoad::FileOpen が
// CreateCodeBase(m_CharCode, m_nFlag) を m_nFlag = nFlag より先に呼ぶ（m_nFlag はまだ 0）ので、設定にかかわらずデコードしない
TEST_F(MacRetest4Test, AutoMimeDecodeFollowsTheOriginal)
{
	// 「あ」の JIS（ESC $ B 24 22 ESC ( B）の Base64 は GyRCJCIbKEI=
	const std::string mime = "Subject: =?ISO-2022-JP?B?GyRCJCIbKEI=?=";
	const auto path = File("mime.txt", mime + "\r\n");
	for (const auto* value : { u"0", u"1" }) {
		ASSERT_TRUE(SetCommonSetting(u"Common", u"bAutoMIMEdecode", value));
		EXPECT_EQ(Text(u"Subject: =?ISO-2022-JP?B?GyRCJCIbKEI=?="), Open(path, encoding::JIS)->GetLine(0))
			<< "ファイルを開くときは原版と同じくデコードしない（設定 " << (value[0] == u'1' ? 1 : 0) << "）";
	}
	auto doc = Document::Create();
	ASSERT_TRUE(SetCommonSetting(u"Common", u"bAutoMIMEdecode", u"0"));
	EXPECT_EQ(std::optional<Text>(u"Subject: =?ISO-2022-JP?B?GyRCJCIbKEI=?="), doc->ClipboardDecode(mime, encoding::JIS, 0));
	ASSERT_TRUE(SetCommonSetting(u"Common", u"bAutoMIMEdecode", u"1"));
	EXPECT_EQ(std::optional<Text>(u"Subject: あ"), doc->ClipboardDecode(mime, encoding::JIS, 0)) << "クリップボードの JIS はデコードする";
	EXPECT_EQ(std::optional<Text>(u"Subject: =?ISO-2022-JP?B?GyRCJCIbKEI=?="), doc->ClipboardDecode(mime, encoding::UTF8, 0))
		<< "JIS 以外はデコードしない（nFlag は CJis だけが使う）";
}

// P0229 タイプ別 ウィンドウ「CESU-8 を優先する」：UTF-8 と CESU-8 が同点（BMP だけの文字）のとき CESU-8 と判定する
// （原版 CESI::GuessUtf8OrCesu8：IsAmbiguousUtf8AndCesu8 && m_bPriorCesu8 なら入れ替える）
TEST_F(MacRetest4Test, PriorCesu8ChangesAutoDetection)
{
	const auto path = File("cesu.txt", "\xE6\x97\xA5\xE6\x9C\xAC\xE8\xAA\x9E\xE3\x81\xAE\xE3\x83\x86\xE3\x82\xAD\xE3\x82\xB9\xE3\x83\x88\r\n");
	const auto typeIndex = TypeIndexOfExtension(u"txt");
	Text section = u"Types(";
	for (const char c : std::to_string(typeIndex)) section.push_back(static_cast<char16_t>(c));
	section += u")";
	const auto before = GetCommonSetting(section, u"bPriorCesu8").value_or(u"0");
	ASSERT_TRUE(SetCommonSetting(section, u"bPriorCesu8", u"0"));
	EXPECT_EQ(encoding::UTF8, Open(path, encoding::AutoDetect)->GetFileInfo().encoding);
	ASSERT_TRUE(SetCommonSetting(section, u"bPriorCesu8", u"1"));
	EXPECT_EQ(encoding::CESU8, Open(path, encoding::AutoDetect)->GetFileInfo().encoding);
	EXPECT_EQ(Text(u"日本語のテキスト"), Open(path, encoding::AutoDetect)->GetLine(0));
	ASSERT_TRUE(SetCommonSetting(section, u"bPriorCesu8", before));
}

// 全面重测 4 の差 ④（P0047 タブバー「タブモードでもウィンドウの閉じるボタンで現在のファイルのみ閉じる」）：
// 割り当てのない Ctrl+F4・Alt+F4 はデフォルト機能（原版 CKeyBind::GetDefFuncCode）。メニューのキーの表示も同じ（GetMenuLabel の bGetDefFuncCode）
TEST_F(MacRetest4Test, CloseOneWinChangesDefaultCloseKeys)
{
	constexpr std::uint16_t kF4 = 0x73;
	constexpr std::uint8_t kCtrl = 2, kAlt = 4;
	constexpr FunctionCode kFileClose = 30105, kWinClose = 31320, kGroupClose = 31380;
	auto& tab = GetDllShareData().m_Common.m_sTabBar;
	auto label = [](FunctionCode code) { return CommandSettingsEditor::Create()->MenuLabel(code, u"", 0, true); };

	// まとめて表示
	tab.m_bDispTabWnd = TRUE;
	tab.m_bDispTabWndMultiWin = FALSE;
	tab.m_bTab_CloseOneWin = FALSE;
	EXPECT_EQ(kWinClose, FunctionForKey(kF4, kCtrl));
	EXPECT_EQ(kGroupClose, FunctionForKey(kF4, kAlt)) << "タイトルバーの閉じるボタンと Alt+F4 はグループを閉じる";
	EXPECT_EQ(kGroupClose, DefaultFunctionForKey(kF4, kAlt));
	EXPECT_EQ(Text(u"グループを閉じる\tAlt+F4"), label(kGroupClose));
	EXPECT_EQ(Text(u"閉じる\tCtrl+F4"), label(kWinClose));
	tab.m_bTab_CloseOneWin = TRUE;
	EXPECT_EQ(kWinClose, FunctionForKey(kF4, kAlt)) << "現在のファイルのみ閉じる";
	EXPECT_EQ(kWinClose, DefaultFunctionForKey(kF4, kAlt));
	EXPECT_EQ(Text(u"グループを閉じる"), label(kGroupClose));
	EXPECT_EQ(Text(u"閉じる\tCtrl+F4"), label(kWinClose)) << "最初に見つかるキー";

	// まとめないとき：設定は関係ない
	tab.m_bDispTabWndMultiWin = TRUE;
	tab.m_bTab_CloseOneWin = FALSE;
	EXPECT_EQ(kFileClose, FunctionForKey(kF4, kCtrl));
	EXPECT_EQ(kWinClose, FunctionForKey(kF4, kAlt));
	EXPECT_EQ(kWinClose, DefaultFunctionForKey(kF4, kAlt));

	// 割り当てたキーは割り当てのほう（F4 単独は F_SPLIT_V）
	EXPECT_NE(0, FunctionForKey(kF4, 0));
	EXPECT_EQ(0, DefaultFunctionForKey(kF4, 0));
}
