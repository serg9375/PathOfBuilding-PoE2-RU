# Dev-only: обход интерфейса PoB на отдельном рабочем столе (см. src/Russian/Audit.lua).
# Запуск: powershell -File ru\tools\audit_ui.ps1 <каталог отчёта> [имя сборки.xml] [-Tag ru|en] [-NoShot] [-Only шаблон] [-Builds каталог_копии]
# Окно PoB стартует свёрнутым без активации; мышь и клавиатура пользователя не используются.
param([Parameter(Mandatory)][string]$Out, [string]$Build = "", [string]$Tag = "ru", [switch]$NoShot, [string]$Only = "", [int]$TimeoutSec = 900, [string]$Builds = "")

$root = (Resolve-Path "$PSScriptRoot\..\..").Path
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class AuditNative {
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
	public static int Start(string exe, string dir, string desktop) {
		var si = new STARTUPINFO(); si.cb = Marshal.SizeOf(si); si.lpDesktop = desktop; si.dwFlags = 1; si.wShowWindow = 7;
		PROCESS_INFORMATION pi;
		if (!CreateProcess(exe, "\"" + exe + "\"", IntPtr.Zero, IntPtr.Zero, false, 0, IntPtr.Zero, dir, ref si, out pi)) throw new Exception("CreateProcess " + Marshal.GetLastWin32Error());
		return pi.dwProcessId;
	}
}
"@

$env:POB_RU_AUDIT = $Out.Replace('\', '/')
$env:POB_RU_TAG = $Tag
if ($Build) { $env:POB_RU_BUILD = $Build } else { Remove-Item Env:POB_RU_BUILD -ErrorAction SilentlyContinue }
if ($NoShot) { $env:POB_RU_NOSHOT = "1" } else { Remove-Item Env:POB_RU_NOSHOT -ErrorAction SilentlyContinue }
if ($Only) { $env:POB_RU_ONLY = $Only } else { Remove-Item Env:POB_RU_ONLY -ErrorAction SilentlyContinue }
if ($Builds) { $env:POB_RU_BUILDS = (Resolve-Path $Builds).Path.Replace([string][char]92, "/") } else { Remove-Item Env:POB_RU_BUILDS -ErrorAction SilentlyContinue }
if ($Tag -eq "en") { $env:POB_RU_OFF = "1" } else { Remove-Item Env:POB_RU_OFF -ErrorAction SilentlyContinue }
Remove-Item Env:POB_RU_SHOTS -ErrorAction SilentlyContinue
Get-ChildItem $Out -File | Remove-Item -ErrorAction SilentlyContinue
if (Test-Path "$Out\shots") { Remove-Item "$Out\shots" -Recurse -Force }
New-Item -ItemType Directory -Force "$Out\shots" | Out-Null

# Отдельный рабочий стол (имя отличается от shots.ps1, чтобы агенты не мешали друг другу)
$deskName = "pob_ru_audit_ui_$PID"
$desk = [AuditNative]::CreateDesktop($deskName, [IntPtr]::Zero, [IntPtr]::Zero, 0, 0x10000000, [IntPtr]::Zero)
if ($desk -eq [IntPtr]::Zero) { throw "CreateDesktop failed" }
$procId = [AuditNative]::Start("$root\runtime\Path{space}of{space}Building-PoE2.exe", "$root\runtime", $deskName)
$proc = Get-Process -Id $procId
if (-not $proc.WaitForExit($TimeoutSec * 1000)) { $proc.Kill(); Write-Warning "Таймаут, PoB остановлен" }
[void][AuditNative]::CloseDesktop($desk)
"Готово: $Out"
if (Test-Path "$Out\audit.log") { Get-Content "$Out\audit.log" -Encoding UTF8 | Select-Object -Last 25 }
