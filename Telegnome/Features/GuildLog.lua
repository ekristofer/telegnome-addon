-- Telegnome: guild chat history saved by the game (1.0.1).
-- Guild chat is a "club" stream; the game keeps its messages on the server, also while you're offline.
--   /tg guildlog          what the game has saved: streams, how many messages, oldest and newest
--   /tg guildlog more     asks the server for one page of older messages (they arrive a moment later)
--   /tg guildlog load     pages back until it reaches what Telegnome has (7 days at most), then reports
--   /tg guildlog import   loads like that, then copies the messages into Telegnome's Guild chat
--   /tg guildlog dedupe   removes copies of the same message
-- On login and reload it loads and imports by itself when you follow Guild (setting guildHistory),
-- and says how many guild messages you missed. Following Guild loads the last 7 days quietly.
-- Every game call is wrapped in pcall, so a missing API only prints a line.

local _, ns = ...
local TG = ns.TG
local L = {}
TG.GuildLog = L

local KEY = "C:GUILD"

local function say(fmt, ...)
    TG:Print(fmt:format(...))
end

local function call(fn, ...)
    if type(fn) ~= "function" then return false, "missing" end
    return pcall(fn, ...)
end

-- %.0f keeps every digit of the epoch (microseconds); tostring would round it.
local function msgKey(id)
    if not (id and id.epoch) then return nil end
    return ("%.0f:%d"):format(id.epoch, id.position or 0)
end
L.MsgKey = msgKey

-- Names compared loosely: lower case, no realm, no spaces ("Winterhold Dd-Realm" = "winterholddd").
local function norm(name)
    if not name then return nil end
    return (name:gsub("%-.*$", ""):gsub("%s", ""):lower())
end

-- The club message id of the guild line that just arrived (called from the CHAT_MSG_GUILD handler),
-- so a message caught live and the same message loaded later are recognised as one.
function L.LiveId()
    if not (C_Club and C_Club.GetInfoFromLastCommunityChatLine) then return nil end
    local ok, info = pcall(C_Club.GetInfoFromLastCommunityChatLine)
    return ok and info and msgKey(info.messageId) or nil
end

local DUP_WINDOW = 600 -- seconds: same sender and text this close together is the same message

local function isDup(a, b)
    return a.text == b.text and math.abs((a.t or 0) - (b.t or 0)) <= DUP_WINDOW
        and (not a.from or not b.from or norm(a.from) == norm(b.from))
end

