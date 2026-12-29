/*! @file
	@brief 第 9 次全面测试で見つけた問題の回帰テスト（核心库）

	番号は報告の一覧（A16〜D94）と同じ。
	- A16 もうない強調キーワードの組を指しているタイプのエクスポート
	- B28 キーワードヘルプの辞書を減らす
	- C41 古い版（2013 年より前）が保存した sakura.ini のキー割り当て
	- D41 ディスクの空きがないときの、キーマクロの保存と設定のエクスポート
	- D45 壊れた UTF-32LE のファイル
	- D46 最後の行が長い tags ファイル
	- D48 値の中の改行（設定ファイルは 1 行に 1 つ）
	- D49 カスタムメニューの項目を減らしてから足す
	- D50 TAB 幅 1
	- D85 まだ何も書いていない新しい文書の、タイプの既定の文字コード・BOM・改行コード
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"
#include "sakura_core/SakuraCore.h"

#include <algorithm>
#include <csignal>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <random>
#include <string>
#include <vector>

#include <sys/resource.h>

namespace fs = std::filesystem;
using namespace sakura::core;

namespace {

void WriteBytes(const fs::path& path, const std::string& bytes)
{
	std::ofstream out(path, std::ios::binary | std::ios::trunc);
	out.write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
}

std::string ReadBytes(const fs::path& path)
{
	std::ifstream in(path, std::ios::binary);
	return std::string(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
}

Text Num(int n)
{
	const std::string s = std::to_string(n);
	return Text(s.begin(), s.end());
}

std::string Str(const Text& s) { return std::string(s.begin(), s.end()); }	// ASCII だけ

//! 書ける大きさを制限して、ディスクの空きがなくなったのと同じ状態にする（このプロセスだけ）
class WriteLimit {
public:
	explicit WriteLimit(rlim_t bytes)
	{
		m_oldHandler = std::signal(SIGXFSZ, SIG_IGN);
		::getrlimit(RLIMIT_FSIZE, &m_old);
		struct rlimit limit = m_old;
		limit.rlim_cur = bytes;
		::setrlimit(RLIMIT_FSIZE, &limit);
	}
	~WriteLimit()
	{
		::setrlimit(RLIMIT_FSIZE, &m_old);
		std::signal(SIGXFSZ, m_oldHandler);
	}
private:
	struct rlimit m_old {};
	void (*m_oldHandler)(int) = SIG_DFL;
};

class MacRetest9Test : public ::testing::Test {
protected:
	void SetUp() override
	{
		// ほかのテストが残した設定に左右されないように、設定ファイルのない所から始める
		std::error_code ec;
		fs::remove(IniPath(), ec);
		ASSERT_TRUE(Startup());
		m_dir = fs::path(std::getenv("HOME")) / "retest9-work";
		fs::remove_all(m_dir, ec);
		fs::create_directories(m_dir);
	}
	void TearDown() override
	{
		Shutdown(false);
		std::error_code ec;
		fs::remove_all(m_dir, ec);
		fs::remove(IniPath(), ec);
	}
	static fs::path IniPath() { return fs::path(std::getenv("HOME")) / "Library" / "Application Support" / "sakura" / "sakura.ini"; }
	fs::path File(const fs::path& name, const std::string& bytes) const
	{
		const auto path = m_dir / name;
		fs::create_directories(path.parent_path());
		WriteBytes(path, bytes);
		return path;
	}
	//! 設定を保存して起動し直す
	static void Restart()
	{
		ASSERT_TRUE(SaveSettings());
		Shutdown(false);
		ASSERT_TRUE(Startup());
	}

	fs::path m_dir;
};

//! [Types(N)] の nInts（12 個の数。3 番目が TAB 幅、4〜5 番目が強調キーワードの 1・2 組目）の 1 つを変える
Text WithInt(const Text& values, int index, int value)
{
	std::vector<Text> parts(1);
	for (const char16_t c : values) {
		if (c == u',') parts.emplace_back();
		else parts.back() += c;
	}
	parts.at(index) = Num(value);
	Text joined;
	for (const auto& part : parts) joined += (joined.empty() ? u"" : u",") + part;
	return joined;
}

int IntAt(const Text& values, int index)
{
	std::string s = Str(values);
	for (; index > 0; --index) s = s.substr(s.find(',') + 1);
	return std::stoi(s);
}

} // namespace

// ---------------------------------------------------------------------------
// A16：もうない強調キーワードの組を指しているタイプのエクスポート（前は異常終了した）
// ---------------------------------------------------------------------------

TEST_F(MacRetest9Test, ExportTypeWithMissingKeywordSet)
{
	int type = 0;	// 強調キーワードを使っている最初のタイプ（C/C++）
	while (type < 30 && IntAt(GetCommonSetting(u"Types(" + Num(type) + u")", u"nInts").value(), 4) < 0) ++type;
	ASSERT_LT(type, 30);
	const Text section = u"Types(" + Num(type) + u")";
	const int count = KeywordSetEditor::Create()->SetCount();
	for (const int missing : { count, count + 1, 99 }) {
		SCOPED_TRACE(missing);
		ASSERT_TRUE(SetCommonSetting(section, u"nKeywordSelect3", Num(missing)));
		const auto path = m_dir / ("type-" + std::to_string(missing) + ".ini");
		const auto result = ExportTypeSetting(type, path.u16string());
		EXPECT_TRUE(result.succeeded) << Str(result.message);
		const std::string text = ReadBytes(path);
		EXPECT_NE(std::string::npos, text.find("szKeyword[1]=")) << "ある組は書く";
		EXPECT_EQ(std::string::npos, text.find("szKeyword[3]=")) << "もうない組は書かない";
	}
}

// ---------------------------------------------------------------------------
// B28：キーワードヘルプの辞書を減らす（前は、減らした分がまた出てきた）
// ---------------------------------------------------------------------------

TEST_F(MacRetest9Test, RemovedKeywordHelpDictionariesStayRemoved)
{
	const auto entry = [](int i) { return Text(u"KDct[0" + Num(i) + u"]"); };
	const auto count = [&] {
		int n = 0;
		while (n < 20 && !GetCommonSetting(u"Types(0)", n < 10 ? entry(n) : u"KDct[" + Num(n) + u"]").value_or(u"").empty()) ++n;
		return n;
	};
	std::vector<std::pair<Text, Text>> values;
	for (int i = 0; i < 3; ++i) values.emplace_back(entry(i), u"1,about" + Num(i) + u",/tmp/dict" + Num(i) + u".khp");
	ASSERT_TRUE(SetCommonSettings(u"Types(0)", values));
	EXPECT_EQ(3, count());
	Restart();
	EXPECT_EQ(3, count());

	// 真ん中を 1 つ消す：設定画面は、詰めた一覧と、空にした最後の 1 つを渡す
	ASSERT_TRUE(SetCommonSettings(u"Types(0)", { values[0], { entry(1), values[2].second }, { entry(2), u"" } }));
	EXPECT_EQ(2, count());
	for (int round = 0; round < 2; ++round) {
		Restart();
		EXPECT_EQ(2, count());
		EXPECT_EQ(values[2].second, GetCommonSetting(u"Types(0)", entry(1)).value_or(u""));
		EXPECT_EQ(std::string::npos, ReadBytes(IniPath()).find("KDct[02]=1,")) << "3 つ目は書かない";
	}
	// 全部消す
	ASSERT_TRUE(SetCommonSettings(u"Types(0)", { { entry(0), u"" }, { entry(1), u"" } }));
	EXPECT_EQ(0, count());
	Restart();
	EXPECT_EQ(0, count());
}

// ---------------------------------------------------------------------------
// C41：古い版が保存した sakura.ini のキー割り当て（行の並びが今と違う）
// ---------------------------------------------------------------------------

TEST_F(MacRetest9Test, KeyBindLinesInOldOrder)
{
	const auto table = [] {
		std::vector<int> functions;
		for (int key = 0; key < 0x110; ++key) {
			for (int mod = 0; mod < 8; ++mod) functions.push_back(FunctionForKey(static_cast<std::uint16_t>(key), static_cast<std::uint8_t>(mod)));
		}
		return functions;
	};
	const auto mouse = [] {
		std::vector<int> functions;
		for (int button = 0; button < 11; ++button) {
			for (int mod = 0; mod < 8; ++mod) functions.push_back(FunctionForMouse(button, static_cast<std::uint8_t>(mod)));
		}
		return functions;
	};
	ASSERT_TRUE(SaveSettings());
	const auto keys = table(), buttons = mouse();
	ASSERT_LT(200, std::count_if(keys.begin(), keys.end(), [](int f) { return f != 0; }));
	ASSERT_LT(0, std::count_if(buttons.begin(), buttons.end(), [](int f) { return f != 0; }));

	// 今のファイルを、キー割り当ての行とそれ以外に分ける
	std::vector<std::string> before, lines, after;
	{
		std::string text = ReadBytes(IniPath());
		for (size_t pos = 0; pos < text.size();) {
			const size_t end = std::min(text.find("\r\n", pos), text.size());
			const std::string line = text.substr(pos, end - pos);
			if (line.starts_with("KeyBind[")) lines.push_back(line.substr(line.find('=') + 1));
			else (lines.empty() ? before : after).push_back(line);
			pos = end + 2;
		}
	}
	ASSERT_LE(100u, lines.size());
	const auto startWith = [&](const std::vector<std::string>& values) {
		std::string text;
		for (const auto& line : before) text += line + "\r\n";
		for (size_t i = 0; i < values.size(); ++i) {
			char name[32];
			std::snprintf(name, sizeof(name), "KeyBind[%03zu]=", i);
			text += name + values[i] + "\r\n";
		}
		for (const auto& line : after) text += line + "\r\n";
		Shutdown(false);
		WriteBytes(IniPath(), text);
		ASSERT_TRUE(Startup());
	};

	{
		SCOPED_TRACE("今と同じ並び");
		startWith(lines);
		EXPECT_EQ(keys, table());
		EXPECT_EQ(buttons, mouse());
	}
	{
		SCOPED_TRACE("2013-12 より前：マウスのキーコードは 0000");
		auto old = lines;
		for (int i = 0; i < 11; ++i) old[i].replace(0, 4, "0000");
		startWith(old);
		EXPECT_EQ(keys, table());
		EXPECT_EQ(buttons, mouse());
	}
	{
		SCOPED_TRACE("2013-06 より前：ホイールの 4 行もない");
		std::vector<std::string> old;
		for (size_t i = 0; i < lines.size(); ++i) {
			if (i >= 7 && i <= 10) continue;
			old.push_back(i < 7 ? "0000" + lines[i].substr(4) : lines[i]);
		}
		startWith(old);
		EXPECT_EQ(keys, table());
		EXPECT_EQ(buttons, mouse());
		Restart();	// 保存し直した後も
		EXPECT_EQ(keys, table());
		EXPECT_EQ(buttons, mouse());
	}
	{
		SCOPED_TRACE("逆の並び");
		startWith({ lines.rbegin(), lines.rend() });
		EXPECT_EQ(keys, table());
		EXPECT_EQ(buttons, mouse());
	}
	{
		SCOPED_TRACE("変えた割り当ても、古い並びから読める");
		std::vector<std::string> old(lines.begin() + 11, lines.end());
		size_t f1 = 0;
		while (f1 < old.size() && !old[f1].starts_with("0070,")) ++f1;	// F1
		ASSERT_LT(f1, old.size());
		const size_t first = old[f1].find(',') + 1;
		old[f1].replace(first, old[f1].find(',', first) - first, "31603");
		startWith(old);
		EXPECT_EQ(31603, FunctionForKey(0x70, 0));
		auto expected = keys;
		expected[0x70 * 8] = 31603;
		EXPECT_EQ(expected, table());
	}
}

//! 古い版が書き出した .key（ホイールの 4 行がなく、96 行）も、後ろのキー（「/」「_」「アプリキー」など）まで全部取り込む
TEST_F(MacRetest9Test, ImportKeyFileOfAnOldVersion)
{
	constexpr int kMark = 31603, kMouse = 11, kWheelFrom = 7, kWheelTo = 10;
	const auto source = CommandSettingsEditor::Create();
	const int count = source->KeyCount();
	ASSERT_LT(90, count);
	for (int key = kMouse; key < count; ++key) source->SetKeyFunction(key, 0, kMark);
	Text message;
	const auto exported = m_dir / "now.key";
	ASSERT_TRUE(source->ExportKeyBind(exported.u16string(), message)) << Str(message);
	std::string text = ReadBytes(exported), old;
	int rows = 0;
	for (size_t pos = 0; pos < text.size();) {
		const size_t end = std::min(text.find("\r\n", pos), text.size());
		std::string line = text.substr(pos, end - pos);
		pos = end + 2;
		if (line.find("KEYBIND_COUNT=") != std::string::npos) line = "KEYBIND_COUNT=" + std::to_string(count - (kWheelTo - kWheelFrom + 1));
		if (line.starts_with("KeyBind[")) {
			const int row = std::stoi(line.substr(8));
			if (kWheelFrom <= row && row <= kWheelTo) continue;
			char name[32];
			std::snprintf(name, sizeof(name), "KeyBind[%03d]=", rows++);
			line = name + (row < kWheelFrom ? "0000" + line.substr(line.find('=') + 5) : line.substr(line.find('=') + 1));
		}
		old += line + "\r\n";
	}
	ASSERT_EQ(count - (kWheelTo - kWheelFrom + 1), rows);
	const auto editor = CommandSettingsEditor::Create();
	std::vector<int> mouse;
	for (int key = 0; key < kMouse; ++key) mouse.push_back(editor->KeyFunction(key, 0));
	ASSERT_TRUE(editor->ImportKeyBind(File("old.key", old).u16string(), message)) << Str(message);
	EXPECT_EQ(count, editor->KeyCount());
	for (int key = kMouse; key < count; ++key) EXPECT_EQ(kMark, editor->KeyFunction(key, 0)) << key << " 番目のキー";
	for (int key = 0; key < kMouse; ++key) EXPECT_EQ(mouse[key], editor->KeyFunction(key, 0)) << "マウス " << key;
}

// ---------------------------------------------------------------------------
// D41：ディスクの空きがないとき、書き切れなかったのに成功したことにしない
// ---------------------------------------------------------------------------

TEST_F(MacRetest9Test, KeyMacroThatCannotBeWrittenIsAnError)
{
	std::vector<MacroCall> calls;
	for (int i = 0; i < 2000; ++i) calls.push_back({ 31603, { MacroArg::String(u"text" + Num(i)) } });
	const auto path = m_dir / "macro.mac";
	ASSERT_TRUE(SaveKeyMacroFile(path.u16string(), calls));
	const auto size = fs::file_size(path);
	ASSERT_LT(20000u, size);
	for (const rlim_t limit : { rlim_t(0), rlim_t(100), rlim_t(4096), rlim_t(size - 1) }) {
		SCOPED_TRACE(limit);
		const WriteLimit full(limit);
		EXPECT_FALSE(SaveKeyMacroFile(path.u16string(), calls));
	}
	{
		const WriteLimit enough(size);
		EXPECT_TRUE(SaveKeyMacroFile(path.u16string(), calls));
	}
	EXPECT_EQ(size, fs::file_size(path));
	// 短いマクロ：書き出しのバッファーに入るので、閉じるときに初めて失敗が分かる
	const WriteLimit full(0);
	EXPECT_FALSE(SaveKeyMacroFile((m_dir / "short.mac").u16string(), { calls[0] }));
}

TEST_F(MacRetest9Test, ExportThatCannotBeWrittenIsAnError)
{
	ASSERT_TRUE(SetCommonSettings(u"Types(1)", { { u"RxKey[000]", u"RXK1,/abc/k" }, { u"KDct[00]", u"1,about,/tmp/dict.khp" } }));
	for (const auto kind : { TypeSettingFile::Colors, TypeSettingFile::RegexKeywords, TypeSettingFile::KeywordHelp }) {
		SCOPED_TRACE(static_cast<int>(kind));
		const auto path = m_dir / ("export-" + std::to_string(static_cast<int>(kind)));
		const auto written = ExportTypeSettingFile(kind, 1, {}, path.u16string());
		EXPECT_TRUE(written.succeeded);
		ASSERT_LT(0u, fs::file_size(path));
		const WriteLimit full(0);
		const auto failed = ExportTypeSettingFile(kind, 1, {}, path.u16string());
		EXPECT_FALSE(failed.succeeded);
		EXPECT_NE(Text::npos, failed.message.find(path.u16string())) << "どのファイルかが分かる";
	}
	auto editor = KeywordSetEditor::Create();
	const auto path = m_dir / "set.kwd";
	Text message;
	EXPECT_TRUE(editor->Export(0, path.u16string(), message));
	const WriteLimit full(0);
	EXPECT_FALSE(editor->Export(0, path.u16string(), message));
	EXPECT_NE(Text::npos, message.find(path.u16string()));
}

// ---------------------------------------------------------------------------
// D45：壊れた UTF-32LE（範囲の外の値）。前は、その行から後ろが全部なくなった
// ---------------------------------------------------------------------------

TEST_F(MacRetest9Test, BrokenUtf32KeepsTheOtherLines)
{
	const auto bytes = [](const std::u32string& text, bool little) {
		std::string s;
		for (const char32_t c : text) {
			for (int i = 0; i < 4; ++i) s += static_cast<char>(c >> 8 * (little ? i : 3 - i));
		}
		return s;
	};
	for (const char32_t bad : { char32_t(0x110000), char32_t(0x7FFFFFFF), char32_t(0xFFFFFFFF), char32_t(0x00410042) }) {
		SCOPED_TRACE(static_cast<std::uint32_t>(bad));
		std::u32string text;
		for (int i = 0; i < 10; ++i) {
			text += U"line ";
			text += static_cast<char32_t>(U'0' + i);
			if (i == 4) text += std::u32string(3, bad) + U"x";
			text += U"\n";
		}
		for (const bool little : { true, false }) {
			SCOPED_TRACE(little ? "UTF-32LE" : "UTF-32BE");
			auto doc = Document::Create();
			OpenOptions options;
			options.encoding = little ? encoding::UTF32LE : encoding::UTF32BE;
			options.useHistory = false;
			const std::string original = bytes(text, little);
			ASSERT_EQ(Result::Ok, doc->Open(File("utf32.txt", original).u16string(), options));
			EXPECT_EQ(10, doc->LineCount());
			for (const int line : { 0, 3, 5, 9 }) EXPECT_EQ(u"line " + Num(line), doc->GetLine(line, false));
			const Text broken = doc->GetLine(4, false);
			EXPECT_TRUE(broken.starts_with(u"line 4") && broken.ends_with(u"x"));
			// 保存しても、ほかの行はそのまま
			const auto saved = m_dir / "saved.txt";
			ASSERT_EQ(Result::Ok, doc->SaveAs(saved.u16string()));
			const std::string after = ReadBytes(saved);
			const std::string head = bytes(U"line 0\nline 1\nline 2\nline 3\nline 4", little), tail = bytes(U"x\nline 5\nline 6\nline 7\nline 8\nline 9\n", little);
			EXPECT_TRUE(after.starts_with(head));
			EXPECT_TRUE(after.ends_with(tail));
		}
	}
	// 正しいファイル（サロゲートになる字も）
	auto doc = Document::Create();
	OpenOptions options;
	options.encoding = encoding::UTF32LE;
	ASSERT_EQ(Result::Ok, doc->Open(File("ok.txt", bytes(U"a😀b𠮷\n日本語\n", true)).u16string(), options));
	EXPECT_EQ(u"a😀b𠮷\n日本語\n", doc->GetText());
}

// ---------------------------------------------------------------------------
// D46：tags の最後の行が長いときも、全部の名前が見つかる
// ---------------------------------------------------------------------------

TEST_F(MacRetest9Test, EveryNameInTagsIsFound)
{
	const auto dir = m_dir / "tags";
	fs::create_directories(dir);
	WriteBytes(dir / "main.c", "x\n");
	SetCommonSetting(u"Common", u"nTagJumpMode", u"1");
	std::mt19937 random(9);
	const auto pick = [&](int low, int high) { return std::uniform_int_distribution<int>(low, high)(random); };
	for (int round = 0; round < 400; ++round) {
		SCOPED_TRACE(round);
		std::vector<std::string> names;
		const int count = pick(1, 40);
		for (int i = 0; i < count; ++i) {
			std::string name(1, static_cast<char>(pick(0, 1) ? pick('A', 'Z') : pick('a', 'z')));
			const int length = pick(0, 1) ? pick(0, 5) : pick(0, 60);
			for (int k = 0; k < length; ++k) name += static_cast<char>(pick(0, 9) ? pick('a', 'z') : '_');
			names.push_back(name);
		}
		std::sort(names.begin(), names.end());
		names.erase(std::unique(names.begin(), names.end()), names.end());
		std::string text = "!_TAG_FILE_FORMAT\t2\t/extended format/\n!_TAG_FILE_SORTED\t1\t/0=unsorted, 1=sorted, 2=foldcase/\n";
		for (size_t i = 0; i < names.size(); ++i) {
			const bool last = i + 1 == names.size();
			// 最後の行のパスを長くする（400 回に 1 回以上は、前の行よりずっと長い）
			const std::string folder(static_cast<size_t>(last ? pick(0, 200) : pick(0, 40)), 'd');
			text += names[i] + "\t" + folder + "/a.c\t" + std::to_string(i + 1) + ";\"\tf\n";
		}
		WriteBytes(dir / "tags", text);
		for (size_t i = 0; i < names.size(); ++i) {
			TagJumpList list((dir / "main.c").u16string(), true);
			ASSERT_EQ(1, list.FindDirect(Text(names[i].begin(), names[i].end()))) << names[i] << "（" << i + 1 << "／" << names.size() << "）\n" << text;
			ASSERT_EQ(static_cast<int>(i + 1), list.Items().at(0).line);
		}
		for (const char* missing : { "0", "Zzzzzz~", "zzzzzz~", "a~" }) {	// ない名前でも、終わる
			TagJumpList list((dir / "main.c").u16string(), true);
			const std::string name(missing);
			EXPECT_EQ(0, list.FindDirect(Text(name.begin(), name.end())));
		}
	}
}

// ---------------------------------------------------------------------------
// D48：値の中の改行（マクロの置換の文字など）。前は、次の起動で別の設定・セクションとして読まれた
// ---------------------------------------------------------------------------

TEST_F(MacRetest9Test, LineBreaksInValuesDoNotBreakTheFile)
{
	const Text height = GetCommonSetting(u"Common", u"nRulerHeight").value();
	for (const Text& eol : { Text(u"\r\n"), Text(u"\n"), Text(u"\r") }) {
		SCOPED_TRACE(Num(eol[0]).size());
		AddSearchKey(u"older");
		AddReplaceKey(u"older");
		AddReplaceKey(u"first" + eol + u"[memo]" + eol + u"second");
		AddSearchKey(u"abc" + eol + u"[Common]" + eol + u"nRulerHeight=3");
		AddSearchKey(u"newer");
		Restart();
		const auto search = SearchKeyHistory();
		ASSERT_LE(3u, search.size());
		EXPECT_EQ(u"newer", search[0]);
		EXPECT_EQ(u"abc", search[1]) << "最初の改行まで";
		EXPECT_EQ(u"older", search[2]) << "後ろの履歴は残る";
		const auto replace = ReplaceKeyHistory();
		ASSERT_LE(2u, replace.size());
		EXPECT_EQ(u"first", replace[0]);
		EXPECT_EQ(u"older", replace[1]);
		EXPECT_EQ(height, GetCommonSetting(u"Common", u"nRulerHeight").value()) << "ほかの設定は変わらない";
	}
}

// ---------------------------------------------------------------------------
// D49：カスタムメニューの項目を減らしてから足す（前は、前にあった項目のアクセスキーが付いた）
// ---------------------------------------------------------------------------

TEST_F(MacRetest9Test, NewCustomMenuItemHasNoAccessKey)
{
	const auto items = [] { return CommandSettingsEditor::Create()->CustomMenuItems(0); };
	// 設定画面と同じように、変わった項目だけを渡す（もとも今も空の項目は渡さない）
	const auto apply = [](const std::vector<CommandSettingsEditor::CustomMenuItem>& next) {
		auto editor = CommandSettingsEditor::Create();
		editor->SetCustomMenuItems(0, next);
		std::vector<std::pair<Text, Text>> changes;
		for (const auto& [key, value] : editor->IniValues(u"CustMenu")) {
			if (GetCommonSetting(u"CustMenu", key).value_or(u"") != value) changes.emplace_back(key, value);
		}
		ASSERT_TRUE(SetCommonSettings(u"CustMenu", changes));
	};
	const auto first = items();
	ASSERT_LT(5u, first.size());
	auto next = first;
	next.erase(next.begin() + 2, next.begin() + 5);	// 3 つ減らす
	apply(next);
	ASSERT_EQ(next.size(), items().size());
	for (int i = 0; i < 6; ++i) next.push_back({ 30211, 0 });	// やり直し
	apply(next);
	const auto now = items();
	ASSERT_EQ(next.size(), now.size());
	for (size_t i = 0; i < now.size(); ++i) {
		EXPECT_EQ(next[i].code, now[i].code) << i;
		EXPECT_EQ(next[i].accessKey, now[i].accessKey) << i;
	}
	// 起動し直しても同じ
	Restart();
	const auto again = items();
	ASSERT_EQ(next.size(), again.size());
	for (size_t i = 0; i < again.size(); ++i) EXPECT_EQ(next[i].accessKey, again[i].accessKey) << i;
}

// ---------------------------------------------------------------------------
// D50：TAB 幅 1（前は 2 になった）
// ---------------------------------------------------------------------------

TEST_F(MacRetest9Test, TabWidthOne)
{
	const Text ints = GetCommonSetting(u"Types(0)", u"nInts").value();
	for (const int width : { 1, 2, 4, 64 }) {
		SCOPED_TRACE(width);
		ASSERT_TRUE(SetCommonSetting(u"Types(0)", u"nInts", WithInt(ints, 3, width)));
		EXPECT_EQ(width, IntAt(GetCommonSetting(u"Types(0)", u"nInts").value(), 3));
		Restart();
		EXPECT_EQ(width, IntAt(GetCommonSetting(u"Types(0)", u"nInts").value(), 3));
	}
	ASSERT_TRUE(SetCommonSetting(u"Types(0)", u"nInts", WithInt(ints, 3, 0)));
	EXPECT_EQ(1, IntAt(GetCommonSetting(u"Types(0)", u"nInts").value(), 3)) << "0 は 1 に（0 だと止まる）";
	auto doc = Document::Create();
	ASSERT_EQ(Result::Ok, doc->Insert(Position{}, u"\t\tabc\r\na\tb\r\n"));
	EXPECT_EQ(doc->LogicToLayout({ 1, 1 }).x * 2, doc->LogicToLayout({ 0, 2 }).x) << "TAB 1 つは半角 1 字の幅";
	EXPECT_EQ(doc->LogicToLayout({ 1, 1 }).x * 2, doc->LogicToLayout({ 1, 2 }).x);
}

// ---------------------------------------------------------------------------
// D85：まだ何も書いていない新しい文書のタイプを変えると、文字コード・BOM・改行コードもタイプの既定になる
// ---------------------------------------------------------------------------

TEST_F(MacRetest9Test, NewDocumentTakesTheEncodingOfTheType)
{
	const auto type = [](int index) { return Text(u"Types(" + Num(index) + u")"); };
	ASSERT_TRUE(SetCommonSettings(type(1), { { u"eDefaultCodetype", u"0" }, { u"bDefaultBom", u"0" }, { u"eDefaultEoltype", u"2" } }));	// SJIS・LF
	ASSERT_TRUE(SetCommonSettings(type(2), { { u"eDefaultCodetype", u"4" }, { u"bDefaultBom", u"1" }, { u"eDefaultEoltype", u"1" } }));	// UTF-8 BOM 付き・CRLF
	const auto info = [](const Document& doc) {
		const auto i = doc.GetFileInfo();
		return std::tuple<int, bool, Eol>(i.encoding, i.bom, doc.GetNewLineEol());
	};
	const std::tuple<int, bool, Eol> sjis{ encoding::SJIS, false, Eol::LF }, utf8bom{ encoding::UTF8, true, Eol::CRLF };

	auto doc = Document::Create();
	const auto original = info(*doc);
	ASSERT_NE(sjis, original);
	ASSERT_TRUE(doc->ChangeTypeTemporarily(1));
	EXPECT_EQ(sjis, info(*doc));
	EXPECT_FALSE(doc->IsModified());
	ASSERT_TRUE(doc->ChangeTypeTemporarily(2));
	EXPECT_EQ(utf8bom, info(*doc));

	// 何か書いたら変えない
	ASSERT_EQ(Result::Ok, doc->Insert(Position{}, u"a"));
	ASSERT_TRUE(doc->ChangeTypeTemporarily(1));
	EXPECT_EQ(utf8bom, info(*doc));

	// 開いたファイルは変えない（空のファイルでも）
	for (const std::string bytes : { "abc\n", "" }) {
		SCOPED_TRACE(bytes.size());
		auto file = Document::Create();
		OpenOptions options;
		options.useHistory = false;
		ASSERT_EQ(Result::Ok, file->Open(File("file.txt", bytes).u16string(), options));
		const auto opened = info(*file);
		ASSERT_TRUE(file->ChangeTypeTemporarily(1));
		EXPECT_EQ(std::get<0>(opened), std::get<0>(info(*file)));
		EXPECT_EQ(std::get<1>(opened), std::get<1>(info(*file)));
	}
	// 起動の引数の -CODE=：タイプの既定と違う文字コードなら、その文字コードの既定の BOM と CRLF
	auto coded = Document::Create();
	ASSERT_TRUE(coded->ChangeTypeTemporarily(1));
	coded->SetEncodingWhenCreate(encoding::UTF16LE);
	EXPECT_EQ((std::tuple<int, bool, Eol>{ encoding::UTF16LE, true, Eol::CRLF }), info(*coded));
	coded->SetEncodingWhenCreate(encoding::SJIS);
	EXPECT_EQ(sjis, info(*coded));
	coded->SetEncodingWhenCreate(-12345);	// ない番号
	EXPECT_EQ(sjis, info(*coded));
}
