-- 1.3.1, second review: unsent text, what counts as read, folding, Lobby questions, pop-ups taking turns,
-- names with letters beyond a-z, dungeons as a ghost, communities.

local UI, R, C, D, Toast = TG.UI, TG.Requests, TG.Channels, TG.Instances, TG.Toast

local function clean()
    for k in pairs(TG.db.threads) do TG.db.threads[k] = nil end
    for k in pairs(TG.db.contacts) do TG.db.contacts[k] = nil end
    UI.selected, UI.selectedByTab = nil, {}
    if UI.drafts then for k in pairs(UI.drafts) do UI.drafts[k] = nil end end
    if UI.frame then UI:CloseOverlays() UI.frame:Hide() end
    TG.db.collapsed = {}
end

-- What the game does every frame while the window is up.
local function frame() UI:UpdateCovered() end

---------------------------------------------------------------------------
-- The message box
---------------------------------------------------------------------------

test("unsent text stays with its conversation", function()
    clean()
    T.Whisper("Anna", "hi")
    T.Whisper("Bo", "hello")
    UI:Show()
    UI:Select("W:anna")
    UI.input:SetText("secret for Anna")
    UI:Select("W:bo")
    eq(UI.input:GetText(), "", "Bo's box is empty")
    UI:Select("W:anna")
    eq(UI.input:GetText(), "secret for Anna", "Anna's text is back")
    -- the list says there's something unsent
    UI:Select("W:bo")
    UI.list:SetHeight(900)
    UI:RefreshList()
    local seen
    for _, r in ipairs(UI.rows) do
        if r:IsShown() and r.key == "W:anna" then seen = r.preview:GetText() end
    end
    check(seen and seen:find("Draft:") and seen:find("secret for Anna"), "preview: " .. tostring(seen))
end)

test("sending or closing the conversation clears the unsent text", function()
    UI:Select("W:anna")
    UI.input:SetText("on my way")
    Mock.sent = {}
    Mock.W(UI.input).scripts.OnEnterPressed(UI.input)
    eq(Mock.sent[1] and Mock.sent[1].to, "Anna")
    UI:Select("W:bo")
    UI:Select("W:anna")
    eq(UI.input:GetText(), "", "sent text doesn't come back")
    UI.input:SetText("half a line")
    TG:DeleteThread("W:anna")
    eq(UI.input:GetText(), "", "not in the next conversation's box")
    T.Whisper("Anna", "me again")
    UI:Select("W:anna")
    eq(UI.input:GetText(), "", "nor in a new conversation with the same person")
end)

---------------------------------------------------------------------------
-- Read or not
---------------------------------------------------------------------------

test("a message under New chat, Settings or help isn't read", function()
    clean()
    T.Whisper("Anna", "hi")
    UI:Show()
    UI:Select("W:anna")
    for name, page in pairs({ newchat = TG.NewChat, settings = TG.Settings }) do
        page:Open()
        frame()
        T.Whisper("Anna", "are you there?")
        frame()
        eq(TG.db.threads["W:anna"].unread, 1, name .. " covers the conversation")
        page:Close()
        frame()
        eq(TG.db.threads["W:anna"].unread, 0, name .. " closed: read")
    end
    TG.Help:Show("all")
    T.Whisper("Anna", "hello?")
    frame()
    eq(TG.db.threads["W:anna"].unread, 1, "help covers it")
    TG.Help:Close()
    frame()
    eq(TG.db.threads["W:anna"].unread, 0)
end)

test("opening Settings from a closed window doesn't mark the conversation behind it as read", function()
    clean()
    T.Whisper("Anna", "hi")
    UI:Show(); frame(); UI.frame:Hide()
    T.Whisper("Anna", "important")
    SlashCmdList.TELEGNOME("config")
    frame()
    eq(TG.db.threads["W:anna"].unread, 1, "still unread behind Settings")
    TG.NewChat:Open() -- from one page to the next
    frame()
    eq(TG.db.threads["W:anna"].unread, 1, "still unread behind New chat")
    TG.NewChat:Close()
    frame()
    eq(TG.db.threads["W:anna"].unread, 0, "read when it's on screen")
end)

