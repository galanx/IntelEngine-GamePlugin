# IntelEngine — FAQ

You can find IntelEngine settings on SkyrimNet's settings page (Plugin Configurations → IntelEngine), in the dashboard's Settings tab and in the MCM.

## Getting started with 4.4

### Can I make the story calmer without getting fewer visits?

In **Settings → Living world**, keep the pace you like and try **Gentle** under **How dramatic it gets**. **How long a mood lasts** sets how soon the Director looks for a change. These are preferences among available events. A visitor still needs a reason to come and a way to find you.

**Pace follows what was said** (on by default) lets the last conversations around you count too: something light comes first after a hard hour, nobody walks in on a talk that is still going on unless it is urgent, and after a long calm something may move. It asks the decision model one short question before the Director looks for somebody, at most once a look and only when something new was said. Switched off, only fights and past events set the pace.

### Can I let someone hear a rumor without passing it on?

In **Settings → News and gossip**, put their name in **Repeats no gossip**. To apply the same rule to several people, write a group such as "Neighbors = Lydia | Hulda" under **Your own groups**, then put "group:Neighbors" on that list. Group names here belong to IntelEngine. They are separate from SkyrimNet's groups. Removing someone from the news network does not erase what they already know.

### What happens on my first evening?

Nothing comes before you are out of Helgen. After that, walk into a town and talk to somebody who lives there: a few minutes later the town has its first story. It may come over with somebody you know a little, or go round as talk that you hear by asking, best of all at the inn. What you do is talked about afterwards. Letters, visits and people who miss you take a few days and some history with you.

### Still quiet after an hour?

Look under **Shift+7 → Tasks**. When the story model gives no answer, or its answers end before a story does, **What Went Wrong** comes first there and says where to look: SkyrimNet's AI Models page, where `intel_story_dm` needs a model, credit on the account and room for 4096 tokens. A short notice on the screen tells you once a session, too. When all is well there, [this answer](#nothing-is-happening--i-never-get-a-quest) has the rest.

### Where do I find a quest without adding it to my journal?

Open **Shift+7 → World → Map**. A question mark means someone may have work for you. Select the lead to see the starting point. If a lead is hard to find, open **World → Quests**, enable **Show everything (spoilers)** and select **Show on map** for an eligible request. A missing map position can leave the person in the list. Only an accepted quest belongs in the journal. **Track in journal** on a person starts a separate search for that person.

### Can I send a companion and follow them?

Ask a nearby travelling companion to handle an eligible IntelEngine objective, or use **World → Quests → Send a companion**. Try “Lydia, could you take over Vernor’s quest for me?” Give the quest title if several jobs fit. Wait for a clear agreement and accept the confirmation if enabled. Follow them to watch the journey or check their progress on the quest. A scout normally reports back to you. The next conversation, decision or handover may still need you. For a parcel left in a companion’s pack after an interrupted job, meet them and use **Recent errands → Collect in person**. Vanilla quests stay under Skyrim’s control.

To hand over a whole IntelEngine quest, say “Lydia, please see this whole quest through for me.” or name it: “Lydia, please see The Borrowed Ledger through for me.” The same offer is on the quest’s page. They take the steps one after another, come back when a step is yours to decide, and tell you what was done. The offer has to be in English; they may answer in their own words.

### Why is there a silhouette instead of a live character?

The dashboard shows a placeholder until a portrait is ready. A live preview requires Phantasm, Magelight with GPU rendering and an actor whose model Skyrim has loaded. The map can still show a recorded location when the model is unavailable. Check the location label before setting out.

### Do I need Relationships or Kinship?

No. IntelEngine tracks relationships by itself and works in full without either. When they are installed, SkyrimNet Relationships 2.1 or later supplies standings for the actors it manages, and SkyrimNet Kinship 1.10 or later supplies your children and their parents (2.7 and 1.13 or later recommended). A family connection needs an actual record. Sharing a house or speaking warmly does not establish parentage.

### Can an old companion come looking for me?

