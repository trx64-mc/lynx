// SPDX-License-Identifier: GPL-3.0-or-later
// The code of the Atari Lynx core (the library `lynx` of app/sdk.toml, the hooks desc.toml names). Made from the example core's file (cores/example/app/lib/example.cc) and
// the Game Boy Advance core's library (the cartridge job, the mount slot, the write-back of a save), changed for the Lynx (T361). Owned by this core.
//   lynx.put_boot   the boot ROM (512 bytes, the person's own file roms/lynxboot.img): size and SHA-1 checked, a file that is not the dump is refused with the SHA-1 the
//                   machine expects; the bytes go into the machine through lynx.bios_addr / lynx.bios_data
//   lynx.load PATH  a cartridge: .lnx (64 byte header: bank size, rotation, EEPROM), .lyx (no header) or .o (a BS93 program, no cartridge); the image into the DDR2 at
//                   0x02000000, the header's first five words to the machine, the EEPROM from saves/<name>.eep, the cache flushed, the machine runs. The menu's job of "Play"
//                   (desc.toml job = true) steps it with a percentage and <- to cancel (SDK base 4.2)
//   lynx.poll       every 100 ms: the host's layer follows the picture's turn (lynx_view.cc); the EEPROM's write counter moved: the file is marked for the base's write-back service (setting "Save Changed Cartridge")
//   lynx.set_rotation, set_eeprom, set_eeprom_width, set_system   the settings
//   lynx.keytable, lynx.save (the picture as a BMP file), states lynx.cartridge, lynx.eeprom
// A cartridge is a bank of 64, 128, 256 or 512 KB (cart.vhd of the source core takes no other, one bank only): a header that names two banks or more than 512 KB is refused with
// the reason; a bank size between the four is rounded up (the header word the machine sees is changed, the image is repeated to the size, as a smaller ROM's address lines wrap).
// Registers: drvtab.h from gateware.toml (DRV_<block>_<property>_ADDR), relative to the core window; the layout is rtl/lynx_cregs.v's.
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include "libapi.h"
#include "libfmt.h"
#include "core_hooks.h"
#include "drvtab.h"
#include "bmp.h"
#include "lynx_view.h"

extern "C" int lynx_eeprom_break_on;              // the negative control of the host test (S8): a build that does not mark the EEPROM's file must fail it
int lynx_eeprom_break_on = 0;

