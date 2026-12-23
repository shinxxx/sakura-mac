/*! @file
	@brief 第 63 步：履歴とお気に入りの管理（原版 CDlgFavorite のデータ）・プロファイル（原版 CDlgProfileMgr、GetIniFileName）的测试

	- HistoryList：9 種類の履歴の読み書き、お気に入り、存在しない項目の削除、1 列目の文字
	- プロファイル：プロファイルごとに sakura.ini が分かれる（完成标志「切换配置文件后设置分开保存」の核心部分）、
	  sakura_prof.ini の形式（原版と同じ [Profile] nCount・P[n]・nDefaultIndex・szDllLanguage・bDefaultSelect）、
	  名前の確認・名前変更、起動するプロファイルの決定（TrySelectProfile）、$<profile> の展開
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"
#include "sakura_core/SakuraCore.h"

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <sstream>

namespace fs = std::filesystem;
using namespace sakura::core;

namespace {

fs::path SakuraDir()
{
	return fs::path(std::getenv("HOME")) / "Library" / "Application Support" / "sakura";
}

std::string ReadFile(const fs::path& path)
{
	std::ifstream in(path, std::ios::binary);
	std::stringstream ss;
	ss << in.rdbuf();
	return ss.str();
}

std::string Utf8(const Text& t)
{
	std::string s;
	for (char16_t c : t) s += c < 0x80 ? static_cast<char>(c) : '?';
	return s;
}

class MacHistoryStep63Test : public ::testing::Test {
protected:
	void SetUp() override
	{
		SetProfileName(u"");
		ASSERT_TRUE(Startup());
	}
	void TearDown() override
	{
		for (int k = 0; k < HistoryKindCount; ++k) {
			HistoryList list(static_cast<HistoryKind>(k));
			list.DeleteAllItems();
		}
		Shutdown(false);
		SetProfileName(u"");
	}
};

class MacProfileStep63Test : public ::testing::Test {
protected:
	void SetUp() override
	{
		Shutdown(false);
		SetProfileName(u"");
		CleanUp();
	}
	void TearDown() override
	{
		Shutdown(false);
		SetProfileName(u"");
		CleanUp();
	}
	static void CleanUp()
	{
		std::error_code ec;
		for (const char* name : { "Work", "Home", "Renamed", "File" }) fs::remove_all(SakuraDir() / name, ec);
		fs::remove(SakuraDir() / "sakura_prof.ini", ec);
	}
};

} // namespace

// ----- 履歴とお気に入りの管理 -----

TEST_F(MacHistoryStep63Test, KindInfoMatchesOriginal)
{
	// 原版 CDlgFavorite::CDlgFavorite の m_aFavoriteInfo
	const auto file = GetHistoryKindInfo(HistoryKind::File);
	EXPECT_EQ(Text(u"ファイル"), file.caption);
	EXPECT_TRUE(file.haveFavorite);
	EXPECT_TRUE(file.filePath);
	EXPECT_TRUE(file.haveView);
	EXPECT_FALSE(file.editable);
	EXPECT_TRUE(file.addExcept);
	const auto search = GetHistoryKindInfo(HistoryKind::SearchKey);
	EXPECT_EQ(Text(u"検索"), search.caption);
	EXPECT_FALSE(search.haveFavorite);
	EXPECT_TRUE(search.editable);
	const auto grepFolder = GetHistoryKindInfo(HistoryKind::GrepFolder);
	EXPECT_TRUE(grepFolder.filePath);
	EXPECT_FALSE(grepFolder.editable);
	const auto curDir = GetHistoryKindInfo(HistoryKind::CurrentDir);
	EXPECT_TRUE(curDir.filePath);
	EXPECT_FALSE(curDir.editable);
	const auto except = GetHistoryKindInfo(HistoryKind::ExceptMRU);
	EXPECT_TRUE(except.editable);
	EXPECT_FALSE(except.filePath);
	for (int k = 0; k < HistoryKindCount; ++k) {
		EXPECT_FALSE(GetHistoryKindInfo(static_cast<HistoryKind>(k)).caption.empty()) << k;
	}
}

TEST_F(MacHistoryStep63Test, SearchKeysShareTheSearchHistory)
{
	// 検索の履歴は検索ダイアログの履歴（SearchKeyHistory）と同じもの
	AddSearchKey(u"alpha");
	AddSearchKey(u"beta");
	HistoryList list(HistoryKind::SearchKey);
	ASSERT_EQ(2, list.ItemCount());
	EXPECT_EQ(Text(u"beta"), list.ItemText(0));
	EXPECT_EQ(Text(u"alpha"), list.ItemText(1));
	EXPECT_EQ(1, list.FindItem(u"alpha"));
	EXPECT_EQ(-1, list.FindItem(u"gamma"));

	// 追加（原版 AddItem：先頭に入る）・編集・削除
	EXPECT_TRUE(list.AppendItem(u"gamma"));
	EXPECT_EQ(Text(u"gamma"), list.ItemText(0));
	EXPECT_TRUE(list.EditItem(0, u"GAMMA"));
	EXPECT_EQ(Text(u"GAMMA"), SearchKeyHistory().front());
	EXPECT_TRUE(list.DeleteItem(2));
	EXPECT_EQ((std::vector<Text>{ u"GAMMA", u"beta" }), SearchKeyHistory());
	list.DeleteAllItems();
	EXPECT_TRUE(SearchKeyHistory().empty());
	EXPECT_FALSE(list.DeleteItem(0));
	EXPECT_EQ(Text(), list.ItemText(5));
}

TEST_F(MacHistoryStep63Test, LongTextIsCutToTextMaxLength)
{
	HistoryList list(HistoryKind::Command);
	ASSERT_GT(list.TextMaxLength(), 1);
	const Text longText(static_cast<size_t>(list.TextMaxLength()) + 10, u'x');
	ASSERT_TRUE(list.AppendItem(longText));
	EXPECT_EQ(static_cast<size_t>(list.TextMaxLength() - 1), list.ItemText(0).size());
}

TEST_F(MacHistoryStep63Test, FavoritesAndDeleteNoFavorite)
{
	const fs::path dir = fs::path(std::getenv("HOME")) / "history-step63";
	fs::create_directories(dir);
	std::vector<fs::path> files;
	for (const char* name : { "a.txt", "b.txt", "c.txt" }) {
		files.push_back(dir / name);
		std::ofstream(files.back()) << "x\n";
		auto doc = Document::Create();
		ASSERT_EQ(Result::Ok, doc->Open(files.back().u16string(), OpenOptions{}));
		doc->AddToRecent(Position{ 0, 0 }, 0);
	}
	HistoryList list(HistoryKind::File);
	ASSERT_EQ(3, list.ItemCount());
	EXPECT_EQ(files[2].u16string(), list.ItemText(0));
	EXPECT_TRUE(list.SetFavorite(1, true));
	EXPECT_TRUE(list.IsFavorite(1));
	EXPECT_FALSE(list.IsFavorite(0));
	EXPECT_TRUE(list.DeleteItemsNoFavorite());
	list.UpdateView();
	ASSERT_EQ(1, list.ItemCount());
	EXPECT_EQ(files[1].u16string(), list.ItemText(0));
	EXPECT_TRUE(list.IsFavorite(0));
	// メニューの「最近使ったファイル」も同じ
	ASSERT_EQ(1u, RecentFiles().size());
	EXPECT_TRUE(RecentFiles()[0].favorite);

	// 存在しない項目の削除（原版 IDC_BUTTON_DELETE_NOTFOUND）
	fs::remove(files[1]);
	EXPECT_EQ(1, list.DeleteNotFoundItems());
	EXPECT_EQ(0, list.ItemCount());
	std::error_code ec;
	fs::remove_all(dir, ec);
}

TEST_F(MacHistoryStep63Test, DeleteNotFoundKeepsExistingFolders)
{
	const fs::path dir = fs::path(std::getenv("HOME")) / "history-step63-folder";
	fs::create_directories(dir);
	HistoryList list(HistoryKind::GrepFolder);
	ASSERT_TRUE(list.AppendItem(dir.u16string() + u"/"));
	ASSERT_TRUE(list.AppendItem(u"/no/such/folder/step63"));
	EXPECT_EQ(1, list.DeleteNotFoundItems());
	ASSERT_EQ(1, list.ItemCount());
	EXPECT_EQ(dir.u16string() + u"/", list.ItemText(0));
	std::error_code ec;
	fs::remove_all(dir, ec);
}

TEST_F(MacHistoryStep63Test, ColumnLabel)
{
	// 原版 FormatFavoriteColumn："%c %s"
	EXPECT_EQ(Text(u"0   "), HistoryList::ColumnLabel(0, true));
	EXPECT_EQ(Text(u"9   "), HistoryList::ColumnLabel(9, true));
	EXPECT_EQ(Text(u"A   "), HistoryList::ColumnLabel(10, true));
	EXPECT_EQ(Text(u"Z   "), HistoryList::ColumnLabel(35, true));
	EXPECT_EQ(Text(u"0   "), HistoryList::ColumnLabel(36, true));
	EXPECT_EQ(Text(u"B (非表示)"), HistoryList::ColumnLabel(11, false));
}

TEST_F(MacHistoryStep63Test, HistoryIsSavedToIni)
{
	{
		HistoryList list(HistoryKind::GrepFile);
		list.DeleteAllItems();
		ASSERT_TRUE(list.AppendItem(u"*.step63"));
	}
	Shutdown(true);
	const auto ini = ReadFile(SakuraDir() / "sakura.ini");
	EXPECT_NE(std::string::npos, ini.find("*.step63"));
	ASSERT_TRUE(Startup());
	HistoryList list(HistoryKind::GrepFile);
	EXPECT_EQ(0, list.FindItem(u"*.step63"));
}

//! 第 7 次全面重测（S34）：ダイアログの位置は終了して起動し直しても残る
TEST_F(MacHistoryStep63Test, DialogRectIsSavedToIni)
{
	for (const auto* key : { u"rcWindowListDialog", u"rcFavoriteDialog" }) {
		ASSERT_TRUE(SetCommonSetting(u"Common", key, u"177,11,860,443"));
	}
	Shutdown(true);
	ASSERT_TRUE(Startup());
	for (const auto* key : { u"rcWindowListDialog", u"rcFavoriteDialog" }) {
		EXPECT_EQ(Text(u"177,11,860,443"), *GetCommonSetting(u"Common", key));
		EXPECT_TRUE(SetCommonSetting(u"Common", key, u"0,0,0,0"));
	}
}

// ----- プロファイル -----

TEST_F(MacProfileStep63Test, SettingsFileIsPerProfile)
{
	// (default)
	ASSERT_TRUE(Startup());
	EXPECT_EQ((SakuraDir() / "sakura.ini").u16string(), SettingsFilePath());
	EXPECT_EQ(Text(), ProfileName());
	const Text defaultValue = *GetCommonSetting(u"Common", u"nMRUArrNum_MAX");
	Shutdown(true);

	// Work：設定を変えて保存
	SetProfileName(u"Work");
	ASSERT_TRUE(Startup());
	EXPECT_EQ(Text(u"Work"), ProfileName());
	EXPECT_EQ((SakuraDir() / "Work" / "sakura.ini").u16string(), SettingsFilePath());
	ASSERT_TRUE(SetCommonSetting(u"Common", u"nMRUArrNum_MAX", u"7"));
	AddSearchKey(u"work-key");
	Shutdown(true);
	EXPECT_TRUE(fs::exists(SakuraDir() / "Work" / "sakura.ini"));

	// Home：Work の設定は入らない
	SetProfileName(u"Home");
	ASSERT_TRUE(Startup());
	EXPECT_EQ(defaultValue, *GetCommonSetting(u"Common", u"nMRUArrNum_MAX"));
	EXPECT_TRUE(SearchKeyHistory().empty() || SearchKeyHistory().front() != u"work-key");
	Shutdown(true);

	// (default) も変わらない
	SetProfileName(u"");
	ASSERT_TRUE(Startup());
	EXPECT_EQ(defaultValue, *GetCommonSetting(u"Common", u"nMRUArrNum_MAX"));
	Shutdown(false);

	// Work に戻すと Work の設定
	SetProfileName(u"Work");
	ASSERT_TRUE(Startup());
	EXPECT_EQ(Text(u"7"), *GetCommonSetting(u"Common", u"nMRUArrNum_MAX"));
	ASSERT_FALSE(SearchKeyHistory().empty());
	EXPECT_EQ(Text(u"work-key"), SearchKeyHistory().front());
	// プロファイルで起動していても sakura_prof.ini とプロファイルのフォルダーは (default) の設定フォルダーから
	EXPECT_EQ((SakuraDir() / "sakura_prof.ini").u16string(), ProfileSettingsFilePath());
	EXPECT_EQ((SakuraDir() / "Home").u16string() + u"/", ProfileDirectory(u"Home"));
}

TEST_F(MacProfileStep63Test, ExpandProfileName)
{
	SetProfileName(u"Work");
	ASSERT_TRUE(Startup());
	auto doc = Document::Create();
	ExpandParameterView v;
	EXPECT_EQ(Text(u"[Work][Work][]"), doc->ExpandParameter(u"[$<profile>][$<PROFILE>][$<other>]", v));
	Shutdown(false);
	SetProfileName(u"");
	ASSERT_TRUE(Startup());
	auto doc2 = Document::Create();
	EXPECT_EQ(Text(u"[]"), doc2->ExpandParameter(u"[$<profile>]", v));
}

TEST_F(MacProfileStep63Test, ProfileSettingsFileFormat)
{
	ASSERT_TRUE(Startup());
	EXPECT_FALSE(ReadProfileSettings().has_value());
	ProfileSettings settings;
	settings.profiles = { u"Work", u"Home" };
	settings.defaultIndex = 2;
	settings.defaultSelect = true;
	ASSERT_TRUE(WriteProfileSettings(settings));
	const auto text = ReadFile(SakuraDir() / "sakura_prof.ini");
	// 原版 IOProfSettings と同じ項目
	EXPECT_NE(std::string::npos, text.find("[Profile]"));
	EXPECT_NE(std::string::npos, text.find("nCount=2"));
	EXPECT_NE(std::string::npos, text.find("P[1]=Work"));
	EXPECT_NE(std::string::npos, text.find("P[2]=Home"));
	EXPECT_NE(std::string::npos, text.find("nDefaultIndex=2"));
	EXPECT_NE(std::string::npos, text.find("szDllLanguage="));
	EXPECT_NE(std::string::npos, text.find("bDefaultSelect=1"));
	const auto read = ReadProfileSettings();
	ASSERT_TRUE(read.has_value());
	EXPECT_EQ(settings.profiles, read->profiles);
	EXPECT_EQ(2, read->defaultIndex);
	EXPECT_TRUE(read->defaultSelect);

	// 範囲外の nDefaultIndex は -1（原版と同じ）
	settings.defaultIndex = 5;
	ASSERT_TRUE(WriteProfileSettings(settings));
	EXPECT_EQ(-1, ReadProfileSettings()->defaultIndex);
}

TEST_F(MacProfileStep63Test, SelectStartupProfile)
{
	ASSERT_TRUE(Startup());
	// 設定がない：(default)
	EXPECT_EQ(std::optional<Text>(Text()), SelectStartupProfile(false, std::nullopt));
	// -PROFMGR：マネージャ
	EXPECT_EQ(std::nullopt, SelectStartupProfile(true, Text(u"Work")));
	// -PROF="Work"・-PROF=
	EXPECT_EQ(std::optional<Text>(Text(u"Work")), SelectStartupProfile(false, Text(u"Work")));
	EXPECT_EQ(std::optional<Text>(Text()), SelectStartupProfile(false, Text()));
	// デフォルトのプロファイル
	ProfileSettings settings;
	settings.profiles = { u"Work", u"Home" };
	settings.defaultIndex = 2;
	ASSERT_TRUE(WriteProfileSettings(settings));
	EXPECT_EQ(std::optional<Text>(Text(u"Home")), SelectStartupProfile(false, std::nullopt));
	// デフォルトなし：マネージャ
	settings.defaultIndex = -1;
	ASSERT_TRUE(WriteProfileSettings(settings));
	EXPECT_EQ(std::nullopt, SelectStartupProfile(false, std::nullopt));
	// (default) がデフォルト：Mac 版はそのまま (default)
	settings.defaultIndex = 0;
	ASSERT_TRUE(WriteProfileSettings(settings));
	EXPECT_EQ(std::optional<Text>(Text()), SelectStartupProfile(false, std::nullopt));
}

TEST_F(MacProfileStep63Test, CheckAndRenameProfileName)
{
	ASSERT_TRUE(Startup());
	const std::vector<Text> names = { u"(default)", u"Work", u"Home" };
	EXPECT_EQ(ProfileNameResult::Ok, CheckProfileName(u"New", names, -1));
	EXPECT_EQ(ProfileNameResult::Unchanged, CheckProfileName(u"", names, -1));
	for (const Text bad : { u"a/b", u"a\\b", u"a*", u"a?", u"<a", u"a>", u"a&b", u"a|b", u"a:b", u"a\"b", u"a'b", u"a\tb", u".." }) {
		EXPECT_EQ(ProfileNameResult::InvalidChar, CheckProfileName(bad, names, -1)) << Utf8(bad);
	}
	EXPECT_EQ(ProfileNameResult::Already, CheckProfileName(u"work", names, -1));
	EXPECT_EQ(ProfileNameResult::Already, CheckProfileName(u"(DEFAULT)", names, -1));
	EXPECT_EQ(ProfileNameResult::Ok, CheckProfileName(u"WORK", names, 1));	// 名前変更で自分
	fs::create_directories(SakuraDir());
	std::ofstream(SakuraDir() / "File") << "x";
	EXPECT_EQ(ProfileNameResult::FileExists, CheckProfileName(u"File", names, -1));

	// 名前変更：設定フォルダーも変わる
	fs::create_directories(SakuraDir() / "Work");
	std::ofstream(SakuraDir() / "Work" / "sakura.ini") << "[Common]\n";
	EXPECT_EQ(ProfileNameResult::Unchanged, RenameProfile(u"Work", u"Work", names, 1));
	EXPECT_EQ(ProfileNameResult::Already, RenameProfile(u"Work", u"home", names, 1));
	EXPECT_EQ(ProfileNameResult::InvalidChar, RenameProfile(u"Work", u"a:b", names, 1));
	EXPECT_EQ(ProfileNameResult::Ok, RenameProfile(u"Work", u"Renamed", names, 1));
	EXPECT_FALSE(fs::exists(SakuraDir() / "Work"));
	EXPECT_TRUE(fs::exists(SakuraDir() / "Renamed" / "sakura.ini"));
	// フォルダーがまだない（一度も起動していない）プロファイルの名前変更
	EXPECT_EQ(ProfileNameResult::Ok, RenameProfile(u"Home", u"Home2", names, 2));
}
