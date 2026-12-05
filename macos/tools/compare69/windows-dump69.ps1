# Copyright (C) 2026, Sakura Editor Organization
#
# SPDX-License-Identifier: Zlib
#
# 第 69 步（再一次全面对照）：Windows 版 sakura.exe の
#   ini      : 全部のキーを既定から変えた sakura.ini（perturbed.ini）を読んで、終了時に書き出した sakura.ini → roundtrip.ini
#   commands : compare69-commands.txt の命令を WM_COMMAND で実行した後の窓口・対話框・バー・クリップボードの状態 → commands.txt、shots/
#   menus    : compare69-menustates.txt の状態のメインメニュー → menus/<状態>.txt
#   display  : compare69-display.txt の文書・設定の編集画面 → display/<名前>.png
# を書き出す。Mac 版の同じ形の出力は App 単元テスト Step69DumpTests（と核心库测试 MacEnvTest.Step69PerturbedIniRoundTrip）。
# 比べるのは macos/tools/compare69/compare69.py。v2.4.3 の公式版は Win32 なので 32 位の PowerShell で走らせる。
param(
    [Parameter(Mandatory = $true)][string]$SakuraExe,
    [Parameter(Mandatory = $true)][string]$OutDir,
    [string[]]$Parts = @('ini', 'commands', 'menus', 'display')
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class W {
    public delegate bool EnumProc(IntPtr hwnd, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc proc, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, EnumProc proc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr hwnd, uint cmd);
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr hwnd, int index);
    [DllImport("user32.dll")] public static extern IntPtr GetMenu(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] static extern bool SystemParametersInfo(uint action, uint param, ref RECT r, uint ini);
    [DllImport("user32.dll")] static extern int GetMenuItemCount(IntPtr hMenu);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetMenuItemInfoW(IntPtr hMenu, uint item, bool byPosition, ref MENUITEMINFO info);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] struct MENUITEMINFO {
        public uint cbSize, fMask, fType, fState, wID;
        public IntPtr hSubMenu, hbmpChecked, hbmpUnchecked, dwItemData, dwTypeData;
        public uint cch;
        public IntPtr hbmpItem;
    }
    public static string ClassOf(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }
    public static string TextOf(IntPtr h) { var s = new StringBuilder(1024); GetWindowText(h, s, 1024); return s.ToString(); }
    public static string Esc(string s) { return s.Replace("\\", "\\\\").Replace("\r", "\\r").Replace("\n", "\\n").Replace("\t", "\\t").Replace("|", "\\|"); }
    public static List<IntPtr> TopWindows(uint[] pids) {
        var list = new List<IntPtr>();
        EnumWindows((h, l) => { uint pid; GetWindowThreadProcessId(h, out pid); if (Array.IndexOf(pids, pid) >= 0) list.Add(h); return true; }, IntPtr.Zero);
        return list;
    }
    public static List<IntPtr> Descendants(IntPtr parent) {
        var list = new List<IntPtr>();
        EnumChildWindows(parent, (h, l) => { list.Add(h); return true; }, IntPtr.Zero);
        return list;
    }
    // 見えている子孫の窓口のクラス（親も見えているもの）の数
    public static string VisibleKids(IntPtr parent) {
        var counts = new SortedDictionary<string, int>(StringComparer.Ordinal);
        foreach (var h in Descendants(parent)) {
            if (!IsWindowVisible(h)) continue;
            var c = ClassOf(h);
            if (c == "#32770") continue;
            int n; counts.TryGetValue(c, out n); counts[c] = n + 1;
        }
        var parts = new List<string>();
        foreach (var kv in counts) parts.Add(kv.Key + ":" + kv.Value);
        return string.Join(",", parts.ToArray());
    }
    public static RECT WorkArea() { var r = new RECT(); SystemParametersInfo(0x0030, 0, ref r, 0); return r; }
    // ---- メニュー（compare64 の windows-dump.ps1 と同じ形） ----
    static MENUITEMINFO Info(IntPtr hMenu, int pos, out string text) {
        var mii = new MENUITEMINFO(); mii.cbSize = (uint)Marshal.SizeOf(typeof(MENUITEMINFO));
        mii.fMask = 0x1 | 0x2 | 0x4 | 0x40 | 0x100;
        GetMenuItemInfoW(hMenu, (uint)pos, true, ref mii);
        text = "";
        if (mii.cch > 0) {
            uint n = mii.cch + 1;
            IntPtr buf = Marshal.AllocHGlobal((int)n * 2);
            try { mii.dwTypeData = buf; mii.cch = n; GetMenuItemInfoW(hMenu, (uint)pos, true, ref mii); text = Marshal.PtrToStringUni(buf); }
            finally { Marshal.FreeHGlobal(buf); }
        }
        return mii;
    }
    public static void DumpMenu(IntPtr owner, IntPtr hMenu, string indent, List<string> lines) {
        int count = GetMenuItemCount(hMenu);
        for (int i = 0; i < count; i++) {
            string text;
            var mii = Info(hMenu, i, out text);
            if ((mii.fType & 0x800) != 0) { lines.Add(indent + "----"); continue; }
            var s = new StringBuilder(indent + Esc(text));
            if ((mii.fState & 0x3) != 0) s.Append(" [grayed]");
            if ((mii.fState & 0x8) != 0) s.Append(" [checked]");
            if ((mii.fType & 0x200) != 0) s.Append(" [radio]");
            if (mii.hSubMenu != IntPtr.Zero) {
                IntPtr r;
                SendMessageTimeout(owner, 0x0117, mii.hSubMenu, (IntPtr)i, 0x0002, 5000, out r);
                lines.Add(s.ToString() + " >");
                DumpMenu(owner, mii.hSubMenu, indent + "  ", lines);
            } else {
                lines.Add(s.ToString() + " #" + mii.wID);
            }
        }
    }
    public static void Save(IntPtr hwnd, string path, bool jpeg) {
        RECT r; GetWindowRect(hwnd, out r);
        int w = Math.Max(1, r.Right - r.Left), h = Math.Max(1, r.Bottom - r.Top);
        using (var bmp = new System.Drawing.Bitmap(w, h)) {
            using (var g = System.Drawing.Graphics.FromImage(bmp)) {
                IntPtr hdc = g.GetHdc();
                PrintWindow(hwnd, hdc, 2);
                g.ReleaseHdc(hdc);
            }
            bmp.Save(path, jpeg ? System.Drawing.Imaging.ImageFormat.Jpeg : System.Drawing.Imaging.ImageFormat.Png);
        }
    }
}
"@ -ReferencedAssemblies System.Drawing

