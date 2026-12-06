"""Safety audit for Craftify (CraftPath): fails if the add-on could act for the player, talk where it shouldn't,
reach outside the game, run foreign text, name other add-ons or sites, or carry secrets.

usage: python -I tools/safety_audit.py [repo_root]     (default: the folder above tools/)
Exit 0 = clean, 1 = findings (each printed as file:line: rule: text).
"""
import os, re, sys

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
ADDON = os.path.join(ROOT, "CraftPath")
SELF = os.path.abspath(__file__)

# protected actions: calling them from add-on code would automate the game (hooksecurefunc("X", ...) only watches them)
PROTECTED = ["CastSpellByName", "CastSpellByID", "CastSpell", "UseAction", "RunMacroText", "RunMacro", "TargetUnit",
             "AcceptTrade", "InitiateTrade", "PlaceAuctionBid", "PostAuction", "StartAuction", "BuyMerchantItem",
             "BuyTrainerService", "UseContainerItem", "PickupContainerItem", "DoTradeSkill", "SendMail", "TakeInboxItem",
             "DeleteCursorItem", "AcceptQuest", "CompleteQuest", "GetQuestReward", "PostItem", "PostCommodity",
             "PlaceBid", "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase", "CraftRecipe",
             # taint guard (2026-12-05, "CraftPath has been blocked"): protected or restricted on this engine
             "SetRaidTarget", "SetPassThroughButtons", "SetPropagateMouseClicks", "SetPropagateKeyboardInput", "ClearOverrideBindings",
             "SetOverrideBinding", "SetOverrideBindingClick", "SetOverrideBindingSpell", "SetOverrideBindingMacro", "SetOverrideBindingItem",
             "UseInventoryItem", "SpellStopCasting", "SetCVar"]
CALL = re.compile(r"(?<![\"'\w])(?:[\w.:]*[.:])?(" + "|".join(PROTECTED) + r")\s*\(")
CALL_PCALL = re.compile(r"\bpcall\(\s*(?:[\w.:]*[.:])?(" + "|".join(PROTECTED) + r")\s*,")  # pcall(CastSpellByName, x)
COMMENTED = re.compile(r"\b(" + "|".join(PROTECTED + ["SetAttribute"]) + r")\s*\(")  # a call left in a comment
# secure buttons: SetAttribute only in these files, counted, each with InCombatLockdown on its line or within 30 lines above
ATTR = re.compile(r"(?<![\w])(?:[\w.:]*[.:])SetAttribute\s*\(")
ATTR_OK = {"ProfOpen.lua": 4, "UI.lua": 2}  # ProfOpen: the profession opener (3) + secureSet of the steps 25-28 buttons (1)
# Blizzard's own frames: never written to or given children (each one tainted a Blizzard flow before)
BLIZZ = [(re.compile(r"[.:]SelectRecipe\s*\("), "Blizzard recipe list select"), (re.compile(r"[.:]SearchBox\b"), "Blizzard search box"),
         (re.compile(r"CreateFrame\([^)]*,\s*plate\s*[,)]"), "a child on a name plate"),
         (re.compile(r"StackSplitFrame[\w.]*\s*=[^=]"), "a write into StackSplitFrame"), (re.compile(r"\bOpenStackSplitFrame\b"), "opening the split box")]
SECURE_NEW = re.compile(r"CreateFrame\([^\n]*Secure")
# the one allowed action (the author 2026-12-04, buying at a merchant; D1 2026-12-05: one click buys at most one stack, rows only
# fill the amount in): BuyMerchantItem only in ProfOpen.lua, once inside ns.BulkBuy (no timer chain), and ns.BulkBuy only
# from our box's Buy click / Enter (boxBuy). Quest and task rows call ns.MerchantFill, which buys nothing. Counted, so any
# new call site fails here until reviewed.
ACT_OK = {"ProfOpen.lua": {"BuyMerchantItem"}}
BUY_START = re.compile(r"\bns\.BulkBuy\s*\(")
BUY_STARTERS = {"ProfOpen.lua": 1}
BUY_CALLS = {"ProfOpen.lua": 1}  # BuyMerchantItem call sites
# anything that reaches outside the client or between players other than the audited Workshop channel
NETWORK = re.compile(r"https?://|\bBNSend\w*|\bC_Club\b|\bC_BattleNet\b|\bsocket\b|\bos\.execute|\bio\.popen|\bio\.open"
                     r"|\bSendAddonMessage\w*\s*\(|\bC_ChatInfo\.SendAddonMessage")
