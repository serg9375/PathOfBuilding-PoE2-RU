# Dev-only: снимает скриншоты экранов PoB без реального ввода (см. src/Russian/Shots.lua).
# Запуск: powershell -File ru\tools\shots.ps1 <каталог для PNG> [имя сборки.xml] [-Builds каталог_копии]
# PoB стартует свёрнутым без активации (SW_SHOWMINNOACTIVE), мышь и клавиатура не используются.
param([Parameter(Mandatory)][string]$Out, [string]$Build = "", [int]$TimeoutSec = 240, [string]$Builds = "")

$root = (Resolve-Path "$PSScriptRoot\..\..").Path
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path

Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class ShotsNative {
	[StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
	[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
	[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
	[DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
	[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct STARTUPINFO {
		public int cb; public string lpReserved, lpDesktop, lpTitle;
		public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
		public short wShowWindow, cbReserved2; public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
	}
	[StructLayout(LayoutKind.Sequential)] public struct PROCESS_INFORMATION { public IntPtr hProcess, hThread; public int dwProcessId, dwThreadId; }
	[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
	public static extern bool CreateProcess(string app, string cmd, IntPtr pa, IntPtr ta, bool inherit, uint flags, IntPtr env, string dir, ref STARTUPINFO si, out PROCESS_INFORMATION pi);
	[DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern IntPtr CreateDesktop(string name, IntPtr dev, IntPtr devmode, int flags, uint access, IntPtr sa);
	[DllImport("user32.dll")] public static extern bool CloseDesktop(IntPtr h);
	public static string Fg() { var sb = new StringBuilder(256); GetWindowText(GetForegroundWindow(), sb, 256); return sb.ToString(); }
	public static string Cur() { POINT p; GetCursorPos(out p); return p.X + "," + p.Y; }
	public static int Start(string exe, string dir, string desktop) {
		var si = new STARTUPINFO(); si.cb = Marshal.SizeOf(si); si.lpDesktop = desktop; si.dwFlags = 1; si.wShowWindow = 7; // SW_SHOWMINNOACTIVE
		PROCESS_INFORMATION pi;
		if (!CreateProcess(exe, "\"" + exe + "\"", IntPtr.Zero, IntPtr.Zero, false, 0, IntPtr.Zero, dir, ref si, out pi)) throw new Exception("CreateProcess " + Marshal.GetLastWin32Error());
		return pi.dwProcessId;
	}
}
"@

$env:POB_RU_SHOTS = $Out.Replace('\', '/')
if ($Build) { $env:POB_RU_BUILD = $Build } else { Remove-Item Env:POB_RU_BUILD -ErrorAction SilentlyContinue }

# Каталог сборок: только копия (оригиналы пользователя не трогаем), задаётся -Builds
if ($Builds) { $env:POB_RU_BUILDS = (Resolve-Path $Builds).Path.Replace([string][char]92, '/') } else { Remove-Item Env:POB_RU_BUILDS -ErrorAction SilentlyContinue }
Get-ChildItem $Out -Filter *.png -ErrorAction SilentlyContinue | Remove-Item

$fg0 = [ShotsNative]::Fg(); $cur0 = [ShotsNative]::Cur()
# Отдельный рабочий стол: окно PoB не получает фокус и не видно пользователю (на своём столе активация окна не затрагивает ввод пользователя)
$deskName = "pob_ru_shots_$PID"
$desk = [ShotsNative]::CreateDesktop($deskName, [IntPtr]::Zero, [IntPtr]::Zero, 0, 0x10000000, [IntPtr]::Zero)
if ($desk -eq [IntPtr]::Zero) { throw "CreateDesktop failed" }
$procId = [ShotsNative]::Start("$root\runtime\Path{space}of{space}Building-PoE2.exe", "$root\runtime", $deskName)
$proc = Get-Process -Id $procId
if (-not $proc.WaitForExit($TimeoutSec * 1000)) { $proc.Kill(); Write-Warning "Таймаут, PoB остановлен" }
[void][ShotsNative]::CloseDesktop($desk)
$fg1 = [ShotsNative]::Fg(); $cur1 = [ShotsNative]::Cur()

"Окно в фокусе до/после: '$fg0' / '$fg1'"
"Курсор до/после: $cur0 / $cur1"
"Снимки: " + (@(Get-ChildItem $Out -Filter *.png).Count) + " в $Out"


