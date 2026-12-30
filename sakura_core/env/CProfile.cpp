/*!	@file
	@brief INIファイル入出力

	@author D.S.Koba
	@date 2003-10-21 D.S.Koba メンバ関数の名前と引数をそのままにしてメンバ変数，関数の中身を書き直し
	@date 2004-01-10 D.S.Koba 返値をBOOLからboolへ変更。IOProfileDataを型別の関数に分け，引数を減らす
	@date 2006-02-11 D.S.Koba 読み込み/書き出しを引数でなく，メンバで判別
	@date 2006-02-12 D.S.Koba IOProfileDataの中身の読み込みと書き出しを関数に分ける
*/
/*
	Copyright (C) 2003, D.S.Koba
	Copyright (C) 2004, D.S.Koba, MIK, genta
	Copyright (C) 2006, D.S.Koba, ryoji
	Copyright (C) 2009, ryoji
	Copyright (C) 2018-2026, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/
#include "StdAfx.h"
#include "env/CProfile.h"

#include <algorithm>
#include <map>
#include <string>
#include <string_view>
#include <vector>

#include "io/CTextStream.h"
#include "charset/CUtf8.h"		// Resource読み込みに使用
#include "basis/CEol.h"
#include "basis/CMyString.h"
#include "util/file.h"
#include "apiwrap/StdApi.h"
#if !defined(_WIN32)
#include <cerrno>
#include <fcntl.h>
#include <unistd.h>
#endif

/*!
	sakura.iniの1行を処理する．

	1行の読み込みが完了するごとに呼ばれる．
	
	@param line [in] 読み込んだ行
*/
void CProfile::_ReadOneline(
	sakura::wstring_view line
)
{
	//	空行を読み飛ばす
	if( line.empty() )
		return;

	//コメント行を読みとばす
	if (';' == line.front() || line.starts_with(LTEXT("//"))) {
		return;
	}

	// セクション取得
	if (2 < line.length() && LCHAR('[') == line.front() && LCHAR(']') == line.back()) {
		if (const auto sectionName{ line.substr(1, line.length() - 2) };
			sakura::wstring_view::npos == sectionName.find(LCHAR('='))) {
			m_ProfileData.emplace_back(sectionName);
			return;
		}
	}

	// 最初のセクション以前の行のエントリは無視
	if (m_ProfileData.empty()) {
		return;
	}

	// エントリ取得
	if (const auto pos = line.find(LCHAR('=')); sakura::wstring_view::npos != pos && 0 < pos && pos + 1 <= line.length()) {
		m_ProfileData.back().m_Entries.try_emplace(sakura::wstring{ line.substr(0, pos) }, line.substr(pos + 1));
	}
}

/*! Profileをファイルから読み出す
	
	@param pszProfileName [in] ファイル名

	@retval true  成功
	@retval false 失敗

	@date 2003-10-21 D.S.Koba STLで書き直す
	@date 2003-10-26 D.S.Koba ReadProfile()から分離
	@date 2004-01-29 genta stream使用をやめてCライブラリ使用に．
	@date 2004-01-31 genta 行の解析の方を別関数にしてReadFileをReadProfileに
		
*/
bool CProfile::ReadProfile(
	const std::optional<std::filesystem::path>& optProfilePath
) noexcept
{
	if (optProfilePath.has_value()) {
		m_ProfilePath = optProfilePath.value();
	}

	CTextInputStream in(sakura::path_to_wstring(m_ProfilePath).c_str());
	if(!in){
		return false;
	}

	try{
		sakura::wstring line;

		while (in) {
			//1行読込
			in.ReadLineW(line);

			//解析
			_ReadOneline(line);
		}
	}
	catch( ... ){
		return false;
	}

	return true;
}