Yes. With **How alive the world is** on **Lives** and **Someone comes to see you** switched on (both are the default), a close former companion can start asking around after repeated concern during a long separation. An unused Director turn gives them the opportunity. Their next free day determines when they act.

They might ask at an inn, try another nearby settlement or invite a friend along. A local who spoke with you can recall the town and day. Public stories can travel too. Someone hearing about an old favor can remember it even after it has gone stale as a lead. Neither kind of report tells them where you are now.

Only one such search runs at a time. It lasts up to twelve game days and allows up to four attempts. A friend, a useful answer and a reunion are all possible. A lead can also go cold. Your current companions and people still under orders keep their responsibilities.

To inspect an offscreen search, open **Shift+7 → World → Timeline → Show everything (spoilers)** and expand the journey. The Director records the initial decision. A background search creates no journal quest.

### Why did an invitation or a quest stay quiet?

Reading an invitation reserves its appointment. An anonymous invitation keeps the sender hidden until the reveal. A visit that already happened uses up that invitation. Later contact needs another reason. To inspect a quiet spell, open **Director** and check the candidate’s motivation, information and current constraints. Repeated waiting does not guarantee a visitor.

### What if I want to go back to 4.2?

Make a manual save before upgrading and back up both files with the same name. Switch back to the prior mod and settings, then load the untouched pre-upgrade pair. Keep the newer saves separate.

## General questions

### What is IntelEngine?

An AI-driven dungeon master for SkyrimNet. SkyrimNet lets NPCs think and speak; IntelEngine lets them act, on their own feet across the whole world, and writes stories and quests around the people who are actually there. It reads your own load order, so NPCs and places from your other mods take part too.

### What can NPCs do?

In plain conversation any NPC can go somewhere ("wait for me at the Bannered Mare", "go upstairs"), fetch someone and walk them back to you, deliver a message, search for someone with you, or do any of it later ("at sunset", "tomorrow morning"). No teleporting: they walk, and they remember what they did.

### Somebody I sent takes a while. Can I hurry them?

Yes. Tell them to hurry, or click **Run** on their card under **Shift+7 → Tasks**. It works while they are out of your sight too: the rest of the way there then takes half as long as at a walk. Whoever they bring back with them comes at a pace of their own.

### And on their own?

People you know get on with their lives while you are away and come to you when they have a real reason: a story of the town with a journal quest, a rumor, a message, someone who needs help. NPCs meet and gossip among themselves, followers you left behind live lives of their own, and the factions trade, spy and go to war.

### What do I need?

SkyrimNet 1.3.1 or newer (since 4.2). The dashboard and windows use Magelight UI 1.7.1 or newer. The installer offers Magelight UI 1.12.5 and optional Phantasm 1.4.0. A box starts checked only where your mod manager reports the component as missing, and unchecked wherever it cannot tell. Select only components your modlist lacks. Update any standalone copies separately. SeverActions, SkyrimNet Relationships, Kinship and Fertility Mode are read when present.

### Where are the settings?

SkyrimNet's settings page (Plugin Configurations → IntelEngine), the dashboard's Settings tab and the MCM. They show the same settings under the same names, and they belong to your install, not to a save. The MCM has most of them; the rest are on the other two.

## Setup, dashboard and logs

### The dashboard won't open.

Default hotkey: Shift+7, with Skyrim in focus and exactly those modifier keys. Enable bundled Magelight UI only if your modlist lacks it. Change the hotkey in the dashboard's Settings tab or on SkyrimNet's settings page, then click Save. The first page of the MCM shows the key. When it shows none, Magelight UI is missing or too old, or the key is switched off. An update or SkyrimNet's "changed defaults" prompt can reset the modifier: check it there first. It doesn't open while another menu is showing.

### The dashboard is too small, or the letters are.

Press **Full screen** at the top of the dashboard. It fills the screen and stays that way until you press **Exit full screen**. For larger letters raise **UI Scale** under Settings → Dashboard. A long explanation on the Settings page shows its first sentences. **Show more** opens the rest.

### Spell Wheel VR selects the dashboard power but I only draw my weapons.

This version includes the power. Use the complete IntelEngine package and disable the older dashboard add-on so its files cannot take priority. Keep one working installation of Magelight UI enabled.

