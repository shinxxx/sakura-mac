/*! @file
	@brief 1.0.2：「調べなくてよいものを先に見分けて飛ばす」ようにした処理の検証

	- 単語単位の検索（CSearchAgent）：検索語の文字の並びがない行・別の単語の途中にあるだけの行は、単語に切り分けない
	- 補完の候補（Document::HokanCandidates）：キーの文字の並びがない行は、単語に切り分けない
	- 補完の単語ファイル（CDicMgr::HokanSearch）：読んだ行を覚えておき、ファイルが変わったときだけ読み直す
	- 大きすぎるコピー（Document::CopyTextReaches）：文字を取り出す前に、多すぎるかどうかを調べる

	前の 2 つは、全部の行を単語に切り分けて比べるやり方（原版と同じ。速くする前のやり方）をここに置いて、
	乱数で作った文書と検索語で、いつも同じ結果になることを確かめる。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"

#include "agent/CSearchAgent.h"
#include "charset/charcode.h"
#include "charset/codechecker.h"
#include "env/CDicMgr.h"
#include "mem/CNativeW.h"
#include "parse/CWordParse.h"
#include "util/container.h"
#include "util/file.h"
#include "util/string_ex.h"

#include "sakura_core/SakuraCore.h"

#include <algorithm>
#include <chrono>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <optional>
#include <random>
#include <string>
#include <vector>

using namespace sakura::core;

namespace {

namespace fs = std::filesystem;

//! 行。改行は別にする
struct Line {
	Text body;
	Text eol;
	Text Whole() const { return body + eol; }
};

class MacWordsTest : public ::testing::Test {
protected:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		m_doc = Document::Create();
		ASSERT_NE(nullptr, m_doc);
		m_dir = fs::path(std::getenv("HOME")) / "words-work";
		fs::remove_all(m_dir);
		fs::create_directories(m_dir);
	}
	void TearDown() override
	{
		m_doc.reset();
		Shutdown(false);
		std::error_code ec;
		fs::remove_all(m_dir, ec);
	}
	int Pick(int n) { return static_cast<int>(m_rng() % static_cast<unsigned>(n)); }
	template <std::size_t N> const Text& Pick(const Text (&items)[N]) { return items[Pick(static_cast<int>(N))]; }

	//! 単語の境目がいろいろな所にできる文書を作って、m_doc に入れる
	void MakeDocument()
	{
		static const Text kPieces[] = {
			u"needle", u"Needle", u"NEEDLE", u"int", u"print", u"_x", u"value_12", u"12", u" ", u" ", u" ", u"\t", u"  ", u"(", u")", u"+=",
			u"#", u"$", u"@", u"\\", u"é", u"Ç", u"ß", u"İ", u"\u212A", u"日本語", u"単語", u"ひらがな", u"送り", u"カタカナ", u"ー", u"゛", u"゜",
			u"ＡＢｃ", u"ａｂＣ", u"、", u"。", u"\u3000", u"ｱｲｳ", u"ﾞ", u"\U0001F600", u"\U00020BB7", u"葛\U000E0100", u"a\U000E0100", u"\U000E0100",
			u"\xD83D", u"\xDE00", u"Ωω", u"Жж", u"─│", u"\u0001", u"\u200b", u"\u0301", u".", u",", u"-",
		};
		m_lines.clear();
		Text all;
		for (int n = 3 + Pick(25); 0 < n; n--) {
			Line line;
			for (int i = Pick(20) ? Pick(14) : Pick(500); 0 < i; i--) line.body += Pick(kPieces);	// ときどき長い行も
			line.eol = Pick(4) ? u"\n" : u"\r\n";
			if (n == 1 && Pick(2)) line.eol.clear();	// 最後の行に改行がない文書も
			if (line.Whole().empty()) line.eol = u"\n";
			all += line.Whole();
			m_lines.push_back(std::move(line));
		}
		m_doc = Document::Create();
		ASSERT_EQ(Result::Ok, m_doc->Insert(Position{}, all));
		ASSERT_EQ(static_cast<int>(m_lines.size()), m_doc->LineCount());
	}
	//! 検索語：文書の中の一部分か、断片をつないだもの
	Text MakeKey()
	{
		static const Text kPieces[] = { u"int", u"needle", u"NEEDLE", u"x", u"_x", u"12", u"日本語", u"が", u"ひらがな", u"カタカナー", u"K", u"k", u"é", u"É",
										u"#", u"$", u"\\", u"(", u"\U00020BB7", u"葛\U000E0100", u"ａｂｃ", u"ωΩ", u"、" };
		const Text& body = m_lines[Pick(static_cast<int>(m_lines.size()))].body;
		if (body.empty() || Pick(3) == 0) {
			Text key = Pick(kPieces);
			if (Pick(3) == 0) key += u" " + Pick(kPieces);
			return key;
		}
		return body.substr(Pick(static_cast<int>(body.size())), 1 + Pick(9));
	}

	std::unique_ptr<Document> m_doc;
	std::vector<Line> m_lines;
	fs::path m_dir;
	std::mt19937 m_rng{ 20261226 };
};

std::string Utf8(const Text& t) { return sakura::u16::to_utf8(t.c_str()); }

// ---------------------------------------------------------------------------
// 全部の行を単語に切り分けて探す（原版 CSearchAgent::SearchStringWord・SearchWordBackwardByWord）
// ---------------------------------------------------------------------------

class SlowWordSearch {
public:
	SlowWordSearch(const std::vector<Line>& lines, const Text& key, bool matchCase) : m_lines(lines), m_key(key), m_matchCase(matchCase)
	{
		CSearchAgent::CreateWordList(m_words, m_key.data(), static_cast<int>(m_key.size()));
	}

	std::optional<Range> Forward(int y, int x) const
	{
		for (; y < static_cast<int>(m_lines.size()); y++, x = 0) {
			if (const auto m = InLine(m_lines[y].Whole(), x)) return ToRange(y, *m);
		}
		return std::nullopt;
	}
	std::optional<Range> Backward(int y, int x) const
	{
		x = std::min(x, static_cast<int>(m_lines[y].body.size()));
		while (true) {
			const Text line = m_lines[y].Whole();
			CLogicInt work(0), from(0), to(0);
			if (CWordParse::SearchPrevWordPosition(line.data(), line.size(), x, &work, FALSE)
				&& CWordParse::WhereCurrentWord_2(line.data(), line.size(), work, false, &from, &to, nullptr, nullptr)) {
				x = work;
				if (IsKey(line, from, to)) return ToRange(y, { from, to });
				continue;
			}
			if (--y < 0) return std::nullopt;
			x = static_cast<int>(m_lines[y].body.size());
		}
	}
	std::vector<Range> All() const
	{
		std::vector<Range> found;
		for (int y = 0; y < static_cast<int>(m_lines.size()); y++) {
			const Text line = m_lines[y].Whole();
			for (int x = 0; x < static_cast<int>(line.size());) {
				const auto m = InLine(line, x);
				if (!m) break;
				if (x <= m->first) found.push_back(ToRange(y, *m));
				x = m->second;
			}
		}
		return found;
	}

private:
	using Word = std::pair<int, int>;	// 始まりと終わりの次
	static Range ToRange(int y, const Word& w) { return Range{ Position{ y, w.first }, Position{ y, w.second } }; }
	bool IsKey(const Text& line, int from, int to) const
	{
		return std::any_of(m_words.cbegin(), m_words.cend(), [&](const auto& word) {
			const auto& [p, n] = word;
			return n == to - from && 0 == (m_matchCase ? wmemcmp(&line[from], p, n) : wmemicmp(&line[from], p, n));
		});
	}
	//! x を含む単語から後ろへ、1 つずつ比べる
	std::optional<Word> InLine(const Text& line, int x) const
	{
		CLogicInt next(x), from(0), to(0);
		while (CWordParse::WhereCurrentWord_2(line.data(), line.size(), next, false, &from, &to, nullptr, nullptr)) {
			if (IsKey(line, from, to)) return Word{ from, to };
			if (!CWordParse::SearchNextWordPosition(line.data(), line.size(), next, &next, FALSE)) break;
		}
		return std::nullopt;
	}

	const std::vector<Line>& m_lines;
	const Text m_key;
	const bool m_matchCase;
	std::vector<std::pair<const WCHAR*, CLogicInt>> m_words;
};

// ---------------------------------------------------------------------------
// 全部の行を単語に切り分けて候補を集める（原版 CEditView::HokanSearchByFile）
// ---------------------------------------------------------------------------

std::vector<Text> SlowCandidates(const std::vector<Line>& lines, const Text& key, const Position& caret, bool ignoreCase)
{
	const auto isMark = [](char16_t c) { return c == u'$' || c == u'@' || c == u'#' || c == u'\\'; };
	const auto isZenkakuMark = [](ECharKind k) { return k == CK_ZEN_SPACE || k == CK_ZEN_KIGO || k == CK_ZEN_SKIGO; };
	const int nKeyLen = static_cast<int>(key.size());
	std::vector<Text> found;
	for (int y = 0; y < static_cast<int>(lines.size()); y++) {
		const Text& line = lines[y].body;
		const WCHAR* p = line.data();
		const int nLen = static_cast<int>(line.size());
		int nChar = 1;
		for (int j = 0; j < nLen; j += nChar) {
			nChar = CNativeW::GetSizeOfChar(p, nLen, j);
			if (p[j] < 0x00C0 && !IS_KEYWORD_CHAR(p[j])) continue;
			if (!isMark(key[0]) && isMark(p[j])) continue;
			ECharKind kindPre = CWordParse::WhatKindOfChar(p, nLen, j);
			if (isZenkakuMark(kindPre) || kindPre == CK_ZEN_NOBASU || kindPre == CK_ZEN_DAKU) continue;
			const int nBegin = j;
			int nWord = nChar, nStop = -1;	// nStop：送り仮名を除いた単語の長さ
			for (j += nChar; j < nLen; j += nChar) {
				nChar = CNativeW::GetSizeOfChar(p, nLen, j);
				if (p[j] < 0x00C0 && !IS_KEYWORD_CHAR(p[j])) break;
				const ECharKind kindCur = CWordParse::WhatKindOfChar(p, nLen, j);
				if (isZenkakuMark(kindCur)) break;
				ECharKind kindMerge = CWordParse::WhatKindOfTwoChars(kindPre, kindCur);
				if (kindMerge == CK_NULL) {
					if (kindCur == CK_HIRA) {
						kindMerge = kindCur;
						if (kindPre != CK_ZEN_ETC) nStop = nWord;
					} else if (isMark(key[0]) && isMark(p[nBegin]) && kindPre == CK_UDEF) {
						kindMerge = kindCur;
					} else {
						j -= nChar;
						break;
					}
				}
				kindPre = kindMerge;
				nWord += nChar;
			}
			if (0 < nStop) nWord = nStop;
			if (1020 < nWord || nWord < nKeyLen) continue;
			if (0 != (ignoreCase ? wmemicmp(key.data(), &p[nBegin], nKeyLen) : wmemcmp(key.data(), &p[nBegin], nKeyLen))) continue;
			if (caret.line == y && nBegin <= caret.column && caret.column <= nBegin + nWord) continue;	// カーソルの所の単語
			const Text word(&p[nBegin], nWord);
			if (std::find(found.cbegin(), found.cend(), word) == found.cend()) found.push_back(word);
			if (1024 <= found.size()) return found;
		}
	}
	return found;
}

//! 補完の設定（終わったら元に戻す）
class HokanSetting {
public:
	HokanSetting(Document& doc, const Text& file, bool byFile, bool ignoreCase) : m_doc(doc)
	{
		const auto text = [](bool b) { return Text(b ? u"1" : u"0"); };
		for (const auto& [key, value] : std::vector<std::pair<Text, Text>>{ { u"szHokanFile", file }, { u"bUseHokanByFile", text(byFile) },
																		   { u"bUseHokanByKeyword", u"0" }, { u"bHokanLoHiCase", text(ignoreCase) } }) {
			m_saved.emplace_back(key, GetCommonSetting(Section(), key).value_or(u""));
			EXPECT_TRUE(SetCommonSetting(Section(), key, value));
		}
		m_doc.ApplyTypeSettingChange(m_doc.GetFileInfo().typeIndex);
	}
	~HokanSetting()
	{
		for (const auto& [key, value] : m_saved) SetCommonSetting(Section(), key, value);
		m_doc.ApplyTypeSettingChange(m_doc.GetFileInfo().typeIndex);
	}

private:
	Text Section() const
	{
		const std::string index = std::to_string(m_doc.GetFileInfo().typeIndex);
		return u"Types(" + Text(index.begin(), index.end()) + u")";
	}
	Document& m_doc;
	std::vector<std::pair<Text, Text>> m_saved;
};

} // namespace

// ----- 単語単位の検索 -----

TEST_F(MacWordsTest, WholeWordSearchSameAsSplittingEveryLine)
{
	int nFound = 0, nMissed = 0;
	for (int round = 0; round < 250 && !HasFatalFailure(); round++) {
		MakeDocument();
		for (int k = 0; k < 12; k++) {
			const Text key = MakeKey();
			SearchOptions options;
			options.wholeWord = true;
			options.matchCase = Pick(2) != 0;
			const SlowWordSearch slow(m_lines, key, options.matchCase);
			const std::string label = "round " + std::to_string(round) + " key [" + Utf8(key) + "] case " + std::to_string(options.matchCase);

			const auto expected = slow.All();
			EXPECT_EQ(expected, m_doc->FindAll(key, options)) << label;
			(expected.empty() ? nMissed : nFound)++;
			for (int i = 0; i < 4; i++) {
				const int y = Pick(static_cast<int>(m_lines.size()));
				const Position from{ y, Pick(static_cast<int>(m_lines[y].body.size()) + 1) };
				const std::string at = label + " from " + std::to_string(from.line) + "," + std::to_string(from.column);
				EXPECT_EQ(slow.Forward(from.line, from.column), m_doc->Find(key, from, SearchDirection::Forward, options)) << at;
				EXPECT_EQ(slow.Backward(from.line, from.column), m_doc->Find(key, from, SearchDirection::Backward, options)) << at;
			}
			if (HasFailure()) return;	// 最初の食い違いだけで足りる
		}
	}
	EXPECT_LT(500, nFound) << "見つかる検索語も、見つからない検索語も、十分に試していること";
	EXPECT_LT(500, nMissed);
}

// 「int」は「printf」「int_」の途中にもあるが、単語として一致するのは「int」だけ
TEST_F(MacWordsTest, WholeWordSearchSkipsPartsOfOtherWords)
{
	ASSERT_EQ(Result::Ok, m_doc->Insert(Position{}, u"printf int_ 9int\nint(int)int\nInt éint\n"));
	SearchOptions options;
	options.wholeWord = true;
	options.matchCase = true;
	const auto at = [](int y, int x) { return Range{ Position{ y, x }, Position{ y, x + 3 } }; };
	EXPECT_EQ((std::vector<Range>{ at(1, 0), at(1, 4), at(1, 8) }), m_doc->FindAll(u"int", options));
	EXPECT_EQ(at(1, 0), m_doc->Find(u"int", Position{ 0, 3 }, SearchDirection::Forward, options));
	EXPECT_EQ(at(1, 8), m_doc->Find(u"int", Position{ 2, 8 }, SearchDirection::Backward, options));
	EXPECT_EQ(std::nullopt, m_doc->Find(u"int", Position{ 0, 16 }, SearchDirection::Backward, options));
	options.matchCase = false;
	EXPECT_EQ((std::vector<Range>{ at(1, 0), at(1, 4), at(1, 8), at(2, 0) }), m_doc->FindAll(u"INT", options));
}

// 何 MB もある 1 行に一致がたくさんあっても、行の長さに比例する時間で終わる（検索語の単語の 1 つがどこにもないとき、
// 一致のたびに行末まで探すと、この大きさでも 1 分かかる）
TEST_F(MacWordsTest, WholeWordSearchOnVeryLongLine)
{
	constexpr int kCount = 150000;
	Text text;
	for (int i = 0; i < kCount; i++) text += u"bar baz_9 ";
	ASSERT_EQ(Result::Ok, m_doc->Insert(Position{}, text));
	SearchOptions options;
	options.wholeWord = true;
	for (const bool matchCase : { true, false }) {
		options.matchCase = matchCase;
		const auto start = std::chrono::steady_clock::now();
		const auto found = m_doc->FindAll(u"foo bar", options);
		ASSERT_EQ(static_cast<std::size_t>(kCount), found.size());
		EXPECT_EQ((Range{ Position{ 0, 10 }, Position{ 0, 13 } }), found[1]);
		EXPECT_EQ((Range{ Position{ 0, (kCount - 1) * 10 }, Position{ 0, (kCount - 1) * 10 + 3 } }), found.back());
		EXPECT_TRUE(m_doc->FindAll(u"foo hoge", options).empty());
		EXPECT_GT(std::chrono::seconds(10), std::chrono::steady_clock::now() - start);
	}
}

// ----- 補完の候補 -----

TEST_F(MacWordsTest, CandidatesSameAsSplittingEveryLine)
{
	int nFound = 0;
	for (int round = 0; round < 250 && !HasFatalFailure(); round++) {
		MakeDocument();
		const bool ignoreCase = Pick(2) != 0;
		const HokanSetting setting(*m_doc, u"", true, ignoreCase);
		for (int k = 0; k < 12; k++) {
			const int y = Pick(static_cast<int>(m_lines.size()));
			const Position caret{ y, Pick(static_cast<int>(m_lines[y].body.size()) + 1) };
			Text key = Pick(2) ? m_doc->LeftWord(caret) : MakeKey();
			if (key.empty()) continue;
			const auto expected = SlowCandidates(m_lines, key, caret, ignoreCase);
			EXPECT_EQ(expected, m_doc->HokanCandidates(key, caret))
				<< "round " << round << " key [" << Utf8(key) << "] ignoreCase " << ignoreCase << " caret " << caret.line << "," << caret.column;
			nFound += expected.empty() ? 0 : 1;
			if (HasFailure()) return;
		}
	}
	EXPECT_LT(500, nFound);
}

// 候補は 1024 個まで（文書の前のほうから）
TEST_F(MacWordsTest, CandidatesStopAtTheLimit)
{
	Text text;
	for (int i = 0; i < 3000; i++) {
		const std::string n = std::to_string(i);
		text += u"other line\nword" + Text(n.begin(), n.end()) + u"\n";
	}
	ASSERT_EQ(Result::Ok, m_doc->Insert(Position{}, text));
	const HokanSetting setting(*m_doc, u"", true, false);
	const auto words = m_doc->HokanCandidates(u"wo", Position{});
	ASSERT_EQ(1024u, words.size());
	EXPECT_EQ(u"word0", words.front());
	EXPECT_EQ(u"word1023", words.back());
}

// ----- 補完の単語ファイル -----

namespace {

void WriteFile(const fs::path& path, const std::string& text, std::chrono::seconds age)
{
	std::ofstream(path, std::ios::binary | std::ios::trunc) << text;
	fs::last_write_time(path, fs::file_time_type::clock::now() - age);
}

std::vector<Text> WordsIn(const Text& path, const Text& key = u"w")
{
	vector_ex<sakura::wstring> words;
	CDicMgr::HokanSearch(key.c_str(), false, words, 0, path.c_str());
	return std::vector<Text>(words.cbegin(), words.cend());
}

using Words = std::vector<Text>;

} // namespace

TEST_F(MacWordsTest, WordFileIsReadAgainOnlyWhenChanged)
{
	using std::chrono::seconds;
	const fs::path path = m_dir / "words.kwd";
	const Text name = path.u16string();
	WriteFile(path, "; w comment\r\nw1\r\n\r\nx\r\nw2\r\n", seconds(100));
	const auto time = fs::last_write_time(path);
	EXPECT_EQ((Words{ u"w1", u"w2" }), WordsIn(name));
	EXPECT_EQ((Words{ u"x" }), WordsIn(name, u"x")) << "覚えた行から、ほかのキーでも探せる";

	// 大きさも更新日時も同じなら、読み直さない
	WriteFile(path, "; w comment\r\nw3\r\n\r\nx\r\nw4\r\n", seconds(100));
	fs::last_write_time(path, time);
	EXPECT_EQ((Words{ u"w1", u"w2" }), WordsIn(name));

	// 更新日時が変わった
	fs::last_write_time(path, time + seconds(1));
	EXPECT_EQ((Words{ u"w3", u"w4" }), WordsIn(name));
	fs::last_write_time(path, time - seconds(1));
	WriteFile(path, "; w comment\r\nw5\r\n\r\nx\r\nw6\r\n", seconds(200));
	EXPECT_EQ((Words{ u"w5", u"w6" }), WordsIn(name)) << "古い日時に戻ったときも（バックアップから戻したファイル）";

	// 大きさだけが変わった
	const auto time2 = fs::last_write_time(path);
	WriteFile(path, "w7\r\n", seconds(200));
	fs::last_write_time(path, time2);
	EXPECT_EQ((Words{ u"w7" }), WordsIn(name));

	// なくなった・また作られた
	fs::remove(path);
	EXPECT_EQ(Words{}, WordsIn(name));
	WriteFile(path, "w8\r\n", seconds(200));
	fs::last_write_time(path, time2);
	EXPECT_EQ((Words{ u"w8" }), WordsIn(name));
}

// 更新日時を秒でしか覚えないディスクでは、同じ秒のうちにもう一度書かれても分からない。書いたばかりのファイルは覚えない
TEST_F(MacWordsTest, WordFileJustWrittenIsNotRemembered)
{
	const fs::path path = m_dir / "new.kwd";
	WriteFile(path, "w1\r\n", std::chrono::seconds(0));
	const auto time = fs::last_write_time(path);
	EXPECT_EQ((Words{ u"w1" }), WordsIn(path.u16string()));
	WriteFile(path, "w2\r\n", std::chrono::seconds(0));
	fs::last_write_time(path, time);
	EXPECT_EQ((Words{ u"w2" }), WordsIn(path.u16string()));
}

TEST_F(MacWordsTest, WordFilesOfSeveralTypes)
{
	const std::chrono::seconds old(100);
	WriteFile(m_dir / "a.kwd", "wa\r\n", old);
	WriteFile(m_dir / "b.kwd", "wb\r\n", old);	// 大きさも日時も同じ、別のファイル
	for (int i = 0; i < 3; i++) {
		EXPECT_EQ((Words{ u"wa" }), WordsIn((m_dir / "a.kwd").u16string()));
		EXPECT_EQ((Words{ u"wb" }), WordsIn((m_dir / "b.kwd").u16string()));
		EXPECT_EQ(Words{}, WordsIn((m_dir / "none.kwd").u16string()));
	}
	// フォルダーのないファイル名は、設定ファイルのフォルダーから
	WCHAR szPath[_MAX_PATH]{};
	GetInidir(szPath, u"words-test-relative.kwd");
	const fs::path relative(szPath);
	ASSERT_TRUE(relative.is_absolute());
	fs::create_directories(relative.parent_path());
	WriteFile(relative, "wr\r\n", old);
	EXPECT_EQ((Words{ u"wr" }), WordsIn(u"words-test-relative.kwd"));
	EXPECT_EQ((Words{ u"wr" }), WordsIn(u"words-test-relative.kwd"));
	fs::remove(relative);
	EXPECT_EQ(Words{}, WordsIn(u"words-test-relative.kwd"));
}

// ----- 大きすぎるコピー -----

//! UTF-8 のバイト数。対になっていないサロゲートは U+FFFD（3 バイト）になる
static std::size_t Utf8Size(const Text& text)
{
	std::size_t n = 0;
	for (std::size_t i = 0; i < text.size(); i++) {
		const bool pair = i + 1 < text.size() && IsUTF16High(text[i]) && IsUTF16Low(text[i + 1]);
		n += pair ? 4 : text[i] < 0x80 ? 1 : text[i] < 0x800 ? 2 : 3;
		if (pair) i++;
	}
	return n;
}

TEST_F(MacWordsTest, CopyTextReachesNeverSaysTooMuch)
{
	int nReached = 0;
	for (int round = 0; round < 150 && !HasFatalFailure(); round++) {
		MakeDocument();
		if (Pick(2)) m_doc->SetWrap(WrapMethod::SettingWidth, 10);
		for (int k = 0; k < 20; k++) {
			Range range;
			for (Position* p : { &range.from, &range.to }) {
				p->line = Pick(static_cast<int>(m_lines.size()));
				p->column = Pick(static_cast<int>(m_lines[p->line].body.size()) + 1);
			}
			const std::size_t size = Utf8Size(m_doc->GetCopyText(range)), limit = static_cast<std::size_t>(1 + Pick(300));
			if (m_doc->CopyTextReaches(range, limit)) {
				nReached++;
				EXPECT_LE(limit, size) << round;
			}
		}
	}
	EXPECT_LT(300, nReached);
}

TEST_F(MacWordsTest, CopyTextReachesOnManyLines)
{
	constexpr int kLines = 20000;
	Text text;
	for (int i = 0; i < kLines; i++) text += u"日本語é\U0001F600 0123456789\r\n";	// 9 + 2 + 4 + 11 バイトと CRLF
	ASSERT_EQ(Result::Ok, m_doc->Insert(Position{}, text));
	const Range all{ Position{}, m_doc->EndPosition() };
	ASSERT_EQ(28u * kLines, Utf8Size(m_doc->GetCopyText(all)));
	// CRLF は 1 バイトと数え、最初の行は数えない
	constexpr std::size_t counted = 27 * (kLines - 1);
	EXPECT_TRUE(m_doc->CopyTextReaches(all, 1));
	EXPECT_TRUE(m_doc->CopyTextReaches(all, counted));
	EXPECT_FALSE(m_doc->CopyTextReaches(all, counted + 1));
	EXPECT_FALSE(m_doc->CopyTextReaches(all, counted * 2)) << "限りにほど遠いときは数えない";
	EXPECT_FALSE(m_doc->CopyTextReaches(Range{ all.to, all.from }, 1)) << "逆向きの範囲（GetCopyText は空）";
	EXPECT_FALSE(m_doc->CopyTextReaches(Range{ Position{}, Position{ kLines * 2, 0 } }, 1)) << "文書の外（同じ）";
}
