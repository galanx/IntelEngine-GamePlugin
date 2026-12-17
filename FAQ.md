# IntelEngine — FAQ (4.1)

Answers for IntelEngine 4.1, gathered from the questions people ask most. Setting names are the ones IntelEngine shows on SkyrimNet's settings page (Plugin Configurations → IntelEngine), in the dashboard's Settings tab and in the MCM.

### What is IntelEngine?

An AI-driven dungeon master for SkyrimNet. SkyrimNet lets NPCs think and speak; IntelEngine lets them act, on their own feet across the whole world, and writes stories and quests around the people who are actually there. It reads your own load order, so NPCs and places from your other mods take part too.

### What can NPCs do?

In plain conversation any NPC can go somewhere ("wait for me at the Bannered Mare", "go upstairs"), fetch someone and walk them back to you, deliver a message, search for someone with you, or do any of it later ("at sunset", "tomorrow morning"). No teleporting: they walk, and they remember what they did.

### And on their own?

People you know get on with their lives while you are away and come to you when they have a real reason: a story of the town with a journal quest, a rumor, a message, someone who needs help. NPCs meet and gossip among themselves, followers you left behind live lives of their own, and the factions trade, spy and go to war.

### What do I need?

SkyrimNet 1.3.1 or newer (since 4.2). For the dashboard and the windows: Magelight UI 1.7.1+, which comes with IntelEngine's installer (the dashboard still opens in PrismaUI as a fallback; the windows need Magelight). SeverActions, SkyrimNet Relationships, Kinship and Fertility Mode are read when present.

### Where are the settings?

SkyrimNet's settings page (Plugin Configurations → IntelEngine), the dashboard's Settings tab and the MCM. They show the same settings under the same names, and they belong to your install, not to a save.

## Setup, dashboard and logs

### The dashboard won't open.

Default hotkey: Shift+7, with Skyrim in focus and exactly those modifier keys. You need Magelight UI 1.7.1+ (or PrismaUI). Change the hotkey in the dashboard's Settings tab or on SkyrimNet's settings page, then click Save; the MCM has no hotkey option. An update or SkyrimNet's "changed defaults" prompt can reset the modifier: check it there first. It doesn't open while another menu is showing.

### I changed settings.yaml / factions.yaml and nothing changed.

With Mod Organizer, the copy in Overwrite wins over the one in the mod folder. Edit that one, with the game closed, or better, change it in the dashboard.

### Which logs do you need, and where are they?

`IntelEngine.log` and `SkyrimNet.log` in Documents/My Games/Skyrim Special Edition/SKSE. Copy them before you start the game again: they are replaced at every start. For a script problem also `Papyrus.0.log` (Logs/Script, only with Papyrus logging on). SkyrimNet's web page (System → Log) shows which actions fired.

### Is it safe to update?

Install the whole package over your current version; settings and saves carry over. Removing IntelEngine in the middle of a playthrough is not recommended: switch off what you don't want instead ("Stories", "NPCs visit and talk to each other", "Faction politics").

### My save is from 3.5.2 or older.

Run the save converter first, a separate download: https://github.com/galanx/IntelEngine-GamePlugin/releases/tag/save-converter-1
Drop your .ess onto `Convert-IE-Save.bat` in File Explorer (not into the console window). It writes a converted copy and keeps your original. Each save once; fresh games and saves from 3.6 on need nothing.

## Stories and the story model

### Nothing is happening / I never get a quest.

- "Stories" on, and "How alive the world is" on Rumors or Lives.
- Moments wait for a good time (arriving in a town or an inn, coming home, leaving a dungeon, waking up) and for time actually played: give it a while in one place. "How often something happens" sets the pace.
- On 4.0.4 an old pending quest could block new ones: update to 4.1.
- A weak or capped story model gives nothing (see below). IntelEngine.log lines starting with "Tales:" say why.

### Which model should write the stories?

