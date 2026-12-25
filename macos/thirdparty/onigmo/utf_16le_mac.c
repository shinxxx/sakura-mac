/*! @file
	@brief Onigmo の UTF-16LE：対になっていないサロゲートを 1 文字（2 バイト）として扱う（Mac 版）

	サクラエディタは、文字コードに直せなかったバイト（文字化け）を U+DC80〜U+DCFF の 1 つだけで持つ。
	Onigmo の enc/utf_16le.c は対になっていないサロゲートの長さを「不正」と返し、呼び出し側はそれを
	1 バイトとして進む。1 文字の半分の所から読むことになり、大文字小文字を区別しない検索で
	違う文字を見つけたり、正規表現の命令の途中へ飛んで App が落ちたりした（第 8 次全面测试 A7）。
	Windows 版も同じライブラリだが、コンパイラが命令の表を作る方法が違うので落ちることは少ない。

	externals/Onigmo は submodule なので直さない。元のファイルをそのまま取り込み、
	長さ・コードポイント・文字の先頭を求める 3 つの関数だけをここのものに替える。
*/
/*
	Copyright (C) 2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "regenc.h"

/* 元のファイルの表は別の名前にして、関数だけを使う */
#undef OnigEncodingDefine
#define OnigEncodingDefine(f, n) static const OnigEncodingType OriginalEncoding##n
#include "enc/utf_16le.c"

static int
mac_mbc_enc_len(const UChar* p, const OnigUChar* e, OnigEncoding enc ARG_UNUSED)
{
  int len = (int)(e - p);
  if (len < 2) return ONIGENC_CONSTRUCT_MBCLEN_NEEDMORE(1);
  if (UTF16_IS_SURROGATE_FIRST(p[1]) && len >= 4 && UTF16_IS_SURROGATE_SECOND(p[3]))
    return ONIGENC_CONSTRUCT_MBCLEN_CHARFOUND(4);
  return ONIGENC_CONSTRUCT_MBCLEN_CHARFOUND(2);
}

static OnigCodePoint
mac_mbc_to_code(const UChar* p, const UChar* end, OnigEncoding enc)
{
  if (UTF16_IS_SURROGATE_FIRST(p[1]) && !(end - p >= 4 && UTF16_IS_SURROGATE_SECOND(p[3])))
    return p[1] * 256 + p[0];
  return utf16le_mbc_to_code(p, end, enc);
}

static UChar*
mac_left_adjust_char_head(const UChar* start, const UChar* s, const UChar* end, OnigEncoding enc ARG_UNUSED)
{
  if (s <= start) return (UChar* )s;
  if ((s - start) % 2 == 1) s--;
  if (s > start + 1 && s + 1 < end && UTF16_IS_SURROGATE_SECOND(s[1]) && UTF16_IS_SURROGATE_FIRST(s[-1])) s -= 2;
  return (UChar* )s;
}

/* 並びは enc/utf_16le.c の表と同じ（regenc.h の OnigEncodingTypeST） */
const OnigEncodingType OnigEncodingName(UTF_16LE) = {
  mac_mbc_enc_len,
  "UTF-16LE",   /* name */
  4,            /* max byte length */
  2,            /* min byte length */
  utf16le_is_mbc_newline,
  mac_mbc_to_code,
  utf16le_code_to_mbclen,
  utf16le_code_to_mbc,
  utf16le_mbc_case_fold,
  onigenc_unicode_apply_all_case_fold,
  utf16le_get_case_fold_codes_by_str,
  onigenc_unicode_property_name_to_ctype,
  onigenc_unicode_is_code_ctype,
  onigenc_utf16_32_get_ctype_code_range,
  mac_left_adjust_char_head,
  onigenc_always_false_is_allowed_reverse_match,
#ifdef USE_CASE_MAP_API
  onigenc_unicode_case_map,
#else
  NULL,
#endif
  0,
  ONIGENC_FLAG_UNICODE,
};
