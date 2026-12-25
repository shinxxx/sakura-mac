// uudecode・Base64 デコードを、でたらめ・壊れた文で試す。使い方: uufuzz <種> <回数> [1=今分かっている落ち方だけ]
#include <sakura_core/SakuraCore.h>
#include <cstdio>
#include <cstdlib>
#include <random>
#include <string>
#include <vector>
using Text = std::u16string;
static std::u16string W(const std::string& s) { return std::u16string(s.begin(), s.end()); }
int main(int argc, char** argv)
{
	setvbuf(stdout, nullptr, _IOLBF, 0);
	const std::string mode = argc > 3 ? argv[3] : "";
	auto run = [](const char* name, const std::string& s) {
		auto r = sakura::core::UuDecode(W(s));
		printf("%s: %s %zu\n", name, r ? "OK" : "失敗", r ? r->data.size() : 0);
	};
	if (mode == "blank") { for (const char* s : { " ", "\r\n", "\n\n", "   \r\n  ", "\t" }) { for (int i = 0; i < 40; i++) run("空白だけ", s); } return 0; }
	if (mode == "short") { std::string s = "begin 644 a.txt\r\n"; for (int i = 0; i < 2000; i++) s += "_\r\n"; s += "`\r\nend\r\n"; run("短い行", s); return 0; }
	if (mode == "lf") { run("CRLF", "begin 644 a.txt\r\n#0V%T\r\n`\r\nend\r\n"); run("LF", "begin 644 a.txt\n#0V%T\n`\nend\n"); run("CR", "begin 644 a.txt\r#0V%T\r`\rend\r"); return 0; }
	std::mt19937 g((unsigned)atoi(argv[1])); auto rnd = [&](int n) { return (int)(g() % (unsigned)n); };
	const int count = atoi(argv[2]); int ok = 0;
	for (int k = 0; k < count; k++) {
		std::string s; if (rnd(3) == 0) s += std::vector<std::string>{ " ", "\r\n", "\t \r\n" }[rnd(3)];
		s += std::vector<std::string>{ "begin 644 a.txt", "begin 644 a b.txt", "begin 755  x ", "begin 888 x", "begin", "begin 644", "begin 644 " + std::string(rnd(600), 'x'), "Begin 644 a" }[rnd(4) == 0 ? rnd(8) : rnd(2)];
		const char* eol = rnd(10) == 0 ? "\n" : "\r\n"; s += eol;
		for (int i = rnd(12); i > 0; i--) {	// 本文：長さの字と中身の長さは合っていることが多い
			int n = rnd(46), len = (n + 2) / 3 * 4; if (rnd(6) == 0) len = std::max(0, len + rnd(9) - 4);
			if (mode == "safe" && len < (n + 2) / 3 * 4) len = (n + 2) / 3 * 4;
			s += char(0x20 + n); for (int j = 0; j < len; j++) s += char(0x20 + rnd(rnd(8) == 0 ? 95 : 65)); s += eol;
		}
		if (rnd(8)) s += std::string(1, "` ~"[rnd(3)]) + eol; if (rnd(8)) s += "end"; if (rnd(3)) s += eol;
		if (auto r = sakura::core::UuDecode(W(s))) { ok++; if (r->data.size() > s.size()) printf("長すぎる %d: 元 %zu 結果 %zu\n", k, s.size(), r->data.size()); }
		std::string b; for (int i = rnd(200); i > 0; i--) b += rnd(12) == 0 ? "\r\n =-_*"[rnd(7)] : "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"[rnd(64)];
		if (auto r = sakura::core::Base64Decode(W(b))) ok++;
	}
	printf("終わり 種 %s 回数 %d できた %d\n", argv[1], count, ok); return 0;
}