The dashboard opens when you **cast** the power. Some wheel setups only equip it. Select **IntelEngine Dashboard** in Spell Wheel VR and release the wheel. If the dashboard stays closed, press **Shout/Power** once. If it opens straight away, you're done.

You can also equip **IntelEngine Dashboard** in **Magic → Powers**, close the menu and press **Shout/Power**. A VR player also confirmed that casting through DBVC worked on their setup.

### How do I send a group ahead or catch up with a guide?

Open **Tasks → Travelling company**. Choose nearby companions, enter one destination and select what they should do on arrival. **Wait for me** uses your normal wait time. **Stay until recalled** lets them live locally. **Return and report** sends them back to you. Everyone needs a free task slot, and a quest, fight or other commitment can keep someone from leaving. Check **Active Tasks** to see who actually set out.

You can change several travellers' pace together without changing their destinations, or call several people back from stays. After combat ends, get close to your guide and choose **Auto-follow guide**. **Walk manually** gives you control while keeping the guide's trip active.

### How can I tell whether the power was cast?

If the dashboard still stays closed, check *IntelEngine.log* under **Documents → My Games → Skyrim VR → SKSE** before restarting the game. Include the lines containing [Dashboard] in your report, plus your Spell Wheel and Magelight versions. “Power cast received” means the effect reached IntelEngine. “Power expired” means the game remained paused for the entire two-second window. If neither appears in this version, check that the power and its script come from the same installation.

### I changed settings.yaml / factions.yaml and nothing changed.

With Mod Organizer, the copy in Overwrite wins over the one in the mod folder. Edit that one, with the game closed, or better, change it in the dashboard.

### Which logs do you need, and where are they?

`IntelEngine.log` and `SkyrimNet.log` in Documents/My Games/Skyrim Special Edition/SKSE. Copy them before you start the game again: they are replaced at every start. For a script problem also `Papyrus.0.log` (Logs/Script, only with Papyrus logging on). SkyrimNet's web page (System → Log) shows which actions fired.

### Is it safe to update?

Yes, saves carry over. Install the whole package as a new mod and switch the old one off, so you can go back; the [upgrade notes](README.md) say which files of your own settings to take along. Actions you switched off on the dashboard are on again after an update: switch them off once more under **Shift+7 → Actions**. Removing IntelEngine in the middle of a playthrough is not recommended: switch off what you don't want instead ("Stories", "NPCs visit and talk to each other", "Faction politics").

### My save is from 3.5.2 or older.

Run the save converter first, a separate download: https://github.com/galanx/IntelEngine-GamePlugin/releases/tag/save-converter-1
Drop your .ess onto `Convert-IE-Save.bat` in File Explorer (not into the console window). It writes a converted copy and keeps your original. Each save once; fresh games and saves from 3.6 on need nothing.

## Stories and the story model

### Nothing is happening / I never get a quest.

- "Stories" on, and "How alive the world is" on Rumors or Lives.
- Moments wait for a good time (arriving in a town or an inn, coming home, leaving a dungeon, waking up) and for time actually played: give it a while in one place. "How often something happens" sets the pace.
- On 4.0.4 an old pending quest could block new ones: update to 4.1.
- A story model that gives no answer or is cut off stands under **Shift+7 → Tasks → What Went Wrong** (see also below). IntelEngine.log lines starting with "Tales:" say more.

### Which model should write the stories?

Choose **Gemma 4 31B for Fateless or OpenRouter** in the installer. The recommended settings for SkyrimNet’s `intel_story_dm` task are temperature **0.7**, **4096** output tokens, reasoning off and a **150 second** timeout. Use `fateless/gemma-4-31b` with Fateless or `google/gemma-4-31b-it` with OpenRouter. Normal provider charges apply. This task handles quest drafts, social scenes, letters and political events.

