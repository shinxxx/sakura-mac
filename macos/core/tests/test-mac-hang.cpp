/*! @file
	@brief 1.0.2 の卡死测试（操作の途中で止まったまま・異常終了・中身がなくなる）で見つけた問題の回帰テスト（核心库）

	- 正規表現の検索・置換・色分け・アウトライン解析・Grep の時間の上限（(a+)+$ のような式）
	- フォルダーをファイルとして読む設定（ルールファイル・補完の単語ファイル・キーワード辞書・インポート）
	- CRLF の文書で改行（\n や \r だけ）を置き換える：終わらない置換、やり直しでの異常終了
	- 1 行がとても長いファイル、とても長い範囲の変換、とても長い 1 行の置換と、そのやり直し
	- 260 字以上のパスのアウトライン解析、260 字以上のバックアップフォルダー、長すぎるプロファイル名
	- 壊れた sakura.ini の値（文字コード・文字列の種類・履歴の位置）
	- ルールファイルの 1 行にキーワードが多すぎる、HTML の長いタグ名、異体字セレクタの付いた字のインデント
	- バックアップの書式の「*」「?」と、名前に「*」「?」のあるファイル
	- 保存の最後の数 KB が書けない（ディスクがいっぱい）
	- 何万ものファイルがあるフォルダーの Grep（同じ名前の確認と、一覧を作っている間の中断）は test-mac-grep.cpp

	2 回目（2027-01）：
	- 検索文字列を含む矩形の貼り付け、単語単位の矩形の範囲の置換、LS・PS・NEL で終わる行の置換が終わらない
	- とても長い 1 行の、普通の文字の置換と、選択範囲・貼り付けの置換
	- .editorconfig の TAB 幅 0、遅い正規表現キーワードがいくつもあるとき
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"
#include "sakura_core/SakuraCore.h"
#include "CSelectLang.h"
#include "env/CDocTypeManager.h"
#include "env/DLLSHAREDATA.h"
#include "io/CFileLoad.h"
#include "mem/CMemory.h"
#include "onig_time_limit.h"
#include "sakura_mac_strings.h"
#include "types/CType.h"

#include <algorithm>
#include <chrono>
#include <csignal>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <map>
#include <random>
#include <string>
#include <tuple>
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

Text Repeat(const Text& unit, int count)
{
	Text s;
	s.reserve(unit.size() * count);
	for (int i = 0; i < count; ++i) s += unit;
	return s;
}

//! 作ってからの秒数
class Seconds {
public:
	operator double() const { return std::chrono::duration<double>(std::chrono::steady_clock::now() - m_start).count(); }
private:
	const std::chrono::steady_clock::time_point m_start = std::chrono::steady_clock::now();
};

//! テストの間だけ、正規表現の持ち時間（ふつうは 3 秒）を短くする
class ShortRegexLimit {
public:
	explicit ShortRegexLimit(double seconds = 0.3) : m_saved(sakura_regex_limit_ns) { sakura_regex_limit_ns = static_cast<uint64_t>(seconds * 1e9); }
	~ShortRegexLimit() { sakura_regex_limit_ns = m_saved; }
private:
	const uint64_t m_saved;
};

constexpr FunctionCode kToUpper = 30801;

//! 一致しないと分かるまでに 2 の 40 乗ほどの手間がかかる式と行
const Text kSlowPattern = u"(a+)+$";
const Text kSlowLine = Repeat(u"a", 40) + u"!";

SearchOptions Regex() { return { .regularExpression = true, .matchCase = true }; }

class MacHangTest : public ::testing::Test {
protected:
	void SetUp() override
	{
		// ほかのテストが残した設定（強調キーワードのセット等）に左右されないように、設定ファイルのない所から始める
		std::error_code ec;
		fs::remove(fs::path(std::getenv("HOME")) / "Library" / "Application Support" / "sakura" / "sakura.ini", ec);
		ASSERT_TRUE(Startup());
		m_dir = fs::path(std::getenv("HOME")) / "hang-work";
		fs::remove_all(m_dir, ec);
		fs::create_directories(m_dir);
	}
	void TearDown() override
	{
		SetMessageBoxFunction(nullptr);
		Shutdown(false);
		std::error_code ec;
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
	//! この文書のタイプ別設定を変える（テストの終わりの Shutdown(false) で保存しないので、戻さなくてよい）
	static void SetType(Document& doc, const std::vector<std::pair<Text, Text>>& values)
	{
		const int type = doc.GetFileInfo().typeIndex;
		for (const auto& [key, value] : values) ASSERT_TRUE(SetCommonSetting(u"Types(" + Num(type) + u")", key, value));
		doc.ApplyTypeSettingChange(type);
	}

	fs::path m_dir;
};

} // namespace

// ---------------------------------------------------------------------------
// 正規表現の時間の上限
// ---------------------------------------------------------------------------

TEST_F(MacHangTest, SearchStopsAtTheTimeLimit)
{
	const ShortRegexLimit limit;
	auto doc = New(u"xyz\n" + kSlowLine + u"\nxyz\n");
	const SearchView top{ Position{ 0, 1 }, std::nullopt };
	const SearchView bottom{ Position{ 2, 1 }, std::nullopt };
	const Seconds elapsed;
	const auto next = doc->SearchNext(kSlowPattern, Regex(), top, true);
	EXPECT_EQ(SearchStatus::TimedOut, next.status);
	EXPECT_EQ(top.caret, next.view.caret) << "見つからないときと同じく、カーソルはそのまま";
	EXPECT_FALSE(next.view.selection);
	const auto prev = doc->SearchPrev(kSlowPattern, Regex(), bottom, true);
	EXPECT_EQ(SearchStatus::TimedOut, prev.status);
	EXPECT_EQ(bottom.caret, prev.view.caret);
	EXPECT_GT(10.0, elapsed);
	// 時間切れの後も、ふつうの検索はできる
	const auto normal = doc->SearchNext(u"x.z", Regex(), top, false);
	ASSERT_EQ(SearchStatus::Found, normal.status);
	EXPECT_EQ((Position{ 2, 0 }), normal.view.caret);
}

//! 行ごとには短くても、行の数だけ積み重なるとき
TEST_F(MacHangTest, SearchStopsWhenManyLinesAreSlow)
{
	const ShortRegexLimit limit;
	auto doc = New(Repeat(Repeat(u"a", 22) + u"!\n", 20000));
	const Seconds elapsed;
	EXPECT_EQ(SearchStatus::TimedOut, doc->SearchNext(kSlowPattern, Regex(), {}, false).status);
	EXPECT_GT(10.0, elapsed);
}

//! ふつうの速さの式は、大きな文書でも時間切れにならない
TEST_F(MacHangTest, NormalSearchOfALargeDocumentIsNotStopped)
{
	const ShortRegexLimit limit(0.01);
	auto doc = New(Repeat(u"The quick brown fox jumps over the lazy dog 0123456789\n", 40000));
	EXPECT_EQ(SearchStatus::NotFound, doc->SearchNext(u"[a-z]+@[a-z]+\\.com", Regex(), {}, false).status);
	EXPECT_FALSE(doc->Find(u"dog$x", {}, SearchDirection::Forward, Regex()));
	EXPECT_FALSE(doc->LastSearchTimedOut());
	// 改行のない長い 1 行でも
	auto line = New(Repeat(u"The quick brown fox jumps over the lazy dog 0123456789 ", 40000));
	EXPECT_EQ(SearchStatus::NotFound, line->SearchNext(u"[a-z]+@[a-z]+\\.com", Regex(), {}, false).status);
}

//! 語をたくさん並べた式は遅いが、止まらずに進む：上限より長くかかっても、途中でやめない
TEST_F(MacHangTest, SlowButSteadySearchIsNotStopped)
{
	const ShortRegexLimit limit(0.1);
	Text words;
	for (int i = 0; i < 300; ++i) words += static_cast<char16_t>(u'a' + i % 26) + (u"x" + Num(i) + u"Q|");
	words += u"end";
	const Text unit = u"The quick brown fox jumps over the lazy dog 0123456789";
	const SearchOptions ignoreCase{ .regularExpression = true };
	// 機械がとても忙しいと、このスレッドが 0.1 秒動かせてもらえずに時間切れになることがある（いつもは 3 秒なので起きない）：3 回まで試す
	const auto search = [&](Document& doc) {
		SearchStatus status = SearchStatus::TimedOut;
		for (int i = 0; i < 3 && status == SearchStatus::TimedOut; ++i) status = doc.SearchNext(words, ignoreCase, {}, false).status;
		return status;
	};
	int count = 1000;
	{
		auto doc = New(Repeat(unit, count));
		const Seconds elapsed;
		EXPECT_EQ(SearchStatus::NotFound, search(*doc));
		count = static_cast<int>(count * 0.5 / elapsed) + 1;	// この機械で 0.5 秒（上限の 5 倍）かかる長さ
	}
	for (const Text& separator : { Text(u"\n"), Text(u" ") }) {	// たくさんの行、長い 1 行
		auto doc = New(Repeat(unit + separator, count) + u"END");
		EXPECT_EQ(SearchStatus::Found, search(*doc));
		// 速く進んだ後で止まったら、すぐ分かる
		auto stuck = New(Repeat(unit + separator, count) + kSlowLine);
		const Seconds elapsed;
		EXPECT_EQ(SearchStatus::TimedOut, stuck->SearchNext(kSlowPattern, ignoreCase, {}, false).status);
		EXPECT_GT(10.0, elapsed);
	}
}

TEST_F(MacHangTest, FindFunctionsReportTheTimeLimit)
{
	const ShortRegexLimit limit;
	auto doc = New(kSlowLine + u"\nxyz\n");
	EXPECT_FALSE(doc->Find(kSlowPattern, {}, SearchDirection::Forward, Regex()));
	EXPECT_TRUE(doc->LastSearchTimedOut());
	EXPECT_TRUE(doc->Find(u"x", {}, SearchDirection::Forward, Regex()));
	EXPECT_FALSE(doc->LastSearchTimedOut());
	EXPECT_TRUE(doc->FindAll(kSlowPattern, Regex()).empty());
	EXPECT_TRUE(doc->LastSearchTimedOut());
	doc->MarkPattern(kSlowPattern, Regex());
	EXPECT_TRUE(doc->LastSearchTimedOut());
	EXPECT_TRUE(doc->MarkPattern(u"xyz", Regex()));
	EXPECT_FALSE(doc->LastSearchTimedOut());
	EXPECT_FALSE(doc->ISearchFind(kSlowPattern, {}, SearchDirection::Forward, Regex(), false));
	EXPECT_TRUE(doc->LastSearchTimedOut());
}

TEST_F(MacHangTest, ReplaceStopsAtTheTimeLimit)
{
	const ShortRegexLimit limit;
	const Text key = u"x|" + kSlowPattern;
	const Text text = u"x1\nx2\n" + kSlowLine + u"\nx3\n";
	ReplaceOptions options;
	options.search = Regex();
	{	// すべて置換：時間切れになる前に置換した分は残り、1 回で元に戻せる
		auto doc = New(text);
		const Seconds elapsed;
		const auto r = doc->ReplaceAll(key, u"Y", options, {});
		EXPECT_TRUE(r.timedOut);
		EXPECT_FALSE(r.canceled);
		EXPECT_EQ(2, r.count);
		EXPECT_EQ(u"Y1\nY2\n" + kSlowLine + u"\nx3\n", doc->GetText());
		EXPECT_GT(10.0, elapsed);
		doc->Undo();
		EXPECT_EQ(text, doc->GetText());
	}
	{	// レイアウトの位置での置換（選択範囲・貼り付け）
		auto doc = New(text);
		ReplaceOptions selected = options;
		selected.selectedArea = true;
		ReplaceLayoutView view;
		view.selected = true;
		view.selectTo = doc->LogicToLayout(doc->EndPosition());
		const auto r = doc->ReplaceAllLayout(key, u"Y", selected, view, ClipboardKind::Normal);
		EXPECT_TRUE(r.timedOut);
		EXPECT_EQ(2, r.count);
		EXPECT_EQ(u"Y1\nY2\n" + kSlowLine + u"\nx3\n", doc->GetText());
		doc->Undo();
		EXPECT_EQ(text, doc->GetText());
	}
	{	// 1 つ置換：置換した後の「次を検索」だけが時間切れ
		auto doc = New(text);
		const auto r = doc->ReplaceNext(key, u"Y", options, SearchView{ Position{ 1, 0 }, std::nullopt });
		EXPECT_EQ(SearchStatus::Found, r.status);
		EXPECT_EQ(1, r.count);
		EXPECT_EQ(SearchStatus::TimedOut, r.next);
		EXPECT_EQ(u"x1\nY2\n" + kSlowLine + u"\nx3\n", doc->GetText());
		// 初めの検索が時間切れ
		const auto none = doc->ReplaceNext(kSlowPattern, u"Y", options, {});
		EXPECT_EQ(SearchStatus::TimedOut, none.status);
		EXPECT_EQ(0, none.count);
		EXPECT_EQ(SearchStatus::TimedOut, doc->ReplaceNextLayout(kSlowPattern, u"Y", options, {}, ClipboardKind::Normal).status);
	}
}

//! 正規表現キーワードの色分け：遅い式だけ使うのをやめ、ほかの色は付く。設定を変えるとまた使う
TEST_F(MacHangTest, SlowRegexKeywordIsTurnedOff)
{
	const ShortRegexLimit limit;
	auto doc = New(kSlowLine + u"\nabc\n" + Repeat(kSlowLine + u"\n", 50));
	SetType(*doc, { { u"bUseRegexKeyword", u"1" }, { u"RxKey[000]", u"RK1,/" + kSlowPattern + u"/k" }, { u"RxKey[001]", u"RK2,/abc/k" },
					{ u"C[RK1]", u"1,0,0000ff,f0fbff,0" }, { u"C[RK2]", u"1,0,0000ff,f0fbff,0" } });
	const auto has = [&doc](int line, ColorIndex color) {
		for (const auto& run : doc->SyntaxColors(line)) if (run.color == static_cast<std::uint8_t>(color)) return true;
		return false;
	};
	EXPECT_FALSE(doc->HasSlowRegexKeyword());
	const Seconds elapsed;
	for (int line = 0; line < doc->LineCount(); ++line) EXPECT_FALSE(has(line, ColorIndex::Regex1));
	EXPECT_GT(10.0, elapsed) << "行の数だけ待たない";
	EXPECT_TRUE(doc->HasSlowRegexKeyword());
	EXPECT_TRUE(has(1, ColorIndex::Regex2));
	SetType(*doc, { { u"RxKey[000]", u"RK1,/a+/k" } });
	EXPECT_FALSE(doc->HasSlowRegexKeyword());
	EXPECT_TRUE(has(0, ColorIndex::Regex1));
}

//! 検索文字列の色
TEST_F(MacHangTest, SlowSearchMarksAreTurnedOff)
{
	const ShortRegexLimit limit;
	auto doc = New(Repeat(kSlowLine + u"\n", 50) + u"aaa\n");
	const Seconds elapsed;
	for (int line = 0; line < doc->LineCount(); ++line) EXPECT_TRUE(doc->SearchMarks(line, kSlowPattern, Regex()).empty());
	EXPECT_GT(10.0, elapsed);
	EXPECT_EQ(3u, doc->SearchMarks(50, u"a", Regex()).size()) << "検索文字列を変えれば、また色が付く";
}

/*!
	描くのに少し時間がかかるだけのキーワード・検索文字列は、何度描いても色が付いたまま：時間は 1 回描くごとに計る
	（初めは合計で計っていたので、語をたくさん並べたキーワードの色が、スクロールしているうちに消えた）
*/
TEST_F(MacHangTest, UsableRegexColorsAreKept)
{
	const Text pattern = u"(a+)+(?:)$";	// kSlowPattern と同じ遅さ（一度使うのをやめた式は App が終わるまで覚えているので、ほかのテストと違う式にする）
	auto doc = New({});	// 上限は本当のもの：1 回描く間に 1 秒まで
	SetType(*doc, { { u"bUseRegexKeyword", u"1" }, { u"RxKey[000]", u"RK1,/" + pattern + u"/k" }, { u"C[RK1]", u"1,0,0000ff,f0fbff,0" } });
	const auto draw = [&doc, &pattern](int line) {
		const bool keyword = !doc->SyntaxColors(line).empty();
		const bool mark = !doc->SearchMarks(line, pattern, Regex()).empty();
		return std::pair(keyword, mark);
	};
	// 色分けと検索文字列に 20〜40 ミリ秒ずつかかる行（a が 1 つ増えると 2 倍になる）
	for (int length = 12; length < 40; ++length) {
		doc = New(Repeat(u"a", length) + u"!\naaa");	// タイプ別設定は同じ
		doc->BeginColoring();
		const Seconds elapsed;
		draw(0);
		if (0.04 <= elapsed) break;
	}
	for (int i = 0; i < 60; ++i) {
		doc->BeginColoring();
		EXPECT_EQ(std::pair(false, false), draw(0));
	}
	EXPECT_EQ(std::pair(true, true), draw(1)) << "60 回描いても、色が付く";
	EXPECT_FALSE(doc->HasSlowRegexKeyword());
	// 1 回描く間に、そういう行がたくさんあるとき
	const Seconds elapsed;
	doc->BeginColoring();
	for (int i = 0; i < 20000 && (doc->HasSlowRegexKeyword() ? draw(1).second : true); ++i) draw(0);
	EXPECT_EQ(std::pair(false, false), draw(1));
	EXPECT_GT(10.0, elapsed);
	doc->BeginColoring();
	EXPECT_EQ(std::pair(false, false), draw(1)) << "使うのをやめたら、設定・検索文字列を変えるまでそのまま";
	EXPECT_TRUE(doc->HasSlowRegexKeyword());
}

