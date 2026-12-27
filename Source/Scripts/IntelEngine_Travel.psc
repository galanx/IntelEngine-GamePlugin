Scriptname IntelEngine_Travel extends Quest
{
    IntelEngine Travel & Navigation System

    Intelligent navigation supporting:
    - Named locations (Whiterun, Bannered Mare)
    - Semantic locations (upstairs, outside, the back room)
    - Fuzzy matching (whiterun, white run, the cloud district)

    NPCs travel naturally on foot.
    MoveTo used as last resort after repeated stuck recovery failures.

    Follows SeverActions patterns for reliability.
}

; =============================================================================
; PROPERTIES - From Core
; =============================================================================

IntelEngine_Core Property Core Auto
{Reference to core script for slot management}

; =============================================================================
; CONSTANTS
; =============================================================================

; STUCK_DISTANCE_THRESHOLD, LINGER_APPROACH_DISTANCE, LINGER_FAR_TICKS_LIMIT,
; DEPARTURE_CHECK_CYCLES are defined on Core (single source of truth).

Float Property MAX_TASK_HOURS = 7.0 AutoReadOnly
{Game hours before an off-screen travel task is force-completed. Safety net for
NPCs whose 3D never loads (player never visits their cell), so position-based
stuck detection never fires.}

Float Property MIN_WAIT_HOURS = 6.0 AutoReadOnly
Float Property MAX_WAIT_HOURS = 168.0 AutoReadOnly
Float Property DEFAULT_WAIT_HOURS = 48.0 AutoReadOnly
Float Property SELF_MOTIVATED_LINGER_HOURS = 3.0 AutoReadOnly

Float Property LINGER_AFTER_TALK_HOURS = 0.5 AutoReadOnly
{A lingering NPC stays at least this long (game hours) after their last spoken line, so a visit is never
ended in the middle of a conversation. Half a game hour is a minute and a half at the default timescale.}

Float Property STAY_AT_DEST_LINGER_HOURS = 2.0 AutoReadOnly
{How long (game hours) an NPC who was sent to wait in a room keeps the player company there.}

; LINGER_RELEASE_DISTANCE defined on Core (single source of truth).

Float Property MEETING_PLAYER_PROXIMITY = 2000.0 AutoReadOnly
{If player is within this distance of meeting destination, NPC starts walking toward them}

Float Property LEAPFROG_MAX_DISTANCE = 2000.0 AutoReadOnly
{Maximum leapfrog distance (last resort).}

Float Property LEAPFROG_NUDGE_DISTANCE = 200.0 AutoReadOnly
{First leapfrog attempt: minimal nudge straight toward destination.}

Float Property LEAPFROG_MEDIUM_DISTANCE = 500.0 AutoReadOnly
{Second attempt: medium leap with angle rotation to try alternate terrain.}

Float Property LEAPFROG_LARGE_DISTANCE = 1000.0 AutoReadOnly
{Third attempt: large leap with opposite angle to try other side of obstacle.}

Float Property LEAPFROG_ANGLE_CW = 30.0 AutoReadOnly
{Clockwise angle offset (degrees) for second leapfrog attempt.
Rotates movement vector to find passable terrain around mountains.}

Float Property LEAPFROG_ANGLE_CCW = -30.0 AutoReadOnly
{Counter-clockwise angle for third attempt. Alternation tries both sides.}

Function EnsureMonitoringAlive()
    {Lightweight heartbeat: if active travel tasks exist, re-register the update loop.
    Called by Schedule's game-time loop as a safety net against Papyrus VM stack dumps
    that can kill RegisterForSingleUpdate callbacks.
    Does NOT re-apply packages — just ensures the monitoring loop is alive.}
    Int i = 0
    While i < Core.MAX_SLOTS
        If Core.SlotStates[i] != 0 && (Core.SlotTaskTypes[i] == "travel" || Core.SlotTaskTypes[i] == "assassination")
            Core.RequestTick(Core.UPDATE_INTERVAL)
            Return
        EndIf
        i += 1
    EndWhile
    ; Those who wait at their meeting without a slot (B3) hold none, but only this loop looks after them.
    If HasParkedWaiters()
        Core.RequestTick(Core.UPDATE_INTERVAL)
    EndIf
EndFunction

