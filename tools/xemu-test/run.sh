#!/bin/bash
# usage: run.sh <outdir> "<XEMU_TEST events>" [d81]   (needs patched xemu from /workspace/xemu-src)
OUT=$1; EV=$2; D81=${3:-target/mega-simcity.d81}
mkdir -p $OUT/sd; cd $OUT; cp $D81 disk.d81
XEMU_TEST_MOUSE=1 SDL_AUDIODRIVER=dummy XEMU_TEST="$EV" timeout 120 /workspace/xemu-src/build/bin/xmega65.native $XEMU_EXTRA -headless -gui none -rom ${ROM:-/tmp/h.rom} -virtsd -sdimg sd -fastboot -joyport 1 -8 disk.d81 > xemu.out 2>&1
echo exit $?
