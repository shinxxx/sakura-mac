// DIFF 差分表示の計算を確かめる：でたらめな 2 つの文書で、①塊どおりに直すと新しい文書になる ②編集の数が最短（小さいとき、LCS と比べる）
// 使い方: diffcheck <種> <回数> [大きい文書の回数]
#include "sakura_core/SakuraCore.h"
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <random>
using namespace sakura::core;
static bool space(char16_t c) { return c == u' ' || c == u'\t' || c == u'\v' || c == u'\f' || c == u'\r'; }
static Text norm(const Text& l, const DiffOptions& o) {
	Text s; for (char16_t c : l) { if (o.ignoreCase && c >= 'A' && c <= 'Z') c += 32; if (c == 0 && (o.ignoreAllSpace || o.ignoreSpaceChange)) c = ' '; s += c; }
	if (o.ignoreAllSpace) { Text r; for (char16_t c : s) if (!space(c)) r += c; return r; }
	if (o.ignoreSpaceChange) { Text r; bool sp = false; for (char16_t c : s) { if (space(c)) { sp = true; continue; } if (sp) r += u' '; sp = false; r += c; } return r; }
	return s;
}
int main(int argc, char** argv) {
	std::mt19937 rng(argc > 1 ? std::atoi(argv[1]) : 1); const int count = argc > 2 ? std::atoi(argv[2]) : 20000, big = argc > 3 ? std::atoi(argv[3]) : 40;
	auto rnd = [&](int n) { return int(rng() % unsigned(n)); };
	const char16_t* words[] = { u"a", u"b", u"c", u"", u" ", u"A", u"a ", u" a", u"a  b", u"a b", u"\t", u"}", u"{", u"x y", u"日本", u"\u3000", u"B", u"d", u"e", u"f" };
	long bad = 0, notMin = 0, hunks = 0; double worst = 0;
	for (int t = 0; t < count + big; ++t) {
		const bool large = t >= count; const int kinds = 2 + rnd(large ? 19 : 12), n = large ? 2000 + rnd(30000) : rnd(30);
		auto line = [&]() -> Text { Text s = words[rnd(kinds)]; if (large && rnd(3)) s += Text(1, char16_t(u'0' + rnd(10))) + Text(1, char16_t(u'0' + rnd(10))); return s; };
		std::vector<Text> A, B; for (int i = 0; i < n; ++i) A.push_back(line());
		if (rnd(4) == 0 && !large) for (int i = rnd(30); i > 0; --i) B.push_back(line());
		else { const int rate = 2 + rnd(large ? 200 : 12); for (auto& l : A) { const int r = rnd(rate * 3); if (r == 0) continue; if (r == 1) { B.push_back(line()); continue; } if (r == 2) B.push_back(line()); B.push_back(l); } }
		auto join = [&](const std::vector<Text>& v, bool last, bool cr) { Text s; for (size_t i = 0; i < v.size(); ++i) { s += v[i]; if (i + 1 < v.size() || last) s += cr ? u"\r\n" : u"\n"; } return s; };
		A = SplitDiffLines(join(A, rnd(4) != 0, rnd(2))); B = SplitDiffLines(join(B, rnd(4) != 0, rnd(2)));
		DiffOptions o; o.ignoreCase = rnd(4) == 0; o.ignoreAllSpace = rnd(5) == 0; o.ignoreSpaceChange = rnd(5) == 0; o.ignoreBlankLines = rnd(6) == 0;
		const auto t0 = std::chrono::steady_clock::now();
		const auto h = ComputeDiff(A, B, o);
		worst = std::max(worst, std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count()); hunks += long(h.size());
		// 塊の外は同じ行、塊は順番どおり
		size_t x = 0, y = 0; long edits = 0; bool ok = true;
		auto same = [&](size_t i, size_t j) { return norm(A[i], o) == norm(B[j], o); };
		auto blank = [&](const Text& l) { if (!(o.ignoreAllSpace || o.ignoreSpaceChange)) return l.empty(); for (char16_t c : l) if (!space(c)) return false; return true; };
		auto advance = [&](size_t x1, size_t y1) {
			if (!o.ignoreBlankLines) { for (; x < x1 && y < y1; ++x, ++y) if (!same(x, y)) return false; return x == x1 && y == y1; }
			while (x < x1 || y < y1) { if (x < x1 && y < y1 && same(x, y)) { ++x; ++y; } else if (x < x1 && blank(A[x])) ++x; else if (y < y1 && blank(B[y])) ++y; else return false; } return true; };
		for (const auto& k : h) {
			const size_t ax = k.mode == 'a' ? size_t(k.oldFrom) : size_t(k.oldFrom - 1), ay = k.mode == 'd' ? size_t(k.newFrom) : size_t(k.newFrom - 1);
			if (ax > A.size() || ay > B.size() || !advance(ax, ay)) { ok = false; break; }
			x = k.mode == 'a' ? ax : size_t(k.oldTo); y = k.mode == 'd' ? ay : size_t(k.newTo);
			if (x > A.size() || y > B.size() || x < ax || y < ay) { ok = false; break; }
			edits += long(x - ax) + long(y - ay);
		}
		if (ok) ok = advance(A.size(), B.size());
		if (!ok) { if (++bad <= 5) { printf("BAD seed %s case %d n=%zu/%zu i%d w%d b%d B%d:", argv[1], t, A.size(), B.size(), o.ignoreCase, o.ignoreAllSpace, o.ignoreSpaceChange, o.ignoreBlankLines); for (const auto& k : h) { const Text f = FormatDiffHunk(k); printf(" %s", std::string(f.begin(), f.end()).c_str()); } printf("\n"); } continue; }
		if (!large && !o.ignoreBlankLines) {
			std::vector<std::vector<int>> L(A.size() + 1, std::vector<int>(B.size() + 1));
			for (size_t i = A.size(); i-- > 0;) for (size_t j = B.size(); j-- > 0;) L[i][j] = same(i, j) ? L[i + 1][j + 1] + 1 : std::max(L[i + 1][j], L[i][j + 1]);
			const long best = long(A.size() + B.size()) - 2 * L[0][0];
			if (edits != best && ++notMin <= 5) printf("NOT-MINIMAL case %d edits %ld best %ld\n", t, edits, best);
		}
	}
	printf("終わり 種 %s 回数 %d+%d 塊 %ld 間違い %ld 最短でない %ld 一番長い 1 回 %.3f 秒\n", argc > 1 ? argv[1] : "1", count, big, hunks, bad, notMin, worst);
}
