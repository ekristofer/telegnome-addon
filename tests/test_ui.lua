-- The main window and the smaller windows: they open, fill and switch without errors; text size,
-- window size, list sections, search, notes, picker, help, new chat, settings pages, demo.

local UI = TG.UI

test("window opens on Chats and lists conversations", function()
    T.Whisper("Listguy", "hello")
    UI:Show()
    check(UI.frame and UI.frame:IsShown(), "shown")
    UI:SetTab("all")
    UI:RefreshList()
    local found = false
    for _, e in ipairs(UI:BuildEntries()) do if e.key == "W:listguy" then found = true end end
    check(found, "conversation listed")
end)

test("selecting a conversation marks it read and shows it", function()
    UI:Select("W:listguy")
    eq(TG.db.threads["W:listguy"].unread, 0)
    check(UI:IsViewing("W:listguy"), "viewing")
end)

test("a new message in the open conversation isn't unread", function()
    T.Whisper("Listguy", "again")
    eq(TG.db.threads["W:listguy"].unread, 0)
end)

test("text sizes", function()
    for _, size in ipairs({ "small", "normal", "large", "larger" }) do
        TG.db.settings.textSize = size
        UI:ApplyTextSize()
    end
    eq(UI.TEXT_SIZES.larger, 4)
    local h = Mock.W(UI.input).h
    check(h >= 30 and h <= 38, "input height capped: " .. tostring(h))
    TG.db.settings.textSize = "normal"
    UI:ApplyTextSize()
end)

test("window size 80-160, applied as scale", function()
    UI:SetScaleSetting(125)
    eq(TG.db.settings.uiScale, 125)
    eq(UI.frame:GetScale(), 1.25)
    UI:SetScaleSetting(500)
    eq(TG.db.settings.uiScale, 160, "clamped")
    UI:SetScaleSetting(100)
end)

test("opacity", function()
    UI:SetOpacity(50)
    eq(TG.db.settings.opacity, 50)
    UI:SetOpacity(10)
    eq(TG.db.settings.opacity, UI.MIN_OPACITY, "minimum")
    UI:SetOpacity(100)
end)

test("Lobby tab and back to Lobby button", function()
    UI:SetTab("queue")
    UI:SetTab("all")
    UI:UpdateNewButton()
end)

test("sorting and sections", function()
    for _, how in ipairs({ "name", "unread", "recent" }) do UI:SetSort(how) UI:RefreshList() end
    eq(TG.db.settings.listSort, "recent")
    UI:OrderedSections()
end)

test("pin and archive", function()
    TG:SetFavorite("W:listguy", true)
    eq(TG:SectionOf(TG.db.threads["W:listguy"]), "fav")
    TG:SetFavorite("W:listguy", false)
    TG:SetArchived("W:listguy", true)
    check(TG:IsArchived(TG.db.threads["W:listguy"]), "archived")
    T.Whisper("Listguy", "back again")
    check(not TG:IsArchived(TG.db.threads["W:listguy"]), "a new message brings it back")
end)

test("contact menu builds", function()
    UI:OpenContactMenu("W:listguy", UIParent)
end)

