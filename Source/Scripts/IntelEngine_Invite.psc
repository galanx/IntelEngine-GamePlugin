Scriptname IntelEngine_Invite Hidden
{4.4: several people asked to a meeting, each for themselves: "ask Maren, Orvald and the steward of Riften to meet me at the old mill tomorrow evening".
The player is asked once whether that is to be done. One messenger goes from one to the next; those who stand together are asked together. Nobody
is fetched, and nobody is put in the calendar before they have said yes themselves (AskToCome: one request to the model for each). Whoever says no
stays as they are. Whoever is held by a quest, has something else arranged or finds no row left in the calendar is not asked, and nobody is asked
twice for the same meeting. In the player's hearing each says their own answer; of the others the messenger tells, once and in one piece.
On the messenger: Intel_InviteOf (the stamp of the errand it belongs to), InvitePlace, InviteDay, InviteWhy, InviteGoal and InviteHome (the
place as it was meant when the order was given), the lists InviteTodo (still to be asked), InviteAsked with InviteNumbers (asked, no answer yet),
InviteHeard (asked in the player's hearing), InviteComing, and what became of the others in InviteTold.
On whoever was asked: Intel_InvitedTo, InvitedFor (place and day), InvitedGoal, InvitedHome.}

Int Function AskToCome(Actor akPerson, Actor akMessenger, String asPlace, String asWhen, String asWhy) Global Native
Int Function HasAnswered(Int aiNumber) Global Native
String Function TheirWords(Int aiNumber) Global Native

IntelEngine_Core Function Keeper() Global
    Return Quest.GetQuest("IntelEngine") as IntelEngine_Core
EndFunction

Bool Function Invites(Actor agent, Float errand = -1.0) Global
    {Is the errand they are on now a round of invitations? errand: its stamp, for a step that belongs to one: false once another has begun.}
    Float of = StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0)
    Return of >= 0.0 && of == StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -2.0) && (errand < 0.0 || errand == of)
EndFunction

; =============================================================================
; THE ORDER
; =============================================================================

Bool Function Invite(Actor agent, String people, String place, String meetTime, String why, String origin) Global
    Return InviteRound(agent, people, place, meetTime, why, origin, None, -1.0)
EndFunction

