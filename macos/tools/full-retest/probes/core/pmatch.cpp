// PathMatchSpecW（Mac 版の shim）を make_pairs.py の組で動かす。使い方: pmatch <pairs.txt>
#include <cstdio>
#include <fstream>
#include <string>
#include <iostream>
int PathMatchSpecW(const char16_t*, const char16_t*);
static std::u16string u(const std::string& s) { std::u16string r; for (size_t i = 0; i < s.size();) { unsigned c = (unsigned char)s[i]; int n = c < 0x80 ? 1 : c < 0xE0 ? 2 : c < 0xF0 ? 3 : 4; unsigned v = n == 1 ? c : c & (0xFF >> (n + 1)); for (int k = 1; k < n; ++k) v = v << 6 | (s[i + k] & 0x3F); i += n; if (v >= 0x10000) { v -= 0x10000; r += char16_t(0xD800 + (v >> 10)); r += char16_t(0xDC00 + (v & 0x3FF)); } else r += char16_t(v); } return r; }
int main(int, char** a) { std::ifstream f(a[1], std::ios::binary); for (std::string l; std::getline(f, l);) { size_t t = l.find('\t'); putchar(PathMatchSpecW(u(l.substr(0, t)).c_str(), u(l.substr(t + 1)).c_str()) ? '1' : '0'); } }
