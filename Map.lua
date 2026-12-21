-- Handheld Helper v0.4.5 - World map zoom
--
-- WoW gives addons a single pointer, so a real two-finger pinch can't be read
-- by an addon. What we can do:
--   * Windows turns a touch-screen pinch into "Ctrl + mouse wheel" for programs
--     that don't handle touch themselves. We make sure the map zooms on the
--     mouse wheel, so if your device passes the pinch on, pinching just works.
--   * Big + and - buttons in the corner of the map, which always work.
--   * Drag with one finger to move around when zoomed in (Blizzard's own).
--   * Maps that only have one zoom level get a few extra levels so there is
--     something to zoom into.

local ADDON, ns = ...

local CFG = {
    buttonSize = 44,
    extraLevels = { 1.5, 2, 3 },  -- multiples of the normal map size, for maps with one zoom level
}

local map, sc, holder, plus, minus
local setupDone = false

local function UpdateButtons()
    if not sc or not sc.zoomLevels or #sc.zoomLevels == 0 then return end
    plus:SetEnabled(not sc:IsAtMaxZoom())
    minus:SetEnabled(not sc:IsAtMinZoom())
end

local function AddZoomLevels(self)
    local levels = self.zoomLevels
    if not levels or #levels ~= 1 then return end
    local base = levels[1]
    for _, m in ipairs(CFG.extraLevels) do
        levels[#levels + 1] = { scale = base.scale * m, layerIndex = base.layerIndex }
    end
end

local function WheelZoom(self, delta)
    if delta > 0 then self:ZoomIn() else self:ZoomOut() end
end

local function MakeButton(text, onClick)
    local b = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
    b:SetSize(CFG.buttonSize, CFG.buttonSize)
    b:SetText(text)
    local fs = b:GetFontString()
    if fs and GameFontNormalHuge then fs:SetFontObject(GameFontNormalHuge) end
    b:SetScript("OnClick", function()
        onClick()
        UpdateButtons()
    end)
    return b
end

local function Setup()
    if setupDone then return end
    map = WorldMapFrame
    sc = map and map.ScrollContainer
    if not (sc and sc.ZoomIn and sc.ZoomOut and sc.CreateZoomLevels) then return end
    setupDone = true

    -- Extra zoom levels for maps that have only one.
    hooksecurefunc(sc, "CreateZoomLevels", AddZoomLevels)

    -- Some map versions switch the mouse wheel off. Turn it back on so a
    -- pinch (sent by Windows as Ctrl + wheel) zooms.
    if sc:GetScript("OnMouseWheel") == nop or not sc:GetScript("OnMouseWheel") then
        sc:EnableMouseWheel(true)
        sc:SetScript("OnMouseWheel", WheelZoom)
    end
    if sc.HookScript then
        sc:HookScript("OnMouseWheel", function() UpdateButtons() end)
    end

    -- + / - buttons, bottom right of the map picture.
    holder = CreateFrame("Frame", nil, map)
    holder:SetSize(CFG.buttonSize, CFG.buttonSize * 2 + 6)
    holder:SetPoint("BOTTOMRIGHT", sc, "BOTTOMRIGHT", -8, 8)
    holder:SetFrameLevel(sc:GetFrameLevel() + 100)
    plus = MakeButton("+", function() sc:ZoomIn() end)
    plus:SetPoint("TOP", holder, "TOP")
    minus = MakeButton("-", function() sc:ZoomOut() end)
    minus:SetPoint("BOTTOM", holder, "BOTTOM")

    -- Keep the buttons' enabled look right (map changes, gamepad stick zoom...).
    local t = 0
    holder:SetScript("OnUpdate", function(_, e)
        t = t + e
        if t > 0.2 then t = 0; UpdateButtons() end
    end)

    -- Rebuild the current map's zoom levels once, now that our hook is in.
    map:HookScript("OnShow", function()
        if sc.mapID and sc.zoomLevels and #sc.zoomLevels == 1 and not InCombatLockdown() then
            sc:OnCanvasSizeChanged()
        end
    end)
    if map:IsShown() and sc.mapID and not InCombatLockdown() then
        sc:OnCanvasSizeChanged()
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_LOGIN" or arg1 == "Blizzard_WorldMap" then
        Setup()
        if setupDone then ev:UnregisterAllEvents() end
    end
end)
