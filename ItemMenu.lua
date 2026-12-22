-- Handheld Helper v0.5.0 - "Add to ring" in the gamepad item menu
--
-- With Blizzard's gamepad mode on, Y on an item in the bag opens a small
-- "more actions" menu. Blizzard tags that menu "MORE_CONTEXT_ACTIONS", and
-- Menu.ModifyMenu is the supported way for addons to add lines to a tagged
-- menu. We add one line per ring: "Add to <ring>" or "Remove from <ring>".
--
-- The same tag is used by a few other gamepad screens. We only add lines when
-- the thing the menu was opened on is a bag item (or something that clearly
-- carries a spell ID), so other menus are left alone.

local ADDON, ns = ...

local function SafeCall(obj, method)
    local f = obj[method]
    if type(f) ~= "function" then return nil end
    local ok, v = pcall(f, obj)
    if ok then return v end
end

-- Work out what the menu was opened on.
local function EntryForOwner(owner)
    if type(owner) ~= "table" or not ns.Ring then return nil end

    -- Bag item buttons (combined bag and single bags).
    local bag = SafeCall(owner, "GetBagID")
    local slot = SafeCall(owner, "GetID")
    if bag and slot and C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info and info.itemID then
            return ns.Ring.ItemEntry(info.itemID)
        end
        return nil
    end

    -- Spell-ish buttons, if a gamepad screen ever uses this menu for them.
    local spellID = rawget(owner, "spellID") or SafeCall(owner, "GetSpellID")
    if type(spellID) == "number" and spellID > 0 then
        return ns.Ring.SpellEntry(spellID)
    end
end

local function AddRingLines(owner, rootDescription)
    -- Opt-in (Settings): adding lines to Blizzard's gamepad menu may upset its
    -- focus handling, which is what the first in-game test hinted at.
    if not (HandheldHelperDB and HandheldHelperDB.itemMenu) then return end
    local entry = EntryForOwner(owner)
    if not entry then return end
    local count = ns.Ring.Count()
    if count == 0 then return end

    rootDescription:CreateDivider()
    for i = 1, count do
        local name = ns.Ring.Name(i)
        if ns.Ring.Contains(i, entry) then
            rootDescription:CreateButton("Remove from " .. name, function()
                ns.Ring.RemoveEntry(i, entry)
            end)
        else
            rootDescription:CreateButton("Add to " .. name, function()
                ns.Ring.AddEntry(i, entry)
            end)
        end
    end
end

-- Only hooked when turned on in settings (takes effect after /reload), so
-- with it off we don't touch Blizzard's menu at all.
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
    if not (HandheldHelperDB and HandheldHelperDB.itemMenu) then return end
    if not (Menu and Menu.ModifyMenu) then return end
    Menu.ModifyMenu("MORE_CONTEXT_ACTIONS", function(owner, rootDescription)
        -- Never let a mistake here break Blizzard's menu, but still report it.
        local ok, err = pcall(AddRingLines, owner, rootDescription)
        if not ok then geterrorhandler()(err) end
    end)
end)
