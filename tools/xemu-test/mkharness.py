#!/usr/bin/env python3
"""TEST ONLY. Builds a 128 KB xemu 'ROM' that stubs the few KERNAL calls the
MEGA-SimCity boot loader uses (SETBNK/SETLFS/SETNAM/LOAD) so the real loader and
game can boot in xemu without the copyrighted MEGA65 ROM. The disk files are
embedded in the ROM image and 'LOAD' DMA-copies them to the requested address.
usage: mkharness.py <target-dir> <out.rom>"""
import sys, os, subprocess
T, OUT = sys.argv[1], sys.argv[2]
files = [("loader",2),("ovr-disk",2),("ovr-inspect",2),("ovr-budget",2),("ovr-disaster",2),("ovr-eval",2),("ovr-sim",2),("ovr-mmap",2),("ovr-sim2",2),("ovr-graph",2),("ovr-newcity",2),("ovr-scenario",2),("bldgart",2),("airport",2),
         ("mega-simcity",3),("tileset",3),("uitiles",3),("palette",3)]
rom = bytearray(128*1024); pos = {2:0,3:0}; tab = bytearray()
for name, bank in files:
    d = open(os.path.join(T,name),"rb").read()
    off = pos[bank]; assert off+len(d) <= (0xE000 if bank==2 else 0x10000), name
    rom[(bank-2)*0x10000+off:(bank-2)*0x10000+off+len(d)] = d
    pos[bank] += (len(d)+255)&~255
    load = d[0]|(d[1]<<8)
    tab += bytes([len(name)])+name.upper().encode()+bytes([bank,off&255,off>>8,len(d)&255,len(d)>>8,load&255,load>>8])
tab += b"\0"
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)),"stub.asm")).read()
open("/tmp/stub_gen.asm","w").write(src.replace(";TABLE;", "\n".join("        .byte "+",".join(str(b) for b in tab[i:i+16]) for i in range(0,len(tab),16))))
subprocess.check_call(["64tass","--cbm-prg","-a","/tmp/stub_gen.asm","-o","/tmp/stub.prg"], stdout=subprocess.DEVNULL)
code = open("/tmp/stub.prg","rb").read()[2:]
rom[0xE000:0xE000+len(code)] = code
open(OUT,"wb").write(rom)
