/*! @file
	@brief 履歴とお気に入りの管理・プロファイル（计划第 63 步）

	- HistoryList：原版 dlg/CDlgFavorite.cpp のデータの部分（CRecent の各クラスの読み書き、「存在しない項目」の削除、
	  1 列目の文字 FormatFavoriteColumn）。ダイアログは App（FavoriteDialog.swift）が作る。
	- プロファイル：原版 dlg/CDlgProfileMgr.cpp のデータの部分（sakura_prof.ini の読み書き、名前の確認、名前変更、
	  起動するプロファイルの決定 TrySelectProfile）と、_main/CControlProcess.cpp の GetIniFileName のプロファイルのフォルダー。
	  Mac 版は 1 つの App が 1 つのプロファイル（原版は 1 つのコントロールプロセスが 1 つのプロファイル）。
	  ダイアログは App（ProfileManager.swift）が作る。
*/
/*
	Copyright (C) 2003, MIK
	Copyright (C) 2013, Moca
	Copyright (C) 2018-2022, Sakura Editor Organization
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "StdAfx.h"
#include "sakura_core/SakuraCore.h"

#include "_main/global.h"
#include "env/CDataProfile.h"
#include "recent/CRecentCmd.h"
#include "recent/CRecentCurDir.h"
#include "recent/CRecentExceptMru.h"
#include "recent/CRecentFile.h"
#include "recent/CRecentFolder.h"
#include "recent/CRecentGrepFile.h"
#include "recent/CRecentGrepFolder.h"
#include "recent/CRecentReplace.h"
#include "recent/CRecentSearch.h"
#include "util/file.h"
#include "util/string_ex.h"
#include "CSelectLang.h"
#include "sakura_rc.h"

#include <filesystem>
#include <system_error>

namespace sakura::core {

// ---------------------------------------------------------------------------
// 履歴とお気に入りの管理
// ---------------------------------------------------------------------------

HistoryKindInfo GetHistoryKindInfo(HistoryKind kind)
{
	// 原版 CDlgFavorite::CDlgFavorite の m_aFavoriteInfo
	HistoryKindInfo info;
	switch (kind) {
	case HistoryKind::File:
		info = { LS(STR_DLGFAV_FILE), true, true, true, false, true };
		break;
	case HistoryKind::Folder:
		info = { LS(STR_DLGFAV_FOLDER), true, true, true, false, true };
		break;
	case HistoryKind::ExceptMRU:
		info = { LS(STR_DLGFAV_FF_EXCLUDE), false, false, false, true, false };
		break;
	case HistoryKind::SearchKey:
		info = { LS(STR_DLGFAV_SEARCH), false, false, false, true, false };
		break;
	case HistoryKind::ReplaceKey:
		info = { LS(STR_DLGFAV_REPLACE), false, false, false, true, false };
		break;
	case HistoryKind::GrepFile:
		info = { LS(STR_DLGFAV_GREP_FILE), false, false, false, true, false };
		break;
	case HistoryKind::GrepFolder:
		info = { LS(STR_DLGFAV_GREP_FOLDER), false, true, false, false, false };
		break;
	case HistoryKind::Command:
		info = { LS(STR_DLGFAV_EXT_COMMAND), false, false, false, true, false };
		break;
	case HistoryKind::CurrentDir:
		info = { LS(STR_DLGFAV_CURRENT_DIR), false, true, false, false, false };
		break;
	}
	return info;
}

struct HistoryList::Impl {
	HistoryKind kind;
	std::unique_ptr<CRecent> recent;
};

namespace {

std::unique_ptr<CRecent> MakeRecent(HistoryKind kind)
{
	switch (kind) {
	case HistoryKind::File: return std::make_unique<CRecentFile>();
	case HistoryKind::Folder: return std::make_unique<CRecentFolder>();
	case HistoryKind::ExceptMRU: return std::make_unique<CRecentExceptMRU>();
	case HistoryKind::SearchKey: return std::make_unique<CRecentSearch>();
	case HistoryKind::ReplaceKey: return std::make_unique<CRecentReplace>();
	case HistoryKind::GrepFile: return std::make_unique<CRecentGrepFile>();
	case HistoryKind::GrepFolder: return std::make_unique<CRecentGrepFolder>();
	case HistoryKind::Command: return std::make_unique<CRecentCmd>();
	case HistoryKind::CurrentDir: return std::make_unique<CRecentCurDir>();
	}
	return std::make_unique<CRecentSearch>();
}

} // namespace

HistoryList::HistoryList(HistoryKind kind)
	: m_impl(std::make_unique<Impl>())
{
	m_impl->kind = kind;
	m_impl->recent = MakeRecent(kind);
}

HistoryList::~HistoryList()
{
	if (m_impl && m_impl->recent) m_impl->recent->Terminate();
}

HistoryKind HistoryList::Kind() const { return m_impl->kind; }
std::int32_t HistoryList::ItemCount() const { return m_impl->recent->GetItemCount(); }
std::int32_t HistoryList::ViewCount() const { return m_impl->recent->GetViewCount(); }
std::int32_t HistoryList::ArrayCount() const { return m_impl->recent->GetArrayCount(); }
std::int32_t HistoryList::TextMaxLength() const { return static_cast<std::int32_t>(m_impl->recent->GetTextMaxLength()); }

Text HistoryList::ItemText(std::int32_t index) const
{
	if (index < 0 || ItemCount() <= index) return {};
	const WCHAR* p = m_impl->recent->GetItemText(index);
	return p ? Text(p) : Text();
}

bool HistoryList::IsFavorite(std::int32_t index) const
{
	if (index < 0 || ItemCount() <= index) return false;
	return m_impl->recent->IsFavorite(index);
}

bool HistoryList::SetFavorite(std::int32_t index, bool favorite)
{
	if (index < 0 || ItemCount() <= index) return false;
	return m_impl->recent->SetFavorite(index, favorite);
}

bool HistoryList::DeleteItem(std::int32_t index)
{
	if (index < 0 || ItemCount() <= index) return false;
	return m_impl->recent->DeleteItem(index);
}

void HistoryList::DeleteAllItems() { m_impl->recent->DeleteAllItem(); }
bool HistoryList::DeleteItemsNoFavorite() { return m_impl->recent->DeleteItemsNoFavorite(); }
bool HistoryList::UpdateView() { return m_impl->recent->UpdateView(); }

std::int32_t HistoryList::DeleteNotFoundItems()
{
	// 原版 CDlgFavorite::OnBnClicked( IDC_BUTTON_DELETE_NOTFOUND )（後ろから。UpdateView は呼ぶ側）
	std::int32_t deleted = 0;
	auto& recent = *m_impl->recent;
	for (int i = recent.GetItemCount() - 1; i >= 0; --i) {
		std::vector<WCHAR> path(wcslen(recent.GetItemText(i)) + 2);
		wcscpy(path.data(), recent.GetItemText(i));
		CutLastYenFromDirectoryPath(path.data());
		if (!IsFileExists(path.data(), false)) {
			recent.DeleteItem(i);
			++deleted;
		}
	}
	return deleted;
}

bool HistoryList::AppendItem(const Text& text)
{
	// 原版 AddItem：CDlgInput1 の長さは GetTextMaxLength - 1 まで
	const auto max = static_cast<size_t>(TextMaxLength());
	const Text t = max == 0 ? text : text.substr(0, max - 1);
	return m_impl->recent->AppendItemText(t.c_str());
}

bool HistoryList::EditItem(std::int32_t index, const Text& text)
{
	if (index < 0 || ItemCount() <= index) return false;
	const auto max = static_cast<size_t>(TextMaxLength());
	const Text t = max == 0 ? text : text.substr(0, max - 1);
	return m_impl->recent->EditItemText(index, t.c_str());
}

std::int32_t HistoryList::FindItem(const Text& text) const
{
	return m_impl->recent->FindItemByText(text.c_str());
}

Text HistoryList::ColumnLabel(std::int32_t index, bool view)
{
	// 原版 FormatFavoriteColumn："%c %s"（0〜9、A〜Z の連番と、表示しない項目は STR_DLGFAV_HIDDEN）
	const auto mod = index % (10 + 26);
	const auto c = static_cast<WCHAR>((mod < 10 ? LCHAR('0') : LCHAR('A') - 10) + mod);
	Text s(1, c);
	s += u' ';
	s += view ? Text(u"  ") : Text(LS(STR_DLGFAV_HIDDEN));
	return s;
}

// ---------------------------------------------------------------------------
// プロファイル
// ---------------------------------------------------------------------------

void SetProfileName(const Text& name)
{
	// 1.0.2：長すぎる名前は使わない（設定ファイルのパスを覚えるところで例外になり、App ごと終了した。卡死测试）
	::SetProfileName(IsProfileNameTooLong(name) ? LTEXT("") : name.c_str());
}

Text ProfileName()
{
	return Text(::GetProfileName());
}

Text ProfileSettingsFilePath()
{
	// 原版 GetProfileMgrFileName
	auto privateIniPath = GetIniFileName();
	if (*::GetProfileName()) {
		auto filename = privateIniPath.filename();
		privateIniPath = privateIniPath.parent_path().parent_path() / filename;
	}
	privateIniPath.replace_extension();
	privateIniPath += "_prof.ini";
	return Text(sakura::path_to_wstring(privateIniPath));
}

Text ProfileDirectory(const Text& name)
{
	// 原版 GetProfileDirectory（末尾に区切り）
	auto dir = GetIniFileName().parent_path();
	if (*::GetProfileName()) dir = dir.parent_path();
	dir /= sakura::wstring_to_path(name);
	dir /= "a.txt";
	dir.remove_filename();
	return Text(sakura::path_to_wstring(dir));
}

namespace {

//! 原版 IOProfSettings
bool IOProfileSettings(ProfileSettings& settings, bool write)
{
	CDataProfile prof;
	if (write) {
		prof.SetWritingMode();
	} else {
		prof.SetReadingMode();
	}
	const auto iniName = sakura::wstring_to_path(ProfileSettingsFilePath());
	if (!write) {
		if (!prof.ReadProfile(iniName)) return false;
	}
	int count = static_cast<int>(settings.profiles.size());
	const WCHAR* const pSection = LTEXT("Profile");
	prof.IOProfileData(pSection, LTEXT("nCount"), count);
	if (!write) count = std::clamp(count, 0, 10000);	// 1.0.2：壊れたファイルのとてつもない数で起動が終わらないのを防ぐ（卡死测试）
	for (int i = 0; i < count; ++i) {
		const auto number = std::to_string(i + 1);	// 1開始
		const sakura::wstring szKey = LTEXT("P[") + sakura::wstring(number.begin(), number.end()) + LTEXT("]");
		sakura::wstring name;
		if (write) {
			name = settings.profiles[i].c_str();
			prof.IOProfileData(pSection, szKey, name);
		} else {
			prof.IOProfileData(pSection, szKey, name);
			settings.profiles.emplace_back(name.c_str());
		}
	}
	int defaultIndex = settings.defaultIndex;
	prof.IOProfileData(pSection, LTEXT("nDefaultIndex"), defaultIndex);
	if (count < defaultIndex) defaultIndex = -1;
	if (defaultIndex < -1) defaultIndex = -1;
	settings.defaultIndex = defaultIndex;
	sakura::wstring language(settings.dllLanguage.c_str());
	prof.IOProfileData(pSection, LTEXT("szDllLanguage"), language);
	settings.dllLanguage = Text(language.c_str());
	bool defaultSelect = settings.defaultSelect;
	prof.IOProfileData(pSection, LTEXT("bDefaultSelect"), defaultSelect);
	settings.defaultSelect = defaultSelect;
	if (write) {
		std::error_code ec;
		std::filesystem::create_directories(iniName.parent_path(), ec);
		if (!prof.WriteProfile(iniName, sakura::wstring(LTEXT("Sakura Profile ini")))) return false;
	}
	return true;
}

//! フォルダーのパスの末尾の "/" を取る（存在の確認用。原版の GetProfileDirectory の値は末尾に区切りがある）
Text WithoutLastSlash(Text path)
{
	if (1 < path.size() && path.back() == u'/') path.pop_back();
	return path;
}

bool HasReservedChar(const Text& name)
{
	static const Text reserved(u"/\\*?<>&|:\"'\t");
	return name.find_first_of(reserved) != Text::npos || name == u"..";
}

} // namespace

bool IsProfileNameTooLong(const Text& name)
{
	if (name.empty()) return false;
	constexpr size_t nMaxNameBytes = 255;	// macOS の 1 つの名前の上限（UTF-8）
	constexpr size_t nReserve = 16;			// 設定ファイルの隣に作るファイルの分（sakura.ini.starting など）
	if (nMaxNameBytes < sakura::wstring_to_path(name).native().size()) return true;
	const Text iniPath = ProfileDirectory(name) + Text(sakura::path_to_wstring(GetIniFileName().filename()));
	return _MAX_PATH <= iniPath.size() + nReserve;
}

std::optional<ProfileSettings> ReadProfileSettings()
{
	// 原版 ReadProfSettings（読む前の既定値：nDefaultIndex 0）
	ProfileSettings settings;
	settings.defaultIndex = 0;
	if (!IOProfileSettings(settings, false)) return std::nullopt;
	return settings;
}

bool WriteProfileSettings(const ProfileSettings& settings)
{
	ProfileSettings copy = settings;
	return IOProfileSettings(copy, true);
}

std::optional<Text> SelectStartupProfile(bool showManager, const std::optional<Text>& profileArgument)
{
	// 原版 CDlgProfileMgr::TrySelectProfile
	if (showManager) return std::nullopt;
	// 1.0.2：長すぎて使えない名前のときは、選び直せるようにマネージャを表示する（卡死测试）
	const auto usable = [](const Text& name) { return IsProfileNameTooLong(name) ? std::nullopt : std::optional<Text>(name); };
	if (profileArgument) return usable(*profileArgument);
	const auto settings = ReadProfileSettings();
	if (!settings) return Text();
	if (0 < settings->defaultIndex && settings->defaultIndex <= static_cast<std::int32_t>(settings->profiles.size())) {
		return usable(settings->profiles[settings->defaultIndex - 1]);
	}
	// Mac 版：デフォルトが (default) のときはそのまま起動する（原版はマネージャを表示する）
	if (settings->defaultIndex == 0) return Text();
	return std::nullopt;
}

ProfileNameResult CheckProfileName(const Text& name, const std::vector<Text>& names, std::int32_t skipIndex)
{
	// 原版 CreateProf・RenameProf の確認
	if (name.empty()) return ProfileNameResult::Unchanged;
	if (HasReservedChar(name)) return ProfileNameResult::InvalidChar;
	if (IsProfileNameTooLong(name)) return ProfileNameResult::TooLong;
	for (std::int32_t i = 0; i < static_cast<std::int32_t>(names.size()); ++i) {
		if (i == skipIndex) continue;
		if (0 == wmemicmp(name.c_str(), names[i].c_str())) return ProfileNameResult::Already;
	}
	const Text dir = WithoutLastSlash(ProfileDirectory(name));
	if (IsFileExists(dir.c_str(), true)) return ProfileNameResult::FileExists;
	return ProfileNameResult::Ok;
}

ProfileNameResult RenameProfile(const Text& oldName, const Text& newName, const std::vector<Text>& names, std::int32_t index)
{
	// 原版 RenameProf
	if (newName.empty() || oldName == newName) return ProfileNameResult::Unchanged;
	if (HasReservedChar(newName)) return ProfileNameResult::InvalidChar;
	if (IsProfileNameTooLong(newName)) return ProfileNameResult::TooLong;
	for (std::int32_t i = 0; i < static_cast<std::int32_t>(names.size()); ++i) {
		if (i == index) continue;
		if (0 == wmemicmp(newName.c_str(), names[i].c_str())) return ProfileNameResult::Already;
	}
	const Text oldDir = WithoutLastSlash(ProfileDirectory(oldName));
	const Text newDir = WithoutLastSlash(ProfileDirectory(newName));
	if (IsFileExists(oldDir.c_str(), false)) {
		if (!IsFileExists(oldDir.c_str(), true)) {
			// プロファイル名はディレクトリ
			std::error_code ec;
			std::filesystem::rename(sakura::wstring_to_path(oldDir), sakura::wstring_to_path(newDir), ec);
			if (ec) return ProfileNameResult::RenameFailed;
		} else if (IsFileExists(newDir.c_str(), true)) {
			return ProfileNameResult::FileExists;
		}
	}
	return ProfileNameResult::Ok;
}

} // namespace sakura::core
