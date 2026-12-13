/*! @file
	@brief 性能第 10 步：保存の書き出しを別のスレッドに渡す（SaveOptions::background）の测试

	同じ文書を「呼んだスレッドで最後まで書く」（第 9 步までの処理）と「途中から別のスレッドで書く」の両方で保存して、
	書き出したバイト・結果・保存の後の文書の状態（変更の印・取り消し）が同じことを確かめる。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"
#include "sakura_core/SakuraCore.h"

#include <atomic>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <string>
#include <thread>
#include <vector>

using namespace sakura::core;
namespace fs = std::filesystem;

namespace {

Text ToText(const fs::path& p)
{
	const std::u16string s = p.u16string();
	return Text(s.begin(), s.end());
}

std::string ReadBytes(const fs::path& path)
{
	std::ifstream in(path, std::ios::binary);
	return std::string(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
}

//! 書き出しの渡し方
enum class Mode {
	Direct,		//!< 渡さない（第 9 步までの処理）
	Thread,		//!< 別のスレッドで書いて、終わるまで待つ（界面層と同じ）
	Inline,		//!< 渡された側が同じスレッドで書く
	NotRun,		//!< 渡された側が書かずに戻る（核心库が自分で書く）
	Detached,	//!< 別のスレッドで書き始めて、待たずに戻る（核心库が終わりを待つ）
};

const char* Name(Mode mode)
{
	switch (mode) {
	case Mode::Direct: return "direct";
	case Mode::Thread: return "thread";
	case Mode::Inline: return "inline";
	case Mode::NotRun: return "not-run";
	default: return "detached";
	}
}

class MacSaveBackgroundTest : public ::testing::Test {
public:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		m_dir = fs::path(std::getenv("HOME")) / "save-background-work";
		fs::remove_all(m_dir);
		fs::create_directories(m_dir);
	}
	void TearDown() override
	{
		for (auto& t : m_threads) if (t.joinable()) t.join();
		Shutdown(false);
		std::error_code ec;
		fs::remove_all(m_dir, ec);
	}

	//! いろいろな文字と改行の混ざった文書（nLines 行）
	static Text MakeText(int nLines)
	{
		static const char16_t* const kLines[] = {
			u"The quick brown fox jumps over the lazy dog\r\n",
			u"日本語の行　全角スペースと半角ｶﾅ\n",
			u"tab\tand\ttabs   trailing spaces   \r\n",
			u"emoji \U0001F600 and 葛\U000E0100 and é\r",
			u"\r\n",
			u"latin é ü ß © and symbols ①②③ ㈱\n",
			u"last kind of line without anything special\r\n",
		};
		Text text;
		for (int i = 0; i < nLines; ++i) text += kLines[i % 7];
		text += u"no eol at the end";
		return text;
	}

	std::unique_ptr<Document> MakeDocument(const Text& text)
	{
		auto doc = Document::Create();
		EXPECT_NE(nullptr, doc);
		EXPECT_EQ(Result::Ok, doc->Replace(Range{ Position{}, doc->EndPosition() }, text));
		return doc;
	}

	//! mode の渡し方の SaveOptions。m_handedOff：渡された回数
	SaveOptions Options(Mode mode, Encoding code, bool bom, Eol eol)
	{
		SaveOptions options;
		options.encoding = code;
		options.bom = bom;
		options.eol = eol;
		options.backgroundAfterMs = 0;	// 64 行書いたらすぐ渡す
		switch (mode) {
		case Mode::Direct:
			break;
		case Mode::Thread:
			options.background = [this](const std::function<void()>& work, const std::function<int()>& percent) {
				++m_handedOff;
				m_firstPercent = percent();
				std::thread t(work);
				t.join();
				m_lastPercent = percent();
			};
			break;
		case Mode::Inline:
			options.background = [this](const std::function<void()>& work, const std::function<int()>&) {
				++m_handedOff;
				work();
			};
			break;
		case Mode::NotRun:
			options.background = [this](const std::function<void()>&, const std::function<int()>&) { ++m_handedOff; };
			break;
		case Mode::Detached:
			options.background = [this](const std::function<void()>& work, const std::function<int()>&) {
				++m_handedOff;
				m_threads.emplace_back(work);
			};
			break;
		}
		return options;
	}

	struct Outcome {
		Result result = Result::Failed;
		std::string bytes;
		Text text;
		bool modified = false;
		bool canUndo = false;
		bool firstLineModified = false;
		Text afterUndo;
		Encoding code = encoding::None;
		bool bom = false;
		Text path;

		bool operator==(const Outcome& o) const
		{
			return result == o.result && bytes == o.bytes && text == o.text && modified == o.modified && canUndo == o.canUndo
				&& firstLineModified == o.firstLineModified && afterUndo == o.afterUndo && code == o.code && bom == o.bom && path == o.path;
		}
	};

	Outcome Save(Mode mode, const Text& text, Encoding code, bool bom, Eol eol, const fs::path& path)
	{
		Outcome o;
		auto doc = MakeDocument(text);
		std::error_code ec;
		fs::remove(path, ec);
		o.result = doc->SaveAs(ToText(path), Options(mode, code, bom, eol));
		for (auto& t : m_threads) if (t.joinable()) t.join();
		m_threads.clear();
		o.bytes = ReadBytes(path);
		o.text = doc->GetText();
		o.modified = doc->IsModified();
		o.canUndo = doc->CanUndo();
		o.firstLineModified = doc->IsLineModified(0);
		o.code = doc->GetFileInfo().encoding;
		o.bom = doc->GetFileInfo().bom;
		o.path = doc->GetFileInfo().path;
		if (doc->CanUndo()) {
			EXPECT_EQ(Result::Ok, doc->Undo());
			o.afterUndo = doc->GetText();
			EXPECT_TRUE(doc->IsModified());
		}
		return o;
	}

	fs::path m_dir;
	int m_handedOff = 0;
	int m_firstPercent = -1;
	int m_lastPercent = -1;
	std::vector<std::thread> m_threads;
};

// 全部の文字コード・BOM・改行の統一で、どの渡し方でも書き出したバイトと保存の後の状態が同じ
TEST_F(MacSaveBackgroundTest, SameBytesAndStateForEveryEncodingAndEol)
{
	const Encoding codes[] = {
		encoding::SJIS, encoding::JIS, encoding::EUC, encoding::UTF16LE, encoding::UTF8, encoding::UTF7, encoding::UTF16BE,
		encoding::CESU8, encoding::Latin1, encoding::UTF32LE, encoding::UTF32BE, 932, 1252, 51949,
	};
	const Eol eols[] = { Eol::None, Eol::CRLF, Eol::LF, Eol::CR };
	const Text text = MakeText(1500);
	const fs::path path = m_dir / "out.txt";
	int nCases = 0;
	int nLost = 0;
	for (const Encoding code : codes) {
		if (!IsValidEncoding(code)) continue;
		for (const bool bom : { false, true }) {
			for (const Eol eol : eols) {
				const Outcome direct = Save(Mode::Direct, text, code, bom, eol, path);
				EXPECT_EQ(0, m_handedOff);
				EXPECT_FALSE(direct.bytes.empty());
				EXPECT_FALSE(direct.modified);
				if (direct.result == Result::LostSome) ++nLost;
				for (const Mode mode : { Mode::Thread, Mode::Inline, Mode::NotRun, Mode::Detached }) {
					m_handedOff = 0;
					const Outcome o = Save(mode, text, code, bom, eol, path);
					EXPECT_EQ(1, m_handedOff) << Name(mode);
					EXPECT_TRUE(direct == o) << "code " << code << " bom " << bom << " eol " << static_cast<int>(eol) << " " << Name(mode)
						<< " result " << static_cast<int>(direct.result) << "/" << static_cast<int>(o.result)
						<< " bytes " << direct.bytes.size() << "/" << o.bytes.size();
					m_handedOff = 0;
					++nCases;
				}
			}
		}
	}
	std::printf("cases %d, lost-some encodings x options %d\n", nCases, nLost);
	EXPECT_LE(400, nCases);
	EXPECT_LT(0, nLost);	// 表せない文字がある文字コードも入っている（結果 LostSome も同じ）
}

// 進み具合：渡したときは渡すまでに書いた分、終わったら 100
TEST_F(MacSaveBackgroundTest, PercentRunsToHundred)
{
	const Outcome o = Save(Mode::Thread, MakeText(20000), encoding::UTF8, false, Eol::None, m_dir / "p.txt");
	EXPECT_EQ(Result::Ok, o.result);
	EXPECT_EQ(1, m_handedOff);
	EXPECT_LE(0, m_firstPercent);
	EXPECT_LT(m_firstPercent, 5);
	EXPECT_EQ(100, m_lastPercent);
}

// 短い文書・すぐ終わる保存は渡さない（第 9 步までと同じ進み方）
TEST_F(MacSaveBackgroundTest, SmallOrQuickSavesStayOnTheCallingThread)
{
	// 64 行より短い：時間を見る前に終わる
	(void)Save(Mode::Thread, MakeText(40), encoding::UTF8, false, Eol::None, m_dir / "small.txt");
	EXPECT_EQ(0, m_handedOff);
	// 既定の 50 ms より早く終わる
	auto doc = MakeDocument(MakeText(2000));
	SaveOptions options = Options(Mode::Thread, encoding::UTF8, false, Eol::None);
	options.backgroundAfterMs = 60000;
	EXPECT_EQ(Result::Ok, doc->SaveAs(ToText(m_dir / "quick.txt"), options));
	EXPECT_EQ(0, m_handedOff);
	// 進捗の呼び出し：渡した後は呼ばない
	int nProgressAfterHandOff = 0;
	bool bHanded = false;
	options = Options(Mode::Direct, encoding::UTF8, false, Eol::None);
	options.progress = [&](ProgressPhase, int) { if (bHanded) ++nProgressAfterHandOff; return true; };
	options.background = [&](const std::function<void()>& work, const std::function<int()>&) { bHanded = true; work(); };
	EXPECT_EQ(Result::Ok, doc->SaveAs(ToText(m_dir / "quick.txt"), options));
	EXPECT_TRUE(bHanded);
	EXPECT_EQ(0, nProgressAfterHandOff);
}

// 書けない場所：どの渡し方でも Failed、文書は変更ありのまま
TEST_F(MacSaveBackgroundTest, FailureIsTheSame)
{
	const Text text = MakeText(500);
	for (const Mode mode : { Mode::Direct, Mode::Thread }) {
		auto doc = MakeDocument(text);
		EXPECT_EQ(Result::Failed, doc->SaveAs(ToText(m_dir / "no-such-dir" / "x.txt"), Options(mode, encoding::UTF8, false, Eol::None))) << Name(mode);
		EXPECT_TRUE(doc->IsModified());
		EXPECT_TRUE(doc->GetFileInfo().path.empty());
		EXPECT_EQ(0, m_handedOff);	// 開けなかったので渡すところまで行かない
	}
}

// 書き出しの途中で文書を変えようとすると、書き出しが終わるまで待ってから変わる：
// ファイルは変える前の内容、文書は「変更あり」のまま
TEST_F(MacSaveBackgroundTest, EditDuringTheWriteWaitsAndKeepsTheDocumentModified)
{
	const Text text = MakeText(30000);
	const fs::path path = m_dir / "edit.txt";
	const Outcome direct = Save(Mode::Direct, text, encoding::UTF8, false, Eol::None, path);

	for (const bool bEditAfterWrite : { false, true }) {
		auto doc = MakeDocument(text);
		SaveOptions options = Options(Mode::Direct, encoding::UTF8, false, Eol::None);
		std::atomic<bool> bWorkDone{ false };
		bool bDoneWhenEditReturned = false;
		options.background = [&](const std::function<void()>& work, const std::function<int()>&) {
			std::thread t([&] { work(); bWorkDone = true; });
			if (bEditAfterWrite) t.join();
			// 書き出しの間（または終わった直後、保存の後始末の前）に編集する
			EXPECT_EQ(Result::Ok, doc->Replace(Range{ Position{}, Position{} }, u"EDITED "));
			bDoneWhenEditReturned = bWorkDone || !t.joinable();
			if (t.joinable()) t.join();
		};
		EXPECT_EQ(Result::Ok, doc->SaveAs(ToText(path), options));
		EXPECT_EQ(direct.bytes, ReadBytes(path)) << bEditAfterWrite;	// 変える前の内容
		EXPECT_EQ(u"EDITED " + text, doc->GetText());
		EXPECT_TRUE(doc->IsModified()) << bEditAfterWrite;
		EXPECT_TRUE(doc->IsLineModified(0));
		// 次の保存はふつうにできて、変更なしになる
		EXPECT_EQ(Result::Ok, doc->SaveAs(ToText(path), Options(Mode::Thread, encoding::UTF8, false, Eol::None)));
		EXPECT_FALSE(doc->IsModified());
		EXPECT_EQ(std::string("EDITED "), ReadBytes(path).substr(0, 7));
	}
}

// 書き出しの途中でもう一度同じ文書を保存する：入れ子の保存は渡さずにその場で書く。どちらのファイルも同じ
TEST_F(MacSaveBackgroundTest, NestedSaveOfTheSameDocumentIsNotHandedOff)
{
	const Text text = MakeText(30000);
	const fs::path path = m_dir / "outer.txt";
	const fs::path nested = m_dir / "nested.txt";
	const Outcome direct = Save(Mode::Direct, text, encoding::UTF8, false, Eol::None, path);
	auto doc = MakeDocument(text);
	int nHandedOff = 0;
	Result nestedResult = Result::Failed;
	SaveOptions options = Options(Mode::Direct, encoding::UTF8, false, Eol::None);
	options.background = [&](const std::function<void()>& work, const std::function<int()>&) {
		++nHandedOff;
		std::thread t(work);
		nestedResult = doc->SaveAs(ToText(nested), options);
		t.join();
	};
	EXPECT_EQ(Result::Ok, doc->SaveAs(ToText(path), options));
	EXPECT_EQ(Result::Ok, nestedResult);
	EXPECT_EQ(1, nHandedOff);
	EXPECT_EQ(direct.bytes, ReadBytes(path));
	EXPECT_EQ(direct.bytes, ReadBytes(nested));
	EXPECT_FALSE(doc->IsModified());
	EXPECT_EQ(ToText(path), doc->GetFileInfo().path);	// 後から終わった外側の保存のパス
}

// 書き出しの途中で文書を捨てても、書き出しが終わるまで待つ
TEST_F(MacSaveBackgroundTest, ClosingDuringTheWriteWaits)
{
	const Text text = MakeText(30000);
	const fs::path path = m_dir / "close.txt";
	const Outcome direct = Save(Mode::Direct, text, encoding::UTF8, false, Eol::None, path);
	auto doc = MakeDocument(text);
	SaveOptions options = Options(Mode::Direct, encoding::UTF8, false, Eol::None);
	options.background = [&](const std::function<void()>& work, const std::function<int()>&) {
		std::thread t(work);
		doc->CloseToUntitled();	// 行のデータを捨てる：書き出しが終わるまで待つ
		t.join();
	};
	(void)doc->SaveAs(ToText(path), options);
	EXPECT_EQ(direct.bytes, ReadBytes(path));
}

} // namespace