namespace {

const LibApi *g_api;

enum : uint32_t {
    W = 160, H = 160, ROW = W * 2, DDR_WINDOW = 0x01000000, ROM_OFF = 0x01000000, ROM_MAX = 512u << 10, HDR = 64, BOOT_BYTES = 512,
    PIC_W = 160, PIC_H = 102,
};
uint8_t g_file[BMP565_HEADER + ROW * H];
uint8_t g_buf[8192];
char g_frames[16];

uint32_t reg(uint32_t addr) { return addr - DRV_ident_ADDR; }
uint8_t rd8(uint32_t addr, uint32_t i = 0) { return g_api->io->rd(reg(addr) + i); }
void wr8(uint32_t addr, uint8_t v, uint32_t i = 0) { g_api->io->wr(reg(addr) + i, v); }
uint32_t rd32(uint32_t addr)
{
    uint32_t v = 0;
    for (int i = 3; i >= 0; i--) v = (v << 8) | rd8(addr, (uint32_t)i);
    return v;
}
void wr16(uint32_t addr, uint32_t v) { wr8(addr, (uint8_t)v, 0); wr8(addr, (uint8_t)(v >> 8), 1); }
void wr32(uint32_t addr, uint32_t v) { for (uint32_t i = 0; i < 4; i++) wr8(addr, (uint8_t)(v >> (8 * i)), i); }

int fail(OpOut &o, const char *why, const char *what = nullptr)
{
    int p = 0;
    str_add(o.msg, o.msglen, &p, why);
    if (what) str_add(o.msg, o.msglen, &p, what);
    return OPE_FAILED;
}

// ---------------------------------------------------------------- SHA-1 (FIPS 180-4), for the check of the boot ROM
uint32_t rol(uint32_t v, int s) { return (v << s) | (v >> (32 - s)); }
void sha1(const uint8_t *data, uint32_t len, uint8_t out[20])
{
    uint32_t h[5] = { 0x67452301u, 0xEFCDAB89u, 0x98BADCFEu, 0x10325476u, 0xC3D2E1F0u };
    uint8_t blk[128];
    uint32_t done = 0;
    for (;;) {
        const uint8_t *p;
        uint32_t nblk = 1;
        if (len - done >= 64) p = data + done;
        else {
            const uint32_t rest = len - done;
            memcpy(blk, data + done, rest);
            blk[rest] = 0x80;
            nblk = rest + 1 + 8 <= 64 ? 1 : 2;
            memset(blk + rest + 1, 0, nblk * 64 - rest - 1);
            const uint64_t bits = (uint64_t)len * 8;
            for (int k = 0; k < 8; k++) blk[nblk * 64 - 1 - k] = (uint8_t)(bits >> (8 * k));
            p = blk;
        }
        for (uint32_t b = 0; b < nblk; b++, p += 64) {
            uint32_t w[80];
            for (int i = 0; i < 16; i++) w[i] = (uint32_t)p[4 * i] << 24 | (uint32_t)p[4 * i + 1] << 16 | (uint32_t)p[4 * i + 2] << 8 | p[4 * i + 3];
            for (int i = 16; i < 80; i++) w[i] = rol(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
            uint32_t a = h[0], bb = h[1], c = h[2], d = h[3], e = h[4];
            for (int i = 0; i < 80; i++) {
                uint32_t f, k;
                if (i < 20) { f = (bb & c) | (~bb & d); k = 0x5A827999u; }
                else if (i < 40) { f = bb ^ c ^ d; k = 0x6ED9EBA1u; }
                else if (i < 60) { f = (bb & c) | (bb & d) | (c & d); k = 0x8F1BBCDCu; }
                else { f = bb ^ c ^ d; k = 0xCA62C1D6u; }
                const uint32_t t = rol(a, 5) + f + e + k + w[i];
                e = d; d = c; c = rol(bb, 30); bb = a; a = t;
            }
            h[0] += a; h[1] += bb; h[2] += c; h[3] += d; h[4] += e;
        }
        if (len - done < 64) break;
        done += 64;
    }
    for (int k = 0; k < 20; k++) out[k] = (uint8_t)(h[k / 4] >> (24 - 8 * (k % 4)));
}
void hex(char *dst, const uint8_t *h)
{
    static const char d[] = "0123456789abcdef";
    for (int k = 0; k < 20; k++) { dst[2 * k] = d[h[k] >> 4]; dst[2 * k + 1] = d[h[k] & 15]; }
    dst[40] = 0;
}

// ---------------------------------------------------------------- the boot ROM (S1)
const char *boot_sha1 = "e4ed47fae31693e016b081c6bda48da5b70d7ccb";     // the Lynx's boot ROM: the dump every emulator asks for, 512 bytes
bool g_boot_ok;
int put_boot(CoreCtx *, const OpArgs &a, OpOut &o)
{
    if (!g_api->io) return fail(o, "No register window");
    if (a.len(0) != BOOT_BYTES) return fail(o, "The Lynx boot ROM (lynxboot.img) must be 512 bytes");
    uint8_t h[20];
    sha1(a.p(0), a.len(0), h);
    char got[41];
    hex(got, h);
    if (strcmp(got, boot_sha1) != 0) {
        int p = 0;
        str_add(o.msg, o.msglen, &p, "The boot ROM is not the dump: SHA-1 ");
        str_add(o.msg, o.msglen, &p, got);
        str_add(o.msg, o.msglen, &p, ", expected ");
        str_add(o.msg, o.msglen, &p, boot_sha1);
        return OPE_FAILED;
    }
    const uint8_t run = rd8(DRV_lynx_run_ADDR);
    wr8(DRV_lynx_run_ADDR, 0);
    wr8(DRV_lynx_xto_ADDR, 0);
    wr16(DRV_lynx_bios_addr_ADDR, 0);
    for (uint32_t i = 0; i < BOOT_BYTES; i++) wr8(DRV_lynx_bios_data_ADDR, a.p(0)[i]);
    wr8(DRV_lynx_run_ADDR, run);
    if (rd8(DRV_lynx_xto_ADDR)) return fail(o, "The machine did not take the boot ROM (its clock does not run)");
    g_boot_ok = true;
    return OPE_OK;
}

// ---------------------------------------------------------------- the cartridge
enum Kind : uint8_t { K_NONE, K_LNX, K_LYX, K_BS93 };
struct Cart {
    bool loaded;
    Kind kind;
    uint8_t rot;                                        // the header's rotation: 0 none, 1 left, 2 right
    uint8_t hdr_eep;                                    // the header's EEPROM byte: b2:0 type, b7 8 bit
    uint32_t size;                                      // the file
    char name[96], path[260], save_path[300];
};
Cart g_cart;
int g_set_rot, g_set_eep, g_set_width;                  // the settings: 0 = Auto
uint8_t g_eep_type, g_eep_org8;                         // what the machine has now
uint32_t g_eep_size;                                    // the contents' bytes
uint16_t g_eep_dirty;
bool g_wb, g_wb_later;
char g_eep_note[64] = "None";

bool restoring() { return g_api->ctx && (g_api->ctx->state() & CTX_MEDIA_RESTORING); }
void slot_emptied() { if (g_api->ctx) g_api->ctx->mount_notify("Cartridge"); }

void set_rotation()
{
    const int r = g_set_rot == 0 ? (g_cart.loaded ? g_cart.rot : 0) : g_set_rot - 1;
    wr8(DRV_lynx_rot_ADDR, (uint8_t)(r == 1 || r == 2 ? r : 0));
}

// the EEPROM: type and width from the settings or the header; its contents from saves/<name>.eep (0xFF without)
void eep_path()
{
    g_cart.save_path[0] = 0;
    char dir[200];
    if (!g_eep_size || !g_api->ctx || !g_api->ctx->core_folder("saves", dir, sizeof dir)) return;
    int q = 0;
    str_add(g_cart.save_path, sizeof g_cart.save_path, &q, dir);
    str_add(g_cart.save_path, sizeof g_cart.save_path, &q, "/");
    const int stem = q;
    str_add(g_cart.save_path, sizeof g_cart.save_path, &q, g_cart.name);
    for (int i = q - 1; i > stem; i--) if (g_cart.save_path[i] == '.') { g_cart.save_path[i] = 0; q = i; break; }
    str_add(g_cart.save_path, sizeof g_cart.save_path, &q, ".eep");
}
int writer(void *, SvcWbFile *, SvcWbFile *out, const SvcWbDirty *, char *msg, int msglen)
{
    for (uint32_t off = 0; off < g_eep_size; off += 64) {
        for (uint32_t i = 0; i < 64; i++) g_buf[i] = rd8(DRV_lynx_eeprom_ADDR, off + i);
        if (!g_api->wb->file_write(out, off, g_buf, 64)) {
            int p = 0;
            str_add(msg, msglen, &p, "The EEPROM file could not be written");
            return 1;
        }
    }
    return 0;
}
void wb_register()
{
    g_wb_later = false;
    if (!g_cart.save_path[0]) return;
    SvcWbMedium m = { (uint32_t)sizeof(SvcWbMedium), g_cart.save_path, g_cart.name, writer, nullptr, true, nullptr };
    const int r = g_api->wb ? g_api->wb->register_medium(&m) : SVCWB_E_NOSERVICE;
    g_wb = r == SVCWB_OK;
    g_wb_later = r == SVCWB_E_NOSERVICE;
}
void wb_drop()
{
    if (g_wb) { g_api->wb->unregister_medium(); g_wb = false; }
    g_wb_later = false;
}
// type and width in force, the contents in the machine, the file with the write-back service
void eep_configure()
{
    wb_drop();
    uint8_t type = 0, org8 = 0;
    if (g_cart.loaded) {
        type = g_set_eep == 0 ? (uint8_t)(g_cart.hdr_eep & 7) : g_set_eep == 1 ? 0 : (uint8_t)(g_set_eep - 1);
        if (type > 5) type = 0;
        org8 = g_set_width == 0 ? (uint8_t)(g_cart.hdr_eep >> 7 & 1) : (uint8_t)(g_set_width == 1);
    }
    g_eep_type = type;
    g_eep_org8 = org8;
    g_eep_size = type == 0 ? 0 : type == 1 ? 128 : type == 2 ? 256 : type == 3 ? 512 : type == 4 ? 1024 : 2048;
    wr8(DRV_lynx_eep_type_ADDR, type);
    wr8(DRV_lynx_eep_org8_ADDR, org8);
    g_eep_note[0] = 0;
    int p = 0;
    if (!type) { str_add(g_eep_note, sizeof g_eep_note, &p, "None"); return; }
    static const char *const names[] = { "", "93C46", "93C56", "93C66", "93C76", "93C86" };
    str_add(g_eep_note, sizeof g_eep_note, &p, names[type]);
    str_add(g_eep_note, sizeof g_eep_note, &p, org8 ? " (8 bit)" : " (16 bit)");
    eep_path();
    memset(g_buf, 0xFF, 64);
    SvcFile *f = g_cart.save_path[0] && g_api->fs ? g_api->fs->open(g_cart.save_path, false) : nullptr;
    const uint64_t fs = f ? g_api->fs->fsize(f) : 0;
    for (uint32_t off = 0; off < 2048; off += 64) {
        uint8_t line[64];
        memset(line, 0xFF, sizeof line);
        if (f && off < g_eep_size && off < fs) {
            const uint32_t n = fs - off < 64 ? (uint32_t)(fs - off) : 64;
            if (!g_api->fs->read(f, off, line, n)) memset(line, 0xFF, sizeof line);
        }
        for (uint32_t i = 0; i < 64; i++) wr8(DRV_lynx_eeprom_ADDR, line[i], off + i);
    }
    if (f) g_api->fs->close(f);
    g_eep_dirty = (uint16_t)(rd8(DRV_lynx_eep_dirty_ADDR) | rd8(DRV_lynx_eep_dirty_ADDR, 1) << 8);
    wb_register();
}

// ---- lynx.load in steps (the GBA core's job: a cartridge half in is no medium, the machine is held and the slot answers 0)
enum : uint32_t { STEP_BYTES = 128u << 10 };
struct Job {
    bool on, replaces;
    SvcFile *f;
    uint32_t off, total, data_len, bank;                // total: the bytes the loop moves (the file; a .lnx's header is in it)
    Cart c;
};
Job g_job;
bool same(const char *a, const char *b)
{
    while (*a && *a == *b) { a++; b++; }
    return *a == *b;
}
void job_close()
{
    if (g_job.f) g_api->fs->close(g_job.f);
    g_job = Job{};
}
void load_drop()
{
    if (!g_job.on) return;
    job_close();
    slot_emptied();
}
uint32_t le16(const uint8_t *p) { return p[0] | (uint32_t)p[1] << 8; }

int load_begin(const char *path, OpOut &o)
{
    if (!g_api->io || !g_api->fs) return fail(o, "No register window or file service");
    if (strlen(path) >= sizeof g_cart.path) return fail(o, "The path is too long: ", path);
    SvcFile *f = g_api->fs->open(path, false);
    if (!f) return fail(o, "Cannot open ", path);
    const uint64_t size = g_api->fs->fsize(f);
    uint8_t h[HDR];
    memset(h, 0, sizeof h);
    if (size < 16 || !g_api->fs->read(f, 0, h, size < HDR ? (uint32_t)size : HDR)) { g_api->fs->close(f); return fail(o, "Cannot read ", path); }
    Job j = Job{};
    j.c.size = (uint32_t)size;
    if (h[0] == 'L' && h[1] == 'Y' && h[2] == 'N' && h[3] == 'X') {
        j.c.kind = K_LNX;
        const uint32_t b0 = le16(h + 4) * 256u, b1 = le16(h + 6) * 256u;
        if (b1 != 0) { g_api->fs->close(f); return fail(o, "Not supported: a cartridge with two banks (the machine core reads bank 0 only)"); }
        if (size < HDR + 256 || size - HDR > ROM_MAX || b0 > ROM_MAX) { g_api->fs->close(f); return fail(o, "Not supported: a cartridge larger than 512 KB (the machine core reads 512 KB at most)"); }
        j.data_len = (uint32_t)size - HDR;
        j.total = (uint32_t)size;
        // the bank is the header's (256 pages of the header's page size), also when the file holds less: the page size is how the machine addresses the blocks
        const uint32_t bank = b0 ? b0 : j.data_len;
        uint32_t r = 64u << 10;
        while (r < bank && r < ROM_MAX) r <<= 1;
        j.bank = r;
        j.c.rot = h[58] <= 2 ? h[58] : 0;
        j.c.hdr_eep = h[60];
    } else if (h[0] == 0x80 && h[1] == 0x08 && h[6] == 'B' && h[7] == 'S' && h[8] == '9' && h[9] == '3') {
        j.c.kind = K_BS93;
        if (size > 65536 + 10) { g_api->fs->close(f); return fail(o, "Not a BS93 program (more than 64 KB)"); }
        j.data_len = j.total = (uint32_t)size;
    } else {
        j.c.kind = K_LYX;
        if (size > ROM_MAX) { g_api->fs->close(f); return fail(o, "Not supported: a cartridge larger than 512 KB (the machine core reads 512 KB at most)"); }
        j.data_len = j.total = (uint32_t)size;
        uint32_t r = 64u << 10;
        while (r < size && r < ROM_MAX) r <<= 1;
        j.bank = r;
    }
    // the old cartridge's save goes out before the machine is reset (setting Auto; Ask and Off drop it, as the base's own media)
    wb_drop();
    wr8(DRV_lynx_xto_ADDR, 0);
    j.replaces = g_cart.loaded;
    wr8(DRV_lynx_run_ADDR, 0);                                  // held in reset
    g_cart.loaded = false;
    int p = 0;
    str_add(j.c.path, sizeof j.c.path, &p, path);
    const char *base = path;
    for (const char *s = path; *s; s++) if (*s == '/') base = s + 1;
    p = 0;
    str_add(j.c.name, sizeof j.c.name, &p, base);
    j.f = f;
    j.on = true;
    g_job = j;
    return OPE_OK;
}
// one word of the image to the machine's header test (and, for a BS93 program, the bytes into its RAM)
void romw(uint32_t addr, uint32_t word)
{
    wr16(DRV_lynx_romw_data_ADDR, word);
    wr8(DRV_lynx_romw_addr_ADDR, (uint8_t)addr, 0);
    wr8(DRV_lynx_romw_addr_ADDR, (uint8_t)(addr >> 8), 1);
    wr8(DRV_lynx_romw_addr_ADDR, (uint8_t)(addr >> 16), 2);
    wr8(DRV_lynx_romw_go_ADDR, 1);
}
int load_chunk(uint32_t budget, OpOut &o)
{
    Job &j = g_job;
    const uint32_t end = j.total - j.off > budget ? j.off + budget : j.total;
    for (uint32_t off = j.off; off < end; off += sizeof g_buf) {
        const uint32_t n = end - off < sizeof g_buf ? end - off : (uint32_t)sizeof g_buf;
        if (!g_api->fs->read(j.f, off, g_buf, n)) {
            char path[sizeof j.c.path];
            memcpy(path, j.c.path, sizeof path);
            load_drop();
            return fail(o, "Cannot read ", path);
        }
        if (j.c.kind == K_BS93) {
            for (uint32_t i = 0; i < n; i += 2) romw(off + i, g_buf[i] | (uint32_t)(i + 1 < n ? g_buf[i + 1] : 0) << 8);
        } else {
            g_api->io->ddr_write(ROM_OFF + off, g_buf, n);
        }
    }
    j.off = end;
    return OPE_OK;
}
int load_finish(OpOut &o)
{
    g_api->fs->close(g_job.f);
    g_job.f = nullptr;
    g_job.on = false;
    Cart c = g_job.c;
    c.loaded = true;
    const bool replaces = g_job.replaces;
    const uint32_t data_len = g_job.data_len, bank = g_job.bank;
    if (c.kind != K_BS93) {
        // an image shorter than its bank is repeated to the bank's size (the lines of a smaller ROM wrap); the .lnx header is part of the file at the window's start
        const uint32_t hdr = c.kind == K_LNX ? HDR : 0;
        for (uint32_t off = data_len; off < bank;) {
            uint32_t n = bank - off < sizeof g_buf ? bank - off : (uint32_t)sizeof g_buf;
            const uint32_t src = off % data_len;
            if (src + n > data_len) n = data_len - src;
            g_api->io->ddr_read(ROM_OFF + hdr + src, g_buf, n);
            g_api->io->ddr_write(ROM_OFF + hdr + off, g_buf, n);
            off += n;
        }
        // the first five words: the header test (header.vhd) takes the kind and the bank size from them
        uint8_t w[10];
        g_api->io->ddr_read(ROM_OFF, w, 10);
        if (c.kind == K_LNX) { w[4] = (uint8_t)(bank >> 8 & 0xFF); w[5] = (uint8_t)(bank >> 16); }
        if (c.kind == K_LYX) wr32(DRV_lynx_romsize_ADDR, c.size);
        for (uint32_t i = 0; i < 5; i++) romw(i * 2, w[i * 2] | (uint32_t)w[i * 2 + 1] << 8);
    }
    wr8(DRV_lynx_flush_ADDR, 1);
    if (rd8(DRV_lynx_xto_ADDR)) {
        slot_emptied();
        return fail(o, "The machine did not take the cartridge's header (its clock does not run)");
    }
    g_cart = c;
    set_rotation();
    eep_configure();
    if (g_api->ctx) g_api->ctx->mount_notify("Cartridge");
    if (replaces && !restoring()) wr8(DRV_lynx_run_ADDR, 1);
    int r = 0;
    str_add(o.msg, o.msglen, &r, "Atari Lynx: ");
    str_add(o.msg, o.msglen, &r, c.name);
    str_add(o.msg, o.msglen, &r, c.kind == K_BS93 ? " (program)" : " (cartridge)");
    return OPE_OK;
}
int load(const char *path, bool step, bool cancel, OpOut &o, bool *more)
{
    *more = false;
    if (cancel) { load_drop(); return OPE_OK; }
    if (!(step && g_job.on && same(path, g_job.c.path))) {
        load_drop();
        const int r = load_begin(path, o);
        if (r != OPE_OK) return r;
    }
    const int r = load_chunk(step ? (uint32_t)STEP_BYTES : (uint32_t)ROM_MAX + 65536, o);
    if (r != OPE_OK) return r;
    if (g_job.off < g_job.total) {
        g_api->ctx->job_progress((int)((uint64_t)g_job.off * 100 / g_job.total), g_job.c.path);
        *more = true;
        return OPE_OK;
    }
    return load_finish(o);
}
bool stepped() { return g_api->ctx && g_api->ctx->job_step(); }
bool cancelled(bool step) { return step && g_api->ctx->job_cancelled(); }
int op_load(CoreCtx *, const OpArgs &a, OpOut &o)
{
    const bool step = stepped();
    bool more;
    const int r = load(a.s(0), step, cancelled(step), o, &more);
    o.more = more;
    return r;
}

int op_poll(CoreCtx *c, const OpArgs &, OpOut &)
{
    if (!g_api->io) return OPE_OK;
    lynx_view(c, rd8(DRV_lynx_rot_ADDR) != 0);          // a loaded cartridge may turn the picture; a new video mode lays it out again
    if (!g_cart.loaded) return OPE_OK;
    if (g_wb_later) wb_register();
    if (g_eep_size) {
        const uint16_t d = (uint16_t)(rd8(DRV_lynx_eep_dirty_ADDR) | rd8(DRV_lynx_eep_dirty_ADDR, 1) << 8);
        if (d != g_eep_dirty) {
            g_eep_dirty = d;
            if (g_wb && !lynx_eeprom_break_on) g_api->wb->mark(0, g_eep_size);
        }
    }
    return OPE_OK;
}

// ---------------------------------------------------------------- settings
int set_rotation_op(CoreCtx *c, const OpArgs &a, OpOut &) { const int v = a.i(0); g_set_rot = v < 0 || v > 3 ? 0 : v; if (g_api->io) { set_rotation(); lynx_view(c, rd8(DRV_lynx_rot_ADDR) != 0); } return OPE_OK; }
int set_eeprom_op(CoreCtx *, const OpArgs &a, OpOut &) { const int v = a.i(0); g_set_eep = v < 0 || v > 6 ? 0 : v; if (g_api->io && g_cart.loaded) eep_configure(); return OPE_OK; }
int set_width_op(CoreCtx *, const OpArgs &a, OpOut &) { const int v = a.i(0); g_set_width = v < 0 || v > 2 ? 0 : v; if (g_api->io && g_cart.loaded) eep_configure(); return OPE_OK; }

// The System Mode of the host's outputs and the raster that goes with it (core-example #8): board->video_set_system and VMODE b0, which the raster on pix_y follows
enum { SYS_PAL = 0, SYS_NTSC = 1, SYS_PAL60 = 2 };
int set_system_op(CoreCtx *, const OpArgs &a, OpOut &o)
{
    if (!g_api->io || !g_api->board) return fail(o, "No register window or board service");
    int v = a.i(0);
    if (v < SYS_PAL || v > SYS_PAL60) v = SYS_PAL;
    g_api->board->video_set_system(v);
    wr8(DRV_machine_vmode_ADDR, v == SYS_NTSC || v == SYS_PAL60 ? 1 : 0);
    return OPE_OK;
}

// ---------------------------------------------------------------- the picture as a BMP, the 160 x 102 (or 102 x 160) picture without the canvas's black
int save(CoreCtx *, const OpArgs &, OpOut &o)
{
    if (!g_api->io || !g_api->ctx || !g_api->fs) return fail(o, "No register window or file service");
    const uint8_t latest = rd8(DRV_video_fb_latest_ADDR);
    if (!(latest & 0x80)) return fail(o, "No complete frame yet");
    const uint32_t base = rd32(DRV_video_fb_base_ADDR), stride = rd32(DRV_video_fb_stride_ADDR);
    if (base < DDR_WINDOW) return fail(o, "The frame buffer lies below the DDR2 window");
    const bool turned = rd8(DRV_lynx_rot_ADDR) != 0;
    const uint32_t pw = turned ? PIC_H : PIC_W, ph = turned ? PIC_W : PIC_H;
    const uint32_t off = base - DDR_WINDOW + (latest & 3u) * stride;
    const uint32_t size = bmp565_header(g_file, pw, ph);
    for (uint32_t y = 0; y < ph; y++) g_api->io->ddr_read(off + y * ROW, g_file + BMP565_HEADER + (ph - 1 - y) * pw * 2, pw * 2);
    char dir[200], path[240];
    if (!g_api->ctx->core_folder(nullptr, dir, sizeof dir)) return fail(o, "Not started from a .cor: no core folder");
    for (uint32_t n = 0; n < 1000; n++) {
        int p = 0;
        str_add(path, sizeof path, &p, dir);
        str_add(path, sizeof path, &p, "/shot_");
        str_num(path, sizeof path, &p, n, 3);
        str_add(path, sizeof path, &p, ".bmp");
        uint64_t sz;
        bool isdir;
        if (g_api->fs->stat(path, &sz, &isdir)) continue;
        if (!g_api->fs->save(path, g_file, size)) return fail(o, "The medium refused the file");
        int q = 0;
        str_add(o.msg, o.msglen, &q, "Saved ");
        str_add(o.msg, o.msglen, &q, path);
        return OPE_OK;
    }
    return fail(o, "shot_000.bmp to shot_999.bmp exist already");
}

const char key_table_text[] =
#include "keytable.inc"
;
int keytable(CoreCtx *, const OpArgs &, OpOut &o)
{
    if (!g_api->dlg || !g_api->dlg->message) return fail(o, "No dialog service");
    g_api->dlg->message("Keys of the Atari Lynx core", key_table_text);
    return OPE_OK;
}

// ---------------------------------------------------------------- states, hooks, the mount slot
const char *st_cartridge(CoreCtx *) { return g_cart.loaded ? g_cart.name : ""; }
const char *st_eeprom(CoreCtx *) { return g_cart.loaded ? g_eep_note : ""; }
const char *frames(CoreCtx *)
{
    int p = 0;
    str_num(g_frames, sizeof g_frames, &p, g_api && g_api->io ? rd32(DRV_machine_frames_ADDR) : 0, 1);
    return g_frames;
}

// init holds the machine (CTRL b0: the base's Reset and Restart Core hold and release with these two calls), release lets it go when a cartridge is in it (RUN)
int hook_init(char *msg, int msglen)
{
    if (!g_api->io) { int p = 0; str_add(msg, msglen, &p, "No register window"); return 1; }
    wr8(DRV_machine_ctrl_ADDR, (uint8_t)(rd8(DRV_machine_ctrl_ADDR) | 1u));
    return 0;
}
int hook_release(char *msg, int msglen)
{
    if (!g_api->io) { int p = 0; str_add(msg, msglen, &p, "No register window"); return 1; }
    wr8(DRV_lynx_run_ADDR, g_cart.loaded && !g_job.on ? 1 : 0);
    wr8(DRV_machine_ctrl_ADDR, (uint8_t)(rd8(DRV_machine_ctrl_ADDR) & ~1u));
    return 0;
}
int slot_spec(int, char *buf, int n)
{
    if (!g_cart.loaded || !g_cart.path[0]) return 0;
    const int len = (int)strlen(g_cart.path);
    if (len > n - 1) return -1;
    memcpy(buf, g_cart.path, (size_t)len + 1);
    return len;
}
int slot_mount(int, const char *spec, char *msg, int msglen)
{
    OpOut o = { msg, msglen, false, nullptr, 0, 0 };
    const bool step = g_api->abi_minor >= 2 && stepped();
    bool more;
    if (load(spec, step, cancelled(step), o, &more) != OPE_OK) return 1;
    return more ? (int)SLOT_MORE : 0;
}
int slot_eject(int, char *, int)
{
    job_close();
    wb_drop();
    if (g_api->io) wr8(DRV_lynx_run_ADDR, 0);
    g_cart.loaded = false;
    g_cart.path[0] = 0;
    slot_emptied();
    return 0;
}

const ArgSpec blob_arg[] = { ARG_BLOB("data") };
const ArgSpec path_arg[] = { ARG_PATH("path") };
const ArgSpec rot_arg[] = { ARG_INT("value", 0, 3) };
const ArgSpec eep_arg[] = { ARG_INT("value", 0, 6) };
const ArgSpec width_arg[] = { ARG_INT("value", 0, 2) };
const ArgSpec system_arg[] = { ARG_INT("value", SYS_PAL, SYS_PAL60) };
const LibOpDecl ops[] = {
    { "lynx.put_boot", blob_arg, 1, put_boot },
    { "lynx.load", path_arg, 1, op_load },
    { "lynx.poll", nullptr, 0, op_poll },
    { "lynx.set_rotation", rot_arg, 1, set_rotation_op },
    { "lynx.set_eeprom", eep_arg, 1, set_eeprom_op },
    { "lynx.set_eeprom_width", width_arg, 1, set_width_op },
    { "lynx.set_system", system_arg, 1, set_system_op },
    { "lynx.save", nullptr, 0, save },
    { "lynx.keytable", nullptr, 0, keytable },
};
const LibStateDecl states[] = { { "lynx.cartridge", st_cartridge }, { "lynx.eeprom", st_eeprom }, { "lynx.frames", frames } };
const CoreHooks hooks = { sizeof(CoreHooks), hook_init, hook_release, 0, 0, 0, 0, 0, 0, 0, slot_spec, slot_mount, slot_eject, 0, 1 };
const LibExportDecl exports[] = { { "corehooks", 1, &hooks, (uint32_t)sizeof(CoreHooks) } };

}  // namespace

// Seams for the host test (test_lynx.cc): the SHA-1 the boot ROM must have, and a build that does not write the EEPROM's file (the negative control of S8)
extern "C" void lynx_boot_expect(const char *sha1_hex) { boot_sha1 = sha1_hex; }
extern "C" void lynx_sha1_hex(const uint8_t *d, uint32_t n, char *out41) { uint8_t h[20]; sha1(d, n, h); hex(out41, h); }
extern "C" int lynx_register(const LibApi *api, LibRecord *out)
{
    if (api->abi_major != U2A_ABI_MAJOR) return 1;
    g_api = api;
    out->ops = ops;
    out->nops = (int)(sizeof ops / sizeof ops[0]);
    out->states = states;
    out->nstates = (int)(sizeof states / sizeof states[0]);
    out->poll = { "lynx.poll", 100, false };
    out->export_list = exports;
    out->nexport_list = 1;
    return 0;
}
