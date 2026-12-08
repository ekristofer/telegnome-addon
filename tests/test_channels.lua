-- Followed channels: follow/unfollow, live messages, filtered copies, alert words, officer rank.

local C = TG.Channels
T.CaptureIncoming()

test("follow a chat type and get its messages", function()
    T.FollowQuiet("PARTY")
    local key = "C:PARTY"
    check(TG.db.threads[key], "followed")
    T.Chat("CHAT_MSG_PARTY", "Buddy", "ready?")
    eq(T.Texts(key), "ready?")
    eq(T.Msgs(key)[1].from, "Buddy")
end)

test("your own line in a channel is yours", function()
    T.Chat("CHAT_MSG_PARTY", "Tinker", "yes", Mock.player.guid)
    local m = T.Msgs("C:PARTY")
    eq(m[#m].out, true)
end)

test("unfollowed chats are ignored", function()
    T.Chat("CHAT_MSG_SAY", "Loud", "hello world")
    check(TG.db.threads["C:SAY"] == nil, "no thread")
end)

test("numbered channel by name", function()
    Mock.channels = { { id = 2, name = "Trade - City" } }
    local key = C:Follow("CHANNEL", "Trade - City")
    check(key and TG.db.threads[key], "followed: " .. tostring(key))
    Mock.Fire("CHAT_MSG_CHANNEL", "WTS boots", "Seller", "", "2. Trade - City", "Seller", "", 0, 2, "Trade - City", 0, 1, "Player-1-seller")
    eq(T.Texts(key), "WTS boots")
end)

test("filtered copy keeps only matching messages", function()
    local base = C:Follow("CHANNEL", "Trade - City")
    local from = TG.db.threads[base]
    from.key = base
    local view = C:AddView(from, "enchant, ench", true)
    check(view, "view made")
    Mock.Fire("CHAT_MSG_CHANNEL", "LF enchanter", "A", "", "2. Trade - City", "A", "", 0, 2, "Trade - City", 0, 2, "Player-1-a")
    Mock.Fire("CHAT_MSG_CHANNEL", "WTS ore", "B", "", "2. Trade - City", "B", "", 0, 2, "Trade - City", 0, 3, "Player-1-b")
    eq(T.Texts(view), "LF enchanter")
    eq(C.FilterLabel(TG.db.threads[view]) ~= nil, true, "label")
end)

test("word lists", function()
    eq(C.MatchWords("enchant, ench", "Need an ENCHANTER"), "enchant")
    eq(C.MatchWords("a, ench", "a b c"), nil, "one-letter words ignored")
    TG.db.settings.keywords = "summon"
    check(C.MatchKeyword("can someone summon me", nil), "alert word")
    TG.db.settings.keywords = ""
end)

test("alert word highlights and pops up", function()
    TG.db.settings.keywords = "boss"
    T.incoming = {}
    TG.db.threads["C:PARTY"].notify = false
    T.Chat("CHAT_MSG_PARTY", "Buddy", "boss is up")
    local m = T.Msgs("C:PARTY")
    eq(m[#m].hl, true, "highlighted")
    eq(#T.incoming, 1, "popped up")
    TG.db.settings.keywords = ""
end)

test("unfollow removes the chat", function()
    C:Unfollow("C:PARTY")
    check(TG.db.threads["C:PARTY"] == nil, "gone")
end)

test("officer: readable only with the rank", function()
    C_Club = {
        GetGuildClubId = function() return 42 end,
        GetStreams = function() return { { streamId = 3, streamType = 1 } } end,
    }
    check(not C:CanReadOfficer(), "no officer stream")
    C_Club.GetStreams = function() return { { streamId = 3, streamType = 1 }, { streamId = 7, streamType = 2 } } end
    check(C:CanReadOfficer(), "officer stream")
    Mock.guild.inGuild = false
    check(not C:CanReadOfficer(), "not in a guild")
    Mock.guild.inGuild = true
    C_Club = nil
end)

test("channels panel opens and refreshes", function()
    TG.UI:Show()
    C:OpenPanel()
    C:RefreshPanel()
    check(C:IsPanelShown(), "shown")
    C:ClosePanel()
end)
