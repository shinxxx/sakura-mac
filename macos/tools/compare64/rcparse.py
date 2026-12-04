#!/usr/bin/env python3
"""第 64 步：sakura_rc.rc（UTF-16）の DIALOGEX と sakura_rc.h の ID を読む（compare_dialog.py が使う）。"""
import re, os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))

def _read(path):
    b = open(path, 'rb').read()
    if b[:2] in (b'\xff\xfe', b'\xfe\xff'):
        return b.decode('utf-16')
    return b.decode('utf-8-sig', 'replace')

def read_rc(path=None):
    if path:
        return _read(path).replace('\r\n', '\n')
    # sakura_rc.rc（UTF-16）と sakura_rc.rc2（対話框の多く）
    return '\n'.join(_read(os.path.join(ROOT, 'sakura_core', n)) for n in ('sakura_rc.rc', 'sakura_rc.rc2')).replace('\r\n', '\n')

def ids(path=None):
    path = path or os.path.join(ROOT, 'src', 'main', 'resources', 'sakura_rc.h')
    names = {}
    for line in open(path, encoding='utf-8', errors='replace'):
        m = re.match(r'#define\s+(\w+)\s+(-?\d+)', line)
        if m:
            names.setdefault(int(m.group(2)), []).append(m.group(1))
    return names

def split_args(s):
    out, cur, q = [], '', False
    i = 0
    while i < len(s):
        c = s[i]
        if c == '"':
            if q and i + 1 < len(s) and s[i + 1] == '"':
                cur += '""'; i += 2; continue
            q = not q
        if c == ',' and not q:
            out.append(cur.strip()); cur = ''
        else:
            cur += c
        i += 1
    if cur.strip():
        out.append(cur.strip())
    return out

def unq(s):
    return s[1:-1].replace('""', '"') if s.startswith('"') and s.endswith('"') else s

TEXT_FIRST = {'LTEXT', 'RTEXT', 'CTEXT', 'PUSHBUTTON', 'DEFPUSHBUTTON', 'GROUPBOX', 'CHECKBOX', 'AUTOCHECKBOX',
              'RADIOBUTTON', 'AUTORADIOBUTTON', 'STATE3', 'AUTO3STATE', 'ICON'}
NO_TEXT = {'EDITTEXT', 'COMBOBOX', 'LISTBOX', 'SCROLLBAR'}

def dialogs(rc=None):
    rc = rc or read_rc()
    lines = rc.split('\n')
    res = {}
    i = 0
    while i < len(lines):
        m = re.match(r'^(\w+)\s+DIALOG(?:EX)?\s+(-?\d+)\s*,\s*(-?\d+)\s*,\s*(\d+)\s*,\s*(\d+)', lines[i])
        if not m:
            i += 1; continue
        name = m.group(1)
        dlg = {'size': (int(m.group(4)), int(m.group(5))), 'controls': [], 'caption': '', 'font': ''}
        i += 1
        while i < len(lines) and lines[i].strip() != 'BEGIN':
            c = re.match(r'^CAPTION\s+"(.*)"', lines[i].strip())
            if c: dlg['caption'] = c.group(1)
            f = re.match(r'^FONT\s+(.*)', lines[i].strip())
            if f: dlg['font'] = f.group(1)
            i += 1
        i += 1
        stmt = []
        while i < len(lines) and lines[i].strip() != 'END':
            l = lines[i].rstrip()
            if re.match(r'^\s+[A-Z]+\s', l) and not l.strip().startswith(('WS_', 'NOT', 'BS_', 'ES_', 'SS_', 'CBS_', 'LBS_', 'TBS_', 'UDS_', 'LVS_', 'TVS_')) and stmt:
                dlg['controls'].append(parse_ctrl(' '.join(stmt)))
                stmt = []
            if l.strip():
                stmt.append(l.strip())
            i += 1
        if stmt:
            dlg['controls'].append(parse_ctrl(' '.join(stmt)))
        res[name] = dlg
    return res

def parse_ctrl(s):
    kw, _, rest = s.partition(' ')
    a = split_args(rest)
    try:
        if kw == 'CONTROL':
            text, cid, cls, style = unq(a[0]), a[1], unq(a[2]), a[3]
            x, y, w, h = [int(v) for v in a[4:8]]
        elif kw in NO_TEXT:
            text, cid, cls, style = '', a[0], kw, ' '.join(a[5:6])
            x, y, w, h = [int(v) for v in a[1:5]]
        else:
            text, cid, cls, style = unq(a[0]), a[1], kw, ' '.join(a[6:7])
            x, y, w, h = [int(v) for v in a[2:6]]
    except (ValueError, IndexError):
        return {'kw': kw, 'raw': s}
    return {'kw': kw, 'text': text, 'id': cid, 'class': cls, 'style': style, 'rect': (x, y, w, h), 'hidden': 'NOT WS_VISIBLE' in s,
            'disabled': 'WS_DISABLED' in s}

if __name__ == '__main__':
    d = dialogs()
    print(len(d), 'dialogs')
    for k in ('IDD_PROP_GENERAL', 'IDD_ABOUT'):
        print(k, d[k]['size'], len(d[k]['controls']))
        for c in d[k]['controls'][:5]:
            print('  ', c)
