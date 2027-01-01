Scriptname IntelEngine_Meet Hidden
{4.4. People taken somewhere, and the player met after it: two orders of their own kind, told apart by where the player is to be met.
  1  "find Maren in Falk's Rest, then meet me with her at the docks": she is found where she is now and brought to the docks, and both
     wait there for the player.
  2  "take these people to the mill, then meet me at the inn": they are let go at the mill, and only whoever took them there goes on to
     the inn and waits.
The way to the first of them and on with them is the escort of IntelEngine_NPCTasks, the others walk beside as on any trip of several,
and the wait at the end is that of any trip (IntelEngine_Travel). Kept here is what holds these together, as keys of the one task it is
(Intel_MeetOf: its stamp), and count for nothing without it (OrdersOver). A plain escort and a plain fetch have none of it.}

Actor[] Function WhoIsMeant(String asName, String asPlace, Actor akNear) Global Native
{WhoIsMeant.h: [the one who is meant]; [none, whom it could be, ...]; or nobody at all.}

IntelEngine_Core Function Keeper() Global
    Return Quest.GetQuest("IntelEngine") as IntelEngine_Core
EndFunction

Bool Function Unsaid(String said) Global
    Return said == "" || said == "__NOT_STATED__" || said == "__LEAVE_EMPTY__" || IntelEngine.IsNoneWord(said)
EndFunction

Int Function KindOf(Actor agent) Global
    {Which of the two the task they are on now is; 0 for any other.}
    If StorageUtil.GetFloatValue(agent, "Intel_MeetOf", -2.0) != StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
        Return 0
    EndIf
    Return StorageUtil.GetIntValue(agent, "Intel_MeetKind")
EndFunction

; =============================================================================
; THE ORDER
; =============================================================================

