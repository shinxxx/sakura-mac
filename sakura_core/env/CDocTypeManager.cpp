/*! @file */
/*
	2008.05.18 kobake CShareData から分離
*/
/*
	Copyright (C) 2008, kobake
	Copyright (C) 2018-2022, Sakura Editor Organization

	SPDX-License-Identifier: Zlib
*/

#include "StdAfx.h"
#include "CDocTypeManager.h"
#include "_main/CMutex.h"
#include "basis/CFileExt.h"
#include <Shlwapi.h>	// PathMatchSpec
#include "apiwrap/StdApi.h"
#include "env/DLLSHAREDATA.h"
#include "config/system_constants.h"
#if !defined(_WIN32)
#include "env/CShareData.h"
#if !defined(_WIN32)
#include "env/CRegexKeyword.h"
#include "sakura_rc.h"
#endif
#endif

const WCHAR* CDocTypeManager::m_typeExtSeps = LTEXT(" ;,");	// タイプ別拡張子 区切り文字
const WCHAR* CDocTypeManager::m_typeExtWildcards = LTEXT("*?");	// タイプ別拡張子 ワイルドカード

static CMutex g_cDocTypeMutex( FALSE, GSTR_MUTEX_SAKURA_DOCTYPE );

/*!
	ファイル名から、ドキュメントタイプ（数値）を取得する
	
	@param pszFilePath [in] ファイル名
	
	拡張子を切り出して GetDocumentTypeOfExt に渡すだけ．
	@date 2014.12.06 syat ワイルドカード対応。２重拡張子対応をやめる
*/
CTypeConfig CDocTypeManager::GetDocumentTypeOfPath( const WCHAR* pszFilePath )
{
	int		i;

	// ファイル名を抽出
	const WCHAR* pszFileName = pszFilePath;
	const WCHAR* pszSep = wcsrchr(pszFilePath, LCHAR('\\'));
	if (pszSep) {
		pszFileName = pszSep + 1;
	}

	for (i = 0; i < m_pShareData->m_nTypesCount; ++i){
		const STypeConfigMini* mini = nullptr;
		if( GetTypeConfigMini( CTypeConfig(i), &mini )
			&& IsFileNameMatch(mini->m_szTypeExts, pszFileName)) {
			return CTypeConfig(i);	//	番号
		}
	}
	return CTypeConfig(0);
}

/*!
	拡張子から、ドキュメントタイプ（数値）を取得する
	
	@param pszExt [in] 拡張子 (先頭の.は含まない)
	
	指定された拡張子の属する文書タイプ番号を返す．
	とりあえず今のところはタイプは拡張子のみに依存すると仮定している．
	ファイル全体の形式に対応させるときは，また考え直す．
	@date 2012.10.22 Moca ２重拡張子, 拡張子なしに対応
	@date 2014.12.06 syat GetDocumentTypeOfPathに統合
*/
CTypeConfig CDocTypeManager::GetDocumentTypeOfExt( const WCHAR* pszExt )
{
	return GetDocumentTypeOfPath(pszExt);
}

CTypeConfig CDocTypeManager::GetDocumentTypeOfId( int id )
{
	int		i;

	for( i = 0; i < m_pShareData->m_nTypesCount; ++i ){
		const STypeConfigMini* mini = nullptr;
		if( GetTypeConfigMini( CTypeConfig(i), &mini )
			&& mini->m_id == id ){
			return CTypeConfig(i);
		}
	}
	return CTypeConfig(-1);	//	ハズレ
}

[[nodiscard]] bool CDocTypeManager::GetTypeConfig(
	CTypeConfig		cDocumentType,
	STypeConfig&	type
)
{
	int n = cDocumentType.GetIndex();
	if( 0 <= n && n < m_pShareData->m_nTypesCount ){
		if( 0 == n ){
			type = m_pShareData->m_TypeBasis;
			return true;
		}else{
			LockGuard<CMutex> guard( g_cDocTypeMutex );
#if defined(_WIN32)
			 if( SendMessageAny( m_pShareData->m_sHandles.m_hwndTray, MYWM_GET_TYPESETTING, (WPARAM)n, 0 ) ){
				type = m_pShareData->m_sWorkBuffer.m_TypeConfig;
				return true;
			}
#else
			// Mac 版：プロセスは 1 つなので、タイプ別設定リストを直接読む（CControlTray::OnGetTypeSetting と同じ）（移植計画のステップ 21）
			type = *(CShareData::getInstance()->GetTypeSettingArr()[n]);
			return true;
#endif
		}
	}
	return false;
}

