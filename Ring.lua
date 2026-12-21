-- Handheld Helper v0.2.0 - Radial ring
--
-- Press and hold the ring button (touch, mouse or a key binding), slide onto a
-- slot and let go to use it. Let go on the button itself (or near the middle)
-- to cancel. Up to 10 slots: spells, items, mounts, companions and macros.
--
-- How it stays combat-safe:
--   * The ring button is a SecureActionButton. Its OnClick is wrapped by a
--     secure snippet: press shows the ring, release works out which slot the
--     cursor is pointing at and copies that slot's action into the button's
--     own "type"/"spell"/"item"/"macro" attributes just before Blizzard's
--     secure code runs it. That all happens in the restricted environment,
--     so it works in combat.
--   * What is IN the ring (and where the slots sit) can only change out of
--     combat. Edit mode closes itself when combat starts.
--   * We never touch your key bindings. The ring shows up under
--     Key Bindings > Handheld Helper if you want to bind it yourself.

local ADDON, ns = ...

---------------------------------------------------------------------------
-- Config
---------------------------------------------------------------------------
local MAX_SLOTS = 10
local CFG = {
    buttonSize = 64,   -- ring button
    slotSize   = 64,
    slotGap    = 14,
    radius     = 135,  -- minimum ring radius, grows if needed
    deadZone   = 45,   -- release this close to the centre = cancel
    cdFontSize = 26,   -- big cooldown text
    countFont  = 16,
    throttle   = 0.1,  -- seconds between cooldown refreshes while the ring is open
}

local BUTTON_ICON = "Interface\\Icons\\INV_Misc_Rune_01"
local PREFIX = "|cff33ff99Handheld Helper:|r "

local function Print(msg) print(PREFIX .. msg) end

---------------------------------------------------------------------------
-- API wrappers (Classic-style clients have moved some of these into C_*)
---------------------------------------------------------------------------
local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    return (GetSpellInfo(id))
end

local function SpellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
    return GetSpellTexture(id)
end

local function SpellCooldown(id)
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = C_Spell.GetSpellCooldown(id)
        if info then return info.startTime, info.duration end
        return
    end
    local start, duration = GetSpellCooldown(id)
    return start, duration
end

local function ItemName(id)
    if C_Item and C_Item.GetItemNameByID then return C_Item.GetItemNameByID(id) end
    return (GetItemInfo(id))
end

local function ItemIcon(id)
    if C_Item and C_Item.GetItemIconByID then return C_Item.GetItemIconByID(id) end
    return GetItemIcon(id)
end

local function ItemCooldown(id)
    if C_Container and C_Container.GetItemCooldown then return C_Container.GetItemCooldown(id) end
    if C_Item and C_Item.GetItemCooldown then return C_Item.GetItemCooldown(id) end
    return GetItemCooldown(id)
end

local function ItemCount(id)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id) end
    return GetItemCount(id)
end

local function ClearCooldown(cd)
    if cd.Clear then cd:Clear() else cd:SetCooldown(0, 0) end
end

local function PickupSpellID(id)
    if C_Spell and C_Spell.PickupSpell then C_Spell.PickupSpell(id) else PickupSpell(id) end
end

local function PickupItemID(id)
    if C_Item and C_Item.PickupItem then C_Item.PickupItem(id) else PickupItem(id) end
end

---------------------------------------------------------------------------
-- Slot entries: { kind = "spell"|"item"|"macro", id = number, name = string }
---------------------------------------------------------------------------
local data   -- HandheldHelperCharDB.ring, per character (spells are class-specific)

local function EntryName(e)
    if not e then return nil end
    if e.kind == "spell" then return SpellName(e.id) or e.name end
    if e.kind == "item"  then return ItemName(e.id) or e.name end
    if e.kind == "macro" then return e.name end
end

