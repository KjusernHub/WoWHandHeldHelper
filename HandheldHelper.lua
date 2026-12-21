-- Handheld Helper v0.4.5 - Big chat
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

local function EditBox()
    return chat.editBox or (ChatEdit_ChooseBoxForSend and ChatEdit_ChooseBoxForSend(chat))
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
    ChatFrame_OpenChat("", chat)
end

local function OpenChatAs(sc)
    if sc.reply then
        ChatFrame_ReplyTell(chat)
        return
    end
    local eb = EditBox()
    if not eb then return end
    if not eb:IsShown() then OpenChat() end
    eb:SetAttribute("chatType", sc.chatType)
    if sc.channel then
        eb:SetAttribute("channelTarget", sc.channel)
    end
    ChatEdit_UpdateHeader(eb)
    eb:SetFocus()
end

-- Global so Bindings.xml (and thus a gamepad button) can call it.
function HandheldHelper_ToggleChat()
    if expanded then
        local eb = EditBox()
        if eb and eb:IsShown() then
            ChatEdit_OnEscape(eb)
        end
        Collapse()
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
    toggle:SetScript("OnClick", HandheldHelper_ToggleChat)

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
    -- Tapping a shortcut button steals focus from the edit box on mouse-down,
    -- which deactivates the chat BEFORE the button's OnClick fires. So we wait
    -- a beat and only collapse if nothing reopened the chat in the meantime.
    -- Yes, it's a bit shit. It works.
    hooksecurefunc("ChatEdit_DeactivateChat", function()
        if not expanded then return end
        C_Timer.After(CONFIG.restoreDelay, function()
            if not expanded then return end
            local eb = EditBox()
            if eb and eb:IsShown() then return end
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
        if HandheldHelperDB.locked == nil then HandheldHelperDB.locked = true end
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
SLASH_HANDHELDHELPER1 = "/hh"
SlashCmdList.HANDHELDHELPER = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    local arg = tonumber(msg:match("%s(%d+)$"))
    msg = msg:gsub("%s+%d+$", "")
    if msg == "unlock" then
        HandheldHelperDB.locked = false
        if ns.Ring then ns.Ring.SetUnlocked(true) end
        if ns.Tips then ns.Tips.SetUnlocked(true) end
        print("|cff33ff99Handheld Helper:|r buttons unlocked — drag them where you want them. /hh lock when done.")
    elseif msg == "lock" then
        HandheldHelperDB.locked = true
        if ns.Ring then ns.Ring.SetUnlocked(false) end
        if ns.Tips then ns.Tips.SetUnlocked(false) end
        print("|cff33ff99Handheld Helper:|r buttons locked.")
    elseif msg == "reset" then
        HandheldHelperDB.toggle = nil
        PlaceToggle()
        if ns.Ring then ns.Ring.Reset() end
        if ns.Tips then ns.Tips.Reset() end
        print("|cff33ff99Handheld Helper:|r button positions reset.")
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
            .. "/hh unlock | lock - move the buttons, /hh reset - reset button positions, /hh clearring [n] - empty ring n")
    else
        HandheldHelper_ToggleChat()
    end
end
