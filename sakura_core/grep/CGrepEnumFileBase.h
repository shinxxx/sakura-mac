/*!	@file
	
	@brief GREP support library
	
	@author wakura
	@date 2008/04/28
*/
/*
	Copyright (C) 2008, wakura
	Copyright (C) 2018-2022, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#ifndef SAKURA_CGREPENUMFILEBASE_6B85547E_13E4_4183_AE06_B4D6395ABC88_H_
#define SAKURA_CGREPENUMFILEBASE_6B85547E_13E4_4183_AE06_B4D6395ABC88_H_
#pragma once

#include <deque>
#include <functional>
#include <string>
#include <string_view>
#include <unordered_set>
#include <utility>
#include <windows.h>
#include <string.h>
#include <tchar.h>
#include <Shlwapi.h>
#include "cxx/ResourceHolder.hpp"
#include "grep/CGrepEnumKeys.h"
#include "util/string_ex.h"

using PairGrepEnumItem = std::pair< sakura::wstring, ULONGLONG >;	// 名前と、ファイルの大きさ(バイト)
using VPGrepEnumItem = std::deque< PairGrepEnumItem >;	// 足しても、前からある要素の場所は変わらない(m_names が名前を指す)

class CGrepEnumOptions {
public:
	CGrepEnumOptions()
		:m_bIgnoreHidden(false)
		,m_bIgnoreReadOnly(false)
		,m_bIgnoreSystem(false)
	{}
	bool	m_bIgnoreHidden;
	bool	m_bIgnoreReadOnly;
	bool	m_bIgnoreSystem;
	std::function<bool()>	m_fnCanceled;	//!< 1.0.2：列挙の途中でやめるか(CANCEL_CHECK_COUNT 個ごとに呼ぶ。空なら最後まで列挙する)
	static constexpr int	CANCEL_CHECK_COUNT = 32;
};

class CGrepEnumFileBase {
private:
	VPGrepEnumItem m_vpItems;
	std::unordered_set< sakura::wstring_view > m_names;	//!< m_vpItems の名前。1.0.2：何万個もあるフォルダーで、1 つごとに全部と比べると数の 2 乗の時間がかかった(卡死测试)

	using Me = CGrepEnumFileBase;

	//! 列挙の結果に足す
	void AddItem( const sakura::wstring& strName, ULONGLONG nFileSize ){
		m_names.insert( m_vpItems.emplace_back( strName, nFileSize ).first );
	}

public:
	CGrepEnumFileBase() noexcept = default;
	CGrepEnumFileBase(const Me&) = delete;
	Me& operator = (const Me&) = delete;
	CGrepEnumFileBase(Me&&) noexcept = delete;
	Me& operator = (Me&&) noexcept = delete;
	virtual ~CGrepEnumFileBase() = default;

	void ClearItems( void ){
		m_names.clear();
		m_vpItems.clear();
		return;
	}

	BOOL IsExist( sakura::wstring_view svFileName ) const {
		return m_names.contains( svFileName ) ? TRUE : FALSE;
	}

	virtual BOOL IsValid( WIN32_FIND_DATA& w32fd, LPCWSTR pFile = nullptr ){
		if( ! IsExist( pFile ? pFile : w32fd.cFileName ) ){
			return TRUE;
		}
		return FALSE;
	}

	int GetCount( void ) const {
		return (int)m_vpItems.size();
	}

	LPCWSTR GetFileName( int i ) const {
		if( i < 0 || i >= GetCount() ) return nullptr;
		return m_vpItems[ i ].first.c_str();
	}

	ULONGLONG GetFileSize( int i ) const {
		if( i < 0 || i >= GetCount() ) return 0;
		return m_vpItems[ i ].second;
	}

	int Enumerates( LPCWSTR lpBaseFolder, VGrepEnumKeys& vecKeys, CGrepEnumOptions& option, CGrepEnumFileBase* pExceptItems = nullptr ){
		int found = 0;

		// 基底フォルダーは長さの上限を設けずに扱う(固定長バッファを使わなくなったため上限が不要)
		const sakura::wstring_view svBaseFolder = lpBaseFolder ? sakura::wstring_view( lpBaseFolder ) : sakura::wstring_view();

		// 作業用バッファはループの外に置き、確保済みの領域を使い回す
		sakura::wstring strPath;
		sakura::wstring strName;
		sakura::wstring strFullPath;

		for( const auto& strKey : vecKeys ){
			// 基準フォルダーが空(絶対パスのキー)なら区切りを付けない
			strPath.assign( svBaseFolder );
			if( !svBaseFolder.empty() ){
				strPath += PATH_DELIMITER;
			}
			strPath.append( strKey );

			// strKey ==> "subdir\*.h" 等の場合に後で(ファイル|フォルダー)名に "subdir\" を連結する
			const auto keyDirPos = strKey.find_last_of( LTEXT("\\/") );
			const auto nKeyDirLen = ( sakura::wstring::npos != keyDirPos ) ? keyDirPos + 1 : 0;

			WIN32_FIND_DATA w32fd;
			HANDLE handle = ::FindFirstFile( strPath.c_str(), &w32fd );
			if( INVALID_HANDLE_VALUE == handle ){
				continue;
			}
			// 検索ハンドルをスマートポインタに入れる(途中で抜けても確実に閉じる)
			using FindFileHolder = cxx::ResourceHolder<&::FindClose>;
			FindFileHolder handleHolder{ handle };
			int nChecked = 0;
			do{
				if( 0 == ++nChecked % CGrepEnumOptions::CANCEL_CHECK_COUNT && option.m_fnCanceled && option.m_fnCanceled() ){
					return found;
				}
				if( !::PathMatchSpec( w32fd.cFileName, strKey.c_str() + nKeyDirLen ) ){
					continue;
				}
				if( option.m_bIgnoreHidden && (w32fd.dwFileAttributes & FILE_ATTRIBUTE_HIDDEN) ){
					continue;
				}
				if( option.m_bIgnoreReadOnly && (w32fd.dwFileAttributes & FILE_ATTRIBUTE_READONLY) ){
					continue;
				}
				if( option.m_bIgnoreSystem && (w32fd.dwFileAttributes & FILE_ATTRIBUTE_SYSTEM) ){
					continue;
				}
				strName.assign( strKey, 0, nKeyDirLen );
				strName.append( w32fd.cFileName );
				strFullPath.assign( svBaseFolder );
				if( !svBaseFolder.empty() ){
					strFullPath += PATH_DELIMITER;
				}
				strFullPath.append( strName );
				if( !IsValid( w32fd, strName.c_str() ) ){
					continue;
				}
				if( pExceptItems && pExceptItems->IsExist( strFullPath ) ){
					continue;
				}
				// 4GB を超えるファイルもあるので、上位 32 ビットも合わせて持つ
				const ULONGLONG nFileSize = ( static_cast<ULONGLONG>( w32fd.nFileSizeHigh ) << 32 ) | w32fd.nFileSizeLow;
				AddItem( strName, nFileSize );
				found++; // 2011.11.19
				if( pExceptItems && nKeyDirLen ){
					// フォルダーを含んだパスなら検索済みとして除外指定に追加する
					pExceptItems->AddItem( strFullPath, nFileSize );
				}
			}while( ::FindNextFile( handle, &w32fd ) );
		}
		return found;
	}
};

#endif /* SAKURA_CGREPENUMFILEBASE_6B85547E_13E4_4183_AE06_B4D6395ABC88_H_ */
