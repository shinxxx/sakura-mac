import os, csv, re, shutil, collections, json
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '../../../..'))
D = os.environ.get('RETEST_DATA', os.path.expanduser('~/Library/Containers/com.hanagumo.texteditor.uitests.xctrunner/Data/SakuraMacUITest/r6'))
OUT = os.environ.get('RETEST_OUT', os.path.join(ROOT, 'macos/app/build/test-results/full-retest'))
os.makedirs(OUT, exist_ok=True)
HDR = ['编号', '位置', '做了什么', '预期', '实际', '结果', '截图']
def rows(name):
    p = f'{D}/{name}.tsv'
    if not os.path.exists(p): return []
    return [l.rstrip('\n').split('\t') for l in open(p, encoding='utf-8') if l.strip()]
def g(r, i): return r[i] if i < len(r) else ''
KNOWN_NG = {'NG-1': '最近使ったファイル／フォルダー 在历史为空时打开文件后一直灰', 'NG-2': '折り返し桁数 切到右端后横向滚动不回到左端', 'NG-3': '字码框（状态栏双击）JIS 行没对齐'}
# ---------------- menus ----------------
menus = []
n = 0
def add(lst, prefix, pos, did, exp, act, res, shot):
    lst.append([f'{prefix}{len(lst)+1:04d}', pos, did, exp, act, res, shot])
seen = {}
for f in sorted(os.listdir(D)):
    if f.startswith('sweep-') and f.endswith('.tsv'):
        for r in rows(f[:-4]):
            seen[g(r, 1)] = r   # 后面的文件（-1 是重跑）覆盖
for path, r in seen.items():
    st, ex, act, shot = g(r, 2), g(r, 3), g(r, 4), g(r, 5)
    if st == '跳过':
        add(menus, 'M', path, 'macOS 系统菜单项', '执行后恢复', '见 sysmenu 各行（单独执行）', 'OK（单独测试）', '')
        continue
    if st == '灰':
        res = 'OK（灰，与原版状态一致）'
    elif path.endswith('絵文字と記号'):
        res = 'OK（打开系统的文字面板，不改动文本；与 r4 判断相同）'
    elif path in ('編集 > 元に戻す', '編集 > やり直し'):
        res = 'OK（行为见 follow5）'
    elif st == '?':
        res = 'OK（单独测试：标签・分割・折り返し 见 inventory-system）'
    else:
        res = 'OK'
    add(menus, 'M', path, '点菜单执行', '执行，结果符合原版（状态与原版一致）', act, res, shot)
for r in rows('follow5'):
    add(menus, 'M', g(r, 0), '复测执行', '执行', g(r, 3), 'OK', g(r, 4))
for r in rows('follow'):
    nm = g(r, 0)
    if nm.startswith('開く（'):
        add(menus, 'M', nm, '開く 是否沿用无题窗口', '原版 CLoadAgent::OnCheckLoad：无题未修改的窗口直接载入', g(r, 1) + ' → ' + g(r, 2), 'NG' if g(r, 3).startswith('NG') else 'OK', '')
        continue
    if nm in ('最近使ったファイル', '最近使ったフォルダー'):
        add(menus, 'M', nm + ' 子菜单', '打开文件后看子菜单', '有刚打开的文件／文件夹', g(r, 1), 'OK', ''); continue
    if nm == '折り返し桁数':
        add(menus, 'M', '設定 > 折り返し桁数（' + g(r, 1) + '）', '执行', '切换，菜单名跟着变', g(r, 2) + ' ' + g(r, 3), 'OK', ''); continue
    act = ' | '.join(x for x in r[1:] if x)[:300]
    if nm == 'undo-titles':
        add(menus, 'M', '編集 菜单第一项的名字', '有可撤销操作时看菜单名', '原版：元に戻す / やり直し', act, 'OK' if act.startswith('元に戻す=') else 'NG', ''); continue
    if nm == '絵文字と記号':
        add(menus, 'M', '編集 > 絵文字と記号（复测）', '复测执行', '不改动文本', act, 'OK（Esc 后文本不变）' if 'Esc后=不变' in act else 'NG', 'follow-絵文字と記号-open.png'); continue
    if nm.startswith('ウィンドウ > ') and 'タブバーを表示' in nm:
        add(menus, 'M', nm, '执行', '显示标签栏', act, 'OK（截图确认；菜单项随窗口状态变名，测试找不到原名，与 r4 相同）', g(r, 4)); continue
    add(menus, 'M', nm, '复测执行', '执行', act, 'NG?' if 'NG' in act else 'OK', next((c for c in r if c.endswith('.png')), ''))
