// アウトライン解析：とても長い語・行（固定長の配列があふれないか）と、ランダムな語の並び
#include "sakura_core/SakuraCore.h"
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <random>
#include <string>
#include <vector>
#include <sys/wait.h>
#include <unistd.h>
using namespace sakura::core; namespace fs = std::filesystem;
static std::mt19937 rng; static int R(int n) { return int(rng() % unsigned(n)); }
static std::string S(const Text& t) { std::string s; char16_t p = 0; int run = 0; auto fl = [&] { if (!run) return; if (p >= 0x20 && p < 0x7F) s += char(p); else { char b[16]; std::snprintf(b, sizeof b, "<%X>", unsigned(p)); s += b; } if (run > 3) s += "{" + std::to_string(run) + "}"; else for (int i = 1; i < run; ++i) s += char(p); run = 0; }; for (char16_t c : t) { if (c != p) fl(); p = c; ++run; } fl(); return s.substr(0, 160); }
int main(int argc, char** argv)
{
	const fs::path dir = argv[1]; fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1);
	if (!Startup()) return 1;
	const int types[] = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 14, 15, 16, 18 };
	std::vector<Text> docs;
	const Text pre[] = { u"", u"       ", u"        ", u"class ", u"class A::", u"namespace ", u"struct ", u"enum ", u"template<", u"int ", u"void f::", u"operator", u"function ", u"procedure ", u"package body ", u"create or replace function ", u"sub ", u"package ", u"def ", u"class ", u"Private Sub ", u"Public Function ", u"Property Get ", u"proc ", u"-module(", u"\\section{", u"\\chapter", u"<", u"<h1>", u"<h1 id=\"", u"</", u"<!--", u"<title>", u"<a name=\"", u"{\\bf ", u"* ", u".", u"..", u"■", u"第", u"1.", u"(1)", u"[", u"・", u"#define ", u"R\"", u"R\"abc(", u"\"", u"'", u"/*", u"//", u"interface ", u"extends ", u"A::B::", u"import ", u"IDENTIFICATION DIVISION", u"       PROCEDURE DIVISION" };
	const Text body[] = { Text(31, u'a'), Text(32, u'a'), Text(33, u'a'), Text(99, u'a'), Text(100, u'a'), Text(101, u'a'), Text(255, u'a'), Text(256, u'a'), Text(257, u'a'), Text(511, u'a'), Text(512, u'a'), Text(513, u'a'), Text(1023, u'a'), Text(1024, u'a'), Text(1025, u'a'), Text(3000, u'a'), Text(3000, u'漢'), Text(3000, u' '), Text(3000, u':'), Text(3000, u'{'), Text(3000, u'<'), Text(3000, u'.'), Text(3000, u'\t'), Text(3000, u'1') };
	const Text post[] = { u"\r\n", u"(int a)\r\n{\r\n}\r\n", u" {\r\n", u">\r\nx</h1>\r\n", u"}\r\n", u" is\r\nbegin\r\nend;\r\n", u":\r\n  pass\r\n", u"", u"();\r\n" };
	for (const auto& a : pre) for (const auto& b : body) for (const auto& c : post) docs.push_back(a + b + c);
	int ng = 0; const int from = argc > 2 ? std::atoi(argv[2]) : 0, step = argc > 3 ? std::atoi(argv[3]) : 1;
	for (const int type : types) {
		size_t i = size_t(from); int shown = 0;
		while (i < docs.size()) {
			std::fflush(stdout); int fd[2]; if (::pipe(fd)) return 1; const pid_t p = ::fork();
			if (p == 0) { ::close(fd[0]); if (shown) ::freopen("/dev/null", "w", stderr); for (size_t k = i; k < docs.size(); k += size_t(step)) { ::write(fd[1], &k, sizeof k); auto d = Document::Create(); d->AppendWithoutUndo(docs[k]); d->AnalyzeOutline(OutlineType(type)); } ::_exit(0); }
			::close(fd[1]); size_t k = i, last = i; while (::read(fd[0], &k, sizeof k) == sizeof k) last = k; ::close(fd[0]); int st = 0; ::waitpid(p, &st, 0);
			if (WIFEXITED(st) && WEXITSTATUS(st) == 0) break;
			++ng; if (shown++ < 3) std::printf("解析方法 %d 落ちる（signal %d）：%s\n", type, WIFSIGNALED(st) ? WTERMSIG(st) : -WEXITSTATUS(st), S(docs[last]).c_str()); if (shown > 60) { std::printf("  （多すぎるので次の種類へ）\n"); break; } i = last + size_t(step);
		}
		if (shown) std::printf("解析方法 %d：%d 件\n", type, shown);
	}
	std::printf("%zu 文书 × %zu 种，NG %d\n", docs.size(), sizeof types / sizeof types[0], ng); Shutdown(false); return 0;
}
