Scriptname IntelEngine_Threads extends Quest
{IntelEngine 4.0 storylines: shows what someone asked of the player in the journal ("Unfinished Business", six
slots of objectives under Miscellaneous), watches what happens, and hands the ending to the people in it. The record
and the rules are in the DLL (Storylines.h, StorylineBridge.cpp); this script shows, watches and applies.
At the Classic level of "How alive the world is" nothing opens here.}

; ----------------------------------------------------------------------------------------------- numbers of the DLL
; Aliases of a slot, in the order esp/EspBuilder makes them: slot * 4 + this.
Int Property ALIAS_NPC = 0 AutoReadOnly
Int Property ALIAS_TARGET = 1 AutoReadOnly
Int Property ALIAS_PLACE = 2 AutoReadOnly
Int Property ALIAS_ITEM = 3 AutoReadOnly
Int Property SLOTS = 6 AutoReadOnly

Int Property KIND_MEETING = 1 AutoReadOnly
Int Property KIND_REQUEST = 2 AutoReadOnly

Int Property REQ_FIND = 1 AutoReadOnly
Int Property REQ_ITEM = 2 AutoReadOnly
Int Property REQ_THREAT = 3 AutoReadOnly
Int Property REQ_ESCORT = 4 AutoReadOnly
Int Property REQ_WORD = 5 AutoReadOnly
Int Property REQ_RESCUE = 6 AutoReadOnly

Int Property STAGE_OPEN = 0 AutoReadOnly
Int Property STAGE_RETURN = 1 AutoReadOnly
Int Property STAGE_DONE = 10 AutoReadOnly
Int Property STAGE_FAILED = 13 AutoReadOnly
Int Property STAGE_WITHDRAWN = 14 AutoReadOnly

Int Property CHANGE_MORE_TIME = 1 AutoReadOnly
Int Property CHANGE_HURRY = 2 AutoReadOnly
Int Property CHANGE_REWARD = 3 AutoReadOnly
Int Property CHANGE_SUBJECT = 4 AutoReadOnly

Int Property EV_ACHIEVED = 1 AutoReadOnly
Int Property EV_MET = 2 AutoReadOnly
Int Property EV_DECLINED = 3 AutoReadOnly
Int Property EV_TIME = 4 AutoReadOnly
Int Property EV_DIED = 5 AutoReadOnly
Int Property EV_TALKED = 6 AutoReadOnly
Int Property EV_NOSHOW = 7 AutoReadOnly
Int Property EV_FELLTHROUGH = 8 AutoReadOnly

Int Property OBJ_MEET = 0 AutoReadOnly
Int Property OBJ_FIND = 1 AutoReadOnly
Int Property OBJ_SPEAK = 2 AutoReadOnly
Int Property OBJ_RESCUE = 3 AutoReadOnly
Int Property OBJ_RETURN = 5 AutoReadOnly
Int Property OBJ_CONFRONT = 6 AutoReadOnly
Int Property OBJ_RECOVER = 7 AutoReadOnly

Float Property WATCH_SECONDS = 2.0 AutoReadOnly

; Hidden, disabled references that only lend an item's name to the journal ("Recover <item> for <name>").
ObjectReference[] NameHolders
; Someone who came along to see the one who asked: the storyline whose arrival they spoke (per slot) and when.
Int[] ArrivalIds
Float[] ArrivalAt
IntelEngine_Core CoreScript

; ----------------------------------------------------------------------------------------------- opening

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

Function Begin()
    If !IsRunning()
        Start()
    EndIf
    If NameHolders.Length != SLOTS
        NameHolders = new ObjectReference[6]
    EndIf
    If ArrivalIds.Length != SLOTS
        ArrivalIds = new Int[6]
        ArrivalAt = new Float[6]
    EndIf
    RegisterForSingleUpdate(WATCH_SECONDS)
EndFunction

Function Resume()
    {On every load: the watch goes on where a storyline is open.}
    If IntelEngine.StorylineOpenIds().Length > 0
        Begin()
    EndIf
EndFunction

Int Function OpenMeeting(Actor owner, ObjectReference destination, Float days)
    {A meeting the player agreed to: "Meet <owner> at <place>" in the journal, with a marker on the host when due.}
    If !Enabled() || owner == None || destination == None
        Return 0
    EndIf
    Location place = destination.GetCurrentLocation()
    ; urgent: a meeting the player agreed to is recorded whatever the director's variety rule would say
    Int id = IntelEngine.StorylineOpen(KIND_MEETING, 0, owner, None, place, destination, None, days, 2, true)
    If id > 0
        ; The meeting system runs this meeting and reports how it went (OnMeetingOutcome); the watch leaves it alone.
        StorageUtil.SetIntValue(owner, "Intel_StorylineScheduled", id)
        Begin()
        Show(id)
    EndIf
    Return id
EndFunction

Int Function OpenRequest(Int request, Actor owner, Actor other, ObjectReference destination, Form item, Float days, Int importance)
    {Something the player was asked to do, shown with its objective and marker.}
    If !Enabled() || owner == None
        Return 0
    EndIf
    Location place = None
    If destination != None
        place = destination.GetCurrentLocation()
    ElseIf other != None
        place = other.GetCurrentLocation()
    EndIf
    ; urgent: asked in conversation, so it is recorded whatever the director's variety rule would say
    Int id = IntelEngine.StorylineOpen(KIND_REQUEST, request, owner, other, place, destination, item, days, importance, true)
    If id <= 0
        Return 0
    EndIf
    Begin()
    Show(id)
    If request == REQ_ESCORT
        Follow(owner, true)
    EndIf
    Return id
