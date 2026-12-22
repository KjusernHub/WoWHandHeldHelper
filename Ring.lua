-- Handheld Helper v0.5.0 - Radial rings
--
-- Two ways to use a ring:
--   * Tap the ring button: the ring stays open. Tap a slot to use it, or tap
--     anywhere else on the ring (or the button again) to close it. This is the
--     reliable way on a touch screen: Windows often turns a finger swipe into
--     scrolling instead of a mouse drag, so WoW never sees the slide.
--   * Press and hold (mouse or a key binding), slide onto a slot and let go.
--     Let go in the middle to keep the ring open instead. Up to 10 slots per ring: spells, items, mounts, companions and
-- macros. You can have up to 5 rings, each with its own button.
--
-- How it stays combat-safe:
--   * Each ring button is a SecureActionButton. Its OnClick is wrapped by a
--     secure snippet: press shows the ring, release works out which slot the
--     cursor is pointing at and copies that slot's action into the button's
--     own "type"/"spell"/"item"/"macro" attributes just before Blizzard's
--     secure code runs it. That all happens in the restricted environment,
--     so it works in combat.
--   * What is IN a ring (and where the slots sit) can only change out of
--     combat. Edit mode closes itself when combat starts.
--   * Secure frames can't be deleted, so a removed ring's frames are just
--     hidden and reused if you add a ring again.
--   * We never touch your key bindings. The rings show up under
--     Key Bindings > Handheld Helper if you want to bind them yourself.

local ADDON, ns = ...

---------------------------------------------------------------------------
-- Config
---------------------------------------------------------------------------
local MAX_SLOTS = 10
local MAX_RINGS = 5
local LONG_PRESS = 0.8   -- seconds: hold the ring button, let go in the middle -> edit mode
local CFG = {
    buttonSize = 64,   -- ring button, default (each ring can change it: 40 - 112)
    minButton  = 40,
    maxButton  = 112,
    buttonStep = 8,
    slotSize   = 64,
    slotGap    = 14,
    radius     = 135,  -- minimum ring radius, grows if needed
    deadZone   = 45,   -- release this close to the centre = cancel
    cdFontSize = 26,   -- big cooldown text
    countFont  = 16,
    throttle   = 0.1,  -- seconds between cooldown refreshes while a ring is open
    minScale   = 0.7,  -- ring size (slots + radius), per ring
    maxScale   = 1.5,
    scaleStep  = 0.1,
}

local BUTTON_ICONS = {
    "Interface\\Icons\\INV_Misc_Rune_01",
    "Interface\\Icons\\INV_Misc_Bag_08",
    "Interface\\Icons\\INV_Misc_Book_09",
    "Interface\\Icons\\INV_Misc_Gear_01",
    "Interface\\Icons\\INV_Misc_Note_01",
}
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
    if not (a and b) or a.kind ~= b.kind then return false end
    if a.kind == "macro" then return a.name == b.name end
    return a.id == b.id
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
-- Saved data
--   HandheldHelperCharDB.rings = { { name = "Ring 1", slots = { [1..10] = entry } }, ... }
--   HandheldHelperDB.ringButtons = { [ringIndex] = { x, y } }  (offset from screen centre)
---------------------------------------------------------------------------
local db       -- HandheldHelperCharDB.rings (per character: spells are class-specific)
local objs = {}        -- ring index -> frames/state (created on demand, never destroyed)
local editingObj       -- the ring currently in edit mode, if any

local function RingName(i)
    return db[i] and db[i].name or ("Ring " .. i)
end

local function ButtonSize(i)
    return db[i] and db[i].buttonSize or CFG.buttonSize
end

local function RingScale(i)
    return db[i] and db[i].ringScale or 1
end

-- Release closer than this to the centre = cancel. Never smaller than the button you hold.
local function DeadZone(i)
    return math.max(CFG.deadZone, ButtonSize(i) * 0.7)
end

local function RingIcon(i)
    return db[i] and db[i].icon or BUTTON_ICONS[i] or BUTTON_ICONS[1]
end

local function ChooseIcon(i)
    if not ns.IconPicker or not db[i] then return end
    ns.IconPicker.Open("Choose an icon for " .. RingName(i), RingIcon(i), function(icon)
        if not db[i] then return end
        db[i].icon = icon   -- nil = back to the default
        if objs[i] then objs[i].button.icon:SetTexture(RingIcon(i)) end
        if ns.Settings and ns.Settings.Refresh then ns.Settings.Refresh() end
    end)
end

---------------------------------------------------------------------------
-- Secure snippet on each ring button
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
    if not fx or n == 0 then ring:Hide() return false end

    local dx = (fx - 0.5) * ring:GetWidth()
    local dy = (fy - 0.5) * ring:GetHeight()
    local dead = self:GetAttribute("hh-deadzone") or 0
    if dx * dx + dy * dy < dead * dead then
        -- Let go in the middle (a tap): the ring stays open, tap a slot to use it.
        -- A long hold there opens edit mode instead (touch has no right-click).
        self:CallMethod("CenterRelease")
        return false
    end
    ring:Hide()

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

