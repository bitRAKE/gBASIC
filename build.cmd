@echo off
rem build.cmd program.gbas [target ...]
rem	targets: x64 (default), x86, c, wasm, ir -- the first one is the output file,
rem	further ones are written next to it (program.ir, program.c, ...)
rem	graphics: name the back-end after its target: x64 vulkan^|opengl^|dx12, wasm webgl
rem	FASM2 = directory of fasm2, not needed when fasm2 is on the PATH
setlocal
rem the full name: started by a quoted bare name, fasm2.cmd does not find itself
for %%i in (fasm2.cmd) do set TOOL=%%~$PATH:i
if not "%FASM2%"=="" set TOOL=%FASM2%\fasm2.cmd
if not exist "%TOOL%" echo fasm2 not found: set FASM2 or add it to the PATH & exit /b 1
if "%~1"=="" echo usage: build program.gbas [x64^|x86^|c^|wasm^|ir ...] & exit /b 1
if not exist "%~1" echo %~1 not found & exit /b 1
set SRC=%~1
set OUT=%~dpn1
set T=%~2
if "%T%"=="" set T=x64
set EXT=%T%
if "%T%"=="x64" set EXT=exe
if "%T%"=="x86" set EXT=exe
set OPT=
:more
rem a target is a file of "basic", what belongs to an add-on one of a folder in there
set INC=%~dp0basic\%T%.g
if not exist "%INC%" for /d %%d in ("%~dp0basic\*") do if exist "%%d\%T%.g" set INC=%%d\%T%.g
if not exist "%INC%" echo no target "%T%" & exit /b 1
rem full paths: the current directory is searched before INCLUDE
set OPT=%OPT% -i "include '%INC%'"
shift /2
set T=%~2
if not "%T%"=="" goto more
call "%TOOL%" %OPT% -i "include '%~dp0basic\basic.g'" "%SRC%" "%OUT%.%EXT%"