/*! Profileをリソースから読み出す
	
	@param pName [in] リソース名
	@param pType [in] リソースタイプ

	@retval true  成功
	@retval false 失敗

	@date 2010/5/19 MainMenu用に作成

	1行300文字までに制限
*/
bool CProfile::ReadProfileRes( const WCHAR* pName, const WCHAR* pType, std::vector<sakura::wstring>* pData )
{
	static const BYTE UTF8_BOM[]={0xEF,0xBB,0xBF};
	HRSRC		hRsrc;
	HGLOBAL		hGlobal;
	size_t		nSize;
	char*		psMMres;
	char*		p;
	char		sLine[300+1];
	char*		pn;
	size_t		lnsz;
	sakura::wstring line;
	CMemory cmLine;
	CNativeW cmLineW;
	//m_strProfileName = L"-Res-";

	if (( hRsrc = ::FindResource( nullptr, pName, pType )) != nullptr
	 && ( hGlobal = ::LoadResource( nullptr, hRsrc )) != nullptr
	 && ( psMMres = (char *)::LockResource(hGlobal)) != nullptr
	 && ( nSize = (size_t)::SizeofResource( nullptr, hRsrc )) != 0) {
		p    = psMMres;
		if (nSize >= sizeof(UTF8_BOM) && memcmp( p, UTF8_BOM, sizeof(UTF8_BOM) )==0) {
			// Skip BOM
			p += sizeof(UTF8_BOM);
		}
		for (; p < psMMres + nSize ; p = pn) {
			// 1行切り取り（長すぎた場合切捨て）
			pn = strpbrk(p, "\n");
			if (pn == nullptr) {
				// 最終行
				pn = psMMres + nSize;
			}
			else {
				pn++;
			}
			lnsz = (pn-p)<=300 ? (pn-p) : 300;
			memcpy(sLine, p, lnsz);
			sLine[lnsz] = '\0';
			if (sLine[lnsz-1] == '\n')	sLine[--lnsz] = '\0';
			if (sLine[lnsz-1] == '\r')	sLine[--lnsz] = '\0';
			
			// UTF-8 -> UNICODE
			cmLine.SetRawDataHoldBuffer( sLine, lnsz );
			CUtf8::UTF8ToUnicode( cmLine, &cmLineW );
			line = cmLineW.GetStringPtr();

			if( pData ){
				pData->push_back(line);
			}else{
				//解析
				_ReadOneline(line);
			}
		}
	}
	return true;
}

/*! Profileをファイルへ書き出す
	
	@param pszProfileName [in] ファイル名(NULL=最後に読み書きしたファイル)
	@param pszComment [in] コメント文(NULL=コメント省略)

	@retval true  成功
	@retval false 失敗

	@date 2003-10-21 D.S.Koba STLで書き直す
	@date 2004-01-28 D.S.Koba ファイル書き込み部を分離
	@date 2009.06.24 ryoji 別ファイルに書き込んでから置き換える処理を追加
*/
bool CProfile::WriteProfile(
	const std::optional<std::filesystem::path>& optProfilePath,
	const std::optional<sakura::wstring>& optComment
)
{
	if (optProfilePath.has_value()) {
		m_ProfilePath = optProfilePath.value();
	}

	if (m_ProfilePath.empty()) {
		return false;
	}

	if (std::error_code ec; !std::filesystem::exists( m_ProfilePath.parent_path(), ec)) {
		std::filesystem::create_directories(m_ProfilePath.parent_path(), ec);	// 1.0.2：作れないとき例外にしない（この後の書き込みが失敗する。卡死测试）
	}
    
	std::vector<sakura::wstring> lines;
	if (optComment.has_value()) {
		lines.emplace_back(LTEXT(";") + optComment.value());		// //->;	2008/5/24 Uchi
		lines.emplace_back();
	}
	for(const auto& section : m_ProfileData) {
		//セクション名を書き込む
		lines.emplace_back( LTEXT("[") + section.m_Name + LTEXT("]") );
		for(const auto& [key, val] : section.m_Entries) {
			//エントリを書き込む。1 行に 1 つなので、値は最初の改行まで（続けて書くと、2 行目から後ろが別の設定やセクションとして読まれる）
			lines.emplace_back(key + LTEXT("=") + val.substr(0, val.find_first_of(LTEXT("\r\n"))));
		}
		lines.emplace_back();
	}

#if defined(_WIN32)
	// 別ファイルに書き込んでから置き換える（プロセス強制終了などへの安全対策）
	SFilePath szMirrorFile;
	SFilePath szPath;
	LPWSTR lpszName = nullptr;
	if (const auto nLen = ::GetFullPathNameW(m_ProfilePath.c_str(), int(std::size(szPath)), szPath, &lpszName);
		nLen < std::size(szPath) &&
		lpszName - szPath + 11 < std::ssize(szMirrorFile)	// path\preuuuu.TMP
	)
	{
		*lpszName = LCHAR('\0');
		szMirrorFile = GetTempFilePath(LTEXT("sak"), std::filesystem::path{ szPath });
	}

	if( !_WriteFile(szMirrorFile.empty() ? m_ProfilePath : std::filesystem::path{ szMirrorFile }, lines))
		return false;

	if( szMirrorFile[0] ){
		if (!::ReplaceFile(m_ProfilePath.c_str(), szMirrorFile, nullptr, 0, nullptr, nullptr)) {
			if (fexist(m_ProfilePath.c_str())) {
				if (!::DeleteFile(m_ProfilePath.c_str())) {
					return false;
				}
			}
			if (!::MoveFile(szMirrorFile, m_ProfilePath.c_str())) {
				return false;
			}
		}
	}

	return true;
#else
	// Mac 版：同じフォルダーの一時ファイルに書き込んでから rename で置き換える（移植計画のステップ 21）
	// rename は同じファイルシステム内なら置き換えが一度に行われるので、ReplaceFile と同じ安全対策になる
	auto mirrorPath = m_ProfilePath;
	mirrorPath += ".tmp";
	std::error_code ec;
	int reason = 0;	// 一時ファイルを使えない理由
	if (const int fd = ::open(mirrorPath.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0666); fd < 0) {
		reason = errno;
	} else {
		::close(fd);
		if (!_WriteFile(mirrorPath, lines)) {
			// 作れたのに書き切れなかった（ディスクの空きがないなど）：元のファイルはそのまま残す
			std::filesystem::remove(mirrorPath, ec);
			return false;
		}
		std::filesystem::rename(mirrorPath, m_ProfilePath, ec);
		if (!ec) {
			return true;
		}
		reason = ec.value();
		std::filesystem::remove(mirrorPath, ec);
	}
	// 隣に一時ファイルを作れない：沙盒の App は、パネルで選んだファイルそのものにしか書けない（エクスポート）。
	// 原版も一時ファイルの名前を作れないときは直接書く（第 8 次全面重测 B20）。
	// 許可・名前のほかの理由（ディスクの空きがないなど）では直接書かない：開いただけで元の中身が消えて、書けずに終わる
	if (reason != EPERM && reason != EACCES && reason != EISDIR && reason != ENAMETOOLONG) {
		return false;
	}
	return _WriteFile(m_ProfilePath, lines);
#endif
}

