// でたらめな文書のアウトライン解析（全部の種類）。使い方: outfuzz <作業> <文書の束> [始め] [飛ばす種類,…]。束 = [int32 文字数][UTF-16]…
#include "sakura_core/SakuraCore.h"
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <string>
#include <unistd.h>
#include <vector>
using namespace sakura::core; namespace fs = std::filesystem;
static char g_op[300] = ""; static void Die(int s) { char b[400]; const int n = std::snprintf(b, sizeof b, "NG 落ちた（シグナル %d）%s\n", s, g_op); ::write(1, b, size_t(n)); ::signal(s, SIG_DFL); ::raise(s); }
int main(int argc, char** a)
{
	const fs::path dir = fs::absolute(a[1]); fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1;
	if (!std::getenv("ASAN_OPTIONS")) for (int s : { SIGSEGV, SIGBUS, SIGABRT, SIGTRAP }) ::signal(s, Die);
	const std::string skip = argc > 4 ? std::string(",") + a[4] + "," : ","; const size_t from = argc > 3 ? size_t(std::atoi(a[3])) : 0;
	std::ifstream f(a[2], std::ios::binary); std::vector<std::u16string> docs; for (std::int32_t n; f.read(reinterpret_cast<char*>(&n), 4);) { std::u16string s(size_t(n), u' '); f.read(reinterpret_cast<char*>(s.data()), n * 2); docs.push_back(std::move(s)); }
	long items = 0, minus = 0, n = 0;
	for (size_t i = from; i < docs.size(); ++i) {
		auto d = Document::Create(); d->AppendWithoutUndo(Text(docs[i]));
		for (int type : { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 14, 15, 16 }) {
			if (skip.find("," + std::to_string(type) + ",") != std::string::npos) continue;
			std::snprintf(g_op, sizeof g_op, "文書 %zu 種類 %d", i, type); if (std::getenv("OUTFUZZ_LOG")) { std::ofstream(std::getenv("OUTFUZZ_LOG")) << i << " " << type << "\n"; }
			try { const auto o = d->AnalyzeOutline(OutlineType(type)); ++n; for (const auto& it : o.items) { ++items; if (it.depth < 0) ++minus; } } catch (const std::exception& e) { std::printf("NG 例外 %s：%s\n", e.what(), g_op); std::fflush(stdout); }
		}
	}
	std::printf("%zu 篇、%ld 回、項目 %ld、深さが負 %ld\n", docs.size() - from, n, items, minus); std::fflush(stdout); ::_exit(0);
}
