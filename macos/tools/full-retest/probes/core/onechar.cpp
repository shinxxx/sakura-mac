// 正規表現で 1 文字だけを探す：U+0021〜U+FFFF を全部（落ちる文字を探す）
#include "sakura_core/SakuraCore.h"
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <string>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>
using namespace sakura::core; namespace fs = std::filesystem;
int main(int argc, char** argv)
{
	const fs::path dir = argv[1]; fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1);
	if (!Startup()) return 1;
	const int from = int(std::strtol(argv[2], nullptr, 16)), to = int(std::strtol(argv[3], nullptr, 16)), mode = std::atoi(argv[4]);	// mode：0 普通 1 大小文字を区別 2 単語 4 二文字
	volatile int* cur = static_cast<int*>(::mmap(nullptr, 4096, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANON, -1, 0));
	int c = from, crash = 0, miss = 0; std::vector<int> bad;
	while (c <= to) {
		std::fflush(stdout); *cur = c; cur[1] = 0; const pid_t p = ::fork();
		if (p == 0) {
			for (int k = c; k <= to; ++k) {
				if (k >= 0xD800 && k < 0xE000) continue; if (k == 0x2028 || k == 0x2029 || k == 0x85 || k >= 0xFFFE) continue; *cur = k; Text key; if (k < 0x80 && !std::isalnum(k)) key += u'\\'; key += char16_t(k); if (mode & 4) key += char16_t(k);
				auto d = Document::Create(); Text t = u"xx "; t += char16_t(k); t += char16_t(k); t += u" yy\r\n"; d->AppendWithoutUndo(t);
				SearchOptions o; o.regularExpression = true; o.matchCase = mode & 1; o.wholeWord = mode & 2; const auto r = d->SearchNext(key, o, SearchView{}, false); if (r.status != SearchStatus::Found && !(mode & 2)) { ++cur[1]; if (cur[1] < 6) std::printf("見つからない U+%04X\n", unsigned(k)); std::fflush(stdout); }
			}
			::_exit(0);
		}
		int st = 0; ::waitpid(p, &st, 0); miss += cur[1]; if (!WIFSIGNALED(st)) break;
		{ const int b = *cur; bad.push_back(b); ++crash; c = b + 1; }
	}
	std::printf("mode %d：U+%04X〜U+%04X、落ちる文字 %d 個、見つからない %d 個：", mode, from, to, crash, miss); int shown = 0; for (int b : bad) { if (shown++ < 60) std::printf("U+%04X ", unsigned(b)); } std::puts(""); Shutdown(false); return 0;
}
