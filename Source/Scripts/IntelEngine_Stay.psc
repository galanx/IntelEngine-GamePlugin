Scriptname IntelEngine_Stay Hidden
{4.3+. "Go to Whiterun and stay there until I call you" (OpenStay.h of the DLL): what becomes of somebody once they have got
there. Their trip is over and its slot free. They are given the loose package of a life of their own, which ranks below every
task, talk and follow, and the rest is up to Living Their Own Lives, as for any companion who is not with the player. The follow
they had stays paused (Core.PauseFollow) until the player calls for them, has them do something else, or lets them go.
Nobody is brought back by the clock, held to a spot, given another home or dismissed.}

IntelEngine_Core Function Keeper() Global
    Return Quest.GetQuest("IntelEngine") as IntelEngine_Core
EndFunction

Package Function Loose() Global
    {IntelEngine_LifeSandbox: at their ease around where they are, asleep at night. (Not while the game has them as a teammate:
    whoever is one by the mod they follow by is kept there by that mod's own way of waiting.)}
    Return Game.GetFormFromFile(0x000058CF, "IntelEngine.esp") as Package
EndFunction

ObjectReference Function MarkerOf(Actor npc) Global
    {A persistent marker of their own for where they were asked to stay. (Not the one their trips use: the next trip moves that.)}
    ObjectReference marker = StorageUtil.GetFormValue(npc, "Intel_StayMarker") as ObjectReference
    If marker == None || marker.IsDeleted()
        Form xmarker = Game.GetFormFromFile(0x0000003B, "Skyrim.esm")
        If xmarker == None
            Return None
        EndIf
        marker = Game.GetPlayer().PlaceAtMe(xmarker, 1, true, false)
        StorageUtil.SetFormValue(npc, "Intel_StayMarker", marker)
    EndIf
    Return marker
EndFunction

Bool Function Begins(Actor npc, String place, Float until, Bool reports) Global
    {They are there. until: the day it ends, below 0 for none; reports: they come back to the player then and tell.
    Called while their trip still has its slot; what the trip put on them comes off with it.}
    IntelEngine_Core core = Keeper()
    ObjectReference marker = MarkerOf(npc)
    If core == None || marker == None
        Return false
    EndIf
    marker.MoveTo(npc)
    If !IntelEngine_Speech.StayBegin(npc, marker, place, until, core.FollowIsPaused(npc))
        Return false
    EndIf
    StorageUtil.SetFloatValue(npc, "Intel_StayRT", Utility.GetCurrentRealTime())
    StorageUtil.SetIntValue(npc, "Intel_StayWaited", (npc.GetActorValue("WaitingForPlayer") != 0.0) as Int)
    StorageUtil.SetIntValue(npc, "Intel_StayRow", (SkyrimNetApi.HasPackage(npc, "FollowPlayer") == 1) as Int)
    StorageUtil.SetIntValue(npc, "Intel_StayReports", reports as Int)
    StorageUtil.UnsetIntValue(npc, "Intel_StayLoose")
    PutOn(npc)
    Return true
EndFunction

Function PutOn(Actor npc) Global
    Package rest = Loose()
    If rest != None && IntelEngine_Speech.StayMayHold(npc)
        ActorUtil.AddPackageOverride(npc, rest, 40, 1)      ; (IntelEngine_Lives.PRIORITY_LIFE)
    EndIf
EndFunction

Function TakeOff(Actor npc) Global
    Package rest = Loose()
    If rest != None
        ActorUtil.RemovePackageOverride(npc, rest)
    EndIf
EndFunction

Function Forget(Actor npc) Global
    TakeOff(npc)
    StorageUtil.UnsetFloatValue(npc, "Intel_StayRT")
    StorageUtil.UnsetIntValue(npc, "Intel_StayWaited")
    StorageUtil.UnsetIntValue(npc, "Intel_StayRow")
    StorageUtil.UnsetIntValue(npc, "Intel_StayReports")
    StorageUtil.UnsetIntValue(npc, "Intel_StayLoose")
EndFunction

Bool Function Replaced(Actor npc) Global
    {A later order of the player's has them do something else: the stay is over, and what they followed by stays paused until that
    is over too (the end of its task).}
    If !IntelEngine_Speech.StayEnd(npc)
        Return false
    EndIf
    Forget(npc)
    Return true
EndFunction

Bool Function Over(IntelEngine_Core core, Actor npc, Bool goesHome) Global
    Return FinishStay(core, npc, goesHome, 0)
EndFunction

Bool Function FinishStay(IntelEngine_Core core, Actor npc, Bool goesHome, Int stayTicket) Global
    {It is over, once: whoever walked with the player before does so again, if that still holds (Core.ResumeFollow); anybody else
    goes back to where they belong (goesHome).}
    If stayTicket > 0
        If !IntelEngine_Speech.ClaimStay(npc, stayTicket)
            Return false
        EndIf
        Forget(npc)
    ElseIf !Replaced(npc)
        Return false
    EndIf
    core.ResumeFollow(npc)
    If goesHome
        core.ReleaseLinger(npc)
    ElseIf npc.Is3DLoaded()
        npc.EvaluatePackage()
    EndIf
    core.PushDashboardState()
    Return true
EndFunction

Bool Function LetGo(Actor npc, Bool force) Global
    {"You can come along again", "you need not stay any longer", to somebody who is on no task (Core.CancelCurrentTask). As with a
    task: only when the player has just said something near them, and after the stay began.}
    IntelEngine_Core core = Keeper()
    If core == None || !IntelEngine_Speech.StayOpen(npc)
        Return false
    EndIf
    If !force && !core.PlayerSpokeSince(npc, StorageUtil.GetFloatValue(npc, "Intel_StayRT", 0.0))
        core.DebugMsg("Stay: " + npc.GetDisplayName() + " stays: nobody has called for them")
        Return false
    EndIf
    core.DebugMsg("Stay: " + npc.GetDisplayName() + " was called for or let go")
    Return Over(core, npc, !core.FollowIsPaused(npc))
EndFunction

Function Look() Global
    {Every ten seconds, with the living world's look (IntelEngine_Lives.Tick).}
    Actor[] people = IntelEngine_Speech.StayPeople()
    Int i = people.Length
    If i == 0
        Return
    EndIf
    IntelEngine_Core core = Keeper()
    While i > 0 && core != None
        i -= 1
        If people[i] != None
            LookAt(core, people[i])
        EndIf
    EndWhile
EndFunction

Function LookAt(IntelEngine_Core core, Actor npc) Global
    If npc.IsDead()
        Replaced(npc)
        core.PushDashboardState()
        Return
    EndIf
    ; One native check of this person's live aliases instead of a VM walk of all five slot pairs.
    ; TakenOverElsewhere also covers a meeting parked without a slot.
    Int stayTicket = IntelEngine_Speech.StayTicket(npc, core.SlotStates)
    If stayTicket <= 0 || core.TakenOverElsewhere(npc)
        Return      ; on something of ours just now: the stay goes on when they are back from it
    EndIf
    Bool paused = core.FollowIsPaused(npc)
    If WasCalled(core, npc, paused)
        core.DebugMsg("Stay: " + npc.GetDisplayName() + " was told to come along")
        FinishStay(core, npc, false, stayTicket)
        Return
    EndIf
    If paused
        If core.LeftTheParty(npc) || !core.StillFollows(npc)
            core.DebugMsg("Stay: " + npc.GetDisplayName() + " was dismissed meanwhile")
            FinishStay(core, npc, true, stayTicket)
            Return
        EndIf
        If core.ToldToWaitElsewhere(npc)
            ; (A wait order of SeverActions', newer than ours: from here on it is that one.)
            core.DebugMsg("Stay: " + npc.GetDisplayName() + " was told to wait")
            StorageUtil.UnsetIntValue(npc, "Intel_ErrandWait")
            FinishStay(core, npc, false, stayTicket)
            Return
        EndIf
        If StorageUtil.GetIntValue(npc, "Intel_ErrandWait") == 1 && npc.GetActorValue("WaitingForPlayer") == 0.0
            ; The mod they follow by has them follow again by itself: paused once more, as on a task (Core.OrderedElsewhere).
            StorageUtil.UnsetIntValue(npc, "Intel_ErrandWait")
            core.PauseFollow(npc)
        ElseIf StorageUtil.GetIntValue(npc, "Intel_FollowHeld") == 1 && SkyrimNetApi.HasPackage(npc, "FollowPlayer") == 1
            core.PauseFollow(npc)      ; (put on again by itself, on a SkyrimNet where it goes before everybody's packages)
            npc.EvaluatePackage()
        EndIf
    EndIf
    Float until = IntelEngine_Speech.StayUntil(npc)
    If until > 0.0 && Utility.GetCurrentGameTime() >= until
        TimeIsUp(core, npc, stayTicket)
        Return
    EndIf
    Bool isLoose = StorageUtil.GetIntValue(npc, "Intel_StayLoose") == 1
    If IntelEngine_Speech.StayMayHold(npc) && !core.InAPrivateScene(npc)
        If isLoose
            StorageUtil.UnsetIntValue(npc, "Intel_StayLoose")
            PutOn(npc)
        EndIf
    ElseIf !isLoose
        ; A scene, a quest or another mod wants them, or nothing has come of a life of their own in all this time: no package of
        ; ours is on them. The arrangement stands.
        StorageUtil.SetIntValue(npc, "Intel_StayLoose", 1)
        TakeOff(npc)
        If npc.Is3DLoaded()
            npc.EvaluatePackage()
        EndIf
    EndIf
EndFunction

Bool Function WasCalled(IntelEngine_Core core, Actor npc, Bool paused) Global
    {Has the player had them come along by whatever mod they follow by? Told from a follow its mod only puts on again by the
    player's word near them, spoken since the stay began. (SeverActions says it outright: Core.OnFollowerCalledByPlayer.)}
    If !paused
        Return core.IsFollowingPlayer(npc)      ; (nobody's companion when they were sent: whoever follows now was asked to)
    EndIf
    If core.SeverLeads(npc)
        Return false
    EndIf
    Bool comes = StorageUtil.GetIntValue(npc, "Intel_StayWaited") == 1 && npc.GetActorValue("WaitingForPlayer") == 0.0
    comes = comes || (StorageUtil.GetIntValue(npc, "Intel_StayRow") != 1 && SkyrimNetApi.HasPackage(npc, "FollowPlayer") == 1)
    Return comes && core.PlayerSpokeSince(npc, StorageUtil.GetFloatValue(npc, "Intel_StayRT", 0.0))
EndFunction

Function TimeIsUp(IntelEngine_Core core, Actor npc, Int stayTicket) Global
    {"Stay there for three weeks": those are over. As a wait that has run out (Travel.OnWaitTimeout), or they come and tell.}
    If StorageUtil.GetIntValue(npc, "Intel_StayReports") == 1
        If core.Travel != None
            core.Travel.CallFromStay(npc, true, stayTicket)     ; (no slot free: the next look tries again)
        EndIf
        Return
    EndIf
    String place = IntelEngine_Speech.StayPlace(npc)
    If FinishStay(core, npc, true, stayTicket)
        core.NotifyPlayer(npc.GetDisplayName() + " left " + place)
    EndIf
EndFunction

Function BackToIt(IntelEngine_Core core, Actor npc) Global
    {Something they did meanwhile is over, an errand of the player's, a visit, a scene of their own (Core.ReleaseLinger): back to
    where they were asked to stay, once, and not home. Out of sight they are set down there; in sight they walk.}
    PutOn(npc)
    ObjectReference place = IntelEngine_Speech.StayMarker(npc)
    PO3_SKSEFunctions.SetLinkedRef(npc, None, core.IntelEngine_TravelTarget)
    If place == None || (npc.GetParentCell() == place.GetParentCell() && npc.GetDistance(place) < 2000.0)
        core.DebugMsg("Linger release: " + npc.GetDisplayName() + " stays where the player asked them to")
        Return
    EndIf
    If !npc.Is3DLoaded()
        core.SetDownAtHome(npc, place)
    Else
        PO3_SKSEFunctions.SetLinkedRef(npc, place, core.IntelEngine_TravelTarget)
        core.WalkHomeSoon(npc)
    EndIf
    core.DebugMsg("Linger release: " + npc.GetDisplayName() + " goes back to where the player asked them to stay")
EndFunction

Function BackFromTask(Actor npc) Global
    {4.4. They came off a task of ours a moment ago, are where the player is, and stand there apart from them (AutoGuide.cpp, a few
    times at the most). The end of the task looked at them once (Core.ReleaseAgent), and out of sight or in a doorway that look is
    lost: a companion stood before the inn for over a minute after a trip that was called off, with their follow back on (a
    playthrough, 2026-12-29). One more look then, and only for whoever is meant to walk with the player at this moment, by whatever
    they follow by. Nothing is put on them or taken off, and nobody is moved.}
    If npc == None || npc.IsDead() || npc.IsDisabled() || !npc.Is3DLoaded() || npc.IsInCombat()
        Return
    EndIf
    IntelEngine_Core core = Keeper()
    If core == None || (!core.IsFollowingPlayer(npc) && !IntelEngine.StoryPartyHeld(npc))
        Return
    EndIf
    ; Told to wait, by the player or by the mod they follow by; asked to stay somewhere; paused for what they are on.
    If npc.GetActorValue("WaitingForPlayer") != 0.0 || core.ToldToWaitElsewhere(npc) || IntelEngine_Speech.StayOpen(npc) || core.FollowIsPaused(npc)
        Return
    EndIf
    If core.FindSlotByActor(npc) >= 0 || core.TakenOverElsewhere(npc) || npc.GetCurrentScene() != None || core.InAPrivateScene(npc) || core.IsHeldByTalk(npc)
        Return
    EndIf
    core.DebugMsg("Back from a task: " + npc.GetDisplayName() + " follows the player and stands apart, looked at once more")
    npc.EvaluatePackage()
EndFunction

Function OnPage(String data, Float since) Global
    {"Call back" and "Let go" on the dashboard's Tasks page, for the very stay that was clicked.}
    IntelEngine_Core core = Keeper()
    Actor npc = Game.GetFormEx(IntelEngine.StoryResponseGetField(data, "stayActor") as Int) as Actor
    If core == None || npc == None
        Return
    EndIf
    Int stayTicket = IntelEngine_Speech.StayTicket(npc, core.SlotStates)
    Float began = IntelEngine_Speech.StaySince(npc)
    Int clicked = IntelEngine.StoryResponseGetField(data, "stayTicket") as Int
    If stayTicket <= 0 || clicked != stayTicket || began - since > 0.001 || since - began > 0.001
        core.DebugMsg("Dashboard: that stay of " + npc.GetDisplayName() + "'s is over")
        core.PushDashboardState()
        Return
    EndIf
    If IntelEngine.StoryResponseGetField(data, "stayDo") == "call"
        If core.Travel == None || !core.Travel.CallFromStay(npc, false, stayTicket)
            core.NotifyPlayer(npc.GetDisplayName() + " cannot come just now")
        EndIf
    ElseIf FinishStay(core, npc, !core.FollowIsPaused(npc), stayTicket)
        core.NotifyPlayer(npc.GetDisplayName() + " need not stay there any longer")
    EndIf
EndFunction
