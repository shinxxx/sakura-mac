/*! @file
	@brief 时间长的操作的进度和取消（性能第 5 步）

	打开（读文件、排版）、改折り返し（重新排版）、保存，带进度的回调时：
	- 结果和不带回调时完全一样
	- 回调按「读文件 → 排版」的顺序来，百分比在 0〜100 之间
	- 回调返回 false：打开变成取消（空的无题文档，还能接着打开别的文件）、改折り返し恢复原样
	- 保存不能取消（写到一半停下文件会坏）
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"
#include "sakura_core/SakuraCore.h"

#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <string>
#include <tuple>
#include <vector>

namespace fs = std::filesystem;
using namespace sakura::core;

namespace {

std::string ReadBytes(const fs::path& path)
{
	std::ifstream in(path, std::ios::binary);
	return std::string(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
}

struct Call {
	ProgressPhase phase;
	int percent;
};

class MacProgressTest : public ::testing::Test {
protected:
	void SetUp() override
	{
		ASSERT_TRUE(Startup());
		m_dir = fs::path(std::getenv("HOME")) / "progress-work";
		fs::remove_all(m_dir);
		fs::create_directories(m_dir);
	}
	void TearDown() override
	{
		Shutdown(false);
		std::error_code ec;
		fs::remove_all(m_dir, ec);
	}

	//! lines 行的文件（每行长度不同，CRLF 和 LF 混着，有 TAB 和日文）
	fs::path MakeFile(const char* name, int lines, bool comments = false)
	{
		std::string text;
		for (int i = 0; i < lines; i++) {
			text += "line " + std::to_string(i) + "\t" + std::string(static_cast<size_t>(i * 7 % 90), 'x') + " \xE6\x97\xA5\xE6\x9C\xAC";
			if (comments && i % 1000 == 10) text += " /* open";
			if (comments && i % 1000 == 20) text += " */ int x = 1;";
			text += (i % 9 == 0) ? "\r\n" : "\n";
		}
		const fs::path path = m_dir / name;
		std::ofstream out(path, std::ios::binary);
		out.write(text.data(), static_cast<std::streamsize>(text.size()));
		return path;
	}

	//! 文档的内容和排版（比较用）
	static auto Snapshot(const Document& doc)
	{
		std::vector<std::tuple<int, int, int>> rows;
		for (std::int32_t i = 0; i < doc.LayoutLineCount(); i++) {
			const LayoutLine l = doc.GetLayoutLine(i);
			rows.emplace_back(l.start.line, l.start.column, l.length);
		}
		return std::make_tuple(doc.GetText(), rows, doc.LayoutWidth(), doc.GetFileInfo().encoding, doc.GetFileInfo().bom);
	}

	static OpenOptions Options(ProgressCallback progress = nullptr)
	{
		OpenOptions options;
		options.useHistory = false;
		options.progress = std::move(progress);
		return options;
	}

	//! 回调的顺序和百分比
	static void ExpectOrdered(const std::vector<Call>& calls, bool expectLayout)
	{
		ASSERT_FALSE(calls.empty());
		EXPECT_EQ(ProgressPhase::Reading, calls.front().phase);
		EXPECT_EQ(0, calls.front().percent);
		bool layout = false;
		int readingMax = 0;
		for (const Call& c : calls) {
			EXPECT_GE(c.percent, 0);
			EXPECT_LE(c.percent, 100);
			if (c.phase == ProgressPhase::Layout) layout = true;
			else {
				EXPECT_EQ(ProgressPhase::Reading, c.phase);
				EXPECT_FALSE(layout) << "排版开始以后不再有读文件的进度";
				EXPECT_GE(c.percent, readingMax);
				readingMax = c.percent;
			}
		}
		EXPECT_EQ(100, readingMax);
		EXPECT_EQ(expectLayout, layout);
	}

	fs::path m_dir;
};

} // namespace

