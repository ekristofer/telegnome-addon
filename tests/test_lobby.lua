-- Lobby: collecting whispers, card order, level words, /who zone, invites, auto-invite, quick replies.

local R = TG.Requests
T.CaptureNotices()

local function collect(on) TG.db.settings.recruiting = on end

test("strangers' whispers become LFM cards while collecting", function()
    collect(true)
    T.Whisper("Seeker", "70 mage lf group")
    local th = TG.db.threads["W:seeker"]
    check(th and th.req, "card made")
    eq(th.level, 60 >= 70 and 70 or nil, "level 70 above the cap is ignored")
    check(not th.biz, "LFM, not Business")
end)

test("friends stay in Direct messages", function()
    Mock.friends = { { name = "Bestie", connected = true, guid = "Player-1-bestie" } }
    T.Whisper("Bestie", "hey inv?")
    check(not TG.db.threads["W:bestie"].req, "no card for a friend")
    Mock.friends = {}
end)

test("not collecting: no card", function()
    collect(false)
    T.Whisper("Later", "lvl 40 priest")
    check(not TG.db.threads["W:later"].req, "no card")
end)

test("level words", function()
    eq(R.ParseLevel("lvl 45"), 45)
    eq(R.ParseLevel("level 30 priest"), 30)
    eq(R.ParseLevel("50 mage here"), 50)
    eq(R.ParseLevel("mage 55"), 55)
    eq(R.ParseLevel("480 ilvl"), nil, "ilvl")
    eq(R.ParseLevel("i have 5 gold"), nil, "gold")
    eq(R.ParseLevel("hello"), nil)
end)

test("cards ordered by first whisper, or by latest message", function()
    collect(true)
    Mock.Advance(10); T.Whisper("Alpha", "lf dps")
    Mock.Advance(10); T.Whisper("Beta", "lf healer")
    Mock.Advance(10); T.Whisper("Alpha", "still there?")
    local keys = R:Keys("requests")
    local ia, ib
    for i, k in ipairs(keys) do if k == "W:alpha" then ia = i elseif k == "W:beta" then ib = i end end
    check(ia and ib and ia < ib, "first: Alpha before Beta")
    TG.db.settings.lobbySort = "recent"
    keys = R:Keys("requests")
    for i, k in ipairs(keys) do if k == "W:alpha" then ia = i elseif k == "W:beta" then ib = i end end
    check(ia < ib, "recent: Alpha (latest) first")
    TG.db.settings.lobbySort = "first"
    collect(false)
end)

test("/who fills level, class and zone; offline clears the zone", function()
    local th = TG.db.threads["W:seeker"]
    R.who = { key = "W:seeker", name = "seeker" }
    Mock.whoResults = { { fullName = "Seeker", level = 42, filename = "MAGE", area = "Westfall" } }
    R:OnWhoList()
    eq(th.level, 42)
    eq(th.class, "MAGE")
    eq(th.area, "Westfall")
    check(R.AreaText(th):find("Westfall"), "zone text")
    check(R.AreaText(th, time() + 1200):find("20 min ago"), "zone age")
    R.who = { key = "W:seeker", name = "seeker" }
    Mock.whoResults = {}
    R:OnWhoList()
    eq(th.area, nil, "offline clears zone")
end)

test("\"inv\" whispers", function()
    for _, t in ipairs({ "inv", "inv pls", "invite me?", "can i get an inv", "INV!" }) do
        check(R.AsksForInvite(t), "asks: " .. t)
    end
    for _, t in ipairs({ "I invited you", "inv to what? which dungeon are you doing", "hello" }) do
        check(not R.AsksForInvite(t), "not: " .. t)
    end
end)