Bool Function InviteRound(Actor agent, String people, String place, String meetTime, String why, String origin, Actor fixedGuest, Float fixedDay) Global
    {Invitations by name use the list and time as spoken. For an offer the leader and appointment day were checked together.
    Use that actor throughout, even if a namesake is nearer or the name reads like several names.}
    IntelEngine_Core core = Keeper()
    If core == None || agent == None || agent.IsDead() || agent.IsInCombat() || core.RefusesTask(agent, "DeliverMessage")
        Return false
    EndIf
    IntelEngine_Schedule calendar = core.Schedule
    Actor player = Game.GetPlayer()
    String who = agent.GetDisplayName()
    If calendar == None || (fixedGuest == None && IntelEngine_Meet.Unsaid(people)) || (fixedGuest && (fixedGuest == player || fixedGuest == agent))
        Return false
    EndIf
    If IntelEngine_Meet.Unsaid(place)
        core.TellFailure(agent, who + " was asked to invite people, but not where " + player.GetDisplayName() + " will meet them. Nobody has been asked yet.")
        Return false
    EndIf
    ; (The place as it is meant here and now. "The docks" are other docks to somebody who lives in another town.)
    ObjectReference goal = None
    Int home = 0
    If IntelEngine.ResolveSkyrimNetPlace(agent, place) == None
        goal = IntelEngine.ResolveAnyDestination(agent, place)
        home = IntelEngine.GetLastResolvedHomeCellId()
        If goal == None
            core.Travel.TellNoWay(agent, place, false, "invite people to")
            Return false
        EndIf
    EndIf
    Float day = fixedDay
    If fixedGuest == None
        Float hour = -1.0
        If !IntelEngine_Meet.Unsaid(meetTime)
            hour = IntelEngine.ParseTimeCondition(meetTime)
        EndIf
        If hour < 0.0
            core.TellFailure(agent, who + " was asked to invite people to " + place + ", but it is not clear when they are to be there. Nobody has been asked yet.")
            Return false
        EndIf
        Float clockNow = Utility.GetCurrentGameTime()
        day = IntelEngine.CalculateTargetGameTime(hour, (clockNow - Math.Floor(clockNow)) * 24.0)
    EndIf
    Float now = Utility.GetCurrentGameTime()
    If (day - now) * 24.0 < SOONEST_HOURS()
        core.TellFailure(agent, who + " was asked to invite people to " + place + " " + WhenWords(day) + ": that is too soon to go from one to the next and ask. Nobody has been asked yet.")
        Return false
    EndIf
    If IntelEngine_Meet.Unsaid(why)
        why = ""
    EndIf
    If Invites(agent) && StorageUtil.GetStringValue(agent, "Intel_InvitePlace") == place && Math.Abs(StorageUtil.GetFloatValue(agent, "Intel_InviteDay") - day) < SAME_DAY()
        core.DebugMsg("InviteOthers: " + who + " is on that round already")      ; (the same order handed over twice)
        Return false
    EndIf

    ; ---- whom
    Actor[] party = new Actor[10]
    Int many = 0
    Int i = 0
    If fixedGuest
        party[0] = fixedGuest
        many = 1
    Else
        String[] names = StringUtil.Split(IntelEngine.CommaList(people), ",")
        While i < names.Length
            String named = core.Travel.TrimSpaces(names[i])
            If !IntelEngine_Meet.Unsaid(named)
                ; By name, or by office and hold ("the jarl of Riften": whoever that is now), as any message finds whom it is for.
                Actor one = player
                If named != player.GetDisplayName()
                    one = IntelEngine_Speech.MessageRecipient(named, agent)
                EndIf
                If one == None
                    String doubt = IntelEngine_Speech.RecipientDoubt(named)
                    If doubt != ""
                        doubt = " It could be " + doubt + "."
                    EndIf
                    core.TellFailure(agent, IntelEngine_API.LongText(who + " cannot tell who is meant by \"" + named + "\".", doubt, " Each of them has to be named, or said by office and hold. Nobody has been asked yet."))
                    Return false
                EndIf
                If one != player && one != agent && party.Find(one) < 0
                    If many >= party.Length
                        core.TellFailure(agent, who + " can ask ten people on one round, and more were named. Nobody has been asked yet.")
                        Return false
                    EndIf
                    party[many] = one
                    many += 1
                EndIf
            EndIf
            i += 1
        EndWhile
    EndIf
    If many == 0
        Return false
    EndIf

    ; ---- who can come at all, and for whom there is room: known before anybody is sent
    Int room = calendar.FreeRows()
    Actor[] ask = new Actor[10]
    Int count = 0
    String all = ""
    String[] others = new String[10]
    Int left = 0
    i = 0
    While i < many
        String hindered = Hindered(core, party[i])
        If hindered == "" && AskedAlready(party[i], place, day)
            hindered = "has been asked already"
        ElseIf hindered == "" && count >= room
            hindered = "there is no row left in the calendar"
        EndIf
        If hindered == ""
            ask[count] = party[i]
            count += 1
            If all == ""
                all = party[i].GetDisplayName()
            Else
                all = IntelEngine_API.LongText(all, ", " + party[i].GetDisplayName())
            EndIf
        Else
            others[left] = party[i].GetDisplayName() + ": " + hindered
            left += 1
        EndIf
        i += 1
    EndWhile
    If count == 0
        core.TellFailure(agent, IntelEngine_API.LongText(who + " was asked to invite people to " + place + ", and none of them can be asked: ", Joined(others, left), ". Nobody was sent."))
        Return false
    EndIf

    Float before = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
    String shown = calendar.ShownTime(HourOf(day))
    Int says = core.ShowTaskConfirmationForAction(agent, IntelEngine_API.LongText(who + " wants to ask ", all + " to come to " + place + ", " + shown + "."), "DeliverMessage", origin)
    If says == 1
        core.ToldNotNow(agent, "ask people to come to " + place)
        Return false
    ElseIf says == 2
        If fixedGuest
            core.NotifyPlayer("No invitation was sent. Check the messenger's availability and the settings for follower deliveries.")
        EndIf
        Return false
    EndIf
    If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) != before
        Return false        ; (sent on something else while the player was thinking about it)
    EndIf

    ; ---- the first of them, as any message is taken; the rest follow from there (Next). All of it is written down before that: whoever
    ; stands beside them is asked before the call has come back.
    If StorageUtil.FormListFind(core, "Intel_InviteOrders", agent) >= 0
        Take(core, agent)       ; (of an earlier round that was called off: whoever has said yes to that one comes)
        CalledOff(core, agent)
        StorageUtil.FormListRemove(core, "Intel_InviteOrders", agent, true)
    EndIf
    Forget(agent)
    StorageUtil.SetFormValue(agent, "Intel_InviteGoal", goal)
    StorageUtil.SetIntValue(agent, "Intel_InviteHome", home)
    StorageUtil.SetStringValue(agent, "Intel_InvitePlace", place)
    StorageUtil.SetStringValue(agent, "Intel_InviteWhy", why)
    StorageUtil.SetFloatValue(agent, "Intel_InviteDay", day)
    i = 1
    While i < count
        StorageUtil.FormListAdd(agent, "Intel_InviteTodo", ask[i], false)
        i += 1
    EndWhile
    i = 0
    While i < left
        StorageUtil.StringListAdd(agent, "Intel_InviteTold", others[i])
        i += 1
    EndWhile
    String words = IntelEngine_API.LongText(player.GetDisplayName() + " asks you to come to " + place + ", " + WhenWords(day), Reason(why)) + "."
    If !core.NPCTasks.DeliverMessageFrom(agent, ask[0].GetDisplayName(), words, "none", "none", "Invitation", Question(), player, "", ask[0])
        If !Invites(agent)
            Forget(agent)
        EndIf
        Return false
    EndIf
    core.NotifyPlayer(who + " went to invite people to " + place)
    Return true
