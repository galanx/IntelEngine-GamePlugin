Scriptname IntelEngine_Speech Hidden
{Native functions of IntelEngine.dll about a visitor's line (4.1, Approach.h in the native plugin).

They are in a script of their own, and every new native function goes here or into another script like it, because
of a limit of the game: one script holds at most 511 global functions. One more, and the game logs "Class
IntelEngine overflowed the static count field while linking. The class is marked as invalid", and from then on not
one function of that script can be called: the whole mod is dead, with no other sign than the script log. That
happened in a test build on 2026-12-03, when IntelEngine.psc went from 510 to 513. IntelEngine.psc stays at 510 or
below (SKSE/tests/RunStaticCountCheck.py holds every script to it).}

; How far from the one they are coming to see a visitor's line is asked for, so that it is heard about when they
; arrive (from their pace and from what a line has been taking in this game). 0: not in each other's reach, or
; SkyrimNet has sent no speech event yet (then nothing can be known of a line, and it is asked for at the arrival).
Float Function WordAheadDistance(Actor agent, Actor target) Global Native

; A line was asked of this actor just now (a narration they are to answer): what it takes until it is heard is
; measured, and until then it is owed.
Function NoteLineAsked(Actor akActor) Global Native

; Seconds since a line was asked of this actor that has not been heard yet; -1 when none is owed.
Float Function LineOwedSeconds(Actor akActor) Global Native

; Somebody other than this actor has a line on its way or being heard right now. SkyrimNet gives one speaker the floor
; at a time, and a line asked for that does not get the floor within fifteen seconds is dropped without a word.
Bool Function FloorBusy(Actor akExcept) Global Native

; Not about a line, and here because of the limit above. Which of the two kinds of scene between NPCs are switched on
; ("NPC Interaction", "NPC Gossip"), told before every request: a kind that is off is never asked of the model. It
; used to be asked for all the same, and the answer was thrown away after it had been paid for.
Function SocialSceneKinds(Bool scenes, Bool rumors) Global Native

; What became of an answer for a scene between two NPCs, written into IntelEngine.log (the log players post): kept,
; or left out and why. An answer that was paid for and left out is a defect to be found there.
Function SceneAnswer(String what) Global Native

; Not about a line either. A scene or a rumor between two NPCs, kept as a memory of each of them (SkyrimNet's own, of
; low weight; no model is asked): the same two once a game day, one person twice, thirty a day in all. An empty text
; keeps nothing for that side; never with the player or the dead.
Function RememberBetween(Actor akA, Actor akB, String textA, String textB, Bool abRumor) Global Native