test("invite pop-up for friends, off when turned off", function()
    Mock.friends = { { name = "Pal", connected = true, guid = "Player-1-pal" } }
    T.notices = {}
    T.Whisper("Pal", "inv pls")
    check(T.notices[1] and T.notices[1].title:find("wants an invite"), "offered")
    Mock.invited = {}
    T.notices[1].fn()
    eq(Mock.invited[1] and Mock.invited[1].name, "Pal", "invited by name")
    TG.db.settings.inviteAsk = "off"
    T.notices = {}
    T.Whisper("Pal", "inv")
    eq(#T.notices, 0, "off")
    TG.db.settings.inviteAsk = "friends"
    Mock.friends = {}
end)

test("auto-invite: keyword once each, then off when time's up", function()
    check(R.MatchesKeyword(" 123! ", "123") and R.MatchesKeyword("Inv?", "inv"), "matches")
    check(not R.MatchesKeyword("what's 123", "123"), "not inside a sentence")
    TG.db.settings.autoInviteWord = "123"
    TG.db.settings.autoInviteMinutes = 5
    R:StartAuto()
    check(R:AutoOn(), "on")
    Mock.invited = {}
    T.Whisper("Autoguy", "123")
    T.Whisper("Autoguy", "123")
    T.Whisper("Other", "hello 123")
    eq(#Mock.invited, 1, "invited once")
    Mock.Advance(301)
    check(not R:AutoOn(), "expired")
    TG.db.settings.autoInviteWord = ""
end)

test("auto-invite needs a keyword", function()
    T.TakePrints()
    R:StartAuto()
    check(not R:AutoOn() and T.TakePrints():find("keyword"), "asks for the word")
end)

test("reply menu: quick replies, decline, and where to edit them", function()
    collect(true)
    T.Whisper("Menuguy", "lf group")
    Mock.lastMenu = nil
    R:OpenReplyMenu("W:menuguy", UIParent)
    local texts = table.concat(Mock.MenuTexts(), " / ")
    check(texts:find("Quick reply"), "title: " .. texts)
    check(texts:find("Inviting you now, Menuguy!"), "{name} filled in: " .. texts)
    check(texts:find("Decline: "), "decline")
    local edit = Mock.MenuItem("Edit these replies")
    check(edit, "edit line")
    local opened
    local orig = TG.Settings.Open
    TG.Settings.Open = function(_, page, section) opened = { page, section } end
    if edit then edit.fn() end
    check(opened and opened[1] == "requests" and opened[2] == nil, "opens Settings > Lobby")
    -- a Business card opens the Business part
    TG.db.threads["W:menuguy"].biz = true
    R:OpenReplyMenu("W:menuguy", UIParent)
    Mock.MenuItem("Edit these replies").fn()
    eq(opened[2], "business", "Business part")
    TG.Settings.Open = orig
    TG.db.threads["W:menuguy"].biz = nil
    collect(false)
end)

test("quick reply sends with {name} and decline dismisses", function()
    Mock.sent = {}
    R:Reply("W:menuguy", "Hi {name}")
    eq(Mock.sent[1] and Mock.sent[1].text, "Hi Menuguy")
    R:Decline("W:menuguy")
    check(not TG.db.threads["W:menuguy"] or not TG.db.threads["W:menuguy"].req, "dismissed")
    check(R:WasDeclined("W:menuguy"), "decline echo ignored")
end)

test("Business: answers to your ad get Business cards", function()
    TG.Business:Start(30)
    T.Whisper("Buyer", "can you make flasks?")
    local th = TG.db.threads["W:buyer"]
    check(th and th.req and th.biz, "Business card")
    check(TG.Business:IsOn(), "on")
    TG.Business:Stop()
    check(not TG.Business:IsOn(), "off")
end)

test("saved ads: save with a name, update, delete, max 15", function()
    TG.db.settings.savedAds = {}
    local B = TG.Business
    B:SaveAd("LFW alchemist", "Alchemy")
    B:SaveAd("Enchanting for tips", "")
    local list = TG.db.settings.savedAds
    eq(#list, 2)
    eq(B.AdText(list[1]), "Enchanting for tips", "newest on top")
    eq(B.AdName(list[2]), "Alchemy")
    check(B:UpdateSaved(2, "LFW alchemist 300"), "updated")
    eq(B.AdText(list[2]), "LFW alchemist 300")
    eq(B.AdName(list[2]), "Alchemy", "keeps its name")
    B:DeleteSaved(1)
    eq(#list, 1)
    for i = 1, 20 do B:SaveAd("ad " .. i, "n" .. i) end
    eq(#TG.db.settings.savedAds, 15, "capped")
end)

test("posting an ad: needs text, waits between posts", function()
    local B = TG.Business
    TG.db.settings.ads = { "WTS stuff", "", "" }
    TG.db.settings.adChannel = "GUILD"
    Mock.sent = {}
    B.lastPost = nil
    B:Post(1)
    eq(Mock.sent[1] and Mock.sent[1].kind, "GUILD")
    B:Post(1)
    eq(#Mock.sent, 1, "too soon")
    T.TakePrints()
    B.lastPost = nil
    B:Post(2)
    check(T.TakePrints():find("empty"), "empty ad")
end)

test("ad text helpers", function()
    local B = TG.Business
    eq(B.PlainAd("LFW |cffffd000|Htrade:x|h[Alchemy]|h|r now"), "LFW [Alchemy] now")
    check(#B.PlainAd(string.rep("a", 100), 20) <= 20, "shortened")
    eq(R.AdCount("abc"), "3 / 255")
end)

test("Lobby panel opens and fills without errors", function()
    collect(true)
    T.Whisper("Panelguy", "lvl 20 warrior")
    TG.UI:Show()
    R:OpenPanel(nil, "requests")
    check(R:IsPanelShown(), "shown")
    R:SetView("business")
    R:Refresh()
    R:SetView("requests")
    R:ClosePanel()
    collect(false)
end)

test("cards: Replied label and your last line", function()
    collect(true)
    TG.UI:Show()
    T.Whisper("Newbie", "lf group, 40 priest")
    T.Whisper("Answered", "any room for a rogue?")
    Mock.Fire("CHAT_MSG_WHISPER_INFORM", "cool!", "Answered", "", "", "Answered", "", 0, 0, "", 0, 9, "Player-1-answered")
    local thA, thN = TG.db.threads["W:answered"], TG.db.threads["W:newbie"]
    check(R.Replied(thA) and not R.Replied(thN), "Replied()")
    local line, mine = R.CardLine(thA)
    eq(line, "You: cool!")
    eq(mine, true)
    eq(R.CardLine(thN), "lf group, 40 priest")
    R:OpenPanel(nil, "requests")
    Mock.W(R.list).h = 800 -- room for every card
    R:Refresh()
    local states = {}
    for _, row in ipairs(R.rows or {}) do
        if row.key then states[row.key] = { state = Mock.W(row.state).text, text = Mock.W(row.text).text } end
    end
    eq(states["W:answered"] and states["W:answered"].state, "Replied")
    eq(states["W:answered"] and states["W:answered"].text, R.CardTime(time()) .. "You: cool!")
    eq(states["W:newbie"] and states["W:newbie"].state, "")
    check(Mock.W(R.counts).text:find("1 replied"), "counts: " .. tostring(Mock.W(R.counts).text))
    -- they answer back: their line again, still Replied
    T.Whisper("Answered", "nice, inv?")
    R:Refresh()
    for _, row in ipairs(R.rows) do
        if row.key == "W:answered" then
            eq(Mock.W(row.text).text, R.CardTime(time()) .. "nice, inv?")
            eq(Mock.W(row.state).text, "Replied")
        end
    end
    -- invited wins over replied
    thA.invited = time()
    R:Refresh()
    for _, row in ipairs(R.rows) do
        if row.key == "W:answered" then eq(Mock.W(row.state).text, "Invited") end
    end
    R:ClosePanel()
    collect(false)
end)

test("card time: clock today, weekday this week, date before", function()
    local now = time()
    check(R.CardTime(now):find(date("%H:%M", now), 1, true), "today: " .. R.CardTime(now))
    local t2 = now - 3 * 86400
    check(R.CardTime(t2):find(date("%a", t2), 1, true), "this week")
    local t3 = now - 20 * 86400
    check(R.CardTime(t3):find(date("%d %b", t3), 1, true), "older")
    eq(R.CardTime(nil), "")
    local th = TG.db.threads["W:newbie"]
    local _, _, at = R.CardLine(th)
    eq(at, th.msgs[#th.msgs].t, "line time is the shown message's time")
end)

test("starting LFM asks to clear old cards; recent ones and your group stay", function()
    -- start clean
    for _, k in ipairs(R:Keys("requests")) do TG:ForgetContact(k) end
    collect(true)
    T.Whisper("Oldie", "lf group earlier")
    T.Whisper("Oldmember", "inv pls")
    collect(false)
    TG.db.threads["W:oldie"].msgs[1].t = time() - 3600
    local om = TG.db.threads["W:oldmember"]
    om.msgs[1].t = time() - 3600
    om.joined = true
    collect(true)
    T.Whisper("Fresh", "lf group now")
    collect(false)
    eq(#R:OldKeys(), 1, "one old card")
    Mock.popups = {}
    R:SetRecruiting(true)
    local p = Mock.popups[#Mock.popups]
    eq(p and p.which, "TELEGNOME_CLEAR_OLD")
    eq(p and p.a, 1, "count in the question")
    StaticPopupDialogs.TELEGNOME_CLEAR_OLD.OnAccept()
    check(not (TG.db.threads["W:oldie"] and TG.db.threads["W:oldie"].req), "old card cleared")
    check(TG.db.threads["W:fresh"] and TG.db.threads["W:fresh"].req, "recent card kept")
    check(TG.db.threads["W:oldmember"] and TG.db.threads["W:oldmember"].req, "group member kept")
    -- nothing old: no question
    R:SetRecruiting(false)
    Mock.popups = {}
    R:SetRecruiting(true)
    eq(#Mock.popups, 0, "no question without old cards")
    R:SetRecruiting(false)
end)

test("a new group finder listing asks too, but not the listing you log in with", function()
    collect(true)
    T.Whisper("Stale", "hi")
    collect(false)
    TG.db.threads["W:stale"].msgs[1].t = time() - 3600
    R.checkedOnce, R.wasHosting = nil, nil
    Mock.listed = true
    local orig = R.IsHosting
    R.IsHosting = function() return Mock.listed end
    Mock.popups = {}
    R:CheckHosting() -- first check after login: already listed
    eq(#Mock.popups, 0, "not at login")
    Mock.listed = false
    R:CheckHosting()
    Mock.listed = true
    R:CheckHosting() -- a new listing
    eq(Mock.popups[#Mock.popups] and Mock.popups[#Mock.popups].which, "TELEGNOME_CLEAR_OLD")
    Mock.listed = false
    R:CheckHosting()
    R.IsHosting = orig
end)

test("opening the Lobby doesn't mark the first card as read", function()
    for _, k in ipairs(R:AllKeys()) do TG:ForgetContact(k) end
    TG.UI:Show()
    TG.UI:SetTab("queue")
    collect(true)
    T.Whisper("Firstcard", "lf group") -- arrives while the empty Lobby is open
    eq(TG.db.threads["W:firstcard"].unread, 1, "unread while on the overview")
    TG.UI:SetTab("all")
    TG.UI:SetTab("queue")
    eq(TG.db.threads["W:firstcard"].unread, 1, "still unread after switching tabs")
    T.Whisper("Secondcard", "me too")
    R:Dismiss("W:firstcard")
    eq(TG.db.threads["W:secondcard"].unread, 1, "dismissing one leaves the next unread")
    TG.UI:Open("W:secondcard")
    eq(TG.db.threads["W:secondcard"].unread, 0, "read when you open it")
    TG.UI:SetTab("all")
    collect(false)
end)

test("auto-invited: no second pop-up asking to invite", function()
    Mock.friends = { { name = "Keyfriend", connected = true, guid = "Player-1-keyfriend" } }
    TG.UI.frame:Hide()
    TG.db.settings.autoInviteWord = "inv"
    R:StartAuto()
    Mock.invited, T.notices = {}, {}
    T.Whisper("Keyfriend", "inv")
    eq(#Mock.invited, 1, "invited")
    eq(#T.notices, 0, "no \"wants an invite\"")
    R:StopAuto()
    TG.db.settings.autoInviteWord = ""
    Mock.friends = {}
end)

test("the auto-reply isn't \"Replied\"", function()
    collect(true)
    T.Whisper("Dndguy", "room?")
    Mock.Fire("CHAT_MSG_WHISPER_INFORM", TG.AUTO_PREFIX .. "busy", "Dndguy", "", "", "Dndguy", "", 0, 0, "", 0, 9, "")
    local th = TG.db.threads["W:dndguy"]
    check(not R.Replied(th), "not replied")
    eq((R.CardLine(th)), "room?")
    collect(false)
end)

test("a new listing asks about old cards also when Business was open", function()
    collect(true)
    T.Whisper("Oldbiz", "hi")
    collect(false)
    TG.db.threads["W:oldbiz"].msgs[1].t = time() - 3600
    TG.Business:Start(30)
    R.checkedOnce, R.wasHosting = true, false
    local orig = R.IsHosting
    R.IsHosting = function() return Mock.listed end
    Mock.listed, Mock.popups = true, {}
    R:CheckHosting()
    eq(Mock.popups[#Mock.popups] and Mock.popups[#Mock.popups].which, "TELEGNOME_CLEAR_OLD")
    Mock.listed = false
    R:CheckHosting()
    R.IsHosting = orig
    TG.Business:Stop()
end)
