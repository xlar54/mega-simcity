Test-only xemu harness (Linux). The MEGA65 ROM is not needed: mkharness.py
packs target/*.prg-style files into a 128 KB ROM image whose KERNAL slot stubs
SETBNK/SETLFS/SETNAM/LOAD, so the real loader + game boot from those files.
OPEN/CLOSE/CHKIN/CHKOUT/CLRCHN/CHRIN/CHROUT are stubbed against a single
in-memory file in Attic ($8760000, any name; status byte $90 = $42 past the
end), so the disk overlay's save -> load round trip can be tested too.
  ./build.sh && python3 tools/xemu-test/mkharness.py target /tmp/h.rom
  tools/xemu-test/run.sh outdir "100:k:40,1200:s:shot.png,1250:x"
(needs a locally patched xemu with the XEMU_TEST hook; press RETURN at frame 100
to leave the onboarding screen.) Not used by build.bat.
Test events (XEMU_TEST, comma separated "frame:type:args"): k key, s
screenshot, m mouse motion, d/u button, W poke "hexaddr;hexbytes", P peek
"hexaddr;len", A dump attic "hexoff;len;file", D dump the map, x exit, and
(stage 5) F "hexoff;file": load a host file into Attic at that offset. With F
at 760000 plus pokes of the stub's f_len ($0370, 3 bytes) and f_ex ($0377 = 1)
a real save file (e.g. src/assets/scenarios/scn-fire.sav) can be loaded.
