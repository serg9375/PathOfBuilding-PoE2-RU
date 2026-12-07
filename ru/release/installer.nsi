; Установщик русского форка PoB2. Повторяет апстримовский: без прав администратора (asInvoker),
; first.run + installed.cfg рядом с файлами, ярлык в меню "Пуск" и (по желанию) на рабочем столе,
; деинсталлятор и запись в HKCU. Отличия от апстрима - свои папка, ключ реестра и имя ярлыков,
; чтобы не пересекаться с английской установкой; протокол pob2:// не регистрируем (он принадлежит английской).
; Параметры: /DVERSION=... /DSTAGE=<папка с файлами> /DOUTFILE=<итоговый exe>
Unicode true
SetCompressor /SOLID lzma
ManifestDPIAware true
RequestExecutionLevel user

!define NAME "Path of Building PoE2 RU"
!define EXE "Path of Building-PoE2.exe"
!define UNKEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\${NAME}"

Name "${NAME}"
OutFile "${OUTFILE}"
InstallDir "$LOCALAPPDATA\Programs\${NAME}"
InstallDirRegKey HKCU "${UNKEY}" "InstallLocation"

!include MUI2.nsh
!define MUI_FINISHPAGE_RUN "$INSTDIR\${EXE}"
!define MUI_FINISHPAGE_SHOWREADME ""
!define MUI_FINISHPAGE_SHOWREADME_TEXT "$(DESKTOP_SHORTCUT)"
!define MUI_FINISHPAGE_SHOWREADME_FUNCTION DesktopShortcut
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "Russian"
!insertmacro MUI_LANGUAGE "English"
LangString DESKTOP_SHORTCUT ${LANG_RUSSIAN} "Создать ярлык на рабочем столе"
LangString DESKTOP_SHORTCUT ${LANG_ENGLISH} "Create a desktop shortcut"

Function DesktopShortcut
	SetOutPath $INSTDIR
	CreateShortcut "$DESKTOP\${NAME}.lnk" "$INSTDIR\${EXE}"
FunctionEnd

Section Install
	SetOutPath $INSTDIR
	File /r "${STAGE}\*.*"
	WriteUninstaller "$INSTDIR\Uninstall.exe"
	CreateShortcut "$SMPROGRAMS\${NAME}.lnk" "$INSTDIR\${EXE}"
	WriteRegStr HKCU "${UNKEY}" "DisplayName" "${NAME}"
	WriteRegStr HKCU "${UNKEY}" "DisplayIcon" '"$INSTDIR\${EXE}"'
	WriteRegStr HKCU "${UNKEY}" "DisplayVersion" "${VERSION}"
	WriteRegStr HKCU "${UNKEY}" "Publisher" "PoB2 RU"
	WriteRegStr HKCU "${UNKEY}" "InstallLocation" "$INSTDIR"
	WriteRegStr HKCU "${UNKEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
	WriteRegStr HKCU "${UNKEY}" "URLInfoAbout" "https://github.com/serg9375/PathOfBuilding-PoE2-RU"
	WriteRegDWORD HKCU "${UNKEY}" "NoModify" 1
	WriteRegDWORD HKCU "${UNKEY}" "NoRepair" 1
SectionEnd

Section Uninstall
	Delete "$SMPROGRAMS\${NAME}.lnk"
	Delete "$DESKTOP\${NAME}.lnk"
	DeleteRegKey HKCU "${UNKEY}"
	RMDir /r "$INSTDIR"
SectionEnd