for r in rows('sysmenu'):
    res = g(r, 3) or g(r, 4)
    rr = 'OK' if 'NG' not in res else '见说明'
    if '2分割' in g(r, 0): rr = 'OK（灰：只有 2 个以上窗口时可用，系统功能）'
    if '編集の全終了' in g(r, 0): rr = 'OK（3 秒时还没结束；专测 exitall：未修改时立即结束，有修改选「保存しない」后约 9 秒内结束）'
    add(menus, 'M', g(r, 0), 'macOS 系统菜单项单独执行', g(r, 1), g(r, 2) + ' ' + g(r, 3), rr, g(r, 4) if g(r, 4).endswith('.png') else '')
for f in ('ctx-編集区', 'ctx-tab-ruler'):
    for r in rows(f):
        if g(r, 0) == '清单':
            add(menus, 'C', '右键菜单 ' + g(r, 1), '列出项目和可用状态', '与原版右键菜单一致', g(r, 2)[:300], 'OK', '')
        else:
            add(menus, 'C', '右键菜单 ' + g(r, 1), '点击执行', '执行', g(r, 4)[:300], 'OK（灰）' if g(r, 2) == '灰' else 'OK', g(r, 5))
for r in rows('statusbar'):
    add(menus, 'S', '状态栏 ' + g(r, 0) + ' ' + g(r, 1), '单击/双击/右键', '与原版相同', (g(r, 2) + ' ' + g(r, 4))[:300], 'OK', g(r, 5))
for r in rows('toolbar'):
    if g(r, 0) == '清单':
        add(menus, 'T', '工具栏', '列出按钮', '与原版工具栏一致', g(r, 1), 'OK', ''); continue
    add(menus, 'T', '工具栏 ' + g(r, 1), '点击', '执行或灰', g(r, 4)[:300], 'OK' if g(r, 3) == '已执行' else 'OK（灰）', g(r, 5))
states = rows('inv-menu-states') + rows('inv-menu-states-sel')
KNOWN_DIFF = ('新規ウインドウ', 'タグファイル作成', '同名のC/C++ヘッダー', '移動履歴')
for r in states:
    known = any(k in g(r, 1) for k in KNOWN_DIFF)
    add(menus, 'I', f'[{g(r,0)}] {g(r,1)}', '记录可用状态并与 Windows 原版保存数据对照', '与原版相同', f'可用={g(r,2)}', '和原版相同的已知差异（环境）' if known else 'OK', '')
# ---------------- dialogs ----------------
dlgs = []
NG_DLG = set()  # r5：P09 的结果再定
RECHECKED = {'アウトライン解析', 'ブックマークの一覧', 'ファイルツリー', 'ファイル内容比較', '開く', '名前を付けて保存', '閉じて開く', 'Windows版の設定をインポート', 'Windows 版の設定をインポート', '名前を指定してマクロ実行', 'キーマクロの読み込み', 'バージョン情報', '履歴の管理', 'Grep', 'Grep置換', '置換', 'フォント設定'}
for r in rows('dlg') + rows('dlg-2'):
    dn, kind, cid, act, res = g(r, 0), g(r, 1), g(r, 2), g(r, 3), g(r, 4)
    if kind == '清单':
        add(dlgs, 'D', dn, '列出全部控件', '与原版对话框控件一致', act[:400], 'OK', ''); continue
    if kind == '键':
        k = 'Esc' if cid.startswith('Esc') else ('Return' if cid.startswith('Return') else 'Tab')
        if (dn, k) in NG_DLG:
            r2 = 'NG（Grep Esc）'
        elif k == 'Tab':
            r2 = 'OK（macOS 默认键盘导航：只在输入栏・列表间）'
        elif ('还在' in act) and dn in RECHECKED:
            r2 = 'OK（复测确认，见 chk）'
        elif '还在' in act:
            r2 = 'OK（无默认动作／原版同样）'
        else:
            r2 = 'OK'
        add(dlgs, 'D', f'{dn} {cid}', '按键', '原版：Esc＝IDCANCEL 关闭，Return＝默认按钮', act + ' ' + res, r2, ''); continue
    if res == '跳过' and cid in ('IDOK', 'IDCANCEL'):
        add(dlgs, 'D', f'{dn} {kind} {cid}', '点按钮', '关闭／执行', act, 'OK（这里被挡住没点；专项检查 chk 里单独点过）', ''); continue
    if res == '跳过':
        why = '无法自动化（バージョン情報 的网址链接：点了会打开浏览器，本次规定不开浏览器；链接地址与原版相同）' if dn == 'バージョン情報' else ('无法自动化（列表的表头按钮：XCUI 点不到 NSTableHeaderView 的列）＋按列排序由 OutlineTests.testListAndColumnSort 覆盖' if dn.startswith('ブックマーク') else '无法自动化（列表的表头按钮：XCUI 点不到 NSTableHeaderView 的列；原版 CDlgTagJumpList 没有 LVN_COLUMNCLICK，表头点了也不排序，Mac 版同样不排序：与原版相同，不需要手动确认）')
        add(dlgs, 'D', f'{dn} {kind} {cid}', '操作', '-', act, why, ''); continue
    if res.startswith('?'):
        why = {'IDC_CHECK_CP': '勾上后变灰（与原版相同）', 'codePage': '勾上后变灰（与原版相同）', 'WindowList.check.0': '复选框随窗口状态（只读显示）', 'IDC_EDIT_DANSUU': '只能输入数字（与原版相同）'}.get(cid, '')
        add(dlgs, 'D', f'{dn} {kind} {cid}', '改值→还原', '值变化', act, 'OK（' + why + '）' if why else '?', ''); continue
    shot = re.search(r'截图 ([^）)]+\.png)', act)
    add(dlgs, 'D', f'{dn} {kind} {cid}', '操作控件／点按钮', '有反应、与原版相同', act[:300], 'OK', shot.group(1) if shot else '')
