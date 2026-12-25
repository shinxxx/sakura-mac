// 補助のファイル（tags・.editorconfig・ファイルツリー・ルール・単語・辞書・各インポート・マクロ・uuencode 以外）を壊して読む
#include "sakura_core/SakuraCore.h"
#include <chrono>
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <map>
#include <random>
#include <string>
#include <unistd.h>
#include <vector>
using namespace sakura::core; namespace fs = std::filesystem;
static std::mt19937 g; static int R(int n) { return n <= 0 ? 0 : int(g() % unsigned(n)); }
static const char* g_op = ""; static unsigned g_seed = 0;
static void Die(int s) { char b[200]; const int n = std::snprintf(b, sizeof b, "NG 落ちた seed=%u %s\n", g_seed, g_op); ::write(1, b, size_t(n)); ::signal(s, SIG_DFL); ::raise(s); }
static std::string Break(std::string s)
{
	static const std::vector<std::string> ins = { "\t", "\t\t\t", "=", ",", ",,,,,", "\"", ";\"", "/^", "$/", "/", "\n", "\r\n", "\r", "0", "-1", "2147483648", "99999999999999999999", "あ", "\xE3\x81", "\x83\x65", "\xF0\x9F\x98\x80", "[", "]", "[*]", "*", "**", "{1..999999}", "{a,b,{c,d}}", "{{{{{{", "\\", ".", "!_TAG_S_SEARCH_NEXT\t1\t//\n", "!_TAG_FILE_FORMAT\t2\t//\n", "../", "%MYDOC%", "$include ", " ", "\x01", "//", " /// ", ";Mode=Regex\n", "()", "(?", "\\1", "%s%n" };
	for (int k = 1 + R(R(3) ? 5 : 40); k > 0; --k) { const int at = R(int(s.size()) + 1); switch (R(8)) {
		case 0: case 1: case 2: s.insert(size_t(at), ins[size_t(R(int(ins.size())))]); break;
		case 3: if (!s.empty()) s[size_t(R(int(s.size())))] = char(R(256)); break;
		case 4: s.erase(size_t(at), size_t(R(12))); break;
		case 5: { std::string x; for (int i = R(3) ? R(300) : R(5000); i > 0; --i) x += "abc"[R(3)]; s.insert(size_t(at), x); break; }
		case 6: { const size_t n = size_t(R(200)); s.insert(size_t(R(int(s.size()) + 1)), s.substr(size_t(at), n)); break; }
		case 7: if (R(6) == 0) s.resize(size_t(at)); break; } }
	return s;
}
int main(int argc, char** a)
{
	const fs::path dir = fs::absolute(a[1]); fs::create_directories(dir / "home" / "sub"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1; for (int s : { SIGSEGV, SIGBUS, SIGABRT, SIGTRAP, SIGILL, SIGFPE }) ::signal(s, Die);
	const auto T = [](const fs::path& p) { return Text(p.u16string()); }; const auto put = [&](const fs::path& p, const std::string& s) { std::ofstream(p, std::ios::binary | std::ios::trunc) << s; return T(p); };
	auto d = Document::Create(); d->AppendWithoutUndo(u"abc printf あ日関\r\n第1章 はじめに\r\nfunction foo() {}\r\n"); const int ti = d->GetFileInfo().typeIndex; const Text sec = [&] { const std::string s = "Types(" + std::to_string(ti) + ")"; return Text(s.begin(), s.end()); }();
	const auto set = [&](std::vector<std::pair<Text, Text>> v) { for (auto& [k, x] : v) SetCommonSetting(sec, k, x); d->ApplyTypeSettingChange(ti); }; const fs::path f = dir / "home" / "in.txt"; const Text F = T(f); Text m;
	const auto exported = [&](std::function<void(const Text&)> e) { e(F); std::ifstream i(f, std::ios::binary); return std::string(std::istreambuf_iterator<char>(i), {}); };
	const std::string bom = "\xEF\xBB\xBF";
	struct Op { const char* name; std::string good; std::function<void(const std::string&)> run; };
	std::vector<Op> ops;
	ops.push_back({ "tags", "!_TAG_FILE_FORMAT\t2\t/extended format/\n!_TAG_FILE_SORTED\t1\t/0=unsorted, 1=sorted, 2=foldcase/\nabc\ta.c\t12;\"\tf\tfile:\nabd\tsub/b.cpp\t/^int abd(void)$/;\"\tf\tline:33\nprintf\t../x.h\t5\nprintf\ty.js\t7;\"\tv\n", [&](const std::string& s) {
		put(dir / "home" / "tags", s); put(dir / "home" / "sub" / "tags", s); const Text base = T(dir / "home" / "sub" / "a.cpp"); for (bool direct : { false, true }) { TagJumpList l(base, direct); for (const Text& k : { Text(u"abc"), Text(u"p"), Text(u""), Text(u"あ") }) { if (direct) l.FindDirect(k); else { l.Find(k, R(2), R(2), true); l.NextPage(k, R(2), R(2)); l.PrevPage(k, R(2), R(2)); } l.BestIndex(); for (int i = -1; i <= int(l.Items().size()) && i < 5; ++i) l.FullPathAndLine(i); } } } });
	ops.push_back({ ".editorconfig", "root = true\n\n[*]\nindent_style = space\nindent_size = 4\nend_of_line = lf\ncharset = utf-8\n\n[*.{js,cpp}]\nindent_style = tab\ntab_width = 8\n[sub/**.txt]\nindent_size = tab\n[{a,b}.txt]\nmax_line_length = off\n", [&](const std::string& s) {
		put(dir / "home" / ".editorconfig", s); put(dir / "home" / "sub" / ".editorconfig", Break(s)); for (const char* n : { "a.txt", "b.js", "x.cpp" }) { const Text p = put(dir / "home" / "sub" / n, "a\n\tb\n"); auto e = Document::Create(); e->Open(p); e->TabWidth(); } } });
	ops.push_back({ "ファイルツリー", exported([&](const Text& p) { std::vector<FileTreeItem> v(3); v[0].path = u"<iniroot>"; v[1].type = FileTreeItemType::Folder; v[1].label = u"x"; v[2].path = u"%MYDOC%"; v[2].depth = 1; v[2].file = u"*.c;!*.h"; ExportFileTree(p, v); }), [&](const std::string& s) { ImportFileTree(put(f, s)); put(dir / "home" / "_sakurafiletree.ini", s); put(dir / "home" / "sub" / "_sakurafiletree.ini", s); auto x = LoadFileTreeSetting(ti, T(dir / "home" / "sub")); for (const auto& r : FileTreeRoots(x, T(dir / "home" / "sub"))) (void)r; for (size_t i = 0; i < x.items.size() && i < 3; ++i) if (x.items[i].path.size() < 200) ListFileTree(x.items[i], T(dir / "home" / "sub")); } });
	ops.push_back({ "ルールファイル", bom + ";Mode=Regex\n^第.*章 /// 章\n^function\\s+(\\w+) /// 関数 /// $1\n;comment\n#### /// a\n", [&](const std::string& s) { set({ { u"eDefaultOutline", u"-1" }, { u"nDefaultOutline", u"-1" }, { u"szOutlineRuleFilename", put(f, s) } }); d->AnalyzeOutline(OutlineType(99)); } });
	ops.push_back({ "単語ファイル", bom + "abc\nabcd\nprintf\n日本語\n", [&](const std::string& s) { set({ { u"szHokanFile", put(f, s) }, { u"bUseHokanByFile", u"0" } }); d->HokanCandidates(u"ab", Position{ 0, 2 }); d->HokanCandidates(u"p", Position{ 0, 5 }); } });
	ops.push_back({ "キーワード辞書", bom + ";辞書\nabc /// 説明\\nつづき\nprintf /// 書式 /// x\n日本語 /// あ\n", [&](const std::string& s) { set({ { u"bUseKeyWordHelp", u"1" }, { u"KDct[00]", u"1,x," + put(f, s) } }); d->LookupKeywordHelp(u"printf"); d->LookupKeywordHelp(u"abc"); KeywordHelpDictionaryAbout(F); } });
	for (auto [n, k] : std::vector<std::pair<const char*, TypeSettingFile>>{ { "色設定", TypeSettingFile::Colors }, { "正規表現キーワード", TypeSettingFile::RegexKeywords }, { "辞書の一覧", TypeSettingFile::KeywordHelp } }) ops.push_back({ n, exported([&](const Text& p) { ExportTypeSettingFile(k, 0, {}, p); }), [&, k](const std::string& s) { ImportTypeSettingFile(k, 0, {}, put(f, s)); } });
	ops.push_back({ "強調キーワード", exported([&](const Text& p) { auto k = KeywordSetEditor::Create(); k->Export(0, p, m); }), [&](const std::string& s) { auto k = KeywordSetEditor::Create(); k->AddSet(u"t"); k->Import(k->SetCount() - 1, put(f, s), m); k->Keywords(k->SetCount() - 1); } });
	ops.push_back({ "キー割り当て", exported([&](const Text& p) { CommandSettingsEditor::Create()->ExportKeyBind(p, m); }), [&](const std::string& s) { CommandSettingsEditor::Create()->ImportKeyBind(put(f, s), m); } });
	ops.push_back({ "メインメニュー", exported([&](const Text& p) { CommandSettingsEditor::Create()->ExportMainMenu(p, m); }), [&](const std::string& s) { CommandSettingsEditor::Create()->ImportMainMenu(put(f, s), m); } });
	ops.push_back({ "カスタムメニュー", exported([&](const Text& p) { CommandSettingsEditor::Create()->ExportCustomMenu(p, m); }), [&](const std::string& s) { CommandSettingsEditor::Create()->ImportCustomMenu(put(f, s), m); } });
	ops.push_back({ "キーマクロ", bom + "S_InsText('abc');\t// 文字列挿入\r\nS_Down();\r\nS_SearchNext('a', 0);\r\n", [&](const std::string& s) { LoadKeyMacroFile(put(f, s)); LoadMacroSourceFile(F); } });
	const unsigned from = unsigned(std::atoi(a[2])); const int maxSec = std::atoi(a[3]); const int only = argc > 4 ? std::atoi(a[4]) : -1; const auto t0 = std::chrono::steady_clock::now(); std::map<std::string, std::pair<long, long>> n; std::map<std::string, unsigned> ex;
	for (unsigned s = from; std::chrono::steady_clock::now() - t0 < std::chrono::seconds(maxSec); ++s) { g.seed(s); g_seed = s; const auto& op = ops[size_t(only >= 0 ? only : R(int(ops.size())))]; g_op = op.name; auto& c = n[op.name]; ++c.first; const std::string b = Break(op.good); if (argc > 5) std::printf("--- %s\n%s\n---\n", op.name, b.c_str()), std::fflush(stdout); const auto t1 = std::chrono::steady_clock::now(); try { op.run(b); } catch (const std::exception& e) { ++c.second; const std::string k = std::string(op.name) + "：" + e.what(); if (!ex.count(k)) ex[k] = s; } catch (...) { ++c.second; const std::string k = std::string(op.name) + "：ほかの例外"; if (!ex.count(k)) ex[k] = s; } if (const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - t1).count(); ms > 3000) std::printf("遅い seed=%u %s %lld ms（%zu バイト）\n", s, op.name, (long long)ms, b.size()); }
	for (const auto& [k, v] : n) std::printf("%s：%ld 件、例外 %ld\n", k.c_str(), v.first, v.second); for (const auto& [k, v] : ex) std::printf("例外 %s（最初の seed %u）\n", k.c_str(), v); std::fflush(stdout); ::_exit(0);
}
