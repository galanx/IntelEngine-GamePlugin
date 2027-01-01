Scriptname IntelEngine_Pair Hidden
{4.3: two old friends of the player's who come to see them together. The story engine sends one visitor, as ever: one way, one
arrival, one greeting, one moment on the player's pace. Here is what is done about the one who comes along: who it is and what is
to be done next is the DLL's to say (PairVisit.h has the rules); these functions carry it out. No quest behind it: they are
called by IntelEngine_StoryEngine, which hands over what they need.}

; Is this a visit somebody might come along on? Asked once as the visitor sets out; true: go on asking with LookOn.
Bool Function Begin(Actor akVisitor) Global Native
; A few people a frame. True: ask again in a moment. False: it is settled (Second: who, or None).
Bool Function LookOn() Global Native
Actor Function First() Global Native
Actor Function Second() Global Native
; 0 nobody, 1 chosen (still where they were), 2 on the way together, 3 with the player.
Int Function Stage() Global Native
; Chosen, and nothing has been done about them: no order of ours is on them, nor being put on them this moment.
Bool Function Untouched() Global Native
; Walking here on a package of ours with no task slot behind it (the sweep of stale packages leaves them alone).
Bool Function Holds(Actor akWho) Global Native
; What is to be done about the second one now: 0 nothing, 1 set them down behind the visitor unseen, 2 have them walk over and
; along, 3 keep them beside the visitor, 4 not while there is a fight, 5 let them go, 6 it is over, 7 their one turn to speak.
Int Function Next(Bool abVisiting, Bool abFirstSeen, Bool abSecondSeen, Bool abHeld) Global Native
Function Done(Int aiWhat, Bool abOk) Global Native
; Is somebody to come with this visitor (or is it still being looked for), and the two do not stand before the player yet?
Bool Function Expects(Actor akVisitor) Global Native
; The visitor is about to have the word (abHere: they are at the player's side). True: they wait a moment for the other one, once and
; never for long; false: they are together, or nobody comes any more.
Bool Function Waits(Actor akVisitor, Bool abFirstSeen, Bool abSecondSeen, Bool abHeld, Bool abHere) Global Native
; The visitor stands before the player: is the other one there with them?
Bool Function Arrive(Actor akVisitor, Bool abHeld) Global Native
; 0 what the visitor's own line is told before their matter, 1 who came along with them, 2 why the second one is here, 3 their turn.
String Function Words(Actor akWho, Int aiWhat) Global Native
; Test hook: who comes along with the next visitor (IntelEngine_StoryEngine.DebugPair).
Function Force(Actor akSecond) Global Native

Function SetOut(Actor visitor, IntelEngine_Core c) Global
    {A visitor has just set out: is there somebody who would come along? Asked once. The answer takes a moment (their memories
    are looked into): Watch goes on with it while the visitor is on the way.}
    If visitor != None && c != None && Begin(visitor)
        LookOn()
    EndIf
EndFunction

Bool Function Held(Actor second, IntelEngine_Core c) Global
    {Has something else a claim on them by now: a task, a meeting, a quest or a scene, the player's company, another mod?}
    If c.FindSlotByActor(second) >= 0 || second.IsPlayerTeammate() || IntelEngine.StoryPartyHeld(second) || c.IsFollowingPlayer(second)
        Return true
    EndIf
    If c.IsUnsuitableTaskAgent(second) || c.InAPrivateScene(second)
        Return true
    EndIf
    If Untouched()
        ; Nothing of ours is on them yet: any order they run is somebody else's. (Asked again afterwards: the monitor's look and the
        ; visitor's arrival can come at the same moment, and an order the other one has just given them is ours.)
        Return (c.OwnsPackagesOf(second) || ActorUtil.CountPackageOverride(second) > 0) && Untouched()
    EndIf
    Return (c.Schedule && c.Schedule.HoldsActor(second)) || (c.Travel && c.Travel.HoldsActor(second)) || (c.NPCTasks && c.NPCTasks.HoldsActor(second))
EndFunction

Function Watch(IntelEngine_Core c, Bool visiting, Actor visitor) Global
    {At every look of the story engine's monitor. visiting: a visit is on, and visitor is whose.}
    If c == None
        Return
    EndIf
    If visiting && Stage() == 0
        Int looks = 0
        While looks < 5 && LookOn()
            looks += 1
            Utility.Wait(0.1)
        EndWhile
    EndIf
    Actor other = Second()
    If other == None
        Return
    EndIf
    Actor lead = First()
    Bool on = visiting && visitor == lead
    Bool taken = false
    If Stage() == 3
        Actor player = Game.GetPlayer()
        on = StorageUtil.FormListFind(player, "Intel_StoryLingerActors", other as Form) >= 0
        If on && StorageUtil.FormListFind(player, "Intel_StoryLingerActors", lead as Form) >= 0
            StorageUtil.SetIntValue(other, "Intel_PairStands", 1)
            ; Neither goes while the player is still talking with the other one.
            If c.IsTalkingWithPlayer(lead)
                StorageUtil.SetFloatValue(other, "Intel_StoryLingerTalkedAt", StorageUtil.GetFloatValue(other, "Intel_StoryLingerElapsed", 0.0))
            ElseIf c.IsTalkingWithPlayer(other)
                StorageUtil.SetFloatValue(lead, "Intel_StoryLingerTalkedAt", StorageUtil.GetFloatValue(lead, "Intel_StoryLingerElapsed", 0.0))
            EndIf
        ElseIf on && StorageUtil.GetIntValue(other, "Intel_PairStands") == 1
            ; The one they came with has left: they go too, once nobody is speaking with them any more.
            StorageUtil.UnsetIntValue(other, "Intel_PairStands")
            StorageUtil.SetIntValue(other, "Intel_StoryLeaves", 1)
        EndIf
    Else
        taken = Held(other, c)
    EndIf
    Act(Next(on, c.PlayerCanSee(lead), c.PlayerCanSee(other), taken), lead, other, c)
EndFunction

Function SetDown(Actor lead, IntelEngine_Core c) Global
    {The visitor was set down this moment where people come into sight: at the door of the player's room, at their own door or the
    town's gate, far out on their road (StoryEngine.ImmersiveTeleportToTarget). Whoever comes with them comes in with them and not at
    the monitor's next look: by then the visitor may be in the player's view, or before the player, alone.}
    Actor other = Second()
    If lead == None || c == None || other == None || First() != lead || Stage() > 2
        Return
    EndIf
    Int waited = 0
    While !lead.Is3DLoaded() && waited < 15
        Utility.Wait(0.1)
        waited += 1
    EndWhile
    ; (The visitor counts as not seen: they have only just come into sight themselves, and who comes in right behind them does so too.
    ; The other one does count: nobody vanishes from where the player sees them.)
    Act(Next(true, false, c.PlayerCanSee(other), Held(other, c)), lead, other, c, true)
EndFunction

Bool Function Awaits(IntelEngine_Core c, Actor visitor, Bool atPlayer) Global
    {The visitor is about to have the word. True: whoever comes with them is still coming up, and they wait a moment. This is asked on
    the way of every arrival, not at the monitor's look alone: a visitor who came into sight right at the player had arrived, alone,
    before that look ever saw the two (2026-12-23). atPlayer: at the player's side; before that only their line is not asked for yet.}
    If visitor == None || c == None || !Expects(visitor)
        Return false
    EndIf
    Float began = Utility.GetCurrentRealTime()
    Bool looked = Stage() < 2
    If looked
        Watch(c, true, visitor)     ; on their way now, on foot or set down unseen
    EndIf
    Actor other = Second()
    If Waits(visitor, c.PlayerCanSee(visitor), c.PlayerCanSee(other), other != None && Held(other, c), atPlayer)
        Return true
    EndIf
    ; (Set down this moment, which takes a while: where everybody is has to be looked at again before anybody has arrived. Once: they
    ; are on their way now.)
    Return looked && Stage() == 2 && Utility.GetCurrentRealTime() - began > 1.0
EndFunction

Bool Function Settling(Actor visitor) Global
    {Who comes along with this visitor is still being looked for (some seconds after they set out, never longer). They do not come into
    sight before it is settled: whoever lives round the corner would be before the player first.}
    Return visitor != None && Stage() == 0 && Expects(visitor) && Waits(visitor, false, false, false, false)
EndFunction

Function Act(Int what, Actor lead, Actor other, IntelEngine_Core c, Bool together = false) Global
    {What the rules say is to be done about the second one (Next), done. together: both come into sight at this moment (SetDown).}
    If what == 1
        Bring(lead, other, c, together)
    ElseIf what == 2
        Along(lead, other, c)
        Done(2, true)
        If Second() != other
            LetGo(other, c)     ; (the visit ended this very moment, in another call)
        EndIf
    ElseIf what == 3
        ; (The order anew too: a saved game keeps it, but not what it points at.)
        other.SetAlpha(1.0, false)
        Along(lead, other, c)
    ElseIf what == 4
        other.ClearKeepOffsetFromActor()
    ElseIf what == 5
        LetGo(other, c)
    ElseIf what == 6
        StorageUtil.UnsetIntValue(other, "Intel_PairStands")
        If other.IsDead()
            LetGo(other, c)     ; (the story engine only strikes the dead off its list)
        EndIf
    ElseIf what == 7
        other.SetLookAt(Game.GetPlayer())
        c.SendTaskNarration(other, Words(other, 3), Game.GetPlayer())
        IntelEngine_Speech.NoteLineAsked(other)
    EndIf
EndFunction

Function Beside(Actor lead, Actor other) Global
    {A step behind and to the side, as two people walk.}
    If other.Is3DLoaded()
        other.KeepOffsetFromActor(lead, -90.0, -110.0, 0.0, 0.0, 0.0, 0.0, 200.0, 80.0)
    EndIf
EndFunction

Function Along(Actor lead, Actor other, IntelEngine_Core c) Global
    {On the same way as the visitor. The order points at the player, who is always there to be pointed at, never at the visitor:
    the game holds on to a visitor only while their task runs, and an order may not point at somebody it lets go of.}
    c.RemoveIntelPackages(other, false)
    PO3_SKSEFunctions.SetLinkedRef(other, Game.GetPlayer() as ObjectReference, c.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(other, c.TravelPackage_Walk, c.PRIORITY_TRAVEL, 1)
    If other.Is3DLoaded()
        other.EvaluatePackage()
    EndIf
    Beside(lead, other)
EndFunction

Function Bring(Actor lead, Actor other, IntelEngine_Core c, Bool together = false) Global
    {Set down behind the visitor where the player sees neither of them, and put back at once when the player would. together: the
    visitor has come into sight this very moment, and they come in right behind them: indoors by the same door.}
    ObjectReference from = c.PlaceMarkerOf(other)
    If from == None
        Done(1, false)
        Return
    EndIf
    from.MoveTo(other)
    Float angle = lead.GetAngleZ()
    other.SetAlpha(0.0, false)
    ObjectReference wayIn = None
    If together && lead.IsInInterior() && lead.GetParentCell() == Game.GetPlayer().GetParentCell()
        wayIn = c.WayIntoPlayerCell()
    EndIf
    If wayIn != None
        c.SetAtDoor(other, wayIn)
    Else
        other.MoveTo(lead, -130.0 * Math.Sin(angle), -130.0 * Math.Cos(angle), 0.0, false)
    EndIf
    Int waited = 0
    While !other.Is3DLoaded() && waited < 30
        Utility.Wait(0.1)
        waited += 1
    EndWhile
    If wayIn == None
        PO3_SKSEFunctions.MoveToNearestNavmeshLocation(other)
    EndIf
    ; (At a door of the player's room both come in as people do. In the open the player may have turned that way meanwhile, to the
    ; one who has just come into sight: then nobody appears beside them, and the monitor's next looks try again.)
    Bool there = other.Is3DLoaded() && (wayIn != None || !c.PlayerCanSee(other))
    If there && Second() == other
        other.SetAlpha(1.0, false)
        Along(lead, other, c)
    Else
        there = false
        other.MoveTo(from, 0.0, 0.0, 0.0, false)
        other.SetAlpha(1.0, false)
    EndIf
    Done(1, there)
    If there && Second() != other
        LetGo(other, c)         ; (the visit ended this very moment, in another call)
    ElseIf there
        c.DebugMsg("Story: " + other.GetDisplayName() + " is on the way with " + lead.GetDisplayName())
    EndIf
EndFunction

Function LetGo(Actor other, IntelEngine_Core c) Global
    {Not together after all: nothing of ours stays on them, and they are on their own way. (The DLL has let go of them already.)}
    If other == None || c == None
        Return
    EndIf
    other.ClearKeepOffsetFromActor()
    other.SetAlpha(1.0, false)
    If c.FindSlotByActor(other) >= 0 || c.TakenOverElsewhere(other)
        Return      ; something new has them, with an order of its own
    EndIf
    c.RemoveIntelPackages(other, false)
    PO3_SKSEFunctions.SetLinkedRef(other, None, c.IntelEngine_TravelTarget)
    If other.IsDead() || other.IsDisabled()
        Return
    EndIf
    If other.Is3DLoaded()
        c.ReleaseLinger(other)
    ElseIf !IntelEngine.HasNonSandboxAI(other) || IntelEngine_Speech.OnceFollowed(other)
        ; Out of sight, and no daily round of their own that would take them back: home at once. (No order is weighed anew for
        ; somebody who is not there to follow it; whoever has a round is on it again by themselves.)
        ObjectReference home = IntelEngine_Speech.GivenHome(other)
        If home == None
            home = IntelEngine.ResolveAnyDestination(other, "home")
        EndIf
        If home == None
            home = IntelEngine.GetEditorLocationRef(other)
        EndIf
        If home != None
            c.SetDownAtHome(other, home)
        EndIf
    EndIf
EndFunction

Function CalledOff(Actor visitor, IntelEngine_Core c) Global
    {The visit is over before they stood before the player (gone, turned back, taken by something else): whoever was on the way
    with them goes too, at once and not at the monitor's next look.}
    If visitor == None || c == None || Stage() == 0 || Stage() == 3 || First() != visitor
        Return
    EndIf
    Actor other = Second()
    If other != None && Next(false, false, false, false) == 5
        LetGo(other, c)
    EndIf
EndFunction

Function Arrived(Actor visitor, IntelEngine_StoryEngine story, IntelEngine_Core c) Global
    {The visitor stands before the player and has the word. Whoever came along stands with them from now on and is a visitor like
    any other: the story engine's own watch over those who stay a while sees to how it ends (the player walks off, a fight, a load,
    a long silence), and sends each of them home.}
    If visitor == None || c == None || story == None || First() != visitor
        Return
    EndIf
    Actor other = Second()
    If other == None
        Return
    EndIf
    Bool wasAlong = Stage() == 2
    If !Arrive(visitor, Held(other, c))
        If wasAlong
            LetGo(other, c)
        EndIf
        Return
    EndIf
    other.ClearKeepOffsetFromActor()
    StorageUtil.SetStringValue(other, "Intel_ArrivalPurpose", Words(other, 2))
    StorageUtil.SetStringValue(visitor, "Intel_ArrivalPurpose", Words(visitor, 1) + StorageUtil.GetStringValue(visitor, "Intel_ArrivalPurpose"))
    If story.StandAt(other)
        StorageUtil.SetIntValue(other, "Intel_VisitStands", 1)
    Else
        ; (No marker to stand on: about where they are, as StoryEngine.FinishArrivalWithLinger has it.)
        c.RemoveIntelPackages(other, false)
        PO3_SKSEFunctions.SetLinkedRef(other, other as ObjectReference, c.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(other, c.SandboxNearPlayerPackage, c.PRIORITY_SANDBOX, 1)
        other.EvaluatePackage()
    EndIf
    c.EnsureBuildingAccess(other)
    StorageUtil.UnsetIntValue(other, "Intel_StoryLeaves")
    StorageUtil.UnsetIntValue(other, "Intel_PairStands")
    story.StartStoryLinger(other)
    story.RecordStoryCooldown(other)    ; (they have been to see the player: the same rest from stories as for any visitor)
    c.DebugMsg("Story: " + other.GetDisplayName() + " has come with " + visitor.GetDisplayName())
EndFunction