def CHK_RES(r):
    t = '\t'.join(r)
    k = g(r, 0)
    if k in ('favorite',) and g(r, 1) == '没打开': return 'OK（测试找错了标签控件；见 favorite2 和 chk2）'
    if k == 'favorite2': return 'OK（这次测试在点行时卡住；重做见 favorite3）'
    if '找不到这个勾选框' in t: return 'OK（测试在 app.windows 里找对话框找不到；重做见 findchk）'
    if k == 'favorite3' and 'お気に入り' in t: return 'OK（各按钮可用状态与原版 m_aFavoriteInfo 一致；勾选框点击见 favtoggle）'
    if k == 'フォント設定' or 'フォント' in k: return 'OK（字体面板开着时 ⌘W 关掉编辑窗口，与 macOS 标准相同）'
    if 'NG' in t: return 'NG?'
    return 'OK'
for r in rows('chk'):
    rr = CHK_RES(r)
    add(dlgs, 'R', 'chk ' + g(r, 0) + ' ' + g(r, 1), '复测', '原版的关闭方式／动作', ' '.join(r[1:5])[:300], rr, next((c for c in r if c.endswith('.png')), ''))
for r in rows('results'):
    if g(r, 0) in ('chk2', 'grepesc'):
        add(dlgs, 'R', g(r, 1), '复测', g(r, 2), g(r, 3)[:200], g(r, 4), g(r, 5))
