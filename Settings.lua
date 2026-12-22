-- Handheld Helper v0.5.0 - Settings page
--
-- Esc > Options > AddOns > Handheld Helper (or /hh settings).
-- Add, rename, pick an icon for, resize, edit, clear and remove radial rings.
-- (Button size = the button you hold; ring size = the slots and the circle.) Plain Blizzard widgets
-- so it looks like the rest of the options window.

local ADDON, ns = ...

local PREFIX = "|cff33ff99Handheld Helper:|r "
local ROW_HEIGHT = 84   -- two lines per ring

local panel, category
local rows = {}
local addBtn

local function CloseOptions()
    if InCombatLockdown() then return end
    if SettingsPanel and SettingsPanel:IsShown() then
        HideUIPanel(SettingsPanel)
    elseif InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then
        HideUIPanel(InterfaceOptionsFrame)
    end
    if GameMenuFrame and GameMenuFrame:IsShown() then
        HideUIPanel(GameMenuFrame)
    end
end

StaticPopupDialogs["HANDHELDHELPER_REMOVE_RING"] = {
    text = "Remove %s and everything in it?",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, data) ns.Ring.Remove(data) end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
}

local function Refresh()
    if not panel or not ns.Ring then return end
    local count = ns.Ring.Count()
    for i, row in ipairs(rows) do
        if i <= count then
            if not row.name:HasFocus() then row.name:SetText(ns.Ring.Name(i)) end
            row.icon.tex:SetTexture(ns.Ring.Icon(i))
            row.sizeText:SetText(ns.Ring.ButtonSize(i))
            row.scaleText:SetText(string.format("%d%%", math.floor(ns.Ring.RingScale(i) * 100 + 0.5)))
            row.remove:SetEnabled(count > 1)
            row:Show()
        else
            row:Hide()
        end
    end
    addBtn:ClearAllPoints()
    addBtn:SetPoint("TOPLEFT", rows[1], "TOPLEFT", 0, -(count * ROW_HEIGHT) - 8)
    addBtn:SetEnabled(count < ns.Ring.MAX_RINGS)
end

local function MakeButton(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 32)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function BuildRow(i)
    local row = CreateFrame("Frame", nil, panel)
    row:SetSize(610, ROW_HEIGHT)
    if i == 1 then
        row:SetPoint("TOPLEFT", panel.ringsHeader, "BOTTOMLEFT", 0, -10)
    else
        row:SetPoint("TOPLEFT", rows[i - 1], "BOTTOMLEFT", 0, 0)
    end

    local num = row:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    num:SetPoint("TOPLEFT", 0, -8)
    num:SetWidth(24)
    num:SetText(i .. ".")

    local name = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
    name:SetSize(180, 30)
    name:SetPoint("LEFT", num, "RIGHT", 10, 0)
    name:SetAutoFocus(false)
    name:SetMaxLetters(24)
    name:SetFontObject(GameFontHighlightLarge)
    local function Save(self)
        ns.Ring.Rename(i, self:GetText())
        self:SetText(ns.Ring.Name(i))
    end
    name:SetScript("OnEnterPressed", function(self) Save(self); self:ClearFocus() end)
    name:SetScript("OnEditFocusLost", Save)
    name:SetScript("OnEscapePressed", function(self) self:SetText(ns.Ring.Name(i)); self:ClearFocus() end)
    row.name = name

    -- Icon button: shows the ring's icon, click to pick another from the macro icons.
    local icon = CreateFrame("Button", nil, row)
    icon:SetSize(36, 36)
    icon:SetPoint("LEFT", name, "RIGHT", 12, 0)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    icon.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local hl = icon:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    hl:SetBlendMode("ADD")
    hl:SetAllPoints()
    icon:SetScript("OnClick", function() ns.Ring.ChooseIcon(i) end)
    icon:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Change icon")
        GameTooltip:Show()
    end)
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.icon = icon

    row.edit = MakeButton(row, "Edit slots", 110, function()
        if InCombatLockdown() then
            print(PREFIX .. "can't edit a ring in combat.")
            return
        end
        CloseOptions()
        ns.Ring.ToggleEdit(i)
    end)
    row.edit:SetPoint("LEFT", icon, "RIGHT", 12, 0)

    row.clear = MakeButton(row, "Clear", 90, function() ns.Ring.Clear(i) end)
    row.clear:SetPoint("LEFT", row.edit, "RIGHT", 8, 0)

    row.remove = MakeButton(row, "Remove", 90, function()
        StaticPopup_Show("HANDHELDHELPER_REMOVE_RING", ns.Ring.Name(i), nil, i)
    end)
    row.remove:SetPoint("LEFT", row.clear, "RIGHT", 8, 0)

    -- Second line: button size.
    local sizeLabel = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    sizeLabel:SetPoint("TOPLEFT", name, "BOTTOMLEFT", -4, -14)
    sizeLabel:SetText("Button size")
    local smaller = MakeButton(row, "-", 40, function() ns.Ring.ChangeButtonSize(i, -8) end)
    smaller:SetPoint("LEFT", sizeLabel, "RIGHT", 12, 0)
    row.sizeText = row:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    row.sizeText:SetPoint("LEFT", smaller, "RIGHT", 6, 0)
    row.sizeText:SetWidth(44)
    local bigger = MakeButton(row, "+", 40, function() ns.Ring.ChangeButtonSize(i, 8) end)
    bigger:SetPoint("LEFT", row.sizeText, "RIGHT", 6, 0)

    local scaleLabel = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    scaleLabel:SetPoint("LEFT", bigger, "RIGHT", 28, 0)
    scaleLabel:SetText("Ring size")
    local scaleDown = MakeButton(row, "-", 40, function() ns.Ring.ChangeRingScale(i, -0.1) end)
    scaleDown:SetPoint("LEFT", scaleLabel, "RIGHT", 12, 0)
    row.scaleText = row:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    row.scaleText:SetPoint("LEFT", scaleDown, "RIGHT", 6, 0)
    row.scaleText:SetWidth(56)
    local scaleUp = MakeButton(row, "+", 40, function() ns.Ring.ChangeRingScale(i, 0.1) end)
    scaleUp:SetPoint("LEFT", row.scaleText, "RIGHT", 6, 0)

    rows[i] = row
