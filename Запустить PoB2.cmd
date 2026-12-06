@echo off
rem Run Russian Path of Building PoE2 from source. Builds are shared through a junction src\Builds.
if not exist "%~dp0src\Builds" if exist "%USERPROFILE%\Documents\Path of Building (PoE2)\Builds" mklink /J "%~dp0src\Builds" "%USERPROFILE%\Documents\Path of Building (PoE2)\Builds" >nul
start "" /D "%~dp0runtime" "%~dp0runtime\Path{space}of{space}Building-PoE2.exe"
