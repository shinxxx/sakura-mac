/*! @file
	@brief 正規表現の検索にかかる時間の上限（説明は onig_time_limit.h）
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "onig_time_limit.h"

#include <time.h>

/* 1 秒延ばす長さ（バイト） */
#define SEARCH_BYTES_PER_SECOND     UINT64_C(20000000)   /* 1 回の検索 */
#define OPERATION_BYTES_PER_SECOND  UINT64_C(2000000)    /* 1 回の操作 */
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

static uint64_t
allowance_ns(uint64_t limit_ns, uint64_t bytes, uint64_t bytes_per_second)
{
  return limit_ns + bytes / bytes_per_second * UINT64_C(1000000000)
    + bytes % bytes_per_second * UINT64_C(1000000000) / bytes_per_second;
}

int
sakura_regex_clock_tick(sakura_regex_clock* clock)
{
  sakura_regex_budget* budget = current_budget;
  const uint64_t now = now_ns();
  const uint64_t limit = budget ? budget->limit_ns : sakura_regex_limit_ns;
  uint64_t elapsed;

  if (clock->start_ns == 0) {
    clock->start_ns = clock->last_ns = now;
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

  if (now - clock->start_ns > allowance_ns(limit, clock->length, SEARCH_BYTES_PER_SECOND)) {
    if (budget) budget->timed_out = 1;
    return 1;
  }
  if (budget) {
    budget->spent_ns += elapsed;
    if (budget->spent_ns > allowance_ns(budget->limit_ns, budget->scanned, OPERATION_BYTES_PER_SECOND)) budget->timed_out = 1;
    return budget->timed_out;
  }
  return 0;
}
