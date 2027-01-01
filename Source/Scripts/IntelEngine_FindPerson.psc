Scriptname IntelEngine_FindPerson extends Quest
{A personal journal marker. The alias follows the real reference without changing the actor's packages.}

Bool Busy = False
Int AidPhase = 0

Function BeginAid(Actor who)
    If !Busy && who && Target() == who && !IsStopping() && AidPhase == 0
        Busy = True
        AidPhase = IntelEngine_Speech.RoadAid(who, 0, false)
        If AidPhase != 1
            AidPhase = 0
            Finish(False)
        Else
            Debug.Notification(IntelEngine.L("Reach " + who.GetDisplayName() + " and stay until the danger passes."))
        EndIf
        Busy = False
    EndIf
EndFunction

Actor Function Target()
    If IsRunning()
        Return (GetAlias(0) as ReferenceAlias).GetActorReference()
    EndIf
    Return None
EndFunction

Function ResumeWatch()
    If IsRunning() && !IsStopping()
        UnregisterForUpdate()
        RegisterForSingleUpdate(2.0)
    EndIf
EndFunction

Function SetTracking(Actor who, Bool track)
    If Busy || !who || IsStarting() || IsStopping()
        Return
    EndIf
    Busy = True
    If track
        If !Target() && !who.IsDead() && !who.IsDisabled() && who != Game.GetPlayer()
            If !IsRunning()
                Start()
            EndIf
            If IsRunning()
                ReferenceAlias slot = GetAlias(0) as ReferenceAlias
                slot.ForceRefTo(who)
                If slot.GetActorReference() == who
                    If IsObjectiveCompleted(0)
                        SetObjectiveCompleted(0, False)
                    EndIf
                    SetObjectiveDisplayed(0, True, True)
                    SetActive(True)
                    ResumeWatch()
                Else
                    Stop()
                EndIf
            EndIf
        EndIf
    ElseIf Target() == who
        Finish(False)
    EndIf
    Busy = False
EndFunction

Function Finish(Bool found)
    If AidPhase > 0
        IntelEngine_Speech.RoadAid(Target(), 2, false)
        AidPhase = 0
    EndIf
    UnregisterForUpdate()
    If found
        SetObjectiveCompleted(0, True)
    EndIf
    SetObjectiveDisplayed(0, False)
    SetActive(False)
    (GetAlias(0) as ReferenceAlias).Clear()
    Stop()
EndFunction

Event OnUpdate()
    If !IsRunning() || IsStopping()
        Return
    EndIf
    If Busy
        RegisterForSingleUpdate(2.0)
        Return
    EndIf
    Busy = True
    Actor who = Target()
    Bool found = False
    If !who || who.IsDead() || who.IsDisabled()
        Finish(False)
    Else
        ; A nearby person behind a wall or on the other side of a load door is still missing.
        Actor player = Game.GetPlayer()
        If who.Is3DLoaded() && player.Is3DLoaded()
            found = who.IsInDialogueWithPlayer()
            If !found && !Utility.IsInMenuMode() && (player.GetParentCell() == who.GetParentCell() || (player.GetWorldSpace() && player.GetWorldSpace() == who.GetWorldSpace()))
                found = player.GetDistance(who) <= 400.0 && player.HasLOS(who)
            EndIf
        EndIf
        If AidPhase > 0
            Int nextPhase = IntelEngine_Speech.RoadAid(who, 1, found)
            If nextPhase == 2 && AidPhase == 1
                Debug.Notification(IntelEngine.L("Stay with " + who.GetDisplayName() + " until the fighting ends."))
            EndIf
            AidPhase = nextPhase
            If nextPhase == 3 || nextPhase < 1
                AidPhase = 0
                If nextPhase == 3
                    Debug.Notification(IntelEngine.L(who.GetDisplayName() + " survived the encounter."))
                EndIf
                Finish(nextPhase == 3)
            Else
                RegisterForSingleUpdate(2.0)
            EndIf
        ElseIf found
            Finish(True)
        Else
            RegisterForSingleUpdate(2.0)
        EndIf
    EndIf
    Busy = False
EndEvent
