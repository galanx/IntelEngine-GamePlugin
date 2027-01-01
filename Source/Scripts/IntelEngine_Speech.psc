Scriptname IntelEngine_Speech Hidden
{Native functions of IntelEngine.dll about a visitor's line (4.1, Approach.h in the native plugin).

They are in a script of their own, and every new native function goes here or into another script like it, because
of a limit of the game: one script holds at most 511 global functions. One more, and the game logs "Class
IntelEngine overflowed the static count field while linking. The class is marked as invalid", and from then on not
one function of that script can be called: the whole mod is dead, with no other sign than the script log. That
happened in a test build on 2026-12-03, when IntelEngine.psc went from 510 to 513. IntelEngine.psc stays at 510 or
below (SKSE/tests/RunStaticCountCheck.py holds every script to it).}

String Function GrievanceAnswer(String response) Global Native

; 4.4. A waiting companion still has their own packages. Only StartTrip gives them an actual order.
String Function ParleyLine(Int offer, Actor representative, Int terms, Int phase, String asked, String reply) Global Native
Actor Function TradeGuest(Actor messenger, Int epoch, Int offer, String ledger, Int leaderID, Float day) Global Native
Int Function ColumnPass(Int operation, Int owner) Global Native
Int Function JoinColumn(Actor who, ObjectReference target, String goal, String plan, Int speed, Float day, Int epoch, Int batch, Int owner) Global Native
Int Function ColumnStep(Actor who, Int ticket, ObjectReference target, ObjectReference via, Bool usingVia, Float day, Int owner, Bool inDialogue) Global Native
Function LeaveColumn(Actor who, Int ticket, Int owner) Global Native
Int Function DepartureBatch() Global Native
Bool Function CanTravelInCompany(Actor who) Global Native
Function PostponeDeparture(Int ticket) Global Native
Bool Function JoinDepartures(Actor who, String goal, String plan, Int speed, Float day, Int epoch, ObjectReference expected, Int batch) Global Native
Int Function NextDeparture(Float day) Global Native
Actor Function WaitingTraveller(Int ticket) Global Native
String Function DepartureGoal(Int ticket) Global Native
String[] Function TakeDeparture(Int ticket, Actor who, ObjectReference actual) Global Native
Function CancelDepartures() Global Native
ObjectReference Function ViaRoad(Actor who, ObjectReference goal) Global Native
Bool Function RoadBlocked(Actor who) Global Native
Float[] Function LocalRoadStep(Actor who, ObjectReference goal) Global Native
; 0 unavailable, 1 door, 2 inn, 3 request a blank courier page, 4 page sealed
Int Function PostStoryLetter(Actor author, String words, String venue, String hour, Bool urgent, ObjectReference sheet) Global Native
Bool Function CollectInnPost(Actor keeper) Global Native
; Next release: the letter PostStoryLetter has just taken from this person is asked for once more, in full (LetterPen.h). why: what the
; story engine said of it. False: it stays as it is.
Bool Function WriteLetterInFull(Actor writer, String why) Global Native
; Somebody of the household opened to a caller while the player was out (the DLL's HouseholdRuntime.inl): what they have to tell the
; player now ("" when it is no moment for it), and once their line was heard the fact for their own record ("" before that).
String Function CallerToTell(Actor teller) Global Native
String Function CallerTold(Actor teller) Global Native
; What a visitor remembers of the paper they have just left, when somebody opened; "" when nobody came to the door.
String Function MetAtDoor(Actor visitor) Global Native
; Test hook (IntelEngine_StoryEngine.DebugCameBy).
String Function DebugCameBy(Actor visitor, String words) Global Native
String Function StampCourierLetter(Actor sender, String message) Global Native
Int Function GrievanceRoute(Actor guest, String ticket, Bool allowRoad) Global Native

; An event as it is told to those who stand by ("was told that ... will do it"), with whoever it is about at its head: SkyrimNet
; shows it as it is written, and a model that reads it without a name takes it for somebody else's doing (Narrated.h).
String Function NamedNarration(Actor akWho, String text, Actor akTarget = None) Global Native

; Not about a line, and no native: the name a story, a bounty or a battle gives to somebody we have placed, so that it stays on
; them. The mod Real Names - Extended names whoever comes into the game a few seconds later, and a story's "Elian the Merchant"
; was "Leofa [Bandit Chief]" when he fell. It takes the name it finds under this key of its own; without it, nobody reads the key.
Function CallThem(Actor akWho, String asName) Global
    If akWho != None && asName != ""
        StorageUtil.SetStringValue(akWho, "RNE_Name", asName)
        akWho.SetDisplayName(asName, true)
    EndIf
EndFunction

; ... and it goes with them. The id of somebody taken out of the game is handed out again, and that mod would call whoever gets
; it by the name of the dead.
Function NameGoes(Actor akWho) Global
    StorageUtil.UnsetStringValue(akWho, "RNE_Name")
EndFunction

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

; 4.4: the everyday talk of the towns (TalkBridge.cpp). The two switches, told with the living world's settings. An exchange in
; passing, handed over by the event IntelEngine_TalkInPassing: who the other one is and what is said (None and "" once it is no longer
; theirs), and whether it was said. TownTalkDebug is a test hook: "look" looks through the towns now, "speak" has two people speak as
; soon as they can; both say how things stand.
Function TownTalkSwitches(Bool abEveryday, Bool abPassing) Global Native

; "Accepted quests have no time limit" (QuestTime.h), told at every load and every change. Taken back, whatever is open and past its day,
; or close to it, gets some days more.
Function QuestLimit(Bool abNone) Global Native
Actor Function PassingWith(Actor akTeller) Global Native
String Function PassingWords(Actor akTeller) Global Native
Function PassingDone(Actor akTeller, Bool abSaid) Global Native
String Function TownTalkDebug(String asWhat) Global Native

; What became of an answer for a scene between two NPCs, written into IntelEngine.log (the log players post): kept,
; or left out and why. An answer that was paid for and left out is a defect to be found there.
Function SceneAnswer(String what) Global Native

; 4.3: a scene between these two was put off. If it came of the turn the place the player is in has of its own, that place
; has its turn again in about ten minutes of play instead of twenty (StoryEngine.PutOffScene).
Function SceneGivenBack(Actor akA, Actor akB) Global Native

; Not about a line either. The news a request for a rumor offered (News.h). NewsPair: the two it passes between, teller
; first, by the number the answer names, or by their names where it names no number; empty when it offered no such news
; or the two are no longer within reach of each other. NewsKept: "" when it may be told in these words, else why not.
Actor[] Function NewsPair(String id, String teller, String listener) Global Native
String Function NewsKept(String id, Actor teller, Actor listener, String rumor) Global Native

; Not about a line either. A scene or a rumor between two NPCs, kept as a memory of each of them (SkyrimNet's own, of
; low weight; no model is asked): the same two once a game day, one person twice, thirty a day in all. An empty text
; keeps nothing for that side; never with the player or the dead.
Function RememberBetween(Actor akA, Actor akB, String textA, String textB, Bool abRumor) Global Native

; Record one successful exchange and return a plausible next listener, if any.
Actor Function GossipPassed(Actor akFirst, Actor akFrom, Actor akTo, String text) Global Native
Bool Function GossipRepeat(Actor akFrom, Actor akTo, String text) Global Native
Int Function TakeReturnSeam() Global Native
String[] Function NewerAccount(Actor first, Actor second) Global Native
Bool Function StaleAbsence(Actor first, Actor second, String text, Bool marked, Bool gossip) Global Native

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
; 4.3: 3 is such a child with nobody to ask, no face they were told of and no house of the player's: they stay at home.
Int Function SearchPlan(Actor akSearcher, Bool abAskedBefore = false) Global Native
; 4.3: the same asked before a visit counts as one. False only for such a child.
Bool Function SearchMayGo(Actor akSearcher) Global Native
; The same for somebody who brings a story to the player (a tale's asker): 0 or 1 only, they always come.
; A personal inquiry starts from the searcher's knowledge, independent of a quest courier.
Int Function SearchForNews(Actor akSearcher) Global Native
; Journey state belongs to this save. 0 sets out, 1 arrives, 2 ends early.
String Function RememberJourney(Actor akWho, String asPurpose, Int aiStage) Global Native
Int Function SearchPlanComing(Actor akSearcher) Global Native
Actor Function SearchLocal(Actor akSearcher) Global Native
; In town now: the one they ask becomes the first fitting person they come across (the one chosen when they set out
; when nobody fits), and is returned.
Actor Function SearchMeet(Actor akSearcher) Global Native
Actor Function SearchNext(Actor akSearcher) Global Native
Bool Function SearchWalking(Actor akSearcher, Actor akLocal, Float afNow) Global Native
String Function SearchAsk(Actor akSearcher, Bool abHeard) Global Native
String Function SearchFact(Actor akSearcher, Bool abSawPlayer) Global Native
Int Function SearchDebug(Int aiPlan) Global Native

; 4.2, a test hook: how the mod sees somebody as a child of the player's (KinBridge.cpp; logged as "Kin: test:").
; 0 nobody SkyrimNet Kinship records as such, 1 one who is not grown, 2 grown and the two have met (or nothing says
; for sure that they have not), 3 grown and SkyrimNet's answer not in yet, 4 grown and for sure never met.
Int Function KinLook(Actor akWho) Global Native
; 4.2: what a visit that sets out now is, asked before the visit itself changes what is on record: "" for anybody but
; a grown child of the player's who has for sure never met them; for such a one what they know of the player and
; what they do not ("X and Y have never met. X has always known that Y is X's father, ...").
String Function KinFirstMeeting(Actor akWho) Global Native
; 4.3: whether they may go up to the player (aiHow 0: somebody told them what the player looks like, or they know the way
; to the house the player is in) and whether they would know the player on sight (aiHow 1: the first of the two alone).
; True for anybody who has met the player, or is no child of theirs.
Bool Function KinMayApproach(Actor akWho, Int aiHow) Global Native

; H3 (2026-12-08): what somebody who came because they missed the player, or on the player's invitation, would like
; to do with them: "kind|place|location id" (kind: drink, meal, market, walk, hunt), or "" for nothing.
String Function OutingFor(Actor akWho, Bool abInvited) Global Native

; 4.3: one the player is close to, by the same reading: a friend, an old companion, the one they love, their own child.
; False for whoever is on bad terms with them (Travel.MeetingWord).
Bool Function OutingFriend(Actor akWho) Global Native

; What goes before the matter somebody brings to the player (a story's asker, a quest's giver, a visitor): their
; reaction to seeing the player again where the two have real history, how long it has been for an acquaintance,
; "" for a stranger or when they have not been apart (the DLL decides: Greetings::ArrivalMeeting).
String Function ArrivalMeeting(Actor akWho) Global Native
; That the two know each other, and from what, in one sentence: for a line that does not go through ArrivalMeeting (it holds
; this already). As the record stands now. "" where nothing is on record: a stranger stays one.
String Function OnRecordWords(Actor akWho) Global Native

; A memory of the outing for the one who went along with the player (SkyrimNet), at the place it was.
Function RememberOuting(Actor akWho, String asText, String asPlace) Global Native

; C8 (2026-12-08): the person a fetch or an escort is for is in a real quest's scene, or a quest of the player's is
; moving them right now (their current package is its own). IntelEngine's own journal ties do not count.
Bool Function QuestMovesNow(Actor akWho) Global Native

; An existing journey may continue past idle background dialogue once speech has ended.
Bool Function TravelSceneHolds(Actor akWho) Global Native

; A6 (2026-12-09): how many a side brings up in this wave, as the setting "Soldiers per side at most" makes it
; (8, 5, 4, 3, 2 at 22, the default; 0 past the fifth).
Int Function BattleWaveSize(Int aiWave) Global Native

; A4 (2026-12-09): a question delivered out of the player's hearing: one model call for the recipient's answer
; (their bio and what they remember). Returns the request's stamp, 0 when nothing could be asked.
Int Function AskForAnswer(Actor akRecipient, Actor akCourier, String asQuestion, String asMessage) Global Native

; The answer to the courier's request: "" while awaited, "-" when there is none (never invented), else the answer.
String Function TakeAnswer(Actor akCourier, Int aiStamp) Global Native

; 4.3: a message for somebody. Whom the words mean: a whole name anywhere in the land, a title and its hold ("the jarl",
; "the steward of Riften"), a name and where they live ("Jon of Dawnstar"). None: nobody, or several it could be.
; RecipientDoubt then says who they are ("Jon (Dawnstar) or ..."), "" when nobody was in doubt.
Actor Function MessageRecipient(String asName, Actor akMessenger) Global Native
String Function RecipientDoubt(String asName) Global Native
; An errand takes its number when it sets off. MessageHanded, first thing when the messenger stands before the one it is
; for: 1 it is handed over now (the plugin keeps it as a memory of those it concerns), 0 the same arrival came in twice
; and somebody is at it already, 2 it was handed over before (nothing is said again). Who sent it: the actor, or only a
; name, or neither. abHeard: the player is there.
Int Function NewMessageErrand() Global Native
Int Function MessageHanded(Int aiErrand, Actor akMessenger, Actor akRecipient, Actor akFrom, String asFrom, String asWords, String asQuestion, Bool abHeard) Global Native
; They were asked to come somewhere, and it stands in their calendar.
Function MessageMeeting(Int aiErrand, String asWhere) Global Native
; The handover as the player sees it, for the recipient, the messenger and the player alone: whoever else is in the room
; learns only what the recipient says to it. False: this SkyrimNet cannot, then it is narrated as everything else is.
Bool Function MessageSaid(Actor akRecipient, Actor akMessenger, String asLine) Global Native
; The answer this messenger takes back, kept with the message. False: there is no open question of theirs.
Bool Function MessageAnswered(Actor akMessenger, String asAnswer) Global Native

; C9 (2026-12-09): whether this text names them (their name, whole words, any language): nobody is told a rumor
; about themselves.
Bool Function NamedIn(Actor akWho, String asText) Global Native
; The unique cell named by an explicit inside qualifier, never a nearby or fuzzy match.
Cell Function QualifiedRoom(String asName) Global Native
; After a destination was refused: the places it could have meant, "A; B, its hold; C", at most four, each of them a name
; that leads somewhere. "" when it was not ambiguous.
String Function TravelChoices(String asPlace) Global Native
; 4.4: a stay whose end could not be read as a time: -1 a figure in it, 1 until the one who said it comes back or calls, 0 some other end.
Int Function StayMeant(Int aiAfter, String asSaid, String asPlayer) Global Native
; 4.4: SkyrimNet's own groups in the lists of who is left out of the talk (Core.OnAskGroups): the next question, and what came back.
String Function NewsGroupToAsk() Global Native
Function NewsGroupAnswer(String asQuestion, String asAnswer) Global Native
; Consent depends on what was proposed even if the room cannot be found.
Bool Function QualifiedEntry(String asName) Global Native
; C23: whether a trip that was their own idea stays talk (they are with the player, or it is a dungeon). akGoal None: no
; such place was found. abHome: it is a home (IntelEngine.GetLastResolvedHomeCellId).
Bool Function OwnIdeaStaysTalk(Actor akWho, ObjectReference akGoal, Bool abHome) Global Native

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
; 4.3+: how a trip ends that the player sent them on (OpenStay.h of the DLL): 0 they wait there, 1 they stay until called for,
; 2 they come back and tell. asUntil: how long or until when, in English as ParseTimeCondition has it, "" for not said.
; TripSpan: "three hours" in game hours; TripUntil: "until eight" as a game day; both below 0 for the other kind and for none.
Bool Function MarkerHere(Actor who, ObjectReference goal) Global Native
Bool Function OutsideDoor(ObjectReference doorRef, String destination) Global Native
Float[] Function TripPlan(String asWord, String asUntil) Global Native
Int Function TripEnds(String asWord, String asUntil, Bool abTold, Bool abElsewhere) Global Native
Float Function TripSpan(String asUntil) Global Native
Float Function TripUntil(String asUntil) Global Native
; Who stays where the player asked them to until called for (IntelEngine_Stay). afUntil: the day it ends, below 0 for none.
Bool Function StayBegin(Actor akWho, ObjectReference akMarker, String asPlace, Float afUntil, Bool abFollows) Global Native
Bool Function StayEnd(Actor akWho) Global Native
; Runtime identity of an open stay, or zero while a slot holds them as agent or target. Claimed once.
Int Function StayTicket(Actor akWho, Int[] aiStates) Global Native
Bool Function ClaimStay(Actor akWho, Int aiTicket) Global Native
Bool Function StayOpen(Actor akWho) Global Native
Bool Function StayMayHold(Actor akWho) Global Native
Float Function StaySince(Actor akWho) Global Native
Float Function StayUntil(Actor akWho) Global Native
ObjectReference Function StayMarker(Actor akWho) Global Native
String Function StayPlace(Actor akWho) Global Native
Actor[] Function StayPeople() Global Native
; What people say where they are now, gathered to be told to the player (a trip with a report): False for nothing new.
Bool Function TripListens(Actor akWho) Global Native
; What they heard there ("" for nothing), once: from here on it has been told.
String Function TripHeard(Actor akWho) Global Native
; Left somewhere by the player, they have walked home since: the living world's "left at" is where they are now.
Function HomeReached(Actor akActor) Global Native
; A story's offer was made and got no answer (or two stories were open): it waits and is not made again for some hours.
; Nor before the two have been apart, or the player speaks to them.
Function ArcOfferUnanswered(Int aiArc) Global Native
; The player asked for the offer to be brought up again later: it comes up some hours on, in the same room too.
Function ArcAskLater(Int aiArc) Global Native
; True when the offer about to go out was counted as a moment before: made, and the two not apart since, or counted when
; they set out the last time, which never reached the player.
Bool Function ArcOfferCounted(Actor akAsker, Int aiArc) Global Native
; H41: a story's asker knocked at the player's door and nobody came: the story keeps; the first time they call once
; more the better part of a day later (by day), after that it waits for the two to meet (ArcBridge::KnockedInVain).
Function ArcKnockedInVain(Int aiArc) Global Native
; The setting "Title stories come" (4.3): 0 now and then, 1 often, 2 always. It counts only with "Stories that come with
; your titles" on (IntelEngine.ArcTitleStories; this one is here because of the limit above).
Function ArcTitleShare(Int choice) Global Native
; The two settings for the shape of the story, 0..2 each: how strong a run of demanding moments may get, and how long each
; turn of the story lasts. Neither changes how often something happens. Anything else counts as the usual 1.
Function DirectorShape(Int aiIntensity, Int aiPhaseLength) Global Native
; Test hook, as the dashboard's "End quietly" asks for it: the story closes at its next look as if it had never happened.
Bool Function ArcEndQuietly(Int aiArc) Global Native

; The asker has made the request: the player has heard of the death a hunt is about. From here on it is not taken back
; because the two had been close (ArcBridge::DeathOff), also while the offer waits for its answer.
Function ArcDeathTold(Int aiArc) Global Native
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
; visit), 1 it was (nothing is asked of them a second time), 2 it was, and the player has said something to them since.
Function ArcReadAsked(Int aiArc) Global Native
; H35: what happened out of the player's sight, written into this one's memory (never the player's own). SkyrimNet
; drops an event whose originator is far from the player; a memory it keeps (Core.SendPersistentMemory).
Function RememberApart(Actor akWho, String asText) Global Native

; H37: who in the house the player is in hears a knock at its door and may say so: the person nearest the player in
; that room, within talking distance, awake, not fighting, not in a scene; never akVisitor. None when nobody is.
Actor Function HearsTheDoor(Actor akVisitor) Global Native
Function HearKnock(Actor akGuest, Actor akListener, String asText) Global Native
Actor Function DoorHelper(Actor akVisitor) Global Native
Bool Function FreeForDoor(Actor akInside) Global Native
; Private context only. Cleared on the first line, dismissal, timeout or load.
Function VisitHint(Actor akSpeaker, Int aiMode) Global Native
Int Function VisitReaction(Actor akListener, Actor akGuest, Int aiOpinion, Float afSinceGuest, Float afSinceObjection, Int aiDraw) Global Native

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

; A finished sentence about akWhose's trip to asPlace. Where the whole of asPlace is a word of direction ("inside", "nach
; draussen"), it is said as people say it: "arrived at inside" comes back as "is inside now". Anything else comes back as it was.
String Function PlainWay(String asText, String asPlace, Actor akWhose) Global Native

; H34: a name that has stood for nobody in the game. True when a story this one has a part in speaks of it: somebody
; the story only talks about. The story's people who speak of that name know from then on that nobody can be led there.
Bool Function ArcOutOfReach(Actor akWho, String asName) Global Native
Int Function ArcAskedSpoken(Int aiArc) Global Native
; 4.3: somebody with a small child of the player's at home (HomeTies.h in the DLL; no other child is ever handed out here). HomeMayLeave: whether they may set out for this kind of
; moment now, asked before they are moved; not with nobody of the family there for the child, where the child cannot come
; along. The others: a child who comes along on a visit (IntelEngine_Quests.WatchAlong moves them): how many there are,
; which, with whom, what is to be done about one now (aiTrip: 0 nothing accounts for the parent's way, 1 a task, a visit or
; the walk home, 2 time spent with the player), and that it was done (0: it could not be, ask again).
Bool Function HomeMayLeave(Actor akWho, String asKind) Global Native
; 4.3: a moment is counted for the player's pace as somebody sets off. When nobody does after all (refused at the last
; question, nobody to ask, nothing to send them on) the player's quiet time goes on as it was, or the next one waited
; for a visit that never was. abWhole false: they are busy with it out there (asking in another town), which the player
; has not seen either, but it counts for how much goes on in a day.
Function MomentUnsent(Actor akWho, Bool abWhole = true) Global Native
Int Function HomeAlong() Global Native
Actor Function HomeAlongChild(Int aiIndex) Global Native
Actor Function HomeAlongParent(Actor akChild) Global Native
Int Function HomeAlongNext(Actor akChild, Int aiTrip, Bool abApartNow, Bool abParentSeen, Bool abChildSeen) Global Native
Function HomeAlongDone(Actor akChild, Int aiWhat) Global Native

; Whether the window bar takes the keys the moment it appears (IntelEngine.ini ChoiceFocus).
Bool Function ChoiceTakesKeys() Global Native
; 4.3: whether that bar is answered by pointing at it (a headset): the arrows, Enter and Home of its hints are not at hand there.
Bool Function ChoiceByPointer() Global Native
; A window answered by holding a key while the game goes on (ChoiceHoldInput in the DLL): the bar with aiCount answers
; is up in this Magelight view. Returns how long an answer must be held, in milliseconds; 0 when this window cannot be
; answered that way here. The DLL sends "IntelEngine_ChoiceHeld" ("token|index") once an answer was held for its time.
Int Function ChoiceHoldArm(Int aiView, Int aiCount, String asToken) Global Native
Function ChoiceHoldDisarm() Global Native
String Function ChoiceVRLabels(String token) Global Native
Function ChoiceHoldEnd(String token) Global Native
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
; 4.3: somebody went through a door ahead of the player: the far side of that door, None when no door round the player leads
; to where they are.
ObjectReference Function DoorAhead(Actor akAhead, Actor akPlayer) Global Native

; The far side of a load door somebody has just used and still stands before; None otherwise (Core.GoesThroughDoor). 4.4: nor when it is no
; part of the way they are on: akGoal is on this side of it, or they used it before afSince (the game day this way began).
ObjectReference Function DoorTheyUse(Actor akWho, ObjectReference akGoal = None, Float afSince = 0.0) Global Native
; Somebody who stands where nobody can walk: the way from there to the nearest spot of the ground people walk on, as three
; offsets. Empty when they stand on it, or when none is near (Core.StepsOntoGround).
Float[] Function StepToGround(Actor akWho) Global Native
; Somebody who waits at a door for the player to come after them: a few steps from where it sets people down, on ground one
; can walk on, as three offsets from the door. Empty when they are at that door and abAgain is false (Core.SetBesideDoor).
Float[] Function WaitingSpot(Actor akWho, ObjectReference akDoor, ObjectReference akGoal, Bool abAgain) Global Native
; Somebody who is moved out of sight on their way to akTarget: a spot of the ground one can walk on, about so far behind them
; (behind what the player looks at when it is the player; ahead of it for a distance below zero) and where the player does not
; see them appear, as three offsets. Empty when no such ground is in memory; one number alone when the player sees all of it
; (Core.SetDownBehind).
Float[] Function GroundBehind(Actor akWho, ObjectReference akTarget, Float afDistance) Global Native

; 4.3: is the game playing its own opening, from the cart to the way out of the keep? Nothing of ours begins then, at any level.
Bool Function InOpening() Global Native
; Does the player see them where they stand now, by the camera, wherever it is turned (Core.PlayerCanSee)?
Bool Function PlayerSees(Actor akWho) Global Native
; Would the player see somebody appear where this door sets people down, or a few steps around it? False when they are in another room.
Bool Function SeenAtDoor(ObjectReference door) Global Native
; Whoever leads the player in this slot was put at the end of the way by the game, in one step: where to go on from beside
; the player, as three offsets from the player. Empty for a guide on their own feet (NPCTasks.BroughtBack).
Float[] Function CarriedOff(Actor akGuide, Int aiSlot) Global Native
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
Int Function RoadAid(Actor who, Int action, Bool reached) Global Native
Bool Function RoadInDanger(Actor who) Global Native
ObjectReference Function PublicMeetingPoint(Actor who) Global Native

; 4.3: a companion handed a story's item to its owner for the player (the errand's own record says who). What the owner
; pays goes back with them when the player is not there: who carries it (it is in their pack), None when the player is
; paid as ever. abStory: one of the stories (IntelEngine_Arcs), else one of the mod's own quests. aiThanks: what is given
; on top, kind * 100 + which (IntelEngine_Arcs.ThankWith). With nothing to carry it only says who brought it.
Actor Function RewardCarrier(Int aiStory, Bool abStory, Actor akPayer, Int aiGold, Int aiThanks = 0) Global Native
; A companion brought it, whoever is to pay is not where the player is, and nobody takes the pay along.
Bool Function PaidApart(Int aiStory, Bool abStory, Actor akPayer) Global Native
; That companion is with the player again: hands over what they were given, and how much it was (0: nothing).
Int Function ErrandPurse(Actor akCourier, Int aiTicket) Global Native
; ... and what was sent along as thanks, once (kind * 100 + which; 0 nothing). With nobody (None): of an errand that was
; broken off on the way back (StrandedThanks says which one, 0 none). Whom it is from: ErrandOwner.
Int Function ErrandThanks(Actor akCourier, Int aiTicket) Global Native
Actor Function ErrandOwner(Int aiTicket) Global Native
Int Function StrandedThanks() Global Native
; 4.4: one order, one choice. Something SkyrimNet's model starts for akWho (akTarget and asName: to whom, or where to; asContent: what
; they are to say): does it come of the player's order that an errand of a story is offered or under way for? 0 no, 1 yes, 2 their
; answer is not in yet. abLast: nobody waits any longer, and an answer still to come counts no more. See Core.ComesOfOrder.
Int Function ErrandCovers(Actor akWho, Form akTarget, String asName, String asContent, Bool abLast) Global Native