EndFunction

Function Underway(Actor agent, Float began) Global
    {The errand has its place (NPCTasks.DeliverMessageFrom): this round is its.}
    StorageUtil.SetFloatValue(agent, "Intel_InviteOf", began)
    StorageUtil.FormListAdd(Keeper(), "Intel_InviteOrders", agent, false)
EndFunction

Float Function SOONEST_HOURS() Global
    Return 1.0
EndFunction

Float Function SAME_DAY() Global
    Return 0.05
EndFunction

String Function Question() Global
    Return "Will you come?"
EndFunction

String Function Reason(String why) Global
    If why == ""
        Return ""
    EndIf
    Return " (" + why + ")"
EndFunction

Float Function HourOf(Float day) Global
    {The hour of a day as the calendar counts it: 24 and more for the days after today.}
    Return (day - Math.Floor(Utility.GetCurrentGameTime())) * 24.0
EndFunction

String Function WhenWords(Float day) Global
    {That day as it is said now, in the words the time reader knows: "tomorrow 18:00" is "today 18:00" once the night is over.}
    Float now = Utility.GetCurrentGameTime()
    Int minutes = ((day - Math.Floor(day)) * 1440.0 + 0.5) as Int
    Int date = Math.Floor(day)
    If minutes >= 1440
        minutes -= 1440
        date += 1
    EndIf
    String clock = (minutes / 60) + ":"
    If minutes / 60 < 10
        clock = "0" + clock
    EndIf
    If minutes % 60 < 10
        clock += "0"
    EndIf
    clock += minutes % 60
    Int days = date - Math.Floor(now)
    If days <= 0
        Return "today " + clock
    ElseIf days == 1
        Return "tomorrow " + clock
    EndIf
    Return "in " + days + " days " + clock
EndFunction

String Function Hindered(IntelEngine_Core core, Actor one) Global
    {Why somebody is not asked, or not arranged with after a yes; "": nothing stands in the way. One appointment each is all the calendar has.}
    If one == None || one.IsDead() || one.IsDisabled()
        Return "is not to be found"
    ElseIf core.HeldByTheGame(one) || core.IsUnsuitableTaskAgent(one)
        Return "cannot leave what they are doing"
    ElseIf core.Travel.MeetingKeptBySetting(one)
        Return "is kept from being sent off by the settings"
    ElseIf core.Schedule.FindScheduleSlotByAgent(one) >= 0
        Return "has something else arranged"
    EndIf
    Return ""
