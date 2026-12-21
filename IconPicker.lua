-- Handheld Helper v0.4.6 - Icon picker
--
-- A simple page-by-page grid of the same icons you can pick from when you
-- make a macro (GetMacroIcons / GetMacroItemIcons, same calls Blizzard's own
-- icon picker uses). Big buttons so they're easy to hit with a thumb.

local ADDON, ns = ...

local COLS, ROWS = 8, 6
local PER_PAGE = COLS * ROWS
local ICON_SIZE = 48
local GAP = 6
local QUESTION_MARK = 134400

local frame, buttons, pageText, prevBtn, nextBtn
local icons          -- built when the picker opens, dropped when it closes (it's a big list)
local page = 1
local onPick, current

local function NormalizeIcon(tex)
    local id = tonumber(tex)
    if id then return id end
    if type(tex) == "string" and not tex:find("\\") then
        return "Interface\\Icons\\" .. tex
    end
    return tex
end

local function BuildIconList()
    local raw = {}
    if GetLooseMacroIcons then GetLooseMacroIcons(raw) end
    if GetLooseMacroItemIcons then GetLooseMacroItemIcons(raw) end
    if GetMacroIcons then GetMacroIcons(raw) end
    if GetMacroItemIcons then GetMacroItemIcons(raw) end
    local list, seen = {}, {}
    for _, tex in ipairs(raw) do
        local icon = NormalizeIcon(tex)
        if icon and icon ~= QUESTION_MARK and not seen[icon] then
            seen[icon] = true
            list[#list + 1] = icon
        end
    end
    return list
end

local function NumPages()
    return math.max(1, math.ceil(#icons / PER_PAGE))
end

local function ShowPage(p)
    page = math.min(math.max(p, 1), NumPages())
    local first = (page - 1) * PER_PAGE
    for i, b in ipairs(buttons) do
        local icon = icons[first + i]
        b.iconValue = icon
        if icon then
            b.icon:SetTexture(icon)
            b.selected:SetShown(icon == current)
            b:Show()
        else
            b:Hide()
        end
    end
    pageText:SetText(string.format("Page %d / %d", page, NumPages()))
    prevBtn:SetEnabled(page > 1)
    nextBtn:SetEnabled(page < NumPages())
end

local function Pick(icon)
    local cb = onPick
    frame:Hide()
    if cb then cb(icon) end
end

local function Build()
    frame = CreateFrame("Frame", "HandheldHelperIconPicker", UIParent, "BasicFrameTemplateWithInset")
    local w = COLS * (ICON_SIZE + GAP) - GAP + 40
    local h = ROWS * (ICON_SIZE + GAP) - GAP + 130
    frame:SetSize(w, h)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    tinsert(UISpecialFrames, "HandheldHelperIconPicker")   -- Escape closes it

    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.title:SetPoint("TOP", 0, -5)

    buttons = {}
    for i = 1, PER_PAGE do
        local b = CreateFrame("Button", nil, frame)
        b:SetSize(ICON_SIZE, ICON_SIZE)
        local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
        b:SetPoint("TOPLEFT", frame, "TOPLEFT", 20 + col * (ICON_SIZE + GAP), -36 - row * (ICON_SIZE + GAP))
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
        hl:SetBlendMode("ADD")
        hl:SetAllPoints()
        b.selected = b:CreateTexture(nil, "OVERLAY")
        b.selected:SetTexture("Interface\\Buttons\\CheckButtonHilight")
        b.selected:SetBlendMode("ADD")
        b.selected:SetAllPoints()
        b:SetScript("OnClick", function(self) if self.iconValue then Pick(self.iconValue) end end)
        buttons[i] = b
    end

    prevBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    prevBtn:SetSize(90, 32)
    prevBtn:SetPoint("BOTTOMLEFT", 20, 46)
    prevBtn:SetText("< Prev")
    prevBtn:SetScript("OnClick", function() ShowPage(page - 1) end)

    nextBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    nextBtn:SetSize(90, 32)
    nextBtn:SetPoint("BOTTOMRIGHT", -20, 46)
    nextBtn:SetText("Next >")
    nextBtn:SetScript("OnClick", function() ShowPage(page + 1) end)

    pageText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pageText:SetPoint("CENTER", frame, "BOTTOM", 0, 62)

    local default = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    default:SetSize(130, 32)
    default:SetPoint("BOTTOMLEFT", 20, 10)
    default:SetText("Default icon")
    default:SetScript("OnClick", function() Pick(nil) end)

    local cancel = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    cancel:SetSize(100, 32)
    cancel:SetPoint("BOTTOMRIGHT", -20, 10)
    cancel:SetText(CANCEL or "Cancel")
    cancel:SetScript("OnClick", function() onPick = nil; frame:Hide() end)

    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) ShowPage(page - delta) end)
    frame:SetScript("OnHide", function()
        icons = nil
        onPick = nil
        collectgarbage()
    end)
end

ns.IconPicker = {}

-- title: window title; currentIcon: highlighted; callback(icon) gets nil for "Default icon".
function ns.IconPicker.Open(title, currentIcon, callback)
    if not frame then Build() end
    icons = BuildIconList()
    current = currentIcon
    frame.title:SetText(title or "Choose an icon")
    -- Start on the page with the current icon, if it's in the list.
    local start = 1
    if currentIcon then
        for i, icon in ipairs(icons) do
            if icon == currentIcon then
                start = math.ceil(i / PER_PAGE)
                break
            end
        end
    end
    frame:Show()
    onPick = callback
    ShowPage(start)
end