; Not about a line either. Someone the story director sends to the player from elsewhere does not know where the player
; is, and may ask after them first (Search.h, SearchBridge.cpp). SearchPlan decides when they set out: 0 they come
; straight, 1 they ask one of the people of the player's town first (SearchLocal), 2 the player is out of every town:
; they ask in the largest town of the player's hold and nobody comes now. SearchAsk is the asking itself: what the one
; asked truthfully says, both remember it, the town talks of it; it returns the narration that has them say it when
; the player is in hearing. SearchFact ends the search and gives the searcher's own fact. SearchDebug is a test hook:
; the next visit from elsewhere takes this plan (-1: the dice again).
; 4.2: a child of the player's who has never met them (SkyrimNet Kinship's record; Kin.h) asks first with no dice,
; in their own town too, and asks who the player is as well as where. abAskedBefore: they asked once already in a
; town of the hold and nobody came of it (kept by IntelEngine_StoryEngine.SendSeeker): then they come as anybody does.
Int Function SearchPlan(Actor akSearcher, Bool abAskedBefore = false) Global Native
; The same for somebody who brings a story to the player (a tale's asker): 0 or 1 only, they always come.
Int Function SearchPlanComing(Actor akSearcher) Global Native
Actor Function SearchLocal(Actor akSearcher) Global Native
; In town now: the one they ask becomes the first fitting person they come across (the one chosen when they set out
; when nobody fits), and is returned.
Actor Function SearchMeet(Actor akSearcher) Global Native
String Function SearchAsk(Actor akSearcher, Bool abHeard) Global Native
String Function SearchFact(Actor akSearcher, Bool abSawPlayer) Global Native
Int Function SearchDebug(Int aiPlan) Global Native

; 4.2, a test hook: how the mod sees somebody as a child of the player's (KinBridge.cpp; logged as "Kin: test:").
; 0 nobody SkyrimNet Kinship records as such, 1 one who is not grown, 2 grown and the two have met (or nothing says
; for sure that they have not), 3 grown and SkyrimNet's answer not in yet, 4 grown and for sure never met.
Int Function KinLook(Actor akWho) Global Native
; 4.2: what a visit that sets out now is, asked before the visit itself changes what is on record: "" for anybody but
; a grown child of the player's who has for sure never met them; for such a one what they know of the player and
; what they do not ("X and Y have never met. X has always known that Y is X's father, ..."), for the visit's narration.
String Function KinFirstMeeting(Actor akWho) Global Native

; H3 (2026-12-08): what somebody who came because they missed the player, or on the player's invitation, would like
; to do with them: "kind|place|location id" (kind: drink, meal, market, walk, hunt), or "" for nothing.
String Function OutingFor(Actor akWho, Bool abInvited) Global Native

; What goes before the matter somebody brings to the player (a story's asker, a quest's giver, a visitor): their
; reaction to seeing the player again where the two have real history, how long it has been for an acquaintance,
; "" for a stranger or when they have not been apart (the DLL decides: Greetings::ArrivalMeeting).
String Function ArrivalMeeting(Actor akWho) Global Native

; A memory of the outing for the one who went along with the player (SkyrimNet), at the place it was.
Function RememberOuting(Actor akWho, String asText, String asPlace) Global Native

; C8 (2026-12-08): the person a fetch or an escort is for is in a real quest's scene, or a quest of the player's is
; moving them right now (their current package is its own). IntelEngine's own journal ties do not count.
Bool Function QuestMovesNow(Actor akWho) Global Native

; A6 (2026-12-09): how many a side brings up in this wave, as the setting "Soldiers per side at most" makes it
; (8, 5, 4, 3, 2 at 22, the default; 0 past the fifth).
Int Function BattleWaveSize(Int aiWave) Global Native

; A4 (2026-12-09): a question delivered out of the player's hearing: one model call for the recipient's answer
; (their bio and what they remember). Returns the request's stamp, 0 when nothing could be asked.
Int Function AskForAnswer(Actor akRecipient, Actor akCourier, String asQuestion, String asMessage) Global Native

; The answer to the courier's request: "" while awaited, "-" when there is none (never invented), else the answer.
String Function TakeAnswer(Actor akCourier, Int aiStamp) Global Native

; C9 (2026-12-09): whether this text names them (their name, whole words, any language): nobody is told a rumor
; about themselves.
Bool Function NamedIn(Actor akWho, String asText) Global Native

; A1 (2026-12-09): a window's answer given in talk with the person it is about: ReadWindowAnswer has it read (the lines
; of the last afSeconds), WindowAnswer says what came: -1 being read, 0 nothing, 1..3 the button.
Function ReadWindowAnswer(Actor akWho, String asQuestion, String asB1, String asB2, String asB3, Float afSeconds) Global Native
Int Function WindowAnswer(Actor akWho) Global Native
; IntelEngine.ini: the key that hands the window bar the keys (DirectInput code), and whether windows pause the game.
Int Function ChoiceKey() Global Native
Bool Function ChoicePauses() Global Native
; Whether they once followed the player (as the living world has seen it) and are not of the player's party now.
Bool Function OnceFollowed(Actor akActor) Global Native
; The home the player gave them (SeverActions), None when they were given none.
ObjectReference Function GivenHome(Actor akActor) Global Native
; Left somewhere by the player, they have walked home since: the living world's "left at" is where they are now.
Function HomeReached(Actor akActor) Global Native
; A story's offer was made and got no answer (or two stories were open): it waits and is not made again for some hours.
Function ArcOfferUnanswered(Int aiArc) Global Native
; H41: a story's asker knocked at the player's door and nobody came: the story keeps; the first time they call once
; more the better part of a day later (by day), after that it waits for the two to meet (ArcBridge::KnockedInVain).
Function ArcKnockedInVain(Int aiArc) Global Native
; H42: the game is paused by a menu of its own (the map, the inventory, the game's menu): the window bar's clock
; stands meanwhile, as the people's clock does (PlayClock.h).
Bool Function GamePaused() Global Native
; H43 (Absence.h): people close to the player, apart from them for days. The scene-maker wrote a scene of these two and
; marked it as being about the absence (the answer's own field): true when they were the two seated for it (what each
; made of it is then their memory, written by the DLL), false when it is a scene like any other.
Bool Function AbsenceSpoke(Actor akOne, Actor akOther, String asFactOne, String asFactOther) Global Native
; Game days this person and the player have been apart (below 0: no record says).
Float Function AbsenceDays(Actor akWho) Global Native
; Test hook: what is on record of this person and the player and whose turns were had goes to IntelEngine.log
; ("Absence: test:"); with somebody given, theirs is the next turn (they still need a tie on record and somebody of
; their place who shares the absence).
String Function AbsenceDebug(Actor akWho) Global Native
; The player came to somebody who waits with a story's request and spoke, and they answered from their own prompt,
; which holds the request. ArcReadAsked has the talk read for whether that answer was the request itself;
; ArcAskedSpoken says what came of it: -1 while it is read, 0 it was not (the story's opening is asked for, as on any
; visit), 1 it was (nothing is asked of them a second time).
Function ArcReadAsked(Int aiArc) Global Native
; H35: what happened out of the player's sight, written into this one's memory (never the player's own). SkyrimNet
; drops an event whose originator is far from the player; a memory it keeps (Core.SendPersistentMemory).
Function RememberApart(Actor akWho, String asText) Global Native

; H37: who in the house the player is in hears a knock at its door and may say so: the person nearest the player in
; that room, within talking distance, awake, not fighting, not in a scene; never akVisitor. None when nobody is.
Actor Function HearsTheDoor(Actor akVisitor) Global Native

; H36: the road is walked (Approach.h). RoadSecondsLeft: real seconds of road still ahead of somebody who set off for the
; player at afSetOffGameTime: 0 once they have come as far as the player's surroundings, -1 when where they come from is
; not known (no door leads from there to where the player is). ComesFrom: where such a walker comes into the player's
; surroundings, as {x, y, z from the player, kind} for MoveTo: kind 1 through a door on their way that is near (their
; own door, the town's gate), kind 2 far out on the side they come from, kind 3 the same with the ground's height still
; being looked at (ask again a moment later: nothing waits inside a frame); empty when not known or the player is in a
; room. LastStretchSeconds: how long the walk from there may take before it counts as not getting there.
Float Function RoadSecondsLeft(Actor akWho, Float afSetOffGameTime, Bool abHurries) Global Native
Float[] Function ComesFrom(Actor akWho) Global Native
Float Function LastStretchSeconds(Float afUnits, Bool abHurries) Global Native

; H35: how far (in the plane) the one on an errand has come since this was last asked for their slot; -1 when it was
; not asked before. The point asked from is then here. (StuckDetector::ProgressSinceAsked; memory only.)
Float Function ErrandProgress(Int aiSlot, Actor akAgent) Global Native

; H35: the player and this one are still talking: they spoke to the player in the last two minutes, or the player
; has and they answered within the last five, or a line of theirs is on its way (real seconds; a chat with somebody
; else does not count). What keeps a meeting or a visit from ending in the middle of a talk (Travel.TalkGoesOn).
Bool Function TalkAlive(Actor akWho) Global Native

; H34: a name that has stood for nobody in the game. True when a story this one has a part in speaks of it: somebody
; the story only talks about. The story's people who speak of that name know from then on that nobody can be led there.
Bool Function ArcOutOfReach(Actor akWho, String asName) Global Native
Int Function ArcAskedSpoken(Int aiArc) Global Native
; Whether the window bar takes the keys the moment it appears (IntelEngine.ini ChoiceFocus).
Bool Function ChoiceTakesKeys() Global Native
; A window answered by holding a key while the game goes on (ChoiceHoldInput in the DLL): the bar with aiCount answers
; is up in this Magelight view. Returns how long an answer must be held, in milliseconds; 0 when this window cannot be
; answered that way here. The DLL sends "IntelEngine_ChoiceHeld" ("token|index") once an answer was held for its time.
Int Function ChoiceHoldArm(Int aiView, Int aiCount, String asToken) Global Native
Function ChoiceHoldDisarm() Global Native
; A walk home, a door at a time. aiSide 0: the door to walk to now (the way out of the room they are in, or home's front
; door when they are out of doors); None when the way is straight. aiSide 1: where going through that door puts them.
ObjectReference Function WalkDoor(Actor akWalker, ObjectReference akHome, Int aiSide) Global Native
; Whether they stand at that door.
Bool Function AtDoor(Actor akWalker, ObjectReference akDoor) Global Native
; Somebody leads the player to a place (NPCTasks.LeadTheWay): the far side of its door when the place has an inside one
; may walk into (a house, an inn, a hall), None when it has none or a dangerous place lies behind it. abGoesIn: they go in
; now (the house is opened to the two of them, and the log says whether they go in, or why not).
ObjectReference Function GuideDoor(Actor akGuide, ObjectReference akGoal, Bool abGoesIn) Global Native
; Whether they are in the room that door stands in (read by the DLL: a room nobody is in is not loaded).
Bool Function InRoomOf(Actor akWho, ObjectReference akDoor) Global Native
; Another mod's scene with the player in it (OStim) runs right now, as that mod's own events told.
Bool Function SceneWithPlayerNow() Global Native
; A look at somebody on a walk home, written to the log when they are not getting anywhere. Returns what holds them:
; "" (on their way, or not looked at this time), "notarget", "scene", "held", "other" (another package runs) or "still".
String Function WalkLook(Actor akActor, ObjectReference akHome, Keyword akLink, Package akWalk) Global Native
; Prepared for SkyrimNet's Actions V2: true when SkyrimNet has checked by itself that the NPC agreed to act (its V2
; action set is the one offered) and IntelEngine.ini AskAfterActionCheck is auto. Always false on SkyrimNet 1.4.2.
Bool Function ActionCheckStandsIn() Global Native

; B3 (2026-12-09): one who waits at their meeting without a task slot (Travel.ParkWaiter) counts as busy with a task for
; the DLL's choosers (the story director, the scenes between NPCs, the people a search asks, the greetings of those who
; know the player), as one in a slot does. Not saved: Travel says it again at every load.
Function WaitsWithoutSlot(Actor akActor, Bool abWaits) Global Native