Whatever you give `intel_story_dm` in SkyrimNet's model settings. A story is one long, structured answer: use at least DeepSeek V3.2 (not a "flash" model); Claude Sonnet or Opus write the best stories. Small or flash models make stories that don't hang together, or none. Set its timeout to 150. With no model of its own, stories go through SkyrimNet's diary model.

### I'm on Fateless and stories never come.

Fateless's dialogue model stops after about 1,000 tokens, too short for a story. Since 4.1 stories then go through the diary slot (`fateless/diary`) by themselves. To choose yourself, give `intel_story_dm` a Fateless model made for long text.

### IntelEngine ignores the model I set.

Set it on `intel_story_dm` in SkyrimNet's model settings, save, and restart the game. Check there is no second settings.yaml in Overwrite with an old value.

### Is this quest real?

A real one is in your journal, with a marker. Something an NPC promises in talk without a journal entry is roleplay. "Story type: someone has work for you" switches all new journal work on or off.

## Visits

### People come at stupid times or from far away.

Since 4.0 someone only comes with a reason of their own and at a good moment. Tune it with:
- "Interruptions at bad moments": Never, If urgent or Realistic (fights, talks, scenes, menus).
- "Stories: how far NPCs travel": per story type, Same hold or Same town.
- "Location Blocklist" for places they shouldn't be sent (modded homes, start rooms).
- "How alive the world is" on Classic brings back 3.8's behaviour.

### A visitor won't leave / keeps following me.

A visit ends when you walk away ("Visit ends when you walk away (units)", default 800; lower it to make them let go sooner) or when the talk is over. A follow order from SeverActions or a follower mod ends their visit and they go with you. The dashboard's Tasks tab lists everyone running one of IntelEngine's packages: remove them there.

### An NPC follows me and it isn't a visit.

IntelEngine never puts follow packages on your followers; that is SeverActions or the follower's own mod. To see what controls an NPC, More Informative Console or "Who Is In Control" show the running package (IntelEngine's start with "IntelEngine_").

### I don't want visitors in my home.

"NPCs sent into your home": Allow all NPCs, Block civilians only, Allow followers only, Block all NPCs. Anyone who comes to your door knocks first, and you say whether they come in.

### Can I turn off the greetings?

"People who know you greet you". Off, nobody greets you or joins you on their own.

### NPCs in my quests run off for stories.

"Quest NPCs may move": Never, If important or Freely. The target of an objective you have open never moves.

## Followers and other mods

### My followers keep leaving to do tasks.

"Tasks: what followers can be asked to do": switch off the tasks followers shouldn't take on. They still talk and gossip; they just don't leave your side. (A follower framework pulls a follower back to you, which breaks an errand: send them, then re-recruit them when they arrive.)

### Can I be asked first instead?

"Tasks: ask before starting": Disabled, Followers only (the default for most tasks) or Everyone. You get a yes/no window before they set out.

### Does it work with SeverActions?

Yes. Both offer travel actions, so to avoid NPCs being sent twice, switch off SeverActions' travel action or IntelEngine's ("Go somewhere") on the dashboard's Actions tab. A SeverActions follow order ends an IntelEngine visitor's wait.

### Follower frameworks (AFT, NFF, ...)?