bool CDocTypeManager::SetTypeConfig(CTypeConfig cDocumentType, const STypeConfig& type)
{
	int n = cDocumentType.GetIndex();
	if( 0 <= n && n < m_pShareData->m_nTypesCount ){
		LockGuard<CMutex> guard( g_cDocTypeMutex );
#if defined(_WIN32)
		m_pShareData->m_sWorkBuffer.m_TypeConfig = type;
		if( SendMessageAny( m_pShareData->m_sHandles.m_hwndTray, MYWM_SET_TYPESETTING, (WPARAM)n, 0 ) ){
			return true;
		}
#else
		// Mac 版：タイプ別設定リストを直接書き換える（CControlTray::OnSetTypeSetting と同じ）（移植計画のステップ 21）
		if (0 == n) {
			m_pShareData->m_TypeBasis = type;
			m_pShareData->m_TypeBasis.m_nIdx = 0;
		}
		auto types = CShareData::getInstance()->GetTypeSettingArr();
		*types[n] = type;
		types[n]->m_nIdx = n;
		auto& typeMini = m_pShareData->m_TypeMini[n];
		::wcscpy_s(typeMini.m_szTypeName, type.m_szTypeName);
		::wcscpy_s(typeMini.m_szTypeExts, type.m_szTypeExts);
		typeMini.m_id = type.m_id;
		typeMini.m_encoding = type.m_encoding;
		return true;
#endif
	}
	return false;
}

/*! タイプ別設定(mini)取得
	@param cDocumentType [in] ドキュメントタイプ
	@param type [out] タイプ別設定(mini)

	@retval true  正常
	@retval false 異常
*/
[[nodiscard]] bool CDocTypeManager::GetTypeConfigMini(CTypeConfig cDocumentType, const STypeConfigMini** type)
{
	int n = cDocumentType.GetIndex();
	if( 0 <= n && n < m_pShareData->m_nTypesCount ){
		*type = &m_pShareData->m_TypeMini[n];
		return true;
	}
	return false;
}

bool CDocTypeManager::AddTypeConfig(CTypeConfig cDocumentType)
{
	LockGuard<CMutex> guard( g_cDocTypeMutex );
#if defined(_WIN32)
	return FALSE != SendMessageAny( m_pShareData->m_sHandles.m_hwndTray, MYWM_ADD_TYPESETTING, (WPARAM)cDocumentType.GetIndex(), 0 );
#else
	// Mac 版：プロセスは 1 つなので、タイプ別設定リストを直接変える（CControlTray::OnAddTypeSetting と同じ）（移植計画のステップ 40）
	const int nCount = m_pShareData->m_nTypesCount;
	const int nInsert = cDocumentType.GetIndex();
	if (nCount < 0 || int(MAX_TYPES) <= nCount || nInsert <= 0 || nCount < nInsert) {	// 0:「基本」の前には入れない
		return false;
	}
	auto& types = CShareData::getInstance()->GetTypeSettings();
	auto type = std::make_unique<STypeConfig>(*types[0]);	// 基本をコピー
	type->m_id = int(::GetTickCount64() & 0x3fffffff) + nInsert * 0x10000;
	// 同じ名前のものがあったらその次にする
	int nAddNameNum = nInsert + 1;
	::swprintf_s(type->m_szTypeName, LS(STR_TRAY_TYPE_NAME), nAddNameNum);
	for (int k = 1; k < nCount; ++k) {
		if (0 == wcscmp(types[k]->m_szTypeName, type->m_szTypeName)) {
			nAddNameNum++;
			::swprintf_s(type->m_szTypeName, LS(STR_TRAY_TYPE_NAME), nAddNameNum);
			k = 0;
		}
	}
	type->m_szTypeExts[0] = LCHAR('\0');
	type->m_nRegexKeyMagicNumber = CRegexKeyword::GetNewMagicNumber();
	types.resize(nCount + 1);
	++m_pShareData->m_nTypesCount;
	for (int i = nCount; nInsert < i; --i) {
		types[i] = std::move(types[i - 1]);
		types[i]->m_nIdx = i;
		m_pShareData->m_TypeMini[i] = m_pShareData->m_TypeMini[i - 1];
	}
	type->m_nIdx = nInsert;
	// 一覧の名前も新しいタイプにする（原版はここで設定しないため、一覧に前の内容が残ることがある）
	auto& typeMini = m_pShareData->m_TypeMini[nInsert];
	::wcscpy_s(typeMini.m_szTypeName, type->m_szTypeName);
	::wcscpy_s(typeMini.m_szTypeExts, type->m_szTypeExts);
	typeMini.m_id = type->m_id;
	typeMini.m_encoding = type->m_encoding;
	types[nInsert] = std::move(type);
	return true;
#endif
}

