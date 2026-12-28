// SPDX-License-Identifier: GPL-3.0-or-later
// The Lynx's picture for the host's frame writer. The machine writes pixels (display_dma.vhd: address y * 160 + x, 12 bit RRRRGGGGBBBB, line after
// line, the last pixel of a frame is address 16319), at a frame rate of 50 to 79 Hz that the games change. Two RAMs of 16384 x 12 take them in turn:
// when pixel 16319 is written the frame is complete, the RAMs swap and the scanner reads the finished one into a raster for lynx_pixw (the frame
// writer of the kit's example, COLS = LINES = 160) while the machine already writes the next frame into the other RAM. So the frame writer sees whole
// frames only, at the rate of the machine, and the host's pixel layer shows the newest finished buffer of the ring at its own rate (no tearing).
// The raster is a 160 x 160 canvas, the square that holds the picture in either orientation (desc.toml [video] is fixed):
//   rot 0: the 160 x 102 picture on canvas lines 0..101;
//   rot 1: turned clockwise 90 degrees: 102 x 160, canvas columns 0..101 (the picture's top is on the right: the game's up is the player's right);
//   rot 2: turned counter-clockwise: the picture's top is on the left.
// The picture is at the top left, so the app cuts the host's layer to it (app/lib/lynx_view.cc). Outside the picture: black. RGB565 from 12 bit: the high bits repeated. One dot is four clocks (address, RAM, data); a row is 200 dots (160 + 40 of
// blank), a frame 160 rows and four blank rows: about 2 ms of the machine's 13 to 20.
// `rot` is quasi static (cpu_clk register, two flip-flops here); the frame in the scanner uses the value at its start. Written for this core.
`timescale 1ns / 1ps
module lynx_frame (
    input  wire        clk,                         // the machine clock
    input  wire        rst,
    input  wire        pix_we,
    input  wire [13:0] pix_addr,
    input  wire [11:0] pix_data,
    input  wire [1:0]  rot,
    output reg         dotst = 1'b0,
    output reg  [15:0] rgb565 = 16'd0,
    output reg         hblank = 1'b1,
    output reg         vblank = 1'b1,
    output reg  [31:0] frames = 32'd0,              // frames completed by the machine
    output reg  [15:0] lost = 16'd0                 // frames the scanner could not take (it was still busy)
);
    (* ram_style = "block" *) reg [11:0] ram0 [0:16383];
    (* ram_style = "block" *) reg [11:0] ram1 [0:16383];
    reg         wsel = 1'b0;                        // the RAM the machine writes
    reg         ssel = 1'b0;                        // the RAM the scanner reads
    reg         start = 1'b0;
    reg [1:0]   rot_s1 = 2'd0, rot_s2 = 2'd0;
    always @(posedge clk) begin
        rot_s1 <= rot; rot_s2 <= rot_s1;
        if (pix_we) begin
            if (wsel) ram1[pix_addr] <= pix_data; else ram0[pix_addr] <= pix_data;
        end
    end
    // the scanner
    reg         busy = 1'b0;
    reg [1:0]   srot = 2'd0;
    reg [7:0]   dx = 8'd0;                          // dot 0..199 of the row
    reg [7:0]   ry = 8'd0;                          // canvas row 0..163
    reg [1:0]   ph = 2'd0;
    reg [13:0]  ra = 14'd0;
    reg         ink = 1'b0;                         // the pixel is in the picture
    reg [11:0]  q0, q1;
    reg [7:0]   sx, sy;                             // the source pixel
    reg         in_pic;
    always @(posedge clk) begin
        dotst <= 1'b0;
        if (rst) begin busy <= 1'b0; wsel <= 1'b0; vblank <= 1'b1; hblank <= 1'b1; end
        else begin
            if (pix_we && pix_addr == 14'd16319) begin
                frames <= frames + 32'd1;
                if (busy) lost <= lost + 16'd1;
                else begin ssel <= wsel; wsel <= ~wsel; start <= 1'b1; end
            end
            if (start && !busy) begin
                busy <= 1'b1; start <= 1'b0; srot <= rot_s2; dx <= 8'd0; ry <= 8'd0; ph <= 2'd0; vblank <= 1'b0; hblank <= 1'b1;
            end
            if (busy) begin
                ph <= ph + 2'd1;
                case (ph)
                2'd0: begin                          // which source pixel, and is it in the picture
                    case (srot)
                    2'd1: begin sx <= ry; sy <= 8'd101 - dx; in_pic = (dx < 8'd102); end
                    2'd2: begin sx <= 8'd159 - ry; sy <= dx; in_pic = (dx < 8'd102); end
                    default: begin sx <= dx; sy <= ry; in_pic = (ry < 8'd102) && (dx < 8'd160); end
                    endcase
                    ink <= in_pic && (ry < 8'd160);
                end
                2'd1: ra <= {sy[6:0], 7'd0} + {2'd0, sy[6:0], 5'd0} + {6'd0, sx};   // y * 128 + y * 32 + x = y * 160 + x
                2'd2: begin q0 <= ram0[ra]; q1 <= ram1[ra]; end
                2'd3: begin
                    dotst <= 1'b1;
                    hblank <= (dx >= 8'd160);
                    vblank <= (ry >= 8'd160);
                    rgb565 <= !ink ? 16'd0 : ssel ? {q1[11:8], q1[11], q1[7:4], q1[7:6], q1[3:0], q1[3]} : {q0[11:8], q0[11], q0[7:4], q0[7:6], q0[3:0], q0[3]};
                    if (dx == 8'd199) begin
                        dx <= 8'd0;
                        if (ry == 8'd163) busy <= 1'b0;
                        else ry <= ry + 8'd1;
                    end else dx <= dx + 8'd1;
                end
                endcase
            end
        end
    end
endmodule