Bool Function Order(Actor agent, String people, String lookIn, String destination, String meetAt, String meetTime, Bool theyWait, String origin) Global
    {Read and looked up as a whole before anybody is asked or sets out: whom it names, both places and the hour. What is not clear is
    asked back, and then nothing has begun.}
    IntelEngine_Core core = Keeper()
    If core == None || agent == None || agent.IsDead() || agent.IsInCombat() || Unsaid(people) || core.RefusesTask(agent, "EscortTarget")
        Return false
    EndIf
    IntelEngine_Travel travel = core.Travel
    Actor player = Game.GetPlayer()
    String who = agent.GetDisplayName()
    If Unsaid(lookIn)
        lookIn = ""
    EndIf
    If Unsaid(meetAt)
        meetAt = ""
    EndIf
    If Unsaid(destination)
        destination = meetAt        ; ("find her and meet me with her at the docks": one place, said once)
    EndIf
    If destination == ""
        core.TellFailure(agent, who + " was asked to bring somebody along and meet " + player.GetDisplayName() + " afterwards, but not where. Nobody has set out yet.")
        Return false
    EndIf
    If IntelEngine_Speech.NamedIn(player, people)
        Return travel.GoAndThen(agent, destination, 0, 1, people)       ; (the player among them: they are shown the way, all together)
    EndIf
    If travel.KeptBySetting(agent)
        core.DebugMsg("BringAndMeet: " + who + " is kept from being sent off by the settings")
        Return false
    EndIf

    ; Where they are taken, and where the player is met.
    Float[] figures = new Float[7]      ; kind, the hour, the home behind the second place, and where beside its marker
    ObjectReference goal = None
    figures[0] = 1.0
    figures[1] = -1.0
    Bool home = IntelEngine.PlaceInEnglish(destination) == "home"       ; (theirs: known once it is known who they are)
    ObjectReference first = None
    If !home
        first = Found(agent, destination)
        If first == None
            travel.TellNoWay(agent, destination, false, "take somebody to")
            Return false
        EndIf
    EndIf
    If meetAt != "" && meetAt != destination
        goal = IntelEngine.ResolveSkyrimNetPlace(agent, meetAt)
        If goal != None
            figures[3] = IntelEngine.SkyrimNetPlaceOffset(agent, 0)
            figures[4] = IntelEngine.SkyrimNetPlaceOffset(agent, 1)
            figures[5] = IntelEngine.SkyrimNetPlaceOffset(agent, 2)
            figures[6] = 1.0
        Else
            goal = IntelEngine.ResolveAnyDestination(agent, meetAt)
            figures[2] = IntelEngine.GetLastResolvedHomeCellId() as Float
        EndIf
        If goal == None
            travel.TellNoWay(agent, meetAt, false, "meet " + player.GetDisplayName() + " at")
            Return false
        EndIf
        If goal != first || figures[6] == 1.0
            figures[0] = 2.0        ; (one place by two names is one place: they wait there together)
        EndIf
    EndIf
    If figures[0] == 1.0
        goal = None
        theyWait = true
        meetAt = destination
    EndIf
    If !Unsaid(meetTime)
        Float hour = IntelEngine.ParseTimeCondition(meetTime)
        If hour < 0.0
            core.TellFailure(agent, who + " could not make out when that was meant to be (\"" + meetTime + "\"): nothing was arranged.")
            Return false
        EndIf
        figures[1] = IntelEngine.CalculateTargetGameTime(hour, core.Schedule.GetCurrentGameHour())
    EndIf

    ; Whom. Three at the most, each of them clear.
    String[] names = StringUtil.Split(IntelEngine.CommaList(people), ",")
    Actor[] party = new Actor[3]
    Int count = 0
    Int i = 0
    While i < names.Length
        String named = travel.TrimSpaces(names[i])
        If Unsaid(named)
            ; (nobody)
        ElseIf count >= 3
            core.NotifyPlayer("No more than three can come along on one trip.")
            i = names.Length
        Else
            Actor[] meant = WhoIsMeant(named, lookIn, agent)
            If meant.Length > 1
                AskWho(core, agent, named, lookIn, meant)
                Return false
            ElseIf meant.Length == 1 && party.Find(meant[0]) < 0
                party[count] = meant[0]
                count += 1
            ElseIf meant.Length == 0 && names.Length == 1
                core.NPCTasks.TellNobody(agent, named)
                Return false
            ElseIf meant.Length == 0
                core.NotifyPlayer(named + " is not here to come along.")
            EndIf
        EndIf
        i += 1
    EndWhile
    If count == 0
        core.NPCTasks.TellNobody(agent, people)
        Return false
    EndIf

    ; The one the way leads to first: who is here and free, else who is free, else the first named (and why not is told as for any escort).
    Int lead = -1
    i = 0
    While i < count
        If core.FindSlotByActor(party[i]) < 0 && !core.WaitsWithoutSlot(party[i])
            If lead < 0
                lead = i
            EndIf
            If travel.CanComeAlong(agent, party[i]) && travel.WantsAlong(agent, party[i])
                lead = i
                i = count
            EndIf
        EndIf
        i += 1
    EndWhile
    If lead < 0
        lead = 0
    EndIf
    String shown = destination
    If home
        first = IntelEngine.ResolveAnyDestination(party[lead], "home")
        shown = IntelEngine_API.LongText(party[lead].GetDisplayName(), "'s home")
        i = 0
        While i < count
            If first != None && IntelEngine.ResolveAnyDestination(party[i], "home") != first
                core.TellFailure(agent, IntelEngine_API.LongText(who + " was asked to take several people home on one way, but ", party[lead].GetDisplayName() + " and " + party[i].GetDisplayName() + " do not live in the same place. Nobody has set out yet."))
                Return false
            EndIf
            i += 1
        EndWhile
        If figures[0] == 1.0
            meetAt = shown
        ElseIf first != None && goal == first
            figures[0] = 1.0        ; (they are to be met at that very home)
            goal = None
            theyWait = true
        EndIf
    EndIf
    Form[] things = new Form[3]
    things[0] = goal
    String all = party[lead].GetDisplayName()
    Int put = 1
    i = 0
    While i < count
        If i != lead
            things[put] = party[i]
            put += 1
            all = IntelEngine_API.LongText(all, ", " + party[i].GetDisplayName())
        EndIf
        i += 1
    EndWhile
    String[] words = new String[3]
    words[0] = IntelEngine_API.LongText(who + " wants to find ", all + " and bring them to " + shown + ", to meet you there.")
    If figures[0] == 2.0
        words[0] = IntelEngine_API.LongText(who + " wants to take ", all + " to " + shown + ", then meet you at " + meetAt + ".")
    EndIf
    words[1] = meetAt
    words[2] = all
    Return core.NPCTasks.Escorts(agent, party[lead].GetDisplayName(), destination, theyWait as Int, origin, party[lead], words, figures, things)
