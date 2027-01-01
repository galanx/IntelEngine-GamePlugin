Scriptname IntelEngine_NPCTasks extends Quest
{
    IntelEngine NPC Task System

    Handles complex NPC-to-NPC interactions:
    - Fetch NPC: Go find someone and bring them back
    - Deliver Message: Go tell someone something
    - Search: Help find someone

    All tasks use natural travel - NPCs walk/run, no teleporting.
    Targets follow the agent back naturally using follow packages.
}

; =============================================================================
; PROPERTIES
; =============================================================================

IntelEngine_Core Property Core Auto

IntelEngine_Travel Property Travel Auto
{Reference to travel script}

; =============================================================================
; CONSTANTS
; =============================================================================


Float Property LEAD_PAUSE_DISTANCE = 1500.0 AutoReadOnly
{If player falls behind this far, NPC pauses to wait}

Float Property LEAD_RESUME_DISTANCE = 500.0 AutoReadOnly
{If player gets within this distance, NPC auto-resumes searching}

Float Property GUIDE_DOOR_SECONDS = 20.0 AutoReadOnly
{The longest a guide who will go in stands at the door, whatever is being said.}
Float Property GUIDE_STEP_SECONDS = 8.0 AutoReadOnly
{Getting no nearer to the door for this long, they go in from where they stand.}

; STUCK_DISTANCE_THRESHOLD, LINGER_APPROACH_DISTANCE, LINGER_FAR_TICKS_LIMIT,
; DEPARTURE_CHECK_CYCLES are defined on Core (single source of truth).

; =============================================================================
; TASK-SPECIFIC CONSTANTS
; =============================================================================

Float Property MIN_TASK_HOURS = 1.0 AutoReadOnly
{Minimum deadline in game hours (even for nearby targets)}

Float Property MAX_TASK_HOURS = 6.0 AutoReadOnly
; H35: how far somebody on an errand must have come since their time limit was last looked at to be "getting
; there" (about twenty paces; somebody caught on a thing shuffles within a few).
Float Property ERRAND_PROGRESS_UNITS = 1500.0 AutoReadOnly
{Maximum deadline in game hours (even for cross-map targets)}

; STATE_AT_TARGET moved to Core.STATE_AT_TARGET (=8)

Int Property MAX_TARGET_WAIT_CYCLES = 15 AutoReadOnly
{Max cycles to wait for the fetched target to walk to the player (~45s).
Progress-tracked: if target is getting closer, the counter resets.}

; STATE_TARGET_PRESENTING (9) and MAX_PRESENT_CYCLES removed.
; Target-first completion in CheckReturnArrival makes intermediate states unnecessary.

; LINGER_RELEASE_DISTANCE defined on Core (single source of truth).

Float Property RETURN_POLL_INTERVAL = 0.5 AutoReadOnly
{Fast update interval when NPCs are in state 3 (returning). Catches arrival
within ~50 units of drift instead of ~300 at the normal 3s interval.}

Int Property MAX_LINGER_SLOTS = 5 AutoReadOnly
{Maximum concurrent lingering targets — matches MAX_SLOTS.}

Float Property TARGET_WAIT_SECONDS = 45.0 AutoReadOnly
{Real seconds the agent waits at the player for a fetched NPC who is getting no closer. Was counted in
monitoring passes (MAX_TARGET_WAIT_CYCLES, "~45s"), but while anyone is returning the passes come every
half second: the wait was over after seven seconds.}

Float Property TARGET_NUDGE_SECONDS = 9.0 AutoReadOnly
{Real seconds between the nudges given to a fetched NPC who is getting no closer (three at most).}

Float Property LINGER_APPROACH_MAX_HOURS = 0.25 AutoReadOnly
{Game hours a fetched NPC keeps walking toward a player they cannot reach before settling where they are.}