At startup, and whenever SkyrimNet’s model settings change while you play, IntelEngine checks the default provider in SkyrimNet’s OpenRouter.yaml, the shared configuration file for both services. It can fill a missing or unassigned writing task on a standard single-provider setup. Custom endpoints, mixed providers, other tasks and saved model choices stay in place. To change a saved choice, set the provider and model together on `intel_story_dm` in SkyrimNet’s AI Models page. Check per-model overrides, which can take priority over the task temperature. Save, and the next story uses it. You don’t need to restart.

### Can a stronger model check the quests?

Yes, but you don't need one. IntelEngine's quests are made for a low-cost model such as Gemma 4 31B, which writes and checks them alone. If you give the task `intel_story_proof` a strong model on SkyrimNet's AI Models page, such as Claude Opus 5.6 (8192 Max Tokens, Reasoning Medium), it reads each new quest once before you hear of it and mends what contradicts itself. That costs about five US cents and fifteen seconds a quest. It also reads each visit, piece of news, letter and ambush before it happens, for about one cent. The suggested model is on OpenRouter; Fateless doesn't offer it. While the task has no model of its own, nothing is asked and nothing is spent.

### Does this work with OpenRouter?

Yes. SkyrimNet applies one of its OpenRouter presets by itself the first time it starts, and another one whenever you pick it on the AI Models page. A preset fills the tasks of all mods with its own two models in turn, so every other story would go to a model nobody chose for it. The recommended installer option recognizes that untouched copy and gives `intel_story_dm` **Gemma 4 31B** alone, at startup and within a few seconds of your picking a preset. The open page can still show the preset’s models for this task. IntelEngine.log says when Gemma has taken over. A model, temperature, limit or provider you set on the task yourself stays, and so does a preset of your own. Choose **Keep SkyrimNet routing** to keep the preset’s models for stories too.

### Does this work with Fateless?

Yes. The Fateless preset can copy the short `fateless/dialogue` model into plugin tasks. The recommended installer option recognizes the unmodified copy and selects Fateless Gemma for IntelEngine, at startup and within a few seconds of your picking that preset. Choose **Keep SkyrimNet routing** to preserve the stock copy. If your account does not list Gemma, choose an available long-form model in SkyrimNet.

Fateless Gemma currently allows 8192 output tokens. The dialogue alias allows 1024, which is too short for most quests. `intel_story_dm` writes every story, with the model you gave it. IntelEngine no longer borrows SkyrimNet’s diary task. A story that is cut off is asked for once more, shorter. If that one is cut off too, the town offers IntelEngine’s built-in quests until you choose another model or raise its Max Tokens. You don’t need to restart for that. The `Tales:` entries in IntelEngine.log name the model and say what to change.

### Does this replace my dialogue or decisions model?

SkyrimNet continues to own everyday dialogue and the decisions service. IntelEngine supplies context for rumors, gossip, plans and past outcomes. For decisions such as evaluating a bond or a quest answer, it uses the existing decisions route when available and the matching chat prompt otherwise. There is no extra model call for the setup or for adding those context notes.

### Is this quest real?

A real one is in your journal, with a marker. Something an NPC promises in talk without a journal entry is roleplay. Use **Settings → Quests → New quest offers** to switch future offers on or off. It also controls follow-ups and mirrors **Someone has work for you** in Story. It leaves your current quests alone.

### Where did that missing ring come from?

The story writer can give a character a private history before you accept. Someone may have stolen the ring, found it or agreed to keep it safe. For a carried quest item, accepting the story creates a named copy in the holder’s inventory. No theft has to play out in the game. Possession by itself tells you who has it.

When the game recognizes a spoken interview, the speaker’s recollection and your journal can quote a short, clear answer. If the exchange is too long or the speaker is uncertain, they record the conversation without quoting it. Manual dialogue choices and story endings still use the writer’s text.

### Can a finished quest lead to another story?

Yes. An unresolved thread can return after two game days. A fully settled favor can become eligible after a variable 7–16 game days, through day 60. A participant who remembers the outcome needs an ordinary opportunity to offer work in the same area. There is no scheduled interruption or guaranteed sequel. Look in **World → Quests** for the link to the earlier story.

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

### Can someone else answer the door?

