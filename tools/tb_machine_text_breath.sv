// tb_machine_text_breath.sv
// =====================================================================
// BREATHING PROBE (2026-10-04): user reports horizontal "breathing"
// (image shifts back and forth) in RGB text mode (Apple II boot logo,
// DOS 3.3) but not in HGR (Situation Critical).
//
// vga_controller has no mode-specific logic (only EARLY_VIDEO, which is
// 0 for both 40-col text and HGR), so the HPS sees identical HS/VS/DE
// geometry in both. If the breathing is real, the machine-side content
// or blanking must oscillate in text mode. This TB runs the REAL
// timing_generator + video_generator in 40-col text mode for ~4 frames
// and reports per visible line:
//   - absolute hcount of the HBLANK fall (active start)
//   - hcount of the first content-load event (LDPS_N fall in window)
//   - HBL width
// Look for: per-frame drift, odd/even (field) alternation, or jitter.
// =====================================================================
`timescale 1ns/1ps
module tb_machine_text_breath;

  reg CLK_14M = 1'b0;
  always #35 CLK_14M = ~CLK_14M;

  wire [63:0] timing_ss_rdata, video_ss_rdata;
  wire [63:0] ss_wdata_w = 64'd0;
  reg         ss_wren_w  = 1'b0;
  reg         machine_ce = 1'b1;

  // 40-col text: TEXT=1, HIRES=0, COL80=0, DHIRES=0
  wire        TEXT_MODE   = 1'b1;
  wire        PAGE2       = 1'b0;
  wire        HIRES_MODE  = 1'b0;
  wire        MIXED_MODE  = 1'b0;
  wire        COL80       = 1'b0;
  wire        STORE80     = 1'b0;
  wire        DHIRES_MODE = 1'b0;
  wire        PALMODE     = 1'b0;

  // ---- RAM model (same as tb_machine_geom) --------------------------
  reg  [7:0] vram [0:2047];
  initial begin
    for (int i = 0; i < 2048; i++)
      vram[i] = i[7:0] ^ 8'hA5;
  end
  wire [7:0] ram_byte  = vram[ VIDEO_ADDRESS[10:0] & 11'd2047 ];
  wire [15:0] ram_do   = { ram_byte, ram_byte };
  reg  [15:0] video_dl_latch;
  always @(posedge CLK_14M) begin
    if (machine_ce && AX == 1'b1 && CAS_N == 1'b0 && RAS_N == 1'b1 && Q3 == 1'b0) begin
      if (PHI0 == 1'b0)
        video_dl_latch <= ram_do;
    end
  end
  wire [7:0] VIDEO_DL = (PHI0 == 1'b0) ? video_dl_latch[7:0] : video_dl_latch[15:8];
  wire       VID7B    = VIDEO_DL[7];

  wire        VID7M, Q3, RAS_N, CAS_N, AX, PHI0, COLOR_REF;
  wire        PHI0_EN_R, PHI0_EN_F;
  wire [15:0] VIDEO_ADDRESS;
  wire        SEGA, SEGB, SEGC, GR1, GR2;
  wire        HBLANK, VBLANK, WNDW_N, LDPS_N;

  timing_generator u_timing (
    .CLK_14M(CLK_14M),
    .PALMODE(PALMODE),
    .VID7M(VID7M), .Q3(Q3), .RAS_N(RAS_N), .CAS_N(CAS_N), .AX(AX),
    .PHI0(PHI0), .PHI0_EN_R(PHI0_EN_R), .PHI0_EN_F(PHI0_EN_F),
    .COLOR_REF(COLOR_REF),
    .TEXT_MODE(TEXT_MODE), .PAGE2(PAGE2), .HIRES_MODE(HIRES_MODE),
    .MIXED_MODE(MIXED_MODE), .COL80(COL80), .STORE80(STORE80),
    .DHIRES_MODE(DHIRES_MODE),
    .VID7(VID7B), .VIDEO_ADDRESS(VIDEO_ADDRESS),
    .SEGA(SEGA), .SEGB(SEGB), .SEGC(SEGC), .GR1(GR1), .GR2(GR2),
    .HBLANK(HBLANK), .VBLANK(VBLANK), .WNDW_N(WNDW_N), .LDPS_N(LDPS_N),
    .ss_addr(10'd5), .ss_wdata(ss_wdata_w), .ss_wren(ss_wren_w),
    .machine_ce(machine_ce), .ss_rdata(timing_ss_rdata)
  );

  wire VIDEO;
  video_generator u_video (
    .CLK_14M(CLK_14M),
    .CLK_7M(VID7M),
    .GR2(GR2), .SEGA(SEGA), .SEGB(SEGB), .SEGC(SEGC), .WNDW_N(WNDW_N),
    .DL(VIDEO_DL), .LDPS_N(LDPS_N),
    .ALTCHAR(1'b0), .ROMSWITCH(1'b0), .FLASH_CLK(1'b0),
    .ioctl_addr(25'd0), .ioctl_data(8'd0), .ioctl_wr(1'b0),
    .VIDEO(VIDEO),
    .ss_addr(10'd7), .ss_wdata(ss_wdata_w), .ss_wren(ss_wren_w),
    .machine_ce(machine_ce), .ss_rdata(video_ss_rdata)
  );

  // ---- per-line tracking --------------------------------------------
  reg [9:0]  hcnt = 0;
  reg        hbl_q = 0, vbl_q = 0;
  reg [9:0]  first_v, last_v;
  reg [15:0] sum_h;
  reg [9:0]  cnt_v;
  reg        found = 0;
  reg [9:0]  line_no = 0, frame_no = 0;
  integer    nlines = 0;

  always @(posedge CLK_14M) begin
    if (hcnt == 10'd911) hcnt <= 10'd0; else hcnt <= hcnt + 10'd1;
  end

  always @(posedge CLK_14M) begin
    hbl_q <= HBLANK;
    vbl_q <= VBLANK;

    if (hbl_q && !HBLANK) begin          // active start
      first_v  <= 10'd999;
      last_v   <= 10'd0;
      sum_h    <= 16'd0;
      cnt_v    <= 10'd0;
      found    <= 1'b0;
    end
    if (!HBLANK && VIDEO) begin          // content sample
      if (!found) begin first_v <= hcnt; found <= 1'b1; end
      last_v   <= hcnt;
      sum_h    <= sum_h + hcnt;
      cnt_v    <= cnt_v + 10'd1;
    end
    if (!hbl_q && HBLANK) begin          // line done
      if (!VBLANK) begin
        if (nlines < 262*4) begin
          $display("L%04d F%0d v=%03d first_v=%03d last_v=%03d cnt=%03d centroid=%05.1f",
                   line_no, frame_no, timing_ss_rdata[14:7],
                   first_v, last_v, cnt_v,
                   (cnt_v ? real'(sum_h)/real'(cnt_v) : -1.0));
        end
        nlines  = nlines + 1;
        line_no <= line_no + 1;
      end
    end
    if (!vbl_q && VBLANK) begin
      frame_no <= frame_no + 1;
      line_no  <= 0;
    end
  end

  initial begin
    #150_000_000;
    $display("TB TIMEOUT");
    $finish;
  end

  initial begin
    // run 4 full frames then stop
    repeat (4 * 262 * 912) @(posedge CLK_14M);
    $display("BREATH PROBE DONE, lines reported: %0d", nlines);
    $finish;
  end

endmodule
