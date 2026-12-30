// SPDX-License-Identifier: GPL-3.0-or-later
// The host test of the Lynx core's library (lib/lynx.cc), built with the host's C++ compiler against the pinned SDK's include/ and the driver table of app/gateware.toml
// (`bash ci/lint.sh core:lynx`). A fake LibApi stands in for the base: the core's register window as an array, the DDR2 window, the file medium, the write-back service. No boot ROM or
// game of a third party is here: the check of the boot ROM is shown with a test pattern whose SHA-1 the test sets through lynx_boot_expect; the cartridges are made here.
//   L1  the library registers: its operations, its states, the export corehooks at major 1, a base of another major is refused
//   B1  S1: the boot ROM: wrong size and wrong content are refused (the message names the SHA-1 the machine expects, e4ed47fa...), nothing is loaded; the right one goes through
//       bios_addr / bios_data byte for byte
//   C1  .lnx: the image lies in the DDR2 window with its header, the first five words reach the machine (romw), a bank size between the standard ones is rounded up (the header
//       word changes, the image is repeated), two banks and more than 512 KB are refused with a reason, the rotation of the header turns the picture (Auto) or the setting does
//   C2  .lyx: the size goes to lynx.romsize, the image into the window, the first five words to the machine; a .o program (BS93) goes word by word through romw, not into the window
//   C3  the machine is held while the image goes in and runs after the release hook; an eject holds it again
//   E1  S8: the EEPROM from the header (type, width) or the settings, its contents from saves/<name>.eep into the window (0xFF without a file), a write of the game (eep_dirty moves)
//       marks the write-back service, whose writer puts the window's bytes into the file; the file then holds what the machine holds, and a second load reads it back. Negative
//       control: with the marking switched off (lynx_eeprom_break_on) the file does not hold the change, as the check says
//   V1  the System Mode setting writes VMODE b0 and asks the host for the row; the key table
#include "lynx_view.h"
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "libapi.h"
#include "libfmt.h"
#include "core_hooks.h"
#include "drvtab.h"

extern "C" int lynx_register(const LibApi *api, LibRecord *out);
extern "C" void lynx_boot_expect(const char *sha1_hex);
extern "C" void lynx_sha1_hex(const uint8_t *d, uint32_t n, char *out41);
extern "C" int lynx_eeprom_break_on;

static int fails;
#define CHECK(c) do { const bool ok_ = (c); printf("%s line %d: %s\n", ok_ ? "ok  " : "FAIL", __LINE__, #c); fails += !ok_; } while (0)
static uint32_t off(uint32_t addr) { return addr - DRV_ident_ADDR; }

// ---- the base, as far as the library uses it
static uint8_t regs[0x10000];
static uint8_t bios[1024];
static uint32_t bios_n, bios_addr;
struct Romw { uint32_t addr, data; };
static Romw romw[40000];
static uint32_t romw_n;
static int board_sys = -1;
static int view_turned = -1;                           // what the library asked of the host's layer (stands for lib/lynx_view.cc, which needs the base's Video)
void lynx_view(CoreCtx *, bool turned) { view_turned = turned; }
static bool xto_fail;                                  // the fake machine does not take a word: lynx.xto goes to 1
static uint8_t dwin[0x100000];            // the DDR2 window from 0x01000000 of the app's address space; the library's ROM_OFF is its start
static uint8_t io_rd(uint32_t r) { return r < sizeof regs ? regs[r] : 0; }
static void io_wr(uint32_t r, uint8_t v)
{
    if (r == off(DRV_lynx_bios_addr_ADDR)) { bios_addr = (bios_addr & 0x100) | v; regs[r] = v; }
    else if (r == off(DRV_lynx_bios_addr_ADDR) + 1) { bios_addr = (bios_addr & 0xFF) | (uint32_t)(v & 1) << 8; regs[r] = v; }
    else if (r == off(DRV_lynx_bios_data_ADDR)) { if (bios_addr < sizeof bios) bios[bios_addr] = v; bios_addr++; bios_n++; }
    else if (r == off(DRV_lynx_romw_go_ADDR)) {
        const uint32_t a = regs[off(DRV_lynx_romw_addr_ADDR)] | regs[off(DRV_lynx_romw_addr_ADDR) + 1] << 8 | regs[off(DRV_lynx_romw_addr_ADDR) + 2] << 16;
        const uint32_t d = regs[off(DRV_lynx_romw_data_ADDR)] | regs[off(DRV_lynx_romw_data_ADDR) + 1] << 8;
        if (romw_n < sizeof romw / sizeof romw[0]) romw[romw_n++] = { a, d };
        if (xto_fail) regs[off(DRV_lynx_xto_ADDR)] = 1;
    } else if (r < sizeof regs) regs[r] = v;
}
static void io_ddr_read(uint32_t o, void *p, uint32_t n) { memset(p, 0, n); if (o >= 0x01000000 && o + n <= 0x01000000 + sizeof dwin) memcpy(p, dwin + (o - 0x01000000), n); }
static void io_ddr_write(uint32_t o, const void *p, uint32_t n) { if (o >= 0x01000000 && o + n <= 0x01000000 + sizeof dwin) memcpy(dwin + (o - 0x01000000), p, n); }
static void board_video_set_system(int sys) { board_sys = sys; }