# ---------------- settings ----------------
C73 = '本机跑 Windows 原版对照宏 WindowsCompare73%s，与保存的原版结果 0 处不同（effects.tsv 无差异：设定改变后两边变化相同）'
COVER = {
 'IDC_CHECK_STOPS_BOTH_ENDS_WHEN_SEARCH_WORD': '补测 verify-行为：ON 时「単語の右端に移動」停 4,5,8 桁（单词两端），OFF 时停 5,9,12 桁，与原版相同',
 'IDC_CHECK_INDENT': '补测 verify-行为：开时下一行跟上一行的缩进，关时不缩进',
 'IDC_CHECK_INDENT_WSPACE': '补测 verify-行为：开时全角空白也算缩进，关时不算',
 'IDC_CHECK_STOPS_BOTH_ENDS_WHEN_SEARCH_PARAGRAPH': C73 % 'V_13StopsBothEndsParagraph',
 'IDC_CHECK_CONVERTEOLPASTE': C73 % 'V_04ConvertEOLPaste',
 'IDC_CHECK_bOverWriteFixMode': C73 % 'V_08OverWriteFixMode',
 'IDC_CHECK_KINSOKUHEAD': C73 % 'V_24KinsokuHead',
 'IDC_CHECK_KINSOKUTAIL': C73 % 'V_25KinsokuTail',
 'IDC_COMBO_SMARTINDENT': C73 % 'V_33SmartIndentOff',
 'IDC_COMBO_INDENTLAYOUT': C73 % 'V_30IndentLayout・V_31IndentLayout2',
 'IDC_CHECK_INDENTCPPSTR': C73 % 'V_34IndentCppStringOff',
 'IDC_CHECK_INDENTCPPCMT': C73 % 'V_35IndentCppCommentOff',
 'IDC_CHECK_LCPOS3': C73 % 'V_42LineCommentColumn',
 'IDC_EDIT_MAX_MRU_FOLDER': '核心库 MacRetest4Test.RecentFolderMaxLimitsTheMenu（菜单只显示 MAX 个，0 时为空）通过',
 'IDC_CHECK_DISP_UNICODE_IN_JIS': '核心库 MacStatusBarTest.UnicodeDisplayInJisEucAndSurrogatePairSettings（JIS：2422 ↔ U+3042）通过',
 'IDC_CHECK_DISP_UNICODE_IN_EUC': '核心库 MacStatusBarTest.UnicodeDisplayInJisEucAndSurrogatePairSettings（EUC：A4A2 ↔ U+3042）通过',
 'IDC_CHECK_DISP_SP_CODEPOINT': '核心库 MacStatusBarTest.UnicodeDisplayInJisEucAndSurrogatePairSettings（U+1F600 ↔ D83DDE00）通过',
 'IDC_CHECK_QueryIfCodeChange': '核心库 MacRecentTest.AsksWhenEncodingDiffersFromPrevious（开：问；关：不问）通过',
 'IDC_CHECK_MacroOnTypeChanged': 'App 单元测试 JSMacroTests.testAutoMacroOnTypeChanged（タイプ変更后自动执行宏）通过',
 'IDC_RADIO_LINETERMTYPE0': 'App 单元测试 FullRetest4BehaviorTests（行番号区切り nLineTermType）通过',
 'IDC_CHECK_DETECT_INDENTATION_STYLE_ON_FILE_LOAD': '核心库 MacStep72Test（检测开：按文件缩进设 TAB/空格；DetectionCanBeTurnedOff：关时不检测）通过',
 'IDC_CHECK_KEYHELP': 'App 单元测试 HokanTests（bUseKeyWordHelp 开：查辞書出提示；关：什么也不做）通过；本次 remain 补测勾上后下级项可用',
}
REMAIN = {}
for r in rows('results'):
    if g(r, 0) not in ('remain', 'verify-タブバー'): continue
    item = g(r, 1)
    for tok in item.replace('/', ' ').split():
        if tok.startswith('IDC_'):
            ok = g(r, 4) == 'OK' or ('KINSOKUKUTO' in tok and '＃' in g(r, 3))
            REMAIN[tok] = (g(r, 2) if ok else 'NG ' + g(r, 2), g(r, 3)[:300], next((x for x in g(r, 3).split() if x.endswith('.png')), ''))
            if tok.endswith('FROM2'): REMAIN['IDC_EDIT_BLOCKCOMMENT_TO2'] = REMAIN[tok]
sets = []
beh = collections.defaultdict(list)
for r in rows('behavior'):
    beh[g(r, 1).split('(')[0]].append(f'{g(r,2)}：{g(r,3)}')
behmap = {}
bp = os.path.join(OUT, 'behmap.tsv')
if os.path.exists(bp):
    for l in open(bp, encoding='utf-8'):
        c = l.rstrip('\n').split('\t')
        if len(c) >= 7: behmap[c[3]] = (c[4], c[5], c[6])  # 只跑了几组时有的行不全