local function EntryIcon(e)
    if not e then return nil end
    if e.kind == "spell" then return SpellIcon(e.id) end
    if e.kind == "item"  then return ItemIcon(e.id) end
    if e.kind == "macro" then
        local _, icon = GetMacroInfo(e.name)
        return icon
    end
end

local function EntryCooldown(e)
    if e.kind == "spell" then return SpellCooldown(e.id) end
    if e.kind == "item"  then return ItemCooldown(e.id) end
    -- macros: no reliable cooldown source, skip
end

local function SameEntry(a, b)
    return a and b and a.kind == b.kind and a.id == b.id and a.name == b.name
end

-- Turn whatever is on the cursor into an entry (nil if unsupported).
local function EntryFromCursor()
    local kind, a, b, c = GetCursorInfo()
    if not kind then return nil end

    if kind == "item" then
        return { kind = "item", id = a, name = ItemName(a) }

    elseif kind == "spell" then
        local spellID = c
        if not spellID and GetSpellBookItemInfo then
            local _, id = GetSpellBookItemInfo(a, b)
            spellID = id
        end
        if spellID then return { kind = "spell", id = spellID, name = SpellName(spellID) } end

    elseif kind == "mount" and C_MountJournal then
        -- Mounts are summoned by their spell, which also gives us a cooldown.
        local _, spellID = C_MountJournal.GetMountInfoByID(a)
        if not spellID and C_MountJournal.GetDisplayedMountInfo then
            _, spellID = C_MountJournal.GetDisplayedMountInfo(a)
        end
        if spellID then return { kind = "spell", id = spellID, name = SpellName(spellID) } end

    elseif kind == "companion" and GetCompanionInfo then
        local _, _, spellID = GetCompanionInfo(b, a)
        if spellID then return { kind = "spell", id = spellID, name = SpellName(spellID) } end

    elseif kind == "macro" then
        local name = GetMacroInfo(a)
        if name then return { kind = "macro", name = name } end
    end
    return nil, kind
end

local function PickupEntry(e)
    if not e then return end
    if e.kind == "spell" then PickupSpellID(e.id)
    elseif e.kind == "item" then PickupItemID(e.id)
    elseif e.kind == "macro" then PickupMacro(e.name)
    end
end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------
local button  -- HandheldHelperRingButton (secure)
local ring    -- secure container, shown/hidden by the secure snippet
local visual  -- insecure child of ring: hover highlight, cooldown text
local slots = {}
local doneBtn, hint, centerLabel

local editing = false
local unlocked = false
local layoutAngles = {}   -- slot index -> angle (radians, clockwise from top)
local shownOrder = {}     -- position k -> slot index (normal mode)
local radius = CFG.radius
local pendingApply = false
local dragging            -- { from = slotIndex, entry = entry } while moving a slot in edit mode