EndFunction

; ----------------------------------------------------------------------------------------------- the journal

Function Show(Int id)
    Int slot = IntelEngine.StorylineField(id, "slot")
    Int objective = IntelEngine.StorylineField(id, "objective")
    If slot < 0 || slot >= SLOTS || objective < 0 || objective > 9
        Return
    EndIf
    Actor owner = IntelEngine.StorylineOwner(id)
    Actor other = IntelEngine.StorylineOther(id)
    Location place = IntelEngine.StorylinePlace(id)
    ObjectReference target = IntelEngine.StorylineTarget(id)
    Form item = IntelEngine.StorylineItem(id)

    ; The name in the objective: the one it is about (to find, free, speak with, confront), else the one who asked.
    Actor named = owner
    If other != None && (objective == OBJ_FIND || objective == OBJ_SPEAK || objective == OBJ_RESCUE || objective == OBJ_CONFRONT)
        named = other
    EndIf
    (GetAlias(slot * 4 + ALIAS_NPC) as ReferenceAlias).ForceRefTo(named)

    ; The marker: going back points at the one who asked; otherwise the target, else the person it is about.
    ObjectReference marker = target
    If objective == OBJ_RETURN || (marker == None && (objective == OBJ_MEET || objective == OBJ_RECOVER))
        marker = owner
    ElseIf marker == None && other != None
        marker = other
    EndIf
    ReferenceAlias targetAlias = GetAlias(slot * 4 + ALIAS_TARGET) as ReferenceAlias
    If IsScheduledMeeting(id, owner)
        UpdateMeetingMarker(id, owner, Game.GetPlayer())
    ElseIf marker != None
        targetAlias.ForceRefTo(marker)
    Else
        targetAlias.Clear()
    EndIf
    LocationAlias placeAlias = GetAlias(slot * 4 + ALIAS_PLACE) as LocationAlias
    If place != None
        placeAlias.ForceLocationTo(place)
    Else
        placeAlias.Clear()
    EndIf
    ReferenceAlias itemAlias = GetAlias(slot * 4 + ALIAS_ITEM) as ReferenceAlias
    If item != None
        ObjectReference itemRef = item as ObjectReference
        If itemRef == None
            itemRef = NameHolder(slot, item)
        EndIf
        If itemRef != None
            itemAlias.ForceRefTo(itemRef)
        EndIf
    Else
        itemAlias.Clear()
    EndIf

    HideSlot(slot)
    SetObjectiveDisplayed(slot * 10 + objective, true, true)
    SetActive(true)
EndFunction

Bool Function IsScheduledMeeting(Int id, Actor owner)
    Return owner != None && StorageUtil.GetIntValue(owner, "Intel_StorylineScheduled", 0) == id
EndFunction

Function UpdateMeetingMarker(Int id, Actor owner, Actor player)
    Int slot = IntelEngine.StorylineField(id, "slot")
    If slot < 0 || slot >= SLOTS
        Return
    EndIf
    ReferenceAlias marker = GetAlias(slot * 4 + ALIAS_TARGET) as ReferenceAlias
    IntelEngine_Schedule schedule = Core().Schedule
    Float due = 0.0
    If schedule != None
        due = schedule.GetMeetingDue(owner)
    EndIf
    If due <= 0.0
        due = StorageUtil.GetFloatValue(owner, "Intel_MeetingTime", 0.0)
    EndIf
    Cell hostCell = owner.GetParentCell()
    Cell playerCell = player.GetParentCell()
    ; Skyrim routes a marker in another interior through a door. Keep the journal objective there, without a map target.
    Bool visible = due > 0.0 && Utility.GetCurrentGameTime() >= due && owner.Is3DLoaded() && hostCell != None && playerCell != None \
        && (hostCell == playerCell || (!hostCell.IsInterior() && !playerCell.IsInterior() && owner.GetWorldSpace() == player.GetWorldSpace()))
    If visible
        If marker.GetReference() != owner
            marker.ForceRefTo(owner)
        EndIf
    ElseIf marker.GetReference() != None
        marker.Clear()
    EndIf
EndFunction

ObjectReference Function NameHolder(Int slot, Form item)
    {A disabled reference of the item, out of the way, so the journal can name it.}
    DropNameHolder(slot)
    ObjectReference holder = Game.GetPlayer().PlaceAtMe(item, 1, false, true)
    If holder != None
        holder.SetPosition(holder.GetPositionX(), holder.GetPositionY(), holder.GetPositionZ() - 10000.0)
        NameHolders[slot] = holder
    EndIf
    Return holder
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

Function HideSlot(Int slot)
    Int k = 0
    While k < 10
        Int index = slot * 10 + k
        If IsObjectiveDisplayed(index) && !IsObjectiveCompleted(index) && !IsObjectiveFailed(index)
            SetObjectiveDisplayed(index, false)
        EndIf
        k += 1
    EndWhile
EndFunction