Float Property LINGER_VISIT_HOURS = 2.0 AutoReadOnly
{Game hours a fetched NPC stays at the player's side when the player does not walk away.}

Float Property LINGER_AFTER_TALK_HOURS = 0.5 AutoReadOnly
{A fetched NPC stays at least this long (game hours) after their last spoken line: never sent off mid-conversation.}

Float Property ESCORT_HOLD_HOURS = 0.5 AutoReadOnly
{Game hours an escorted NPC is held at the destination when nobody asked them to wait there for the player.}

Float Property SEARCH_WAIT_MAX_HOURS = 2.0 AutoReadOnly
{Game hours a searching NPC waits for a player who has fallen behind before giving the search up.}

Float Property SEARCH_MAX_HOURS = 24.0 AutoReadOnly
{Game hours after which a search is ended whatever state it is in (a search had no time limit at all).}

; =============================================================================
; INITIALIZATION
; =============================================================================

Function EnsureMonitoringAlive()
    {Lightweight heartbeat: if active NPC tasks exist, re-register the update loop.
    Called by Schedule's game-time loop as a safety net against Papyrus VM stack dumps.}
    Int i = 0
    While i < Core.MAX_SLOTS
        String taskType = Core.SlotTaskTypes[i]
        If Core.SlotStates[i] != 0 && IsNPCTaskType(taskType)
            Core.RequestTick(Core.UPDATE_INTERVAL)
            Return
        EndIf
        i += 1
    EndWhile
    ; Lingering targets hold no slot, but only this loop ever releases them.
    If HasLingeringTargets()
        Core.RequestTick(Core.UPDATE_INTERVAL)
    EndIf
EndFunction

Function RestartMonitoring()
    {Restart the update loop after game load. Called by Core.Maintenance().
    RegisterForSingleUpdate is per-script and doesn't survive save/load.
    Without this, tasks loaded from a save would never be monitored.
    Also re-applies AI packages which are runtime-only and don't persist.}
    Bool hasActive = false
    Int i = 0
    While i < Core.MAX_SLOTS
        String taskType = Core.SlotTaskTypes[i]
        If Core.SlotStates[i] != 0 && IsNPCTaskType(taskType)
            hasActive = true
            RecoverSlotPackages(i)
        EndIf
        i += 1
    EndWhile
    If hasActive
        Core.RequestTick(Core.UPDATE_INTERVAL)
        Core.DebugMsg("NPCTasks monitoring restarted")
    EndIf
    ; A fetched or escorted NPC who lingers holds no slot. With no task running nobody asked for a tick
    ; after a load: they kept their sandbox (or their walk toward the player) with nothing left to end it.
    If HasLingeringTargets()
        RelinkLingeringTargets()
        Core.RequestTick(Core.UPDATE_INTERVAL)
    EndIf
EndFunction

Function RelinkLingeringTargets()
    {The package overrides of a lingering target survive a save, the linked ref they work around does not.}
    Actor player = Game.GetPlayer()
    Int i = StorageUtil.FormListCount(self, "Intel_LingeringTargets") - 1
    While i >= 0
        Actor target = StorageUtil.FormListGet(self, "Intel_LingeringTargets", i) as Actor
        If target != None && !target.IsDead() && !target.IsDisabled()
            ObjectReference anchor = player
            If StorageUtil.GetIntValue(target, "Intel_LingerPhase", 0) == 3
                ; Waiting at the escort destination. (A sandbox around a marker that is not loaded crashes
                ; the engine, see Travel.OnArrival: then the place is where they stand.)
                anchor = StorageUtil.GetFormValue(target, "Intel_LingerDestRef") as ObjectReference
                If anchor == None || !target.Is3DLoaded()
                    anchor = target
                EndIf
            EndIf
            PO3_SKSEFunctions.SetLinkedRef(target, anchor, Core.IntelEngine_TravelTarget)
            If target.Is3DLoaded() || StorageUtil.GetIntValue(target, "Intel_LingerGuide") <= 0
                target.EvaluatePackage()   ; (a guide who waits inside is out of sight: see GuideGoesIn)
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

Function RecoverSlotPackages(Int slot)
    {Re-apply AI packages after save/load. Runtime package overrides and
    linked references don't survive save/load — without this, agents
    would stand idle until stuck detection teleports them.}
    ReferenceAlias slotAlias = Core.GetAgentAlias(slot)
    If slotAlias == None
        Return
    EndIf
    Actor agent = slotAlias.GetActorReference()
    If agent == None || agent.IsDead()
        Return
    EndIf

    Int taskState = Core.SlotStates[slot]
    String taskType = Core.SlotTaskTypes[slot]
    Int speed = Core.SlotSpeeds[slot]
    Package travelPkg = Core.GetTravelPackage(speed)

    If taskState == 1
        ; Traveling to target — re-apply travel package
        ObjectReference dest = StorageUtil.GetFormValue(agent, "Intel_DestMarker") as ObjectReference
        If dest != None
            ; The linked ref is back on the real destination: a waypoint detour from before the load is void.
            StorageUtil.UnsetFormValue(agent, "Intel_CurrentWaypoint")
            PO3_SKSEFunctions.SetLinkedRef(agent, dest, Core.IntelEngine_TravelTarget)
            ActorUtil.AddPackageOverride(agent, travelPkg, Core.PRIORITY_TRAVEL, 1)
            agent.EvaluatePackage()
            Core.DebugMsg("Recovered travel package for " + agent.GetDisplayName() + " (outbound)")
        EndIf

    ElseIf taskState == 3
        ; Returning — travel to player
        ObjectReference returnMarker = StorageUtil.GetFormValue(agent, "Intel_ReturnMarker") as ObjectReference
        If returnMarker == None
            returnMarker = Game.GetPlayer()
        EndIf
        PO3_SKSEFunctions.SetLinkedRef(agent, returnMarker, Core.IntelEngine_TravelTarget)
        ; The slot's speed is the package that was applied (walk, or jog for a delivery return).
        ActorUtil.AddPackageOverride(agent, travelPkg, Core.PRIORITY_TRAVEL, 1)
        agent.EvaluatePackage()

        ; Also recover target's travel package for fetch/escort returns
        If taskType == "fetch_npc" || taskType == "escort_target"
            Actor target = StorageUtil.GetFormValue(agent, "Intel_TargetNPC") as Actor
            String result = StorageUtil.GetStringValue(agent, "Intel_Result")
            If target != None && !target.IsDead() && result != "refused"
                PO3_SKSEFunctions.SetLinkedRef(target, returnMarker, Core.IntelEngine_TravelTarget)
                ActorUtil.AddPackageOverride(target, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
                target.EvaluatePackage()
            EndIf
        EndIf
        Core.DebugMsg("Recovered return package for " + agent.GetDisplayName())

    ElseIf taskState == 5 && taskType == "search_for_actor"
        ; Waiting for player to catch up — re-apply sandbox so agent stays put (around themselves: with no
        ; linked ref the sandbox has no place and they head for home, see HandleSearchState)
        PO3_SKSEFunctions.SetLinkedRef(agent, agent as ObjectReference, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(agent, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
        agent.EvaluatePackage()
        Core.DebugMsg("Recovered sandbox package for " + agent.GetDisplayName() + " (search wait)")
    EndIf

    ; Re-initialize stuck tracking so detection starts fresh
    Core.InitializeStuckTrackingForSlot(slot, agent)
EndFunction

; InitializeStuckTrackingForSlot moved to Core

; =============================================================================
; TARGET LINGERING — PROXIMITY-BASED
; After fetch completion the target lingers near the player using a tight
; sandbox (SandboxNearPlayerPackage, 200-unit radius). The NPC idles, sits,
; or uses furniture near the player without walking into their face.
; Released when the player leaves Core.LINGER_RELEASE_DISTANCE.
;
; Uses StorageUtil instead of script-level arrays to avoid save-compatibility
; issues when script variables change between builds. Linger state stored on
; each target actor; list of lingering targets stored on the quest form.
; =============================================================================

Bool Function OnAnErrand(Actor who)
    Return Core.HasOtherErrand(-1, who)
EndFunction

Function StartTargetLinger(Actor target, Actor agent)
    {Start lingering near the player. Phase 1: walk toward player using
    TravelPackage_Walk. Phase 2: sandbox within 200 units once close (100 units).
    Released when the player leaves Core.LINGER_RELEASE_DISTANCE (800 units).}

    ; Already lingering (fetched a second time while still at the player's side): the visit starts over.
    ; This used to return here, with the walk package of the new fetch still on them and nothing left
    ; that would take it off: they kept walking into the player after the linger had ended.
    If StorageUtil.GetIntValue(target, "Intel_LingerPhase", 0) > 0
        Core.DebugMsg(target.GetDisplayName() + " already lingering, starting over")
        ClearLingerSlot(target)
    EndIf

    Actor player = Game.GetPlayer()

    ; Remove IntelEngine packages only — preserve SkyrimNet/other packages
    Bool wasFree = !OnAnErrand(target)
    If target.Is3DLoaded() && target.GetCurrentPackage() == Core.TravelPackage_Walk
        ; 4.3: they walked here by the very package that is to take them to the player: another one first (Core.StayWhereTheyAre).
        Core.StayWhereTheyAre(target)
    EndIf

    ; Phase 1: Walk toward the player
    Core.ReleaseFromBardHold(target, true)
    If wasFree && OnAnErrand(target)
        Return      ; (4.3: sent off or taken along meanwhile: what is on them now belongs to that)
    EndIf
    PO3_SKSEFunctions.SetLinkedRef(target, player as ObjectReference, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(target, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
    ; (4.3: the others only now. With none of ours on them their own day has them, be it for a tenth of a second.)
    ActorUtil.RemovePackageOverride(target, Core.TravelPackage_Jog)
    ActorUtil.RemovePackageOverride(target, Core.TravelPackage_Run)
    If Core.TravelPackage_Stalk
        ActorUtil.RemovePackageOverride(target, Core.TravelPackage_Stalk)
    EndIf
    If Core.SandboxPackage
        ActorUtil.RemovePackageOverride(target, Core.SandboxPackage)
    EndIf
    ActorUtil.RemovePackageOverride(target, Core.SandboxNearPlayerPackage)
    Utility.Wait(0.1)
    If (wasFree && OnAnErrand(target)) || target.GetLinkedRef(Core.IntelEngine_TravelTarget) != player as ObjectReference
        ; 4.3: an errand has taken them in that moment. The stay went on over it: at the next look it took the errand's walk off
        ; and kept somebody by the player who was being brought to another door.
        Core.DebugMsg(target.GetDisplayName() + " is on another errand, no stay")
        Return
    EndIf
    target.EvaluatePackage()

    ; Store linger state — phase 1 = approaching player
    StorageUtil.SetIntValue(target, "Intel_LingerPhase", 1)
    StorageUtil.SetFormValue(target, "Intel_LingerAgent", agent)
    ; The approach has its own clock (see CheckLingeringTargets).
    StorageUtil.SetFloatValue(target, "Intel_LingerUntil", Utility.GetCurrentGameTime() + LINGER_APPROACH_MAX_HOURS / 24.0)
    StorageUtil.FormListAdd(self, "Intel_LingeringTargets", target, false)

    Core.DebugMsg(target.GetDisplayName() + " approaching player (linger phase 1)")
    Core.RequestTick(Core.UPDATE_INTERVAL)
EndFunction

Function ClearLingerSlot(Actor target)
    {Remove all linger state from a target actor and remove from the list.}
    StorageUtil.UnsetIntValue(target, "Intel_LingerPhase")
    StorageUtil.UnsetFormValue(target, "Intel_LingerAgent")
    StorageUtil.UnsetIntValue(target, "Intel_LingerFarTicks")
    StorageUtil.UnsetFloatValue(target, "Intel_LingerLastDist")
    StorageUtil.UnsetFloatValue(target, "Intel_LingerUntil")
    StorageUtil.UnsetFloatValue(target, "Intel_LingerCap")
    ; Escort-wait keys (safe to unset even if not present)
    StorageUtil.UnsetStringValue(target, "Intel_LingerDestName")
    StorageUtil.UnsetFloatValue(target, "Intel_LingerStart")
    StorageUtil.UnsetFormValue(target, "Intel_LingerDestRef")
    StorageUtil.UnsetIntValue(target, "Intel_LingerNoGreet")
    StorageUtil.UnsetIntValue(target, "Intel_LingerGuide")
    StorageUtil.UnsetFormValue(target, "Intel_WaitsBeside")
    StorageUtil.UnsetIntValue(target, "Intel_LingerFollowSeen")   ; Core.FollowOrderedWhileLingering
    StorageUtil.UnsetFloatValue(target, "Intel_HeldUntil")   ; IntelEngine_Lives.HoldWaiting
    StorageUtil.FormListRemove(self, "Intel_LingeringTargets", target, true)
EndFunction

Function HoldForTheWait(Actor npc)
    {Before they are out of sight: the game lets go of whoever it does not have to keep (IntelEngine_Lives.HoldWaiting).}
    IntelEngine_Lives lives = Quest.GetQuest("IntelEngine_Lives") as IntelEngine_Lives
    If lives != None
        lives.HoldWaiting(npc)
    EndIf
EndFunction

Function ForgetLinger(Actor npc, Bool removePackages = true)
    {The NPC is taken into a new task, as its agent or as the one being fetched or escorted: the old visit is
    over. Without this the linger went on handling them. On its next pass it took the new task's walk
    package off and pointed their travel target at the player ("reached player, sandboxing"), or, when an
    escort wait ran out, removed every package the new task had put on them.
    removePackages = false for an agent: the task start clears their packages itself, when they set off.}
    If npc == None
        Return
    EndIf
    If StorageUtil.GetIntValue(npc, "Intel_LingerPhase", 0) <= 0 && StorageUtil.FormListFind(self, "Intel_LingeringTargets", npc as Form) < 0
        Return
    EndIf
    Core.DebugMsg(npc.GetDisplayName() + " leaves the linger for a new task")
    If removePackages
        Core.RemoveIntelPackages(npc, false)
    EndIf
    ClearLingerSlot(npc)
EndFunction

Bool Function LingerVisitIsOver(Actor target)
    {The clock of a visit at the player's side. A fetched NPC used to stay for as long as the player did not
    walk away: for good, when the player was at home. The visit ends after LINGER_VISIT_HOURS, but never in
    the middle of a conversation: while they speak or are spoken to, it runs at least LINGER_AFTER_TALK_HOURS
    past the last line.}
    Float now = Utility.GetCurrentGameTime()
    Float until = StorageUtil.GetFloatValue(target, "Intel_LingerUntil", 0.0)
    If until <= 0.0
        ; A linger that began before this clock existed: it starts now.
        StorageUtil.SetFloatValue(target, "Intel_LingerUntil", now + LINGER_VISIT_HOURS / 24.0)
        Return false
    EndIf
    ; The longest a visit lasts, whatever is being said (set on the first look).
    Float visitCap = StorageUtil.GetFloatValue(target, "Intel_LingerCap", 0.0)
    If visitCap <= 0.0
        StorageUtil.SetFloatValue(target, "Intel_LingerCap", now + Core.LINGER_VISIT_MAX_HOURS / 24.0)
    ElseIf now > visitCap
        Return true
    EndIf
    ; Only a conversation the player is part of keeps them (Core.IsTalkingWithPlayer says why).
    If Core.IsTalkingWithPlayer(target)
        Float stayUntil = now + LINGER_AFTER_TALK_HOURS / 24.0
        If until < stayUntil
            StorageUtil.SetFloatValue(target, "Intel_LingerUntil", stayUntil)
        EndIf
        Return false
    EndIf
    Return now > until
EndFunction

Function CheckLingeringTargets()
    {Check lingering targets. Phase 1: NPC walks toward player — switch to
    sandbox at 100 units. Phase 2: sandbox near player — release when player
    walks 800 units away.}
    IntelEngine_Meet.OrdersOver()
    IntelEngine_Invite.Answers()
    Actor player = Game.GetPlayer()
    Int i = StorageUtil.FormListCount(self, "Intel_LingeringTargets") - 1
    While i >= 0
        Actor target = StorageUtil.FormListGet(self, "Intel_LingeringTargets", i) as Actor
        If target == None || target.IsDead() || target.IsDisabled()
            ; Invalid entry — clean up
            If target != None
                Core.DebugMsg(target.GetDisplayName() + " linger target invalid, clearing")
                Core.RemoveIntelPackages(target)
                ClearLingerSlot(target)
            Else
                StorageUtil.FormListRemoveAt(self, "Intel_LingeringTargets", i)
            EndIf
        ElseIf OnAnErrand(target)
            ; They run a task of their own now, or are taken along on one, started by something that did not come through ForgetLinger.
            ; Its packages are theirs: only the linger is dropped.
            Core.DebugMsg(target.GetDisplayName() + " has a task of their own, linger dropped")
            ClearLingerSlot(target)
        ElseIf Core.GoingToAPrivateScene(target)
            ; Another mod's scene has sent them somewhere: the visit ends there and then (Core.GoingToAPrivateScene).
            Core.DebugMsg(target.GetDisplayName() + " is called to a private scene, linger over")
            Core.RemoveIntelPackages(target, false)
            Core.ReleaseLinger(target)
            ClearLingerSlot(target)
        Else
            Actor agent = StorageUtil.GetFormValue(target, "Intel_LingerAgent") as Actor
            Int phase = StorageUtil.GetIntValue(target, "Intel_LingerPhase", 0)

            If phase == 1
                ; Phase 1: NPC walking toward player.
                ; Switch to sandbox when within 100 units.
                Bool closeEnough = false
                Bool stillFar = true
                Float targetDist = -1.0
                If target.Is3DLoaded() && player.Is3DLoaded()
                    targetDist = target.GetDistance(player)
                    closeEnough = targetDist <= Core.LINGER_APPROACH_DISTANCE
                    stillFar = targetDist > Core.LINGER_RELEASE_DISTANCE
                ElseIf target.GetParentCell() == player.GetParentCell()
                    ; Same cell off-screen — close enough in interiors
                    Cell targetCell = target.GetParentCell()
                    stillFar = false
                    If targetCell != None && targetCell.IsInterior()
                        closeEnough = true
                    EndIf
                EndIf

                ; Near the player but getting no closer (a ledge, a locked gate, a crowd): they kept walking
                ; at whatever was in the way for as long as the player stayed around. After
                ; LINGER_APPROACH_MAX_HOURS they settle where they are.
                If !closeEnough && !stillFar && Utility.GetCurrentGameTime() > StorageUtil.GetFloatValue(target, "Intel_LingerUntil", 999999.0)
                    Core.DebugMsg(target.GetDisplayName() + " cannot get closer to the player, settling here")
                    closeEnough = true
                EndIf

                If closeEnough
                    ; Add sandbox BEFORE removing travel — no gap for default AI to kick in
                    PO3_SKSEFunctions.SetLinkedRef(target, player as ObjectReference, Core.IntelEngine_TravelTarget)
                    ActorUtil.AddPackageOverride(target, Core.SandboxNearPlayerPackage, Core.PRIORITY_TRAVEL, 1)
                    ActorUtil.RemovePackageOverride(target, Core.TravelPackage_Walk)
                    Utility.Wait(0.1)
                    target.EvaluatePackage()
                    StorageUtil.SetIntValue(target, "Intel_LingerPhase", 2)
                    StorageUtil.SetFloatValue(target, "Intel_LingerUntil", Utility.GetCurrentGameTime() + LINGER_VISIT_HOURS / 24.0)
                    Core.DebugMsg(target.GetDisplayName() + " reached player, sandboxing (phase 2)")
                ElseIf stillFar
                    ; Player still far during approach — keep incrementing far ticks
                    Int farTicks = StorageUtil.GetIntValue(target, "Intel_LingerFarTicks", 0) + 1
                    Float lastDist = StorageUtil.GetFloatValue(target, "Intel_LingerLastDist", -1.0)
                    ; The distance to beat is the one at the last step forward, not the one of the last pass:
                    ; while a task is returning the passes come every half second, a walking NPC covers
                    ; less than 50 units in that time, and was sent "heading back" after three of them.
                    If targetDist >= 0.0 && targetDist < lastDist - 50.0
                        farTicks = 0
                    EndIf
                    StorageUtil.SetIntValue(target, "Intel_LingerFarTicks", farTicks)
                    If farTicks == 0 || lastDist < 0.0
                        StorageUtil.SetFloatValue(target, "Intel_LingerLastDist", targetDist)
                    EndIf
                    If farTicks >= Core.LINGER_FAR_TICKS_LIMIT
                        ; Through the shared release (it only took the walk package off): the look-at and the
                        ; linked ref are cleared, and one with no routine of their own is walked home.
                        ActorUtil.RemovePackageOverride(target, Core.TravelPackage_Walk)
                        Core.ReleaseLinger(target)
                        Core.SendTransientEvent(target, agent, target.GetDisplayName() + " is heading back.")
                        Core.DebugMsg(target.GetDisplayName() + " player left during approach, heading home")
                        ClearLingerSlot(target)
                    EndIf
                EndIf

            ElseIf phase == 2
                ; Phase 2: NPC sandboxing near player.
                ; Release when player leaves proximity (same as Travel/StoryEngine), or when the visit has
                ; run its time (see LingerVisitIsOver).
                ; Told to follow the player while lingering (SeverActions' follow, a follower framework): they go
                ; with the player, so nobody is told they are heading back.
                Bool toldToFollow = Core.FollowOrderedWhileLingering(target)
                If toldToFollow || Core.ShouldReleaseLinger(target) || LingerVisitIsOver(target)
                    Core.ReleaseLinger(target)
                    If toldToFollow
                        Core.DebugMsg(target.GetDisplayName() + " goes with the player now: the visit's linger is over")
                    Else
                        Core.SendTransientEvent(target, agent, target.GetDisplayName() + " is heading back.")
                        Core.DebugMsg(target.GetDisplayName() + " visit over, heading home")
                    EndIf
                    ClearLingerSlot(target)
                EndIf

            ElseIf phase == 3
                ; Phase 3: Escort target waiting at destination for player
                ; Timeout after 6 game hours, otherwise check player proximity.
                ; Escorted without being asked to wait for the player: a short hold only (it keeps them from
                ; being pulled straight back by their routine), and no greeting when the player comes by.
                ; They used to get the full wait as well: six hours, and a walk over to a player they were
                ; never told to expect.
                Bool waitsForPlayer = StorageUtil.GetIntValue(target, "Intel_LingerNoGreet") != 1
                ; One who led the player here and has gone in ahead (GuideGoesIn): waits as long as for a player who
                ; falls behind on the way, and is kept inside meanwhile.
                Bool isGuide = StorageUtil.GetIntValue(target, "Intel_LingerGuide") > 0
                ObjectReference waitsAt = StorageUtil.GetFormValue(target, "Intel_LingerDestRef") as ObjectReference
                Cell waitsIn = None
                If waitsAt != None
                    waitsIn = waitsAt.GetParentCell()
                EndIf
                If waitsIn == None || !waitsIn.IsInterior()
                    waitsAt = None      ; (kept in a room, not at a spot under the open sky)
                EndIf
                Float holdHours = 6.0
                If !waitsForPlayer
                    holdHours = ESCORT_HOLD_HOURS
                ElseIf StorageUtil.GetFormValue(target, "Intel_WaitsBeside") != None
                    holdHours = 0.0         ; 4.4: with whoever brought them here, for as long as that one waits and no longer
                    If IntelEngine_Meet.WaitsBeside(target)
                        holdHours = 1000.0
                    EndIf
                ElseIf isGuide
                    holdHours = SEARCH_WAIT_MAX_HOURS
                EndIf
                Float lingerStart = StorageUtil.GetFloatValue(target, "Intel_LingerStart")
                If isGuide && lingerStart > 0.0 && (Utility.GetCurrentGameTime() - lingerStart) * 24.0 > holdHours
                    Core.DebugMsg(target.GetDisplayName() + " has waited inside long enough: back to their own day")
                    Core.RemoveIntelPackages(target, false)
                    Core.ReleaseLinger(target)
                    ClearLingerSlot(target)
                ElseIf lingerStart > 0.0 && (Utility.GetCurrentGameTime() - lingerStart) * 24.0 > holdHours
                    Core.DebugMsg(target.GetDisplayName() + " escort wait timed out")
                    Core.RemoveIntelPackages(target)
                    PO3_SKSEFunctions.SetLinkedRef(target, None, Core.IntelEngine_TravelTarget)
                    Core.ResumeFollow(target)
                    target.EvaluatePackage()
                    ClearLingerSlot(target)
                Else
                    ; Out of sight the game can send them off to their own day whatever package they carry: a guide
                    ; who is no longer in the room they went into is put back at its door. (4.3: and so is whoever was brought
                    ; there: told as arrived, they were outside before the player came, Mikael, test game, 2026-12-23.)
                    If waitsAt != None && !target.Is3DLoaded() && !IntelEngine_Speech.InRoomOf(target, waitsAt)
                        If Core.BackInTheRoom(target, waitsAt)
                            Core.DebugMsg(target.GetDisplayName() + " had left the place they wait in: back at its door")
                        EndIf
                        ; (Who was in there first is only known when the player is still outside as they get in.)
                        If !isGuide
                            ; (nobody they went in ahead of)
                        ElseIf IntelEngine_Speech.InRoomOf(target, waitsAt) && !IntelEngine_Speech.InRoomOf(player, waitsAt)
                            StorageUtil.SetIntValue(target, "Intel_LingerGuide", 1)
                        Else
                            StorageUtil.SetIntValue(target, "Intel_LingerGuide", 2)
                        EndIf
                    EndIf
                    ; Check if player arrived at the destination
                    Bool playerArrived = false
                    If !waitsForPlayer
                        ; (a short hold only, and no greeting)
                    ElseIf isGuide && waitsAt != None
                        ; (Anywhere in that room: a hall is wide.)
                        playerArrived = IntelEngine_Speech.InRoomOf(player, waitsAt) && IntelEngine_Speech.InRoomOf(target, waitsAt)
                    ElseIf target.Is3DLoaded() && player.Is3DLoaded()
                        playerArrived = target.GetDistance(player) <= Core.ARRIVAL_DISTANCE * 2.0
                    ElseIf target.GetParentCell() == player.GetParentCell()
                        Cell pCell = player.GetParentCell()
                        If pCell != None && pCell.IsInterior()
                            playerArrived = true
                        EndIf
                    EndIf

                    If playerArrived
                        OnPlayerArrivedAtEscortTarget(target)
                    EndIf
                EndIf
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

Bool Function HasLingeringTargets()
    Return StorageUtil.FormListCount(self, "Intel_LingeringTargets") > 0
EndFunction

; =============================================================================
; FETCH NPC API
; =============================================================================

Bool Function FetchNPC(Actor akAgent, String targetName, String failReason = "none", String taskOrigin = "SkyrimNet dialogue action")
    {
    Send an NPC to find another NPC and bring them back to the player.

    Parameters:
        akAgent - The NPC doing the fetching
        targetName - Name of NPC to fetch (fuzzy matched)
        failReason - "none" if target comes willingly, otherwise the refusal reason

    Returns:
        true if fetch task started successfully
    }

    ; Carriage drivers are never sent on errands, nor anyone a quest of the game holds right now (told why: see
    ; Core.RefusesTask).
    If Core.RefusesTask(akAgent, "FetchNPC")
        Return false
    EndIf

    ; Validate agent
    If akAgent == None
        Core.DebugMsg("FetchNPC: None agent")
        Return false
    EndIf

    If akAgent.IsDead() || akAgent.IsInCombat()
        Core.DebugMsg("FetchNPC: Agent dead or in combat")
        Return false
    EndIf

    Float before = StorageUtil.GetFloatValue(akAgent, "Intel_TaskAllocatedAt", -1.0)   ; (TakesOver)
    ; Duplicate action guard
    Bool playerOrder = taskOrigin == "SkyrimNet dialogue action"
    If Core.ColumnInProgress && Core.WalkerChangingOrder(akAgent, playerOrder)
        Return false
    EndIf
    If Core.IsDuplicateTask(akAgent, "fetch_npc", targetName)
        Return false
    EndIf
    ; 4.4: part of an order they already have (Core.ComesOfOrder)
    If Core.ComesOfOrder(akAgent, None, targetName, "", taskOrigin)
        Return false
    EndIf

    ; MCM task confirmation prompt
    Int confirmResult = Core.ShowTaskConfirmationForAction(akAgent, akAgent.GetDisplayName() + " wants to go fetch " + targetName + ".", "FetchPerson", taskOrigin)
    If confirmResult == 1
        Core.ToldNotNow(akAgent, "fetch " + targetName)
        Return false
    ElseIf confirmResult == 2
        Return false
    EndIf

    ; (The departure event and the override of the agent's current task come further down, once the task
    ; is known to be possible.)

    ; Cooldown — prevents narration-triggered re-selection loops.
    ; After a fetch completes, the completion narration can trigger a dialogue
    ; evaluation that re-selects FetchPerson before the NPC has time to rest.
    Float cooldown = StorageUtil.GetFloatValue(akAgent, "Intel_TaskCooldown")
    If cooldown > 0.0 && cooldown <= Utility.GetCurrentRealTime() && (Utility.GetCurrentRealTime() - cooldown) < 15.0
        Core.DebugMsg("FetchNPC: " + akAgent.GetDisplayName() + " on cooldown")
        Return false
    EndIf

    ; Find the target NPC using DLL fuzzy search
    Actor targetNPC = IntelEngine.FindNPCByNameNear(targetName, akAgent)
    If targetNPC == None
        ; NPC not found - describe the situation, let NPC decide their response
        TellNobody(akAgent, targetName)
        Return false
    EndIf

    ; Check if target is valid
    If targetNPC.IsDead()
        Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " was asked to find " + targetNPC.GetDisplayName() + ", who is dead.")
        Return false
    EndIf

    If targetNPC.IsDisabled()
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " could not find " + targetNPC.GetDisplayName() + ".")
        Return false
    EndIf

    If targetNPC == akAgent
        Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " was asked to fetch themselves.")
        Return false
    EndIf

    If targetNPC == Game.GetPlayer()
        Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " was asked to fetch " + Game.GetPlayer().GetDisplayName() + ", who is already right here.")
        Return false
    EndIf

    ; Don't interrupt if the target is actively doing their own task
    Int existingSlot = Core.FindSlotByAgent(targetNPC)
    ; (B3: waiting at their meeting without a task slot is a task of their own too.)
    If existingSlot >= 0 || Core.WaitsWithoutSlot(targetNPC)
        Core.DebugMsg("FetchNPC: " + targetNPC.GetDisplayName() + " is busy in slot " + existingSlot + " - cannot fetch")
        Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " tried to fetch " + targetNPC.GetDisplayName() + " but they are busy with another task.")
        Return false
    EndIf

    ; A carriage driver is not walked away from the cart: the return package pulls them off it like a task
    ; of their own would, and the carriage service is broken from then on (see Core.IsUnsuitableTaskAgent).
    If Core.IsCarriageDriver(targetNPC)
        Core.DebugMsg("FetchNPC: " + targetNPC.GetDisplayName() + " is a carriage driver - not fetched")
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " was asked to fetch " + targetNPC.GetDisplayName() + ", who cannot leave the carriage.")
        Return false
    EndIf
    ; Nor somebody a quest of the game is moving right now (its scene, or its own package): brought away, that quest
    ; stalls. (Someone IntelEngine's journal points at may still be fetched.)
    If IntelEngine_Speech.QuestMovesNow(targetNPC)
        Core.DebugMsg("FetchNPC: " + targetNPC.GetDisplayName() + " is held by a quest of the game right now - not fetched")
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " was asked to fetch " + targetNPC.GetDisplayName() + ", who is caught up in something that cannot be left right now.")
        Return false
    EndIf

    ; A slot has to be there: a free one, or the one this agent's current task gives up.
    If Core.FindFreeAgentSlot() < 0 && Core.FindSlotByAgent(akAgent) < 0
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " cannot take on this task right now.")
        Return false
    EndIf

    ; Only now, with everything checked that can make the task impossible, is the departure announced and
    ; the task the agent already has called off. Both used to come right after the confirmation: an unknown
    ; name, a dead or busy target or the cooldown cancelled the running task, announced "left to fetch ..."
    ; and then did nothing.
    Int slot = TakesOver(akAgent, before, playerOrder)
    If slot < 0
        Return false
    EndIf
    ; Register event AFTER confirmation (not in YAML — prevents event on deny silent)
    ; (H35: it said "left to fetch X" while they still stood beside the player. With "some time passes" after it,
    ; asked to speak a minute later, they reported having found X: replayed, 5 answers of 8. See ROADMAP H35.)
    SkyrimNetApi.RegisterEvent("intel_task_event", akAgent.GetDisplayName() + " is setting off to fetch " + targetName + " and has not reached " + targetName + " yet (task in progress)", akAgent, None)

    ; Also cancel any pending schedule for the target
    If Core.Schedule
        Int schedSlot = Core.Schedule.FindScheduleSlotByAgent(targetNPC)
        If schedSlot >= 0
            Core.DebugMsg("FetchNPC: " + targetNPC.GetDisplayName() + " has scheduled task - cancelling")
            Core.Schedule.ClearScheduleSlot(schedSlot)
        EndIf
    EndIf

    ; Anti-trespass: unlock target NPC's home door so agent can enter
    Core.UnlockHomeForTask(akAgent, targetNPC)

    ; Destination is always the target actor directly
    ObjectReference destMarker = targetNPC

    ; Walk when player can see them, jog when off-screen. Decided here so that the slot records the speed
    ; that is really applied: it said "jog" for an agent who walked, and stuck recovery and a speed change
    ; then worked on the wrong package (a second travel override on top of the first).
    Int speed = 1
    If akAgent.GetParentCell() == Game.GetPlayer().GetParentCell()
        speed = 0
    EndIf

    ; Allocate slot (defaults to state 1)
    Float began = OpenTaskSlot(slot, akAgent, "fetch_npc", targetNPC.GetDisplayName(), speed, taskOrigin)

    ; Store fetch-specific data
    StorageUtil.SetFormValue(akAgent, "Intel_TargetNPC", targetNPC)
    StorageUtil.SetFormValue(akAgent, "Intel_DestMarker", destMarker)
    ; Derive shouldFail from failReason (merged parameter)
    Int shouldFail = 0
    If !IntelEngine.IsNoneWord(failReason)   ; "none" in any language in force (it came back as "net", and was a reason)
        shouldFail = 1
    EndIf
    StorageUtil.SetIntValue(akAgent, "Intel_ShouldFail", shouldFail)
    If shouldFail == 1
        StorageUtil.SetStringValue(akAgent, "Intel_FailReason", failReason)
    EndIf

    ; Assign target to target alias
    ReferenceAlias targetAlias = Core.GetTargetAlias(slot)
    If targetAlias
        targetAlias.ForceRefTo(targetNPC)
    EndIf

    ; Asked in conversation: let them finish the sentence before they turn and go.
    If !WaitToSetOff(slot, akAgent, "fetch_npc", targetNPC, began)
        Return true
    EndIf

    ; Stop following if agent is follower. Only now, after the wait: done before it, a follower stood
    ; there for the length of the sentence with every package taken away.
    ; Then the walk — agent pathfinds toward the target naturally.
    ; Works same-cell (player sees them walk) and cross-cell (engine AI handles it).
    ; Teleport is only a last-resort fallback via stuck recovery / game-time timeout.
    If !Core.LeavesForTask(slot, akAgent, began) || !Core.SetsOut(slot, akAgent, began, destMarker, speed)
        Return true      ; (called off meanwhile)
    EndIf

    Core.DebugMsg("FetchNPC: Pathfinding to " + targetNPC.GetDisplayName())
    Core.NotifyPlayer(akAgent.GetDisplayName() + " went to find " + targetNPC.GetDisplayName())

    ; Initialize stuck tracking + departure detection + off-screen tracking
    Core.InitializeStuckTrackingForSlot(slot, akAgent)
    Core.InitializeDepartureTracking(slot, akAgent)
    Core.InitOffScreenTracking(slot, akAgent, targetNPC)

    ; Set distance-based deadline (round trip: go to target + return to player)
    SetDistanceBasedDeadline(slot, akAgent, targetNPC, true)

    ; Fast-path proximity arrival at the target NPC (C++ ticks every 150ms).
    ; Default 200u actor threshold for face-to-face detection.
    IntelEngine.ArmProximityArrival(slot, akAgent as ObjectReference, targetNPC as ObjectReference, Self, "IntelEngine_NPCTasks", "OnProximityArrived")

    ; Start monitoring
    SetOffDone(akAgent)

    Return true
EndFunction

; =============================================================================
; DELIVER MESSAGE API
; =============================================================================

Bool Function DeliverMessage(Actor akAgent, String targetName, String msgContent, String meetLocation = "none", String meetTime = "none", String taskOrigin = "SkyrimNet dialogue action", String question = "none")
    {
    Send an NPC to deliver a message to another NPC.
    If meetLocation and meetTime are provided, the recipient will be
    scheduled to travel to that location at that time after receiving the message.

    Parameters:
        akAgent - The messenger
        targetName - Who to deliver message to (fuzzy matched)
        msgContent - The message to deliver
        meetLocation - Where the recipient should go (or "none")
        meetTime - When the recipient should go (or "none")

    Returns:
        true if delivery task started
    }

    ; 4.3: asked for in conversation, so it is from whoever spoke to them just now. The model may start an errand after
    ; somebody else's line all the same: then no sender is on record, and none is named to the one it is for.
    Actor sender = None
    If Core.PlayerJustSpokeNear(akAgent)
        sender = Game.GetPlayer()
    EndIf
    Return DeliverMessageFrom(akAgent, targetName, msgContent, meetLocation, meetTime, taskOrigin, question, sender, "", None)
EndFunction

Bool Function DeliverMessageFrom(Actor akAgent, String targetName, String msgContent, String meetLocation, String meetTime, String taskOrigin, String question, Actor akSender, String senderName, Actor akRecipient)
    Return CarryRequest(akAgent, targetName, msgContent, meetLocation, meetTime, taskOrigin, question, akSender, senderName, akRecipient, 0, 0)
EndFunction

Bool Function CarryRequest(Actor akAgent, String targetName, String msgContent, String meetLocation, String meetTime, String taskOrigin, String question, Actor akSender, String senderName, Actor akRecipient, Int tradeOffer, Int terms)
    {DeliverMessage for a message somebody sent (akSender, or only their name, or neither: nobody on record), and for
    somebody who was settled on before (akRecipient; None: whoever targetName means here and now).}

    ; Carriage drivers are never sent on errands, nor anyone a quest of the game holds right now (told why: see
    ; Core.RefusesTask).
    If Core.RefusesTask(akAgent, "DeliverMessage")
        Return false
    EndIf

    ; Validate
    If akAgent == None || akAgent.IsDead() || akAgent.IsInCombat()
        Return false
    EndIf

    ; One arranged for later got its number then: that is the day its words are from. (4.4: read here. The question further down
    ; uses the mark up that says so, Core.ShowTaskConfirmationForAction: the number was never found, and "tomorrow" in a message
    ; arranged two days ago was the day after today.)
    Int errand = 0
    If StorageUtil.GetIntValue(akAgent, "Intel_ScheduledExecution") == 1
        errand = StorageUtil.GetIntValue(akAgent, "Intel_ScheduledTicket")
    EndIf

    ; A4 (GitHub #72): a question whose answer is to be brought back. Only asked: the question is the message.
    Bool asks = question != "" && !IntelEngine.IsNoneWord(question)
    If asks && (msgContent == "" || IntelEngine.IsNoneWord(msgContent))
        msgContent = question
    EndIf
    If msgContent == "" || IntelEngine.IsNoneWord(msgContent)
        Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " was asked to deliver a message but no message was provided.")
        Return false
    EndIf

    ; Cooldown — prevents narration-triggered re-selection loops
    Float cooldown = StorageUtil.GetFloatValue(akAgent, "Intel_TaskCooldown")
    If cooldown > 0.0 && cooldown <= Utility.GetCurrentRealTime() && (Utility.GetCurrentRealTime() - cooldown) < 15.0
        Core.DebugMsg("DeliverMessage: " + akAgent.GetDisplayName() + " on cooldown")
        Return false
    EndIf

    ; Whom it is for, before anybody is asked anything: "the jarl" is a person from here on, in the prompt, in what is
    ; told of the errand and for the guard against the same errand twice (which went by the words said, and never knew
    ; "the jarl" again).
    Actor targetNPC = MessageFor(akAgent, targetName, akSender, akRecipient)
    If targetNPC == None
        Return false
    EndIf
    targetName = targetNPC.GetDisplayName()

    If targetNPC.IsDead()
        Core.NotifyPlayer(akAgent.GetDisplayName() + " cannot deliver a message to " + targetNPC.GetDisplayName() + ", who is dead.")
        Return false
    EndIf

    If targetNPC.IsDisabled()
        Core.NotifyPlayer(akAgent.GetDisplayName() + " could not find " + targetNPC.GetDisplayName() + " to deliver the message.")
        Return false
    EndIf

    If targetNPC == akAgent
        Core.NotifyPlayer(akAgent.GetDisplayName() + " cannot deliver a message to themselves.")
        Return false
    EndIf

    If targetNPC == Game.GetPlayer()
        Core.NotifyPlayer(Game.GetPlayer().GetDisplayName() + " is already right here; no delivery task started.")
        Return false
    EndIf

    Float before = StorageUtil.GetFloatValue(akAgent, "Intel_TaskAllocatedAt", -1.0)   ; (TakesOver)
    ; Duplicate action guard
    Bool playerOrder = taskOrigin == "SkyrimNet dialogue action"
    If Core.ColumnInProgress && Core.WalkerChangingOrder(akAgent, playerOrder)
        Return false
    EndIf
    If Core.IsDuplicateTask(akAgent, "deliver_message", targetName)
        Return false
    EndIf
    ; 4.4: part of an order they already have (Core.ComesOfOrder)
    If Core.ComesOfOrder(akAgent, targetNPC, targetName, msgContent, taskOrigin)
        Return false
    EndIf

    ; MCM task confirmation prompt
    Int confirmResult = Core.ShowTaskConfirmationForAction(akAgent, akAgent.GetDisplayName() + " wants to deliver a message to " + targetName + ".", "DeliverMessage", taskOrigin)
    If confirmResult == 1
        Core.ToldNotNow(akAgent, "take a message to " + targetName)
        Return false
    ElseIf confirmResult == 2
        Return false
    EndIf

    ; A slot has to be there: a free one, or the one this agent's current task gives up. Checked before
    ; that task is called off: with no slot to be had it was cancelled for nothing.
    If Core.FindFreeAgentSlot() < 0 && Core.FindSlotByAgent(akAgent) < 0
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " cannot take on this task right now.")
        Return false
    EndIf

    ; Only replace an existing task once the requested recipient is valid.
    Int slot = TakesOver(akAgent, before, playerOrder)
    If slot < 0
        Return false
    EndIf

    ; Anti-trespass: unlock target NPC's home door so agent can enter
    Core.UnlockHomeForTask(akAgent, targetNPC)

    ; Destination is always the target actor directly.
    ; Skyrim's AI pathfinding handles cross-cell Actor targets natively.
    ObjectReference destMarker = targetNPC

    ; Walk when player can see them, jog when off-screen. Decided here so that the slot records the speed
    ; that is really applied (see FetchNPC).
    Int speed = 1
    If akAgent.GetParentCell() == Game.GetPlayer().GetParentCell()
        speed = 0
    EndIf

    ; Allocate
    Float began = OpenTaskSlot(slot, akAgent, "deliver_message", targetNPC.GetDisplayName(), speed, taskOrigin)
    If taskOrigin == "Invitation"
        IntelEngine_Invite.Underway(akAgent, began)
    EndIf
    SkyrimNetApi.RegisterEvent("intel_task_event", akAgent.GetDisplayName() + " is setting off to deliver a message to " + targetName + " and has not reached " + targetName + " yet (task in progress)", akAgent, None)

    ; Store message data
    StorageUtil.SetFormValue(akAgent, "Intel_TargetNPC", targetNPC)
    StorageUtil.SetFormValue(akAgent, "Intel_DestMarker", destMarker)
    StorageUtil.SetStringValue(akAgent, "Intel_Message", msgContent)
    ; 4.3: the errand's number (its message is handed over once, OnArrivedToDeliver) and who sent it. A question is
    ; always the player's: they are who it is answered to.
    If errand == 0
        errand = IntelEngine_Speech.NewMessageErrand()
    EndIf
    StorageUtil.SetIntValue(akAgent, "Intel_MessageTicket", errand)
    If tradeOffer > 0
        StorageUtil.SetIntValue(akAgent, "Intel_TradeOffer", tradeOffer)
        StorageUtil.SetIntValue(akAgent, "Intel_TradeTerms", terms)
        StorageUtil.SetIntValue(akAgent, "Intel_TradeWait", 0)
    EndIf
    If asks
        akSender = Game.GetPlayer()
    EndIf
    If akSender != None
        StorageUtil.SetFormValue(akAgent, "Intel_MessageFrom", akSender)
        senderName = akSender.GetDisplayName()
    Else
        StorageUtil.UnsetFormValue(akAgent, "Intel_MessageFrom")
    EndIf
    StorageUtil.SetStringValue(akAgent, "Intel_MessageFromName", senderName)
    ; A4: the question and its answer of an earlier errand never carry over.
    StorageUtil.UnsetStringValue(akAgent, "Intel_MessageAnswer")
    StorageUtil.UnsetIntValue(akAgent, "Intel_AnswerStamp")
    If asks
        StorageUtil.SetStringValue(akAgent, "Intel_MessageQuestion", question)
    Else
        StorageUtil.UnsetStringValue(akAgent, "Intel_MessageQuestion")
    EndIf

    ; Store meeting request data (if the message asks target to meet somewhere)
    StorageUtil.SetStringValue(akAgent, "Intel_DeliveryMeetLocation", meetLocation)
    StorageUtil.SetStringValue(akAgent, "Intel_DeliveryMeetTime", meetTime)

    ; Assign target alias
    ReferenceAlias targetAlias = Core.GetTargetAlias(slot)
    If targetAlias
        targetAlias.ForceRefTo(targetNPC)
    EndIf

    ; Asked in conversation: let them finish the sentence before they turn and go.
    If !WaitToSetOff(slot, akAgent, "deliver_message", targetNPC, began)
        Return true
    EndIf

    ; Stop following. Only now, after the wait (see FetchNPC).
    If !Core.LeavesForTask(slot, akAgent, began) || !Core.SetsOut(slot, akAgent, began, destMarker, speed)
        Return true
    EndIf

    Core.DebugMsg("DeliverMessage: Pathfinding to " + targetNPC.GetDisplayName())
    If taskOrigin != "Invitation"
        Core.NotifyPlayer(akAgent.GetDisplayName() + " went to deliver a message to " + targetNPC.GetDisplayName())
    EndIf

    ; Initialize stuck tracking + departure detection + off-screen tracking
    Core.InitializeStuckTrackingForSlot(slot, akAgent)
    Core.InitializeDepartureTracking(slot, akAgent)
    Core.InitOffScreenTracking(slot, akAgent, targetNPC)

    ; Set distance-based deadline. Round trip if report-back is enabled, one-way otherwise.
    Bool isRoundTrip = tradeOffer > 0 || StorageUtil.GetIntValue(Game.GetPlayer(), "Intel_DeliveryReportBack") == 1
    SetDistanceBasedDeadline(slot, akAgent, targetNPC, isRoundTrip)

    ; Fast-path proximity arrival at the message recipient.
    IntelEngine.ArmProximityArrival(slot, akAgent as ObjectReference, targetNPC as ObjectReference, Self, "IntelEngine_NPCTasks", "OnProximityArrived")

    SetOffDone(akAgent)

    Return true
EndFunction

; =============================================================================
; SEARCH FOR ACTOR API
; =============================================================================

String Function GuideOrigin(String origin)
    If origin == "SkyrimNet dialogue action"
        Return "Guide request"
    EndIf
    Return origin
EndFunction

Bool Function LeadTheWay(Actor akAgent, String place, Int speed = 0, String taskOrigin = "SkyrimNet dialogue action")
    {With four values, as ever: SkyrimNet does not run a call whose number of values is not the function's, and somebody who
    once edited this action on its page has a file of their own that calls this one.}
    Return LeadWhereAsked(akAgent, place, speed, taskOrigin, 1)
EndFunction

Bool Function LeadWhereAsked(Actor akAgent, String place, Int speed = 0, String taskOrigin = "SkyrimNet dialogue action", Int asked = 1)
    {A3 (GitHub #73): lead the player to a place, the two of them together ("take me to the Bannered Mare"). The walk
    of SearchForActor with the place's marker for its goal (Intel_LeadPlace): it waits when the player falls behind
    and gives up after the same hours. The setting "Search for someone" governs it too (asking, followers).}
    Float[] tripStart = new Float[1]
    Return CheckPlaceLead(akAgent, place, speed, taskOrigin, asked, tripStart, false)
EndFunction

Bool Function LeadFor(Actor akAgent, String place, Int speed, String taskOrigin, Int asked, Float[] led)
    {LeadWhereAsked for a caller who has others come along: led (one long) gets the stamp of this very lead.
    asked: 0 for an idea of their own. That one leaves a stay the player asked of them open; they go back to it afterwards.}
    ; BeginJourney passes a receipt after checking the request. Keep older callers
    ; without a receipt on the same path as a standalone lead request.
    If !led
        Return LeadWhereAsked(akAgent, place, speed, taskOrigin, asked)
    EndIf
    Return CheckPlaceLead(akAgent, place, speed, taskOrigin, asked, led, true)
EndFunction

Bool Function CheckPlaceLead(Actor akAgent, String place, Int speed, String taskOrigin, Int asked, Float[] led, Bool ideaChecked)
    If akAgent == None || place == "" || IntelEngine.IsNoneWord(place)
        Return false
    EndIf
    ; The output array must always be typed. Its presence does not mean the player gave an order.
    If asked == 0 && !ideaChecked && taskOrigin == "SkyrimNet dialogue action" && Travel.StaysTalk(akAgent, place)
        Return false
    EndIf
    If Core.RefusesTask(akAgent, "SearchForActor")
        Return false
    EndIf
    If akAgent.IsDead() || akAgent.IsInCombat()
        Core.DebugMsg("LeadTheWay: agent dead or in combat")
        Return false
    EndIf
    Float before = StorageUtil.GetFloatValue(akAgent, "Intel_TaskAllocatedAt", -1.0)   ; (TakesOver)
    Bool playerOrder = taskOrigin == "SkyrimNet dialogue action" && asked != 0
    If Core.ColumnInProgress && Core.WalkerChangingOrder(akAgent, playerOrder)
        Return false
    EndIf
    If Core.IsDuplicateTask(akAgent, "search_for_actor", place)
        ; (On this very lead by an idea of their own, and now the player asks for it: it goes on as it is, and ends a stay as any order does.)
        If asked != 0 && StorageUtil.GetIntValue(akAgent, "Intel_LeadPlace") == 1 && StorageUtil.GetStringValue(akAgent, "Intel_Target") == place \
            && Core.HoldsTask(Core.FindSlotByAgent(akAgent), akAgent, before)
            IntelEngine_Stay.Replaced(akAgent)
        EndIf
        Return false
    EndIf
    ; Everything that can make it impossible is checked before the player is asked (as GoToLocation does).
    ObjectReference destMarker = Travel.ResolveDestination(akAgent, place)
    If destMarker == None
        Travel.TellNoWay(akAgent, place, taskOrigin == "Director", "lead the way to")
        Return false
    EndIf
    Int homeCellId = IntelEngine.GetLastResolvedHomeCellId()   ; read at once: the next lookup replaces it
    If Core.FindFreeAgentSlot() < 0 && Core.FindSlotByAgent(akAgent) < 0
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " cannot take on this task right now.")
        Return false
    EndIf

    Int confirmResult = Core.ShowTaskConfirmationForAction(akAgent, akAgent.GetDisplayName() + " wants to lead you to " + place + ".", "SearchForActor", GuideOrigin(taskOrigin))
    If confirmResult == 1
        Core.ToldNotNow(akAgent, "lead the way to " + place)
        Return false
    ElseIf confirmResult == 2
        Return false
    EndIf

    Int slot = TakesOver(akAgent, before, playerOrder)
    If slot < 0
        Return false
    EndIf
    SkyrimNetApi.RegisterEvent("intel_task_event", akAgent.GetDisplayName() + " is leading the way to " + place, akAgent, None)

    Return StartPlaceLead(slot, akAgent, place, speed, taskOrigin, destMarker, homeCellId, confirmResult, led, asked != 0)
EndFunction

Int Function TakesOver(Actor akAgent, Float before, Bool playerOrder = false)
    {4.4. The slot for an errand that has been allowed, with what they were on (before: its stamp, read ahead of the player's window)
    called off for it. -1: nothing begins. An order given while the window was open is the later one and stays as it is.}
    Int slot = -1
    If Core.ColumnInProgress && Core.Travel.WalkingTogether(akAgent)
        ; Nobody leaves the travelling party until the errand has a place.
        slot = Core.ClaimFreeAgentSlot()
        If slot < 0
            Core.ReportWalkerBusy(akAgent, playerOrder)
            Return -1
        EndIf
    EndIf
    If !Core.OverrideForTrip(akAgent, before, false, -1.0, true)
        If slot >= 0
            Core.ReleaseSlotClaim(slot)
            Core.ReportWalkerBusy(akAgent, playerOrder)
        EndIf
        Core.DebugMsg(akAgent.GetDisplayName() + " still has a prior task or received another order during confirmation")
        Return -1
    EndIf
    If slot < 0
        slot = Core.ClaimFreeAgentSlot()
    EndIf
    If slot < 0
        Core.UndoLateStart(akAgent)
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " cannot take on this task right now.")
        Return -1
    EndIf
    If Core.FindSlotByAgent(akAgent) >= 0
        Core.ReleaseSlotClaim(slot)      ; (begun as the slot was picked)
        Return -1
    EndIf
    Return slot
EndFunction

; Player AI pathing has a lower top speed than a running travel package.
; Start an opted-in trip at a shared walking pace. The player's path can
; accelerate to close a gap. Later explicit pace requests still take priority.
Int Function PairedPace(Int requested, Int confirmation)
    If confirmation == 3
        Return 0
    EndIf
    Return requested
EndFunction

; Both entry points have already obtained consent and reserved a slot.
Bool Function BeginPlaceLead(Int slot, Actor akAgent, String place, Int speed, String taskOrigin, ObjectReference destMarker, Int homeCellId, Int confirmResult)
    ; This entry point does not need the stamp. The VM requires a typed array for the output parameter.
    Float[] tripStart = new Float[1]
    Return StartPlaceLead(slot, akAgent, place, speed, taskOrigin, destMarker, homeCellId, confirmResult, tripStart, true)     ; (an outing the two agreed on)
EndFunction

Bool Function StartPlaceLead(Int slot, Actor akAgent, String place, Int speed, String taskOrigin, ObjectReference destMarker, Int homeCellId, Int confirmResult, Float[] led, Bool ordered)
    speed = PairedPace(speed, confirmResult)
    Float began = OpenTaskSlot(slot, akAgent, "search_for_actor", place, speed, taskOrigin)
    If led
        led[0] = began
    EndIf
    Core.SetSlotDeadline(slot, Utility.GetCurrentGameTime() + SEARCH_MAX_HOURS / 24.0)
    StorageUtil.UnsetFormValue(akAgent, "Intel_TargetNPC")
    StorageUtil.SetFormValue(akAgent, "Intel_DestMarker", destMarker)
    StorageUtil.SetIntValue(akAgent, "Intel_LeadPlace", 1)
    StorageUtil.UnsetFloatValue(akAgent, "Intel_LeadDoorSince")
    If ordered && Core.HoldsTask(slot, akAgent, began)
        IntelEngine_Stay.Replaced(akAgent)      ; (asked to stay somewhere until called for: now they were. Not by a lead of their own idea)
    EndIf
    LeadBegins(akAgent)
    ; Someone's home: its door opens for the two of them while the lead lasts, if one of them has a right to it
    ; (IntelEngine_Doors). Else they lead to the door, and say how it is.
    If homeCellId != 0 && IntelEngine_Doors.OpenFor(homeCellId, akAgent, Game.GetPlayer()) == 2
        StorageUtil.SetIntValue(akAgent, "Intel_UnlockedHomeCellId", homeCellId)
    ElseIf homeCellId != 0
        StorageUtil.SetIntValue(akAgent, "Intel_LeadHome", homeCellId)      ; asked once more when they are there (ArrivedOnLead)
    EndIf

    If !WaitToSetOff(slot, akAgent, "search_for_actor", None, began)
        Return true
    EndIf

    If !Core.LeavesForTask(slot, akAgent, began) || !Core.SetsOut(slot, akAgent, began, destMarker, speed)
        Return true
    EndIf

    If confirmResult == 3
        IntelEngine_API.GuideFollowBegin(akAgent, slot)
    EndIf
    Core.NotifyPlayer(akAgent.GetDisplayName() + " is leading the way to " + place)

    Core.InitializeStuckTrackingForSlot(slot, akAgent)
    Core.InitializeDepartureTracking(slot, akAgent)
    Core.InitOffScreenTracking(slot, akAgent, destMarker)

    IntelEngine.ArmProximityArrival(slot, akAgent as ObjectReference, destMarker, Self, "IntelEngine_NPCTasks", "OnProximityArrived")

    SetOffDone(akAgent)
    Return true
EndFunction

Bool Function SearchForActor(Actor akAgent, String targetName, Int speed = 0, String taskOrigin = "SkyrimNet dialogue action")
    {
    Search for a target NPC together.

    The agent walks toward the target NPC. If someone following falls behind,
    the agent pauses and waits. On arrival, task completes.

    Parameters:
        akAgent - The NPC helping search
        targetName - Name of NPC to search for (fuzzy matched)
        speed - Travel speed: 0=walk, 1=jog, 2=run

    Returns:
        true if search task started successfully
    }

    ; Carriage drivers are never sent on errands, nor anyone a quest of the game holds right now (told why: see
    ; Core.RefusesTask).
    If Core.RefusesTask(akAgent, "SearchForActor")
        Return false
    EndIf

    ; Validate agent
    If akAgent == None
        Core.DebugMsg("SearchForActor: None agent")
        Return false
    EndIf

    If akAgent.IsDead() || akAgent.IsInCombat()
        Core.DebugMsg("SearchForActor: Agent dead or in combat")
        Return false
    EndIf

    Float before = StorageUtil.GetFloatValue(akAgent, "Intel_TaskAllocatedAt", -1.0)   ; (TakesOver)
    ; Duplicate action guard
    Bool playerOrder = taskOrigin == "SkyrimNet dialogue action"
    If Core.ColumnInProgress && Core.WalkerChangingOrder(akAgent, playerOrder)
        Return false
    EndIf
    If Core.IsDuplicateTask(akAgent, "search_for_actor", targetName)
        Return false
    EndIf
    ; 4.4: part of an order they already have (Core.ComesOfOrder)
    If Core.ComesOfOrder(akAgent, None, targetName, "", taskOrigin)
        Return false
    EndIf

    ; MCM task confirmation prompt
    Int confirmResult = Core.ShowTaskConfirmationForAction(akAgent, akAgent.GetDisplayName() + " wants to help search for " + targetName + ".", "SearchForActor", GuideOrigin(taskOrigin))
    If confirmResult == 1
        Core.ToldNotNow(akAgent, "help search for " + targetName)
        Return false
    ElseIf confirmResult == 2
        Return false
    EndIf

    ; (The event and the override of the agent's current task come further down, once the task is known to
    ; be possible: see FetchNPC.)

    ; Cooldown — prevents narration-triggered re-selection loops
    Float cooldown = StorageUtil.GetFloatValue(akAgent, "Intel_TaskCooldown")
    If cooldown > 0.0 && cooldown <= Utility.GetCurrentRealTime() && (Utility.GetCurrentRealTime() - cooldown) < 15.0
        Core.DebugMsg("SearchForActor: " + akAgent.GetDisplayName() + " on cooldown")
        Return false
    EndIf

    ; Find the target NPC
    Actor targetNPC = IntelEngine.FindNPCByNameNear(targetName, akAgent)
    If targetNPC == None
        TellNobody(akAgent, targetName)
        Return false
    EndIf

    If targetNPC.IsDead()
        Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " was asked to help find " + targetNPC.GetDisplayName() + ", who is dead.")
        Return false
    EndIf

    If targetNPC.IsDisabled()
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " could not find " + targetNPC.GetDisplayName() + ".")
        Return false
    EndIf

    If targetNPC == akAgent
        Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " was asked to help find themselves.")
        Return false
    EndIf

    If targetNPC == Game.GetPlayer()
        Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " was asked to help find " + Game.GetPlayer().GetDisplayName() + ", who is already right here.")
        Return false
    EndIf

    ; A slot has to be there: a free one, or the one this agent's current task gives up.
    If Core.FindFreeAgentSlot() < 0 && Core.FindSlotByAgent(akAgent) < 0
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " cannot take on this task right now.")
        Return false
    EndIf

    Int slot = TakesOver(akAgent, before, playerOrder)
    If slot < 0
        Return false
    EndIf
    ; Register event AFTER confirmation (not in YAML — prevents event on deny silent)
    SkyrimNetApi.RegisterEvent("intel_task_event", akAgent.GetDisplayName() + " is searching for " + targetName, akAgent, None)

    ; Anti-trespass: unlock target NPC's home door so agent can enter
    Core.UnlockHomeForTask(akAgent, targetNPC)

    ; Destination is always the target actor directly.
    ; Skyrim's AI pathfinding handles cross-cell Actor targets natively.
    ObjectReference destMarker = targetNPC

    ; Allocate slot
    speed = PairedPace(speed, confirmResult)
    Float began = OpenTaskSlot(slot, akAgent, "search_for_actor", targetNPC.GetDisplayName(), speed, taskOrigin)
    StorageUtil.UnsetIntValue(akAgent, "Intel_LeadPlace")

    ; A search had no time limit at all (the distance-based deadline is not used: the pace is the
    ; player's). This one is only the last resort for a search that nothing else brings to an end.
    Core.SetSlotDeadline(slot, Utility.GetCurrentGameTime() + SEARCH_MAX_HOURS / 24.0)

    ; Store search-specific data
    StorageUtil.SetFormValue(akAgent, "Intel_TargetNPC", targetNPC)
    StorageUtil.SetFormValue(akAgent, "Intel_DestMarker", destMarker)
    If Core.HoldsTask(slot, akAgent, began)
        IntelEngine_Stay.Replaced(akAgent)      ; (as in StartPlaceLead. A search does not say whose idea it was: it counts as asked for)
    EndIf
    LeadBegins(akAgent)

    ; Assign target alias
    ReferenceAlias targetAlias = Core.GetTargetAlias(slot)
    If targetAlias
        targetAlias.ForceRefTo(targetNPC)
    EndIf

    ; Asked in conversation: let them finish the sentence before they turn and go.
    If !WaitToSetOff(slot, akAgent, "search_for_actor", targetNPC, began)
        Return true
    EndIf

    ; Stop following if agent is follower. Only now, after the wait (see FetchNPC).
    If !Core.LeavesForTask(slot, akAgent, began) || !Core.SetsOut(slot, akAgent, began, destMarker, speed)
        Return true
    EndIf

    If confirmResult == 3
        IntelEngine_API.GuideFollowBegin(akAgent, slot)
    EndIf
    Core.NotifyPlayer(akAgent.GetDisplayName() + " is going to search for " + targetNPC.GetDisplayName())

    ; Initialize stuck tracking + departure detection + off-screen tracking
    Core.InitializeStuckTrackingForSlot(slot, akAgent)
    Core.InitializeDepartureTracking(slot, akAgent)
    Core.InitOffScreenTracking(slot, akAgent, targetNPC)

    ; Fast-path proximity arrival at the search target.
    IntelEngine.ArmProximityArrival(slot, akAgent as ObjectReference, targetNPC as ObjectReference, Self, "IntelEngine_NPCTasks", "OnProximityArrived")

    ; Start monitoring
    SetOffDone(akAgent)

    Return true
EndFunction

; =============================================================================
; ESCORT TARGET — Walk target NPC to a destination
; =============================================================================

Bool Function EscortTarget(Actor akAgent, String targetName, String destination = "home", Int shouldWait = 0, String taskOrigin = "SkyrimNet dialogue action")
    {
    Send an NPC to escort another NPC to a destination.

    Parameters:
        akAgent - The NPC doing the escorting
        targetName - Name of NPC to escort (fuzzy matched)
        destination - Where to escort them ("home", or a location name like "Whiterun")
        shouldWait - 1 if the target should wait at destination for player arrival, 0 otherwise

    Returns:
        true if escort task started successfully
    }
    String[] words
    Float[] figures
    Form[] things
    Return Escorts(akAgent, targetName, destination, shouldWait, taskOrigin, None, words, figures, things)
EndFunction

Bool Function BringAndMeet(Actor akAgent, String people, String lookIn = "none", String destination = "none", String meetAt = "none", String meetTime = "none", Int theyWait = 0, String taskOrigin = "SkyrimNet dialogue action")
    {4.4. "Find Maren in Falk's Rest, then meet me with her at the docks"; "take these people to the mill, then meet me at the inn".
    An order of its own kind, neither a fetch nor a plain escort: IntelEngine_Meet.}
    Return IntelEngine_Meet.Order(akAgent, people, lookIn, destination, meetAt, meetTime, theyWait == 1, taskOrigin)
EndFunction

Bool Function Escorts(Actor akAgent, String targetName, String destination, Int shouldWait, String taskOrigin, Actor known, String[] words, Float[] figures, Form[] things)
    {EscortTarget, and the way there of an order that goes on after it. known: whom that order has found to be meant. words, figures,
    things: what it is about and what comes after (IntelEngine_Meet.Keep); none for a plain escort.}
    Bool onward = known != None
    ; Carriage drivers are never sent on errands, nor anyone a quest of the game holds right now (told why: see
    ; Core.RefusesTask).
    If Core.RefusesTask(akAgent, "EscortTarget")
        Return false
    EndIf

    ; Normalize destination
    If destination == ""
        destination = "home"
    EndIf
    String destLabel = destination

    ; Validate agent
    If akAgent == None
        Core.DebugMsg("EscortTarget: None agent")
        Return false
    EndIf

    If akAgent.IsDead() || akAgent.IsInCombat()
        Core.DebugMsg("EscortTarget: Agent dead or in combat")
        Return false
    EndIf

    ; "Take me to X": models pick EscortTarget with the player as target despite the action rules. The name
    ; lookup below never returns the player, so it grabbed an NPC whose name merely contains the player's
    ; (a summoned "Shadow <player name>" across the map) and walked off to it. Lead the player instead.
    Actor player = Game.GetPlayer()
    If targetName == player.GetDisplayName() || targetName == player.GetActorBase().GetName()
        Core.DebugMsg("EscortTarget: target is the player, leading them there (LeadTheWay)")
        Return LeadTheWay(akAgent, destination, 0, taskOrigin)
    EndIf

    Float before = StorageUtil.GetFloatValue(akAgent, "Intel_TaskAllocatedAt", -1.0)   ; (TakesOver)
    ; Duplicate action guard
    Bool playerOrder = taskOrigin == "SkyrimNet dialogue action"
    If Core.ColumnInProgress && Core.WalkerChangingOrder(akAgent, playerOrder)
        Return false
    EndIf
    If Core.IsDuplicateTask(akAgent, "escort_target", targetName)
        Return false
    EndIf

    ; MCM task confirmation prompt
    String asked = akAgent.GetDisplayName() + " wants to escort " + targetName + " to " + destLabel + "."
    If onward
        asked = words[0]
    EndIf
    Int confirmResult = Core.ShowTaskConfirmationForAction(akAgent, asked, "EscortTarget", taskOrigin)
    If confirmResult == 1
        Core.ToldNotNow(akAgent, "escort " + targetName)
        Return false
    ElseIf confirmResult == 2
        Return false
    EndIf

    ; (The departure event and the override of the agent's current task come further down, once the task
    ; is known to be possible: see FetchNPC.)

    ; Cooldown
    Float cooldown = StorageUtil.GetFloatValue(akAgent, "Intel_TaskCooldown")
    If cooldown > 0.0 && cooldown <= Utility.GetCurrentRealTime() && (Utility.GetCurrentRealTime() - cooldown) < 15.0
        Core.DebugMsg("EscortTarget: " + akAgent.GetDisplayName() + " on cooldown")
        Return false
    EndIf

    ; Find the target NPC using DLL fuzzy search
    Actor targetNPC = known
    If !onward
        targetNPC = IntelEngine.FindNPCByNameNear(targetName, akAgent)
    EndIf
    If targetNPC == None
        TellNobody(akAgent, targetName)
        Return false
    EndIf

    ; Check if target is valid
    If targetNPC.IsDead()
        Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " was asked to escort " + targetNPC.GetDisplayName() + " to " + destLabel + ", but they are dead.")
        Return false
    EndIf

    If targetNPC.IsDisabled()
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " could not find " + targetNPC.GetDisplayName() + ".")
        Return false
    EndIf

    If targetNPC == akAgent
        Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " was asked to escort themselves.")
        Return false
    EndIf

    If targetNPC == Game.GetPlayer()
        Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " was asked to escort " + Game.GetPlayer().GetDisplayName() + ".")
        Return false
    EndIf

    ; Cancel any existing task where the target is the AGENT — don't cancel if
    ; they're already doing their own task (e.g., escorting someone else).
    ; FindSlotByAgent checks if they're the primary actor in a slot.
    Int existingSlot = Core.FindSlotByAgent(targetNPC)
    ; (B3: waiting at their meeting without a task slot is a task of their own too.)
    If existingSlot >= 0 || Core.WaitsWithoutSlot(targetNPC)
        ; Target is actively doing a task — don't interrupt, reject this escort instead
        Core.DebugMsg("EscortTarget: " + targetNPC.GetDisplayName() + " is busy in slot " + existingSlot + " - cannot escort")
        Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " tried to escort " + targetNPC.GetDisplayName() + " but they are busy with another task.")
        Return false
    EndIf

    ; A carriage driver is not walked away from the cart (see FetchNPC).
    If Core.IsCarriageDriver(targetNPC)
        Core.DebugMsg("EscortTarget: " + targetNPC.GetDisplayName() + " is a carriage driver - not escorted")
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " was asked to escort " + targetNPC.GetDisplayName() + ", who cannot leave the carriage.")
        Return false
    EndIf
    If IntelEngine_Speech.QuestMovesNow(targetNPC)
        Core.DebugMsg("EscortTarget: " + targetNPC.GetDisplayName() + " is held by a quest of the game right now - not escorted")
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " was asked to escort " + targetNPC.GetDisplayName() + ", who is caught up in something that cannot be left right now.")
        Return false
    EndIf

    ; Resolve destination
    destination = IntelEngine.PlaceInEnglish(destination)   ; "nach Hause", "n'shpi", "domoi": "home"
    ObjectReference destMarkerRef
    If destination == "home"
        destMarkerRef = IntelEngine.ResolveAnyDestination(targetNPC, "home")
        If destMarkerRef == None
            Core.TellFailure(akAgent, akAgent.GetDisplayName() + " could not figure out where " + targetNPC.GetDisplayName() + " lives.")
            Return false
        EndIf
    Else
        destMarkerRef = Core.ResolveTravelTarget(akAgent, destination)
        If destMarkerRef == None
            Core.TellFailure(akAgent, akAgent.GetDisplayName() + " does not know where " + destination + " is.")
            Return false
        EndIf
    EndIf

    ; Check if target is already at destination (they are gone to and met there all the same, when the player is to be met after it)
    If !onward && targetNPC.Is3DLoaded() && (destMarkerRef.Is3DLoaded() || IntelEngine_Speech.MarkerHere(targetNPC, destMarkerRef))
        If targetNPC.GetDistance(destMarkerRef) <= Core.ARRIVAL_DISTANCE
            Core.SendTaskNarration(akAgent, akAgent.GetDisplayName() + " was asked to escort " + targetNPC.GetDisplayName() + " to " + destLabel + ", but they are already there.")
            Return false
        EndIf
    EndIf

    ; A slot has to be there: a free one, or the one this agent's current task gives up.
    If Core.FindFreeAgentSlot() < 0 && Core.FindSlotByAgent(akAgent) < 0
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " cannot take on this task right now.")
        Return false
    EndIf

    ; Only now is the departure announced, the agent's current task called off and the target's schedule
    ; cancelled (see FetchNPC). An unknown destination used to leave all three done and no escort.
    Int slot = TakesOver(akAgent, before, playerOrder)
    If slot < 0
        Return false
    EndIf
    ; Register event AFTER confirmation (not in YAML — prevents event on deny silent)
    String leftTo = akAgent.GetDisplayName() + " left to escort " + targetName + " to " + destLabel
    If onward
        leftTo = IntelEngine_API.LongText(akAgent.GetDisplayName() + " left to bring ", words[2] + " to " + destLabel + IntelEngine_Meet.Sequel(words, figures))
    EndIf
    SkyrimNetApi.RegisterEvent("intel_task_event", leftTo + " (task in progress)", akAgent, None)

    ; Cancel pending schedule for the target
    If Core.Schedule
        Int schedSlot = Core.Schedule.FindScheduleSlotByAgent(targetNPC)
        If schedSlot >= 0
            Core.DebugMsg("EscortTarget: " + targetNPC.GetDisplayName() + " has scheduled task -- cancelling")
            Core.Schedule.ClearScheduleSlot(schedSlot)
        EndIf
    EndIf

    ; Anti-trespass: unlock destination so both can enter
    If destination == "home"
        Core.UnlockHomeForTask(akAgent, targetNPC, true)
    EndIf

    ; Walk when player can see them, jog when off-screen. Decided here so that the slot records the speed
    ; that is really applied (see FetchNPC).
    Int speed = 1
    If akAgent.GetParentCell() == Game.GetPlayer().GetParentCell()
        speed = 0
    EndIf

    ; Allocate slot
    Float began = OpenTaskSlot(slot, akAgent, "escort_target", targetNPC.GetDisplayName(), speed, taskOrigin)

    ; Store escort-specific data
    StorageUtil.SetFormValue(akAgent, "Intel_TargetNPC", targetNPC)
    StorageUtil.SetFormValue(akAgent, "Intel_DestMarker", targetNPC as ObjectReference)
    StorageUtil.SetFormValue(akAgent, "Intel_ReturnMarker", destMarkerRef)
    StorageUtil.SetStringValue(akAgent, "Intel_EscortDestName", destLabel)
    If shouldWait == 1
        StorageUtil.SetIntValue(akAgent, "Intel_EscortShouldWait", 1)
    EndIf
    If onward
        IntelEngine_Meet.Keep(akAgent, began, words, figures, things)
    EndIf

    ; Assign target alias
    ReferenceAlias targetAlias = Core.GetTargetAlias(slot)
    If targetAlias
        targetAlias.ForceRefTo(targetNPC)
    EndIf

    ; Asked in conversation: let them finish the sentence before they turn and go.
    If !WaitToSetOff(slot, akAgent, "escort_target", targetNPC, began)
        Return true
    EndIf

    ; Stop following if agent is follower. Only now, after the wait (see FetchNPC).
    ; Then the way to the target NPC (may be nearby, may be across town).
    If !Core.LeavesForTask(slot, akAgent, began) || !Core.SetsOut(slot, akAgent, began, targetNPC as ObjectReference, speed)
        Return true
    EndIf

    Core.DebugMsg("EscortTarget: " + akAgent.GetDisplayName() + " going to " + targetNPC.GetDisplayName() + " to escort them to " + destLabel)
    Core.NotifyPlayer(akAgent.GetDisplayName() + " is going to escort " + targetNPC.GetDisplayName() + " to " + destLabel)

    ; Initialize tracking
    Core.InitializeStuckTrackingForSlot(slot, akAgent)
    Core.InitializeDepartureTracking(slot, akAgent)
    Core.InitOffScreenTracking(slot, akAgent, targetNPC)

    ; One-way deadline (not round trip)
    SetDistanceBasedDeadline(slot, akAgent, destMarkerRef, false)

    ; Fast-path proximity arrival at the target NPC (pickup phase).
    IntelEngine.ArmProximityArrival(slot, akAgent as ObjectReference, targetNPC as ObjectReference, Self, "IntelEngine_NPCTasks", "OnProximityArrived")

    ; Start monitoring
    SetOffDone(akAgent)

    Return true
