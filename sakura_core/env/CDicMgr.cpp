/*!	@file
	@brief CDicMgrクラス

	@author Norio Nakatani
	@date	1998/11/05 作成
*/
/*
	Copyright (C) 1998-2001, Norio Nakatani
	Copyright (C) 2002, aroka, Moca
	Copyright (C) 2003, Moca
	Copyright (C) 2006, fon
	Copyright (C) 2007, ryoji
	Copyright (C) 2018-2022, Sakura Editor Organization

	This source code is designed for sakura editor.
	Please contact the copyright holder to use this code for other purpose.
*/

#include "StdAfx.h"
#include <ctime>
#include <stdio.h>
#include "env/CDicMgr.h"
#include "mem/CMemory.h" // 2002/2/10 aroka ヘッダー整理
#include "mem/CNativeW.h"
#include "debug/CRunningTimer.h"
#include "io/CTextStream.h"
#include "util/file.h"
#include "util/string_ex.h"
#include "config/system_constants.h"

CDicMgr::CDicMgr()
{
	return;
}

/*!
	キーワードの検索
	最初に見つかったキーワードの意味を返す

	@date 2006.04.10 fon 検索ヒット行を返す引数pLineを追加
*/
BOOL CDicMgr::Search(
	const WCHAR*		pszKey,				//!< 検索キーワード
	const int			nCmpLen,			//!< 検索キーワードの長さ
	CNativeW**			ppcmemKey,			//!< 見つかったキーワード．呼び出し元の責任で解放する．
	CNativeW**			ppcmemMean,			//!< 見つかったキーワードに対応する辞書内容．呼び出し元の責任で解放する．
	const WCHAR*		pszKeyWordHelpFile,	//!< キーワードヘルプファイルのパス名
	int*				pLine				//!< 見つかったキーワードのキーワードヘルプファイル内での行番号
)
{
#ifdef _DEBUG
	CRunningTimer cRunningTimer( LTEXT("CDicMgr::Search") );
#endif
	long	i;
	constexpr auto& pszDelimit = LTEXT(" /// ");
	constexpr auto cchDelimit = int(std::size(pszDelimit)) - 1;
	WCHAR*	pszWork;
	int		nRes;
	WCHAR*	pszToken;
	const WCHAR*	pszKeySeps = LTEXT(",\0");

	/* 辞書ファイル */
	if( pszKeyWordHelpFile[0] == LCHAR('\0') ){
		return FALSE;
	}
	// 2003.06.23 Moca 相対パスは実行ファイルからのパスとして開く
	// 2007.05.19 ryoji 相対パスは設定ファイルからのパスを優先
	CTextInputStream_AbsIni in(pszKeyWordHelpFile);
	if(!in){
		return FALSE;
	}

	WCHAR	szLine[LINEREADBUFSIZE];
	for(int line=1 ; in; line++ ){	// 2006.04.10 fon
		//1行読み込み
		try{
			sakura::wstring tmp = in.ReadLineW();
			wcsncpy_s(szLine, std::size(szLine),tmp.c_str(), _TRUNCATE);
			// auto_strlcpy(szLine,tmp.c_str(), int(std::size(szLine)));
		}
		catch( const CError_TextEncoding& ){
			continue;	// 文字に変えられない行は飛ばす（第 8 次全面重测 A2：例外を捕まえる所がなく落ちていた）
		}

		pszWork = wcsstr( szLine, pszDelimit );
		if( nullptr != pszWork && szLine[0] != LCHAR(';') ){
			*pszWork = LCHAR('\0');
			pszWork += cchDelimit;

			/* 最初のトークンを取得します。 */
			WCHAR *context = nullptr;
			pszToken = wcstok_s( szLine, pszKeySeps, &context );
			while( nullptr != pszToken ){
				nRes = _wcsnicmp( pszKey, pszToken, nCmpLen );	// 2006.04.10 fon
				if( 0 == nRes ){
					int nLen = (int)wcslen(pszWork);
					for( i = 0; i < nLen; ++i ){
						if( WCODE::IsLineDelimiterBasic(pszWork[i]) ){
							pszWork[i] = LCHAR('\0');
							break;
						}
					}
					//キーワードのセット
					*ppcmemKey = new CNativeW;	// 2006.04.10 fon
					(*ppcmemKey)->SetString( pszToken );
					//意味のセット
					*ppcmemMean = new CNativeW;
					(*ppcmemMean)->SetString( pszWork );

					*pLine = line;	// 2006.04.10 fon
					return TRUE;
				}
				pszToken = wcstok_s( nullptr, pszKeySeps, &context );
			}
		}
	}
	return FALSE;
}

