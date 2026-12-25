-- Telegnome: dungeons, raids, battlegrounds and combat.
--   Entering a dungeon, raid, battleground or arena offers to follow its group chat (Party or Raid, and
--   Instance) until you leave. In a raid group it's Raid chat, also in a dungeon (1.3.0); it's pinned at the top of the All tab while you're inside, with an "Entered ..." line.
--   In combat, pop-ups and sounds wait; one summary pop-up comes when the fight is over.

local _, ns = ...
local TG = ns.TG
local D = {}
TG.Instances = D

-- The chats for a group. Group finder groups and battlegrounds use Instance chat, premade groups use
-- Party or Raid, so both are followed.
local CHATS = { party = { "PARTY", "INSTANCE_CHAT" }, raid = { "RAID", "INSTANCE_CHAT" } }
local WORD = { party = "dungeon", raid = "raid", pvp = "battleground", arena = "arena" }
local MAIN = { party = "Party", raid = "Raid" }

-- "raid" or "party": which chats to follow. A raid, a battleground or a raid group gets Raid chat (also
-- when the raid group goes into a dungeon); otherwise Party chat.
function D.GroupFor(itype)
    if itype == "raid" or itype == "pvp" then return "raid" end
    if IsInRaid then
        local ok, raid = pcall(IsInRaid)
        if ok and raid then return "raid" end
    end
    return "party"
end

local function clean(v)
    if type(v) ~= "string" or v == "" then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- "party" or "raid" and the instance's name while you're inside one, else nil.
function D.Where()
    if not IsInInstance then return nil end
    local ok, inside, itype = pcall(IsInInstance)
    if not ok or not inside or not WORD[itype] then return nil end
    local name = GetInstanceInfo and clean((GetInstanceInfo()))
    return itype, name
end

---------------------------------------------------------------------------
-- Entering and leaving
---------------------------------------------------------------------------

function D:Check()
    if not TG.db then return end
    local itype, name = D.Where()
    local cur = TG.db.instance
    if itype then
        if cur and cur.type == itype and cur.name == name then return end -- same place (a reload, a new zone inside)
        if cur then self:Leave() end
        TG.db.instance = { type = itype, name = name, keys = {}, group = D.GroupFor(itype) }
        self:Entered()
    elseif cur then
        -- a ghost running back from the graveyard hasn't left: the chat stays until you're alive somewhere else
        if UnitIsGhost and UnitIsGhost("player") then return end
        self:Leave()
    end
end

-- Your party became a raid (or the other way round) while you're inside: the group talks in another chat now.
-- If you follow the old one for this instance, the new one is followed too.
function D:GroupChanged()
    local inst = TG.db and TG.db.instance
    if not inst or not (IsInGroup and IsInGroup()) then return end
    local group = D.GroupFor(inst.type)
    if inst.group == nil or inst.group == group then return end
    inst.group = group
    for _, mode in pairs(inst.keys or {}) do
        if mode == "temp" then self:Start(true) return end
    end
end

local function enteredLine(inst)
    return "Entered " .. (inst.name or ("the " .. WORD[inst.type]))
end

-- The chats for this instance (saved when you entered; older saves had only the instance type).
local function groupOf(inst)
    return inst.group or (inst.type == "raid" and "raid" or "party")
end
local function chatsOf(inst)
    return CHATS[groupOf(inst)]
end

-- "a dungeon", "an arena"
local function aWord(inst)
    local w = WORD[inst.type] or "dungeon"
    return (w:find("^[aeiou]") and "an " or "a ") .. w
end

function D:Entered()
    local inst = TG.db.instance
    local C = TG.Channels
    local missing = false
    for _, ctype in ipairs(chatsOf(inst)) do
        local key = C.KeyForType(ctype)
        local th = TG.db.threads[key]
        if th and th.kind == "CHANNEL" then
            -- already followed: pinned while you're inside, and the line marks where the run starts
            inst.keys[key] = "pin"
            th.tempPin = true
            TG:AddSystemLine(key, enteredLine(inst))
        else
            missing = true
        end
    end
    if missing then
        local how = TG.db.settings.instanceChat or "ask"
        if how == "always" then
            self:Start()
        elseif how == "ask" and TG.Toast then
            local shown = TG.Toast:Notice(("|cffffd100In %s|r"):format(aWord(inst)),
                ("Click to follow %s chat until you leave."):format(MAIN[groupOf(inst)]),
                function() D:Start() end)
            if not shown then
                TG:Print(("In %s. Type /tg follow-instance to follow %s chat until you leave.")
                    :format(aWord(inst), MAIN[groupOf(inst)]))
            end
        end
    end
    TG.UI:RefreshList()
