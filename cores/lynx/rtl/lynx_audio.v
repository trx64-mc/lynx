// SPDX-License-Identifier: GPL-3.0-or-later
// The Lynx's sound to the host's 48 kHz, with no lock between the machine's clock and the host's.
// sound.vhd puts out two signed 16 bit samples that change every 4th clock of the 64 MHz machine clock (16 MHz, four voices summed).
// Machine clock: the mean over each interval of 1333.33 clocks (a counter adds 3 a clock and wraps at 4000: 48 kHz of machine time, so the square waves of
// the voices are not folded back as a plain pick would); the last two means m_prev, m_cur. The signal the host takes is the straight line between them,
// at the fraction of the interval that has gone by when the host asks: continuous in machine time (at the end of an interval the line has reached m_cur,
// where the next one starts), delayed by one interval. The host's `sample_en` (48 kHz of host time) crosses as a toggle; one tick after the machine has
// worked out the value for it, the host side takes that value (it stood still for a whole period of the host). So a host sample is never a repeat or a
// skip of a machine sample but a point of a continuous line: two host samples differ by about one step of the tone, whatever the two clocks do against
// each other. INTERP = 0 holds m_prev instead (the control of the bench: a skip then shows as a jump of two steps).
// Output 24 bit signed: the 16 bit pair shifted left by 8. Written for this core.
`timescale 1ns / 1ps
module lynx_audio #(
    parameter integer INTERP = 1
) (
    input  wire               clk,                  // machine clock
    input  wire               rst,
    input  wire signed [15:0] in_l,
    input  wire signed [15:0] in_r,
    input  wire               run,
    input  wire               mclk,
    input  wire               mclk_rst,
    input  wire               sample_en,            // one mclk clock, 48 kHz
    output reg  signed [23:0] out_l = 24'sd0,
    output reg  signed [23:0] out_r = 24'sd0,
    output reg  [15:0]        ticks = 16'd0         // host ticks seen by the machine side (a statistic for the app)
);
    // ---------------------------------------------------------------- machine clock: the mean of an interval
    reg [11:0]  ph = 12'd0;
    reg signed [28:0] sl = 29'sd0, sr = 29'sd0, fl = 29'sd0, fr = 29'sd0;
    wire [12:0] ph_n = {1'b0, ph} + 13'd3;
    reg         fin = 1'b0, fin1 = 1'b0, fin2 = 1'b0;
    always @(posedge clk) begin
        fin <= 1'b0;
        if (rst || !run) begin ph <= 12'd0; sl <= 29'sd0; sr <= 29'sd0; end
        else begin
            sl <= sl + in_l; sr <= sr + in_r;
            if (ph_n >= 13'd4000) begin
                ph <= ph_n[11:0] - 12'd4000;
                fl <= sl + in_l; fr <= sr + in_r; fin <= 1'b1;
                sl <= 29'sd0; sr <= 29'sd0;
            end else ph <= ph_n[11:0];
        end
    end
    // the mean = sum / n with n 1333 or 1334: sum * 49 >> 16 is within 0.4 % of 1/1333.33 (a constant gain); one multiplier a side, two clocks
    reg signed [36:0] pl = 37'sd0, pr = 37'sd0;
    reg signed [15:0] m_prev_l = 16'sd0, m_prev_r = 16'sd0, m_cur_l = 16'sd0, m_cur_r = 16'sd0;
    always @(posedge clk) begin
        fin1 <= fin; fin2 <= fin1;
        if (fin) begin pl <= fl * 49; pr <= fr * 49; end
        if (fin1) begin
            m_prev_l <= m_cur_l; m_prev_r <= m_cur_r;
            m_cur_l <= pl[31:16]; m_cur_r <= pr[31:16];
        end
    end
    // ---------------------------------------------------------------- the host's tick, crossed as a toggle
    reg         tk_tgl = 1'b0;
    (* ASYNC_REG = "TRUE" *) reg [2:0] tk_s = 3'd0;
    wire        tick = tk_s[2] ^ tk_s[1];
    always @(posedge mclk) if (sample_en) tk_tgl <= ~tk_tgl;
    // the value for the tick: mp + (mc - mp) * ph / 4000, from the pair and the phase of the clock the tick was seen in
    reg signed [15:0] mpl = 16'sd0, mpr = 16'sd0;
    reg signed [16:0] dl = 17'sd0, dr = 17'sd0;
    // the pair of means changes two clocks after the phase has wrapped: until then the phase counts on from 4000 (the line goes on past m_cur), so the
    // line is continuous there too
    wire [12:0] ph_s = {1'b0, ph} + ((fin | fin1) ? 13'd4000 : 13'd0);
    reg [12:0]  pf = 13'd0;                         // ph / 4000 in 4096ths (ph * 1049 >> 10)
    reg [2:0]   st = 3'd0;
    reg signed [31:0] ml = 32'sd0, mr = 32'sd0;
    reg signed [15:0] res_l = 16'sd0, res_r = 16'sd0;
    wire signed [13:0] pfs = {1'b0, pf};
    always @(posedge clk) begin
        tk_s <= {tk_s[1:0], tk_tgl};
        st <= {st[1:0], 1'b0};
        if (tick) begin
            mpl <= m_prev_l; mpr <= m_prev_r;
            dl <= m_cur_l - m_prev_l; dr <= m_cur_r - m_prev_r;
            pf <= INTERP ? (((ph_s * 24'd1049) >> 10) & 24'h1FFF) : 13'd0;
            st[0] <= 1'b1;
            ticks <= ticks + 16'd1;
        end
        if (st[0]) begin ml <= dl * pfs; mr <= dr * pfs; end
        if (st[1]) begin res_l <= mpl + ml[27:12]; res_r <= mpr + mr[27:12]; end
    end
    // ---------------------------------------------------------------- mclk: the value worked out for the last tick, taken at this one
    always @(posedge mclk) begin
        if (mclk_rst) begin out_l <= 24'sd0; out_r <= 24'sd0; end
        else if (sample_en) begin
            out_l <= {res_l, 8'd0};
            out_r <= {res_r, 8'd0};
        end
    end
endmodule
