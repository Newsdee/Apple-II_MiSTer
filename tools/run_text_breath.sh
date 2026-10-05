#!/bin/sh
export TMP=/c/msys64/tmp TEMP=/c/msys64/tmp TMPDIR=/c/msys64/tmp
export VERILATOR_ROOT=C:/msys64/ucrt64/share/verilator
export PATH=/c/msys64/tmp/makeshim:/c/msys64/ucrt64/bin:/c/msys64/usr/bin:$PATH
cd /e/MiSTer/Apple-II_FPGAdev/Apple-II_MiSTer || exit 2
rm -rf obj_dir_breath && mkdir -p obj_dir_breath \
  && /c/msys64/ucrt64/bin/verilator_bin.exe --binary -sv -Wno-fatal \
       --top tb_machine_text_breath -Mdir obj_dir_breath \
       tools/tb_machine_text_breath.sv rtl/timing_generator.v \
       rtl/video_generator.v \
  && ./obj_dir_breath/Vtb_machine_text_breath
