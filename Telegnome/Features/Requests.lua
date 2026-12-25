-- Telegnome: Requests. While you (or your group) are listed in the group finder, whispers
-- from people you don't know are collected in their own tab, with class, level and an
-- Invite button, instead of piling up under Direct messages.

local _, ns = ...
local TG = ns.TG
local S = TG.Style
local UI = TG.UI
local R = { rows = {}, offset = 0 }
TG.Requests = R

local ROW_H = 54     -- a request card
local PITCH = 60     -- from one card to the next

---------------------------------------------------------------------------
-- When is it collecting?
---------------------------------------------------------------------------

-- Listed in the group finder (premade groups)?
function R:IsListed()
    if not (C_LFGList and C_LFGList.HasActiveEntryInfo) then return false end
    local ok, listed = pcall(C_LFGList.HasActiveEntryInfo)
    return ok and listed and true or false
end

-- Your listing to look after: listed, and alone or leading the group.
function R:IsHosting()
    if not TG.db.settings.requestsTab or not self:IsListed() then return false end
    if IsInGroup and IsInGroup() and UnitIsGroupLeader and not UnitIsGroupLeader("player") then return false end
    return true
end

-- Collecting: hosting with the tick in the Requests view on (the default), or /tg recruit.
function R:IsActive()
    local s = TG.db.settings
    return s.recruiting or (s.requestsCollect ~= false and self:IsHosting())
        or (TG.Business and TG.Business:IsOn()) or false
end

-- Which side of the Lobby tab is showing: "requests" (LFM: the group finder) or "business" (your ad).
-- It's remembered between sessions.
function R:View()
    local v = self.view or (TG.db and TG.db.queueView)
    if v == "business" then return "business" end
    return "requests"
end

function R:SetView(view)
    if view ~= "business" then view = "requests" end
    if self:View() ~= view then self.classFilter, self.offset = nil, 0 end
    self.view = view
    if TG.db then TG.db.queueView = view end
    if self:IsPanelShown() then self:Refresh() end
end

