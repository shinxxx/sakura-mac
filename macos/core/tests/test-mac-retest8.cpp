/*! @file
	@brief 第 8 次全面重测で見つけた問題の回帰テスト（核心库）

	番号は報告の一覧（A1〜D34）と同じ。
	- A1  終了するとき、窓口が閉じ終わるまで共有データを片づけない
	- A2  BOM のない UTF-8 の単語ファイル・キーワード辞書・ルールファイル
	- A3  文字化けした行・とても長い行の F12（パスに変えられない文字で例外を出さない）
	- A6  矩形選択のソートで空行が最後に来るとき、中身のない行を作らない
	- A14 HTML のアウトライン解析の階層が 0 より小さくならない
	- B20 沙盒で、選んだファイルそのものにしか書けないときの設定のエクスポート
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"
#include "sakura_core/SakuraCore.h"
#include "env/DLLSHAREDATA.h"
#include "env/CDataProfile.h"
#include "util/file.h"

#include <csignal>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <string>

#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

namespace fs = std::filesystem;
using namespace sakura::core;

namespace {

void WriteBytes(const fs::path& path, const std::string& bytes)
{
	std::ofstream out(path, std::ios::binary);
	out.write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
}

std::string ReadBytes(const fs::path& path)
{
	std::ifstream in(path, std::ios::binary);
	return std::string(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
}

Position P(int line, int column) { return Position{ line, column }; }

Text Num(int n)
{
	const std::string s = std::to_string(n);
	return Text(s.begin(), s.end());
}

/*!
	書ける大きさを制限して、ディスクの空きがなくなったのと同じ状態にする（このプロセスだけ）
*/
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

class MacRetest8Test : public ::testing::Test {
protected:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		m_dir = fs::path(std::getenv("HOME")) / "retest8-work";
		RemoveAll();
		fs::create_directories(m_dir);
	}
	void TearDown() override
	{
		Shutdown(false);
		RemoveAll();
	}
	void RemoveAll() const
	{
		std::error_code ec;
		if (fs::exists(m_dir, ec)) {
			::chmod(m_dir.c_str(), 0755);
			for (const auto& entry : fs::recursive_directory_iterator(m_dir, ec)) {
				if (entry.is_directory()) ::chmod(entry.path().c_str(), 0755);
			}
		}
		fs::remove_all(m_dir, ec);
	}
	fs::path File(const fs::path& name, const std::string& bytes) const
	{
		const auto path = m_dir / name;
		fs::create_directories(path.parent_path());
		WriteBytes(path, bytes);
		return path;
	}
	static std::unique_ptr<Document> New(const Text& text)
	{
		auto doc = Document::Create();
		EXPECT_EQ(Result::Ok, doc->Insert(Position{}, text));
		return doc;
	}

	fs::path m_dir;
};

//! タイプ別設定の項目を変えて、テストが終わったら戻す
class TypeValues {
public:
	TypeValues(Document& doc, const std::vector<std::pair<Text, Text>>& values)
		: m_doc(doc), m_section(u"Types(" + Num(doc.GetFileInfo().typeIndex) + u")")
	{
		for (const auto& [key, value] : values) {
			m_saved.emplace_back(key, GetCommonSetting(m_section, key).value_or(u""));
			EXPECT_TRUE(SetCommonSetting(m_section, key, value));
		}
		m_doc.ApplyTypeSettingChange(m_doc.GetFileInfo().typeIndex);
	}
	~TypeValues()
	{
		for (const auto& [key, value] : m_saved) SetCommonSetting(m_section, key, value);
		m_doc.ApplyTypeSettingChange(m_doc.GetFileInfo().typeIndex);
	}
private:
	Document& m_doc;
	Text m_section;
	std::vector<std::pair<Text, Text>> m_saved;
};

} // namespace

// ---------------------------------------------------------------------------
// A1：⌘Q のあと、macOS が窓口を閉じている間も共有データを使う（停靠したアウトラインが消えて本文を折り返し直すなど）
// ---------------------------------------------------------------------------