-- A tap on an open ring's slot: close the ring, then let the slot's own
-- secure action run. In edit mode the slot does nothing (drag and drop instead).
local SLOT_SNIPPET = [=[
    if self:GetAttribute("hh-editing") then return false end
    local ring = self:GetFrameRef("ring")
    if ring then ring:Hide() end
]=]

-- A tap on the open ring anywhere but a slot closes it.
local CLOSER_SNIPPET = [=[
    local ring = self:GetFrameRef("ring")
    if ring then ring:Hide() end
    return false
]=]

local header   -- one secure header wraps all ring buttons
local ResizeActionButton   -- defined with StyleAsActionButton below

---------------------------------------------------------------------------
-- Ring object
---------------------------------------------------------------------------
local Ring = {}
Ring.__index = Ring

local unlocked = false

function Ring:Slots()
    local r = db[self.index]
    return r and r.slots
end

function Ring:Filled()
    local list, data = {}, self:Slots()
    if data then
        for i = 1, MAX_SLOTS do
            if data[i] then list[#list + 1] = i end
        end
    end
    return list
end

function Ring:PositionRing()
    -- Centre the ring on the button, nudged so the whole circle stays on screen.
    local button, ring = self.button, self.frame
    local bx, by = button:GetCenter()
    if not bx then return end
    local s = button:GetEffectiveScale() / UIParent:GetEffectiveScale()
    bx, by = bx * s, by * s
    local S = self.slotSize or CFG.slotSize
    local edge = self.radius + S * 0.75
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local cx = math.min(math.max(bx, edge), sw - edge)
    local cy = math.min(math.max(by, edge), sh - edge)
    local size = 2 * (self.radius + S) + 240   -- big, so a long drag past the slots still counts
    ring:ClearAllPoints()
    ring:SetSize(size, size)
    ring:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx, cy)
    -- Held hit area: covers the ring even when the ring had to shift away from the button.
    button:SetAttribute("hh-size", ButtonSize(self.index))
    button:SetAttribute("hh-bigsize", math.ceil((size + 2 * edge) / s))
end

function Ring:RefreshSlotVisual(i)
    local slot, data = self.slots[i], self:Slots()
    local e = data and data[i]
    slot.icon:SetTexture(EntryIcon(e) or (self.editing and "Interface\\Buttons\\UI-EmptySlot-Disabled") or nil)
    slot.icon:SetShown(e ~= nil or self.editing)
    slot.icon:SetDesaturated(false)
    ClearCooldown(slot.cd)
    slot.cdText:SetText("")
    slot.count:SetText("")
end

function Ring:Layout()
    local list
    if self.editing then
        list = {}
        for i = 1, MAX_SLOTS do list[i] = i end
    else
        list = self:Filled()
    end
    local n = #list
    local scale = RingScale(self.index)
    local S = math.floor(CFG.slotSize * scale + 0.5)
    self.slotSize = S
    local need = n * (S + CFG.slotGap * scale) / (2 * math.pi)
    -- Keep the slots clear of the cancel zone in the middle.
    self.radius = math.max(CFG.radius * scale, need, DeadZone(self.index) + S * 0.5 + 8)
    for i = 1, MAX_SLOTS do
        local slot = self.slots[i]
        ResizeActionButton(slot, S)
        slot.cdText:SetFont(STANDARD_TEXT_FONT, math.floor(CFG.cdFontSize * scale + 0.5), "THICKOUTLINE")
        slot.count:SetFont(STANDARD_TEXT_FONT, math.floor(CFG.countFont * scale + 0.5), "OUTLINE")
    end

    wipe(self.shownOrder)
    for i = 1, MAX_SLOTS do self.slots[i]:Hide() end
    for k, i in ipairs(list) do
        local ang = (k - 1) * 2 * math.pi / n
        self.shownOrder[k] = i
        local slot = self.slots[i]
        slot:ClearAllPoints()
        slot:SetPoint("CENTER", self.frame, "CENTER", self.radius * math.sin(ang), self.radius * math.cos(ang))
        self:RefreshSlotVisual(i)
        slot:Show()
    end
    self:PositionRing()
    self:PlaceEditPanel()
    self:LayoutWheel(self.editing and 0 or n)
end

-- Edit controls go above or below the ring, wherever there's more room.
function Ring:PlaceEditPanel()
    local panel = self.editPanel
    local _, cy = self.frame:GetCenter()
    if not cy then return end
    local s = self.frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    cy = cy * s
    local reach = self.radius + (self.slotSize or CFG.slotSize) * 0.5 + 14
    local below = cy - reach
    local above = UIParent:GetHeight() - cy - reach
    panel:ClearAllPoints()
    if below >= above then
        panel:SetPoint("TOP", self.frame, "CENTER", 0, -reach)
    else
        panel:SetPoint("BOTTOM", self.frame, "CENTER", 0, reach)
    end
    self.buttonSizeText:SetText("Button " .. ButtonSize(self.index))
    self.ringSizeText:SetText(string.format("Ring %d%%", math.floor(RingScale(self.index) * 100 + 0.5)))
end

function Ring:SizeButton()
    if InCombatLockdown() then return end
    ResizeActionButton(self.button, ButtonSize(self.index))
end

