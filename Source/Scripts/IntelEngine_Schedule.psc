Scriptname IntelEngine_Schedule extends Quest
{
    IntelEngine Scheduling System

    Handles time-based task scheduling:
    - "Meet me after sunset"
    - "Come to my room at dawn"
    - "Wait for me until midnight"

    NPCs wait until the scheduled time, then execute their task.
}

; =============================================================================
; PROPERTIES
; =============================================================================

IntelEngine_Core Property Core Auto
IntelEngine_Travel Property Travel Auto
IntelEngine_NPCTasks Property NPCTasks Auto

; =============================================================================
; CONSTANTS - Game Time Hours
; =============================================================================

Float Property HOUR_DAWN = 5.0 AutoReadOnly
Float Property HOUR_SUNRISE = 6.0 AutoReadOnly
Float Property HOUR_MORNING = 8.0 AutoReadOnly
Float Property HOUR_MIDDAY = 12.0 AutoReadOnly
Float Property HOUR_AFTERNOON = 14.0 AutoReadOnly
Float Property HOUR_EVENING = 18.0 AutoReadOnly
Float Property HOUR_SUNSET = 19.0 AutoReadOnly
Float Property HOUR_DUSK = 20.0 AutoReadOnly
Float Property HOUR_NIGHT = 22.0 AutoReadOnly
Float Property HOUR_MIDNIGHT = 0.0 AutoReadOnly

; How many hours before meeting time the NPC departs
; Gives pathfinding time to navigate across the map
Float Property DEPARTURE_BUFFER_HOURS = 2.0 AutoReadOnly

; Someone a quest of the game holds when their arranged hour comes is asked again this often, this many times.
Int Property SCHEDULE_HELD_TRIES = 8 AutoReadOnly
Float Property SCHEDULE_HELD_WAIT_HOURS = 0.25 AutoReadOnly
; A meeting due with every task slot taken tries again this often (B3: a slot is usually freed within moments, by one who
; already waits at their own meeting going on without theirs: Travel.WantSlotForMeeting).
Float Property SCHEDULE_SLOT_WAIT_HOURS = 0.05 AutoReadOnly

; =============================================================================
; SCHEDULED TASK TRACKING
; =============================================================================

