// tb_early_window.sv
// =====================================================================
// GATE: exact final DE geometry (~VGA_HBL) per line for
// EARLY_VIDEO=0 vs 1, driven at vga_controller level with a synthetic
// machine line (912 samples: HBL low 560 / HBL high 352).
// ntsc26 (2026-10-04): the DE window is X0 [18..577] in ALL modes
// (EARLY_VIDEO no longer selects the window) - HPS-proven stable; the
// per-mode RGB<->Color TV alignment moved to the composite side
// (video_pipeline hshift -8 unconditional). Every line, including
// class-switch lines, must be a 1-run w560 window at [18..577] +-3.
// Build: verilator --binary --timing (see tools/bisect/README env notes)
// =====================================================================
`timescale 1ns/1ps
module tb_early_window;
  reg CLK = 0;
  always #35 CLK = ~CLK;

  // Synthetic machine line: lcnt 0..559 HBL=0, 560..911 HBL=1.
  reg [9:0]  lcnt = 0;
  reg [3:0]  lnum = 0;
  reg        HBL = 0;
  reg        VBL = 0;
  reg        VIDEO = 0;
  reg        EARLY = 0;
  reg [1:0]  screen_mode = 2'b00;

  wire       hs, vs, vga_hbl, vga_vbl;
  wire [7:0] vr, vg, vb;
  wire       iwait;
  reg [24:0] iaddr = 25'd0;
  reg [7:0]  idata = 8'd0;
  reg [7:0]  iidx  = 8'd0;
  reg        idl = 0, iwr = 0;

  vga_controller dut(
    .CLK_14M(CLK), .VIDEO(VIDEO), .COLOR_LINE(1'b0),
    .SCREEN_MODE(screen_mode), .COLOR_PALETTE(2'b00),
    .RUN_FILL_OK(1'b1), .NTSC_VERTICAL_COMB(1'b0),
    .HBL(HBL), .VBL(VBL), .EARLY_VIDEO(EARLY),
    .VGA_HS(hs), .VGA_VS(vs), .VGA_HBL(vga_hbl), .VGA_VBL(vga_vbl),
    .VGA_R(vr), .VGA_G(vg), .VGA_B(vb),
    .ioctl_addr(iaddr), .ioctl_data(idata), .ioctl_index(iidx),
    .ioctl_download(idl), .ioctl_wr(iwr), .ioctl_wait(iwait)
  );

  always @(posedge CLK) begin
    if (lcnt == 10'd911) begin
      if (lnum == 4'd15) lnum <= 4'd0; else lnum <= lnum + 4'd1;
      lcnt <= 10'd0;
      EARLY <= (lnum >= 4'd8);   // 8 non-early lines, 8 early lines
    end else begin
      lcnt <= lcnt + 10'd1;
    end
    HBL   <= (lcnt >= 10'd560);
    VBL   <= 1'b0;
    VIDEO <= lcnt[0] ^ lcnt[4];  // variegated content
  end

  reg [911:0] debuf;
  integer i, de_w, runs, ln, r, rstart, rend;
  reg prevde;
  reg [9:0] firstde;
  reg havefirst;
  reg [3:0] lbl;
  reg lbe;
  reg switching;
  reg [9:0] rstart_[0:3], rend_[0:3];
  integer pass, fail;
  integer e0, e1;
  reg prev_lbe;

  initial begin
    repeat (4000) @(posedge CLK);   // pipeline settle (8+ lines)
    $display("lineclass early  de_w  firstde(after HBL fall)  runs");
    for (ln = 0; ln < 32; ln = ln + 1) begin
      // sync to line start: lcnt==0 = first sample after HBL fall
      while (lcnt != 10'd0) @(posedge CLK);
      @(posedge CLK);              // now lcnt=0
      lbl = lnum; lbe = EARLY;     // capture class for this line
      switching = (lbe != prev_lbe);  // 1-line pipeline transient on class switch (accepted: ntsc03 F-A precedent, pmode gate)
      prev_lbe = lbe;
      debuf = 912'd0;
      for (i = 0; i < 912; i = i + 1) begin
        debuf[i] = ~vga_hbl;
        @(posedge CLK);
      end
      de_w = 0; runs = 0; prevde = 1'b0; havefirst = 1'b0; firstde = 0;
      for (i = 0; i < 912; i = i + 1) begin
        if (debuf[i]) begin
          de_w = de_w + 1;
          if (!prevde) begin
            if (runs < 4) begin rstart_[runs] = i[9:0]; end
            runs = runs + 1;
          end
          if (!havefirst) begin firstde = i[9:0]; havefirst = 1'b1; end
        end else begin
          if (prevde && runs > 0 && runs <= 4) begin
            rend_[runs-1] = i[9:0];
            rend_[runs-1] = rend_[runs-1] - 10'd1;
          end
        end
        prevde = debuf[i];
      end
      if (prevde && runs > 0 && runs <= 4) rend_[runs-1] = 10'd911;
      $display("  lnum=%3d early=%d  de_w=%5d  runs=%3d  r0=[%0d..%0d] r1=[%0d..%0d] r2=[%0d..%0d]",
               lbl, lbe, de_w, runs,
               runs>0?rstart_[0]:10'd1000, runs>0?rend_[0]:10'd1000,
               runs>1?rstart_[1]:10'd1000, runs>1?rend_[1]:10'd1000,
               runs>2?rstart_[2]:10'd1000, runs>2?rend_[2]:10'd1000);
      // ntsc26 expectation (1-run, w560, +-3 sample tolerance): X0
      // [18..577] in ALL modes (EARLY_VIDEO no longer affects the window).
      // All lines gated (including class-switch lines: no transient is
      // possible since the window is EARLY-independent).
      e0 = 18;
      e1 = 577;
      if (runs == 1 && de_w == 560 &&
          (rstart_[0] >= e0-3 && rstart_[0] <= e0+3) &&
          (rend_[0]   >= e1-3 && rend_[0]   <= e1+3)) pass = pass + 1;
      else fail = fail + 1;
      if (switching) $display("  (EARLY class switch line - gated like all lines)");
    end
    $display("DE GEOM DONE pass=%d fail=%d  => %s", pass, fail, fail ? "FAIL" : "PASS");
    $finish;
  end
endmodule
