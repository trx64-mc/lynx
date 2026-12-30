// SPDX-License-Identifier: GPL-3.0-or-later
// Made from the example core's file (cores/example/sim/l2/tb_l2.cpp), changed for the Lynx core (T361). Owned by this core.
// The layer2 bench of the Lynx core (l2.sh): the core's board top, layer2_lynx.v, as it is, with the host's side as host/top.v gives it on the board; the
// machine is the VHDL of the source core through GHDL and yosys as Verilog (sim/l2/mkmachine.sh).
//
// What stands in for the host: the clocks cpu_clk 100 MHz, ui_clk 75 MHz, sys_clk 31.5 MHz, mclk 12.288 MHz (the machine's own 64 MHz from unisim.v);
// the lines top.v computes from the core's own outputs (app_pause, c64_halt_req); the register window cw_* through the host's two register stages; the
// debug master of the JTAG read; the DDR2 behind mig_arb (c_* reads 22..52 ui_clk later, writes with their mask, e_* busy one clock in eight); the app, which
// does what app/lib/lynx.cc does: boot ROM through BIOS_DATA, the cartridge into the DDR2 window at 0x02000000, the header words through ROMW, ROMSIZE, EEPROM
// type and contents, FLUSH, ROT, RUN.
//
// Checks: ident, geometry and the registers' reset values; the machine runs the own test cartridge (sim/machine/prog.s) and counts frames at 60 Hz; the frames
// lie in the host's buffers (rows of 160 x 2 bytes) and equal the picture of the cartridge's rule, in each of the three orientations (the canvas: the picture at the top
// left, turned as ROT says); the EEPROM sequence of the cartridge (write enable, write, read, erase, write disable) ends with the bytes it must in the
// window's EEPROM RAM and in the picture, and the write counter moved by three; a second cartridge after the first (a flush, a reset) shows its own picture;
// the four voices are heard at the right pitch at 48 kHz; every one of the nine buttons from the app's pad word, the C64's joystick and keys reaches the machine's
// JOYSTICK / SWITCHES registers, and the cross turns with the picture; the raster is 504 x 312 and 501 x 263 with VMODE b0; the hold, JTAG, Freeze as in the
// other cores. Exit: 0 pass, 1 fail, 2 error.
#include "l2top.h"        // l2.sh: the Verilated top (VTOP), FB_W and FB_H of app/desc.toml [video]
#include "verilated.h"
#ifdef L2_DBG
#include "Vlayer2_lynx___024root.h"
#endif
#include "regs.h"          // l2.sh: R_<BLOCK>_<PROPERTY>, the register offsets of the core's app/gateware.toml
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <unordered_map>
#include <vector>
#include <cmath>
#include <algorithm>
#include <string>

static VTOP *t;

// ---------------------------------------------------------------- the DDR2: 64 KiB pages on demand, byte addresses
struct Ddr {
    std::unordered_map<uint32_t, std::vector<uint8_t>> pages;
    uint8_t &at(uint32_t a)
    {
        auto &p = pages[a >> 16];
        if (p.empty()) p.assign(65536, 0);
        return p[a & 0xFFFF];
    }
} ddr;

// ---------------------------------------------------------------- the host's side
static uint8_t machine_ctl = 0;     // top.v:412, power-on value
static bool app_stop = false;       // top.v:1292: app_s2[1] & !dbg_own, the app's C64_STOP (Freeze)

static void host_lines()
{
    const bool app_pause = t->gate_frz && !(machine_ctl >> 4 & 1);                     // top.v:1289
    t->app_pause = app_pause;
    t->app_stop = app_stop;
    t->machine_ctl = machine_ctl;
    t->c64_halt_req = (machine_ctl >> 3 & 1) | (app_stop && app_pause);                // top.v:1293
}
static bool last_gate = false, stop_on_fail = false;
static void eval()
{
    host_lines();
    t->eval();
    if (t->gate_frz != last_gate) {         // gate_frz is the core's output: once more with its new value
        last_gate = t->gate_frz;
        host_lines();
        t->eval();
    }
}