TEST_F(MacRetest8Test, PrepareForExitKeepsSharedDataAlive)
{
	auto doc = New(u"int f()\r\n{\r\n}\r\n");
	ASSERT_TRUE(SetCommonSetting(u"Common", u"nOPENFOLDERArrNum_MAX", u"7"));
	const fs::path ini(SettingsFilePath());
	std::error_code ec;
	fs::remove(ini, ec);

	PrepareForExit(false);
	EXPECT_FALSE(fs::exists(ini)) << "保存しないと言われたら書かない";

	PrepareForExit(true);
	ASSERT_TRUE(fs::exists(ini)) << "設定は書き終わっている";
	EXPECT_NE(std::string::npos, ReadBytes(ini).find("nOPENFOLDERArrNum_MAX=7"));

	// 片づけていないので、窓口が閉じるまでの処理（折り返しのやり直し・設定の読み取り・解析）が動く
	EXPECT_TRUE(IsStarted());
	EXPECT_EQ(std::optional<Text>(u"7"), GetCommonSetting(u"Common", u"nOPENFOLDERArrNum_MAX"));
	EXPECT_EQ(Result::Ok, doc->Insert(P(0, 0), u"static "));
	EXPECT_LT(0, doc->LayoutLineCount());
	EXPECT_FALSE(doc->AnalyzeOutline(OutlineType::Cpp).items.empty());
}

// プロセスの終わりまで（静的オブジェクトの破棄まで）使っても、異常終了しない
TEST_F(MacRetest8Test, PrepareForExitThenExitProcess)
{
	std::fflush(nullptr);
	const pid_t child = ::fork();
	ASSERT_LE(0, child);
	if (child == 0) {
		// 窓口が持っている文書のように、終わるまで捨てない
		static auto doc = Document::Create();
		doc->Insert(Position{}, u"abc\r\n");
		PrepareForExit(false);
		std::atexit([] {
			doc->Insert(Position{}, u"x");
			if (doc->LayoutLineCount() < 1 || !IsStarted()) ::_exit(3);
		});
		std::exit(0);
	}
	int status = 0;
	ASSERT_EQ(child, ::waitpid(child, &status, 0));
	EXPECT_TRUE(WIFEXITED(status)) << "シグナル " << WTERMSIG(status);
	EXPECT_EQ(0, WEXITSTATUS(status));
}

// ---------------------------------------------------------------------------
// A2：BOM のない UTF-8 の単語ファイル・キーワード辞書
// ---------------------------------------------------------------------------

TEST_F(MacRetest8Test, WordFileInUtf8WithoutBom)
{
	const std::string words = "; コメント\n日本語\n日記\n説明\nabc\n𠮷野家\n";
	const auto plain = File("words-utf8.kwd", words);
	const auto bom = File("words-bom.kwd", "\xEF\xBB\xBF" + words);
	auto doc = New(u"日");
	std::vector<Text> results[2];
	int i = 0;
	for (const auto& path : { bom, plain }) {
		TypeValues t(*doc, { { u"szHokanFile", path.u16string() }, { u"bUseHokanByFile", u"0" }, { u"bUseHokanByKeyword", u"0" } });
		EXPECT_NO_THROW(results[i] = doc->HokanCandidates(u"日", P(0, 1)));
		EXPECT_EQ(std::vector<Text>({ u"𠮷野家" }), doc->HokanCandidates(u"𠮷", P(0, 1)));
		++i;
	}
	EXPECT_EQ(std::vector<Text>({ u"日本語", u"日記" }), results[0]);
	EXPECT_EQ(results[0], results[1]) << "BOM がなくても同じ";
}

TEST_F(MacRetest8Test, WordFileInShiftJisStillWorks)
{
	// 「日本語」「日記」の Shift_JIS
	const auto path = File("words-sjis.kwd", "\x93\xFA\x96\x7B\x8C\xEA\r\n\x93\xFA\x8B\x4C\r\nabc\r\n");
	auto doc = New(u"日");
	TypeValues t(*doc, { { u"szHokanFile", path.u16string() }, { u"bUseHokanByFile", u"0" }, { u"bUseHokanByKeyword", u"0" } });
	EXPECT_EQ(std::vector<Text>({ u"日本語", u"日記" }), doc->HokanCandidates(u"日", P(0, 1)));
	EXPECT_EQ(std::vector<Text>({ u"abc" }), doc->HokanCandidates(u"ab", P(0, 1)));
}