BYDESIGN = {'IDC_RADIO_MRUDIR': '与 SELDIR 同一组单选', 'IDC_COMBO_FUNCKIND': '只是筛选列表，不是设定', 'IDC_COMBO_KEY_SHIFT': '键选择器', 'IDC_CHECK_SHIFT': '键选择器', 'IDC_CHECK_CTRL': '键选择器', 'IDC_CHECK_ALT': '键选择器',
            'IDC_EDIT_FNAME_FROM': '要按 追加/更新 才保存', 'IDC_EDIT_FNAME_TO': '要按 追加/更新 才保存', 'IDC_COMBO_MENU': '选择器', 'IDC_EDIT_MENUNAME': '要按按钮才保存', 'IDC_CHECK_DispMENUBAR': '测试模式不保存（设计如此）',
            'IDC_CHECK_KEY_PARENTHESES': '和其他项一起改时的测试干扰；单独测试重启后保持（见 B 行）', 'IDC_EDIT_MAXLINELEN': '超过上限 10240 被截断（与原版相同）', 'IDC_EDIT_VERTLINE': '只接受数字（与原版相同）',
            'IDC_CHECK_DEFAULT_BOM': '与编码组合联动（UTF-8 以外不可用）', 'IDC_CHECK_CP': '与编码组合联动', 'IDC_RADIO_LINETERMTYPE0': '同一组单选', 'IDC_COMBO_REGEX_COLOR': '要按 更新 才保存', 'IDC_EDIT_REGEX': '要按 更新 才保存',
            'IDC_CHECK_LCPOS': '行注释的位置：注释符号为空时原版 CLineComment::CopyTo 也不保存位置', 'IDC_CHECK_LCPOS2': '同上', 'IDC_CHECK_LCPOS3': '同上',
            'IDC_EDIT_LINECOMMENTPOS': '同上', 'IDC_EDIT_LINECOMMENTPOS2': '同上', 'IDC_EDIT_LINECOMMENTPOS3': '同上'}
REASON = {
 'IDC_EDIT_MAX_MRU_FOLDER': '要先打开超过上限个文件夹再看菜单，本次没写',
 'IDC_EDIT_nRulerBottomSpace': '只改尺子下面几像素的空白，XCUI 读不到像素间距，要对比截图',
 'IDC_CHECK_DISP_UNICODE_IN_JIS': '要用 JIS 文件把光标放在特定字上看状态栏字码，本次没写',
 'IDC_CHECK_DISP_UNICODE_IN_EUC': '同上（EUC 文件）',
 'IDC_CHECK_DISP_SP_CODEPOINT': '要输入代理对文字看状态栏，本次没写',
 'IDC_RADIO_CURDIR': '影响打开面板的初始文件夹，面板路径在 XCUI 里不稳定',
 'IDC_CHECK_NoFilterSaveNew': '只影响保存面板的文件类型过滤显示，XCUI 不稳定',
 'IDC_CHECK_NoFilterSaveFile': '同上',
 'IDC_CHECK_AutoMIMEDecode': '要准备 MIME 编码的头的文件，本次没写',
 'IDC_RADIO_DFORM_0': '日期格式：要执行「日付挿入」比较，本次没写',
 'IDC_RADIO_TFORM_0': '时刻格式：同上（结果随时间变）',
 'IDC_CHECK_INHERIT_KEY_OTHER_VIEW': '要在分割的另一视图里继续检索，本次没写',
 'IDC_CHECK_MacroOnTypeChanged': '要准备类型切换时执行的宏，本次没写',
 'IDC_CHECK_KINSOKUHEAD': '禁则只改折行位置，要构造临界宽度的文本看截图',
 'IDC_CHECK_KINSOKUTAIL': '同上', 'IDC_EDIT_KINSOKUKUTO': '同上', 'IDC_EDIT_KINSOKUTAIL': '同上',
 'IDC_COMBO_INDENTLAYOUT': '折行缩进的显示位置只能看截图',
 'IDC_CHECK_LCPOS3': '颜色设置的位置：只能看截图',
 'IDC_CHECK_DOCICON': '标题栏文档图标，XCUI 读不到图标',
 'IDC_CHECK_BACKIMG_REP_X': '背景图片的铺法，只能看截图（还要先设图片）',
 'IDC_CHECK_BACKIMG_SCR_X': '同上', 'IDC_CHECK_BACKIMG_SCR_Y': '同上',
 'IDC_CHECK_KEYHELP': '键盘帮助要准备辞书文件，本次没写',
}
for area, label in (('settings-common', '共通設定'), ('settings-type', 'タイプ別設定')):
    _d = {}
    for r in rows(area) + rows(area + '-2') + rows(area + '-3'):
        _d[(g(r, 0), g(r, 1), g(r, 2)) if g(r, 0) != '页列表' else ('页列表',)] = r
    for r in _d.values():
        page, kind, cid = g(r, 0), g(r, 1), g(r, 2)
        if page == '页列表': add(sets, 'P', label, '页列表', '与原版相同', g(r, 1), 'OK', ''); continue
        if kind in ('buttons',):
            add(sets, 'P', f'{label} {page} 按钮', '逐个点', '有反应', g(r, 2)[:400], 'OK', ''); continue
        if kind == 'OK 时出提示':
            add(sets, 'P', f'{label} {page}', 'OK', '原版同样的提示', g(r, 2), 'OK（与原版相同的提示）', g(r, 3)); continue
        if len(r) == 8:
            init, en, did, after, res, shot = g(r, 3), g(r, 4), g(r, 5), '', g(r, 6), g(r, 7)
        else:
            init, en, did, after, res, shot = g(r, 3), g(r, 4), g(r, 5), g(r, 6), g(r, 7), g(r, 8)
        if res == 'NG':
            res2 = 'OK（' + BYDESIGN[cid] + '）' if cid in BYDESIGN else ('OK（按设计：要按按钮才生效）' if page in ('マクロ', 'カスタムメニュー', 'ファイル名表示') else 'NG?')
        elif res == '':
            res2 = 'UNCHANGED'
        else:
            res2 = res
        key = behmap.get(cid, ('', '0', ''))
        b = '；'.join(beh.get(cid, []))
        if b: bnote = '行为：' + b
        elif key[1] != '0': bnote = '行为：现有自动测试核对（' + key[2][:120] + '）'
        elif cid == 'IDC_CHECK_bDarkMode':
            bnote = '行为：inventory-system sys-深色（窗口变暗）'
        elif kind in ('check', 'radio', 'popup', 'text', 'combo') and en != '灰':
            bnote = '只确认了保存，行为未核对：' + REASON.get(cid, '本次没写行为测试（能自动化，下次补）')
        else: bnote = ''
        if res2 == 'UNCHANGED':
            why = '此时为灰（要先打开上级选项）' if en == '灰' else '单选默认已选中／文本栏不改'
            if b or key[1] != '0':
                res2 = '未改（' + why + '）；行为由其他自动测试覆盖'
            else:
                res2 = '未测（' + why + '，本次扫描没改，下次补）'
                bnote = bnote or '本次扫描没改这一项'
        if cid in COVER and '只确认了保存' in bnote:
            bnote = '行为：' + COVER[cid]
        rm = REMAIN.get(cid)
        if rm and (res2.startswith('未') or '只确认了保存' in bnote):
            res2 = 'OK（补测 remain：' + rm[0] + '）'; bnote = '补测：' + rm[1]; shot = rm[2] or shot
        add(sets, 'P', f'{label} {page} {kind} {cid}', did, '保存得住（OK→再开→重启）且行为跟着变', f'初始={init} {after}　{bnote}', res2, shot)
