# Telegnome tests

Automated checks for the addon, run outside the game. They load a stand-in for the WoW client, then the addon's files in TOC order, log in, and drive Telegnome the way the game would (events, slash commands, clicks on menus).

These files never ship to players: the release zip only contains the `Telegnome` folder.

## Running

Needs Python 3 and [lupa](https://pypi.org/project/lupa/):

```
pip install lupa
python3 tests/run_tests.py            # everything
python3 tests/run_tests.py guild      # only files with "guild" in the name
python3 tests/run_tests.py -v         # list every passing test too
```

Every test file runs in its own fresh Lua state, and the runner exits with 1 if anything fails.

## Files

| File | What it covers |
|---|---|
| `wow_mock.lua` | The fake client: frames and widgets, events (`Mock.Fire`), a clock and timers (`Mock.Flush`), player, group, guild, friends, Battle.net, chat channels, menus |
| `testlib.lua` | `test`, `check`, `eq`, and shortcuts such as `T.Whisper`, `T.Chat`, `T.Texts`, `T.CaptureNotices` |
| `run_tests.py` | Loads everything and runs the `test_*.lua` files |
| `test_core.lua` | Whispers, Battle.net, unread counts, pop-up filter, do not disturb and auto-reply, history limit, archive, raid icons |
| `test_login.lua` | Across logins (`T.Relog()`): conversations stay in one piece, doubles from before 1.3.1 are joined |
| `test_guild.lua` | Guild and Officer history: loading, paging, copies, hidden codes, clock offset, officer rank |
| `test_lobby.lua` | LFM and Business cards, order, level words, /who zone, "inv" pop-up, auto-invite, quick replies and the reply menu, saved ads, posting |
| `test_notifier.lua` | The pop-up: class colours, LFM/Business labels, raid icons, filters, counting |
| `test_channels.lua` | Followed channels, filtered copies, alert words, officer check, the channels panel |
| `test_groups.lua` | Group chat codes, joining, sending, codes picked up from chat |
| `test_instances.lua` | Dungeons, raids, battlegrounds and arenas, combat summary |
| `test_ui.lua` | Main window, text and window size, sections, pin and archive, search, notes, player search, new chat, help, every Settings page, themes, demo mode, slash commands |
| `test_review.lua` | Drafts, what counts as read, folding, questions in the Lobby, pop-ups taking turns, names beyond a-z, communities, dungeons as a ghost, scrolling |
| `test_smoke.lua` | The addon loads and logs in |

## Writing a test

```lua
test("a stranger's whisper becomes a card while collecting", function()
    TG.db.settings.recruiting = true
    T.Whisper("Seeker", "lvl 40 mage lf group")
    check(TG.db.threads["W:seeker"].req, "card made")
    eq(TG.db.threads["W:seeker"].level, 40)
end)
```

- Timers don't run by themselves: call `Mock.Flush(seconds)` to run everything due in that time (the clock moves along).
- Widgets accept any method. Their state (text, shown, size, points, scripts) is in `Mock.W(widget)`.
- `Mock.lastMenu` holds the last context menu; `Mock.MenuTexts()` lists its lines and `Mock.MenuItem("pattern").fn()` clicks one.
- The fake client runs Lua 5.4, not the game's Lua 5.1: a few game limits (like `%d` on very large numbers) don't show up here.
