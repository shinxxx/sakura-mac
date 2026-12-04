# Copyright (C) 2026, Sakura Editor Organization
#
# SPDX-License-Identifier: Zlib
#
# 第 64 步（和 Windows 版全面对照）：Windows 官方版 sakura.exe の画面と設定を書き出す。
# CI の compare64-windows で sakura.exe と同じビット数の PowerShell から走らせる（v2.4.3 の公式版は Win32 なので 32 位の PowerShell）。
#   ini      : 何もない所から起動して終えたときの sakura.ini（既定の設定・キー割り当て・メニュー）→ default.ini
#   menu     : メインメニュー（各サブメニューに WM_INITMENUPOPUP を送って作らせてから読む）→ menu-main.txt
#   toolbar  : ツールバーのボタン（機能番号・状態）→ toolbar.txt
#   dialogs  : 機能番号で開く対話框・共通設定・タイプ別設定の全ページ、ページのボタンで開く対話框 → dialogs/<名前>.txt・.png
# 書式は macos/tools/compare64/README.md。Mac 版の同じ形の出力（Step64DumpTests）と compare.py で比べる。
param(
    [Parameter(Mandatory = $true)][string]$SakuraExe,
    [Parameter(Mandatory = $true)][string]$OutDir,
    [string[]]$Parts = @('ini', 'menu', 'toolbar', 'dialogs')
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
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr hwnd, uint cmd);
    [DllImport("user32.dll")] public static extern int GetDlgCtrlID(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr hwnd, int id);
    [DllImport("user32.dll")] public static extern IntPtr GetMenu(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern IntPtr GetNextDlgTabItem(IntPtr dlg, IntPtr ctl, bool prev);
    [DllImport("user32.dll")] public static extern bool MapDialogRect(IntPtr dlg, ref RECT r);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "SendMessageW")] public static extern IntPtr SendMessageSB(IntPtr hwnd, uint msg, IntPtr wParam, StringBuilder lParam);
    [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool ScreenToClient(IntPtr hwnd, ref POINT pt);
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr hwnd, int index);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] static extern int GetMenuItemCount(IntPtr hMenu);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] struct MENUITEMINFO {
        public uint cbSize, fMask, fType, fState, wID;
        public IntPtr hSubMenu, hbmpChecked, hbmpUnchecked, dwItemData, dwTypeData;
        public uint cch;
        public IntPtr hbmpItem;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetMenuItemInfoW(IntPtr hMenu, uint item, bool byPosition, ref MENUITEMINFO info);
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr VirtualAllocEx(IntPtr proc, IntPtr addr, int size, uint type, uint protect);
    [DllImport("kernel32.dll")] static extern bool VirtualFreeEx(IntPtr proc, IntPtr addr, int size, uint type);
    [DllImport("kernel32.dll")] static extern bool WriteProcessMemory(IntPtr proc, IntPtr addr, byte[] buf, int size, out int written);
    [DllImport("kernel32.dll")] static extern bool ReadProcessMemory(IntPtr proc, IntPtr addr, byte[] buf, int size, out int read);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);

    // LRESULT を int に（64 位から 32 位のプロセスに送ると -1 が 0xFFFFFFFF で返る）
    public static int SM(IntPtr h, uint m, IntPtr w, IntPtr l) { return unchecked((int)(long)SendMessage(h, m, w, l)); }
    public static string ClassOf(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }
    // WM_GETTEXT（別のプロセスの Edit の中身も読める）
    public static string TextOf(IntPtr h) {
        IntPtr len;
        if (SendMessageTimeout(h, 0x000E, IntPtr.Zero, IntPtr.Zero, 0x0002, 2000, out len) == IntPtr.Zero) return "";
        var s = new StringBuilder((int)len + 2);
        SendMessageSB(h, 0x000D, (IntPtr)((int)len + 1), s);
        return s.ToString();
    }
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
    // 直接の子（Z 順＝作った順＝対話框テンプレートの順）
    public static List<IntPtr> Children(IntPtr parent) {
        var list = new List<IntPtr>();
        for (IntPtr h = GetWindow(parent, 5); h != IntPtr.Zero; h = GetWindow(h, 2)) list.Add(h);	// GW_CHILD, GW_HWNDNEXT
        return list;
    }
    public static string Esc(string s) {
        return s.Replace("\\", "\\\\").Replace("\r", "\\r").Replace("\n", "\\n").Replace("\t", "\\t").Replace("|", "\\|");
    }

    // ---- メニュー ----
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
    // メニューを読む。サブメニューは owner に WM_INITMENUPOPUP を送って中身を作らせてから（原版 CEditWnd::InitMenu）
    public static void DumpMenu(IntPtr owner, IntPtr hMenu, string indent, List<string> lines) {
        int count = GetMenuItemCount(hMenu);
        for (int i = 0; i < count; i++) {
            string text;
            var mii = Info(hMenu, i, out text);
            if ((mii.fType & 0x800) != 0) { lines.Add(indent + "----"); continue; }	// MFT_SEPARATOR
            var s = new StringBuilder(indent + Esc(text));
            if ((mii.fState & 0x3) != 0) s.Append(" [grayed]");
            if ((mii.fState & 0x8) != 0) s.Append(" [checked]");
            if ((mii.fType & 0x200) != 0) s.Append(" [radio]");
            if ((mii.fType & 0x20) != 0 || (mii.fType & 0x40) != 0) s.Append(" [break]");
            if (mii.hSubMenu != IntPtr.Zero) {
                IntPtr r;
                SendMessageTimeout(owner, 0x0117, mii.hSubMenu, (IntPtr)i, 0x0002, 5000, out r);	// WM_INITMENUPOPUP
                lines.Add(s.ToString() + " >");
                DumpMenu(owner, mii.hSubMenu, indent + "  ", lines);
            } else {
                lines.Add(s.ToString() + " #" + mii.wID);
            }
        }
    }

    // ---- 別のプロセスのメモリーを使うメッセージ ----
    public class Remote : IDisposable {
        IntPtr proc; public IntPtr Mem; public const int Size = 65536;
        public Remote(IntPtr hwnd) {
            uint pid; GetWindowThreadProcessId(hwnd, out pid);
            proc = OpenProcess(0x0008 | 0x0010 | 0x0020 | 0x0400, false, pid);
            if (proc == IntPtr.Zero) throw new Exception("OpenProcess failed: hwnd=" + hwnd + " pid=" + pid + " error=" + Marshal.GetLastWin32Error());
            Mem = VirtualAllocEx(proc, IntPtr.Zero, Size, 0x1000, 0x04);
            if (Mem == IntPtr.Zero) throw new Exception("VirtualAllocEx failed: pid=" + pid + " error=" + Marshal.GetLastWin32Error());
        }
        public void Write(int offset, byte[] data) { int w; WriteProcessMemory(proc, Mem + offset, data, data.Length, out w); }
        public byte[] Read(int offset, int n) { var b = new byte[n]; int r; ReadProcessMemory(proc, Mem + offset, b, n, out r); return b; }
        public string ReadString(int offset) {
            var s = Encoding.Unicode.GetString(Read(offset, 8192));
            int z = s.IndexOf('\0'); return z >= 0 ? s.Substring(0, z) : s;
        }
        public void Dispose() { VirtualFreeEx(proc, Mem, 0, 0x8000); CloseHandle(proc); }
    }
    static byte[] Zero(int n) { return new byte[n]; }
    static void Put64(byte[] b, int o, long v) { Array.Copy(BitConverter.GetBytes(v), 0, b, o, 8); }
    static void Put32(byte[] b, int o, int v) { Array.Copy(BitConverter.GetBytes(v), 0, b, o, 4); }
    // ポインター（sakura.exe と同じビット数の PowerShell で走らせる：v2.4.3 の公式版は Win32 だけ）
    static readonly bool X64 = IntPtr.Size == 8;
    static void PutPtr(byte[] b, int o, IntPtr v) { if (X64) Put64(b, o, (long)v); else Put32(b, o, (int)v); }

    // タブの文字（TCM_GETITEMW。TCITEMW：mask 0、pszText 16/12、cchTextMax 24/16（x64/x86））
    public static string TabText(IntPtr tab, int i) {
        using (var r = new Remote(tab)) {
            var item = Zero(64); Put32(item, 0, 0x0001); PutPtr(item, X64 ? 16 : 12, r.Mem + 1024); Put32(item, X64 ? 24 : 16, 1000);
            r.Write(0, item); r.Write(1024, Zero(2048));
            SendMessage(tab, 0x133C, (IntPtr)i, r.Mem);
            return r.ReadString(1024);
        }
    }
    // ListView の見出し（HDM_GETITEMW。HDITEMW：mask 0、cxy 4、pszText 8、cchTextMax 24/16）
    public static List<string> HeaderItems(IntPtr header) {
        var list = new List<string>();
        int n = SM(header, 0x1200, IntPtr.Zero, IntPtr.Zero);
        using (var r = new Remote(header)) {
            for (int i = 0; i < n; i++) {
                var item = Zero(72); Put32(item, 0, 0x0003); PutPtr(item, 8, r.Mem + 1024); Put32(item, X64 ? 24 : 16, 1000);
                r.Write(0, item); r.Write(1024, Zero(2048));
                SendMessage(header, 0x120B, (IntPtr)i, r.Mem);
                int cxy = BitConverter.ToInt32(r.Read(4, 4), 0);
                list.Add(r.ReadString(1024) + "@" + cxy);
            }
        }
        return list;
    }
    // ListView の項目（LVM_GETITEMTEXTW。LVITEMW：iSubItem 8、pszText 24/20、cchTextMax 32/24）。チェックボックスは LVM_GETITEMSTATE
    public static List<string> ListViewItems(IntPtr lv, int columns, int max) {
        var list = new List<string>();
        int n = SM(lv, 0x1004, IntPtr.Zero, IntPtr.Zero);
        uint ex = (uint)SM(lv, 0x1037, IntPtr.Zero, IntPtr.Zero);	// LVM_GETEXTENDEDLISTVIEWSTYLE
        using (var r = new Remote(lv)) {
            for (int i = 0; i < n && i < max; i++) {
                var cols = new List<string>();
                for (int c = 0; c < Math.Max(1, columns); c++) {
                    var item = Zero(88); Put32(item, 8, c); PutPtr(item, X64 ? 24 : 20, r.Mem + 1024); Put32(item, X64 ? 32 : 24, 1000);
                    r.Write(0, item); r.Write(1024, Zero(2048));
                    SendMessage(lv, 0x1073, (IntPtr)i, r.Mem);
                    cols.Add(Esc(r.ReadString(1024)));
                }
                string s = string.Join("\t", cols);
                if ((ex & 0x4) != 0) {	// LVS_EX_CHECKBOXES
                    int st = SM(lv, 0x102C, (IntPtr)i, (IntPtr)0xF000);
                    s = "[" + ((st >> 12) - 1) + "]" + s;
                }
                int sel = SM(lv, 0x102C, (IntPtr)i, (IntPtr)0x0002);	// LVIS_SELECTED
                if (sel != 0) s = "*" + s;
                list.Add(s);
            }
        }
        return list;
    }
    // TreeView（TVM_GETNEXTITEM・TVM_GETITEMW。TVITEMW：mask 0、hItem 8/4、stateMask 20/12、pszText 24/16、cchTextMax 32/20）
    public static void TreeItems(IntPtr tv, List<string> lines, int max) {
        using (var r = new Remote(tv)) {
            IntPtr root = SendMessage(tv, 0x110A, IntPtr.Zero, IntPtr.Zero);	// TVGN_ROOT
            TreeWalk(tv, r, root, "", lines, max);
        }
    }
    static void TreeWalk(IntPtr tv, Remote r, IntPtr item, string indent, List<string> lines, int max) {
        for (; item != IntPtr.Zero && lines.Count < max; item = SendMessage(tv, 0x110A, (IntPtr)1, item)) {	// TVGN_NEXT
            var b = Zero(64); Put32(b, 0, 0x0001 | 0x0008); PutPtr(b, X64 ? 8 : 4, item); Put32(b, X64 ? 20 : 12, 0xFFFF); PutPtr(b, X64 ? 24 : 16, r.Mem + 1024); Put32(b, X64 ? 32 : 20, 1000);
            r.Write(0, b); r.Write(1024, Zero(2048));
            SendMessage(tv, 0x113E, IntPtr.Zero, r.Mem);
            lines.Add(indent + Esc(r.ReadString(1024)));
            IntPtr child = SendMessage(tv, 0x110A, (IntPtr)4, item);	// TVGN_CHILD
            if (child != IntPtr.Zero) TreeWalk(tv, r, child, indent + "  ", lines, max);
        }
    }
    // ツールバーのボタン（TB_GETBUTTON。TBBUTTON x64：iBitmap 0、idCommand 4、fsState 8、fsStyle 9、dwData 16、iString 24）
    public static List<string> ToolbarButtons(IntPtr tb) {
        var list = new List<string>();
        int n = SM(tb, 0x0418, IntPtr.Zero, IntPtr.Zero);	// TB_BUTTONCOUNT
        using (var r = new Remote(tb)) {
            for (int i = 0; i < n; i++) {
                r.Write(0, Zero(32));
                SendMessage(tb, 0x0417, (IntPtr)i, r.Mem);	// TB_GETBUTTON
                var b = r.Read(0, 32);
                int bmp = BitConverter.ToInt32(b, 0), id = BitConverter.ToInt32(b, 4);
                byte state = b[8], style = b[9];
                if ((style & 0x01) != 0) { list.Add("----"); continue; }	// BTNS_SEP
                var s = "#" + id + " image=" + bmp;
                if ((state & 0x04) == 0) s += " [grayed]";	// TBSTATE_ENABLED
                if ((state & 0x01) != 0) s += " [checked]";
                if ((state & 0x08) != 0) s += " [hidden]";
                if ((style & 0x02) != 0) s += " [check]";
                if ((style & 0x08) != 0 || (style & 0x80) != 0) s += " [dropdown]";
                list.Add(s);
            }
        }
        return list;
    }
    // 窓口を PNG に（PrintWindow：重なっていても中身を描かせる）
    public static void SavePng(IntPtr hwnd, string path) {
        RECT r; GetWindowRect(hwnd, out r);
        int w = Math.Max(1, r.Right - r.Left), h = Math.Max(1, r.Bottom - r.Top);
        using (var bmp = new System.Drawing.Bitmap(w, h)) {
            using (var g = System.Drawing.Graphics.FromImage(bmp)) {
                IntPtr hdc = g.GetHdc();
                PrintWindow(hwnd, hdc, 2);	// PW_RENDERFULLCONTENT
                g.ReleaseHdc(hdc);
            }
            bmp.Save(path, System.Drawing.Imaging.ImageFormat.Png);
        }
    }
}
"@ -ReferencedAssemblies System.Drawing

