# Сборка релизных файлов русского форка PoB2 (повторяет апстримовский make_release.py):
#   ru/release/dist/PathOfBuilding-PoE2-RU-Portable.zip - плоская папка (runtime + src + manifest.xml), без first.run и installed.cfg
#   ru/release/dist/PathOfBuilding-PoE2-RU-Setup.exe    - то же + first.run + installed.cfg, NSIS (ru/release/installer.nsi)
# Состав файлов берётся из manifest.xml (его пересобирает ru/manifest.ps1), так что установка всегда
# совпадает с тем, что обновлятор ждёт в ветке релиза. В манифест релиза дописываются platform и branch
# (в репозитории их нет - так включается режим разработчика). Запуск из любого места, дерево должно быть закоммичено.
# Использование: powershell -File ru\release\make_release.ps1 [-Branch master] [-Makensis путь]
param(
	[string]$Branch = 'master',
	[string]$Makensis = 'C:\Program Files (x86)\NSIS\makensis.exe'
)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))

& ru\manifest.ps1
if (git status --porcelain --untracked-files=no -- manifest.xml manifest.cfg src runtime) { throw 'Есть незакоммиченные изменения в manifest.xml, src или runtime (в т.ч. после пересчёта манифеста): закоммитьте, потом собирайте релиз.' }

$manifest = Get-Content manifest.xml -Raw
$version = ([xml]$manifest).PoBVersion.Version.number
$dist = Join-Path $PSScriptRoot 'dist'
$stage = Join-Path $dist 'stage'
if (Test-Path $dist) { Remove-Item $dist -Recurse -Force }
New-Item -ItemType Directory $stage | Out-Null

# файлы из манифеста + то, что в манифест не попадает (msvcr100.dll, Update.exe)
foreach ($f in ([xml]$manifest).PoBVersion.File) {
	$from = switch ($f.part) { 'runtime' { "runtime\$($f.name)" } 'default' { $f.name } default { "src\$($f.name)" } }
	$to = Join-Path $stage $f.name.Replace('{space}', ' ')
	New-Item -ItemType Directory (Split-Path $to) -Force | Out-Null
	Copy-Item -LiteralPath $from -Destination $to
}
Copy-Item runtime\msvcr100.dll, runtime\Update.exe $stage
$release = $manifest.Replace("<Version number=`"$version`" />", "<Version number=`"$version`" platform=`"win32`" branch=`"$Branch`" />")
if ($release -eq $manifest) { throw 'Не нашёл <Version> в manifest.xml' }
[IO.File]::WriteAllText((Join-Path $stage 'manifest.xml'), $release, (New-Object Text.UTF8Encoding $false))

Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($stage, (Join-Path $dist 'PathOfBuilding-PoE2-RU-Portable.zip'), 'Optimal', $false)

New-Item -ItemType File (Join-Path $stage 'first.run'), (Join-Path $stage 'installed.cfg') | Out-Null
& $Makensis /V2 "/DVERSION=$version" "/DSTAGE=$stage" "/DOUTFILE=$(Join-Path $dist 'PathOfBuilding-PoE2-RU-Setup.exe')" (Join-Path $PSScriptRoot 'installer.nsi')
if ($LASTEXITCODE -ne 0) { throw 'makensis завершился с ошибкой' }
Remove-Item $stage -Recurse -Force
Get-ChildItem $dist | Select-Object Name, Length