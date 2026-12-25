# Changelog

## 1.3.2

(1.3.1 was tagged but never released; everything is in this version.)

Conversations
- Fixed whisper conversations splitting in two after logging in again, and the newer half being lost at the login after that. Each login renamed saved conversations to a key that new whispers didn't use. Doubles that are still in your saved data are joined at the first login: messages, pin, unread count and notes. Messages that were already lost can't be brought back.
- The Do not disturb auto-reply no longer marks the whisper as read, and doesn't count as "Replied" in the Lobby.
- Opening the Lobby, or switching between Chats and the Lobby, no longer marks the first card as read.
- A message that arrives while a panel covers the open conversation counts as read when you close the panel.
- "Count people I grouped with in the last week as friends" (Settings > Chats) works again; it never matched anyone on characters without a realm name.
- The Direct message search offers to whisper a name with two parts, like "Winterhold Dd".
- List previews and Lobby cards show raid icons instead of {skull}.
- Unsent text stays with its conversation. It used to stay in the message box when you opened another chat, one Enter away from the wrong person. The list shows "Draft: ..." for conversations with unsent text. Drafts last until you log out or reload.
- A message only counts as read when the conversation is really on screen. Not while New chat, Settings or the help covers it, not when Settings opens on top of a closed window (/tg config), and not while the interface is hidden (Alt+Z, a cutscene).
- Names and search words with letters beyond a-z (å, ä, ö, é, Cyrillic) match in upper and lower case. "åsa" typed in New chat and a whisper from "Åsa" are one conversation now; ones that were split are joined at the first login. Alert words, filtered channels and the search follow too.
- Clicking a search result finds the right message also when new messages have pushed old ones out since the search.
- "X is away" shows once every ten minutes in a conversation, not after every message you send.
- With whispers hidden from the main chat, a Battle.net whisper Telegnome can't place stays in the main chat instead of disappearing.
- Making the window smaller keeps the newest message in view.
- A busy channel left open for hours no longer slows the window down.

Channels
- "More channels" can be unfolded, and a channel moved there can be moved back.
- Communities show their name ("Swedish Gnomes - General") instead of "Community:217388342:1", and following one brings in its messages.

Right-click menu
- Right-clicking a person opens Telegnome's own menu: Invite, Add friend, Ignore, Copy name (or Copy BattleTag) and the Telegnome entries. It used to open the game's player menu, whose other entries the game can block with "Telegnome has been blocked from an action only available to the Blizzard UI". Report and the other game entries are no longer in it; use the game's own chat for those.

Lobby and combat
- A friend who is invited by the auto-invite keyword no longer also gets a "wants an invite" pop-up.
- The question about clearing old LFM cards also comes when the new listing pauses Business.
- The summary after combat leaves out conversations you read during the fight.
- Decline all and Clear all only touch the class you're filtering on, and only the cards that were there when you were asked.
- Auto-invite invites people you declined for an earlier group.
- Business that was paused when you logged out opens again at login if you aren't listed.
- Logging in or reloading while listed no longer asks about clearing old cards.
- The button next to Start in Business shows the time that's left while it's open.
- Dying in a dungeon and running back no longer unfollows its chat. When your party becomes a raid inside, Raid chat is followed as well.

Pop-ups
- Pop-ups take turns. New mail used to wipe out "Click to follow Party chat" or "wants an invite" right after a loading screen. A message still shows at once, and a pop-up you can click comes back after it.
- "(2 new)" counts the messages from the person named in the pop-up, not from everyone.
- Clicking a pop-up closes New chat, Search and the help if they're on top of the conversation.
- The "Open the newest unread message" key and the counter's tooltip include Party, Raid and Instance chat, like the counter itself.

Look
- `/tg demo chat` goes to the Chats samples also when the demo is already on; it used to turn the demo off.
- Choosing a theme recolours the open conversation. Muting shows under the name straight away. Text in the LFM, Business and time buttons no longer moves to the middle after a click.

Guild and Officer history
- Messages loaded while Guild or Officer chat is open show straight away in the right order. Before, the newest one was shown twice until you reopened the chat. Your scroll position is kept.
- Old messages are no longer counted as missed when the history loads twice in one login.
- Search skips saved messages whose text the game hides.
- After logging in, messages from while you were away come back also when they're older than the last one you saw live. Before, only the newest ones did.
- Messages from the same second keep their order.
- New chat asks the game for the guild's members, so the Guild filter isn't empty until you've opened the guild window.