test("a message while the whole interface is hidden stays unread", function()
    clean()
    T.Whisper("Anna", "hi")
    UI:Show(); UI:Select("W:anna"); frame()
    UIParent:Hide()
    T.Whisper("Anna", "during the cutscene")
    UIParent:Show()
    eq(TG.db.threads["W:anna"].unread, 1)
    frame()
    eq(TG.db.threads["W:anna"].unread, 0, "read once it's back on screen")
end)

test("clicking a pop-up closes New chat and Search on top of the conversation", function()
    clean()
    T.Whisper("Anna", "hi")
    T.Whisper("Bo", "hi")
    UI:Show()
    UI:Select("W:bo")
    TG.NewChat:Open()
    T.Whisper("Anna", "look at this")
    eq(Toast.key, "W:anna", "her pop-up shows")
    Toast.frame:Click()
    eq(UI.selected, "W:anna")
    check(not TG.NewChat:IsShown(), "New chat is out of the way")
    TG.Search:Open()
    T.Whisper("Bo", "and this")
    Toast.frame:Click()
    eq(UI.selected, "W:bo")
    check(not TG.Search:IsShown(), "so is Search")
end)

test("the unread key opens the Party chat the counter counts", function()
    clean()
    T.FollowQuiet("PARTY")
    TG.db.threads["C:PARTY"].unread = 0
    T.Chat("CHAT_MSG_PARTY", "Tanky", "pulling")
    eq(TG:TotalUnread(), 1)
    eq(TG:MostRecentUnread(), "C:PARTY")
    C:Unfollow("C:PARTY")
end)

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

test("More channels: can be unfolded, and a channel can come back from it", function()
    clean()
    T.FollowQuiet("SAY")
    UI:Show()
    UI.list:SetHeight(900)
    TG.db.threads["C:SAY"].inAll = false
    UI:RefreshList()
    local function header(id)
        for _, r in ipairs(UI.rows) do if r:IsShown() and r.header == id then return r end end
    end
    local function listed()
        for _, r in ipairs(UI.rows) do if r:IsShown() and r.key == "C:SAY" then return true end end
        return false
    end
    UI.selected = nil
    UI:RefreshList()
    check(header("all_more"), "the section is there")
    check(not listed(), "folded to begin with")
    header("all_more"):Click()
    check(listed(), "one click unfolds it")
    header("all_more"):Click()
    check(not listed(), "and folds it again")
    C:OpenMenu("C:SAY", UI.frame)
    Mock.MenuItem("^Show under Channels").fn()
    check(TG.db.threads["C:SAY"].inAll ~= false, "back under Channels")
    Mock.MenuItem("^Show under Channels").fn()
    eq(TG.db.threads["C:SAY"].inAll, false, "and away again")
    C:Unfollow("C:SAY")
end)

test("muting shows under the name straight away", function()
    clean()
    T.Whisper("Anna", "hi")
    UI:Show(); UI:Select("W:anna")
    TG:SetMuted("W:anna", true)
    check(UI.subHeader:GetText():find("Muted"), "sub header: " .. tostring(UI.subHeader:GetText()))
    TG:SetMuted("W:anna", false)
    check(not UI.subHeader:GetText():find("Muted"), "and goes again")
end)

