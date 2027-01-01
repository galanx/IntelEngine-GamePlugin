# IntelEngine 4.3 integration API

For native reads, Director proposals, meeting outcomes and shared approach events see the [partner interface](INTEROP.md). Its public header is IntelEngine_API.h in the source tree or the packaged docs.

Compile against `Source/Scripts/IntelEngine_API.psc`. Install the matching IntelEngine scripts and DLL together. The global functions require no new quest, alias or plugin record in your mod. The interface version is 1.

| Call | Contract |
|---|---|
| `GetAPIVersion()` | Returns 1. |
| `HasOpenStory(Actor who)` | Checks whether an IntelEngine quest or story involves this actor. It does not check every vanilla quest. |
| `CanScout(Actor who)` | Checks the current follower, distance, combat, scene, story and report conditions. Treat this as a snapshot. |
| `SendScout(Actor who, String destination)` | Starts an ordinary travel task if all checks still pass. Returns true on dispatch. May yield while setting up travel. |
| `CorrectGossip(Actor source, String original, String correction)` | Returns true when the original speaker and exact original words identify a recent uncorrected personal exchange. The source learns the change first. Returns false, and changes nothing, when those words were used for two different reports. |
| `AddRumor(...)`, `RemoveRumor(...)`, `WhatGoesRound(...)`, `HasHeardRumor(...)`, `RumorNumber(...)` | Since 4.4. The talk of the towns, see [Adding a rumor](#adding-a-rumor). |
| `ProposeQuest(Actor giver, String draftJson)` | Validates the brief. True means queued for game-thread checks. The writer may still be busy, the giver unavailable or the story invalid. |

The other natives in the script are internal adapters. Leave slot assignment, package cleanup and news collection to IntelEngine.

## Scouting

```papyrus
If IntelEngine_API.CanScout(companion)
    Bool sent = IntelEngine_API.SendScout(companion, "Riverwood")
EndIf
```

Use a nearby active teammate and a public destination. Wait orders, conflicting jobs and known player homes block dispatch. The scout spends one game hour at the destination and picks from news already circulating in that hold. An unreported request for help has priority. Empty results are possible. IntelEngine releases its travel task and the normal follower system takes over.

The scout reports in person when close, in sight and out of combat and scenes. Pending reports expire after seven game days. A rumor withdrawn while the scout was away cannot start an obsolete quest. Following up on a lead is the player's decision.

## Adding a rumor

Since 4.4. Something your mod did, or knows of, can go round a town like the town's own talk: by who was there, from company to company, and told once to each listener. It passes the same checks as ours and is never sure to be told.

```papyrus
String result = IntelEngine_API.AddRumor("MyMod", "goat-1", "The miller's goat ate every flower in front of the hall.", akMiller, akMiller)
```

| Argument | Meaning |
|---|---|
| `asSource`, `asId` | Your mod, always the same word, and your own name for this matter. Both 1 to 48 of `A-Z a-z 0-9 _ . -`. The same two again replace what was said before. |
| `asText` | One plain sentence in the third person, 12 to 300 bytes, in the language of the game. No "I", no "they say", no day. |
| `akWhere` | A location, or anything that stands in the town (an actor, a door). |
| `akAbout` | Whom it is about. They are not told of it as news. Anybody the text names is found by IntelEngine as well. |
| `asCircle` | Whose company it began in: `folk` (the default), `trade`, `temple`, `guild`, `court`, `garrison` or `underworld`. The others hear it later. The guards and the court never hear what began in the underworld. |
| `abSerious` | False for something nothing hangs on: a company may then come to tell it in its own way. True keeps your words. A text that speaks of a death or a crime is always kept as it is. |
| `afDays` | When it is over, in game days (30 at most). 0: a week or less, as such talk lasts by itself. |

| Answer | Meaning |
|---|---|
| `added`, `known` | It goes round, or did already in these words. |
| `full` | The town has enough of other mods' talk (four matters a town, eight in all). Try another day. |
| `switched_off`, `no_game` | The player has switched the living world down to Classic, or no game is running. |
| `no_town` | There is no town where `akWhere` is. |
| `left_out` | It is about somebody the player keeps out of stories or gossip. |
| `in_confidence`, `not_third_person` | The text asks for silence, or speaks as "I" or as somebody who was there. |
| `nobody`, `invalid` | Somebody in `akAbout` is gone, or an argument was not understood. |

An older IntelEngine has no such function. Papyrus notes that in its log and returns an empty string.

`RemoveRumor(asSource, asId)` takes it back: nobody tells it any more. Returns false when nothing of that name goes round.

`WhatGoesRound(akWhere, aiMost)` returns what is talked of there, the most telling first, 16 at the most. What people keep out of sight of the guards is not among it.

`HasHeardRumor(akWho, asSource, asId)` says whether somebody knows a rumor your mod added: it has come round to their company, somebody told them, they were within hearing, or it is about them. For the player: once it was told to them, or they overheard it. It is False as soon as the talk is over, by the `days` you gave it or by its age, and after `RemoveRumor`.

`IntelEngine_RumorTold` is sent after an innkeeper has told the player a rumor that a mod added, or after two people have talked of it in passing within the player's hearing. The message is your sentence and the sender is the teller. The number says which rumor it was: the one `RumorNumber(asSource, asId)` gives, negative when the player only overheard it. Go by the number, since two rumors can be in the same words. By then `HasHeardRumor` knows of it. A rumor that comes up in an ordinary conversation sends no event.

```papyrus
RegisterForModEvent("IntelEngine_RumorTold", "OnRumorTold")

Event OnRumorTold(String eventName, String sentence, Float number, Form teller)
    If Math.Abs(number) as Int == IntelEngine_API.RumorNumber("MyMod", "goat-1")
        ; the player knows of the goat now
    EndIf
EndEvent
```

`WhatGoesRound` lists every rumor once, also where a story has gone on to the rest of its own hold.

Without a compile-time dependency, send a mod event from the actor or object that stands in the town. The answer is written to the log only.

```papyrus
akMiller.SendModEvent("IntelEngine_AddRumor", "{\"source\":\"MyMod\",\"id\":\"goat-1\",\"text\":\"The miller's goat ate every flower in front of the hall.\",\"stakes\":\"small\",\"days\":4}")
akMiller.SendModEvent("IntelEngine_RemoveRumor", "{\"source\":\"MyMod\",\"id\":\"goat-1\"}")
```

The fields are `source`, `id`, `text`, `place` (a form id, the sender by default), `about` (an array of reference form ids, six at most), `circle`, `stakes` (`small` or `serious`) and `days`. SKSE plugins hand the same object to `Submit` with `"v": 1, "op": "rumor"` and read what goes round with `Query(Talk, ...)` ([partner interface](INTEROP.md)).

## Reading the memories IntelEngine writes

IntelEngine leaves memories with people in SkyrimNet. In SkyrimNet an event can have an audience, a memory cannot: nothing in it says whom a memory may be told to. Its tags are free words a query can filter by, and nothing else acts on them. If your mod turns memories into talk, please go by our tags.

| Tag | What it is |
|---|---|
| `private` | Not to be told on by anybody. |
| `intelengine_message` | A message handed over: for the one it was written to. |
| `intelengine_politics` | What a leader or one of their people knows of their own side, espionage included. |
| `intelengine_courtship`, `intelengine_absence`, `intelengine_apart`, `intelengine_family` | Between two people, or somebody's own: what they feel for, miss or owe each other. |
| `intelengine_life`, `intelengine_visit`, `intelengine_outing`, `intelengine_quest`, `intelengine_arc` | Lived through by the owner. Public only if others were there. |
| `intelengine_gossip`, `intelengine_rumor`, `intelengine_scene` | Talk already. Passing it on as something new tells the same thing twice. |

## Correcting a story

The two text arguments accept up to 320 UTF-8 bytes each. Supply a plain sentence. The original words must match the saved exchange. The correction travels only along the existing path, one pair at a time, when the two meet off screen in public. Paths expire ten days after the original exchange. Correcting a rumor does not rewrite dialogue history.

`IntelEngine_GossipCorrected` is sent once for each person the correction reaches, with that person as the sender. Its text holds JSON with four strings:

| Field | Meaning |
|---|---|
| `previous` | The words of the rumor as they were told. |
| `correction` | What the source says now. |
| `heardFrom` | The name of the person the sender had this rumor from. |
| `toldTo` | The name of the person the sender told it to. |

`heardFrom` and `toldTo` are empty when there is no such person, when the name is unknown, or when another person of the same name told or heard the same words. An empty name means the direction is unknown: do not change a record for it. Nobody else on the path is named.

`GossipSheet` and `RenderGossip` are internal adapters for the character sheet. `RenderGossip` stays for scripts that already call it.

## Designing a quest

Pass a JSON object containing exactly these seven fields.

```json
{
  "title": "The Copper Key",
  "premise": "The shopkeeper found the workshop locked this morning.",
  "objective": "Find out who has the key and restore access.",
  "twist": "The lock was changed to protect a witness. Give the player a peaceful choice.",
  "gold": 125,
  "days": 4,
  "rumor": true
}
```

Choose a free resident in their own town. The title, premise, objective and complication accept 60, 600, 300 and 400 UTF-8 bytes respectively. Use plain, single-line text without braces or angle brackets. Only `twist` may be empty. Gold ranges from 25 to 1,000 and days from 1 to 7. Both are integers. The writer interprets the story brief. IntelEngine supplies the title, reward and duration to the normal story compiler. All cast, item, place, graph and safety rules still apply.

Use `rumor: true` to make a lead on the World map. False requests a normal approach. The journal receives a quest only when the player accepts. A failed design creates no substitute quest.

## Events

```papyrus
Event OnInit()
    RegisterForModEvent("IntelEngine_QuestDesignResult", "OnDesign")
    RegisterForModEvent("IntelEngine_ScoutReport", "OnReport")
EndEvent

Event OnDesign(String eventName, String message, Float storyId, Form sender)
    ; Sender is the giver. Zero signals failure. A positive ID is a plan.
EndEvent

Event OnReport(String eventName, String message, Float unused, Form sender)
    ; Sender is the scout. IntelEngine already delivers the report.
EndEvent
```

These events are shared by all callers, including the dashboard. Check the sender. Do not replay the narration. A load invalidates queued work. An interrupted or timed-out request may never deliver a result. Avoid polling or automatically resubmitting a proposal.

## Local news tables

No setup is needed. IntelEngine discovers these UTF-8, tab-separated tables under Data/SKSE/Plugins/IntelEngine when the game loads its records. Use your own .tsv filenames. A line beginning with # is a comment. See the examples in each folder. Files are limited to 16 KiB and 32 files per folder.

- **circles** ties a faction to a job or named club. A shared club supplies a preference and never turns a private conversation into news.
- **wires** links two public towns in one direction. The six fields are origin location, source circle, destination location, receiving circle, minimum game hours (6–96) and reach percent (1–100). Use plugin|localHex for each settlement's own BGSLocation record. The audience may be folk, trade, temple, guild, court, garrison or @club. The source group must be represented at the original public event. A stable subset of eligible locals can hear it after the delay plus up to four hours. No reverse route or second leg is implied. Up to 96 custom routes precede inferred market, guard and temple links to an unambiguous local city. The total cap is 256 direct links.
- **relay** is an optional seven-field row in **wires**. Use the word relay, origin, source circle, intermediate location, intermediate circle, destination and receiving circle. Both underlying direct links must exist and agree on the intermediate institution. The first 32 valid declarations are considered. The institutional and final audience chances are both checked, and each leg adds its own travel time plus up to four hours. The source, intermediate location and original expiry travel with the report. There is no third leg. One source remains one report, even where more than one path reaches the same town.
- **lore** ties a public BOOK record to a circle and a short original theme (up to 240 UTF-8 bytes). The installed title is used. Missing records, spells, notes and invalid names are skipped. Publicly traded skill books can supply a subject from skill metadata. The catalogue is limited to 384 titles. Do not add private facts, copied passages, spoilers, instructions or undisclosed quest results. A title alone conveys no knowledge of the contents.

A travelling companion may retain up to 20 public observations, including early stops on a long journey. Seeing that companion still travelling near the player keeps the trip open without adding a location. Once they are apart, a return must be confirmed within ten game days of the last such evidence. Each eligible listener gets at most one detail for three days in the settlement. Dates always describe the original event. A wait, a task and distant party membership do not refresh the clock.

Older journey records load without guessing when a companion was last present. The optional IETR v5 date is written only when necessary. Keep a pre-upgrade save for downgrades, since earlier builds cannot read the extra date.

These are optional responses to a player. Current reports, public quest observations and real journeys have priority. The tables do not start conversations or write permanent biographies. The new read and revision operations are described in [INTEROP.md](INTEROP.md#public-reports-and-revisions-in-44).
