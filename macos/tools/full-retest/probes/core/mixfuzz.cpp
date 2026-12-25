// 編集以外の小さな機能（差分・マクロの解析・印刷の排版・$ の展開・Base64・uudecode・Grep のフォルダーなど）をでたらめな入力で動かす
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
static const char* g_what = ""; static unsigned g_seed = 0; static int g_bad = 0;
static void Die(int s) { char b[200]; const int n = std::snprintf(b, sizeof b, "NG 落ちた seed=%u %s\n", g_seed, g_what); ::write(1, b, size_t(n)); ::signal(s, SIG_DFL); ::raise(s); }
static void Bad(const std::string& s) { ++g_bad; if (g_bad < 60) std::printf("NG seed=%u %s：%s\n", g_seed, g_what, s.c_str()); }
static std::vector<Text> W = { u"a", u"b", u"abc", u"ABC", u" ", u"  ", u"\t", u"\r\n", u"\n", u"\r", u"\n\n", u"あ", u"漢字", u"ｱ", u"が", u"\U0001F600", u"\U00020BB7", u"\xD83D", u"\xDC00", u"\xDC81", u"\u0085", u"\u2028", u"\0a", u"'", u"\"", u"\\", u"/", u"//", u"/*", u"*/", u"(", u")", u"[", u"]", u"{", u"}", u"<", u">", u"$", u"%", u"&", u"=", u"+", u"-", u"*", u"?", u":", u";", u",", u".", u"|", u"!", u"#", u"@", u"^", u"_", u"0", u"1", u"9", u"-1", u"2147483647", u"99999999999", u"begin 644 a.txt", u"end", u"`", u"M", u"Editor.", u"S_", u"Down();", u"InsText('", u"');", u"~", u"C:\\", u"http://a.b/", u"\u3000", u"\u200B", u"\xFEFF", u"\u0301" };
static Text T(int max) { Text s; const int n = R(max); for (int i = 0; i < n; ++i) { const auto& w = W[size_t(R(int(W.size())))]; if (R(40) == 0) for (int k = R(400); k > 0; --k) s += w; else s += w; } return s; }
static Text Lines(int n) { Text s; for (int i = 0; i < n; ++i) { s += R(3) ? W[size_t(R(int(W.size())))] : T(6); if (R(8)) s += R(5) ? u"\r\n" : u"\n"; } return s; }
static std::string Bytes(int max) { std::string s; const int n = R(max); for (int i = 0; i < n; ++i) s += R(3) ? char(32 + R(95)) : char(R(256)); return s; }
int main(int argc, char** argv)
{
	const fs::path dir = fs::absolute(argv[1]); fs::create_directories(dir / "home" / "sub"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1;
	std::ofstream(dir / "home" / "a.txt") << "abc\n"; for (int s : { SIGSEGV, SIGBUS, SIGABRT, SIGTRAP, SIGILL, SIGFPE }) ::signal(s, Die);
	if (std::getenv("VALID")) for (auto& w : W) for (auto& c : w) if (w.size() == 1 && c >= 0xD800 && c < 0xE000) c = u'x';	// 壊れた代理は S184 で確認済み
	const unsigned from = unsigned(std::atoi(argv[2])), count = unsigned(std::atoi(argv[3])); const int maxSec = std::atoi(argv[4]); const int only = argc > 5 ? std::atoi(argv[5]) : -1;
	const auto t0 = std::chrono::steady_clock::now(); const auto home = (dir / "home").string(); const Text base(home.begin(), home.end()); long cases = 0;
	for (unsigned s = from; s < from + count; ++s) {
		if (std::chrono::steady_clock::now() - t0 > std::chrono::seconds(maxSec)) break;
		std::ofstream(dir / ("cur" + std::to_string(from))) << s;	// 途中で落ちたとき、core.sh loop が続きから始める
		g.seed(s); g_seed = s; ++cases; const int k = only >= 0 ? only : R(16);
		switch (k) {
		case 0: { g_what = "差分"; DiffOptions o; o.ignoreCase = R(2); o.ignoreAllSpace = R(2); o.ignoreSpaceChange = R(2); o.ignoreBlankLines = R(2); o.expandTabs = R(2);
			const auto a = SplitDiffLines(Lines(R(40))); auto b = a; if (R(3) == 0) b = SplitDiffLines(Lines(R(40))); else for (int i = R(6); i > 0; --i) { if (!b.empty() && R(2)) b.erase(b.begin() + R(int(b.size()))); else b.insert(b.begin() + R(int(b.size()) + 1), T(3)); }
			const auto h = ComputeDiff(a, b, o); for (const auto& x : h) { FormatDiffHunk(x); if (x.oldFrom < 0 || x.oldTo > int(a.size()) + 1 || x.newFrom < 0 || x.newTo > int(b.size()) + 1) Bad("範囲の外"); }
			if (a == b && !h.empty()) Bad("同じなのに違いがある");
			// 塊を当てると b になるか（無視の設定がないとき）
			if (!o.ignoreCase && !o.ignoreAllSpace && !o.ignoreSpaceChange && !o.ignoreBlankLines && !o.expandTabs) { std::vector<Text> r; int i = 1; for (const auto& x : h) { const int upto = x.mode == 'a' ? x.oldFrom : x.oldFrom - 1; for (; i <= upto; ++i) r.push_back(a[size_t(i - 1)]); if (x.mode != 'd') for (int j = x.newFrom; j <= x.newTo; ++j) r.push_back(b[size_t(j - 1)]); if (x.mode != 'a') i = x.oldTo + 1; } for (; i <= int(a.size()); ++i) r.push_back(a[size_t(i - 1)]); if (r != b) Bad("差分を当てても相手にならない"); }
			break; }
		case 1: { g_what = "キーマクロの解析"; Text src; for (int i = R(12); i > 0; --i) src += (R(2) ? u"S_" : R(2) ? u"Editor." : u"") + Text(R(2) ? u"InsText" : R(2) ? u"Down" : u"GoLineTop") + u"(" + T(5) + (R(4) ? u");" : u"") + (R(3) ? u"\r\n" : u"\t// x\r\n"); if (R(3) == 0) src = T(60);
			const auto r = ParseKeyMacro(src); const auto t = FormatKeyMacro(r.calls); if (r.result == MacroLoadResult::Success) { const auto r2 = ParseKeyMacro(t); if (r2.result != MacroLoadResult::Success) Bad("保存した形を読めない"); else if (FormatKeyMacro(r2.calls) != t) Bad("保存 → 読み込み → 保存で変わる"); }
			break; }
		case 2: g_what = "JScript の前処理"; PrepareJScriptMacro(T(80)); break;
		case 3: { g_what = "$ の展開"; auto d = Document::Create(); d->AppendWithoutUndo(Lines(R(10))); ExpandParameterView v; v.selectedText = T(10); v.caret = { R(12), R(20) }; v.untitledNumber = R(3); v.grepMode = R(2); v.outputMode = R(2); v.grepKey = T(50); v.macroPath = T(5); v.viewMode = R(2); v.appName = u"S"; Text src; static const Text c = u"$FfgYhnNCxydtDTVpPESIMRwkvbQo/{}?:.\"&"; for (int i = R(40); i > 0; --i) { if (R(3)) { src += u'$'; if (R(4) == 0) src += u'{'; } src += c[size_t(R(int(c.size())))]; if (R(6) == 0) src += T(2); } d->ExpandParameter(src, v); break; }
		case 4: { g_what = "Base64・uudecode"; Base64Decode(T(60)); if (std::getenv("VALID")) break; UuDecode(T(60)); Text u = u"begin 644 "; u += T(3) + u"\r\n"; for (int i = R(8); i > 0; --i) { u += char16_t(32 + R(70)); for (int j = R(70); j > 0; --j) u += char16_t(32 + R(66)); u += R(6) ? u"\r\n" : u"\n"; } if (R(3)) u += u"end\r\n"; UuDecode(u); break; }
		case 5: { g_what = "クリップボードの形式"; const Text a = T(40); const auto x = CfHtmlFromFragment(a); const auto y = FragmentFromCfHtml(x); FragmentFromCfHtml(Bytes(300)); auto z = x; if (!z.empty()) { z[size_t(R(int(z.size())))] = char(R(256)); FragmentFromCfHtml(z); } auto d = Document::Create(); for (int m = -6; m < 14; ++m) { const int e = R(5) - 1; if (const auto q = ClipboardEncode(a, m, e)) d->ClipboardDecode(*q, m, e); d->ClipboardDecode(Bytes(60), m, e); } break; }
		case 6: { g_what = "正規表現の検査"; const Text p = T(14); const auto e = RegexpSyntaxError(p, R(2)); CheckRegexKeyword(p); auto d = Document::Create(); d->AppendWithoutUndo(Lines(R(8))); SearchOptions o; o.regularExpression = R(3); o.matchCase = R(2); o.wholeWord = R(4) == 0; d->MarkPattern(p, o); (void)e; break; }
		case 7: { g_what = "Grep のフォルダー"; const auto v = SplitGrepFolders(T(20), base); const auto j = JoinGrepFolders(v); GrepFoldersUp(T(12), base); PackGrepFiles(T(12), T(8), T(8)); CheckGrepDialog(T(12), T(8), T(8), R(2) ? base : T(8), base, R(3) == 0, R(2)); (void)j; break; }
		case 8: g_what = "ファイル名の近さ・版の比較"; FileMatchScore(T(20), T(20)); CompareVersionString(T(12), T(12)); ExpandMetaToFolder(T(12)); break;
		case 9: { g_what = "ブックマークの一覧"; auto d = Document::Create(); d->AppendWithoutUndo(Lines(R(60))); for (int i = R(20); i > 0; --i) d->SetBookmark(R(d->LineCount()), true); const Text m = d->GetBookmarkList(); auto e = Document::Create(); e->AppendWithoutUndo(d->GetText()); e->SetBookmarkList(m); if (e->GetBookmarkList() != m) Bad("保存 → 読み込みで変わる"); if (!std::getenv("VALID") && R(2)) { Text x; for (int i = R(20); i > 0; --i) x += R(3) ? Text(u"0123456789abcdefghijklmnopqrstuv,:")[size_t(R(34))] : T(2)[0]; e->SetBookmarkList(x + u"\0\0\0\0\0\0\0\0"); } break; }
		case 10: { g_what = "タグジャンプ"; auto d = Document::Create(); Text t; for (int i = R(6) + 1; i > 0; --i) { static const std::vector<Text> f = { u"a.txt(1,2): x", u"■\"a.txt\"", u"◎\"", u"・a.txt(3,1)  [SJIS]: ", u"・(3,1): ", u"a.txt:3: warning", u"\"a.txt\", line 3", u"  File \"a.txt\", line 3, in", u"a.txt(", u"(1)", u"◆\"", u"□検索条件 \"", u"フォルダー " }; t += (R(3) ? f[size_t(R(int(f.size())))] : T(6)) + (R(4) ? Text() : T(3)) + u"\r\n"; } d->AppendWithoutUndo(t); for (int l = 0; l < d->LineCount(); ++l) FindTagJump(*d, l, base); break; }
		case 11: { g_what = "内容の比較"; auto a = Document::Create(), b = Document::Create(); const Text x = Lines(R(20)); a->AppendWithoutUndo(x); b->AppendWithoutUndo(R(3) ? x + T(4) : Lines(R(20))); const Position p{ R(a->LineCount() + 1), R(12) }, q{ R(b->LineCount() + 1), R(12) }; const auto r = a->CompareWith(*b, p, q); if (r.different && (r.mine.line > a->LineCount() || r.theirs.line > b->LineCount())) Bad("位置が文書の外"); if (p == Position{ 0, 0 } && q == Position{ 0, 0 } && !r.different && a->GetText() != b->GetText()) Bad("違うのに同じ"); break; }
		case 12: { g_what = "印刷の排版"; auto d = Document::Create(); d->AppendWithoutUndo(Lines(R(400))); auto p = GetPrintSetting(R(8)); for (int f = 0; f < 8; ++f) if (R(2)) SetPrintSettingField(p, PrintSettingField(f), R(6) ? R(60) : R(100000) - 50000); p.wordWrap = R(2); p.kinsokuHead = R(2); p.kinsokuTail = R(2); p.kinsokuRet = R(2); p.kinsokuKuto = R(2); p.lineNumber = R(2); p.colorPrint = R(2); p.paperSize = std::int16_t(R(5) ? R(70) : R(65536)); p.orientation = R(2) ? PaperOrientation::Portrait : PaperOrientation::Landscape; for (int i = 0; i < 3; ++i) { p.header[i] = T(4); p.footer[i] = R(2) ? Text(u"$p / $P") : T(4); }
			const auto l = d->CreatePrintLayout(p); if (l) { ExpandParameterView v; const int n = l->PageCount(); for (int i = -1; i <= n && i < 60; ++i) l->GetPage(i, v); l->GetPage(n - 1, v); } break; }
		case 13: { g_what = "バックアップのパス"; FormatBackupPath(base + u"/" + T(6) + u".txt"); break; }
		case 14: { g_what = "色と行の属性"; auto d = Document::Create(); d->AppendWithoutUndo(Lines(R(30))); for (int l = -1; l <= d->LineCount(); ++l) { d->GetLineAttributes(l); d->GetDiffMark(l); d->FindDiffMark(l, R(2), R(2)); } d->ConvertEolToNewLine(T(30)); break; }
		case 15: { g_what = "検索語の履歴など"; const Text p = T(20); AddSearchKey(p); AddReplaceKey(T(20)); SearchKeyHistory();  break; }
		}
	}
	std::printf("%ld 件、NG %d\n", cases, g_bad); std::fflush(stdout); ::_exit(g_bad ? 3 : 0);
}
