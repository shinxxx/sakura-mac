/*! @file
	@brief 界面本地化（计划第 48 步）的测试

	界面字符串（原版的 LS()）：日文是 Windows 版 sakura.exe 内置的（sakura_core/sakura_rc.rc），
	英文、中文是原版的语言包（sakura_lang/sakura_rc_en-US.rc、sakura_rc_zh-CN.rc）。这里确认：
	- 没有遗漏：日文有的编号英文、中文都有（语言包缺的由 macos/tools/l10n/rc_supplement.json 补上）
	- 英文里没有日文的文字，中文里没有假名（设置的数据「禁則」的文字等例外）
	- 选了语言以后，功能名、菜单、类型名等是那个语言
	- 换了语言时，设置里的默认文字（タイプ名「基本」、日付書式、印刷設定名）像原版一样换成新的语言，
	  sakura.ini 的 Common/szLanguageDll 写原版的语言 DLL 名
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"
#include "sakura_core/SakuraCore.h"
#include "sakura_platform_hooks.h"
#include "sakura_rc.h"
#include "Funccode_enum.h"

#include <gtest/gtest.h>

#include <filesystem>
#include <optional>
#include <set>
#include <string>
#include <vector>

using namespace sakura::core;

namespace {

std::size_t LanguageIndex(const char* name)
{
	for (std::size_t i = 0; i < sakura::platform::ResourceLanguageCount(); ++i) {
		if (std::string(sakura::platform::ResourceLanguageName(i)) == name) return i;
	}
	return SIZE_MAX;
}

std::vector<UINT> Ids(std::size_t language)
{
	const std::size_t n = sakura::platform::ResourceStringIds(language, nullptr, 0);
	std::vector<UINT> ids(n);
	sakura::platform::ResourceStringIds(language, ids.data(), ids.size());
	return ids;
}

bool IsKana(char16_t c) { return (c >= 0x3040 && c <= 0x30FF) || (c >= 0xFF66 && c <= 0xFF9F); }
bool IsKanji(char16_t c) { return (c >= 0x3400 && c <= 0x9FFF); }

//! 不是界面的文字（设置的数据）：英文、中文里也是日文
const std::set<UINT> kNotUiText = {
	STR_ERR_CSHAREDATA14,	// 禁則の文字（共通設定の既定値。原版の語言包でも同じ）
	STR_ERR_DLGEDITVW2,		// 「大」（原版のどこからも使われていない）
};

std::u16string Load(std::size_t language, UINT id)
{
	sakura::wstring s;
	sakura::platform::LoadResourceStringIn(language, id, s);
	return std::u16string(s);
}

class MacL10nTest : public ::testing::Test {
protected:
	void TearDown() override
	{
		Shutdown(false);
		SetUILanguage(UILanguage::Japanese);
		// 保存した sakura.ini を消す（ほかのテストは既定の日本語の設定から始める）
		std::error_code ec;
		std::filesystem::remove(std::filesystem::path(std::u16string(SettingsFilePath())), ec);
	}
};

TEST_F(MacL10nTest, LanguagesAreJapaneseEnglishChinese)
{
	ASSERT_EQ(3u, sakura::platform::ResourceLanguageCount());
	EXPECT_STREQ("ja", sakura::platform::ResourceLanguageName(0));
	EXPECT_NE(SIZE_MAX, LanguageIndex("en"));
	EXPECT_NE(SIZE_MAX, LanguageIndex("zh"));
}

//! 没有遗漏：日文的全部编号英文、中文都有
TEST_F(MacL10nTest, EveryStringIsTranslated)
{
	const auto ja = Ids(0);
	ASSERT_GT(ja.size(), 1300u);
	for (const char* lang : { "en", "zh" }) {
		const auto index = LanguageIndex(lang);
		const auto ids = Ids(index);
		const std::set<UINT> have(ids.begin(), ids.end());
		for (const UINT id : ja) {
			EXPECT_TRUE(have.count(id)) << lang << " にない: " << id;
		}
	}
}

TEST_F(MacL10nTest, EnglishHasNoJapanese)
{
	const auto en = LanguageIndex("en");
	for (const UINT id : Ids(en)) {
		if (kNotUiText.count(id)) continue;
		const auto s = Load(en, id);
		for (const char16_t c : s) {
			if (IsKana(c) || IsKanji(c)) {
				ADD_FAILURE() << "英語に日本語: " << id;
				break;
			}
		}
	}
}

TEST_F(MacL10nTest, ChineseHasNoKana)
{
	const auto zh = LanguageIndex("zh");
	for (const UINT id : Ids(zh)) {
		if (kNotUiText.count(id)) continue;
		const auto s = Load(zh, id);
		for (const char16_t c : s) {
			if (IsKana(c)) {
				ADD_FAILURE() << "中国語に仮名: " << id;
				break;
			}
		}
	}
}

//! 语言包缺的编号由 rc_supplement.json 补上（原版的语言 DLL 里没有，Windows 版会显示日文）
TEST_F(MacL10nTest, SupplementFillsMissingStrings)
{
	EXPECT_EQ(u"Maximize", Load(LanguageIndex("en"), F_WINMAXIMIZE));
	EXPECT_EQ(u"最大化", Load(LanguageIndex("zh"), F_WINMAXIMIZE));
	EXPECT_EQ(u"Truncated because the maximum number (%d) was exceeded", Load(LanguageIndex("en"), STR_FILETREE_MAXCOUNT));
}

//! 原版の名前「サクラエディタ」が App 自身を指している機能名は App の名前（Sakura Note）にする（第 6 次全面重测、用户 2026-12-19。
//! rc_supplement.json の "ja"・"en"・"zh"）。機能名なので主菜单・キー割り当て・ツールバーの説明も同じになる
TEST_F(MacL10nTest, ExitAllUsesTheAppName)
{
	EXPECT_EQ(u"Sakura Note の全終了", Load(0, F_EXITALL));
	EXPECT_EQ(u"Exit Sakura Note completely", Load(LanguageIndex("en"), F_EXITALL));
	EXPECT_EQ(u"完全退出 Sakura Note", Load(LanguageIndex("zh"), F_EXITALL));
	// 「編集の全終了」は原版のまま
	EXPECT_EQ(u"編集の全終了", Load(0, F_EXITALLEDITORS));

	SetUILanguage(UILanguage::Japanese);
	ASSERT_TRUE(Startup());
	EXPECT_EQ(u"Sakura Note の全終了", CommandName(F_EXITALL));
	bool found = false;
	for (const auto& m : MainMenu()) {
		if (m.code == F_EXITALL) {
			found = true;
			EXPECT_EQ(std::u16string::npos, std::u16string(m.name).find(u"サクラエディタ"));
			EXPECT_NE(std::u16string::npos, std::u16string(m.name).find(u"Sakura Note の全終了"));
		}
	}
	EXPECT_TRUE(found);
}

//! 1.0.2：英語・中国語の F_ABOUT も App の名前（用户 2026-12-22）。日本語は原版の「バージョン情報」のまま
TEST_F(MacL10nTest, AboutUsesTheAppName)
{
	EXPECT_EQ(u"バージョン情報", Load(0, F_ABOUT));
	EXPECT_EQ(u"About Sakura Note", Load(LanguageIndex("en"), F_ABOUT));
	EXPECT_EQ(u"关于 Sakura Note", Load(LanguageIndex("zh"), F_ABOUT));
}

//! 第 8 次全面测试（C18）：原版の語言包で意味が違っていた訳を直したもの（rc_supplement.json）
TEST_F(MacL10nTest, WrongTranslationsAreReplaced)
{
	const auto en = LanguageIndex("en"), zh = LanguageIndex("zh");
	// 「保存せずに終了する」と書いてあった（本当は保存するか聞く）
	EXPECT_EQ(std::u16string::npos, Load(en, STR_TRAY_EXITALL).find(u"without saving"));
	EXPECT_EQ(std::u16string::npos, Load(zh, STR_TRAY_EXITALL).find(u"不保存"));
	EXPECT_EQ(u"Key Assignments", Load(en, STR_PROPCOMMON_KEYS));
	EXPECT_EQ(u"按键分配", Load(zh, STR_PROPCOMMON_KEYS));
	EXPECT_EQ(u"%d matches found.\r\n", Load(en, STR_GREP_MATCH_COUNT));
	EXPECT_EQ(u"找到 %d 处。\r\n", Load(zh, STR_GREP_MATCH_COUNT));
	EXPECT_EQ(u"Full-width Character Input", Load(en, F_IME_CHAR));
	EXPECT_EQ(u"全角字符输入", Load(zh, F_IME_CHAR));
	EXPECT_EQ(u"(已修改)", Load(zh, STR_CAPTION_ACTIVE_UPDATE));
	// 日本語は原版のまま
	EXPECT_EQ(u"(更新)", Load(0, STR_CAPTION_ACTIVE_UPDATE));
	EXPECT_EQ(u"キー割り当て", Load(0, STR_PROPCOMMON_KEYS));
}

//! 訳の中の %s・%d などの種類と順番は日本語と同じ（違うと、表示するときに落ちる）
TEST_F(MacL10nTest, FormatSpecifiersAreTheSameInEveryLanguage)
{
	const auto specifiers = [](const std::u16string& text) {
		std::u16string kinds;
		for (std::size_t i = 0; i + 1 < text.size(); ++i) {
			if (text[i] != u'%') continue;
			if (text[i + 1] == u'%') { ++i; continue; }
			std::size_t n = i + 1;
			while (n < text.size() && std::u16string_view(u"-+ #0123456789.lhz").find(text[n]) != std::u16string_view::npos) ++n;
			if (n < text.size() && text[n] < 0x80) kinds += text[n];
			i = n;
		}
		return kinds;
	};
	std::size_t withFormat = 0;
	for (const UINT id : Ids(0)) {
		const auto ja = specifiers(std::u16string(Load(0, id)));
		if (!ja.empty()) ++withFormat;
		for (const char* lang : { "en", "zh" }) {
			EXPECT_EQ(ja, specifiers(std::u16string(Load(LanguageIndex(lang), id)))) << lang << " " << id;
		}
	}
	EXPECT_GT(withFormat, 100u);
}

//! 前の版（中国語）で保存した書式の中の古い訳は、新しい訳になる。言語を変えても正しく置き換わる
TEST_F(MacL10nTest, OldChineseCaptionWordIsRenewed)
{
	SetUILanguage(UILanguage::Chinese);
	ASSERT_TRUE(Startup());
	const std::u16string fresh = GetCommonSetting(u"Common", u"szWinCaptionActive").value_or(u"?");
	EXPECT_NE(std::u16string::npos, fresh.find(u"${U?(已修改)$}")) << "新しい設定";
	std::u16string old = fresh;
	old.replace(old.find(u"(已修改)"), 5, u"(更新中)");
	ASSERT_TRUE(SetCommonSetting(u"Common", u"szWinCaptionActive", old));
	Shutdown(true);

	ASSERT_TRUE(Startup());
	EXPECT_EQ(fresh, GetCommonSetting(u"Common", u"szWinCaptionActive").value_or(u"?"));
	ASSERT_TRUE(SetCommonSetting(u"Common", u"szWinCaptionActive", old));
	Shutdown(true);

	SetUILanguage(UILanguage::Japanese);
	ASSERT_TRUE(Startup());
	EXPECT_NE(std::u16string::npos, GetCommonSetting(u"Common", u"szWinCaptionActive").value_or(u"?").find(u"${U?(更新)$}"));
}

TEST_F(MacL10nTest, CommandNamesFollowLanguage)
{
	SetUILanguage(UILanguage::English);
	ASSERT_TRUE(Startup());
	EXPECT_EQ(UILanguage::English, GetUILanguage());
	EXPECT_EQ(u"New", CommandName(F_FILENEW));
	EXPECT_EQ(u"File", ResourceString(F_FILE_TOPMENU));
	Shutdown(false);

	SetUILanguage(UILanguage::Chinese);
	ASSERT_TRUE(Startup());
	EXPECT_EQ(u"新建", CommandName(F_FILENEW));
	EXPECT_EQ(u"文件", ResourceString(F_FILE_TOPMENU));
	Shutdown(false);

	SetUILanguage(UILanguage::Japanese);
	ASSERT_TRUE(Startup());
	EXPECT_EQ(u"新規作成", CommandName(F_FILENEW));
	EXPECT_EQ(u"ファイル", ResourceString(F_FILE_TOPMENU));
}

//! 第 53 步（商店的截图里发现）：アウトライン解析の C++ のツリーは「名前 + 半角スペース + 追加文字列」で既存のクラス・名前空間を探す。
//! 原版の中国語の語言包は追加文字列に空格がなく、同じ名前空間・クラスが関数ごとに別々の項目になっていた → rc_supplement.json で空格を付ける
TEST_F(MacL10nTest, CppOutlineTreeGroupsMembersInEveryLanguage)
{
	const UINT appendIds[] = { STR_DLGFNCLST_APND_CLASS, STR_DLGFNCLST_APND_STRUCT, STR_DLGFNCLST_APND_ENUM,
							   STR_DLGFNCLST_APND_UNION, STR_DLGFNCLST_APND_NAMESPACE, STR_DLGFNCLST_APND_INTERFACE };
	for (std::size_t language = 0; language < sakura::platform::ResourceLanguageCount(); ++language) {
		for (const UINT id : appendIds) {
			const auto text = Load(language, id);
			EXPECT_TRUE(text.size() > 1 && text[0] == u' ') << sakura::platform::ResourceLanguageName(language) << " " << id;
		}
	}
	const char16_t* source =
		u"namespace sample {\r\n"
		u"class TextStats {\r\n"
		u"public:\r\n"
		u"\tvoid addLine(int n) {\r\n\t}\r\n"
		u"\tint lineCount() const {\r\n\t\treturn 0;\r\n\t}\r\n"
		u"};\r\n"
		u"}\r\n";
	for (const UILanguage language : { UILanguage::Japanese, UILanguage::English, UILanguage::Chinese }) {
		SetUILanguage(language);
		ASSERT_TRUE(Startup());
		auto doc = Document::Create();
		ASSERT_EQ(Result::Ok, doc->Insert({ 0, 0 }, source));
		const auto result = doc->AnalyzeOutline(OutlineType::Cpp);
		ASSERT_TRUE(result.isTree);
		// 名前空間 1 つ → クラス 1 つ → 関数 2 つ
		ASSERT_EQ(1u, result.tree.size()) << int(language);
		const auto& ns = result.tree.front();
		EXPECT_EQ(0u, ns.label.find(u"sample ")) << int(language);
		std::size_t classes = 0, members = 0;
		for (const auto& child : ns.children) {
			if (child.label.find(u"TextStats ") == 0) {
				++classes;
				members += child.children.size();
			}
		}
		EXPECT_EQ(1u, classes) << int(language);
		EXPECT_EQ(2u, members) << int(language);
		Shutdown(false);
	}
}

//! 主菜单：MainMenu.ini 没有名字的项目是功能名（原版 LayoutMainMenu）→ 选的语言
TEST_F(MacL10nTest, MainMenuFollowsLanguage)
{
	SetUILanguage(UILanguage::English);
	ASSERT_TRUE(Startup());
	const auto menu = MainMenu();
	ASSERT_FALSE(menu.empty());
	bool foundFile = false;
	for (const auto& m : menu) {
		if (m.level == 0 && m.code == F_FILE_TOPMENU) {
			foundFile = true;
			EXPECT_EQ(u"File", m.name);
		}
		for (const char16_t c : m.name) {
			if (IsKana(c) || IsKanji(c)) {
				ADD_FAILURE() << "英語のメニューに日本語: " << m.code;
				break;
			}
		}
	}
	EXPECT_TRUE(foundFile);
}

//! 起動時の言語が sakura.ini と違うとき、原版で言語を変えたときと同じく設定の既定の文字列を新しい言語にする
TEST_F(MacL10nTest, SwitchingLanguageConvertsDefaultValues)
{
	SetUILanguage(UILanguage::Japanese);
	ASSERT_TRUE(Startup());
	EXPECT_EQ(u"基本", TypeSettings().at(0).name);
	EXPECT_EQ(u"", GetCommonSetting(u"Common", u"szLanguageDll").value_or(u"?"));
	Shutdown(true);

	// 同じ sakura.ini を英語で開く
	SetUILanguage(UILanguage::English);
	ASSERT_TRUE(Startup());
	EXPECT_EQ(u"Default", TypeSettings().at(0).name);
	EXPECT_EQ(u"sakura_lang_en_US.dll", GetCommonSetting(u"Common", u"szLanguageDll").value_or(u"?"));
	EXPECT_EQ(u"M'/'d'/'yyyy dddd", GetCommonSetting(u"Common", u"szDateFormat").value_or(u"?"));
	Shutdown(true);

	// 英語で保存した sakura.ini をそのまま英語で開く：変わらない
	ASSERT_TRUE(Startup());
	EXPECT_EQ(u"Default", TypeSettings().at(0).name);
	Shutdown(true);

	// 中国語
	SetUILanguage(UILanguage::Chinese);
	ASSERT_TRUE(Startup());
	EXPECT_EQ(u"默认", TypeSettings().at(0).name);
	EXPECT_EQ(u"sakura_lang_zh_CN.dll", GetCommonSetting(u"Common", u"szLanguageDll").value_or(u"?"));
	Shutdown(true);

	// 日本語に戻す
	SetUILanguage(UILanguage::Japanese);
	ASSERT_TRUE(Startup());
	EXPECT_EQ(u"基本", TypeSettings().at(0).name);
	EXPECT_EQ(u"yyyy'年'M'月'd'日('dddd')'", GetCommonSetting(u"Common", u"szDateFormat").value_or(u"?"));
	EXPECT_EQ(u"", GetCommonSetting(u"Common", u"szLanguageDll").value_or(u"?"));
}

//! 起動したあとに言語を変える（テスト用。原版の共通設定で言語を変えたとき）
TEST_F(MacL10nTest, SetUILanguageAfterStartup)
{
	SetUILanguage(UILanguage::Japanese);
	ASSERT_TRUE(Startup());
	SetUILanguage(UILanguage::English);
	EXPECT_EQ(u"Default", TypeSettings().at(0).name);
	EXPECT_EQ(u"New", CommandName(F_FILENEW));
	SetUILanguage(UILanguage::Japanese);
	EXPECT_EQ(u"基本", TypeSettings().at(0).name);
	EXPECT_EQ(u"新規作成", CommandName(F_FILENEW));
}

} // namespace
