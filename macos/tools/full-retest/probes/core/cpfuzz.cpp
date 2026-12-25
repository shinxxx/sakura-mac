// 全部のコードページ：でたらめなバイトの読み込み → 保存（落ちないか、正しい文字が往復するか）
#include "sakura_core/SakuraCore.h"
#include <chrono>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <map>
#include <random>
#include <sstream>
#include <string>
#include <unistd.h>
using namespace sakura::core; namespace fs = std::filesystem;
static int g_code = 0; static unsigned g_seed = 0;
static void Die(int s) { char b[200]; const int n = std::snprintf(b, sizeof b, "落ちた code=%d seed=%u\n", g_code, g_seed); ::write(1, b, size_t(n)); ::signal(s, SIG_DFL); ::raise(s); }
int main(int, char** a)
{
	const fs::path dir = fs::absolute(a[1]); fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1; for (int s : { SIGSEGV, SIGBUS, SIGABRT, SIGTRAP }) ::signal(s, Die);
	const auto T = [](const fs::path& p) { const auto s = p.string(); return Text(s.begin(), s.end()); }; std::vector<int> codes; for (const auto& c : CodePageChoices()) codes.push_back(c.code); for (const auto& c : EncodingChoices()) codes.push_back(c.code);
	std::mt19937 g(unsigned(std::atoi(a[2]))); const int maxSec = std::atoi(a[3]); const auto t0 = std::chrono::steady_clock::now(); long n = 0; std::map<std::string, int> kinds; std::map<int, int> cannotOpen, opened, asciiBad;
	for (unsigned s = 0; std::chrono::steady_clock::now() - t0 < std::chrono::seconds(maxSec); ++s) for (int code : codes) {
		g_code = code; g_seed = s; std::string b; const int mode = int(g() % 4), len = int(g() % (s % 7 == 0 ? 40000 : 30)); if (code == 12000 || code == 12001) if (len < 3) continue;
		if (mode == 0) for (int i = 0; i < len; ++i) b += "abc 123\r\n"[g() % 9]; else for (int i = 0; i < len; ++i) b += char(mode == 1 ? g() % 256 : mode == 2 ? 0x80 + g() % 128 : 0x20 + g() % 0x60);
		std::ofstream(dir / "in.txt", std::ios::binary | std::ios::trunc) << b; auto d = Document::Create(); OpenOptions o; o.encoding = code; o.useHistory = false; const auto r = d->Open(T(dir / "in.txt"), o); ++n;
		if (r != Result::Ok && r != Result::LostSome) { ++cannotOpen[code]; continue; } ++opened[code]; if (d->GetText().empty()) continue;
		fs::remove(dir / "out.txt"); const auto q = d->SaveAs(T(dir / "out.txt")); if (q != Result::Ok && q != Result::LostSome) { ++kinds["保存できない " + std::to_string(code)]; continue; }
		if (mode == 0 && !(code >= 12000 && code <= 12001) && code != 3 && code != 6) { std::ostringstream x; x << std::ifstream(dir / "out.txt", std::ios::binary).rdbuf(); if (x.str() != b) ++asciiBad[code]; }
	}
	std::printf("%zu 種、%ld 件\n", codes.size(), n); std::string l; for (const auto& [c, k] : cannotOpen) if (!opened.count(c)) l += std::to_string(c) + " "; std::printf("一度も開けない：%s\n", l.c_str()); l.clear(); for (const auto& [c, k] : asciiBad) l += std::to_string(c) + "(" + std::to_string(k) + ") "; std::printf("英数字だけのファイルが変わる：%s\n", l.c_str()); for (const auto& [k, v] : kinds) std::printf("%s × %d\n", k.c_str(), v); std::fflush(stdout); ::_exit(0);
}