EndFunction

ObjectReference Function Found(Actor agent, String place) Global
    {Is there such a place? (Looked up without moving anybody's marker.)}
    ObjectReference anchor = IntelEngine.ResolveSkyrimNetPlace(agent, place)
    If anchor != None
        Return anchor
    EndIf
    Return IntelEngine.ResolveAnyDestination(agent, place)
EndFunction

Function AskWho(IntelEngine_Core core, Actor agent, String named, String lookIn, Actor[] fits) Global
    {The name leaves open who is meant: those it fits are named, and nobody sets out after a guess.}
    String told = ""
    Int i = 1
    While i < fits.Length
        If told != ""
            told = IntelEngine_API.LongText(told, ", ")
        EndIf
        told = IntelEngine_API.LongText(told, fits[i].GetDisplayName())
        i += 1
    EndWhile
    String about = "'" + named + "'"
    If lookIn != ""
        about += " in " + lookIn
    EndIf
    core.TellFailure(agent, IntelEngine_API.LongText(agent.GetDisplayName() + " was asked to find " + about + ", but it is not clear who is meant. It could be: ", told + ". Nobody has set out yet."))
EndFunction

Function Keep(Actor agent, Float began, String[] words, Float[] figures, Form[] things) Global
    {The task has its place: what comes after the way there is written down with it, before anybody sets out. The kind comes last: until
    it is there this is a plain escort (KindOf).}
    LetOthersGo(agent)
    Forget(agent)
    StorageUtil.SetStringValue(agent, "Intel_MeetPlace", words[1])
    StorageUtil.SetFloatValue(agent, "Intel_MeetHour", figures[1])
    StorageUtil.SetIntValue(agent, "Intel_MeetHome", figures[2] as Int)
    ObjectReference goal = things[0] as ObjectReference
    If goal != None
        ; Looked up once, from where the order was given: "the inn" is still that inn when they have come to another town. A door is
        ; walked to as it is; anything else is stood in for by a marker of their own (Core.StandInAt), which nothing else moves.
        If figures[6] == 1.0 || (goal.GetBaseObject() as Door) == None || IntelEngine_Speech.OutsideDoor(goal, words[1])
            ObjectReference own = StorageUtil.GetFormValue(agent, "Intel_MeetMarker") as ObjectReference
            If own == None || own.IsDeleted()
                Form xmarker = Game.GetFormFromFile(0x0000003B, "Skyrim.esm")
                If xmarker != None
                    own = Game.GetPlayer().PlaceAtMe(xmarker, 1, true, false)
                    StorageUtil.SetFormValue(agent, "Intel_MeetMarker", own)
                EndIf
            EndIf
            If own != None
                own.MoveTo(goal, figures[3], figures[4], figures[5], false)
                goal = own
            EndIf
        EndIf
        StorageUtil.SetFormValue(agent, "Intel_MeetGoal", goal)
    EndIf
    StorageUtil.FormListClear(agent, "Intel_MeetAsked")
    If things[1] != None
        StorageUtil.FormListAdd(agent, "Intel_MeetAsked", things[1], false)
    EndIf
    If things[2] != None
        StorageUtil.FormListAdd(agent, "Intel_MeetAsked", things[2], false)
    EndIf
    StorageUtil.SetFloatValue(agent, "Intel_MeetOf", began)
    StorageUtil.SetIntValue(agent, "Intel_MeetKind", figures[0] as Int)
    LookAfter(agent)
EndFunction

String Function Sequel(String[] words, Float[] figures) Global
    {What comes after the way there, for the account of what they set out on.}
    String player = Game.GetPlayer().GetDisplayName()
    If figures[0] == 2.0
        Return ", and to go on from there to " + words[1] + " and wait for " + player
    EndIf
    Return ", and to wait there with them for " + player
EndFunction

; =============================================================================
; ON THE WAY
; =============================================================================

Actor Function Instead(Int slot, Actor agent, Actor target) Global
    {Whom they went to first does not come. Somebody else who was named, is here and comes along is brought in their place: the errand is
    about them all.}
    IntelEngine_Core core = Keeper()
    IntelEngine_Travel travel = core.Travel
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    Int i = 0
    While i < StorageUtil.FormListCount(agent, "Intel_MeetAsked")
        Actor one = StorageUtil.FormListGet(agent, "Intel_MeetAsked", i) as Actor
        If one != None && one != target && core.FindSlotByActor(one) < 0 && !core.WaitsWithoutSlot(one) && !core.RefusesTask(one, "EscortTarget") \
            && travel.CanComeAlong(agent, one) && travel.WantsAlong(agent, one)
            If !core.HoldsTask(slot, agent, began)
                Return None
            EndIf
            StorageUtil.FormListRemove(agent, "Intel_MeetAsked", one, true)
            StorageUtil.SetFormValue(agent, "Intel_TargetNPC", one)
            StorageUtil.SetFormValue(agent, "Intel_DestMarker", one as ObjectReference)
            StorageUtil.SetStringValue(agent, "Intel_Target", one.GetDisplayName())
            core.SlotTargetNames[slot] = one.GetDisplayName()
            ReferenceAlias led = core.GetTargetAlias(slot)
            If led != None
                led.ForceRefTo(one)
            EndIf
            Return one
        EndIf
        i += 1
    EndWhile
    Return None
EndFunction

Function OthersSetOut(Int slot, Actor agent, Actor target) Global
    {The two of them turn to go: so do the others who were named, each asked for themselves. Whoever is busy, away, at odds with one of
    them or has no place left is told by name, and the rest go all the same.}
    IntelEngine_Core core = Keeper()
    Int kind = KindOf(agent)
    If kind == 0 || core.SlotStates[slot] != 3
        Return
    EndIf
    IntelEngine_Travel travel = core.Travel
    Float began = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    String place = StorageUtil.GetStringValue(agent, "Intel_EscortDestName")
    Int waits = StorageUtil.GetIntValue(agent, "Intel_EscortShouldWait")
    While StorageUtil.FormListCount(agent, "Intel_MeetAsked") > 0
        Actor one = StorageUtil.FormListGet(agent, "Intel_MeetAsked", 0) as Actor
        StorageUtil.FormListRemoveAt(agent, "Intel_MeetAsked", 0)
        If one == None || one == target || one == agent
            ; (nobody)
        ElseIf core.FindSlotByActor(one) >= 0 || core.WaitsWithoutSlot(one)
            core.NotifyPlayer(one.GetDisplayName() + " is busy with something else and does not come along.")
        ElseIf !travel.CanComeAlong(agent, one)
            core.NotifyPlayer(one.GetDisplayName() + " is not here to come along.")
        ElseIf core.FindFreeAgentSlot() < 0 || !travel.WantsAlong(agent, one)
            core.DebugMsg("BringAndMeet: " + one.GetDisplayName() + " does not come along (no place left, or at odds with one of them)")
            core.NotifyPlayer(one.GetDisplayName() + " does not come along.")
        Else
            Float[] joining = new Float[1]
            joining[0] = -1.0
            ObjectReference goal = core.TravelStandIn(one, StorageUtil.GetFormValue(agent, "Intel_ReturnMarker") as ObjectReference)
            Float until = -1.0
            If kind == 1
                until = WaitsUntil(core, agent)
            EndIf
            Hold(one, goal, place, StorageUtil.GetIntValue(agent, "Intel_UnlockedHomeCellId"), until)
            Bool goes = travel.BeginJourney(one, place, 0, waits, false, "SkyrimNet dialogue action (with " + agent.GetDisplayName() + ")", "", "", "", "", true, joining, agent, began, false)
            LetGoOfHeld(one)
            If goes && joining[0] >= 0.0 && StorageUtil.GetFloatValue(one, "Intel_TaskAllocatedAt", -1.0) == joining[0]
                StorageUtil.SetFormValue(one, "Intel_PartyLeader", agent)
                StorageUtil.SetFloatValue(one, "Intel_MeetTask", joining[0])
                LookAfter(one)
                If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) == began
                    StorageUtil.FormListAdd(agent, "Intel_MeetParty", one, false)
                Else
                    LetGo(core, one)        ; (called off as they turned to go)
                EndIf
            ElseIf !goes
                core.NotifyPlayer(one.GetDisplayName() + " does not come along.")
            EndIf
        EndIf
        If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != began
            Return
        EndIf
    EndWhile
EndFunction

Bool Function OthersOnTheWay(Actor agent) Global
    {Both are there, and somebody who set out with them is not: they wait for the rest, for two hours at the most and not past the time
    for the way (NoMoreWaiting).}
    If KindOf(agent) == 0
        Return false
    EndIf
    Float now = Utility.GetCurrentGameTime()
    Float since = StorageUtil.GetFloatValue(agent, "Intel_MeetHeldSince", -1.0)
    If since >= 0.0 && (now < since || (now - since) * 24.0 >= 2.0)
        Return false
    EndIf
    IntelEngine_Core core = Keeper()
    Int i = StorageUtil.FormListCount(agent, "Intel_MeetParty") - 1
    While i >= 0
        Actor one = StorageUtil.FormListGet(agent, "Intel_MeetParty", i) as Actor
        If one != None && OnTheirWay(core, one)
            If since < 0.0
                StorageUtil.SetFloatValue(agent, "Intel_MeetHeldSince", now)
                core.DebugMsg(agent.GetDisplayName() + " is there and waits for " + one.GetDisplayName())
            EndIf
            Return true
        EndIf
        i -= 1
    EndWhile
    Return false
EndFunction

Function NoMoreWaiting(Actor agent) Global
    {The time for the way is up: whoever is still on it comes after.}
    If KindOf(agent) != 0
        StorageUtil.SetFloatValue(agent, "Intel_MeetHeldSince", 0.0)
    EndIf
EndFunction

Bool Function OnTheirWay(IntelEngine_Core core, Actor one) Global
    Int slot = OurSlot(core, one)
    Return slot >= 0 && core.SlotStates[slot] == 1
EndFunction

Int Function OurSlot(IntelEngine_Core core, Actor one) Global
    {The slot of the way they began with this order; -1 once they are on something else, or on nothing.}
    Float theirs = StorageUtil.GetFloatValue(one, "Intel_TaskAllocatedAt", -1.0)
    If theirs < 0.0 || StorageUtil.GetFloatValue(one, "Intel_MeetTask", -2.0) != theirs
        Return -1
    EndIf
    Return core.FindSlotByAgent(one)
EndFunction

; =============================================================================
; THERE
; =============================================================================

Float Function WaitsUntil(IntelEngine_Core core, Actor agent) Global
    {An hour was named for the meeting: until then and as long after it as a host waits. -1: none was, or it is so near that they wait as
    long as on any trip.}
    Float until = StorageUtil.GetFloatValue(agent, "Intel_MeetHour", -1.0)
    If until <= 0.0
        Return -1.0
    EndIf
    until += StorageUtil.GetFloatValue(Game.GetPlayer(), "Intel_MeetingTimeoutHours", 5.0) / 24.0
    If until < Utility.GetCurrentGameTime() + core.GetDefaultWaitHours() / 24.0
        Return -1.0
    EndIf
    Return until
EndFunction

Bool Function GoesOnAlone(Int slot, Actor agent, String told) Global
    {The way to them, or with them, has come to nothing (out of time, a locked door, lost). The player expects to be met all the same: they
    go on alone, and tell there what became of it. False: no such order, and it ends as it always did.}
    If KindOf(agent) == 0
        Return false
    EndIf
    If Keeper().ClaimEnd(slot, agent, "escort_target")
        StorageUtil.SetStringValue(agent, "Intel_Result", "gave_up")
        GoesOn(slot, agent, None, told)
    EndIf
    Return true
EndFunction

Bool Function GoesOn(Int slot, Actor agent, Actor target, String without = "") Global
    {The way with them is over: whoever was sent keeps the meeting. With the first kind they wait right there, with whom they brought; with
    the second they go on, alone. without: nobody comes along, and why; the meeting is kept all the same, and the player told there.
    False: this is no such order, or the player is there already, and it ends as any escort does.}
    IntelEngine_Core core = Keeper()
    IntelEngine_Travel travel = core.Travel
    Int kind = KindOf(agent)
    Actor player = Game.GetPlayer()
    If kind == 0
        Return false
    EndIf
    StorageUtil.FormListClear(agent, "Intel_MeetParty")     ; (whoever set out with them has got there, or comes after: nobody calls them back now)
    If kind == 1 && without == "" && agent.GetParentCell() == player.GetParentCell() && agent.Is3DLoaded() && player.GetDistance(agent) < 2000.0
        Return false
    EndIf
    String place = StorageUtil.GetStringValue(agent, "Intel_MeetPlace")
    ObjectReference goal = StorageUtil.GetFormValue(agent, "Intel_MeetGoal") as ObjectReference
    Int home = StorageUtil.GetIntValue(agent, "Intel_MeetHome")
    If kind == 1
        goal = StorageUtil.GetFormValue(agent, "Intel_ReturnMarker") as ObjectReference
        home = 0        ; (they are inside already, with somebody who lives there)
        If without != ""
            home = StorageUtil.GetIntValue(agent, "Intel_UnlockedHomeCellId")
        EndIf
    EndIf
    Float until = WaitsUntil(core, agent)
    String told = without
    If without == "" && kind == 1
        told = agent.GetDisplayName() + " had found " + target.GetDisplayName() + " and come here with them, as asked."
    EndIf
    Int speed = 1
    If agent.Is3DLoaded()
        speed = 0
    EndIf

    ; (Whoever walks with the player does not come back to them in between: as for any order that takes the place of another.)
    StorageUtil.SetIntValue(agent, "Intel_FollowCarried", 1)
    core.ClearSlotRestoreFollower(slot, agent)
    StorageUtil.UnsetIntValue(agent, "Intel_FollowCarried")
    Forget(agent)
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) >= 0.0
        Return true         ; (another order has them by now)
    EndIf
    Hold(agent, goal, place, home, until)
    StorageUtil.UnsetFloatValue(agent, "Intel_MeetToldOf")
    StorageUtil.SetStringValue(agent, "Intel_MeetTold", told)
    Float[] joining = new Float[1]
    joining[0] = -1.0
    Bool goes = travel.BeginJourney(agent, place, speed, 1, false, "Second leg", "", "", "", "", true, joining, None, -1.0, true)
    LetGoOfHeld(agent)
    If goes && joining[0] >= 0.0
        StorageUtil.SetFloatValue(agent, "Intel_MeetToldOf", joining[0])      ; (this trip's, and no later one's)
        LookAfter(agent)
    EndIf
    If !goes
        StorageUtil.UnsetStringValue(agent, "Intel_MeetTold")
        core.UndoLateStart(agent)
        core.ReleaseLinger(agent)
        core.NotifyPlayer(agent.GetDisplayName() + " could not go on to " + place + ".")
    ElseIf kind == 1 && without == "" && target != None
        StorageUtil.SetFormValue(target, "Intel_WaitsBeside", agent)
    EndIf
    Return true