/*!
	遅い正規表現キーワードがいくつもあるとき：その数だけ待たない。同じ種類の次の文書では、長くは待たない。ほかのキーワードの色は付く
*/
TEST_F(MacHangTest, SeveralSlowRegexKeywordsDoNotAddUp)
{
	constexpr int kSlow = 8;
	std::vector<std::pair<Text, Text>> values{ { u"bUseRegexKeyword", u"1" }, { u"C[RK1]", u"1,0,0000ff,f0fbff,0" }, { u"C[RK2]", u"1,0,0000ff,f0fbff,0" } };
	for (int i = 0; i <= kSlow; ++i) {	// 後ろに、速いキーワードを 1 つ
		values.emplace_back(u"RxKey[00" + Num(i) + u"]", i < kSlow ? u"RK1,/(a+)+[x-z]{" + Num(i + 1) + u"}$/k" : Text(u"RK2,/abc/k"));
	}
	const auto paint = [](Document& doc) {
		const Seconds elapsed;
		doc.BeginColoring();
		for (int line = 0; line < doc.LineCount(); ++line) {
			bool fast = false;
			for (const auto& run : doc.SyntaxColors(line)) fast |= run.color == static_cast<std::uint8_t>(ColorIndex::Regex2);
			EXPECT_EQ(line % 2 == 1, fast) << line;
		}
		return double(elapsed);
	};
	const Text text = Repeat(kSlowLine + u"\nabc\n", 20);
	auto doc = New(text);	// 上限は本当のもの：キーワード 1 つに 1 秒まで
	SetType(*doc, values);
	EXPECT_GT(4.0, paint(*doc)) << "前は 1 つに 1 秒ずつ、8 秒";
	EXPECT_TRUE(doc->HasSlowRegexKeyword());
	EXPECT_GT(1.0, paint(*doc));
	auto second = New(text);
	EXPECT_GT(2.0, paint(*second)) << "遅いと分かっている式には、1 つに 0.05 秒まで";
	EXPECT_TRUE(second->HasSlowRegexKeyword());
}