---------------------------------------------------------------------------
-- Secure snippet on the ring button
---------------------------------------------------------------------------
local SNIPPET = [=[
    local ring = self:GetFrameRef("ring")

    if button == "RightButton" then
        if not down then self:CallMethod("ToggleEdit") end
        return false
    end

    if self:GetAttribute("hh-editing") or self:GetAttribute("hh-unlocked") then
        return false
    end

    local n = self:GetAttribute("hh-n") or 0
    local small = self:GetAttribute("hh-size")
    local big = self:GetAttribute("hh-bigsize")

    if down then
        if ring:IsShown() then
            -- A release got lost (alt-tab etc.). This press just closes the ring.
            ring:Hide()
            self:SetWidth(small)
            self:SetHeight(small)
            self:SetAttribute("hh-skipup", true)
            return false
        end
        if n == 0 then
            self:CallMethod("EmptyHint")
            return false
        end
        -- While held, the (invisible) hit area of the button grows to cover the
        -- whole ring, so letting go over a slot still counts as a click on us.
        self:SetWidth(big)
        self:SetHeight(big)
        ring:Show()
        return false
    end

    -- Release
    self:SetWidth(small)
    self:SetHeight(small)
    if self:GetAttribute("hh-skipup") then
        self:SetAttribute("hh-skipup", nil)
        return false
    end
    if not ring:IsShown() then return false end

    local fx, fy = ring:GetMousePosition()
    ring:Hide()
    if not fx or n == 0 then return false end

    local dx = (fx - 0.5) * ring:GetWidth()
    local dy = (fy - 0.5) * ring:GetHeight()
    local dead = self:GetAttribute("hh-deadzone") or 0
    if dx * dx + dy * dy < dead * dead then return false end   -- let go in the middle = cancel

    -- Angle clockwise from 12 o'clock, 0 .. 2pi
    local ang = math.atan2(dx, dy)
    if ang < 0 then ang = ang + 2 * math.pi end
    local k = floor(ang / (2 * math.pi / n) + 0.5) % n + 1
    local idx = self:GetAttribute("hh-pos" .. k)
    if not idx then return false end

    local t = self:GetAttribute("hh-type" .. idx)
    if not t then return false end
    self:SetAttribute("type", t)
    self:SetAttribute("spell", self:GetAttribute("hh-spell" .. idx))
    self:SetAttribute("item", self:GetAttribute("hh-item" .. idx))
    self:SetAttribute("macro", self:GetAttribute("hh-macro" .. idx))
    return "LeftButton"
]=]

---------------------------------------------------------------------------
-- Layout & secure attributes (out of combat only)
---------------------------------------------------------------------------
local function Filled()
    local list = {}
    for i = 1, MAX_SLOTS do
        if data[i] then list[#list + 1] = i end
    end
    return list
end

local function PositionRing()
    -- Centre the ring on the button, nudged so the whole circle stays on screen.
    local bx, by = button:GetCenter()
    if not bx then return end
    local s = button:GetEffectiveScale() / UIParent:GetEffectiveScale()
    bx, by = bx * s, by * s
    local edge = radius + CFG.slotSize * 0.75
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local cx = math.min(math.max(bx, edge), sw - edge)
    local cy = math.min(math.max(by, edge), sh - edge)
    local size = 2 * (radius + CFG.slotSize) + 240   -- big, so a long drag past the slots still counts
    ring:ClearAllPoints()
    ring:SetSize(size, size)
    ring:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx, cy)
    -- Held hit area: covers the ring even when the ring had to shift away from the button.
    button:SetAttribute("hh-size", CFG.buttonSize)
    button:SetAttribute("hh-bigsize", math.ceil((size + 2 * edge) / s))
end

local function RefreshSlotVisual(i)
    local slot, e = slots[i], data[i]
    slot.icon:SetTexture(EntryIcon(e) or (editing and "Interface\\Buttons\\UI-EmptySlot-Disabled") or nil)
    slot.icon:SetShown(e ~= nil or editing)
    slot.icon:SetDesaturated(false)
    ClearCooldown(slot.cd)
    slot.cdText:SetText("")
    slot.count:SetText("")
end

local function Layout()
    -- Which slots are visible, and at what angle.
    local list
    if editing then
        list = {}
        for i = 1, MAX_SLOTS do list[i] = i end
    else
        list = Filled()
    end
    local n = #list
    local need = n * (CFG.slotSize + CFG.slotGap) / (2 * math.pi)
    radius = math.max(CFG.radius, need)

    wipe(layoutAngles)
    wipe(shownOrder)
    for i = 1, MAX_SLOTS do slots[i]:Hide() end
    for k, i in ipairs(list) do
        local ang = (k - 1) * 2 * math.pi / n
        layoutAngles[i] = ang
        shownOrder[k] = i
        local slot = slots[i]
        slot:ClearAllPoints()
        slot:SetPoint("CENTER", ring, "CENTER", radius * math.sin(ang), radius * math.cos(ang))
        RefreshSlotVisual(i)
        slot:Show()
    end
    PositionRing()
