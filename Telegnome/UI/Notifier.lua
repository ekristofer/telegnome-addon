-- Telegnome: on-screen notifier (missed-messages counter that grows into a message preview).
-- Collapsed: a small cog with the number of unread messages.
-- On a new message it grows to show who wrote and the start of the message, then shrinks back.
-- Click: open conversation. Right-click: mark all as read. Shift-drag: move.

local _, ns = ...
local TG = ns.TG
local S = TG.Style
local UI = TG.UI
local T = { counts = {}, waiting = {}, expanded = false, remaining = 0 }
TG.Toast = T

local PILL_W, PILL_H = 66, 32
local FULL_W, FULL_H = 300, 60
local SHOW_TIME = 6
local ANIM_TIME = 0.18

-- The saved position is the top-left corner of the collapsed counter. When the notifier
-- grows to the left it is anchored by its right edge instead, so the counter stays put.
function T:PillPos()
    local p = TG.db.toastPos
    if p and p.left and p.top then return p.left, p.top end
    return UIParent:GetWidth() / 2 - PILL_W / 2, UIParent:GetHeight() - 120
end

function T:ApplyAnchor()
    local f = self.frame
    if not f then return end
    local l, t = self:PillPos()
    f:ClearAllPoints()
    self.full:ClearAllPoints()
    if TG.db.settings.toastGrow == "left" then
        f:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", l + PILL_W, t)
        self.full:SetPoint("TOPRIGHT")
    else
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
        self.full:SetPoint("TOPLEFT")
    end
end