TEST_F(MacProgressTest, OpenWithProgressGivesSameDocument)
{
	for (const bool comments : { false, true }) {	// true：有跨行的注释，排版只用一个线程（原版相同）
		const fs::path path = MakeFile(comments ? "big.cpp" : "big.txt", 120000, comments);
		auto plain = Document::Create();
		ASSERT_EQ(Result::Ok, plain->Open(path.u16string(), Options()));

		std::vector<Call> calls;
		auto doc = Document::Create();
		ASSERT_EQ(Result::Ok, doc->Open(path.u16string(), Options([&](ProgressPhase phase, int percent) {
			calls.push_back(Call{ phase, percent });
			return true;
		})));
		ExpectOrdered(calls, true);
		EXPECT_EQ(Snapshot(*plain), Snapshot(*doc));
		EXPECT_EQ(120000, doc->LineCount());
		EXPECT_TRUE(doc->VerifyLayoutBlocks());
		EXPECT_FALSE(doc->IsModified());
		EXPECT_EQ(path.u16string(), doc->GetFileInfo().path);
	}
}

TEST_F(MacProgressTest, OpenCanceledWhileReadingOrLayout)
{
	const fs::path path = MakeFile("cancel.txt", 150000);
	const fs::path small = MakeFile("small.txt", 3);
	auto plain = Document::Create();
	ASSERT_EQ(Result::Ok, plain->Open(small.u16string(), Options()));

	// 第一次回调就取消、读到一半取消、排版开始时取消、排版到一半取消
	for (int mode = 0; mode < 4; mode++) {
		int calls = 0, layoutCalls = 0;
		bool sawLayout = false;
		auto doc = Document::Create();
		const Result r = doc->Open(path.u16string(), Options([&](ProgressPhase phase, int percent) {
			calls++;
			if (phase == ProgressPhase::Layout) { sawLayout = true; layoutCalls++; }
			switch (mode) {
			case 0: return false;
			case 1: return !(phase == ProgressPhase::Reading && percent >= 30);
			case 2: return phase != ProgressPhase::Layout;
			default: return !(phase == ProgressPhase::Layout && layoutCalls >= 2);
			}
		}));
		if (mode == 3 && layoutCalls < 2) {
			// 机器太快，排版一次回调就排完了：没有取消成
			EXPECT_EQ(Result::Ok, r);
			continue;
		}
		ASSERT_EQ(Result::Canceled, r) << "mode " << mode;
		EXPECT_EQ(mode >= 2, sawLayout) << "mode " << mode;
		if (mode == 0) EXPECT_EQ(1, calls);
		// 空的无题文档
		EXPECT_EQ(0, doc->LineCount()) << "mode " << mode;
		EXPECT_EQ(0, doc->LayoutLineCount()) << "mode " << mode;
		EXPECT_TRUE(doc->GetText().empty());
		EXPECT_TRUE(doc->GetFileInfo().path.empty());
		EXPECT_FALSE(doc->IsModified());
		EXPECT_FALSE(doc->CanUndo());
		EXPECT_TRUE(doc->VerifyLayoutBlocks());
		// 还能编辑、接着打开别的文件
		ASSERT_EQ(Result::Ok, doc->Replace(Range{ Position{}, Position{} }, u"abc\ndef"));
		EXPECT_EQ(2, doc->LayoutLineCount());
		ASSERT_EQ(Result::Ok, doc->Open(small.u16string(), Options()));
		EXPECT_EQ(Snapshot(*plain), Snapshot(*doc)) << "mode " << mode;
	}
}

TEST_F(MacProgressTest, OpenMissingFileWithProgress)
{
	int calls = 0;
	auto doc = Document::Create();
	EXPECT_EQ(Result::Failed, doc->Open((m_dir / "none.txt").u16string(), Options([&](ProgressPhase, int) { calls++; return true; })));
	EXPECT_EQ(0, doc->LineCount());
}

