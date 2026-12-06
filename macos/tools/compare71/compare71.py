#!/usr/bin/env python3
"""第 71 步：対話框・設定画面で、チェック・ラジオ・ドロップダウンを 1 つずつ操作したときの
ほかの控件の変わり方（使える・見える・チェック）を Windows 版（windows-dump71.ps1）と Mac 版（Step71DumpTests）で比べる。
使い方: compare71.py <windows toggles/> <mac toggles/> <出力 TSV>
出力：対話框, ページ, 操作した控件, 種類, 変わった控件, windows, mac
  base 行の違い（最初の状態）は「(最初)」として出す。片方にしかない操作は「操作できない」と出す。"""
import os, re, sys, glob, collections
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'compare64'))
import rcparse
from compare_dialog import norm

IDS = rcparse.ids()

def load(path):
    pages = collections.OrderedDict()
    cur = None
    last = None
    for line in open(path, encoding='utf-8-sig'):
        line = line.rstrip('\n')
        if line.startswith('page '):
            m = re.match(r'page (\d+) (.*)', line)
            cur = {'index': int(m.group(1)), 'title': m.group(2), 'base': {}, 'toggles': collections.OrderedDict()}
            pages[norm(m.group(2)) if m.group(2) != '-' else '-'] = cur
        elif line.startswith('base ') and cur is not None:
            cur['base'] = parse_states(line[5:])
        elif line.startswith('toggle ') and cur is not None:
            parts = line.split(' ')
            k = ' '.join(parts[1:])
            last = {'states': {}, 'popup': ''}
            cur['toggles'][k] = last
        elif line.startswith('  popup ') and last is not None:
            last['popup'] = line[8:]
        elif line.startswith('  ') and last is not None:
            last['states'] = parse_states(line[2:])
    return pages

def parse_states(s):
    """「鍵=使える,見える,チェック」を空白で区切ったもの。鍵の中の空白は Esc されないので、= の後ろの形で切る"""
    out = collections.OrderedDict()
    for m in re.finditer(r'(.+?)=(\d),(\d),(\d)(?: |$)', s):
        k = m.group(1).strip()
        out[k] = (m.group(2), m.group(3), m.group(4))
    return out

def win_name(k, mac_keys):
    base = k.rstrip("'")
    if base.startswith('S:'):
        return 'S:' + norm(base[2:]) + k[len(base):]
    try:
        i = int(base)
    except ValueError:
        return k
    names = IDS.get(i, [])
    for n in names:
        if n in mac_keys:
            return n + k[len(base):]
    return (names[0] if names else '#%d' % i) + k[len(base):]

# Mac 版の検索・置換・ジャンプ・文字コードの指定は独自の ID（SearchDialogs.swift 等）。原版の ID に直して比べる
ALIAS = {
    'findText': 'IDC_COMBO_TEXT', 'findWord': 'IDC_CHK_WORD', 'findCase': 'IDC_CHK_LOHICASE', 'findRegex': 'IDC_CHK_REGULAREXP',
    'findRegexVersion': 'IDC_STATIC_JRE32VER', 'findNotify': 'IDC_CHECK_NOTIFYNOTFOUND', 'findAutoClose': 'IDC_CHECK_bAutoCloseDlgFind',
    'findSearchAll': 'IDC_CHECK_SEARCHALL', 'findPrev': 'IDC_BUTTON_SEARCHPREV', 'findNext': 'IDC_BUTTON_SEARCHNEXT',
    'findMark': 'IDC_BUTTON_SETMARK', 'findCancel': 'IDCANCEL', 'findHelp': 'IDC_BUTTON_HELP',
    'replaceText': 'IDC_COMBO_TEXT', 'replaceText2': 'IDC_COMBO_TEXT2', 'replacePaste': 'IDC_CHK_PASTE', 'replaceWord': 'IDC_CHK_WORD',
    'replaceCase': 'IDC_CHK_LOHICASE', 'replaceRegex': 'IDC_CHK_REGULAREXP', 'replaceRegexVersion': 'IDC_STATIC_JRE32VER',
    'replaceConsecutive': 'IDC_CHECK_CONSECUTIVEALL', 'replaceNotify': 'IDC_CHECK_NOTIFYNOTFOUND',
    'replaceAutoClose': 'IDC_CHECK_bAutoCloseDlgReplace', 'replaceSearchAll': 'IDC_CHECK_SEARCHALL',
    'replaceTargetSelection': 'IDC_RADIO_REPLACE', 'replaceTargetInsert': 'IDC_RADIO_INSERT', 'replaceTargetAdd': 'IDC_RADIO_ADD',
    'replaceTargetDeleteLine': 'IDC_RADIO_LINEDELETE', 'replaceSelectedArea': 'IDC_RADIO_SELECTEDAREA', 'replaceAllArea': 'IDC_RADIO_ALLAREA',
    'replacePrev': 'IDC_BUTTON_SEARCHPREV', 'replaceNext': 'IDC_BUTTON_SEARCHNEXT', 'replaceMark': 'IDC_BUTTON_SETMARK',
    'replaceOne': 'IDC_BUTTON_REPALCE', 'replaceAll': 'IDC_BUTTON_REPALCEALL', 'replaceCancel': 'IDCANCEL', 'replaceHelp': 'IDC_BUTTON_HELP',
    'jumpLine': 'IDC_EDIT_LINENUM', 'jumpLineSpin': 'IDC_SPIN_LINENUM', 'jumpLayout': 'IDC_RADIO_LINENUM_LAYOUT', 'jumpCRLF': 'IDC_RADIO_LINENUM_CRLF',
    'jumpPlsql': 'IDC_CHECK_PLSQL', 'jumpPlsqlLine': 'IDC_EDIT_PLSQL_E1', 'jumpPlsqlLineSpin': 'IDC_SPIN_PLSQL_E1',
    'jumpPlsqlBlocks': 'IDC_COMBO_PLSQLBLOCKS', 'jumpOK': 'IDC_BUTTON_JUMP', 'jumpCancel': 'IDCANCEL', 'jumpHelp': 'IDC_BUTTON_HELP',
    'encoding': 'IDC_COMBO_CHARSET', 'codePage': 'IDC_CHECK_CP', 'bom': 'IDC_CHECK_BOM',
}