test("search finds messages", function()
    local F = TG.Search
    local res = F.Find("back again")
    check(#res >= 1 and res[1].key == "W:listguy", "found")
    eq(#F.Find("x"), 0, "too short")
    F:Open(nil, "hello")
    F:Close()
end)

test("notes and {name} {class} {level}", function()
    TG.Social:SetNote("W:listguy", "tank, nice")
    eq(TG.Social:GetNote("W:listguy"), "tank, nice")
    local th = TG.db.threads["W:listguy"]
    th.class, th.level = "PRIEST", 33
    eq(TG.Social.Expand("Hi {name} the {class} ({level}) {other}", "W:listguy"), "Hi Listguy the Priest (33) {other}")
end)

test("player search lists recent contacts, never yourself", function()
    local P = TG.Picker
    local all = P:Gather("")
    local me = false
    for _, e in ipairs(all) do if e.key == TG.WhisperKey(Mock.player.name:lower()) then me = true end end
    check(not me, "not yourself")
    P:Open()
    P:Refresh()
    P:Close()
end)

test("new chat pages", function()
    local N = TG.NewChat
    N:Open()
    for _, page in ipairs({ "dm", "group", "channel" }) do N.Go(page) end
    N:Close()
end)

test("help and what's new", function()
    TG.Help:Show("all")
    TG.Help:Close()
    TG.Help:ShowWhatsNew()
end)

test("every Settings page opens and refreshes", function()
    for _, page in ipairs({ "notify", "window", "chat", "requests", "data", "help" }) do
        TG.Settings:Open(page)
        TG.Settings:Refresh()
    end
    TG.Settings:Open("requests", "business")
    TG.Settings:Close()
end)

test("mail text", function()
    TG.db.settings.mailText = "New mail from {from}"
    eq(TG.Mail.Text({ { name = "Bob", n = 1 } }), "New mail from Bob")
    eq(TG.Mail.FromText({ { name = "A", n = 1 }, { name = "B", n = 2 } }), "A and B (2) and maybe more")
end)

test("minimap button updates", function()
    TG.Minimap:Update()
end)

test("demo mode starts and stops", function()
    SlashCmdList.TELEGNOME("demo chat")
    SlashCmdList.TELEGNOME("demo lfm")
    SlashCmdList.TELEGNOME("demo business")
    SlashCmdList.TELEGNOME("demo off")
    check(not TG.Demo.on, "off again")
end)

test("slash commands run without errors", function()
    for _, cmd in ipairs({ "", "sort name", "sort recent", "opacity 80", "opacity 100", "size 110", "size 100",
        "dnd", "dnd", "theme steel", "theme brass", "counter", "counter", "names", "whatsnew", "lobby", "channels" }) do
        SlashCmdList.TELEGNOME(cmd)
    end
end)

test("themes", function()
    for _, name in ipairs({ "orange", "horde", "alliance", "arcane", "fel", "steel", "brass" }) do
        SlashCmdList.TELEGNOME("theme " .. name)
    end
    eq(TG.db.settings.theme, "brass")
end)

test("right-click a person: Telegnome's own menu, never the game's", function()
    local gameMenu = 0
    FriendsFrame_ShowDropdown = function() gameMenu = gameMenu + 1 end
    FriendsFrame_ShowBNDropdown = FriendsFrame_ShowDropdown
    T.Whisper("Menu Person", "hi")
    UI:OpenContactMenu("W:menu person", UIParent)
    eq(gameMenu, 0, "the game's menu isn't opened")
    for _, want in ipairs({ "^Invite to group", "^Add friend", "^Ignore", "^Copy name", "^Add note", "^Forget contact" }) do
        check(Mock.MenuItem(want), want)
    end
    Mock.invited = {}
    Mock.MenuItem("^Invite to group").fn()
    eq(Mock.invited[1] and Mock.invited[1].name, "Menu Person")
    Mock.popups = {}
    Mock.MenuItem("^Copy name").fn()
    eq(Mock.popups[1] and Mock.popups[1].data, "Menu Person")
    FriendsFrame_ShowDropdown, FriendsFrame_ShowBNDropdown = nil, nil
end)

test("right-click a Battle.net friend: invite only when they're in this game", function()
    Mock.bnFriends = { { bnetAccountID = 5, accountName = "Mo", battleTag = "Mo#11",
        gameAccountInfo = { isOnline = true, clientProgram = "WoW", characterName = "Molly Mo" } } }
    TG.db.threads["BN:Mo#11"] = { kind = "BN", name = "Mo", battleTag = "Mo#11", msgs = {}, unread = 0 }
    UI:OpenContactMenu("BN:Mo#11", UIParent)
    check(Mock.MenuItem("^Invite Molly Mo"), "invite by character")
    Mock.bnFriends[1].gameAccountInfo.clientProgram = "App"
    UI:OpenContactMenu("BN:Mo#11", UIParent)
    check(not Mock.MenuItem("^Invite "), "no invite in the launcher")
    check(Mock.MenuItem("^Copy BattleTag"), "copy")
    TG:ForgetContact("BN:Mo#11")
    Mock.bnFriends = {}
end)

test("a message that came in under a panel counts as read when the panel closes", function()
    UI:Show()
    UI:CloseOverlays()
    UI:Select("W:listguy")
    TG.Search:Open()
    UI:UpdateCovered()
    T.Whisper("Listguy", "psst")
    eq(TG.db.threads["W:listguy"].unread, 1, "covered")
    TG.Search:Close()
    UI:UpdateCovered()
    eq(TG.db.threads["W:listguy"].unread, 0, "on screen again")
end)

test("typing a two-part name offers to whisper it", function()
    local P = TG.Picker
    local offered
    P.search = P.search or { GetText = function() return "" end }
    local get = P.search.GetText
    P.search.GetText = function() return "nova  starling" end
    for _, e in ipairs(P:Gather("nova  starling")) do if e.cat == "new" then offered = e end end
    P.search.GetText = get
    check(offered, "an entry")
    eq(offered and offered.info.name, "Nova Starling")
end)

test("the list preview shows raid icons, and search skips hidden guild messages", function()
    check(UI.PreviewOf({ kind = "WHISPER", msgs = { { text = "kill {skull}" } } }):find("RaidTargetingIcon_8"), "icon")
    TG.db.threads["C:GUILD"] = { kind = "CHANNEL", ctype = "GUILD", name = "Guild", unread = 0,
        msgs = { { t = time(), text = "|Kw112|k", saved = true } } }
    eq(#TG.Search.Find("w112"), 0)
    TG.db.threads["C:GUILD"] = nil
end)