-- Removes copies of the same guild message (left by earlier test builds): a loaded copy of a message
-- that is already there, live or loaded. Returns how many were removed.
function L:Dedupe(th)
    th = th or TG.db.threads[KEY]
    if not th then return 0 end
    local keep, removed = {}, 0
    for _, m in ipairs(th.msgs) do
        local dup = false
        if m.saved and not m.sys then
            for i = #keep, 1, -1 do
                local k = keep[i]
                if (m.t or 0) - (k.t or 0) > DUP_WINDOW then break end
                if not k.sys and (m.cid and k.cid and m.cid == k.cid or isDup(m, k)) then dup = true break end
            end
        end
        if dup then removed = removed + 1 else keep[#keep + 1] = m end
    end
    if removed > 0 then th.msgs = keep end
    return removed
end

local function classFile(classID)
    if not classID then return nil end
    if C_CreatureInfo and C_CreatureInfo.GetClassInfo then
        local ok, info = pcall(C_CreatureInfo.GetClassInfo, classID)
        if ok and info then return info.classFile end
    end
    if GetClassInfo then
        local ok, _, file = pcall(GetClassInfo, classID)
        if ok then return file end
    end
end

-- The guild club and its main (not officer) stream.
function L:Find()
    if not C_Club then return nil, nil, "C_Club isn't available." end
    local ok, clubId = call(C_Club.GetGuildClubId)
    if not ok or not clubId then return nil, nil, "No guild club (not in a guild, or not loaded yet)." end
    local ok2, streams = call(C_Club.GetStreams, clubId)
    if not ok2 or type(streams) ~= "table" or #streams == 0 then
        return clubId, nil, "The guild club has no streams yet.", streams
    end
    local guildType = Enum and Enum.ClubStreamType and Enum.ClubStreamType.Guild
    local pick
    for _, st in ipairs(streams) do
        if guildType and st.streamType == guildType then pick = st break end
    end
    pick = pick or streams[1]
    return clubId, pick.streamId, nil, streams
end

-- Every downloaded message in the stream, oldest first.
function L:Messages(clubId, streamId)
    local out = {}
    local ok, ranges = call(C_Club.GetMessageRanges, clubId, streamId)
    if not ok or type(ranges) ~= "table" then return out, 0 end
    for _, r in ipairs(ranges) do
        local ok2, msgs = call(C_Club.GetMessagesInRange, clubId, streamId, r.oldestMessageId, r.newestMessageId)
        if ok2 and type(msgs) == "table" then
            for _, m in ipairs(msgs) do out[#out + 1] = m end
        end
    end
    table.sort(out, function(a, b)
        local ea, eb = a.messageId.epoch, b.messageId.epoch
        if ea ~= eb then return ea < eb end
        return (a.messageId.position or 0) < (b.messageId.position or 0)
    end)
    return out, #ranges
end

local function stamp(m)
    return math.floor((m.messageId.epoch or 0) / 1000000)
end

function L:Report()
    local clubId, streamId, err, streams = self:Find()
    say("Guild log: club %s", tostring(clubId))
    if type(streams) == "table" then
        for _, st in ipairs(streams) do
            say("  stream %s \"%s\" type %s", tostring(st.streamId), tostring(st.name), tostring(st.streamType))
        end
    end
    if err then say("  %s", err) return end
    local msgs, nRanges = self:Messages(clubId, streamId)
    say("  using stream %s: %d message range(s), %d message(s) downloaded", tostring(streamId), nRanges, #msgs)
    if #msgs == 0 then
        say("  Nothing yet. Try /tg guildlog load.")
        return
    end
    say("  oldest %s, newest %s", date("%Y-%m-%d %H:%M", stamp(msgs[1])), date("%Y-%m-%d %H:%M", stamp(msgs[#msgs])))
    for i = math.max(1, #msgs - 2), #msgs do
        local m = msgs[i]
        local who = m.author and m.author.name or "?"
        local text = m.destroyed and "(deleted)" or tostring(m.content or "")
        say("  %s %s: %s", date("%H:%M", stamp(m)), who, text:sub(1, 80))
    end
end

-- One page: up to 100 messages older than the oldest one downloaded so far. The game answers with
-- CLUB_MESSAGE_HISTORY_RECEIVED; when it already has them it returns true and sends nothing.
function L:RequestPage(clubId, streamId)
    if C_Club.FocusStream then pcall(C_Club.FocusStream, clubId, streamId) end
    local msgs = self:Messages(clubId, streamId)
    local oldest = msgs[1] and msgs[1].messageId or nil
    local ok, res = call(C_Club.RequestMoreMessagesBefore, clubId, streamId, oldest, 100)
    return ok, res, #msgs
end

function L:RequestMore()
    local clubId, streamId, err = self:Find()
    if err then say("Guild log: %s", err) return end
    local ok, res, n = self:RequestPage(clubId, streamId)
    say("Guild log: asked for 100 messages before the oldest of %d (%s). Run /tg guildlog in a few seconds.",
        n, ok and tostring(res) or ("failed: " .. tostring(res)))
end

L.MAX_PAGES = 15     -- up to about 1500 messages per load
L.MAX_DAYS = 7       -- never page back further than this

-- Pages back until the saved messages reach what Telegnome already has (or MAX_DAYS / MAX_PAGES), then
-- copies them in. verbose prints each step; otherwise it only prints if something was copied.
function L:Load(verbose, done)
    if self.loading then if verbose then say("Guild log: already loading.") end return end
    local clubId, streamId, err = self:Find()
    if err then
        if verbose then say("Guild log: %s", err) end
        return false
    end
    local th = TG.db.threads[KEY]
    local have = 0
    if th then
        for _, m in ipairs(th.msgs) do
            if not m.sys and (m.t or 0) > have then have = m.t end
        end
    end
    local floor = time() - self.MAX_DAYS * 86400
    local stopAt = math.max(have - 60, floor)
    local job = { clubId = clubId, streamId = streamId, pages = 0, last = -1, verbose = verbose, done = done }
    self.loading = job

    local function finish(why)
        if self.loading ~= job then return end
        self.loading = nil
        local msgs = self:Messages(clubId, streamId)
        if verbose then
            say("Guild log: %d message(s) after %d page(s) (%s).", #msgs, job.pages, why)
        end
        if job.done then job.done(msgs) end
    end

    local step
    step = function()
        if self.loading ~= job then return end
        local msgs = self:Messages(clubId, streamId)
        local n = #msgs
        if n > 0 and stamp(msgs[1]) <= stopAt then return finish("reached the messages you already have") end
        if n == job.last then return finish("no older messages") end
        if job.pages >= self.MAX_PAGES then return finish("page limit") end
        job.last = n
        job.pages = job.pages + 1
        local ok, already = self:RequestPage(clubId, streamId)
        if not ok then return finish("request failed") end
        if verbose then say("  page %d: %d message(s) so far", job.pages, n) end
        local page = job.pages
        job.waiting = page
        if already then
            C_Timer.After(0, step)
        else
            -- the answer comes as an event; if it never does, carry on after 5 seconds
            C_Timer.After(5, function()
                if self.loading == job and job.waiting == page then job.waiting = nil step() end
            end)
        end
    end
    job.step = step
    step()
    return true
end

function L:OnHistory(clubId, streamId)
    local job = self.loading
    if job and job.clubId == clubId and job.streamId == streamId and job.waiting then
        job.waiting = nil
        C_Timer.After(0.2, job.step)
    end
end

-- On login and reload, when you follow Guild: load what was said while you were away.
-- Just started following Guild: load the saved messages (up to 7 days) quietly, no pop-up.
function L:OnFollow()
    if self.importing or (TG.db.settings.guildHistory == false) then return end
    self:Load(false, function() self:Import(true) end)
end

function L:AutoLoad()
    local s = TG.db and TG.db.settings
    local th = TG.db and TG.db.threads[KEY]
    if not (s and s.guildHistory ~= false and th) then return end
    if not th.deduped101 then -- copies left by the 1.0.1 test builds
        th.deduped101 = true
        if self:Dedupe(th) > 0 then TG.UI:OnThreadUpdated(KEY, false) end
    end
    local last = 0
    for _, m in ipairs(th.msgs) do
        if not m.sys and (m.t or 0) > last then last = m.t end
    end
    local started = self:Load(false, function()
        local added = self:Import(true)
        self:Announce(added, last)
    end)
    if started == false and not self.retried then
        self.retried = true
        self.waitStreams = true -- streams not loaded yet: try again on CLUB_STREAMS_LOADED
    end
end

-- After login: the messages newer than the last one you had, not counting your own, are what you missed.
-- They count as unread, and a pop-up says how many (a chat line if pop-ups are off).
function L:Announce(added, last)
    local th = TG.db.threads[KEY]
    local missed = 0
    for _, m in ipairs(added or {}) do
        if not m.out and (m.t or 0) > last then missed = missed + 1 end
    end
    if missed == 0 or not th then return end
    if not TG.UI:IsViewing(KEY) then th.unread = (th.unread or 0) + missed end
    TG.UI:OnThreadUpdated(KEY, false)
    TG:RefreshUnread()
    local body = ("%d new message%s while you were away. Click to read."):format(missed, missed == 1 and "" or "s")
    local shown = TG.Toast and TG.Toast:Notice("|cffffd100Guild chat|r", body, function()
        TG.UI:Show()
        TG.UI:Select(KEY)
    end)
    if not shown then say("Guild chat: %d new message%s while you were away.", missed, missed == 1 and "" or "s") end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
pcall(ev.RegisterEvent, ev, "CLUB_MESSAGE_HISTORY_RECEIVED")
pcall(ev.RegisterEvent, ev, "CLUB_STREAMS_LOADED")
ev:SetScript("OnEvent", function(_, event, a, b, c)
    if event == "PLAYER_ENTERING_WORLD" then
        if a or b then C_Timer.After(5, function() L:AutoLoad() end) end -- initial login or reload
    elseif event == "CLUB_MESSAGE_HISTORY_RECEIVED" then
        L:OnHistory(a, b)
    elseif event == "CLUB_STREAMS_LOADED" and L.waitStreams then
        L.waitStreams = nil
        C_Timer.After(1, function() L:AutoLoad() end)
    end
end)

-- Copies the saved messages into the Guild chat with their real times. Skips ones already copied
-- (by message id) and ones Telegnome caught live (same sender and text within a minute).
-- Copies the loaded messages into the Guild chat with their real times. A message is skipped when it is
-- already there: same club id (live messages carry it), already copied before, or the same sender and text
-- within 10 minutes. Returns the copied messages.
function L:Import(quiet)
    local clubId, streamId, err = self:Find()
    if err then if not quiet then say("Guild log: %s", err) end return {} end
    local msgs = self:Messages(clubId, streamId)
    if #msgs == 0 then if not quiet then say("Guild log: nothing downloaded yet.") end return {} end

    if not TG.db.threads[KEY] then
        self.importing = true -- following from here: don't start a second load
        TG.Channels:Follow("GUILD")
        self.importing = nil
    end
    local th = TG.db.threads[KEY]
    if th.clubSeenV ~= 2 then th.clubSeen, th.clubSeenV = {}, 2 end -- keys from older builds were rounded
    local seen = th.clubSeen
    local now = time()
    for id, t in pairs(seen) do
        if type(t) ~= "number" or t < now - 8 * 86400 then seen[id] = nil end
    end

    local have = {}
    for _, m in ipairs(th.msgs) do
        if m.cid then have[m.cid] = true end
    end

    local me = UnitGUID and UnitGUID("player")
    local added = {}
    for _, m in ipairs(msgs) do
        local id = msgKey(m.messageId)
        if id and not seen[id] and not have[id] and not m.destroyed and m.content and m.content ~= "" then
            local t = stamp(m)
            seen[id] = t
            local a = m.author or {}
            local msg = {
                t = t, text = m.content, cls = classFile(a.classID), cid = id, saved = true,
                from = a.name and (Ambiguate and Ambiguate(a.name, "short") or a.name) or nil,
                out = (a.isSelf or (me and a.guid == me)) or nil,
            }
            local dup = false
            for _, x in ipairs(th.msgs) do
                if not x.sys and isDup(x, msg) then dup = true break end
            end
            if not dup then
                th.msgs[#th.msgs + 1] = msg
                added[#added + 1] = msg
            end
        end
    end
    table.sort(th.msgs, function(x, y) return (x.t or 0) < (y.t or 0) end)
    local max = TG.db.settings.maxPerThread or 200
    while #th.msgs > max do table.remove(th.msgs, 1) end

    if not quiet then
        say("Guild log: copied %d of %d saved message(s) into Guild.", #added, #msgs)
    end
    if #added > 0 then
        TG.UI:OnThreadUpdated(KEY, false)
        TG:RefreshUnread()
    end
    return added
end

function L:Command(arg)
    arg = (arg or ""):lower()
    if arg == "more" then self:RequestMore()
    elseif arg == "load" then self:Load(true, function() self:Report() end)
    elseif arg == "import" then self:Load(true, function() self:Import() end)
    elseif arg == "dedupe" then say("Guild log: removed %d copied message(s).", self:Dedupe())
    else self:Report() end
end
