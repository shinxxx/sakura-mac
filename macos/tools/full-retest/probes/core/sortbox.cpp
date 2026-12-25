// 矩形選択でのソート（選択行の昇順・降順ソート）：最後の行が選択に入るとき
#include "sakura_core/SakuraCore.h"
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <string>
#include <sys/wait.h>
#include <unistd.h>
using namespace sakura::core; namespace fs = std::filesystem;
static std::string S(const Text& t) { std::string s; for (char16_t c : t) { if (c == u'\r') s += "\\r"; else if (c == u'\n') s += "\\n"; else if (c < 0x80) s += char(c); else s += "?"; } return s; }
int main(int argc, char** argv)
{
	const fs::path dir = argv[1]; fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1;
	const Text docs[] = { u"bb\r\n\r\naa", u"bb\r\n\r\naa\r\n", u"\r\nb", u"b\n\n\na" };
	for (const auto& t : docs) for (int asc = 1; asc >= 0; --asc) {
		const int n = Document::Create()->LayoutLineCount(); (void)n; auto q = Document::Create(); q->AppendWithoutUndo(t); const int lines = q->LayoutLineCount();
		for (int bottom = lines - 1; bottom <= lines + 1; ++bottom) {
			std::fflush(stdout); const pid_t p = ::fork(); if (p) { int st = 0; ::waitpid(p, &st, 0); if (WIFSIGNALED(st)) std::printf("      → 落ちる signal %d\n", WTERMSIG(st)); continue; }
			auto d = Document::Create(); d->AppendWithoutUndo(t); BoxRange b; b.top = 0; b.bottom = bottom; b.left = 0; b.right = 40; const auto r = d->SortBoxLines(b, asc); const auto now = d->GetText();
			std::printf("%s（排版行 %d）%s 矩形 0〜%d 行：結果 %d %s｜行 %d 排版行 %d", S(t).c_str(), lines, asc ? "昇順" : "降順", bottom, int(r.has_value()), S(now).c_str(), d->LineCount(), d->LayoutLineCount());
			d->Undo(); std::printf("｜撤销 %s 行 %d 排版行 %d", d->GetText() == t ? "OK" : S(d->GetText()).c_str(), d->LineCount(), d->LayoutLineCount()); d->Redo(); std::printf("｜やり直し %s", d->GetText() == now ? "OK" : S(d->GetText()).c_str());
			std::fflush(stdout); const auto e = d->EndPosition(); d->Insert(e, u"Z"); std::printf("｜最後に Z → %s 行 %d 排版行 %d", S(d->GetText()).c_str(), d->LineCount(), d->LayoutLineCount()); std::fflush(stdout); d->Undo(); d->LogicToLayout(d->EndPosition()); d->Delete({ { 0, 0 }, d->EndPosition() }); std::printf("｜全部削除 行 %d 排版行 %d\n", d->LineCount(), d->LayoutLineCount()); std::fflush(stdout); ::_exit(0);
		}
	}
	Shutdown(false); return 0;
}
