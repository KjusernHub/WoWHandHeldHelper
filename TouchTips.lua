-- Handheld Helper v0.4.5 - Touch tooltips
--
-- Touch screens have no "hover", and tapping an action button, a buff or a
-- bag item does something (casts, cancels, uses). So tooltips get their own
-- mode:
--   * Tap the "?" button (or /hh tips, or the key binding) to turn it on.
--     A see-through layer covers the screen, so taps don't cast or use
--     anything while you look.
--   * Press and hold anything: action bar buttons, buffs, spellbook spells,
--     bag items, character slots... Its tooltip shows big in the middle of
--     the screen. Slide your finger to look at the next thing. Let go and the
--     tooltip goes away.
--   * A quick tap keeps the tooltip up until you tap something else (handy
--     if Windows turns a long press into something else). Tap the same thing
--     again, or empty space, to close it.
--   * Tap "?" again (or press Escape) to go back to normal.
--
-- Nothing here is protected: we only show Blizzard's own GameTooltip by
-- running the frame's own OnEnter, then move and scale the tooltip. Your
-- bindings and Blizzard's gamepad cursor are left alone.

local ADDON, ns = ...

---------------------------------------------------------------------------
-- Config
---------------------------------------------------------------------------
local CFG = {
    buttonSize = 56,
    tipScale   = 1.5,   -- tooltip scale while in touch tooltip mode
    tipOffsetY = 0.08,  -- shift up from the screen centre (fraction of screen height)
    tapTime    = 0.25,  -- shorter than this = a tap (tooltip stays until the next tap)
    rescanMove = 8,     -- pixels the finger must move before we look for a new target
    rescanTime = 0.08,  -- seconds between looks while sliding
}

local BUTTON_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local PREFIX = "|cff33ff99Handheld Helper:|r "
local function Print(msg) print(PREFIX .. msg) end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local overlay, button
local active = false     -- tooltip mode on
local holding = false    -- finger/mouse is down on the overlay
local pinned = false     -- quick tap: tooltip stays up until the next tap
local target             -- frame whose tooltip is showing
local downTime = 0
local lastX, lastY, sinceScan = 0, 0, 0
local savedScale

---------------------------------------------------------------------------
-- Finding what's under the finger
---------------------------------------------------------------------------
local STRATA = {
    BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5,
    FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8,
}

local SKIP = {}  -- filled in Build(): our own frames, WorldFrame, UIParent

local function TakesMouse(f)
    if f.IsMouseMotionEnabled and f:IsMouseMotionEnabled() then return true end
    return f.IsMouseEnabled and f:IsMouseEnabled()
end

-- Could this frame show a tooltip? (Cheap checks first; no position check.)
local function Eligible(f)
    if SKIP[f] then return false end
    if f.IsForbidden and f:IsForbidden() then return false end
    if not f:IsVisible() or not TakesMouse(f) then return false end
    if not f:GetScript("OnEnter") then return false end
    return f:GetEffectiveAlpha() >= 0.05
end

-- Higher strata wins, then higher frame level, then the smaller frame
-- (a slot inside a panel beats the panel).
local function Better(a, b)
    local sa, sb = STRATA[a:GetFrameStrata()] or 0, STRATA[b:GetFrameStrata()] or 0
    if sa ~= sb then return sa > sb end
    local la, lb = a:GetFrameLevel(), b:GetFrameLevel()
    if la ~= lb then return la > lb end
    local wa, ha = a:GetSize()
    local wb, hb = b:GetSize()
    return (wa or 0) * (ha or 0) < (wb or 0) * (hb or 0)
end

-- Walking every frame in the UI is the slow part, so we do it once when the
-- finger goes down and keep the short list for sliding around.
local cache = {}

