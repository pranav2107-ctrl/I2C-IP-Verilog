#!/usr/bin/env bash
# Runs every testbench with Icarus Verilog (iverilog + vvp).   Usage:  ./sim/run_all.sh
# Waveforms (*.vcd) are written to sim/build and can be opened with GTKWave.
set -u
cd "$(dirname "$0")/.."
mkdir -p sim/build
fail=0

run() {                       # run <top module> <source files...>
    top=$1; shift
    if ! iverilog -g2005 -s "$top" -o "sim/build/$top.vvp" "$@"; then
        echo "$top: COMPILE ERROR"; fail=1; return
    fi
    out=$(cd sim/build && vvp "$top.vvp")
    echo "$out" | grep -E "PASS|FAIL" || { echo "$top: no result line"; fail=1; }
    echo "$out" | grep -q "FAIL" && fail=1
}

run tb_i2c            rtl/i2c_master.v rtl/i2c_slave.v tb/tb_i2c.v

if [ $fail -eq 0 ]; then echo "ALL TESTBENCHES PASSED"; else echo "SOME TESTBENCHES FAILED"; fi
exit $fail