NETWORK_OK = {"Market.lua": re.compile(r"C_ChatInfo\.SendAddonMessage")}  # Workshop: opt-in, off by default, checked below
RUN_TEXT = re.compile(r"\bloadstring\s*\(|(?<![\w.:])load\s*\(|\bRunScript\s*\(")
CHAT = re.compile(r"\bSendChatMessage\b")
# SendChatMessage call sites: "auto" = may run without a click (only guild/party/raid allowed in the file);
# "click" = reachable only from an OnClick handler (checked through its function's callers)
CHAT_SITES = {"Announce.lua": "auto", "Achievements.lua": ("click", "AchShare")}
LOUD = re.compile(r"[\"'](SAY|YELL|CHANNEL|EMOTE)[\"']")
THIRD_PARTY = re.compile(r"\bTSM\b|TSM_API|TradeSkillMaster|Baganator|Questie|Wikidon|ForeverGuide|Forever ?Guide"
                         r"|MasterCrafter|WhatsTraining|AllProfessions|wow-?professions|wowhead|Forever Tracker"
                         r"|conquestcapped|datamin|BugSack|BugGrabber|WeakAuras|ElvUI|Bagnon|AdiBags|TomTom|Zygor|Altoholic|Skillet", re.I)
SECRET = re.compile(r"BEGIN [A-Z ]*PRIVATE KEY|AIza[0-9A-Za-z_-]{20,}|gh[pousr]_[0-9A-Za-z]{20,}|github_[p]at_"
                    r"|sk-[0-9A-Za-z]{20,}|xox[bap]-|Bearer [0-9A-Za-z._-]{20,}|api[_-]?key\s*=\s*['\"][^'\"]{8,}")
TEXT = (".lua", ".py", ".md", ".toc", ".txt", ".yml", ".yaml", ".json", ".html")

findings = []


def code_part(line):  # drop a Lua line comment (good enough: our strings don't contain "--")
    i = line.find("--")
    return line if i < 0 else line[:i]


def report(path, n, rule, line):
    findings.append(f"{os.path.relpath(path, ROOT)}:{n}: {rule}: {line.strip()[:100]}")


def addon_files():
    for f in sorted(os.listdir(ADDON)):
        if f.endswith(".lua") and not f.startswith("Data_"): yield f, os.path.join(ADDON, f)


