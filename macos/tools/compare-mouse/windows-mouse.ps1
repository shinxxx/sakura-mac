# Copyright (C) 2026, Sakura Editor Organization
#
# SPDX-License-Identifier: Zlib
#
# 第 8 次の全面重測：Windows 版（公式の sakura.exe）を本物のマウスで操作して、キャレット・選択範囲・文書を ops/<組>.tsv の 1 操作ごとに書く。
# 状態は登録マクロ（[Macro] Name[000]。WM_COMMAND F_USERMACRO_0）で読む。Mac 版は同じ一覧を手元で動かして比べる。
param(
	[Parameter(Mandatory = $true)][string]$SakuraExe,
	[Parameter(Mandatory = $true)][string]$Ops,
	[Parameter(Mandatory = $true)][string]$OutDir,
	[int]$Settle = 60
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
public static class MouseCompare {
	[StructLayout(LayoutKind.Sequential)] struct RECT { public int Left, Top, Right, Bottom; }
	[StructLayout(LayoutKind.Sequential)] struct POINT { public int X, Y; }
	[StructLayout(LayoutKind.Sequential)] struct GUITHREADINFO {
		public int cbSize, flags;
		public IntPtr hwndActive, hwndFocus, hwndCapture, hwndMenuOwner, hwndMoveSize, hwndCaret;
		public RECT rcCaret;
	}
	delegate bool EnumProc(IntPtr hwnd, IntPtr lParam);
	[DllImport("user32.dll")] static extern bool EnumWindows(EnumProc proc, IntPtr lParam);
	[DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, EnumProc proc, IntPtr lParam);
	[DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
	[DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
	[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder s, int n);
	[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder s, int n);
	[DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
	[DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hwnd);
	[DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
	[DllImport("user32.dll")] static extern bool ShowWindow(IntPtr hwnd, int cmd);
	[DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr hwnd, out RECT r);
	[DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr hwnd, ref POINT pt);
	[DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint tid, ref GUITHREADINFO info);
	[DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
	[DllImport("user32.dll")] static extern void mouse_event(uint flags, int dx, int dy, uint data, IntPtr extra);
	[DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, IntPtr extra);
	[DllImport("user32.dll")] static extern bool SetDoubleClickTime(uint ms);
	[DllImport("user32.dll")] static extern uint GetDoubleClickTime();
	[DllImport("user32.dll")] static extern bool SetProcessDPIAware();

	static IntPtr main = IntPtr.Zero;
	static string dir;
	static readonly Encoding utf8 = new UTF8Encoding(false);
	static int x0, y0, height, lineHeight, lastX = -1000, lastY = -1000, settle;
	static double unit;
	static readonly Stopwatch clock = Stopwatch.StartNew();
	static long lastPress = -10000;

	static string ClassOf(IntPtr h) { var s = new StringBuilder(128); GetClassName(h, s, 128); return s.ToString(); }
	static string TextOf(IntPtr h) { var s = new StringBuilder(512); GetWindowText(h, s, 512); return s.ToString(); }
	// 編集の窓口：ステータスバーのある見えている窓口
	static IntPtr FindEditor() {
		var pids = new HashSet<uint>();
		foreach (var p in Process.GetProcessesByName("sakura")) pids.Add((uint)p.Id);
		var found = IntPtr.Zero;
		EnumWindows((h, l) => {
			uint pid; GetWindowThreadProcessId(h, out pid);
			if (!pids.Contains(pid) || !IsWindowVisible(h)) return true;
			EnumChildWindows(h, (c, m) => { if (ClassOf(c) == "msctls_statusbar32") { found = h; return false; } return true; }, IntPtr.Zero);
			return found == IntPtr.Zero;
		}, IntPtr.Zero);
		return found;
	}
	static int[] Caret() {
		uint pid; uint tid = GetWindowThreadProcessId(main, out pid);
		var info = new GUITHREADINFO(); info.cbSize = Marshal.SizeOf(typeof(GUITHREADINFO));
		if (!GetGUIThreadInfo(tid, ref info) || info.hwndCaret == IntPtr.Zero) throw new Exception("caret not found");
		var pt = new POINT(); pt.X = info.rcCaret.Left; pt.Y = info.rcCaret.Top;
		ClientToScreen(info.hwndCaret, ref pt);
		return new int[] { pt.X, pt.Y, info.rcCaret.Bottom - info.rcCaret.Top };
	}
	static string Macro(string js) {
		string cmd = Path.Combine(dir, "cmd.js"), res = Path.Combine(dir, "res.txt");
		File.WriteAllText(cmd, js, utf8);
		if (File.Exists(res)) File.Delete(res);
		IntPtr r;
		SendMessageTimeout(main, 0x0111, (IntPtr)31600, IntPtr.Zero, 0x0002, 15000, out r);	// WM_COMMAND F_USERMACRO_0, SMTO_ABORTIFHUNG
		for (int i = 0; i < 100 && !File.Exists(res); i++) Thread.Sleep(20);
		return File.Exists(res) ? File.ReadAllText(res, utf8) : "no result";
	}
	static int X(double cell) { return x0 + (int)Math.Floor(cell * unit); }
	static int Y(int row) { return y0 + (row - 1) * lineHeight + height / 2; }
	static void Key(byte vk, bool up) { keybd_event(vk, 0, up ? 2u : 0u, IntPtr.Zero); Thread.Sleep(8); }
	static void Mouse(string mods, int count, List<double[]> points) {
		int x = X(points[0][1]), y = Y((int)points[0][0]);
		// 前に押した所の近くなら、ダブルクリックの時間が過ぎるのを待つ
		if (Math.Abs(x - lastX) <= 10 && Math.Abs(y - lastY) <= 10) {
			long wait = GetDoubleClickTime() + 120 - (clock.ElapsedMilliseconds - lastPress);
			if (wait > 0) Thread.Sleep((int)wait);
		}
		SetCursorPos(x, y); Thread.Sleep(12);
		bool shift = mods.Contains("S"), alt = mods.Contains("A"), ctrl = mods.Contains("C");
		if (shift) Key(0x10, false);
		if (ctrl) Key(0x11, false);
		if (alt) Key(0x12, false);
		for (int i = 0; i < count; i++) {
			mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); Thread.Sleep(14);
			lastPress = clock.ElapsedMilliseconds; lastX = x; lastY = y;
			if (i == count - 1) {
				int px = x, py = y;
				for (int k = 1; k < points.Count; k++) {
					int nx = X(points[k][1]), ny = Y((int)points[k][0]);
					for (int s = 1; s <= 4; s++) { SetCursorPos(px + (nx - px) * s / 4, py + (ny - py) * s / 4); Thread.Sleep(12); }
					px = nx; py = ny;
				}
			}
			mouse_event(0x0004, 0, 0, 0, IntPtr.Zero); Thread.Sleep(14);
		}
		if (alt) { Key(0x11, false); Key(0x11, true); Key(0x12, true); }	// Ctrl：Alt を離したときにメニューに入らないように
		if (ctrl) Key(0x11, true);
		if (shift) Key(0x10, true);
		Thread.Sleep(settle);
	}
	static void Front() {
		if (GetForegroundWindow() == main) return;
		RECT r; GetWindowRect(main, out r);
		SetForegroundWindow(main); Thread.Sleep(200);
		if (GetForegroundWindow() != main) { SetCursorPos((r.Left + r.Right) / 2, r.Top + 14); mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); Thread.Sleep(50); mouse_event(0x0004, 0, 0, 0, IntPtr.Zero); Thread.Sleep(400); }
	}
	public static string Info = "";
	public static void Run(string opsFile, string outFile, string workDir, string common, int settleMs) {
		dir = workDir; settle = settleMs;
		for (int i = 0; i < 100 && (main = FindEditor()) == IntPtr.Zero; i++) Thread.Sleep(300);
		if (main == IntPtr.Zero) throw new Exception("editor window not found");
		SetDoubleClickTime(300);
		ShowWindow(main, 3); Thread.Sleep(800);	// 最大化
		Front();
		// 寸法：半角の幅・行の高さ
		string first = Macro(common + "\nnewDoc(2, 120, 4, \"abcdefghijklmnopqrstuvwxyz\\r\\nb\"); state()");
		int[] a = Caret(); Macro(common + "\nat(1, 21); state()"); int[] b = Caret(); Macro(common + "\nat(2, 1); state()"); int[] c = Caret();
		unit = (b[0] - a[0]) / 20.0; lineHeight = c[1] - a[1];
		Info = string.Format(CultureInfo.InvariantCulture, "first={0} unit={1} line={2} origin={3},{4} caret={5} dbl={6} title={7}", first, unit, lineHeight, a[0], a[1], a[2], GetDoubleClickTime(), TextOf(main));
		if (unit < 3 || lineHeight < 6) throw new Exception("bad geometry: " + Info);
		using (var w = new StreamWriter(outFile, false, utf8)) {
			w.NewLine = "\n";
			string id = "?"; int step = 0, n = 0, lost = 0;
			foreach (var line in File.ReadAllLines(opsFile, utf8)) {
				var f = line.Split('\t');
				string r = null, op = line;
				switch (f[0]) {
				case "doc":
					id = f[1]; step = 0;
					if (GetForegroundWindow() != main) { lost++; Front(); }
					Macro(common + "\nnewDoc(" + f[2] + ", " + f[3] + ", " + f[4] + ", \"" + f[5].Replace("\"", "\\\"") + "\"); state()");
					a = Caret(); x0 = a[0]; y0 = a[1]; height = a[2];
					op = null; break;
				case "at": r = Macro(common + "\nat(" + f[1] + ", " + f[2] + "); state()"); break;
				case "mouse":
					var points = new List<double[]>();
					foreach (var p in f[3].Split(';')) { var q = p.Split(','); points.Add(new double[] { int.Parse(q[0]), double.Parse(q[1], CultureInfo.InvariantCulture) }); }
					Mouse(f[1], int.Parse(f[2]), points);
					r = Macro(common + "\nstate()"); n++; break;
				case "mac": r = Macro(common + "\n" + f[1] + "; state()"); n++; break;
				default: op = null; break;
				}
				if (op != null && r != null) { w.WriteLine(id + "." + step + "=" + op.Replace("\t", " ") + " -> " + r); step++; if (n % 200 == 0) w.Flush(); }
			}
			w.WriteLine("end ops=" + n + " lost=" + lost);
		}
	}
}
'@
$SakuraExe = (Resolve-Path $SakuraExe).Path
$Ops = (Resolve-Path $Ops).Path
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path
$name = [IO.Path]::GetFileNameWithoutExtension($Ops)
$work = Join-Path $env:RUNNER_TEMP "mouse-$name"
New-Item -ItemType Directory -Force -Path $work | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
Get-Process sakura -ErrorAction SilentlyContinue | Stop-Process -Force
Get-ChildItem (Split-Path $SakuraExe) -Filter 'sakura_lang_*.dll' | ForEach-Object { Remove-Item $_.FullName }

# 状態を読む登録マクロ：cmd.js を読んで実行し、値を res.txt に書く
$w = $work.Replace('\', '\\')
$run = @"
function readUtf8(p) { var s = new ActiveXObject("ADODB.Stream"); s.Type = 2; s.Charset = "utf-8"; s.Open(); s.LoadFromFile(p); var t = s.ReadText(); s.Close(); return t; }
function writeUtf8(path, text) {
	var s = new ActiveXObject("ADODB.Stream"); s.Type = 2; s.Charset = "utf-8"; s.Open(); s.WriteText(text); s.Position = 0; s.Type = 1; s.Position = 3;
	var bin = new ActiveXObject("ADODB.Stream"); bin.Type = 1; bin.Open(); s.CopyTo(bin); bin.SaveToFile(path, 2); bin.Close(); s.Close();
}
var __r;
try { __r = eval(readUtf8("$w\\cmd.js")); } catch (e) { __r = "error " + e.message; }
writeUtf8("$w\\res.txt", String(__r));
"@
[IO.File]::WriteAllText((Join-Path $work 'run.js'), $run, (New-Object System.Text.UTF8Encoding($true)))

# 設定：一覧の始めの set と登録マクロ
$settings = @("// SAKURA-INI: Macro`tName[000]`trun", "// SAKURA-INI: Macro`tFile[000]`t$(Join-Path $work 'run.js')", "// SAKURA-INI: Macro`tReloadWhenExecute[000]`t0")
foreach ($l in Get-Content $Ops -Encoding utf8 -TotalCount 20) { if ($l.StartsWith("set`t")) { $settings += "// SAKURA-INI: " + $l.Substring(4) } }
$header = Join-Path $work 'settings.js'
[IO.File]::WriteAllText($header, (($settings -join "`n") + "`n"), $utf8)
$iniDir = Split-Path $SakuraExe
Get-ChildItem $iniDir -Filter '*.ini' | Remove-Item -Force
python macos/tools/compare73/apply_ini73.py macos/tools/compare69/windows-default.ini $header (Join-Path $iniDir 'sakura.ini')

Start-Process $SakuraExe | Out-Null
Start-Sleep -Seconds 2
function Save-Screen([string]$file) {
	$b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
	$bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
	$g = [System.Drawing.Graphics]::FromImage($bmp)
	$g.CopyFromScreen(0, 0, 0, 0, $bmp.Size)
	$bmp.Save((Join-Path $OutDir $file), [System.Drawing.Imaging.ImageFormat]::Png)
	$g.Dispose(); $bmp.Dispose()
}
$common = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'common.js'), $utf8)
$sw = [Diagnostics.Stopwatch]::StartNew()
try {
	[MouseCompare]::Run($Ops, (Join-Path $OutDir "$name.txt"), $work, $common, $Settle)
} finally {
	Write-Host "$([MouseCompare]::Info)"
	Write-Host ("MOUSE-TIME {0} {1:N1}s" -f $name, $sw.Elapsed.TotalSeconds)
	try { Save-Screen "$name.png" } catch { Write-Host "screenshot failed: $_" }
	Get-Process sakura -ErrorAction SilentlyContinue | Stop-Process -Force
}
