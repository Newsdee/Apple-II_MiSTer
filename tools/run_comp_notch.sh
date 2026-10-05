#!/bin/sh
export TMP=/c/msys64/tmp TEMP=/c/msys64/tmp TMPDIR=/c/msys64/tmp
export VERILATOR_ROOT=C:/msys64/ucrt64/share/verilator
export PATH=/c/msys64/tmp/makeshim:/c/msys64/ucrt64/bin:/c/msys64/usr/bin:$PATH
cd /e/MiSTer/Apple-II_FPGAdev/Apple-II_MiSTer || exit 2
rm -rf obj_dir_notch && mkdir -p obj_dir_notch \
  && /c/msys64/ucrt64/bin/verilator_bin.exe --binary --timing -sv -Wno-fatal \
       --top tb_comp_notch -Mdir obj_dir_notch \
       tools/tb_comp_notch.sv rtl/video/video_pipeline.sv \
       rtl/video/vga_controller.v rtl/video/apple_composite.sv \
       rtl/video/composite_decoder.sv \
  && ./obj_dir_notch/Vtb_comp_notch