end

local function Build()
    panel = CreateFrame("Frame")
    panel.name = "Handheld Helper"
    panel:Hide()

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Handheld Helper")

    local version = (C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)(ADDON, "Version")
    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("Version " .. (version or "?"))

    -- General: move all buttons, and the experimental gamepad bits.
    local move = MakeButton(panel, "Move buttons", 160, function()
        if InCombatLockdown() then
            print(PREFIX .. "can't move buttons in combat.")
            return
        end
        CloseOptions()
        if ns.SetButtonsUnlocked then ns.SetButtonsUnlocked(true) end
    end)
    move:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -16)
    local reset = MakeButton(panel, "Reset positions", 160, function()
        if ns.ResetButtons then ns.ResetButtons() end
    end)
    reset:SetPoint("LEFT", move, "RIGHT", 10, 0)

    local function Check(anchor, label, get, set)
        local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        cb:SetSize(32, 32)
        cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -8)
        local text = rawget(cb, "Text") or rawget(cb, "text")
        if type(text) ~= "table" then
            text = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
        end
        text:SetFontObject(GameFontHighlight)
        text:SetText(label)
        cb:SetScript("OnShow", function(self) self:SetChecked(get() and true or false) end)
        cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
        return cb
    end
    local c1 = Check(move, "Add to ring in the gamepad item menu (Y on a bag item). Experimental, needs /reload.",
        function() return HandheldHelperDB.itemMenu end,
        function(on)
            HandheldHelperDB.itemMenu = on or nil
            print(PREFIX .. "type /reload (or log out and in) for this to take effect.")
        end)
    local c2 = Check(c1, "Use Blizzard's gamepad wheel look for the rings (when the game has it).",
        function() return HandheldHelperDB.blizzardWheel ~= false end,
        function(on)
            HandheldHelperDB.blizzardWheel = on
            if ns.Ring and ns.Ring.Refresh then ns.Ring.Refresh() end
        end)
    local c3 = Check(c2, "Show Lua errors on screen (handy for testing; screenshot them for me).",
        function() return GetCVar and GetCVar("scriptErrors") == "1" end,
        function(on) if SetCVar then SetCVar("scriptErrors", on and "1" or "0") end end)

    panel.ringsHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    panel.ringsHeader:SetPoint("TOPLEFT", c3, "BOTTOMLEFT", 0, -20)
    panel.ringsHeader:SetText("Radial rings")

    for i = 1, ns.Ring.MAX_RINGS do BuildRow(i) end

    addBtn = MakeButton(panel, "Add ring", 140, function() ns.Ring.Add() end)

    local help = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    help:SetPoint("TOPLEFT", addBtn, "BOTTOMLEFT", 0, -20)
    help:SetWidth(560)
    help:SetJustifyH("LEFT")
    help:SetText(
        "Tap a ring button to open it, then tap a slot. With a mouse you can also hold, slide "
        .. "to a slot and let go. Hold the button for a second without moving to edit the ring "
        .. "(or press Edit slots). Click the icon to change it. "
        .. "Button size: the button you hold. Ring size: the slots and the circle. "
        .. "Rings are saved per character.")

    panel:SetScript("OnShow", Refresh)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, "Handheld Helper")
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

ns.Settings = {}
ns.Settings.Refresh = Refresh

function ns.Settings.Open()
    if InCombatLockdown() then
        print(PREFIX .. "open settings after combat.")
        return
    end
    if category and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(category:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)   -- first call sometimes only opens the window
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
    if ns.Ring then
        Build()
        Refresh()
    end
end)
