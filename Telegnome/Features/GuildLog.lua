-- Telegnome: guild and officer chat saved by the game (1.1.0).
-- Guild and Officer chat are "club" streams; the game keeps their messages on the server, also while you're
-- offline. When you follow Guild or Officer, Telegnome loads what was said while you were away on login and
-- reload (one pop-up says how many you missed), and the last 7 days when you start following.
--   /tg guildlog [officer]          what the game has saved: streams, how many messages, oldest and newest
--   /tg guildlog more [officer]     asks the server for one page of older messages
--   /tg guildlog load [officer]     pages back until it reaches what Telegnome has (7 days at most), then reports
--   /tg guildlog import [officer]   loads like that, then copies the messages into Telegnome
--   /tg guildlog dedupe [officer]   removes copies of the same message
-- Every game call is wrapped in pcall, so a missing API only prints a line.

local _, ns = ...
local TG = ns.TG
local L = { loading = {} }
TG.GuildLog = L

-- The two streams: ctype is the chat type Telegnome follows, stream the club stream type.
L.KINDS = {
    GUILD = { key = "C:GUILD", stream = "Guild", streamNum = 1, label = "Guild" },
    OFFICER = { key = "C:OFFICER", stream = "Officer", streamNum = 2, label = "Officer" },
}
L.ORDER = { "GUILD", "OFFICER" }

local function say(fmt, ...)
    TG:Print(fmt:format(...))
end

local function call(fn, ...)
    if type(fn) ~= "function" then return false, "missing" end
    return pcall(fn, ...)
end

-- %.0f keeps every digit of the epoch (microseconds) and the position; tostring would round them, and
-- %d only takes small whole numbers in the game's Lua (the position is about 10^14).
local function msgKey(id)
    if not (id and id.epoch) then return nil end
    return ("%.0f:%.0f"):format(id.epoch, id.position or 0)
end
L.MsgKey = msgKey

-- Names compared loosely: lower case, no realm, no spaces ("Winterhold Dd-Realm" = "winterholddd").
local function norm(name)
    if not name then return nil end
    return (name:gsub("%-.*$", ""):gsub("%s", ""):lower())
end

-- The club message id of the guild or officer line that just arrived (called from the chat event handler),
-- so a message caught live and the same message loaded later are recognised as one.
function L.LiveId()
    if not (C_Club and C_Club.GetInfoFromLastCommunityChatLine) then return nil end
    local ok, info = pcall(C_Club.GetInfoFromLastCommunityChatLine)
    return ok and info and msgKey(info.messageId) or nil
end