// the DDR2 model, run before every rising edge of ui_clk
struct Rd { uint32_t byte; uint64_t due; };
static std::deque<Rd> rq;
static uint64_t ui_cycle = 0, e_writes = 0, c_reads = 0, c_writes = 0, c_max = 0;
// the frame buffers as the host's layer reads them; fb_stride 0 until the bench has read the registers
static uint32_t fb_base = 0, fb_stride = 0;
static uint64_t e_outside = 0;                       // e_* writes outside the w * h * 2 bytes of every buffer
static std::vector<uint8_t> fb_seen[4];              // per buffer: the 16-byte words of its w * h * 2 bytes written
static uint32_t lcg = 1;
static void ddr_pre_edge()
{
    t->c_rd_valid = 0;
    if (!rq.empty() && rq.front().due <= ui_cycle) {
        for (int i = 0; i < 4; i++) {
            uint32_t w = 0;
            for (int j = 0; j < 4; j++) w |= (uint32_t)ddr.at(rq.front().byte + i * 4 + j) << (8 * j);
            t->c_rd_data[i] = w;
        }
        t->c_rd_valid = 1;
        rq.pop_front();
    }
    t->c_rdy = 1;                   // mig_arb: c_rdy = ok && c_en, the cartridge port first (host/ddr2_port.v)
    t->c_wdf_rdy = 1;
    lcg = lcg * 1103515245u + 12345u;
    t->e_rdy = ((lcg >> 16) % 8) != 0;
    if (t->e_en && t->e_rdy && t->e_cmd == 0) {
        const uint32_t a = t->e_addr * 2u;           // e_addr counts 16-bit units
        for (int j = 0; j < 16; j++)
            if (!(t->e_wdf_mask >> j & 1)) ddr.at(a + j) = (t->e_wdf_data[j / 4] >> (8 * (j % 4))) & 0xFF;
        e_writes++;
        if (fb_stride) {
            const uint32_t off = a - fb_base, b = off / fb_stride, in = off % fb_stride;
            if (a >= fb_base && b < 4 && in < FB_W * FB_H * 2u) fb_seen[b][in / 16] = 1; else e_outside++;
        }
    }
    if (t->c_en && t->c_rdy) {
        const uint32_t a = t->c_addr * 2u;
        if (t->c_cmd == 1) {
            rq.push_back({ a, ui_cycle + 22 + (lcg >> 8) % 31 });
            c_reads++;
            if (a > c_max) c_max = a;
        } else {
            for (int j = 0; j < 16; j++)
                if (!(t->c_wdf_mask >> j & 1)) ddr.at(a + j) = (t->c_wdf_data[j / 4] >> (8 * (j % 4))) & 0xFF;
            c_writes++;
        }
    }
}

// the register window, run before every rising edge of cpu_clk: the app's master asks for one clock and waits from the next clock for the ack,
// which brings the data; top.v puts one register stage on the request (top.v:533-549, cw_*_r) and one on the ack and the data (top.v:1609-1619,
// cw_ack_q, cw_rdata_q), so the core sees the request a clock late and the master its ack a clock late. A core whose ack or data hold for one
// clock only where the master looks passes a bench without the stages and fails on the board; this one sees it.
enum { B_IDLE, B_ISSUE, B_WAIT, B_DONE };
static int bus = B_IDLE, bus_we = 0, bus_wait = 0;
static uint32_t bus_addr = 0;
static uint8_t bus_wdata = 0, bus_rdata = 0;
static bool rq_re = false, rq_we = false;           // the request register's input: the master's request this clock
static uint32_t rq_addr = 0;
static uint8_t rq_wdata = 0;
static bool ack_q = false;                          // cw_ack_q, cw_rdata_q
static uint8_t rdata_q = 0;
static void cpu_pre_edge()
{
    if (bus == B_WAIT) {
        if (ack_q) { bus_rdata = rdata_q; bus = B_DONE; }
        else if (++bus_wait > 4096) { fprintf(stderr, "tb_l2: no cw_ack for 0x%03X\n", bus_addr); exit(2); }
    }
    ack_q = t->cw_ack; rdata_q = t->cw_rdata;
    t->cw_we = rq_we; t->cw_re = rq_re; t->cw_addr = rq_addr; t->cw_wdata = rq_wdata;
    rq_we = rq_re = false;
    if (bus == B_ISSUE) {
        rq_we = bus_we; rq_re = !bus_we; rq_addr = bus_addr; rq_wdata = bus_wdata;
        bus = B_WAIT; bus_wait = 0;
    }
}

// the debug master (host/jtag_dbg.v and the selection in top.v: dbg_trx_sel = the addresses 0x101000-0x101FFF, dbg_is_trx registered at
// the edge of re or we), run before every rising edge of sys_clk: re or we for one clock; the master takes the read data at the first edge, from
// the edge of `re` on, at which the host's registered selection and the core's trx_j_rvalid are both high
enum { J_IDLE, J_ISSUE, J_WAIT, J_DONE };
static int jt = J_IDLE;
static bool jt_we = false, jt_pending = false, jt_is_trx = false;
static uint32_t jt_addr = 0, jt_wdata = 0, jt_rdata = 0;
static void sys_pre_edge()
{
    t->dbg_re = 0; t->dbg_we = 0;
    if (jt == J_ISSUE) {
        t->dbg_addr = jt_addr; t->dbg_wdata = jt_wdata; t->dbg_re = !jt_we; t->dbg_we = jt_we;
        jt_pending = !jt_we;
        jt = jt_we ? J_DONE : J_WAIT;
    }
    t->dbg_trx_sel = (t->dbg_addr >> 12) == 0x101;
    eval();
    if (jt_pending && jt_is_trx && t->trx_j_rvalid) { jt_rdata = t->trx_j_rdata; jt_pending = false; jt = J_DONE; }
    if (t->dbg_re || t->dbg_we) jt_is_trx = t->dbg_trx_sel;
}

