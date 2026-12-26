/*! @file
	@brief 1.0.2：1 つの処理を、いくつかのスレッドに分けて行う（ファイルを開く・保存・保存できない文字の検査）

	分けても分けなくても、結果は同じ。小さいデータは分けない（スレッドを作る時間のほうが長い）。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#pragma once

#include <algorithm>
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <exception>
#include <mutex>
#include <new>
#include <system_error>
#include <thread>
#include <vector>

namespace sakura::core {

//! 分け方の決まりと、最後に分けた数。App はふだんの値のまま使う（テストが、小さいデータも分けさせる・分けさせないために変える）
struct ParallelRule {
	int threads = 0;						//!< スレッドの数（呼んだスレッドも数える）。0：CPU のコアの数、1：分けない
	std::int64_t minSize = -1;				//!< この大きさから分ける（開くとき：バイト、ほか：行）。負：それぞれのふだんの値
	std::atomic<int> openedParts{ 0 };		//!< 最後に開いたファイルを分けた数（0：分けなかった）
	std::atomic<int> savedBlocks{ 0 };		//!< 最後の保存で、分けて変換したまとまりの数（同上）
	std::atomic<int> checkedBlocks{ 0 };	//!< 最後の検査で、分けて調べたまとまりの数（同上）
};
extern ParallelRule g_parallelRule;

//! 大きさ size の処理に使うスレッドの数（1：分けない）。minSize：ふだん、この大きさから分ける
inline int ParallelThreads(std::int64_t size, std::int64_t minSize)
{
	const ParallelRule& rule = g_parallelRule;
	if (size < (0 <= rule.minSize ? rule.minSize : minSize)) return 1;
	return std::max(1, 0 < rule.threads ? rule.threads : static_cast<int>(std::thread::hardware_concurrency()));
}

/*!
	work を nThreads 個のスレッド（呼んだスレッドも数える）で同時に呼び、全部が戻るまで待つ。
	呼んだスレッドでは work(true)、ほかのスレッドでは work(false)。
	仕事は細かく分けておき、work の中で、空いたスレッドが次を取る（スレッドを作れなかったときは、作れた数だけで全部行う）。
	work の中で起きた例外は、全部が戻ってから、呼んだスレッドで投げ直す（いちばん先に起きたもの）。
*/
template <class Work> void RunParallel(int nThreads, const Work& work)
{
	std::exception_ptr error;
	std::mutex errorMutex;
	const auto run = [&](bool bCaller) {
		try {
			work(bCaller);
		} catch (...) {
			std::lock_guard lock(errorMutex);
			if (!error) error = std::current_exception();
		}
	};
	{
		std::vector<std::jthread> threads;	// 消えるときに、終わりを待つ
		try {
			if (1 < nThreads) threads.reserve(static_cast<std::size_t>(nThreads) - 1);
			for (int i = 1; i < nThreads; i++) threads.emplace_back([&run] { run(false); });
		} catch (const std::system_error&) {	// これ以上スレッドを作れない：ここまでに作れた分で行う
		} catch (const std::bad_alloc&) {
		}
		run(true);
	}
	if (error) std::rethrow_exception(error);
}

} // namespace sakura::core
