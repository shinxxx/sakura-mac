// 折り返さないときの最大幅が狂う、いちばん短い手順を探す
#include "sakura_core/SakuraCore.h"
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <map>
#include <random>
#include <string>
#include <vector>
using namespace sakura::core; namespace fs = std::filesystem;
static std::mt19937 rng; static int R(int n) { return n <= 0 ? 0 : int(rng() % unsigned(n)); }
static int Real(Document& d)
{
	const Text t = d.DebugDumpLayout(); int max = 0, v = 0, last = 0; bool num = false; const size_t end = t.rfind(u"lines ");
	for (size_t i = 0; i < t.size() && i < end; ++i) { if (t[i] >= u'0' && t[i] <= u'9') { v = num ? v * 10 + (t[i] - u'0') : t[i] - u'0'; num = true; } else { if (num) last = v; num = false; if (t[i] == u'\n') { max = std::max(max, last); last = 0; } } }
	return max;
}
static std::string S(const Text& t) { std::string s; int run = 0; char16_t p = 0; auto fl = [&] { if (!run) return; if (p == '\r') s += "\\r"; else if (p == '\n') s += "\\n"; else if (p == '\t') s += "\\t"; else { s += char(p); if (run > 1) s += "*" + std::to_string(run); s += ' '; } run = 0; }; for (char16_t c : t) { if (c != p) fl(); p = c; ++run; if (c == '\r' || c == '\n') fl(); } fl(); return s; }
int main(int argc, char** argv)
{
	const fs::path dir = argv[1]; fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1);
	if (!Startup()) return 1;
	const int sec = std::atoi(argv[2]); const auto t0 = std::chrono::steady_clock::now(); std::map<std::string, std::string> best; long runs = 0, ng = 0;
	for (unsigned seed = 1; std::chrono::steady_clock::now() - t0 < std::chrono::seconds(sec); ++seed) {
		rng.seed(seed); ++runs; auto d = Document::Create(); d->SetWrap(WrapMethod::None, 80);
		Text t; const int n = 1 + R(4); for (int i = 0; i < n; ++i) { t += Text(size_t(R(3) ? R(12) : 0), u'a' + R(3)); if (i < n - 1 || R(2)) t += u"\r\n"; }
		d->AppendWithoutUndo(t); std::string log = "文书 " + S(t); std::string kinds;
		for (int i = 0; i < 4; ++i) {
			char b[300] = ""; const int op = R(8); const int ln = R(d->LineCount()); const int lc = R(d->LineLength(ln) + 1);
			if (op == 0) { const Text x = R(2) ? Text(size_t(1 + R(15)), u'x') : Text(u"\r\n"); std::snprintf(b, sizeof b, "插入 %d:%d %s", ln, lc, S(x).c_str()); d->Insert({ ln, lc }, x); kinds += "插入 "; }
			else if (op == 1) { Range r{ { ln, lc }, {} }; r.to.line = std::min(d->LineCount() - 1, ln + R(3)); r.to.column = R(d->LineLength(r.to.line) + 1); if (r.to < r.from) std::swap(r.from, r.to); std::snprintf(b, sizeof b, "删除 %d:%d-%d:%d", r.from.line, r.from.column, r.to.line, r.to.column); d->Delete(r); kinds += "删除 "; }
			else if (op == 2 || op == 3) { static const char16_t* k[] = { u"\\r\\n", u"\\n", u"a", u"^", u"$", u"[ab]+", u"^\\r\\n" }; static const char16_t* p[] = { u"", u"yy", u"yyyyyyyyyyyyyyyy", u"\\r\\n", u"$&$&" }; const Text kk = k[R(7)], pp = p[R(5)]; ReplaceOptions o; o.search.regularExpression = true; o.target = ReplaceTarget(R(4)); o.consecutiveAll = R(2); int calls = 0; o.progress = [&](std::int32_t, std::int32_t, std::int32_t) { return ++calls < 100; }; SearchView v; std::snprintf(b, sizeof b, "すべて置換 %s → %s target=%d 重复=%d", S(kk).c_str(), S(pp).c_str(), int(o.target), o.consecutiveAll); d->ReplaceAll(kk, pp, o, v); kinds += "全替换 "; }
			else if (op == 4 && d->CanUndo()) { std::snprintf(b, sizeof b, "撤销"); d->Undo(); kinds += "撤销 "; }
			else if (op == 5 && d->CanRedo()) { std::snprintf(b, sizeof b, "重做"); d->Redo(); kinds += "重做 "; }
			else if (op == 6) { std::snprintf(b, sizeof b, "行の二重化 %d", ln); d->DuplicateLayoutLine({ ln, 0 }); kinds += "二重化 "; }
			else if (op == 7) { std::snprintf(b, sizeof b, "行削除 %d", ln); d->DeleteLayoutLine(ln, 0); kinds += "行削除 "; }
			else continue;
			log += std::string(" | ") + b;
			const int w = d->LayoutWidth(), r = Real(*d);
			if (w != r) { ++ng; log += "\n      最大宽度 " + std::to_string(w) + "，实际 " + std::to_string(r) + "；现在 " + S(d->GetText()); auto& e = best[kinds]; if (e.empty() || log.size() < e.size()) e = log; break; }
		}
	}
	std::printf("%ld 次，NG %ld\n", runs, ng); int k = 0;
	std::vector<std::pair<size_t, std::string>> v; for (auto& [a, b] : best) v.push_back({ a.size(), a + "：" + b }); std::sort(v.begin(), v.end());
	for (auto& x : v) { if (k++ >= 14) break; std::printf("  %s\n", x.second.c_str()); }
	Shutdown(false); return 0;
}
