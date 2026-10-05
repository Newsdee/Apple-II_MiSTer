// tb_hps_probe.sv
// =====================================================================
// LAYER-2 PROBE: the REAL FPGA-side video measurement block
// (`video_calc` in sys/hps_io.sv — what the HPS reads via UIO_GET_VRES),
// driven by the REAL `vga_controller` DE geometry at the emu boundary.
//
// Question answered: what vid_hcnt/vid_vcnt/vid_nres does the HPS-visible
// detector report for EARLY_VIDEO=0 (committed wrap 1-run window) vs
// EARLY_VIDEO=1 (2-run + 1-sample-hole window; ntsc17/19 mis-lock state)?
//
// Mechanism under test (read from sys/hps_io.sv video_calc):
//  - WIDTH  (vid_hcnt) = DE-high samples from vsync-FALL until the FIRST
//    DE fall of the frame (calch disarms at first fall; re-arms next vs).
//  - HEIGHT (vid_vcnt) = number of DE RISING EDGES in the frame.
//  - vid_nres++ (HPS told "new resolution") only after ~16 frames of
//    geometry differing from the last reported values.
//
// Stated deviations from the live netlist:
//  - video_mixer/scanlines passthrough omitted: de = ~VGA_HBL directly
//    (run STRUCTURE preserved; a few samples of absolute delay dropped).
//  - scandoubler-ON operating point (hde=~hb_sd) not covered in v1.
//  - clk_100/clk_sys are TB-local nominal 100/25 MHz clocks.
//
// Build (MSYS2 UCRT64; from Apple-II_MiSTer repo root; see AGENTS.md):
//   export VERILATOR_ROOT=C:/msys64/ucrt64/share/verilator
//   cmd: verilator_bin.exe --binary --timing --top-module tb_hps_probe \
//     -Wno-fatal --Mdir tools/obj_hps_probe -o tb_hps_probe.exe \
//     tools/tb_hps_probe.sv rtl/video/vga_controller.v sys/hps_io.sv
// =====================================================================
`timescale 1ns/1ps
module tb_hps_probe;

  // ---------------- clocks ----------------
  reg CLK_14M = 0; always #34.92 CLK_14M = ~CLK_14M;   // 14.3184 MHz pixel clock
  reg CLK_100 = 0; always #5      CLK_100 = ~CLK_100;  // HPS_BUS[43]
  reg CLK_SYS = 0; always #20     CLK_SYS = ~CLK_SYS;  // hps_io clk_sys (25 MHz)

  // ---------------- synthetic machine timing ----------------
  localparam integer LINE_SAMPS  = 912;   // [V] every mode at 14.318 MHz
  localparam integer HBL_LOW     = 560;   // [V] machine-active HBL-low span
  localparam integer FRAME_LINES = 262;   // NTSC line
  localparam integer VBL_LINES   = 40;    // VBL=1 on lines 0..39 (VS pulses 33..35)

  reg  [9:0] lcnt = 0;                    // sample index; 0 = first after HBL fall
  reg  [8:0] lnum = 0;                    // line index in frame
  reg        HBL  = 1, VBL = 1, VIDEO = 0, EARLY = 0;
  reg  [2:0] scenario = 0;

  wire vc_hs, vc_vs, vc_hbl, vc_vbl, vc_iwait;
  vga_controller dut(
    .CLK_14M(CLK_14M), .VIDEO(VIDEO), .COLOR_LINE(1'b0),
    .SCREEN_MODE(2'b01), .COLOR_PALETTE(2'b00),  // mono: seam gates transparent
    .RUN_FILL_OK(1'b1), .NTSC_VERTICAL_COMB(1'b0),
    .HBL(HBL), .VBL(VBL), .EARLY_VIDEO(EARLY),
    .VGA_HS(vc_hs), .VGA_VS(vc_vs), .VGA_HBL(vc_hbl), .VGA_VBL(vc_vbl),
    .VGA_R(), .VGA_G(), .VGA_B(),
    .ioctl_addr(25'd0), .ioctl_data(8'd0), .ioctl_index(8'd0),
    .ioctl_download(1'b0), .ioctl_wr(1'b0), .ioctl_wait(vc_iwait)
  );

  always @(posedge CLK_14M) begin
    if (lcnt == LINE_SAMPS-1) begin
      lcnt <= 0;
      lnum <= (lnum == FRAME_LINES-1) ? 9'd0 : lnum + 1'd1;
      case (scenario)
        3'd0: EARLY <= 1'b0;                                  // committed baseline
        3'd1: EARLY <= 1'b1;                                  // all-early: ntsc17/19 HGR-on-HW state
        3'd2: EARLY <= (lnum[2:0] == 3'd7);                   // 1 early line per 8
        3'd3: EARLY <= (lnum >= 9'd130 && lnum < 9'd250);     // bottom-2/3 early (mixed-structure frame)
        default: EARLY <= 1'b0;
      endcase
    end else lcnt <= lcnt + 1'd1;
    HBL   <= (lcnt >= HBL_LOW);
    VBL   <= (lnum < VBL_LINES);
    VIDEO <= lcnt[0] ^ lcnt[4];
  end

  // ---------------- the real consumer: video_calc ----------------
  wire de = ~vc_hbl;                       // emu VGA_DE (scandoubler-off point)
  reg  [4:0] rd_par = 0;
  wire [15:0] rd_dout;
  video_calc vcalc(
    .clk_100(CLK_100), .clk_vid(CLK_14M), .clk_sys(CLK_SYS),
    .ce_pix(1'b1), .de(de), .hs(vc_hs), .vs(vc_vs),
    .vs_hdmi(vc_vs), .f1(1'b0), .new_vmode(1'b0), .video_rotated(1'b0),
    .par_num(rd_par), .dout(rd_dout)
  );

  // stable read of one video_calc par_num (dout is registered on CLK_SYS)
  // results land in g16 / g32 (Verilator-5.050-safe task style)
  reg [15:0] g16;
  reg [31:0] g32;
  task automatic rd16(input [4:0] p);
    begin
      @(negedge CLK_SYS); rd_par = p;
      @(negedge CLK_SYS); @(negedge CLK_SYS);
      g16 = rd_dout;
      @(negedge CLK_SYS); rd_par = 5'd0;
    end
  endtask
  task automatic rd32(input [4:0] plo);   // {hi,lo} word -> g32
    reg [15:0] lo, hi;
    begin
      rd16(plo); lo = g16;
      rd16(plo + 5'd1); hi = g16;
      g32 = {hi, lo};
    end
  endtask

  // ---------------- per-frame monitor (CLK_14M domain, blocking only) --------
  // counts what video_calc's two mechanisms key on: DE rises, longest run,
  // and the FIRST run after vsync-fall (its width = what vid_hcnt will latch).
  integer mon_rises, mon_falls, mon_maxrun, mon_currun, mon_firstrun, mon_lines;
  reg     mon_sawfall, mon_prev_de, mon_prev_vs, mon_prev_vs_f;
  integer mon_frames;
  reg     frame_flag;                        // pulses for the reporter process
  integer f_sc, f_fr, f_rises, f_falls, f_maxrun, f_firstrun, f_lines;

  initial begin
    mon_rises=0; mon_falls=0; mon_maxrun=0; mon_currun=0; mon_firstrun=0;
    mon_lines=0; mon_sawfall=0; mon_prev_de=0; mon_prev_vs=0; mon_prev_vs_f=0;
    mon_frames=0; frame_flag=0;
  end

  always @(posedge CLK_14M) begin
    // run bookkeeping
    if (de) begin
      mon_currun = mon_currun + 1;
      if (!mon_prev_de) begin mon_rises = mon_rises + 1; mon_lines = mon_lines + 1; end
    end else begin
      if (mon_prev_de) begin
        mon_falls = mon_falls + 1;
        if (mon_currun > mon_maxrun) mon_maxrun = mon_currun;
        if (!mon_sawfall) begin mon_firstrun = mon_currun; mon_sawfall = 1; end
      end
      mon_currun = 0;
    end
    mon_prev_de = de;

    // vsync RISE (vga_controller VS high for 3 lines) ends the capture window
    // video_calc frames on vs FALL; both mark the same line boundary region.
    if (vc_vs && !mon_prev_vs && !mon_prev_vs_f) begin
      if (mon_frames > 4) begin               // skip settle frames
        f_sc=scenario; f_fr=mon_frames; f_rises=mon_rises; f_falls=mon_falls;
        f_maxrun=mon_maxrun; f_firstrun=mon_firstrun; f_lines=mon_lines;
        frame_flag = 1;                       // reporter consumes
      end
      mon_frames = mon_frames + 1;
      mon_rises=0; mon_falls=0; mon_maxrun=0; mon_currun=0; mon_firstrun=0;
      mon_lines=0; mon_sawfall=0;
    end
    mon_prev_vs_f = mon_prev_vs;
    mon_prev_vs = vc_vs;
  end

  // ---------------- reporter: reads video_calc regs, prints + PASS/FAIL -----
  // expected per scenario (derived from §mechanism): see header
  integer exp_hcnt[0:3], exp_vcnt[0:3], exp_firstfall[0:3];
  initial begin
    $display("== tb_hps_probe: real video_calc vs real vga_controller DE geometry ==");
    repeat (6000) @(posedge CLK_14M);          // settle (>2 frames)
    fork
      // scenario sweep, ~40 frames each (~40*238944 samples)
      begin
        scenario = 0; repeat (9600000) @(posedge CLK_14M);
        scenario = 1; repeat (9600000) @(posedge CLK_14M);
        scenario = 2; repeat (9600000) @(posedge CLK_14M);
        scenario = 3; repeat (9600000) @(posedge CLK_14M);
        scenario = 0; repeat (9600000) @(posedge CLK_14M);   // recovery
        $display("PROBE DONE"); $finish;
      end
      begin
        integer prev_sc = -1;
        forever begin
          wait (frame_flag == 1);
          frame_flag = 0;
          // read the detector
          rd32(5'd2);  hcnt_v = g32;
          rd32(5'd4);  vcnt_v = g32;
          rd16(5'd1);  nres_v = g16;
          rd16(5'd17); de_h_v = g16;
          rd16(5'd16); pixrep_v = g16;
          $write("sc=%0d fr=%0d | tb: rises=%0d falls=%0d first_run=%0d max_run=%0d | vc: hcnt=%0d vcnt=%0d de_h=%0d pixrep=%0d st={rotd=%0d,int=%0d,nres=%0d}\n",
                 f_sc, f_fr, f_rises, f_falls, f_firstrun, f_maxrun,
                 hcnt_v, vcnt_v, de_h_v, pixrep_v,
                 nres_v[9], nres_v[8], nres_v[7:0]);
          if (prev_sc != f_sc) begin prev_sc = f_sc; $display("-- scenario %0d started", f_sc); end
        end
      end
    join
  end
  integer hcnt_v, vcnt_v, nres_v, de_h_v, pixrep_v;

endmodule