; Separate from main slots - scheduled tasks wait before using a slot
Actor[] ScheduledAgents
String[] ScheduledDestinations
Float[] ScheduledTimes           ; When the NPC should be at the destination
String[] ScheduledTaskTypes
String[] ScheduledTargetNames    ; Target NPC name for fetch/deliver tasks
String[] ScheduledMessages       ; Message content for deliver tasks
String[] ScheduledMeetLocations  ; Meeting location for delivery-with-meeting
String[] ScheduledMeetTimes      ; Meeting time condition for delivery-with-meeting
; Schedule states (0=pending, 1=dispatched, 2=meeting_active) are stored via
; StorageUtil.GetIntValue(npc, "Intel_ScheduledState", 0) instead of a script
; array. This avoids a Papyrus VM limitation where new array variables added
; to recompiled scripts cannot be initialized on old saves ("Cannot create an
; array into a non-array variable").
Int ScheduledCount = 0
Int Property MAX_SCHEDULED = 10 AutoReadOnly

; =============================================================================
; INITIALIZATION
; =============================================================================

Event OnInit()
    RegisterForModEvent("IntelEngine_MeetingOffer", "OnPartnerOffer")
    ; Nothing here may call another script: an OnInit that waits on Core while Core's first Maintenance waits for
    ; this OnInit to finish left the whole quest stuck on new games (3.8.2; dashboard empty, MCM frozen). The
    ; game-time tick is asked for by RestartMonitoring, which Maintenance calls on the first load too.
    InitializeScheduleArrays()
EndEvent

; NOTE: Quest scripts do NOT receive OnPlayerLoadGame events.
; Core.Maintenance() calls RestartMonitoring() on every game load instead.

Function RestartMonitoring()
    {Restart the schedule update loop after game load. Called by Core.Maintenance().
    Quest scripts don't receive OnPlayerLoadGame ? this is the equivalent.
    Script-level arrays survive save/load, so scheduled tasks are still intact.}
    RegisterForModEvent("IntelEngine_MeetingOffer", "OnPartnerOffer")
    RegisterForModEvent("IntelEngine_Unsigned", "OnUnsigned")
    RegisterForModEvent("IntelEngine_UnsignedNotice", "OnUnsignedNotice")
    RestoreUnsigned()
    If !ScheduledAgents
        InitializeScheduleArrays()
    EndIf

    ; Safety: if arrays still None after init attempt (shouldn't happen), bail
    If !ScheduledAgents
        Core.DebugMsg("Schedule: arrays still None after init - skipping recount")
        ScheduledCount = 0
        RegisterForNextDispatch()
        return
    EndIf

    ; Re-count from arrays — ScheduledCount can desync on reload
    Int count = 0
    Int i = 0
    While i < MAX_SCHEDULED
        If ScheduledAgents[i] != None
            count += 1
        EndIf
        i += 1
    EndWhile
    ScheduledCount = count

    ; Re-register the game-time update loop — uses dispatch-aware interval
    Core.DebugMsg("Schedule monitoring restarted (" + ScheduledCount + " tasks pending)")
    RegisterForNextDispatch()
EndFunction

Function InitializeScheduleArrays()
    ScheduledAgents = new Actor[10]
    ScheduledDestinations = new String[10]
    ScheduledTimes = new Float[10]
    ScheduledTaskTypes = new String[10]
    ScheduledTargetNames = new String[10]
    ScheduledMessages = new String[10]
    ScheduledMeetLocations = new String[10]
    ScheduledMeetTimes = new String[10]
    ScheduledCount = 0
EndFunction

; =============================================================================
; MAIN API - Schedule Meeting
; =============================================================================

Bool Function ScheduleMeeting(Actor akNPC, String destination, String timeCondition, String taskOrigin = "Schedule")
    {Schedule NPC to travel to destination at a specific time.}
    Return BookMeeting(akNPC, destination, timeCondition, taskOrigin, -1.0, -1.0, -1.0)
EndFunction

Bool Function BookMeeting(Actor akNPC, String destination, String timeCondition, String taskOrigin, Float trip, Float prior, Float onward)
    {A two-stop order may only replace the appointment that was there when the order began.
    A normal meeting keeps the existing confirmation and replacement rules.}

    If akNPC == None || akNPC.IsDead()
        Return false
    EndIf
    If destination == ""
        Core.SendTaskNarration(akNPC, akNPC.GetDisplayName() + " was asked to schedule a meeting but no destination was provided.")
        Return false
    EndIf

    ; A place nobody can find is no place to meet: said now, before the player is asked and before anyone is told
    ; it is agreed. It used to be put in the calendar and announced, and only fell through when the hour came ("I get
    ; the popup but nothing gets scheduled"; "meet Dromeda at . I should already be there").
    ObjectReference invitedTo = IntelEngine_Invite.PlaceMeant(akNPC, destination, taskOrigin)     ; (4.4: the place as whoever invited them meant it)
    If destination != "none" && invitedTo == None && IntelEngine.ResolveSkyrimNetPlace(akNPC, destination) == None && IntelEngine.ResolveAnyDestination(akNPC, destination) == None
        Core.DebugMsg("Schedule: no meeting for " + akNPC.GetDisplayName() + ": '" + destination + "' is no place that can be found")
        Core.TellFailure(akNPC, akNPC.GetDisplayName() + " does not know a place called '" + destination + "' to meet at: nothing was arranged.")
        Return false
    EndIf

    ; Shared scheduling scaffolding: time parse ? MCM confirm ? override ? allocate
    String meetingDescription = "meet"
    If destination != "none"
        meetingDescription += " at " + destination
    EndIf
    Int slot = ReserveAppointment(akNPC, "travel", meetingDescription, timeCondition, "ScheduleMeeting", taskOrigin, trip, prior)
    If slot < 0
        Return false
    EndIf

    Float appointment = StorageUtil.GetFloatValue(akNPC, "Intel_ScheduledStartTime", -1.0)
    If ScheduledAgents[slot] != akNPC || (trip >= 0.0 && StorageUtil.GetFloatValue(akNPC, "Intel_SecondLegOf", -1.0) != trip)
        Return false
    EndIf
    Float targetHour = StorageUtil.GetFloatValue(akNPC, "Intel_ScheduledHour")
    Float meetingGameTime = ScheduledTimes[slot]

    ; Meeting-specific: store destination + player name
    ScheduledDestinations[slot] = destination
    StorageUtil.SetStringValue(akNPC, "Intel_ScheduledDest", destination)
    StorageUtil.SetStringValue(akNPC, "Intel_MeetingPlayerName", Game.GetPlayer().GetDisplayName())

    ; Also cancel any active meeting task
    If StorageUtil.GetIntValue(akNPC, "Intel_IsScheduledMeeting") == 1
        Int activeSlot = Core.FindSlotByAgent(akNPC)
        If activeSlot >= 0
            Core.ClearSlot(activeSlot, true)
        ElseIf Travel && Travel.HoldsActor(akNPC)
            ; B3: the meeting they wait at without a slot ends the same way.
            Travel.EndWaitWithoutSlot(akNPC)
        EndIf
    EndIf

    ; Calculate distance-based departure buffer (C++ estimates travel hours)
    ; NOTE: CalculateDeadlineFromDistance uses straight-line GetPosition() distance.
    ; When the NPC is in an interior cell, coordinates are in a different space from
    ; exterior targets, producing wildly inflated estimates (e.g., 6h for a 2-min walk).
    ; Cap the buffer so the NPC departs no earlier than halfway to the meeting time,
    ; and never later than the meeting itself.
    Float currentGameTime = Utility.GetCurrentGameTime()
    Float hoursUntilMeeting = (meetingGameTime - currentGameTime) * 24.0
    ; Match the actual trip's name precedence. An anchor suffices for an estimate, without moving a travel marker.
    ObjectReference destRef = invitedTo
    If destRef == None
        destRef = IntelEngine.ResolveSkyrimNetPlace(akNPC, destination)
    EndIf
    If destRef == None
        destRef = IntelEngine.ResolveAnyDestination(akNPC, destination)
    EndIf
    Float travelHoursEstimate = DEPARTURE_BUFFER_HOURS
    If destRef != None
        Float travelDeadline = IntelEngine.CalculateDeadlineFromDistance(akNPC, destRef, false, 1.0, 12.0)
        travelHoursEstimate = (travelDeadline - currentGameTime) * 24.0
    EndIf
    ; Cap: don't depart more than 75% of the time until meeting (leaves scheduling room)
    ; and ensure at least DEPARTURE_BUFFER_HOURS minimum if there's enough time
    Float maxBuffer = hoursUntilMeeting * 0.75
    If maxBuffer < DEPARTURE_BUFFER_HOURS && hoursUntilMeeting > DEPARTURE_BUFFER_HOURS
        maxBuffer = DEPARTURE_BUFFER_HOURS
    EndIf
    If travelHoursEstimate > maxBuffer
        Core.DebugMsg("Departure buffer capped: " + travelHoursEstimate + "h -> " + maxBuffer + "h (meeting in " + hoursUntilMeeting + "h)")
        travelHoursEstimate = maxBuffer
    EndIf
    ; A place lookup can yield. Neither a later booking nor a cancelled one inherits this estimate.
    If !OwnsAppointment(slot, akNPC, appointment)
        Return false
    EndIf
    If onward > 0.0
        travelHoursEstimate = onward  ; estimated from the first stop, not from where the order was given
    EndIf
    StorageUtil.SetFloatValue(akNPC, "Intel_ScheduledDepartureHours", travelHoursEstimate)
    Core.DebugMsg("Departure buffer for " + akNPC.GetDisplayName() + ": " + travelHoursEstimate + "h (meeting in " + hoursUntilMeeting + "h)")

    If taskOrigin != "Invitation"       ; (one of several who were invited: the messenger tells of all of them at once)
        Core.NotifyPlayer(akNPC.GetDisplayName() + " will " + meetingDescription + " " + ShownTime(targetHour))
    EndIf
    Core.DebugMsg("Scheduled: " + akNPC.GetDisplayName() + " ? " + destination + " at game time " + meetingGameTime + " (hour " + targetHour + ", condition='" + timeCondition + "')")

    ; 4.0: the meeting goes in the journal ("Meet <name> at <place>") until the waiting time after it is over
    IntelEngine_Threads threads = Quest.GetQuest("IntelEngine_Threads") as IntelEngine_Threads
    If threads != None && destRef != None && taskOrigin != "Invitation"     ; (one line for all who were invited: IntelEngine_Invite)
        Float waitHours = StorageUtil.GetFloatValue(Game.GetPlayer(), "Intel_MeetingTimeoutHours", 5.0)
        If OwnsAppointment(slot, akNPC, appointment)
            threads.OpenMeeting(akNPC, destRef, (meetingGameTime - currentGameTime) + waitHours / 24.0)
        EndIf
    EndIf

    RegisterForNextDispatch()
    Return true
EndFunction

; =============================================================================
; SCHEDULE FETCH / DELIVER
; =============================================================================

Bool Function ScheduleFetch(Actor akNPC, String targetName, String timeCondition, String taskOrigin = "Schedule")
    {Schedule fetching a person at a future time.}

    If akNPC == None || akNPC.IsDead()
        Return false
    EndIf
    If targetName == ""
        Core.SendTaskNarration(akNPC, akNPC.GetDisplayName() + " was asked to schedule fetching someone but no target was specified.")
        Return false
    EndIf

    Int slot = PrepareScheduleSlot(akNPC, "fetch_npc", "fetch " + targetName, timeCondition, "ScheduleFetch", taskOrigin)
    If slot < 0
        Return false
    EndIf

    Float targetHour = StorageUtil.GetFloatValue(akNPC, "Intel_ScheduledHour")

    ; Fetch-specific: store target name
    ScheduledTargetNames[slot] = targetName
    StorageUtil.SetStringValue(akNPC, "Intel_ScheduledTargetName", targetName)

    Core.NotifyPlayer(akNPC.GetDisplayName() + " will fetch " + targetName + " " + ShownTime(targetHour))
    Core.DebugMsg("Scheduled fetch: " + akNPC.GetDisplayName() + " ? fetch " + targetName + " at game time " + ScheduledTimes[slot])

    RegisterForNextDispatch()
    Return true
EndFunction

Bool Function ScheduleDelivery(Actor akNPC, String targetName, String msgContent, String timeCondition, String meetLocation = "none", String meetTime = "none", String taskOrigin = "Schedule")
    {Schedule delivering a message to someone at a future time.
    If meetLocation and meetTime are provided, the recipient will also
    be scheduled to travel to that location after receiving the message.}

    ; 4.3: arranged in conversation, so it is from whoever spoke to them just now (NPCTasks.DeliverMessage).
    Actor sender = None
    If akNPC != None && Core.PlayerJustSpokeNear(akNPC)
        sender = Game.GetPlayer()
    EndIf
    Return ScheduleDeliveryFrom(akNPC, targetName, msgContent, timeCondition, meetLocation, meetTime, taskOrigin, sender, "")
EndFunction

Bool Function ScheduleDeliveryFrom(Actor akNPC, String targetName, String msgContent, String timeCondition, String meetLocation, String meetTime, String taskOrigin, Actor akSender, String senderName)
    {ScheduleDelivery for a message somebody sent (akSender, or only their name, or neither: nobody on record).}
    If akNPC == None || akNPC.IsDead()
        Return false
    EndIf
    If targetName == ""
        Core.SendTaskNarration(akNPC, akNPC.GetDisplayName() + " was asked to schedule a delivery but no target was specified.")
        Return false
    EndIf

    ; Whom it is for is settled now, where it is said: "the jarl" is still this hold's when the messenger sets off from
    ; somewhere else, and somebody who has to ask which Jon is meant can do so while the player is there.
    Actor recipient = NPCTasks.MessageFor(akNPC, targetName, akSender)
    If recipient == None
        Return false
    EndIf
    targetName = recipient.GetDisplayName()
    If recipient == Game.GetPlayer()
        Core.NotifyPlayer(targetName + " is already right here; no delivery was arranged.")
        Return false
    EndIf

    Int slot = PrepareScheduleSlot(akNPC, "deliver_message", "deliver a message to " + targetName, timeCondition, "ScheduleDelivery", taskOrigin)
    If slot < 0
        Return false
    EndIf

    Float targetHour = StorageUtil.GetFloatValue(akNPC, "Intel_ScheduledHour")

    ; Delivery-specific: store target, message, meeting data
    ScheduledTargetNames[slot] = targetName
    ScheduledMessages[slot] = msgContent
    ScheduledMeetLocations[slot] = meetLocation
    ScheduledMeetTimes[slot] = meetTime
    StorageUtil.SetStringValue(akNPC, "Intel_ScheduledTargetName", targetName)
    StorageUtil.SetStringValue(akNPC, "Intel_ScheduledMessage", msgContent)
    StorageUtil.SetStringValue(akNPC, "Intel_ScheduledMeetLocation", meetLocation)
    StorageUtil.SetStringValue(akNPC, "Intel_ScheduledMeetTime", meetTime)
    StorageUtil.SetFormValue(akNPC, "Intel_ScheduledRecipient", recipient)
    If akSender != None
        StorageUtil.SetFormValue(akNPC, "Intel_ScheduledFrom", akSender)
        senderName = akSender.GetDisplayName()
    Else
        StorageUtil.UnsetFormValue(akNPC, "Intel_ScheduledFrom")
    EndIf
    StorageUtil.SetStringValue(akNPC, "Intel_ScheduledFromName", senderName)
    StorageUtil.SetIntValue(akNPC, "Intel_ScheduledTicket", IntelEngine_Speech.NewMessageErrand())

    Core.NotifyPlayer(akNPC.GetDisplayName() + " will deliver message to " + targetName + " " + ShownTime(targetHour))
    Core.DebugMsg("Scheduled delivery: " + akNPC.GetDisplayName() + " ? message to " + targetName + " at game time " + ScheduledTimes[slot])

    RegisterForNextDispatch()
    Return true
EndFunction

; =============================================================================
; SHARED SCHEDULING SCAFFOLDING
;
; Consolidates the common pattern shared by ScheduleMeeting, ScheduleFetch,
; and ScheduleDelivery: time parsing ? MCM confirmation ? override existing ?
; find free slot ? store common data + persistence.
;
; Returns: schedule slot index (>= 0) on success, -1 on failure.
; Callers then store task-specific data and notify the player.
; =============================================================================

Int Function PrepareScheduleSlot(Actor akNPC, String taskType, String taskDescription, String timeCondition, String scheduleActionName = "", String taskOrigin = "Schedule")
    Return ReserveAppointment(akNPC, taskType, taskDescription, timeCondition, scheduleActionName, taskOrigin, -1.0, -1.0)
EndFunction

Bool Function OwnsAppointment(Int slot, Actor who, Float appointment)
    ; A missing stamp still matches an old save, only while the row still belongs to them.
    Return ScheduledAgents[slot] == who && StorageUtil.GetFloatValue(who, "Intel_ScheduledStartTime", -1.0) == appointment
EndFunction

Bool Function BookingUnchanged(Actor who, Float trip, Float prior)
    {A completed appointment frees its place. Only another live booking or a change of trip blocks the order.}
    If trip >= 0.0 && (StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0) != trip || StorageUtil.GetIntValue(who, "Intel_State", -1) < 1)
        Return false
    EndIf
    Float booked = StorageUtil.GetFloatValue(who, "Intel_ScheduledStartTime", -1.0)
    Return booked < 0.0 || booked == prior
EndFunction

Int Function ReserveAppointment(Actor akNPC, String taskType, String taskDescription, String timeCondition, String scheduleActionName, String taskOrigin, Float trip, Float prior)
    {Shared scheduling setup. Handles time parsing, per-action confirmation, slot override,
    and common data storage. Returns slot index or -1 on failure.
    After success, callers store task-specific data into ScheduledTargetNames,
    ScheduledMessages, etc. and call RegisterForNextDispatch().}

    ; Parse time condition
    Float targetHour = IntelEngine.ParseTimeCondition(timeCondition)
    If targetHour < 0.0
        If timeCondition != ""
            ; A time was named and could not be read: nothing is arranged, and they are told. It used to become "this
            ; evening" without a word, in the popup and in the calendar ("tomorrow at 10 am" fell back to the evening).
            Core.DebugMsg("Schedule: the time '" + timeCondition + "' could not be read: nothing arranged")
            Core.TellFailure(akNPC, akNPC.GetDisplayName() + " could not make out when that was meant to be (\"" + timeCondition + "\"): nothing was arranged.")
            Return -1
        EndIf
        targetHour = HOUR_EVENING
    EndIf
    Float currentHour = GetCurrentGameHour()
    Float targetGameTime = IntelEngine.CalculateTargetGameTime(targetHour, currentHour)

    If trip < 0.0
        prior = StorageUtil.GetFloatValue(akNPC, "Intel_ScheduledStartTime", -1.0)
    EndIf
    ; Per-action confirmation prompt — BEFORE clearing any existing schedules
    String npcName = akNPC.GetDisplayName()
    String promptText = npcName + " wants to " + taskDescription + " " + ShownTime(targetHour) + "."
    Int confirmResult = Core.ShowTaskConfirmationForAction(akNPC, promptText, scheduleActionName, taskOrigin)
    If confirmResult == 1
        Core.ToldNotNow(akNPC, taskDescription)
        Return -1
    ElseIf confirmResult == 2
        ; Silence or a closed window gives no evidence that anyone proposed or rejected a plan.
        ; Say so: the prompt can also end without a choice (it timed out, or closed), and a meeting that
        ; silently never happens looks like a bug to the player.
        Core.NotifyPlayer("Not scheduled: " + npcName + " will not " + taskDescription + ".")
        Return -1
    EndIf

    ; 4.4: which appointment this is, for a click on its row (Core.IsRowOf). By the clock alone, two made in one moment were the same
    ; one: a fetch called off on the page took the fetch that had just replaced it. Asked for here, before anything is looked up:
    ; asking another script lets others in. (One from an older save has the clock's own time, which is not given a second time.)
    Float made = Core.TaskStamp()
    If Core.SameStamp(made, StorageUtil.GetFloatValue(akNPC, "Intel_ScheduledStartTime", -1.0))
        made = Core.TaskStamp()
    EndIf

    ; A new booking may have taken the slot while the player was answering.
    If taskOrigin == "Partner meeting" && PartnerOccupied(akNPC)
        Return -1
    EndIf
    If !BookingUnchanged(akNPC, trip, prior)
        Return -1
    EndIf
    YieldUnsigned(akNPC)
    ; Override any existing schedule for this NPC (after confirmation)
    Int existingSchedule = FindScheduleSlotByAgent(akNPC)
    If existingSchedule >= 0
        Core.DebugMsg("PrepareScheduleSlot: " + akNPC.GetDisplayName() + " already scheduled ? overriding")
        If !BookingUnchanged(akNPC, trip, prior)
            Return -1
        EndIf
        If ScheduledAgents[existingSchedule] == akNPC
            ClearScheduleSlot(existingSchedule)
        EndIf
        prior = -1.0
    EndIf

    ; Find a schedule slot
    Int slot = FindFreeScheduleSlot()
    If slot < 0
        Core.SendTaskNarration(akNPC, akNPC.GetDisplayName() + " has too many scheduled tasks already.")
        Core.NotifyPlayer("Not scheduled: all " + MAX_SCHEDULED + " schedule slots are in use.")
        Return -1
    EndIf

    ; Store common schedule data
    If !BookingUnchanged(akNPC, trip, prior) || ScheduledAgents[slot] != None
        Return -1
    EndIf
    ScheduledAgents[slot] = akNPC
    ScheduledDestinations[slot] = ""
    ScheduledTimes[slot] = targetGameTime
    ScheduledTaskTypes[slot] = taskType
    ScheduledTargetNames[slot] = ""
    ScheduledMessages[slot] = ""
    ScheduledMeetLocations[slot] = ""
    ScheduledMeetTimes[slot] = ""
    StorageUtil.SetIntValue(akNPC, "Intel_ScheduledState", 0)  ; pending
    ScheduledCount += 1

    ; Persist common fields on actor
    StorageUtil.SetStringValue(akNPC, "Intel_ScheduledDest", "")
    StorageUtil.SetFloatValue(akNPC, "Intel_ScheduledTime", targetGameTime)
    StorageUtil.SetStringValue(akNPC, "Intel_ScheduledType", taskType)
    StorageUtil.SetStringValue(akNPC, "Intel_ScheduledOrigin", taskOrigin)
    StorageUtil.SetFloatValue(akNPC, "Intel_ScheduledStartTime", made)
    If trip >= 0.0
        ; Stamp it before yielding back to the trip so an immediate cancellation can release it.
        StorageUtil.SetIntValue(akNPC, "Intel_SecondLeg", 1)
        StorageUtil.SetFloatValue(akNPC, "Intel_SecondLegOf", trip)
    EndIf
    StorageUtil.SetStringValue(akNPC, "Intel_ScheduledReason", taskDescription)
    StorageUtil.SetFloatValue(akNPC, "Intel_ScheduledHour", targetHour)

    Return slot
EndFunction

; =============================================================================
; MCM DISPLAY
; =============================================================================

String Function GetScheduleDisplay(Int slot)
    {Get task description for a schedule slot -- left column in MCM}

    If slot < 0 || slot >= MAX_SCHEDULED || ScheduledAgents[slot] == None
        Return "Empty"
    EndIf

    String npcName = ScheduledAgents[slot].GetDisplayName()
    String taskType = ScheduledTaskTypes[slot]

    If taskType == "travel"
        Return npcName + " @ " + ScheduledDestinations[slot]
    ElseIf taskType == "fetch_npc"
        Return npcName + ": fetch " + ScheduledTargetNames[slot]
    ElseIf taskType == "deliver_message"
        Return npcName + ": msg to " + ScheduledTargetNames[slot]
    EndIf
    Return npcName + ": " + taskType
EndFunction

String Function GetScheduleStatus(Int slot)
    {Get timing status for a schedule slot -- right column in MCM}

    If slot < 0 || slot >= MAX_SCHEDULED || ScheduledAgents[slot] == None
        Return ""
    EndIf

    Float hoursUntil = (ScheduledTimes[slot] - Utility.GetCurrentGameTime()) * 24.0
    Int schedState = StorageUtil.GetIntValue(ScheduledAgents[slot], "Intel_ScheduledState", 0)

    If schedState == 0
        If hoursUntil <= 0.0
            Return "overdue"
        ElseIf hoursUntil < 1.0
            Return "very soon"
        Else
            Return "in ~" + (hoursUntil as Int) + "h"
        EndIf
    ElseIf schedState == 1
        If hoursUntil <= 0.0
            Return "en route, overdue"
        ElseIf hoursUntil < 1.0
            Return "en route, soon"
        Else
            Return "en route, ~" + (hoursUntil as Int) + "h"
        EndIf
    ElseIf schedState == 2
        Return "meeting"
    EndIf
    Return ""
EndFunction

Float Function GetCurrentGameHour()
    {Get current game hour (0-24)}
    Float gameTime = Utility.GetCurrentGameTime()
    Float dayFraction = gameTime - Math.Floor(gameTime)
    Return dayFraction * 24.0
EndFunction

String Function GetPreciseTimeDescription(Float hour)
    ; C++ handles all time formatting logic (stale-bytecode-safe)
    return IntelEngine.GetPreciseTimeDescription(hour, Utility.GetCurrentGameTime())
EndFunction

; The time of an appointment as the player reads it. In English as before ("tomorrow 8 AM"); in a language with a pack
; on the clock of twenty-four hours, through the pack ("tomorrow at 20:30" -> "morgen um 20:30"): AM and PM are no
; part of German, French, Russian or Spanish. What the model is told stays GetPreciseTimeDescription's English.
String Function ShownTime(Float hour)
    String english = GetPreciseTimeDescription(hour)
    If IntelEngine.TextLanguage() == ""
        Return english
    EndIf
    String prefix = ""
    If StringUtil.Find(english, "tomorrow ") == 0
        prefix = "tomorrow "
    ElseIf StringUtil.Find(english, "in ") == 0
        Int days = StringUtil.Find(english, " days ")
        If days > 3
            prefix = StringUtil.Substring(english, 0, days + 6)
        EndIf
    EndIf
    Float h = hour
    While h >= 24.0
        h -= 24.0
    EndWhile
    Int whole = h as Int
    Int minute = ((h - whole) * 60.0) as Int
    String clock = whole + ":"
    If minute < 10
        clock += "0"
    EndIf
    clock += minute
    Return IntelEngine.L(prefix + "at " + clock)
EndFunction

String Function GetTimeDescription(Float hour)
    ; C++ handles hour-to-description mapping
    return IntelEngine.GetTimeDescription(hour)
EndFunction

; =============================================================================
; SCHEDULE MANAGEMENT
; =============================================================================

Int Function FindFreeScheduleSlot()
    Int i = 0
    While i < MAX_SCHEDULED
        If ScheduledAgents[i] == None
            Return i
        EndIf
        i += 1
    EndWhile
    Return -1
EndFunction

Int Function FreeRows()
    {4.4. How many more appointments fit in (IntelEngine_Invite asks no more people than that).}
    Int count = 0
    Int i = 0
    While i < MAX_SCHEDULED
        If ScheduledAgents[i] == None
            count += 1
        EndIf
        i += 1
    EndWhile
    Return count
EndFunction

Int Function FindScheduleSlotByAgent(Actor npc)
    {Find the schedule slot assigned to a specific NPC. Returns -1 if not found.}
    Int i = 0
    While i < MAX_SCHEDULED
        If ScheduledAgents[i] == npc
            Return i
        EndIf
        i += 1
    EndWhile
    Return -1
EndFunction

Float Function GetMeetingDue(Actor npc)
    Int slot = FindScheduleSlotByAgent(npc)
    If slot >= 0 && ScheduledTaskTypes[slot] == "travel"
        Return ScheduledTimes[slot]
    EndIf
    Return 0.0
EndFunction

Function ClearScheduleSlot(Int slot)
    If slot < 0 || slot >= MAX_SCHEDULED
        Return
    EndIf

    Actor npc = ScheduledAgents[slot]
    If npc != None
        ; A completed meeting has already reported its result through Travel.
        If StorageUtil.GetStringValue(npc, "Intel_ScheduledOrigin") == "Partner meeting"
            IntelEngine_API.PartnerMeeting(npc, "cancelled")
        EndIf
        If ScheduledTaskTypes[slot] == "travel" && StorageUtil.GetIntValue(npc, "Intel_StorylineScheduled", 0) > 0
            IntelEngine_Threads threads = Quest.GetQuest("IntelEngine_Threads") as IntelEngine_Threads
            If threads != None
                threads.OnMeetingOutcome(npc, "npc_late")
            EndIf
        EndIf
        StorageUtil.UnsetStringValue(npc, "Intel_ScheduledDest")
        StorageUtil.UnsetFloatValue(npc, "Intel_ScheduledTime")
        StorageUtil.UnsetStringValue(npc, "Intel_ScheduledType")
        StorageUtil.UnsetStringValue(npc, "Intel_ScheduledTargetName")
        StorageUtil.UnsetStringValue(npc, "Intel_ScheduledMessage")
        StorageUtil.UnsetStringValue(npc, "Intel_ScheduledMeetLocation")
        StorageUtil.UnsetStringValue(npc, "Intel_ScheduledMeetTime")
        StorageUtil.UnsetFormValue(npc, "Intel_ScheduledRecipient")
        StorageUtil.UnsetFormValue(npc, "Intel_ScheduledFrom")
        StorageUtil.UnsetStringValue(npc, "Intel_ScheduledFromName")
        StorageUtil.UnsetIntValue(npc, "Intel_ScheduledTicket")
        StorageUtil.UnsetFloatValue(npc, "Intel_ScheduledDepartureHours")
        StorageUtil.UnsetFloatValue(npc, "Intel_ScheduledHour")
        If StorageUtil.GetStringValue(npc, "Intel_ScheduledOrigin") == "Second leg"
            StorageUtil.UnsetFloatValue(npc, "Intel_SecondLegOf")
            StorageUtil.UnsetIntValue(npc, "Intel_SecondLeg")
        EndIf
        StorageUtil.UnsetStringValue(npc, "Intel_ScheduledOrigin")
        StorageUtil.UnsetFloatValue(npc, "Intel_ScheduledStartTime")
        StorageUtil.UnsetStringValue(npc, "Intel_ScheduledReason")
        StorageUtil.UnsetIntValue(npc, "Intel_ScheduleHeldTries")
        StorageUtil.UnsetIntValue(npc, "Intel_ScheduleHeldBeside")
        StorageUtil.UnsetFloatValue(npc, "Intel_ScheduleHeldUntil")
        StorageUtil.UnsetIntValue(npc, "Intel_ScheduleSlotWaitTold")
    EndIf

    ScheduledAgents[slot] = None
    ScheduledDestinations[slot] = ""
    ScheduledTimes[slot] = 0.0
    ScheduledTaskTypes[slot] = ""
    ScheduledTargetNames[slot] = ""
    ScheduledMessages[slot] = ""
    ScheduledMeetLocations[slot] = ""
    ScheduledMeetTimes[slot] = ""
    If npc != None
        StorageUtil.UnsetIntValue(npc, "Intel_ScheduledState")
    EndIf

    ; Count what is really there. Subtracting one went wrong when an empty slot was cleared (the dashboard
    ; could ask for that): the count reached zero with a meeting still waiting, and it was never dispatched.
    Int remaining = 0
    Int n = 0
    While n < MAX_SCHEDULED
        If ScheduledAgents[n] != None
            remaining += 1
        EndIf
        n += 1
    EndWhile
    ScheduledCount = remaining
EndFunction

Function SetScheduleState(Int slot, Int newState)
    {Set the dispatch state for a schedule slot. 0=pending, 1=dispatched, 2=meeting_active}
    If slot >= 0 && slot < MAX_SCHEDULED && ScheduledAgents[slot] != None
        StorageUtil.SetIntValue(ScheduledAgents[slot], "Intel_ScheduledState", newState)
    EndIf
EndFunction

Function ClearScheduleSlotByAgent(Actor npc)
    {Clear schedule slot by NPC reference. Called when meeting completes or times out.}
    If npc == None
        Return
    EndIf
    Int i = 0
    While i < MAX_SCHEDULED
        If ScheduledAgents[i] == npc
            ClearScheduleSlot(i)
            Return
        EndIf
        i += 1
    EndWhile
EndFunction

Bool Function HasFutureScheduleForAgent(Actor npc)
    {Returns true if the NPC has a schedule slot with a time in the future.
    Used by ClearSlot to avoid wiping a newly scheduled meeting when
    the current task completes.}
    If npc == None
        Return false
    EndIf
    Float now = Utility.GetCurrentGameTime()
    Int i = 0
    While i < MAX_SCHEDULED
        ; Pending (state 0) counts as well: a meeting whose hour has just passed but which has not been
        ; dispatched yet (the player slept through it) must not be wiped because another task of the NPC ended.
        ; Only a row that has not been dispatched yet. A row in state 1 or 2 belongs to the trip that is ending:
        ; keeping it because its hour was still ahead left a phantom "dispatched" entry behind.
        If ScheduledAgents[i] == npc && StorageUtil.GetIntValue(npc, "Intel_ScheduledState", -1) == 0
            Return true
        EndIf
        i += 1
    EndWhile
    Return false
EndFunction

; =============================================================================
; UPDATE LOOP - Check for due schedules
; =============================================================================

Event OnUpdateGameTime()
    CheckAndDispatchPendingTasks()

    ; Once per game hour: take IntelEngine packages off NPCs that no task, linger or story accounts for.
    Core.SweepIfDue()

    ; Heartbeat: ensure monitoring loops are alive.
    ; Papyrus VM stack dumps (from MCM browsing, mod overload, etc.) can kill
    ; RegisterForSingleUpdate callbacks. The Schedule loop runs on game-time
    ; timers which are more resilient, so we re-kick both from here.
    If Travel
        Travel.EnsureMonitoringAlive()
    EndIf
    If NPCTasks
        NPCTasks.EnsureMonitoringAlive()
    EndIf

    ; Continue checking — sleep until next task is due (or 1 game hour if nothing pending)
    RegisterForNextDispatch()
EndEvent

; Real-time fallback: RegisterForSingleUpdateGameTime is unreliable for short
; intervals (< 1 game hour) during cell transitions or heavy script load.
; When a dispatch is imminent, RegisterForNextDispatch starts a real-time timer
; that fires here as a reliable backup.
Event OnUpdate()
    CheckAndDispatchPendingTasks()
    RegisterForNextDispatch()
EndEvent

Bool[] _dispatching

Function ExecuteScheduledTask(Int slot)
    ; The real-time and the game-time event both dispatch, and after a wait or sleep they arrive together.
    ; The row is only marked dispatched further down, after calls that let the other one in: it started the
    ; trip a second time, was refused as a duplicate, announced "It is off" and deleted the row.
    If !_dispatching
        _dispatching = new Bool[10]
    EndIf
    If slot < 0 || slot >= 10 || _dispatching[slot]
        Return
    EndIf
    _dispatching[slot] = true
    RunScheduledTask(slot)
    _dispatching[slot] = false
EndFunction

Function RunScheduledTask(Int slot)
    ; Read ALL data from arrays BEFORE clearing the slot
    Actor npc = ScheduledAgents[slot]
    If npc == None
        ClearScheduleSlot(slot)
        Return
    EndIf
    ; Keep both parts of the row identity. The same person can book the same hour again.
    Float appointment = StorageUtil.GetFloatValue(npc, "Intel_ScheduledStartTime", -1.0)
    String destination = ScheduledDestinations[slot]
    String taskType = ScheduledTaskTypes[slot]
    Float meetingGameTime = ScheduledTimes[slot]
    String targetName = ScheduledTargetNames[slot]
    String msgContent = ScheduledMessages[slot]
    String meetLoc = ScheduledMeetLocations[slot]
    String meetTimeStr = ScheduledMeetTimes[slot]
    String taskOrigin = StorageUtil.GetStringValue(npc, "Intel_ScheduledOrigin", "Schedule")

    Core.DebugMsg("Executing scheduled task for " + npc.GetDisplayName() + ": " + taskType + " ? " + destination)

    ; Check if NPC is still valid
    If npc.IsDead()
        Core.DebugMsg("Scheduled NPC is invalid or dead")
        If OwnsAppointment(slot, npc, appointment)
            ClearScheduleSlot(slot)
        EndIf
        Return
    EndIf

    ; Held by the game right now (a real quest's scene, an objective of the player's that points at them): what was
    ; arranged waits and is tried again, SCHEDULE_HELD_TRIES times a quarter of a game hour apart. 4.0 called a meeting
    ; off at the first look and dropped a fetch or a message without a word (a scene of the background, the bard's
    ; songs or a chat at the inn, holds nobody: Core.HeldByTheGame).
    Bool held = Core.HeldByTheGame(npc)
    If !OwnsAppointment(slot, npc, appointment)
        Return
    EndIf
    ; A departure buffer may run out while the first leg of this very order is still on the road.
    ; Only a pending continuation waits. An independent appointment still takes precedence.
    Bool firstOnWay = false
    ; 4.3.2 records this origin but neither Intel_SecondLeg nor Intel_SecondLegOf.
    ; Deferral needs no ownership stamp. A cancellation still does (Core.CallsOffSecondStop).
    Bool linkedStop = taskType == "travel" && taskOrigin == "Second leg"
    Float observedOrder = -1.0
    If linkedStop
        Float trip = StorageUtil.GetFloatValue(npc, "Intel_SecondLegOf", -1.0)
        Int first = Core.FindSlotByAgent(npc)
        observedOrder = StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0)
        ; ReleaseAgent drops Intel_State before the task stamp and alias. Do not interrupt the handoff.
        Int actorState = StorageUtil.GetIntValue(npc, "Intel_State", -1)
        ; ClaimCurrentEnd hides the slot before GivesWay narrates. A zero
        ; state still belongs to the first task until ReleaseAgent cleans up.
        Bool closing = actorState == 0 || (first < 0 && actorState < 0 && observedOrder >= 0.0)
        ; After ReleaseAgent removes both keys it still owns the alias
        ; until the calendar and packages are clean. A claimed slot is
        ; invisible to FindSlotByAgent. Check only on this rare handoff.
        If first < 0 && actorState < 0 && !closing
            Int j = 0
            While j < Core.MAX_SLOTS && !closing
                ReferenceAlias prior = Core.GetAgentAlias(j)
                closing = prior && prior.GetActorReference() == npc
                j += 1
            EndWhile
        EndIf
        Bool releasing = closing || (first >= 0 && actorState < 0)
        If first >= 0
            firstOnWay = Core.SlotTaskTypes[first] == "travel" && Core.SlotStates[first] == 1
        Else
            ; Older saves can retain the actor's own state without its alias. Do not infer a first leg from a name alone.
            firstOnWay = StorageUtil.GetStringValue(npc, "Intel_TaskType") == "travel" && StorageUtil.GetIntValue(npc, "Intel_State") == 1
        EndIf
        ; After a completed leg has released its slot, a newer order has priority over its old continuation.
        Bool stale = (trip >= 0.0 && trip != observedOrder) || (first >= 0 && Core.SlotTaskTypes[first] != "travel")
        If trip < 0.0 && appointment > 0.0 && observedOrder > appointment
            stale = true
        EndIf
        Float now = Utility.GetCurrentGameTime()
        Float last = meetingGameTime + StorageUtil.GetFloatValue(Game.GetPlayer(), "Intel_MeetingTimeoutHours", 5.0) / 24.0
        Bool invalid = npc.IsDisabled() || npc.IsDead()
        ; A task can finish during the queries above. Retry against a single state.
        If !OwnsAppointment(slot, npc, appointment) || StorageUtil.GetFloatValue(npc, "Intel_SecondLegOf", -1.0) != trip || StorageUtil.GetIntValue(npc, "Intel_State", -1) != actorState
            Return
        EndIf
        ; (Too late is only who has not even been to the first by then. The first reached, they go on after the hour as well and wait there
        ; from when they come, as for any meeting: the player can have slept or travelled past it. Travel.OnArrival)
        ; If the first stop succeeded, the last thing to clear is its alias.
        ; The player can sleep past the hour during that successful handoff.
        Bool expires = firstOnWay || (closing && (actorState == 0 || observedOrder >= 0.0 || trip >= 0.0))
        If invalid || (expires && now >= last) || (stale && !releasing)
            ClearScheduleSlot(slot)
            If !invalid      ; (nothing agreed on with the player is dropped without a word)
                Core.NotifyPlayer(npc.GetDisplayName() + " is still caught up in something and could not keep what was arranged (" + destination + "). It is off.")
            EndIf
            Return
        EndIf
        If releasing || (firstOnWay && !held)
            ; Use the existing calendar backoff. No extra timer, polling loop or held-quest attempt.
            StorageUtil.SetFloatValue(npc, "Intel_ScheduleHeldUntil", now + SCHEDULE_SLOT_WAIT_HOURS / 24.0)
            Return
        EndIf
    EndIf
    If held
        ; A meeting where they stand asks nothing of them that a quest could mind. A jarl is easily the target of some objective
        ; of the player's: the meeting in their own palace was given up two hours after it was to be set out for, before its
        ; hour, with both of them in the room (Discord, 2026-12-13). Until the hour it can still come about, too: the quest
        ; may let them go, or the player bring them there.
        If !firstOnWay && taskType == "travel" && KeptWhereTheyAre(slot, npc, destination, meetingGameTime)
            Return
        EndIf
        Int heldTries = StorageUtil.GetIntValue(npc, "Intel_ScheduleHeldTries") + 1
        Bool retry = heldTries <= SCHEDULE_HELD_TRIES || (taskType == "travel" && CanStillBeKept(npc, destination, meetingGameTime))
        If !OwnsAppointment(slot, npc, appointment)
            Return
        EndIf
        If retry
            StorageUtil.SetIntValue(npc, "Intel_ScheduleHeldTries", heldTries)
            StorageUtil.SetFloatValue(npc, "Intel_ScheduleHeldUntil", Utility.GetCurrentGameTime() + SCHEDULE_HELD_WAIT_HOURS / 24.0)
            Core.DebugMsg("Schedule: " + npc.GetDisplayName() + " is held by a quest of the game right now - " + taskType + " tried again in a quarter of an hour (" + heldTries + " of " + SCHEDULE_HELD_TRIES + ")")
            Return
        EndIf
        Core.DebugMsg("Schedule: " + npc.GetDisplayName() + " was held by a quest of the game at every try - " + taskType + " is off")
        String heldWhat = destination
        If taskType != "travel"
            heldWhat = targetName
        EndIf
        Core.NotifyPlayer(npc.GetDisplayName() + " is still caught up in something and could not keep what was arranged (" + heldWhat + "). It is off.")
        If OwnsAppointment(slot, npc, appointment)
            ClearScheduleSlot(slot)
        EndIf
        Return
    EndIf
    StorageUtil.UnsetIntValue(npc, "Intel_ScheduleHeldTries")
    StorageUtil.UnsetIntValue(npc, "Intel_ScheduleHeldBeside")
    StorageUtil.UnsetFloatValue(npc, "Intel_ScheduleHeldUntil")

    ; Every task slot busy, and none of them theirs: a meeting waits for one, for as long as it could still be kept; only
    ; after that is it off (by GoToLocation's own refusal below). (GitHub #52: a meeting due with all five slots taken was
    ; called off at its hour.) B3: meanwhile one who already waits at their own meeting goes on waiting without their
    ; slot (Travel.WantSlotForMeeting), so a group meeting with more people than slots brings them all.
    If taskType == "travel" && Core.FindFreeAgentSlot() < 0 && Core.FindSlotByAgent(npc) < 0
        If !OwnsAppointment(slot, npc, appointment)
            Return
        EndIf
        Float keptUntil = meetingGameTime + StorageUtil.GetFloatValue(Game.GetPlayer(), "Intel_MeetingTimeoutHours", 5.0) / 24.0
        Float nextTry = Utility.GetCurrentGameTime() + SCHEDULE_SLOT_WAIT_HOURS / 24.0
        If nextTry < keptUntil
            If Travel
                Travel.WantSlotForMeeting()
            EndIf
            If !OwnsAppointment(slot, npc, appointment)
                Return
            EndIf
            StorageUtil.SetFloatValue(npc, "Intel_ScheduleHeldUntil", nextTry)
            If StorageUtil.GetIntValue(npc, "Intel_ScheduleSlotWaitTold") != 1
                StorageUtil.SetIntValue(npc, "Intel_ScheduleSlotWaitTold", 1)
                Core.DebugMsg("Schedule: every task slot is busy - " + npc.GetDisplayName() + "'s meeting at " + destination + " waits for one")
            EndIf
            Return
        EndIf
    EndIf
    If !OwnsAppointment(slot, npc, appointment)
        Return
    EndIf
    StorageUtil.UnsetIntValue(npc, "Intel_ScheduleSlotWaitTold")

    ; If NPC is already on a task, clear it first so the scheduled task takes priority
    If taskOrigin == "Partner meeting" && (Core.FindSlotByActor(npc) >= 0 || Core.WaitsWithoutSlot(npc))
        If !OwnsAppointment(slot, npc, appointment)
            Return
        EndIf
        IntelEngine_API.PartnerMeeting(npc, "busy")
        If OwnsAppointment(slot, npc, appointment)
            ClearScheduleSlot(slot)
        EndIf
        Return
    EndIf
    If npc.IsInFaction(Core.IntelEngine_TaskFaction)
        Core.DebugMsg("Scheduled NPC " + npc.GetDisplayName() + " is on a task ? clearing it for scheduled task")
        Int existingSlot = Core.FindSlotByAgent(npc)
        If existingSlot >= 0
            If !OwnsAppointment(slot, npc, appointment)
                Return
            EndIf
            ; The alias lookup or appointment check can yield to a different task in this same slot.
            If linkedStop && (!Core.SlotHolds(existingSlot, npc) || Core.SlotTaskTypes[existingSlot] != "travel" || Core.SlotStates[existingSlot] == 1 || StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) != observedOrder)
                Return
            EndIf
            Core.ClearSlot(existingSlot, true)
        ElseIf Travel && Travel.HoldsActor(npc)
            ; B3: waiting at an earlier meeting without a slot: ended the same way.
            If !OwnsAppointment(slot, npc, appointment)
                Return
            EndIf
            Travel.EndWaitWithoutSlot(npc)
        EndIf
    EndIf

    ; A party check may be releasing the walk. The task faction comes
    ; off before ReleaseAgent looks for pending promises. Only the saved
    ; roster tells us when that cleanup has really finished.
    If Travel && Travel.WalkingTogether(npc)
        Float partyRetry = Utility.GetCurrentGameTime() + SCHEDULE_SLOT_WAIT_HOURS / 24.0
        If OwnsAppointment(slot, npc, appointment)
            StorageUtil.SetFloatValue(npc, "Intel_ScheduleHeldUntil", partyRetry)
        EndIf
        Return
    EndIf

    ; The old task's teardown can run another order, even one with the same name.
    If !OwnsAppointment(slot, npc, appointment)
        Return
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_ScheduledState", 1)

    ; Execute based on task type
    If taskType == "travel"
        String playerName = Game.GetPlayer().GetDisplayName()

        ; Clear any previous meeting outcome before starting the new meeting
        Core.ClearMeetingOutcome(npc)

        ; Determine speed: jog if less than 1 hour to meeting, walk otherwise
        Float hoursToMeeting = (meetingGameTime - Utility.GetCurrentGameTime()) * 24.0
        Int speed = 0  ; walk
        If hoursToMeeting < 1.0
            speed = 1  ; jog ? we're cutting it close
        EndIf

        ; Always pathfind to meetings ? even off-screen ? so NPCs can realistically
        ; be early or late. Teleporting skips travel time and removes immersion.
        ; The engine handles off-screen pathfinding via AI packages natively.
        Core.DebugMsg("Schedule execute: " + npc.GetDisplayName() + " ? " + destination + " (3D=" + npc.Is3DLoaded() + ", speed=" + speed + ", " + hoursToMeeting + "h to meeting)")
        ; waitForPlayer=1, isScheduled=true bypasses MCM confirmation (player already agreed)
        If !OwnsAppointment(slot, npc, appointment)
            Return
        EndIf
        ; Flag as scheduled meeting so Travel hooks can react differently
        StorageUtil.SetIntValue(npc, "Intel_IsScheduledMeeting", 1)

        ; Store meeting metadata for Travel's lateness detection and prompts
        StorageUtil.SetFloatValue(npc, "Intel_MeetingTime", meetingGameTime)
        StorageUtil.SetStringValue(npc, "Intel_MeetingDest", destination)
        StorageUtil.SetStringValue(npc, "Intel_MeetingPlayerName", playerName)
        ObjectReference invitedTo = IntelEngine_Invite.PlaceMeant(npc, destination, taskOrigin)
        If invitedTo != None
            IntelEngine_Meet.Hold(npc, invitedTo, destination, StorageUtil.GetIntValue(npc, "Intel_InvitedHome"), -1.0)
        EndIf
        Bool success = Travel.GoToLocation(npc, destination, speed, 1, true, taskOrigin)
        If invitedTo != None
            IntelEngine_Meet.LetGoOfHeld(npc)
        EndIf
        If !success && StorageUtil.GetFloatValue(npc, "Intel_TaskAllocatedAt", -1.0) < 0.0
            ; Nobody set out, whatever has become of the row: a later trip is no meeting.
            StorageUtil.UnsetIntValue(npc, "Intel_IsScheduledMeeting")
        EndIf
        If !OwnsAppointment(slot, npc, appointment)
            Return
        EndIf
        If success
            Int way = Core.FindSlotByAgent(npc)
            If taskOrigin != "Invitation" && npc.Is3DLoaded() && way >= 0 && Core.SlotStates[way] == 1   ; (met where the two are standing already: nobody departs)
                ; Narrate TO the player so the NPC addresses them directly ("see you there")
                ; instead of monologuing about the player in third person
                Core.SendTaskNarration(npc, npc.GetDisplayName() + " departed for " + destination + ".", Game.GetPlayer())
            EndIf
        Else
            Core.DebugMsg("Schedule GoToLocation FAILED for " + npc.GetDisplayName())
            Core.NotifyPlayer(npc.GetDisplayName() + " could not set out for the meeting at " + destination + ". It is off.")
            If npc.Is3DLoaded()
                Core.SendTaskNarration(npc, npc.GetDisplayName() + " tried to leave for " + destination + " but was unable to.", Game.GetPlayer())
            EndIf
            If !OwnsAppointment(slot, npc, appointment)
                Return
            EndIf
            StorageUtil.UnsetIntValue(npc, "Intel_IsScheduledMeeting")
            StorageUtil.UnsetFloatValue(npc, "Intel_MeetingTime")
            StorageUtil.UnsetStringValue(npc, "Intel_MeetingDest")
            ClearScheduleSlot(slot)
        EndIf

    ElseIf taskType == "fetch_npc"
        Core.DebugMsg("Schedule execute: " + npc.GetDisplayName() + " ? fetch " + targetName)
        If !OwnsAppointment(slot, npc, appointment)
            Return
        EndIf
        ClearScheduleSlot(slot)  ; Non-meeting tasks don't need persistent schedule tracking
        StorageUtil.SetIntValue(npc, "Intel_ScheduledExecution", 1)   ; agreed when scheduled: no second prompt
        NPCTasks.FetchNPC(npc, targetName, "none", taskOrigin)
        StorageUtil.UnsetIntValue(npc, "Intel_ScheduledExecution")

    ElseIf taskType == "deliver_message"
        Core.DebugMsg("Schedule execute: " + npc.GetDisplayName() + " ? deliver message to " + targetName)
        ; (One arranged by an older version names neither: whoever the name means now, and nobody on record as the sender.)
        Actor recipient = StorageUtil.GetFormValue(npc, "Intel_ScheduledRecipient") as Actor
        Actor sender = StorageUtil.GetFormValue(npc, "Intel_ScheduledFrom") as Actor
        String senderName = StorageUtil.GetStringValue(npc, "Intel_ScheduledFromName")
        Int errand = StorageUtil.GetIntValue(npc, "Intel_ScheduledTicket")   ; numbered when it was arranged: the words are of that day
        If !OwnsAppointment(slot, npc, appointment)
            Return
        EndIf
        ClearScheduleSlot(slot)  ; Non-meeting tasks don't need persistent schedule tracking
        StorageUtil.SetIntValue(npc, "Intel_ScheduledExecution", 1)   ; agreed when scheduled: no second prompt
        StorageUtil.SetIntValue(npc, "Intel_ScheduledTicket", errand)
        NPCTasks.DeliverMessageFrom(npc, targetName, msgContent, meetLoc, meetTimeStr, taskOrigin, "none", sender, senderName, recipient)
        StorageUtil.UnsetIntValue(npc, "Intel_ScheduledExecution")
        StorageUtil.UnsetIntValue(npc, "Intel_ScheduledTicket")
    EndIf
EndFunction

Bool Function StandsAtThePlace(Actor npc, String destination)
    {Is this host at the place of their meeting already? A building is told by its door: the room behind it is the place
    (Travel.ArrivedByBeingInside). A word such as "upstairs" is a way they would have to go, whatever room they are in.}
    If IntelEngine.IsSemanticTerm(destination)
        Return false
    EndIf
    ObjectReference place = IntelEngine_Invite.PlaceMeant(npc, destination, StorageUtil.GetStringValue(npc, "Intel_ScheduledOrigin"))
    If place == None
        place = IntelEngine.ResolveSkyrimNetPlace(npc, destination)
        If place != None
            Return IntelEngine_Speech.InRoomOf(npc, place)      ; (outdoors this is only something to measure from, not the place)
        EndIf
        place = IntelEngine.ResolveAnyDestination(npc, destination)
    EndIf
    If place == None
        Return false
    EndIf
    Return IntelEngine_Speech.InRoomOf(npc, IntelEngine.GetDoorDestinationRef(place)) || Travel.InMeetingArea(npc, place)
EndFunction

Bool Function CanStillBeKept(Actor npc, String destination, Float meetingGameTime)
    {May a meeting with somebody the game holds still come about? Until its hour, and at the place itself for as long as a
    host waits for the player.}
    Float now = Utility.GetCurrentGameTime()
    If now < meetingGameTime
        Return true
    EndIf
    Return now < meetingGameTime + StorageUtil.GetFloatValue(Game.GetPlayer(), "Intel_MeetingTimeoutHours", 5.0) / 24.0 && StandsAtThePlace(npc, destination)
EndFunction

Bool Function KeptWhereTheyAre(Int slot, Actor npc, String destination, Float meetingGameTime)
    {The player is with a host the game holds, at the place of their meeting and not before its time: the two have met, with
    the same words as in Travel.OnPlayerArrived and with nothing put on the host. In the middle of the game's own dialogue the
    next try has it. True when the row is settled.}
    Float appointment = StorageUtil.GetFloatValue(npc, "Intel_ScheduledStartTime", -1.0)
    Actor player = Game.GetPlayer()
    Bool beside = npc.Is3DLoaded() && player.Is3DLoaded() && npc.GetDistance(player) < 1000.0
    Bool waitedBeside = StorageUtil.GetIntValue(npc, "Intel_ScheduleHeldBeside") == 1     ; (the hour can pass between two tries, in the wait menu)
    StorageUtil.SetIntValue(npc, "Intel_ScheduleHeldBeside", beside as Int)
    Float now = Utility.GetCurrentGameTime()
    String cameWhen = Core.DetermineLatenessOutcome(now, meetingGameTime)
    If !beside || cameWhen == "early" || IntelEngine_Speech.ScriptedDialogueBusy() || !StandsAtThePlace(npc, destination)
        Return false
    EndIf
    ; (Nothing holds them awake for it here, and nobody speaks across the room into a scene the player is in.)
    If npc.GetSleepState() != 0 || npc.IsInCombat() || player.IsInCombat() || IntelEngine_Speech.SceneWithPlayerNow()
        Return false
    EndIf
    String npcName = npc.GetDisplayName()
    String playerName = player.GetDisplayName()
    If !OwnsAppointment(slot, npc, appointment) || ScheduledTimes[slot] != meetingGameTime
        Return true     ; (called off while this was looked at)
    EndIf
    Core.DebugMsg("Schedule: " + npcName + " is held by a quest of the game, but at " + destination + " already, and so is " + playerName + ": met")
    Core.ClearMeetingOutcome(npc)
    String outcome = "success"
    If cameWhen == "late" && !waitedBeside
        outcome = "player_late"
        Float late = (now - meetingGameTime) * 24.0
        StorageUtil.SetFloatValue(npc, "Intel_MeetingLateHours", late)
        Core.SendTaskNarration(npc, npcName + " waited at " + destination + " for " + playerName + " who arrived " + Travel.MeetingDelayWords(late) + " late.", player)
    Else
        Core.SendTaskNarration(npc, npcName + " met " + playerName + " at " + destination + " as agreed.", player)
    EndIf
    Core.StoreMeetingOutcome(npc, outcome, destination)
    Core.NotifyPlayer(npcName + " met you at " + destination)
    If OwnsAppointment(slot, npc, appointment) && ScheduledTimes[slot] == meetingGameTime
        ClearScheduleSlot(slot)
    EndIf
    Return true
EndFunction

; =============================================================================
; CANCEL API
; =============================================================================

Function CancelSchedule(Actor npc)
    {Cancel any scheduled task for this NPC}

    If npc == None
        Return
    EndIf

    Int i = 0
    While i < MAX_SCHEDULED
        If ScheduledAgents[i] == npc
            Core.DebugMsg("Canceling schedule for " + npc.GetDisplayName())
            ClearScheduleSlot(i)
            Core.SendTaskNarration(npc, npc.GetDisplayName() + "'s scheduled task was cancelled.")
            Return
        EndIf
        i += 1
    EndWhile
EndFunction

Bool Function CancelRow(Int slot)
    {The player calls off a row (the dashboard, the MCM). One who waits at that meeting without a task slot (B3) has no
    row among the tasks: calling off their meeting's row ends the wait too (true then), as the task's own cancel would.}
    Bool ended = false
    If slot >= 0 && slot < MAX_SCHEDULED
        Actor waiting = ScheduledAgents[slot]
        If waiting != None && Travel && Travel.HoldsActor(waiting)
            StorageUtil.SetStringValue(waiting, "Intel_Result", "cancelled")
            Travel.EndWaitWithoutSlot(waiting)
            ended = true
        EndIf
    EndIf
    ClearScheduleSlot(slot)
    Return ended
EndFunction

Function CancelAllSchedules()
    {Cancel all scheduled tasks}

    Int i = 0
    While i < MAX_SCHEDULED
        If ScheduledAgents[i] != None
            CancelRow(i)
        EndIf
        i += 1
    EndWhile

    ScheduledCount = 0
    Core.NotifyPlayer("All scheduled tasks cancelled")
EndFunction

; =============================================================================
; DASHBOARD ACCESSORS
; =============================================================================

String Function GetScheduleAgentName(Int slot)
    If slot < 0 || slot >= MAX_SCHEDULED || ScheduledAgents[slot] == None
        Return ""
    EndIf
    Return ScheduledAgents[slot].GetDisplayName()
EndFunction


Actor Function GetScheduleActor(Int slot)
    If slot < 0 || slot >= MAX_SCHEDULED
        Return None
    EndIf
    Return ScheduledAgents[slot]
EndFunction

String Function GetScheduleDestination(Int slot)
    If slot < 0 || slot >= MAX_SCHEDULED
        Return ""
    EndIf
    Return ScheduledDestinations[slot]
EndFunction

String Function GetScheduleTaskType(Int slot)
    If slot < 0 || slot >= MAX_SCHEDULED
        Return ""
    EndIf
    Return ScheduledTaskTypes[slot]
EndFunction

String Function GetScheduleTargetName(Int slot)
    If slot < 0 || slot >= MAX_SCHEDULED
        Return ""
    EndIf
    Return ScheduledTargetNames[slot]
EndFunction

Int Function GetScheduleSlotState(Int slot)
    If slot < 0 || slot >= MAX_SCHEDULED || ScheduledAgents[slot] == None
        Return 0
    EndIf
    Return StorageUtil.GetIntValue(ScheduledAgents[slot], "Intel_ScheduledState", 0)
EndFunction

; =============================================================================
; INTERNAL HELPERS
; =============================================================================

Float Function GetSlotDispatchTime(Int slot)
    {Calculate the effective dispatch time for a schedule slot.
    Travel tasks dispatch early to allow for pathfinding.}
    Float dispatchTime = ScheduledTimes[slot]
    If ScheduledTaskTypes[slot] == "travel"
        Float departHours = StorageUtil.GetFloatValue(ScheduledAgents[slot], "Intel_ScheduledDepartureHours", DEPARTURE_BUFFER_HOURS)
        dispatchTime = ScheduledTimes[slot] - (departHours / 24.0)
    EndIf
    ; Held by a quest of the game at the last try: not before the next one (RunScheduledTask).
    Float heldUntil = StorageUtil.GetFloatValue(ScheduledAgents[slot], "Intel_ScheduleHeldUntil", 0.0)
    If heldUntil > dispatchTime
        dispatchTime = heldUntil
    EndIf
    Return dispatchTime
EndFunction

Function CheckAndDispatchPendingTasks()
    {Check all pending schedule slots and dispatch any that are due.}
    Float currentGameTime = Utility.GetCurrentGameTime()

    Int i = 0
    While i < MAX_SCHEDULED
        If ScheduledAgents[i] != None && StorageUtil.GetIntValue(ScheduledAgents[i], "Intel_ScheduledState", 0) == 0
            Float dispatchTime = GetSlotDispatchTime(i)

            If currentGameTime >= dispatchTime
                Float hoursEarly = (ScheduledTimes[i] - currentGameTime) * 24.0
                Core.DebugMsg("Schedule trigger: slot " + i + " at game time " + currentGameTime + " (due " + ScheduledTimes[i] + ", " + hoursEarly + "h early)")
                ExecuteScheduledTask(i)
            EndIf
        EndIf
        i += 1
    EndWhile
EndFunction

Function RegisterForNextDispatch()
    {Compute the sleep interval until the soonest pending dispatch and register.
    Uses real-time timer (OnUpdate) when dispatch is imminent (< 1 game hour),
    since RegisterForSingleUpdateGameTime is unreliable for short intervals.
    Always keeps a game-time heartbeat running for long-term scheduling.}
    Float currentGameTime = Utility.GetCurrentGameTime()

    If ScheduledCount > 0
        ; Find soonest dispatch time among pending tasks
        Float soonest = currentGameTime + (1.0 / 24.0)  ; default: 1 game hour
        Bool hasPending = false
        Int j = 0
        While j < MAX_SCHEDULED
            If ScheduledAgents[j] != None && StorageUtil.GetIntValue(ScheduledAgents[j], "Intel_ScheduledState", 0) == 0
                Float dt = GetSlotDispatchTime(j)
                If dt < soonest
                    soonest = dt
                EndIf
                hasPending = true
            EndIf
            j += 1
        EndWhile

        If hasPending
            Float sleepHours = (soonest - currentGameTime) * 24.0
            If sleepHours < 1.0
                ; Imminent dispatch — use real-time timer (more reliable than game-time for short waits)
                ; Convert game hours to real seconds: gameHours * 3600 / timeScale
                ; Default timeScale=20, so 0.5 game hours = 90 real seconds
                ; Use a conservative 15s poll to catch it reliably
                Core.RequestTick(15.0)
                Core.DebugMsg("Schedule loop: " + ScheduledCount + " pending, gameTime=" + currentGameTime + ", dispatch in " + sleepHours + "h (real-time poll)")
            Else
                ; Far-off dispatch — use game-time timer (efficient, no real-time cost)
                If sleepHours > 1.0
                    sleepHours = 1.0
                EndIf
                Core.RequestGameTimeTick(sleepHours)
                Core.DebugMsg("Schedule loop: " + ScheduledCount + " pending, gameTime=" + currentGameTime + ", next check in " + sleepHours + "h")
            EndIf
        Else
            ; All tasks are dispatched (state != 0), just heartbeat
            Core.RequestGameTimeTick(1.0)
        EndIf
    Else
        Core.RequestGameTimeTick(1.0)
    EndIf
EndFunction

; Only SkyrimNet's dialogue action enters here. Scripted follow-ups, the Director,
; relayed messages and normal signed invitations still use ScheduleMeeting directly.
Bool Function RequestPlayerMeeting(Actor akNPC, String destination, String timeCondition, String taskOrigin = "Schedule")
    If !akNPC || !IntelEngine_API.MeetingWithPlayer(akNPC)
        Return false
    EndIf
    ; A missing dialogue slot must never inherit the evening default used by scripted callers.
    timeCondition = IntelEngine.StringTrim(timeCondition)

    destination = IntelEngine.StringTrim(destination)
    If destination == "last meeting"
        ; Only the last appointment where BOTH were present supplies a venue. A missed
        ; appointment, the current cell and either person's home are not evidence.
        String outcome = StorageUtil.GetStringValue(akNPC, "Intel_MeetingOutcome", "")
        If outcome == "success" || outcome == "npc_arrived_late" || outcome == "player_late" || outcome == "player_slightly_late"
            destination = IntelEngine.StringTrim(StorageUtil.GetStringValue(akNPC, "Intel_MeetingOutcomeDest", ""))
        Else
            destination = ""
        EndIf
        ; A relative direction recorded on a past trip has no fixed destination today.
        If destination == "home" || destination == "here" || destination == "inside" || destination == "outside"
            destination = ""
        EndIf
    EndIf
    ; Ask the player once, in the speaker's own voice. No task or journal entry yet.
    Bool needPlace = MissingMeetingDetail(destination) || destination == "here" || destination == "last meeting" || destination == "my place" || destination == "your place" || destination == "same place" || destination == "the same place"
    Bool needTime = MissingMeetingDetail(timeCondition)
    If needPlace || needTime
        String detail = "when"
        If needPlace && needTime
            detail = "when and where"
        ElseIf needPlace
            detail = "where"
        EndIf
        Core.TellFailure(akNPC, akNPC.GetDisplayName() + " asks " + detail + " to meet and waits for an answer.", Game.GetPlayer())
        Return false
    EndIf
    Return ScheduleMeeting(akNPC, destination, timeCondition, taskOrigin)
EndFunction

Bool Function MissingMeetingDetail(String detail)
    Return detail == "" || detail == "none" || detail == "null" || detail == "unknown" || detail == "__NOT_STATED__" || detail == "__LEAVE_EMPTY__"
EndFunction

; An unsigned invitation owns one independent road. No public alias, meeting
; journal objective or slot containing the writer's name is created.
Actor unsignedWriter
ObjectReference unsignedTarget
Package unsignedRoad
Int unsignedTicket
Bool handlingUnsigned

Event OnUnsignedNotice(String eventName, String noticeText, Float number, Form sender)
    If noticeText != ""
        Core.NotifyPlayer(noticeText)
        Core.PushDashboardState()
    EndIf
EndEvent

; An invitation has no ordinary slot. Keep its road package until the
; appointment hands off, expires or yields to a new assignment.
Bool Function HoldsActor(Actor npc)
    Return npc != None && npc == unsignedWriter && unsignedTicket > 0 && unsignedRoad != None && unsignedTarget != None
EndFunction

Function ReleaseUnsigned(Int ticket)
    If ticket < 1 || ticket != unsignedTicket
        Return
    EndIf
    Actor writer = unsignedWriter
    ObjectReference where = unsignedTarget
    Package road = unsignedRoad
    unsignedTicket = 0
    unsignedWriter = None
    unsignedTarget = None
    unsignedRoad = None
    If writer && Core.FindSlotByActor(writer) < 0
        ObjectReference linked = writer.GetLinkedRef(Core.IntelEngine_TravelTarget)
        If road && (!linked || linked == where)
            ActorUtil.RemovePackageOverride(writer, road)
            If linked == where
                PO3_SKSEFunctions.SetLinkedRef(writer, None, Core.IntelEngine_TravelTarget)
            EndIf
            writer.EvaluatePackage()
        EndIf
    EndIf
EndFunction

Function YieldUnsigned(Actor writer)
    If writer && writer == unsignedWriter && unsignedTicket > 0
        Int oldTicket = unsignedTicket
        IntelEngine_API.UnsignedCheck(writer, oldTicket, 4)
        ReleaseUnsigned(oldTicket)
    EndIf
EndFunction

Function RestoreUnsigned()
    handlingUnsigned = false
    If unsignedTicket < 1
        Return
    EndIf
    Int ticket = unsignedTicket
    Actor writer = unsignedWriter
    If !writer || !unsignedTarget || !unsignedRoad || IntelEngine_API.UnsignedCheck(writer, ticket, 0) != 5 || Core.FindSlotByActor(writer) >= 0 || FindScheduleSlotByAgent(writer) >= 0
        ReleaseUnsigned(ticket)
        Return
    EndIf
    ObjectReference linked = writer.GetLinkedRef(Core.IntelEngine_TravelTarget)
    If linked && linked != unsignedTarget
        YieldUnsigned(writer)
        Return
    EndIf
    If ticket == unsignedTicket
        PO3_SKSEFunctions.SetLinkedRef(writer, unsignedTarget, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(writer, unsignedRoad, Core.PRIORITY_TRAVEL, 1)
        writer.EvaluatePackage()
    EndIf
EndFunction

Event OnUnsigned(String eventName, String inviteAction, Float number, Form sender)
    If handlingUnsigned
        Return
    EndIf
    handlingUnsigned = true
    RunUnsigned(inviteAction, number as Int, sender as Actor)
    handlingUnsigned = false
EndEvent

Function RunUnsigned(String inviteAction, Int ticket, Actor writer)
    If !writer || ticket < 1
        Return
    EndIf
    If inviteAction == "end"
        If IntelEngine_API.UnsignedCheck(writer, ticket, 4) == 4
            ReleaseUnsigned(ticket)
            Core.NotifyPlayer("The meeting from the letter has fallen through.")
            Core.PushDashboardState()
        EndIf
        Return
    EndIf
    If inviteAction != "begin" && inviteAction != "walk"
        ; The game courier handles a stamped individual reference. A stranger
        ; does not acquire directions to the player's house through this.
        WICourierScript mail = Quest.GetQuest("WICourier") as WICourierScript
        Form paper = Game.GetFormFromFile(0x0058E9, "IntelEngine.esp")
        If mail && mail.pCourierContainer && paper && inviteAction != ""
            ObjectReference letter = Game.GetPlayer().PlaceAtMe(paper, 1, false, true)
            If letter
                If letter.SetDisplayName(inviteAction, true) && IntelEngine_API.UnsignedCheck(writer, ticket, 1) == 1
                    mail.addRefToContainer(letter)
                Else
                    letter.Delete()
                EndIf
            EndIf
        EndIf
        Return
    EndIf
    If FindScheduleSlotByAgent(writer) >= 0 || Core.FindSlotByActor(writer) >= 0 || StorageUtil.GetIntValue(writer, "Intel_IsScheduledMeeting") == 1 || Travel.HoldsActor(writer)
        If unsignedTicket == ticket
            YieldUnsigned(writer)
        EndIf
        Return
    EndIf
    If inviteAction == "begin"
        If unsignedTicket || writer.GetLinkedRef(Core.IntelEngine_TravelTarget) || ActorUtil.CountPackageOverride(writer) > 0 || writer.GetCurrentScene() || writer.IsInCombat()
            Return
        EndIf
        ObjectReference where = IntelEngine_API.UnsignedVenue(writer, ticket)
        Package road = Core.GetTravelPackage(1)
        If !where || !road || IntelEngine_API.UnsignedCheck(writer, ticket, 2) != 2
            Return
        EndIf
        unsignedWriter = writer
        unsignedTarget = where
        unsignedRoad = road
        unsignedTicket = ticket
        If Core.FindSlotByActor(writer) >= 0 || FindScheduleSlotByAgent(writer) >= 0 || writer.GetLinkedRef(Core.IntelEngine_TravelTarget)
            YieldUnsigned(writer)
            Return
        EndIf
        PO3_SKSEFunctions.SetLinkedRef(writer, where, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(writer, road, Core.PRIORITY_TRAVEL, 1)
        writer.EvaluatePackage()
        Return
    EndIf
    If unsignedTicket != ticket || writer != unsignedWriter
        Return
    EndIf
    If writer.GetLinkedRef(Core.IntelEngine_TravelTarget) != unsignedTarget
        YieldUnsigned(writer)
        Return
    EndIf
    Bool signedNote = IntelEngine_API.UnsignedCheck(writer, ticket, 6) == 6
    Int status = IntelEngine_API.UnsignedCheck(writer, ticket, 3)
    If status == 5
        Return
    EndIf
    ReleaseUnsigned(ticket)
    If status == 3
        String name = writer.GetDisplayName()
        If signedNote
            Core.NotifyPlayer(name + " is here for your meeting.")
        Else
            Core.NotifyPlayer(name + " wrote the unsigned invitation.")
        EndIf
        Core.PushDashboardState()
        Actor player = Game.GetPlayer()
        Core.SendPersistentMemory(writer, player, name + " met " + player.GetDisplayName() + " at the agreed place after inviting them by letter.")
        If !IntelEngine_API.UnsignedOffer(writer, ticket)
            Core.SendTaskNarration(writer, "You arranged this meeting by letter. Acknowledge it in your own words. Let your memories and the letter guide what you say. Do not presume mutual interest.", player)
        EndIf
    ElseIf status == 4
        Core.NotifyPlayer("The meeting from the letter has passed.")
        Core.PushDashboardState()
    EndIf
EndFunction

Bool Function PartnerOccupied(Actor who)
    Return !who || who.IsDead() || who.IsDisabled() || who.IsChild() || who.IsInCombat() || who.IsHostileToActor(Game.GetPlayer()) || who == unsignedWriter || FindScheduleSlotByAgent(who) >= 0 || Core.FindSlotByActor(who) >= 0 || Core.WaitsWithoutSlot(who) || Core.HeldByTheGame(who) || IntelEngine_API.HasOpenStory(who)
EndFunction

Event OnPartnerOffer(String eventName, String token, Float number, Form sender)
    Actor who = sender as Actor
    If !who
        Return
    EndIf
    String place = IntelEngine_API.PartnerField(who, token, false)
    String whenText = IntelEngine_API.PartnerField(who, token, true)
    If place == "" || whenText == ""
        Return
    EndIf
    If place != "none" && !PartnerOccupied(who) && ScheduleMeeting(who, place, whenText, "Partner meeting")
        IntelEngine_API.PartnerMeeting(who, "scheduled")
    Else
        IntelEngine_API.PartnerMeeting(who, "declined_or_unavailable")
    EndIf
EndEvent