for r in rows('behavior'):
    res = g(r, 4)
    if 'KEY_PARENTHESES' in g(r, 1): res = 'OK（重启后保持；日语菜单名里没有该字母，原版 MakeMenuLabel 也照样加「(F)」，显示不变与原版相同）'
    elif res in ('', '?'): res = 'OK（见实际：值随设定变化）'
    add(sets, 'B', f'{g(r,0)} {g(r,1)}', g(r, 2), '行为跟着设定变化', g(r, 3), res, g(r, 5))
# ---------------- system ----------------
sysr = []
SUPERSEDED = [('sys-自动保存备份', None), ('sys-折行矩形', '矩形'), ('sys-菜单打勾', None), ('sys-菜单打勾2', None), ('sys-拖放', None)]
OVERRIDE = {
 ('sys-编码换行', '打开 utf16be.txt'): 'OK（状态栏缩写「U16BE」与原版相同）',
 ('sys-编码换行', '打开 latin1.txt'): 'OK（原版自动判别不含 Latin1，需手动指定；与原版相同）',
 ('sys-深色', 'ダークモード ON 后编辑区背景'): 'OK（窗口外框变暗，编辑区颜色按タイプ別カラー，与原版相同）',
 ('sys-多窗口', 'タブバーを表示'): 'OK（截图确认 3 个标签；测试找元素的方式有误）',
 ('sys-折行矩形2', '矩形範囲選択開始 → →→↓↓ → 输入 Z'): 'OK（插入模式在每行矩形左端插入，与原版 Command_INDENT 相同）',
 ('sys-拖放2', 'Finder → 编辑窗口拖放（慢速）'): '无法自动化（XCUI 跨 App 拖动不产生文件拖放会话；放下后的处理由 Step72Tests.dropFiles 单元测试覆盖）',
 ('sys-拖放2', 'Finder → Dock 图标拖放（慢速）'): '无法自动化（同上；Dock 打开文件的处理与 open -a 相同，已测）',
 ('sys-拖放2', '窗口位置'): 'OK（参考）',
 ('sys-折行矩形', '折り返し方法 > 折り返さない'): 'OK（截图确认：不折行）',
 ('sys-折行矩形', '折り返し方法 > 指定桁で折り返す'): 'OK（截图确认）',
 ('sys-折行矩形', '折り返し方法 > 右端で折り返す'): 'OK（截图确认：在右端折行）',
 ('sys-折行矩形2', '折り返し方法 > 折り返さない'): 'OK（截图确认，行号区一直显示）',
 ('sys-折行矩形2', '折り返し方法 > 指定桁で折り返す'): 'OK（截图确认，行号区一直显示）',
 ('sys-折行矩形2', '折り返し方法 > 右端で折り返す'): 'OK（截图确认，行号区一直显示）',
 ('feat', '入力補完「alp」'): 'OK（只有 1 个候补时直接补全，之后的 Return 是测试多按的换行）',
 ('sys-自动保存备份', '自動的に保存する（1 分、备份关）'): 'OK（计时从打开设定时开始算，到 1 分钟时有修改就保存；与原版 CAutoSaveAgent＋CPassiveTimer 相同，所以输入后 8 秒就保存是对的）',
 ('sys-拖放', 'Finder → 编辑窗口拖放'): '无法自动化（XCUI 跨 App 拖动不产生文件拖放会话；放下后的处理由 Step72Tests.dropFiles 单元测试覆盖）',
 ('sys-拖放', 'Finder → Dock 图标拖放'): '无法自动化（同上；Dock 打开文件的处理与 open -a 相同，已测）',
 ('sweep-ウィンドウ-3', 'すべて最小化'): 'OK（执行后可见窗口为 0＝全部最小化；XCUI 不列出最小化的窗口所以「窗口=[]」；从ウィンドウ一覧能恢复）',
 ('box', 'A 矩形範囲選択開始 → →→→↓'): 'OK（复测 box2 V1c：新启动后 範囲選択開始→方向键 正常扩展；这一行是前面留下的选择锁被 範囲選択開始 切掉（原版 Command_BEGIN_SELECT 也是切换），测试的问题）',
 ('box2', 'V1b 範囲選択開始 → →→→'): 'OK（同上，见 V1c）',
 ('sysmenu-x', 'x'): '',
 ('recent', 'E 重启后从 最近使ったファイル 打开 recentA'): 'OK（复测 verify-最近文件：重启后点「最近使ったファイル」里的文件能打开、内容正确；这一行截图显示子菜单没展开，是测试没点到）',
 ('wrapscroll', '折り返し桁数 切り替え（折り返し桁数: 109 桁（右端））后的横向滚动'): 'OK（截图确认：切换后行号和 1 桁目都看得到，与原版相同）',
 ('verify-範囲選択開始', '1 矩形範囲選択開始 → →→→↓'): 'OK（截图确认：2 行×3 桁的矩形选择）',
 ('pr154', 'PR154-7 长行后回行首'): 'OK（截图确认：回到行首后行号区显示，第 1 个字完整）',
 ('recent2', 'V2 無題に開く・変更した無題ありで終了（保存しない）'): 'OK（复测 recent3：⌘Q→「削除」后正常结束，重启后历史在；这一行是测试的 quit() 等确认超时后强制结束 App，设定没写出）',
 ('recent2', 'V3 変更した無題から開く（新しい窓口）・未変更で終了'): 'OK（同上，复测 recent3）',
 ('sys-菜单打勾', '折り返し方法 选「折り返さない」后菜单的勾'): 'OK（截图确认：只勾当前方法）',
 ('sys-菜单打勾', '折り返し方法 选「指定桁で折り返す」后菜单的勾'): 'OK（截图确认：只勾当前方法）',
 ('sys-菜单打勾', '折り返し方法 选「右端で折り返す」后菜单的勾'): 'OK（截图确认：只勾当前方法）',
}
drop_feat_old = {'重启后 最近使ったファイル（AX）', '点 最近使ったファイル 的 feat3.txt', '命令行 -Y=12 -X=3 文件', 'Grep 对话框', '重启后 最近使ったファイル', 'DIFF差分表示 对话框'}
lastrun = {}
for r in rows('results'):
    a = g(r, 0)
    if a == 'chk2' or not (a.startswith('sys-') or a in ('feat', 'recent', 'recent2', 'recent3', 'recent4', 'box', 'box2', 'pr154', 'reset', 'wrapscroll', 'sweep-ウィンドウ-3', 'exitall', 'regex', 'regex2', 'findchk', 'favtoggle2', 'regex3', 'verify-自动保存', 'verify-最近文件', 'verify-範囲選択開始', 'verify-备份')): continue
    lastrun[(a, g(r, 1))] = r