Function RestartMonitoring()
    {Restart the update loop after game load. Called by Core.Maintenance().
    RegisterForSingleUpdate is per-script and doesn't survive save/load.
    Without this, travel tasks loaded from a save would never be monitored.
    Also re-applies AI packages which are runtime-only and don't persist.}
    ; No pass is running at a load: a mark saved in the middle of one would keep its slot from ever being looked at.
    CheckingSlots = 0
    _slotMarkedAt = new Float[5]
    CheckingParkedSince = 0.0
    Bool hasActive = false
    Int i = 0
    While i < Core.MAX_SLOTS
        If Core.SlotStates[i] != 0 && (Core.SlotTaskTypes[i] == "travel" || Core.SlotTaskTypes[i] == "assassination")
            hasActive = true
            RecoverTravelPackage(i)
        EndIf
        i += 1
    EndWhile
    ; B3: those who wait at their meeting without a slot. Their package overrides survive a save, the linked ref and the
    ; DLL's note that they are busy do not.
    If RecoverParkedWaiters()
        hasActive = true
    EndIf
    If hasActive
        Core.RequestTick(Core.UPDATE_INTERVAL)
        Core.DebugMsg("Travel monitoring restarted")
    EndIf
EndFunction

Function RecoverTravelPackage(Int slot)
    {Re-apply travel package after save/load. Runtime package overrides and
    linked references don't survive — without this, NPCs would stand idle.}
    ReferenceAlias slotAlias = Core.GetAgentAlias(slot)
    If slotAlias == None
        Return
    EndIf
    Actor npc = slotAlias.GetActorReference()
    If npc == None || npc.IsDead()
        Return
    EndIf

    Int taskState = Core.SlotStates[slot]
    If taskState == 2
        ; Arrived: waiting or lingering. The package overrides survive a save, the linked ref they work
        ; around does not. Without it the sandbox has no place (the NPC drifted off toward home while the
        ; slot still said "waiting at the destination") and a walk toward the player had nothing to walk to.
        RelinkAfterLoad(npc)
        Return
    EndIf
    If taskState != 1
        Return
    EndIf

    ObjectReference dest = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
    If dest == None
        Return
    EndIf
    ; A trip saved by an earlier version may be linked to a chair or a bed of its cell: a stand-in now (TravelStandIn).
    If StorageUtil.GetIntValue(npc, "Intel_ErrandTicket") == 0
        ObjectReference standIn = Core.TravelStandIn(npc, dest)
        If standIn != dest
            dest = standIn
            StorageUtil.SetFormValue(npc, "Intel_DestMarker", dest)
        EndIf
    ElseIf !(dest as Actor)
        ; Keep the original source in storage for the inventory and distance checks.
        dest = Core.TravelStandIn(npc, dest)
        If !dest || !Core.SlotHolds(slot, npc)
            Return
        EndIf
    EndIf
    Int speed = Core.SlotSpeeds[slot]
    Package travelPkg = Core.GetTravelPackage(speed)
    ; Clear any intermediate waypoint — linked refs don't survive save/load,
    ; so the waypoint redirect is invalid. Fresh start with real destination.
    StorageUtil.UnsetFormValue(npc, "Intel_CurrentWaypoint")

    PO3_SKSEFunctions.SetLinkedRef(npc, dest, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, travelPkg, Core.PRIORITY_TRAVEL, 1)
    npc.EvaluatePackage()

    ; Re-initialize stuck tracking so detection starts fresh. The trip's own start time is kept: it was
    ; reset here, so every load gave the trip another full MAX_TASK_HOURS before the time limit applied.
    Float startedAt = StorageUtil.GetFloatValue(npc, "Intel_TaskStartTime", 0.0)
    Core.InitializeStuckTrackingForSlot(slot, npc)
    If startedAt > 0.0
        StorageUtil.SetFloatValue(npc, "Intel_TaskStartTime", startedAt)
    EndIf

    ; Re-init off-screen tracking from persisted data (only on legacy path;
    ; co-save path already initialized this in SyncArraysFromSlotTracker)
    If !IntelEngine.HasCoSaveTaskData()
        Float offscreenArrival = StorageUtil.GetFloatValue(npc, "Intel_OffscreenArrival", 0.0)
        If offscreenArrival > 0.0
            IntelEngine.InitOffScreenTravel(slot, offscreenArrival, npc)
        EndIf
    EndIf

    Core.DebugMsg("Recovered travel package for " + npc.GetDisplayName())
EndFunction

Function RelinkAfterLoad(Actor npc)
    {Give an arrived NPC the linked ref back that their package works around: the player while they approach
    or keep the player company, otherwise the place they are waiting at.}
    ObjectReference anchor = None
    Bool lingering = StorageUtil.GetIntValue(npc, "Intel_MeetingLingering") == 1 || StorageUtil.GetIntValue(npc, "Intel_TravelLingering") == 1
    Bool staysPut = StorageUtil.GetIntValue(npc, "Intel_StayAtDest") == 1 && StorageUtil.GetIntValue(npc, "Intel_WaitForPlayer") != 1
    If (lingering && !staysPut) || StorageUtil.GetIntValue(npc, "Intel_MeetingApproaching") == 1
        anchor = Game.GetPlayer()
    Else
        anchor = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
        ; Never a chair or a bed of the cell (a save from an earlier version): its stand-in, which has no 3D.
        ObjectReference standIn = Core.TravelStandIn(npc, anchor)
        If standIn != anchor
            anchor = standIn
            StorageUtil.SetFormValue(npc, "Intel_DestMarker", anchor)
        EndIf
        ; Same rule as on arrival: a sandbox around a marker that is not loaded crashes the engine.
        If anchor == None || !npc.Is3DLoaded() || !anchor.Is3DLoaded()
            anchor = npc
        EndIf
    EndIf
    PO3_SKSEFunctions.SetLinkedRef(npc, anchor, Core.IntelEngine_TravelTarget)
    npc.EvaluatePackage()
    Core.DebugMsg("Re-linked " + npc.GetDisplayName() + " after load (waiting at the destination)")
EndFunction

; =============================================================================
; MAIN API - GoToLocation
; =============================================================================

; What the action GoToLocation runs. SkyrimNet up to 1.4.1 refuses to call a function with more than eight arguments
; ("Too many arguments (9), maximum is 8"), and GoToLocation has had nine since a trip can have a second leg (4.2):
; there, somebody told to go somewhere stayed where they were. The two that are the same for every spoken order are
; filled in here.
Bool Function GoWhereTold(Actor akNPC, String destination, Int speed = 0, Int waitForPlayer = 1, String companions = "", String thenPlace = "", String thenTime = "")
    ; The model may expand "Shall we go in?" to a building name plus "interior".
    ; A derived entry with no word from the player is not permission to walk in.
    ; Ordinary independent trips, directions and literal names keep their own rules.
    If destination == "" || destination == "__NOT_STATED__" || destination == "__LEAVE_EMPTY__"
        Return false
    EndIf
    If waitForPlayer == 0
        If IntelEngine_Speech.QualifiedEntry(destination) || (thenPlace != "" && IntelEngine_Speech.QualifiedEntry(thenPlace))
            Return false
        EndIf
    EndIf
    Return GoToLocation(akNPC, destination, speed, waitForPlayer, false, "SkyrimNet dialogue action", companions, thenPlace, thenTime)
EndFunction

Bool Function GoToLocation(Actor akNPC, String destination, Int speed = 0, Int waitForPlayer = 1, Bool isScheduled = false, String taskOrigin = "SkyrimNet dialogue action", String companions = "", String thenPlace = "", String thenTime = "")
    {
    Send an NPC to a destination. Supports both named and semantic locations.

    Parameters:
        akNPC - The NPC to send
        destination - Named location OR semantic term (upstairs, outside, etc.)
        speed - 0=walk, 1=jog, 2=run
        isScheduled - If true, skip MCM confirmation (player already agreed)

    Returns:
        true if travel started successfully
    }

    ; Validate inputs
    If akNPC == None
        Core.DebugMsg("GoToLocation: None actor")
        Return false
    EndIf

    If akNPC.IsDead()
        Core.DebugMsg("GoToLocation: Dead actor")
        Return false
    EndIf
    ; C23: said on an idea of their own ("let's go and clear that barrow") by somebody who is with the player, or about a
    ; dungeon: it stays talk. The player answers it in their own words, or by setting out.
    If !isScheduled && waitForPlayer == 0 && taskOrigin == "SkyrimNet dialogue action" && StaysTalk(akNPC, destination)
        Return false
    EndIf
    ; A trip of one's own (BringCompanions marks a companion again right after this returns).
    StorageUtil.UnsetFormValue(akNPC, "Intel_PartyLeader")
    StorageUtil.UnsetIntValue(akNPC, "Intel_PlayerWasThere")

    ; The player is named among those who come along: then they lead the way there and wait for the player when
    ; the player falls behind (NPCTasks.LeadTheWay), and the question is whether they may lead the player there.
    ; It was a trip of their own, the player left standing, and the question whether they may travel there (Ciri,
    ; 2026-12-12: an outing agreed, then "let's get to Rorikstead" with the player and Heidi named, four times
    ; over). Others named come along as on any group trip, unless they are with the player already.
    If !isScheduled && taskOrigin == "SkyrimNet dialogue action" && companions != "" && !IntelEngine.IsNoneWord(companions) \
        && Core.NPCTasks != None && IntelEngine_Speech.NamedIn(Game.GetPlayer(), companions)
        If !Core.NPCTasks.LeadTheWay(akNPC, destination, speed, taskOrigin)
            Return false
        EndIf
        BringCompanions(akNPC, destination, speed, 0, taskOrigin, companions, true)
        Return true
    EndIf

    ; Carriage drivers are never sent travelling, nor anyone a quest of the game holds right now (told why: see
    ; Core.RefusesTask).
    If Core.RefusesTask(akNPC, "GoToLocation")
        Return false
    EndIf

    ; 4.0: somebody with a part in a story under way goes where the player sends them: their part is in what they
    ; know (their bio), the story's marks follow them wherever they are, and a step that needs them waits for them.
    ; (The action used to be hidden from them altogether, for days on end: told "wait for me at the inn", they agreed
    ; and stayed.) A trip of their own idea waits until the story is over, as before: the asker walked off before
    ; hearing the answer, a suspect left town in the middle of it.
    If !isScheduled && waitForPlayer == 0 && taskOrigin == "SkyrimNet dialogue action"
        Int arcId = IntelEngine.ArcOfActor(akNPC)
        If arcId > 0
            Core.DebugMsg("GoToLocation: " + akNPC.GetDisplayName() + " has a part in story " + arcId + " and set out on their own idea - stays")
            Core.TellFailure(akNPC, akNPC.GetDisplayName() + " stays for now: they have a part in something still under way here, and nobody asked them to go.")
            Return false
        EndIf
    EndIf

    If destination == ""
        Core.DebugMsg("GoToLocation: Empty destination")
        Return false
    EndIf

    ; Duplicate action guard
    If Core.IsDuplicateTask(akNPC, "travel", destination)
        Return false
    EndIf

    ; Block GoToLocation while NPC is on a multi-step task (fetch, escort, search).
    ; These tasks have their own travel logic — GoToLocation would interrupt mid-task.
    If !isScheduled
        String currentTaskType = Core.GetNPCTaskType(akNPC)
        If currentTaskType == "fetch_npc" || currentTaskType == "escort_target" || currentTaskType == "search_for_actor"
            Core.DebugMsg("GoToLocation: Blocked - " + akNPC.GetDisplayName() + " is busy with " + currentTaskType)
            Return false
        EndIf
    EndIf

    ; Everything that can make the trip impossible is checked before the player is asked and before the
    ; task the NPC already has is called off. It used to come after: an unknown place name, or no free
    ; slot, cancelled the running task, announced "departed for ..." and then did nothing.
    ; Resolve destination - try semantic first, then named
    ObjectReference destMarker = ResolveDestination(akNPC, destination)
    If destMarker == None
        ; Couldn't resolve - describe the situation factually
        Core.TellFailure(akNPC, akNPC.GetDisplayName() + " was asked to travel to '" + destination + "' but a route could not be determined.")
        Return false
    EndIf
    ; Read at once: the next resolution (for any NPC) replaces it, and the prompt below can take a while.
    Int homeCellId = IntelEngine.GetLastResolvedHomeCellId()

    ; A slot has to be there: a free one, or the one this NPC's current task gives up.
    If Core.FindFreeAgentSlot() < 0 && Core.FindSlotByAgent(akNPC) < 0
        Core.DebugMsg("GoToLocation: No free slots")
        Core.TellFailure(akNPC, akNPC.GetDisplayName() + " cannot take on another task right now.")
        Return false
    EndIf

    ; A5 (GitHub #69): "go to A, then meet me at B". The second leg is a meeting at B, arranged once the trip is allowed.
    ; Its place and time are checked before anyone is asked, like the first leg's: one that cannot be found or read
    ; ends the whole request with the reason, so nothing is half done.
    Bool secondLeg = !isScheduled && thenPlace != "" && !IntelEngine.IsNoneWord(thenPlace)
    String legTime = thenTime
    Bool legTimeChosen = false
    Float legOnward = 1.0   ; game hours from the first place to the second (a time chosen here)
    If secondLeg
        ObjectReference thenRef = IntelEngine.ResolveAnyDestination(akNPC, thenPlace)
        If thenRef == None
            thenRef = IntelEngine.ResolveSkyrimNetPlace(akNPC, thenPlace)
        EndIf
        If thenRef == None
            Core.TellFailure(akNPC, akNPC.GetDisplayName() + " does not know a place called '" + thenPlace + "' to meet at: nothing was arranged.")
            Return false
        EndIf
        If legTime == "" || IntelEngine.IsNoneWord(legTime)
            legTimeChosen = true
            ; No time said: the way to the first place, an hour there, and the way on from it to the second (three
            ; hours at least). It was the way to the first place and one hour: they left it the moment they came,
            ; and were hours late where the second place lay far from the first.
            Float nowDays = Utility.GetCurrentGameTime()
            Float legFirst = (IntelEngine.CalculateDeadlineFromDistance(akNPC, destMarker, false, 1.0, 12.0) - nowDays) * 24.0
            legOnward = (IntelEngine.CalculateDeadlineFromDistance(destMarker, thenRef, false, 1.0, 12.0) - nowDays) * 24.0
            If legOnward > 2.0 && (destMarker.IsInInterior() || thenRef.IsInInterior())
                legOnward = 2.0   ; (indoors the two places are measured in rooms of their own: the figure means nothing)
            EndIf
            If legOnward < 1.0
                legOnward = 1.0
            EndIf
            Float legHours = legFirst + 1.0 + legOnward
            If legHours < 3.0
                legHours = 3.0
            EndIf
            legTime = "in " + Math.Ceiling(legHours) + " hours"
        EndIf
        If IntelEngine.ParseTimeCondition(legTime) < 0.0
            Core.TellFailure(akNPC, akNPC.GetDisplayName() + " could not make out when that was meant to be (\"" + legTime + "\"): nothing was arranged.")
            Return false
        EndIf
    EndIf
    ; MCM task confirmation prompt (skip for scheduled meetings - player already agreed)
    If !isScheduled
        String asked = akNPC.GetDisplayName() + " wants to travel to " + destination + "."
        If secondLeg
            asked = akNPC.GetDisplayName() + " wants to travel to " + destination + ", then meet you at " + thenPlace + "."
        EndIf
        asked = IntelEngine_Speech.PlainWay(asked, destination, akNPC)
        Int confirmResult = Core.ShowTaskConfirmationForAction(akNPC, asked, "GoToLocation", taskOrigin)
        If confirmResult == 1
            Core.ToldNotNow(akNPC, IntelEngine_Speech.PlainWay("go to " + destination, destination, akNPC))
            Return false
        ElseIf confirmResult == 2
            Return false
        EndIf
    EndIf
    If taskOrigin == "IntelEngine scout" && (homeCellId != 0 || !IntelEngine_API.CanScout(akNPC) || !Core.DirectorCanDispatch(akNPC))
        Return false
    EndIf
    ; Register event AFTER confirmation (not in YAML — prevents event on deny silent)
    SkyrimNetApi.RegisterEvent("intel_task_event", IntelEngine_Speech.PlainWay(akNPC.GetDisplayName() + " departed for " + destination + " (task in progress)", destination, akNPC), akNPC, None)

    ; Override existing task if any
    If taskOrigin != "IntelEngine scout"
        Core.OverrideExistingTask(akNPC)
    EndIf

    ; Find free slot
    Int slot = Core.ClaimFreeAgentSlot()
    If slot < 0
        Core.DebugMsg("GoToLocation: No free slots")
        Core.TellFailure(akNPC, akNPC.GetDisplayName() + " cannot take on another task right now.")
        Return false
    EndIf

    ; Anti-trespass: unlock home door if destination is a home. Only for somebody who belongs there, or whom the player
    ; meets in the player's own home: else they wait at the door (IntelEngine_Doors).
    If homeCellId != 0
        If IntelEngine_Doors.OpenFor(homeCellId, akNPC, Game.GetPlayer()) == 2
            StorageUtil.SetIntValue(akNPC, "Intel_UnlockedHomeCellId", homeCellId)
            Core.DebugMsg("Unlocked home door for " + destination)
        Else
            Core.DebugMsg(destination + " stays shut for " + akNPC.GetDisplayName() + ": they wait at the door")
        EndIf
    EndIf

    ; Calculate wait deadline from MCM setting
    Float waitHours = Core.GetDefaultWaitHours()
    waitHours = ClampFloat(waitHours, MIN_WAIT_HOURS, MAX_WAIT_HOURS)

    ; Allocate slot
    Core.AllocateSlot(slot, akNPC, "travel", destination, speed, taskOrigin)

    If secondLeg && Core.Schedule
        ; The second leg, once the first has its slot (booked before, it stayed when the first could not start): a
        ; meeting that sends them on from wherever they are when its time comes and has them wait there for the
        ; player (asked no second time: the window named both legs).
        If Core.Schedule.ScheduleMeeting(akNPC, thenPlace, legTime, "Second leg")
            ; The player is to be met at B, not at A: the first stop is theirs alone (no waiting for the player
            ; there, and no "stood up" when the player does not come to it).
            waitForPlayer = 0
            If legTimeChosen
                ; The time was chosen here: they leave for B from A, the way on before the meeting, not from where
                ; they stand now (the schedule's estimate is from here, and set them off for B before they reached A).
                StorageUtil.SetFloatValue(akNPC, "Intel_ScheduledDepartureHours", legOnward)
            EndIf
        Else
            Core.DebugMsg("GoToLocation: the second leg to '" + thenPlace + "' could not be arranged")
        EndIf
    EndIf

    ; Store wait hours - deadline will be calculated on arrival, not now
    StorageUtil.SetFloatValue(akNPC, "Intel_WaitHours", waitHours)

    ; Self-motivated flag: NPC went on their own, no player expectation
    StorageUtil.SetIntValue(akNPC, "Intel_WaitForPlayer", waitForPlayer)

    ; Store destination marker
    StorageUtil.SetFormValue(akNPC, "Intel_DestMarker", destMarker)
    ; Where they set out from: someone sent out of the room the player is in is not brought back into it on arrival.
    StorageUtil.SetFormValue(akNPC, "Intel_TravelFromCell", akNPC.GetParentCell())

    ; Asked in conversation: let them finish the sentence before they turn and go. A scheduled trip starts
    ; on the clock, not on a spoken line, so it sets off at once.
    If !isScheduled
        ; The monitoring loop already sees this slot: give it fresh trackers, or it reads the previous
        ; occupant's and counts the pause as standing still.
        Core.InitializeStuckTrackingForSlot(slot, akNPC)
        Core.InitOffScreenTracking(slot, akNPC, destMarker)
        Core.LetFinishSpeaking(akNPC)
        ; Back from the wait. The trip may have been cancelled or replaced, or the monitoring loop may have
        ; found them at the destination already (state 2): putting the travel package on then walked an
        ; "arrived" NPC back out to the door.
        If Core.FindSlotByAgent(akNPC) != slot || Core.SlotTaskTypes[slot] != "travel" || Core.SlotStates[slot] != 1 \
            || StorageUtil.GetFormValue(akNPC, "Intel_DestMarker") != destMarker
            Core.DebugMsg(akNPC.GetDisplayName() + ": trip replaced, cancelled or already over before setting off")
            Return true
        EndIf
    EndIf

    If InsideAlready(slot, akNPC) == None   ; (whoever is there already heads off nowhere)
        String notice = akNPC.GetDisplayName() + " headed off to " + destination
        notice = IntelEngine_Speech.PlainWay(notice, destination, akNPC)
        Core.NotifyPlayer(notice)
    EndIf

    ; Stop following — traveling implies leaving the player. Only now, after the wait: done before it, a
    ; follower stood there for the length of the sentence with every package taken away.
    Core.DismissFollowerForTask(akNPC)

    ; Already inside the place they are asked to go to: arrived, without a false start toward its outside door.
    If ArrivedByBeingInside(slot, akNPC)
        Core.RequestTick(Core.UPDATE_INTERVAL)
        Return true
    EndIf

    ; Set up linked ref for travel package
    PO3_SKSEFunctions.SetLinkedRef(akNPC, destMarker, Core.IntelEngine_TravelTarget)

    ; Apply travel package
    Package travelPkg = Core.GetTravelPackage(speed)
    ActorUtil.AddPackageOverride(akNPC, travelPkg, Core.PRIORITY_TRAVEL, 1)

    ; Small delay for linked ref processing
    Utility.Wait(0.1)

    ; Force package evaluation
    akNPC.EvaluatePackage()

    ; Initialize stuck tracking
    Core.InitializeStuckTrackingForSlot(slot, akNPC)

    ; Initialize off-screen travel tracking (distance-based estimated arrival)
    Core.InitOffScreenTracking(slot, akNPC, destMarker)

    ; For scheduled meetings, also track departure position
    If StorageUtil.GetIntValue(akNPC, "Intel_IsScheduledMeeting") == 1
        Core.InitializeDepartureTracking(slot, akNPC)
    EndIf

    ; Fast-path arrival detection. C++ polls every 150ms and fires
    ; OnProximityArrived the instant the NPC enters range — eliminates
    ; face-bumping caused by the 3s Papyrus poll.
    IntelEngine.ArmProximityArrival(slot, akNPC as ObjectReference, destMarker, Self, "IntelEngine_Travel", "OnProximityArrived")

    ; Start monitoring
    Core.RequestTick(Core.UPDATE_INTERVAL)

    Core.DebugMsg(akNPC.GetDisplayName() + " traveling to " + destination)
    If !IntelEngine.IsNoneWord(companions)
        BringCompanions(akNPC, destination, speed, waitForPlayer, taskOrigin, companions)
    EndIf
    Return true
EndFunction

Function BringCompanions(Actor leader, String destination, Int speed, Int waitForPlayer, String taskOrigin, String companions, Bool withPlayer = false)
    {4.0 group travel: the people named go along to the same spot at the leader's pace, so they walk together.
    Only people here with the leader and free to go, at most three; each becomes a travel task of its own, so the
    usual arrival, stuck and off-screen handling applies to every one of them.}
    String[] names = StringUtil.Split(IntelEngine.CommaList(companions), ",")   ; also the commas of other scripts
    Actor player = Game.GetPlayer()
    Int i = 0
    Int count = 0
    While i < names.Length && count < 3
        String who = TrimSpaces(names[i])
        Actor companion = None
        If !IntelEngine.IsNoneWord(who)
            companion = IntelEngine.FindNPCByNameNear(who, leader)
        EndIf
        If companion != None && companion != leader && companion != player && !companion.IsDead() && !companion.IsInCombat() \
            && companion.GetWorldSpace() == leader.GetWorldSpace() && (!leader.IsInInterior() || companion.GetParentCell() == leader.GetParentCell()) \
            && companion.GetDistance(leader) <= 2000.0 && Core.FindSlotByAgent(companion) < 0 \
            && (!withPlayer || !Core.IsFollowingPlayer(companion))   ; (led with the player: who follows the player comes anyway)
            If GoToLocation(companion, destination, speed, waitForPlayer, false, taskOrigin + " (with " + leader.GetDisplayName() + ")")
                StorageUtil.SetFormValue(companion, "Intel_PartyLeader", leader)
                count += 1
            EndIf
        Else
            Core.DebugMsg("Group travel: " + who + " does not come along (not here, busy or no such person)")
        EndIf
        i += 1
    EndWhile
    If count > 0
        Core.DebugMsg(leader.GetDisplayName() + " sets off for " + destination + " with " + count + " companion(s)")
    EndIf
EndFunction

String Function TrimSpaces(String text)
    Int first = 0
    Int last = StringUtil.GetLength(text) - 1
    While first <= last && StringUtil.GetNthChar(text, first) == " "
        first += 1
    EndWhile
    While last >= first && StringUtil.GetNthChar(text, last) == " "
        last -= 1
    EndWhile
    If last < first
        Return ""
    EndIf
    Return StringUtil.Substring(text, first, last - first + 1)
EndFunction



; =============================================================================
; DESTINATION RESOLUTION
; =============================================================================

; C23 (a player's report, 2026-12-25): a companion who had been at home with the player all evening said "let's go clear a
; dungeon" in the middle of another talk; a window asked whether she might travel there, and after the no everybody in the
; room pitied her. Asked here, before anything is looked up or told: whether the place is known is no matter while it is talk.
; (Not of somebody who is under way for us: their own rules hold, and looking a place up would move their marker.)
Bool Function StaysTalk(Actor akNPC, String destination)
    If destination == "" || Core.FindSlotByAgent(akNPC) >= 0
        Return false
    EndIf
    ObjectReference goal = ResolveDestination(akNPC, destination)
    Return IntelEngine_Speech.OwnIdeaStaysTalk(akNPC, goal, IntelEngine.GetLastResolvedHomeCellId() != 0)
EndFunction

ObjectReference Function ResolveDestination(Actor akNPC, String destination)
    {Resolve any destination string to a travel target. All intelligence is in C++.}

    Core.DebugMsg("Resolving: " + destination)
    ObjectReference result = Core.ResolveTravelTarget(akNPC, destination)
    If result != None
        Core.DebugMsg("Resolved to: " + result)
    Else
        Core.DebugMsg("Could not resolve: " + destination)
    EndIf
    Return result
EndFunction

; =============================================================================
; UPDATE LOOP - Arrival Detection
; =============================================================================

Event OnUpdate()
    ; Register FIRST so the loop survives even if processing errors out.
    Bool hasActiveTravelers = false
    Int i = 0
    While i < Core.MAX_SLOTS
        If Core.SlotStates[i] != 0 && (Core.SlotTaskTypes[i] == "travel" || Core.SlotTaskTypes[i] == "assassination")
            hasActiveTravelers = true
        EndIf
        i += 1
    EndWhile

    Bool hasParked = HasParkedWaiters()
    If hasActiveTravelers || hasParked
        Core.RequestTick(Core.UPDATE_INTERVAL)
    EndIf

    ; B3: a meeting is due and every slot is taken. One who already waits at their own meeting goes on waiting without
    ; their slot, here, before any slot of this pass is looked at.
    If SlotWantedUntil > 0.0
        If Utility.GetCurrentGameTime() > SlotWantedUntil
            SlotWantedUntil = 0.0
        ElseIf Core.FindFreeAgentSlot() < 0 && ParkOneWaiter()
            hasParked = true
            ; One slot for the one asking: asked again if they still need one (else the next pass parked a second
            ; waiter for a meeting that had taken the first's slot already).
            SlotWantedUntil = 0.0
        EndIf
    EndIf

    ; Now process slots — if this errors out, the next update is already scheduled
    i = 0
    While i < Core.MAX_SLOTS
        If Core.SlotStates[i] != 0 && (Core.SlotTaskTypes[i] == "travel" || Core.SlotTaskTypes[i] == "assassination")
            CheckTravelSlot(i)
        EndIf
        i += 1
    EndWhile
    If hasParked
        CheckParkedWaiters()
    EndIf
EndEvent

Function CheckTravelSlot(Int slot)
    ; One look at a slot at a time, and none while its waiter is being parked (ParkWaiter): a look still under way
    ; when the slot changed hands would time the newcomer out, or greet the player as them.
    If !HoldSlotMark(slot)
        Return
    EndIf
    CheckTravelSlotNow(slot)
    DropSlotMark(slot)
EndFunction

Function CheckTravelSlotNow(Int slot)
    ReferenceAlias slotAlias = Core.GetAgentAlias(slot)
    If slotAlias == None
        Core.ClearSlot(slot)
        Return
    EndIf

    Actor npc = slotAlias.GetActorReference()
    If npc == None || npc.IsDead()
        Core.DebugMsg("Slot " + slot + ": NPC is None or dead")
        Core.ClearSlot(slot)
        Return
    EndIf

    If npc.IsDisabled()
        ; Switched off by a quest or another mod: no package runs, they would "travel" until the time limit
        ; and then be moved to the destination while still disabled.
        Core.DebugMsg("Slot " + slot + ": " + npc.GetDisplayName() + " is disabled -> trip ended")
        If StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
            String offDest = StorageUtil.GetStringValue(npc, "Intel_MeetingDest")
            If offDest == ""
                offDest = Core.SlotTargetNames[slot]
            EndIf
            Core.NotifyPlayer(npc.GetDisplayName() + " could not come to the meeting at " + offDest + ". It is off.")
            Core.ClearSlot(slot)
            If Core.Schedule
                Core.Schedule.ClearScheduleSlotByAgent(npc)
            EndIf
        Else
            Core.ClearSlot(slot)
        EndIf
        Return
    EndIf

    If StorageUtil.GetStringValue(npc, "Intel_TaskOrigin") == "IntelEngine errand"
        CheckErrand(slot, npc)
        Return
    EndIf
    Int taskState = Core.SlotStates[slot]

    ; Game-time timeout — if traveling too long, force-arrive.
    ; Catches off-screen NPCs whose 3D never loads, so position-based
    ; stuck detection never fires. Only applies to traveling state.
    If taskState == 1
        Float startTime = StorageUtil.GetFloatValue(npc, "Intel_TaskStartTime")
        If startTime > 0.0
            Float elapsedHours = (Utility.GetCurrentGameTime() - startTime) * 24.0
            If elapsedHours > MAX_TASK_HOURS
                ; For scheduled meetings: if extremely late, cancel instead of force-arriving
                If StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
                    Float meetingTime = StorageUtil.GetFloatValue(npc, "Intel_MeetingTime", 0.0)
                    If meetingTime > 0.0
                        Float hoursLate = (Utility.GetCurrentGameTime() - meetingTime) * 24.0
                        If hoursLate > 6.0
                            String npcName2 = npc.GetDisplayName()
                            String meetDest = StorageUtil.GetStringValue(npc, "Intel_MeetingDest")
                            Core.DebugMsg(npcName2 + " is " + hoursLate + "h late for meeting - cancelling")
                            Core.StoreMeetingOutcome(npc, "npc_late", meetDest)
                            Core.NotifyPlayer(npcName2 + " never made it to the meeting at " + meetDest)
                            Core.ClearSlotRestoreFollower(slot, npc)
                            If Core.Schedule
                                Core.Schedule.ClearScheduleSlotByAgent(npc)
                            EndIf
                            ; Somewhere on the road: one with no routine of their own is sent home.
                            Core.ReleaseLinger(npc)
                            Return
                        EndIf
                    EndIf
                EndIf
                If !Core.PlayerCanSee(npc)
                    Core.DebugMsg("Travel timeout (" + elapsedHours + "h) for " + npc.GetDisplayName() + " - force-arriving")
                    ObjectReference dest = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
                    If dest != None
                        npc.MoveTo(dest)
                    EndIf
                    OnArrival(slot, npc)
                    Return
                EndIf
                ; In plain view after all this time. Vanishing in front of the player is worse than not arriving.
                ; If they are still covering ground (a long road, walked together with the player) the trip
                ; simply goes on and is looked at again in an hour; the limit is for those who got nowhere.
                Float capX = StorageUtil.GetFloatValue(npc, "Intel_CapCheckX", 0.0)
                Float capY = StorageUtil.GetFloatValue(npc, "Intel_CapCheckY", 0.0)
                Float capDX = npc.GetPositionX() - capX
                Float capDY = npc.GetPositionY() - capY
                If (capX == 0.0 && capY == 0.0) || capDX * capDX + capDY * capDY > 1000000.0
                    StorageUtil.SetFloatValue(npc, "Intel_CapCheckX", npc.GetPositionX())
                    StorageUtil.SetFloatValue(npc, "Intel_CapCheckY", npc.GetPositionY())
                    StorageUtil.SetFloatValue(npc, "Intel_TaskStartTime", startTime + 1.0 / 24.0)
                    Core.DebugMsg("Travel time limit for " + npc.GetDisplayName() + " in view and still moving - another hour")
                Else
                    ; No further in an hour: the trip ends in character and the NPC goes back to their own day.
                    Core.DebugMsg("Travel timeout (" + elapsedHours + "h) for " + npc.GetDisplayName() + " in view - giving up instead of teleporting")
                    If StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
                        HandleMeetingDepartureFailure(slot, npc)
                    Else
                        Core.SendTaskNarration(npc, npc.GetDisplayName() + " " + IntelEngine.BuildStuckNarration("travel"), Game.GetPlayer())
                        StorageUtil.SetStringValue(npc, "Intel_Result", "gave_up")
                        Core.ClearSlotRestoreFollower(slot, npc)
                        Core.ReleaseLinger(npc)
                    EndIf
                    Return
                EndIf
            EndIf
        EndIf
    EndIf

    If taskState == 1
        ; Already inside the place they are headed for: nothing to walk, and nothing to "fail to depart" from.
        If ArrivedByBeingInside(slot, npc)
            Return
        EndIf
        ; For scheduled meetings, check departure first (did NPC actually start moving?)
        If StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
            If CheckMeetingDeparture(slot, npc)
                Return  ; Departure failed — slot was handled
            EndIf
        EndIf
        ; Traveling - check for arrival
        CheckForArrival(slot, npc)
    ElseIf taskState == 2
        ; At destination - check for player arrival or timeout
        CheckWaiting(slot, npc)
    EndIf
EndFunction

ObjectReference Function InsideAlready(Int slot, Actor npc)
    {Is the place they are asked to go to the very room they are in? The spot in it that stands for it; None when they have a way to go.}
    ObjectReference dest = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
    If dest == None
        Return None
    EndIf
    Cell npcCell = npc.GetParentCell()
    If npcCell == None || !npcCell.IsInterior()
        Return None
    EndIf
    ObjectReference inside = IntelEngine.GetDoorDestinationRef(dest)
    If inside != None && IsTheRoomItself(slot, npc, dest)
        inside = dest
    EndIf
    If inside == None || inside.GetParentCell() != npcCell
        Return None
    EndIf
    Return inside
EndFunction

Bool Function ArrivedByBeingInside(Int slot, Actor npc)
    {A named interior ("The Bannered Mare") resolves to its outside door. An NPC who is inside that very place
    when the trip starts (they live or work there, or the meeting was arranged on the spot) has arrived.
    Without this they were sent to the outside door, usually never left, and a scheduled meeting was then
    called off as a failed departure, so the NPC "never showed up" at the place both were standing in.}
    ObjectReference inside = InsideAlready(slot, npc)
    If inside == None
        Return false
    EndIf
    Core.DebugMsg(npc.GetDisplayName() + " is already inside the destination -> arrived")
    ; Same bookkeeping as walking through the door: the anchor for waiting is the door on this side.
    PO3_SKSEFunctions.SetLinkedRef(npc, inside, Core.IntelEngine_TravelTarget)
    StorageUtil.SetFormValue(npc, "Intel_DestMarker", inside)
    OnArrival(slot, npc)
    Return true
EndFunction

Bool Function IsTheRoomItself(Int slot, Actor npc, ObjectReference dest)
    {A place reached only through other rooms (the Ragged Flagon, the Arcanaeum) is told by a door inside it: whoever is in that
    room is there, and the door leads away. They went out through it and waited on its far side, with the player sitting inside.
    "Upstairs" is a door of the room they are in as well, but that room does not carry the goal's name.}
    If !npc.IsInInterior() || dest.GetParentCell() != npc.GetParentCell() || Core.SlotTargetNames[slot] == ""
        Return false
    EndIf
    String room = IntelEngine.StringToLower(IntelEngine.GetNPCCurrentLocation(npc))
    String goal = IntelEngine.StringToLower(Core.SlotTargetNames[slot])
    ; (Said with an article the room's name does not have, "the Arch-Mage's Quarters", it is that room all the same.)
    If IntelEngine.StringContains(room, goal) || \
        (room != "" && IntelEngine.StringEndsWith(goal, room) && StringUtil.GetLength(goal) <= StringUtil.GetLength(room) + 4)
        Return true
    EndIf
    ; An inner door at the named destination leads back out. Compare cell IDs
    ; when a qualifier, localized alias or article made the strings differ.
    Cell targetRoom = IntelEngine_Speech.QualifiedRoom(goal)
    Return targetRoom != None && targetRoom == npc.GetParentCell()
EndFunction

Function CheckForArrival(Int slot, Actor npc)
    ObjectReference dest = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
    If dest == None
        Core.DebugMsg("Slot " + slot + ": No destination marker")
        Return
    EndIf

    ; Check if NPC reached an intermediate waypoint (Layer B redirect)
    If Core.CheckWaypointArrival(slot, npc, dest)
        Return
    EndIf

    ; Max Z difference to consider NPC on the same floor as a non-door target.
    ; Matches C++ FindFurnitureAbove minZDiff — one floor is typically 200-400 units.
    Float floorZTolerance = 150.0

    If npc.Is3DLoaded() && dest.Is3DLoaded()
        ; Both loaded — use precise distance check
        Float dist = npc.GetDistance(dest)
        If dist <= Core.ARRIVAL_DISTANCE
            ; Check if destination is a door with teleport data (semantic travel
            ; like "outside", "upstairs", "downstairs"). AI packages don't auto-
            ; activate doors, so we teleport the NPC through.
            ObjectReference doorDest = IntelEngine.GetDoorDestinationRef(dest)
            If doorDest != None && (IsTheRoomItself(slot, npc, dest) || StaysBefore(npc, dest))
                OnArrival(slot, npc)
            ElseIf doorDest != None && !Core.OnTheDoorstep(npc, dest)
                Return      ; 4.3: the player is looking on: up to the door first
            ElseIf doorDest != None
                Core.DebugMsg(npc.GetDisplayName() + " reached door, teleporting through")
                npc.MoveTo(doorDest)

                ; Update refs to the door in the new cell so post-arrival sandbox
                ; and approach-proximity checks work in the correct cell.
                PO3_SKSEFunctions.SetLinkedRef(npc, doorDest, Core.IntelEngine_TravelTarget)
                StorageUtil.SetFormValue(npc, "Intel_DestMarker", doorDest)

                ; Multi-hop: if target was "outside" but the door led to another
                ; interior (e.g. upstairs -> main floor), find the exterior door
                ; in the new cell and teleport through that too.
                If !IntelEngine.IsDoorExterior(dest)
                    String targetName = Core.SlotTargetNames[slot]
                    If IntelEngine.StringContains(IntelEngine.StringToLower(targetName), "outside")
                        TeleportToExterior(npc)
                    EndIf
                EndIf
                OnArrival(slot, npc)
            Else
                ; Non-door target (furniture/marker): verify NPC is on the same
                ; floor. Prevents false arrival when NPC stands below upper-floor
                ; furniture in same-cell interiors (e.g. Bannered Mare).
                Float zDiff = Math.Abs(dest.GetPositionZ() - npc.GetPositionZ())
                If zDiff <= floorZTolerance
                    OnArrival(slot, npc)
                Else
                    Core.DebugMsg(npc.GetDisplayName() + " within range but wrong floor (Z diff " + zDiff as Int + ")")
                    CheckIfStuck(slot, npc)
                EndIf
            EndIf
        Else
            CheckIfStuck(slot, npc)
        EndIf
        Return
    EndIf

    ; Off-screen: if both in the same interior cell, consider arrived.
    ; Interior cells are small enough that same-cell == close proximity.
    ; Without this check, off-screen NPCs that reach the correct cell
    ; would never be detected as arrived (3D never loads → distance
    ; check never runs). The game-time timeout is the final safety net.
    Cell npcCell = npc.GetParentCell()
    If npcCell != None && npcCell == dest.GetParentCell() && npcCell.IsInterior()
        ; Z-height check: same-cell multi-floor interiors (e.g. Bannered Mare)
        ; need Z proximity to confirm NPC is on the correct floor.
        Float zDiff = Math.Abs(dest.GetPositionZ() - npc.GetPositionZ())
        If zDiff <= floorZTolerance
            Core.DebugMsg(npc.GetDisplayName() + " reached destination cell (off-screen)")
            OnArrival(slot, npc)
            Return
        EndIf
        ; Wrong floor — fall through to HandleOffScreenTravel which will
        ; eventually MoveTo(dest), placing the NPC on the correct floor.
    EndIf

    ; NPC is on-screen — normal stuck detection + leapfrog recovery.
    ; Stuck detection only needs the NPC's position, not the destination 3D.
    If npc.Is3DLoaded()
        CheckIfStuck(slot, npc)
        Return
    EndIf

    ; NPC is off-screen — check estimated travel time and teleport if stationary
    If Core.HandleOffScreenTravel(slot, npc, dest)
        StepInside(slot, npc, dest)
        OnArrival(slot, npc)
    EndIf
EndFunction

Bool Function StaysBefore(Actor npc, ObjectReference doorway)
    {4.3: the home behind this door is not opened for them (IntelEngine_Doors): neither they nor the player belong there, or it
    takes a key, or a quest is using it. They wait before it, as a visitor does, and do not walk in.}
    If IntelEngine_Doors.WayAtGoal(npc, Game.GetPlayer(), doorway) >= 2
        Return false
    EndIf
    Core.DebugMsg(npc.GetDisplayName() + " waits before the door: it is not opened for them")
    Return true
EndFunction

Function StepInside(Int slot, Actor npc, ObjectReference dest)
    {A named building resolves to its outside door. Someone who walks there in view goes in through it (see
    CheckForArrival above); someone who got there unseen was left standing outside it, at Dragonsreach on the
    doorstep above the pond. Puts them on the far side of that door and makes it the place they wait at, the
    same bookkeeping as walking through. Nothing happens when the destination is not a door.}
    ObjectReference doorDest = IntelEngine.GetDoorDestinationRef(dest)
    If doorDest == None || IsTheRoomItself(slot, npc, dest)
        Return
    EndIf
    If StaysBefore(npc, dest)
        Core.SetAtDoor(npc, dest)      ; (before it: the door itself can stand in the wall)
        Return
    EndIf
    npc.MoveTo(doorDest)
    PO3_SKSEFunctions.SetLinkedRef(npc, doorDest, Core.IntelEngine_TravelTarget)
    StorageUtil.SetFormValue(npc, "Intel_DestMarker", doorDest)
    Core.DebugMsg(npc.GetDisplayName() + " arrived unseen -> through the door, as on foot")
    If !IntelEngine.IsDoorExterior(dest)
        String targetName = Core.SlotTargetNames[slot]
        If IntelEngine.StringContains(IntelEngine.StringToLower(targetName), "outside")
            TeleportToExterior(npc)
        EndIf
    EndIf
EndFunction

Function TeleportToExterior(Actor npc)
    {Scan current cell for an exterior door and teleport the NPC through it.
    Used for multi-hop "outside" travel when the first door led to an intermediate interior.}
    ObjectReference[] doors = IntelEngine.GetCellDoors(npc)
    Int d = 0
    While d < doors.Length
        If IntelEngine.IsDoorExterior(doors[d])
            ObjectReference extDest = IntelEngine.GetDoorDestinationRef(doors[d])
            If extDest != None
                Core.DebugMsg(npc.GetDisplayName() + " multi-hop: teleporting to exterior")
                npc.MoveTo(extDest)
                PO3_SKSEFunctions.SetLinkedRef(npc, extDest, Core.IntelEngine_TravelTarget)
                StorageUtil.SetFormValue(npc, "Intel_DestMarker", extDest)
                Return
            EndIf
        EndIf
        d += 1
    EndWhile
    Core.DebugMsg(npc.GetDisplayName() + " multi-hop: no exterior door found in cell")
EndFunction

Bool Function LeaveInteriorUnseen(Actor npc)
    {Put the NPC outside this building's door, as if they had walked out. The trip's destination and its
    linked ref are left alone (TeleportToExterior makes the door the destination).}
    ObjectReference[] doors = IntelEngine.GetCellDoors(npc)
    Int d = 0
    While d < doors.Length
        If IntelEngine.IsDoorExterior(doors[d])
            ObjectReference outside = IntelEngine.GetDoorDestinationRef(doors[d])
            If outside != None
                npc.MoveTo(outside)
                Return true
            EndIf
        EndIf
        d += 1
    EndWhile
    Return false
EndFunction

; Callback invoked by the C++ ProximityMonitor the instant the NPC enters
; arrival range. Routes through the normal CheckForArrival path so door
; teleporting, floor-Z verification, and state transitions all behave
; identically to the 3s poll's arrival branch.
Function OnProximityArrived(String slotStr)
    Int slot = slotStr as Int
    If slot < 0 || slot >= Core.MAX_SLOTS
        Return
    EndIf
    ; Only act for travel/assassination tasks still in the traveling state.
    Int taskState = Core.SlotStates[slot]
    String taskTypeStr = Core.SlotTaskTypes[slot]
    If taskState != 1 || (taskTypeStr != "travel" && taskTypeStr != "assassination")
        Return
    EndIf
    ReferenceAlias agentAlias = Core.GetAgentAlias(slot)
    If agentAlias == None
        Return
    EndIf
    Actor npc = agentAlias.GetActorReference()
    If npc == None || npc.IsDead()
        Return
    EndIf
    CheckForArrival(slot, npc)
EndFunction

; Slots whose arrival is being handled right now, one bit per slot. The state check below reads Core, and reading
; another script can hand the thread over: the door step and the 3 s poll both got past it before the first one
; set the state, so the arrival ran twice and the player was told "Uthgerd arrived at Drunken Huntsman" twice
; (2026-11-17). This is checked and set before any call that can hand the thread to another one.
Int ArrivingSlots = 0

Function OnArrival(Int slot, Actor npc)
    Int bit = 1
    Int k = 0
    While k < slot
        bit *= 2
        k += 1
    EndWhile
    If (ArrivingSlots / bit) % 2 == 1
        Return
    EndIf
    ArrivingSlots += bit
    HandleArrival(slot, npc)
    ArrivingSlots -= bit
EndFunction

Function HandleArrival(Int slot, Actor npc)
    ; Idempotency guard — C++ proximity fast path and Papyrus 3s poll can race.
    ; Only the first caller should run the arrival logic.
    If Core.SlotStates[slot] != 1
        Core.DebugMsg(npc.GetDisplayName() + " OnArrival skipped (state=" + Core.SlotStates[slot] + ")")
        Return
    EndIf
    ; Several callers get here after a wait or a teleport. If the slot changed hands meanwhile, state 1 is
    ; the new task's: running the arrival then gave this NPC a sandbox nothing would ever take away again
    ; and marked the other NPC's trip as arrived.
    If !Core.SlotHolds(slot, npc)
        Core.DebugMsg(npc.GetDisplayName() + " OnArrival skipped (slot " + slot + " is no longer theirs)")
        Return
    EndIf

    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)   ; (whose arrival this is: CalledOffMeanwhile)

    ; Proximity watch is no longer needed once we are past state 1.
    IntelEngine.DisarmProximityArrival(slot)

    String destination = Core.SlotTargetNames[slot]
    String taskType = Core.SlotTaskTypes[slot]
    If StorageUtil.GetStringValue(npc, "Intel_TaskOrigin") == "IntelEngine errand"
        ; A proximity callback may belong to an earlier use of this slot. The regular tick owns arrival.
        Return
    EndIf
    If (taskType != "travel" && taskType != "assassination") || CalledOffMeanwhile(npc, began)
        Return      ; (so may one that finds the same person in the same slot, on another kind of task by now)
    EndIf

    ; Assassination: assassin reached the leader — hand off to Battle for attack sequence
    ; Note: HandleAssassinArrival contains Utility.Wait (yields), so clear slot BEFORE
    ; calling it. CleanupManifestation handles remaining cleanup after the attack.
    If taskType == "assassination"
        Core.DebugMsg(npc.GetDisplayName() + " reached assassination target " + destination)
        Core.RemoveAllPackages(npc, true)
        npc.RemoveFromFaction(Core.IntelEngine_TaskFaction)
        Core.ClearSlot(slot, false)  ; free slot immediately — assassin is disposable
        Core.Battle.HandleAssassinArrival(npc, destination)
        return
    EndIf

    Core.DebugMsg(npc.GetDisplayName() + " arrived at " + destination)
    Bool isMeetingArrival = StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
    If !isMeetingArrival
        String notice = npc.GetDisplayName() + " arrived at " + destination
        notice = IntelEngine_Speech.PlainWay(notice, destination, npc)
        Core.NotifyPlayer(notice)
    EndIf

    ; Remove travel package — don't evaluate yet (sandbox applied immediately after,
    ; avoids a brief gap where NPC reverts to default AI)
    Core.RemoveIntelPackages(npc, false)

    ; Keep travel linked ref — points to the destination marker (or doorDest
    ; after door teleportation, updated in CheckForArrival/TeleportToExterior).
    ; SandboxNearPlayerPackage uses this ref for its sandbox location (200-unit radius).
    ; Clearing it here causes the NPC to fall back to their home location.
    ; The ref is cleaned up later in ClearSlot → ClearLinkedRefs.

    ; Apply tight sandbox at destination (linked ref = destination marker)
    ActorUtil.AddPackageOverride(npc, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)

    ; Off-screen: redirect linked ref to NPC itself before evaluating. The
    ; destination marker may be in an unloaded cell — the engine's sandbox
    ; procedure can't resolve that location, causing a null vtable crash
    ; (BGSProcedureSandbox, call [rax+0x4B8]). The NPC is already at the
    ; destination so self-ref gives an equivalent 200-unit sandbox radius.
    If !npc.Is3DLoaded()
        PO3_SKSEFunctions.SetLinkedRef(npc, npc as ObjectReference, Core.IntelEngine_TravelTarget)
    EndIf
    npc.EvaluatePackage()
    If CalledOffMeanwhile(npc, began, true)
        Return
    EndIf

    ; A scout spends one hour listening here. Never use a meeting's access,
    ; player-arrival narration or linger behavior for this task.
    If taskType == "travel" && StorageUtil.GetStringValue(npc, "Intel_TaskOrigin") == "IntelEngine scout"
        Core.SetStateOfTask(slot, npc, 2, began, Utility.GetCurrentGameTime() + 1.0 / 24.0)
        Return
    EndIf
    ; Ensure building access: if NPC is inside an interior, unlock door + remove trespass
    Core.EnsureBuildingAccess(npc)

    ; Calculate wait deadline NOW (at arrival, not at task creation)
    Bool isSelfMotivated = StorageUtil.GetIntValue(npc, "Intel_WaitForPlayer") != 1
    Float waitUntil = 0.0

    If isMeetingArrival
        ; Meetings: deadline is always meetingTime + timeout.
        ; If NPC arrives late and the deadline already passed, OnWaitTimeout
        ; fires on the next CheckWaiting cycle.
        Float meetingTime = StorageUtil.GetFloatValue(npc, "Intel_MeetingTime", 0.0)
        Float meetTimeout = StorageUtil.GetFloatValue(Game.GetPlayer(), "Intel_MeetingTimeoutHours", 5.0)
        ; They wait from when they are there. Counted from the hour of the meeting, a host who came after that hour
        ; and its wait was "too late" the moment they arrived and went home again, the player standing at the place:
        ; Delphine set out late (the player waited past the hour she was to leave) and never came (2026-12-10).
        waitUntil = MeetingWaitUntil(meetingTime, meetTimeout, Utility.GetCurrentGameTime())
    ElseIf isSelfMotivated
        ; Self-motivated: short linger at destination, no player expectation
        waitUntil = Utility.GetCurrentGameTime() + (SELF_MOTIVATED_LINGER_HOURS / 24.0)
    Else
        Float waitHours = StorageUtil.GetFloatValue(npc, "Intel_WaitHours")
        If waitHours <= 0.0
            waitHours = Core.GetDefaultWaitHours()
        EndIf
        waitUntil = Utility.GetCurrentGameTime() + (waitHours / 24.0)
    EndIf

    ; All that the greeting tells (OnPlayerArrived) is written down before the state that lets the look every three
    ; seconds find them waiting: with the player already there that look could come first, and it told a late host
    ; as one who was on time, and the player as the one who came second.
    Actor player = Game.GetPlayer()
    Cell playerCell = player.GetParentCell()
    ; Was the player there when they came? Then they arrive where the player is, however far across the room:
    ; Jenassa came into the Bannered Mare while the player stood at the bar, walked over, and the scene was told
    ; "Prisoner arrived at Bannered Mare where Jenassa was waiting" (2026-11-18). 1: indoors, so the player was
    ; there first (they came in through the door); 2: outdoors, where they may have walked there together.
    ; Forgotten if the player leaves. ArrivalLine says it.
    Int playerWasThere = 0
    If !isSelfMotivated && playerCell != None && npc.GetParentCell() == playerCell
        If playerCell.IsInterior()
            playerWasThere = 1
        ElseIf npc.GetDistance(player) < MEETING_PLAYER_PROXIMITY
            playerWasThere = 2
        EndIf
    EndIf
    Float arrivedAt = Utility.GetCurrentGameTime()
    If CalledOffMeanwhile(npc, began)
        Return
    EndIf
    If playerWasThere > 0
        StorageUtil.SetIntValue(npc, "Intel_PlayerWasThere", playerWasThere)
    EndIf
    If isMeetingArrival
        StorageUtil.SetFloatValue(npc, "Intel_MeetingNpcArrivalTime", arrivedAt)
        IntelEngine_API.PartnerMeeting(npc, "arrived")
        If playerWasThere > 0
            IntelEngine_API.PartnerMeeting(npc, "approaching")   ; (their hello comes first: StartApproachingPlayer)
        EndIf
    ElseIf !isSelfMotivated
        ; Player-directed GoToLocation: how long they waited.
        StorageUtil.SetFloatValue(npc, "Intel_TravelArrivalTime", arrivedAt)
    EndIf

    ; Update state: at_destination
    If !Core.SetStateOfTask(slot, npc, 2, began, waitUntil)
        Return
    EndIf

    If isMeetingArrival
        ; Scheduled meeting: NPC arrived at meeting spot to wait — no narration
        ; (avoids premature "arrived at" when player hasn't shown up yet)
        Core.DebugMsg(npc.GetDisplayName() + " arrived at meeting spot " + destination + " (waiting for player)")
    ElseIf isSelfMotivated
        ; Self-motivated: NPC went here for their own reasons, no wait tracking
        Core.DebugMsg(npc.GetDisplayName() + " arrived at " + destination + " (self-motivated)")
    Else
        Core.DebugMsg(npc.GetDisplayName() + " arrived at " + destination + " (waiting)")
    EndIf

    ; If NPC arrived at an exterior door but the player is inside that building,
    ; unlock the door and redirect the NPC toward the player so they walk through
    ; the door naturally (no teleport — preserves immersion and approach flow).
    If playerCell != None && playerCell.IsInterior() && npc.GetParentCell() != playerCell
        ObjectReference destRef = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
        If destRef != None
            ObjectReference doorDest = IntelEngine.GetDoorDestinationRef(destRef)
            ; Not for someone who set out from this very room: they were sent out of it ("get lost", "wait
            ; outside"), reached the door, and were walked straight back in to the player.
            If doorDest != None && doorDest.GetParentCell() == playerCell && (StorageUtil.GetFormValue(npc, "Intel_TravelFromCell") as Cell) != playerCell
                If !isSelfMotivated
                    StorageUtil.SetIntValue(npc, "Intel_PlayerWasThere", 1)   ; inside the building they came to
                EndIf
                ; Unlock the door so the NPC can walk through it. 4.3: one that stays locked for them they wait at.
                Int way = IntelEngine_Doors.OpenFor(playerCell.GetFormID(), npc, player)
                If way == 2
                    StorageUtil.SetIntValue(npc, "Intel_UnlockedHomeCellId", playerCell.GetFormID())
                EndIf
                If way > 0
                    ; Redirect sandbox/travel anchor to player — NPC will pathfind through the door
                    ComeThroughDoor(npc, began)
                    Core.DebugMsg(npc.GetDisplayName() + " redirected through door into " + destination + " (player is inside)")
                Else
                    Core.DebugMsg(npc.GetDisplayName() + " waits at the locked door of " + destination + " (player is inside)")
                EndIf
            EndIf
        EndIf
    EndIf

    ; If player is already in the same cell, handle immediately
    If npc.GetParentCell() == player.GetParentCell()
        If npc.Is3DLoaded() && player.Is3DLoaded() && npc.GetDistance(player) < 1000.0
            If StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
                ; Scheduled meeting — run the meeting flow (lateness, linger, etc.)
                OnPlayerArrived(slot, npc)
            ElseIf !ClaimPlayerArrival(slot, npc)
                Return      ; (the look every three seconds saw it first)
            ElseIf StorageUtil.GetIntValue(npc, "Intel_WaitForPlayer") == 1
                ; Player-directed travel, the player there when they arrive: maybe they came together, maybe the
                ; player was there first (Brenuin "arrived together with" a player who had been waiting inside for
                ; a minute and a half, 2026-11-17). Only what is true.
                Core.SendTaskNarration(npc, ArrivalLine(npc, destination), player)
                If IsStayAtDestination(destination)
                    StartStayAtDestLinger(slot, npc)
                Else
                    StartTravelLinger(slot, npc)
                EndIf
            Else
                ; Self-motivated — player just happens to be here, sandbox quietly
                StartStayAtDestLinger(slot, npc)
            EndIf
            Return
        EndIf
    EndIf
EndFunction

String Function ArrivalLine(Actor npc, String destination)
    {The scene line for an NPC who arrives where the player already is. Indoors the player was there first, and it
    is said in so many words: "arrived at the Drunken Huntsman, where Prisoner is" was read as the player coming
    second (Brenuin: "Got here before you, like I said", 2026-11-18). Outdoors they may have walked there together,
    so it says only that both are there.}
    String npcName = npc.GetDisplayName()
    String playerName = Game.GetPlayer().GetDisplayName()
    If StorageUtil.GetIntValue(npc, "Intel_PlayerWasThere") == 1
        Return IntelEngine_Speech.PlainWay(npcName + " arrived at " + destination + ". " + playerName + " was already there.", destination, npc)
    EndIf
    Return IntelEngine_Speech.PlainWay(npcName + " and " + playerName + " are both at " + destination + " now.", destination, npc)
EndFunction

Function ComeThroughDoor(Actor npc, Float began)
    {The NPC stands at the outside door of the building the player is in: walk to the player, through the
    door. Applied once. It used to be applied again on every monitoring pass (packages cleared, walk package
    added, re-evaluated every three seconds), so the walk was restarted before it got anywhere.}
    If StorageUtil.GetIntValue(npc, "Intel_MeetingApproaching") == 1
        Return
    EndIf
    PO3_SKSEFunctions.SetLinkedRef(npc, Game.GetPlayer() as ObjectReference, Core.IntelEngine_TravelTarget)
    Core.RemoveIntelPackages(npc, false)
    ActorUtil.AddPackageOverride(npc, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
    npc.EvaluatePackage()
    ; Same bookkeeping as the approach inside one cell, so the same code ends it.
    StorageUtil.SetIntValue(npc, "Intel_MeetingApproaching", 1)
    StorageUtil.SetFloatValue(npc, "Intel_ApproachStartX", npc.GetPositionX())
    StorageUtil.SetFloatValue(npc, "Intel_ApproachStartY", npc.GetPositionY())
    StorageUtil.SetIntValue(npc, "Intel_ApproachTick", 0)
    CalledOffMeanwhile(npc, began, true)
EndFunction

; How long a question "may I go?" can be up at the most: what they say first, the window's minute, and some room.
Float Property LEAVE_ASKED_SECONDS = 150.0 AutoReadOnly

Bool Function TalkGoesOn(Actor npc)
    {Are the player and this visitor still talking? In dialogue with the player or speaking this moment (as
    before), or, with the player still by them, lines between the two in the last minutes (IntelEngine_Speech.
    TalkAlive, real seconds). Only the first was asked, at a look every few seconds: between two lines of a talk
    with a language model (the player writes, the answer is made) nobody is "speaking", and the visit ran out.}
    If Core.IsTalkingWithPlayer(npc)
        Return true
    EndIf
    Actor player = Game.GetPlayer()
    If npc == None || !npc.Is3DLoaded() || !player.Is3DLoaded()
        Return false
    EndIf
    If !InSameRoomAsPlayer(npc) && npc.GetDistance(player) > Core.LINGER_RELEASE_DISTANCE
        Return false
    EndIf
    Return IntelEngine_Speech.TalkAlive(npc)
EndFunction

Bool Function LingerTimeIsUp(Actor npc, Float currentTime)
    {The linger's own clock. It ends the visit after a wait or sleep, and when the player stays around
    without another word. It never ends it in the middle of a conversation: the NPC used to walk off one
    game hour after the meeting began (three minutes at the default timescale), whatever was being said, and
    later still at the longest a visit lasts, in the middle of a sentence (the user, 2026-12-14: "The meeting
    should never end while still talking to one another"). A talk that goes on keeps them whatever any clock says.
    When the time is up the caller asks MayTakeLeave before anybody walks off.}
    Float lingerDeadline = StorageUtil.GetFloatValue(npc, "Intel_MeetingLingerDeadline", 999999.0)
    ; The longest a visit lasts without the player's word (set on the first look, so every kind of linger has it).
    Float lingerCap = StorageUtil.GetFloatValue(npc, "Intel_MeetingLingerCap", 0.0)
    If lingerCap <= 0.0
        lingerCap = currentTime + Core.LINGER_VISIT_MAX_HOURS / 24.0
        StorageUtil.SetFloatValue(npc, "Intel_MeetingLingerCap", lingerCap)
    EndIf
    ; Only a conversation the player is part of keeps them (Core.IsTalkingWithPlayer says why).
    If TalkGoesOn(npc)
        Float stayUntil = currentTime + LINGER_AFTER_TALK_HOURS / 24.0
        If lingerDeadline < stayUntil
            StorageUtil.SetFloatValue(npc, "Intel_MeetingLingerDeadline", stayUntil)
        EndIf
        Return false
    EndIf
    Return currentTime > lingerCap || currentTime > lingerDeadline
EndFunction

Bool Function MayTakeLeave(Actor npc)
    {Their time with the player is up and the player has not walked away. Nobody leaves somebody who stands with
    them without a word: they say that they are about to go, and the player may ask them to stay, which sets their
    clocks anew (the user, 2026-12-14: "a popup should appear telling the player that the other party wishes to end
    the meeting and head back and the player either allows it or chooses for them to stay, making their cooldown
    reset"). True when they may go now: the player let them, gave no answer, or is not there to be asked. Asked in
    a thread of its own (OnLingerLeave): this is the look that minds everybody who waits, and a window stays up for
    a minute. Intel_LingerLeave: 1 the question is up, 2 they may go.}
    Int asked = StorageUtil.GetIntValue(npc, "Intel_LingerLeave")
    If asked == 2
        Return true
    EndIf
    If asked == 1
        ; The question is up. One that has been up longer than its window can be (a load took the thread that asks,
        ; or the game's clock of real seconds started over) is no answer: they go, as when nobody answers.
        Float askedAt = StorageUtil.GetFloatValue(npc, "Intel_LingerLeaveAt")
        Float nowReal = Utility.GetCurrentRealTime()
        Return askedAt <= 0.0 || nowReal < askedAt || nowReal - askedAt > LEAVE_ASKED_SECONDS
    EndIf
    Actor player = Game.GetPlayer()
    If !npc.Is3DLoaded() || !player.Is3DLoaded() || player.IsInCombat() || npc.IsInCombat()
        Return true
    EndIf
    If !InSameRoomAsPlayer(npc) && npc.GetDistance(player) > Core.LINGER_RELEASE_DISTANCE
        Return true
    EndIf
    If StorageUtil.GetIntValue(npc, "Intel_StayAtDest") == 1 && StorageUtil.GetIntValue(npc, "Intel_WaitForPlayer") != 1
        Return true        ; here on their own business, not with the player: nothing to ask
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_LingerLeave", 1)
    StorageUtil.SetFloatValue(npc, "Intel_LingerLeaveAt", Utility.GetCurrentRealTime())
    RegisterForModEvent("IntelEngine_LingerLeave", "OnLingerLeave")
    Int handle = ModEvent.Create("IntelEngine_LingerLeave")
    If handle == 0
        StorageUtil.UnsetIntValue(npc, "Intel_LingerLeave")
        StorageUtil.UnsetFloatValue(npc, "Intel_LingerLeaveAt")
        Return true
    EndIf
    ModEvent.PushForm(handle, npc)
    ModEvent.Send(handle)
    Return false
EndFunction

Event OnLingerLeave(Form akWho)
    {They say it in their own words; then the player answers, by the window or by saying it to them.}
    Actor npc = akWho as Actor
    If npc == None || StorageUtil.GetIntValue(npc, "Intel_LingerLeave") != 1
        Return
    EndIf
    Actor player = Game.GetPlayer()
    String npcName = npc.GetDisplayName()
    String playerName = player.GetDisplayName()
    Core.SendTaskNarration(npc, npcName + " has stayed a while with " + playerName + " and is about to head back to their own business, and says so to " + playerName + ".", player)
    Utility.Wait(1.5)
    String answer = Core.ShowChoice(npcName, "Taking leave", npcName + " is about to head back.", "Stay a while longer", "Go well", "", 0.0, npc)
    If StorageUtil.GetIntValue(npc, "Intel_LingerLeave") != 1
        Return        ; the visit ended another way meanwhile (the player walked off, a new task)
    EndIf
    If answer == "Stay a while longer"
        Float now = Utility.GetCurrentGameTime()
        StorageUtil.SetFloatValue(npc, "Intel_MeetingLingerDeadline", now + 1.0 / 24.0)
        StorageUtil.SetFloatValue(npc, "Intel_MeetingLingerCap", now + Core.LINGER_VISIT_MAX_HOURS / 24.0)
        StorageUtil.UnsetIntValue(npc, "Intel_LingerLeave")
        StorageUtil.UnsetFloatValue(npc, "Intel_LingerLeaveAt")
        Core.SendTaskNarration(npc, playerName + " asked " + npcName + " to stay a while longer, and " + npcName + " stays.", player)
    Else
        StorageUtil.SetIntValue(npc, "Intel_LingerLeave", 2)
    EndIf
EndEvent

Function CheckWaiting(Int slot, Actor npc)
    ; slot -1: one who waits at their meeting without a slot (B3), looked after by CheckParkedWaiters with this same code.
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)   ; (first: whose wait this look is at)
    If StorageUtil.GetIntValue(npc, "Intel_State", -1) != 2
        Return      ; (called off, or on their way to something else, since the slot was looked up)
    EndIf
    Actor player = Game.GetPlayer()
    Float currentTime = Utility.GetCurrentGameTime()
    Float deadline = WaitDeadline(slot, npc)
    If slot >= 0 && StorageUtil.GetStringValue(npc, "Intel_TaskOrigin") == "IntelEngine scout"
        If currentTime >= deadline && Core.SlotHolds(slot, npc) && Core.SlotStates[slot] == 2
            If IntelEngine_API.GatherNews(npc)
                StorageUtil.SetStringValue(npc, "Intel_Result", "Asked around")
            Else
                StorageUtil.SetStringValue(npc, "Intel_Result", "No report")
            EndIf
            If Core.SlotHolds(slot, npc) && Core.SlotStates[slot] == 2
                Core.ClearSlotRestoreFollower(slot, npc)
            EndIf
        EndIf
        Return
    EndIf
    ; Phase: Post-meeting linger (player already met NPC, NPC hanging around)
    If StorageUtil.GetIntValue(npc, "Intel_MeetingLingering") == 1
        If ProcessLingerProximity(slot, npc, began)
            If !CalledOffMeanwhile(npc, began)
                CompleteMeeting(slot, npc, began)
            EndIf
        ElseIf LingerTimeIsUp(npc, currentTime) && MayTakeLeave(npc) && !CalledOffMeanwhile(npc, began)
            CompleteMeeting(slot, npc, began, false)
        Else
            MeetingWord(npc, began)
        EndIf
        Return
    EndIf

    ; Phase: Travel linger (GoToLocation — NPC arrived, player nearby, sandboxing near player)
    If StorageUtil.GetIntValue(npc, "Intel_TravelLingering") == 1
        If ProcessLingerProximity(slot, npc, began) || (LingerTimeIsUp(npc, currentTime) && MayTakeLeave(npc))
            If !CalledOffMeanwhile(npc, began)
                CompleteTravelLinger(slot, npc, began)
            EndIf
        EndIf
        Return
    EndIf

    ; Check if player is right next to NPC
    Bool playerNearby = false
    If npc.Is3DLoaded() && player.Is3DLoaded()
        If npc.GetDistance(player) < 1000.0
            playerNearby = true
        EndIf
    ElseIf npc.GetParentCell() == player.GetParentCell()
        ; Both off-screen in same interior cell — treat as nearby
        If npc.GetParentCell().IsInterior()
            playerNearby = true
        EndIf
    EndIf

    If StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
        playerNearby = CanKeepMeeting(npc, player)
    EndIf
    If playerNearby
        OnPlayerArrived(slot, npc)
        Return
    EndIf

    ; Smart approach — if player is near the destination but not right next to NPC,
    ; walk toward them. Self-motivated NPCs stay put (they're here for themselves, not the player).
    Bool isWaitingForPlayer = StorageUtil.GetIntValue(npc, "Intel_WaitForPlayer") == 1 || StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
    If !isWaitingForPlayer
        ; Log once per NPC so we know if waitForPlayer=0 is the reason approach/narration doesn't fire
        If StorageUtil.GetIntValue(npc, "Intel_SelfMotivatedLogged") != 1
            StorageUtil.SetIntValue(npc, "Intel_SelfMotivatedLogged", 1)
            Core.DebugMsg(npc.GetDisplayName() + " at destination (self-motivated, waitForPlayer=0) - no approach/narration")
        EndIf
    EndIf
    If isWaitingForPlayer
        ObjectReference destMarker = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
        Bool playerNearDest = false
        Bool comingThroughDoor = false
        Bool shutOut = false

        If destMarker != None
            If player.GetParentCell() == destMarker.GetParentCell()
                If player.Is3DLoaded() && destMarker.Is3DLoaded()
                    playerNearDest = player.GetDistance(destMarker) < MEETING_PLAYER_PROXIMITY
                Else
                    ; Same cell but 3D not loaded — only trust for interior cells
                    Cell destCell = destMarker.GetParentCell()
                    If destCell != None && destCell.IsInterior()
                        playerNearDest = true
                    EndIf
                EndIf
            Else
                ; Player might be inside a building whose exterior door is the destination.
                ; NPC is outside at the exterior door, player is inside.
                ; Unlock door and redirect NPC to walk through naturally.
                Cell pCell = player.GetParentCell()
                If pCell != None && pCell.IsInterior()
                    ObjectReference doorDest = IntelEngine.GetDoorDestinationRef(destMarker)
                    If doorDest != None && doorDest.GetParentCell() == pCell && (StorageUtil.GetFormValue(npc, "Intel_TravelFromCell") as Cell) != pCell
                        If npc.GetParentCell() != pCell && StorageUtil.GetIntValue(npc, "Intel_MeetingApproaching") != 1
                            Int way = IntelEngine_Doors.OpenFor(pCell.GetFormID(), npc, player)
                            If way == 2
                                StorageUtil.SetIntValue(npc, "Intel_UnlockedHomeCellId", pCell.GetFormID())
                            EndIf
                            shutOut = way == 0       ; 4.3: they wait at a door that stays locked for them
                            If !shutOut
                                ; Redirect toward player — NPC will pathfind through unlocked door
                                ComeThroughDoor(npc, began)
                                Core.DebugMsg(npc.GetDisplayName() + " redirected through door into " + WaitPlace(slot, npc) + " (player entered building)")
                            EndIf
                        EndIf
                        ; Still outside and on the way in, or already through the door and walking up to the
                        ; player: either way the walk goes on (the branch below would call it off).
                        comingThroughDoor = !shutOut
                        ; Don't set playerNearDest — NPC is still outside walking through door.
                        ; CheckWaiting will detect proximity once NPC enters the cell.
                    EndIf
                EndIf
            EndIf
        EndIf

        If playerNearDest
            ; Player is near the destination — NPC should walk toward them
            ; (skip for stay-at-dest — NPC stays put, playerNearby handles arrival)
            ; GUARD: Never approach across cell boundaries (loading screens).
            ; NPC stays put until the player enters their cell — playerNearby handles that.
            Bool sameCell = npc.GetParentCell() == player.GetParentCell()
            If sameCell && !IsStayAtDestination(WaitPlace(slot, npc))
                If StorageUtil.GetIntValue(npc, "Intel_MeetingApproaching") != 1
                    ; Only start approach if NPC is visible — avoids ghost notifications
                    If npc.Is3DLoaded()
                        StartApproachingPlayer(slot, npc, began)
                    EndIf
                Else
                    CheckMeetingApproach(slot, npc)
                EndIf
            EndIf
            Return  ; Don't timeout while player is nearby
        ElseIf !comingThroughDoor
            ; Player left the area — stop approaching and return to destination sandbox
            If player.GetParentCell() != npc.GetParentCell() || !npc.Is3DLoaded()
                StorageUtil.UnsetIntValue(npc, "Intel_PlayerWasThere")   ; when they come back, it is they who arrive
            EndIf
            If StorageUtil.GetIntValue(npc, "Intel_MeetingApproaching") == 1
                StopApproachingPlayer(npc)
                ; Restore sandbox at destination (not player)
                ObjectReference destMarker2 = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
                ; A sandbox around a marker that is not loaded crashes the engine (see OnArrival).
                If destMarker2 == None || !npc.Is3DLoaded() || !destMarker2.Is3DLoaded()
                    destMarker2 = npc
                EndIf
                PO3_SKSEFunctions.SetLinkedRef(npc, destMarker2, Core.IntelEngine_TravelTarget)
                ActorUtil.AddPackageOverride(npc, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
                npc.EvaluatePackage()
                If CalledOffMeanwhile(npc, began, true)
                    Return
                EndIf
            EndIf
        EndIf
    EndIf

    ; Check deadline
    If currentTime >= deadline && !CalledOffMeanwhile(npc, began)
        OnWaitTimeout(slot, npc, began)
    EndIf
EndFunction

Bool Function InMeetingArea(ObjectReference who, ObjectReference anchor)
    Cell placeCell = anchor.GetParentCell()
    Cell whoCell = who.GetParentCell()
    If placeCell == None || whoCell == None
        Return false
    EndIf
    If placeCell.IsInterior() || whoCell.IsInterior()
        Return whoCell == placeCell
    EndIf
    Return who.GetWorldSpace() == anchor.GetWorldSpace() && who.GetDistance(anchor) <= MEETING_PLAYER_PROXIMITY
EndFunction

Bool Function CanKeepMeeting(Actor npc, Actor player)
    If !npc.Is3DLoaded() || !player.Is3DLoaded() || npc.IsDead() || npc.GetDistance(player) >= 1000.0
        Return false
    EndIf
    ObjectReference anchor = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
    If anchor == None
        Return false
    EndIf
    ; The stored destination is normally updated to the inside reference on arrival. A host already
    ; inside can still have the outside entrance stored, so use the linked interior in that case.
    If npc.IsInInterior() && anchor.GetParentCell() != npc.GetParentCell()
        ObjectReference inside = IntelEngine.GetDoorDestinationRef(anchor)
        If inside != None && inside.GetParentCell() == npc.GetParentCell()
            anchor = inside
        EndIf
    EndIf
    Return InMeetingArea(npc, anchor) && InMeetingArea(player, anchor)
EndFunction

Float Function MeetingPlayerDelay(Int presentAtArrival, Float meetingAt, Float nowAt)
    ; If the player was already here the walk to greet them is not a wait.
    ; CheckWaiting clears the mark when they leave. We cannot infer the
    ; player's exact arrival time from the moment the two start talking.
    If presentAtArrival > 0
        Return 0.0
    EndIf
    Return (nowAt - meetingAt) * 24.0
EndFunction

String Function MeetingDelayWords(Float delayHours)
    If delayHours < 0.025
        Return "a moment"
    ElseIf delayHours < 0.99
        Return "about " + ((delayHours * 60.0 + 0.5) as Int) + " minutes"
    ElseIf delayHours < 1.5
        Return "about an hour"
    EndIf
    Return "about " + ((delayHours + 0.5) as Int) + " hours"
EndFunction

Bool Function ClaimPlayerArrival(Int slot, Actor npc)
    {The player and somebody who waits for them have met: true for whoever sees it first, once in a task. The arrival
    itself, the look every three seconds and the last steps towards the player can all see it in the same moment, and
    each of them greeted the player: "Mikael met you at The Bannered Mare" twice, with two outcomes and two scenes (a
    test game, 2026-12-23). Which task it was is told by when it was given, so that the next meeting with the same
    person has its own. The last reading and the writing go together, with no call to anything else in between.}
    If !StillAtDestination(slot, npc) || (slot >= 0 && !Core.SlotHolds(slot, npc))
        Return false
    EndIf
    Float task = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
    If StorageUtil.GetIntValue(npc, "Intel_State", -1) != 2 || StorageUtil.GetFloatValue(npc, "Intel_MetPlayerIn", -2.0) == task
        Return false
    EndIf
    StorageUtil.SetFloatValue(npc, "Intel_MetPlayerIn", task)
    Return true
EndFunction

Bool Function CalledOffMeanwhile(Actor npc, Float began, Bool putOn = false)
    {Is the task over that this look or arrival began with (told by when it was given: Intel_TaskAllocatedAt)?
    A look takes several frames, and so does a greeting: every scene and every notice in it. Asked before something is put
    on them and once more after it (putOn): Core.ReleaseAgent takes Intel_State off first of all and only then what they
    carry, so whatever came too late for it comes off again here. The same as NPCTasks.LeadIsOver for a lead.}
    If StorageUtil.GetIntValue(npc, "Intel_State", -1) >= 1 && StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == began
        Return false
    EndIf
    If putOn
        StorageUtil.UnsetIntValue(npc, "Intel_MeetingLingering")
        StorageUtil.UnsetIntValue(npc, "Intel_TravelLingering")
        StorageUtil.UnsetIntValue(npc, "Intel_StayAtDest")
        StorageUtil.UnsetIntValue(npc, "Intel_MeetingLingerApproaching")
        StorageUtil.UnsetFloatValue(npc, "Intel_MeetingLingerDeadline")
        StorageUtil.UnsetFloatValue(npc, "Intel_MeetingMetAt")
        ForgetApproach(npc)
        If StorageUtil.GetIntValue(npc, "Intel_LingerPhase", 0) == 0
            Core.TakeOffLate(npc)
        EndIf
    EndIf
    Return true
EndFunction

Function ForgetApproach(Actor npc)
    {What the last steps over to the player have noted down (StartApproachingPlayer), and no order of theirs.}
    StorageUtil.UnsetIntValue(npc, "Intel_MeetingApproaching")
    StorageUtil.UnsetFloatValue(npc, "Intel_ApproachStartX")
    StorageUtil.UnsetFloatValue(npc, "Intel_ApproachStartY")
    StorageUtil.UnsetIntValue(npc, "Intel_ApproachTick")
    StorageUtil.UnsetIntValue(npc, "Intel_ApproachStuckNarrated")
EndFunction

Function OnPlayerArrived(Int slot, Actor npc)
    Actor player = Game.GetPlayer()
    Bool scheduled = StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
    If scheduled && (!CanKeepMeeting(npc, player) || StorageUtil.GetIntValue(npc, "Intel_MeetingLingering") == 1)
        Return
    EndIf
    String npcName = npc.GetDisplayName()
    String playerName = player.GetDisplayName()
    String destination = WaitPlace(slot, npc)
    If !ClaimPlayerArrival(slot, npc)
        Return
    EndIf
    ; (Read at once: when the meeting is called off in the next moment, these are gone.)
    Float began = StorageUtil.GetFloatValue(npc, "Intel_MetPlayerIn", -2.0)
    Float meetingGameTime = StorageUtil.GetFloatValue(npc, "Intel_MeetingTime")
    Float npcArrivalTime = StorageUtil.GetFloatValue(npc, "Intel_MeetingNpcArrivalTime", 0.0)
    String meetDest = StorageUtil.GetStringValue(npc, "Intel_MeetingDest")
    Int presentAtArrival = StorageUtil.GetIntValue(npc, "Intel_PlayerWasThere")
    ; Their last steps over to the player end here. The walk itself stays on until what follows puts something in its
    ; place: taken off first, they stood there with no order at all when the greeting had to wait for the next look.
    ForgetApproach(npc)

    Core.DebugMsg(npcName + ": Player arrived")

    If scheduled
        ; === Scheduled meeting: lateness awareness + linger ===
        Float currentGameTime = Utility.GetCurrentGameTime()
        If meetDest == ""
            meetDest = destination
        EndIf

        npc.SetLookAt(player)

        ; Calculate lateness for both parties
        Float playerHoursLate = MeetingPlayerDelay(presentAtArrival, meetingGameTime, currentGameTime)
        Float npcHoursLate = 0.0
        If npcArrivalTime > 0.0
            npcHoursLate = (npcArrivalTime - meetingGameTime) * 24.0
        EndIf

        ; Determine outcome using grace period tolerance (DRY)
        String outcome = "success"
        String npcLateness = "on_time"
        If npcArrivalTime > 0.0
            npcLateness = Core.DetermineLatenessOutcome(npcArrivalTime, meetingGameTime)
        EndIf
        String playerLateness = "on_time"
        If playerHoursLate > 0.0
            playerLateness = Core.DetermineLatenessOutcome(currentGameTime, meetingGameTime)
        EndIf

        If CalledOffMeanwhile(npc, began)
            Return
        EndIf
        If npcLateness == "late"
            ; NPC was significantly late getting to the meeting spot
            outcome = "npc_arrived_late"
            StorageUtil.SetFloatValue(npc, "Intel_MeetingLateHours", npcHoursLate)
            ; Who was there first, as it happened: Mikael, held three hours by his songs, reached the inn before
            ; the player did, and the scene was told the player "was already waiting" (2026-11-18).
            If presentAtArrival > 0
                Core.SendTaskNarration(npc, IntelEngine_Speech.PlainWay(npcName + " arrived at " + meetDest + " " + MeetingDelayWords(npcHoursLate) + " late. " + playerName + " was already waiting.", meetDest, npc), player)
            Else
                Core.SendTaskNarration(npc, IntelEngine_Speech.PlainWay(npcName + " arrived at " + meetDest + " " + MeetingDelayWords(npcHoursLate) + " late, and " + playerName + " came later still.", meetDest, npc), player)
            EndIf
            Core.DebugMsg(npcName + ": NPC was " + MeetingDelayWords(npcHoursLate) + " late to meeting")
        ElseIf playerLateness == "late"
            ; Player is significantly late (beyond grace period)
            outcome = "player_late"
            StorageUtil.SetFloatValue(npc, "Intel_MeetingLateHours", playerHoursLate)
            Core.SendTaskNarration(npc, IntelEngine_Speech.PlainWay(npcName + " waited at " + meetDest + " for " + playerName + " who arrived " + MeetingDelayWords(playerHoursLate) + " late.", meetDest, npc), player)
            Core.DebugMsg(npcName + ": Player " + MeetingDelayWords(playerHoursLate) + " late to meeting")
        ElseIf playerHoursLate > 0.25
            ; Player is slightly late (within grace period but >15 min) - minor note
            outcome = "player_slightly_late"
            Core.SendTaskNarration(npc, IntelEngine_Speech.PlainWay(npcName + " was waiting at " + meetDest + " for " + playerName + " who arrived a bit late, but they met as planned.", meetDest, npc), player)
            Core.DebugMsg(npcName + ": Player slightly late to meeting")
        Else
            ; On time or early
            Core.SendTaskNarration(npc, IntelEngine_Speech.PlainWay(npcName + " met " + playerName + " at " + meetDest + " as agreed.", meetDest, npc), player)
            Core.DebugMsg(npcName + ": Player on time to meeting")
        EndIf

        If CalledOffMeanwhile(npc, began)
            Return
        EndIf
        ; The meeting has happened. A task given during the linger that follows replaced it in the NPC's own
        ; history as "Attempted a task involving Drunken Huntsman" (Mikael, 2026-11-18): it is done from here.
        StorageUtil.SetStringValue(npc, "Intel_Result", "player_arrived")
        ; Store structured outcome for prompts
        Core.StoreMeetingOutcome(npc, outcome, meetDest)

        Core.NotifyPlayer(npcName + " met you at " + meetDest)

        ; Start linger — NPC stays nearby for a while instead of leaving immediately
        StartMeetingLinger(slot, npc)
    Else
        ; === Regular travel ===
        npc.SetLookAt(player)

        If StorageUtil.GetIntValue(npc, "Intel_WaitForPlayer") == 1
            ; Player-directed: context-aware arrival narration with wait tracking
            Float arrivalTime = StorageUtil.GetFloatValue(npc, "Intel_TravelArrivalTime", 0.0)
            Float waitHours = 0.0
            If arrivalTime > 0.0
                waitHours = (Utility.GetCurrentGameTime() - arrivalTime) * 24.0
            EndIf

            ; One who came along with someone else's party is not greeted on their own: each member's own
            ; "arrived where X was waiting" made the leader start the same talk twice (Ysolda offered the same
            ; deal twice in a row, 2026-11-17). They hear of it; the leader speaks.
            Actor partyLeader = StorageUtil.GetFormValue(npc, "Intel_PartyLeader") as Actor
            If partyLeader != None && partyLeader != npc && partyLeader.Is3DLoaded() && partyLeader.GetDistance(npc) < 2000.0
                Core.SendTransientEvent(npc, player, IntelEngine_Speech.PlainWay(playerName + " arrived at " + destination + " where " + npcName \
                    + " was waiting with " + partyLeader.GetDisplayName() + ".", destination, npc))
            ElseIf StorageUtil.GetIntValue(npc, "Intel_PlayerWasThere") > 0
                Core.SendTaskNarration(npc, ArrivalLine(npc, destination), player)
            ElseIf waitHours > 2.0
                Core.SendTaskNarration(npc, IntelEngine_Speech.PlainWay(playerName + " finally arrived at " \
                    + destination + ". " + npcName + " had been waiting for a long time.", destination, npc), player)
            Else
                Core.SendTaskNarration(npc, IntelEngine_Speech.PlainWay(playerName + " arrived at " + destination \
                    + " where " + npcName + " was waiting.", destination, npc), player)
            EndIf

            If IsStayAtDestination(destination)
                StartStayAtDestLinger(slot, npc)
            Else
                StartTravelLinger(slot, npc)
            EndIf
        Else
            ; Self-motivated: NPC is here for their own reasons, no waiting narration
            ; SkyrimNet handles natural dialogue via the NPC's travel fact in their bio
            StartStayAtDestLinger(slot, npc)
        EndIf
    EndIf
EndFunction

Function OnWaitTimeout(Int slot, Actor npc, Float began)
    String destination = WaitPlace(slot, npc)
    Actor player = Game.GetPlayer()
    String npcName = npc.GetDisplayName()

    Core.DebugMsg(npcName + ": Wait timeout at " + destination)
    If CalledOffMeanwhile(npc, began)
        Return
    EndIf

    If StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
        ; === Scheduled meeting: store structured outcome for prompts ===
        String meetDest = StorageUtil.GetStringValue(npc, "Intel_MeetingDest")
        If meetDest == ""
            meetDest = destination
        EndIf

        ; Distinguish: NPC arrived after the timeout window, NPC was late but waited,
        ; or NPC was on time and player never showed up.
        Float meetingTime = StorageUtil.GetFloatValue(npc, "Intel_MeetingTime", 0.0)
        Float npcArrivalTime = StorageUtil.GetFloatValue(npc, "Intel_MeetingNpcArrivalTime", 0.0)
        Float meetTimeout = StorageUtil.GetFloatValue(player, "Intel_MeetingTimeoutHours", 5.0)
        Float meetDeadline = meetingTime + (meetTimeout / 24.0)

        If npcArrivalTime > meetDeadline
            ; NPC arrived after the window expired — NPC was too late
            ; (They came after the hour and its wait, and waited the whole wait from then: OnArrival.)
            StorageUtil.SetFloatValue(npc, "Intel_MeetingLateHours", (npcArrivalTime - meetingTime) * 24.0)
            Core.StoreMeetingOutcome(npc, "npc_late_player_no_show", meetDest)
            Core.NotifyPlayer(npcName + " arrived late to " + meetDest + " and eventually gave up waiting for you")
        Else
            ; NPC arrived within timeout — check if NPC was late to the meeting time itself
            Float npcLateHours = 0.0
            If npcArrivalTime > 0.0
                npcLateHours = (npcArrivalTime - meetingTime) * 24.0
            EndIf

            If npcLateHours > Core.MeetingGracePeriod
                ; NPC was late to the meeting time but within timeout window — waited for player
                StorageUtil.SetFloatValue(npc, "Intel_MeetingLateHours", npcLateHours)
                Core.StoreMeetingOutcome(npc, "npc_late_player_no_show", meetDest)
                Core.NotifyPlayer(npcName + " arrived late to " + meetDest + " and eventually gave up waiting for you")
            Else
                ; NPC was there on time, player never showed
                Core.StoreMeetingOutcome(npc, "player_no_show", meetDest)
                Core.NotifyPlayer(npcName + " got tired of waiting for you at " + meetDest)
            EndIf
        EndIf
    Else
        String notice = npcName + " left " + destination
        notice = IntelEngine_Speech.PlainWay(notice, destination, npc)
        Core.NotifyPlayer(notice)
    EndIf
    If CalledOffMeanwhile(npc, began)
        Return      ; (their slot may be another task's by now)
    EndIf

    ; Mark as timeout
    StorageUtil.SetStringValue(npc, "Intel_Result", "timeout")

    ; Clear slot but don't restore follower (they gave up)
    ; ClearSlot handles schedule cleanup (preserving future schedules)
    If slot >= 0
        Core.ClearSlot(slot, false)
    Else
        EndWaitWithoutSlot(npc)
    EndIf
    ; See CompleteMeeting: one with no routine of their own is walked home instead of staying for good.
    Core.ReleaseLinger(npc)
EndFunction

; =============================================================================
; STUCK DETECTION & RECOVERY
; =============================================================================

Function CheckIfStuck(Int slot, Actor npc)
    {Stuck detection dispatcher. Delegates to recovery strategies by severity.
    Status 0: moving normally. Status 1: soft recovery (nudge). Status 3: escalate
    (waypoint nav → multi-angle leapfrog → direct teleport).}

    If !npc.Is3DLoaded()
        Return
    EndIf

    ; Skip stuck detection while NPC is in dialogue or combat — stationary
    ; by design, not actually stuck. Reset the C++ counter so time spent
    ; talking/fighting doesn't accumulate toward a false stuck trigger.
    ; (A dialogue target alone does not count: SkyrimNet leaves it set for minutes. See Core.IsHeldByTalk.)
    ; A bard performing counts as talking for the whole song: his songs are ended first.
    If Core.ReleasePerformingBard(slot, npc)
        Return
    EndIf
    If npc.IsInCombat() || Core.IsHeldByTalk(npc)
        IntelEngine.ResetStuckSlot(slot, npc)
        Return
    EndIf
    ; Nor while the game has them doing something else (the bard's audience, a scene).
    If Core.HeldByAnotherPackage(slot, npc)
        Return
    EndIf

    Int status = IntelEngine.CheckStuckStatus(npc, slot, Core.STUCK_DISTANCE_THRESHOLD)
    If status == 0
        Return
    EndIf
    If Core.GoesThroughDoor(npc)
        IntelEngine.ResetStuckSlot(slot, npc)
        Return
    EndIf

    ObjectReference dest = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference

    If status == 1
        HandleSoftStuckRecovery(slot, npc, dest)
    ElseIf status == 3 && dest != None
        HandleLeapfrogRecovery(slot, npc, dest)
    EndIf
EndFunction

Function HandleSoftStuckRecovery(Int slot, Actor npc, ObjectReference dest)
    {Status 1: NPC hasn't moved enough. Nudge + re-pathfind.
    First occurrence narrates so NPC reacts in-character.}
    Int attempts = IntelEngine.GetStuckRecoveryAttempts(slot)
    Core.DebugMsg("Soft recovery " + attempts + " for " + npc.GetDisplayName())

    If attempts == 1
        TellHalt(npc)
    EndIf

    Core.SoftStuckRecovery(npc, slot, dest)
EndFunction

Function TellHalt(Actor npc)
    {Somebody on a trip or an errand (NPCTasks.CheckIfStuck) stands still and is set going again: said once a game day
    a person, and only of one who is there to be seen and is not talking. The stuck watch counts from one again after
    each last resort, so "felt their feet catch on something" was told over and over in one walk, of an obstacle nobody
    saw (the user's playthrough, December 2026). A mark later than now is from a later save and holds nothing back.}
    If npc == None || !npc.Is3DLoaded() || IntelEngine.IsActorTalking(npc)
        Return
    EndIf
    Float today = Utility.GetCurrentGameTime()
    Float told = StorageUtil.GetFloatValue(npc, "Intel_HaltToldAt", -10.0)
    If told <= today && today - told < 1.0
        Return
    EndIf
    StorageUtil.SetFloatValue(npc, "Intel_HaltToldAt", today)
    Core.SendTaskNarration(npc, npc.GetDisplayName() + " has come to a halt on the way and is setting off again.")
EndFunction

Function HandleLeapfrogRecovery(Int slot, Actor npc, ObjectReference dest)
    {Status 3: Escalated stuck. Layer B: waypoint nav. Layer C: multi-angle leapfrog.
    Progressive distance (200→500→1000→2000) keeps NPC visible to player.
    Consecutive attempts rotate ±30° to find passable terrain around mountains.}

    ; Layer B: Try location marker navigation (on-screen only).
    If Core.TryWaypointNavigation(slot, npc, dest)
        Return
    EndIf

    ; Layer C moves the NPC by a teleport. Not while the player is looking: the hop waits until they look
    ; away (this recovery step is not used up), and the travel time limit stays the last resort.
    If Core.PlayerCanSee(npc)
        Core.SoftStuckRecovery(npc, slot, dest)
        Return
    EndIf

    ; Indoors a leap of up to 2000 units in a straight line, two metres up, ends inside a wall or outside
    ; the building's shell. Out of sight, the NPC is put at the destination if it is in this cell, else
    ; outside the building's door, from where the road is open.
    If npc.IsInInterior()
        If dest.GetParentCell() == npc.GetParentCell()
            Core.DebugMsg(npc.GetDisplayName() + " stuck indoors, out of sight - placed at the destination")
            Int inRoom = Core.SetDownNear(npc, dest)
            If inRoom == 0
                Core.SoftStuckRecovery(npc, slot, dest)     ; (4.3: not where the player would see them appear)
                Return
            ElseIf inRoom < 0
                npc.MoveTo(dest)
            EndIf
        ElseIf LeaveInteriorUnseen(npc)
            Core.DebugMsg(npc.GetDisplayName() + " stuck indoors, out of sight - placed outside the door")
        EndIf
        If Core.SlotHolds(slot, npc)
            Package indoorPkg = Core.TravelPackageOn(npc, Core.GetTravelPackage(Core.SlotSpeeds[slot]))
            If indoorPkg
                ActorUtil.AddPackageOverride(npc, indoorPkg, Core.PRIORITY_TRAVEL, 1)
            EndIf
            npc.EvaluatePackage()
            IntelEngine.ResetStuckSlot(slot, npc)
        EndIf
        Return
    EndIf

    ; Layer C: Multi-angle leapfrog.
    ; C++ GetTeleportDistance returns descending values per attempt.
    ; We invert for Travel: ascending keeps NPC visible to player.
    Float descDist = IntelEngine.GetTeleportDistance(slot)

    ; First leapfrog — narrate so NPC tells player to go ahead
    If descDist >= 2000.0
        String destination = Core.SlotTargetNames[slot]
        Core.SendTaskNarration(npc, IntelEngine_Speech.PlainWay(npc.GetDisplayName() + " had trouble getting through and urged " \
            + Game.GetPlayer().GetDisplayName() + " to go on ahead to " + destination \
            + " while trying to find a way around.", destination, npc), Game.GetPlayer())
    EndIf

    ; Pick distance + angle based on attempt progression
    Float leapDist
    Float angle = 0.0
    If descDist >= 2000.0
        leapDist = LEAPFROG_NUDGE_DISTANCE
    ElseIf descDist >= 1000.0
        leapDist = LEAPFROG_MEDIUM_DISTANCE
        angle = LEAPFROG_ANGLE_CW
    ElseIf descDist >= 500.0
        leapDist = LEAPFROG_LARGE_DISTANCE
        angle = LEAPFROG_ANGLE_CCW
    Else
        leapDist = LEAPFROG_MAX_DISTANCE
    EndIf

    ; Calculate vector toward destination
    Float dx = dest.GetPositionX() - npc.GetPositionX()
    Float dy = dest.GetPositionY() - npc.GetPositionY()
    Float totalDist = Math.sqrt(dx * dx + dy * dy)

    If totalDist <= leapDist + Core.ARRIVAL_DISTANCE
        ; Close enough — teleport directly and arrive
        Core.DebugMsg("Stuck recovery: " + npc.GetDisplayName() + " close enough (" + totalDist + "u) - teleporting to dest")
        Int close = Core.SetDownNear(npc, dest)
        If close == 0
            Core.SoftStuckRecovery(npc, slot, dest)     ; (4.3: not where the player would see them appear)
            Return
        ElseIf close < 0
            npc.MoveTo(dest, 0.0, 0.0, 50.0)
        EndIf
        Core.DebugMsg(npc.GetDisplayName() + " arrived (placed at the destination by stuck recovery)")
        npc.EvaluatePackage()
        OnArrival(slot, npc)
    Else
        ; Leapfrog toward destination with optional angle rotation
        Float ratio = leapDist / totalDist
        Float offsetX = dx * ratio
        Float offsetY = dy * ratio

        If angle != 0.0
            Float cosA = Math.cos(angle)
            Float sinA = Math.sin(angle)
            Float rotX = offsetX * cosA - offsetY * sinA
            Float rotY = offsetX * sinA + offsetY * cosA
            offsetX = rotX
            offsetY = rotY
        EndIf

        ; 4.3: onto the ground there, and where the player does not see them appear (they fell from two metres up, on a slope from more).
        npc.SetAngle(0.0, 0.0, npc.GetAngleZ() + npc.GetHeadingAngle(dest) + angle)
        Float[] spot = IntelEngine_Speech.GroundBehind(npc, npc, 0.0 - leapDist)
        If spot.Length >= 3
            npc.MoveTo(npc, spot[0], spot[1], spot[2], false)
        ElseIf spot.Length > 0
            Core.SoftStuckRecovery(npc, slot, dest)
            Return
        Else
            ; (No ground is known there.) Z offset prevents sinking into terrain at mountain passes
            npc.MoveTo(npc, offsetX, offsetY, 200.0, false)
        EndIf

        ; Re-apply travel package from new position
        Int speed = Core.SlotSpeeds[slot]
        Package travelPkg = Core.GetTravelPackage(speed)
        If travelPkg
            ActorUtil.AddPackageOverride(npc, travelPkg, Core.PRIORITY_TRAVEL, 1)
        EndIf
        Utility.Wait(0.5)
        npc.EvaluatePackage()

        Core.DebugMsg(npc.GetDisplayName() + " leapfrogged " + leapDist + "u at " + angle + "° toward dest (" + (totalDist - leapDist) + "u remaining)")
    EndIf
EndFunction

; =============================================================================
; SCHEDULED MEETING — DEPARTURE DETECTION
;
; Ported from NPCTasks pattern. When a scheduled meeting NPC is dispatched,
; we track their starting position. After DEPARTURE_CHECK_CYCLES (~15s),
; we check if they actually moved. If not, soft recovery first, then escalate.
; =============================================================================

Float Function MeetingWaitUntil(Float meetingTime, Float timeoutHours, Float now)
    {Until when the host of a meeting waits at the place: the wait after the hour of the meeting, or after their own
    arrival when they came later than that hour.}
    Float from = meetingTime
    If now > from
        from = now
    EndIf
    Return from + timeoutHours / 24.0
EndFunction

Bool Function CheckMeetingDeparture(Int slot, Actor npc)
    {Returns true if departure failed and slot was handled (caller should return).
    Uses Core.CheckDepartureProgress for shared tick/position logic.}
    ; Not leaving because they are fighting, being spoken to or in the middle of a sentence is not a failed
    ; departure: the count starts again when they are free. It used to call the meeting off ("could not set
    ; out") fifteen seconds into a conversation that was going on when the hour came.
    ; (Really held by talk, that is: a dialogue target alone says nothing, see Core.IsHeldByTalk.)
    ; A bard performing counts as talking for the whole song: his songs are ended first.
    If Core.ReleasePerformingBard(slot, npc)
        Core.InitializeDepartureTracking(slot, npc)
        Return false
    EndIf
    If npc.IsInCombat() || Core.IsHeldByTalk(npc)
        Core.InitializeDepartureTracking(slot, npc)
        Return false
    EndIf
    ; Away from the player the position is only updated now and then. Their progress is the business of
    ; the off-screen estimate (HandleOffScreenTravel), which lets them arrive when the walk would be over,
    ; not fifteen seconds after they were sent.
    If !npc.Is3DLoaded()
        Return false
    EndIf
    Int status = Core.CheckDepartureProgress(slot, npc, Core.STUCK_DISTANCE_THRESHOLD)

    If status <= 2
        ; 0=too early, 1=departed, 2=soft recovery applied — all OK
        Return false
    EndIf

    ; status == 3: escalate
    HandleMeetingDepartureFailure(slot, npc)
    Return true
EndFunction

Function HandleMeetingDepartureFailure(Int slot, Actor npc)
    {Handle NPC that can't leave for a scheduled meeting.
    Phase 1: Off-screen teleport. Phase 2: On-screen narrate failure.}
    String npcName = npc.GetDisplayName()
    Actor player = Game.GetPlayer()

    ; Off-screen teleport / On-screen narrate failure
    ; (Unseen by the player, not merely unloaded: see Core.OutOfPlayersSight.)
    If Core.OutOfPlayersSight(npc)
        ; Player isn't looking — teleport silently to destination
        ObjectReference dest = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
        If dest != None && StorageUtil.GetIntValue(npc, "Intel_HostPlaced") < 3 && Core.PlaceForUnseenArrival(npc, dest)
            ; 4.3: the player is waiting there already: they come in as anybody does and walk the last steps. (Three times: whoever
            ; still does not get there is put there as before.)
            Core.DebugMsg(npcName + " failed to depart for meeting (off-screen) - comes into sight near it")
            StorageUtil.AdjustIntValue(npc, "Intel_HostPlaced", 1)
            Core.InitializeDepartureTracking(slot, npc)
            Core.InitOffScreenTracking(slot, npc, dest)
            If npc.Is3DLoaded()
                npc.EvaluatePackage()
            EndIf
            Return
        EndIf
        If dest != None
            Core.DebugMsg(npcName + " failed to depart for meeting (off-screen) - teleporting to destination")
            npc.MoveTo(dest, 0.0, 0.0, 50.0)
            StepInside(slot, npc, dest)
            npc.EvaluatePackage()
            OnArrival(slot, npc)
            Return
        EndIf
    EndIf

    ; Player is watching — narrate failure in past tense
    Core.DebugMsg(npcName + " failed to depart for meeting (visible) - narrating failure")
    String meetDest = StorageUtil.GetStringValue(npc, "Intel_MeetingDest")
    If meetDest == ""
        meetDest = Core.SlotTargetNames[slot]
    EndIf

    If npc.GetParentCell() == player.GetParentCell()
        Core.SendTaskNarration(npc, npcName + " tried to leave for " + meetDest + " but was unable to and gave up.", player)
    Else
        Core.SendTransientEvent(npc, player, npcName + " was unable to leave for " + meetDest + " and gave up on the meeting.")
    EndIf

    ; No outcome stored — NPC never reached the meeting spot, so "player_no_show"
    ; would be factually wrong. The narration already covers what happened.

    Core.RemoveIntelPackages(npc)
    Core.ClearSlot(slot, true)
    ; Never drop a meeting the player agreed to without telling them.
    Core.NotifyPlayer(npcName + " could not set out for the meeting at " + meetDest + ". It is off.")

    ; Clear schedule slot — departure failed
    If Core.Schedule
        Core.Schedule.ClearScheduleSlotByAgent(npc)
    EndIf
EndFunction

; =============================================================================
; SCHEDULED MEETING — SMART APPROACH
;
; When the player is near the meeting spot (~2000 units of destination) but
; not right next to the NPC, the NPC walks toward the player for immersion.
; If the NPC gets stuck AND is not visible, teleport behind the player.
; If player leaves the area, NPC returns to sandbox at the meeting spot.
; =============================================================================

Function StartApproachingPlayer(Int slot, Actor npc, Float began)
    {Switch NPC from sandbox to walking toward the player. (began: CalledOffMeanwhile)}
    Actor player = Game.GetPlayer()

    Core.DebugMsg(npc.GetDisplayName() + " starting to approach player at meeting spot")
    ; Nobody else brings the player a matter of their own while they come over: a stranger began to speak of his trouble
    ; just as Saadia came up for the meeting (a test game, 2026-12-23). For a minute and a half at the most.
    IntelEngine_API.PartnerMeeting(npc, "approaching")

    ; Switch from sandbox to travel-toward-player (no evaluation in between: with nothing of ours on them
    ; for a moment, they turned toward their everyday routine first)
    Core.RemoveIntelPackages(npc, false)
    PO3_SKSEFunctions.SetLinkedRef(npc, player as ObjectReference, Core.IntelEngine_TravelTarget)
    Package travelPkg = Core.GetTravelPackage(0)  ; walk
    ActorUtil.AddPackageOverride(npc, travelPkg, Core.PRIORITY_TRAVEL, 1)
    npc.EvaluatePackage()

    ; Track approach for stuck detection
    StorageUtil.SetIntValue(npc, "Intel_MeetingApproaching", 1)
    StorageUtil.SetFloatValue(npc, "Intel_ApproachStartX", npc.GetPositionX())
    StorageUtil.SetFloatValue(npc, "Intel_ApproachStartY", npc.GetPositionY())
    StorageUtil.SetIntValue(npc, "Intel_ApproachTick", 0)
    CalledOffMeanwhile(npc, began, true)
EndFunction

Function CheckMeetingApproach(Int slot, Actor npc)
    {Check if NPC is making progress walking toward the player, with stuck recovery.}
    Actor player = Game.GetPlayer()

    ; Already close enough?
    If npc.Is3DLoaded() && player.Is3DLoaded() && npc.GetDistance(player) < 1000.0
        OnPlayerArrived(slot, npc)
        Return
    EndIf

    ; Tick the approach counter
    Int tick = StorageUtil.GetIntValue(npc, "Intel_ApproachTick") + 1
    StorageUtil.SetIntValue(npc, "Intel_ApproachTick", tick)

    If tick < Core.DEPARTURE_CHECK_CYCLES
        ; Too early to check — give NPC time to walk
        Return
    EndIf

    ; Check movement since last reset
    Float dx = npc.GetPositionX() - StorageUtil.GetFloatValue(npc, "Intel_ApproachStartX")
    Float dy = npc.GetPositionY() - StorageUtil.GetFloatValue(npc, "Intel_ApproachStartY")
    Float dist = Math.sqrt(dx * dx + dy * dy)

    If dist >= Core.STUCK_DISTANCE_THRESHOLD
        ; Moving — reset tracking
        StorageUtil.SetFloatValue(npc, "Intel_ApproachStartX", npc.GetPositionX())
        StorageUtil.SetFloatValue(npc, "Intel_ApproachStartY", npc.GetPositionY())
        StorageUtil.SetIntValue(npc, "Intel_ApproachTick", 0)
        Return
    EndIf

    ; Stuck while approaching player
    If !npc.Is3DLoaded()
        ; Not visible — teleport behind player
        Core.DebugMsg(npc.GetDisplayName() + " stuck approaching player (off-screen) - teleporting behind")
        ; (Where the player would see them appear they are not moved: at the next look, then. And two thousand units off nobody
        ; has arrived: they walk up, and have the word when they are there. Once; then as before.)
        If StorageUtil.GetIntValue(npc, "Intel_ApproachPlaced") == 1
            If Core.TeleportBehindPlayer(npc)
                OnPlayerArrived(slot, npc)
            EndIf
        ElseIf Core.TeleportBehindPlayer(npc)
            StorageUtil.SetIntValue(npc, "Intel_ApproachPlaced", 1)
            StorageUtil.SetFloatValue(npc, "Intel_ApproachStartX", npc.GetPositionX())
            StorageUtil.SetFloatValue(npc, "Intel_ApproachStartY", npc.GetPositionY())
            StorageUtil.SetIntValue(npc, "Intel_ApproachTick", 0)
        EndIf
    Else
        ; Visible — soft recovery: nudge + PathToReference
        Core.DebugMsg(npc.GetDisplayName() + " stuck approaching player (visible) - nudging")

        ; Narrate once so NPC can react to being stuck near the player
        If StorageUtil.GetIntValue(npc, "Intel_ApproachStuckNarrated") != 1
            StorageUtil.SetIntValue(npc, "Intel_ApproachStuckNarrated", 1)
            Core.SendTaskNarration(npc, npc.GetDisplayName() + " tried to reach " + player.GetDisplayName() + " but seemed unable to get past something.", player)
        EndIf

        ; The walk package is taken off, seen gone and put back, which makes the AI plan the path afresh. No
        ; PathToReference: it is a forced run at full speed, and it held this monitoring pass (and every
        ; other slot in it) until the NPC got there or gave up.
        Core.LetGoOfPace(npc, Core.TravelPackage_Walk)
        If StorageUtil.GetIntValue(npc, "Intel_MeetingApproaching") != 1 || (slot >= 0 && !Core.SlotHolds(slot, npc))
            Return   ; the approach ended meanwhile (called off, met, taken over); below zero: they wait without a slot
        EndIf
        ActorUtil.AddPackageOverride(npc, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
        npc.EvaluatePackage()

        ; Reset tracking for another round
        StorageUtil.SetFloatValue(npc, "Intel_ApproachStartX", npc.GetPositionX())
        StorageUtil.SetFloatValue(npc, "Intel_ApproachStartY", npc.GetPositionY())
        StorageUtil.SetIntValue(npc, "Intel_ApproachTick", 0)
    EndIf
EndFunction

Function StopApproachingPlayer(Actor npc)
    {Stop approach mode — clean up state only. Does NOT apply a replacement
    package or evaluate. Caller is responsible for the next package.}
    If StorageUtil.GetIntValue(npc, "Intel_MeetingApproaching") != 1
        Return
    EndIf

    ForgetApproach(npc)
    Core.DebugMsg(npc.GetDisplayName() + " stopping approach")
    Core.RemoveIntelPackages(npc, false)
EndFunction

; =============================================================================
; SHARED LINGER PROXIMITY — used by both meeting and travel linger
;
; Phase 1: Walk toward player (approach).
; Phase 2: Sandbox within 200 units once close.
; Released when the player walks Core.LINGER_RELEASE_DISTANCE away.
; =============================================================================

Bool Function ProcessLingerProximity(Int slot, Actor npc, Float began)
    {Shared approach/sandbox/release logic for both meeting and travel linger.
    Returns true when linger should end (player walked away). (began: CalledOffMeanwhile)}
    If Core.GoingToAPrivateScene(npc)
        Return true        ; another mod's scene has sent them somewhere
    EndIf
    Actor player = Game.GetPlayer()

    ; Sub-phase: approaching player — walk until close, then sandbox
    If StorageUtil.GetIntValue(npc, "Intel_MeetingLingerApproaching") == 1
        Bool closeEnough = false
        Bool stillFar = true
        Float dist = -1.0
        If npc.Is3DLoaded() && player.Is3DLoaded()
            dist = npc.GetDistance(player)
            closeEnough = dist <= Core.LINGER_APPROACH_DISTANCE
            stillFar = dist > Core.LINGER_RELEASE_DISTANCE
        ElseIf npc.GetParentCell() == player.GetParentCell()
            Cell npcCell = npc.GetParentCell()
            stillFar = false
            If npcCell != None && npcCell.IsInterior()
                closeEnough = true
            EndIf
        EndIf
        If stillFar && InSameRoomAsPlayer(npc)
            stillFar = false        ; far across the same hall: they keep coming over (GitHub #75)
        EndIf

        If closeEnough
            ; Add sandbox BEFORE removing travel — no gap for default AI to kick in
            PO3_SKSEFunctions.SetLinkedRef(npc, player as ObjectReference, Core.IntelEngine_TravelTarget)
            ActorUtil.AddPackageOverride(npc, Core.SandboxNearPlayerPackage, Core.PRIORITY_TRAVEL, 1)
            ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Walk)
            Utility.Wait(0.1)
            npc.EvaluatePackage()
            StorageUtil.UnsetIntValue(npc, "Intel_MeetingLingerApproaching")
            If CalledOffMeanwhile(npc, began, true)
                Return false
            EndIf
            Core.DebugMsg(npc.GetDisplayName() + " reached player, sandboxing")
        ElseIf stillFar
            ; Player still far during approach — increment far ticks
            Int farTicks = StorageUtil.GetIntValue(npc, "Intel_LingerFarTicks", 0) + 1
            If dist >= 0.0 && dist < StorageUtil.GetFloatValue(npc, "Intel_LingerLastDist", -1.0) - 50.0
                farTicks = 0
            EndIf
            StorageUtil.SetIntValue(npc, "Intel_LingerFarTicks", farTicks)
            StorageUtil.SetFloatValue(npc, "Intel_LingerLastDist", dist)
            If farTicks >= Core.LINGER_FAR_TICKS_LIMIT
                Return true
            EndIf
        EndIf
        Return false  ; Still approaching or just switched — check again next cycle
    EndIf

    ; Sub-phase: sandboxing — release when player walks away. Someone the player sent to a place, or met there as
    ; arranged, stays while the player is anywhere in that same interior: a word with somebody across the hall is no
    ; walking away (GitHub #75: two who had waited at Fort Dawnguard left a minute after the greeting, while the player
    ; spoke to a third person in the fort). Leaving the place, a follow order or the time limit still ends it.
    If InSameRoomAsPlayer(npc) && !Core.FollowOrderedWhileLingering(npc)
        Return false
    EndIf
    Return Core.ShouldReleaseLinger(npc)
EndFunction

Bool Function InSameRoomAsPlayer(Actor npc)
    {Both loaded in one interior cell (a hall, a fort, an inn). Out of doors the distance rule stands.}
    Actor player = Game.GetPlayer()
    If npc == None || !npc.Is3DLoaded() || !player.Is3DLoaded()
        Return false
    EndIf
    Cell here = npc.GetParentCell()
    Return here != None && here.IsInterior() && here == player.GetParentCell()
EndFunction

; =============================================================================
; SCHEDULED MEETING — LINGER
;
; After the player arrives at a meeting, the NPC walks toward the player,
; then sandboxes nearby. Released when the player walks away.
; =============================================================================

Function StartMeetingLinger(Int slot, Actor npc)
    {Start the post-meeting linger phase. Phase 1: walk toward player.
    Phase 2: sandbox within 200 units once close (100 units).
    Released when the player walks 800 units away.}
    Actor player = Game.GetPlayer()
    Float began = StorageUtil.GetFloatValue(npc, "Intel_MetPlayerIn", -2.0)
    If (slot < 0 && !HoldsActor(npc)) || CalledOffMeanwhile(npc, began)
        ; The wait was ended meanwhile (a new task, a cancel): nothing to keep them for.
        Return
    EndIf
    Core.DebugMsg(npc.GetDisplayName() + " starting meeting linger (approach first)")

    ; Clear overrides WITHOUT evaluating — prevents NPC briefly reverting to base AI
    Core.RemoveIntelPackages(npc, false)
    PO3_SKSEFunctions.SetLinkedRef(npc, player as ObjectReference, Core.IntelEngine_TravelTarget)

    ; Phase 1: Walk toward player first — sandbox kicks in at 100 units
    ActorUtil.AddPackageOverride(npc, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
    npc.EvaluatePackage()

    StorageUtil.SetIntValue(npc, "Intel_MeetingLingering", 1)
    StorageUtil.SetFloatValue(npc, "Intel_MeetingMetAt", Utility.GetCurrentRealTime())     ; (MeetingWord)
    StorageUtil.SetIntValue(npc, "Intel_MeetingLingerApproaching", 1)
    ; Waiting/sleeping ends the linger after 1 game hour.
    StorageUtil.SetFloatValue(npc, "Intel_MeetingLingerDeadline", Utility.GetCurrentGameTime() + 1.0 / 24.0)
    If CalledOffMeanwhile(npc, began, true)
        Return
    EndIf

    ; Update schedule slot to meeting_active
    If Core.Schedule
        Int schedSlot = Core.Schedule.FindScheduleSlotByAgent(npc)
        ; Only the row of this meeting: a travel row that has been dispatched. The first row found for the
        ; NPC can be a later appointment that is still pending; marked "meeting active" it was never started.
        If schedSlot >= 0 && Core.Schedule.GetScheduleTaskType(schedSlot) == "travel" && Core.Schedule.GetScheduleSlotState(schedSlot) == 1
            Core.Schedule.SetScheduleState(schedSlot, 2)
        EndIf
    EndIf
EndFunction

Function MeetingWord(Actor npc, Float began)
    {4.3: somebody close to the player who met them as arranged (by a letter of theirs, or agreed in talk) has more for them than
    the greeting. The player rode to the inn for eight, was greeted, and unless they began a talk themselves the friend stood
    about in silence until it was time to go. So where it stays at the greeting for a while, the friend has the next word, once.
    None once the two have talked, nor in a group, nor from somebody who has a story of their own to tell, keeps a court, or
    comes for another mod: those meetings are what they were. Intel_MeetingMetAt: when they met (real seconds) while the word
    is still owed.}
    Float metAt = StorageUtil.GetFloatValue(npc, "Intel_MeetingMetAt")
    If metAt <= 0.0 || StorageUtil.GetIntValue(npc, "Intel_MeetingLingerApproaching") == 1 || StorageUtil.GetIntValue(npc, "Intel_LingerLeave") != 0
        Return
    EndIf
    Float since = Utility.GetCurrentRealTime() - metAt
    If since < 0.0
        StorageUtil.SetFloatValue(npc, "Intel_MeetingMetAt", Utility.GetCurrentRealTime())     ; saved in a longer session: that clock starts over at each launch
        Return
    EndIf
    Float theirs = IntelEngine.GetSecondsSinceNPCSpoke(npc)
    Float players = IntelEngine.GetSecondsSincePlayerSpoke()
    If players >= 0.0 && players < since && theirs < players
        StorageUtil.UnsetFloatValue(npc, "Intel_MeetingMetAt")     ; the player has said something here and was answered (-1: nothing is voiced here): they have their talk
        Return
    EndIf
    Float silence = 40.0     ; time enough to answer the greeting, aloud or typed
    If theirs < 0.0 || theirs > since
        silence = 90.0       ; the greeting itself has not been heard: a slow model may still be writing it
    EndIf
    If since < silence || (theirs >= 0.0 && theirs < silence) || (players >= 0.0 && players < silence) || !Core.MayBeginToSpeak(npc)
        Return     ; at a later look
    EndIf
    Bool theirsToSay = StorageUtil.GetStringValue(npc, "Intel_TaskOrigin") != "Partner meeting" && !MetInAGroup(npc) && !IntelEngine.IsHighStatusNPC(npc) \
        && !IntelEngine_API.HasOpenStory(npc) && IntelEngine_Speech.OutingFriend(npc)
    If CalledOffMeanwhile(npc, began) || StorageUtil.GetFloatValue(npc, "Intel_MeetingMetAt") <= 0.0
        Return
    EndIf
    StorageUtil.UnsetFloatValue(npc, "Intel_MeetingMetAt")     ; (asked once, whatever the answer was)
    If !theirsToSay
        Return
    EndIf
    String npcName = npc.GetDisplayName()
    String playerName = Game.GetPlayer().GetDisplayName()
    Core.DebugMsg(npcName + " has the next word at the meeting")
    ; Even after ninety seconds there may have been no greeting and no reply.
    Core.SendTaskNarration(npc, npcName + " and " + playerName + " are together now, as the two had arranged. " + npcName + " turns to " + playerName + " to speak about their meeting.", Game.GetPlayer())
    IntelEngine_Speech.NoteLineAsked(npc)     ; (on its way: no greeting of somebody else's on top of it)
EndFunction

Bool Function MetInAGroup(Actor npc)
    {Is somebody else with the player for a meeting right now ("everyone in the hall at eight")? Then the talk is everybody's.}
    Int i = 0
    While i < Core.MAX_SLOTS
        ReferenceAlias slotAlias = Core.GetAgentAlias(i)
        If slotAlias != None
            Actor other = slotAlias.GetActorReference()
            If other != None && other != npc && StorageUtil.GetIntValue(other, "Intel_MeetingLingering") == 1
                Return true
            EndIf
        EndIf
        i += 1
    EndWhile
    i = StorageUtil.FormListCount(self, "Intel_ParkedWaiters") - 1
    While i >= 0
        Actor waiter = StorageUtil.FormListGet(self, "Intel_ParkedWaiters", i) as Actor
        If waiter != None && waiter != npc && StorageUtil.GetIntValue(waiter, "Intel_MeetingLingering") == 1
            Return true
        EndIf
        i -= 1
    EndWhile
    Return false
EndFunction

Function CompleteMeeting(Int slot, Actor npc, Float began, Bool playerLeft = true)
    {Meeting complete, release the NPC: the player walked away, or (playerLeft = false) the visit ran its
    time with the player still around.}
    String npcName = npc.GetDisplayName()

    ; Narrate what happened — past tense, factual only (no emotion, no future intent)
    String playerName = Game.GetPlayer().GetDisplayName()
    ; 4.3: it also ends so when they are told to come along or another mod's scene calls them away, the player beside them
    ; all the while: they were told the player had walked away, in the middle of the talk (the play of 14 Dec 2026).
    Bool stillTogether = playerLeft && (Core.FollowOrderedWhileLingering(npc) || InSameRoomAsPlayer(npc))
    If stillTogether
        Core.DebugMsg(npcName + " meeting complete (still with the player)")
    ElseIf playerLeft
        Core.DebugMsg(npcName + " meeting complete (player left)")
        Core.SendTaskNarration(npc, npcName + " and " + playerName + " have parted after their meeting.", Game.GetPlayer())
    ElseIf StorageUtil.GetIntValue(npc, "Intel_LingerLeave") == 2
        ; They said themselves that they were about to go, and the player let them (MayTakeLeave): no second word.
        Core.DebugMsg(npcName + " meeting complete (took their leave)")
    Else
        ; "walked away" was sent here too, with the player standing next to them.
        Core.DebugMsg(npcName + " meeting complete (visit over)")
        Core.SendTaskNarration(npc, npcName + " had stayed a while after meeting " + playerName + " and went back to their own business.", Game.GetPlayer())
    EndIf
    StorageUtil.UnsetIntValue(npc, "Intel_LingerLeave")
    StorageUtil.UnsetFloatValue(npc, "Intel_LingerLeaveAt")
    If !stillTogether
        Core.NotifyPlayer(npcName + " headed off after the meeting")
    EndIf
    If CalledOffMeanwhile(npc, began)
        Return      ; (called off while it was told, or given something else to do: not ours to clear)
    EndIf

    ; Mark as complete
    StorageUtil.SetStringValue(npc, "Intel_Result", "player_arrived")

    ; Clear the slot and restore follower status
    ; ClearSlot handles schedule cleanup (preserving future schedules)
    If slot >= 0
        Core.ClearSlotRestoreFollower(slot, npc)
    Else
        EndWaitWithoutSlot(npc)
    EndIf
    ; Someone with a routine of their own goes back to it. Someone without one (many mod-added NPCs only
    ; have a sandbox package) stayed at the meeting place for good: they are walked home.
    Core.ReleaseLinger(npc)
EndFunction

; =============================================================================
; TRAVEL LINGER (GoToLocation — NPC arrived, hangs out, leaves when player walks away)
; =============================================================================

Function StartTravelLinger(Int slot, Actor npc)
    {NPC arrived at GoToLocation destination and player is nearby.
    Same approach-then-sandbox pattern as meeting linger:
    Phase 1: Walk toward player. Phase 2: Sandbox within 200 units.
    Released when the player walks away.}
    Actor player = Game.GetPlayer()
    Float began = StorageUtil.GetFloatValue(npc, "Intel_MetPlayerIn", -2.0)
    If CalledOffMeanwhile(npc, began)
        Return
    EndIf
    Core.DebugMsg(npc.GetDisplayName() + " starting travel linger (approach first)")

    ; Clear overrides WITHOUT evaluating — prevents NPC briefly reverting to base AI
    Core.RemoveIntelPackages(npc, false)
    PO3_SKSEFunctions.SetLinkedRef(npc, player as ObjectReference, Core.IntelEngine_TravelTarget)

    ; Phase 1: Walk toward player first — sandbox kicks in at LINGER_APPROACH_DISTANCE
    ActorUtil.AddPackageOverride(npc, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
    npc.EvaluatePackage()

    StorageUtil.SetIntValue(npc, "Intel_TravelLingering", 1)
    StorageUtil.SetIntValue(npc, "Intel_MeetingLingerApproaching", 1)
    ; Waiting/sleeping ends the linger after 1 game hour.
    StorageUtil.SetFloatValue(npc, "Intel_MeetingLingerDeadline", Utility.GetCurrentGameTime() + 1.0 / 24.0)
    If !CalledOffMeanwhile(npc, began, true)
        StorageUtil.SetStringValue(npc, "Intel_Result", "arrived")
    EndIf
EndFunction

Function StartStayAtDestLinger(Int slot, Actor npc)
    {Gentle linger for interior semantic destinations (upstairs, bedroom, etc.).
    Keeps SandboxNearPlayerPackage — just switches linked ref to the player so
    the NPC drifts within 200 units instead of aggressively walking over.}
    Actor player = Game.GetPlayer()
    Float began = StorageUtil.GetFloatValue(npc, "Intel_MetPlayerIn", -2.0)
    If CalledOffMeanwhile(npc, began)
        Return
    EndIf
    Core.DebugMsg(npc.GetDisplayName() + " starting stay-at-dest linger (sandbox only)")

    ; This used to assume the sandbox was on. An NPC who was on the way to the player (through the door, or
    ; the approach inside) carries the walk package instead: with it left on they walked into the player,
    ; radius 0, for as long as the player stayed. The sandbox goes on first, so there is no gap.
    ActorUtil.AddPackageOverride(npc, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
    ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Walk)
    ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Jog)
    ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Run)
    StorageUtil.UnsetIntValue(npc, "Intel_MeetingApproaching")
    If StorageUtil.GetIntValue(npc, "Intel_WaitForPlayer") == 1
        ; Sent here to wait for the player: drifts over to them.
        PO3_SKSEFunctions.SetLinkedRef(npc, player as ObjectReference, Core.IntelEngine_TravelTarget)
    Else
        ; Here on their own business: stays where they went ("sandbox quietly"), not at the player's side.
        ; (A sandbox around a marker that is not loaded crashes the engine, see OnArrival.)
        ObjectReference place = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
        If place == None || !npc.Is3DLoaded() || !place.Is3DLoaded()
            place = npc
        EndIf
        PO3_SKSEFunctions.SetLinkedRef(npc, place, Core.IntelEngine_TravelTarget)
    EndIf
    npc.EvaluatePackage()

    StorageUtil.SetIntValue(npc, "Intel_TravelLingering", 1)
    StorageUtil.SetIntValue(npc, "Intel_StayAtDest", 1)
    ; It had no clock at all: a player who waited or slept next to them kept them there.
    StorageUtil.SetFloatValue(npc, "Intel_MeetingLingerDeadline", Utility.GetCurrentGameTime() + STAY_AT_DEST_LINGER_HOURS / 24.0)
    If !CalledOffMeanwhile(npc, began, true)
        StorageUtil.SetStringValue(npc, "Intel_Result", "arrived")
    EndIf
EndFunction

Function CompleteTravelLinger(Int slot, Actor npc, Float began)
    {Player walked away — travel linger complete, release the NPC.}
    String npcName = npc.GetDisplayName()
    Core.DebugMsg(npcName + " travel linger complete (player left)")
    If CalledOffMeanwhile(npc, began)
        Return
    EndIf
    StorageUtil.UnsetIntValue(npc, "Intel_LingerLeave")
    StorageUtil.UnsetFloatValue(npc, "Intel_LingerLeaveAt")
    StorageUtil.SetStringValue(npc, "Intel_Result", "arrived")
    Core.ClearSlotRestoreFollower(slot, npc)
    ; See CompleteMeeting: one with no routine of their own is walked home instead of staying for good.
    Core.ReleaseLinger(npc)
EndFunction

Bool Function IsStayAtDestination(String destination)
    {Returns true for interior semantic destinations where the NPC should
    sandbox at the location rather than approach the player.}
    String dest = IntelEngine.StringToLower(destination)
    If IntelEngine.StringContains(dest, "upstairs") || IntelEngine.StringContains(dest, "downstairs")
        Return true
    EndIf
    If IntelEngine.StringContains(dest, "bedroom") || IntelEngine.StringContains(dest, "cellar")
        Return true
    EndIf
    If IntelEngine.StringContains(dest, "basement") || IntelEngine.StringContains(dest, "attic")
        Return true
    EndIf
    Return false
EndFunction

; =============================================================================
; B3: WAITING AT A MEETING WITHOUT A TASK SLOT
;
; At most five people (Core.MAX_SLOTS, fewer by the setting) can be on their way or waiting at once. A group meeting
; with more people than that ("everyone in the hall at eight", GitHub #52) left the rest waiting for a slot until the
; meeting could no longer be kept, because the first ones held theirs all through the meeting. Now, when a meeting is
; due and every slot is taken (Schedule.RunScheduledTask asks WantSlotForMeeting), one who has already arrived at their
; own meeting gives up their slot (ParkWaiter) and goes on as before: the same package, linked ref, faction and keys, and
; the same code (CheckWaiting with slot -1), looked after by this script's own pass (CheckParkedWaiters) and known to
; the rest of the mod as busy (HoldsActor; in the DLL, IntelEngine_Speech.WaitsWithoutSlot). Meetings that fit the slots
; never come here. What it keeps is on the person and in a StorageUtil list on this quest ("Intel_ParkedWaiters"): no
; new record in the save, and a save without the list has nobody parked.
; =============================================================================

Float SlotWantedUntil = 0.0     ; until when a due meeting wants a slot (game time); 0 = none
Int CheckingSlots = 0           ; slots looked at (CheckTravelSlot) or being parked (ParkWaiter), one bit per slot
Float[] _slotMarkedAt           ; when each of those marks was set (real seconds); None until the first load or mark
Float CheckingParkedSince = 0.0 ; when CheckParkedWaiters began (real seconds); 0 = not running
; A mark older than this is from a pass that never came back (the game's script engine can drop a stack under load):
; it no longer counts, so a slot or the parked waiters are never left unwatched until the next load.
Float Property MARK_STALE_SECONDS = 20.0 AutoReadOnly

Float Function WaitDeadline(Int slot, Actor npc)
    {When an arrived NPC stops waiting: their slot's deadline, or, without a slot, the copy on them (SetSlotDeadline
    writes both, ParkWaiter once more).}
    If slot >= 0
        Return Core.SlotDeadlines[slot]
    EndIf
    Return StorageUtil.GetFloatValue(npc, "Intel_Deadline", 0.0)
EndFunction

String Function WaitPlace(Int slot, Actor npc)
    {Where an arrived NPC waits, in the task's words: their slot's target, or, without a slot, the copy on them.}
    If slot >= 0
        Return Core.SlotTargetNames[slot]
    EndIf
    Return StorageUtil.GetStringValue(npc, "Intel_Target")
EndFunction

Bool Function StillAtDestination(Int slot, Actor npc)
    {Still waiting at the place: their slot in state 2, or still in the list of those waiting without a slot.}
    If slot >= 0
        Return Core.SlotStates[slot] == 2
    EndIf
    Return HoldsActor(npc)
EndFunction

Bool Function HoldsActor(Actor npc)
    {Waits at their meeting without a slot. Asked by Core (the sweep of stale packages, the walk home, a new task, a
    cancel) and by the scripts that would take somebody over for something else.}
    Return npc != None && StorageUtil.FormListFind(self, "Intel_ParkedWaiters", npc as Form) >= 0
EndFunction

Bool Function HasParkedWaiters()
    Return StorageUtil.FormListCount(self, "Intel_ParkedWaiters") > 0
EndFunction

Function WantSlotForMeeting()
    {Schedule: a meeting is due and every task slot is taken. For a tenth of a game hour (every try of the schedule asks
    again) the next passes let one who already waits at their own meeting go on without their slot (OnUpdate).}
    SlotWantedUntil = Utility.GetCurrentGameTime() + 0.1 / 24.0
    Core.RequestTick(Core.UPDATE_INTERVAL)
EndFunction

Bool Function HoldSlotMark(Int slot)
    {True when no look at this slot (CheckTravelSlot) and no parking of its waiter (ParkWaiter) is under way, and the
    slot is now this caller's until DropSlotMark. The test and the mark go together with no call in between. A mark
    older than MARK_STALE_SECONDS is taken over.}
    If slot < 0 || slot >= Core.MAX_SLOTS || slot >= 5
        Return false
    EndIf
    If !_slotMarkedAt
        _slotMarkedAt = new Float[5]
    EndIf
    Float now = Utility.GetCurrentRealTime()
    Int bit = 1
    Int k = 0
    While k < slot
        bit *= 2
        k += 1
    EndWhile
    If (CheckingSlots / bit) % 2 == 1
        Float at = _slotMarkedAt[slot]
        If at > 0.0 && at <= now && now - at < MARK_STALE_SECONDS
            Return false
        EndIf
        CheckingSlots -= bit
    EndIf
    CheckingSlots += bit
    _slotMarkedAt[slot] = now
    Return true
EndFunction

Function DropSlotMark(Int slot)
    Int bit = 1
    Int k = 0
    While k < slot
        bit *= 2
        k += 1
    EndWhile
    If (CheckingSlots / bit) % 2 == 1
        CheckingSlots -= bit
    EndIf
    If _slotMarkedAt && slot >= 0 && slot < 5
        _slotMarkedAt[slot] = 0.0
    EndIf
EndFunction

Bool Function ParkOneWaiter()
    {One who already waits at their own meeting goes on waiting without their slot (ParkWaiter). Someone still waiting for
    the player first; else someone keeping the player company after the meeting (a player there early met the first ones
    as they came, they stayed with the player, and the rest of the group never got a slot); never one walking over to the
    player (a moment later, once there). False when nobody could be.}
    Int pass = 0
    While pass < 2
        Int slot = 0
        While slot < Core.MAX_SLOTS
            If MayPark(slot, pass == 1) && HoldSlotMark(slot)
                Bool parked = ParkWaiter(slot)
                DropSlotMark(slot)
                If parked
                    Return true
                EndIf
            EndIf
            slot += 1
        EndWhile
        pass += 1
    EndWhile
    Return false
EndFunction

Bool Function MayPark(Int slot, Bool lingering)
    {A slot that may be given up: arrived (state 2) for a meeting the player agreed to, not arriving right now, not on the
    way to the player; still waiting (lingering false), or keeping the player company after the meeting (true).}
    If Core.SlotStates[slot] != 2 || Core.SlotTaskTypes[slot] != "travel"
        Return false
    EndIf
    Int bit = 1
    Int k = 0
    While k < slot
        bit *= 2
        k += 1
    EndWhile
    If (ArrivingSlots / bit) % 2 == 1
        Return false
    EndIf
    ReferenceAlias slotAlias = Core.GetAgentAlias(slot)
    If slotAlias == None
        Return false
    EndIf
    Actor npc = slotAlias.GetActorReference()
    If npc == None || npc.IsDead() || StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") != 1
        Return false
    EndIf
    If StorageUtil.GetIntValue(npc, "Intel_MeetingApproaching") == 1 || StorageUtil.GetIntValue(npc, "Intel_MeetingLingerApproaching") == 1
        Return false
    EndIf
    Return (StorageUtil.GetIntValue(npc, "Intel_MeetingLingering") == 1) == lingering
EndFunction

Bool Function ParkWaiter(Int slot)
    {This slot's waiter goes on waiting at their meeting without it. Nothing of theirs is touched (package, linked ref,
    task faction, keys, the schedule's row): only the slot is given up (Core.HandOverSlot). Called with the slot's mark.}
    ReferenceAlias slotAlias = Core.GetAgentAlias(slot)
    Actor npc = None
    If slotAlias != None
        npc = slotAlias.GetActorReference()
    EndIf
    If npc == None || Core.SlotStates[slot] != 2
        Return false
    EndIf
    String place = Core.SlotTargetNames[slot]
    ; What the wait reads from the slot stays on them (AllocateSlot and SetSlotDeadline wrote it there; once more here).
    StorageUtil.SetFloatValue(npc, "Intel_Deadline", Core.SlotDeadlines[slot])
    StorageUtil.SetStringValue(npc, "Intel_Target", place)
    StorageUtil.SetIntValue(npc, "Intel_State", 2)
    ; Known as busy before the slot goes: the sweep of stale packages asks HoldsActor, the DLL's choosers this note.
    ; (Being parked: the pass over the parked leaves them alone until the slot has been given up. A second pass of the
    ; shared tick could find them listed and still in their slot in between, and forget them.)
    StorageUtil.SetIntValue(npc, "Intel_Parking", 1)
    StorageUtil.FormListAdd(self, "Intel_ParkedWaiters", npc as Form, false)
    IntelEngine_Speech.WaitsWithoutSlot(npc, true)
    If !Core.HandOverSlot(slot, npc)
        StorageUtil.UnsetIntValue(npc, "Intel_Parking")
        ForgetParked(npc)
        Return false
    EndIf
    StorageUtil.UnsetIntValue(npc, "Intel_Parking")
    Core.DebugMsg(npc.GetDisplayName() + " waits at " + place + " without a task slot now: slot " + slot + " is free for a meeting that is due")
    Return true
EndFunction

Bool Function ForgetParked(Actor npc)
    {Out of the list of those waiting without a slot, and no longer busy in the DLL's eyes. True when they were in it.}
    If npc == None
        Return false
    EndIf
    Int removed = StorageUtil.FormListRemove(self, "Intel_ParkedWaiters", npc as Form, true)
    IntelEngine_Speech.WaitsWithoutSlot(npc, false)
    Return removed > 0
EndFunction

Function EndWaitWithoutSlot(Actor npc)
    {The end of a wait without a slot, as Core.ClearSlot ends one in a slot: the history entry, then everything of the
    task comes off (Core.ReleaseAgent: packages, linked refs, faction, keys, the schedule's row unless a later one waits;
    a follower is a teammate again). The callers then send them on as for a slot (Core.ReleaseLinger after a meeting).}
    If !ForgetParked(npc)
        Return      ; ended already, by another caller
    EndIf
    Core.DebugMsg("Ending the wait without a slot: " + npc.GetDisplayName() + " [result='" + StorageUtil.GetStringValue(npc, "Intel_Result") + "']")
    String histType = StorageUtil.GetStringValue(npc, "Intel_TaskType")
    If histType != ""
        Core.SaveTaskToHistory(npc, histType, StorageUtil.GetStringValue(npc, "Intel_Target"), Core.TripResult(StorageUtil.GetStringValue(npc, "Intel_Result")), \
            StorageUtil.GetStringValue(npc, "Intel_Message"), StorageUtil.GetStringValue(npc, "Intel_DeliveryMeetLocation"))
    EndIf
    Core.ReleaseAgent(npc, -1)
    Core.PushDashboardState()
EndFunction

Function EndAllWaitsWithoutSlot()
    {Core.ForceResetAllSlots, the player's reset of every task in the MCM: every wait without a slot ends, as every slot
    is cleared.}
    Int i = StorageUtil.FormListCount(self, "Intel_ParkedWaiters") - 1
    While i >= 0
        Actor npc = StorageUtil.FormListGet(self, "Intel_ParkedWaiters", i) as Actor
        If npc == None
            StorageUtil.FormListRemoveAt(self, "Intel_ParkedWaiters", i)
        Else
            EndWaitWithoutSlot(npc)
        EndIf
        i -= 1
    EndWhile
EndFunction

Function CheckParkedWaiters()
    {This script's pass over those who wait at their meeting without a slot, with the same CheckWaiting as for a slot.
    One pass at a time (one that never came back counts for MARK_STALE_SECONDS only).}
    Float now = Utility.GetCurrentRealTime()
    If CheckingParkedSince > 0.0 && CheckingParkedSince <= now && now - CheckingParkedSince < MARK_STALE_SECONDS
        Return
    EndIf
    CheckingParkedSince = now
    Int i = StorageUtil.FormListCount(self, "Intel_ParkedWaiters") - 1
    While i >= 0
        Actor npc = StorageUtil.FormListGet(self, "Intel_ParkedWaiters", i) as Actor
        If npc == None
            StorageUtil.FormListRemoveAt(self, "Intel_ParkedWaiters", i)
        Else
            CheckParkedWaiter(npc)
        EndIf
        i -= 1
    EndWhile
    CheckingParkedSince = 0.0
EndFunction

Function CheckParkedWaiter(Actor npc)
    If StorageUtil.GetIntValue(npc, "Intel_Parking") == 1
        Return   ; being parked right now (ParkWaiter): looked at on the next pass
    EndIf
    If npc.IsDead()
        Core.DebugMsg(npc.GetDisplayName() + " died while waiting at their meeting without a slot")
        EndWaitWithoutSlot(npc)
        Return
    EndIf
    If Core.FindSlotByAgent(npc) >= 0
        ; A task of their own in a slot, started by something that did not end this wait (a new task does:
        ; Core.OverrideExistingTask). Its packages are theirs now: only the wait is forgotten.
        Core.DebugMsg(npc.GetDisplayName() + " has a task of their own now: their wait without a slot is forgotten")
        ForgetParked(npc)
        Return
    EndIf
    If StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") != 1 || StorageUtil.GetStringValue(npc, "Intel_TaskType") == ""
        ; Released whole by something else (the dashboard's Remove, SkyrimNet's package page): nothing left to look after.
        Core.DebugMsg(npc.GetDisplayName() + " was released elsewhere: their wait without a slot is forgotten")
        ForgetParked(npc)
        Return
    EndIf
    If npc.IsDisabled()
        ; As CheckTravelSlot does for one in a slot.
        String offDest = StorageUtil.GetStringValue(npc, "Intel_MeetingDest")
        If offDest == ""
            offDest = WaitPlace(-1, npc)
        EndIf
        Core.NotifyPlayer(npc.GetDisplayName() + " could not come to the meeting at " + offDest + ". It is off.")
        EndWaitWithoutSlot(npc)
        If Core.Schedule
            Core.Schedule.ClearScheduleSlotByAgent(npc)
        EndIf
        Return
    EndIf
    CheckWaiting(-1, npc)
EndFunction

Bool Function RecoverParkedWaiters()
    {At a load: those waiting without a slot are busy again in the DLL's eyes and get their linked ref back, by the same
    rule as one in a slot (RelinkAfterLoad). True when anyone waits so.}
    Int n = StorageUtil.FormListCount(self, "Intel_ParkedWaiters")
    Int i = n - 1
    While i >= 0
        Actor npc = StorageUtil.FormListGet(self, "Intel_ParkedWaiters", i) as Actor
        If npc != None
            StorageUtil.UnsetIntValue(npc, "Intel_Parking")   ; a parking cut off by the save is over
        EndIf
        If npc != None && !npc.IsDead()
            IntelEngine_Speech.WaitsWithoutSlot(npc, true)
            RelinkAfterLoad(npc)
        EndIf
        i -= 1
    EndWhile
    If n > 0
        Core.DebugMsg("Recovered " + n + " waiting at their meeting without a task slot")
    EndIf
    Return n > 0
EndFunction

; =============================================================================
; UTILITY
; =============================================================================

Float Function ClampFloat(Float value, Float minVal, Float maxVal)
    If value < minVal
        Return minVal
    ElseIf value > maxVal
        Return maxVal
    EndIf
    Return value
EndFunction


; Use the existing travel slots and save recovery. No additional timer, alias or package.
Bool Function StartErrand(Actor courier, Int ticket, String label)
    If Core.FindSlotByActor(courier) >= 0
        Return false
    EndIf
    Int slot = Core.ClaimFreeAgentSlot()
    If slot < 0
        Return false
    EndIf
    ; AllocateSlot publishes travel before the destination is linked. Take the
    ; same mark as CheckTravelSlot until the first leg is ready, or a concurrent
    ; update can see an empty destination and dismiss the courier.
    If !HoldSlotMark(slot)
        Core.ReleaseSlotClaim(slot)
        Return false
    EndIf
    ObjectReference dest = IntelEngine_API.ErrandStart(courier, ticket)
    If !dest
        DropSlotMark(slot)
        Core.ReleaseSlotClaim(slot)
        Return false
    EndIf
    StorageUtil.SetIntValue(courier, "Intel_ErrandTicket", ticket)
    StorageUtil.SetIntValue(courier, "Intel_ErrandPause", 0)
    Core.AllocateSlot(slot, courier, "travel", label, 1, "IntelEngine errand", IntelEngine_API.ErrandReport(courier, ticket))
    If !Core.SlotHolds(slot, courier)
        DropSlotMark(slot)
        Return false
    EndIf
    Core.DismissFollowerForTask(courier)
    SendErrandLeg(slot, courier, dest, ticket)
    DropSlotMark(slot)
    Return true
EndFunction

Function SendErrandLeg(Int slot, Actor courier, ObjectReference dest, Int ticket)
    If !Core.SlotHolds(slot, courier) || StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") != ticket
        Return
    EndIf
    ObjectReference walkTo = dest
    If !(dest as Actor)
        walkTo = Core.TravelStandIn(courier, dest)
        If !walkTo || !Core.SlotHolds(slot, courier) || StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") != ticket
            Return
        EndIf
    EndIf
    ; Skyrim can keep pathing to the previous stop when the same package
    ; is applied again with a different linked reference. End just our
    ; courier override before changing the target. No AI reset or movement.
    ObjectReference previous = StorageUtil.GetFormValue(courier, "Intel_DestMarker") as ObjectReference
    If previous && previous != dest
        Package prior = Core.GetTravelPackage(Core.SlotSpeeds[slot])
        If prior && ActorUtil.RemovePackageOverride(courier, prior)
            courier.EvaluatePackage()
        EndIf
        If !Core.SlotHolds(slot, courier) || StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") != ticket
            Return
        EndIf
    EndIf
    StorageUtil.SetFormValue(courier, "Intel_DestMarker", dest)
    StorageUtil.SetFormValue(courier, "Intel_TravelFromCell", courier.GetParentCell())
    StorageUtil.UnsetFormValue(courier, "Intel_CurrentWaypoint")
    StorageUtil.SetFloatValue(courier, "Intel_TaskStartTime", Utility.GetCurrentGameTime())
    PO3_SKSEFunctions.SetLinkedRef(courier, walkTo, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(courier, Core.GetTravelPackage(Core.SlotSpeeds[slot]), Core.PRIORITY_TRAVEL, 1)
    Core.InitializeStuckTrackingForSlot(slot, courier)
    Core.InitOffScreenTracking(slot, courier, dest)
    courier.EvaluatePackage()
    Core.RequestTick(Core.UPDATE_INTERVAL)
EndFunction


; One-shot vanilla idles. Never start a looping search, commandeer another scene,
; rotate/lock an actor, equip a dummy prop, or touch the player's animation graph.
Bool Function ErrandCanAct(Actor who)
    Return who && who != Game.GetPlayer() && who.Is3DLoaded() && !who.IsDead() && !who.IsDisabled() \
        && !who.IsInCombat() && !who.IsInDialogueWithPlayer() && !who.GetCurrentScene() \
        && !who.IsBleedingOut() && !who.IsUnconscious() && !who.IsInKillMove() \
        && !who.IsOnMount() && !who.IsSwimming() && who.GetSleepState() == 0 && who.GetSitState() == 0
EndFunction

Function ErrandGesture(Actor who, ObjectReference toward, Int formID)
    If who.IsWeaponDrawn() || who.IsSprinting() || who.IsSneaking() || !toward || !toward.Is3DLoaded()
        Return
    EndIf
    Float heading = who.GetHeadingAngle(toward)
    If heading < -85.0 || heading > 85.0 || who.GetDistance(toward) > 190.0
        Return
    EndIf
    Idle motion = Game.GetFormFromFile(formID, "Skyrim.esm") as Idle
    If motion && !who.IsInCombat() && !who.GetCurrentScene()
        who.PlayIdleWithTarget(motion, toward)
    EndIf
EndFunction

Bool Function ErrandBusy(Actor who)
    Return IntelEngine.IsActorTalking(who) || IntelEngine.IsNPCSpeechPending(who)
EndFunction

; The native receipt is consumed once, even if the next stop has already been chosen.
; Off-screen participants get the same private fact without a local scene or global event.
Bool Function ShowErrandStop(Int slot, Actor courier, Int ticket, ObjectReference dest)
    String[] visit = IntelEngine_API.ErrandExchange(courier, ticket, dest)
    If !visit || visit.Length != 4
        Return false
    EndIf
    String gesture = visit[0]
    Actor other = dest as Actor
    Bool exchange = gesture == "take" || gesture == "give" || gesture == "ask"
    If visit[1] != ""
        IntelEngine_Speech.RememberApart(courier, visit[1])
        If exchange && other && other != Game.GetPlayer() && !other.IsDead()
            IntelEngine_Speech.RememberApart(other, visit[1])
        EndIf
    EndIf
    If visit[3] != "here" || !dest || !dest.Is3DLoaded() || !ErrandCanAct(courier) || Game.GetPlayer().IsInCombat()
        Return false
    EndIf
    If exchange && (!ErrandCanAct(other) || other.IsHostileToActor(courier))
        Return false
    EndIf
    If !Core.SlotHolds(slot, courier) || StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") != ticket
        Return false
    EndIf
    If exchange
        ; Never set a look-at override on the shopkeeper or player.
        courier.SetLookAt(other)
        StorageUtil.SetIntValue(courier, "Intel_ErrandGaze", ticket)
        StorageUtil.SetIntValue(courier, "Intel_ErrandSpeechTicks", 0)
    EndIf
    If gesture == "pick" || gesture == "low"
        If gesture == "low" || dest.GetPositionZ() < courier.GetPositionZ() - 8.0
            ErrandGesture(courier, dest, 0x8B5D3)
        Else
            ErrandGesture(courier, dest, 0x8B5D2)
        EndIf
    ElseIf gesture == "return" || gesture == "give"
        ErrandGesture(courier, dest, 0xB5E20)
        If gesture == "give"
            ErrandGesture(other, courier, 0xB5E1F)
        EndIf
    ElseIf gesture == "take"
        ErrandGesture(other, courier, 0xB5E20)
        ErrandGesture(courier, dest, 0xB5E1F)
    EndIf
    ; One optional spoken response, always from the person at this stop. A busy
    ; room, failed voice request or missing idle never blocks the next leg.
    If exchange && visit[2] != "" && !ErrandBusy(other) && !ErrandBusy(courier) && SkyrimNetApi.GetSpeechQueueSize() == 0
        If Core.SlotHolds(slot, courier) && StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") == ticket \
            && other.Is3DLoaded() && courier.Is3DLoaded() && !other.IsInCombat() && !courier.IsInCombat() \
            && other.GetDistance(courier) <= 420.0
            StorageUtil.SetIntValue(courier, "Intel_ErrandSpeechTicks", 2)
            Core.SendTaskNarration(other, visit[1] + visit[2], courier)
        EndIf
    EndIf
    Return true
EndFunction

Function CheckErrand(Int slot, Actor courier)
    Int ticket = StorageUtil.GetIntValue(courier, "Intel_ErrandTicket")
    ObjectReference dest = StorageUtil.GetFormValue(courier, "Intel_DestMarker") as ObjectReference
    Float since = StorageUtil.GetFloatValue(courier, "Intel_TaskStartTime")
    ; This is the existing travel update. Never suspend the shared task tick for speech.
    ; The signed ticket remembers the verified next leg across a save while they pause.
    Int held = StorageUtil.GetIntValue(courier, "Intel_ErrandPause")
    Int outcome = 0
    If ticket > 0 && (held == ticket || held == -ticket)
        If courier.IsInCombat()
            Return
        EndIf
        If StorageUtil.GetIntValue(courier, "Intel_ErrandGaze") == ticket
            Int ticks = StorageUtil.GetIntValue(courier, "Intel_ErrandSpeechTicks")
            Actor partner = dest as Actor
            If ticks > 0 && partner && courier.Is3DLoaded() && partner.Is3DLoaded() && !partner.IsInCombat() && courier.GetDistance(partner) <= 420.0 && (ErrandBusy(partner) || ErrandBusy(courier))
                StorageUtil.SetIntValue(courier, "Intel_ErrandSpeechTicks", ticks - 1)
                Return
            EndIf
            If !Core.SlotHolds(slot, courier) || StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") != ticket
                Return
            EndIf
            courier.ClearLookAt()
            StorageUtil.SetIntValue(courier, "Intel_ErrandGaze", 0)
        EndIf
        outcome = 1
        If held < 0
            outcome = 4
        EndIf
        StorageUtil.SetIntValue(courier, "Intel_ErrandPause", 0)
    Else
        If ticket <= 0 || !dest || dest.IsDisabled() || (since > 0.0 && (Utility.GetCurrentGameTime() - since) * 24.0 > MAX_TASK_HOURS)
            StorageUtil.SetStringValue(courier, "Intel_Result", "gave_up")
            Core.ClearSlotRestoreFollower(slot, courier)
            Return
        EndIf
        If courier.IsInCombat()
            Return
        EndIf
        ; Elapsed time is never proof of a handover.
        If !courier.Is3DLoaded() && (courier.GetParentCell() != dest.GetParentCell() || courier.GetDistance(dest) > 420.0)
            Core.HandleOffScreenTravel(slot, courier, dest)
        EndIf
        If !Core.SlotHolds(slot, courier) || StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") != ticket
            Return
        EndIf
        outcome = IntelEngine_API.ErrandArrive(courier, ticket, dest)
        If outcome == 0
            Return
        EndIf
        If outcome > 10
            outcome -= 10
            Bool pauseHere = ShowErrandStop(slot, courier, ticket, dest)
            If !Core.SlotHolds(slot, courier) || StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") != ticket
                Return
            EndIf
            If pauseHere && (outcome == 1 || outcome == 4)
                If outcome == 4
                    StorageUtil.SetIntValue(courier, "Intel_ErrandPause", -ticket)
                Else
                    StorageUtil.SetIntValue(courier, "Intel_ErrandPause", ticket)
                EndIf
                Return
            EndIf
        EndIf
    EndIf
    If !Core.SlotHolds(slot, courier) || StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") != ticket
        Return
    EndIf
    If outcome == 2
        ; 4.3: what the owner paid them for the player, handed over before they tell of it.
        Int brought = IntelEngine_Speech.ErrandPurse(courier, ticket)
        If brought > 0
            Core.NotifyPlayer(courier.GetDisplayName() + " gave you " + brought + " septims.")
        EndIf
        IntelEngine_Arcs stories = Quest.GetQuest("IntelEngine_ArcKeeper") as IntelEngine_Arcs
        If stories != None
            Int along = IntelEngine_Speech.ErrandThanks(courier, ticket)
            If along > 0
                stories.ThankWith(along / 100, along % 100, IntelEngine_Speech.ErrandOwner(ticket), "Errands: #" + ticket, courier)
            EndIf
        EndIf
    EndIf
    String report = IntelEngine_API.ErrandReport(courier, ticket)
    If outcome == 4
        ObjectReference handover = IntelEngine_API.ErrandNext(courier, ticket)
        If handover
            StorageUtil.SetStringValue(courier, "Intel_TaskReason", report)
            Core.SetSlotState(slot, courier, 1)
            SendErrandLeg(slot, courier, handover, ticket)
            Core.PushDashboardState()
            Return
        EndIf
        outcome = -1
    EndIf
    If outcome == 1
        StorageUtil.SetStringValue(courier, "Intel_TaskReason", report)
        Core.SetSlotState(slot, courier, 1)
        SendErrandLeg(slot, courier, Game.GetPlayer(), ticket)
        Core.PushDashboardState()
        Return
    EndIf
    If outcome == 2
        StorageUtil.SetStringValue(courier, "Intel_Result", "completed")
    Else
        StorageUtil.SetStringValue(courier, "Intel_Result", "gave_up")
    EndIf
    If outcome > 1 && report != ""
        String toWhom = Game.GetPlayer().GetDisplayName()
        Core.SendTaskNarration(courier, courier.GetDisplayName() + " has reached " + toWhom + " again. " + report + " Give " + toWhom + " a brief firsthand account of this errand. Stick to what happened.", Game.GetPlayer())
    EndIf
    If Core.SlotHolds(slot, courier) && StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") == ticket
        Core.ClearSlotRestoreFollower(slot, courier)
    EndIf
EndFunction
