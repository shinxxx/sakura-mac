#!/usr/bin/env python3
"""第 65 步〜（第 66 步でマクロ A を追加）：第 64 步の対照（compare64-windows・compare64-mac のマクロの結果）で、直した差異がなくなったかを確かめる。
使い方: check_fixed.py <compare64-windows のフォルダー> <compare64-mac のフォルダー>
直した項目（差異表の番号）ごとに、Windows 版と Mac 版の値が同じであることを確かめる。違えば終了コード 1。
直していない差異（第 66 步以降）は失敗にしないが、参考に数だけ書く。"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from compare_macro import load  # noqa: E402
from compare_menu import parse as parse_menu  # noqa: E402

# 差異表の番号 → マクロ B（WindowsCompare64B）で同じでなければならない名前
FIXED_B = {
    14: ['undo1', 'undo2', 'undo3', 'redo1', 'IsPossibleUndo'],
    15: ['ChgmodEOL(5)', 'ChgmodEOL(6)', 'ChgmodEOL(7)', 'ChgmodEOL(0)', 'ChgmodEOL(9)'],
    16: ['InsBoxText', 'InsBoxText.beyond'],
    17: ['UnindentTab', 'UnindentTab2'],
}


def macro_file(root, name):
    return os.path.join(root, 'macros', name, name + '.txt')


def split(d):
    """dialog= の行と、それ以外"""
    dialogs = [v for k, v in d.items() if k == 'dialog' or k.startswith('dialog#')]
    values = {k: v for k, v in d.items() if not (k == 'dialog' or k.startswith('dialog#'))}
    return values, dialogs


def normalize(text):
    """対話の文字を比べられる形に：前のパス（Windows の D:\\… と Mac の /…）を除き、改行（<LF>）を除く
    （Mac 版は NSAlert の見出しと本文に分けるので改行の位置が違う。差異表 52「故意不同」）"""
    if 'このファイルを文字コード' in text:
        text = text[text.index('このファイルを文字コード'):]
    return re.sub(r'<LF>', '', text).strip()


# 第 67 步：メインメニュー（menu-main.txt の sample.cpp）で同じでなければならない機能番号
MENU_TITLE_SAME = {
    23: ['31100', '31101', '31102', '31103', '31104'],	# 表示中のツールバーを隠す／ツールバーを表示 等
    25: ['31431'],										# キーワードヘルプ自動表示する／しない
    0: ['31250', '31251', '31252', '31253', '31310', '31311', '31312'],	# キーマクロ・分割（以前から。ダンプの順を直した）
}
MENU_GRAYED_SAME = {
    26: ['30909'],		# 検索開始位置へ戻る
    27: ['31251'],		# キーマクロの保存
    28: ['sub:登録済みマクロ'],
}
# 差異表「做不到」1〜7：Mac 版のメニューには出さない
MENU_HIDDEN = ['30170', '30171', '30197', '30198', '31456', '31457', '31270', '31271', '31450', '31451', '32017']


def check_menu(win, mac):
    ng = []
    w = parse_menu(os.path.join(win, 'menu-main.txt'), 'sample.cpp')
    m = parse_menu(os.path.join(mac, 'menu-main.txt'), 'sample.cpp')

    def by_key(items):
        d = {}
        for path, plain, key, flags, fid in items:
            k = 'sub:' + plain if fid == 'sub' else fid
            if k and k not in d:
                d[k] = (plain, flags)
        return d
    wd, md = by_key(w), by_key(m)
    for no, keys in MENU_TITLE_SAME.items():
        for k in keys:
            a, b = wd.get(k, (None,))[0], md.get(k, (None,))[0]
            if a is None or a != b:
                ng.append('%d: menu #%s windows=%r mac=%r' % (no, k, a, b))
    # 24：折り返し桁数（桁数は窓の幅で違う。「折り返し桁数: N 桁（右端）」の形）
    a, b = wd.get('31140', ('',))[0], md.get('31140', ('',))[0]
    if re.sub(r'\d+', 'N', a) != re.sub(r'\d+', 'N', b) or 'N' not in re.sub(r'\d+', 'N', b):
        ng.append('24: menu #31140 windows=%r mac=%r' % (a, b))
    for no, keys in MENU_GRAYED_SAME.items():
        for k in keys:
            if k not in wd or k not in md:
                ng.append('%d: menu %s missing windows=%s mac=%s' % (no, k, k in wd, k in md))
            elif ('grayed' in wd[k][1]) != ('grayed' in md[k][1]):
                ng.append('%d: menu %s grayed windows=%s mac=%s' % (no, k, 'grayed' in wd[k][1], 'grayed' in md[k][1]))
    for k in MENU_HIDDEN:
        if k in md:
            ng.append('hidden: menu #%s %r is shown on Mac' % (k, md[k][0]))
    # 隠した後に区切線が並んでいない
    prev = None
    for path, plain, key, flags, fid in m:
        if plain == '----' and prev is not None and prev[0] == path and prev[1] == '----':
            ng.append('hidden: two separators in %s' % path)
        prev = (path, plain)
    print('menu: %d checked' % (sum(len(v) for v in MENU_TITLE_SAME.values()) + 1 + sum(len(v) for v in MENU_GRAYED_SAME.values()) + len(MENU_HIDDEN)))
    return ng


# 第 68 步：対話框・設定画面（差異表 31〜50）。Windows 版・Mac 版の対話框のダンプ（dialogs/*.txt）で比べる
def check_dialogs(win, mac):
    from compare_dialog import load as load_dialog, norm
    ng = []
    checked = [0]

    def pages(root, name):
        path = os.path.join(root, 'dialogs', name + '.txt')
        return load_dialog(path) if os.path.exists(path) else None

    def ctrls(d, page=''):
        if d is None:
            return []
        if page and page not in d:
            page = next((k for k in d if k.split(' ')[0] == page.split(' ')[0]), page)
        return d.get(page, {}).get('ctrls', [])

    def by_id(cs, cid):
        return next((c for c in cs if c.get('id') == str(cid)), None)

    def by_text(cs, text):
        return next((c for c in cs if norm(c.get('text', '')) == text), None)

    def same(no, what, a, b):
        checked[0] += 1
        if a != b:
            ng.append('%d: %s windows=%r mac=%r' % (no, what, a, b))

    def dlu_x(c):
        return float(c['dlu'].split(',')[0]) if c and 'dlu' in c else None

    # 31：検索・置換・指定行へジャンプ・文字コードの指定・バージョン情報：原版の「(&W)」は Mac も「(W)」
    for name in ['F_SEARCH_DIALOG', 'F_REPLACE_DIALOG', 'F_JUMP_DIALOG', 'F_CHG_CHARSET', 'F_ABOUT']:
        w, m = ctrls(pages(win, name)), ctrls(pages(mac, name))
        mac_texts = set(norm(c.get('text', '')) for c in m)
        for c in w:
            t = norm(c.get('text', ''))
            if re.search(r'\(\w\)', c.get('text', '').replace('&', '')) and '(&' in c.get('text', ''):
                checked[0] += 1
                if t not in mac_texts:
                    ng.append('31: %s %r is not on Mac' % (name, t))
    # 32：タグジャンプ一覧の「キーワード」（検索の後は STR_DLGTAGJMP_LIST1）
    w, m = ctrls(pages(win, 'F_TAGJUMP_KEYWORD')), ctrls(pages(mac, 'F_TAGJUMP_KEYWORD'))
    same(32, 'IDC_STATIC_KEYWORD', (by_id(w, 1493) or {}).get('text'), (by_id(m, 'IDC_STATIC_KEYWORD') or {}).get('text'))
    # 33・34：指定行へジャンプの上下ボタン、PL/SQL の 3 つのラベルの灰色
    w, m = ctrls(pages(win, 'F_JUMP_DIALOG')), ctrls(pages(mac, 'F_JUMP_DIALOG'))
    same(33, 'spin enabled', [c.get('enabled') for c in w if c.get('class') == 'msctls_updown32'],
         [c.get('enabled') for c in m if c.get('kind') == 'stepper'])
    for wid, text in [(1344, 'テキストの'), (1345, '行目をブロックの1行目とする'), (1346, '検出されたPL/SQLパッケージのブロックから選択(S)')]:
        same(34, text, (by_id(w, wid) or {}).get('enabled'), (by_text(m, text) or {}).get('enabled'))
    # 35：ウィンドウの位置と大きさ：未設定の X は「-0」、幅・高さは今の窓口の大きさ、上下ボタンは使える
    w, m = ctrls(pages(win, 'IDD_WINPOSSIZE')), ctrls(pages(mac, 'IDD_WINPOSSIZE'))
    same(35, 'IDC_EDIT_WX', (by_id(w, 1310) or {}).get('text'), (by_id(m, 'IDC_EDIT_WX') or {}).get('text'))
    for wid, mid in [(1315, 'IDC_EDIT_SX'), (1317, 'IDC_EDIT_SY')]:
        v = (by_id(m, mid) or {}).get('text', '')
        checked[0] += 1
        if not (v.isdigit() and int(v) > 100):
            ng.append('35: %s mac=%r (windows=%r: 今の窓口の大きさ)' % (mid, v, (by_id(w, wid) or {}).get('text')))
    same(35, 'spin enabled', [c.get('enabled') for c in w if c.get('class') == 'msctls_updown32'],
         [c.get('enabled') for c in m if c.get('kind') == 'stepper'])
    # 36：DIFF差分表示の一覧の灰色
    w, m = ctrls(pages(win, 'F_DIFF_DIALOG')), ctrls(pages(mac, 'F_DIFF_DIALOG'))
    same(36, 'IDC_LIST_DIFF_FILES enabled', (by_id(w, 1422) or {}).get('enabled'), (by_id(m, 'IDC_LIST_DIFF_FILES') or {}).get('enabled'))
    # 37・39：ファイルツリーのコピー、ブックマーク一覧・ファイルツリーの「順序」の項目
    for name in ['F_FILETREE', 'F_BOOKMARK_VIEW', 'F_OUTLINE']:
        w, m = ctrls(pages(win, name)), ctrls(pages(mac, name))
        if name == 'F_FILETREE':
            same(37, name + ' IDC_BUTTON_COPY enabled', (by_id(w, 1149) or {}).get('enabled'), (by_id(m, 'IDC_BUTTON_COPY') or {}).get('enabled'))
        same(39, name + ' IDC_COMBO_nSortType count', (by_id(w, 1116) or {}).get('count'), (by_id(m, 'IDC_COMBO_nSortType') or {}).get('count'))
    # 40：プロファイルマネージャー：「(default)*」と「デフォルト解除」
    w, m = ctrls(pages(win, 'F_PROFILEMGR')), ctrls(pages(mac, 'F_PROFILEMGR'))
    same(40, 'IDC_LIST_PROFILE', (by_id(w, 1673) or {}).get('items'), '|'.join(re.sub(r'^row \*?', '', r) for r in (by_id(m, 'IDC_LIST_PROFILE') or {}).get('rows', [])))
    same(40, 'IDC_BUTTON_PROF_DEFCLEAR enabled', (by_id(w, 1679) or {}).get('enabled'), (by_id(m, 'IDC_BUTTON_PROF_DEFCLEAR') or {}).get('enabled'))
    # 41：履歴とお気に入りの管理：フォルダー・GREPファイル のタブ
    w, m = ctrls(pages(win, 'F_FAVORITE')), ctrls(pages(mac, 'F_FAVORITE'))
    for wid, mid in [(1443, 'IDC_LIST_FAVORITE_FOLDER'), (1444, 'IDC_LIST_FAVORITE_GREP_FILE')]:
        a, b = int((by_id(w, wid) or {}).get('count', '0')), int((by_id(m, mid) or {}).get('count', '0'))
        checked[0] += 1
        if (a > 0) != (b > 0):
            ng.append('41: %s count windows=%d mac=%d' % (mid, a, b))
    # 42：Grep・Grep置換：履歴は一覧を開くときに入れる（開く前は空）
    for name in ['F_GREP_DIALOG', 'F_GREP_REPLACE_DLG']:
        w, m = ctrls(pages(win, name)), ctrls(pages(mac, name))
        for wid, mid in [(1013, 'IDC_COMBO_TEXT'), (1117, 'IDC_COMBO_FOLDER'), (1115, 'IDC_COMBO_FILE'),
                         (1735, 'IDC_COMBO_EXCLUDE_FILE'), (1734, 'IDC_COMBO_EXCLUDE_FOLDER')]:
            same(42, name + ' ' + mid + ' count', (by_id(w, wid) or {}).get('count'), (by_id(m, mid) or {}).get('count'))
    # 43〜46：共通設定
    wo, mo = pages(win, 'F_OPTION'), pages(mac, 'F_OPTION')
    same(43, 'IDC_MACROPATH count', (by_id(ctrls(wo, '16'), 1308) or {}).get('count'), (by_id(ctrls(mo, '16'), 'IDC_MACROPATH') or {}).get('count'))
    same(44, 'window page spin enabled', [c.get('enabled') for c in ctrls(wo, '1') if c.get('class') == 'msctls_updown32'],
         [c.get('enabled') for c in ctrls(mo, '1') if c.get('kind') == 'stepper'])
    for text, x in [('分ごと', 250), ('個までとする', 151)]:	# 原版テンプレート IDD_PROP_FILE の x
        v = dlu_x(by_text(ctrls(mo, '7'), text))
        checked[0] += 1
        if v is None or abs(v - x) > 1.5:
            ng.append('45: %s dlu x=%r (template %d)' % (text, v, x))
    kw = by_id(ctrls(mo, '14'), 'IDC_LIST_KEYWORD') or {}
    checked[0] += 1
    if int(kw.get('multicolumn', '1')) < 2 or kw.get('count') != (by_id(ctrls(wo, '14'), 1165) or {}).get('count'):
        ng.append('46: IDC_LIST_KEYWORD multicolumn=%r count=%r' % (kw.get('multicolumn'), kw.get('count')))
    # 48〜50：タイプ別設定
    wt, mt = pages(win, 'F_OPTION_TYPE'), pages(mac, 'F_OPTION_TYPE')
    w1, m1 = ctrls(wt, '1'), ctrls(mt, '1')
    for wid, mid in [(1205, 'IDC_EDIT_LINECOMMENTPOS'), (1207, 'IDC_EDIT_LINECOMMENTPOS2'), (1209, 'IDC_EDIT_LINECOMMENTPOS3')]:
        same(48, mid + ' enabled', (by_id(w1, wid) or {}).get('enabled'), (by_id(m1, mid) or {}).get('enabled'))
    same(48, 'color page spin enabled', [c.get('enabled') for c in w1 if c.get('class') == 'msctls_updown32'],
         [c.get('enabled') for c in m1 if c.get('kind') == 'stepper'])
    w5, m5 = ctrls(wt, '5'), ctrls(mt, '5')
    for wid, mid in [(1531, 'IDC_FRAME_KEYHELP'), (1532, 'IDC_LIST_KEYHELP')]:
        same(49, mid + ' enabled', (by_id(w5, wid) or {}).get('enabled'), (by_id(m5, mid) or {}).get('enabled'))
    # 50：行番号の桁数の欄の幅（原版も上下ボタンの分だけ縮む：Windows の幅 ÷ 1 単位の画素）
    wpage = wt.get(next((k for k in wt if k.startswith('2 ')), ''), {}) if wt else {}
    wc, mc = by_id(ctrls(wt, '2'), 1689), by_id(ctrls(mt, '2'), 'IDC_EDIT_LINENUMWIDTH')
    checked[0] += 1
    try:
        pxw = float(re.search(r'px=(\d+)', wpage.get('size', '')).group(1))
        ww = float(wc['px'].split(',')[2]) * 302 / pxw	# IDD_PROP_WINDOW の幅 302
        mw = float(mc['dlu'].split(',')[2])
        if abs(ww - mw) > 2:
            ng.append('50: IDC_EDIT_LINENUMWIDTH width windows=%.1f mac=%.1f' % (ww, mw))
    except (AttributeError, KeyError, TypeError, ValueError, ZeroDivisionError) as e:
        ng.append('50: %r' % e)
    print('dialogs: %d checked' % checked[0])
    return ng


def main():
    win, mac = sys.argv[1], sys.argv[2]
    ng = []
    # 第 66 步：マクロ A（カーソル移動・スクロール・選択・ルーラーの桁。差異表の 2〜13）は全部の値が同じ
    wa, ma = split(load(macro_file(win, 'WindowsCompare64A')))[0], split(load(macro_file(mac, 'WindowsCompare64A')))[0]
    for name in list(wa) + [k for k in ma if k not in wa]:
        if wa.get(name) != ma.get(name):
            ng.append('66: A %s windows=%r mac=%r' % (name, wa.get(name), ma.get(name)))
    print('macro A: %d values, %d different' % (len(wa), sum(1 for k in set(wa) | set(ma) if wa.get(k) != ma.get(k))))
    wb, mb = load(macro_file(win, 'WindowsCompare64B')), load(macro_file(mac, 'WindowsCompare64B'))
    for no, names in FIXED_B.items():
        for name in names:
            a, b = wb.get(name), mb.get(name)
            if a is None or a != b:
                ng.append('%d: B %s windows=%r mac=%r' % (no, name, a, b))

    wf, mf = load(macro_file(win, 'WindowsCompare64F')), load(macro_file(mac, 'WindowsCompare64F'))
    (wv, wd), (mv, md) = split(wf), split(mf)
    # 18・19：宏 FileOpen を同じ窓口で読み、前回と違う文字コードを問い合わせる → 読んだ文字・保存したバイトが全部同じ
    for name in list(wv) + [k for k in mv if k not in wv]:
        if wv.get(name) != mv.get(name):
            ng.append('18/19: F %s windows=%r mac=%r' % (name, (wv.get(name) or '')[:160], (mv.get(name) or '')[:160]))
    ask = '前回と同じ文字コードを使いますか'
    if sum(ask in d for d in wd) != sum(ask in d for d in md):
        ng.append('19: 前回の文字コードの問い合わせの数 windows=%d mac=%d' % (sum(ask in d for d in wd), sum(ask in d for d in md)))
    # 20：保存の後に「セーブ時の変換により失われました」を出さない
    lost = [d for d in md if 'セーブ時の変換' in d]
    if lost:
        ng.append('20: 保存の後のメッセージ %d 回' % len(lost))
    # 21：上書き保存で「書類は移動されました」を出さない（英語・日本語・中国語の macOS）
    moved = [d for d in md if re.search(r'has been moved|移動されました|已被移动', d)]
    if moved:
        ng.append('21: %s' % moved[0][:160])

    # 参考：対話の並び（正規化して）
    nw, nm = [normalize(d) for d in wd if d], [normalize(d) for d in md if d]
    print('dialogs windows=%d mac=%d same-sequence=%s' % (len(nw), len(nm), nw == nm))
    if nw != nm:
        for i in range(max(len(nw), len(nm))):
            a = nw[i] if i < len(nw) else '(なし)'
            b = nm[i] if i < len(nm) else '(なし)'
            if a != b:
                print('  dialog %d\n    windows: %s\n    mac:     %s' % (i + 1, a[:150], b[:150]))
    ng += check_menu(win, mac)
    ng += check_dialogs(win, mac)
    for line in ng:
        print('NG ' + line)
    print('fixed items: %s' % ('NG' if ng else 'OK'))
    return 1 if ng else 0


if __name__ == '__main__':
    sys.exit(main())
