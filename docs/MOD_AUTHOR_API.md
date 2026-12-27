# IntelEngine 4.3 integration API

For native reads, Director proposals, meeting outcomes and shared approach events see the [partner interface](INTEROP.md). Its public header is IntelEngine_API.h in the source tree or the packaged docs.

Compile against `Source/Scripts/IntelEngine_API.psc`. Install the matching IntelEngine scripts and DLL together. The global functions require no new quest, alias or plugin record in your mod. The interface version is 1.

| Call | Contract |
|---|---|
| `GetAPIVersion()` | Returns 1. |
| `HasOpenStory(Actor who)` | Checks whether an IntelEngine quest or story involves this actor. It does not check every vanilla quest. |
| `CanScout(Actor who)` | Checks the current follower, distance, combat, scene, story and report conditions. Treat this as a snapshot. |
| `SendScout(Actor who, String destination)` | Starts an ordinary travel task if all checks still pass. Returns true on dispatch. May yield while setting up travel. |
| `CorrectGossip(Actor source, String original, String correction)` | Returns true when the original speaker and exact original words identify a recent uncorrected personal exchange. The source learns the change first. |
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

## Correcting a story

The two text arguments accept up to 320 UTF-8 bytes each. Supply a plain sentence. The original words must match the saved exchange. The correction travels only along the existing path, one pair at a time, when the two meet off screen in public. Paths expire ten days after the original exchange. Correcting a rumor does not rewrite dialogue history.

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
