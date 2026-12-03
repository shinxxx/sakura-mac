# Copyright (C) 2026, Sakura Editor Organization
#
# SPDX-License-Identifier: Zlib
#
# 第 62 步：Windows 官方版 sakura.exe の右クリックメニュー・タブメニュー・カスタムメニュー・CreateMenu を読む
# CI の contextmenu-windows で 32 位の Windows PowerShell から走らせる。
#   1. 右クリック（選択なし・選択の外・選択の中・Shift＋選択の外）：出たメニューの項目（文字・区切線・灰色・打勾・機能番号）を読み、
#      Esc で閉じてから Ctrl+C の内容とステータスバーのキャレット位置を書く
#   2. タブバーの左のタブ（後ろの窓口）を右クリック：その窓口が手前に来てタブメニュー（カスタムメニュー24）が出る
#   3. custmenu.txt の [CustMenu] を設定してマクロ CustMenu1()
#   4. createmenu.txt のマクロ関数 CreateMenu：メニューを読み、項目をクリック（または Esc）して戻り値を書く
#   出力は contextmenu.txt（Mac 版 ContextMenuTests.testSameAsWindows が同じ形で作って比べる）
param(
    [Parameter(Mandatory = $true)][string]$SakuraExe,
    [Parameter(Mandatory = $true)][string]$DataDir,
    [Parameter(Mandatory = $true)][string]$OutDir
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class MenuWin32 {
    delegate bool EnumProc(IntPtr hwnd, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc proc, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, EnumProc proc, IntPtr lParam);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, int dx, int dy, uint data, IntPtr extra);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, IntPtr extra);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct GUITHREADINFO {
        public int cbSize; public int flags;
        public IntPtr hwndActive, hwndFocus, hwndCapture, hwndMenuOwner, hwndMoveSize, hwndCaret;
        public RECT rcCaret;
    }
    [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint tid, ref GUITHREADINFO info);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr hwnd, ref POINT pt);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] static extern int GetMenuItemCount(IntPtr hMenu);
    [DllImport("user32.dll")] static extern bool GetMenuItemRect(IntPtr hwnd, IntPtr hMenu, uint item, out RECT rect);
    [StructLayout(LayoutKind.Sequential)] struct MENUITEMINFO {
        public uint cbSize, fMask, fType, fState, wID;
        public IntPtr hSubMenu, hbmpChecked, hbmpUnchecked, dwItemData, dwTypeData;
        public uint cch;
        public IntPtr hbmpItem;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetMenuItemInfoW(IntPtr hMenu, uint item, bool byPosition, ref MENUITEMINFO info);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll")] static extern IntPtr VirtualAllocEx(IntPtr proc, IntPtr addr, int size, uint type, uint protect);
    [DllImport("kernel32.dll")] static extern bool VirtualFreeEx(IntPtr proc, IntPtr addr, int size, uint type);
    [DllImport("kernel32.dll")] static extern bool WriteProcessMemory(IntPtr proc, IntPtr addr, byte[] buf, int size, out int written);
    [DllImport("kernel32.dll")] static extern bool ReadProcessMemory(IntPtr proc, IntPtr addr, byte[] buf, int size, out int read);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);

    public static string ClassOf(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }
    public static string TextOf(IntPtr h) { var s = new StringBuilder(1024); GetWindowText(h, s, 1024); return s.ToString(); }
    public static List<IntPtr> TopWindows(uint[] pids) {
        var list = new List<IntPtr>();
        EnumWindows((h, l) => { uint pid; GetWindowThreadProcessId(h, out pid); if (Array.IndexOf(pids, pid) >= 0) list.Add(h); return true; }, IntPtr.Zero);
        return list;
    }
    public static List<IntPtr> Children(IntPtr parent) {
        var list = new List<IntPtr>();
        EnumChildWindows(parent, (h, l) => { list.Add(h); return true; }, IntPtr.Zero);
        return list;
    }
    // キャレットの画面座標（左上）と高さ
    public static int[] Caret(IntPtr hwnd) {
        uint pid; uint tid = GetWindowThreadProcessId(hwnd, out pid);
        var info = new GUITHREADINFO(); info.cbSize = Marshal.SizeOf(typeof(GUITHREADINFO));
        if (!GetGUIThreadInfo(tid, ref info) || info.hwndCaret == IntPtr.Zero) return null;
        var pt = new POINT(); pt.X = info.rcCaret.Left; pt.Y = info.rcCaret.Top;
        ClientToScreen(info.hwndCaret, ref pt);
        return new int[] { pt.X, pt.Y, info.rcCaret.Bottom - info.rcCaret.Top };
    }
    const uint MIIM_STATE = 0x1, MIIM_ID = 0x2, MIIM_SUBMENU = 0x4, MIIM_STRING = 0x40, MIIM_FTYPE = 0x100;
    static MENUITEMINFO Info(IntPtr hMenu, int pos, out string text) {
        var mii = new MENUITEMINFO(); mii.cbSize = (uint)Marshal.SizeOf(typeof(MENUITEMINFO));
        mii.fMask = MIIM_STATE | MIIM_ID | MIIM_SUBMENU | MIIM_STRING | MIIM_FTYPE;
        GetMenuItemInfoW(hMenu, (uint)pos, true, ref mii);
        text = "";
        if (mii.cch > 0) {
            uint n = mii.cch + 1;
            IntPtr buf = Marshal.AllocHGlobal((int)n * 2);
            try {
                mii.dwTypeData = buf; mii.cch = n;
                GetMenuItemInfoW(hMenu, (uint)pos, true, ref mii);
                text = Marshal.PtrToStringUni(buf);
            } finally { Marshal.FreeHGlobal(buf); }
        }
        return mii;
    }
    // メニューの項目：区切線は「----」、ほかは文字（「\t」はそのまま）と [grayed] [checked] [radio] [break]、
    // サブメニューは「 >」と中身（2 つ下げる）、それ以外は「 #機能番号」
    public static void Dump(IntPtr hMenu, string indent, List<string> lines) {
        int count = GetMenuItemCount(hMenu);
        for (int i = 0; i < count; i++) {
            string text;
            var mii = Info(hMenu, i, out text);
            if ((mii.fType & 0x800) != 0) { lines.Add(indent + "----"); continue; }	// MFT_SEPARATOR
            var s = new StringBuilder(indent + text.Replace("\t", "\\t"));
            if ((mii.fState & 0x3) != 0) s.Append(" [grayed]");	// MFS_GRAYED | MFS_DISABLED
            if ((mii.fState & 0x8) != 0) s.Append(" [checked]");	// MFS_CHECKED
            if ((mii.fType & 0x200) != 0) s.Append(" [radio]");	// MFT_RADIOCHECK
            if ((mii.fType & 0x20) != 0) s.Append(" [break]");		// MFT_MENUBARBREAK
            if (mii.hSubMenu != IntPtr.Zero) {
                lines.Add(s.ToString() + " >");
                Dump(mii.hSubMenu, indent + "  ", lines);
            } else {
                lines.Add(s.ToString() + " #" + mii.wID);
            }
        }
    }
    // 文字が label の項目の位置
    public static int Find(IntPtr hMenu, string label) {
        int count = GetMenuItemCount(hMenu);
        for (int i = 0; i < count; i++) {
            string text;
            Info(hMenu, i, out text);
            if (text == label) return i;
        }
        return -1;
    }
    public static IntPtr SubMenu(IntPtr hMenu, int pos) {
        string text;
        return Info(hMenu, pos, out text).hSubMenu;
    }
    public static int[] ItemCenter(IntPtr hMenu, int pos) {
        RECT r;
        if (!GetMenuItemRect(IntPtr.Zero, hMenu, (uint)pos, out r)) return null;
        return new int[] { (r.Left + r.Right) / 2, (r.Top + r.Bottom) / 2 };
    }
    // 別のプロセスのメモリーを使うメッセージ（SB_GETTEXTW、TCM_GETITEMRECT）
    const int MemSize = 4096;
    static byte[] Remote(IntPtr hwnd, uint msg, IntPtr wParam) {
        uint pid; GetWindowThreadProcessId(hwnd, out pid);
        IntPtr proc = OpenProcess(0x0008 | 0x0010 | 0x0020 | 0x0400, false, pid);
        IntPtr mem = VirtualAllocEx(proc, IntPtr.Zero, MemSize, 0x1000, 0x04);
        if (mem == IntPtr.Zero) throw new Exception("VirtualAllocEx failed");
        try {
            int w; WriteProcessMemory(proc, mem, new byte[MemSize], MemSize, out w);
            SendMessage(hwnd, msg, wParam, mem);
            var buf = new byte[MemSize]; int n;
            ReadProcessMemory(proc, mem, buf, buf.Length, out n);
            return buf;
        } finally { VirtualFreeEx(proc, mem, 0, 0x8000); CloseHandle(proc); }
    }
    public static string StatusPart(IntPtr bar, int i) {
        var s = Encoding.Unicode.GetString(Remote(bar, 0x040D, (IntPtr)i));	// SB_GETTEXTW
        int z = s.IndexOf('\0'); return z >= 0 ? s.Substring(0, z) : s;
    }
    public static int[] TabItemCenter(IntPtr tab, int i) {
        var b = Remote(tab, 0x130A, (IntPtr)i);	// TCM_GETITEMRECT
        int l = BitConverter.ToInt32(b, 0), t = BitConverter.ToInt32(b, 4), r = BitConverter.ToInt32(b, 8), bt = BitConverter.ToInt32(b, 12);
        var pt = new POINT(); pt.X = (l + r) / 2; pt.Y = (t + bt) / 2;
        ClientToScreen(tab, ref pt);
        return new int[] { pt.X, pt.Y };
    }
}
"@

