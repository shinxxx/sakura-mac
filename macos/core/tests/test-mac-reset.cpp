/*! @file
	@brief 全部的设置恢复默认（Mac 版独有：共通設定窗口的「すべて初期設定に戻す…」）的测试

	sakura::core::ResetAllSettings：现在的 sakura.ini 备份后删掉，重新启动后全部是默认值。这里确认：
	- 改过各节的设置（共通設定、タイプ別設定、キー割り当て、メインメニュー、历史等）以后恢复，
	  重新启动后写出的 sakura.ini 与从来没改过设置时逐字节相同（一项也没有漏）
	- 恢复前的设置有备份（还没写出的改动也在里面）；不盖掉已有的备份
	- 重新启动之前结束时不写出设置（不会把旧的设置又写回去）
	- 备份做不了时什么也不改
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"

#include "sakura_core/SakuraCore.h"

#include "env/CDocTypeManager.h"
#include "env/DLLSHAREDATA.h"
#include "util/file.h"

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <map>
#include <string>

#include <unistd.h>

using namespace sakura::core;

namespace {

namespace fs = std::filesystem;

std::string ReadAll(const fs::path& path)
{
	std::ifstream in(path, std::ios::binary);
	return std::string(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
}

void WriteAll(const fs::path& path, std::string_view data)
{
	fs::create_directories(path.parent_path());
	std::ofstream out(path, std::ios::binary);
	out.write(data.data(), std::streamsize(data.size()));
}

//! text 里的 from 全部换成 to。返回替换的次数
int ReplaceAll(std::string& text, std::string_view from, std::string_view to)
{
	int n = 0;
	for (size_t pos = 0; (pos = text.find(from, pos)) != std::string::npos; pos += to.size(), ++n) {
		text.replace(pos, from.size(), to);
	}
	return n;
}

//! section 这一节里的第一个 from 换成 to。换了返回 true
bool ReplaceInSection(std::string& text, std::string_view section, std::string_view from, std::string_view to)
{
	const auto start = text.find("\r\n[" + std::string(section) + "]\r\n");
	if (start == std::string::npos) return false;
	const auto end = text.find("\r\n[", start + 3);
	const auto pos = text.find(from, start);
	if (pos == std::string::npos || (end != std::string::npos && pos > end)) return false;
	text.replace(pos, from.size(), to);
	return true;
}

//! ini 按节分开（节名 → 那一节的内容）
std::map<std::string, std::string> Sections(const std::string& ini)
{
	std::map<std::string, std::string> r;
	std::string name;
	for (size_t p = 0, q; p < ini.size(); p = q + 2) {
		q = ini.find("\r\n", p);
		if (q == std::string::npos) q = ini.size();
		const auto line = ini.substr(p, q - p);
		if (line.size() > 2 && line.front() == '[' && line.back() == ']') {
			name = line.substr(1, line.size() - 2);
			r[name];
		} else if (!name.empty() && !line.empty()) {
			r[name] += line + "\n";
		}
	}
	return r;
}

fs::path IniPath() { return fs::path(SettingsFilePath()); }

class MacResetTest : public ::testing::Test {
protected:
	void SetUp() override { RemoveIniFolder(); }
	void TearDown() override
	{
		Shutdown(false);
		RemoveIniFolder();
	}
	static void RemoveIniFolder()
	{
		std::error_code ec;
		fs::remove_all(GetIniFileName().parent_path(), ec);
	}

	//! 默认的 sakura.ini：没有设置文件时启动两次以后写出的（第 21 步：这以后读入再写出逐字节相同）
	static std::string DefaultIni()
	{
		EXPECT_TRUE(Startup());
		Shutdown(true);
		EXPECT_TRUE(Startup());
		Shutdown(true);
		return ReadAll(IniPath());
	}

	/*!
		改过设置的 sakura.ini：
		- 每一节里名字是 b 开头（真假）的项全部反过来（只有 bIniReadOnly 不动）
		- キー割り当て、タイプ別設定（扩展名、颜色）、メインメニュー、查找历史各改一处
		flipped：反过来的项的个数（节 → 个数）
	*/
	static std::string ChangedIni(const std::string& defaults, std::map<std::string, int>& flipped)
	{
		std::string ini;
		std::string section;
		for (size_t p = 0, q; p < defaults.size(); p = q + 2) {
			q = defaults.find("\r\n", p);
			if (q == std::string::npos) q = defaults.size();
			std::string line = defaults.substr(p, q - p);
			if (line.size() > 2 && line.front() == '[' && line.back() == ']') {
				section = line.substr(1, line.size() - 2);
			} else if (!section.empty() && line.size() > 2 && line.front() == 'b'
				&& !line.starts_with("bIniReadOnly=")	// 这一项选上时设置不写出（原版相同），后面要确认还没写出的改动也进备份
				&& (line.ends_with("=0") || line.ends_with("=1"))) {
				line.back() = line.back() == '0' ? '1' : '0';
				++flipped[section];
			}
			ini += line;
			if (q < defaults.size()) ini += "\r\n";
		}
		EXPECT_EQ(1, ReplaceAll(ini, "KeyBind[018]=0077,30602,", "KeyBind[018]=0077,31001,"));
		EXPECT_TRUE(ReplaceInSection(ini, "Types(1)", "szTypeExts=txt,log,1st,err,ps\r\n", "szTypeExts=txt,log,1st,err,ps,memo\r\n"));
		EXPECT_TRUE(ReplaceInSection(ini, "Types(1)", "C[TXT]=1,0,000000,", "C[TXT]=1,0,123456,"));
		EXPECT_TRUE(ReplaceInSection(ini, "MainMenu", "MM[001]=1,1,30101,N,\r\n", "MM[001]=1,1,30102,O,\r\n"));
		EXPECT_TRUE(ReplaceInSection(ini, "Keys", "_SEARCHKEY_Counts=0\r\n", "SEARCHKEY[00]=old-key\r\n_SEARCHKEY_Counts=1\r\n"));
		return ini;
	}

	static fs::path Backup(const char* suffix = "test")
	{
		auto path = IniPath();
		path += std::string(".before-reset-") + suffix;
		return path;
	}
};

} // namespace

