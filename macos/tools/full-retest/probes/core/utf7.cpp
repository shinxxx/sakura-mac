// UTF-7 で保存すると落ちる条件
#include "sakura_core/SakuraCore.h"
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>
#include <sys/wait.h>
#include <unistd.h>
using namespace sakura::core; namespace fs = std::filesystem;
int main(int, char** argv)
{
	const fs::path dir = fs::absolute(argv[1]); fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1;
	const std::pair<const char*, Text> ts[] = { { "空の文書", u"" }, { "改行だけ", u"\r\n" }, { "abc", u"abc" }, { "abc 改行", u"abc\r\n" }, { "日本語", u"日本語\r\n" }, { "+ で始まる", u"+abc\r\n" }, { "+ だけ", u"+" }, { "+ で終わる", u"abc+" }, { "絵文字", u"\U0001F600" } };
	for (int code : { 0, 1, 2, 3, 4, 5, 6, 7, 8, 936, 1252, 12000, 65000 }) for (int bom = 0; bom < 2; ++bom) for (const auto& [n, t] : ts) for (int how = 0; how < 3; ++how) {
		std::fflush(stdout); const pid_t p = ::fork();
		if (p == 0) {
			std::freopen("/dev/null", "w", stderr); auto d = Document::Create(); const std::string o = (dir / "o.txt").string(); const Text op(o.begin(), o.end()); SaveOptions so; so.encoding = code; so.bom = bom;
			if (how == 0) d->AppendWithoutUndo(t); else if (how == 1) d->Insert({ 0, 0 }, t); else { d->Insert({ 0, 0 }, u"zzz"); d->Delete({ { 0, 0 }, { 0, 3 } }); d->Insert({ 0, 0 }, t); }
			const auto r = d->SaveAs(op, so); ::_exit(r == Result::Ok ? 0 : 20 + int(r));
		}
		int st = 0; ::waitpid(p, &st, 0); if (!WIFEXITED(st)) std::printf("文字コード %d BOM %d %s（作り方 %d）：落ちる（シグナル %d）\n", code, bom, n, how, WTERMSIG(st)); else if (WEXITSTATUS(st)) std::printf("文字コード %d BOM %d %s（作り方 %d）：保存できない %d\n", code, bom, n, how, WEXITSTATUS(st) - 20);
	}
	std::puts("おわり"); std::fflush(stdout); ::_exit(0);
}