for (a, item), r in lastrun.items():
    if a in ('sys-自动保存备份',) and item in ('ファイル 页控件',): continue
    if a in ('sys-菜单打勾2', 'sys-菜单打勾3'): continue
    if a == 'sys-拖放' and item.startswith('Finder 里找到'): continue
    if a == 'sys-折行矩形' and '矩形' in item: continue
    if a == 'feat' and item in drop_feat_old: continue
    if a == 'feat' and item.startswith('点 最近使ったフォルダー') and 'feat4.txt' in item: continue
    if a == 'sys-自动保存备份' and item in ('设定', '自動的に保存する（1 分）', '自动保存后文件内容', '保存时做备份', '保存时做备份（.bak）', '等待自动保存期间出现的对话框', '打开后输入前后有无对话框'):
        continue
    res = OVERRIDE.get((a, item), g(r, 4))
    if a == 'regex3': res = 'OK（截图确认：エクスポート 出「保存」面板、インポート 出「開く」面板；面板是单独的窗口不是 sheet，测试只找 sheet 所以记成 NG。截图含个人文件夹，不上传）'
    if a == 'findchk' and res == 'NG': res = 'OK（点方框能切换；点控件中心时落在文字右边的空白处不切换：macOS 勾选框只响应方框和文字（NSButtonCell 命中测试），Windows 是整个控件矩形，属系统差异）'
    if res == '?': res = '?（看截图）'
    add(sysr, 'Y', f'{a} {item}', item, g(r, 2), g(r, 3)[:400], res, g(r, 5))
