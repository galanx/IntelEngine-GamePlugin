# IntelEngine — Living NPCs & Dynamic Quests

![IntelEngine 4.4 — a whispered story, a sealed letter and a rider on the road](https://raw.githubusercontent.com/galanx/IntelEngine-GamePlugin/v4.4.0/fomod/IE-cover.png)

One messenger. Five invitations. Three guests say yes, one refuses, and the last is nowhere to be found. Who do you save a seat for?

**[Download the full 4.4.1 installer](https://github.com/galanx/IntelEngine-GamePlugin/releases/download/v4.4.1/IntelEngine-v4.4.1.zip)** · [What's new](CHANGELOG.md) · [FAQ](FAQ.md)

Install the full ZIP with Mod Organizer 2 or Vortex. The GitHub source archives omit required installer files.

### Brawls in 4.4.1

If an opponent demands a fight, say no in conversation or choose **Decline fight**. Use **Not now** if you want more time. Starting the fight requires choosing it in the window. A refused challenge gives you no win or loss. If the quest allows it, try persuading the opponent to share the clue. If an older quest is already asking you to fight, speak to the opponent again. Where the story can safely return to the conversation, it will. Some stories only have a fight route. You can leave that step open and reconsider later.

### Updating to 4.4.1

Back up your save, matching SKSE co-save, playthrough data and settings. Install the full ZIP in MO2 or Vortex, keep one IntelEngine copy active and recheck your disabled actions. Select Magelight UI and optional Phantasm only if missing.

### Playing 4.4

**News and personal stories.** The local gossip settings still apply. In **Settings → Living world**, set the worldwide and per-town limits for personal stories and choose whether new ones start far away. Lowering a limit lets existing stories finish. **Changes of plan** allows one to four attempts to find another way after setbacks. The default is three. A person can still give up earlier if there is no believable alternative. Look under **World** for the steps you learned about. Open spoilers to see more.

**Faction diplomacy.** If you lead an eligible faction such as the Companions or the Thieves Guild, speak directly to the other representative in English. Try “We will supply three crates of iron at nine septims each for seven days.” Give a clear direction, quantity, article, unit price and number of days. Open **Politics** to confirm talks or review an existing offer. Choose **Negotiate terms** and **Use these terms** to load a draft. Compare any counteroffer and check who supplies whom. **Reverse trade** switches the buyer and seller. Only a signature commits the custom terms. You can always use the dashboard controls for an open offer.

If the other leader is away, choose **Send a delegate** under **Negotiate terms** and choose an available companion. Check **Tasks** to follow their journey. They can wait up to twelve game hours through sleep or a scene, subject to the offer's expiry. They can return without a deal. An answer in transit travels with the save. After delivery, a suggested draft lasts up to twelve game hours in that session. A reload clears the draft. Review the open offer again before signing.

**Travelling together.** Choose nearby available followers and a public outdoor destination. The shared journey occupies one task place. Check each traveler's progress or cancel individually. The original option to send companions in stages remains available. A route can use a public intermediate stop when available. The game handles the actual walk.

### NPC Autonomy, Faction Politics & Player-Driven Task Framework for SkyrimNet

> [!IMPORTANT]
> **IntelEngine 4.4.1** requires **SkyrimNet 1.3.1 or newer**. Install Magelight UI for the dashboard and choices. Phantasm adds optional character previews. Both are included. [Check which copies to install](#choosing-the-ui-components).
>
> **Ready for SkyrimNet 1.5.** IntelEngine uses Actions V2 when available and supports classic actions on earlier SkyrimNet versions.
>
> **Updating from 4.3 or a 4.4 preview** — Back up your paired .ess and .skse files, SkyrimNet database, playthrough data and settings. Install the full ZIP as a fresh mod in MO2 or Vortex. Disable the old IntelEngine folder and enable the new one in the same position. Keep one active copy of IntelEngine.esp. Preserve your own settings.yaml, factions.yaml and factions.d files under SKSE/Plugins/SkyrimNet/config/plugins/IntelEngine/. If SKSE/Plugins/IntelEngine/data lies in the old mod's folder, take it along too: faction politics are kept there. Actions you switched off on the dashboard are on again after an update. Switch them off once more under Shift+7 → Actions, and don't copy the old action files. For rollback, restore the old mod together with the original save pair.
>
> Open **Shift+7 → World** for the map, timeline, connections and quests. See the [4.4 changelog](CHANGELOG.md) and the [FAQ](FAQ.md) for companion orders, family data and the difference between a lead and an active quest.
>
> IntelEngine was created by [Galanx](https://github.com/galanx).
> **Have issues? Report them here:** [IntelEngine GamePlugin issues](https://github.com/galanx/IntelEngine-GamePlugin/issues). Include your Skyrim, SKSE, SkyrimNet and IntelEngine versions and relevant logs with personal information removed.

Read the [player FAQ](FAQ.md) for Galanx's original answers, dated 3.6.0 updates, and migration guidance.

*"Meet me at the Western Watchtower at sunset."*
*She agrees. Hours pass. The sun dips. You arrive — and she's already there.*

---

IntelEngine has two parts that work together to make Skyrim's NPCs feel alive.

**Part 1 — Player-Driven Actions:** You tell NPCs what to do through natural conversation and they follow through physically across the entire game world. Scheduling is the core — meetings, fetches, and deliveries all support future time expressions.

**Part 2 — Dungeon Master (AI-Driven Stories):** An LLM Dungeon Master observes the world state and decides when NPCs should act on their own — seeking you out, ambushing you, spreading gossip, delivering messages, offering quests, and interacting with each other.

---

## What to try in 4.4

- **Tasks → Travelling company** lets you send companions ahead. Try a trip where one person has another commitment. Look for a reason beside their name. If you want somebody to keep living locally, ask them to stay until recalled.
- **Settings → Living world** separates how often something happens from how intense a stretch of the story feels. Open **Director** to see why a moment was chosen or put off.
- **Settings → News and gossip** lets you exclude people from starting, hearing or repeating stories. To let a friend listen but keep a confidence, add them only to **Repeats no gossip**. Follow individual accounts in **World → Timeline**.
- **Politics** shows what leaders hope to achieve. During a war, check the supplies and possible orders of a faction you lead. The default faction rules keep most guilds out of wars.
- **In VR**, cast **IntelEngine Dashboard**. If selecting the power in your wheel simply equips it, press **Shout/Power**. Disable the previous separate power add-on. Use one active copy of the full mod.

## Your First Evening

Nothing of IntelEngine comes before you are out of Helgen. After that, walk into a town and talk to somebody who lives there. Give it a few minutes, and the town has its first story. Somebody you know a little may come over with it, or it goes round as talk and you hear of it by asking: innkeepers hear the most. A question mark under **Shift+7 → World → Map** shows where somebody may have work for you.

What you do comes back to you. How a story ended is talked about in the inn, and the people in it remember. Letters, visits and people who miss you take a few days and some history with you. While one of the game's own quests is moving on, the town's stories wait their turn.

**Shift+7** opens the map, the talk of the day and your stories. The first page of the MCM shows the key.

### Still Quiet After an Hour?

Look under **Shift+7 → Tasks**. When the model that writes the stories gives no answer, *What Went Wrong* comes first on that page and says where to look. A short notice on the screen tells you once a session, too. The place is SkyrimNet's AI Models page: `intel_story_dm` needs a model, the account needs credit, and the answers may need more room (**4,096** tokens).

If nothing of the kind stands there, stay in one town a little longer and talk with the people who live in it. **Stories** should be on, and **How alive the world is** on Rumors or Lives. **How often something happens** sets the pace.

---

## The Day Everything Changed

You step out of Breezehome at dawn with more to do than one Dragonborn can handle.

Farengar needs to warn the Jarl. You turn to him: *"Tell Jarl Balgruuf there's been a dragon sighting near the Western Watchtower. Tell him to meet me at the Bannered Mare tonight."* He nods and departs — **delivering your message** on foot through the keep. Balgruuf will hear it, remember who sent it, and the meeting request **schedules him to travel** to the inn that evening.

You need backup at the watchtower, so you find Jenassa at the Drunken Huntsman. *"Meet me at the Western Watchtower at sunset."* She agrees. The **meeting is scheduled**. She doesn't leave now — she knows when to depart, calculates the distance, and **leaves early enough to arrive on time**. You go about your day.

Before heading out, you need Adrianne. *"Lydia, go get Adrianne. The blacksmith. Bring her here."* Lydia walks to Warmaiden's, finds Adrianne at the forge, and **escorts her back** on foot. Adrianne **lingers nearby** — leaning on a post, sitting on a bench — until you've spoken and walk away. She drifts back to the forge on her own.

You tell Lydia to **go to the Bannered Mare** and wait. She descends the steps, crosses the market, pushes through the inn door, and settles into a seat by the fire. But you change your mind halfway — *"Actually, stop. Come back."* She **cancels the task** and turns around. *"Forget that. **Run** to the stables instead."* She takes off at full sprint.

Hours later, the sun touches the mountains. You reach the Western Watchtower. Jenassa is already there — sitting by the wall, calm. She arrived early. **The meeting is live.** You discuss the plan, scout the area, and when you're done, you walk away. **The meeting ends naturally** — no timer, no script, just proximity. She heads off on her own.

That evening, you push through the door of the Bannered Mare. Balgruuf is there — the message reached him, and he **kept his scheduled appointment**. He remembers the dragon warning. He knows Farengar carried it.

But something else happened while you were at the watchtower. **On the road back**, you crossed paths with Adrianne — she was heading to Falkreath to sell swords, minding her own business. You stopped and chatted. She had no idea you'd be there. Neither did you. The **Dungeon Master** placed that encounter because it fit the moment.

And later that night, sitting in the inn, **a warrior you'd wronged three days ago tracked you down**. He snuck through the door, drew his blade, and attacked. You beat him — he yielded, dropped to his knees, and begged for mercy. He told you someone sent him. Someone you thought was a friend. That fact is now in his bio. And in yours.

Tomorrow, things get more complex. You tell a guard: *"Go get Ysolda after sunrise."* The **fetch is scheduled** for morning — the guard stays at his post until dawn, then departs. Meanwhile, **two NPCs at the market start arguing** about something that happened yesterday — the Dungeon Master decided it was time. You overhear it. Both of them remember it differently.

Five NPCs are acting simultaneously. Ten more tasks are queued for the future. Stories are unfolding that you didn't start. The world doesn't wait for you to do everything yourself.

This is **IntelEngine**.

---

## What This Mod Does

IntelEngine is an NPC autonomy framework for [SkyrimNet](https://github.com/MinLL/SkyrimNet-GamePlugin). Where SkyrimNet gives NPCs the ability to think and speak through AI, IntelEngine gives them the ability to **act** — physically, across the game world, on their own two feet. Both on your command and on their own initiative.

### Part 1 — Player-Driven Actions

Through natural conversation, any NPC can:

- **Schedule meetings, fetches, and deliveries** for any future time — *"at sunset"*, *"tomorrow morning"*, *"in three hours"*
- **Travel** to named locations, relative directions, or anywhere the game world has a door
- **Fetch** people and escort them back to you on foot
- **Deliver messages** to anyone — with optional meeting requests that schedule the recipient to travel
- **Search** for someone alongside you, traveling together

### Part 2 — Dungeon Master (AI-Driven Stories)

Without any player input, NPCs autonomously:

- **Seek you out** over unfinished business, old friendships, or something they overheard
- **Share gossip** with nearby acquaintances, remembering who actually told them
- **Ambush you** for real grudges — with stealth approach, combat, and a yield system
- **Secretly follow you** out of obsession until caught
- **Deliver messages** from NPCs who can't come themselves
- **Offer quests** — bounty hunts, rescue missions, item retrieval, and **faction war battles**
- **Interact with each other** independently — arguments, deals, whispered conspiracies

### Part 3 — Faction Politics

A living political system where 9 factions (configurable) scheme, trade, and wage war:

- **Political DM** generates events every 6 game hours — trade deals, espionage, border skirmishes, assassinations, war declarations, and surrenders
- **Player standing** with each faction rises and falls based on your actions — fight for a faction, betray them, commit crimes in their territory
- **Faction wars** with morale, army strength, off-screen battles, and **player-present battles** with 5 waves of spawned soldiers (22 per side)
- **Faction quests** — when your standing is 40+ with a faction, they call on you for combat missions, rescue operations, and full-scale battles that affect war outcomes (battles you happen upon: you join automatically at standing 20+)
- **Political awareness** — NPCs know about recent political events and react to them in conversation
- **In-game dashboard** (Magelight UI) with a Politics tab showing all faction relations, active wars, and player standings

### Part 4 — The Living World (4.0)

People you know get on with their lives while you are away:

- **Unfinished business** — NPCs ask things of you in conversation, and you answer in your own words. What they ask (find someone, bring an item, speak with someone for them) is where a story begins: it goes to the story writer with the reason they gave, and they come back to it with an offer, or it stays talk. Asking to be taken somewhere is a request of its own: they walk with you, the journal keeps it with a marker, and it can change course as you talk. How it ended is remembered, and heard of in their hold.
- **Followers left behind** live lives of their own, each by who they are: a stay at an inn (as a guest, or earning their keep there in their own way), an adventure, a trip, home for a while, and you can come upon them later.
- **A director that waits for a reason** — each candidate is judged on their own memories; nobody comes without a real reason of their own, and moments wait for a good time (arriving in a town, waking up, leaving a dungeon).
- **Group travel** — "Lydia, Uthgerd, wait for me at the Bannered Mare" sends them together.

See [The Living World](#the-living-world-40) below. At "Classic" everything stays as in 3.8.

**One political timeline per playthrough:** `IntelEngine-<id>.db` is one database shared by all saves in that playthrough, not a separate database per save. Loading an earlier save permanently removes later political events, wars, battles and standing history, and re-opens wars that ended after that save (`CleanupFutureEvents`). To keep a later timeline, back up the database and its `-wal`/`-shm` companions with the game closed before loading an earlier save; the `.ess`/`.skse` pair alone does not preserve it.

**Political Engine bridge (3.8.0, optional, off by default):** switch on "Political Engine integration" in the MCM (Faction politics), on the dashboard's Settings tab or on SkyrimNet's plugin settings page (`politics.pe_integration` in `settings.yaml`). With it on, Political Engine API v3 supplies public campaign news and current-owner district sides to the Political DM. Initial attachment and loads do not replay news. “PE reactions move relations” in MCM/dashboard defaults on; off still records tagged reactions without their relation/player-standing deltas. IE's own politics, decay and battles remain independent. Existing user `settings.yaml` is preserved; the new key is `politics.pe_reactions_move_relations`.

No teleportation. No console commands. No hardcoded location lists. IntelEngine dynamically indexes every actor and location across every cell in the game — every inn, every home, every NPC is discoverable because the index is built from your actual load order.

---

## Scheduling — The Core Feature

The ability to coordinate NPCs across time is what sets IntelEngine apart. You don't just dispatch NPCs on errands right now — you plan ahead, and the world follows through.

### Schedule Meeting

> *"Meet me at the Bannered Mare at sunset."*
> *"See you at Dragonsreach tomorrow morning."*
> *"Let's meet at the Western Watchtower in three hours."*

NPCs understand natural time expressions:

| Expression | Resolves To |
|---|---|
| dawn, sunrise | 5-6 AM |
| morning | 8 AM |
| noon, midday | 12 PM |
| afternoon | 2 PM |
| evening | 6 PM |
| sunset, dusk | 7-8 PM |
| night | 10 PM |
| midnight | 12 AM |
| "in 2 hours", "in half an hour" | Relative to current time |
| "tonight" | This evening |
| "tomorrow" | Tomorrow morning |

**Early departure** — NPCs calculate travel time based on distance and depart early enough to arrive before the scheduled hour. A meeting at the Western Watchtower means leaving Whiterun well before sunset — the system estimates the walk and builds in a buffer.

**Natural arrival** — The NPC waits at the meeting point, idling naturally — sitting, leaning, looking around. When you arrive, the meeting is live. Walk away, and it ends. No "press E to end meeting." Just proximity, and a visit clock in the background: a visit that goes on for six game hours ends by itself.

**No-shows are remembered.** If you never arrive, the NPC waits until their patience runs out (configurable, default 5 game hours), then leaves. They remember you didn't show — and it colors future interactions differently than a meeting that went well.

**Lateness is tracked.** The NPC knows if they arrived late (pathfinding trouble, long distance). You know if the player was late. The meeting outcome — success, late arrival, or no-show — persists in the NPC's memory.

### Schedule Fetch

> *"Go get Ysolda after sunset."*
> *"Bring me Nazeem tomorrow morning."*

The NPC stays where they are now. When the departure window arrives, they travel to the target, escort them back to you on foot, and the fetched person lingers nearby until you walk away, or until the visit has run its time (about two game hours, never in the middle of a conversation).

### Schedule Delivery

> *"Tell Adrianne after sunset that the shipment is ready."*
> *"Send word to Jarl Balgruuf tomorrow morning."*

A message delivered at the right time. If the message includes a meeting request — *"tell him to meet me at Dragonsreach tonight"* — the recipient is also scheduled to travel there.

**Up to 10 tasks** can be scheduled simultaneously across all NPCs.

---

## Immediate Tasks

### Go To Location

> *"Go to the Bannered Mare."*
> *"Head upstairs."*
> *"Wait outside."*
> *"Leave."*

Send any NPC to a destination right now. The location resolver understands:

- **Named places** — Whiterun, Dragonsreach, Bannered Mare, the Drunken Huntsman
- **SkyrimNet Named Places** — places defined in SkyrimNet's Named Places, such as a "Kitchen", matched by exact name first (needs SkyrimNet v1.0.0-rc1 or newer)
- **Relative directions** — upstairs, downstairs, outside, inside, the back room
- **Fuzzy matching** — typos and partial names still resolve (*"Bannred Mare"* finds the Bannered Mare)
- **Contextual resolution** — *"go upstairs"* scans doors by Z-axis, *"go outside"* identifies exterior doors

Three travel speeds — **walk**, **jog**, or **run** — chosen based on urgency. New tasks automatically replace the current one — you don't need to cancel before redirecting, just speak and the NPC adapts.

### Fetch Person

> *"Go get Adrianne and bring her here."*
> *"Fetch Nazeem."*

The NPC walks to the target — **anywhere in Skyrim** — has a brief exchange, and escorts them back on foot. Ask someone in Whiterun to fetch an NPC living in Riverwood, and they'll walk the road, find them, and walk back together. The target doesn't need to be nearby, loaded, or even in the same hold. IntelEngine's C++ NPC index locates actors across the entire game world, including unloaded cells.

When they arrive, the fetched person **lingers naturally** — sitting on furniture, leaning against walls, idling in place. They behave like someone who was asked to come over, not a mannequin planted in front of you. They stay as long as you're nearby, for about two game hours (longer while you are talking, six at the most). Walk away, and they return to their routine.

NPC names are matched with **typo tolerance** — Levenshtein distance matching means *"Adiranne"* still finds Adrianne. Failed searches return suggestions.

### Bring Them, Then Meet Me

> *"Find Maren in Falkreath, then meet me with her at the docks."*
> *"Take these two to the mill, then meet me at the inn."*

One order with two halves. Either somebody is found and waits **with whoever you sent** at the place you name, or up to three people are taken somewhere and let go there (or told to wait), and only the one you sent comes on to meet you. Both places are settled when you give the order, so it doesn't matter where you go in the meantime. Everybody named is asked for themselves. Whoever is busy, isn't there or won't come is named, and the rest go. If nobody comes, whoever you sent keeps the meeting and tells you why. An unclear name, place or hour is asked back before anybody sets out.

### Ask People to Come

> *"Ask Maren, Orvald and the steward of Riften to meet me at the inn tomorrow evening."*

Whoever you send goes from one to the next and asks each whether they'll come; people who stand together are asked together. You're asked once, for the whole round. Nobody is brought and nobody is promised: everybody answers for themselves from who they are and what they remember of you, and only a clear yes goes into the schedule. Whoever says no stays where they are. In your hearing they answer aloud, and of the others your messenger tells you when they're back.

Up to ten people on one round, by name or by office and hold ("the jarl of Riften"). An unclear name, place or hour is asked back before anybody sets out. Whoever a quest holds, who has another appointment or for whom the schedule has no room isn't asked, and you're told. Nobody is asked twice for the same meeting. Everybody who comes makes their own way.

### Deliver Message

> *"Tell Jarl Balgruuf about the dragon sighting."*
> *"Warn Adrianne that trouble is coming."*
> *"Go tell Alvor to meet me at the Bannered Mare in two hours."*

The NPC carries your words to the recipient face-to-face — **across any distance**. Send a messenger from Solitude to Riften, and they'll make the journey. The recipient **remembers** what was said, who sent it, and who carried it — information that persists in their character context for future conversations.

If the message includes a meeting request, the recipient is automatically **scheduled to travel** there at the specified time. One command chains a delivery into a meeting.

Messengers optionally **report back** to you after delivery (configurable via MCM).

### Search For Actor

> *"Take me to Ysolda."*
> *"Help me find Nazeem."*

Unlike Fetch — where the NPC goes alone — Search means you travel **together**. The NPC leads, you follow. If you fall behind, they **pause and wait** for you to catch up before continuing.

---

## Mid-Task Control

### Change Speed

> *"Hurry up." / "Run!" / "Pick up the pace."*
> *"Slow down." / "Walk." / "No rush."*

Adjust an NPC's travel pace on the fly — walk, jog, or run — without interrupting their current task. Out of earshot, a click does it: **Shift+7 → Tasks** has Walk, Jog and Run on the card of whoever is travelling, fetching somebody or carrying a message for you. Out of your sight it counts as well: at a run, the rest of the way there takes half as long as at a walk.

### Cancel Task

> *"Stop." / "Wait." / "Hold on." / "Come back."*

Immediately halts the NPC's current active task. Scheduled tasks are unaffected — those still fire at their appointed time.

On SkyrimNet builds with Actions V2 your word counts right beside them, from the moment they set off. On older builds they have to be a little way off (about 11 to 35 metres) and at least 45 seconds into the task, so that nobody drops an errand on their own. The dashboard cancels a task at any time.

---

## Navigation Intelligence

### Dynamic World Indexing

IntelEngine does not use static location lists or hardcoded cell names. On game load, the native C++ SKSE plugin **dynamically indexes every actor and every location** across all loaded cells in your game — including mod-added content. Every inn, home, dungeon, shop, and NPC is discoverable because the index is built from your actual load order at runtime. If a mod adds a new tavern to Whiterun, IntelEngine can dispatch NPCs there.

### Cross-Cell Travel

**Every task in IntelEngine works across the entire game world.** Send an NPC from Riverwood to Riften. Schedule a meeting in Solitude while you're standing in Windhelm. Dispatch a messenger from Whiterun to deliver words to someone in Markarth. NPCs navigate using Skyrim's native AI pathfinding — they walk through doors, cross cell boundaries, traverse the open world between holds, and arrive at their destination on foot. The game engine handles the routing. IntelEngine provides the destination and the intent. There is no range limit.

### Semantic Location Resolution

The destination resolver processes spatial language beyond named locations:

| You say | What happens |
|---|---|
| "Go upstairs" | Scans doors by Z-axis, finds upper floors |
| "Go outside" | Identifies exterior doors in current cell |
| "Go to the back room" | Resolves interior spaces behind the main area |
| "Leave" | Finds the nearest exit |
| "Go to the inn" | Fuzzy-matches against dynamically indexed locations |

> **Note:** Upstairs/downstairs resolution relies on door Z-axis positions, which Skyrim's cell design doesn't always make reliable — some interiors place doors at unexpected heights or use single-level layouts with misleading geometry. Named locations and exterior/interior directions are consistently accurate.

### Stuck Recovery

Skyrim's pathfinding sometimes fails — doors won't open, navmesh gaps block the path, or geometry traps an NPC. IntelEngine monitors positions continuously through native C++ polling and responds with escalating recovery:

1. **Soft recovery** — re-evaluates AI packages, giving the engine another chance
2. **Progressive teleport** — nudges the NPC incrementally toward their destination, with decreasing distances on each attempt
3. **Safety timeout** — force-completes the task after extended time to prevent permanent soft-locks in unloaded cells

**Locked doors** are a common edge case — an NPC dispatched to fetch someone at night may find their target behind a locked home door. When the NPC can't reach the target and gets stuck at the entrance, the stuck detection system catches the stall, escalates through recovery, and if all else fails, narrates the failure so the NPC doesn't silently hang forever.

### Departure Verification

When an NPC is supposed to leave a location, IntelEngine verifies they actually moved from their starting position. If they're immobilized — locked door, blocked path, obstructed AI — recovery escalates before the task is abandoned.

---

## NPC Memory — Awareness Prompts

IntelEngine injects eight **SkyrimNet bio submodules** into every NPC's character bio. These render live game state as natural-language context the AI sees on every dialogue cycle. NPCs don't just execute tasks — they **know** what they've done, what they're doing, and what they've committed to.

### Task Awareness
NPCs know their current task — *"traveling to Dragonsreach"*, *"delivering a message to Nazeem"*, *"returning with Adrianne"* — and maintain a timestamped history of completed tasks. *"I fetched Ysolda earlier today. Delivered a message to the Jarl yesterday."*

### Schedule Awareness
NPCs know their commitments — *"I'm meeting someone at the Bannered Mare this evening"* — and how long until departure. Active meetings, pending schedules, and en-route status are all visible to the NPC's AI.

### Meeting Outcomes
NPCs remember how meetings went. Did the player show up on time? Late? Not at all? Was the NPC themselves delayed? These outcomes persist — a no-show is a different memory than a successful rendezvous, and NPCs can reference either in future conversations.

### Received Messages
When a message is delivered, the recipient retains who sent it, who carried it, what it said, and when it arrived. This information stays in their character context so they can react naturally — *"Farengar told me about the dragon sighting. That was your warning?"*

### Known Facts
Everything the NPC learned through story events — gossip heard, ambush outcomes, stalker catches, quest results. Displayed with natural time references: *"just now"*, *"earlier today"*, *"a few days ago."* Everybody keeps the last ten, and the oldest makes room for the newest.

### Gossip Network
Both rumors the NPC has heard (and from whom) and rumors they've shared (and to whom). Creates a visible web of social information — *"Ysolda told me that Nazeem was seen lurking near the warehouse."*

### Political Awareness
NPCs know the recent political events, wars and faction standings that concern their own faction (or the territory they are in). Leaders and members see their faction's events; public events reach everyone; secret ones only reach the factions involved. Faction members also know how their faction views you.

### Arrival Purpose
When an NPC has travelled to find you, they remember why they came, so their first words are about that errand.

---

## Concurrency & Persistence

- **5 simultaneous active tasks** — five NPCs traveling, fetching, or delivering at the same time, each tracked independently
- **10 scheduled tasks** — queued for future execution across all NPCs
- **Save/load safe** — active and scheduled tasks survive saving and reloading; AI packages are reconstructed on game load
- **Independent recovery** — each task slot has its own stuck detection, departure verification, and deadline tracking
- **Follower-aware** — follower NPCs are temporarily released for task execution and restored to your service when they return

---

## MCM Configuration

Four pages in the SkyUI Mod Configuration Menu:

### Active Tasks
Real-time view of all 5 task slots — what each NPC is doing, where, and current status. Clear individual tasks or reset everything. Beside them stands the key that opens the dashboard.

### Scheduled Tasks
View all pending scheduled tasks with times and targets. Cancel individually or clear all.

### Settings

Every setting has one name: the MCM, the dashboard's Settings tab and SkyrimNet's plugin settings page call it the same. Two things differ by place. On the dashboard a unit stands beside the value instead of in brackets ("Check interval", 3 game hours). Under a heading that says what its switches are, they carry the rest of the name: "Story type: an ambush" on SkyrimNet's page is "An ambush" under "Story types".

| Setting | Default | Range | Description |
|---|---|---|---|
| Debug messages | Off | On/Off | Shows what IntelEngine does as notices on screen (the Papyrus log has it either way). |
| NPCs on a task at once | 5 | 1-5 | How many NPCs can be active at once |
| Wait at a destination (game hours) | 48 | 6-168 | How long an NPC you sent somewhere waits there for you |
| Visit ends when you walk away (units) | 800 | 300-2000 | How far you walk before an NPC who stayed with you after a task goes back to their own day |
| Ask before starting | Everyone | Disabled / Followers only / Everyone | Set per action. The question is a bar at the bottom of the screen and the game goes on (since 4.2: before, it paused the game, and only followers were asked about by default): say your answer, or press Home to choose with keys, mouse or pad. "Not now" is told only to the one who asked, in a friendly way; "Say nothing", or no answer within 30 seconds, leaves it without a word. Not asked at all: a journey that is only a companion's own idea while they are with you (since 4.3), which stays talk. With SkyrimNet 1.5.0, people who don't follow you also deliver a message, fetch or escort somebody without this question, because SkyrimNet checks by itself that they agreed; `AskAfterActionCheck=always` under `[General]` in `IntelEngine.ini` (beside IntelEngine.log) brings it back. Director actions never ask |
| What followers can be asked to do | All on | On/Off per action | Off: that action is refused for your active followers, without a prompt |
| Report back after a delivery | On | On/Off | Messengers narrate delivery completion |
| Travellers ride their own horse | On | On/Off | Whoever has a horse of their own close by rides to where you send them |
| Wait for you at a meeting (game hours) | 5 | 1-12 | How long NPCs wait at meeting spots |
| On time until (game hours late) | 0.5 | 0-2 | Arriving within this time after the agreed hour still counts as on time |

The two per-action groups list the actions in plain words: Go somewhere (GoToLocation), Deliver a message (DeliverMessage), Fetch someone (FetchPerson), Escort someone (EscortTarget), Search for someone (SearchForActor), Arrange a meeting (ScheduleMeeting), Fetch someone later (ScheduleFetch), Deliver a message later (ScheduleDelivery).

### Hold Restrictions
How far each kind of story may reach for its NPC ("Stories: how far NPCs travel" on SkyrimNet's page): No restriction, Same hold (civilians / except followers / everyone), or Same town (civilians / except followers / everyone). The defaults differ by kind: Someone comes to see you, An ambush and Someone follows you unseen: same hold (civilians); Someone brings a rumor: same town (everyone); A message is delivered: same hold (except followers); A meeting on the road and Someone has work for you: no restriction.

### Story Tuning

| Setting | Default | Description |
|---|---|---|
| Stories | On | The Story Engine itself: the Dungeon Master |
| Check interval (game hours) | 3 | How often the Dungeon Master evaluates the world (0.5–168). Only at Classic; otherwise "How often something happens" sets the pace |
| Long absence (days) | 3 | After this many days without meeting you an NPC becomes a candidate; one who has just come to you is left alone for at least as long (1–14) |
| Longest journey (days) | 1 | How long a story NPC stays on the road before being brought to the end of the journey (0.25–3) |
| Move a stuck traveller along | On | A story NPC who cannot get on is placed further along, out of your sight; off, they give up |
| NPCs sent into dangerous places | Block civilians only | Who can be dispatched to dangerous areas (Allow all NPCs / Block civilians only / Allow followers only / Block all NPCs) |
| NPCs sent into your home | Allow all NPCs | Who can visit when you're at home (the same four) |
| Quest expires after (days) | 1 | A quest you were offered and did not finish ends after this many days (1–30). A story of the town says in its offer how long it waits |
| NPCs visit and talk to each other | On | What NPCs do among themselves, with its two kinds (one NPC goes to see another, gossip passed on), a check interval (1.5 game hours) and a rest per NPC (24 game hours) |

### Story types

One switch per kind of story. The switch carries a name in plain words; the Director tab, the notices and the log use the type's short name.

| Switch | Type |
|---|---|
| Someone comes to see you | Seek Player |
| Someone brings a rumor | Informant |
| A meeting on the road | Road Encounter |
| A message is delivered | Message |
| Someone has work for you | Quest |
| An ambush | Ambush |
| A faction's patrol hunts you | Faction Ambush |
| Someone follows you unseen | Stalker |

---

## In-Game Dashboard

The dashboard and choice windows use [Magelight UI](https://github.com/Severause/MagelightUI) **1.7.1 or newer**. The installer includes Magelight 1.12.5. Select it only if your modlist lacks Magelight UI. The dashboard pauses Skyrim while open. The default choice bar leaves the game running.

#### UI credits

[Magelight UI](https://github.com/Severause/MagelightUI/tree/v1.12.5) and [Phantasm](https://github.com/Severause/Phantasm/tree/v1.4.0) by Severause. The bundled Phantasm was compiled from the author's v1.4.0 tag.

Ultralight (c) 2026 Ultralight, Inc. All rights reserved. Ultralight is a trademark of Ultralight, Inc. Please see the accompanying NOTICES.md for full text. The file ships as `SKSE/Plugins/Magelight/license/Ultralight-NOTICES.md`.

#### Choosing the UI components

On **Dashboard and character previews**, a box starts checked only where your mod manager reports the component as missing, and unchecked wherever it cannot tell. Leave any component your modlist already supplies unchecked. Update standalone copies separately and keep your Phantasm.ini settings.

| If your modlist already provides | Check these boxes |
| --- | --- |
| Both components | Neither |
| Magelight UI only | Phantasm if you want live 3D previews |
| Phantasm only | Magelight UI for the dashboard and choices |
| Neither | Magelight UI, plus Phantasm if you want 3D previews |

The installer includes Magelight UI 1.12.5 and Phantasm 1.4.0. When upgrading, disable the old IntelEngine first. In Vortex, deploy that change. If the outgoing copy was the only source of a component you need, select it again. Use a fresh folder or Replace. SeverActions 4.9.5 and later no longer supply these components.

The [optional Windows profile check](fomod/RuntimeCheck.md) can add version advice to a separate installer ZIP. In that copy a missing component starts checked, an installed one unchecked.

**IntelEngine's windows** appear at the bottom of the screen for story offers, decisions, knocks, tasks and calls to arms. Play continues while the bar is visible. You can also speak your answer when someone is listening. If time runs out, an offer is neither accepted nor declined and a task is not approved.

**Desktop.** Hold the arrow shown on the answer or the corresponding D-pad direction until the bar fills. If these controls conflict with gameplay, the window takes focus instead. Home gives the bar keyboard and mouse focus. Use arrows and Enter, 1–3 or a click. Escape returns focus to the game. The dashboard setting **Answer windows by** can also switch to a window that pauses desktop play.

**VR.** Hold the button shown on your answer for 0.7 seconds. On the stock Oculus layout the two choices use X and B. A third choice adds Y in the middle. IntelEngine checks your current Skyrim mappings for menu shortcuts each time a bar opens. Controls shared with movement, combat, activation or other gameplay actions are excluded. SteamVR overrides and mods that read the hardware directly may be invisible to this check. When there are too few safe buttons, point at your answer or speak where available. VR keeps running in either answer mode.

While the bar is waiting, short taps of the displayed buttons cancel the hold and do not open their menus. Opening another menu gives that menu priority. After the bar closes, release any button you were holding. The next press works normally. The mod never rewrites your bindings.

**Settings.** In `IntelEngine.ini` under `[General]`, `ChoiceHoldVR=auto` selects menu controls by default. If an existing file contains `ChoiceHoldVR=0,0,0`, it keeps pointer mode until you change it to `auto`. Explicit numeric button codes are also preserved. `ChoiceHoldMs=700` sets the duration in milliseconds and 0 disables holds. `ChoiceHoldKeys` and `ChoiceHoldPad` set desktop buttons. `ChoiceKey=199` is Home. `ChoiceFocus=1` gives the bar focus when holding is unavailable and 0 waits for the focus key. `ChoicePause=1` forces the legacy window. `ActionFormat` accepts `auto`, `1` or `2` for SkyrimNet's action format.

Press **Shift+7** while Skyrim has focus, or use the hotkey you configured. Release any held keys after returning to the game. Escape closes the dashboard. If another mod owns keyboard input, finish with that window first.

**The size of the dashboard.** **Full screen** at the top lets the dashboard fill the whole screen, **Exit full screen** brings the smaller panel back. It opens the way you left it. The letters keep their size either way: **Settings → Dashboard → UI Scale** makes them larger or smaller. Escape closes the dashboard from both.

If the dashboard is unavailable, check IntelEngine.log. Update your standalone Magelight UI if needed, or select the bundled copy if yours is missing. Restart Skyrim. Older UI host preferences are ignored.

**World → Map** shows your current and former companions on a chart of Skyrim or Solstheim. The chart reads actor positions when you open or refresh the dashboard. A location marker can stand for a building or town, and positions for unloaded actors can lag behind their journeys. Select a pin or a name, then choose **Track in journal** to follow that person with a Miscellaneous objective. One person can be tracked at a time. Finding them clears the reminder. **Stop tracking** cancels it without changing their routine.

**The relief map and character previews.** Select a person to see their latest known activity. Zoom in and drag to explore nearby terrain. When the game has their model loaded, the map can show a live full-body view. This uses Phantasm and Magelight GPU texture images. Keep your standalone renderer if installed. Opening the map leaves NPCs on their current schedules. The information you see here stays private to you. Use the controls below the portrait to turn the view or zoom. They appear while Phantasm is showing a live image.

**How they know.** Open **World → Timeline**. Expand **How word spread** beneath a rumor to see who told you. **Show everything (spoilers)** adds the routes through other holds, private talk and who was asked the way to your home. Arrows show the direction information traveled. A refusal appears as text. Older saves can have gaps because earlier builds kept fewer details.

**A private invitation.** Someone you invited can ask a friend who has been to your home for directions. Trust and past exchanges matter. If the friend declines, the visitor can try another person on a later day. The directions apply to that invitation alone. Whoever you told of the house yourself needs nobody's directions to it. Neither person learns who is inside the house. A companion who actually accompanied you inside can remember the address.

**A missed visit.** Some visitors leave a handwritten note or letter outside a home they know. You can read it there or take it with you. Silence can lead to a note. Sending a visitor away ends that attempt. A person you invited may also call while you are away. A writer can ask about the visit later, but has no way of knowing whether you read the paper. Reading a note tied to an offer can bring the conversation forward when you meet. You still decide whether to help.

**Answering an offer.** Choose **Ask me later** to leave the matter open for another meeting or **No, thanks** to turn it down. You can also answer aloud or in chat. For some new stories you can agree on a modest change in the cash reward. Give a clear price, such as “I'll do it for 150 gold.” The other person has to agree to the same amount. Ambiguous or unsupported terms leave the decision with you. The initial price check understands English with digits and gold or septims.

Change the dashboard hotkey in the dashboard's Settings tab or on the SkyrimNet settings page (click Save); both apply immediately. The first page of the MCM shows the key.

### Tabs

**Tasks** — Live view of all active and scheduled tasks. Cancel individual tasks, see agent names, destinations, task types, speeds, and scheduled meeting timing ("in ~3h", "very soon", "overdue"). An IE packages section lists NPCs running IntelEngine AI packages (travel, sandbox, stalk) without a task slot; remove packages from stuck NPCs directly.

**Story** — Toggle the Story Engine and individual story types on/off. See the active dispatch, next DM check-in timer, NPC social activity, active quests, and a log of recent NPC-to-NPC interactions.

**Politics** — Active wars, faction relations, your standing with each faction, the factions themselves and a log of recent political events.

**Director** — Manual Dungeon Master controls. Dispatch any story type to any NPC with full parameter fields (informant gossip, quest locations, message content, etc.). Execute any of the 11 player-driven actions directly on loaded NPCs with guided field hints and required-field validation. **Generate** fills a form from nearby NPCs and factions; it is experimental, and small models (e.g. 4B) fill fields unreliably, so review drafts before dispatch.

**Actions** — Turn each IntelEngine AI action (and other mods' actions) on or off for the AI. Director Action Execution is not affected.

**Settings** — Full parity with the MCM. Every setting has a description hint. Includes plugin configuration (blocklists, LLM overrides, dashboard hotkey) read from `settings.yaml`.

### How It Works

The dashboard communicates through a shared C++ host bridge and existing Papyrus ModEvents. All JSON is built with `nlohmann::json` for proper escaping. Papyrus reads live quest properties and pushes comprehensive JSON snapshots. Remove Packages and Execute Action retain exact decimal-string actor FormIDs, including high-bit IDs.

Accepted Director submissions show an on-screen notice; rejected ones show the reason and keep the form open. The dashboard does not close on submission.

---

## Architecture

IntelEngine operates as two tightly integrated layers, with a third connecting it to SkyrimNet's AI:

**SKSE Native Plugin (C++)** — high-performance backend that runs outside Papyrus:
- **Dynamic world indexing** — scans all cells and actors on game load, building searchable indexes from your actual load order rather than static lists
- **Location resolution** — unified resolver handling named locations, semantic terms, fuzzy matching, and spatial analysis (door scanning, Z-axis direction, furniture detection)
- **NPC search** — name matching with Levenshtein distance tolerance, partial matching, and suggestion fallback
- **Time parsing** — natural language to game-hour conversion for scheduling
- **Stuck & departure detection** — native position polling at engine speed, independent per task slot
- **Cell analysis** — door enumeration, exterior/interior classification, directional scanning
- **Dashboard bridge** — C++ bridge for Magelight UI with thread-safe C++/Papyrus event routing and JSON state serialization

**Papyrus Scripts** — game engine integration:
- AI package management (travel, sandbox, and escort packages at three speed tiers)
- Slot-based task state machine with dual persistence (runtime arrays + StorageUtil)
- Schedule monitoring with distance-based early departure calculation
- Save/load recovery with full package and linked-ref reconstruction
- MCM management interface

**SkyrimNet External Bundle** — IntelEngine's 11 AI-selectable actions, three category containers, five custom LLM prompts, and eight character-bio submodules ship under `SKSE/Plugins/SkyrimNet/external/galanx.intelengine/`. Action identities and Papyrus entry points remain unchanged.

**SkyrimNet Plugin Configuration** — IntelEngine's LLM variant, settings schema, generated `settings.yaml`, and user-editable `factions.yaml` remain under `SKSE/Plugins/SkyrimNet/config/plugins/IntelEngine/`. This configuration path is separate from the Beta 25 external content bundle.

**Extra faction files (`factions.d/`)** — besides `factions.yaml`, IntelEngine loads every `factions.d/*.yaml` next to it (`SKSE/Plugins/SkyrimNet/config/plugins/IntelEngine/`), in filename order. A faction whose `id` already exists is replaced whole; a new `id` is added. A relation for the same pair replaces the earlier one. A broken file is skipped with a log warning. If a file's first line is `requires: political_engine`, it loads only when Political Engine is installed and its integration setting is on (it is off by default); IntelEngine ships `political_engine.yaml` this way. Edits are whole-faction only: copy the full faction into your file to change it, because single fields cannot be overridden. A faction may set an optional `pe_side: 0-3` (Political Engine side: 0 Independent, 1 Empire, 2 Stormcloaks, 3 Aldmeri Dominion); without it the Imperial, Stormcloak and Thalmor engine factions map to 1, 2 and 3.

```yaml
# factions.d/zz_my_changes.yaml  (files load in name order: this one has to come after political_engine.yaml to change PE_Whiterun)
factions:
  - id: "PE_Whiterun"
    name: "Whiterun (mine)"
    type: "political"
    hold: "Whiterun"
    leader_names: ["Balgruuf the Greater"]
```

---

## IntelEngine writing model

The recommended installer option sets up **Gemma 4 31B** for IntelEngine on your existing provider. Fateless uses `fateless/gemma-4-31b` and OpenRouter uses `google/gemma-4-31b-it`. Other SkyrimNet tasks and custom IntelEngine choices stay in place. Choose **Keep SkyrimNet routing** to skip automatic setup. Both options include the calibrated prompts.

Each quest is written in three drafts at the same time. Every draft is held to the rules of the game, short questions choose the best of those that hold, and your own lines are then put into words by what you know at each step. With Gemma 4 31B that is 16 to 20 requests and about one US cent a quest at list price, see [what it costs](FAQ.md#how-much-does-it-cost-in-tokens). No stronger model is needed. If you want one all the same, an optional last reader can go over each finished quest, see [the last reader](FAQ.md#can-a-stronger-model-check-the-quests).

For an upgrade, a manual install or a mixed-provider setup, see [which model should write the stories](FAQ.md#which-model-should-write-the-stories).

### Model notes for 4.4

Gemma 4 31B is the recommended story model. DeepSeek V3.2 was less reliable at proofreading quests and taking story notes. The two Fateless decision services have not both been verified directly for all seven templates. Jev was tested separately on OpenRouter. A late filter for misleading rumors also changed the code behind one test record. That record is awaiting a fresh check across four models.

**For contributors: a changed prompt is a new prompt.** Whatever changes what a model reads from IntelEngine is tried again before a release on Gemma 4 31B, DeepSeek V4.1 Flash, DeepSeek V3.2 and Claude Sonnet 5.6. That goes for a prompt's text, a file it includes, its `_chat` form and its form under `decisions`, the lines a script or the DLL adds, and a prompt that is added or removed.

- Say in the pull request which prompts you touched and why. A small change counts too. Line ends and comments do not.
- The trial uses invented people and talks, and some cases the wording was not fitted to. Nobody's own game goes into it.
- It is run in development, never by the installer, by a build or while somebody plays, and it costs you nothing: you need not run it yourself. A release waits until every model's results for the present words are in. What could not be tried is named as open, never as passed.

## Story Engine — The Dungeon Master

The Story Engine is Part 2 of IntelEngine. Every few in-game hours, an LLM Dungeon Master observes the full world state — your location, time of day, NPC memories and relationships — and decides if something should happen. World facts shared by every candidate are shown once, while each NPC's additional knowledge remains attached to them for silent fact-checking. No random dice rolls. Every event is grounded in the actual history of your playthrough.

Ten story types, each individually toggleable via MCM:

- **Seek Player** — NPCs travel to find you because of unfinished business, old friendships, or something they overheard. Forgotten friends don't stay forgotten — NPCs you haven't seen in a while are more likely to come looking.
- **Informant** — NPCs approach with real gossip traced to actual game events. The chain of who told whom is tracked.
- **Road Encounter** — You cross paths with NPCs traveling on their own business. Exterior only. They have their own destination.
- **Ambush** — Hostile NPCs with real grudges stalk and attack you. Stealth or charge variants. Beat them and they yield — talk, kill, or walk away.
- **Faction Ambush** — A faction that is hostile to you (standing -40 or lower) sends a patrol of 3–7 soldiers to waylay you on the road. Exterior only.
- **Stalker** — Romantically obsessed NPCs secretly follow you until caught. No combat — the emotional confrontation is the payoff.
- **Message** — Couriers deliver verbal messages from NPCs who can't come themselves, with optional meeting invitations that schedule the sender.
- **Quest: Combat** — NPCs ask you to clear enemies from a location. Guide option (they jog with you) or go alone with a map marker. Bandits, draugr, or dragons.
- **Quest: Rescue** — NPCs plead for help rescuing someone who's been taken. The victim is pre-placed deep inside the dungeon before you enter — restrained in prisoner furniture when available, or found injured in the boss room. The compass guides you through the dungeon to them.
- **Quest: Find Item** — NPCs send you to retrieve a specific item from a dungeon. A quest chest is placed at the boss room with a guardian enemy. The compass points directly at the chest.
- **NPC Interaction** — Two NPCs interact independently of you. Arguments, deals, training, whispered conspiracies. Happens whether you're watching or not.
- **NPC Gossip** — Once two people have spoken, the story can stop there or spread through nearby acquaintances. Calm, Normal and Lively allow up to three, four or five people in the whole chain. Only the original exchange adds long-term SkyrimNet memories.

**Background events in SkyrimNet History — implemented, pending live acceptance:** persistent `intel_social` and `intel_story` schemas categorize executed NPC interactions, gossip exchanges and story/seek/informant outcomes. Matching generic memories are replaced rather than duplicated; travel proposals, rejections and cooldown blocks do not emit these types. SkyrimNet's existing automatic-audience distance/configuration filters still apply, so off-screen registration does not guarantee History retention. Politics remains in IntelEngine's Politics tab: SkyrimNet currently has no History-only sink excluded from NPC prompts/memory.

At the living-world levels (4.0, see below) the Dungeon Master no longer chooses from one prompt holding every candidate. Each candidate is first judged on their own, from their own memories, through SkyrimNet's decision model when one is set up: how strong a reason of their own they have to act now, and which kind of moment fits. The code picks one, and the Dungeon Master writes that one moment. Nobody with a real reason means no moment.

Every event injects facts into NPC bios that persist and influence all future dialogue. Message and quest courier facts/memories are recorded only after arrival passes the travel rejection checks; rejected pending quests do not publish quest facts or repetition history. The Dungeon Master prompt lists only enabled story types and guards long-absence seek-player guidance accordingly. Anti-repetition, type balancing, and per-NPC cooldowns keep stories varied and meaningful.

---

## The Living World (4.0)

The main settings under "Living world" (SkyrimNet's plugin settings page, the MCM's Settings page and the dashboard) decide how much of it you get:

| Setting | Choices | Default |
|---|---|---|
| How alive the world is | Classic (as before 4.0), Rumors (the world moves on and you hear about it), Lives (followers you left behind also live lives of their own) | Lives |
| How often something happens | Calm (about one notable moment every two game days), Normal (one a game day), Lively (two a game day) | Normal |
| Interruptions at bad moments | Never, If urgent, Realistic: whether someone may turn up during a fight, a conversation, a scene or a menu | If urgent |
| Quest NPCs may move | Never, If important, Freely. Only quests with an objective in your journal count; the target of an objective you have open never moves | If important |
| Skipped time counts toward the pace | Off: waiting, sleeping and fast travel do not bring the next moment sooner; moments also take time actually played (eight minutes between two, four minutes in a town before a story of its own begins there, twenty minutes between two such stories). On: the game's clock alone counts | Off |
| A follower told to wait waits (days) | 1–120 | 30 |
| A follower left behind moves on (days) | 1–60 | 7 |

**Moments wait for a good time.** Arriving in a town or an inn, coming home, coming out of a dungeon and waking up are the moments the director looks for; the old clock remains as a fallback, paced the same way.

**Unfinished business.** What someone asks of you in conversation (`AskPlayerForHelp`) is answered in your own words: a yes or a no said to them counts, and a window asks only when you said nothing. Asked to take them somewhere, your yes opens an objective under Miscellaneous, "Unfinished Business", with a marker, and they walk with you. Asked to find someone, bring an item or speak with someone for them, nothing is noted at once (since 4.0.3): the asking goes to the story writer as the beginning of a story of the town, written, paced and offered like every other, and when no story can begin it stays talk. A meeting arranged in conversation is a request too. At most six are open, never two from one person. The journal watches for the deed (the person found, the item in your pack, the place reached, you back with them) and closes it: they pay what they offered, the item changes hands, and they remember it. You can turn a request down (`PlayerTurnsDownRequest`). While it is open, the one who asked can call it off, give more time, need it sooner, offer more gold or want something else (`ChangeWhatIAsked`); the one it was about can send an answer back through you or come along (`SendWordBack`). How it ended is heard of in the asker's hold.

**Followers left behind.** At "Lives", a follower you dismissed starts a life of their own after a while: a stay at an inn of the hold, an adventure at a dungeon (sometimes with another former follower), a trip to a town, or home for a while. What they do at the inn goes by who they are, read once from their bio: most are simply guests there; only those it suits work for bed and board, play and sing, hire out their sword, hunt, or live by a craft or by their wits; and someone with a post or a lord to go back to (a housecarl, a soldier) takes no work: they go home more often and are guests when you meet them at an inn. Every step happens where you cannot see it; they remember it, people may have heard of it, and when you come upon them they notice you. Taking them back ends it at once.

**Public pleas.** Ordinary people where you are can cry out for help to everyone around, then come over with the offer.

**Group travel and places.** Travel takes up to four companions who walk together at the leader's pace, as long as there is room for that many errands. Destinations can be places named in SkyrimNet: your own marks, a content pack's places, another mod's travel markers.

---

## Languages (4.0)

IntelEngine works in games of other languages, and in a game of one language whose people speak another (an English game with Albanian speech through SkyrimNet's translator, for one).

- **Names** of people and places are found as people say them: with a case ending, an article, an ending or a particle hung behind, in any script.
- **Language packs** are files in `SKSE/Plugins/IntelEngine/languages/`: one per language, tab-separated, with its words of time ("tomorrow", "in the evening"), of place ("home", "outside"), for "none", and the little words beside a name. Russian, German, French, Spanish, Italian, Polish, Japanese, Korean, Chinese and Albanian ship. To add a language, copy one and fill it in.
- **What you read** (notices, buttons, battle lines) can be translated: copy the lines you want from `_labels_template.tsv` into your language's pack and replace the third field. `{1}`, `{2}` stand for names. What a pack does not have reads English. The stories of a town are written in your language by the model.
- **Which language** is decided by itself: what you read by your game's language (also for translations the game never shipped, told by the script of its place names), what people speak by SkyrimNet's translator settings. "Language of journal and messages" and "Languages people speak" on SkyrimNet's plugin settings page and the dashboard override it.

Not tried yet in a game that is itself in another language; reports are welcome. Japanese, Korean and Chinese text in the journal needs a font that has the letters, as the game itself does.

## Planned Features

IntelEngine is under active development. The following features are planned for future releases:

- **Eliminate Target** — dispatch an NPC to kill a specific person. Assassinations, bounty hunting, or settling grudges — carried out autonomously across the world.
- **Lockpick Door** — send an NPC to pick a locked door, gaining access to restricted areas without doing the dirty work yourself.
- **Steal Item** — task an NPC with stealing something from someone's inventory or home. Risk and reward — their skill determines success.
- **Timeline-rewind notification — backlog, not implemented:** when loading an earlier save removes later political history (`CleanupFutureEvents` > 0), show a top-left `RE::DebugNotification` hint with the count, deferred until the load completes. Separate native feature, not part of the migration release.

---

## Compatibility

> **Warning: Overlapping SkyrimNet actions from other mods will cause conflicts.**
>
> SkyrimNet presents ALL registered actions to its AI when choosing what an NPC should do. If another mod provides its own travel, fetch, or cancel actions, the AI will see **duplicate options** — for example, two different "go to location" actions. It may pick IntelEngine's travel but the other mod's cancel, which won't work because each mod's cancel only affects its own tasks.
>
> **If you use another SkyrimNet mod that provides similar actions** (travel, fetch, deliver, cancel, etc.), you must **disable the overlapping actions** in either IntelEngine or the other mod. Each action YAML has an `enabled: true/false` flag — set conflicting actions to `enabled: false` in whichever mod you want to defer.

> **SkyrimNet Beta 25 / IntelEngine 3.5.1 migration:** IntelEngine content now loads from external plugin id `galanx.intelengine`. After upgrading, review its enablement and priority in SkyrimNet. Existing action names are unchanged, so per-action settings retain their keys, but should still be reviewed after the content-layer migration. Do not move or delete `config/plugins/IntelEngine`; it continues to own IntelEngine settings and faction configuration.

> **3.6.0 rendered-cache repair:** new rendered caches use delimiter-safe encoding. Fresh-new-game repair was verified on Skyrim 1.6.1170 and 1.7.104; eligible saves from IntelEngine 3.5.2 or earlier can use the offline converter below. Already-lost names/history cannot be recovered.
>
### How to convert an old save

For eligible SE/AE saves from IntelEngine 3.5.2 or earlier, or VR 1.4.15 saves from VR-capable IntelEngine 3.5.1 or earlier. Tested on one real 3.5.2 save per qualified SE/AE runtime and one real 3.5.1 VR fixture; older versions are format-gated, not separately tested. Fix mode does not read the IntelEngine version.

Rendered caches were first stored in IntelEngine 2.0.0; this history does not establish conversion testing on older versions.

The converter is a separate download, not part of the mod package: [IntelEngine-SaveConverter.zip](https://github.com/galanx/IntelEngine-GamePlugin/releases/tag/save-converter-1). Starting a fresh game does not require running the converter.

**Convert before loading an old save with 3.6.0.** Close Skyrim and keep the matching same-directory `.ess` / `.skse` pair together. Run `LegacyCacheMigration.exe fix --save "<path-to-save.ess>"`, or drag one ESS onto `Convert-IE-Save.bat` from the download. Fix mode accepts SKSE co-save format 1 with complete framing, exactly one PapyrusUtil owner and, when present, exactly one STRV v1 record. Tested conversion runtimes: **1.6.1170**, **1.7.104**, or **VR 1.4.15 / SKSEVR 2.0.12**. Skyrim 1.5.97 / SKSE64 2.0.20 conversion: untested. VR also requires a bounded `TESV_SAVEGAME` version-12 ESS header. Eligibility does not guarantee every legacy save qualifies.

VR 1.4.15 should work and is partly tested. A populated IE 3.5.1 VR save passed conversion: 14 facts, gossip and task-history caches were repaired, stored names were preserved, and caches, stored names and one generated bio survived two cold reloads and a roughly 21-minute soak. Displayed-name qualification remains partial: one unloaded NPC reported a generic role despite retaining its stored name and memory. An earlier fixture passed task recovery/progression; active-task deadline drift remains untested. This is not full VR or general old-save qualification. Expert VR `convert` still refuses because no historical VR PapyrusUtil provider hash is qualified; `inspect` alone grants no eligibility.

Only rendered-cache values are rewritten. Non-cache fields, including BEL-bearing task destinations and stored names, pass through byte-for-byte without normalization. If STRV is absent and the PapyrusUtil owner contains only recognized record types/versions, `fix` can publish a verified byte-identical cache-free pair; this is a copy, not a repair. Unknown records in that path or a present STRV with no eligible targets refuse.

Validation focuses on IntelEngine's rendered caches. Other plugins' blocks, including duplicate serialization IDs, and non-cache keys and values pass through byte-for-byte; their content does not disqualify an otherwise eligible save. This does not repair other mods' data. Duplicate PapyrusUtil owners or STRV records, ambiguous cache targets and incomplete framing still refuse. Every byte outside the cache values and their enclosing length fields is verified unchanged.

For Skyrim **1.6.1170**, the converter accepts **SKSE64 2.2.6, 2.2.7 and 2.2.8**, which the [SKSE release history](https://github.com/ianpatt/skse64/blob/v2.2.8/skse64_whatsnew.txt) associates with that runtime. Other runtime gates are unchanged; this is not a separate in-game acceptance test.

If the converter says the save path is not allowed (Reparse path rejected), your save folder is a link or junction (for example My Games moved to another drive, or OneDrive): copy the .ess and .skse pair to a normal folder such as Desktop\IE-convert and drag the .ess from there.

It preserves the originals in `<stem>_IEbackup/` and creates sibling `<stem>_IEconverted.ess` / `<stem>_IEconverted.skse` without replacing existing files. Exit **0** means both outputs were published; **2** is a usage, eligibility or safety refusal; **3** is an I/O, verification or publication failure. If the second rename fails, the first converted file may remain; do not load an incomplete pair. Install the complete repaired DLL, both affected PEX files and all three prompts before using the converted pair. Never load a converted save with 3.5.2 or earlier.

Do not repeat conversion or mix original and converted companions. Writer provenance cannot be proved from the save; BEL-to-space is owner policy. Rollback requires the original pair, matching old components and corresponding IntelEngine/SkyrimNet external-data backups; the converter backs up only the pair.

**If you skip conversion:** fixed templates interpret recognized literal percent escapes as controls (for example, `%0A` becomes a newline); `%250A` becomes literal `%0A` without recursion. This does not make native restoration of raw legacy saves safe. See the [API conversion record](https://github.com/galanx/IntelEngine-GamePlugin/blob/main/docs/DLL_API.md#player-fix-mode-how-to-convert-an-old-save) for exact decoder results and offline byte comparisons.

In the unconverted VR observation, the Travel task restored and progressed, but three of four original populated facts caches read back empty, the fourth only as a header, and both original rendered histories read back empty despite some raw history remaining. One earlier process crashed; its cause is unproven, and the evidence does not establish that it read the unconverted pair. A restored task is not evidence that skipping conversion is safe.

Both preserved legacy pairs reproduced their verified converted bytes through the unmodified shipped batch and production CLI with Skyrim closed, on ASCII and Unicode/space scratch paths. The production CLI also correctly refused while Skyrim was running. These offline results do not establish general existing-save safety.

> **Papyrus API and array guards:** seven existing native functions are now declared in `IntelEngine.psc`, and three array-null checks use boolean guards. Maintenance, recovery and schedule retention were exercised across save/reload.

**Historical 3.5.2 Skyrim compatibility update:** the full package used the corrected MinLL/CommonLibVR native build with VS 2022 flags. Tested on Skyrim **1.6.1170**, with Epicrob also confirming success on his affected **1.7.x** setup. Use matching SKSE and Address Library; VR was not supported by this build. The release/package version was 3.5.2; the tested DLL retained native version 3.5.1. This release did not include the deferred Papyrus/translation fixes or a claimed fix for the 1.5.97 crash report on the original IntelEngine repo.

---

## Requirements

- Skyrim Special Edition / Anniversary Edition. See the [changelog](CHANGELOG.md) for runtime coverage by release.
- [SKSE](https://skse.silverlock.org/)
- [SkyrimNet](https://github.com/MinLL/SkyrimNet-GamePlugin) **1.3.1 or newer**. Older builds may offer none of the actions because they lack the `is_empty` rule.
- [SkyUI](https://www.nexusmods.com/skyrimspecialedition/mods/12604) (MCM)
- [PapyrusUtil](https://www.nexusmods.com/skyrimspecialedition/mods/13048) (persistent storage)
- [powerofthree's Papyrus Extender](https://www.nexusmods.com/skyrimspecialedition/mods/22854) (package management, linked refs)
- [Magelight UI](https://github.com/Severause/MagelightUI) **1.7.1+** (comes with IntelEngine's installer, 1.12.5, selectable separately). The dashboard pauses the game while open. The default choice bar keeps the game running. Without Magelight UI 1.7.1 or newer the dashboard stays closed, offers wait for another meeting, and tasks go ahead without a question; only item errands are refused.

### Optional

IntelEngine works in full without either of these two.

- SkyrimNet Relationships 2.1 or later can supply relationship standings (2.7 or later recommended).
- SkyrimNet Kinship 1.10 or later can supply your children and their recorded parents, including children added during play (1.13 or later recommended: with it the wider family is known too). World → Connections → Family shows them. Skyrim's own family links and ordinary relationships are there without Kinship. SkyrimNet Relationships alone does not supply parentage.

---

*IntelEngine turns Skyrim's people from scenery into agents — NPCs who keep appointments, carry your words, fetch who you need, and remember what happened. And with the Dungeon Master, they also act on their own — seeking you out, settling grudges, spreading gossip, sending you on rescue missions deep into dungeons, and living their own lives whether you're watching or not. The world doesn't wait for you anymore.*