bool CDocTypeManager::DelTypeConfig(CTypeConfig cDocumentType)
{
	LockGuard<CMutex> guard( g_cDocTypeMutex );
#if defined(_WIN32)
	return FALSE != SendMessageAny( m_pShareData->m_sHandles.m_hwndTray, MYWM_DEL_TYPESETTING, (WPARAM)cDocumentType.GetIndex(), 0 );
#else
	// Mac 版：CControlTray::OnDelTypeSetting と同じ（移植計画のステップ 40）
	const int nCount = m_pShareData->m_nTypesCount;
	const int nDelPos = cDocumentType.GetIndex();
	if (nCount <= 0 || nCount <= nDelPos || nDelPos <= 0) {
		return false;
	}
	auto& types = CShareData::getInstance()->GetTypeSettings();
	for (int i = nDelPos; i < nCount - 1; ++i) {
		types[i] = std::move(types[i + 1]);
		types[i]->m_nIdx = i;
		m_pShareData->m_TypeMini[i] = m_pShareData->m_TypeMini[i + 1];
	}
	types.resize(nCount - 1);
	m_pShareData->m_nTypesCount--;
	auto& typeMini = m_pShareData->m_TypeMini[nCount - 1];
	typeMini.m_szTypeName[0] = LCHAR('\0');
	typeMini.m_szTypeExts[0] = LCHAR('\0');
	typeMini.m_id = 0;
	return true;
#endif
}

/*!
	タイプ別拡張子にファイル名がマッチするか
	
	@param pszTypeExts [in] タイプ別拡張子（ワイルドカードを含む）
	@param pszFileName [in] ファイル名
*/
bool CDocTypeManager::IsFileNameMatch(const WCHAR* pszTypeExts, const WCHAR* pszFileName)
{
	WCHAR szWork[MAX_TYPES_EXTS];

	wcsncpy_s(szWork, pszTypeExts, _TRUNCATE);
	WCHAR* token = _wcstok(szWork, m_typeExtSeps);
	while (token) {
		if (wcspbrk(token, m_typeExtWildcards) == nullptr) {
			if (_wcsicmp(token, pszFileName) == 0) {
				return true;
			}
			const WCHAR* pszExt = wcsrchr(pszFileName, LCHAR('.'));
			if (pszExt != nullptr && _wcsicmp(token, pszExt + 1) == 0) {
				return true;
			}
		} else {
			if (PathMatchSpec(pszFileName, token) == TRUE) {
				return true;
			}
		}
		token = _wcstok(nullptr, m_typeExtSeps);
	}
	return false;
}

/*!
	タイプ別拡張子の先頭拡張子を取得する
	
	@param pszTypeExts [in] タイプ別拡張子（ワイルドカードを含む）
	@param szFirstExt  [out] 先頭拡張子
	@param nBuffSize   [in] 先頭拡張子のバッファサイズ
*/
void CDocTypeManager::GetFirstExt(const WCHAR* pszTypeExts, WCHAR szFirstExt[], int nBuffSize)
{
	WCHAR szWork[MAX_TYPES_EXTS];

	wcsncpy_s(szWork, pszTypeExts, _TRUNCATE);
	WCHAR* context = nullptr;
	WCHAR* token = wcstok_s(szWork, m_typeExtSeps, &context);
	while (token) {
		if (wcspbrk(token, m_typeExtWildcards) == nullptr) {
			wcsncpy_s(szFirstExt, nBuffSize, token, _TRUNCATE);
			return;
		}
		token = wcstok_s(nullptr, m_typeExtSeps, &context);
	}
	szFirstExt[0] = LCHAR('\0');
	return;
}

/*! タイプ別設定の拡張子リストをダイアログ用リストに変換する
	@param pszSrcExt [in]  拡張子リスト 例「.c cpp;.h」(ドットはオプション)
	@param szExt [in] リストの先頭にする拡張子 例「.h」(ドット必須)
	@return 拡張子リスト 例「*.h;*.c;*.cpp」

	@date 2014.12.06 syat CFileExtから移動
*/
sakura::wstring CDocTypeManager::ConvertTypesExtToDlgExt(const WCHAR *pszSrcExt, const WCHAR* szExt)
{
	//	2003.08.14 MIK NULLじゃなくてfalse
	if (pszSrcExt == nullptr) return LTEXT("");

	sakura::wstring destExt;
	if (szExt != nullptr && szExt[0] != LCHAR('\0')) {
		// ファイルパスがあり、拡張子ありの場合、トップに指定
		destExt.assign(LTEXT("*"));
		destExt.append(szExt);
	}

	sakura::wstring strSrcTokens = pszSrcExt;
	WCHAR* context = nullptr;
	WCHAR* token = wcstok_s(strSrcTokens.data(), m_typeExtSeps, &context);
	while( token )
	{
		if (szExt == nullptr || szExt[0] == LCHAR('\0') || wmemicmp(token, szExt + 1) != 0) {
			if (0 < destExt.length()) {
				destExt.append(LTEXT(";"));
			}
			// 拡張子指定なし、またはマッチした拡張子でない
			if (wcspbrk(token, m_typeExtWildcards) == nullptr) {
				if (LCHAR('.') == *token) {
					destExt.append(LTEXT("*"));
				}
				else {
					destExt.append(LTEXT("*."));
				}
			}
			destExt.append(token);
		}
		token = wcstok_s(nullptr, m_typeExtSeps, &context);
	}
	return destExt;
}
