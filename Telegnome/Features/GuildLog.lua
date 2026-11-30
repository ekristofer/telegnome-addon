-- Telegnome: guild chat history saved by the game (test, 1.0.1).
-- Guild chat is a "club" stream; the game keeps its messages on the server, also while you're offline.
--   /tg guildlog          what the game has saved: streams, how many messages, oldest and newest
--   /tg guildlog more     asks the server for older messages (they arrive a moment later)
--   /tg guildlog import   copies the saved messages into Telegnome's Guild chat (follows Guild if needed)
-- Nothing runs on its own yet. Every game call is wrapped in pcall, so a missing API only prints a line.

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

local function msgKey(id)
    return id and (tostring(id.epoch) .. ":" .. tostring(id.position)) or nil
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
        say("  Nothing yet. Try /tg guildlog more, wait a few seconds and run /tg guildlog again.")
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

function L:RequestMore()
    local clubId, streamId, err = self:Find()
    if err then say("Guild log: %s", err) return end
    if C_Club.FocusStream then pcall(C_Club.FocusStream, clubId, streamId) end
    local ok, res = call(C_Club.RequestMoreMessagesBefore, clubId, streamId, nil, 100)
    say("Guild log: asked for older messages (%s). Run /tg guildlog in a few seconds.",
        ok and tostring(res) or ("failed: " .. tostring(res)))
end

-- Copies the saved messages into the Guild chat with their real times. Skips ones already copied
-- (by message id) and ones Telegnome caught live (same sender and text within a minute).
function L:Import()
    local clubId, streamId, err = self:Find()
    if err then say("Guild log: %s", err) return end
    local msgs = self:Messages(clubId, streamId)
    if #msgs == 0 then say("Guild log: nothing downloaded yet. Try /tg guildlog more first.") return end

    if not TG.db.threads[KEY] then TG.Channels:Follow("GUILD") end
    local th = TG.db.threads[KEY]
    th.clubSeen = th.clubSeen or {}

    local live = {}
    for _, m in ipairs(th.msgs) do
        if not m.sys and m.text then live[#live + 1] = m end
    end
    local function caughtLive(t, from, text)
        for _, m in ipairs(live) do
            if m.text == text and math.abs((m.t or 0) - t) <= 60 and (not from or not m.from or m.from == from) then
                return true
            end
        end
    end

    local me = UnitGUID and UnitGUID("player")
    local added = 0
    for _, m in ipairs(msgs) do
        local id = msgKey(m.messageId)
        if id and not th.clubSeen[id] and not m.destroyed and m.content and m.content ~= "" then
            th.clubSeen[id] = true
            local a = m.author or {}
            local from = a.name and (Ambiguate and Ambiguate(a.name, "short") or a.name) or nil
            local t = stamp(m)
            if not caughtLive(t, from, m.content) then
                th.msgs[#th.msgs + 1] = {
                    t = t, text = m.content, from = from, cls = classFile(a.classID),
                    out = (a.isSelf or (me and a.guid == me)) or nil, saved = true,
                }
                added = added + 1
            end
        end
    end
    table.sort(th.msgs, function(x, y) return (x.t or 0) < (y.t or 0) end)
    local max = TG.db.settings.maxPerThread or 200
    while #th.msgs > max do table.remove(th.msgs, 1) end

    say("Guild log: copied %d of %d saved message(s) into Guild.", added, #msgs)
    TG.UI:OnThreadUpdated(KEY, false)
    TG:RefreshUnread()
end

function L:Command(arg)
    arg = (arg or ""):lower()
    if arg == "more" then self:RequestMore()
    elseif arg == "import" then self:Import()
    else self:Report() end
end
