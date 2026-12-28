/*! @file
	@brief Mac 版だけの界面の文字列の番号（1.0.2）

	原版にない言葉を、原版の LS( STR_xxx ) と同じように界面の言語（日本語・英語・中国語）で出すためのもの。
	文字列は macos/tools/l10n/rc_supplement.json に書く（macos/tools/rc_strings.py が原版の文字列と一緒に表にする）。
	番号は原版の sakura_rc.h（1～40000 くらい）と重ならないようにする。

	Copyright (C) 2026, Sakura Editor Organization
	SPDX-License-Identifier: Zlib
*/
#pragma once

#define STR_MAC_GREP_REGEX_TIMEOUT          60001	// Grep：正規表現に時間がかかりすぎた（%s はファイル）
#define STR_MAC_GREP_REPLACE_REGEX_TIMEOUT  60002	// Grep置換：同上。このファイルは置換していない
#define STR_MAC_CONVERT_TOO_LONG            60003	// 選択範囲の変換：文字が多すぎる（何も変えていない）