TEST_F(MacRetest8Test, WordFileBrokenLinesAreSkipped)
{
	// Shift_JIS としても UTF-8 としても読めない行（0xFF、途中で切れた 2 バイト文字）は飛ばし、ほかの行は使う
	const auto path = File("words-broken.kwd", "abc1\r\n\xFF\xFF\xFE\r\nabc2\r\n\x93\xFA\x81\r\nabc3\r\n");
	auto doc = New(u"abc");
	TypeValues t(*doc, { { u"szHokanFile", path.u16string() }, { u"bUseHokanByFile", u"0" }, { u"bUseHokanByKeyword", u"0" } });
	std::vector<Text> words;
	ASSERT_NO_THROW(words = doc->HokanCandidates(u"abc", P(0, 3)));
	EXPECT_EQ(std::vector<Text>({ u"abc1", u"abc2", u"abc3" }), words);
}

TEST_F(MacRetest8Test, KeywordDictionaryInUtf8WithoutBom)
{
	const std::string text = "; 辞書\n関数,メソッド /// 処理をまとめたもの\\n2 行目\n変数 /// 値を入れる箱\n";
	const auto plain = File("dict-utf8.khp", text);
	const auto broken = File("dict-broken.khp", "\xFF\xFE\xFF /// x\r\nabc /// ok\r\n");
	auto doc = New(u"x");
	TypeValues t(*doc, { { u"bUseKeyWordHelp", u"1" }, { u"KDct[00]", u"1,b," + broken.u16string() }, { u"KDct[01]", u"1,u," + plain.u16string() },
						 { u"bUseKeyHelpAllSearch", u"0" }, { u"bUseKeyHelpKeyDisp", u"0" }, { u"bUseKeyHelpPrefix", u"0" } });
	Document::KeywordHelp help;
	ASSERT_NO_THROW(help = doc->LookupKeywordHelp(u"メソッド"));
	EXPECT_TRUE(help.hit);
	EXPECT_EQ(u"処理をまとめたもの\n2 行目", help.info);
	EXPECT_EQ(u"値を入れる箱", doc->LookupKeywordHelp(u"変数").info);
	EXPECT_EQ(u"ok", doc->LookupKeywordHelp(u"abc").info) << "読めない行のある辞書も、ほかの行は使う";
}

// ---------------------------------------------------------------------------
// A3：F12（タグジャンプ）
// ---------------------------------------------------------------------------

TEST_F(MacRetest8Test, TagJumpOnGarbledLines)
{
	// Shift_JIS を UTF-8 として開いた行には、対になっていないサロゲート（壊れたバイト）が入る
	const Text lone(1, char16_t(0xDC93));
	const Text high(1, char16_t(0xD842));
	for (const auto& line : { lone + u"あ" + lone, u"/tmp/" + lone + u"/a.txt(1,1): x", high, u"a" + high + u".c(3): x", lone + lone + lone }) {
		auto doc = New(line + u"\r\n");
		std::optional<TagJumpTarget> target;
		EXPECT_NO_THROW(target = FindTagJump(*doc, 0));
		EXPECT_FALSE(target.has_value());
		EXPECT_NO_THROW(target = FindTagJump(*doc, 0, Text(m_dir.u16string())));
		EXPECT_FALSE(target.has_value());
	}
}

TEST_F(MacRetest8Test, TagJumpOnLongLines)
{
	// 原版は 1 行の先頭から 259 文字（_MAX_PATH）までをパスとして調べる。ちょうどそこで 2 単位の文字が切れる行
	for (int before = 250; before <= 270; ++before) {
		SCOPED_TRACE(before);
		auto doc = New(Text(size_t(before), u'あ') + u"𠮷" + Text(300, u'い') + u"\r\n");
		std::optional<TagJumpTarget> target;
		EXPECT_NO_THROW(target = FindTagJump(*doc, 0));
		EXPECT_FALSE(target.has_value());
	}
}

