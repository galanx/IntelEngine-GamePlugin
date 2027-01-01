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
Float Property REPORT_HOURS = 1.0 AutoReadOnly
{How long (game hours) somebody looks around who is to come back and tell, when the player named no time.}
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
    If HasParkedWaiters() || MoreDepartures || columnPeople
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
    Dispatching = false
    If columnPeople
        RecoverColumn()
    Else
        Core.ColumnInProgress = false
    EndIf
    If hasActive || MoreDepartures || columnPeople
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

    ; 4.4: somebody in the saddle. While the game is still taking them up, only the goal is linked, and the rest is done at a later look
    ; (Rides); who sits firmly rides on, to the same goal. Nobody else has a ride on them now: it goes on again at the next look.
    Int taskState = Core.SlotStates[slot]
    Int stands = IntelEngine_Speech.RiderStands(npc)
    Bool later = stands == 1
    Package riding = None
    If stands == 2 && taskState != 2 && StorageUtil.GetIntValue(npc, "Intel_RidePace", -1) == Core.SlotSpeeds[slot]
        riding = Core.GetRidePackage(Core.SlotSpeeds[slot])
    EndIf
    If !later && !riding && (stands != 2 || taskState != 2)      ; (there, and still in the saddle: off it at the next look, Rides)
        later = !Core.RideOff(npc)
    EndIf
    If later
        StorageUtil.SetFloatValue(npc, "Intel_LinkLater", StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0))
    EndIf
    If taskState == 2
        ; Arrived: waiting or lingering. The package overrides survive a save, the linked ref they work
        ; around does not. Without it the sandbox has no place (the NPC drifted off toward home while the
        ; slot still said "waiting at the destination") and a walk toward the player had nothing to walk to.
        RelinkAfterLoad(npc, !later)
        Return
    EndIf
    If taskState == 3
        If later
            PO3_SKSEFunctions.SetLinkedRef(npc, Game.GetPlayer(), Core.IntelEngine_TravelTarget)
            Return
        EndIf
        Float task = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
        Float setOut = StorageUtil.GetFloatValue(npc, "Intel_TaskStartTime", 0.0)
        If riding
            RidesOn(npc, Game.GetPlayer(), Core.GetTravelPackage(Core.SlotSpeeds[slot]), riding)
            Core.InitializeStuckTrackingForSlot(slot, npc)
            Core.InitOffScreenTracking(slot, npc, Game.GetPlayer())
            IntelEngine.ArmProximityArrival(slot, npc as ObjectReference, Game.GetPlayer(), Self, "IntelEngine_Travel", "OnProximityArrived")
        Else
            SetOutBack(slot, npc, task)
        EndIf
        If setOut > 0.0
            StorageUtil.SetFloatValue(npc, "Intel_TaskStartTime", setOut)
        EndIf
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
        If standIn == None
            Return   ; leave the saved target intact, never link a temporary cell reference
        EndIf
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
    StorageUtil.UnsetIntValue(npc, "Intel_RoadStops")

    If later
        PO3_SKSEFunctions.SetLinkedRef(npc, dest, Core.IntelEngine_TravelTarget)
        Return
    ElseIf riding
        RidesOn(npc, dest, travelPkg, riding)
    Else
        PO3_SKSEFunctions.SetLinkedRef(npc, dest, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(npc, travelPkg, Core.PRIORITY_TRAVEL, 1)
        npc.EvaluatePackage()
    EndIf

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

Function RidesOn(Actor npc, ObjectReference goal, Package walk, Package ride)
    {4.4. Somebody who sat on a horse as the game was saved: the walk and the ride over it, linked to their goal again. The walk alone, for
    however short a time, would have them get off.}
    PO3_SKSEFunctions.SetLinkedRef(npc, goal, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, ride, Core.PRIORITY_TRAVEL + 1, 1)
    ActorUtil.AddPackageOverride(npc, walk, Core.PRIORITY_TRAVEL, 1)
    npc.EvaluatePackage()
EndFunction

Function RelinkAfterLoad(Actor npc, Bool evaluate = true)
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
        If standIn == None
            anchor = npc
        ElseIf standIn != anchor
            anchor = standIn
            StorageUtil.SetFormValue(npc, "Intel_DestMarker", anchor)
        EndIf
        ; Same rule as on arrival: a sandbox around a marker that is not loaded crashes the engine.
        If anchor == None || !npc.Is3DLoaded() || !anchor.Is3DLoaded()
            anchor = npc
        EndIf
    EndIf
    PO3_SKSEFunctions.SetLinkedRef(npc, anchor, Core.IntelEngine_TravelTarget)
    If evaluate
        npc.EvaluatePackage()
    EndIf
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
    {With seven values, as in 4.2 and 4.3: SkyrimNet does not run a call whose number of values is not the function's, and somebody
    who once edited the action on its page has a file of their own that calls this one.}
    Return GoAndThen(akNPC, destination, speed, waitForPlayer, companions, thenPlace, thenTime, "")
EndFunction

Bool Function GoAndThen(Actor akNPC, String destination, Int speed = 0, Int waitForPlayer = 1, String companions = "", String thenPlace = "", String thenTime = "", String afterwards = "")
    {4.3+. afterwards: what the player told them to do once they are there: "wait" (as ever, for as long as the setting says or as
    thenTime says), "stay" (until called for: IntelEngine_Stay), "report" (come back and tell). Only for what the player told them.}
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
    Return StartTrip(akNPC, destination, speed, waitForPlayer, false, "SkyrimNet dialogue action", companions, thenPlace, thenTime, afterwards)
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
    Return StartTrip(akNPC, destination, speed, waitForPlayer, isScheduled, taskOrigin, companions, thenPlace, thenTime, "")
EndFunction

 ; A shared trip is a separate choice from sending companions in waves.
; Its one place in the player's task budget lasts until the last walker is
; accounted for. These saved references are authoritative. The native
; progress table is rebuilt from them after a load, with new click tickets.
Actor[] columnPeople
ObjectReference[] columnEnds
Bool[] columnCrossing
Bool[] columnRefresh
Bool[] columnCancel
Int[] columnTickets
Float[] columnStamps
Float[] columnDue
ObjectReference columnVia
String columnGoal
String columnAfter
Float columnDay
Int columnSpeed
Int columnCursor
Bool columnReady = false

Bool Function WalkingTogether(Actor who)
    Return who && columnPeople && columnPeople.Find(who) >= 0
EndFunction

; A lease belongs only to this load and this stack. The native clock
; renews it while we work. A dropped stack loses its mark after 20 seconds,
; just like the slot watcher. Never resume a saved stack into a new roster.
Bool Function ColumnOwns(Int mark)
    Return mark > 0 && IntelEngine_Speech.ColumnPass(3, mark) == mark
EndFunction

Function TravelTogether(String roster, String destination, String after, Int speed, Int epoch)
    ; Deliberately opt in on the dashboard. Never silently expand a spoken
    ; request, a reduced task limit or the existing in-turns command.
    If columnPeople || epoch < 0 || speed < 0 || speed > 2 || destination == "" || (after != "stay" && after != "report")
        Return
    EndIf
    Int mark = IntelEngine_Speech.ColumnPass(0, 0)
    If mark <= 0
        Return
    EndIf
    Int batch = IntelEngine_Speech.DepartureBatch()
    String[] ids = StringUtil.Split(roster, ",")
    If columnPeople || ids.Length < 2 || ids.Length > 24 || StringUtil.GetLength(destination) > 100 || Core.GetMaxConcurrentTasks() < Core.MAX_SLOTS
        IntelEngine_Speech.ColumnPass(4, mark)
        Return
    EndIf
    If !ColumnOwns(mark)
        Return
    EndIf
    Int claimed = Core.ClaimFreeAgentSlot()
    If !ColumnOwns(mark)
        Return
    EndIf
    If claimed < 0
        IntelEngine_Speech.ColumnPass(4, mark)
        Core.NotifyPlayer("No more companions fit this trip under the current task limit.")
        Return
    EndIf
    columnGoal = destination
    columnAfter = after
    columnDay = Utility.GetCurrentGameTime()
    columnSpeed = speed
    columnCursor = 0
    columnVia = None
    columnReady = false
    columnEnds = new ObjectReference[24]
    columnCrossing = new Bool[24]
    columnRefresh = new Bool[24]
    columnCancel = new Bool[24]
    columnTickets = new Int[24]
    columnStamps = new Float[24]
    columnDue = new Float[24]
    columnPeople = new Actor[24]
    Core.ColumnInProgress = true
    Core.ReleaseSlotClaim(claimed)
    Core.RequestTick(Core.UPDATE_INTERVAL)
    ; Reserve the roster before pausing even the first follow. Every member
    ; resolves their own persistent marker. JoinColumn compares it with the
    ; other members' actual place, rejecting homes, doors and moving targets.
    Int i = 0
    Int count = 0
    While i < ids.Length && batch == IntelEngine_Speech.DepartureBatch() && ColumnOwns(mark) && columnPeople
        Actor who = Game.GetFormEx(IntelEngine.ParseFormID(ids[i])) as Actor
        If who && columnPeople.Find(who) < 0 && MayWaitToGo(who) && !Core.RefusesTask(who, "GoToLocation") && (count == 0 || WantsAlong(columnPeople[0], who))
            ObjectReference dest = ResolveDestination(who, destination)
            If dest && IntelEngine.GetLastResolvedHomeCellId() == 0 && MayWaitToGo(who) && ColumnOwns(mark) && columnPeople
                Int joinedTicket = IntelEngine_Speech.JoinColumn(who, dest, destination, after, speed, columnDay, epoch, batch, mark)
                If joinedTicket > 0 && ColumnOwns(mark) && columnPeople
                    columnPeople[count] = who
                    columnTickets[count] = joinedTicket
                    columnEnds[count] = dest
                    count += 1
                EndIf
            EndIf
        EndIf
        i += 1
    EndWhile
    If !ColumnOwns(mark) || !columnPeople
        Return
    EndIf
    If count >= 2 && batch == IntelEngine_Speech.DepartureBatch()
        ; One road decision for the whole party. Only a real intermediate
        ; marker, never the first person's own stand-in, can be shared.
        ObjectReference crossing = IntelEngine_Speech.ViaRoad(columnPeople[0], columnEnds[0])
        If !ColumnOwns(mark) || !columnPeople
            Return
        EndIf
        If crossing && crossing != columnEnds[0]
            columnVia = crossing
        EndIf
        i = 0
        While i < count && batch == IntelEngine_Speech.DepartureBatch() && ColumnOwns(mark) && columnPeople
            If !columnCancel[i] && StillFreeInColumn(columnPeople[i])
                BeginColumnMember(i, batch, mark)
            ElseIf ColumnOwns(mark) && columnPeople
                columnCancel[i] = true
            EndIf
            i += 1
        EndWhile
        ; Allow all links to settle together, without one latent wait for
        ; each NPC. An interrupted setup is unwound, never claimed as a trip.
        ; The dashboard can pause normal waits while its page stays open.
        Utility.WaitMenuMode(0.1)
        If !ColumnOwns(mark) || !columnPeople
            Return
        EndIf
        columnReady = batch == IntelEngine_Speech.DepartureBatch()
    EndIf
    Int leaving = 0
    i = 0
    While i < count && ColumnOwns(mark) && columnPeople
        If !columnReady || columnCancel[i] || !OwnsColumnMember(i) || batch != IntelEngine_Speech.DepartureBatch()
            CloseColumnMember(i, "cancelled", mark)
        Else
            leaving += 1
            If columnPeople[i].Is3DLoaded() && !Core.IsHeldByTalk(columnPeople[i])
                columnPeople[i].EvaluatePackage()
            Else
                columnRefresh[i] = true
            EndIf
            Core.DebugMsg("Travel party: " + columnPeople[i].GetDisplayName() + " set out for " + destination)
        EndIf
        i += 1
    EndWhile
    If !ColumnOwns(mark) || !columnPeople
        Return
    EndIf
    If leaving == 0
        Core.NotifyPlayer("Choose a nearby, available follower and a public destination.")
    ElseIf leaving < ids.Length
        Int refused = ids.Length - leaving
        Core.NotifyPlayer(refused + " could not join the departure list.")
    EndIf
    ReleaseEmptyColumn(mark)
    IntelEngine_Speech.ColumnPass(4, mark)
EndFunction

Bool Function StillFreeInColumn(Actor npc)
    ; The native mirror reserves this person already. A new task, dismissal,
    ; wait, scene or appointment while the roster formed takes precedence.
    Return npc && npc.IsPlayerTeammate() && npc.Is3DLoaded() && !npc.IsDead() && !npc.IsDisabled() && !npc.IsInCombat() \
        && !KeptBySetting(npc) && npc.GetActorValue("WaitingForPlayer") == 0.0 && !Core.HeldByTheGame(npc) \
        && Core.FindSlotByActor(npc) < 0 && !IntelEngine_Speech.StayOpen(npc) && !npc.IsInFaction(Core.IntelEngine_TaskFaction) \
        && StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) < 0.0 && StorageUtil.GetFloatValue(npc, "Intel_ScheduledStartTime", -1.0) < 0.0
EndFunction

Bool Function OwnsColumnMember(Int index)
    Actor npc = columnPeople[index]
    Return npc && columnStamps[index] > 0.0 && Core.StillOn(npc, columnStamps[index], 1) && Core.FindSlotByActor(npc) < 0
EndFunction

Function BeginColumnMember(Int index, Int batch, Int mark)
    If !ColumnOwns(mark) || !columnPeople
        Return
    EndIf
    Actor npc = columnPeople[index]
    Float started = Core.TaskStamp()
    ; The ordinary trip estimate schedules one repair of an off-screen
    ; order. It is never proof of arrival and never a reason to move anyone.
    Float estimate = IntelEngine.CalculateDeadlineFromDistance(npc, columnEnds[index], false, 0.5, 18.0)
    Bool allowed = StillFreeInColumn(npc)
    If !ColumnOwns(mark) || !columnPeople
        Return
    EndIf
    If !allowed || columnCancel[index] || batch != IntelEngine_Speech.DepartureBatch()
        columnCancel[index] = true
        Return
    EndIf
    columnDue[index] = estimate
    columnStamps[index] = started
    StorageUtil.SetFloatValue(npc, "Intel_TaskAllocatedAt", started)
    StorageUtil.SetFloatValue(npc, "Intel_TaskStartedRT", Utility.GetCurrentRealTime())
    StorageUtil.SetIntValue(npc, "Intel_State", 1)
    StorageUtil.SetIntValue(npc, "Intel_Slot", -1)
    StorageUtil.SetIntValue(npc, "Intel_Speed", columnSpeed)
    StorageUtil.SetStringValue(npc, "Intel_TaskType", "travel")
    StorageUtil.SetStringValue(npc, "Intel_Target", columnGoal)
    StorageUtil.SetStringValue(npc, "Intel_TaskOrigin", "Director")
    StorageUtil.SetFormValue(npc, "Intel_DestMarker", columnEnds[index])
    npc.AddToFaction(Core.IntelEngine_TaskFaction)
    Core.ReleaseFromBardHold(npc, true)
    Core.ListTaskRow(npc, "travel", columnGoal)
    If !ColumnOwns(mark) || !columnPeople || columnCancel[index] || !OwnsColumnMember(index) || batch != IntelEngine_Speech.DepartureBatch()
        Return
    EndIf
    Core.DismissFollowerForTask(npc)
    If !ColumnOwns(mark) || !columnPeople || !OwnsColumnMember(index)
        Return
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_LeftForTask", 1)
    columnCrossing[index] = columnVia != None
    If !columnCancel[index] && batch == IntelEngine_Speech.DepartureBatch()
        LinkColumnMember(index, true, mark)
    EndIf
EndFunction

Function LinkColumnMember(Int index, Bool initial, Int mark, Bool restoring = false)
    If !ColumnOwns(mark) || !columnPeople || !OwnsColumnMember(index) || columnCancel[index]
        Return
    EndIf
    Actor npc = columnPeople[index]
    ObjectReference dest = columnEnds[index]
    Bool loaded = npc.Is3DLoaded()
    If !loaded
        ; Low-process actors keep their existing package. Re-link to
        ; the real destination and do the single restart on reattachment.
        columnCrossing[index] = false
    EndIf
    If columnCrossing[index] && columnVia && !columnVia.IsDisabled() && !columnVia.IsDeleted()
        dest = columnVia
    Else
        columnCrossing[index] = false
    EndIf
    If !dest || dest.IsDeleted() || dest.IsDisabled()
        columnCancel[index] = true
        Return
    EndIf
    Package pace = Core.GetTravelPackage(columnSpeed)
    If !pace
        columnCancel[index] = true
        Return
    EndIf
    Bool dropped = !initial && loaded && !restoring
    If dropped
        ; Let the engine see the old walk end before reusing the pace.
        columnRefresh[index] = true
        Core.LetGoOfPace(npc, pace)
        If !ColumnOwns(mark) || !columnPeople || columnCancel[index] || !OwnsColumnMember(index)
            Return
        EndIf
        loaded = npc.Is3DLoaded()
        ; Streaming during the package wait can make the crossing unobservable.
        ; Hand off now, without another sample or a distant evaluation.
        If !loaded
            columnCrossing[index] = false
            dest = columnEnds[index]
        EndIf
        If !dest || dest.IsDeleted() || dest.IsDisabled()
            columnCancel[index] = true
            Return
        EndIf
    EndIf
    If !ColumnOwns(mark) || !columnPeople
        Return
    EndIf
    PO3_SKSEFunctions.SetLinkedRef(npc, dest, Core.IntelEngine_TravelTarget)
    Bool talking = loaded && Core.IsHeldByTalk(npc)
    columnRefresh[index] = !loaded || talking
    If !columnCancel[index] && OwnsColumnMember(index) && (initial || dropped || restoring) && ColumnOwns(mark)
        ActorUtil.AddPackageOverride(npc, pace, Core.PRIORITY_TRAVEL, 1)
        If !initial && !talking && npc.Is3DLoaded()
            npc.EvaluatePackage()
        EndIf
    EndIf
EndFunction

Function ReleaseEmptyColumn(Int mark)
    If !ColumnOwns(mark)
        Return
    EndIf
    Int i = 0
    While columnPeople && i < columnPeople.Length
        If columnPeople[i]
            Return
        EndIf
        If columnTickets[i] > 0
            IntelEngine_Speech.LeaveColumn(None, columnTickets[i], mark)
            columnTickets[i] = 0
        EndIf
        i += 1
    EndWhile
    ; Assign from typed, unallocated locals. A bare None here emits an
    ; invalid array cast on the Skyrim VM when the last walker leaves.
    Actor[] noPeople
    ObjectReference[] noEnds
    Bool[] noFlags
    Float[] noTimes
    Int[] noTickets
    columnReady = false
    columnPeople = noPeople
    columnEnds = noEnds
    columnCrossing = noFlags
    columnRefresh = noFlags
    columnCancel = noFlags
    columnStamps = noTimes
    columnDue = noTimes
    columnTickets = noTickets
    columnVia = None
    columnGoal = ""
    columnAfter = ""
    Core.ColumnInProgress = false
EndFunction

Function CloseColumnMember(Int index, String outcome, Int mark)
    If !ColumnOwns(mark) || !columnPeople
        Return
    EndIf
    Actor npc = columnPeople[index]
    If OwnsColumnMember(index)
        If outcome == "arrived"
            Bool reports = columnAfter == "report"
            Float until = -1.0
            If reports
                until = Utility.GetCurrentGameTime() + REPORT_HOURS / 24.0
            EndIf
            ; No invented report or arrival. Timed returns use the same stay
            ; and ordinary return slots as someone already waiting there.
            If columnCancel[index] || !IntelEngine_Stay.Begins(npc, columnGoal, until, reports)
                outcome = "cancelled"
            ElseIf columnCancel[index]
                IntelEngine_Stay.Replaced(npc)
                outcome = "cancelled"
            EndIf
        EndIf
        If !ColumnOwns(mark) || !columnPeople || !OwnsColumnMember(index)
            Return
        EndIf
        Core.DebugMsg("Travel party: " + npc.GetDisplayName() + " ended " + outcome)
        StorageUtil.SetStringValue(npc, "Intel_Result", outcome)
        Core.SaveTaskToHistory(npc, "travel", columnGoal, outcome, "", "")
        If OwnsColumnMember(index) && ColumnOwns(mark)
            Core.ReleaseAgent(npc, -1)
        EndIf
    EndIf
    If !ColumnOwns(mark) || !columnPeople
        Return
    EndIf
    IntelEngine_Speech.LeaveColumn(npc, columnTickets[index], mark)
    columnTickets[index] = 0
    columnEnds[index] = None
    columnPeople[index] = None
EndFunction

Function CancelColumn()
    Int i = 0
    While columnPeople && i < columnPeople.Length
        columnCancel[i] = true
        i += 1
    EndWhile
    Int mark = IntelEngine_Speech.ColumnPass(1, 0)
    If mark <= 0
        Return
    EndIf
    i = 0
    While columnPeople && i < columnPeople.Length
        If columnPeople[i]
            CloseColumnMember(i, "cancelled", mark)
        EndIf
        i += 1
    EndWhile
    ReleaseEmptyColumn(mark)
    IntelEngine_Speech.ColumnPass(4, mark)
EndFunction

Bool Function MayLeaveColumn(Actor npc)
    ; Never take over someone's appointment or a partially staged group.
    If !columnReady || !WalkingTogether(npc) || StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
        Return false
    EndIf
    If StorageUtil.FormListFind(self, "Intel_ParkedWaiters", npc as Form) >= 0
        Return false
    EndIf
    Int i = columnPeople.Find(npc)
    Return i >= 0 && !columnCancel[i] && OwnsColumnMember(i)
EndFunction