test("a pressed button's text only moves when it's centred", function()
    local b = TG.Style.Button(UIParent, "Go", 80, 22)
    Mock.W(b).scripts.OnMouseDown(b)
    eq(Mock.W(b.fs).points[#Mock.W(b.fs).points][3], -1, "centred text moves")
    b.fs:ClearAllPoints()
    b.fs:SetPoint("LEFT", 10, 0)
    b.fs:SetPoint("RIGHT", -22, 0)
    Mock.W(b).scripts.OnMouseDown(b)
    Mock.W(b).scripts.OnMouseUp(b)
    eq(#Mock.W(b.fs).points, 2, "text at the left keeps its two anchors")
end)

test("a busy open conversation doesn't grow without end", function()
    clean()
    T.FollowQuiet("SAY")
    UI:Show(); UI:Select("C:SAY")
    for i = 1, 400 do T.Chat("CHAT_MSG_SAY", "P" .. (i % 7), "line " .. i) end
    check(#UI.msgs.items <= 290, #UI.msgs.items .. " lines on screen")
    C:Unfollow("C:SAY")
end)

---------------------------------------------------------------------------
-- Names and words beyond a-z
---------------------------------------------------------------------------

test("åsa and Åsa are one person", function()
    clean()
    TG:OpenConversation(TG:WhisperInfo("åsa"))
    T.Whisper("Åsa", "hej!")
    local n = 0
    for _ in pairs(TG.db.threads) do n = n + 1 end
    eq(n, 1, "one conversation")
    eq(TG.WhisperKey("ÅSA ÖBERG"), "W:åsa öberg")
    eq(TG.WhisperKey("Ёлка Ящер"), "W:ёлка ящер", "Cyrillic too")
    eq(TG.Lower("5×3 ß"), "5×3 ß", "signs are left alone")
end)

test("conversations split by a capital letter are joined at login", function()
    clean()
    TG.db.threads["W:Åsa"] = { kind = "WHISPER", name = "Åsa", unread = 0, order = 5, msgs = { { t = 10, text = "first" } } }
    TG.db.threads["W:åsa"] = { kind = "WHISPER", name = "åsa", unread = 0, order = 6, msgs = { { t = 20, text = "second", out = true } } }
    TG.db.grouped = { ["W:Åsa"] = time() - 60 }
    T.Relog()
    UI, R, C, D, Toast = TG.UI, TG.Requests, TG.Channels, TG.Instances, TG.Toast
    eq(T.Texts("W:åsa"), "first | second")
    check(TG.db.threads["W:Åsa"] == nil, "one key left")
    check(TG.db.grouped["W:åsa"], "grouped-with follows")
end)

test("search and alert words find å in Å", function()
    clean()
    T.Whisper("Anna", "ÅTERSAMLING i kväll")
    eq(#TG.Search.Find("återsamling"), 1)
    eq(C.MatchWords("återsamling", "ÅTERSAMLING i kväll"), "återsamling")
end)

test("a search result still jumps to its message after old ones were pushed out", function()
    clean()
    for i = 1, 200 do T.Whisper("Anna", i == 150 and "the needle" or ("line " .. i)) end
    UI:Show()
    TG.Search:Open(nil, "needle")
    TG.Search:Run()
    for i = 1, 5 do T.Whisper("Anna", "more " .. i) end
    local shown
    local was = UI.msgs.Reveal
    UI.msgs.Reveal = function(_, idx) shown = idx end
    TG.Search.rows[1]:Click()
    UI.msgs.Reveal = was
    eq(TG.db.threads["W:anna"].msgs[shown].text, "the needle")
end)

---------------------------------------------------------------------------
-- Lobby
---------------------------------------------------------------------------

local function cards()
    clean()
    TG.db.settings.recruiting = true
    R:SetView("requests")
    T.Whisper("Magus", "lvl 60 mage")
    T.Whisper("Healy", "60 priest")
    T.Whisper("Tanky", "60 warrior")
    TG.db.threads["W:magus"].class = "MAGE"
    TG.db.threads["W:healy"].class = "PRIEST"
    TG.db.threads["W:tanky"].class = "WARRIOR"
end

test("Decline all and Clear all only touch the class you're looking at", function()
    cards()
    R.classFilter = "MAGE"
    Mock.popups = {}
    R:ConfirmDeclineAll()
    local p = Mock.popups[1]
    eq(p.a, "1 Mage requests")
    StaticPopupDialogs[p.which].OnAccept(p.frame, p.data)
    Mock.Flush(5)
    check(TG.db.threads["W:magus"] == nil, "the mage is declined")
    check(TG.db.threads["W:healy"] and TG.db.threads["W:tanky"], "the others stay")
    R.classFilter = "PRIEST"
    R:ConfirmClearAll()
    p = Mock.popups[2]
    StaticPopupDialogs[p.which].OnAccept(p.frame, p.data)
    check(TG.db.threads["W:healy"] == nil and TG.db.threads["W:tanky"], "only the priest is cleared")
    R.classFilter = nil
end)

test("someone who whispers while you're asked isn't declined unseen", function()
    cards()
    Mock.popups = {}
    R:ConfirmDeclineAll()
    local p = Mock.popups[1]
    T.Whisper("Latecomer", "60 rogue")
    R:SetView("business") -- and looking at the other side meanwhile doesn't change who is meant
    StaticPopupDialogs[p.which].OnAccept(p.frame, p.data)
    Mock.Flush(5)
    check(TG.db.threads["W:latecomer"], "still there")
    check(TG.db.threads["W:magus"] == nil and TG.db.threads["W:healy"] == nil, "the ones you were asked about are gone")
    R:SetView("requests")
    TG.db.settings.recruiting = false
end)

test("auto-invite works for someone you declined for an earlier group", function()
    clean()
    TG.db.settings.recruiting = true
    T.Whisper("Again", "60 rogue")
    R:Decline("W:again")
    TG.db.settings.recruiting = false
    Mock.Flush(600)
    TG.db.settings.autoInviteWord = "123"
    R:StartAuto()
    Mock.invited = {}
    T.Whisper("Again", "123")
    eq(#Mock.invited, 1, "invited")
    R:StopAuto()
end)

test("Business left paused comes back after logging in", function()
    clean()
    local s = TG.db.settings
    s.business, s.businessPaused, s.businessUntil = true, true, nil -- you were listed when you logged out
    Mock.listed = false
    T.Relog()
    UI, R, C, D, Toast = TG.UI, TG.Requests, TG.Channels, TG.Instances, TG.Toast
    Mock.Flush(20)
    check(TG.Business:IsOn(), "open again")
    TG.Business:Stop()
end)

test("logging in while listed isn't a new listing", function()
    clean()
    TG.db.threads["W:old"] = { kind = "WHISPER", name = "Old", req = true, unread = 0, order = 1, reqT = time() - 7200,
        msgs = { { t = time() - 7200, text = "lf group" } } }
    Mock.listed, Mock.popups = false, {}
    Mock.frames, Mock.timers, StaticPopupDialogs = {}, {}, {}
    LoadAddon()
    TG = ns.TG
    Mock.Fire("ADDON_LOADED", "Telegnome")
    Mock.Fire("PLAYER_LOGIN")
    Mock.Fire("PLAYER_ENTERING_WORLD", false, true)
    Mock.Flush(1)
    Mock.listed = true -- the game says so a moment after the loading screen
    Mock.Fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    eq(#Mock.popups, 0, "not asked")
    Mock.listed = false
    Mock.Flush(20)
    Mock.Fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    Mock.listed = true
    Mock.Fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    eq(Mock.popups[1] and Mock.popups[1].which, "TELEGNOME_CLEAR_OLD", "a new one later on: asked")
    Mock.listed = false
    Mock.Fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    UI, R, C, D, Toast = TG.UI, TG.Requests, TG.Channels, TG.Instances, TG.Toast
end)

test("the time next to Start is the time that's running", function()
    clean()
    local s = TG.db.settings
    s.businessForever = true
    TG.Business:Start(45)
    eq(TG.Business.DurationLabel(), "45 min left", "/tg business 45 with Until I stop it chosen")
    TG.Business:Stop()
    eq(TG.Business.DurationLabel(), "Until I stop it")
    s.businessForever = false
end)

---------------------------------------------------------------------------
-- Pop-ups
---------------------------------------------------------------------------

local function endPopup() Toast.remaining = 0; Toast:OnUpdate(0.01) end

test("pop-ups take turns instead of wiping each other out", function()
    clean()
    Toast:Create()
    Toast.waiting = {}
    if Toast.expanded then Toast:Collapse() end
    local followed
    Toast:Notice("In a dungeon", "Click to follow Party chat", function() followed = true end)
    Toast:Notice("New mail", "from Thrall")
    eq(Toast.full.title:GetText(), "In a dungeon", "the first one stays")
    Toast.frame:Click()
    check(followed, "and can be clicked")
    eq(Toast.full.title:GetText(), "New mail", "then the next one")
    endPopup()
    check(not Toast.expanded, "then it folds up")
end)

test("a message doesn't take away a pop-up you can answer", function()
    T.Whisper("Bo", "hi")
    Toast.waiting = {}
    if Toast.expanded then Toast:Collapse() end
    Toast:Notice("Pal wants an invite", "Click to invite", function() end)
    T.Whisper("Anna", "hello")
    check(Toast.full.title:GetText():find("Anna"), "the message shows")
    endPopup()
    eq(Toast.full.title:GetText(), "Pal wants an invite", "and the invite comes back")
    endPopup()
    check(not Toast.expanded)
end)

test("\"(2 new)\" is about the person named in the pop-up", function()
    Toast.waiting = {}
    T.Whisper("Anna", "one")
    T.Whisper("Bo", "two")
    check(not Toast.full.title:GetText():find("new%)"), "one from Bo: " .. Toast.full.title:GetText())
    T.Whisper("Bo", "three")
    check(Toast.full.title:GetText():find("%(2 new%)"), "two from Bo")
    endPopup()
end)

---------------------------------------------------------------------------
-- Chat details
---------------------------------------------------------------------------

test("a whisper Telegnome can't keep stays in the main chat", function()
    TG.db.settings.hideFromChat = true
    local bn = Mock.filters.CHAT_MSG_BN_WHISPER
    local function args(author, bnID) return "hi", author, "", "", "", "", 0, 0, "", 0, 1, "", bnID end
    eq(bn(nil, "CHAT_MSG_BN_WHISPER", args("|Kq1|k", 0)), false, "no Battle.net id")
    eq(bn(nil, "CHAT_MSG_BN_WHISPER", args("|Kq1|k", 7)), true, "with one it's hidden")
    eq(Mock.filters.CHAT_MSG_WHISPER(nil, "CHAT_MSG_WHISPER", args("", nil)), false, "no name")
    TG.db.settings.hideFromChat = false
end)

test("\"X is away\" is said once, not after every message", function()
    clean()
    T.Whisper("Anna", "brb")
    local function count()
        local n = 0
        for _, m in ipairs(TG.db.threads["W:anna"].msgs) do if m.sys then n = n + 1 end end
        return n
    end
    for i = 1, 3 do
        T.Chat("CHAT_MSG_WHISPER_INFORM", "Anna", "msg " .. i)
        T.Chat("CHAT_MSG_AFK", "Anna", "Away")
    end
    eq(count(), 1)
    Mock.Advance(700)
    T.Chat("CHAT_MSG_AFK", "Anna", "Away")
    eq(count(), 2, "again after a while")
end)

test("communities have a name, and their messages arrive", function()
    clean()
    C_Club = {
        GetClubInfo = function(id) return id == "217388342" and { name = "Swedish Gnomes" } or nil end,
        GetStreamInfo = function(_, s) return s == "1" and { name = "General" } or nil end,
        SendMessage = function(c, s, t) Mock.sent[#Mock.sent + 1] = { kind = "CLUB", to = c .. "/" .. s, text = t } end,
    }
    local raw = "Community:217388342:1"
    eq(C.NiceName(raw), "Swedish Gnomes - General")
    eq(C.NiceName("Trade - City"), "Trade")
    local key = C:Follow("CHANNEL", raw)
    eq((TG:ThreadDisplay(key)), "Swedish Gnomes - General")
    Mock.Fire("CHAT_MSG_COMMUNITIES_CHANNEL", "hej alla", "Anna", "", "6. " .. raw, "Anna", "", 0, 6, raw, 0, 1, "Player-1-anna")
    eq(T.Texts(key), "hej alla")
    Mock.sent = {}
    TG:Send(key, "hej!")
    eq(Mock.sent[1] and Mock.sent[1].to, "217388342/1")
    C:Unfollow(key)
    C_Club = nil
end)

---------------------------------------------------------------------------
-- Dungeons
---------------------------------------------------------------------------

test("dying and running back doesn't unfollow the dungeon's chat", function()
    clean()
    TG.db.settings.instanceChat = "always"
    Mock.group.inGroup = true
    Mock.instance = { inside = true, type = "party", name = "Deadmines" }
    D:Check()
    check(TG.db.threads["C:PARTY"], "followed")
    Mock.instance = { inside = false, type = "none" }
    UnitIsGhost = function() return true end
    D:Check()
    check(TG.db.threads["C:PARTY"], "still followed as a ghost")
    UnitIsGhost = function() return false end
    D:Check()
    check(TG.db.threads["C:PARTY"] == nil, "alive outside: left")
    UnitIsGhost = nil
end)

test("the party becomes a raid inside: Raid chat is followed too", function()
    Mock.instance = { inside = true, type = "party", name = "Blackrock Spire" }
    D:Check()
    check(TG.db.threads["C:PARTY"] and not TG.db.threads["C:RAID"], "a party to begin with")
    Mock.group.inRaid = true
    Mock.Fire("GROUP_ROSTER_UPDATE")
    check(TG.db.threads["C:RAID"], "Raid chat follows")
    Mock.instance = { inside = false, type = "none" }
    D:Check()
    check(TG.db.threads["C:RAID"] == nil and TG.db.threads["C:PARTY"] == nil, "both gone when you leave")
    Mock.group.inGroup, Mock.group.inRaid = false, false
    TG.db.settings.instanceChat = "ask"
end)

---------------------------------------------------------------------------
-- The message view
---------------------------------------------------------------------------

test("making the window smaller keeps the newest message in view", function()
    clean()
    T.Whisper("Anna", "hi")
    UI:Show(); UI:Select("W:anna")
    local v = UI.msgs
    v.frame:SetSize(400, 300)
    for i = 1, 60 do T.Whisper("Anna", "line " .. i) end
    check(math.abs(v:Scroll() - v:Range()) < 1, "at the end")
    v.frame:SetSize(400, 120)
    Mock.W(v.frame).scripts.OnSizeChanged(v.frame)
    Mock.Flush(1)
    check(math.abs(v:Scroll() - v:Range()) < 1, "still at the end after shrinking")
    v:ScrollTo(20)
    v.frame:SetSize(400, 200)
    Mock.W(v.frame).scripts.OnSizeChanged(v.frame)
    Mock.Flush(1)
    eq(v:Scroll(), 20, "scrolled up: stays where you are")
end)

test("the player search asks for the guild's members", function()
    clean()
    local asked = 0
    C_GuildInfo.GuildRoster = function() asked = asked + 1 end
    TG.Picker:Open()
    check(asked > 0, "asked the game")
    TG.Picker.cat = "guild"
    Mock.guild.members = { { name = "Guildie", class = "MAGE" } }
    local was = GetGuildRosterInfo
    GetGuildRosterInfo = function(i) local m = Mock.guild.members[i] if m then return m.name, "Member", 1, 60, "Mage", nil, nil, nil, true, nil, m.class end end
    Mock.Fire("GUILD_ROSTER_UPDATE")
    Mock.Flush(1)
    eq(TG.Picker.results[1] and TG.Picker.results[1].name, "Guildie", "the list fills in")
    GetGuildRosterInfo = was
    Mock.guild.members = {}
    TG.NewChat:Close()
end)

test("choosing a theme recolours the open conversation", function()
    clean()
    T.Whisper("Anna", "hi")
    UI:Show(); UI:Select("W:anna")
    local drawn = 0
    local was = UI.msgs.Fill
    UI.msgs.Fill = function(...) drawn = drawn + 1 return was(...) end
    TG.Style.SetTheme(TG.Style.THEMES[2].id)
    UI.msgs.Fill = nil
    check(drawn > 0, "the bubbles are drawn again")
    TG.Style.SetTheme("brass")
end)

test("/tg demo chat shows Chats also when the samples are already on", function()
    clean()
    SlashCmdList.TELEGNOME("demo lfm")
    check(TG.Demo.on and UI.tab == "queue", "the Lobby samples")
    SlashCmdList.TELEGNOME("demo chat")
    check(TG.Demo.on, "still on")
    eq(UI.tab, "all")
    SlashCmdList.TELEGNOME("demo off")
end)
