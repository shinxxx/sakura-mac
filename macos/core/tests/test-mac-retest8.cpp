/*! @file
	@brief 第 8 次全面重测で見つけた問題の回帰テスト（核心库）

	番号は報告の一覧（A1〜D34）と同じ。
	- A1  終了するとき、窓口が閉じ終わるまで共有データを片づけない
	- A2  BOM のない UTF-8 の単語ファイル・キーワード辞書・ルールファイル
	- A3  文字化けした行・とても長い行の F12（パスに変えられない文字で例外を出さない）
	- A6  矩形選択のソートで空行が最後に来るとき、中身のない行を作らない
	- A14 HTML のアウトライン解析の階層が 0 より小さくならない
	- B20 沙盒で、選んだファイルそのものにしか書けないときの設定のエクスポート
	- C9・C32 タイプ別フォント（文書ごとの排版のフォント）、固定ピッチでないフォント
	- C15 長いパス（260 字以上）のウィンドウ一覧の文字、長いパスの省略表示
	- C25 タイプ別設定を変えたら、正規表現キーワードもコンパイルし直す
	- C29・C37 開いているファイルの改名・移動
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

// 一時ファイルを作れない理由が許可のほか（ディスクの空きがない等）なら、元のファイルは開かない：開いただけで中身が消えて、書けずに終わる
// （コードレビュー）。空きのないディスクはここでは作れないので、自分を指すシンボリックリンク（ELOOP）で「許可のほかの理由」にする
TEST_F(MacRetest8Test, ProfileWriteDoesNotTouchTheOldFileWhenNoTemporaryFileCanBeMade)
{
	const auto path = File("kept.ini", "[Old]\nkey=1\n");
	fs::create_symlink(m_dir / "kept.ini.tmp", m_dir / "kept.ini.tmp");
	CDataProfile profile;
	profile.SetWritingMode();
	int value = 5;
	profile.IOProfileData(u"Sec", u"nValue", value);
	EXPECT_FALSE(profile.WriteProfile(sakura::path_to_wstring(path).c_str(), u"head"));
	EXPECT_EQ("[Old]\nkey=1\n", ReadBytes(path));
	fs::remove(m_dir / "kept.ini.tmp");
	// 名前が長くて「.tmp」を付けられないときは、今までどおり直接書く
	const auto longName = m_dir / (std::string(250, 'n') + ".ini");
	EXPECT_TRUE(profile.WriteProfile(sakura::path_to_wstring(longName).c_str(), u"head"));
	EXPECT_NE(std::string::npos, ReadBytes(longName).find("nValue=5"));
}

// ホイール右（0x10A）はキーコードの表の最後：割り当ては保存・エクスポートして読み戻しても残る（コードレビュー：表が 1 つ足りなかった）
TEST_F(MacRetest8Test, WheelRightAssignmentSurvives)
{
	constexpr std::int32_t WHEEL_RIGHT = 10;
	EXPECT_LT(0x100 + WHEEL_RIGHT, std::ssize(GetDllShareData().m_Common.m_sKeyBind.m_VKeyToKeyNameArr));
	auto editor = CommandSettingsEditor::Create();
	std::int32_t key = -1;
	for (std::int32_t i = 0; i < editor->KeyCount(); ++i) {
		if (editor->KeyName(i).find(u"ホイール右") != Text::npos) key = i;
	}
	ASSERT_LE(0, key);
	editor->SetKeyFunction(key, 1, F_SELECTLINE);
	ASSERT_TRUE(SetCommonSettings(u"KeyBind", editor->IniValues(u"KeyBind")));
	EXPECT_EQ(F_SELECTLINE, FunctionForMouse(WHEEL_RIGHT, 1));
	EXPECT_EQ(0, FunctionForMouse(WHEEL_RIGHT + 1, 1));
	Text message;
	const auto file = m_dir / "wheel.key";
	ASSERT_TRUE(CommandSettingsEditor::Create()->ExportKeyBind(file.u16string(), message));
	SaveSettings();
	Shutdown(false);
	ASSERT_TRUE(Startup());
	EXPECT_EQ(F_SELECTLINE, FunctionForMouse(WHEEL_RIGHT, 1)) << "次の起動";
	auto imported = CommandSettingsEditor::Create();
	imported->SetKeyFunction(key, 1, 0);
	ASSERT_TRUE(imported->ImportKeyBind(file.u16string(), message));
	EXPECT_EQ(F_SELECTLINE, imported->KeyFunction(key, 1)) << "インポート";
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

// ---------------------------------------------------------------------------
// C9・C32：タイプ別フォント。文書ごとに排版のフォントが違ってもよい
// ---------------------------------------------------------------------------

namespace {

//! テスト用の幅：「Prop…」は字ごとに違う幅（i は 1/4、W は 1）、ほかは半角が大きさの半分・ほかの字は 1.5 倍（固定ピッチなら 2 倍に直される）
std::int32_t MeasureByFace(const char16_t* face, std::int32_t size, const char16_t* text, std::size_t length)
{
	const bool prop = Text(face).starts_with(u"Prop");
	std::int32_t width = 0;
	for (std::size_t i = 0; i < length; i++) {
		if (prop) width += text[i] == u'i' ? size / 4 : text[i] == u'W' ? size : text[i] < 0x1100 ? size / 2 : size;
		else width += text[i] < 0x1100 ? size / 2 : size * 3 / 4;
	}
	return width;
}

class MacRetest8FontTest : public MacRetest8Test {
protected:
	void SetUp() override
	{
		MacRetest8Test::SetUp();
		SetTextMeasureFunction(MeasureByFace);
		SetLayoutFont(u"Mono", 12);
	}
	void TearDown() override
	{
		SetTextMeasureFunction(nullptr);
		SetLayoutFont(u"TestMono", 16);
		MacRetest8Test::TearDown();
	}
	static std::vector<std::int32_t> Widths(Document& doc, std::int32_t row = 0)
	{
		doc.UseLayoutFont();
		return doc.GetLayoutCharPositions(row);
	}
	using V = std::vector<std::int32_t>;
};

} // namespace

TEST_F(MacRetest8FontTest, EachDocumentKeepsItsOwnFont)
{
	auto plain = New(u"a漢b\r\n"), own = New(u"a漢b\r\n"), same = New(u"a漢b\r\n");
	EXPECT_EQ((V{ 0, 6, 18, 24 }), Widths(*plain));
	for (auto* doc : { own.get(), same.get() }) {
		EXPECT_TRUE(doc->SetOwnLayoutFont(u"Mono", 24));
		doc->Relayout();
		EXPECT_FALSE(doc->SetOwnLayoutFont(u"Mono", 24)) << "同じフォントなら変わらない";
	}
	for (int i = 0; i < 3; i++) {	// 代わる代わる使っても混ざらない
		EXPECT_EQ((V{ 0, 6, 18, 24 }), Widths(*plain));
		EXPECT_EQ((V{ 0, 12, 36, 48 }), Widths(*own));
		EXPECT_EQ((V{ 0, 12, 36, 48 }), Widths(*same));
	}
	EXPECT_EQ(12, own->CharWidth());
	EXPECT_EQ(6, plain->CharWidth());

	// 打った字も、その文書のフォントの幅で
	own->UseLayoutFont();
	EXPECT_EQ(Result::Ok, own->Insert(P(0, 0), u"表x"));
	plain->UseLayoutFont();
	EXPECT_EQ(Result::Ok, plain->Insert(P(0, 0), u"表x"));
	EXPECT_EQ((V{ 0, 12, 18, 24, 36, 42 }), Widths(*plain));
	EXPECT_EQ((V{ 0, 24, 36, 48, 72, 84 }), Widths(*own));

	// 印刷の排版（別の幅の表を使う）のあとも
	own->UseLayoutFont();
	PrintSetting setting = GetPrintSetting(0);
	EXPECT_TRUE(own->CreatePrintLayout(setting));
	EXPECT_EQ(Result::Ok, own->Insert(P(0, 0), u"字"));
	EXPECT_EQ(24, Widths(*own)[1]);

	// 共通のフォントを替えても、自分のフォントの文書は変わらない
	SetLayoutFont(u"Mono", 16);
	plain->UseLayoutFont();
	plain->Relayout();
	own->UseLayoutFont();
	own->Relayout();
	EXPECT_EQ((V{ 0, 16, 24, 32, 48, 56 }), Widths(*plain));
	EXPECT_EQ((V{ 0, 24, 48, 60, 72, 96, 108 }), Widths(*own));

	// 共通のフォントに戻す
	EXPECT_TRUE(same->SetOwnLayoutFont(u"", 0));
	EXPECT_FALSE(same->SetOwnLayoutFont(u"", 0));
	same->UseLayoutFont();
	same->Relayout();
	EXPECT_EQ((V{ 0, 8, 24, 32 }), Widths(*same));

	// 使っている最中の文書を閉じても、ほかの文書はそのまま
	own->UseLayoutFont();
	own.reset();
	EXPECT_EQ(Result::Ok, plain->Insert(P(0, 0), u"b"));
	EXPECT_EQ((V{ 0, 8, 24, 32, 40, 56, 64 }), Widths(*plain));
}

// 固定ピッチでないフォント：半角より広い字を 2 倍にしない（前は「W」などがどれも 2 桁になって、字の間が空いた）
TEST_F(MacRetest8FontTest, ProportionalFontKeepsItsWidths)
{
	auto doc = New(u"iWa漢\r\n");
	EXPECT_TRUE(doc->SetOwnLayoutFont(u"Prop", 16));
	doc->Relayout();
	EXPECT_EQ((V{ 0, 4, 20, 28, 44 }), Widths(*doc));
	SetLayoutFont(u"Prop", 20);
	auto other = New(u"iWa漢\r\n");
	EXPECT_EQ((V{ 0, 5, 25, 35, 55 }), Widths(*other));
	SetLayoutFont(u"Mono", 12);
	other->Relayout();
	EXPECT_EQ((V{ 0, 6, 12, 18, 30 }), Widths(*other)) << "固定ピッチなら、広い字は 2 桁";
}

TEST_F(MacRetest8FontTest, TypeFontIsReadFromTheTypeSettings)
{
	auto doc = New(u"abc\r\n");
	EXPECT_FALSE(doc->GetTypeFont().has_value()) << "初期値は使わない";
	{
		TypeValues values(*doc, { { u"bUseTypeFont", u"1" }, { u"nPointSize", u"145" }, { u"lf", u"-19,0,0,0,700,1,0,0,128,3,2,1,49" }, { u"lfFaceName", u"Menlo" } });
		const auto font = doc->GetTypeFont();
		ASSERT_TRUE(font.has_value());
		EXPECT_EQ(u"Menlo", font->faceName);
		EXPECT_EQ(145, font->pointSize);
		EXPECT_TRUE(font->bold);
		EXPECT_TRUE(font->italic);
	}
	EXPECT_FALSE(doc->GetTypeFont().has_value());
}

// ---------------------------------------------------------------------------
// C24：CSV モードのカンマ
// ---------------------------------------------------------------------------

TEST_F(MacRetest8Test, CommaIsASeparatorOnlyInCsvMode)
{
	auto doc = New(u"a,b\r\n");
	EXPECT_FALSE(doc->GetViewSettings().commaIsSeparator);
	const Text section = u"Types(" + Num(doc->GetFileInfo().typeIndex) + u")";
	const Text ints = GetCommonSetting(section, u"nInts").value_or(u"");
	ASSERT_FALSE(ints.empty());
	const auto withMode = [&ints](char16_t mode) {	// nInts の 12 番目が m_nTsvMode
		Text value = ints;
		std::size_t at = 0;
		for (int i = 0; i < 11; i++) at = value.find(u',', at) + 1;
		return value.replace(at, value.find(u',', at) - at, 1, mode);
	};
	{
		TypeValues values(*doc, { { u"nInts", withMode(u'1') } });
		EXPECT_FALSE(doc->GetViewSettings().commaIsSeparator) << "TSV";
	}
	{
		TypeValues values(*doc, { { u"nInts", withMode(u'2') } });
		EXPECT_TRUE(doc->GetViewSettings().commaIsSeparator) << "CSV";
	}
	EXPECT_FALSE(doc->GetViewSettings().commaIsSeparator);
}

// ---------------------------------------------------------------------------
// C15：長いパス
// ---------------------------------------------------------------------------

TEST_F(MacRetest8Test, WindowListLabelOfVeryLongPaths)
{
	Text folder = u"/Users/me";
	while (folder.size() < 300) folder += u"/長い名前のフォルダー";
	WindowListEntry entry;
	entry.path = folder + u"/目次.txt";
	EXPECT_EQ(u"1 目次.txt  [UTF-8]", WindowListLabel(entry, 0)) << "「(無題)」にしない";
	EXPECT_EQ(u"目次.txt  [UTF-8]", WindowListLabel(entry, -1));
	entry.modified = true;
	entry.encoding = encoding::SJIS;	// SJIS は文字コードを付けない（原版と同じ）
	EXPECT_EQ(u"目次.txt *", WindowListLabel(entry, -1));
	// 名前だけで長い（macOS のファイル名は 255 バイトまでなので実際にはないが、あふれない）。省略表示の幅（100）で切る
	entry = WindowListEntry{};
	entry.encoding = encoding::SJIS;
	entry.path = u"/" + Text(700, u'n') + u"/" + Text(700, u'x') + u".txt";
	EXPECT_EQ(Text(97, u'x') + u"...", WindowListLabel(entry, -1));
	ASSERT_TRUE(SetCommonSetting(u"Nickname", u"bShortPath", u"0"));
	EXPECT_EQ(Text(255, u'x') + u".txt", WindowListLabel(entry, -1));
	ASSERT_TRUE(SetCommonSetting(u"Nickname", u"bShortPath", u"1"));
}

TEST_F(MacRetest8Test, LongPathsAreShortenedInMenus)
{
	const auto label = [this](const Text& path) {
		WindowListEntry entry;
		entry.path = path;
		entry.encoding = encoding::SJIS;	// 文字コードの表示なし
		return WindowListLabel(entry, -1);
	};
	const auto width = [](const Text& text) {	// 半角 1・全角 2
		std::size_t n = 0;
		for (const char16_t c : text) n += c < 0x2E80 ? 1 : 2;
		return n;
	};
	const Text half = u"/Volumes/Work/projects/2026/december/reports/customer/tokyo/section-a/section-b/section-c/section-d/final-report.txt";
	const Text full = u"/Volumes/仕事/お客様の資料/二〇二六年十二月/報告書/東京支店/第一営業部/田中課長/最終版/印刷用/最終報告書.txt";
	const Text little = u"/Volumes/Work/a.txt";
	EXPECT_EQ(std::optional<Text>(u"1"), GetCommonSetting(u"Nickname", u"bShortPath")) << "初期値は原版と同じく ON";
	EXPECT_EQ(std::optional<Text>(u"100"), GetCommonSetting(u"Nickname", u"nShortPathMaxWidth"));
	EXPECT_EQ(little, label(little)) << "短いパスはそのまま";
	for (const Text& path : { half, full }) {
		const Text name = path.substr(path.find_last_of(u'/'));
		const Text shown = label(path);
		EXPECT_NE(path, shown);
		EXPECT_GE(100u, width(shown)) << fs::path(shown);
		EXPECT_TRUE(shown.starts_with(u"/.../")) << fs::path(shown) << "：原版の「C:\\...\\」と同じ";
		EXPECT_TRUE(shown.ends_with(name)) << fs::path(shown);
		EXPECT_LT(80u, width(shown)) << fs::path(shown) << "：入るだけ見せる";
	}
	ASSERT_TRUE(SetCommonSetting(u"Nickname", u"nShortPathMaxWidth", u"40"));
	EXPECT_GE(40u, width(label(half))) << fs::path(label(half));
	EXPECT_TRUE(label(half).ends_with(u"final-report.txt")) << fs::path(label(half));
	ASSERT_TRUE(SetCommonSetting(u"Nickname", u"bShortPath", u"0"));
	EXPECT_EQ(half, label(half)) << "OFF なら省略しない";
	EXPECT_EQ(full, label(full));
	ASSERT_TRUE(SetCommonSetting(u"Nickname", u"bShortPath", u"1"));
	ASSERT_TRUE(SetCommonSetting(u"Nickname", u"nShortPathMaxWidth", u"100"));
	// どの長さでも、あふれない・ファイル名は残る
	for (int depth = 1; depth < 60; depth++) {
		Text path;
		for (int i = 0; i < depth; i++) path += depth % 2 ? u"/folder" : u"/フォルダー";
		path += u"/名前.txt";
		if (path.size() >= 260) break;
		EXPECT_TRUE(label(path).ends_with(u"/名前.txt")) << depth;
		EXPECT_GE(100u, width(label(path))) << depth;
	}
}

// ---------------------------------------------------------------------------
// C25：タイプ別設定を読み込むと、正規表現キーワードもコンパイルし直す
// ---------------------------------------------------------------------------

TEST_F(MacRetest8Test, RegexKeywordsAreRecompiledAfterChangingTheType)
{
	auto doc = New(u"abc xyz\r\n");
	const auto colored = [&doc] {
		Text found;
		for (const auto& run : doc->SyntaxColors(0)) {
			if (run.color == static_cast<std::uint8_t>(ColorIndex::Regex1)) found += doc->GetLine(0).substr(run.from, run.to - run.from) + u";";
		}
		return found;
	};
	TypeValues first(*doc, { { u"bUseRegexKeyword", u"1" }, { u"RxKey[000]", u"RK1,/abc/k" }, { u"C[RK1]", u"1,0,0000ff,f0fbff,0" } });
	EXPECT_EQ(u"abc;", colored());
	{
		TypeValues second(*doc, { { u"RxKey[000]", u"RK1,/x.z/k" } });
		EXPECT_EQ(u"xyz;", colored()) << "前の正規表現のままにしない";
	}
	EXPECT_EQ(u"abc;", colored());
	// 続けて変えても（同じミリ秒のうちでも）毎回コンパイルし直す
	const Text section = u"Types(" + Num(doc->GetFileInfo().typeIndex) + u")";
	int wrong = 0;
	for (int i = 0; i < 100; ++i) {
		const bool second = i % 2 == 0;
		ASSERT_TRUE(SetCommonSetting(section, u"RxKey[000]", second ? u"RK1,/x.z/k" : u"RK1,/abc/k"));
		doc->ApplyTypeSettingChange(doc->GetFileInfo().typeIndex);
		if (colored() != (second ? u"xyz;" : u"abc;")) ++wrong;
	}
	EXPECT_EQ(0, wrong);
}

// ---------------------------------------------------------------------------
// C29・C37：開いているファイルの改名・移動
// ---------------------------------------------------------------------------

TEST_F(MacRetest8Test, MovedFileKeepsItsHistoryEntry)
{
	for (const auto& r : RecentFiles()) RemoveRecentFile(r.path);
	const auto before = File("before.txt", "1\n2\n3\n4\n"), other = File("other.txt", "x\n");
	auto doc = Document::Create();
	ASSERT_EQ(Result::Ok, doc->Open(before.u16string()));
	doc->AddToRecent(P(1, 0), 0);
	auto second = Document::Create();
	ASSERT_EQ(Result::Ok, second->Open(other.u16string()));
	second->AddToRecent(P(0, 0), 0);
	const auto paths = [] {
		std::vector<Text> result;
		for (const auto& r : RecentFiles()) result.push_back(r.path);
		return result;
	};
	ASSERT_EQ((std::vector<Text>{ other.u16string(), before.u16string() }), paths());
	{
		HistoryList list(HistoryKind::File);
		ASSERT_TRUE(list.SetFavorite(1, true));
	}
	const auto after = m_dir / "sub" / "after.txt";
	fs::create_directories(after.parent_path());
	fs::rename(before, after);
	doc->FileMoved(after.u16string(), P(2, 1), 1, true);
	EXPECT_EQ(after.u16string(), doc->GetFileInfo().path);
	EXPECT_FALSE(FindRecentFile(before.u16string())) << "古い名前は消える";
	const auto moved = FindRecentFile(after.u16string());
	ASSERT_TRUE(moved);
	EXPECT_EQ(P(2, 1), moved->caret);
	const auto recent = RecentFiles();
	ASSERT_EQ(2u, recent.size());
	EXPECT_EQ(after.u16string(), recent[0].path);
	EXPECT_TRUE(recent[0].favorite) << "お気に入りも引き継ぐ";
	EXPECT_FALSE(recent[1].favorite);

	// 履歴を変えない（ごみ箱に入れたときなど）
	doc->FileMoved((m_dir / "trash.txt").u16string(), P(0, 0), 0, false);
	EXPECT_EQ((m_dir / "trash.txt").u16string(), doc->GetFileInfo().path);
	EXPECT_TRUE(FindRecentFile(after.u16string()));
	EXPECT_FALSE(FindRecentFile((m_dir / "trash.txt").u16string()));
	{
		HistoryList list(HistoryKind::File);
		for (std::int32_t i = 0; i < list.ItemCount(); i++) list.SetFavorite(i, false);
	}
	for (const auto& r : RecentFiles()) RemoveRecentFile(r.path);
}

// 履歴に載せていない文書（宏などで開いた）は、動かしても載せない。無題の文書は変わらない
TEST_F(MacRetest8Test, MovedFileThatIsNotInTheHistory)
{
	const auto path = File("quiet.txt", "x\n");
	OpenOptions options;
	options.useHistory = false;
	auto doc = Document::Create();
	ASSERT_EQ(Result::Ok, doc->Open(path.u16string(), options));
	doc->FileMoved((m_dir / "quiet2.txt").u16string(), P(0, 0), 0, true);
	EXPECT_FALSE(FindRecentFile((m_dir / "quiet2.txt").u16string()));
	auto untitled = Document::Create();
	untitled->FileMoved((m_dir / "quiet3.txt").u16string(), P(0, 0), 0, true);
	EXPECT_TRUE(untitled->GetFileInfo().path.empty());
}

// 改名しただけではタイプは変わらず、次に保存したとき新しい名前のタイプになる
TEST_F(MacRetest8Test, TypeIsDecidedAgainWhenAMovedFileIsSaved)
{
	const auto path = File("source.txt", "int x;\n");
	auto doc = Document::Create();
	ASSERT_EQ(Result::Ok, doc->Open(path.u16string()));
	const auto text = doc->GetFileInfo().typeIndex;
	const auto renamed = m_dir / "source.cpp";
	fs::rename(path, renamed);
	doc->FileMoved(renamed.u16string(), P(0, 0), 0, false);
	EXPECT_EQ(text, doc->GetFileInfo().typeIndex);
	ASSERT_EQ(Result::Ok, doc->Save());
	auto cpp = Document::Create();
	ASSERT_EQ(Result::Ok, cpp->Open(renamed.u16string()));
	EXPECT_NE(text, cpp->GetFileInfo().typeIndex);
	EXPECT_EQ(cpp->GetFileInfo().typeIndex, doc->GetFileInfo().typeIndex);
}

// ---------------------------------------------------------------------------
// A4：印刷プレビューを開いたまま文書が変わる
// ---------------------------------------------------------------------------

// 印刷用の排版は文書の行を指しているので、文書が変わったら使わない（なくなった行を読まない）。作り直せばまた使える
TEST_F(MacRetest8Test, PrintLayoutIsNotUsedAfterTheDocumentChanged)
{
	Text text;
	for (int i = 0; i < 300; ++i) text += u"line\n";
	auto doc = New(text);
	auto layout = doc->CreatePrintLayout(GetPrintSetting(0));
	ASSERT_TRUE(layout);
	const ExpandParameterView view;
	const int pages = layout->PageCount();
	ASSERT_LT(2, pages);
	EXPECT_FALSE(layout->IsStale());
	EXPECT_FALSE(layout->GetPage(pages - 1, view).runs.empty());

	ASSERT_EQ(Result::Ok, doc->Delete(Range{ P(0, 0), P(299, 0) }));
	EXPECT_TRUE(layout->IsStale());
	for (int i = 0; i < pages; ++i) EXPECT_TRUE(layout->GetPage(i, view).runs.empty()) << i;
	layout = doc->CreatePrintLayout(GetPrintSetting(0));
	ASSERT_TRUE(layout);
	EXPECT_FALSE(layout->IsStale());
	EXPECT_EQ(1, layout->PageCount());
	EXPECT_FALSE(layout->GetPage(0, view).runs.empty());

	// 元に戻す・読み直す・消すだけでも同じ
	ASSERT_EQ(Result::Ok, doc->Undo());
	EXPECT_TRUE(layout->IsStale());
	EXPECT_TRUE(layout->GetPage(0, view).runs.empty());
	layout = doc->CreatePrintLayout(GetPrintSetting(0));
	EXPECT_EQ(pages, layout->PageCount());
	const auto path = File("reload.txt", "1\n2\n");
	ASSERT_EQ(Result::Ok, doc->Open(path.u16string()));
	EXPECT_TRUE(layout->IsStale());
	EXPECT_TRUE(layout->GetPage(pages - 1, view).runs.empty());
}
