"""Writes the RECIPES table of CraftPath's Data_Recipes.lua from our own database (db/craftpath.sqlite, build_db.py).
The rest of Data_Recipes.lua (vendor goods, NPC places) is kept as it is for now.

usage: python -I export_recipes.py [db] [Data_Recipes.lua]
Row: [spell] = { line, product, count, learn skill, yellow, green, grey, how ("t"/"i"/"s"/"?"), cost or recipe item, { reagent, count, ... } }
"""
import os, re, sqlite3, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

DB = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "craftpath.sqlite")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "Craftify", "Data_Recipes.lua")
D = sqlite3.connect(DB)
regs = {}
for sp, item, n in D.execute("select spell, item, count from recipe_reagent order by rowid"): regs.setdefault(sp, []).append((item, n))
rows = []
for sp, line, product, count, learn, y, g, gr, how, cost, item in D.execute(
        "select spell, line, product, count, learn_skill, yellow, green, grey, learn_how, learn_cost, learn_item from recipe order by spell"):
    if None in (learn, y, g, gr): continue  # not enough known to plan with
    val = cost if how == "t" else (item if how == "i" else 0)
    c = int(count) if float(count or 1).is_integer() else count
    r = ", ".join(f"{i}, {n}" for i, n in regs.get(sp, []))
    rows.append(f'    [{sp}] = {{ {line}, {product or 0}, {c or 1}, {learn}, {y}, {g}, {gr}, "{how or "?"}", {val or 0}, {{ {r} }} }},')
text = open(OUT, encoding="utf-8").read()
i = text.index("ns.RECIPES = {\n") + len("ns.RECIPES = {\n")
j = text.index("\n}\n", i)
text = text[:i] + "    -- generated from the local database by tools/export_recipes.py (sources and rules: notes/craftpath_database.md)\n" + "\n".join(rows) + text[j:]
open(OUT + ".new", "w", encoding="utf-8", newline="\n").write(text)
os.replace(OUT + ".new", OUT)
assert len(rows) > 2000, len(rows)
print(len(rows), "recipes ->", OUT)
