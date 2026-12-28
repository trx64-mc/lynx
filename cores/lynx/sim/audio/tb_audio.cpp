// SPDX-License-Identifier: GPL-3.0-or-later
// Bench of lynx_audio: a long tone through the machine clock (64 MHz, the sound updates every 4th clock) and the host's 48 kHz tick (mclk 12.288 MHz, a tick
// every 256 clocks), the two clocks with an offset of PPM parts per million that the machine does not know. The output is read at every tick; the
// biggest jump between two reads is compared with the tone's own step (amplitude * 2 sin(pi f / 48000)). Usage: tb_audio FREQ_HZ PPM SECONDS [shape]
// shape 0 sine (default), 1 triangle-ish square wave of the voices (a square wave: the jump is the edge's, only checked for no repeats).
#include "Vlynx_audio.h"
#include "verilated.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <vector>
int main(int argc, char **argv)
{
    Verilated::commandArgs(argc, argv);
    const double f = argc > 1 ? atof(argv[1]) : 1000.0;
    const double ppm = argc > 2 ? atof(argv[2]) : 0.0;
    const double secs = argc > 3 ? atof(argv[3]) : 0.5;
    const double A = 12000.0;
    Vlynx_audio *t = new Vlynx_audio;
    const double hm = 1e9 / 64e6 / 2.0;                        // ns, half period of the machine clock
    const double hh = 1e9 / 12.288e6 / 2.0 * (1.0 + ppm * 1e-6); // host mclk, slower by ppm when positive
    double tm = hm, th = hh, now = 0;
    t->clk = 0; t->mclk = 0; t->rst = 1; t->mclk_rst = 1; t->run = 0; t->sample_en = 0; t->in_l = 0; t->in_r = 0;
    t->eval();
    int nm = 0, nh = 0;                                         // clock counts
    const long long total_m = (long long)(secs * 64e6);
    long long cm = 0;
    int last = 0; bool have = false;
    double maxj = 0, sumsq = 0; long reads = 0, big = 0;
    const double step = A * 2.0 * std::sin(M_PI * f / 48000.0);
    double lastv = 0;
    int ce = 0;
    while (cm < total_m) {
        if (tm <= th) {
            now = tm; tm += hm;
            t->clk = !t->clk;
            if (t->clk) {                                       // rising edge
                cm++;
                if (cm == 50) { t->rst = 0; t->run = 1; t->mclk_rst = 0; }
                if ((cm & 3) == 0) {
                    // the sound unit's output: changes every 4th clock; the value of the tone at machine time
                    double tt = (double)cm / 64e6;
                    double v = std::sin(2 * M_PI * f * tt);
                    if (argc > 4 && atoi(argv[4]) == 1) v = v >= 0 ? 1.0 : -1.0;
                    lastv = v * A;
                }
                t->in_l = (int)lastv; t->in_r = (int)(-lastv);
                (void)ce;
            }
            t->eval();
        } else {
            now = th; th += hh;
            t->mclk = !t->mclk;
            if (t->mclk) {
                nh++;
                t->sample_en = ((nh & 255) == 0);
                t->eval();
                if (t->sample_en && cm > 64e6 * 0.02) {          // after the start
                    int v = ((int32_t)((uint32_t)t->out_l << 8)) >> 16;   // 24 bit signed -> 16 bit
                    if (have) {
                        double j = std::fabs((double)(v - last));
                        if (j > maxj) maxj = j;
                        if (j > step * 1.02 + 2) big++;
                    }
                    last = v; have = true; reads++;
                }
            } else t->eval();
        }
        (void)nm; (void)sumsq; (void)now;
    }
    printf("tone %.0f Hz, offset %.0f ppm, %.2f s: %ld reads, biggest jump %.1f, tone's own step %.1f, jumps above 1.02 x step + 2: %ld, ticks seen %u\n",
           f, ppm, secs, reads, maxj, step, big, (unsigned)t->ticks);
    delete t;
    return big == 0 ? 0 : 1;
}
