-- A craft row opens its profession (the author): when the game's profession window is shut (or shows another profession), a click
-- on a "craft"/"make" row opens the right one and then selects the recipe. Opening a profession is a spell cast, which only
-- a secure button may do, so one secure button (type "spell") is laid over the row under the mouse, out of combat only.
-- It is placed by screen position (never anchored to our rows, which move while you scroll); in combat the row only selects.
local _, ns = ...
local safe = ns.safe
local LINE_SPELL = { [171] = 2259, [164] = 2018, [333] = 7411, [202] = 4036, [165] = 2108, [197] = 3908, [185] = 2550, [129] = 3273 }

local function openLine()
    local pf = rawget(_G, "ProfessionsFrame") or rawget(_G, "TradeSkillFrame")
    if not (pf and pf:IsShown()) then return nil end
    local info = C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo and safe(C_TradeSkillUI.GetBaseProfessionInfo)
    return type(info) == "table" and info.professionID or nil
end
-- the client's name of the profession spell (what the secure button casts)
function ns.ProfessionSpellName(line)
    local id = LINE_SPELL[line or 0]
    return id and ns.SpellName(id) or nil
end

local O = CreateFrame("Button", "CraftifyOpenProfession", UIParent, "SecureActionButtonTemplate")
O:SetAttribute("type", "spell"); O:Hide()
O:SetFrameStrata("DIALOG")
ns.ProfOverlay = O -- the offline test
-- clicks fire on the edge the game's action buttons use (QA 12-05, like the enchant button: ActionButtonUseKeyDown)
local function registerClicks()
    local down = C_CVar and C_CVar.GetCVarBool and safe(C_CVar.GetCVarBool, "ActionButtonUseKeyDown")
    if down == nil and GetCVarBool then down = safe(GetCVarBool, "ActionButtonUseKeyDown") end
    O:RegisterForClicks(down and "LeftButtonDown" or "LeftButtonUp")
end
registerClicks()
-- right-click belongs to the row under it ("skip this step"): passed through where the client can, else forwarded
O.passRight = O.SetPassThroughButtons and pcall(O.SetPassThroughButtons, O, "RightButton") or false
O:SetScript("OnMouseUp", function(self, button)
    if rawget(self, "passRight") or button ~= "RightButton" then return end
    local r = rawget(self, "row"); local fn = r and r:GetScript("OnClick")
    if fn then ns.Try("prof right-click", fn, r, "RightButton") end
end)
O:SetScript("PreClick", function(self) ns.pendingRecipe = rawget(self, "recipe") end)
O:SetScript("OnEnter", function(self) local r = rawget(self, "row"); local fn = r and r:GetScript("OnEnter"); if fn then pcall(fn, r) end end)
O:SetScript("OnLeave", function(self)
    GameTooltip:Hide()
    if not InCombatLockdown() then self:Hide() end
end)
-- the panel closed, scrolled or laid its rows out again: the cover must not outlive its row (QA 12-05: the next click cast the
-- old profession). Still over a row after a relayout: that row's own hover covers it again with its current data.
function ns.ProfOverlayHide(relayout)
    if InCombatLockdown() or not O:IsShown() then return end
    local row = rawget(O, "row")
    O:Hide(); O.row = nil
    if relayout and row and C_Timer then
        C_Timer.After(0, function()
            local fn = row:IsVisible() and row:IsMouseOver() and row:GetScript("OnEnter")
            if fn then pcall(fn, row) end
        end)
    end
end
if ns.Panel then ns.Panel:HookScript("OnHide", function() ns.ProfOverlayHide() end) end

-- the mouse came onto a row: if it's a craft row of a profession that isn't open, cover it with the secure button
function ns.ProfHover(row, o)
    if InCombatLockdown() or not (o and (o.kind == "craft" or o.kind == "make") and o.spell) then return end
    local r = ns.RECIPES and ns.RECIPES[o.spell]
    local line = r and r[1]
    local name = ns.ProfessionSpellName(line)
    if not name or openLine() == line then return end
    local s, us = row:GetEffectiveScale(), UIParent:GetEffectiveScale()
    local l, t, w, h = row:GetLeft(), row:GetTop(), row:GetWidth(), row:GetHeight()
    if type(l) ~= "number" or type(t) ~= "number" or type(s) ~= "number" or type(us) ~= "number" or us == 0 then return end
    O:ClearAllPoints()
    O:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * s / us, t * s / us)
    O:SetSize(w * s / us, h * s / us)
    O:SetAttribute("spell", name)
    O.recipe, O.row = o.spell, row
    registerClicks() -- the player may have changed the CVar since
    O:Show()
end
-- after the window opens: select the recipe the click was for
local ev = CreateFrame("Frame")
ev:RegisterEvent("TRADE_SKILL_SHOW"); ev:RegisterEvent("PLAYER_REGEN_DISABLED")
function ns.ProfOpenEvent(e)
    if e == "PLAYER_REGEN_DISABLED" then O:Hide(); return end -- the last moment it may be hidden
    if not InCombatLockdown() then O:Hide() end -- QA P1: the window is open now; a 2nd click on the cover would cast it again (closes it)
    local spell = ns.pendingRecipe
    if not spell then return end
    ns.pendingRecipe = nil
    C_Timer.After(0.5, function() if ns.SelectRecipe then ns.Try("prof select", ns.SelectRecipe, spell) end end)
end
ev:SetScript("OnEvent", function(_, e) ns.Try("prof open", ns.ProfOpenEvent, e) end)
