// tb_comp_notch.sv
// =====================================================================
// NOTCH PROBE (2026-10-04): find the 2-px black dip the user sees on
// Color TV 80-col full-width lines ("missing one pixel column at the
// right").
//
// Stimulus: one full-width 80-col text line (VIDEO=1 on the T80 raw
// grid hcount 893..911 + 0..700), real machine HBL phase (HBL high
// hcount 561..911), EARLY_VIDEO=1 (T80 class), use_composite=1.
//
// Captures one steady line: the encoder sample stream
// (dut.u_comp.comp_sample, 912) + decoded R + HBL_O, then reports:
//   - comp V_BLANK runs (the encoder's per-line blanking structure)
//   - comp V_SYNC run (sanity: hs_c position)
//   - decoded R dips (< 32) inside the HBL_O window
//   - HBL_O width/position
// =====================================================================
`timescale 1ns/1ps
module tb_comp_notch;
  reg CLK = 1'b0;
  always #35 CLK = ~CLK;

  localparam int LINE_LEN    = 912;
  localparam int FIELD_LINES = 262;
  localparam int VBL_LINES   = 3;

  reg [9:0] hcnt = 0;
  reg [8:0] lcnt = 0;
  reg [3:0] field = 0;

  // Real machine phase: active hcount 0..560, HBL high 561..911.
  wire HBL = (hcnt >= 10'd560);
  wire VBL = (lcnt < VBL_LINES);
  // T80 full-width line: raw grid 893..911 + 0..700 (the pmode window
  // that produced content [6..725]).
  wire VIDEO = (hcnt >= 10'd893) || (hcnt < 10'd701);

  always @(posedge CLK) begin
    if (hcnt == LINE_LEN - 1) begin
      hcnt <= 0;
      if (lcnt == FIELD_LINES - 1) begin
        lcnt  <= 0;
        field <= field + 1;
      end else begin
        lcnt <= lcnt + 1;
      end
    end else begin
      hcnt <= hcnt + 10'd1;
    end
  end

  wire        COLOR_LINE = 1'b1;
  wire [1:0]  SCREEN_MODE   = 2'b00;
  wire [1:0]  COLOR_PALETTE = 2'b00;
  wire        RUN_FILL_OK   = 1'b1;
  wire        NTSC_VERTICAL_COMB = 1'b0;
  wire [24:0] ioctl_addr     = 25'd0;
  wire [7:0]  ioctl_data     = 8'd0;
  wire [7:0]  ioctl_index    = 8'd0;
  wire        ioctl_download = 1'b0;
  wire        ioctl_wr       = 1'b0;

  reg         use_composite = 1'b1;
  reg         reset         = 1'b1;
  wire [7:0]  dut_r, dut_g, dut_b;
  wire        dut_hs, dut_vs, dut_hbl, dut_vbl, dut_wait;

  initial begin
    repeat (4) @(posedge CLK);
    reset = 1'b0;
  end

  video_pipeline dut (
    .CLK_14M(CLK), .VIDEO(VIDEO), .HBL(HBL), .VBL(VBL), .EARLY_VIDEO(1'b1),
    .reset(reset),
    .machine_ce(1'b1),
    .COLOR_LINE(COLOR_LINE), .SCREEN_MODE(SCREEN_MODE), .COLOR_PALETTE(COLOR_PALETTE),
    .RUN_FILL_OK(RUN_FILL_OK),
    .NTSC_VERTICAL_COMB(NTSC_VERTICAL_COMB),
    .ioctl_addr(ioctl_addr), .ioctl_data(ioctl_data), .ioctl_index(ioctl_index),
    .ioctl_download(ioctl_download), .ioctl_wr(ioctl_wr), .ioctl_wait(dut_wait),
    .use_composite(use_composite), .comp_preset(2'd0), .comp_hue_adj(5'd0),
    .comp_bright_st(2'd0), .comp_sat_st(2'd0), .comp_contrast_st(2'd0),
    .R(dut_r), .G(dut_g), .B(dut_b),
    .HS(dut_hs), .VS(dut_vs), .HBL_O(dut_hbl), .VBL_O(dut_vbl)
  );

  // Encoder sample probe (hierarchical).
  wire signed [23:0] comp_probe = dut.u_comp.comp_sample;
  wire hbl_in_probe = dut.HBL;
  wire hsc_probe = dut.hs_c;

  // Encoder level classes (Q2.21: 1.0V = 2097152 = 0; V_SYNC = -599186;
  // V_BLANK = 0; V_WHITE = 1497380; burst = +/-299892).
  integer ci;
  reg [911:0] comp_blank, comp_sync, comp_burst, comp_white;
  reg [7:0]   r_line [0:LINE_LEN-1];
  reg         hb_line [0:LINE_LEN-1];
  reg [911:0] hbl_in_l, hsc_l;
  reg         capture = 0;

  always @(posedge CLK) begin
    if (capture) begin
      comp_blank[ci] = (comp_probe == 24'sd0);
      comp_sync[ci]  = (comp_probe < 24'sd0);
      comp_burst[ci] = (comp_probe > 24'sd0) && (comp_probe < 24'sd299892);
      comp_white[ci] = (comp_probe >= 24'sd299892);
      r_line[ci]  = dut_r;
      hb_line[ci] = dut_hbl;
      hbl_in_l[ci] = hbl_in_probe;
      hsc_l[ci]  = hsc_probe;
      ci <= ci + 1;
      if (ci == LINE_LEN - 1) begin
        capture <= 0;
        report();
      end
    end else begin
      ci <= 0;
    end
  end

  task report;
    integer i, run, ws;
    reg prev;
    // comp blank runs
    $display("--- encoder comp_sample per-line structure (hcnt index) ---");
    $write("  comp: ");
    for (i = 0; i < LINE_LEN; i = i + 1) begin
      if (comp_sync[i]) $write("S");
      else if (comp_blank[i]) $write(".");
      else if (comp_white[i]) $write("W");
      else $write("?");
      if (i % 46 == 45) $write("\n       ");
    end
    $write("\n");
    $write("  HBL : ");
    for (i = 0; i < LINE_LEN; i = i + 1) begin
      if (hbl_in_l[i]) $write("#"); else $write(" ");
      if (i % 46 == 45) $write("\n       ");
    end
    $write("\n");
    $write("  hs_c: ");
    for (i = 0; i < LINE_LEN; i = i + 1) begin
      if (hsc_l[i]) $write("H"); else $write(" ");
      if (i % 46 == 45) $write("\n       ");
    end
    $write("\n");
    prev = 1'b1; run = 0;
    for (i = 0; i < LINE_LEN; i = i + 1) begin
      if (comp_blank[i] !== prev) begin
        if (prev) $display("  BLANK [%0d..%0d] w=%0d", i - run, i - 1, run);
        run = 1;
      end else begin
        run = run + 1;
      end
      prev = comp_blank[i];
    end
    if (prev) $display("  BLANK [%0d..%0d] w=%0d", i - run, 911, run);
    // sync run
    ws = 0;
    for (i = 0; i < LINE_LEN; i = i + 1) ws = ws + comp_sync[i];
    $display("  SYNC samples: %0d", ws);
    // burst samples
    ws = 0;
    for (i = 0; i < LINE_LEN; i = i + 1) ws = ws + comp_burst[i];
    $display("  BURST samples: %0d", ws);
    // HBL_O
    ws = 0;
    for (i = 0; i < LINE_LEN; i = i + 1) ws = ws + hb_line[i];
    $display("--- decoded ---");
    $display("  HBL_O high width = %0d", ws);
    // decoded active window
    begin
      integer fi, la, wds;
      fi = -1; la = -1; wds = 0;
      for (i = 0; i < LINE_LEN; i = i + 1) if (!hb_line[i]) begin
        if (fi < 0) fi = i;
        la = i; wds = wds + 1;
      end
      $display("  decoded active: [%0d..%0d] w=%0d", fi, la, wds);
    end
    // R profile around encoder dips (machine hcnt 550..575 and 675..700)
    $write("  R[545..580]: ");
    for (i = 545; i <= 580; i = i + 1) $display("  R[%0d]=%0d hb=%b", i, r_line[i], hb_line[i]);
    $display("  (dumping second window)");
    for (i = 675; i <= 705; i = i + 1) $display("  R[%0d]=%0d hb=%b", i, r_line[i], hb_line[i]);
    // R dips inside HBL_O (below noise floor 32)
    $display("  R dips (<32) inside HBL_O window:");
    prev = 1'b0; run = 0;
    for (i = 0; i < LINE_LEN; i = i + 1) begin
      if (hb_line[i] && (r_line[i] < 8'd32)) begin
        if (!prev) $display("    DIP [%0d..%0d] w=%0d", i - run, i - 1, run);
        run = (prev ? run : 1);
      end
      prev = hb_line[i] && (r_line[i] < 8'd32);
    end
    if (prev) $display("    DIP [%0d..%0d] w=%0d", i - run, i - 1, run);
    $finish;
  endtask

  integer settle = 0;
  initial begin
    // settle: 300 lines through the decoder (line-lock, AGC), then
    // start the capture exactly at hcnt==0 so ci == hcnt.
    repeat (300 * LINE_LEN) @(posedge CLK);
    while (hcnt != 10'd0) @(posedge CLK);
    @(posedge CLK);   // now hcnt==0
    capture = 1;
  end

  initial begin
    #100_000_000;
    $display("TB TIMEOUT");
    $finish;
  end

endmodule