def audit_addon():
    src = {f: open(p, encoding="utf-8").read().split("\n") for f, p in addon_files()}
    for f, lines in src.items():
        p = os.path.join(ADDON, f)
        for n, raw in enumerate(lines, 1):
            line = code_part(raw)
            for m in list(CALL.finditer(line)) + list(CALL_PCALL.finditer(line)):
                if "hooksecurefunc" not in line and m.group(1) not in ACT_OK.get(f, ()): report(p, n, "protected call " + m.group(1), raw)
            note = raw[len(line):]
            for m in COMMENTED.finditer(note): report(p, n, "commented-out call " + m.group(1), raw)
            if ATTR.search(line):
                if f not in ATTR_OK: report(p, n, "SetAttribute outside the audited secure buttons", raw)
                elif not any("InCombatLockdown" in lines[j] for j in range(max(0, n - 31), n)): report(p, n, "SetAttribute without an InCombatLockdown guard", raw)
            for rx, why in BLIZZ:
                if rx.search(line) and "ns.SelectRecipe" not in line: report(p, n, why, raw)
            if SECURE_NEW.search(line) and "UIParent" not in line: report(p, n, "a secure frame not on UIParent", raw)
            if NETWORK.search(line) and not (f in NETWORK_OK and NETWORK_OK[f].search(line)): report(p, n, "network", raw)
            if RUN_TEXT.search(line): report(p, n, "runs text as code", raw)
            if CHAT.search(line) and f not in CHAT_SITES: report(p, n, "chat outside the audited call sites", raw)
        site = CHAT_SITES.get(f)
        if site == "auto":
            for n, raw in enumerate(lines, 1):
                if LOUD.search(code_part(raw)): report(p, n, "automatic chat may only use guild/party/raid", raw)
        elif site:
            fn = site[1]
            for g, gl in src.items():
                for n, raw in enumerate(gl, 1):
                    line = code_part(raw)
                    if re.search(r"\b" + fn + r"\s*\(", line) and not re.search(r"function\s+ns\." + fn, line) and "OnClick" not in line:
                        report(os.path.join(ADDON, g), n, fn + " called outside a click handler", raw)
    starters = {f: sum(1 for raw in lines if BUY_START.search(code_part(raw)) and not re.search(r"function\s+ns\.", raw)) for f, lines in src.items()}
    for f, k in starters.items():
        if k != BUY_STARTERS.get(f, 0): findings.append(f"CraftPath/{f}: {k} bulk-buy starters, expected {BUY_STARTERS.get(f, 0)} (each must be a player click)")
        b = sum(1 for raw in src[f] if re.search(r"(?<![\"'\w.:])BuyMerchantItem\s*\(", code_part(raw)))
        if b != BUY_CALLS.get(f, 0): findings.append(f"CraftPath/{f}: {b} BuyMerchantItem calls, expected {BUY_CALLS.get(f, 0)} (D1: one stack per click)")
        a = sum(len(ATTR.findall(code_part(raw))) for raw in src[f])
        if a != ATTR_OK.get(f, 0): findings.append(f"CraftPath/{f}: {a} SetAttribute calls, audited {ATTR_OK.get(f, 0)} (secure buttons, out of combat only)")
    pr = "\n".join(src.get("ProfOpen.lua", []))
    if re.search(r"C_Timer\.\w+\([^\n]*BulkBuy|C_Timer\.\w+\([^\n]*BuyMerchantItem", pr):
        findings.append("CraftPath/ProfOpen.lua: a timer starts a purchase (D1: only the player's click buys)")
    # the Workshop sends addon messages only when the player switched it on
    mk = "\n".join(src.get("Market.lua", []))
    if mk and not re.search(r"local function enabled\(\) return CraftPathCharDB and CraftPathCharDB\.market and CraftPathCharDB\.market\.on end", mk):
        findings.append("CraftPath/Market.lua: Workshop must stay opt-in (enabled() reads market.on)")


def audit_tree():
    for root, dirs, files in os.walk(ROOT):
        dirs[:] = [d for d in dirs if d not in (".git", "__pycache__", "media")]
        for f in files:
            p = os.path.join(root, f)
            if os.path.abspath(p) == SELF or not f.endswith(TEXT) or f.startswith("Data_"): continue
            for n, raw in enumerate(open(p, encoding="utf-8", errors="replace"), 1):
                if THIRD_PARTY.search(raw): report(p, n, "third-party name", raw)
                if SECRET.search(raw): report(p, n, "secret", raw)


def selftest():
    assert CALL.search('CastSpellByName("Enchanting")') and CALL.search("C_AuctionHouse.PostItem(a, b)")
    assert not CALL.search('pcall(hooksecurefunc, "PostAuction", f)')
    assert not CALL.search('"BuyMerchantItem", function') and not CALL.search("onPostAuction(x)")
    assert RUN_TEXT.search("loadstring(s)") and not RUN_TEXT.search("ns.Unload(x)")
    assert LOUD.search('SendChatMessage(m, "SAY")') and not LOUD.search('"GUILD"')
    assert THIRD_PARTY.search("see wowhead.com") and not THIRD_PARTY.search("Auctionator")
    assert CALL.search("O:SetPassThroughButtons('RightButton')") and CALL.search("SetRaidTarget(u, 8)")
    assert CALL_PCALL.search("pcall(CastSpellByName, n)") and not CALL_PCALL.search('pcall(hooksecurefunc, "UseContainerItem", f)')
    assert COMMENTED.search("-- SetRaidTarget(unit, 8)") and not COMMENTED.search("-- never SetPassThroughButtons: protected")
    assert ATTR.search('O:SetAttribute("type", "spell")') and BLIZZ[1][0].search("list.SearchBox:SetText(x)") and not BLIZZ[1][0].search('"SearchBoxTemplate"')
    assert BLIZZ[2][0].search('CreateFrame("Frame", nil, plate)') and not BLIZZ[2][0].search('CreateFrame("Frame", nil, UIParent)')


if __name__ == "__main__":
    selftest()
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    if not os.path.isdir(ADDON): sys.exit(f"no add-on folder at {ADDON}")
    audit_addon()
    audit_tree()
    print("\n".join(findings) if findings else "safety audit: clean")
    sys.exit(1 if findings else 0)