end

-- Push the ring contents into the secure button's attributes.
local function Apply()
    if InCombatLockdown() then
        pendingApply = true
        return
    end
    pendingApply = false

    local list = Filled()
    for i = 1, MAX_SLOTS do
        local e = data[i]
        local t, spell, item, macro
        if e then
            if e.kind == "spell" then t, spell = "spell", e.id
            elseif e.kind == "item" then t, item = "item", "item:" .. e.id
            elseif e.kind == "macro" then t, macro = "macro", e.name
            end
        end
        button:SetAttribute("hh-type" .. i, t)
        button:SetAttribute("hh-spell" .. i, spell)
        button:SetAttribute("hh-item" .. i, item)
        button:SetAttribute("hh-macro" .. i, macro)
    end
    for k = 1, MAX_SLOTS do
        button:SetAttribute("hh-pos" .. k, list[k])
    end
    button:SetAttribute("hh-n", #list)
    button:SetAttribute("hh-deadzone", CFG.deadZone)
    button:SetAttribute("hh-editing", editing or nil)
    button:SetAttribute("hh-unlocked", unlocked or nil)
    Layout()
end

---------------------------------------------------------------------------
-- Edit mode
---------------------------------------------------------------------------
local function SetEditing(on)
    if on == editing then return end
    if InCombatLockdown() then
        if on then Print("can't edit the ring in combat.") end
        return
    end
    editing = on
    dragging = nil
    doneBtn:SetShown(on)
    hint:SetShown(on)
    Apply()
    if on then ring:Show() else ring:Hide() end
end

local function DropOn(i)
    if not editing or InCombatLockdown() then return end
    local new, unsupported = EntryFromCursor()
    if dragging and (not new or SameEntry(new, dragging.entry)) then
        new = dragging.entry
    end
    if not new then
        if unsupported then Print("that can't go in the ring (" .. unsupported .. ").") end
        return
    end
    ClearCursor()
    local old = data[i]
    data[i] = new
    if old and not SameEntry(old, new) then
        if dragging and not data[dragging.from] then
            data[dragging.from] = old     -- swap places
        else
            PickupEntry(old)              -- like action bars: the old one goes on the cursor
        end
    end
    dragging = nil
    Apply()
end

local function AddToFirstFree()
    if InCombatLockdown() then
        Print("can't edit the ring in combat.")
        return
    end
    for i = 1, MAX_SLOTS do
        if not data[i] then
            SetEditing(true)
            DropOn(i)
            return
        end
    end
    Print("the ring is full (10 slots). Drag something out first.")
end

---------------------------------------------------------------------------
-- Hover highlight + cooldowns (insecure, purely visual)
---------------------------------------------------------------------------
local function HoveredSlot()
    if editing then return nil end
    local n = #shownOrder
    if n == 0 then return nil end
    local x, y = GetCursorPosition()
    local s = ring:GetEffectiveScale()
    local cx, cy = ring:GetCenter()
    local dx, dy = x / s - cx, y / s - cy
    if dx * dx + dy * dy < CFG.deadZone * CFG.deadZone then return nil end
    local ang = math.atan2(dx, dy)
    if ang < 0 then ang = ang + 2 * math.pi end
    local k = math.floor(ang / (2 * math.pi / n) + 0.5) % n + 1
    return shownOrder[k]
end

local function FormatCooldown(sec)
    if sec >= 3600 then return string.format("%dh", math.ceil(sec / 3600)) end
    if sec >= 60   then return string.format("%dm", math.ceil(sec / 60)) end
    if sec >= 10   then return string.format("%d", math.ceil(sec)) end
    return string.format("%.1f", sec)
end

local function UpdateSlots()
    local now = GetTime()
    local hovered = HoveredSlot()
    for i = 1, MAX_SLOTS do
        local slot, e = slots[i], data[i]
        if slot:IsShown() then
            slot.glow:SetShown(i == hovered)
            if e then
                if not slot.icon:GetTexture() then slot.icon:SetTexture(EntryIcon(e)) end
                local start, duration = EntryCooldown(e)
                if start and duration and duration > 1.5 and start > 0 then
                    local left = start + duration - now
                    if left > 0 then
                        slot.cd:SetCooldown(start, duration)
                        slot.cdText:SetText(FormatCooldown(left))
                    else
                        slot.cdText:SetText("")
                    end
                else
                    ClearCooldown(slot.cd)
                    slot.cdText:SetText("")
                end
                if e.kind == "item" then
                    local count = ItemCount(e.id) or 0
                    slot.count:SetText(count > 1 and count or "")
                    slot.icon:SetDesaturated(count == 0)
                end
            end
        end
    end
    if editing then
        centerLabel:SetText("")
    else
        centerLabel:SetText(hovered and EntryName(data[hovered]) or "")
    end
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function StyleAsActionButton(b, size)
    -- Blizzard's own action button art, so it looks at home.
    b:SetSize(size, size)
    b.icon = b:CreateTexture(nil, "BACKGROUND")
    b.icon:SetSize(size, size)
    b.icon:SetPoint("CENTER")
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    local border = b:CreateTexture(nil, "ARTWORK")
    border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    border:SetPoint("CENTER")
    border:SetSize(size * 1.82, size * 1.82)
    b.border = border

    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    hl:SetBlendMode("ADD")
    hl:SetSize(size, size)
    hl:SetPoint("CENTER")
end

local function ShowSlotTooltip(slot)
    local e = data[slot.index]
    GameTooltip:SetOwner(slot, "ANCHOR_RIGHT")
    if e and e.kind == "spell" then
        GameTooltip:SetSpellByID(e.id)
    elseif e and e.kind == "item" then
        GameTooltip:SetItemByID(e.id)
    elseif e then
        GameTooltip:SetText(e.name)
    else
        GameTooltip:SetText("Empty slot")
    end
    if editing then
        GameTooltip:AddLine("Drag here to add. Drag out to move or remove. Right-click to clear.", 1, 1, 1, true)
    end
    GameTooltip:Show()
end

local function BuildSlot(i)
    local slot = CreateFrame("Button", nil, visual)
    slot.index = i
    StyleAsActionButton(slot, CFG.slotSize)
    slot:SetFrameLevel(visual:GetFrameLevel() + 2)

    slot.glow = slot:CreateTexture(nil, "OVERLAY")
    slot.glow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    slot.glow:SetBlendMode("ADD")
    slot.glow:SetAllPoints(slot.icon)
    slot.glow:Hide()

    slot.cd = CreateFrame("Cooldown", nil, slot, "CooldownFrameTemplate")
    slot.cd:SetAllPoints(slot.icon)
    if slot.cd.SetHideCountdownNumbers then slot.cd:SetHideCountdownNumbers(true) end
    if slot.cd.SetDrawEdge then slot.cd:SetDrawEdge(false) end

    -- Text sits on its own frame above the cooldown swipe.
    local over = CreateFrame("Frame", nil, slot)
    over:SetAllPoints()
    over:SetFrameLevel(slot.cd:GetFrameLevel() + 2)
    slot.cdText = over:CreateFontString(nil, "OVERLAY")
    slot.cdText:SetFont(STANDARD_TEXT_FONT, CFG.cdFontSize, "THICKOUTLINE")
    slot.cdText:SetPoint("CENTER")
    slot.cdText:SetTextColor(1, 0.82, 0)
    slot.count = over:CreateFontString(nil, "OVERLAY")
    slot.count:SetFont(STANDARD_TEXT_FONT, CFG.countFont, "OUTLINE")
    slot.count:SetPoint("BOTTOMRIGHT", -3, 3)

    slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    slot:RegisterForDrag("LeftButton")
    slot:SetScript("OnClick", function(self, mb)
        if not editing then return end
        if mb == "RightButton" then
            if InCombatLockdown() then return end
            data[self.index] = nil
            Apply()
        elseif GetCursorInfo() then
            DropOn(self.index)
        end
    end)
    slot:SetScript("OnReceiveDrag", function(self) DropOn(self.index) end)
    slot:SetScript("OnDragStart", function(self)
        if not editing or InCombatLockdown() or not data[self.index] then return end
        local e = data[self.index]
        data[self.index] = nil
        dragging = { from = self.index, entry = e }
        PickupEntry(e)
        RefreshSlotVisual(self.index)
    end)
    slot:SetScript("OnDragStop", function(self)
        -- Some things (mounts) can't be put on the cursor. Then we move them ourselves.
        if not dragging or GetCursorInfo() then return end
        for j = 1, MAX_SLOTS do
            if slots[j]:IsShown() and MouseIsOver(slots[j]) then
                DropOn(j)
                return
            end
        end
        dragging = nil   -- dropped outside the ring: removed
        Apply()
    end)
    slot:SetScript("OnEnter", function(self) if editing then ShowSlotTooltip(self) end end)
    slot:SetScript("OnLeave", function() GameTooltip:Hide() end)
    slot:Hide()
    slots[i] = slot
end

local function PlaceButton()
    button:ClearAllPoints()
    local p = HandheldHelperDB.ringButton
    button:SetSize(CFG.buttonSize, CFG.buttonSize)
    if p then
        button:SetPoint("CENTER", UIParent, "CENTER", p[1], p[2])
    else
        button:SetPoint("CENTER", UIParent, "RIGHT", -210, -80)   -- right thumb
    end
end

local function Build()
    -- Secure container. Big and mouse-transparent; only its children show.
    ring = CreateFrame("Frame", "HandheldHelperRing", UIParent, "SecureHandlerBaseTemplate")
    ring:SetFrameStrata("DIALOG")
    ring:EnableMouse(false)
    ring:Hide()

    visual = CreateFrame("Frame", nil, ring)
    visual:SetAllPoints()
    local elapsed = 0
    visual:SetScript("OnShow", function() elapsed = CFG.throttle; UpdateSlots() end)
    visual:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < CFG.throttle then return end
        elapsed = 0
        UpdateSlots()
        -- A drag that ended outside any slot (with nothing on the cursor) removes the entry.
        if dragging and not GetCursorInfo() and not IsMouseButtonDown("LeftButton") then
            dragging = nil
            Apply()
        end
    end)

    centerLabel = visual:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    centerLabel:SetPoint("CENTER", 0, 0)
    centerLabel:SetWidth(CFG.radius * 1.4)

    for i = 1, MAX_SLOTS do BuildSlot(i) end

    doneBtn = CreateFrame("Button", nil, visual, "UIPanelButtonTemplate")
    doneBtn:SetSize(90, 36)
    doneBtn:SetPoint("CENTER")
    doneBtn:SetText("Done")
    doneBtn:SetScript("OnClick", function() SetEditing(false) end)
    doneBtn:Hide()

    hint = visual:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    hint:SetPoint("BOTTOM", doneBtn, "TOP", 0, 10)
    hint:SetWidth(CFG.radius * 1.4)
    hint:SetText("Drag spells, items, mounts or macros onto a slot.")
    hint:Hide()

    -- The button you hold.
    button = CreateFrame("Button", "HandheldHelperRingButton", UIParent, "SecureActionButtonTemplate")
    StyleAsActionButton(button, CFG.buttonSize)
    button.icon:SetTexture(BUTTON_ICON)
    button:SetFrameStrata("HIGH")
    button:SetMovable(true)
    -- Pressed look (the button's own pushed texture would stretch with the hit area).
    button:HookScript("OnMouseDown", function(self) self.icon:SetVertexColor(0.6, 0.6, 0.6) end)
    button:HookScript("OnMouseUp", function(self) self.icon:SetVertexColor(1, 1, 1) end)
    button:RegisterForClicks("AnyDown", "AnyUp")
    button:RegisterForDrag("LeftButton")
    -- Act on release no matter what the ActionButtonUseKeyDown setting is.
    button:SetAttribute("useOnKeyDown", false)

    button.label = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    button.label:SetPoint("TOP", button, "BOTTOM", 0, -6)
    button.label:SetText("Drag to move")
    button.label:Hide()

    SecureHandlerSetFrameRef(button, "ring", ring)
    local header = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
    SecureHandlerWrapScript(button, "OnClick", header, SNIPPET)

    -- Called from the secure snippet via CallMethod.
    function button:ToggleEdit() SetEditing(not editing) end
    function button:EmptyHint()
        Print("the ring is empty. Right-click the ring button, type /hh edit, or drag something onto it.")
    end

    button:SetScript("OnDragStart", function(self)
        if unlocked and not InCombatLockdown() then
            self:SetClampedToScreen(true)
            self:StartMoving()
        end
    end)
    button:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if InCombatLockdown() then return end
        self:SetClampedToScreen(false)   -- must stay off: the held hit area is bigger than the screen edge allows
        -- Save as an offset from the screen centre so the hit area grows evenly around it.
        local x, y = self:GetCenter()
        local ux, uy = UIParent:GetCenter()
        local s = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
        HandheldHelperDB.ringButton = { x * s - ux, y * s - uy }
        PlaceButton()
        PositionRing()
    end)
    button:SetScript("OnReceiveDrag", AddToFirstFree)
    button:SetScript("OnEnter", function(self)
        -- Carrying something over the button opens edit mode so you can drop it in.
        if GetCursorInfo() and not InCombatLockdown() then SetEditing(true) end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Radial ring")
        GameTooltip:AddLine("Hold, slide to a slot and let go to use it.", 1, 1, 1, true)
        GameTooltip:AddLine("Right-click or /hh edit to change what's in it.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    PlaceButton()
end

---------------------------------------------------------------------------
-- Public bits used by the slash command in HandheldHelper.lua
---------------------------------------------------------------------------
ns.Ring = {}

function ns.Ring.ToggleEdit() SetEditing(not editing) end

function ns.Ring.SetUnlocked(on)
    if InCombatLockdown() then
        Print("can't move the ring button in combat.")
        return
    end
    unlocked = on
    if on then SetEditing(false) end
    button.label:SetShown(on)
    Apply()
end

function ns.Ring.Reset()
    if InCombatLockdown() then return end
    HandheldHelperDB.ringButton = nil
    PlaceButton()
    PositionRing()
end

function ns.Ring.Clear()
    if InCombatLockdown() then
        Print("can't edit the ring in combat.")
        return
    end
    wipe(data)
    Apply()
    Print("ring cleared.")
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("DISPLAY_SIZE_CHANGED")
ev:RegisterEvent("UI_SCALE_CHANGED")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        HandheldHelperDB = HandheldHelperDB or {}
        HandheldHelperCharDB = HandheldHelperCharDB or {}
        HandheldHelperCharDB.ring = HandheldHelperCharDB.ring or {}
        data = HandheldHelperCharDB.ring
        Build()
        unlocked = HandheldHelperDB.locked == false
        button.label:SetShown(unlocked)
        Apply()
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- Still allowed to touch secure frames here; lockdown starts right after.
        SetEditing(false)
    elseif not data then
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingApply then Apply() end
    elseif InCombatLockdown() then
        pendingApply = true
    else
        Apply()   -- entering world / screen changes: icons and positions
    end
end)

_G["BINDING_NAME_CLICK HandheldHelperRingButton:LeftButton"] = "Radial ring (hold)"
