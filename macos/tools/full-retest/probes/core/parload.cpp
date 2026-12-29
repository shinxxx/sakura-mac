// ファイルを、いくつかのスレッドに分けて開いた結果・保存した結果が、分けないときと同じか（1.0.2 の PR 177）。
// 改行（CR・LF・CRLF・LFCR・NEL・LS・PS）と、何バイトにもなる文字が、分け目にちょうど当たるように、小さいデータをでたらめに作る。
// 使い方：parload <作業フォルダー> <最初の種> <件数> <秒>
#include "sakura_core/SakuraCore.h"
#include "../../../../core/api/Parallel.h"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <random>
#include <string>
#include <unistd.h>
#include <vector>
using namespace sakura::core;
namespace fs = std::filesystem;
static Text T(const std::string& s) { return Text(s.begin(), s.end()); }
static std::string bytes(const fs::path& p) { std::ifstream f(p, std::ios::binary); return std::string(std::istreambuf_iterator<char>(f), {}); }
static std::string utf8(char32_t c) { std::string r; if (c < 0x80) r += char(c); else if (c < 0x800) { r += char(0xC0 | c >> 6); r += char(0x80 | (c & 63)); } else if (c < 0x10000) { r += char(0xE0 | c >> 12); r += char(0x80 | (c >> 6 & 63)); r += char(0x80 | (c & 63)); } else { r += char(0xF0 | c >> 18); r += char(0x80 | (c >> 12 & 63)); r += char(0x80 | (c >> 6 & 63)); r += char(0x80 | (c & 63)); } return r; }
static std::string utf16(char32_t c, bool be) { std::string r; auto put = [&](unsigned v) { if (be) { r += char(v >> 8); r += char(v); } else { r += char(v); r += char(v >> 8); } }; if (c >= 0x10000) { c -= 0x10000; put(0xD800 | c >> 10); put(0xDC00 | (c & 0x3FF)); } else put(c); return r; }
int main(int argc, char** argv)
{
	const fs::path dir = fs::absolute(argv[1]); const int s0 = std::atoi(argv[2]), n = std::atoi(argv[3]); const double sec = std::atof(argv[4]);
	fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1;
	const auto t0 = std::chrono::steady_clock::now(); int done = 0, bad = 0, split = 0, saved = 0; const int cores = int(std::thread::hardware_concurrency());
	const std::vector<char32_t> chars = { U'a', U'b', U' ', U'\t', U'あ', U'漢', U'ｱ', U'é', U'😀', U'𠮷', 0x3000, 0x0B, 0x0C, 0x00, U'\\', 0x7E }, eols = { U'\r', U'\n', 0x85, 0x2028, 0x2029 };
	for (int seed = s0; seed < s0 + n; ++seed) {
		if (std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count() > sec) break;
		std::ofstream(dir / ("cur" + std::to_string(s0))) << seed; std::mt19937 g(seed);
		const int kind = int(g() % 6), len = 1 + int(g() % (g() % 3 ? 300 : 20000)), eolRate = 1 + int(g() % 12), ascii = int(g() % 3); const bool ext = g() % 2;
		std::u32string t; while (int(t.size()) < len) { if (g() % eolRate == 0) { const int k = int(g() % 7); if (k == 0) t += U"\r\n"; else if (k == 1) t += U"\n\r"; else t += eols[g() % eols.size()]; } else t += chars[ascii ? g() % 4 : g() % chars.size()]; }
		std::string b; if (kind == 1) b = "\xEF\xBB\xBF"; if (kind == 2) b = "\xFF\xFE"; if (kind == 3) b = "\xFE\xFF";
		for (char32_t c : t) { if (kind <= 1) b += utf8(c); else if (kind <= 3) b += utf16(c, kind == 3); else { static const std::vector<std::string> sj = { "a", "b", " ", "\x82\xA0", "\x8A\xBF", "\xB1", "\x95\x5C", "\x83\x5C", "\x81\x5C" }, eu = { "a", "b", " ", "\xA4\xA2", "\xB4\xC1", "\x8E\xB1", "\x8F\xB0\xA1" }; const auto& v = kind == 4 ? sj : eu; if (c == U'\r' || c == U'\n') b += char(c); else b += v[c % v.size()]; } }
		if (g() % 12 == 0) for (int i = 0; i < 5 && !b.empty(); ++i) b[g() % b.size()] = char(g());	// こわれたファイル
		const fs::path f = dir / "in.txt"; std::ofstream(f, std::ios::binary) << b;
		SetCommonSetting(u"Common", u"bEnableExtEol", ext ? u"1" : u"0");
		OpenOptions o; o.useHistory = false; static const int codes[] = { 4, 4, 3, 6, 0, 2 }; o.encoding = g() % 3 ? codes[kind] : encoding::AutoDetect;	// 自動判別もときどき
		g_parallelRule.minSize = 1; g_parallelRule.threads = 1; auto a = Document::Create(); const auto ra = a->Open(T(f.native()), o);
		for (int threads : { 2, 3, cores }) {
			g_parallelRule.threads = threads; auto c = Document::Create(); const auto rc = c->Open(T(f.native()), o); if (g_parallelRule.openedParts > 1) ++split;
			std::string why; if (ra != rc) why = "結果が違う"; else if (a->LineCount() != c->LineCount()) why = "行の数が違う " + std::to_string(a->LineCount()) + "・" + std::to_string(c->LineCount());
			else { for (int i = 0; i < a->LineCount() && why.empty(); ++i) { if (a->GetLine(i, true) != c->GetLine(i, true)) why = std::to_string(i + 1) + " 行目の文字が違う"; else if (a->GetLineEol(i) != c->GetLineEol(i)) why = std::to_string(i + 1) + " 行目の改行が違う"; } }
			if (why.empty() && a->GetNewLineEol() != c->GetNewLineEol()) why = "入力改行コードが違う";
			if (why.empty() && int(ra) == 0) { SaveOptions so; const fs::path p1 = dir / "o1.txt", p2 = dir / "o2.txt"; g_parallelRule.threads = 1; const auto s1 = a->SaveAs(T(p1.native()), so); g_parallelRule.threads = threads; const auto s2 = c->SaveAs(T(p2.native()), so); if (g_parallelRule.savedBlocks > 1) ++saved; if (s1 != s2 || bytes(p1) != bytes(p2)) why = "保存した中身が違う"; }
			if (!why.empty()) { ++bad; if (bad <= 10) std::printf("NG 種 %d スレッド %d 種類 %d 拡張改行 %d 長さ %zu：%s\n", seed, threads, kind, int(ext), b.size(), why.c_str()); break; }
		}
		++done;
	}
	std::printf("%d 件、分けて開いた %d 回・分けて保存した %d 回、違った %d 件\n", done, split, saved, bad); std::fflush(stdout); ::_exit(bad ? 3 : 0);
}