Function ClearSlot(Int slot)
    (GetAlias(slot * 4 + ALIAS_NPC) as ReferenceAlias).Clear()
    (GetAlias(slot * 4 + ALIAS_TARGET) as ReferenceAlias).Clear()
    (GetAlias(slot * 4 + ALIAS_PLACE) as LocationAlias).Clear()
    (GetAlias(slot * 4 + ALIAS_ITEM) as ReferenceAlias).Clear()
    DropNameHolder(slot)
EndFunction

; ----------------------------------------------------------------------------------------------- what happened

Function Report(Int id, Int eventId)
    {Tell the DLL what happened; show the next objective or hand the ending to the people in it.}
    Int slot = IntelEngine.StorylineField(id, "slot")
    Int before = IntelEngine.StorylineField(id, "objective")
    If !IntelEngine.StorylineEvent(id, eventId)
        Return
    EndIf
    Settle(id, slot, before)
EndFunction

Function Settle(Int id, Int slot, Int before)
    {After a change of stage: the objective shown before is done, failed or gone; the next one is shown, or the
    ending goes to the people in it.}
    Int stage = IntelEngine.StorylineField(id, "stage")
    If slot >= 0 && slot < SLOTS && before >= 0 && before <= 9
        Int index = slot * 10 + before
        If stage == STAGE_DONE || stage == STAGE_RETURN
            SetObjectiveCompleted(index, true)
        ElseIf stage == STAGE_FAILED
            SetObjectiveFailed(index, true)
        Else
            SetObjectiveDisplayed(index, false)
        EndIf
    EndIf
    If stage == STAGE_RETURN
        Show(id)
    ElseIf stage >= STAGE_DONE
        Ended(id, stage, slot)
    EndIf
EndFunction

Function Ended(Int id, Int stage, Int slot)
    Actor owner = IntelEngine.StorylineOwner(id)
    Actor player = Game.GetPlayer()
    If IntelEngine.StorylineField(id, "request") == REQ_ESCORT
        Follow(owner, false)
    EndIf
    If IntelEngine.StorylineField(id, "comes") == 1
        Follow(IntelEngine.StorylineOther(id), false)          ; the one it was about came along: free them again
    EndIf
    String memory = IntelEngine.StorylineMemory(id)
    If owner != None && memory != ""
        Core().SendPersistentMemory(owner, player, memory)
    EndIf
    If stage == STAGE_DONE
        Int gold = IntelEngine.StorylineReward(id, player.GetLevel())
        If gold > 0 && owner != None
            player.AddItem(Game.GetFormFromFile(0x0000000F, "Skyrim.esm"), gold, true)
            Core().NotifyPlayer(owner.GetDisplayName() + " gave you " + gold + " gold.")
            Core().SendPersistentMemory(owner, player, "I gave " + player.GetDisplayName() + " " + gold + " gold for it.")
        EndIf
    EndIf
    If owner != None && StorageUtil.GetIntValue(owner, "Intel_StorylineScheduled", 0) == id
        StorageUtil.UnsetIntValue(owner, "Intel_StorylineScheduled")
    EndIf
    If slot >= 0 && slot < SLOTS
        ClearSlot(slot)
    EndIf
EndFunction

Bool Function MeetingUnderWay(Int id)
    {A meeting the meeting system runs, with its host on the way to it or waiting at it. The journal's own deadline
    (the hour of the meeting and the wait after it) does not end such a meeting: its host may have set out late (the
    player slept or waited past the hour they were to leave), and the meeting system reports how it went when it is
    over (OnMeetingOutcome). Delphine's meeting was closed as "time ran out" with her on the road and the player at
    the place (2026-12-10).}
    Actor owner = IntelEngine.StorylineOwner(id)
    If owner == None || IntelEngine.StorylineField(id, "kind") != KIND_MEETING || !IsScheduledMeeting(id, owner)
        Return False
    EndIf
    If StorageUtil.GetIntValue(owner, "Intel_IsScheduledMeeting") != 1
        Return False
    EndIf
    IntelEngine_Core c = Core()
    Return c != None && (c.FindSlotByAgent(owner) >= 0 || c.WaitsWithoutSlot(owner))
EndFunction

Function OnMeetingOutcome(Actor npc, String outcome)
    {From Core.StoreMeetingOutcome: how a meeting the meeting system arranged went.}
    If npc == None
        Return
    EndIf
    ; Settle the appointment owned by this travel task, even if the host has other storylines.
    Int id = StorageUtil.GetIntValue(npc, "Intel_StorylineScheduled", 0)
    If id <= 0 || IntelEngine.StorylineField(id, "kind") != KIND_MEETING
        Return
    EndIf
    If outcome == "player_no_show" || outcome == "npc_late_player_no_show"
        Report(id, EV_NOSHOW)
    ElseIf outcome == "npc_late"
        Report(id, EV_FELLTHROUGH)
    ElseIf outcome == "success" || outcome == "npc_arrived_late" || outcome == "player_late" || outcome == "player_slightly_late"
        Report(id, EV_MET)
    EndIf
EndFunction

Function Decline(Actor owner)
    {The player turned down what this NPC asked (the PlayerTurnsDownRequest action).}
    Int id = IntelEngine.StorylineOpenIdFor(owner)
    If id > 0
        Report(id, EV_DECLINED)
    EndIf
EndFunction

; ----------------------------------------------------------------------------------------------- watching

Event OnUpdate()
    Watch()
    Int[] open = IntelEngine.StorylineOpenIds()
    If open.Length > 0
        RegisterForSingleUpdate(WATCH_SECONDS)
    EndIf
