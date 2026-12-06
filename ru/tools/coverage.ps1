# Запуск headless-проверок покрытия перевода (нужен luajit с модулями PoB: lua-utf8, xml и т.д.).
#   powershell -File ru\tools\coverage.ps1                       # быстрая проверка: все строки интерфейса из extract_ui_strings.py --all
#   powershell -File ru\tools\coverage.ps1 -Mode full [билд.xml]  # полная: гемы, древо, уники, моды, конфиг (coverage.lua)
# Каталог luajit: переменная POB_LUAJIT (папка с luajit.exe); модули Lua: POB_LUA_ROCKS (папка rocks).
param([string]$Mode = "strings", [string]$Build = "-")
$root = Resolve-Path "$PSScriptRoot\..\.."
if ($env:POB_LUAJIT) { $env:PATH = "$env:POB_LUAJIT;$env:PATH" }
if ($env:POB_LUA_ROCKS) {
	$env:LUA_PATH = "$env:POB_LUA_ROCKS\share\lua\5.1\?.lua;$env:POB_LUA_ROCKS\share\lua\5.1\?\init.lua;;"
	$env:LUA_CPATH = "$env:POB_LUA_ROCKS\lib\lua\5.1\?.dll;;"
}
Set-Location "$root\src"
if ($Mode -eq "full") {
	if ($Build -ne "-") { $Build = Resolve-Path $Build }
	$null | luajit "..\ru\tools\coverage.lua" $Build "..\ru\tools\coverage_out.tsv"
} else {
	# cmd: перенаправление в PowerShell 5.1 пишет UTF-16, а Lua ждёт UTF-8
	cmd /c "python -I `"$root\ru\tools\extract_ui_strings.py`" --all > `"$root\ru\tools\strings_all.txt`""
	$null | luajit "..\ru\tools\coverage_strings.lua" "..\ru\tools\strings_all.txt" "..\ru\tools\coverage_strings_out.tsv"
}
