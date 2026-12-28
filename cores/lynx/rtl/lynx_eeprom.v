// SPDX-License-Identifier: GPL-3.0-or-later
// The EEPROM of a Lynx cartridge (a 93C46 / 56 / 66 / 76 / 86 microwire chip; the source core has none). Written here from the chips' data
// sheets and from how the Lynx wires them, as the emulators of the machine (Handy, Mednafen) agree: the chip's clock is bit 1 of the cartridge
// address counter, its chip select bit 7 of it (`cnt` = cart.vhd's cartCnt), its data in is IODAT bit 4 while IODIR bit 4 is an output, its data
// out is read at IODAT bit 4 while IODIR bit 4 is an input.
// A command is a start bit 1, two opcode bits and the address, clocked in on rising clock edges while the chip select is high:
//   10 read (answer: a 0, then the word, most significant bit first), 01 write (the data follows), 11 erase,
//   00 + address bits 11 = write enable, 00 = write disable (power-up). Write all / erase all are not built (the emulators ignore them).
// Address bits as clocked, 8 bit organisation: 93C46 7, 56 and 66 9, 76 and 86 11; one less in the 16 bit organisation. The bytes valid: 128, 256,
// 512, 1024, 2048 (halved in the word organisation: the same bytes, words of two). A word is stored low byte first, as the save files of the
// emulators hold it. A write or erase keeps the data out low (busy) for 4096 machine clocks, then high (ready): what a game polls with the chip
// select high and the data pin an input. The contents live in a dual-port block RAM of 2048 bytes: port B here, port A in the app's window.
// `dirty` counts completed writes and erases (the app saves the file when it moves).
`timescale 1ns / 1ps
module lynx_eeprom (
    input  wire        clk,                         // the machine clock
    input  wire        rst,
    input  wire [2:0]  etype,                       // 0 none, 1..5 = 93C46, 56, 66, 76, 86
    input  wire        org8,                        // 1: 8 bit organisation
    input  wire [10:0] cnt,
    input  wire [7:0]  iodir,
    input  wire [7:0]  iodat,
    output wire        dout,
    output wire        present,
    output reg  [15:0] dirty = 16'd0,
    output reg  [10:0] ra = 11'd0,                  // RAM port B
    output reg         rwe = 1'b0,
    output reg  [7:0]  rwd = 8'd0,
    input  wire [7:0]  rq
);
    assign present = etype >= 3'd1 && etype <= 3'd5;
    reg [3:0]  abits;                               // address bits clocked in the 8 bit organisation
    reg [10:0] amask;                               // valid byte addresses
    always @* case (etype)
        3'd1: begin abits = 4'd7;  amask = 11'h07F; end
        3'd2: begin abits = 4'd9;  amask = 11'h0FF; end
        3'd3: begin abits = 4'd9;  amask = 11'h1FF; end
        3'd4: begin abits = 4'd11; amask = 11'h3FF; end
        default: begin abits = 4'd11; amask = 11'h7FF; end
    endcase
    wire [3:0]  ab = org8 ? abits : abits - 4'd1;
    wire [10:0] wmask = org8 ? amask : {1'b0, amask[10:1]};     // valid word / byte addresses
    reg         clk_q = 1'b0;
    wire        edge_r = cnt[1] & ~clk_q;
    wire        cs = cnt[7];
    wire        di = iodir[4] ? iodat[4] : 1'b0;
    localparam S_NONE = 3'd0, S_CMD = 3'd1, S_DATA = 3'd2, S_READ = 3'd3, S_DONE = 3'd4;
    reg [2:0]   st = S_NONE;
    reg [4:0]   nb = 5'd0;                          // bits still to come
    reg [12:0]  sh = 13'd0;                         // opcode and address, as clocked
    reg [15:0]  dsh = 16'd0;                        // the data being written
    reg [10:0]  ad = 11'd0;
    reg         wen = 1'b0;
    reg [15:0]  rdw = 16'd0;
    reg [4:0]   rdn = 5'd0;
    reg         d_q = 1'b0;
    reg [12:0]  busy = 13'd0;
    // the RAM sequencer: a read gets one or two bytes, a write puts one or two
    reg [3:0]   ps = 4'd0;
    reg         p_wr = 1'b0;
    reg [15:0]  p_d = 16'd0;
    reg [10:0]  p_a = 11'd0;
    reg [12:0]  nsh;
    reg [1:0]   op;
    always @(posedge clk) begin
        clk_q <= cnt[1];
        rwe <= 1'b0;
        if (busy != 13'd0) busy <= busy - 13'd1;
        // sequencer: ps 0 idle. Write: 1 = first byte, 2 = second byte. Read: 1 = address, 3 = second address, 4 = first byte in, 5 = second byte in
        case (ps)
        4'd1: begin
            ra <= org8 ? p_a : {p_a[9:0], 1'b0};
            if (p_wr) begin rwd <= p_d[7:0]; rwe <= 1'b1; ps <= org8 ? 4'd0 : 4'd2; end
            else ps <= 4'd3;
        end
        4'd2: begin ra <= {p_a[9:0], 1'b1}; rwd <= p_d[15:8]; rwe <= 1'b1; ps <= 4'd0; end
        4'd3: begin ra <= {p_a[9:0], 1'b1}; ps <= 4'd4; end
        4'd4: begin rdw[7:0] <= rq; rdw[15:8] <= 8'd0; ps <= org8 ? 4'd0 : 4'd5; end
        4'd5: begin rdw[15:8] <= rq; ps <= 4'd0; end
        default: ps <= 4'd0;
        endcase
        if (rst || !present) begin
            st <= S_NONE; wen <= 1'b0; busy <= 13'd0; ps <= 4'd0; d_q <= 1'b0;
        end else if (edge_r) begin
            d_q <= 1'b0;
            if (st == S_READ) begin
                d_q <= rdw[rdn[3:0]];
                if (rdn != 5'd0) rdn <= rdn - 5'd1;
            end
            if (!cs) st <= S_NONE;
            else case (st)
            S_NONE: if (di) begin st <= S_CMD; nb <= {1'b0, ab} + 5'd2; sh <= 13'd0; end
            S_CMD: begin
                nsh = {sh[11:0], di};
                sh <= nsh;
                nb <= nb - 5'd1;
                if (nb == 5'd1) begin                           // the last bit of the command
                    op = nsh[ab +: 2];
                    ad <= nsh[10:0] & wmask;
                    st <= S_NONE;
                    case (op)
                    2'b10: begin                                // read
                        p_a <= nsh[10:0] & wmask; p_wr <= 1'b0; ps <= 4'd1;
                        rdn <= org8 ? 5'd7 : 5'd15; st <= S_READ;
                    end
                    2'b01: begin st <= S_DATA; nb <= org8 ? 5'd8 : 5'd16; dsh <= 16'd0; end
                    2'b11: if (wen) begin                       // erase: the word to 1s
                        p_a <= nsh[10:0] & wmask; p_wr <= 1'b1; p_d <= 16'hFFFF; ps <= 4'd1;
                        busy <= 13'd4095; dirty <= dirty + 16'd1; st <= S_DONE;
                    end
                    default: begin                              // 00: the two top address bits say which
                        if (nsh[ab-1 -: 2] == 2'b11) wen <= 1'b1;
                        else if (nsh[ab-1 -: 2] == 2'b00) wen <= 1'b0;
                    end
                    endcase
                end
            end
            S_DATA: begin
                dsh <= {dsh[14:0], di};
                nb <= nb - 5'd1;
                if (nb == 5'd1) begin
                    if (wen) begin
                        p_a <= ad; p_wr <= 1'b1;
                        p_d <= org8 ? {8'd0, dsh[6:0], di} : {dsh[14:0], di};
                        ps <= 4'd1; busy <= 13'd4095; dirty <= dirty + 16'd1;
                    end
                    st <= S_DONE;
                end
            end
            default: ;
            endcase
        end
    end
    assign dout = (st == S_READ) ? d_q : (!iodir[4] && cs ? (busy == 13'd0) : 1'b1);
endmodule
