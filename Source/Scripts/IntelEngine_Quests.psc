Scriptname IntelEngine_Quests extends Quest
{IntelEngine 4.0 quests (docs/QUESTS.md in the native plugin): the offer, the journal, and what a quest needs placed
in the world. The record and every decision are in the DLL (Quests.h, QuestBridge.cpp): a step is done when the game
says so, never because of anything said, so a quest runs the same in any language and on any model. This script
offers, shows, places, pays and watches. It runs on its own quest, IntelEngine_QuestKeeper; the journal quests
IntelEngine_Quest0..5 have no script.}

; ----------------------------------------------------------------------------------------------- numbers of the DLL
Int Property SLOTS = 6 AutoReadOnly
Int Property TPL_KEEPSAKE = 1 AutoReadOnly
Int Property TPL_BOUNTY = 2 AutoReadOnly
Int Property TPL_VENTURE = 3 AutoReadOnly
Int Property OUTING_ID = -7 AutoReadOnly   ; an outing's follower mark (Intel_VentureFollower): no quest of the book
Int Property TRUTH_THIEF_DEAD = 2 AutoReadOnly
Int Property PHASE_PLANNED = 0 AutoReadOnly
Int Property ENDING_DONE = 10 AutoReadOnly
Int Property PLACED_FOE = 1 AutoReadOnly
Int Property PLACED_GANG = 2 AutoReadOnly
Int Property PLACED_KILLED = 4 AutoReadOnly
Int Property PLACED_ITEM = 8 AutoReadOnly
; Aliases of a journal quest, in the order esp/EspBuilder makes them.
Int Property ALIAS_GIVER = 0 AutoReadOnly
Int Property ALIAS_FOE = 1 AutoReadOnly
Int Property ALIAS_ALLY = 2 AutoReadOnly
Int Property ALIAS_ITEM = 3 AutoReadOnly
Int Property ALIAS_MARKER = 4 AutoReadOnly
Int Property SIGNAL_MARKER = 1073741824 AutoReadOnly   ; 1 << 30 from QuestAdvance: only the step's marker has moved
Int Property ALIAS_PLACE = 5 AutoReadOnly
Int Property ALIAS_COMPANION = 6 AutoReadOnly

Float Property WATCH_SECONDS = 2.0 AutoReadOnly

