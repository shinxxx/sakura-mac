// BOM のない UTF-8 のファイルを、単語ファイル・キーワードヘルプの辞書・ルールファイル・各インポート・マクロに使ったとき（1 件ずつ別プロセス）
#include "sakura_core/SakuraCore.h"
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <functional>
#include <string>
#include <vector>
#include <csignal>
#include <sys/wait.h>
#include <unistd.h>
using namespace sakura::core; namespace fs = std::filesystem;
int main(int, char** argv)
{
	const fs::path dir = argv[1]; fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1;
	auto d = Document::Create(); d->AppendWithoutUndo(u"abc printf あ日関\r\n第1章 はじめに\r\n");
	const Text sec = [&] { const std::string s = "Types(" + std::to_string(d->GetFileInfo().typeIndex) + ")"; return Text(s.begin(), s.end()); }();
	auto file = [&](const char* name, const std::string& s) { const fs::path p = dir / name; std::ofstream(p, std::ios::binary) << s; return Text(p.u16string()); };
	auto set = [&](std::vector<std::pair<Text, Text>> v) { for (auto& [k, x] : v) SetCommonSetting(sec, k, x); d->ApplyTypeSettingChange(d->GetFileInfo().typeIndex); };
	const std::vector<std::pair<const char*, std::string>> texts = {
		{ "英文", "printf /// print\nabc\n" }, { "あいう", "abc /// あいう\nあいう\n" }, { "日本語", "abc /// 日本語の説明です\n日本語\n" }, { "説明（长）", "printf /// 書式付きで標準出力に書き出す。\n関数\n表示する\n" }, { "中文", "abc /// 说明文字\n中文\n" },
		{ "絵文字", "abc /// 😀\n😀\n" }, { "半角カナ", "abc /// ｱｲｳ\nｱｲｳ\n" }, { "BOM 付き", "\xEF\xBB\xBF" "abc /// 日本語の説明です\n日本語\n" } };
	struct Op { const char* name; std::function<std::string(const Text&)> f; };
	auto n8 = [](const Text& t) { std::string s; for (char16_t c : t.substr(0, 24)) { if (c < 0x80) s += char(c); else { char b[8]; std::snprintf(b, sizeof b, "<%04X>", unsigned(c)); s += b; } } return s; };
	auto res = [&](bool ok, const Text& m) { return std::string(ok ? "OK " : "NG ") + n8(m); };
	const std::vector<Op> ops = {
		{ "ルールファイルのアウトライン", [&](const Text& p) { set({ { u"eDefaultOutline", u"-1" }, { u"nDefaultOutline", u"-1" }, { u"szOutlineRuleFilename", p } }); return std::to_string(d->AnalyzeOutline(OutlineType(99)).items.size()) + " 項目"; } },
		{ "正規表現キーワードのインポート", [&](const Text& p) { const auto r = ImportTypeSettingFile(TypeSettingFile::RegexKeywords, 0, {}, p); return res(r.succeeded, r.message); } },
		{ "色設定のインポート", [&](const Text& p) { const auto r = ImportTypeSettingFile(TypeSettingFile::Colors, 0, {}, p); return res(r.succeeded, r.message); } },
		{ "キーワード辞書のインポート", [&](const Text& p) { const auto r = ImportTypeSettingFile(TypeSettingFile::KeywordHelp, 0, {}, p); return res(r.succeeded, r.message); } },
		{ "タイプ別設定のインポート", [&](const Text& p) { const auto r = CheckTypeSettingFile(p); return res(r.succeeded, r.message); } },
		{ "設定ファイルの確認", [&](const Text& p) { return std::to_string(int(CheckSettingsFile(p))); } },
		{ "強調キーワードのインポート", [&](const Text& p) { auto k = KeywordSetEditor::Create(); k->AddSet(u"t"); Text m; const bool ok = k->Import(k->SetCount() - 1, p, m); return res(ok, m) + " 语数=" + std::to_string(k->Keywords(k->SetCount() - 1).size()); } },
		{ "キー割り当てのインポート", [&](const Text& p) { auto k = CommandSettingsEditor::Create(); Text m; const bool ok = k->ImportKeyBind(p, m); return res(ok, m); } },
		{ "メインメニューのインポート", [&](const Text& p) { auto k = CommandSettingsEditor::Create(); Text m; const bool ok = k->ImportMainMenu(p, m); return res(ok, m); } },
		{ "カスタムメニューのインポート", [&](const Text& p) { auto k = CommandSettingsEditor::Create(); Text m; const bool ok = k->ImportCustomMenu(p, m); return res(ok, m); } },
		{ "ファイルツリーのインポート", [&](const Text& p) { const auto r = ImportFileTree(p); return r ? std::to_string(r->size()) + " 項目" : std::string("読めない"); } },
		{ "キーマクロの読み込み", [&](const Text& p) { const auto r = LoadKeyMacroFile(p); return std::string("戻った"); } },
		{ "マクロ（JS）の読み込み", [&](const Text& p) { const auto r = LoadMacroSourceFile(p); return std::string("戻った ") + n8(r.source); } },
		{ "単語ファイルの補完（ab）", [&](const Text& p) { set({ { u"szHokanFile", p }, { u"bUseHokanByFile", u"0" } }); std::string s; for (auto& w : d->HokanCandidates(u"ab", Position{ 0, 2 })) s += n8(w) + ","; return s; } },
		{ "キーワードヘルプ（printf）", [&](const Text& p) { set({ { u"bUseKeyWordHelp", u"1" }, { u"KDct[00]", u"1,x," + p } }); const auto h = d->LookupKeywordHelp(u"printf"); return h.hit ? n8(h.info) : std::string("なし"); } },
		{ "キーワードヘルプ（abc）", [&](const Text& p) { set({ { u"bUseKeyWordHelp", u"1" }, { u"KDct[00]", u"1,x," + p } }); const auto h = d->LookupKeywordHelp(u"abc"); return h.hit ? n8(h.info) : std::string("なし"); } },
		{ "辞書の 1 行目", [&](const Text& p) { const auto a = KeywordHelpDictionaryAbout(p); return a ? n8(*a) : std::string("開けない"); } },
	};
	for (const auto& op : ops) for (const auto& [n, t] : texts) {
		std::fflush(stdout); const pid_t p = ::fork();
		if (p == 0) { std::freopen("/dev/null", "w", stderr); for (int s : { SIGSEGV, SIGBUS, SIGABRT, SIGTRAP }) ::signal(s, [](int k) { ::_exit(100 + k); }); const Text f = file("sj.txt", t); const std::string r = op.f(f); std::printf("%-26s %-12s → %s\n", op.name, n, r.c_str()); std::fflush(stdout); ::_exit(0); }
		int st = 0; ::waitpid(p, &st, 0); const int rc = WIFSIGNALED(st) ? 100 + WTERMSIG(st) : WEXITSTATUS(st); if (rc) std::printf("%-26s %-12s → 闪退 信号 %d\n", op.name, n, rc - 100);
	}
	::_exit(0);
}