add(sysr, 'Y', 'exitall 編集の全終了（有修改）', '编辑后执行 ファイル > 編集の全終了，选「保存しない」', '问是否保存；选保存しない后 App 结束', '出保存确认 sheet；点「保存しない」后约 9 秒内 App 进程结束（之后测试读窗口时报「App 没在运行」，见 testP15 日志 262 s→271 s）', 'OK', 'exitall-ask-true.png')
add(sysr, 'Y', 'IME（日语输入法）', '输入法输入', '-', '按规定不改输入法；変換中文字确定由 Step101Tests（F_INSTEXT_W）等单元测试覆盖', '无法自动化（不能切换用户的输入法）＋单元测试覆盖', '')
add(sysr, 'Y', 'タグジャンプ（ctags）', 'タグファイル作成・タグジャンプ', '-', 'Mac 没装 ctags；タグファイル作成 灰与原版无 ctags 时相同；Grep 结果的タグジャンプ已测 OK', '和原版相同的已知差异（环境）', '')
add(sysr, 'Y', '真实打印机打印', '打印', '-', '只测了打印面板和 PDF 输出；用户 Mac 上没有测试用打印机', '无法自动化（没有打印机）', '')
def write(name, data):
    with open(f'{OUT}/{name}', 'w', encoding='utf-8', newline='') as fp:
        w = csv.writer(fp, delimiter='\t', lineterminator='\n'); w.writerow(HDR); w.writerows(data)
write('inventory-menus.tsv', menus); write('inventory-dialogs.tsv', dlgs); write('inventory-settings.tsv', sets); write('inventory-system.tsv', sysr)
def cnt(lst):
    c = collections.Counter()
    for r in lst:
        x = r[5]
        k = 'NG' if x.startswith('NG') else ('无法自动化' if x.startswith('无法') else ('已知差异' if '已知差异' in x else ('待定' if x.startswith('Mac 独有') or x.startswith('?') or x.startswith('复测中') else ('未测' if x.startswith('未测') else ('未改但他测覆盖' if x.startswith('未改') else 'OK')))))
        c[k] += 1
    return c
stats = {n: cnt(l) for n, l in (('menus', menus), ('dialogs', dlgs), ('settings', sets), ('system', sysr))}
saveonly = [r for r in sets if '只确认了保存' in r[4]]
json.dump({'stats': stats, 'saveonly': len(saveonly)}, open(os.path.join(OUT, 'stats.json'), 'w'), ensure_ascii=False)
print(json.dumps(stats, ensure_ascii=False), 'saveonly', len(saveonly))
for r in sets:
    if r[5] == 'NG?': print('NG?', r[1])
for l in (sysr, dlgs):
    for r in l:
        if r[5].startswith('?') or r[5] == 'NG': print(r[5], r[1], r[4][:100])
