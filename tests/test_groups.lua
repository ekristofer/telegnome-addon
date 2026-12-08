-- Group chats: invite codes, joining, sending, picking up codes from chat.

local G = TG.Groups
T.CaptureNotices()

test("codes: normalised, derived the same everywhere", function()
    eq(G.NormalizeCode("  Sprocket Whistle_Gizmo 427 "), "sprocket-whistle-gizmo-427")
    local c, ch, pass = G.Derive("sprocket-whistle-gizmo-427")
    local c2, ch2, pass2 = G.Derive("SPROCKET-WHISTLE-GIZMO-427")
    eq(ch, ch2, "same channel")
    eq(pass, pass2, "same password")
    check(G.IsTelegnomeChannel(ch), "TGN channel name: " .. ch)
    check(G.NewCode():match("^%a+%-%a+%-%a+%-%d+$"), "new code shape")
end)

test("finding codes in chat", function()
    eq(G.FindCode("join us! Telegnome code: cog-gear-spring-123"), "cog-gear-spring-123")
    local code, name = G.FindCode('Join my group chat "Raid night" - Telegnome code: cog-gear-spring-123')
    eq(name, "Raid night")
    eq(G.FindCode("no code here"), nil)
    eq(G.ParseInviteAny("cog-gear-spring-123"), "cog-gear-spring-123", "bare code")
end)

test("join a group: thread, channel joined, selected", function()
    local key, th = G:Join("cog-gear-spring-123", "Raid night")
    check(key and th, "joined")
    eq(th.kind, "GROUP")
    eq(th.name, "Raid night")
    local _, ch = G.Derive("cog-gear-spring-123")
    check(GetChannelName(ch) ~= 0, "channel joined")
    check(G.IsJoined("cog-gear-spring-123"), "IsJoined")
end)

test("messages in the group channel go to the group", function()
    local _, ch = G.Derive("cog-gear-spring-123")
    local id = GetChannelName(ch)
    Mock.Fire("CHAT_MSG_CHANNEL", "hi group", "Friend", "", id .. ". " .. ch, "Friend", "", 0, id, ch, 0, 5, "Player-1-friend")
    eq(T.Texts(G.KeyFor(ch)), "hi group")
end)

test("sending goes to the channel", function()
    local _, ch = G.Derive("cog-gear-spring-123")
    Mock.sent = {}
    TG:Send(G.KeyFor(ch), "hello all")
    eq(Mock.sent[1] and Mock.sent[1].kind, "CHANNEL")
end)

test("a code in a whisper pops up an invite", function()
    T.notices = {}
    T.Whisper("Inviter", 'Join my group chat "Cogs" - Telegnome code: brass-valve-rivet-555')
    check(T.notices[1] and T.notices[1].body:find("Cogs"), "invite pop-up")
    eq(G:Pending() and G:Pending().code, "brass-valve-rivet-555")
end)

test("a code in public chat is kept quietly and doesn't replace a friend's", function()
    T.notices = {}
    Mock.channels[#Mock.channels + 1] = { id = 9, name = "Trade" }
    Mock.Fire("CHAT_MSG_CHANNEL", "Telegnome code: public-code-here-999", "Rando", "", "9. Trade", "Rando", "", 0, 9, "Trade", 0, 6, "Player-1-rando")
    eq(#T.notices, 0, "no pop-up")
    eq(G:Pending().code, "brass-valve-rivet-555", "friend's code kept")
end)

test("create and leave", function()
    local key = G:Create("My group")
    check(key and TG.db.threads[key], "created")
    G:Leave(key)
    check(TG.db.threads[key] == nil, "left")
end)

test("too-short code is refused", function()
    T.TakePrints()
    eq(G:Join("abc"), nil)
    check(T.TakePrints():find("too short"), "explains")
end)
