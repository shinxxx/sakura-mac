# Copyright (C) 2026, Sakura Editor Organization
#
# SPDX-License-Identifier: Zlib
#
# 第 45 步：Windows 版 sakura.exe で Tests/MacroSamples/WindowsCompare.js を実行して、最後の文書を <OutDir>\WindowsCompare.txt（UTF-8、LF）に書く。
# 第 55 步：ほかのマクロ（WindowsCompare55.js）も同じ。結果のファイルはマクロの名前（<OutDir>\<名前>.txt）
# 第 56 步：マクロが出したメッセージボックス（Merge の結果）は閉じて、文字を「dialog=<文字>」の行で結果の最後に足す（出たときだけ）。
# Mac 版はテストが同じ行を足す。
# Mac 版は App 単元テスト JSMacroTests.testWindowsCompare が同じマクロを実行して、同じ期待値（Tests/MacroSamples/WindowsCompare.txt）と比べる。
param(
	[Parameter(Mandatory = $true)][string]$SakuraExe,
	[Parameter(Mandatory = $true)][string]$Macro,
	[Parameter(Mandatory = $true)][string]$OutDir
)
$ErrorActionPreference = 'Stop'

$SakuraExe = (Resolve-Path $SakuraExe).Path
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path
Get-Process sakura -ErrorAction SilentlyContinue | Stop-Process -Force
# 日本語のメッセージ・設定（Mac 版と同じ）
Get-ChildItem (Split-Path $SakuraExe) -Filter 'sakura_lang_*.dll' | ForEach-Object { Remove-Item $_.FullName }

$shared = Get-Content $Macro -Raw -Encoding utf8
$out = $OutDir.Replace('\', '\\')
$name = [System.IO.Path]::GetFileNameWithoutExtension($Macro)
$tail = @"

function writeUtf8(path, text) {
	var s = new ActiveXObject("ADODB.Stream");
	s.Type = 2;
	s.Charset = "utf-8";
	s.Open();
	s.WriteText(text);
	s.Position = 0;
	s.Type = 1;
	s.Position = 3;	// BOM を除く
	var bin = new ActiveXObject("ADODB.Stream");
	bin.Type = 1;
	bin.Open();
	s.CopyTo(bin);
	bin.SaveToFile(path, 2);
	bin.Close();
	s.Close();
}
var __lines = [];
var __n = Editor.GetLineCount(0);
for (var __i = 1; __i <= __n; __i++) __lines.push(Editor.GetLineStr(__i).replace(/[\r\n]+`$/, ""));
writeUtf8("$out\\$name.txt", __lines.join("\n"));
writeUtf8("$out\\done.txt", "done\n");
"@
$js = "try {`r`n" + $shared + "`r`n} catch (e) {`r`n`tnew ActiveXObject(`"Scripting.FileSystemObject`").CreateTextFile(`"$out\\error.txt`", true).Write(String(e.message));`r`n}`r`n" + $tail
$path = Join-Path $OutDir 'macro.js'
Set-Content $path $js -Encoding utf8BOM

$done = Join-Path $OutDir 'done.txt'
$p = Start-Process $SakuraExe -ArgumentList "-M=`"$path`"" -PassThru
Add-Type @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
public static class SakuraDialogs {
	delegate bool EnumProc(IntPtr hwnd, IntPtr lParam);
	[DllImport("user32.dll")] static extern bool EnumWindows(EnumProc proc, IntPtr lParam);
	[DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
	[DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
	[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder s, int n);
	[DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr hwnd, int id);
	[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder s, int n);
	[DllImport("user32.dll")] static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
	[DllImport("user32.dll")] static extern bool IsWindow(IntPtr hwnd);
	[DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr hwnd, EnumProc proc, IntPtr lParam);
	[DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr hwnd);
	static string ClassOf(IntPtr h) {
		var c = new StringBuilder(64);
		GetClassName(h, c, 64);
		return c.ToString();
	}
	// sakura のプロセスのメッセージボックス（#32770 でアイコン〔ID 20〕のあるもの。「マクロ実行中」の窓は除く）の文字
	// （ID 0xFFFF の STATIC）を読んで、ボタンを押したこと（WM_COMMAND BN_CLICKED）にして閉じる。閉じなければ WM_CLOSE。閉じるまで待つ
	static HashSet<IntPtr> seen = new HashSet<IntPtr>();
	public static List<string> Dismiss() {
		var pids = new HashSet<uint>();
		foreach (var p in Process.GetProcessesByName("sakura")) pids.Add((uint)p.Id);
		var found = new List<IntPtr>();
		EnumWindows((h, l) => {
			uint pid;
			GetWindowThreadProcessId(h, out pid);
			if (!pids.Contains(pid) || !IsWindowVisible(h)) return true;
			if (ClassOf(h) == "#32770" && GetDlgItem(h, 20) != IntPtr.Zero && !seen.Contains(h)) found.Add(h);
			return true;
		}, IntPtr.Zero);
		var texts = new List<string>();
		foreach (var h in found) {
			seen.Add(h);
			var s = GetDlgItem(h, 0xFFFF);
			var b = new StringBuilder(1024);
			if (s != IntPtr.Zero) GetWindowText(s, b, 1024);
			texts.Add(b.ToString());
			var button = IntPtr.Zero;
			EnumChildWindows(h, (c, l) => {
				if (button == IntPtr.Zero && ClassOf(c) == "Button") button = c;
				return true;
			}, IntPtr.Zero);
			if (button != IntPtr.Zero) PostMessage(h, 0x0111, (IntPtr)GetDlgCtrlID(button), button);	// WM_COMMAND BN_CLICKED
			for (int i = 0; i < 20 && IsWindow(h); i++) System.Threading.Thread.Sleep(100);
			if (IsWindow(h)) PostMessage(h, 0x0010, IntPtr.Zero, IntPtr.Zero);	// WM_CLOSE
			for (int i = 0; i < 30 && IsWindow(h); i++) System.Threading.Thread.Sleep(100);
			if (IsWindow(h)) Console.WriteLine("::warning::dialog not closed");
		}
		return texts;
	}
}
'@
$dialogs = @()
$deadline = (Get-Date).AddMinutes(5)
while ((Get-Date) -lt $deadline -and -not (Test-Path $done)) {
	Start-Sleep -Milliseconds 500
	foreach ($t in [SakuraDialogs]::Dismiss()) { $dialogs += $t; Write-Host "dialog: $t" }
}
if (-not (Test-Path $done)) {
	# 止まったときの画面（メッセージボックス等）
	Add-Type -AssemblyName System.Windows.Forms, System.Drawing
	$bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
	$bmp = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
	$g = [System.Drawing.Graphics]::FromImage($bmp)
	$g.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
	$bmp.Save((Join-Path $OutDir 'timeout.png'))
}
Get-Process sakura -ErrorAction SilentlyContinue | Stop-Process -Force
if (Test-Path (Join-Path $OutDir 'error.txt')) { Write-Host "::error::macro error: $(Get-Content (Join-Path $OutDir 'error.txt'))" }
if (-not (Test-Path $done)) { throw 'macro did not finish' }
if ($dialogs.Count -gt 0) {
	$result = Join-Path $OutDir "$name.txt"
	$text = [System.IO.File]::ReadAllText($result, [System.Text.Encoding]::UTF8)
	foreach ($t in $dialogs) { $text += "`ndialog=$($t -replace '\r?\n', '<LF>')" }
	[System.IO.File]::WriteAllText($result, $text, (New-Object System.Text.UTF8Encoding $false))
}
