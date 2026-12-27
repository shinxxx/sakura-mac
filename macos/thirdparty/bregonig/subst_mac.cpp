/*! @file
	@brief bregonig の subst_onig（置換した結果の文字列を作る関数）の代わり（1.0.2，卡死测试）

	bregonig の subst_onig は、結果を入れる領域が足りなくなるたびに 256 文字ずつ増やして、それまでの全部を写す。長い 1 行を置換して
	結果が長くなると、文字数の 2 乗の時間がかかった（改行のない 32 MB の JSON の「,」→「,\n」が 15 秒、64 MB なら 80 秒）。
	ここの関数は領域を 1.5 倍ずつ増やす。結果は同じ。

	bregonig のソースコードは変更しない（App の「ライセンス情報」にもそう書いてある）：subst.cpp の関数は
	subst_onig_original という名前でコンパイルして（macos/core/CMakeLists.txt）、使わない。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#define _BREGEXP_

#include <windows.h>
#include <tchar.h>

#include <algorithm>
#include <memory>
#include <new>

#include <onigmo.h>
#include "bregexp.h"
#include "bregonig.h"

using namespace BREGONIG_NS;

// subst.cpp の関数
int dec2oct(int dec);
int get_right_most_captured_num(OnigRegion* region);
OnigCodePoint convert_char_case(OnigEncoding enc, OnigCodePoint c, casetype nextcase, casetype currentcase);

namespace BREGONIG_NS {

namespace {

//! 置換した結果の文字列
class CSubstResult
{
public:
	CSubstResult(OnigEncoding enc, ptrdiff_t capacity)
		: m_enc(enc)
		, m_buf(new TCHAR[capacity])
		, m_capacity(capacity)
	{
	}

	/*!	文字列を足す
		@param nextcase		[in] 最初の 1 文字の大文字・小文字（\u・\l）
		@param currentcase	[in] ほかの文字の大文字・小文字（\U・\L）
	*/
	void Append(const TCHAR* text, ptrdiff_t length, casetype nextcase = CASE_NONE, casetype currentcase = CASE_NONE)
	{
		Reserve(length);
		TCHAR* const to = &m_buf[m_length];
		if (nextcase == CASE_NONE && currentcase == CASE_NONE) {
			std::copy_n(text, length, to);
		} else {
			for (ptrdiff_t i = 0; i < length; ) {
				const OnigCodePoint c = ONIGENC_MBC_TO_CODE(m_enc, (const UChar*)(text + i), (const UChar*)(text + length));
				i += ONIGENC_CODE_TO_MBC(m_enc, convert_char_case(m_enc, c, nextcase, currentcase), (UChar*)(to + i)) / (int)sizeof(TCHAR);
				nextcase = CASE_NONE;
			}
		}
		m_length += length;
	}

	//! できた文字列を rx に渡す（空のときは渡さない。bregonig と同じ）
	void MoveTo(bregonig* rx)
	{
		if (m_length == 0) return;
		m_buf[m_length] = 0;
		rx->outendp = &m_buf[m_length];
		rx->outp = m_buf.release();
	}

private:
	//! あと length 文字（と、終わりの NUL）が入るようにする
	void Reserve(ptrdiff_t length)
	{
		if (m_length + length < m_capacity) return;
		const ptrdiff_t capacity = m_length + length + std::max<ptrdiff_t>(m_length / 2, SUBST_BUF_SIZE);
		std::unique_ptr<TCHAR[]> buf(new TCHAR[capacity]);
		std::copy_n(&m_buf[0], m_length, &buf[0]);
		m_buf = std::move(buf);
		m_capacity = capacity;
	}

	OnigEncoding				m_enc;
	std::unique_ptr<TCHAR[]>	m_buf;
	ptrdiff_t					m_capacity;
	ptrdiff_t					m_length = 0;
};

//! 置換後の文字列に \1・$&・\U などがあるとき：今の一致の分を足す
void AppendReplacement(CSubstResult& result, const bregonig* rx)
{
	REPSTR* const rep = rx->repstr;
	casetype nextcase = CASE_NONE;
	for (int i = 0; i < rep->count; ++i) {
		const repinfo& item = rep->info[i];
		if (item.nextcase != CASE_NONE) nextcase = item.nextcase;

		const ptrdiff_t number = item.dlen;		// ふつうの文字列では長さ、ほかでは括弧の番号
		const TCHAR* text = nullptr;
		ptrdiff_t length = 0;
		TCHAR octal;
		if (rep->is_normal_string(i) && number != 0) {
			text = item.startp;
			length = number;
		} else if (0 <= number && number <= rx->nparens && rx->startp[number] && rx->endp[number]) {	// \数字・$数字・$&
			text = rx->startp[number];
			length = rx->endp[number] - text;
		} else if (number == -1) {	// $+
			if (const int last = get_right_most_captured_num(rx->region); 0 < last) {
				text = rx->startp[last];
				length = rx->endp[last] - text;
			}
		} else if (10 <= number && rx->nparens < number && rep->is_backslash(i)) {	// \nnn（8 進数）
			if (const int code = dec2oct((int)number); 0 < code) {
				octal = (TCHAR)code;
				text = &octal;
				length = 1;
			}
		}
		if (length == 0) continue;
		result.Append(text, length, nextcase, item.currentcase);
		nextcase = CASE_NONE;
	}
}

} // namespace

/*!	target から targetendp までの文字列の、targetstartp より後の一致を置き換える（引数と戻り値は bregonig.h）
	@return 置き換えた数
*/
int subst_onig(bregonig* rx, const TCHAR* target, const TCHAR* targetstartp, const TCHAR* targetendp, TCHAR* msg, BCallBack callback)
{
	const TCHAR* rest = targetstartp;	// ここから後はまだ写していない
	if (regexec_onig(rx, rest, targetendp, target, 0, 1, 0, msg) <= 0) return 0;

	const ptrdiff_t length = targetendp - target;
	const ptrdiff_t replacementLength = rx->prerependp - rx->prerepp;
	try {
		CSubstResult result(rx->reg->enc, length + replacementLength + SUBST_BUF_SIZE);
		int count = 0;
		bool isEmptyMatch;
		do {
			if (length + 10 < count) {
				asc2tcs(msg, "Substitution loop", BREGEXP_MAX_ERROR_MESSAGE_LEN);
				return 0;
			}
			const TCHAR* const match = rx->startp[0];
			result.Append(rest, match - rest);
			rest = rx->endp[0];
			if (rx->pmflags & PMf_CONST) {
				result.Append(rx->prerepp, replacementLength);
			} else {
				AppendReplacement(result, rx);
			}
			++count;
			if (!(rx->pmflags & PMf_GLOBAL)) break;
			if (callback && !callback(CALLBACK_KIND_REPLACE, count, rest - target)) break;
			isEmptyMatch = rest == match;
		} while (0 < regexec_onig(rx, rest, targetendp, target, isEmptyMatch, 1, 0, msg));
		result.Append(rest, targetendp - rest);
		result.MoveTo(rx);
		return count;
	} catch (const std::bad_alloc&) {
		asc2tcs(msg, "out of space buf", BREGEXP_MAX_ERROR_MESSAGE_LEN);
		return 0;
	}
}

} // namespace BREGONIG_NS
