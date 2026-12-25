/*! @file */
/*
	Copyright (C) 2018-2022, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "StdAfx.h"
#include "CDecode_UuDecode.h"
#include "charset/charcode.h"
#include "convert/convert_util2.h"
#include "util/string_ex2.h"
#include "basis/CEol.h"
#include "mem/CNativeW.h"

/* Uudecode (デコード）*/
bool CDecode_UuDecode::DoDecode( const CNativeW& pcSrc, CMemory* pcDst )
{
	const WCHAR *psrc, *pline;
	int nsrclen;
	char *pw, *pw_base;
	int nlinelen, ncuridx;
	CEol ceol;
	bool bsuccess = false;

	pcDst->Reset();
	psrc = pcSrc.GetStringPtr();
	nsrclen = pcSrc.GetStringLength();

	if( nsrclen < 1 ){
		pcDst->_AppendSz("");
		return false;
	}
	// 1 行ごとに、行の長さの分（4 文字 → 3 バイト）か、行の最初の文字が示す長さ（63 バイトまで）の大きい方まで書く。
	// 壊れたデータでは行の長さより大きな数が書いてあることがあるので、行の数 × 63 バイトも足しておく
	int nlines = 1;
	for( int i = 0; i < nsrclen; ++i ){
		if( psrc[i] == LCHAR('\n') ){
			++nlines;
		}
	}
	pcDst->AllocBuffer( (nsrclen / 4) * 3 + 10 + nlines * 63 );
	pw_base = pw = reinterpret_cast<char *>( pcDst->GetRawPtr() );

	// 先頭の改行・空白文字をスキップ
	for( ncuridx = 0; ncuridx < nsrclen; ++ncuridx ){
		WCHAR c = psrc[ncuridx];
		if( !WCODE::IsLineDelimiterBasic(c) && c != LCHAR(' ') && c != LCHAR('\t') ){
			break;
		}
	}

	// ヘッダーを解析
	pline = GetNextLineW( psrc, nsrclen, &nlinelen, &ncuridx, &ceol, false );
	if( pline == nullptr || !CheckUUHeader(pline, nlinelen, m_aFilename) ){	// nullptr：空白・改行だけだった
		pcDst->_AppendSz("");
		return false;
	}

	// ボディーを処理
	while( (pline = GetNextLineW(psrc, nsrclen, &nlinelen, &ncuridx, &ceol, false)) != nullptr ){
		if( ceol != EEolType::cr_and_lf ){
			pcDst->_AppendSz("");
			return false;
		}
		if( nlinelen < 1 ){
			pcDst->_AppendSz("");
			return false;
		}
		if( nlinelen == 1 ){
			// データの最後である場合
			if( pline[0] == LCHAR(' ') || pline[0] == LCHAR('`') || pline[0] == LCHAR('~') ){
				bsuccess = true;
				break;
			}
		}
		pw += _DecodeUU_line( pline, nlinelen, pw );
	}
	if( bsuccess == false ){
		return false;
	}

	pline += 3;  // '`' 'CR' 'LF' の分をスキップ

	// フッターを解析
	if( !CheckUUFooter(pline, nsrclen-ncuridx) ){
		pcDst->_AppendSz("");
		return false;
	}

	pcDst->_SetRawLength( pw - pw_base );
	return true;
}
