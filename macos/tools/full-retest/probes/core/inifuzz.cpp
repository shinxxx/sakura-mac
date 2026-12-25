// 設定ファイル（sakura.ini）とインポート用ファイルを少しずつ壊して読ませる（落ちないか）。使い方：inifuzz <作業フォルダー> <最初の種> <件数> <秒> [v]
#define main fuzz_main
#include "fuzz.cpp"
#undef main
#include <sstream>
#include <fcntl.h>
#include <map>
#include <sys/stat.h>
static Text T(const std::string& s) { return Text(s.begin(), s.end()); }
static std::string Read(const fs::path& p) { std::ifstream f(p, std::ios::binary); std::stringstream s; s << f.rdbuf(); return s.str(); }
static void Write(const fs::path& p, const std::string& s) { std::ofstream f(p, std::ios::binary); f.write(s.data(), std::streamsize(s.size())); }
static fs::path IniOf(const fs::path& home) { return home / "Library/Application Support/sakura/sakura.ini"; }
static const char* const kinds[] = { "sakura.ini", "type.ini", "a.col", "a.rkw", "a.khp", "a.kwd", "a.key", "menu.ini", "a.mnu", "tree.ini" };
static int Child(const std::function<int()>& f, const fs::path& err, int sec)
{
	std::fflush(stdout); const pid_t p = ::fork();
	if (p == 0) { const int e = ::open(err.c_str(), O_CREAT | O_TRUNC | O_WRONLY, 0644); ::dup2(e, 2); ::alarm(unsigned(sec)); const int r = f(); std::fflush(stdout); ::_exit(r); }
	int st = 0; ::waitpid(p, &st, 0); return WIFEXITED(st) ? WEXITSTATUS(st) : 1000 + WTERMSIG(st);
}
static int Base(const fs::path& b)
{
	fs::create_directories(b / "home"); ::setenv("HOME", (b / "home").c_str(), 1); if (!Startup()) return 1; Text m;
	ExportTypeSetting(2, T((b / "type.ini").string())); const std::vector<std::pair<Text, Text>> rk = { { u"RxKey[000]", u"RK1,/LABEL[0-9]+/k" }, { u"RxKey[001]", u"COM,/#.*/i" } }, kd = { { u"KDct[00]", u"1,desc,/tmp/none.txt" } };
	ExportTypeSettingFile(TypeSettingFile::Colors, 2, {}, T((b / "a.col").string())); ExportTypeSettingFile(TypeSettingFile::RegexKeywords, 2, rk, T((b / "a.rkw").string())); ExportTypeSettingFile(TypeSettingFile::KeywordHelp, 2, kd, T((b / "a.khp").string()));
	KeywordSetEditor::Create()->Export(0, T((b / "a.kwd").string()), m); auto c = CommandSettingsEditor::Create(); c->ExportKeyBind(T((b / "a.key").string()), m); c->ExportMainMenu(T((b / "menu.ini").string()), m); c->ExportCustomMenu(T((b / "a.mnu").string()), m);
	std::vector<FileTreeItem> items(3); ExportFileTree(T((b / "tree.ini").string()), items); SaveSettings(); fs::copy_file(IniOf(b / "home"), b / "sakura.ini", fs::copy_options::overwrite_existing); return 0;
}
static std::string Value(const std::string& old)
{
	auto rep = [](const std::string& s, int n) { std::string r; for (int i = 0; i < n; ++i) r += s; return r; };
	switch (R(20)) {
	case 0: return ""; case 1: return "-1"; case 2: return "2147483647"; case 3: return "-2147483648"; case 4: return "99999999999999999999"; case 5: case 6: return std::to_string(R(310) - 10); case 7: return std::string(size_t(200 + R(R(4) ? 2000 : 70000)), 'A');
	case 8: return rep("あ", 80 + R(1500)); case 9: return old.empty() ? "1" : rep(old, 2 + R(400 / int(old.size()) + 3)); case 10: return "%s%s%n%d%1$n"; case 11: return std::string(size_t(1 + R(300)), ','); case 12: return std::to_string(std::atoi(old.c_str()) + (R(2) ? 1 : -1));
	case 13: return std::to_string(std::atoll(old.c_str()) * 1000 + 7); case 14: return std::to_string(R(70000)); case 15: { std::string s; for (int i = R(40); i >= 0; --i) s += char(33 + R(93)); return s; } case 16: return "\xED\xA0\xBD\xED\xB2\x80 \xF0\x9F\x98\x80"; case 17: return old + "," + old; case 18: { auto s = old; if (!s.empty()) s.erase(size_t(R(int(s.size()))), size_t(1 + R(3))); return s; }
	default: { auto s = old; for (int i = 0; i < 1 + R(3) && !s.empty(); ++i) s[size_t(R(int(s.size())))] = char(32 + R(95)); return s; }
	}
}
static std::string Mutate(const std::string& src, std::string& what)
{
	std::vector<std::string> L; { std::stringstream s(src); std::string l; while (std::getline(s, l)) { if (!l.empty() && l.back() == '\r') l.pop_back(); L.push_back(l); } }
	std::vector<std::vector<size_t>> secs(1); for (size_t i = 0; i < L.size(); ++i) { if (!L[i].empty() && L[i][0] == '[') secs.emplace_back(); secs.back().push_back(i); }
	if (secs[0].empty()) secs.erase(secs.begin()); const int n = 1 + R(R(3) == 0 ? 40 : 6);
	for (int k = 0; k < n; ++k) {
		const auto& sec = secs[size_t(R(int(secs.size())))]; const size_t i = sec[size_t(R(int(sec.size())))]; const size_t eq = L[i].find('=');
		if (R(12) == 0) { what += "删行 " + L[i].substr(0, 60) + " | "; L[i] = ";" + L[i]; continue; }
		if (eq == std::string::npos) { if (R(3) == 0) { const auto v = Value(L[i]); what += "行「" + L[i].substr(0, 40) + "」→「" + v.substr(0, 60) + "」(" + std::to_string(v.size()) + ") | "; L[i] = v; } continue; }
		const auto v = Value(L[i].substr(eq + 1)); what += L[sec[0]].substr(0, 30) + " " + L[i].substr(0, 50) + " → " + v.substr(0, 50) + "(" + std::to_string(v.size()) + ") | "; L[i] = L[i].substr(0, eq + 1) + v;
	}
	std::string o; for (auto& l : L) o += l + "\r\n";
	switch (R(40)) { case 0: { const auto c = size_t(R(int(o.size()))); o.resize(c); what += "截断到 " + std::to_string(c); break; } case 1: what += "整个重复一次"; o += o; break; case 2: { for (int i = 0; i < 20; ++i) o[size_t(R(int(o.size())))] = char(R(256)); what += "20 个随机字节"; break; } case 3: what += "没有 BOM"; if (o.size() > 3) o.erase(0, 3); break; default: break; }
	return o;
}
static void Exercise(const fs::path& dir, unsigned seed)
{
	(void)TypeSettings(); (void)ColorItems(); (void)KeywordSetNames(); (void)MainMenu(); (void)KeyBindings(); (void)KeyBindListText(); (void)GetSearchSettings(); (void)ReadProfileSettings();
	if (auto k = KeywordSetEditor::Create()) for (int i = 0; i < k->SetCount(); ++i) { (void)k->SetName(i); (void)k->Keywords(i); (void)k->FreeCount(i); }
	if (auto c = CommandSettingsEditor::Create()) {
		const auto cats = c->FunctionCategories(); for (int i = 0; i < int(cats.size()); ++i) for (const auto& f : c->Functions(i)) { (void)c->AssignedKeys(f.code); (void)c->MenuLabel(f.code, Text(), 0, true); }
		for (const auto& m : c->MainMenuEntries()) (void)c->FunctionName(m.code);
		for (int i = 0; i < c->CustomMenuCount(); ++i) { (void)c->CustomMenuDisplayName(i); (void)c->CustomMenuName(i); (void)c->CustomMenuItems(i); }
		for (int i = 0; i < c->KeyCount(); ++i) { (void)c->KeyName(i); for (int m = 0; m < 8; ++m) (void)c->KeyFunction(i, std::uint8_t(m)); }
	}
	One(seed, dir);	// ふつうの編集・検索・解析を少し
}
int main(int argc, char** argv)
{
	const fs::path dir = fs::absolute(argv[1]); fs::create_directories(dir); const unsigned from = unsigned(std::atoi(argv[2])); const int count = std::atoi(argv[3]), sec = argc > 4 ? std::atoi(argv[4]) : 60; const bool v = argc > 5;
	const fs::path base = dir / "base"; if (Child([&] { return Base(base); }, dir / "base.err", 60)) { std::puts("Base failed"); return 1; }
	std::map<std::string, int> seen; const auto t0 = std::time(nullptr); int done = 0, bad = 0;
	for (unsigned s = from; s < from + unsigned(count) && std::time(nullptr) - t0 < sec; ++s, ++done) {
		rng.seed(s); const int kind = R(2) ? 0 : 1 + R(9); const char* name = kinds[kind]; std::string what; const std::string data = Mutate(Read(base / name), what);
		const fs::path home = dir / "home"; std::error_code ec; fs::remove_all(home, ec); fs::create_directories(IniOf(home).parent_path()); const fs::path in = dir / name; Write(in, data); Write(IniOf(home), kind == 0 ? data : Read(base / "sakura.ini"));
		const int r = Child([&] {
			::setenv("HOME", home.c_str(), 1); if (R(6) == 0 && kind == 0) { fs::remove(IniOf(home)); if (!Startup()) return 3; if (ImportSettings(T(in.string())) == ImportResult::Imported) { Shutdown(true); if (!Startup()) return 3; } } else if (!Startup()) return 3;
			Text m; const Text p = T(in.string());
			switch (kind) {
			case 1: { (void)CheckTypeSettingFile(p); const auto x = ImportTypeSetting(p, 2, { bool(R(2)), -1, Text() }); (void)x; break; }
			case 2: case 3: case 4: { const auto x = ImportTypeSettingFile(TypeSettingFile(kind - 2), 2, {}, p); if (x.succeeded) SetCommonSettings(u"Types(2)", x.values); break; }
			case 5: { auto k = KeywordSetEditor::Create(); if (k->Import(0, p, m)) SetCommonSettings(u"KeyWords", k->IniValues()); break; }
			case 6: case 7: case 8: { auto c = CommandSettingsEditor::Create(); const bool ok = kind == 6 ? c->ImportKeyBind(p, m) : kind == 7 ? c->ImportMainMenu(p, m) : c->ImportCustomMenu(p, m); if (ok) for (const char16_t* n : { u"KeyBind", u"MainMenu", u"CustMenu" }) SetCommonSettings(n, c->IniValues(n)); break; }
			case 9: (void)ImportFileTree(p); break;
			default: break;
			}
			Exercise(dir, s); Shutdown(true); if (!Startup()) return 4; Shutdown(false); return 0;
		}, dir / "err.txt", 40);
		if (r) {
			++bad; const auto e = Read(dir / "err.txt"); std::string k; size_t q = e.find("SUMMARY:"); if (q != std::string::npos) k = e.substr(q, e.find('\n', q) - q); else { q = e.find("uncaught"); k = q == std::string::npos ? "" : e.substr(q, e.find('\n', q) - q); } if (k.size() > 200) k.resize(200); if (k.empty()) k = "rc=" + std::to_string(r) + " " + name;
			if (++seen[k] <= 3 || v) { std::printf("NG seed=%u %s rc=%d %s\n    %s\n", s, name, r, k.c_str(), what.substr(0, 700).c_str()); if (v) std::printf("%s\n", e.substr(0, 5000).c_str()); std::fflush(stdout); }
		}
	}
	std::printf("%d 件、NG %d\n", done, bad); for (auto& [k, n] : seen) std::printf("  %4d × %s\n", n, k.c_str()); std::fflush(stdout); ::_exit(0);
}
