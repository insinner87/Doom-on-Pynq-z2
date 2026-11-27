@echo off
rem Re-attach the laptop viewer while Doom is already running (no reload).
set "XSDB=D:\Vivado\Vivado\2023.1\bin\xsdb.bat"
cd /d "%~dp0"
start "" "build\viewer.html"
call "%XSDB%" scripts\view_doom_jtag.tcl
pause