/*!
	1 つずつは上限までいかない遅さのキーワードがいくつもあるとき：1 回描く間の合計にも上限がある（前は 1 文字打つたびに、合計の時間だけ止まった）。
	ほかのキーワードの色は付いたまま
*/
TEST_F(MacHangTest, RegexKeywordsHaveATotalTimeLimit)
{
	constexpr int kSlow = 30;
	const auto pattern = [](int i) { return u"(a+)+[x-z]{1," + Num(i + 1) + u"}$"; };
	// 1 つのキーワードに 40〜80 ミリ秒かかる行（a が 1 つ増えると 2 倍になる）。合計は 1.2 秒以上
	Text line;
	for (int length = 12; length < 40; ++length) {
		line = Repeat(u"a", length) + u"!";
		auto doc = New(line);
		const Seconds elapsed;
		doc->SearchMarks(0, pattern(kSlow), Regex());
		if (0.04 <= elapsed) break;
	}
	std::vector<std::pair<Text, Text>> values{ { u"bUseRegexKeyword", u"1" }, { u"C[RK1]", u"1,0,0000ff,f0fbff,0" }, { u"C[RK2]", u"1,0,0000ff,f0fbff,0" } };
	for (int i = 0; i <= kSlow; ++i) {
		values.emplace_back((i < 10 ? u"RxKey[00" : u"RxKey[0") + Num(i) + u"]", i < kSlow ? u"RK1,/" + pattern(i) + u"/k" : Text(u"RK2,/abc/k"));
	}
	auto doc = New(line + u"\nabc\n");
	SetType(*doc, values);
	double first = 0, later = 100;	// 2 回目からは、いちばん速いもの（機械がときどき止まることもある）
	for (int i = 0; i < 5; ++i) {	// 1 文字打つたびに描き直す
		EXPECT_EQ(Result::Ok, doc->Insert(Position{ 1, 0 }, u"b"));
		const Seconds elapsed;
		doc->BeginColoring();
		doc->SyntaxColors(0);
		EXPECT_FALSE(doc->SyntaxColors(1).empty()) << "速いキーワードの色";
		if (i == 0) first = elapsed; else later = std::min(later, double(elapsed));
	}
	EXPECT_TRUE(doc->HasSlowRegexKeyword());
	EXPECT_GT(1.0, later) << "はじめは " << first << " 秒";
}

//! 遅いキーワードが 1 つだけのとき：合計の上限（0.5 秒）は使わない。そのキーワードの持ち時間（1 秒）までは、前と同じく色が付いたまま
TEST_F(MacHangTest, ASingleSlowRegexKeywordIsKept)
{
	double milliseconds = 30;
	Text line;
	for (int length = 12; length < 40; ++length) {	// 20〜40 ミリ秒かかる行
		line = Repeat(u"a", length) + u"!\n";
		auto doc = New(line);
		const Seconds elapsed;
		doc->SearchMarks(0, u"(a+)+[x-z]{1,100}$", Regex());
		milliseconds = elapsed * 1000;
		if (20 <= milliseconds) break;
	}
	bool checked = false;
	for (int i = 0; i < 30 && !checked; ++i) {
		const int lines = std::max(1, static_cast<int>(750 / milliseconds));
		auto doc = New(Repeat(line, lines) + u"aaax\n");
		// 一度使うのをやめた式は App が終わるまで覚えているので、毎回違う式にする
		SetType(*doc, { { u"bUseRegexKeyword", u"1" }, { u"RxKey[000]", u"RK1,/(a+)+[x-z]{1," + Num(101 + i) + u"}$/k" }, { u"C[RK1]", u"1,0,0000ff,f0fbff,0" } });
		doc->BeginColoring();
		const Seconds elapsed;
		for (int row = 0; row < lines; ++row) doc->SyntaxColors(row);
		const double seconds = elapsed;
		milliseconds = seconds * 1000 / lines;
		const bool isSlow = doc->HasSlowRegexKeyword();
		if (seconds < 0.6 || (isSlow && 0.95 < seconds)) continue;	// 機械の速さが変わった・途中で止まった：計り直す
		checked = true;
		EXPECT_FALSE(isSlow) << seconds << " 秒";
		EXPECT_FALSE(doc->SyntaxColors(lines).empty());
	}
	EXPECT_TRUE(checked);
}

//! とても長い行：ふつうの速さのキーワードは、全部の合計が上限より長くかかっても、使うのをやめない
TEST_F(MacHangTest, OrdinaryRegexKeywordsAreKeptOnALongLine)
{
	const ShortRegexLimit limit;
	constexpr int kKeywords = 10;
	std::vector<std::pair<Text, Text>> values{ { u"bUseRegexKeyword", u"1" }, { u"C[RK1]", u"1,0,0000ff,f0fbff,0" } };
	// 数字ごとに調べる式（決まった文字があると、Onigmo はそれだけを探すので、時間に数えるほどかからない）
	for (int i = 0; i < kKeywords; ++i) values.emplace_back(u"RxKey[00" + Num(i) + u"]", u"RK1,/[0-9]+[A-" + Text(1, char16_t(u'B' + i)) + u"]/k");
	auto doc = New(Repeat(u"abc 123, ", 200000) + u"\n1A 2B\n");
	SetType(*doc, values);
	doc->BeginColoring();
	const Seconds elapsed;
	doc->SyntaxColors(0);
	RecordProperty("milliseconds", static_cast<int>(elapsed * 1000));
	EXPECT_FALSE(doc->HasSlowRegexKeyword());
	EXPECT_EQ(2, std::ranges::count_if(doc->SyntaxColors(1), [](const auto& run) { return run.color == static_cast<std::uint8_t>(ColorIndex::Regex1); }));
}

TEST_F(MacHangTest, SlowRuleFileStopsTheOutline)
{
	const ShortRegexLimit limit;
	const auto rule = File("slow.rul", ";Mode=Regex\n^x /// one\n(a+)+$ /// two\n");
	auto doc = New(u"x1\n" + kSlowLine + u"\nx2\n");
	SetType(*doc, { { u"szOutlineRuleFilename", rule.u16string() } });
	const Seconds elapsed;
	const auto result = doc->AnalyzeOutline(OutlineType::RuleFile);
	EXPECT_GT(10.0, elapsed);
	EXPECT_TRUE(result.timedOut);
	ASSERT_EQ(1u, result.items.size()) << "それまでに見つけた分は出す";
	EXPECT_EQ(1, result.items[0].line);
	SetType(*doc, { { u"szOutlineRuleFilename", File("fast.rul", ";Mode=Regex\n^x /// one\n").u16string() } });
	const auto fast = doc->AnalyzeOutline(OutlineType::RuleFile);
	EXPECT_FALSE(fast.timedOut);
	EXPECT_EQ(2u, fast.items.size());
}

TEST_F(MacHangTest, GrepSkipsTheRestOfASlowFile)
{
	const ShortRegexLimit limit;
	const std::string slow = std::string(40, 'a') + "!\n";
	const std::string bytes = "x1\n" + slow + "x2\n";
	File("grep/a.txt", bytes);
	File("grep/b.txt", "x3\n");
	GrepOptions options;
	options.key = u"x|" + kSlowPattern;
	options.files = u"*.txt";
	options.folders = (m_dir / "grep").u16string();
	options.search = Regex();
	options.charSet = encoding::UTF8;
	{
		GrepSession session(options);
		const Seconds elapsed;
		const auto result = session.Run();
		const Text output = session.TakeOutput();
		EXPECT_GT(10.0, elapsed);
		EXPECT_EQ(2, result.hitCount) << "a.txt の 1 行目と b.txt";
		Text message(LS(STR_MAC_GREP_REGEX_TIMEOUT));
		message.resize(message.find(u"[%s]"));
		EXPECT_NE(Text::npos, output.find(message)) << "途中でやめたことを書く";
		EXPECT_NE(Text::npos, output.find(u"b.txt")) << "ほかのファイルは続ける";
	}
	{	// 置換：途中まで置き換えたファイルを作らない
		options.replace = true;
		options.replacement = u"Y";
		GrepSession session(options);
		const auto result = session.Run();
		const Text output = session.TakeOutput();
		EXPECT_EQ(1, result.hitCount) << "b.txt だけ";
		Text message(LS(STR_MAC_GREP_REPLACE_REGEX_TIMEOUT));
		message.resize(message.find(u"[%s]"));
		EXPECT_NE(Text::npos, output.find(message));
		EXPECT_EQ(bytes, ReadBytes(m_dir / "grep/a.txt"));
		EXPECT_EQ("Y3\n", ReadBytes(m_dir / "grep/b.txt"));
		int files = 0;
		for (const auto& entry : fs::directory_iterator(m_dir / "grep")) files += entry.is_regular_file() ? 1 : 0;
		EXPECT_EQ(2, files) << "一時ファイルを残さない";
	}
}

// ---------------------------------------------------------------------------
// フォルダーをファイルとして読む設定（空の設定も sakura.ini のフォルダーになる）
// ---------------------------------------------------------------------------

TEST_F(MacHangTest, FoldersGivenAsFilesAreNotRead)
{
	const Text folder = m_dir.u16string();
	auto doc = New(u"abc\nabcdef\nab\n");
	const Seconds elapsed;
	for (const Text& path : { Text(), folder }) {
		SetType(*doc, { { u"szOutlineRuleFilename", path } });
		EXPECT_TRUE(doc->AnalyzeOutline(OutlineType::RuleFile).items.empty());
	}
	SetType(*doc, { { u"szHokanFile", folder }, { u"bUseHokanByFile", u"0" }, { u"bUseHokanByKeyword", u"0" } });
	(void)doc->HokanCandidates(u"ab", Position{});
	SetType(*doc, { { u"bUseKeyWordHelp", u"1" }, { u"KDct[00]", u"1,dict," + folder } });
	(void)doc->LookupKeywordHelp(u"abc");
	(void)ImportTypeSettingFile(TypeSettingFile::KeywordHelp, 1, {}, folder);
	(void)ImportTypeSettingFile(TypeSettingFile::RegexKeywords, 1, {}, folder);
	(void)CheckTypeSettingFile(folder);
	auto tree = LoadFileTreeSetting(0, u"");
	(void)LoadFileTreeDefaultIni(tree, folder);
	Text message;
	(void)KeywordSetEditor::Create()->Import(0, folder, message);
	(void)CommandSettingsEditor::Create()->ImportKeyBind(folder, message);
	(void)CommandSettingsEditor::Create()->ImportMainMenu(folder, message);
	(void)CommandSettingsEditor::Create()->ImportCustomMenu(folder, message);
	EXPECT_GT(10.0, elapsed);
}

