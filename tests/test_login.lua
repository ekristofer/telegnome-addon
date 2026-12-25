-- What happens across logins: saved conversations keep their place, and doubles from before 1.3.1 are joined.

test("a whisper after logging in again goes on in the same conversation", function()
    T.Whisper("Pal", "before")
    T.Relog()
    T.Whisper("Pal", "after")
    local n = 0
    for key in pairs(TG.db.threads) do if key:lower() == "w:pal" then n = n + 1 end end
    eq(n, 1, "conversations with Pal")
    eq(T.Texts("W:pal"), "before | after")
    T.Relog()
    T.Relog()
    eq(T.Texts("W:pal"), "before | after", "nothing lost two logins later")
end)

test("doubles from before 1.3.1 are joined: messages, pin, unread, note", function()
    local now = time()
    TG.db.threads["w:mage friend"] = { kind = "WHISPER", name = "Mage Friend", fav = true, order = 1, unread = 1, class = "MAGE",
        msgs = { { t = now - 500, text = "one" }, { t = now - 400, text = "two", out = true } } }
    TG.db.threads["W:mage friend"] = { kind = "WHISPER", name = "Mage Friend", order = 9, unread = 2,
        msgs = { { t = now - 300, text = "three" }, { t = now - 300, text = "four" } } }
    TG.db.contacts["w:mage friend"] = { kind = "WHISPER", name = "Mage Friend", last = now - 400, note = "good tank" }
    TG.db.contacts["W:mage friend"] = { kind = "WHISPER", name = "Mage Friend", last = now - 300 }
    T.Relog()
    eq(TG.db.threads["w:mage friend"], nil, "old key gone")
    eq(T.Texts("W:mage friend"), "one | two | three | four")
    local th = TG.db.threads["W:mage friend"]
    eq(th.fav, true, "still pinned")
    eq(th.unread, 3)
    eq(TG.Social:GetNote("W:mage friend"), "good tank")
    eq(TG.db.contacts["w:mage friend"], nil)
end)

test("an old card doesn't turn a newer conversation into a card", function()
    TG.db.threads["w:exlfm"] = { kind = "WHISPER", name = "Exlfm", order = 1, unread = 0, req = true, msgs = {} }
    TG.db.threads["W:exlfm"] = { kind = "WHISPER", name = "Exlfm", order = 2, unread = 0, msgs = {} }
    T.Relog()
    eq(TG.db.threads["W:exlfm"].req, nil)
end)

test("joined history keeps to the limit, newest kept", function()
    TG.db.settings.maxPerThread = 3
    local a, b = {}, {}
    for i = 1, 3 do a[i] = { t = i, text = "a" .. i } b[i] = { t = 10 + i, text = "b" .. i } end
    TG.db.threads["w:chatty"] = { kind = "WHISPER", name = "Chatty", order = 1, msgs = a }
    TG.db.threads["W:chatty"] = { kind = "WHISPER", name = "Chatty", order = 2, msgs = b }
    T.Relog()
    eq(T.Texts("W:chatty"), "b1 | b2 | b3")
    TG.db.settings.maxPerThread = 200
end)

test("Lobby cards survive a login and don't double", function()
    TG.db.settings.recruiting = true
    T.Whisper("Seeker", "lvl 40 mage")
    T.Relog()
    T.Whisper("Seeker", "still room?")
    local n = 0
    for _, k in ipairs(TG.Requests:Keys("requests")) do if k:lower() == "w:seeker" then n = n + 1 end end
    eq(n, 1, "one card")
    TG.db.settings.recruiting = false
end)
