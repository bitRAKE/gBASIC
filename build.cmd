@echo off
rem build.cmd program.gbas [target ...]
rem	targets: x64 (default), x86, c, wasm, ir -- the first one names the output file,
rem	further ones are written next to it (program.ir, program.c, ...)
rem	FASMG = directory of the fasmg "core" package
setlocal
if "%FASMG%"=="" set FASMG=C:\git\~tgrysztar\fasmg\core
set INCLUDE=%~dp0;%FASMG%\examples\x86\include;%INCLUDE%
set SRC=%~1
set OUT=%~dpn1
if "%SRC%"=="" echo usage: build program.gbas [x64^|x86^|c^|wasm^|ir ...] & exit /b 1
if not exist "%SRC%" echo %SRC% not found & exit /b 1
set T=%~2
if "%T%"=="" set T=x64
set EXT=%T%
if "%T%"=="x64" set EXT=exe
if "%T%"=="x86" set EXT=exe
set OPT=
:more
set OPT=%OPT% -i "include 'basic-%T%.g'"
shift /2
set T=%~2
if not "%T%"=="" goto more
"%FASMG%\fasmg.exe" -e 5 %OPT% -i "include 'basic.g'" "%SRC%" "%OUT%.%EXT%"