EndFunction

Bool Function AskedAlready(Actor one, String place, Float day) Global
    {Nobody is asked twice for the same meeting, whoever asks and whatever they said to it.}
    Float asked = StorageUtil.GetFloatValue(one, "Intel_InvitedFor", -1.0)
    Return asked >= 0.0 && Math.Abs(asked - day) < SAME_DAY() && StorageUtil.GetStringValue(one, "Intel_InvitedTo") == place
EndFunction

; =============================================================================
; ON THE ROUND (NPCTasks)
; =============================================================================

Bool Function Asked(Actor agent, Actor target, Bool heard, Float errand = -1.0) Global
    {The invitation has been said to them, and to whoever else of them stands there with them. The messenger does not wait for the answers.
    heard: in the player's hearing. errand: whose hand-over this is; a round that has begun meanwhile asks its own people and not this one.
    False: no such round.}
    Float began = StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0)
    If !Invites(agent, began) || (errand >= 0.0 && errand != began)
        Return false
    EndIf
    IntelEngine_Core core = Keeper()
    AskOne(agent, target, heard)
    If !Invites(agent, began)
        Return true
    EndIf
    Int i = StorageUtil.FormListCount(agent, "Intel_InviteTodo") - 1
    While i >= 0
        Actor one = StorageUtil.FormListGet(agent, "Intel_InviteTodo", i) as Actor
        If one != None && one.GetParentCell() == target.GetParentCell() && one.GetDistance(target) < 1500.0 && Hindered(core, one) == ""
            If !Invites(agent, began)
                Return true
            EndIf
            StorageUtil.FormListRemoveAt(agent, "Intel_InviteTodo", i)
            AskOne(agent, one, heard)
        EndIf
        If !Invites(agent, began)
            Return true
        EndIf
        i -= 1
    EndWhile
    Return true
EndFunction

Function AskOne(Actor agent, Actor one, Bool heard) Global
    Float began = StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0)
    If AskedAlready(one, StorageUtil.GetStringValue(agent, "Intel_InvitePlace"), StorageUtil.GetFloatValue(agent, "Intel_InviteDay"))
        Return      ; (a game loaded in between: they were asked before)
    EndIf
    Int number = AskToCome(one, agent, StorageUtil.GetStringValue(agent, "Intel_InvitePlace"), WhenWords(StorageUtil.GetFloatValue(agent, "Intel_InviteDay")), StorageUtil.GetStringValue(agent, "Intel_InviteWhy"))
    If !Invites(agent, began)
        Return
    EndIf
    StorageUtil.SetStringValue(one, "Intel_InvitedTo", StorageUtil.GetStringValue(agent, "Intel_InvitePlace"))
    StorageUtil.SetFloatValue(one, "Intel_InvitedFor", StorageUtil.GetFloatValue(agent, "Intel_InviteDay"))
    StorageUtil.SetFormValue(one, "Intel_InvitedGoal", StorageUtil.GetFormValue(agent, "Intel_InviteGoal"))
    StorageUtil.SetIntValue(one, "Intel_InvitedHome", StorageUtil.GetIntValue(agent, "Intel_InviteHome"))
    If heard
        StorageUtil.FormListAdd(agent, "Intel_InviteHeard", one, false)
    EndIf
    StorageUtil.IntListAdd(agent, "Intel_InviteNumbers", number)
    StorageUtil.FormListAdd(agent, "Intel_InviteAsked", one)
EndFunction

ObjectReference Function PlaceMeant(Actor one, String place, String origin) Global
    {For an appointment somebody was invited to: the place as it was meant when the order was given, whatever its name means where they are.
    None: any other appointment.}
    If origin != "Invitation" || StorageUtil.GetStringValue(one, "Intel_InvitedTo") != place
        Return None
    EndIf
    ObjectReference meant = StorageUtil.GetFormValue(one, "Intel_InvitedGoal") as ObjectReference
    If meant != None && meant.IsDeleted()
        Return None
    EndIf
    Return meant
EndFunction

