-- Whispers, Battle.net, unread counts, notification filter, do not disturb, history limits.

test("incoming whisper opens a conversation", function()
    T.Whisper("Pal", "hello there")
    local th = TG.db.threads["W:pal"]
    check(th, "thread W:pal")
    eq(T.Texts("W:pal"), "hello there")
    eq(th.kind, "WHISPER")
    eq(th.unread, 1, "unread")
end)

test("outgoing whisper (INFORM) is stored as yours and clears unread", function()
    Mock.Fire("CHAT_MSG_WHISPER_INFORM", "hi back", "Pal", "", "", "Pal", "", 0, 0, "", 0, 2, "Player-1-pal")
    local m = T.Msgs("W:pal")
    eq(#m, 2)
    eq(m[2].out, true, "out")
    eq(TG.db.threads["W:pal"].unread, 0)
end)

test("sending a whisper uses the bare name", function()
    Mock.sent = {}
    TG:Send("W:pal", "test send")
    eq(Mock.sent[1] and Mock.sent[1].kind, "WHISPER")
    eq(Mock.sent[1] and Mock.sent[1].to, "Pal")
end)

test("two-part names keep the space", function()
    T.Whisper("Winterhold Dd", "yo")
    check(TG.db.threads["W:winterhold dd"], "thread with space in key")
end)

test("secret values stay in the main chat", function()
    local old = issecretvalue
    issecretvalue = function(v) return v == "hidden!" end
    TG.isSecret = function(v) return v == "hidden!" end
    T.Whisper("Sneaky", "hidden!")
    issecretvalue = old
    check(TG.db.threads["W:sneaky"] == nil, "no thread for a secret message")
end)

test("history keeps maxPerThread messages", function()
    TG.db.settings.maxPerThread = 5
    for i = 1, 8 do T.Whisper("Spammer", "msg " .. i) end
    local m = T.Msgs("W:spammer")
    eq(#m, 5)
    eq(m[1].text, "msg 4")
    TG.db.settings.maxPerThread = 200
end)

test("notification filter: friends only", function()
    TG.db.settings.notifyFrom = "friends"
    Mock.friends = { { name = "Bestie", connected = true, guid = "Player-1-bestie" } }
    T.Whisper("Bestie", "hi")
    T.Whisper("Stranger", "hi")
    check(TG:PassesNotifyFilter("W:bestie"), "friend passes")
    check(not TG:PassesNotifyFilter("W:stranger"), "stranger filtered")
    TG.db.settings.notifyFrom = "all"
    check(TG:PassesNotifyFilter("W:stranger"), "all passes")
    Mock.friends = {}
end)

test("muted conversation never pops up", function()
    TG:SetMuted("W:pal", true)
    check(not TG:PassesNotifyFilter("W:pal"), "muted")
    TG:SetMuted("W:pal", false)
end)

test("do not disturb auto-reply once per person", function()
    TG.db.settings.dnd, TG.db.settings.dndReply = true, true
    Mock.sent = {}
    T.Whisper("Asker", "you there?")
    T.Whisper("Asker", "hello??")
    Mock.Flush(2)
    eq(#Mock.sent, 1, "one auto-reply")
    check(Mock.sent[1] and Mock.sent[1].text:find("^%[Auto%-reply%]"), "prefixed")
    -- never answers an auto-reply
    Mock.sent = {}
    T.Whisper("Bot", "[Auto-reply] busy")
    Mock.Flush(2)
    eq(#Mock.sent, 0, "no reply to an auto-reply")
    TG.db.settings.dnd, TG.db.settings.dndReply = false, false
end)

test("Battle.net whisper", function()
    Mock.bnFriends = { { bnetAccountID = 77, accountName = "Zed", battleTag = "Zed#1234", isFriend = true,
        gameAccountInfo = { isOnline = true, characterName = "Zedchar", className = "Priest", clientProgram = "WoW" } } }
    Mock.Fire("CHAT_MSG_BN_WHISPER", "bn hello", "Zed", "", "", "", "", 0, 0, "", 0, 3, "", 77)
    local key
    for k, th in pairs(TG.db.threads) do if th.kind == "BN" then key = k end end
    check(key, "a BN thread")
    if key then eq(T.Texts(key), "bn hello") end
end)

test("archive: strangers sooner than friends", function()
    local th = TG.db.threads["W:stranger"]
    th.unread = 0
    th.msgs[#th.msgs].t = time() - 2 * 86400
    th.active = 0
    check(TG:IsArchived(th), "stranger archived after 2 days")
    th.fav = true
    check(not TG:IsArchived(th), "pinned never archived")
    th.fav = nil
end)

test("raid icons expand", function()
    local e = TG.ExpandIcons("pull {rt8} then {star} and {nope}")
    check(e:find("RaidTargetingIcon_8"), "rt8")
    check(e:find("RaidTargetingIcon_1"), "star")
    check(e:find("{nope}", 1, true), "unknown kept")
    eq(TG.ExpandIcons("plain"), "plain")
end)

test("slash help prints", function()
    T.TakePrints()
    SlashCmdList.TELEGNOME("help")
    check(T.TakePrints():find("/tg"), "help lists commands")
end)

test("the auto-reply doesn't mark the whisper as read", function()
    T.Whisper("Waiting", "you around?")
    Mock.Fire("CHAT_MSG_WHISPER_INFORM", TG.AUTO_PREFIX .. "busy", "Waiting", "", "", "Waiting", "", 0, 0, "", 0, 2, "")
    eq(TG.db.threads["W:waiting"].unread, 1, "still unread")
    Mock.Fire("CHAT_MSG_WHISPER_INFORM", "hi!", "Waiting", "", "", "Waiting", "", 0, 0, "", 0, 2, "")
    eq(TG.db.threads["W:waiting"].unread, 0, "read once you answer yourself")
end)

test("people you grouped with this week count as friends, also without realm names", function()
    T.Whisper("Winterhold Dd", "hi")
    local th = TG.db.threads["W:winterhold dd"]
    check(not TG:IsFriendly(th), "a stranger first")
    TG.db.grouped = { ["W:winterhold dd"] = time() }
    check(TG.Social:GroupedAt(th), "grouped")
    eq(TG:SectionOf(th), "friends")
    TG.db.grouped = { ["W:winterhold dd"] = time() - 8 * 86400 }
    check(not TG:IsFriendly(th), "not after a week")
    TG.db.grouped = nil
end)
