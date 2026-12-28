// SPDX-License-Identifier: GPL-3.0-or-later
// Bench of the picture path: lynx_frame (machine pixels -> raster) into lynx_pixw (the frame writer) into a model of the host's DDR2 port.
// A frame of known pixels goes in at the machine's side three times, and the machine's rate changes (a frame every 13 ms, then every 20 ms,
// then two frames close together: the second is lost when the scanner is busy, which is counted). The buffers of the ring are dumped.
`timescale 1ns / 1ps
module tb_frame;
    reg clk = 0, ui_clk = 0;
    always #7.8125 clk = ~clk;
    always #6.6667 ui_clk = ~ui_clk;
    reg rst = 1, ui_rst = 1;
    reg we = 0; reg [13:0] addr = 0; reg [11:0] data = 0;
    reg [1:0] rot = 0;
    integer rotv;
    wire dotst, hblank, vblank; wire [15:0] rgb; wire [31:0] frames; wire [15:0] lost;
    lynx_frame fr (.clk(clk), .rst(rst), .pix_we(we), .pix_addr(addr), .pix_data(data), .rot(rot),
                   .dotst(dotst), .rgb565(rgb), .hblank(hblank), .vblank(vblank), .frames(frames), .lost(lost));
    wire [7:0] latest, seq; wire [15:0] over;
    wire [26:0] e_addr; wire [2:0] e_cmd; wire e_en; wire [127:0] e_wdf; wire [15:0] e_mask; wire e_wren;
    lynx_pixw #(.COLS(160), .LINES(160)) pw (.sys_clk(clk), .sys_rst(rst), .dotst(dotst), .rgb565(rgb), .hblank(hblank), .vblank(vblank),
        .quiet(), .frame_tgl(), .latest(latest), .seq(seq), .overruns(over), .lines_out(), .e_acc(), .ui_dbg(),
        .fb_base(32'h01C00000), .fb_stride(32'h00100000),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(1'b1),
        .e_wdf_data(e_wdf), .e_wdf_mask(e_mask), .e_wdf_wren(e_wren));
    // the DDR2 model: 16-bit units from the byte address 0x01C00000, four buffers of 0x100000 bytes
    reg [15:0] mem [0:(4 * 512 * 1024) - 1];
    integer k;
    always @(posedge ui_clk) if (e_en && e_cmd == 3'b000) begin
        for (k = 0; k < 8; k = k + 1) mem[e_addr - 27'h0E00000 + k] <= e_wdf[k * 16 +: 16];
    end
    function [11:0] pixel(input [13:0] a, input integer variant);
        pixel = (a * 7 + variant * 1237 + (a / 160) * 31) & 12'hFFF;
    endfunction
    integer x, y, f, b, n, fd;
    task send_frame(input integer variant);
        begin
            for (y = 0; y < 102; y = y + 1)
                for (x = 0; x < 160; x = x + 1) begin
                    @(posedge clk); we <= 1; addr <= y * 160 + x; data <= pixel(y * 160 + x, variant);
                    repeat (3) begin @(posedge clk); we <= 0; end
                end
            @(posedge clk); we <= 0;
        end
    endtask
    task dump(input [1:0] bufn, input [255:0] name);
        begin
            fd = $fopen(name, "w");
            for (n = 0; n < 25600; n = n + 1) $fdisplay(fd, "%0d", mem[bufn * 524288 + n]);
            $fclose(fd);
        end
    endtask
    initial begin
        for (n = 0; n < 4 * 524288; n = n + 1) mem[n] = 16'hDEAD;
        if (!$value$plusargs("rot=%d", rotv)) rotv = 0;
        rot = rotv;
        repeat (10) @(posedge clk);
        rst = 0; ui_rst = 0;
        repeat (10) @(posedge clk);
        send_frame(1);
        repeat (400000) @(posedge clk);                 // the scanner and the writer finish (the machine's blank time)
        $display("after frame 1: latest %h seq %0d overruns %0d lost %0d frames %0d", latest, seq, over, lost, frames);
        dump(latest[1:0], "buf_a.txt");
        send_frame(2);
        repeat (400000) @(posedge clk);
        $display("after frame 2: latest %h seq %0d overruns %0d lost %0d frames %0d", latest, seq, over, lost, frames);
        dump(latest[1:0], "buf_b.txt");
        // two frames close together: the second comes while the scanner reads the first
        send_frame(3);
        repeat (2000) @(posedge clk);
        send_frame(4);
        repeat (400000) @(posedge clk);
        $display("after frames 3 and 4: latest %h seq %0d overruns %0d lost %0d frames %0d", latest, seq, over, lost, frames);
        dump(latest[1:0], "buf_c.txt");
        $finish;
    end
endmodule
