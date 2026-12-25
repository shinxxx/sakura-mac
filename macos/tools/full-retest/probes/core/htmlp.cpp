// HTML のアウトライン解析：一番外側に <p> が 2 つ以上ある文書（nDepth が -1 になる）
#include "sakura_core/SakuraCore.h"
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <random>
#include <string>
#include <unistd.h>
#include <vector>
using namespace sakura::core; namespace fs = std::filesystem;
static char g_op[300] = ""; static void Die(int s) { char b[400]; const int n = std::snprintf(b, sizeof b, "NG 落ちた（シグナル %d）%s\n", s, g_op); ::write(1, b, size_t(n)); ::signal(s, SIG_DFL); ::raise(s); }
int main(int argc, char** a)
{
	const fs::path dir = fs::absolute(a[1]); fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1; 
	if (!std::getenv("ASAN_OPTIONS")) for (int s : { SIGSEGV, SIGBUS, SIGABRT, SIGTRAP }) ::signal(s, Die);
	const int shape = argc > 2 ? std::atoi(a[2]) : 0, times = argc > 3 ? std::atoi(a[3]) : 1, seed = argc > 4 ? std::atoi(a[4]) : 0; std::mt19937 r(unsigned(seed + 1));
	const std::vector<std::u16string> docs = { u"<p>a</p>\n<p>b</p>\n", u"<h1>t</h1>\n<p>a</p>\n<p>b</p>\n<h2>u</h2>\n<p>c</p>\n", u"<html>\n<body>\n<p>a</p>\n<p>b</p>\n</body>\n</html>\n", u"<div>\n<p>a</p>\n<p>b</p>\n</div>\n<p>c</p>\n<p>d</p>\n", u"<p>a\n<p>b\n<p>c\n", u"<p>a</p>\n<div>b</div>\n", u"<p>a</p>\n\n<ul><li>b</li></ul>\n<p>c</p>\n" };
	std::vector<std::unique_ptr<Document>> keep; std::vector<void*> junk; long minus = 0, items = 0;
	for (int t = 0; t < times; ++t) {
		for (int k = 0; k < 40; ++k) { const size_t z = 16 + r() % 240; void* p = ::malloc(z); ::memset(p, int(r() % 256), z); junk.push_back(p); } while (junk.size() > 400) { const size_t i = r() % junk.size(); ::free(junk[i]); junk[i] = junk.back(); junk.pop_back(); }
		auto d = Document::Create(); d->AppendWithoutUndo(Text(docs[size_t(shape)])); std::snprintf(g_op, sizeof g_op, "文書 %d、%d 回目", shape, t + 1);
		const auto o = d->AnalyzeOutline(OutlineType(std::getenv("HTMLP_TYPE") ? std::atoi(std::getenv("HTMLP_TYPE")) : 10)); for (const auto& i : o.items) { ++items; if (i.depth < 0) ++minus; }
	}
	std::printf("文書 %d：%d 回、項目 %ld、深さが負 %ld\n", shape, times, items, minus); std::fflush(stdout); ::_exit(0);
}
