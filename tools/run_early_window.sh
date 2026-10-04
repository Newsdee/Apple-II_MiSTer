#!/bin/sh
# ntsc25 window check: DE geometry per EARLY class (vga_controller level)
export TMP=/c/msys64/tmp TEMP=/c/msys64/tmp TMPDIR=/c/msys64/tmp
export VERILATOR_ROOT=C:/msys64/ucrt64/share/verilator
export PATH=/c/msys64/tmp/makeshim:/c/msys64/ucrt64/bin:/c/msys64/usr/bin:$PATH
cd /e/MiSTer/Apple-II_FPGAdev/Apple-II_MiSTer || exit 2
rm -rf obj_dir_early && mkdir -p obj_dir_early \
  && /c/msys64/ucrt64/bin/verilator_bin.exe --binary --timing -sv -Wno-fatal \
       --top tb_early_window -Mdir obj_dir_early \
       tools/tb_early_window.sv rtl/video/vga_controller.v \
  && ./obj_dir_early/Vtb_early_window