struct FakeFile { char path[160]; uint8_t *data; uint32_t n; };
static FakeFile files[32];
static FakeFile *ffind(const char *p) { for (auto &f : files) if (f.data && strcmp(f.path, p) == 0) return &f; return nullptr; }
static void fput(const char *p, const uint8_t *d, uint32_t n)
{
    FakeFile *f = ffind(p);
    if (!f) for (auto &x : files) if (!x.data) { f = &x; break; }
    free(f->data);
    f->data = (uint8_t *)malloc(n ? n : 1);
    memcpy(f->data, d, n);
    f->n = n;
    snprintf(f->path, sizeof f->path, "%s", p);
}
static bool fs_stat(const char *p, uint64_t *sz, bool *dir) { FakeFile *f = ffind(p); if (!f) return false; *sz = f->n; *dir = false; return true; }
static SvcFile *fs_open(const char *p, bool) { return (SvcFile *)ffind(p); }
static uint64_t fs_fsize(SvcFile *h) { return ((FakeFile *)h)->n; }
static bool fs_read(SvcFile *h, uint64_t o, void *b, uint32_t n) { FakeFile *f = (FakeFile *)h; if (o + n > f->n) return false; memcpy(b, f->data + o, n); return true; }
static void fs_close(SvcFile *) {}
static bool fs_save(const char *p, const void *b, uint32_t n) { fput(p, (const uint8_t *)b, n); return true; }
static bool ctx_core_folder(const char *sub, char *out, int n) { snprintf(out, (size_t)n, "/usb0/cores/lynx%s%s", sub ? "/" : "", sub ? sub : ""); return true; }
static void ctx_mount_notify(const char *) {}
static bool ctx_job_step() { return false; }
static bool ctx_job_cancelled() { return false; }
static void ctx_job_progress(int, const char *) {}
static uint32_t ctx_state() { return 0; }
static char dlg_text[2048];
static void dlg_message(const char *, const char *x) { snprintf(dlg_text, sizeof dlg_text, "%s", x); }

// the write-back service: the registered medium and its writer; the base calls the writer when something is marked
struct WbFile { uint8_t *data; uint32_t n; };
static SvcWbMedium wb_medium;
static char wb_path[300];
static bool wb_registered, wb_pending;
static int wb_register_medium(const SvcWbMedium *m) { wb_medium = *m; snprintf(wb_path, sizeof wb_path, "%s", m->path); wb_medium.path = wb_path; wb_registered = true; wb_pending = false; return SVCWB_OK; }
static int wb_unregister_medium() { wb_registered = false; return SVCWB_OK; }
static void wb_mark(uint32_t, uint32_t) { wb_pending = true; }
static bool wb_file_write(SvcWbFile *f, uint64_t o, const void *b, uint32_t n) { WbFile *w = (WbFile *)f; if (o + n > w->n) return false; memcpy(w->data + o, b, n); return true; }
// the base's part: write the pending change into the file (the file has the size of the EEPROM)
static bool wb_flush()
{
    if (!wb_registered || !wb_pending) return false;
    static uint8_t out[2048];
    WbFile w = { out, 2048 };
    char msg[64];
    if (wb_medium.write(wb_medium.user, nullptr, (SvcWbFile *)&w, nullptr, msg, sizeof msg) != 0) return false;
    const uint32_t t = regs[off(DRV_lynx_eep_type_ADDR)];
    fput(wb_medium.path, out, t == 1 ? 128 : t == 2 ? 256 : t == 3 ? 512 : t == 4 ? 1024 : 2048);
    wb_pending = false;
    return true;
}

