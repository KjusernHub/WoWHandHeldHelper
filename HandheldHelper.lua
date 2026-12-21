-- Handheld Helper v0.4.6 - Big chat
-- (Radial ring: Ring.lua, touch tooltips: TouchTips.lua, bag tidy: Bags.lua,
-- map zoom: Map.lua, "Add to ring" in the gamepad item menu: ItemMenu.lua,
-- settings page: Settings.lua)
-- Touch button that blows the chat up to a big, centered window with shortcut
-- buttons for chat channels. Shrinks back to your normal layout when the chat
-- closes (Escape, cancel, or send).
--
-- Nothing here touches protected frames or bindings, so it's combat-safe and
-- stays out of the way of Blizzard's built-in gamepad mode.

local ADDON, ns = ...

---------------------------------------------------------------------------
-- Config
---------------------------------------------------------------------------
local CONFIG = {
    widthPct     = 0.55,  -- expanded chat width, fraction of screen
    heightPct    = 0.35,  -- expanded chat height, fraction of screen
    offsetYPct   = 0.18,  -- shift up from center (on-screen keyboard covers the bottom)
    fontSize     = 18,    -- temporary font size while expanded (not saved to your chat settings)
    btnWidth     = 100,
    btnHeight    = 46,
    btnGap       = 6,
    toggleSize   = 56,
    restoreDelay = 0.25,  -- seconds; see the note at the deactivate hook
}

local SHORTCUTS = {
    { label = "Say",     chatType = "SAY" },
    { label = "Party",   chatType = "PARTY" },
    { label = "Raid",    chatType = "RAID" },
    { label = "Guild",   chatType = "GUILD" },
    { label = "Reply",   reply = true },
    { label = "General", chatType = "CHANNEL", channel = 1 },
    { label = "Trade",   chatType = "CHANNEL", channel = 2 },
}

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local chat          -- the chat frame we're resizing (DEFAULT_CHAT_FRAME)
local saved         -- original layout, captured at expand time
local expanded = false
local bar, toggle
local togglePressed = false   -- set while the toggle button is held down

-- WoW Forever runs Blizzard's current chat code, where the old ChatEdit_* /
-- ChatFrame_* globals only exist as deprecated aliases (and may be off).
-- Use ChatFrameUtil when it's there, the old names otherwise.
local CFU = ChatFrameUtil or {}
local Chat = {
    Open      = CFU.OpenChat or ChatFrame_OpenChat,
    ChooseBox = CFU.ChooseBoxForSend or ChatEdit_ChooseBoxForSend,
    ReplyTell = CFU.ReplyTell or ChatFrame_ReplyTell,
}

local function EditBox()
    return chat.editBox or (Chat.ChooseBox and Chat.ChooseBox(chat))
end

local function UpdateHeader(eb)
    if eb.UpdateHeader then eb:UpdateHeader()
    elseif ChatEdit_UpdateHeader then ChatEdit_UpdateHeader(eb) end
end

local function SetChatType(eb, chatType, channel)
    if eb.SetChatType then eb:SetChatType(chatType) else eb:SetAttribute("chatType", chatType) end
    if channel then
        if eb.SetChannelTarget then eb:SetChannelTarget(channel) else eb:SetAttribute("channelTarget", channel) end
    end
end

-- Close the edit box the way Escape would (gamepad mode only drops focus on
-- Escape, so we clear it ourselves).
local function CloseEditBox(eb)
    if not eb then return end
    if eb.ClearChat then
        eb:ClearChat()
    elseif ChatEdit_OnEscape then
        ChatEdit_OnEscape(eb)
    end
    eb:ClearFocus()
end

---------------------------------------------------------------------------
-- Layout save / restore
---------------------------------------------------------------------------
local function CaptureLayout(f)
    local s = { points = {}, w = f:GetWidth(), h = f:GetHeight(), font = { f:GetFont() } }
    for i = 1, f:GetNumPoints() do
        s.points[i] = { f:GetPoint(i) }
    end
    return s
end

local function Expand()
    if expanded then return end
    chat = DEFAULT_CHAT_FRAME or ChatFrame1
    saved = CaptureLayout(chat)
    expanded = true

    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    chat:ClearAllPoints()
    chat:SetSize(sw * CONFIG.widthPct, sh * CONFIG.heightPct)
    chat:SetPoint("CENTER", UIParent, "CENTER", 0, sh * CONFIG.offsetYPct)

    -- SetFont on the frame directly = temporary. FCF_SetChatWindowFontSize would save it.
    if saved.font[1] then
        chat:SetFont(saved.font[1], CONFIG.fontSize, saved.font[3])
    end
    if FCF_FadeInChatFrame then FCF_FadeInChatFrame(chat) end

    local eb = EditBox()
    bar:ClearAllPoints()
    bar:SetPoint("TOP", eb or chat, "BOTTOM", 0, -8)
    bar:Show()
end

