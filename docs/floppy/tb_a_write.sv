`timescale 1ns/1ps
// ISSUE A investigation: core-side WOZ write path end-to-end.
// Direct woz_floppy_controller instance (v1 blob, 5.25" single-sided):
//   mount -> parse(IDLE) -> motor on + settle -> track load
//   -> bit_we writes at entry offsets 512/1024/6000 -> motor OFF (save trigger)
//   -> observe sd_wr lba sequence + blk_cnt contract + dirty clear
//   -> unmount+remount (fresh parse) -> reload track -> READ BACK BRAM at the
//      three offsets; match = full write->media->read roundtrip in the core.
module tb_a_write;
    reg clk = 0; always #35 clk = ~clk;
    integer OFFMODE = 0;  // 0 = TRKS block-aligned, 8 = misaligned v1 file

    reg         rst = 1;
    reg  [31:0] SD_LBA;  wire SD_RD, SD_WR; wire [5:0] SD_BLK_CNT;
    reg         SD_ACK = 0;
    reg  [8:0]  SD_BUFF_ADDR = 0;
    reg  [4:0]  SD_BUFF_BLK = 0;
    wire [7:0]  SD_BUFF_DIN;
    reg  [7:0]  SD_BUFF_DOUT = 0;
    reg         SD_BUFF_WR = 0;
    reg         img_mounted = 0;
    reg         img_readonly = 0;
    reg  [63:0] img_size = 0;
    reg  [7:0]  track_id = 0;
    reg         stable_side = 0;
    reg         active = 0;
    reg         bit_we = 0;
    reg  [7:0]  bit_data_in = 0;
    reg  [15:0] bit_wr_addr = 0;
    reg  [15:0] bit_addr = 0;
    wire [7:0]  bit_data;

    // ---- v1 WOZ blob ----
    // blk0: hdr12 + INFO(8+80)@12 + TMAP(8+160)@100 + PAD(8+236)@268..511
    // blk1+: TRKS(8) hdr then inline data => trks_base_block=1, off 0
    function [7:0] img_at(input [31:0] o);
        img_at = 8'h00;
        case (o)
            32'd0: img_at=8'h57; 32'd1: img_at=8'h4F; 32'd2: img_at=8'h5A; 32'd3: img_at=8'h31;
            32'd4: img_at=8'hFF; 32'd5: img_at=8'h0A; 32'd6: img_at=8'h0D; 32'd7: img_at=8'h0A;
            32'd12: img_at=8'h49; 32'd13: img_at=8'h4E; 32'd14: img_at=8'h46; 32'd15: img_at=8'h4F;
            32'd16: img_at=8'h50;                       // INFO size 80
            32'd20: img_at=8'h01; 32'd21: img_at=8'h01; // ver1, 5.25
            32'd100: img_at=8'h54; 32'd101: img_at=8'h4D; 32'd102: img_at=8'h41; 32'd103: img_at=8'h50;
            32'd104: img_at=8'hA0;                      // TMAP 160
            32'd268: img_at=8'h50; 32'd269: img_at=8'h41; 32'd270: img_at=8'h44; 32'd271: img_at=8'h20;
            32'd272: img_at=(OFFMODE==0) ? 8'hE4 : 8'hEC;
            32'd273: img_at=8'h00;
            default: ;
        endcase
    endfunction
    // TRKS chunk header at byte 512: id + size (232960 = 35*6656)
    function [7:0] img_at2(input [31:0] o);
        case (o)
            32'd512: img_at2=8'h54; 32'd513: img_at2=8'h52; 32'd514: img_at2=8'h4B; 32'd515: img_at2=8'h53;
            32'd516: img_at2=8'h80; 32'd517: img_at2=8'h1E; 32'd518: img_at2=8'h03; 32'd519: img_at2=8'h00;
            default: img_at2 = img_at(o);
        endcase
    endfunction

    // host model: single mutable byte memory (RAM-disk). Reads serve from it,
    // writes update it => true roundtrip semantics.
    reg [7:0] HOSTMEM [0:65535];
    integer wr_bytes = 0, rd_blocks = 0, wr_blocks = 0;
    int wrlba [0:31]; int wrcnt;


    woz_floppy_controller #(
        .IS_35_INCH(0)
    ) dut (
        .clk(clk), .reset(rst),
        .sd_lba(SD_LBA), .sd_rd(SD_RD), .sd_wr(SD_WR), .sd_ack(SD_ACK),
        .sd_buff_addr(SD_BUFF_ADDR), .sd_buff_blk(SD_BUFF_BLK),
        .sd_blk_cnt(SD_BLK_CNT), .sd_buff_dout(SD_BUFF_DOUT),
        .sd_buff_din(SD_BUFF_DIN), .sd_buff_wr(SD_BUFF_WR),
        .img_mounted(img_mounted), .img_readonly(img_readonly), .img_size(img_size),
        .track_id(track_id), .ready(), .disk_mounted(), .busy(),
        .active(active), .bit_count(), .bit_addr(bit_addr),
        .stable_side(stable_side), .bit_data(bit_data),
        .bit_data_in(bit_data_in), .bit_we(bit_we), .bit_wr_addr(bit_wr_addr),
        .track_load_complete(), .is_flux_track(), .flux_data_size(),
        .flux_total_ticks(), .track_data_valid(), .disk_type_mismatch(),
        .disk_write_protected(), .optimal_bit_timing(),
        .dbg_load_sum(), .dbg_load_bytes(), .dbg_load_blocks()
    );

    typedef enum {H_IDLE, H_SERVE, H_END, H_HOLD} hst_e;
    hst_e hst = H_IDLE;
    reg [9:0] bytc = 0;
    reg [5:0] hold = 0;
    reg sd_d = 0, sw_d = 0, is_wr = 0;

    always @(posedge clk) begin
        sd_d <= SD_RD; sw_d <= SD_WR;
        if (SD_WR && !sw_d) begin
            if (wrcnt < 32) wrlba[wrcnt] = SD_LBA;
            wrcnt++;
            if (SD_BLK_CNT !== 6'd0)
                $display("TB-A: WARN sd_wr with blk_cnt=%0d at lba=%0d", SD_BLK_CNT, SD_LBA);
        end
        if (SD_RD && !sd_d) rd_blocks++;
        case (hst)
            H_IDLE: if (SD_RD || SD_WR) begin
                SD_ACK <= 1'b1; bytc <= 10'd0; SD_BUFF_WR <= 1'b0;
                is_wr <= SD_WR; hst <= H_SERVE;
            end
            H_SERVE: begin
                // present byte 'bytc' this slot: WR high, addr/dout valid next cycle
                SD_BUFF_WR   <= 1'b1;
                SD_BUFF_ADDR <= bytc[8:0];
                SD_BUFF_BLK  <= 5'd0;
                if (SD_WR) HOSTMEM[SD_LBA*512 + bytc] = SD_BUFF_DIN;
                else       SD_BUFF_DOUT <= HOSTMEM[SD_LBA*512 + bytc];
                if (bytc == 10'd511) begin
                    hst <= H_END;
                end else bytc <= bytc + 10'd1;
            end
            H_END: begin                 // one cycle after last byte presented
                if (is_wr) wr_blocks++;
                SD_BUFF_WR <= 1'b0;
                SD_ACK     <= 1'b0;
                hold <= 6'd4; hst <= H_HOLD;
            end
            H_HOLD: if (hold != 0) hold <= hold - 6'd1; else hst <= H_IDLE;
        endcase
    end

    task mount(input [63:0] sz); begin
        @(negedge clk) img_size = sz;
        @(negedge clk) img_mounted = 1;   // LEVEL: held high while mounted
    end endtask
    task unmount; begin
        @(negedge clk) img_mounted = 0;   // LEVEL low = eject
        @(negedge clk) img_size = 0;
    end endtask

    integer i;
    reg [7:0] rb0, rb1, rb2;
    initial begin
        if ($value$plusargs("off=%d", OFFMODE)) ; else OFFMODE = 8;
        $display("TB-A: OFFMODE=%0d (trks_byte_offset=%0d)", OFFMODE, OFFMODE);
        for (i=0;i<65536;i=i+1) HOSTMEM[i] = img_at2(i);
        for (i=0;i<32;i=i+1) wrlba[i]=-1;
        wrcnt=0;
        repeat (20) @(posedge clk); rst=0; repeat (200) @(posedge clk);

        mount(64'd4194304);
        repeat (30000) @(posedge clk);          // parse -> IDLE
        $display("TB-A: after mount, woz_valid=%0d state=%0d", dut.woz_valid, dut.state);

        active = 1; track_id = 8'd0; stable_side = 1'b0;
        repeat (80000) @(posedge clk);          // settle(50k) + load 13 blocks
        $display("TB-A: track loaded? ready=%0d state=%0d cur_trk=%0d rd_blocks=%0d",
                 dut.ready, dut.state, dut.current_track_id_side0, rd_blocks);

        // three bitstream writes at entry offsets 512 / 1024 / 6000
        @(negedge clk); bit_we=1; bit_wr_addr=16'd512;  bit_data_in=8'hA5;
        @(negedge clk); bit_we=0;
        @(negedge clk); bit_we=1; bit_wr_addr=16'd1024; bit_data_in=8'h5C;
        @(negedge clk); bit_we=0;
        @(negedge clk); bit_we=1; bit_wr_addr=16'd6000; bit_data_in=8'hEE;
        @(negedge clk); bit_we=0;
        $display("TB-A: dirty0=%0d after writes", dut.dirty_side0);

        active = 0;                              // motor OFF edge -> save
        repeat (60000) @(posedge clk);           // save 13-14 blocks
        $display("TB-A: after motor-off: state=%0d dirty0=%0d wr_blocks=%0d wrcnt=%0d lba[0]=%0d lba[1]=%0d lba[12]=%0d",
                 dut.state, dut.dirty_side0, wr_blocks, wrcnt, wrlba[0], wrlba[1], wrlba[12]);
        $display("TB-A: HOSTMEM off512->@%0d=%02h off1024->@%0d=%02h off6000->@%0d=%02h (trks base byte=%0d, bram0file=%0d)",
                 512+512, HOSTMEM[512+512], 512+1024, HOSTMEM[512+1024], 512+6000, HOSTMEM[512+6000],
                 512, 512 + (OFFMODE==0 ? 0 : 8));
        $display("TB-A: HOSTMEM shifted probe @1032=%02h @1544=%02h @6520=%02h",
                 HOSTMEM[1032], HOSTMEM[1544], HOSTMEM[6520]);
        $display("TB-A: HOSTMEM skew+1 probe @1025=%02h @1537=%02h @6013=%02h",
                 HOSTMEM[1025], HOSTMEM[1537], HOSTMEM[6013]);

        // fresh remount -> reload track -> read back the three offsets
        unmount; repeat (5000) @(posedge clk);
        mount(64'd4194304); repeat (30000) @(posedge clk);
        active = 1; track_id = 8'd0;
        repeat (80000) @(posedge clk);

        bit_addr = 16'd512;  @(posedge clk); @(posedge clk); @(posedge clk); rb0 = bit_data;
        bit_addr = 16'd1024; @(posedge clk); @(posedge clk); @(posedge clk); rb1 = bit_data;
        bit_addr = 16'd6000; @(posedge clk); @(posedge clk); @(posedge clk); rb2 = bit_data;
        $display("TB-A: READBACK off512=%02h off1024=%02h off6000=%02h", rb0, rb1, rb2);
        if (rb0===8'hA5 && rb1===8'h5C && rb2===8'hEE)
            $display("TB-A VERDICT: CORE WRITE PATH OK (roundtrip) -> reporter issue is OUTSIDE core FSM (host dsk-convert/contract or geometry)");
        else if (wr_blocks == 0)
            $display("TB-A VERDICT: NO sd_wr ISSUED - save FSM never engaged despite dirty+motor-off (core bug, dig state trace)");
        else
            $display("TB-A VERDICT: SAVE ISSUED (%0d blocks, first lba %0d) BUT READBACK MISMATCH -> core save/load addressing bug", wr_blocks, wrlba[0]);
        $finish;
    end

    initial begin #400000000; $display("TB-A TIMEOUT"); $finish; end
endmodule