EndFunction

Bool Function WaitsBeside(Actor one) Global
    {Brought along by somebody who waits here for the player: they wait for as long as that one does.}
    Actor beside = StorageUtil.GetFormValue(one, "Intel_WaitsBeside") as Actor
    If beside == None
        Return false
    EndIf
    IntelEngine_Core core = Keeper()
    Int slot = core.FindSlotByAgent(beside)
    Return slot >= 0 && core.SlotTaskTypes[slot] == "travel" && core.SlotStates[slot] <= 2 && ToldThere(beside) != ""
EndFunction

String Function ToldThere(Actor npc) Global
    {What the player is told when they meet, as long as the trip it belongs to is the one they are on.}
    Float of = StorageUtil.GetFloatValue(npc, "Intel_MeetToldOf", -1.0)
    If of >= 0.0 && of != StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
        Return ""
    EndIf
    Return StorageUtil.GetStringValue(npc, "Intel_MeetTold")
EndFunction

String Function WithCompany(Actor npc, String line) Global
    {The meeting after an order of this kind: whom they brought, or why nobody came, said with it once.}
    String told = ToldThere(npc)
    If told == ""
        Return line
    EndIf
    Return IntelEngine_API.LongText(line + " ", told)
EndFunction

; ---- A place that was looked up when the order was given, for the trip that begins next (Travel.BeginJourney).

