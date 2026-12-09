# Copyright (C) 2026, Sakura Editor Organization
#
# SPDX-License-Identifier: Zlib
#
# Windows 版の既定のフォント「ＭＳ ゴシック」で字の幅を測る（2026-12-01。CI の charwidth-windows）。
# 原版 CCharWidthCache::QueryPixelWidth と同じ：GetTextExtentPoint32W で測り、等幅フォントで半角（'a'）より
# 少しでも広ければ全角（2 桁）。ＭＳ ゴシックにない字は「-」（原版も他のフォントで描く。Mac 版の規則は DefaultFontTests）
#   BMP の字（U+0020–U+FFFF、サロゲート・私用領域を除く）のうちＭＳ ゴシックにある字をすべて測る
#   出力: <OutDir>\msgothic.txt（16 進のコードポイント TAB 桁数（幅 0 は 0） TAB 幅 px）。ＭＳ ゴシックにない字は
#         <OutDir>\msgothic-missing.txt（同じ形。第 76 步：原版はそれも同じ測り方で桁を決める）
#         <OutDir>\msgothic-control.txt（同じ形。第 101 步：制御文字 U+0001–U+001F（TAB・LF・CR を除く）・U+007F–U+009F。フォントにあるかは問わない）
param(
    [Parameter(Mandatory = $true)][string]$OutDir
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class CharWidthWin32 {
    [StructLayout(LayoutKind.Sequential)] public struct SIZE { public int cx; public int cy; }
    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateFontW(int h, int w, int esc, int orient, int weight, uint italic, uint underline, uint strike, uint charset, uint outPrec, uint clipPrec, uint quality, uint pitch, string face);
    [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr hdc);
    [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr hdc, IntPtr obj);
    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)] static extern bool GetTextExtentPoint32W(IntPtr hdc, string s, int n, out SIZE size);
    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)] static extern int GetTextFaceW(IntPtr hdc, int n, StringBuilder face);
    [DllImport("gdi32.dll", CharSet = CharSet.Unicode)] static extern uint GetGlyphIndicesW(IntPtr hdc, string s, int n, [Out] ushort[] glyphs, uint flags);
    static IntPtr dc;
    public static string Open() {
        dc = CreateCompatibleDC(IntPtr.Zero);
        // 原版の既定（ＭＳ ゴシック 10pt = 13px、SHIFTJIS_CHARSET、FIXED_PITCH | FF_MODERN）
        IntPtr font = CreateFontW(-13, 0, 0, 0, 400, 0, 0, 0, 128, 0, 0, 0, 1 | 0x30, "ＭＳ ゴシック");
        SelectObject(dc, font);
        var face = new StringBuilder(64);
        GetTextFaceW(dc, 64, face);
        return face.ToString();
    }
    public static int Width(string s) { SIZE size; GetTextExtentPoint32W(dc, s, s.Length, out size); return size.cx; }
    public static bool Has(string s) {
        var g = new ushort[s.Length];
        GetGlyphIndicesW(dc, s, s.Length, g, 1);
        foreach (var x in g) if (x == 0xFFFF) return false;
        return true;
    }
}
"@
$face = [CharWidthWin32]::Open()
"face: $face"
if ($face -ne "$([char]0xFF2D)$([char]0xFF33) $([char]0x30B4)$([char]0x30B7)$([char]0x30C3)$([char]0x30AF)" -and $face -ne 'MS Gothic') { throw "MS Gothic is not installed (face: $face)" }
$half = [CharWidthWin32]::Width('a')
"half width: $half px"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$lines = New-Object System.Collections.Generic.List[string]
$missing = New-Object System.Collections.Generic.List[string]
for ($cp = 0x20; $cp -le 0xFFFF; $cp++) {
    if (($cp -ge 0xD800 -and $cp -le 0xF8FF) -or ($cp -ge 0x7F -and $cp -lt 0xA0)) { continue }
    $s = [string][char]$cp
    $w = [CharWidthWin32]::Width($s)
    # 第 76 步：ＭＳ ゴシックにない字も原版は同じ GetTextExtentPoint32W の幅で桁を決める（別ファイル）
    if (-not [CharWidthWin32]::Has($s)) {
        $cellsMissing = if ($w -eq 0) { 0 } elseif ($w -gt $half) { 2 } else { 1 }
        $missing.Add(('{0:X4}' -f $cp) + "`t$cellsMissing`t$w")
        continue
    }
    $cells = if ($w -eq 0) { 0 } elseif ($w -gt $half) { 2 } else { 1 }
    $lines.Add(('{0:X4}' -f $cp) + "`t$cells`t$w")
}
# 第 101 步：制御文字も原版は同じ GetTextExtentPoint32W の幅で桁を決める（U+0001 は全角近い幅）
$control = New-Object System.Collections.Generic.List[string]
foreach ($cp in @(0x01..0x1F) + @(0x7F..0x9F)) {
    if ($cp -eq 0x09 -or $cp -eq 0x0A -or $cp -eq 0x0D) { continue }
    $w = [CharWidthWin32]::Width([string][char]$cp)
    $cells = if ($w -eq 0) { 0 } elseif ($w -gt $half) { 2 } else { 1 }
    $control.Add(('{0:X4}' -f $cp) + "`t$cells`t$w")
}
[System.IO.File]::WriteAllText((Join-Path $OutDir 'msgothic-control.txt'), ($control -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))
[System.IO.File]::WriteAllText((Join-Path $OutDir 'msgothic.txt'), ($lines -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))
[System.IO.File]::WriteAllText((Join-Path $OutDir 'msgothic-missing.txt'), ($missing -join "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))
"$($lines.Count) chars"