EndFunction

Function ProtectDeparture(Actor agent)
    ; Pending speech can last longer than an already playing line. The
    ; monitor ignores only short real-time stamps and release clears them.
    StorageUtil.SetFloatValue(agent, "Intel_SettingOffUntil", Utility.GetCurrentRealTime() + Core.SPEECH_PENDING_MAX_SECONDS + 5.0)
EndFunction

Float Function OpenTaskSlot(Int slot, Actor agent, String kind, String destination, Int speed, String origin)
    ; AllocateSlot publishes a traveling slot before its caller has filled
    ; the target and aliases. A monitor tick in that gap used to cancel a
    ; valid fetch as a missing target. Protect setup before publication.
    ProtectDeparture(agent)
    Return Core.AllocateSlot(slot, agent, kind, destination, speed, origin)
EndFunction

Bool Function WaitToSetOff(Int slot, Actor akAgent, String taskType, Actor targetNPC, Float began)
    {A task given in conversation: let the agent finish the sentence before they turn and go (latent, see
    Core.LetFinishSpeaking). False when the task is no longer theirs afterwards: cancelled, replaced, or
    its slot handed to another task.
    The monitoring loop leaves the slot alone for the length of the wait (CheckNPCTaskSlot). It used to run
    on it: with the trackers of the slot's previous task still in place it could call the departure a
    failure, or find the agent already at the target and move the task on, after which the travel package
    put on here walked them away from it again. The mark is a real-time stamp, so one that is left behind
    (the game closed during the wait) runs out by itself. The caller takes it off (SetOffDone) once the
    package is on and the trackers are fresh.}
    ProtectDeparture(akAgent)
    Core.LetFinishSpeaking(akAgent)
    If !Core.HoldsTask(slot, akAgent, began) || Core.SlotTaskTypes[slot] != taskType || Core.SlotStates[slot] != 1 \
        || StorageUtil.GetFormValue(akAgent, "Intel_TargetNPC") != (targetNPC as Form)
        ; The mark is left as it is: it may be the one of the task that replaced this one.
        Core.DebugMsg(akAgent.GetDisplayName() + ": task replaced or cancelled before setting off")
        Return false
    EndIf
    Return true
EndFunction

Function SetOffDone(Actor akAgent)
    {The agent is on the way: monitoring takes over (see WaitToSetOff).}
    StorageUtil.UnsetFloatValue(akAgent, "Intel_SettingOffUntil")
    Core.RequestTick(Core.UPDATE_INTERVAL)
EndFunction

; =============================================================================
; UPDATE LOOP
; =============================================================================

Event OnUpdate()
    ; Register FIRST so the loop survives even if processing errors out.
    ; An extra tick after all tasks complete is harmless (finds nothing, stops).
    Bool hasActiveTasks = false
    Bool hasReturning = false
    Int i = 0
    While i < Core.MAX_SLOTS
        String taskType = Core.SlotTaskTypes[i]
        If Core.SlotStates[i] != 0 && IsNPCTaskType(taskType)
            hasActiveTasks = true
            If Core.SlotStates[i] == 3
                hasReturning = true
            EndIf
        EndIf
        i += 1
    EndWhile

    Bool hasLingering = HasLingeringTargets()

    If hasActiveTasks || hasLingering
        ; Fast poll when NPCs are returning — catches arrival within ~50 units
        ; of drift instead of ~300 at normal 3s interval.
        If hasReturning
            Core.RequestTick(RETURN_POLL_INTERVAL)
        Else
            Core.RequestTick(Core.UPDATE_INTERVAL)
        EndIf
    EndIf

    ; Now process slots — if this errors out, the next update is already scheduled
    i = 0
    While i < Core.MAX_SLOTS
        String taskType = Core.SlotTaskTypes[i]
        If Core.SlotStates[i] != 0 && IsNPCTaskType(taskType)
            CheckNPCTaskSlot(i)
        EndIf
        i += 1
    EndWhile

    ; Check if any lingering targets should head home
    CheckLingeringTargets()
EndEvent

; Callback invoked by the C++ ProximityMonitor the instant the armed agent
; enters range of its current target. Hands off to CheckNPCTaskSlot so the
; same state machine as the 3s poll evaluates arrival — arming covers
; outbound-to-target (state 1) and returning-with-target (state 3).
Function OnProximityArrived(String slotStr)
    Int slot = slotStr as Int
    If slot < 0 || slot >= Core.MAX_SLOTS
        Return
    EndIf
    If Core.SlotStates[slot] == 0
        Return
    EndIf
    String tt = Core.SlotTaskTypes[slot]
    If !IsNPCTaskType(tt)
        Return
    EndIf
    CheckNPCTaskSlot(slot)
EndFunction

Function CheckNPCTaskSlot(Int slot)
    ReferenceAlias agentAlias = Core.GetAgentAlias(slot)
    If agentAlias == None
        Core.ClearSlot(slot)
        Return
    EndIf

    Actor agent = agentAlias.GetActorReference()
    If agent == None || agent.IsDead()
        Core.ClearSlot(slot)
        Return
    EndIf

    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)   ; (first: whose type and state these are, see LeadIsOver)
    String taskType = Core.SlotTaskTypes[slot]
    Int taskState = Core.SlotStates[slot]

    ; Still finishing the sentence the task was given in (WaitToSetOff): nothing to monitor yet.
    Float settingOffUntil = StorageUtil.GetFloatValue(agent, "Intel_SettingOffUntil", 0.0)
    If settingOffUntil > 0.0
        Float nowReal = Utility.GetCurrentRealTime()
        If nowReal < settingOffUntil && settingOffUntil - nowReal < 30.0
            Return
        EndIf
        ; Run out, or from before the game was restarted (the real-time clock starts again at zero).
        StorageUtil.UnsetFloatValue(agent, "Intel_SettingOffUntil")
    EndIf

    If Core.OrderedElsewhere(slot, agent)
        Return
    EndIf

    ; Game-time timeout — distance-based deadline set at task start.
    ; Catches off-screen stuck NPCs that position-based detection can't reach.
    ; (A search has one too now: its overall limit, or the limit of a wait for the player.)
    Float deadline = Core.SlotDeadlines[slot]
    If deadline > 0.0 && Utility.GetCurrentGameTime() > deadline
        ; At a fast game clock the travel limit can run out with both actors already
        ; in the room, the second still coming up the stairs. The last walk already
        ; has a real-time progress limit. Never extend the trip or count this as success.
        If taskState == 3 && taskType == "fetch_npc" && StorageUtil.GetIntValue(agent, "Intel_FetchApproach", 0) > 0 && WaitsForTheOther(agent)
            Actor other = StorageUtil.GetFormValue(agent, "Intel_TargetNPC") as Actor
            Cell here = Game.GetPlayer().GetParentCell()
            If other && here && other.Is3DLoaded() && agent.Is3DLoaded() && !other.IsDead() && !other.IsDisabled() \
                    && agent.GetParentCell() == here && other.GetParentCell() == here && Core.StillOn(agent, began, taskState)
                HandleFetchState(slot, agent, taskState)
                Return
            EndIf
        EndIf
        If !Core.TakeDeadline(slot, agent, deadline)
            Return      ; (another look sees to it already)
        EndIf
        Float startTime = StorageUtil.GetFloatValue(agent, "Intel_TaskStartTime")
        Float elapsedHours = (Utility.GetCurrentGameTime() - startTime) * 24.0
        Core.DebugMsg("Task deadline reached (" + elapsedHours + "h) for " + agent.GetDisplayName() + " - force-completing")
        HandleTaskTimeout(slot, agent, taskType, taskState)
        Return
    EndIf

    If taskType == "fetch_npc"
        HandleFetchState(slot, agent, taskState)
    ElseIf taskType == "deliver_message"
        HandleMessageState(slot, agent, taskState)
    ElseIf taskType == "search_for_actor"
        HandleSearchState(slot, agent, taskState, began)
    ElseIf taskType == "escort_target"
        HandleEscortTargetState(slot, agent, taskState)
    EndIf
EndFunction

Function HandleTaskTimeout(Int slot, Actor agent, String taskType, Int taskState)
    {Force-complete a task that exceeded MAX_TASK_HOURS.
    If off-screen: teleport silently.
    If visible: narrate failure and cancel — player has been watching too long.}
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)   ; 4.4: whose time is up (CheckArrivalAtTarget)

    Core.DebugMsg("Task timeout for " + agent.GetDisplayName() + " (" + taskType + " state " + taskState + ")")

    ; Clear deadline — it has served its purpose. Prevents re-triggering
    ; on the next tick if the handler transitions to a non-terminal state
    ; (e.g. OnArrivedAtTarget → state 8 interaction cycles).
    Core.SetSlotDeadline(slot, 0.0)

    ; A search that ran out of time (overall, or waiting for a player who never caught up) ends where the
    ; agent stands: there is nobody to be teleported to.
    If taskType == "search_for_actor"
        GiveUpSearch(slot, agent)
        Return
    EndIf

    ; Get destination and target based on task type + state
    ObjectReference dest
    Actor target = StorageUtil.GetFormValue(agent, "Intel_TargetNPC") as Actor

    If (taskType == "fetch_npc" && taskState == 3) || (taskType == "escort_target" && taskState == 3)
        dest = StorageUtil.GetFormValue(agent, "Intel_ReturnMarker") as ObjectReference
    Else
        dest = StorageUtil.GetFormValue(agent, "Intel_DestMarker") as ObjectReference
    EndIf

    ; 4.3: two are on the way with an escort, and each of them is asked (EndEscortThere), not only the one who leads: the time ran
    ; out on somebody sitting with the player in the inn while their guard was out in the street, and they were gone from their chair
    ; and told as having arrived. Whoever is watched stays where they are. Then the errand gets more time as long as the two are
    ; getting on, and else ends as what it is: they have not got there.
    If taskType == "escort_target" && taskState == 3
        If target == None || target.IsDead() || target.IsDisabled()
            HandleEscortTargetState(slot, agent, taskState)     ; (lost on the way: ended as at any other look, and nobody is moved)
            Return
        EndIf
        Int ended = 0
        If dest != None
            IntelEngine_Meet.NoMoreWaiting(agent)
            ended = EndEscortThere(slot, agent, target, dest, false, false, -1.0, began)
        EndIf
        If ended > 0
            IntelEngine_Speech.NoteTrouble(agent, "travel", "moved along")
        ElseIf ended < 0
            Float nextLook = Utility.GetCurrentGameTime()
            If EscortGoesOn(slot, agent, target, began)
                Core.SetSlotDeadline(slot, nextLook)    ; (another look is bringing them there at this moment: seen to at the next one)
            EndIf
        ElseIf EscortGoesOn(slot, agent, target, began) && !StillOnTheWay(slot, agent, taskType, taskState) && Core.ClaimCurrentEnd(slot, agent, taskType, began)
            Core.DebugMsg(agent.GetDisplayName() + " escort timed out on the way")
            OnEscortComplete(slot, agent, target, false)
        EndIf
        Return
    EndIf

    ; If the player can see the agent, don't teleport.
    ; State 8 (at target): interaction cycles stuck — force-complete them.
    ; State 3 (returning): task nearly done — complete instead of canceling.
    ; Other states: narrate failure and cancel.
    ; A failed exit is evidence against a simulated arrival, even after the player leaves.
    ; Genuine interactions and a return to the player's room take precedence.
    If (taskState == 1 || taskState == 3) && StorageUtil.GetFormValue(agent, "Intel_RefusedExit") && Travel.ExitStillRefused(agent)
        If taskState == 1 || !WithThePlayer(agent)
            If Core.SlotHolds(slot, agent) && Core.SlotStates[slot] == taskState && Core.SlotTaskTypes[slot] == taskType && StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) == began
                RiderOutOfTime(slot, agent, target, taskType, taskState, began, true)
            EndIf
            Return
        EndIf
    EndIf
    ; (Seen by the player, not merely loaded: see Core.OutOfPlayersSight.)
    If !Core.OutOfPlayersSight(agent)
        ; State 8: agent found the target but interaction cycles are stuck.
        ; Force-complete by zeroing cycles and calling the task handler directly.
        If taskState == Core.STATE_AT_TARGET && target != None && !target.IsDead()
            Core.DebugMsg(agent.GetDisplayName() + " interaction timed out while visible - force-completing")
            StorageUtil.SetIntValue(agent, "Intel_InteractCyclesRemaining", 0)
            If taskType == "fetch_npc"
                HandleAtTarget(slot, agent, target)
            ElseIf taskType == "deliver_message"
                HandleAtTarget_Message(slot, agent, target)
            ElseIf taskType == "escort_target"
                HandleAtTarget_Escort(slot, agent, target)
            EndIf
            ; The handler moved the task on to its next leg. This return used to skip the re-arming at the
            ; end of the function, so the rest of the task ran with no time limit at all.
            RearmDeadlineAfterTimeout(slot, agent)
            Return
        EndIf
        ; State 3: task nearly done — complete instead of canceling
        If taskState == 3 && target != None && !target.IsDead()
            If taskType == "fetch_npc"
                ; 4.3: on the way back with the one they found, and getting on: more time, as two on an escort get it.
                ; ("found Ysolda but could not bring them over" was said of two who were walking: see TimeForNextLeg.)
                If StorageUtil.GetStringValue(agent, "Intel_Result") != "refused" && !FetchReachedPlayer(target, Game.GetPlayer()) && StillOnTheWay(slot, agent, taskType, taskState)
                    Return
                EndIf
                Core.DebugMsg(agent.GetDisplayName() + " fetch timed out while returning - completing")
                StorageUtil.SetFloatValue(agent, "Intel_FetchDeniedAt", 0.0)      ; (one more try to bring them into sight, no more waiting for it)
                OnReturnedWithTarget(slot, agent, target)
                Return
            EndIf
        EndIf
        ; A message that has been handed over: nothing has failed, only the way back takes its time. With the player they
        ; are back; still walking they get more time; else the errand ends where they are, and nothing is told of it. (It
        ; said "was unable to reach the destination and gave up" of one who had been there and remembered it: a test
        ; game, 2026-12-23.)
        If taskState == 3 && taskType == "deliver_message"
            If WithThePlayer(agent)
                OnReturnedFromDelivery(slot, agent)
                Return
            EndIf
            If StillOnTheWay(slot, agent, taskType, taskState) || !Core.ClaimEnd(slot, agent, taskType)
                Return
            EndIf
            If StorageUtil.GetIntValue(agent, "Intel_TradeOffer") > 0
                Core.NotifyPlayer(agent.GetDisplayName() + " could not return to report. No trade was signed.")
            EndIf
            Core.DebugMsg(agent.GetDisplayName() + " has delivered the message and does not get back in time - the errand ends here")
            Core.RemoveIntelPackages(agent)
            Core.ClearSlotRestoreFollower(slot, agent)
            Core.ReleaseLinger(agent)
            Return
        EndIf
        ; H35: on the way out and getting somewhere, in the player's sight: not called off. (StillOnTheWay.)
        If StillOnTheWay(slot, agent, taskType, taskState)
            Return
        EndIf
        If IntelEngine_Meet.GoesOnAlone(slot, agent, agent.GetDisplayName() + " did not get to " + Core.SlotTargetNames[slot] + " in all that time, and came alone.") \
            || IntelEngine_Invite.CameToNothing(slot, agent, "was not reached in all that time", began)
            Return
        EndIf
        Core.DebugMsg(agent.GetDisplayName() + " timed out while visible - narrating cancel")
        IntelEngine_Speech.NoteTrouble(agent, "travel", "time ran out")
        Actor player = Game.GetPlayer()
        Core.SendTaskNarration(agent, agent.GetDisplayName() + " " + TimeUpWords(taskType, taskState, Core.SlotTargetNames[slot]), player)
        If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
            Return
        EndIf
        Core.RemoveIntelPackages(agent)
        Core.ClearSlot(slot, true)
        ; Wherever the errand had taken them: one with no routine of their own is walked home.
        Core.ReleaseLinger(agent)
        Return
    EndIf

    ; 4.3: the one they went to is still behind a door that stays locked for them. Nobody is set down in there: the errand
    ; ends where it got to.
    If taskState == 1 && Core.AtShutDoor(agent, dest, false) > 0
        Core.DebugMsg(agent.GetDisplayName() + " never got past the locked door of " + Core.SlotTargetNames[slot] + " - the errand ends")
        Core.SendTransientEvent(agent, Game.GetPlayer(), agent.GetDisplayName() + " " + LockedOutWords(taskType, Core.SlotTargetNames[slot]))
        Core.NotifyPlayer(agent.GetDisplayName() + " found the door of " + Core.SlotTargetNames[slot] + " locked and gave up")
        If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began \
            || IntelEngine_Meet.GoesOnAlone(slot, agent, agent.GetDisplayName() + " found the door of " + Core.SlotTargetNames[slot] + " locked, and came alone.") \
            || IntelEngine_Invite.CameToNothing(slot, agent, "was behind a locked door", began) \
            || StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
            Return
        EndIf
        Core.RemoveIntelPackages(agent, false)
        Core.ClearSlot(slot, true)
        Core.ReleaseLinger(agent)
        Return
    EndIf

    ; 4.4: one who rides is not set down there without the horse. They get on, or the errand ends where they are.
    If taskState != Core.STATE_AT_TARGET && agent.IsOnMount()
        RiderOutOfTime(slot, agent, target, taskType, taskState, began)
        Return
    EndIf

    ; Off-screen — teleport silently to destination
    IntelEngine_Speech.NoteTrouble(agent, "travel", "moved along")
    Bool isReturning = (taskState == 3 && (taskType == "fetch_npc" || taskType == "deliver_message"))
    ; 4.4: one who rides and is with the one they were sent to already stays on the horse; the errand goes on from there.
    Bool staysMounted = taskState == Core.STATE_AT_TARGET && agent.IsOnMount()
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    If isReturning
        PlaceNearPlayerUnseen(agent)
    ElseIf staysMounted
        Core.DebugMsg(agent.GetDisplayName() + " rides and is at the goal already - not moved")
    ElseIf dest != None
        agent.MoveTo(dest)
        StorageUtil.SetFloatValue(agent, "Intel_Reckoned", began)
    ElseIf target != None
        agent.MoveTo(target)
        StorageUtil.SetFloatValue(agent, "Intel_Reckoned", began)
    EndIf
    Bool gone = target == None || target.IsDead()
    Bool invites = IntelEngine_Invite.Invites(agent, began)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return      ; (called off or replaced as they were moved: nothing of the errand before is completed)
    EndIf

    ; Trigger the appropriate completion handler
    If taskType == "fetch_npc"
        If gone
            Core.ClearSlot(slot, true)
            Return
        EndIf
        If taskState == 1 || taskState == Core.STATE_AT_TARGET
            ; Outbound states — treat as arrived at target
            OnArrivedAtTarget(slot, agent, target)
        ElseIf taskState == 3
            OnReturnedWithTarget(slot, agent, target)
        Else
            Core.ClearSlot(slot, true)
        EndIf
    ElseIf taskType == "deliver_message"
        If gone && invites && taskState != 3
            IntelEngine_Invite.CameToNothing(slot, agent, "was not to be found", began)
            Return
        ElseIf gone && !invites && !(taskState == 3 && StorageUtil.GetIntValue(agent, "Intel_TradeOffer") > 0)
            Core.ClearSlot(slot, true)
            Return
        EndIf
        If taskState == 1
            ; Still traveling to target — force arrival
            OnArrivedAtTarget(slot, agent, target)
        ElseIf taskState == 3
            ; Returning to player — force complete
            OnReturnedFromDelivery(slot, agent)
        Else
            ; At target (state 8) — deliver then return
            OnArrivedToDeliver(slot, agent, target)
        EndIf
    ElseIf taskType == "escort_target"
        If gone
            Core.ClearSlot(slot, true)
            Return
        EndIf
        If taskState == 1 || taskState == Core.STATE_AT_TARGET
            OnArrivedAtTarget(slot, agent, target)
        Else
            Core.ClearSlot(slot, true)
        EndIf
    Else
        Core.ClearSlot(slot, true)
    EndIf

    RearmDeadlineAfterTimeout(slot, agent)
EndFunction

Function RiderOutOfTime(Int slot, Actor agent, Actor target, String taskType, Int taskState, Float began, Bool barred = false)
    {4.4. HandleTaskTimeout, out of the player's sight, for one who rides. As in the player's sight: more time as long as they are
    getting on (six hours in all), and else the errand ends as what it is. A message that was handed over has not failed.}
    If StillOnTheWay(slot, agent, taskType, taskState)
        Return
    EndIf
    If taskState == 3 && taskType == "fetch_npc" && target != None && !target.IsDead() \
        && (!barred || (StorageUtil.GetStringValue(agent, "Intel_Result") != "refused" && FetchReachedPlayer(target, Game.GetPlayer())))
        If barred && (!Core.SlotHolds(slot, agent) || Core.SlotStates[slot] != taskState || Core.SlotTaskTypes[slot] != taskType || StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began)
            Return
        EndIf
        OnReturnedWithTarget(slot, agent, target)       ; (the one they fetched walks for themselves)
        RearmDeadlineAfterTimeout(slot, agent)
        Return
    EndIf
    Core.DebugMsg(agent.GetDisplayName() + " has not got there in time - the errand ends where they are")
    IntelEngine_Speech.NoteTrouble(agent, "travel", "time ran out")
    If taskState == 1
        String words = agent.GetDisplayName() + " " + TimeUpWords(taskType, taskState, Core.SlotTargetNames[slot])
        Core.SendTransientEvent(agent, Game.GetPlayer(), words)
        Core.NotifyPlayer(words)
    EndIf
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began \
        || IntelEngine_Meet.GoesOnAlone(slot, agent, agent.GetDisplayName() + " did not get to " + Core.SlotTargetNames[slot] + " in all that time, and came alone.") \
        || (taskState == 1 && IntelEngine_Invite.CameToNothing(slot, agent, "was not reached in all that time", began)) || !Core.ClaimCurrentEnd(slot, agent, taskType, began)
        Return
    EndIf
    Core.RemoveIntelPackages(agent, false)
    Core.ClearSlotRestoreFollower(slot, agent)
    Core.ReleaseLinger(agent)
EndFunction

Function RearmDeadlineAfterTimeout(Int slot, Actor agent)
    {If the handler transitioned to a non-terminal state (e.g. state 1 → 8
    or state 1 → 3), set a new deadline for the remaining work. The original
    deadline was cleared in HandleTaskTimeout to prevent re-triggering during
    interaction cycles, but the return trip still needs a safety net.}
    If Core.SlotStates[slot] != 0 && Core.SlotDeadlines[slot] == 0.0 && Core.SlotHolds(slot, agent)
        Float returnDeadline = Utility.GetCurrentGameTime() + (MAX_TASK_HOURS / 2.0 / 24.0)
        Core.SetSlotDeadline(slot, returnDeadline)
        Core.DebugMsg("Set return deadline for " + agent.GetDisplayName() + " (" + (MAX_TASK_HOURS / 2.0) + "h)")
    EndIf
EndFunction

