@echo off
setlocal
rem ============================================================
rem  Doom on a custom RV32 core, PYNQ-Z2, USB/JTAG cable only.
rem  Needs Vivado (or Vivado Lab Edition) installed, for xsdb.
rem ============================================================
cd /d "%~dp0"

rem --- find xsdb: set XSDB yourself here if this fails ---
set "XSDB="
for %%D in (C D E F) do (
  for /d %%V in ("%%D:\Xilinx\Vivado\*" "%%D:\Vivado\Vivado\*" "%%D:\Xilinx\Vivado_Lab\*" "%%D:\AMD\Vivado\*") do (
    if exist "%%~V\bin\xsdb.bat" set "XSDB=%%~V\bin\xsdb.bat"
  )
)
if not defined XSDB (
  for /f "delims=" %%X in ('where xsdb.bat 2^>nul') do set "XSDB=%%X"
)
if not defined XSDB (
  echo ERROR: xsdb.bat not found. Open this file in Notepad and set XSDB to
  echo        ^<your Vivado folder^>\bin\xsdb.bat
  pause & exit /b 1
)
echo Using %XSDB%

if not exist build mkdir build
copy /y scripts\viewer.html build\viewer.html >nul
start "" "build\viewer.html"
call "%XSDB%" scripts\load_doom_jtag.tcl
pause