/*!
	入力補完の単語ファイルの行。読めないときは空

	Mac 版 1.0.2：読んだ行を覚えておき、ファイルが変わっていなければ読み直さない
	(1 文字打つたびに候補を探すので、大きい単語ファイルだと打つのが遅くなっていた)。メインスレッドだけで使う
*/
static const std::vector<sakura::wstring>& GetHokanFileLines( const WCHAR* pszKeyWordFile )
{
	static sakura::wstring s_path;		// s_lines を読んだファイル。空：覚えていない
	static ULONGLONG s_nTime = 0;
	static ULONGLONG s_nSize = 0;
	static std::vector<sakura::wstring> s_lines;

	// 相対パスは設定ファイルのフォルダーから(CTextInputStream_AbsIni と同じ)
	WCHAR szPath[_MAX_PATH]{};
	if( _IS_REL_PATH( pszKeyWordFile ) ){
		GetInidirOrExedir( szPath, pszKeyWordFile );
		pszKeyWordFile = szPath;
	}
	const auto toNumber = []( DWORD nHigh, DWORD nLow ){ return static_cast<ULONGLONG>( nHigh ) << 32 | nLow; };
	FILETIME ftWrite{};
	ULONGLONG nSize = 0;
	const HANDLE hFile = ::CreateFile( pszKeyWordFile, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
		nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr );
	if( hFile != INVALID_HANDLE_VALUE ){
		::GetFileTime( hFile, nullptr, nullptr, &ftWrite );
		DWORD nHigh = 0;
		const DWORD nLow = ::GetFileSize( hFile, &nHigh );
		nSize = toNumber( nHigh, nLow );
		::CloseHandle( hFile );
	}
	const ULONGLONG nTime = toNumber( ftWrite.dwHighDateTime, ftWrite.dwLowDateTime );
	if( hFile != INVALID_HANDLE_VALUE && !s_path.empty() && s_path == pszKeyWordFile && s_nTime == nTime && s_nSize == nSize ){
		return s_lines;
	}

	s_path.clear();
	s_lines.clear();
	CTextInputStream_AbsIni in(pszKeyWordFile);
	if(!in){
		return s_lines;
	}
	while( in ){
		try{
			s_lines.push_back( in.ReadLineW() );
		}
		catch( const CError_TextEncoding& ){
			continue;	// 文字に変えられない行は飛ばす（第 8 次全面重测 A2）
		}
	}
	in.Close();
	// 書いたばかりのファイルは覚えない(更新日時が秒単位のディスクでは、同じ秒にもう一度書かれても分からない)
	constexpr ULONGLONG nSecond = 10000000ULL;	// FILETIME の 1 秒
	const ULONGLONG nNow = ( static_cast<ULONGLONG>( std::time( nullptr ) ) + 11644473600ULL ) * nSecond;	// 1601 年から
	if( hFile != INVALID_HANDLE_VALUE && nTime + 2 * nSecond < nNow ){
		s_path = pszKeyWordFile;
		s_nTime = nTime;
		s_nSize = nSize;
	}
	return s_lines;
}

/*
||  入力補完キーワードの検索
||
||  ・指定された候補の最大数を超えると処理を中断する
||  ・見つかった数を返す
||
*/
int CDicMgr::HokanSearch(
	const WCHAR*	pszKey,
	bool			bHokanLoHiCase,	//!< 英大文字小文字を同一視する
	vector_ex<sakura::wstring>&		vKouho,	//!< [out] 候補リスト
	int				nMaxKouho,		//!< Max候補数(0==無制限)
	const WCHAR*	pszKeyWordFile
)
{
	int		nKeyLen;
	int		nRet;
	if( pszKeyWordFile[0] == LCHAR('\0') ){
		return 0;
	}

	nKeyLen = (int)wcslen( pszKey );
	for( const sakura::wstring& szLine : GetHokanFileLines( pszKeyWordFile ) ){
		if( nKeyLen > (int)szLine.length() ){
			continue;
		}

		//コメント無視
		if( szLine[0] == LCHAR(';') )continue;

		//空行無視
		if( szLine.length() == 0 )continue;

		if( bHokanLoHiCase ){	/* 英大文字小文字を同一視する */
			nRet = wmemicmp( pszKey, szLine.c_str(), nKeyLen );
		}else{
			nRet = wmemcmp( pszKey, szLine.c_str(), nKeyLen );
		}
		if( 0 == nRet ){
			vKouho.push_back( szLine );
			if( 0 != nMaxKouho && nMaxKouho <= (int)vKouho.size() ){
				break;
			}
		}
	}
	return (int)vKouho.size();
}