Bool Function PlaceNearPlayerUnseen(Actor npc, Float distance = 2000.0, Bool evenIfInside = false)
    {Last-resort placement of an NPC who is on the way to the player and is not getting there.
    Outdoors: behind the player, as before. Indoors a point behind the player is on the far side of a wall
    (at 2000 units, outside the building's shell, where the NPC stayed): they are put at the door of the
    player's cell instead, as if they had just come in. One who is in that cell already is left to walk the
    rest, unless evenIfInside says they are stuck in there. False: outdoors, and the player would have seen them appear;
    they are where they were (Core.SetDownBehind). 4.4: the same for whoever is on horseback.}
    If npc.IsOnMount()
        Return false
    EndIf
    Actor player = Game.GetPlayer()
    Cell playerCell = player.GetParentCell()
    If playerCell != None && playerCell.IsInterior()
        If evenIfInside || npc.GetParentCell() != playerCell
            Core.PlaceForUnseenArrival(npc, player as ObjectReference)
        EndIf
        Return true
    EndIf
    Return Core.TeleportBehindPlayer(npc, distance)
EndFunction

Function GiveUpSearch(Int slot, Actor agent)
    {The search is over without the target: in character, and without moving anybody.}
    String agentName = agent.GetDisplayName()
    String targetName = Core.SlotTargetNames[slot]
    Actor player = Game.GetPlayer()
    If StorageUtil.GetIntValue(agent, "Intel_LeadPlace") == 1
        ; A3: a lead to a place that ran out of time (the player never caught up).
        Core.DebugMsg(agentName + " gave up leading the way to " + targetName)
        If agent.Is3DLoaded() && agent.GetParentCell() == player.GetParentCell()
            Core.SendTaskNarration(agent, agentName + " gave up leading the way to " + targetName + ".", player)
        Else
            Core.SendTransientEvent(agent, player, agentName + " gave up leading the way to " + targetName + ".")
        EndIf
        Core.NotifyPlayer(agentName + " gave up leading the way to " + targetName)
        StorageUtil.SetStringValue(agent, "Intel_Result", "gave_up")
        Core.ClearSlotRestoreFollower(slot, agent)
        Core.ReleaseLinger(agent)
        Return
    EndIf
    Core.DebugMsg(agentName + " gave up the search for " + targetName)
    If agent.Is3DLoaded() && agent.GetParentCell() == player.GetParentCell()
        Core.SendTaskNarration(agent, agentName + " gave up the search for " + targetName + ".", player)
    Else
        Core.SendTransientEvent(agent, player, agentName + " gave up the search for " + targetName + ".")
    EndIf
    Core.NotifyPlayer(agentName + " gave up the search for " + targetName)
    StorageUtil.SetStringValue(agent, "Intel_Result", "gave_up")
    Core.ClearSlotRestoreFollower(slot, agent)
    ; Out on the road somewhere: one with no routine of their own is walked home.
    Core.ReleaseLinger(agent)
EndFunction

; =============================================================================
; FETCH NPC STATE MACHINE
; =============================================================================

Function HandleFetchState(Int slot, Actor agent, Int taskState)
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    Actor target = StorageUtil.GetFormValue(agent, "Intel_TargetNPC") as Actor

    ; (Disabled counts as gone: a target switched off by a quest was "reached", given travel packages and,
    ; when it did not come, moved to the player while still disabled.)
    If target == None || target.IsDead() || target.IsDisabled()
        If BeingReleased(slot, agent, "fetch_npc")
            Return
        EndIf
        Core.NotifyPlayer(agent.GetDisplayName() + " could not find their target")
        Core.ClearSlot(slot, true)
        Core.ReleaseLinger(agent)
        Return
    EndIf

    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    If taskState != 1 && FetchedGoesElsewhere(slot, agent, target)
        Return
    EndIf

    If taskState == 1
        ; Traveling to target — natural pathfinding (same-cell and cross-cell)
        If CheckDeparture(slot, agent)
            Return
        EndIf
        CheckArrivalAtTarget(slot, agent, target)

    ElseIf taskState == Core.STATE_AT_TARGET
        ; At target — conversing before returning
        HandleAtTarget(slot, agent, target)

    ElseIf taskState == 3
        ; Returning with target (or alone after failure)
        CheckReturnArrival(slot, agent, target)

    ElseIf taskState == 9
        ; Legacy: STATE_TARGET_PRESENTING removed. Complete immediately
        ; in case a save was made during this state.
        OnReturnedWithTarget(slot, agent, target)
    EndIf
EndFunction

Function CheckArrivalAtTarget(Int slot, Actor agent, Actor target)
    ; 4.4: whose arrival is looked for (as Travel.CheckForArrival): called off or replaced in the middle of the look, the errand
    ; before is not finished on the one that has its place, nor with whom that one was sent to.
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    Actor sentTo = StorageUtil.GetFormValue(agent, "Intel_TargetNPC") as Actor
    If sentTo != target
        Return
    EndIf
    ; Check if agent reached an intermediate waypoint (Layer B redirect)
    ObjectReference agentDest = StorageUtil.GetFormValue(agent, "Intel_DestMarker") as ObjectReference
    If agentDest != None && Core.CheckWaypointArrival(slot, agent, agentDest)
        Return
    EndIf

    If agent.Is3DLoaded() && target.Is3DLoaded()
        ; Both loaded — use precise distance check
        Float dist = agent.GetDistance(target)
        If dist <= IntelEngine.GetArrivalThreshold(agent, target as ObjectReference)
            If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) == began
                OnArrivedAtTarget(slot, agent, target)
            EndIf
        Else
            CheckIfStuck(slot, agent)
        EndIf
        Return
    EndIf

    ; Agent on-screen but target off-screen — stuck detection only
    If agent.Is3DLoaded()
        CheckIfStuck(slot, agent)
        Return
    EndIf

    ; Off-screen: same INTERIOR cell means the agent pathfound to the target
    ; naturally. Exterior cells are too large — two actors in the same Tamriel
    ; cell can be 4000+ units apart. Let HandleOffScreenTravel estimate arrival.
    Cell agentCell = agent.GetParentCell()
    If agentCell != None && agentCell.IsInterior() && agentCell == target.GetParentCell()
        Core.DebugMsg("[diag:arrival] " + agent.GetDisplayName() + " reached target cell " + IntelEngine.DescribeDistance(agent, target))
        If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) == began
            OnArrivedAtTarget(slot, agent, target)
        EndIf
        Return
    EndIf

    ; Off-screen: check estimated travel time and teleport if stationary
    If (Core.HandleOffScreenTravel(slot, agent, target, began) || Travel.RodeThere(agent, target)) && StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) == began
        OnArrivedAtTarget(slot, agent, target)
    EndIf
EndFunction

Function OnArrivedAtTarget(Int slot, Actor agent, Actor target)
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)   ; (first: whose arrival this is, CheckArrivalAtTarget)
    ; State guard: only valid in state 1 (traveling to target) or state 8
    ; (timeout retry). Prevents re-entry from state 3 (returning) or
    ; state 9 (presenting) if a duplicate task fires mid-completion.
    Int currentState = Core.SlotStates[slot]
    If currentState != 1 && currentState != Core.STATE_AT_TARGET
        Core.DebugMsg(agent.GetDisplayName() + " OnArrivedAtTarget ignored - state " + currentState + " (expected 1 or 8)")
        Return
    EndIf

    Core.DebugMsg("[diag:arrival] " + agent.GetDisplayName() + " reached " + target.GetDisplayName() + " " + IntelEngine.DescribeDistance(agent, target))

    ; Remove travel package, apply sandbox near target to hold agent in place
    ; during interaction. Without this, NPCs with schedule AI (innkeepers, etc.)
    ; revert to default packages and walk home before interaction completes.
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    If agent.Is3DLoaded() && target.Is3DLoaded()
        Core.RemoveIntelPackages(agent, false)
        If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
            Core.TakeOffLate(agent)     ; (whatever has their place has its own walk again)
            Return
        EndIf
        ; A delegate may wait through the night. Sandbox only at the delegate's location
        ; so an official leaving the loaded area never becomes a dangling sandbox anchor.
        ObjectReference anchorHere = target as ObjectReference
        If StorageUtil.GetIntValue(agent, "Intel_TradeOffer") > 0
            anchorHere = agent as ObjectReference
            If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
                Core.TakeOffLate(agent)
                Return
            EndIf
        EndIf
        PO3_SKSEFunctions.SetLinkedRef(agent, anchorHere, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(agent, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
        agent.EvaluatePackage()
        StorageUtil.UnsetIntValue(agent, "Intel_ArrivedUnseen")
    Else
        ; Arrived unseen: nothing is swapped and nothing is evaluated. The travel package they carry has the
        ; target as its goal, so it keeps them there for the moment the handover takes. Swapping it for a
        ; sandbox and evaluating an NPC who is not loaded sent them to their own routine on the spot (and a
        ; sandbox around a ref that is not loaded can crash the engine, see Travel.OnArrival).
        StorageUtil.SetIntValue(agent, "Intel_ArrivedUnseen", 1)
    EndIf

    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        StorageUtil.UnsetIntValue(agent, "Intel_ArrivedUnseen")
        Core.TakeOffLate(agent)
        Return
    EndIf

    ; Face the target for immersive conversation
    agent.SetLookAt(target)

    ; Reaching somebody just before the travel deadline is a successful arrival.
    ; Leave time for one interaction before an expired travel clock can restart
    ; the same arrival. Only the initial handover gets this allowance.
    If currentState == 1 && Core.SlotDeadlines[slot] > 0.0
        Float finishBy = Utility.GetCurrentGameTime() + 0.5 / 24.0
        If Core.SlotDeadlines[slot] > 0.0 && Core.SlotDeadlines[slot] < finishBy && Core.SlotStates[slot] == 1 \
                && StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) == began
            Core.SetSlotDeadline(slot, finishBy)
        EndIf
    EndIf
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began || Core.SlotStates[slot] != currentState
        Return
    EndIf

    ; Single interaction cycle — just enough for a brief pause before
    ; the task handler fires the narration and transitions to the next phase.
    ; Multiple cycles cause noticeable delays because monitoring ticks run
    ; at 3.0s intervals and can be slower under VM load.
    StorageUtil.SetIntValue(agent, "Intel_InteractCyclesRemaining", 1)
    Core.SetSlotState(slot, agent, Core.STATE_AT_TARGET)

    Core.DebugMsg(agent.GetDisplayName() + " interacting with " + target.GetDisplayName() + " for 1 cycle")
EndFunction

; -----------------------------------------------------------------------------
; TELEPORT FALLBACK (last-resort for stuck recovery / timeout only)
; -----------------------------------------------------------------------------

Function TeleportAgentToTarget(Int slot, Actor agent, Actor target)
    ; Remove packages before teleport
    Core.RemoveIntelPackages(agent)
    PO3_SKSEFunctions.SetLinkedRef(agent, None, Core.IntelEngine_TravelTarget)

    ; Teleport (debug-only log, player never notified)
    agent.MoveTo(target)
    StorageUtil.SetFloatValue(agent, "Intel_Reckoned", StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0))
    Core.DebugMsg(agent.GetDisplayName() + " teleported to " + target.GetDisplayName() + " (off-screen)")

    ; Reset stuck tracking and transition to AT_TARGET
    Core.InitializeStuckTrackingForSlot(slot, agent)
    OnArrivedAtTarget(slot, agent, target)
EndFunction

; -----------------------------------------------------------------------------
; AT TARGET STATE (converged: both same-cell and off-screen arrive here)
; -----------------------------------------------------------------------------

Bool Function LetLineFinish(Int slot, Actor agent, Actor speaker)
    {At the target, with the player looking on, after a line has been narrated: wait until it has been said
    before the next step puts the travel packages on. The step used to follow at once, and both turned and
    walked off in the middle of the sentence. Latent: the interaction counter is set high for the wait, so
    the monitoring pass that comes meanwhile does not run the same step a second time. False when the task
    ended or moved on during the wait.}
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    StorageUtil.SetIntValue(agent, "Intel_InteractCyclesRemaining", 1000)
    ; A narrated line starts a moment after it was asked for.
    Utility.Wait(1.5)
    Core.LetFinishSpeaking(speaker)
    Return SameErrand(slot, agent, began) && Core.SlotStates[slot] == Core.STATE_AT_TARGET
EndFunction

Bool Function SameErrand(Int slot, Actor agent, Float began)
    {4.4. Is it still the errand a step began with (its stamp, read before the first wait)? What is said to somebody at the target is
    heard, and can end or replace the errand of the one who says it: the same person in the same slot, on the way to somebody else, was
    then turned round by the step of the errand before. (Not HoldsTask: a message that is being handed over has state 0.)
    Who sits in the slot is asked first: that look gives others a turn, the read after it does not.}
    Bool theirs = Core.SlotHolds(slot, agent)
    Return theirs && StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) == began
EndFunction

Bool Function FetchedGoesElsewhere(Int slot, Actor agent, Actor target)
    {4.4. Whoever is being fetched has set off on an errand of their own, during the talk or on the way (FetchNPC refuses whoever has
    one beforehand; for an escort see WentTheirOwnWay). The fetch turned them round by the same link, and at the end set them down
    beside the player. Their own word counts: the fetch is over, and nothing they carry for their errand is touched. One on their
    way to the player by themselves goes on as well. True: this step is done.}
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    Int own = Core.FindSlotByAgent(target)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return true
    EndIf
    If own < 0 || own == slot || StorageUtil.GetStringValue(agent, "Intel_Result") == "refused"
        Return false
    EndIf
    Actor player = Game.GetPlayer()
    If Core.SlotTargetNames[own] == player.GetDisplayName() || (Core.SlotStates[own] == 3 && StorageUtil.GetFormValue(target, "Intel_ReturnMarker") == player as Form)
        Return false
    EndIf
    If Core.ClaimCurrentEnd(slot, agent, "fetch_npc", began)
        StorageUtil.SetStringValue(agent, "Intel_Result", "gave_up")
        Core.DebugMsg("FetchNPC: " + target.GetDisplayName() + " is on an errand of their own to " + Core.SlotTargetNames[own] + ", " + agent.GetDisplayName() + " lets them go")
        ReferenceAlias led = Core.GetTargetAlias(slot)
        If led != None
            led.Clear()     ; (ClearSlot takes our packages and links off whoever stands in it)
        EndIf
        Core.NotifyPlayer(target.GetDisplayName() + " has an errand of their own and does not come along with " + agent.GetDisplayName())
        Core.SendTransientEvent(agent, target, target.GetDisplayName() + " set off on an errand of their own and does not come to " + player.GetDisplayName() + " with " + agent.GetDisplayName() + ".")
        Core.ClearSlotRestoreFollower(slot, agent)
        Float ended = Utility.GetCurrentRealTime()
        If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) < 0.0
            StorageUtil.SetFloatValue(agent, "Intel_TaskCooldown", ended)
            Core.ReleaseLinger(agent)
        EndIf
    EndIf
    Return true
EndFunction

Function HandleAtTarget(Int slot, Actor agent, Actor target)
    ; 4.4: whose errand this is (SameErrand). The look before this gave others a turn as well: an errand begun in there is on its way, or
    ; has somebody else to go to, and its stamp passed for this one's from here on. (Reads only: nobody gets a turn before the stamp.)
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    If Core.SlotStates[slot] != Core.STATE_AT_TARGET || StorageUtil.GetFormValue(agent, "Intel_TargetNPC") != target as Form
        Return
    EndIf
    Int remaining = StorageUtil.GetIntValue(agent, "Intel_InteractCyclesRemaining")
    remaining -= 1
    StorageUtil.SetIntValue(agent, "Intel_InteractCyclesRemaining", remaining)

    If remaining > 0
        ; Still "conversing" — wait
        Return
    EndIf
    ; From here to the change of state there are waits. The counter is set high so that a monitoring pass
    ; arriving in one of them (they come every half second while another task is returning) does not run
    ; this step a second time.
    StorageUtil.SetIntValue(agent, "Intel_InteractCyclesRemaining", 1000)

    ; Interaction complete — narrate and decide success/failure
    Actor player = Game.GetPlayer()
    Bool playerPresent = (agent.GetParentCell() == player.GetParentCell())

    String agentName = agent.GetDisplayName()
    String targetName = target.GetDisplayName()
    String playerName = player.GetDisplayName()

    If playerPresent
        ; Player is in the same cell — let them overhear the conversation.
        ; Agent is in IntelEngine_TaskFaction so the action LLM can't re-select
        ; FetchPerson during this cycle. Safe to use narration here.
        Core.SendTaskNarration(agent, agentName + " told " + targetName + " that " + playerName + " needs to speak with them and asked them to come along.", target)
        ; Let the line be said before the two of them turn and go.
        If !LetLineFinish(slot, agent, agent)
            Return
        EndIf
    Else
        ; Off-screen — silent transient event, no dialogue evaluation needed
        Core.SendTransientEvent(agent, target, agentName + " told " + targetName + " that they are needed by " + playerName + ".")
    EndIf
    If !SameErrand(slot, agent, began) || FetchedGoesElsewhere(slot, agent, target)
        Return
    EndIf

    ; Check fail flag
    Int shouldFail = StorageUtil.GetIntValue(agent, "Intel_ShouldFail")
    If shouldFail != 1
        Core.NotifyPlayer(agentName + " found " + targetName)
    EndIf
    ; (Once more after those calls: what follows reads the stamp anew.)
    If !SameErrand(slot, agent, began)
        Return
    EndIf
    If shouldFail == 1
        HandleFetchFailure(slot, agent, target)
    Else
        BeginReturn(slot, agent, target, player)
    EndIf
EndFunction

; -----------------------------------------------------------------------------
; FETCH FAILURE (target refuses)
; -----------------------------------------------------------------------------