; 4.3: a companion sees a whole story through, step by step, as far as they can without the player (the DLL's Journeys.cpp).
; Sent as from the dashboard. False: that story is not open.
Bool Function SendForStory(Actor akCompanion, Int aiStory) Global Native
; What lies ahead of a story for a companion alone, as the dashboard is told it.
String Function StoryAhead(Int aiStory) Global Native
; Who spoke with somebody for the player and is to be given this thing of the story (None: the player is, as ever).
Actor Function JourneyTaker(Int aiStory, Int aiProp) Global Native
; ... and it goes into their hands from wherever it is. False: it was never put anywhere yet.
Bool Function JourneyTake(Int aiStory, Int aiProp, Actor akTaker) Global Native
; 4.3: for the dashboard alone, never for a model (Reasons.h). How a task ended, cancelled ones as well; and what went
; wrong: "call" a prompt without an answer (asWhat: its name), "travel" a journey that came to nothing, "clean" something
; put back in order. abSecret: it tells of somebody on their way who has not shown themselves.
Function TaskEnded(Actor akWho, String asType, String asTarget, String asResult, String asOrigin, String asReason, Float afBegan, Bool abReckoned) Global Native
Function NoteTrouble(Actor akWho, String asKind, String asWhat, Bool abSecret = false) Global Native
; The dashboard's key as the player reads it ("Shift+7"), for the menu's first page. "": nothing shows the dashboard here, or its
; key is off.
String Function DashboardKey() Global Native
; Check one manual Director order. One warning covers all eligible open journal objectives for this actor.
String Function DirectorObjective(Actor npc, Bool asking) Global Native
; Test hook (Core.DebugStoryModel): "silent" (the stories' model has given no answer twice), "cut" (its answers end halfway), "answer" (a
; whole one came), "again" (what is said once a session or a save may be said once more). "" only says how things stand.
String Function DebugStoryModel(String asWhat) Global Native

; 4.3: whoever keeps an inn has news for the player while they stay (IntelEngine_Arcs.BringUpRumor). RumorHeld is for the log
; alone: why not yet, that many seconds after the player came in (asWhy "": what the plugin itself saw last), each new reason
; once; abOver: the stay is over and nobody told them anything. RumorAsked: the line was asked of them, so nobody else's
; greeting is sent on top of it (no visitor, as NoteLineAsked has it). RumorDebugFresh is a test hook: the number of what
; would be told in this hold, or of asText, put round there when there is nothing.
Function RumorHeld(Float afSeconds, String asWhy, Bool abOver) Global Native
Function RumorAsked(Actor akTeller) Global Native
Int Function RumorDebugFresh(String asText) Global Native

; A nearby authored conversation or the player's own dialogue. Retry optional speech later.
; Never use this to stop a package, cancel a player command or infer an NPC is unavailable.
Bool Function ScriptedDialogueBusy() Global Native

; Next release: a leader's letters (RulerMail.h). Once a political turn; abMay: letters are switched on. DebugRulerLetter is a test
; hook: the leader of asFaction writes now, about asWhy ("risen", "left", "foe", "war", "peace") and the other side asOther.
Function RulersWrite(Bool abMay) Global Native
String Function DebugRulerLetter(String asFaction, String asWhy, String asOther = "") Global Native

; 4.4: people with an aim of their own (OwnAimsBridge.cpp). AimMet: these two have had their scene. AimWhispered: what they are having is
; between them, and goes on no list. AimPaperPut: the sheet the DLL
; asked for is in the pack, or not. AimLooksAt: whom somebody keeps an eye on just now (event IntelEngine_AimLook, whose number aiLook is),
; once. AimLookOver: they still look there because of that one, and may look elsewhere again. WritingKinds: two switches of the settings. AimsNow, AimMakes and DebugAim are test hooks: who has what in
; hand, what akWho could make where they stand, and the next step of akWho's (or of everybody's) due at once.
Function AimMet(Actor akOne, Actor akTwo) Global Native
Bool Function AimWhispered(Actor akOne, Actor akTwo) Global Native
Function AimPaperPut(String asTitle, Bool abThere) Global Native
Actor Function AimLooksAt(Actor akWho, Int aiLook) Global Native
Bool Function AimLookOver(Actor akWho, Actor akAt, Int aiLook) Global Native
Function WritingKinds(Bool abLettersInFull, Bool abOwnAims) Global Native
String Function AimsNow() Global Native
String Function AimMakes(Actor akWho) Global Native
Function DebugAim(Actor akWho = None) Global Native

