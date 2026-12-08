@echo off
rem Runs every testbench with Icarus Verilog (iverilog + vvp). Usage: sim\run_all.bat (from anywhere)
rem Waveforms (*.vcd) are written to sim\build and can be opened with GTKWave.
cd /d "%~dp0\.."
if not exist sim\build mkdir sim\build

call :run tb_i2c            rtl\i2c_master.v rtl\i2c_slave.v tb\tb_i2c.v
goto :eof

:run
set TOP=%1
shift
iverilog -g2005 -s %TOP% -o sim\build\%TOP%.vvp %1 %2 %3 %4 %5 %6 %7 %8
if errorlevel 1 (echo %TOP%: COMPILE ERROR & goto :eof)
pushd sim\build
vvp %TOP%.vvp | findstr /C:"PASS" /C:"FAIL"
popd
goto :eof