def mac_name(k):
    base = k.rstrip("'")
    if base in ALIAS:
        return ALIAS[base] + k[len(base):]
    if base.startswith('S:'):
        return 'S:' + norm(base[2:]) + k[len(base):]
    return k

def loose(k):
    return re.sub(r'\((?:&)?[A-Z0-9]\)', '', k).replace('...', '').replace('…', '').strip()

def fmt(t):
    if t is None:
        return '-'
    return '使える=%s 見える=%s チェック=%s' % t

def main():
    wdir, mdir, out = sys.argv[1:4]
    rows = []
    for wpath in sorted(glob.glob(os.path.join(wdir, '*.txt'))):
        name = os.path.basename(wpath)[:-4]
        mpath = os.path.join(mdir, name + '.txt')
        if not os.path.exists(mpath):
            rows.append((name, '', '', '', '', 'あり', 'Mac の出力なし'))
            continue
        W, M = load(wpath), load(mpath)
        for ptitle, wp in W.items():
            mp = M.get(ptitle)
            if mp is None and ptitle == '-' and len(M) == 1:
                mp = list(M.values())[0]
            if mp is None:
                rows.append((name, wp['title'], '', '', '', 'ページあり', 'ページなし'))
                continue
            mac_keys = set(mac_name(k).rstrip("'") for k in mp['base'])
            # 文字で対にする（Mac 独自の ID・アクセスキーのない文字）
            mloose = {loose(mac_name(k)): mac_name(k) for k in mp['base']}
            mb0 = {mac_name(k) for k in mp['base']}
            def wn(k):
                n = win_name(k, mac_keys)
                if n not in mb0 and n.startswith('S:') and loose(n) in mloose:
                    return mloose[loose(n)]
                return n
            mb = {mac_name(k): v for k, v in mp['base'].items()}
            wb = {wn(k): v for k, v in wp['base'].items()}
            for k, v in wb.items():
                if k in mb and mb[k] != v:
                    # 最初の状態の違い：使える・見える（チェックは第 64 步で比べた）
                    if mb[k][:2] != v[:2]:
                        rows.append((name, wp['title'], '(最初)', '', k, fmt(v), fmt(mb[k])))
            mt = {}
            for tk, tv in mp['toggles'].items():
                parts = tk.split(' ')
                mt[(mac_name(parts[0]),) + tuple(parts[1:])] = tv
            seen = set()
            for tk, tv in wp['toggles'].items():
                parts = tk.split(' ')
                key = (wn(parts[0]),) + tuple(parts[1:])
                seen.add(key)
                mv = mt.get(key)
                if mv is None:
                    rows.append((name, wp['title'], key[0], ' '.join(key[1:]), '', '操作できる', '操作できない（灰色・ない・項目が違う）'))
                    continue
                ws = {wn(k): v for k, v in tv['states'].items()}
                ms = {mac_name(k): v for k, v in mv['states'].items()}
                for k in sorted(set(ws) | set(ms)):
                    a, b = ws.get(k), ms.get(k)
                    if k not in wb and k not in ws:
                        continue
                    if k not in mb and k not in ms:
                        continue	# Mac にない控件（第 64 步で比べた）
                    if a is None and b is not None and k in wb:
                        a = None
                    # チェックはボタンだけ比べる（Mac のドロップダウンは NSButton なので state が入る）。操作した控件のチェックは比べる
                    if k != key[0]:
                        a2 = a[:2] if a else None
                        b2 = b[:2] if b else None
                        if a and b is None and k in mb and mb[k][:2] == a2: continue
                        if b and a is None and k in wb and wb[k][:2] == b2: continue
                        if a2 == b2: continue
                    if a != b:
                        # 片方だけ変わった。変わらなかった方は今の状態を「変わらない」と書く
                        rows.append((name, wp['title'], key[0], ' '.join(key[1:]), k,
                                     fmt(a) if a else '変わらない', fmt(b) if b else '変わらない'))
                if tv['popup'] or mv['popup']:
                    if bool(tv['popup']) != bool(mv['popup']):
                        rows.append((name, wp['title'], key[0], ' '.join(key[1:]), '(メッセージ)', tv['popup'] or '-', mv['popup'] or '-'))
            for key, mv in mt.items():
                if key not in seen:
                    rows.append((name, mp['title'], key[0], ' '.join(key[1:]), '', '操作できない（灰色・ない）', '操作できる'))
    with open(out, 'w', encoding='utf-8') as f:
        f.write('dialog\tpage\ttoggle\tkind\tcontrol\twindows\tmac\n')
        for r in rows:
            f.write('\t'.join(r) + '\n')
    print('%s: %d rows' % (out, len(rows)))

if __name__ == '__main__':
    main()