-- Both lists, for Mark all as read on the tab.
function R:AllKeys()
    local keys = self:Keys("requests")
    for _, k in ipairs(self:Keys("business")) do keys[#keys + 1] = k end
    return keys
end

-- The requests in one list (default: the one on screen).
function R:Keys(view)
    local wantBiz = (view or self:View()) == "business"
    local threads, keys = TG.db.threads, {}
    for key, th in pairs(threads) do
        if th.req and (th.biz and true or false) == wantBiz then keys[#keys + 1] = key end
    end
    if TG.db.settings.lobbySort == "recent" then
        table.sort(keys, function(a, b) return (threads[a].order or 0) > (threads[b].order or 0) end)
    else
        -- first come, first served: who whispered first is at the top
        table.sort(keys, function(a, b)
            local ta, tb = R.FirstTime(threads[a]), R.FirstTime(threads[b])
            if ta ~= tb then return ta < tb end
            return a < b
        end)
    end
    return keys
end

-- When the person first whispered (saved when the card is made; for older cards, their first message).
function R.FirstTime(th)
    if th.reqT then return th.reqT end
    for _, m in ipairs(th.msgs or {}) do
        if not m.sys and not m.out and m.t then return m.t end
    end
    return th.msgs and th.msgs[1] and th.msgs[1].t or 0
end

-- Collecting group requests right now: /tg recruit (Collect now), or listed with Collect whispers ticked.
function R:Collecting()
    local s = TG.db and TG.db.settings
    if not s then return false end
    return s.recruiting or (s.requestsTab and s.requestsCollect ~= false and self:IsHosting()) or false
end

-- Old LFM cards (1.3.0): no message for OLD_AFTER seconds and not in your group. When LFM starts collecting
-- (a new listing or Collect now) and there are some, you're asked whether to clear them.
R.OLD_AFTER = 15 * 60

function R.LastTime(th)
    for i = #(th.msgs or {}), 1, -1 do
        local m = th.msgs[i]
        if not m.sys and m.t then return m.t end
    end
    return R.FirstTime(th)
end

function R:OldKeys()
    local out, now = {}, time()
    for _, key in ipairs(self:Keys("requests")) do
        local th = TG.db.threads[key]
        if not th.joined and now - R.LastTime(th) >= R.OLD_AFTER then out[#out + 1] = key end
    end
    return out
end

function R:ClearOld()
    local keys = self:OldKeys()
    for _, key in ipairs(keys) do TG:ForgetContact(key) end
    self:Refresh()
    TG:RefreshUnread()
    return #keys
end

function R:OfferClearOld()
    local n = #self:OldKeys()
    if n == 0 then return false end
    if not StaticPopupDialogs.TELEGNOME_CLEAR_OLD then
        StaticPopupDialogs.TELEGNOME_CLEAR_OLD = {
            text = "LFM is collecting. Clear the %s old card(s) from before?\n\nOld means no message in the last "
                .. "15 minutes. People in your group stay, and the conversations are closed.",
            button1 = "Clear old",
            button2 = "Keep",
            OnAccept = function() R:ClearOld() end,
            timeout = 0, whileDead = true, hideOnEscape = true,
        }
    end
    StaticPopup_Show("TELEGNOME_CLEAR_OLD", n)
    return true
end

-- Collect now / /tg recruit. Started last, so it pauses Open for business until it stops.
function R:SetRecruiting(on)
    local s = TG.db.settings
    on = on and true or false
    if (s.recruiting and true or false) == on then return end
    s.recruiting = on
    s.recruitPausedByBiz = nil
    TG:Print("Collect now (Lobby > LFM): collecting strangers' whispers at any time, listed or not: " .. (on and "on" or "off"))
    TG.Business:SyncPause()
    TG:RefreshUnread()
    if UI.frame then UI:UpdateTabs() end
    self:Refresh()
    if on and not self:IsHosting() then self:OfferClearOld() end -- already listed: asked when the listing began
end

-- The Requests tab: always, unless hidden in Settings - then while listed, collecting, or with requests on it.
function R:TabVisible()
    if not TG.db then return false end
    if TG.db.settings.showRequestsTab ~= false then return true end
    if TG.db.settings.recruiting or self:IsHosting() then return true end
    for _, th in pairs(TG.db.threads) do
        if th.req and not th.biz then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Level: from the whisper itself, from a group finder application, or /who
---------------------------------------------------------------------------

-- Words that say a nearby number is a character level ("70 mage", "prot 80").
local HINTS = {}
-- WoW Forever has the classic classes: warrior, paladin, hunter, rogue, priest, shaman, mage, warlock, druid.
for word in ([[warrior war warr paladin pala pally hunter hunt rogue priest shaman sham shammy
    mage warlock lock druid dudu tank healer heal heals dps holy prot ret fury arms frost fire
    arcane resto balance boomkin feral shadow disc bm mm surv ele enh enhance aff affli destro demo
    bear cat assa sub combat]]):gmatch("%a+") do
    HINTS[word] = true
end
-- ...and words that say it is something else ("480 ilvl", "2900 io").
local NOT_LEVEL = { ilvl = true, ilevel = true, io = true, gs = true, k = true, rio = true, score = true,
    cr = true, rating = true, g = true, gold = true, min = true, mins = true, sec = true, hp = true }

local function maxLevel()
    local m = GetMaxPlayerLevel and GetMaxPlayerLevel()
    return (type(m) == "number" and m > 0) and m or 60
end

-- "lvl 70", "level 45 priest", "70 mage here", "mage 70" -> the level, or nil.
function R.ParseLevel(text)
    if type(text) ~= "string" then return nil end
    local lower = " " .. text:lower() .. " "
    local cap = maxLevel()
    local function valid(n)
        n = tonumber(n)
        return n and n >= 1 and n <= cap and n or nil
    end
    for _, pat in ipairs({ "%f[%a]le?ve?l%s*[:%.]?%s*(%d+)", "%f[%a]lv%.?%s*(%d+)", "(%d+)%s*le?ve?l%f[%A]", "(%d+)%s*lv%f[%A]" }) do
        local n = valid(lower:match(pat))
        if n then return n end
    end
    for pos, num, after in lower:gmatch("()(%d+)()") do
        local prev, nxt = lower:sub(pos - 1, pos - 1), lower:sub(after, after)
        local decimal = nxt == "." and lower:sub(after + 1, after + 1):find("%d")
        if not prev:find("[%d%.%+,/:]") and not nxt:find("[%dk%%/:]") and not decimal then
            local before = lower:sub(1, pos - 1):match("(%a+)[%s,:%-%(]*$")
            local behind = lower:sub(after):match("^[%s,%)]*(%a+)")
            if not (behind and NOT_LEVEL[behind]) and ((before and HINTS[before]) or (behind and HINTS[behind])) then
                local n = valid(num)
                if n then return n end
            end
        end
    end
    return nil
end

local ROLE_NAMES = { TANK = "Tank", HEALER = "Healer", DAMAGER = "Damage" }

-- The classes, in the order they're shown above the requests (WoW Forever has the classic ones).
R.CLASSES = { "WARRIOR", "PALADIN", "PRIEST", "SHAMAN", "DRUID", "ROGUE", "MAGE", "HUNTER", "WARLOCK" }

-- The class from the first whisper (or from Check), or "UNKNOWN".
function R.ClassOf(th)
    local c = th and th.class
    return (type(c) == "string" and c ~= "") and c or "UNKNOWN"
end

-- People who applied through the group finder come with level, class, role and item level.
function R:ScanApplicants()
    if not (C_LFGList and C_LFGList.GetApplicants and C_LFGList.GetApplicantInfo and C_LFGList.GetApplicantMemberInfo) then
        return
    end
    if self.scanning or not self:IsListed() then return end
    -- Applications are for the group leader (and raid assistants); ordinary members have none to read.
    if IsInGroup and IsInGroup() and UnitIsGroupLeader and not UnitIsGroupLeader("player")
        and not (UnitIsGroupAssistant and UnitIsGroupAssistant("player")) then
        return
    end
    self.scanning = true
    local okScan, err = pcall(self.DoScanApplicants, self)
    self.scanning = false
    if not okScan then TG:Debug("Applicant scan failed: " .. tostring(err)) end
end

function R:DoScanApplicants()
    local ok, ids = pcall(C_LFGList.GetApplicants)
    if not ok or type(ids) ~= "table" then return end
    local changed = false
    for _, id in ipairs(ids) do
        local okInfo, info = pcall(C_LFGList.GetApplicantInfo, id)
        local members = okInfo and type(info) == "table" and info.numMembers or 0
        for i = 1, members do
            local okM, name, class, _, level, ilvl, _, _, _, _, role = pcall(C_LFGList.GetApplicantMemberInfo, id, i)
            if okM and type(name) == "table" then -- newer clients hand back one table
                local m = name
                name, class, level, ilvl, role = m.name, m.class or m.classFilename, m.level, m.itemLevel, m.assignedRole
            end
            if okM and type(name) == "string" and not TG.isSecret(name) then
                local full = TG.FullName(name)
                local th = full and TG.db.threads[TG.WhisperKey(full)]
                if th then
                    if type(level) == "number" and level > 0 and th.level ~= level then th.level, changed = level, true end
                    if type(class) == "string" and class ~= "" and not th.class then th.class, changed = class, true end
                    if type(ilvl) == "number" and ilvl > 0 and th.ilvl ~= math.floor(ilvl) then
                        th.ilvl, changed = math.floor(ilvl), true
                    end
                    if ROLE_NAMES[role] and th.role ~= role then th.role, changed = role, true end
                    if not th.applied then th.applied, changed = true, true end
                end
            end
        end
    end
    if changed then self:Refresh() end
end

-- The game only answers /who every few seconds. It doesn't say exactly how long, so this is a safe wait.
local WHO_COOLDOWN = 5

-- The Check buttons count down until the next look-up is possible.
function R:UpdateLookupButtons()
    local left = (self.whoReady or 0) - GetTime()
    for _, row in ipairs(self.rows) do
        if row.key then
            if left > 0 then
                row.lookup:SetText(math.ceil(left) .. "s")
                row.lookup:SetEnabled(false)
            else
                row.lookup:SetText("/who")
                row.lookup:SetEnabled(true)
            end
        end
    end
    if left > 0 then
        self:UpdateStatus()
    elseif self.panel and self.cooling then
        self.cooling = false
        self.checkNote = nil
        self.panel:SetScript("OnUpdate", nil)
        self:UpdateStatus()
    end
end

function R:StartCooldown()
    self.whoReady = GetTime() + WHO_COOLDOWN
    if self.panel then
        self.cooling = true
        local acc = 0
        self.panel:SetScript("OnUpdate", function(_, elapsed)
            acc = acc + (elapsed or 0)
            if acc >= 0.2 then
                acc = 0
                R:UpdateLookupButtons()
            end
        end)
    end
    self:UpdateLookupButtons()
end

-- /who for one person (needs a click; the game limits how often it answers).
function R:LookUp(key)
    local th = TG.db.threads[key]
    if not th or th.kind ~= "WHISPER" then return end
    if TG.Demo and TG.Demo.on then return end
    if GetTime() < (self.whoReady or 0) then return end
    if not (C_FriendList and C_FriendList.SendWho) then
        TG:Print("This version of the game can't look players up.")
        return
    end
    local short = Ambiguate and Ambiguate(th.name, "short") or th.name
    local pending = { key = key, name = TG.Lower(short), t = GetTime() }
    self.who = pending
    -- Take the answer ourselves instead of opening the game's Who window.
    if C_FriendList.SetWhoToUi then pcall(C_FriendList.SetWhoToUi, true) end
    if FriendsFrame and FriendsFrame.UnregisterEvent then FriendsFrame:UnregisterEvent("WHO_LIST_UPDATE") end
    pcall(C_FriendList.SendWho, 'n-"' .. short .. '"')
    self.checkNote = ("Checking %s..."):format(short)
    self:StartCooldown()
    C_Timer.After(WHO_COOLDOWN, function()
        if R.who == pending then
            R:EndWho()
            R.checkNote = nil
            TG:Print(("Couldn't look up %s - the game didn't answer. Try again."):format(short))
        end
    end)
end

function R:EndWho()
    self.who = nil
    if FriendsFrame and FriendsFrame.RegisterEvent then FriendsFrame:RegisterEvent("WHO_LIST_UPDATE") end
    if C_FriendList and C_FriendList.SetWhoToUi then pcall(C_FriendList.SetWhoToUi, false) end
end

function R:OnWhoList()
    local w = self.who
    if not w then return end
    local th = TG.db.threads[w.key]
    local found = false
    local n = (C_FriendList.GetNumWhoResults and C_FriendList.GetNumWhoResults()) or 0
    for i = 1, n do
        local info = C_FriendList.GetWhoInfo(i)
        local name = info and info.fullName
        if th and type(name) == "string" and TG.Lower(Ambiguate and Ambiguate(name, "short") or name) == w.name then
            if type(info.level) == "number" and info.level > 0 then th.level = info.level end
            if type(info.filename) == "string" and info.filename ~= "" then th.class = info.filename end
            -- where they are, like shift-clicking a name in chat (kept with the time, since it changes)
            if type(info.area) == "string" and info.area ~= "" then
                th.area, th.areaT = info.area, time()
            end
            found = true
            self.checkNote = ("%s: %s%s."):format(Ambiguate and Ambiguate(th.name, "short") or th.name,
                R.Describe(th), th.area and (" - in " .. th.area) or "")
            break
        end
    end
    self:EndWho()
    UI:UpdateSubHeader(w.key)
    if th and not found then
        th.area, th.areaT = nil, nil -- offline: where they were no longer says anything
        local short = Ambiguate and Ambiguate(th.name, "short") or th.name
        self.checkNote = ("%s wasn't found - probably offline."):format(short)
        TG:Print(self.checkNote)
    end
    self:Refresh()
    if UI.frame and UI.frame:IsShown() then UI:RefreshList() end
end

---------------------------------------------------------------------------
-- Incoming whispers, invite, dismiss
---------------------------------------------------------------------------

-- Called for every incoming character whisper, before it is stored.
function R:OnWhisper(key, info, text)
    local th = TG.db.threads[key]
    if not (th and th.req) then
        if not self:IsActive() then return end
        th = TG:EnsureThread(key, info)
        if th.fav or TG:IsFriendly(th) then return end -- people you know stay in Direct messages
        th.req = true
        th.reqT = time()
        th.invited, th.joined = nil, nil
        -- an answer to your ad (not to a group listing): it gets the Open for business replies
        th.biz = (TG.Business and TG.Business:IsOn() and not self:IsHosting()) or nil
    end
    if not th.level then th.level = R.ParseLevel(text) end
    if not th.level or not th.class then self:ScanApplicants() end
end

function R:Invite(key)
    local th = TG.db.threads[key]
    if not th or th.kind ~= "WHISPER" then return end
    if not (TG.Demo and TG.Demo.on) and not th.fake then
        local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
        if not invite then
            TG:Print("This version of the game doesn't let addons send invites.")
            return
        end
        invite(TG.WhisperTarget(th.name))
    end
    th.invited = time()
    self:Refresh()
end

---------------------------------------------------------------------------
-- "inv": someone asks for an invite
---------------------------------------------------------------------------

-- Words that mean "invite me" when a short whisper is mostly about that.
local INV_WORDS = { inv = true, invite = true, invit = true, ["inv?"] = true, invy = true, invs = true }
local FILLER = { pls = true, plz = true, please = true, me = true, ["?"] = true, can = true, i = true, get = true,
    an = true, a = true, you = true, u = true, ty = true, thx = true, ["for"] = true, again = true, back = true,
    ["2"] = true, to = true, group = true, party = true, raid = true, now = true, sry = true, mate = true }

-- True for "inv", "inv pls", "invite me?", "can i get an inv" - but not "I invited you" or a long sentence.
function R.AsksForInvite(text)
    if type(text) ~= "string" or #text > 40 then return false end
    local found = false
    for raw in text:lower():gsub("[!%.,]", " "):gmatch("%S+") do
        local word = raw:gsub("%?$", "")
        if INV_WORDS[word] then found = true
        elseif not FILLER[word] and word ~= "" then return false end
    end
    return found
end

-- A pop-up that invites them when clicked, instead of the usual message pop-up. True when it showed.
-- Setting inviteAsk: "friends" (friends, guild and people you grouped with), "all" or "off".
-- Battle.net friend: the character they're playing in this game (the same WoW version as you), as a name to
-- invite, plus their game account id. nil when they're offline, in another game or another WoW version.
function R.BNCharacter(key, th)
    local bnID, acct = TG:LookupBN(key, th and th.battleTag)
    if not acct or not C_BattleNet then return nil end
    local games = {}
    -- every game they're logged in to (someone can be in the launcher, another game and WoW at once)
    if BNGetNumFriends and C_BattleNet.GetFriendNumGameAccounts and C_BattleNet.GetFriendGameAccountInfo then
        for i = 1, BNGetNumFriends() or 0 do
            local a = C_BattleNet.GetFriendAccountInfo and C_BattleNet.GetFriendAccountInfo(i)
            if a and a.bnetAccountID == (bnID or acct.bnetAccountID) then
                for j = 1, C_BattleNet.GetFriendNumGameAccounts(i) or 0 do
                    games[#games + 1] = C_BattleNet.GetFriendGameAccountInfo(i, j)
                end
                break
            end
        end
    end
    if #games == 0 and acct.gameAccountInfo then games[1] = acct.gameAccountInfo end
    local wow = BNET_CLIENT_WOW or "WoW"
    for _, g in ipairs(games) do
        local sameGame = g.clientProgram == wow
            and (not (WOW_PROJECT_ID and g.wowProjectID) or g.wowProjectID == WOW_PROJECT_ID)
            and g.isOnline ~= false and g.isInCurrentRegion ~= false
        local name = g.characterName
        if sameGame and type(name) == "string" and name ~= "" then
            local realm = type(g.realmName) == "string" and g.realmName:gsub("[%s%-]", "") or ""
            local mine = GetNormalizedRealmName and GetNormalizedRealmName() or ""
            if realm ~= "" and realm:lower() ~= (mine or ""):lower() then name = name .. "-" .. realm end
            return name, g.gameAccountID
        end
    end
    return nil
end

-- Who to invite for a conversation: a character whisper's name, or a Battle.net friend's character.
function R.InviteTarget(key, th)
    if not th then return nil end
    if th.kind == "WHISPER" then return TG.WhisperTarget(th.name) end
    if th.kind == "BN" then
        if th.demo or th.fake then return th.demoChar or th.name end
        return R.BNCharacter(key, th)
    end
    return nil
end

local function inGroupAlready(target)
    return UnitInParty and (UnitInParty(target) or (UnitInRaid and UnitInRaid(target))) and true or false
end

-- Sends the invite (by name; for a Battle.net friend the game's own Battle.net invite when that fails).
local function sendInvite(target, gameAccountID)
    local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if invite then
        local ok = pcall(invite, target)
        if ok then return true end
    end
    if gameAccountID and BNInviteFriend then return (pcall(BNInviteFriend, gameAccountID)) end
    return false
end
R.SendInvite = sendInvite

function R:MaybeOfferInvite(key, th, text)
    local who = TG.db.settings.inviteAsk or "friends"
    if who == "off" or not th or (th.kind ~= "WHISPER" and th.kind ~= "BN") or th.req or th.muted then return false end
    if not R.AsksForInvite(text) then return false end
    if who == "friends" and not TG:IsFriendly(th) then return false end
    -- you can only invite when you lead, or aren't in a group yet
    if IsInGroup and IsInGroup() and UnitIsGroupLeader and not UnitIsGroupLeader("player")
        and not (UnitIsGroupAssistant and UnitIsGroupAssistant("player")) then return false end
    -- a Battle.net friend in another game (or another WoW version) can't be invited: a normal pop-up instead
    local target, gameAccountID = R.InviteTarget(key, th)
    if not target then return false end
    if inGroupAlready(target) then return false end
    if not TG.Toast then return false end
    local name, color = TG:ThreadDisplay(key)
    return TG.Toast:Notice(("|cff%s%s|r wants an invite"):format(UI.hex(color), name),
        ("\"%s\"  Click to invite %s."):format(text, th.kind == "BN" and target or "them"), function()
            if (TG.Demo and TG.Demo.on) or th.fake then
                TG:Print("Demo: " .. name .. " would be invited now.")
            else
                sendInvite(target, gameAccountID)
            end
            th.invited = time()
        end) and true or false
end

---------------------------------------------------------------------------
-- Auto-invite: anyone who whispers your keyword is invited straight away, for a few minutes
---------------------------------------------------------------------------

R.AUTO_MINUTES = { 5, 10, 15, 30, 60 }

-- Running right now? (Only for this session: a /reload or logout stops it.)
function R:AutoOn()
    if not self.auto then return false end
    if time() >= self.auto.untilT then
        self:StopAuto("time")
        return false
    end
    return true
end

function R:AutoMinutesLeft()
    return self.auto and math.max(0, math.ceil((self.auto.untilT - time()) / 60)) or nil
end

-- "123", "123!" and "123 ?" match the keyword 123; "what's 123" doesn't.
function R.MatchesKeyword(text, word)
    if type(text) ~= "string" or type(word) ~= "string" then return false end
    local w = TG.Lower(word):gsub("^%s+", ""):gsub("%s+$", "")
    if w == "" then return false end
    local t = TG.Lower(text):gsub("^%s+", ""):gsub("[%s%?!%.]+$", "")
    return t == w
end

-- Room for one more? A party is full at 5, a raid at 40.
local function groupFull()
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if IsInRaid and IsInRaid() then return n >= 40 end
    return n >= 5
end

local function canInvite()
    if not (IsInGroup and IsInGroup()) then return true end
    if UnitIsGroupLeader and UnitIsGroupLeader("player") then return true end
    return UnitIsGroupAssistant and UnitIsGroupAssistant("player") or false
end

function R:StartAuto()
    local s = TG.db.settings
    local word = strtrim(s.autoInviteWord or "")
    if word == "" then
        TG:Print("Write the keyword first - the word people whisper you to get invited.")
        return
    end
    if not canInvite() then
        TG:Print("Only the group's leader or an assistant can invite.")
        return
    end
    local minutes = tonumber(s.autoInviteMinutes) or 5
    self.auto = { word = word, untilT = time() + minutes * 60, invited = {}, since = GetTime() }
    if self.autoTicker then self.autoTicker:Cancel() end
    if C_Timer and C_Timer.NewTicker then
        self.autoTicker = C_Timer.NewTicker(5, function()
            if R:AutoOn() then R:Refresh() end
        end)
    end
    TG:Print(("Auto-invite on for %d minutes: anyone who whispers \"%s\" is invited."):format(minutes, word))
    TG:RefreshUnread()
    self:Refresh()
    if UI.UpdateTabs then UI:UpdateTabs() end
end

-- why: "time", "full" or nil (you stopped it)
function R:StopAuto(why)
    if not self.auto then return end
    local n = 0
    for _ in pairs(self.auto.invited) do n = n + 1 end
    self.auto = nil
    if self.autoTicker then self.autoTicker:Cancel(); self.autoTicker = nil end
    local reason = why == "time" and "time's up" or why == "full" and "your group is full" or nil
    TG:Print(("Auto-invite off%s. %d invited."):format(reason and (" (" .. reason .. ")") or "", n))
    if TG.Toast and why then
        TG.Toast:Notice("|cffffd100Auto-invite is off|r", (why == "full" and "Your group is full. " or "Time's up. ")
            .. n .. " invited.", function() R:OpenPanel(nil, "requests") end)
    end
    TG:RefreshUnread()
    self:Refresh()
    if UI.UpdateTabs then UI:UpdateTabs() end
end

function R:ToggleAuto()
    if self:AutoOn() then self:StopAuto() else self:StartAuto() end
end

-- A whisper came in: invite them if it's the keyword. True when an invite went out.
function R:MaybeAutoInvite(key, th, text)
    if not self:AutoOn() or not th or (th.kind ~= "WHISPER" and th.kind ~= "BN") then return false end
    if not R.MatchesKeyword(text, self.auto.word) then return false end
    -- someone you declined while this runs isn't invited; "sorry, full" from an earlier group doesn't count
    if (self.declined[key] or -1) >= self.auto.since or self.auto.invited[key] then return false end
    local target, gameAccountID = R.InviteTarget(key, th)
    if not target then return false end -- a Battle.net friend who isn't in this game
    if inGroupAlready(target) then return false end
    if not canInvite() then return false end
    if groupFull() then
        self:StopAuto("full")
        return false
    end
    self.auto.invited[key] = true
    if (TG.Demo and TG.Demo.on) or th.fake then
        TG:Print("Demo: " .. TG:ThreadDisplay(key) .. " would be invited now.")
    else
        if not sendInvite(target, gameAccountID) then
            TG:Print("This version of the game doesn't let addons send invites.")
            return false
        end
        local shown = TG:ThreadDisplay(key)
        TG:Print(("Auto-invite: invited %s."):format(th.kind == "BN" and (shown .. " (" .. target .. ")") or shown))
    end
    th.invited = time()
    self:Refresh()
    return true
end

function R:OpenAutoMenu(anchor)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(anchor, function(_, root)
        root:CreateTitle("Auto-invite for")
        for _, m in ipairs(R.AUTO_MINUTES) do
            root:CreateRadio(m .. " minutes", function() return (tonumber(TG.db.settings.autoInviteMinutes) or 5) == m end,
                function()
                    TG.db.settings.autoInviteMinutes = m
                    if R.auto then R.auto.untilT = time() + m * 60 end
                    R:Refresh()
                end)
        end
    end)
end

---------------------------------------------------------------------------
-- Quick replies
---------------------------------------------------------------------------

R.declined = {}

-- True for a moment after "decline with message": the echo of that whisper must not
-- bring the dismissed conversation back.
function R:WasDeclined(key)
    local t = self.declined[key]
    if t and GetTime() - t < 10 then return true end
    self.declined[key] = nil
    return false
end

function R:Reply(key, text)
    if type(text) ~= "string" or not text:match("%S") then return end
    TG:Send(key, TG.Social.Expand(text, key))
end

-- Sends the decline message, then dismisses the request.
local function repliesFor(key)
    local s, th = TG.db.settings, TG.db.threads[key]
    if th and th.biz then return s.bizReplies or {}, s.bizDecline, s.bizDeclineAll end
    return s.quickReplies or {}, s.declineReply, s.declineReply -- Requests: Decline all sends the same message
end

-- all: sent by Decline all, which in Lobby > Business has its own message ("Sorry, I'm done for now.")
function R:Decline(key, all)
    local _, one, every = repliesFor(key)
    local text = all and every or one
    if type(text) == "string" and text:match("%S") and TG.db.threads[key] then
        TG:Send(key, TG.Social.Expand(text, key))
        if not (TG.Demo and TG.Demo.on) then self.declined[key] = GetTime() end
    end
    self:Dismiss(key)
end

function R:OpenReplyMenu(key, anchor)
    if not (MenuUtil and MenuUtil.CreateContextMenu) or not TG.db.threads[key] then return end
    local replies, decline = repliesFor(key)
    MenuUtil.CreateContextMenu(anchor, function(_, root)
        root:CreateTitle("Quick reply")
        local any = false
        for _, text in ipairs(replies) do
            if type(text) == "string" and text:match("%S") then
                any = true
                root:CreateButton(TG.Social.Expand(text, key), function() R:Reply(key, text) end)
            end
        end
        if not any then root:CreateTitle("|cff888888(none set - see Settings)|r") end
        if type(decline) == "string" and decline:match("%S") then
            root:CreateDivider()
            root:CreateButton("Decline: " .. TG.Social.Expand(decline, key), function() R:Decline(key) end)
        end
        -- where to change them: Settings > Lobby (the Business part for Business cards)
        local th = TG.db.threads[key]
        root:CreateDivider()
        root:CreateButton("|cff888888Edit these replies in Settings...|r", function()
            if TG.Settings then TG.Settings:Open("requests", th and th.biz and "business" or nil) end
        end)
    end)
end

-- Requests still waiting for an answer: not invited, not in your group.
function R:OpenKeys(view)
    local out = {}
    for _, key in ipairs(self:Keys(view)) do
        local th = TG.db.threads[key]
        if not th.invited and not th.joined then out[#out + 1] = key end
    end
    return out
end

-- The same, for the cards on screen: with a class filter on, only that class.
function R:OpenShown()
    local out = {}
    for _, key in ipairs(self:FilteredKeys()) do
        local th = TG.db.threads[key]
        if not th.invited and not th.joined then out[#out + 1] = key end
    end
    return out
end

-- "Mage requests", "requests without a class" or "requests": what the class filter shows, for the questions.
function R:ShownWord()
    local c = self.classFilter
    if not c then return "requests" end
    if c == "UNKNOWN" then return "requests without a known class" end
    return ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[c]) or c) .. " requests"
end

-- Sends the decline message to everyone still waiting and dismisses them, a few a second.
-- keys: who was on the list when you were asked (someone new since then isn't declined unseen).
function R:DeclineAll(keys)
    for i, key in ipairs(keys or self:OpenShown()) do
        C_Timer.After((i - 1) * 0.4, function()
            local th = TG.db.threads[key]
            if th and th.req and not th.invited and not th.joined then R:Decline(key, true) end
        end)
    end
end

function R:ConfirmDeclineAll()
    local keys = self:OpenShown()
    if #keys == 0 then return end
    local s = TG.db.settings
    local text
    if self:View() == "business" then text = s.bizDeclineAll else text = s.declineReply end
    local what
    if type(text) == "string" and text:match("%S") then
        what = ("Each of them is sent \"%s\" and taken off the list."):format(text)
    else
        what = "They're taken off the list without a message."
    end
    if not StaticPopupDialogs.TELEGNOME_DECLINE_ALL then
        StaticPopupDialogs.TELEGNOME_DECLINE_ALL = {
            text = "Decline %s?\n\n%s People you invited or who are in your group stay.",
            button1 = "Decline all",
            button2 = CANCEL or "Cancel",
            OnAccept = function(self, data) R:DeclineAll(data or self.data) end,
            timeout = 0, whileDead = true, hideOnEscape = true,
        }
    end
    StaticPopup_Show("TELEGNOME_DECLINE_ALL", #keys .. " " .. self:ShownWord(), what, keys)
end

-- Declined: the conversation and the remembered contact go.
function R:Dismiss(key)
    TG:ForgetContact(key)
    self:Refresh()
end

function R:ClearAll(keys)
    for _, key in ipairs(keys or self:FilteredKeys()) do
        if TG.db.threads[key] then TG:ForgetContact(key) end
    end
    self:Refresh()
    TG:RefreshUnread()
end

function R:ConfirmClearAll()
    local keys = self:FilteredKeys()
    if #keys == 0 then return end
    if not StaticPopupDialogs.TELEGNOME_CLEAR_REQUESTS then
        StaticPopupDialogs.TELEGNOME_CLEAR_REQUESTS = {
            text = "Clear %s?\n\nTheir conversations are closed and they're taken out of New message. "
                .. "To keep someone, open their conversation and click the star first.",
            button1 = "Clear all",
            button2 = CANCEL or "Cancel",
            OnAccept = function(self, data) R:ClearAll(data or self.data) end,
            timeout = 0, whileDead = true, hideOnEscape = true,
        }
    end
    StaticPopup_Show("TELEGNOME_CLEAR_REQUESTS", #keys .. " " .. self:ShownWord(), nil, keys)
end

-- Who of them is in your group by now?
function R:CheckGroup()
    local changed = false
    for _, th in pairs(TG.db.threads) do
        if th.req and th.kind == "WHISPER" and not th.demo then
            local short = Ambiguate and Ambiguate(th.name, "short") or th.name
            local target = TG.WhisperTarget(th.name)
            local inGroup = (UnitInParty and (UnitInParty(target) or UnitInParty(short)))
                or (UnitInRaid and (UnitInRaid(target) or UnitInRaid(short))) or false
            inGroup = inGroup and true or false
            if (th.joined or false) ~= inGroup then th.joined, changed = inGroup or nil, true end
            -- in the group means invited, however it happened: Decline all leaves them alone, also if they leave
            if inGroup and not th.invited then th.invited, changed = time(), true end
        end
    end
    if changed then
        self:Refresh()
        local open = UI.selected and TG.db.threads[UI.selected]
        if open and UI.frame then UI:UpdateHeaderButtons(open) end
    end
end

---------------------------------------------------------------------------
-- Overview panel
---------------------------------------------------------------------------

-- The one-line ad box shows the start of the ad (not the end, where a long ad would leave it), and only
-- changes when the ad does, so it doesn't jump while you look at it.
function R.ShowAdStart(box, text)
    text = text or ""
    if box:GetText() ~= text then box:SetText(text) end
    if not box:HasFocus() and box.SetCursorPosition then box:SetCursorPosition(0) end
end

-- "123 / 255": the game's limit for one chat message, counted like the game does (a link's hidden code
-- counts too, so a link takes more room than its name).
function R.AdCount(text)
    return ("%d / 255"):format(#(text or ""))
end

-- Edit ad: your saved ads on the left (click one to load it, the x deletes it, + Save as new keeps the text
-- under a name), the ad on the right with room for all 255 characters. "Save changes to ..." updates the
-- saved ad you loaded. Done (or Enter) makes the text your ad, Cancel (or Escape) leaves it as it was.
local ED_ROW = 20
local ED_ROWS = 8

function R:OpenAdEditor()
    local ed = self.adEditor
    if not ed then
        ed = CreateFrame("Frame", "TelegnomeAdEditor", UI.frame or UIParent, "BackdropTemplate")
        ed:SetSize(580, 262)
        ed:SetFrameStrata("DIALOG")
        ed:SetToplevel(true)
        ed:EnableMouse(true)
        ed:SetClampedToScreen(true)
        S.Outer(ed)
        ed.st = {} -- which saved ad is loaded, and how far the list is scrolled
        tinsert(UISpecialFrames, "TelegnomeAdEditor") -- Escape closes it

        local title = ed:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 16, -14)
        title:SetText("Edit ad")
        local close = S.Button(ed, "x", 22, 22)
        close:SetPoint("TOPRIGHT", -10, -10)

        -- saved ads
        local list = CreateFrame("Frame", nil, ed, "BackdropTemplate")
        list:SetPoint("TOPLEFT", 14, -44)
        list:SetSize(170, ED_ROW * ED_ROWS + 52)
        S.Inset(list, true)
        local lh = list:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        lh:SetPoint("TOPLEFT", 8, -7)
        lh:SetText("Saved ads")
        ed.empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        ed.empty:SetPoint("TOPLEFT", 8, -26)
        ed.empty:SetPoint("RIGHT", -8, 0)
        ed.empty:SetJustifyH("LEFT")
        ed.empty:SetText("None yet. Write an ad and press + Save as new.")
        ed.rows = {}
        for i = 1, ED_ROWS do
            local row = CreateFrame("Button", nil, list)
            row:SetHeight(ED_ROW)
            row:SetPoint("TOPLEFT", 4, -22 - (i - 1) * ED_ROW)
            row:SetPoint("RIGHT", -4, 0)
            local hl = row:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetColorTexture(1, 1, 1, 0.08)
            row.sel = row:CreateTexture(nil, "BACKGROUND")
            row.sel:SetAllPoints()
            row.sel:SetColorTexture(1, 0.82, 0, 0.14)
            row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.label:SetPoint("LEFT", 6, 0)
            row.label:SetPoint("RIGHT", -20, 0)
            row.label:SetJustifyH("LEFT")
            row.label:SetWordWrap(false)
            row.del = CreateFrame("Button", nil, row)
            row.del:SetSize(16, 16)
            row.del:SetPoint("RIGHT", -2, 0)
            local x = row.del:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            x:SetPoint("CENTER")
            x:SetText("x")
            row.del:SetScript("OnClick", function() if row.index then TG.Business:DeleteSaved(row.index) end end)
            S.Tooltip(row.del, "Delete", "Deletes this saved ad.")
            row.del:Hide()
            row:SetScript("OnEnter", function(r)
                r.del:Show()
                local a = r.index and (TG.db.settings.savedAds or {})[r.index]
                if a then
                    GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
                    GameTooltip:SetText(TG.Business.AdName(a))
                    GameTooltip:AddLine(TG.Business.PlainAd(TG.Business.AdText(a), 255), 1, 1, 1, true)
                    GameTooltip:Show()
                end
            end)
            row:SetScript("OnLeave", function(r)
                GameTooltip:Hide()
                if not r.del:IsMouseOver() then r.del:Hide() end
            end)
            row.del:SetScript("OnLeave", function() if not row:IsMouseOver() then row.del:Hide() end end)
            row:SetScript("OnClick", function(r) if r.index then R:LoadSavedAd(r.index) end end)
            ed.rows[i] = row
        end
        list:EnableMouseWheel(true)
        list:SetScript("OnMouseWheel", function(_, delta)
            local n = #(TG.db.settings.savedAds or {})
            ed.st.offset = math.max(0, math.min(math.max(0, n - ED_ROWS), (ed.st.offset or 0) - delta))
            R:RefreshAdEditor()
        end)
        local saveNew = S.Button(list, "+ Save as new", 150, 22)
        saveNew:SetPoint("BOTTOM", 0, 6)
        saveNew:SetScript("OnClick", function() TG.Business:SaveAd(ed.box:GetText()) end)
        S.Tooltip(saveNew, "Save as new", "Keeps the text in the box as a new saved ad, under a name you choose.")

        -- the ad
        local boxBg = CreateFrame("Frame", nil, ed, "BackdropTemplate")
        boxBg:SetPoint("TOPLEFT", list, "TOPRIGHT", 10, 0)
        boxBg:SetPoint("RIGHT", -14, 0)
        boxBg:SetHeight(128)
        S.Inset(boxBg, true)
        local box = CreateFrame("EditBox", nil, boxBg)
        box:SetPoint("TOPLEFT", 8, -6)
        box:SetPoint("BOTTOMRIGHT", -8, 6)
        box:SetMultiLine(true)
        box:SetFontObject(ChatFontNormal)
        box:SetAutoFocus(false)
        box:SetMaxLetters(255)
        if box.SetMaxBytes then box:SetMaxBytes(255) end
        boxBg:EnableMouse(true)
        boxBg:SetScript("OnMouseDown", function() box:SetFocus() end)
        ed.box = box

        local count = ed:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        count:SetPoint("TOPLEFT", boxBg, "BOTTOMLEFT", 4, -6)
        ed.count = count
        local hint = ed:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        hint:SetPoint("TOPRIGHT", boxBg, "BOTTOMRIGHT", -4, -6)
        hint:SetText("Shift-click a profession or item to add its link")

        local update = S.Button(ed, "Save changes", 200, 22)
        update:SetPoint("TOPLEFT", boxBg, "BOTTOMLEFT", 0, -28)
        update:SetScript("OnClick", function()
            if ed.st.loaded and TG.Business:UpdateSaved(ed.st.loaded, box:GetText()) then R:RefreshAdEditor() end
        end)
        S.Tooltip(update, "Save changes", "Updates the saved ad you loaded with the text in the box. "
            .. "Use + Save as new to keep it as another ad instead.")
        ed.update = update

        box:SetScript("OnTextChanged", function(b)
            -- one line in chat: a pasted line break becomes a space
            local t = b:GetText() or ""
            if t:find("[\r\n]") then
                local pos = b:GetCursorPosition()
                b:SetText((t:gsub("[\r\n]+", " ")))
                b:SetCursorPosition(pos)
                return
            end
            count:SetText(R.AdCount(t))
            if #t >= 240 then count:SetTextColor(1, 0.5, 0.3) else count:SetTextColor(0.75, 0.75, 0.75) end
            R:RefreshAdEditor()
        end)

        local save = S.Button(ed, "Done", 80, 24, true)
        save:SetPoint("BOTTOMRIGHT", -14, 12)
        local cancel = S.Button(ed, "Cancel", 80, 24)
        cancel:SetPoint("RIGHT", save, "LEFT", -6, 0)
        ed.save = save

        local function done(keep)
            if keep then
                local s = TG.db.settings
                s.ads = s.ads or {}
                s.ads[1] = box:GetText() or ""
                if R.biz and R.biz.ad then R.ShowAdStart(R.biz.ad, s.ads[1]) end
            end
            box:ClearFocus()
            ed:Hide()
        end
        ed.done = done
        save:SetScript("OnClick", function() done(true) end)
        cancel:SetScript("OnClick", function() done(false) end)
        close:SetScript("OnClick", function() done(false) end)
        box:SetScript("OnEnterPressed", function() done(true) end)
        box:SetScript("OnEscapePressed", function() done(false) end)
        TG.Business.linkBoxes[#TG.Business.linkBoxes + 1] = box
        self.adEditor = ed
    end
    ed:ClearAllPoints()
    if self.panel and self.panel:IsShown() then
        ed:SetPoint("TOP", self.panel, "TOP", 0, -30)
    else
        ed:SetPoint("CENTER", UIParent, "CENTER")
    end
    local text = (TG.db.settings.ads or {})[1] or ""
    ed.st.loaded, ed.st.offset = nil, 0
    -- the current ad is one of the saved ones: that one is selected
    for i, a in ipairs(TG.db.settings.savedAds or {}) do
        if TG.Business.AdText(a) == text and text ~= "" then ed.st.loaded = i break end
    end
    ed.box:SetText(text)
    ed.count:SetText(R.AdCount(text))
    ed:Show()
    ed:Raise()
    ed.box:SetFocus()
    ed.box:SetCursorPosition(#text)
    self:RefreshAdEditor()
end

-- Puts a saved ad in the box (not your ad yet: Done does that).
function R:LoadSavedAd(i)
    local ed = self.adEditor
    local a = ed and (TG.db.settings.savedAds or {})[i]
    if not a then return end
    ed.st.loaded = i
    local text = TG.Business.AdText(a) or ""
    ed.box:SetText(text)
    ed.box:SetCursorPosition(#text)
    ed.box:SetFocus()
    self:RefreshAdEditor()
end

-- Saved ads changed (saved, updated, deleted): the list follows. A new ad is saved at the top, so it becomes
-- the loaded one; deleting the loaded one (or one above it) moves the selection along.
function R:OnSavedAdsChanged(loaded, deleted)
    local ed = self.adEditor
    if not (ed and ed:IsShown()) then return end
    if loaded then
        ed.st.loaded = loaded
    elseif deleted and ed.st.loaded then
        if ed.st.loaded == deleted then ed.st.loaded = nil elseif ed.st.loaded > deleted then ed.st.loaded = ed.st.loaded - 1 end
    end
    self:RefreshAdEditor()
end

function R:RefreshAdEditor()
    local ed = self.adEditor
    if not (ed and ed.rows) then return end
    local list = TG.db.settings.savedAds or {}
    ed.st.offset = math.max(0, math.min(ed.st.offset or 0, math.max(0, #list - ED_ROWS)))
    for i, row in ipairs(ed.rows) do
        local idx = i + ed.st.offset
        local a = list[idx]
        row.index = a and idx or nil
        if a then
            row.label:SetText(TG.Business.AdName(a))
            row.sel:SetShown(ed.st.loaded == idx)
            row:Show()
        else
            row:Hide()
        end
    end
    ed.empty:SetShown(#list == 0)
    -- "Save changes to Alchemy LFW": only when a loaded saved ad has been edited
    local a = ed.st.loaded and list[ed.st.loaded]
    local changed = a and (ed.box:GetText() or "") ~= (TG.Business.AdText(a) or "")
    if a then
        local name = TG.Business.AdName(a)
        if #name > 18 then name = TG.Utf8Left(name, 16) .. "..." end
        ed.update:SetText(('Save changes to "%s"'):format(name))
    end
    ed.update:SetShown(changed and true or false)
end

-- "Level 70 Mage", "Mage - level unknown", ...
function R.Describe(th)
    local class = th.class and ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[th.class]) or th.class)
    local text
    if th.level and class then text = ("Level %d %s"):format(th.level, class)
    elseif th.level then text = ("Level %d"):format(th.level)
    elseif class then text = class .. " - level unknown"
    else text = "Class and level unknown" end
    -- from a group finder application
    if ROLE_NAMES[th.role] then text = text .. " - " .. ROLE_NAMES[th.role] end
    return text
end

-- The same for the list, with the level in gold and the class in its own colour.
function R.DescribeColored(th)
    local class = th.class and ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[th.class]) or th.class)
    local text = th.level and ("|cffffd100Level %d|r"):format(th.level) or "|cff999999Level ?|r"
    if class then
        local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[th.class]
        local hex = c and ("%02x%02x%02x"):format(math.floor((c.r or 1) * 255 + 0.5), math.floor((c.g or 1) * 255 + 0.5),
            math.floor((c.b or 1) * 255 + 0.5)) or "ffffff"
        text = text .. " |cff" .. hex .. class .. "|r"
    end
    local extra = {}
    if ROLE_NAMES[th.role] then extra[#extra + 1] = ROLE_NAMES[th.role] end
    if #extra > 0 then text = text .. "  |cffdddddd" .. table.concat(extra, ", ") .. "|r" end
    if th.applied then text = text .. "  |cff88aaff(applied)|r" end
    return text
end

-- Have you written to them? (1.3.0: the card says "Replied" and shows your last line.)
function R.Replied(th)
    for i = #th.msgs, 1, -1 do
        local m = th.msgs[i]
        if m.out and not m.sys and not TG.IsAutoReply(m.text) then return true end
    end
    return false
end

-- The line under the name: your own last line as "You: ..." when you wrote last, else their last message.
-- Also returns whether it's yours and its time.
function R.CardLine(th)
    for i = #th.msgs, 1, -1 do
        local m = th.msgs[i]
        if not m.sys and not (m.out and TG.IsAutoReply(m.text)) then
            local text = TG.ExpandIcons(tostring(m.text or ""))
            if m.out then return "You: " .. text, true, m.t end
            return text, false, m.t
        end
    end
    return "", false, nil
end

-- The time in front of the card's line (1.3.0): 14:32 today, the weekday within a week, else the date.
function R.CardTime(t)
    local s = TG.UI.ShortTime(t)
    if s == "" then return "" end
    return "|cff8a8a8a" .. s .. "|r  "
end

local function createRow(parent, i)
    -- a card: name, level, class on top; the message underneath; the buttons on the right
    local row = CreateFrame("Button", nil, parent, "BackdropTemplate")
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * PITCH)
    row:SetPoint("RIGHT", 0, 0)
    S.Flat(row)
    S.Paint(row, "card")
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 1)
    S.Paint(hl, "hi", 0.06)

    local dismiss = CreateFrame("Button", nil, row)
    dismiss:SetSize(20, 20)
    dismiss:SetPoint("RIGHT", -8, 0)
    local xi = S.Icon(dismiss, S.CLOSE, 10)
    xi:SetPoint("CENTER")
    xi:SetVertexColor(S.DIM[1], S.DIM[2], S.DIM[3])
    dismiss:HookScript("OnEnter", function() xi:SetVertexColor(1, 0.91, 0.69) end)
    dismiss:HookScript("OnLeave", function() xi:SetVertexColor(S.DIM[1], S.DIM[2], S.DIM[3]) end)
    dismiss:SetScript("OnClick", function() if row.key then R:Dismiss(row.key) end end)
    S.Tooltip(dismiss, "Dismiss", "Closes this request and forgets the contact.")
    row.dismiss = dismiss

    row.invite = S.Button(row, "Invite", 64, 24, true)
    row.invite:SetPoint("RIGHT", dismiss, "LEFT", -8, 0)
    row.invite:SetScript("OnClick", function() if row.key then R:Invite(row.key) end end)

    row.reply = S.Button(row, "Reply", 56, 24)
    row.reply:SetPoint("RIGHT", row.invite, "LEFT", -6, 0)
    row.reply:SetScript("OnClick", function(b) if row.key then R:OpenReplyMenu(row.key, b) end end)
    S.Tooltip(row.reply, "Quick reply", "One-click answers, and \"Decline\" to send your decline message and "
        .. "dismiss the request. Edit them in Settings.")

    row.lookup = S.Button(row, "/who", 56, 24)
    row.lookup:SetPoint("RIGHT", row.reply, "LEFT", -6, 0)
    row.lookup:SetScript("OnClick", function() if row.key then R:LookUp(row.key) end end)
    S.Tooltip(row.lookup, "/who", "Asks the game for this player's level, class and where they are (the zone shows "
        .. "on the card). Use it when you want to know where they are, or when "
        .. "the level is missing or looks wrong. The game only answers every few seconds: the button counts "
        .. "down until you can ask again.")

    -- "Invited" / "In group", in place of the buttons that no longer apply
    row.state = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.state:SetTextColor(0.5, 0.83, 0.58)

    -- the class icon in front of the name
    row.classIcon = row:CreateTexture(nil, "ARTWORK")
    row.classIcon:SetSize(16, 16)
    row.classIcon:SetPoint("TOPLEFT", 10, -7)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", 12, -9)
    row.name:SetJustifyH("LEFT")

    row.level = S.Pill(row, 16)
    row.level:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.level.fs:SetTextColor(1, 0.82, 0)
    S.Paint(row.level.parts[1], "shadetex", 2.3)
    S.Paint(row.level.parts[2], "shadetex", 2.3)
    S.Paint(row.level.parts[3], "shadetex", 2.3)

    row.class = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.class:SetPoint("LEFT", row.level, "RIGHT", 6, 0)

    row.extra = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.extra:SetPoint("LEFT", row.class, "RIGHT", 8, 0)
    row.extra:SetTextColor(S.DIM[1], S.DIM[2], S.DIM[3])
    row.extra:SetWordWrap(false)

    row.unread = S.Pill(row, 16)
    row.unread:SetPoint("LEFT", row.extra, "RIGHT", 8, 0)

    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("BOTTOMLEFT", 12, 10)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.text:SetTextColor(0.81, 0.76, 0.66)

    row:SetScript("OnClick", function(s)
        if not s.key then return end
        R:ClosePanel(true)
        UI:Select(s.key)
        UI:RefreshList()
    end)
    return row
end

function R:Create()
    if self.panel then return end
    UI:Create()

    -- covers the list and the conversation: the overview has the whole width
    -- the two sides of the Lobby tab, in a bar above the overview: LFM | Business
    local SEG_H = 36
    local seg = CreateFrame("Frame", nil, UI.right, "BackdropTemplate")
    seg:SetPoint("TOPLEFT", UI.body, "TOPLEFT", 0, 0)
    seg:SetPoint("TOPRIGHT", UI.body, "TOPRIGHT", 0, 0)
    seg:SetHeight(SEG_H)
    seg:SetFrameLevel(UI.right:GetFrameLevel() + 30)
    S.Flat(seg)
    S.Paint(seg, "cover")
    seg:EnableMouse(true)
    seg:Hide()
    self.segBar = seg
    local segLine = S.Line(seg)
    segLine:SetPoint("BOTTOMLEFT", 8, 0)
    segLine:SetPoint("BOTTOMRIGHT", -8, 0)
    self.segs = {}
    local SEG_TIPS = {
        requests = { "LFM", "Whispers from people who want to join your group: collected while you're listed in the "
            .. "group finder, or with Collect now." },
        business = { "Business", "Whispers to your ad: for crafters, sellers and guild ads. Write it, press Start and "
            .. "Post it." },
    }
    local prevSeg
    for _, def in ipairs({ { "requests", "LFM" }, { "business", "Business" } }) do
        local b = S.Button(seg, def[2], 150, 26)
        if prevSeg then b:SetPoint("LEFT", prevSeg, "RIGHT", 6, 0) else b:SetPoint("TOPLEFT", 14, -5) end
        b.fs:ClearAllPoints()
        b.fs:SetPoint("LEFT", 26, 0)
        b.fs:SetPoint("RIGHT", -8, 0)
        b.fs:SetJustifyH("LEFT")
        local dot = b:CreateTexture(nil, "OVERLAY")
        dot:SetSize(14, 14)
        dot:SetPoint("LEFT", 8, 0)
        b.dot = dot
        local bar = b:CreateTexture(nil, "OVERLAY")
        bar:SetHeight(2)
        bar:SetPoint("BOTTOMLEFT", 2, 2)
        bar:SetPoint("BOTTOMRIGHT", -2, 2)
        bar:SetColorTexture(1, 0.82, 0, 1)
        b.bar = bar
        b.view, b.label = def[1], def[2]
        b:SetScript("OnClick", function() R:SetView(def[1]) end)
        S.Tooltip(b, SEG_TIPS[def[1]][1], SEG_TIPS[def[1]][2])
        self.segs[#self.segs + 1] = b
        prevSeg = b
    end
    local segNote = seg:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    segNote:SetPoint("LEFT", prevSeg, "RIGHT", 12, 0)
    segNote:SetPoint("RIGHT", seg, "RIGHT", -14, 0)
    segNote:SetJustifyH("LEFT")
    segNote:SetWordWrap(false)
    segNote:SetTextColor(S.DIM[1], S.DIM[2], S.DIM[3])
    segNote:SetText("Only one collects at a time.")

    local f = CreateFrame("Frame", nil, UI.right, "BackdropTemplate")
    f:SetPoint("TOPLEFT", UI.body, "TOPLEFT", 0, -SEG_H)
    f:SetPoint("BOTTOMRIGHT", UI.body, "BOTTOMRIGHT", 0, 0)
    f:SetFrameLevel(UI.right:GetFrameLevel() + 30)
    S.Flat(f)
    S.Paint(f, "cover")
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:Hide()
    f:HookScript("OnShow", function() seg:Show() end)
    f:HookScript("OnHide", function() seg:Hide() end)
    self.panel = f

    -- top: what is being collected, and the switch for it
    local manual = S.Check(f, "Collect whispers")
    manual:SetPoint("TOPRIGHT", -(S.Num(manual.label:GetStringWidth(), 100) + 16), -10)
    manual:SetScript("OnClick", function(s)
        TG.db.settings.requestsCollect = s:GetChecked() and true or false
        TG:RefreshUnread()
        R:Refresh()
    end)
    S.Tooltip(manual, "Collect whispers", "While you're listed in the group finder (alone, or as the group's "
        .. "leader), whispers from people who aren't friends, guild members or favorites land here. Untick to "
        .. "pause that and get them under Others in Chats.")
    self.manual = manual

    -- when not listed: collect anyway (the same as /tg recruit)
    local collect = S.Button(f, "Collect now", 120, 22, true)
    collect:SetPoint("TOPRIGHT", -14, -8)
    collect:SetScript("OnClick", function() R:SetRecruiting(not TG.db.settings.recruiting) end)
    S.Tooltip(collect, "Collect now", "Collects whispers from people who aren't friends, guild members or favorites "
        .. "here even when you're not listed in the group finder (the same as /tg recruit). Press again to stop.")
    self.collectBtn = collect

    -- LFM's second row: auto-invite on a keyword, for a few minutes
    local auto = {}
    local aStart = S.Button(f, "Start", 70, 24, true)
    aStart:SetPoint("TOPRIGHT", -14, -40)
    aStart:SetScript("OnClick", function() R:ToggleAuto() end)
    S.Tooltip(aStart, "Auto-invite", "Invites anyone who whispers your keyword, straight away, until the time runs "
        .. "out or your group is full. Only works while you can invite (not in a group, or its leader or assistant). "
        .. "A /reload stops it.")
    auto.start = aStart
    local aDur = S.Button(f, "", 110, 24)
    aDur:SetPoint("RIGHT", aStart, "LEFT", -6, 0)
    aDur.fs:ClearAllPoints()
    aDur.fs:SetPoint("LEFT", 10, 0)
    aDur.fs:SetPoint("RIGHT", -22, 0)
    aDur.fs:SetJustifyH("LEFT")
    local aArrow = aDur:CreateTexture(nil, "OVERLAY")
    aArrow:SetSize(12, 12)
    aArrow:SetPoint("RIGHT", -8, 0)
    aArrow:SetTexture(S.CHEV_DOWN)
    aDur:SetScript("OnClick", function(s) R:OpenAutoMenu(s) end)
    S.Tooltip(aDur, "How long", "Auto-invite stops by itself after this long.")
    auto.dur = aDur
    local aLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    aLabel:SetPoint("TOPLEFT", 16, -46)
    aLabel:SetText("Auto-invite")
    auto.label = aLabel
    local word = S.EditBox(f)
    word:SetPoint("TOPLEFT", 100, -40)
    word:SetPoint("RIGHT", aDur, "LEFT", -6, 0)
    word:SetHeight(24)
    word:SetMaxLetters(32)
    word:SetScript("OnTextChanged", function(b, userInput)
        if userInput then TG.db.settings.autoInviteWord = b:GetText() end
        b.hint:SetShown(b:GetText() == "" and not b:HasFocus())
    end)
    word:SetScript("OnEditFocusGained", function(b) b.hint:Hide() end)
    word:SetScript("OnEditFocusLost", function(b) b.hint:SetShown(b:GetText() == "") end)
    word:SetScript("OnEnterPressed", function(b) b:ClearFocus() end)
    local hint = word:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", 8, 0)
    hint:SetText("Keyword people whisper, e.g. 123")
    word.hint = hint
    S.Tooltip(word, "Keyword", "Whispers that are just this word are invited (\"123\", \"123!\"), not longer "
        .. "messages that contain it. Upper and lower case don't matter.")
    auto.word = word
    self.autoUI = auto

    -- the Business tab's own controls: open/close and for how long, then the ad and where it goes
    local biz = {}
    -- a down arrow on the buttons that open a list
    local function dropdown(b)
        b.fs:ClearAllPoints()
        b.fs:SetPoint("LEFT", 10, 0)
        b.fs:SetPoint("RIGHT", -22, 0)
        b.fs:SetJustifyH("LEFT")
        b.fs:SetWordWrap(false)
        local arrow = b:CreateTexture(nil, "OVERLAY")
        arrow:SetSize(12, 12)
        arrow:SetPoint("RIGHT", -8, 0)
        arrow:SetTexture(S.CHEV_DOWN)
        b.arrow = arrow
    end
    local start = S.Button(f, "Start", 80, 22, true)
    start:SetPoint("TOPRIGHT", -14, -8)
    start:SetScript("OnClick", function() TG.Business:Toggle() end)
    S.Tooltip(start, "Open for business", "While it's open, whispers from people who aren't friends, guild members or "
        .. "favorites are collected here, with the quick replies from Settings > Lobby.")
    biz.start = start
    local dur = S.Button(f, "", 140, 22)
    dur:SetPoint("RIGHT", start, "LEFT", -8, 0)
    dropdown(dur)
    dur:SetScript("OnClick", function(s) TG.Business:OpenDurationMenu(s) end)
    S.Tooltip(dur, "How long", "It closes by itself after this long - or choose Until I stop it.")
    biz.dur = dur
    local adL = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    adL:SetPoint("TOPLEFT", 16, -46)
    adL:SetText("Ad")
    biz.adLabel = adL
    -- the ad row: the ad (a preview: clicking opens Edit ad), then a split button: "Post in Guild" posts,
    -- the arrow next to it picks the channel
    local chan = S.Button(f, "", 24, 24)
    chan:SetPoint("TOPRIGHT", -14, -40)
    local chanArrow = chan:CreateTexture(nil, "OVERLAY")
    chanArrow:SetSize(12, 12)
    chanArrow:SetPoint("CENTER")
    chanArrow:SetTexture(S.CHEV_DOWN)
    chan:SetScript("OnClick", function(s) TG.Business:OpenChannelMenu(s, function() R:Refresh() end) end)
    S.Tooltip(chan, "Where it goes", "Trade, Say, Yell, Guild or any channel you're in.")
    biz.chan = chan
    local post = S.Button(f, "Post", 130, 24, true)
    post:SetPoint("RIGHT", chan, "LEFT", -2, 0)
    post:SetScript("OnClick", function() TG.Business:Post(1) end)
    S.Tooltip(post, "Post the ad", "Sends your ad once. The game needs a click for every post, so it never repeats on "
        .. "its own. The arrow next to it picks where it goes.")
    biz.post = post
    local ad = S.EditBox(f)
    ad:SetPoint("TOPLEFT", 44, -40)
    ad:SetPoint("RIGHT", post, "LEFT", -8, 0)
    ad:SetTextInsets(8, 26, 0, 0)
    local pencil = ad:CreateTexture(nil, "OVERLAY")
    pencil:SetSize(14, 14)
    pencil:SetPoint("RIGHT", -7, 0)
    pencil:SetTexture("Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
    pencil:SetAlpha(0.8)
    ad:SetHeight(24)
    ad:SetMaxLetters(255)
    if ad.SetMaxBytes then ad:SetMaxBytes(255) end
    ad:SetScript("OnTextChanged", function(b, userInput)
        if not userInput then return end
        local s = TG.db.settings
        s.ads = s.ads or {}
        s.ads[1] = b:GetText()
    end)
    ad:SetScript("OnEnterPressed", function(b) b:ClearFocus() end)
    -- hovering shows the whole ad (the box only fits one line) and how much room is left
    ad:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_BOTTOMLEFT", 0, -2)
        local text = b:GetText() or ""
        if text == "" then
            GameTooltip:SetText("Your ad")
            GameTooltip:AddLine("Click to write your ad, or to pick one of your saved ads.", 1, 1, 1, true)
        else
            GameTooltip:SetText("Your ad", 1, 0.82, 0)
            GameTooltip:AddLine(text, 1, 1, 1, true)
            GameTooltip:AddLine(R.AdCount(text) .. "  -  click to edit", 0.6, 0.6, 0.6)
        end
        GameTooltip:SetMinimumWidth(280)
        GameTooltip:Show()
    end)
    ad:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ad:SetScript("OnEditFocusGained", function(b)
        b:ClearFocus()
        GameTooltip:Hide()
        R:OpenAdEditor()
    end)
    biz.ad = ad
    self.biz = biz

    local dot = S.Dot(f, 8)
    dot:SetPoint("TOPLEFT", 16, -18)
    self.statusDot = dot
    local status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    status:SetPoint("LEFT", dot, "RIGHT", 8, 0)
    status:SetPoint("RIGHT", manual, "LEFT", -12, 0)
    status:SetJustifyH("LEFT")
    status:SetWordWrap(false)
    self.status = status

    -- the classes waiting: All 6, then an icon and a count for each class that has requests. Click to filter.
    self.chips = {}
    local function underline(chip)
        local under = chip:CreateTexture(nil, "ARTWORK")
        under:SetPoint("BOTTOMLEFT", 1, -2)
        under:SetPoint("BOTTOMRIGHT", -1, -2)
        under:SetHeight(2)
        S.Paint(under, "hi", 1)
        chip.under = under
    end
    local function pick(chip)
        R.classFilter = chip.class
        R.offset = 0
        R:Refresh()
    end
    local all = S.Link(f, "All")
    all.fs:SetFontObject("GameFontNormal")
    all:SetHeight(18)
    all:SetPoint("TOPLEFT", 14, -38)
    underline(all)
    all:SetScript("OnClick", pick)
    S.Tooltip(all, "All requests", "Click a class icon to show only that class.")
    self.chips[1] = all
    local order = {}
    for _, c in ipairs(R.CLASSES) do order[#order + 1] = c end
    order[#order + 1] = "UNKNOWN"
    for _, class in ipairs(order) do
        local chip = CreateFrame("Button", nil, f)
        chip:SetHeight(18)
        chip.class = class
        local icon = chip:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetPoint("LEFT", 0, 0)
        if not S.SetClassIcon(icon, class) then
            -- no class: a grey question mark
            icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            icon:SetDesaturated(true)
        end
        chip.icon = icon
        local fs = chip:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("LEFT", icon, "RIGHT", 3, 0)
        chip.fs = fs
        local hl = chip:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.08)
        underline(chip)
        chip:SetScript("OnClick", pick)
        chip:SetScript("OnEnter", function(s)
            GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
            if class == "UNKNOWN" then
                GameTooltip:SetText("Class unknown")
                GameTooltip:AddLine("The game didn't say which class they are. Click /who on their card to look "
                    .. "them up.", 1, 1, 1, true)
            else
                local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
                local name = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class
                GameTooltip:SetText(name, c and c.r or 1, c and c.g or 1, c and c.b or 1)
                GameTooltip:AddLine(("%d waiting. Click to show only this class."):format(s.count or 0), 1, 1, 1, true)
            end
            GameTooltip:Show()
        end)
        chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.chips[#self.chips + 1] = chip
    end

    local list = CreateFrame("Frame", nil, f)
    list:SetPoint("TOPLEFT", 14, -64)
    list:SetPoint("BOTTOMRIGHT", -20, 46)

    -- a thin scroll indicator, shown when there are more requests than fit
    local track = CreateFrame("Frame", nil, f)
    track:SetPoint("TOPRIGHT", -9, -64)
    track:SetPoint("BOTTOMRIGHT", -9, 52)
    track:SetWidth(4)
    local trackBg = track:CreateTexture(nil, "BACKGROUND")
    trackBg:SetAllPoints()
    trackBg:SetColorTexture(0, 0, 0, 0.35)
    local thumb = track:CreateTexture(nil, "ARTWORK")
    thumb:SetWidth(4)
    S.Paint(thumb, "edgetex", 0.9)
    track:Hide()
    self.track, self.thumb = track, thumb
    if list.SetClipsChildren then list:SetClipsChildren(true) end
    self.list = list
    f:SetScript("OnMouseWheel", function(_, delta)
        R.offset = math.max(0, (R.offset or 0) - delta)
        R:Refresh()
    end)
    f:SetScript("OnSizeChanged", function() R:Refresh() end)

    local empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("TOPLEFT", 4, -10)
    empty:SetPoint("RIGHT", -8, 0)
    empty:SetJustifyH("LEFT")
    empty:SetJustifyV("TOP")
    if empty.SetSpacing then empty:SetSpacing(3) end
    self.empty = empty

    -- bottom: how many, and the two ways to empty the list
    local line = S.Line(f)
    line:SetPoint("BOTTOMLEFT", 14, 42)
    line:SetPoint("BOTTOMRIGHT", -14, 42)

    local counts = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    counts:SetPoint("BOTTOMLEFT", 16, 16)
    counts:SetTextColor(S.DIM[1], S.DIM[2], S.DIM[3])
    self.counts = counts

    local decline = S.Button(f, "Decline all", 90, 24)
    decline:SetPoint("BOTTOMRIGHT", -30, 9) -- clear of the window's resize corner
    decline:SetScript("OnClick", function() R:ConfirmDeclineAll() end)
    S.Tooltip(decline, "Decline all", "Sends your decline message to everyone still on the list and takes them off it. "
        .. "People you invited or who are in your group stay. In Lobby > Business it sends the Decline all message "
        .. "from Settings > Lobby instead.")
    self.declineBtn = decline

    local clear = S.Link(f, "Clear all", "GameFontNormal")
    clear:SetPoint("RIGHT", decline, "LEFT", -14, 0)
    clear:SetScript("OnClick", function() R:ConfirmClearAll() end)
    S.Tooltip(clear, "Clear all", "Closes every request and forgets those contacts. Star someone first to keep them.")
    self.clearBtn = clear
end

function R:Refresh()
    if UI.frame and UI.tabs then
        -- keeps the tab in step when listing starts or stops
        local shown = UI.tabs.queue:IsShown()
        if shown ~= UI.QueueVisible() and not self.inRefresh then
            self.inRefresh = true
            UI:UpdateTabs()
            self.inRefresh = false
        end
    end
    local collecting = self:Collecting()
    if collecting ~= self.wasCollecting then -- the eye on the notifier
        self.wasCollecting = collecting
        if TG.Toast and TG.Toast.Update then TG.Toast:Update() end
    end
    if not self:IsPanelShown() then return end

    self:UpdateSegments()
    self:UpdateStatus()
    self.manual:SetChecked(TG.db.settings.requestsCollect ~= false)
    self:ApplyView()
    self:FillRows()
end

-- Requests or Business: which controls show at the top, and where the list starts.
function R:ApplyView()
    local isBiz = self:View() == "business"
    local s = TG.db.settings
    for _, w in pairs(self.biz) do w:SetShown(isBiz) end
    for _, w in pairs(self.autoUI) do w:SetShown(not isBiz) end
    if not isBiz then
        local on = self:AutoOn()
        self.autoUI.start:SetText(on and "Stop" or "Start")
        local m = on and self:AutoMinutesLeft() or (tonumber(s.autoInviteMinutes) or 5)
        self.autoUI.dur:SetText(on and (m .. " min left") or (m .. " minutes"))
        local w = self.autoUI.word
        if not w:HasFocus() then w:SetText(s.autoInviteWord or "") end
        w.hint:SetShown(w:GetText() == "" and not w:HasFocus())
    end
    local hosting = self:IsHosting() or (TG.Demo and TG.Demo.on) or false
    self.manual:SetShown(not isBiz and hosting)
    self.collectBtn:SetShown(not isBiz and not hosting)
    if not isBiz and not hosting then
        local on = s.recruiting
        self.collectBtn:SetText(on and "Stop collecting" or "Collect now")
    end
    local top = -76
    self.chips[1]:ClearAllPoints()
    self.chips[1]:SetPoint("TOPLEFT", 14, top)
    self.list:ClearAllPoints()
    self.list:SetPoint("TOPLEFT", 14, top - 26)
    self.list:SetPoint("BOTTOMRIGHT", -20, 46)
    self.track:ClearAllPoints()
    self.track:SetPoint("TOPRIGHT", -9, top - 26)
    self.track:SetPoint("BOTTOMRIGHT", -9, 52)
    self.status:ClearAllPoints()
    self.status:SetPoint("LEFT", self.statusDot, "RIGHT", 8, 0)
    if isBiz then
        self.status:SetPoint("RIGHT", self.biz.dur, "LEFT", -12, 0)
        self.biz.start:SetText(s.business and "Stop" or "Start")
        self.biz.dur:SetText(TG.Business.DurationLabel())
        -- "Post in Guild", as wide as it needs (within limits)
        local post = self.biz.post
        post:SetText("Post in " .. TG.Business.ChannelLabel())
        local w = post.fs and tonumber(post.fs:GetStringWidth())
        if w then post:SetWidth(math.max(110, math.min(190, w + 28))) end
        R.ShowAdStart(self.biz.ad, (s.ads or {})[1] or "")
    elseif hosting then
        self.status:SetPoint("RIGHT", self.manual, "LEFT", -12, 0)
    else
        self.status:SetPoint("RIGHT", self.collectBtn, "LEFT", -12, 0)
    end
end

-- The line at the top: what is being collected - or, right after a Check, its result and the wait.
function R:UpdateStatus()
    if not self.status then return end
    local s = TG.db.settings
    local function set(dot, text)
        self.statusDot:SetVertexColor(dot[1], dot[2], dot[3])
        self.status:SetText(text)
    end
    local left = (self.whoReady or 0) - GetTime()
    if left > 0 then
        set({ 1, 0.82, 0 }, ("|cffffd100%s|r  Next check in %d s (the game limits look-ups).")
            :format(self.checkNote or "", math.ceil(left)))
        return
    end
    local hosting = self:IsHosting() or (TG.Demo and TG.Demo.on) or false -- the samples look like a real listing
    local paused = s.business and s.businessPaused and "  Open for business is paused." or ""
    if self:View() == "business" then
        if s.business and s.businessPaused then
            set({ 1, 0.67, 0.2 }, self:IsHosting()
                and "Paused while you're listed in the group finder. It opens again when you stop listing."
                or "Paused while Collect now is on in LFM. It opens again when you stop collecting.")
        elseif s.business then
            set(S.ONLINE, "You're open. Whispers from people you don't know land here.")
        else
            set(S.OFFLINE, "Closed. Write your ad, press Start, then Post it.")
        end
        return
    end
    if self:AutoOn() then
        set(S.ONLINE, ("Auto-invite on: whispers of \"%s\" are invited - %d min left.")
            :format(self.auto.word, self:AutoMinutesLeft() or 0))
    elseif s.recruiting then
        set(S.ONLINE, "Collecting (Collect now). Whispers from people you don't know land here." .. paused)
    elseif hosting and s.requestsCollect ~= false then
        set(S.ONLINE, "You're listed in the group finder. Whispers from people you don't know land here." .. paused)
    elseif hosting then
        set({ 1, 0.67, 0.2 }, "Paused. Tick Collect whispers to collect them here again.")
    elseif s.recruitPausedByBiz then
        set({ 1, 0.67, 0.2 }, "Collect now is paused while you're open for business. It comes back when Business closes.")
    else
        set(S.OFFLINE, "Not collecting right now. It starts by itself when you list in the group finder.")
    end
end

local function classText(th)
    local class = th.class and ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[th.class]) or th.class)
    local c = th.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[th.class]
    return class or "", c and (c.r or 1) or 0.85, c and (c.g or 1) or 0.82, c and (c.b or 1) or 0.75
end

-- The zone from /who: grey while it's fresh, dimmer with its age after 10 minutes. nil before any /who.
function R.AreaText(th, now)
    if not th.area then return nil end
    local age = (now or time()) - (th.areaT or 0)
    local zone = th.area:gsub("|", "||")
    if age < 600 then return "|cffaaaaaa" .. zone .. "|r" end
    local mins = math.floor(age / 60)
    local ago = mins < 60 and (mins .. " min ago") or (math.floor(mins / 60) .. " h ago")
    return ("|cff666666%s (%s)|r"):format(zone, ago)
end

-- The top line (name, level, class, then zone, note and role) must stop before the buttons: the extra part is
-- shortened with "..." to the room that's left, and hidden when there's hardly any. A long two-part name,
-- a zone and a note in a narrow window would otherwise run under the buttons.
function R.FitExtra(row, leftmost, hasUnread)
    local fs = row.extra
    fs:SetWidth(0) -- measure the whole text first
    local rowLeft, stop, start = row:GetLeft(), leftmost and leftmost:GetLeft(), fs:GetLeft()
    if type(rowLeft) ~= "number" or type(stop) ~= "number" or type(start) ~= "number" then
        -- not laid out yet (the Lobby just opened): try once more on the next frame
        if not row.fitRetry then
            row.fitRetry = true
            C_Timer.After(0, function()
                if row:IsShown() then R.FitExtra(row, leftmost, hasUnread) end
                row.fitRetry = nil
            end)
        end
        return
    end
    local room = stop - start - 10 - (hasUnread and 26 or 0)
    local full = tonumber(fs:GetStringWidth()) or 0
    if room < 24 then
        fs:SetWidth(1)
        fs:SetAlpha(0)
    else
        fs:SetAlpha(1)
        if full > room then fs:SetWidth(room) end
    end
end

local function extraText(th, key)
    local extra = {}
    local area = R.AreaText(th)
    if area then extra[#extra + 1] = area end
    local note = TG.Social:GetNote(key)
    if note then
        local short = TG.Utf8Left(note, 32)
        extra[#extra + 1] = "|cffd9b56a" .. (short ~= note and short .. "..." or short):gsub("|", "||") .. "|r"
    end
    if ROLE_NAMES[th.role] then extra[#extra + 1] = ROLE_NAMES[th.role] end
    if th.applied then extra[#extra + 1] = "applied" end
    return table.concat(extra, "  \194\183  ")
end

-- The chips: how many waiting requests there are of each class, and which filter is on. Classes with no
-- waiting requests are left out, so the row stays short.
function R:UpdateChips()
    if not self.chips then return end
    local counts = {}
    local open = self:OpenKeys()
    for _, key in ipairs(open) do
        local c = R.ClassOf(TG.db.threads[key])
        counts[c] = (counts[c] or 0) + 1
    end
    local prev
    for i, chip in ipairs(self.chips) do
        local on = chip.class == self.classFilter
        local n = chip.class and (counts[chip.class] or 0) or #open
        chip.count = n
        if i == 1 then
            chip.fs:SetText(("All |cffffffff%d|r"):format(n))
            chip:SetWidth(S.Num(chip.fs:GetStringWidth(), 40) + 6)
            if on then chip.fs:SetTextColor(1, 0.82, 0) else chip.fs:SetTextColor(0.72, 0.66, 0.53) end
            prev = chip
        else
            chip.fs:SetText(tostring(n))
            if on then chip.fs:SetTextColor(1, 0.82, 0) else chip.fs:SetTextColor(1, 1, 1) end
            chip:SetWidth(19 + S.Num(chip.fs:GetStringWidth(), 8) + 2)
            local shown = n > 0 or on
            chip:SetShown(shown)
            if shown then
                chip:ClearAllPoints()
                chip:SetPoint("LEFT", prev, "RIGHT", 12, 0)
                prev = chip
            end
        end
        chip.under:SetShown(on)
    end
end

-- Requests shown under the current class filter.
function R:FilteredKeys()
    local keys = self:Keys()
    local want = self.classFilter
    if not want then return keys end
    local out = {}
    for _, key in ipairs(keys) do
        if R.ClassOf(TG.db.threads[key]) == want then out[#out + 1] = key end
    end
    return out
end

function R:FillRows()
    self:UpdateChips()
    local keys = self:FilteredKeys()
    local visible = math.max(1, math.floor((S.Num(self.list:GetHeight(), 300) + (PITCH - ROW_H)) / PITCH))
    self.offset = math.min(self.offset or 0, math.max(0, #keys - visible))
    if #keys > visible then
        local trackH = S.Num(self.track:GetHeight(), 200)
        local h = math.max(20, trackH * visible / #keys)
        self.thumb:ClearAllPoints()
        self.thumb:SetPoint("TOP", self.track, "TOP", 0, -(self.offset / (#keys - visible)) * (trackH - h))
        self.thumb:SetHeight(h)
        self.track:Show()
    else
        self.track:Hide()
    end
    local waiting, replied, invited, joined = 0, 0, 0, 0
    for _, key in ipairs(keys) do
        local th = TG.db.threads[key]
        if th.joined then joined = joined + 1
        elseif th.invited then invited = invited + 1
        elseif R.Replied(th) then replied = replied + 1
        else waiting = waiting + 1 end
    end
    for i = 1, visible do
        local row = self.rows[i] or createRow(self.list, i)
        self.rows[i] = row
        local key = keys[i + self.offset]
        local th = key and TG.db.threads[key]
        if th then
            row.key = key
            local name, color = TG:ThreadDisplay(key)
            row.name:SetText(name)
            row.name:SetTextColor(color[1], color[2], color[3])
            local hasIcon = S.SetClassIcon(row.classIcon, th.class)
            row.classIcon:SetShown(hasIcon)
            row.name:SetPoint("TOPLEFT", hasIcon and 30 or 12, -9)
            -- Business: name and class only (the level doesn't matter for a customer)
            local biz = th.biz and true or false
            row.level:SetLabel(th.level and tostring(th.level) or "?")
            row.level:SetShown(not biz)
            row.class:ClearAllPoints()
            row.class:SetPoint("LEFT", biz and row.name or row.level, "RIGHT", biz and 8 or 6, 0)
            local class, cr, cg, cb = classText(th)
            row.class:SetText(class)
            row.class:SetTextColor(cr, cg, cb)
            row.extra:SetText(extraText(th, key))
            row.unread:SetCount(th.unread or 0)
            local line, mine, at = R.CardLine(th)
            row.text:SetText(R.CardTime(at) .. line)
            if mine then row.text:SetTextColor(0.6, 0.6, 0.6) else row.text:SetTextColor(0.81, 0.76, 0.66) end

            -- waiting: Check, Reply, Invite. Invited: the word, and Invite to try again. In group: just the word.
            local open = not th.joined and not th.invited
            row.lookup:SetShown(open and not biz)
            row.reply:SetShown(open)
            row.invite:SetShown(not th.joined)
            local replied = not th.joined and not th.invited and R.Replied(th)
            row.state:SetText(th.joined and "In group" or th.invited and "Invited" or replied and "Replied" or "")
            if replied then row.state:SetTextColor(0.6, 0.6, 0.6) else row.state:SetTextColor(0.5, 0.83, 0.58) end
            row.state:ClearAllPoints()
            local leftmost
            if th.joined then
                row.state:SetPoint("RIGHT", row.dismiss, "LEFT", -10, 0)
                leftmost = row.state
            elseif th.invited then
                row.state:SetPoint("RIGHT", row.invite, "LEFT", -10, 0)
                leftmost = row.state
            else
                local first = biz and row.reply or row.lookup
                row.state:SetPoint("RIGHT", first, "LEFT", -10, 0)
                leftmost = replied and row.state or first
            end
            row.text:SetPoint("RIGHT", leftmost, "LEFT", -10, 0)
            row:Show()
            R.FitExtra(row, leftmost, (th.unread or 0) > 0)
        else
            row.key = nil
            row:Hide()
        end
    end
    for i = visible + 1, #self.rows do
        self.rows[i].key = nil
        self.rows[i]:Hide()
    end
    self:UpdateLookupButtons()
    self.counts:SetText(("%d waiting  \194\183  %d replied  \194\183  %d invited  \194\183  %d in group")
        :format(waiting, replied, invited, joined))
    self.counts:SetShown(#keys > 0)
    self.declineBtn:SetEnabled(#self:OpenShown() > 0)
    self.empty:SetShown(#keys == 0)
    -- an empty list that isn't collecting explains the tab instead (the same text as its ? card)
    if self:View() == "business" then
        self.empty:SetText(TG.db.settings.business and "No whispers yet. Post your ad - replies from people you don't "
            .. "know show up here with their class and level." or TG.Help.Body("business"))
    else
        self.empty:SetText(self:Collecting() and "No requests yet. Whispers from people who aren't friends, guild "
            .. "members or favorites will show up here with their class and level." or TG.Help.Body("requests"))
    end
    self.clearBtn:SetEnabled(#keys > 0)
end

-- The two side buttons: a green dot while that side collects (grey when not, yellow while paused), how many
-- are waiting, and a gold line under the one showing.
function R:UpdateSegments()
    if not self.segs then return end
    local s = TG.db.settings
    for _, b in ipairs(self.segs) do
        local on, paused
        if TG.Demo and TG.Demo.on then
            on = b.view == self:View() -- the samples: the side you're looking at is the one collecting
        elseif b.view == "business" then
            on, paused = TG.Business:IsOn(), s.business and s.businessPaused
        else
            on = self:Collecting() or self:AutoOn()
        end
        b.dot:SetTexture(on and "Interface\\COMMON\\Indicator-Green"
            or paused and "Interface\\COMMON\\Indicator-Yellow" or "Interface\\COMMON\\Indicator-Gray")
        local n = #self:OpenKeys(b.view)
        b:SetText(b.label .. (n > 0 and ("  |cffffd100" .. n .. "|r") or ""))
        local sel = self:View() == b.view
        b.bar:SetShown(sel)
        if sel then b.fs:SetTextColor(1, 0.95, 0.8) else b.fs:SetTextColor(0.62, 0.57, 0.48) end
    end
end

function R:IsPanelShown()
    return self.panel and self.panel:IsShown() or false
end

-- fromTab: called by UI:SetTab, which has already switched to the Lobby tab. view: "requests" (LFM) or
-- "business" to switch sides; nil keeps the side you were on.
function R:OpenPanel(fromTab, view)
    if view == "requests" or view == "business" then self:SetView(view) end
    if not fromTab then self.handOpen = true end -- asked for: the tab shows even when hidden in Settings
    if not UI.QueueVisible() then return end
    UI:Show()
    self:Create()
    if UI.tab ~= "queue" then
        if fromTab then return end -- never bounce back and forth with SetTab
        UI:SetTab("queue") -- which opens this panel
        return
    end
    TG.Settings:Close()
    TG.Picker:Close()
    TG.Groups:ClosePanel()
    TG.Channels:ClosePanel()
    TG.ChannelList:Close()
    self.panel:Show()
    UI:UpdateNewButton()
    self:ScanApplicants()
    self:CheckGroup()
    self:Refresh()
end

-- quiet: a conversation is about to be selected anyway
function R:ClosePanel(quiet)
    if not self:IsPanelShown() then return end
    self.panel:Hide()
    UI:UpdateNewButton()
    if self.adEditor then self.adEditor:Hide() end
    if not quiet and UI.tab == "queue" then UI:AfterPanel() end
end

function R:TogglePanel()
    if self:IsPanelShown() then self:ClosePanel() else self:OpenPanel() end
end

R.SETTLE = 8 -- seconds after logging in or reloading before a listing counts as new

-- Tells you once when your listing starts (or you become the leader of a listed group).
function R:CheckHosting()
    local hosting = self:IsHosting()
    local bizHandled = false
    -- Just logged in or reloaded: the game may only say a moment later that you're listed. That isn't a new
    -- listing, so nothing is asked, and Business is paused or resumed once it's clear (R.SETTLE seconds).
    local settling = self.loginAt and GetTime() - self.loginAt < R.SETTLE
    if settling and not self.settleQueued then
        self.settleQueued = true
        C_Timer.After(R.SETTLE, function() TG.Business:SyncPause() end)
    end
    if hosting ~= (self.wasHosting or false) and self.checkedOnce and not settling then
        bizHandled = TG.Business:OnHostingChanged(hosting)
    end
    if hosting and not self.wasHosting and self:IsActive() and not bizHandled then
        TG:Print("You're listed in the group finder. Whispers from people you don't know go to Lobby > LFM.")
        if TG.Toast then
            TG.Toast:Notice("|cffffd100LFM is collecting|r", "Whispers from strangers go to Lobby > LFM. Click to open.",
                function() R:OpenPanel(nil, "requests") end)
        end
    end
    -- a new listing, not the one you logged in with (also when it pauses Business, which has its own pop-up)
    if hosting and not self.wasHosting and self.checkedOnce and not settling and self:Collecting() then
        self:OfferClearOld()
    end
    local changed = hosting ~= (self.wasHosting or false)
    self.wasHosting = hosting
    if changed or not self.checkedOnce then
        self.checkedOnce = true
        self:Refresh()
        if changed then TG:RefreshUnread() end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

-- Invited from anywhere (the game's menus, /invite, another addon): the request is marked Invited, so
-- Decline all doesn't send them the decline message.
local function onInvite(name)
    if not TG.db or type(name) ~= "string" or TG.isSecret(name) or name == "" then return end
    local full = TG.FullName(name)
    local th = full and TG.db.threads[TG.WhisperKey(full)]
    if th and th.req and not th.invited and not th.joined then
        th.invited = time()
        R:Refresh()
    end
end
if C_PartyInfo and C_PartyInfo.InviteUnit then pcall(hooksecurefunc, C_PartyInfo, "InviteUnit", onInvite) end
if InviteUnit then pcall(hooksecurefunc, "InviteUnit", onInvite) end

local f = CreateFrame("Frame")
for _, ev in ipairs({ "LFG_LIST_ACTIVE_ENTRY_UPDATE", "LFG_LIST_APPLICANT_UPDATED", "LFG_LIST_APPLICANT_LIST_UPDATED",
    "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "WHO_LIST_UPDATE", "PLAYER_ENTERING_WORLD" }) do
    pcall(f.RegisterEvent, f, ev)
end
f:SetScript("OnEvent", function(_, event, isLogin, isReload)
    if not TG.db then return end
    if event == "PLAYER_ENTERING_WORLD" and (isLogin or isReload) then R.loginAt = GetTime() end
    if event == "WHO_LIST_UPDATE" then
        R:OnWhoList()
    elseif event == "GROUP_ROSTER_UPDATE" then
        R:CheckGroup()
        R:CheckHosting() -- joining a group, or being made leader, changes whose listing it is
    elseif event == "LFG_LIST_APPLICANT_UPDATED" or event == "LFG_LIST_APPLICANT_LIST_UPDATED" then
        -- these can arrive in bursts: look once, a moment later
        if not R.scanQueued then
            R.scanQueued = true
            C_Timer.After(0.5, function()
                R.scanQueued = false
                R:ScanApplicants()
            end)
        end
    else
        R:CheckHosting()
    end
end)
