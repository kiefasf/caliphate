@echo off
call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" >nul
cd /d "%~dp0"
if not exist ..\..\bin mkdir ..\..\bin
cl /nologo /O2 /fp:fast /std:c11 /W3 /LD crowd.c /Fo:%TEMP%\crowd.obj /Fe:..\..\bin\crowd.dll /link /NOLOGO /IMPLIB:%TEMP%\crowd.lib