; 4.4: the look at somebody on an errand (the DLL's JourneyWatch; Travel.CheckErrand asks). ErrandLeg: a leg begins (afReckoned: the day they
; should be there by the length of the way). ErrandLook, before anything is done (afSince: the day this leg began): 0 on as ever, 1 whom they go to is nowhere just now, 2 gone
; for good, 3 there and too late for it. ErrandStands, when nothing came of it: 0 they wait for something or are out of sight, 1 they should be walking, 2 the leg's time
; is up, 3 as 1, and their walk is not on them. ErrandHeld: what keeps them that only the script knows (3 talk, 4 a scene or another order, 5 a locked door, 0 neither of the first
; two). ErrandAgain: may their walk be given to them again? ErrandFree, once the old one is off (abBusy: the script
; knows of a talk or another order): may it go on now? ErrandWalks: it did. ErrandBack: they turn back with what there is to tell; false on the way back.
Function ErrandLeg(Actor akCourier, Int aiTicket, Float afReckoned, Float afHours) Global Native
Int Function ErrandLook(Actor akCourier, Int aiTicket, ObjectReference akGoal, Float afSince, Float afReckoned) Global Native
Int Function ErrandStands(Actor akCourier, Int aiTicket, ObjectReference akGoal) Global Native
Function ErrandHeld(Actor akCourier, Int aiTicket, Int aiWhy) Global Native
Bool Function ErrandAgain(Actor akCourier, Int aiTicket, ObjectReference akGoal) Global Native
Bool Function ErrandFree(Actor akCourier, Int aiTicket, ObjectReference akGoal, Bool abBusy) Global Native
Function ErrandWalks(Actor akCourier, Int aiTicket, ObjectReference akGoal) Global Native
Bool Function ErrandBack(Actor akCourier, Int aiTicket, Bool abGone) Global Native

