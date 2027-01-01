# IntelEngine 4.3 partner interface v1

This is IntelEngine's side of the integration. Every link is optional. No master, import library, network call or shared save is required. The DLL export and event names below are available in the local 4.3 build. Partners must opt in. They remain responsible for their own state and permissions.

## Connect

Include `IntelEngine_API.h`. Use `IntelEngine_API::RequestApi1()` after SKSE data load. A missing plugin or unknown version returns null. Invoke functions from a serial game task in a running save. Queue work from other threads. The two C function pointers use fixed-width integers and caller-owned UTF-8 buffers. The table lives for the DLL lifetime. Do not free it.

- `Query(kind, actor, other, out, capacity)` returns the required bytes including NUL. Ask with null and zero first. Zero means unavailable or unknown. A short buffer is untouched. Retry if the required count grew.
- `Submit(bytes, length)` accepts one UTF-8 JSON object up to 4096 bytes excluding NUL. Results are 0 invalid, 1 accepted, 2 busy (the person, the way to the player, or that birthday or anniversary is taken: later), 3 unavailable, 4 forbidden. Acceptance admits a proposal. The Director, scheduler, game and player still decide the outcome.
- IDs are unsigned runtime reference FormIDs, including high-bit IDs. The player is 20. Do not pass a base form. Each command includes `v` equal to 1, `source`, `id`, `actor` and `op`. Use a unique source namespace and a new opaque ID for each operation, each 1–48 ASCII letters, digits, underscores, dots or hyphens. IntelEngine reserves its own namespace. The tuple of source, id and actor identifies a request. Use the same tuple when releasing or cancelling it.
- Optional `days` is a lifetime of 0.01 to 14 game days, default 3. Deadlines are checked on use. Treat text as data. Do not send prompts, commands, relationship points, claims of undisclosed parentage or private chat logs. Invalid fields are rejected.
- Subscribe to the SKSE ModCallbackEvent source. All public signals carry JSON in strArg including `v` equal to 1. numArg is 1. The sender is none: the people are in the JSON (`actor`, `cast`), because a scene can concern several and some of them have no body at the moment. Read IDs from JSON. Dispatch is deferred out of locks. Ignore unknown output fields. Resolve a reference again after loading a save.

## Story events (B1)

`IntelEngine_Story` fires on successful starts, steps or amendments, and endings of IntelEngine threads, quests and arcs. An explicitly declined offer can end without starting. Unaccepted leads and silently lapsed offers do not count as active quests. Loading a save never replays old outcomes.

```json
{"v":1,"id":"quest-7","kind":"keepsake","phase":"ended","cast":[{"actor":20,"role":"player"},{"actor":51,"role":"asker"}],"step":2,"result":10,"outcome":"done","companionAsked":true,"completedSteps":7}
```

The ID prefix distinguishes three separate save-local counters. A role describes involvement. It is not evidence that an actor witnessed a scene. Companion status is sampled when the event is delivered, including former-companion ventures. A later stage may find the requester in a different party. Keep the start sample if needed. Never use the cast as a rumor audience.

| Prefix | Kinds and stage data | Result codes |
|---|---|---|
| thread | visit, meeting, request. Step is the thread stage. Roles player, asker, subject. Request subtype 0 none, 1 find person, 2 bring item, 3 threat, 4 escort, 5 deliver word, 6 rescue | 10 done, 11 declined, 12 ignored, 13 failed, 14 withdrawn |
| quest | keepsake, bounty, venture. Zero-based step and completedSteps bit mask. Roles player, asker, ally, companion, foe, victim | 10 done, 11 kept, 12 declined, 13 ignored, 14 giver died, 15 went alone, 16 ally died, 17 lapsed, 18 overtaken (somebody else got to the bounty first) |
| arc | theft, feud, murder, tale (unknown for one not made yet). Graph node and visitedSteps bit mask. Roles player, asker, culprit, witness, rival, victim, suspect2, suspect3; a tale names its own | 10 done, 11 failed, 12 declined, 13 ignored, 14 asker died, 15 wrong accusation, 16 kept, 17 lapsed, 18 settled, 19 stayed out, 20 lost |

