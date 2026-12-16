# Синхронизация русского форка PoB2 с апстримом (PathOfBuildingCommunity/PathOfBuilding-PoE2, ветка dev).
#
# 1. Тянет upstream/dev и вливает в текущую ветку ru. Если апстрим тронул движок, шрифты или
#    заменённые нами DLL (runtime/SimpleGraphic*, runtime/*.dll), либо слияние конфликтует
#    (в т.ч. в src/Launch.lua), ничего не вливает и сообщает, что делать руками (код выхода 2).
# 2. Если обновился клиент игры (или есть -Force, или влит новый апстрим), заново выгружает русские
#    тексты (ru/tools/export_data.py) и пересобирает словарь интерфейса (ru/tools/build_ui.py).
# 3. Печатает, сколько строк интерфейса осталось без перевода.
# 4. Запускает тесты апстрима (busted). Коммит и пуш в origin/ru - только если всё зелёное.
#
# Код выхода: 0 - всё в порядке (в т.ч. "нового нет"), 2 - нужна ручная работа, 1 - ошибка/тесты красные.
#
# Настройки - ru/local.json: {"client": "путь к Path of Exile 2", "busted": "путь к run-busted.ps1 (необязательно)"}.
# Без "busted" используется команда busted из PATH (luajit + busted + модули PoB, см. CONTRIBUTING.md).
# Запуск: powershell -File ru\sync.ps1 [-Force] [-NoPush] [-SkipTests]
param(
	[switch]$Force,
	[switch]$NoPush,
	[switch]$SkipTests
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$env:PYTHONIOENCODING = 'utf-8'

function Step($text) { Write-Host "`n== $text" -ForegroundColor Cyan }
function Invoke-Git { & git @args; if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') завершился с кодом $LASTEXITCODE" } }

$upstream = 'https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2.git'
$client = 'C:\SteamLibrary\steamapps\common\Path of Exile 2'
$bustedScript = $null
$configPath = Join-Path $PSScriptRoot 'local.json'
if (Test-Path $configPath) {
	$config = Get-Content $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
	if ($config.client) { $client = $config.client }
	if ($config.busted) { $bustedScript = $config.busted }
}

# ---------------------------------------------------------------- апстрим

Step 'Апстрим'
if (git status --porcelain --untracked-files=no) {
	Write-Host 'В рабочей копии есть незакоммиченные изменения. Закоммитьте или уберите их.' -ForegroundColor Red
	exit 1
}
if (-not (git remote | Where-Object { $_ -eq 'upstream' })) { Invoke-Git remote add upstream $upstream }
Invoke-Git fetch --no-tags upstream dev

$merged = $false
& git merge-base --is-ancestor upstream/dev HEAD
if ($LASTEXITCODE -eq 0) {
	Write-Host 'Апстрим без новостей.'
} else {
	$base = git merge-base HEAD upstream/dev
	$engine = @(git diff --name-only $base upstream/dev -- runtime/SimpleGraphic.dll runtime/SimpleGraphic runtime/*.dll runtime/Update.exe 'runtime/Path{space}of{space}Building-PoE2.exe')
	if ($engine.Count -gt 0) {
		Write-Host 'Апстрим изменил движок, его DLL или шрифты, автослияние остановлено:' -ForegroundColor Yellow
		$engine | Select-Object -First 20 | ForEach-Object { Write-Host "  $_" }
		Write-Host 'Нужно пересобрать SimpleGraphic с ru/simplegraphic/cyrillic.patch (и при несовместимости обновить DLL-зависимости), перегенерировать шрифты (ru/fonts/gen_fonts.py).'
		exit 2
	}
	$short = git rev-parse --short upstream/dev
	& git merge --no-edit -m "Слияние upstream/dev $short" upstream/dev
	$mergeExit = $LASTEXITCODE
	$unmerged = @(git diff --name-only --diff-filter=U)
	if ($mergeExit -ne 0 -and $unmerged.Count -gt 0 -and @($unmerged | Where-Object { $_ -ne 'manifest.xml' -and $_ -ne 'manifest.cfg' }).Count -eq 0) {
		# manifest.xml правим сами (URL форка, sha1) - берём апстримовский, ниже он пересоберётся (ru/manifest.ps1)
		# manifest.cfg у форка свой (исключает runtime/SimpleGraphic/Screenshots и SimpleGraphic.log) - оставляем наш
		if ($unmerged -contains 'manifest.xml') { Invoke-Git checkout --theirs manifest.xml; Invoke-Git add manifest.xml }
		if ($unmerged -contains 'manifest.cfg') { Invoke-Git checkout --ours manifest.cfg; Invoke-Git add manifest.cfg }
		Invoke-Git commit --no-edit
		$mergeExit = 0
	}
	if ($mergeExit -ne 0) {
		$conflicts = git diff --name-only --diff-filter=U
		& git merge --abort
		Write-Host 'Конфликт при слиянии, слияние отменено. Файлы:' -ForegroundColor Yellow
		$conflicts | Select-Object -First 20 | ForEach-Object { Write-Host "  $_" }
		if ($conflicts -contains 'src/Launch.lua') { Write-Host 'src/Launch.lua: заново примените ru/patches/Launch.lua.patch после слияния.' }
		exit 2
	}
	if (-not (Select-String -Path src\Launch.lua -Pattern 'Russian/Init' -Quiet)) {
		Write-Host 'После слияния в src/Launch.lua пропал вызов Russian/Init. Примените ru/patches/Launch.lua.patch.' -ForegroundColor Yellow
		exit 2
	}
	$merged = $true
	Write-Host "Влит upstream/dev $short."
}

# ---------------------------------------------------------------- клиент игры

Step 'Клиент игры'
$index = Join-Path $client 'Bundles2\_.index.bin'
if (-not (Test-Path $index)) {
	Write-Host "Клиент не найден: $client. Укажите путь в ru\local.json: {`"client`": `"...`"}" -ForegroundColor Red
	exit 1
}
$info = Get-Item $index
$signature = "$($info.Length)-$($info.LastWriteTimeUtc.Ticks)"
$statePath = Join-Path $PSScriptRoot '.client_state'
$previous = if (Test-Path $statePath) { (Get-Content $statePath -Raw).Trim() } else { '' }

if ($Force -or $signature -ne $previous) {
	if (-not (Test-Path (Join-Path $PSScriptRoot 'tools\node_modules'))) {
		Push-Location (Join-Path $PSScriptRoot 'tools'); npm install; Pop-Location
	}
	Write-Host 'Выгружаю русские тексты из клиента...'
	python ru\tools\export_data.py $client
	if ($LASTEXITCODE -ne 0) { throw 'Выгрузка данных из клиента завершилась с ошибкой' }
	Set-Content -Path $statePath -Value $signature -Encoding ASCII
} else {
	Write-Host 'Клиент не менялся с прошлой выгрузки.'
}
if (-not $merged -and -not ($Force -or $signature -ne $previous)) {
	Write-Host "`nНечего делать: апстрим и клиент без изменений." -ForegroundColor Green
	exit 0
}
python ru\tools\build_ui.py
if ($LASTEXITCODE -ne 0) { throw 'Сборка словаря интерфейса завершилась с ошибкой' }
& $PSScriptRoot\manifest.ps1

# ---------------------------------------------------------------- итоги

Step 'Строки интерфейса без перевода'
$todo = @(python -I ru\tools\extract_ui_strings.py | Where-Object { $_ })
Write-Host "Без перевода: $($todo.Count)"
if ($todo.Count -gt 0) {
	$todo | Set-Content -Path (Join-Path $PSScriptRoot 'ui_todo.txt') -Encoding UTF8
	Write-Host 'Список: ru\ui_todo.txt'
}

Step 'Тесты апстрима (busted)'
if ($SkipTests) {
	Write-Host 'Пропущены (-SkipTests), коммит и пуш отменены.' -ForegroundColor Yellow
	exit 0
}
if ($bustedScript) {
	& powershell -NoProfile -ExecutionPolicy Bypass -File $bustedScript $root
} else {
	& busted --lua=luajit
}
if ($LASTEXITCODE -ne 0) {
	Write-Host 'Тесты красные, коммит и пуш отменены.' -ForegroundColor Red
	exit 1
}

Step 'Коммит и пуш'
Invoke-Git add -- src/Russian/Data ru/ui_tr ru/ui_overrides.tsv manifest.xml
if (git diff --cached --name-only) {
	Invoke-Git commit -m "Русские данные из клиента игры, $(Get-Date -Format 'yyyy-MM-dd')" -m 'Co-authored-by: OpenBot <335604065+openbotgit[bot]@users.noreply.github.com>'
} elseif (-not $merged) {
	Write-Host 'Нечего коммитить.'
}
if ($NoPush) {
	Write-Host 'Пуш пропущен (-NoPush).'
} elseif ((git rev-list --count origin/ru..HEAD) -gt 0) {
	Invoke-Git push origin HEAD:ru
} else {
	Write-Host 'Нечего пушить.'
}

Step 'Готово'