end

-- Follows the instance's chats for as long as you're inside.
-- quiet: the conversation you're in stays open
function D:Start(quiet)
    local inst = TG.db.instance
    if not inst then
        TG:Print("You're not in a dungeon, raid or battleground.")
        return
    end
    local C = TG.Channels
    local first
    for _, ctype in ipairs(chatsOf(inst)) do
        local key = C.KeyForType(ctype)
        if not TG.db.threads[key] then
            C:Follow(ctype)
            inst.keys[key] = "temp"
            local th = TG.db.threads[key]
            if th then
                th.tempPin = true
                th.notify = TG.db.settings.instancePopups ~= false -- Settings > Chats
                TG:AddSystemLine(key, enteredLine(inst))
                first = first or key
            end
        end
    end
    TG.UI:RefreshList()
    TG:RefreshUnread()
    if first and not quiet and TG.UI.frame and TG.UI.frame:IsShown() and TG.UI.tab == "all" then TG.UI:Open(first) end
end

-- Leaving: the pins go; chats followed just for this instance are unfollowed. With "clear on new group"
-- off, their history is kept for next time.
function D:Leave()
    local inst = TG.db.instance
    TG.db.instance = nil
    if not inst then return end
    for key, mode in pairs(inst.keys or {}) do
        local th = TG.db.threads[key]
        if th then
            th.tempPin = nil
            -- pinned while inside: you want to keep it, so it stays followed
            if mode == "temp" and not th.fav then
                if not TG.db.settings.clearGroupChat then
                    TG.db.archive = TG.db.archive or {}
                    TG.db.archive[key] = th.msgs
                end
                TG:DeleteThread(key)
            end
        end
    end
    TG.UI:RefreshList()
    TG:RefreshUnread()
end

---------------------------------------------------------------------------
-- Combat
---------------------------------------------------------------------------

local function inCombat()
    if InCombatLockdown and InCombatLockdown() then return true end
    return UnitAffectingCombat and UnitAffectingCombat("player") and true or false
end

-- Called instead of the pop-up and sound for a new message. True: no pop-up or sound now.
-- Settings > Notifications, In combat: "all" as usual, "summary" one pop-up when the fight is over,
-- "count" nothing but the numbers (notifier, minimap button, badges).
function D:Hold(key, alert)
    if not TG.db or not inCombat() then return false end
    local how = TG.db.settings.combatNotify or "summary"
    if how == "all" then return false end
    if how == "count" then return true end
    if not (alert or TG:PassesNotifyFilter(key)) then return true end -- would have stayed quiet anyway
    local held = self.held or { keys = {}, seen = {} }
    self.held = held
    if not held.seen[key] then held.keys[#held.keys + 1] = key end
    held.seen[key] = (held.seen[key] or 0) + 1
    return true
end

function D:AfterCombat()
    local held = self.held
    self.held = nil
    if not held then return end
    -- only what you haven't read during the fight
    local keys, count = {}, 0
    for _, key in ipairs(held.keys) do
        local th = TG.db.threads[key]
        if th and (th.unread or 0) > 0 then
            keys[#keys + 1] = key
            count = count + held.seen[key]
        end
    end
    if count == 0 then return end
    local names = {}
    for i = 1, math.min(3, #keys) do
        local name, color = TG:ThreadDisplay(keys[i])
        names[i] = ("|cff%s%s|r"):format(TG.UI.hex(color), name)
    end
    local who = table.concat(names, ", ")
    if #keys > 3 then who = who .. (" and %d more"):format(#keys - 3) end
    local first = keys[1]
    TG:MaybePlaySound(first, true)
    if TG.Toast then
        TG.Toast:Notice(("|cffffd100%d new message%s|r"):format(count, count == 1 and "" or "s"),
            "From " .. who .. ". Click to open.", function()
                if TG.db.threads[first] then TG.UI:Open(first) else TG.UI:Show() end
            end)
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local f = CreateFrame("Frame")
for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_ENABLED", "PLAYER_UNGHOST",
    "GROUP_ROSTER_UPDATE" }) do
    pcall(f.RegisterEvent, f, ev)
end
f:SetScript("OnEvent", function(_, event)
    if not TG.db then return end
    if event == "PLAYER_REGEN_ENABLED" then
        D:AfterCombat()
        return
    end
    if event == "GROUP_ROSTER_UPDATE" then
        D:GroupChanged()
        return
    end
    -- the instance info settles a moment after the loading screen
    if not D.queued then
        D.queued = true
        C_Timer.After(2, function()
            D.queued = false
            D:Check()
        end)
    end
end)