EndEvent

Function Watch()
    Int[] overdue = IntelEngine.StorylineOverdue()
    Int i = 0
    While i < overdue.Length
        If !MeetingUnderWay(overdue[i])
            Report(overdue[i], EV_TIME)
        EndIf
        i += 1
    EndWhile
    Int[] ids = IntelEngine.StorylineOpenIds()
    Actor player = Game.GetPlayer()
    i = 0
    While i < ids.Length
        WatchOne(ids[i], player)
        i += 1
    EndWhile
EndFunction

Function WatchOne(Int id, Actor player)
    Actor owner = IntelEngine.StorylineOwner(id)
    If owner == None
        Return
    EndIf
    Int kind = IntelEngine.StorylineField(id, "kind")
    Int request = IntelEngine.StorylineField(id, "request")
    Int stage = IntelEngine.StorylineField(id, "stage")
    Actor other = IntelEngine.StorylineOther(id)
    If owner.IsDead()
        Report(id, EV_DIED)
        Return
    EndIf
    ; The death of the one to deal with is the deed itself; anyone else's death ends it badly.
    If other != None && other.IsDead() && request != REQ_THREAT
        Report(id, EV_DIED)
        Return
    EndIf
    ObjectReference target = IntelEngine.StorylineTarget(id)
    If kind == KIND_MEETING
        ; A meeting the meeting system runs is reported by Core.StoreMeetingOutcome (OnMeetingOutcome). Any other
        ; meeting counts as kept when the player is with them at the spot.
        If IsScheduledMeeting(id, owner)
            UpdateMeetingMarker(id, owner, player)
        ElseIf Near(player, owner, 400.0) && target != None && Near(player, target, 1500.0)
            Report(id, EV_MET)
        EndIf
        Return
    EndIf
    If kind != KIND_REQUEST
        Return
    EndIf
    If stage == STAGE_RETURN
        If other != None && IntelEngine.StorylineField(id, "comes") == 1 && !BroughtAlongHeard(id, player, owner, other)
            Return
        EndIf
        If Near(player, owner, 300.0) && Spoke(owner)
            If request == REQ_ITEM
                Form asked = IntelEngine.StorylineItem(id)
                Form held = None
                If asked != None
                    held = IntelEngine.FindItemNamedExactly(player, asked.GetName())
                EndIf
                If held == None
                    Return                                   ; the item is gone again: not yet
                EndIf
                player.RemoveItem(held, 1, false, owner)
            EndIf
            Report(id, EV_MET)
        EndIf
        Return
    EndIf
    If request == REQ_FIND
        If other != None && Near(player, other, 400.0) && player.HasLOS(other)
            Report(id, EV_ACHIEVED)
        EndIf
    ElseIf request == REQ_WORD
        If other != None && Near(player, other, 300.0) && Spoke(other)
            Report(id, EV_TALKED)
        EndIf
    ElseIf request == REQ_ITEM
        ; Any item of that name counts (two mods may both have an "Ale").
        Form wanted = IntelEngine.StorylineItem(id)
        If wanted != None && IntelEngine.FindItemNamedExactly(player, wanted.GetName()) != None
            Report(id, EV_ACHIEVED)
        EndIf
    ElseIf request == REQ_ESCORT
        If target != None && Near(owner, target, 700.0) && Near(player, owner, 1500.0)
            Report(id, EV_ACHIEVED)
        EndIf
    ElseIf request == REQ_THREAT
        If other != None && other.IsDead()
            Report(id, EV_ACHIEVED)
        EndIf
    ElseIf request == REQ_RESCUE
        If other != None && Near(player, other, 300.0)
            Report(id, EV_ACHIEVED)
        EndIf
    EndIf
EndFunction

Bool Function BroughtAlongHeard(Int id, Actor player, Actor owner, Actor other)
    {Someone who came along speaks to the one who asked first, face to face (that is why they came); it counts as met
    only once the one who asked has answered them. True when the usual rule applies: they are not with the player
    any more, or their line never came.}
    Int slot = IntelEngine.StorylineField(id, "slot")
    If slot < 0 || slot >= SLOTS || ArrivalIds.Length != SLOTS
        Return true
    EndIf
    If ArrivalIds[slot] != id
        If !Near(other, owner, 600.0) || !Near(player, owner, 800.0)
            ; Still on the way: wait for them while they keep up with the player; lost on the way, the usual rule.
            Return !Near(other, player, 2500.0)
        EndIf
        ; Check before claiming the meeting. The next regular poll can retry.
        If IntelEngine_Speech.ScriptedDialogueBusy()
            Return false
        EndIf
        ArrivalIds[slot] = id
        ArrivalAt[slot] = Utility.GetCurrentRealTime()
        String ownerName = owner.GetDisplayName()
        String otherName = other.GetDisplayName()
        String line = otherName + " has come along with " + player.GetDisplayName() + " to see " + ownerName + " in person, and turns to " + ownerName + " to say it face to face."
        String why = IntelEngine.StorylineText(id, "about")
        If why != ""
            line += " What " + ownerName + " had wanted: " + why + "."
        EndIf
        String said = IntelEngine.StorylineText(id, "reply")
        If said != ""
            line += " What " + otherName + " has to say: " + said
        EndIf
        Core().DebugMsg("Storylines: " + otherName + " speaks to " + ownerName + " in person")
        SkyrimNetApi.DirectNarration(line, other, owner)
        Return false
    EndIf
    Float since = Utility.GetCurrentRealTime() - ArrivalAt[slot]
    If since < 0.0 || since > 90.0
        Return true                                             ; the line never came, or the game was restarted
    EndIf
    Float otherSaid = IntelEngine.GetSecondsSinceNPCSpoke(other)
    Float ownerSaid = IntelEngine.GetSecondsSinceNPCSpoke(owner)
    Return otherSaid >= 0.0 && otherSaid < since && ownerSaid >= 0.0 && ownerSaid < otherSaid
