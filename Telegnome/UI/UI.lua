-- Telegnome: messenger window (conversation list + conversation + message box).

local _, ns = ...
local TG = ns.TG
local S = TG.Style
local num = S.Num
local UI = { rows = {}, offset = 0, tab = "all", selectedByTab = {}, drafts = {} }
TG.UI = UI

local LIST_W = 216
local ROW_H = 36      -- a conversation in the list: name and time, preview and unread badge
local SHORT_H = 22    -- an older conversation: one line, name and when
local HEAD_H = 22     -- Pinned / Friends / Others
local HINT_H = 20     -- the grey line under an empty Pinned section, and Show N earlier
local SUB_H = 22      -- Friends / Others inside Direct messages on the All tab
local NAME_X = 22     -- every name starts here, with or without an online dot
local TOP = 74        -- where the list and the conversation start, below the header and the tabs
                      -- (set in UI:Create: the game's own frame has a lower title bar than the plain one)
UI.ROW_H = 26         -- the one-line rows of the New message picker
UI.MIN_W, UI.MIN_H = 700, 490

local function hex(c)
    return ("%02x%02x%02x"):format(math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
end
UI.hex = hex

-- Shared row look for the New message picker.
function UI:MakeRow(parent, top, i)
    local h = UI.ROW_H
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(h)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, top - (i - 1) * h)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, top - (i - 1) * h)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local sel = row:CreateTexture(nil, "BACKGROUND")
    sel:SetAllPoints()
    S.Paint(sel, "hi", 0.12)
    local bar = row:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("BOTTOMLEFT")
    bar:SetWidth(3)
    S.Paint(bar, "hi", 0.9)
    function row:SetSelected(v)
        sel:SetShown(v)
        bar:SetShown(v)
    end
    row:SetSelected(false)

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.06)

    row.dot = S.Dot(row, 8)
    row.dot:SetPoint("LEFT", 8, 0)

    row.right = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.right:SetPoint("RIGHT", -22, 0)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("LEFT", NAME_X, 0)
    row.name:SetPoint("RIGHT", row.right, "LEFT", -4, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    return row
end

-- online: true / false, or nil when the game doesn't say (then there is no dot, and the name stays in line).
function UI.SetRowContact(row, name, color, online)
    row.name:SetText(name)
    row.name:SetTextColor(color[1], color[2], color[3])
    if online == nil then
        row.dot:Hide()
    else
        local c = online and S.ONLINE or S.OFFLINE
        row.dot:Show()
        row.dot:SetVertexColor(c[1], c[2], c[3])
    end
end

---------------------------------------------------------------------------
-- Frame construction
---------------------------------------------------------------------------

-- 1.0: two tabs. Chats ("all") holds every conversation in sections; Lobby ("queue") collects strangers.
local TABS = { { "all", "Chats" }, { "queue", "Lobby" } }

-- The Queue tab (LFM and Business): while it's turned on in Settings, collecting, or has requests on it.
function UI.QueueVisible()
    return TG.Requests:TabVisible() or TG.Business:TabVisible() or TG.Requests.handOpen or false
end

local function makeTab(parent, id, label)
    -- a boxed tab like the game's own: lit in the theme colour when it's the one you're on
    local tab = CreateFrame("Button", nil, parent, "BackdropTemplate")
    tab:SetHeight(26)
    tab:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    tab.id, tab.baseText = id, label
    S.Flat(tab)
    local gloss = tab:CreateTexture(nil, "ARTWORK")
    gloss:SetPoint("TOPLEFT", 1, -1)
    gloss:SetPoint("RIGHT", -1, 0)
    gloss:SetHeight(11)
    gloss:SetColorTexture(1, 1, 1, 0.07)
    tab.gloss = gloss
    local fs = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("LEFT", 12, 0)
    fs:SetText(label)
    tab.fs = fs
    tab.pill = S.Pill(tab, 16)
    tab.pill:SetPoint("LEFT", fs, "RIGHT", 6, 0)
    local hl = tab:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 1)
    hl:SetColorTexture(1, 1, 1, 0.05)
    -- Clicking a tab always leaves Settings and the other panels, also when it's the tab you're on.
    tab:SetScript("OnClick", function(s, button)
        if button == "RightButton" then
            UI:OpenTabMenu(s)
            return
        end
        UI:CloseOverlays()
        UI:SetTab(id)
    end)
    return tab
end

-- The game's own window frame: metal border, title bar, round medallion and the red close button.
-- Returns nil when this client doesn't have it (then the plain frame is used).
local function nativeFrame()
    local ok, f = pcall(CreateFrame, "Frame", nil, UIParent, "PortraitFrameTemplate")
    if ok and type(f) == "table" and f.SetPoint then return f end
    return nil
end

-- Telegnome's cog in the round medallion of the game's frame, on a dark disc. Returns the cog, or nil.
local function medallionCog(f)
    local holder = type(f.PortraitContainer) == "table" and f.PortraitContainer or nil
    local portrait = (holder and holder.portrait) or f.portrait or f.Portrait
    if type(portrait) ~= "table" or not portrait.SetTexture then return nil end
    portrait:SetTexture(S.ROUND)
    portrait:SetVertexColor(0.07, 0.05, 0.03, 1)
    local parent = (holder and holder.CreateTexture) and holder or f
    local layer, sub = "ARTWORK", 0
    if portrait.GetDrawLayer then
        local l, sl = portrait:GetDrawLayer()
        if type(l) == "string" then layer = l end
        if type(sl) == "number" then sub = sl end
    end
    local cog = parent:CreateTexture(nil, layer, nil, math.min(7, sub + 1))
    cog:SetTexture(S.COG)
    cog:SetPoint("TOPLEFT", portrait, "TOPLEFT", 7, -5)     -- 2 up: the ring's hole isn't centred on the portrait
    cog:SetPoint("BOTTOMRIGHT", portrait, "BOTTOMRIGHT", -7, 9)
    S.Paint(cog, "cog")
    return cog
end

