# WoW's game font has the Windows-1252 glyphs only: swap the rest, then fail if any remain.
import sys, glob, os
os.chdir(sys.argv[1])
check_only = len(sys.argv) > 2 and sys.argv[2] == "check"
subs = [
    ('(#plan.total.gaps > 0 and "≥ " or "") .. money(m.cash, 16)', 'money(m.cash, 16) .. (#plan.total.gaps > 0 and "+" or "")'),
    (' → ', ' – '), ('→', '>'), ('≈ ', '~'), ('≈', '~'), ('≥', '>='),
]
bad = []
for f in sorted(glob.glob('*.lua')):
    s = open(f, encoding='utf-8').read()
    if not check_only:
        t = s
        for o, n in subs: t = t.replace(o, n)
        if t != s: open(f, 'w', encoding='utf-8', newline='\n').write(t); s = t
    for i, line in enumerate(s.splitlines(), 1):
        # translations (Cyrillic) are swapped at run time by Locale.lua (CraftPath ns.CyrSafe, CastCall table pass):
        # the game's Cyrillic font has no "·«»…±" (boxes, 2026-12-02). Fail if a locale file loses that swap.
        if f == 'Locale.lua' and any(0x400 <= ord(c) <= 0x4FF for c in line) and not ('CyrSafe' in s or 'gsub("«"' in s):
            for ch in '·«»…±':
                if ch in line: bad.append(f"{f}:{i}: '{ch}' in a translation and no Cyrillic-font swap in Locale.lua")
        for ch in line:
            if 0x400 <= ord(ch) <= 0x4FF: continue  # Cyrillic (Russian/Ukrainian): the game's fonts have it
            try: ch.encode('cp1252')
            except UnicodeEncodeError: bad.append(f"{f}:{i}: U+{ord(ch):04X}")
print("\n".join(bad[:20]) or "glyphs ok")
sys.exit(1 if bad else 0)
