@echo off
setlocal
rem Re-open the laptop view while Doom is already running (no reload).
cd /d "%~dp0"
set "XSDB="
for %%D in (C D E F) do (
  for /d %%V in ("%%D:\Xilinx\Vivado\*" "%%D:\Vivado\Vivado\*" "%%D:\Xilinx\Vivado_Lab\*" "%%D:\AMD\Vivado\*") do (
    if exist "%%~V\bin\xsdb.bat" set "XSDB=%%~V\bin\xsdb.bat"
  )
)
if not defined XSDB for /f "delims=" %%X in ('where xsdb.bat 2^>nul') do set "XSDB=%%X"
if not defined XSDB (echo ERROR: xsdb.bat not found. Edit this file. & pause & exit /b 1)
if not exist build mkdir build
copy /y scripts\viewer.html build\viewer.html >nul
start "" "build\viewer.html"
call "%XSDB%" scripts\view_doom_jtag.tcl
pause