-- A message the game hasn't got the text for yet: its text is the game's "Unknown" placeholder (or a hidden
-- value addons can't read). It isn't copied and isn't marked as done, so a later try gets the real text.
local function placeholder(text)
    if type(text) ~= "string" or (TG.isSecret and TG.isSecret(text)) then return true end
    return text == "" or text == UNKNOWN or text == UNKNOWNOBJECT or text == "Unknown"
end
L.Placeholder = placeholder

-- How far this computer's clock is from the server's (seconds). Live messages are stamped with the computer's
-- clock and saved ones come with the server's time, so saved times get this added (1.2.1). 0 if unknown.
function L.Offset()
    if type(GetServerTime) ~= "function" then return 0 end
    local ok, s = pcall(GetServerTime)
    if not ok or type(s) ~= "number" or s <= 0 then return 0 end
    return time() - s
end

local DUP_WINDOW = 120 -- seconds: same sender and text this close together is the same message
local HIDDEN_WINDOW = 5 -- seconds: a hidden saved message and a live one from the same sender this close

-- Hidden text: the game gives saved guild messages as a code like "|Kw112|k" instead of the text. The game
-- shows the text for it, but only until you log out or reload; after that it shows "Unknown" (1.2.1).
local function hidden(text)
    return type(text) == "string" and text:find("|K", 1, true) ~= nil
end
L.Hidden = hidden

-- Oldest first. Messages from the same second keep their order (table.sort alone would shuffle them).
local function sortByTime(msgs)
    local pos = {}
    for i, m in ipairs(msgs) do pos[m] = i end
    table.sort(msgs, function(x, y)
        local tx, ty = x.t or 0, y.t or 0
        if tx ~= ty then return tx < ty end
        return pos[x] < pos[y]
    end)
end
L.SortByTime = sortByTime

-- The same message? Same club id: yes. Two saved messages with different ids: no (someone wrote the same
-- thing twice). A hidden saved message and a live one not matched yet (no id): same sender, a few seconds
-- apart. Otherwise (a live copy, whose id may be missing): same sender and text, close in time.
local function isDup(a, b)
    if a.cid and a.cid == b.cid then return true end
    if a.saved and b.saved and a.cid and b.cid then return false end
    local ha, hb = hidden(a.text), hidden(b.text)
    if ha ~= hb then
        local plain = ha and b or a
        return not plain.cid and a.from ~= nil and b.from ~= nil and norm(a.from) == norm(b.from)
            and math.abs((a.t or 0) - (b.t or 0)) <= HIDDEN_WINDOW
    end
    return a.text == b.text and math.abs((a.t or 0) - (b.t or 0)) <= DUP_WINDOW
        and (not a.from or not b.from or norm(a.from) == norm(b.from))
end
L.IsDup = isDup

-- Two copies of one message: the one kept gets the club id and the readable text.
local function merge(keep, other)
    keep.cid = keep.cid or other.cid
    if hidden(keep.text) and not hidden(other.text) then keep.text = other.text end
end

local function kindOf(kind)
    return L.KINDS[kind or "GUILD"] and (kind or "GUILD") or "GUILD"
end

-- Removes copies of the same message (left by earlier test builds): a loaded copy of a message that is
-- already there, live or loaded. Returns how many were removed.
function L:Dedupe(th)
    if type(th) == "string" then th = TG.db.threads[self.KINDS[kindOf(th)].key] end
    th = th or TG.db.threads[self.KINDS.GUILD.key]
    if not th then return 0 end
    local keep, removed = {}, 0
    for _, m in ipairs(th.msgs) do
        local dup = false
        -- a copied "Unknown": removed, and forgotten as loaded so the real message comes in next time
        if m.saved and not m.sys and placeholder(m.text) then
            dup = true
            if m.cid and th.clubSeen then th.clubSeen[m.cid] = nil end
        end
        -- a copy needs at least one saved message in the pair: two live ones are someone repeating themselves
        if not dup and not m.sys then
            for i = #keep, 1, -1 do
                local k = keep[i]
                if (m.t or 0) - (k.t or 0) > DUP_WINDOW then break end
                if not k.sys and (m.saved or k.saved) and isDup(m, k) then
                    merge(k, m)
                    dup = true
                    break
                end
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

-- The guild club and the stream for this kind. Officer chat is only there for officers.
function L:Find(kind)
    local k = self.KINDS[kindOf(kind)]
    if not C_Club then return nil, nil, "C_Club isn't available." end
    local ok, clubId = call(C_Club.GetGuildClubId)
    if not ok or not clubId then return nil, nil, "No guild club (not in a guild, or not loaded yet)." end
    local ok2, streams = call(C_Club.GetStreams, clubId)
    if not ok2 or type(streams) ~= "table" or #streams == 0 then
        return clubId, nil, "The guild club has no streams yet.", streams
    end
    local want = Enum and Enum.ClubStreamType and Enum.ClubStreamType[k.stream] or k.streamNum
    for _, st in ipairs(streams) do
        if st.streamType == want then return clubId, st.streamId, nil, streams end
    end
    if kindOf(kind) == "GUILD" then return clubId, streams[1].streamId, nil, streams end
    return clubId, nil, "No " .. k.label .. " stream (only officers can read it).", streams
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

-- The message's time on this computer's clock, like live messages.
local function stamp(m)
    return math.floor((m.messageId.epoch or 0) / 1000000) + L.Offset()
end

-- A live guild or officer message that was already loaded from the saved history (it came in as a saved
-- message a moment before the chat event): true means don't add it again.
function L:IsCopy(key, text, from, cid)
    local th = TG.db.threads[key]
    if not th then return false end
    local live = { t = time(), text = text, from = from, cid = cid }
    for i = #th.msgs, 1, -1 do
        local x = th.msgs[i]
        if (x.t or 0) < live.t - DUP_WINDOW then break end
        if x.saved and not x.sys and isDup(x, live) then
            if hidden(x.text) then
                merge(x, live) -- the saved copy gets the readable text
                TG.UI:Reload(key)
            end
            return true
        end
    end
    return false
end

-- Hidden saved messages from an earlier session now show as "Unknown": removed and forgotten as loaded, so
-- loading the history again brings them back with codes that work in this session. Returns how many.
function L:DropHidden(th)
    local keep, removed = {}, 0
    for _, m in ipairs(th.msgs) do
        if m.saved and not m.sys and hidden(m.text) then
            removed = removed + 1
            if m.cid and th.clubSeen then th.clubSeen[m.cid] = nil end
            -- the next load has to reach back to here, also past messages that are still in the chat
            if m.t then th.clubFrom = math.min(th.clubFrom or m.t, m.t) end
        else
            keep[#keep + 1] = m
        end
    end
    if removed > 0 then th.msgs = keep end
    return removed
end

-- Saved messages loaded before 1.2.1 have the server's time: move them to this computer's clock (once),
-- then remove the copies that this shows up.
function L:FixTimes(th)
    if th.timeFix121 then return 0 end
    th.timeFix121 = true
    local off = L.Offset()
    if off ~= 0 then
        for _, m in ipairs(th.msgs) do
            if m.saved and not m.lt then m.t = (m.t or 0) + off end
        end
        sortByTime(th.msgs)
    end
    return self:Dedupe(th)
end

function L:Report(kind)
    kind = kindOf(kind)
    local label = self.KINDS[kind].label
    local clubId, streamId, err, streams = self:Find(kind)
    say("Guild log (%s): club %s%s", label, tostring(clubId), self.loading[kind] and " (loading now)" or "")
    if self["last" .. kind] then say("  last load: %s", self["last" .. kind]) end
    if type(streams) == "table" then
        for _, st in ipairs(streams) do
            say("  stream %s \"%s\" type %s", tostring(st.streamId), tostring(st.name), tostring(st.streamType))
        end
    end
    if err then say("  %s", err) return end
    local msgs, nRanges = self:Messages(clubId, streamId)
    local unread = 0
    for _, m in ipairs(msgs) do if not m.destroyed and placeholder(m.content) then unread = unread + 1 end end
    say("  using stream %s: %d message range(s), %d message(s) downloaded, %d without their text yet",
        tostring(streamId), nRanges, #msgs, unread)
    if #msgs == 0 then
        say("  Nothing yet. Try /tg guildlog load%s.", kind == "OFFICER" and " officer" or "")
        return
    end
    say("  oldest %s, newest %s", date("%Y-%m-%d %H:%M", stamp(msgs[1])), date("%Y-%m-%d %H:%M", stamp(msgs[#msgs])))
    for i = math.max(1, #msgs - 2), #msgs do
        local m = msgs[i]
        local who = m.author and m.author.name or "?"
        local text = m.destroyed and "(deleted)"
            or (TG.isSecret and TG.isSecret(m.content) and "(hidden text)") or tostring(m.content or "")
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

function L:RequestMore(kind)
    local clubId, streamId, err = self:Find(kind)
    if err then say("Guild log: %s", err) return end
    local ok, res, n = self:RequestPage(clubId, streamId)
    say("Guild log: asked for 100 messages before the oldest of %d (%s). Run /tg guildlog in a few seconds.",
        n, ok and tostring(res) or ("failed: " .. tostring(res)))
end

L.MAX_PAGES = 15     -- up to about 1500 messages per load
L.MAX_DAYS = 7       -- never page back further than this

-- Stops a running load (the chat unfollowed, or a new load replaces it).
function L:Cancel(kind)
    self.loading[kindOf(kind)] = nil
end

-- Pages back until the saved messages reach what Telegnome already has (or MAX_DAYS / MAX_PAGES), then
-- calls done. verbose prints each step. Returns false when the stream can't be found.
function L:Load(kind, verbose, done, replace)
    kind = kindOf(kind)
    local running = self.loading[kind]
    if running and (replace or GetTime() - (running.started or 0) > 120) then running = nil end
    if running then if verbose then say("Guild log: already loading.") end return end
    local clubId, streamId, err = self:Find(kind)
    if err then
        if verbose then say("Guild log: %s", err) end
        return false
    end
    local th = TG.db.threads[self.KINDS[kind].key]
    local have = 0
    if th then
        for _, m in ipairs(th.msgs) do
            if not m.sys and (m.t or 0) > have then have = m.t end
        end
    end
    local floor = time() - self.MAX_DAYS * 86400
    -- hidden messages taken out at login are further back than the newest one you have
    if th and th.clubFrom then have = math.min(have, th.clubFrom) end
    local stopAt = math.max(have - 60, floor)
    local job = { clubId = clubId, streamId = streamId, pages = 0, last = -1, done = done, started = GetTime() }
    self.loading[kind] = job

    local function finish(why)
        if self.loading[kind] ~= job then return end
        self.loading[kind] = nil
        local okM, msgs = pcall(self.Messages, self, clubId, streamId)
        if not okM then msgs = {} end
        local line = ("%d message(s) after %d page(s) (%s), %s"):format(#msgs, job.pages, why, date("%H:%M:%S"))
        if verbose then say("Guild log: %s", line) end
        -- back to where the hidden ones were taken out, or as far as it goes: done with that. When the server
        -- didn't answer in time, the next login tries again.
        if th and th.clubFrom and (th.clubFrom < floor or (#msgs > 0 and (stamp(msgs[1]) <= th.clubFrom + 60
            or why == "page limit" or (why == "no older messages" and not job.timedOut)))) then
            th.clubFrom = nil
        end
        if job.done then
            local ok, e = pcall(job.done, msgs)
            if not ok then line = line .. "; import failed: " .. tostring(e) end
            if not ok and verbose then say("Guild log: import failed: %s", tostring(e)) end
        end
        self["last" .. kind] = line
    end

    local step, body
    -- an error must not leave the load stuck (it would block every later load), so it ends the job
    step = function()
        if self.loading[kind] ~= job then return end
        local ok, e = pcall(body)
        if not ok then finish("error: " .. tostring(e)) end
    end
    body = function()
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
                if self.loading[kind] == job and job.waiting == page then
                    job.waiting, job.timedOut = nil, true
                    step()
                end
            end)
        end
    end
    job.step = step
    step()
    return true
end

function L:OnHistory(clubId, streamId)
    for _, job in pairs(self.loading) do
        if job.clubId == clubId and job.streamId == streamId and job.waiting then
            job.waiting, job.timedOut = nil, nil
            C_Timer.After(0.2, job.step)
        end
    end
end

-- Just started following Guild or Officer: load the saved messages (up to 7 days) quietly, no pop-up.
function L:OnFollow(kind)
    kind = kindOf(kind)
    if self.importing or (TG.db.settings.guildHistory == false) then return end
    -- next frame: the Follow click finishes (and its panel refreshes) whatever happens here
    C_Timer.After(0, function()
        if not TG.db.threads[self.KINDS[kind].key] then return end
        self:Load(kind, false, function() self:Import(kind, true) end, true)
    end)
end

local function lastTime(th)
    local last = 0
    for _, m in ipairs(th.msgs) do
        if not m.sys and (m.t or 0) > last then last = m.t end
    end
    return last
end

-- On login and reload: for each followed kind, load what was said while you were away, one after the
-- other, then one pop-up with the missed counts.
function L:AutoLoad()
    local s = TG.db and TG.db.settings
    if not (s and s.guildHistory ~= false) then return end
    local todo = {}
    for _, kind in ipairs(self.ORDER) do
        local th = TG.db.threads[self.KINDS[kind].key]
        if th then
            local flag = "deduped120"
            -- before dropping: what comes back isn't "missed". Kept in the chat, because this can run twice
            -- in one login (guild not loaded yet), and the second time the dropped ones no longer count.
            th.clubLast = math.max(th.clubLast or 0, lastTime(th))
            local last = th.clubLast
            local removed = self:DropHidden(th) -- every login and reload: old codes no longer work
            if not th[flag] then -- copies left by the test builds, and copied "Unknown" messages
                th[flag] = true
                removed = removed + self:Dedupe(th)
            end
            removed = removed + self:FixTimes(th) -- once: saved times to this computer's clock, then copies
            if removed > 0 then TG.UI:Reload(self.KINDS[kind].key) end
            todo[#todo + 1] = { kind = kind, last = last }
        end
    end
    if #todo == 0 then return end
    local missed, i, waitStreams = {}, 0, false
    local nextKind
    nextKind = function()
        i = i + 1
        local item = todo[i]
        if not item then
            if waitStreams and not self.retried then
                self.retried = true
                self.waitStreams = true -- streams not loaded yet: try again on CLUB_STREAMS_LOADED
            end
            return self:Announce(missed)
        end
        local started = self:Load(item.kind, false, function()
            missed[item.kind] = self:Missed(item.kind, self:Import(item.kind, true), item.last)
            nextKind()
        end)
        if started == false then
            if item.kind == "GUILD" then waitStreams = true end
            nextKind()
        elseif started == nil then
            nextKind() -- already loading (a follow just started one)
        end
    end
    nextKind()
end

-- The messages newer than the last one you had, not counting your own, are what you missed. They count as
-- unread. Returns how many.
function L:Missed(kind, added, last)
    local key = self.KINDS[kind].key
    local th = TG.db.threads[key]
    local n = 0
    for _, m in ipairs(added or {}) do
        if not m.out and (m.t or 0) > last then n = n + 1 end
    end
    if n == 0 or not th then return 0 end
    if not TG.UI:IsViewing(key) then th.unread = (th.unread or 0) + n end
    TG.UI:RefreshList()
    TG:RefreshUnread()
    return n
end

-- One pop-up for both: "5 new messages in Guild and 2 in Officer while you were away." Click opens the chat
-- with new messages (Guild first). A chat line if pop-ups are off.
function L:Announce(missed)
    local g, o = missed.GUILD or 0, missed.OFFICER or 0
    if g + o == 0 then return end
    local function count(n) return ("%d new message%s"):format(n, n == 1 and "" or "s") end
    local what
    if g > 0 and o > 0 then
        what = count(g) .. " in Guild and " .. o .. " in Officer"
    elseif g > 0 then
        what = count(g) .. " in Guild"
    else
        what = count(o) .. " in Officer"
    end
    local open = self.KINDS[g > 0 and "GUILD" or "OFFICER"].key
    local title = (g > 0 and o > 0) and "Guild and Officer chat" or (g > 0 and "Guild chat" or "Officer chat")
    local shown = TG.Toast and TG.Toast:Notice("|cffffd100" .. title .. "|r",
        what .. " while you were away. Click to read.", function() TG.UI:Open(open) end)
    if not shown then say("%s while you were away.", what:gsub("^%l", string.upper)) end
end

-- Messages whose text wasn't there yet: try again after 10 seconds, then 1 and 5 minutes. New text for
-- a message (CLUB_MESSAGE_UPDATED) also tries again. What arrives this way comes in quietly.
L.RETRY = { 10, 60, 300 }
function L:RetryLater(kind)
    self.retries = self.retries or {}
    local n = (self.retries[kind] or 0) + 1
    if n > #self.RETRY then return end
    self.retries[kind] = n
    C_Timer.After(self.RETRY[n], function()
        if TG.db.threads[self.KINDS[kind].key] and (self.pending or {})[kind] then
            self:Import(kind, true)
        end
    end)
end

-- Hidden saved messages are drawn by the game from their code. The newest ones can get their code before
-- the game has their text, and then show "Unknown" until drawn again (1.3.0). So Guild or Officer chat is
-- drawn again when the game updates a message, and 10 seconds and 1 minute after loading hidden messages.
local function hasHidden(th)
    for i = #th.msgs, 1, -1 do
        local m = th.msgs[i]
        if m.saved and hidden(m.text) then return true end
    end
    return false
end
L.HasHidden = hasHidden

function L:Redraw(kind)
    local key = self.KINDS[kind].key
    if TG.db.threads[key] then TG.UI:Reload(key) end
end

L.REDRAW = { 10, 60 }
function L:ScheduleRedraw(kind)
    self.redrawToken = self.redrawToken or {}
    local token = (self.redrawToken[kind] or 0) + 1
    self.redrawToken[kind] = token
    for _, delay in ipairs(self.REDRAW) do
        C_Timer.After(delay, function()
            if self.redrawToken[kind] == token then self:Redraw(kind) end
        end)
    end
end

function L:OnMessageUpdated(clubId, streamId)
    for _, kind in ipairs(self.ORDER) do
        local th = TG.db.threads[self.KINDS[kind].key]
        if th and hasHidden(th) and not (self.redrawQueued or {})[kind] then
            local c, st = self:Find(kind)
            if c == clubId and st == streamId then
                self.redrawQueued = self.redrawQueued or {}
                self.redrawQueued[kind] = true
                C_Timer.After(1, function()
                    self.redrawQueued[kind] = nil
                    self:Redraw(kind)
                end)
            end
        end
    end
    for _, kind in ipairs(self.ORDER) do
        if (self.pending or {})[kind] and self.pending[kind] > 0 and TG.db.threads[self.KINDS[kind].key] then
            local c, st = self:Find(kind)
            if c == clubId and st == streamId and not self.updateQueued then
                self.updateQueued = true
                C_Timer.After(2, function()
                    self.updateQueued = nil
                    self:Import(kind, true)
                end)
            end
        end
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
pcall(ev.RegisterEvent, ev, "CLUB_MESSAGE_HISTORY_RECEIVED")
pcall(ev.RegisterEvent, ev, "CLUB_STREAMS_LOADED")
pcall(ev.RegisterEvent, ev, "CLUB_MESSAGE_UPDATED")
ev:SetScript("OnEvent", function(_, event, a, b, c)
    if event == "PLAYER_ENTERING_WORLD" then
        if a or b then C_Timer.After(5, function() L:AutoLoad() end) end -- initial login or reload
    elseif event == "CLUB_MESSAGE_HISTORY_RECEIVED" then
        L:OnHistory(a, b)
    elseif event == "CLUB_MESSAGE_UPDATED" then
        L:OnMessageUpdated(a, b)
    elseif event == "CLUB_STREAMS_LOADED" and L.waitStreams then
        L.waitStreams = nil
        C_Timer.After(1, function() L:AutoLoad() end)
    end
end)

-- Copies the loaded messages into the chat with their real times. A message is skipped when it is already
-- there: same club id (live messages carry it), already copied before, or the same sender and text within
-- 2 minutes of a live copy. Returns the copied messages.
function L:Import(kind, quiet)
    kind = kindOf(kind)
    local k = self.KINDS[kind]
    local clubId, streamId, err = self:Find(kind)
    if err then if not quiet then say("Guild log: %s", err) end return {} end
    if TG.Demo and TG.Demo.on then return {} end -- never into the sample conversations
    local msgs = self:Messages(clubId, streamId)
    if #msgs == 0 then if not quiet then say("Guild log: nothing downloaded yet.") end return {} end

    if not TG.db.threads[k.key] then
        if quiet then return {} end -- unfollowed while loading: leave it unfollowed
        self.importing = true -- following from here: don't start a second load
        TG.Channels:Follow(kind)
        self.importing = nil
    end
    local th = TG.db.threads[k.key]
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
    local added, pending = {}, 0
    for _, m in ipairs(msgs) do
        local id = msgKey(m.messageId)
        local waiting = id and not seen[id] and not have[id] and not m.destroyed and placeholder(m.content)
        if waiting then pending = pending + 1 end
        if id and not waiting and not seen[id] and not have[id] and not m.destroyed then
            local t = stamp(m)
            seen[id] = t
            local a = m.author or {}
            local msg = {
                t = t, text = m.content, cls = classFile(a.classID), cid = id, saved = true, lt = true,
                from = a.name and (Ambiguate and Ambiguate(a.name, "short") or a.name) or nil,
                out = (a.isSelf or (me and a.guid == me)) or nil,
            }
            local dup = false
            for _, x in ipairs(th.msgs) do
                if not x.sys and isDup(x, msg) then
                    merge(x, msg) -- a live copy gets the id, so it is matched only once
                    dup = true
                    break
                end
            end
            if not dup then
                th.msgs[#th.msgs + 1] = msg
                added[#added + 1] = msg
            end
        end
    end
    sortByTime(th.msgs)
    local max = TG.db.settings.maxPerThread or 200
    while #th.msgs > max do table.remove(th.msgs, 1) end

    if not quiet then
        say("Guild log: copied %d of %d saved message(s) into %s.", #added, #msgs, k.label)
        if pending > 0 then
            say("  %d message(s) don't have their text from the game yet; trying again shortly.", pending)
        end
    end
    self.pending = self.pending or {}
    self.pending[kind] = pending
    if pending > 0 then self:RetryLater(kind) end
    if #added > 0 then
        TG.UI:Reload(k.key) -- they go in between the others, so the whole chat is drawn again
        TG:RefreshUnread()
        for _, m in ipairs(added) do
            if hidden(m.text) then self:ScheduleRedraw(kind) break end
        end
    end
    if TG.Channels.RefreshPanel then TG.Channels:RefreshPanel() end
    return added
end

-- "/tg guildlog", "/tg guildlog import", "/tg guildlog import officer", "/tg guildlog officer".
function L:Command(arg)
    local words = {}
    for w in (arg or ""):lower():gmatch("%S+") do words[#words + 1] = w end
    local kind = "GUILD"
    if words[#words] == "officer" then kind = "OFFICER" table.remove(words) end
    local verb = words[1] or ""
    if verb == "more" then self:RequestMore(kind)
    elseif verb == "load" then self:Load(kind, true, function() self:Report(kind) end)
    elseif verb == "import" then self:Load(kind, true, function() self:Import(kind) end)
    elseif verb == "dedupe" then say("Guild log: removed %d copied message(s).", self:Dedupe(kind))
    else self:Report(kind) end
end
