#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# A free homebrew for the board test (T361 S3): the Lynx samples of cc65 (https://github.com/cc65/cc65, zlib licence), built from source at a pinned commit:
# hello.lnx, mandelbrot.lnx, tgidemo.lnx into build/homebrew/. Nothing of the output is committed. They start only with the person's own boot ROM (lynxboot.img):
# the Lynx's boot ROM decrypts the first block of a cartridge, which cc65 writes in the form it expects.
# Usage: tools/homebrew.sh [CC65_CHECKOUT]   needs git, make and a C compiler; clones the pinned commit when no checkout is named.
set -euo pipefail
cd "$(dirname "$0")/.."
commit=568b49d4794efd9e65b376452a2ea2883dde4363
src="${1:-build/homebrew/cc65}"
mkdir -p build/homebrew
if [[ ! -d $src ]]; then
    git clone -q https://github.com/cc65/cc65.git "$src"
    git -C "$src" checkout -q "$commit"
fi
[[ $(git -C "$src" rev-parse HEAD) == "$commit" ]] || { echo "homebrew.sh: $src is not at $commit" >&2; exit 1; }
make -C "$src" -j2 bin > build/homebrew/bin.log 2>&1
make -C "$src/libsrc" -j2 TARGETS=lynx > build/homebrew/lib.log 2>&1
make -C "$src/samples/lynx" CC65_HOME="$(cd "$src" && pwd)" SYS=lynx > build/homebrew/samples.log 2>&1
cp "$src"/samples/lynx/*.lnx build/homebrew/
ls -l build/homebrew/*.lnx