Tests
- 55 new tests (167 in total), and `T.Relog()` to test what happens across logins.

## 1.3.0

Dungeons, raids and battlegrounds
- In a raid group, entering a dungeon now offers to follow Raid chat (with Instance chat) instead of Party chat.
- Battlegrounds offer to follow Raid chat and Instance chat while you're inside, and arenas Party chat and Instance chat, like dungeons and raids. Settings > Chats calls it "Dungeons, raids and battlegrounds".

Lobby
- The Reply menu on LFM and Business cards ends with "Edit these replies in Settings...", which opens Settings > Lobby at the right part.
- Cards you've written to say "Replied" (grey, where "Invited" and "In group" show). When you wrote last, the card's message line shows your own line as "You: ..." in grey; when they answer, it goes back to their message. The counts at the bottom add "N replied". Quick replies count. LFM and Business.
- Each card's message line starts with its time in grey: the clock time today, the weekday within the last week, else the date. Old cards you haven't cleared are easy to tell from new ones.
- When LFM starts collecting (a new group finder listing, or Collect now while not listed), Telegnome asks whether to clear the old cards from before: cards with no message in the last 15 minutes. People in your group stay. Not asked for the listing you log in with, or when nothing is old.

Guild and Officer history
- Fixed the newest Guild or Officer message from while you were away sometimes showing "Unknown" until a reload. The game can hand over a saved message before it has its text; Telegnome now draws Guild and Officer chat again when the game updates a message, and 10 seconds and 1 minute after loading hidden messages.

Development
- New `tests` folder: automated checks (112 tests) that load the addon in a stand-in for the WoW client. Run with `python3 tests/run_tests.py` (needs lupa). Not part of the release zip.

## 1.2.1

Guild and Officer history
- Fixed "Unknown" messages in Guild and Officer chat. The game hands saved messages over as a hidden code (like `|Kw112|k`) instead of the text; the game shows the text for it only until you log out or reload, after that it shows "Unknown". On every login and reload, saved messages with old codes are now removed and loaded again with codes that work (the last 7 days); they don't count as missed messages again.
- A saved message and the same message caught live are now matched by sender and time (within 5 seconds) when the saved one is hidden, so it isn't added twice. When the live message comes in after the saved one, the saved one gets the readable text.
- Fixed messages showing twice in Guild or Officer chat. Messages loaded from the saved history used the server's time while messages that came in live used your computer's clock, so with a computer clock a few minutes off the two copies weren't recognised as one. Saved messages now get your computer's time, so they also show at the right time and in the right order.
- A message that comes in live is skipped when the saved history already brought it in.
- Copies are now only matched within 2 minutes (was 10), and two saved messages with different message ids are never treated as copies, so someone writing the same thing twice keeps both.
- Existing copies are cleaned up once after the update, and saved messages loaded by earlier versions are moved to your computer's time.

## 1.2.0

