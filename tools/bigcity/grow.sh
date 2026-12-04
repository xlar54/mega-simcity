#!/bin/sh
# Regenerate src/assets/cities/metropolis.sim, the shipped showcase city.
#
#   1. tools/gen_bigcity.py writes the seed (map, registries, starting
#      populations; zone cells are still empty plots);
#   2. the seed goes onto a copy of the game disk as SEED.SIM;
#   3. the mega65-emu emulator (headless, deterministic) boots the game,
#      loads SEED, runs three game years at fast speed (1996-1998, clicking
#      OK on each annual budget), sets the speed back to normal and saves the
#      city from the game's own Save City dialog as METROPOLIS.SIM -- so every
#      derived value (developed cells, power, history, evaluation) is the
#      game's own;
#   4. c1541 extracts it into src/assets/cities/.
#
# Run from the repo root in Git Bash after build.bat:  sh tools/bigcity/grow.sh
# MEGA65EMU overrides the emulator path. The clicks use fixed screen
# positions (disk button, Save City, budget OK): re-check them if the UI moves.
set -e
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
EMU=${MEGA65EMU:-$HOME/repos/mega65-emu/src/Mega65Emu/bin/Release/net8.0-windows/Mega65Emu.exe}
WORK=$ROOT/target/bigcity
mkdir -p "$WORK"
cd "$WORK"

python "$ROOT/tools/gen_bigcity.py" seed.sim preview.png
cp "$ROOT/target/mega-simcity.d81" grow.d81
"$ROOT/c1541.exe" -attach grow.d81 -delete metropolis.sim >/dev/null 2>&1 || true
"$ROOT/c1541.exe" -attach grow.d81 -write seed.sim "seed.sim,s" >/dev/null

click() {   # mouse_x mouse_y frames-after
    printf 'poke mouse_x %s 00\npoke mouse_y %s 00\nmouse 1 0 0\nrun 3\nmouse 0 0 1\nrun 4\nmouse 0 0 0\nrun %s\n' "$1" "$2" "$3"
}
{
    echo 'd81 "grow.d81"'
    echo "labels \"$(cygpath -m "$ROOT/target/mega-simcity.lbl" 2>/dev/null || echo "$ROOT/target/mega-simcity.lbl")\""
    echo 'run 1500'
    # load SEED.SIM the way the Load City dialog does (lowram.asm DAL_PLAYER)
    echo 'poke current_city_filename 53 45 45 44'
    echo 'poke current_city_filename_len 04'
    echo 'poke disk_auto_load 01'
    echo 'poke ui_request 80'
    echo 'run 600'
    echo 'key Return 3'
    echo 'run 100'
    for y in 1 2 3; do
        echo 'run until @sim_month == $0C max 20000'
        echo 'run 1500'
        echo "screenshot \"budget$y.png\""
        click 98 B0 100                 # annual budget: OK
    done
    echo 'poke sim_speed 01'            # ship at normal speed
    echo 'poke current_city_filename_len 00'
    click 18 10 40                      # disk button
    click A0 70 60                      # Save City
    echo 'type "metropolis\r"'
    echo 'run 1500'
    echo 'screenshot "saved.png"'
    echo 'run 200'
} > grow.txt
"$EMU" --script grow.txt --deterministic

mkdir -p "$ROOT/src/assets/cities"
rm -f metropolis.sim
"$ROOT/c1541.exe" -attach grow.d81 -read "metropolis.sim,s" metropolis.sim >/dev/null
cp metropolis.sim "$ROOT/src/assets/cities/metropolis.sim"
ls -l "$ROOT/src/assets/cities/metropolis.sim"
