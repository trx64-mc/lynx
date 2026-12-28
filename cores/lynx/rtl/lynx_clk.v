// SPDX-License-Identifier: GPL-3.0-or-later
// The machine clock of the Lynx core: 64 MHz from cpu_clk (100 MHz) in the free fifth MMCM of the XC7A50T (the host uses four). VCO 100 MHz x 8 = 800 MHz,
// CLKOUT0 = 800 / 12.5 = 64.000 MHz exactly: the source core's clock (lynxTop.vhd takes every fourth clock as the 16 MHz master clock).
// No phase relation to cpu_clk is needed: every crossing is synchronised (cores/lynx/lynx.xdc makes the clock asynchronous to all others).
// Written for this core.
`timescale 1ns / 1ps
module lynx_clk (
    input  wire cpu_clk,
    input  wire rst,                            // resets the MMCM (asynchronous)
    output wire clk64,
    output wire locked
);
    wire fb, clk0;
    MMCME2_ADV #(
        .BANDWIDTH("OPTIMIZED"),
        .COMPENSATION("INTERNAL"),
        .CLKIN1_PERIOD(10.000),
        .DIVCLK_DIVIDE(1),
        .CLKFBOUT_MULT_F(8.000),
        .CLKFBOUT_PHASE(0.000),
        .CLKOUT0_DIVIDE_F(12.500),
        .CLKOUT0_PHASE(0.000),
        .CLKOUT0_DUTY_CYCLE(0.500),
        .STARTUP_WAIT("FALSE")
    ) lynx_mmcm (
        .CLKIN1(cpu_clk), .CLKIN2(1'b0), .CLKINSEL(1'b1),
        .CLKFBIN(fb), .CLKFBOUT(fb), .CLKFBOUTB(),
        .CLKOUT0(clk0), .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(),
        .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .DADDR(7'd0), .DCLK(1'b0), .DEN(1'b0), .DI(16'd0), .DWE(1'b0), .DO(), .DRDY(),
        .PSCLK(1'b0), .PSEN(1'b0), .PSINCDEC(1'b0), .PSDONE(),
        .LOCKED(locked), .CLKINSTOPPED(), .CLKFBSTOPPED(), .PWRDWN(1'b0), .RST(rst)
    );
    BUFG bufg (.I(clk0), .O(clk64));
endmodule
