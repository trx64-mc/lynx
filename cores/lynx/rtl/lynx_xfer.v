// SPDX-License-Identifier: GPL-3.0-or-later
// One word from one clock to another (made for the Exelvision core, T353, core guide "A clock of the core's own"; copied here as lynx_xfer, only the name changed): a toggle with the data held until the other side has taken it.
//   a side: `put` for one clock with `a_data`; `a_busy` is up from the put until the answering toggle has come back; `a_done` is one clock when it has.
//           A put while busy is ignored (the register block never puts while a word is on its way: one access at a time, its ack waits for a_done).
//   b side: `b_valid` is one clock with `b_data` when the word has crossed. The data register is not touched between the put and the done.
// Both clocks may be any frequency; the two flops of each direction are the only crossing of the toggles. The data is read on b two clocks after the
// toggle, long after it has settled.
`timescale 1ns / 1ps
module lynx_xfer #(
    parameter integer W = 8
) (
    input  wire         a_clk,
    input  wire         a_rst,
    input  wire         a_put,
    input  wire [W-1:0] a_data,
    output wire         a_busy,
    output reg          a_done = 1'b0,
    input  wire         b_clk,
    output reg          b_valid = 1'b0,
    output reg  [W-1:0] b_data = {W{1'b0}}
);
    reg [W-1:0] d = {W{1'b0}};
    reg         tgl = 1'b0;
    (* ASYNC_REG = "TRUE" *) reg [1:0] ack_s = 2'b00;
    reg         ack_q = 1'b0;
    wire        ack_t;
    assign a_busy = (tgl != ack_q);
    always @(posedge a_clk) begin
        ack_s <= {ack_s[0], ack_t};
        a_done <= 1'b0;
        if (a_rst) begin
            ack_q <= ack_s[1]; tgl <= ack_s[1];
        end else begin
            if (ack_s[1] != ack_q) begin ack_q <= ack_s[1]; a_done <= 1'b1; end
            if (a_put && !a_busy) begin d <= a_data; tgl <= ~tgl; end
        end
    end
    (* ASYNC_REG = "TRUE" *) reg [1:0] t_s = 2'b00;
    reg         t_q = 1'b0, ack_r = 1'b0;
    assign ack_t = ack_r;
    always @(posedge b_clk) begin
        t_s <= {t_s[0], tgl};
        b_valid <= 1'b0;
        if (t_s[1] != t_q) begin
            t_q <= t_s[1]; ack_r <= t_s[1]; b_data <= d; b_valid <= 1'b1;
        end
    end
endmodule