Bool Function LeaveForOrder(Actor npc, Float before)
    ; Four members can be relinking in the same check. Give it time to
    ; finish, well within the new order's 30-second slot reservation.
    If !WalkingTogether(npc)
        Return false
    EndIf
    Int i = columnPeople.Find(npc)
    If i < 0 || !columnTickets
        Return false
    EndIf
    Int ticket = columnTickets[i]
    Float booking = StorageUtil.GetFloatValue(npc, "Intel_ScheduledStartTime", -1.0)
    Int mark = IntelEngine_Speech.ColumnPass(1, 0)
    Int tries = 10
    While mark == 0 && tries > 0
        Utility.WaitMenuMode(0.2)
        If !columnPeople || columnPeople[i] != npc || columnTickets[i] != ticket || columnCancel[i]
            Return false
        EndIf
        mark = IntelEngine_Speech.ColumnPass(1, 0)
        tries -= 1
    EndWhile
    If mark <= 0
        ; The caller knows who asked and reports direct requests only.
        Return false
    EndIf
    Bool freed = false
    If MayLeaveColumn(npc) && !Core.HeldByTheGame(npc) && !Core.LeftTheParty(npc) && ColumnOwns(mark)
        ; The actor, their appointment, party and order must still match.
        If columnPeople[i] == npc && columnTickets[i] == ticket && (before < 0.0 || before == columnStamps[i]) \
            && StorageUtil.GetFloatValue(npc, "Intel_ScheduledStartTime", -1.0) == booking
            ; Carry only this follower's pause until the next order starts.
            StorageUtil.SetIntValue(npc, "Intel_FollowCarried", 1)
            CloseColumnMember(i, "cancelled", mark)
            StorageUtil.UnsetIntValue(npc, "Intel_FollowCarried")
            If ColumnOwns(mark)
                ReleaseEmptyColumn(mark)
                freed = !WalkingTogether(npc)
            EndIf
        EndIf
    EndIf
    IntelEngine_Speech.ColumnPass(4, mark)
    Return freed
EndFunction

Function StopColumnMember(Actor npc, Int ticket)
    If !npc || !columnPeople
        Return
    EndIf
    Int i = columnPeople.Find(npc)
    If i < 0 || (ticket != 0 && ticket != columnTickets[i])
        Return
    EndIf
    columnCancel[i] = true
    ; If a check is in progress, let its next sample start here.
    columnCursor = i
    Int mark = IntelEngine_Speech.ColumnPass(1, 0)
    If mark <= 0
        Return
    EndIf
    CloseColumnMember(i, "cancelled", mark)
    ReleaseEmptyColumn(mark)
    IntelEngine_Speech.ColumnPass(4, mark)
EndFunction

Function RecoverColumn()
    If !columnPeople
        Return
    EndIf
    Int mark = IntelEngine_Speech.ColumnPass(2, 0)
    If mark <= 0
        Return
    EndIf
    Core.ColumnInProgress = true
    Int batch = IntelEngine_Speech.DepartureBatch()
    ; The restore lease cleared the native party and only its own busy
    ; flags. Discard EVERY saved ticket before registering anyone, including
    ; missing references that could alias a new ticket after a restart.
    columnTickets = new Int[24]
    If !columnDue
        columnDue = new Float[24]
    EndIf
    Int i = 0
    While columnPeople && i < columnPeople.Length && ColumnOwns(mark)
        Actor npc = columnPeople[i]
        If npc
            If columnReady && !columnCancel[i] && OwnsColumnMember(i) && !Core.LeftTheParty(npc)
                Int fresh = IntelEngine_Speech.JoinColumn(npc, columnEnds[i], columnGoal, columnAfter, columnSpeed, columnDay, -1, batch, mark)
                If !ColumnOwns(mark) || !columnPeople
                    Return
                EndIf
                columnTickets[i] = fresh
            EndIf
            If columnTickets[i] <= 0
                CloseColumnMember(i, "cancelled", mark)
            Else
                StorageUtil.UnsetFloatValue(npc, "Intel_TaskStartedRT")
                Core.ListTaskRow(npc, "travel", columnGoal)
                LinkColumnMember(i, false, mark, true)
            EndIf
        EndIf
        i += 1
    EndWhile
    ReleaseEmptyColumn(mark)
    IntelEngine_Speech.ColumnPass(4, mark)
EndFunction

Function CheckColumn()
    ; There is no new timer. Four members are sampled per travel tick.
    ; Linked refs continue to guide everybody else through unloaded cells.
    If !columnPeople
        Return
    EndIf
    Int mark = IntelEngine_Speech.ColumnPass(1, 0)
    If mark < 0
        ; The VM dropped a setup/recovery stack. Reconcile before advancing.
        RecoverColumn()
    EndIf
    If mark <= 0
        Return
    EndIf
    Int walked = 0
    Int checked = 0
    Bool changed = false
    Float day = Utility.GetCurrentGameTime()
    While columnPeople && walked < columnPeople.Length && checked < 4 && ColumnOwns(mark)
        Int i = columnCursor
        columnCursor = (columnCursor + 1) % columnPeople.Length
        walked += 1
        Actor npc = columnPeople[i]
        If npc
            checked += 1
            Int step = -1
            Bool talking = npc.Is3DLoaded() && Core.IsHeldByTalk(npc)
            If !columnCancel[i] && OwnsColumnMember(i) && !Core.LeftTheParty(npc) && !Core.OrderedElsewhere(-1, npc)
                step = IntelEngine_Speech.ColumnStep(npc, columnTickets[i], columnEnds[i], columnVia, columnCrossing[i], day, mark, talking)
            EndIf
            If !ColumnOwns(mark) || !columnPeople
                Return
            EndIf
            If step == 5
                ; Missing mirror is pending recovery, never a cancellation.
                IntelEngine_Speech.ColumnPass(4, mark)
                RecoverColumn()
                Return
            EndIf
            If step < 0 || columnCancel[i]
                CloseColumnMember(i, "cancelled", mark)
                changed = true
            ElseIf step == 1
                CloseColumnMember(i, "arrived", mark)
                changed = true
            ElseIf step == 4
                CloseColumnMember(i, "timeout", mark)
                changed = true
            ElseIf step == 0 && columnDue && columnDue[i] > 0.0 && day >= columnDue[i] && !talking && !npc.Is3DLoaded() && !npc.IsInCombat() && !Core.HeldByTheGame(npc)
                ; Low-process positions can stop updating even with a live
                ; package. Reassert the owned goal and pace once. Never
                ; MoveTo, evaluate a distant NPC, or declare them arrived.
                If ColumnOwns(mark) && columnPeople && !columnCancel[i] && OwnsColumnMember(i) && !npc.Is3DLoaded()
                    columnDue[i] = 0.0
                    LinkColumnMember(i, false, mark, true)
                EndIf
            ElseIf step == 2 || step == 3 || (step == 0 && !talking && columnRefresh[i] && npc.Is3DLoaded() && !npc.IsInCombat() && !Core.HeldByTheGame(npc))
                ; A deferred package evaluation after speech resumes the same leg.
                ; Only the road handoff or a recovery can skip its approach.
                Bool passed = columnCrossing[i] && step != 0
                If passed
                    columnCrossing[i] = false
                EndIf
                LinkColumnMember(i, false, mark)
                If passed && ColumnOwns(mark) && columnPeople && !columnCancel[i]
                    Core.DebugMsg("Travel party: " + npc.GetDisplayName() + " linked to final destination, loaded=" + npc.Is3DLoaded())
                EndIf
            EndIf
        ElseIf columnTickets[i] > 0
            IntelEngine_Speech.LeaveColumn(None, columnTickets[i], mark)
            columnTickets[i] = 0
            changed = true
        EndIf
    EndWhile
    If !ColumnOwns(mark)
        Return
    EndIf
    If changed
        ReleaseEmptyColumn(mark)
    EndIf
    IntelEngine_Speech.ColumnPass(4, mark)
    If changed
        Core.PushDashboardState()
    EndIf
EndFunction

Bool MoreDepartures = false
Bool Dispatching = false

Function ListDepartures(String roster, String destination, String after, Int speed, Int epoch)
    ; One event per player choice. If the first companion left, the others can still come.
    Int batch = IntelEngine_Speech.DepartureBatch()
    String[] ids = StringUtil.Split(roster, ",")
    If ids.Length == 0 || ids.Length > 24 || StringUtil.GetLength(destination) > 100 || epoch < 0
        Return
    EndIf
    Int i = 0
    Int denied = 0
    ObjectReference first = None
    While i < ids.Length && batch == IntelEngine_Speech.DepartureBatch()
        Int id = IntelEngine.ParseFormID(ids[i])
        Actor who = Game.GetFormEx(id) as Actor
        If id == 0 || !MayWaitToGo(who)
            denied += 1
        Else
            ; Resolve once for the whole roster. Each traveller's own target
            ; is checked against this place when their turn comes.
            If !first
                first = ResolveDestination(who, destination)
                If !first
                    TellNoWay(who, destination, true)
                    Return
                EndIf
            EndIf
            If !JoinLine(who, destination, after, speed, epoch, first, batch)
                denied += 1
            EndIf
        EndIf
        i += 1
    EndWhile
    If denied > 0
        Core.NotifyPlayer(denied + " could not join the departure list.")
    EndIf
EndFunction

Bool Function MayWaitToGo(Actor who)
    Return who && who.IsPlayerTeammate() && !KeptBySetting(who) && FreeToJoin(who) && ReadyToSetOut(who)
EndFunction

Bool Function JoinLine(Actor who, String destination, String after, Int speed, Int epoch, ObjectReference expected, Int batch)
    ; No reservation, no "departed" event, no altered package. The companion is free until their turn.
    If !expected || !IntelEngine_Speech.JoinDepartures(who, destination, after, speed, Utility.GetCurrentGameTime(), epoch, expected, batch)
        Return false
    EndIf
    If !MoreDepartures
        MoreDepartures = true
        Core.RequestTick(Core.UPDATE_INTERVAL)
    EndIf
    Return true
EndFunction

Function NextInLine()
    ; At most one per existing task tick, even if all five seats become free.
    ; A ticket cannot pass from one person (or a cancelled order) to another.
    If Dispatching
        Return
    EndIf
    Dispatching = true
    Int batch = IntelEngine_Speech.DepartureBatch()
    MoreDepartures = false
    Int ticket = IntelEngine_Speech.NextDeparture(Utility.GetCurrentGameTime())
    If ticket != 0
        MoreDepartures = true
        Core.RequestTick(Core.UPDATE_INTERVAL)
    EndIf
    If ticket < 0
        Core.NotifyPlayer("A day has passed. Those who could not set out are free of the order.")
    ElseIf ticket > 0 && SlotWantedUntil <= 0.0 && Core.FindFreeAgentSlot() >= 0
        TryDeparture(ticket, batch)
    EndIf
    Dispatching = false
EndFunction

Bool Function KeepTheirTurn(Actor who)
    ; Combat, a scene or a brief loss of sight is a delay. Death, dismissal,
    ; another order or a new stay ends the reservation instead.
    If !who || who.IsDead() || who.IsDeleted() || !who.IsPlayerTeammate() || KeptBySetting(who)
        Return false
    EndIf
    Return Core.FindSlotByActor(who) < 0 && !Core.WaitsWithoutSlot(who) && IntelEngine_Speech.StaySince(who) < 0.0 && \
        StorageUtil.GetFloatValue(who, "Intel_ScheduledStartTime", -1.0) < 0.0 && StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0) < 0.0
EndFunction

Function TryDeparture(Int ticket, Int batch)
    Actor who = IntelEngine_Speech.WaitingTraveller(ticket)
    ; Check again even if the actor is still nearby. A new stay or appointment takes precedence.
    String goal = IntelEngine_Speech.DepartureGoal(ticket)
    ObjectReference actual = None
    Int home = 0
    If goal == "" || batch != IntelEngine_Speech.DepartureBatch()
        Return
    EndIf
    If MayWaitToGo(who)
        actual = ResolveDestination(who, goal)
        home = IntelEngine.GetLastResolvedHomeCellId()
    ElseIf KeepTheirTurn(who)
        IntelEngine_Speech.PostponeDeparture(ticket)
        Return
    EndIf
    If actual && !MayWaitToGo(who)
        If KeepTheirTurn(who)
            IntelEngine_Speech.PostponeDeparture(ticket)
            Return
        EndIf
        actual = None
    EndIf
    ; An empty answer means cancellation, one field means they or the
    ; destination are no longer available. Only the original place is accepted.
    String[] order = IntelEngine_Speech.TakeDeparture(ticket, who, actual)
    If who && order.Length > 0
        Bool started = false
        If order.Length == 3 && actual && batch == IntelEngine_Speech.DepartureBatch()
            ; [0] receives the task stamp as usual. The optional second
            ; element carries the reset generation for this single call.
            Float[] joining = new Float[2]
            joining[1] = batch as Float
            IntelEngine_Meet.Hold(who, actual, goal, home, -1.0)
            started = BeginJourney(who, goal, order[2] as Int, 1, false, "Director", "", "", "", order[1], false, joining, None, -1.0, false)
            IntelEngine_Meet.LetGoOfHeld(who)
        EndIf
        If !started
            Core.NotifyPlayer(who.GetDisplayName() + " could not set out with the others.")
        EndIf
        Core.PushDashboardState()
    EndIf
EndFunction

Bool Function ReadyToSetOut(Actor who)
    ; The existing native follower check includes party membership, distance,
    ; combat, quest involvement and outstanding tasks. Never displace an open stay.
    Return who && IntelEngine_Speech.CanTravelInCompany(who) && who.GetActorValue("WaitingForPlayer") == 0.0 && IntelEngine_Speech.StaySince(who) < 0.0 && !Core.TakenOverElsewhere(who) && Core.DirectorCanDispatch(who)
EndFunction

Bool Function StartTrip(Actor akNPC, String destination, Int speed, Int waitForPlayer, Bool isScheduled, String taskOrigin, String companions, String thenPlace, String thenTime, String afterwards)
    ; This entry point does not need the stamp. The VM requires a typed array for the output parameter.
    Float[] tripStart = new Float[1]
    Return BeginJourney(akNPC, destination, speed, waitForPlayer, isScheduled, taskOrigin, companions, thenPlace, thenTime, afterwards, false, tripStart, None, -1.0, false)
EndFunction

