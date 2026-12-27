/*! @file
	@brief 正規表現の検索にかかる時間の上限（Mac 版、1.0.2）

	Onigmo は一致するまで後戻りしながら探す（バックトラック）ので、(a+)+b のような式では、数十文字の行でも文字数の指数の時間がかかり、
	App が止まったままになった（卡死测试）。検索の途中でときどき時刻を見て、かかりすぎたら「時間切れ」のエラー
	（ONIGERR_SAKURA_TIME_LIMIT）でやめる。

	- 1 回の検索（onig_search・onig_match の 1 回の呼び出し）の上限：3 秒。長い行は 20 MB ごとに 1 秒延ばす。
	- 1 回の操作（次を検索、すべて置換の 1 か所等）の上限：1 回の検索が短くても、行の数だけ積み重なると同じことになる。
	  操作の間は「持ち時間」（sakura_regex_budget）をスレッドに置き、検索に使った時間を合計する。
	  調べた長さ 2 MB ごとに 1 秒延ばすので、大きなファイルをふつうの速さ（毎秒 100 MB 以上）で探すときに時間切れになることはない。

	時刻を見る所（検索の命令の途中）は、externals/Onigmo の regexec.c・regint.h にはない。submodule は直さず、
	macos/core/CMakeLists.txt がこのファイルを使うように書き換えた写しを作ってコンパイルする。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#ifndef SAKURA_ONIG_TIME_LIMIT_H_
#define SAKURA_ONIG_TIME_LIMIT_H_

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* 時間切れでやめたときの onig_search・onig_match の戻り値（Onigmo のエラーは 0～-1000） */
#define ONIGERR_SAKURA_TIME_LIMIT  (-1001)

/* 持ち時間の初めの長さ（ナノ秒。3 秒）。変えるのはテストだけ */
extern uint64_t sakura_regex_limit_ns;

/* 1 回の操作の持ち時間 */
typedef struct sakura_regex_budget {
  uint64_t limit_ns;    /* 上限（ナノ秒） */
  uint64_t spent_ns;    /* 検索に使った時間の合計（すぐ終わる検索は数えない） */
  uint64_t scanned;     /* 調べた長さの合計（バイト） */
  int      timed_out;   /* 時間切れになった */
} sakura_regex_budget;

/* このスレッドの検索がこれから使う持ち時間を決める（NULL：1 回の検索の上限だけ）。前の持ち時間を返す */
sakura_regex_budget* sakura_regex_set_budget(sakura_regex_budget* budget);
/* このスレッドの今の持ち時間（なければ NULL） */
sakura_regex_budget* sakura_regex_get_budget(void);

/* --- 以下は書き換えた regexec.c から使う --- */

/* 1 回の検索の間、時刻を見るための記録（OnigMatchArg に入れる） */
typedef struct {
  unsigned int steps;     /* 次に時刻を見るまでの歩数（後戻り・繰り返しの回数） */
  unsigned int interval;  /* 時刻を見る間隔（歩数）。1 歩にかかる時間に合わせて変える */
  size_t       length;    /* 行の長さ（バイト） */
  uint64_t     start_ns;  /* 初めて時刻を見たとき（0：まだ見ていない） */
  uint64_t     last_ns;   /* 前に時刻を見たとき */
} sakura_regex_clock;

/* 歩数がなくなった：時刻を見る。時間切れなら 0 以外を返す */
int sakura_regex_clock_tick(sakura_regex_clock* clock);

/* 検索の始め。たいていの検索はすぐ終わるので時刻は見ない。長い行は 1 歩に時間がかかることがあるので、初めから見る */
static inline void
sakura_regex_clock_init(sakura_regex_clock* clock, size_t length)
{
  clock->steps = clock->interval = 256;
  clock->length = length;
  clock->start_ns = clock->last_ns = 0;
  if (length > 0x10000) (void )sakura_regex_clock_tick(clock);
}

/* regint.h の CHECK_INTERRUPT_IN_MATCH_AT（命令の途中で呼ばれる） */
#define SAKURA_REGEX_CHECK_TIME(msa) do {\
  if (__builtin_expect(--(msa)->time_limit.steps == 0, 0) && sakura_regex_clock_tick(&(msa)->time_limit)) goto time_limit_error;\
} while (0)

#ifdef __cplusplus
}  /* extern "C" */

/*!
	持ち時間を使う範囲（C++）。この間の検索にかかった時間を budget に足していき、上限を超えたら検索は時間切れになる。
	抜けると前の持ち時間に戻る（入れ子にできる。内側の時間は外側には足さない）
*/
class CRegexTimeScope {
public:
	explicit CRegexTimeScope(sakura_regex_budget& budget) : m_pPrev(sakura_regex_set_budget(&budget)) {}
	~CRegexTimeScope() { sakura_regex_set_budget(m_pPrev); }
	CRegexTimeScope(const CRegexTimeScope&) = delete;
	CRegexTimeScope& operator=(const CRegexTimeScope&) = delete;

private:
	sakura_regex_budget* const m_pPrev;
};

//! 1 回の操作の持ち時間。作ってから破棄するまで、このスレッドの検索に使う
class CRegexTimeLimit : private sakura_regex_budget {
public:
	explicit CRegexTimeLimit(uint64_t nLimitNs = sakura_regex_limit_ns) : sakura_regex_budget{ nLimitNs, 0, 0, 0 }, m_scope(*this) {}
	bool IsTimedOut() const { return timed_out != 0; }

private:
	CRegexTimeScope m_scope;
};
#endif /* __cplusplus */

#endif /* SAKURA_ONIG_TIME_LIMIT_H_ */
