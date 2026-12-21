-- Handheld Helper v0.4.6 - Tidy combined bag
--
-- With Blizzard's gamepad mode on, the combined bag puts one bag icon per bag
-- into the item grid (the gamepad uses them to jump between bags and to
-- collapse a bag). They take up item slots and make the grid look messy.
-- This hides them and lays the items out again, so only item slots show.
--
-- Kept deliberately light so Blizzard's gamepad cursor keeps working:
--   * We only hide those icons and move the item buttons. We never write
--     into Blizzard's bag or gamepad tables, so nothing gets tainted.
--   * If one of your bags is collapsed (gamepad "Collapse"), we leave
--     Blizzard's layout alone so you can still see and expand it.
--   * /hh bagicons turns this off and on.
--   * Does nothing in combat if the bag frame is protected; catches up after.

local ADDON, ns = ...

local SPACING = 5  -- Blizzard's ITEM_SPACING_X / ITEM_SPACING_Y

local frame           -- ContainerFrameCombinedBags
local hidden = {}     -- bag icon buttons we hid -> true
local dividers = {}   -- our own bag end divider lines
local pending = false
local hooked = false

local function Enabled()
    -- Off unless turned on in settings: moving Blizzard's bag buttons may upset
    -- gamepad navigation in the bag (seen in the first in-game test).
    return HandheldHelperDB and HandheldHelperDB.hideBagIcons == true
end

local function GamepadUI()
    return InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()
end