; 4.4: a trip on horseback (the DLL's Rides). RideLook, one look at whoever travels. aiState: 0 not decided on this leg, 1 they came on
; horseback, 2 on foot, 3 the trip had them get on. aiLooks: since they were told to. abMay: the setting is on, and nobody goes with them on
; foot. Answer: 0 nothing to do, 1 get on (or stay on), 2 into the saddle, the horse is beside them, 3 off and on foot, 4 off for now.
; HorseOf: the one they sit on, or one of their own close by. HorseIsHome: it stands about where it belongs. HorseMayGo: nobody sees it or
; sits on it.
Int Function RideLook(Actor akWho, ObjectReference akGoal, Int aiState, Int aiLooks, Bool abMay) Global Native
Actor Function HorseOf(Actor akWho) Global Native
; 4.4: the horse they sit on at this moment; none while that is not certain, and never the player's.
Actor Function HorseUnder(Actor akWho) Global Native
; 4.4: right before anything is taken from a rider. -1 on foot, 0 out of the
; game's hands (it is all done in one step there), 1 they are getting on or off, or the game is letting go of them or taking them up: leave them be, 2 there.
Int Function RiderStands(Actor akWho) Global Native
; 4.4: the way of a ride that is to come off ends where the rider is: akLink leads to themselves, if it still leads to akGoal (else another
; order has given them its own by now) and they sit there firmly. WayGoesOn: on foot, with the trip going on, to akGoal again, if nobody
; has given them another one since.
Bool Function RideEndsHere(Actor akWho, ObjectReference akGoal, Keyword akLink) Global Native
Bool Function WayGoesOn(Actor akWho, ObjectReference akGoal, Keyword akLink) Global Native
; 4.4: does the horse under them stand still, on the ground? True for whoever sits on none.
Bool Function HorseStandsStill(Actor akWho) Global Native
; 4.4: does anything carry the horse under them, or does it hang in the air? Asked right before they are told to get off.
Bool Function HorseOnGround(Actor akWho) Global Native
Bool Function HorseIsHome(Actor akHorse) Global Native
Bool Function HorseMayGo(Actor akHorse) Global Native
