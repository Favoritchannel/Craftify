"""Writes VENDOR_MATS (who sells what, base price) and NPC_PLACES (where those vendors stand) in CraftPath's
Data_Recipes.lua from our own database (db/craftpath.sqlite). Prices are base prices: the add-on applies the player's
own vendor factor (Collect.lua). The collector's vendors and spots win (build_db.py).

usage: python -I export_vendors.py [db] [Data_Recipes.lua]
"""
import os, sqlite3, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
from collections import defaultdict

DB = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "craftpath.sqlite")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "Craftify", "Data_Recipes.lua")
D = sqlite3.connect(DB)
npc = {r[0]: r[1:] for r in D.execute("select id, name, zone, x, y, side from npc")}
by_item = defaultdict(list)
RANK = {"C": 0, "M": 1, "A": 2, "T": 3, "H": 4}
for item, n, price, src in D.execute("select item, npc, price, source from vendor_item"):
    p = npc.get(n)
    if p and p[1] and p[2] is not None and price: by_item[item].append((RANK.get(src, 9), n, price))
mats, places = [], {}
for item in sorted(by_item):
    rows = sorted(by_item[item])
    price = rows[0][2]  # the best-trusted source's base price
    ids = []
    for _, n, _ in rows:
        if n not in ids: ids.append(n)
    mats.append(f"    [{item}] = {{ {price}, {{ {', '.join(map(str, ids))} }} }},")
    for n in ids: places[n] = npc[n]
def q(s): return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'
pl = [f"    [{n}] = {{ {q(p[0] or '?')}, {q(p[1])}, {p[2]:.1f}, {p[3]:.1f}, \"{p[4] or 'N'}\" }}," for n, p in sorted(places.items())]
text = open(OUT, encoding="utf-8").read()
def replace_block(text, head, rows, note):
    i = text.index(head) + len(head)
    j = text.index("\n}\n", i)
    return text[:i] + note + "\n".join(rows) + text[j:]
note = "    -- generated from the local database by tools/export_vendors.py\n"
text = replace_block(text, "ns.VENDOR_MATS = {\n", mats, note)
text = replace_block(text, "ns.NPC_PLACES = {\n", pl, note)
open(OUT + ".new", "w", encoding="utf-8", newline="\n").write(text)
os.replace(OUT + ".new", OUT)
assert len(mats) > 500 and len(pl) > 100, (len(mats), len(pl))
print(len(mats), "vendor goods,", len(pl), "vendors ->", OUT)
