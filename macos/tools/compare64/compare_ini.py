#!/usr/bin/env python3
"""第 64 步：Windows 版と Mac 版の既定の sakura.ini をキーごとに比べる。
使い方: compare_ini.py <windows default.ini> <mac default.ini>  → TSV（section, key, windows, mac）を標準出力に"""
import sys, collections

def load(path):
    raw = open(path, 'rb').read()
    for enc in ('utf-8-sig', 'utf-16', 'cp932'):
        try:
            text = raw.decode(enc)
            break
        except UnicodeDecodeError:
            continue
    data = collections.OrderedDict()
    sec = ''
    for line in text.splitlines():
        line = line.rstrip('\r')
        if line.startswith('[') and line.endswith(']'):
            sec = line[1:-1]
            continue
        if '=' in line and not line.startswith(';'):
            k, v = line.split('=', 1)
            data[(sec, k)] = v
    return data

w, m = load(sys.argv[1]), load(sys.argv[2])
print('section\tkey\twindows\tmac')
for key in list(w.keys()) + [k for k in m.keys() if k not in w]:
    a, b = w.get(key), m.get(key)
    if a != b:
        print('%s\t%s\t%s\t%s' % (key[0], key[1], '(なし)' if a is None else a, '(なし)' if b is None else b))