Yes. Who travels with you is read from what they do (a follow order, a framework's own wait, a dismissal), so any framework works. Some followers bring a follow package of their own that only their mod can clear.

### Other AI mods with travel (Agency Engine, Narrative Engine)?

They can overlap with IntelEngine's travel and visits. Keep one mod in charge of each job, and switch the other's actions off.

### Real Names Extended renames my NPCs.

Fixed since 3.6. Load order: Real Names Extended, then SkyrimNet, then IntelEngine.

## Tasks and travel

### The NPC said yes but never went.

Check which action fired on SkyrimNet's web page (System → Log): the model may have chosen another action, or none ("why?" is not a yes). Old prompt overrides from earlier versions can steer it wrong: remove them. Keep PapyrusUtil and the other requirements up to date; a choice window needs Magelight UI or Papyrus MessageBox. Horses can't enter buildings.

### It doesn't understand my place names.

Named places and a few everyday words work in ten languages: kitchen, bed, outside, upstairs, downstairs, home, and the inn. A place the game doesn't name ("the old shack") can't be found; name a town, a building or a person instead.

### NPCs take forever to get somewhere.

"Longest journey (days)" (default 1): a story NPC on the way that long is brought to the end of the journey.

### An NPC is stuck, or a package won't go away.

"Move a stuck traveller along" is on by default. The dashboard's Tasks tab lists every task and every NPC running one of IntelEngine's packages: cancel the task or remove the packages there. Carriage drivers and ferrymen are never sent anywhere.

### A meeting I planned never happened.

Fixed in 4.1: a meeting is in your journal, its host sets out, and the marker appears once they are there.

### NPCs talk in circles / the same action fires again and again.

Give the action a cooldown in SkyrimNet's Action library, or switch it off on the dashboard's Actions tab. A smarter conversation model loops far less.

### How many tasks at once, and how long do they wait?

"NPCs on a task at once" (1 to 5, default 5). "Wait for you at a meeting (game hours)" (default 5), "Wait at a destination (game hours)" (default 48).

## Stories, quests and gossip

### What are "Stories that come with your titles"?

Once you lead the Companions, the College, the Thieves Guild or the Dark Brotherhood, or are made Thane, some of the town's stories come to you as that office: a matter to rule on, one guild asking you to use the other, a contract the Listener would rather not grant, a petition the jarl's court won't hear. Experimental and off by default, because the story model may touch on game quests you haven't finished.

### Will a story spoil or break a vanilla quest?

Stories never retell a quest of the game. Someone a running quest still needs isn't made the guilty one, places a quest needs are left out, and no faction war or attempt is made on a guild whose questline you haven't finished.

### I can't finish a quest: the person or item isn't there.

Since 4.0.4 a hidden item is always within reach and the marker follows it. If a target is still missing, report it with IntelEngine.log from that session.

### Everyone keeps bringing up the same rumor.

The talk of the day fades after a while. A rumor that belongs to an open story stays until the story is finished or runs out.

### NPCs gossip and argue too much.

Under "NPCs among themselves": raise "Check interval (game hours)" (default 1.5) or "Rest per NPC (game hours)" (default 24), or switch off "Kind: gossip passed on" / "Kind: one NPC goes to see another".

### Someone passed on a secret I told them.

Whether someone keeps your secret depends on who they are: a loyal friend keeps it, a gossip or someone with a grudge may not. Smaller models spill more often.

### Can I start things myself, or make my own quests?

Dashboard → Director: send any story type to any NPC, have two NPCs meet or gossip, start a political event, or run any of IntelEngine's actions. A way to design your own quests is planned.

## Factions and war

### How do I see the factions?

Dashboard → Politics: wars, relations, your standing with each faction, recent events. A faction bound by its own unfinished questline shows "Held by its own story".

### Soldiers or assassins attack me.

That is the war reaching you: a faction's patrol, an ambush, or an infiltrator in another faction's colours (on purpose). Switch off "Story type: a faction's patrol hunts you" and "Story type: an ambush", or "Faction politics" altogether.

### The Stormcloaks "surrendered" but Ulfric still holds half of Skyrim.

Fixed in 4.1: while the game's own civil war is undecided, nobody can end it; a surrender between the two sides is a ceasefire, and an old record of one is put right on the next load. Battles now gather in open country, not inside a city.

### How do I stand well with a faction?

By what you do: fight for them, help their people, no crimes in their hold. A faction you stand well with calls on you, and battles are fought on a field you can join.

### My custom factions are gone or don't load.

Put your own file in `SKSE/Plugins/SkyrimNet/config/plugins/IntelEngine/factions.d/` (for example `zz_my_changes.yaml`); files there load in name order, and a faction with an existing id replaces it. The EditorID must exist in your game, spelled exactly (the College is `CollegeofWinterholdFaction`). A `soldier_template` is an NPC EditorID as in xEdit or the Creation Kit; a wrong one gives bandits. IntelEngine.log says which faction files it read.

### Are political events real?

Battles, patrols and raids happen in the world, and you can join a battle; the rest (trade, spying, quarrels) is news people talk about.

### Is there one political history per save?

One per playthrough: all its saves share it. Loading an earlier save removes the political events that came after it.

## Crashes, versions and downloads

### Is this crash IntelEngine's?

Look at the crash log's call stack: if IntelEngine.dll is in it, it may be ours; if it is only mentioned further down, usually not. Either way, send the crash log with IntelEngine.log and SkyrimNet.log from that session, before starting the game again.

### ChatGPT / Claude says IntelEngine breaks my game.

Please post the logs themselves: an AI's summary can't be checked, and it often guesses. With the logs we can see what really happened.

### Which game versions?

Played on Skyrim SE 1.5.97; run on 1.6.640, 1.6.1170 and 1.7.104; VR 1.4.15 starts (not fully tested). Use the matching SKSE and Address Library; on VR the VR Address Library, or the DLL can't start. On 1.7, use the 1.7 build of Papyrus MessageBox if you need it.

### Windows says the download has a virus.

A false positive; it happened before with the old save converter. If Defender blocks the download, report the file to Microsoft as a false positive.

## Conversations, actions and the Director

### NPCs act before they finish talking.

SkyrimNet picks actions in parallel with the line. Its embedded actions (in SkyrimNet's conversation settings) keep the action in step with what is said; or turn on "Tasks: ask before starting" so nobody sets out before you have heard them.

### I said "follow me" and they travelled somewhere.

That is the conversation model picking IntelEngine's travel action. Give it a cooldown in SkyrimNet's Action library, switch it off for followers ("Tasks: what followers can be asked to do"), or use a stronger action model. Vanilla background chatter can trigger actions too: STFU blocks it.

### SkyrimNet's quick toggle is off but IntelEngine still acts.

That toggle stops SkyrimNet's own calls, not plugins'. Switch off "Stories" (and "NPCs visit and talk to each other"), or set "Interruptions at bad moments" to Never during scenes.

### How do I use the Director?

Dashboard → Director. Type the NPC's exact name (one living person, not a generic name), pick what should happen, and send it. For a story the NPC walks to you and offers it.

### Can I delete a gossip or a memory?

Memories are SkyrimNet's: edit or delete them on SkyrimNet's web page under History → Memories. Since 4.1 scenes and rumors between NPCs are kept there as light memories; the talk of the day fades by itself.

### What is "Refresh an NPC's profile after much talk"?

Off by default. On, an NPC's bio is rewritten after "Lines before a profile refresh" (default 20) lines of talk. For more control, leave it off and use SkyrimNet's own "update dynamic bio" button.

## Downloads and cost

### Where do I get IntelEngine?

From the GitHub releases (the zip under "Assets", not the green "Code" button) or the SkyrimNet plugin hub. One package has everything. Install it over the old version; if a new version seems not to load, look for old IntelEngine files in Overwrite (the first line of IntelEngine.log says which version loaded).

### How much does it cost in tokens?

Writing a story is the biggest call: one long request per story, a few per game day at most at "Normal" pace. NPC scenes and politics send smaller requests at their own intervals. Slow them down or switch them off in the settings to spend less.

### What can I ask NPCs to do?

Go somewhere, fetch one person, escort someone, deliver a message, search for someone, and the same later ("Arrange a meeting", "Fetch someone later", "Deliver a message later"). The dashboard's Actions tab lists them all.

## Help

### Something's wrong. Where do I report it?

In the IntelEngine thread on the Fateless AI Discord, or here on GitHub: https://github.com/galanx/IntelEngine-GamePlugin/issues
Please add:
- what you did and what you expected
- your IntelEngine version (first line of IntelEngine.log) and game version
- `IntelEngine.log` and `SkyrimNet.log` from the session it happened in (Documents/My Games/Skyrim Special Edition/SKSE). IntelEngine.log is replaced every time the game starts, so copy it before restarting.

Every report helps: most fixes in 4.1 started as a report.