local function Collapse()
    if not expanded then return end
    expanded = false
    bar:Hide()

    chat:ClearAllPoints()
    for _, p in ipairs(saved.points) do
        chat:SetPoint(unpack(p))
    end
    chat:SetSize(saved.w, saved.h)
    if saved.font[1] then
        chat:SetFont(saved.font[1], saved.font[2], saved.font[3])
    end
    saved = nil
end

---------------------------------------------------------------------------
-- Chat helpers
---------------------------------------------------------------------------
local function OpenChat()
    Chat.Open("", chat)
end

local function OpenChatAs(sc)
    if sc.reply then
        Chat.ReplyTell(chat)
        return
    end
    local eb = EditBox()
    if not eb then return end
    if not eb:IsShown() then OpenChat() end
    SetChatType(eb, sc.chatType, sc.channel)
    UpdateHeader(eb)
    eb:SetFocus()
end

-- Global so Bindings.xml (and thus a gamepad button) can call it.
function HandheldHelper_ToggleChat()
    if expanded then
        -- Shrink first, so a problem closing the edit box can't leave it big.
        Collapse()
        local eb = EditBox()
        if eb and eb:IsShown() then pcall(CloseEditBox, eb) end
    else
        Expand()
        OpenChat()
    end
end

---------------------------------------------------------------------------
-- UI
---------------------------------------------------------------------------
local function BuildBar()
    bar = CreateFrame("Frame", "HandheldHelperChatBar", UIParent)
    bar:SetFrameStrata("HIGH")
    local n = #SHORTCUTS
    bar:SetSize(n * CONFIG.btnWidth + (n - 1) * CONFIG.btnGap, CONFIG.btnHeight)
    bar:Hide()

    for i, sc in ipairs(SHORTCUTS) do
        local b = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
        b:SetSize(CONFIG.btnWidth, CONFIG.btnHeight)
        b:SetPoint("LEFT", bar, "LEFT", (i - 1) * (CONFIG.btnWidth + CONFIG.btnGap), 0)
        b:SetText(sc.label)
        local fs = b:GetFontString()
        if fs then fs:SetFontObject(GameFontNormalLarge) end
        b:SetScript("OnClick", function() OpenChatAs(sc) end)
    end
end

local function PlaceToggle()
    toggle:ClearAllPoints()
    local p = HandheldHelperDB.toggle
    if p then
        toggle:SetPoint(p[1], UIParent, p[1], p[2], p[3])
    else
        toggle:SetPoint("BOTTOMLEFT", ChatFrame1, "TOPRIGHT", 4, 4)
    end
end

local function BuildToggle()
    toggle = CreateFrame("Button", "HandheldHelperChatToggle", UIParent)
    toggle:SetSize(CONFIG.toggleSize, CONFIG.toggleSize)
    toggle:SetFrameStrata("HIGH")
    local ICON = "Interface\\AddOns\\" .. ADDON .. "\\icon"
    toggle:SetNormalTexture(ICON)
    toggle:SetPushedTexture(ICON)
    toggle:GetPushedTexture():SetVertexColor(0.65, 0.65, 0.65)  -- darker when pressed
    toggle:SetHighlightTexture(ICON, "ADD")
    toggle:GetHighlightTexture():SetAlpha(0.25)
    toggle:SetScript("OnMouseDown", function() togglePressed = true end)
    toggle:SetScript("OnClick", function()
        togglePressed = false
        HandheldHelper_ToggleChat()
    end)
    toggle:HookScript("OnMouseUp", function()
        C_Timer.After(0.05, function() togglePressed = false end)
    end)

    -- Dragging only when unlocked (/hh unlock), so a sloppy thumb doesn't move it.
    toggle:SetMovable(true)
    toggle:SetClampedToScreen(true)
    toggle:RegisterForDrag("LeftButton")
    toggle:SetScript("OnDragStart", function(self)
        if not HandheldHelperDB.locked then self:StartMoving() end
    end)
    toggle:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint(1)
        HandheldHelperDB.toggle = { point, x, y }
    end)
    PlaceToggle()
end

---------------------------------------------------------------------------
-- Hooks & events
---------------------------------------------------------------------------
local function HookChat()
    -- Shrink back when the chat edit box loses focus (sent, Escape, B on the
    -- gamepad, tapped elsewhere). Tapping a shortcut button also steals focus
    -- for a moment before its OnClick gives it back, so wait a beat and only
    -- collapse if the edit box is still unfocused. A tap on the toggle itself
    -- is left to the toggle, otherwise it would shrink and then grow again.
    local eb = EditBox()
    if not eb then return end
    eb:HookScript("OnEditFocusLost", function()
        if not expanded then return end
        C_Timer.After(CONFIG.restoreDelay, function()
            if not expanded or togglePressed then return end
            local box = EditBox()
            if box and box:HasFocus() then return end
            Collapse()
        end)
    end)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LEAVING_WORLD")
