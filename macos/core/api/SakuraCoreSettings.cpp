/*! @file
	@brief Mac 版核心库的对外接口の実装：設定の読み書き：導入・共通設定・タイプ別設定一覧・強調キーワード・キー割り当て・メインメニュー・ツールバー・カスタムメニュー

	第 110 步（代码整理第 4 轮）で SakuraCore.cpp から分けた。内容はそのまま、場所だけ移した。
	全体の説明は SakuraCore.cpp の先頭、共通で使うものは SakuraCoreImpl.h。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "StdAfx.h"
#include "SakuraCoreImpl.h"

namespace sakura::core {

// ---------------------------------------------------------------------------
// 导入设置（第 35 步）
// ---------------------------------------------------------------------------

namespace {

//! 用来调用 CShareData_IO 的各节的读写（protected）
class SettingsImportIO : private CShareData_IO {
public:
	//! 现在的历史（MRU、Keys、Grep、Folders、Cmd 这几节）写进 profile
	static void WriteHistory(CDataProfile& profile)
	{
		profile.SetWritingMode();
		ShareData_IO_Mru(profile);
		ShareData_IO_Keys(profile);
		ShareData_IO_Grep(profile);
		ShareData_IO_Folders(profile);
		ShareData_IO_Cmd(profile);
	}
};

//! 读入 path 的 ini。サクラエディタ的设置文件以外（没有 [Common] 的 nCaretType）返回 NotSettingsFile
ImportResult ReadSettingsFile(const Text& path, CDataProfile& profile)
{
	if (path.empty()) return ImportResult::ReadFailed;
	const auto file = sakura::wstring_to_path(path);
	std::error_code ec;
	if (!std::filesystem::is_regular_file(file, ec)) return ImportResult::ReadFailed;
	profile.SetReadingMode();
	if (!profile.ReadProfile(file)) return ImportResult::ReadFailed;
	// 共通設定的第一项（原版 ShareData_IO_Common。旧版本的 ini 也有）
	sakura::wstring value;
	if (!profile.GetProfileData(LTEXT("Common"), LTEXT("nCaretType"), value)) return ImportResult::NotSettingsFile;
	return ImportResult::Imported;
}

} // namespace

ImportResult CheckSettingsFile(const Text& path)
{
	CDataProfile profile;
	return ReadSettingsFile(path, profile);
}

Text SettingsBackupPath()
{
	auto path = GetIniFileName();
	path += ".before-import";
	return Text(sakura::path_to_wstring(path));
}

ImportResult ImportSettings(const Text& path)
{
	if (!IsStarted()) return ImportResult::WriteFailed;
	CDataProfile profile;
	if (const auto r = ReadSettingsFile(path, profile); r != ImportResult::Imported) return r;

	// 导入前的设置：现在的设置写出，留一份备份（sakura.ini.before-import）
	const auto iniPath = GetIniFileName();
	std::error_code ec;
	if (!g_settingsImportPending) {
		CShareData_IO::SaveShareData();
		if (std::filesystem::exists(iniPath, ec)) {
			std::filesystem::copy_file(iniPath, sakura::wstring_to_path(SettingsBackupPath()),
				std::filesystem::copy_options::overwrite_existing, ec);
		}
	}

	// 历史（最近使ったファイル、検索・置換・Grep 的历史等）是这台 Mac 的文件，保留 Mac 的。
	// 除此以外（共通設定、キー割り当て、ツールバー、メインメニュー、タイプ別設定、強調キーワード等）全部用导入的
	SettingsImportIO::WriteHistory(profile);
	std::filesystem::create_directories(iniPath.parent_path(), ec);
	if (!profile.WriteProfile(iniPath, sakura::wstring(LTEXT(" sakura.ini テキストエディタ設定ファイル")))) {
		return ImportResult::WriteFailed;
	}
	// 与在 Windows 版换掉 sakura.ini 相同，重新启动以后生效。在那之前不写出设置
	g_settingsImportPending = true;
	return ImportResult::Imported;
}

bool IsSettingsImportPending() { return g_settingsImportPending; }

bool ResetAllSettings(const Text& backupPath)
{
	if (!IsStarted() || g_settingsImportPending || backupPath.empty()) return false;
	const auto iniPath = GetIniFileName();
	const auto backup = sakura::wstring_to_path(backupPath);
	std::error_code ec;
	// 现在的设置（还没写出的改动也算）写出，留一份备份
	CShareData_IO::SaveShareData();
	if (std::filesystem::exists(iniPath, ec)) {
		if (std::filesystem::exists(backup, ec)) return false;	// 不盖掉以前的备份
		if (!std::filesystem::copy_file(iniPath, backup, ec) || ec) return false;
		// 删掉 sakura.ini：下一次启动时没有设置文件，全部是默认值（与原版相同）
		if (!std::filesystem::remove(iniPath, ec) || ec) return false;
	}
	// 重新启动之前不写出设置（内存里还是恢复前的值）
	g_settingsImportPending = true;
	return true;
}

// ---------------------------------------------------------------------------
// 共通設定的读写（第 39 步）
// ---------------------------------------------------------------------------

namespace {

//! 共通設定的节的读写（CShareData_IO 的 protected 函数）
class CommonSettingIO : private CShareData_IO {
public:
	//! 节的读写。不是共通設定窗口、タイプ別設定窗口用的节时 false
	static bool IO(CDataProfile& profile, sakura::wstring_view section)
	{
		if (const int nType = TypeIndexOfSection(section); 0 <= nType) {
			// タイプ別設定（第 40 步）：Types(N) 与读写 sakura.ini 时相同（ShareData_IO_TypeConfig），
			// 读入后与原版 OK 时相同地换掉这个类型的设置（CPropTypes → CDocTypeManager::SetTypeConfig）
			STypeConfig type;
			if (!CDocTypeManager().GetTypeConfig(CTypeConfig(nType), type)) return false;
			ShareData_IO_TypeConfig(profile, section, type);
			if (profile.IsReadingMode()) {
				type.m_nIdx = nType;
				type.m_nRegexKeyMagicNumber = CRegexKeyword::GetNewMagicNumber();	// 第 8 次全面测试（C25）：正規表現キーワードをコンパイルし直す
				(void)CDocTypeManager().SetTypeConfig(CTypeConfig(nType), type);
			}
		} else if (section == LTEXT("KeyWords")) {
			ShareData_IO_KeyWords(profile);	// 第 40 步：共通設定 > 強調キーワード
		} else if (section == LTEXT("KeyBind")) {
			// 第 41 步：共通設定 > キー割り当て
			::ShareData_IO_KeyBind(profile, GetDllShareData().m_Common.m_sKeyBind, false);
		} else if (section == LTEXT("MainMenu")) {
			ShareData_IO_MainMenu(profile);	// 第 41 步：共通設定 > メインメニュー
		} else if (section == LTEXT("CustMenu")) {
			ShareData_IO_CustMenu(profile);	// 第 41 步：共通設定 > カスタムメニュー
		} else if (section == LTEXT("Toolbar")) {
			CMenuDrawer menuDrawer;			// 第 41 步：共通設定 > ツールバー（プラグインのボタンの番号を探す表）
			ShareData_IO_Toolbar(profile, &menuDrawer);
		} else if (section == LTEXT("Common")) {
			ShareData_IO_Common(profile);
		} else if (section == LTEXT("Nickname")) {
			ShareData_IO_Nickname(profile);
		} else if (section == LTEXT("Statusbar")) {
			ShareData_IO_Statusbar(profile);
		} else if (section == LTEXT("Other")) {
			ShareData_IO_Other(profile);	// 第 44 步：DIFF差分表示の選択肢（nDiffFlgOpt）、キーワード指定タグジャンプの設定と履歴
		} else if (section == LTEXT("Macro")) {
			::ShareData_IO_Macro(profile, GetDllShareData().m_Common.m_sMacro);	// 第 45 步：共通設定 > マクロ（登録マクロ、自動実行、キャンセル確認待ち時間）
		} else if (section == LTEXT("Folders")) {
			ShareData_IO_Folders(profile);	// 第 45 步：マクロ用フォルダー（szMACROFOLDER）
		} else {
			return false;
		}
		return true;
	}

	//! "Types(N)" 的 N（タイプ別設定 的编号）。不是这个形式或没有这个类型时 -1
	static int TypeIndexOfSection(sakura::wstring_view section)
	{
		constexpr sakura::wstring_view prefix = LTEXT("Types(");
		if (section.size() <= prefix.size() + 1 || section.substr(0, prefix.size()) != prefix || section.back() != LCHAR(')')) {
			return -1;
		}
		const auto digits = section.substr(prefix.size(), section.size() - prefix.size() - 1);
		int n = 0;
		for (const auto ch : digits) {
			if (ch < LCHAR('0') || LCHAR('9') < ch || 1000 <= n) return -1;
			n = n * 10 + (ch - LCHAR('0'));
		}
		if (1 < digits.size() && digits.front() == LCHAR('0')) return -1;	// Types(01) 等不是 sakura.ini 的名字
		return n < GetDllShareData().m_nTypesCount ? n : -1;
	}
};

} // namespace

std::optional<Text> GetCommonSetting(const Text& section, const Text& key)
{
	if (!IsStarted()) return std::nullopt;
	CDataProfile profile;
	profile.SetWritingMode();
	if (!CommonSettingIO::IO(profile, section)) return std::nullopt;
	sakura::wstring value;
	if (!profile.GetProfileData(section, key, value)) return std::nullopt;
	return Text(value);
}

bool SetCommonSetting(const Text& section, const Text& key, const Text& value)
{
	return SetCommonSettings(section, { { key, value } });
}

bool SetCommonSettings(const Text& section, const std::vector<std::pair<Text, Text>>& values)
{
	if (!IsStarted()) return false;
	// 这一节现在的值写进 profile（失败时恢复用）
	CDataProfile before;
	before.SetWritingMode();
	if (!CommonSettingIO::IO(before, section)) return false;
	// 再写一次，换这些项，按原版读入（范围限制、ArrNum 以后的项清空等与读 sakura.ini 时相同）
	CDataProfile profile;
	profile.SetWritingMode();
	CommonSettingIO::IO(profile, section);
	for (const auto& [key, value] : values) {
		profile.SetProfileData(section, key, value);
	}
	profile.SetReadingMode();
	CommonSettingIO::IO(profile, section);
	// 读入以后这一节里没有的项目（不存在的项目、ArrNum 以外的 From%02d 等）：失败，恢复原来的值
	CDataProfile after;
	after.SetWritingMode();
	CommonSettingIO::IO(after, section);
	for (const auto& [key, value] : values) {
		sakura::wstring current;
		if (!after.GetProfileData(section, key, current) && !value.empty()) {	// 空的值：列表变短了（第 40 步）
			before.SetReadingMode();
			CommonSettingIO::IO(before, section);
			return false;
		}
	}
	return true;
}

std::int32_t TypeIndexOfExtension(const Text& extension)
{
	if (!IsStarted()) return 0;
	// 原版 CDocTypeManager::GetDocumentTypeOfExt（宏 IsCurTypeExt・IsSameTypeExt）
	return CDocTypeManager().GetDocumentTypeOfExt(extension.c_str()).GetIndex();
}

std::vector<TypeSettingInfo> TypeSettings()
{
	std::vector<TypeSettingInfo> result;
	if (!IsStarted()) return result;
	for (int i = 0; i < GetDllShareData().m_nTypesCount; ++i) {
		const STypeConfigMini* mini = nullptr;
		if (!CDocTypeManager().GetTypeConfigMini(CTypeConfig(i), &mini)) continue;
		result.push_back({ i, Text(mini->m_szTypeName.c_str()), Text(mini->m_szTypeExts.c_str()) });
	}
	return result;
}

std::vector<ColorItemInfo> ColorItems()
{
	std::vector<ColorItemInfo> result;
	for (int i = 0; i < COLORIDX_LAST; ++i) {
		ColorInfo info{};
		GetDefaultColorInfoName(&info, i);
		const DWORD attr = g_ColorAttributeArr[i].fAttribute;
		ColorItemInfo item;
		item.index = i;
		item.name = Text(info.m_szName);
		item.key = Text(LTEXT("C[")) + GetColorNameByIndex(i) + LTEXT("]");
		item.forceDisplay = (attr & COLOR_ATTRIB_FORCE_DISP) != 0;
		item.noText = (attr & COLOR_ATTRIB_NO_TEXT) != 0;
		item.noBack = (attr & COLOR_ATTRIB_NO_BACK) != 0;
		item.noBold = (attr & COLOR_ATTRIB_NO_BOLD) != 0;
		item.noUnderline = (attr & COLOR_ATTRIB_NO_UNDERLINE) != 0;
		result.push_back(std::move(item));
	}
	return result;
}

std::vector<Text> KeywordSetNames()
{
	std::vector<Text> result;
	if (!IsStarted()) return result;
	auto& mgr = GetDllShareData().m_Common.m_sSpecialKeyword.m_CKeyWordSetMgr;
	for (int i = 0; i < mgr.m_nKeyWordSetNum; ++i) {
		result.emplace_back(mgr.GetTypeName(i));
	}
	return result;
}

namespace {

//! 第 nType 个类型的设置加上窗口里的值（[Types(N)] 的项目）。核心库的设置不改
bool TypeConfigWithPending(int nType, const std::vector<std::pair<Text, Text>>& pending, STypeConfig& type)
{
	if (!IsStarted() || !CDocTypeManager().GetTypeConfig(CTypeConfig(nType), type)) return false;
	constexpr auto section = LTEXT("Types");
	CDataProfile profile;
	profile.SetWritingMode();
	ShareData_IO_TypeConfig(profile, section, type);
	for (const auto& [key, value] : pending) {
		profile.SetProfileData(section, key, value);
	}
	profile.SetReadingMode();
	ShareData_IO_TypeConfig(profile, section, type);
	type.m_nIdx = nType;
	for (int i = 0; i < COLORIDX_LAST; ++i) {
		GetDefaultColorInfoName(&type.m_ColorInfoArr[i], i);	// 正規表現キーワードのインポートは色の名前でも探す
	}
	return true;
}

//! 导入后要返回的项目
std::vector<sakura::wstring> TypeSettingFileKeys(TypeSettingFile kind)
{
	std::vector<sakura::wstring> keys;
	switch (kind) {
	case TypeSettingFile::Colors:
		for (int i = 0; i < COLORIDX_LAST; ++i) keys.push_back(strprintf(LTEXT("C[%s]"), GetColorNameByIndex(i)));
		break;
	case TypeSettingFile::RegexKeywords:
		for (int i = 0; i < MAX_REGEX_KEYWORD; ++i) keys.push_back(strprintf(LTEXT("RxKey[%03d]"), i));
		break;
	case TypeSettingFile::KeywordHelp:
		for (int i = 0; i < MAX_KEYHELP_FILE; ++i) keys.push_back(strprintf(LTEXT("KDct[%02d]"), i));
		break;
	}
	return keys;
}

std::unique_ptr<CImpExpManager> TypeSettingFileManager(TypeSettingFile kind, STypeConfig& type)
{
	switch (kind) {
	case TypeSettingFile::Colors: return std::make_unique<CImpExpColors>(type.m_ColorInfoArr);
	case TypeSettingFile::RegexKeywords: return std::make_unique<CImpExpRegex>(type);
	case TypeSettingFile::KeywordHelp: return std::make_unique<CImpExpKeyHelp>(type);
	}
	return nullptr;
}

} // namespace

TypeSettingFileResult ImportTypeSettingFile(TypeSettingFile kind, std::int32_t typeIndex,
	const std::vector<std::pair<Text, Text>>& pending, const Text& path)
{
	TypeSettingFileResult result;
	STypeConfig type;
	if (!TypeConfigWithPending(typeIndex, pending, type)) return result;
	auto manager = TypeSettingFileManager(kind, type);
	sakura::wstring message;
	try {
		result.succeeded = manager && manager->Import(sakura::wstring(path), message);
	} catch (...) {
		// BOM のないファイルは Shift_JIS として読む（原版 CTextInputStream）。変換できない文字があると Mac 版の変換は例外になる
		result.succeeded = false;
		message = LS(STR_IMPEXP_ERR_FILEOPEN) + sakura::wstring(path);
	}
	result.message = Text(message);
	if (!result.succeeded) return result;
	// 读入以后的值（sakura.ini 的写法）
	constexpr auto section = LTEXT("Types");
	CDataProfile profile;
	profile.SetWritingMode();
	ShareData_IO_TypeConfig(profile, section, type);
	for (const auto& key : TypeSettingFileKeys(kind)) {
		sakura::wstring value;
		(void)profile.GetProfileData(section, key, value);
		result.values.emplace_back(Text(key), Text(value));
	}
	return result;
}

TypeSettingFileResult ExportTypeSettingFile(TypeSettingFile kind, std::int32_t typeIndex,
	const std::vector<std::pair<Text, Text>>& pending, const Text& path)
{
	TypeSettingFileResult result;
	STypeConfig type;
	if (!TypeConfigWithPending(typeIndex, pending, type)) return result;
	auto manager = TypeSettingFileManager(kind, type);
	sakura::wstring message;
	try {
		result.succeeded = manager && manager->Export(sakura::wstring(path), message);
	} catch (...) {
		result.succeeded = false;
		message = LS(STR_IMPEXP_ERR_EXPORT) + sakura::wstring(path);
	}
	result.message = Text(message);
	return result;
}

// ---------------------------------------------------------------------------
// タイプ別設定一覧（第 40 步。原版 CDlgTypeList）
// ---------------------------------------------------------------------------

std::int32_t MaxTypeSettings() { return MAX_TYPES; }

std::int32_t AddTypeSetting()
{
	if (!IsStarted()) return -1;
	const int nNew = GetDllShareData().m_nTypesCount;
	return CDocTypeManager().AddTypeConfig(CTypeConfig(nNew)) ? nNew : -1;
}

std::int32_t CopyTypeSetting(std::int32_t index)
{
	// 原版 CDlgTypeList::CopyType
	if (!IsStarted()) return -1;
	const int nNewTypeIndex = GetDllShareData().m_nTypesCount;
	STypeConfig type;
	if (!CDocTypeManager().GetTypeConfig(CTypeConfig(index), type)) return -1;
	int n = 1;
	bool bUpdate = true;
	for (int i = 0; i < nNewTypeIndex; i++) {
		if (bUpdate) {
			WCHAR* p = nullptr;
			for (int k = (int)wcslen(type.m_szTypeName) - 1; 0 <= k; k--) {
				if (WCODE::Is09(type.m_szTypeName[k])) {
					p = &type.m_szTypeName[k];
				} else {
					break;
				}
			}
			if (p) {
				n = _wtoi(p) + 1;
				*p = LCHAR('\0');
			} else {
				n++;
			}
			WCHAR szNum[12];
			auto_sprintf(szNum, LTEXT("%d"), n);
			const auto nLen = int(wcslen(szNum));
			WCHAR szTemp[std::size(type.m_szTypeName) + 12];
			wcscpy(szTemp, type.m_szTypeName);
			const auto nTempLen = int(wcslen(szTemp));
			CNativeW cmem;
			LimitStringLengthW(szTemp, nTempLen, int(std::size(type.m_szTypeName)) - nLen - 1, cmem);
			wcscpy(type.m_szTypeName, cmem.GetStringPtr());
			wcscat(type.m_szTypeName, szNum);
			bUpdate = false;
		}
		const STypeConfigMini* typeMini = nullptr;
		if (!CDocTypeManager().GetTypeConfigMini(CTypeConfig(i), &typeMini)) continue;
		if (wcscmp(typeMini->m_szTypeName, type.m_szTypeName) == 0) {
			i = -1;
			bUpdate = true;
		}
	}
	if (!CDocTypeManager().AddTypeConfig(CTypeConfig(nNewTypeIndex))) return -1;
	type.m_id = int(::GetTickCount64() & 0x3fffffff) + nNewTypeIndex * 0x10000;
	type.m_nIdx = nNewTypeIndex;
	type.m_nRegexKeyMagicNumber = CRegexKeyword::GetNewMagicNumber();
	CDocTypeManager().SetTypeConfig(CTypeConfig(nNewTypeIndex), type);
	return nNewTypeIndex;
}

bool DeleteTypeSetting(std::int32_t index)
{
	if (!IsStarted() || index <= 0) return false;
	return CDocTypeManager().DelTypeConfig(CTypeConfig(index));
}

std::int32_t MoveTypeSetting(std::int32_t index, bool up)
{
	// 原版 CDlgTypeList::UpType / DownType：「基本」は動かない
	if (!IsStarted() || index <= 0) return -1;
	const int other = up ? index - 1 : index + 1;
	if (other <= 0 || GetDllShareData().m_nTypesCount <= other) return -1;
	auto type1 = std::make_unique<STypeConfig>();
	auto type2 = std::make_unique<STypeConfig>();
	CDocTypeManager().GetTypeConfig(CTypeConfig(index), *type1);
	CDocTypeManager().GetTypeConfig(CTypeConfig(other), *type2);
	type1->m_nIdx = other;
	type2->m_nIdx = index;
	CDocTypeManager().SetTypeConfig(CTypeConfig(index), *type2);
	CDocTypeManager().SetTypeConfig(CTypeConfig(other), *type1);
	return other;
}

Text InitializeTypeSetting(std::int32_t index)
{
	// 原版 CDlgTypeList::InitializeType（確認は画面側）
	if (!IsStarted()) return {};
	const STypeConfigMini* typeMini = nullptr;
	if (!CDocTypeManager().GetTypeConfigMini(CTypeConfig(index), &typeMini)) return {};
	const int iDocType = CDocTypeManager().GetDocumentTypeOfId(typeMini->m_id).GetIndex();
	if (iDocType < 0) return {};
	auto type = std::make_unique<STypeConfig>();
	if (0 != iDocType) {
		CDocTypeManager().GetTypeConfig(CTypeConfig(0), *type);	// 基本をコピー
		int nNameNum = iDocType + 1;
		bool bUpdate = true;
		for (int i = 1; i < GetDllShareData().m_nTypesCount; i++) {
			if (bUpdate) {
				auto_sprintf(type->m_szTypeName, LS(STR_DLGTYPELIST_SETNAME), nNameNum);
				nNameNum++;
				bUpdate = false;
			}
			if (iDocType == i) continue;
			const STypeConfigMini* typeMini2 = nullptr;
			if (!CDocTypeManager().GetTypeConfigMini(CTypeConfig(i), &typeMini2)) continue;
			if (wcscmp(typeMini2->m_szTypeName, type->m_szTypeName) == 0) {
				i = 0;
				bUpdate = true;
			}
		}
		type->m_szTypeExts[0] = LCHAR('\0');
		type->m_nIdx = iDocType;
		type->m_id = int(::GetTickCount64() & 0x3fffffff) + iDocType * 0x10000;
		type->m_nRegexKeyMagicNumber = CRegexKeyword::GetNewMagicNumber();
	} else {
		CType_Basis basis;
		basis.InitTypeConfig(0, *type);
	}
	CDocTypeManager().SetTypeConfig(CTypeConfig(iDocType), *type);
	return Text(type->m_szTypeName.c_str());
}

namespace {

//! インポート・エクスポートのフォルダー（原版 CImpExpManager::SetImportFolder。キーワード・色のファイルはここ）
void SetImportFolderOf(const Text& path)
{
	auto& folder = GetDllShareData().m_sHistory.m_szIMPORTFOLDER;
	::SplitPath_FolderAndFile(path.c_str(), folder, nullptr);
	wcscat_s(folder, LTEXT("/"));
}

} // namespace

TypeSettingFileInfo CheckTypeSettingFile(const Text& path)
{
	TypeSettingFileInfo info;
	if (!IsStarted()) return info;
	STypeConfig type;
	CImpExpType imp(0, type, nullptr);
	sakura::wstring message;
	try {
		info.succeeded = imp.ImportAscertain(nullptr, nullptr, sakura::wstring(path), message);
	} catch (...) {
		info.succeeded = false;
		message = LS(STR_IMPEXP_ERR_FILEOPEN) + sakura::wstring(path);
	}
	info.message = Text(message);
	if (!info.succeeded) return info;
	sakura::wstring name, version;
	int nStructureVersion = 0;
	imp.GetFileInfoMac(name, version, nStructureVersion);
	info.typeName = Text(name);
	info.version = Text(version);
	info.structureVersion = nStructureVersion;
	info.versionDiffers = static_cast<unsigned int>(nStructureVersion) != GetDllShareData().m_vStructureVersion;
	for (const auto& file : imp.GetKeywordFilesMac()) info.keywordFiles.push_back(Text(file));
	// 同じフォルダーの *.col（原版 CDlgTypeAscertain::SetData）
	std::error_code ec;
	const auto dir = sakura::wstring_to_path(path).parent_path();
	for (const auto& entry : std::filesystem::directory_iterator(dir, ec)) {
		if (entry.is_regular_file(ec) && entry.path().extension() == ".col") {
			info.colorFiles.push_back(Text(sakura::path_to_wstring(entry.path().filename())));
		}
	}
	std::sort(info.colorFiles.begin(), info.colorFiles.end());
	return info;
}

TypeSettingImportResult ImportTypeSetting(const Text& path, std::int32_t index, const TypeSettingImportChoice& choice)
{
	// 原版 CDlgTypeList::Import
	TypeSettingImportResult result;
	if (!IsStarted()) return result;
	const STypeConfigMini* typeMini = nullptr;
	if (!CDocTypeManager().GetTypeConfigMini(CTypeConfig(index), &typeMini)) return result;
	const int id = typeMini->m_id;
	STypeConfig type;
	CDocTypeManager().GetTypeConfig(CTypeConfig(0), type);
	CImpExpType imp(index, type, nullptr);
	sakura::wstring message;
	try {
		if (!imp.ImportAscertain(nullptr, nullptr, sakura::wstring(path), message)) {
			result.message = Text(message);
			return result;
		}
		SetImportFolderOf(path);
		int nColorType = choice.colorType;
		if (!choice.colorFile.empty()) nColorType = MAX_TYPES;
		imp.SetAscertainResultMac(nColorType, sakura::wstring(choice.colorFile), choice.addNew);
		if (!imp.Import(sakura::wstring(path), message)) {
			result.message = Text(message);
			return result;
		}
	} catch (...) {
		result.message = Text(LS(STR_IMPEXP_ERR_FILEOPEN) + sakura::wstring(path));
		return result;
	}
	int nIdx;
	if (choice.addNew) {
		nIdx = AddTypeSetting();
		if (nIdx < 0) return result;
	} else {
		nIdx = CDocTypeManager().GetDocumentTypeOfId(id).GetIndex();
		if (nIdx < 0) return result;
	}
	type.m_nIdx = nIdx;
	type.m_nRegexKeyMagicNumber = CRegexKeyword::GetNewMagicNumber();
	CDocTypeManager().SetTypeConfig(CTypeConfig(nIdx), type);
	result.succeeded = true;
	result.message = Text(message);
	result.index = nIdx;
	result.added = choice.addNew;
	return result;
}

TypeSettingFileResult ExportTypeSetting(std::int32_t index, const Text& path)
{
	TypeSettingFileResult result;
	if (!IsStarted()) return result;
	STypeConfig type;
	if (!CDocTypeManager().GetTypeConfig(CTypeConfig(index), type)) return result;
	CImpExpType imp(index, type, nullptr);
	imp.SetBaseName(sakura::wstring(type.m_szTypeName.c_str()));
	SetImportFolderOf(path);
	sakura::wstring message;
	try {
		result.succeeded = imp.Export(sakura::wstring(path), message);
	} catch (...) {
		result.succeeded = false;
		message = LS(STR_IMPEXP_ERR_EXPORT) + sakura::wstring(path);
	}
	result.message = Text(message);
	return result;
}

bool TypeSettingHasKeywordFiles(std::int32_t index)
{
	if (!IsStarted()) return false;
	STypeConfig type;
	if (!CDocTypeManager().GetTypeConfig(CTypeConfig(index), type)) return false;
	return std::any_of(std::begin(type.m_nKeyWordSetIdx), std::end(type.m_nKeyWordSetIdx), [](int set) { return set >= 0; });
}

// ---------------------------------------------------------------------------
// 共通設定 > 強調キーワード（第 40 步）
// ---------------------------------------------------------------------------

struct KeywordSetEditor::Impl {
	std::unique_ptr<CommonSetting> common;	//!< 原版 CPropCommon::m_Common と同じ複製（CImpExpKeyWord はこれを使う）
	int initialSetCount = 0;				//!< 作ったときのセット数（減ったセットの項目を空にする）
	CKeyWordSetMgr& Mgr() { return common->m_sSpecialKeyword.m_CKeyWordSetMgr; }
	const CKeyWordSetMgr& Mgr() const { return common->m_sSpecialKeyword.m_CKeyWordSetMgr; }
	bool Valid(int set) const { return 0 <= set && set < Mgr().m_nKeyWordSetNum; }
};

KeywordSetEditor::KeywordSetEditor() : m_impl(std::make_unique<Impl>()) {}
KeywordSetEditor::~KeywordSetEditor() = default;

std::unique_ptr<KeywordSetEditor> KeywordSetEditor::Create()
{
	if (!IsStarted()) return nullptr;
	std::unique_ptr<KeywordSetEditor> editor(new KeywordSetEditor());
	editor->m_impl->common = std::make_unique<CommonSetting>(GetDllShareData().m_Common);
	editor->m_impl->initialSetCount = editor->m_impl->Mgr().m_nKeyWordSetNum;
	return editor;
}

std::int32_t KeywordSetEditor::SetCount() const { return m_impl->Mgr().m_nKeyWordSetNum; }

Text KeywordSetEditor::SetName(std::int32_t set) const
{
	return m_impl->Valid(set) ? Text(const_cast<CKeyWordSetMgr&>(m_impl->Mgr()).GetTypeName(set)) : Text();
}

bool KeywordSetEditor::IsCaseSensitive(std::int32_t set) const
{
	return m_impl->Valid(set) && const_cast<CKeyWordSetMgr&>(m_impl->Mgr()).GetKeyWordCase(set);
}

std::int32_t KeywordSetEditor::CurrentSet() const
{
	const auto& mgr = m_impl->Mgr();
	if (mgr.m_nKeyWordSetNum <= 0) return -1;
	return std::clamp(mgr.m_nCurrentKeyWordSetIdx, 0, mgr.m_nKeyWordSetNum - 1);
}

void KeywordSetEditor::SetCurrentSet(std::int32_t set)
{
	if (m_impl->Valid(set)) m_impl->Mgr().m_nCurrentKeyWordSetIdx = set;
}

std::vector<KeywordSetEditor::Keyword> KeywordSetEditor::Keywords(std::int32_t set) const
{
	std::vector<Keyword> result;
	if (!m_impl->Valid(set)) return result;
	auto& mgr = const_cast<CKeyWordSetMgr&>(m_impl->Mgr());
	for (int i = 0; i < mgr.GetKeyWordNum(set); ++i) {
		result.push_back({ i, Text(mgr.GetKeyWord(set, i)) });
	}
	std::stable_sort(result.begin(), result.end(), [](const Keyword& a, const Keyword& b) { return a.text < b.text; });
	return result;
}

std::int32_t KeywordSetEditor::FreeCount(std::int32_t set) const
{
	if (!m_impl->Valid(set)) return 0;
	auto& mgr = const_cast<CKeyWordSetMgr&>(m_impl->Mgr());
	// 原版 DispKeywordCount：確保済みの空き + 未割り当て
	return mgr.GetAllocSize(set) - mgr.GetKeyWordNum(set) + mgr.GetFreeSize();
}

bool KeywordSetEditor::CanAddKeyword(std::int32_t set) const
{
	return m_impl->Valid(set) && const_cast<CKeyWordSetMgr&>(m_impl->Mgr()).CanAddKeyWord(set);
}

bool KeywordSetEditor::AddSet(const Text& name)
{
	auto& mgr = m_impl->Mgr();
	if (MAX_SETNUM <= mgr.m_nKeyWordSetNum || name.empty()) return false;
	if (!mgr.AddKeyWordSet(name.c_str(), false)) return false;
	mgr.m_nCurrentKeyWordSetIdx = mgr.m_nKeyWordSetNum - 1;
	return true;
}

bool KeywordSetEditor::DeleteSet(std::int32_t set)
{
	if (!m_impl->Valid(set)) return false;
	return m_impl->Mgr().DelKeyWordSet(set);
}

void KeywordSetEditor::RenameSet(std::int32_t set, const Text& name)
{
	if (m_impl->Valid(set) && !name.empty()) m_impl->Mgr().SetTypeName(set, name.c_str());
}

void KeywordSetEditor::SetCaseSensitive(std::int32_t set, bool on)
{
	if (m_impl->Valid(set)) m_impl->Mgr().SetKeyWordCase(set, on ? 1 : 0);
}

std::int32_t KeywordSetEditor::AddKeyword(std::int32_t set, const Text& keyword)
{
	if (!m_impl->Valid(set)) return 1;
	return m_impl->Mgr().AddKeyWord(set, keyword.c_str());
}

bool KeywordSetEditor::UpdateKeyword(std::int32_t set, std::int32_t index, const Text& keyword)
{
	if (!m_impl->Valid(set)) return false;
	return m_impl->Mgr().UpdateKeyWord(set, index, keyword.c_str()) != nullptr;
}

void KeywordSetEditor::DeleteKeyword(std::int32_t set, std::int32_t index)
{
	if (m_impl->Valid(set)) m_impl->Mgr().DelKeyWord(set, index);
}

std::int32_t KeywordSetEditor::Clean(std::int32_t set)
{
	return m_impl->Valid(set) ? m_impl->Mgr().CleanKeyWords(set) : 0;
}

bool KeywordSetEditor::Import(std::int32_t set, const Text& path, Text& message)
{
	if (!m_impl->Valid(set)) return false;
	bool bCase = false;	// 原版 Import_List_KeyWord：ファイルに CASE がなければ区別しない
	CImpExpKeyWord cImpExpKeyWord(*m_impl->common, set, bCase);
	sakura::wstring msg;
	bool ok = false;
	try {
		ok = cImpExpKeyWord.Import(sakura::wstring(path), msg);
	} catch (...) {
		ok = false;
		msg = LS(STR_IMPEXP_ERR_FILEOPEN) + sakura::wstring(path);
	}
	message = Text(msg);
	return ok;
}

bool KeywordSetEditor::Export(std::int32_t set, const Text& path, Text& message)
{
	if (!m_impl->Valid(set)) return false;
	bool bCase = m_impl->Mgr().GetKeyWordCase(set);
	CImpExpKeyWord cImpExpKeyWord(*m_impl->common, set, bCase);
	sakura::wstring msg;
	bool ok = false;
	try {
		ok = cImpExpKeyWord.Export(sakura::wstring(path), msg);
	} catch (...) {
		ok = false;
		msg = LS(STR_IMPEXP_ERR_EXPORT) + sakura::wstring(path);
	}
	message = Text(msg);
	return ok;
}

std::vector<std::pair<Text, Text>> KeywordSetEditor::IniValues() const
{
	// 原版 ShareData_IO_KeyWords の書き込みと同じ
	auto& mgr = const_cast<CKeyWordSetMgr&>(m_impl->Mgr());
	constexpr auto section = LTEXT("KeyWords");
	CDataProfile profile;
	profile.SetWritingMode();
	int nCurrent = mgr.m_nCurrentKeyWordSetIdx;
	int nSetNum = mgr.m_nKeyWordSetNum;
	profile.IOProfileData(section, LTEXT("nCurrentKeyWordSetIdx"), nCurrent);
	profile.IOProfileData(section, LTEXT("nKeyWordSetNum"), nSetNum);
	std::vector<sakura::wstring> keys = { LTEXT("nCurrentKeyWordSetIdx"), LTEXT("nKeyWordSetNum") };
	const int nKeys = std::max(nSetNum, m_impl->initialSetCount);
	for (int i = 0; i < nKeys; ++i) {
		const auto sn = strprintf(LTEXT("szSN[%02d]"), i), cs = strprintf(LTEXT("nCASE[%02d]"), i);
		const auto kwn = strprintf(LTEXT("nKWN[%02d]"), i), size = strprintf(LTEXT("szKW[%02d].Size"), i);
		const auto kw = strprintf(LTEXT("szKW[%02d]"), i);
		keys.insert(keys.end(), { sn, cs, kwn, size, kw });
		if (nSetNum <= i) continue;	// 減ったセット：空の値
		profile.IOProfileData(section, sn, StringBufferW(mgr.m_szSetNameArr[i]));
		profile.IOProfileData(section, cs, mgr.m_bKEYWORDCASEArr[i]);
		profile.IOProfileData(section, kwn, mgr.m_nKeyWordNumArr[i]);
		sakura::wstring strMem;
		for (int j = 0; j < mgr.m_nKeyWordNumArr[i]; ++j) {
			strMem += mgr.GetKeyWord(i, j);
			strMem += LCHAR('\t');
		}
		auto nMemLen = static_cast<int>(strMem.length() + 1);
		profile.IOProfileData(section, size, nMemLen);
		profile.IOProfileData(section, kw, strMem);
	}
	std::vector<std::pair<Text, Text>> result;
	for (const auto& key : keys) {
		sakura::wstring value;
		(void)profile.GetProfileData(section, key, value);
		result.emplace_back(Text(key), Text(value));
	}
	return result;
}

// ---------------------------------------------------------------------------
// 共通設定 > キー割り当て・メインメニュー・ツールバー・カスタムメニュー（第 41 步）
// ---------------------------------------------------------------------------

struct CommandSettingsEditor::Impl {
	std::unique_ptr<CommonSetting> common;	//!< 原版 CPropCommon::m_Common と同じ複製
	CFuncLookup lookup;						//!< 原版 CPropCommon::m_cLookup（この複製を見る）
	int initialMainMenuNum = 0;				//!< 作ったときのメインメニューの項目数（減った MM[nnn] を空にする）
	std::array<int, MAX_CUSTOM_MENU> initialCustMenuNum{};	//!< 同じくカスタムメニューの項目数
	int initialToolbarNum = 0;				//!< 同じくツールバーのボタン数
	std::unique_ptr<CMenuDrawer> menuDrawer = std::make_unique<CMenuDrawer>();	//!< ツールバーのボタン表（原版 m_pcMenuDrawer）
	bool ValidCustMenu(int menu) const { return 0 <= menu && menu < MAX_CUSTOM_MENU; }
	CommonSetting_KeyBind& KeyBind() { return common->m_sKeyBind; }
	const CommonSetting_KeyBind& KeyBind() const { return common->m_sKeyBind; }
	bool ValidKey(int key) const { return 0 <= key && key < KeyBind().m_nKeyNameArrNum; }
};

CommandSettingsEditor::CommandSettingsEditor() : m_impl(std::make_unique<Impl>()) {}
CommandSettingsEditor::~CommandSettingsEditor() = default;

std::unique_ptr<CommandSettingsEditor> CommandSettingsEditor::Create()
{
	if (!IsStarted()) return nullptr;
	std::unique_ptr<CommandSettingsEditor> editor(new CommandSettingsEditor());
	auto& impl = *editor->m_impl;
	impl.common = std::make_unique<CommonSetting>(GetDllShareData().m_Common);
	impl.lookup.Init(impl.common->m_sMacro.m_MacroTable, impl.common.get());
	impl.initialMainMenuNum = impl.common->m_sMainMenu.m_nMainMenuNum;
	for (int i = 0; i < MAX_CUSTOM_MENU; ++i) impl.initialCustMenuNum[i] = impl.common->m_sCustomMenu.m_nCustMenuItemNumArr[i];
	impl.initialToolbarNum = impl.common->m_sToolBar.m_nToolBarButtonNum;
	return editor;
}

std::vector<Text> CommandSettingsEditor::FunctionCategories() const
{
	std::vector<Text> result;
	// 第 67 步：最後の「プラグイン」（CFuncLookup の LUOFFSET_PLUGIN）は Mac 版にないので出さない
	for (int i = 0; i < m_impl->lookup.GetCategoryCount() - 1; ++i) {
		const WCHAR* name = m_impl->lookup.Category2Name(i);
		result.emplace_back(name ? name : LTEXT(""));
	}
	return result;
}

std::vector<FunctionInfo> CommandSettingsEditor::Functions(std::int32_t category) const
{
	// 原版 CFuncLookup::SetListItem
	std::vector<FunctionInfo> result;
	const int n = m_impl->lookup.GetItemCount(category);
	for (int i = 0; i < n; ++i) {
		const EFunctionCode code = m_impl->lookup.Pos2FuncCode(category, i);
		if (code == F_DISABLE) continue;
		if (IsHiddenFunction(code)) continue;	// 第 67 步：Mac 版で隠す機能
		WCHAR label[256];
		m_impl->lookup.Pos2FuncName(category, i, label, std::size(label));
		result.push_back({ static_cast<FunctionCode>(code), Text(label) });
	}
	return result;
}

Text CommandSettingsEditor::FunctionName(FunctionCode code) const
{
	WCHAR label[256];
	m_impl->lookup.Funccode2Name(code, label, std::size(label));
	return Text(label);
}

std::int32_t CommandSettingsEditor::KeyCount() const { return m_impl->KeyBind().m_nKeyNameArrNum; }

Text CommandSettingsEditor::KeyName(std::int32_t key) const
{
	return m_impl->ValidKey(key) ? Text(m_impl->KeyBind().m_pKeyNameArr[key].m_szKeyName) : Text();
}

FunctionCode CommandSettingsEditor::KeyFunction(std::int32_t key, std::uint8_t modifiers) const
{
	if (!m_impl->ValidKey(key) || 8 <= modifiers) return 0;
	return m_impl->KeyBind().m_pKeyNameArr[key].m_nFuncCodeArr[modifiers];
}

void CommandSettingsEditor::SetKeyFunction(std::int32_t key, std::uint8_t modifiers, FunctionCode code)
{
	if (!m_impl->ValidKey(key) || 8 <= modifiers) return;
	m_impl->KeyBind().m_pKeyNameArr[key].m_nFuncCodeArr[modifiers] = static_cast<EFunctionCode>(code);
}

std::vector<Text> CommandSettingsEditor::AssignedKeys(FunctionCode code) const
{
	auto& keyBind = m_impl->KeyBind();
	CNativeW** list = nullptr;
	const int n = CKeyBind::GetKeyStrList(nullptr, keyBind.m_nKeyNameArrNum, keyBind.m_pKeyNameArr,
		&list, code, FALSE);	// 原版：デフォルト機能は取得しない
	std::vector<Text> result;
	for (int i = 0; i < n; ++i) {
		result.emplace_back(list[i]->GetStringPtr());
		delete list[i];
	}
	delete[] list;
	return result;
}

namespace {

bool RunImpExp(CImpExpManager& manager, bool import, const Text& path, Text& message)
{
	sakura::wstring msg;
	bool ok = false;
	try {
		ok = import ? manager.Import(sakura::wstring(path), msg) : manager.Export(sakura::wstring(path), msg);
	} catch (...) {
		ok = false;
		msg = (import ? LS(STR_IMPEXP_ERR_FILEOPEN) : LS(STR_IMPEXP_ERR_EXPORT)) + sakura::wstring(path);
	}
	message = Text(msg);
	return ok;
}

} // namespace

bool CommandSettingsEditor::ImportKeyBind(const Text& path, Text& message)
{
	CImpExpKeybind manager(*m_impl->common);
	return RunImpExp(manager, true, path, message);
}

bool CommandSettingsEditor::ExportKeyBind(const Text& path, Text& message)
{
	CImpExpKeybind manager(*m_impl->common);
	return RunImpExp(manager, false, path, message);
}

// ----- メインメニュー -----

namespace {

//! 原版 RemoveAmpersand：「&&」を「&」に
sakura::wstring RemoveDoubleAmpersand(sakura::wstring label)
{
	for (size_t pos = 0; (pos = label.find(LCHAR('&'), pos)) != sakura::wstring::npos; ++pos) {
		if (pos + 1 < label.size() && label[pos + 1] == LCHAR('&')) label.erase(pos, 1);
	}
	return label;
}

//! 原版 SupplementAmpersand：「&」を「&&」に
sakura::wstring DoubleAmpersand(sakura::wstring label)
{
	for (size_t pos = 0; (pos = label.find(LCHAR('&'), pos)) != sakura::wstring::npos; pos += 2) {
		if (pos + 1 >= label.size() || label[pos + 1] != LCHAR('&')) label.replace(pos, 1, LTEXT("&&"));
	}
	return label;
}

} // namespace

bool IsHiddenFunction(FunctionCode code)
{
	switch (code) {
	case F_ACTIVATE_SQLPLUS:
	case F_PLSQL_COMPILE_ON_SQLPLUS:
	case F_OPEN_COMMAND_PROMPT:
	case F_OPEN_COMMAND_PROMPT_AS_ADMIN:
	case F_OPEN_POWERSHELL:
	case F_OPEN_POWERSHELL_AS_ADMIN:
	case F_EXECMD_DIALOG:
	case F_EXECMD:
	case F_EXTHELP1:
	case F_EXTHTMLHELP:
	case F_OPTION_PLUGIN:
	case F_PLUGIN_LIST:
		return true;
	default:
		return F_PLUGCOMMAND_FIRST <= code && code < F_PLUGCOMMAND_LAST;
	}
}

std::vector<CommandSettingsEditor::MainMenuEntry> CommandSettingsEditor::MainMenuEntries() const
{
	// 原版 CPropMainMenu::SetData
	std::vector<MainMenuEntry> result;
	const auto& menu = m_impl->common->m_sMainMenu;
	const int n = std::clamp<int>(menu.m_nMainMenuNum, 0, MAX_MAINMENU);
	for (int i = 0; i < n; ++i) {
		const CMainMenu& m = menu.m_cMainMenuTbl[i];
		MainMenuEntry entry;
		entry.level = m.m_nLevel;
		entry.code = m.m_nFunc;
		switch (m.m_nType) {
		case T_LEAF: {
			WCHAR label[256 + 10];
			m_impl->lookup.Funccode2Name(m.m_nFunc, label, std::size(label));
			entry.name = Text(label);
			break;
		}
		case T_SEPARATOR:
			entry.name = Text(LS(STR_PROPCOMMAINMENU_SEP));
			break;
		case T_SPECIAL:
			entry.name = Text(LS(m.m_nFunc));
			break;
		case T_NODE:
			entry.isNode = true;
			entry.name = Text(m.m_nFunc == F_NODE ? RemoveDoubleAmpersand(sakura::wstring(m.m_sName.c_str())) : sakura::wstring(LS(m.m_nFunc)));
			break;
		}
		entry.accessKey = Text(m.m_sKey.c_str());
		result.push_back(std::move(entry));
	}
	// 第 67 步：Mac 版で隠す機能は設定画面にも出さない（OK で書き戻すと除かれる）
	return RemoveHiddenFunctions(result, [](const MainMenuEntry& e) { return e.level; },
		[](const MainMenuEntry& e) { return !e.isNode && e.code == F_SEPARATOR; },
		[](const MainMenuEntry& e) { return !e.isNode && IsHiddenFunction(e.code); });
}

bool CommandSettingsEditor::MainMenuKeyParentheses() const { return m_impl->common->m_sMainMenu.m_bMainMenuKeyParentheses; }

bool CommandSettingsEditor::SetMainMenu(const std::vector<MainMenuEntry>& entries, bool keyParentheses)
{
	// 原版 CPropMainMenu::GetData / GetDataTree
	auto& menu = m_impl->common->m_sMainMenu;
	menu.m_bMainMenuKeyParentheses = keyParentheses;
	menu.m_nMainMenuNum = 0;
	std::fill(std::begin(menu.m_nMenuTopIdx), std::end(menu.m_nMenuTopIdx), -1);
	bool optionOk = false;
	int topCount = 0;
	std::optional<int> skipDeeperThan;	// 菜单栏の項目が多すぎるとき：その項目と下位項目は入れない（原版の continue）
	for (const auto& entry : entries) {
		if (skipDeeperThan) {
			if (entry.level > *skipDeeperThan) continue;
			skipDeeperThan.reset();
		}
		if (menu.m_nMainMenuNum >= MAX_MAINMENU) return false;
		if (entry.level == 0) {
			if (topCount >= MAX_MAINMENU_TOP) {
				skipDeeperThan = 0;
				continue;
			}
			menu.m_nMenuTopIdx[topCount++] = menu.m_nMainMenuNum;
		}
		CMainMenu& m = menu.m_cMainMenuTbl[menu.m_nMainMenuNum++];
		m.m_sName = LTEXT("");
		const auto code = static_cast<EFunctionCode>(entry.code);
		if (code == F_NODE) {
			m.m_nType = T_NODE;
			m.m_sName = DoubleAmpersand(sakura::wstring(entry.name)).substr(0, MAX_MAIN_MENU_NAME_LEN).c_str();
		} else if (code == F_SEPARATOR) {
			m.m_nType = T_SEPARATOR;
		} else if (entry.isNode) {
			m.m_nType = T_NODE;	// 名前はリソースから
		} else if (F_SPECIAL_FIRST <= code && code <= F_SPECIAL_LAST) {
			m.m_nType = T_SPECIAL;
		} else {
			if (code == F_OPTION) optionOk = true;
			m.m_nType = T_LEAF;
		}
		m.m_nFunc = code;
		m.m_sKey = sakura::wstring(entry.accessKey).substr(0, 1).c_str();
		m.m_nLevel = entry.level;
	}
	if (!optionOk) {
		// 「共通設定」が無いと設定を変えられなくなるので最後に追加（原版 auto_add）
		int level = 0;
		if (topCount < MAX_MAINMENU_TOP && menu.m_nMainMenuNum + 1 < MAX_MAINMENU) {
			menu.m_nMenuTopIdx[topCount++] = menu.m_nMainMenuNum;
			CMainMenu& node = menu.m_cMainMenuTbl[menu.m_nMainMenuNum++];
			node.m_nType = T_NODE;
			node.m_nFunc = F_NODE;
			node.m_sName = LTEXT("auto_add");
			node.m_sKey = LTEXT("");
			node.m_nLevel = level++;
		} else {
			level = 1;
		}
		if (menu.m_nMainMenuNum >= MAX_MAINMENU) return false;
		CMainMenu& option = menu.m_cMainMenuTbl[menu.m_nMainMenuNum++];
		option.m_nType = T_LEAF;
		option.m_nFunc = F_OPTION;
		option.m_sName = LTEXT("");
		option.m_sKey = LTEXT("");
		option.m_nLevel = level;
	}
	return true;
}

void CommandSettingsEditor::InitializeMainMenu()
{
	// 原版 IDC_BUTTON_INITIALIZE
	CDataProfile profile;
	std::vector<sakura::wstring> data;
	profile.SetReadingMode();
	profile.ReadProfileRes(MAKEINTRESOURCE(IDR_MENU1), MAKEINTRESOURCE(ID_RC_TYPE_INI), &data);
	CShareData_IO::IO_MainMenu(profile, &data, m_impl->common->m_sMainMenu, false);
}

Text CommandSettingsEditor::SpecialFunctionCategory() const { return Text(LS(STR_SPECIAL_FUNC)); }

std::vector<FunctionInfo> CommandSettingsEditor::SpecialFunctions() const
{
	std::vector<FunctionInfo> result;
	for (int i = 0; i < nsFuncCode::nFuncList_Special_Num; ++i) {
		const auto code = nsFuncCode::pnFuncList_Special[i];
		if (IsHiddenFunction(code)) continue;	// 第 67 步：プラグインコマンドリスト
		result.push_back({ static_cast<FunctionCode>(code), Text(LS(code)) });
	}
	return result;
}

bool CommandSettingsEditor::ImportMainMenu(const Text& path, Text& message)
{
	CImpExpMainMenu manager(*m_impl->common);
	return RunImpExp(manager, true, path, message);
}

bool CommandSettingsEditor::ExportMainMenu(const Text& path, Text& message)
{
	CImpExpMainMenu manager(*m_impl->common);
	return RunImpExp(manager, false, path, message);
}

// ----- カスタムメニュー -----

std::int32_t CommandSettingsEditor::CustomMenuCount() const { return MAX_CUSTOM_MENU; }
std::int32_t CommandSettingsEditor::MaxCustomMenuItems() const { return MAX_CUSTOM_MENU_ITEMS; }

Text CommandSettingsEditor::CustomMenuDisplayName(std::int32_t menu) const
{
	if (!m_impl->ValidCustMenu(menu)) return Text();
	WCHAR buf[MAX_CUSTOM_MENU_NAME_LEN + 1];
	return Text(m_impl->lookup.Custmenu2Name(menu, buf, std::size(buf)));
}

Text CommandSettingsEditor::CustomMenuName(std::int32_t menu) const
{
	return m_impl->ValidCustMenu(menu) ? Text(m_impl->common->m_sCustomMenu.m_szCustMenuNameArr[menu].c_str()) : Text();
}

void CommandSettingsEditor::SetCustomMenuName(std::int32_t menu, const Text& name)
{
	if (!m_impl->ValidCustMenu(menu)) return;
	// 原版 DlgItem_GetText(…, MAX_CUSTOM_MENU_NAME_LEN)：最大 MAX_CUSTOM_MENU_NAME_LEN - 1 文字
	m_impl->common->m_sCustomMenu.m_szCustMenuNameArr[menu] = sakura::wstring(name).substr(0, MAX_CUSTOM_MENU_NAME_LEN - 1).c_str();
}

bool CommandSettingsEditor::CustomMenuIsSubmenu(std::int32_t menu) const
{
	return m_impl->ValidCustMenu(menu) && m_impl->common->m_sCustomMenu.m_bCustMenuPopupArr[menu];
}

void CommandSettingsEditor::SetCustomMenuIsSubmenu(std::int32_t menu, bool on)
{
	if (m_impl->ValidCustMenu(menu)) m_impl->common->m_sCustomMenu.m_bCustMenuPopupArr[menu] = on;
}

std::vector<CommandSettingsEditor::CustomMenuItem> CommandSettingsEditor::CustomMenuItems(std::int32_t menu) const
{
	std::vector<CustomMenuItem> result;
	if (!m_impl->ValidCustMenu(menu)) return result;
	const auto& cm = m_impl->common->m_sCustomMenu;
	for (int i = 0; i < std::clamp(cm.m_nCustMenuItemNumArr[menu], 0, MAX_CUSTOM_MENU_ITEMS); ++i) {
		result.push_back({ static_cast<FunctionCode>(cm.m_nCustMenuItemFuncArr[menu][i]),
			static_cast<char16_t>(static_cast<unsigned char>(cm.m_nCustMenuItemKeyArr[menu][i])) });
	}
	// 第 67 步：Mac 版で隠す機能（タブメニューのコマンドプロンプト・PowerShell 等）はメニューにも設定画面にも出さない
	return RemoveHiddenFunctions(result, [](const CustomMenuItem&) { return 0; },
		[](const CustomMenuItem& item) { return item.code == F_0; },
		[](const CustomMenuItem& item) { return IsHiddenFunction(item.code); });
}

Text CommandSettingsEditor::MenuLabel(FunctionCode code, const Text& name, char16_t accessKey, bool withKeyString) const
{
	// 原版 CEditView::CreatePopUpMenuSub → CEditWnd::InitMenu_Function → CMenuDrawer::MyAppendMenu → CKeyBind::GetMenuLabel
	WCHAR label[_MAX_PATH * 2 + 30] = {};
	if (name.empty()) {
		m_impl->lookup.Funccode2Name(code, label, 256);
	} else {
		::wcsncpy_s(label, std::size(label), name.c_str(), _TRUNCATE);
	}
	const WCHAR key[2] = { static_cast<WCHAR>(accessKey), u'\0' };
	const auto& bind = m_impl->KeyBind();
	// 機能 0（サブメニューの見出し等。原版は HMENU を渡すのでキーは見つからない）はキーの名前を付けない
	CKeyBind::GetMenuLabel(nullptr, bind.m_nKeyNameArrNum, const_cast<KEYDATA*>(bind.m_pKeyNameArr), code, label, key,
		withKeyString && code != 0 ? TRUE : FALSE, static_cast<int>(std::size(label)));
	return Text(label);
}

void CommandSettingsEditor::SetCustomMenuItems(std::int32_t menu, const std::vector<CustomMenuItem>& items)
{
	if (!m_impl->ValidCustMenu(menu)) return;
	auto& cm = m_impl->common->m_sCustomMenu;
	const int n = std::min<int>(static_cast<int>(items.size()), MAX_CUSTOM_MENU_ITEMS);
	for (int i = 0; i < n; ++i) {
		cm.m_nCustMenuItemFuncArr[menu][i] = static_cast<EFunctionCode>(items[i].code);
		cm.m_nCustMenuItemKeyArr[menu][i] = items[i].accessKey < 0x80 ? static_cast<KEYCODE>(items[i].accessKey) : '\0';	// 原版は 1 バイトの文字
	}
	for (int i = n; i < MAX_CUSTOM_MENU_ITEMS; ++i) {
		cm.m_nCustMenuItemFuncArr[menu][i] = F_0;
		cm.m_nCustMenuItemKeyArr[menu][i] = '\0';
	}
	cm.m_nCustMenuItemNumArr[menu] = n;
}

bool CommandSettingsEditor::ImportCustomMenu(const Text& path, Text& message)
{
	CImpExpCustMenu manager(*m_impl->common);
	return RunImpExp(manager, true, path, message);
}

bool CommandSettingsEditor::ExportCustomMenu(const Text& path, Text& message)
{
	CImpExpCustMenu manager(*m_impl->common);
	return RunImpExp(manager, false, path, message);
}

// ----- ツールバー -----

std::vector<std::int32_t> CommandSettingsEditor::ToolbarButtons() const
{
	const auto& tb = m_impl->common->m_sToolBar;
	return std::vector<std::int32_t>(tb.m_nToolBarButtonIdxArr, tb.m_nToolBarButtonIdxArr + std::clamp(tb.m_nToolBarButtonNum, 0, MAX_TOOLBAR_BUTTON_ITEMS));
}

bool CommandSettingsEditor::ToolbarIsFlat() const { return m_impl->common->m_sToolBar.m_bToolBarIsFlat; }

void CommandSettingsEditor::SetToolbar(const std::vector<std::int32_t>& buttons, bool flat)
{
	// 原版 CPropToolbar::GetData
	auto& tb = m_impl->common->m_sToolBar;
	const int n = std::min<int>(static_cast<int>(buttons.size()), MAX_TOOLBAR_BUTTON_ITEMS);
	std::copy_n(buttons.begin(), n, tb.m_nToolBarButtonIdxArr);
	std::fill(tb.m_nToolBarButtonIdxArr + n, tb.m_nToolBarButtonIdxArr + MAX_TOOLBAR_BUTTON_ITEMS, 0);
	tb.m_nToolBarButtonNum = n;
	tb.m_bToolBarIsFlat = flat;
}

CommandSettingsEditor::ToolbarButtonInfo CommandSettingsEditor::ToolbarButton(std::int32_t number) const
{
	// 原版 CPropToolbar::DrawToolBarItemList
	const TBBUTTON tbb = m_impl->menuDrawer->getButton(number);
	ToolbarButtonInfo info;
	info.code = tbb.idCommand;
	if (tbb.fsStyle & TBSTYLE_SEP) {
		info.kind = tbb.idCommand == F_SEPARATOR ? ToolbarButtonKind::Separator
			: tbb.idCommand == F_MENU_NOT_USED_FIRST ? ToolbarButtonKind::Wrap : ToolbarButtonKind::Unknown;
	} else if (tbb.idCommand != F_DISABLE) {
		info.kind = ToolbarButtonKind::Button;
		info.icon = tbb.iBitmap;
	}	// 範囲外の番号（原版 getButton の「未定義のボタン情報」）は Unknown
	return info;
}

std::int32_t CommandSettingsEditor::ToolbarButtonNumber(FunctionCode code) const
{
	return m_impl->menuDrawer->FindToolbarNoFromCommandId(code);
}

std::int32_t CommandSettingsEditor::ToolbarSeparatorNumber() const { return CMenuDrawer::TOOLBAR_BUTTON_F_SEPARATOR; }
std::int32_t CommandSettingsEditor::ToolbarWrapNumber() const { return CMenuDrawer::TOOLBAR_BUTTON_F_TOOLBARWRAP; }

std::vector<std::pair<Text, Text>> CommandSettingsEditor::IniValues(const Text& section) const
{
	std::vector<std::pair<Text, Text>> result;
	CDataProfile profile;
	profile.SetWritingMode();
	std::vector<sakura::wstring> keys;
	if (section == LTEXT("KeyBind")) {
		ShareData_IO_KeyBind(profile, m_impl->common->m_sKeyBind, false);	// 原版 sakura.ini の書き込みと同じ
		for (int i = 0; i < m_impl->KeyBind().m_nKeyNameArrNum; ++i) keys.push_back(strprintf(LTEXT("KeyBind[%03d]"), i));
	} else if (section == LTEXT("MainMenu")) {
		// 原版 ShareData_IO_MainMenu の書き込みと同じ
		auto& menu = m_impl->common->m_sMainMenu;
		CShareData_IO::IO_MainMenu(profile, menu, false);
		int version = 2;
		profile.IOProfileData(section, LTEXT("nMainMenuVer"), version);
		keys = { LTEXT("nMainMenuNum"), LTEXT("bKeyParentheses"), LTEXT("nMainMenuVer") };
		for (int i = 0; i < std::max(menu.m_nMainMenuNum, m_impl->initialMainMenuNum); ++i) keys.push_back(strprintf(LTEXT("MM[%03d]"), i));
	} else if (section == LTEXT("CustMenu")) {
		// 原版 ShareData_IO_CustMenu の書き込みと同じ
		auto& menu = m_impl->common->m_sCustomMenu;
		CShareData_IO::IO_CustMenu(profile, menu, false);
		for (int i = 0; i < MAX_CUSTOM_MENU; ++i) {
			keys.push_back(strprintf(LTEXT("szCMN[%02d]"), i));
			keys.push_back(strprintf(LTEXT("bCMPOP[%02d]"), i));
			keys.push_back(strprintf(LTEXT("nCMIN[%02d]"), i));
			for (int j = 0; j < std::max(menu.m_nCustMenuItemNumArr[i], m_impl->initialCustMenuNum[i]); ++j) {
				keys.push_back(strprintf(LTEXT("nCMIF[%02d][%02d]"), i, j));
				keys.push_back(strprintf(LTEXT("nCMIK[%02d][%02d]"), i, j));
			}
		}
	} else if (section == LTEXT("Toolbar")) {
		// 原版 ShareData_IO_Toolbar の書き込みと同じ（Mac 版はプラグインのボタンが無いので番号だけ）
		auto& tb = m_impl->common->m_sToolBar;
		profile.IOProfileData(section, LTEXT("bToolBarIsFlat"), tb.m_bToolBarIsFlat);
		profile.IOProfileData(section, LTEXT("nToolBarButtonNum"), tb.m_nToolBarButtonNum);
		keys = { LTEXT("bToolBarIsFlat"), LTEXT("nToolBarButtonNum") };
		for (int i = 0; i < std::max(tb.m_nToolBarButtonNum, m_impl->initialToolbarNum); ++i) {
			const auto key = strprintf(LTEXT("nTBB[%03d]"), i);
			if (i < tb.m_nToolBarButtonNum) profile.IOProfileData(section, key, tb.m_nToolBarButtonIdxArr[i]);
			keys.push_back(key);
		}
	} else {
		return result;
	}
	for (const auto& key : keys) {
		sakura::wstring value;
		(void)profile.GetProfileData(section, key, value);	// 減った項目は空の値
		result.emplace_back(Text(key), Text(value));
	}
	return result;
}

RegexKeywordCheck CheckRegexKeyword(const Text& keyword)
{
	RegexKeywordCheck result;
	result.hasDelimiters = CRegexKeyword::RegexKeyCheckSyntax(keyword.c_str()) != FALSE;
	result.syntaxOK = CheckRegexpSyntax(keyword.c_str(), nullptr, false, -1, true);
	return result;
}

std::optional<Text> KeywordHelpDictionaryAbout(const Text& path)
{
	if (!IsStarted() || path.empty()) return std::nullopt;
	try {
		CTextInputStream_AbsIni in(path.c_str());
		if (!in) return std::nullopt;
		WCHAR szAbout[DICT_ABOUT_LEN]{};
		wcsncpy_s(szAbout, in.ReadLineW().c_str(), _TRUNCATE);
		in.Close();
		// 原版 strcnv：改行を削除、カンマを「.」に
		sakura::wstring about(szAbout);
		if (const auto pos = about.find_first_of(LTEXT("\r\n")); pos != sakura::wstring::npos) about.resize(pos);
		std::replace(about.begin(), about.end(), LCHAR(','), LCHAR('.'));
		return Text(about);
	} catch (...) {
		return std::nullopt;	// Shift_JIS として読めない文字
	}
}

bool SaveSettings()
{
	if (!IsStarted() || g_settingsImportPending) return false;
	CShareData_IO::SaveShareData();
	return true;
}

} // namespace sakura::core
