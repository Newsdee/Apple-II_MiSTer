#!/bin/sh
# tb_hps_probe build+run wrapper (MSYS2 UCRT64 toolchain per AGENTS.md facts)
# Invoke from an MSYS shell:  sh tools/run_hps_probe.sh
set -e
cd "$(dirname "$0")/.."          # repo root = CWD for any CWD-relative paths

export VERILATOR_ROOT=C:/msys64/ucrt64/share/verilator
export TMP=C:/msys64/tmp TEMP=C:/msys64/tmp TMPDIR=C:/msys64/tmp
mkdir -p /c/msys64/tmp
# make shim: verilator --binary link step calls bare `make`
mkdir -p /c/msys64/tmp/makeshim
[ -f /c/msys64/tmp/makeshim/make.exe ] || cp /c/msys64/ucrt64/bin/mingw32-make.exe /c/msys64/tmp/makeshim/make.exe
export PATH="/c/msys64/tmp/makeshim:/c/msys64/ucrt64/bin:/c/msys64/usr/bin:$PATH"

rm -rf tools/obj_hps_probe
verilator_bin.exe --binary --timing --top-module tb_hps_probe \
  -Wno-fatal --Mdir tools/obj_hps_probe -o tb_hps_probe.exe \
  tools/tb_hps_probe.sv rtl/video/vga_controller.v sys/hps_io.sv

tools/obj_hps_probe/tb_hps_probe.exe
