// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef LYNX_VIEW_H
#define LYNX_VIEW_H
struct CoreCtx;
// The host's layer shows the machine's picture alone, laid out for its size: 160 x 102, or 102 x 160 turned (rtl/lynx_frame.v puts it at the top left of
// the 160 x 160 buffer). A view that is right already is not touched. c or its Video may be null: nothing.
void lynx_view(CoreCtx *c, bool turned);
#endif