// ---------------------------------------------------------------------------
// CRLF の文書で改行（\n・\r・\r\n）を置き換える
// ---------------------------------------------------------------------------

namespace {

//! 行の途中に CR や LF が残っていないか
bool HasBrokenLine(const Document& doc)
{
	for (int line = 0; line < doc.LineCount(); ++line) {
		if (doc.GetLine(line, false).find_first_of(u"\r\n") != Text::npos) return true;
	}
	return false;
}

} // namespace

TEST_F(MacHangTest, ReplacingHalfOfCrLf)
{
	const Text text = u"aa\r\nbb\r\ncc\r\ndd";
	struct Key { const char16_t* key; bool regex; };
	const Key keys[] = { { u"\n", false }, { u"\r", false }, { u"\r\n", false }, { u"\\n", true }, { u"\\r", true }, { u"(?<=\\r)\\n", true } };
	enum class Way { All, Paste, Selected, LayoutPaste, Box, LinePaste, Next, NextLayout };
	std::map<std::tuple<Way, int, Text>, Text> plain;	// \n・\r・\r\n のどれでも同じ結果になる
	for (const auto& [key, regex] : keys) {
		for (const Way way : { Way::All, Way::Paste, Way::Selected, Way::LayoutPaste, Way::Box, Way::LinePaste, Way::Next, Way::NextLayout }) {
			for (int target = 0; target < 3; ++target) {
				for (const Text& replacement : { Text(), Text(u","), Text(u"\r\n") }) {
					SCOPED_TRACE(::testing::Message() << "key " << int(key[0]) << (key[0] && key[1] ? "+" : "") << (regex ? " regex" : " plain") << " way " << int(way)
						<< " target " << target << " replacement " << replacement.size());
					auto doc = New(text);
					ReplaceOptions options;
					options.search = { .regularExpression = regex, .matchCase = true };
					options.target = static_cast<ReplaceTarget>(target);
					options.paste = way == Way::Paste || way == Way::LayoutPaste || way == Way::LinePaste;
					options.selectedArea = way == Way::Selected || way == Way::Box;
					int calls = 0;
					options.progress = [&calls](int, int, int) { return ++calls <= 20; };
					ReplaceLayoutView view;
					if (options.selectedArea) {
						view.selected = true;
						view.box = way == Way::Box;
						view.selectTo = view.box ? LayoutPosition{ 2, 30 } : doc->LogicToLayout(doc->EndPosition());
					}
					const auto clip = way == Way::LinePaste ? ClipboardKind::Line : ClipboardKind::Normal;
					bool stopped = false;
					switch (way) {
					case Way::All:
					case Way::Paste:
						stopped = doc->ReplaceAll(key, replacement, options, {}).canceled;
						break;
					case Way::Next:
						EXPECT_EQ(1, doc->ReplaceNext(key, replacement, options, {}).count);
						break;
					case Way::NextLayout:
						EXPECT_EQ(1, doc->ReplaceNextLayout(key, replacement, options, view, clip).count);
						break;
					default:
						stopped = doc->ReplaceAllLayout(key, replacement, options, view, clip).canceled;
						break;
					}
					EXPECT_FALSE(stopped) << "同じ改行を何度も置き換えて終わらない";
					EXPECT_FALSE(regex ? false : HasBrokenLine(*doc)) << "行の途中に CR や LF が残る";
					const Text result = doc->GetText();
					if (!regex) {
						const auto [it, inserted] = plain.emplace(std::tuple(way, target, replacement), result);
						if (!inserted) EXPECT_EQ(it->second, result);
					}
					if (result == text) continue;
					for (int i = 0; i < 3; ++i) {
						doc->Undo();
						ASSERT_EQ(text, doc->GetText());
						doc->Redo();
						ASSERT_EQ(result, doc->GetText());
					}
				}
			}
		}
	}
	EXPECT_EQ(u"aabbccdd", (plain[{ Way::All, 0, u"" }]));
	EXPECT_EQ(u"aa,\r\nbb,\r\ncc,\r\ndd", (plain[{ Way::Selected, 1, u"," }]));
	EXPECT_EQ(u"aa\r\n,bb\r\n,cc\r\n,dd", (plain[{ Way::LayoutPaste, 2, u"," }]));
}

//! 文字と CRLF の片方を続けて探したときも、改行全体を置き換える（検索文字列に改行の文字がないときだけ、この確認を省く）
TEST_F(MacHangTest, ReplacingTextAndHalfOfCrLf)
{
	const Text text = u"aa\r\nbb\r\nAa\r\ndd";
	struct Case { const char16_t* key; Text expected[3]; };	// 選択文字・選択始点挿入・選択終点挿入
	const Case cases[] = {
		{ u"a\r", { u"axbb\r\nAxdd", u"axa\r\nbb\r\nAxa\r\ndd", u"aa\r\nxbb\r\nAa\r\nxdd" } },
		{ u"a\r\n", { u"axbb\r\nAxdd", u"axa\r\nbb\r\nAxa\r\ndd", u"aa\r\nxbb\r\nAa\r\nxdd" } },
		{ u"a", { u"xx\r\nbb\r\nxx\r\ndd", u"xaxa\r\nbb\r\nxAxa\r\ndd", u"axax\r\nbb\r\nAxax\r\ndd" } },
	};
	for (const auto& [key, expected] : cases) {
		for (int target = 0; target < 3; ++target) {
			for (int way = 0; way < 6; ++way) {	// 0・1 文書全体、2・3 レイアウト位置、4 選択範囲、5 矩形。奇数は貼り付け（矩形を除く）
				SCOPED_TRACE(::testing::Message() << "key " << Text(key).size() << " target " << target << " way " << way);
				auto doc = New(text);
				ReplaceOptions options;
				options.target = static_cast<ReplaceTarget>(target);
				options.paste = way == 1 || way == 3;
				options.selectedArea = 4 <= way;
				int calls = 0;
				options.progress = [&calls](int, int, int) { return ++calls <= 20; };
				ReplaceLayoutView view;
				view.selected = options.selectedArea;
				view.box = way == 5;
				view.selectTo = view.box ? LayoutPosition{ 3, 30 } : doc->LogicToLayout(doc->EndPosition());
				if (way < 2) EXPECT_FALSE(doc->ReplaceAll(key, u"x", options, {}).canceled);
				else EXPECT_FALSE(doc->ReplaceAllLayout(key, u"x", options, view, ClipboardKind::Normal).canceled);
				EXPECT_EQ(expected[target], doc->GetText());
				doc->Undo();
				EXPECT_EQ(text, doc->GetText());
			}
		}
	}
}

//! TAB の直後に異体字セレクタがある行：行末の位置が手前に戻って、置換したばかりの文字がまた見つかった
TEST_F(MacHangTest, ReplacingInLinesWithTabAndVariationSelector)
{
	struct Case { Text text, key, replacement, expected; bool regex; };
	const Case cases[] = {
		{ u"\t\xDB40\xDD01葛", u"葛", u"葛", u"\t\xDB40\xDD01葛", false },
		{ u"\t\xDB40\xDD01葛\xDB40\xDD00", u"葛", u",", u"\t\xDB40\xDD01,", false },
		{ u"\t\xDB40\xDD02,", u",", u",", u"\t\xDB40\xDD02,", false },
		{ u"\n\xDB40\xDD03" u"bxa\n", u"\\s+", u"\t", u"\t\xDB40\xDD03" u"bxa\t", true },
	};
	for (const auto& [text, key, replacement, expected, regex] : cases) {
		for (const bool layout : { false, true }) {
			auto doc = New(text);
			ReplaceOptions options;
			options.search = { .regularExpression = regex, .matchCase = true };
			int calls = 0;
			options.progress = [&calls](int, int, int) { return ++calls <= 20; };
			const bool canceled = layout ? doc->ReplaceAllLayout(key, replacement, options, {}, ClipboardKind::Normal).canceled : doc->ReplaceAll(key, replacement, options, {}).canceled;
			EXPECT_FALSE(canceled);
			EXPECT_EQ(expected, doc->GetText());
		}
		// レイアウト位置にして戻した位置が、手前に戻らない（異体字セレクタの前は、その後ろへ動く）
		auto doc = New(text);
		for (int line = 0; line < doc->LineCount(); ++line) {
			const int length = static_cast<int>(doc->GetLine(line, false).size());
			for (int column = 0; column <= length; ++column) {
				const auto moved = doc->DebugLayoutRoundTrip(line, column);
				EXPECT_EQ(line, moved.line);
				EXPECT_LE(column, moved.column);
			}
		}
	}
}

//! 「$」「^」等の長さ０の一致を、貼り付けで置換する：貼り付けた後ろがまた一致して終わらなかった
TEST_F(MacHangTest, PastingAtEmptyMatchesStops)
{
	const Text text = u"ab\n\ncd\r\nef";
	struct Case { const char16_t* key; Text pasted, expected; ClipboardKind clip; };
	const Case cases[] = {
		{ u"$", u"X", u"abX\nX\ncdX\r\nefX", ClipboardKind::Normal },
		{ u"^", u"X", u"Xab\nX\nXcd\r\nXef", ClipboardKind::Normal },
		{ u"^", u"X\n", u"X\nab\nX\n\nX\ncd\r\nX\nef", ClipboardKind::Normal },
		{ u"$", u"X\n", u"X\nab\nX\n\nX\ncd\r\nX\nef", ClipboardKind::Line },
	};
	for (const auto& [key, pasted, expected, clip] : cases) {
		for (int target = 0; target < 3; ++target) {
			SCOPED_TRACE(::testing::Message() << char(key[0]) << " length " << pasted.size() << " target " << target);
			ReplaceOptions options;
			options.search = Regex();
			options.target = static_cast<ReplaceTarget>(target);
			options.paste = true;
			int calls = 0;
			options.progress = [&calls](int, int, int) { return ++calls <= 20; };
			if (clip == ClipboardKind::Normal) {
				auto doc = New(text);
				const auto r = doc->ReplaceAll(key, pasted, options, {});
				EXPECT_FALSE(r.canceled);
				EXPECT_EQ(4, r.count);
				EXPECT_EQ(expected, doc->GetText());
			}
			calls = 0;
			auto doc = New(text);
			const auto r = doc->ReplaceAllLayout(key, pasted, options, {}, clip);
			EXPECT_FALSE(r.canceled);
			EXPECT_EQ(4, r.count);
			EXPECT_EQ(expected, doc->GetText());
			doc->Undo();
			EXPECT_EQ(text, doc->GetText());
		}
	}
}