Bool Function BeginJourney(Actor akNPC, String destination, Int speed, Int waitForPlayer, Bool isScheduled, String taskOrigin, String companions, String thenPlace, String thenTime, String afterwards, Bool agreed, Float[] joining, Actor leader, Float led, Bool ordered)
    ; Consent belongs to this call. A companion's caller also needs the exact task that was accepted,
    ; since a successful start can be replaced while they finish speaking.
    ; leader, led: whose trip a companion joins, and its stamp (BringOnTrip). It has to stand once they have been allowed.
    ; ordered: the player's order although nobody waits there (waitForPlayer 0): whoever comes along on a lead.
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
    ; The player is named among those who come along: then they lead the way there and wait for the player when
    ; the player falls behind (NPCTasks.LeadTheWay), and the question is whether they may lead the player there.
    ; It was a trip of their own, the player left standing, and the question whether they may travel there (Ciri,
    ; 2026-12-12: an outing agreed, then "let's get to Rorikstead" with the player and Heidi named, four times
    ; over). Others named come along as on any group trip, unless they are with the player already.
    If !isScheduled && taskOrigin == "SkyrimNet dialogue action" && companions != "" && !IntelEngine.IsNoneWord(companions) \
        && Core.NPCTasks != None && IntelEngine_Speech.NamedIn(Game.GetPlayer(), companions)
        Float[] guiding = new Float[1]
        guiding[0] = -1.0
        ; (Whose idea it is goes with it: it decides for the guide's own stay as for that of the others, BringOnTrip.)
        If !Core.NPCTasks.LeadFor(akNPC, destination, speed, taskOrigin, waitForPlayer, guiding)
            Return false
        EndIf
        ; The others come along on this very lead. Called off or replaced as they finished speaking, it takes nobody with it.
        If guiding[0] >= 0.0
            Actor[] unasked = new Actor[4]
            BringOnTrip(akNPC, unasked, destination, speed, waitForPlayer, taskOrigin, companions, true, "", "", guiding[0])
        EndIf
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

    ; 4.3+: what they are to do once they are there (GoAndThen). A second place, a meeting and an idea of their own have their
    ; own timing.
    Bool secondLeg = !isScheduled && thenPlace != "" && !IntelEngine.IsNoneWord(thenPlace)
    Float previousTask = -1.0
    If !isScheduled
        previousTask = StorageUtil.GetFloatValue(akNPC, "Intel_TaskAllocatedAt", -1.0)
    EndIf
    Bool sent = !isScheduled && waitForPlayer == 1 && !secondLeg
    Int after = 0
    Float span = -1.0
    Float until = -1.0
    If sent && ((afterwards != "" && !IntelEngine.IsNoneWord(afterwards)) || (thenTime != "" && !IntelEngine.IsNoneWord(thenTime)))
        Float[] plan = IntelEngine_Speech.TripPlan(afterwards, thenTime)
        If plan.Length != 3
            Return false
        EndIf
        after = plan[0] as Int
        span = plan[1]
        until = plan[2]
        Core.DebugMsg("GoToLocation: " + akNPC.GetDisplayName() + ", once there: '" + afterwards + "', '" + thenTime + "' -> " + after + ", " + span + " h, until day " + until)
        ; 4.4: a time was said and cannot be read. With a figure in it they ask again before anything changes, and what they are on goes
        ; on. Without one they go: until the player is back, or for an ordinary wait. Told so of the trip they are on already, that trip
        ; keeps the plan it has, and they ask: a stay does not turn into a wait for a word nobody could read.
        If span <= 0.0 && until <= 0.0
            Int meant = UnreadTime(after, thenTime)
            If meant < 0 || (meant != after && Core.IsDuplicateTask(akNPC, "travel", destination))
                Core.TellFailure(akNPC, akNPC.GetDisplayName() + " could not make out how long they were to stay at '" + destination + "' (\"" + thenTime + "\") and would like to be told again. Nothing has changed so far.")
                Return false
            EndIf
            after = meant
        EndIf
    EndIf

    ; No group order changes a prior order, even to the same destination.
    Bool fromCompany = taskOrigin == "Director" && afterwards != ""
    Int batch = 0
    If fromCompany && joining && joining.Length == 2
        batch = joining[1] as Int
    EndIf
    If fromCompany && (!ReadyToSetOut(akNPC) || Core.FindSlotByActor(akNPC) >= 0 || (batch > 0 && batch != IntelEngine_Speech.DepartureBatch()))
        Return false
    EndIf
    ; Duplicate action guard
    Bool requested = !isScheduled && waitForPlayer == 1 && taskOrigin == "SkyrimNet dialogue action" && leader == None
    If columnPeople && Core.WalkerChangingOrder(akNPC, requested)
        Return false
    EndIf
    Bool adds = false
    If Core.IsDuplicateTask(akNPC, "travel", destination)
        ; 4.4: on their way there or there already, and now told where to go on to: that trip gets its second stop, once.
        adds = secondLeg && TakesSecondStop(akNPC)
        If !adds
            Return sent && PlanAnew(akNPC, after, span, until)
        EndIf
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
    ObjectReference held = IntelEngine_Meet.HeldGoal(akNPC, destination)     ; 4.4: looked up when the order was given, from where it was given
    ObjectReference destMarker = held
    If held == None
        destMarker = ResolveDestination(akNPC, destination)
    EndIf
    If destMarker == None
        TellNoWay(akNPC, destination, taskOrigin == "Director")
        Return false
    EndIf
    ; Read at once: the next resolution (for any NPC) replaces it, and the prompt below can take a while.
    Int homeCellId = IntelEngine.GetLastResolvedHomeCellId()
    If held != None
        homeCellId = StorageUtil.GetIntValue(akNPC, "Intel_HeldHome")
        until = StorageUtil.GetFloatValue(akNPC, "Intel_HeldUntilDay", -1.0)
    EndIf

    ; A slot has to be there: a free one, or the one this NPC's current task gives up.
    If Core.FindFreeAgentSlot() < 0 && Core.FindSlotByAgent(akNPC) < 0
        Core.DebugMsg("GoToLocation: No free slots")
        Core.TellFailure(akNPC, akNPC.GetDisplayName() + " cannot take on another task right now.")
        Return false
    EndIf

    ; A5 (GitHub #69): "go to A, then meet me at B". The second leg is a meeting at B, arranged once the trip is allowed.
    ; Its place and time are checked before anyone is asked, like the first leg's: one that cannot be found or read
    ; ends the whole request with the reason, so nothing is half done.
    String legTime = thenTime
    Float beforeBooking = -1.0
    Float legOnward = -1.0   ; only when we estimate both legs here
    If secondLeg
        ; A follower the settings keep from arranging meetings: the calendar would refuse the second stop, after the player had
        ; allowed it and what they were on had been called off.
        If MeetingKeptBySetting(akNPC)
            Core.NotifyPlayer(akNPC.GetDisplayName() + " stays: the second stop could not be arranged.")
            Return false
        EndIf
        beforeBooking = StorageUtil.GetFloatValue(akNPC, "Intel_ScheduledStartTime", -1.0)
        ; Estimate from the named anchor. Moving a travel marker here would also move the first leg's goal.
        ObjectReference thenRef = IntelEngine.ResolveSkyrimNetPlace(akNPC, thenPlace)
        If thenRef == None
            thenRef = IntelEngine.ResolveAnyDestination(akNPC, thenPlace)
        EndIf
        If thenRef == None
            Core.TellFailure(akNPC, akNPC.GetDisplayName() + " does not know a place called '" + thenPlace + "' to meet at: nothing was arranged.")
            Return false
        EndIf
        If legTime == "" || IntelEngine.IsNoneWord(legTime)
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
        ; 4.4: no room in the calendar for it (an appointment of their own would be the one it replaces). Asked before anybody is
        ; asked or called off: they went to the first place all the same, and the second was dropped without a word.
        If !Core.Schedule || (Core.Schedule.FindFreeScheduleSlot() < 0 && Core.Schedule.FindScheduleSlotByAgent(akNPC) < 0)
            TellNoSecondStop(akNPC, thenPlace)
            Return false
        EndIf
    EndIf
    ; 4.4: part of an order they already have (Core.ComesOfOrder)
    If !isScheduled && !agreed && Core.ComesOfOrder(akNPC, None, destination, "", taskOrigin)
        Return false
    EndIf
    ; MCM task confirmation prompt (skip for scheduled meetings - player already agreed)
    Actor[] party = new Actor[4]     ; who the window names besides them: allowed with the same answer
    If !isScheduled && agreed
        ; (A follower the settings keep from being sent off stays all the same.)
        If KeptBySetting(akNPC)
            Return false
        EndIf
    ElseIf !isScheduled
        String asked = akNPC.GetDisplayName() + " wants to travel to " + destination + "."
        If secondLeg
            asked = akNPC.GetDisplayName() + " wants to travel to " + destination + ", then meet you at " + thenPlace + "."
        ElseIf after == 1
            asked = akNPC.GetDisplayName() + " wants to travel to " + destination + ", and stay there until you call for them."
        ElseIf after == 2
            asked = akNPC.GetDisplayName() + " wants to travel to " + destination + ", then come back and tell you."
        EndIf
        asked = IntelEngine_Speech.PlainWay(asked, destination, akNPC)
        If !IntelEngine.IsNoneWord(companions) && IsAskedAbout(akNPC, taskOrigin)
            ; 4.4: one order for several is one question. Each part is translated by itself: a pack knows the sentence of one.
            String along = PartyOf(akNPC, companions, false, secondLeg, party)
            If along != ""
                asked = IntelEngine.L(asked) + " " + IntelEngine.L("Coming along: " + along + ".")
            EndIf
        EndIf
        Int confirmResult = Core.ShowTaskConfirmationForAction(akNPC, asked, "GoToLocation", taskOrigin)
        If confirmResult == 1
            Core.ToldNotNow(akNPC, IntelEngine_Speech.PlainWay("go to " + destination, destination, akNPC))
            Return false
        ElseIf confirmResult == 2
            Return false
        EndIf
    EndIf
    ; The window can be open for a while: for a companion the leader's trip has to stand still, and they have to be free to go.
    If leader != None && (LeaderIsGone(leader, led, secondLeg) || akNPC.IsDead() || akNPC.IsDisabled() || akNPC.IsInCombat() || !WantsAlong(leader, akNPC))
        Return false
    EndIf
    ; A companion's confirmation can outlast a change of cell, a quest hold, an appointment or the last free slot.
    ; A second leg added to an existing trip already has a slot and its own booking checks.
    If leader != None && !adds
        If !CanComeAlong(leader, akNPC) || !FreeToJoin(akNPC) || KeptBySetting(akNPC) || Core.FindFreeAgentSlot() < 0
            Return false
        EndIf
    EndIf
    If secondLeg && MeetingKeptBySetting(akNPC)
        If leader == None
            Core.NotifyPlayer(akNPC.GetDisplayName() + " stays: the second stop could not be arranged.")
        EndIf
        Return false
    EndIf
    If adds
        ; (The calendar asks once more whether it still is that trip, with the appointment it had: Schedule.BookingUnchanged.)
        If !Core.Schedule.BookMeeting(akNPC, thenPlace, legTime, "Second leg", previousTask, beforeBooking, legOnward)
            Return false
        EndIf
        If joining
            joining[0] = previousTask
        EndIf
        Int under = Core.FindSlotByAgent(akNPC)
        If Core.HoldsTask(under, akNPC, previousTask) && Core.SlotStates[under] == 1
            StorageUtil.SetIntValue(akNPC, "Intel_WaitForPlayer", 0)      ; (as on any first leg)
            SetPlan(akNPC, 0, -1.0, -1.0)
        EndIf
        If waitForPlayer == 1 && Core.HoldsTask(under, akNPC, previousTask)
            IntelEngine_Stay.Replaced(akNPC)     ; (they had set out on their own idea, and now the player sends them on)
        EndIf
        OthersJoin(akNPC, party, destination, speed, waitForPlayer, taskOrigin, companions, true, legTime, "", previousTask, destMarker)
        Return true
    EndIf
    If taskOrigin == "IntelEngine scout" && (homeCellId != 0 || !IntelEngine_API.CanScout(akNPC) || !Core.DirectorCanDispatch(akNPC))
        Return false
    EndIf
    ; Recheck in Core at handoff. A newer order can arrive while the confirmation is open,
    ; including while the old task's slot is being looked up.
    Int slot = -1
    If taskOrigin != "IntelEngine scout" && !fromCompany
        ; A walker has no individual slot to give up. Reserve the new
        ; task before ending the shared walk, after destination and consent.
        If columnPeople && WalkingTogether(akNPC)
            slot = Core.ClaimFreeAgentSlot()
            If slot < 0
                Core.ReportWalkerBusy(akNPC, requested)
                Return false
            EndIf
        EndIf
        If !Core.OverrideForTrip(akNPC, previousTask, secondLeg, beforeBooking, !isScheduled)
            If slot >= 0
                Core.ReleaseSlotClaim(slot)
                Core.ReportWalkerBusy(akNPC, requested)
            EndIf
            Core.DebugMsg("GoToLocation: prior task still held or changed during confirmation")
            Return false
        EndIf
    ElseIf !isScheduled
        Float activeTask = StorageUtil.GetFloatValue(akNPC, "Intel_TaskAllocatedAt", -1.0)
        If activeTask >= 0.0 && activeTask != previousTask
            Return false
        EndIf
        If secondLeg
            Float activeBooking = StorageUtil.GetFloatValue(akNPC, "Intel_ScheduledStartTime", -1.0)
            If activeBooking >= 0.0 && activeBooking != beforeBooking
                Return false
            EndIf
        EndIf
    EndIf

    ; A reset that ran during resolution or a prompt revokes even an order
    ; that had already left the list but not yet claimed a slot.
    If batch > 0 && batch != IntelEngine_Speech.DepartureBatch()
        Return false
    EndIf
    ; Find free slot
    If slot < 0
        slot = Core.ClaimFreeAgentSlot()
    EndIf
    If slot < 0
        Core.DebugMsg("GoToLocation: No free slots")
        If taskOrigin != "IntelEngine scout" && !fromCompany
            Core.UndoLateStart(akNPC)
        EndIf
        Core.TellFailure(akNPC, akNPC.GetDisplayName() + " cannot take on another task right now.")
        Return false
    EndIf

    ; During destination resolution the follower may have been dismissed, taken a
    ; different job, entered a scene or been told to wait. Release just our reservation.
    If fromCompany && (!ReadyToSetOut(akNPC) || Core.FindSlotByActor(akNPC) >= 0 || (batch > 0 && batch != IntelEngine_Speech.DepartureBatch()))
        Core.ReleaseSlotClaim(slot)
        Return false
    EndIf

    ; Anti-trespass: unlock home door if destination is a home. Only for somebody who belongs there, or whom the player
    ; meets in the player's own home: else they wait at the door (IntelEngine_Doors).
    Int homeDoor = 1
    If homeCellId != 0
        homeDoor = IntelEngine_Doors.OpenFor(homeCellId, akNPC, Game.GetPlayer())
    EndIf
    ; 4.4: picking the slot and opening the door gave others a turn, and in it a second order can have begun for this very person. That
    ; is the later one, and it counts: with this one going on as well they were in two slots, with the marks of both, and the first
    ; of the two was held until the hourly sweep. (A meeting whose hour has come goes on, as before: no order takes its place.)
    If !isScheduled
        Int theirs = -1
        If fromCompany || leader != None
            theirs = Core.FindSlotByActor(akNPC)
        Else
            theirs = Core.FindSlotByAgent(akNPC)
        EndIf
        If (theirs >= 0 && theirs != slot) || (batch > 0 && batch != IntelEngine_Speech.DepartureBatch())
            Core.DebugMsg("GoToLocation: " + akNPC.GetDisplayName() + " was given another order as this one began - that one counts")
            Core.ReleaseSlotClaim(slot)
            If homeCellId != 0
                GivesHomeBack(akNPC, -2.0)      ; (no task's stamp: what the other order has opened stays open)
            EndIf
            Return false
        EndIf
    EndIf
    If homeCellId != 0
        If homeDoor == 2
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
    Float began = Core.AllocateSlot(slot, akNPC, "travel", destination, speed, taskOrigin)
    If batch > 0 && batch != IntelEngine_Speech.DepartureBatch()
        If Core.HoldsTask(slot, akNPC, began)
            Core.CancelCurrentTask(akNPC, true)
        ElseIf StorageUtil.GetFloatValue(akNPC, "Intel_TaskAllocatedAt", -1.0) == began
            ; Reset cleared the alias inside AllocateSlot, before it wrote its
            ; tracking arrays. Only undo the abandoned claim, never its replacement.
            If Core.FindSlotByAgent(akNPC) < 0
                ReferenceAlias orphan = Core.GetAgentAlias(slot)
                If orphan && !orphan.GetActorReference() && Core.SlotStates[slot] == 1 && Core.SlotTaskTypes[slot] == "travel"
                    Core.ClearSlot(slot, false)
                EndIf
                If Core.FindSlotByAgent(akNPC) < 0 && StorageUtil.GetFloatValue(akNPC, "Intel_TaskAllocatedAt", -1.0) == began
                    Core.ReleaseAgent(akNPC, -1)
                EndIf
            EndIf
        EndIf
        Return false
    EndIf
    If joining
        joining[0] = began
    EndIf
    ; Only a new trip replaces the previous party. BringOnTrip marks its members after this returns.
    StorageUtil.UnsetFormValue(akNPC, "Intel_PartyLeader")
    StorageUtil.UnsetIntValue(akNPC, "Intel_PlayerWasThere")
    ordered = ordered || waitForPlayer == 1 || isScheduled
    ; Whoever comes along is told what this one was told. With a second stop nobody waits at the first (waitForPlayer is 0 below), but
    ; it is the player's order all the same, and ends a stay of theirs too.
    Int othersWait = waitForPlayer

    If secondLeg
        ; The second leg, once the first has its slot (booked before, it stayed when the first could not start): a
        ; meeting that sends them on from wherever they are when its time comes and has them wait there for the
        ; player (asked no second time: the window named both legs).
        If Core.Schedule.BookMeeting(akNPC, thenPlace, legTime, "Second leg", began, beforeBooking, legOnward)
            ; Ownership and departure time are recorded with the appointment. A newer trip, even with
            ; the same destination, or a different booking may already have taken its place.
            If !Core.HoldsTask(slot, akNPC, began)
                Return false
            EndIf
            waitForPlayer = 0
        Else
            ; 4.4: the last room went to somebody else meanwhile, or the place is gone (they have been told why). Half of what was
            ; asked is not what was agreed: nobody sets out, and whoever walked with the player goes on doing so. (Nothing for the
            ; task history: there was no trip.)
            Core.DebugMsg("GoToLocation: the second leg to '" + thenPlace + "' could not be arranged - nobody sets out")
            If Core.HoldsTask(slot, akNPC, began)
                Core.SlotTaskTypes[slot] = ""
                StorageUtil.SetStringValue(akNPC, "Intel_Result", "cancelled")
                Core.ClearSlot(slot)
                Core.NotifyPlayer(akNPC.GetDisplayName() + " stays: the second stop could not be arranged.")
            EndIf
            Return false
        EndIf
    EndIf
    ; 4.4: called off or replaced since it had its slot: the plan, the goal and the door below are not written over another trip's, and
    ; a stay goes on, the one from before or one begun meanwhile.
    If !Core.HoldsTask(slot, akNPC, began)
        Core.DebugMsg(akNPC.GetDisplayName() + ": trip replaced or called off as it was arranged")
        Return true
    EndIf
    If ordered
        IntelEngine_Stay.Replaced(akNPC)     ; (a later order of the player's: not a trip of their own from where they stay)
        If !Core.HoldsTask(slot, akNPC, began)
            Return true
        EndIf
    EndIf

    ; Store wait hours - deadline will be calculated on arrival, not now
    StorageUtil.SetFloatValue(akNPC, "Intel_WaitHours", waitHours)
    If sent
        SetPlan(akNPC, after, span, until)
    EndIf
    If homeDoor == 0
        StorageUtil.SetIntValue(akNPC, "Intel_ShutOut", 1)     ; (ReportLine)
    EndIf

    ; Self-motivated flag: NPC went on their own, no player expectation
    StorageUtil.SetIntValue(akNPC, "Intel_WaitForPlayer", waitForPlayer)

    ; Store destination marker
    StorageUtil.SetFormValue(akNPC, "Intel_DestMarker", destMarker)
    If leader && led >= 0.0
        BindRideParty(akNPC, began, leader, led)
    EndIf
    ; Where they set out from: someone sent out of the room the player is in is not brought back into it on arrival.
    StorageUtil.SetFormValue(akNPC, "Intel_TravelFromCell", akNPC.GetParentCell())

    ; What the others are told of the time there. They join on every way out of here on which the trip stands, also where the
    ; leader is there already (OthersJoin asks).
    String joinTime = ""
    String joinAfter = ""
    If sent
        joinTime = thenTime
        joinAfter = afterwards
    ElseIf secondLeg
        joinTime = legTime
    EndIf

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
        If !Core.HoldsTask(slot, akNPC, began) || Core.SlotTaskTypes[slot] != "travel" || Core.SlotStates[slot] != 1 \
            || StorageUtil.GetFormValue(akNPC, "Intel_DestMarker") != destMarker
            Core.DebugMsg(akNPC.GetDisplayName() + ": trip replaced, cancelled or already over before setting off")
            OthersJoin(akNPC, party, destination, speed, othersWait, taskOrigin, companions, secondLeg, joinTime, joinAfter, began, destMarker)
            Return true
        EndIf
    EndIf

    ; Stop following — traveling implies leaving the player. Only now, after the wait: done before it, a
    ; follower stood there for the length of the sentence with every package taken away.
    If !Core.LeavesForTask(slot, akNPC, began)
        Return true
    EndIf

    ; Already inside the place they are asked to go to: arrived, without a false start toward its outside door.
    If ArrivedByBeingInside(slot, akNPC)
        Core.RequestTick(Core.UPDATE_INTERVAL)
        OthersJoin(akNPC, party, destination, speed, othersWait, taskOrigin, companions, secondLeg, joinTime, joinAfter, began, destMarker)
        Return true
    EndIf

    If !Core.SetsOut(slot, akNPC, began, destMarker, speed)
        Return true      ; (called off meanwhile)
    EndIf

    ; A proximity callback can finish the trip the moment we arm it. Publish
    ; only while this departure is current, before arming that callback.
    If !Core.HoldsTask(slot, akNPC, began) || Core.SlotTaskTypes[slot] != "travel" || Core.SlotStates[slot] != 1 \
        || StorageUtil.GetFormValue(akNPC, "Intel_DestMarker") != destMarker
        OthersJoin(akNPC, party, destination, speed, othersWait, taskOrigin, companions, secondLeg, joinTime, joinAfter, began, destMarker)
        Return true
    EndIf
    ; Report the departure only after this trip owns its package. A refused,
    ; cancelled or already completed trip did not send anyone down the road.
    SkyrimNetApi.RegisterEvent("intel_task_event", IntelEngine_Speech.PlainWay(akNPC.GetDisplayName() + " departed for " + destination + " (task in progress)", destination, akNPC), akNPC, None)
    String notice = akNPC.GetDisplayName() + " headed off to " + destination
    notice = IntelEngine_Speech.PlainWay(notice, destination, akNPC)
    Core.NotifyPlayer(notice)

    If !Core.HoldsTask(slot, akNPC, began) || Core.SlotTaskTypes[slot] != "travel" || Core.SlotStates[slot] != 1 \
        || StorageUtil.GetFormValue(akNPC, "Intel_DestMarker") != destMarker
        OthersJoin(akNPC, party, destination, speed, othersWait, taskOrigin, companions, secondLeg, joinTime, joinAfter, began, destMarker)
        Return true
    EndIf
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
    OthersJoin(akNPC, party, destination, speed, othersWait, taskOrigin, companions, secondLeg, joinTime, joinAfter, began, destMarker)
    Return true
EndFunction

Function OthersJoin(Actor leader, Actor[] agreed, String destination, Int speed, Int waitForPlayer, String taskOrigin, String companions, Bool twoStops, String thenTime, String afterwards, Float began, ObjectReference expected)
    {4.4. The people named come along on the trip that began then, if it stands: under way, or there already (BringOnTrip asks). With a
    second stop they go on to it as well. (Called off by now: nobody else sets out for it.)}
    If IntelEngine.IsNoneWord(companions) || (twoStops && !HasSecondStop(leader))
        Return
    EndIf
    ArrangeCompany(leader, agreed, destination, speed, waitForPlayer, taskOrigin, companions, false, thenTime, afterwards, began, expected)
EndFunction

Bool Function TakesSecondStop(Actor who)
    {4.4. On an ordinary trip, on the way or waiting there, that has no second stop yet? A meeting, an item errand and the way back to the
    player have their own end.}
    Int slot = Core.FindSlotByAgent(who)
    If slot < 0 || Core.SlotTaskTypes[slot] != "travel" || (Core.SlotStates[slot] != 1 && Core.SlotStates[slot] != 2)
        Return false
    EndIf
    Return StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0) >= 0.0 && StorageUtil.GetIntValue(who, "Intel_IsScheduledMeeting") != 1 \
        && StorageUtil.GetIntValue(who, "Intel_ErrandTicket") <= 0 && StorageUtil.GetIntValue(who, "Intel_Afterwards") != 3 && !HasSecondStop(who)
EndFunction

Bool Function MeetingKeptBySetting(Actor who)
    {4.4. A follower whom the player's settings keep from arranging meetings (Core.ShowTaskConfirmationForAction, "ScheduleMeeting"), also
    while an errand has them away from the player. A second stop is a meeting.}
    Return Core.StoryEngine != None && Core.StoryEngine.SkipFollowerScheduleMeeting \
        && (who.IsPlayerTeammate() || StorageUtil.GetIntValue(who, "Intel_WasFollower") == 1)
EndFunction

Int Function UnreadTime(Int after, String said)
    {4.4. Asked of a time that could not be read (TripPlan): what is meant all the same (StayMeant.h)? -1: a definite time, by the figure
    in it, whatever they do there: it is asked about. 1: a stay (after 1) without an end, or one that ends when the player comes back or
    calls: "until I call you", "until I am back from the mine". 0: some other end nobody here can tell ("until the storm is over", "until
    I hear the merchant is back"): they go and wait as long as anybody waits. Nobody stays behind for the end of a sentence.}
    If said == "" || IntelEngine.IsNoneWord(said)
        Return after
    EndIf
    Return IntelEngine_Speech.StayMeant(after, said, Game.GetPlayer().GetDisplayName())
EndFunction

Function TellNoSecondStop(Actor who, String thenPlace)
    {4.4. "Go to A, then meet me at B", and B cannot be put in the calendar: the player reads it, and they know that nothing came of it.}
    Core.NotifyPlayer(who.GetDisplayName() + " stays: there is no room in the calendar for the second stop.")
    Core.TellFailure(who, who.GetDisplayName() + " has too many appointments to go on to '" + thenPlace + "' afterwards: nothing was arranged and nobody has set out.")
EndFunction

Bool Function HasSecondStop(Actor who)
    {On the first of two legs, with the second still to come?}
    Return StorageUtil.GetIntValue(who, "Intel_SecondLeg") == 1 && StorageUtil.GetStringValue(who, "Intel_ScheduledOrigin") == "Second leg"
EndFunction

Function TellNoWay(Actor who, String destination, Bool onPage, String task = "travel to")
    {4.4. A destination that leads nowhere, told as it is, with what would help. Where the name fits several places, those are named, so
    that whoever asked can say which one is meant. Nobody sets out toward a guess. onPage: ordered on the dashboard, where the player
    reads notices. task: also "lead the way to" (NPCTasks.LeadWhereAsked).}
    String fits = IntelEngine_Speech.TravelChoices(destination)
    String order = who.GetDisplayName() + " was asked to " + task + " '" + destination + "'"
    If fits == ""
        If onPage
            Core.NotifyPlayer("No way to '" + destination + "' was found.")
        EndIf
        Core.TellFailure(who, order + " but a route could not be determined. Nobody has set out: the name of a town, a building, a landmark or a person would help.")
        Return
    EndIf
    If onPage
        Core.NotifyPlayer("Which place is meant by '" + destination + "'? " + fits)
    EndIf
    Core.TellFailure(who, order + ", but it is not clear which place is meant. It could be: " + fits + ". Nobody has set out yet.")
EndFunction

; =============================================================================
; ANOTHER DESTINATION FOR A TRIP UNDER WAY (4.4)
; =============================================================================

Bool Function MayRedirect(Int slot, Actor who)
    {On the way to where the player sent them, and nothing else hangs on that place: not a meeting (it has its own hour and place), an
    item errand, a trip of their own idea or the first leg of two, the way back to the player, or a trip not yet begun.}
    If who == None || who.IsDead() || !Core.SlotHolds(slot, who) || Core.SlotTaskTypes[slot] != "travel" || Core.SlotStates[slot] != 1
        Return false
    EndIf
    Return StorageUtil.GetIntValue(who, "Intel_WaitForPlayer") == 1 && StorageUtil.GetIntValue(who, "Intel_LeftForTask") == 1 \
        && StorageUtil.GetIntValue(who, "Intel_IsScheduledMeeting") != 1 && StorageUtil.GetIntValue(who, "Intel_ErrandTicket") <= 0 \
        && StorageUtil.GetIntValue(who, "Intel_Afterwards") != 3 && StorageUtil.GetIntValue(who, "Intel_TravelLingering") == 0
EndFunction

Bool Function IsTripCard(Int slot, Actor who, String data)
    {The card that was clicked still is this trip: the same person, start and goal (as in Core.ChangeCardPace).}
    Float at = StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0)
    Float sentAt = IntelEngine.StoryResponseGetField(data, "tripStart") as Float
    Float delta = (at - sentAt) * 1000000.0   ; compare in millionths of a day, like Core.SameStamp
    Return Core.SlotTargetNames[slot] == IntelEngine.StoryResponseGetField(data, "tripTarget") && delta <= 10.0 && delta >= -10.0
EndFunction

Bool Function RedirectTrip(Actor who, String destination, String data)
    {The dashboard: somebody on a trip of the player's goes somewhere else instead. The new place is found first: where that fails they
    keep walking to the old one. Same slot, plan for once they are there, party and paused follow. The player hears what came of it
    either way.}
    If who == None
        Return false
    EndIf
    Int slot = IntelEngine.StoryResponseGetField(data, "tripSlot") as Int
    If destination == "" || StringUtil.GetLength(destination) > 100 || IntelEngine.IsNoneWord(destination)
        Return false
    EndIf
    If !MayRedirect(slot, who) || !IsTripCard(slot, who, data)
        Core.NotifyPlayer(who.GetDisplayName() + " is not on that trip any more, or cannot be sent elsewhere right now.")
        Return false
    EndIf
    If IntelEngine.StringToLower(destination) == IntelEngine.StringToLower(Core.SlotTargetNames[slot])
        Core.NotifyPlayer(who.GetDisplayName() + " is already on the way there.")
        Return false
    EndIf
    If Core.RefusesTask(who, "RedirectTrip")
        Return false
    EndIf
    ; No look at this slot while its goal changes hands (CheckTravelSlot).
    Bool held = HoldSlotMark(slot)
    Int tries = 0
    While !held && tries < 10
        Utility.Wait(0.2)
        held = HoldSlotMark(slot)
        tries += 1
    EndWhile
    Bool changed = false
    If held
        changed = RedirectNow(slot, who, destination, data)
        DropSlotMark(slot)
    Else
        Core.NotifyPlayer(who.GetDisplayName() + " is not on that trip any more, or cannot be sent elsewhere right now.")
    EndIf
    Return changed
EndFunction

Bool Function RedirectNow(Int slot, Actor who, String destination, String data)
    ObjectReference before = StorageUtil.GetFormValue(who, "Intel_DestMarker") as ObjectReference
    ObjectReference goal = ResolveDestination(who, destination)     ; (never moves the marker they are walking to)
    If goal == None
        ; Said to the player alone: they never heard of it, and are still walking.
        String fits = IntelEngine_Speech.TravelChoices(destination)
        If fits != ""
            Core.NotifyPlayer("Which place is meant by '" + destination + "'? " + fits)
        Else
            Core.NotifyPlayer("No way to '" + destination + "' was found.")
        EndIf
        Core.NotifyPlayer(who.GetDisplayName() + " keeps going to " + Core.SlotTargetNames[slot] + ".")
        Return false
    EndIf
    Int homeCellId = IntelEngine.GetLastResolvedHomeCellId()
    If goal == before
        Core.NotifyPlayer(who.GetDisplayName() + " is already on the way there.")
        Return false
    EndIf
    Int bit = 1
    Int k = 0
    While k < slot
        bit *= 2
        k += 1
    EndWhile
    ; Looking the place up took a while: they may have arrived, been called off or been given something else.
    If !MayRedirect(slot, who) || !IsTripCard(slot, who, data) || StorageUtil.GetFormValue(who, "Intel_DestMarker") != before || (ArrivingSlots / bit) % 2 == 1
        Core.NotifyPlayer(who.GetDisplayName() + " is not on that trip any more, or cannot be sent elsewhere right now.")
        Return false
    EndIf
    ; A look that has just found them at the old goal finishes no arrival while the goal changes (OnArrival).
    ArrivingSlots += bit
    ; Another stamp: whatever still comes back from a wait for the old goal finds a task that is not its own (Core.HoldsTask).
    ; What has to be asked of others is asked before it, so that all of the new goal is written down in one go.
    Float old = StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0)
    Float began = Core.TaskStamp()
    Cell from = who.GetParentCell()
    String[] names = Core.SlotTargetNames
    If Core.SlotStates[slot] != 1 || !Core.HoldsTask(slot, who, old) || StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0) != old
        ArrivingSlots -= bit
        Return false     ; (over in this very moment: nothing of it has been touched)
    EndIf
    StorageUtil.SetFloatValue(who, "Intel_TaskAllocatedAt", began)
    If StorageUtil.GetFloatValue(who, "Intel_Reckoned", -2.0) == old
        StorageUtil.SetFloatValue(who, "Intel_Reckoned", began)
    EndIf
    If StorageUtil.GetFloatValue(who, "Intel_SecondLegOf", -2.0) == old
        StorageUtil.SetFloatValue(who, "Intel_SecondLegOf", began)     ; (MayRedirect lets no first leg through: should it ever, its second stop stays its own)
    EndIf
    StorageUtil.SetFormValue(who, "Intel_DestMarker", goal)
    StorageUtil.UnsetFormValue(who, "Intel_CurrentWaypoint")
    StorageUtil.SetIntValue(who, "Intel_RoadStops", -1)
    names[slot] = destination
    StorageUtil.SetStringValue(who, "Intel_Target", destination)
    StorageUtil.SetFormValue(who, "Intel_TravelFromCell", from)
    StorageUtil.UnsetIntValue(who, "Intel_PlayerWasThere")
    StorageUtil.UnsetFloatValue(who, "Intel_CapCheckX")
    StorageUtil.UnsetFloatValue(who, "Intel_CapCheckY")
    ; The home the old trip needed is put back as it was found; the new one is opened by the same rules as for any trip.
    StorageUtil.UnsetIntValue(who, "Intel_UnlockedHomeCellId")
    StorageUtil.UnsetIntValue(who, "Intel_ShutOut")
    StorageUtil.UnsetIntValue(who, "Intel_ToldShutDoor")
    ; From here on others get their turn. Each step asks first whether it is still this trip: with another order in its place, the
    ; watch, the home and the walk are that one's.
    IntelEngine.DisarmProximityArrival(slot)
    If StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0) == began
        IntelEngine.UpdateSlotState(slot, who, 1, "travel", destination, StorageUtil.GetStringValue(who, "Intel_TaskOrigin"), began, StorageUtil.GetStringValue(who, "Intel_TaskReason"))
    EndIf
    If StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0) == began
        GivesHomeBack(who, began)
    EndIf
    If homeCellId != 0 && OpensHome(who, homeCellId, began) == 0
        StorageUtil.SetIntValue(who, "Intel_ShutOut", 1)
    EndIf
    ; The same package put on again with another target keeps the old one: it comes off first (as in SendErrandLeg).
    Int speed = Core.SlotSpeeds[slot]
    Package prior = Core.GetTravelPackage(speed)
    If prior && StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0) == began
        If who.Is3DLoaded()
            Core.LetGoOfPace(who, prior)
        Else
            ActorUtil.RemovePackageOverride(who, prior)
        EndIf
    EndIf
    ArrivingSlots -= bit
    If !Core.HoldsTask(slot, who, began)
        ; Called off in these few frames. What was written down after its end took everything off goes as well, unless they
        ; or the slot have something new by now.
        If Core.SlotStates[slot] == 0
            Core.SlotTargetNames[slot] = ""
            IntelEngine.ClearSlotState(slot)
        EndIf
        If Core.FindSlotByAgent(who) < 0
            Core.ReleaseAgent(who, -1)
        EndIf
        Return false
    EndIf
    Core.UnlistTaskRow(who)
    Core.ListTaskRow(who, "travel", destination)
    ; From here on as any trip sets out (StartTrip).
    If !ArrivedByBeingInside(slot, who)
        If !Core.SetsOut(slot, who, began, goal, speed)
            Return false
        EndIf
        If !Core.HoldsTask(slot, who, began) || Core.SlotStates[slot] != 1 || StorageUtil.GetFormValue(who, "Intel_DestMarker") != goal
            Return true
        EndIf
        SkyrimNetApi.RegisterEvent("intel_task_event", IntelEngine_Speech.PlainWay(who.GetDisplayName() + " turned toward " + destination + " instead (task in progress)", destination, who), who, None)
        Core.NotifyPlayer(IntelEngine_Speech.PlainWay(who.GetDisplayName() + " headed off to " + destination, destination, who))
        If !Core.HoldsTask(slot, who, began) || Core.SlotStates[slot] != 1 || StorageUtil.GetFormValue(who, "Intel_DestMarker") != goal
            Return true
        EndIf
        Core.InitializeStuckTrackingForSlot(slot, who)
        Core.InitOffScreenTracking(slot, who, goal)
        IntelEngine.ArmProximityArrival(slot, who as ObjectReference, goal, Self, "IntelEngine_Travel", "OnProximityArrived")
    EndIf
    Core.RequestTick(Core.UPDATE_INTERVAL)
    Core.DebugMsg(who.GetDisplayName() + " redirected to " + destination)
    Return true