// 各节的设置改过以后恢复 → 重新启动：写出的 sakura.ini 与默认的逐字节相同
TEST_F(MacResetTest, EverySettingReturnsToDefaultAfterRestart)
{
	const std::string defaults = DefaultIni();
	ASSERT_FALSE(defaults.empty());
	const FunctionCode f8Default = [] {
		EXPECT_TRUE(Startup());
		const auto code = FunctionForKey(0x77, 0);
		Shutdown(false);
		return code;
	}();

	// 改过设置的 sakura.ini 读入
	std::map<std::string, int> flipped;
	WriteAll(IniPath(), ChangedIni(defaults, flipped));
	int flippedTotal = 0;
	for (const auto& [name, count] : flipped) flippedTotal += count;
	EXPECT_GT(flipped["Common"], 20) << "共通設定的真假的项";
	EXPECT_GT(flippedTotal, 50) << "各节的真假的项";
	ASSERT_TRUE(Startup());
	EXPECT_EQ(31001, FunctionForKey(0x77, 0));
	EXPECT_EQ(1, CDocTypeManager().GetDocumentTypeOfPath(LTEXT("/tmp/note.memo")).GetIndex());
	EXPECT_EQ(std::vector<Text>{ u"old-key" }, SearchKeyHistory());
	// 还没写出的改动：共通設定窗口改的值、刚登记的历史
	const auto caretBefore = GetCommonSetting(u"Common", u"nCaretType");
	ASSERT_TRUE(caretBefore.has_value());
	const Text caretChanged = *caretBefore == u"0" ? u"1" : u"0";
	ASSERT_TRUE(SetCommonSetting(u"Common", u"nCaretType", caretChanged));
	AddSearchKey(u"new-key");

	// 写出确认：改过的设置真的与默认不同（每一节里反过来的项都留着的节的个数）
	ASSERT_TRUE(SaveSettings());
	const auto changedSections = Sections(ReadAll(IniPath()));
	const auto defaultSections = Sections(defaults);
	int differing = 0;
	for (const auto& [name, body] : defaultSections) {
		const auto it = changedSections.find(name);
		if (it == changedSections.end() || it->second != body) ++differing;
	}
	EXPECT_GE(differing, 6) << "与默认不同的节";
	for (const char* name : { "Common", "KeyBind", "MainMenu", "Keys", "Types(0)", "Types(1)" }) {
		ASSERT_TRUE(changedSections.contains(name)) << name;
		EXPECT_NE(defaultSections.at(name), changedSections.at(name)) << "[" << name << "]";
	}

	// 恢复默认
	ASSERT_FALSE(IsSettingsImportPending());
	ASSERT_TRUE(ResetAllSettings(Backup().u16string()));
	EXPECT_TRUE(IsSettingsImportPending());
	EXPECT_FALSE(fexist(IniPath())) << "sakura.ini 删掉了";

	// 备份：恢复前的设置（还没写出的改动也在）
	const auto backup = ReadAll(Backup());
	EXPECT_EQ(0u, backup.find("\xEF\xBB\xBF"));
	EXPECT_NE(std::string::npos, backup.find("KeyBind[018]=0077,31001,"));
	EXPECT_NE(std::string::npos, backup.find("=new-key\r\n"));
	EXPECT_NE(std::string::npos, backup.find("=old-key\r\n"));
	EXPECT_NE(std::string::npos, backup.find("C[TXT]=1,0,123456,"));
	const std::string caretLine = "nCaretType=" + std::string(caretChanged.begin(), caretChanged.end()) + "\r\n";
	EXPECT_NE(std::string::npos, backup.find(caretLine));

	// 重新启动之前：内存里还是恢复前的设置；这时不能写出，结束时也不写出（旧的设置不会又写回去）
	EXPECT_EQ(31001, FunctionForKey(0x77, 0));
	EXPECT_FALSE(SaveSettings());
	EXPECT_FALSE(ResetAllSettings(Backup("again").u16string())) << "重新启动之前不能再恢复";
	EXPECT_FALSE(fexist(Backup("again")));
	Shutdown(true);
	EXPECT_FALSE(fexist(IniPath()));

	// 重新启动：全部是默认值
	ASSERT_TRUE(Startup());
	EXPECT_FALSE(IsSettingsImportPending());
	EXPECT_EQ(f8Default, FunctionForKey(0x77, 0));
	EXPECT_EQ(0, CDocTypeManager().GetDocumentTypeOfPath(LTEXT("/tmp/note.memo")).GetIndex());
	EXPECT_TRUE(SearchKeyHistory().empty());
	EXPECT_EQ(caretBefore, GetCommonSetting(u"Common", u"nCaretType"));
	Shutdown(true);
	ASSERT_TRUE(Startup());
	Shutdown(true);
	const auto after = ReadAll(IniPath());
	// 不同时先按节报告（哪一节没有恢复），最后逐字节比较
	const auto afterSections = Sections(after);
	for (const auto& [name, body] : defaultSections) {
		const auto it = afterSections.find(name);
		ASSERT_NE(afterSections.end(), it) << name;
		EXPECT_EQ(body, it->second) << "[" << name << "] 没有恢复默认";
	}
	EXPECT_EQ(defaultSections.size(), afterSections.size());
	EXPECT_EQ(defaults, after);
	// 备份留着
	EXPECT_EQ(backup, ReadAll(Backup()));
}

