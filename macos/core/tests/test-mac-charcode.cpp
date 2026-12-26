/*! @file
	@brief Mac 版：文字宽度缓存（charset/charcode.cpp 的 Mac 分支）的测试

	对应原版 test-charcode.cpp 中用 GDI 测宽度的 CharWidthCache 测试。
	Mac 版通过 sakura_platform_hooks.h 的测量函数取得宽度，这里换成固定宽度的假测量函数来确认计算规则。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "pch.h"
#include "charset/charcode.h"
#include "sakura_platform_hooks.h"

#include <atomic>
#include <chrono>
#include <cstring>
#include <future>
#include <memory>
#include <thread>
#include <vector>

namespace {

//! 假的测量函数：ASCII 为 6，字号 10 的“あ”为 11（不是半角的 2 倍），“ｱ”为 5，结合字符 U+0300 为 0，其余为 12，控制字符为 1
int FakeMeasure(const LOGFONT& font, const WCHAR* text, size_t length)
{
	int w = 0;
	for (size_t i = 0; i < length; ++i) {
		const WCHAR c = text[i];
		if (c < 0x20) w += 1;
		else if (c < 0x80) w += 6;
		else if (c == u'あ' && font.lfHeight == 10) w += 11;
		else if (c == u'ｱ') w += 5;		// 半角カタカナ：代わりのフォントで半角より狭い
		else if (c == u'\u0300') w += 0;	// 結合文字：幅 0
		else w += 12;
	}
	return w;
}

int g_measureCalls = 0;
int g_wide = 24;
int CountingMeasure(const LOGFONT& font, const WCHAR* text, size_t length)
{
	++g_measureCalls;
	return length == 2 && 0xD800 <= text[0] ? g_wide + (text[1] & 1) : FakeMeasure(font, text, length);
}

//! サロゲートペアの番号（U+10000 からの番号）で決まる幅を返す。測った回数を数える
std::atomic<int> g_pairMeasureCalls{ 0 };
int PairWidth(int index) { return 1 + index % 97; }
int PairMeasure(const LOGFONT& font, const WCHAR* text, size_t length)
{
	if (length != 2 || (text[0] & 0xFC00) != 0xD800) return FakeMeasure(font, text, length);
	++g_pairMeasureCalls;
	return PairWidth((text[0] & 0x3FF) << 10 | (text[1] & 0x3FF));
}

//! U+1F33A だけは、測り始めたことを知らせて、許しが出るまで戻らない
std::unique_ptr<std::promise<void>> g_measuring;
std::shared_future<void> g_mayFinish;
int WaitingMeasure(const LOGFONT& font, const WCHAR* text, size_t length)
{
	if (length == 2 && text[0] == 0xD83C && text[1] == 0xDF3A) {
		g_measuring->set_value();
		g_mayFinish.wait();
	}
	return PairMeasure(font, text, length);
}

class MacCharWidthCache : public testing::Test {
protected:
	void SetUp() override {
		sakura::platform::SetTextMeasureFunction(&FakeMeasure);
		lf1 = LOGFONT();
		lf1.lfCharSet = DEFAULT_CHARSET;
		std::copy_n(u"Osaka", 6, lf1.lfFaceName);
		lf2 = lf1;
		std::copy_n(u"Hiragino Sans", 14, lf2.lfFaceName);
		lf3 = lf1;
		lf3.lfPitchAndFamily = FIXED_PITCH;
		lf3.lfHeight = 10;
	}
	void TearDown() override {
		sakura::platform::SetTextMeasureFunction(nullptr);
	}
	LOGFONT lf1;
	LOGFONT lf2;
	LOGFONT lf3;
};

} // namespace

TEST_F(MacCharWidthCache, CalcHankakuByFont)
{
	SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	InitCharWidthCache(lf1);
	CCharWidthCache& cache = GetCharWidthCache();
	EXPECT_TRUE(cache.CalcHankakuByFont(LCHAR('a')));
	EXPECT_FALSE(cache.CalcHankakuByFont(LCHAR('あ')));
}

TEST_F(MacCharWidthCache, CalcPxWidthByFont)
{
	SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	InitCharWidthCache(lf1);
	CCharWidthCache& cache = GetCharWidthCache();
	EXPECT_EQ(cache.CalcPxWidthByFont(LCHAR('a')), 6);
	EXPECT_EQ(cache.CalcPxWidthByFont(LCHAR('あ')), 12);
	// 控制字符取空格（NUL）或中点（其他）的宽度中较大的一方
	EXPECT_EQ(cache.CalcPxWidthByFont(LCHAR('\0')), 6);
	EXPECT_EQ(cache.CalcPxWidthByFont(LCHAR('\x01')), 12);
}

TEST_F(MacCharWidthCache, CalcPxWidthByFont2)
{
	SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	InitCharWidthCache(lf1);
	CCharWidthCache& cache = GetCharWidthCache();
	EXPECT_EQ(cache.CalcPxWidthByFont2(LTEXT("\xd83c\xdf38")), 24);
}

//! 1.0.2：サロゲートペアの幅は 1 度だけ測る。フォントを変えたら測り直す
TEST_F(MacCharWidthCache, CalcPxWidthByFont2IsCached)
{
	sakura::platform::SetTextMeasureFunction(&CountingMeasure);
	g_wide = 24;
	SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	InitCharWidthCache(lf1);
	CCharWidthCache& cache = GetCharWidthCache();
	g_measureCalls = 0;
	for (int i = 0; i < 100; ++i) {
		EXPECT_EQ(cache.CalcPxWidthByFont2(LTEXT("\xd83c\xdf38")), 24);
		EXPECT_EQ(cache.CalcPxWidthByFont2(LTEXT("\xd83c\xdf39")), 25);	// 下位だけ違う
		EXPECT_EQ(cache.CalcPxWidthByFont2(LTEXT("\xd83d\xdf38")), 24);	// 上位だけ違う
	}
	EXPECT_EQ(3, g_measureCalls);
	g_wide = 30;
	InitCharWidthCache(lf2);
	EXPECT_EQ(cache.CalcPxWidthByFont2(LTEXT("\xd83c\xdf38")), 30);
}

//! 1.0.2：いくつかのスレッドから同時に求めても、どの文字も正しい幅になり、測るのは 1 度だけ（レイアウトの計算がこうする）
TEST_F(MacCharWidthCache, CalcPxWidthByFont2OnSeveralThreads)
{
	sakura::platform::SetTextMeasureFunction(&PairMeasure);
	SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	InitCharWidthCache(lf1);
	CCharWidthCache& cache = GetCharWidthCache();
	g_pairMeasureCalls = 0;
	std::atomic<int> nWrong{ 0 };
	{
		std::vector<std::jthread> threads;
		for (int t = 0; t < 8; ++t) {
			threads.emplace_back([&, t] {
				for (int i = 0; i < 0x100000; i += 37) {
					const int index = (i + t * 0x20000) & 0xFFFFF;	// 始める所を変える：同じ文字に、いろいろな順番で来る
					const WCHAR pair[] = { static_cast<WCHAR>(0xD800 + (index >> 10)), static_cast<WCHAR>(0xDC00 + (index & 0x3FF)), 0 };
					if (cache.CalcPxWidthByFont2(pair) != PairWidth(index)) ++nWrong;
					if (cache.CalcPxWidthByFont2(pair) != PairWidth(index)) ++nWrong;
				}
			});
		}
	}
	EXPECT_EQ(0, nWrong);
	EXPECT_LT(0, g_pairMeasureCalls);
	std::vector<char> seen(0x100000);
	int nPairs = 0;
	for (int t = 0; t < 8; ++t) {
		for (int i = 0; i < 0x100000; i += 37) nPairs += seen[(i + t * 0x20000) & 0xFFFFF]++ == 0 ? 1 : 0;
	}
	EXPECT_EQ(nPairs, g_pairMeasureCalls);
}

//! 1.0.2：覚えた幅は、ほかのスレッドが別の文字を測っている間も、待たずに読める
TEST_F(MacCharWidthCache, CachedPairWidthIsReadWithoutWaiting)
{
	sakura::platform::SetTextMeasureFunction(&WaitingMeasure);
	SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	InitCharWidthCache(lf1);
	CCharWidthCache& cache = GetCharWidthCache();
	const int nWidth = cache.CalcPxWidthByFont2(LTEXT("\xd83c\xdf38"));
	g_measuring = std::make_unique<std::promise<void>>();
	std::promise<void> mayFinish;
	g_mayFinish = mayFinish.get_future().share();
	std::jthread measuring([&cache] { cache.CalcPxWidthByFont2(LTEXT("\xd83c\xdf3a")); });
	g_measuring->get_future().wait();
	auto reading = std::async(std::launch::async, [&cache] { return cache.CalcPxWidthByFont2(LTEXT("\xd83c\xdf38")); });
	const bool bRead = std::future_status::ready == reading.wait_for(std::chrono::seconds(10));
	mayFinish.set_value();
	EXPECT_TRUE(bRead) << "測り終わるまで待たされた";
	EXPECT_EQ(nWidth, reading.get());
}

TEST_F(MacCharWidthCache, CalcPxWidthByFont3)
{
	// 等宽字体中比半角宽的字符，宽度统一为半角的 2 倍
	SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	InitCharWidthCache(lf3);
	CCharWidthCache& cache = GetCharWidthCache();
	EXPECT_EQ(cache.CalcPxWidthByFont(LCHAR('a')), 6);
	EXPECT_EQ(cache.CalcPxWidthByFont(LCHAR('あ')), 12);
	// 比半角窄的半角片假名（代わりのフォント）算半角一格（原版的ＭＳ ゴシック是半角宽）
	EXPECT_EQ(cache.CalcPxWidthByFont(u'ｱ'), 6);
	EXPECT_TRUE(cache.CalcHankakuByFont(u'ｱ'));
	// 宽度 0 的结合字符不变（最小 1）
	EXPECT_EQ(cache.CalcPxWidthByFont(u'\u0300'), 1);
}

TEST_F(MacCharWidthCache, CalcPxWidthByFontProportional)
{
	// 非等宽字体：照测量的宽度
	SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	InitCharWidthCache(lf1);
	CCharWidthCache& cache = GetCharWidthCache();
	EXPECT_EQ(cache.CalcPxWidthByFont(u'ｱ'), 5);
}

TEST_F(MacCharWidthCache, FontNo)
{
	SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	InitCharWidthCache(lf1);
	EXPECT_EQ(WCODE::GetFontNo(LCHAR('a')), 0);
	EXPECT_EQ(WCODE::GetFontNo(LCHAR('あ')), 0);
	EXPECT_EQ(WCODE::GetFontNo2(0xd83c, 0xdf38), 0);

	SelectCharWidthCache(CWM_FONT_PRINT, CWM_CACHE_LOCAL);
	LOGFONT lfs[] = { lf1, lf2 };
	InitCharWidthCacheFromDC(lfs, CWM_FONT_PRINT, nullptr);
	EXPECT_EQ(WCODE::GetFontNo(LCHAR('a')), 0);
	EXPECT_EQ(WCODE::GetFontNo(0xe0), 1);
	EXPECT_EQ(WCODE::GetFontNo(LCHAR('あ')), 1);
	EXPECT_EQ(WCODE::GetFontNo2(0xd83c, 0xdf38), 1);
}

TEST_F(MacCharWidthCache, GetCharWidthCache)
{
	SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	CCharWidthCache& edit1 = GetCharWidthCache();
	SelectCharWidthCache(CWM_FONT_MINIMAP, CWM_CACHE_LOCAL);
	CCharWidthCache& minimap = GetCharWidthCache();
	EXPECT_NE(&edit1, &minimap);
	SelectCharWidthCache(CWM_FONT_EDIT, CWM_CACHE_LOCAL);
	EXPECT_EQ(&edit1, &GetCharWidthCache());
}