$SakuraExe = (Resolve-Path $SakuraExe).Path
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path
$repo = Split-Path (Split-Path (Split-Path $PSScriptRoot))
$samples = Join-Path $repo 'macos\app\Tests\MacroSamples'
$work = Join-Path $OutDir 'work'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
$script:failed = 0
function Fail([string]$msg) { Write-Host "::warning::$msg"; $script:failed++ }
function Write-Lines([string]$path, $lines) { [IO.File]::WriteAllText($path, (($lines -join "`n") + "`n"), $utf8) }
function Stop-Sakura {
    Get-Process sakura -ErrorAction SilentlyContinue | Stop-Process -Force
    for ($i = 0; $i -lt 50 -and (Get-Process sakura -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 200 }
}
function SakuraPids { return , ([uint32[]]@(Get-Process sakura -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })) }
function Find-Editors {
    $list = @()
    foreach ($h in [W]::TopWindows((SakuraPids))) {
        if ([W]::IsWindowVisible($h) -and [W]::ClassOf($h).StartsWith('TextEditorWindow')) { $list += $h }
    }
    return , $list
}
function Wait-Editors([int]$n, [int]$sec) {
    $deadline = (Get-Date).AddSeconds($sec)
    while ((Get-Date) -lt $deadline) {
        $eds = Find-Editors
        if ($eds.Count -ge $n) { return $eds }
        Start-Sleep -Milliseconds 300
    }
    return Find-Editors
}
# 日本語の画面（内蔵の資源）
Get-ChildItem (Split-Path $SakuraExe) -Filter 'sakura_lang_*.dll' | ForEach-Object { Remove-Item $_.FullName }
$iniPath = Join-Path (Split-Path $SakuraExe) 'sakura.ini'
$exitMacro = Join-Path $work 'exit.js'
[IO.File]::WriteAllText($exitMacro, 'Editor.ExitAll();', $utf8)
function Run-Exit {
    Start-Process $SakuraExe -ArgumentList "-M=`"$exitMacro`"" | Out-Null
    for ($i = 0; $i -lt 150 -and (Get-Process sakura -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 200 }
    Stop-Sakura
}
# 既定の sakura.ini（最初の起動で書かれるもの）
Stop-Sakura
Remove-Item $iniPath -ErrorAction SilentlyContinue
Run-Exit
if (-not (Test-Path $iniPath)) { throw 'sakura.ini was not created' }
$iniDefault = [IO.File]::ReadAllBytes($iniPath)
function Reset-Ini { Stop-Sakura; [IO.File]::WriteAllBytes($iniPath, $iniDefault) }

# 文書
$sample = Join-Path $work 'sample.cpp'
[IO.File]::WriteAllText($sample, "// sample`r`n#include <stdio.h>`r`nint main(void)`r`n{`r`n`tprintf(`"hello`\n`");`r`n`treturn 0;`r`n}`r`n", $utf8)
[IO.File]::WriteAllText((Join-Path $work 'sample.h'), "// sample header`r`nint main(void);`r`n", $utf8)
[IO.File]::WriteAllText((Join-Path $work 'a.txt'), "file a`r`nline 2`r`n", $utf8)
[IO.File]::WriteAllText((Join-Path $work 'b.txt'), "file b`r`nline 2`r`n", $utf8)
function Start-Files([string[]]$files) {
    Stop-Sakura
    $n = 0
    foreach ($f in $files) {
        $n++
        if ($f -eq '') { Start-Process $SakuraExe | Out-Null } else { Start-Process $SakuraExe -ArgumentList "`"$f`"" | Out-Null }
        $eds = Wait-Editors $n 30
        if ($eds.Count -lt $n) { throw "editor $n not found" }
        Start-Sleep -Milliseconds 800
    }
    Start-Sleep -Milliseconds 700
    return Find-Editors
}
function Editor-Of([string]$name) {
    foreach ($h in (Find-Editors)) { if ([W]::TextOf($h).Contains($name)) { return $h } }
    return [IntPtr]::Zero
}
function Command([IntPtr]$ed, [int]$code) { [W]::PostMessage($ed, 0x0111, [IntPtr]$code, [IntPtr]::Zero) | Out-Null }

# ---- ini：全部のキーを変えた sakura.ini を読んで書き出す ----
if ($Parts -contains 'ini') {
    try {
        Stop-Sakura
        Copy-Item (Join-Path $PSScriptRoot 'perturbed.ini') $iniPath -Force
        Run-Exit
        Copy-Item $iniPath (Join-Path $OutDir 'roundtrip.ini')
    } catch { Fail "ini: $_" }
}

# ---- commands：命令の後の状態 ----
function Snapshot([System.Collections.Generic.List[string]]$lines) {
    $wa = [W]::WorkArea()
    $ww = [double]($wa.Right - $wa.Left); $wh = [double]($wa.Bottom - $wa.Top)
    $fg = [W]::GetForegroundWindow()
    $eds = Find-Editors
    $lines.Add("editors $($eds.Count)")
    foreach ($h in $eds) {
        $r = New-Object W+RECT
        [W]::GetWindowRect($h, [ref]$r) | Out-Null
        $frac = '{0:0.00},{1:0.00},{2:0.00},{3:0.00}' -f (($r.Left - $wa.Left) / $ww), (($r.Top - $wa.Top) / $wh), (($r.Right - $r.Left) / $ww), (($r.Bottom - $r.Top) / $wh)
        $top = [int](([W]::GetWindowLong($h, -20) -band 8) -ne 0)
        $lines.Add("editor title=$([W]::Esc([W]::TextOf($h))) fg=$([int]($h -eq $fg)) zoomed=$([int][W]::IsZoomed($h)) iconic=$([int][W]::IsIconic($h)) topmost=$top frac=$frac kids=$([W]::VisibleKids($h))")
    }
    foreach ($h in [W]::TopWindows((SakuraPids))) {
        if (-not [W]::IsWindowVisible($h)) { continue }
        $cls = [W]::ClassOf($h)
        if ($cls.StartsWith('TextEditorWindow')) { continue }
        $s = "window class=$cls title=$([W]::Esc([W]::TextOf($h)))"
        if ($cls -eq '#32770') {
            foreach ($c in [W]::Descendants($h)) {
                if ([W]::ClassOf($c) -eq 'SysTabControl32') { $s += " tabsel=$([int][W]::SendMessage($c, 0x130B, [IntPtr]::Zero, [IntPtr]::Zero))"; break }
            }
            $texts = @()
            foreach ($c in [W]::Descendants($h)) { if ([W]::ClassOf($c) -eq 'Static' -and [W]::IsWindowVisible($c)) { $t = [W]::TextOf($c); if ($t) { $texts += [W]::Esc($t) } } }
            if ($texts.Count -gt 0 -and $texts.Count -le 3) { $s += " text=$($texts -join '|')" }
        }
        $lines.Add($s)
    }
    try { $clip = Get-Clipboard -Raw } catch { $clip = "error" }
    if ($null -eq $clip) { $clip = '' }
    $lines.Add("clipboard=$([W]::Esc([string]$clip))")
}
if ($Parts -contains 'commands') {
    $shotDir = Join-Path $OutDir 'shots'
    New-Item -ItemType Directory -Force -Path $shotDir | Out-Null
    $shotSet = @('F_SHOWTOOLBAR', 'F_SHOWFUNCKEY', 'F_SHOWSTATUSBAR', 'F_SHOWTAB', 'F_SHOWMINIMAP', 'F_SETFONTSIZEUP', 'F_SETFONTSIZEDOWN',
        'F_TMPWRAPNOWRAP', 'F_TMPWRAPWINDOW', 'F_TMPWRAPSETTING', 'F_SPLIT_V', 'F_SPLIT_H', 'F_SPLIT_VH', 'F_SEARCH_BOX', 'F_ISEARCH_NEXT',
        'F_OUTLINE_TOGGLE', 'F_WIN_OUTPUT', 'F_BIND_WINDOW', 'F_HOKAN', 'F_VIEWMODE', 'F_RECKEYMACRO', 'F_AUTOSCROLL', 'F_TOGGLE_KEY_SEARCH',
        'F_MENU_ALLFUNC', 'F_TAB_MOVELEFT', 'F_TAB_SEPARATE')
    $lines = New-Object System.Collections.Generic.List[string]
    $clip0 = 'CLIPBOARD-BEFORE'
    foreach ($row in (Get-Content (Join-Path $samples 'compare69-commands.txt') -Encoding UTF8)) {
        if ($row.StartsWith('#') -or -not $row.Trim()) { continue }
        $f = $row.Split(' ')
        $name = $f[0]; $code = [int]$f[1]; $setup = $f[2]
        Write-Host "command $name"
        $lines.Add("== $name")
        try {
            Reset-Ini
            if ($setup -eq 'three') { $eds = Start-Files @($sample, (Join-Path $work 'a.txt'), (Join-Path $work 'b.txt')); $target = Editor-Of 'b.txt' }
            else { $eds = Start-Files @($sample); $target = Editor-Of 'sample.cpp' }
            if ($target -eq [IntPtr]::Zero) { $lines.Add('error target not found'); continue }
            [W]::SetForegroundWindow($target) | Out-Null
            Set-Clipboard -Value $clip0
            Start-Sleep -Milliseconds 300
            Command $target $code
            Start-Sleep -Milliseconds 2000
            Snapshot $lines
            if ($shotSet -contains $name -and [W]::IsWindow($target)) { [W]::Save($target, (Join-Path $shotDir "$name.jpg"), $true) }
        } catch { $lines.Add("error $_"); Fail "command ${name}: $_" }
    }
    Stop-Sakura
    Write-Lines (Join-Path $OutDir 'commands.txt') $lines
}

# ---- menus：状態ごとのメインメニュー ----
if ($Parts -contains 'menus') {
    $menuDir = Join-Path $OutDir 'menus'
    New-Item -ItemType Directory -Force -Path $menuDir | Out-Null
    foreach ($row in (Get-Content (Join-Path $samples 'compare69-menustates.txt') -Encoding UTF8)) {
        if ($row.StartsWith('#') -or -not $row.Trim()) { continue }
        $f = $row.Split(' ')
        $state = $f[0]
        try {
            Reset-Ini
            switch ($f[1]) {
                'untitled' { Start-Files @('') | Out-Null; $ed = (Find-Editors)[0] }
                'two' { Start-Files @($sample, (Join-Path $work 'a.txt')) | Out-Null; $ed = Editor-Of 'a.txt' }
                default { Start-Files @($sample) | Out-Null; $ed = Editor-Of 'sample.cpp' }
            }
            [W]::SetForegroundWindow($ed) | Out-Null
            if ($f[2] -ne '-') { foreach ($c in $f[2].Split(',')) { Command $ed ([int]$c); Start-Sleep -Milliseconds 400 } }
            Start-Sleep -Milliseconds 800
            $lines = New-Object System.Collections.Generic.List[string]
            $lines.Add("== $state")
            [W]::DumpMenu($ed, [W]::GetMenu($ed), '', $lines)
            Write-Lines (Join-Path $menuDir "$state.txt") $lines
        } catch { Fail "menu ${state}: $_" }
    }
    Stop-Sakura
}

# ---- display：編集画面 ----
if ($Parts -contains 'display') {
    $dispDir = Join-Path $OutDir 'display'
    New-Item -ItemType Directory -Force -Path $dispDir | Out-Null
    $rows = Get-Content (Join-Path $samples 'compare69-display.txt') -Encoding UTF8
    foreach ($row in $rows) {
        if (-not $row.StartsWith('case ')) { continue }
        $f = $row.Split(' ')
        $name = $f[1]; $file = Join-Path $samples "compare64-data\display\$($f[2])"; $variant = $f[3]
        try {
            Reset-Ini
            if ($variant -ne 'default') {
                $text = [IO.File]::ReadAllText($iniPath, $utf8)
                foreach ($s in $rows) {
                    if (-not $s.StartsWith("set $variant ")) { continue }
                    $p = $s.Split(' ', 5)
                    $sec = [regex]::Escape("[$($p[2])]"); $key = [regex]::Escape($p[3])
                    $text = [regex]::Replace($text, "($sec(?:\r\n(?!\[)[^\r\n]*)*?\r\n)$key=[^\r\n]*", { param($m) $m.Groups[1].Value + $p[3] + '=' + $p[4] })
                }
                [IO.File]::WriteAllText($iniPath, $text, (New-Object System.Text.UTF8Encoding($true)))
            }
            $copy = Join-Path $work $f[2]
            Copy-Item $file $copy -Force
            Start-Files @($copy) | Out-Null
            $ed = Editor-Of $f[2]
            Start-Sleep -Milliseconds 800
            [W]::Save($ed, (Join-Path $dispDir "$name.png"), $false)
        } catch { Fail "display ${name}: $_" }
    }
    Stop-Sakura
}

Write-Host "done (warnings: $script:failed)"