TEST_F(MacRetest8Test, TagJumpStillFindsFilesWithEmojiNames)
{
	const auto path = File(fs::path(u8"絵文字😀.txt"), "x\n");
	auto doc = New(Text(path.u16string()) + u"(1,1): x\r\n");
	const auto target = FindTagJump(*doc, 0);
	ASSERT_TRUE(target.has_value());
	EXPECT_EQ(Text(path.u16string()), target->path);
}

TEST_F(MacRetest8Test, FileFunctionsDoNotThrowOnBrokenNames)
{
	const Text broken[] = { Text(1, char16_t(0xD83D)), u"/tmp/" + Text(1, char16_t(0xDE00)) + u"/a.txt", Text(2, char16_t(0xDC00)) };
	for (const auto& name : broken) {
		EXPECT_NO_THROW({
			EXPECT_FALSE(IsFileExists(name.c_str(), true));
			EXPECT_FALSE(IsDirectory(name.c_str()));
			(void)IsInvalidFilenameChars(name.c_str());
		});
		GrepOptions options;
		options.key = u"x";
		options.files = u"*.*";
		options.folders = name;
		EXPECT_NO_THROW(GrepSession(options).Run());
	}
}

// ---------------------------------------------------------------------------
// A6：矩形選択のソート
// ---------------------------------------------------------------------------

TEST_F(MacRetest8Test, SortWithEmptyLineAtTheEnd)
{
	struct Case { Text before; bool ascending; Text after; int lines; };
	const Case cases[] = {
		{ u"bb\r\n\r\naa", false, u"bb\r\naa\r\n", 2 },
		{ u"bb\r\n\r\naa", true, u"\r\naa\r\nbb", 3 },
		{ u"\r\nb", false, u"b\r\n", 1 },
		{ u"b\r\n\r\n\r\na", false, u"b\r\na\r\n\r\n", 3 },
	};
	for (const auto& c : cases) {
		SCOPED_TRACE(sakura::u16::to_utf8(std::u16string_view(c.before)) + (c.ascending ? " 昇順" : " 降順"));
		auto doc = New(c.before);
		const auto sort = [&](bool ascending) {
			BoxRange range;
			range.top = 0;
			range.bottom = doc->LayoutLineCount() - 1;
			range.left = 0;
			range.right = 40;
			return doc->SortBoxLines(range, ascending).has_value();
		};
		ASSERT_TRUE(sort(c.ascending));
		EXPECT_EQ(c.after, doc->GetText());
		EXPECT_EQ(c.lines, doc->LineCount()) << "中身のない行を作らない";
		for (int line = 0; line < doc->LineCount(); ++line) {
			EXPECT_FALSE(doc->GetLine(line, true).empty()) << line;
		}
		// 取り消し・やり直し
		ASSERT_EQ(Result::Ok, doc->Undo());
		EXPECT_EQ(c.before, doc->GetText());
		ASSERT_EQ(Result::Ok, doc->Redo());
		EXPECT_EQ(c.after, doc->GetText());
		EXPECT_EQ(c.lines, doc->LineCount());
		// もう一度ソート・最後に入力・全部削除（以前はここで落ちた）
		sort(!c.ascending);
		EXPECT_EQ(Result::Ok, doc->Insert(doc->EndPosition(), u"Z"));
		EXPECT_EQ(u'Z', doc->GetText().back());
		EXPECT_EQ(Result::Ok, doc->Delete(Range{ Position{}, doc->EndPosition() }));
		EXPECT_TRUE(doc->GetText().empty());
	}
}

// ---------------------------------------------------------------------------
// A14：HTML のアウトライン解析
// ---------------------------------------------------------------------------

