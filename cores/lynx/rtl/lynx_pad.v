// SPDX-License-Identifier: GPL-3.0-or-later
// The Lynx's nine buttons: the app's USB pad (lynx_cregs PAD, written by the app on every report) OR-ed with the C64's own hardware as the
// fallback: a joystick in either port gives the cross and A (fire), key Space = B, F1 = Option 1, F3 = Option 2, key P = Pause.
// The keys are the matrix, keys[col*8 + row] = 1 while the key is down (F1 4, F3 5, P 41, Space 60: as MultiCore's nes_pad.v and our gba_pad.v).
// The turn of the cross with the picture (the source core's top does it the same: orientation 1 = picture turned clockwise, so the game's up is
// the player's right) is done here: `rot` 0 none, 1 clockwise, 2 counter-clockwise. Written for this core.
`timescale 1ns / 1ps
module lynx_pad (
    input  wire        clk,                     // the machine clock
    input  wire [4:0]  joy1,                    // up, down, left, right, fire (1 = pressed)
    input  wire [4:0]  joy2,
    input  wire [63:0] keys,
    input  wire [8:0]  app,                     // b0 up, b1 down, b2 left, b3 right, b4 A, b5 B, b6 Option 1, b7 Option 2, b8 Pause
    input  wire [1:0]  rot,
    output wire        up,
    output wire        down,
    output wire        left,
    output wire        right,
    output wire        a,
    output wire        b,
    output wire        opt1,
    output wire        opt2,
    output wire        pause
);
    localparam integer K_F1 = 4, K_F3 = 5, K_P = 41, K_SPACE = 60;
    wire [4:0] j = joy1 | joy2;
    wire [8:0] raw = app | {keys[K_P], keys[K_F3], keys[K_F1], keys[K_SPACE], j[4], j[3], j[2], j[1], j[0]};
    (* ASYNC_REG = "TRUE" *) reg [8:0] s1 = 9'd0, s2 = 9'd0;
    (* ASYNC_REG = "TRUE" *) reg [1:0] r1 = 2'd0, r2 = 2'd0;
    always @(posedge clk) begin
        s1 <= raw; s2 <= s1;
        r1 <= rot; r2 <= r1;
    end
    wire pu = s2[0], pd = s2[1], pl = s2[2], pr = s2[3];
    // the player's up, down, left, right to the game's: rot 1 (picture clockwise): game up = player right, game down = player left, game left = up, game right = down
    //                                                    rot 2 (picture counter-clockwise): game up = player left, game down = player right, game left = down, game right = up
    assign up    = r2 == 2'd1 ? pr : r2 == 2'd2 ? pl : pu;
    assign down  = r2 == 2'd1 ? pl : r2 == 2'd2 ? pr : pd;
    assign left  = r2 == 2'd1 ? pu : r2 == 2'd2 ? pd : pl;
    assign right = r2 == 2'd1 ? pd : r2 == 2'd2 ? pu : pr;
    assign a = s2[4];
    assign b = s2[5];
    assign opt1 = s2[6];
    assign opt2 = s2[7];
    assign pause = s2[8];
endmodule
