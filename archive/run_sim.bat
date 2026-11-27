@echo off
cd /d "%~dp0"
echo Compiling...
iverilog -g2012 -o sim.out ..\rtl\rv32i_core.v tb_rv32i.v
if errorlevel 1 goto :fail
echo Running simulation...
vvp sim.out
echo.
echo Done. Copy everything above and paste it into the chat.
pause
goto :eof
:fail
echo Compile failed. Copy the errors above and paste them into the chat.
pause