At a knock, the choice bar can offer **Ask [name] to let them in**. IntelEngine looks for a trusted companion or friend inside who can leave what they are doing. Only one helper is offered. They walk to the entrance. If they cannot reach it, you get another chance to answer yourself. The visitor stays outside unless you approve entry.

Your visitor learns who opened the door only if they see that person at the entrance after coming inside. A closed door, a missed knock or a refusal gives them no list of occupants. Someone inside can recognize an invited caller who gives their name.

### How often do visits and objections happen?

In **Living World**, change **How often something happens**. The intervals below are in game days. They limit how soon something can recur. Reaching an interval never guarantees an event.

| Pace | Visits from invitations | Secret following | Objections |
| --- | ---: | ---: | ---: |
| Calm | 6 | 10 | 12 |
| Normal | 4 | 7 | 9 |
| Lively | 3 | 4 | 6 |

**Partners can object to a visit** allows a partner who hears another partner identify themselves to ask for privacy or suggest another day. This can happen after repeated visits or when the two already get along badly. You still decide who comes in. Switch it off to keep ordinary visits without these comments.

### Can somebody I rescued become more than a friend?

Yes, slowly, and only if you show in your own words that you want it. Tell them in a talk that you would like more, and some days later they may come by: first to spend some time together, another time to talk, and at last to ask you. Each of these needs a new word from you after the one before. Say nothing about it and you stay friends, and nobody asks. A no from either of you settles it for good. A couple can end it the same way.

This is only for adults without a partner, and only for people whose SkyrimNet biography makes plain that they are grown. Only one person comes at a time, and it counts as one of the usual visits. Switch off **Friendship after a rescue may grow into more** in **Living World** to keep every rescue a friendship.

### Can someone who dislikes me still recognize me?

Yes. A former companion can remember the road you travelled together and still be wary of you. Someone on bad terms can acknowledge you briefly without joining your table or treating the meeting as a happy reunion. Actively hostile NPCs skip these greetings.

### Can I turn off the greetings?

"People who know you greet you". Off, nobody greets you or joins you on their own.

### NPCs in my quests run off for stories.

"Quest NPCs may move": Never, If important or Freely. The target of an objective you have open never moves.

## Followers and other mods

### My followers keep leaving to do tasks.

"Tasks: what followers can be asked to do": switch off the tasks followers shouldn't take on. They still talk and gossip; they just don't leave your side. (A follower framework pulls a follower back to you, which breaks an errand: send them, then re-recruit them when they arrive.)

### Can I be asked first instead?

"Tasks: ask before starting": Everyone (the default), Followers only or Disabled. A bar asks before they set out: Allow, Not now or Say nothing. With SkyrimNet 1.5.0, people who don't follow you deliver a message, fetch or escort somebody without it, because SkyrimNet checks by itself that they agreed. `AskAfterActionCheck=always` under `[General]` in `IntelEngine.ini` (beside `IntelEngine.log`) asks every time.

### Does it work with SeverActions?

Yes. To let SeverActions handle travel orders, open **Shift+7 → Actions → IntelEngine Actions** and switch **GoToLocation** off. Use **Reload configs** in SkyrimNet or restart the game. Leave the Travel category on to keep fetch, escort and delivery. The “Go somewhere” confirmation setting only controls the popup. If you prefer IntelEngine for travel orders, disable the equivalent action in SeverActions. A SeverActions follow order ends an IntelEngine visitor's wait.

### Follower frameworks (AFT, NFF, ...)?

IntelEngine reads the party and order signals Skyrim exposes. A framework can keep its own packages and wait orders. Use that framework to change an active order.

### I dismissed a waiting follower through NFF. Why does IntelEngine still say “Waiting for you”?

In 4.2 a saved wait could outlast the dismissal. On 4.3, resume play so IntelEngine can check the follower, then refresh **World → People and bonds**. Once the dismissal or end of the order is visible to IntelEngine, it clears its stale wait and uses the ordinary departure delay. It keeps the original parting date. This also repairs older records.

On 4.2, try recruiting the follower again and explicitly asking them to follow. Wait for IntelEngine to list them with you, then dismiss them while they are following. If the follower still has an active wait order in their framework, clear it there first.