local function BuildCache()
    wipe(cache)
    local f = EnumerateFrames()
    while f do
        local ok, yes = pcall(Eligible, f)
        if ok and yes then cache[#cache + 1] = f end
        f = EnumerateFrames(f)
    end
end

local function FindTarget()
    local best
    for i = 1, #cache do
        local f = cache[i]
        local ok, hit = pcall(f.IsMouseOver, f)
        if ok and hit and f:IsVisible() and (not best or Better(f, best)) then
            best = f
        end
    end
    return best
end

---------------------------------------------------------------------------
-- Showing the tooltip
---------------------------------------------------------------------------
local function PlaceTooltip()
    if not GameTooltip:IsShown() then return end
    if GameTooltip:GetScale() ~= CFG.tipScale then
        GameTooltip:SetScale(CFG.tipScale)
    end
    -- Blizzard re-anchors the tooltip next to its owner on every refresh,
    -- so we put it back in the middle each frame while it's up.
    local s = CFG.tipScale
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint("CENTER", UIParent, "CENTER", 0, UIParent:GetHeight() * CFG.tipOffsetY / s)
end

local function LeaveTarget()
    if target then
        local onLeave = target:GetScript("OnLeave")
        if onLeave then pcall(onLeave, target, true) end
        target = nil
    end
    GameTooltip:Hide()
    if ResetCursor then ResetCursor() end
end

local function EnterTarget(f)
    if f == target then return end
    LeaveTarget()
    target = f
    if not f then return end
    local onEnter = f:GetScript("OnEnter")
    if onEnter then pcall(onEnter, f, true) end
    PlaceTooltip()
end

local function Rescan()
    local x, y = GetCursorPosition()
    lastX, lastY, sinceScan = x, y, 0
    EnterTarget(FindTarget())
end

---------------------------------------------------------------------------
-- Mode on / off
---------------------------------------------------------------------------
local function SetActive(on)
    if on == active then return end
    active = on
    holding, pinned = false, false
    if on then
        savedScale = GameTooltip:GetScale()
        GameTooltip:Hide()
        overlay:Show()
        button.icon:SetVertexColor(1, 0.82, 0)
    else
        LeaveTarget()
        overlay:Hide()
        if savedScale then GameTooltip:SetScale(savedScale) end
        button.icon:SetVertexColor(1, 1, 1)
    end
end

-- Global so Bindings.xml (and thus a gamepad button) can call it.
function HandheldHelper_ToggleTouchTips()
    SetActive(not active)
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function PlaceButton()
    button:ClearAllPoints()
    local p = HandheldHelperDB.tipsButton
    if p then
        button:SetPoint(p[1], UIParent, p[1], p[2], p[3])
    else
        button:SetPoint("CENTER", UIParent, "RIGHT", -210, 40)  -- just above the ring button
    end
end

local function Build()
    -- The see-through layer that eats taps while tooltip mode is on.
    overlay = CreateFrame("Frame", "HandheldHelperTouchTipsOverlay", UIParent)
    overlay:SetAllPoints(UIParent)
    overlay:SetFrameStrata("FULLSCREEN_DIALOG")
    overlay:EnableMouse(true)
    overlay:Hide()

    -- Thin gold edge so it's obvious the mode is on.
    local edge = overlay:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(1, 0.82, 0, 0.06)

    local banner = overlay:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    banner:SetPoint("TOP", overlay, "TOP", 0, -24)
    banner:SetText("Touch tooltips: hold anything to see what it is. Tap ? to go back.")

    overlay:SetScript("OnMouseDown", function()
        if button:IsMouseOver() then return end   -- handled by the button
        holding = true
        downTime = GetTime()
        local prev = pinned and target
        pinned = false
        LeaveTarget()
        BuildCache()
        Rescan()
        if prev and target == prev then
            -- Tapping the pinned thing again just closes its tooltip.
            LeaveTarget()
            holding = false
        end
    end)
    overlay:SetScript("OnMouseUp", function()
        if not holding then return end
        holding = false
        if target and GetTime() - downTime < CFG.tapTime then
            pinned = true          -- quick tap: keep it up
        else
            LeaveTarget()
        end
        wipe(cache)
    end)
    overlay:SetScript("OnUpdate", function(_, elapsed)
        if holding then
            sinceScan = sinceScan + elapsed
            local x, y = GetCursorPosition()
            local scale = UIParent:GetEffectiveScale()
            local moved = math.abs(x - lastX) + math.abs(y - lastY)
            if moved / scale > CFG.rescanMove and sinceScan > CFG.rescanTime then
                Rescan()
            end
        end
        if target then PlaceTooltip() end
    end)
    overlay:SetScript("OnHide", function()
        -- Escape (or anything else) closed us: tidy up.
        if active then SetActive(false) end
    end)
    -- Escape turns tooltip mode off.
    tinsert(UISpecialFrames, overlay:GetName())

    -- The "?" button. Sits above the overlay so it can always turn the mode off.
    button = CreateFrame("Button", "HandheldHelperTouchTipsButton", UIParent)
    button:SetSize(CFG.buttonSize, CFG.buttonSize)
    button:SetFrameStrata("FULLSCREEN_DIALOG")
    button:SetFrameLevel(overlay:GetFrameLevel() + 20)

    button.icon = button:CreateTexture(nil, "BACKGROUND")
    button.icon:SetAllPoints()
    button.icon:SetTexture(BUTTON_ICON)
    button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local border = button:CreateTexture(nil, "ARTWORK")
    border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    border:SetPoint("CENTER")
    border:SetSize(CFG.buttonSize * 1.82, CFG.buttonSize * 1.82)
    local hl = button:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    hl:SetBlendMode("ADD")

    button:HookScript("OnMouseDown", function(self) self.icon:SetAlpha(0.6) end)
    button:HookScript("OnMouseUp", function(self) self.icon:SetAlpha(1) end)
    button:SetScript("OnClick", HandheldHelper_ToggleTouchTips)
    button:SetScript("OnEnter", function(self)
        if active then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Touch tooltips")
        GameTooltip:AddLine("Tap, then hold anything to see its tooltip.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() if not active then GameTooltip:Hide() end end)

    button.label = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    button.label:SetPoint("TOP", button, "BOTTOM", 0, -6)
    button.label:SetText("Drag to move")
    button.label:Hide()

    button:SetMovable(true)
    button:SetClampedToScreen(true)
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnDragStart", function(self)
        if not HandheldHelperDB.locked then self:StartMoving() end
    end)
    button:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint(1)
        HandheldHelperDB.tipsButton = { point, x, y }
    end)

    SKIP[overlay] = true
    SKIP[button] = true
    SKIP[UIParent] = true
    if WorldFrame then SKIP[WorldFrame] = true end

    PlaceButton()
    button.label:SetShown(HandheldHelperDB.locked == false)
end

---------------------------------------------------------------------------
-- Public bits used by the slash command in HandheldHelper.lua
---------------------------------------------------------------------------
ns.Tips = {}
function ns.Tips.Toggle() HandheldHelper_ToggleTouchTips() end
function ns.Tips.SetUnlocked(on) if button then button.label:SetShown(on) end end
function ns.Tips.Reset()
    HandheldHelperDB.tipsButton = nil
    if button then PlaceButton() end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(_, _, arg1)
    if arg1 ~= ADDON then return end
    HandheldHelperDB = HandheldHelperDB or {}
    Build()
    ev:UnregisterAllEvents()
end)

BINDING_NAME_HANDHELDHELPER_TOUCHTIPS = "Toggle touch tooltips"
