# Аудит перевода: пассивное дерево (все узлы), умения/камни поддержки, уникальные предметы и базы.
#   powershell -File ru\tools\audit.ps1 [-Out ru\audit] [-Version 0_5]
# Нужны: luajit с модулями PoB (POB_LUAJIT / POB_LUA_ROCKS, как для coverage.ps1), python, клиентские данные в ru\cache.
# Результат в -Out: tree_nodes.tsv, tree_failures.tsv (дерево), tree_search.tsv (поиск по-русски),
#   items_nodes.tsv, items_failures.tsv (умения, уникальные, базы). Размеры подсказок узлов настоящим движком
#   и снимки: ru\tools\shots.ps1 с POB_RU_AUDIT_NODES (см. src\Russian\Shots.lua).
param([string]$Out = "ru\audit", [string]$Version = "0_5")
$root = (Resolve-Path "$PSScriptRoot\..\..").Path
if ($env:POB_LUAJIT) { $env:PATH = "$env:POB_LUAJIT;$env:PATH" }
if ($env:POB_LUA_ROCKS) {
	$env:LUA_PATH = "$env:POB_LUA_ROCKS\share\lua\5.1\?.lua;$env:POB_LUA_ROCKS\share\lua\5.1\?\init.lua;;"
	$env:LUA_CPATH = "$env:POB_LUA_ROCKS\lib\lua\5.1\?.dll;;"
}
$env:PYTHONIOENCODING = "utf-8"
$outDir = Join-Path $root $Out
New-Item -ItemType Directory -Force $outDir | Out-Null
$tmp = Join-Path ([IO.Path]::GetTempPath()) "pob_ru_audit"
New-Item -ItemType Directory -Force $tmp | Out-Null

Set-Location "$root\src"
$null | luajit "..\ru\tools\audit_tree_dump.lua" "$tmp\tree_en.tsv"
$null | luajit "..\ru\tools\audit_tree_dump.lua" "$tmp\tree_ru.tsv" ru
python -I "$root\ru\tools\audit_oracle.py"
python -I "$root\ru\tools\audit_tree.py" "$tmp\tree_en.tsv" "$tmp\tree_ru.tsv" $outDir $Version
python -I "$root\ru\tools\audit_tree_queries.py" $root "$tmp\queries.tsv"
$null | luajit "..\ru\tools\audit_tree_search.lua" "$tmp\queries.tsv" "$outDir\tree_search.tsv" $Version
$null | luajit "..\ru\tools\audit_items_dump.lua" "$tmp\items_en.tsv"
$null | luajit "..\ru\tools\audit_items_dump.lua" "$tmp\items_ru.tsv" ru
python -I "$root\ru\tools\audit_items.py" "$tmp\items_en.tsv" "$tmp\items_ru.tsv" $outDir
Set-Location $root