function Ring:PlaceButton()
    local button = self.button
    button:ClearAllPoints()
    self:SizeButton()
    local p = HandheldHelperDB.ringButtons and HandheldHelperDB.ringButtons[self.index]
    if p then
        button:SetPoint("CENTER", UIParent, "CENTER", p[1], p[2])
    else
        -- Right thumb. Extra rings line up to the left of the first one.
        button:SetPoint("CENTER", UIParent, "RIGHT", -210 - (self.index - 1) * 90, -80)
    end
end

-- Push the ring contents into the secure button's attributes. Out of combat only.
function Ring:Apply()
    if InCombatLockdown() then
        self.pendingApply = true
        return
    end
    self.pendingApply = false
    local button = self.button

    if not db[self.index] then
        -- Removed ring: park it.
        if self.editing then self:SetEditing(false) end
        button:SetAttribute("hh-n", 0)
        self.frame:Hide()
        button:Hide()
        return
    end
    button:Show()

    local data, list = self:Slots(), self:Filled()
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
    -- Each slot is a secure button too, so an open ring can be used by tapping.
    for i = 1, MAX_SLOTS do
        local slot, e = self.slots[i], (not self.editing) and data[i] or nil
        local t, spell, item, macro
        if e then
            if e.kind == "spell" then t, spell = "spell", e.id
            elseif e.kind == "item" then t, item = "item", "item:" .. e.id
            elseif e.kind == "macro" then t, macro = "macro", e.name
            end
        end
        slot:SetAttribute("type", t)
        slot:SetAttribute("spell", spell)
        slot:SetAttribute("item", item)
        slot:SetAttribute("macro", macro)
        slot:SetAttribute("hh-editing", self.editing or nil)
    end
    -- The closer would cover the ring button in edit mode, where you drag it.
    self.closer:SetShown(not self.editing)
    button:SetAttribute("hh-n", #list)
    button:SetAttribute("hh-deadzone", DeadZone(self.index))
    button:SetAttribute("hh-editing", self.editing or nil)
    button:SetAttribute("hh-unlocked", unlocked or nil)
    button.icon:SetTexture(RingIcon(self.index))
    self:SizeButton()
    button.badge:SetText(#db > 1 and self.index or "")
    button.label:SetShown(unlocked or self.editing)
    self:Layout()
end

function Ring:SetEditing(on)
    if on == self.editing then return end
    if InCombatLockdown() then
        if on then Print("can't edit a ring in combat.") end
        return
    end
    if on and not db[self.index] then return end
    if on and editingObj and editingObj ~= self then editingObj:SetEditing(false) end
    self.editing = on
    editingObj = on and self or (editingObj ~= self and editingObj or nil)
    self.dragging = nil
    self.editPanel:SetShown(on)
    self.title:SetText(RingName(self.index))
    self:Apply()
    if on then self.frame:Show() else self.frame:Hide() end
end

function Ring:DropOn(i)
    if not self.editing or InCombatLockdown() then return end
    local data = self:Slots()
    local new, unsupported = EntryFromCursor()
    local dragging = self.dragging
    if dragging and (not new or SameEntry(new, dragging.entry)) then
        new = dragging.entry
    end
    if not new then
        if unsupported then Print("that can't go in a ring (" .. unsupported .. ").") end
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
    self.dragging = nil
    self:Apply()
end

function Ring:AddToFirstFree()
    if InCombatLockdown() then
        Print("can't edit a ring in combat.")
        return
    end
    local data = self:Slots()
    for i = 1, MAX_SLOTS do
        if not data[i] then
            self:SetEditing(true)
            self:DropOn(i)
            return
        end
    end
    Print(RingName(self.index) .. " is full (10 slots). Drag something out first.")
end

-- Used by the item menu: add without opening edit mode. Returns true on success.
function Ring:AddEntry(entry)
    if InCombatLockdown() then
        Print("can't edit a ring in combat.")
        return
    end
    local data = self:Slots()
    for i = 1, MAX_SLOTS do
        if SameEntry(data[i], entry) then
            Print((EntryName(entry) or "That") .. " is already in " .. RingName(self.index) .. ".")
            return
        end
    end
    for i = 1, MAX_SLOTS do
        if not data[i] then
            data[i] = entry
            self:Apply()
            Print("added " .. (EntryName(entry) or "it") .. " to " .. RingName(self.index) .. ".")
            return true
        end
    end
    Print(RingName(self.index) .. " is full (10 slots). Remove something first.")
end

function Ring:RemoveEntry(entry)
    if InCombatLockdown() then
        Print("can't edit a ring in combat.")
        return
    end
    local data = self:Slots()
    for i = 1, MAX_SLOTS do
        if SameEntry(data[i], entry) then
            data[i] = nil
            self:Apply()
            Print("removed " .. (EntryName(entry) or "it") .. " from " .. RingName(self.index) .. ".")
            return true
        end
    end
end

function Ring:Contains(entry)
    local data = self:Slots()
    if not data then return false end
    for i = 1, MAX_SLOTS do
        if SameEntry(data[i], entry) then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Hover highlight + cooldowns (insecure, purely visual)
---------------------------------------------------------------------------
function Ring:HoveredSlot()
    if self.editing then return nil end
    local n = #self.shownOrder
    if n == 0 then return nil end
    local x, y = GetCursorPosition()
    local s = self.frame:GetEffectiveScale()
    local cx, cy = self.frame:GetCenter()
    local dx, dy = x / s - cx, y / s - cy
    local dead = DeadZone(self.index)
    if dx * dx + dy * dy < dead * dead then return nil, true end
    local ang = math.atan2(dx, dy)
    if ang < 0 then ang = ang + 2 * math.pi end
    local k = math.floor(ang / (2 * math.pi / n) + 0.5) % n + 1
    return self.shownOrder[k], false, k, n
end

-- Glowing wedge from the centre out to the slot you're pointing at.
-- Built from one texture by moving its four corners (SetVertexOffset);
-- falls back to a rotated beam on clients without that.
local UL, LL, UR, LR = 1, 2, 3, 4
function Ring:UpdateBeam(k, n)
    local beam, w = self.beam, self.wheel
    if not k then
        beam:Hide(); w.sel:Hide(); w.pointer:Hide()
        return
    end
    local ang = (k - 1) * 2 * math.pi / n
    if self.wheelScale then
        -- Blizzard angles go counter-clockwise from 3 o'clock; ours clockwise from 12.
        local b = math.pi / 2 - ang
        if self.wedgeAtlas then
            beam:Hide()
            local off = 20 * self.wheelScale
            w.sel:ClearAllPoints()
            w.sel:SetPoint("CENTER", self.visual, "CENTER", math.cos(b) * off, math.sin(b) * off)
            w.sel:SetRotation(b)
            w.sel:Show()
        end
        w.pointer:SetRotation(b)
        w.pointer:Show()
        if self.wedgeAtlas then return end
    end
    local dxu, dyu = math.sin(ang), math.cos(ang)   -- outwards
    local px, py = dyu, -dxu                         -- sideways
    local S = self.slotSize or CFG.slotSize
    local r0 = math.max(DeadZone(self.index) * 0.5, 12)
    local r1 = self.radius + S * 0.5
    local w0 = 6
    local w1 = math.min(S * 0.6, self.radius * math.tan(math.pi / n))
    if beam.SetVertexOffset then
        -- The texture is a 2x2 square on the centre; corners start at (+-1, +-1).
        local function corner(idx, bx, by, x, y) beam:SetVertexOffset(idx, x - bx, y - by) end
        corner(LL, -1, -1, dxu * r0 - px * w0, dyu * r0 - py * w0)
        corner(LR,  1, -1, dxu * r0 + px * w0, dyu * r0 + py * w0)
        corner(UL, -1,  1, dxu * r1 - px * w1, dyu * r1 - py * w1)
        corner(UR,  1,  1, dxu * r1 + px * w1, dyu * r1 + py * w1)
    else
        local mid = (r0 + r1) / 2
        beam:ClearAllPoints()
        beam:SetPoint("CENTER", self.visual, "CENTER", dxu * mid, dyu * mid)
        beam:SetSize(w1 * 1.4, r1 - r0)
        beam:SetRotation(-ang)
    end
    beam:Show()
end

---------------------------------------------------------------------------
-- Blizzard's own radial wheel art (the gamepad wheel used for stances etc.),
-- when the client has it. Falls back to our gold wedge when it doesn't.
---------------------------------------------------------------------------
local BLIZZ_WHEEL_SIZE = 375   -- the size Blizzard's wheel art is drawn for

local function HasAtlas(name)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

local function UseBlizzardWheel()
    return HandheldHelperDB and HandheldHelperDB.blizzardWheel ~= false and HasAtlas("Radial_Wheel_BG")
end

-- Size an atlas texture relative to its own size, scaled to our wheel.
local function SetScaledAtlas(tex, atlas, scale)
    local info = C_Texture.GetAtlasInfo(atlas)
    tex:SetAtlas(atlas)
    tex:SetSize((info and info.width or 64) * scale, (info and info.height or 64) * scale)
end

function Ring:LayoutWheel(n)
    local w = self.wheel
    if not UseBlizzardWheel() or n == 0 then
        w.bg:Hide(); w.frame:Hide(); w.sel:Hide(); w.pointer:Hide()
        self.wheelScale, self.wedgeAtlas = nil, nil
        return
    end
    local S = self.slotSize or CFG.slotSize
    local D = 2 * (self.radius + S * 0.5 + 12)
    local scale = D / BLIZZ_WHEEL_SIZE
    self.wheelScale = scale
    SetScaledAtlas(w.bg, "Radial_Wheel_BG", scale)
    w.bg:Show()
    local frameAtlas = ("Radial_Wheel_Frame_Count_%d"):format(n)
    if HasAtlas(frameAtlas) then
        SetScaledAtlas(w.frame, frameAtlas, scale)
        w.frame:Show()
    else
        w.frame:Hide()
    end
    local wedge = ("Radial_Wheel_Select_Wedge_Count_%d"):format(n)
    self.wedgeAtlas = HasAtlas(wedge) and wedge or nil
    if self.wedgeAtlas then SetScaledAtlas(w.sel, wedge, scale) end
    if HasAtlas("Radial_Wheel_Select_Pointer") then
        SetScaledAtlas(w.pointer, "Radial_Wheel_Select_Pointer", scale)
    end
    w.sel:Hide()
    w.pointer:Hide()
end

local function FormatCooldown(sec)
    if sec >= 3600 then return string.format("%dh", math.ceil(sec / 3600)) end
    if sec >= 60   then return string.format("%dm", math.ceil(sec / 60)) end
    if sec >= 10   then return string.format("%d", math.ceil(sec)) end
    return string.format("%.1f", sec)
end

-- Every frame while open: follow the finger.
function Ring:UpdateHover()
    local data = self:Slots()
    if not data then return end
    local hovered, inDead, k, n = self:HoveredSlot()
    if hovered == self.lastHovered and inDead == self.lastDead then return end
    self.lastHovered, self.lastDead = hovered, inDead
    for i = 1, MAX_SLOTS do
        self.slots[i].glow:SetShown(i == hovered)
    end
    self:UpdateBeam(hovered and k, n)
    if self.editing then
        self.centerLabel:SetText("")
    elseif hovered then
        self.centerLabel:SetTextColor(1, 0.82, 0)
        self.centerLabel:SetText(EntryName(data[hovered]) or "")
    elseif inDead and IsMouseButtonDown("LeftButton") then
        -- Still holding in the middle: letting go here keeps the ring open.
        self.centerLabel:SetTextColor(0.6, 0.6, 0.6)
        self.centerLabel:SetText("Tap a slot")
    else
        self.centerLabel:SetText("")
    end
end

function Ring:UpdateSlots()
    local data = self:Slots()
    if not data then return end
    local now = GetTime()
    for i = 1, MAX_SLOTS do
        local slot, e = self.slots[i], data[i]
        if slot:IsShown() then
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
    b.hl = hl
end

-- Resize a button made by StyleAsActionButton (art is centred, fixed size).
function ResizeActionButton(b, size)
    b:SetSize(size, size)
    b.icon:SetSize(size, size)
    b.border:SetSize(size * 1.82, size * 1.82)
    b.hl:SetSize(size, size)
end

function Ring:ShowSlotTooltip(slot)
    local data = self:Slots()
    local e = data and data[slot.index]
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
    if self.editing then
        GameTooltip:AddLine("Drag here to add. Drag out to move or remove. Right-click to clear.", 1, 1, 1, true)
    end
    GameTooltip:Show()
end

function Ring:BuildSlot(i)
    local R = self
    -- Secure, and a child of the secure ring frame, so tapping it can cast in combat.
    local slot = CreateFrame("Button", nil, self.frame, "SecureActionButtonTemplate")
    slot.index = i
    StyleAsActionButton(slot, CFG.slotSize)
    slot:SetFrameLevel(self.visual:GetFrameLevel() + 4)
    slot:SetAttribute("useOnKeyDown", false)
    SecureHandlerSetFrameRef(slot, "ring", self.frame)
    SecureHandlerWrapScript(slot, "OnClick", header, SLOT_SNIPPET)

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
    -- Edit mode only (insecure, runs before the secure click, which does nothing while editing).
    slot:SetScript("PreClick", function(self, mb)
        if not R.editing then return end
        if mb == "RightButton" then
            if InCombatLockdown() then return end
            R:Slots()[self.index] = nil
            R:Apply()
        elseif GetCursorInfo() then
            R:DropOn(self.index)
        end
    end)
    slot:SetScript("OnReceiveDrag", function(self) R:DropOn(self.index) end)
    slot:SetScript("OnDragStart", function(self)
        local data = R:Slots()
        if not R.editing or InCombatLockdown() or not data[self.index] then return end
        local e = data[self.index]
        data[self.index] = nil
        R.dragging = { from = self.index, entry = e }
        PickupEntry(e)
        R:RefreshSlotVisual(self.index)
    end)
    slot:SetScript("OnDragStop", function()
        -- Some things (mounts) can't be put on the cursor. Then we move them ourselves.
        if not R.dragging or GetCursorInfo() then return end
        for j = 1, MAX_SLOTS do
            if R.slots[j]:IsShown() and MouseIsOver(R.slots[j]) then
                R:DropOn(j)
                return
            end
        end
        R.dragging = nil   -- dropped outside the ring: removed
        R:Apply()
    end)
    slot:SetScript("OnEnter", function(self) if R.editing then R:ShowSlotTooltip(self) end end)
    slot:SetScript("OnLeave", function() GameTooltip:Hide() end)
    slot:Hide()
    self.slots[i] = slot
end

local function NewRing(index)
    local R = setmetatable({
        index = index,
        slots = {},
        shownOrder = {},
        radius = CFG.radius,
        editing = false,
    }, Ring)

    -- Secure container. Big and mouse-transparent; only its children show.
    local frame = CreateFrame("Frame", "HandheldHelperRing" .. index, UIParent, "SecureHandlerBaseTemplate")
    frame:SetFrameStrata("DIALOG")
    frame:EnableMouse(false)
    frame:Hide()
    R.frame = frame

    local visual = CreateFrame("Frame", nil, frame)
    visual:SetAllPoints()
    R.visual = visual
    local elapsed = 0
    visual:SetScript("OnShow", function()
        elapsed = CFG.throttle
        R.lastHovered, R.lastDead = -1, nil   -- force a redraw
        R:UpdateSlots()
        R:UpdateHover()
    end)
    visual:SetScript("OnUpdate", function(_, dt)
        R:UpdateHover()
        elapsed = elapsed + dt
        if elapsed < CFG.throttle then return end
        elapsed = 0
        R:UpdateSlots()
        -- A drag that ended outside any slot (with nothing on the cursor) removes the entry.
        if R.dragging and not GetCursorInfo() and not IsMouseButtonDown("LeftButton") then
            R.dragging = nil
            R:Apply()
        end
    end)

    -- Blizzard wheel art (shown only when the client has it, see LayoutWheel).
    R.wheel = {}
    R.wheel.bg = visual:CreateTexture(nil, "BACKGROUND")
    R.wheel.bg:SetPoint("CENTER")
    R.wheel.frame = visual:CreateTexture(nil, "BORDER")
    R.wheel.frame:SetPoint("CENTER")
    R.wheel.sel = visual:CreateTexture(nil, "ARTWORK")
    R.wheel.pointer = visual:CreateTexture(nil, "OVERLAY")
    R.wheel.pointer:SetPoint("CENTER")
    for _, t in pairs(R.wheel) do t:Hide() end

    -- Tap anywhere on the open ring except a slot: close it. Sits under the slots.
    R.closer = CreateFrame("Button", nil, frame, "SecureActionButtonTemplate")
    R.closer:SetAllPoints()
    R.closer:SetFrameLevel(visual:GetFrameLevel() + 1)
    R.closer:RegisterForClicks("AnyUp")
    SecureHandlerSetFrameRef(R.closer, "ring", frame)
    SecureHandlerWrapScript(R.closer, "OnClick", header, CLOSER_SNIPPET)

    R.beam = visual:CreateTexture(nil, "ARTWORK")
    R.beam:SetTexture("Interface\\Buttons\\WHITE8X8")
    R.beam:SetBlendMode("ADD")
    R.beam:SetPoint("CENTER")
    R.beam:SetSize(2, 2)
    -- Faint at the centre, bright gold at the slot.
    local inner, outer = 0.04, 0.45
    if R.beam.SetGradientAlpha then
        R.beam:SetGradientAlpha("VERTICAL", 1, 0.82, 0.2, inner, 1, 0.82, 0.2, outer)
    elseif CreateColor and R.beam.SetGradient then
        R.beam:SetGradient("VERTICAL", CreateColor(1, 0.82, 0.2, inner), CreateColor(1, 0.82, 0.2, outer))
    else
        R.beam:SetVertexColor(1, 0.82, 0.2, 0.3)
    end
    R.beam:Hide()

    R.centerLabel = visual:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    R.centerLabel:SetPoint("CENTER", 0, 0)
    R.centerLabel:SetWidth(CFG.radius * 1.4)

    for i = 1, MAX_SLOTS do R:BuildSlot(i) end


    -- Edit controls, placed above or below the ring by PlaceEditPanel.
    local panel = CreateFrame("Frame", nil, visual)
    panel:SetSize(300, 250)
    panel:Hide()
    R.editPanel = panel

    R.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    R.title:SetPoint("TOP", 0, 0)

    R.hint = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    R.hint:SetPoint("TOP", R.title, "BOTTOM", 0, -6)
    R.hint:SetWidth(300)
    R.hint:SetText("Drag spells, items, mounts or macros onto a slot. Drag the ring button in the middle to move it.")
    R.hint:SetWordWrap(true)

    local function SizeRow(anchor, onMinus, onPlus)
        local text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        text:SetWidth(110)
        local minus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        minus:SetSize(40, 32)
        minus:SetText("-")
        minus:SetScript("OnClick", onMinus)
        local plus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        plus:SetSize(40, 32)
        plus:SetText("+")
        plus:SetScript("OnClick", onPlus)
        text:SetPoint("TOP", anchor, "BOTTOM", 0, -18)
        minus:SetPoint("RIGHT", text, "LEFT", -4, 0)
        plus:SetPoint("LEFT", text, "RIGHT", 4, 0)
        return text
    end
    R.buttonSizeText = SizeRow(R.hint,
        function() ns.Ring.ChangeButtonSize(R.index, -CFG.buttonStep) end,
        function() ns.Ring.ChangeButtonSize(R.index, CFG.buttonStep) end)
    R.ringSizeText = SizeRow(R.buttonSizeText,
        function() ns.Ring.ChangeRingScale(R.index, -CFG.scaleStep) end,
        function() ns.Ring.ChangeRingScale(R.index, CFG.scaleStep) end)

    R.iconBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    R.iconBtn:SetSize(130, 32)
    R.iconBtn:SetPoint("TOP", R.ringSizeText, "BOTTOM", 0, -20)
    R.iconBtn:SetText("Change icon")
    R.iconBtn:SetScript("OnClick", function() ChooseIcon(R.index) end)

    -- Done sits in the panel, not in the middle of the ring: the middle is
    -- where the ring button is, and you need to be able to grab it to move it.
    R.doneBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    R.doneBtn:SetSize(130, 36)
    R.doneBtn:SetPoint("TOP", R.iconBtn, "BOTTOM", 0, -10)
    R.doneBtn:SetText("Done")
    R.doneBtn:SetScript("OnClick", function() R:SetEditing(false) end)

    -- The button you hold. Ring 1 keeps its old name so an existing key binding still works.
    local name = index == 1 and "HandheldHelperRingButton" or ("HandheldHelperRingButton" .. index)
    local button = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
    R.button = button
    StyleAsActionButton(button, CFG.buttonSize)
    button.icon:SetTexture(RingIcon(index))
    button:SetFrameStrata("HIGH")
    button:SetMovable(true)
    -- Pressed look (the button's own pushed texture would stretch with the hit area).
    button:HookScript("OnMouseDown", function(self)
        self.icon:SetVertexColor(0.6, 0.6, 0.6)
        self.pressedAt = GetTime()
    end)
    button:HookScript("OnMouseUp", function(self) self.icon:SetVertexColor(1, 1, 1) end)
    button:RegisterForClicks("AnyDown", "AnyUp")
    button:RegisterForDrag("LeftButton")
    -- Act on release no matter what the ActionButtonUseKeyDown setting is.
    button:SetAttribute("useOnKeyDown", false)

    button.badge = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
    button.badge:SetPoint("TOPLEFT", button.icon, "TOPLEFT", 4, -4)

    button.label = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    button.label:SetPoint("TOP", button, "BOTTOM", 0, -6)
    button.label:SetText("Drag to move")
    button.label:Hide()

    SecureHandlerSetFrameRef(button, "ring", frame)
    SecureHandlerWrapScript(button, "OnClick", header, SNIPPET)

    -- Called from the secure snippet via CallMethod.
    function button:ToggleEdit() R:SetEditing(not R.editing) end
    function button:EmptyHint()
        -- Nothing to pick: go straight to edit mode so you can fill it.
        if not InCombatLockdown() then
            R:SetEditing(true)
        else
            Print(RingName(R.index) .. " is empty. Fill it after combat.")
        end
    end
    function button:CenterRelease()
        if self.pressedAt and GetTime() - self.pressedAt >= LONG_PRESS and not InCombatLockdown() then
            R:SetEditing(true)
        end
    end

    -- Move the button: always while its ring is in edit mode, or for all rings after /hh unlock.
    button:SetScript("OnDragStart", function(self)
        if (unlocked or R.editing) and not InCombatLockdown() then
            if R.editing then R.frame:Hide() end   -- the ring follows once you let go
            self.moving = true
            self:SetClampedToScreen(true)
            self:StartMoving()
        end
    end)
    button:SetScript("OnDragStop", function(self)
        if not self.moving then return end
        self.moving = nil
        self:StopMovingOrSizing()
        if InCombatLockdown() then return end
        self:SetClampedToScreen(false)   -- must stay off: the held hit area is bigger than the screen edge allows
        -- Save as an offset from the screen centre so the hit area grows evenly around it.
        local x, y = self:GetCenter()
        local ux, uy = UIParent:GetCenter()
        local s = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
        HandheldHelperDB.ringButtons = HandheldHelperDB.ringButtons or {}
        HandheldHelperDB.ringButtons[R.index] = { x * s - ux, y * s - uy }
        R:PlaceButton()
        R:PositionRing()
        if R.editing then R.frame:Show() end
    end)
    button:SetScript("OnReceiveDrag", function() R:AddToFirstFree() end)
    button:SetScript("OnEnter", function(self)
        -- Carrying something over the button opens edit mode so you can drop it in.
        if GetCursorInfo() and not InCombatLockdown() then R:SetEditing(true) end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(RingName(R.index))
        GameTooltip:AddLine("Hold, slide to a slot and let go to use it.", 1, 1, 1, true)
        GameTooltip:AddLine("To edit: hold it for a second and let go without moving, or right-click.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    R:PlaceButton()
    objs[index] = R
    return R
end

local function ApplyAll()
    for i = 1, MAX_RINGS do
        if db[i] and not objs[i] then
            if InCombatLockdown() then break end
            NewRing(i)
        end
        if objs[i] then objs[i]:Apply() end
    end
    if ns.Settings and ns.Settings.Refresh then ns.Settings.Refresh() end
end

---------------------------------------------------------------------------
-- Public API (slash command, settings page, item menu)
---------------------------------------------------------------------------
ns.Ring = { MAX_RINGS = MAX_RINGS, MAX_SLOTS = MAX_SLOTS }

function ns.Ring.Count() return db and #db or 0 end
function ns.Ring.Refresh() if db then ApplyAll() end end
function ns.Ring.Name(i) return RingName(i) end
function ns.Ring.Icon(i) return RingIcon(i) end
function ns.Ring.ButtonSize(i) return ButtonSize(i) end
function ns.Ring.RingScale(i) return RingScale(i) end

-- delta as a fraction (0.1 = 10 %); returns the new scale.
function ns.Ring.ChangeRingScale(i, delta)
    if not db[i] then return end
    if InCombatLockdown() then
        Print("can't resize a ring in combat.")
        return RingScale(i)
    end
    local scale = RingScale(i) + delta
    scale = math.floor(scale * 10 + 0.5) / 10   -- keep it on clean 10 % steps
    scale = math.min(math.max(scale, CFG.minScale), CFG.maxScale)
    db[i].ringScale = scale ~= 1 and scale or nil
    if objs[i] then objs[i]:Apply() end
    if ns.Settings and ns.Settings.Refresh then ns.Settings.Refresh() end
    return scale
end

-- delta in UI units; returns the new size.
function ns.Ring.ChangeButtonSize(i, delta)
    if not db[i] then return end
    if InCombatLockdown() then
        Print("can't resize a ring button in combat.")
        return ButtonSize(i)
    end
    local size = math.min(math.max(ButtonSize(i) + delta, CFG.minButton), CFG.maxButton)
    db[i].buttonSize = size ~= CFG.buttonSize and size or nil
    if objs[i] then objs[i]:Apply() end   -- also updates the cancel zone and layout
    if ns.Settings and ns.Settings.Refresh then ns.Settings.Refresh() end
    return size
end
function ns.Ring.ChooseIcon(i) ChooseIcon(i) end

function ns.Ring.ToggleEdit(i)
    local R = objs[i or 1]
    if R then R:SetEditing(not R.editing) end
end

function ns.Ring.Rename(i, name)
    if not db[i] then return end
    name = name and name:match("^%s*(.-)%s*$") or ""
    db[i].name = name ~= "" and name or ("Ring " .. i)
    if objs[i] then objs[i].title:SetText(db[i].name) end
end

function ns.Ring.Add()
    if InCombatLockdown() then
        Print("can't add a ring in combat.")
        return
    end
    if #db >= MAX_RINGS then
        Print("you already have " .. MAX_RINGS .. " rings.")
        return
    end
    local i = #db + 1
    db[i] = { name = "Ring " .. i, slots = {} }
    ApplyAll()
    return i
end

function ns.Ring.Remove(i)
    if InCombatLockdown() then
        Print("can't remove a ring in combat.")
        return
    end
    if not db[i] then return end
    if #db <= 1 then
        Print("you need at least one ring. Use Clear to empty it instead.")
        return
    end
    for _, R in pairs(objs) do
        if R.editing then R:SetEditing(false) end
    end
    table.remove(db, i)
    -- Rings after it move down one place, buttons keep their spots on screen.
    local pos = HandheldHelperDB.ringButtons
    if pos then
        for j = i, MAX_RINGS do pos[j] = pos[j + 1] end
    end
    for j = i, MAX_RINGS do
        if objs[j] then objs[j]:PlaceButton() end
    end
    ApplyAll()
end

function ns.Ring.Clear(i)
    if InCombatLockdown() then
        Print("can't edit a ring in combat.")
        return
    end
    i = i or 1
    if not db[i] then return end
    wipe(db[i].slots)
    ApplyAll()
    Print(RingName(i) .. " cleared.")
end

function ns.Ring.SetUnlocked(on)
    if InCombatLockdown() then
        Print("can't move the ring buttons in combat.")
        return
    end
    unlocked = on
    for _, R in pairs(objs) do
        if on and R.editing then R:SetEditing(false) end
    end
    ApplyAll()
end

function ns.Ring.Reset()
    if InCombatLockdown() then return end
    HandheldHelperDB.ringButtons = nil
    for _, R in pairs(objs) do
        R:PlaceButton()
        R:PositionRing()
    end
end

-- For the gamepad item menu.
function ns.Ring.AddEntry(i, entry) return objs[i] and objs[i]:AddEntry(entry) end
function ns.Ring.RemoveEntry(i, entry) return objs[i] and objs[i]:RemoveEntry(entry) end
function ns.Ring.Contains(i, entry) return objs[i] and objs[i]:Contains(entry) end
function ns.Ring.ItemEntry(itemID)
    return { kind = "item", id = itemID, name = ItemName(itemID) }
end
function ns.Ring.SpellEntry(spellID)
    return { kind = "spell", id = spellID, name = SpellName(spellID) }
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
local pending = false
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        HandheldHelperDB = HandheldHelperDB or {}
        HandheldHelperCharDB = HandheldHelperCharDB or {}
        local cdb = HandheldHelperCharDB
        if not cdb.rings then
            -- v0.2/v0.3 had one ring in HandheldHelperCharDB.ring.
            cdb.rings = { { name = "Ring 1", slots = cdb.ring or {} } }
            cdb.ring = nil
        end
        if #cdb.rings == 0 then cdb.rings[1] = { name = "Ring 1", slots = {} } end
        db = cdb.rings
        if HandheldHelperDB.ringButton and not HandheldHelperDB.ringButtons then
            HandheldHelperDB.ringButtons = { HandheldHelperDB.ringButton }
        end
        HandheldHelperDB.ringButton = nil

        header = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
        unlocked = HandheldHelperDB.locked == false
        ApplyAll()
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- Still allowed to touch secure frames here; lockdown starts right after.
        for _, R in pairs(objs) do
            if R.editing then R:SetEditing(false) end
        end
    elseif not db then
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        local need = pending
        for i, R in pairs(objs) do
            if R.pendingApply then need = true end
        end
        if need then pending = false; ApplyAll() end
    elseif InCombatLockdown() then
        pending = true
    else
        ApplyAll()   -- entering world / screen changes: icons and positions
    end
end)

for i = 1, MAX_RINGS do
    local name = i == 1 and "HandheldHelperRingButton" or ("HandheldHelperRingButton" .. i)
    _G["BINDING_NAME_CLICK " .. name .. ":LeftButton"] = "Radial ring " .. i .. " (hold)"
end
