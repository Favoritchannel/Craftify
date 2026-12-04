"""Text fit for CraftPath in every language: measure each dumped text with the addon's own fonts (PT Sans, Philosopher)
and flag what is clipped (one-line field too narrow) or cut (more wrapped lines than the field allows).

usage: python -I fit_cp.py <dump.tsv>   (the dump comes from CraftPath_ui_test.lua with CP_FIT_OUT set)
"""
import re, sys
from collections import defaultdict
from PIL import ImageFont

FONTS = r"<project>\addons\CraftPath\media\fonts" + "\\"
_cache = {}


def font(name, size):
    k = (name, size)
    if k not in _cache:
        _cache[k] = ImageFont.truetype(FONTS + name, size)
    return _cache[k]


def clean(t):
    t = re.sub(r"\|c[0-9a-fA-F]{8}|\|r", "", t)
    return re.sub(r"\|T[^|]*\|t|\|A[^|]*\|a", "\u25a0", t)  # an icon ~ one square glyph


def lines(t, f, w):
    n = 0
    for para in t.split("\n"):
        cur, n = "", n + 1
        for word in para.split(" "):
            test = (cur + " " + word).strip()
            if cur and f.getlength(test) > w:
                n, cur = n + 1, word
            else:
                cur = test
    return n


def check(path):
    bad = defaultdict(list)
    for row in open(path, encoding="utf-8"):
        lang, where, fname, size, w, nowrap, maxl, text = row.rstrip("\n").split("\t", 7)
        text = clean(text.replace("\\n", "\n"))
        f, w, maxl = font(fname, float(size)), float(w), int(maxl)
        if w <= 0 or not text.strip():
            continue
        if nowrap == "1":
            need = max(f.getlength(p) for p in text.split("\n"))
            if need > w + 1:
                bad[lang].append(f"CLIPPED {where:9} w={w:.0f} need={need:.0f}  {text[:90]!r}")
        elif maxl:
            n = lines(text, f, w)
            if n > maxl:
                bad[lang].append(f"CUT     {where:9} w={w:.0f} lines={n}>{maxl}  {text[:90]!r}")
    return bad


assert lines("a b", font("PTSans-Regular.ttf", 13), 1) == 2  # self-check: two words that can't share a line wrap
if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    bad = check(sys.argv[1])
    for lang in ("en", "ru", "ua"):
        print(f"== {lang}: {len(bad[lang])} problems")
        for b in bad[lang]:
            print("  " + b)