/*! ファイルへ書き込む
	
	@retval true  成功
	@retval false 失敗

	@date 2004-01-28 D.S.Koba WriteProfile()から分離
	@date 2004-01-29 genta stream使用をやめてCライブラリ使用に．
*/
bool CProfile::_WriteFile(
	const std::filesystem::path&	path,	//!< [in]  ファイル名
	std::span<const sakura::wstring>	lines			//!< [out] 文字列格納先
)
{
	CTextOutputStream out(sakura::path_to_wstring(path).c_str());
	if(!out){
		return false;
	}

	for(const auto &line : lines){
		// 出力
		out.WriteString(line.c_str());
		out.WriteString(LTEXT("\n"));
	}

#if !defined(_WIN32)	// Mac 版：書き切れたかを確かめる（ディスクの空きがないなど）
	if (0 != ::fflush(out.GetFp()) || 0 != ::ferror(out.GetFp())) {
		return false;
	}
#endif
	out.Close();

	return true;
}

/*! エントリ値をProfileから読み込む
	
	@retval true 成功
	@retval false 失敗

	@date 2003-10-22 D.S.Koba 作成
*/
bool CProfile::GetProfileData(
	sakura::wstring_view	sectionName,	//!< [in] セクション名
	sakura::wstring_view	entryKey,		//!< [in] エントリ名
	sakura::wstring&		strEntryValue	//!< [out] エントリ値
) const
{
	// セクション名が一致するセクションを探す
	const auto foundSection = std::ranges::find_if(m_ProfileData, [&sectionName](const auto& section) { return section.m_Name == sectionName; });
	if (foundSection == m_ProfileData.cend()) {
		return false;
	}

	// キーが一致するエントリを探す
	auto& sectionEntries = foundSection->m_Entries;
	const auto foundEntries = sectionEntries.find(entryKey);
	if (foundEntries == sectionEntries.cend()) {
		return false;
	}

	// エントリの値をコピーする
	strEntryValue = foundEntries->second;

	return true;
}

/*! エントリをProfileへ書き込む
	
	@date 2003-10-21 D.S.Koba 作成
*/
void CProfile::SetProfileData(
	sakura::wstring_view	sectionName,	//!< [in] セクション名
	sakura::wstring_view	entryKey,		//!< [in] エントリ名
	sakura::wstring_view	entryValue		//!< [in] エントリ値
)
{
	// セクション名が一致するセクションがない場合、空のセクションを追加する
	if (const auto iter = std::ranges::find_if(m_ProfileData, [&sectionName](const auto& section) { return section.m_Name == sectionName; }); iter == m_ProfileData.cend()) {
		m_ProfileData.emplace_back(sectionName);
	}

	// セクション名が一致するセクションを探す
	auto foundSection = std::ranges::find_if(m_ProfileData, [&sectionName](const auto& section) { return section.m_Name == sectionName; });
	if (foundSection == m_ProfileData.end()) {
		return;
	}

	// エントリに指定された値を書き込む
	foundSection->m_Entries[sakura::wstring(entryKey)] = entryValue;
}

void CProfile::DUMP( void )
{
#if ENABLE_DEBUG_DUMP

	//	2006.02.20 ryoji: MAP_STR_STR_ITER削除時の修正漏れによるコンパイルエラー修正
	MYTRACE( LTEXT("\n\nCProfile::DUMP()======================") );
	for (const auto& section : m_ProfileData) {
		MYTRACE( LTEXT("\n■strSectionName=%ls"), section.m_Name.c_str() );
		for (const auto& [key, val] : section.m_Entries) {
			MYTRACE( LTEXT("\"%ls\" = \"%ls\"\n"), key.c_str(), val.c_str() );
		}
	}
	MYTRACE( LTEXT("========================================\n") );
	
#endif // if ENABLE_DEBUG_DUMP

	return;
}