$SakuraExe = (Resolve-Path $SakuraExe).Path
$DataDir = (Resolve-Path $DataDir).Path
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path
$work = Join-Path $OutDir 'work'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
$out = New-Object System.Collections.Generic.List[string]
$failed = 0

function Stop-Sakura {
    Get-Process sakura -ErrorAction SilentlyContinue | Stop-Process -Force
    for ($i = 0; $i -lt 50 -and (Get-Process sakura -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 200 }
}
function Write-Macro([string]$name, [string]$body) {
    $path = Join-Path $work $name
    [IO.File]::WriteAllText($path, $body, $utf8)
    return $path
}
function JsPath([string]$p) { return $p.Replace('\', '\\') }
function SakuraPids { return [uint32[]]@(Get-Process sakura -ErrorAction SilentlyContinue | ForEach-Object { $_.Id }) }

# 編集の窓口（ステータスバーを持つ見えている窓口）。title を含むものがあればそれ
function Find-Editors {
    $list = @()
    foreach ($h in [MenuWin32]::TopWindows((SakuraPids))) {
        if (-not [MenuWin32]::IsWindowVisible($h)) { continue }
        foreach ($c in [MenuWin32]::Children($h)) {
            if ([MenuWin32]::ClassOf($c) -eq 'msctls_statusbar32') { $list += ,@($h, $c); break }
        }
    }
    return ,$list
}
function Wait-Editor([int]$sec) {
    $deadline = (Get-Date).AddSeconds($sec)
    while ((Get-Date) -lt $deadline) {
        $e = Find-Editors
        if ($e.Count -gt 0) { return ,$e[0] }
        Start-Sleep -Milliseconds 300
    }
    return $null
}
function Wait-File([string]$path, [int]$sec) {
    for ($i = 0; $i -lt $sec * 5 -and -not (Test-Path $path); $i++) { Start-Sleep -Milliseconds 200 }
    return (Test-Path $path)
}
# ポップアップメニュー（#32768）。sakura のもので見えている最初のもの
function Find-PopupMenu([int]$sec) {
    $deadline = (Get-Date).AddSeconds($sec)
    while ((Get-Date) -lt $deadline) {
        $pids = SakuraPids
        foreach ($h in [MenuWin32]::TopWindows($pids)) {
            if ([MenuWin32]::IsWindowVisible($h) -and [MenuWin32]::ClassOf($h) -eq '#32768') {
                $hMenu = [MenuWin32]::SendMessage($h, 0x01E1, [IntPtr]::Zero, [IntPtr]::Zero)	# MN_GETHMENU
                if ($hMenu -ne [IntPtr]::Zero) { return $hMenu }
            }
        }
        Start-Sleep -Milliseconds 200
    }
    return [IntPtr]::Zero
}
function Dump-Menu([IntPtr]$hMenu) {
    $lines = New-Object System.Collections.Generic.List[string]
    [MenuWin32]::Dump($hMenu, '', $lines)
    foreach ($l in $lines) { $out.Add($l) }
}
function Key([byte]$vk, [bool]$up) { [MenuWin32]::keybd_event($vk, 0, $(if ($up) { 2 } else { 0 }), [IntPtr]::Zero) }
function Press([byte]$vk) { Key $vk $false; Key $vk $true; Start-Sleep -Milliseconds 80 }
function Click([int]$x, [int]$y, [uint32]$down, [uint32]$up) {
    [MenuWin32]::SetCursorPos($x, $y) | Out-Null
    Start-Sleep -Milliseconds 150
    [MenuWin32]::mouse_event($down, 0, 0, 0, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 80
    [MenuWin32]::mouse_event($up, 0, 0, 0, [IntPtr]::Zero)
}
function RightClick([int]$x, [int]$y) { Click $x $y 0x0008 0x0010 }
function LeftClick([int]$x, [int]$y) { Click $x $y 0x0002 0x0004 }
function Save-Screen([string]$name) {
    try {
        $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
        $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.CopyFromScreen(0, 0, 0, 0, $bmp.Size)
        $bmp.Save((Join-Path $OutDir "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
        $g.Dispose(); $bmp.Dispose()
    } catch { Write-Host "screenshot failed: $_" }
}
# ステータスバーの 行・桁 → 「行,桁」
function Caret-Text($bar) {
    $s = [MenuWin32]::StatusPart($bar, 1)
    $m = [regex]::Matches($s, '\d+')
    if ($m.Count -lt 2) { return "?($s)" }
    return "$($m[0].Value),$($m[1].Value)"
}
function Clip-Text {
    $t = Get-Clipboard -Raw
    if ($null -eq $t) { $t = '' }
    return $t.Replace("`r", '\r').Replace("`n", '\n')
}

# 界面的语言：日文（内置的资源）
Get-ChildItem (Split-Path $SakuraExe) -Filter 'sakura_lang_*.dll' | ForEach-Object { Write-Host "remove $($_.Name)"; Remove-Item $_.FullName }

# ---- sakura.ini を作る ----
Stop-Sakura
$exitMacro = Write-Macro 'exit.js' 'Editor.ExitAll();'
Start-Process $SakuraExe -ArgumentList "-M=`"$exitMacro`"" | Out-Null
for ($i = 0; $i -lt 150 -and (Get-Process sakura -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 200 }
Stop-Sakura
$ini = @(
    (Join-Path (Split-Path $SakuraExe) 'sakura.ini'),
    (Join-Path $env:APPDATA 'sakura\sakura.ini')
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $ini) { throw 'sakura.ini was not created' }
Write-Host "sakura.ini: $ini"
$iniOriginal = [IO.File]::ReadAllText($ini)
function Set-Ini([string]$key, [string]$value) {
    $text = [IO.File]::ReadAllText($ini)
    $text = [regex]::Replace($text, "(?m)^$([regex]::Escape($key))=.*$", "$key=$value")
    [IO.File]::WriteAllText($ini, $text, (New-Object System.Text.UTF8Encoding($true)))
}

$sample = Join-Path $DataDir 'sample.txt'
$sample2 = Join-Path $DataDir 'sample2.txt'

# ---- 1. 右クリック ----
# 名前、選択（なし・1〜2 行目）、クリックする位置（行,桁）、Shift
$rcases = @(
    @('rmenu-noselect', $false, 4, 3, $false),
    @('rmenu-outside', $true, 4, 3, $false),
    @('rmenu-inside', $true, 1, 3, $false),
    @('rmenu-shift-outside', $true, 4, 3, $true)
)
foreach ($c in $rcases) {
    $name = $c[0]
    $out.Add("== $name")
    Stop-Sakura
    Set-Clipboard -Value 'clip'
    $ran = Join-Path $work 'ran.txt'
    Remove-Item $ran -ErrorAction SilentlyContinue
    $js = 'Editor.FileOpen("' + (JsPath $sample) + '"); Editor.MoveCursor(' + $c[2] + ', ' + $c[3] + ', 0);' +
        ' var fso = new ActiveXObject("Scripting.FileSystemObject"); var t = fso.CreateTextFile("' + (JsPath $ran) + '", true); t.WriteLine("ok"); t.Close();'
    $macro = Write-Macro 'rmenu.js' $js
    Start-Process $SakuraExe -ArgumentList "-M=`"$macro`"" | Out-Null
    $editor = Wait-Editor 20
    if (-not (Wait-File $ran 30) -or -not $editor) { Write-Host "::error::macro did not finish: $name"; $failed++; continue }
    Start-Sleep -Milliseconds 800
    # タイトルバーをクリックして手前に（キーを編集画面に送るため）
    $wr = New-Object MenuWin32+RECT
    [MenuWin32]::GetWindowRect($editor[0], [ref]$wr) | Out-Null
    LeftClick ([int](($wr.Left + $wr.Right) / 2)) ($wr.Top + 12)
    [MenuWin32]::SetForegroundWindow($editor[0]) | Out-Null
    Start-Sleep -Milliseconds 300
    $caret = [MenuWin32]::Caret($editor[0])
    if (-not $caret) { Write-Host "::error::caret not found: $name"; $failed++; continue }
    $x = $caret[0] + 2; $y = $caret[1] + [int]($caret[2] / 2)
    if ($c[1]) {
        Key 0x11 $false; Press 0x24; Key 0x11 $true		# Ctrl+Home
        Key 0x10 $false; Press 0x28; Press 0x28; Key 0x10 $true	# Shift+Down×2（1〜2 行目を選択）
        Start-Sleep -Milliseconds 300
    }
    if ($c[4]) { Key 0x10 $false }
    RightClick $x $y
    if ($c[4]) { Key 0x10 $true }
    $hMenu = Find-PopupMenu 5
    if ($hMenu -eq [IntPtr]::Zero) { Write-Host "::error::popup menu not found: $name"; $failed++; Save-Screen "$name-nomenu"; continue }
    Dump-Menu $hMenu
    if ($name -eq 'rmenu-outside') { Save-Screen 'rmenu' }
    Press 0x1B	# Esc
    Start-Sleep -Milliseconds 400
    $out.Add("caret=$(Caret-Text $editor[1])")
    Key 0x11 $false; Press 0x43; Key 0x11 $true	# Ctrl+C
    Start-Sleep -Milliseconds 400
    $out.Add("clip=$(Clip-Text)")
}

# ---- 2. タブメニュー ----
$out.Add('== tab')
Stop-Sakura
Set-Ini 'bDispTabWnd' '1'
$ran = Join-Path $work 'ran.txt'
Remove-Item $ran -ErrorAction SilentlyContinue
$js = 'Editor.FileOpen("' + (JsPath $sample) + '");' +
    ' var fso = new ActiveXObject("Scripting.FileSystemObject"); var t = fso.CreateTextFile("' + (JsPath $ran) + '", true); t.WriteLine("ok"); t.Close();'
$macro = Write-Macro 'tab.js' $js
Start-Process $SakuraExe -ArgumentList "-M=`"$macro`"" | Out-Null
if (Wait-File $ran 30) {
    Start-Sleep -Seconds 2
    Start-Process $SakuraExe -ArgumentList "`"$sample2`"" | Out-Null
    Start-Sleep -Seconds 3
    $front = [MenuWin32]::GetForegroundWindow()
    $tab = $null
    foreach ($c in [MenuWin32]::Children($front)) { if ([MenuWin32]::ClassOf($c) -eq 'SysTabControl32') { $tab = $c; break } }
    if (-not $tab) { Write-Host "::error::tab control not found"; $failed++; Save-Screen 'tab-notab' }
    else {
        $pt = [MenuWin32]::TabItemCenter($tab, 0)
        RightClick $pt[0] $pt[1]
        $hMenu = Find-PopupMenu 5
        if ($hMenu -eq [IntPtr]::Zero) { Write-Host "::error::tab menu not found"; $failed++; Save-Screen 'tab-nomenu' }
        else {
            Dump-Menu $hMenu
            Save-Screen 'tabmenu'
            Press 0x1B
            Start-Sleep -Milliseconds 500
            $title = [MenuWin32]::TextOf([MenuWin32]::GetForegroundWindow())
            $out.Add("active=$(if ($title -match 'sample2\.txt') { 'sample2.txt' } elseif ($title -match 'sample\.txt') { 'sample.txt' } else { $title })")
        }
    }
} else { Write-Host "::error::macro did not finish: tab"; $failed++ }
Stop-Sakura
[IO.File]::WriteAllText($ini, $iniOriginal, (New-Object System.Text.UTF8Encoding($true)))

# ---- 3. カスタムメニュー1（custmenu.txt の設定） ----
$out.Add('== custmenu1')
Stop-Sakura
$text = [IO.File]::ReadAllText($ini)
$values = Get-Content (Join-Path $DataDir 'custmenu.txt') -Encoding UTF8 | Where-Object { $_ -and -not $_.StartsWith('#') }
$keys = $values | ForEach-Object { $_.Split('=')[0] }
# 設定する番号の既存の項目は消す
$nums = $keys | ForEach-Object { if ($_ -match '\[(\d\d)\]') { $Matches[1] } } | Select-Object -Unique
foreach ($n in $nums) { $text = [regex]::Replace($text, "(?m)^(szCMN|bCMPOP|nCMIN|nCMIF|nCMIK)\[$n\][^\r\n]*\r?\n", '') }
$text = $text.Replace("[CustMenu]`r`n", "[CustMenu]`r`n" + (($values -join "`r`n") + "`r`n"))
[IO.File]::WriteAllText($ini, $text, (New-Object System.Text.UTF8Encoding($true)))
$ran = Join-Path $work 'ran.txt'
Remove-Item $ran -ErrorAction SilentlyContinue
$js = 'Editor.FileOpen("' + (JsPath $sample) + '");' +
    ' var fso = new ActiveXObject("Scripting.FileSystemObject"); var t = fso.CreateTextFile("' + (JsPath $ran) + '", true); t.WriteLine("ok"); t.Close();' +
    ' Editor.CustMenu1();'
$macro = Write-Macro 'custmenu.js' $js
Start-Process $SakuraExe -ArgumentList "-M=`"$macro`"" | Out-Null
if (Wait-File $ran 30) {
    $hMenu = Find-PopupMenu 10
    if ($hMenu -eq [IntPtr]::Zero) { Write-Host "::error::custom menu not found"; $failed++; Save-Screen 'custmenu-nomenu' }
    else { Dump-Menu $hMenu; Save-Screen 'custmenu1'; Press 0x1B }
} else { Write-Host "::error::macro did not finish: custmenu"; $failed++ }
Stop-Sakura
[IO.File]::WriteAllText($ini, $iniOriginal, (New-Object System.Text.UTF8Encoding($true)))

# ---- 4. CreateMenu ----
$cases = Get-Content (Join-Path $DataDir 'createmenu.txt') -Encoding UTF8 | Where-Object { $_ -and -not $_.StartsWith('#') }
foreach ($case in $cases) {
    $f = $case.Split('|')
    $out.Add("== createmenu $($f[0])")
    Stop-Sakura
    $ran = Join-Path $work 'ran.txt'
    $res = Join-Path $work 'result.txt'
    Remove-Item $ran, $res -ErrorAction SilentlyContinue
    $menuStr = $f[1].Replace('\', '\\').Replace('"', '\"')
    $js = 'var fso = new ActiveXObject("Scripting.FileSystemObject"); var t = fso.CreateTextFile("' + (JsPath $ran) + '", true); t.WriteLine("ok"); t.Close();' +
        ' var r = Editor.CreateMenu(0, "' + $menuStr + '");' +
        ' var u = fso.CreateTextFile("' + (JsPath $res) + '", true); u.WriteLine(String(r)); u.Close();'
    $macro = Write-Macro 'createmenu.js' $js
    Start-Process $SakuraExe -ArgumentList "-M=`"$macro`"" | Out-Null
    if (-not (Wait-File $ran 30)) { Write-Host "::error::macro did not finish: $case"; $failed++; continue }
    $hMenu = Find-PopupMenu 10
    if ($hMenu -eq [IntPtr]::Zero) { Write-Host "::error::CreateMenu menu not found: $case"; $failed++; Save-Screen "createmenu-$($f[0])-nomenu"; continue }
    Dump-Menu $hMenu
    if ($f[0] -eq 'submenu') { Save-Screen 'createmenu' }
    if ($f[2] -eq 'esc') {
        Press 0x1B
    } elseif ($f[2].StartsWith('click:')) {
        $menu = $hMenu
        $parts = $f[2].Substring(6).Split('/')
        for ($k = 0; $k -lt $parts.Count; $k++) {
            $pos = [MenuWin32]::Find($menu, $parts[$k])
            if ($pos -lt 0) { Write-Host "::error::item not found: $($parts[$k])"; $failed++; Press 0x1B; break }
            $pt = [MenuWin32]::ItemCenter($menu, $pos)
            if (-not $pt) { Write-Host "::error::item rect not found: $($parts[$k])"; $failed++; Press 0x1B; break }
            LeftClick $pt[0] $pt[1]
            Start-Sleep -Milliseconds 600
            if ($k -lt $parts.Count - 1) { $menu = [MenuWin32]::SubMenu($menu, $pos) }
        }
    }
    if (Wait-File $res 10) {
        $out.Add("result=$((Get-Content $res -Encoding UTF8 | Select-Object -First 1).Trim())")
    } else { Write-Host "::error::no result: $case"; $failed++ }
}
Stop-Sakura

[IO.File]::WriteAllText((Join-Path $OutDir 'contextmenu.txt'), (($out -join "`n") + "`n"), $utf8)
Write-Host '---- contextmenu.txt ----'
Get-Content (Join-Path $OutDir 'contextmenu.txt') -Encoding UTF8 | ForEach-Object { Write-Host $_ }
if ($failed -gt 0) { exit 1 }