$SakuraExe = (Resolve-Path $SakuraExe).Path
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path
$work = Join-Path $OutDir 'work'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$dialogDir = Join-Path $OutDir 'dialogs'
New-Item -ItemType Directory -Force -Path $dialogDir | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
$script:failed = 0

function Fail([string]$msg) { Write-Host "::warning::$msg"; $script:failed++ }
function Stop-Sakura {
    Get-Process sakura -ErrorAction SilentlyContinue | Stop-Process -Force
    for ($i = 0; $i -lt 50 -and (Get-Process sakura -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 200 }
}
function SakuraPids { return ,([uint32[]]@(Get-Process sakura -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })) }
function Write-Lines([string]$path, $lines) { [IO.File]::WriteAllText($path, (($lines -join "`n") + "`n"), $utf8) }
function Write-Macro([string]$name, [string]$body) {
    $path = Join-Path $work $name
    [IO.File]::WriteAllText($path, $body, $utf8)
    return $path
}
function JsPath([string]$p) { return $p.Replace('\', '\\') }

# 編集の窓口（クラス名 TextEditorWindow…）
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
# 見えている対話框（#32770）。known にないもの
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
function Visible-Dialogs {
    $set = New-Object 'System.Collections.Generic.HashSet[IntPtr]'
    foreach ($h in [W]::TopWindows((SakuraPids))) { if ([W]::ClassOf($h) -eq '#32770') { $set.Add($h) | Out-Null } }
    return ,$set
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

# 対話框単位は compare.py が原版のテンプレートの大きさとページの画素から求める（MapDialogRect は別のプロセスの対話框に使えない）
function Dlu-Base([IntPtr]$dlg) { return @(0, 0) }
function Rect-In([IntPtr]$h, [IntPtr]$dlg, $base) {
    $r = New-Object W+RECT
    [W]::GetWindowRect($h, [ref]$r) | Out-Null
    $p = New-Object W+POINT
    $p.X = $r.Left; $p.Y = $r.Top
    [W]::ScreenToClient($dlg, [ref]$p) | Out-Null
    $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
    $px = "$($p.X),$($p.Y),$w,$hh"
    if ($base[0] -gt 0) {
        $d = '{0:0.#},{1:0.#},{2:0.#},{3:0.#}' -f ($p.X / $base[0]), ($p.Y / $base[1]), ($w / $base[0]), ($hh / $base[1])
        return "dlu=$d px=$px"
    }
    return "px=$px"
}

# 対話框の 1 ページ（直接の子の控件）を行にする
function Dump-Controls([IntPtr]$dlg, $lines) {
    $base = Dlu-Base $dlg
    $cr = New-Object W+RECT
    [W]::GetClientRect($dlg, [ref]$cr) | Out-Null
    if ($base[0] -gt 0) { $lines.Add(('size dlu={0:0.#},{1:0.#} px={2},{3}' -f ($cr.Right / $base[0]), ($cr.Bottom / $base[1]), $cr.Right, $cr.Bottom)) }
    else { $lines.Add("size px=$($cr.Right),$($cr.Bottom)") }
    foreach ($c in [W]::Children($dlg)) {
        $cls = [W]::ClassOf($c)
        if ($cls -eq '#32770') { continue }	# 属性表のページ（別に読む）
        $id = [W]::GetDlgCtrlID($c)
        $style = [W]::GetWindowLong($c, -16)
        $text = [W]::Esc([W]::TextOf($c))
        $done = $false
        $s = "ctrl id=$id class=$cls style=0x$('{0:X8}' -f $style) visible=$([int][W]::IsWindowVisible($c)) enabled=$([int][W]::IsWindowEnabled($c)) $(Rect-In $c $dlg $base) text=$text"
        switch -Regex ($cls) {
            '^Button$' {
                $s += " check=$([W]::SM($c, 0x00F0, [IntPtr]::Zero, [IntPtr]::Zero))"	# BM_GETCHECK
            }
            '^ComboBox' {
                $n = [W]::SM($c, 0x0146, [IntPtr]::Zero, [IntPtr]::Zero)	# CB_GETCOUNT
                $sel = [W]::SM($c, 0x0147, [IntPtr]::Zero, [IntPtr]::Zero)	# CB_GETCURSEL
                $items = @()
                for ($i = 0; $i -lt $n -and $i -lt 400; $i++) {
                    $len = [W]::SM($c, 0x0149, [IntPtr]$i, [IntPtr]::Zero)	# CB_GETLBTEXTLEN
                    $sb = New-Object System.Text.StringBuilder ([Math]::Max(2, $len + 2))
                    [W]::SendMessageSB($c, 0x0148, [IntPtr]$i, $sb) | Out-Null	# CB_GETLBTEXT
                    $items += [W]::Esc($sb.ToString())
                }
                $s += " count=$n sel=$sel items=$($items -join '|')"
            }
            '^ListBox$' {
                $n = [W]::SM($c, 0x018B, [IntPtr]::Zero, [IntPtr]::Zero)	# LB_GETCOUNT
                $sel = [W]::SM($c, 0x0188, [IntPtr]::Zero, [IntPtr]::Zero)	# LB_GETCURSEL
                $items = @()
                for ($i = 0; $i -lt $n -and $i -lt 400; $i++) {
                    $len = [W]::SM($c, 0x018A, [IntPtr]$i, [IntPtr]::Zero)	# LB_GETTEXTLEN
                    $sb = New-Object System.Text.StringBuilder ([Math]::Max(2, $len + 2))
                    [W]::SendMessageSB($c, 0x0189, [IntPtr]$i, $sb) | Out-Null	# LB_GETTEXT
                    $items += [W]::Esc($sb.ToString())
                }
                $s += " count=$n sel=$sel items=$($items -join '|')"
            }
            '^SysListView32$' {
                $header = [W]::SendMessage($c, 0x101F, [IntPtr]::Zero, [IntPtr]::Zero)	# LVM_GETHEADER
                $cols = @()
                if ($header -ne [IntPtr]::Zero) { $cols = [W]::HeaderItems($header) }
                $rows = [W]::ListViewItems($c, $cols.Count, 300)
                $s += " columns=$(($cols | ForEach-Object { [W]::Esc($_) }) -join '|') count=$([W]::SM($c, 0x1004, [IntPtr]::Zero, [IntPtr]::Zero))"
                $lines.Add($s)
                foreach ($row in $rows) { $lines.Add("  row $row") }
                $done = $true
            }
            '^SysTreeView32$' {
                $items = New-Object System.Collections.Generic.List[string]
                [W]::TreeItems($c, $items, 2000)
                $s += " count=$([W]::SM($c, 0x1105, [IntPtr]::Zero, [IntPtr]::Zero))"	# TVM_GETCOUNT
                $lines.Add($s)
                foreach ($t in $items) { $lines.Add("  node $t") }
                $done = $true
            }
            '^msctls_trackbar32$' {
                $s += " pos=$([W]::SM($c, 0x0400, [IntPtr]::Zero, [IntPtr]::Zero))"	# TBM_GETPOS
            }
            '^msctls_updown32$' {
                $s += " pos=$([W]::SM($c, 0x0472, [IntPtr]::Zero, [IntPtr]::Zero))"	# UDM_GETPOS32
            }
            '^SysTabControl32$' {
                $n = [W]::SM($c, 0x1304, [IntPtr]::Zero, [IntPtr]::Zero)	# TCM_GETITEMCOUNT
                $tabs = @()
                for ($i = 0; $i -lt $n; $i++) { $tabs += [W]::Esc([W]::TabText($c, $i)) }
                $s += " count=$n sel=$([W]::SM($c, 0x130B, [IntPtr]::Zero, [IntPtr]::Zero)) items=$($tabs -join '|')"
            }
        }
        if (-not $done) { $lines.Add($s) }
    }
    # Tab キーの順（GetNextDlgTabItem）
    $order = @()
    $first = [W]::GetNextDlgTabItem($dlg, [IntPtr]::Zero, $false)
    $h = $first
    for ($i = 0; $i -lt 300 -and $h -ne [IntPtr]::Zero; $i++) {
        $order += [W]::GetDlgCtrlID($h)
        $h = [W]::GetNextDlgTabItem($dlg, $h, $false)
        if ($h -eq $first) { break }
    }
    $lines.Add("taborder $($order -join ',')")
}

# 対話框（属性表ならページごと）を書く
function Dump-Dialog([string]$name, [IntPtr]$dlg) {
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("dialog $name")
    $lines.Add("title $([W]::Esc([W]::TextOf($dlg)))")
    $tab = [IntPtr]::Zero
    foreach ($c in [W]::Children($dlg)) { if ([W]::ClassOf($c) -eq 'SysTabControl32') { $tab = $c } }
    $pages = @([W]::Children($dlg) | Where-Object { [W]::ClassOf($_) -eq '#32770' })
    if ($tab -ne [IntPtr]::Zero -and $pages.Count -gt 0) {
        # 属性表（PropertySheet）：PSM_SETCURSEL で各ページを出して読む
        $n = [W]::SM($tab, 0x1304, [IntPtr]::Zero, [IntPtr]::Zero)
        $lines.Add("sheet pages=$n")
        Dump-Controls $dlg $lines
        for ($i = 0; $i -lt $n; $i++) {
            [W]::SendMessage($dlg, 0x0465, [IntPtr]$i, [IntPtr]::Zero) | Out-Null	# PSM_SETCURSEL
            Start-Sleep -Milliseconds 300
            $page = [W]::SendMessage($dlg, 0x0476, [IntPtr]::Zero, [IntPtr]::Zero)	# PSM_GETCURRENTPAGEHWND
            $lines.Add("page $i $([W]::Esc([W]::TabText($tab, $i)))")
            Dump-Controls $page $lines
            [W]::SavePng($dlg, (Join-Path $dialogDir ("{0}-p{1:00}.png" -f $name, $i)))
        }
    } else {
        Dump-Controls $dlg $lines
        [W]::SavePng($dlg, (Join-Path $dialogDir "$name.png"))
    }
    Write-Lines (Join-Path $dialogDir "$name.txt") $lines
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

# 界面的语言：日文（内置的资源）
Get-ChildItem (Split-Path $SakuraExe) -Filter 'sakura_lang_*.dll' | ForEach-Object { Write-Host "remove $($_.Name)"; Remove-Item $_.FullName }
$iniPath = Join-Path (Split-Path $SakuraExe) 'sakura.ini'

# ---- ini：既定の sakura.ini ----
Stop-Sakura
Remove-Item $iniPath -ErrorAction SilentlyContinue
$exitMacro = Write-Macro 'exit.js' 'Editor.ExitAll();'
Start-Process $SakuraExe -ArgumentList "-M=`"$exitMacro`"" | Out-Null
for ($i = 0; $i -lt 150 -and (Get-Process sakura -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 200 }
Stop-Sakura
if (-not (Test-Path $iniPath)) { throw 'sakura.ini was not created' }
if ($Parts -contains 'ini') { Copy-Item $iniPath (Join-Path $OutDir 'default.ini') }
$iniDefault = [IO.File]::ReadAllBytes($iniPath)
function Reset-Ini { Stop-Sakura; [IO.File]::WriteAllBytes($iniPath, $iniDefault) }

# 対話框の文字を読む文書（タイプ別設定・アウトライン等が中身を持つように）
$sample = Join-Path $work 'sample.cpp'
[IO.File]::WriteAllText($sample, "// sample`r`n#include <stdio.h>`r`nint main(void)`r`n{`r`n`tprintf(`"hello`\n`");`r`n`treturn 0;`r`n}`r`n", $utf8)

# ---- menu：メインメニュー ----
if ($Parts -contains 'menu') {
    try {
        Reset-Ini
        $ed = Start-Editor ''
        $lines = New-Object System.Collections.Generic.List[string]
        $lines.Add('== untitled')
        [W]::DumpMenu($ed, [W]::GetMenu($ed), '', $lines)
        $ed = Start-Editor "`"$sample`""
        $lines.Add('== sample.cpp')
        [W]::DumpMenu($ed, [W]::GetMenu($ed), '', $lines)
        Write-Lines (Join-Path $OutDir 'menu-main.txt') $lines
    } catch { Fail "menu: $_" }
}

# ---- toolbar ----
if ($Parts -contains 'toolbar') {
    try {
        Reset-Ini
        $ed = Start-Editor "`"$sample`""
        $tb = [IntPtr]::Zero
        foreach ($c in [W]::Descendants($ed)) { if ([W]::ClassOf($c) -eq 'ToolbarWindow32') { $tb = $c; break } }
        if ($tb -eq [IntPtr]::Zero) { Fail 'toolbar not found' }
        else {
            Write-Lines (Join-Path $OutDir 'toolbar.txt') ([W]::ToolbarButtons($tb))
            # 窓口全体の画面（ツールバー・ステータスバー・ルーラー等の見た目）
            [W]::SavePng($ed, (Join-Path $OutDir 'editor-window.png'))
            $bars = New-Object System.Collections.Generic.List[string]
            foreach ($c in [W]::Children($ed)) {
                $r = New-Object W+RECT
                [W]::GetWindowRect($c, [ref]$r) | Out-Null
                $bars.Add("child class=$([W]::ClassOf($c)) visible=$([int][W]::IsWindowVisible($c)) size=$($r.Right - $r.Left),$($r.Bottom - $r.Top) text=$([W]::Esc([W]::TextOf($c)))")
            }
            Write-Lines (Join-Path $OutDir 'editor-children.txt') $bars
        }
    } catch { Fail "toolbar: $_" }
}

# ---- dialogs ----
# 名前、機能番号、開く文書（sample か空）、続けて押すボタン（名前=ページ番号:控件ID のリスト）
$dialogCommands = @(
    @('F_OPTION', 31112, 'sample'),
    @('F_OPTION_TYPE', 31111, 'sample'),
    @('F_TYPE_LIST', 31110, 'sample'),
    @('F_SEARCH_DIALOG', 30901, 'sample'),
    @('F_REPLACE_DIALOG', 30904, 'sample'),
    @('F_GREP_DIALOG', 30910, 'sample'),
    @('F_GREP_REPLACE_DLG', 30912, 'sample'),
    @('F_JUMP_DIALOG', 30920, 'sample'),
    @('F_OUTLINE', 30930, 'sample'),
    @('F_FILETREE', 30990, 'sample'),
    @('F_COMPARE', 30950, 'sample'),
    @('F_DIFF_DIALOG', 30976, 'sample'),
    @('F_PRINT_PAGESETUP', 30152, 'sample'),
    @('F_FAVORITE', 31113, 'sample'),
    @('F_CTRL_CODE_DIALOG', 30792, 'sample'),
    @('F_CHG_CHARSET', 31010, 'sample'),
    @('F_PROPERTY_FILE', 30190, 'sample'),
    @('F_ABOUT', 31455, 'sample'),
    @('F_TAGJUMP_KEYWORD', 30946, 'sample'),
    @('F_DLGWINLIST', 31337, 'sample'),
    @('F_PROFILEMGR', 30191, 'sample'),
    @('F_BOOKMARK_VIEW', 30974, 'sample'),
    @('F_EXECMD_DIALOG', 31270, 'sample'),
    @('F_TAGS_MAKE', 30943, 'sample'),
    @('F_DIFF', 30977, 'sample'),
    @('F_TAGJUMP', 30940, 'sample'),
    @('F_EXECKEYMACRO', 31253, 'sample'),
    @('F_PRINT_PREVIEW', 30151, 'sample')
)
# 属性表のページのボタンで開く対話框：名前、機能番号、ページ番号、ボタンの ID
$subDialogs = @(
    @('IDD_WINPOSSIZE', 31112, 1, 'IDC_BUTTON_WINSIZE'),
    @('IDD_SAMECOLOR', 31111, 1, 'IDC_BUTTON_SAMETEXTCOLOR'),
    @('IDD_DIALOG_KEYWORD_SELECT', 31111, 1, 'IDC_BUTTON_KEYWORD_SELECT'),
    @('IDD_PLUGIN_OPTION', 31112, 17, 'IDC_PLUGIN_OPTION')
)
# 控件の ID（src/main/resources/sakura_rc.h）
$ids = @{}
$hh = Join-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot))) 'src\main\resources\sakura_rc.h'
foreach ($l in [IO.File]::ReadAllLines($hh)) { if ($l -match '^#define\s+(\w+)\s+(\d+)') { $ids[$Matches[1]] = [int]$Matches[2] } }

if ($Parts -contains 'dialogs') {
    foreach ($d in $dialogCommands) {
        $name = $d[0]
        try {
            Reset-Ini
            $ed = Start-Editor $(if ($d[2] -eq 'sample') { "`"$sample`"" } else { '' })
            $known = Visible-Dialogs
            Command $ed $d[1]
            $dlg = Find-NewDialog $known 8
            if ($dlg -eq [IntPtr]::Zero) {
                Write-Lines (Join-Path $dialogDir "$name.txt") @("dialog $name", 'none')
                [W]::SavePng($ed, (Join-Path $dialogDir "$name-none.png"))
                continue
            }
            Start-Sleep -Milliseconds 800
            Dump-Dialog $name $dlg
            if (-not (Close-Dialog $dlg)) { Fail "dialog not closed: $name" }
        } catch { Fail "dialog ${name}: $_" }
    }
    foreach ($d in $subDialogs) {
        $name = $d[0]
        try {
            Reset-Ini
            $ed = Start-Editor "`"$sample`""
            $known = Visible-Dialogs
            Command $ed $d[1]
            $sheet = Find-NewDialog $known 8
            if ($sheet -eq [IntPtr]::Zero) { Fail "sheet not found: $name"; continue }
            Start-Sleep -Milliseconds 800
            [W]::SendMessage($sheet, 0x0465, [IntPtr]$d[2], [IntPtr]::Zero) | Out-Null
            Start-Sleep -Milliseconds 400
            $page = [W]::SendMessage($sheet, 0x0476, [IntPtr]::Zero, [IntPtr]::Zero)
            $id = $ids[$d[3]]
            $known = Visible-Dialogs
            $btn = [W]::GetDlgItem($page, $id)
            [W]::PostMessage($page, 0x0111, [IntPtr]$id, $btn) | Out-Null	# WM_COMMAND BN_CLICKED
            $dlg = Find-NewDialog $known 8
            if ($dlg -eq [IntPtr]::Zero) { Write-Lines (Join-Path $dialogDir "$name.txt") @("dialog $name", 'none'); Close-Dialog $sheet | Out-Null; continue }
            Start-Sleep -Milliseconds 600
            Dump-Dialog $name $dlg
            Close-Dialog $dlg | Out-Null
            Close-Dialog $sheet | Out-Null
        } catch { Fail "subdialog ${name}: $_" }
    }
}

Stop-Sakura
Write-Host "done (warnings: $script:failed)"