TEST_F(MacRetest8Test, HtmlOutlineDepthIsNeverNegative)
{
	const auto depths = [](const Text& html) {
		auto doc = New(html);
		const auto result = doc->AnalyzeOutline(OutlineType::Html);
		std::string s;
		for (const auto& item : result.items) s += (s.empty() ? "" : " ") + sakura::u16::to_utf8(std::u16string_view(item.name)) + ":" + std::to_string(item.depth);
		return s;
	};
	// 一番外側の <p>…</p> が続く（以前は 2 つ目が -1 になった）
	EXPECT_EQ("p a:0 p b:0 p c:0", depths(u"<p>a</p>\n<p>b</p>\n<p>c</p>\n"));
	EXPECT_EQ("p a:0 div :0 p c:1", depths(u"<p>a</p>\n<div>\n<p>c</p>\n</div>\n"));
	// 閉じないで次の段落が来る（<p> の中に <p> は入らない）
	EXPECT_EQ("p a:0 p b:0 p c:0", depths(u"<p>a\n<p>b\n<p>c\n"));
	// 閉じる順番がおかしい HTML でも、0 より小さくならない
	for (const Text html : { u"<div><p>a</div><p>b</p><p>c</p>", u"</p></p><p>a</p></div><h1>x</h1><p>b", u"<p><p></p></p><ul><li>a</ul><p>b</p><div>c</div>" }) {
		auto doc = New(html);
		for (const auto& item : doc->AnalyzeOutline(OutlineType::Html).items) {
			EXPECT_LE(0, item.depth) << sakura::u16::to_utf8(std::u16string_view(html));
		}
	}
	// 中にある段落は今までどおり
	EXPECT_EQ("html :0 body :1 p a:2 p b:2", depths(u"<html>\n<body>\n<p>a</p>\n<p>b</p>\n</body>\n</html>\n"));
}

// ---------------------------------------------------------------------------
// B20：設定のエクスポート（沙盒の App は、パネルで選んだファイルにだけ書ける。隣に「名前.tmp」は作れない）
// ---------------------------------------------------------------------------

TEST_F(MacRetest8Test, ExportWhenOnlyTheChosenFileIsWritable)
{
	const auto keyFile = File("box/old.key", "以前に書き出したもの");
	const auto listFile = File("box/old.ini", "以前に書き出したもの");
	const auto colorFile = File("box/old.col", "以前に書き出したもの");
	ASSERT_EQ(0, ::chmod((m_dir / "box").c_str(), 0555)) << "フォルダーには何も作れない";

	auto editor = CommandSettingsEditor::Create();
	Text message;
	EXPECT_TRUE(editor->ExportKeyBind(Text(keyFile.u16string()), message));
	EXPECT_TRUE(editor->ImportKeyBind(Text(keyFile.u16string()), message)) << "書いたものを読み戻せる";
	EXPECT_TRUE(ExportFileTree(Text(listFile.u16string()), {}).empty());
	EXPECT_TRUE(ImportFileTree(Text(listFile.u16string())).has_value());
	EXPECT_TRUE(ExportTypeSettingFile(TypeSettingFile::Colors, 0, {}, Text(colorFile.u16string())).succeeded);
	EXPECT_TRUE(ImportTypeSettingFile(TypeSettingFile::Colors, 0, {}, Text(colorFile.u16string())).succeeded);
	for (const auto& path : { keyFile, listFile, colorFile }) {
		EXPECT_EQ(std::string::npos, ReadBytes(path).find("以前に")) << path;
	}
}

