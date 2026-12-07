#!/usr/bin/env bash
# Linux build, mirroring build.bat step for step (64tass + cc1541 instead of
# 64tass.exe + c1541.exe). Needs: 64tass (>= 1.55) and cc1541 (>= 4.x, D81 support).
# Output: target/mega-simcity.d81
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p target
rm -f target/*.d81 target/*.lst target/*.lbl
rm -f target/mega-simcity target/tile-edit target/loader target/tileset target/uitiles \
      target/palette target/bldgart target/airport target/zonevar target/splash target/ovr-disk target/ovr-inspect target/ovr-budget target/ovr-disaster target/ovr-eval target/ovr-sim target/ovr-mmap target/ovr-sim2 target/ovr-graph target/ovr-newcity target/ovr-scenario target/ovr-loaddlg target/ovr-zones

asm() { # asm <source> <output> [label-file]
    local src=$1 out=$2 lbl=${3:-}
    local name; name=$(basename "$out")
    if [ -n "$lbl" ]; then
        64tass --cbm-prg -a "$src" -l "target/$lbl.lbl" -L "target/$name.lst" -o "target/$out"
    else
        64tass --cbm-prg -a "$src" -L "target/$name.lst" -o "target/$out"
    fi
}

# Same order as build.bat (overlays and loader import main's label file).
64tass --cbm-prg -a src/main.asm -l target/mega-simcity.lbl -L target/mega-simcity.lst -o target/mega-simcity
64tass --cbm-prg -a src/tile-edit.asm -l target/tile-edit.lbl -L target/tile-edit.lst -o target/tile-edit
64tass --cbm-prg -a src/assets/ui_tiles.asm -l target/uitiles.lbl -L target/uitiles.lst -o target/uitiles
# Map art -> intermediates in target/art, packed into ONE "tileset" file (MCTS,
# docs/TILESET_FORMAT.md) + the airport cursor/layout + src/shared/tileset_place.asm.
rm -rf target/art; mkdir -p target/art
64tass --cbm-prg -a src/assets/tileset.asm -l target/art/tileset_chars.lbl -L target/art/tileset_chars.lst -o target/art/tileset_chars.prg
64tass --cbm-prg -a src/assets/palette.asm -L target/art/palette.lst -o target/art/palette.prg
64tass --cbm-prg -a src/assets/buildings.asm -l target/art/bldgart.lbl -L target/art/bldgart.lst -o target/art/bldgart.prg
64tass --cbm-prg -a src/assets/airport.asm -L target/art/airport_full.lst -o target/art/airport_full.prg
64tass --cbm-prg -a src/assets/zonevar.asm -L target/art/zonevar.lst -o target/art/zonevar.prg
python3 tools/art/pack_tileset.py
for o in ovr-disk ovr-inspect ovr-budget ovr-disaster ovr-eval ovr-sim ovr-mmap ovr-sim2 ovr-graph ovr-newcity ovr-scenario ovr-loaddlg ovr-zones; do
    64tass --cbm-prg -a "src/overlays/$o.asm" -L "target/$o.lst" -o "target/$o"
done
# Boot splash: src/assets/splash.iff (IFF ILBM 640x200, 16 colours) -> "splash".
python3 tools/iff2m65.py src/assets/splash.iff target/splash
64tass --cbm-prg -a src/loader.asm -L target/loader.lst -o target/loader
64tass --cbm-prg -a src/autoboot.asm -o target/autoboot

# Disk image. Order matters (see build.bat): AUTOBOOT.C65 first, then loader.
cd target
args=(-n simcity -i 01 -f autoboot.c65 -w autoboot -f loader -w loader -f splash -w splash -f mega-simcity -w mega-simcity -f tile-edit -w tile-edit)
for f in ovr-disk ovr-inspect ovr-budget ovr-disaster ovr-eval ovr-sim ovr-mmap ovr-sim2 ovr-graph ovr-newcity ovr-scenario ovr-loaddlg ovr-zones tileset uitiles airport; do args+=(-f "$f" -w "$f"); done
rm -f mega-simcity.d81
# Scenario cities (stage 5): ordinary format-1 save files, written as SEQ so the
# game's LOAD path (",S,R") opens them.
for n in fire flood melt monster crime traffic; do
    args+=(-f "scn-$n" -T SEQ -w "../src/assets/scenarios/scn-$n.sav")
done
# Showcase city for the Load City dialog (tools/bigcity/grow.sh).
args+=(-f "metropolis.sim" -T SEQ -w "../src/assets/cities/metropolis.sim")
cc1541 "${args[@]}" mega-simcity.d81 >/dev/null
cd ..
echo "Built target/mega-simcity.d81"
