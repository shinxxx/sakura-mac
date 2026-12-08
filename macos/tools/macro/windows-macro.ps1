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
	[Parameter(Mandatory = $true)][string]$OutDir,
	# 第 63 步：アウトプットウィンドウ（TraceOut）の文字も読んで、結果の最後に output= の行で書く
	[switch]$OutputWindow,
	# 第 69 步：待つ時間（分）。大きいマクロ（WindowsCompare69A.js）用
	[int]$Minutes = 5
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
	[DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr hwnd, EnumProc proc, IntPtr lParam);
	[DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
	[DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
	[DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr hwnd);
	[DllImport("user32.dll")] static extern bool IsWindow(IntPtr hwnd);
	[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder s, int n);
	[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder s, int n);
	[DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr hwnd, int id);
	[DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr hwnd);
	[DllImport("user32.dll")] static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
	[DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
	[DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hwnd);
	static string ClassOf(IntPtr h) {
		var c = new StringBuilder(64);
		GetClassName(h, c, 64);
		return c.ToString();
	}
	static string TextOf(IntPtr h) {
		var b = new StringBuilder(1024);
		if (h != IntPtr.Zero) GetWindowText(h, b, 1024);
		return b.ToString();
	}
	static bool WaitClosed(IntPtr h, int ms) {
		for (int i = 0; i < ms / 100 && IsWindow(h); i++) System.Threading.Thread.Sleep(100);
		return !IsWindow(h);
	}
	static bool HasListBox(IntPtr h) {
		bool found = false;
		EnumChildWindows(h, (c, l) => { if (ClassOf(c) == "ListBox" && GetDlgCtrlID(c) == 1281) found = true; return true; }, IntPtr.Zero);	// IDC_LIST_WORDS
		return found;
	}
	// 第 94 步：アウトライン解析の窓（原版 IDD_FUNCLIST。TreeView IDC_TREE_FL(1137) がある）
	static bool HasOutlineTree(IntPtr h) {
		bool found = false;
		EnumChildWindows(h, (c, l) => { if (ClassOf(c) == "SysTreeView32" && GetDlgCtrlID(c) == 1137) found = true; return true; }, IntPtr.Zero);	// IDC_TREE_FL
		return found;
	}
	static HashSet<IntPtr> seen = new HashSet<IntPtr>();
	public static List<string> Log = new List<string>();
	// sakura のプロセスのメッセージボックス（#32770。「マクロ実行中」「置換中」の窓は除く）の文字（ID 0xFFFF の STATIC）を読んで、
	// ボタンを押して閉じる（WM_COMMAND BN_CLICKED → BM_CLICK → WM_CLOSE の順に、閉じるまで）。どうやって閉じたかは Log に書く
	public static List<string> Dismiss() {
		var pids = new HashSet<uint>();
		foreach (var p in Process.GetProcessesByName("sakura")) pids.Add((uint)p.Id);
		var found = new List<IntPtr>();
		EnumWindows((h, l) => {
			uint pid;
			GetWindowThreadProcessId(h, out pid);
			if (pids.Contains(pid) && IsWindowVisible(h) && ClassOf(h) == "#32770" && !seen.Contains(h)) found.Add(h);
			return true;
		}, IntPtr.Zero);
		var texts = new List<string>();
		foreach (var h in found) {
			var text = TextOf(GetDlgItem(h, 0xFFFF));
			// 第 86 步：「置換中です」（すべて置換の進み具合の窓）も押さない。最初のボタンは「キャンセル」なので、押すと置換が途中で止まる
			if (text.StartsWith("マクロ実行中") || text.StartsWith("置換中")) continue;
			// 第 92 步：入力補完の一覧（原版 IDD_HOKAN。題名なし・ListBox IDC_LIST_WORDS(1281) だけ）はメッセージボックスではない：閉じない・記録しない
			if (TextOf(h) == "" && HasListBox(h)) continue;
			// 第 94 步：アウトライン解析の窓（フローティング）もメッセージボックスではない：閉じない・記録しない
			if (HasOutlineTree(h)) continue;
			seen.Add(h);
			texts.Add(text);
			var button = IntPtr.Zero;
			var children = new StringBuilder();
			EnumChildWindows(h, (c, l) => {
				var cls = ClassOf(c);
				children.AppendFormat(" [{0} {1} '{2}']", cls, GetDlgCtrlID(c), TextOf(c));
				if (button == IntPtr.Zero && cls == "Button") button = c;
				return true;
			}, IntPtr.Zero);
			Log.Add("dialog '" + TextOf(h) + "' enabled=" + IsWindowEnabled(h) + children);
			if (button != IntPtr.Zero) PostMessage(h, 0x0111, (IntPtr)GetDlgCtrlID(button), button);	// WM_COMMAND BN_CLICKED
			if (WaitClosed(h, 2000)) { Log.Add("closed by WM_COMMAND"); continue; }
			if (button != IntPtr.Zero) {
				SetForegroundWindow(h);
				IntPtr r;
				SendMessageTimeout(button, 0x00F5, IntPtr.Zero, IntPtr.Zero, 0x0002, 2000, out r);	// BM_CLICK, SMTO_ABORTIFHUNG
			}
			if (WaitClosed(h, 2000)) { Log.Add("closed by BM_CLICK"); continue; }
			PostMessage(h, 0x0010, IntPtr.Zero, IntPtr.Zero);	// WM_CLOSE
			Log.Add(WaitClosed(h, 3000) ? "closed by WM_CLOSE" : "not closed");
		}
		return texts;
	}
}
'@
$dialogs = @()
$deadline = (Get-Date).AddMinutes($Minutes)
while ((Get-Date) -lt $deadline -and -not (Test-Path $done)) {
	Start-Sleep -Milliseconds 500
	foreach ($t in [SakuraDialogs]::Dismiss()) { $dialogs += $t }
	foreach ($l in [SakuraDialogs]::Log) { Write-Host $l }
	[SakuraDialogs]::Log.Clear()
}
if (-not (Test-Path $done)) {
	# 止まったときの sakura の窓口（第 64 步：見えない対話框・別の種類の窓口で止まったときに分かるように）
	foreach ($sp in Get-Process sakura -ErrorAction SilentlyContinue) { Write-Host "sakura pid=$($sp.Id) responding=$($sp.Responding) title='$($sp.MainWindowTitle)'" }
	# 止まったときの画面（メッセージボックス等）
	Add-Type -AssemblyName System.Windows.Forms, System.Drawing
	$bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
	$bmp = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
	$g = [System.Drawing.Graphics]::FromImage($bmp)
	$g.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
	$bmp.Save((Join-Path $OutDir 'timeout.png'))
}
$outputText = $null
if ($OutputWindow -and (Test-Path $done)) {
	# タイトルが「アウトプット」で始まる sakura の窓口に F_SELECTALL（30401）・F_COPY（30602）を送ってクリップボードを読む
	Add-Type @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
public static class SakuraOutput {
	delegate bool EnumProc(IntPtr hwnd, IntPtr lParam);
	[DllImport("user32.dll")] static extern bool EnumWindows(EnumProc proc, IntPtr lParam);
	[DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
	[DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
	[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder s, int n);
	[DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
	public static string Title = "";
	public static IntPtr Find() {
		var pids = new HashSet<uint>();
		foreach (var p in Process.GetProcessesByName("sakura")) pids.Add((uint)p.Id);
		var found = IntPtr.Zero;
		EnumWindows((h, l) => {
			uint pid;
			GetWindowThreadProcessId(h, out pid);
			if (!pids.Contains(pid) || !IsWindowVisible(h)) return true;
			var b = new StringBuilder(512);
			GetWindowText(h, b, 512);
			if (b.ToString().StartsWith("\u30A2\u30A6\u30C8\u30D7\u30C3\u30C8")) { found = h; Title = b.ToString(); return false; }
			return true;
		}, IntPtr.Zero);
		return found;
	}
	public static void Command(IntPtr hwnd, int code) {
		IntPtr r;
		SendMessageTimeout(hwnd, 0x0111, (IntPtr)code, IntPtr.Zero, 0x0002, 10000, out r);	// WM_COMMAND, SMTO_ABORTIFHUNG
	}
}
'@
	$hwnd = [IntPtr]::Zero
	for ($i = 0; $i -lt 50 -and $hwnd -eq [IntPtr]::Zero; $i++) { Start-Sleep -Milliseconds 200; $hwnd = [SakuraOutput]::Find() }
	if ($hwnd -eq [IntPtr]::Zero) { throw 'output window not found' }
	Write-Host "output window: $([SakuraOutput]::Title)"
	Set-Clipboard -Value 'empty'
	[SakuraOutput]::Command($hwnd, 30401)
	[SakuraOutput]::Command($hwnd, 30602)
	Start-Sleep -Milliseconds 500
	$outputText = Get-Clipboard -Raw
	if ($null -eq $outputText) { $outputText = '' }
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
if ($null -ne $outputText) {
	$result = Join-Path $OutDir "$name.txt"
	$text = [System.IO.File]::ReadAllText($result, [System.Text.Encoding]::UTF8)
	$escaped = $outputText -replace "`r`n", '<CRLF>' -replace "`r", '<CR>' -replace "`n", '<LF>' -replace "`t", '<TAB>'
	$escaped = [regex]::Replace($escaped, '[\x00-\x1f\x7f]', { param($m) '<' + [int][char]$m.Value + '>' })
	$text += "`noutput=$escaped"
	[System.IO.File]::WriteAllText($result, $text, (New-Object System.Text.UTF8Encoding $false))
}
