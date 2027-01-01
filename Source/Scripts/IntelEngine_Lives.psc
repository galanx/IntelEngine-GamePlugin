Scriptname IntelEngine_Lives extends Quest
{IntelEngine 4.0: the lives of followers the player left behind. The record and every choice are in the DLL
(LivingWorld.h, LivingWorldLives.cpp); this script does only what Papyrus must: move someone while nobody can see,
put the package of their own life on, take it off again, and let them notice the player when they meet.
At the Classic and Rumors levels of "How alive the world is" no life begins, and the ones under way end here.}

; The package of a former follower's own life (IntelEngine.esp, made by esp/EspBuilder): a sandbox near where they
; are, which holds only while they are not the player's teammate.
Package Property LifeSandbox Auto

Float Property TICK_SECONDS = 10.0 AutoReadOnly
; The longest somebody who waits for the player out of sight is held in memory for it (HoldWaiting): the six hours of the
; longest wait and the visit that follows.
Float Property HELD_WAITING_HOURS = 12.0 AutoReadOnly
; Below every package of a task (sandbox 90, travel 100), so the player's errands always win.
Int Property PRIORITY_LIFE = 40 AutoReadOnly

Int Property ORDER_MOVE = 1 AutoReadOnly
Int Property ORDER_HOME = 2 AutoReadOnly
Int Property ORDER_RELEASE = 3 AutoReadOnly
Int Property ORDER_GREET = 4 AutoReadOnly
Int Property ORDER_KEEPSAKE = 5 AutoReadOnly
Int Property ORDER_FAMILIAR_GREET = 6 AutoReadOnly
Int Property ORDER_ROAD = 7 AutoReadOnly
Int Property PRIORITY_GREETING = 45 AutoReadOnly
Float Property GREETING_NOTICE_DISTANCE = 800.0 AutoReadOnly
Float Property GREETING_REACH = 300.0 AutoReadOnly
; This close they notice the player whichever way they face: they hear them come (LivingWorldLives.cpp).
Float Property GREETING_HEAR_DISTANCE = 400.0 AutoReadOnly
Float Property GREETING_WALK_LIMIT = 18.0 AutoReadOnly
Float Property GREETING_STREET_LINGER_SECONDS = 20.0 AutoReadOnly
Float Property GREETING_STREET_LINGER_LIMIT = 40.0 AutoReadOnly
Float Property GREETING_LINGER_SECONDS = 30.0 AutoReadOnly
Float Property GREETING_LINGER_LIMIT = 120.0 AutoReadOnly
; Somebody who came to keep the player company at their table (Greetings.h) sits a minute even in silence, and for as
; long as the two talk, ten minutes at the most.
Float Property VISIT_LINGER_SECONDS = 60.0 AutoReadOnly
Float Property VISIT_LINGER_LIMIT = 600.0 AutoReadOnly
Float Property VISIT_REACH = 150.0 AutoReadOnly
; They get up from a seat of their own first: longer than a passing greeter's walk. (Sinmir, eighteen seconds after he
; was asked, was still on his way to the chair and said his piece standing: played 2026-12-03.)
Float Property VISIT_WALK_LIMIT = 32.0 AutoReadOnly
; 4.3: met on the road. They are looked at this often, go on after so many looks without a word (three quarters of a minute;
; a menu stops the looks and their time with them), and when the player is so far off.
Float Property ROAD_LOOK_SECONDS = 2.0 AutoReadOnly
; 4.3: this near the player a word to come along is looked for (HeedFollowWord).
Float Property FOLLOW_WORD_REACH = 2500.0 AutoReadOnly
Int Property ROAD_QUIET_LOOKS = 22 AutoReadOnly
Float Property ROAD_LEFT_DISTANCE = 3500.0 AutoReadOnly
Float Property ROAD_SEEN_AHEAD = 6500.0 AutoReadOnly      ; from here somebody is known by the way they walk
Int Property ROAD_ASTRAY_LOOKS = 4 AutoReadOnly              ; looks in a row in which the two came no nearer
Int Property ROAD_RUN_LOOKS = 45 AutoReadOnly                ; so long they run after the player, in all

; Natives of this script (LivingWorldLives.cpp): the item a keepsake order hands over, and the test hooks below.
Form Function LivesOrderItem() Global Native
; Whether the one thing a keepsake order is about has really gone from this person's pack into the player's: the game's
; own report of it decides, and where there was none the two packs as counted (how many fewer of it they have, how many
; more the player has: one and one).
Bool Function LivesHandedOver(Actor npc, Int left, Int came) Global Native
Bool Function LivesCanContinueGreeting(Actor npc) Global Native
Bool Function LivesGreetingTalkActive(Actor npc) Global Native
String Function LivesFamiliarGreetingLine(Actor npc, Float earshot) Global Native
String Function LivesDebugApart(Actor npc, Float days) Global Native
String Function LivesDebugComeBack(Actor npc, Int outcome) Global Native
String Function LivesDebugKeepsake(Actor npc) Global Native
; A greeting from where they stand is -1. Otherwise 0 a greeting, 1 somebody who knows the player joins them at their table, 2
; somebody who does not (Greetings.h).
Int Function LivesGreetingVisit() Global Native
; SkyrimNet's GameMaster runs a scene in which it picks every speaker (its continuous mode): told at every look, and
; nobody of this mod's speaks up to the player while it lasts.
Function LivesSceneMode(Bool on) Global Native
; Test hooks: as if the player had last been in this person's presence `days` ago (0: never before) and they were
; `tie` to the player (0 known, 1 friend, 2 close, 3 companion, 4 child, 5 kin, 6 lover, 7 spouse, 8 affair; -1 as the
; game has it); as if the player had sat by themselves for ten minutes.
String Function LivesDebugSeen(Actor npc, Float days, Int tie) Global Native
String Function LivesDebugTable() Global Native
Function LivesDebugCarries(Actor npc, Float days) Global Native
; Met on the road (LivingWorldRoad.inl): whether road meetings are on and nobody else is on the way to the player; where the order
; out now leads, out of doors, and how far ahead of the player it begins; whether the plugin has them on the road; that they have set
; out; that it is over (arrived: they are where it led); a test's word.
Function LivesRoadOpen(Bool open) Global Native
ObjectReference Function LivesRoadGoal(Actor npc) Global Native
Float Function LivesRoadAhead() Global Native
Bool Function LivesOnTheRoad(Actor npc) Global Native
Bool Function LivesRoadBegun(Actor npc) Global Native
Function LivesRoadHurried(Actor npc) Global Native
Function LivesRoadOver(Actor npc, Bool arrived) Global Native
String Function LivesDebugRoad(Actor npc) Global Native

Float lastTick = 0.0
Actor greetingWalker
ObjectReference greetingGoal
Int greetingEpoch = 0
Actor greetingGuest
ObjectReference guestSeat
ObjectReference tablePlayerSeat
Cell guestPlayerCell
Float guestJoinedAt
Bool guestVisit

; Who is on the road now, where they walk, and where their step puts them in the end (None: home).
Actor roadWalker
ObjectReference roadGoal
ObjectReference roadPlace
Float roadX = 0.0
Float roadY = 0.0
Float roadZ = 0.0
Bool roadProtect = false
Int roadPhase = 0          ; 0 being set down, 1 walking, 2 with the player, 3 at the door they are going to
Int roadQuiet = 0          ; looks in a row without a word between the two
Int roadGone = 0           ; looks in a row that did not find them in the loaded ground (a new face takes a while to load)
Bool roadLoaded = false    ; a save came in: the game kept their package and forgot where it leads
Float roadAway             ; how far apart the two were at the last look
Int roadAstray = 0         ; looks in a row that brought them no nearer
Int roadRan = 0            ; looks spent running after the player
Bool roadFollowed   ; SkyrimNet's own follow was on them when they set out: a row left from before, nobody's word of today