TEST_F(MacProgressTest, SetWrapWithProgressAndCancel)
{
	const fs::path path = MakeFile("wrap.txt", 150000);
	auto plain = Document::Create();
	auto doc = Document::Create();
	ASSERT_EQ(Result::Ok, plain->Open(path.u16string(), Options()));
	ASSERT_EQ(Result::Ok, doc->Open(path.u16string(), Options()));
	const auto before = Snapshot(*doc);

	// 带进度：结果和不带的一样
	ASSERT_TRUE(plain->SetWrap(WrapMethod::SettingWidth, 40));
	std::vector<Call> calls;
	ASSERT_TRUE(doc->SetWrap(WrapMethod::SettingWidth, 40, [&](ProgressPhase phase, int percent) {
		calls.push_back(Call{ phase, percent });
		return true;
	}));
	ASSERT_FALSE(calls.empty());
	for (const Call& c : calls) {
		EXPECT_EQ(ProgressPhase::Layout, c.phase);
		EXPECT_GE(c.percent, 0);
		EXPECT_LE(c.percent, 100);
	}
	EXPECT_EQ(Snapshot(*plain), Snapshot(*doc));
	EXPECT_NE(before, Snapshot(*doc));
	EXPECT_TRUE(doc->VerifyLayoutBlocks());
	const auto wrapped = Snapshot(*doc);

	// 取消：恢复原样（折り返し方法、桁数、排版都和取消前一样），取消后回调还会来（恢复的进度），返回值不再有用
	int n = 0;
	EXPECT_FALSE(doc->SetWrap(WrapMethod::SettingWidth, 25, [&](ProgressPhase, int) { n++; return false; }));
	EXPECT_GE(n, 2);
	EXPECT_EQ(wrapped, Snapshot(*doc));
	EXPECT_EQ(WrapMethod::SettingWidth, doc->GetViewSettings().wrapMethod);
	EXPECT_EQ(40, doc->GetViewSettings().wrapColumns);
	EXPECT_TRUE(doc->VerifyLayoutBlocks());
	// 取消以后照常能改
	ASSERT_TRUE(doc->SetWrap(WrapMethod::None, 0, [](ProgressPhase, int) { return true; }));
	EXPECT_EQ(before, Snapshot(*doc));
	// 没有变化时不排版、不回调
	n = 0;
	EXPECT_FALSE(doc->SetWrap(WrapMethod::None, 0, [&](ProgressPhase, int) { n++; return true; }));
	EXPECT_EQ(0, n);
}

TEST_F(MacProgressTest, SaveWithProgressCannotBeCanceled)
{
	const fs::path path = MakeFile("save.txt", 200000);
	auto doc = Document::Create();
	ASSERT_EQ(Result::Ok, doc->Open(path.u16string(), Options()));
	ASSERT_EQ(Result::Ok, doc->Replace(Range{ Position{ 5, 0 }, Position{ 5, 0 } }, u"edited "));
	const fs::path a = m_dir / "a.txt", b = m_dir / "b.txt", c = m_dir / "c.txt";
	ASSERT_EQ(Result::Ok, doc->SaveAs(a.u16string()));

	std::vector<Call> calls;
	SaveOptions options;
	options.progress = [&](ProgressPhase phase, int percent) {
		calls.push_back(Call{ phase, percent });
		return true;
	};
	ASSERT_EQ(Result::Ok, doc->SaveAs(b.u16string(), options));
	ASSERT_FALSE(calls.empty()) << "20 万行写出来不止 16 ms";
	int last = 0;
	for (const Call& call : calls) {
		EXPECT_EQ(ProgressPhase::Writing, call.phase);
		EXPECT_GE(call.percent, last);
		EXPECT_LE(call.percent, 100);
		last = call.percent;
	}
	// 返回 false 也写完
	options.progress = [](ProgressPhase, int) { return false; };
	ASSERT_EQ(Result::Ok, doc->SaveAs(c.u16string(), options));
	const std::string bytes = ReadBytes(a);
	EXPECT_GT(bytes.size(), 1000000u);
	EXPECT_EQ(bytes, ReadBytes(b));
	EXPECT_EQ(bytes, ReadBytes(c));
	EXPECT_FALSE(doc->IsModified());
}
