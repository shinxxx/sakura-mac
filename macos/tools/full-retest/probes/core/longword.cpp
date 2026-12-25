// 長い名前（配列の大きさの境目）のアウトライン解析：全部の種類 × 長さ
#include "sakura_core/SakuraCore.h"
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <string>
#include <unistd.h>
#include <vector>
using namespace sakura::core; namespace fs = std::filesystem;
static char g_op[200] = ""; static void Die(int s) { char b[300]; const int n = std::snprintf(b, sizeof b, "NG 落ちた %s\n", g_op); ::write(1, b, size_t(n)); ::signal(s, SIG_DFL); ::raise(s); }
int main(int argc, char** a)
{
	const std::string skip = argc > 2 ? std::string(",") + a[2] + "," : ","; const size_t from = argc > 3 ? size_t(std::atoi(a[3])) : 0, to = argc > 4 ? size_t(std::atoi(a[4])) : 100000;
	const fs::path dir = fs::absolute(a[1]); fs::create_directories(dir / "home"); ::setenv("HOME", (dir / "home").c_str(), 1); if (!Startup()) return 1; for (int s : { SIGSEGV, SIGBUS, SIGABRT, SIGTRAP, SIGILL, SIGFPE }) ::signal(s, Die);
	std::vector<int> len; if (const char* e = std::getenv("LONGWORD_LEN")) { for (std::string v = e; !v.empty();) { len.push_back(std::atoi(v.c_str())); const auto c = v.find(','); v = c == std::string::npos ? "" : v.substr(c + 1); } } else for (int i = 1; i <= 6; ++i) len.push_back(i); if (!std::getenv("LONGWORD_LEN")) for (int i = 0; i < 0; ++i) {} for (int c : { 32, 64, 80, 100, 128, 200, 256, 512, 1024, 2048, 4096 }) for (int i = -12; i <= 3; ++i) len.push_back(c + i);
	const std::vector<std::u16string> shapes = {	// @ = 長い名前、# = 半分の長さの名前
		u"int @(int a) {\n}\n", u"void #::#(int a) {\n}\n", u"class @ {\n void f() {}\n};\n", u"namespace @ {\nvoid f() {}\n}\n", u"namespace #::# {\nvoid f() {}\n}\n", u"void @::operator new(int a) {\n}\n", u"void @::operator()(int a) {\n}\n", u"bool @::operator==(int a) {\n}\n",
		u"template <class @> void f() {\n}\n", u"template <> void f<@>() {\n}\n", u"@<int> #::f() {\n}\n", u"enum @ { a };\n", u"struct @ : # {\n};\n", u"#define X(@) \\\n y\n", u"R\"@(abc)@\"\nint f() {\n}\n", u"typedef struct @ { int a; } #;\n", u"void f() const @ {\n}\n", u"__declspec(@) int f() {\n}\n", u"int f(a, b)\nint @;\n{\n}\n", u"[@]\nvoid f() {\n}\n", u"operator @ (int a) {\n}\n", u"a::@::b::#::c() {\n}\n",
		u"public class @ {\n  public void #(int a) {\n  }\n}\n", u"class A extends @ implements # {\n  void f() {\n  }\n}\n", u"interface @ {\n}\n",
		u"PROCEDURE @ IS\nBEGIN\nEND;\n/\n", u"CREATE OR REPLACE PACKAGE BODY @ IS\nFUNCTION # RETURN NUMBER IS\nBEGIN\nEND;\nEND;\n/\n", u"FUNCTION\n@\nRETURN x IS\nBEGIN\nEND #;\n",
		u"(1) @\n 1. #\n第@章 x\n【@】\n■@\n", u"・@\n　・#\n", u"@\n",
		u"000100 IDENTIFICATION DIVISION.\n000200 @ SECTION.\n000300 #.\n", u"       @ SECTION.\n       #.\n       PROCEDURE DIVISION.\n",
		u"@ PROC\n@ ENDP\n@:\n", u"@: MACRO\n mov ax, bx\n ENDM\n", u"@\tSEGMENT\n@\tENDS\n#\tSTRUCT\n",
		u"sub @ {\n}\npackage #;\nsub #::# {\n}\n", u"sub @\n{\n}\n",
		u"Public Sub @()\nEnd Sub\nPrivate Function #(a As Integer) As Long\nEnd Function\nProperty Get @() As String\nEnd Property\nType @\nEnd Type\nEnum #\nEnd Enum\nDeclare Function @ Lib \"x\" ()\nConst @ = 1\n", u"Class @\nEnd Class\nModule #\nEnd Module\nPublic Static Friend Sub @()\nEnd Sub\n",
		u".@\n..#\n...@\n....#\n",
		u"<html><head><title>@</title></head><body><h1>#</h1><@ id=\"#\">x</@><div class='@' name=#>y</div><!-- @ --><@>\n</body></html>\n", u"<@ #=\"@\" @>\n</@>\n<br/>\n<![CDATA[@]]>\n<?@ #?>\n<h2 id=@>@</h2>\n", u"<p id=\"@\n#\">\n",
		u"\\chapter{@}\n\\section[#]{@}\n\\subsection{\\bf @}\n\\@{#}\n\\begin{@}\n\\end{@}\n\\part*{@}\n", u"\\section{@\n#}\n\\newtheorem{@}{#}\n", u"\\chapter[@]\n",
		u"class @:\n  def #(self):\n    pass\n  def @(self, a=\"#\"):\n    pass\n", u"def @\n", u"class @(#):\n\tdef f(): pass\n", u"async def @(): pass\n",
		u"-module(@).\n@(A, B) ->\n  #(A).\n#(@) when A > 1 -> ok.\n", u"'@'(A) -> A.\n", u"-record(@, {#}).\n-define(@, #).\n",
		u"<?xml version=\"1.0\"?>\n<@ #=\"@\">\n<# id=\"@\"/>\n</@>\n", u"<a:@ xmlns:#='@'>text</a:@>\n<!-- @ -->\n<![CDATA[@]]>\n",
	};
	long n = 0; int items = 0;
	for (size_t s = from; s < shapes.size() && s < to; ++s) for (int l : len) for (int kind = 0; kind < 3; ++kind) {
		std::u16string t; const auto word = [&](int k) { std::u16string w; for (int i = 0; i < k; ++i) w += kind == 0 ? char16_t(u'a' + i % 26) : kind == 1 ? char16_t(u'あ' + i % 60) : (i % 12 == 11 ? (i + 1 < k ? u':' : u'a') : i % 12 == 0 && i ? u':' : u'x'); return w; };
		for (char16_t c : shapes[s]) { if (c == u'@') t += word(l); else if (c == u'#') t += word(std::max(1, l / 2)); else t += c; }
		auto d = Document::Create(); d->AppendWithoutUndo(Text(t));
		for (int type : { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 14, 15, 16 }) { if (skip.find("," + std::to_string(type) + ",") != std::string::npos) continue; std::snprintf(g_op, sizeof g_op, "型 %zu 長さ %d 字 %d 方法 %d", s, l, kind, type); const auto r = d->AnalyzeOutline(OutlineType(type)); items += int(r.items.size()); ++n; }
	}
	std::printf("%ld 回、項目 %d\n", n, items); std::fflush(stdout); ::_exit(0);
}
