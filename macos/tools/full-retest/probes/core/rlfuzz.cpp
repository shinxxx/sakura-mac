// App が実際に使う置換（ReplaceNextLayout・ReplaceAllLayout・ReplaceAll（貼り付けなし））をでたらめな文書・選択・条件で動かす
// 使い方: rlfuzz-asan <作業フォルダー> <最初の種> <件数> <秒>
#include "sakura_core/SakuraCore.h"
#include <chrono>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <random>
#include <string>
#include <unistd.h>
using namespace sakura::core; namespace fs = std::filesystem;
static std::mt19937 g; static int R(int n) { return n <= 0 ? 0 : int(g() % unsigned(n)); }
static unsigned g_seed = 0; static int g_bad = 0; static char g_desc[900];
static void Die(int s) { char b[1100]; const int n = std::snprintf(b, sizeof b, "NG 落ちた seed=%u %s\n", g_seed, g_desc); ::write(1, b, size_t(n)); ::signal(s, SIG_DFL); ::raise(s); }
static std::string S(const Text& t) { std::string s; char b[16]; for (char16_t c : t) { if (c == '\r') s += "\\r"; else if (c == '\n') s += "\\n"; else if (c == '\t') s += "\\t"; else if (c >= 0x20 && c < 0x7F) s += char(c); else { std::snprintf(b, sizeof b, "<%04X>", unsigned(c)); s += b; } if (s.size() > 240) { s += "…"; break; } } return s; }
static void Bad(const std::string& s) { ++g_bad; if (g_bad < 40) std::printf("NG seed=%u %s：%s\n", g_seed, g_desc, s.c_str()); }
static const std::vector<Text> W = { u"a", u"b", u"abc", u"ABC", u" ", u"  ", u"\t", u"あ", u"漢字", u"ｱ", u"が", u"\U0001F600", u"\U00020BB7", u"0123456789", u"，", u"。", u"（", u"-", u"word word", u"x" };
static Text Line(int max) { Text s; for (int i = R(max); i > 0; --i) s += W[size_t(R(int(W.size())))]; return s; }
static bool g_nl = false;	// NL=1：改行を含む検索文字列（正規表現でない。マクロからだけ）と \r だけの改行も使う
static Text Doc() { Text s; const int kind = R(3); for (int i = R(9); i >= 0; --i) { s += Line(R(4) ? 6 : 40); if (i || R(3) == 0) s += kind == 0 ? u"\r\n" : kind == 1 ? u"\n" : (R(2) ? u"\r\n" : R(2) || !g_nl ? u"\n" : u"\r"); } return s; }
static std::string Dump(Document& d) { std::string s; char b[80]; for (int i = 0; i < d.LayoutLineCount(); ++i) { const auto l = d.GetLayoutLine(i); std::snprintf(b, sizeof b, "%d:%d+%d/%d ", l.start.line, l.start.column, l.length, l.indent); s += b; } return s; }
int main(int argc, char** argv)
{
	const fs::path dir = fs::absolute(argv[1]); fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1;
	for (int s : { SIGSEGV, SIGBUS, SIGABRT, SIGTRAP, SIGILL, SIGFPE }) ::signal(s, Die);
	g_nl = std::getenv("NL") != nullptr; const unsigned from = unsigned(std::atoi(argv[2])), count = unsigned(std::atoi(argv[3])); const int maxSec = std::atoi(argv[4]);
	const auto t0 = std::chrono::steady_clock::now(); long cases = 0, endless = 0;
	static const std::vector<Text> RE = { u"a", u"[a-c]", u"\\w+", u"b*", u"$", u"^", u".*", u".+", u"\\s", u"\\s+", u"\\r\\n", u"\\n", u"[\\r\\n]+", u"a$", u"^a", u"(a)(b)?", u"あ|漢", u"\\t", u"(?<=a)b", u"\\R", u".", u"x\\r?\\n" };
	static const std::vector<Text> LIT = { u"a", u"b", u"abc", u"あ", u"漢字", u" ", u"\t", u"word", u"が", u"\U0001F600", u"0", u"x\r\n", u"\n", u"a\n" };
	static const std::vector<Text> REP = { u"", u"X", u"a", u"aa", u"\r\n", u"X\r\nY", u"\n", u"あああ", u"\\n", u"$&$&", u"$1", u"\t", u"abc abc abc abc abc abc abc abc abc abc abc abc" };
	for (unsigned s = from; s < from + count; ++s) {
		if (std::chrono::steady_clock::now() - t0 > std::chrono::seconds(maxSec)) break;
		std::ofstream(dir / ("cur" + std::to_string(from))) << s;	// 途中で落ちたとき、core.sh loop が続きから始める
		g.seed(s); g_seed = s; ++cases; const Text text = Doc(); auto d = Document::Create(); d->AppendWithoutUndo(text); const int wrap = R(3) ? 0 : 10 + R(30); if (wrap) d->SetWrap(WrapMethod::SettingWidth, wrap);
		ReplaceOptions o; o.search.regularExpression = R(2); o.search.matchCase = R(2); o.search.wholeWord = !o.search.regularExpression && R(4) == 0; o.target = ReplaceTarget(R(4)); const int how = R(3);	// 0=1 つ置換 1=すべて（レイアウト） 2=すべて（速いほう）
		o.paste = how != 2 && R(2); o.consecutiveAll = R(2); o.searchAll = R(2); o.selectedArea = R(2); int calls = 0; o.progress = [&](std::int32_t, std::int32_t, std::int32_t) { return ++calls < 60; };
		const Text key = o.search.regularExpression ? RE[size_t(R(int(RE.size())))] : LIT[size_t(R(int(LIT.size()) - (g_nl ? 0 : 3)))], rep = REP[size_t(R(int(REP.size())))]; const auto clip = ClipboardKind(o.paste ? R(3) : 0);
		const auto P = [&] { const int l = R(d->LineCount() + 1); return Position{ l, l < d->LineCount() ? R(int(d->GetLine(l).size()) + 1) : 0 }; };
		ReplaceLayoutView v; const Position c = P(); v.caret = d->LogicToLayout(c); v.caretLogic = c; v.selected = R(2);
		if (v.selected) { v.box = R(2); auto a = d->LogicToLayout(P()), b = d->LogicToLayout(P()); if (v.box) { v.selectFrom = { std::min(a.line, b.line), std::min(a.x, b.x) }; v.selectTo = { std::max(a.line, b.line), std::max(a.x, b.x) }; if (R(3) == 0) v.selectTo.x += R(200); } else { if (b.line < a.line || (b.line == a.line && b.x < a.x)) std::swap(a, b); v.selectFrom = a; v.selectTo = b; } v.caret = v.selectTo; }
		std::snprintf(g_desc, sizeof g_desc, "how=%d re=%d case=%d word=%d target=%d paste=%d clip=%d cons=%d area=%d sel=%d box=%d wrap=%d 从%d,%d到%d,%d key=[%s] rep=[%s] text=[%s]", how, o.search.regularExpression, o.search.matchCase, o.search.wholeWord, int(o.target), o.paste, int(clip), o.consecutiveAll, o.selectedArea, v.selected, v.box, wrap, v.selectFrom.line, v.selectFrom.x, v.selectTo.line, v.selectTo.x, S(key).c_str(), S(rep).c_str(), S(text).c_str());
		if (how == 0) { for (int i = 1 + R(4); i > 0; --i) { const auto r = d->ReplaceNextLayout(key, rep, o, v, clip); v = r.view; if (r.status != SearchStatus::Found && r.status != SearchStatus::Wrapped) break; } }
		else if (how == 1) { const auto r = d->ReplaceAllLayout(key, rep, o, v, clip); if (r.canceled) ++endless; }
		else { SearchView sv; sv.caret = c; o.selectedArea = false; const auto r = d->ReplaceAll(key, rep, o, sv); if (r.canceled) ++endless; }
		const Text a = d->GetText(); const std::string da = Dump(*d);
		{ auto e = Document::Create(); e->AppendWithoutUndo(a); if (wrap) e->SetWrap(WrapMethod::SettingWidth, wrap); if (Dump(*e) != da) Bad("折り返しが作り直したものと違う"); if (e->GetText() != a || e->LineCount() != d->LineCount()) Bad("行の分け方が違う"); }
		int u = 0; while (d->CanUndo() && u++ < 3000) d->Undo(); if (d->GetText() != text) Bad("取り消しても元に戻らない → " + S(d->GetText()));
		int q = 0; while (d->CanRedo() && q++ < 3000) d->Redo(); if (d->GetText() != a) Bad("やり直しが違う " + S(a) + " → " + S(d->GetText()));
	}
	std::printf("%ld 件（途中で止めた %ld）、NG %d\n", cases, endless, g_bad); std::fflush(stdout); ::_exit(g_bad ? 3 : 0);
}