Bool Function Next(Int slot, Actor agent, String notReached = "", Float errand = -1.0) Global
    {Done with one of them: on to the next, on the same errand. notReached: they were not asked, and why. False: nobody is left to ask, or this
    is no such round (errand: as in Asked).}
    Float began = StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0)
    If !Invites(agent, began) || (errand >= 0.0 && errand != began)
        Return false
    EndIf
    IntelEngine_Core core = Keeper()
    Actor done = StorageUtil.GetFormValue(agent, "Intel_TargetNPC") as Actor
    If done != None && notReached != ""
        StorageUtil.StringListAdd(agent, "Intel_InviteTold", done.GetDisplayName() + ": " + notReached)
    EndIf
    Float day = StorageUtil.GetFloatValue(agent, "Intel_InviteDay")
    While StorageUtil.FormListCount(agent, "Intel_InviteTodo") > 0
        Actor one = StorageUtil.FormListGet(agent, "Intel_InviteTodo", 0) as Actor
        StorageUtil.FormListRemoveAt(agent, "Intel_InviteTodo", 0)
        String hindered = Hindered(core, one)
        If !Invites(agent, began)
            Return true
        EndIf
        If hindered == "" && (day - Utility.GetCurrentGameTime()) * 24.0 < 0.5
            hindered = "it was too late to ask"
        EndIf
        If hindered == ""
            String words = IntelEngine_API.LongText(Game.GetPlayer().GetDisplayName() + " asks you to come to " \
                + StorageUtil.GetStringValue(agent, "Intel_InvitePlace") + ", " + WhenWords(day), Reason(StorageUtil.GetStringValue(agent, "Intel_InviteWhy"))) + "."
            If !Invites(agent, began)
                Return true
            EndIf
            Return core.NPCTasks.DeliverNext(slot, agent, one, words, Question())
        ElseIf one != None
            StorageUtil.StringListAdd(agent, "Intel_InviteTold", one.GetDisplayName() + ": " + hindered)
        EndIf
    EndWhile
    Return false
EndFunction

Bool Function CameToNothing(Int slot, Actor agent, String why, Float errand = -1.0) Global
    {The way to one of them has come to nothing: on to the next, or back to the player with what there is to tell. False: no such round
    (errand: as in Asked).}
    Float began = StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0)
    If !Invites(agent, began) || (errand >= 0.0 && errand != began)
        Return false
    EndIf
    If !Next(slot, agent, why, began) && Invites(agent, began)
        Keeper().NPCTasks.BeginDeliveryReturn(slot, agent)
    EndIf
    Return true
EndFunction

; =============================================================================
; THE ANSWERS
; =============================================================================

Function Answers() Global
    {Every look (NPCTasks.CheckLingeringTargets; nothing to do as long as nobody is on such a round). A yes is arranged as soon as it has come.
    Called off on the way: whoever has said yes comes, the others are not asked, and nothing of it stays on the messenger.}
    IntelEngine_Core core = Keeper()
    Int i = StorageUtil.FormListCount(core, "Intel_InviteOrders") - 1
    While i >= 0
        Actor agent = StorageUtil.FormListGet(core, "Intel_InviteOrders", i) as Actor
        If agent == None
            StorageUtil.FormListRemoveAt(core, "Intel_InviteOrders", i)
        Else
            Take(core, agent)
            If !Invites(agent)
                CalledOff(core, agent)
                If StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0) < 0.0 && StorageUtil.FormListCount(agent, "Intel_InviteAsked") == 0
                    StorageUtil.FormListRemove(core, "Intel_InviteOrders", agent, true)
                    Forget(agent)
                EndIf
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

Function CalledOff(IntelEngine_Core core, Actor agent) Global
    {No report will come: one notice of who has said yes, for they are in the calendar and will be there.}
    String come = ""
    Int i = 0
    While i < StorageUtil.StringListCount(agent, "Intel_InviteComing")
        If come != ""
            come = IntelEngine_API.LongText(come, ", ")
        EndIf
        come = IntelEngine_API.LongText(come, StorageUtil.StringListGet(agent, "Intel_InviteComing", i))
        i += 1
    EndWhile
    StorageUtil.StringListClear(agent, "Intel_InviteComing")
    If come != ""
        core.NotifyPlayer("Still coming to " + StorageUtil.GetStringValue(agent, "Intel_InvitePlace") + ": " + come + ".")
    EndIf
