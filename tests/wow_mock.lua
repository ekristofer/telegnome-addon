-- A small stand-in for the WoW client, enough to load Telegnome and drive it from tests.
-- Widgets accept any method: setters are recorded, Create* returns a new widget, Is* returns false,
-- unknown Get* return a widget (so chained calls work). Size, text, shown state, points, scripts and
-- checked state are kept. Events go through Mock.Fire, timers through Mock.Flush.

Mock = { frames = {}, timers = {}, prints = {}, sent = {}, invited = {}, sounds = {} }

---------------------------------------------------------------------------
-- Clock
---------------------------------------------------------------------------
Mock.now = 1000           -- GetTime()
Mock.epoch = 1796000000   -- time()
GetTime = function() return Mock.now end
time = function(t) if t then return os.time(t) end return Mock.epoch end
date = os.date
GetServerTime = function() return Mock.epoch end

function Mock.Advance(sec)
    Mock.now = Mock.now + sec
    Mock.epoch = Mock.epoch + math.floor(sec)
end

---------------------------------------------------------------------------
-- Timers: queued, run by Mock.Flush(seconds) in due order (new timers included)
---------------------------------------------------------------------------
local timerSeq = 0
local function addTimer(delay, fn, ticker)
    timerSeq = timerSeq + 1
    local t = { due = Mock.now + (delay or 0), fn = fn, seq = timerSeq, ticker = ticker, delay = delay }
    Mock.timers[#Mock.timers + 1] = t
    return t
end

C_Timer = {
    After = function(delay, fn) addTimer(delay, fn) end,
    NewTimer = function(delay, fn)
        local t = addTimer(delay, function() end)
        local h = { Cancel = function() t.cancelled = true end, IsCancelled = function() return t.cancelled end }
        t.fn = function() fn(h) end
        return h
    end,
    NewTicker = function(delay, fn, iterations)
        local h
        local t = addTimer(delay, nil, { left = iterations })
        h = { Cancel = function() t.cancelled = true end, IsCancelled = function() return t.cancelled end }
        t.fn = function() fn(h) end
        return h
    end,
}

-- Runs every timer due within `seconds` from now (default 0: only those due now), advancing the clock.
function Mock.Flush(seconds)
    local limit = Mock.now + (seconds or 0)
    local guard = 0
    while true do
        guard = guard + 1
        if guard > 5000 then error("Mock.Flush: too many timers (a loop?)") end
        local best, bi
        for i, t in ipairs(Mock.timers) do
            if not t.cancelled and t.due <= limit and (not best or t.due < best.due or (t.due == best.due and t.seq < best.seq)) then
                best, bi = t, i
            end
        end
        if not best then break end
        table.remove(Mock.timers, bi)
        if best.due > Mock.now then
            Mock.epoch = Mock.epoch + math.floor(best.due - Mock.now)
            Mock.now = best.due
        end
        if best.ticker then
            local left = best.ticker.left
            if left == nil or left > 1 then
                local again = addTimer(best.delay, best.fn, { left = left and left - 1 })
                again.handleOf = best
                -- keep the same handle cancelling the repeat
                local orig = best
                again.cancelledRef = orig
            end
        end
        if not (best.cancelledRef and best.cancelledRef.cancelled) then best.fn() end
    end
    if Mock.now < limit then
        Mock.epoch = Mock.epoch + math.floor(limit - Mock.now)
        Mock.now = limit
    end
end

function Mock.ClearTimers() Mock.timers = {} end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
-- A widget keeps its state in w._m, so the addon's own fields (row.text, b.label...) never collide.
-- Unknown keys: names that look like methods (SetX, GetX, IsX, CreateX...) give a method; anything
-- else is nil, as on a real frame.
local Widget = {}
local WidgetMT

local function plainLen(text)
    if type(text) ~= "string" then return 0 end
    local s = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "XX"):gsub("|H.-|h(.-)|h", "%1")
    return #s
end