Function HandleFetchFailure(Int slot, Actor agent, Actor target)
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)      ; (first: whose errand this is, SameErrand)
    String agentName = agent.GetDisplayName()
    String targetName = target.GetDisplayName()
    String failReason = StorageUtil.GetStringValue(agent, "Intel_FailReason")
    If IntelEngine.IsNoneWord(failReason)
        failReason = "was busy"
    EndIf

    Actor player = Game.GetPlayer()
    Bool playerPresent = (agent.GetParentCell() == player.GetParentCell())

    ; Narrate the refusal
    If playerPresent
        Core.SendTaskNarration(target, targetName + " tells " + agentName + ": \"" + failReason + "\"", agent)
        ; Let the refusal be said before the agent turns and leaves.
        If !LetLineFinish(slot, agent, target)
            Return
        EndIf
    Else
        Core.SendTransientEvent(target, agent, targetName + " refused when " + agentName + " asked them to come: " + failReason)
    EndIf

    ; Both NPCs get transient events
    Core.SendTransientEvent(agent, target, agentName + " tried to fetch " + targetName + " but they refused: " + failReason)
    Core.SendTransientEvent(target, agent, agentName + " came to fetch " + targetName + " for " + Game.GetPlayer().GetDisplayName() + ", but " + targetName + " refused: " + failReason)
    If !SameErrand(slot, agent, began)
        Return
    EndIf

    ; Mark failure
    StorageUtil.SetStringValue(agent, "Intel_Result", "refused")

    ; Agent returns alone — no MakeNPCFollowAgent
    ; Natural pathfinding back to player. No teleporting.

    ; Remove sandbox from OnArrivedAtTarget before adding travel
    Core.RemoveIntelPackages(agent, false)
    If !SameErrand(slot, agent, began)
        Core.TakeOffLate(agent)     ; (whatever has their place has its own walk again)
        Return
    EndIf

    ; Set up walk back to player
    ObjectReference returnMarker = player
    StorageUtil.SetFormValue(agent, "Intel_ReturnMarker", returnMarker)
    PO3_SKSEFunctions.SetLinkedRef(agent, returnMarker, Core.IntelEngine_TravelTarget)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Core.TakeOffLate(agent)
        Core.UndoLateStart(agent)
        Return
    EndIf
    ActorUtil.AddPackageOverride(agent, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Core.TakeOffLate(agent)
        Core.UndoLateStart(agent)
        Return
    EndIf
    Core.SetSlotSpeed(slot, agent, 0)   ; the slot's speed is the package that is on them (walk)
    Utility.Wait(0.1)
    If !SameErrand(slot, agent, began)
        Core.TakeOffLate(agent)
        Core.UndoLateStart(agent)
        Return
    EndIf
    agent.EvaluatePackage()
    If !SameErrand(slot, agent, began)
        Core.TakeOffLate(agent)
        Return
    EndIf

    Core.SetSlotState(slot, agent, 3)  ; returning (alone)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    TimeForNextLeg(slot, agent, player)
    If !Core.HoldsTask(slot, agent, began)
        Return
    EndIf
    Core.InitializeStuckTrackingForSlot(slot, agent)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf

    ; Re-arm proximity on agent→player (agent returns alone after refusal).
    IntelEngine.ArmProximityArrival(slot, agent as ObjectReference, player as ObjectReference, Self, "IntelEngine_NPCTasks", "OnProximityArrived")

    Core.DebugMsg(agentName + " returning alone after " + targetName + " refused")
EndFunction

; -----------------------------------------------------------------------------
; BEGIN RETURN (success path — agent brings target back)
; -----------------------------------------------------------------------------

Function BeginReturn(Int slot, Actor agent, Actor target, Actor player)
    ; (First of all: which errand this is. Called off or replaced in one of the calls below, nothing more is put on the two.
    ; BeginEscortToDestination)
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    Bool sameCell = (agent.GetParentCell() == player.GetParentCell())

    ; Off-screen shortcut: if all three are in the same cell but NOT loaded,
    ; skip pathfinding since the player can't see it anyway.
    ; When on-screen, ALWAYS let NPCs walk for immersion — even in small interiors.
    Bool allThere = !agent.Is3DLoaded() && agent.GetParentCell() == player.GetParentCell() && target.GetParentCell() == player.GetParentCell()
    If !SameErrand(slot, agent, began)
        Return
    EndIf
    If allThere
        Core.DebugMsg(agent.GetDisplayName() + ": all off-screen same cell, completing fetch")
        OnReturnedWithTarget(slot, agent, target)
        Return
    EndIf

    ; Remove sandbox from OnArrivedAtTarget before adding travel packages
    Core.RemoveIntelPackages(agent, false)

    ; A target who is still lingering from an earlier fetch or escort: that visit ends here (see ForgetLinger).
    ForgetLinger(target)

    ; Target pathfinds to player independently — same priority as agent.
    ; Must use PRIORITY_TRAVEL to override sandbox and other ambient packages.
    ; (Someone fetched from the bard's audience, or the bard himself, would otherwise stay put.)
    Core.ReleaseFromBardHold(target, true)
    If !SameErrand(slot, agent, began)
        Core.TakeOffLate(agent)
        Return
    EndIf
    PO3_SKSEFunctions.SetLinkedRef(target, player, Core.IntelEngine_TravelTarget)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        LetFetchedGo(target)
        Return
    EndIf
    If sameCell
        ActorUtil.AddPackageOverride(target, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
    Else
        ActorUtil.AddPackageOverride(target, Core.TravelPackage_Jog, Core.PRIORITY_TRAVEL, 1)
    EndIf

    Utility.Wait(0.1)
    If !SameErrand(slot, agent, began)
        LetFetchedGo(target)
        Return
    EndIf
    target.EvaluatePackage()
    Core.DebugMsg(target.GetDisplayName() + " pathfinding to " + player.GetDisplayName())
    If !SameErrand(slot, agent, began)
        LetFetchedGo(target)        ; (before the goal below is written over another errand's)
        Return
    EndIf

    ; Agent walks back to player
    ObjectReference returnMarker = player
    StorageUtil.SetFormValue(agent, "Intel_ReturnMarker", returnMarker)
    PO3_SKSEFunctions.SetLinkedRef(agent, returnMarker, Core.IntelEngine_TravelTarget)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Core.TakeOffLate(agent)
        Core.UndoLateStart(agent)
        LetFetchedGo(target)
        Return
    EndIf
    ActorUtil.AddPackageOverride(agent, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Core.TakeOffLate(agent)
        Core.UndoLateStart(agent)
        LetFetchedGo(target)
        Return
    EndIf
    Core.SetSlotSpeed(slot, agent, 0)   ; the slot's speed is the package that is on them (walk)
    Utility.Wait(0.1)
    If !SameErrand(slot, agent, began)
        Core.TakeOffLate(agent)
        Core.UndoLateStart(agent)
        LetFetchedGo(target)
        Return
    EndIf
    agent.EvaluatePackage()
    If !SameErrand(slot, agent, began)
        Core.TakeOffLate(agent)
        LetFetchedGo(target)
        Return
    EndIf

    StorageUtil.SetIntValue(agent, "Intel_ReturnCycles", 0)
    Core.SetSlotState(slot, agent, 3)  ; returning
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    TimeForNextLeg(slot, agent, player)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    Core.InitializeStuckTrackingForSlot(slot, agent)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf

    ; Re-arm proximity: target-first completion means the fetched NPC
    ; reaching the player IS the completion event. Arming on target lets
    ; the C++ fast path fire completion the instant the target walks up,
    ; no matter where the agent is.
    IntelEngine.ArmProximityArrival(slot, target as ObjectReference, player as ObjectReference, Self, "IntelEngine_NPCTasks", "OnProximityArrived")

    Core.SendTransientEvent(agent, target, agent.GetDisplayName() + " found " + target.GetDisplayName() + " and began heading back.")
EndFunction

Function LetFetchedGo(Actor target)
    {4.4. The errand was over as the one it fetched, or was to lead away, was turning to go: the walk that was put on them comes off.
    With a part in another errand by now, as its agent or as whom it is about, that one's orders are theirs.}
    If Core.FindSlotByActor(target) < 0
        Core.TakeOffLate(target)
        Core.UndoLateStart(target)
    EndIf
EndFunction

Function CheckReturnArrival(Int slot, Actor agent, Actor target)
    Float trip = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    ObjectReference returnMarker = StorageUtil.GetFormValue(agent, "Intel_ReturnMarker") as ObjectReference
    If returnMarker == None
        returnMarker = Game.GetPlayer()
    EndIf
    If StorageUtil.GetIntValue(agent, "Intel_RoadStops", 0) == -3 && Core.CheckWaypointArrival(slot, agent, returnMarker)
        Return
    EndIf

    ; Grace period: let NPCs walk for at least 3 cycles (~9s) before allowing completion
    Int returnCycles = StorageUtil.GetIntValue(agent, "Intel_ReturnCycles", 0) + 1
    StorageUtil.SetIntValue(agent, "Intel_ReturnCycles", returnCycles)

    ; Failure returns: agent comes back alone, no need to wait for target
    Bool waitForTarget = (StorageUtil.GetStringValue(agent, "Intel_Result") != "refused")

    ; =========================================================================
    ; TARGET-FIRST COMPLETION (success returns only)
    ; The target arriving at the player IS the completion event. The agent's
    ; position doesn't matter — their job was to convince the target to come.
    ; No grace period — the target walking up IS the visible approach.
    ; Checking immediately prevents the "NPC on your face but not detected"
    ; problem caused by VM-throttled polling on heavy modlists.
    ; =========================================================================
    If waitForTarget && target != None && !target.IsDead()
        Actor player = Game.GetPlayer()
        Bool targetAtPlayer = FetchReachedPlayer(target, player)
        If !target.Is3DLoaded() && target.GetParentCell() == player.GetParentCell()
            targetAtPlayer = StorageUtil.GetIntValue(agent, "Intel_FetchApproach", 0) == 0
        EndIf

        If targetAtPlayer
            Core.DebugMsg("[diag:arrival] " + target.GetDisplayName() + " reached player -- completing fetch " + IntelEngine.DescribeDistance(target, player))
            OnReturnedWithTarget(slot, agent, target)
            Return
        EndIf
    EndIf

    If agent.Is3DLoaded() && returnMarker.Is3DLoaded()
        ; Agent is on-screen — clear off-screen tracking
        StorageUtil.UnsetIntValue(agent, "Intel_OffScreenCycles")
        StorageUtil.UnsetFloatValue(agent, "Intel_OffScreenLastDist")
        StorageUtil.UnsetFloatValue(agent, "Intel_OffScreenSince")

        Float agentDist = agent.GetDistance(returnMarker)
        If agentDist <= IntelEngine.GetArrivalThreshold(agent, returnMarker)
            ; Agent arrived — also wait for target on success returns
            If waitForTarget && target != None
                Bool targetArrived = false
                If returnCycles > 3 && target.Is3DLoaded()
                    targetArrived = FetchReachedPlayer(target, Game.GetPlayer())
                ElseIf returnCycles > 3 && !target.Is3DLoaded() && target.GetParentCell() == returnMarker.GetParentCell()
                    targetArrived = StorageUtil.GetIntValue(agent, "Intel_FetchApproach", 0) == 0
                EndIf

                If !targetArrived
                    ; Target still walking to player. The wait is measured in real seconds since the target
                    ; last got closer. It was counted in monitoring passes ("15 cycles, ~45s"), but while
                    ; anyone is returning the passes come every half second: the wait was over after seven
                    ; seconds, and a walking target, who covers less than 50 units in half a second, never
                    ; counted as getting closer. Intel_TargetWaitCycles is 0 before the wait and, during
                    ; it, 1 + the number of nudges given.
                    Int waitCycles = StorageUtil.GetIntValue(agent, "Intel_TargetWaitCycles")
                    ; Once the fetcher really reaches the player indoors after an unseen
                    ; return, let the other traveller walk in from the door too. A loaded
                    ; traveller still finishes their own path. The regular return handler
                    ; checks for a different order and requires the fetched person to arrive.
                    If waitCycles == 0 && trip >= 0.0 && StorageUtil.GetFloatValue(agent, "Intel_Reckoned", -1.0) == trip \
                            && StorageUtil.GetIntValue(agent, "Intel_FetchApproach", 0) == 0 && returnMarker == Game.GetPlayer() \
                            && agent.IsInInterior() && agent.GetParentCell() == returnMarker.GetParentCell() \
                            && !target.Is3DLoaded() && !target.IsDead() && !target.IsDisabled() && !target.IsOnMount() \
                            && target.GetParentCell() != returnMarker.GetParentCell() && IntelEngine.PlaceBarsArrival(target, returnMarker) == 0 \
                            && Core.SameWaypointOrder(slot, agent, trip, 3, returnMarker, None)
                        OnReturnedWithTarget(slot, agent, target)
                        Return
                    EndIf
                    Float waitNow = Utility.GetCurrentRealTime()
                    Float waitSince = StorageUtil.GetFloatValue(agent, "Intel_TargetWaitSince", 0.0)
                    Float targetDist = target.GetDistance(returnMarker)

                    ; First cycle: agent just arrived — sandbox near player while waiting, notify player
                    If waitCycles == 0
                        Core.RemoveIntelPackages(agent, false)
                        PO3_SKSEFunctions.SetLinkedRef(agent, Game.GetPlayer() as ObjectReference, Core.IntelEngine_TravelTarget)
                        ActorUtil.AddPackageOverride(agent, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
                        agent.EvaluatePackage()
                        Core.NotifyPlayer(agent.GetDisplayName() + " arrived - " + target.GetDisplayName() + " has not arrived yet")
                        Core.SendTransientEvent(agent, target, agent.GetDisplayName() + " arrived but " + target.GetDisplayName() + " has not arrived yet.")
                    EndIf

                    ; Track progress — the clock starts with the wait, starts again when the target has
                    ; come more than 50 units closer than at the last mark, and after a restart of the
                    ; game (the real-time clock begins at zero again).
                    Float lastTargetDist = StorageUtil.GetFloatValue(agent, "Intel_TargetLastDist", 0.0)
                    Bool closer = lastTargetDist > 0.0 && targetDist < lastTargetDist - 50.0
                    If waitCycles == 0 || closer || waitSince <= 0.0 || waitSince > waitNow
                        If closer && waitCycles > 0
                            Core.DebugMsg(target.GetDisplayName() + " making progress (" + targetDist + " from player)")
                        EndIf
                        waitCycles = 1
                        waitSince = waitNow
                        StorageUtil.SetIntValue(agent, "Intel_TargetWaitCycles", 1)
                        StorageUtil.SetFloatValue(agent, "Intel_TargetWaitSince", waitNow)
                        StorageUtil.SetFloatValue(agent, "Intel_TargetLastDist", targetDist)
                    EndIf

                    ; Soft recovery — nudge the target's AI, three times at most
                    If waitCycles <= 3 && waitNow - waitSince >= TARGET_NUDGE_SECONDS * waitCycles
                        If waitCycles == 3 && StorageUtil.GetIntValue(agent, "Intel_FetchApproach", 0) == 1
                            If ResumeFinalWalk(slot, agent, target, trip)
                                Return
                            EndIf
                        EndIf
                        Core.DebugMsg("Target soft recovery (" + waitCycles + ")")
                        ; The travel package is taken off, seen gone and put back, which makes the AI plan the
                        ; path afresh. No PathToReference: it is a forced run at full speed, and it held this
                        ; monitoring pass (and every other slot in it) until the target got there or gave up.
                        Package targetPkg = Core.TravelPackageOn(target, Core.TravelPackage_Walk)
                        ; The inn can start another piece while the agent walks back.
                        ; Only release the vanilla bard scene, never another mod's scene.
                        Core.ReleaseBardFromSong(target)
                        If !Core.SlotHolds(slot, agent) || Core.SlotTaskTypes[slot] != "fetch_npc" || StorageUtil.GetFormValue(agent, "Intel_TargetNPC") != (target as Form)
                            Return
                        EndIf
                        ActorUtil.RemovePackageOverride(target, Core.TravelPackage_Jog)
                        Core.LetGoOfPace(target, Core.TravelPackage_Walk)
                        If !Core.SlotHolds(slot, agent) || Core.SlotTaskTypes[slot] != "fetch_npc" || StorageUtil.GetFormValue(agent, "Intel_TargetNPC") != (target as Form)
                            Return
                        EndIf
                        ActorUtil.AddPackageOverride(target, targetPkg, Core.PRIORITY_TRAVEL, 1)
                        target.EvaluatePackage()
                        waitCycles += 1
                        StorageUtil.SetIntValue(agent, "Intel_TargetWaitCycles", waitCycles)
                    EndIf

                    If waitNow - waitSince < TARGET_WAIT_SECONDS
                        Return  ; Keep waiting
                    EndIf

                    ; Exhausted. OnReturnedWithTarget places a target who is out of sight. One the player
                    ; is looking at is left to walk the rest: they used to be set down next to the agent,
                    ; in plain view.
                    Core.DebugMsg("Target wait exhausted (" + (waitNow - waitSince) + "s, dist=" + targetDist + ")")
                EndIf
            EndIf
            OnReturnedWithTarget(slot, agent, target)
        Else
            CheckIfStuck(slot, agent)
        EndIf
        Return
    EndIf

    ; Off-screen: use raw positions to calculate distance (works off-screen)
    Cell agentCell = agent.GetParentCell()
    Cell returnCell = returnMarker.GetParentCell()
    If agentCell == None || agentCell != returnCell
        ; Bring only the agent within walking distance. The other person still has to arrive.
        ApproachOnReturn(slot, agent, returnMarker, trip)
        Return
    EndIf

    ; Same cell off-screen — failure returns can complete immediately
    If !waitForTarget || target == None
        Core.DebugMsg("[diag:arrival] " + agent.GetDisplayName() + " returned to destination cell " + IntelEngine.DescribeDistance(agent, returnMarker))
        OnReturnedWithTarget(slot, agent, target)
        Return
    EndIf

    ; Success return: calculate distance using native C++ (works off-screen)
    Float dist = IntelEngine.GetDistance2D(agent, returnMarker)

    ; Close enough off-screen? Complete.
    If dist <= IntelEngine.GetArrivalThreshold(agent, returnMarker)
        Core.DebugMsg("[diag:arrival] " + agent.GetDisplayName() + " arrived off-screen " + IntelEngine.DescribeDistance(agent, returnMarker))
        OnReturnedWithTarget(slot, agent, target)
        Return
    EndIf

    If StorageUtil.GetFormValue(agent, "Intel_RefusedExit") && Travel.ExitStillRefused(agent)
        Return
    EndIf
    ; Track off-screen return progress, in real seconds since the agent last got more than 100 units
    ; closer. It was counted in monitoring passes of an assumed three seconds, but while anyone is
    ; returning the passes come every half second: the time allowed was a sixth of what was meant, steady
    ; walking never counted as progress, and both were set down behind the player after a few seconds.
    Float offNow = Utility.GetCurrentRealTime()
    Float offSince = StorageUtil.GetFloatValue(agent, "Intel_OffScreenSince", 0.0)
    Float lastDist = StorageUtil.GetFloatValue(agent, "Intel_OffScreenLastDist")
    If offSince <= 0.0 || offSince > offNow || lastDist <= 0.0 || dist < lastDist - 100.0
        offSince = offNow
        StorageUtil.SetFloatValue(agent, "Intel_OffScreenSince", offNow)
        StorageUtil.SetFloatValue(agent, "Intel_OffScreenLastDist", dist)
    EndIf

    ; Time allowed: NPC walks ~100 units/sec; 50 units/sec is assumed (conservative, accounts for
    ; pathfinding detours), with a 2x safety margin on top. The same allowance as before, in seconds.
    Float maxSeconds = (dist / 50.0) * 2.0
    If maxSeconds < 15.0
        maxSeconds = 15.0
    EndIf

    If offNow - offSince >= maxSeconds
        If StorageUtil.GetIntValue(agent, "Intel_ReturnPlaced", 0) < 20
            ; 4.3: first into the player's surroundings, where the player does not see them appear, and they walk the rest. (With
            ; all of it in view they stay where they are, and the next looks try again, twenty of them. Once they have been there,
            ; what follows is as before.)
            If PlaceNearPlayerUnseen(agent, 1500.0)
                StorageUtil.SetIntValue(agent, "Intel_ReturnPlaced", 20)
                StorageUtil.UnsetFloatValue(agent, "Intel_OffScreenSince")
                StorageUtil.UnsetFloatValue(agent, "Intel_OffScreenLastDist")
                If target != None && !target.IsDead() && !Core.PlayerCanSee(target)
                    PlaceNearPlayerUnseen(target, 1500.0)
                EndIf
                Core.DebugMsg(agent.GetDisplayName() + " and " + target.GetDisplayName() + " come into sight on their way back")
            Else
                StorageUtil.AdjustIntValue(agent, "Intel_ReturnPlaced", 1)
            EndIf
            Return
        EndIf
        ; Time's up — agent is stuck off-screen. Teleport both behind player.
        Core.DebugMsg(agent.GetDisplayName() + " off-screen return timed out (" + ((offNow - offSince) as Int) + "s, dist=" + dist + "). Teleporting both.")
        ; No more passes on this slot from here on: the moves and the wait below are latent, and the
        ; pass that came meanwhile ran the completion a second time.
        Core.MarkSlotProcessing(slot, agent)
        PlaceNearPlayerUnseen(agent, 300.0)
        If target != None && !target.IsDead() && !Core.PlayerCanSee(target)
            PlaceNearPlayerUnseen(target, 250.0)
        EndIf
        Utility.Wait(0.5)
        OnReturnedWithTarget(slot, agent, target)
    EndIf
EndFunction

; Slots whose return is being handled right now, one bit per slot. The proximity watch and the 0.5 s monitoring
; loop can both see the agent arrive in the same moment; both ran the whole return (the player got "Jenassa
; brought Ysolda" twice and the history held the errand twice, 2026-11-17). Checked and set before any call that
; can hand the thread to another one, so it cannot be raced.
Bool Function ResumeFinalWalk(Int slot, Actor agent, Actor other, Float began)
    ; One attempt after two package restarts without progress inside the player's room.
    ; A stair or furnishing may separate floors. Only use known walkable ground out
    ; of sight on the player's floor. No raw offsets, no move in sight, no success here.
    Actor player = Game.GetPlayer()
    Cell room = player.GetParentCell()
    If !room || !player.IsInInterior() || !other || !other.Is3DLoaded() || other.GetParentCell() != room \
            || agent.GetParentCell() != room || !Core.TravelPackageOn(other, None) || Core.PlayerCanSee(other) \
            || other.IsOnMount() || other.IsInCombat() || other.GetCurrentScene() || Core.IsHeldByTalk(other)
        Return false
    EndIf
    Float[] where = IntelEngine_Speech.GroundBehind(other, player, Core.ARRIVAL_DISTANCE)
    If where.Length < 3 || Math.Abs(where[2]) > 96.0 || player.GetParentCell() != room || other.GetParentCell() != room \
            || other.IsDead() || other.IsDisabled() || other.IsOnMount() || Core.PlayerCanSee(other)
        Return false
    EndIf
    Float resumed = Utility.GetCurrentRealTime()
    If !Core.SameWaypointOrder(slot, agent, began, 3, player, None) || Core.SlotTaskTypes[slot] != "fetch_npc" \
            || StorageUtil.GetFormValue(agent, "Intel_TargetNPC") != other || StorageUtil.GetIntValue(agent, "Intel_FetchApproach", 0) != 1
        Return true
    EndIf
    StorageUtil.SetIntValue(agent, "Intel_FetchApproach", 2)
    StorageUtil.SetIntValue(agent, "Intel_TargetWaitCycles", 1)
    StorageUtil.SetFloatValue(agent, "Intel_TargetWaitSince", resumed)
    other.MoveTo(player, where[0], where[1], where[2], false)
    If Core.StillOn(agent, began, 3) && StorageUtil.GetFormValue(agent, "Intel_TargetNPC") == other
        other.EvaluatePackage()
    EndIf
    Return true
EndFunction

Int ReturningSlots = 0

Function OnReturnedWithTarget(Int slot, Actor agent, Actor target)
    Int bit = 1
    Int k = 0
    While k < slot
        bit *= 2
        k += 1
    EndWhile
    If (ReturningSlots / bit) % 2 == 1
        Return
    EndIf
    ReturningSlots += bit
    HandleReturnWithTarget(slot, agent, target)
    ReturningSlots -= bit
EndFunction

Bool Function FetchReachedPlayer(Actor target, Actor player)
    ; A shared cell, a trip deadline and a package assignment are not arrivals.
    If target == None || player == None || target.IsDisabled() || target.IsDead() || !target.Is3DLoaded() || !player.Is3DLoaded()
        Return false
    EndIf
    Cell here = player.GetParentCell()
    Cell there = target.GetParentCell()
    If !here || !there
        Return false
    EndIf
    If here != there && (here.IsInterior() || there.IsInterior() || player.GetWorldSpace() != target.GetWorldSpace())
        Return false
    EndIf
    Float radius = IntelEngine.GetArrivalThreshold(target, player as ObjectReference)
    Return radius > 0.0 && target.GetDistance(player) <= radius
EndFunction

Function HandleReturnWithTarget(Int slot, Actor agent, Actor target)
    ; A caller that saw the arrival before the first one finished comes too late: the slot is free already.
    If !Core.SlotHolds(slot, agent) || Core.SlotTaskTypes[slot] != "fetch_npc" || target == None || StorageUtil.GetFormValue(agent, "Intel_TargetNPC") != (target as Form)
        Core.DebugMsg(agent.GetDisplayName() + " return skipped (slot " + slot + " is no longer theirs)")
        Return
    EndIf
    If FetchedGoesElsewhere(slot, agent, target)
        Return
    EndIf
    ; Immediately mark slot inactive so the 0.5s monitoring loop doesn't re-enter
    Core.MarkSlotProcessing(slot, agent)

    ; Branch: failure return (agent alone) vs success return (with target)
    String result = StorageUtil.GetStringValue(agent, "Intel_Result")
    If result == "refused"
        OnReturnedAfterFailure(slot, agent)
        Return
    EndIf

    Actor player = Game.GetPlayer()
    String agentName = agent.GetDisplayName()
    String targetName = target.GetDisplayName()
    Core.DebugMsg(agentName + " checking arrival of " + targetName)

    ; Ensure target is near the player.
    ; If not loaded or loaded but far, teleport behind the camera as a last resort.
    ; Loaded means same space as the player, so adjacent exterior cells are not
    ; "elsewhere". Otherwise TalkToPlayer (priority 1) pathfinds them in.
    ; Not indoors, where "behind the camera" at 2000 units is outside the building (the target stayed out
    ; there): see PlaceNearPlayerUnseen. And not a target the player is looking at: they were taken out of
    ; view and put further away than they had been. Such a target walks the rest (linger phase 1).
    If !FetchReachedPlayer(target, player)
        ; Preserve the existing unseen placement, then let the ordinary travel
        ; monitor handle the last few steps. One bounded chance per trip.
        Bool placed = false
        Bool later = false      ; (4.3: the player would see them appear just now: the next look tries again, the one chance is not used up)
        If StorageUtil.GetIntValue(agent, "Intel_FetchApproach", 0) == 0 && !target.IsDead() && !target.IsDisabled()
            If !target.Is3DLoaded()
                placed = PlaceNearPlayerUnseen(target, 1000.0)       ; (not at the player's elbow: they walk up)
                later = !placed
            ElseIf target.GetDistance(player) > Core.LINGER_RELEASE_DISTANCE && !player.IsInInterior() && !Core.PlayerCanSee(target)
                If !target.IsOnMount()
                    placed = Core.TeleportBehindPlayer(target, 1000.0)
                EndIf
                later = !placed
            EndIf
            If later
                ; (For a minute in all, whatever else begins anew meanwhile; with the errand's time up this was the last try.)
                Float lateNow = Utility.GetCurrentRealTime()
                Float lateSince = StorageUtil.GetFloatValue(agent, "Intel_FetchDeniedAt", -1.0)
                If lateSince < 0.0 || lateNow < lateSince
                    StorageUtil.SetFloatValue(agent, "Intel_FetchDeniedAt", lateNow)
                ElseIf lateNow - lateSince >= 60.0
                    later = false
                EndIf
            EndIf
        EndIf
        If !Core.SlotHolds(slot, agent) || Core.SlotTaskTypes[slot] != "fetch_npc" || StorageUtil.GetFormValue(agent, "Intel_TargetNPC") != (target as Form)
            Return
        EndIf
        If later
            ; The wait goes on as it was, already announced; the next try is some three seconds from now.
            StorageUtil.SetFloatValue(agent, "Intel_TargetWaitSince", Utility.GetCurrentRealTime() - TARGET_WAIT_SECONDS + 3.0)
            Core.SetSlotState(slot, agent, 3)
            Return
        EndIf
        If placed
            StorageUtil.SetIntValue(agent, "Intel_FetchApproach", 1)
            StorageUtil.SetIntValue(agent, "Intel_TargetWaitCycles", 0)
            StorageUtil.SetIntValue(agent, "Intel_ReturnCycles", 0)
            Core.SetSlotState(slot, agent, 3)
            target.EvaluatePackage()
            Return
        EndIf
        ; Do not create a visit or a memory of arrival when a scene or a
        ; blockage kept the target away. ClearSlot owns both package cleanups.
        StorageUtil.SetStringValue(agent, "Intel_Result", "gave_up")
        Core.DebugMsg("Fetch ended without arrival: " + targetName)
        Core.ClearSlotRestoreFollower(slot, agent)
        Core.ReleaseLinger(agent)
        StorageUtil.SetFloatValue(agent, "Intel_TaskCooldown", Utility.GetCurrentRealTime())
        Core.NotifyPlayer(agentName + " found " + targetName + " but could not bring them over")
        Core.SendTransientEvent(agent, player, agentName + " found " + targetName + " but could not bring them to " + player.GetDisplayName() + ". The reason is unknown.")
        Return
    EndIf

    StorageUtil.SetStringValue(agent, "Intel_Result", "success")
    IntelEngine_Stay.Replaced(target)      ; (asked to stay somewhere until called for: the player had them fetched)

    ; Detach target alias BEFORE ClearSlot so ClearSlot won't touch the target.
    ReferenceAlias targetAlias = Core.GetTargetAlias(slot)
    If targetAlias
        targetAlias.Clear()
    EndIf

    ; =========================================================================
    ; LINGER: Switch from travel to tight sandbox near player.
    ;
    ; StartTargetLinger removes travel packages and applies
    ; SandboxNearPlayerPackage (200-unit radius) so the NPC stays at
    ; conversational distance without walking into the player's face.
    ; =========================================================================
    PO3_SKSEFunctions.SetLinkedRef(target, None, Core.IntelEngine_AgentLink)
    StartTargetLinger(target, agent)

    ; Narration: NPC was brought here and wants to know why.
    Bool targetVisible = target.Is3DLoaded() && target.GetParentCell() == player.GetParentCell()
    If targetVisible
        target.SetLookAt(player)
        Core.SendTaskNarration(target, targetName + " was brought to " + player.GetDisplayName() + " by " + agentName + " and wants to know why they were summoned.", player)
    Else
        Core.SendTransientEvent(agent, target, agentName + " found " + targetName + " and brought them over.")
    EndIf

    Core.NotifyPlayer(agentName + " brought " + targetName)

    ; Free the agent — target is lingering (sandbox near player).
    Core.ClearSlotRestoreFollower(slot, agent)
    ; The errand is done at the player's side, not at home: an agent with no routine of their own (many
    ; mod-added NPCs only have a sandbox package) stayed there for good. They are walked home.
    Core.ReleaseLinger(agent)
    StorageUtil.SetFloatValue(agent, "Intel_TaskCooldown", Utility.GetCurrentRealTime())
EndFunction

Function OnReturnedAfterFailure(Int slot, Actor agent)
    String targetName = StorageUtil.GetStringValue(agent, "Intel_Target")
    String failReason = StorageUtil.GetStringValue(agent, "Intel_FailReason")
    If IntelEngine.IsNoneWord(failReason)
        failReason = "was busy"
    EndIf

    String agentName = agent.GetDisplayName()
    Core.DebugMsg(agentName + " returned after " + targetName + " refused")

    ; Agent reports failure to player
    Actor player = Game.GetPlayer()
    If agent.GetParentCell() == player.GetParentCell()
        agent.SetLookAt(player)
        Core.SendTaskNarration(agent, agentName + " tells " + player.GetDisplayName() + " that " + targetName + " refused to come: " + failReason, player)
    Else
        Core.SendTransientEvent(agent, player, agentName + " returned to report that " + targetName + " refused: " + failReason)
    EndIf

    Core.NotifyPlayer(agentName + ": " + targetName + " refused - " + failReason)

    Core.ClearSlotRestoreFollower(slot, agent)
    Core.ReleaseLinger(agent)   ; see OnReturnedWithTarget: one with no routine of their own is walked home
    ; Cooldown prevents narration-triggered re-selection
    StorageUtil.SetFloatValue(agent, "Intel_TaskCooldown", Utility.GetCurrentRealTime())
EndFunction

; HandleTargetPresenting removed — target-first completion in CheckReturnArrival
; makes the intermediate presenting state unnecessary. The target speaks to the
; player as soon as they arrive, regardless of the agent's position.

; =============================================================================
; ESCORT HOME STATE MACHINE
; =============================================================================

Function HandleEscortTargetState(Int slot, Actor agent, Int taskState)
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    Actor target = StorageUtil.GetFormValue(agent, "Intel_TargetNPC") as Actor

    ; (Disabled counts as gone, see HandleFetchState.)
    If target == None || target.IsDead() || target.IsDisabled()
        If BeingReleased(slot, agent, "escort_target")
            Return
        EndIf
        Core.NotifyPlayer(agent.GetDisplayName() + " lost their escort target")
        String lost = Core.SlotTargetNames[slot] + " was not to be found, and " + agent.GetDisplayName() + " came alone."
        If taskState == 3
            lost = Core.SlotTargetNames[slot] + " was lost on the way, and " + agent.GetDisplayName() + " came alone."
        EndIf
        If IntelEngine_Meet.GoesOnAlone(slot, agent, lost)
            Return
        EndIf
        Core.ClearSlot(slot, true)
        Core.ReleaseLinger(agent)
        Return
    EndIf
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    If taskState != 1 && WentTheirOwnWay(slot, agent, target)
        Return
    EndIf

    If taskState == 1
        ; Traveling to target
        If CheckDeparture(slot, agent)
            Return
        EndIf
        CheckArrivalAtTarget(slot, agent, target)

    ElseIf taskState == Core.STATE_AT_TARGET
        ; At target — brief interaction before escorting
        HandleAtTarget_Escort(slot, agent, target)

    ElseIf taskState == 3
        ; Escorting target to destination
        CheckEscortArrival(slot, agent, target)
    EndIf
EndFunction

Bool Function WentTheirOwnWay(Int slot, Actor agent, Actor target)
    {4.3. Whoever is to be led has set off on an errand of their own to somewhere else, during the offer or on the way. (EscortTarget
    refuses whoever has one beforehand.) Both errands walk them by the same link, and the escort took them off their own way.
    Their own word counts: the escort is over, and nothing they carry for their errand is touched. Two errands to the same
    place go on side by side. True: this look is done.}
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    Int own = Core.FindSlotByAgent(target)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return true
    EndIf
    If own < 0 || Core.SlotTargetNames[own] == StorageUtil.GetStringValue(agent, "Intel_EscortDestName")
        Return false
    EndIf
    If Core.ClaimCurrentEnd(slot, agent, "escort_target", began)
        Core.DebugMsg("EscortTarget: " + target.GetDisplayName() + " is off to " + Core.SlotTargetNames[own] + " by themselves, " + agent.GetDisplayName() + " lets them go")
        ReferenceAlias led = Core.GetTargetAlias(slot)
        If led != None
            led.Clear()     ; (ClearSlot takes our packages and links off whoever stands in it)
        EndIf
        Core.NotifyPlayer(target.GetDisplayName() + " goes their own way instead of going along with " + agent.GetDisplayName())
        If IntelEngine_Meet.GoesOn(slot, agent, None, target.GetDisplayName() + " went their own way, and " + agent.GetDisplayName() + " came alone.")
            Return true
        EndIf
        Core.ClearSlot(slot, true)
        If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) < 0.0
            Core.ReleaseLinger(agent)
        EndIf
    EndIf
    Return true
EndFunction

Function HandleAtTarget_Escort(Int slot, Actor agent, Actor target)
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)      ; (as in HandleAtTarget)
    If Core.SlotStates[slot] != Core.STATE_AT_TARGET || StorageUtil.GetFormValue(agent, "Intel_TargetNPC") != target as Form
        Return
    EndIf
    Int remaining = StorageUtil.GetIntValue(agent, "Intel_InteractCyclesRemaining")
    remaining -= 1
    StorageUtil.SetIntValue(agent, "Intel_InteractCyclesRemaining", remaining)

    If remaining > 0
        Return
    EndIf
    ; From here to the change of state there are waits (waking a sleeper takes a full second): the counter
    ; is set high so that a monitoring pass arriving in one of them does not start the escort a second time.
    StorageUtil.SetIntValue(agent, "Intel_InteractCyclesRemaining", 1000)

    ; Interaction complete — check success/failure
    Actor player = Game.GetPlayer()
    Bool playerPresent = (agent.GetParentCell() == player.GetParentCell())
    String agentName = agent.GetDisplayName()
    String targetName = target.GetDisplayName()
    String destName = StorageUtil.GetStringValue(agent, "Intel_EscortDestName")
    If destName == ""
        destName = "their destination"
    EndIf
    Int kind = IntelEngine_Meet.KindOf(agent)
    If kind != 0 && !Travel.WantsAlong(agent, target)
        ; 4.4: asked, and they will not. Whoever was sent keeps the meeting all the same, and tells it there.
        Core.SendTransientEvent(agent, target, agentName + " asked " + targetName + " to come along to " + destName + ", and " + targetName + " would not.")
        Core.NotifyPlayer(targetName + " does not come along.")
        Actor another = IntelEngine_Meet.Instead(slot, agent, target)
        If another != None && SameErrand(slot, agent, began)
            StorageUtil.SetIntValue(agent, "Intel_InteractCyclesRemaining", 0)       ; (the next look goes on with that one)
        ElseIf SameErrand(slot, agent, began) && Core.ClaimCurrentEnd(slot, agent, "escort_target", began)
            StorageUtil.SetStringValue(agent, "Intel_Result", "refused")
            IntelEngine_Meet.GoesOn(slot, agent, target, targetName + " would not come along, and " + agentName + " came alone.")
        EndIf
        Return
    EndIf

    If playerPresent
        Core.SendTaskNarration(agent, agentName + " offered to walk " + targetName + " to " + destName + " safely.", target)
        ; Let the offer be said before the two of them turn and go.
        If !LetLineFinish(slot, agent, agent)
            Return
        EndIf
    Else
        Core.SendTransientEvent(agent, target, agentName + " offered to walk " + targetName + " to " + destName + ".")
    EndIf

    ; (The offer took a few seconds: what they said to it may have been "I am off to the market".)
    If !SameErrand(slot, agent, began) || WentTheirOwnWay(slot, agent, target)
        Return
    EndIf

    Core.NotifyPlayer(agentName + " is escorting " + targetName + " to " + destName)
    If !SameErrand(slot, agent, began)
        Return      ; (once more after those calls: what follows reads the stamp anew)
    EndIf
    BeginEscortToDestination(slot, agent, target)
    If kind != 0 && SameErrand(slot, agent, began)
        IntelEngine_Meet.OthersSetOut(slot, agent, target)
    EndIf
EndFunction

Function BeginEscortToDestination(Int slot, Actor agent, Actor target)
    ; (First of all: which task this is. Called off or replaced in one of the calls below, nothing more is put on the two.)
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    ObjectReference destMarkerRef = StorageUtil.GetFormValue(agent, "Intel_ReturnMarker") as ObjectReference
    If destMarkerRef == None
        Core.DebugMsg("EscortTarget: lost destination marker -- aborting")
        Core.ClearSlot(slot, true)
        Return
    EndIf

    String destName = StorageUtil.GetStringValue(agent, "Intel_EscortDestName")
    If destName == ""
        destName = "their destination"
    EndIf

    ; Wake sleeping target — sleep packages override travel at priority 0-50,
    ; so the escort agent just stands at the bedside waiting forever.
    If target.GetSleepState() != 0
        Core.DebugMsg("EscortTarget: waking " + target.GetDisplayName() + " from sleep")
        target.EvaluatePackage()
        Utility.Wait(1.0)
    EndIf
    If !Core.HoldsTask(slot, agent, began)
        Return
    EndIf

    ; Somebody who walks with the player does not while they are walked somewhere else: with their follow on beside the escort's
    ; walk they were pulled back to the player. It is only paused: called off on the way, they walk with the player again
    ; (Core.ClearSlot). Brought to where they are to stay, it is over there (CompleteEscort).
    Core.PauseFollow(target)

    ; Remove sandbox from OnArrivedAtTarget before adding travel packages
    Core.RemoveIntelPackages(agent, false)

    ; A target who is still lingering from an earlier fetch or escort: that visit ends here (see ForgetLinger).
    ForgetLinger(target)

    ; Both NPCs walk to destination together
    Core.ReleaseFromBardHold(target, true)
    If !Core.HoldsTask(slot, agent, began)
        Core.TakeOffLate(agent)
        LetFetchedGo(target)      ; (their follow, paused above, goes on)
        Return
    EndIf
    PO3_SKSEFunctions.SetLinkedRef(target, destMarkerRef, Core.IntelEngine_TravelTarget)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        LetFetchedGo(target)
        Return
    EndIf
    ActorUtil.AddPackageOverride(target, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
    Utility.Wait(0.1)
    If !Core.HoldsTask(slot, agent, began)
        LetFetchedGo(target)
        Return
    EndIf
    target.EvaluatePackage()
    If !Core.HoldsTask(slot, agent, began)
        LetFetchedGo(target)
        Return
    EndIf

    PO3_SKSEFunctions.SetLinkedRef(agent, destMarkerRef, Core.IntelEngine_TravelTarget)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Core.TakeOffLate(agent)
        Core.UndoLateStart(agent)
        LetFetchedGo(target)
        Return
    EndIf
    ActorUtil.AddPackageOverride(agent, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Core.TakeOffLate(agent)
        Core.UndoLateStart(agent)
        LetFetchedGo(target)
        Return
    EndIf
    Core.SetSlotSpeed(slot, agent, 0)   ; the slot's speed is the package that is on them (walk)
    Utility.Wait(0.1)
    If !Core.HoldsTask(slot, agent, began)
        Core.TakeOffLate(agent)
        If Core.FindSlotByActor(target) < 0
            Core.TakeOffLate(target)
            Core.UndoLateStart(target)
        EndIf
        Return
    EndIf
    agent.EvaluatePackage()
    If !Core.HoldsTask(slot, agent, began)
        Core.TakeOffLate(agent)
        LetFetchedGo(target)
        Return
    EndIf

    Core.SetSlotState(slot, agent, 3)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    TimeForNextLeg(slot, agent, destMarkerRef)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    Core.InitializeStuckTrackingForSlot(slot, agent)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf

    ; Re-arm proximity on target→destination — escort completion fires the
    ; instant the target walks into range of the destination marker.
    IntelEngine.ArmProximityArrival(slot, target as ObjectReference, destMarkerRef, Self, "IntelEngine_NPCTasks", "OnProximityArrived")

    Core.SendTransientEvent(agent, target, agent.GetDisplayName() + " began walking " + target.GetDisplayName() + " to " + destName + ".")
EndFunction

ObjectReference Function EscortedThrough(Actor agent, Actor target, ObjectReference marker)
    {The far side of the door an escort comes to. None: no door, or (4.3) one that is not opened for the two of them: neither
    belongs there, or a quest is using it. They stay before it. 4.4: so do two of whom one is on horseback.}
    ObjectReference beyond = IntelEngine.GetDoorDestinationRef(marker)
    If beyond != None && (target.IsOnMount() || agent.IsOnMount())
        Return None
    EndIf
    If beyond != None && IntelEngine_Doors.WayAtGoal(target, agent, marker) < 2
        Core.DebugMsg("Escort: the door is not opened for " + target.GetDisplayName() + " and " + agent.GetDisplayName() + ", they stay before it")
        Return None
    EndIf
    Return beyond
EndFunction

ObjectReference Function EscortIsAt(Actor who, ObjectReference marker, ObjectReference through)
    {4.3. Where one of the two of an escort really stands, whatever was asked of the game: the door from inside when they are in the
    room behind it, else the place itself. None: they are not there.}
    If Core.LeadsIn(marker, who)
        Return IntelEngine.GetDoorDestinationRef(marker)
    EndIf
    ObjectReference at = marker
    If through != None
        at = through
    EndIf
    Cell here = who.GetParentCell()
    If !who.Is3DLoaded() && here != None && here == at.GetParentCell() && here.IsInterior()
        Return at
    ElseIf IntelEngine.StringContains(IntelEngine.DescribeDistance(who, at), "sameSpace=yes") && IntelEngine.GetDistance3D(who, at) <= Core.ARRIVAL_DISTANCE * 2.0
        Return at       ; (measured by the mod itself: it holds for those who are not loaded as well)
    EndIf
    Return None
EndFunction

Int Function EscortStands(Actor who, ObjectReference marker, ObjectReference through)
    {4.3. One of the two of an escort, each asked for themselves. 3: there (EscortIsAt); whoever is in the room behind the door is
    not put out again. 2: at that door, to go in at it as anybody does. 1: somewhere else, and the player would not see them go.
    0: the player is looking on, or has them in the same room.}
    If EscortIsAt(who, marker, through) != None
        Return 3
    ElseIf through != None && who.Is3DLoaded() && (marker.Is3DLoaded() || Core.GroundInGame(marker)) && who.GetDistance(marker) <= Core.ARRIVAL_DISTANCE
        If Core.OnTheDoorstep(who, marker)
            Return 2
        EndIf
        Return 0
    ElseIf Core.OutOfPlayersSight(who)
        Return 1
    EndIf
    Return 0
EndFunction

Bool Function EscortGoesOn(Int slot, Actor agent, Actor target, Float began = -1.0)
    {4.3. Is it still the errand this look began with, the same two on their way? Every call lets others in, and in any of them it can be
    called off: asked right before somebody is moved or marked.}
    Return !target.IsDead() && !target.IsDisabled() && Core.SlotHolds(slot, agent) && Core.SlotStates[slot] == 3 \
        && Core.SlotTaskTypes[slot] == "escort_target" && StorageUtil.GetFormValue(agent, "Intel_TargetNPC") == target as Form \
        && StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) == began
EndFunction

Bool Function BringEscorted(Int slot, Actor agent, Actor target, Actor who, Int stands, ObjectReference marker, ObjectReference through, Float began = -1.0)
    {4.3. One of the two (who) gets to where both are going: in at the door (through), before it when it stays shut, or close by the
    marker where the player does not see them appear. All of it is worked out first: the last questions before the move are whether
    the player sees them and whether the errand still goes on. True: they are there, looked at and not taken for granted.}
    If stands == 3
        Return true
    ElseIf who.IsOnMount()
        Return false            ; (4.4: they ride the rest; the errand's time limit is what ends the waiting)
    EndIf
    ObjectReference at = through
    If at == None
        at = marker
    EndIf
    Bool aside = through == None && Core.GroundInGame(marker)
    Float[] off
    If aside
        off = IntelEngine_Speech.GroundBehind(who, marker, 150.0)
        If off.Length < 3
            Return false        ; (the player sees all of it, or nobody can stand there)
        EndIf
    Else
        off = new Float[3]      ; (where the door sets people down: it can stand in the wall itself, see Core.SetAtDoor)
        off[0] = IntelEngine.DoorLandingOffset(at, 0)
        off[1] = IntelEngine.DoorLandingOffset(at, 1)
        off[2] = IntelEngine.DoorLandingOffset(at, 2)
    EndIf
    ; In the room with the player the game goes on with the walk that brought them here, and that leads to the mark before the door:
    ; set down at the door, they were on the way out at it again before anything else was asked of them (Ysolda, test game,
    ; 2026-12-23). So the stay goes on over that walk first, as for a guide who goes in (GuideGoesIn).
    ; In the unloaded room the same race is possible. The trip outside can take the agent back through
    ; the door between the move and the check. Keep each one who crossed off the path to the outer door.
    Bool holdAtDoor = through != None && (through.GetParentCell() == Game.GetPlayer().GetParentCell() || !who.Is3DLoaded())
    If holdAtDoor && EscortGoesOn(slot, agent, target, began)
        PO3_SKSEFunctions.SetLinkedRef(who, who as ObjectReference, Core.IntelEngine_TravelTarget)
        If !EscortGoesOn(slot, agent, target, began)
            Return false
        EndIf
        ActorUtil.AddPackageOverride(who, Core.SandboxNearPlayerPackage, Core.PRIORITY_TRAVEL + 1, 1)
    EndIf
    Bool there = false
    If (!Core.PlayerCanSee(who) || (stands != 1 && who.GetDistance(marker) <= Core.ARRIVAL_DISTANCE)) && EscortGoesOn(slot, agent, target, began)
        who.MoveTo(at, off[0], off[1], off[2], !aside)
        there = EscortIsAt(who, marker, through) != None
        Int looks = 0
        While !there && looks < 4 && EscortGoesOn(slot, agent, target, began)
            Utility.Wait(0.25)
            there = EscortIsAt(who, marker, through) != None
            looks += 1
        EndWhile
        If !there
            Core.DebugMsg("Escort: " + who.GetDisplayName() + " was sent there and is not there")
        EndIf
    EndIf
    If there && holdAtDoor && EscortGoesOn(slot, agent, target, began)
        Core.StayWhereTheyAre(who)
    EndIf
    If !EscortGoesOn(slot, agent, target, began)
        If holdAtDoor
            Core.ReleaseLinger(who)     ; (called off meanwhile: nothing of this stays on them, unless they have a new errand)
        EndIf
        Return false
    ElseIf !there
        If holdAtDoor      ; (their walk is still on them, under it)
            PO3_SKSEFunctions.SetLinkedRef(who, marker, Core.IntelEngine_TravelTarget)
            If EscortGoesOn(slot, agent, target, began)
                ActorUtil.RemovePackageOverride(who, Core.SandboxNearPlayerPackage)
            EndIf
        EndIf
        Return false
    EndIf
    If !holdAtDoor
        PO3_SKSEFunctions.SetLinkedRef(who, at, Core.IntelEngine_TravelTarget)     ; (that is where they stay, also when the other cannot come yet)
    EndIf
    Return true
EndFunction

Float[] _escortLookedAt      ; 4.3: since when (real time) a look has been bringing the two of this slot to their place

Int Function EndEscortThere(Int slot, Actor agent, Actor target, ObjectReference marker, Bool onFoot = true, Bool stuck = false, Float remoteTrip = -1.0, Float began = -1.0)
    {4.3. An escort has got to its place when BOTH are there. Whoever is not is brought there if the player sees neither them go nor
    them appear, each asked for themselves: only one of the two was asked, and the other vanished before the player's eyes.
    onFoot: they are getting there by themselves, and whoever is behind walks the rest as long as the player is about. False: the
    time for the way, or for the errand, is over.
    stuck: the agent gets no further, so that being in the player's cell unseen does not hold them.
    1: they are there, and the errand has ended. 0: not now. Nobody who is watched was moved, nothing was told, and the two walk on; the
    task's time limit is what ends the waiting. -1: nothing to do here: it is over, or another look is at it at this moment.}
    ; Keep the original order through all door lookups and waits, even if both people are reassigned together.
    If remoteTrip >= 0.0
        began = remoteTrip
    ElseIf began < 0.0
        began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    EndIf
    Float now = Utility.GetCurrentRealTime()
    If !_escortLookedAt
        _escortLookedAt = new Float[5]
    EndIf
    ; (One look at a time: the state changes only when both are there, so that it can be called off until then. Nothing is called between
    ; reading and writing the mark. An old one, of a look the game was saved in, does not hold.)
    Float since = _escortLookedAt[slot]
    If since > 0.0 && now >= since && now - since < 15.0
        Return -1
    EndIf
    _escortLookedAt[slot] = now
    ; Keep the approach under the very same lock as the crossing. Proximity callbacks and the regular
    ; update can otherwise put the leader back outside while the second traveller is coming in.
    Int ended = 0
    If remoteTrip < 0.0
        ended = BringBothThere(slot, agent, target, marker, onFoot, stuck, began)
    ElseIf EscortGoesOn(slot, agent, target, began)
        ; Looking up the other side of a door yields. Do not start even the approach for
        ; a trip cancelled or replaced while the other side was being found.
        Bool inside = Core.LeadsIn(marker, agent)
        If Core.HoldsTask(slot, agent, remoteTrip) && (inside || Core.HandleOffScreenTravel(slot, agent, marker, remoteTrip) || (agent.IsOnMount() && Travel.RodeThere(agent, marker)))
            If EscortGoesOn(slot, agent, target, began)
                ended = BringBothThere(slot, agent, target, marker, onFoot, stuck, began)
            EndIf
        EndIf
    EndIf
    _escortLookedAt[slot] = 0.0
    Return ended
EndFunction

Int Function BringBothThere(Int slot, Actor agent, Actor target, ObjectReference marker, Bool onFoot, Bool stuck, Float began = -1.0)
    {See EndEscortThere, which lets one look in at a time.}
    ObjectReference through = EscortedThrough(agent, target, marker)
    Int led = EscortStands(target, marker, through)
    If led == 0
        Return 0
    EndIf
    Int leads = EscortStands(agent, marker, through)
    If leads < 3 && StorageUtil.GetFormValue(agent, "Intel_RefusedExit") && Travel.ExitStillRefused(agent)
        Return 0
    EndIf
    If leads == 0 && stuck && !Core.PlayerCanSee(agent)
        leads = 1
    EndIf
    If leads == 0 || (onFoot && through == None && (leads == 1 || led == 1) && Core.GroundInGame(marker))
        Return 0        ; (with no door to come in at, and the player about, they walk the rest)
    EndIf
    Bool there = BringEscorted(slot, agent, target, agent, leads, marker, through, began) && BringEscorted(slot, agent, target, target, led, marker, through, began)
    If there && (leads < 3 || led < 3)
        Utility.Wait(0.5)
    EndIf
    ; They have arrived where they are found, not where they were sent.
    ObjectReference stays = None
    If there && EscortIsAt(agent, marker, through) != None
        stays = EscortIsAt(target, marker, through)
    EndIf
    String place = StorageUtil.GetStringValue(agent, "Intel_EscortDestName")
    If stays == marker && IntelEngine.GetDoorDestinationRef(marker) != None
        ; Before a door that is not opened for them: told as that, and not as if they were inside.
        If place == "" || place == "home"
            place = "the house"
        EndIf
        place = "the door of " + place
    EndIf
    If !EscortGoesOn(slot, agent, target, began)
        Return -1
    ElseIf stays == None || IntelEngine_Meet.OthersOnTheWay(agent)
        Return 0
    ElseIf !Core.ClaimCurrentEnd(slot, agent, "escort_target", began)
        Return -1
    EndIf
    ; No more passes on this slot from here on.
    StorageUtil.SetFormValue(agent, "Intel_ReturnMarker", stays)
    StorageUtil.SetStringValue(agent, "Intel_EscortDestName", place)
    Core.DebugMsg("Escort: both are there (" + agent.GetDisplayName() + " " + leads + ", " + target.GetDisplayName() + " " + led + ": 3 by themselves, 2 in at the door now, 1 brought unseen)")
    OnEscortComplete(slot, agent, target, true)
    Return 1
EndFunction

Function CheckEscortArrival(Int slot, Actor agent, Actor target)
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)   ; 4.4: whose place this is (Core.HandleOffScreenTravel)
    ObjectReference destMarkerRef = StorageUtil.GetFormValue(agent, "Intel_ReturnMarker") as ObjectReference
    If destMarkerRef == None
        If Core.ClaimCurrentEnd(slot, agent, "escort_target", began)
            OnEscortComplete(slot, agent, target, false)
        EndIf
        Return
    EndIf

    If StorageUtil.GetIntValue(agent, "Intel_RoadStops", 0) == -3 && Core.CheckWaypointArrival(slot, agent, destMarkerRef)
        Return
    EndIf
    ; Target arrived at destination = completion, through the door if it is one (same as GoToLocation)
    Bool arrived = Core.LeadsIn(destMarkerRef, target)
    If !arrived && target.Is3DLoaded()
        arrived = (destMarkerRef.Is3DLoaded() || IntelEngine_Speech.MarkerHere(target, destMarkerRef)) && target.GetDistance(destMarkerRef) <= Core.ARRIVAL_DISTANCE
    ElseIf !arrived
        Cell targetCell = target.GetParentCell()
        arrived = targetCell != None && targetCell == destMarkerRef.GetParentCell()
    EndIf
    If arrived
        If EndEscortThere(slot, agent, target, destMarkerRef, true, false, -1.0, began) != 0
            Return
        ElseIf StorageUtil.GetFloatValue(target, "Intel_DoorstepSince", -1.0) >= 0.0 || IntelEngine_Meet.OthersOnTheWay(agent) \
                || (agent.Is3DLoaded() && (destMarkerRef.Is3DLoaded() || IntelEngine_Speech.MarkerHere(agent, destMarkerRef)) && agent.GetDistance(destMarkerRef) <= Core.ARRIVAL_DISTANCE)
            Return      ; 4.3: the player is looking on: up to the door first (Core.OnTheDoorstep)
        EndIf
    EndIf

    ; Agent stuck detection
    If agent.Is3DLoaded()
        If agent.IsInCombat() || Core.IsHeldByTalk(agent)
            Core.PauseStuckChecks(slot, agent)
            Return
        EndIf
        If Core.HeldByAnotherPackage(slot, agent)
            Return
        EndIf
        Int stuckStatus = IntelEngine.CheckStuckStatus(agent, slot, Core.STUCK_DISTANCE_THRESHOLD)
        If (stuckStatus == 1 || stuckStatus >= 3) && agent.IsInInterior()
            If !Core.HoldsTask(slot, agent, began) || Core.SlotStates[slot] != 3
                Return
            EndIf
            If !Core.LeadsIn(destMarkerRef, agent) && Travel.TryExitLeg(slot, agent, destMarkerRef, began, 3, stuckStatus >= 3)
                Return
            EndIf
        EndIf
        ; At the last resort both are brought to the destination. Not while the player is looking at either
        ; of them: both used to vanish from view. The package is refreshed instead; the move waits until they
        ; are out of sight, and the task's time limit stays the last resort.
        If stuckStatus == 1 || (stuckStatus >= 3 && EndEscortThere(slot, agent, target, destMarkerRef, false, true, -1.0, began) == 0)
            Core.SoftStuckRecovery(agent, slot, destMarkerRef)
        ElseIf stuckStatus == 2
            Travel.SetGoing(slot, agent)      ; (4.4: they ride: never moved)
        EndIf
        Return
    EndIf

    ; Off-screen: estimated travel time, and then in at the door like those who walk there in view. (4.3: as long as the player sees
    ; the one who is led, nobody is set down anywhere, and whoever is in the room behind the door already is not set down before it.)
    ; (4.4: one who rides is not set down there. They have got there when they have ridden there.)
    If EscortStands(target, destMarkerRef, None) > 0 && EscortGoesOn(slot, agent, target, began)
        EndEscortThere(slot, agent, target, destMarkerRef, false, false, began)
    EndIf
EndFunction

Function StartEscortTargetWait(Actor target, ObjectReference destRef, String destName, Bool waitsForPlayer = true)
    {Target sandboxes at destination after escort. Waits for player arrival, times out after 6h.
    waitsForPlayer = false: nobody asked them to wait. A short hold only, and no greeting (see phase 3 in
    CheckLingeringTargets).}

    ; Dedup — if already lingering, just release
    If StorageUtil.GetIntValue(target, "Intel_LingerPhase", 0) > 0
        Core.RemoveIntelPackages(target)
        target.EvaluatePackage()
        Return
    EndIf

    ; Sandbox at destination
    Core.RemoveIntelPackages(target, false)
    ; Arrived unseen (both are moved to the destination when the walk was not watched): the sandbox is
    ; anchored on the target themselves. A sandbox around a marker that is not loaded can crash the engine
    ; (see Travel.OnArrival, same package), and with no linked ref at all it has no place.
    ObjectReference anchor = destRef
    If anchor == None || !target.Is3DLoaded()
        anchor = target
    EndIf
    PO3_SKSEFunctions.SetLinkedRef(target, anchor, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(target, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
    Utility.Wait(0.1)
    If target.Is3DLoaded()      ; (4.3: evaluated out of sight they go to their own day on the spot, see phase 3 in CheckLingeringTargets)
        target.EvaluatePackage()
    EndIf

    ; Store linger state — phase 3 = waiting at destination for player
    StorageUtil.SetIntValue(target, "Intel_LingerPhase", 3)
    StorageUtil.SetStringValue(target, "Intel_LingerDestName", destName)
    StorageUtil.SetFloatValue(target, "Intel_LingerStart", Utility.GetCurrentGameTime())
    ; For the re-link after a load (RelinkLingeringTargets).
    StorageUtil.SetFormValue(target, "Intel_LingerDestRef", destRef)
    If !waitsForPlayer
        StorageUtil.SetIntValue(target, "Intel_LingerNoGreet", 1)
    EndIf
    StorageUtil.FormListAdd(self, "Intel_LingeringTargets", target, false)

    Core.DebugMsg(target.GetDisplayName() + " waiting at " + destName + " for player (escort linger phase 3)")
    Core.RequestTick(Core.UPDATE_INTERVAL)
EndFunction

Function OnPlayerArrivedAtEscortTarget(Actor target)
    {Player arrived at destination where escort target is waiting. Narrate, then transition to normal linger.}
    String targetName = target.GetDisplayName()
    String destName = StorageUtil.GetStringValue(target, "Intel_LingerDestName")
    If destName == ""
        destName = "their destination"
    EndIf

    ; The phase is changed first. It used to change last, after the narration and a wait of a second: the
    ; monitoring pass that came in that second still found "waiting, player arrived" and greeted again.
    StorageUtil.SetIntValue(target, "Intel_LingerPhase", 1)
    StorageUtil.SetFloatValue(target, "Intel_LingerUntil", Utility.GetCurrentGameTime() + LINGER_APPROACH_MAX_HOURS / 24.0)
    ; Clean up escort-specific keys (phase 1/2 don't need them)
    StorageUtil.UnsetStringValue(target, "Intel_LingerDestName")
    StorageUtil.UnsetFloatValue(target, "Intel_LingerStart")
    StorageUtil.UnsetFormValue(target, "Intel_LingerDestRef")
    Int ledTheWay = StorageUtil.GetIntValue(target, "Intel_LingerGuide")
    StorageUtil.UnsetIntValue(target, "Intel_LingerGuide")
    Actor beside = StorageUtil.GetFormValue(target, "Intel_WaitsBeside") as Actor
    StorageUtil.UnsetFormValue(target, "Intel_WaitsBeside")

    ; Narrate so SkyrimNet generates a greeting
    If ledTheWay > 0
        Cell room = target.GetParentCell()
        If room != None && room.GetName() != ""
            destName = room.GetName()   ; the house by its own name ("Ysolda's House"), not "home" as the order had it
        EndIf
        String met = targetName + " had led " + Game.GetPlayer().GetDisplayName() + " to " + destName + ". Both are inside now."
        If ledTheWay == 1
            met = Game.GetPlayer().GetDisplayName() + " followed " + targetName + " into " + destName + ". " + targetName + " had led the way and gone in ahead. Both are inside now."
        EndIf
        Core.SendTaskNarration(target, met, Game.GetPlayer())
    ElseIf beside != None && beside.Is3DLoaded() && beside.GetDistance(target) < 2000.0
        ; 4.4: whoever brought them speaks for both (Travel.OnPlayerArrived, as with a party): one greeting, not two.
        Core.SendTransientEvent(target, Game.GetPlayer(), Game.GetPlayer().GetDisplayName() + " arrived at " + destName + " where " + targetName + " was waiting with " + beside.GetDisplayName() + ".")
    Else
        Core.SendTaskNarration(target, targetName + " noticed " + Game.GetPlayer().GetDisplayName() + " arrived at " + destName + ".", Game.GetPlayer())
    EndIf

    If Core.FollowIsPaused(target)
        ; 4.3+: they walk with the player, who is here now: they come along again.
        Core.ReleaseLinger(target)
        ClearLingerSlot(target)
        Return
    EndIf

    ; Transition to standard linger phase 1 (approach player → sandbox → release)
    Actor player = Game.GetPlayer()
    Core.RemoveIntelPackages(target, false)
    PO3_SKSEFunctions.SetLinkedRef(target, player as ObjectReference, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(target, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
    Utility.Wait(0.1)
    target.EvaluatePackage()

    Core.DebugMsg(targetName + " noticed player at " + destName + " -- switching to normal linger")
EndFunction

Function OnEscortComplete(Int slot, Actor agent, Actor target, Bool reachedDestination)
    {Once per escort: whoever saw its end has claimed it before calling this (Core.ClaimEnd).}
    If !Core.SlotHolds(slot, agent) || Core.SlotTaskTypes[slot] != "escort_target"
        Return      ; (called off while the two were set down at the place)
    EndIf
    String agentName = agent.GetDisplayName()
    String targetName = target.GetDisplayName()
    String destName = StorageUtil.GetStringValue(agent, "Intel_EscortDestName")
    If destName == ""
        destName = "their destination"
    EndIf
    If !reachedDestination
        ; Out of time on the way, or the place is lost. It was told as an escort that got there safely.
        StorageUtil.SetStringValue(agent, "Intel_Result", "gave_up")
        String told = agentName + " set out to walk " + targetName + " to " + destName + " but has not got there in all this time, and gives the errand up."
        Core.DebugMsg(told)
        If agent.Is3DLoaded() && WithThePlayer(agent)
            Core.SendTaskNarration(agent, told, Game.GetPlayer())
        Else
            Core.SendTransientEvent(agent, target, told)
        EndIf
        Core.NotifyPlayer(agentName + " could not get " + targetName + " to " + destName)
        If IntelEngine_Meet.GoesOn(slot, agent, None, agentName + " set out with " + targetName + " and did not get as far as " + destName + " with them in all that time.")
            Core.ReleaseLinger(target)
            Return
        EndIf
        Core.ClearSlotRestoreFollower(slot, agent)
        Core.ReleaseLinger(agent)
        Core.ReleaseLinger(target)
        StorageUtil.SetFloatValue(agent, "Intel_TaskCooldown", Utility.GetCurrentRealTime())
        Return
    EndIf
    StorageUtil.SetStringValue(agent, "Intel_Result", "success")
    Core.DebugMsg(agentName + " escorted " + targetName + " to " + destName)

    Int shouldWaitVal = StorageUtil.GetIntValue(agent, "Intel_EscortShouldWait")

    ; Release target alias and clean up accompany tracking (they stay at the place from here on: held for that first)
    HoldForTheWait(target)
    ReferenceAlias targetAlias = Core.GetTargetAlias(slot)
    If targetAlias
        targetAlias.Clear()
    EndIf
    If shouldWaitVal != 1
        ; Walked home, or out of danger: to stay. (Olava, walked home, went back to trailing the player for good, 2026-11-18.)
        Core.EndCasualFollow(target)
        Core.ResumeFollow(target)
    EndIf

    ; Check if player is already at the destination
    Actor player = Game.GetPlayer()
    Bool playerPresent = (target.GetParentCell() == player.GetParentCell())

    If shouldWaitVal == 1 && !playerPresent
        ; Player not here — target waits at destination for player arrival
        ObjectReference destRef = StorageUtil.GetFormValue(agent, "Intel_ReturnMarker") as ObjectReference
        StartEscortTargetWait(target, destRef, destName)
    Else
        ; Player already here or no wait requested — sandbox briefly before releasing.
        ; This prevents the target from instantly teleporting home (child NPC AI, follow-parent packages)
        ; by keeping the sandbox package active until the normal linger system releases them.
        ObjectReference destRef = StorageUtil.GetFormValue(agent, "Intel_ReturnMarker") as ObjectReference
        If destRef == None
            destRef = target  ; sandbox where they are
        EndIf
        ; No wait requested: the brief hold this comment speaks of, not the six-hour wait with a greeting
        ; for the player that everyone got.
        StartEscortTargetWait(target, destRef, destName, shouldWaitVal == 1)
    EndIf

    ; Narrate
    If agent.Is3DLoaded() && playerPresent
        Core.SendTaskNarration(agent, agentName + " escorted " + targetName + " to " + destName + " safely.", player)
    Else
        Core.SendTransientEvent(agent, target, agentName + " escorted " + targetName + " safely to " + destName + ".")
    EndIf

    Core.NotifyPlayer(agentName + " escorted " + targetName + " to " + destName)
    If IntelEngine_Meet.GoesOn(slot, agent, target)
        Return      ; 4.4: they are to meet the player after it, here or somewhere else: that is where they are now, or on the way to
    EndIf

    ; Clean up agent — resumes normal AI (no return to player needed)
    ; (Read before the slot's end wipes it, as for a guide: who is of the player's party goes on following them.)
    Bool party = Core.FollowIsPaused(agent) || Core.IsFollowingPlayer(agent) || IntelEngine.StoryPartyHeld(agent)
    Bool stays = playerPresent && !party && agent.Is3DLoaded() && WithThePlayer(agent) && Core.SlotHolds(slot, agent)
    If stays
        Core.StayWhereTheyAre(agent, 0)         ; (not waited for while the slot is still theirs: StartTargetLinger sees to that)
        StorageUtil.SetIntValue(agent, "Intel_StaysOn", 1)      ; (Core.ReleaseAgent leaves that on them)
    EndIf
    Core.ClearSlotRestoreFollower(slot, agent)
    StorageUtil.UnsetIntValue(agent, "Intel_StaysOn")
    If stays && Core.FindSlotByActor(agent) < 0
        ; 4.3: they brought somebody to where the player is, and have a word to say about it: a while at the player's side, as
        ; a guide stays. Let go on the spot, they were out at the door again before that word was spoken (Ysolda, test game, 2026-12-23).
        StartTargetLinger(agent, player)
    Else
        ; "Normal AI" brings home whoever has a routine. One who has none (see OnReturnedWithTarget) stayed at
        ; the escort's destination for good: they are walked home.
        Core.ReleaseLinger(agent)
    EndIf
    StorageUtil.SetFloatValue(agent, "Intel_TaskCooldown", Utility.GetCurrentRealTime())
EndFunction

; =============================================================================
; MESSAGE DELIVERY STATE MACHINE
; =============================================================================

Function HandleMessageState(Int slot, Actor agent, Int taskState)
    Actor target = StorageUtil.GetFormValue(agent, "Intel_TargetNPC") as Actor

    ; (Disabled counts as gone, see HandleFetchState. Not on the way back: the message has been delivered,
    ; and the return only needs the agent.)
    If taskState == 3 && (IntelEngine_Invite.Invites(agent) || StorageUtil.GetIntValue(agent, "Intel_TradeOffer") > 0)
        CheckDeliveryReturnArrival(slot, agent)     ; (4.4: whatever became of the last one asked, the others' answers are brought back)
        Return
    EndIf
    If target == None || target.IsDead() || (target.IsDisabled() && taskState != 3)
        Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
        If BeingReleased(slot, agent, "deliver_message") || IntelEngine_Invite.CameToNothing(slot, agent, "was not to be found", began) || !SameErrand(slot, agent, began)
            Return
        EndIf
        Core.NotifyPlayer(agent.GetDisplayName() + " could not find the recipient")
        Core.ClearSlot(slot, true)
        Core.ReleaseLinger(agent)
        Return
    EndIf

    If taskState == 1
        ; Traveling to target — natural pathfinding
        If CheckDeparture(slot, agent)
            Return
        EndIf
        CheckArrivalAtTarget(slot, agent, target)

    ElseIf taskState == Core.STATE_AT_TARGET
        ; At target — brief interaction before delivering
        HandleAtTarget_Message(slot, agent, target)

    ElseIf taskState == 3
        ; Returning to player after delivering
        CheckDeliveryReturnArrival(slot, agent)
    EndIf
EndFunction

Function HandleAtTarget_Message(Int slot, Actor agent, Actor target)
    If Core.SlotStates[slot] != Core.STATE_AT_TARGET || StorageUtil.GetFormValue(agent, "Intel_TargetNPC") != target as Form
        Return      ; (as in HandleAtTarget: another message by now was told to whom the one before was for)
    EndIf
    Int remaining = StorageUtil.GetIntValue(agent, "Intel_InteractCyclesRemaining")
    remaining -= 1
    StorageUtil.SetIntValue(agent, "Intel_InteractCyclesRemaining", remaining)

    If remaining > 0
        ; Still in conversation — wait
        Return
    EndIf

    ; Interaction done — deliver the message
    OnArrivedToDeliver(slot, agent, target)
EndFunction

Actor Function SenderMeant(String said, Actor akAgent)
    {4.3: who sent a message, by the name an order gives: the player, or somebody there is. None: nobody was named, or
    the name is nobody's here (it is told on as it was written).}
    If said == "" || IntelEngine.IsNoneWord(said)
        Return None
    EndIf
    Actor player = Game.GetPlayer()
    If said == player.GetDisplayName() || said == "player" || said == "me"
        Return player
    EndIf
    Return IntelEngine_Speech.MessageRecipient(said, akAgent)
EndFunction

Actor Function MessageFor(Actor akAgent, String targetName, Actor akSender, Actor akRecipient = None)
    {4.3: whom a message is for; None when nobody goes (it was said why). A whole name is that person, "the jarl" the one
    of the hold it is said in, "the jarl of Riften" that hold's. Several it could be: the messenger asks, and nobody
    sets off to whoever happens to be nearer. (IntelEngine_Speech.MessageRecipient; everybody else is still looked up
    as before: a wrong person fetched can be sent home again, a word in the wrong ear stays there.)}
    Actor player = Game.GetPlayer()
    If akRecipient != None
        Return akRecipient
    EndIf
    If targetName == player.GetDisplayName()
        Return player
    EndIf
    Actor found = IntelEngine_Speech.MessageRecipient(targetName, akAgent)
    If found != None
        Return found
    EndIf
    String doubt = IntelEngine_Speech.RecipientDoubt(targetName)
    If doubt == ""
        Core.DebugMsg("DeliverMessage: recipient '" + targetName + "' was not found")
        Core.NotifyPlayer(UnresolvedTargetLine(akAgent, targetName))
        Return None
    EndIf
    Core.DebugMsg("DeliverMessage: recipient '" + targetName + "' could be " + doubt)
    If akSender == player
        Core.TellFailure(akAgent, akAgent.GetDisplayName() + " was asked to take a message to " + targetName + " and has not set off: it is not clear who is meant, " + doubt + ". " + akAgent.GetDisplayName() + " asks which one.", player)
    Else
        Core.NotifyPlayer(akAgent.GetDisplayName() + " cannot tell who is meant by " + targetName + ": " + doubt + ".")
    EndIf
    Return None
EndFunction

Function OnArrivedToDeliver(Int slot, Actor agent, Actor target)
    {The one place where a message is handed over. The tick, the arrival at close range and the deadline can all lead
    here for one arrival, and any call into another script lets the next one in: the slot was marked only after the
    first such call, so two of them could tell it twice. The plugin decides in one step (MessageHanded).
    4.4: everything of the message is read at once, before any call. An errand given to the messenger in the middle of it is left
    alone; the message is told all the same, to whom and as it was meant.}
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)      ; whose message this is (SameErrand)
    ; The slot stays reserved while a line, question or return is arranged. If someone
    ; sent the messenger on another errand during that time, only retire this reservation.
    If FinishDelivery(slot, agent, target, began) && began >= 0.0
        Float nowOn = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
        If nowOn >= 0.0 && nowOn != began
            Core.RetireDelivery(slot, agent, target, nowOn)
        EndIf
    EndIf
EndFunction

Bool Function FinishDelivery(Int slot, Actor agent, Actor target, Float began)
    ; Only the handler that marked the slot can give it back. Duplicate callbacks do nothing.
    String msgContent = StorageUtil.GetStringValue(agent, "Intel_Message")
    String question = StorageUtil.GetStringValue(agent, "Intel_MessageQuestion")
    Int ticket = StorageUtil.GetIntValue(agent, "Intel_MessageTicket")
    Actor sender = StorageUtil.GetFormValue(agent, "Intel_MessageFrom") as Actor
    String senderName = StorageUtil.GetStringValue(agent, "Intel_MessageFromName")
    String meetLoc = StorageUtil.GetStringValue(agent, "Intel_DeliveryMeetLocation")
    String meetTimeStr = StorageUtil.GetStringValue(agent, "Intel_DeliveryMeetTime")
    If msgContent == ""
        ; Come too late: the errand is over and its words are cleared away.
        Core.DebugMsg(agent.GetDisplayName() + " has no message to deliver (any more)")
        If Core.FindSlotByAgent(agent) == slot && Core.SlotStates[slot] != 0
            Core.ClearSlot(slot, true)
            Core.ReleaseLinger(agent)
        EndIf
        Return false
    EndIf
    Actor player = Game.GetPlayer()
    Bool asks = question != "" && !IntelEngine.IsNoneWord(question)
    If !asks
        question = ""
    EndIf
    ; The player saw it only if the recipient is where the player is, and the messenger got there in view.
    ; Asking only where the messenger is took "the messenger lives in this inn and is already back" for
    ; "the player saw the delivery": no way back, no report, and the handover narrated as if in the room.
    Bool playerPresent = WithThePlayer(agent) && WithThePlayer(target) && StorageUtil.GetIntValue(agent, "Intel_ArrivedUnseen") != 1

    ; From here on they know it: a memory of the recipient's own (who came, from whom, what was said, where), one of the
    ; messenger's when it happened out of hearing, and what the director plans with. Nobody else's.
    String awaited = question
    Bool invited = IntelEngine_Invite.Invites(agent, began)
    If invited
        awaited = ""        ; (4.4: their yes or no is kept by itself)
    EndIf
    Int offer = StorageUtil.GetIntValue(agent, "Intel_TradeOffer")
    String quote = ""
    If offer > 0
        ; A long scene or a missed appointment cannot manufacture a negotiation.
        If !SameErrand(slot, agent, began) || Core.SlotStates[slot] != Core.STATE_AT_TARGET
            Return false
        EndIf
        Bool fighting = target.IsInCombat() || agent.IsInCombat()
        Bool resting = target.GetCurrentScene() != None || target.GetSleepState() > 0
        Bool busy = fighting || resting
        If !busy && (agent.Is3DLoaded() || target.Is3DLoaded())
            busy = !agent.Is3DLoaded() || !target.Is3DLoaded() || agent.GetDistance(target) > 450.0
        EndIf
        If busy
            If resting && !fighting
                ; Wait through sleep or a scripted scene. Read the offer's deadline once, not every tick.
                Float nowDay = Utility.GetCurrentGameTime()
                Float waitUntil = StorageUtil.GetFloatValue(agent, "Intel_TradeUntil")
                If waitUntil <= 0.0
                    Float expiry = IntelEngine_Speech.ParleyLine(offer, target, StorageUtil.GetIntValue(agent, "Intel_TradeTerms"), 3, question, "") as Float
                    waitUntil = nowDay + 0.5
                    If expiry < waitUntil
                        waitUntil = expiry
                    EndIf
                    If !SameErrand(slot, agent, began)
                        Return false
                    EndIf
                    StorageUtil.SetFloatValue(agent, "Intel_TradeUntil", waitUntil)
                    If waitUntil > nowDay
                        Core.SetSlotDeadline(slot, waitUntil)
                    EndIf
                EndIf
                If nowDay < waitUntil
                    Return false
                EndIf
            Else
                Int pauses = StorageUtil.GetIntValue(agent, "Intel_TradeWait")
                If pauses < 6 && SameErrand(slot, agent, began)
                    StorageUtil.SetIntValue(agent, "Intel_TradeWait", pauses + 1)
                    Return false
                EndIf
            EndIf
        Else
            quote = IntelEngine_Speech.ParleyLine(offer, target, StorageUtil.GetIntValue(agent, "Intel_TradeTerms"), 1, question, "")
        EndIf
        If quote == ""
            If Core.ClaimCurrentEnd(slot, agent, "deliver_message", began) && SameErrand(slot, agent, began)
                StorageUtil.SetStringValue(agent, "Intel_Result", "No terms obtained")
                Core.RemoveIntelPackages(agent)
                If SameErrand(slot, agent, began)
                    BeginDeliveryReturn(slot, agent)
                EndIf
                Return true
            EndIf
            Return false
        EndIf
        If !SameErrand(slot, agent, began) || Core.SlotStates[slot] != Core.STATE_AT_TARGET
            Return false
        EndIf
    EndIf
    Int handed = IntelEngine_Speech.MessageHanded(ticket, agent, target, sender, senderName, msgContent, awaited, playerPresent)
    If handed == 0
        Core.DebugMsg(agent.GetDisplayName() + " is already telling " + target.GetDisplayName() + " (the same arrival reported twice)")
        Return false
    EndIf

    Bool claimed = SameErrand(slot, agent, began)
    If claimed
        ; Immediately mark slot inactive so the 0.5s monitoring loop doesn't re-enter
        ; during waits below. BeginDeliveryReturn or ClearSlotRestoreFollower does full cleanup.
        Core.MarkSlotProcessing(slot, agent)

        Core.DebugMsg(agent.GetDisplayName() + " delivering message to " + target.GetDisplayName())
    EndIf

    ; Remove travel packages (done traveling to target)
    If SameErrand(slot, agent, began)
        Core.RemoveIntelPackages(agent)
        If SameErrand(slot, agent, began)
            PO3_SKSEFunctions.SetLinkedRef(agent, None, Core.IntelEngine_TravelTarget)
        Else
            Core.TakeOffLate(agent)     ; (whatever has their place has its own walk again)
        EndIf
    EndIf

    If offer > 0 && SameErrand(slot, agent, began)
        ; Save the precise answer before any narration or round trip. No second model can change the price.
        StorageUtil.SetStringValue(agent, "Intel_MessageAnswer", quote)
        StorageUtil.SetStringValue(agent, "Intel_Result", "Bringing terms back")
        StorageUtil.UnsetIntValue(agent, "Intel_ArrivedUnseen")
        IntelEngine_Speech.MessageAnswered(agent, quote)
        If playerPresent && handed != 2
            IntelEngine_Speech.MessageSaid(target, agent, agent.GetDisplayName() + " asked " + target.GetDisplayName() + " about a trade. " + target.GetDisplayName() + " replied: " + quote)
        EndIf
        If SameErrand(slot, agent, began)
            BeginDeliveryReturn(slot, agent)
        EndIf
        Return claimed
    EndIf
    If handed == 2
        ; It was handed over before (a game loaded in between, an arrival noticed late): nothing is said a second time and
        ; nothing arranged again, only the way back is left.
        If !SameErrand(slot, agent, began)
            Return claimed
        EndIf
        StorageUtil.UnsetIntValue(agent, "Intel_ArrivedUnseen")
        StorageUtil.SetStringValue(agent, "Intel_Result", "delivered")
        If IntelEngine_Invite.Asked(agent, target, false, began) && IntelEngine_Invite.Next(slot, agent, "", began)
            Return claimed      ; (4.4: a round of invitations goes on to the next of them)
        EndIf
        If SameErrand(slot, agent, began)
            BeginDeliveryReturn(slot, agent)
        EndIf
        Return claimed
    EndIf

    ; If the message included a meeting request, schedule it now
    Core.DebugMsg("Delivery meet check: loc='" + meetLoc + "' time='" + meetTimeStr + "'")
    If !IntelEngine.IsNoneWord(meetLoc) && !IntelEngine.IsNoneWord(meetTimeStr)
        If Core.Schedule != None
            Core.DebugMsg("Scheduling meeting for " + target.GetDisplayName() + " at " + meetLoc + " " + meetTimeStr)
            Bool scheduled = Core.Schedule.ScheduleMeeting(target, meetLoc, meetTimeStr)
            If scheduled
                Core.DebugMsg("Scheduled meeting for " + target.GetDisplayName() + " at " + meetLoc + " " + meetTimeStr)
                IntelEngine_Speech.MessageMeeting(ticket, meetLoc + ", " + meetTimeStr)
            Else
                Core.DebugMsg("Failed to schedule meeting for " + target.GetDisplayName())
            EndIf
        Else
            Core.DebugMsg("Delivery meet: Core.Schedule is None!")
        EndIf
    Else
        Core.DebugMsg("Delivery meet: skipped (loc='" + meetLoc + "' time='" + meetTimeStr + "')")
    EndIf

    ; Clean up meeting data (4.4: this message's, and not what another errand has brought with it by now)
    If SameErrand(slot, agent, began)
        StorageUtil.UnsetStringValue(agent, "Intel_DeliveryMeetLocation")
        StorageUtil.UnsetStringValue(agent, "Intel_DeliveryMeetTime")
        StorageUtil.UnsetIntValue(agent, "Intel_ArrivedUnseen")
    EndIf

    ; Deliver the message — narration depends on player proximity
    String agentName = agent.GetDisplayName()
    String targetName = target.GetDisplayName()

    String asked = ""
    If asks && question != msgContent
        asked = ", and asked, for " + player.GetDisplayName() + ": \"" + question + "\""
    ElseIf asks
        asked = ", a question from " + player.GetDisplayName() + " whose answer is to be taken back"
    EndIf
    If playerPresent
        ; Player is here — full narration to target
        If !invited
            Core.NotifyPlayer(agentName + " delivered the message")
        EndIf
        agent.SetLookAt(target)
        target.SetLookAt(agent)
        Utility.Wait(0.5)
        String fromWhom = ""
        If senderName != "" && !asks
            fromWhom = " from " + senderName
        EndIf
        String handover = agentName + " found " + targetName + " and delivered a message" + fromWhom + ": \"" + msgContent + "\"" + asked
        ; Said to them, not to the room: whoever else stands there learns what the recipient says to it and no more. (A
        ; SkyrimNet that cannot keep an event to a few people narrates it as before.)
        ; (4.4: whoever is invited answers for themselves, and says it when they have made up their mind: IntelEngine_Invite.)
        ; Called off or sent elsewhere in that half second: nobody waits for a yes or a no any more, and none is asked for.
        If invited
            IntelEngine_Invite.Asked(agent, target, true, began)
        ElseIf !IntelEngine_Speech.MessageSaid(target, agent, handover)
            Core.SendTaskNarration(target, handover, agent)
        EndIf
        ; Heard live: the answer is given where the player hears it, nothing to bring back.
        If SameErrand(slot, agent, began)
            StorageUtil.UnsetStringValue(agent, "Intel_MessageQuestion")
        EndIf
    ElseIf asks && SameErrand(slot, agent, began)
        ; A4: the recipient's answer, from one model call; collected on the way back (CheckDeliveryReturnArrival).
        If invited
            IntelEngine_Invite.Asked(agent, target, false, began)       ; (4.4: one of several who are invited: a yes or a no of their own)
        Else
            Int answerStamp = IntelEngine_Speech.AskForAnswer(target, agent, question, msgContent)
            If SameErrand(slot, agent, began)
                StorageUtil.SetIntValue(agent, "Intel_AnswerStamp", answerStamp)
            EndIf
        EndIf
    EndIf

    ; 4.4: the message is told, and nothing of that is taken back. What is left is the messenger's own way, and only if they have not
    ; been given something else as it was said.
    If !SameErrand(slot, agent, began)
        Return claimed
    EndIf
    StorageUtil.SetStringValue(agent, "Intel_Result", "delivered")

    If playerPresent
        ; Player witnessed the delivery — nothing to report. Wait for the scene
        ; to play out before clearing so the narration isn't cut short.
        Utility.Wait(3.0)
        If !SameErrand(slot, agent, began) || IntelEngine_Invite.Next(slot, agent, "", began)
            Return claimed
        EndIf
        Bool answersToCome = IntelEngine_Invite.Invites(agent, began)
        If !SameErrand(slot, agent, began)      ; (asked last: each of those calls lets another order in)
            Return claimed
        EndIf
        If answersToCome
            BeginDeliveryReturn(slot, agent)        ; (4.4: beside the player until the last of them has answered)
            Return claimed
        EndIf
        Core.ClearSlotRestoreFollower(slot, agent)
        Float ended = Utility.GetCurrentRealTime()
        If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) < 0.0
            StorageUtil.SetFloatValue(agent, "Intel_TaskCooldown", ended)
            Core.ReleaseLinger(agent)
        EndIf
    Else
        ; Player absent — follower must walk back naturally.
        ; Instant ClearSlotRestoreFollower would trigger follower-framework teleport.
        If IntelEngine_Invite.Next(slot, agent, "", began)
            Return claimed
        EndIf
        If !invited
            Core.NotifyPlayer(agentName + " delivered a message to " + targetName + " and is heading back")
        EndIf
        If SameErrand(slot, agent, began)       ; (once more: what follows reads the stamp anew)
            BeginDeliveryReturn(slot, agent)
        EndIf
    EndIf
    Return claimed
EndFunction

Bool Function DeliverNext(Int slot, Actor agent, Actor target, String msgContent, String question)
    {4.4. The same errand goes on to the next of several who are asked for the player (IntelEngine_Invite): from here the way to them is that of any
    message (DeliverMessageFrom). Whatever takes the errand's place meanwhile is left alone. True: seen to, whatever came of it.}
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    If !SameErrand(slot, agent, began)
        Return true
    EndIf
    String name = target.GetDisplayName()
    Int speed = 1
    If agent.GetParentCell() == Game.GetPlayer().GetParentCell()
        speed = 0
    EndIf
    Core.RemoveIntelPackages(agent, false)
    Core.UnlockHomeForTask(agent, target)
    If !SameErrand(slot, agent, began)
        Return true
    EndIf
    StorageUtil.SetFormValue(agent, "Intel_TargetNPC", target)
    StorageUtil.SetFormValue(agent, "Intel_DestMarker", target)
    StorageUtil.UnsetFormValue(agent, "Intel_ReturnMarker")
    StorageUtil.SetStringValue(agent, "Intel_Message", msgContent)
    StorageUtil.SetStringValue(agent, "Intel_MessageQuestion", question)
    StorageUtil.SetIntValue(agent, "Intel_MessageTicket", IntelEngine_Speech.NewMessageErrand())
    StorageUtil.UnsetIntValue(agent, "Intel_InteractCyclesRemaining")
    StorageUtil.UnsetIntValue(agent, "Intel_ArrivedUnseen")
    StorageUtil.UnsetStringValue(agent, "Intel_Result")
    StorageUtil.SetStringValue(agent, "Intel_Target", name)
    String[] goals = Core.SlotTargetNames
    goals[slot] = name
    ReferenceAlias targetAlias = Core.GetTargetAlias(slot)
    If targetAlias
        targetAlias.ForceRefTo(target)
    EndIf
    ; (Handing over a message has state 0, and a walk is only put on somebody who is on a task: it is one again from here.)
    ProtectDeparture(agent)
    Core.SetSlotState(slot, agent, 1)
    If !Core.SetsOut(slot, agent, began, target, speed)
        If SameErrand(slot, agent, began)
            SetOffDone(agent)
        EndIf
        Return true
    EndIf
    Core.SetSlotSpeed(slot, agent, speed)
    Core.InitializeStuckTrackingForSlot(slot, agent)
    Core.InitializeDepartureTracking(slot, agent)
    Core.InitOffScreenTracking(slot, agent, target)
    SetDistanceBasedDeadline(slot, agent, target, true)
    If !SameErrand(slot, agent, began)
        Core.TakeOffLate(agent)
        Core.UndoLateStart(agent)
        Return true
    EndIf
    Core.DebugMsg(agent.GetDisplayName() + " goes on to ask " + name)       ; (the task list shows it: no notice for each of them)
    IntelEngine.ArmProximityArrival(slot, agent as ObjectReference, target as ObjectReference, Self, "IntelEngine_NPCTasks", "OnProximityArrived")
    SetOffDone(agent)
    Return true
EndFunction

Function TellInvited(Actor agent, Float began)
    {4.4. The messenger of several invitations tells the player who comes and who does not, all of them at once.}
    If !IntelEngine_Invite.Invites(agent)
        Return
    EndIf
    If WithThePlayer(agent)
        Actor player = Game.GetPlayer()
        Core.RemoveIntelPackages(agent, false)
        If !IntelEngine_Invite.Invites(agent, began)
            Return
        EndIf
        PO3_SKSEFunctions.SetLinkedRef(agent, player as ObjectReference, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(agent, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
        agent.EvaluatePackage()
        agent.SetLookAt(player)
        Utility.Wait(0.5)
    EndIf
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    String told = IntelEngine_Invite.Report(agent)
    If told == ""
        Return
    EndIf
    If WithThePlayer(agent)
        Core.SendTaskNarration(agent, told, Game.GetPlayer())
        Utility.Wait(2.0)
    Else
        Core.NotifyPlayer(told)
    EndIf
EndFunction

Bool Function InviteOthers(Actor akAgent, String people, String place = "none", String meetTime = "none", String occasion = "none", String taskOrigin = "SkyrimNet dialogue action")
    {4.4. "Ask Maren, Orvald and the steward of Riften to meet me at the old mill tomorrow evening": each is asked and answers for themselves
    (IntelEngine_Invite).}
    Return IntelEngine_Invite.Invite(akAgent, people, place, meetTime, occasion, taskOrigin)
EndFunction

; -----------------------------------------------------------------------------
; DELIVERY RETURN (agent returns to player after delivering)
; -----------------------------------------------------------------------------

Function BeginDeliveryReturn(Int slot, Actor agent)
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)      ; (first: whose way back this is, SameErrand)
    Actor player = Game.GetPlayer()
    ObjectReference returnMarker = player
    If !SameErrand(slot, agent, began)
        Return
    EndIf
    StorageUtil.SetFormValue(agent, "Intel_ReturnMarker", returnMarker)

    PO3_SKSEFunctions.SetLinkedRef(agent, returnMarker, Core.IntelEngine_TravelTarget)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Core.TakeOffLate(agent)
        Core.UndoLateStart(agent)
        Return
    EndIf
    ActorUtil.AddPackageOverride(agent, Core.TravelPackage_Jog, Core.PRIORITY_TRAVEL, 1)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Core.TakeOffLate(agent)
        Core.UndoLateStart(agent)
        Return
    EndIf
    Core.SetSlotSpeed(slot, agent, 1)   ; the slot's speed is the package that is on them (jog)
    Utility.Wait(0.1)
    If !SameErrand(slot, agent, began)
        Core.TakeOffLate(agent)
        Core.UndoLateStart(agent)
        Return
    EndIf
    agent.EvaluatePackage()
    If !SameErrand(slot, agent, began)
        Core.TakeOffLate(agent)
        Return
    EndIf

    Core.SetSlotState(slot, agent, 3)  ; returning
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    TimeForNextLeg(slot, agent, player)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf
    Core.InitializeStuckTrackingForSlot(slot, agent)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return
    EndIf

    ; Re-arm proximity on agent→player for the delivery return trip.
    IntelEngine.ArmProximityArrival(slot, agent as ObjectReference, player as ObjectReference, Self, "IntelEngine_NPCTasks", "OnProximityArrived")

    ; The slot was marked "being processed" during the delivery. If this was the only task, the update loop
    ; saw nothing active meanwhile and did not ask for another tick: the way back was never monitored, and
    ; the agent stood at the player with the task still open.
    Core.RequestTick(Core.UPDATE_INTERVAL)

    Core.DebugMsg(agent.GetDisplayName() + " returning to player after delivery")
EndFunction

Function CheckDeliveryReturnArrival(Int slot, Actor agent)
    Float trip = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    Actor player = Game.GetPlayer()
    CollectAnswer(agent)
    If StorageUtil.GetIntValue(agent, "Intel_RoadStops", 0) == -3 && Core.CheckWaypointArrival(slot, agent, player)
        Return
    EndIf

    If agent.Is3DLoaded() && player.Is3DLoaded()
        Float dist = agent.GetDistance(player)
        If dist <= IntelEngine.GetArrivalThreshold(agent, player as ObjectReference)
            OnReturnedFromDelivery(slot, agent)
        Else
            CheckIfStuck(slot, agent)
        EndIf
        Return
    EndIf

    ; Off-screen: same cell as player = arrived
    If agent.GetParentCell() == player.GetParentCell()
        OnReturnedFromDelivery(slot, agent)
    Else
        ApproachOnReturn(slot, agent, player, trip)
    EndIf
EndFunction

Function ApproachOnReturn(Int slot, Actor agent, ObjectReference goal, Float began)
    ; Use the regular unseen approach to the player's door, with its world, lock and visibility checks.
    ; Time alone is never evidence that a report was given. A later look must actually find the agent here.
    Float eta = StorageUtil.GetFloatValue(agent, "Intel_OffscreenArrival", 0.0)
    If eta > 0.0 && goal && !agent.Is3DLoaded() && eta <= Utility.GetCurrentGameTime() \
            && Core.SameWaypointOrder(slot, agent, began, 3, goal, None)
        Core.HandleOffScreenTravel(slot, agent, goal, began)
    EndIf
EndFunction

Function CollectAnswer(Actor agent, Int waitSeconds = 0)
    {A4: takes the recipient's answer once it has come (memories for both), waiting up to waitSeconds for it. Nothing
    is invented: a request that came to nothing leaves no answer.}
    Int stamp = StorageUtil.GetIntValue(agent, "Intel_AnswerStamp")
    If stamp <= 0
        Return
    EndIf
    String answer = IntelEngine_Speech.TakeAnswer(agent, stamp)
    While answer == "" && waitSeconds > 0
        Utility.Wait(1.0)
        waitSeconds -= 1
        answer = IntelEngine_Speech.TakeAnswer(agent, stamp)
    EndWhile
    If answer == ""
        Return          ; still awaited
    EndIf
    StorageUtil.UnsetIntValue(agent, "Intel_AnswerStamp")
    If answer == "-"
        Core.DebugMsg(agent.GetDisplayName() + ": no answer came to bring back")
        Return
    EndIf
    StorageUtil.SetStringValue(agent, "Intel_MessageAnswer", answer)
    ; 4.3: kept with the message, and remembered by the two of them. Below: an errand whose message was handed over by an
    ; older version.
    If IntelEngine_Speech.MessageAnswered(agent, answer)
        Return
    EndIf
    Actor target = StorageUtil.GetFormValue(agent, "Intel_TargetNPC") as Actor
    String playerName = Game.GetPlayer().GetDisplayName()
    If target != None
        String targetName = target.GetDisplayName()
        Core.SendPersistentMemory(target, agent, targetName + " gave " + agent.GetDisplayName() + " an answer to take back to " + playerName + ": \"" + answer + "\"")
        Core.SendPersistentMemory(agent, target, targetName + " answered " + playerName + "'s question: \"" + answer + "\"")
    EndIf
EndFunction

Bool Function WithThePlayer(Actor who)
    {In the player's cell, or (out of doors, where a cell's border runs through every street) loaded and within talking
    reach. The cell alone was asked, and an answer brought back across such a border was dropped, and a message handed
    over two steps from the player was told to nobody's ears.}
    Actor player = Game.GetPlayer()
    Return who.GetParentCell() == player.GetParentCell() || (who.Is3DLoaded() && player.Is3DLoaded() && who.GetDistance(player) <= 1500.0)
EndFunction

Function OnReturnedFromDelivery(Int slot, Actor agent)
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    If IntelEngine_Invite.StillWaits(agent)
        Return
    EndIf
    ; Once (Core.ClaimEnd): no other look re-enters during the calls and waits below, and none that saw the return in the
    ; same moment tells it again. ClearSlotRestoreFollower does the full cleanup.
    If !Core.ClaimCurrentEnd(slot, agent, "deliver_message", began)
        Return
    EndIf

    String targetName = Core.SlotTargetNames[slot]
    String agentName = agent.GetDisplayName()
    Actor player = Game.GetPlayer()
    Bool playerPresent = WithThePlayer(agent)
    Bool invited = IntelEngine_Invite.Invites(agent, began)
    Int mandate = StorageUtil.GetIntValue(agent, "Intel_TradeOffer")
    If mandate > 0 && SameErrand(slot, agent, began)
        Actor leader = StorageUtil.GetFormValue(agent, "Intel_TargetNPC") as Actor
        String brought = StorageUtil.GetStringValue(agent, "Intel_MessageAnswer")
        String report = agentName + " returned without terms from " + targetName + ". No agreement was made."
        String notice = ""
        If brought != ""
            report = agentName + " brought this reply from " + targetName + ": " + brought
            If !leader || IntelEngine_Speech.ParleyLine(mandate, leader, StorageUtil.GetIntValue(agent, "Intel_TradeTerms"), 2, StorageUtil.GetStringValue(agent, "Intel_MessageQuestion"), brought) == ""
                report += " Those terms are no longer confirmed."
            Else
                notice = " Review the unsigned terms in Politics."
            EndIf
        EndIf
        If playerPresent && SameErrand(slot, agent, began)
            String givenAnswer = report
            report += notice
            Core.NotifyPlayer(report)
            Core.SendNarrationApart(agent, givenAnswer, player, agentName + " came back to speak privately about trade.")
        EndIf
    ElseIf invited && SameErrand(slot, agent, began)
        TellInvited(agent, began)
    EndIf
    If !SameErrand(slot, agent, began)
        ; Sent on something else meanwhile. That has a place of its own by now, and this one's is given back: nothing else of theirs is touched.
        Core.RetireDelivery(slot, agent, Core.GetTargetAlias(slot).GetActorReference(), StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0))
        Return
    EndIf
    If invited || mandate > 0
        StorageUtil.UnsetStringValue(agent, "Intel_MessageQuestion")
        Core.ClearSlotRestoreFollower(slot, agent)
        Float ended = Utility.GetCurrentRealTime()
        If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) < 0.0
            StorageUtil.SetFloatValue(agent, "Intel_TaskCooldown", ended)
            Core.ReleaseLinger(agent)
        EndIf
        Return
    EndIf

    ; A4: a question's answer is told on return whatever "report back" says (it is what the errand was for). An answer
    ; still on its way is waited for a few seconds at most; none at all is said as such.
    String question = StorageUtil.GetStringValue(agent, "Intel_MessageQuestion")
    Bool asks = question != "" && !IntelEngine.IsNoneWord(question)
    If asks
        CollectAnswer(agent, 2)   ; (the shared monitoring tick waits meanwhile: two seconds at most)
    EndIf
    String answer = StorageUtil.GetStringValue(agent, "Intel_MessageAnswer")
    StorageUtil.UnsetStringValue(agent, "Intel_MessageQuestion")
    StorageUtil.UnsetStringValue(agent, "Intel_MessageAnswer")
    StorageUtil.UnsetIntValue(agent, "Intel_AnswerStamp")
    If asks && playerPresent
        Core.RemoveIntelPackages(agent, false)
        PO3_SKSEFunctions.SetLinkedRef(agent, player as ObjectReference, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(agent, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
        agent.EvaluatePackage()
        agent.SetLookAt(player)
        Utility.Wait(0.5)
        If answer != ""
            Core.SendTaskNarration(agent, agentName + " came back from " + targetName + " with the answer to " + player.GetDisplayName() + "'s question \"" + question + "\". " + targetName + " said: \"" + answer + "\"", player)
        Else
            Core.SendTaskNarration(agent, agentName + " came back from " + targetName + ", who heard the question \"" + question + "\", but brings no answer back.", player)
        EndIf
        Utility.Wait(2.0)
    ElseIf playerPresent && StorageUtil.GetIntValue(player, "Intel_DeliveryReportBack") == 1
        ; Stop travel and sandbox near player so agent doesn't walk away
        Core.RemoveIntelPackages(agent, false)
        PO3_SKSEFunctions.SetLinkedRef(agent, player as ObjectReference, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(agent, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
        agent.EvaluatePackage()

        agent.SetLookAt(player)
        Utility.Wait(0.5)
        Core.SendTaskNarration(agent, agentName + " returned after delivering a message to " + targetName + " and wants to report back.", player)
        ; Give SkyrimNet time to process the narration before clearing packages
        Utility.Wait(2.0)
    EndIf

    Core.NotifyPlayer(agentName + " returned from delivering message to " + targetName)

    Core.ClearSlotRestoreFollower(slot, agent)
    Core.ReleaseLinger(agent)   ; see OnReturnedWithTarget: one with no routine of their own is walked home
    StorageUtil.SetFloatValue(agent, "Intel_TaskCooldown", Utility.GetCurrentRealTime())
EndFunction

; =============================================================================
; SEARCH FOR ACTOR STATE MACHINE
; =============================================================================

Function HandleSearchState(Int slot, Actor agent, Int taskState, Float began)
    Actor target = StorageUtil.GetFormValue(agent, "Intel_TargetNPC") as Actor
    ; A3: leading the player to a place is this same walk, with the place's marker for its goal (LeadTheWay).
    Bool toPlace = StorageUtil.GetIntValue(agent, "Intel_LeadPlace") == 1
    ObjectReference goal = target
    If toPlace
        goal = StorageUtil.GetFormValue(agent, "Intel_DestMarker") as ObjectReference
    EndIf

    ; (Disabled counts as gone, see HandleFetchState.)
    If goal == None || (!toPlace && (target.IsDead() || target.IsDisabled()))
        If LeadIsOver(slot, agent, taskState, began)
            Return
        EndIf
        Core.NotifyPlayer(agent.GetDisplayName() + " could not find their target")
        Core.ClearSlot(slot, true)
        Core.ReleaseLinger(agent)
        Return
    EndIf

    ; Whoever went through a door first waits for the other, or is followed by them.
    If ADoorBetween(slot, agent, goal, taskState, began)
        Return
    EndIf
    If taskState == 1 && BroughtBack(slot, agent, began)
        Return
    EndIf

    ; Agent off-screen — check estimated travel time for teleport
    If !agent.Is3DLoaded()
        If Core.HandleOffScreenTravel(slot, agent, goal, began) && StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) == began
            ArrivedOnLead(slot, agent, target, toPlace)
        EndIf
        Return
    EndIf

    If taskState == 1
        ; Searching - check departure, arrival, and player distance
        ; A town's map marker may have no renderable mesh. Its persistent coordinates
        ; still count when the guide is in that cell or exterior world.
        Bool isThere = false
        If goal.Is3DLoaded() || (toPlace && IntelEngine_Speech.MarkerHere(agent, goal))
            isThere = agent.GetDistance(goal) <= IntelEngine.GetArrivalThreshold(agent, goal)
        EndIf
        ; (Whoever is there has nowhere to set out to: asked at the very door of the place, the guide was still ending a sentence
        ; there when the lead was called off, as somebody who never left. Mikael before Dragonsreach, test game, 2026-12-23.)
        If !isThere && CheckDeparture(slot, agent)
            Return
        EndIf
        ; Reached a waypoint the stuck recovery sent them to (Layer B): on to the target again. The other
        ; tasks check this in CheckArrivalAtTarget; a search did not, and the agent stood at the waypoint,
        ; for good when the player was watching (no teleport in view).
        If Core.CheckWaypointArrival(slot, agent, goal)
            Return
        EndIf
        If isThere
            ; Arrived at target! (At a place: once the player has caught up, and from the doorstep when they go in.)
            If !toPlace
                ArrivedOnLead(slot, agent, target, toPlace)
                Return
            ElseIf GuideMayFinish(agent)
                If GuideIsAtTheDoor(agent, goal)
                    ArrivedOnLead(slot, agent, target, toPlace)
                EndIf
                Return
            EndIf
        EndIf

        ; Check if stuck (agent can get stuck at obstacles while searching)
        CheckIfStuck(slot, agent)

        ; Check if player fell behind
        Actor player = Game.GetPlayer()
        If player.Is3DLoaded() && SpaceOf(agent) == SpaceOf(player)
            Float distToPlayer = agent.GetDistance(player)
            If distToPlayer > LEAD_PAUSE_DISTANCE && !LeadIsOver(slot, agent, taskState, began)
                ; Player fell behind - pause and wait
                Core.DebugMsg(agent.GetDisplayName() + " pausing to wait for player (dist=" + distToPlayer + ")")
                Core.RemoveIntelPackages(agent, false)
                ; The sandbox is anchored where they stand. With the linked ref cleared, as it was, the
                ; package has no place and they head for home instead of waiting (see Travel.OnArrival).
                PO3_SKSEFunctions.SetLinkedRef(agent, agent as ObjectReference, Core.IntelEngine_TravelTarget)
                StorageUtil.UnsetFormValue(agent, "Intel_CurrentWaypoint")
                ActorUtil.AddPackageOverride(agent, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
                agent.EvaluatePackage()
                ; 5: waiting for the player. The wait had no end: with the player busy elsewhere in the same area
                ; the agent stood there for good. After SEARCH_WAIT_MAX_HOURS the search is given up (HandleTaskTimeout).
                If !Core.SetStateOfTask(slot, agent, 5, began, Utility.GetCurrentGameTime() + SEARCH_WAIT_MAX_HOURS / 24.0)
                    LeadIsOver(slot, agent, taskState, began, true)
                EndIf
            EndIf
        EndIf

    ElseIf taskState == 5
        ; Waiting for player to catch up — auto-resume when close
        Actor player = Game.GetPlayer()
        If player.Is3DLoaded()
            Float distToPlayer = agent.GetDistance(player)
            ; (Waiting at a door, they see the player come out, by another one too. And a player who went on alone is there.)
            If distToPlayer <= LEAD_RESUME_DISTANCE || (distToPlayer <= LEAD_PAUSE_DISTANCE && StorageUtil.GetFormValue(agent, "Intel_LeadDoorway") != None) || \
                    PlayerIsThere(agent, goal)
                If LeadIsOver(slot, agent, taskState, began)
                    Return
                EndIf
                ; Player caught up — resume search
                StorageUtil.UnsetFormValue(agent, "Intel_LeadDoorway")
                Core.DebugMsg(agent.GetDisplayName() + " resuming search, player caught up")
                ActorUtil.RemovePackageOverride(agent, Core.SandboxNearPlayerPackage)
                Package travelPkg = Core.GetTravelPackage(Core.SlotSpeeds[slot])
                PO3_SKSEFunctions.SetLinkedRef(agent, goal, Core.IntelEngine_TravelTarget)
                ActorUtil.AddPackageOverride(agent, travelPkg, Core.PRIORITY_TRAVEL, 1)
                agent.EvaluatePackage()
                ; Back to searching (1), and the search gets its overall time limit back in place of the limit of the wait.
                Float searchBegan = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", 0.0)
                If searchBegan <= 0.0
                    searchBegan = Utility.GetCurrentGameTime()
                EndIf
                Float searchLimit = searchBegan + SEARCH_MAX_HOURS / 24.0
                If searchLimit < Utility.GetCurrentGameTime() + SEARCH_WAIT_MAX_HOURS / 24.0
                    searchLimit = Utility.GetCurrentGameTime() + SEARCH_WAIT_MAX_HOURS / 24.0
                EndIf
                If !Core.SetStateOfTask(slot, agent, 1, began, searchLimit)
                    LeadIsOver(slot, agent, taskState, began, true)
                    Return
                EndIf
                IntelEngine.ArmProximityArrival(slot, agent as ObjectReference, goal, Self, "IntelEngine_NPCTasks", "OnProximityArrived")
                ; Standing still was the wait, not being stuck: the stuck counter starts afresh.
                IntelEngine.ResetStuckSlot(slot, agent)
            EndIf
        EndIf
    EndIf
EndFunction

Form Function SpaceOf(Actor who)
    {Where somebody is, to say whether two people are together: the room indoors, the land out of doors.}
    Cell here = who.GetParentCell()
    If here != None && here.IsInterior()
        Return here
    EndIf
    Return who.GetWorldSpace()
EndFunction

Function LeadBegins(Actor agent)
    {The place the two set out from (ADoorBetween keeps it up to date): who is still there later is the one behind.}
    StorageUtil.UnsetFormValue(agent, "Intel_LeadDoorway")
    StorageUtil.UnsetFormValue(agent, "Intel_LeadShared")
    Form here = SpaceOf(agent)
    If here != None && here == SpaceOf(Game.GetPlayer())
        StorageUtil.SetFormValue(agent, "Intel_LeadShared", here)
    EndIf
EndFunction

Bool Function BeingReleased(Int slot, Actor agent, String taskType)
    {A target missing because the task is over and they are just being let go, called off or given another one in the middle
    of this look: nobody is told that they could not find it, and the other task goes on.}
    Return !Core.SlotHolds(slot, agent) || StorageUtil.GetIntValue(agent, "Intel_State", -1) < 0 || Core.SlotTaskTypes[slot] != taskType
EndFunction

Bool Function LeadIsOver(Int slot, Actor agent, Int taskState, Float began, Bool putOn = false)
    {Is the lead over that this look began with? A look takes several frames, and in any of them the lead can be called off
    or the guide be given another task (called off in a test game, 2026-12-23, and in the same second they were waiting
    beyond the door and could not find their target). Asked before something is put on the guide and once more after it
    (putOn): Core.ReleaseAgent takes Intel_State off first of all and only then what they carry, so whatever came too
    late for it comes off again here.}
    Int stateNow = StorageUtil.GetIntValue(agent, "Intel_State", -1)
    Bool sameLead = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) == began
    If stateNow == taskState && sameLead && Core.SlotHolds(slot, agent)
        Return false
    EndIf
    If putOn && (stateNow < 0 || !sameLead) && StorageUtil.GetIntValue(agent, "Intel_LingerPhase", 0) == 0
        StorageUtil.UnsetFormValue(agent, "Intel_LeadDoorway")
        StorageUtil.UnsetFloatValue(agent, "Intel_LeadDoorAgain")
        Core.TakeOffLate(agent)
    EndIf
    Return true
EndFunction

Bool Function ADoorBetween(Int slot, Actor agent, ObjectReference goal, Int taskState, Float began)
    {4.3: the guide and the player are not under one roof: one of them went through a door first. A guide who went ahead
    waits on the far side of the door they took, as anybody would, until the player comes after them. The same when the
    player looks in at a house on the way: the guide waits at its door.
    This used to read as "the player fell behind" (through a door no distance can be told, the game answers with the
    largest number there is), and the wait was put on them while the game was just letting go of them: they were run to
    the end of their way at once, and when the player came out ten or twenty seconds later the game set them down among the
    rocks behind the inn, where nobody can take a step (Uthgerd, every time, in a test game of 2026-12-23).
    When the player is the one who went ahead, the guide comes after them on their own walk, and nobody "falls behind"
    through a door (HandleSearchState).
    True: they wait at a door, and that is all there is to look at this time.}
    Actor player = Game.GetPlayer()
    Form here = SpaceOf(agent)
    Form there = SpaceOf(player)
    If here == None || there == None
        Return false
    EndIf
    ObjectReference doorway = StorageUtil.GetFormValue(agent, "Intel_LeadDoorway") as ObjectReference
    Bool waiting = taskState == 5 && doorway != None
    Bool goes = here != there && PlayerIsThere(agent, goal)
    If here == there
        If StorageUtil.GetFormValue(agent, "Intel_LeadShared") != here
            StorageUtil.SetFormValue(agent, "Intel_LeadShared", here)
            Core.StepsOntoGround(agent)      ; (the player came right behind them, see there)
        EndIf
        If waiting && agent.Is3DLoaded() && agent.GetDistance(player) > LEAD_RESUME_DISTANCE && !Core.PlayerCanSee(agent)
            Core.SetBesideDoor(agent, doorway, goal, false)   ; (the player was through before the second time below, and the game has misplaced them)
        EndIf
        Return false
    EndIf
    If waiting && !goes
        ; Set there a second time a moment later: whoever has only just gone through the door is still on the way they were
        ; on, and the game goes by that when the player comes out, wherever they were set down in between (seen in a test
        ; game: 4 of 5 on the rocks; after the second time, at the door each time). And out of sight the game can send
        ; them off to their own day, whatever package they carry (see CheckLingeringTargets).
        Float again = StorageUtil.GetFloatValue(agent, "Intel_LeadDoorAgain", 0.0)
        Float toGo = again - Utility.GetCurrentRealTime()
        Bool due = again > 0.0 && (toGo <= 0.0 || toGo > 30.0)   ; (30: from before the game was restarted)
        Core.SetBesideDoor(agent, doorway, goal, due)
        If due
            StorageUtil.UnsetFloatValue(agent, "Intel_LeadDoorAgain")
        EndIf
        Return true
    EndIf
    Bool ahead = StorageUtil.GetFormValue(agent, "Intel_LeadShared") == there
    If !ahead
        ; Out of doors while the player looks in somewhere: at that door.
        ahead = there == (player.GetParentCell() as Form) && here != (agent.GetParentCell() as Form)
    EndIf
    If ahead && !goes
        doorway = IntelEngine_Speech.DoorAhead(agent, player)
        If doorway != None && doorway != goal
            WaitBeyondDoor(slot, agent, doorway, goal, taskState, began)
            Return true
        EndIf
    EndIf
    Return false
EndFunction

Bool Function BroughtBack(Int slot, Actor agent, Float began)
    {Who finds no way for a quarter of a minute (the player stands in it, in a corner of a porch) is put at the end of it by
    the game, however far that is: a guide stood at the palace while the two had only just left the inn (a test game,
    2026-12-23). They are back with the player before the next look, past them, and go on. Twice in one lead at the most.}
    Float[] back = IntelEngine_Speech.CarriedOff(agent, slot)
    If back.Length < 3
        Return false
    ElseIf LeadIsOver(slot, agent, 1, began)
        Return true
    EndIf
    Core.DebugMsg(agent.GetDisplayName() + " was put at the end of the way in one step, far from the player: back to them")
    agent.MoveTo(Game.GetPlayer(), back[0], back[1], back[2])
    If !LeadIsOver(slot, agent, 1, began)
        IntelEngine.ResetStuckSlot(slot, agent)
        If agent.Is3DLoaded()
            agent.EvaluatePackage()
        EndIf
    EndIf
    Return true
EndFunction

Bool Function PlayerIsThere(Actor agent, ObjectReference goal)
    {The player went on alone and is under the roof the two are going to: whoever leads them waits no longer and comes in
    to them (GuideGoesIn).}
    Actor player = Game.GetPlayer()
    If !player.IsInInterior()
        Return false
    ElseIf goal.GetParentCell() == player.GetParentCell()
        Return true
    EndIf
    ObjectReference inside = IntelEngine_Speech.GuideDoor(agent, goal, false)
    Return inside != None && IntelEngine_Speech.InRoomOf(player, inside)
EndFunction

Function WaitBeyondDoor(Int slot, Actor agent, ObjectReference doorway, ObjectReference goal, Int taskState, Float began)
    {The wait of a guide who is through the door ahead of the player (ADoorBetween). They are out of sight: the wait is
    put on them first, and then they are set at the door, whatever the game made of the way they were on.}
    If LeadIsOver(slot, agent, taskState, began)
        Return
    EndIf
    Core.DebugMsg(agent.GetDisplayName() + " is through the door ahead of the player and waits on the other side")
    IntelEngine.DisarmProximityArrival(slot)
    StorageUtil.SetFormValue(agent, "Intel_LeadDoorway", doorway)
    StorageUtil.SetFloatValue(agent, "Intel_LeadDoorAgain", Utility.GetCurrentRealTime() + 2.5)
    StorageUtil.UnsetFormValue(agent, "Intel_CurrentWaypoint")
    Core.RemoveIntelPackages(agent, false)
    PO3_SKSEFunctions.SetLinkedRef(agent, agent as ObjectReference, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(agent, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
    agent.EvaluatePackage()
    Core.SetBesideDoor(agent, doorway, goal, true)
    If !Core.SetStateOfTask(slot, agent, 5, began, Utility.GetCurrentGameTime() + SEARCH_WAIT_MAX_HOURS / 24.0)
        LeadIsOver(slot, agent, taskState, began, true)      ; (called off or replaced while the move was made)
    EndIf
EndFunction

Bool Function GuideMayFinish(Actor agent)
    {The player is with them at the end of the way. One who has fallen behind is waited for first, as on the road.}
    Actor player = Game.GetPlayer()
    Return !player.Is3DLoaded() || agent.GetDistance(player) <= LEAD_PAUSE_DISTANCE
EndFunction

Bool Function GuideIsAtTheDoor(Actor agent, ObjectReference goal)
    {A guide who will go in does so from the doorstep, and not in the middle of a sentence: "arrived" comes some three
    hundred units before the door. After a few seconds of getting no nearer (somebody in the way) they go in from where
    they are; a talk holds them no longer than GUIDE_DOOR_SECONDS. True at once where nobody goes in.}
    If IntelEngine_Speech.GuideDoor(agent, goal, false) == None
        Return true
    EndIf
    Float now = Utility.GetCurrentRealTime()
    Float since = StorageUtil.GetFloatValue(agent, "Intel_LeadDoorSince", -1.0)
    If since < 0.0 || now < since
        since = now
        StorageUtil.SetFloatValue(agent, "Intel_LeadDoorSince", since)
    EndIf
    If now - since >= GUIDE_DOOR_SECONDS
        Return true
    EndIf
    Bool speaks = agent.IsInDialogueWithPlayer() || IntelEngine.IsActorTalking(agent) || IntelEngine.IsNPCSpeechPending(agent)
    If !speaks && (IntelEngine_Speech.AtDoor(agent, goal) || now - since >= GUIDE_STEP_SECONDS)
        Return true
    EndIf
    Core.RequestTick(RETURN_POLL_INTERVAL)
    Return false
EndFunction

Function GuideGoesIn(Actor agent, ObjectReference inside, String place)
    {They led the player here and go in first, as a host would: through the door, and they wait on the other side of it.
    The package of that stay goes on and is evaluated while they still stand at the door, in sight; once through they are
    out of sight, and somebody out of sight who is evaluated goes to their own day, whatever package they carry. The stay
    is anchored on themselves: around a door that is not loaded it can crash the game (see StartEscortTargetWait).
    CheckLingeringTargets does the rest: they greet the player who comes in, and stay a while as after a meeting.}
    Actor player = Game.GetPlayer()
    If StorageUtil.GetIntValue(agent, "Intel_LingerPhase", 0) > 0
        ClearLingerSlot(agent)
    EndIf
    HoldForTheWait(agent)
    IntelEngine_Doors.StaysIn(agent, inside)      ; 4.3: the lead is over, and the door is kept open while they wait in there
    PO3_SKSEFunctions.SetLinkedRef(agent, agent as ObjectReference, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(agent, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
    If agent.Is3DLoaded()
        agent.EvaluatePackage()
    EndIf
    Bool playerInside = IntelEngine_Speech.InRoomOf(player, inside)
    If playerInside
        Core.SetAtDoor(agent, inside)
    Else
        Core.SetBesideDoor(agent, inside, None, true)   ; (the player comes in after them, by the same door)
    EndIf
    If playerInside
        ; The player was there first: they come in to them.
        Utility.Wait(0.3)
        StartTargetLinger(agent, player)
        ; 4.3: said as it is by now. "led to" alone left them at the door in their own mind: they went on asking the
        ; player in (Farsilus, 22 Dec 2026). Only when the two really are in there.
        String arrived = agent.GetDisplayName() + " led " + player.GetDisplayName() + " to " + place
        If IntelEngine_Speech.InRoomOf(agent, inside) && IntelEngine_Speech.InRoomOf(player, inside)
            arrived += " and came in after them. Both are inside now"
        EndIf
        Core.SendTaskNarration(agent, arrived + ".", player)
        Return
    EndIf
    StorageUtil.SetIntValue(agent, "Intel_LingerPhase", 3)
    ; (1 gone in ahead of the player; 2 the door has not let them through yet, or nobody can say who was first.)
    String led = agent.GetDisplayName() + " led " + player.GetDisplayName() + " to " + place
    If IntelEngine_Speech.InRoomOf(agent, inside)
        StorageUtil.SetIntValue(agent, "Intel_LingerGuide", 1)
        led += " and went in ahead"
    Else
        StorageUtil.SetIntValue(agent, "Intel_LingerGuide", 2)
    EndIf
    StorageUtil.SetFormValue(agent, "Intel_LingerAgent", player)
    StorageUtil.SetStringValue(agent, "Intel_LingerDestName", place)
    StorageUtil.SetFloatValue(agent, "Intel_LingerStart", Utility.GetCurrentGameTime())
    StorageUtil.SetFormValue(agent, "Intel_LingerDestRef", inside)
    StorageUtil.FormListAdd(self, "Intel_LingeringTargets", agent, false)
    Core.SendTransientEvent(agent, player, led + ".")
    Core.DebugMsg(agent.GetDisplayName() + " went in ahead and waits inside for the player")
    Core.RequestTick(Core.UPDATE_INTERVAL)
EndFunction

Function ArrivedOnLead(Int slot, Actor agent, Actor target, Bool toPlace)
    {The end of a lead: at the person (SearchForActor) or at the place (LeadTheWay).}
    If IntelEngine_API.GuideFollowWait(agent)
        Return
    EndIf
    If !toPlace
        If Core.ClaimGuideArrival(slot, agent, target, false)
            OnArrivedAtSearchTarget(slot, agent, target)
        EndIf
        Return
    EndIf
    String place = Core.SlotTargetNames[slot]
    Actor player = Game.GetPlayer()
    ObjectReference goal = StorageUtil.GetFormValue(agent, "Intel_DestMarker") as ObjectReference
    If StorageUtil.GetIntValue(agent, "Intel_OutingGuide", 0) == slot + 1 && StorageUtil.GetStringValue(agent, "Intel_TaskOrigin") == "Outing"
        Location site = Game.GetFormEx(StorageUtil.GetIntValue(agent, "Intel_OutingPlace", 0)) as Location
        If !site || !agent.Is3DLoaded() || !player.IsInLocation(site) || !agent.IsInLocation(site) || agent.GetDistance(player) > LEAD_PAUSE_DISTANCE
            Return
        EndIf
        If agent.GetParentCell() != player.GetParentCell() && (agent.IsInInterior() || player.IsInInterior() || agent.GetWorldSpace() != player.GetWorldSpace())
            Return
        EndIf
        If StorageUtil.GetIntValue(agent, "Intel_OutingGuide", 0) != slot + 1 || !Core.ClaimGuideArrival(slot, agent, goal, true)
            Return
        EndIf
        StorageUtil.SetIntValue(agent, "Intel_OutingGuide", -1)
        StorageUtil.SetFloatValue(agent, "Intel_OutingThere", Utility.GetCurrentGameTime())
        StorageUtil.SetStringValue(agent, "Intel_Result", "success")
        StorageUtil.UnsetFloatValue(agent, "Intel_LeadDoorSince")
        Core.ClearSlotRestoreFollower(slot, agent)
        IntelEngine_Quests keeper = Quest.GetQuest("IntelEngine_QuestKeeper") as IntelEngine_Quests
        If keeper
            keeper.ContinueOuting(agent, Core)
        EndIf
        Core.SendTransientEvent(agent, player, agent.GetDisplayName() + " and " + player.GetDisplayName() + " reached " + place + " together for their outing.")
        Return
    EndIf
    ; (Read before the slot's end wipes them.) Who is of the player's party goes on following them, in and out: a stay
    ; put on top of that took them away from it.
    Bool party = Core.FollowIsPaused(agent) || Core.IsFollowingPlayer(agent) || IntelEngine.StoryPartyHeld(agent)
    If !Core.ClaimGuideArrival(slot, agent, goal, true)
        Return
    EndIf
    ; (Its slot goes with the arrival. Whoever comes along still knows this lead for one that got there: Travel.LeaderIsGone.)
    StorageUtil.SetFloatValue(agent, "Intel_LedThere", StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0))
    Core.DebugMsg(agent.GetDisplayName() + " led the way to " + place)
    Bool together = agent.GetParentCell() == player.GetParentCell() || (agent.Is3DLoaded() && player.Is3DLoaded() && agent.GetDistance(player) <= LEAD_PAUSE_DISTANCE)
    If together
        Core.NotifyPlayer(agent.GetDisplayName() + " brought you to " + place)
    EndIf
    ObjectReference inside = None
    If !party && !agent.IsOnMount()      ; (4.4: nobody goes in on horseback, they stay before it)
        inside = IntelEngine_Speech.GuideDoor(agent, goal, true)
    EndIf
    ; 4.3: a door that stays shut for them is told as it is: they stand before it.
    String shut = ""
    If inside == None && goal != None
        Int way = IntelEngine_Doors.WayAtGoal(agent, player, goal)
        Int home = StorageUtil.GetIntValue(agent, "Intel_LeadHome")
        If way == 2 && home != 0      ; (a home that is known by a mark before the house, not by its door)
            way = IntelEngine_Doors.OpenFor(home, agent, player)
        EndIf
        If way == 0
            shut = " The door there is locked, and they stay outside."
        ElseIf way == 1
            shut = " It is somebody else's home, and they stay outside."
        EndIf
    EndIf
    If inside != None
        IntelEngine_API.GuideFollowDoor(agent, goal)
    EndIf
    Core.RemoveIntelPackages(agent, false)
    PO3_SKSEFunctions.SetLinkedRef(agent, None, Core.IntelEngine_TravelTarget)
    StorageUtil.SetStringValue(agent, "Intel_Result", "success")
    StorageUtil.UnsetFloatValue(agent, "Intel_LeadDoorSince")
    ; The slot first: whoever holds one is no longer handled as staying (CheckLingeringTargets), and its end takes our
    ; packages off (and Intel_LeadPlace, once their history has it that they led the way).
    Core.ClearSlotRestoreFollower(slot, agent)
    If inside != None
        GuideGoesIn(agent, inside, place)
        Return
    EndIf
    If party || !together
        Core.ReleaseLinger(agent)
    Else
        ; No inside to go into (a village, a ruin's entrance): they stay with the player there for a while. They used to
        ; be let go on the spot, and turned round in the middle of "here we are".
        StartTargetLinger(agent, player)
    EndIf
    If together
        Core.SendTaskNarration(agent, agent.GetDisplayName() + " led " + player.GetDisplayName() + " to " + place + "." + shut, player)
    Else
        Core.SendTransientEvent(agent, player, agent.GetDisplayName() + " reached " + place + "." + shut)
    EndIf
EndFunction

Function OnArrivedAtSearchTarget(Int slot, Actor agent, Actor target)
    Core.DebugMsg(agent.GetDisplayName() + " found target: " + target.GetDisplayName())
    Core.NotifyPlayer(agent.GetDisplayName() + " found " + target.GetDisplayName())

    ; Remove packages
    Core.RemoveIntelPackages(agent)
    PO3_SKSEFunctions.SetLinkedRef(agent, None, Core.IntelEngine_TravelTarget)

    ; Mark success
    StorageUtil.SetStringValue(agent, "Intel_Result", "success")

    Core.ClearSlotRestoreFollower(slot, agent)
    Core.ReleaseLinger(agent)   ; see OnReturnedWithTarget: one with no routine of their own is walked home

    ; An interior can span a whole dungeon. Only say they arrived
    ; together if the player actually caught up with the guide.
    Actor player = Game.GetPlayer()
    If agent.GetParentCell() == player.GetParentCell() && agent.GetDistance(player) <= LEAD_PAUSE_DISTANCE
        Core.SendTaskNarration(agent, agent.GetDisplayName() + " arrived with " + player.GetDisplayName() + " at " + target.GetDisplayName() + "'s location.")
    Else
        Core.SendTransientEvent(agent, target, agent.GetDisplayName() + " found " + target.GetDisplayName() + ".")
    EndIf
EndFunction

; =============================================================================
; DEPARTURE DETECTION
;
; Early check: if the NPC hasn't moved from their starting position after
; DEPARTURE_CHECK_CYCLES (~9s), they're likely blocked by another package,
; a scene, or dialogue. Cancel the task with an immersive response instead
; of letting them stand idle for minutes.
; =============================================================================

; Returns true if the task was cancelled (caller should return immediately).
Bool Function CheckDeparture(Int slot, Actor agent)
    {Check if NPC departed. Uses Core.CheckDepartureProgress for shared logic.
    Returns true if departure failed and slot was handled (caller should return).}
    ; Not leaving because they are fighting, being spoken to or in the middle of a sentence is not a failed
    ; departure: the count starts again when they are free. The task used to be called off ("was unable
    ; to carry out the task") fifteen seconds into a conversation that held them where they stood.
    ; (Really held by talk, that is: a dialogue target alone says nothing, see Core.IsHeldByTalk.)
    ; A bard performing counts as talking for the whole song: his songs are ended first.
    If Core.ReleasePerformingBard(slot, agent)
        Core.InitializeDepartureTracking(slot, agent)
        Return false
    EndIf
    If agent.IsInCombat() || Core.IsHeldByTalk(agent)
        Core.InitializeDepartureTracking(slot, agent)
        Return false
    EndIf
    Int status = Core.CheckDepartureProgress(slot, agent, Core.STUCK_DISTANCE_THRESHOLD)

    If status <= 2
        ; 0=too early, 1=departed, 2=soft recovery applied — all OK
        Return false
    EndIf

    ; status == 3: escalate
    HandleDepartureFailure(slot, agent)
    Return true
EndFunction

Function HandleDepartureFailure(Int slot, Actor agent)
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    String agentName = agent.GetDisplayName()
    Actor player = Game.GetPlayer()

    If Core.OutOfPlayersSight(agent)
        If agent.IsOnMount() || (StorageUtil.GetFormValue(agent, "Intel_RefusedExit") && Travel.ExitStillRefused(agent))
            ; Never bypass a refused exit or take a rider off their horse. The normal deadline still applies.
            Core.InitializeDepartureTracking(slot, agent)
            If agent.Is3DLoaded()
                agent.EvaluatePackage()
            EndIf
            Return
        EndIf
        ; Player isn't looking — teleport silently to destination instead of cancelling
        ObjectReference dest = StorageUtil.GetFormValue(agent, "Intel_DestMarker") as ObjectReference
        If dest != None
            If Core.AtShutDoor(agent, dest) > 0      ; 4.3: before the door, when that is locked for them
                Core.DebugMsg(agentName + " failed to depart (off-screen) - on the way to a locked door")
                If agent.Is3DLoaded()
                    agent.EvaluatePackage()
                EndIf
                Return
            EndIf
            Core.DebugMsg(agentName + " failed to depart (off-screen) - teleporting to destination")
            ; (Not onto a spot in front of the player, see CheckIfStuck.)
            Bool near = Core.PlaceForUnseenArrival(agent, dest)
            If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
                Return      ; 4.4: (on another errand by now, or none: not set down where the one before was going)
            ElseIf !near
                agent.MoveTo(dest, 0.0, 0.0, 50.0)
                StorageUtil.SetFloatValue(agent, "Intel_Reckoned", began)
                Utility.Wait(0.3)
            EndIf
            If agent.Is3DLoaded()
                agent.EvaluatePackage()
            EndIf
            Return
        EndIf
    EndIf

    ; Player is watching — narrate and cancel
    Core.DebugMsg(agentName + " failed to depart (visible) - narrating cancel")

    If agent.GetParentCell() == player.GetParentCell()
        Core.SendTaskNarration(agent, agentName + " " + IntelEngine.BuildStuckNarration(Core.SlotTaskTypes[slot]), player)
    Else
        Core.SendTransientEvent(agent, player, agentName + " was unable to carry out the task and stayed behind.")
    EndIf
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
        Return      ; 4.4: (given something else as it was told: that keeps its packages and its slot)
    EndIf

    Core.RemoveIntelPackages(agent)
    Core.ClearSlot(slot, true)
EndFunction

; =============================================================================
; STUCK DETECTION & RECOVERY
;
; Position tracking and counter management handled by C++ StuckDetector.
; Papyrus handles only engine-specific responses (EvaluatePackage, MoveTo,
; PathToReference) that require the Papyrus VM.
; =============================================================================

Function CheckIfStuck(Int slot, Actor npc)
    ; Skip stuck detection while NPC is in dialogue or combat — stationary by design.
    ; The same while they are speaking: a SkyrimNet conversation sets no dialogue target, so an agent
    ; who stopped to answer was "stuck", narrated as stumbling and, further on, teleported.
    ; (A dialogue target alone does not count: SkyrimNet leaves it set for minutes. See Core.IsHeldByTalk.)
    Float began = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)   ; 4.4: whose standing still this is (Travel.CheckIfStuck)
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
        ; Moving normally — nothing to do
        Return
    ElseIf status == 2
        Travel.SetGoing(slot, npc)      ; (4.4: they ride: never moved)
        Return
    EndIf
    String taskType = Core.SlotTaskTypes[slot]
    Int taskState = Core.SlotStates[slot]

    ; Get appropriate destination based on state
    ObjectReference dest
    Bool isReturning = (taskState == 3 && (taskType == "fetch_npc" || taskType == "deliver_message" || taskType == "travel"))
    If isReturning
        dest = StorageUtil.GetFormValue(npc, "Intel_ReturnMarker") as ObjectReference
    Else
        dest = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
    EndIf
    If Core.GoesThroughDoor(npc, began, dest)
        IntelEngine.ResetStuckSlot(slot, npc)
        Return
    EndIf

    ; 4.3: before the door of whom they go to, and it stays locked for them: they wait there and are not stuck.
    Int shutDoor = 0
    If !isReturning
        shutDoor = Core.AtShutDoor(npc, dest, status == 3)
    EndIf
    If shutDoor == 2
        IntelEngine.ResetStuckSlot(slot, npc)
        If StorageUtil.GetIntValue(npc, "Intel_ToldShutDoor") != 1 && Core.PlayerCanSee(npc)
            StorageUtil.SetIntValue(npc, "Intel_ToldShutDoor", 1)
            Core.SendTaskNarration(npc, npc.GetDisplayName() + " stands at the door behind which " + Core.SlotTargetNames[slot] + " is. It is locked, and they wait outside.", Game.GetPlayer())
        EndIf
        Return
    EndIf

    If npc.IsInInterior() && Travel.TryExitLeg(slot, npc, dest, began, taskState, status >= 3)
        Return
    EndIf
    If status >= 3 && StorageUtil.GetFormValue(npc, "Intel_RefusedExit") && Travel.ExitStillRefused(npc)
        Return
    EndIf
    If status == 1
        If taskState == 1 && Core.EarlyRoadRetry(slot, npc, dest, began)
            Return
        EndIf
        ; First stuck attempt: said the same as on a trip, once a day a person (Travel.TellHalt).
        If IntelEngine.GetStuckRecoveryAttempts(slot) == 1
            Travel.TellHalt(npc)
        EndIf

        Core.SoftStuckRecovery(npc, slot, dest)

    ElseIf status == 3
        ; Teleport — recovery exhausted
        Core.DebugMsg("Stuck teleport for " + npc.GetDisplayName() + " (slot " + slot + ")")

        ; Layer B: Try location marker navigation (on-screen, outbound only).
        ; Applies to all task types including search_for_actor — the search
        ; target could be far away and the NPC needs to navigate through
        ; mountain passes. Walking to a nearby location marker is immersive.
        If !isReturning && dest != None && Core.TryWaypointNavigation(slot, npc, dest)
            Return
        EndIf

        Bool toPlace = taskType == "search_for_actor" && StorageUtil.GetIntValue(npc, "Intel_LeadPlace") == 1
        If taskType == "search_for_actor" && !toPlace
            ; No waypoint found. After 4+ failed teleport cycles (~80s stuck),
            ; bring the search target to the player area as a last resort.
            ; Looks like the target wandered into range naturally.
            Float descDist = IntelEngine.GetTeleportDistance(slot)
            If descDist <= 250.0
                Actor searchTarget = StorageUtil.GetFormValue(npc, \
                    "Intel_TargetNPC") as Actor
                ; Not one the player is looking at, and not a carriage driver (moved off the cart, the
                ; carriage service is broken, see Core.IsUnsuitableTaskAgent).
                If searchTarget != None && !Core.PlayerCanSee(searchTarget) && !Core.IsCarriageDriver(searchTarget)
                    Core.DebugMsg("Search exhausted - bringing " + \
                        searchTarget.GetDisplayName() + " to player area")
                    PlaceNearPlayerUnseen(searchTarget, 500.0)
                    IntelEngine.ResetStuckSlot(slot, npc)
                EndIf
            EndIf
            Return
        EndIf

        ; What follows moves the agent by a teleport. Not while the player is looking at them: they
        ; vanished in plain view. The package is refreshed instead, the move waits until they are out of
        ; sight, and the task's time limit stays the last resort.
        If Core.PlayerCanSee(npc)
            Core.SoftStuckRecovery(npc, slot, dest)
            Return
        EndIf
        If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
            Return      ; 4.4: (who stood still is on another errand by now: nobody is moved for the one before)
        EndIf

        If isReturning || toPlace
            ; Progressive distance from C++ StuckDetector
            Float distance = IntelEngine.GetTeleportDistance(slot)
            If toPlace
                ; 4.3: a place cannot come to its guide as somebody they look for can, and nothing at all was done here: they
                ; stood at the wall until the day was over. They go on from where the player has got to, and not from so far
                ; behind that the player would have "fallen behind" (LEAD_PAUSE_DISTANCE).
                If distance > 500.0
                    distance = 500.0
                EndIf
                StorageUtil.UnsetFormValue(npc, "Intel_CurrentWaypoint")
                PO3_SKSEFunctions.SetLinkedRef(npc, dest, Core.IntelEngine_TravelTarget)
            EndIf
            Core.DebugMsg("Teleport behind player at " + distance + " units for " + npc.GetDisplayName())
            PlaceNearPlayerUnseen(npc, distance, true)
            If !Core.SlotHolds(slot, npc) || StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
                Return                    ; cancelled or replaced while the move was made (4.4: also by the same person's next errand)
            EndIf
            ; Re-apply travel package — may have been dropped by engine. The one that is on them, not
            ; the slot's nominal speed on top of it.
            Int speed = Core.SlotSpeeds[slot]
            Package travelPkg = Core.TravelPackageOn(npc, Core.GetTravelPackage(speed))
            If travelPkg
                ActorUtil.AddPackageOverride(npc, travelPkg, Core.PRIORITY_TRAVEL, 1)
            EndIf
            npc.EvaluatePackage()
        ElseIf shutDoor == 1
            IntelEngine.ResetStuckSlot(slot, npc)      ; 4.3: never beside whom they go to, behind a locked door
            If npc.Is3DLoaded()
                npc.EvaluatePackage()
            EndIf
        ElseIf dest != None
            Core.DebugMsg("Task stuck recovery exhausted - teleporting " + npc.GetDisplayName())
            ; Not onto a spot in front of the player when the one they are going to stands there: then
            ; they are put at the way in (indoors) or well behind the player, and walk the rest.
            Bool near = Core.PlaceForUnseenArrival(npc, dest)
            If StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != began
                Return      ; 4.4: (see HandleDepartureFailure)
            ElseIf !near
                npc.MoveTo(dest, 0.0, 0.0, 50.0)
                StorageUtil.SetFloatValue(npc, "Intel_Reckoned", began)
                Utility.Wait(0.3)
            EndIf
            If npc.Is3DLoaded()
                npc.EvaluatePackage()
            EndIf
        EndIf
    EndIf
EndFunction

; =============================================================================
; HELPER FUNCTIONS
; =============================================================================

Function SetDistanceBasedDeadline(Int slot, Actor agent, ObjectReference target, Bool isRoundTrip)
    {Calculate a game-time deadline based on distance to target.
    All math (distance, pathfinding multiplier, safety margin, clamping) is in C++.}
    SetLegLimit(slot, agent, target, isRoundTrip, 0.0)
EndFunction

Function SetLegLimit(Int slot, Actor agent, ObjectReference target, Bool isRoundTrip, Float keepUntil)
    ; Keep a longer limit in one write. A new assignment during either call owns its progress.
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    Float deadline = IntelEngine.CalculateDeadlineFromDistance(agent, target, isRoundTrip, MIN_TASK_HOURS, MAX_TASK_HOURS)
    If began != StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
        Return
    EndIf
    If keepUntil > deadline
        deadline = keepUntil
    EndIf
    Core.SetSlotDeadline(slot, deadline)
    If began == StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
        IntelEngine_Speech.ErrandProgress(slot, agent)   ; (where they set off from, for StillOnTheWay)
    EndIf
EndFunction

Function TimeForNextLeg(Int slot, Actor agent, ObjectReference goal)
    {4.3: an errand has two ways (there and back; to somebody and on with them), and one limit covered both, a messenger's
    even the first alone. A slow way there used all of it up: it ran out five seconds after two had found each other, and the
    fetch ended as failed (a test game, 2026-12-24); an answer on its way back was lost the same way. So the second way has a
    limit of its own from the moment it begins, by the distance from here, and how far they have come is counted from here as
    well (StillOnTheWay). One that runs longer still stays as it is. None running: HandleTaskTimeout is at work and sets the
    next one itself (RearmDeadlineAfterTimeout).}
    ; The outbound estimate is spent. Renew it for a tracked journey. Legacy jobs without a tracker
    ; still keep their normal deadline, including a transition while the timeout handler runs.
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    ; A moving recipient may intercept us before the outbound waypoint. It cannot own the return trip.
    If !Core.SlotHolds(slot, agent) || !Core.StillOn(agent, began, 3) || StorageUtil.GetFormValue(agent, "Intel_ReturnMarker") != goal
        Return
    EndIf
    StorageUtil.UnsetFormValue(agent, "Intel_CurrentWaypoint")
    StorageUtil.UnsetIntValue(agent, "Intel_RoadStops")
    If StorageUtil.GetFormValue(agent, "Intel_RefusedExit")
        StorageUtil.UnsetFormValue(agent, "Intel_RefusedExit")
        StorageUtil.UnsetFloatValue(agent, "Intel_RefusedExitAt")
        StorageUtil.FormListClear(agent, "Intel_BlockedExits")
    EndIf
    Float limit = Core.SlotDeadlines[slot]
    If limit > 0.0
        SetLegLimit(slot, agent, goal, false, limit)
    EndIf
    If StorageUtil.GetFloatValue(agent, "Intel_OffscreenArrival", 0.0) > 0.0
        If !Core.HoldsTask(slot, agent, began) || !Core.StillOn(agent, began, 3) || StorageUtil.GetFormValue(agent, "Intel_ReturnMarker") != goal
            Return
        EndIf
        Core.InitOffScreenTracking(slot, agent, goal)
    EndIf
EndFunction

Bool Function StillOnTheWay(Int slot, Actor agent, String taskType, Int taskState)
    {The time limit of an errand ran out while the player is looking on, the one sent still on the way out. The limit
    is there for somebody who is getting nowhere. One sent to a person indoors gets the shortest there is (one game
    hour: the distance to somebody in a building cannot be measured), and it ran out on somebody who had walked from
    a homestead to the gates of the town with the player beside her, talking: "tried to carry out the task but
    couldn't get going and gave up" (the user, 2026-12-14: "why couldn't Nimriel fetch Severio"; set at 5:50, called
    off at 7:00, see ROADMAP H35). So in the player's sight: whoever has come ERRAND_PROGRESS_UNITS since the limit was
    last looked at, or is kept talking, gets another MIN_TASK_HOURS, up to MAX_TASK_HOURS in all. Whoever has not is
    called off as before. Out of sight nothing changes (they are set down at the place, unseen).
    The same for two on an escort, for one who has handed a message over and is on the way back, and for one who brings
    somebody along (state 3).}
    If !(taskState == 3 && (taskType == "escort_target" || taskType == "deliver_message" || taskType == "fetch_npc")) && (taskState != 1 || (taskType != "fetch_npc" && taskType != "deliver_message"))
        Return false
    EndIf
    Float now = Utility.GetCurrentGameTime()
    Float started = StorageUtil.GetFloatValue(agent, "Intel_TaskStartTime")
    If started <= 0.0 || started > now || (now - started) * 24.0 >= MAX_TASK_HOURS
        Return false
    EndIf
    Float moved = IntelEngine_Speech.ErrandProgress(slot, agent)
    If moved >= 0.0 && moved < ERRAND_PROGRESS_UNITS && !Core.IsHeldByTalk(agent) && !(taskState == 3 && taskType == "fetch_npc" && WaitsForTheOther(agent))
        Return false
    EndIf
    Float until = now + MIN_TASK_HOURS / 24.0
    Float last = started + MAX_TASK_HOURS / 24.0
    If until > last
        until = last
    EndIf
    Core.SetSlotDeadline(slot, until)
    Core.DebugMsg(agent.GetDisplayName() + " is past the time limit but still getting there in the player's sight (" + moved + " units since) -> more time")
    Return true
EndFunction

Bool Function WaitsForTheOther(Actor agent)
    {4.3: the one sent to fetch somebody is back with the player, and the one they brought is still walking up. How far the one
    sent has come says nothing then: the limit ran out with her in sight, fifteen metres away and coming nearer, and it was
    told as "found Ysolda but could not bring them over" (a test game, 2026-12-24). That wait has an end of its own
    (CheckReturnArrival: there, or no nearer for TARGET_WAIT_SECONDS), so the errand goes on for as long as it does.}
    If StorageUtil.GetIntValue(agent, "Intel_TargetWaitCycles") < 1
        Return false
    EndIf
    Float waited = Utility.GetCurrentRealTime() - StorageUtil.GetFloatValue(agent, "Intel_TargetWaitSince", 0.0)
    Return waited >= 0.0 && waited < TARGET_WAIT_SECONDS
EndFunction

String Function TimeUpWords(String taskType, Int taskState, String targetName)
    {What is told when an errand's time ran out in the player's sight. It was the sentence of somebody who never got
    going (BuildStuckNarration), said of one who had been walking for an hour. Only on the way out: later in a task
    "has not got to X" would be as untrue, and the sentence stays what it was.}
    If taskState != 1
        Return IntelEngine.BuildStuckNarration(taskType)
    EndIf
    If taskType == "fetch_npc" && targetName != ""
        Return "set out to fetch " + targetName + " but has not got to " + targetName + " in all this time, and gives the errand up."
    ElseIf taskType == "deliver_message" && targetName != ""
        Return "set out with a message for " + targetName + " but has not got to " + targetName + " in all this time, and gives the errand up."
    EndIf
    Return IntelEngine.BuildStuckNarration(taskType)
EndFunction

String Function LockedOutWords(String taskType, String targetName)
    {4.3: what is told of an errand that ended before a locked door (HandleTaskTimeout).}
    If taskType == "deliver_message"
        Return "set out with a message for " + targetName + ", found the door locked and nobody to open it, and gave the errand up."
    ElseIf taskType == "fetch_npc"
        Return "set out to fetch " + targetName + ", found the door locked and nobody to open it, and gave the errand up."
    EndIf
    Return "found the door of " + targetName + " locked and nobody to open it, and gave the errand up."
EndFunction

Function TellNobody(Actor akAgent, String targetName)
    {A name that stands for nobody in the game, told to the one who was to go to them. When a story they have a part
    in speaks of that name it is somebody the story only talks about. "X could not be found" was then read as "X is
    not here just now": the one asked said "He isn't here? That's unlike him", sent the player on to the next place
    and asked for the same search again (c0dis, 2026-12-13; replayed, six answers of six set out to search once
    more). They are told plainly that nobody can be led there, and no other name is suggested: such a person is
    nobody else. Any other name that stands for nobody is told as before.}
    If IntelEngine_Speech.ArcOutOfReach(akAgent, targetName)
        String who = akAgent.GetDisplayName()
        Core.TellFailure(akAgent, targetName + " is out of reach: not here, and nowhere " + who + " could lead anyone. " + who + " cannot go looking for " + targetName + " and can only tell what they know of them.")
        Return
    EndIf
    Core.TellFailure(akAgent, UnresolvedTargetLine(akAgent, targetName))
EndFunction

String Function UnresolvedTargetLine(Actor agent, String targetName)
    ; Lookup deliberately excludes the acting NPC. A suggestion can still
    ; name that same actor. Do not tell them that they are missing.
    If agent != None && targetName == agent.GetDisplayName()
        Return targetName + " recognizes their own name and is unsure who else was meant."
    EndIf
    String suggestion = GetNPCSuggestion(targetName)
    If suggestion == targetName
        Return targetName + " is known by name, but no clear destination could be determined."
    ElseIf suggestion != ""
        Return targetName + " could not be found. The closest known name is " + suggestion + "."
    EndIf
    Return targetName + " could not be found."
EndFunction

String Function GetNPCSuggestion(String searchedName)
    {Get suggestion for mistyped NPC name via DLL fuzzy matching.}
    Return IntelEngine.GetNPCNameSuggestion(searchedName)
EndFunction

; =============================================================================
; CANCEL API
; =============================================================================

Function CancelNPCTask(Actor agent)
    {Cancel any NPC task for this agent}

    If agent == None
        Return
    EndIf

    Int slot = Core.FindSlotByAgent(agent)
    If slot < 0
        Return
    EndIf

    String taskType = Core.SlotTaskTypes[slot]
    If IsNPCTaskType(taskType)
        Core.DebugMsg("Canceling " + taskType + " for " + agent.GetDisplayName())

        ; Also release target if escorting or lingering — use targeted removal
        ; to preserve SkyrimNet packages on the target NPC
        ReferenceAlias targetAlias = Core.GetTargetAlias(slot)
        If targetAlias
            Actor target = targetAlias.GetActorReference()
            If target
                Core.RemoveIntelPackages(target)
                ClearLingerSlot(target)
                PO3_SKSEFunctions.SetLinkedRef(target, None, Core.IntelEngine_AgentLink)
            EndIf
        EndIf

        Core.ClearSlot(slot, true)
        Core.NotifyPlayer(agent.GetDisplayName() + "'s task was cancelled")
    EndIf
EndFunction

; =============================================================================
; STATUS API
; =============================================================================

Bool Function IsNPCTaskType(String taskType)
    {Check if a task type string is one of the NPC task types managed by this script.
    Single source of truth for the task type check — avoids repeating the 3-way
    string comparison in 6+ places throughout the script.}
    Return taskType == "fetch_npc" || taskType == "deliver_message" || taskType == "search_for_actor" || taskType == "escort_target"
EndFunction

Bool Function HoldsActor(Actor npc)
    {Used by Core's sweep of stale overrides: a fetched or escorted NPC who still lingers is accounted for.}
    Return npc != None && StorageUtil.FormListFind(self, "Intel_LingeringTargets", npc as Form) >= 0
EndFunction