EndFunction

Int Function OpensHome(Actor who, Int homeCellId, Float began)
    {4.4. A home is opened for somebody in the middle of a trip (RedirectNow, HandleArrival, CheckWaiting), and noted on them. As
    IntelEngine_Doors.OpenFor; -1: the trip is not theirs any more, and nothing of it is open. Doors are kept by who they are open
    for and not by trip: opened a moment late, the home stood open until whatever they were given instead was over.}
    Actor player = Game.GetPlayer()
    If StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0) != began
        Return -1
    EndIf
    Int way = IntelEngine_Doors.OpenFor(homeCellId, who, player)
    If StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0) != began
        GivesHomeBack(who, began)
        Return -1
    EndIf
    If way == 2
        StorageUtil.SetIntValue(who, "Intel_UnlockedHomeCellId", homeCellId)
    EndIf
    Return way
EndFunction

Function GivesHomeBack(Actor who, Float began)
    {4.4. Whatever was opened for them is not needed any more. That goes for every home at once: with another order in the place of
    this trip by now, the home that one has opened is asked for again (still open: nobody has looked since).}
    IntelEngine_Doors.ErrandOver(who)
    If StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0) != began
        Int theirs = StorageUtil.GetIntValue(who, "Intel_UnlockedHomeCellId")
        If theirs != 0
            IntelEngine_Doors.OpenFor(theirs, who, Game.GetPlayer())
        EndIf
    EndIf
EndFunction

Function SetPlan(Actor npc, Int after, Float span, Float until)
    {What they do once they are there (GoAndThen): 0 wait, 1 stay until called for, 2 come back and tell; span: for so many game
    hours, counted from when they are there; until: to this day. Read on arrival (HandleArrival).}
    StorageUtil.SetIntValue(npc, "Intel_Afterwards", after)
    StorageUtil.SetFloatValue(npc, "Intel_PlanToldRT", Utility.GetCurrentRealTime())   ; (PlanAnew)
    StorageUtil.UnsetFloatValue(npc, "Intel_WaitUntil")
    StorageUtil.UnsetIntValue(npc, "Intel_WaitNamed")
    If span > 0.0
        StorageUtil.SetFloatValue(npc, "Intel_WaitHours", span)
        StorageUtil.SetIntValue(npc, "Intel_WaitNamed", 1)
    ElseIf until > 0.0
        StorageUtil.SetFloatValue(npc, "Intel_WaitUntil", until)
        StorageUtil.SetIntValue(npc, "Intel_WaitNamed", 1)
    ElseIf after == 2
        StorageUtil.SetFloatValue(npc, "Intel_WaitHours", REPORT_HOURS)
    Else
        StorageUtil.SetFloatValue(npc, "Intel_WaitHours", ClampFloat(Core.GetDefaultWaitHours(), MIN_WAIT_HOURS, MAX_WAIT_HOURS))
    EndIf
    If StorageUtil.GetFormValue(npc, "Intel_HeldGoal") != None
        StorageUtil.UnsetIntValue(npc, "Intel_WaitNamed")      ; (4.4, IntelEngine_Meet: for the player, and not for so and so long: over once they have met)
    EndIf
EndFunction

Bool Function StandsThere(Int slot, Actor npc, ObjectReference goal)
    {4.4. They have just brought somebody to the very spot they are to wait at (IntelEngine_Meet): arrived, with no false start.}
    Bool there = Core.NPCTasks.EscortIsAt(npc, goal, None) != None
    If there
        PO3_SKSEFunctions.SetLinkedRef(npc, goal, Core.IntelEngine_TravelTarget)
        OnArrival(slot, npc)
    EndIf
    Return there
EndFunction

Float Function PlannedUntil(Actor npc)
    {Until when somebody who is there now waits.}
    Float now = Utility.GetCurrentGameTime()
    Float named = StorageUtil.GetFloatValue(npc, "Intel_WaitUntil", 0.0)
    If named > 0.0
        If named < now + 1.0 / 24.0
            named = now + 1.0 / 24.0      ; (they came after the hour they were to leave at)
        EndIf
        Return named
    EndIf
    Float waitHours = StorageUtil.GetFloatValue(npc, "Intel_WaitHours")
    If waitHours <= 0.0
        waitHours = Core.GetDefaultWaitHours()
    EndIf
    Return now + waitHours / 24.0
EndFunction

Bool Function SamePlan(Actor npc, Int after, Float span, Float until)
    {Is this, word for word, what they are to do there already?}
    If after != StorageUtil.GetIntValue(npc, "Intel_Afterwards") || StorageUtil.GetIntValue(npc, "Intel_WaitNamed") != 1
        Return false
    EndIf
    Float named = StorageUtil.GetFloatValue(npc, "Intel_WaitUntil")
    If span > 0.0
        Return named <= 0.0 && StorageUtil.GetFloatValue(npc, "Intel_WaitHours") == span
    EndIf
    Return until > 0.0 && named == until
EndFunction