function UI:Create()
    if self.frame then return end

    local f = nativeFrame()
    local native = f ~= nil
    if not f then f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate") end
    _G.TelegnomeFrame = f
    self.native = native
    TOP = native and 62 or 74
    f:SetSize(760, 520)
    f:SetPoint("CENTER")
    f:SetFrameStrata("MEDIUM")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    if f.SetResizeBounds then f:SetResizeBounds(UI.MIN_W, UI.MIN_H, 1400, 1000) end
    f:EnableMouse(true)
    if not native then S.Outer(f) end
    f:Hide()
    tinsert(UISpecialFrames, "TelegnomeFrame") -- Escape closes it
    self.frame = f
    self:ApplyOpacity()
    self:ApplyScale(true)

    -- Drag handle over the title bar. It sits above the frame's own art, and the title and its cogs are on it.
    local bar = CreateFrame("Frame", nil, f)
    if native then
        bar:SetPoint("TOPLEFT", 60, -1)
        bar:SetPoint("TOPRIGHT", -54, -1)
        bar:SetHeight(20)
    else
        bar:SetPoint("TOPLEFT", 10, -8)
        bar:SetPoint("TOPRIGHT", -10, -8)
        bar:SetHeight(32)
    end
    -- above the frame's own pieces (border, title bar, close button), or its art covers what is on the bar
    local topLevel = f:GetFrameLevel() + 20
    if native then
        for _, key in ipairs({ "NineSlice", "TitleContainer", "CloseButton", "PortraitContainer" }) do
            local piece = f[key]
            local level = type(piece) == "table" and piece.GetFrameLevel and piece:GetFrameLevel()
            if type(level) == "number" and level + 2 > topLevel then topLevel = level + 2 end
        end
    end
    bar:SetFrameLevel(topLevel)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() f:StartMoving() end)
    bar:SetScript("OnDragStop", function() f:StopMovingOrSizing(); UI:SavePos() end)
    self.bar = bar

    local title, logoOver
    self.cogs, self.cogSpins = {}, {}
    local function addCog(cog, duration, degrees)
        self.cogs[#self.cogs + 1] = cog
        self.cogSpins[#self.cogSpins + 1] = S.Spin(cog, duration, degrees)
    end
    if native then
        -- the name, large, centred in the title bar
        title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("CENTER", f, "TOP", 0, -11)
        -- the cog in the medallion turns when a message arrives
        local ok, big = pcall(medallionCog, f)
        if ok and big then
            addCog(big, 1.6, 72)
            logoOver = big
        end
        local tc = f.TitleContainer
        if type(tc) == "table" and type(tc.TitleText) == "table" and tc.TitleText.SetText then tc.TitleText:SetText("") end
    else
        local cog = S.Cog(bar, 24)
        cog:SetPoint("LEFT", 6, 0)
        addCog(cog, 1.2, 144)
        title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("LEFT", cog, "RIGHT", 8, 0)
        logoOver = cog
    end
    self.title = title

    -- the tagline lives in a tooltip on the logo
    if logoOver then
        local logo = CreateFrame("Frame", nil, bar)
        logo:SetPoint("TOPLEFT", logoOver, "TOPLEFT", -2, 2)
        logo:SetPoint("BOTTOMRIGHT", logoOver, "BOTTOMRIGHT", 2, -2)
        logo:SetScript("OnEnter", function(s)
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOMRIGHT")
            GameTooltip:SetText("Telegnome")
            GameTooltip:AddLine("Gnomish Universal Messenger", 1, 1, 1)
            GameTooltip:Show()
        end)
        logo:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    -- Close: the game's red X when the frame has one, otherwise a plain icon button.
    local close = native and type(f.CloseButton) == "table" and f.CloseButton.SetScript and f.CloseButton or nil
    local settingsBtn
    if close then
        close:SetScript("OnClick", function() f:Hide() end)
        -- Settings: a cog at the right end of the tab row, where there is room for a proper size
        settingsBtn = S.CogButton(f, 24)
        settingsBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -(TOP - 27))
        settingsBtn:SetFrameLevel(f:GetFrameLevel() + 3)
        function settingsBtn:SetLit(lit)
            self.lit = lit
            if lit then
                self.tex:SetVertexColor(1, 0.9, 0.55)
            else
                self.tex:SetVertexColor(S.BRASS[1], S.BRASS[2], S.BRASS[3])
            end
        end
        settingsBtn:HookScript("OnLeave", function(s) if s.lit then s:SetLit(true) end end)
    else
        close = S.IconButton(bar, S.CLOSE, 26, 12)
        close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, native and -30 or -11)
        close:SetScript("OnClick", function() f:Hide() end)
        S.Tooltip(close, "Close", "Escape closes the window too.")
        settingsBtn = S.IconButton(bar, S.WRENCH, 26, 15)
        settingsBtn:SetPoint("RIGHT", close, "LEFT", -6, 0)
    end
    settingsBtn:HookScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Settings")
        GameTooltip:AddLine("Notifications, Do not disturb, window, chat options.", 1, 1, 1, true)
        GameTooltip:AddLine("Shift-click the minimap button also opens this.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    settingsBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
    settingsBtn:SetScript("OnClick", function() TG.Settings:Toggle() end)
    self.settingsBtn = settingsBtn

    -- ? next to Settings: what the tab you're on is for
    -- the game's yellow question mark (as on quest givers)
    local helpBtn = CreateFrame("Button", nil, settingsBtn:GetParent())
    helpBtn:SetSize(24, 24)
    helpBtn:SetPoint("RIGHT", settingsBtn, "LEFT", -4, 0)
    helpBtn:SetFrameLevel(settingsBtn:GetFrameLevel())
    local qmark = helpBtn:CreateTexture(nil, "ARTWORK")
    qmark:SetAllPoints()
    qmark:SetTexture("Interface\\GossipFrame\\ActiveQuestIcon")
    helpBtn.icon = qmark
    local qhl = helpBtn:CreateTexture(nil, "HIGHLIGHT")
    qhl:SetAllPoints()
    qhl:SetTexture("Interface\\GossipFrame\\ActiveQuestIcon")
    qhl:SetBlendMode("ADD")
    qhl:SetAlpha(0.4)
    function helpBtn:SetLit(lit)
        if lit then self.icon:SetVertexColor(1, 1, 0.75) else self.icon:SetVertexColor(1, 1, 1) end
    end
    helpBtn:SetLit(false)
    helpBtn:SetScript("OnClick", function() TG.Help:Toggle() end)
    S.Tooltip(helpBtn, "Help", "What this tab is for and how to use it.")
    self.helpBtn = helpBtn

    -- Tabs: plain labels, an unread badge, and a line under the one you're on.
    self.tabs = {}
    self.tabOrder = {}
    for i, def in ipairs(TABS) do
        local tab = makeTab(f, def[1], def[2])
        self.tabs[def[1]] = tab
        self.tabOrder[i] = tab
    end
    -- A very short line on what the Chats tab is for (Lobby has its own, below)
    self.tabs.all:HookScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Chats")
        GameTooltip:AddLine("Every conversation in one list: pinned, friends, group chats, channels and others.",
            1, 1, 1, true)
        GameTooltip:AddLine("Right-click: Mark all as read.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    self.tabs.all:HookScript("OnLeave", function() GameTooltip:Hide() end)
    -- Lobby: a dot before the name, green while LFM or Business collects, grey otherwise
    do
        local q = self.tabs.queue
        local dot = q:CreateTexture(nil, "OVERLAY")
        dot:SetSize(14, 14)
        dot:SetPoint("LEFT", 8, 0)
        self.lobbyDot = dot
        q.fs:ClearAllPoints()
        q.fs:SetPoint("LEFT", dot, "RIGHT", 3, 0)
    end
    -- Lobby: what it's for, and what is collecting right now
    self.tabs.queue:HookScript("OnEnter", function(t)
        GameTooltip:SetOwner(t, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Lobby")
        GameTooltip:AddLine("Whispers from people you don't know, as cards: answers to your group finder "
            .. "listing (LFM) or to your ad (Business).", 1, 1, 1, true)
        local st = TG.db.settings
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(TG.Requests:AutoOn() and "LFM: auto-inviting"
            or TG.Requests:Collecting() and "LFM: collecting" or "LFM: not collecting",
            (TG.Requests:Collecting() or TG.Requests:AutoOn()) and 0.4 or 0.6,
            (TG.Requests:Collecting() or TG.Requests:AutoOn()) and 0.9 or 0.6, 0.4)
        local biz = not st.business and "Business: closed" or st.businessPaused and "Business: paused" or "Business: open"
        GameTooltip:AddLine(biz, TG.Business:IsOn() and 0.4 or 0.6, TG.Business:IsOn() and 0.9 or 0.6, 0.4)
        GameTooltip:Show()
    end)
    self.tabs.queue:HookScript("OnLeave", function() GameTooltip:Hide() end)
    -- How far the content keeps from the window's edge: the game's frame has a thicker border.
    local mx = native and 8 or 2
    local baseLevel = f:GetFrameLevel() + 3
    if native then
        -- the game's dark inset with its thin inner border, behind the list and the conversation
        local ok, inset = pcall(CreateFrame, "Frame", nil, f, "InsetFrameTemplate")
        if ok and type(inset) == "table" and inset.SetPoint then
            inset:SetPoint("TOPLEFT", mx - 3, -(TOP - 3))
            inset:SetPoint("BOTTOMRIGHT", -(mx - 3), mx - 3)
            inset:SetFrameLevel(f:GetFrameLevel() + 1)
        end
    else
        local sep = S.Line(f)
        sep:SetPoint("TOPLEFT", 2, -(TOP - 1))
        sep:SetPoint("TOPRIGHT", -2, -(TOP - 1))
    end

    -- Everything below the tabs. Requests and Settings cover all of it.
    local body = CreateFrame("Frame", nil, f)
    body:SetPoint("TOPLEFT", mx, -TOP)
    body:SetPoint("BOTTOMRIGHT", -mx, mx)
    body:SetFrameLevel(baseLevel)
    self.body = body

    -- Left: New message + the list
    local left = S.Strip(f)
    left:SetPoint("TOPLEFT", mx, -TOP)
    left:SetPoint("BOTTOMLEFT", mx, mx)
    left:SetFrameLevel(baseLevel)
    left:SetWidth(LIST_W)
    if left.SetClipsChildren then left:SetClipsChildren(true) end
    self.left = left

    local vline = f:CreateTexture(nil, "ARTWORK")
    S.Paint(vline, "line")
    vline:SetWidth(1)
    vline:SetPoint("TOPLEFT", left, "TOPRIGHT", 0, 0)
    vline:SetPoint("BOTTOMLEFT", left, "BOTTOMRIGHT", 0, 0)
    self.vline = vline

    local watermark = S.Cog(left, 160, "BACKGROUND")
    watermark:SetPoint("BOTTOMRIGHT", 50, -50)
    watermark:SetAlpha(0.05)

    local newBtn = S.Button(left, "+ New message", LIST_W - 52, 26)
    newBtn:SetPoint("TOPLEFT", 10, -10)
    local searchBtn = S.IconButton(left, S.SEARCH, 26, 15)
    searchBtn:SetPoint("LEFT", newBtn, "RIGHT", 6, 0)
    searchBtn:SetScript("OnClick", function() TG.Search:Toggle() end)
    S.Tooltip(searchBtn, "Search", "Find a message in any conversation. Also: /tg search <text>")
    self.searchBtn = searchBtn
    newBtn:SetScript("OnClick", function()
        if UI.tab == "queue" then
            TG.Requests:OpenPanel()
        elseif TG.NewChat:IsShown() then
            TG.NewChat:Close()
        elseif TG.Groups:IsPanelShown() then
            TG.Groups:ClosePanel()
        elseif TG.Channels:IsPanelShown() then
            TG.Channels:ClosePanel()
        elseif TG.ChannelList:IsShown() then
            TG.ChannelList:Close()
        else
            TG.NewChat:Toggle() -- the New chat page: Direct message, Group chat or Channel
        end
    end)
    self.newBtn = newBtn

    local list = CreateFrame("Frame", nil, left)
    list:SetPoint("TOPLEFT", 6, -44)
    list:SetPoint("BOTTOMRIGHT", -6, 6)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        UI.offset = math.max(0, (UI.offset or 0) - delta)
        UI:RefreshList()
    end)
    self.list = list

    -- a thin scroll indicator at the list's right edge, shown when not everything fits
    local track = CreateFrame("Frame", nil, left)
    track:SetPoint("TOPRIGHT", left, "TOPRIGHT", -1, -44)
    track:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -1, 6)
    track:SetWidth(3)
    local trackBg = track:CreateTexture(nil, "BACKGROUND")
    trackBg:SetAllPoints()
    trackBg:SetColorTexture(0, 0, 0, 0.35)
    local thumb = track:CreateTexture(nil, "ARTWORK")
    thumb:SetWidth(3)
    S.Paint(thumb, "edgetex", 0.9)
    track:Hide()
    self.track, self.thumb = track, thumb

    local empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    empty:SetPoint("TOPLEFT", 8, -8)
    empty:SetPoint("RIGHT", -8, 0)
    empty:SetJustifyH("LEFT")
    empty:SetText("No conversations yet.\nWhispers will show up here.")
    self.emptyText = empty

    -- Right: the conversation
    local right = CreateFrame("Frame", nil, f)
    right:SetPoint("TOPLEFT", mx + LIST_W + 1, -TOP)
    right:SetPoint("BOTTOMRIGHT", -mx, mx)
    right:SetFrameLevel(baseLevel)
    self.right = right

    -- The conversation itself sits in its own frame, so it can be hidden while a panel covers it:
    -- with a see-through window it would otherwise show through the panel.
    local conv = CreateFrame("Frame", nil, right)
    conv:SetAllPoints(right)
    self.conv = conv

    -- More: the conversation's menu (mute, clear history, close...)
    local moreBtn = S.IconButton(conv, S.DOTS, 24, 16)
    moreBtn:SetPoint("TOPRIGHT", -12, -11)
    moreBtn:SetScript("OnClick", function(s)
        if UI.selected then UI:OpenContactMenu(UI.selected, s) end
    end)
    S.Tooltip(moreBtn, "More", "Mute, clear history, close the conversation and more.")
    moreBtn:Hide()
    self.moreBtn = moreBtn

    -- Direct messages: favorite star (favorites stay in their own section at the top)
    local favBtn = S.IconButton(conv, S.STAR, 24, 15)
    favBtn:SetPoint("RIGHT", moreBtn, "LEFT", -6, 0)
    favBtn.star = favBtn.icon
    favBtn:SetScript("OnClick", function()
        local th = UI.selected and TG.db.threads[UI.selected]
        if th then TG:SetFavorite(UI.selected, not th.fav) end
    end)
    favBtn:SetScript("OnEnter", function(s)
        local th = UI.selected and TG.db.threads[UI.selected]
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:SetText(th and th.fav and "Unpin" or "Pin to the top")
        GameTooltip:AddLine(th and th.req and "Keeps this person: they move from the Lobby to Pinned in Chats."
            or "Pinned conversations stay at the top of Chats.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    favBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    favBtn:Hide()
    self.favBtn = favBtn

    -- Requests: invite to your group
    local inviteBtn = S.Button(conv, "Invite", 64, 24, true)
    inviteBtn:SetPoint("RIGHT", favBtn, "LEFT", -6, 0)
    inviteBtn:SetScript("OnClick", function()
        if UI.selected then TG.Requests:Invite(UI.selected) end
    end)
    S.Tooltip(inviteBtn, "Invite", "Invites this player to your group.")
    inviteBtn:Hide()
    self.inviteBtn = inviteBtn

    local renameBtn = S.Button(conv, "Rename", 70, 24)
    renameBtn:SetPoint("RIGHT", favBtn, "LEFT", -6, 0)
    renameBtn:SetScript("OnClick", function()
        if UI.selected then TG.Groups:AskRename(UI.selected) end
    end)
    S.Tooltip(renameBtn, "Rename group", "Changes the name on your side only.")
    renameBtn:Hide()
    self.renameBtn = renameBtn

    -- Groups: who's in the channel right now
    local whoBtn = S.Button(conv, "Online", 104, 24)
    whoBtn:SetPoint("RIGHT", renameBtn, "LEFT", -6, 0)
    whoBtn.fs:ClearAllPoints()
    whoBtn.fs:SetPoint("LEFT", 24, 0)
    whoBtn.fs:SetPoint("RIGHT", -20, 0)
    whoBtn.fs:SetJustifyH("LEFT")
    local whoDot = whoBtn:CreateTexture(nil, "OVERLAY")
    whoDot:SetSize(14, 14)
    whoDot:SetPoint("LEFT", 7, 0)
    whoDot:SetTexture("Interface\\COMMON\\Indicator-Green")
    whoBtn.dot = whoDot
    local whoArrow = whoBtn:CreateTexture(nil, "OVERLAY")
    whoArrow:SetSize(12, 12)
    whoArrow:SetPoint("RIGHT", -6, 0)
    whoArrow:SetTexture(S.CHEV_DOWN)
    whoBtn:SetScript("OnClick", function(s)
        if UI.selected then TG.Groups:OpenMembersMenu(UI.selected, s) end
    end)
    S.Tooltip(whoBtn, "Who's online", "Members online now have a green dot, members seen before who aren't online a "
        .. "grey one. Click a name to whisper them.")
    whoBtn:Hide()
    self.whoBtn = whoBtn

    -- Name on top, the details (realm, level, class, invite code) small underneath. Click for the menu.
    local headerBtn = CreateFrame("Button", nil, conv)
    headerBtn:SetPoint("TOPLEFT", 14, -6)
    headerBtn:SetPoint("TOPRIGHT", -120, -6)
    headerBtn:SetHeight(38)
    headerBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    headerBtn:SetScript("OnClick", function(s)
        if UI.selected then UI:OpenContactMenu(UI.selected, s) end
    end)
    self.headerBtn = headerBtn
    local header = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    header:SetPoint("TOPLEFT", 0, -2)
    header:SetPoint("RIGHT")
    header:SetJustifyH("LEFT")
    header:SetWordWrap(false)
    self.header = header
    local sub = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -3)
    sub:SetPoint("RIGHT")
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(false)
    sub:SetTextColor(S.DIM[1], S.DIM[2], S.DIM[3])
    self.subHeader = sub

    local hsep = S.Line(conv)
    hsep:SetPoint("TOPLEFT", 12, -48)
    hsep:SetPoint("TOPRIGHT", -12, -48)

    local msgs = TG.MessageView.New(conv)
    msgs.frame:SetPoint("TOPLEFT", 12, -56)
    msgs.frame:SetPoint("BOTTOMRIGHT", -12, 52)
    msgs.compact = TG.db.settings.compactChat and true or false
    msgs.onLink = function(link, text, button)
        local code, name = link:match("^telegnome:join:([^:]+):(.*)$")
        if code then
            TG.Groups:Join(code, name)
        elseif SetItemRef then
            SetItemRef(link, text, button)
        end
    end
    self.msgs = msgs
    self:ApplyTextSize()

    local input = S.EditBox(conv)
    input:SetPoint("BOTTOMLEFT", 12, 12)
    input:SetPoint("BOTTOMRIGHT", -12, 12)
    input:SetHeight(30)
    input:SetMaxLetters(255)
    if input.SetMaxBytes then input:SetMaxBytes(255) end -- the game's limit is in bytes; a, o with dots take two
    input:SetScript("OnEnterPressed", function(s)
        local text = s:GetText()
        if UI.selected and text and text:match("%S") then
            if TG:Send(UI.selected, text) then
                UI.drafts[UI.selected] = nil
                s:SetText("")
                -- like the game's chat: the box lets go after sending, unless you'd rather keep typing
                if TG.db.settings.keepTyping == false then s:ClearFocus() end
            end
        else
            -- Enter on an empty box hands the keyboard to the game's own chat.
            s:ClearFocus()
            if TG.db.settings.enterToTelegnome then
                UI.skipCapture = GetTime()
                local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
                if open then pcall(open, "") end
            end
        end
    end)
    self.input = input
    self:ApplyTextSize() -- the box you type in uses the message text size too

    -- Grey hint in the empty message box: who you're writing to, and how to send.
    local placeholder = input:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    placeholder:SetPoint("LEFT", 9, 0)
    placeholder:SetJustifyH("LEFT")
    self.placeholder = placeholder
    local sendHint = input:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    sendHint:SetPoint("RIGHT", -9, 0)
    sendHint:SetText("Enter to send")
    self.sendHint = sendHint
    placeholder:SetPoint("RIGHT", sendHint, "LEFT", -8, 0)
    placeholder:SetWordWrap(false)
    input:HookScript("OnTextChanged", function(s)
        -- what you've typed belongs to the conversation you typed it in (see UI:SwapDraft)
        if UI.selected and not UI.swapping then
            local text = s:GetText() or ""
            UI.drafts[UI.selected] = text:match("%S") and text or nil
        end
        UI:UpdatePlaceholder()
    end)

    -- While the window is open on a conversation, Enter (the "open chat" key) puts the
    -- cursor in Telegnome's message box instead of the game's chat box.
    local function onOpenChat(text)
        if not (TG.db and TG.db.settings.enterToTelegnome) then return end
        if text ~= nil and text ~= "" then return end -- "/" or a prepared command: leave it
        if UI.skipCapture and GetTime() - UI.skipCapture < 0.5 then return end
        if not (f:IsShown() and UI.selected and input:IsVisible()) or UI:OverlayShown() then return end
        local active = (ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow())
            or (ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow())
        if active then
            if (active:GetText() or "") ~= "" then return end
            if ChatFrameUtil and ChatFrameUtil.DeactivateChat then
                ChatFrameUtil.DeactivateChat(active)
            elseif ChatEdit_DeactivateChat then
                ChatEdit_DeactivateChat(active)
            else
                active:ClearFocus()
            end
        end
        input:SetFocus()
    end
    if ChatFrameUtil and ChatFrameUtil.OpenChat then hooksecurefunc(ChatFrameUtil, "OpenChat", onOpenChat) end
    if ChatFrame_OpenChat then hooksecurefunc("ChatFrame_OpenChat", onOpenChat) end

    -- Shift-clicked items, quests, achievements... go into this box while it has the cursor.
    local function insertLink(link)
        if type(link) ~= "string" or not input:IsVisible() or not input:HasFocus() then return end
        local now = GetTime()
        if UI.lastLink == link and now - (UI.lastLinkAt or 0) < 0.2 then return end
        UI.lastLink, UI.lastLinkAt = link, now
        input:Insert(link)
    end
    if ChatFrameUtil and ChatFrameUtil.InsertLink then
        hooksecurefunc(ChatFrameUtil, "InsertLink", insertLink)
    elseif ChatEdit_InsertLink then
        hooksecurefunc("ChatEdit_InsertLink", insertLink)
    end

    -- Resize grip
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", native and -7 or -3, native and 7 or 3)
    grip:SetFrameLevel(right:GetFrameLevel() + 40)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing(); UI:SavePos(); UI:RefreshList(); TG.Picker:Refresh()
    end)

    f:SetScript("OnSizeChanged", function() UI:RefreshList(); TG.Picker:Refresh() end)
    f:SetScript("OnUpdate", function(_, elapsed)
        UI:UpdateAlpha(elapsed)
        UI:UpdateCovered()
    end)
    f:SetScript("OnShow", function() UI:OnShow() end)
    f:SetScript("OnHide", function()
        -- the Requests or Business overview comes back when you open the window again
        UI.reopenOverview = TG.Requests:IsPanelShown() or nil
        TG.Picker:Close(); TG.Settings:Close(); TG.Groups:ClosePanel(); TG.Channels:ClosePanel(); TG.ChannelList:Close(); TG.Requests:ClosePanel()
        if TG.NewChat then TG.NewChat:Close() end
        TG.Search:Close()
    end)

    self:RestorePos()
    self:UpdateTitle()
end

-- Hides whatever a panel is covering, and shows where you are: while Settings is open its button is lit
-- and no tab is marked.
function UI:UpdateCovered()
    local settings = TG.Settings:IsShown() and true or false
    local whole = settings or TG.Requests:IsPanelShown() or false          -- these cover the list too
    local otherPanel = TG.Groups:IsPanelShown() or TG.Channels:IsPanelShown() or TG.ChannelList:IsShown()
        or (TG.NewChat and TG.NewChat:IsShown()) or false
    local picker = false -- (1.0: the player search sits on the New chat page, not over the list)
    -- Search gives way when another panel opens on top of it
    if TG.Search:IsShown() and (whole or otherPanel or picker) then TG.Search:Close() end
    local convCovered = whole or otherPanel or TG.Search:IsShown() or false
    local state = (settings and 1 or 0) + (whole and 2 or 0) + (convCovered and 4 or 0) + (picker and 8 or 0)
    -- the open conversation is on screen: what's new in it is read
    local open = self.selected and TG.db.threads[self.selected]
    if open and (open.unread or 0) > 0 and not self:Covered() then
        open.unread = 0
        TG:RefreshUnread()
        self:RefreshList()
    end
    if state == self.coveredState then return end
    self.coveredState = state
    self.left:SetShown(not whole)
    self.vline:SetShown(not whole)
    self.conv:SetShown(not convCovered)
    self.list:SetShown(not picker)
    self.settingsBtn:SetLit(settings)
    self:UpdateTabs()
end

function UI:UpdatePlaceholder()
    if not self.placeholder then return end
    local empty = (self.input:GetText() or "") == ""
    local th = self.selected and TG.db.threads[self.selected]
    self.placeholder:SetText(th and ("Message " .. (TG:ThreadDisplay(self.selected)) .. "...") or "")
    self.placeholder:SetShown(empty)
    self.sendHint:SetShown(empty and th ~= nil)
end

function UI:PulseCogs()
    if not self.cogSpins then return end
    for _, ag in ipairs(self.cogSpins) do
        if not ag:IsPlaying() then ag:Play() end
    end
end

---------------------------------------------------------------------------
-- Position
---------------------------------------------------------------------------

function UI:SavePos()
    local f = self.frame
    local point, _, relPoint, x, y = f:GetPoint()
    TG.db.pos = { point = point, relPoint = relPoint, x = x, y = y, w = f:GetWidth(), h = f:GetHeight() }
end

function UI:RestorePos()
    local p = TG.db.pos
    if not p or not p.point then return end
    local f = self.frame
    f:ClearAllPoints()
    f:SetPoint(p.point, UIParent, p.relPoint, p.x, p.y)
    if p.w and p.h then f:SetSize(math.max(p.w, UI.MIN_W), math.max(p.h, UI.MIN_H)) end
end

---------------------------------------------------------------------------
-- Right-click player menu
---------------------------------------------------------------------------

-- Telegnome's own menu. (Until 1.3.0 this opened the game's player menu. A game menu opened by an addon counts
-- as addon code, so entries like Copy Character Name were blocked: "Telegnome has been blocked from an action
-- only available to the Blizzard UI".)
function UI:OpenContactMenu(key, anchor)
    local rec = TG.db.threads[key] or TG.db.contacts[key]
    if not rec then return end
    if rec.kind == "GROUP" then
        TG.Groups:OpenMenu(key, anchor)
    elseif rec.kind == "CHANNEL" then
        TG.Channels:OpenMenu(key, anchor)
    else
        self:OpenPersonMenu(key, rec, anchor)
    end
end

-- "Move up" / "Move down" for a pinned conversation.
function UI.AddPinMoveEntries(root, key)
    local th = TG.db.threads[key]
    if not (th and th.fav) then return end
    root:CreateButton("Move up in Pinned", function() UI:MovePinned(key, -1) end)
    root:CreateButton("Move down in Pinned", function() UI:MovePinned(key, 1) end)
end

-- Section headers with "Close all".
UI.CLOSE_ALL = { others = "others", all_others = "others", archive = "archive", all_archive = "archive" }
-- (UI.PLUS_FOR: the "+" on a section header, set with the sections further down)

-- "Archive" / "Move out of Archive" (direct messages).
function UI.AddArchiveEntry(root, key)
    local th = TG.db.threads[key]
    if not th or th.fav or th.tempPin or (th.kind ~= "WHISPER" and th.kind ~= "BN") then return end
    if TG:IsArchived(th) then
        root:CreateButton("Move out of Archive", function() TG:SetArchived(key, false) end)
    else
        root:CreateButton("Archive", function() TG:SetArchived(key, true) end)
    end
end

-- Telegnome's own entries for a person's right-click menu.
function UI.AddMenuEntries(root, key)
    local th = TG.db.threads[key]
    root:CreateButton(TG.Social:GetNote(key) and "Edit note..." or "Add note...", function() TG.Social:EditNote(key) end)
    if th then
        root:CreateButton("Search in this conversation", function() TG.Search:Open(key) end)
        root:CreateCheckbox("Pop-up notifications and sound",
            function() return not th.muted end,
            function() TG:SetMuted(key, not th.muted) end)
        root:CreateButton(th.fav and "Unpin" or "Pin to the top", function()
            TG:SetFavorite(key, not th.fav)
        end)
        UI.AddPinMoveEntries(root, key)
        UI.AddArchiveEntry(root, key)
        root:CreateButton("Clear history", function() TG:ConfirmClearHistory(key) end)
        root:CreateButton("Close conversation", function() TG:DeleteThread(key) end)
    end
    root:CreateButton("Forget contact", function() TG:ForgetContact(key) end)
end

-- A box with the name selected, to copy with Ctrl+C (addons can't put text on the clipboard themselves).
function UI:ShowCopyName(name)
    if not StaticPopupDialogs.TELEGNOME_COPY_NAME then
        StaticPopupDialogs.TELEGNOME_COPY_NAME = {
            text = "Press Ctrl+C to copy the name.",
            button1 = OKAY or "OK",
            hasEditBox = true,
            OnShow = function(self, data)
                local box = TG.PopupBox(self)
                if box then
                    box:SetText(data or self.data or "")
                    box:HighlightText()
                    box:SetFocus()
                end
            end,
            EditBoxOnEnterPressed = function(box) box:GetParent():Hide() end,
            EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
            timeout = 0, whileDead = true, hideOnEscape = true,
        }
    end
    StaticPopup_Show("TELEGNOME_COPY_NAME", nil, nil, name)
end

function UI:OpenPersonMenu(key, rec, anchor)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    local name = TG:ThreadDisplay(key)
    local target, gameAccountID = TG.Requests.InviteTarget(key, rec) -- nil: a Battle.net friend not in this game
    local pretend = rec.fake or (TG.Demo and TG.Demo.on)             -- test and sample people: nothing is sent
    MenuUtil.CreateContextMenu(anchor, function(_, root)
        root:CreateTitle(name)
        if target then
            root:CreateButton(rec.kind == "BN" and ("Invite " .. target) or "Invite to group", function()
                if not pretend then TG.Requests.SendInvite(target, gameAccountID) end
                local th = TG.db.threads[key]
                if th then th.invited = time() end
                TG.Requests:Refresh()
            end)
        end
        if rec.kind == "WHISPER" then
            if C_FriendList and C_FriendList.AddFriend and not TG:IsCharacterFriend(rec) then
                root:CreateButton("Add friend", function() if not pretend then C_FriendList.AddFriend(target) end end)
            end
            if C_FriendList and C_FriendList.AddIgnore then
                root:CreateButton("Ignore", function() if not pretend then C_FriendList.AddIgnore(target) end end)
            end
            root:CreateButton("Copy name", function() UI:ShowCopyName(target) end)
        elseif rec.battleTag then
            root:CreateButton("Copy BattleTag", function() UI:ShowCopyName(rec.battleTag) end)
        end
        root:CreateDivider()
        UI.AddMenuEntries(root, key)
    end)
end

---------------------------------------------------------------------------
-- Conversation list
---------------------------------------------------------------------------

-- One line of the newest message, for under the name.
function UI.PreviewOf(th)
    local m = th.msgs and th.msgs[#th.msgs]
    if not m or type(m.text) ~= "string" then return "" end
    local text = TG.ExpandIcons((m.text:gsub("[\r\n]+", " ")))
    if m.sys then return text end
    if m.out then return "You: " .. text end
    if (th.kind == "GROUP" or th.kind == "CHANNEL") and m.from then return m.from .. ": " .. text end
    return text
end

-- 09:52 today, a weekday within the last week, a date before that.
function UI.ShortTime(t)
    if type(t) ~= "number" then return "" end
    local now = time()
    if date("%Y-%m-%d", t) == date("%Y-%m-%d", now) then return date("%H:%M", t) end
    if now - t < 6 * 86400 then return date("%a", t) end
    return date("%d %b", t)
end

function UI:GetRow(i)
    local row = self.rows[i]
    if row then return row end

    row = CreateFrame("Button", nil, self.list)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    -- selected: a rounded tint with a bar in the theme colour on the left
    local sel = S.Rounded(row, 5)
    for _, t in ipairs(sel.parts) do S.Paint(t, "hivertex", 0.13) end
    local bar = row:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("TOPLEFT", 0, -4)
    bar:SetPoint("BOTTOMLEFT", 0, 4)
    bar:SetWidth(3)
    S.Paint(bar, "hi", 0.95)
    function row:SetSelected(v)
        sel:SetShown(v)
        bar:SetShown(v)
    end
    row:SetSelected(false)

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.05)

    -- a conversation: [dot] name ........ time
    --                       preview ..... (badge)
    row.dot = S.Dot(row, 8)
    row.dot:SetPoint("TOPLEFT", 8, -10)

    row.time = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.time:SetPoint("TOPRIGHT", -8, -8)
    row.time:SetTextColor(S.DIM[1], S.DIM[2], S.DIM[3])

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", NAME_X, -6)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.preview = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.preview:SetPoint("BOTTOMLEFT", NAME_X, 7)
    row.preview:SetJustifyH("LEFT")
    row.preview:SetWordWrap(false)
    row.preview:SetTextColor(S.DIM[1], S.DIM[2], S.DIM[3])

    -- the badge sits on the preview line, clear of the time above it
    row.pill = S.Pill(row, 14)
    row.pill:SetPoint("BOTTOMRIGHT", -8, 4)

    -- what kind of conversation: people have the online dot, groups a two-people icon, channels a #
    row.groupIcon = S.Icon(row, S.GROUP, 14)
    row.groupIcon:SetPoint("TOPLEFT", 5, -7)
    row.groupIcon:SetVertexColor(0.79, 0.64, 0.29)
    row.hash = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.hash:SetPoint("TOPLEFT", 7, -6)
    row.hash:SetText("#")
    row.hash:SetTextColor(0.56, 0.65, 0.79)
    -- a quiet channel's new messages: a dot instead of a number
    row.quiet = S.Dot(row, 7)
    row.quiet:SetPoint("BOTTOMRIGHT", -11, 8)
    row.quiet:SetVertexColor(0.79, 0.64, 0.29)
    -- the grey line under an empty Pinned section
    row.hint = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.hint:SetPoint("LEFT", NAME_X - 2, 0)
    row.hint:SetPoint("RIGHT", -6, 0)
    row.hint:SetJustifyH("LEFT")
    row.hint:SetTextColor(0.55, 0.50, 0.42)

    -- Close (x) on the selected row, where the time is on the others
    local x = CreateFrame("Button", nil, row)
    x:SetSize(16, 16)
    x:SetPoint("TOPRIGHT", -6, -5)
    local xi = S.Icon(x, S.CLOSE, 10)
    xi:SetPoint("CENTER")
    xi:SetVertexColor(S.DIM[1], S.DIM[2], S.DIM[3])
    x:SetScript("OnEnter", function(s)
        xi:SetVertexColor(1, 0.91, 0.69)
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        local th = row.key and TG.db.threads[row.key]
        if th and th.kind == "GROUP" then
            GameTooltip:SetText("Leave group")
        elseif th and th.kind == "CHANNEL" then
            GameTooltip:SetText("Unfollow channel")
        else
            GameTooltip:SetText("Close conversation")
            GameTooltip:AddLine("Closing removes the saved history; the contact stays in New message. "
                .. "Clear history (in the ... menu) keeps the conversation open.", 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end)
    x:SetScript("OnLeave", function()
        xi:SetVertexColor(S.DIM[1], S.DIM[2], S.DIM[3])
        GameTooltip:Hide()
    end)
    x:SetScript("OnClick", function()
        local th = row.key and TG.db.threads[row.key]
        if not th then return end
        if th.kind == "GROUP" then
            TG.Groups:ConfirmLeave(row.key)
        elseif th.kind == "CHANNEL" then
            TG.Channels:Unfollow(row.key)
        else
            TG:DeleteThread(row.key)
        end
    end)
    row.close = x

    -- a section header: [v] FAVORITES 2 ------------- (badge)
    row.chevDown = S.Icon(row, S.CHEV_DOWN, 10)
    row.chevDown:SetPoint("LEFT", 5, 0)
    row.chevDown:SetVertexColor(S.DIM[1], S.DIM[2], S.DIM[3])
    row.chevRight = S.Icon(row, S.CHEV_RIGHT, 10)
    row.chevRight:SetPoint("LEFT", 5, 0)
    row.chevRight:SetVertexColor(S.DIM[1], S.DIM[2], S.DIM[3])
    row.caption = S.Caption(row, "")
    row.caption:SetPoint("LEFT", NAME_X - 2, 0)
    row.rule = row:CreateTexture(nil, "ARTWORK")
    row.rule:SetHeight(1)
    S.Paint(row.rule, "line")
    row.headPill = S.Pill(row, 16)
    row.headPill:SetPoint("RIGHT", -6, 0)

    -- "Close all" on the Others and Archive headers, while the mouse is over it
    local closeAll = S.Link(row, "Close all")
    closeAll:SetPoint("RIGHT", -6, 0)
    closeAll:SetScript("OnClick", function()
        if UI.CLOSE_ALL[row.header] == "archive" then TG:ConfirmCloseArchived() else TG:ConfirmCloseOthers() end
    end)
    closeAll:HookScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText("Close all")
        if UI.CLOSE_ALL[row.header] == "archive" then
            GameTooltip:AddLine("Closes every archived conversation and its history. The people stay in New message.",
                1, 1, 1, true)
        else
            GameTooltip:AddLine("Closes every conversation under Others and forgets those contacts. "
                .. "Pinned conversations and friends are not touched.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    closeAll:HookScript("OnLeave", function() GameTooltip:Hide() end)
    closeAll:Hide()
    row.closeAll = closeAll
    -- "+" on Friends, Others, Group chats and Channels while the mouse is over the header: start one of those
    local plus = CreateFrame("Button", nil, row, "BackdropTemplate")
    plus:SetSize(18, 18)
    S.Flat(plus)
    S.Paint(plus, "button")
    local plusText = plus:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    plusText:SetPoint("CENTER", 0, 1)
    plusText:SetText("+")
    plus:SetScript("OnClick", function(s) UI:OpenSectionPlus(row.header, s) end)
    plus:HookScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:SetText(UI.PLUS_TIPS[UI.PLUS_FOR[row.header] or ""] or "New")
        GameTooltip:Show()
    end)
    plus:HookScript("OnLeave", function() GameTooltip:Hide() end)
    plus:Hide()
    row.plus = plus
    local function hover()
        if not (UI.CLOSE_ALL[row.header] or UI.PLUS_FOR[row.header]) then return end
        local over = row:IsMouseOver() and true or false
        closeAll:SetShown(over and UI.CLOSE_ALL[row.header] and true or false)
        plus:SetShown(over and UI.PLUS_FOR[row.header] and true or false)
        row.headPill:SetShown(not over and (row.headUnread or 0) > 0)
        UI:LayoutHeaderRule(row)
    end
    row:HookScript("OnEnter", hover)
    row:HookScript("OnLeave", hover)
    closeAll:HookScript("OnLeave", hover)
    plus:HookScript("OnLeave", hover)

    -- Dragging on the Chats tab:
    --   a conversation onto Pinned (its header or a pinned one) pins it there; pinned ones reorder Pinned
    --   a section header onto another section moves the whole section
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function(s)
        if s.header and UI.tab == "all" and UI.MOVABLE[s.header] and not UI.focusSection then
            UI.dragSection = s.header
        elseif s.key and TG.db.threads[s.key] and UI.tab == "all" then
            UI.dragKey = s.key
        else
            return
        end
        s:SetAlpha(0.5)
        GameTooltip:SetOwner(s, "ANCHOR_CURSOR")
        GameTooltip:SetText(UI.dragSection and "Drop on another section to move it there"
            or (TG.db.threads[s.key].fav and "Drop on another pinned chat to reorder" or "Drop on Pinned to pin it"))
        GameTooltip:Show()
    end)
    row:SetScript("OnDragStop", function(s)
        s:SetAlpha(1)
        GameTooltip:Hide()
        local key, section = UI.dragKey, UI.dragSection
        UI.dragKey, UI.dragSection = nil, nil
        if not (key or section) then return end
        local target
        for _, r in ipairs(UI.rows) do
            if r ~= s and r:IsShown() and (r.key or r.header) and r:IsMouseOver() then target = r break end
        end
        if not target then return end
        local targetSection = target.header or (UI.sectionOfKey and UI.sectionOfKey[target.key])
        if section then
            if targetSection then UI:MoveSection(section, targetSection) end
            return
        end
        local th = TG.db.threads[key]
        if not th then return end
        if th.fav then
            local tt = target.key and TG.db.threads[target.key]
            if tt and tt.fav then UI:MovePinned(key, target.key) end
        elseif targetSection == "all_pinned" then
            TG:SetFavorite(key, true)
            local tt = target.key and TG.db.threads[target.key]
            if tt and tt.fav then UI:MovePinned(key, target.key) end
            UI:RefreshList()
        end
    end)
    row:SetScript("OnClick", function(s, button)
        if s.moreFor then -- "Show 14 more" / "Show less" / "Show all sections"
            if s.moreFor == "__all" then
                UI.focusSection = nil
            else
                UI.expanded[s.moreFor] = not UI.expanded[s.moreFor] or nil
            end
            UI:RefreshList()
            return
        end
        if s.header and button == "RightButton" then
            UI:OpenHeaderMenu(s)
            return
        end
        if s.header then
            if UI.focusSection then return end -- shown alone: it stays open
            TG.db.collapsed[s.header] = not s.folded
            UI:RefreshList()
            return
        end
        if not s.key then return end
        if button == "RightButton" then
            UI:OpenContactMenu(s.key, s)
        else
            UI:CloseOverlays()
            UI:Select(s.key)
            UI.input:SetFocus()
        end
    end)

    self.rows[i] = row
    return row
end

-- The thin line of a section header runs from the label to whatever sits on the right.
function UI:LayoutHeaderRule(row)
    local reserve = 6
    row.plus:ClearAllPoints()
    if row.closeAll:IsShown() then
        reserve = reserve + num(row.closeAll:GetWidth(), 50) + 6
        row.plus:SetPoint("RIGHT", row.closeAll, "LEFT", -6, 0)
    else
        row.plus:SetPoint("RIGHT", -6, 0)
    end
    if row.plus:IsShown() then
        reserve = reserve + 24
    elseif row.closeAll:IsShown() then
        -- (already counted)
    elseif row.headPill:IsShown() then
        reserve = reserve + num(row.headPill:GetWidth(), 16) + 6
    end
    row.rule:ClearAllPoints()
    row.rule:SetPoint("LEFT", row.caption, "RIGHT", 8, 0)
    row.rule:SetPoint("RIGHT", row, "RIGHT", -reserve, 0)
end

local function showHint(row, e)
    row.key, row.headUnread, row.sectionKeys = nil, nil, nil
    row.dot:Hide(); row.name:Hide(); row.time:Hide(); row.preview:Hide(); row.pill:Hide(); row.close:Hide()
    row.chevDown:Hide(); row.chevRight:Hide(); row.caption:Hide(); row.rule:Hide(); row.headPill:Hide(); row.closeAll:Hide()
    row.groupIcon:Hide(); row.hash:Hide(); row.quiet:Hide(); row.plus:Hide()
    row:SetSelected(false)
    row.moreFor = e.more
    row.hint:SetText(e.hint)
    if e.more then row.hint:SetTextColor(0.85, 0.66, 0.29) else row.hint:SetTextColor(0.55, 0.50, 0.42) end
    row.hint:Show()
end

local function showHeader(row, e)
    row.key, row.moreFor = nil, nil
    row.headUnread = e.unread
    row.sectionKeys = e.keys
    row.dot:Hide(); row.name:Hide(); row.time:Hide(); row.preview:Hide(); row.pill:Hide(); row.close:Hide()
    row.groupIcon:Hide(); row.hash:Hide(); row.quiet:Hide(); row.hint:Hide()
    row:SetSelected(false)
    -- Friends / Others inside Direct messages sit a step in, a little quieter
    local indent = e.sub and 12 or 0
    row.chevDown:SetPoint("LEFT", 5 + indent, 0)
    row.chevRight:SetPoint("LEFT", 5 + indent, 0)
    row.caption:SetPoint("LEFT", NAME_X - 2 + indent, 0)
    row.caption:SetAlpha(e.sub and 0.8 or 1)
    row.rule:SetAlpha(e.sub and 0.5 or 1)
    row.folded = e.collapsed and true or false
    row.chevDown:SetShown(not e.collapsed)
    row.chevRight:SetShown(e.collapsed)
    row.caption:Show()
    row.caption:SetText(("%s  |cff8a7a5c%d|r"):format(e.label:upper(), e.count))
    row.rule:Show()
    local mouse = row:IsMouseOver() and true or false
    local over = UI.CLOSE_ALL[e.header] and mouse or false
    row.closeAll:SetShown(over)
    row.plus:SetShown(UI.PLUS_FOR[e.header] and mouse or false)
    row.headPill:SetCount((over or row.plus:IsShown()) and 0 or e.unread)
    UI:LayoutHeaderRule(row)
end

-- Where the top line sits: a little higher on a one-line row.
local function placeTop(row, short)
    local t = short and -4 or -5
    row.dot:ClearAllPoints(); row.dot:SetPoint("TOPLEFT", 8, t - 3)
    row.name:ClearAllPoints(); row.name:SetPoint("TOPLEFT", NAME_X, t)
    row.time:ClearAllPoints(); row.time:SetPoint("TOPRIGHT", -8, t - 1)
    row.hash:ClearAllPoints(); row.hash:SetPoint("TOPLEFT", 7, t)
    row.groupIcon:ClearAllPoints(); row.groupIcon:SetPoint("TOPLEFT", 5, t - 1)
    row.close:ClearAllPoints(); row.close:SetPoint("TOPRIGHT", -6, short and -3 or -4)
end

-- short: an older conversation, shown as one line (name and when).
local function showChat(row, key, selected, width, short)
    local th = TG.db.threads[key]
    placeTop(row, short)
    row.key, row.headUnread, row.moreFor = key, nil, nil
    row.chevDown:Hide(); row.chevRight:Hide(); row.caption:Hide(); row.rule:Hide(); row.headPill:Hide(); row.closeAll:Hide()
    row.plus:Hide()
    row.hint:Hide()
    row.sectionKeys = nil
    local name, color, online = TG:ThreadDisplay(key)
    UI.SetRowContact(row, name, color, online)
    if th.muted then row.name:SetText(name .. " |cff888888(muted)|r") end
    row.name:Show()
    row.groupIcon:SetShown(th.kind == "GROUP")
    row.hash:SetShown(th.kind == "CHANNEL")
    if th.kind == "GROUP" or th.kind == "CHANNEL" then row.dot:Hide() end

    local last = th.msgs[#th.msgs]
    row.time:SetText(last and UI.ShortTime(last.t) or "")
    row.time:SetShown(not selected)
    row.close:SetShown(selected)
    row.name:SetWidth(math.max(40, width - NAME_X - 8 - (selected and 18 or num(row.time:GetStringWidth(), 30) + 6)))

    local unread = th.unread or 0
    local counted = TG.Channels.Counts(th)
    row.pill:SetCount((selected or not counted) and 0 or unread)
    row.quiet:SetShown(not selected and not counted and unread > 0)
    local draft = not selected and UI.drafts[key]
    row.preview:SetText(draft and ("|cffd9b56aDraft:|r " .. draft:gsub("[\r\n]+", " ")) or UI.PreviewOf(th))
    row.preview:SetShown(not short)
    if short then row.pill:SetCount(0); row.quiet:Hide() end
    -- leave room for the badge or the quiet dot, so the preview never runs under them
    local badgeW = row.pill:IsShown() and num(row.pill:GetWidth(), 14) + 6 or row.quiet:IsShown() and 14 or 0
    row.preview:SetWidth(math.max(40, width - NAME_X - 8 - badgeW))
    row:SetSelected(selected)
end

-- The Chats tab: everything except requests (channels set not to show under Channels go to More channels).
function UI.InAll(th)
    return not th.req
end

function UI.Belongs(th, tab)
    if tab == "all" then return UI.InAll(th) end
    return UI.TabOf(th) == tab
end

-- Unread messages that count: a quiet channel's don't.
function UI.UnreadOf(th)
    if not TG.Channels.Counts(th) then return 0 end
    return th.unread or 0
end

function UI.TabOf(th)
    if th.req then return "queue" end
    return "all"
end

-- How the list is sorted inside each section (Settings > Look, right-click a section header, /tg sort).
UI.SORTS = { recent = "Most recent", name = "Name", unread = "Unread first" }
UI.SORT_ORDER = { "recent", "name", "unread" }

function UI:SetSort(how)
    if not UI.SORTS[how] then return end
    TG.db.settings.listSort = how
    self.offset = 0
    self:RefreshList()
    if TG.Settings and TG.Settings:IsShown() then TG.Settings:Refresh() end
end

function UI:SortedKeys(tab)
    tab = tab or self.tab
    local threads = TG.db.threads
    local keys = {}
    for k, th in pairs(threads) do
        if UI.Belongs(th, tab) then keys[#keys + 1] = k end
    end
    local how = TG.db.settings.listSort or "recent"
    local function recent(a, b) return (threads[a].order or 0) > (threads[b].order or 0) end
    if how == "name" then
        local names = {}
        for _, k in ipairs(keys) do names[k] = TG.Lower(tostring((TG:ThreadDisplay(k)))) end
        table.sort(keys, function(a, b)
            if names[a] ~= names[b] then return names[a] < names[b] end
            return recent(a, b)
        end)
    elseif how == "unread" then
        table.sort(keys, function(a, b)
            local ua, ub = (threads[a].unread or 0) > 0, (threads[b].unread or 0) > 0
            if ua ~= ub then return ua end
            return recent(a, b)
        end)
    else
        table.sort(keys, recent)
    end
    return keys
end

-- Right-click a section header: mark it as read, or choose how the list is sorted.
function UI:OpenHeaderMenu(row)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    local keys = row.sectionKeys or {}
    local id = row.header
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateButton("Mark all as read", function() TG:MarkRead(keys) end)
        if UI.tab == "all" then
            if UI.focusSection then
                root:CreateButton("Show all sections", function() UI.focusSection = nil; UI:RefreshList() end)
            else
                root:CreateButton("Show only this section", function()
                    UI.focusSection = id
                    TG.db.collapsed[id] = nil
                    UI.offset = 0
                    UI:RefreshList()
                end)
            end
        end
        if UI.tab == "all" and UI.MOVABLE[id] and not UI.focusSection then
            root:CreateDivider()
            root:CreateButton("Move section up", function() UI:MoveSection(id, -1) end)
            root:CreateButton("Move section down", function() UI:MoveSection(id, 1) end)
            if UI:SectionOrderChanged() then
                root:CreateButton("Reset section order", function() UI:ResetSectionOrder() end)
            end
        end
        root:CreateDivider()
        root:CreateTitle("Sort conversations")
        for _, how in ipairs(UI.SORT_ORDER) do
            root:CreateRadio(UI.SORTS[how], function() return (TG.db.settings.listSort or "recent") == how end,
                function() UI:SetSort(how) end)
        end
    end)
end

-- Right-click a tab: mark everything in it as read.
function UI:OpenTabMenu(tab)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(tab, function(_, root)
        root:CreateTitle(tab.baseText)
        root:CreateButton("Mark all as read", function()
            TG:MarkRead(tab.id == "queue" and TG.Requests:AllKeys() or UI:SortedKeys(tab.id))
        end)
    end)
end

-- Choose how the list is sorted.
function UI:OpenSortMenu(anchor)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(anchor, function(_, root)
        root:CreateTitle("Sort conversations")
        for _, how in ipairs(UI.SORT_ORDER) do
            root:CreateRadio(UI.SORTS[how], function() return (TG.db.settings.listSort or "recent") == how end,
                function() UI:SetSort(how) end)
        end
    end)
end

local SECTIONS = {
    { id = "fav", label = "Pinned" },
    { id = "friends", label = "Friends" },
    { id = "others", label = "Others" },
    { id = "archive", label = "Archive" },
}

-- What the list shows, top to bottom: { key = ... } rows and, on the Direct messages tab,
local ALL_SECTIONS = {
    { id = "all_pinned", label = "Pinned" },
    { id = "all_friends", label = "Friends" },
    { id = "all_groups", label = "Group chats" },
    { id = "all_channels", label = "Channels" },
    { id = "all_others", label = "Others" },
    { id = "all_more", label = "More channels", folded = true }, -- channels set not to show under Channels
    { id = "all_archive", label = "Archive" },
}
UI.ALL_SECTIONS = ALL_SECTIONS

-- The sections you can put in your own order (drag a header, or right-click > Move up / Move down).
-- Pinned stays at the top and Archive at the bottom.
UI.MOVABLE = { all_friends = true, all_groups = true, all_channels = true, all_others = true, all_more = true }

-- The sections in the order you chose.
function UI:OrderedSections()
    local byId, saved, out, used = {}, TG.db.settings.sectionOrder, {}, {}
    for _, sec in ipairs(ALL_SECTIONS) do byId[sec.id] = sec end
    out[1] = byId.all_pinned
    if type(saved) == "table" then
        for _, id in ipairs(saved) do
            if UI.MOVABLE[id] and byId[id] and not used[id] then
                out[#out + 1] = byId[id]
                used[id] = true
            end
        end
    end
    for _, sec in ipairs(ALL_SECTIONS) do
        if UI.MOVABLE[sec.id] and not used[sec.id] then out[#out + 1] = sec end
    end
    out[#out + 1] = byId.all_archive
    return out
end

-- Moves a section: by a step (-1 up, 1 down), or to where another section is (dragging).
function UI:MoveSection(id, target)
    if not UI.MOVABLE[id] then return end
    local order = {}
    for _, sec in ipairs(self:OrderedSections()) do
        if UI.MOVABLE[sec.id] then order[#order + 1] = sec.id end
    end
    local from, to
    for i, v in ipairs(order) do if v == id then from = i end end
    if type(target) == "number" then
        to = math.max(1, math.min(#order, from + target))
    else
        if target == "all_pinned" then to = 1 elseif target == "all_archive" then to = #order end
        for i, v in ipairs(order) do if v == target then to = i end end
    end
    if not (from and to) or from == to then return end
    table.remove(order, from)
    table.insert(order, to, id)
    TG.db.settings.sectionOrder = order
    self:RefreshList()
end

function UI:ResetSectionOrder()
    TG.db.settings.sectionOrder = nil
    self:RefreshList()
end

-- True when the sections are in your own order.
function UI:SectionOrderChanged()
    local saved = TG.db.settings.sectionOrder
    if type(saved) ~= "table" then return false end
    local i = 0
    for _, sec in ipairs(ALL_SECTIONS) do
        if UI.MOVABLE[sec.id] then
            i = i + 1
            if saved[i] ~= sec.id then return true end
        end
    end
    return false
end

-- The "+" on a section header, and what it starts.
UI.PLUS_FOR = { all_friends = "dm", all_others = "dm", all_groups = "groups", all_channels = "channels",
    all_more = "channels" }
UI.PLUS_TIPS = { dm = "New message", groups = "New group chat or join with a code",
    channels = "Follow a channel, filtered channel, your chat channels" }

-- Sections opened past their limit with "Show more" (this session only), and the one section shown alone.
UI.expanded = {}
UI.focusSection = nil

function UI:OpenSectionPlus(header, anchor)
    local what = UI.PLUS_FOR[header]
    if what == "dm" then
        TG.Picker:Open()
    elseif what == "groups" then
        TG.Groups:OpenPanel()
    elseif what == "channels" then
        if not (MenuUtil and MenuUtil.CreateContextMenu) then TG.Channels:OpenPanel("follow") return end
        MenuUtil.CreateContextMenu(anchor, function(_, root)
            root:CreateTitle("Channels")
            root:CreateButton("Follow a channel...", function() TG.Channels:OpenPanel("follow") end)
            root:CreateButton("Filtered channel...", function() TG.Channels:OpenPanel("filter") end)
            root:CreateButton("Your chat channels", function() TG.ChannelList:Open() end)
        end)
    end
end

-- Pinned is in your own order: a dungeon's chat first while you're inside, then by pinOrder (drag to change),
-- then pins from before 0.9 in the list's sort order.
local function sortPinned(b, threads)
    local pos = {}
    for i, k in ipairs(b) do pos[k] = i end
    table.sort(b, function(x, y)
        local a, c = threads[x], threads[y]
        local ta, tc = (a.tempPin and not a.fav) and true or false, (c.tempPin and not c.fav) and true or false
        if ta ~= tc then return ta end
        local pa, pc = a.pinOrder or math.huge, c.pinOrder or math.huge
        if pa ~= pc then return pa < pc end
        return pos[x] < pos[y]
    end)
end

-- Every pinned conversation (any kind), in Pinned's order.
function UI:PinnedKeys()
    local threads, b = TG.db.threads, {}
    for k, th in pairs(threads) do
        if th.fav then b[#b + 1] = k end
    end
    table.sort(b, function(x, y) return (threads[x].order or 0) > (threads[y].order or 0) end)
    sortPinned(b, threads)
    return b
end

-- Moves a pinned conversation: by a step (-1 up, 1 down), or onto another pinned one (dragging).
function UI:MovePinned(key, target)
    local order = self:PinnedKeys()
    local from
    for i, k in ipairs(order) do if k == key then from = i end end
    if not from then return end
    local to
    if type(target) == "number" then
        to = math.max(1, math.min(#order, from + target))
    else
        for i, k in ipairs(order) do if k == target then to = i end end
        if not to then return end
    end
    if to == from then return end
    table.remove(order, from)
    table.insert(order, to, key)
    for i, k in ipairs(order) do TG.db.threads[k].pinOrder = i end
    self:RefreshList()
end

-- Direct messages on the All tab, split into Friends and Others like the Direct tab.
local DM_SUBS = { { id = "all_friends", sec = "friends", label = "Friends" }, { id = "all_others", sec = "others", label = "Others" } }

function UI:AddDMSubsections(entries, keys)
    local threads, collapsed = TG.db.threads, TG.db.collapsed
    local parts = { friends = {}, others = {} }
    for _, k in ipairs(keys) do
        local p = TG:SectionOf(threads[k]) == "friends" and parts.friends or parts.others
        p[#p + 1] = k
    end
    for _, sub in ipairs(DM_SUBS) do
        local b = parts[sub.sec]
        if #b > 0 then
            local unread = 0
            for _, k in ipairs(b) do
                if k ~= self.selected then unread = unread + UI.UnreadOf(threads[k]) end
            end
            entries[#entries + 1] = {
                header = sub.id, sub = true, label = sub.label, count = #b, unread = unread, keys = b,
                collapsed = collapsed[sub.id] and true or false,
            }
            if not collapsed[sub.id] then
                for _, k in ipairs(b) do entries[#entries + 1] = { key = k } end
            end
        end
    end
end

-- The Chats tab: Pinned (anything starred, and a dungeon's chat while you're inside), Friends, Group chats,
-- Channels, Others (people you don't know, unread first), More channels and Archive. Each section shows up to
-- Settings > Chats' limit, then "Show N more"; unread and open conversations always show.
function UI:BuildAllEntries(keys)
    local entries = {}
    if #keys == 0 then return entries end
    local threads = TG.db.threads
    local buckets = {}
    for _, sec in ipairs(ALL_SECTIONS) do buckets[sec.id] = {} end
    for _, k in ipairs(keys) do
        local th = threads[k]
        local id
        if th.fav or th.tempPin then id = "all_pinned"
        elseif TG:IsArchived(th) then id = "all_archive"
        elseif th.kind == "GROUP" then id = "all_groups"
        elseif th.kind == "CHANNEL" then id = th.inAll == false and "all_more" or "all_channels"
        else id = TG:SectionOf(th) == "friends" and "all_friends" or "all_others" end
        local b = buckets[id]
        b[#b + 1] = k
    end
    sortPinned(buckets.all_pinned, threads)
    -- Others: unread first, otherwise in the list's order
    do
        local b, pos = buckets.all_others, {}
        for i, k in ipairs(b) do pos[k] = i end
        table.sort(b, function(x, y)
            local ux, uy = (threads[x].unread or 0) > 0, (threads[y].unread or 0) > 0
            if ux ~= uy then return ux end
            return pos[x] < pos[y]
        end)
    end
    local collapsed = TG.db.collapsed
    local limit = tonumber(TG.db.settings.sectionLimit) or 8
    local focus = self.focusSection
    if focus and not buckets[focus] then focus, self.focusSection = nil, nil end
    if focus then entries[#entries + 1] = { hint = "Showing one section.  Show all", more = "__all" } end
    self.sectionOfKey = {}
    for _, sec in ipairs(self:OrderedSections()) do
        local b = buckets[sec.id]
        for _, k in ipairs(b) do self.sectionOfKey[k] = sec.id end
        if (not focus or focus == sec.id) and (#b > 0 or (sec.id == "all_pinned" and not focus)) then
            local unread = 0
            for _, k in ipairs(b) do
                if k ~= self.selected then unread = unread + UI.UnreadOf(threads[k]) end
            end
            local isCollapsed
            if focus then isCollapsed = false
            elseif collapsed[sec.id] == nil then isCollapsed = sec.folded or false
            else isCollapsed = collapsed[sec.id] and true or false end
            entries[#entries + 1] = {
                header = sec.id, label = sec.label, count = #b, unread = unread, keys = b,
                collapsed = isCollapsed,
            }
            if not isCollapsed then
                if #b == 0 then
                    entries[#entries + 1] = { hint = "Star a person, group or channel to pin it here." }
                end
                -- Today's chats show (up to the limit), and anything unread or open; the rest waits behind
                -- "Show N earlier" and then shows as one line each. Pinned always shows in full, Archive as
                -- one line each.
                local pinned, archive = sec.id == "all_pinned", sec.id == "all_archive"
                local capped = not pinned and not archive and not focus and limit > 0 and not self.expanded[sec.id]
                -- just one to hide: a "Show 1 earlier" line takes as much room as the chat itself, so show it
                local toHide, seenRecent = 0, 0
                if not pinned and not archive and limit > 0 then
                    for _, k in ipairs(b) do
                        local th = threads[k]
                        local always = (th.unread or 0) > 0 or k == self.selected
                        local recent = UI.IsRecent(th)
                        if not always then
                            if recent and seenRecent < limit then seenRecent = seenRecent + 1 else toHide = toHide + 1 end
                        elseif recent then
                            seenRecent = seenRecent + 1
                        end
                    end
                end
                if toHide <= 1 then capped = false end
                local shown, hidden, hiddenRecent, wouldHide = 0, 0, 0, 0
                for _, k in ipairs(b) do
                    local th = threads[k]
                    local always = (th.unread or 0) > 0 or k == self.selected
                    local recent = UI.IsRecent(th)
                    local fits = recent and shown < limit
                    if not pinned and not archive and limit > 0 and not always and not fits then
                        wouldHide = wouldHide + 1
                    end
                    if not capped or always or fits then
                        entries[#entries + 1] = { key = k, short = not pinned and not always and not recent or nil }
                        if recent then shown = shown + 1 end
                    else
                        hidden = hidden + 1
                        if recent then hiddenRecent = hiddenRecent + 1 end
                    end
                end
                if hidden > 0 then
                    entries[#entries + 1] = { hint = (hiddenRecent > 0 and "Show %d more" or "Show %d earlier"):format(hidden),
                        more = sec.id }
                elseif self.expanded[sec.id] and wouldHide > 1 and not focus then
                    entries[#entries + 1] = { hint = "Show less", more = sec.id }
                end
            end
        end
    end
    return entries
end

-- A conversation with something today (or in the last three hours, so nothing vanishes at midnight).
function UI.IsRecent(th)
    local last = th and th.msgs and th.msgs[#th.msgs]
    if not last then return true end -- just opened, nothing said yet
    local t = last.t or 0
    local now = time()
    if now - t < 3 * 3600 then return true end
    local d = date("*t", now)
    local midnight = time({ year = d.year, month = d.month, day = d.day, hour = 0, min = 0, sec = 0 })
    return t >= midnight
end

-- The conversation at the top of the list as you see it (not inside a folded section), for picking
-- what to show when the open one closes or you switch tabs.
function UI:FirstKey()
    for _, e in ipairs(self:BuildEntries()) do
        if e.key then return e.key end
    end
    return self:SortedKeys()[1]
end

-- { header = id, ... } rows for Pinned / Friends / Others (sorted inside each).
function UI:BuildEntries()
    local keys = self:SortedKeys()
    if self.tab == "all" then return self:BuildAllEntries(keys) end
    local entries = {}
    if self.tab ~= "dm" then
        for i, k in ipairs(keys) do entries[i] = { key = k } end
        return entries
    end
    local threads = TG.db.threads
    local buckets = { fav = {}, friends = {}, others = {}, archive = {} }
    for _, k in ipairs(keys) do
        local th = threads[k]
        local b = buckets[TG:IsArchived(th) and "archive" or TG:SectionOf(th)]
        b[#b + 1] = k
    end
    sortPinned(buckets.fav, threads)
    local collapsed = TG.db.collapsed
    for _, sec in ipairs(SECTIONS) do
        local b = buckets[sec.id]
        if #b > 0 then
            local unread = 0
            for _, k in ipairs(b) do
                if k ~= self.selected then unread = unread + (threads[k].unread or 0) end
            end
            entries[#entries + 1] = {
                header = sec.id, label = sec.label, count = #b, unread = unread, keys = b,
                collapsed = collapsed[sec.id] and true or false,
            }
            if not collapsed[sec.id] then
                for _, k in ipairs(b) do entries[#entries + 1] = { key = k } end
            end
        end
    end
    return entries
end

function UI:RefreshList()
    if not self.frame or not self.frame:IsShown() then return end
    local entries = self:BuildEntries()
    local listH = math.max(ROW_H, num(self.list:GetHeight(), 300))
    local width = math.max(120, num(self.list:GetWidth(), LIST_W - 12))
    local function heightOf(e)
        return e.header and (e.sub and SUB_H or HEAD_H) or e.hint and HINT_H or e.short and SHORT_H or ROW_H
    end

    -- don't scroll past the point where the last entries fill the list
    local fit, maxOffset = 0, #entries
    for i = #entries, 1, -1 do
        fit = fit + heightOf(entries[i])
        if fit > listH then break end
        maxOffset = i - 1
    end
    self.offset = math.max(0, math.min(self.offset or 0, maxOffset))

    local empties = {
        all = "No conversations yet.\nWhispers, group chats and followed\nchannels will show up here.\nClick + New chat to start one.",
    }
    self.emptyText:SetText(empties[self.tab] or "")
    self.emptyText:SetShown(#entries == 0)

    local y, used = 0, 0
    for idx = self.offset + 1, #entries do
        local e = entries[idx]
        local h = heightOf(e)
        if y + h > listH then break end
        used = used + 1
        local row = self:GetRow(used)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.list, "TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", self.list, "TOPRIGHT", 0, -y)
        row:SetHeight(h)
        row.header = e.header or nil
        if e.header then
            showHeader(row, e)
        elseif e.hint then
            showHint(row, e)
        else
            showChat(row, e.key, e.key == self.selected, width, e.short)
        end
        row:Show()
        y = y + h
    end
    for i = used + 1, #self.rows do
        self.rows[i].key = nil
        self.rows[i].header = nil
        self.rows[i]:Hide()
    end

    -- the scroll indicator: how much of the list shows, and where
    if self.track then
        if maxOffset > 0 then
            local trackH = num(self.track:GetHeight(), listH)
            local h = math.max(16, trackH * used / math.max(1, #entries))
            self.thumb:ClearAllPoints()
            self.thumb:SetPoint("TOP", self.track, "TOP", 0, -(self.offset / maxOffset) * (trackH - h))
            self.thumb:SetHeight(h)
            self.track:Show()
        else
            self.track:Hide()
        end
    end
end

function UI:OnFavoriteChanged(key)
    if not self.frame then return end
    if self.selected == key then self:UpdateHeaderButtons(TG.db.threads[key]) end
    self:RefreshList()
end

-- "3 online" with a green dot (grey when nobody is online).
function UI:UpdateWhoButton(key)
    if not self.whoBtn then return end
    self.whoBtn:SetText(TG.Groups:OnlineLabel(key))
    self.whoBtn.dot:SetTexture(TG.Groups:OnlineCount(key) > 0 and "Interface\\COMMON\\Indicator-Green"
        or "Interface\\COMMON\\Indicator-Gray")
end

-- Buttons to the right of the conversation's name.
function UI:UpdateHeaderButtons(th)
    local isGroup = th and th.kind == "GROUP" or false
    local isDM = th and (th.kind == "WHISPER" or th.kind == "BN") or false
    local isReq = th and th.req and true or false
    self.moreBtn:SetShown(th ~= nil)
    self.renameBtn:SetShown(isGroup)
    self.whoBtn:SetShown(isGroup)
    if isGroup and self.selected then self:UpdateWhoButton(self.selected) end
    self.favBtn:SetShown(th ~= nil)
    local canInvite = isReq and not th.joined
    self.inviteBtn:SetShown(canInvite)
    if th then
        if th.fav then
            self.favBtn.star:SetVertexColor(1, 0.82, 0.1)
            self.favBtn.star:SetAlpha(1)
        else
            self.favBtn.star:SetVertexColor(0.6, 0.6, 0.6)
            self.favBtn.star:SetAlpha(0.55)
        end
    end
    -- the name gets whatever the buttons leave
    self.headerBtn:SetPoint("TOPRIGHT", -(isGroup and 266 or canInvite and 148 or th and 78 or 48), -6)
end

-- Closes whatever panel is open over the conversation.
function UI:CloseOverlays()
    local was = self.switching
    self.switching = true -- what's underneath isn't read just because a panel on the way out uncovers it
    TG.Picker:Close()
    if TG.NewChat then TG.NewChat:Close() end
    TG.Settings:Close()
    TG.Groups:ClosePanel()
    TG.Channels:ClosePanel()
    TG.ChannelList:Close()
    TG.Requests:ClosePanel()
    TG.Search:Close()
    self.switching = was
end

-- A passing note in the open conversation (not saved), e.g. who is online in a group.
function UI:ShowNote(key, text)
    if not self.frame or not self.frame:IsShown() or self.selected ~= key then return false end
    self.msgs:AddNote(text, 0.55, 0.75, 0.55)
    return true
end

function UI:UpdateTabs()
    if not self.tabs then return end
    local counts = { all = 0, queue = 0 }
    for _, th in pairs(TG.db.threads) do
        local t = UI.TabOf(th)
        counts[t] = counts[t] + UI.UnreadOf(th)
    end
    -- The Queue tab: hidden only when turned off in Settings and nothing is collecting or waiting.
    local showQ = UI.QueueVisible()
    self.tabs.queue:SetShown(showQ)
    if self.tab == "queue" and not showQ then
        TG.Requests:ClosePanel()
        self:SetTab("all")
        return
    end
    local prev
    local e = S.BRONZE
    local settings = TG.Settings and TG.Settings:IsShown()
    for _, tab in ipairs(self.tabOrder or {}) do
        local on = tab.id == self.tab and not settings
        tab.pill:SetCount(counts[tab.id])
        tab.gloss:SetShown(on)
        if on then
            tab:SetBackdropColor(e[1] * 0.5, e[2] * 0.5, e[3] * 0.5, 1)
            tab:SetBackdropBorderColor(e[1], e[2], e[3], 1)
            tab.fs:SetTextColor(1, 0.95, 0.8)
        else
            tab:SetBackdropColor(S.PANEL[1] * 0.9, S.PANEL[2] * 0.9, S.PANEL[3] * 0.9, 1)
            tab:SetBackdropBorderColor(e[1], e[2], e[3], 0.35)
            tab.fs:SetTextColor(0.62, 0.57, 0.48)
        end
        if tab.id == "queue" and self.lobbyDot then
            local active = TG.Requests:Collecting() or TG.Requests:AutoOn() or TG.Business:IsOn()
            self.lobbyDot:SetTexture(active and "Interface\\COMMON\\Indicator-Green" or "Interface\\COMMON\\Indicator-Gray")
        end
        tab:SetWidth(num(tab.fs:GetStringWidth(), 90) + 24 + (tab.id == "queue" and 17 or 0)
            + (tab.pill:IsShown() and num(tab.pill:GetWidth(), 16) + 6 or 0))
        if tab:IsShown() then -- hidden tabs leave no gap
            tab:ClearAllPoints()
            if prev then
                tab:SetPoint("LEFT", prev, "RIGHT", 4, 0)
            else
                -- next to the medallion in the game's frame
                tab:SetPoint("TOPLEFT", self.frame, "TOPLEFT", self.native and 66 or 14, -(TOP - 28))
            end
            prev = tab
        end
    end
end

function UI:UpdateNewButton()
    if not self.newBtn then return end
    local labels = { all = "+ New chat", queue = "Back to Lobby" }
    self.newBtn:SetText(labels[self.tab] or "+ New chat")
    -- in the Lobby, the button leads back from a conversation; on the Lobby page itself it's greyed out
    local onLobby = self.tab == "queue" and TG.Requests and TG.Requests:IsPanelShown()
    self.newBtn:SetEnabled(not onLobby)
    self.newBtn:SetAlpha(onLobby and 0.5 or 1)
end

function UI:SetTab(tab)
    self:Create()
    if TG.Help then TG.Help:Close() end
    self.switching = true -- closing a panel below doesn't mean you've seen the conversation under it
    if self.tab ~= tab then
        TG.Picker:Close()
        if TG.NewChat then TG.NewChat:Close() end
        TG.Groups:ClosePanel()
        TG.Channels:ClosePanel()
        TG.ChannelList:Close()
        TG.Requests:ClosePanel()
    end
    self.tab = tab
    self.offset = 0
    TG.db.lastTab = tab
    if tab ~= "queue" then TG.Requests.handOpen = nil end
    self:UpdateNewButton()
    self:UpdateTabs()
    self.switching = nil
    if self.tab ~= tab then return end -- the tab isn't available (no requests); UpdateTabs moved on
    -- The conversation last open in this tab - unless it has moved to another tab since
    -- (a request that was starred, a stranger who became a request...).
    local key = self.selectedByTab[tab]
    local th = key and TG.db.threads[key]
    if not th or not UI.Belongs(th, tab) then
        key = self:FirstKey()
        self.selectedByTab[tab] = key
    end
    if key then self:Select(key, tab == "queue") else self:ShowEmpty() end -- the Lobby opens on its overview
    self.tab = tab
    self:RefreshList()
    if tab == "queue" then TG.Requests:OpenPanel(true) end -- start on the overview
end

-- The window's name. Unread counts are on the tabs, so there is none here.
function UI:UpdateTitle()
    self:UpdateTabs()
    if not self.title then return end
    local text = TG.Slay and TG.Slay:IsOn() and TG.Slay.Text("Telegnome") or "Telegnome"
    if TG.db.settings.dnd then text = text .. "  |cffff9944Do not disturb|r" end
    self.title:SetText(text)
end

---------------------------------------------------------------------------
-- Conversation
---------------------------------------------------------------------------

function UI.YouColor()
    return TG.Slay and TG.Slay:IsOn() and "|cffff69b4" or "|cffaaaaaa"
end

local YOU = { 0.96, 0.82, 0.48 }
local YOU_SLAY = { 1, 0.41, 0.71 }
local OTHER = { 0.9, 0.9, 0.9 }

function UI:RenderMessage(th, m, name, color, idx)
    local view = self.msgs
    local day = date("%Y-%m-%d", m.t)
    if day ~= self.lastDay then
        self.lastDay = day
        view:AddDivider(date("%A %d %B", m.t))
    end
    if m.sys then
        view:AddNote(("%s  %s"):format(date("%H:%M", m.t), m.text), nil, nil, nil, true, idx)
        return
    end
    if m.out then
        view:AddMessage({ sender = "\1me", who = "You", out = true, t = m.t, text = m.text, idx = idx,
            color = TG.Slay and TG.Slay:IsOn() and YOU_SLAY or YOU })
        return
    end
    if th.kind == "GROUP" or th.kind == "CHANNEL" then
        local c = m.cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.cls]
        view:AddMessage({ sender = m.from or "?", who = m.from or "?", t = m.t, idx = idx,
            color = c and { c.r, c.g, c.b } or OTHER,
            text = (m.hl and "|cffffd100>>|r " or "")
                .. (th.kind == "CHANNEL" and TG.Channels.Highlight(th, m.text) or m.text) })
        return
    end
    local text = m.text
    local code, gname = TG.Groups.ParseInvite(m.text)
    if code then
        text = text .. ("\n|Htelegnome:join:%s:%s|h|cffffd100[Join %s]|r|h"):format(code, gname or "", gname or "group")
    end
    view:AddMessage({ sender = "\1them", who = name, color = color, t = m.t, text = text, idx = idx })
end

-- The small line under the name.
function UI.SubLine(th, key)
    local parts = {}
    if th.kind == "GROUP" then
        parts[1] = th.code and ("Code: " .. th.code) or "Invite code unknown"
    elseif th.kind == "CHANNEL" then
        local C = TG.Channels
        if th.base then
            parts[1] = (th.customName and (C.AutoName(th) .. ", ") or "Filtered: ")
                .. "only messages with " .. table.concat(C.TypedWords(th.words), ", ")
        else
            parts[1] = "Followed channel"
            local own = C.Words(th.alertWords)
            if #own > 0 then parts[2] = "Alert words: " .. table.concat(own, ", ") end
        end
    elseif th.kind == "BN" then
        parts[1] = th.battleTag or "Battle.net"
    elseif th.kind == "WHISPER" then
        local realm = type(th.name) == "string" and th.name:match("%-(.+)$")
        if realm then parts[#parts + 1] = realm end
        if th.level or th.class then
            local class = th.class and ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[th.class]) or th.class)
            parts[#parts + 1] = (th.level and ("Level " .. th.level) or "") .. (th.level and class and " " or "")
                .. (class or "")
        end
    end
    if th.muted then parts[#parts + 1] = "Muted" end
    local grouped = TG.Social and TG.Social:GroupedAt(th)
    if grouped then parts[#parts + 1] = "Grouped " .. UI.ShortTime(grouped) end
    local note = TG.Social and TG.Social:GetNote(key)
    if note then parts[#parts + 1] = "|cffd9b56a" .. note:gsub("|", "||") .. "|r" end
    return table.concat(parts, "  \194\183  ")
end

-- Unsent text stays with its conversation (until you log out): writing to Anna and then opening Bo's chat
-- must not leave Anna's text in the box, one Enter away from Bo.
function UI:SwapDraft(key)
    if not self.input or key == self.selected then return end
    if self.selected and TG.db.threads[self.selected] then
        local text = self.input:GetText() or ""
        self.drafts[self.selected] = text:match("%S") and text or nil
    end
    -- typed while no conversation was open: it stays for the one that opens now
    if not self.selected and key and not self.drafts[key] then return end
    self.swapping = true
    self.input:SetText(key and self.drafts[key] or "")
    self.swapping = nil
end

function UI:UpdateSubHeader(key)
    if not self.subHeader or not key or self.selected ~= key then return end
    local th = TG.db.threads[key]
    if th then self.subHeader:SetText(self.SubLine(th, key)) end
end

-- Opens a conversation from anywhere (a pop-up, a key, the player search): the window comes up and whatever
-- panel is on top of the conversation goes.
function UI:Open(key, focus)
    if not TG.db.threads[key] then return end
    self:Show()
    self:CloseOverlays()
    if TG.Help then TG.Help:Close() end
    self:Select(key)
    if focus then self.input:SetFocus() end
end

-- A panel closed: the conversation underneath is back, drawn again. It counts as read once it's really on
-- screen (UpdateCovered), not when the next panel opens straight away.
function UI:AfterPanel()
    if not (self.frame and self.frame:IsShown()) then return end
    local key = self.selected or self:FirstKey()
    if key then self:Select(key, true) else self:ShowEmpty() end
end

-- quiet: it's opened underneath a panel (the Lobby overview), so its messages stay unread.
function UI:Select(key, quiet)
    local th = TG.db.threads[key]
    if not th then return end
    self:SwapDraft(key)
    local tab = UI.TabOf(th)
    if self.tab == "all" and UI.InAll(th) then tab = "all" end
    if tab ~= self.tab then
        self.tab = tab
        self.offset = 0
        self:UpdateNewButton()
    end
    self.selectedByTab[tab] = key
    self.selected = key
    if not quiet and not self.switching and not self:Covered() then th.unread = 0 end

    local name, color = TG:ThreadDisplay(key)
    self.header:SetText(name)
    self.header:SetTextColor(color[1], color[2], color[3])
    self.subHeader:SetText(self.SubLine(th, key))
    self:UpdateHeaderButtons(th)

    local view = self.msgs
    view:Clear()
    self.lastDay = nil
    view:Begin()
    if #th.msgs == 0 then
        view:AddNote("New conversation - type below and press Enter.", nil, nil, nil, true)
    end
    for i, m in ipairs(th.msgs) do self:RenderMessage(th, m, name, color, i) end
    view:End()

    self:UpdatePlaceholder()
    self:RefreshList()
    TG:RefreshUnread()
end

function UI:ShowEmpty()
    self:SwapDraft(nil)
    self.selected = nil
    self.header:SetText("No conversation selected")
    self.header:SetTextColor(0.47, 0.47, 0.47)
    self.subHeader:SetText("")
    self:UpdateHeaderButtons(nil)
    self.msgs:Clear()
    self.lastDay = nil
    -- nothing here yet: the tab explains itself (the same text as its ? card)
    local help = TG.Help and TG.Help.TEXT[self.tab]
    if help then
        self.header:SetText(help[1])
        self.msgs:AddNote(help[2])
    end
    self:UpdatePlaceholder()
end

---------------------------------------------------------------------------
-- Hooks from Core
---------------------------------------------------------------------------

-- A panel (settings, New chat, new group, follow channels, your channels...) covers the conversation.
function UI:OverlayShown()
    return TG.Settings:IsShown() or TG.Groups:IsPanelShown() or TG.Channels:IsPanelShown()
        or TG.ChannelList:IsShown() or TG.Requests:IsPanelShown() or TG.Search:IsShown()
        or (TG.NewChat and TG.NewChat:IsShown()) or (TG.Help and TG.Help:IsShown()) or false
end

-- Not on screen: a panel is on top, or the window or the whole interface is hidden (Alt+Z, a cutscene).
function UI:Covered()
    return not (self.frame and self.frame:IsVisible()) or self:OverlayShown()
end

function UI:IsViewing(key)
    return self.selected == key and not self:Covered()
end

function UI:OnThreadUpdated(key, incoming)
    if not self.frame or not self.frame:IsShown() then return end
    if incoming then self:PulseCogs() end
    local th = TG.db.threads[key]
    local sameTab = th and UI.Belongs(th, self.tab)
    if (not self.selected or not TG.db.threads[self.selected]) and sameTab then
        self:Select(key, self:OverlayShown())
        return
    end
    if key == self.selected and th then
        if #th.msgs == 1 then
            self:Select(key, self:OverlayShown()) -- clears the "New conversation" hint
        else
            local name, color = TG:ThreadDisplay(key)
            self:RenderMessage(th, th.msgs[#th.msgs], name, color)
            -- a busy channel left open for hours: draw it afresh now and then, so old lines don't pile up
            local max = tonumber(TG.db.settings.maxPerThread) or 200
            if #self.msgs.items > max + 80 and self.msgs.atEnd ~= false then self:Reload(key) end
        end
    end
    self:RefreshList()
end

function UI:OnThreadDeleted(key)
    self.drafts[key] = nil
    if not self.frame then return end
    if self.selected == key then
        local first = self:FirstKey()
        if first then self:Select(first, self:OverlayShown()) else self:ShowEmpty() end
    end
    self:RefreshList()
end

-- Messages were added in between, changed or removed (guild history): draws the whole conversation again if
-- it's the open one. You stay where you had scrolled to, and it only counts as read when it's on screen.
function UI:Reload(key)
    if not self.frame or not self.frame:IsShown() then return end
    if self.selected ~= key or not TG.db.threads[key] then self:RefreshList() return end
    local view = self.msgs
    local fromBottom = not view:AtBottom() and (view:Range() - view:Scroll()) or nil
    self:Select(key, not self:IsViewing(key))
    if fromBottom then view:ScrollTo(view:Range() - fromBottom) end
end

function UI:OnShow()
    if not self.tabRestored then
        self.tabRestored = true
        local last = TG.db.lastTab
        if last == "dm" or last == "channels" or last == "groups" then last = "all" end -- the tabs before 1.0
        if last == "business" or last == "requests" then last = "queue" end -- the tabs before 0.9.2
        if last == "queue" and not UI.QueueVisible() then last = nil end
        if last and self.tabs and self.tabs[last] then self.tab = last end
        if last == "queue" then self.reopenOverview = true end
    end
    -- the conversation you had open, if it's still in this tab; otherwise the top of the tab
    local key = self.selected
    local th = key and TG.db.threads[key]
    if not th or not UI.Belongs(th, self.tab) then key = self:FirstKey() end
    self:UpdateNewButton()
    -- quiet: another page may open right on top (/tg config). If not, it's read as soon as it's on screen.
    if key then self:Select(key, true) else self:ShowEmpty() end
    self:RefreshList()
    TG:RefreshUnread()
    -- back where you were: the Requests or Business overview, if that was open
    if self.reopenOverview and self.tab == "queue" then
        TG.Requests:OpenPanel(true)
    end
    self.reopenOverview = nil
    -- first time the window opens after updating to 1.0: what changed
    if TG.db.whatsNewPending and TG.Help and TG.Help.ShowWhatsNew then
        TG.db.whatsNewPending = nil
        TG.Help:ShowWhatsNew()
    end
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------

-- Bubbles or compact lines (Settings > Look).
function UI:ApplyChatStyle()
    if not self.msgs then return end
    self.msgs.compact = TG.db.settings.compactChat and true or false
    if self.selected and TG.db.threads[self.selected] then self:Select(self.selected) end
end

-- Message text size (Settings > Look): the game's chat font, smaller or larger. The box you type in follows it.
UI.TEXT_SIZES = { small = -1, normal = 0, large = 2, larger = 4 }

function UI:ApplyTextSize()
    if not self.msgs or not ChatFontNormal then return end
    local path, size, flags = ChatFontNormal:GetFont()
    if type(path) ~= "string" or type(size) ~= "number" then return end
    local delta = self.TEXT_SIZES[TG.db and TG.db.settings.textSize or "normal"] or 0
    local px = math.max(8, math.floor(size + 0.5) + delta)
    self.msgs:SetBodyFont(path, px, flags or "")
    if self.input and self.input.SetFont then
        self.input:SetFont(path, px, flags or "")
        self.input:SetHeight(math.min(38, math.max(30, px + 16))) -- the messages start 52 above the bottom
    end
end

-- Window size (Settings > Look): everything in the window bigger, list, Lobby and Settings included.
UI.SCALES = { 100, 110, 125, 140 }

function UI:ApplyScale(first)
    local f = self.frame
    if not f then return end
    local pct = tonumber(TG.db and TG.db.settings.uiScale) or 100
    pct = math.max(80, math.min(160, pct))
    local new = pct / 100
    if math.abs((f:GetScale() or 1) - new) < 0.001 then return end
    -- keep the window where it is on screen: its centre stays put while it grows or shrinks
    local cx, cy = f:GetCenter()
    local before = f:GetEffectiveScale()
    f:SetScale(new)
    if not first and type(cx) == "number" and type(cy) == "number" and type(before) == "number" then
        local after = f:GetEffectiveScale()
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx * before / after, cy * before / after)
        self:SavePos()
    end
end

function UI:SetScaleSetting(pct)
    pct = math.floor((tonumber(pct) or 100) + 0.5)
    TG.db.settings.uiScale = math.max(80, math.min(160, pct))
    self:ApplyScale()
end

-- Main window opacity (Settings > Look). The notifier and minimap button aren't affected.
UI.MIN_OPACITY = 30

function UI:SetOpacity(percent)
    percent = math.floor((tonumber(percent) or 100) + 0.5)
    percent = math.max(self.MIN_OPACITY, math.min(100, percent))
    TG.db.settings.opacity = percent
    self:ApplyOpacity()
end

-- The chosen opacity - or solid while the mouse is over the window or you're typing in it.
-- (Not while the opacity slider is being dragged, so you see what you're choosing.)
function UI:TargetAlpha()
    local s = TG.db and TG.db.settings
    if not s then return 1 end
    local base = math.max(self.MIN_OPACITY, math.min(100, s.opacity or 100)) / 100
    if TG.Demo and TG.Demo.on then return 1 end -- sample conversations are for screenshots: always solid
    if base >= 1 or not s.opacityHover or TG.Settings.dragging then return base end
    if self.frame:IsMouseOver() or (self.input and self.input:HasFocus()) then return 1 end
    return base
end

function UI:ApplyOpacity()
    if not self.frame then return end
    self.frame:SetAlpha(self:TargetAlpha())
end

-- Fades between see-through and solid.
function UI:UpdateAlpha(elapsed)
    local target = self:TargetAlpha()
    local a = self.frame:GetAlpha()
    if a == target then return end
    if math.abs(a - target) < 0.02 then
        self.frame:SetAlpha(target)
    else
        self.frame:SetAlpha(a + (target - a) * math.min(1, (elapsed or 0) * 12))
    end
end

function UI:Show()
    self:Create()
    self.frame:Show()
end

function UI:Toggle()
    self:Create()
    self.frame:SetShown(not self.frame:IsShown())
end
