-- Test helpers. A test file calls test("name", function() ... end); inside, check(cond, msg) and
-- eq(actual, expected, msg) record failures. A Lua error inside a test is a failure too.

T = { results = {} }
TG = ns.TG

function T.Boot()
    Mock.Fire("ADDON_LOADED", "Telegnome")
    Mock.Fire("PLAYER_LOGIN")
    Mock.Fire("PLAYER_ENTERING_WORLD", true, false)
    Mock.Flush(10)
end

-- Logs out and in again: the addon is loaded fresh with the same saved data (TelegnomeDB). TG is the new one,
-- so don't keep things from it in locals across a Relog.
function T.Relog()
    Mock.frames, Mock.timers, StaticPopupDialogs = {}, {}, {}
    LoadAddon()
    TG = ns.TG
    T.Boot()
end

local current
function test(name, fn)
    current = { name = name, ok = true, msg = nil }
    local ok, err = xpcall(fn, function(e) return tostring(e) .. "\n" .. debug.traceback("", 2):sub(1, 600) end)
    if not ok then current.ok, current.msg = false, "error: " .. err end
    T.results[#T.results + 1] = current
    current = nil
end

function check(cond, msg)
    if not cond and current and current.ok then
        current.ok = false
        current.msg = msg or "check failed"
    end
    return cond
end

local function show(v)
    if type(v) == "string" then return ("%q"):format(v) end
    return tostring(v)
end

function eq(actual, expected, msg)
    return check(actual == expected, (msg and (msg .. ": ") or "") .. "got " .. show(actual) .. ", expected " .. show(expected))
end

function T.Results() return T.results end

---------------------------------------------------------------------------
-- Shortcuts for the tests
---------------------------------------------------------------------------

-- An incoming whisper (CHAT_MSG_WHISPER) from name, with an optional guid.
function T.Whisper(name, text, guid)
    Mock.Fire("CHAT_MSG_WHISPER", text, name, "", "", name, "", 0, 0, "", 0, 1, guid or ("Player-1-" .. name:lower()))
end

-- A chat line in a followed chat type (CHAT_MSG_GUILD, CHAT_MSG_PARTY, ...).
function T.Chat(event, name, text, guid)
    Mock.Fire(event, text, name, "", "", name, "", 0, 0, "", 0, 1, guid or ("Player-1-" .. name:lower()))
end

-- The non-system messages of a conversation.
function T.Msgs(key)
    local th = TG.db.threads[key]
    local out = {}
    if th then for _, m in ipairs(th.msgs) do if not m.sys then out[#out + 1] = m end end end
    return out
end

function T.Texts(key)
    local out = {}
    for _, m in ipairs(T.Msgs(key)) do out[#out + 1] = tostring(m.text) end
    return table.concat(out, " | ")
end

-- Prints from TG:Print (chat lines) since the last call.
function T.TakePrints()
    local p = Mock.prints
    Mock.prints = {}
    return table.concat(p, "\n")
end

-- Pop-up notices (TG.Toast:Notice) are recorded here instead of shown.
T.notices = {}
function T.CaptureNotices()
    T.notices = {}
    TG.Toast.Notice = function(_, title, body, fn) T.notices[#T.notices + 1] = { title = title, body = body, fn = fn } return true end
end

-- Message pop-ups (TG.Toast:OnIncoming) are recorded here.
T.incoming = {}
function T.CaptureIncoming()
    T.incoming = {}
    TG.Toast.OnIncoming = function(_, key, text, from, force, cls)
        T.incoming[#T.incoming + 1] = { key = key, text = text, from = from, cls = cls }
    end
end

-- Follow a chat type without guild history loading.
function T.FollowQuiet(ctype)
    local was = TG.db.settings.guildHistory
    TG.db.settings.guildHistory = false
    TG.Channels:Follow(ctype)
    TG.db.settings.guildHistory = was
end