function Widget.new(otype, name, parent)
    local w = { __mock = true, _m = {
        otype = otype or "Frame", name = name, parent = parent,
        shown = true, w = 100, h = 20, scale = 1, alpha = 1, level = 1, enabled = true,
        points = {}, scripts = {}, events = {}, calls = {}, text = nil, checked = false, children = {}, subs = {},
    } }
    setmetatable(w, WidgetMT)
    if type(parent) == "table" and parent._m then parent._m.children[#parent._m.children + 1] = w end
    if name then _G[name] = w end
    Mock.frames[#Mock.frames + 1] = w
    return w
end

local M = {}
function M:Show() local m = self._m; local was = m.shown; m.shown = true; if not was and m.scripts.OnShow then m.scripts.OnShow(self) end end
function M:Hide() local m = self._m; local was = m.shown; m.shown = false; if was and m.scripts.OnHide then m.scripts.OnHide(self) end end
function M:SetShown(v) if v then self:Show() else self:Hide() end end
function M:IsShown() return self._m.shown end
function M:IsVisible()
    local w = self
    while type(w) == "table" and w._m do
        if not w._m.shown then return false end
        w = w._m.parent
    end
    return true
end
function M:SetText(t) self._m.text = t end
function M:SetFormattedText(fmt, ...) self._m.text = fmt:format(...) end
function M:GetText() return self._m.text end
function M:GetStringWidth() return plainLen(self._m.text) * 6 end
function M:GetUnboundedStringWidth() return plainLen(self._m.text) * 6 end
function M:GetWrappedWidth() return plainLen(self._m.text) * 6 end
function M:GetStringHeight() return 12 end
function M:SetWidth(v) self._m.w = v end
function M:SetHeight(v) self._m.h = v end
function M:SetSize(a, b) self._m.w, self._m.h = a, b end
function M:GetWidth() return self._m.w end
function M:GetHeight() return self._m.h end
function M:GetSize() return self._m.w, self._m.h end
function M:SetScale(v) self._m.scale = v end
function M:GetScale() return self._m.scale end
function M:GetEffectiveScale() return self._m.scale end
function M:SetAlpha(v) self._m.alpha = v end
function M:GetAlpha() return self._m.alpha end
function M:SetFrameLevel(v) self._m.level = v end
function M:GetFrameLevel() return self._m.level end
function M:SetPoint(...) local p = self._m.points; p[#p + 1] = { ... } end
function M:ClearAllPoints() self._m.points = {} end
function M:GetNumPoints() return #self._m.points end
function M:GetPoint(i)
    local p = self._m.points[i or 1]
    if p then return p[1], p[2], p[3], p[4] or 0, p[5] or 0 end
    return "CENTER", nil, "CENTER", 0, 0
end
function M:GetCenter() return 500, 400 end
function M:GetLeft() return 100 end
function M:GetBottom() return 400 end
function M:GetTop() return 400 + (tonumber(self._m.h) or 0) end
function M:GetRight() return 100 + (tonumber(self._m.w) or 0) end
function M:GetRect() return 100, 400, self._m.w, self._m.h end
function M:GetParent() return self._m.parent end
function M:SetParent(p) self._m.parent = p end
function M:GetName() return self._m.name end
function M:GetObjectType() return self._m.otype end
function M:IsObjectType(t) return self._m.otype == t end
function M:SetScript(ev, fn) self._m.scripts[ev] = fn end
function M:GetScript(ev) return self._m.scripts[ev] end
function M:HookScript(ev, fn)
    local old = self._m.scripts[ev]
    self._m.scripts[ev] = function(...) if old then old(...) end fn(...) end
end
function M:HasScript() return true end
function M:RegisterEvent(ev) self._m.events[ev] = true end
function M:RegisterUnitEvent(ev) self._m.events[ev] = true end
function M:UnregisterEvent(ev) self._m.events[ev] = nil end
function M:UnregisterAllEvents() self._m.events = {} end
function M:IsEventRegistered(ev) return self._m.events[ev] or false end
function M:SetChecked(v) self._m.checked = v and true or false end
function M:GetChecked() return self._m.checked end
function M:SetEnabled(v) self._m.enabled = v and true or false end
function M:Enable() self._m.enabled = true end
function M:Disable() self._m.enabled = false end
function M:IsEnabled() return self._m.enabled end
function M:GetFont() return "Fonts\\FRIZQT__.TTF", self._m.fontSize or 12, "" end
function M:SetFont(_, size) self._m.fontSize = size; return true end
function M:GetTextColor() return 1, 1, 1, 1 end
function M:GetVertexColor() return 1, 1, 1, 1 end
function M:GetChildren() return unpack(self._m.children) end
function M:GetRegions() return end
function M:IsMouseOver() return false end
function M:IsMouseEnabled() return true end
function M:HasFocus() return self._m.focus or false end
function M:SetFocus() self._m.focus = true end
function M:ClearFocus() self._m.focus = false end
function M:GetFontString() self._m.fs = self._m.fs or Widget.new("FontString", nil, self); return self._m.fs end
function M:SetFontString(fs) self._m.fs = fs end
function M:Click(button) local f = self._m.scripts.OnClick if f then f(self, button or "LeftButton") end end
function M:GetMinMaxValues() return 0, 100 end
function M:SetValue(v) self._m.value = v end
function M:GetValue() return self._m.value or 0 end
function M:IsPlaying() return false end
function M:IsDragging() return false end
function M:GetCursorPosition() return 0 end
function M:GetTexture() return self._m.texture end
function M:SetTexture(t) self._m.texture = t end
function M:GetDrawLayer() return "ARTWORK", 0 end
function M:GetFontObject() return GameFontNormal end
function M:GetTexCoord() return 0, 1, 0, 1 end
function M:GetNumLines() return 1 end
function M:GetLineHeight() return 12 end
function M:GetNumLetters() return #(self._m.text or "") end
function M:GetVerticalScroll() return self._m.scroll or 0 end
function M:SetVerticalScroll(v) self._m.scroll = v end
function M:GetVerticalScrollRange() return 0 end
function M:GetID() return self._m.id or 0 end
function M:SetID(v) self._m.id = v end
function M:GetNumChildren() return #self._m.children end
function M:GetNumRegions() return 0 end
function M:GetMaxLetters() return 255 end
function M:GetSpacing() return 0 end
function M:GetJustifyH() return "LEFT" end

local VERBS = { "Set", "Get", "Is", "Can", "Has", "Create", "Enable", "Disable", "Register", "Unregister", "Clear",
    "Start", "Stop", "Hook", "Lock", "Unlock", "Raise", "Lower", "Play", "Add", "Insert", "Highlight", "Scroll",
    "Adjust", "Apply", "Cancel", "Reset", "Pause", "Restart", "Finish", "Remove", "Show", "Hide", "Update", "Refresh",
    "Toggle", "Release", "Acquire", "Init", "Flash", "Stop", "Lock", "Cursor", "Save", "Load", "Attach", "Detach" }
local function isMethodName(k)
    for _, v in ipairs(VERBS) do if k:sub(1, #v) == v and k:sub(#v + 1, #v + 1):match("[%u%d]?") then return true end end
    return false
end

WidgetMT = {
    __index = function(w, k)
        local m = M[k]
        if m then return m end
        if type(k) ~= "string" or not k:match("^%u") or not isMethodName(k) then return nil end
        if k:find("^Create") then
            local otype = k:gsub("^Create", "")
            return function(self, name) return Widget.new(otype, type(name) == "string" and name or nil, self) end
        end
        if k:find("^Is") or k:find("^Can") or k:find("^Has") then return function() return false end end
        if k:find("^Get") then
            return function(self)
                local subs = self._m.subs
                subs[k] = subs[k] or Widget.new("Region", nil, self)
                return subs[k]
            end
        end
        return function(self, ...) if type(self) == "table" and self._m then self._m.calls[k] = { ... } end end
    end,
}
Mock.Widget = Widget
Mock.W = function(w) return w._m end -- a widget's mock state (text, shown, points, scripts...)


CreateFrame = function(otype, name, parent) return Widget.new(otype, name, parent) end
UIParent = Widget.new("Frame", "UIParent")
UIParent._m.w, UIParent._m.h = 1920, 1080
WorldFrame = Widget.new("Frame", "WorldFrame")
Minimap = Widget.new("Frame", "Minimap")
GameTooltip = Widget.new("GameTooltip", "GameTooltip")
Mock.tooltip = {}
function GameTooltip:AddLine(t) Mock.tooltip[#Mock.tooltip + 1] = t end
function GameTooltip:ClearLines() Mock.tooltip = {} end
function GameTooltip:SetOwner() Mock.tooltip = {} end
DEFAULT_CHAT_FRAME = Widget.new("Frame", "ChatFrame1")
function DEFAULT_CHAT_FRAME:AddMessage(t) Mock.prints[#Mock.prints + 1] = t end
NUM_CHAT_WINDOWS = 1
for _, n in ipairs({ "GameFontNormal", "GameFontHighlight", "GameFontHighlightSmall", "GameFontNormalSmall",
    "GameFontNormalLarge", "GameFontDisable", "GameFontDisableSmall", "GameFontNormalHuge", "ChatFontNormal",
    "GameFontHighlightLarge", "GameFontWhite", "SystemFont_Shadow_Med1", "NumberFontNormal" }) do
    _G[n] = Widget.new("Font", n)
end
CreateFont = function(name) return Widget.new("Font", name) end
UISpecialFrames = {}

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
-- Fires an event at every frame that registered it, in creation order.
function Mock.Fire(event, ...)
    for _, f in ipairs(Mock.frames) do
        local m = f._m
        if m.events[event] and m.scripts.OnEvent then m.scripts.OnEvent(f, event, ...) end
    end
end

---------------------------------------------------------------------------
-- Player, group, guild, friends
---------------------------------------------------------------------------
Mock.player = { name = "Tinker", realm = "", guid = "Player-1-0001", class = "MAGE", level = 60 }
Mock.group = { inGroup = false, inRaid = false, leader = true, members = {} }
Mock.guild = { inGuild = true, members = {} }
Mock.friends = {}        -- { name = "Pal", connected = true, className = "Priest" }
Mock.bnFriends = {}      -- { bnetAccountID=, accountName=, battleTag=, isFriend=true, games = { {...} } }
Mock.combat = false
Mock.instance = { inside = false, type = "none", name = nil }

UnitName = function(u)
    if u == "player" then return Mock.player.name, nil end
    return nil
end
UnitFullName = function(u) if u == "player" then return Mock.player.name, Mock.player.realm end end
GetUnitName = function(u) if u == "player" then return Mock.player.name end return nil end
UnitGUID = function(u) if u == "player" then return Mock.player.guid end return nil end
UnitClass = function(u) if u == "player" then return "Mage", Mock.player.class, 8 end return nil end
UnitLevel = function(u) if u == "player" then return Mock.player.level end return 0 end
UnitIsUnit = function(a, b) return a == b end
UnitExists = function(u) return u == "player" end
UnitInParty = function() return false end
UnitInRaid = function() return nil end
UnitIsGroupLeader = function() return Mock.group.leader end
UnitIsGroupAssistant = function() return false end
UnitAffectingCombat = function() return Mock.combat end
UnitFactionGroup = function() return "Alliance", "Alliance" end
InCombatLockdown = function() return Mock.combat end
IsInGroup = function() return Mock.group.inGroup end
IsInRaid = function() return Mock.group.inRaid end
GetNumGroupMembers = function() return #Mock.group.members end
GetNumSubgroupMembers = function() return math.max(0, #Mock.group.members - 1) end
GetRaidRosterInfo = function() return nil end
GetNormalizedRealmName = function() return "" end
GetRealmName = function() return "Forever" end
GetMaxPlayerLevel = function() return 60 end
IsInGuild = function() return Mock.guild.inGuild end
GetNumGuildMembers = function() return #Mock.guild.members, #Mock.guild.members end
GetGuildRosterInfo = function(i) local m = Mock.guild.members[i] if m then return m.name, "Member", 1, 60, m.class end end
IsGuildMember = function() return false end
GetGuildInfo = function() return "Gnome Works" end
C_GuildInfo = { GuildRoster = function() end, CanViewOfficerNote = function() return true end }
GuildRoster = function() end
IsInInstance = function() return Mock.instance.inside, Mock.instance.type end
GetInstanceInfo = function() return Mock.instance.name end
IsShiftKeyDown = function() return false end
IsControlKeyDown = function() return false end
IsAltKeyDown = function() return false end
HasNewMail = function() return false end
GetLatestThreeSenders = function() return nil end
CanGuildInvite = function() return false end

C_FriendList = {
    GetNumFriends = function() return #Mock.friends end,
    GetNumOnlineFriends = function() local n = 0 for _, f in ipairs(Mock.friends) do if f.connected then n = n + 1 end end return n end,
    GetFriendInfoByIndex = function(i) return Mock.friends[i] end,
    GetFriendInfo = function(name) for _, f in ipairs(Mock.friends) do if f.name == name then return f end end end,
    IsFriend = function(guid) for _, f in ipairs(Mock.friends) do if f.guid == guid then return true end end return false end,
    AddFriend = function() end,
    SendWho = function(q) Mock.lastWho = q end,
    SetWhoToUi = function() end,
    GetNumWhoResults = function() return Mock.whoResults and #Mock.whoResults or 0 end,
    GetWhoInfo = function(i) return Mock.whoResults and Mock.whoResults[i] end,
    IsIgnored = function() return false end,
    AddIgnore = function() end,
}
BNGetNumFriends = function() return #Mock.bnFriends, #Mock.bnFriends end
BNFeaturesEnabledAndConnected = function() return true end
BNConnected = function() return true end
BNGetInfo = function() return 1, "Tinker#1234" end
BNSendWhisper = function(id, text) Mock.sent[#Mock.sent + 1] = { kind = "BN", to = id, text = text } end
BNInviteFriend = function(id) Mock.invited[#Mock.invited + 1] = { bn = id } end
C_BattleNet = {
    GetFriendAccountInfo = function(i) return Mock.bnFriends[i] end,
    GetAccountInfoByID = function(id) for _, f in ipairs(Mock.bnFriends) do if f.bnetAccountID == id then return f end end end,
    GetFriendNumGameAccounts = function(i) local f = Mock.bnFriends[i] return f and f.games and #f.games or 0 end,
    GetFriendGameAccountInfo = function(i, j) local f = Mock.bnFriends[i] return f and f.games and f.games[j] end,
    GetGameAccountInfoByID = function() return nil end,
}
C_PartyInfo = { InviteUnit = function(n) Mock.invited[#Mock.invited + 1] = { name = n } end, ConfirmInviteUnit = function() end }
InviteUnit = function(n) Mock.invited[#Mock.invited + 1] = { name = n } end
C_LFGList = {
    HasActiveEntryInfo = function() return Mock.listed or false end,
    GetActiveEntryInfo = function() return Mock.listed and {} or nil end,
    GetApplicants = function() return {} end,
}

---------------------------------------------------------------------------
-- Chat
---------------------------------------------------------------------------
Mock.channels = {}  -- { {id=1, name="General"}, ... }
SendChatMessage = function(text, ctype, lang, target)
    Mock.sent[#Mock.sent + 1] = { kind = ctype, to = target, text = text }
end
C_ChatInfo = {
    SendChatMessage = function(...) return SendChatMessage(...) end,
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function() end,
    GetChannelRosterInfo = function() return nil end,
    GetNumActiveChannels = function() return #Mock.channels end,
}
GetChannelList = function()
    local out = {}
    for _, c in ipairs(Mock.channels) do out[#out + 1] = c.id; out[#out + 1] = c.name; out[#out + 1] = false end
    return unpack(out)
end
GetChannelName = function(x)
    for _, c in ipairs(Mock.channels) do
        if c.id == x or (type(x) == "string" and c.name:lower() == x:lower()) then return c.id, c.name, 0 end
    end
    return 0, nil, 0
end
EnumerateServerChannels = function() return "General", "Trade", "LocalDefense", "LookingForGroup" end
JoinChannelByName = function(name) Mock.channels[#Mock.channels + 1] = { id = #Mock.channels + 1, name = name } return #Mock.channels end
JoinTemporaryChannel = JoinChannelByName
JoinPermanentChannel = JoinChannelByName
LeaveChannelByName = function(name)
    for i, c in ipairs(Mock.channels) do if c.name == name then table.remove(Mock.channels, i) break end end
end
ChatFrame_AddMessageEventFilter = function(ev, fn) Mock.filters = Mock.filters or {} Mock.filters[ev] = fn end
ChatFrame_RemoveMessageEventFilter = function() end
ChatFrame_OpenChat = function() end
ChatEdit_GetActiveWindow = function() return nil end
ChatEdit_DeactivateChat = function() end
ChatEdit_InsertLink = function() return false end
ChatFrameUtil = nil
ChatTypeInfo = setmetatable({}, { __index = function(t, k) local v = { r = 1, g = 1, b = 1 } rawset(t, k, v) return v end })
Ambiguate = function(name, how)
    if type(name) ~= "string" then return name end
    if how == "short" or how == "none" then return (name:gsub("%-.*$", "")) end
    return name
end
SetItemRef = function() end
GetCVar = function() return "0" end
GetCVarBool = function() return false end
SetCVar = function() end
issecretvalue = function() return false end
canaccessvalue = function() return true end

---------------------------------------------------------------------------
-- Misc API
---------------------------------------------------------------------------
hooksecurefunc = function(a, b, c)
    local tbl, name, fn = a, b, c
    if type(a) == "string" then tbl, name, fn = _G, a, b end
    local old = tbl[name]
    if type(old) == "function" then tbl[name] = function(...) local r = { old(...) } fn(...) return unpack(r) end end
end
PlaySound = function(id) Mock.sounds[#Mock.sounds + 1] = id end
PlaySoundFile = function(f) Mock.sounds[#Mock.sounds + 1] = f return true end
StopSound = function() end
SOUNDKIT = setmetatable({}, { __index = function() return 1 end })
RAID_CLASS_COLORS = {}
for _, c in ipairs({ "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID", "DEATHKNIGHT", "MONK", "DEMONHUNTER", "EVOKER" }) do
    RAID_CLASS_COLORS[c] = { r = 0.5, g = 0.5, b = 0.5, colorStr = "ff808080" }
end
RAID_CLASS_COLORS.MAGE = { r = 0.25, g = 0.78, b = 0.92, colorStr = "ff3fc7eb" }
RAID_CLASS_COLORS.PRIEST = { r = 1, g = 1, b = 1, colorStr = "ffffffff" }
CLASS_ICON_TCOORDS = setmetatable({}, { __index = function() return { 0, 0.25, 0, 0.25 } end })
LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue",
    PRIEST = "Priest", SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid" }
LOCALIZED_CLASS_NAMES_FEMALE = LOCALIZED_CLASS_NAMES_MALE
local CLASS_IDS = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "DEATHKNIGHT", "SHAMAN", "MAGE", "WARLOCK", "MONK", "DRUID" }
GetClassInfo = function(id) local f = CLASS_IDS[id] if f then return LOCALIZED_CLASS_NAMES_MALE[f] or f, f, id end end
C_CreatureInfo = { GetClassInfo = function(id) local f = CLASS_IDS[id] if f then return { className = f, classFile = f, classID = id } end end }
GetPlayerInfoByGUID = function() return nil end
C_AddOns = { GetAddOnMetadata = function(_, k) if k == "Version" then return Mock.version or "test" end end,
    IsAddOnLoaded = function() return false end }
GetAddOnMetadata = C_AddOns.GetAddOnMetadata
Enum = { ClubStreamType = { Guild = 1, Officer = 2 }, ClubType = { Guild = 2 } }
UNKNOWN = "Unknown"
UNKNOWNOBJECT = "Unknown"
UNKNOWNBEING = "Unknown"
StaticPopupDialogs = {}
Mock.popups = {}
StaticPopup_Show = function(which, a, b, data)
    Mock.popups[#Mock.popups + 1] = { which = which, a = a, b = b, data = data }
    local d = StaticPopupDialogs[which]
    local f = Widget.new("Frame", nil, UIParent)
    f.editBox = Widget.new("EditBox", nil, f)
    f.data = data
    Mock.popups[#Mock.popups].frame = f
    return f
end
StaticPopup_Hide = function() end
SlashCmdList = {}
BINDING_HEADER_TELEGNOME = nil
Settings = nil
InterfaceOptions_AddCategory = nil
MenuUtil = {
    CreateContextMenu = function(anchor, gen)
        local root = { items = {} }
        local function add(kind, text, fn)
            local item = { kind = kind, text = text, fn = fn, items = {} }
            item.CreateButton = function(self, t, f) return add_to(self, "button", t, f) end
            return item
        end
        function add_to(parent, kind, text, fn)
            local item = { kind = kind, text = text, fn = fn, items = {} }
            local mt = { __index = function(_, k)
                if k == "CreateButton" then return function(self, t, f) return add_to(self, "button", t, f) end end
                if k == "CreateTitle" then return function(self, t) return add_to(self, "title", t) end end
                if k == "CreateDivider" then return function(self) return add_to(self, "divider") end end
                if k == "CreateCheckbox" then return function(self, t, g, s) return add_to(self, "checkbox", t, s) end end
                if k == "CreateRadio" then return function(self, t, g, s) return add_to(self, "radio", t, s) end end
                return function() end
            end }
            setmetatable(item, mt)
            parent.items[#parent.items + 1] = item
            return item
        end
        _G.add_to = add_to
        setmetatable(root, { __index = function(_, k)
            if k == "CreateButton" then return function(self, t, f) return add_to(self, "button", t, f) end end
            if k == "CreateTitle" then return function(self, t) return add_to(self, "title", t) end end
            if k == "CreateDivider" then return function(self) return add_to(self, "divider") end end
            if k == "CreateCheckbox" then return function(self, t, g, s) return add_to(self, "checkbox", t, s) end end
            if k == "CreateRadio" then return function(self, t, g, s) return add_to(self, "radio", t, s) end end
            return function() end
        end })
        gen(anchor, root)
        Mock.lastMenu = root
        return root
    end,
}
-- The texts of the last context menu's items, in order (dividers as "-").
function Mock.MenuTexts(menu)
    local out = {}
    for _, it in ipairs((menu or Mock.lastMenu or { items = {} }).items) do
        out[#out + 1] = it.kind == "divider" and "-" or tostring(it.text)
    end
    return out
end
function Mock.MenuItem(pattern, menu)
    for _, it in ipairs((menu or Mock.lastMenu or { items = {} }).items) do
        if type(it.text) == "string" and it.text:find(pattern) then return it end
    end
end

C_Club = nil -- tests set their own
CopyTable = function(t)
    local o = {}
    for k, v in pairs(t) do o[k] = type(v) == "table" and CopyTable(v) or v end
    return o
end
tContains = function(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
strsplit = function(sep, s, n)
    local out = {}
    for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end
    return unpack(out)
end
strlower, strupper, strlen, strsub, strfind, strmatch, format = string.lower, string.upper, string.len, string.sub, string.find, string.match, string.format
tinsert, tremove = table.insert, table.remove
unpack = unpack or table.unpack
floor, ceil, abs, max, min = math.floor, math.ceil, math.abs, math.max, math.min
utf8 = utf8
Mixin = function(o, ...) for _, m in ipairs({ ... }) do for k, v in pairs(m) do o[k] = v end end return o end
BackdropTemplateMixin = {}
GetCursorPosition = function() return 0, 0 end
GetScreenWidth = function() return 1920 end
GetScreenHeight = function() return 1080 end
debugstack = function() return "" end
geterrorhandler = function() return function(e) error(e) end end
securecall = function(fn, ...) return fn(...) end
C_Map = { GetBestMapForUnit = function() return nil end }
GetZoneText = function() return "Stormwind City" end
GetRealZoneText = GetZoneText
GetSubZoneText = function() return "" end
GetLocale = function() return "enUS" end
C_Texture = nil

-- print goes to Mock.prints (chat lines), not the terminal
print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
    Mock.prints[#Mock.prints + 1] = table.concat(t, " ")
end