// the raster on pix_x / pix_y (layer2's host wiring), sampled at every rising edge of sys_clk while `ras_on`: the largest values seen
static bool ras_on = false;
static uint32_t ras_x = 0, ras_y = 0;

// ---------------------------------------------------------------- time: picoseconds, the next edge of each clock
static uint64_t now = 0;
static const uint64_t H_CPU = 5000, H_UI = 6667, H_SYS = 15859, H_MCLK = 40687;
static uint64_t mcl_n = 0;
static bool au_rec = false;
static std::vector<int> au;               // audio_l at every tick of the host's 48 kHz
static uint64_t n_cpu = H_CPU, n_ui = H_UI, n_sys = H_SYS, n_mclk = H_MCLK;
static void step()
{
    uint64_t tn = n_cpu;
    if (n_ui < tn) tn = n_ui;
    if (n_sys < tn) tn = n_sys;
    if (n_mclk < tn) tn = n_mclk;
    if (n_ui == tn && !t->ui_clk) ddr_pre_edge();
    if (n_cpu == tn && !t->cpu_clk) cpu_pre_edge();
    if (n_sys == tn && !t->sys_clk) sys_pre_edge();
    if (n_cpu == tn) { t->cpu_clk = !t->cpu_clk; n_cpu += H_CPU; }
    if (n_ui == tn) { t->ui_clk = !t->ui_clk; n_ui += H_UI; if (t->ui_clk) ui_cycle++; }
    const bool sys_rise = n_sys == tn && !t->sys_clk;
    if (n_sys == tn) { t->sys_clk = !t->sys_clk; n_sys += H_SYS; }
    if (n_mclk == tn) {
        if (!t->mclk) {                 // a rising edge follows: the host's 48 kHz tick is one mclk clock in 256
            t->audio_sample_en = (++mcl_n & 255) == 0;
            if (t->audio_sample_en && au_rec) au.push_back(((int32_t)((uint32_t)t->audio_l << 8)) >> 16);
        }
        t->mclk = !t->mclk; n_mclk += H_MCLK;
    }
    now = tn;
    eval();
    if (sys_rise && ras_on) {
        if (t->pix_x > ras_x) ras_x = t->pix_x;
        if (t->pix_y > ras_y) ras_y = t->pix_y;
    }
}
static void run_us(uint64_t us) { const uint64_t end = now + us * 1000000ull; while (now < end) step(); }

static uint8_t access(uint32_t addr, bool we, uint8_t v)
{
    bus = B_ISSUE; bus_we = we; bus_addr = addr; bus_wdata = v;
    while (bus != B_DONE) step();
    bus = B_IDLE;
    return bus_rdata;
}
static uint8_t rd8(uint32_t a) { return access(a, false, 0); }
static void wr8(uint32_t a, uint8_t v) { access(a, true, v); }
static uint32_t rd32(uint32_t a) { uint32_t v = 0; for (int i = 3; i >= 0; i--) v = v << 8 | rd8(a + i); return v; }
static void wr32(uint32_t a, uint32_t v) { for (int i = 0; i < 4; i++) wr8(a + i, (uint8_t)(v >> (8 * i))); }
// trxdbg's `trx <off>` (MultiCore tools/trxdbg.py _trx_page): the page to 0x101400, then the word at 0x101000 + (off & 0xFFF) / 4
static void jt_start(uint32_t addr, bool we, uint32_t v) { jt = J_ISSUE; jt_addr = addr; jt_we = we; jt_wdata = v; }
static uint32_t jt_wait()
{
    for (uint64_t end = now + 100000000ull; jt != J_DONE; step())
        if (now > end) { fprintf(stderr, "tb_l2: the JTAG read of 0x%06X got no trx_j_rvalid\n", jt_addr); exit(2); }
    jt = J_IDLE;
    return jt_rdata;
}
static uint32_t jt_read(uint32_t off)
{
    jt_start(0x101400, true, off >> 12 & 0xF); jt_wait();
    jt_start(0x101000 + ((off & 0xFFF) >> 2), false, 0);
    return jt_wait();
}
// the largest pix_x and pix_y over `ms` milliseconds, after one frame to settle
// the largest pix_x and pix_y over `ms` milliseconds, after one frame to settle
static void raster(uint32_t &x, uint32_t &y, uint64_t ms)
{
    run_us(21000);
    ras_x = ras_y = 0; ras_on = true;
    run_us(ms * 1000);
    ras_on = false;
    x = ras_x; y = ras_y;
}

static int fails = 0;
static void check(bool ok, const char *what)
{
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    if (!ok) fails++;
    if (!ok && stop_on_fail) { printf("FAIL (stopped at the first failed check)\n"); exit(1); }
}

// a pixel of buffer b, row y, column x, as the host's layer reads it: PX_STRIDE = w x 2 bytes from row to row
static uint16_t host_pixel(uint32_t b, uint32_t y, uint32_t x)
{
    const uint32_t a = fb_base + b * fb_stride + y * (FB_W * 2u) + x * 2u;
    return (uint16_t)(ddr.at(a) | ddr.at(a + 1) << 8);
}