/*!
	でたらめな文書（改行の混在、TAB・異体字セレクタ・片方だけのサロゲート）を、でたらめな条件（すべて置換の 2 つの作り・貼り付け・
	選択始点／終点・行削除・選択範囲・矩形・折り返し）で続けて置換し、全部取り消して、全部やり直す
*/
TEST_F(MacHangTest, RandomReplacementsCanBeUndoneAndRedone)
{
	const char16_t* const pieces[] = { u"a", u"b", u" ", u"\t", u",", u"葛", u"葛\xDB40\xDD00", u"\xDB40\xDD02", u"\t\xDB40\xDD01", u"\xDB40", u"\xDD00", u"😀", u"\u200B", u"e\u0301", u"\u0301", u"\xD83D", u"\u200D" };
	const char16_t* const eols[] = { u"\n", u"\r\n", u"\r" };
	struct Pattern { const char16_t* key; bool regex; };
	const Pattern patterns[] = { { u"\\r?\\n", true }, { u"\\n", true }, { u"[\\r\\n]+", true }, { u"\r\n", false }, { u"\n", false }, { u"\r", false }, { u"$", true }, { u"^", true }, { u"\\s+", true },
								 { u"a", false }, { u"(.)\\r?\\n", true }, { u"葛", false }, { u"\\n(?=a)", true }, { u"\\xDB40", true }, { u",", false }, { u".", true } };
	const char16_t* const replacements[] = { u"", u",", u"\t", u"\n", u"\r\n", u"葛", u"\xDB40\xDD03", u"x", u"a", u"b\n" };
	for (unsigned seed = 1; seed <= 1000; ++seed) {
		SCOPED_TRACE(seed);
		std::mt19937 random(seed * 7919 + 13);
		random.discard(10);
		const auto pick = [&random](unsigned n) { return random() % n; };
		Text text;
		const unsigned lines = 1 + pick(12), kinds = 2 + pick(static_cast<unsigned>(std::size(pieces)) - 2), mix = pick(3);
		for (unsigned i = 0; i < lines; ++i) {
			for (unsigned j = pick(6); j > 0; --j) text += pieces[pick(kinds)];
			if (i + 1 < lines || pick(2)) text += eols[mix < 2 ? mix : pick(3)];
		}
		auto doc = New(text);
		if (pick(2)) ASSERT_TRUE(doc->SetWrap(WrapMethod::SettingWidth, 10 + int(pick(20))));
		std::vector<Text> states{ doc->GetText() };
		for (int step = 0; step < 4; ++step) {
			const auto& [key, regex] = patterns[pick(static_cast<unsigned>(std::size(patterns)))];
			const Text replacement = replacements[pick(static_cast<unsigned>(std::size(replacements)))];
			ReplaceOptions options;
			options.search = { .regularExpression = regex, .matchCase = true };
			options.target = static_cast<ReplaceTarget>(pick(4));
			options.paste = pick(3) == 0;
			options.consecutiveAll = pick(2);
			int calls = 0;
			options.progress = [&calls](int, int, int) { return ++calls <= 2000; };
			SearchView view;
			ReplaceLayoutView layoutView;
			const unsigned selection = pick(4);		// 0・1 選択なし、2 普通の選択、3 矩形
			if (2 <= selection) {
				Range range;
				for (Position* p : { &range.from, &range.to }) {
					p->line = int(pick(unsigned(doc->LineCount()) + 1));
					if (p->line < doc->LineCount()) p->column = int(pick(unsigned(doc->GetLine(p->line, false).size()) + 1));
					else *p = doc->EndPosition();
				}
				if (range.to < range.from) std::swap(range.from, range.to);
				options.selectedArea = true;
				view = { range.from, range };
				layoutView.selected = true;
				layoutView.box = selection == 3;
				layoutView.selectFrom = doc->LogicToLayout(range.from);
				layoutView.selectTo = doc->LogicToLayout(range.to);
				if (layoutView.box && layoutView.selectTo.x < layoutView.selectFrom.x) std::swap(layoutView.selectFrom.x, layoutView.selectTo.x);
			}
			std::int32_t count = 0;
			if (pick(2) || selection == 3) {
				const auto r = doc->ReplaceAllLayout(key, replacement, options, layoutView, pick(2) ? ClipboardKind::Line : ClipboardKind::Normal);
				EXPECT_FALSE(r.canceled);
				count = r.count;
			} else {
				const auto r = doc->ReplaceAll(key, replacement, options, view);
				EXPECT_FALSE(r.canceled);
				count = r.count;
			}
			for (int line = 0; line < doc->LineCount(); ++line) {
				ASSERT_EQ(Text::npos, doc->GetLine(line, false).find_first_of(u"\r\n")) << "行の途中に CR や LF が残る";
			}
			if (const Text now = doc->GetText(); now != states.back()) states.push_back(now);
			else if (count) { states.clear(); break; }	// 同じ文字に置き換えた（取り消しの数が合わなくなるので、ここでやめる）
		}
		for (size_t i = states.size(); i > 1; --i) {
			doc->Undo();
			ASSERT_EQ(states[i - 2], doc->GetText());
		}
		for (size_t i = 1; i < states.size(); ++i) {
			doc->Redo();
			ASSERT_EQ(states[i], doc->GetText());
		}
	}
}

/*!
	検索文字列を含む矩形を、クリップボードから貼り付けて置換する：貼り付けた 1 行目や、下の行に入った 2 行目からがまた一致して、終わらなかった。
	貼り付けた 1 行目の右から探す。置換する数は、始めにあった一致の数まで
*/
TEST_F(MacHangTest, PastingABoxThatContainsTheKeyStops)
{
	struct Case { const char16_t* text; const char16_t* key; const char16_t* box; const char16_t* expected; int count; ReplaceTarget target = ReplaceTarget::Selection; bool regex = false; };
	const Case cases[] = {
		{ u"a,b\nc,d\n", u",", u"[,]", u"a[,]b\nc[,]d\n", 2 },
		{ u"a,b,c\n", u",", u",,", u"a,,b,,c\n", 2 },
		{ u"a,b\nc,d\n", u",", u"1\n2\n", u"a1b\nc21d\n  2\r\n", 2 },					// 検索文字列のない矩形は、前から終わっていた（結果は同じ）
		{ u"word\nabc\nword\n", u"word", u"word\nword\n", u"word\nwordabc\nwordword\n", 2 },	// 2 行目の word も一致するが、始めにあった 2 つまで
		{ u"a,b\n", u",", u"1\n2\n", u"a1,b\n 2\r\n", 1, ReplaceTarget::InsertBefore },
		{ u"a,b\n", u",", u",1\n2\n", u"a,1,b\n 2\r\n", 1, ReplaceTarget::InsertBefore },
		{ u"a,b\n", u",", u"1,\n2\n", u"a,1,b\n  2\r\n", 1, ReplaceTarget::InsertAfter },
		{ u"ab\ncd\n", u"$", u"1\n2\n", u"ab1\ncd21\n   2\r\n", 2, ReplaceTarget::Selection, true },
		{ u"ab\ncd\n", u"[a-z]", u"z", u"zz\nzz\n", 4, ReplaceTarget::Selection, true },
	};
	for (const Case& c : cases) {
		for (int selection = 0; selection < 3; ++selection) {	// ファイル全体・全部を選択・矩形で全部を選択
			auto doc = New(c.text);
			SCOPED_TRACE(::testing::Message() << "text " << ::testing::PrintToString(Text(c.text)) << " box " << ::testing::PrintToString(Text(c.box)) << " target " << int(c.target) << " selection " << selection);
			ReplaceOptions options;
			options.search = { .regularExpression = c.regex, .matchCase = true };
			options.paste = true;
			options.target = c.target;
			options.selectedArea = selection != 0;
			int calls = 0;
			options.progress = [&calls](int, int, int) { return ++calls <= 30; };
			ReplaceLayoutView view;
			if (selection) {
				view.selected = true;
				view.box = selection == 2;
				view.selectTo = doc->LogicToLayout(doc->EndPosition());
				if (view.box) view.selectTo = LayoutPosition{ view.selectTo.line - 1, 200 };
				view.caret = view.selectTo;
				view.caretLogic = doc->LayoutToLogic(view.caret);
			}
			const auto r = doc->ReplaceAllLayout(c.key, c.box, options, view, ClipboardKind::Box);
			EXPECT_FALSE(r.canceled) << "終わらない";
			EXPECT_EQ(Text(c.expected), doc->GetText());
			EXPECT_EQ(c.count, r.count);
			doc->Undo();
			EXPECT_EQ(Text(c.text), doc->GetText());
		}
	}
	// 始めに一致を数えている間も、中止できる（時間のかかる正規表現）
	auto doc = New(Repeat(u"a,b\n", 100));
	ReplaceOptions options;
	options.paste = true;
	int calls = 0;
	options.progress = [&calls](int count, int line, int lines) {
		EXPECT_EQ(std::tuple(0, calls, 100), std::tuple(count, line, lines));
		return ++calls < 50;
	};
	const auto r = doc->ReplaceAllLayout(u",", u"[,]", options, {}, ClipboardKind::Box);
	EXPECT_TRUE(r.canceled);
	EXPECT_EQ(50, calls);
	EXPECT_EQ(0, r.count);
	EXPECT_EQ(Repeat(u"a,b\n", 100), doc->GetText());
}

