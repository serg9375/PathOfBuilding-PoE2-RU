# Переписывает manifest.xml для форка: апстримовские URL -> форк, sha1 пересчитываются update_manifest.py.
# Вызывается из ru/sync.ps1 и ru/release/make_release.ps1 (из корня репозитория).
python update_manifest.py --in-place -q
if ($LASTEXITCODE -ne 0) { throw 'update_manifest.py завершился с ошибкой' }
$text = [IO.File]::ReadAllText('manifest.xml')
$text = $text.Replace('PathOfBuildingCommunity/PathOfBuilding-PoE2/', 'serg9375/PathOfBuilding-PoE2-RU/')
[IO.File]::WriteAllText('manifest.xml', $text, (New-Object Text.UTF8Encoding $false))