TEST_F(MacRetest8Test, ProfileWriteLeavesNoTemporaryFile)
{
	CDataProfile profile;
	profile.SetWritingMode();
	int value = 5;
	profile.IOProfileData(u"Sec", u"nValue", value);
	const auto path = m_dir / "new.ini";
	EXPECT_TRUE(profile.WriteProfile(sakura::path_to_wstring(path).c_str(), u"head"));
	EXPECT_NE(std::string::npos, ReadBytes(path).find("nValue=5"));
	EXPECT_EQ(1, std::distance(fs::directory_iterator(m_dir), fs::directory_iterator())) << ".tmp を残さない";
	// 同じ名前のフォルダーがあって一時ファイルを作れないときも、そのファイルに直接書く
	fs::create_directory(m_dir / "new.ini.tmp");
	value = 6;
	profile.IOProfileData(u"Sec", u"nValue", value);
	EXPECT_TRUE(profile.WriteProfile(sakura::path_to_wstring(path).c_str(), u"head"));
	EXPECT_NE(std::string::npos, ReadBytes(path).find("nValue=6"));
	// 書けない場所は失敗
	fs::create_directory(m_dir / "locked");
	ASSERT_EQ(0, ::chmod((m_dir / "locked").c_str(), 0555));
	EXPECT_FALSE(profile.WriteProfile(sakura::path_to_wstring(m_dir / "locked" / "x.ini").c_str(), u"head"));
}

// 書いている途中でディスクの空きがなくなったら、失敗にして、前のファイルを残す
TEST_F(MacRetest8Test, ProfileWriteKeepsTheOldFileWhenTheDiskIsFull)
{
	const auto path = File("full.ini", "[Old]\nkey=1\n");
	CDataProfile profile;
	profile.SetWritingMode();
	for (int i = 0; i < 500; ++i) {
		int value = i;
		profile.IOProfileData(u"Sec", (u"nValue" + Num(i)).c_str(), value);
	}
	{
		const WriteLimit limit(2000);
		EXPECT_FALSE(profile.WriteProfile(sakura::path_to_wstring(path).c_str(), u"head"));
	}
	EXPECT_EQ("[Old]\nkey=1\n", ReadBytes(path));
	EXPECT_EQ(1, std::distance(fs::directory_iterator(m_dir), fs::directory_iterator()));
	EXPECT_TRUE(profile.WriteProfile(sakura::path_to_wstring(path).c_str(), u"head"));
	EXPECT_NE(std::string::npos, ReadBytes(path).find("nValue499=499"));
}

// ---------------------------------------------------------------------------
// A7：文字化けした行を正規表現で検索する（対になっていないサロゲートを 1 文字として扱う）
// ---------------------------------------------------------------------------

namespace {

//! 正規表現（大文字小文字を区別しない：既定）で全部探して「行:桁+長さ」を並べる
std::string FoundRegex(Document& doc, const Text& pattern)
{
	SearchOptions options;
	options.regularExpression = true;
	std::string result;
	for (const auto& r : doc.FindAll(pattern, options)) {
		result += std::to_string(r.from.line) + ":" + std::to_string(r.from.column) + "+" + std::to_string(r.to.column - r.from.column) + " ";
	}
	return result;
}

} // namespace

TEST_F(MacRetest8Test, RegexOnGarbledLines)
{
	auto doc = Document::Create();
	ASSERT_TRUE(doc);
	// 読めなかったバイト 0x8A（U+DC8A）と、下位バイトが同じ「ﾊ」（U+FF8A）・「儊」（U+518A）
	doc->Insert(P(0, 0), Text(u"\xDC8A\xFF8A" u"a\xDC8A\x518A" u"b\nneedle\xDC8A needle \xDC8A\xDC8B needle\n\xD83D needle \xD83D"));
	for (const Text& pattern : { Text(u"\xFF8A"), Text(u"\xFF8A+"), Text(u"[\xFF8A]"), Text(u"(\xFF8A)"), Text(u"\xFF8A|z") }) {
		EXPECT_EQ("0:1+1 ", FoundRegex(*doc, pattern));
	}
	EXPECT_EQ("", FoundRegex(*doc, Text(u"^\xFF8A")));
	EXPECT_EQ("0:4+1 ", FoundRegex(*doc, Text(u"\x518A")));
	EXPECT_EQ("0:4+2 ", FoundRegex(*doc, Text(u"\x518A" u"b$")));
	EXPECT_EQ("1:0+6 1:8+6 1:18+6 2:2+6 ", FoundRegex(*doc, Text(u"NEEDLE"))) << "文字化けの後ろにあるものも見つける";
	EXPECT_EQ("1:6+1 ", FoundRegex(*doc, Text(u"(?<=needle).(?= n)"))) << "文字化けは 1 文字";
	EXPECT_EQ("0:0+1 0:1+1 0:3+1 0:4+1 1:6+1 1:15+1 1:16+1 2:0+1 2:9+1 ", FoundRegex(*doc, Text(u"[^ -~\r\n]"))) << "行末の前半だけのサロゲートも 1 文字";
	// 正規表現そのものに半分の文字が入っている（文字化けした所を貼り付けた）
	EXPECT_EQ("0:0+1 0:3+1 1:6+1 1:15+1 ", FoundRegex(*doc, Text(u"\xDC8A")));
	EXPECT_EQ("2:0+1 2:9+1 ", FoundRegex(*doc, Text(u"\xD83D")));
	// 後ろへ探す
	SearchOptions options;
	options.regularExpression = true;
	auto found = doc->Find(Text(u"\xFF8A"), P(0, 6), SearchDirection::Backward, options);
	ASSERT_TRUE(found.has_value());
	EXPECT_EQ(1, found->from.column);
	found = doc->Find(Text(u"[a-z]"), P(0, 4), SearchDirection::Backward, options);
	ASSERT_TRUE(found.has_value());
	EXPECT_EQ(2, found->from.column) << "文字化けの前の文字";
}

