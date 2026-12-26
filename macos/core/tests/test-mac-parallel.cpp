/*! @file
	@brief 1.0.2：いくつかのスレッドに分けて行う処理（ファイルを開く・保存・保存できない文字の検査）の测试

	同じ入力を「1 つのスレッドで頭から」（1.0.1 までの処理）と「分けて」の両方に通して、
	文書・レイアウト・書き出したバイト・検査の結果が、1 文字・1 バイトも違わないことを確かめる。
	ふだんは大きいデータだけを分けるので、テストでは小さいデータも分けさせる（Document::SetParallelForTest）。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"
#include "sakura_core/SakuraCore.h"
#include "../api/Parallel.h"

#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <map>
#include <random>
#include <set>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

using namespace sakura::core;
namespace fs = std::filesystem;

namespace {

std::string ReadBytes(const fs::path& path)
{
	std::ifstream in(path, std::ios::binary);
	return std::string(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
}

void WriteBytes(const fs::path& path, const std::string& bytes)
{
	std::ofstream out(path, std::ios::binary);
	out.write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
}

Text Whole(const Document& doc) { return doc.GetText(Range{ Position{}, doc.EndPosition() }); }

//! 分けて読める文字コードと読めない文字コード（JIS・UTF-7）、いろいろなコードページ
constexpr Encoding kEncodings[] = {
	encoding::SJIS, encoding::JIS, encoding::EUC, encoding::UTF16LE, encoding::UTF8, encoding::UTF7, encoding::UTF16BE, encoding::CESU8,
	encoding::Latin1, encoding::UTF32LE, encoding::UTF32BE, 1252, 936, 949, 950, 1361, 20127, 37, 50220, 52936, 54936, 65000, 65001,
};

class MacParallelTest : public ::testing::Test {
public:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		m_dir = fs::path(std::getenv("HOME")) / "parallel-work";
		fs::remove_all(m_dir);
		fs::create_directories(m_dir);
	}
	void TearDown() override
	{
		Document::SetParallelForTest(0, -1);
		Document::SetProgressIntervalForTest(16);
		Shutdown(false);
		std::error_code ec;
		fs::remove_all(m_dir, ec);
	}
	int Pick(int n) { return static_cast<int>(m_rng() % static_cast<unsigned>(n)); }

	//! 開いた後の文書の様子（比べるもの全部）
	struct Opened {
		Result result = Result::Failed;
		Text text;
		Text layout;
		Encoding encoding = encoding::None;
		bool bom = false;
		int parts = 0;	//!< 分けた数
	};
	Opened Open(const fs::path& path, Encoding code, int threads)
	{
		Document::SetParallelForTest(threads, 0);
		auto doc = Document::Create();
		OpenOptions options;
		options.encoding = code;
		options.useHistory = false;
		Opened o;
		o.result = doc->Open(path.u16string(), options);
		o.parts = Document::LastParallelForTest().opened;
		o.text = Whole(*doc);
		o.layout = doc->DebugDumpLayout();
		o.encoding = doc->GetFileInfo().encoding;
		o.bom = doc->GetFileInfo().bom;
		// つないだ後の行の並び（行番号から探すための印）も正しいか：途中の行を直して、もう一度比べる
		if (3 < doc->LineCount()) {
			doc->Insert(Position{ doc->LineCount() / 2, 0 }, u"x\ny");
			doc->Insert(Position{ doc->LineCount() - 2, 0 }, u"z");
			o.text += Whole(*doc);
			o.layout += doc->DebugDumpLayout();
		}
		return o;
	}
	void ExpectSameOpen(const fs::path& path, Encoding code, int threads, const std::string& label)
	{
		const Opened one = Open(path, code, 1), many = Open(path, code, threads);
		EXPECT_EQ(0, one.parts) << label;
		EXPECT_EQ(one.result, many.result) << label;
		EXPECT_EQ(one.encoding, many.encoding) << label;
		EXPECT_EQ(one.bom, many.bom) << label;
		EXPECT_TRUE(one.text == many.text) << label;
		EXPECT_TRUE(one.layout == many.layout) << label;
		m_split += 1 < many.parts ? 1 : 0;
	}

	fs::path m_dir;
	std::mt19937 m_rng{ 20261226 };
	int m_split = 0;	//!< 分けて読んだ回数
};

} // namespace

// ----- 分けて行う下回り -----

// 仕事はどれも 1 回ずつ行い、呼んだスレッドも加わる
TEST_F(MacParallelTest, RunParallelDoesEveryJobOnce)
{
	for (const int nThreads : { 1, 2, 5, 16 }) {
		constexpr int kJobs = 2000;
		std::vector<std::atomic<int>> done(kJobs);
		std::atomic<int> next{ 0 }, callers{ 0 }, workers{ 0 };
		const auto me = std::this_thread::get_id();
		RunParallel(nThreads, [&](bool bCaller) {
			++(bCaller ? callers : workers);
			EXPECT_EQ(bCaller, me == std::this_thread::get_id());
			for (int i; (i = next.fetch_add(1)) < kJobs;) ++done[i];
		});
		EXPECT_EQ(1, callers) << nThreads;
		EXPECT_EQ(nThreads - 1, workers) << nThreads;
		for (const auto& n : done) ASSERT_EQ(1, n) << nThreads;
	}
}

// 仕事の中の例外は、全部のスレッドが戻ってから、呼んだスレッドで受け取れる
TEST_F(MacParallelTest, RunParallelRethrowsAfterEveryThreadReturned)
{
	for (const bool bCallerThrows : { false, true }) {
		std::atomic<int> returned{ 0 };
		const auto run = [&] {
			RunParallel(4, [&](bool bCaller) {
				struct Count { std::atomic<int>& n; ~Count() { ++n; } } const count{ returned };
				if (bCaller == bCallerThrows) throw std::runtime_error("job");
				std::this_thread::sleep_for(std::chrono::milliseconds(20));
			});
		};
		EXPECT_THROW(run(), std::runtime_error) << bCallerThrows;
		EXPECT_EQ(4, returned) << bCallerThrows;
	}
}

// 小さいデータは分けない。テスト用の決まりは元に戻せる
TEST_F(MacParallelTest, SmallDataIsNotSplit)
{
	Document::SetParallelForTest(8, -1);
	EXPECT_EQ(1, ParallelThreads(999, 1000));
	EXPECT_EQ(8, ParallelThreads(1000, 1000));
	Document::SetParallelForTest(3, 10);
	EXPECT_EQ(1, ParallelThreads(9, 1000));
	EXPECT_EQ(3, ParallelThreads(10, 1000));
	Document::SetParallelForTest(0, -1);
	EXPECT_LE(1, ParallelThreads(1000, 1000));
	EXPECT_EQ(1, ParallelThreads(999, 1000));

	Document::SetParallelForTest(8, -1);
	const fs::path path = m_dir / "small.txt";
	WriteBytes(path, "a\nb\nc\n");
	auto doc = Document::Create();
	ASSERT_EQ(Result::Ok, doc->Open(path.u16string()));
	ASSERT_EQ(Result::Ok, doc->SaveAs(path.u16string()));
	(void)doc->CheckSave(SaveOptions{});
	EXPECT_EQ(0, Document::LastParallelForTest().opened);
	EXPECT_EQ(0, Document::LastParallelForTest().saved);
	EXPECT_EQ(0, Document::LastParallelForTest().checked);
	EXPECT_EQ("a\nb\nc\n", ReadBytes(path));
}

// ----- 開く -----

// でたらめなバイト列（文字の途中で切れたもの・改行の仲間・BOM と同じ文字も）を、どの文字コードで開いても同じ
TEST_F(MacParallelTest, OpenGivesTheSameDocumentForRandomBytes)
{
	using namespace std::string_literals;
	const std::string pieces[] = {
		"abc", "int value = 1;", "\t", " ", "\n", "\r\n", "\r", "\n", "\r\n", "\n\n", "\r\r\n", "\x85", "\xc2\x85", "\xe2\x80\xa8", "\xe2\x80\xa9",
		"\x93\xfa\x96\x7b\x8c\xea", "\xc6\xfc\xcb\xdc\xb8\xec", "\xe6\x97\xa5\xe6\x9c\xac\xe8\xaa\x9e", "\x1b$BF|K\\8l\x1b(B", "\x1b$B", "\x1b(B", "\x1b(J", "\x1b(I",
		"\xf0\x9f\x98\x80", "\xed\xa0\xbd", "\xff", "\xfe", "\0"s, "\x81", "\x81\x0a", "\xe3\x81", "=?ISO-2022-JP?B?GyRCRnxLXDhsGyhC?=", "+ZeVnLIqe-", "+",
		"\x83\x5c", "\x8e\xb1", "\x8f\xb0\xa1", "\xb1\xb2\xb3", "\x0d\x00\x0a\x00"s, "\x00\x0d\x00\x0a"s, "\x0a\x00"s, "\x00\x0a"s, "\x28\x20", "\x20\x28", "\x15", "\x25", "\x0d\x25",
		"\xef\xbb\xbf", "\n\xef\xbb\xbf", "\xff\xfe", "\xfe\xff", "\x0a\x00\xff\xfe"s, "\x00\x0a\xfe\xff"s, "\x0a\x00\x00\x00\xff\xfe\x00\x00"s, "\x00\x00\x00\x0a\x00\x00\xfe\xff"s,
	};
	const std::string boms[] = { "\xef\xbb\xbf", "\xff\xfe", "\xfe\xff", "\xff\xfe\x00\x00"s, "\x00\x00\xfe\xff"s };
	const fs::path path = m_dir / "random.txt";
	for (int i = 0; i < 700 && !HasFailure(); ++i) {
		std::string bytes = Pick(2) ? boms[Pick(static_cast<int>(std::size(boms)))] : "";
		const int unit = 1 << Pick(3);	// UTF-16・UTF-32 の端数のバイトがないファイルも作る
		for (int n = Pick(300); 0 < n; --n) {
			const int k = Pick(static_cast<int>(std::size(pieces)) + 5);
			if (k < static_cast<int>(std::size(pieces))) bytes += pieces[k];
			else bytes += static_cast<char>(Pick(256));
			if (Pick(6) == 0) bytes += Pick(2) ? "\n" : "\r\n";
		}
		bytes.resize(bytes.size() / unit * unit);
		WriteBytes(path, bytes);
		if (i % 50 == 0) SetCommonSetting(u"Common", u"bEnableExtEol", (i / 50) % 2 ? u"1" : u"0");
		const Encoding code = Pick(8) ? kEncodings[Pick(static_cast<int>(std::size(kEncodings)))] : encoding::AutoDetect;
		ExpectSameOpen(path, code, 2 + Pick(7), "round " + std::to_string(i) + " encoding " + std::to_string(code) + " bytes " + std::to_string(bytes.size()));
	}
	EXPECT_LT(450, m_split) << "ほとんどのファイルは分けて読む";
}

// BOM として除くのはファイルの先頭だけ。途中の行の頭にある U+FEFF は、分けて読んでも残る
TEST_F(MacParallelTest, OpenKeepsTheBomCharacterInTheMiddle)
{
	const fs::path path = m_dir / "bom.txt";
	std::string bytes = "\xef\xbb\xbf" "first\n";
	for (int i = 0; i < 200; ++i) bytes += "\xef\xbb\xbfline\n";
	WriteBytes(path, bytes);
	const Opened o = Open(path, encoding::UTF8, 4);
	EXPECT_LT(1, o.parts);
	EXPECT_TRUE(o.bom);
	EXPECT_EQ(200, std::ranges::count(o.text.substr(0, o.text.size() / 2), u'\xFEFF'));
	ExpectSameOpen(path, encoding::UTF8, 4, "bom");
}

// 改行コードの拡張（NEL・LS・PS）は、設定が有効なら、分けて読んでも行の切れ目になる
TEST_F(MacParallelTest, OpenFindsExtendedEolInEveryPart)
{
	const fs::path path = m_dir / "ext-eol.txt";
	std::string bytes;
	for (int i = 0; i < 300; ++i) bytes += i % 3 == 0 ? "a\xc2\x85" : i % 3 == 1 ? "b\xe2\x80\xa8" : "c\xe2\x80\xa9";
	WriteBytes(path, bytes);
	for (const bool bExtEol : { true, false }) {
		SetCommonSetting(u"Common", u"bEnableExtEol", bExtEol ? u"1" : u"0");
		ExpectSameOpen(path, encoding::UTF8, 4, bExtEol ? "on" : "off");
		Document::SetParallelForTest(4, 0);
		auto doc = Document::Create();
		ASSERT_EQ(Result::Ok, doc->Open(path.u16string()));
		EXPECT_EQ(bExtEol ? 300 : 1, doc->LineCount());
	}
}

// 1 つのまとまりが何千行もあるファイルと、とても長い行のあるファイル（ふだんの大きさから分ける）
TEST_F(MacParallelTest, OpenLargeFiles)
{
	const fs::path path = m_dir / "large.txt";
	std::string bytes;
	for (int i = 0; i < 70000; ++i) {
		bytes += "line " + std::to_string(i) + "\t\xE6\x97\xA5\xE6\x9C\xAC\xE8\xAA\x9E" + std::string(static_cast<std::size_t>(i * 7 % 90), 'x') + (i % 9 == 0 ? "\r\n" : "\n");
	}
	WriteBytes(path, bytes);
	ASSERT_LT(4 * 1024 * 1024u, bytes.size());
	ExpectSameOpen(path, encoding::UTF8, 3, "many lines");
	EXPECT_EQ(1, m_split);
	Document::SetParallelForTest(3, -1);
	auto doc = Document::Create();
	ASSERT_EQ(Result::Ok, doc->Open(path.u16string()));
	EXPECT_EQ(12, Document::LastParallelForTest().opened) << "4 MB より大きいファイルは、ふだんも分ける";
	EXPECT_EQ(70000, doc->LineCount());

	// 長い行：区切りがどれも同じ行の中に来る・まとまりの文字が多いので途中で行を作る
	bytes = "head\n" + std::string(1500000, 'a') + "\nmiddle\n" + std::string(1200000, 'b') + "\n" + std::string(3000, '\n') + "tail";
	WriteBytes(path, bytes);
	ExpectSameOpen(path, encoding::UTF8, 3, "long lines");
	EXPECT_EQ(2, m_split);
}

// ほとんど 1 行だけの大きなファイルは、分けられないので、分けないときと同じに読む
TEST_F(MacParallelTest, OpenFileOfOneLongLine)
{
	const fs::path path = m_dir / "one-line.txt";
	for (const std::string& bytes : { std::string(5000000, 'a'), std::string(5000000, 'a') + "\n", "head\n" + std::string(5000000, 'a') + "\r\n" }) {
		WriteBytes(path, bytes);
		EXPECT_EQ(0, Open(path, encoding::UTF8, 8).parts);
		ExpectSameOpen(path, encoding::UTF8, 8, std::to_string(bytes.size()));
	}
	EXPECT_EQ(0, m_split);
}

// 読んでいる途中で取り消せる。進み具合は 0〜100 で、戻らない
TEST_F(MacParallelTest, OpenReportsProgressAndCanBeCanceled)
{
	const fs::path path = m_dir / "progress.txt";
	std::string bytes;
	for (int i = 0; i < 400000; ++i) bytes += "line " + std::to_string(i) + " \xE6\x97\xA5\xE6\x9C\xAC\n";
	WriteBytes(path, bytes);
	Document::SetParallelForTest(4, 0);
	Document::SetProgressIntervalForTest(0);
	OpenOptions options;
	options.useHistory = false;
	int nMiddle = 0;
	for (int i = 0; i < 5 && nMiddle == 0; ++i) {	// 知らせるのは呼んだスレッドだけ。そのスレッドが遅れて、ほかのスレッドが全部読んでしまうこともある
		std::vector<int> reading;
		options.progress = [&](ProgressPhase phase, int percent) {
			if (phase == ProgressPhase::Reading) reading.push_back(percent);
			return true;
		};
		auto doc = Document::Create();
		ASSERT_EQ(Result::Ok, doc->Open(path.u16string(), options));
		EXPECT_LT(1, Document::LastParallelForTest().opened);
		EXPECT_EQ(400000, doc->LineCount());
		ASSERT_LE(2u, reading.size());
		EXPECT_EQ(0, reading.front());
		EXPECT_EQ(100, reading.back());
		EXPECT_TRUE(std::ranges::is_sorted(reading));
		nMiddle = static_cast<int>(std::ranges::count_if(reading, [](int p) { return 0 < p && p < 100; }));
	}
	EXPECT_LT(0, nMiddle) << "読んでいる途中にも知らせる";

	// 途中の知らせで取り消す：空の無題の文書になり、続けて開ける
	int nCalls = 0;
	options.progress = [&](ProgressPhase phase, int percent) {
		++nCalls;
		return phase != ProgressPhase::Reading || percent == 0;
	};
	auto canceled = Document::Create();
	EXPECT_EQ(Result::Canceled, canceled->Open(path.u16string(), options));
	EXPECT_EQ(2, nCalls) << "取り消した後は知らせない";
	EXPECT_EQ(u"", canceled->GetText());
	EXPECT_EQ(u"", canceled->GetFileInfo().path);
	options.progress = nullptr;
	ASSERT_EQ(Result::Ok, canceled->Open(path.u16string(), options));
	EXPECT_EQ(400000, canceled->LineCount());
}

// ----- 保存 -----

namespace {

//! 保存に使う文字：どの文字コードにもある字・一部にしかない字・どこにもない字・改行の仲間
const Text kSavePieces[] = {
	u"abc", u"int value = 1;", u"\t", u" ", u"日本語", u"ｱｲｳ", u"漢字かな交じり", u"é", u"ß", u"한국어", u"简体", u"繁體", u"\U0001F600",
	Text(1, char16_t(0xD83D)), Text(1, char16_t(0xDE00)), Text(1, char16_t(0xDC81)), Text(1, char16_t(0xDCFF)), Text(1, char16_t(0)),
	u"~", u"\\", u"¥", u"―", u"～", u"＋", u"+-", u"\u001b", u"\u0085", u"\u2028", u"𠮷", u"①", u"Ⅳ", u"髙", u"\uFEFF", u"\uFFFF",
};
const Text kEols[] = { u"\n", u"\r\n", u"\r", u"\n", u"\r\n" };

Text RandomLines(std::mt19937& rng, int nLines, int nPiecesUsed)
{
	Text t;
	for (int i = 0; i < nLines; ++i) {
		for (unsigned n = rng() % 6; 0 < n; --n) t += kSavePieces[rng() % static_cast<unsigned>(nPiecesUsed)];
		t += kEols[rng() % std::size(kEols)];
	}
	if (rng() % 2) t += u"最後の行";
	return t;
}

} // namespace

// どの文字コード・BOM・改行コードで保存しても、後ろのスレッドに渡しても、1 行ずつ書いたのと同じバイト列・結果・文書の状態になる
TEST_F(MacParallelTest, SaveWritesTheSameBytes)
{
	int nSaved = 0, nLostSome = 0;
	for (int i = 0; i < 60 && !HasFailure(); ++i) {
		const Text text = RandomLines(m_rng, i % 10 == 0 ? 6000 : 1 + Pick(700), Pick(3) ? static_cast<int>(std::size(kSavePieces)) : 7);
		for (const Encoding code : kEncodings) {
			if (!IsValidEncoding(code) || Pick(3)) continue;
			const bool bHandOff = Pick(3) == 0;
			const int nThreads = 2 + Pick(5);
			SaveOptions options;
			options.encoding = code;
			options.bom = Pick(2) == 0;
			options.eol = Pick(4) ? Eol::None : static_cast<Eol>(1 + Pick(3));
			options.backgroundAfterMs = 0;
			std::string bytes[2], state[2];
			Result result[2];
			for (const int k : { 0, 1 }) {
				auto doc = Document::Create();
				ASSERT_EQ(Result::Ok, doc->Insert(Position{}, text));
				if (bHandOff) options.background = [](const std::function<void()>& work, const std::function<int()>&) { std::thread(work).join(); };
				Document::SetParallelForTest(k == 0 ? 1 : nThreads, 0);
				const fs::path path = m_dir / "save.txt";
				fs::remove(path);
				result[k] = doc->SaveAs(path.u16string(), options);
				bytes[k] = ReadBytes(path);
				const Text dump = doc->GetText() + doc->DebugDumpUndo() + doc->DebugDumpLayout();
				state[k] = std::string(reinterpret_cast<const char*>(dump.data()), dump.size() * sizeof(char16_t)) + (doc->IsModified() ? "modified" : "clean");
				EXPECT_EQ(k == 1, 0 < Document::LastParallelForTest().saved);
			}
			const std::string label = "round " + std::to_string(i) + " encoding " + std::to_string(code) + (bHandOff ? " background" : "");
			EXPECT_EQ(result[0], result[1]) << label;
			EXPECT_TRUE(bytes[0] == bytes[1]) << label << " " << bytes[0].size() << " " << bytes[1].size();
			EXPECT_TRUE(state[0] == state[1]) << label;
			++nSaved;
			nLostSome += result[0] == Result::LostSome ? 1 : 0;
		}
	}
	EXPECT_LT(200, nSaved);
	EXPECT_LT(50, nLostSome);
	EXPECT_GT(nSaved, nLostSome);
}

// 長い行が続くときは、文字の数でも区切る（1 つのまとまりに、変換した結果をためすぎない）
TEST_F(MacParallelTest, SaveSplitsLongLinesByTheirLength)
{
	Text text;
	for (int i = 0; i < 12; ++i) text += Text(300000, static_cast<char16_t>(u'あ' + i)) + u"\n";
	for (int i = 0; i < 3000; ++i) text += u"短い行\n";
	auto doc = Document::Create();
	ASSERT_EQ(Result::Ok, doc->Insert(Position{}, text));
	std::string bytes[2];
	for (const int k : { 0, 1 }) {
		Document::SetParallelForTest(k == 0 ? 1 : 4, 0);
		const fs::path path = m_dir / "long.txt";
		ASSERT_EQ(Result::Ok, doc->SaveAs(path.u16string()));
		bytes[k] = ReadBytes(path);
	}
	EXPECT_TRUE(bytes[0] == bytes[1]);
	// 1 行目は BOM と一緒に別に書く。残りの長い 11 行は 1 行ずつのまとまりになる（4 行ずつなら 3 つ）
	EXPECT_LE(11 + 3, Document::LastParallelForTest().saved);
}

// 行の多い文書は、ふだんも分けて変換する
TEST_F(MacParallelTest, SaveManyLinesUsesThreads)
{
	auto doc = Document::Create();
	Text text;
	for (int i = 0; i < 20000; ++i) text += u"日本語の行\n";
	ASSERT_EQ(Result::Ok, doc->Insert(Position{}, text));
	Document::SetParallelForTest(4, -1);
	SaveOptions options;
	options.encoding = encoding::SJIS;
	const fs::path path = m_dir / "many.txt";
	ASSERT_EQ(Result::Ok, doc->SaveAs(path.u16string(), options));
	EXPECT_LT(1, Document::LastParallelForTest().saved);
	EXPECT_FALSE(doc->CheckSave(options).lostSome);
	EXPECT_LT(1, Document::LastParallelForTest().checked);
	EXPECT_EQ(20000u * 11, ReadBytes(path).size());
}

// ----- 保存できない文字の検査 -----

// いちばん前の保存できない文字を、1 行ずつ前から調べたのと同じ位置で見つける
TEST_F(MacParallelTest, CheckSaveFindsTheSameCharacter)
{
	int nLost = 0, nChecked = 0;
	for (int i = 0; i < 80 && !HasFailure(); ++i) {
		// ほとんどの行は保存できる。保存できないかもしれない字を、でたらめな行に少しだけ入れる
		auto doc = Document::Create();
		ASSERT_EQ(Result::Ok, doc->Insert(Position{}, RandomLines(m_rng, 1 + Pick(900), 4)));
		for (int n = Pick(4); 0 < n; --n) {
			const std::int32_t line = Pick(doc->LineCount());
			ASSERT_EQ(Result::Ok, doc->Insert(Position{ line, 0 }, kSavePieces[4 + Pick(static_cast<int>(std::size(kSavePieces)) - 4)]));
		}
		for (const Encoding code : kEncodings) {
			if (!IsValidEncoding(code)) continue;
			SaveOptions options;
			options.encoding = code;
			Document::SetParallelForTest(1, 0);
			const SaveCheck one = doc->CheckSave(options);
			EXPECT_EQ(0, Document::LastParallelForTest().checked);
			Document::SetParallelForTest(2 + Pick(7), 0);
			const SaveCheck many = doc->CheckSave(options);
			EXPECT_LT(0, Document::LastParallelForTest().checked);
			const std::string label = "round " + std::to_string(i) + " encoding " + std::to_string(code);
			EXPECT_EQ(one.eolMixed, many.eolMixed) << label;
			EXPECT_EQ(one.lostSome, many.lostSome) << label;
			EXPECT_EQ(one.lostAt, many.lostAt) << label;
			EXPECT_EQ(one.lostChar, many.lostChar) << label;
			EXPECT_EQ(one.lostCharCode, many.lostCharCode) << label;
			++nChecked;
			nLost += one.lostSome ? 1 : 0;
		}
	}
	EXPECT_LT(200, nLost);
	EXPECT_LT(200, nChecked - nLost);
}
