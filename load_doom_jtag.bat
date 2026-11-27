@echo off
setlocal
rem ====== EDIT THIS if your xsdb is elsewhere ======
set "XSDB=D:\Vivado\Vivado\2023.1\bin\xsdb.bat"
rem ==================================================
cd /d "%~dp0"
if not exist build mkdir build
start "" "build\viewer.html"
call "%XSDB%" scripts\load_doom_jtag.tcl
pause