// 备份做不了（已有同名的文件、文件夹不存在）时什么也不改
TEST_F(MacResetTest, NothingChangesWhenBackupFails)
{
	// 没有启动
	EXPECT_FALSE(ResetAllSettings(Backup().u16string()));

	ASSERT_TRUE(Startup());
	AddSearchKey(u"keep-key");
	ASSERT_TRUE(SaveSettings());
	const auto before = ReadAll(IniPath());

	EXPECT_FALSE(ResetAllSettings(Text()));
	// 已有同名的备份：不盖掉
	WriteAll(Backup(), "old backup");
	EXPECT_FALSE(ResetAllSettings(Backup().u16string()));
	EXPECT_EQ("old backup", ReadAll(Backup()));
	// 文件夹不存在
	const auto missing = IniPath().parent_path() / "no-such-folder" / "backup.ini";
	EXPECT_FALSE(ResetAllSettings(missing.u16string()));

	EXPECT_FALSE(IsSettingsImportPending());
	EXPECT_EQ(before, ReadAll(IniPath()));
	// 以后还可以写出、恢复
	AddSearchKey(u"later-key");
	EXPECT_TRUE(SaveSettings());
	EXPECT_NE(std::string::npos, ReadAll(IniPath()).find("=later-key\r\n"));
	EXPECT_TRUE(ResetAllSettings(Backup("ok").u16string()));
	EXPECT_FALSE(fexist(IniPath()));
	EXPECT_NE(std::string::npos, ReadAll(Backup("ok")).find("=keep-key\r\n"));
}

// 还没有 sakura.ini（第一次启动、没写出过）：没有可备份的，恢复后也不写出
TEST_F(MacResetTest, WithoutSettingsFile)
{
	ASSERT_TRUE(Startup());
	// 现在的设置先写出，所以备份总是有
	ASSERT_TRUE(ResetAllSettings(Backup().u16string()));
	EXPECT_TRUE(fexist(Backup()));
	EXPECT_FALSE(fexist(IniPath()));
	Shutdown(true);
	EXPECT_FALSE(fexist(IniPath()));
}