Function Hold(Actor npc, ObjectReference goal, String place, Int home, Float until) Global
    StorageUtil.SetStringValue(npc, "Intel_HeldPlace", place)
    StorageUtil.SetIntValue(npc, "Intel_HeldHome", home)
    StorageUtil.SetFloatValue(npc, "Intel_HeldUntilDay", until)
    StorageUtil.SetFormValue(npc, "Intel_HeldGoal", goal)
EndFunction

ObjectReference Function HeldGoal(Actor npc, String place) Global
    ObjectReference goal = StorageUtil.GetFormValue(npc, "Intel_HeldGoal") as ObjectReference
    If goal == None || goal.IsDeleted() || StorageUtil.GetStringValue(npc, "Intel_HeldPlace") != place
        Return None
    EndIf
    Return goal
EndFunction

Function LetGoOfHeld(Actor npc) Global
    StorageUtil.UnsetFormValue(npc, "Intel_HeldGoal")
    StorageUtil.UnsetStringValue(npc, "Intel_HeldPlace")
    StorageUtil.UnsetIntValue(npc, "Intel_HeldHome")
    StorageUtil.UnsetFloatValue(npc, "Intel_HeldUntilDay")
EndFunction

; =============================================================================
; OVER
; =============================================================================

Function LookAfter(Actor one) Global
    StorageUtil.FormListAdd(Keeper(), "Intel_MeetOrders", one, false)
