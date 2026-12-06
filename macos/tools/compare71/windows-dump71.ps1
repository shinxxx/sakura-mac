# Copyright (C) 2026, Sakura Editor Organization
#
# SPDX-License-Identifier: Zlib
#
# 第 71 步：Windows 原版 sakura.exe の対話框・設定画面で、チェック・ラジオ・ドロップダウンを 1 つずつ操作して、
# ほかの控件の「使える・見える・チェック」がどう変わるか（灰色になる組み合わせ）を書き出す
#   toggles/<名前>.txt：page 行・base 行（最初の状態）・toggle 行（操作）と、その後に変わった控件
# 同じ形の Mac 版の出力は App 単元テスト Step71DumpTests、比べるのは macos/tools/compare71/compare71.py
# C# の補助（W クラス）は第 64 步の windows-dump.ps1 のものを使う。v2.4.3 の公式版は Win32 なので 32 位の PowerShell で動かす
param(
    [Parameter(Mandatory = $true)][string]$SakuraExe,
    [Parameter(Mandatory = $true)][string]$OutDir
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$src64 = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\compare64\windows-dump.ps1'))
$a = $src64.IndexOf('Add-Type @"')
$b = $src64.IndexOf('"@ -ReferencedAssemblies System.Drawing', $a)
Invoke-Expression ($src64.Substring($a, $b - $a) + '"@ -ReferencedAssemblies System.Drawing')

$SakuraExe = (Resolve-Path $SakuraExe).Path
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path
$work = Join-Path $OutDir 'work'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$toggleDir = Join-Path $OutDir 'toggles'
New-Item -ItemType Directory -Force -Path $toggleDir | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
$script:failed = 0

function Fail([string]$msg) { Write-Host "::warning::$msg"; $script:failed++ }
function Stop-Sakura {
    Get-Process sakura -ErrorAction SilentlyContinue | Stop-Process -Force
    for ($i = 0; $i -lt 50 -and (Get-Process sakura -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 200 }
}
function SakuraPids { return ,([uint32[]]@(Get-Process sakura -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })) }
function Write-Lines([string]$path, $lines) { [IO.File]::WriteAllText($path, (($lines -join "`n") + "`n"), $utf8) }
function Find-Editor {
    foreach ($h in [W]::TopWindows((SakuraPids))) {
        if ([W]::IsWindowVisible($h) -and [W]::ClassOf($h).StartsWith('TextEditorWindow')) { return $h }
    }
    return [IntPtr]::Zero
}
function Wait-Editor([int]$sec) {
    $deadline = (Get-Date).AddSeconds($sec)
    while ((Get-Date) -lt $deadline) {
        $h = Find-Editor
        if ($h -ne [IntPtr]::Zero) { return $h }
        Start-Sleep -Milliseconds 300
    }
    return [IntPtr]::Zero
}
function Visible-Dialogs {
    $set = New-Object 'System.Collections.Generic.HashSet[IntPtr]'
    foreach ($h in [W]::TopWindows((SakuraPids))) { if ([W]::IsWindowVisible($h) -and [W]::ClassOf($h) -eq '#32770') { $set.Add($h) | Out-Null } }
    return ,$set
}
function Find-NewDialog($known, [int]$sec) {
    $deadline = (Get-Date).AddSeconds($sec)
    while ((Get-Date) -lt $deadline) {
        foreach ($h in [W]::TopWindows((SakuraPids))) {
            if ([W]::IsWindowVisible($h) -and [W]::ClassOf($h) -eq '#32770' -and -not $known.Contains($h)) { return $h }
        }
        Start-Sleep -Milliseconds 200
    }
    return [IntPtr]::Zero
}
function Close-Dialog([IntPtr]$h) {
    [W]::PostMessage($h, 0x0111, [IntPtr]2, [IntPtr]::Zero) | Out-Null	# WM_COMMAND IDCANCEL
    for ($i = 0; $i -lt 20 -and [W]::IsWindow($h) -and [W]::IsWindowVisible($h); $i++) { Start-Sleep -Milliseconds 100 }
    if ([W]::IsWindow($h) -and [W]::IsWindowVisible($h)) {
        [W]::PostMessage($h, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null	# WM_CLOSE
        for ($i = 0; $i -lt 20 -and [W]::IsWindow($h) -and [W]::IsWindowVisible($h); $i++) { Start-Sleep -Milliseconds 100 }
    }
    return -not ([W]::IsWindow($h) -and [W]::IsWindowVisible($h))
}
function Start-Editor([string]$arguments) {
    Stop-Sakura
    if ($arguments) { Start-Process $SakuraExe -ArgumentList $arguments | Out-Null } else { Start-Process $SakuraExe | Out-Null }
    $ed = Wait-Editor 30
    if ($ed -eq [IntPtr]::Zero) { throw 'editor window not found' }
    Start-Sleep -Milliseconds 1500
    return $ed
}
function Command([IntPtr]$ed, [int]$code) { [W]::PostMessage($ed, 0x0111, [IntPtr]$code, [IntPtr]::Zero) | Out-Null }

# 控件の鍵：ID（IDC_STATIC は S:文字）
function Ctrl-Key([IntPtr]$c) {
    $id = [W]::GetDlgCtrlID($c)
    if ($id -eq -1 -or $id -eq 65535 -or $id -eq 0) { return 'S:' + [W]::Esc([W]::TextOf($c)) }
    return "$id"
}
# 控件の種類：check・radio・combo（ドロップダウンリスト）・空
function Ctrl-Kind([IntPtr]$c) {
    $cls = [W]::ClassOf($c)
    $style = [W]::GetWindowLong($c, -16)
    if ($cls -eq 'Button') {
        $t = $style -band 0xF
        if ($t -in 2, 3, 5, 6) { return 'check' }
        if ($t -in 4, 9) { return 'radio' }
        return ''
    }
    if ($cls -eq 'ComboBox' -and ($style -band 3) -eq 3) { return 'combo' }
    return ''
}
# 今の状態：鍵 → 「使える,見える,チェック」
function State([IntPtr]$page) {
    $st = [ordered]@{}
    foreach ($c in [W]::Children($page)) {
        $cls = [W]::ClassOf($c)
        if ($cls -eq '#32770') { continue }
        $k = Ctrl-Key $c
        while ($st.Contains($k)) { $k += "'" }
        $chk = 0
        if ($cls -eq 'Button') { $chk = [W]::SM($c, 0x00F0, [IntPtr]::Zero, [IntPtr]::Zero) }	# BM_GETCHECK
        $st[$k] = "$([int][W]::IsWindowEnabled($c)),$([int][W]::IsWindowVisible($c)),$chk"
    }
    return $st
}
function Diff-State($before, $after) {
    $d = @()
    foreach ($k in $after.Keys) {
        if (-not $before.Contains($k)) { $d += "$k=$($after[$k])" }
        elseif ($before[$k] -ne $after[$k]) { $d += "$k=$($after[$k])" }
    }
    return ($d -join ' ')
}
# 操作のあとに出た窓口（確認メッセージ等）を閉じて、その文字を返す
function Close-Popups($known) {
    $texts = @()
    for ($n = 0; $n -lt 3; $n++) {
        $p = Find-NewDialog $known 0
        if ($p -eq [IntPtr]::Zero) { break }
        $t = @()
        foreach ($c in [W]::Children($p)) { if ([W]::ClassOf($c) -eq 'Static') { $s = [W]::TextOf($c); if ($s) { $t += [W]::Esc($s) } } }
        $texts += ([W]::Esc([W]::TextOf($p)) + ':' + ($t -join '/'))
        Close-Dialog $p | Out-Null
    }
    return ($texts -join ' | ')
}
# BM_CLICK は対話框が前面にないと効かないので、チェックを変えてから BN_CLICKED を親に送る（原版の処理は IsDlgButtonChecked を読む）
function Radio-Group([IntPtr]$c) {
    $start = $c
    for ($i = 0; $i -lt 200; $i++) {
        if (([W]::GetWindowLong($start, -16) -band 0x00020000) -ne 0) { break }	# WS_GROUP
        $p = [W]::GetWindow($start, 3)	# GW_HWNDPREV
        if ($p -eq [IntPtr]::Zero) { break }
        $start = $p
    }
    $group = @()
    $h = $start
    for ($i = 0; $i -lt 200 -and $h -ne [IntPtr]::Zero; $i++) {
        if ($h -ne $start -and ([W]::GetWindowLong($h, -16) -band 0x00020000) -ne 0) { break }
        if ((Ctrl-Kind $h) -eq 'radio') { $group += $h }
        $h = [W]::GetWindow($h, 2)	# GW_HWNDNEXT
    }
    return ,$group
}
function Notify([IntPtr]$c) {
    $r = [IntPtr]::Zero
    $id = [W]::GetDlgCtrlID($c)
    $wp = [IntPtr]($id -band 0xFFFF)	# BN_CLICKED
    [W]::SendMessageTimeout([W]::GetParent($c), 0x0111, $wp, $c, 2, 3000, [ref]$r) | Out-Null
    Start-Sleep -Milliseconds 60
}
function Set-Check([IntPtr]$c, [int]$v) { [W]::SM($c, 0x00F1, [IntPtr]$v, [IntPtr]::Zero) | Out-Null }	# BM_SETCHECK
function Click([IntPtr]$c) {
    $kind = Ctrl-Kind $c
    $style = [W]::GetWindowLong($c, -16) -band 0xF
    $cur = [W]::SM($c, 0x00F0, [IntPtr]::Zero, [IntPtr]::Zero)
    if ($kind -eq 'radio') {
        if ($style -eq 9) { foreach ($o in (Radio-Group $c)) { if ($o -ne $c) { Set-Check $o 0 } } }	# BS_AUTORADIOBUTTON
        if ($style -eq 9) { Set-Check $c 1 }
    } elseif ($style -eq 3) { Set-Check $c (1 - $cur) }	# BS_AUTOCHECKBOX
    elseif ($style -eq 6) { Set-Check $c (($cur + 1) % 3) }	# BS_AUTO3STATE
    Notify $c
}
function Select-Combo([IntPtr]$page, [IntPtr]$c, [int]$i) {
    $r = [IntPtr]::Zero
    [W]::SM($c, 0x014E, [IntPtr]$i, [IntPtr]::Zero) | Out-Null	# CB_SETCURSEL
    $id = [W]::GetDlgCtrlID($c)
    $wp = [IntPtr](($id -band 0xFFFF) -bor (1 -shl 16))	# CBN_SELCHANGE
    [W]::SendMessageTimeout($page, 0x0111, $wp, $c, 2, 3000, [ref]$r) | Out-Null
    Start-Sleep -Milliseconds 60
}

# 1 ページ（または対話框）の控件を 1 つずつ操作する
function Toggle-Page([IntPtr]$dlg, [IntPtr]$page, $lines) {
    $base = State $page
    $lines.Add('base ' + (($base.Keys | ForEach-Object { "$_=$($base[$_])" }) -join ' '))
    $ctrls = @([W]::Children($page) | Where-Object { [W]::ClassOf($_) -ne '#32770' })
    foreach ($c in $ctrls) {
        $kind = Ctrl-Kind $c
        if (-not $kind) { continue }
        if (-not ([W]::IsWindowVisible($c) -and [W]::IsWindowEnabled($c))) { continue }
        $key = Ctrl-Key $c
        $known = Visible-Dialogs
        if ($kind -eq 'check' -or $kind -eq 'radio') {
            $before = State $page
            if ($kind -eq 'radio' -and [W]::SM($c, 0x00F0, [IntPtr]::Zero, [IntPtr]::Zero) -eq 1) { continue }	# 選ばれているラジオは押しても変わらない
            Click $c
            $pop = Close-Popups $known
            $after = State $page
            $lines.Add("toggle $key $kind")
            $lines.Add('  ' + (Diff-State $before $after))
            if ($pop) { $lines.Add("  popup $pop") }
            # 元に戻す：チェックはもう一度（3 状態は元に戻るまで）、ラジオは前に選ばれていたものを押す
            if ($kind -eq 'check') {
                for ($i = 0; $i -lt 3; $i++) {
                    if ([W]::SM($c, 0x00F0, [IntPtr]::Zero, [IntPtr]::Zero) -eq [int]($before[$key].Split(',')[2])) { break }
                    Click $c
                    Close-Popups $known | Out-Null
                }
            } else {
                foreach ($o in $ctrls) {
                    if ($o -eq $c -or (Ctrl-Kind $o) -ne 'radio') { continue }
                    $ok = Ctrl-Key $o
                    if ($before.Contains($ok) -and $before[$ok].EndsWith(',1') -and [W]::SM($o, 0x00F0, [IntPtr]::Zero, [IntPtr]::Zero) -eq 0) { Click $o; Close-Popups $known | Out-Null }
                }
            }
        } else {
            $n = [W]::SM($c, 0x0146, [IntPtr]::Zero, [IntPtr]::Zero)	# CB_GETCOUNT
            $sel = [W]::SM($c, 0x0147, [IntPtr]::Zero, [IntPtr]::Zero)	# CB_GETCURSEL
            if ($n -lt 2 -or $n -gt 40) { continue }
            for ($i = 0; $i -lt $n; $i++) {
                if ($i -eq $sel) { continue }
                $before = State $page
                Select-Combo $page $c $i
                $pop = Close-Popups $known
                $after = State $page
                $lines.Add("toggle $key combo $i")
                $lines.Add('  ' + (Diff-State $before $after))
                if ($pop) { $lines.Add("  popup $pop") }
                Select-Combo $page $c $sel
                Close-Popups $known | Out-Null
            }
        }
    }
}

function Toggle-Dialog([string]$name, [IntPtr]$dlg) {
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("dialog $name")
    $tab = [IntPtr]::Zero
    foreach ($c in [W]::Children($dlg)) { if ([W]::ClassOf($c) -eq 'SysTabControl32') { $tab = $c } }
    $pages = @([W]::Children($dlg) | Where-Object { [W]::ClassOf($_) -eq '#32770' })
    if ($tab -ne [IntPtr]::Zero -and $pages.Count -gt 0) {
        $n = [W]::SM($tab, 0x1304, [IntPtr]::Zero, [IntPtr]::Zero)	# TCM_GETITEMCOUNT
        for ($i = 0; $i -lt $n; $i++) {
            [W]::SendMessage($dlg, 0x0465, [IntPtr]$i, [IntPtr]::Zero) | Out-Null	# PSM_SETCURSEL
            Start-Sleep -Milliseconds 300
            $page = [W]::SendMessage($dlg, 0x0476, [IntPtr]::Zero, [IntPtr]::Zero)	# PSM_GETCURRENTPAGEHWND
            $lines.Add("page $i $([W]::Esc([W]::TabText($tab, $i)))")
            try { Toggle-Page $dlg $page $lines } catch { Fail "toggle $name page ${i}: $_" }
        }
    } else {
        $lines.Add('page 0 -')
        Toggle-Page $dlg $dlg $lines
    }
    Write-Lines (Join-Path $toggleDir "$name.txt") $lines
}

# 界面的语言：日文（内置的资源）
Get-ChildItem (Split-Path $SakuraExe) -Filter 'sakura_lang_*.dll' | ForEach-Object { Write-Host "remove $($_.Name)"; Remove-Item $_.FullName }
$iniPath = Join-Path (Split-Path $SakuraExe) 'sakura.ini'
Stop-Sakura
Remove-Item $iniPath -ErrorAction SilentlyContinue
$exitMacro = Join-Path $work 'exit.js'
[IO.File]::WriteAllText($exitMacro, 'Editor.ExitAll();', $utf8)
Start-Process $SakuraExe -ArgumentList "-M=`"$exitMacro`"" | Out-Null
for ($i = 0; $i -lt 150 -and (Get-Process sakura -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 200 }
Stop-Sakura
if (-not (Test-Path $iniPath)) { throw 'sakura.ini was not created' }
$iniDefault = [IO.File]::ReadAllBytes($iniPath)
function Reset-Ini { Stop-Sakura; [IO.File]::WriteAllBytes($iniPath, $iniDefault) }

$sample = Join-Path $work 'sample.cpp'
[IO.File]::WriteAllText($sample, "// sample`r`n#include <stdio.h>`r`nint main(void)`r`n{`r`n`tprintf(`"hello`\n`");`r`n`treturn 0;`r`n}`r`n", $utf8)

# 名前と機能番号（Mac 版 Step71DumpTests.dialogCommands と同じ）
$dialogCommands = @(
    @('F_OPTION', 31112), @('F_OPTION_TYPE', 31111),
    @('F_SEARCH_DIALOG', 30901), @('F_REPLACE_DIALOG', 30904), @('F_GREP_DIALOG', 30910), @('F_GREP_REPLACE_DLG', 30912),
    @('F_JUMP_DIALOG', 30920), @('F_OUTLINE', 30930), @('F_FILETREE', 30990), @('F_DIFF_DIALOG', 30976),
    @('F_PRINT_PAGESETUP', 30152), @('F_FAVORITE', 31113), @('F_CHG_CHARSET', 31010), @('F_TAGJUMP_KEYWORD', 30946),
    @('F_BOOKMARK_VIEW', 30974), @('F_DLGWINLIST', 31337), @('F_PROFILEMGR', 30191), @('F_TYPE_LIST', 31110)
)
foreach ($d in $dialogCommands) {
    $name = $d[0]
    try {
        Reset-Ini
        $ed = Start-Editor "`"$sample`""
        $known = Visible-Dialogs
        Command $ed $d[1]
        $dlg = Find-NewDialog $known 8
        if ($dlg -eq [IntPtr]::Zero) { Write-Lines (Join-Path $toggleDir "$name.txt") @("dialog $name", 'none'); continue }
        Start-Sleep -Milliseconds 800
        Toggle-Dialog $name $dlg
        Write-Host "$name done"
        if (-not (Close-Dialog $dlg)) { Fail "dialog not closed: $name" }
    } catch { Fail "dialog ${name}: $_" }
}
Stop-Sakura
Write-Host "done (warnings: $script:failed)"
