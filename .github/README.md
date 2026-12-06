# Path of Building PoE2 RU

Неофициальный форк [Path of Building Community для Path of Exile 2](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2) с русским интерфейсом. Проект не связан с разработчиками Path of Building Community и с Grinding Gear Games и не одобрен ими.

> Расчётный код оригинальный: перевод подставляется только при выводе текста, числа в билдах совпадают с оригиналом. Используйте на свой страх и риск: в сборке изменённый движок `SimpleGraphic.dll`, а часть перевода интерфейса машинная.

## Запуск

Нужен Windows. Склонируйте репозиторий и запустите `runtime\Path{space}of{space}Building-PoE2.exe` (можно сделать ярлык на него) либо `Запустить PoB2.cmd`, который заодно подключит ваши билды из `Документы\Path of Building (PoE2)\Builds` через junction `src\Builds`.

Программа стартует из исходников, то есть в режиме разработчика: проверка обновлений Path of Building отключена (иначе апстрим затёр бы русский движок и шрифты), в первые секунды в левом нижнем углу висит предупреждение, которое закрывается кнопкой «Отпустить». Настройки лежат в `src\Settings.xml`, а не в «Документах».

## Что внутри

| Где | Что |
|---|---|
| `src/Launch.lua` | единственная правка апстрим-файла: подключение `Russian/Init` после `Modules/Main` (`ru/patches/Launch.lua.patch`) |
| `src/Russian/` | слой перевода: перехват вывода текста и переноса строк |
| `src/Russian/Data/` | **генерируется**, руками не править: `Names` (названия из клиента), `StatDescriptions` (тексты модов), обратные словари, `UI.lua` (интерфейс PoB) |
| `ru/ui_tr/*.tsv`, `ru/ui_extra_poe1.tsv`, `ru/ui_overrides.tsv` | перевод строк интерфейса; `ui_overrides.tsv` перекрывает остальное (сюда добавляют сокращённые подписи для тесных мест) |
| `ru/tools/` | выгрузка данных из клиента (`export_data.py`, `extract_poe2.mjs`), сборка `UI.lua` (`build_ui.py`), поиск непереведённых строк (`extract_ui_strings.py`), проверка покрытия (`coverage.ps1`), скриншоты на скрытом рабочем столе (`shots.ps1`) |
| `ru/simplegraphic/cyrillic.patch` | правка движка SimpleGraphic v2.5.6 для кириллицы; исходник DLL собирается из неё |
| `ru/fonts/` | `gen_fonts.py` и лицензии доноров шрифтов |
| `runtime/SimpleGraphic.dll`, `runtime/SimpleGraphic/Fonts/` | движок с кириллицей и растровые шрифты; остальные DLL в `runtime` остались оригинальными |

Перевод ищется по порядку: `UI.lua` (интерфейс), `Names.lua` (названия), `StatDescriptions.lua` (моды). Что не нашлось, копится в `src/Russian/Missing.txt`.

## Как обновляться

```powershell
powershell -File ru\sync.ps1            # влить upstream/dev, обновить данные из клиента, прогнать тесты, запушить
powershell -File ru\sync.ps1 -NoPush    # то же без пуша
powershell -File ru\sync.ps1 -Force     # принудительно перевыгрузить тексты из клиента
```

Если апстрим изменил движок, шрифты или DLL в `runtime`, либо слияние конфликтует, скрипт ничего не вливает и завершается с кодом 2. Коммит и пуш происходят только если тесты апстрима (`busted`) зелёные. Путь к клиенту PoE2 и (необязательно) к `run-busted.ps1` задаются в `ru/local.json`: `{"client": "...", "busted": "..."}`.

## Лицензии и благодарности

- Path of Building Community: [MIT](../LICENSE.md), Copyright (c) 2016 David Gowor и участники. Этот форк распространяется на тех же условиях.
- SimpleGraphic ([PathOfBuilding-SimpleGraphic](https://github.com/PathOfBuildingCommunity/PathOfBuilding-SimpleGraphic)): MIT, Copyright (c) 2016 David Gowor. Правка для кириллицы (`ru/simplegraphic/cyrillic.patch`) основана на `SimpleGraphic/ru-unicode.patch` из [legendaryguides/pob-ru](https://github.com/legendaryguides/pob-ru) (MIT; в его `LICENSE.md` указано: «Copyright (c) 2016 David Gowor»).
- [serg9375/PathOfBuilding-RU](https://github.com/serg9375/PathOfBuilding-RU) (русская версия для PoE 1): образец структуры слоя перевода, часть строк интерфейса (`ru/ui_tr/seed_poe1.tsv`) и скриптов.
- [pathofexile-dat](https://github.com/SnosMe/poe-dat-viewer) (MIT): чтение клиента игры.
- Шрифты кириллицы растеризованы из Liberation Sans (SIL OFL), DejaVu Sans Mono и PT Sans / PT Serif (SIL OFL); кириллическая капитель для «Fontin SmallCaps» взята из Alegreya SC 2.003 (SIL OFL 1.1, Copyright 2011 The Alegreya Project Authors, [github.com/huertatipografica/Alegreya](https://github.com/huertatipografica/Alegreya); файлы `AlegreyaSC-Regular.ttf`/`AlegreyaSC-Italic.ttf` из [google/fonts](https://github.com/google/fonts/tree/main/ofl/alegreyasc)); лицензии в `ru/fonts/licenses/`.
- Игровые данные и тексты © Grinding Gear Games. Path of Exile — товарный знак Grinding Gear Games.

Оригинальный README: [README.md](../README.md).