/*!
	矩形の範囲で、折り返しをまたぐ単語を単語単位で置換する：範囲の外の単語を飛ばして、次の行から探しても、単語の途中なのでその単語がまた見つかって、
	終わらなかった
*/
TEST_F(MacHangTest, ReplacingWholeWordsInABoxStops)
{
	const Text text = u"int count = count + 1;\nint total = total + count;\nreturn count;\n";
	const Text key = u"count";
	int replaced = 0;
	for (const int columns : { 10, 20 }) {
		auto source = New(text);
		source->SetWrap(WrapMethod::SettingWidth, columns);
		const int width = source->CharWidth(), rows = source->LayoutLineCount();
		for (int top = 0; top < rows; ++top) for (int bottom = top; bottom < rows; ++bottom) {
			for (int left = 0; left < columns; ++left) for (const int right : { left + 1, left + 5, columns, columns * 2 }) {
				auto doc = New(text);
				doc->SetWrap(WrapMethod::SettingWidth, columns);
				ReplaceOptions options;
				options.search.wholeWord = true;
				options.selectedArea = true;
				int calls = 0;
				options.progress = [&calls](int, int, int) { return ++calls <= 30; };
				ReplaceLayoutView view;
				view.selected = view.box = true;
				view.selectFrom = LayoutPosition{ top, left * width };
				view.selectTo = view.caret = LayoutPosition{ bottom, right * width };
				view.caretLogic = doc->LayoutToLogic(view.caret);
				const auto r = doc->ReplaceAllLayout(key, u"XY", options, view, ClipboardKind::Normal);
				const Text result = doc->GetText();
				SCOPED_TRACE(::testing::Message() << columns << " columns, box " << top << "," << left << "-" << bottom << "," << right);
				ASSERT_FALSE(r.canceled) << "終わらない";
				ASSERT_EQ(text.size() - 3 * r.count, result.size()) << "置換した数だけ短くなる";
				replaced += r.count;
				if (r.count) doc->Undo();
				ASSERT_EQ(text, doc->GetText());
			}
		}
	}
	EXPECT_LT(1000, replaced) << "範囲の中の単語は置換する";
}

/*!
	「改行コードNEL,PS,LSを有効にする」で、文字の間隔があるとき：改行の後ろのレイアウト位置が、ロジック位置に戻すと改行の前になり、
	選択範囲の置換が終わらなかった
*/
TEST_F(MacHangTest, ReplacingLineSeparatorsStops)
{
	ASSERT_TRUE(SetCommonSetting(u"Common", u"bEnableExtEol", u"1"));
	STypeConfig type{};
	ASSERT_TRUE(CDocTypeManager().GetTypeConfig(CTypeConfig(0), type));
	int replaced = 0;
	for (const int space : { 0, 1, 3 }) {
		type.m_nColumnSpace = space;
		ASSERT_TRUE(CDocTypeManager().SetTypeConfig(CTypeConfig(0), type));
		for (const Text eol : { u"\n", u"\r", u"\u0085", u"\u2028", u"\u2029" }) {
			const Text text = u"ab\ncd\n" + Repeat(eol, 4) + u"ef" + eol + u"gh";
			SCOPED_TRACE(::testing::Message() << "space " << space << " text " << ::testing::PrintToString(text));
			auto source = New(text);
			ASSERT_EQ(8, source->LineCount());
			for (int line = 0; line < source->LineCount(); ++line) {
				const int length = source->LineLength(line) + (line + 1 < source->LineCount() ? 1 : 0);	// 改行の後ろまで
				for (int column = 0; column <= length; ++column) {
					const auto moved = source->DebugLayoutRoundTrip(line, column);
					EXPECT_EQ(std::pair(line, column), std::pair(moved.line, moved.column));
				}
			}
			for (const Text key : { u"\\s+$", u"\\s", u"[\\s\\S]*" }) for (const ReplaceTarget target : { ReplaceTarget::Selection, ReplaceTarget::InsertBefore, ReplaceTarget::InsertAfter }) {
				auto doc = New(text);
				ReplaceOptions options;
				options.search = Regex();
				options.selectedArea = true;
				options.target = target;
				int calls = 0;
				options.progress = [&calls](int, int, int) { return ++calls <= 50; };
				ReplaceLayoutView view;
				view.selected = true;
				view.selectTo = view.caret = doc->LogicToLayout(Position{ 6, 0 });
				view.caretLogic = Position{ 6, 0 };
				const auto r = doc->ReplaceAllLayout(key, u"x", options, view, ClipboardKind::Normal);
				EXPECT_FALSE(r.canceled) << "終わらない：" << ::testing::PrintToString(key) << " target " << static_cast<int>(target);
				replaced += r.count;
				if (r.count) doc->Undo();
				EXPECT_EQ(text, doc->GetText());
			}
		}
	}
	EXPECT_LT(300, replaced);
}

// ---------------------------------------------------------------------------
// とても長いもの
// ---------------------------------------------------------------------------