EndFunction

Function Take(IntelEngine_Core core, Actor agent) Global
    Float began = StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0)
    If began < 0.0
        Return
    EndIf
    Int i = StorageUtil.FormListCount(agent, "Intel_InviteAsked") - 1
    While i >= 0
        Int number = StorageUtil.IntListGet(agent, "Intel_InviteNumbers", i)
        Int says = HasAnswered(number)
        ; An old reply belongs only to the same round, same row and same request. A cancelled round may still keep an earlier yes.
        If StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0) != began || i >= StorageUtil.IntListCount(agent, "Intel_InviteNumbers") || StorageUtil.IntListGet(agent, "Intel_InviteNumbers", i) != number
            Return
        EndIf
        If says != 0
            Actor one = StorageUtil.FormListGet(agent, "Intel_InviteAsked", i) as Actor
            ; (Off the list first: the calendar asks other scripts, and a second look would arrange it twice.)
            StorageUtil.FormListRemoveAt(agent, "Intel_InviteAsked", i)
            StorageUtil.IntListRemoveAt(agent, "Intel_InviteNumbers", i)
            If one != None
                String words = TheirWords(number)
                If StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0) != began
                    Return
                EndIf
                Became(core, agent, one, says, words, began)
                If StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0) != began
                    Return
                EndIf
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

Function Became(IntelEngine_Core core, Actor agent, Actor one, Int says, String words, Float began) Global
    String name = one.GetDisplayName()
    String place = StorageUtil.GetStringValue(agent, "Intel_InvitePlace")
    Float day = StorageUtil.GetFloatValue(agent, "Intel_InviteDay")
    String shown = WhenWords(day)
    String quoted = ""
    If words != ""
        quoted = " (\"" + words + "\")"
    EndIf
    String told = "gave no clear answer"
    If says == 2
        told = "does not come" + quoted
    ElseIf says == 1
        String hindered = Hindered(core, one)
        If hindered == "" && core.Schedule.FindFreeScheduleSlot() < 0
            hindered = "there is no row left in the calendar"
        ElseIf hindered == "" && (day - Utility.GetCurrentGameTime()) * 24.0 < 0.25
            hindered = "it is too late by now"
        EndIf
        If StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0) != began
            Return
        EndIf
        If hindered != ""
            told = "would have come, but " + hindered
        ElseIf core.Schedule.ScheduleMeeting(one, place, shown, "Invitation")
            If StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0) != began
                Return
            EndIf
            told = "comes" + quoted
            If StorageUtil.StringListCount(agent, "Intel_InviteComing") == 0
                ; One line in the journal for the whole meeting: with the first who has said yes.
                IntelEngine_Threads threads = Quest.GetQuest("IntelEngine_Threads") as IntelEngine_Threads
                ObjectReference at = StorageUtil.GetFormValue(agent, "Intel_InviteGoal") as ObjectReference
                If at == None
                    at = IntelEngine.ResolveSkyrimNetPlace(one, place)
                EndIf
                If threads != None && at != None
                    threads.OpenMeeting(one, at, day - Utility.GetCurrentGameTime() + StorageUtil.GetFloatValue(Game.GetPlayer(), "Intel_MeetingTimeoutHours", 5.0) / 24.0)
                EndIf
            EndIf
            If StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0) != began
                Return
            EndIf
            StorageUtil.StringListAdd(agent, "Intel_InviteComing", name)
        Else
            told = "would have come, but nothing could be arranged"
        EndIf
    EndIf
    If says == 1 || says == 2
        String about = agent.GetDisplayName() + " asked " + name + ", for " + Game.GetPlayer().GetDisplayName() + ", to come to " + place + " " + shown + ". " + name + " "
        core.SendPersistentMemory(one, agent, IntelEngine_API.LongText(about, told, "."))
        If StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0) != began
            Return
        EndIf
        If StorageUtil.FormListFind(agent, "Intel_InviteHeard", one) >= 0 && core.NPCTasks.WithThePlayer(one)
            core.SendTaskNarration(one, IntelEngine_API.LongText(about, told, "."), agent)      ; (they say it themselves: nothing for the messenger to tell)
            Return
        EndIf
    EndIf
    StorageUtil.StringListAdd(agent, "Intel_InviteTold", IntelEngine_API.LongText(name + ": ", told))
