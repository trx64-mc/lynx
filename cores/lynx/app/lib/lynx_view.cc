// SPDX-License-Identifier: GPL-3.0-or-later
// It uses the base's Video class, which the host test of the library does not link: on another processor than the board's the file is empty and
// tests/test_lynx.cc has a stand-in.
#ifdef __riscv
#include "ctx.h"
#include "video.h"
#include "lynx_view.h"

void lynx_view(CoreCtx *c, bool turned)
{
    const uint32_t w = turned ? 102 : 160, h = turned ? 160 : 102;
    if (!c || !c->video || (c->video->view_w() == w && c->video->view_h() == h)) return;
    c->video->set_rows(h);          // the layout (Integer, Fit, HDMI mode) is made for this height
    c->video->set_view(w, h);       // turned: 102 of the 160 columns, centred
}
#endif