static std::vector<uint8_t> read_bin(const char *name)
{
    std::vector<uint8_t> v;
    std::string path = std::string(getenv("L2_ROMDIR") ? getenv("L2_ROMDIR") : ".") + "/" + name;
    FILE *f = fopen(path.c_str(), "rb");
    if (!f) { fprintf(stderr, "tb_l2: cannot open %s\n", path.c_str()); exit(2); }
    int c;
    while ((c = fgetc(f)) != EOF) v.push_back((uint8_t)c);
    fclose(f);
    return v;
}

// ---------------------------------------------------------------- what the app does (app/lib/lynx.cc)
static const uint32_t ROM_BASE = 0x02000000u;
static void wr16(uint32_t a, uint32_t v) { wr8(a, v & 0xFF); wr8(a + 1, v >> 8 & 0xFF); }
static void load_bios(const std::vector<uint8_t> &b)
{
    wr16(R_LYNX_BIOS_ADDR, 0);
    for (uint8_t x : b) wr8(R_LYNX_BIOS_DATA, x);
}
// a headerless image (.lyx): the bytes into the DDR2 window, the first five words and the size to the machine, the cache told
static void load_cart(const std::vector<uint8_t> &c, uint8_t eep_type, uint8_t org8, const std::vector<uint8_t> &eep)
{
    for (size_t i = 0; i < c.size(); i++) ddr.at(ROM_BASE + i) = c[i];
    wr32(R_LYNX_ROMSIZE, (uint32_t)c.size());
    for (int i = 0; i < 5; i++) {
        wr16(R_LYNX_ROMW_DATA, c[i * 2] | c[i * 2 + 1] << 8);
        wr32(R_LYNX_ROMW_ADDR, i * 2);
        wr8(R_LYNX_ROMW_GO, 1);
        run_us(1);
    }
    wr8(R_LYNX_EEP_TYPE, eep_type);
    wr8(R_LYNX_EEP_ORG8, org8);
    for (size_t i = 0; i < eep.size(); i++) wr8(R_LYNX_EEPROM + i, eep[i]);
    wr8(R_LYNX_FLUSH, 1);
}

// ---------------------------------------------------------------- the references
// the picture of the test cartridge's rule (prog.s) at source pixel x, y: the colour index; the last line's first pixels hold what the cartridge reads
// from the EEPROM and its pad registers
struct Pic {
    bool variant;
    uint8_t eep[4];          // the four read-back bytes
    uint8_t marker;
    uint8_t joy, sw;
};
static int pidx(const Pic &p, int x, int y)
{
    int i = ((x / 8) + (y / 8)) & 15;
    if (p.variant) i = (i ^ 15) & 15;
    if (y == 101 && x < 16) {
        const uint8_t bytes[8] = { p.eep[0], p.eep[1], p.eep[2], p.eep[3], p.marker, p.joy, p.sw, 0xA5 };   // the last: the ComLynx echo (T399)
        const uint8_t b = bytes[x / 2];
        i = (x & 1) ? (b & 15) : (b >> 4);
    }
    return i;
}
static uint16_t colour(int i)
{
    const int r = (i * 5) & 15, g = i, b = 15 - i;
    return (uint16_t)(((r << 1 | r >> 3) << 11) | ((g << 2 | g >> 2) << 5) | (b << 1 | b >> 3));
}
// the canvas: source pixel (x, y) of the 160 x 102 picture lies at canvas (cx, cy)
static void canvas_of(int rot, int x, int y, int &cx, int &cy)
{
    if (rot == 1) { cx = 101 - y; cy = x; }
    else if (rot == 2) { cx = y; cy = 159 - x; }
    else { cx = x; cy = y; }
}
// the number of canvas words (of 160 x 160) that differ from the reference in buffer b
static uint32_t picture_diff(uint32_t b, int rot, const Pic &p)
{
    static uint16_t ref[160 * 160];
    memset(ref, 0, sizeof ref);
    for (int y = 0; y < 102; y++)
        for (int x = 0; x < 160; x++) {
            int cx, cy;
            canvas_of(rot, x, y, cx, cy);
            ref[cy * 160 + cx] = colour(pidx(p, x, y));
        }
    uint32_t d = 0;
    for (uint32_t y = 0; y < 160; y++)
        for (uint32_t x = 0; x < 160; x++) d += host_pixel(b, y, x) != ref[y * 160 + x];
    return d;
}
// the machine's own view of a source pixel (its green: the colour index) in buffer b
static int green_idx(uint32_t b, int rot, int x, int y)
{
    int cx, cy;
    canvas_of(rot, x, y, cx, cy);
    return (host_pixel(b, cy, cx) >> 5 & 63) >> 2;
}
// the JOYSTICK and SWITCHES bytes the cartridge's loop copies into the last line (x 10..13)
static void pad_view(uint32_t b, int rot, int &joy, int &sw)
{
    joy = green_idx(b, rot, 10, 101) << 4 | green_idx(b, rot, 11, 101);
    sw = green_idx(b, rot, 12, 101) << 4 | green_idx(b, rot, 13, 101);
}
// frames until the newest buffer is the one asked for: run `ms` milliseconds at a time
static uint32_t newest()
{
    return rd8(R_VIDEO_FB_LATEST) & 3u;
}
// wait for a picture that equals the reference (a frame comes every 17 ms; the cartridge's EEPROM sequence and the buffers' ring need a few)
static uint32_t wait_picture(int rot, const Pic &p, int max_ms, uint32_t *buf = nullptr)
{
    uint32_t d = 1u << 30;
    for (int ms = 0; ms < max_ms; ms += 20) {
        run_us(20000);
        const uint32_t b = newest();
        d = picture_diff(b, rot, p);
        if (d == 0) { if (buf) *buf = b; return 0; }
    }
    return d;
}

