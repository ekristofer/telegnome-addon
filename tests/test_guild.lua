-- Guild and Officer history (GuildLog.lua): loading, importing, copies, hidden codes, clock offset.

local L = TG.GuildLog
local now = time()
local function mid(sec, pos) return { epoch = sec * 1000000, position = 122969087211960 + pos } end

-- A fake guild club. msgs: guild stream messages; officer: officer stream (nil = not an officer).
local club = {}
local function setClub(guild, officer, pageSize)
    club.guild, club.officer, club.shown, club.requests = guild, officer, pageSize or #guild, 0
    C_Club = {
        GetGuildClubId = function() return 42 end,
        GetStreams = function()
            local s = { { streamId = 3, name = "Guild", streamType = 1 } }
            if club.officer then s[#s + 1] = { streamId = 7, name = "Officer", streamType = 2 } end
            return s
        end,
        GetMessageRanges = function(_, s)
            local list = s == 7 and club.officer or club.guild
            if not list or #list == 0 then return {} end
            return { { oldestMessageId = list[1].messageId, newestMessageId = list[#list].messageId } }
        end,
        GetMessagesInRange = function(_, s)
            if s == 7 then return club.officer or {} end
            local v = {}
            for i = math.max(1, #club.guild - club.shown + 1), #club.guild do v[#v + 1] = club.guild[i] end
            return v
        end,
        RequestMoreMessagesBefore = function()
            club.requests = club.requests + 1
            club.shown = math.min(#club.guild, club.shown + 2)
            return true
        end,
        FocusStream = function() end,
    }
end

local function sample()
    return {
        { messageId = mid(now - 7200, 1), content = "anyone up for deadmines?", author = { name = "Elowen", classID = 11 } },
        { messageId = mid(now - 3600, 2), content = "gz on the mount!", author = { name = "Bramblewick", classID = 8 } },
        { messageId = mid(now - 60, 3), content = "caught live", author = { name = "Tinkspark", classID = 9 } },
        { messageId = mid(now - 30, 4), content = "deleted", destroyed = true, author = { name = "X" } },
    }
end

local function fresh()
    TG.db.threads["C:GUILD"] = nil
    TG.db.threads["C:OFFICER"] = nil
    T.FollowQuiet("GUILD")
    return TG.db.threads["C:GUILD"]
end

T.CaptureNotices()
GetServerTime = function() return time() end

test("import copies saved messages once, skips deleted, keeps a live copy", function()
    setClub(sample())
    local th = fresh()
    TG:AddMessage("C:GUILD", { kind = "CHANNEL" }, false, "caught live", { from = "Tinkspark" })
    L:Import("GUILD", true)
    eq(T.Texts("C:GUILD"), "anyone up for deadmines? | gz on the mount! | caught live")
    L:Import("GUILD", true)
    eq(#T.Msgs("C:GUILD"), 3, "second import adds nothing")
    eq(T.Msgs("C:GUILD")[1].cls, "DRUID", "class from classID")
end)

test("report command prints the stream", function()
    T.TakePrints()
    SlashCmdList.TELEGNOME("guildlog")
    check(T.TakePrints():find("4 message"), "report lists 4")
end)

test("login loads missed messages, one pop-up, counts unread", function()
    setClub(sample(), nil, 1)
    local th = fresh()
    th.msgs[#th.msgs + 1] = { t = now - 7200, text = "anyone up for deadmines?", from = "Elowen" }
    th.unread = 0
    T.notices = {}
    L:AutoLoad()
    Mock.Flush(30)
    check(club.requests >= 2, "paged back (" .. club.requests .. " requests)")
    eq(#T.Msgs("C:GUILD"), 3)
    check(T.notices[1] and T.notices[1].body:find("^2 new messages in Guild"), "notice: " .. tostring(T.notices[1] and T.notices[1].body))
    eq(th.unread, 2)
end)

test("following Guild loads quietly", function()
    setClub(sample(), nil, 1)
    TG.db.threads["C:GUILD"] = nil
    T.notices = {}
    TG.Channels:Follow("GUILD")
    Mock.Flush(30)
    eq(#T.Msgs("C:GUILD"), 3)
    eq(#T.notices, 0, "no pop-up")
end)

test("autoload needs Guild followed", function()
    setClub(sample(), nil, 1)
    TG.db.threads["C:GUILD"] = nil
    L:AutoLoad()
    Mock.Flush(30)
    check(TG.db.threads["C:GUILD"] == nil and club.requests == 0, "nothing loaded")
end)

test("unfollowing while loading stops the load and stays unfollowed", function()
    setClub(sample(), nil, 1)
    C_Club.RequestMoreMessagesBefore = function() club.requests = club.requests + 1 return false end
    TG.db.threads["C:GUILD"] = nil
    TG.Channels:Follow("GUILD")
    Mock.Flush(0)
    check(L.loading.GUILD, "load running")
    TG.Channels:Unfollow("C:GUILD")
    check(L.loading.GUILD == nil, "cancelled")
    Mock.Flush(10)
    check(TG.db.threads["C:GUILD"] == nil, "stays unfollowed")
end)

test("an error inside a load ends it", function()
    setClub(sample())
    fresh()
    local orig = L.Messages
    L.Messages = function() error("boom") end
    L:Load("GUILD", false, nil, true)
    Mock.Flush(1)
    L.Messages = orig
    check(L.loading.GUILD == nil, "not stuck")
    check(tostring(L.lastGUILD):find("boom"), "error noted")
end)

test("a stuck old job doesn't block following", function()
    setClub(sample(), nil, 1)
    TG.db.threads["C:GUILD"] = nil
    L.loading.GUILD = { started = GetTime() - 1 }
    TG.Channels:Follow("GUILD")
    Mock.Flush(30)
    eq(#T.Msgs("C:GUILD"), 3)
end)

test("clock 15 minutes off: still one copy, saved time in local clock", function()
    setClub(sample())
    GetServerTime = function() return time() - 900 end
    local th = fresh()
    th.msgs[#th.msgs + 1] = { t = now - 3600 + 900, text = "gz on the mount!", from = "Bramblewick-Realm" }
    L:Import("GUILD", true)
    local n, t1 = 0, nil
    for _, m in ipairs(T.Msgs("C:GUILD")) do
        if m.text == "gz on the mount!" then n = n + 1 end
        if m.text == "anyone up for deadmines?" then t1 = m.t end
    end
    eq(n, 1, "copies")
    eq(t1, now - 7200 + 900, "saved time shifted")
    GetServerTime = function() return time() end
end)

test("same text twice on purpose stays twice", function()
    local th = fresh()
    th.msgs = {
        { t = now - 50, text = "inv", from = "Elowen", saved = true, cid = "a" },
        { t = now - 20, text = "inv", from = "Elowen", saved = true, cid = "b" },
        { t = now - 10, text = "lol", from = "Elowen" },
        { t = now - 5, text = "lol", from = "Elowen" },
    }
    eq(L:Dedupe(th), 0)
    eq(#th.msgs, 4)
end)

test("dedupe removes a saved copy of a live message", function()
    local th = fresh()
    th.msgs = {
        { t = now - 100, text = "hello", from = "Elowen" },
        { t = now - 98, text = "hello", from = "Elowen", saved = true, cid = "c" },
    }
    eq(L:Dedupe(th), 1)
end)

test("live message after its saved copy is not added twice", function()
    setClub(sample())
    local th = fresh()
    th.msgs[#th.msgs + 1] = { t = time() - 3, text = "just in", from = "Tinkspark", saved = true, cid = "z9" }
    T.Chat("CHAT_MSG_GUILD", "Tinkspark", "just in")
    local n = 0
    for _, m in ipairs(T.Msgs("C:GUILD")) do if m.text == "just in" then n = n + 1 end end
    eq(n, 1)
end)

test("hidden codes: live copies matched by sender and time, one-to-one", function()
    setClub({
        { messageId = mid(now - 600, 1), content = "|Kw112|k", author = { name = "Furix Torem", classID = 8 } },
        { messageId = mid(now - 598, 2), content = "|Kw113|k", author = { name = "Furix Torem", classID = 8 } },
        { messageId = mid(now - 300, 3), content = "|Kw114|k", author = { name = "Luciferase Dawnstar", classID = 5 } },
    })
    local th = fresh()
    th.msgs[#th.msgs + 1] = { t = now - 599, text = "ja kan vara så", from = "Furix Torem" }
    L:Import("GUILD", true)
    local hidden = 0
    for _, m in ipairs(T.Msgs("C:GUILD")) do if L.Hidden(m.text) then hidden = hidden + 1 end end
    eq(#T.Msgs("C:GUILD"), 3, "live + 2 hidden without a live copy: " .. T.Texts("C:GUILD"))
    eq(hidden, 2)
    check(T.Msgs("C:GUILD")[1].cid, "live copy got the club id")
end)

test("hidden saved copy gets the text when the live line arrives", function()
    local th = TG.db.threads["C:GUILD"]
    local sav
    for _, m in ipairs(th.msgs) do if m.text == "|Kw114|k" then sav = m end end
    sav.t = time() - 2
    check(L:IsCopy("C:GUILD", "omggggg", "Luciferase Dawnstar", nil), "is a copy")
    eq(sav.text, "omggggg")
end)

test("next login: old codes dropped and loaded fresh, not counted as missed", function()
    local th = TG.db.threads["C:GUILD"]
    th.unread = 0
    T.notices = {}
    club.guild[2].content = "|Kw8|k"
    L:AutoLoad()
    Mock.Flush(30)
    local codes = {}
    for _, m in ipairs(T.Msgs("C:GUILD")) do if L.Hidden(m.text) then codes[#codes + 1] = m.text end end
    eq(table.concat(codes, ","), "|Kw8|k")
    eq(#T.notices, 0, "no missed pop-up")
    eq(th.unread, 0)
end)

test("officer: own stream, one pop-up for both", function()
    setClub(sample(), { { messageId = mid(now - 1800, 1), content = "raid roster is up", author = { name = "Mirelle", classID = 5 } } })
    TG.db.threads["C:GUILD"], TG.db.threads["C:OFFICER"] = nil, nil
    T.FollowQuiet("GUILD")
    T.FollowQuiet("OFFICER")
    local g, o = TG.db.threads["C:GUILD"], TG.db.threads["C:OFFICER"]
    check(o, "officer followed")
    g.msgs[#g.msgs + 1] = { t = now - 7200, text = "anyone up for deadmines?", from = "Elowen" }
    o.msgs[#o.msgs + 1] = { t = now - 3000, text = "earlier", from = "Mirelle" }
    T.notices = {}
    L:AutoLoad()
    Mock.Flush(30)
    check(T.notices[1] and T.notices[1].body:find("^2 new messages in Guild and 1 in Officer"),
        "notice: " .. tostring(T.notices[1] and T.notices[1].body))
end)

test("not an officer: Officer can't be followed, guild still works", function()
    setClub(sample(), nil)
    check(select(3, L:Find("OFFICER")), "no officer stream")
    check(not TG.Channels:CanReadOfficer(), "can't read officer")
    T.TakePrints()
    SlashCmdList.TELEGNOME("guildlog officer")
    check(T.TakePrints():find("only officers"), "report explains")
end)

test("no C_Club: commands print instead of failing", function()
    C_Club = nil
    T.TakePrints()
    SlashCmdList.TELEGNOME("guildlog")
    check(T.TakePrints():find("isn't available"), "prints")
end)

test("hidden messages loaded: Guild chat drawn again after 10 s and 1 min", function()
    setClub({
        { messageId = mid(time() - 120, 1), content = "|Kw40|k", author = { name = "Danzul Aquila", classID = 1 } },
    })
    local th = fresh()
    TG.UI:Show()
    TG.UI:Select("C:GUILD")
    local draws = 0
    local orig = TG.UI.Select
    TG.UI.Select = function(self, key) if key == "C:GUILD" then draws = draws + 1 end return orig(self, key) end
    L:Import("GUILD", true)
    eq(draws, 1, "drawn when they come in")
    draws = 0
    Mock.Flush(11)
    eq(draws, 1, "after 10 s")
    Mock.Flush(60)
    eq(draws, 2, "after 1 min")
    -- the game updating a message draws it again too
    L:OnMessageUpdated(42, 3)
    Mock.Flush(2)
    eq(draws, 3, "after an update")
    TG.UI.Select = orig
end)

test("no hidden messages: no extra drawing", function()
    setClub(sample())
    local th = fresh()
    TG.UI:Select("C:GUILD")
    local draws = 0
    local orig = TG.UI.Select
    TG.UI.Select = function(self, key) draws = draws + 1 return orig(self, key) end
    L:Import("GUILD", true)
    draws = 0 -- (drawn once when they came in)
    L:OnMessageUpdated(42, 3)
    Mock.Flush(70)
    eq(draws, 0)
    TG.UI.Select = orig
end)

-- The texts on screen in the open conversation.
local function onScreen()
    local out = {}
    for _, it in ipairs(TG.UI.msgs.items) do if it.kind == "msg" then out[#out + 1] = it.text end end
    return table.concat(out, " | ")
end

test("history loaded while Guild is open: shown in order, the newest not twice", function()
    local list = sample()
    list[3].messageId = mid(time() - 1, 3)
    setClub(list)
    fresh()
    TG:AddMessage("C:GUILD", { kind = "CHANNEL" }, false, "caught live", { from = "Tinkspark" })
    TG.UI:Show()
    TG.UI:CloseOverlays()
    TG.UI:Select("C:GUILD")
    L:Import("GUILD", true)
    eq(onScreen(), "anyone up for deadmines? | gz on the mount! | caught live")
end)

test("loading again in the same login doesn't count old hidden messages as missed", function()
    setClub({ { messageId = mid(time() - 600, 1), content = "|Kw1|k", author = { name = "Danzul", classID = 1 } } })
    local th = fresh()
    th.msgs[#th.msgs + 1] = { t = time() - 9000, text = "old live", from = "Elowen" }
    L:Import("GUILD", true)
    th.unread = 0
    T.notices = {}
    -- the first try at login: the guild isn't loaded yet. Then CLUB_STREAMS_LOADED tries again.
    local streams = C_Club.GetStreams
    C_Club.GetStreams = function() return {} end
    L:AutoLoad()
    C_Club.GetStreams = streams
    L:AutoLoad()
    Mock.Flush(30)
    eq(#T.notices, 0, "no missed pop-up")
    eq(th.unread, 0)
end)

test("redrawing keeps your place when you've scrolled up", function()
    local view = TG.UI.msgs
    TG.UI:Select("C:GUILD")
    local at
    local was = { view.AtBottom, view.Range, view.Scroll, view.ScrollTo }
    view.AtBottom = function() return false end
    view.Range = function() return 500 end
    view.Scroll = function() return 120 end
    view.ScrollTo = function(_, y) at = y end
    TG.UI:Reload("C:GUILD")
    view.AtBottom, view.Range, view.Scroll, view.ScrollTo = was[1], was[2], was[3], was[4]
    eq(at, 120)
end)

test("login: hidden messages from further back than your own last one are loaded again", function()
    -- yesterday: two messages while you were away (hidden codes), then you logged in and one came in live
    local g = {
        { messageId = mid(now - 90000, 1), content = "|Kw1|k", author = { name = "Elowen", classID = 11 } },
        { messageId = mid(now - 89000, 2), content = "|Kw2|k", author = { name = "Bramblewick", classID = 8 } },
        { messageId = mid(now - 50000, 3), content = "|Kw3|k", author = { name = "Tinkspark", classID = 9 } },
        { messageId = mid(now - 300, 4), content = "|Kw4|k", author = { name = "Elowen", classID = 11 } },
    }
    setClub(g, nil, 1) -- the game starts with only the newest
    local th = fresh()
    th.msgs = {
        { t = now - 90000, text = "|Kw91|k", from = "Elowen", cid = L.MsgKey(g[1].messageId), saved = true, lt = true },
        { t = now - 89000, text = "|Kw92|k", from = "Bramblewick", cid = L.MsgKey(g[2].messageId), saved = true, lt = true },
        { t = now - 50000, text = "caught live", from = "Tinkspark", cid = L.MsgKey(g[3].messageId) },
    }
    th.clubSeenV, th.timeFix121, th.deduped120 = 2, true, true
    th.clubSeen = {}
    for i = 1, 3 do th.clubSeen[L.MsgKey(g[i].messageId)] = now - 50000 end
    L:AutoLoad()
    Mock.Flush(30)
    eq(T.Texts("C:GUILD"), "|Kw1|k | |Kw2|k | caught live | |Kw4|k")
    check(th.clubFrom == nil, "done with that")
end)

test("messages from the same second keep their order", function()
    local list = {}
    for i = 1, 60 do list[i] = { t = 100 + math.floor(i / 20), text = i } end
    L.SortByTime(list)
    for i = 1, 60 do if list[i].text ~= i then check(false, "moved: " .. i) break end end
end)
