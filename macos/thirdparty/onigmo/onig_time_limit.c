/*! @file
	@brief 正規表現の検索にかかる時間の上限（説明は onig_time_limit.h）
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "onig_time_limit.h"

#include <time.h>

/* 1 回の検索の上限を 1 秒延ばす行の長さ（バイト）：「.*」のように、同じ位置のまま行の終わりまで見る式のため */
#define LINE_BYTES_PER_SECOND  UINT64_C(20000000)
/* 時刻を見る間隔の目安（ナノ秒） */
#define TICK_SHORT_NS  UINT64_C(2000000)
#define TICK_LONG_NS   UINT64_C(20000000)
#define MAX_INTERVAL   0x10000u

uint64_t sakura_regex_limit_ns = UINT64_C(3000000000);

static _Thread_local sakura_regex_budget* current_budget;

sakura_regex_budget*
sakura_regex_set_budget(sakura_regex_budget* budget)
{
  sakura_regex_budget* previous = current_budget;
  current_budget = budget;
  return previous;
}

sakura_regex_budget*
sakura_regex_get_budget(void)
{
  return current_budget;
}

/* スリープの間は進まない時計 */
static uint64_t
now_ns(void)
{
#ifdef __APPLE__
  return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
#else
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (uint64_t )ts.tv_sec * UINT64_C(1000000000) + (uint64_t )ts.tv_nsec;
#endif
}

/* 毎秒 rate バイトで bytes を調べるのにかかる時間 */
static uint64_t
scan_ns(uint64_t bytes, uint64_t rate)
{
  return bytes / rate * UINT64_C(1000000000) + bytes % rate * UINT64_C(1000000000) / rate;
}

int
sakura_regex_is_slow(const sakura_regex_budget* budget)
{
  return budget->spent_ns > scan_ns(budget->scanned, budget->scan_rate);
}

void
sakura_regex_add_scanned(int64_t length)
{
  sakura_regex_budget* budget = current_budget;

  if (!budget) return;
  /* ここまでは遅くない：計り直す（速く進んだ分を、この後の遅い所に回さない） */
  if (length > 0 && !sakura_regex_is_slow(budget)) budget->spent_ns = budget->scanned = 0;
  budget->scanned += (uint64_t )(length * 2);
}

int
sakura_regex_clock_tick(sakura_regex_clock* clock, size_t position)
{
  sakura_regex_budget* budget = current_budget;
  const uint64_t now = now_ns();
  const uint64_t limit = budget ? budget->limit_ns : sakura_regex_limit_ns;
  uint64_t elapsed, expected;

  if (clock->start_ns == 0) {
    clock->start_ns = clock->last_ns = now;
    clock->position = position;
    clock->steps = clock->interval;
    return budget && budget->timed_out;
  }

  /* 長い行では 1 歩に何ミリ秒もかかることがあるので、間隔（歩数）をかかった時間に合わせる */
  elapsed = now - clock->last_ns;
  clock->last_ns = now;
  if (elapsed > TICK_LONG_NS) {
    clock->interval = (unsigned int )(clock->interval * TICK_SHORT_NS / elapsed);
    if (clock->interval == 0) clock->interval = 1;
  }
  else if (elapsed < TICK_SHORT_NS && clock->interval < MAX_INTERVAL) {
    clock->interval *= 2;
  }
  clock->steps = clock->interval;

  expected = scan_ns(position > clock->position ? position - clock->position : clock->position - position,
                     budget ? budget->scan_rate : SAKURA_REGEX_SCAN_RATE);
  if (now - clock->start_ns <= expected) {	/* 遅くない：計り直す */
    clock->start_ns = now;
    clock->position = position;
  }
  else if (now - clock->start_ns > expected + limit + scan_ns(clock->length, LINE_BYTES_PER_SECOND)) {
    if (budget) budget->timed_out = 1;
    return 1;
  }
  if (budget) {
    budget->spent_ns += elapsed;
    if (budget->spent_ns > limit + scan_ns(budget->scanned, budget->scan_rate)) budget->timed_out = 1;
    return budget->timed_out;
  }
  return 0;
}
