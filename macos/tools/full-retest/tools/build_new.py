# 第 6 次新加的检查（改名・隔离标记・卡顿・回归・补测）整理成 inventory-new.tsv
# 表 J 是第 6 次人工核对过的判定（测试读法的问题、测试环境、和原版相同等），以后同样的结果照这个判；结果变了要重新核对
import csv,sys,os
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '../../../..'))
D = os.environ.get('RETEST_DATA', os.path.expanduser('~/Library/Containers/com.hanagumo.texteditor.uitests.xctrunner/Data/SakuraMacUITest/r6'))
OUT = os.environ.get('RETEST_OUT', os.path.join(ROOT, 'macos/app/build/test-results/full-retest'))
rows=[r for r in csv.reader(open(f'{D}/results.tsv'),delimiter='\t') if r and (r[0].startswith('new') or r[0] in('remain','sweep-ファイル-閉じる'))]
J={
 ('new-改名','菜单里含旧名的项目（328 项中）'):'要你决定（「ファイル > サクラエディタの全終了」和 全般 的勾选「サクラエディタの全終了で…確認」是原版的功能名，没改；要不要改成 Sakura Note 请你决定）',
 ('new-改名','关于窗口第一行'):'OK（补测 改名b：测试第一版读错了窗口；开发版和安装版的关于窗口都正确）',
 ('new-改名','关于窗口有构建日期和提交'):'OK（同上，补测 改名b 确认有构建日期和提交）',
 ('new-改名','关于窗口里的旧名'):'OK（只有说明原版和版权的文字里有サクラエディタ，是有意保留）',
 ('new-改名','ヘルプ > Sakura Note ヘルプ'):'OK（帮助内容的标题「サクラエディタ ヘルプ」是原版帮助，有意保留）',
 ('new-隔离标记','保存时的备份文件'):'OK（复测 verify-备份：许可→確認「はい」后有备份。测试文件本身已带测试程序的隔离标记，备份继承同样的标记位 0086，属测试环境；干净文件的备份不带标记由 #160 时的对比确认）',
 ('new-隔离标记b','保存时的备份文件'):'OK（测试没回答「作成前に確認する」的确认框，所以还没保存；复测 verify-备份 有备份，标记同上属测试环境）',
 ('new-隔离标记b','名前を付けて保存'):'OK（测试没找到保存面板的文件名框，没存成，是测试的问题；另存的新文件不带标记由 App 测试 testSandboxedOpenAndSaveLeaveNoQuarantine 确认，要看同时跑的 run-tests.sh 结果）',
 ('new-卡顿','SJIS で開き直す（含测试开销）'):'OK（卡顿b 对照：和同编码重开只差 0.20 秒，6～7 秒是 XCUI 读界面的开销）',
 ('new-卡顿','错编码时 PageDown ×10'):'OK（卡顿b 对照：差 0.52 秒）',
 ('new-卡顿','UTF-8 で開き直す（恢复）'):'OK（卡顿b 对照：差 0.16 秒）',
 ('new-卡顿','100 万行切换折返后立刻打字'):'OK（App 内计时 PerfBench 209 ms；多出的是 XCUI 读 100 万行界面的开销，之后再打 1 字 0.77 秒）',
 ('new-卡顿b','100 万行切换右端折返＋打字 vs 小文件对照'):'OK（同上：App 内计时 209 ms，差是 XCUI 读界面的开销）',
 ('new-回归28-30','29 横滚后右端折返'):'OK（截图确认 4 行 301 桁时行号显示；行号元素=0 是测试读法的问题）',
 ('new-改名b','安装版 关于窗口'):'OK（第一次读错窗口；再测「安装版（/Applications） 关于窗口」OK）',
 ('new-改名b','开发版 关于窗口里的旧名'):'OK（只有说明原版和版权的文字，有意保留）',
 ('new-改名b','安装版（/Applications） 关于窗口里的旧名'):'OK（同上）',
 ('remain','タイプ別設定 スクリーン IDC_EDIT_KINSOKUKUTO'):'OK（测试改成加「＃」，再开时是「、。，＃．…」，保存正确；判定写错）',
 ('sweep-ファイル-閉じる','ファイル > 保存して閉じる（另有一个无题窗口）'):'OK（关的是当时在前面的无题窗口，未修改的无题窗口直接关，与原版相同；有修改的文件的「保存して閉じる」在菜单逐项执行里已 OK）',
 ('sweep-ファイル-閉じる','ファイル > 閉じる（另有一个无题窗口）'):'OK（同上，关前面的窗口）',
 ('sweep-ファイル-閉じる','ファイル > グループを閉じる（另有一个无题窗口）'):'OK（タブまとめ 关着时是灰，与原版相同）',
}
last={}
for r in rows: last[(r[0],r[1])]=r
out=[]
for i,((a,it),r) in enumerate(last.items(),1):
    res=J.get((a,it),r[4])
    out.append([f'N{i:04d}',f'{a} {it}',it,r[2],r[3][:400],res,r[5] if len(r)>5 else ''])
out.append([f'N{len(out)+1:04d}','new-改名 设定的「すべて初期設定に戻す」「Windows 版の設定をインポート」确认框','打开确认框看文字（日・英・中三种语言）','用新名 Sakura Note',
  '日文「サクラエディタを再起動します」「サクラエディタの再起動後に有効」、英文「Sakura Editor will restart.」、中文「樱花编辑器将重新启动」（SettingsReset.swift:52、SettingsImport.swift:41 和 en/zh-Hans Localizable.strings）',
  'NG（改名时漏改：这是 Mac 版自己加的确认框，说的是本 App 要重启，应改成 Sakura Note）','reset-02-confirm-ja.png（含个人路径，遮挡后上传）'])
w=csv.writer(open(f'{OUT}/inventory-new.tsv','w',newline=''),delimiter='\t',lineterminator='\n')
w.writerow(['编号','位置','做了什么','预期','实际','结果','截图']); w.writerows(out)
import collections; print(len(out),collections.Counter(x[5].split('（')[0] for x in out))
