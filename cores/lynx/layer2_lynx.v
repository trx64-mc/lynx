// SPDX-License-Identifier: GPL-3.0-or-later
// Made from the example core's file (cores/example/layer2_example.v). Owned by this core, yours to change; it is not part of the host contract.
//
// The Atari Lynx core. The machine is the VHDL of MiSTer's AtariLynx core (rtl/mister/, through rtl/lynx_wrap.vhd) on its own 64 MHz clock (rtl/lynx_clk.v); the cartridge
// is read from the DDR2 behind a line cache (rtl/lynx_cart.v), its EEPROM is rtl/lynx_eeprom.v; the picture goes through rtl/lynx_frame.v (a whole frame,
// turned as the app says, in a 160 x 160 canvas) and the kit's frame writer (rtl/lynx_pixw.v) into four RGB565 buffers in the DDR2 that the host's pixel layer
// shows on HDMI (the host's A/V port scans out the host's own raster, below); the sound goes to the host's 48 kHz through rtl/lynx_audio.v; the buttons are the
// app's pad word, the C64's joysticks and keys (rtl/lynx_pad.v). The app's window (0x101A0000): the common block rtl/lynx_regs.v (page 0) and the core's own
// registers rtl/lynx_cregs.v (page 1).
// What is the host's contract here: the port list of this module (blocks/host-platform/large-core-host/contract/layer2_ports.txt),
// the register window cw_* at 0x101A0000, the e_* and c_* DDR2 ports, the halt rule below, and the `[video]` rules of the frame buffer
// (core-example's docs/upstream/core-guide.md, "The frame buffer the host reads").
// What this file fixes: a 160 x 160 canvas, which stands in four places that change together: lynx_pixw's COLS and LINES, lynx_regs' PIX_W and GEOM_LINES,
// lynx_frame's raster, app/desc.toml [video] w and h. ID "LYNX", four buffers at 0x01C00000, the cartridge at 0x02000000.
// The large-core build (tools/build_core.sh) renames the module to `layer2`, the module the host top instantiates, and builds host and core flat as one bitstream
// (a large core). What the core does not use sits at the idle value of the host's decoupler: no drive, no IEC, no cartridge port.
// Network, USB and SD are the host's (the app uses them through the base); the way back to the host menu is the ICAP loader of the host top.
`timescale 1ns / 1ps
module layer2_lynx (
    input  wire IEC_ATN_I,
    input  wire IEC_CLOCK_I,
    input  wire IEC_DATA_I,
    input  wire SLOT_DMAn,
    input  wire SLOT_EXROMn,
    input  wire SLOT_GAMEn,
    input  wire SLOT_IRQn,
    input  wire SLOT_NMIn,
    input  wire SLOT_RST_I,
    input  wire adc_bclk,
    input  wire adc_lrck,
    input  wire adc_sdo,
    input  wire ap_gnt,
    input  wire app_cart_force_tgl,
    input  wire app_cart_kill_tgl,
    input  wire app_pause,
    input  wire app_stop,
    input  wire audio_sample_en,
    input  wire c2n_motor_i,
    input  wire c2n_read_i,
    input  wire c2n_sense_i,
    input  wire c2n_write_i,
    input  wire c64_freeze,
    input  wire c64_gclk,
    input  wire c64_halt_req,
    input  wire c64_restore,
    input  wire c_rd_valid,
    input  wire c_rdy,
    input  wire c_wdf_rdy,
    input  wire core_reset_req,
    input  wire cpu_clk,
    input  wire cpu_rst,
    input  wire cw_re,
    input  wire cw_we,
    input  wire dbg_re,
    input  wire dbg_trx_sel,
    input  wire dbg_we,
    input  wire ddr_calib,
    input  wire dma_bus,
    input  wire dma_req_tgl,
    input  wire dma_rom,
    input  wire dma_we,
    input  wire drv_c64_rst_n,
    input  wire drv_c64_stop,
    input  wire drv_done_tgl,
    input  wire drv_io_rd,
    input  wire drv_io_wr,
    input  wire drv_t16,
    input  wire drv_t1k,
    input  wire drv_t4,
    input  wire e_rd_valid,
    input  wire e_rdy,
    input  wire gcr_io_rd,
    input  wire gcr_io_wr,
    input  wire iec_port_off,
    input  wire iec_rst_n_cpu,
    input  wire mclk,
    input  wire mclk_rst,
    input  wire port_req,
    input  wire port_rom,
    input  wire port_we,
    input  wire pp_grant,
    input  wire pp_ready,
    input  wire px_ev_flip,
    input  wire px_ev_vsync,
    input  wire reu_cmd_ready,
    input  wire reu_rdata_valid,
    input  wire sid2x_clk,
    input  wire sidcv_we,
    input  wire smp_en,
    input  wire smp_f_done_tgl,
    input  wire snp_rack,
    input  wire snp_req,
    input  wire snp_rwn,
    input  wire stop_tgl,
    input  wire sys_clk,
    input  wire sys_rst,
    input  wire turbo_upd,
    input  wire ui_clk,
    input  wire ui_rst,
    input  wire [11:0] sidcv_addr,
    input  wire [127:0] c_rd_data,
    input  wire [127:0] drv_done_rdata,
    input  wire [15:0] dma_addr,
    input  wire [15:0] port_addr,
    input  wire [15:0] reu_rdata,
    input  wire [15:0] sid_base,
    input  wire [15:0] sid_mask,
    input  wire [16:0] cw_addr,
    input  wire [1:0] drv_halt_s,
    input  wire [1:0] mc_halt_s,
    input  wire [1:0] sid_res,
    input  wire [1:0] sid_waves,
    input  wire [1:0] vmode_sys,
    input  wire [23:0] dbg_addr,
    input  wire [23:0] drv_io_addr,
    input  wire [23:0] gcr_io_addr,
    input  wire [25:0] snp_addr,
    input  wire [2:0] sid_split,
    input  wire [31:0] dbg_wdata,
    input  wire [31:0] host_caps,
    input  wire [31:0] sid_gains,
    input  wire [31:0] sid_gains2,
    input  wire [31:0] smp_f_data,
    input  wire [31:0] snp_rdata,
    input  wire [31:0] snp_wdata,
    input  wire [31:0] usr_access,
    input  wire [3:0] paddle_cmp_i,
    input  wire [3:0] reu_s2,
    input  wire [3:0] sid_digi,
    input  wire [3:0] snp_be,
    input  wire [4:0] c64_joy1,
    input  wire [4:0] c64_joy2,
    input  wire [4:0] machine_ctl,
    input  wire [4:0] sid_lv_addr,
    input  wire [5:0] app_s2,
    input  wire [63:0] c64_keys,
    input  wire [63:0] ddr_cal,
    input  wire [7:0] SLOT_DATA,
    input  wire [7:0] bus_m_s2,
    input  wire [7:0] cart_type_s2,
    input  wire [7:0] cw_wdata,
    input  wire [7:0] dma_wdata,
    input  wire [7:0] drv_io_wdata,
    input  wire [7:0] gcr_io_wdata,
    input  wire [7:0] port_wdata,
    input  wire [7:0] px_rdata,
    input  wire [7:0] sidcv_wdata,
    input  wire [7:0] snp_dack_tag,
    input  wire [7:0] snp_rack_tag,
    input  wire [7:0] snp_tag,
    input  wire [7:0] turbo_en,
    input  wire [7:0] turbo_prefer,
    input  wire [9:0] cram_addr,
    output wire IEC_ATN_O,
    output wire IEC_CLOCK_O,
    output wire IEC_DATA_O,
    output wire SLOT_ADDRDIR,
    output wire SLOT_ADDROEn,
    output wire SLOT_BA,
    output wire SLOT_DATADIR,
    output wire SLOT_DATAOEn,
    output wire SLOT_DOTCLK,
    output wire SLOT_IO1n,
    output wire SLOT_IO2n,
    output wire SLOT_PHI2,
    output wire SLOT_ROMHn,
    output wire SLOT_ROMLn,
    output wire ap_req,
    output wire c2n_motor_en,
    output wire c2n_motor_o,
    output wire c2n_read_en,
    output wire c2n_read_o,
    output wire c2n_sense_o,
    output wire c2n_write_en,
    output wire c2n_write_o,
    output wire c64_atn_o,
    output wire c64_ce,
    output wire c64_clk_o,
    output wire c64_data_o,
    output wire c64_halted,
    output wire c_en,
    output wire c_wdf_wren,
    output wire cart_active,
    output wire cw_ack,
    output wire cw_irq,
    output wire d7ff_ev,
    output wire dbg_ev,
    output wire dbg_own,
    output wire dbg_stop,
    output wire dma_done_tgl,
    output wire drv_clk_o,
    output wire drv_data_o,
    output wire drv_io_ack,
    output wire drv_io_nc,
    output wire drv_tgl,
    output wire drv_we,
    output wire e_en,
    output wire e_wdf_wren,
    output wire gate_frz,
    output wire gcr_io_ack,
    output wire gcr_io_nc,
    output wire paddle_adj_en,
    output wire paddle_adj_o,
    output wire paddle_dis_en,
    output wire paddle_dis_o,
    output wire pp_eof,
    output wire pp_req,
    output wire pp_valid,
    output wire px_re,
    output wire px_we,
    output wire reu_cmd_valid,
    output wire reu_cmd_we,
    output wire sid_sock1_n,
    output wire sid_sock2_n,
    output wire sid_sock_addr,
    output wire slot_ahi_t,
    output wire slot_d_t,
    output wire slot_rst_o,
    output wire slot_rw,
    output wire smp_f_tgl,
    output wire trx_j_rvalid,
    output wire win_cram_use,
    output wire win_port_rom,
    output wire win_port_use,
    output wire win_port_we,
    output wire [127:0] c_wdf_data,
    output wire [127:0] e_wdf_data,
    output wire [15:0] ap_addr,
    output wire [15:0] c_wdf_mask,
    output wire [15:0] e_wdf_mask,
    output wire [15:0] reu_wdata,
    output wire [15:0] slot_a,
    output wire [15:0] tx_view,
    output wire [15:0] win_port_addr,
    output wire [1:0] reu_wdata_we,
    output wire [23:0] reu_cmd_addr,
    output wire [255:0] drive_dbg,
    output wire [25:0] drv_addr,
    output wire [26:0] c_addr,
    output wire [26:0] e_addr,
    output wire [26:0] smp_f_addr,
    output wire [2:0] c_cmd,
    output wire [2:0] drive_leds_n,
    output wire [2:0] e_cmd,
    output wire [31:0] drv_wdata,
    output wire [31:0] trx_j_rdata,
    output wire [3:0] cram_rdata,
    output wire [3:0] drv_be,
    output wire [3:0] pix_color,
    output wire [4:0] c64_leds,
    output wire [7:0] ap_wdata,
    output wire [7:0] cw_rdata,
    output wire [7:0] d7ff_data,
    output wire [7:0] dma_rdata_q,
    output wire [7:0] drv_io_rdata,
    output wire [7:0] gcr_io_rdata,
    output wire [7:0] pp_data,
    output wire [7:0] ram_rdata,
    output wire [7:0] sid_lv_data,
    output wire [7:0] slot_d_o,
    output wire [7:0] win_port_wdata,
    output wire [8:0] pix_y,
    output wire [9:0] pix_x,
    output wire [9:0] win_cram_addr,
    output wire signed [23:0] audio_l,
    output wire signed [23:0] audio_r
);

    // ---------------------------------------------------------------- the machine's clock, reset and halt
    // The machine runs on clk64, 64 MHz from the fifth MMCM (rtl/lynx_clk.v), asynchronous to every clock of the host (cores/lynx/lynx.xdc). Its reset is
    // held while the MMCM has not locked, by the app's reset hold (CTRL b0: Reset and Restart Core) and while RUN (lynx_cregs) is 0: the app loads the
    // boot ROM and the cartridge with the machine in reset and sets RUN last.
    // The halt line is the host's rule: c64_halt_req carries the app's stop (host/top.v: c64_halt_req = machine_ctl[3] | (app_stop & app_pause)),
    // so never OR app_pause (a permission, 1 on the board the whole time) or app_stop into it: the machine would be held from power-on.
    wire        clk64, locked;
    lynx_clk clkgen (.cpu_clk(cpu_clk), .rst(cpu_rst), .clk64(clk64), .locked(locked));
    wire [7:0]  ctrl, vmode;
    wire        g_run;
    wire        halt = c64_halt_req | mc_halt_s[1] | machine_ctl[1] | ctrl[1];
    reg         halted_q = 1'b0;
    always @(posedge cpu_clk) halted_q <= halt;
    wire        m_rst_cpu = cpu_rst | ctrl[0] | ~g_run;
    (* ASYNC_REG = "TRUE" *) reg [2:0] rst_s = 3'b111;
    (* ASYNC_REG = "TRUE" *) reg [1:0] halt_s = 2'b11;
    wire        m_rst = rst_s[2];                   // the machine's reset (clk64)
    always @(posedge clk64 or negedge locked) begin
        if (!locked) rst_s <= 3'b111;
        else rst_s <= {rst_s[1:0], m_rst_cpu};
    end
    always @(posedge clk64) halt_s <= {halt_s[0], halted_q};
    assign c64_halted = halted_q;
    assign c64_leds = 5'd0;
    wire [7:0] status = {6'd0, halted_q, ctrl[0] | cpu_rst | ~g_run};

    // ---------------------------------------------------------------- the window the app reads (0x101A0000, app/gateware.toml)
    wire [31:0] fb_base, fb_stride;
    wire [7:0]  fb_latest, fb_seq;
    wire [15:0] fb_over;
    wire [31:0] frames;
    // the register blocks' read port is shared with the JTAG read of the window (rtl/lynx_jrd.v): it reads in clocks the app leaves free,
    // and the ack of its reads is not the app's
    wire        j_re, j_ack, regs_ack;
    wire [16:0] j_addr;
    wire        reg_re = cw_re | j_re;
    wire [16:0] reg_addr = j_re ? j_addr : cw_addr;
    wire [7:0]  regs_rdata, c_rdata;
    lynx_regs #(.ID(32'h584E594C), .GEOM_LINES(16'd160), .PIX_W(16'd160)) regs (     // ID "LYNX", byte 0 first
        .clk(cpu_clk), .we(cw_we), .re(reg_re), .addr(reg_addr), .wdata(cw_wdata), .rdata(regs_rdata), .ack(regs_ack), .irq(cw_irq),
        .build(usr_access), .ddr_cal(ddr_cal), .px_we(px_we), .px_re(px_re), .px_rdata(px_rdata),
        .ev_vsync(px_ev_vsync), .ev_flip(px_ev_flip), .ctrl(ctrl), .vmode(vmode), .status(status), .info(frames),
        .fb_latest(fb_latest), .fb_seq(fb_seq), .fb_over(fb_over), .fb_base(fb_base), .fb_stride(fb_stride)
    );
    wire [1:0]  rot;
    wire [2:0]  eep_type;
    wire        eep_org8;
    wire [19:0] romsize;
    wire [8:0]  pad;
    wire        flush_tgl, x_put, x_busy, x_done, x_hold, x_late, x_valid;
    wire [36:0] x_data, xm_data;
    wire [31:0] cart_misses, cart_stalls;
    wire [15:0] eep_dirty, lost, au_ticks;
    wire [10:0] eb_addr;
    wire        eb_we;
    wire [7:0]  eb_wd, eb_q;
    lynx_cregs cregs (
        .clk(cpu_clk), .we(cw_we), .re(reg_re), .addr(reg_addr), .wdata(cw_wdata), .rdata(c_rdata),
        .run(g_run), .rot(rot), .eep_type(eep_type), .eep_org8(eep_org8), .romsize(romsize), .pad(pad),
        .x_put(x_put), .x_data(x_data), .x_busy(x_busy), .x_done(x_done), .hold(x_hold), .late_ack(x_late), .flush_tgl(flush_tgl),
        .st_misses(cart_misses), .st_stalls(cart_stalls), .st_dirty(eep_dirty), .st_lost(lost), .st_au(au_ticks),
        .mclk64(clk64), .eb_addr(eb_addr), .eb_we(eb_we), .eb_wd(eb_wd), .eb_q(eb_q)
    );
    assign cw_rdata = regs_rdata | c_rdata;
    assign cw_ack = (regs_ack & ~j_ack & ~x_hold) | x_late;
    // trxdbg's `trx <off>` (MultiCore tools/trxdbg.sh): the window over JTAG, read only; out with the host's debug master (features without "jtag")
    lynx_jrd jrd (
        .sys_clk(sys_clk), .dbg_addr(dbg_addr), .dbg_re(dbg_re), .dbg_we(dbg_we), .dbg_wdata(dbg_wdata), .dbg_trx_sel(dbg_trx_sel),
        .j_rdata(trx_j_rdata), .j_rvalid(trx_j_rvalid),
        .cpu_clk(cpu_clk), .cw_re(cw_re), .cw_we(cw_we), .j_re(j_re), .j_addr(j_addr), .rdata(cw_rdata), .j_ack(j_ack)
    );

    // ---------------------------------------------------------------- the machine (clk64)
    // What the app hands over (a BIOS byte, a header word) crosses in a handshake (rtl/lynx_xfer.v): the access is acknowledged when the machine has taken the word
    lynx_xfer #(.W(37)) xfer (.a_clk(cpu_clk), .a_rst(cpu_rst), .a_put(x_put), .a_data(x_data), .a_busy(x_busy), .a_done(x_done),
        .b_clk(clk64), .b_valid(x_valid), .b_data(xm_data));
    wire        rom_wr = x_valid & ~xm_data[36];
    wire        bios_wr = x_valid & xm_data[36];
    wire        k_up, k_down, k_left, k_right, k_a, k_b, k_o1, k_o2, k_pause;
    lynx_pad padc (
        .clk(clk64), .joy1(c64_joy1), .joy2(c64_joy2), .keys(c64_keys), .app(pad), .rot(rot),
        .up(k_up), .down(k_down), .left(k_left), .right(k_right), .a(k_a), .b(k_b), .opt1(k_o1), .opt2(k_o2), .pause(k_pause)
    );
    wire [19:0] rom_addr;
    wire [7:0]  rom_byte;
    wire        rom_req, rom_ack;
    wire [10:0] cart_cnt;
    wire [7:0]  cart_iodir, cart_iodat;
    wire        eep_en, eep_do;
    wire [13:0] pix_a;
    wire [11:0] pix_d;
    wire        pix_we;
    wire signed [15:0] au_l, au_r;
    lynx_wrap machine (
        .clk(clk64), .reset_in(m_rst), .pause_in(halt_s[1]),
        .rom_addr(rom_addr), .rom_byte(rom_byte), .rom_req(rom_req), .rom_ack(rom_ack),
        .romsize(romsize), .romwrite_data(xm_data[15:0]), .romwrite_addr(xm_data[35:16]), .romwrite_wren(rom_wr),
        .bios_wraddr(xm_data[24:16]), .bios_wrdata(xm_data[7:0]), .bios_wr(bios_wr),
        .pixel_addr(pix_a), .pixel_data(pix_d), .pixel_we(pix_we),
        .audio_l(au_l), .audio_r(au_r),
        .joy_up(k_up), .joy_down(k_down), .joy_left(k_left), .joy_right(k_right), .option1(k_o1), .option2(k_o2),
        .key_a(k_a), .key_b(k_b), .key_pause(k_pause),
        .cart_cnt(cart_cnt), .cart_iodir(cart_iodir), .cart_iodat(cart_iodat), .eep_en(eep_en), .eep_do(eep_do)
    );
    // the cartridge: the DDR2 behind a line cache on the port c_* (the image sits at 0x02000000, put there by the app)
    lynx_cart #(.LI(7), .ROM_BASE(32'h02000000)) cart (
        .clk(clk64), .rst(m_rst), .req(rom_req), .addr(rom_addr), .ack(rom_ack), .byte_o(rom_byte), .misses(cart_misses), .stall_clks(cart_stalls),
        .flush_tgl(flush_tgl),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .c_addr(c_addr), .c_cmd(c_cmd), .c_en(c_en), .c_rdy(c_rdy), .c_rd_data(c_rd_data), .c_rd_valid(c_rd_valid)
    );
    // the EEPROM of the cartridge, on the cartridge's pins; its contents are the 2 KB RAM of lynx_cregs
    (* ASYNC_REG = "TRUE" *) reg [2:0] et_s1 = 3'd0, et_s2 = 3'd0;
    (* ASYNC_REG = "TRUE" *) reg       eo_s1 = 1'b0, eo_s2 = 1'b0;
    always @(posedge clk64) begin et_s1 <= eep_type; et_s2 <= et_s1; eo_s1 <= eep_org8; eo_s2 <= eo_s1; end
    lynx_eeprom eeprom (
        .clk(clk64), .rst(m_rst), .etype(et_s2), .org8(eo_s2), .cnt(cart_cnt), .iodir(cart_iodir), .iodat(cart_iodat),
        .dout(eep_do), .present(eep_en), .dirty(eep_dirty), .ra(eb_addr), .rwe(eb_we), .rwd(eb_wd), .rq(eb_q)
    );
    // the drive and GCR windows: nothing behind them, they answer at once with 0 (a stray access is no bus timeout)
    reg drv_ack_r = 1'b0, gcr_ack_r = 1'b0;
    always @(posedge cpu_clk) begin
        drv_ack_r <= drv_io_rd | drv_io_wr;
        gcr_ack_r <= gcr_io_rd | gcr_io_wr;
    end
    assign drv_io_ack = drv_ack_r;
    assign gcr_io_ack = gcr_ack_r;
    assign drv_io_rdata = 8'd0;
    assign gcr_io_rdata = 8'd0;
    assign drv_io_nc = 1'b0;
    assign gcr_io_nc = 1'b0;

    // ---------------------------------------------------------------- the picture: four RGB565 buffers in the DDR2 through the port e_*
    // lynx_frame takes the machine's pixels, whole frames in a 160 x 160 canvas turned as ROT says (the picture at the top left); lynx_pixw is the kit's
    // frame writer, rows of 160 pixels back to back as the host's layer reads them (w of app/desc.toml [video])
    wire        v_dotst, v_hb, v_vb;
    wire [15:0] v_rgb;
    lynx_frame frame (
        .clk(clk64), .rst(~locked), .pix_we(pix_we), .pix_addr(pix_a), .pix_data(pix_d), .rot(rot),
        .dotst(v_dotst), .rgb565(v_rgb), .hblank(v_hb), .vblank(v_vb), .frames(frames), .lost(lost)
    );
    lynx_pixw #(.COLS(160), .LINES(160)) pixw (
        .sys_clk(clk64), .sys_rst(~locked), .dotst(v_dotst), .rgb565(v_rgb), .hblank(v_hb), .vblank(v_vb),
        .quiet(), .frame_tgl(), .latest(fb_latest), .seq(fb_seq), .overruns(fb_over), .lines_out(), .e_acc(), .ui_dbg(),
        .fb_base(fb_base), .fb_stride(fb_stride),
        .ui_clk(ui_clk), .ui_rst(ui_rst), .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy),
        .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren)
    );
    // ---------------------------------------------------------------- the sound: 16 bit of the machine to the host's 48 kHz (rtl/lynx_audio.v)
    lynx_audio audio (
        .clk(clk64), .rst(m_rst), .in_l(au_l), .in_r(au_r), .run(~m_rst), .mclk(mclk), .mclk_rst(mclk_rst),
        .sample_en(audio_sample_en), .out_l(audio_l), .out_r(audio_r), .ticks(au_ticks)
    );

    // ---------------------------------------------------------------- the raster signal on pix_color / pix_x / pix_y (host wiring, not the machine's)
    // Colour 0, never stops. It is not the machine's raster (lynx_dots.v is that) and not tied to the picture. The picture reaches HDMI only through
    // the frame buffer (lynx_pixw.v -> DDR2 -> the host's pixel layer), at the HDMI rate of Picture, whatever rate the machine runs at; nothing on HDMI
    // locks to this raster (the VIC path that does is the C64 cores': top.v passes c64_type 0). What reads it: the A/V port with its standard on Auto
    // counts the lines per frame of pix_y (av_rgb.v, s60): 288 or more = 50 Hz, fewer = 60 Hz (the menu on the A/V port too); and the pixel layer's still.
    // It follows VMODE b0 (the app's "Video system", app/lib/lynx.cc), not vmode_sys: the app sets the System Mode with picture_set_system alone and
    // writes no C64_VIDEOFORMAT (that moves sys_clk, the HDMI synthesizer's reference: HDMI at 62 Hz or 52 Hz; core-example #8), so vmode_sys stays PAL
    // and sys_clk at PAL's 31.53 MHz. 60 Hz: 501 x 263 dots of 4 sys_clk = 2004 x 263 = 59.82 Hz, the line av_rgb.v makes for (s60, vmode 0) (HT4 2004);
    // 50 Hz: 504 x 312 = 2016 x 312 = 50.12 Hz. VMODE is cpu_clk's: two flops into sys_clk. dx is 10 bits, so a longer line (520 dots) is not cut.
    (* ASYNC_REG = "TRUE" *) reg [1:0] r60_s = 2'b00;
    always @(posedge sys_clk) r60_s <= {r60_s[0], vmode[0]};
    wire       r60 = r60_s[1];
    reg [1:0] dph = 2'd0;
    reg [9:0] dx = 10'd0;
    reg [8:0] dy = 9'd0;
    always @(posedge sys_clk) begin
        dph <= dph + 2'd1;
        if (dph == 2'd3) begin
            if (dx >= (r60 ? 10'd500 : 10'd503)) begin
                dx <= 10'd0;
                dy <= (dy >= (r60 ? 9'd262 : 9'd311)) ? 9'd0 : dy + 9'd1;
            end else dx <= dx + 10'd1;
        end
    end
    assign pix_color = 4'd0;
    assign pix_x = dx;
    assign pix_y = dy;

    // ---------------------------------------------------------------- a load on every clock port (MultiCore's DDT cores do the same)
    lynx_clk_load ld_gclk (.clk(c64_gclk));
    lynx_clk_load ld_sid2 (.clk(sid2x_clk));
    lynx_clk_load ld_adc  (.clk(adc_bclk));

    assign c64_ce = 1'b1;               // the enable of the host's c64_gclk gate: 0 would stop that clock
    assign gate_frz = 1'b1;             // the app's C64_STOP may pause the core (top.v: app_pause = gate_frz & !machine_ctl[4])

    // ---------------------------------------------------------------- idle values (the host decoupler's, MultiCore host/top.v)
    assign IEC_ATN_O = 1'b0;
    assign IEC_CLOCK_O = 1'b0;
    assign IEC_DATA_O = 1'b0;
    assign c64_atn_o = 1'b1;
    assign c64_clk_o = 1'b1;
    assign c64_data_o = 1'b1;
    assign drv_clk_o = 1'b1;
    assign drv_data_o = 1'b1;
    assign SLOT_ADDRDIR = 1'b1;
    assign SLOT_ADDROEn = 1'b1;
    assign SLOT_BA = 1'b1;
    assign SLOT_DATADIR = 1'b1;
    assign SLOT_DATAOEn = 1'b1;
    assign SLOT_DOTCLK = 1'b0;
    assign SLOT_IO1n = 1'b1;
    assign SLOT_IO2n = 1'b1;
    assign SLOT_PHI2 = 1'b0;
    assign SLOT_ROMHn = 1'b1;
    assign SLOT_ROMLn = 1'b1;
    assign slot_a = {16{1'b1}};
    assign slot_ahi_t = 1'b1;
    assign slot_d_o = {8{1'b1}};
    assign slot_d_t = 1'b1;
    assign slot_rst_o = 1'b0;
    assign slot_rw = 1'b1;
    assign ap_addr = 16'd0;
    assign ap_req = 1'b0;
    assign ap_wdata = 8'd0;
    assign c_wdf_data = 128'd0;           // the cartridge port is read only
    assign c_wdf_mask = 16'd0;
    assign c_wdf_wren = 1'b0;
    assign cart_active = 1'b0;
    assign cram_rdata = 4'd0;
    assign d7ff_data = 8'd0;
    assign d7ff_ev = 1'b0;
    assign dbg_ev = 1'b0;
    assign dbg_own = 1'b0;
    assign dbg_stop = 1'b0;
    assign dma_done_tgl = 1'b0;
    assign dma_rdata_q = 8'd0;
    assign drive_dbg = 256'd0;
    assign drive_leds_n = 3'b111;
    assign drv_addr = 26'd0;
    assign drv_be = 4'd0;
    assign drv_tgl = 1'b0;
    assign drv_we = 1'b0;
    assign drv_wdata = 32'd0;
    assign paddle_adj_en = 1'b0;
    assign paddle_adj_o = 1'b0;
    assign paddle_dis_en = 1'b0;
    assign paddle_dis_o = 1'b0;
    assign pp_data = 8'd0;
    assign pp_eof = 1'b0;
    assign pp_req = 1'b0;
    assign pp_valid = 1'b0;
    assign ram_rdata = 8'd0;
    assign reu_cmd_addr = 24'd0;
    assign reu_cmd_valid = 1'b0;
    assign reu_cmd_we = 1'b0;
    assign reu_wdata = 16'd0;
    assign reu_wdata_we = 2'd0;
    assign sid_lv_data = 8'd0;
    assign sid_sock1_n = 1'b1;
    assign sid_sock2_n = 1'b1;
    assign sid_sock_addr = 1'b0;
    assign smp_f_addr = 27'd0;
    assign smp_f_tgl = 1'b0;
    assign c2n_motor_en = 1'b0;
    assign c2n_motor_o = 1'b0;
    assign c2n_read_en = 1'b0;
    assign c2n_read_o = 1'b0;
    assign c2n_sense_o = 1'b0;
    assign c2n_write_en = 1'b0;
    assign c2n_write_o = 1'b0;
    assign tx_view = 16'd0;
    assign win_cram_addr = 10'd0;
    assign win_cram_use = 1'b0;
    assign win_port_addr = 16'd0;
    assign win_port_rom = 1'b0;
    assign win_port_use = 1'b0;
    assign win_port_wdata = 8'd0;
    assign win_port_we = 1'b0;

endmodule