Notifier
- Names in the pop-up are in their class colour: the person you whisper with (Battle.net friends too, from the character they're playing), and who wrote a message in a group chat or followed channel.
- In Lobby > LFM, the pop-up shows the class icon before the name.
- Whispers collected in the Lobby say so in the pop-up: "LFM" with the group finder's eye, or "Business" with a gold coin, after the name.
- Clicking the pop-up for a Lobby whisper opens Lobby > LFM or Business with the cards, not the conversation.
- Raid target icons ({rt1} to {rt8}, {star}, {skull} and so on) show as the icons in the pop-up and in your conversations, instead of the code.

Lobby
- In a conversation in the Lobby, the button at the top is now "Back to Lobby" (was "All requests"). It's greyed out on the Lobby page itself.
- Cards are now in the order people first whispered, so they stay in place when someone writes again. Settings > Lobby > Order the cards by: First message (default) or Latest message.
- The Check button on LFM cards is now called /who, and it also shows where the person is: the zone appears on the card (dimmer, with its age, after 10 minutes).
- The top line of a card (zone, note, role) is shortened with "..." so it never runs under the buttons, also with long two-part names or a narrow window.
- Business cards show the name and class only: no level and no /who, since they don't matter for a customer.
- Business has a calmer header: one row for your ad and one button, **Post in Trade**, with an arrow next to it to pick the channel. The ad box shows the start of your ad (a long ad used to show only its end), and hovering shows all of it.
- **Edit ad** (click your ad): your saved ads in a list on the left (click to load one, x to delete), the ad on the right with room for all 255 characters, a counter and shift-click links, **+ Save as new**, and **Save changes to "..."** when you edited a saved ad you loaded. Done or Enter keeps it, Cancel or Escape doesn't.

Text size
- Settings > Look > Window size: 100%, 110%, 125% or 140% makes everything in the window bigger (the list, the Lobby, Settings, buttons and text). The window stays where it is. Also `/tg size 80-160`.
- Message text now has four sizes: Small, Normal, Large and a new Larger. Small is a little less small than before, and the box you type in follows the size you pick.

Invites
- The invite pop-up ("inv" whispers) and auto-invite in LFM now work for Battle.net friends too. Telegnome invites the character they're playing, and only when it's in the same WoW version as you; in the launcher or another game you get the normal pop-up instead.

Guild and Officer history
- Fixed: on a computer where the game hadn't fetched the text of older guild messages yet, they were copied in as "Unknown". Messages without their text are now skipped and tried again (after 10 seconds, 1 and 5 minutes, and when the game sends the text). Copies of "Unknown" made before are removed on login, so the real messages can come in.
- `/tg guildlog` says how many saved messages don't have their text yet.

Channels
- Officer can't be followed (or picked for a filtered channel) when your guild rank can't read officer chat. Hover it to see why.

## 1.1.0

Guild and Officer chat saved while you were offline
- When you follow Guild or Officer, Telegnome loads the chat the game saved while you were away, on login and reload, and adds it with the real times. It pages back until it reaches what you already have, at most 7 days.
- One pop-up after login says how many messages you missed in Guild and Officer (your own don't count), and they count as unread. Click it to open the chat. With pop-ups off you get a chat line instead.
- When you start following Guild or Officer, the last 7 days of saved chat are loaded straight away (no pop-up).
- Officer chat is only loaded if your rank can read it.
- Messages already in the chat are never added twice: live messages remember the game's message id, and the same sender and text within 10 minutes counts as the same message.
- Copies left by the 1.0.1 test builds are removed once on login.
- `/tg guildlog [officer]` shows what the game has saved, and `load`, `import`, `more` and `dedupe` (for example `/tg guildlog import officer`) are there for troubleshooting.
- Fixed: after ticking a chat type in Followed channels, its Pop-up box sometimes stayed greyed out.

## 1.0.0

Two tabs: Chats and Lobby
- The Lobby tab is no longer greyed out. A dot before its name is green while LFM or Business collects, grey otherwise.
- **Chats** (the old All tab) holds every conversation; the Direct, Channels and Groups tabs are gone. **Lobby** is the old Queue tab, still with LFM and Business. `/tg lobby` opens it (`/tg queue` still works).
- New section order: **Pinned · Friends · Group chats · Channels · Others · Archive**. Direct messages from people you don't know sit under Others at the bottom, unread ones first.
- **A shorter list:** each section shows today's conversations, up to 5 (Settings > Chats; 0 shows everything), plus anything unread or open. Older ones wait behind **Show N earlier** and then show as one line each - name and when. When only one would be hidden, it just shows (the link would take the same room). Archive shows one line per conversation too, and rows and headers are a little tighter.
- Others go to Archive sooner than friends: after 1 day by default (Settings > Chats). Friends still after 7.
- Right-click a section header > **Show only this section** hides the others until you click **Show all**.
- **Your own section order:** drag a section header onto another one (or right-click > Move section up / down) to put, say, Channels above Friends. Pinned stays on top and Archive at the bottom; right-click > Reset section order puts it back.
- **Drag to pin:** drag any conversation onto Pinned to pin it.
- Right-click the Chats tab to mark everything as read (the tab's tooltip now says so).
- Updating from an earlier version shows a short "Welcome to Telegnome 1.0" card the first time the window opens (`/tg whatsnew` shows it again).
- Channels set not to show under Channels (right-click > Show under Channels) go to a folded **More channels** section.

New chat
- **+ New chat** opens a page with three choices: Direct message, Group chat or Channel. Direct message shows the player search right on that page; Group chat opens create / join; Channel leads to Follow a channel, Filtered channels or Your chat channels, each its own page.
- Every New chat page has a **< Back** button, so you can look around without starting over.
- The player search lists people you might want to whisper and don't have a chat with yet: people you've talked to in the last two days, your group right now, friends, people you grouped with this week and online guild members - each person once, with a label saying where you know them from. Filters at the top show one kind at a time (All · Recent · Group · Friends · Grouped · Guild); Friends lists offline friends last. Typing searches everyone, including people you already have a chat with and older contacts. It finds Battle.net friends by BattleTag or the character they're playing (the game keeps real names unreadable for addons). A scroll bar shows when the list is long.
- Fixed: people you grouped with showed only their first name ("Winterhold" instead of "Winterhold Dd"), so whispering them from the list could fail. Their whole name is saved now, and names saved before are fixed. People you grouped with show in their class colour, and your own character no longer shows up under Guild.
- Fixed: with a two-part character name, group chats could mistake your own messages and "joined" lines for someone else's.
- The Direct message page has a Close button like the other pages.
- **Saved ads have names:** saving an ad asks for a short name, and the Saved ads menu shows that name (hover it for the whole ad).
- The "Business paused" and "back on" pop-ups are shorter, so they fit.
- **Recent searches:** Search shows your last searches before you type. A search is kept when you click one of its results, so you can go back and keep looking.
- The Channel descriptions on New chat are shorter, so they fit.
- **Auto-invite (Lobby > LFM):** write a keyword, pick how long (5 minutes by default, up to an hour) and press Start: anyone who whispers just that word is invited straight away. It stops by itself when the time is up or your group is full, skips people you declined, and invites each person once.
- **Invite pop-up:** when a friend whispers "inv", "inv pls", "invite me?" and the like, the pop-up says they want an invite, and clicking it invites them. Settings > Notifications: Friends & guild (default), Everyone or Off. Only shows when you can invite.
- Fixed: unread badges and the gold dot overlapped the time and the preview text in the Chats list.
- Fixed: item links in search results showed colour codes like "|cnIQ3:" in front of the name.
- Hover a section header for a small **+** that goes straight there: new message on Friends and Others, new group on Group chats, channel options on Channels.

## 0.9.2

Queue: LFM and Business
- **Queue tab:** the Requests tab is now **Queue**, with two sides switched at the top: **LFM** (whispers from strangers while you're listed in the group finder) and **Business** (whispers to your ad). Each side shows a green dot while it collects and how many are waiting. The tab is always there, greyed out while nothing collects; hover it to see what's going on, or hide it in Settings > Queue.
- **Collect now:** LFM can collect at any time, listed or not, for example while you recruit in a chat channel (also `/tg lfm`).
- **Open for business:** write your ad (shift-click a profession or item to link it), choose where it goes (Trade, Say, Guild...) and how long to stay open (15 minutes to 2 hours, or until you stop it), then press Start and Post. Replies from people you don't know land as cards with their own quick replies, decline and Decline all messages. **Saved ads** keeps up to 15 ads for another time. Also `/tg business [minutes|off]`.
- Only one side collects at a time, and the one started last wins: listing in the group finder or Collect now pauses Business, starting Business pauses Collect now, and the paused one comes back by itself.
- The on-screen counter shows the group finder eye while LFM collects, and a gold coin with the minutes left while you're open for business.
- `/tg test stranger` sends a pretend whisper from a made-up stranger, so you can try both sides without waiting. Nothing is sent to them.

Channels
- **Filtered channels:** keep only the messages with your words, e.g. "Trade [Enchant]" next to "Trade [Boost]", each its own conversation that pops up when something matches. Add one from + Follow channel > Filtered channels (no need to follow the whole channel) or right-click a followed channel > New filtered copy. Matching ignores upper and lower case, the name keeps your spelling, and you can rename it.
- Alert words per channel (right-click > Alert words for this channel), and matching words are picked out in gold.

Group chats
- **Invites pop up:** when someone sends you a group chat code, a pop-up says who invited you to which group. Click it and the join panel opens filled in - just press Join.
- **Who's online:** the button at the top of a group says how many are online ("3 online", with a green dot) and opens a list - green for online, grey for members seen before. Click a name to whisper them. The "X joined / left" lines are now off by default (Settings > Notifications).
- Fixed: Who's online split names with a space in them into separate names.

Notifications
- **New mail:** a pop-up when mail arrives or when you log in with unread mail, saying who sent it. Change the text or turn it off in Settings > Notifications.
- Party or Raid chat followed just for a dungeon or raid now pops up by default (a new setting turns it off).
- Right-click menus use tick boxes for notifications: **Pop-up notifications and sound** for people and groups; channels get **Mute everything (alert words too)**.

Settings and help
- **Settings, reorganised:** six pages instead of nine - Notifications, Look, Chats, Queue, Your data and Help - each with headings. A **search box** finds any setting by a word and takes you to it. The cog opens on the page for the tab you're on.
- **Help:** the yellow question mark next to the cog explains the tab you're on, an empty tab explains itself, and Settings > Help has it all in one place. Every tab has a short description when you hover it.

Smaller things
- Telegnome opens where you left it, including the Queue overview; closing Settings goes back there too.
- Drop-down buttons have a down arrow.
- `/tg demo` keeps the window solid whatever your opacity, so screenshots come out clean.

## 0.9.1
- New setting, Settings > Notifications > In combat: **Show everything** (pop-ups and sounds as usual), **Summary afterwards** (one pop-up when the fight is over - the default, as before) or **Only the count** (no pop-ups or summary; the notifier, minimap button and badges still count up).

## 0.9.0

All your chats in one place
- **All tab:** a new first tab with everything in one list: Pinned, Direct messages (split into Friends and Others), Channels and Group chats. Group chats show a two-people icon and channels a #. The Direct, Channels and Groups tabs stay as filters. New installs start on All, and Telegnome opens on the tab you used last.
- **Pin anything:** the star works on group chats and channels too ("Favorites" is now "Pinned"). Reorder Pinned by dragging a conversation onto another, or with Move up / Move down in its right-click menu.
- **Archive:** a folded section at the bottom of the All and Direct tabs. Direct messages with nothing new for a week go there by themselves (Settings > Chat: choose the number of days, or turn it off), and you can archive one from its right-click menu. A new message brings it straight back. Close all on the Archive header closes every archived conversation; the people stay in New message.
- Every section folds with a click on its header. Right-click a header or a tab for Mark all as read and sorting.
- Sort the list by most recent, name or unread first: Settings > Window, right-click a section header, or `/tg sort`.
- A thin scroll indicator shows at the edge of the list when not everything fits.
- Tabs are ordered All, Direct, Channels, Groups (then Requests).

Followed channels
- The game's own chat colours (Guild green, Party blue, Raid orange...), also if you've changed them in the game.
- Right-click one to choose "Count unread messages" (a red badge that adds to the totals) and "Show in the All tab". Party, Raid and Instance count by default; other channels show a quiet dot instead of a number.

Dungeons, raids and combat
- Entering a dungeon offers to follow Party chat, a raid Raid chat (with Instance chat), until you leave. It's pinned while you're inside, with an "Entered ..." line where the run starts. Ask, Always or Never in Settings > Chat; `/tg follow-instance` does it by hand. If you pin it while inside, it stays followed when you leave.
- In combat, pop-ups and sounds wait until the fight is over, then one pop-up says what came in (Settings > Notifications).

Requests
- The row at the top shows a class icon and a count for each class that's waiting (the class comes with the first whisper). Click one to show only that class. Each request has its class icon by the name.
- Anyone you invite counts as Invited, however you invite them (Telegnome's button, the game's menu or /invite), and anyone in your group as In group. Decline all never sends them the decline message.
- Quick replies can use {name}, {class} and {level}, filled in for the person you answer.
- Item level is no longer shown. Level words and the level cap follow WoW Forever's classic classes.

People
- Search: the magnifier next to + New message (or `/tg search <text>`) finds messages in all conversations. "Search in this conversation" is in the ... menu. Click a result to open the conversation at that message.
- Notes: "Add note..." in a person's menu. The note shows under their name and on their request card.
- Recently grouped with: people you grouped with in the last week sort under Friends, and their whispers don't go to Requests. Can be turned off in Settings > Chat.
- On login, a line in chat tells you when unread messages are waiting (Settings > Notifications).

Fixes
- Right-clicking a Battle.net friend who is offline opens Telegnome's menu when the game's own menu doesn't appear.
- After closing a conversation or switching tabs, Telegnome opens the one at the top of the list, never one hidden in a folded section.

## 0.8.1
- New setting (Settings > Chat): "Keep typing after sending a message". On by default; untick it and the message box lets go after each message, like the game's chat.
- Slaay mode: the rainbow stripe no longer runs through the tab names.

## 0.8.0

A new look
- Unread messages show as small badges on the tabs, the sections and each conversation, instead of red numbers. The count is no longer repeated in the window's title.
- The window uses the game's own frame: the metal border, the title bar and the red close button, with Telegnome's cog in the round medallion. Settings is the cog at the right end of the tab row. The tagline is in the cog's tooltip.
- Tabs are boxed like the game's own, lit when you're on them, with the unread badge inside.
- The list shows two lines per conversation: the name with the time of the newest message, and a preview of it with the unread badge. Online dots are round and every name lines up.
- Favorites, Friends and Others have quieter headers with an arrow to fold them. "Close all" appears when you point at the Others header.
- The conversation shows the name large with the realm (and level and class when known) small underneath. The star stays; Clear history moved into the new ... menu next to it, which also has mute and close.
- Every message has its own bubble: yours on the right in a warmer colour, theirs on the left. The first in a run carries the name and time, the following ones sit close underneath; point at any bubble to see when it was sent. Days are separated by a small centred date.
- The message box says who you're writing to while it's empty.
- Requests uses the whole window: each request is a card with the level in a badge, the class in its colour and Invite as the one highlighted button. Clear all and Decline all are at the bottom, and a thin bar on the right shows when there are more requests than fit.
- Compact chat (Settings > Window): one line per message, without bubbles, for those who prefer the old look.
- Settings has its categories on the left (Notifications, Do not disturb, Window, Chat, Requests, Your data) and shows one at a time.
- Panels and buttons inside the window have thin borders in the theme colour. The window's own border stays the game's gold in every theme, and the notifier has the game's tooltip border.
- The window is a little larger by default (smallest size 700 x 490).

Fixes
- With a see-through window, the conversation and the list no longer show through Settings, Requests and the other panels.
- + New message could fail to open since 0.7.0 (an error the game hides by default). It opens again.


## 0.7.2
- Followed Party, Raid and Instance chat: joining a new group adds a "New group" line, so you can see where the current group starts. A new option in the Followed channels panel empties those conversations instead.
- Requests: after a Check, the line under the title shows the result and how long until the next check is possible.

## 0.7.1
- Followed channels: the Pop-up ticks for "Your channels" no longer stick out past the window's edge; that column now follows the window's width.
- The main window is a little wider by default (and its smallest size is a little wider too).
- Your chat channels: the "Telegnome group" label is no longer covered by the Open button.
- Clicking a tab closes Settings (and any other open panel) and shows that tab.
- The Settings title uses the same cog as the other panels.
- The wrench on the Settings button has more room from the button's edge.

## 0.7.0

Requests tab
- While you're listed in the group finder (alone, or as your group's leader), whispers from people who aren't friends, guild members or favorites are collected in a new Requests tab instead of piling up under Direct messages. A pop-up tells you when it starts.
- Each request shows the player's name, level, class and latest message. People who applied through the group finder also show their role and item level.
- Invite invites them to your group, x dismisses the request, and clicking the row opens the conversation.
- Reply offers one-click answers, and Decline sends your decline message and dismisses the request. Edit the texts in Settings > Requests.
- The level is read from the whisper ("70 mage", "lvl 45") or from their group finder application. Check looks the player up, also when a level looks wrong, and counts down until the game will answer again.
- Decline all sends your decline message to everyone still waiting and takes them off the list. People you invited or who are in your group stay.
- Star a request to keep the person (they move to Direct messages). Clear all removes the rest.
- "Collect whispers" in the Requests view is ticked by default; untick it to pause. `/tg recruit` collects at any time, listed or not.

Also new
- Colour themes: Brass (the original), Orange, Horde red, Alliance blue, Arcane, Fel green and Steel. Choose in Settings > Window or with `/tg theme <name>`.
- Mute a conversation, group or followed channel (right-click): no pop-ups or sound, messages still arrive.
- Message text size: small, normal or large (Settings > Window).

Fixes
- The unread count on the Others header is no longer hidden behind the Close all button.
- Section headers use plain + and - signs instead of red buttons.

## 0.6.0
- Direct messages are grouped into Favorites, Friends and Others. Star a conversation to pin it to Favorites; Friends are Battle.net friends, your friends list and guild members; Others can be folded away or closed all at once.
- Delivery feedback: "player offline / not found", away, busy and ignored replies now show in the conversation.
- Forget contact: right-click someone in New message (or a conversation) to remove them.
- Shift-click items, quests and other links into Telegnome's message box.
- Key bindings (Options > Keybindings > AddOns): open/close Telegnome, open the newest unread message.
- Group chats: an Online button lists who is in the group right now, and grey lines show who joins and leaves.
- Alert words for followed channels: a message containing one pops up even without the Pop-up tick.
- A see-through window turns solid under the mouse or while typing (optional).
- Enter puts the cursor in Telegnome while its window is open on a conversation; Enter again on the empty box opens the game's chat (optional).
- Settings > Your data explains what is saved and where, shows how much is saved, and can delete all messages.
- Whispers to people on your own realm are addressed by their bare name, with one automatic retry as Name-Realm if the game can't find them.
- Rename group chats (right-click the group, or the Rename button).
- Group codes are shared as `Telegnome code: ...`. When someone sends one in any chat (whisper, party, guild...), Telegnome remembers it and fills it in when you click + New group.
- New invite codes are seeded from the date and time and end in a 3-digit number. Old codes keep working.
- Do not disturb: no pop-ups or sounds, optional auto-reply with your own message. Toggle with `/tg dnd` or Ctrl-click the notifier or minimap button.
- Clearer Settings button (labelled, with a wrench icon).
- Per-channel Pop-up checkbox for followed channels (replaces the single global setting).
- Clear history for a single conversation without closing it.
- Settings panel scrolls.
- Window opacity slider (Settings > Window, or `/tg opacity 30-100`) to make the main window see-through. Default is fully opaque.
- "Only in Telegnome": one setting (or `/tg only`) keeps whispers, Battle.net whispers and followed channels out of the main chat. Group chats always stay in Telegnome.
- Sound reworked: works whether or not whispers are hidden, plays even with game sound effects off, choice of Chime / Whisper / Ping with a Test button, also for group chats and followed channels with Pop-up on. Off by default (also switched off once when upgrading).
- Your chat channels: a list of every channel the character is in (Blizzard, custom, Telegnome groups) with how many of the 10 slots are used and Leave buttons. Open it from Settings, the Group chats panel or `/tg mychannels`.
- Telegnome group channels without a matching group (e.g. made on another computer) show up under Group chats as "Unknown group" so they can be renamed, given their code, or left.

## 0.5.0
- Followed channels tab: mirror Guild, Officer, Party, Raid, Instance, Say, Yell and joined channels (General, Trade, custom), with replies.
- Option to hide followed channels from the main chat; separate pop-up setting (off by default).
- Notifier can grow to the left or right.

## 0.4.0
- Group chats: private, password-protected channels joined with invite codes.
- Invite friends by whisper with a clickable Join link.
- Tabs for Direct messages and Group chats.

## 0.3.0
- Classic look: dialog border, bronze panels, gold text, brass cogs.
- New icon.
- Notifier: on-screen missed-messages counter that grows to show new messages.
- Settings panel: who triggers notifications, counter options, sound, minimap button.

## 0.2.0
- Remembered contacts and a New message picker.
- Minimap button with unread badge.
- Pop-up notifications.
- Right-click player menu.

## 0.1.0
- First version: whispers and Battle.net whispers in a messenger window with saved history and replies.