### Other AI mods that send people travelling?

They can overlap with IntelEngine's travel and visits. Keep one mod in charge of each job, and switch the other's actions off.

### Real Names Extended renames my NPCs.

Fixed since 3.6. Load order: Real Names Extended, then SkyrimNet, then IntelEngine.

## Tasks and travel

### The NPC said yes but never went.

Check which action fired on SkyrimNet's web page (System → Log): the model may have chosen another action, or none ("why?" is not a yes). Old prompt overrides from earlier versions can steer it wrong: remove them. Keep PapyrusUtil and the other requirements up to date. Choice windows need Magelight UI, included in the IntelEngine installer. Horses can't enter buildings.

With SkyrimNet's Actions V2 the character picks the deed while speaking. Asked to seek out somebody they have never heard of, they may ask who that is first. Tell them, and ask again.

On a SkyrimNet test build with Actions V2 from before 1.5.0, also look for a `SKSE/Plugins/SkyrimNet/overlay/prompts/dialogue_response.prompt` made for an older SkyrimNet, left by the old version or by another mod. It hides the new list of actions. Characters then agree to everything and no mod's action is ever chosen. Remove that file, or switch off the mod it belongs to. SkyrimNet 1.5.0 leaves such old copies out by itself and lists them under "Not used" on its plugin page.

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

"Title stories come", right below it, says how often: "Now and then", "Often" or "Always". With the switch on, people of a guild you lead also offer you no payment for the stories they bring you: it's a matter for the head of their guild, not a job.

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

Dashboard → Director: send any story type to any NPC, have two NPCs meet or gossip, start a political event, or run any of IntelEngine's actions. Under **Quest designer** on the same page you describe a story of your own and choose somebody who lives nearby, and IntelEngine writes the quest around it.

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

Played on Skyrim SE 1.5.97; run on 1.6.640, 1.6.1170 and 1.7.104; VR 1.4.15 starts (not fully tested). Use the matching SKSE and Address Library; on VR the VR Address Library, or the DLL can't start.

### Windows says the download has a virus.

Get IntelEngine only from its [release page](https://github.com/galanx/IntelEngine-GamePlugin/releases). Defender judges new files partly by guesswork, and a plugin that works inside a running game looks unusual to it. Some players had the 4.3.2 download blocked.

Leave Defender on and the blocked file where it is. Windows Security → Protection history shows the name of the detection. [Report the file to Microsoft](https://www.microsoft.com/en-us/wdsi/filesubmission) as incorrectly detected and tell us that name, so we can follow it up.

Since 4.4 the download has no scripts or programs for Windows in it apart from the plugins, and IntelEngine's own plugin no longer lists Windows functions it never used.

## Conversations, actions and the Director

### NPCs act before they finish talking.

SkyrimNet picks actions in parallel with the line. Its embedded actions (in SkyrimNet's conversation settings) keep the action in step with what is said; or leave "Tasks: ask before starting" on, so nobody sets out before you have heard them.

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

From the GitHub releases (the zip under "Assets", not the green "Code" button) or the SkyrimNet plugin hub. One package has everything. Install it as a new mod and switch the old one off; if a new version seems not to load, look for old IntelEngine files in Overwrite (the first line of IntelEngine.log says which version loaded).

### How much does it cost in tokens?

Writing a quest is the biggest part, a few per game day at most at "Normal" pace. Since 4.3 three drafts are written at once, and short questions choose the best one and put your lines into words. Together that is 16 to 20 requests and about one US cent a quest with Gemma 4 31B at list price. A single draft was about half a cent.

To spend less, close the game, open `IntelEngine.ini` (it lies beside `IntelEngine.log` in `Documents/My Games/Skyrim Special Edition/SKSE`) and put `QuestDrafts=1` under `[StoryEngine]`. A file from 4.2 has no such line yet, so add it there. You get one draft, as before 4.3, and there is nothing to choose from. Up to 5 are possible. In our trials five were no better than three.

NPC scenes and politics send smaller requests at their own intervals. Slow them down or switch them off in the settings to spend less.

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