Bool Function PlanAnew(Actor npc, Int after, Float span, Float until)
    {Told once more to go where they are on the way to, or already wait: what they do there is what changes ("and stay there until I
    call you", said after they had agreed to go). False: nothing does, it is the same order twice.}
    Int slot = Core.FindSlotByAgent(npc)
    If slot < 0 || Core.SlotTaskTypes[slot] != "travel" || StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1 \
        || StorageUtil.GetIntValue(npc, "Intel_WaitForPlayer") != 1 || StorageUtil.GetIntValue(npc, "Intel_Afterwards") == 3
        Return false
    EndIf
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
    Int stage = Core.SlotStates[slot]
    If (stage != 1 && stage != 2) || (after == StorageUtil.GetIntValue(npc, "Intel_Afterwards") && span <= 0.0 && until <= 0.0)
        Return false
    EndIf
    ; 4.4: the very same plan once more. An order can be handed over twice, or be given again by the model in a later turn: "wait
    ; there for four hours" then began its four hours anew each time. It counts only when the player has said something near them
    ; since the plan was made.
    If SamePlan(npc, after, span, until) && !Core.PlayerSpokeSince(npc, StorageUtil.GetFloatValue(npc, "Intel_PlanToldRT"))
        Core.DebugMsg(npc.GetDisplayName() + ": the same plan a second time, and the player has said nothing new - left as it is")
        Return false
    EndIf
    SetPlan(npc, after, span, until)
    Core.DebugMsg(npc.GetDisplayName() + ": the same trip, with another plan for once they are there (" + after + ")")
    If stage == 2
        Float waitUntil = PlannedUntil(npc)
        If after == 1 || waitUntil > Utility.GetCurrentGameTime() + MAX_WAIT_HOURS / 24.0
            SettleIn(slot, npc, began, waitUntil)
        Else
            Core.SetStateOfTask(slot, npc, 2, began, waitUntil)
        EndIf
    EndIf
    Core.PushDashboardState()
    Return true
EndFunction

Bool Function IsAskedAbout(Actor who, String origin)
    {4.4. Does the player's setting "Go to a location" open a window for this one? The rules are those of
    Core.ShowTaskConfirmationForAction, which asks it: change both together (RunConsentParityBytecodeCheck holds them side by side).
    Whom the settings keep from being sent off at all is another matter: KeptBySetting.}
    If origin == "Director" || origin == "Second leg" || origin == "IntelEngine scout"
        Return false
    EndIf
    Int mode = 0
    IntelEngine_StoryEngine settings = Core.StoryEngine
    If settings != None
        mode = settings.ConfirmGoToLocation
    ElseIf StorageUtil.GetIntValue(Game.GetPlayer(), "Intel_TaskConfirmPrompt") != 0
        mode = 2      ; (the one switch of before the settings: everyone)
    EndIf
    Return mode != 0 && (mode != 1 || who.IsPlayerTeammate())
EndFunction

Bool Function KeptBySetting(Actor who)
    {4.4. A follower whom the player's settings keep from being sent off, whatever a window for several says.}
    Return Core.StoryEngine != None && who.IsPlayerTeammate() && Core.StoryEngine.SkipFollowerGoToLocation
EndFunction

Bool Function CanComeAlong(Actor leader, Actor companion)
    {Here with the leader and free to go. Asked for the window, and once more when they set out.}
    If companion.IsDead() || companion.IsDisabled() || companion.IsInCombat() || companion.GetWorldSpace() != leader.GetWorldSpace() \
        || (leader.IsInInterior() && companion.GetParentCell() != leader.GetParentCell())
        Return false
    EndIf
    Return companion.GetDistance(leader) <= 2000.0
EndFunction

Bool Function WantsAlong(Actor leader, Actor companion)
    {4.4. The leader has agreed for themselves. Each of the others is looked at on their own, by what the game knows of them: nobody
    walks along with somebody they are at odds with, nor on the word of a player they are at odds with, unless they are of the
    player's party. Asked for the window, and once more when they set out.}
    Actor player = Game.GetPlayer()
    If companion.IsHostileToActor(leader) || companion.IsHostileToActor(player) || companion.GetRelationshipRank(leader) < 0
        Return false
    EndIf
    Return companion.IsPlayerTeammate() || companion.GetRelationshipRank(player) >= 0
EndFunction

Bool Function LeaderIsGone(Actor leader, Float began, Bool twoStops)
    {4.4. Was the leader's trip called off, or did another take its place, since the others were asked? One who got there on that very
    trip and stays (SettleIn), or has led the player there (NPCTasks.ArrivedOnLead), has not gone.}
    If twoStops && !HasSecondStop(leader)
        Return true
    EndIf
    Float current = StorageUtil.GetFloatValue(leader, "Intel_TaskAllocatedAt", -1.0)
    If current == began
        Return false
    ElseIf current >= 0.0 || began < 0.0
        Return true
    ElseIf StorageUtil.GetFloatValue(leader, "Intel_LedThere", -1.0) == began
        Return false
    EndIf
    Return StorageUtil.GetFloatValue(leader, "Intel_SettledAs", -1.0) != began || IntelEngine_Speech.StaySince(leader) < 0.0
EndFunction

Int Function RoomForParty(Actor leader)
    {Preview only. The actual slot is still claimed by BeginJourney. Reserve the leader before the first confirmation.
    Finishing aliases, active claims and the player's configured limit count too. No actor or task is displaced.}
    Int available = Core.TaskLimit()
    Int vacant = 0
    Float now = Utility.GetCurrentRealTime()
    Int i = 0
    While i < Core.MAX_SLOTS
        If Core.SlotStates[i] != 0 || Core.SlotIsClaimed(i, now)
            available -= 1
        ElseIf Core.SlotIsVacant(i)
            vacant += 1
        EndIf
        i += 1
    EndWhile
    If vacant < available
        available = vacant
    EndIf
    If Core.FindSlotByAgent(leader) < 0
        available -= 1
    EndIf
    If available > 4
        Return 4
    EndIf
    Return available
EndFunction

Bool Function FreeToJoin(Actor one)
    {Joining somebody else is never authority to replace the actor's own appointment or take over their task.}
    ; A target has no agent slot of their own. A current escort or fetch
    ; still needs them, even if a departure had already been requested.
    Return Core.FindSlotByActor(one) < 0 && !Core.WaitsWithoutSlot(one) && !Core.HeldByTheGame(one) && !Core.IsUnsuitableTaskAgent(one) \
        && StorageUtil.GetFloatValue(one, "Intel_ScheduledStartTime", -1.0) < 0.0 && StorageUtil.GetFloatValue(one, "Intel_TaskAllocatedAt", -1.0) < 0.0
EndFunction

String Function PartyOf(Actor leader, String companions, Bool withPlayer, Bool twoStops, Actor[] party)
    {4.4. Who of the people named can come along as things are, as many as fit: into party (four long, empty), and their names
    for the window, to be handed to IntelEngine.L as part of its sentence (LongText: it reads the names in full). Tells nobody
    anything; who cannot come is told when the others set out (BringOnTrip).}
    String[] names = StringUtil.Split(IntelEngine.CommaList(companions), ",")
    Actor player = Game.GetPlayer()
    String told = ""
    Int i = 0
    Int count = 0
    Int room = RoomForParty(leader)
    While i < names.Length && i < 16 && count < room && count < party.Length
        String who = TrimSpaces(names[i])
        Actor companion = None
        If !IntelEngine.IsNoneWord(who) && !IntelEngine_Speech.NamedIn(player, who)
            companion = IntelEngine.FindNPCByNameNear(who, leader)
        EndIf
        If companion != None && companion != leader && companion != player && party.Find(companion) < 0
            If FreeToJoin(companion) && CanComeAlong(leader, companion) && WantsAlong(leader, companion) && !KeptBySetting(companion) \
                && !(withPlayer && Core.IsFollowingPlayer(companion)) && !(twoStops && MeetingKeptBySetting(companion))
                party[count] = companion
                count += 1
                If told != ""
                    told = IntelEngine_API.LongText(told, ", ")      ; (never + in a loop: a text of any length is safe in a save this way)
                EndIf
                told = IntelEngine_API.LongText(told, companion.GetDisplayName())
            EndIf
        EndIf
        i += 1
    EndWhile
    Return told
EndFunction

Int Function AskForTheRest(Actor leader, Actor[] agreed, Actor[] rest, String destination, String taskOrigin, String companions, Bool withPlayer, Bool twoStops)
    {4.4. The leader's window named nobody (only followers are asked about and the leader is none, or the leader leads the player
    there). Two or more who would each have a window of their own get one together: they are in rest afterwards.
    -1: there was no such window, each is asked as ever; else its answer, as from Core.ShowTaskConfirmationForAction.}
    PartyOf(leader, companions, withPlayer, twoStops, rest)
    Actor first = None
    String others = ""
    Int count = 0
    Int i = 0
    While i < rest.Length
        If rest[i] != None
            If agreed.Find(rest[i]) >= 0 || !IsAskedAbout(rest[i], taskOrigin)
                rest[i] = None
            Else
                count += 1
                If first == None
                    first = rest[i]
                Else
                    others = IntelEngine_API.LongText(others, rest[i].GetDisplayName() + ", ")
                EndIf
            EndIf
        EndIf
        i += 1
    EndWhile
    If count < 2
        Return -1
    EndIf
    String asked = IntelEngine_Speech.PlainWay(first.GetDisplayName() + " wants to travel to " + destination + ".", destination, first)
    asked = IntelEngine.L(asked) + " " + IntelEngine.L("Coming along: " + others + leader.GetDisplayName() + ".")
    Int answer = Core.ShowTaskConfirmationForAction(first, asked, "GoToLocation", taskOrigin)
    If answer == 1
        String wish = IntelEngine_Speech.PlainWay("go to " + destination, destination, first)
        i = 0
        While i < rest.Length
            If rest[i] != None
                Core.ToldNotNow(rest[i], wish)
            EndIf
            i += 1
        EndWhile
    EndIf
    Return answer
EndFunction

Function BringCompanions(Actor leader, String destination, Int speed, Int waitForPlayer, String taskOrigin, String companions, Bool withPlayer = false, String thenTime = "", String afterwards = "")
    {Nobody of them has been asked about yet. (For a caller from outside: the trip is the one the leader is on now.)}
    Actor[] nobody = new Actor[4]
    BringOnTrip(leader, nobody, destination, speed, waitForPlayer, taskOrigin, companions, withPlayer, thenTime, afterwards, StorageUtil.GetFloatValue(leader, "Intel_TaskAllocatedAt", -1.0))
EndFunction

Int Function AskForLater(Actor leader, Float led, String[] names, Int at, Actor[] seen, String destination, Int speed, String after, ObjectReference expected)
    ; An explicit order to stay or return can be fulfilled in waves. Do not
    ; turn "come with me", appointments, a refusal or a companion's own idea
    ; into a standing instruction. Only companions still with the player qualify.
    Int batch = IntelEngine_Speech.DepartureBatch()
    Actor[] later = new Actor[24]
    String told = ""
    Int count = 0
    Actor player = Game.GetPlayer()
    While at < names.Length && at < 24
        String word = TrimSpaces(names[at])
        If !IntelEngine.IsNoneWord(word) && !IntelEngine_Speech.NamedIn(player, word)
            Actor one = IntelEngine.FindNPCByNameNear(word, player)
            If one && one != player && one != leader && one.IsPlayerTeammate() && seen.Find(one) < 0 && later.Find(one) < 0
                If !KeptBySetting(one) && FreeToJoin(one) && WantsAlong(leader, one) && ReadyToSetOut(one)
                    later[count] = one
                    count += 1
                    If told != ""
                        told = IntelEngine_API.LongText(told, ", ")
                    EndIf
                    told = IntelEngine_API.LongText(told, one.GetDisplayName())
                EndIf
            EndIf
        EndIf
        at += 1
    EndWhile
    If count < 1 || LeaderIsGone(leader, led, false)
        Return 0
    EndIf
    String asked = IntelEngine_API.LongText("When a place is free, send ", told)
    asked = IntelEngine_API.LongText(asked, " to " + destination)
    If after == "stay"
        asked = IntelEngine_API.LongText(asked, " to stay until recalled?")
    Else
        asked = IntelEngine_API.LongText(asked, " to return and report?")
    EndIf
    If Core.ShowTaskConfirmationForAction(later[0], asked, "GoToLocation", "SkyrimNet dialogue action") != 0 || LeaderIsGone(leader, led, false)
        Return 0
    EndIf
    Int joined = 0
    Int i = 0
    While i < count && batch == IntelEngine_Speech.DepartureBatch()
        If !LeaderIsGone(leader, led, false) && WantsAlong(leader, later[i]) && MayWaitToGo(later[i]) && JoinLine(later[i], destination, after, speed, -1, expected, batch)
            joined += 1
        EndIf
        i += 1
    EndWhile
    Return joined
EndFunction

Function BringOnTrip(Actor leader, Actor[] agreed, String destination, Int speed, Int waitForPlayer, String taskOrigin, String companions, Bool withPlayer, String thenTime, String afterwards, Float led)
    ObjectReference expected = StorageUtil.GetFormValue(leader, "Intel_DestMarker") as ObjectReference
    ArrangeCompany(leader, agreed, destination, speed, waitForPlayer, taskOrigin, companions, withPlayer, thenTime, afterwards, led, expected)
EndFunction

; Keep the actual entrance found before the leader set off. The target linked
; to the leader can already be the paired door inside by the time others answer.
Function ArrangeCompany(Actor leader, Actor[] agreed, String destination, Int speed, Int waitForPlayer, String taskOrigin, String companions, Bool withPlayer, String thenTime, String afterwards, Float led, ObjectReference expected)
    {4.0 group travel: the people named go along to the same spot at the leader's pace, so they walk together.
    Only people here with the leader and free to go, at most four; each becomes a travel task of its own, so the
    usual arrival, stuck and off-screen handling applies to every one of them.
    4.4: a leader who goes on somewhere else from there takes them on to it as well (thenTime is the hour of it then), and the player
    reads who does not come along. agreed: whom the leader's window named; they are not asked about again.}
    If LeaderIsGone(leader, led, false)
        Return
    EndIf
    ; Led there together with the player, nobody waits for the player at the place. It is the player's order all the same (1), and
    ; ends a stay of whoever sets out on it.
    Bool ordered = waitForPlayer == 1
    If withPlayer
        waitForPlayer = 0
    EndIf
    String[] names = StringUtil.Split(IntelEngine.CommaList(companions), ",")   ; also the commas of other scripts
    Actor player = Game.GetPlayer()
    String thenPlace = ""
    If !withPlayer && HasSecondStop(leader)
        thenPlace = StorageUtil.GetStringValue(leader, "Intel_ScheduledDest")
    EndIf
    String origin = taskOrigin + " (with " + leader.GetDisplayName() + ")"
    Actor[] rest = new Actor[4]
    Actor[] seen = new Actor[16]
    Int answer = -1
    If Core.StoryEngine != None && (Core.StoryEngine.ConfirmGoToLocation == 1 || Core.StoryEngine.ConfirmGoToLocation == 2)
        answer = AskForTheRest(leader, agreed, rest, destination, origin, companions, withPlayer, thenPlace != "")
    EndIf
    Int i = 0
    Int count = 0
    Int room = RoomForParty(leader)
    ; An existing first leg can still be given its already-agreed continuation, even with every slot full.
    While i < names.Length && i < seen.Length && count < 4 && (count < room || thenPlace != "")
        ; (The leader called off or sent elsewhere meanwhile: each of them is told of below, and nobody sets out.)
        String who = TrimSpaces(names[i])
        Actor companion = None
        Bool named = !IntelEngine.IsNoneWord(who) && !IntelEngine_Speech.NamedIn(player, who)
        If named
            companion = IntelEngine.FindNPCByNameNear(who, leader)
        EndIf
        If companion != None && seen.Find(companion) >= 0
            named = false
        Else
            seen[i] = companion
        EndIf
        If !named || companion == leader || companion == player
            ; (nobody else is meant)
        ElseIf companion == None
            Core.DebugMsg("Group travel: " + who + " is nobody who is here")
            Core.NotifyPlayer(who + " is not here to come along.")
        ElseIf withPlayer && Core.IsFollowingPlayer(companion) && !(ordered && IntelEngine_Speech.StayOpen(companion))
            ; (led with the player: who follows the player comes anyway. Not one who was asked to stay here: their follow is paused,
            ; and it takes this order to have them come. They are asked about by themselves: PartyOf does not name them.)
        ElseIf Core.FindSlotByAgent(companion) >= 0 && (thenPlace == "" || StorageUtil.GetStringValue(companion, "Intel_Target") != destination || !TakesSecondStop(companion))
            ; (On the same trip already, by an order of their own: nothing to tell. One who does not go on from there with the
            ; others yet gets that stop below, for the trip they are on.)
            If StorageUtil.GetStringValue(companion, "Intel_Target") != destination || (thenPlace != "" && StorageUtil.GetStringValue(companion, "Intel_ScheduledDest") != thenPlace)
                Core.NotifyPlayer(companion.GetDisplayName() + " is busy with something else and does not come along.")
            EndIf
        ElseIf Core.FindSlotByAgent(companion) < 0 && (!FreeToJoin(companion) || Core.FindFreeAgentSlot() < 0)
            Core.NotifyPlayer(companion.GetDisplayName() + " cannot join this trip.")
        ElseIf !CanComeAlong(leader, companion)
            Core.DebugMsg("Group travel: " + who + " does not come along (not here, or not free to go)")
            Core.NotifyPlayer(companion.GetDisplayName() + " is not here to come along.")
        ElseIf !WantsAlong(leader, companion) || (thenPlace != "" && MeetingKeptBySetting(companion)) || LeaderIsGone(leader, led, thenPlace != "")
            Core.DebugMsg("Group travel: " + who + " does not come along (at odds with one of them, kept by the settings, or the leader's trip is off)")
            Core.NotifyPlayer(companion.GetDisplayName() + " does not come along.")
        ElseIf answer > 0 && (rest.Find(companion) >= 0 || (agreed.Find(companion) < 0 && IsAskedAbout(companion, origin)))
            Core.NotifyPlayer(companion.GetDisplayName() + " does not come along.")
        Else
            Bool allowed = agreed.Find(companion) >= 0 || (answer == 0 && rest.Find(companion) >= 0)
            Float[] joining = new Float[1]
            joining[0] = -1.0
            If BeginJourney(companion, destination, speed, waitForPlayer, false, origin, "", thenPlace, thenTime, afterwards, allowed, joining, leader, led, ordered)
                ; Even the same person, origin and destination can now be a different order.
                Bool together = thenPlace != "" && HasSecondStop(companion) && HasSecondStop(leader)
                If !LeaderIsGone(leader, led, thenPlace != "") && joining[0] >= 0.0 && StorageUtil.GetFloatValue(companion, "Intel_TaskAllocatedAt", -1.0) == joining[0]
                    StorageUtil.SetFormValue(companion, "Intel_PartyLeader", leader)
                    If together && StorageUtil.GetFloatValue(companion, "Intel_SecondLegOf", -1.0) == joining[0] && StorageUtil.GetFloatValue(leader, "Intel_SecondLegOf", -1.0) == led
                        StorageUtil.SetFloatValue(companion, "Intel_ScheduledDepartureHours", StorageUtil.GetFloatValue(leader, "Intel_ScheduledDepartureHours"))
                    EndIf
                    count += 1
                EndIf
            Else
                Core.NotifyPlayer(companion.GetDisplayName() + " does not come along.")
            EndIf
        EndIf
        i += 1
    EndWhile
    If i < names.Length
        Core.DebugMsg("Group travel: more people were named than can come along")
        Int pending = 0
        If ordered && answer <= 0 && !withPlayer && thenPlace == "" && (thenTime == "" || IntelEngine.IsNoneWord(thenTime)) && (afterwards == "stay" || afterwards == "report")
            pending = AskForLater(leader, led, names, i, seen, destination, speed, afterwards, expected)
        EndIf
        If pending > 0
            Core.NotifyPlayer(pending + " waiting to set out. Review departures under Tasks.")
        ElseIf i >= seen.Length
            Core.NotifyPlayer("Only the first sixteen names were checked for this trip.")
        Else
            Core.NotifyPlayer("No more companions fit this trip under the current task limit.")
        EndIf
    EndIf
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
    If hasActiveTravelers || hasParked || MoreDepartures || columnPeople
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
    If columnPeople
        CheckColumn()
    EndIf
    If MoreDepartures
        NextInLine()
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

    If Rides(slot, npc)
        Return
    EndIf
    If StorageUtil.GetStringValue(npc, "Intel_TaskOrigin") == "IntelEngine errand"
        CheckErrand(slot, npc)
        Return
    EndIf
    If Core.OrderedElsewhere(slot, npc)
        Return
    EndIf
    Int taskState = Core.SlotStates[slot]
    If taskState == 3
        CheckWayBack(slot, npc)
        Return
    EndIf

    ; Game-time timeout — if traveling too long, force-arrive.
    ; Catches off-screen NPCs whose 3D never loads, so position-based
    ; stuck detection never fires. Only applies to traveling state.
    If taskState == 1
        Float looked = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)   ; (whose time limit this is)
        Float startTime = StorageUtil.GetFloatValue(npc, "Intel_TaskStartTime")
        Float now = Utility.GetCurrentGameTime()
        ; A missing marker can stop save recovery before stuck tracking starts. Give the old trip one clock, never a fresh one every look.
        If (startTime <= 0.0 || startTime > now) && Core.SlotTaskTypes[slot] == "travel"
            If !Core.SlotHolds(slot, npc) || Core.SlotStates[slot] != 1 || StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != looked
                Return
            EndIf
            StorageUtil.SetFloatValue(npc, "Intel_TaskStartTime", now)
            startTime = now
        EndIf
        If startTime > 0.0
            Float elapsedHours = (now - startTime) * 24.0
            If elapsedHours > MAX_TASK_HOURS
                ; A lost goal is no arrival. A restored marker, another order or an arrival during the final check still wins.
                If Core.SlotTaskTypes[slot] == "travel" && StorageUtil.GetFormValue(npc, "Intel_DestMarker") == None
                    String lost = npc.GetDisplayName() + " has not got to " + Core.SlotTargetNames[slot] + " in all this time, and gives the trip up."
                    If !Core.SlotHolds(slot, npc) || Core.SlotStates[slot] != 1 || StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != looked || StorageUtil.GetFormValue(npc, "Intel_DestMarker") != None
                        Return
                    EndIf
                    If Core.ClaimCurrentEnd(slot, npc, "travel", looked)
                        StorageUtil.SetStringValue(npc, "Intel_Result", "gave_up")
                        Core.ClearSlotRestoreFollower(slot, npc)
                        Core.NotifyPlayer(lost)
                        Core.ReleaseLinger(npc)      ; (somewhere on the road: one with no routine of their own is sent home, as below)
                    EndIf
                    Return
                EndIf
                ; For scheduled meetings: if extremely late, cancel instead of force-arriving
                If StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
                    Float meetingTime = StorageUtil.GetFloatValue(npc, "Intel_MeetingTime", 0.0)
                    If meetingTime > 0.0
                        Float hoursLate = (Utility.GetCurrentGameTime() - meetingTime) * 24.0
                        If hoursLate > 6.0
                            String npcName2 = npc.GetDisplayName()
                            String meetDest = StorageUtil.GetStringValue(npc, "Intel_MeetingDest")
                            Core.DebugMsg(npcName2 + " is " + hoursLate + "h late for meeting - cancelling")
                            If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != looked
                                Return
                            EndIf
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
                ; (4.4: a rider is not set down anywhere, seen or not: they get on, or the trip ends where they are.)
                ; A door script can forbid passage without locking the door. Expiry cannot bypass it.
                If !Core.PlayerCanSee(npc) && !npc.IsOnMount() && !(StorageUtil.GetFormValue(npc, "Intel_RefusedExit") && ExitStillRefused(npc))
                    Core.DebugMsg("Travel timeout (" + elapsedHours + "h) for " + npc.GetDisplayName() + " - force-arriving")
                    If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != looked
                        Return      ; 4.4: (the time that is up is not this trip's)
                    EndIf
                    ObjectReference dest = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
                    If dest == None
                        Return      ; lost since the check above, handled at the next look
                    EndIf
                    npc.MoveTo(dest)
                    StorageUtil.SetFloatValue(npc, "Intel_Reckoned", looked)
                    If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == looked
                        OnArrival(slot, npc)
                    EndIf
                    Return
                EndIf
                ; In plain view after all this time. Vanishing in front of the player is worse than not arriving.
                ; If they are still covering ground (a long road, walked together with the player) the trip
                ; simply goes on and is looked at again in an hour; the limit is for those who got nowhere.
                Float capX = StorageUtil.GetFloatValue(npc, "Intel_CapCheckX", 0.0)
                Float capY = StorageUtil.GetFloatValue(npc, "Intel_CapCheckY", 0.0)
                Float capDX = npc.GetPositionX() - capX
                Float capDY = npc.GetPositionY() - capY
                ; An interior can contain the origin. A recorded position of (0, 0) still counts.
                If (capX == 0.0 && capY == 0.0 && !StorageUtil.HasFloatValue(npc, "Intel_CapCheckX")) || capDX * capDX + capDY * capDY > 1000000.0
                    StorageUtil.SetFloatValue(npc, "Intel_CapCheckX", npc.GetPositionX())
                    StorageUtil.SetFloatValue(npc, "Intel_CapCheckY", npc.GetPositionY())
                    StorageUtil.SetFloatValue(npc, "Intel_TaskStartTime", startTime + 1.0 / 24.0)
                    Core.DebugMsg("Travel time limit for " + npc.GetDisplayName() + " in view (or riding) and still moving - another hour")
                Else
                    ; No further in an hour: the trip ends in character and the NPC goes back to their own day.
                    Core.DebugMsg("Travel timeout (" + elapsedHours + "h) for " + npc.GetDisplayName() + " in view (or riding) - giving up instead of teleporting")
                    If StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
                        HandleMeetingDepartureFailure(slot, npc)
                    Else
                        If npc.Is3DLoaded()
                            Core.SendTaskNarration(npc, npc.GetDisplayName() + " " + IntelEngine.BuildStuckNarration("travel"), Game.GetPlayer())
                        Else
                            Core.SendTransientEvent(npc, Game.GetPlayer(), npc.GetDisplayName() + " " + IntelEngine.BuildStuckNarration("travel"))
                            Core.NotifyPlayer(npc.GetDisplayName() + " has not got to " + Core.SlotTargetNames[slot] + " in all this time, and gives the trip up.")
                        EndIf
                        If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != looked
                            Return      ; (given something else as it was told: that is not given up)
                        EndIf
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
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
    ObjectReference inside = InsideAlready(slot, npc)
    If inside == None
        ObjectReference held = StorageUtil.GetFormValue(npc, "Intel_HeldGoal") as ObjectReference
        Return held != None && StandsThere(slot, npc, held)
    EndIf
    Core.DebugMsg(npc.GetDisplayName() + " is already inside the destination -> arrived")
    If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
        Return true     ; (another trip by now, or none: nothing more to do for this one)
    EndIf
    ; Same bookkeeping as walking through the door: the anchor for waiting is the door on this side.
    PO3_SKSEFunctions.SetLinkedRef(npc, inside, Core.IntelEngine_TravelTarget)
    StorageUtil.SetFormValue(npc, "Intel_DestMarker", inside)
    If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == began
        OnArrival(slot, npc)
    EndIf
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
    ; 4.4: whose arrival is looked for. The look asks a good deal of the game, and in any of these moments the trip can be called
    ; off, replaced or sent elsewhere: found "arrived" at the old goal, the new trip was over before its first step. So it is
    ; asked again right before anything is done about it (no other script gets a turn between that question and OnArrival).
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
    ObjectReference dest = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
    If dest == None
        Core.DebugMsg("Slot " + slot + ": No destination marker")
        Return
    EndIf

    ; After the player goes indoors the engine can keep an exterior actor's 3D
    ; cached even though the ground has detached. A restart or a package swap
    ; there can send them back to their old routine. This can happen on either
    ; side of a waypoint. Keep the trip intact for the usual off-screen timer.
    Bool detachedRoad = false
    Cell road = npc.GetParentCell()
    If road && !road.IsInterior() && !road.IsAttached() && Game.GetPlayer().IsInInterior()
        Bool cached = npc.Is3DLoaded()
        ; Fully unloaded standard trips already have their own waypoint handling.
        If cached || StorageUtil.GetFormValue(npc, "Intel_LocalPoint")
            If cached && (npc.IsInCombat() || npc.IsDead() || Core.IsHeldByTalk(npc) \
                || (npc.GetCurrentScene() && IntelEngine_Speech.TravelSceneHolds(npc)))
                Return
            EndIf
            If !Core.HoldsTask(slot, npc, began) || npc.GetParentCell() != road || road.IsAttached()
                Return
            EndIf
            detachedRoad = true
        EndIf
    EndIf
    ; Check a normal road segment or an intermediate point used by stuck recovery.
    If !detachedRoad && Core.CheckWaypointArrival(slot, npc, dest)
        Return
    EndIf

    ; Max Z difference to consider NPC on the same floor as a non-door target.
    ; Matches C++ FindFurnitureAbove minZDiff — one floor is typically 200-400 units.
    Float floorZTolerance = 150.0

    If !detachedRoad && npc.Is3DLoaded() && (dest.Is3DLoaded() || IntelEngine_Speech.MarkerHere(npc, dest))
        ; Both loaded — use precise distance check
        Float dist = npc.GetDistance(dest)
        If dist <= Core.ARRIVAL_DISTANCE
            ; Check if destination is a door with teleport data (semantic travel
            ; like "outside", "upstairs", "downstairs"). AI packages don't auto-
            ; activate doors, so we teleport the NPC through.
            ObjectReference doorDest = IntelEngine.GetDoorDestinationRef(dest)
            If doorDest != None && (IsTheRoomItself(slot, npc, dest) || StaysBefore(npc, dest))
                If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == began
                    OnArrival(slot, npc)
                EndIf
            ElseIf doorDest != None && !Core.OnTheDoorstep(npc, dest)
                Return      ; 4.3: the player is looking on: up to the door first
            ElseIf doorDest != None
                Core.DebugMsg(npc.GetDisplayName() + " reached door, teleporting through")
                If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
                    Return
                EndIf
                npc.MoveTo(doorDest)
                If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
                    Return      ; (on another way by now, with a goal of its own: they walk it from here)
                EndIf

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
                If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == began
                    OnArrival(slot, npc)
                EndIf
            Else
                ; Non-door target (furniture/marker): verify NPC is on the same
                ; floor. Prevents false arrival when NPC stands below upper-floor
                ; furniture in same-cell interiors (e.g. Bannered Mare).
                Float zDiff = Math.Abs(dest.GetPositionZ() - npc.GetPositionZ())
                If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
                    Return
                ElseIf zDiff <= floorZTolerance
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
    ; A visible traveller still needs a valid goal and real distance. An unloaded actor, door or disabled marker
    ; rejected above must not count just because the two references share a room.
    If !npc.Is3DLoaded() && npcCell != None && npcCell == dest.GetParentCell() && npcCell.IsInterior()
        ; Z-height check: same-cell multi-floor interiors (e.g. Bannered Mare)
        ; need Z proximity to confirm NPC is on the correct floor.
        Float zDiff = Math.Abs(dest.GetPositionZ() - npc.GetPositionZ())
        If zDiff <= floorZTolerance
            Core.DebugMsg(npc.GetDisplayName() + " reached destination cell (off-screen)")
            If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == began
                OnArrival(slot, npc)
            EndIf
            Return
        EndIf
        ; Wrong floor — fall through to HandleOffScreenTravel which will
        ; eventually MoveTo(dest), placing the NPC on the correct floor.
    EndIf

    ; NPC is on-screen — normal stuck detection + leapfrog recovery.
    ; Stuck detection only needs the NPC's position, not the destination 3D.
    If !detachedRoad && npc.Is3DLoaded()
        CheckIfStuck(slot, npc)
        Return
    EndIf

    ; NPC is off-screen — check estimated travel time and teleport if stationary
    If Core.HandleOffScreenTravel(slot, npc, dest, began) && StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == began
        StepInside(slot, npc, dest)
        If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == began
            OnArrival(slot, npc)
        EndIf
    ElseIf RodeThere(npc, dest) && StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == began
        Core.DebugMsg(npc.GetDisplayName() + " has ridden there (off-screen)")
        OnArrival(slot, npc)
    EndIf
EndFunction

Bool Function StaysBefore(Actor npc, ObjectReference doorway)
    {4.3: the home behind this door is not opened for them (IntelEngine_Doors): neither they nor the player belong there, or it
    takes a key, or a quest is using it. They wait before it, as a visitor does, and do not walk in.
    4.4: nor does anybody go in on horseback: put through the door they were off the horse before the player's eyes.}
    If npc.IsOnMount()
        Core.DebugMsg(npc.GetDisplayName() + " waits before the door: they are on horseback")
        Return true
    EndIf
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
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
    ObjectReference doorDest = IntelEngine.GetDoorDestinationRef(dest)
    If doorDest == None || IsTheRoomItself(slot, npc, dest)
        Return
    EndIf
    If StaysBefore(npc, dest)
        If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == began
            Core.SetAtDoor(npc, dest)      ; (before it: the door itself can stand in the wall)
        EndIf
        Return
    EndIf
    If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    npc.MoveTo(doorDest)
    If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
        Return      ; (CheckForArrival: the goal of another trip is not this door)
    EndIf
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
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
    ObjectReference[] doors = IntelEngine.GetCellDoors(npc)
    Int d = 0
    While d < doors.Length
        If IntelEngine.IsDoorExterior(doors[d])
            ObjectReference extDest = IntelEngine.GetDoorDestinationRef(doors[d])
            If extDest != None
                Core.DebugMsg(npc.GetDisplayName() + " multi-hop: teleporting to exterior")
                If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
                    Return
                EndIf
                npc.MoveTo(extDest)
                If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
                    Return
                EndIf
                PO3_SKSEFunctions.SetLinkedRef(npc, extDest, Core.IntelEngine_TravelTarget)
                StorageUtil.SetFormValue(npc, "Intel_DestMarker", extDest)
                Return
            EndIf
        EndIf
        d += 1
    EndWhile
    Core.DebugMsg(npc.GetDisplayName() + " multi-hop: no exterior door found in cell")
EndFunction

ObjectReference Function OpenExit(ObjectReference doorRef, Cell room, Cell wanted = None)
    ; Do not use a closed quest route, an ordinary swing door, a one-way drop or a link back into this room.
    If !doorRef || !room || doorRef.GetParentCell() != room || doorRef.IsDisabled() || doorRef.IsDeleted() || doorRef.IsLocked() || doorRef.IsActivationBlocked()
        Return None
    EndIf
    ObjectReference beyond = IntelEngine.GetDoorDestinationRef(doorRef)
    If !beyond || beyond.IsDisabled() || beyond.IsDeleted() || IntelEngine.GetDoorDestinationRef(beyond) != doorRef
        Return None
    EndIf
    ; A connected room (e.g. an inn's cellar) can be the goal itself. Do not wander into unconnected rooms.
    If !IntelEngine.IsDoorExterior(doorRef) && (!wanted || wanted == room || beyond.GetParentCell() != wanted)
        Return None
    EndIf
    Return beyond
EndFunction

Bool Function ExitStillRefused(Actor npc)
    ; Off-screen arrivals and time limits must respect a refused exit until the actor has left that room.
    ObjectReference refused = StorageUtil.GetFormValue(npc, "Intel_RefusedExit") as ObjectReference
    Return refused && (!npc.GetParentCell() || refused.GetParentCell() == npc.GetParentCell())
EndFunction

ObjectReference Function WayOutOfRoom(Actor npc, ObjectReference dest, ObjectReference avoid = None)
    ; Only on a stalled trip. Prefer the requested world, then the nearest usable exit.
    ; A walled city may be a different world from the road that leads to it.
    Cell room = npc.GetParentCell()
    Cell wanted = dest.GetParentCell()
    If !room || !npc.IsInInterior() || wanted == room
        Return None
    EndIf
    WorldSpace land = dest.GetWorldSpace()
    ObjectReference[] doors = IntelEngine.GetCellDoors(npc)
    Form refused = StorageUtil.GetFormValue(npc, "Intel_RefusedExit")
    If refused && StorageUtil.FormListCount(npc, "Intel_BlockedExits") >= 8
        Return None
    EndIf
    ObjectReference best = None
    Int bestRank = -1
    Float nearest = 0.0
    Int d = 0
    While d < doors.Length
        ObjectReference beyond = OpenExit(doors[d], room, wanted)
        If beyond && doors[d] != avoid && doors[d] != refused && (!refused || StorageUtil.FormListFind(npc, "Intel_BlockedExits", doors[d]) < 0)
            Int rank = 0
            If wanted && beyond.GetParentCell() == wanted
                rank = 2
            ElseIf land && beyond.GetWorldSpace() == land
                rank = 1
            EndIf
            Float distance = npc.GetDistance(doors[d])
            If rank > bestRank || (rank == bestRank && distance < nearest)
                best = doors[d]
                nearest = distance
                bestRank = rank
            EndIf
        EndIf
        d += 1
    EndWhile
    Return best
EndFunction

Bool Function CanWalkOut(Actor npc)
    Return npc.Is3DLoaded() && npc.IsInInterior() && !npc.IsOnMount() && !npc.IsInCombat() && !npc.IsDead() \
        && (npc.GetCurrentScene() == None || !IntelEngine_Speech.TravelSceneHolds(npc)) && !Core.IsHeldByTalk(npc)
EndFunction

Bool Function TryExitLeg(Int slot, Actor npc, ObjectReference dest, Float began, Int leg = 1, Bool exhausted = false)
    ; Shared by people, parcels and ordinary trips. Keep all arrival/hand-off decisions with their own handlers.
    If !dest || !npc.IsInInterior() || (leg != 1 && leg != 3) || Core.SlotStates[slot] != leg \
            || dest.GetParentCell() == npc.GetParentCell()
        Return false
    EndIf
    ObjectReference prior = StorageUtil.GetFormValue(npc, "Intel_CurrentWaypoint") as ObjectReference
    If prior && (!exhausted || StorageUtil.GetIntValue(npc, "Intel_RoadStops", 0) != -3)
        Return false
    EndIf
    Bool unseen = exhausted && !Core.PlayerCanSee(npc)
    ObjectReference rejected = StorageUtil.GetFormValue(npc, "Intel_RefusedExit") as ObjectReference
    Bool refusedHere = rejected && rejected.GetParentCell() == npc.GetParentCell()
    If unseen && !prior && !refusedHere
        Return false
    EndIf
    ObjectReference wayOut = None
    If !unseen || !prior
        wayOut = WayOutOfRoom(npc, dest, prior)
    EndIf
    If !prior && refusedHere && !wayOut
        ; No alternative. Retry a transient failure once, on a new stall, through normal activation only.
        ; A reload can put the real-time clock behind the saved timestamp.
        Float since = Utility.GetCurrentRealTime() - StorageUtil.GetFloatValue(npc, "Intel_RefusedExitAt", -20.0)
        If (since >= 0.0 && since < 15.0) || StorageUtil.FormListCount(npc, "Intel_BlockedExits") >= 8 || StorageUtil.FormListFind(npc, "Intel_BlockedExits", rejected) >= 0
            Return true
        EndIf
        If !CanWalkOut(npc) || Core.HeldByAnotherPackage(slot, npc) || !OpenExit(rejected, npc.GetParentCell(), dest.GetParentCell()) || !Core.SameWaypointOrder(slot, npc, began, leg, dest, None)
            Return true
        EndIf
        ; Claim the retry before changing the link. Never cycle between two doors that both refused.
        StorageUtil.FormListAdd(npc, "Intel_BlockedExits", rejected, false)
        Return Core.ChangeRecoveryLeg(slot, npc, began, leg, dest, None, rejected, rejected, true)
    EndIf
    If unseen
        ; Replacing a stranded local leg resets its stall counter. Don't cycle between
        ; unreachable exits forever. Leave only via a checked load door, out of sight.
        If !Core.SameWaypointOrder(slot, npc, began, leg, dest, prior) || Core.HeldByAnotherPackage(slot, npc)
            Return true
        EndIf
        LeaveInteriorUnseen(slot, npc, dest, began, prior, leg)
        ; Whether across or the exit is no longer available, give the original route back.
        Return ResumeAfterExit(slot, npc, dest, began, prior, leg)
    EndIf
    If !CanWalkOut(npc) || !Core.SameWaypointOrder(slot, npc, began, leg, dest, prior)
        Return true
    EndIf
    If wayOut && OpenExit(wayOut, npc.GetParentCell(), dest.GetParentCell())
        Core.DebugMsg(npc.GetDisplayName() + " taking a local exit on the way to " + Core.SlotTargetNames[slot])
        Return Core.ChangeRecoveryLeg(slot, npc, began, leg, dest, prior, wayOut, wayOut, true)
    ElseIf prior
        Return ResumeAfterExit(slot, npc, dest, began, prior, leg)
    EndIf
    Return false
EndFunction

Bool Function ResumeAfterExit(Int slot, Actor npc, ObjectReference dest, Float began, ObjectReference doorway, Int leg)
    ObjectReference link = dest
    ; A shopping stop can be furniture in another cell. Use the same persistent stand-in as SendErrandLeg.
    If StorageUtil.GetIntValue(npc, "Intel_ErrandTicket") > 0 && !(dest as Actor)
        If !Core.SameWaypointOrder(slot, npc, began, leg, dest, doorway)
            Return true
        EndIf
        link = Core.TravelStandIn(npc, dest)
        If !link
            Return false
        EndIf
    EndIf
    Return Core.ChangeRecoveryLeg(slot, npc, began, leg, dest, doorway, link, None)
EndFunction

Bool Function CheckExitLeg(Int slot, Actor npc, ObjectReference dest, Float began, ObjectReference doorway, Int leg)
    ; The package points at the near side, not the marker in another world. Let Skyrim handle activation
    ; (including any door script), then resume the same trip. A changed door or an unload also ends this leg.
    If npc.Is3DLoaded() && npc.IsInInterior() && npc.GetParentCell() == doorway.GetParentCell() && dest.GetParentCell() != npc.GetParentCell()
        If OpenExit(doorway, npc.GetParentCell(), dest.GetParentCell())
            If !IntelEngine_Speech.AtDoor(npc, doorway)
                Return false     ; still walking: allow normal stuck detection
            EndIf
            If !CanWalkOut(npc) || Core.HeldByAnotherPackage(slot, npc)
                Return true
            EndIf
            If !Core.SameWaypointOrder(slot, npc, began, leg, dest, doorway)
                Return true
            EndIf
            If IntelEngine_Speech.AtDoor(npc, doorway) && OpenExit(doorway, npc.GetParentCell(), dest.GetParentCell()) && Core.SameWaypointOrder(slot, npc, began, leg, dest, doorway)
                If !doorway.Activate(npc) && Core.SameWaypointOrder(slot, npc, began, leg, dest, doorway)
                    ; A scripted refusal is not a pathing failure. Don't take this door unseen.
                    ObjectReference previous = StorageUtil.GetFormValue(npc, "Intel_RefusedExit") as ObjectReference
                    Float refusedAt = Utility.GetCurrentRealTime()
                    If Core.SameWaypointOrder(slot, npc, began, leg, dest, doorway)
                        If previous && previous != doorway
                            StorageUtil.FormListAdd(npc, "Intel_BlockedExits", previous, false)
                        EndIf
                        StorageUtil.SetFormValue(npc, "Intel_RefusedExit", doorway)
                        StorageUtil.SetFloatValue(npc, "Intel_RefusedExitAt", refusedAt)
                    EndIf
                EndIf
            EndIf
        EndIf
    EndIf
    Return ResumeAfterExit(slot, npc, dest, began, doorway, leg)
EndFunction

Bool Function LeaveInteriorUnseen(Int slot, Actor npc, ObjectReference dest, Float began, ObjectReference point = None, Int leg = 1)
    ObjectReference doorway = WayOutOfRoom(npc, dest)
    ObjectReference outside = OpenExit(doorway, npc.GetParentCell(), dest.GetParentCell())
    If !outside || !CanWalkOut(npc)
        Return false
    EndIf
    Float x = IntelEngine.DoorLandingOffset(outside, 0)
    Float y = IntelEngine.DoorLandingOffset(outside, 1)
    Float z = IntelEngine.DoorLandingOffset(outside, 2)
    If Core.PlayerCanSee(npc) || OpenExit(doorway, npc.GetParentCell(), dest.GetParentCell()) != outside || !Core.SameWaypointOrder(slot, npc, began, leg, dest, point)
        Return false
    EndIf
    npc.MoveTo(outside, x, y, z)
    Return true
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
    If (taskState != 1 && taskState != 3) || (taskTypeStr != "travel" && taskTypeStr != "assassination")
        Return
    EndIf
    ReferenceAlias agentAlias = Core.GetAgentAlias(slot)
    If agentAlias == None
        Return
    EndIf
    Actor npc = agentAlias.GetActorReference()
    If npc == None || npc.IsDead() || IntelEngine_Speech.RiderStands(npc) == 1
        Return      ; (4.4: getting off the horse this moment, or the game is letting go of them: the next look at the slot finds them there)
    EndIf
    If taskState == 3
        CheckWayBack(slot, npc)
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
    ; (First of all, before anything is asked of another script: whose arrival this is. CalledOffMeanwhile)
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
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

    If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
        Return      ; (the same person on another trip in the same slot: neither its arrival nor its proximity watch)
    EndIf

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
    If !isMeetingArrival && StorageUtil.GetFormValue(npc, "Intel_HeldGoal") == None      ; (4.4: brought somebody there: told a moment ago, IntelEngine_Meet)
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

    ; 4.3+: here until called for, or for longer than anybody waits on a task: the trip is over.
    If !isMeetingArrival && !isSelfMotivated
        waitUntil = PlannedUntil(npc)
        If StorageUtil.GetIntValue(npc, "Intel_Afterwards") == 1 || waitUntil > Utility.GetCurrentGameTime() + MAX_WAIT_HOURS / 24.0
            SettleIn(slot, npc, began, waitUntil)
            Return
        EndIf
    EndIf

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
                Int way = OpensHome(npc, playerCell.GetFormID(), began)
                If way < 0
                    Return      ; 4.4: (called off, or on another order by now)
                ElseIf way > 0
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
                If WaitsItOut(npc)
                    Core.DebugMsg(npc.GetDisplayName() + " waits here for the time the player named, with the player there")
                ElseIf IsStayAtDestination(destination)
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
        Return IntelEngine_Meet.WithCompany(npc, IntelEngine_Speech.PlainWay(npcName + " arrived at " + destination + ". " + playerName + " was already there.", destination, npc))
    EndIf
    Return IntelEngine_Meet.WithCompany(npc, IntelEngine_Speech.PlainWay(npcName + " and " + playerName + " are both at " + destination + " now.", destination, npc))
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
    ElseIf StorageUtil.GetIntValue(npc, "Intel_WaitsOn") == 1
        ; "Wait here for an hour": the player was there when that began, so their being there does not end it (WaitsItOut).
        If playerNearby
            If currentTime >= deadline && !CalledOffMeanwhile(npc, began)
                WaitIsOver(slot, npc, began)
            EndIf
            Return
        EndIf
        StorageUtil.UnsetIntValue(npc, "Intel_WaitsOn")
        StorageUtil.UnsetFloatValue(npc, "Intel_MetPlayerIn")     ; (gone since: when they come back, the two meet here)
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
                If player.Is3DLoaded() && (destMarker.Is3DLoaded() || IntelEngine_Speech.MarkerHere(player, destMarker))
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
                            Int way = OpensHome(npc, pCell.GetFormID(), began)
                            If way < 0
                                Return      ; 4.4: (called off, or on another order by now)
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
        WaitIsOver(slot, npc, began)
    EndIf
EndFunction

Bool Function WaitsItOut(Actor npc)
    {A time was named ("wait there for an hour"), and the player is there when they arrive: nothing to wait for has come about by
    that, and the time holds. Marks them (CheckWaiting).}
    If StorageUtil.GetIntValue(npc, "Intel_WaitNamed") != 1 || StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1
        Return false
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_WaitsOn", 1)
    Return true
EndFunction

Function WaitIsOver(Int slot, Actor npc, Float began)
    If slot >= 0 && StorageUtil.GetIntValue(npc, "Intel_Afterwards") == 2 && StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") != 1
        Float cameAt = StorageUtil.GetFloatValue(npc, "Intel_TravelArrivalTime", 0.0)
        If cameAt > 0.0
            StorageUtil.SetFloatValue(npc, "Intel_ReportHours", (Utility.GetCurrentGameTime() - cameAt) * 24.0)
        EndIf
        ; A filtered traveller or an outstanding scout report may leave
        ; nothing from this errand. Do not retell older news as heard here.
        If IntelEngine_Speech.TripListens(npc)
            StorageUtil.SetFloatValue(npc, "Intel_HeardOnTrip", began)
        EndIf
        SetOutBack(slot, npc, began)
    Else
        OnWaitTimeout(slot, npc, began)
    EndIf
EndFunction

Function SettleIn(Int slot, Actor npc, Float began, Float waitUntil)
    {4.3+. Told to go there and stay until called for: this is where the trip ends. The slot is free again, nothing of the trip
    stays on them, and what they followed by stays paused (IntelEngine_Stay). waitUntil counts only for somebody told how long.}
    If !Core.HoldsTask(slot, npc, began)
        Return
    EndIf
    Actor player = Game.GetPlayer()
    String place = Core.SlotTargetNames[slot]
    Int after = StorageUtil.GetIntValue(npc, "Intel_Afterwards")
    If after == 1
        waitUntil = -1.0
    EndIf
    If npc.Is3DLoaded() && player.Is3DLoaded() && npc.GetParentCell() == player.GetParentCell() && npc.GetDistance(player) < 1000.0 \
        && StorageUtil.GetFloatValue(npc, "Intel_MetPlayerIn", -2.0) != began
        Core.SendTaskNarration(npc, ArrivalLine(npc, place), player)
    EndIf
    If !Core.ClaimCurrentEnd(slot, npc, "travel", began)
        Return
    EndIf
    If !IntelEngine_Stay.Begins(npc, place, waitUntil, after == 2)
        ; (Cannot be kept on record: an ordinary wait, as before.)
        Core.SetSlotState(slot, npc, 2)
        Core.SetSlotDeadline(slot, Utility.GetCurrentGameTime() + MAX_WAIT_HOURS / 24.0)
        Return
    EndIf
    StorageUtil.SetFloatValue(npc, "Intel_SettledAs", began)      ; (which trip this stay is the end of: LeaderIsGone)
    StorageUtil.SetStringValue(npc, "Intel_Result", "stays")
    Core.ClearSlot(slot)
EndFunction

Bool Function CallBack(Actor npc, Bool reports)
    Return CallFromStay(npc, reports, IntelEngine_Speech.StayTicket(npc, Core.SlotStates))
EndFunction

Bool Function CallFromStay(Actor npc, Bool reports, Int stayTicket)
    {4.3+. From where the player asked them to stay back to the player: called for on the dashboard, or their time there is over
    and they are to tell of it. False: not now (no slot free, or something holds them), and the stay goes on.}
    If stayTicket <= 0 || npc == None || npc.IsDead() || Core.HeldByTheGame(npc)
        Return false
    EndIf
    String place = IntelEngine_Speech.StayPlace(npc)
    Float since = IntelEngine_Speech.StaySince(npc)
    Int slot = Core.ClaimFreeAgentSlot()
    If slot < 0
        Return false
    EndIf
    String goal = Game.GetPlayer().GetDisplayName()
    If reports
        goal = place
    EndIf
    ; A dashboard call and the expiry of the stay can both get this far. Only one gets this stay,
    ; even when another stay for the same person has begun without the clock moving.
    If Core.FindSlotByActor(npc) >= 0 || Core.TakenOverElsewhere(npc) || npc.IsDead() || Core.HeldByTheGame(npc) \
        || !IntelEngine_Speech.ClaimStay(npc, stayTicket)
        Core.ReleaseSlotClaim(slot)
        Return false
    EndIf
    Float began = Core.AllocateSlot(slot, npc, "travel", goal, 1, "IntelEngine stay")
    IntelEngine_Stay.Forget(npc)
    If !Core.HoldsTask(slot, npc, began)
        Return false
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_WaitForPlayer", 1)
    StorageUtil.SetIntValue(npc, "Intel_Afterwards", 3)
    If reports
        StorageUtil.SetIntValue(npc, "Intel_Afterwards", 2)
        StorageUtil.SetFloatValue(npc, "Intel_ReportHours", (Utility.GetCurrentGameTime() - since) * 24.0)
    EndIf
    StorageUtil.SetFormValue(npc, "Intel_DestMarker", Game.GetPlayer())
    If Core.LeavesForTask(slot, npc, began)
        SetOutBack(slot, npc, began)
    EndIf
    Return true
EndFunction

Function SetOutBack(Int slot, Actor npc, Float began)
    {They set out back to the player (state 3), as a courier does (NPCTasks.BeginDeliveryReturn).}
    ObjectReference player = Game.GetPlayer()
    Int pace = Core.SlotSpeeds[slot]
    If !Core.HoldsTask(slot, npc, began)
        Return
    EndIf
    If !Core.SetStateOfTask(slot, npc, 3, began, 0.0)
        Return
    EndIf
    ForgetApproach(npc)
    StorageUtil.UnsetIntValue(npc, "Intel_WaitsOn")
    StorageUtil.UnsetFormValue(npc, "Intel_CurrentWaypoint")
    StorageUtil.UnsetIntValue(npc, "Intel_RoadStops")
    If StorageUtil.GetFormValue(npc, "Intel_RefusedExit")
        StorageUtil.UnsetFormValue(npc, "Intel_RefusedExit")
        StorageUtil.UnsetFloatValue(npc, "Intel_RefusedExitAt")
        StorageUtil.FormListClear(npc, "Intel_BlockedExits")
    EndIf
    StorageUtil.SetFormValue(npc, "Intel_ReturnMarker", player)
    Core.RemoveIntelPackages(npc, false)
    If !Core.SetsOut(slot, npc, began, player, pace)
        Return
    EndIf
    Core.InitializeStuckTrackingForSlot(slot, npc)
    Core.InitOffScreenTracking(slot, npc, player)
    IntelEngine.ArmProximityArrival(slot, npc as ObjectReference, player, Self, "IntelEngine_Travel", "OnProximityArrived")
    Core.RequestTick(Core.UPDATE_INTERVAL)
    Core.DebugMsg(npc.GetDisplayName() + " is on the way back to the player")
EndFunction

Function CheckWayBack(Int slot, Actor npc)
    Actor player = Game.GetPlayer()
    If StorageUtil.GetIntValue(npc, "Intel_RoadStops", 0) == -3 && Core.CheckWaypointArrival(slot, npc, player)
        Return
    EndIf
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskStartTime")
    Float trip = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)      ; (whose way back this is: CheckForArrival)
    Bool late = began > 0.0 && (Utility.GetCurrentGameTime() - began) * 24.0 > MAX_TASK_HOURS
    If npc.Is3DLoaded() && player.Is3DLoaded()
        If npc.GetDistance(player) <= IntelEngine.GetArrivalThreshold(npc, player as ObjectReference)
            If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == trip
                OnBack(slot, npc)
            EndIf
        ElseIf late && StorageUtil.GetFormValue(npc, "Intel_RefusedExit") && ExitStillRefused(npc)
            ; A return trip cannot bypass a refused exit, even when nobody is watching.
            GivesUpTheWayBack(slot, npc, trip)
        ElseIf late && !Core.PlayerCanSee(npc)
            If npc.IsOnMount()
                GivesUpTheWayBack(slot, npc, trip)      ; (their time began anew here each time it was up, and they never came)
            ElseIf StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == trip
                StorageUtil.SetFloatValue(npc, "Intel_TaskStartTime", Utility.GetCurrentGameTime())
                Core.NPCTasks.PlaceNearPlayerUnseen(npc, 500.0)
            EndIf
        Else
            Core.NPCTasks.CheckIfStuck(slot, npc)
        EndIf
    ElseIf npc.GetParentCell() == player.GetParentCell() || Core.HandleOffScreenTravel(slot, npc, player, trip)
        If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == trip
            OnBack(slot, npc)
        EndIf
    ElseIf late && (npc.IsOnMount() || (StorageUtil.GetFormValue(npc, "Intel_RefusedExit") && ExitStillRefused(npc)))
        GivesUpTheWayBack(slot, npc, trip)
    EndIf
EndFunction

Function GivesUpTheWayBack(Int slot, Actor npc, Float trip)
    {When a mount or a refused exit prevents placement near the player, the way back has its own end:
    whoever walked with the player does so again, by whatever they follow with, anybody else goes about their own day.}
    Core.DebugMsg(npc.GetDisplayName() + " has not got back in time - the way back ends")
    If !Core.ClaimCurrentEnd(slot, npc, "travel", trip)
        Return
    EndIf
    StorageUtil.SetStringValue(npc, "Intel_Result", "gave_up")
    Core.NotifyPlayer(npc.GetDisplayName() + " has not got back to you in all this time, and gives the trip up.")
    Core.ClearSlotRestoreFollower(slot, npc)
    Core.ReleaseLinger(npc)
EndFunction

Function OnBack(Int slot, Actor npc)
    {Back with the player: said once, with what is known to have happened and nothing else. Whoever walked with the player before
    does so again from here; anybody else keeps them company for a while, as after any trip, and goes home (StartTravelLinger).}
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
    If Core.SlotStates[slot] != 3 || !Core.SetStateOfTask(slot, npc, 2, began, Utility.GetCurrentGameTime() + 1.0 / 24.0)
        Return
    EndIf
    If !ClaimPlayerArrival(slot, npc)
        Return
    EndIf
    IntelEngine.DisarmProximityArrival(slot)
    StorageUtil.SetIntValue(npc, "Intel_CameBack", 1)
    Actor player = Game.GetPlayer()
    String place = Core.SlotTargetNames[slot]
    npc.SetLookAt(player)
    If StorageUtil.GetIntValue(npc, "Intel_Afterwards") == 2
        Core.SendTaskNarration(npc, IntelEngine_Speech.PlainWay(ReportLine(npc, place), place, npc), player)
        Core.NotifyPlayer(IntelEngine_Speech.PlainWay(npc.GetDisplayName() + " is back from " + place, place, npc))
    Else
        Core.SendTaskNarration(npc, npc.GetDisplayName() + " came back to " + player.GetDisplayName() + ", who had called for them.", player)
        Core.NotifyPlayer(npc.GetDisplayName() + " is back")
    EndIf
    StartTravelLinger(slot, npc)
EndFunction

String Function ReportLine(Actor npc, String place)
    {What somebody has to tell who was sent somewhere to come back and report: that they were there, for how long, a door that
    stayed shut, and what people really say there. What it does not say did not come of it as far as anybody knows.}
    String who = npc.GetDisplayName()
    String player = Game.GetPlayer().GetDisplayName()
    String line = who + " came back to " + player + " from " + place + ", as asked, to report. "
    Int hours = (StorageUtil.GetFloatValue(npc, "Intel_ReportHours", 0.0) + 0.5) as Int
    If StorageUtil.GetIntValue(npc, "Intel_ShutOut") == 1
        line += "They got there, but the door was locked and nobody let them in: they waited before it"
    Else
        line += "They got there and looked around"
    EndIf
    If hours >= 48
        line += " for " + (hours / 24) + " days."
    ElseIf hours > 1
        line += " for " + hours + " hours."
    Else
        line += " for about an hour."
    EndIf
    String heard = ""
    If StorageUtil.GetFloatValue(npc, "Intel_HeardOnTrip", -1.0) == StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -2.0)
        heard = IntelEngine_Speech.TripHeard(npc)
        StorageUtil.UnsetFloatValue(npc, "Intel_HeardOnTrip")
    EndIf
    If heard != ""
        Return line + " What people were saying there: " + heard
    EndIf
    Return line + " Nothing out of the ordinary is known to have happened there, and they heard no news."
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
                Core.SendTaskNarration(npc, IntelEngine_Meet.WithCompany(npc, IntelEngine_Speech.PlainWay(playerName + " arrived at " \
                    + destination + ". " + npcName + " had been waiting for over two hours.", destination, npc)), player)
            Else
                Core.SendTaskNarration(npc, IntelEngine_Meet.WithCompany(npc, IntelEngine_Speech.PlainWay(playerName + " arrived at " + destination \
                    + " where " + npcName + " was waiting.", destination, npc)), player)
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

    ; An ordinary trip ends after a short stay even when nobody was supposed to meet the traveller.
    String outcome = "timeout"
    If StorageUtil.GetIntValue(npc, "Intel_State", -1) == 2 && StorageUtil.GetIntValue(npc, "Intel_WaitForPlayer") == 0 && StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") != 1
        outcome = "arrived"
    EndIf
    If CalledOffMeanwhile(npc, began)
        Return
    EndIf
    StorageUtil.SetStringValue(npc, "Intel_Result", outcome)

    ; End the stay without restarting follow.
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

    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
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
        Core.PauseStuckChecks(slot, npc)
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
    ObjectReference dest = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
    If Core.GoesThroughDoor(npc, began, dest)
        IntelEngine.ResetStuckSlot(slot, npc)
        Return
    EndIf

    If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
        Return      ; 4.4: (what has been counted is the standing still of the trip before)
    EndIf

    If status == 1
        ; Once the game has confirmed the stall, try a local path before repeating the same route.
        If IntelEngine.GetStuckRecoveryAttempts(slot) == 1 && TryExitLeg(slot, npc, dest, began)
            Return
        EndIf
        If Core.EarlyRoadRetry(slot, npc, dest, began)
            Return
        EndIf
        HandleSoftStuckRecovery(slot, npc, dest)
    ElseIf status == 2
        SetGoing(slot, npc)
    ElseIf status == 3 && dest != None
        HandleLeapfrogRecovery(slot, npc, dest)
    EndIf
EndFunction

Function SetGoing(Int slot, Actor npc)
    {4.4. Somebody who rides gets no further, and the player does not see it: their walk is put on again and chosen anew, and that is
    all. Every other help there is moves them, and them alone: the horse stayed behind, and with it whoever rode along.}
    If IntelEngine_Speech.RiderStands(npc) == 1
        Return      ; (the game is just letting go of them: Core.GetsOff)
    EndIf
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
    Package pace = Core.TravelPackageOn(npc, Core.GetTravelPackage(Core.SlotSpeeds[slot]))
    If !Core.SlotHolds(slot, npc) || StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    If pace
        ActorUtil.AddPackageOverride(npc, pace, Core.PRIORITY_TRAVEL, 1)
    EndIf
    npc.EvaluatePackage()
EndFunction

Bool Function Rides(Int slot, Actor npc)
    {4.4. A trip on horseback: whoever has a horse of their own close by rides while the player can meet them, and gets off before the goal,
    a door or a town's gate (when: the DLL's Rides). Riding is a package over the walk they have, to the same goal, so whatever else is done
    about the trip counts for a rider as well. True: they are getting off just now, and that is all of this look.}
    Float linked = StorageUtil.GetFloatValue(npc, "Intel_LinkLater", -1.0)
    If linked >= 0.0 && IntelEngine_Speech.RiderStands(npc) != 1
        StorageUtil.UnsetFloatValue(npc, "Intel_LinkLater")
        If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == linked
            RecoverTravelPackage(slot)      ; (what a load left undone, the game taking them up that moment)
            Return StorageUtil.GetFloatValue(npc, "Intel_LinkLater", -1.0) < 0.0      ; (still to be done: they are only just getting off)
        EndIf
    EndIf
    Int leg = Core.SlotStates[slot]
    Int ride = StorageUtil.GetIntValue(npc, "Intel_Ride")
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
    If ride != 0 && StorageUtil.GetFloatValue(npc, "Intel_RideOf", -1.0) != began && Core.StillOn(npc, began, leg)
        ; The ride of a trip before this one, called off as the game was just letting go of them: off with it first, to its own goal it would go on.
        Return OldRideOff(npc)
    EndIf
    If leg != 1 && leg != 3
        If ride != 0
            OldRideOff(npc)
        EndIf
        Return false
    EndIf
    If ride == 2 && StorageUtil.GetIntValue(npc, "Intel_RideLeg") != leg
        ride = 0      ; (the way back: the horse they got off stands where they left it)
    EndIf
    If leg == 1 && ride != 1 && ride != 3 && StorageUtil.GetIntValue(npc, "Intel_LeftForTask") != 1
        ; Not set out yet: they finish their sentence, or stop following. That step takes a ride off them again (Core.LeavesForTask), and
        ; with one put on before it they sat down, got off in the same second and got on once more (31 December 2026).
        Return false
    EndIf
    ObjectReference goal = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
    If leg == 3
        goal = Game.GetPlayer()
    EndIf
    Int looks = StorageUtil.GetIntValue(npc, "Intel_RideLooks")
    Int pace = Core.SlotSpeeds[slot]
    Bool may = StorageUtil.GetIntValue(Game.GetPlayer(), "Intel_NoRiding") == 0 && !GoesInCompany(slot, npc, began)
    ; Told to get off at an earlier look: that goes on until they are on foot, whatever this look would say.
    Int todo = 0
    If ride == 1 || ride == 3
        todo = StorageUtil.GetIntValue(npc, "Intel_RideGetsOff")
    EndIf
    Bool told = todo != 0
    If !told
        todo = IntelEngine_Speech.RideLook(npc, goal, ride, looks, may)
    EndIf
    If todo < 0
        Return false     ; combat or a scene: no change of pace, no counting a failed attempt
    EndIf
    If todo == 0 && (ride == 1 || ride == 3) && npc.Is3DLoaded() && StorageUtil.GetIntValue(npc, "Intel_RidePace", -1) != pace
        todo = 1
    EndIf
    If ride == 3 && !told
        Bool sitting = npc.IsOnMount()
        If sitting && looks >= 0
            NoteHorse(npc, began, leg)
        ElseIf !sitting && Core.StillOn(npc, began, leg)
            StorageUtil.SetIntValue(npc, "Intel_RideLooks", looks + 1)
        EndIf
    EndIf
    If todo == 0
        Return false
    EndIf
    If !Core.WalksOn(slot, npc, began, leg, pace)
        Return true
    EndIf
    If todo == 1
        Package riding = Core.GetRidePackage(pace)
        If !riding
            Return false
        EndIf
        Actor horse = IntelEngine_Speech.HorseOf(npc)
        Bool first = ride != 1 && ride != 3
        If first
            ride = 1
            If !npc.IsOnMount()
                If !horse
                    Return false
                EndIf
                ride = 3
            EndIf
        EndIf
        If !Core.WalksOn(slot, npc, began, leg, pace)
            Return true
        EndIf
        ; Another pace on horseback: the new ride goes on before the old one comes off. Between the two they would have the walk, and that
        ; takes them out of the saddle.
        Int had = StorageUtil.GetIntValue(npc, "Intel_RidePace", -1)
        Int stands = IntelEngine_Speech.RiderStands(npc)
        Package other = None
        If stands == 1
            Return false
        ElseIf stands == 2 && had >= 0 && had != pace
            other = Core.GetRidePackage(had)
        ElseIf !Core.RideOff(npc)
            Return false
        EndIf
        If !Core.WalksOn(slot, npc, began, leg, pace)
            Return true
        EndIf
        If first
            StorageUtil.SetIntValue(npc, "Intel_RideLooks", 0)
        EndIf
        StorageUtil.SetFloatValue(npc, "Intel_RideOf", began)
        StorageUtil.SetIntValue(npc, "Intel_Ride", ride)
        StorageUtil.SetIntValue(npc, "Intel_RideLeg", leg)
        StorageUtil.SetIntValue(npc, "Intel_RidePace", pace)
        ActorUtil.AddPackageOverride(npc, riding, Core.PRIORITY_TRAVEL + 1, 1)
        If other && StorageUtil.GetIntValue(npc, "Intel_RidePace", -1) != had
            ActorUtil.RemovePackageOverride(npc, other)
        EndIf
        If !Core.WalksOn(slot, npc, began, leg, pace)
            ; Remove only our late addition. A replacement can already own the very same package.
            If StorageUtil.GetFloatValue(npc, "Intel_RideOf", -1.0) == began && StorageUtil.GetIntValue(npc, "Intel_RidePace", -1) == pace
                StorageUtil.UnsetIntValue(npc, "Intel_RidePace")
                StorageUtil.UnsetIntValue(npc, "Intel_Ride")
                StorageUtil.UnsetFloatValue(npc, "Intel_RideOf")
                StorageUtil.UnsetIntValue(npc, "Intel_RideLooks")
                StorageUtil.UnsetIntValue(npc, "Intel_RideLeg")
            EndIf
            If StorageUtil.GetIntValue(npc, "Intel_RidePace", -1) != pace
                ActorUtil.RemovePackageOverride(npc, riding)
            EndIf
            Return true
        EndIf
        npc.EvaluatePackage()
        Return false
    EndIf
    If todo == 2
        If looks % 4 == 0
            Actor beside = IntelEngine_Speech.HorseOf(npc)
            If beside && Core.WalksOn(slot, npc, began, leg, pace) && StorageUtil.GetIntValue(npc, "Intel_Ride") == 3
                beside.Activate(npc)
            EndIf
        EndIf
        Return false
    EndIf
    ; Off, and on foot: the walk is under it all the time. Out of the saddle first, and only when they stand on their own feet the ride, and
    ; the walk is chosen (Core.GetsOff). Until then the next looks go on with it. Before that their way ends here, as when they are called
    ; off: the ride had them back on the horse in the very moment they were out of the saddle, as often as they got off, in front of a place
    ; too narrow for it (31 December 2026).
    Bool sits = told || npc.IsOnMount()
    Bool stops = Core.StopsHere(npc, began)
    If stops
        Core.RequestTick(0.5)
    EndIf
    If stops || !Core.GetsOff(npc)
        If !told && Core.WalksOn(slot, npc, began, leg, pace)
            If ride != 1 && ride != 3      ; (came on horseback, by whatever, and first seen here)
                StorageUtil.SetFloatValue(npc, "Intel_RideOf", began)
                StorageUtil.SetIntValue(npc, "Intel_Ride", 1)
                StorageUtil.SetIntValue(npc, "Intel_RideLeg", leg)
            EndIf
            StorageUtil.SetIntValue(npc, "Intel_RideGetsOff", todo)
            If StorageUtil.GetFloatValue(npc, "Intel_RideOf", -1.0) != began
                StorageUtil.UnsetIntValue(npc, "Intel_RideGetsOff")      ; (none of this trip's: called off, or another order, between the two)
            EndIf
        EndIf
        ; Just getting off: nothing else is done about them at this look, or they would "arrive" beside the horse. A horse that lets nobody
        ; off, or a game that is long in letting go of them, holds nothing up: the trip is looked after as ever.
        Return npc.Is3DLoaded() && (stops || !told || (IntelEngine_Speech.RiderStands(npc) == 1 && StorageUtil.GetIntValue(npc, "Intel_RideWaits") < 8))
    EndIf
    If !Core.WalksOn(slot, npc, began, leg, pace)
        Return true
    EndIf
    ; The goal first, then their walk, and only then the ride off them. The walk is no longer there: PapyrusUtil takes an order off somebody
    ; as soon as the game ends that package, and that is what it did when the ride took its place. They stood beside the horse then, ten to
    ; twenty seconds, until the watch for whoever gets no further gave it back (31 December 2026).
    Core.WayGoesOn(npc)
    Package walk = Core.GetTravelPackage(pace)
    ActorUtil.AddPackageOverride(npc, walk, Core.PRIORITY_TRAVEL, 1)
    If !Core.WalksOn(slot, npc, began, leg, pace)
        Core.UndoSpeedChange(slot, npc, began, walk)
        Return true
    EndIf
    If !Core.RideOff(npc)
        Return false
    EndIf
    If !Core.WalksOn(slot, npc, began, leg, pace)
        Return true
    EndIf
    StorageUtil.UnsetIntValue(npc, "Intel_RideGetsOff")
    If todo == 4
        ; (all of it: with no ride written down, the end of the trip looks for nothing more of one)
        StorageUtil.UnsetIntValue(npc, "Intel_Ride")
        StorageUtil.UnsetFloatValue(npc, "Intel_RideOf")
        StorageUtil.UnsetIntValue(npc, "Intel_RideLooks")
        StorageUtil.UnsetIntValue(npc, "Intel_RideLeg")
    Else
        StorageUtil.SetIntValue(npc, "Intel_Ride", 2)
        StorageUtil.SetIntValue(npc, "Intel_RideLeg", leg)
    EndIf
    If sits
        IntelEngine.ResetStuckSlot(slot, npc)
    EndIf
    npc.EvaluatePackage()
    Return sits && npc.Is3DLoaded()
EndFunction

Bool Function OldRideOff(Actor npc)
    {4.4. A ride whose trip, or whose leg of it, is over comes off them, as soon as they are on foot. True: done at this look.}
    Bool had = StorageUtil.GetIntValue(npc, "Intel_RidePace", -1) >= 0
    If !Core.LeaveRide(npc)
        Return false
    EndIf
    If had
        Core.ChooseAnew(npc)
    EndIf
    Return true
EndFunction

Function BindRideParty(Actor member, Float joined, Actor leader, Float led)
    ; These are the two task stamps taken by BeginJourney, including trips made by IntelEngine_Meet.
    If led >= 0.0 && joined >= 0.0 && StorageUtil.GetFloatValue(leader, "Intel_TaskAllocatedAt", -1.0) == led && StorageUtil.GetFloatValue(member, "Intel_TaskAllocatedAt", -1.0) == joined
        StorageUtil.SetFloatValue(leader, "Intel_PartyOf", led)
        StorageUtil.SetFloatValue(leader, "Intel_PartyTask", led)
        StorageUtil.SetFloatValue(member, "Intel_PartyOf", led)
        StorageUtil.SetFloatValue(member, "Intel_PartyTask", joined)
    EndIf
EndFunction

Bool Function GoesInCompany(Int slot, Actor npc, Float began)
    ; Destination labels are shared by unrelated orders. An independent trip needs no alias scan.
    Float party = StorageUtil.GetFloatValue(npc, "Intel_PartyOf", -1.0)
    If party < 0.0 || StorageUtil.GetFloatValue(npc, "Intel_PartyTask", -1.0) != began
        Return false
    EndIf
    Int i = 0
    While i < Core.MAX_SLOTS
        If i != slot && (Core.SlotStates[i] == Core.SlotStates[slot] || (Core.SlotTaskTypes[i] == "escort_target" && Core.SlotStates[i] == 3))
            ReferenceAlias seat = Core.GetAgentAlias(i)
            If seat
                Actor other = seat.GetActorReference()
                If other && other != npc && StorageUtil.GetFloatValue(other, "Intel_PartyOf", -1.0) == party && StorageUtil.GetFloatValue(other, "Intel_PartyTask", -2.0) == StorageUtil.GetFloatValue(other, "Intel_TaskAllocatedAt", -1.0)
                    Return true
                EndIf
            EndIf
        EndIf
        i += 1
    EndWhile
    Return false
EndFunction

Function NoteHorse(Actor npc, Float began, Int leg)
    {4.4. The trip has put them in the saddle. The game picks the horse: of two that are theirs it can be another than the one they were
    sent to. So the one they sit on is written down, once and only now, and nobody's horse is taken home that was never ridden.
    Intel_RideLooks below nothing: written down. Not certain yet which one it is: at the next look.}
    Actor under = IntelEngine_Speech.HorseUnder(npc)
    If !under
        Return
    EndIf
    Bool home = IntelEngine_Speech.HorseIsHome(under)
    If !Core.StillOn(npc, began, leg)
        Return
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_RideLooks", -1)
    If home
        StorageUtil.SetFormValue(under, "Intel_RiderIs", npc)
        StorageUtil.FormListAdd(self, "Intel_HorsesOut", under, false)
    EndIf
EndFunction

Function HorsesHome()
    {4.4. A horse somebody was put on for a trip stands where they got off it, for the way back. With no trip of theirs any more it goes back
    to its own place, once nobody can see it. Once a game hour, and on load.}
    Int i = StorageUtil.FormListCount(self, "Intel_HorsesOut") - 1
    While i >= 0
        Actor horse = StorageUtil.FormListGet(self, "Intel_HorsesOut", i) as Actor
        If !horse || horse.IsDead()
            StorageUtil.FormListRemoveAt(self, "Intel_HorsesOut", i)
        Else
            Actor rider = StorageUtil.GetFormValue(horse, "Intel_RiderIs") as Actor
            If (!rider || Core.FindSlotByAgent(rider) < 0) && IntelEngine_Speech.HorseMayGo(horse)
                StorageUtil.UnsetFormValue(horse, "Intel_RiderIs")
                StorageUtil.FormListRemoveAt(self, "Intel_HorsesOut", i)
                horse.MoveToMyEditorLocation()
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

Bool Function RodeThere(Actor npc, ObjectReference goal)
    {4.4. Out of the player's sight whoever travels is set down at the goal when the time for the way is over. A rider is not (they
    would stand there without the horse): they are there when they have ridden there. Asked by where they are, which the game
    keeps up for those who are not loaded too.}
    If npc == None || goal == None || !npc.IsOnMount() || npc.GetWorldSpace() == None || npc.GetWorldSpace() != goal.GetWorldSpace()
        Return false
    EndIf
    Return IntelEngine.GetDistance2D(npc, goal) <= Core.ARRIVAL_DISTANCE * 2.0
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
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)   ; 4.4: whose trip is stuck (CheckForArrival)

    ; Layer B: Try location marker navigation (on-screen only).
    If Core.TryWaypointNavigation(slot, npc, dest)
        Return
    EndIf

    ; An interior uses its own coordinates. Restarting the cross-world package in sight forever
    ; is no improvement. Give the same package a local, walkable first leg instead.
    If TryExitLeg(slot, npc, dest, began, 1, true)
        Return
    EndIf

    ; Layer C moves the NPC by a teleport. Not while the player is looking: the hop waits until they look
    ; away (this recovery step is not used up), and the travel time limit stays the last resort.
    If Core.PlayerCanSee(npc)
        Core.SoftStuckRecovery(npc, slot, dest)
        Return
    EndIf
    If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
        Return      ; (nobody is moved toward the goal of a trip that is over)
    EndIf

    ; Indoors a leap of up to 2000 units in a straight line, two metres up, ends inside a wall or outside
    ; the building's shell. Out of sight, the NPC is put at the destination if it is in this cell, else
    ; outside the building's door, from where the road is open.
    If npc.IsInInterior()
        If dest.GetParentCell() == npc.GetParentCell()
            Core.DebugMsg(npc.GetDisplayName() + " stuck indoors, out of sight - placed at the destination")
            Int inRoom = Core.SetDownNear(npc, dest)
            If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
                Return      ; (called off or replaced as a spot was looked for)
            ElseIf inRoom == 0
                Core.SoftStuckRecovery(npc, slot, dest)     ; (4.3: not where the player would see them appear)
                Return
            ElseIf inRoom < 0
                npc.MoveTo(dest)
                StorageUtil.SetFloatValue(npc, "Intel_Reckoned", began)
            EndIf
        ElseIf LeaveInteriorUnseen(slot, npc, dest, began)
            Core.DebugMsg(npc.GetDisplayName() + " stuck indoors, out of sight - placed outside the door")
        EndIf
        If Core.SlotHolds(slot, npc)
            Package indoorPkg = Core.TravelPackageOn(npc, Core.GetTravelPackage(Core.SlotSpeeds[slot]))
            If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
                Return
            EndIf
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
        If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
            Return      ; (as above)
        ElseIf close == 0
            Core.SoftStuckRecovery(npc, slot, dest)     ; (4.3: not where the player would see them appear)
            Return
        ElseIf close < 0
            npc.MoveTo(dest, 0.0, 0.0, 50.0)
            StorageUtil.SetFloatValue(npc, "Intel_Reckoned", began)
        EndIf
        Core.DebugMsg(npc.GetDisplayName() + " arrived (placed at the destination by stuck recovery)")
        npc.EvaluatePackage()
        If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == began
            OnArrival(slot, npc)
        EndIf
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
        If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
            Return      ; (as above; the first of these hops is told, and an answer to it can be a new order)
        ElseIf spot.Length >= 3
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
        If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
            Return      ; (called off or replaced as they were moved: no walk of ours for a trip that is over)
        EndIf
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
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)   ; 4.4: (CheckForArrival)
    String npcName = npc.GetDisplayName()
    Actor player = Game.GetPlayer()

    ; Off-screen teleport / On-screen narrate failure
    ; (Unseen by the player, not merely unloaded: see Core.OutOfPlayersSight.)
    If Core.OutOfPlayersSight(npc) && !(StorageUtil.GetFormValue(npc, "Intel_RefusedExit") && ExitStillRefused(npc))
        If npc.IsOnMount()
            ; 4.4: not off the horse. They set out anew; the hour of the meeting is what ends it (CheckTravelSlotNow, six hours late).
            Core.InitializeDepartureTracking(slot, npc)
            If npc.Is3DLoaded()
                npc.EvaluatePackage()
            EndIf
            Return
        EndIf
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
            If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
                Return
            EndIf
            npc.MoveTo(dest, 0.0, 0.0, 50.0)
            StorageUtil.SetFloatValue(npc, "Intel_Reckoned", began)
            If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
                Return
            EndIf
            StepInside(slot, npc, dest)
            npc.EvaluatePackage()
            If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) == began
                OnArrival(slot, npc)
            EndIf
            Return
        EndIf
    EndIf

    ; In sight or unable to leave: report the missed departure, never an arrival.
    Core.DebugMsg(npcName + " failed to depart for meeting - narrating failure")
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
    If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
        Return      ; (given something else as it was told: that keeps its packages, its slot and its place in the calendar)
    EndIf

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
    If Core.FollowIsPaused(npc)
        ; 4.3+: they walk with the player, and both are there: the way is over, and from here they come along again. (They were kept
        ; by the player with a stay of ours, up to an hour or until the player had gone off without them.)
        Core.DebugMsg(npc.GetDisplayName() + " has arrived and walks with the player again")
        StorageUtil.SetStringValue(npc, "Intel_Result", "arrived")
        Core.ClearSlotRestoreFollower(slot, npc)
        Core.ReleaseLinger(npc)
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
    Return npc != None && (StorageUtil.FormListFind(self, "Intel_ParkedWaiters", npc as Form) >= 0 || (columnPeople && columnPeople.Find(npc) >= 0))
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
    If columnPeople && npc && columnPeople.Find(npc) >= 0
        StopColumnMember(npc, 0)
        Return
    EndIf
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
    IntelEngine_Speech.CancelDepartures()
    MoreDepartures = false
    If columnPeople
        CancelColumn()
    EndIf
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
    Float began = Core.AllocateSlot(slot, courier, "travel", label, 1, "IntelEngine errand", IntelEngine_API.ErrandReport(courier, ticket))
    If !Core.LeavesForTask(slot, courier, began)
        DropSlotMark(slot)
        Return false
    EndIf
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
        If !Core.SlotHolds(slot, courier) || StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") != ticket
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
    StorageUtil.UnsetIntValue(courier, "Intel_RoadStops")
    If StorageUtil.GetFormValue(courier, "Intel_RefusedExit")
        StorageUtil.UnsetFormValue(courier, "Intel_RefusedExit")
        StorageUtil.UnsetFloatValue(courier, "Intel_RefusedExitAt")
        StorageUtil.FormListClear(courier, "Intel_BlockedExits")
    EndIf
    StorageUtil.SetFloatValue(courier, "Intel_TaskStartTime", Utility.GetCurrentGameTime())
    If walkTo      ; (4.4: no marker to be had this once. The leg begins all the same, and WalkErrandAgain sees to the walk.)
        PO3_SKSEFunctions.SetLinkedRef(courier, walkTo, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(courier, Core.GetTravelPackage(Core.SlotSpeeds[slot]), Core.PRIORITY_TRAVEL, 1)
    EndIf
    Core.InitializeStuckTrackingForSlot(slot, courier)
    Core.InitOffScreenTracking(slot, courier, dest)
    If Core.SlotHolds(slot, courier) && StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") == ticket
        IntelEngine_Speech.ErrandLeg(courier, ticket, StorageUtil.GetFloatValue(courier, "Intel_OffscreenArrival"), MAX_TASK_HOURS)
    EndIf
    courier.EvaluatePackage()
    Core.RequestTick(Core.UPDATE_INTERVAL)
EndFunction


Bool Function StillOnErrand(Int slot, Actor courier, Int ticket, Float began)
    {4.4. The same person, the same errand and the same task, after anything that gave others a turn.}
    Return Core.HoldsTask(slot, courier, began) && StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") == ticket
EndFunction

Bool Function OnThisLeg(Int slot, Actor courier, Int ticket, Float began, ObjectReference dest, Float leg, Int speed)
    {4.4. ... and still on the way to the same goal, on the same leg, at the same pace.}
    Return Core.WalksOn(slot, courier, began, 1, speed) && StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") == ticket \
        && StorageUtil.GetFormValue(courier, "Intel_DestMarker") == dest && StorageUtil.GetFloatValue(courier, "Intel_TaskStartTime") == leg
EndFunction

Function EndErrandLeg(Int slot, Actor courier, Int ticket, Float began, Bool gone)
    {4.4. This leg comes to nothing: its time is up, or (gone) nobody and nothing is there any more. On the way out they turn back to
    the player with what they carry, and say why. On the way back the errand is given up as ever: they follow again, or go home.}
    If !StillOnErrand(slot, courier, ticket, began)
        Return
    EndIf
    If ticket > 0 && IntelEngine_Speech.ErrandBack(courier, ticket, gone)
        String why = IntelEngine_API.ErrandReport(courier, ticket)
        If !StillOnErrand(slot, courier, ticket, began)
            Return
        EndIf
        StorageUtil.SetStringValue(courier, "Intel_TaskReason", why)
        Core.SetSlotState(slot, courier, 1)
        SendErrandLeg(slot, courier, Game.GetPlayer(), ticket)
        Core.PushDashboardState()
        Return
    EndIf
    If StillOnErrand(slot, courier, ticket, began)
        StorageUtil.SetStringValue(courier, "Intel_Result", "gave_up")
        Core.ClearSlotRestoreFollower(slot, courier)
    EndIf
EndFunction

Function KeepErrandGoing(Int slot, Actor courier, Int ticket, Float began, ObjectReference dest)
    {4.4. Nothing came of this look at somebody on an errand: they wait for something, are out of sight, or should be walking. Whoever
    gets nowhere for a while with nothing to wait for has their walk given to them again (the DLL says how often: JourneyWatch.h). Nobody
    is moved, nothing is said, and the leg's own time goes on.}
    Int stands = IntelEngine_Speech.ErrandStands(courier, ticket, dest)
    If stands == 2
        EndErrandLeg(slot, courier, ticket, began, false)
        Return
    EndIf
    If stands == 0
        If courier.Is3DLoaded() && Core.HoldsTask(slot, courier, began)
            IntelEngine.ResetStuckSlot(slot, courier)
        EndIf
        Return
    EndIf
    ; What only the script knows: a song, a talk, a scene or another mod's order.
    If Core.ReleasePerformingBard(slot, courier)
        Return
    EndIf
    If Core.IsHeldByTalk(courier)
        Core.PauseStuckChecks(slot, courier)
        IntelEngine_Speech.ErrandHeld(courier, ticket, 3)
        Return
    EndIf
    If Core.HeldByAnotherPackage(slot, courier)
        IntelEngine_Speech.ErrandHeld(courier, ticket, 4)
        Return
    EndIf
    IntelEngine_Speech.ErrandHeld(courier, ticket, 0)
    If stands == 3 && StillOnErrand(slot, courier, ticket, began)
        WalkErrandAgain(slot, courier, ticket, began, dest)      ; (what came between is over: the walk they were about to be given)
        Return
    EndIf
    If !StillOnErrand(slot, courier, ticket, began)
        Return
    EndIf
    Int stall = IntelEngine.CheckStuckStatus(courier, slot, Core.STUCK_DISTANCE_THRESHOLD)
    If stall == 0
        Return
    EndIf
    If Core.AtShutDoor(courier, dest, false) == 2
        IntelEngine.ResetStuckSlot(slot, courier)
        IntelEngine_Speech.ErrandHeld(courier, ticket, 5)
        Return
    EndIf
    If !StillOnErrand(slot, courier, ticket, began)
        Return
    EndIf
    If Core.GoesThroughDoor(courier, began, dest)
        IntelEngine.ResetStuckSlot(slot, courier)
        Return
    EndIf
    If stall != 2 && StillOnErrand(slot, courier, ticket, began) && TryExitLeg(slot, courier, dest, began, 1, stall >= 3)
        Return
    EndIf
    If IntelEngine_Speech.ErrandAgain(courier, ticket, dest)
        WalkErrandAgain(slot, courier, ticket, began, dest)
    EndIf
EndFunction

Function WalkErrandAgain(Int slot, Actor courier, Int ticket, Float began, ObjectReference dest)
    {4.4. Only the walk of ours comes off and goes on again, to the same goal. When this leg began and when they are reckoned to be there
    stay as they are. Asked at every turn others are given whether this still is the errand it was.}
    Int speed = Core.SlotSpeeds[slot]
    Float leg = StorageUtil.GetFloatValue(courier, "Intel_TaskStartTime")
    Package pace = Core.GetTravelPackage(speed)
    ObjectReference walkTo = dest
    If !(dest as Actor) && StorageUtil.GetIntValue(courier, "Intel_RoadStops", 0) != -3
        walkTo = Core.TravelStandIn(courier, dest)
    EndIf
    If !pace || !walkTo || !OnThisLeg(slot, courier, ticket, began, dest, leg, speed)
        Return
    EndIf
    Int stands = IntelEngine_Speech.RiderStands(courier)
    If stands == 2      ; (in the saddle they are only set going: the walk begins with nobody up there)
        SetGoing(slot, courier)
        IntelEngine.ResetStuckSlot(slot, courier)
        IntelEngine_Speech.ErrandWalks(courier, ticket, dest)
        Return
    ElseIf stands == 1 || !Core.RideOff(courier)
        Return
    EndIf
    ActorUtil.RemovePackageOverride(courier, pace)
    Int others = ActorUtil.CountPackageOverride(courier)      ; (other mods' orders, on them before this)
    Core.LetGoOfPace(courier, pace)
    If !OnThisLeg(slot, courier, ticket, began, dest, leg, speed)
        Return      ; (whoever came between has put on them what they carry now)
    EndIf
    ; ... and what: a talk, a scene, a fight, a door. Then the walk stays off until that is over (ErrandStands says 3).
    Bool busy = Core.IsHeldByTalk(courier) || ActorUtil.CountPackageOverride(courier) > others
    If !IntelEngine_Speech.ErrandFree(courier, ticket, dest, busy) || !OnThisLeg(slot, courier, ticket, began, dest, leg, speed)
        Return
    EndIf
    ; The order may currently be routing to a door. Keep its link when restarting the pace.
    If StorageUtil.GetIntValue(courier, "Intel_RoadStops", 0) == -3
        ObjectReference point = StorageUtil.GetFormValue(courier, "Intel_CurrentWaypoint") as ObjectReference
        If point
            walkTo = point
        EndIf
    EndIf
    PO3_SKSEFunctions.SetLinkedRef(courier, walkTo, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(courier, pace, Core.PRIORITY_TRAVEL, 1)
    If !Core.WalksOn(slot, courier, began, 1, speed) || StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") != ticket
        Core.UndoSpeedChange(slot, courier, began, pace)
        Return
    EndIf
    If !OnThisLeg(slot, courier, ticket, began, dest, leg, speed)
        RecoverTravelPackage(slot)      ; (another leg of theirs by now: linked to that goal again)
        Return
    EndIf
    courier.EvaluatePackage()
    IntelEngine.ResetStuckSlot(slot, courier)
    IntelEngine_Speech.ErrandWalks(courier, ticket, dest)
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
    Float began = StorageUtil.GetFloatValue(courier, "Intel_TaskAllocatedAt", -1.0)      ; (whose errand this is: CheckForArrival)
    Int ticket = StorageUtil.GetIntValue(courier, "Intel_ErrandTicket")
    ObjectReference dest = StorageUtil.GetFormValue(courier, "Intel_DestMarker") as ObjectReference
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
        ; 4.4: is there anybody or anything to go to (the DLL's JourneyWatch)? Nowhere just now is waited for, gone for good ends the way.
        Int goal = 2
        If ticket > 0 && dest
            goal = IntelEngine_Speech.ErrandLook(courier, ticket, dest, StorageUtil.GetFloatValue(courier, "Intel_TaskStartTime"), \
                StorageUtil.GetFloatValue(courier, "Intel_OffscreenArrival"))
        EndIf
        If goal >= 2      ; (2 gone for good; 3 there, and too late: nothing is handed over any more)
            EndErrandLeg(slot, courier, ticket, began, goal == 2)
            Return
        EndIf
        If StorageUtil.GetIntValue(courier, "Intel_RoadStops", 0) == -3 && Core.CheckWaypointArrival(slot, courier, dest)
            Return
        EndIf
        If goal == 1 || courier.IsInCombat()      ; (the leg's time goes on meanwhile)
            KeepErrandGoing(slot, courier, ticket, began, dest)
            Return
        EndIf
        ; Elapsed time is never proof of a handover.
        If !courier.Is3DLoaded() && (courier.GetParentCell() != dest.GetParentCell() || courier.GetDistance(dest) > 420.0)
            Core.HandleOffScreenTravel(slot, courier, dest, began)
        EndIf
        If !Core.SlotHolds(slot, courier) || StorageUtil.GetIntValue(courier, "Intel_ErrandTicket") != ticket
            Return
        EndIf
        outcome = IntelEngine_API.ErrandArrive(courier, ticket, dest)
        If outcome == 0
            ; (Asked last, so that whoever has come the whole way while nobody was looking has arrived, however late it is.)
            KeepErrandGoing(slot, courier, ticket, began, dest)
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