EndFunction

Bool Function StillWaits(Actor agent) Global
    {Beside the player again, and the last of them may have been asked a moment ago: a few looks more, and then it is told as it is.}
    If !Invites(agent)
        Return false
    EndIf
    Float began = StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0)
    Take(Keeper(), agent)
    If !Invites(agent, began)
        Return false
    EndIf
    Int looks = StorageUtil.GetIntValue(agent, "Intel_InviteLooks") + 1
    StorageUtil.SetIntValue(agent, "Intel_InviteLooks", looks)
    Return looks <= 6 && StorageUtil.FormListCount(agent, "Intel_InviteAsked") > 0
EndFunction

String Function Report(Actor agent) Global
    {Back with the player, or done where the player stands: what became of everybody who was named, each once; "" when there is nothing to tell that
    the player has not heard. Whoever has not answered by now has given no word, and is not arranged with later.}
    If !Invites(agent)
        Return ""
    EndIf
    Float began = StorageUtil.GetFloatValue(agent, "Intel_InviteOf", -1.0)
    IntelEngine_Core core = Keeper()
    Take(core, agent)
    If !Invites(agent, began)
        Return ""
    EndIf
    If StorageUtil.StringListCount(agent, "Intel_InviteTold") == 0 && StorageUtil.FormListCount(agent, "Intel_InviteAsked") == 0
        Forget(agent)
        Return ""
    EndIf
    String line = agent.GetDisplayName() + " was asked to invite people to " + StorageUtil.GetStringValue(agent, "Intel_InvitePlace") + ", " + WhenWords(StorageUtil.GetFloatValue(agent, "Intel_InviteDay")) + ", and tells what became of it. "
    Int count = StorageUtil.StringListCount(agent, "Intel_InviteTold")
    Int i = 0
    While i < count
        line = IntelEngine_API.LongText(line, StorageUtil.StringListGet(agent, "Intel_InviteTold", i), ". ")
        i += 1
    EndWhile
    i = 0
    While i < StorageUtil.FormListCount(agent, "Intel_InviteAsked")
        Actor one = StorageUtil.FormListGet(agent, "Intel_InviteAsked", i) as Actor
        If one != None
            line = IntelEngine_API.LongText(line, one.GetDisplayName(), ": has given no word yet. ")
        EndIf
        i += 1
    EndWhile
    If !Invites(agent, began)
        Return ""
    EndIf
    Forget(agent)
    Return line
EndFunction

Function Forget(Actor agent) Global
    StorageUtil.UnsetFloatValue(agent, "Intel_InviteOf")
    StorageUtil.UnsetStringValue(agent, "Intel_InvitePlace")
    StorageUtil.UnsetStringValue(agent, "Intel_InviteWhy")
    StorageUtil.UnsetFloatValue(agent, "Intel_InviteDay")
    StorageUtil.UnsetFormValue(agent, "Intel_InviteGoal")
    StorageUtil.UnsetIntValue(agent, "Intel_InviteHome")
    StorageUtil.UnsetIntValue(agent, "Intel_InviteLooks")
    StorageUtil.FormListClear(agent, "Intel_InviteHeard")
    StorageUtil.FormListClear(agent, "Intel_InviteTodo")
    StorageUtil.FormListClear(agent, "Intel_InviteAsked")
    StorageUtil.IntListClear(agent, "Intel_InviteNumbers")
    StorageUtil.StringListClear(agent, "Intel_InviteTold")
    StorageUtil.StringListClear(agent, "Intel_InviteComing")
EndFunction

String Function Joined(String[] lines, Int count) Global
    String all = ""
    Int i = 0
    While i < count
        If i > 0
            all = IntelEngine_API.LongText(all, "; ")
        EndIf
        all = IntelEngine_API.LongText(all, lines[i])
        i += 1
    EndWhile
    Return all
EndFunction