EndFunction

Bool Function Near(ObjectReference a, ObjectReference b, Float distance)
    {Within this distance in the same space. GetDistance is 0 across worldspaces, so the space is checked first.}
    If a == None || b == None || !a.Is3DLoaded() || !b.Is3DLoaded()
        Return false
    EndIf
    If a.GetWorldSpace() != b.GetWorldSpace()
        Return false
    EndIf
    If a.IsInInterior() && a.GetParentCell() != b.GetParentCell()
        Return false
    EndIf
    Return a.GetDistance(b) <= distance
EndFunction

Bool Function Spoke(Actor npc)
    {They said something in the last twenty seconds (SkyrimNet's speech events): a conversation is going on.}
    Float since = IntelEngine.GetSecondsSinceNPCSpoke(npc)
    Return since >= 0.0 && since <= 20.0
EndFunction

Function Follow(Actor npc, Bool start)
    {Someone the player takes somewhere follows the player (IntelEngine's own follow-the-player package).}
    If npc == None
        Return
    EndIf
    Package followPackage = Game.GetFormFromFile(0x00001836, "IntelEngine.esp") as Package
    If followPackage == None
        Return
    EndIf
    If start && IntelEngine_Speech.StayOpen(npc)
        ; An accepted request to come along supersedes the stay, without discarding the original follow.
        IntelEngine_Stay.Over(Core(), npc, false)
    EndIf
    If !start
        StorageUtil.UnsetIntValue(npc, "Intel_OwnFollowHeld")
        ActorUtil.RemovePackageOverride(npc, followPackage)
    ElseIf StorageUtil.GetIntValue(npc, "Intel_LeftForTask") == 1 && Core().FindSlotByAgent(npc) >= 0
        StorageUtil.SetIntValue(npc, "Intel_OwnFollowHeld", 1)     ; (on their way somewhere: from when they are back, Core.ResumeFollow)
    Else
        ActorUtil.AddPackageOverride(npc, followPackage, 100, 1)
    EndIf
    npc.EvaluatePackage()
EndFunction

; ----------------------------------------------------------------------------------------------- SkyrimNet actions

Int Function SpokenAnswerTo(Actor npc, IntelEngine_Quests quests, Float beganAt, String asked)
    {What they asked is answered in talk first, as a story's offer is (IntelEngine_Arcs.SpokenAnswer): when the player
    has said something since the asking began, or says something in the next few seconds, their reply to it is waited
    for and the talk is read for a yes or a no. 1 yes, 2 no, 0 nothing said or nothing decided: then the window asks.}
    Float waited = 0.0
    Bool said = false
    While waited < 6.5 && !said
        Float since = IntelEngine.GetSecondsSincePlayerSpoke()
        said = since >= 0.0 && since < (Utility.GetCurrentRealTime() - beganAt) - 0.25
        If !said
            Utility.Wait(0.5)
            waited += 0.5
        EndIf
        If npc.IsDead() || npc.IsInCombat()
            Return 0
        EndIf
    EndWhile
    If !said
        Return 0
    EndIf
    ; What they say to the answer belongs to the talk that is read.
    Utility.Wait(1.5)
    If quests != None
        quests.WaitForTheirSay(npc, 20.0)
    EndIf
    IntelEngine.RequestReadAnswer(npc, asked)
    Int answer = -1
    waited = 0.0
    While answer < 0 && waited < 26.0
        Utility.Wait(0.5)
        waited += 0.5
        answer = IntelEngine.RequestAnswerSpoken(npc)
    EndWhile
    If answer < 0
        answer = 0
    EndIf
    Return answer
EndFunction

Function AskPlayerForHelp(Actor akNPC, String helpKind, String subject, String place, String why = "")
    {The AskPlayerForHelp action: the NPC asks the player for something real. The person, item or place must exist;
    otherwise nothing opens and the NPC learns why.}
    If akNPC == None || !Enabled()
        Return
    EndIf
    ; "Story type: someone has work for you" off: nobody's trouble goes into the journal, however it was asked. That
    ; switch stopped the town's stories and the director's quests, and what someone asked in talk still came (a
    ; report, 2026-11-28: "i turned it off and it still appeard").
    If !Core().StoryEngine.TypeQuestEnabled
        Core().DebugMsg("Storylines: " + akNPC.GetDisplayName() + " asked for help; 'someone has work for you' is off, nothing is noted")
        Return
    EndIf
    ; C23 (the user, 2026-12-25: "A companion with me shouldn't offer their own quest"; "they may offer their own quests
    ; whenever they are not with me like any npc would"): what somebody at the player's side would like stays talk. (The action
    ; is not offered to them either: get_intelengine_with_player in its files.)
    If IntelEngine.StoryPartyHeld(akNPC)
        Core().DebugMsg("Storylines: " + akNPC.GetDisplayName() + " is with the player; what they asked stays talk, nothing is noted")
        Return
    EndIf
    Actor player = Game.GetPlayer()
    ; Already on a venture with the player (IntelEngine_Quests): what they would ask is already happening. Told "will
    ; come along", Jenassa asked to be escorted to the same fort, and that errand's follow outlived the venture
    ; (2026-11-18).
    If StorageUtil.GetIntValue(akNPC, "Intel_VentureFollower", 0) > 0 || IntelEngine.QuestVentureOf(akNPC) > 0
        Core().DebugMsg("Storylines: " + akNPC.GetDisplayName() + " is on a venture with the player; no request opened")
        Core().SendTransientEvent(akNPC, player, player.GetDisplayName() + " is already going with " + akNPC.GetDisplayName() + " on this venture; there is nothing more to ask.")
        Return
    EndIf
    ; Part of a story arc or a quest of the engine (asking for help with it now, or in it): that story is the request,
    ; with its own journal and popup. Ysolda, come to ask about her stolen circlet, also opened a second request for
    ; the same circlet (2026-11-18).
    If IntelEngine.QuestInvolves(akNPC)
        Core().DebugMsg("Storylines: " + akNPC.GetDisplayName() + " is part of a story of the engine; no request opened")
        Return
    EndIf
    Int request = 0
    Actor other = None
    ObjectReference destination = None
    Form item = None
    String kindLower = helpKind
    If kindLower == "find_person" || kindLower == "deliver_word"
        request = REQ_FIND
        If kindLower == "deliver_word"
            request = REQ_WORD
        EndIf
        other = IntelEngine.FindNPCByName(subject)
        If other == None || other == player || other == akNPC
            Core().SendTransientEvent(akNPC, player, "There is nobody called " + subject + " to ask " + player.GetDisplayName() + " about.")
            Return
        EndIf
    ElseIf kindLower == "bring_item"
        request = REQ_ITEM
        ; What they asked for stays in their own words: it is the beginning of a story now, not an errand for one item
        ; of the game. Looked up, the word took the nearest name the load order had: asked for "food", people wanted
        ; "Dog Food" of every player with a mod that adds it ("i got everyone asking me to find them dog food ... why
        ; dog food every time?", a report, 2026-11-29).
        If IntelEngine.IsNoneWord(subject)
            Return
        EndIf
    ElseIf kindLower == "escort_me"
        request = REQ_ESCORT
        destination = Core().ResolveTravelTarget(akNPC, place)
        If destination == None
            Core().SendTransientEvent(akNPC, player, "There is no place called " + place + " to be taken to.")
            Return
        EndIf
    Else
        Return
    EndIf
    ; What they ask is where a story begins, or it stays talk (4.0.3). Until then each asking opened an errand of its
    ; own in the journal ("bring Hulda Ale"): one step, the same every time. (The user, 2026-11-29: "flat quests should
    ; be composed into larger ones to be more immersive. nobody wants repetitiveness"; "a quest is a quest".) It goes to
    ; the writer of the town's stories with the one who asked as its asker and what they asked, with their reason, as
    ; its beginning: by the same rules of pace and quiet as every story, offered the same way (their own words, the
    ; player's spoken answer first, the window only when nothing was decided). When no story can begin now, or none
    ; comes of it, nothing is noted anywhere: no errand in its place.
    ; Being taken somewhere is the one asking that stays what it was: they walk with the player to the place, which is
    ; time on the road together and nothing a story's step gives yet.
    ; (Which askings those are is the DLL's rule, Arcs::SeedsStory: it answers -1 for the one that stays.)
    String wanted = ""
    If request == REQ_FIND
        wanted = "to find " + other.GetDisplayName() + " for them"
    ElseIf request == REQ_WORD
        wanted = "to go and speak with " + other.GetDisplayName() + " for them"
    ElseIf request == REQ_ITEM
        wanted = "to bring them " + subject
    EndIf
    String reason = why
    If IntelEngine.IsNoneWord(reason)
        reason = ""
    EndIf
    Int seeded = IntelEngine.ArcRequestAsked(akNPC, request, wanted, reason, other)
    If seeded > 0
        Core().DebugMsg("Storylines: " + akNPC.GetDisplayName() + " asked (" + helpKind + ", " + subject + "): a story is being written from it; its offer follows")
        Return
    ElseIf seeded == 0
        Core().DebugMsg("Storylines: " + akNPC.GetDisplayName() + " asked (" + helpKind + ", " + subject + "): no story can begin now; it stays talk, nothing is noted")
        Return
    EndIf
    String refusal = IntelEngine.StorylineRefusal(KIND_REQUEST, request, akNPC)
    If refusal != ""
        ; Only the hard limits are left here (six open, one per person): the NPC learns it, so the talk stays true.
        Core().DebugMsg("Storylines: " + akNPC.GetDisplayName() + " cannot ask now: " + refusal)
        Core().SendTransientEvent(akNPC, player, player.GetDisplayName() + " has too many other people's errands on their hands to take this one on now.")
        Return
    EndIf
    ; The player says yes first, and only then does it go into the journal: in their own words, to the one who asked,
    ; as with a story's offer (a quest is a quest); the window asks only when nothing was said or nothing was decided.
    ; It used to be noted the moment the one
    ; asking made a request of it (a report, 2026-11-27: "after every single conversation, a new quest pops up ... a
    ; confirmation pop-up should definitely have been added", and of one already noted: "i cant even remove it").
    ; The window comes once they have had their say, as a story's offer does. "Not now" notes nothing, and they
    ; know they were turned down. One asking at a time for each person: the action may come twice while it waits.
    Float askedAt = Utility.GetCurrentRealTime()
    Float asking = StorageUtil.GetFloatValue(akNPC, "Intel_AskingForHelp", -1000.0)
    If askedAt >= asking && askedAt - asking < 90.0
        Return
    EndIf
    StorageUtil.SetFloatValue(akNPC, "Intel_AskingForHelp", askedAt)
    IntelEngine_Quests quests = Quest.GetQuest("IntelEngine_QuestKeeper") as IntelEngine_Quests
    Float saidFrom = askedAt     ; a line of theirs from here on is the request (Quests.ReplySince)
    If quests != None
        saidFrom = quests.ReplySince(akNPC)
    EndIf
    Utility.Wait(1.0)
    If quests != None
        quests.WaitForTheirSay(akNPC, 20.0)
    EndIf
    String asked = "take " + akNPC.GetDisplayName() + " to " + place
    Int spoken = SpokenAnswerTo(akNPC, quests, askedAt, asked)
    String answer = ""
    If !akNPC.IsDead() && !akNPC.IsInCombat() && !player.IsInCombat() && IntelEngine.StorylineRefusal(KIND_REQUEST, request, akNPC) == "" && \
       !IntelEngine.QuestInvolves(akNPC)
        If spoken == 1
            answer = "I'll do it"
        ElseIf spoken == 2
            answer = "Not now"
        Else
            answer = Core().ShowChoice(akNPC.GetDisplayName(), "Quest offer", akNPC.GetDisplayName() + " asks to be taken to " + place + ".", "I'll do it", "Not now", "", 0.0, akNPC)
        EndIf
    EndIf
    StorageUtil.UnsetFloatValue(akNPC, "Intel_AskingForHelp")
    If answer != "I'll do it"
        Core().DebugMsg("Storylines: " + akNPC.GetDisplayName() + " asked (" + helpKind + ", " + subject + "); not taken on (" + answer + ", spoken " + spoken + ")")
        ; (Said in talk, they heard it themselves; no answer is nothing to tell; and what they never came to say was not turned down.)
        If answer != "" && answer != "TIMED_OUT" && spoken == 0 && quests != None && quests.HeardSince(akNPC, saidFrom)
            Core().ToldNotNow(akNPC, "be taken to " + place)
        EndIf
        Return
    EndIf
    Float days = 1.0
    ; What they asked shows in their bio from now on (get_intelengine_storylines), so no memory is written here.
    Int id = OpenRequest(request, akNPC, other, destination, item, days, 2)
    If id > 0 && !IntelEngine.IsNoneWord(why)
        IntelEngine.StorylineSetAbout(id, why)              ; why it was asked stays known after the talk fades
    EndIf
EndFunction

Function PlayerTurnsDownRequest(Actor akNPC)
    {The PlayerTurnsDownRequest action: the player said no to what this NPC asked. (Somebody else's no is not theirs.)}
    If !IntelEngine_API.TalkWithAnother(akNPC)
        Decline(akNPC)
    EndIf
EndFunction

; ----------------------------------------------------------------------------------------------- branches in talk

Function ChangeWhatIAsked(Actor akNPC, String change, String subject, String place, Int gold, String reason)
    {The ChangeWhatIAsked action: the one who asked changes it in conversation (calls it off, gives more time, hurries
    it, raises the reward, wants another person, item or place). The journal and the reward follow; a change that
    cannot be made is told to the NPC, so the talk stays true.}
    If akNPC == None || !Enabled() || IntelEngine_API.TalkWithAnother(akNPC)
        Return
    EndIf
    Int id = IntelEngine.StorylineOpenIdFor(akNPC)
    If id <= 0 || IntelEngine.StorylineField(id, "kind") != KIND_REQUEST
        Return
    EndIf
    Actor player = Game.GetPlayer()
    String name = akNPC.GetDisplayName()
    If change == "call_off"
        Int slot = IntelEngine.StorylineField(id, "slot")
        Int before = IntelEngine.StorylineField(id, "objective")
        If IntelEngine.StorylineCallOff(id, reason)
            Core().NotifyPlayer(name + " no longer needs your help with it.")
            Settle(id, slot, before)
        Else
            Core().SendTransientEvent(akNPC, player, player.GetDisplayName() + " has already done what " + name + " asked, so there is nothing left to call off.")
        EndIf
        Return
    EndIf
    Int changeId = 0
    Actor other = None
    Location newPlace = None
    ObjectReference target = None
    Form item = None
    If change == "more_time"
        changeId = CHANGE_MORE_TIME
    ElseIf change == "hurry"
        changeId = CHANGE_HURRY
    ElseIf change == "raise_reward"
        changeId = CHANGE_REWARD
    ElseIf change == "new_subject"
        changeId = CHANGE_SUBJECT
        Int request = IntelEngine.StorylineField(id, "request")
        If request == REQ_FIND || request == REQ_WORD
            other = IntelEngine.FindNPCByName(subject)
            If other == None || other == player || other == akNPC
                Core().SendTransientEvent(akNPC, player, "There is nobody called " + subject + " to ask " + player.GetDisplayName() + " about.")
                Return
            EndIf
            newPlace = other.GetCurrentLocation()
        ElseIf request == REQ_ITEM
            item = IntelEngine.ResolveItemByName(subject)
            If item == None
                Core().SendTransientEvent(akNPC, player, "There is no such thing as " + subject + " to ask " + player.GetDisplayName() + " for.")
                Return
            EndIf
        ElseIf request == REQ_ESCORT
            String goal = place
            If IntelEngine.IsNoneWord(goal)
                goal = subject
            EndIf
            target = Core().ResolveTravelTarget(akNPC, goal)
            If target == None
                Core().SendTransientEvent(akNPC, player, "There is no place called " + goal + " to be taken to.")
                Return
            EndIf
            newPlace = target.GetCurrentLocation()
        Else
            Return
        EndIf
    Else
        Return
    EndIf
    String why = IntelEngine.StorylineAmend(id, changeId, other, newPlace, target, item, gold, reason)
    If why != ""
        Core().DebugMsg("Storylines: " + name + " could not change it: " + why)
        Core().SendTransientEvent(akNPC, player, "What " + name + " asked of " + player.GetDisplayName() + " stays as it was: " + why + ".")
        Return
    EndIf
    If changeId == CHANGE_MORE_TIME
        Core().NotifyPlayer(name + " gave you more time.")
    ElseIf changeId == CHANGE_HURRY
        Core().NotifyPlayer(name + " needs it within half a day now.")
    ElseIf changeId == CHANGE_REWARD
        Int offered = IntelEngine.StorylineOfferedGold(id, player.GetLevel())
        Core().NotifyPlayer(name + " will give you " + offered + " gold for it.")
        If gold > offered
            ; more than three times the first offer: the NPC learns the sum that stands, so the talk stays true
            Core().SendTransientEvent(akNPC, player, name + " cannot give more than " + offered + " gold for it, and that is what " + player.GetDisplayName() + " will get.")
        EndIf
    Else
        Show(id)                                                ; the journal names the new person, item or place
    EndIf
EndFunction

Function SendWordBack(Actor akNPC, String answer, Int comeAlong)
    {The SendWordBack action: the one a request is about answers through the player, or goes along to see the one
    who asked. Finding them or speaking with them was the deed, so going back is next.}
    If akNPC == None || !Enabled() || IntelEngine_API.TalkWithAnother(akNPC)
        Return
    EndIf
    Int id = IntelEngine.StorylineAboutId(akNPC)
    If id <= 0
        Return
    EndIf
    Actor player = Game.GetPlayer()
    Actor owner = IntelEngine.StorylineOwner(id)
    Bool comes = false
    Bool follows = false
    If comeAlong > 0
        If akNPC.IsPlayerTeammate()
            comes = true                                        ; with the player already
        ElseIf MayComeAlong(akNPC)
            comes = true
            follows = true
        Else
            Core().SendTransientEvent(akNPC, player, akNPC.GetDisplayName() + " cannot leave here now to go with " + player.GetDisplayName() + ".")
        EndIf
    EndIf
    Int slot = IntelEngine.StorylineField(id, "slot")
    Int before = IntelEngine.StorylineField(id, "objective")
    String why = IntelEngine.StorylineReply(id, akNPC, answer, comes)
    If why != ""
        Core().DebugMsg("Storylines: no answer from " + akNPC.GetDisplayName() + ": " + why)
        Return
    EndIf
    If before != OBJ_RETURN
        Settle(id, slot, before)                                ; found them / spoke with them: go back
    EndIf
    String memory = IntelEngine.StorylineOtherMemory(id)
    If memory != ""
        Core().SendPersistentMemory(akNPC, player, memory)
    EndIf
    String ownerName = "them"
    If owner != None
        ownerName = owner.GetDisplayName()
    EndIf
    If follows
        Follow(akNPC, true)
    EndIf
    If comes && follows && akNPC.GetCurrentScene() != None
        Core().NotifyPlayer(akNPC.GetDisplayName() + " will come with you to see " + ownerName + " once done here.")
    ElseIf comes
        Core().NotifyPlayer(akNPC.GetDisplayName() + " is coming with you to see " + ownerName + ".")
    Else
        Core().NotifyPlayer(akNPC.GetDisplayName() + " gave you an answer for " + ownerName + ".")
    EndIf
EndFunction

Bool Function MayComeAlong(Actor npc)
    {Someone may leave with the player only when nothing else holds them: not dead or fighting, not on an
    IntelEngine errand, and not held by a running quest beyond what the setting allows. A scene they are in (an inn
    chat, a song) only makes them finish it first: the follow package waits under it.}
    If npc == None || npc.IsDead() || npc.IsInCombat()
        Return false
    EndIf
    String why = ""
    If Core().FindSlotByAgent(npc) >= 0
        why = "they are on an IntelEngine errand"
    ElseIf !IntelEngine.StorylineMayComeAlong(npc)
        why = "a running quest holds them"
    EndIf
    If why != ""
        Core().DebugMsg("Storylines: " + npc.GetDisplayName() + " cannot come along: " + why)
        Return false
    EndIf
    Return true
EndFunction