Zero means ongoing. Phases are started, step and ended. An ending also carries `outcome`, the same result as a word: done, kept, declined, ignored, asker_died, went_alone, ally_died, lapsed, overtaken for quests; done, failed, declined, ignored, asker_died, wrong_accused, kept, lapsed, settled, stayed_out, lost for arcs; done, declined, ignored, failed, withdrawn for threads. The examples below are what leaves the DLL, whole and unshortened.

```json
{"cast":[{"actor":20,"role":"player"},{"actor":4660,"role":"asker"},{"actor":4661,"role":"subject"}],"companionAsked":false,"id":"thread-12","kind":"request","outcome":"done","phase":"ended","request":1,"result":10,"step":10,"v":1}
{"cast":[{"actor":20,"role":"player"},{"actor":4662,"role":"asker"},{"actor":4663,"role":"culprit"},{"actor":4664,"role":"witness"}],"companionAsked":false,"id":"arc-3","kind":"theft","phase":"step","result":0,"step":2,"v":1,"visitedSteps":3}
```
 Partners decide the meaning of a result within their own rules. A meeting may also own a journal thread. Count the correlated meeting outcome once.

## Personal stories, timing and tale building (B2 and B6)

```json
{"v":1,"op":"story","source":"Example","id":"family-17","actor":51,"reason":"birthday","family":true,"noDanger":true,"priority":1,"days":5,"fact":"You wanted to talk with the player about the birthday."}
```

Use `moment` for a timing cue or `story` to request a personal conversation. Reasons are news, missed, promise, reconciliation, bond, commitment, anniversary, birth, birthday, relative, family, milestone, question or visit. A fact is optional, at most 192 UTF-8 bytes. Supply only what the requesting speaker knows and may tell the player. Priority 0–2 provides a small ranking adjustment. Requests use the existing candidate pool and director pass. They cannot force a scene, journal entry, combat, marriage, or urgent decision. A partner cannot select a violent story. Ordinary travel still takes place in the game world.

`IntelEngine_Request` reports queued, selected, started and ended using source, id, actor, phase and result. Selected means the writer can still decline. A stalled selection can be considered again. Travel starts only after a successful slot allocation. Results include met, interrupted, cancelled or expired. Met means the visitor reached the player, never proof of specific dialogue or a decision. Started and ended also include personal_visit, cast and companionAsked. A completed or interrupted visit rests for seven game days.

```json
{"actor":4660,"cast":[{"actor":20,"role":"player"},{"actor":4660,"role":"visitor"}],"companionAsked":false,"id":"family-17","kind":"personal_visit","phase":"ended","result":"met","source":"Example","v":1}
```

 One outstanding request or meeting per actor. Use `cancel` for pending stories, facts or moments. Use a separate ID per operation.

The candidate scorer gets only a category. A selected personal visit bypasses quest conversion. The tale builder fills `people[].ties` from known game and social links. Only the asker gets a generic timing cue for a recent partner moment. `heart_lean` comes from HeartBridge through its existing eligibility, settings, relationship and Kinship gates. A cue cannot set it. The actor's private text stays out of the cast and world ledger. For a successful visit it can surface briefly during a directly addressed player exchange. No permanent facts are established by selecting a story.

## Read state (B3 and B5)