//! 絵文字（対になったサロゲート）はこれまでどおり
TEST_F(MacRetest8Test, RegexOnPairedSurrogates)
{
	auto doc = Document::Create();
	ASSERT_TRUE(doc);
	doc->Insert(P(0, 0), Text(u"a\U0001F600\U0001F601b\U00020BB7" u"c"));
	EXPECT_EQ("0:1+2 ", FoundRegex(*doc, Text(u"\U0001F600")));
	EXPECT_EQ("0:1+2 0:3+2 ", FoundRegex(*doc, Text(u"[\U0001F600-\U0001F64F]")));
	EXPECT_EQ("0:0+1 0:1+2 0:3+2 0:5+1 0:6+2 0:8+1 ", FoundRegex(*doc, Text(u".")));
	EXPECT_EQ("0:6+3 ", FoundRegex(*doc, Text(u"\U00020BB7C$")));
}

/*!
	文字化けの下位バイトと同じバイトを持つ文字を総当たり（漢字・ハングル・半角カナの全部）。
	前は Mac 版で 1 万字以上が落ちるか、無い文字を「見つけた」
*/
TEST_F(MacRetest8Test, RegexEveryCharacterNextToGarbledByte)
{
	auto doc = Document::Create();
	ASSERT_TRUE(doc);
	doc->Insert(P(0, 0), Text(u"x"));
	SearchOptions options;
	options.regularExpression = true;
	int wrong = 0, count = 0;
	std::string first;
	const auto check = [&](char16_t c) {
		if ((c & 0xff) < 0x80) return;
		const char16_t garbled = static_cast<char16_t>(0xDC00 | (c & 0xff));
		for (const bool present : { false, true }) {
			const Text text = present ? Text{ garbled, u' ', c, garbled } : Text{ garbled, u' ', garbled };
			doc->Replace(Range{ P(0, 0), P(0, static_cast<int>(doc->GetLine(0).size())) }, text);
			const auto found = doc->Find(Text(1, c), P(0, 0), SearchDirection::Forward, options);
			const bool ok = present ? found.has_value() && found->from.column == 2 && found->to.column == 3 : !found.has_value();
			count++;
			if (!ok && ++wrong == 1) first = std::to_string(static_cast<int>(c));
		}
	};
	for (int c = 0x4E00; c <= 0x9FFF; c++) check(static_cast<char16_t>(c));
	for (int c = 0xAC00; c <= 0xD7A3; c += 3) check(static_cast<char16_t>(c));
	for (int c = 0xFF00; c <= 0xFFEF; c++) check(static_cast<char16_t>(c));
	EXPECT_EQ(0, wrong) << count << " 個のうち。最初は U+" << first;
}