function T:Create()
    if self.frame then return end

    local f = CreateFrame("Button", "TelegnomeNotifier", UIParent, "BackdropTemplate")
    f:SetSize(PILL_W, PILL_H)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    if f.SetClipsChildren then f:SetClipsChildren(true) end
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:RegisterForDrag("LeftButton")
    -- the game's tooltip border, so the pop-up looks like it belongs to the game
    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    S.Paint(f, "toast")
    f:Hide()
    self.frame = f

    -- Collapsed content
    local pill = CreateFrame("Frame", nil, f)
    pill:SetAllPoints()
    local pcog = S.Cog(pill, 20)
    pcog:SetPoint("LEFT", 9, 0)
    pill.cog = pcog
    local count = pill:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    count:SetPoint("LEFT", pcog, "RIGHT", 7, 0)
    pill.count = count
    -- Collecting group requests (listed in the group finder, or Collect now): the group finder's eye
    local eye = pill:CreateTexture(nil, "OVERLAY")
    eye:SetSize(18, 18)
    eye:SetPoint("LEFT", pill, "LEFT", PILL_W - 6, 0)
    eye:SetTexture("Interface\\LFGFrame\\LFG-Eye")
    eye:SetTexCoord(0, 0.125, 0, 0.25) -- the first frame of its animation
    eye:Hide()
    pill.eye = eye
    -- Open for business: a gold coin, and the minutes left
    local coin = pill:CreateTexture(nil, "OVERLAY")
    coin:SetSize(14, 14)
    coin:SetPoint("LEFT", pill, "LEFT", PILL_W - 6, 0)
    coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
    coin:Hide()
    pill.coin = coin
    local timer = pill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    timer:SetPoint("LEFT", coin, "RIGHT", 3, 0)
    timer:Hide()
    pill.timer = timer
    self.pill = pill

    -- Expanded content (fixed size; the frame's clipping reveals it while growing)
    local full = CreateFrame("Frame", nil, f)
    full:SetPoint("TOPLEFT")
    full:SetSize(FULL_W, FULL_H)
    local cog = S.Cog(full, 40)
    cog:SetPoint("LEFT", 9, 0)
    self.fullSpin = S.Spin(cog, 3, -360, true)
    local bubble = full:CreateTexture(nil, "OVERLAY")
    bubble:SetAllPoints(cog)
    bubble:SetTexture(S.BUBBLE)
    local title = full:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", cog, "TOPRIGHT", 8, 0)
    title:SetPoint("RIGHT", -10, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    full.title = title
    local text = full:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    text:SetPoint("RIGHT", -10, 0)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    if text.SetMaxLines then text:SetMaxLines(2) end
    full.text = text
    full:Hide()
    self.full = full

    f:SetScript("OnClick", function(_, button)
        if IsControlKeyDown() then
            TG:SetDND(not TG.db.settings.dnd)
            return
        end
        if button == "RightButton" then
            TG:MarkAllRead()
            T.waiting = {}
            T:Collapse()
            return
        end
        -- a notice (e.g. "Requests are on") leads to its own place
        local action = T.expanded and T.action
        if action then
            T.action, T.notice = nil, nil
            T:Collapse()
            action()
            return
        end
        local key = (T.expanded and T.key and TG.db.threads[T.key] and T.key) or TG:MostRecentUnread()
        T:Collapse()
        if key then
            local th = TG.db.threads[key]
            if th and th.req then
                -- collected in the Lobby: open LFM or Business with the cards, not the conversation
                UI:Show()
                UI:CloseOverlays()
                TG.Requests:OpenPanel(nil, th.biz and "business" or "requests")
            else
                UI:Open(key, true)
            end
        else
            UI:Toggle()
        end
    end)
    f:SetScript("OnDragStart", function() if IsShiftKeyDown() then f:StartMoving() end end)
    f:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local l = (TG.db.settings.toastGrow == "left") and (f:GetRight() - PILL_W) or f:GetLeft()
        TG.db.toastPos = { left = l, top = f:GetTop() }
        T:ApplyAnchor()
    end)
    f:SetScript("OnEnter", function() T:ShowTooltip() end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f:SetScript("OnUpdate", function(_, elapsed) T:OnUpdate(elapsed) end)

    self:ApplyAnchor()
end

function T:ShowTooltip()
    local f = self.frame
    GameTooltip:SetOwner(f, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Telegnome")
    if TG.db.settings.dnd then GameTooltip:AddLine("Do not disturb is on", 1, 0.55, 0.3) end
    local s = TG.db.settings
    if s.business then
        local left = TG.Business:MinutesLeft()
        GameTooltip:AddLine(s.businessPaused and "Open for business: paused while LFM collects"
            or ("Open for business: " .. (left and (left .. " min left") or "until you stop it")), 1, 0.82, 0)
    end
    if TG.Requests and TG.Requests:Collecting() then
        GameTooltip:AddLine(s.recruiting and "LFM: collecting (Collect now)"
            or "LFM: collecting, you're listed in the group finder", 0.4, 0.9, 0.4)
    end
    local unread = {}
    for key, th in pairs(TG.db.threads) do
        if (th.unread or 0) > 0 and TG.Channels.Counts(th) then unread[#unread + 1] = { key = key, th = th } end
    end
    table.sort(unread, function(a, b) return (a.th.order or 0) > (b.th.order or 0) end)
    if #unread == 0 then
        GameTooltip:AddLine("No unread messages", 0.7, 0.7, 0.7)
    end
    for i = 1, math.min(#unread, 8) do
        local name, color = TG:ThreadDisplay(unread[i].key)
        GameTooltip:AddDoubleLine(name, unread[i].th.unread, color[1], color[2], color[3], 1, 0.4, 0.4)
    end
    if #unread > 8 then GameTooltip:AddLine("...and " .. (#unread - 8) .. " more", 0.7, 0.7, 0.7) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: open", 1, 1, 1)
    GameTooltip:AddLine("Right-click: mark all as read", 1, 1, 1)
    GameTooltip:AddLine("Ctrl-click: do not disturb on / off", 1, 1, 1)
    GameTooltip:AddLine("Shift-drag: move", 1, 1, 1)
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Animation
---------------------------------------------------------------------------

function T:AnimateTo(w, h, after)
    local f = self.frame
    self.fromW, self.fromH = f:GetWidth(), f:GetHeight()
    self.toW, self.toH = w, h
    self.animT = 0
    self.animating = true
    self.afterAnim = after
end

function T:OnUpdate(elapsed)
    local f = self.frame
    if self.animating then
        self.animT = math.min(1, self.animT + elapsed / ANIM_TIME)
        local e = 1 - (1 - self.animT) ^ 2
        f:SetSize(self.fromW + (self.toW - self.fromW) * e, self.fromH + (self.toH - self.fromH) * e)
        if self.animT >= 1 then
            self.animating = false
            local after = self.afterAnim
            self.afterAnim = nil
            if after then after() end
        end
    end
    if self.expanded then
        if f:IsMouseOver() then
            self.remaining = math.max(self.remaining, 2)
        else
            self.remaining = self.remaining - elapsed
            if self.remaining <= 0 then self:Collapse() end
        end
    end
end

function T:Expand()
    self:Create()
    local f = self.frame
    self.expanded = true
    self.remaining = SHOW_TIME
    self.pill:Hide()
    self.full:Show()
    self.fullSpin:Play()
    f:Show()
    self:AnimateTo(FULL_W, FULL_H)
end

function T:Collapse()
    if not self.frame or not self.expanded then return end
    self.expanded = false
    self.counts = {}
    self.action, self.notice = nil, nil
    -- something was waiting its turn: show that next
    if TG.db.settings.dnd then self.waiting = {} end
    local nextUp = table.remove(self.waiting, 1)
    while nextUp and GetTime() - nextUp.at > T.KEEP do nextUp = table.remove(self.waiting, 1) end
    if nextUp then
        self:ShowNotice(nextUp)
        return
    end
    self.full:Hide()
    self.fullSpin:Stop()
    local keep = self:ShouldShowPill()
    self:AnimateTo(self.pillW or PILL_W, PILL_H, function()
        if keep then T.pill:Show() else T.frame:Hide() end
        T:Update()
    end)
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------

function T:ShouldShowPill()
    local s = TG.db.settings
    if not s.counter then return false end
    if s.business then return true end -- the coin shows you're open for business
    if TG.Requests and TG.Requests:Collecting() then return true end -- and the eye that requests are collected
    if s.counterHideEmpty and TG:TotalUnread() == 0 then return false end
    return true
end

function T:Update()
    if not TG.db then return end
    if not self.frame then
        if not self:ShouldShowPill() then return end
        self:Create()
    end
    local n = TG:TotalUnread()
    local pill = self.pill
    pill.count:SetText(n > 99 and "99+" or tostring(n))
    if n > 0 then
        pill.count:SetTextColor(S.GOLD[1], S.GOLD[2], S.GOLD[3])
        pill.cog:SetDesaturated(false)
    else
        pill.count:SetTextColor(0.5, 0.5, 0.5)
        pill.cog:SetDesaturated(true)
    end
    -- open for business: the coin, the minutes left (none when it's until you stop it), grey while paused
    local s = TG.db.settings
    local w = PILL_W
    local collecting = TG.Requests and TG.Requests:Collecting()
    pill.eye:SetShown(collecting and true or false)
    pill.coin:ClearAllPoints()
    if collecting then
        pill.coin:SetPoint("LEFT", pill.eye, "RIGHT", 4, 0)
        w = w + 20
    else
        pill.coin:SetPoint("LEFT", pill, "LEFT", PILL_W - 6, 0)
    end
    if s.business then
        local left = TG.Business:MinutesLeft()
        pill.coin:Show()
        pill.coin:SetDesaturated(s.businessPaused and true or false)
        pill.timer:SetShown(left ~= nil and not s.businessPaused)
        if left then pill.timer:SetText(left .. "m") end
        w = w + 16 + ((left and not s.businessPaused) and (S.Num(pill.timer:GetStringWidth(), 20) + 4) or 0)
    else
        pill.coin:Hide()
        pill.timer:Hide()
    end
    self.pillW = w
    if TG.db.settings.dnd then -- red cog = do not disturb
        pill.cog:SetVertexColor(0.95, 0.4, 0.3)
    else
        pill.cog:SetVertexColor(S.BRASS[1], S.BRASS[2], S.BRASS[3])
    end
    if not self.expanded and not self.animating then
        if self:ShouldShowPill() then
            self.frame:SetSize(w, PILL_H)
            pill:Show()
            self.frame:Show()
        else
            self.frame:Hide()
        end
    end
end

function T:Show(titleText, bodyText)
    self:Create()
    self.full.title:SetText(titleText)
    self.full.text:SetText(bodyText or "")
    self:Expand()
end

-- The labels after the name for a whisper collected in the Lobby, with the same symbols as on the widget.
local EYE = "|TInterface\\LFGFrame\\LFG-Eye:16:16:0:0:512:256:0:64:0:64|t"
local COIN = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12|t"
T.LOBBY_LABEL = {
    requests = "  |cff888888·|r |cffffd100LFM|r " .. EYE,
    business = "  |cff888888·|r |cffffd100Business|r " .. COIN,
}

local function classColor(cls)
    local c = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
    return c and { c.r, c.g, c.b } or nil
end

-- force: an alert word matched, so it pops up even for a channel without the Pop-up tick.
-- cls: the sender's class in a channel or group chat, for the name in front of the message.
-- Names are in their class colour when it's known; in Lobby > LFM the class icon comes first.
function T:OnIncoming(key, text, from, force, cls)
    local s = TG.db.settings
    if s.dnd or not s.notify or not (force or TG:PassesNotifyFilter(key)) then return end
    text = TG.ExpandIcons(text or "")
    if from then
        local c = classColor(cls)
        text = (c and ("|cff%s%s|r"):format(UI.hex(c), from) or from) .. ": " .. text
    end
    -- a pop-up you can answer ("wants an invite", "Click to follow Party chat") comes back after the message
    if self.expanded and self.notice and self.notice.action then table.insert(self.waiting, 1, self.notice) end
    if not self.expanded then self.counts = {} end
    self.counts[key] = (self.counts[key] or 0) + 1 -- per conversation: "(3 new)" is about the name in front of it
    self.key = key
    self.action, self.notice = nil, nil
    local name, color = TG:ThreadDisplay(key)
    local icon, label = "", ""
    local th = TG.db.threads[key]
    if th and (th.kind == "WHISPER" or th.kind == "BN") then
        local who = TG:ClassOf(key, th)
        color = classColor(who) or color
        if th.req and not th.biz then
            local tex = S.ClassIconText(who, 14)
            if tex then icon = tex .. " " end
        end
        if th.req then label = self.LOBBY_LABEL[th.biz and "business" or "requests"] end
    end
    local n = self.counts[key]
    local more = n > 1 and ("  |cff888888(" .. n .. " new)|r") or ""
    self:Show(("%s|cff%s%s|r%s%s"):format(icon, UI.hex(color), name, label, more), text)
end

-- A pop-up that isn't a message. Clicking it runs `action`. When another one is showing they take turns, so
-- "You have new mail" doesn't wipe out "Click to follow Party chat" right after a loading screen.
T.KEEP = 60 -- seconds: one that has waited longer than this is dropped
function T:Notice(title, body, action)
    local s = TG.db.settings
    if s.dnd or not s.notify then return false end
    local n = { title = title, body = body, action = action, at = GetTime() }
    if self.expanded and self.notice then
        if self.notice.title == title and self.notice.body == body then
            self:ShowNotice(n) -- the same again: just start its time over
        else
            self.waiting[#self.waiting + 1] = n
        end
        return true
    end
    self:ShowNotice(n)
    return true
end

function T:ShowNotice(n)
    self.key = nil
    self.counts = {}
    self.notice, self.action = n, n.action
    self:Show(n.title, n.body)
end

function T:Preview()
    self.key, self.action, self.notice = nil, nil, nil
    self.counts = {}
    self:Show("Telegnome", "This is how new messages will appear. Click to open, right-click to mark all as read.")
end

function T:ResetPosition()
    TG.db.toastPos = nil
    self:ApplyAnchor()
end