// Goertzel: the strength of one frequency in the 48 kHz samples
static double goertzel(const std::vector<int> &s, size_t from, double f)
{
    const double w = 2 * M_PI * f / 48000.0, c = 2 * std::cos(w);
    double s1 = 0, s2 = 0;
    for (size_t i = from; i < s.size(); i++) { const double s0 = s[i] + c * s1 - s2; s2 = s1; s1 = s0; }
    return std::sqrt(s1 * s1 + s2 * s2 - c * s1 * s2) / (double)(s.size() - from);
}

int main(int argc, char **argv)
{
    Verilated::commandArgs(argc, argv);
    setvbuf(stdout, nullptr, _IOLBF, 0);
    for (int i = 1; i < argc; i++) if (!strcmp(argv[i], "--stop")) stop_on_fail = true;
    t = new VTOP;
    t->cpu_rst = 1; t->ui_rst = 1; t->sys_rst = 1; t->mclk_rst = 1; t->ddr_calib = 1;
    eval();
    run_us(2);
    t->cpu_rst = 0; t->ui_rst = 0; t->sys_rst = 0; t->mclk_rst = 0;
    run_us(20);
    const uint32_t id = rd32(R_IDENT_ID);
    printf("ident 0x%08X\n", id);
    check(id == 0x584E594Cu, "the ID is \"LYNX\"");
    check((FB_W * 2u) % 16 == 0, "the host's row stride (w x 2 bytes of app/desc.toml [video]) is a multiple of 16 (pix_layer.v PX_STRIDE)");
    check(rd8(R_GEOM_PIX_W) + (rd8(R_GEOM_PIX_W + 1) << 8) == FB_W && rd8(R_GEOM_LINES) + (rd8(R_GEOM_LINES + 1) << 8) == FB_H,
          "the registers geom.pix_w and geom.lines are the descriptor's w and h");
    const uint32_t reset_base = rd32(R_VIDEO_FB_BASE), reset_stride = rd32(R_VIDEO_FB_STRIDE);
    printf("reset FB_BASE 0x%08X FB_STRIDE 0x%08X; descriptor 0x%08X 0x%08X\n", reset_base, reset_stride, DESC_FB_BASE, DESC_FB_STRIDE);
    check(reset_base == DESC_FB_BASE && reset_stride == DESC_FB_STRIDE, "the registers' reset values are the descriptor's fb_base and fb_stride (RTL and TOML agree)");
    fb_base = DESC_FB_BASE;
    fb_stride = DESC_FB_STRIDE;
    wr32(R_VIDEO_FB_BASE, fb_base);
    wr32(R_VIDEO_FB_STRIDE, fb_stride);
    for (auto &s : fb_seen) s.assign(FB_W * FB_H * 2 / 16, 0);
    const uint8_t seq0 = rd8(R_VIDEO_FRAME_SEQ);

    // the window over JTAG (rtl/lynx_jrd.v): the words the app reads, one after the other, and while the app reads the window itself
    wr8(R_LYNX_EEPROM, 0x5A);                                  // a byte of the EEPROM's window, read back over JTAG on page 1
    const uint32_t j_id = jt_read(R_IDENT_ID), j_fb = jt_read(R_VIDEO_FB_BASE), j_e = jt_read(R_LYNX_EEPROM);
    printf("JTAG: ident 0x%08X, fb_base 0x%08X, eeprom word 0x%08X\n", j_id, j_fb, j_e);
    check(j_id == id && j_fb == fb_base && (j_e & 0xFF) == 0x5A, "JTAG reads the window as the app does (trxdbg trx: ident, video.fb_base, the EEPROM bytes on page 1)");
    jt_start(0x101400, true, 0); jt_wait();                     // trxdbg's page back to 0 (the EEPROM word was page 1)
    bool app_ok = true;
    uint32_t j_par = 0;
    int rounds = 0;
    for (int k = 0; k < 8; k++) {
        jt_start(0x101000 + ((R_IDENT_ID & 0xFFF) >> 2), false, 0);
        for (int i = 0; jt != J_DONE && i < 64; i++, rounds++) app_ok &= rd32(R_VIDEO_FB_BASE) == fb_base;
        j_par = jt_wait();
        if (j_par != id) break;
    }
    printf("JTAG beside the app: app_ok %d, last JTAG word 0x%08X, %d app reads\n", (int)app_ok, j_par, rounds);
    check(app_ok && j_par == id && rounds > 8, "JTAG and the app read the window at the same time, each its own word");

    if (getenv("L2_QUICK")) { printf("%s\n", fails ? "FAIL" : "PASS (quick)"); return fails ? 1 : 0; }

    // init's hold (CTRL b0), then the boot ROM, the cartridge and the EEPROM as the app does, then RUN and the release
    wr8(R_MACHINE_CTRL, 1);
    run_us(5);
    check(rd8(R_MACHINE_STATUS) & 1, "init's hold (CTRL b0): STATUS b0 = 1");
    const std::vector<uint8_t> boot = read_bin("boot.bin"), cart0 = read_bin("cart0.bin"), cart1 = read_bin("cart1.bin");
    check(boot.size() == 512 && cart0.size() == 512 && cart1.size() == 512, "the boot ROM and the two test cartridges are 512 bytes");
    std::vector<uint8_t> eep(2048, 0xFF);
    eep[2] = 0x22;                                          // the byte the cartridge tries to overwrite with the write disabled
    load_bios(boot);
    load_cart(cart0, 1, 1, eep);                            // 93C46, 8 bit
    check(!rd8(R_LYNX_XTO), "the machine took every word of the boot ROM and of the header (lynx.xto = 0)");
    check(rd8(R_LYNX_EEPROM + 2) == 0x22 && rd8(R_LYNX_EEPROM + 1) == 0xFF, "the EEPROM's contents are read back through the window (page 1, 0x800)");
    wr8(R_LYNX_ROT, 0);
    wr8(R_LYNX_RUN, 1);
    wr8(R_MACHINE_CTRL, 0);
    run_us(200);
    check(!(rd8(R_MACHINE_STATUS) & 3), "release: the machine runs (STATUS b0 = 0, b1 held = 0)");
    au_rec = true;
#ifdef L2_DBG        // the internal state of the machine (a build with --public-flat-rw and -DL2_DBG): a debug aid, not part of the bench
    if (getenv("L2_DBG")) {
        for (int k = 0; k < 6; k++) {
            run_us(500);
            printf("c_reads %llu c_writes %llu e_writes %llu\n", (unsigned long long)c_reads, (unsigned long long)c_writes, (unsigned long long)e_writes);
            printf("dbg %d: locked %d clk64 %d m_rst %d m_rst_cpu %d halt_s %d run %d status %02x rst_s %d\n", k, (int)t->rootp->layer2_lynx__DOT__locked, (int)t->rootp->layer2_lynx__DOT__clk64,
                   (int)t->rootp->layer2_lynx__DOT__m_rst, (int)t->rootp->layer2_lynx__DOT__m_rst_cpu, (int)t->rootp->layer2_lynx__DOT__halt_s, (int)t->rootp->layer2_lynx__DOT__g_run,
                   rd8(R_MACHINE_STATUS), (int)t->rootp->layer2_lynx__DOT__rst_s);
            printf("    pc %04x opcode %02x ce %d reset %d cart_wait %d\n", (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02eicpu__02epc, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02eicpu__02eopcode, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02ece, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02ereset, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02ecart_wait);
            printf("    bank0size %04x hasheader %d romsize %05x readqueue %d readwait %d cart_addr %05x cartcnt %d busreq %d busaddr %04x busdone %d cpu_idle %d dma %d\n", (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02ebank0size, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02ehasheader, (int)t->rootp->layer2_lynx__DOT__romsize, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02eicart__02ereadqueue, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02eicart__02ereadwait, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02eicart__02ecart_addr, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02eicart__02ecartcnt, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02ebus_request, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02ebus_addr, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02ebus_done, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02ecpu_idle, (int)t->rootp->layer2_lynx__DOT__machine__DOT__imachine__02edma_active);
        }
    }
#endif

    // the cartridge: picture, tones, the EEPROM sequence, then its pad loop
    Pic p0 = { false, { 0x77, 0x33, 0xFF, 0x22 }, 0x22, 0, 0 };
    uint32_t buf = 0;
    uint32_t d = wait_picture(0, p0, 700, &buf);
    printf("cartridge 1: picture differs in %u of %u words; frames %u, c_ reads %llu, e_ writes %llu\n", d, FB_W * FB_H, rd32(R_MACHINE_FRAMES),
           (unsigned long long)c_reads, (unsigned long long)e_writes);
    check(d == 0, "the cartridge's picture (160 x 102 at the top left of the 160 x 160 canvas, its EEPROM results in the last line) is in the buffers, word for word");
    check(rd8(R_VIDEO_FB_LATEST) & 0x80 && rd8(R_VIDEO_FRAME_SEQ) != seq0, "a frame is published (video.fb_latest b7, video.frame_seq moved)");
    size_t whole = 0;
    for (uint8_t s : fb_seen[buf & 3]) whole += s;
    check(e_outside == 0 && whole == fb_seen[0].size(), "the frames lie where the host's layer reads them (rows of w * 2 bytes, nothing outside the buffers)");
    check(rd8(R_LYNX_EEPROM) == 0x77 && rd8(R_LYNX_EEPROM + 1) == 0xFF && rd8(R_LYNX_EEPROM + 2) == 0x22,
          "EEPROM contents after the sequence: [0] = $77 written, [1] = $FF erased, [2] = $22 kept with the write disabled");
    const uint32_t dirty = rd8(R_LYNX_EEP_DIRTY) | rd8(R_LYNX_EEP_DIRTY + 1) << 8;
    printf("EEPROM write counter %u\n", dirty);
    check(dirty == 3, "the write counter moved by three (two writes and one erase; the disabled write counts nothing)");
    check(c_max < ROM_BASE + 0x100000u, "the cartridge cache reads inside the image's window");

    // the hold (CTRL b0): the machine stops, no frame; released, it runs again
    wr8(R_MACHINE_CTRL, 1);
    run_us(20);
    const uint32_t fh = rd32(R_MACHINE_FRAMES);
    run_us(50000);
    check((rd8(R_MACHINE_STATUS) & 1) && rd32(R_MACHINE_FRAMES) == fh, "init's hold (CTRL b0): the machine is in reset (STATUS b0 = 1), no frame");

    wr8(R_MACHINE_CTRL, 0);
    run_us(20000);
    check(!(rd8(R_MACHINE_STATUS) & 1) && rd32(R_MACHINE_FRAMES) != fh, "release (CTRL b0 = 0): the machine runs again");
    check(wait_picture(0, p0, 700) == 0, "after the reset the cartridge starts again and draws the same picture");

    // the rate and the sound
    const uint32_t f0 = rd32(R_MACHINE_FRAMES);
    au.clear();
    for (int ms = 0; ms < 300; ms++) run_us(1000);
    const uint32_t f1 = rd32(R_MACHINE_FRAMES);
    printf("frames in 300 ms: %u\n", f1 - f0);
    check(f1 - f0 >= 17 && f1 - f0 <= 19, "the machine counts frames at 60 Hz (machine.frames: 17 to 19 in 0.3 s)");
    {
        const double want[4] = { 16e6 / (128 * 62 * 2), 16e6 / (128 * 31 * 2), 16e6 / (128 * 123 * 2), 16e6 / (128 * 91 * 2) };
        double floor_ = 0;
        for (double f = 200; f < 4000; f += 37) {
            bool near = false;
            for (double w : want) if (std::fabs(f - w) < 0.06 * w) near = true;
            if (!near) floor_ = std::max(floor_, goertzel(au, 100, f));
        }
        printf("sound: %zu samples at 48 kHz; strongest line outside the four bands %.1f\n", au.size(), floor_);
        bool ok = true;
        for (double w : want) {
            double best = 0, bf = 0;
            for (double f = w * 0.97; f < w * 1.03; f += w * 0.0005) { const double g = goertzel(au, 100, f); if (g > best) { best = g; bf = f; } }
            printf("  voice %.1f Hz: peak at %.1f Hz (%+.2f %%), level %.1f\n", w, bf, (bf / w - 1) * 100, best);
            ok &= std::fabs(bf / w - 1) < 0.01 && best > 2.0 * floor_;
        }
        check(ok && au.size() > 10000, "S6: all four voices at the right pitch at the host's 48 kHz (each peak within 1 %, twice the strongest line outside the bands)");
        int big = 0, mx = 0;
        for (size_t i = 101; i < au.size(); i++) { const int j = std::abs(au[i] - au[i - 1]); if (j > mx) mx = j; }
        (void)big;
        printf("sound: biggest step between two samples %d\n", mx);
    }
    au_rec = false;

    // the buttons: the app's pad word, then the C64's joystick and keys
    struct Case { const char *what; int rot; unsigned pad; unsigned j1, j2; uint64_t keys; int joy, sw; };
    // JOYSTICK: b7 up, b6 down, b5 left, b4 right, b3 option 1, b2 option 2, b1 B, b0 A; SWITCHES b0 pause
    const Case cases[] = {
        { "pad word up, left, A, Option 1, Pause",         0, 0x155, 0, 0, 0, 0x80 | 0x20 | 0x01 | 0x08, 1 },
        { "pad word down, right, B, Option 2",             0, 0x0AA, 0, 0, 0, 0x40 | 0x10 | 0x02 | 0x04, 0 },
        { "joystick port 1: up and fire",                  0, 0, 0x11, 0, 0, 0x80 | 0x01, 0 },
        { "joystick port 2: down and left",                0, 0, 0, 0x06, 0, 0x40 | 0x20, 0 },
        { "keys Space, F1, F3, P",                         0, 0, 0, 0, 1ull << 60 | 1ull << 4 | 1ull << 5 | 1ull << 41, 0x02 | 0x08 | 0x04, 1 },
        { "picture turned clockwise: pad right is up",     1, 0x008, 0, 0, 0, 0x80, 0 },
        { "picture turned clockwise: pad up is left",      1, 0x001, 0, 0, 0, 0x20, 0 },
        { "picture turned counter-clockwise: pad left is up", 2, 0x004, 0, 0, 0, 0x80, 0 },
        { "picture turned counter-clockwise: pad down is left", 2, 0x002, 0, 0, 0, 0x20, 0 },
    };
    int pad_rot = 0;
    for (const Case &c : cases) {
        wr8(R_LYNX_ROT, c.rot);
        pad_rot = c.rot;
        wr16(R_LYNX_PAD, c.pad);
        t->c64_joy1 = c.j1; t->c64_joy2 = c.j2; t->c64_keys = c.keys;
        run_us(80000);          // the machine reads the pad in a loop; a frame (17 ms) later it is in the picture; the buffers' ring is a few frames deep
        int joy = -1, sw = -1;
        pad_view(newest(), pad_rot, joy, sw);
        char msg[160];
        snprintf(msg, sizeof msg, "S7: %s -> JOYSTICK $%02X SWITCHES $%02X (expected $%02X $%02X)", c.what, joy, sw, c.joy, c.sw);
        check(joy == c.joy && sw == c.sw, msg);
    }
    t->c64_joy1 = 0; t->c64_joy2 = 0; t->c64_keys = 0;
    wr16(R_LYNX_PAD, 0);

    // S5: the picture turned, both ways (the cartridge keeps drawing its picture; the pad bytes are 0 again)
    for (int rot = 1; rot <= 2; rot++) {
        wr8(R_LYNX_ROT, rot);
        uint32_t bb = 0;
        const uint32_t dd = wait_picture(rot, p0, 400, &bb);
        char msg[160];
        snprintf(msg, sizeof msg, "S5: the picture turned %s: 160 x 160 canvas, the 102 x 160 picture at the top left, word for word (%u words differ)",
                 rot == 1 ? "clockwise" : "counter-clockwise", dd);
        check(dd == 0, msg);
    }
    wr8(R_LYNX_ROT, 0);
    check(wait_picture(0, p0, 400) == 0, "S5: turned back, the picture is the first one again");

    // the raster the A/V port counts (av_rgb.v s60: fewer than 288 lines = 60 Hz) and the app's VMODE b0
    uint32_t rx = 0, ry = 0;
    raster(rx, ry, 45);
    printf("raster: %u x %u dots of 4 sys_clk (%.2f Hz)\n", rx + 1, ry + 1, 1e12 / ((rx + 1) * (ry + 1) * 4.0 * 2 * H_SYS));
    check(rx == 503 && ry == 311, "the raster is 504 x 312 (50 Hz)");
    wr8(R_MACHINE_VMODE, 1);
    raster(rx, ry, 45);
    check(rx == 500 && ry == 262, "VMODE b0: the raster is 501 x 263 (60 Hz)");
    wr8(R_MACHINE_VMODE, 0);

    // S3: a second cartridge after the first: the same boot ROM, other bytes in the DDR2 window, the flush, the reset, the run
    wr8(R_MACHINE_CTRL, 1);
    wr8(R_LYNX_RUN, 0);
    run_us(20);
    load_cart(cart1, 1, 1, eep);
    wr8(R_LYNX_RUN, 1);
    wr8(R_MACHINE_CTRL, 0);
    Pic p1 = { true, { 0x77, 0x33, 0xFF, 0x22 }, 0x22, 0, 0 };
    const uint32_t d1 = wait_picture(0, p1, 1500);
    printf("cartridge 2: picture differs in %u words\n", d1);
    check(d1 == 0, "S3: a second cartridge (other bytes at the same addresses) shows its own picture after the first (flush, reset, run)");

    // Freeze: the app's stop holds the machine, its release lets it run on
    app_stop = true;
    run_us(20);
    check(rd8(R_MACHINE_STATUS) & 2, "Freeze: the app's stop holds the machine (STATUS b1 = 1)");
    run_us(2000);           // the machine finishes the clock it is in
    const uint32_t fz = rd32(R_MACHINE_FRAMES);
    run_us(50000);
    check(rd32(R_MACHINE_FRAMES) == fz, "Freeze: no frame while held");
    app_stop = false;
    run_us(50000);
    check(!(rd8(R_MACHINE_STATUS) & 2) && rd32(R_MACHINE_FRAMES) != fz, "Freeze released: the machine runs on");

    printf("c_ reads %llu, e_ writes %llu, cartridge cache misses %u, stall clocks %u, lost frames %u, sound ticks %u\n", (unsigned long long)c_reads,
           (unsigned long long)e_writes, rd32(R_LYNX_MISSES), rd32(R_LYNX_STALLS), rd8(R_LYNX_LOST) | rd8(R_LYNX_LOST + 1) << 8,
           rd8(R_LYNX_AU_TICKS) | rd8(R_LYNX_AU_TICKS + 1) << 8);
    printf("%s\n", fails ? "FAIL" : "PASS");
    t->final();
    delete t;
    return fails ? 1 : 0;
}
