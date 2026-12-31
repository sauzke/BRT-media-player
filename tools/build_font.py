#!/usr/bin/env python3
"""Merge open-licensed fonts into the single app font.

A Roku Label draws with exactly one font and has no fallback, so every script
the app must show has to live in one file.

usage: build_font.py <dir containing the .ttf sources> <output.ttf>
"""
import sys, tempfile
from pathlib import Path
from fontTools import subset
from fontTools.merge import Merger, Options as MergeOptions
from fontTools.ttLib import TTFont
from fontTools.ttLib.scaleUpem import scale_upem

EM = 512  # small coordinates keep the CJK outlines compact

R = lambda *pairs: [c for a, b in pairs for c in range(a, b + 1)]
NOTO = "NotoSans%s-Regular.ttf"
# Earlier entries win when two fonts cover the same character.
SOURCES = [
    (NOTO % "", R((0x20, 0x58F), (0x1E00, 0x20CF), (0x2100, 0x218F), (0xA640, 0xA69F), (0xFB00, 0xFB06))),
    (NOTO % "Arabic", R((0x600, 0x6FF), (0x750, 0x77F), (0xFB50, 0xFDFF), (0xFE70, 0xFEFC))),
    (NOTO % "Hebrew", R((0x590, 0x5FF), (0xFB1D, 0xFB4F))),
    *[(NOTO % name, R(block)) for name, block in {
        "Armenian": (0x530, 0x58F), "Georgian": (0x10A0, 0x10FF), "Ethiopic": (0x1200, 0x137F),
        "Devanagari": (0x900, 0x97F), "Bengali": (0x980, 0x9FF), "Gurmukhi": (0xA00, 0xA7F),
        "Gujarati": (0xA80, 0xAFF), "Tamil": (0xB80, 0xBFF), "Telugu": (0xC00, 0xC7F),
        "Kannada": (0xC80, 0xCFF), "Malayalam": (0xD00, 0xD7F), "Sinhala": (0xD80, 0xDFF),
        "Thai": (0xE00, 0xE7F), "Lao": (0xE80, 0xEFF), "Myanmar": (0x1000, 0x109F),
        "Khmer": (0x1780, 0x17FF)}.items()],
    ("DejaVuSans.ttf", R((0x2190, 0x21FF), (0x2200, 0x22FF), (0x25A0, 0x26FF), (0x2700, 0x27BF))),
    ("DroidSansFallbackFull.ttf", R((0x2E80, 0x30FF), (0x3100, 0x312F), (0x31F0, 0x33FF),
                                    (0x4E00, 0x9FFF), (0xF900, 0xFAFF), (0xFE30, 0xFE4F), (0xFF00, 0xFFEF))),
    ("NanumGothic.ttf", R((0x1100, 0x11FF), (0x3130, 0x318F), (0xAC00, 0xD7A3))),
]


def main(src, out):
    src, taken, parts = Path(src), set(), []
    tmp = Path(tempfile.mkdtemp())
    for i, (name, wanted) in enumerate(SOURCES):
        font = TTFont(next(src.rglob(name)))
        cps = (set(wanted) & set(font.getBestCmap())) - taken
        taken |= cps
        opt = subset.Options(hinting=False, layout_features=[], name_IDs=[], glyph_names=False,
                             notdef_outline=(i == 0), drop_tables=subset.Options._drop_tables_default +
                             ["GSUB", "GPOS", "GDEF", "kern", "vhea", "vmtx", "VORG", "MATH"])
        s = subset.Subsetter(opt)
        s.populate(unicodes=cps)
        s.subset(font)
        scale_upem(font, EM)
        font["post"].formatType = 3.0
        path = tmp / f"{i}.ttf"
        font.save(path)
        parts.append(str(path))
        print(f"{name:32} {len(cps):6} chars {path.stat().st_size // 1024:6} KB")
    merged = Merger(MergeOptions(drop_tables=[])).merge(parts)
    first = TTFont(parts[0])
    for table, keys in {"hhea": ["ascent", "descent", "lineGap"],
                        "OS/2": ["sTypoAscender", "sTypoDescender", "sTypoLineGap", "usWinAscent", "usWinDescent"]}.items():
        for k in keys:
            setattr(merged[table], k, getattr(first[table], k))
    merged["post"].formatType = 3.0
    name = merged["name"]
    name.names = []
    for nid, text in {0: "Contains Noto Sans, Nanum Gothic (SIL OFL 1.1), Droid Sans Fallback (Apache 2.0), DejaVu Sans",
                      1: "MediaPlayer Sans", 2: "Regular", 4: "MediaPlayer Sans", 6: "MediaPlayerSans"}.items():
        name.setName(text, nid, 3, 1, 0x409)
    merged.save(out)
    print("total", len(taken), "chars,", merged["maxp"].numGlyphs, "glyphs,", Path(out).stat().st_size // 1024, "KB")


main(*sys.argv[1:])
