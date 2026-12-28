// SPDX-License-Identifier: GPL-3.0-or-later
// The Lynx core's own registers: page 1 of the app's window (0x101A1000, the offsets of app/gateware.toml block "lynx"), beside the common block lynx_regs
// (page 0). Written for this core. cpu_clk side; what the machine sees crosses as a toggle (the data stands still before it moves) or is a level the
// machine samples through two flip-flops.
//   000 RUN       RW  b0: the machine runs (0: held in reset; the app loads while it is 0)
//   001 ROT       RW  b1:0: the picture's turn, 0 none, 1 clockwise (left), 2 counter-clockwise (right); the pad turns with it
//   002 EEP_TYPE  RW  b2:0: 0 none, 1..5 = 93C46, 56, 66, 76, 86      003 EEP_ORG8 RW b0: 8 bit organisation
//   004-006 ROMSIZE RW  the cartridge's size in bytes (20 bit) for the machine's header test of a file without a header (header.vhd)
//   008-009 ROMW_DATA RW the 16 bit word, 00A-00C ROMW_ADDR RW its byte address (even); a write of 1 to 00F ROMW_GO hands the word to the machine
//           (its header test, and a BS93 program's bytes into its RAM); the access is acknowledged when the machine has taken the word (lynx_xfer)
//   010-011 BIOS_ADDR RW the next byte of the 512 byte boot ROM; a write to 012 BIOS_DATA puts that byte there (acknowledged when the machine has taken it) and adds 1 to BIOS_ADDR
//   014-015 PAD   RW  b0 up, b1 down, b2 left, b3 right, b4 A, b5 B, b6 Option 1, b7 Option 2, b8 Pause (the app's pad word)
//   018 FLUSH     W   any write: the cartridge cache forgets its lines
//   01C XTO       RW  b0: a word for the machine was not taken in time (its clock does not run); a write clears it (a new image is in the DDR2)
//   020-023 CART_MISSES R   cache lines fetched on demand        024-027 STALL_CLKS R   machine clocks a cartridge read waited
//   028-029 EEP_DIRTY R   writes and erases the EEPROM completed (16 bit; the app saves the file when it moves)
//   02A-02B LOST  R   frames the picture scanner could not take   02C-02D AU_TICKS R the host's sound ticks the machine side saw
//   800-FFF EEPROM    RW  the contents, byte address = offset - 800 (2 KB; the part the type has)
// Reads answer one clock after `re` like the common block's, the EEPROM too (a block RAM read on the request's own clock).
`timescale 1ns / 1ps
module lynx_cregs (
    input  wire        clk,                         // cpu_clk
    input  wire        we,
    input  wire        re,
    input  wire [16:0] addr,
    input  wire [7:0]  wdata,
    output wire [7:0]  rdata,
    // to the machine side
    output wire        run,
    output wire [1:0]  rot,
    output wire [2:0]  eep_type,
    output wire        eep_org8,
    output wire [19:0] romsize,
    output wire [8:0]  pad,
    output reg         x_put = 1'b0,                // a word for the machine (header word or boot ROM byte) through lynx_xfer: {1 = boot ROM, address 20, data 16}
    output reg  [36:0] x_data = 37'd0,
    input  wire        x_busy,
    input  wire        x_done,
    output wire        hold,                        // a write waits for the machine to take its word: the access's ack is held (layer2_lynx.v)
    output wire        late_ack,
    output reg         flush_tgl = 1'b0,
    // statistics from the machine side
    input  wire [31:0] st_misses,
    input  wire [31:0] st_stalls,
    input  wire [15:0] st_dirty,
    input  wire [15:0] st_lost,
    input  wire [15:0] st_au,
    // the EEPROM's second port, on the machine clock
    input  wire        mclk64,
    input  wire [10:0] eb_addr,
    input  wire        eb_we,
    input  wire [7:0]  eb_wd,
    output reg  [7:0]  eb_q = 8'd0
);
    localparam [11:0] R_RUN = 12'h000, R_ROT = 12'h001, R_EEP_TYPE = 12'h002, R_EEP_ORG8 = 12'h003, R_ROMSIZE = 12'h004, R_ROMW_DATA = 12'h008,
        R_ROMW_ADDR = 12'h00A, R_ROMW_GO = 12'h00F, R_BIOS_ADDR = 12'h010, R_BIOS_DATA = 12'h012, R_PAD = 12'h014, R_FLUSH = 12'h018, R_XTO = 12'h01C,
        R_MISSES = 12'h020, R_STALLS = 12'h024, R_DIRTY = 12'h028, R_LOST = 12'h02A, R_AU = 12'h02C;
    reg        run_r = 1'b0, org8_r = 1'b0;
    reg [1:0]  rot_r = 2'd0;
    reg [2:0]  type_r = 3'd0;
    reg [19:0] rsz_r = 20'd0, rwa_r = 20'd0;
    reg [15:0] rwd_r = 16'd0;
    reg [8:0]  pad_r = 9'd0, bad_r = 9'd0;
    assign run = run_r; assign rot = rot_r; assign eep_type = type_r; assign eep_org8 = org8_r;
    assign romsize = rsz_r; assign pad = pad_r;
    // a word the machine does not take (its clock is not running) is no reason to hold the app's access for ever: after 2047 clocks the access is answered and XTO says so
    reg        hold_r = 1'b0, xto_r = 1'b0;
    reg [10:0] hold_n = 11'd0;
    wire       to_hit = hold_r && hold_n == 11'h7FF;
    assign hold = hold_r;
    assign late_ack = (x_done && hold_r) || to_hit;
    wire       win = addr[16];
    wire       p1  = !win && addr[15:12] == 4'h1;
    wire       ram = p1 && addr[11];
    wire [11:0] off = addr[11:0];
    // statistics: a value counts when two samples in a row agree (they are slow counters from another clock)
    reg [31:0] m_a = 32'd0, m_b = 32'd0, m_q = 32'd0, s_a = 32'd0, s_b = 32'd0, s_q = 32'd0;
    reg [15:0] d_a = 16'd0, d_b = 16'd0, d_q = 16'd0, l_a = 16'd0, l_b = 16'd0, l_q = 16'd0, u_a = 16'd0, u_b = 16'd0, u_q = 16'd0;
    // the EEPROM bytes
    (* ram_style = "block" *) reg [7:0] eep [0:2047];
    integer i;
    initial for (i = 0; i < 2048; i = i + 1) eep[i] = 8'hFF;
    reg [7:0]  ram_q = 8'd0, q = 8'd0;
    reg        ram_sel = 1'b0;
    always @(posedge clk) begin
        if (we && ram) eep[off[10:0]] <= wdata;
        ram_q <= eep[off[10:0]];
        ram_sel <= re && ram;
    end
    always @(posedge mclk64) begin
        if (eb_we) eep[eb_addr] <= eb_wd;
        eb_q <= eep[eb_addr];
    end
    assign rdata = ram_sel ? ram_q : q;
    always @(posedge clk) begin
        x_put <= 1'b0;
        hold_n <= hold_r ? hold_n + 11'd1 : 11'd0;
        if (x_done) hold_r <= 1'b0;
        if (to_hit) begin hold_r <= 1'b0; xto_r <= 1'b1; end
        m_a <= st_misses; m_b <= m_a; if (m_a == m_b) m_q <= m_b;
        s_a <= st_stalls; s_b <= s_a; if (s_a == s_b) s_q <= s_b;
        d_a <= st_dirty;  d_b <= d_a; if (d_a == d_b) d_q <= d_b;
        l_a <= st_lost;   l_b <= l_a; if (l_a == l_b) l_q <= l_b;
        u_a <= st_au;     u_b <= u_a; if (u_a == u_b) u_q <= u_b;
        if (we && p1 && !addr[11]) begin
            case (off)
                R_RUN: run_r <= wdata[0];
                R_ROT: rot_r <= wdata[1:0];
                R_EEP_TYPE: type_r <= wdata[2:0];
                R_EEP_ORG8: org8_r <= wdata[0];
                R_ROMSIZE: rsz_r[7:0] <= wdata;
                R_ROMSIZE + 12'd1: rsz_r[15:8] <= wdata;
                R_ROMSIZE + 12'd2: rsz_r[19:16] <= wdata[3:0];
                R_ROMW_DATA: rwd_r[7:0] <= wdata;
                R_ROMW_DATA + 12'd1: rwd_r[15:8] <= wdata;
                R_ROMW_ADDR: rwa_r[7:0] <= wdata;
                R_ROMW_ADDR + 12'd1: rwa_r[15:8] <= wdata;
                R_ROMW_ADDR + 12'd2: rwa_r[19:16] <= wdata[3:0];
                R_ROMW_GO: begin x_data <= {1'b0, rwa_r, rwd_r}; x_put <= 1'b1; hold_r <= 1'b1; end
                R_BIOS_ADDR: bad_r[7:0] <= wdata;
                R_BIOS_ADDR + 12'd1: bad_r[8] <= wdata[0];
                R_BIOS_DATA: begin
                    x_data <= {1'b1, 11'd0, bad_r, 8'd0, wdata}; x_put <= 1'b1; hold_r <= 1'b1;
                    bad_r <= bad_r + 9'd1;
                end
                R_PAD: pad_r[7:0] <= wdata;
                R_PAD + 12'd1: pad_r[8] <= wdata[0];
                R_FLUSH: flush_tgl <= ~flush_tgl;
                R_XTO: xto_r <= 1'b0;
                default: ;
            endcase
        end
        q <= 8'h00;
        if (p1 && !addr[11]) begin
            case (off)
                R_RUN: q <= {7'd0, run_r};
                R_ROT: q <= {6'd0, rot_r};
                R_EEP_TYPE: q <= {5'd0, type_r};
                R_EEP_ORG8: q <= {7'd0, org8_r};
                R_ROMSIZE: q <= rsz_r[7:0];
                R_ROMSIZE + 12'd1: q <= rsz_r[15:8];
                R_ROMSIZE + 12'd2: q <= {4'd0, rsz_r[19:16]};
                R_ROMW_DATA: q <= rwd_r[7:0];
                R_ROMW_DATA + 12'd1: q <= rwd_r[15:8];
                R_ROMW_ADDR: q <= rwa_r[7:0];
                R_ROMW_ADDR + 12'd1: q <= rwa_r[15:8];
                R_ROMW_ADDR + 12'd2: q <= {4'd0, rwa_r[19:16]};
                R_BIOS_ADDR: q <= bad_r[7:0];
                R_BIOS_ADDR + 12'd1: q <= {7'd0, bad_r[8]};
                R_PAD: q <= pad_r[7:0];
                R_PAD + 12'd1: q <= {7'd0, pad_r[8]};
                R_XTO: q <= {7'd0, xto_r};
                R_MISSES: q <= m_q[7:0];
                R_MISSES + 12'd1: q <= m_q[15:8];
                R_MISSES + 12'd2: q <= m_q[23:16];
                R_MISSES + 12'd3: q <= m_q[31:24];
                R_STALLS: q <= s_q[7:0];
                R_STALLS + 12'd1: q <= s_q[15:8];
                R_STALLS + 12'd2: q <= s_q[23:16];
                R_STALLS + 12'd3: q <= s_q[31:24];
                R_DIRTY: q <= d_q[7:0];
                R_DIRTY + 12'd1: q <= d_q[15:8];
                R_LOST: q <= l_q[7:0];
                R_LOST + 12'd1: q <= l_q[15:8];
                R_AU: q <= u_q[7:0];
                R_AU + 12'd1: q <= u_q[15:8];
                default: ;
            endcase
        end
    end
endmodule