ev:RegisterEvent("DISPLAY_SIZE_CHANGED")
ev:RegisterEvent("UI_SCALE_CHANGED")
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        HandheldHelperDB = HandheldHelperDB or {}
        HandheldHelperDB.locked = true   -- always start locked; Settings > Move buttons unlocks
        chat = DEFAULT_CHAT_FRAME or ChatFrame1
        BuildBar()
        BuildToggle()
        HookChat()
    elseif event == "PLAYER_LEAVING_WORLD" then
        -- Never let the big layout get saved into Blizzard's chat layout cache.
        Collapse()
    elseif expanded then
        -- Screen size changed while expanded: re-apply.
        Collapse()
        Expand()
    end
end)

---------------------------------------------------------------------------
-- Globals for the keybinding menu
---------------------------------------------------------------------------
BINDING_HEADER_HANDHELDHELPER = "Handheld Helper"
BINDING_NAME_HANDHELDHELPER_TOGGLECHAT = "Toggle big chat"

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- Move mode: unlock every Handheld Helper button at once, with a Done bar
-- at the top of the screen (Settings > "Move buttons", or /hh unlock).
---------------------------------------------------------------------------
local moveBar

local function BuildMoveBar()
    moveBar = CreateFrame("Frame", "HandheldHelperMoveBar", UIParent, "BasicFrameTemplateWithInset")
    moveBar:SetSize(460, 110)
    moveBar:SetPoint("TOP", 0, -40)
    moveBar:SetFrameStrata("DIALOG")
    moveBar:EnableMouse(true)
    moveBar:Hide()
    if moveBar.CloseButton then moveBar.CloseButton:Hide() end
    local text = moveBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    text:SetPoint("TOP", 0, -34)
    text:SetText("Drag the Handheld Helper buttons where you want them.")
    local done = CreateFrame("Button", nil, moveBar, "UIPanelButtonTemplate")
    done:SetSize(120, 34)
    done:SetPoint("BOTTOMRIGHT", -16, 12)
    done:SetText("Done")
    done:SetScript("OnClick", function() ns.SetButtonsUnlocked(false) end)
    local reset = CreateFrame("Button", nil, moveBar, "UIPanelButtonTemplate")
    reset:SetSize(160, 34)
    reset:SetPoint("BOTTOMLEFT", 16, 12)
    reset:SetText("Reset positions")
    reset:SetScript("OnClick", function() ns.ResetButtons() end)
end

function ns.SetButtonsUnlocked(on)
    if InCombatLockdown() then
        print("|cff33ff99Handheld Helper:|r can't move buttons in combat.")
        return
    end
    HandheldHelperDB.locked = not on
    if ns.Ring then ns.Ring.SetUnlocked(on) end
    if ns.Tips then ns.Tips.SetUnlocked(on) end
    if not moveBar then BuildMoveBar() end
    moveBar:SetShown(on)
end

function ns.ResetButtons()
    HandheldHelperDB.toggle = nil
    PlaceToggle()
    if ns.Ring then ns.Ring.Reset() end
    if ns.Tips then ns.Tips.Reset() end
    print("|cff33ff99Handheld Helper:|r button positions reset.")
end

SLASH_HANDHELDHELPER1 = "/hh"
SlashCmdList.HANDHELDHELPER = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    local arg = tonumber(msg:match("%s(%d+)$"))
    msg = msg:gsub("%s+%d+$", "")
    if msg == "unlock" or msg == "move" then
        ns.SetButtonsUnlocked(true)
    elseif msg == "lock" then
        ns.SetButtonsUnlocked(false)
    elseif msg == "reset" then
        ns.ResetButtons()
    elseif msg == "edit" or msg == "ring" then
        if ns.Ring then ns.Ring.ToggleEdit(arg or 1) end
    elseif msg == "clearring" then
        if ns.Ring then ns.Ring.Clear(arg or 1) end
    elseif msg == "addring" then
        if ns.Ring then ns.Ring.Add() end
    elseif msg == "settings" or msg == "options" or msg == "config" then
        if ns.Settings then ns.Settings.Open() end
    elseif msg == "tips" then
        if ns.Tips then ns.Tips.Toggle() end
    elseif msg == "bagicons" then
        if ns.Bags then
            local on = ns.Bags.Toggle()
            print("|cff33ff99Handheld Helper:|r bag icons in the combined bag are now " .. (on and "hidden." or "shown."))
        end
    elseif msg == "bagdebug" then
        if ns.Bags then ns.Bags.Debug() end
    elseif msg == "help" then
        print("|cff33ff99Handheld Helper:|r /hh - toggle big chat, /hh settings - rings and settings, /hh tips - touch tooltips, "
            .. "/hh edit [n] - edit radial ring n, /hh addring - add a ring, "
            .. "/hh bagicons - show/hide bag icons in the combined bag, "
            .. "/hh move - move the buttons, /hh reset - reset button positions, /hh clearring [n] - empty ring n")
    else
        HandheldHelper_ToggleChat()
    end
end