//! とても長い 1 行の、普通の文字の置換：1 つずつ行の残りを動かしていたので、行の長さの 2 乗の時間がかかった（置換も、取り消し・やり直しも）
TEST_F(MacHangTest, ReplacingInALongLineIsFast)
{
	const Text many = Repeat(u"abc,", 400'000), few = Repeat(Repeat(u"abcd", 16) + u",", 20'000), manyReplaced = Repeat(u"abc、 ", 400'000), fewReplaced = Repeat(Repeat(u"abcd", 16) + u"、 ", 20'000);
	const Text lines = Repeat(u"x\n", 400'000);
	struct Case { const char* name; Text text, expected; int count; bool selected = false, paste = false; };
	const Case cases[] = {
		{ "1 行だけ", many, manyReplaced, 400'000 },
		{ "短い行もたくさん", lines + few + u"\ny", lines + fewReplaced + u"\ny", 20'000 },	// 置換の数が行の数よりずっと少ない：ふだんは 1 つずつレイアウトも直す
		{ "選択範囲", many + u"\ny", manyReplaced + u"\ny", 400'000, true },
		{ "貼り付け", many + u"\ny", manyReplaced + u"\ny", 400'000, false, true },
	};
	for (const Case& c : cases) {
		SCOPED_TRACE(c.name);
		auto doc = New(c.text);
		ReplaceOptions options;
		options.paste = c.paste;
		options.selectedArea = c.selected;
		const Seconds elapsed;
		int replaced = 0;
		if (c.selected || c.paste) {
			ReplaceLayoutView view;
			view.selected = c.selected;
			view.selectTo = view.caret = doc->LogicToLayout(doc->EndPosition());
			view.caretLogic = doc->EndPosition();
			replaced = doc->ReplaceAllLayout(u",", u"、 ", options, view, ClipboardKind::Normal).count;
		} else {
			replaced = doc->ReplaceAll(u",", u"、 ", options, {}).count;
		}
		EXPECT_EQ(c.count, replaced);
		EXPECT_TRUE(c.expected == doc->GetText());
		EXPECT_EQ(Result::Ok, doc->Undo());
		EXPECT_TRUE(c.text == doc->GetText());
		EXPECT_EQ(Result::Ok, doc->Redo());
		EXPECT_TRUE(c.expected == doc->GetText());
		EXPECT_GT(10.0, elapsed) << "前は 30 秒以上";
	}
}

//! 離れた一致は、間の文字まで取り消しバッファに入れないように、分けて置き換える。結果は同じ
TEST_F(MacHangTest, ReplacingFarApartInALongLine)
{
	const Text gap = Repeat(u"abcdefghij", 5000);
	const Text text = u"," + gap + u",," + gap + u"," + Repeat(u"abc,", 1000);
	Text expected = text;
	for (std::size_t i = 0; (i = expected.find(u',', i)) != Text::npos; i += 2) expected.replace(i, 1, u"<>");
	auto doc = New(text);
	EXPECT_EQ(1004, doc->ReplaceAll(u",", u"<>", {}, {}).count);
	EXPECT_TRUE(expected == doc->GetText());
	EXPECT_EQ(Result::Ok, doc->Undo());
	EXPECT_TRUE(text == doc->GetText());
	EXPECT_EQ(Result::Ok, doc->Redo());
	EXPECT_TRUE(expected == doc->GetText());
}

//! 1 行が長すぎるファイルは開かない。今の中身はそのまま
TEST_F(MacHangTest, FileWithATooLongLineIsNotOpened)
{
	CFileLoad::SetMaxLineBytesForTest(1000);
	const auto open = [&](Document& doc, const std::string& name, const std::string& bytes) {
		OpenOptions options;
		options.useHistory = false;
		return doc.Open(File(name, bytes).u16string(), options);
	};
	const std::string line(1000, 'a');
	auto doc = New(u"text");
	EXPECT_EQ(Result::LineTooLong, open(*doc, "one.txt", line + "b"));
	EXPECT_EQ(Result::LineTooLong, open(*doc, "last.txt", line + "\nshort\n" + line + "b\n"));
	EXPECT_EQ(Result::LineTooLong, open(*doc, "middle.txt", "short\n" + line + "bcd\r\nshort\n"));
	EXPECT_EQ(u"text", doc->GetText()) << "開けなくても今の中身は消えない";
	EXPECT_EQ(Result::Ok, open(*doc, "limit.txt", line + "\r\n" + line + "\nshort"));
	EXPECT_EQ(3, doc->LineCount());
	std::string utf16("\xFF\xFE", 2);
	for (int i = 0; i < 501; ++i) utf16 += std::string("a\0", 2);
	EXPECT_EQ(Result::LineTooLong, open(*doc, "utf16.txt", utf16));
	// 行の長さがいろいろのとき：1 つずつ数えた答えと同じ
	std::mt19937 random(1);
	for (int i = 0; i < 300; ++i) {
		std::string bytes;
		size_t longest = 0;
		for (int n = 1 + int(random() % 8); n > 0; --n) {
			const size_t length = random() % 4 ? random() % 700 : 900 + random() % 200;
			bytes += std::string(length, 'x') + (random() % 2 ? "\n" : "\r\n");
			longest = std::max(longest, length);
		}
		ASSERT_EQ(longest > 1000 ? Result::LineTooLong : Result::Ok, open(*doc, "random.txt", bytes)) << i << " " << longest;
	}
	CFileLoad::SetMaxLineBytesForTest(CFileLoad::MAX_LINE_BYTES);
	EXPECT_EQ(Result::Ok, open(*doc, "one.txt", line + "b"));
}

//! 文字列に入りきらない長さの変換：メッセージを出して、何も変えない（前は本文がなくなった）
TEST_F(MacHangTest, ConvertingTooMuchTextKeepsTheText)
{
	static int messages;
	static Text lastMessage;
	messages = 0;
	SetMessageBoxFunction([](const char16_t* text, const char16_t*, std::uint32_t) -> std::int32_t {
		++messages;
		lastMessage = text;
		return IDOK;
	});
	const Text text = Repeat(u"abc ", 5000);
	auto doc = New(text);
	const Range all{ {}, doc->EndPosition() };
	CMemory::SetMaxBufferSizeForTest(20000);
	doc->ConvertRange(all, kToUpper);
	EXPECT_EQ(text, doc->GetText());
	EXPECT_EQ(1, messages);
	EXPECT_EQ(Text(LS(STR_MAC_CONVERT_TOO_LONG)), lastMessage);
	CMemory::SetMaxBufferSizeForTest(0);
	doc->ConvertRange(all, kToUpper);
	EXPECT_EQ(Repeat(u"ABC ", 5000), doc->GetText());
	EXPECT_EQ(1, messages);
}

//! 長い 1 行の、長くなる正規表現の置換（文字数の 2 乗の時間がかかっていた）
TEST_F(MacHangTest, RegexReplaceOfALongLineIsFast)
{
	auto doc = New(Repeat(u"ab ", 300'000) + u"\nend");
	ReplaceOptions options;
	options.search = Regex();
	const Seconds elapsed;
	const auto r = doc->ReplaceAll(u"b", u"<$&$&$&>", options, {});
	EXPECT_EQ(300'000, r.count);
	EXPECT_EQ(Repeat(u"a<bbb> ", 300'000) + u"\nend", doc->GetText());
	EXPECT_GT(20.0, elapsed);
}

//! 画面の選択範囲（行の番号）の中だけ、すべて置換する
static int ReplaceLines(Document& doc, std::int32_t from, std::int32_t to, const Text& key, const Text& replacement)
{
	ReplaceOptions options;
	options.search = Regex();
	options.selectedArea = true;
	ReplaceLayoutView view;
	view.selected = true;
	view.selectFrom = doc.LogicToLayout(Position{ from, 0 });
	view.selectTo = view.caret = doc.LogicToLayout(Position{ to, 0 });
	view.caretLogic = Position{ to, 0 };
	return doc.ReplaceAllLayout(key, replacement, options, view, ClipboardKind::Normal).count;
}

//! 一部だけを選んだ置換は、選択範囲の後ろを読まない（進め方を決めるために後ろの一致を数えると、遅い式では、選んだ数十行の置換でも長く待たされる）
TEST_F(MacHangTest, ReplacingInASelectionDoesNotReadTheRest)
{
	const Text key = u"(a+)+[x-z]$|key";
	Text slowLine;
	for (int length = 8; length < 40; ++length) {	// 1 行に 3 ミリ秒以上かかる行
		slowLine = Repeat(u"a", length) + u"!\n";
		auto doc = New(slowLine);
		const Seconds elapsed;
		doc->SearchMarks(0, key, Regex());
		if (0.003 <= elapsed) break;
	}
	auto doc = New(Repeat(u"a key\n", 61) + Repeat(slowLine, 1000));
	const Seconds elapsed;
	EXPECT_EQ(60, ReplaceLines(*doc, 0, 60, key, u"<$&>"));
	EXPECT_GT(1.0, elapsed) << "後ろを全部読むと 3 秒以上";
	EXPECT_EQ(u"a <key>", doc->GetLine(59));
	EXPECT_EQ(u"a key", doc->GetLine(60));
}

//! 大きいファイルの一部の行だけを選んで、改行をなくして 1 行につなぐ置換と、取り消し・やり直し（行が長くなるほど 1 つに時間がかかるので、つなぐ長さの 2 乗だった）
TEST_F(MacHangTest, JoiningSelectedLinesOfALargeFileIsFast)
{
	const Text line = u"0123456789 The quick brown fox jumps over the lazy dog";
	const Text text = Repeat(line + u"\n", 200'000);
	auto doc = New(text);
	const Seconds elapsed;
	EXPECT_EQ(10'000, ReplaceLines(*doc, 100, 10'100, u"\\n", u","));
	const Text joined = doc->GetText();
	EXPECT_TRUE(Repeat(line + u"\n", 100) + Repeat(line + u",", 10'000) + Repeat(line + u"\n", 189'900) == joined);
	EXPECT_EQ(190'000, doc->LineCount());
	EXPECT_EQ(Result::Ok, doc->Undo());
	EXPECT_TRUE(text == doc->GetText());
	EXPECT_EQ(Result::Ok, doc->Redo());
	EXPECT_TRUE(joined == doc->GetText());
	EXPECT_GT(15.0, elapsed) << "前は 90 秒以上";
}

//! 大きいファイルの中の長い行を、たくさんの行に分ける置換の取り消し（短い行と長い残りをつなぐので、1 つごとに残り全部のレイアウトを直していた）
TEST_F(MacHangTest, UndoOfSplittingALongLineIsFast)
{
	const Text text = Repeat(u"short line\n", 60'000) + Repeat(Text(126, u'-') + u" abc ", 5'000) + u"\n";
	auto doc = New(text);
	ReplaceOptions options;
	options.search = Regex();
	options.consecutiveAll = true;	// 一致を 1 つずつ置き換える
	const Seconds elapsed;
	EXPECT_EQ(5'000, doc->ReplaceAll(u"abc", u"abc\\n", options, {}).count);
	const Text split = doc->GetText();
	EXPECT_EQ(65'001, doc->LineCount());
	EXPECT_EQ(Result::Ok, doc->Undo());
	EXPECT_TRUE(text == doc->GetText());
	EXPECT_EQ(Result::Ok, doc->Redo());
	EXPECT_TRUE(split == doc->GetText());
	EXPECT_GT(8.0, elapsed) << "前は 15 秒以上";
}

//! 改行をなくして 1 行につなぐ置換と、そのやり直し（同じく）
TEST_F(MacHangTest, RedoOfJoiningManyLinesIsFast)
{
	const Text text = Repeat(u"0123456789 The quick brown fox jumps over the lazy dog\n", 60'000);
	auto doc = New(text);
	ReplaceOptions options;
	options.search = Regex();
	const Seconds elapsed;
	EXPECT_EQ(60'000, doc->ReplaceAll(u"\\n", u"", options, {}).count);
	const Text joined = doc->GetText();
	EXPECT_EQ(1, doc->LineCount());
	doc->Undo();
	EXPECT_EQ(text, doc->GetText());
	doc->Redo();
	EXPECT_EQ(joined, doc->GetText());
	EXPECT_GT(20.0, elapsed);
}

//! 絵文字が続く長い行の色分け（同じく）。キーワードの色は変わらない
TEST_F(MacHangTest, ColorsOfALongEmojiLineAreFast)
{
	auto doc = Document::Create();
	OpenOptions options;
	options.useHistory = false;
	ASSERT_EQ(Result::Ok, doc->Open(File("a.cpp", "\xEF\xBB\xBF\n").u16string(), options));
	doc->Insert(Position{}, Repeat(u"😀", 100'000) + u" hanga x;\n" + u"hanga😀hanga 葛\xDB40\xDD00hanga hangb\n");
	const auto keywords = KeywordSetEditor::Create();
	ASSERT_TRUE(keywords->AddSet(u"hang"));
	const int set = keywords->SetCount() - 1;
	for (const char16_t* word : { u"hanga", u"hangb" }) ASSERT_EQ(0, keywords->AddKeyword(set, word));
	ASSERT_TRUE(SetCommonSettings(u"KeyWords", keywords->IniValues()));
	SetType(*doc, { { u"nKeywordSelect3", Num(set) } });
	const auto colored = [&doc](int line) {
		Text words;
		for (const auto& run : doc->SyntaxColors(line)) {
			if (run.color == static_cast<std::uint8_t>(ColorIndex::Keyword3)) words += doc->GetLine(line).substr(run.from, run.to - run.from) + u";";
		}
		return words;
	};
	const Seconds elapsed;
	EXPECT_EQ(u"hanga;", colored(0));
	EXPECT_GT(20.0, elapsed);
	EXPECT_NE(Text::npos, colored(1).find(u"hangb;"));
}

// ---------------------------------------------------------------------------
// とても長いパス
// ---------------------------------------------------------------------------

TEST_F(MacHangTest, OutlineOfAFileWithALongPath)
{
	fs::path dir = m_dir;
	while (dir.native().size() < 400) dir /= std::string(90, 'd');
	for (const char* name : { "a.cpp", "a.java", "a.txt", "a.html" }) {
		auto doc = Document::Create();
		ASSERT_EQ(Result::Ok, doc->Open(File(dir / name, "class A {\nint f()\n{\n}\n};\n.x\n<h1>t</h1>\n").u16string()));
		for (int type = 0; type <= 25; ++type) EXPECT_NO_THROW((void)doc->AnalyzeOutline(static_cast<OutlineType>(type))) << name << " " << type;
	}
}

TEST_F(MacHangTest, TooLongBackupFolderIsNotRead)
{
	const Text before = GetCommonSetting(u"Common", u"szBackUpFolder").value_or(u"");
	const Text longFolder = u"/" + Repeat(u"d", 300);
	EXPECT_NO_THROW((void)SetCommonSetting(u"Common", u"szBackUpFolder", longFolder));
	EXPECT_EQ(before, GetCommonSetting(u"Common", u"szBackUpFolder").value_or(u"?"));
	const Text limit = u"/" + Repeat(u"d", 250);
	EXPECT_NO_THROW((void)SetCommonSetting(u"Common", u"szBackUpFolder", limit));
	EXPECT_TRUE(GetCommonSetting(u"Common", u"szBackUpFolder").value_or(u"").starts_with(limit));
}

TEST_F(MacHangTest, TooLongProfileNames)
{
	const std::vector<Text> names{ u"(default)" };
	EXPECT_EQ(ProfileNameResult::Ok, CheckProfileName(u"work", names, -1));
	for (const Text& name : { Repeat(u"a", 259), Repeat(u"漢", 86) }) {
		EXPECT_TRUE(IsProfileNameTooLong(name));
		EXPECT_EQ(ProfileNameResult::TooLong, CheckProfileName(name, names, -1));
		EXPECT_EQ(ProfileNameResult::TooLong, RenameProfile(u"work", name, { u"(default)", u"work" }, 1));
		// 前に作って「デフォルト設定」にしてある：起動できるように、マネージャを表示する
		ProfileSettings settings;
		settings.profiles = { name };
		settings.defaultIndex = 1;
		ASSERT_TRUE(WriteProfileSettings(settings));
		EXPECT_EQ(std::nullopt, SelectStartupProfile(false, std::nullopt));
		EXPECT_EQ(std::nullopt, SelectStartupProfile(false, name));
	}
	// 使える長さのいちばん長い名前で起動・保存できる
	Text name = u"a";
	while (!IsProfileNameTooLong(name + u"a")) name += u"a";
	EXPECT_LT(50u, name.size());
	Shutdown(false);
	SetProfileName(name);
	EXPECT_EQ(name, ProfileName());
	EXPECT_TRUE(Startup());
	EXPECT_TRUE(SaveSettings());
	EXPECT_TRUE(fs::exists(fs::path(SettingsFilePath())));
	Shutdown(false);
	std::error_code ec;
	fs::remove_all(fs::path(SettingsFilePath()).parent_path(), ec);
	// 長すぎる名前は使わない（(default) のまま）
	SetProfileName(name + u"a");
	EXPECT_EQ(u"", ProfileName());
	fs::remove(fs::path(ProfileSettingsFilePath()), ec);
	EXPECT_TRUE(Startup());
}

// ---------------------------------------------------------------------------
// 壊れた sakura.ini・ルールファイルなど
// ---------------------------------------------------------------------------

TEST_F(MacHangTest, BrokenNumbersInTheSettingsFile)
{
	const auto path = File("mru.cpp", "int a;\n\"b\" 'c'\n");
	{
		auto doc = Document::Create();
		ASSERT_EQ(Result::Ok, doc->Open(path.u16string()));
		doc->AddToRecent(Position{ 1, 2 }, 0);
	}
	ASSERT_TRUE(SaveSettings());
	const fs::path ini(SettingsFilePath());
	const std::string saved = ReadBytes(ini);
	const auto replaceValue = [](std::string text, const std::string& key, const std::string& value) {
		for (size_t at = 0; (at = text.find("\n" + key + "=", at)) != std::string::npos; at += key.size()) {
			const size_t from = at + key.size() + 2;
			text.replace(from, text.find_first_of("\r\n", from) - from, value);
		}
		return text;
	};
	for (const auto& [key, value] : std::vector<std::pair<std::string, std::string>>{
			 { "eDefaultCodetype", "99999" }, { "eDefaultCodetype", "-5" }, { "eDefaultCodetype", "2147483647" },
			 { "nInts", "0,120,0,4,0,-1,2147483647,0,0,0,0,0" }, { "nInts", "0,120,0,4,0,-1,-5,0,0,0,0,0" }, { "nInts", "0,120,0,4,0,-1,5,0,0,0,0,0" },
			 { "MRU[00].nX", "-2147483648" }, { "MRU[00].nY", "-5" }, { "MRU[00].nY", "2147483647" }, { "MRU[00].nViewTopLine", "-7" } }) {
		SCOPED_TRACE(key + "=" + value);
		const std::string broken = replaceValue(saved, key, value);
		if (key.starts_with("MRU")) ASSERT_NE(saved, broken) << "項目の名前が違う";
		Shutdown(false);
		WriteBytes(ini, broken);
		ASSERT_TRUE(Startup());
		auto doc = Document::Create();
		ASSERT_EQ(Result::Ok, doc->Open(path.u16string()));	// 履歴の位置に戻る
		for (int line = 0; line < doc->LineCount(); ++line) (void)doc->SyntaxColors(line);
		if (const auto view = doc->GetRestoredView()) {
			EXPECT_LE(0, view->caret.line);
			EXPECT_LE(0, view->caret.column);
		}
		auto untitled = New(u"abc\nあ");	// 新しい文書の文字コードはタイプ別設定の既定
		SaveOptions options;
		options.encoding = untitled->GetFileInfo().encoding;
		EXPECT_EQ(Result::Ok, untitled->SaveAs((m_dir / "new.txt").u16string(), options));
	}
	Shutdown(false);
	WriteBytes(ini, saved);
	ASSERT_TRUE(Startup());
}

//! 1 行に上限（1024 個）より多いキーワード
TEST_F(MacHangTest, RuleFileWithTooManyKeywords)
{
	std::string rule;
	for (int i = 0; i < 1500; ++i) rule += "k" + std::to_string(i) + ",";	// 1 行は 10240 字まで
	auto doc = New(u"k0 first\nk1023 last\nk1500 none\n");
	SetType(*doc, { { u"szOutlineRuleFilename", File("many.rul", rule + " /// group\nk1500 /// group2\n").u16string() } });
	const auto result = doc->AnalyzeOutline(OutlineType::RuleFile);
	EXPECT_LE(2u, result.items.size());
}

//! 32 字の配列に入らないタグ名（サロゲートペア・異体字の途中で切れる）
TEST_F(MacHangTest, HtmlOutlineWithLongTagNames)
{
	Text text;
	for (int length = 26; length <= 36; ++length) {
		for (const char16_t* tail : { u"葛\xDB40\xDD00", u"😀", u"葛\xDB40\xDD00\xDB40\xDD01", u"x" }) text += u"<" + Repeat(u"h", length) + tail + u">text</" + Repeat(u"h", length) + tail + u">\n";
	}
	auto doc = New(text + u"<h1>title</h1>\n");
	const auto result = doc->AnalyzeOutline(OutlineType::Html);
	EXPECT_FALSE(result.items.empty());
}

//! 折り返しのインデントの対象文字に、異体字セレクタの付いた字（3 字）がある
TEST_F(MacHangTest, IndentOfWrappedLinesWithVariationSelectors)
{
	auto doc = New(u"葛\xDB40\xDD00葛\xDB40\xDD00\xDB40\xDD01" + Repeat(u"abc ", 60) + u"\n");
	SetType(*doc, { { u"nIndentLayout", u"2" }, { u"szIndentChars", u"葛\xDB40\xDD00x" }, { u"nTextWrapMethod", u"1" } });
	ASSERT_TRUE(doc->SetWrap(WrapMethod::SettingWidth, 20));
	EXPECT_LT(5, doc->LayoutLineCount());
	for (int line = 0; line < doc->LayoutLineCount(); ++line) (void)doc->GetLayoutLine(line);
}

// ---------------------------------------------------------------------------
// バックアップの書式の「*」（拡張子）「?」（_）は、書式の文字だけを置き換える
// ---------------------------------------------------------------------------

TEST_F(MacHangTest, BackupOfFilesWithWildcardsInTheirNames)
{
	const auto set = [](const std::vector<std::pair<Text, Text>>& values) { ASSERT_TRUE(SetCommonSettings(u"Common", values)); };
	const auto name = [&](const char16_t* file) { return Text(fs::path(FormatBackupPath((m_dir / file).u16string()).value_or(u"")).filename().u16string()); };
	set({ { u"bBackUpPathAdvanced", u"1" }, { u"bBackUpType2_Opt4", u"2" }, { u"bBackUpFolder", u"0" }, { u"szBackUpPathAdvanced", u"$0.*.bak" } });
	EXPECT_EQ(u"a.txt.bak", name(u"a.txt"));
	EXPECT_EQ(u"a.*.bak", name(u"a.*")) << "拡張子が「*」だけ：終わらなかった";
	EXPECT_EQ(u"a*b.txt.bak", name(u"a*b.txt"));
	EXPECT_EQ(u"a?.txt.bak", name(u"a?.txt"));
	set({ { u"szBackUpPathAdvanced", u"$0?.*" } });
	EXPECT_EQ(u"a_.txt", name(u"a.txt"));
	set({ { u"bBackUpPathAdvanced", u"0" } });
}

// ---------------------------------------------------------------------------
// 保存の最後の数 KB（小さいファイルなら全部）は、閉じるときに書かれる：それが書けなかったのに、保存できたことになっていた
// ---------------------------------------------------------------------------

TEST_F(MacHangTest, SavingFailsWhenTheLastBytesCannotBeWritten)
{
	// 書ける大きさを制限して、ディスクの空きがなくなったのと同じ状態にする（このプロセスだけ）
	const auto withLimit = [](rlim_t bytes, const std::function<Result()>& save) {
		const auto handler = std::signal(SIGXFSZ, SIG_IGN);
		struct rlimit old{};
		::getrlimit(RLIMIT_FSIZE, &old);
		struct rlimit limit = old;
		limit.rlim_cur = bytes;
		::setrlimit(RLIMIT_FSIZE, &limit);
		const Result result = save();
		::setrlimit(RLIMIT_FSIZE, &old);
		std::signal(SIGXFSZ, handler);
		return result;
	};
	const Text path = (m_dir / "full.txt").u16string();
	for (const int lines : { 1, 300, 20000 }) {	// 閉じるときに全部・残り・いくつかのスレッドで書く
		SCOPED_TRACE(lines);
		auto doc = New(Repeat(u"0123456789\n", lines));
		const rlim_t size = 11 * static_cast<rlim_t>(lines);
		EXPECT_EQ(Result::Failed, withLimit(size - 1, [&] { return doc->SaveAs(path); }));
		EXPECT_TRUE(doc->IsModified()) << "保存できていない";
		// 残りを別のスレッドで書く保存
		SaveOptions options;
		options.backgroundAfterMs = 0;
		options.background = [](const std::function<void()>& work, const std::function<int()>&) { work(); };
		EXPECT_EQ(Result::Failed, withLimit(size - 1, [&] { return doc->SaveAs(path, options); }));
		// 別のファイルに書く（マクロの PutFile）：全体・選択範囲
		EXPECT_EQ(Result::Failed, withLimit(size - 1, [&] { return doc->PutFile(path, encoding::UTF8); }));
		const Text all = doc->GetText();
		EXPECT_EQ(Result::Failed, withLimit(size - 1, [&] { return doc->PutFile(path, encoding::UTF8, all); }));
		// ちょうど入る
		EXPECT_EQ(Result::Ok, withLimit(size, [&] { return doc->SaveAs(path); }));
		EXPECT_EQ(size, ReadBytes(path).size());
		EXPECT_FALSE(doc->IsModified());
	}
}
