// SPDX-License-Identifier: GPL-3.0-or-later
// The Lynx's cartridge in the DDR2: the machine asks for one byte at a time (cart.vhd: rom_req pulse, rom_addr 20 bits, answer rom_ack pulse
// with rom_byte, in a few clocks or many: the machine waits), the image sits at ROM_BASE in the DDR2 (put there by the app, a `.lnx` with its
// 64-byte header, the machine's own header test adds the 64). Written for this core.
// Cache: 16-byte lines, direct mapped, 2^LI lines in one block RAM of 32-bit words (written on ui_clk four words a line, read on the machine
// clock). The tags and valid bits are on the machine side; the DDR2 side only moves a line and says when it is in (a toggle), so no tag
// crosses. After a request the next line is fetched if the cache lacks it (the cartridge is read forward). `flush` (a toggle from cpu_clk)
// clears every valid bit: a new image.
// DDR2 side: the c_ port of the host (ui_clk): MIG commands, 128-bit words, c_addr in 16-bit units, a read answers on c_rd_valid.
`timescale 1ns / 1ps
module lynx_cart #(
    parameter integer LI = 7,                       // 128 lines of 16 bytes
    parameter [31:0]  ROM_BASE = 32'h02000000
) (
    input  wire         clk,                        // the machine clock (64 MHz)
    input  wire         rst,
    input  wire         req,                        // one clock
    input  wire [19:0]  addr,
    output reg          ack = 1'b0,                 // one clock, rom_byte valid with it
    output reg  [7:0]   byte_o = 8'd0,
    output wire [31:0]  misses,                     // lines fetched on demand
    output wire [31:0]  stall_clks,                 // clocks a request waited for the DDR2
    input  wire         flush_tgl,                  // cpu_clk toggle, crossed here
    input  wire         ui_clk,
    input  wire         ui_rst,
    output reg  [26:0]  c_addr = 27'd0,
    output reg  [2:0]   c_cmd = 3'd0,
    output reg          c_en = 1'b0,
    input  wire         c_rdy,
    input  wire [127:0] c_rd_data,
    input  wire         c_rd_valid
);
    localparam integer TB = 16 - LI;                // tag bits: line number = addr[19:4] has 16 bits
    (* ram_style = "block" *) reg [31:0] lines [0:(4 << LI) - 1];
    reg [TB:0] tag [0:(1 << LI) - 1];               // {valid, tag}
    integer i;
    initial for (i = 0; i < (1 << LI); i = i + 1) tag[i] = 0;

    // ---------------------------------------------------------------- ui_clk side: fetch line `f_line` into slot `f_line[LI-1:0]`
    reg         f_tgl = 1'b0;                       // machine clock: a fetch is asked for
    reg [15:0]  f_line = 16'd0;
    (* ASYNC_REG = "TRUE" *) reg [2:0] f_s = 3'd0;
    reg         d_tgl = 1'b0;                       // ui_clk: the line is in
    reg [15:0]  u_line = 16'd0;
    reg [127:0] u_data = 128'd0;
    reg [1:0]   u_w = 2'd0;
    reg [2:0]   us = 3'd0;
    localparam U_IDLE = 3'd0, U_CMD = 3'd1, U_WAIT = 3'd2, U_WR = 3'd3;
    reg [31:0]  base_w;
    always @* base_w = ROM_BASE;
    always @(posedge ui_clk) begin
        f_s <= {f_s[1:0], f_tgl};
        if (ui_rst) begin
            us <= U_IDLE; c_en <= 1'b0;
        end else case (us)
        U_IDLE: if (f_s[2] != f_s[1]) begin
            u_line <= f_line;
            c_addr <= {base_w[27:4] + {8'd0, f_line}, 3'd0};
            c_cmd <= 3'b001;
            c_en <= 1'b1;
            us <= U_CMD;
        end
        U_CMD: begin
            if (c_rdy) begin c_en <= 1'b0; us <= U_WAIT; end
            if (c_rd_valid) begin u_data <= c_rd_data; u_w <= 2'd0; us <= U_WR; c_en <= 1'b0; end
        end
        U_WAIT: if (c_rd_valid) begin u_data <= c_rd_data; u_w <= 2'd0; us <= U_WR; end
        U_WR: begin
            lines[{u_line[LI-1:0], u_w}] <= u_data[u_w * 32 +: 32];
            u_w <= u_w + 2'd1;
            if (u_w == 2'd3) begin d_tgl <= ~d_tgl; us <= U_IDLE; end
        end
        default: us <= U_IDLE;
        endcase
    end

    // ---------------------------------------------------------------- machine side
    (* ASYNC_REG = "TRUE" *) reg [2:0] d_s = 3'd0, fl_s = 3'd0;
    reg [31:0]  miss_c = 32'd0, stall_c = 32'd0;
    assign misses = miss_c;
    assign stall_clks = stall_c;
    reg [19:0]  a_q = 20'd0;
    reg [2:0]   ms = 3'd0;
    localparam M_IDLE = 3'd0, M_TAG = 3'd1, M_RD0 = 3'd2, M_RD1 = 3'd3, M_FWAIT = 3'd4, M_PF = 3'd5;
    reg         busy = 1'b0;                        // a fetch is in flight (the DDR2 side takes one at a time)
    reg [15:0]  busy_line = 16'd0;
    reg         pf_pending = 1'b0;                  // the next line is to be looked at after the answer
    reg [31:0]  q;
    wire [15:0] line = a_q[19:4];
    wire [LI-1:0] slot = line[LI-1:0];
    wire [TB:0] t = tag[slot];
    wire        hit = t[TB] && (t[TB-1:0] == line[15:LI]);
    reg         flushing = 1'b0;
    reg [LI:0]  fl_i = 0;
    reg [15:0]  nxt_line;
    wire [LI-1:0] nslot = nxt_line[LI-1:0];
    wire [TB:0] nt = tag[nslot];
    wire        nhit = nt[TB] && (nt[TB-1:0] == nxt_line[15:LI]);
    always @(posedge clk) begin
        d_s <= {d_s[1:0], d_tgl};
        fl_s <= {fl_s[1:0], flush_tgl};
        ack <= 1'b0;
        q <= lines[{slot, a_q[3:2]}];
        if (ms != M_IDLE) stall_c <= stall_c + 32'd1;
        // a line arrives
        if (d_s[2] != d_s[1]) begin
            busy <= 1'b0;
            tag[busy_line[LI-1:0]] <= {1'b1, busy_line[15:LI]};
        end
        if (fl_s[2] != fl_s[1]) begin flushing <= 1'b1; fl_i <= 0; end
        if (flushing) begin
            tag[fl_i[LI-1:0]] <= 0;
            fl_i <= fl_i + 1'b1;
            if (fl_i == (1 << LI) - 1) flushing <= 1'b0;
        end
        if (rst) begin ms <= M_IDLE; busy <= 1'b0; pf_pending <= 1'b0; end
        else case (ms)
        M_IDLE: begin
            if (req && !flushing) begin a_q <= addr; ms <= M_TAG; end
            else if (pf_pending && !busy && !flushing) begin
                pf_pending <= 1'b0;
                nxt_line <= a_q[19:4] + 16'd1;
                ms <= M_PF;
            end
        end
        M_TAG: ms <= M_RD0;                          // the tag and the data of a_q are read now
        M_RD0: begin
            if (hit) ms <= M_RD1;
            else if (!busy && !flushing) begin
                f_line <= line; busy_line <= line; f_tgl <= ~f_tgl; busy <= 1'b1;
                miss_c <= miss_c + 32'd1;
                ms <= M_FWAIT;
            end
        end
        M_FWAIT: if (!busy) ms <= M_TAG;
        M_RD1: begin
            byte_o <= q[a_q[1:0] * 8 +: 8];
            ack <= 1'b1;
            pf_pending <= 1'b1;
            ms <= M_IDLE;
        end
        M_PF: begin                                  // the next line: fetch it when the cache lacks it
            if (!nhit && !busy) begin
                f_line <= nxt_line; busy_line <= nxt_line; f_tgl <= ~f_tgl; busy <= 1'b1;
            end
            ms <= M_IDLE;
        end
        default: ms <= M_IDLE;
        endcase
    end
endmodule