static LibRecord rec;
static int run_op(const char *name, OpArgs &a, char *msg, int msglen)
{
    OpOut o;
    memset(&o, 0, sizeof o);
    o.msg = msg;
    o.msglen = msglen;
    for (int i = 0; i < rec.nops; i++)
        if (strcmp(rec.ops[i].name, name) == 0) return rec.ops[i].fn(0, a, o);
    return -1000;
}
static int call_path(const char *name, const char *path, char *msg, int msglen) { OpArgs a; memset(&a, 0, sizeof a); a.n = 1; a.sv[0] = path; return run_op(name, a, msg, msglen); }
static int call_blob(const char *name, const uint8_t *d, uint32_t n, char *msg, int msglen) { OpArgs a; memset(&a, 0, sizeof a); a.n = 1; a.pv[0] = d; a.nv[0] = n; return run_op(name, a, msg, msglen); }
static int call_int(const char *name, int v) { OpArgs a; char msg[64]; memset(&a, 0, sizeof a); a.n = 1; a.iv[0] = v; return run_op(name, a, msg, sizeof msg); }
static const char *state(const char *name) { for (int i = 0; i < rec.nstates; i++) if (strcmp(rec.states[i].name, name) == 0) return rec.states[i].get(0); return "?"; }
static const CoreHooks *hooks;
static void reset_media() { memset(regs, 0, sizeof regs); romw_n = 0; bios_n = 0; memset(dwin, 0, sizeof dwin); }

// a .lnx made here: the header with the fields, then `n` bytes of a pattern
static uint32_t make_lnx(uint8_t *f, uint32_t n, uint16_t bank0, uint16_t bank1, uint8_t rot, uint8_t eep)
{
    memset(f, 0, 64);
    memcpy(f, "LYNX", 4);
    f[4] = (uint8_t)bank0; f[5] = (uint8_t)(bank0 >> 8); f[6] = (uint8_t)bank1; f[7] = (uint8_t)(bank1 >> 8);
    f[8] = 1;
    snprintf((char *)f + 10, 32, "Test cartridge");
    f[58] = rot; f[60] = eep;
    for (uint32_t i = 0; i < n; i++) f[64 + i] = (uint8_t)(i * 7 + (i >> 8) * 3 + 1);
    return 64 + n;
}

