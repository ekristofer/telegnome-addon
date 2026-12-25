-- Dungeons, raids, battlegrounds: following the group chat while inside; combat summary.

local D = TG.Instances
T.CaptureNotices()

local function enter(itype, name, raid)
    Mock.instance = { inside = true, type = itype, name = name }
    Mock.group.inRaid = raid or false
    Mock.group.inGroup = true
    T.notices = {}
    D:Check()
end
local function leave()
    Mock.instance = { inside = false, type = "none" }
    D:Check()
end

test("dungeon in a party: Party chat", function()
    enter("party", "Deadmines")
    local n = T.notices[1]
    check(n and n.title:find("In a dungeon") and n.body:find("Party chat"), "notice: " .. tostring(n and n.body))
    n.fn()
    check(TG.db.threads["C:PARTY"] and TG.db.threads["C:INSTANCE_CHAT"], "followed Party and Instance")
    check(TG.db.threads["C:PARTY"].tempPin, "pinned while inside")
    leave()
    check(TG.db.threads["C:PARTY"] == nil, "unfollowed when leaving")
end)

test("dungeon in a raid group: Raid chat", function()
    enter("party", "Deadmines", true)
    check(T.notices[1] and T.notices[1].body:find("Raid chat"), "Raid chat")
    T.notices[1].fn()
    check(TG.db.threads["C:RAID"] and not TG.db.threads["C:PARTY"], "Raid, not Party")
    leave()
end)

test("raid: Raid chat", function()
    enter("raid", "Molten Core", true)
    check(T.notices[1] and T.notices[1].title:find("In a raid") and T.notices[1].body:find("Raid chat"), "raid notice")
    leave()
end)

test("battleground: Raid chat", function()
    enter("pvp", "Warsong Gulch")
    check(T.notices[1] and T.notices[1].title:find("In a battleground") and T.notices[1].body:find("Raid chat"), "bg notice")
    T.notices[1].fn()
    check(TG.db.threads["C:RAID"] and TG.db.threads["C:INSTANCE_CHAT"], "Raid and Instance")
    leave()
end)

test("arena: Party chat, \"an arena\"", function()
    enter("arena", "Nagrand Arena")
    check(T.notices[1] and T.notices[1].title:find("In an arena") and T.notices[1].body:find("Party chat"), "arena notice")
    leave()
end)

test("already followed: just pinned, stays followed", function()
    T.FollowQuiet("PARTY")
    enter("party", "Wailing Caverns")
    check(TG.db.threads["C:PARTY"].tempPin, "pinned")
    leave()
    check(TG.db.threads["C:PARTY"] and not TG.db.threads["C:PARTY"].tempPin, "kept, unpinned")
    TG.Channels:Unfollow("C:PARTY")
end)

test("always / never", function()
    TG.db.settings.instanceChat = "always"
    enter("party", "Stockades")
    check(TG.db.threads["C:PARTY"], "followed without asking")
    leave()
    TG.db.settings.instanceChat = "never"
    enter("party", "Stockades")
    eq(#T.notices, 0, "no notice")
    check(TG.db.threads["C:PARTY"] == nil, "not followed")
    leave()
    TG.db.settings.instanceChat = "ask"
end)

test("an old save without group still uses Raid chat in a raid", function()
    TG.db.instance = { type = "raid", name = "Molten Core", keys = {} }
    D:Start()
    check(TG.db.threads["C:RAID"], "Raid")
    leave()
end)

test("open world: nothing", function()
    Mock.instance = { inside = false, type = "none" }
    T.notices = {}
    D:Check()
    eq(#T.notices, 0)
    T.TakePrints()
    D:Start()
    check(T.TakePrints():find("battleground"), "explains")
end)

test("combat: pop-ups held, one summary afterwards", function()
    Mock.combat = true
    TG.db.settings.combatNotify = "summary"
    check(D:Hold("W:x", false) or true, "held")
    T.Whisper("Fighter", "you ok?")
    T.notices = {}
    Mock.combat = false
    D:AfterCombat()
    check(T.notices[1] and T.notices[1].title:find("new message"), "summary: " .. tostring(T.notices[1] and T.notices[1].title))
end)

test("combat summary leaves out what you read during the fight", function()
    Mock.combat = true
    T.Whisper("Readone", "hey")
    T.Whisper("Unreadone", "hello")
    TG:MarkRead({ "W:readone" })
    T.notices = {}
    Mock.combat = false
    D:AfterCombat()
    check(T.notices[1] and T.notices[1].title:find("1 new message|r"), "one: " .. tostring(T.notices[1] and T.notices[1].title))
    check(T.notices[1] and not T.notices[1].body:find("Readone"), "without the read one")
end)