local function BagButtons()
    local list = {}
    if not (GamepadBagBar and GamepadBagBar.GetBagButton) then return list end
    local first = STARTING_BAG_INDEX or 0
    local last = ENDING_BAG_INDEX or NUM_TOTAL_BAG_FRAMES or NUM_BAG_SLOTS or 4
    for bag = first, last do
        local b = GamepadBagBar:GetBagButton(bag)
        if b then list[#list + 1] = b end
    end
    if KEYRING_CONTAINER then
        local b = GamepadBagBar:GetBagButton(KEYRING_CONTAINER)
        if b then list[#list + 1] = b end
    end
    return list
end

local function ShowIcons()
    for b in pairs(hidden) do b:Show() end
    wipe(hidden)
    for _, d in ipairs(dividers) do d:Hide() end
end

-- Same order Blizzard uses: extended slots last, then bag (high to low),
-- then slot (high to low). The grid fills from the bottom right.
local function SortBagID(item)
    local bag = item:GetBagID()
    if KEYRING_CONTAINER and bag == KEYRING_CONTAINER then
        return (NUM_TOTAL_BAG_FRAMES or 5) + 1
    end
    return bag
end

local function SortItems(a, b)
    local ea = a.IsExtended and a:IsExtended() or false
    local eb = b.IsExtended and b:IsExtended() or false
    if ea ~= eb then return eb end
    local ba, bb = SortBagID(a), SortBagID(b)
    if ba ~= bb then return ba > bb end
    return a:GetID() > b:GetID()
end

local function GetDivider(i)
    local d = dividers[i]
    if not d then
        -- Blizzard's own divider look if the template exists, else a plain line.
        local ok, tex = pcall(frame.CreateTexture, frame, nil, "ARTWORK", "BagEndDividerTemplate")
        if ok and tex then
            d = tex
        else
            d = frame:CreateTexture(nil, "ARTWORK")
            d:SetColorTexture(0.6, 0.5, 0.3, 0.6)
            d:SetWidth(2)
        end
        dividers[i] = d
    end
    return d
end

local function Relayout()
    if not frame or not frame:IsShown() then return end
    if not Enabled() or not GamepadUI() then
        ShowIcons()
        return
    end
    if InCombatLockdown() and frame:IsProtected() then
        pending = true
        return
    end

    local icons = BagButtons()
    if #icons == 0 then return end

    -- A collapsed bag needs its icon to be expanded again: leave things be.
    for _, b in ipairs(icons) do
        if b.isCollapsed then
            ShowIcons()
            return
        end
    end

    -- The items Blizzard is showing.
    local items = {}
    for _, item in frame:EnumerateValidItems() do
        if item:IsShown() then items[#items + 1] = item end
    end
    if #items == 0 then return end
    table.sort(items, SortItems)

    for _, b in ipairs(icons) do
        if b:IsShown() then
            hidden[b] = true
            b:Hide()
        end
    end

    -- Lay the items out again without the gaps.
    local cols = frame.GetColumns and frame:GetColumns() or 10
    local w, h = items[1]:GetSize()
    local anchor = frame.GetInitialItemAnchor and frame:GetInitialItemAnchor()
    local x0 = -7
    local y0 = frame.GetFirstButtonOffsetY and frame:GetFirstButtonOffsetY() or 9
    if anchor and anchor.Get then
        local _, _, _, ax, ay = anchor:Get()
        x0, y0 = ax or x0, ay or y0
    end
    for i, item in ipairs(items) do
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        item:ClearAllPoints()
        item:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT",
            x0 - col * (w + SPACING), y0 + row * (h + SPACING))
    end

    -- Blizzard's thin lines between bags were placed for the old grid.
    -- Hide them and draw our own in the right places.
    if frame.bagEndDividerPool and frame.bagEndDividerPool.EnumerateActive then
        for d in frame.bagEndDividerPool:EnumerateActive() do d:Hide() end
    end
    -- Same rule as Blizzard: a line on the right edge of the first slot of
    -- each bag, unless that slot is in the rightmost column.
    local n = 0
    for i = 2, #items do
        local item = items[i]
        if item:GetBagID() ~= items[i - 1]:GetBagID() and (i - 1) % cols ~= 0 then
            n = n + 1
            local d = GetDivider(n)
            d:ClearAllPoints()
            d:SetPoint("TOP", item, "TOPRIGHT", SPACING / 2, 0)
            d:SetPoint("BOTTOM", item, "BOTTOMRIGHT", SPACING / 2, 0)
            d:Show()
        end
    end
    for i = n + 1, #dividers do dividers[i]:Hide() end

    -- Shrink the frame by the rows the icons used to need.
    local oldRows = frame.GetRows and frame:GetRows()
    local newRows = math.ceil(#items / cols)
    if oldRows and oldRows > newRows and frame.CalculateHeight then
        local height = frame:CalculateHeight() - (oldRows - newRows) * (h + SPACING)
        frame:SetHeight(height)
        if NineSliceUtil and NineSliceUtil.UpdateCornerCropping then
            pcall(NineSliceUtil.UpdateCornerCropping, frame, height)
        end
        if UpdateContainerFrameAnchors then UpdateContainerFrameAnchors() end
    end
end

local function Hook()
    if hooked then return end
    frame = ContainerFrameCombinedBags
    if not frame or not frame.UpdateItemLayout or not frame.EnumerateValidItems then return end
    hooked = true
    hooksecurefunc(frame, "UpdateItemLayout", Relayout)
    if frame.UpdateFrameSize then hooksecurefunc(frame, "UpdateFrameSize", Relayout) end
    frame:HookScript("OnHide", ShowIcons)
end

---------------------------------------------------------------------------
-- Public bits used by the slash command in HandheldHelper.lua
---------------------------------------------------------------------------
ns.Bags = {}
function ns.Bags.Toggle()
    HandheldHelperDB.hideBagIcons = not Enabled()
    if Enabled() then
        Relayout()
    else
        ShowIcons()
        -- Blizzard puts its own layout back the next time the bag opens.
        if frame and frame:IsShown() then
            print("|cff33ff99Handheld Helper:|r close and reopen your bags to get the bag icons back.")
        end
    end
    return Enabled()
end

-- Debug helper: /hh bagdebug prints what the combined bag holds.
function ns.Bags.Debug()
    local p = function(m) print("|cff33ff99Handheld Helper:|r " .. m) end
    p(("combined bag frame: %s, gamepad UI: %s, hooked: %s"):format(
        tostring(ContainerFrameCombinedBags ~= nil), tostring(GamepadUI()), tostring(hooked)))
    for _, b in ipairs(BagButtons()) do
        p(("bag icon %s shown=%s collapsed=%s"):format(tostring(b:GetName() or b:GetBagID()),
            tostring(b:IsShown()), tostring(b.isCollapsed)))
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        Hook()
    elseif pending then
        pending = false
        Relayout()
    end
end)