Function Begin()
    {On every load (Core.Maintenance) and at a new game.}
    If !IsRunning()
        Start()
    EndIf
    greetingEpoch += 1
    StopGreetingWalk()
    StopGreetingLinger()
    roadLoaded = true
    lastTick = 0.0
    RegisterForModEvent("IntelEngine_LivesNow", "OnLivesNow")
    RegisterForSingleUpdate(5.0)
EndFunction

Event OnInit()
    RegisterForModEvent("IntelEngine_LivesNow", "OnLivesNow")
    RegisterForSingleUpdate(5.0)
EndEvent

Event OnLivesNow(String eventName, String strArg, Float numArg, Form sender)
    {From the DLL, between two ticks (LivingWorldBridge::SightTick): somebody who knows the player has caught sight of
    them and their greeting is planned, or the player came into another place and the whole look is taken now, not
    up to ten seconds on. (The user, 2026-12-04: "Isn't it technically possible that if someone knows the player,
    they react almost as soon as they have a clear view of him?")}
    If numArg >= 1.0
        lastTick = Utility.GetCurrentRealTime()
        ; SightTick can already have a greeting ready. Do not make that short opening
        ; wait for a full pass over the persistent aliases.
        Actor ready = IntelEngine.LivingWorldTakeOrder()
        If ready != None
            CarryOut(ready)
        EndIf
        Tick()
        Return
    EndIf
    Actor npc = IntelEngine.LivingWorldTakeOrder()
    If npc != None
        CarryOut(npc)
    EndIf
EndEvent

Event OnUpdate()
    Float now = Utility.GetCurrentRealTime()
    If lastTick <= 0.0 || now - lastTick >= TICK_SECONDS - 1.0 || now < lastTick
        lastTick = now
        Tick()
        LivesRoadOpen(RoadIsFree())
    EndIf
    LookAtRoad()
    If roadWalker != None
        RegisterForSingleUpdate(ROAD_LOOK_SECONDS)
    Else
        RegisterForSingleUpdate(TICK_SECONDS)
    EndIf
EndEvent

Function Tick()
    CheckGreetingLinger()
    LivesSceneMode(SkyrimNetApi.IsContinuousModeEnabled())
    IntelEngine.LivingWorldTrack()
    KeepInMemory()
    IntelEngine_Stay.Look()
    ; At most a few changes a tick; the DLL plans the next one when the last is done.
    Int done = 0
    Actor npc = IntelEngine.LivingWorldTakeOrder()
    While npc != None
        CarryOut(npc)
        done += 1
        ; A fourth order taken here used to go unserved until the native timeout.
        If done >= 3
            Return
        EndIf
        IntelEngine.LivingWorldTrack()
        npc = IntelEngine.LivingWorldTakeOrder()
    EndWhile
EndFunction

Function KeepInMemory()
    {Former and present followers whose life the DLL keeps a record of are held in this quest's aliases (LifeKeep00
    and on, IntelEngine.esp by esp/EspBuilder): a hireling's reference is not persistent, and once one walked home into
    a cell that was not loaded the game let go of them; their record froze at "near the player" and their own life
    never began (Jenassa, 2026-11-17). A filled alias keeps a reference in memory. Freed when the record lets go.}
    Int count = GetNumAliases()
    If count <= 0
        Return
    EndIf
    Actor[] keep = IntelEngine.LivingWorldKeepers(count)
    Int i = 0
    While i < count
        ReferenceAlias slot = GetNthAlias(i) as ReferenceAlias
        If slot != None
            Actor held = slot.GetActorReference()
            ; (Find in an empty array is an error line in the script log each time.)
            If held != None && (held.IsDead() || ((keep.Length == 0 || keep.Find(held) < 0) && Utility.GetCurrentGameTime() >= StorageUtil.GetFloatValue(held, "Intel_HeldUntil", 0.0)))
                slot.Clear()
            ElseIf held != None
                HeedFollowWord(held)
            EndIf
        EndIf
        i += 1
    EndWhile
    Int k = 0
    While k < keep.Length
        Actor npc = keep[k]
        If npc != None && !IsHeld(npc, count)
            ReferenceAlias free = FreeAlias(count)
            If free != None
                free.ForceRefTo(npc)
            EndIf
        EndIf
        k += 1
    EndWhile
EndFunction

Function HeedFollowWord(Actor npc)
    {4.3: told to come along through SkyrimNet's own follow. It ranks 10 and leaves no mark of a follower, so the package of their
    own life (40) held them off it: an old friend at an inn said yes and stayed in their chair. The player's word ends the stay.
    Left behind somewhere, their life goes on with its next step, as ever. A row of it that was on them already when the player
    came near is nobody's word of today and changes nothing.}
    If LifeSandbox == None || npc.IsDead() || !npc.Is3DLoaded() || npc.GetDistance(Game.GetPlayer()) > FOLLOW_WORD_REACH
        StorageUtil.UnsetIntValue(npc, "Intel_LifeFollowRow")
        Return
    EndIf
    Int row = 1
    If SkyrimNetApi.HasPackage(npc, "FollowPlayer") == 1
        row = 2
    EndIf
    If row == 2 && StorageUtil.GetIntValue(npc, "Intel_LifeFollowRow", 0) == 1
        TakeOff(npc)
        IntelEngine_Core core = Quest.GetQuest("IntelEngine") as IntelEngine_Core
        If core != None
            core.DebugMsg("Lives: " + npc.GetDisplayName() + " was told to come along: their own stay ends")
        EndIf
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_LifeFollowRow", row)
EndFunction

Function HoldWaiting(Actor npc)
    {4.3: somebody is about to wait for the player out of sight (a guide who goes in ahead, somebody brought to a place):
    held in memory like the followers above for as long as the wait lasts (NPCTasks.ClearLingerSlot takes the mark off,
    and KeepInMemory then lets them go). The references of nearly half of the game's named people are not persistent
    (Sylgja, Niranye, Brand-Shei): the game let go of such a guide the moment they were inside, they fell off the list of
    those who wait, and said nothing to the player who came in after them (a test game, 2026-12-23).}
    Int count = GetNumAliases()
    If npc == None || npc.IsDead() || count <= 0
        Return
    EndIf
    StorageUtil.SetFloatValue(npc, "Intel_HeldUntil", Utility.GetCurrentGameTime() + HELD_WAITING_HOURS / 24.0)
    If !IsHeld(npc, count)
        ReferenceAlias free = FreeAlias(count)
        If free != None
            free.ForceRefTo(npc)
        EndIf
    EndIf
EndFunction

Bool Function IsHeld(Actor npc, Int count)
    Int i = 0
    While i < count
        ReferenceAlias slot = GetNthAlias(i) as ReferenceAlias
        If slot != None && slot.GetActorReference() == npc
            Return true
        EndIf
        i += 1
    EndWhile
    Return false
EndFunction

ReferenceAlias Function FreeAlias(Int count)
    Int i = 0
    While i < count
        ReferenceAlias slot = GetNthAlias(i) as ReferenceAlias
        If slot != None && slot.GetReference() == None
            Return slot
        EndIf
        i += 1
    EndWhile
    Return None
EndFunction

Function CarryOut(Actor npc)
    Int kind = IntelEngine.LivingWorldOrderKind()
    If kind == ORDER_RELEASE || kind == ORDER_HOME
        ; Back with the player, off on one of their errands, taken up by a story, or simply home for a while:
        ; the package of their own life comes off and their own packages (or the follower framework's) run again.
        TakeOff(npc)
        IntelEngine.LivingWorldOrderDone(true)
        Return
    EndIf
    If kind == ORDER_GREET
        Greet(npc)
        Return
    EndIf
    If kind == ORDER_FAMILIAR_GREET
        GreetFamiliar(npc)
        Return
    EndIf
    If kind == ORDER_KEEPSAKE
        GiveKeepsake(npc)
        Return
    EndIf
    If kind == ORDER_ROAD
        SetOutOnFoot(npc)
        Return
    EndIf
    If kind != ORDER_MOVE
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf

    ObjectReference target = IntelEngine.LivingWorldOrderTarget()
    Actor companion = IntelEngine.LivingWorldOrderCompanion()
    ; Never in sight: nobody may vanish or appear where the player could see it. The DLL checked; the world may
    ; have moved on since, so look again.
    If target == None || npc.IsDead() || npc.Is3DLoaded() || target.Is3DLoaded()
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf
    If companion != None && (companion.IsDead() || companion.Is3DLoaded())
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf
    Bool protect = IntelEngine.LivingWorldOrderProtect()
    Float dx = IntelEngine.LivingWorldOrderOffset(0)
    Float dy = IntelEngine.LivingWorldOrderOffset(1)
    Float dz = IntelEngine.LivingWorldOrderOffset(2)
    PutOn(npc, target, dx, dy, dz, protect)
    If companion != None
        PutOn(companion, target, dx + 80.0, dy + 40.0, dz, protect)
    EndIf
    IntelEngine.LivingWorldOrderDone(true)
EndFunction

Function PutOn(Actor npc, ObjectReference target, Float dx, Float dy, Float dz, Bool protect)
    ; The package first, so they never stand at the new place with their old orders. No EvaluatePackage while
    ; they are not loaded: the engine picks the package up when their cell loads.
    If LifeSandbox
        ActorUtil.AddPackageOverride(npc, LifeSandbox, PRIORITY_LIFE, 1)
    EndIf
    npc.MoveTo(target, dx, dy, dz, false)
    ActorBase base = npc.GetActorBase()
    If protect
        ; Out at a dungeon they could meet anything: only the player could kill them while they are away.
        If base && !base.IsEssential() && !base.IsProtected() && StorageUtil.GetIntValue(npc, "Intel_LifeProtected") != 1
            base.SetProtected(true)
            StorageUtil.SetIntValue(npc, "Intel_LifeProtected", 1)
        EndIf
    Else
        Unprotect(npc)
    EndIf
EndFunction

Function TakeOff(Actor npc)
    If LifeSandbox
        ActorUtil.RemovePackageOverride(npc, LifeSandbox)
    EndIf
    Unprotect(npc)
    If npc.Is3DLoaded()
        npc.EvaluatePackage()
    EndIf
EndFunction

Function Unprotect(Actor npc)
    If StorageUtil.GetIntValue(npc, "Intel_LifeProtected") == 1
        ActorBase base = npc.GetActorBase()
        If base
            base.SetProtected(false)
        EndIf
        StorageUtil.UnsetIntValue(npc, "Intel_LifeProtected")
    EndIf
EndFunction

Function Greet(Actor npc)
    {The player came upon someone living their own life: they notice, and SkyrimNet has them speak (their own
    life is in their prompt, so what they say fits it).}
    Actor player = Game.GetPlayer()
    ; Close by, they notice the player whichever way they face (they hear them walk up): sight decided it at any
    ; distance before, and Jenassa, her back to a rock 226 units from the player, never greeted at all (2026-11-18).
    If npc.IsDead() || !npc.Is3DLoaded() || npc.IsInCombat() || npc.IsHostileToActor(player) || player.IsInCombat() || !SharesSpaceWithPlayer(npc) || (!npc.HasLOS(player) && npc.GetDistance(player) > 600.0)
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf
    String narration = IntelEngine.LivingWorldOrderNarration()
    If IntelEngine_Speech.ScriptedDialogueBusy()
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf
    Bool canMeet = true
    If narration != ""
        If SkyrimNetApi.DirectNarration(narration, npc, player) != 0
            IntelEngine.LivingWorldOrderDone(false)
            Return
        EndIf
    Else
        ; An ongoing conversation counts as the greeting. A withdrawn greeting must wait.
        ; Ask before OrderDone clears this order. Road encounters keep their own handoff.
        canMeet = IntelEngine.LivingWorldOrderKind() == ORDER_GREET
    EndIf
    IntelEngine.LivingWorldOrderDone(true)
    If npc == roadWalker && roadPhase > 0
        ; Met on the road: they stay for a talk and go on (LookAtRoad). There is no den here to be cleared together.
        StopToTalk(npc, Quest.GetQuest("IntelEngine") as IntelEngine_Core)
        Return
    EndIf
    If !canMeet
        Return
    EndIf
    ; 4.0 quests: met at the dungeon of an adventure of their own, they may ask the player to clear it with them.
    IntelEngine_Quests keeper = Quest.GetQuest("IntelEngine_QuestKeeper") as IntelEngine_Quests
    If keeper != None
        keeper.MeetHere(npc)
    EndIf
EndFunction

Function GreetFamiliar(Actor npc)
    Actor player = Game.GetPlayer()
    Float away = npc.GetDistance(player)
    If !LivesCanContinueGreeting(npc) || away > GREETING_NOTICE_DISTANCE \
        || (away > GREETING_HEAR_DISTANCE && (Math.Abs(npc.GetHeadingAngle(player)) > 50.0 || !npc.HasLOS(player)))
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf

    ObjectReference seat = IntelEngine.LivingWorldOrderTarget()
    ObjectReference playerSeat = player.GetFurnitureReference()
    If player.GetSitState() != 3 || playerSeat == None || (seat != None && seat.IsFurnitureInUse())
        seat = None
    EndIf

    ; Somebody who joins the player at their table gets up from their own seat for it and comes all the way over;
    ; somebody greeting from a seat of their own stays on it and calls it over.
    Int visit = LivesGreetingVisit()
    ; A supporting character in an unaccepted lead can speak in passing. Never
    ; give them a walking target, a chair or a linger package, even if the player moves.
    Bool stayPut = visit < 0
    If stayPut
        visit = 0
        seat = None
    EndIf
    Float reach = GREETING_REACH
    If visit > 0
        reach = VISIT_REACH
    EndIf
    Int epoch = greetingEpoch
    Bool walkedOver = false
    Bool cameCloser = false
    Bool dispatched = false
    Bool looking = false
    ; Somebody who has caught sight of the player reacts THEN: they turn their head to them and their line is asked
    ; for at once; they walk over while the model writes it and the voice is made (some seconds). It used to be the
    ; other way round: up to eighteen seconds of walking, a breath, and only then the asking.
    If visit == 0
        If npc.GetCurrentScene() == None
            npc.SetLookAt(player)
            looking = true
        EndIf
        dispatched = SayGreeting(npc, player, epoch, 6)
        If epoch != greetingEpoch
            Return
        EndIf
        If !dispatched
            If looking
                npc.ClearLookAt()
            EndIf
            IntelEngine.LivingWorldOrderDone(false)
            Return
        EndIf
    EndIf
    ; A visitor walks up to the player, not to a chair: taking the chair is not a must (the user, 2026-12-04: "their
    ; sandbox might or might not pick a chair, that is why I would give them the linger package to linger near the
    ; player once they approach"). Walked to the chair and told to sit, they never sat and said their piece standing
    ; halfway (played 2026-12-03).
    If visit > 0
        If npc.GetDistance(player) > reach
            walkedOver = WalkForGreeting(npc, player, None, false, epoch, reach)
        EndIf
    ElseIf !stayPut && npc.GetSitState() == 0 && (seat != None || npc.GetDistance(player) > reach)
        ObjectReference goal = player
        If seat != None
            goal = seat
        EndIf
        cameCloser = true
        walkedOver = WalkForGreeting(npc, goal, playerSeat, seat != None, epoch, reach)
    EndIf
    If epoch != greetingEpoch
        Return ; a load started a new greeting session
    EndIf

    If visit == 0 && seat != None && player.GetFurnitureReference() == playerSeat && player.GetSitState() == 3 \
        && LivesCanContinueGreeting(npc) && npc.GetCurrentScene() == None && !seat.IsFurnitureInUse() && npc.GetSitState() == 0 \
        && npc.GetDistance(seat) <= 120.0
        If seat.Activate(npc)
            Int checks = 0
            Int most = 12
            While checks < most && npc.GetSitState() != 3 && epoch == greetingEpoch && LivesCanContinueGreeting(npc)
                Utility.Wait(0.25)
                checks += 1
            EndWhile
        EndIf
    EndIf
    If epoch != greetingEpoch
        Return
    EndIf

    If visit > 0
        ; Somebody who comes to sit with the player speaks when they are there.
        dispatched = SayGreeting(npc, player, epoch, 16)
        If epoch != greetingEpoch
            Return
        EndIf
    ElseIf looking
        npc.ClearLookAt()
    EndIf
    If dispatched
        If seat != None && npc.GetSitState() == 3 && npc.GetFurnitureReference() == seat
            StartGreetingLinger(npc, seat, playerSeat, visit > 0)
        ElseIf visit > 0
            ; Somebody who came to keep the player company lingers by them: a sandbox around the free chair by the
            ; player's seat when there is one (their sandbox may pick it, or not), else around where they stand. It
            ; lasts while the two talk and ends when the player gets up.
            ObjectReference around = npc
            If seat != None && !seat.IsFurnitureInUse()
                around = seat
            EndIf
            StartGreetingLinger(npc, around, playerSeat, true)
        ElseIf (walkedOver || cameCloser) && npc.GetSitState() == 0
            ; Give a passing greeting time to reach the player before the NPC resumes their route.
            StartGreetingLinger(npc, npc, None, false)
        EndIf
    EndIf
    IntelEngine.LivingWorldOrderDone(dispatched)
    If dispatched
        GuardGreetingLine(npc, epoch)
    EndIf
EndFunction

Bool Function SharesSpaceWithPlayer(Actor npc)
    {The same room, or both out of doors in one world: where a line is heard, and where SkyrimNet keeps it.}
    Actor player = Game.GetPlayer()
    Cell here = npc.GetParentCell()
    Cell there = player.GetParentCell()
    If here == None || there == None
        Return false
    EndIf
    If here == there
        Return true
    EndIf
    Return !here.IsInterior() && !there.IsInterior() && npc.GetWorldSpace() == player.GetWorldSpace()
EndFunction

Function GuardGreetingLine(Actor npc, Int epoch)
    {A greeting is said where the player is, or not at all. Its line is asked for at once and takes some seconds to be
    written and voiced; a player who goes out of the house (or into another room of its own) meanwhile has gone, and
    the greeting lapses. SkyrimNet's speaking package (TalkToPlayer) walks a speaker to whom they address, through the
    door if it must: Hulda came out of the Bannered Mare after the user just to finish her greeting, and SkyrimNet had
    already left the line out of the history because the player was elsewhere when it was kept, so she then denied
    having said it (2026-12-05; the user: "the greeting should gracefully drop instead of making npcs follow through
    cells just to greet me"). So, for as long as the line lasts (half a minute at most), that package is taken off them
    whenever the player is not in their space: they stay where they are. The greeting stays theirs to say: the plugin
    counts a line as their greeting only when it was said within the player's hearing (StampPresence).}
    Float started = Utility.GetCurrentRealTime()
    Bool lapsed = false
    Bool over = false
    While !over && epoch == greetingEpoch && !npc.IsDead()
        Float elapsed = Utility.GetCurrentRealTime() - started
        Bool pending = IntelEngine.IsNPCSpeechPending(npc)
        Float sinceEnd = IntelEngine.GetSecondsSinceNPCSpoke(npc)
        If !SharesSpaceWithPlayer(npc)
            SkyrimNetApi.UnregisterPackage(npc, "TalkToPlayer")
            If !lapsed
                lapsed = true
                npc.ClearLookAt()
                Debug.Trace("IntelEngine: Lives: " + npc.GetDisplayName() + "'s greeting lapses: the player has gone elsewhere")
            EndIf
        EndIf
        ; Over when a line of theirs has ended since the asking and nothing more of theirs is on its way.
        If elapsed > 30.0 || (!pending && sinceEnd >= 0.0 && sinceEnd < elapsed)
            over = true
        Else
            Utility.Wait(0.5)
        EndIf
    EndWhile
EndFunction

Bool Function SayGreeting(Actor npc, Actor player, Int epoch, Int breathsAtMost)
    {Asks SkyrimNet for their line: the narration of the moment, written now (how they stand to each other is part of
    it). Not across somebody else's line (a cue of SkyrimNet's GameMaster to another, the inn's banter): they wait for
    a breath, half a second at a time. SkyrimNet gives one speaker the floor at a time and drops a line that has not
    had it within fifteen seconds; a line to the player in the meantime ends the greeting (LivesCanContinueGreeting).}
    Int breaths = 0
    While breaths < breathsAtMost && IntelEngine_Speech.FloorBusy(npc) && epoch == greetingEpoch && LivesCanContinueGreeting(npc)
        Utility.Wait(0.5)
        breaths += 1
    EndWhile
    If epoch != greetingEpoch
        Return false
    EndIf

    Float earshot = SkyrimNetApi.GetConfigFloat("game", "interaction.maxDistance", 1600.0)
    Float awareness = SkyrimNetApi.GetConfigFloat("game", "interaction.nearbyNPCAwarenessMultiplier", 2.0)
    String line = ""
    Float distance = npc.GetDistance(player)
    If distance <= GREETING_NOTICE_DISTANCE && distance <= 0.85 * earshot * awareness && SharesSpaceWithPlayer(npc) && !IntelEngine_Speech.FloorBusy(npc)
        line = LivesFamiliarGreetingLine(npc, earshot)
    EndIf
    Bool sent = false
    If line != "" && !IntelEngine_Speech.ScriptedDialogueBusy()
        sent = SkyrimNetApi.DirectNarration(line, npc, player) == 0
        Debug.Trace("IntelEngine: Lives: greeting: " + line)
    EndIf
    Return sent
EndFunction

Bool Function CanAddGreetingPackage(Actor npc, IntelEngine_Core core, Bool finishedWalk = false)
    If npc.GetCurrentScene() != None || core == None || core.IntelEngine_TravelTarget == None || core.GetNPCTaskType(npc) != "" \
        || npc.GetLinkedRef(core.IntelEngine_TravelTarget) != None
        Return false
    EndIf
    Package active = npc.GetCurrentPackage()
    If active == None
        Return true
    EndIf
    ; The engine can still report our removed walk until it evaluates the next package.
    Return (finishedWalk || active != core.TravelPackage_Walk) && active != core.SandboxNearPlayerPackage
EndFunction

Bool Function WalkForGreeting(Actor npc, ObjectReference goal, ObjectReference playerSeat, Bool forSeat, Int epoch, Float within = 0.0)
    IntelEngine_Core core = Quest.GetQuest("IntelEngine") as IntelEngine_Core
    If !CanAddGreetingPackage(npc, core) || core.TravelPackage_Walk == None
        Return false
    EndIf
    Keyword travel = core.IntelEngine_TravelTarget

    ; This short walk uses the usual travel package at a lower priority than tasks and stories.
    greetingWalker = npc
    greetingGoal = goal
    PO3_SKSEFunctions.SetLinkedRef(npc, goal, travel)
    ; Known to the sweep of stale packages for as long as a greeting lasts (Core.OwnsPackagesOf).
    StorageUtil.SetFloatValue(npc, "Intel_GreetingAt", Utility.GetCurrentGameTime())
    ActorUtil.AddPackageOverride(npc, core.TravelPackage_Walk, PRIORITY_GREETING, 1)
    npc.EvaluatePackage()
    Float reach = GREETING_REACH
    If within > 0.0
        reach = within
    EndIf
    If forSeat
        reach = 110.0
    EndIf
    Actor player = Game.GetPlayer()
    Float limit = GREETING_WALK_LIMIT
    If within > 0.0 && within < GREETING_REACH
        limit = VISIT_WALK_LIMIT ; somebody who joins the player at their table
    EndIf
    Float deadline = Utility.GetCurrentRealTime() + limit
    While Utility.GetCurrentRealTime() < deadline && epoch == greetingEpoch && npc.GetDistance(goal) > reach \
        && (!forSeat || (player.GetFurnitureReference() == playerSeat && !goal.IsFurnitureInUse())) \
        && npc.GetLinkedRef(travel) == goal && core.GetNPCTaskType(npc) == "" && LivesCanContinueGreeting(npc)
        Utility.Wait(0.5)
    EndWhile
    If epoch != greetingEpoch
        Return false
    EndIf
    Bool arrived = npc.GetLinkedRef(travel) == goal && npc.GetDistance(goal) <= reach && LivesCanContinueGreeting(npc)
    StopGreetingWalk()
    Return arrived
EndFunction

Function StartGreetingLinger(Actor npc, ObjectReference seat, ObjectReference playerSeat, Bool visit = false)
    Actor player = Game.GetPlayer()
    If greetingGuest != None || (playerSeat != None && (player.GetSitState() != 3 || player.GetFurnitureReference() != playerSeat))
        Return
    EndIf
    IntelEngine_Core core = Quest.GetQuest("IntelEngine") as IntelEngine_Core
    ; (A visitor has just walked up: the engine can still report the walk that was taken off them.)
    If !CanAddGreetingPackage(npc, core, playerSeat == None || visit) || core.SandboxNearPlayerPackage == None
        Return
    EndIf

    greetingGuest = npc
    guestSeat = seat
    tablePlayerSeat = playerSeat
    guestPlayerCell = player.GetParentCell()
    guestJoinedAt = Utility.GetCurrentRealTime()
    guestVisit = visit
    ; Anchor to the chair or the NPC to give them a short pause at the greeting spot.
    PO3_SKSEFunctions.SetLinkedRef(npc, seat, core.IntelEngine_TravelTarget)
    StorageUtil.SetFloatValue(npc, "Intel_GreetingAt", Utility.GetCurrentGameTime())
    ActorUtil.AddPackageOverride(npc, core.SandboxNearPlayerPackage, PRIORITY_GREETING, 1)
    If playerSeat == None || npc.GetSitState() != 3
        npc.EvaluatePackage()
    EndIf
EndFunction

Function CheckGreetingLinger()
    Actor npc = greetingGuest
    If npc == None
        Return
    EndIf
    Actor player = Game.GetPlayer()
    Float elapsed = Utility.GetCurrentRealTime() - guestJoinedAt
    Float idleLimit = GREETING_LINGER_SECONDS
    Float hardLimit = GREETING_LINGER_LIMIT
    If tablePlayerSeat == None
        idleLimit = GREETING_STREET_LINGER_SECONDS
        hardLimit = GREETING_STREET_LINGER_LIMIT
    EndIf
    If guestVisit
        idleLimit = VISIT_LINGER_SECONDS
        hardLimit = VISIT_LINGER_LIMIT
    EndIf
    If elapsed < 0.0 || elapsed >= hardLimit || npc.IsDead() || !npc.Is3DLoaded() \
        || guestSeat == None || !guestSeat.Is3DLoaded() || npc.IsInCombat() || player.IsInCombat() \
        || player.GetParentCell() != guestPlayerCell || npc.GetDistance(player) > 450.0 \
        || (tablePlayerSeat != None && (player.GetSitState() != 3 || player.GetFurnitureReference() != tablePlayerSeat)) \
        || (elapsed >= idleLimit && !LivesGreetingTalkActive(npc))
        StopGreetingLinger()
    EndIf
EndFunction

Function StopGreetingLinger()
    Actor npc = greetingGuest
    ObjectReference seat = guestSeat
    greetingGuest = None
    guestSeat = None
    guestVisit = false
    tablePlayerSeat = None
    guestPlayerCell = None
    If npc != None && seat != None
        ReleaseGreetingPackage(npc, seat, true)
    EndIf
EndFunction

Function StopGreetingWalk()
    Actor npc = greetingWalker
    ObjectReference goal = greetingGoal
    greetingWalker = None
    greetingGoal = None
    If npc != None && goal != None
        ReleaseGreetingPackage(npc, goal, false)
    EndIf
EndFunction

Function ReleaseGreetingPackage(Actor npc, ObjectReference goal, Bool isLinger)
    StorageUtil.UnsetFloatValue(npc, "Intel_GreetingAt")
    IntelEngine_Core core = Quest.GetQuest("IntelEngine") as IntelEngine_Core
    If core == None || npc.GetLinkedRef(core.IntelEngine_TravelTarget) != goal || core.GetNPCTaskType(npc) != ""
        Return ; another task took control of the travel target
    EndIf
    Package greetingPackage = core.TravelPackage_Walk
    If isLinger
        greetingPackage = core.SandboxNearPlayerPackage
    EndIf
    ActorUtil.RemovePackageOverride(npc, greetingPackage)
    PO3_SKSEFunctions.SetLinkedRef(npc, None, core.IntelEngine_TravelTarget)
    If npc.Is3DLoaded()
        npc.EvaluatePackage()
    EndIf
EndFunction

Function GiveKeepsake(Actor npc)
    {A former follower who came back from an adventure of their own with something kept for the player puts it into
    the player's hand, face to face, once the two have met again (the DLL chose the moment: close, nobody else talking
    with the player, no private moment). The item has been in their pack since they came back. It is told, remembered
    and reported as done only when that one thing has really changed hands: until 4.3 it was told on trust.}
    Actor player = Game.GetPlayer()
    Form item = LivesOrderItem()
    If npc.IsDead() || !npc.Is3DLoaded() || npc.IsInCombat() || player.IsInCombat() || npc.GetDistance(player) > 300.0
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf
    If item == None || npc.GetItemCount(item) <= 0
        ; Not with them now: the DLL looks again and lets it go when it is truly gone.
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf
    String narration = IntelEngine.LivingWorldOrderNarration()
    If IntelEngine_Speech.ScriptedDialogueBusy()
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf
    ; Counted as late as can be: whatever else went in or out of the two packs before is none of this.
    Int theirs = npc.GetItemCount(item)
    Int players = player.GetItemCount(item)
    If theirs <= 0
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf
    npc.RemoveItem(item, 1, false, player)
    ; The game may take a moment to move it: looked at for a second at the most.
    Int looks = 0
    Bool given = LivesHandedOver(npc, theirs - npc.GetItemCount(item), player.GetItemCount(item) - players)
    While !given && looks < 10
        Utility.Wait(0.1)
        looks += 1
        given = LivesHandedOver(npc, theirs - npc.GetItemCount(item), player.GetItemCount(item) - players)
    EndWhile
    If !given
        ; Nothing is said of a gift that did not happen: the DLL looks again a while from now.
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf
    If narration != ""
        SkyrimNetApi.DirectNarration(narration, npc, player)
    EndIf
    IntelEngine.LivingWorldOrderDone(true)
EndFunction

; ---------------------------------------------------------------- 4.3: met on the road (RoadMeet.h, LivingWorldRoad.inl)

Bool Function RoadIsFree()
    {Road meetings are on, and nobody of ours is on the way to the player or on the road with a matter of their own.}
    IntelEngine_Core core = Quest.GetQuest("IntelEngine") as IntelEngine_Core
    If roadWalker != None || core == None || core.StoryEngine == None || !core.StoryEngine.TypeRoadEncounterEnabled
        Return false
    EndIf
    If core.StoryEngine.IsActive || core.StoryEngine.FactionAmbushActive || core.StoryEngine.HasLingerNPCs()
        Return false
    EndIf
    IntelEngine_Quests keeper = Quest.GetQuest("IntelEngine_QuestKeeper") as IntelEngine_Quests
    Return keeper == None || !keeper.IsOnTheRoad()
EndFunction

Bool Function FreeForTheRoad(Actor npc, IntelEngine_Core core)
    {Nobody else has them: not the player, no errand, no story.}
    If core.StoryEngine != None && core.StoryEngine.IsActive && core.StoryEngine.ActiveStoryNPC == npc
        Return false
    EndIf
    Return !npc.IsDead() && !npc.IsDisabled() && !npc.IsPlayerTeammate() && !IntelEngine.StoryPartyHeld(npc) && core.FindSlotByActor(npc) < 0
EndFunction

Function SetOutOnFoot(Actor npc)
    {The next step of their own life leads past the player: they walk it, where it is made true out of sight otherwise. Set down
    ahead of the player, out of sight, with their way before them; never behind the player, and when every such spot is in view
    nobody is moved at all.}
    IntelEngine_Core core = Quest.GetQuest("IntelEngine") as IntelEngine_Core
    Actor player = Game.GetPlayer()
    ObjectReference goal = LivesRoadGoal(npc)
    If !RoadIsFree() || core.TravelPackage_Walk == None || core.SandboxNearPlayerPackage == None \
        || core.IntelEngine_TravelTarget == None || goal == None || npc.Is3DLoaded() || !FreeForTheRoad(npc, core) \
        || npc.GetLinkedRef(core.IntelEngine_TravelTarget) != None || player.IsInInterior() || player.IsInCombat()
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf
    If roadWalker != None
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf
    ; Claimed before anything that takes a moment: another event of this script may run meanwhile, and a save may be loaded.
    Int epoch = greetingEpoch
    roadWalker = npc
    roadPhase = 0
    roadGone = -6
    roadLoaded = false
    roadAway = 0.0
    roadAstray = 0
    roadRan = 0
    roadPlace = IntelEngine.LivingWorldOrderTarget()
    roadX = IntelEngine.LivingWorldOrderOffset(0)
    roadY = IntelEngine.LivingWorldOrderOffset(1)
    roadZ = IntelEngine.LivingWorldOrderOffset(2)
    roadProtect = IntelEngine.LivingWorldOrderProtect()
    roadFollowed = SkyrimNetApi.HasPackage(npc, "FollowPlayer") == 1
    roadGoal = core.TravelStandIn(npc, goal)
    Float ahead = LivesRoadAhead()
    Bool hidden = roadGoal != None && (core.SetDownBehind(npc, player, -ahead) || core.SetDownBehind(npc, player, -ahead - 1500.0))
    If epoch != greetingEpoch
        Return ; a save was loaded: LookAtRoad looks at what it left
    EndIf
    If !hidden
        ForgetRoad()
        IntelEngine.LivingWorldOrderDone(false)
        Return
    EndIf
    StorageUtil.SetFloatValue(npc, "Intel_GreetingAt", Utility.GetCurrentGameTime())
    If roadPlace != None && LifeSandbox
        ActorUtil.AddPackageOverride(npc, LifeSandbox, PRIORITY_LIFE, 1)
    EndIf
    ; Out there they could meet anything: until they are where they are going only the player could kill them (PutOn, TakeOff).
    ActorBase base = npc.GetActorBase()
    If base && !base.IsEssential() && !base.IsProtected() && StorageUtil.GetIntValue(npc, "Intel_LifeProtected") != 1
        base.SetProtected(true)
        StorageUtil.SetIntValue(npc, "Intel_LifeProtected", 1)
    EndIf
    WalkOn(npc, core)
    ; (Until the plugin has them on the road the phase stays 0: LookAtRoad in another event would take them for lost.)
    If epoch != greetingEpoch
        Return ; (nor is an order of before the load reported to the plugin of after it)
    EndIf
    IntelEngine.LivingWorldOrderDone(true)
    Bool begun = LivesRoadBegun(npc)
    If epoch != greetingEpoch
        Return
    EndIf
    roadPhase = 1
    If !begun
        LeaveRoad(npc, core)
        Return
    EndIf
    Debug.Trace("IntelEngine: Lives: " + npc.GetDisplayName() + " comes along the road, " + npc.GetDistance(player) + " units from the player")
    RegisterForSingleUpdate(ROAD_LOOK_SECONDS)
EndFunction

Function WalkOn(Actor npc, IntelEngine_Core core)
    {On their way: past the player, to where they are going.}
    ActorUtil.RemovePackageOverride(npc, core.SandboxNearPlayerPackage)
    ActorUtil.RemovePackageOverride(npc, core.TravelPackage_Run)
    PO3_SKSEFunctions.SetLinkedRef(npc, roadGoal, core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, core.TravelPackage_Walk, core.PRIORITY_TRAVEL, 1)
    npc.EvaluatePackage()
EndFunction

Bool Function RunsAfter(Actor npc, Actor player, IntelEngine_Core core, Float away, Bool running)
    {The road bends, and whoever was ahead is behind; or the player has gone by at a distance. Then the two would walk on one behind
    the other and never meet: whoever sees a friend ahead of them runs to catch up. Only where they come no nearer by themselves,
    for a minute and a half in all, and never into a private moment; after that they are on their own way again.}
    Bool nearer = away < roadAway - 60.0
    roadAway = away
    If roadRan >= ROAD_RUN_LOOKS || away > ROAD_SEEN_AHEAD || core.TravelPackage_Run == None || player.IsSneaking() \
        || player.IsInInterior() || npc.GetWorldSpace() != player.GetWorldSpace() || IntelEngine.PrivateMomentNow() != ""
        roadAstray = 0
        Return false
    EndIf
    If running
        roadRan += 1
        If away < 500.0
            roadRan += 4 ; beside the player, and nobody has said a word: not for long
        EndIf
        If npc.GetCurrentPackage() != core.TravelPackage_Run
            ActorUtil.AddPackageOverride(npc, core.TravelPackage_Run, core.PRIORITY_TRAVEL, 1)
            npc.EvaluatePackage()
        EndIf
        Return true
    EndIf
    roadAstray += 1
    If nearer || away < 1000.0
        roadAstray = 0
    EndIf
    If roadAstray < ROAD_ASTRAY_LOOKS
        Return false
    EndIf
    roadAstray = 0
    LivesRoadHurried(npc)
    ActorUtil.RemovePackageOverride(npc, core.TravelPackage_Walk)
    PO3_SKSEFunctions.SetLinkedRef(npc, player, core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, core.TravelPackage_Run, core.PRIORITY_TRAVEL, 1)
    npc.EvaluatePackage()
    Debug.Trace("IntelEngine: Lives: " + npc.GetDisplayName() + " runs to catch up with the player, " + away + " units ahead")
    Return true
EndFunction

Function StopToTalk(Actor npc, IntelEngine_Core core)
    {The two have seen each other: they stay with the player for as long as there is something to say.}
    roadPhase = 2
    roadQuiet = 0
    roadRan = ROAD_RUN_LOOKS ; they have met: nobody runs after the player any more
    StayWithPlayer(npc, core)
EndFunction

Function StayWithPlayer(Actor npc, IntelEngine_Core core)
    ActorUtil.RemovePackageOverride(npc, core.TravelPackage_Walk)
    ActorUtil.RemovePackageOverride(npc, core.TravelPackage_Run)
    PO3_SKSEFunctions.SetLinkedRef(npc, Game.GetPlayer(), core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, core.SandboxNearPlayerPackage, core.PRIORITY_SANDBOX, 1)
    npc.EvaluatePackage()
EndFunction

Function LookAtRoad()
    {Every two seconds while somebody is on the road.}
    Actor npc = roadWalker
    IntelEngine_Core core = Quest.GetQuest("IntelEngine") as IntelEngine_Core
    If npc == None || core == None || (roadPhase == 0 && !roadLoaded)
        Return
    EndIf
    Actor player = Game.GetPlayer()
    ; Told to come along through SkyrimNet's own follow: it ranks 10 and leaves no mark of a follower, so FreeForTheRoad does not see
    ; it, and our stay, our walk and the package of their life (40) would all hold them off it. The player's word ends the walk.
    If roadPhase > 0 && !roadFollowed && SkyrimNetApi.HasPackage(npc, "FollowPlayer") == 1
        LeaveRoad(npc, core)
        TakeOff(npc)
        Return
    EndIf
    ObjectReference linked = npc.GetLinkedRef(core.IntelEngine_TravelTarget)
    If roadPhase == 0 || !LivesOnTheRoad(npc) || !FreeForTheRoad(npc, core) || npc.IsHostileToActor(player) || (linked != None && linked != roadGoal && linked != player)
        LeaveRoad(npc, core)
        Return
    EndIf
    ; Known to the sweep of stale packages for as long as it lasts (Core.OwnsPackagesOf).
    StorageUtil.SetFloatValue(npc, "Intel_GreetingAt", Utility.GetCurrentGameTime())
    If roadLoaded
        ; The package forgot its goal with the load and does not learn it again while it runs: off, and on at the next look.
        roadLoaded = false
        roadQuiet = 0
        If linked == None && roadPhase < 3
            roadPhase = 1
            ActorUtil.RemovePackageOverride(npc, core.TravelPackage_Walk)
            ActorUtil.RemovePackageOverride(npc, core.TravelPackage_Run)
            ActorUtil.RemovePackageOverride(npc, core.SandboxNearPlayerPackage)
            npc.EvaluatePackage()
            Return
        EndIf
    EndIf
    If !npc.Is3DLoaded()
        roadGone += 1
        If roadGone >= 3
            ArriveUnseen(npc, core)
        EndIf
        Return
    EndIf
    roadGone = 0
    ; Another mod's private scene comes before it all: our stay and our walk outrank its walk to the bed and held them off it
    ; (Core.GoingToAPrivateScene). Ours come off while it lasts, and the first look after it puts them on again.
    If core.InAPrivateScene(npc)
        roadQuiet = 0
        If linked != None
            ActorUtil.RemovePackageOverride(npc, core.TravelPackage_Walk)
            ActorUtil.RemovePackageOverride(npc, core.TravelPackage_Run)
            ActorUtil.RemovePackageOverride(npc, core.SandboxNearPlayerPackage)
            PO3_SKSEFunctions.SetLinkedRef(npc, None, core.IntelEngine_TravelTarget)
            npc.EvaluatePackage()
        EndIf
        Return
    EndIf
    ; A fight comes first, and at the door they are left to themselves until nobody sees them go in.
    If npc.IsInCombat() || player.IsInCombat() || roadPhase == 3
        roadQuiet = 0
        Return
    EndIf
    Float away = npc.GetDistance(player)
    Bool talking = LivesGreetingTalkActive(npc)
    If roadPhase == 2
        Float spoke = IntelEngine.GetSecondsSincePlayerSpoke()
        roadQuiet += 1
        If talking || npc.IsInDialogueWithPlayer() || (away < 600.0 && spoke >= 0.0 && spoke < 15.0)
            roadQuiet = 0
        EndIf
        If away > ROAD_LEFT_DISTANCE || roadQuiet > ROAD_QUIET_LOOKS
            roadPhase = 1
            WalkOn(npc, core)
        ElseIf linked != player || npc.GetCurrentPackage() == core.TravelPackage_Walk
            StayWithPlayer(npc, core)   ; (a look that sent them on their way came in between)
        EndIf
    ElseIf talking && away < 800.0
        StopToTalk(npc, core)   ; (the player spoke first)
    ElseIf npc.GetWorldSpace() == roadGoal.GetWorldSpace() && npc.GetDistance(roadGoal) <= core.ARRIVAL_DISTANCE   ; (between two worlds the game's distance is 0)
        If roadPlace != None && (roadPlace.GetBaseObject() as Door) == None
            ; A town or a den: they are there, on their own feet.
            OffTheRoad(npc, core)
            If !roadProtect
                Unprotect(npc)
            EndIf
            ForgetRoad()
            LivesRoadOver(npc, true)
        Else
            roadPhase = 3
            OffTheRoad(npc, core)
        EndIf
    ElseIf RunsAfter(npc, player, core, away, linked == player)
        ; (they are after the player: their own way waits)
    ElseIf linked != roadGoal || npc.GetCurrentPackage() != core.TravelPackage_Walk
        WalkOn(npc, core)
    EndIf
EndFunction

Bool Function InViewOfPlayer(ObjectReference place)
    {Could the player see somebody appear there? In the room they are in, or out of doors not far from them.}
    Actor player = Game.GetPlayer()
    If place.IsInInterior() || player.IsInInterior()
        Return place.GetParentCell() == player.GetParentCell()
    EndIf
    Return place.GetWorldSpace() == player.GetWorldSpace() && place.GetDistance(player) < 10000.0
EndFunction

Function ArriveUnseen(Actor npc, IntelEngine_Core core)
    {Out of the player's sight the rest of the way is over at once, as every step of such a life is made true. Where the player is
    there before them they come in at the door while nobody looks at it, and out of doors not before the player has gone.}
    ObjectReference place = roadPlace
    If place != None
        If InViewOfPlayer(place) && ((place.GetBaseObject() as Door) == None || IntelEngine_Speech.SeenAtDoor(place))
            Return
        EndIf
        OffTheRoad(npc, core)
        PutOn(npc, place, roadX, roadY, roadZ, roadProtect)
    Else
        ObjectReference home = IntelEngine_Speech.GivenHome(npc)
        If home == None
            home = IntelEngine.ResolveAnyDestination(npc, "home")
        EndIf
        If home == None
            home = IntelEngine.GetEditorLocationRef(npc)
        EndIf
        If home != None && !home.IsInInterior() && InViewOfPlayer(home)
            Return
        EndIf
        OffTheRoad(npc, core)
        If home != None
            core.SetDownAtHome(npc, home)
        EndIf
        TakeOff(npc)
    EndIf
    ForgetRoad()
    LivesRoadOver(npc, true)
EndFunction

Function OffTheRoad(Actor npc, IntelEngine_Core core)
    StorageUtil.UnsetFloatValue(npc, "Intel_GreetingAt")
    ActorUtil.RemovePackageOverride(npc, core.TravelPackage_Walk)
    ActorUtil.RemovePackageOverride(npc, core.TravelPackage_Run)
    ActorUtil.RemovePackageOverride(npc, core.SandboxNearPlayerPackage)
    PO3_SKSEFunctions.SetLinkedRef(npc, None, core.IntelEngine_TravelTarget)
    If npc.Is3DLoaded()
        npc.EvaluatePackage()
    EndIf
EndFunction

Function LeaveRoad(Actor npc, IntelEngine_Core core)
    {The player took them along, an errand or a story has them, or the plugin knows of no such meeting: what is ours comes off and
    they are moved nowhere. A task that has them already brings packages and a goal of its own, and nothing of those is touched.}
    ObjectReference linked = npc.GetLinkedRef(core.IntelEngine_TravelTarget)
    Bool ours = core.FindSlotByActor(npc) < 0 && (linked == None || linked == roadGoal || linked == Game.GetPlayer())
    ForgetRoad()
    If ours
        OffTheRoad(npc, core)
    Else
        StorageUtil.UnsetFloatValue(npc, "Intel_GreetingAt")
    EndIf
    Unprotect(npc)
    LivesRoadOver(npc, false)
    Debug.Trace("IntelEngine: Lives: " + npc.GetDisplayName() + " leaves the road: somebody else has them now, or it is over")
EndFunction

Function ForgetRoad()
    roadWalker = None
    roadGoal = None
    roadPlace = None
    roadPhase = 0
    roadGone = 0
    roadLoaded = false
EndFunction

; ---------------------------------------------------------------- test hooks (ie.py call --quest IntelEngine_Lives IntelEngine_Lives ...)

Function DebugApart(Actor npc, Float days = 5.0)
    {Test hook: as if the player had last been near this former follower `days` ago (three at the least). The next look
    that finds the player near them begins a reunion: their greeting says how long it has been and what they did.}
    If npc == None
        Return
    EndIf
    Debug.Trace("IntelEngine: Lives: test: " + npc.GetDisplayName() + ": " + LivesDebugApart(npc, days))
EndFunction

Function DebugComeBack(Actor npc, Int outcome = 0)
    {Test hook: the adventure of their own life they are on ends at the next look the player cannot see them. outcome:
    0 by chance; else 1 a find, 2 hurt, 3 both, 5 a find kept for the player, 7 all of it, 8 back with nothing.}
    If npc == None
        Return
    EndIf
    Debug.Trace("IntelEngine: Lives: test: " + npc.GetDisplayName() + ": " + LivesDebugComeBack(npc, outcome))
EndFunction

Function DebugKeepsake(Actor npc)
    {Test hook: a gem kept for the player goes into this former follower's pack, as if they had greeted the player
    already; walking up to them (within 250 units) shows the hand-over.}
    If npc == None
        Return
    EndIf
    Debug.Trace("IntelEngine: Lives: test: " + npc.GetDisplayName() + ": " + LivesDebugKeepsake(npc))
EndFunction

Function DebugSeen(Actor npc, Float days = 6.0, Int tie = -1)
    {Test hook (Greetings.h): as if the player had last been in this person's presence `days` ago (0: never before),
    and as if they were `tie` to the player (0 known, 1 friend, 2 close, 3 companion, 4 child, 5 kin, 6 lover,
    7 spouse, 8 affair; -1 as the game has it). The next look that finds them there notes the return, and their
    greeting is about it.}
    If npc == None
        Return
    EndIf
    Debug.Trace("IntelEngine: Lives: test: " + npc.GetDisplayName() + ": " + LivesDebugSeen(npc, days, tie))
EndFunction

Function DebugShownName(Actor npc, String shown)
    {Test hook: the game shows this person under another name, as a mod that gives the jarls their title does
    ("Jarl Balgruuf the Greater"); the Director lists them by the name of their record.}
    If npc == None
        Return
    EndIf
    npc.SetDisplayName(shown, true)
    Debug.Trace("IntelEngine: Lives: test: shown as " + npc.GetDisplayName())
EndFunction

Function DebugTable()
    {Test hook: as if the player had sat by themselves for ten minutes: somebody may join them at the next look.}
    Debug.Trace("IntelEngine: Lives: test: " + LivesDebugTable())
EndFunction

Function DebugCarries(Actor npc = None, Float days = 20.0)
    {Test hook: what this person (None: everybody around) would carry into a meeting with the player after so many days
    apart, word for word as their prompt would have it, goes to IntelEngine.log ("LivingWorld: test: after").}
    LivesDebugCarries(npc, days)
EndFunction

Function DebugMetOnRoad(String who)
    {Test hook: this former companion comes towards the player on the road, now and whatever the pauses, by the real way: the ground
    out of sight, the walk, the greeting, the talk and what follows. Out of doors and away from towns; IntelEngine.log says why when
    it cannot be. By name, so that it can be typed: cqf IntelEngine_Lives DebugMetOnRoad "Lydia".}
    Actor npc = IntelEngine.FindNPCByName(who)
    If npc == None
        Debug.Trace("IntelEngine: Lives: test: nobody is known by the name '" + who + "'")
        Return
    EndIf
    Debug.Trace("IntelEngine: Lives: test: " + npc.GetDisplayName() + ": " + LivesDebugRoad(npc))
    LivesRoadOpen(RoadIsFree())
    Tick()
EndFunction

Function DebugDescribe(Actor npc)
    {Test hook: the record of one life (where they are, the reunion, the keepsake, the steps they will tell).}
    If npc == None
        Return
    EndIf
    Debug.Trace("IntelEngine: Lives: " + npc.GetDisplayName() + ": " + IntelEngine.LivingWorldDescribe(npc))
EndFunction