| Query | Actor and other | Answer |
|---|---|---|
| Task | actor and 0 | status, one word: free, task, escorting, waiting or to_player (on the way to the player or about to set out, with `toPlayer` true, `by` whose visit it is and `kind` what for). active, waiting, escorting, task, state, scheduled. Includes off-slot meeting waits, player guides, escort tasks and returning fetch teams. Scheduled covers partner bookings. A future booking is distinct from current travel. |
| Bond | actor and 20, or reversed | IntelEngine's own judged standing 0 stranger, 1 acquaintance, 2 friend, 3 confidant, 4 lover. Sour 0 none, 1 cold, 2 foe. Day of judgment. No result for handed-off, externally tracked or unknown people. |
| Bond | two NPCs | standing 0 unknown, 1 warm, 2 friends, 3 wary, 4 rivals. Cause 0 none, 1 work, 2 friend, 3 talks, 4 help, 5 correction, 6 reconciled, 7 rift. Includes spoke, contact, trust and reverseTrust. No result for an unknown pair. |
| Request | actor and 0 | Current IDs, sources, stages and expiry days. Resting entries prevent immediate repeats. |
| Approach | 0 and 0 | busy, actor, source and until in game days; id, kind, and phase: none, reserved, departed, claimed (another mod's) or quiet (one has just been there). Use claim to reserve atomically. |
| Facts | recipient and 0 | Up to four recent authorized facts including source, id, speaker, scope and fact. |
| Talk | a reference that stands in a town, or a location, and how many (0 for 8, 16 at most) | `[{"about":[4660],"days":1.4,"id":12,"kind":"life","small":true,"text":"...","town":true}]`: what is talked of there, the most telling first. `days` is its age, `kind` life, deed, trouble or news, `town` false for the talk of the whole hold, `small` true for what nothing hangs on. What is kept out of sight of the guards is not in it. Since 4.4; an older version answers 0. |

## The talk of the towns (since 4.4)

```json
{"v":1,"op":"rumor","source":"Example","id":"goat-1","text":"The miller's goat ate every flower in front of the hall.","place":4660,"about":[4660],"circle":"folk","stakes":"small","days":4}
{"v":1,"op":"rumor_over","source":"Example","id":"goat-1"}
```

These two take no `actor`. `place` is a location or a reference that stands in the town. `stakes` is `small` or `serious`, `circle` one of folk, trade, temple, guild, court, garrison, underworld; `about` and both of them can be left out, and `days` (0 or left out: as long as such talk lasts, 30 at most). Accepted means it goes round or did already, busy that the town or the book has enough of other mods' talk, unavailable that the player has switched the living world down to Classic or no game runs, forbidden that it is about somebody kept out of gossip or asks for silence, invalid everything else. The rules for the text are in [MOD_AUTHOR_API.md](MOD_AUTHOR_API.md#adding-a-rumor).

## Scoped facts (B4)

```json
{"v":1,"op":"fact","source":"Example","id":"news-1","actor":51,"family":true,"scope":"coparent","audience":[51,52,20],"days":2,"fact":"The family decided to meet tomorrow."}
```

The provider owns kinship and consent. Resolve an explicit list of 1–48 unique recipients. An audience is an authorization list. Include the speaker or player only if authorized. `speaker` permits that one actor, `household` and `coparent` use the supplied people, and `town` uses the supplied townspeople. Coparent requires family true. Mark all family facts as family. They cannot use town. Never guess missing parents or imply all relatives were present. A caller can revoke a fact using cancel.

Only town news enters a recipient's ordinary rumor prompt. Private facts need both the recipient and the player on the audience list, a recent direct player line to that specific NPC, and no other participants in the recent exchange. These are context filters. They do not police another DLL or guarantee what a model will say aloud. Do not send secrets that should never be spoken. The roster is never silently expanded. Unresolvable recipients invalidate the entry on load.

## Meetings (B7)

```json
{"v":1,"op":"meeting","source":"Example","id":"date-2","actor":51,"destination":"Whiterun Stables","time":"sunset"}
```

Use a resolvable place (100 bytes max) and a normal scheduler time phrase (48 bytes max). A caller must already have established that the meeting concerns the player. Never turn ambient NPC dialogue into a player invitation. The internal MeetingOffer adapter routes to ScheduleMeeting with the existing confirmation setting. It checks for other bookings before and after confirmation. The scheduler owns travel and cancellation. Do not send its internal event or call the internal Papyrus adapters.

`IntelEngine_Meeting` returns the correlated source, id, actor, phase and result. Phases are scheduled, arrived at the venue, and ended. Handle success, player_late, player_slightly_late, player_no_show, npc_late, npc_late_player_no_show, busy, cancelled, expired and declined_or_unavailable. Preserve unknown future result codes. An accepted offer expires after three game hours if never handled. A scheduled meeting has a 14-day safety expiry. A completed booking rests one day. A reload discards unconfirmed offers and resumes confirmed ones from the same save.

## Shared approaches (B8)

```json
{"v":1,"op":"claim","source":"Example","id":"visit-1","actor":51,"days":0.25}
```

Acquire immediately before dispatch. If busy, defer. Use the same tuple with `arrived` on arrival or `release` on interruption. Claims expire after at most one game day for partners. IntelEngine reserves before a knock, releases on refusal or cleanup, and reports actual departure after slot allocation. Arrival holds the shared lane for one game hour. `IntelEngine_Approach` reports claim, departed, arrived, release, released or expired. `result` is empty in all of them. For a visit of ours `kind` says what for (the story's own word: seek_player, message, quest, informant, stalker, ambush_combat and others), and where it answers a partner's request, `reason` and `request` (its source and id) say which. A reservation of ours that never set out is not announced; our own ids are `visit-` and a number under the source `IntelEngine`. A listener should defer further submissions to a serial task.

```json
{"actor":4660,"id":"visit-4","kind":"seek_player","phase":"departed","result":"","source":"IntelEngine","v":1}
```
 Both sides must participate to exclude overlapping approaches. An announcement of another mod's own can be held like a claim of theirs (`Interop::kTheirApproach` names the event); no name is agreed yet, so none is listened for.

Every signal, every answer to Submit and, once a minute at most for the same question, every Query leaves one line that begins with `Interop:` in IntelEngine.log.

## Runtime boundaries

What IntelEngine reads of the two family mods, each optional and found by its DLL:

- SkyrimNet Relationships 2.7 (API version 2): the bond, who somebody is to the player (`KinToPlayer`) and the dates it keeps (`ListDates`), from any thread. 2.1 to 2.6 (version 1): the bond only, on the game's thread, at most eight enrolled references per queued batch. Until it has published after a load it has said nothing: that is never read as nobody or as a stranger. Enrollment or a reload is never a wedding.
- SkyrimNet Kinship 1.13: the player's children with their number for life (`record`), and whose family somebody is (`FamilyOf`), read only where the plugin's own version says 1.13 or later. 1.10 to 1.12 answer the same version 2 and are read for the children only.

What they say stands behind what IntelEngine has on record itself: somebody of the player's family by these reads is never a stranger to them, and only descendants are kept out of anything of the heart. No relationship is ever written back.

IntelEngine listens for the events of the two mods as they are announced, whatever the capitals of their names: `SNKin_BirthRecorded`, `SNKin_StageReached`, `SNKin_GrewUp`, `SNKin_RelativeMet` (a relative came near the player: whether they spoke is not known, and the child need not have been there), and `SNRom_Spark`, `SNRom_QuestionAnswered`, `SNRom_TierChanged`, `SNRom_RomanceEnded`, `SNRom_Separated`, `SNRom_DivorceAsked`, `SNRom_PetitionRuled`, `SNRom_Reconciled` and the older `SNRom_MarriageChanged` (by its number). A newborn needs no sender and no name yet. Born "today" is only said where `bornKnown` is true and neither parent took the child in; otherwise the child is on record from now on. Ceremony events and events that do not exist yet are not used.

Events that arrive together count once, and something newer about the same two people replaces what it contradicts (promised and broken off, parted and made up). Each becomes a fact beside the people the story director weighs, for some game days and a few looks; a birth from the next day on beside the grandparents, or others of the family where none can come, and a betrothal, a separation or a divorce beside two of the other's family and one friend of the player's. It can lead to a visit or a letter within the ordinary pace and never starts a scene of its own. One of those people comes for it, not all. Relationships is asked once more at the moment it is used. It is used up only when something really goes out: a story that could not be written, somebody who could not come or a load in between leaves it as it was, for its own days.

Birthdays, wedding anniversaries and joining days (exact ones) are looked through once a game day. One date is one visit, whoever knows of it: Kinship, Relationships, or a partner's request. A `story` with the reason `birthday` keeps everybody of IntelEngine's out, one with `anniversary` and any `moment` that person. Once somebody comes or has come for it, the next request is busy: for a birthday anybody's for a day and a half and the same person's for a week, for an anniversary that person's for a week. This is kept with the save.

A wedding is Relationships' own affair, and no story is told of one. About its hour (`wedding_planned`: six hours on either side, without an hour 06:00 to 22:00 of that day; the same for one held today) nobody of IntelEngine's sets out for the player, no story is offered, and the betrothed is not picked, sent or moved: a `story` or `meeting` for them is busy, and requests for others wait until it is over. A letter that is already with the game's courier may still arrive. Whoever runs a package of Relationships' own plugin is left alone at any time.

Whom a wedding of the player's holds or moves is asked in one place, `LivingWorldBridge::InOtherHands()`. A list of the guests, once Relationships offers one, is to be read there and nowhere else. (`LivingWorldQuestHolds` is narrower on purpose, a package of Relationships' own and nothing more: a guest may be sent to the venue by IntelEngine's own errand, and that is never refused.)

With neither mod nothing of this listens, asks, keeps or says anything.

Partners can submit their own cues directly under v1.

The store is capped at 64 rows including one place reserved for IntelEngine visits. It uses one optional SKSE record with remapped references. There is no extra periodic task or model request per person. Childlike actors and Kinship player children cannot be sent on partner travel. A family story can be requested by an eligible adult. The interface never mutates a partner's bond, family, marriage or points.

## Public reports and revisions in 4.4

The original v1 table and Talk query still work. New read operations can return no result on older versions. Check the return size, query at the point of use and discard results after a load.

| Query | First value | Second value | Result |
|---|---|---|---|
| Reports | Actor | Maximum, default 8, cap 16 | Public reports available to this speaker |
| Report | Report number | Actor | The same check for just that number |
| Published | PublicationKey("MyMod","ferry") | Actor | Current eligible publication for that pair |
| Companies | Actor | 0 | Public circles and town, when available |
| NewsRoutes | Offset from zero | Maximum, default 8, cap 16 | Public one-way and configured two-leg routes |
| NewsBooks | Offset from zero | Maximum, default 8, cap 16 | Public book IDs, titles and interest groups |
| NewsGroups | Offset from zero | Maximum, default 8, cap 16 | Broad public circle names |
| PublicationState | PublicationKey(source,id) | PublicationCheck(source,id) | Current id and previous id for a public notice |

The three directories are installation metadata. Page forward by the number returned until the array is empty. Discard cursors on reload. Each route lists from, to, send, receive, minimum total hours, and final reach percent. A relay adds via (intermediate location), group, viaHours and viaReach. Directory queries omit custom clubs, private affiliations, actor lists and topic text.

PublicationState can recover a notice number for a correction without a listener. It only supports new public partner notices with a stored key, no associated actors and a public origin. Both indexes are case insensitive, and neither authenticates a caller. Unknown, expired, superseded without replacement, withdrawn, legacy hash-only and restricted records return no result. The text always requires an eligible listener through Published.

A row contains id, text, age in game days, place (origin town when known), reported (already brought to the player) and source. Correspondence carries a destination, the earliest hearing day (heardAt) and minimum total hours. An author-enabled relay also lists via, viaAt and viaHours for the intermediate stop. A verified hold route lists location IDs in travel order. Partner revisions can name their previous report number. Eligibility gives no proof of a particular conversation. Keep results scoped to the speaker. The reader does not expose source memories, identities of private informants, sealed circles or correction explanations.

To replace your report safely, resubmit the same pair and full public fields with `"op":"rumor_correct"` and `"expected":41`, substituting the current number. To withdraw it, use `"op":"rumor_over"` with source, id and the same expected number. A stale or expired expected number returns Invalid. Invalid replacements leave the original intact. Changed reports get a new number and their own clock. A duplicate does not refresh the lifetime. Legacy upserts and withdrawals without an expected number still work.

Listen for IntelEngine_RumorChanged. The event carries JSON with v, phase (added, corrected or withdrawn), current and previous. A missing number is 0. Recheck eligibility before using any replacement. A correction removes the superseded report from future circulation and the live hearsay trail. It cannot erase words already spoken or another mod's history. Expiry is checked on read and does not broadcast a callback.

Source and id are case-insensitive integration names. PublicationKey is a lookup index. These names are a cooperation convention and cannot authenticate a DLL. Older saves recorded only the paired hash. New entries preserve and check both names as well.

The old town-talk layout is still saved as version 1 whenever possible. New publisher names and witness club keys need the extended record. Keep a pre-upgrade save if you may downgrade, as older builds cannot interpret those permissions. Unreadable permission records in the new build suppress the affected town reports. Historical saves without a permission record still follow the original load path.
