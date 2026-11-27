@echo off
setlocal
set "VIVADO=D:\Vivado\Vivado\2023.1\bin\vivado.bat"
rem ====== EDIT THIS: path to your Vivado batch launcher ======
rem ==========================================================
set "BIT=pynq\rv32_doom.bit"
cd /d "%~dp0"

if not exist "%BIT%" (
    echo [1/2] No bitstream at %BIT%. Building...
    if not exist rtl\top_blink.v (echo ERROR: rtl\top_blink.v is missing. & pause & exit /b 1)
    if not exist constraints\pynq_z2_blink.xdc (echo ERROR: constraints\pynq_z2_blink.xdc is missing. & pause & exit /b 1)
    if not exist build mkdir build
    call "%VIVADO%" -mode batch -source scripts\build.tcl -log build\build.log -journal build\build.jou
    if not exist "%BIT%" (
        echo BUILD FAILED. See build\build.log
        pause
        exit /b 1
    )
    echo Bitstream built: %BIT%
) else (
    echo [1/2] Bitstream found at %BIT%. Skipping build.
)

echo [2/2] Pushing bitstream to PYNQ-Z2...
call "%VIVADO%" -mode batch -source scripts\program.tcl -log build\program.log -journal build\program.jou
if errorlevel 1 (
    echo PROGRAMMING FAILED. See build\program.log
    pause
    exit /b 1
)
echo DONE. Board programmed.
pause