EndFunction

Function OrdersOver() Global
    {Every look (NPCTasks.CheckLingeringTargets; nothing to do as long as nobody has such an order). However a task ends, called off or failed
    on the way, whoever set out with them goes back to their own day as well; on one that has got there that list is empty by now (GoesOn).
    What is left on somebody goes once they have no task: another order may be writing its own there.}
    IntelEngine_Core core = Keeper()
    Int i = StorageUtil.FormListCount(core, "Intel_MeetOrders") - 1
    While i >= 0
        Actor one = StorageUtil.FormListGet(core, "Intel_MeetOrders", i) as Actor
        If one == None
            StorageUtil.FormListRemoveAt(core, "Intel_MeetOrders", i)
        Else
            If KindOf(one) == 0
                LetOthersGo(one)
            EndIf
            If StorageUtil.GetFloatValue(one, "Intel_TaskAllocatedAt", -1.0) < 0.0
                StorageUtil.FormListRemove(core, "Intel_MeetOrders", one, true)
                Forget(one)
                StorageUtil.UnsetStringValue(one, "Intel_MeetTold")
                StorageUtil.UnsetFloatValue(one, "Intel_MeetToldOf")
                StorageUtil.UnsetFloatValue(one, "Intel_MeetTask")
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

Function Forget(Actor agent) Global
    StorageUtil.UnsetIntValue(agent, "Intel_MeetKind")
    StorageUtil.UnsetFloatValue(agent, "Intel_MeetOf")
    StorageUtil.UnsetStringValue(agent, "Intel_MeetPlace")
    StorageUtil.UnsetFormValue(agent, "Intel_MeetGoal")
    StorageUtil.UnsetIntValue(agent, "Intel_MeetHome")
    StorageUtil.UnsetFloatValue(agent, "Intel_MeetHour")
    StorageUtil.UnsetFloatValue(agent, "Intel_MeetHeldSince")
    StorageUtil.FormListClear(agent, "Intel_MeetAsked")
EndFunction

Function LetOthersGo(Actor agent) Global
    IntelEngine_Core core = Keeper()
    While StorageUtil.FormListCount(agent, "Intel_MeetParty") > 0
        Actor one = StorageUtil.FormListGet(agent, "Intel_MeetParty", 0) as Actor
        StorageUtil.FormListRemoveAt(agent, "Intel_MeetParty", 0)
        If one != None
            LetGo(core, one)
        EndIf
    EndWhile
EndFunction

Function LetGo(IntelEngine_Core core, Actor one) Global
    {The way they began with this order ends where they are, if they are still on it: their own day, or the player, has them again.}
    Int slot = OurSlot(core, one)
    If slot >= 0
        StorageUtil.SetStringValue(one, "Intel_Result", "cancelled")
        core.ClearSlotRestoreFollower(slot, one)
        core.ReleaseLinger(one)
    EndIf
EndFunction