; Hidden, disabled references that lend the stamped item's name to the journal, per slot.
ObjectReference[] NameHolders
IntelEngine_Core CoreScript
; A venture planned while the player was indoors: placed on the road once they are out.
Int PendingVenture
Float PendingTriedAt
; Where they rest when placed on bare ground (made for them, deleted when they go).
ObjectReference RoadMarker
; The venture whose people are out there (one at a time), and where the meeting stands.
Int RoadVenture
Int RoadState
ObjectReference RoadSpot
Bool RoadHere          ; met at the place itself (the lives' greeting at their dungeon)
Float RoadSince        ; real seconds, when the state began
Float RoadNear         ; seconds the player has walked along with them since they set off
Float RoadFar          ; seconds the player has been far from them since they set off
Bool RoadSetOff
Float RoadLastD        ; how far they were on the last look, while coming over
Int RoadStalled        ; looks in a row they got no nearer
Bool RoadJog           ; the package they come over with now (walk or jog, to re-aim)
Bool CompanionPending  ; the companion has been told to speak and has not had their say yet
Bool RoadGreetedAlready ; met at a dungeon: the lives' greeting was their greeting, the meeting does not give another
Float RoadMetAt        ; when they stopped to talk (real time)
Float RoadGreetAt      ; when the ally was last given their greeting
Int RoadGreetTries

Int Property ROAD_RESTING = 1 AutoReadOnly
Int Property ROAD_COMING = 2 AutoReadOnly
Int Property ROAD_TALKING = 3 AutoReadOnly
Int Property ROAD_SETOFF = 4 AutoReadOnly
Int Property ROAD_JOINED = 5 AutoReadOnly
Int Property ROAD_LEAVING = 6 AutoReadOnly
Int Property PLACED_MET = 16 AutoReadOnly
Int Property PLACED_INVITED = 32 AutoReadOnly
Int Property PLACED_ATPLACE = 64 AutoReadOnly
Int Property ENDING_DECLINED = 12 AutoReadOnly
Int Property ENDING_LAPSED = 17 AutoReadOnly

Float Property RECOGNISE_DISTANCE = 2500.0 AutoReadOnly   ; they see the player this far off and come over
Float Property RECOGNISE_ANYWAY = 1000.0 AutoReadOnly     ; this close they notice whatever they are looking at

; Where the player has walked outdoors lately (every 400 units or more, the last 24 spots, one worldspace): the way
; the player is going, so a meeting is placed ahead of them.
Float[] TrailX
Float[] TrailY
Float[] TrailZ
Int TrailHead
Int TrailCount
WorldSpace TrailWorld

; ----------------------------------------------------------------------------------------------- starting

IntelEngine_Core Function Core()
    If CoreScript == None
        CoreScript = Quest.GetQuest("IntelEngine") as IntelEngine_Core
    EndIf
    Return CoreScript
EndFunction

Bool Function Enabled()
    IntelEngine_Core c = Core()
    Return c != None && c.StoryEngine != None && c.StoryEngine.LivingWorldLevel > 0
EndFunction

Event OnInit()
    Begin()
EndEvent

Function Begin()
    {On start and on every load (Core's maintenance): the events, the watch.}
    If NameHolders.Length != SLOTS
        NameHolders = new ObjectReference[6]
    EndIf
    If TrailX.Length != 24
        TrailX = new Float[24]
        TrailY = new Float[24]
        TrailZ = new Float[24]
    EndIf
    TrailCount = 0
    TrailHead = 0
    RegisterForModEvent("IntelEngine_QuestOffer", "OnQuestOffer")
    RegisterForModEvent("IntelEngine_QuestGiverArrived", "OnGiverArrived")
    RegisterForModEvent("IntelEngine_QuestCompanionSpeaks", "OnCompanionSpeaks")
    RegisterForModEvent("IntelEngine_OutingOffer", "OnOutingOffer")
    RegisterForModEvent("IntelEngine_LeftBehind", "OnLeftBehind")
    RegisterForModEvent("IntelEngine_FamilySetDown", "OnFamilySetDown")
    ; Overrides persist in the save. Check the independent ownership list even if the outing was interrupted.
    CheckOutingFollows(!Enabled())
    ShowAlong()
    RegisterForSingleUpdate(WATCH_SECONDS)
EndFunction

Quest Function JournalQuest(Int slot)
    If slot < 0 || slot >= SLOTS
        Return None
    EndIf
    Return Quest.GetQuest("IntelEngine_Quest" + slot)
EndFunction

; ----------------------------------------------------------------------------------------------- the offer

Event OnQuestOffer(String eventName, String strArg, Float numArg, Form sender)
    {The director planned a quest (QuestBridge::PlanFor): its giver comes to the player as a story visitor.}
    Int id = numArg as Int
    Actor giver = sender as Actor
    If id <= 0 || giver == None
        Return
    EndIf
    IntelEngine_Core c = Core()
    If IntelEngine.QuestField(id, "template") == TPL_VENTURE
        ; A venture is met by chance, not brought to the player: its people rest ahead, on the way the player goes.
        If !Enabled() || !PlaceVenture(id)
            PendingVenture = id
        EndIf
        Return
    EndIf
    If !Enabled() || c.StoryEngine == None || !c.StoryEngine.DispatchQuestOffer(giver, id)
        ; Nobody comes, so nothing was offered: the plan is dropped and nobody remembers it.
        IntelEngine.QuestEndPlanned(id, ENDING_LAPSED)
    EndIf
EndEvent

; ----------------------------------------------------------------------------------------------- ventures: the meeting
;
; A former follower on an adventure of their own life, met by chance: resting at a spot ahead on the way the player is
; going (a bench, a bedroll, an idle marker, a doorstep), or at the dungeon itself (the lives' greeting). They notice
; the player, come over and talk, and whoever travels with them has their say too. Asking the player along is theirs
; to do in conversation (the InviteAlong action); only then does the player answer in the popup. When the talk is over
; they set off for the place, leading the way; on arrival they follow the player inside.

Bool Function PlaceVenture(Int id)
    {The former follower (and whoever travels with them) ahead of the player, resting at a spot where people stand,
    out of sight. Only outdoors; false when there is no such spot now (tried again as the player moves).}
    Actor ally = IntelEngine.QuestForm(id, "ally") as Actor
    Actor player = Game.GetPlayer()
    IntelEngine_Core c = Core()
    If ally == None || c == None || player.IsInCombat() || RoadVenture > 0
        Return false
    EndIf
    If !IntelEngine_Speech.HomeMayLeave(ally, "road_encounter") || c.PlayerCanSee(ally)
        Return false   ; 4.3: a small child at home, and nobody of the family there for it now; or the player sees them where they stand
    EndIf
    Cell here = player.GetParentCell()
    If here == None || here.IsInterior()
        Return false
    EndIf
    ObjectReference[] spots = IntelEngine.QuestSpotsAhead(TrailDX(), TrailDY())
    Float[] ground
    If spots.Length == 0
        ; The ground is read only when needed, and a moment later (each read stays under half a millisecond).
        Utility.Wait(0.1)
        ground = IntelEngine.QuestGroundAhead(TrailDX(), TrailDY())
        If ground.Length == 0
            Return false
        EndIf
    EndIf
    ; Where they were, to go back to unseen when no spot ahead is out of sight.
    ObjectReference back = ally.PlaceAtMe(Game.GetFormFromFile(0x0000003B, "Skyrim.esm"), 1, false, false)
    ally.SetAlpha(0.0, false)
    c.RemoveAllPackages(ally, false)
    ObjectReference spot = None
    Int i = 0
    While i < spots.Length && spot == None
        If PutUnseen(ally, spots[i], 70.0, 0.0)
            spot = spots[i]
        EndIf
        i += 1
    EndWhile
    ; No bench or bedroll that way out of sight: on the road ahead itself (or the ground, off the road).
    If spot == None && spots.Length > 0
        Utility.Wait(0.1)
        ground = IntelEngine.QuestGroundAhead(TrailDX(), TrailDY())
    EndIf
    i = 0
    While spot == None && i + 2 < ground.Length
        If PutUnseen(ally, player as ObjectReference, ground[i] - player.GetPositionX(), ground[i + 1] - player.GetPositionY(), ground[i + 2] - player.GetPositionZ() + 20.0)
            spot = ally.PlaceAtMe(Game.GetFormFromFile(0x0000003B, "Skyrim.esm"), 1, false, false)
            RoadMarker = spot
        EndIf
        i += 3
    EndWhile
    If spot == None
        If back != None
            ally.MoveTo(back, 0.0, 0.0, 0.0, false)
        EndIf
    EndIf
    ally.SetAlpha(1.0, false)
    If back != None
        back.Delete()
    EndIf
    If spot == None
        c.DebugMsg("Quests: no spot ahead out of sight for venture " + id + " yet")
        Return false
    EndIf
    OnTheRoad(ally, id)
    Rest(ally, spot, c)
    Actor companion = IntelEngine.QuestForm(id, "companion") as Actor
    If companion != None
        If companion.IsDead() || companion.IsInCombat() || !IntelEngine_Speech.HomeMayLeave(companion, "road_encounter")
            IntelEngine.QuestDropCompanion(id)
        Else
            ; Beside the ally, as unseen as the ally is. They rest at the spot whether or not they have loaded yet: one
            ; fetched from far away was left without orders and walked home to the Rift while the ally named her
            ; (Illia, 2026-11-18).
            companion.SetAlpha(0.0, false)
            c.RemoveAllPackages(companion, false)
            PutUnseen(companion, ally as ObjectReference, 110.0, 60.0)
            OnTheRoad(companion, id)
            Rest(companion, spot, c)
            companion.SetAlpha(1.0, false)
            If companion.GetWorldSpace() != ally.GetWorldSpace() || companion.GetDistance(ally) > 1500.0
                Release(companion, c)
                IntelEngine.QuestDropCompanion(id)
                c.DebugMsg("Quests: " + companion.GetDisplayName() + " could not be put beside " + ally.GetDisplayName() + "; " + ally.GetDisplayName() + " travels alone")
            EndIf
        EndIf
    EndIf
    IntelEngine.QuestVenturePlaced(id)
    RoadVenture = id
    RoadState = ROAD_RESTING
    RoadSpot = spot
    RoadHere = false
    RoadSince = Utility.GetCurrentRealTime()
    IntelEngine.LivingWorldMomentDispatched(ally, "road_encounter")
    c.DebugMsg("Quests: " + ally.GetDisplayName() + " rests ahead of the player on the way to " + IntelEngine.QuestText(id, "place") + " (venture " + id + ")")
    Return true
EndFunction

Bool Function PutUnseen(Actor npc, ObjectReference at, Float dx, Float dy, Float dz = 0.0)
    {Moved there (they are invisible while this runs), onto ground they can walk; true when the player cannot see
    the spot they ended on.}
    npc.MoveTo(at, dx, dy, dz, false)
    Int waited = 0
    ; Someone from far away needs a few seconds to load.
    While !npc.Is3DLoaded() && waited < 30
        Utility.Wait(0.1)
        waited += 1
    EndWhile
    PO3_SKSEFunctions.MoveToNearestNavmeshLocation(npc)
    Return npc.Is3DLoaded() && !Core().PlayerCanSee(npc)
EndFunction

; ----------------------------------------------------------------------------------------------- a child who comes along
;
; 4.3: somebody with a small child of the player's at home may bring them along where the way is short, by day and peaceful
; (HomeTies.h in the DLL: who, when, and what is to be done about them now, is decided there, and only a child the family
; record names as the player's own is ever handed out). The child is set down beside the parent
; where nobody sees it, keeps beside them, and is back where they were taken from once the visit is over. No package of
; ours is ever put on a child: only the game's own keeping beside somebody, which another mod's packages survive.

Int Property ALONG_BRING = 1 AutoReadOnly
Int Property ALONG_KEEP = 2 AutoReadOnly
Int Property ALONG_LET = 3 AutoReadOnly
Int Property ALONG_HOME = 4 AutoReadOnly
Int Property ALONG_FORGET = 5 AutoReadOnly

Event OnFamilySetDown(String eventName, String strArg, Float numArg, Form sender)
    {Somebody has just been set down near the player, out of sight: whoever came along with them is seen to at once, not at
    the next look.}
    WatchAlong()
EndEvent

Function ShowAlong()
    {After a load: nobody stays invisible because the game was saved while they were being moved.}
    Int i = IntelEngine_Speech.HomeAlong() - 1
    While i >= 0
        Actor child = IntelEngine_Speech.HomeAlongChild(i)
        If child != None
            child.SetAlpha(1.0, false)
        EndIf
        i -= 1
    EndWhile
EndFunction

Function WatchAlong()
    Int i = IntelEngine_Speech.HomeAlong() - 1
    While i >= 0
        Actor child = IntelEngine_Speech.HomeAlongChild(i)
        If child != None
            SeeToChild(child)
        EndIf
        i -= 1
    EndWhile
EndFunction

Function SeeToChild(Actor child)
    IntelEngine_Core c = Core()
    Actor guardian = IntelEngine_Speech.HomeAlongParent(child)
    If c == None
        Return
    EndIf
    Int trip = 0
    Bool apartNow = false
    If guardian != None
        If StorageUtil.GetIntValue(guardian, "Intel_Outing", 0) != 0
            trip = 2
        ElseIf c.OwnsPackagesOf(guardian)
            trip = 1
        EndIf
        apartNow = c.InAPrivateScene(guardian)
    EndIf
    Int next = IntelEngine_Speech.HomeAlongNext(child, trip, apartNow, c.PlayerCanSee(guardian), c.PlayerCanSee(child))
    If next == ALONG_BRING
        BringAlong(child, guardian, c)
    ElseIf next == ALONG_KEEP
        child.KeepOffsetFromActor(guardian, 70.0, -60.0, 0.0, 0.0, 0.0, 0.0, 150.0, 60.0)
    ElseIf next == ALONG_LET
        child.ClearKeepOffsetFromActor()
    ElseIf next == ALONG_HOME
        TakeHome(child, c, apartNow)
    ElseIf next == ALONG_FORGET
        StorageUtil.UnsetIntValue(child, "Intel_AlongFrom")   ; (the next visit may set out from somewhere else)
        IntelEngine_Speech.HomeAlongDone(child, ALONG_FORGET)
    EndIf
EndFunction

Function BringAlong(Actor child, Actor guardian, IntelEngine_Core c)
    ObjectReference from = c.PlaceMarkerOf(child)
    If from == None || guardian == None
        IntelEngine_Speech.HomeAlongDone(child, 0)
        Return
    EndIf
    ; Where they are taken from, to be back there afterwards: once a visit, for a later move starts on the way.
    Bool first = StorageUtil.GetIntValue(child, "Intel_AlongFrom", 0) == 0
    If first
        from.MoveTo(child)
        StorageUtil.SetIntValue(child, "Intel_AlongFrom", 1)
    EndIf
    child.SetAlpha(0.0, false)
    If PutUnseen(child, guardian as ObjectReference, 90.0, 60.0)
        child.SetAlpha(1.0, false)
        IntelEngine_Speech.HomeAlongDone(child, ALONG_BRING)
        c.DebugMsg("Family: " + child.GetDisplayName() + " is beside " + guardian.GetDisplayName())
        Return
    EndIf
    ; In the player's sight by now, or not loaded: back where they were, and another moment.
    child.MoveTo(from, 0.0, 0.0, 0.0, false)
    child.SetAlpha(1.0, false)
    If first
        StorageUtil.UnsetIntValue(child, "Intel_AlongFrom")   ; (never left: the next try marks anew)
    EndIf
    IntelEngine_Speech.HomeAlongDone(child, 0)
EndFunction

Function TakeHome(Actor child, IntelEngine_Core c, Bool atOnce)
    {The visit is over, and nobody sees them now: back where they were taken from. When they are there already, on foot
    beside the parent, they are only let go. With the player standing right there they wait until the player has gone on,
    unless they have to go at once.}
    child.ClearKeepOffsetFromActor()
    ObjectReference from = c.PlaceMarkerOf(child)
    If StorageUtil.GetIntValue(child, "Intel_AlongFrom", 0) != 0 && from != None && !CloseBy(child, from)
        If !atOnce && CloseBy(Game.GetPlayer(), from)
            IntelEngine_Speech.HomeAlongDone(child, 0)
            Return
        EndIf
        child.MoveTo(from, 0.0, 0.0, 0.0, false)
    EndIf
    StorageUtil.UnsetIntValue(child, "Intel_AlongFrom")
    IntelEngine_Speech.HomeAlongDone(child, ALONG_HOME)
    c.DebugMsg("Family: " + child.GetDisplayName() + " is home again")
EndFunction

Bool Function CloseBy(Actor who, ObjectReference place)
    Cell there = place.GetParentCell()
    If there == None || who.GetParentCell() == there
        Return there != None
    EndIf
    Return !there.IsInterior() && who.GetWorldSpace() == place.GetWorldSpace() && who.GetDistance(place) < 2500.0
EndFunction

Float Function TrailDX()
    {The way the player has been going lately (east-west), 0 when standing: then the way they face.}
    If TrailCount < 2 || TrailX.Length != 24
        Return 0.0
    EndIf
    Int last = (TrailHead + 23) % 24
    Int span = TrailCount
    If span > 4
        span = 4
    EndIf
    Return TrailX[last] - TrailX[(TrailHead + 24 - span) % 24]
EndFunction

Float Function TrailDY()
    If TrailCount < 2 || TrailY.Length != 24
        Return 0.0
    EndIf
    Int last = (TrailHead + 23) % 24
    Int span = TrailCount
    If span > 4
        span = 4
    EndIf
    Return TrailY[last] - TrailY[(TrailHead + 24 - span) % 24]
EndFunction

Function RecordTrail()
    {Where the player walks outdoors, every 400 units or more; a jump (fast travel, a door) starts over. It gives the
    way the player is going.}
    Actor player = Game.GetPlayer()
    Cell here = player.GetParentCell()
    If here == None || here.IsInterior() || TrailX.Length != 24
        Return
    EndIf
    WorldSpace world = player.GetWorldSpace()
    If world != TrailWorld
        TrailWorld = world
        TrailCount = 0
    EndIf
    Float x = player.GetPositionX()
    Float y = player.GetPositionY()
    If TrailCount > 0
        Int last = (TrailHead + 23) % 24
        Float dx = x - TrailX[last]
        Float dy = y - TrailY[last]
        Float d = Math.Sqrt(dx * dx + dy * dy)
        If d < 400.0
            Return
        EndIf
        If d > 3000.0
            TrailCount = 0
        EndIf
    EndIf
    TrailX[TrailHead] = x
    TrailY[TrailHead] = y
    TrailHead = (TrailHead + 1) % 24
    If TrailCount < 24
        TrailCount += 1
    EndIf
EndFunction

; Packages of the meeting. Each change puts on another package than the one they were on: a travel package put back on
; with a new target keeps its old one (Jenassa walked on to White River Watch, 2026-11-18).

Function Rest(Actor npc, ObjectReference spot, IntelEngine_Core c)
    {Resting at the spot: sitting, standing about, as people do on a break from the road.}
    ActorUtil.RemovePackageOverride(npc, c.TravelPackage_Walk)
    PO3_SKSEFunctions.SetLinkedRef(npc, spot, c.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, c.SandboxNearPlayerPackage, c.PRIORITY_SANDBOX, 1)
    npc.EvaluatePackage()
EndFunction

Function ComeOver(Actor npc, IntelEngine_Core c)
    {They noticed the player: they walk over.}
    ActorUtil.RemovePackageOverride(npc, c.SandboxNearPlayerPackage)
    PO3_SKSEFunctions.SetLinkedRef(npc, Game.GetPlayer() as ObjectReference, c.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, c.TravelPackage_Walk, c.PRIORITY_TRAVEL, 1)
    npc.EvaluatePackage()
EndFunction

Function ReAim(Actor npc, IntelEngine_Core c, Bool jog)
    {Come over again, toward where the player is now.}
    ActorUtil.RemovePackageOverride(npc, c.TravelPackage_Walk)
    ActorUtil.RemovePackageOverride(npc, c.TravelPackage_Jog)
    PO3_SKSEFunctions.SetLinkedRef(npc, Game.GetPlayer() as ObjectReference, c.IntelEngine_TravelTarget)
    If jog
        ActorUtil.AddPackageOverride(npc, c.TravelPackage_Jog, c.PRIORITY_TRAVEL, 1)
    Else
        ActorUtil.AddPackageOverride(npc, c.TravelPackage_Walk, c.PRIORITY_TRAVEL, 1)
    EndIf
    npc.EvaluatePackage()
EndFunction

Function Linger(Actor npc, IntelEngine_Core c)
    {Standing with the player while they talk.}
    ActorUtil.RemovePackageOverride(npc, c.TravelPackage_Walk)
    ActorUtil.RemovePackageOverride(npc, c.TravelPackage_Jog)
    PO3_SKSEFunctions.SetLinkedRef(npc, Game.GetPlayer() as ObjectReference, c.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, c.SandboxNearPlayerPackage, c.PRIORITY_SANDBOX, 1)
    npc.EvaluatePackage()
EndFunction

Function SetOff(Actor npc, ObjectReference goal, IntelEngine_Core c)
    {The talk is over: on to the place (leading the way when the player comes).}
    ActorUtil.RemovePackageOverride(npc, c.SandboxNearPlayerPackage)
    If goal != None
        PO3_SKSEFunctions.SetLinkedRef(npc, goal, c.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(npc, c.TravelPackage_Walk, c.PRIORITY_TRAVEL, 1)
    EndIf
    npc.EvaluatePackage()
EndFunction

Function OnTheRoad(Actor npc, Int id)
    {The meeting gives them packages now: Core's sweep of stray packages leaves them alone (it took Jenassa's and
    Vilkas' off on the road before, 2026-11-18). The mark goes with our packages (Release).}
    If npc != None
        StorageUtil.SetIntValue(npc, "Intel_RoadVenture", id)
        StorageUtil.SetFloatValue(npc, "Intel_RoadVentureAt", Utility.GetCurrentGameTime())
    EndIf
EndFunction

Function Release(Actor npc, IntelEngine_Core c)
    {Our packages off: their own life, or their own way home, goes on.}
    If npc == None
        Return
    EndIf
    StorageUtil.UnsetIntValue(npc, "Intel_RoadVenture")
    StorageUtil.UnsetFloatValue(npc, "Intel_RoadVentureAt")
    If c == None
        Return
    EndIf
    ActorUtil.RemovePackageOverride(npc, c.SandboxNearPlayerPackage)
    ActorUtil.RemovePackageOverride(npc, c.TravelPackage_Walk)
    ActorUtil.RemovePackageOverride(npc, c.TravelPackage_Jog)
    PO3_SKSEFunctions.SetLinkedRef(npc, None, c.IntelEngine_TravelTarget)
    npc.EvaluatePackage()
EndFunction

Function LetGo(Actor npc, IntelEngine_Core c)
    {Our packages off, unless a task of their own leads them now: its packages are the same travel packages, and
    taking them off would stop that trip.}
    If npc != None && c.FindSlotByAgent(npc) < 0
        Release(npc, c)
    ElseIf npc != None
        StorageUtil.UnsetIntValue(npc, "Intel_RoadVenture")
        StorageUtil.UnsetFloatValue(npc, "Intel_RoadVentureAt")
    EndIf
EndFunction

Int Function TaskCheck(Int id, Actor ally, Actor companion, IntelEngine_Core c)
    {Before the venture is taken on: 2 when the ally has a task of their own (the venture lapses), 1 when only the
    companion was called away (they drop out of it and the ally goes on alone), 0 when neither.}
    If c.FindSlotByAgent(ally) >= 0
        Return 2
    EndIf
    If companion != None && c.FindSlotByAgent(companion) >= 0
        LetGo(companion, c)
        IntelEngine.QuestDropCompanion(id)
        c.DebugMsg("Quests: " + companion.GetDisplayName() + " was called away; " + ally.GetDisplayName() + " goes on alone")
        Return 1
    EndIf
    Return 0
EndFunction

Bool Function OwnTask(Actor ally, Actor companion, IntelEngine_Core c)
    {A task of their own came of the talk (Jenassa answered "not this time" with IntelEngine's GoToLocation to the
    place, taking Illia, 2026-11-18): it leads them from here, and the meeting lets them go.}
    Return c.FindSlotByAgent(ally) >= 0 || (companion != None && c.FindSlotByAgent(companion) >= 0)
EndFunction

ObjectReference Function Goal(Int id, Actor ally)
    {Where they are going: the place itself, by the reference the quest holds (its boss room; the game paths them
    there through its door). Not by its name: "White River Watch" once resolved to the river by Riverwood.}
    ObjectReference anchor = IntelEngine.QuestForm(id, "anchor") as ObjectReference
    If anchor != None
        Return anchor
    EndIf
    Return IntelEngine.ResolveAnyDestination(ally, IntelEngine.QuestText(id, "place"))
EndFunction

Function ReleaseRoad()
    IntelEngine_Core c = Core()
    If RoadVenture > 0 && c != None
        Actor ally = IntelEngine.QuestForm(RoadVenture, "ally") as Actor
        Actor companion = IntelEngine.QuestForm(RoadVenture, "companion") as Actor
        If Math.LogicalAnd(IntelEngine.QuestField(RoadVenture, "placed"), PLACED_MET) != 0
            ; They talked with the player just now: their own life does not greet the player again.
            IntelEngine.LivingWorldMarkGreeted(ally)
            IntelEngine.LivingWorldMarkGreeted(companion)
        EndIf
        LetGo(ally, c)
        LetGo(companion, c)
    EndIf
    RoadVenture = 0
    RoadState = 0
    If RoadMarker != None
        RoadMarker.Delete()
        RoadMarker = None
    EndIf
EndFunction

Bool Function IsOnTheRoad()
    {4.3: a venture's people are out on the road for the player now (Lives.RoadIsFree).}
    Return RoadVenture > 0
EndFunction

Bool Function Answered(Actor ally)
    {They have said their piece since the player turned them down (their answer comes some seconds after it, and
    they say it before they turn to go), or half a minute went by without one.}
    Float since = Utility.GetCurrentRealTime() - RoadSince
    Float a = IntelEngine.GetSecondsSinceNPCSpoke(ally)
    Return (a >= 0.0 && a < since) || since >= 30.0
EndFunction

Bool Function AllyGreeted(Actor ally)
    {The ally has spoken since they stopped to talk with the player.}
    Float a = IntelEngine.GetSecondsSinceNPCSpoke(ally)
    Return a >= 0.0 && a < Utility.GetCurrentRealTime() - RoadMetAt
EndFunction

Bool Function TalkIsOver(Actor ally, Actor companion)
    {Nobody of the three has said anything for a while.}
    Float a = IntelEngine.GetSecondsSinceNPCSpoke(ally)
    If Speaking(ally) || (a >= 0.0 && a < 15.0)
        Return false
    EndIf
    If companion != None
        Float b = IntelEngine.GetSecondsSinceNPCSpoke(companion)
        If Speaking(companion) || (b >= 0.0 && b < 15.0)
            Return false
        EndIf
    EndIf
    Float p = IntelEngine.GetSecondsSincePlayerSpoke()
    Return p < 0.0 || p >= 15.0
EndFunction

Function WatchRoad()
    {The meeting, every two seconds while a venture's people are out there.}
    If RoadVenture <= 0
        Return
    EndIf
    If RoadSince > Utility.GetCurrentRealTime()
        RoadSince = Utility.GetCurrentRealTime()    ; saved in a longer session: that clock starts over at each launch
    EndIf
    Int id = RoadVenture
    IntelEngine_Core c = Core()
    Actor player = Game.GetPlayer()
    Actor ally = IntelEngine.QuestForm(id, "ally") as Actor
    Actor companion = IntelEngine.QuestForm(id, "companion") as Actor
    Int phase = IntelEngine.QuestField(id, "phase")
    If ally == None || c == None
        RoadVenture = 0
        Return
    EndIf
    Float now = Utility.GetCurrentRealTime()
    Float d = 99999.0
    If ally.Is3DLoaded() && ally.GetParentCell() != None && (ally.GetWorldSpace() == player.GetWorldSpace() || ally.GetParentCell() == player.GetParentCell())
        d = ally.GetDistance(player)
    EndIf

    If RoadState == ROAD_LEAVING
        ; Turned down: on their way when the talk is over, and let go once out of sight.
        If OwnTask(ally, companion, c)
            c.DebugMsg("Quests: " + ally.GetDisplayName() + " goes on with a task of their own")
            ReleaseRoad()
        ElseIf !RoadSetOff && ((Answered(ally) && TalkIsOver(ally, companion)) || d > 1200.0 || now - RoadSince > 180.0)
            RoadSetOff = true
            ObjectReference goal = Goal(id, ally)
            SetOff(ally, goal, c)
            If companion != None
                SetOff(companion, goal, c)
            EndIf
            If goal != None
                c.DebugMsg("Quests: " + ally.GetDisplayName() + " sets off for " + IntelEngine.QuestText(id, "place") + " (goal " + goal.GetFormID() + ", " + (d as Int) + " units from the player)")
            Else
                c.DebugMsg("Quests: " + ally.GetDisplayName() + " found no way to " + IntelEngine.QuestText(id, "place"))
            EndIf
        ElseIf RoadSetOff && (!ally.Is3DLoaded() || d > 6000.0)
            c.DebugMsg("Quests: " + ally.GetDisplayName() + " is out of sight and goes on with their own life")
            ReleaseRoad()
        EndIf
        Return
    EndIf
    If RoadState == ROAD_JOINED
        ; Together: they lead the way, and follow the player once both are there.
        If phase != 1
            ReleaseRoad()
        ElseIf IntelEngine.QuestField(id, "step") >= 1
            RoadVenture = 0
            RoadState = 0
            BeginVenture(id)
        EndIf
        Return
    EndIf
    If phase != PHASE_PLANNED
        ReleaseRoad()
        Return
    EndIf
    If RoadState == ROAD_RESTING || RoadState == ROAD_COMING || RoadState == ROAD_TALKING || RoadState == ROAD_SETOFF
        Int tasks = TaskCheck(id, ally, companion, c)
        If tasks == 2
            ; Given a task of their own (the story, another mod, their own choice in the talk): it comes first.
            c.DebugMsg("Quests: " + ally.GetDisplayName() + " has a task of their own; the venture lapses")
            IntelEngine.QuestEndPlanned(id, ENDING_LAPSED)
            ReleaseRoad()
            Return
        ElseIf tasks == 1
            companion = None
        EndIf
    EndIf

    If RoadState == ROAD_RESTING
        If ally.Is3DLoaded() && !ally.IsInCombat() && !player.IsInCombat() && !IntelEngine_Speech.ScriptedDialogueBusy() && (d <= RECOGNISE_ANYWAY || (d <= RECOGNISE_DISTANCE && ally.HasLOS(player)))
            ComeOver(ally, c)
            If companion != None && companion.Is3DLoaded()
                ComeOver(companion, c)
            EndIf
            RoadState = ROAD_COMING
            RoadSince = now
            RoadLastD = d
            RoadStalled = 0
            RoadJog = false
            c.DebugMsg("Quests: " + ally.GetDisplayName() + " recognises " + player.GetDisplayName() + " and comes over (" + (d as Int) + " units)")
        EndIf
    ElseIf RoadState == ROAD_COMING
        If d <= 450.0
            If !IntelEngine_Speech.ScriptedDialogueBusy()
                Meet(id, ally, companion, c)
            EndIf
        ElseIf d > 5000.0 || now - RoadSince > 90.0
            ; The player went on before they got there: back to their rest.
            Rest(ally, RoadSpot, c)
            If companion != None
                Rest(companion, RoadSpot, c)
            EndIf
            RoadState = ROAD_RESTING
        Else
            ; No nearer for three looks: the walk went where the player stood when it began. Aimed again, with the
            ; other package (the same one put back on keeps its old target).
            If d > RoadLastD - 50.0
                RoadStalled += 1
            Else
                RoadStalled = 0
            EndIf
            RoadLastD = d
            If RoadStalled >= 3
                RoadStalled = 0
                RoadJog = !RoadJog
                ReAim(ally, c, RoadJog)
                If companion != None && companion.Is3DLoaded()
                    ReAim(companion, c, RoadJog)
                EndIf
            EndIf
        EndIf
    ElseIf RoadState == ROAD_TALKING
        If IntelEngine.StoryPartyHeld(ally) || (companion != None && IntelEngine.StoryPartyHeld(companion))
            ; Another mod's follow, chosen in the conversation: they agreed to have the player along. Joined.
            TakePlayerAlong(ally)
        ElseIf !AllyGreeted(ally) && d <= 1200.0 && now - RoadMetAt < 120.0
            ; Their greeting has not been said yet. Another conversation can hold the scene (the GameMaster had Olava
            ; talking, and Jenassa's greeting waited behind her until Ugor's line pushed it out, 2026-11-18): it is
            ; given again while they wait, and nobody sets off before it is said.
            If now - RoadGreetAt >= 20.0 && RoadGreetTries < 4 && !IntelEngine_Speech.ScriptedDialogueBusy() && !Speaking(ally) \
                && (companion == None || !Speaking(companion))
                RoadGreetTries += 1
                RoadGreetAt = now
                c.DebugMsg("Quests: " + ally.GetDisplayName() + " has not had their say yet; the greeting is given again (" + RoadGreetTries + ")")
                c.SendTaskNarration(ally, IntelEngine.QuestText(id, "roadnarration"), player)
            EndIf
        ElseIf d <= 800.0 && IntelEngine_Speech.ScriptedDialogueBusy() && now - RoadSince <= 180.0
            Return
        ElseIf TalkIsOver(ally, companion) && now - RoadSince >= 25.0 && d <= 800.0 && !IntelEngine_Speech.ScriptedDialogueBusy() && Math.LogicalAnd(IntelEngine.QuestField(id, "placed"), PLACED_INVITED) == 0
            ; The talk is over and the player is still standing with them: they ask, as anyone would, rather than
            ; walk off. At Embershard the player said yes in words while the model chose an action that does not
            ; exist; Jenassa walked into the mine alone and the venture lapsed (2026-11-18). (Until 4.3 the window came up
            ; with nobody having said a word.)
            AskAlong(ally, "would like " + player.GetDisplayName() + " to come along to " + IntelEngine.QuestText(id, "place") + ", and is about to say so to " + player.GetDisplayName())
        ElseIf TalkIsOver(ally, companion) && now - RoadSince >= 25.0 || d > 1200.0 || now - RoadSince > 180.0
            ObjectReference goal = Goal(id, ally)
            SetOff(ally, goal, c)
            If companion != None
                SetOff(companion, goal, c)
            EndIf
            If goal != None
                c.DebugMsg("Quests: " + ally.GetDisplayName() + " sets off for " + IntelEngine.QuestText(id, "place") + " (goal " + goal.GetFormID() + ")")
            Else
                c.DebugMsg("Quests: " + ally.GetDisplayName() + " found no way to " + IntelEngine.QuestText(id, "place"))
            EndIf
            RoadState = ROAD_SETOFF
            RoadSince = now
            RoadNear = 0.0
            RoadFar = 0.0
        EndIf
    ElseIf RoadState == ROAD_SETOFF
        If d <= 1500.0
            RoadNear += WATCH_SECONDS
        EndIf
        If d > 5000.0
            RoadFar += WATCH_SECONDS
        Else
            RoadFar = 0.0
        EndIf
        If IntelEngine.StoryPartyHeld(ally) || (companion != None && IntelEngine.StoryPartyHeld(companion))
            TakePlayerAlong(ally)
        ElseIf RoadNear >= 40.0 && d <= 1500.0 && !IntelEngine_Speech.ScriptedDialogueBusy() && Math.LogicalAnd(IntelEngine.QuestField(id, "placed"), PLACED_INVITED) == 0
            ; The player walks along with them: they turn and ask, as anyone would.
            AskAlong(ally, "notices that " + player.GetDisplayName() + " has been walking along, and would like to know whether " + player.GetDisplayName() + " means to come all the way to " + IntelEngine.QuestText(id, "place"))
        ElseIf RoadFar >= 60.0
            ; They went their way and the player theirs: nothing came of it (nobody asked, nobody refused). A minute
            ; out of sight or far away, not the moment they step through a door: at a dungeon they go in, and a
            ; player who follows them inside finds them there.
            IntelEngine.QuestEndPlanned(id, ENDING_LAPSED)
            ReleaseRoad()
        EndIf
    EndIf
EndFunction

Function Meet(Int id, Actor ally, Actor companion, IntelEngine_Core c)
    {Face to face: they stop and talk (the ally first, then whoever travels with them).}
    Actor player = Game.GetPlayer()
    Linger(ally, c)
    If companion != None && companion.Is3DLoaded()
        Linger(companion, c)
    EndIf
    IntelEngine.QuestSetPlaced(id, PLACED_MET)
    RoadState = ROAD_TALKING
    RoadSince = Utility.GetCurrentRealTime()
    RoadGreetAt = RoadSince
    RoadGreetTries = 1
    ally.SetLookAt(player)
    If RoadGreetedAlready
        ; Met at a dungeon: the lives' greeting started the talk already (RoadMetAt is when it came).
        RoadGreetedAlready = false
    Else
        RoadMetAt = RoadSince
        c.SendTaskNarration(ally, IntelEngine.QuestText(id, "roadnarration"), player)
    EndIf
    If companion != None
        CompanionPending = true
        Int handle = ModEvent.Create("IntelEngine_QuestCompanionSpeaks")
        If handle
            ModEvent.PushInt(handle, id)
            ModEvent.Send(handle)
        EndIf
    EndIf
EndFunction

Event OnCompanionSpeaks(Int id)
    {The companion has their say once the ally has finished (one speaker at a time).}
    Actor companion = IntelEngine.QuestForm(id, "companion") as Actor
    Actor ally = IntelEngine.QuestForm(id, "ally") as Actor
    Actor player = Game.GetPlayer()
    If companion == None || companion.IsDead() || !companion.Is3DLoaded()
        CompanionPending = false
        Return
    EndIf
    ; After the ally, never before: their greeting can wait behind another conversation, and a companion's line
    ; then pushed it out (Ugor spoke first and Jenassa never did, 2026-11-18).
    Float waited = 0.0
    While !AllyGreeted(ally) && waited < 120.0 && RoadVenture == id && RoadState == ROAD_TALKING
        Utility.Wait(1.0)
        waited += 1.0
    EndWhile
    If !AllyGreeted(ally) || RoadVenture != id || RoadState != ROAD_TALKING
        CompanionPending = false
        Return
    EndIf
    WaitForSilence(ally, 40.0, 4.0)
    Utility.Wait(1.5)
    ; A quest scene may have started while the first speaker had the floor.
    Int breaths = 0
    While breaths < 30 && RoadVenture == id && RoadState == ROAD_TALKING && IntelEngine_Speech.ScriptedDialogueBusy()
        Utility.Wait(1.0)
        breaths += 1
    EndWhile
    If RoadVenture != id || RoadState != ROAD_TALKING || IntelEngine_Speech.ScriptedDialogueBusy() || !companion.Is3DLoaded() || companion.IsDead() || companion.GetDistance(player) > 1500.0
        CompanionPending = false
        Return
    EndIf
    companion.SetLookAt(player)
    Core().SendTaskNarration(companion, CompanionNarration(id, companion), player)
    WaitForTheirSay(companion, 20.0, 4.0)
    CompanionPending = false
EndEvent

Function MeetHere(Actor npc)
    {From the lives' greeting: a former follower on an adventure of their own life at a dungeon noticed the player.
    The venture is theirs to offer in conversation, as on the road.}
    If npc == None || RoadVenture > 0 || !Enabled()
        Return
    EndIf
    Int id = IntelEngine.QuestPlanVentureHere(npc)
    If id <= 0
        Return
    EndIf
    IntelEngine.QuestVenturePlaced(id)
    IntelEngine.QuestSetPlaced(id, PLACED_ATPLACE)
    OnTheRoad(npc, id)
    RoadVenture = id
    RoadHere = true
    RoadSpot = npc as ObjectReference
    ; They noticed the player from as far as 1200 units: they come over first, as on the road, and the lives'
    ; greeting counts as theirs. Talking at that distance, the meeting took the player for gone and Jenassa walked
    ; into the mine after 18 seconds (2026-11-18).
    IntelEngine_Core c = Core()
    ComeOver(npc, c)
    Actor companion = IntelEngine.QuestForm(id, "companion") as Actor
    If companion != None && !companion.IsDead() && companion.Is3DLoaded()
        OnTheRoad(companion, id)
        ComeOver(companion, c)
    EndIf
    RoadState = ROAD_COMING
    RoadSince = Utility.GetCurrentRealTime()
    RoadMetAt = RoadSince
    RoadLastD = npc.GetDistance(Game.GetPlayer())
    RoadStalled = 0
    RoadJog = false
    RoadGreetedAlready = true
    c.DebugMsg("Quests: " + npc.GetDisplayName() + " met at " + IntelEngine.QuestText(id, "place") + " (venture " + id + ")")
EndFunction

Int Function Asking(Actor akNPC)
    {The venture this person may take the player along on now (met, not asked yet), marked as asked; 0 = none.}
    If akNPC == None
        Return 0
    EndIf
    Int id = IntelEngine.QuestVentureOf(akNPC)
    If id <= 0 || IntelEngine.QuestField(id, "phase") != PHASE_PLANNED
        Return 0
    EndIf
    If Math.LogicalAnd(IntelEngine.QuestField(id, "placed"), PLACED_INVITED) != 0
        Return 0
    EndIf
    IntelEngine.QuestSetPlaced(id, PLACED_INVITED)
    Return id
EndFunction

Function InviteAlong(Actor akNPC)
    {The InviteAlong action: they ask the player along, in the reply it comes with. The player answers in the popup, once they
    have finished.}
    AskAlong(akNPC, "")
EndFunction

Function AskAlong(Actor akNPC, String words)
    {They ask the player along: in the reply the action came with (no words), or given these to say. The words tell what they would
    like and never that they asked: whether they came to say it is seen afterwards (HeardSince), and everybody near has a
    narration for a fact.}
    Int id = Asking(akNPC)
    If id <= 0
        Return
    EndIf
    Actor player = Game.GetPlayer()
    Float askedAt = ReplySince(akNPC)
    If words != ""
        askedAt = Utility.GetCurrentRealTime()
        Core().SendTaskNarration(akNPC, words, player)
    EndIf
    ; The action comes with the reply's text, before a word of it is spoken: first the whole reply (it begins, then
    ; four quiet seconds, as a reply comes in several lines), then the companion's say if it is still to come. The
    ; popup came while Jenassa was still asking (the user, 2026-11-18).
    WaitForTheirSay(akNPC, 30.0, 4.0)
    ; Then the other of the two (the companion may be the one who asked), only while they still have something to
    ; say: speaking now, a line on its way, or their turn just given. The popup came 18 s after Vilkas had asked and
    ; finished, waiting for a turn he had already had (2026-11-18).
    Actor ally = IntelEngine.QuestForm(id, "ally") as Actor
    Actor other = IntelEngine.QuestForm(id, "companion") as Actor
    If other == akNPC
        other = ally
    EndIf
    If other != None && other.Is3DLoaded()
        If Speaking(other)
            WaitForQuiet(other, 30.0, 4.0)
        ElseIf CompanionPending && other != ally
            WaitForTheirSay(other, 6.0, 4.0)
        EndIf
    EndIf
    Bool heard = HeardSince(akNPC, askedAt)
    If akNPC.IsDead() || akNPC.IsInCombat() || !akNPC.Is3DLoaded() || player.IsInCombat() || akNPC.GetDistance(player) > 1500.0
        ; A fight, a door or the player walking on came between: no window over it, and nothing is noted. The player may still ask to
        ; come along (TakePlayerAlong); else the two go their ways and nothing came of it.
        Core().DebugMsg("Quests: #" + id + " " + akNPC.GetDisplayName() + " could not ask the player along now; nothing is noted")
        Return
    EndIf
    String choice = Core().ShowChoice(akNPC.GetDisplayName(), "Come along", IntelEngine.QuestText(id, "prompt"), "I'll come along", "Not this time", "", 0.0, akNPC)
    If IntelEngine.QuestField(id, "phase") != PHASE_PLANNED
        Return
    EndIf
    heard = heard || HeardSince(akNPC, askedAt)
    If choice == "TIMED_OUT"
        ; No answer (or a window that could not be shown) is no refusal: the invitation stands, and the player may
        ; still ask to come along (TakePlayerAlong); it lapses by itself if never taken up.
        If heard
            Core().InjectFact(akNPC, "asked " + player.GetDisplayName() + " to come along to " + IntelEngine.QuestText(id, "place") + " and has had no answer yet")
        EndIf
        Core().DebugMsg("Quests: #" + id + " the invitation along had no answer (heard: " + heard + "); it stays open")
        Return
    EndIf
    If choice == "I'll come along"
        JoinNow(id, akNPC, "hears that " + player.GetDisplayName() + " will come along to " + IntelEngine.QuestText(id, "place") + ", and now travels with " + player.GetDisplayName() + " as a companion")
    ElseIf choice == "Not this time"
        ; A no to what nobody heard asked ends it all the same, and they go on; there is nothing for them to remember.
        Int ending = ENDING_LAPSED
        If heard
            ending = ENDING_DECLINED
        EndIf
        If !IntelEngine.QuestEndPlanned(id, ending)
            Return     ; the invitation already changed hands
        EndIf
        If heard
            Core().SendTaskNarration(akNPC, "hears that " + player.GetDisplayName() + " will not be joining this time", player)
        EndIf
        RoadVenture = id
        RoadState = ROAD_LEAVING
        RoadSetOff = false
        RoadSince = Utility.GetCurrentRealTime()
    EndIf
EndFunction

Function PlayerAskedAlong(Actor akNPC)
    {The TakePlayerAlong action, chosen in a talk: only when it was the player who asked, not somebody else.}
    If !IntelEngine_API.TalkWithAnother(akNPC)
        TakePlayerAlong(akNPC)
    EndIf
EndFunction

Function TakePlayerAlong(Actor akNPC)
    {The TakePlayerAlong action: the player asked to come along and they agreed in their own reply. Nothing more to
    ask: the player is with them now (the user, 2026-11-18: "if I ask to join, they just join"). The same when they had
    asked themselves and had no answer (InviteAlong): the invitation stands until somebody says no.}
    Int id = Asking(akNPC)
    If id <= 0 && akNPC != None
        id = IntelEngine.QuestVentureOf(akNPC)      ; (planned still: neither taken on nor refused)
    EndIf
    If id > 0
        JoinNow(id, akNPC, "")
    EndIf
EndFunction

Function JoinNow(Int id, Actor akNPC, String narration)
    {Together now: the journal quest opens, and they follow the player to the place as companions, at the player's
    pace (the user, 2026-11-18: leading the way had the player trailing behind their slow walk, and Jenassa stuck by
    a river).}
    If !IntelEngine.QuestAccept(id)
        Return
    EndIf
    IntelEngine_Core c = Core()
    If narration != ""
        c.SendTaskNarration(akNPC, narration, Game.GetPlayer())
    EndIf
    Open(id)
    Actor ally = IntelEngine.QuestForm(id, "ally") as Actor
    Actor companion = IntelEngine.QuestForm(id, "companion") as Actor
    RoadVenture = id
    RoadState = ROAD_JOINED
    JoinPlayer(id, ally, c)
    JoinPlayer(id, companion, c)
EndFunction

Function JoinPlayer(Int id, Actor npc, IntelEngine_Core c)
    {One of them follows the player, through the follower system the player uses (SeverActions when installed,
    else SkyrimNet's follow; IntelEngine's own follow package when neither answers). Someone already following
    the player (another mod's follow, chosen in the talk) stays as they are, and stays when the venture ends.}
    If npc == None || npc.IsDead()
        Return
    EndIf
    Release(npc, c)
    If c.IsFollowingPlayer(npc)
        Return
    EndIf
    String how = IntelEngine.QuestFollower(npc, true)
    If how == ""
        IntelEngine_Threads t = Threads()
        If t != None
            t.Follow(npc, true)
        EndIf
        how = "IntelEngine"
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_VentureFollower", id)
    StorageUtil.SetStringValue(npc, "Intel_VentureFollowerHow", how)
    c.DebugMsg("Quests: " + npc.GetDisplayName() + " follows the player for venture " + id + " (" + how + ")")
EndFunction

Function LeavePlayer(Int id, Actor npc)
    {The venture is over: whoever it made a follower goes their own way again, through the same system.}
    If npc == None || StorageUtil.GetIntValue(npc, "Intel_VentureFollower", 0) != id
        Return
    EndIf
    String how = StorageUtil.GetStringValue(npc, "Intel_VentureFollowerHow", "")
    StorageUtil.UnsetIntValue(npc, "Intel_VentureFollower")
    StorageUtil.UnsetStringValue(npc, "Intel_VentureFollowerHow")
    IntelEngine_Core c = Core()
    If how == "IntelEngine"
        IntelEngine_Threads t = Threads()
        If t != None
            t.Follow(npc, false)
        EndIf
    ElseIf !npc.IsDead()
        IntelEngine.QuestFollower(npc, false)
    EndIf
    IntelEngine.LivingWorldMarkGreeted(npc)
    WalkOn(npc, c)
    c.DebugMsg("Quests: " + npc.GetDisplayName() + " goes their own way after venture " + id)
EndFunction

Function WalkOn(Actor npc, IntelEngine_Core c)
    {Dismissed in sight of the player: they walk home at an ordinary pace (the user, 2026-11-18: walking normally,
    not running, which a far-off home sandbox can make them do). Core's walk-home bookkeeping takes the walk off again
    once they are home, out of sight, followed again or given a task.}
    If npc == None || npc.IsDead() || !npc.Is3DLoaded() || c == None
        Return
    EndIf
    ; The dismissal is carried out by its own system a moment later: until then they still count as following.
    Int waited = 0
    While c.IsFollowingPlayer(npc) && waited < 10
        Utility.Wait(0.5)
        waited += 1
    EndWhile
    If c.IsFollowingPlayer(npc) || c.FindSlotByAgent(npc) >= 0 || c.WaitsWithoutSlot(npc)
        c.DebugMsg("Quests: " + npc.GetDisplayName() + " is not walked home: still following (" + c.IsFollowingPlayer(npc) + ") or on a task")
        Return
    EndIf
    ObjectReference home = HomeOf(npc)
    If home == None
        c.DebugMsg("Quests: " + npc.GetDisplayName() + " has no home to walk to")
        Return
    EndIf
    ActorUtil.RemovePackageOverride(npc, c.TravelPackage_Jog)
    ActorUtil.RemovePackageOverride(npc, c.TravelPackage_Run)
    PO3_SKSEFunctions.SetLinkedRef(npc, home, c.IntelEngine_TravelTarget)
    c.WalkHomeSoon(npc)
    c.DebugMsg("Quests: " + npc.GetDisplayName() + " walks home to " + home.GetFormID() + " (" + (npc.GetDistance(home) as Int) + " units)")
EndFunction

ObjectReference Function HomeOf(Actor npc)
    {Where they live: the home the player gave them, else their own, else where their mod put them.}
    ObjectReference home = IntelEngine_Speech.GivenHome(npc)
    If home == None
        home = IntelEngine.ResolveAnyDestination(npc, "home")
    EndIf
    If home == None
        home = IntelEngine.GetEditorLocationRef(npc)
    EndIf
    Return home
EndFunction

Event OnLeftBehind(String eventName, String strArg, Float numArg, Form akWho)
    {The user, 2026-12-12: "if their house isn't set specifically to my house, they should walk to their own home".
    Somebody who stops following in the player's own house stayed there for good (Heidi, Tundra Homestead: her own
    packages keep her where she stands, and nothing sent her home). The DLL says so the moment the living world sees
    them left behind: not after an errand, and not when they were told to wait.}
    Actor npc = akWho as Actor
    IntelEngine_Core c = Core()
    Actor player = Game.GetPlayer()
    If npc == None || c == None || npc.IsDead() || !npc.Is3DLoaded() || !IntelEngine.IsPlayerInOwnHome()
        Return
    EndIf
    Cell house = player.GetParentCell()
    If house == None || npc.GetParentCell() != house
        Return
    EndIf
    ObjectReference home = HomeOf(npc)
    Int homeCell = IntelEngine.GetLastResolvedHomeCellId()   ; (0 when the home was not looked up by its house)
    If home == None || home.GetParentCell() == house || (homeCell != 0 && homeCell == house.GetFormID())
        c.DebugMsg("Left behind: " + npc.GetDisplayName() + " stays: this house is their home, or they have none")
        Return
    EndIf
    ; Not the very moment they said it, and never in the middle of a talk.
    Utility.Wait(8.0)
    Float waited = 0.0
    While waited < 600.0 && npc.Is3DLoaded() && InTalk(npc, c)
        Utility.Wait(5.0)
        waited += 5.0
    EndWhile
    If npc.IsDead() || c.IsFollowingPlayer(npc) || c.FindSlotByAgent(npc) >= 0 || c.TakenOverElsewhere(npc) || c.InAPrivateScene(npc) \
        || StorageUtil.GetIntValue(npc, "Intel_Outing", 0) != 0 || StorageUtil.FormListFind(c, "Intel_WalkHomeActors", npc) >= 0
        Return   ; with the player again, on a task, held by a visit, called to a scene, or walking home already
    EndIf
    If !npc.Is3DLoaded()
        ; Nobody is watching any more: they are home (as a walk home ends out of sight, Core.CheckWalkHomeActors).
        ObjectReference given = IntelEngine_Speech.GivenHome(npc)
        If given == None && c.InPlayersRoom(IntelEngine.GetEditorLocationRef(npc))
            given = IntelEngine.GetEditorLocationRef(npc)       ; (the player has come there meanwhile: in at the door)
        EndIf
        If given != None
            c.SetDownAtHome(npc, given)
        Else
            npc.MoveToMyEditorLocation()
        EndIf
        IntelEngine_Speech.HomeReached(npc)
        Return
    EndIf
    If npc.GetParentCell() != house
        Return   ; they have left the house by themselves
    EndIf
    c.DebugMsg("Left behind: " + npc.GetDisplayName() + " stopped following in the player's house and walks home")
    WalkOn(npc, c)
EndEvent

String Function CompanionNarration(Int id, Actor companion)
    {What drives the companion to speak when the two stop. Prior contact may be on record.
    How the companion reacts is theirs to decide.}
    If IntelEngine.NPCKnowsPlayer(companion)
        Return IntelEngine.QuestText(id, "companionnarration")
    EndIf
    Return IntelEngine.QuestText(id, "companionstranger")
EndFunction

Function WaitForSilence(Actor npc, Float most, Float quiet = 2.5)
    {Until they have said everything: quiet for this long (two and a half seconds unless told). A reply comes in
    several lines and between two of them nobody is talking, so "not talking now" let a popup cut Jenassa off and
    Lob never had his say (2026-11-18). At most this long.}
    Float waited = 0.0
    While waited < most && npc != None && npc.Is3DLoaded()
        Float since = IntelEngine.GetSecondsSinceNPCSpoke(npc)
        If !Speaking(npc) && (since < 0.0 || since >= quiet)
            Return
        EndIf
        Utility.Wait(0.5)
        waited += 0.5
    EndWhile
EndFunction

Function WaitForTheirSay(Actor npc, Float most, Float quiet = 2.5)
    {After they were given something to say: until their reply has begun (within this long) and ended. Ended means
    not talking for the whole quiet time, as seen here: a reply often opens with a narrated gesture ("*Ugor eyes the
    iron armor*"), then nothing for two seconds while the first spoken line is made, and the popup came in that gap
    and cut Ugor off (2026-11-18).}
    Float waited = 0.0
    While waited < most && npc != None && npc.Is3DLoaded()
        Float since = IntelEngine.GetSecondsSinceNPCSpoke(npc)
        If Speaking(npc) || (since >= 0.0 && since <= waited + 0.5)
            ; Begun: as long as it takes to end (a reply of several lines runs half a minute), never forever.
            WaitForQuiet(npc, 45.0, quiet)
            Return
        EndIf
        Utility.Wait(0.5)
        waited += 0.5
    EndWhile
EndFunction

Function WaitForTheirSayFrom(Actor npc, Float askedAt, Float most, Float quiet = 2.5)
    {After they were given something to say at askedAt (real seconds; it may be a while ago: a visitor is asked for
    their line while still walking up): until that reply has begun and ended. WaitForTheirSay looks for a reply
    that begins after the wait itself began, and would sit out its whole time when the line was already said.}
    Float waited = 0.0
    While waited < most && npc != None && npc.Is3DLoaded()
        Float since = IntelEngine.GetSecondsSinceNPCSpoke(npc)
        Float age = Utility.GetCurrentRealTime() - askedAt
        If Speaking(npc) || (since >= 0.0 && since <= age + 0.5)
            WaitForQuiet(npc, 45.0, quiet)
            Return
        EndIf
        Utility.Wait(0.5)
        waited += 0.5
    EndWhile
EndFunction

Float Function WordAheadOf(Actor npc)
    {When this visitor's line was asked for on their way to the player (real seconds), -1 when it was asked for at
    the arrival as usual.}
    Float ahead = StorageUtil.GetFloatValue(npc, "Intel_WordAheadAt", -1.0)
    Float now = Utility.GetCurrentRealTime()
    If ahead < 0.0 || ahead > now || now - ahead > 90.0
        Return -1.0
    EndIf
    Return ahead
EndFunction

Bool Function HeardSince(Actor npc, Float askedAt)
    {Whether a line of theirs was heard to its end since this real second. Asked for is not said: SkyrimNet lets go of a line that
    has not had the floor in time, and a scene, a fight or a door ends the rest. What nobody voiced was not asked: it is neither
    remembered as offered nor as left open or turned down. Looked at after the wait and again after the window, and kept: a load
    in between starts the clocks anew.}
    If npc == None
        Return false
    EndIf
    Float since = IntelEngine.GetSecondsSinceNPCSpoke(npc)
    Return since >= 0.0 && since <= Utility.GetCurrentRealTime() - askedAt
EndFunction

Float Function ReplySince(Actor npc)
    {From which real second on a line of theirs counts as the reply an action came with (HeardSince). SkyrimNet runs an action with the
    reply's text, or once its line is heard; when choosing the action took longer than a short line, right after it. That line counts:
    the last one heard is theirs, a moment ago, nothing of theirs is still to come, and the player has said nothing since.}
    Float now = Utility.GetCurrentRealTime()
    Float since = IntelEngine.GetSecondsSinceNPCSpoke(npc)
    If npc == None || Speaking(npc) || since < 0.0 || since > 15.0
        Return now
    EndIf
    Float answered = IntelEngine.GetSecondsSincePlayerSpoke()
    If answered >= 0.0 && answered < since
        Return now
    EndIf
    Return now - since - 0.5
EndFunction

Bool Function Speaking(Actor npc)
    {A line of theirs is being said or is on its way: SkyrimNet's own account (queued, being voiced, audible). Not the
    engine's lip-sync test: it missed lines SkyrimNet plays through its own sound player (the popup came in the middle
    of Ugor's first line) and counted the game's own idle chatter (Jenassa's hireling lines kept the popup waiting
    twelve seconds), 2026-11-18.}
    Return IntelEngine.IsNPCSpeechPending(npc)
EndFunction

Function WaitForQuiet(Actor npc, Float most, Float quiet)
    {Until they have not been talking for this long, counted while watching (not from when they last spoke, which a
    narrated gesture does not set). At most this long.}
    Float waited = 0.0
    Float still = 0.0
    While waited < most && still < quiet && npc != None && npc.Is3DLoaded()
        Float since = IntelEngine.GetSecondsSinceNPCSpoke(npc)
        If Speaking(npc) || (since >= 0.0 && since < 0.5)
            still = 0.0
        Else
            still += 0.5
        EndIf
        Utility.Wait(0.5)
        waited += 0.5
    EndWhile
EndFunction

; Test help: the player goes somewhere by the game's own pathfinding, as an NPC would (along roads, around rocks and
; trees), so a test sees what a player on the road sees instead of being teleported into a rock face (the user,
; 2026-11-19). Never used in play.

ObjectReference DebugWalkGoal
ObjectReference DebugWalkMark
Float DebugWalkSpeed
Int DebugWalkTurn

Function DebugWalkTo(ObjectReference to, Bool run = true)
    {The player walks (or jogs) to this reference; DebugWalkStop gives the controls back before they arrive.}
    If to == None
        Return
    EndIf
    DebugWalkGoal = to
    DebugWalkSpeed = 0.5
    If run
        DebugWalkSpeed = 1.0
    EndIf
    ; On its own thread: the walk takes as long as the way is.
    RegisterForModEvent("IntelEngine_DebugWalk", "OnDebugWalk")
    SendModEvent("IntelEngine_DebugWalk")
EndFunction

Function DebugWalkToXY(Float x, Float y, Bool run = true)
    {To a point of the worldspace the player is in, within the loaded ground (farther off: give a reference).}
    Actor player = Game.GetPlayer()
    If DebugWalkMark == None
        DebugWalkMark = player.PlaceAtMe(Game.GetFormFromFile(0x0000003B, "Skyrim.esm"), 1, true, false)
    EndIf
    DebugWalkMark.MoveTo(player, x - player.GetPositionX(), y - player.GetPositionY(), 0.0)
    PO3_SKSEFunctions.MoveToNearestNavmeshLocation(DebugWalkMark)
    DebugWalkTo(DebugWalkMark, run)
EndFunction

Event OnDebugWalk(String eventName, String strArg, Float numArg, Form sender)
    Actor player = Game.GetPlayer()
    DebugWalkTurn += 1
    Int mine = DebugWalkTurn
    Game.SetPlayerAIDriven(true)
    ; One call of the game's pathing ends after a couple of minutes on a long way: on again from where it stopped,
    ; until the goal is near, nothing more is gained, or DebugWalkStop.
    Bool going = true
    While going && DebugWalkTurn == mine
        Float x0 = player.GetPositionX()
        Float y0 = player.GetPositionY()
        player.PathToReference(DebugWalkGoal, DebugWalkSpeed)
        Float dx = player.GetPositionX() - x0
        Float dy = player.GetPositionY() - y0
        Bool near = DebugWalkGoal.Is3DLoaded() && player.GetDistance(DebugWalkGoal) < 300.0
        going = !near && Math.Sqrt(dx * dx + dy * dy) > 200.0
    EndWhile
    If DebugWalkTurn == mine
        Game.SetPlayerAIDriven(false)
        If DebugWalkGoal.Is3DLoaded()
            Core().DebugMsg("Quests: the test walk ended " + (player.GetDistance(DebugWalkGoal) as Int) + " units from its goal")
        Else
            Core().DebugMsg("Quests: the test walk ended; its goal is not in the loaded ground")
        EndIf
    EndIf
EndEvent

Function DebugWalkStop()
    DebugWalkTurn += 1
    Game.SetPlayerAIDriven(false)
EndFunction

Int Function DebugVenture(Actor ally, Int companionMode = 0)
    {Test hook: plans a venture for this former follower and puts them ahead of the player; the id, 0 when none fits.
    companionMode: 0 by chance, 1 a follower type the player never travelled with, 2 another former follower, 3 alone.}
    IntelEngine.QuestDebugForceCompanion(companionMode)
    Int id = IntelEngine.QuestPlanVenture(ally)
    IntelEngine.QuestDebugForceCompanion(0)
    If id > 0 && !PlaceVenture(id)
        PendingVenture = id
    EndIf
    Return id
EndFunction

Function DebugDismiss()
    {Test hook: the open venture's people are let go as at its end (the quest itself stays open; reload after).}
    Int[] ids = IntelEngine.QuestOpenIds()
    Int i = 0
    While i < ids.Length
        If IntelEngine.QuestField(ids[i], "template") == TPL_VENTURE
            EndVenture(ids[i])
        EndIf
        i += 1
    EndWhile
EndFunction

Function DebugStopCasualFollow(Actor npc)
    {Test hook: ends a SeverActions casual follow (the one the test save carries on Olava the Feeble).}
    Core().DebugMsg("Quests: casual follow of " + npc.GetDisplayName() + " ended: " + IntelEngine.StopCasualFollow(npc))
EndFunction

Function DebugAdventure(Actor npc)
    {Test hook: the former follower's next life step is an adventure at the nearest dungeon out of the player's sight.}
    Core().DebugMsg("Quests: test: " + npc.GetDisplayName() + " sent adventuring at '" + IntelEngine.LivingWorldDebugAdventure(npc) + "'")
EndFunction

Function DebugMeetHere(Actor ally)
    {Test hook: as if the lives' greeting at their dungeon had just happened.}
    MeetHere(ally)
EndFunction

Function DebugOuting(Actor npc, String kind)
    {Test hook (4.3): somebody beside the player asks them along now, as a visitor who missed them does: a drink or a meal where
    the player is, the market of the town the player is in, a walk or a hunt (no place). The log says "Outing:" at each step.}
    Location place = None
    If kind != "walk" && kind != "hunt"
        place = Game.GetPlayer().GetCurrentLocation()
    EndIf
    While kind == "market" && place != None && !place.HasKeywordString("LocTypeCity") && !place.HasKeywordString("LocTypeTown")
        place = PO3_SKSEFunctions.GetParentLocation(place)
    EndWhile
    String outing = kind
    If place != None
        outing += "|" + place.GetName() + "|" + place.GetFormID()
    EndIf
    Int offer = ModEvent.Create("IntelEngine_OutingOffer")
    If offer
        ModEvent.PushForm(offer, npc)
        ModEvent.PushString(offer, outing)
        ModEvent.Send(offer)
    EndIf
EndFunction

Bool Function DebugMeeting(Actor npc)
    {Test hook (4.3): this person meets the player where the player is now, in ten minutes of the game (half a minute), as
    after a letter of theirs or a talk. The log has it from "Scheduled:" to "meeting complete". A next word (Travel.MeetingWord)
    is for somebody close to the player: IntelEngine_Arcs.DebugHeart(npc, 1, 1) makes them so.}
    Actor player = Game.GetPlayer()
    String place = ""
    If player.IsInInterior()
        place = player.GetParentCell().GetName()
    ElseIf player.GetCurrentLocation() != None
        place = player.GetCurrentLocation().GetName()
    EndIf
    Return Core().Schedule.ScheduleMeeting(npc, place, "in 10 minutes")
EndFunction

Event OnGiverArrived(Form giverForm, Int id)
    {The giver reached the player and was told to speak (StoryEngine, seek_player arrival). Once their first line is
    said, the player chooses in the offer popup, as with IntelEngine's quest offers before.}
    Actor giver = giverForm as Actor
    Actor player = Game.GetPlayer()
    If giver == None || id <= 0 || IntelEngine.QuestField(id, "phase") != PHASE_PLANNED
        Return
    EndIf
    ; Let them have their say first: the popup never cuts a line off. (Asked for on their way, it may be half said.)
    Float ahead = WordAheadOf(giver)
    Float asked = ahead
    If ahead >= 0.0
        WaitForTheirSayFrom(giver, ahead, 30.0)
    Else
        asked = Utility.GetCurrentRealTime()
        Utility.Wait(2.0)
        WaitForTheirSay(giver, 30.0)
    EndIf
    If IntelEngine.QuestField(id, "phase") != PHASE_PLANNED || giver.IsDead() || giver.IsInCombat()
        Return
    EndIf
    If IntelEngine.QuestField(id, "template") == TPL_VENTURE
        Return
    EndIf
    Bool heard = HeardSince(giver, asked)
    String prompt = IntelEngine.QuestText(id, "prompt")
    String choice = Core().ShowChoice(giver.GetDisplayName(), "Quest offer", prompt, "I'll do it", "Not now", "", 0.0, giver)
    If IntelEngine.QuestField(id, "phase") != PHASE_PLANNED
        Return
    EndIf
    heard = heard || HeardSince(giver, asked)
    If choice == "TIMED_OUT"
        ; No answer is no refusal: the offer stays as it is and lapses by itself if it is never taken up.
        ; A timed-out window does not prove the giver actually spoke: a line of theirs since they were given the
        ; request to say does. Without the note their own prompt goes on that they are about to ask, and they ask again
        ; in every talk until the offer lapses.
        If heard
            Core().InjectFact(giver, "asked " + player.GetDisplayName() + " for help, and it was left open")
        EndIf
        Core().DebugMsg("Quests: #" + id + " the offer had no answer; it stays open")
        Return
    EndIf
    If choice == "I'll do it"
        ; A full journal or a giver who became unavailable cannot turn a yes into a refusal.
        If !IntelEngine.QuestAccept(id)
            ; Unlike an invitation on the road, this offer cannot be accepted again by talking.
            ; Release the giver silently, unless the quest changed during the call.
            If IntelEngine.QuestField(id, "phase") == PHASE_PLANNED && IntelEngine.QuestEndPlanned(id, ENDING_LAPSED)
                Core().NotifyPlayer(giver.GetDisplayName() + ": " + IntelEngine.L("Quest offer") + " failed.")
            EndIf
            Return
        EndIf
        Core().SendTaskNarration(giver, "was told that " + player.GetDisplayName() + " will do it", player)
        Open(id)
    ElseIf choice == "Not now" && !heard
        IntelEngine.QuestEndPlanned(id, ENDING_LAPSED)      ; (a no to a request nobody heard: over, and nothing to remember)
    ElseIf choice == "Not now" && IntelEngine.QuestDecline(id)
        Core().SendTaskNarration(giver, "hears that " + player.GetDisplayName() + " is passing on this request for now", player)
    EndIf
EndEvent

IntelEngine_Threads Function Threads()
    Return Quest.GetQuest("IntelEngine_Threads") as IntelEngine_Threads
EndFunction

Function BeginVenture(Int id)
    {At the place together: they keep following the player inside until it ends. Anyone not following by now (an
    older save's venture, whose people led the way) is made a follower here.}
    IntelEngine_Core c = Core()
    Actor ally = IntelEngine.QuestForm(id, "ally") as Actor
    Actor companion = IntelEngine.QuestForm(id, "companion") as Actor
    If ally != None && StorageUtil.GetIntValue(ally, "Intel_VentureFollower", 0) != id
        JoinPlayer(id, ally, c)
    EndIf
    If companion != None && StorageUtil.GetIntValue(companion, "Intel_VentureFollower", 0) != id
        JoinPlayer(id, companion, c)
    EndIf
EndFunction

Function EndVenture(Int id)
    Actor ally = IntelEngine.QuestForm(id, "ally") as Actor
    Actor companion = IntelEngine.QuestForm(id, "companion") as Actor
    Release(ally, Core())
    Release(companion, Core())
    LeavePlayer(id, ally)
    LeavePlayer(id, companion)
EndFunction

Int Function DebugOffer(Actor giver)
    {Test hook (in-game tests): plans a quest for this giver as the director would and sends them to offer it; the id,
    0 when none fits or they cannot come.}
    Int id = IntelEngine.QuestPlanFor(giver)
    If id <= 0
        Return 0
    EndIf
    IntelEngine_Core c = Core()
    If c == None || c.StoryEngine == None || !c.StoryEngine.DispatchQuestOffer(giver, id)
        IntelEngine.QuestEndPlanned(id, ENDING_LAPSED)
        Return 0
    EndIf
    Return id
EndFunction

; ----------------------------------------------------------------------------------------------- the journal

Function Open(Int id)
    {Taken on: the journal quest of its slot starts with its title (set by the DLL), its first log entry, the first
    objective; what the truth needs at the place is placed now (the foe and the stamped item at the boss room; the
    gang once the cell is loaded).}
    Int slot = IntelEngine.QuestField(id, "slot")
    Quest jq = JournalQuest(slot)
    If jq == None
        Core().DebugMsg("Quests: no journal quest for slot " + slot)
        Return
    EndIf
    If jq.IsRunning()
        jq.Stop()
    EndIf
    jq.Reset()
    DropNameHolder(slot)
    If !jq.Start()
        Core().DebugMsg("Quests: journal quest " + slot + " did not start")
    EndIf
    IntelEngine.QuestApplyTitles()
    Actor giver = IntelEngine.QuestForm(id, "giver") as Actor
    Actor ally = IntelEngine.QuestForm(id, "ally") as Actor
    Actor companion = IntelEngine.QuestForm(id, "companion") as Actor
    Location place = IntelEngine.QuestForm(id, "place") as Location
    Force(jq, ALIAS_GIVER, giver)
    Force(jq, ALIAS_ALLY, ally)
    Force(jq, ALIAS_COMPANION, companion)
    LocationAlias placeAlias = jq.GetAlias(ALIAS_PLACE) as LocationAlias
    If placeAlias != None && place != None
        placeAlias.ForceLocationTo(place)
    EndIf
    Form item = IntelEngine.QuestForm(id, "item")
    If item != None
        ObjectReference holder = Game.GetPlayer().PlaceAtMe(item, 1, false, true)
        If holder != None
            holder.SetPosition(holder.GetPositionX(), holder.GetPositionY(), holder.GetPositionZ() - 10000.0)
            holder.SetDisplayName(IntelEngine.QuestText(id, "stamp"), true)
            NameHolders[slot] = holder
            Force(jq, ALIAS_ITEM, holder)
        EndIf
    EndIf
    Place(id, jq)
    jq.SetStage(IntelEngine.QuestField(id, "openstage"))
    ShowStep(id, jq)
    jq.SetActive(true)
EndFunction

Function Force(Quest jq, Int aliasIndex, ObjectReference ref)
    ReferenceAlias a = jq.GetAlias(aliasIndex) as ReferenceAlias
    If a == None
        Return
    EndIf
    If ref != None
        a.ForceRefTo(ref)
    Else
        a.Clear()
    EndIf
EndFunction

Function DropNameHolder(Int slot)
    If NameHolders.Length == SLOTS && NameHolders[slot] != None
        ObjectReference holder = NameHolders[slot]
        ; Only a hidden holder: a stale handle may name something else by now (the game reuses deleted references' ids).
        If holder.IsDisabled() && (holder as Actor) == None
            holder.Delete()
        EndIf
        NameHolders[slot] = None
    EndIf
EndFunction

Function ShowStep(Int id, Quest jq)
    {The objective of the step the player is on, its marker on what the step is about.}
    Int objective = IntelEngine.QuestField(id, "objective")
    If objective < 0
        Return
    EndIf
    Force(jq, ALIAS_MARKER, IntelEngine.QuestForm(id, "marker") as ObjectReference)
    jq.SetObjectiveDisplayed(objective, true, true)
EndFunction

; ----------------------------------------------------------------------------------------------- the world

Function Place(Int id, Quest jq)
    {What the truth needs at the place. The foe (the thief, alive or dead, or the brigand) is placed at the boss room
    when the quest is taken on; the cell need not be loaded. The stamped item and the gang come when the cell is, and a
    thief who lies dead there dies then (an actor in an unloaded cell does not die properly).}
    Int tmpl = IntelEngine.QuestField(id, "template")
    ObjectReference anchor = IntelEngine.QuestForm(id, "anchor") as ObjectReference
    If anchor == None
        Return
    EndIf
    Int placed = IntelEngine.QuestField(id, "placed")
    Bool crypt = IntelEngine.QuestField(id, "crypt") == 1
    Bool thiefDead = IntelEngine.QuestField(id, "truth") == TRUTH_THIEF_DEAD
    ; The thief is one of the road's thieves; a brigand where the dead walk is one of the dead.
    String foeKind = "bandit"
    If tmpl != TPL_KEEPSAKE && crypt
        foeKind = "draugr"
    EndIf
    ; What lives at the place: the dead in a crypt, else the thief's own kind.
    String gangKind = "bandit"
    If crypt
        gangKind = "draugr"
    EndIf
    Actor foe = IntelEngine.QuestForm(id, "foe") as Actor
    If Math.LogicalAnd(placed, PLACED_FOE) == 0
        foe = IntelEngine.SpawnQuestBoss(anchor, foeKind)
        ; A brigand the giver already named is a man or a woman as the name says: the spawn is matched to it.
        If tmpl == TPL_BOUNTY
            Int wanted = IntelEngine.QuestField(id, "foefemale")
            Int tries = 0
            IntelEngine_Core c = Core()
            While foe != None && tries < 6 && foe.GetLeveledActorBase().GetSex() != wanted
                If c.PlayerCanSee(foe)
                    ; Made where the player is looking (the place is in the game and in view): kept as made, never
                    ; taken away in front of the player.
                    tries = 6
                Else
                    ; The one who does not fit goes through Core: at once when the game does not hold their body (the
                    ; place is not loaded, or the body has not come in yet), else, not shown, out of the loaded ground
                    ; and taken away there (Core.StepOut). Deleted on the spot before, whether or not their body was in
                    ; the game; left to stand, a second foe of the place would have waited there, armed.
                    If foe.Is3DLoaded()
                        foe.SetAlpha(0.0, false)
                    EndIf
                    c.StepOut(foe)
                    foe = IntelEngine.SpawnQuestBoss(anchor, foeKind)
                    tries += 1
                EndIf
            EndWhile
        EndIf
        If foe == None
            Core().DebugMsg("Quests: #" + id + " could not place the foe at " + IntelEngine.QuestText(id, "place"))
            Return
        EndIf
        String name = IntelEngine.QuestSetFoe(id, foe)
        IntelEngine_Speech.CallThem(foe, name)
        IntelEngine.QuestSetPlaced(id, PLACED_FOE)
        placed = Math.LogicalOr(placed, PLACED_FOE)
        If jq != None
            Force(jq, ALIAS_FOE, foe)
        EndIf
        Core().DebugMsg("Quests: #" + id + " " + name + " placed at " + IntelEngine.QuestText(id, "place"))
    EndIf
    If !anchor.Is3DLoaded()
        Return
    EndIf
    ; The stamped item goes on the thief once the place is loaded: made at an unloaded boss room it never reached
    ; their pockets (2026-11-18). Made where they stand, out of sight (disabled), and put straight into their inventory.
    If tmpl == TPL_KEEPSAKE && foe != None && Math.LogicalAnd(placed, PLACED_ITEM) == 0
        Form item = IntelEngine.QuestForm(id, "item")
        If item != None
            ObjectReference stamped = foe.PlaceAtMe(item, 1, false, true)
            If stamped != None
                stamped.SetDisplayName(IntelEngine.QuestText(id, "stamp"), true)
                foe.AddItem(stamped, 1, true)
                Core().DebugMsg("Quests: #" + id + " " + IntelEngine.QuestText(id, "stamp") + " is on " + foe.GetDisplayName())
            EndIf
        EndIf
        IntelEngine.QuestSetPlaced(id, PLACED_ITEM)
    EndIf
    If Math.LogicalAnd(placed, PLACED_GANG) == 0
        Actor[] gang = IntelEngine.SpawnQuestEnemies(anchor, gangKind)
        IntelEngine.QuestSetPlaced(id, PLACED_GANG)
        Core().DebugMsg("Quests: #" + id + " " + gang.Length + " " + gangKind + " at " + IntelEngine.QuestText(id, "place"))
    EndIf
    If thiefDead && foe != None && Math.LogicalAnd(placed, PLACED_KILLED) == 0 && foe.Is3DLoaded()
        foe.KillSilent()
        IntelEngine.QuestSetPlaced(id, PLACED_KILLED)
        Core().DebugMsg("Quests: #" + id + " the thief lies dead at " + IntelEngine.QuestText(id, "place"))
    EndIf
EndFunction

; ----------------------------------------------------------------------------------------------- watching

Event OnUpdate()
    WatchAlong()   ; (whatever is switched on or off: a child who came along is taken home)
    LateThanks()
    If Enabled()
        Watch()
    ElseIf StorageUtil.FormListCount(self, "Intel_OutingFollows") > 0
        CheckOutingFollows(true)
    EndIf
    RegisterForSingleUpdate(WATCH_SECONDS)
EndEvent

Function LateThanks()
    {4.3: what somebody sent the player as thanks with a companion whose errand was broken off on the way back. It comes
    all the same, by another hand.}
    Int ticket = IntelEngine_Speech.StrandedThanks()
    If ticket <= 0
        Return
    EndIf
    IntelEngine_Arcs stories = Quest.GetQuest("IntelEngine_ArcKeeper") as IntelEngine_Arcs
    If stories != None
        Actor from = IntelEngine_Speech.ErrandOwner(ticket)
        Int along = IntelEngine_Speech.ErrandThanks(None, ticket)
        stories.ThankWith(along / 100, along % 100, from, "Errands: #" + ticket, None, true)
    EndIf
EndFunction

Function Watch()
    RecordTrail()
    WatchRoad()
    WatchOutings()
    ; (A time saved in a longer session lies ahead of this one's clock, which starts over at each launch: tried now.)
    If PendingVenture > 0 && (Utility.GetCurrentRealTime() - PendingTriedAt >= 20.0 || PendingTriedAt > Utility.GetCurrentRealTime())
        PendingTriedAt = Utility.GetCurrentRealTime()
        If IntelEngine.QuestField(PendingVenture, "phase") != PHASE_PLANNED || PlaceVenture(PendingVenture)
            PendingVenture = 0
        EndIf
    EndIf
    Int[] lapsed = IntelEngine.QuestLapse()
    Int i = 0
    While i < lapsed.Length
        Actor giver = IntelEngine.QuestForm(lapsed[i], "giver") as Actor
        If giver != None
            StorageUtil.UnsetIntValue(giver, "Intel_QuestOffer")
        EndIf
        i += 1
    EndWhile
    Int[] ids = IntelEngine.QuestOpenIds()
    i = 0
    While i < ids.Length
        WatchOne(ids[i])
        i += 1
    EndWhile
EndFunction

Function WatchOne(Int id)
    Quest jq = JournalQuest(IntelEngine.QuestField(id, "slot"))
    Place(id, jq)
    Int r = IntelEngine.QuestAdvance(id)
    If r != 0
        Settle(id, r, jq)
    ElseIf IntelEngine.QuestMayHandOver(id)
        OfferHandOver(id, jq)
    EndIf
EndFunction

Function Settle(Int id, Int r, Quest jq)
    {Steps done now: their objectives completed (those that were shown), the log of the furthest one; then the next
    step, or the ending.}
    If r == SIGNAL_MARKER
        ; Nothing was done: what the step's marker stood on is no longer there (a body cleared away, someone gone
        ; from the game), and the DLL, which looks at it inside the look it makes anyway, names another. Set anew.
        If jq != None && IntelEngine.QuestField(id, "objective") >= 0
            ; The alias alone: the objective is on the screen already, and showing it anew would put the quest's
            ; name up again each time.
            Force(jq, ALIAS_MARKER, IntelEngine.QuestForm(id, "marker") as ObjectReference)
        EndIf
        Return
    EndIf
    Int done = Math.LogicalAnd(r, 255)
    Int ending = r / 256
    Int steps = IntelEngine.QuestField(id, "steps")
    Int furthest = -1
    Int i = 0
    While i < steps
        If Math.LogicalAnd(done, Math.LeftShift(1, i)) != 0
            furthest = i
            Int objective = IntelEngine.QuestField(id, "objective" + i)
            If jq != None && objective >= 0 && jq.IsObjectiveDisplayed(objective)
                jq.SetObjectiveCompleted(objective, true)
            EndIf
        EndIf
        i += 1
    EndWhile
    ; Only the step whose fact held writes its log: a step jumped over did not happen as written ("I have reached
    ; the place" when the thief was met on the road).
    If furthest >= 0 && jq != None
        Int logStage = IntelEngine.QuestField(id, "log" + furthest)
        If logStage > 0
            jq.SetStage(logStage)
        EndIf
    EndIf
    If ending > 0
        Ended(id, ending, jq)
    ElseIf jq != None
        ShowStep(id, jq)
    EndIf
EndFunction

Function OfferHandOver(Int id, Quest jq)
    {The stamped item is on the player, the giver is right here and just spoke: the player may hand it over. The
    engine moves the item itself; nothing said can.}
    Actor giver = IntelEngine.QuestForm(id, "giver") as Actor
    If giver == None
        Return
    EndIf
    WaitForSilence(giver, 15.0)
    String choice = Core().ShowChoice(giver.GetDisplayName(), "Hand over", "Give the " + IntelEngine.QuestText(id, "itembase") + " back to " + giver.GetDisplayName() + "?", "Hand it over", "Not yet", "", 0.0, giver)
    If choice != "Hand it over" || !IntelEngine.QuestHandOver(id)
        Return
    EndIf
    Int r = IntelEngine.QuestAdvance(id)
    If r != 0
        Settle(id, r, jq)
    EndIf
EndFunction

Function Ended(Int id, Int ending, Quest jq)
    {The ending's log entry completes or fails the journal quest; the reward is paid; the giver is told what happened
    so their words follow it (their memory and the deed in the hold are written by the DLL).}
    Actor player = Game.GetPlayer()
    Actor giver = IntelEngine.QuestForm(id, "giver") as Actor
    Int tmpl = IntelEngine.QuestField(id, "template")
    If tmpl == TPL_VENTURE
        EndVenture(id)
    EndIf
    If jq != None
        Int objective = IntelEngine.QuestField(id, "objective")
        If ending != ENDING_DONE && objective >= 0 && jq.IsObjectiveDisplayed(objective)
            jq.SetObjectiveFailed(objective, true)
        EndIf
        Int stage = IntelEngine.QuestField(id, "endstage")
        If stage > 0 && !jq.SetStage(stage) && stage % 100 == 96
            ; 4.3: the page for a foe who fell to somebody else is new in IntelEngine.esp. With an older one beside
            ; these scripts the journal still closes, on the page for a matter that came to nothing.
            jq.SetStage(stage - 4)
        EndIf
    EndIf
    If ending != ENDING_DONE || giver == None
        Return
    EndIf
    Int gold = IntelEngine.QuestField(id, "gold")
    ; 4.3: a companion may have brought it for the player. The owner was told the player had, and the gold was there at
    ; once, however far away. Now it goes back in the companion's pack and is handed over when they meet again; with the
    ; player there as well, they are paid as ever.
    String courier = IntelEngine.QuestText(id, "courier")
    Int kind = IntelEngine.QuestField(id, "reward")
    Int which = IntelEngine.QuestField(id, "rewardwhat")
    Actor purse = None
    Bool apart = false
    If courier != ""
        If kind > 0
            purse = IntelEngine_Speech.RewardCarrier(id, false, giver, gold, kind * 100 + which)
        Else
            purse = IntelEngine_Speech.RewardCarrier(id, false, giver, gold)
        EndIf
        ; (Nobody on the way back any more, and the player elsewhere: it is sent after them.)
        apart = purse == None && IntelEngine_Speech.PaidApart(id, false, giver)
    EndIf
    If purse != None && gold > 0
        Core().NotifyPlayer(giver.GetDisplayName() + " gave " + courier + " " + gold + " septims for you.")
        IntelEngine_Speech.RememberApart(purse, giver.GetDisplayName() + " gave " + courier + " the " + gold + " septims promised to " + player.GetDisplayName() + ", and " + courier + " took them along.")
    ElseIf gold > 0
        player.AddItem(Game.GetFormFromFile(0x0000000F, "Skyrim.esm"), gold, true)
        If apart
            Core().NotifyPlayer(giver.GetDisplayName() + " has sent you " + gold + " septims.")
        ElseIf tmpl == TPL_VENTURE
            Core().NotifyPlayer("Your share of the spoils: " + gold + " septims.")
        Else
            Core().NotifyPlayer(giver.GetDisplayName() + " gave you " + gold + " septims.")
        EndIf
    EndIf
    If purse != None || apart
        ; (They are not with the player: what they remember of it is written by the DLL.)
        Core().DebugMsg("Quests: #" + id + " " + courier + " handed it over, the player elsewhere; brought back: " + (purse != None) as String + ", " + gold + " septims")
    ElseIf tmpl == TPL_KEEPSAKE && courier != ""
        Core().SendTaskNarration(giver, "was handed back " + IntelEngine.QuestText(id, "stamp") + " by " + courier + ", whom " + player.GetDisplayName() + " had sent with it, and paid " + player.GetDisplayName() + " the " + gold + " septims promised", player)
    ElseIf tmpl == TPL_KEEPSAKE
        Core().SendTaskNarration(giver, "was handed back " + IntelEngine.QuestText(id, "stamp") + " by " + player.GetDisplayName() + ", and paid " + player.GetDisplayName() + " the " + gold + " septims promised", player)
    ElseIf tmpl == TPL_VENTURE
        Core().SendTaskNarration(giver, "shares out what was found in " + IntelEngine.QuestText(id, "place") + ", and the share of " + player.GetDisplayName() + " comes to " + gold + " gold", player)
    Else
        Core().SendTransientEvent(giver, player, giver.GetDisplayName() + " paid " + player.GetDisplayName() + " the " + gold + " septims promised.")
    EndIf
    ; As a story pays (4.1): a giver with a craft or a trade adds a lesson or goods to the gold (the DLL deals it from
    ; what they are; never for a venture, whose spoils are shared), and what was done teaches something.
    IntelEngine_Arcs stories = Quest.GetQuest("IntelEngine_ArcKeeper") as IntelEngine_Arcs
    If stories != None
        If purse == None   ; (from hand to hand; nobody is shown a craft from another town: that comes back with the companion)
            stories.ThankWith(kind, which, giver, "Quests: #" + id, None, apart)
        EndIf
        stories.LearnFrom(IntelEngine.QuestText(id, "xp"), "Quests: #" + id)
    EndIf
EndFunction

; ----------------------------------------------------------------------------------------------- something to do together

Int OutingLook = 0

String Function AnsweredAlready(Actor npc, String question, String first, String second, String third, Float beganAt)
    {4.3: the player has said something since they were asked (this real second), and the window is not up yet: that talk is
    read once for an answer, by the reader the window itself uses. The button it comes to, or "" when nothing was said,
    nothing was decided or nothing came back in ten seconds: then the window asks.}
    Float since = IntelEngine.GetSecondsSincePlayerSpoke()
    Float age = Utility.GetCurrentRealTime() - beganAt
    If npc == None || since < 0.0 || age < 0.0 || since >= age
        Return ""
    EndIf
    IntelEngine_Speech.ReadWindowAnswer(npc, question, first, second, third, age)
    Int spoken = IntelEngine_Speech.WindowAnswer(npc)
    Int looks = 0
    While spoken == -1 && looks < 20
        Utility.Wait(0.5)
        looks += 1
        spoken = IntelEngine_Speech.WindowAnswer(npc)
    EndWhile
    String answer = ""
    If spoken == 1
        answer = first
    ElseIf spoken == 2
        answer = second
    ElseIf spoken == 3
        answer = third
    EndIf
    If answer != ""
        Core().DebugMsg("Outing: the player answered " + npc.GetDisplayName() + " in talk: " + answer)
    EndIf
    Return answer
EndFunction

Event OnOutingOffer(Form akWho, String outing)
    {H3 (2026-12-08): somebody who missed the player, or came on their invitation, asked them to do something together
    (a drink, a meal, the market, a walk, a hunt). Once their say is over, the player answers in their own words.}
    Actor npc = akWho as Actor
    IntelEngine_Core c = Core()
    If npc == None || c == None || npc.IsDead() || StorageUtil.GetIntValue(npc, "Intel_Outing", 0) != 0
        Return
    EndIf
    String[] parts = StringUtil.Split(outing, "|")
    If parts.Length < 1 || parts[0] == ""
        Return
    EndIf
    String kind = parts[0]
    String place = ""
    Int placeId = 0
    If parts.Length > 1 && parts[1] != "-"
        place = parts[1]
    EndIf
    If parts.Length > 2
        placeId = parts[2] as Int
    EndIf
    Actor player = Game.GetPlayer()
    Float beganAt = Utility.GetCurrentRealTime()
    If parts.Length > 3 && parts[3] == "ahead"
        ; They said what they came to say while still walking up (StoryEngine.SayAhead), and this was not in it. The window used to come
        ; up with nobody having asked: once that line is over they are given it to say.
        Float ahead = WordAheadOf(npc)
        If ahead >= 0.0
            WaitForTheirSayFrom(npc, ahead, 30.0)
        EndIf
        If npc.IsDead() || npc.IsInCombat() || !npc.Is3DLoaded() || npc.GetDistance(player) > 1500.0 || player.IsInCombat() || c.StoryEngine == None
            Return
        EndIf
        beganAt = Utility.GetCurrentRealTime()
        c.SendTaskNarration(npc, "would like " + player.GetDisplayName() + " " + c.StoryEngine.OutingWanted(outing) + ", and is about to ask " + player.GetDisplayName() + " plainly", player)
        IntelEngine_Speech.NoteLineAsked(npc)
    EndIf
    Utility.Wait(2.0)
    WaitForTheirSay(npc, 30.0)
    If npc.IsDead() || npc.IsInCombat() || !npc.Is3DLoaded() || npc.GetDistance(player) > 1500.0 || player.IsInCombat()
        Return
    EndIf
    Bool heard = HeardSince(npc, beganAt)
    ; Resolve the place once for the offer. A free walk has no authored route.
    Location outingSite = None
    ObjectReference route = None
    If placeId != 0 && place != ""
        outingSite = Game.GetFormEx(placeId) as Location
        If outingSite && c.NPCTasks && c.FindSlotByAgent(npc) < 0 && c.FindFreeAgentSlot() >= 0 && !c.HeldByTheGame(npc) && !c.IsUnsuitableTaskAgent(npc)
            route = IntelEngine_API.OutingGoal(npc, outingSite, kind == "market")
        EndIf
    EndIf
    String question = OutingAsk(npc.GetDisplayName(), kind, place)
    ; (4.3: whatever the player answers once the window is up settles it there: ShowMagelightChoice. AnsweredAlready is what
    ; they said to the invitation before it came up.)
    String choice
    If route
        question += " " + IntelEngine.L("Who should lead?")
        choice = AnsweredAlready(npc, question, "I'll lead", "Auto-follow", "Not this time", beganAt)
        If choice == ""
            choice = c.ShowChoice(npc.GetDisplayName(), "Go together", question, "I'll lead", "Auto-follow", "Not this time", 0.0, npc)
        EndIf
    Else
        ; (4.3: at the table already, nobody leads anybody anywhere: "I'll lead" was the only yes to a meal in the room they stood in.)
        String yes = "I'll lead"
        If outingSite != None && player.GetCurrentLocation() == outingSite
            yes = "I'll come along"
        EndIf
        choice = AnsweredAlready(npc, question, yes, "Not this time", "", beganAt)
        If choice == ""
            choice = c.ShowChoice(npc.GetDisplayName(), "Go together", question, yes, "Not this time", "", 0.0, npc)
        EndIf
        If choice == yes
            choice = "I'll lead"   ; (one word for it below)
        EndIf
    EndIf
    Bool guided = route != None && choice == "Auto-follow"
    If !guided && choice != "I'll lead"
        ; (No answer is no word of the player's: nothing is put in their mouth. Nor is anything turned down that was not heard
        ; asked: beganAt, for what they said on their way here did not have the invitation in it.)
        If choice != "TIMED_OUT" && (heard || HeardSince(npc, beganAt))
            c.InjectFact(npc, player.GetDisplayName() + " could not come along this time; another day, perhaps.")
        EndIf
        c.DebugMsg("Outing: " + npc.GetDisplayName() + "'s " + kind + " was not taken up (" + choice + ")")
        Return
    EndIf
    ; The offer waits for dialogue. A task or a different venture may have taken over meanwhile.
    If npc.IsDead() || npc.IsDisabled() || c.FindSlotByAgent(npc) >= 0 || !Enabled() || StorageUtil.GetIntValue(npc, "Intel_Outing", 0) != 0 || StorageUtil.GetIntValue(npc, "Intel_VentureFollower", 0) != 0
        Return
    EndIf
    If npc.IsInCombat() || player.IsInCombat() || !npc.Is3DLoaded() || npc.GetDistance(player) > 1500.0
        Return
    EndIf
    Int guideSlot = -1
    If guided
        ; An answered prompt is consent for this route only. Never displace another job.
        If c.HeldByTheGame(npc) || c.IsUnsuitableTaskAgent(npc) || IntelEngine_API.OutingGoal(npc, outingSite, kind == "market") != route
            c.NotifyPlayer("The route is no longer available.")
            Return
        EndIf
        guideSlot = c.ClaimFreeAgentSlot()
        If guideSlot < 0
            c.NotifyPlayer("No guide slot is free right now.")
            Return
        EndIf
    EndIf
    ; An old visit must not put its idle or walk home over the new follow when the two leave the room.
    c.StoryEngine.ForgetLingerActor(npc)
    If c.FindSlotByAgent(npc) >= 0 || StorageUtil.GetIntValue(npc, "Intel_Outing", 0) != 0
        If guideSlot >= 0
            c.ReleaseSlotClaim(guideSlot)
        EndIf
        Return
    EndIf
    StorageUtil.SetStringValue(npc, "Intel_OutingKind", kind)
    StorageUtil.SetStringValue(npc, "Intel_OutingPlaceName", place)
    StorageUtil.SetIntValue(npc, "Intel_OutingPlace", placeId)
    StorageUtil.SetFloatValue(npc, "Intel_OutingSince", Utility.GetCurrentGameTime())
    StorageUtil.SetFloatValue(npc, "Intel_OutingThere", -1.0)
    StorageUtil.SetIntValue(npc, "Intel_OutingLost", 0)
    StorageUtil.SetIntValue(npc, "Intel_OutingSaid", 0)
    ; Where they agreed: a walk or a hunt takes its time from when the two have set out from here (WatchOutings).
    StorageUtil.SetIntValue(npc, "Intel_OutingOut", 0)
    StorageUtil.SetFormValue(npc, "Intel_OutingFromCell", player.GetParentCell())
    StorageUtil.SetFloatValue(npc, "Intel_OutingFromX", player.GetPositionX())
    StorageUtil.SetFloatValue(npc, "Intel_OutingFromY", player.GetPositionY())
    StorageUtil.SetIntValue(npc, "Intel_Outing", 1)
    If guided
        StorageUtil.SetIntValue(npc, "Intel_OutingGuide", guideSlot + 1)
    EndIf
    StorageUtil.FormListAdd(self, "Intel_Outings", npc, false)
    If guided
        c.NPCTasks.BeginPlaceLead(guideSlot, npc, place, 0, "Outing", route, 0, 3)
        If StorageUtil.GetIntValue(npc, "Intel_OutingGuide", 0) == guideSlot + 1 && c.SlotHolds(guideSlot, npc)
            c.InjectFact(npc, "You agreed to lead " + player.GetDisplayName() + " to " + place + " for your outing together.")
        EndIf
        Return
    ElseIf !StartOutingFollow(npc, c)
        TaskTakesOver(npc)
        Return
    EndIf
    c.InjectFact(npc, player.GetDisplayName() + " said yes: the two are going " + OutingGo(kind, place) + " together now.")
    c.DebugMsg("Outing: " + npc.GetDisplayName() + " and the player set out (" + kind + " " + place + ")")
EndEvent

String Function OutingAsk(String name, String kind, String place)
    {The window's sentence, whole for each kind so that every language pack has it as one sentence (translated here,
    IntelEngine.L): "Lydia asks you to come for a drink with them at the Bannered Mare."}
    If kind == "drink" && place != ""
        Return IntelEngine.L(name + " asks you to come for a drink with them at " + place + ".")
    ElseIf kind == "drink"
        Return IntelEngine.L(name + " asks you to come for a drink with them at the inn.")
    ElseIf kind == "meal" && place != ""
        Return IntelEngine.L(name + " asks you to share a meal with them at " + place + ".")
    ElseIf kind == "meal"
        Return IntelEngine.L(name + " asks you to share a meal with them at the inn.")
    ElseIf kind == "market" && place != ""
        Return IntelEngine.L(name + " asks you to go round the market in " + place + " with them.")
    ElseIf kind == "hunt"
        Return IntelEngine.L(name + " asks you to go hunting with them.")
    EndIf
    Return IntelEngine.L(name + " asks you to take a walk with them.")
EndFunction

String Function OutingGo(String kind, String place)
    If place == ""
        place = "the inn"
    EndIf
    If kind == "drink"
        Return "for a drink at " + place
    ElseIf kind == "meal"
        Return "to share a meal at " + place
    ElseIf kind == "market"
        Return "round the market in " + place
    ElseIf kind == "hunt"
        Return "hunting"
    EndIf
    Return "for a walk"
EndFunction

String Function OutingMemory(String kind, String place, String player)
    {What they remember of it, first person.}
    If kind == "drink"
        Return player + " and I had a drink together at " + place + "."
    ElseIf kind == "meal"
        Return player + " and I shared a meal at " + place + "."
    ElseIf kind == "market"
        Return player + " and I went round the market in " + place + " together."
    ElseIf kind == "hunt"
        Return player + " and I went hunting together."
    EndIf
    Return player + " and I took a long walk together."
EndFunction

; A SeverActions custom follower is tracked there, but their own mod controls recruitment. Simply registering
; them can be followed by an automatic dismissal when dialogue ends (Anja, 2026-12-16). For an outing only,
; borrow our existing follow package. No registration, faction edits, teammate flag, or dismissal on return.
Bool Function StartOutingFollow(Actor npc, IntelEngine_Core c)
    If c.FindSlotByAgent(npc) >= 0 || StorageUtil.GetIntValue(npc, "Intel_Outing", 0) == 0
        Return false
    EndIf
    If c.IsFollowingPlayer(npc) || SkyrimNetApi.HasPackage(npc, "FollowPlayer") == 1
        Return true   ; never take ownership of an existing companion
    EndIf
    Keyword customFollowerKW = None
    If Game.IsPluginInstalled("SeverActions.esp")
        customFollowerKW = Game.GetFormFromFile(0x13C78B, "SeverActions.esp") as Keyword
    EndIf
    If customFollowerKW == None || !npc.HasKeyword(customFollowerKW)
        JoinPlayer(OUTING_ID, npc, c)
        Return true
    EndIf
    Package followPackage = Game.GetFormFromFile(0x001836, "IntelEngine.esp") as Package
    If followPackage == None || OtherFollowOwner(npc, c) || npc.GetCurrentPackage() == followPackage
        Return false
    EndIf
    Release(npc, c)
    ; Write ownership before AddPackageOverride. The list survives a lost outing row, even for an unloaded NPC.
    StorageUtil.FormListAdd(self, "Intel_OutingFollows", npc, false)
    StorageUtil.SetFormValue(npc, "Intel_OutingPackage", followPackage)
    If c.FindSlotByAgent(npc) >= 0 || StorageUtil.GetIntValue(npc, "Intel_Outing", 0) == 0 || c.IsFollowingPlayer(npc) \
        || StorageUtil.FormListFind(self, "Intel_OutingFollows", npc) < 0 || StorageUtil.GetFormValue(npc, "Intel_OutingPackage") != followPackage
        StopOutingFollow(npc)
        Return false
    EndIf
    ActorUtil.AddPackageOverride(npc, followPackage, 100, 1)
    ; A simultaneous reset may already have removed the bookkeeping while the native call yielded.
    If StorageUtil.GetFormValue(npc, "Intel_OutingPackage") != followPackage
        If !OtherFollowOwner(npc, c)
            ActorUtil.RemovePackageOverride(npc, followPackage)
            npc.EvaluatePackage()
        EndIf
        Return false
    EndIf
    npc.EvaluatePackage()
    c.DebugMsg("Outing: temporary follow for " + npc.GetDisplayName())
    Return true
EndFunction

Bool Function OtherFollowOwner(Actor npc, IntelEngine_Core c)
    ; 0x1836 is also used for escorts, people who agree to come along in a story, and soldiers.
    If c != None && c.Battle && c.Battle.HoldsActor(npc)
        Return true
    EndIf
    Int id = IntelEngine.StorylineOpenIdFor(npc)
    If id > 0 && IntelEngine.StorylineField(id, "request") == 4   ; Threads.REQ_ESCORT
        Return true
    EndIf
    id = IntelEngine.StorylineAboutId(npc)
    Return id > 0 && IntelEngine.StorylineField(id, "comes") == 1
EndFunction

Bool Function StopOutingFollow(Actor npc)
    If npc == None
        Return false
    EndIf
    Package owned = StorageUtil.GetFormValue(npc, "Intel_OutingPackage") as Package
    If owned == None && StorageUtil.FormListFind(self, "Intel_OutingFollows", npc) < 0
        Return false
    EndIf
    Package followPackage = Game.GetFormFromFile(0x001836, "IntelEngine.esp") as Package
    If followPackage != None && !OtherFollowOwner(npc, Core())
        ; Remove by actor AND exact package even if another package is currently on top.
        Bool removed = ActorUtil.RemovePackageOverride(npc, followPackage)
        If !npc.IsDead() && !npc.IsDisabled()
            npc.EvaluatePackage()
            If !removed && npc.GetCurrentPackage() == followPackage
                ; Not found is normal when another system already removed it. If it is still running,
                ; retain the record for the next outing check, even after its outing row goes away.
                StorageUtil.FormListAdd(self, "Intel_OutingFollows", npc, false)
                Return true
            EndIf
        EndIf
    EndIf
    StorageUtil.UnsetFormValue(npc, "Intel_OutingPackage")
    StorageUtil.FormListRemove(self, "Intel_OutingFollows", npc, true)
    Return true
EndFunction

Function CheckOutingFollows(Bool cancel)
    ; Only actors lent a follow by an outing, never a scan of the loaded world.
    Int i = StorageUtil.FormListCount(self, "Intel_OutingFollows") - 1
    While i >= 0
        Actor npc = StorageUtil.FormListGet(self, "Intel_OutingFollows", i) as Actor
        If npc == None
            StorageUtil.FormListRemoveAt(self, "Intel_OutingFollows", i)
        ElseIf cancel || npc.IsDead() || npc.IsDisabled() || StorageUtil.GetIntValue(npc, "Intel_Outing", 0) == 0 \
            || StorageUtil.FormListFind(self, "Intel_Outings", npc) < 0 || StorageUtil.GetFormValue(npc, "Intel_OutingPackage") == None \
            || !StorageUtil.HasFloatValue(npc, "Intel_OutingSince") \
            || Core().FindSlotByAgent(npc) >= 0 || Core().IsFollowingPlayer(npc) || SkyrimNetApi.HasPackage(npc, "FollowPlayer") == 1 || OtherFollowOwner(npc, Core())
            TaskTakesOver(npc)
        EndIf
        i -= 1
    EndWhile
EndFunction

; The positive mark belongs to one guide slot. Only a real joint arrival
; earns the handoff (-1). Cancelled or replaced journeys (-2) never do.
Function ContinueOuting(Actor npc, IntelEngine_Core c)
    If !c || !npc || StorageUtil.GetIntValue(npc, "Intel_OutingGuide", 0) != -1 || c.FindSlotByAgent(npc) >= 0
        Return
    EndIf
    StorageUtil.UnsetIntValue(npc, "Intel_OutingGuide")
    If !Enabled() || npc.IsDead() || npc.IsDisabled() || !StartOutingFollow(npc, c)
        TaskTakesOver(npc)
        Return
    EndIf
    c.DebugMsg("Outing: arrived together with " + npc.GetDisplayName())
EndFunction

Function WatchOutings()
    {Every twenty seconds: an outing ends once the two have been at its place a while (or, for a walk or a hunt, once
    the time together is spent), or when it came to nothing (never got there, or they lost each other).}
    If StorageUtil.FormListCount(self, "Intel_Outings") == 0 && StorageUtil.FormListCount(self, "Intel_OutingFollows") == 0
        Return
    EndIf
    OutingLook += 1
    If OutingLook < 10
        Return
    EndIf
    OutingLook = 0
    CheckOutingFollows(false)
    Int i = StorageUtil.FormListCount(self, "Intel_Outings") - 1
    Actor player = Game.GetPlayer()
    Float now = Utility.GetCurrentGameTime()
    IntelEngine_Core c = Core()
    Bool worded = false     ; one first word a look, should two be out with the player
    While i >= 0
        Actor npc = StorageUtil.FormListGet(self, "Intel_Outings", i) as Actor
        If npc == None
            StorageUtil.FormListRemoveAt(self, "Intel_Outings", i)
        ElseIf npc.IsDead() || npc.IsDisabled()
            TaskTakesOver(npc)
        ElseIf StorageUtil.GetIntValue(npc, "Intel_OutingGuide", 0) != 0
            Int leg = StorageUtil.GetIntValue(npc, "Intel_OutingGuide", 0)
            If leg == -1
                ContinueOuting(npc, c)
            ElseIf leg < 1 || !c || !c.SlotHolds(leg - 1, npc) || c.SlotTaskTypes[leg - 1] != "search_for_actor" || StorageUtil.GetStringValue(npc, "Intel_TaskOrigin") != "Outing"
                TaskTakesOver(npc)
            EndIf
        ElseIf c != None && c.FindSlotByAgent(npc) >= 0
            TaskTakesOver(npc)   ; a task of their own leads them now: over without a word
        Else
            String kind = StorageUtil.GetStringValue(npc, "Intel_OutingKind", "walk")
            Int placeId = StorageUtil.GetIntValue(npc, "Intel_OutingPlace", 0)
            Float since = StorageUtil.GetFloatValue(npc, "Intel_OutingSince", now)
            Float there = StorageUtil.GetFloatValue(npc, "Intel_OutingThere", -1.0)
            Location loc = None
            If placeId != 0
                loc = Game.GetFormEx(placeId) as Location
            EndIf
            Bool near = npc.Is3DLoaded() && npc.GetDistance(player) < 2500.0
            Float hours = (now - since) * 24.0
            Int ended = 0   ; 1 done, 2 came to nothing
            Bool underWay = false   ; their time together had begun before this look, and goes on
            If loc != None
                Bool atPlace = player.IsInLocation(loc)
                ; (The market is out of doors. Its place is the whole town, and the player's own house lies in it: agreed on
                ; there, the round of the market was over after an hour of the game in front of the fire.)
                Bool onSpot = atPlace && (kind != "market" || !player.IsInInterior())
                underWay = onSpot && there >= 0.0
                If onSpot && near && there < 0.0
                    there = now
                    StorageUtil.SetFloatValue(npc, "Intel_OutingThere", now)
                EndIf
                If there >= 0.0
                    Float stayed = (now - there) * 24.0
                    Float enough = 1.5
                    If kind == "market"
                        enough = 1.0
                    EndIf
                    If stayed >= enough || (!atPlace && stayed >= 0.3)
                        ended = 1
                    EndIf
                ElseIf hours >= 6.0
                    ended = 2
                EndIf
            ElseIf StorageUtil.GetIntValue(npc, "Intel_OutingOut", 0) == 0
                ; A walk, a hunt: the time together counts from when the two set out. It counted from the player's
                ; yes: said in the player's house and talked on for two hours of the game, "their time together"
                ; was over before a step was taken, and they took their leave and went home (Ciri, 2026-12-12).
                If near && HasSetOut(npc, player)
                    StorageUtil.SetIntValue(npc, "Intel_OutingOut", 1)
                    StorageUtil.SetFloatValue(npc, "Intel_OutingSince", now)
                ElseIf hours >= 4.0
                    ended = 2   ; they never set out
                EndIf
            ElseIf hours >= 2.0
                ended = 1
            Else
                underWay = true
            EndIf
            ; SkyrimNet can leave the player as the dialogue target long after the last line.
            ; Wait for actual dialogue, speech in progress or a recent exchange before parting.
            If ended > 0 && near && c != None && (c.IsHeldByTalk(npc) || RecentExchange(npc))
                ended = 0   ; never in the middle of a talk: looked at again at the next look
                underWay = false
            EndIf
            If ended == 0
                If near
                    StorageUtil.SetIntValue(npc, "Intel_OutingLost", 0)
                ElseIf StorageUtil.AdjustIntValue(npc, "Intel_OutingLost", 1) >= 6
                    ended = 2
                EndIf
            EndIf
            If ended > 0
                EndOuting(npc, i, ended == 1)
            ElseIf underWay && near && !worded
                worded = OutingWord(npc, kind, c)
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

Bool Function OutingWord(Actor npc, String kind, IntelEngine_Core c)
    {4.3: where the two agreed to go, or out on their walk, the friend has the first word, once. Whoever led the way, nothing
    was said there from the yes to their taking leave unless the player began. Only while nobody is talking. Who talks on
    there (for three looks: the yes itself is a talk, and a round of the market may begin right where it was given) needs no
    word of ours any more. True when it was asked for.}
    If c == None || StorageUtil.GetIntValue(npc, "Intel_OutingSaid", 0) > 0
        Return false
    EndIf
    If RecentExchange(npc)
        If StorageUtil.GetIntValue(npc, "Intel_Outing", 0) == 1 && StorageUtil.AdjustIntValue(npc, "Intel_OutingSaid", -1) <= -3
            StorageUtil.SetIntValue(npc, "Intel_OutingSaid", 1)
        EndIf
        Return false
    EndIf
    If !c.MayBeginToSpeak(npc)
        Return false   ; at a later look
    EndIf
    Actor player = Game.GetPlayer()
    String place = StorageUtil.GetStringValue(npc, "Intel_OutingPlaceName", "")
    String say = OutingHere(kind, place, npc.GetDisplayName(), player.GetDisplayName())
    ; (Looked at once more and marked before it is sent: a task may have ended the outing meanwhile.)
    If StorageUtil.GetIntValue(npc, "Intel_Outing", 0) == 0 || StorageUtil.GetIntValue(npc, "Intel_OutingSaid", 0) > 0
        Return false
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_OutingSaid", 1)
    c.SendTaskNarration(npc, say, player)
    IntelEngine_Speech.NoteLineAsked(npc)   ; (on its way: no greeting of somebody else's on top of it)
    c.DebugMsg("Outing: " + npc.GetDisplayName() + " has the first word (" + kind + " " + place + ")")
    Return true
EndFunction

String Function OutingHere(String kind, String place, String name, String playerName)
    {What the friend's first word there is asked for with: where the two are, whose time it is, whose turn. What it is about and
    how they take it is theirs. ("Out in Whiterun": the round of the market may begin on the player's own doorstep.)}
    ; (Whole phrases: the game keeps one spelling of a single word for all scripts, and "drink" can come back as "Drink".)
    String shared = "for the drink they agreed on. "
    If kind == "meal"
        shared = "for the meal they agreed on. "
    EndIf
    String where = " have set out on the walk they agreed on. "
    If kind == "hunt"
        where = " have set out on the hunt they agreed on. "
    ElseIf kind == "market" && place != ""
        where = " are out in " + place + " now, for the round of the market they agreed on. "
    ElseIf (kind == "drink" || kind == "meal") && place != ""
        where = " are at " + place + " now, " + shared
    ElseIf kind == "drink" || kind == "meal"
        where = " have set out " + shared
    EndIf
    Return name + " and " + playerName + where + "This time is their own: no errand, no request. " + name + " speaks first, about one particular thing: something " + name + " has wanted to tell or ask " + playerName + ", or what the two have in front of them. Then it is " + playerName + "'s turn."
EndFunction

Function EndOuting(Actor npc, Int i, Bool done)
    {It is over: what they remember of it, a word of parting where the player can hear it, and they walk home.}
    IntelEngine_Core c = Core()
    Actor player = Game.GetPlayer()
    String kind = StorageUtil.GetStringValue(npc, "Intel_OutingKind", "walk")
    String place = StorageUtil.GetStringValue(npc, "Intel_OutingPlaceName", "")
    If done
        IntelEngine_Speech.RememberOuting(npc, OutingMemory(kind, place, player.GetDisplayName()), place)
        If c != None && npc.Is3DLoaded() && npc.GetDistance(player) < 1500.0
            c.SendTaskNarration(npc, "takes their leave of " + player.GetDisplayName() + " now that their time together is over, and heads home.", player)
        EndIf
    EndIf
    If c != None
        c.DebugMsg("Outing: " + npc.GetDisplayName() + "'s " + kind + " with the player is over (" + done + ")")
    EndIf
    ; Let custom AI resume immediately. Do not replace the borrowed follow with a walk-home override.
    Bool borrowed = StopOutingFollow(npc)
    ForgetOuting(npc, i)
    If !borrowed
        LeavePlayer(OUTING_ID, npc)
    EndIf
EndFunction

Function ForgetOuting(Actor npc, Int i)
    StorageUtil.UnsetIntValue(npc, "Intel_OutingGuide")
    StorageUtil.UnsetIntValue(npc, "Intel_Outing")
    StorageUtil.UnsetStringValue(npc, "Intel_OutingKind")
    StorageUtil.UnsetStringValue(npc, "Intel_OutingPlaceName")
    StorageUtil.UnsetIntValue(npc, "Intel_OutingPlace")
    StorageUtil.UnsetFloatValue(npc, "Intel_OutingSince")
    StorageUtil.UnsetFloatValue(npc, "Intel_OutingThere")
    StorageUtil.UnsetIntValue(npc, "Intel_OutingLost")
    StorageUtil.UnsetIntValue(npc, "Intel_OutingSaid")
    StorageUtil.UnsetIntValue(npc, "Intel_OutingOut")
    StorageUtil.UnsetFormValue(npc, "Intel_OutingFromCell")
    StorageUtil.UnsetFloatValue(npc, "Intel_OutingFromX")
    StorageUtil.UnsetFloatValue(npc, "Intel_OutingFromY")
    ; Dialogue, dismissal and other task callbacks can change the list while we are here.
    StorageUtil.FormListRemove(self, "Intel_Outings", npc, true)
EndFunction

Bool Function HasSetOut(Actor npc, Actor player)
    {Have the two left the spot where they agreed to go: another cell, or a good stretch from it.}
    Form fromCell = StorageUtil.GetFormValue(npc, "Intel_OutingFromCell")
    If fromCell == None
        Return true   ; (agreed before this was kept: as it was)
    EndIf
    If player.GetParentCell() != fromCell as Cell
        Return true
    EndIf
    Float dx = player.GetPositionX() - StorageUtil.GetFloatValue(npc, "Intel_OutingFromX", 0.0)
    Float dy = player.GetPositionY() - StorageUtil.GetFloatValue(npc, "Intel_OutingFromY", 0.0)
    Return dx * dx + dy * dy > 1500.0 * 1500.0
EndFunction

Bool Function InTalk(Actor npc, IntelEngine_Core c)
    {Are the two in a talk right now: they are speaking or have a line on its way, or both have spoken within the last
    minute or so. (SkyrimNet's talk has no dialogue target of the game's to ask.)}
    If c.IsTalkingWithPlayer(npc) || IntelEngine.IsNPCSpeechPending(npc)
        Return true
    EndIf
    Return RecentExchange(npc)
EndFunction

Bool Function RecentExchange(Actor npc)
    Float theirs = IntelEngine.GetSecondsSinceNPCSpoke(npc)
    Float players = IntelEngine.GetSecondsSincePlayerSpoke()
    Return theirs >= 0.0 && theirs < 45.0 && players >= 0.0 && players < 90.0
EndFunction

Bool Function TaskTakesOver(Actor npc)
    {A task of their own starts (they go somewhere, lead the way, fetch somebody): an outing with the player is over
    without a word of parting and without a walk home, and the follow it gave them ends with it (true then): off
    SeverActions' roster again, where they would have stayed as the player's companion for good, or IntelEngine's own
    follow package off, which ranks with a task's walk and is none of the packages a task takes off.}
    If npc == None
        Return false
    EndIf
    Bool borrowed = StopOutingFollow(npc)
    If !borrowed && StorageUtil.GetIntValue(npc, "Intel_Outing", 0) == 0
        Return false
    EndIf
    ForgetOuting(npc, -1)
    If borrowed
        ; A real recruitment during the walk belongs to the player. Preserve it through the next task.
        Return !Core().IsFollowingPlayer(npc)
    EndIf
    Bool followed = StorageUtil.GetIntValue(npc, "Intel_VentureFollower", 0) == OUTING_ID
    If followed
        String how = StorageUtil.GetStringValue(npc, "Intel_VentureFollowerHow", "")
        StorageUtil.UnsetIntValue(npc, "Intel_VentureFollower")
        StorageUtil.UnsetStringValue(npc, "Intel_VentureFollowerHow")
        If how == "IntelEngine"
            IntelEngine_Threads t = Threads()
            If t != None
                t.Follow(npc, false)
            EndIf
        ElseIf !npc.IsDead()
            IntelEngine.QuestFollower(npc, false)
        EndIf
    EndIf
    IntelEngine_Core c = Core()
    If c != None
        c.DebugMsg("Outing: " + npc.GetDisplayName() + " has a task of their own now: the outing is over without a word")
    EndIf
    Return followed
EndFunction