int main()
{
    SvcIo io; SvcBoard board; SvcFs fs; SvcCtx ctx; SvcDlg dlg; SvcWb wb; LibApi api;
    memset(&io, 0, sizeof io); memset(&board, 0, sizeof board); memset(&fs, 0, sizeof fs); memset(&ctx, 0, sizeof ctx); memset(&dlg, 0, sizeof dlg);
    memset(&wb, 0, sizeof wb); memset(&api, 0, sizeof api); memset(&rec, 0, sizeof rec);
    io.size = sizeof io; io.rd = io_rd; io.wr = io_wr; io.ddr_write = io_ddr_write; io.ddr_read = io_ddr_read;
    board.size = sizeof board; board.video_set_system = board_video_set_system;
    api.struct_size = sizeof api; api.abi_major = U2A_ABI_MAJOR; api.abi_minor = U2A_BASE_MINOR;
    fs.size = sizeof fs; fs.stat = fs_stat; fs.open = fs_open; fs.fsize = fs_fsize; fs.read = fs_read; fs.close = fs_close; fs.save = fs_save;
    ctx.size = sizeof ctx; ctx.core_folder = ctx_core_folder; ctx.mount_notify = ctx_mount_notify; ctx.job_step = ctx_job_step; ctx.job_cancelled = ctx_job_cancelled;
    ctx.job_progress = ctx_job_progress; ctx.state = ctx_state;
    dlg.size = sizeof dlg; dlg.message = dlg_message;
    wb.size = sizeof wb; wb.register_medium = wb_register_medium; wb.unregister_medium = wb_unregister_medium; wb.mark = wb_mark; wb.file_write = wb_file_write;
    api.fs = &fs; api.ctx = &ctx; api.dlg = &dlg; api.io = &io; api.board = &board; api.wb = &wb;

    // L1
    CHECK(lynx_register(&api, &rec) == 0);
    const char *want[] = { "lynx.put_boot", "lynx.load", "lynx.poll", "lynx.set_rotation", "lynx.set_eeprom", "lynx.set_eeprom_width", "lynx.set_system", "lynx.save", "lynx.keytable" };
    bool all = true;
    for (const char *w : want) { bool f = false; for (int i = 0; i < rec.nops; i++) f |= strcmp(rec.ops[i].name, w) == 0; all &= f; }
    CHECK(all && rec.nstates == 3 && rec.nexport_list == 1 && strcmp(rec.export_list[0].name, "corehooks") == 0 && rec.export_list[0].major == 1);
    hooks = (const CoreHooks *)rec.export_list[0].table;
    LibApi bad = api;
    bad.abi_major = U2A_ABI_MAJOR + 1;
    LibRecord r2;
    memset(&r2, 0, sizeof r2);
    CHECK(lynx_register(&bad, &r2) != 0);

    // B1 (S1): the boot ROM
    char msg[240];
    uint8_t boot[512];
    for (int i = 0; i < 512; i++) boot[i] = (uint8_t)(i * 5 + 11);
    reset_media();
    CHECK(call_blob("lynx.put_boot", boot, 100, msg, sizeof msg) == OPE_FAILED && strstr(msg, "512 bytes") && bios_n == 0);
    CHECK(call_blob("lynx.put_boot", boot, 512, msg, sizeof msg) == OPE_FAILED && strstr(msg, "e4ed47fae31693e016b081c6bda48da5b70d7ccb") && strstr(msg, "SHA-1") && bios_n == 0);
    char sum[41];
    lynx_sha1_hex(boot, 512, sum);
    lynx_boot_expect(sum);
    regs[off(DRV_lynx_run_ADDR)] = 1;
    CHECK(call_blob("lynx.put_boot", boot, 512, msg, sizeof msg) == OPE_OK && bios_n == 512 && memcmp(bios, boot, 512) == 0 && regs[off(DRV_lynx_run_ADDR)] == 1);

    // C1: .lnx
    static uint8_t img[600 * 1024];
    reset_media();
    uint32_t n = make_lnx(img, 128 * 1024, 0x0200, 0, 1, 0x81);
    fput("/usb0/games/a.lnx", img, n);
    CHECK(call_path("lynx.load", "/usb0/games/a.lnx", msg, sizeof msg) == OPE_OK);
    CHECK(memcmp(dwin, img, n) == 0 && strcmp(state("lynx.cartridge"), "a.lnx") == 0);
    CHECK(romw_n == 5 && romw[0].addr == 0 && romw[0].data == ('L' | 'Y' << 8) && romw[1].data == ('N' | 'X' << 8) && romw[2].addr == 4 && romw[2].data == 0x0200);
    CHECK(regs[off(DRV_lynx_rot_ADDR)] == 1);                                   // Auto: the header's left
    CHECK(regs[off(DRV_lynx_run_ADDR)] == 0);                                   // held until the release hook
    CHECK(hooks->release(msg, sizeof msg) == 0 && regs[off(DRV_lynx_run_ADDR)] == 1 && !(regs[off(DRV_machine_ctrl_ADDR)] & 1));
    call_int("lynx.set_rotation", 3);
    CHECK(regs[off(DRV_lynx_rot_ADDR)] == 2);                                   // the setting: right
    CHECK(view_turned == 1);                                                    // ... and the layer is cut to 102 x 160 with it
    call_int("lynx.set_rotation", 1);
    CHECK(regs[off(DRV_lynx_rot_ADDR)] == 0);
    CHECK(view_turned == 0);
    call_int("lynx.set_rotation", 0);
    CHECK(hooks->init(msg, sizeof msg) == 0 && (regs[off(DRV_machine_ctrl_ADDR)] & 1));
    // a bank of 160 KB: the header word becomes 256 KB, the image is repeated to it
    reset_media();
    n = make_lnx(img, 160 * 1024, 0x0280, 0, 0, 0);
    fput("/usb0/games/b.lnx", img, n);
    CHECK(call_path("lynx.load", "/usb0/games/b.lnx", msg, sizeof msg) == OPE_OK && romw[2].data == 0x0400);
    CHECK(memcmp(dwin, img, n) == 0 && memcmp(dwin + 64 + 160 * 1024, img + 64, 96 * 1024) == 0);
    // a file shorter than its bank keeps the header's page size (T399): 40 KB with 1024 bytes a page is a bank of 256 KB, the image repeated to it
    reset_media();
    n = make_lnx(img, 40 * 1024, 0x0400, 0, 0, 0);
    fput("/usb0/games/s.lnx", img, n);
    CHECK(call_path("lynx.load", "/usb0/games/s.lnx", msg, sizeof msg) == OPE_OK && romw[2].data == 0x0400);
    CHECK(memcmp(dwin + 64 + 40 * 1024, img + 64, 40 * 1024) == 0 && memcmp(dwin + 64 + 240 * 1024, img + 64, 16 * 1024) == 0);
    // without a page size the bank comes from the file's length
    reset_media();
    n = make_lnx(img, 100 * 1024, 0, 0, 0, 0);
    fput("/usb0/games/n.lnx", img, n);
    CHECK(call_path("lynx.load", "/usb0/games/n.lnx", msg, sizeof msg) == OPE_OK && romw[2].data == 0x0200);
    // refused: two banks, too large, missing
    reset_media();
    n = make_lnx(img, 64 * 1024, 0x0100, 0x0100, 0, 0);
    fput("/usb0/games/c.lnx", img, n);
    CHECK(call_path("lynx.load", "/usb0/games/c.lnx", msg, sizeof msg) == OPE_FAILED && strstr(msg, "two banks") && romw_n == 0);
    n = make_lnx(img, 560 * 1024, 0x0000, 0, 0, 0);
    fput("/usb0/games/d.lnx", img, n);
    CHECK(call_path("lynx.load", "/usb0/games/d.lnx", msg, sizeof msg) == OPE_FAILED && strstr(msg, "512 KB") && romw_n == 0);
    CHECK(call_path("lynx.load", "/usb0/games/none.lnx", msg, sizeof msg) == OPE_FAILED);
    // C3: an eject holds the machine and empties the slot
    reset_media();
    n = make_lnx(img, 64 * 1024, 0x0100, 0, 0, 0);
    fput("/usb0/games/e.lnx", img, n);
    regs[off(DRV_lynx_run_ADDR)] = 1;
    CHECK(call_path("lynx.load", "/usb0/games/e.lnx", msg, sizeof msg) == OPE_OK && regs[off(DRV_lynx_run_ADDR)] == 1);      // a cartridge that replaces one runs at once
    CHECK(hooks->slot_eject(0, msg, sizeof msg) == 0 && regs[off(DRV_lynx_run_ADDR)] == 0 && state("lynx.cartridge")[0] == 0);

    // the machine's clock does not run: the header words are not taken (lynx.xto), the load says so and leaves the slot empty
    reset_media();
    xto_fail = true;
    n = make_lnx(img, 64 * 1024, 0x0100, 0, 0, 0);
    fput("/usb0/games/x.lnx", img, n);
    CHECK(call_path("lynx.load", "/usb0/games/x.lnx", msg, sizeof msg) == OPE_FAILED && strstr(msg, "did not take") && state("lynx.cartridge")[0] == 0);
    xto_fail = false;

    // C2: .lyx and .o
    reset_media();
    uint8_t lyx[300];
    for (int i = 0; i < 300; i++) lyx[i] = (uint8_t)(i * 3 + 5);
    fput("/usb0/games/f.lyx", lyx, 300);
    CHECK(call_path("lynx.load", "/usb0/games/f.lyx", msg, sizeof msg) == OPE_OK && regs[off(DRV_lynx_romsize_ADDR)] == (300 & 0xFF) && regs[off(DRV_lynx_romsize_ADDR) + 1] == 1);
    CHECK(memcmp(dwin, lyx, 300) == 0 && romw_n == 5 && romw[4].addr == 8 && romw[4].data == (uint32_t)(lyx[8] | lyx[9] << 8));
    CHECK(dwin[300] == lyx[0]);                                     // repeated to the bank
    reset_media();
    uint8_t bs[130];
    memset(bs, 0, sizeof bs);
    bs[0] = 0x80; bs[1] = 0x08; bs[2] = 0x00; bs[3] = 0x04; bs[4] = 0x00; bs[5] = 120; memcpy(bs + 6, "BS93", 4);
    for (int i = 10; i < 130; i++) bs[i] = (uint8_t)i;
    fput("/usb0/games/g.o", bs, 130);
    CHECK(call_path("lynx.load", "/usb0/games/g.o", msg, sizeof msg) == OPE_OK && romw_n == 65 && romw[64].addr == 128 && romw[0].data == 0x0880 && dwin[0] == 0 && dwin[10] == 0);

    // E1 (S8): the EEPROM
    reset_media();
    for (auto &f : files) if (strstr(f.path, "/saves/")) { free(f.data); f.data = nullptr; }
    n = make_lnx(img, 128 * 1024, 0x0200, 0, 0, 0x81);                          // 93C46, 8 bit
    fput("/usb0/games/h.lnx", img, n);
    CHECK(call_path("lynx.load", "/usb0/games/h.lnx", msg, sizeof msg) == OPE_OK);
    CHECK(regs[off(DRV_lynx_eep_type_ADDR)] == 1 && regs[off(DRV_lynx_eep_org8_ADDR)] == 1 && strstr(state("lynx.eeprom"), "93C46") && wb_registered);
    CHECK(strstr(wb_medium.path, "/saves/h.eep") != nullptr);
    CHECK(regs[off(DRV_lynx_eeprom_ADDR)] == 0xFF && regs[off(DRV_lynx_eeprom_ADDR) + 127] == 0xFF);   // no file: erased
    // the game writes: the window changes and the counter moves
    regs[off(DRV_lynx_eeprom_ADDR) + 3] = 0x5A;
    regs[off(DRV_lynx_eep_dirty_ADDR)] = 2;
    OpArgs none;
    memset(&none, 0, sizeof none);
    run_op("lynx.poll", none, msg, sizeof msg);
    CHECK(wb_pending && wb_flush());
    FakeFile *ef = ffind(wb_medium.path);
    CHECK(ef && ef->n == 128 && ef->data[3] == 0x5A && memcmp(ef->data, regs + off(DRV_lynx_eeprom_ADDR), 128) == 0);        // the file holds what the machine holds
    // a second load of the same game reads the file back into the window
    memset(regs + off(DRV_lynx_eeprom_ADDR), 0xFF, 2048);
    CHECK(call_path("lynx.load", "/usb0/games/h.lnx", msg, sizeof msg) == OPE_OK && regs[off(DRV_lynx_eeprom_ADDR) + 3] == 0x5A);
    // the negative control: a build that does not mark the file leaves the file as it was
    lynx_eeprom_break_on = 1;
    regs[off(DRV_lynx_eeprom_ADDR) + 9] = 0x77;
    regs[off(DRV_lynx_eep_dirty_ADDR)] = 3;
    run_op("lynx.poll", none, msg, sizeof msg);
    const bool pending = wb_pending;
    wb_flush();
    ef = ffind(wb_medium.path);
    CHECK(!pending && ef && ef->data[9] != 0x77);                               // the control: without the mark the file does NOT hold the change
    lynx_eeprom_break_on = 0;
    // the settings: none, 93C86 16 bit
    call_int("lynx.set_eeprom", 1);
    CHECK(regs[off(DRV_lynx_eep_type_ADDR)] == 0 && !wb_registered);
    call_int("lynx.set_eeprom", 6);
    call_int("lynx.set_eeprom_width", 2);
    CHECK(regs[off(DRV_lynx_eep_type_ADDR)] == 5 && regs[off(DRV_lynx_eep_org8_ADDR)] == 0 && wb_registered);
    call_int("lynx.set_eeprom", 0);
    call_int("lynx.set_eeprom_width", 0);
    // a cartridge without an EEPROM byte: no EEPROM, no file
    n = make_lnx(img, 64 * 1024, 0x0100, 0, 0, 0);
    fput("/usb0/games/i.lnx", img, n);
    CHECK(call_path("lynx.load", "/usb0/games/i.lnx", msg, sizeof msg) == OPE_OK && regs[off(DRV_lynx_eep_type_ADDR)] == 0 && !wb_registered);

    // V1 and the key table
    call_int("lynx.set_system", 1);
    CHECK(board_sys == 1 && regs[off(DRV_machine_vmode_ADDR)] == 1);
    call_int("lynx.set_system", 0);
    CHECK(board_sys == 0 && regs[off(DRV_machine_vmode_ADDR)] == 0);
    CHECK(call_path("lynx.keytable", "", msg, sizeof msg) == OPE_OK && strstr(dlg_text, "F1") && strstr(dlg_text, "Pause"));

    printf("%s\n", fails ? "FAIL" : "PASS");
    return fails ? 1 : 0;
}
