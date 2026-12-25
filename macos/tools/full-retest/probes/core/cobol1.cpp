// COBOL のアウトライン解析：ラベル行の長さごとに落ちるか
#include "sakura_core/SakuraCore.h"
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <string>
#include <sys/wait.h>
#include <unistd.h>
using namespace sakura::core; namespace fs = std::filesystem;
int main(int, char** a)
{
	const fs::path dir = fs::absolute(a[1]); fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1);
	const auto run = [&](const char* what, const std::u16string& t) {
		std::fflush(stdout); const pid_t p = ::fork();
		if (p == 0) { std::freopen("/dev/null", "w", stderr); if (!Startup()) ::_exit(9); auto d = Document::Create(); d->AppendWithoutUndo(Text(t)); const auto r = d->AnalyzeOutline(OutlineType(5)); std::printf("%s：落ちない、項目 %d\n", what, int(r.items.size())); std::fflush(stdout); ::_exit(0); }
		int st = 0; ::waitpid(p, &st, 0); if (WIFSIGNALED(st)) std::printf("%s：落ちた（シグナル %d）\n", what, WTERMSIG(st)); else if (WEXITSTATUS(st)) std::printf("%s：終了コード %d\n", what, WEXITSTATUS(st));
	};
	for (int n : { 80, 500, 900, 990, 1000, 1005, 1008, 1010, 1015, 1020, 1023, 1024, 1025, 1040, 1100, 2000, 5000, 20000, 100000 }) {
		char w[100]; std::snprintf(w, sizeof w, "DIVISION あり・ラベル行 %d 字", n);
		run(w, u"000100 IDENTIFICATION DIVISION.\n000200 " + std::u16string(size_t(n), u'A') + u"\n");
		std::snprintf(w, sizeof w, "ふつうの文章の行 %d 字", n);
		run(w, u"これは普通の文章です。" + std::u16string(size_t(n), u'字') + u"\n");
	}
	::_exit(0);
}
