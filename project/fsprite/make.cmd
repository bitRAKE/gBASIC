@echo off
rem make.cmd -- everything this project can become
rem	fsprite-vulkan.exe fsprite-opengl.exe fsprite-dx12.exe fsprite.wasm fsprite.html	to play
rem	poses-*.exe poses.html	every movement side by side
rem	states-x64.exe states-x86.exe states.wasm states.c	the world without pictures
rem	*.ir	what the program is before it becomes one of these
rem FASM2 = directory of fasm2, not needed when fasm2 is on the PATH
setlocal
for %%i in (fasm2.cmd) do set TOOL=%%~$PATH:i
if not "%FASM2%"=="" set TOOL=%FASM2%\fasm2.cmd
if not exist "%TOOL%" echo fasm2 not found: set FASM2 or add it to the PATH & exit /b 1
cd /d "%~dp0"
set B=%~dp0..\..\basic
for %%p in (fsprite poses) do (
	for %%b in (vulkan opengl dx12) do call :one %%p.gbas %%p-%%b.exe x64 gfx\%%b || exit /b 1
	call :one %%p.gbas %%p.wasm wasm gfx\webgl || exit /b 1
	call :one %%p.gbas %%p.ir ir gfx\table || exit /b 1
	powershell -NoProfile -ExecutionPolicy Bypass -File tools\page.ps1 %%p "%B%" || exit /b 1
)
call :one states.gbas states-x64.exe x64 || exit /b 1
call :one states.gbas states-x86.exe x86 || exit /b 1
call :one states.gbas states.wasm wasm || exit /b 1
call :one states.gbas states.c c || exit /b 1
call :one states.gbas states.ir ir || exit /b 1
exit /b 0

:one
set G=
if not "%~4"=="" set G=-i "include '%B%\%~4.g'"
echo %2
call "%TOOL%" -i "include '%B%\%~3.g'" %G% -i "include '%B%\basic.g'" %1 %2 >"%TEMP%\fsprite.log" 2>&1
if errorlevel 1 type "%TEMP%\fsprite.log" & exit /b 1
exit /b 0
