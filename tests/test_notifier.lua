-- The on-screen pop-up: class colours, LFM/Business labels, raid icons, filters, do not disturb.

local Toast = TG.Toast
local shown = {}
Toast.Show = function(self, title, body) shown = { title = title, body = body }; self.expanded = true end

local function incoming(key, text, from, force, cls)
    shown = {}
    Toast:OnIncoming(key, text, from, force, cls)
    return shown
end

test("whisper pop-up: class-coloured name", function()
    T.Whisper("Magey", "hello", "Player-1-magey")
    TG.db.threads["W:magey"].class = "MAGE"
    local s = incoming("W:magey", "hello")
    check(s.title and s.title:find("3fc6ea", 1, true) or s.title:find("3fc7eb", 1, true), "mage colour in " .. tostring(s.title))
    eq(s.body, "hello")
end)

test("LFM card: class icon first and LFM label", function()
    TG.db.settings.recruiting = true
    T.Whisper("Lfmguy", "lvl 30 priest")
    TG.db.threads["W:lfmguy"].class = "PRIEST"
    local s = incoming("W:lfmguy", "lvl 30 priest")
    check(s.title:find("^|T"), "icon first: " .. s.title)
    check(s.title:find("LFM"), "LFM label")
    TG.db.threads["W:lfmguy"].biz = true
    s = incoming("W:lfmguy", "x")
    check(s.title:find("Business") and not s.title:find("^|T"), "Business: label, no icon")
    TG.db.settings.recruiting = false
end)

test("channel message: sender in class colour, raid icons as icons", function()
    T.FollowQuiet("PARTY")
    local th = TG.db.threads["C:PARTY"]
    th.notify = true
    local s = incoming("C:PARTY", "pull {skull}", "Tanky", nil, "PRIEST")
    check(s.body:find("^|cffffffffTanky|r: pull "), "coloured sender: " .. tostring(s.body))
    check(s.body:find("RaidTargetingIcon_8"), "skull icon")
end)

test("channel without Pop-up tick stays quiet unless an alert word", function()
    local th = TG.db.threads["C:PARTY"]
    th.notify = false
    eq(incoming("C:PARTY", "hi", "X").title, nil, "quiet")
    check(incoming("C:PARTY", "hi", "X", true).title, "alert word forces it")
end)

test("do not disturb and pop-ups off", function()
    TG.db.settings.dnd = true
    eq(incoming("W:magey", "hi").title, nil, "dnd")
    check(not Toast:Notice("a", "b"), "notice blocked by dnd")
    TG.db.settings.dnd = false
    TG.db.settings.notify = false
    eq(incoming("W:magey", "hi").title, nil, "off")
    TG.db.settings.notify = true
end)

test("several messages count up", function()
    Toast.count, Toast.expanded = 0, false
    incoming("W:magey", "one")
    local s = incoming("W:magey", "two")
    check(s.title:find("2 new"), "(2 new): " .. s.title)
end)

test("notifier counter updates without errors", function()
    Toast:Update()
    Toast:ResetPosition()
    Toast:Preview()
end)
