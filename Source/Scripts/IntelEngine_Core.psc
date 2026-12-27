Scriptname IntelEngine_Core extends Quest
{
    IntelEngine Core System

    Intelligent NPC Task Execution for SkyrimNet

    This script handles:
    - Initialization and database loading
    - Decorator registration with SkyrimNet
    - Alias slot management for concurrent tasks
    - Common utility functions

    Required CK Setup:
    - Create 5 AgentAliases (AgentAlias00-04) for task executors
    - Create 5 TargetAliases (TargetAlias00-04) for fetch targets
    - Attach travel/escort packages to aliases
    - Fill all properties in CK
}

; =============================================================================
; PROPERTIES - Aliases
; =============================================================================

ReferenceAlias Property AgentAlias00 Auto
ReferenceAlias Property AgentAlias01 Auto
ReferenceAlias Property AgentAlias02 Auto
ReferenceAlias Property AgentAlias03 Auto
ReferenceAlias Property AgentAlias04 Auto

ReferenceAlias Property TargetAlias00 Auto
ReferenceAlias Property TargetAlias01 Auto
ReferenceAlias Property TargetAlias02 Auto
ReferenceAlias Property TargetAlias03 Auto
ReferenceAlias Property TargetAlias04 Auto

IntelEngine_Travel Property Travel Auto
{Reference to travel script for monitoring restart on game load}

IntelEngine_NPCTasks Property NPCTasks Auto
{Reference to NPC tasks script for monitoring restart on game load}

IntelEngine_Schedule Property Schedule Auto
{Reference to schedule script for monitoring restart on game load}

IntelEngine_StoryEngine Property StoryEngine Auto
{Reference to story engine script for monitoring restart on game load}

; =============================================================================
; PROPERTIES - Keywords
; =============================================================================

Keyword Property IntelEngine_TravelTarget Auto
{Keyword for linking agent to travel destination}

Keyword Property IntelEngine_EscortTarget Auto
{Keyword for linking agent to escort target (NPC being brought back)}

Keyword Property IntelEngine_AgentLink Auto
{Keyword for linking target to agent (so target follows agent)}

Keyword Property IntelEngine_WaitLocation Auto
{Keyword for linking to wait/meeting location}

; =============================================================================
; PROPERTIES - Packages
; =============================================================================

Package Property TravelPackage_Walk Auto
{Travel package - walking speed}

Package Property TravelPackage_Jog Auto
{Travel package - jogging speed}

Package Property TravelPackage_Run Auto
{Travel package - running speed}

Package Property TravelPackage_Stalk Auto
{Travel package - walk speed with Always Sneak flag, 800-unit arrive radius, for stalkers}

Package Property SandboxPackage Auto
{Sandbox package - idle at destination}

Package Property SandboxNearPlayerPackage Auto
{Tight 200-unit sandbox near linked ref — for meeting linger}

; =============================================================================
; PROPERTIES - Other
; =============================================================================

Faction Property IntelEngine_TaskFaction Auto
{Faction for tracking NPCs on active tasks}

GlobalVariable Property IntelEngine_DebugMode Auto
GlobalVariable Property IntelEngine_MaxConcurrentTasks Auto
GlobalVariable Property IntelEngine_DefaultWaitHours Auto

; =============================================================================
; CONSTANTS
; =============================================================================

Int Property MAX_SLOTS = 5 AutoReadOnly
{Maximum concurrent tasks. Must match number of aliases.}

Int Property PRIORITY_TRAVEL = 100 AutoReadOnly
{Package priority for active travel}

Int Property PRIORITY_SANDBOX = 90 AutoReadOnly
{Package priority for sandbox at destination}

Int Property STATE_AT_TARGET = 8 AutoReadOnly
{NPC has arrived at target and is interacting}

Float Property ARRIVAL_DISTANCE = 300.0 AutoReadOnly
{Distance to consider NPC "arrived" at destination}

Float Property ACTOR_ARRIVAL_DISTANCE = 200.0 AutoReadOnly
{Actor-target arrival distance; marker destinations retain ARRIVAL_DISTANCE.}

Float Property UPDATE_INTERVAL = 3.0 AutoReadOnly
{Seconds between status checks}

; --- Shared constants (single source of truth for Travel + NPCTasks) ---

Float Property STUCK_DISTANCE_THRESHOLD = 50.0 AutoReadOnly
{If NPC moved less than this between stuck checks, might be stuck.
Passed to C++ StuckDetector.CheckStuckStatus as threshold parameter.}

Float Property LINGER_APPROACH_DISTANCE = 100.0 AutoReadOnly
{NPC switches from approach (TravelPackage_Walk) to sandbox when within this distance of player}

Int Property LINGER_FAR_TICKS_LIMIT = 3 AutoReadOnly
{Consecutive far checks before a lingering NPC is released}

Int Property DEPARTURE_CHECK_CYCLES = 5 AutoReadOnly
{Update cycles before checking if NPC actually departed (~15s at 3s interval)}

Float Property LINGER_RELEASE_DISTANCE = 800.0 Auto Hidden
{Distance (game units) the player must walk away before a lingering NPC loses interest.
Configurable via MCM. Shared between Travel, NPCTasks, and StoryEngine linger systems.}

Float Property MeetingGracePeriod = 0.5 Auto
{Grace period for meeting arrival tolerance (in game hours).
Default 0.5 hours (30 minutes). Configurable via MCM.
Handles timescale variations from Dynamic Time Scaling mods.}

; =============================================================================
; SLOT STATE TRACKING
;
; DUAL STATE DESIGN: State is stored in two places:
; 1. Arrays (below): Fast runtime access for update-loop tick checks.
; 2. StorageUtil on Actor: Persists across save/load (arrays don't).
;
; AllocateSlot/ClearSlot write both on create/destroy.
; SetSlotState/SetSlotSpeed/SetSlotDeadline write both for mid-task updates.
; No other code should write to these arrays or StorageUtil state fields directly.
; On game load, RecoverActiveTasks rebuilds arrays from StorageUtil.
; This is intentional — reading StorageUtil every 3-second tick would be
; too slow; rebuilding arrays once on load is acceptable.
; =============================================================================

; Each index corresponds to an alias slot (0-4)
; State: 0=empty/processing, 1=traveling, 2=at_destination, 3=returning, 5=search_wait, 8=at_target
Int[] Property SlotStates Auto
String[] Property SlotTaskTypes Auto      ; "travel", "fetch_npc", "deliver_message", "fetch_item", "scheduled"
String[] Property SlotTargetNames Auto    ; Target NPC/item/location name
Float[] Property SlotDeadlines Auto       ; Wait deadline (game time)
Int[] Property SlotSpeeds Auto            ; 0=walk, 1=jog, 2=run

; Track if databases are loaded
Bool databaseLoaded = false

; =============================================================================
; INITIALIZATION
; =============================================================================

; NOTE: Quest scripts do NOT receive OnPlayerLoadGame events.
; The PlayerAlias (with IntelEngine_MCM script) calls Maintenance() on load.
; This is the modern approach that avoids needing SEQ files.

Event OnInit()
    ; OnInit fires when the quest first starts (either via Start Game Enabled + SEQ,
    ; or when manually started by the player alias script)
    DebugMsg("IntelEngine Quest OnInit")
EndEvent

Float LastMaintenanceRealTime = 0.0
Int LastMaintenanceLoad = 0   ; the load (IntelEngine.LoadStamp) LastMaintenanceRealTime was taken after

Function Maintenance(Bool isFirstLoad = false)
    {
        Called by PlayerAlias on every game load AND by C++ bootstrap.
        Guard: skip if already ran within 5 real seconds (both paths fire on load; the C++ call
        comes 3 s after kPostLoadGame, Plugin.cpp, so a 2 s window let it run Maintenance twice).
        isFirstLoad = true when mod is first installed (OnInit on alias)
        isFirstLoad = false on subsequent loads (OnPlayerLoadGame on alias)
    }
    RegisterDashboardEvents()
    ForgetOpenChoice()
    IntelEngine_FindPerson finder = Quest.GetQuest("IntelEngine_FindPerson") as IntelEngine_FindPerson
    If finder && finder.IsRunning()
        finder.ResumeWatch()
    EndIf

    Float now = Utility.GetCurrentRealTime()
    ; GetCurrentRealTime() resets each Skyrim launch, but LastMaintenanceRealTime
    ; is saved. A stale saved value from a prior session is always larger than
    ; `now`, making the duplicate-call guard fire on the first load of every
    ; new session — skipping RestartMonitoring and leaving C++ singletons unsynced.
    If now < LastMaintenanceRealTime
        LastMaintenanceRealTime = 0.0
    EndIf
    ; ... and a kept time a few seconds EARLIER than now is the same mistake the other way round: whoever starts the
    ; game and loads straight away does so at much the same second every session, the guard took the last session's
    ; call for one a moment ago, and the whole load went without Maintenance (no monitoring restarted, the story
    ; engine's load recovery never finished, so no visitor's arrival was looked at again: found 2026-11-22). The
    ; guard is for two calls after ONE load, so the kept time counts only when it was taken after this very load.
    Int thisLoad = IntelEngine.LoadStamp()
    If thisLoad != LastMaintenanceLoad
        LastMaintenanceRealTime = 0.0
        LastMaintenanceLoad = thisLoad
    EndIf
    If !isFirstLoad && (now - LastMaintenanceRealTime) < 5.0 && LastMaintenanceRealTime > 0.0
        DebugMsg("IntelEngine Maintenance skipped (duplicate call within 5s)")
        return
    EndIf
    LastMaintenanceRealTime = now
    ; Real time restarts with the game: forget the pending tick, the popup request and the last sweep.
    _tickDueRealTime = 0.0
    _mlRequest = ""
    _lastSweepGameTime = 0.0
    ; Those waiting to be taken away once their body is out of the game: not in the first seconds after a load, while
    ; the bodies around the player are still coming into it ("not there yet" is not "gone": RemoveUnloaded).
    _loadedAt = now
    _leavingLooking = false
    RecountLeavers()
    If LeavingCount > 0
        ; Looked at again even when nothing else of the mod is going on.
        RequestTick(LEAVING_LOOK_SECONDS + 1.0)
    EndIf
    ; Register once per load after the duplicate-bootstrap guard.
    RegisterStoryEventSchemas()
    DebugMsg("IntelEngine Maintenance (firstLoad=" + isFirstLoad + ")")

    ; On first install (new game), clear all StorageUtil data from previous sessions.
    ; StorageUtil persists outside the save system, so stale data from other saves
    ; would otherwise bleed into the new game.
    If isFirstLoad
        Int cleared = StorageUtil.ClearAllPrefix("Intel_")
        DebugMsg("Cleared " + cleared + " stale StorageUtil keys")

        ; MCM defaults — enabled by default on fresh install
        Actor player = Game.GetPlayer()
        StorageUtil.SetIntValue(player, "Intel_TaskConfirmPrompt", 1)
        StorageUtil.SetIntValue(player, "Intel_DeliveryReportBack", 1)
        StorageUtil.SetFloatValue(player, "Intel_MeetingTimeoutHours", 5.0)
    EndIf

    ; Initialize arrays if needed (split check — Papyrus doesn't short-circuit ||)
    If !SlotStates
        InitializeSlotArrays()
    ElseIf SlotStates.Length != MAX_SLOTS
        InitializeSlotArrays()
    EndIf

    LoadDatabases()

    ; Recover active tasks on subsequent loads (not first install)
    If !isFirstLoad
        If IntelEngine.HasCoSaveTaskData()
            ; Fast path: native co-save is authoritative for dispatch state.
            ; Rehydrate display metadata from actor StorageUtil fields, which are not in the native co-save.
            ; Do NOT reverse-sync the remaining slot fields; that would overwrite
            ; speed/deadline/offscreenArrival with zeroes (UpdateSlotState doesn't set those).
            IntelEngine.SyncArraysFromSlotTracker()
            SyncTaskMetadataToSlotTracker()
            DebugMsg("Task recovery: co-save dispatch state + StorageUtil metadata")
        Else
            ; Legacy fallback: pre-upgrade saves without co-save data.
            ; Reads StorageUtil keys to rebuild slot state.
            RecoverActiveTasks()
            DebugMsg("Task recovery: StorageUtil legacy path")
        EndIf
    EndIf

    ; No task has "only just started" at a load.
    ForgetTaskStartStamps()

    ; Self-heal script references if CK properties were lost (e.g. after
    ; console stopquest/startquest). All scripts live on the same quest,
    ; so casting via Quest base type recovers them.
    Quest q = self as Quest
    If !Travel
        Travel = q as IntelEngine_Travel
        If Travel
            DebugMsg("WARNING: Travel property was None, recovered via cast")
        EndIf
    EndIf
    If !NPCTasks
        NPCTasks = q as IntelEngine_NPCTasks
        If NPCTasks
            DebugMsg("WARNING: NPCTasks property was None, recovered via cast")
        EndIf
    EndIf
    If !Schedule
        Schedule = q as IntelEngine_Schedule
        If Schedule
            DebugMsg("WARNING: Schedule property was None, recovered via cast")
        EndIf
    EndIf
    ; 4.3: no version of the plugin has ever filled this one. Somebody to be fetched later, a message to be brought later:
    ; agreed, and when the hour came nobody was there to be told (seen in a test game, 2026-12-23).
    If Schedule && !Schedule.NPCTasks
        Schedule.NPCTasks = NPCTasks
    EndIf
    If !StoryEngine
        StoryEngine = q as IntelEngine_StoryEngine
        If StoryEngine
            DebugMsg("WARNING: StoryEngine property was None, recovered via cast")
        EndIf
    EndIf
    If !Politics
        Politics = q as IntelEngine_Politics
        If Politics
            DebugMsg("WARNING: Politics property was None, recovered via cast")
        EndIf
    EndIf
    If !Battle
        Battle = q as IntelEngine_Battle
        If Battle
            DebugMsg("WARNING: Battle property was None, recovered via cast")
        Else
            DebugMsg("ERROR: Battle cast FAILED - IntelEngine_Battle script not found on quest")
        EndIf
    EndIf

    ; Restart monitoring loops on all task scripts.
    ; RegisterForSingleUpdate is per-script and does NOT survive save/load,
    ; so we must explicitly restart each script's update loop here.
    If Travel
        Travel.RestartMonitoring()
    EndIf
    If NPCTasks
        NPCTasks.RestartMonitoring()
    EndIf
    If Schedule
        Schedule.RestartMonitoring()
    EndIf
    If StoryEngine
        StoryEngine.RestartMonitoring()
        StoryEngine.StartScheduler()
    EndIf
    ; 4.0: storylines in the journal keep being watched, and the lives of followers left behind go on.
    IntelEngine_Threads threads = Quest.GetQuest("IntelEngine_Threads") as IntelEngine_Threads
    If threads
        threads.Resume()
    EndIf
    IntelEngine_Lives lives = Quest.GetQuest("IntelEngine_Lives") as IntelEngine_Lives
    If lives
        lives.Begin()
    EndIf
    IntelEngine_Quests quests = Quest.GetQuest("IntelEngine_QuestKeeper") as IntelEngine_Quests
    If quests
        quests.Begin()
    EndIf
    IntelEngine_Arcs arcs = Quest.GetQuest("IntelEngine_ArcKeeper") as IntelEngine_Arcs
    If arcs
        arcs.Begin()
    EndIf
    If Politics
        Politics.Maintenance()
    EndIf
    If Battle
        Battle.OnGameReload()
    EndIf

    ; Clean expired facts on subsequent loads
    If !isFirstLoad
        CleanExpiredFactsGlobal()
    EndIf

    ; Register dashboard event listeners
    RegisterDashboardEvents()

    ; The settings are shared with SkyrimNet's plugin settings page through one file for every save. A new
    ; game and a save that has shared before take the file's values. A save from before the settings were
    ; shared puts its own values into the file once, so nothing a player set up is lost on update.
    Actor settingsOwner = Game.GetPlayer()
    If isFirstLoad || StorageUtil.GetIntValue(settingsOwner, "Intel_SettingsShared") == 1
        ApplyPluginSettings()
    Else
        SyncSettingsToPluginConfig()
    EndIf
    StorageUtil.SetIntValue(settingsOwner, "Intel_SettingsShared", 1)
EndFunction

Function InitializeSlotArrays()
    SlotStates = new Int[5]
    SlotTaskTypes = new String[5]
    SlotTargetNames = new String[5]
    SlotDeadlines = new Float[5]
    SlotSpeeds = new Int[5]

    Int i = 0
    While i < MAX_SLOTS
        SlotStates[i] = 0
        SlotTaskTypes[i] = ""
        SlotTargetNames[i] = ""
        SlotDeadlines[i] = 0.0
        SlotSpeeds[i] = 0
        i += 1
    EndWhile

    DebugMsg("Slot arrays initialized")
EndFunction

; =============================================================================
; INDEX VERIFICATION
; =============================================================================

Function LoadDatabases()
    ; Indexes are built automatically by the DLL from game data at startup
    ; This function just verifies they're ready

    If databaseLoaded && IntelEngine.IsIndexLoaded()
        Return
    EndIf

    DebugMsg("Verifying indexes...")

    If IntelEngine.IsIndexLoaded()
        databaseLoaded = true
        String stats = IntelEngine.GetIndexStats()
        DebugMsg("Indexes loaded: " + stats)
    Else
        DebugMsg("WARNING: Indexes not yet loaded - DLL may not be installed")
    EndIf
EndFunction

; =============================================================================
; TASK HISTORY
; =============================================================================

Function SaveTaskToHistory(Actor akAgent, String taskType, String target, String result, String msgContent, String meetLocation)
    {
        Saves a completed task to the NPC's rolling history (max 10 entries).
        Called from ClearSlot before task data is wiped.
    }
    If akAgent == None || taskType == ""
        Return
    EndIf

    IntelEngine_Speech.TaskEnded(akAgent, taskType, target, result, StorageUtil.GetStringValue(akAgent, "Intel_TaskOrigin"), \
        StorageUtil.GetStringValue(akAgent, "Intel_TaskReason"), StorageUtil.GetFloatValue(akAgent, "Intel_TaskAllocatedAt", -1.0))

    ; Skip cancelled tasks — they shouldn't appear in history
    If result == "cancelled"
        DebugMsg(akAgent.GetDisplayName() + " task cancelled - skipping history")
        Return
    EndIf

    ; C++ builds the description string (stale-bytecode-safe, extensible)
    String kind = taskType
    If StorageUtil.GetStringValue(akAgent, "Intel_TaskOrigin") == "IntelEngine errand"
        kind = "errand"  ; its target is what they were sent to do, not a place to travel to
    EndIf
    String desc = IntelEngine.BuildTaskHistoryDesc(kind, target, result, msgContent, meetLocation)

    ; Append to history lists
    StorageUtil.StringListAdd(akAgent, "Intel_TaskHistory", desc)
    StorageUtil.FloatListAdd(akAgent, "Intel_TaskHistoryTime", Utility.GetCurrentGameTime())

    ; Cap at 10 entries (remove oldest)
    While StorageUtil.StringListCount(akAgent, "Intel_TaskHistory") > 10
        StorageUtil.StringListRemoveAt(akAgent, "Intel_TaskHistory", 0)
        StorageUtil.FloatListRemoveAt(akAgent, "Intel_TaskHistoryTime", 0)
    EndWhile

    ; Pre-render task history section for immediate template visibility
    Float currentTime = Utility.GetCurrentGameTime()
    String[] histArr = StorageUtil.StringListToArray(akAgent, "Intel_TaskHistory")
    Float[] histTimes = StorageUtil.FloatListToArray(akAgent, "Intel_TaskHistoryTime")
    String rendered = IntelEngine.RenderTaskHistorySection(histArr, histTimes, currentTime)
    StorageUtil.SetFloatValue(akAgent, "Intel_TaskHistoryRenderedAt", currentTime)   ; as in InjectFact
    StorageUtil.SetStringValue(akAgent, "Intel_TaskHistoryRendered", IntelEngine.EncodeRenderedCache(rendered))

    ; Track NPC in interacted list for Story Engine weighted selection
    Actor player = Game.GetPlayer()
    Int npcFormId = akAgent.GetFormID()
    If StorageUtil.IntListFind(player, "Intel_InteractedNPCs", npcFormId) < 0
        StorageUtil.IntListAdd(player, "Intel_InteractedNPCs", npcFormId)
    EndIf

    DebugMsg(akAgent.GetDisplayName() + " task history saved: " + desc)
EndFunction

; =============================================================================
; MEETING OUTCOME API
; =============================================================================

Function StoreMeetingOutcome(Actor akNPC, String outcome, String dest)
    {
        Stores meeting outcome on the NPC for prompt display.
        Called by Travel after meeting completes or times out.
        Outcomes: "success", "player_late", "player_slightly_late", "player_no_show"
    }
    If akNPC == None
        Return
    EndIf

    IntelEngine_API.PartnerMeeting(akNPC, outcome)
    StorageUtil.SetStringValue(akNPC, "Intel_MeetingOutcome", outcome)
    StorageUtil.SetStringValue(akNPC, "Intel_MeetingOutcomeDest", dest)
    StorageUtil.SetFloatValue(akNPC, "Intel_MeetingOutcomeTime", Utility.GetCurrentGameTime())

    DebugMsg(akNPC.GetDisplayName() + " meeting outcome: " + outcome + " at " + dest)

    ; 4.0: the meeting storyline in the journal ends the way the meeting went
    IntelEngine_Threads threads = Quest.GetQuest("IntelEngine_Threads") as IntelEngine_Threads
    If threads != None
        threads.OnMeetingOutcome(akNPC, outcome)
    EndIf
EndFunction

Function ClearMeetingOutcome(Actor akNPC)
    {
        Clears meeting outcome from an NPC.
        Call when the outcome has been acknowledged or is no longer relevant.
    }
    If akNPC == None
        Return
    EndIf

    StorageUtil.UnsetStringValue(akNPC, "Intel_MeetingOutcome")
    StorageUtil.UnsetStringValue(akNPC, "Intel_MeetingOutcomeDest")
    StorageUtil.UnsetFloatValue(akNPC, "Intel_MeetingOutcomeTime")
    StorageUtil.UnsetFloatValue(akNPC, "Intel_MeetingLateHours")
EndFunction

; =============================================================================
; SLOT MANAGEMENT
; =============================================================================

ReferenceAlias Function GetAgentAlias(Int slot)
    If slot == 0
        Return AgentAlias00
    ElseIf slot == 1
        Return AgentAlias01
    ElseIf slot == 2
        Return AgentAlias02
    ElseIf slot == 3
        Return AgentAlias03
    ElseIf slot == 4
        Return AgentAlias04
    EndIf
    Return None
EndFunction

ReferenceAlias Function GetTargetAlias(Int slot)
    If slot == 0
        Return TargetAlias00
    ElseIf slot == 1
        Return TargetAlias01
    ElseIf slot == 2
        Return TargetAlias02
    ElseIf slot == 3
        Return TargetAlias03
    ElseIf slot == 4
        Return TargetAlias04
    EndIf
    Return None
EndFunction

Int Function TaskLimit()
    {How many may be on a task at the same time: the player's setting, within the slots there are.}
    Int maxAllowed = GetMaxConcurrentTasks()
    If maxAllowed > MAX_SLOTS
        Return MAX_SLOTS
    ElseIf maxAllowed < 1
        Return 1
    EndIf
    Return maxAllowed
EndFunction

Int Function FindFreeAgentSlot()
    ; Respect user-configured max concurrent tasks
    Int maxAllowed = TaskLimit()
    Float now = Utility.GetCurrentRealTime()
    Int activeCount = 0
    Int firstFree = -1
    Int i = 0
    While i < MAX_SLOTS
        If SlotStates[i] != 0
            activeCount += 1
        ElseIf SlotIsClaimed(i, now)
            ; Picked a moment ago for a task that is still being set up (ClaimFreeAgentSlot): taken.
            activeCount += 1
        ElseIf firstFree < 0 && SlotIsVacant(i)
            ; State 0 with the agent still in the alias is a task being finished (the handlers mark the slot
            ; and then wait while a line is narrated). Handing that slot out let the old handler wipe the new task.
            firstFree = i
        EndIf
        i += 1
    EndWhile

    If firstFree >= 0 && activeCount < maxAllowed
        Return firstFree
    EndIf
    Return -1
EndFunction

Bool Function SlotIsVacant(Int slot)
    ReferenceAlias slotAlias = GetAgentAlias(slot)
    Return slotAlias == None || slotAlias.GetActorReference() == None
EndFunction

; Slots picked for a task that is being set up: when, in real seconds; 0 = not picked. Not in older saves
; (None there until the first pick).
Float[] _slotClaimedAt
Float Property SLOT_CLAIM_SECONDS = 30.0 AutoReadOnly

Bool Function SlotIsClaimed(Int slot, Float now)
    {Picked for a task that has not taken it yet (ClaimFreeAgentSlot). A mark from before the game was
    restarted (the clock starts again at zero) or older than SLOT_CLAIM_SECONDS does not count: whoever set it
    never went on. One a little NEWER than now counts like any other: it was set while the search that read the clock
    gave way. It did not count, and of four people sent off in the same moment two got the same slot: the guard who
    brought Nazeem remembered having brought Ysolda, and Uthgerd, who was to fetch her, never left (a test game,
    2026-12-23).}
    If !_slotClaimedAt
        Return false
    EndIf
    Float age = now - _slotClaimedAt[slot]
    Return _slotClaimedAt[slot] > 0.0 && age < SLOT_CLAIM_SECONDS && age > -SLOT_CLAIM_SECONDS
EndFunction

Int Function ClaimFreeAgentSlot()
    {The free slot for a task that is about to start, and it is taken in the same breath. -1 when there is none.
    The task functions used to pick a slot (FindFreeAgentSlot) and take it some calls later (AllocateSlot
    sets the state after the alias, the faction and the bard release). A script gives way to others whenever it
    calls into another object, so two tasks started in the same instant could pick the same slot: the second
    agent went into it, the first task found its slot holding someone else and gave up without a word, and its
    agent stayed flagged as busy (seen on a full load order, 2026-11-14: a fetch lost to a delivery).
    AllocateSlot lifts the mark; a caller that does not go on gives it back with ReleaseSlotClaim.}
    If !_slotClaimedAt
        _slotClaimedAt = new Float[5]
    EndIf
    Int allowed = TaskLimit()
    Int tries = 0
    While tries < MAX_SLOTS
        Float now = Utility.GetCurrentRealTime()
        Int slot = FindFreeAgentSlot()
        If slot < 0
            Return -1
        EndIf
        ; From this look at the slots to the mark nothing is called, so no other script runs in between. (The search
        ; above does call out: someone else may have taken the slot while it ran, or the last one the player's limit
        ; leaves, and then the search is repeated. The rule for a mark is the one of SlotIsClaimed.)
        Bool vacant = false
        Int busy = 0
        Int i = 0
        While i < MAX_SLOTS
            Float age = now - _slotClaimedAt[i]
            If SlotStates[i] != 0 || (_slotClaimedAt[i] > 0.0 && age < SLOT_CLAIM_SECONDS && age > -SLOT_CLAIM_SECONDS)
                busy += 1
            ElseIf i == slot
                vacant = true
            EndIf
            i += 1
        EndWhile
        If vacant && busy < allowed
            _slotClaimedAt[slot] = now
            Return slot
        EndIf
        tries += 1
    EndWhile
    Return -1
EndFunction

Function ReleaseSlotClaim(Int slot)
    {For a caller that picked a slot with ClaimFreeAgentSlot and then does not start the task.}
    If _slotClaimedAt && slot >= 0 && slot < MAX_SLOTS
        _slotClaimedAt[slot] = 0.0
    EndIf
EndFunction

Function ForgetTaskStartStamps()
    {Called at every load. A task's start stamp (Intel_TaskStartedRT) is in real seconds since the game was
    launched, and it is saved with the game. The clock of a later session starts again at zero and passes the
    saved value at some point: for 45 seconds from then the NPC's own cancel was refused once more, as if the
    task had only just started (found by Gerkinfeltser in review). The grace is for the NPC's first reaction to
    being sent off, which does not come again after a load.}
    Int slot = 0
    While slot < MAX_SLOTS
        ReferenceAlias slotAlias = GetAgentAlias(slot)
        If slotAlias != None
            Actor agent = slotAlias.GetActorReference()
            If agent != None
                StorageUtil.UnsetFloatValue(agent, "Intel_TaskStartedRT")
            EndIf
        EndIf
        slot += 1
    EndWhile
EndFunction

Bool Function SlotHolds(Int slot, Actor npc)
    {Is this NPC (still) the agent in this slot? For code that comes back from a wait.}
    If slot < 0 || slot >= MAX_SLOTS || npc == None
        Return false
    EndIf
    ReferenceAlias slotAlias = GetAgentAlias(slot)
    Return slotAlias != None && slotAlias.GetActorReference() == npc
EndFunction

Actor[] _limboAgents

Function ValidateSlots()
    {Slots that nothing looks after any more: an active one whose agent is gone or dead, and one left half finished on two
    passes in a row ("being finished": 0 with the agent still in it; or active with an agent who carries no task any more,
    whom every look leaves alone). Called with the hourly sweep.}
    If !_limboAgents
        _limboAgents = new Actor[5]
    EndIf
    Int i = 0
    While i < MAX_SLOTS && i < 5
        ReferenceAlias slotAlias = GetAgentAlias(i)
        Actor agent = None
        If slotAlias
            agent = slotAlias.GetActorReference()
        EndIf
        If SlotStates[i] != 0 && (agent == None || StorageUtil.GetIntValue(agent, "Intel_State", -1) >= 0)
            _limboAgents[i] = None
            If agent == None || agent.IsDead()
                DebugMsg("Slot " + i + " was active without a living agent -> cleared")
                ClearSlot(i)
            EndIf
        ElseIf agent != None
            If _limboAgents[i] == agent
                DebugMsg("Slot " + i + " was left half finished with " + agent.GetDisplayName() + " in it -> cleared")
                _limboAgents[i] = None
                ClearSlot(i)
            Else
                _limboAgents[i] = agent
            EndIf
        Else
            _limboAgents[i] = None
        EndIf
        i += 1
    EndWhile
EndFunction

Int Function FindSlotByAgent(Actor akAgent)
    If akAgent == None
        Return -1
    EndIf

    Int i = 0
    While i < MAX_SLOTS
        If SlotStates[i] != 0
            ReferenceAlias slotAlias = GetAgentAlias(i)
            If slotAlias && slotAlias.GetActorReference() == akAgent
                Return i
            EndIf
        EndIf
        i += 1
    EndWhile
    Return -1
EndFunction

Int Function FindSlotByActor(Actor akActor)
    {Find slot where akActor is either the agent OR the target. Returns -1 if not found.}
    If akActor == None
        Return -1
    EndIf

    Int i = 0
    While i < MAX_SLOTS
        If SlotStates[i] != 0
            ReferenceAlias agentAlias = GetAgentAlias(i)
            If agentAlias && agentAlias.GetActorReference() == akActor
                Return i
            EndIf
            ReferenceAlias targetAlias = GetTargetAlias(i)
            If targetAlias && targetAlias.GetActorReference() == akActor
                Return i
            EndIf
        EndIf
        i += 1
    EndWhile
    Return -1
EndFunction

Function AllocateSlot(Int slot, Actor akAgent, String taskType, String targetName, Int speed, String taskOrigin = "SkyrimNet dialogue action", String taskReason = "")
    If Schedule
        Schedule.YieldUnsigned(akAgent)
    EndIf
    ; Assign agent to alias
    ReferenceAlias slotAlias = GetAgentAlias(slot)
    slotAlias.ForceRefTo(akAgent)

    ; Add to task faction
    akAgent.AddToFaction(IntelEngine_TaskFaction)
    ; Someone listening to the bard would stay seated until the song is over, and the bard himself would
    ; go on playing.
    StorageUtil.UnsetIntValue(akAgent, "Intel_BardReleases")
    ReleaseFromBardHold(akAgent, true)
    ; When the task began, in real seconds (CancelCurrentTask: the NPC's own first reaction does not end it).
    StorageUtil.SetFloatValue(akAgent, "Intel_TaskStartedRT", Utility.GetCurrentRealTime())

    ; Update slot tracking
    SlotStates[slot] = 1  ; traveling
    ; Taken for good from here on: the mark of ClaimFreeAgentSlot has done its work. (No call between the two.)
    If _slotClaimedAt
        _slotClaimedAt[slot] = 0.0
    EndIf
    SlotTaskTypes[slot] = taskType
    SlotTargetNames[slot] = targetName
    SlotSpeeds[slot] = speed
    SlotDeadlines[slot] = 0.0

    ; Store on actor for persistence
    StorageUtil.SetStringValue(akAgent, "Intel_TaskType", taskType)
    StorageUtil.SetStringValue(akAgent, "Intel_Target", targetName)
    StorageUtil.SetIntValue(akAgent, "Intel_Slot", slot)
    StorageUtil.SetIntValue(akAgent, "Intel_State", 1)
    StorageUtil.SetIntValue(akAgent, "Intel_Speed", speed)

    StorageUtil.SetStringValue(akAgent, "Intel_TaskOrigin", taskOrigin)
    StorageUtil.SetFloatValue(akAgent, "Intel_TaskAllocatedAt", Utility.GetCurrentGameTime())
    StorageUtil.SetStringValue(akAgent, "Intel_TaskReason", taskReason)

    ; Push to C++ SlotTracker for SkyrimNet decorators/eligibility + co-save persistence
    IntelEngine.UpdateSlotState(slot, akAgent, 1, taskType, targetName, taskOrigin, StorageUtil.GetFloatValue(akAgent, "Intel_TaskAllocatedAt", -1.0), taskReason)
    IntelEngine.SetSlotSpeed(slot, speed)

    ListTaskRow(akAgent, taskType, targetName)

    DebugMsg("Allocated slot " + slot + " to " + akAgent.GetDisplayName() + " for " + taskType)
    PushDashboardState()
EndFunction

Function ListTaskRow(Actor agent, String taskType, String targetName)
    {Shows the task on SkyrimNet's Package Manager page. IntelEngine runs its packages itself (PapyrusUtil
    overrides), so the row is only listed: SkyrimNet never starts or stops anything for it. The player's Remove
    on that page cancels the task (OnSkyrimNetPackageRemoved). Nothing happens on a SkyrimNet without the
    package contract, where these natives do not exist.}
    If agent == None || IntelEngine.GetSkyrimNetPackageApiVersion() < 1
        Return
    EndIf
    String label = "IntelEngine task: " + taskType
    If targetName != ""
        label += ", " + targetName
    EndIf
    SkyrimNetApi.ListPackage(agent, SN_TASK_ROW, SN_PKG_OWNER, label + " (Remove cancels it)", true, true)
EndFunction

Function UnlistTaskRow(Actor agent)
    If agent == None || IntelEngine.GetSkyrimNetPackageApiVersion() < 1
        Return
    EndIf
    SkyrimNetApi.UnregisterPackageEx(agent, SN_TASK_ROW, SN_PKG_OWNER)
EndFunction

Event OnSkyrimNetPackageRemoved(String eventName, String strArg, Float numArg, Form sender)
    {SkyrimNet dropped a package row of an actor (the sender): strArg is "<name>|<reason>|<owner>", numArg
    the reason code. Only the player's own Remove (1) or Remove all (8) on SkyrimNet's page, for the row of a
    running IntelEngine task, means something here: stop that task, the way the dashboard's cancel does.
    IntelEngine's own unlisting arrives as reason 0 and is ignored with every other reason.}
    Actor npc = sender as Actor
    Int reason = numArg as Int
    If npc == None || (reason != 1 && reason != 8)
        Return
    EndIf
    String[] parts = StringUtil.Split(strArg, "|")
    If parts.Length < 3 || parts[0] != SN_TASK_ROW || parts[2] != SN_PKG_OWNER
        Return
    EndIf
    If FindSlotByAgent(npc) < 0 && !WaitsWithoutSlot(npc)
        ; No task of their own: the one fetched or escorted in somebody else's, or packages left on them with no
        ; slot at all. Removed all the same, instead of the row coming straight back. (Waiting at a meeting without a
        ; slot, B3, is a task of their own: cancelled below, like one in a slot.)
        Int theirs = FindSlotByActor(npc)
        If theirs >= 0
            ClearSlot(theirs)
        EndIf
        ReleaseAgent(npc, -1)
        Return
    EndIf
    DebugMsg(npc.GetDisplayName() + ": task row removed on SkyrimNet's package page - cancelling the task")
    If CancelCurrentTask(npc, true)
        NotifyPlayer(npc.GetDisplayName() + "'s task was cancelled")
    EndIf
EndEvent

String Function TripResult(String result)
    {How the trip of somebody who has got where they were going goes into their history. Called away from there by the next
    appointment or by another task they had no outcome yet, and a scout had only what came of the asking: both remembered
    having "tried to travel" to a place they had stood in for hours (Mikael at Dragonsreach, a test game, 2026-12-23).
    Called off, or tired of waiting, they keep that; and a scout who has asked around keeps what came of it.}
    If result == "cancelled" || result == "timeout" || result == "Asked around" || result == "No report"
        Return result
    EndIf
    Return "arrived"
EndFunction

Function ReleaseAgent(Actor agent, Int slot)
    {Everything IntelEngine put on an NPC for a task comes off again: its packages, the linked refs, the task
    faction, the task keys, a courier's lowered aggression, the look-at; and a follower gets the teammate flag
    back. That last part used to happen on the success paths only, so a follower whose errand failed, timed
    out, was cancelled or was replaced by another task stopped being a teammate for good.
    slot is the slot they hold, or -1 when they hold none any more (the sweep, or a slot that changed hands
    while a handler was waiting): then there is no history entry and no per-slot tracker to reset.}
    If agent == None
        Return
    EndIf
    ; First of all, before anything they carry comes off: a look at this task may be under way in another thread, and by
    ; this it knows that the task is over (NPCTasks.LeadIsOver, BeingReleased).
    StorageUtil.UnsetIntValue(agent, "Intel_State")
    Bool wasFollower = StorageUtil.GetIntValue(agent, "Intel_WasFollower") as Bool
    Int ticket = StorageUtil.GetIntValue(agent, "Intel_ErrandTicket")
    If ticket > 0
        IntelEngine_API.ErrandStop(agent, ticket)
        StorageUtil.UnsetIntValue(agent, "Intel_ErrandTicket")
    EndIf
    EndAwayOnErrand(agent)   ; (H39: no longer "told to wait" for the game)
    If slot >= 0
        ; Save to task history before clearing
        String histType = SlotTaskTypes[slot]
        SlotTaskTypes[slot] = ""        ; (taken: whoever clears the slot in the same moment writes nothing down a second time)
        String histTarget = SlotTargetNames[slot]
        String histResult = StorageUtil.GetStringValue(agent, "Intel_Result")
        If histType == "travel" && SlotStates[slot] == 2
            histResult = TripResult(histResult)
        EndIf
        DebugMsg("Clearing slot " + slot + ": " + agent.GetDisplayName() + " [result='" + histResult + "']")
        String histMessage = StorageUtil.GetStringValue(agent, "Intel_Message")
        String histMeetLoc = StorageUtil.GetStringValue(agent, "Intel_DeliveryMeetLocation")
        If histType == "search_for_actor" && StorageUtil.GetIntValue(agent, "Intel_LeadPlace") == 1
            histType = "lead_to_place"   ; (NPCTasks.LeadTheWay: they looked for nobody. TaskHistoryDescription.h)
        EndIf
        If histType != ""
            SaveTaskToHistory(agent, histType, histTarget, histResult, histMessage, histMeetLoc)
        EndIf
    EndIf

    ; The task is over: only IntelEngine's own packages go. Wiping every mod's overrides here took a follow
    ; framework's wait or follow package and SkyrimNet's with it, and nothing put them back.
    ; (4.3: whoever stays with the player after it has the package for that on already, and keeps it: StayWhereTheyAre.)
    Bool staysOn = StorageUtil.GetIntValue(agent, "Intel_StaysOn") == 1
    If !staysOn
        RemoveIntelPackages(agent, false)
    EndIf
    agent.ClearLookAt()
    UnlistTaskRow(agent)

    ; Clear linked refs
    ClearLinkedRefs(agent)
    If staysOn
        PO3_SKSEFunctions.SetLinkedRef(agent, agent as ObjectReference, IntelEngine_TravelTarget)
    EndIf

    ; Remove from task faction
    agent.RemoveFromFaction(IntelEngine_TaskFaction)

    ; Clear StorageUtil data
    StorageUtil.UnsetStringValue(agent, "Intel_TaskType")
    StorageUtil.UnsetStringValue(agent, "Intel_Target")
    StorageUtil.UnsetIntValue(agent, "Intel_Slot")
    StorageUtil.UnsetStringValue(agent, "Intel_TaskOrigin")
    StorageUtil.UnsetStringValue(agent, "Intel_TaskReason")
    StorageUtil.UnsetIntValue(agent, "Intel_Speed")
    StorageUtil.UnsetFormValue(agent, "Intel_TargetNPC")
    StorageUtil.UnsetStringValue(agent, "Intel_Message")
    StorageUtil.UnsetIntValue(agent, "Intel_MessageTicket")
    StorageUtil.UnsetFormValue(agent, "Intel_MessageFrom")
    StorageUtil.UnsetStringValue(agent, "Intel_MessageFromName")
    StorageUtil.UnsetFloatValue(agent, "Intel_ScheduledTime")

    ; Clear travel/navigation data
    StorageUtil.UnsetFormValue(agent, "Intel_DestMarker")
    StorageUtil.UnsetFormValue(agent, "Intel_TravelFromCell")
    StorageUtil.UnsetFormValue(agent, "Intel_ReturnMarker")
    StorageUtil.UnsetFormValue(agent, "Intel_CurrentWaypoint")
    StorageUtil.UnsetFloatValue(agent, "Intel_TaskStartTime")
    StorageUtil.UnsetFloatValue(agent, "Intel_CapCheckX")
    StorageUtil.UnsetFloatValue(agent, "Intel_CapCheckY")
    StorageUtil.UnsetFloatValue(agent, "Intel_SettingOffUntil")
    StorageUtil.UnsetFloatValue(agent, "Intel_TargetWaitSince")
    StorageUtil.UnsetFloatValue(agent, "Intel_OffScreenSince")
    StorageUtil.UnsetFloatValue(agent, "Intel_TaskAllocatedAt")
    StorageUtil.UnsetFloatValue(agent, "Intel_TravelArrivalTime")
    StorageUtil.UnsetIntValue(agent, "Intel_PlayerWasThere")
    StorageUtil.UnsetFloatValue(agent, "Intel_WaitHours")
    StorageUtil.UnsetIntValue(agent, "Intel_WaitForPlayer")
    StorageUtil.UnsetFloatValue(agent, "Intel_Deadline")
    StorageUtil.UnsetIntValue(agent, "Intel_WasFollower")

    ; Clear fetch/deliver/escort task data
    StorageUtil.UnsetIntValue(agent, "Intel_InteractCyclesRemaining")
    StorageUtil.UnsetIntValue(agent, "Intel_ShouldFail")
    StorageUtil.UnsetStringValue(agent, "Intel_FailReason")
    StorageUtil.UnsetStringValue(agent, "Intel_Result")
    StorageUtil.UnsetStringValue(agent, "Intel_EscortDestName")
    StorageUtil.UnsetIntValue(agent, "Intel_EscortShouldWait")
    StorageUtil.UnsetIntValue(agent, "Intel_TargetWaitCycles")
    StorageUtil.UnsetIntValue(agent, "Intel_FetchApproach")
    StorageUtil.UnsetFloatValue(agent, "Intel_DoorstepSince")
    StorageUtil.UnsetFloatValue(agent, "Intel_SeenAt")
    StorageUtil.UnsetIntValue(agent, "Intel_HostPlaced")
    StorageUtil.UnsetIntValue(agent, "Intel_ApproachPlaced")
    StorageUtil.UnsetIntValue(agent, "Intel_ReturnPlaced")
    StorageUtil.UnsetFloatValue(agent, "Intel_FetchDeniedAt")
    StorageUtil.UnsetFloatValue(agent, "Intel_TargetLastDist")
    StorageUtil.UnsetIntValue(agent, "Intel_ReturnCycles")

    ; Clear delivery meeting data
    StorageUtil.UnsetStringValue(agent, "Intel_DeliveryMeetLocation")
    StorageUtil.UnsetStringValue(agent, "Intel_DeliveryMeetTime")

    ; Reset C++ departure detector, off-screen tracker, and proximity monitor for this slot
    If slot >= 0
        IntelEngine.ResetDepartureSlot(slot, None)
        IntelEngine.ResetOffScreenSlot(slot)
        IntelEngine.DisarmProximityArrival(slot)
    EndIf
    StorageUtil.UnsetFloatValue(agent, "Intel_OffscreenArrival")

    ; Clear current meeting flag (always — this task is done)
    StorageUtil.UnsetIntValue(agent, "Intel_IsScheduledMeeting")
    If StorageUtil.GetIntValue(agent, "Intel_OutingGuide", 0) > 0
        StorageUtil.SetIntValue(agent, "Intel_OutingGuide", -2)   ; released without arriving together
    EndIf
    StorageUtil.UnsetIntValue(agent, "Intel_LeadPlace")   ; A3: a lead to a place is over with its task
    StorageUtil.UnsetFormValue(agent, "Intel_LeadShared")   ; (NPCTasks.ADoorBetween)
    StorageUtil.UnsetFormValue(agent, "Intel_LeadDoorway")
    StorageUtil.UnsetFloatValue(agent, "Intel_LeadDoorAgain")

    ; Only clear schedule arrays + keys if the NPC has no FUTURE schedule.
    ; A new schedule (e.g., "meet me tomorrow" during linger) must survive.
    Bool hasFutureSchedule = false
    If Schedule
        hasFutureSchedule = Schedule.HasFutureScheduleForAgent(agent)
        If !hasFutureSchedule
            Schedule.ClearScheduleSlotByAgent(agent)
        EndIf
    EndIf
    If !hasFutureSchedule
        StorageUtil.UnsetIntValue(agent, "Intel_ScheduledState")
        StorageUtil.UnsetFloatValue(agent, "Intel_ScheduledDepartureHours")
    EndIf

    ; Clear meeting tracking data (NOT outcome data — that persists for prompts)
    ; Intel_MeetingPlayerName is kept — outcome prompt (0199) needs it after slot cleanup
    StorageUtil.UnsetFloatValue(agent, "Intel_MeetingTime")
    StorageUtil.UnsetStringValue(agent, "Intel_MeetingDest")
    StorageUtil.UnsetFloatValue(agent, "Intel_MeetingNpcArrivalTime")
    StorageUtil.UnsetFloatValue(agent, "Intel_MetPlayerIn")   ; (Travel.ClaimPlayerArrival: one greeting in a task)
    StorageUtil.UnsetFloatValue(agent, "Intel_MeetingMetAt")   ; (Travel.MeetingWord)
    StorageUtil.UnsetIntValue(agent, "Intel_MeetingLingering")
    StorageUtil.UnsetIntValue(agent, "Intel_MeetingLingerApproaching")
    StorageUtil.UnsetFloatValue(agent, "Intel_MeetingLingerDeadline")
    StorageUtil.UnsetIntValue(agent, "Intel_MeetingApproaching")
    StorageUtil.UnsetIntValue(agent, "Intel_LingerFarTicks")
    StorageUtil.UnsetFloatValue(agent, "Intel_LingerLastDist")
    StorageUtil.UnsetIntValue(agent, "Intel_SocSceneHold")
    StorageUtil.UnsetFloatValue(agent, "Intel_MeetingLingerCap")
    StorageUtil.UnsetIntValue(agent, "Intel_LingerLeave")
    StorageUtil.UnsetFloatValue(agent, "Intel_LingerLeaveAt")
    StorageUtil.UnsetFloatValue(agent, "Intel_ApproachStartX")
    StorageUtil.UnsetFloatValue(agent, "Intel_ApproachStartY")
    StorageUtil.UnsetIntValue(agent, "Intel_ApproachTick")
    StorageUtil.UnsetIntValue(agent, "Intel_ApproachStuckNarrated")
    StorageUtil.UnsetIntValue(agent, "Intel_TaskStuckNarrated")
    StorageUtil.UnsetIntValue(agent, "Intel_SelfMotivatedLogged")

    ; Clear travel linger flags
    StorageUtil.UnsetIntValue(agent, "Intel_TravelLingering")
    StorageUtil.UnsetIntValue(agent, "Intel_StayAtDest")

    ; Clear off-screen return tracking
    StorageUtil.UnsetIntValue(agent, "Intel_OffScreenCycles")
    StorageUtil.UnsetFloatValue(agent, "Intel_OffScreenLastDist")
    StorageUtil.UnsetFloatValue(agent, "Intel_OffscreenDiagAt")

    ; 4.3: they need nobody's home any more. Once nobody does, it is put back as it was found (Doorkeeping.h).
    StorageUtil.UnsetIntValue(agent, "Intel_UnlockedHomeCellId")
    StorageUtil.UnsetIntValue(agent, "Intel_ToldShutDoor")
    StorageUtil.UnsetIntValue(agent, "Intel_LeadHome")
    IntelEngine_Doors.ErrandOver(agent)

    ; Clear task cooldown
    StorageUtil.UnsetFloatValue(agent, "Intel_TaskCooldown")

    ; Clear story engine dispatch keys
    StorageUtil.UnsetIntValue(agent, "Intel_IsStoryDispatch")
    StorageUtil.UnsetStringValue(agent, "Intel_StoryNarration")

    ; Restore courier aggression if it was modified
    Float origAggr = StorageUtil.GetFloatValue(agent, "Intel_OrigAggression", -1.0)
    If origAggr >= 0.0
        agent.SetActorValue("Aggression", origAggr)
        StorageUtil.UnsetFloatValue(agent, "Intel_OrigAggression")
    EndIf

    If wasFollower
        agent.SetPlayerTeammate(true)
    EndIf

    ; Re-evaluate AI
    agent.EvaluatePackage()
EndFunction

Function StayWhereTheyAre(Actor who, Int looks = 12)
    {4.3. From a task's walk over to staying where they stand, without a moment in which their own day has them: whoever stood at a
    door was out at it within a tenth of a second (Ysolda, test game, 2026-12-23). So the other package goes on before the walk
    comes off. looks: how often it is looked, a quarter of a second apart, whether the game has taken that in; somebody who was
    only just brought in is taken up a second or two later. The same walk can go on again after it with another target: put back
    on at once, it keeps the old one.}
    PO3_SKSEFunctions.SetLinkedRef(who, who as ObjectReference, IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(who, SandboxNearPlayerPackage, PRIORITY_SANDBOX, 1)
    ActorUtil.RemovePackageOverride(who, TravelPackage_Walk)
    ActorUtil.RemovePackageOverride(who, TravelPackage_Jog)
    ActorUtil.RemovePackageOverride(who, TravelPackage_Run)
    If TravelPackage_Stalk
        ActorUtil.RemovePackageOverride(who, TravelPackage_Stalk)
    EndIf
    If !who.Is3DLoaded()
        Return      ; (somebody out of sight who is evaluated goes to their own day, whatever package they carry)
    EndIf
    who.EvaluatePackage()
    While looks > 0 && who.GetCurrentPackage() != SandboxNearPlayerPackage
        Utility.Wait(0.25)
        looks -= 1
    EndWhile
EndFunction

Function ClearSlot(Int slot, Bool restoreNPC = true, Bool intelPackagesOnly = false)
    If slot < 0 || slot >= MAX_SLOTS
        Return
    EndIf

    ReferenceAlias agentAlias = GetAgentAlias(slot)
    ReferenceAlias targetAlias = GetTargetAlias(slot)

    ; Clean up agent
    If agentAlias
        Actor agent = agentAlias.GetActorReference()
        If agent
            ; A handler that comes back late may clear a slot whose NPC has meanwhile been given a new task in
            ; another slot. That task's packages and keys are on the NPC now: leave them.
            Int otherSlot = FindSlotByAgent(agent)
            If otherSlot >= 0 && otherSlot != slot
                DebugMsg("Clearing slot " + slot + ": " + agent.GetDisplayName() + " already has a new task in slot " + otherSlot + " -> NPC left as is")
            Else
                ReleaseAgent(agent, slot)
            EndIf
        EndIf
        agentAlias.Clear()
    EndIf

    ; Clean up target if any — use RemoveIntelPackages to preserve SkyrimNet packages
    If targetAlias
        Actor target = targetAlias.GetActorReference()
        If target
            RemoveIntelPackages(target)
            ClearLinkedRefs(target)
            target.ClearLookAt()
            StorageUtil.UnsetIntValue(target, "Intel_WasAccompanying")
            target.EvaluatePackage()
        EndIf
        targetAlias.Clear()
    EndIf

    ; Reset slot arrays
    SlotStates[slot] = 0
    SlotTaskTypes[slot] = ""
    SlotTargetNames[slot] = ""
    SlotDeadlines[slot] = 0.0
    SlotSpeeds[slot] = 0

    ; Push to C++ SlotTracker for SkyrimNet decorators/eligibility
    IntelEngine.ClearSlotState(slot)
    PushDashboardState()
EndFunction

; =============================================================================
; TASK CONTROL (cancel, speed change — called by SkyrimNet actions)
; =============================================================================

Bool Function CancelCurrentTask(Actor akNPC, Bool force = false)
    {Cancel the NPC's current task entirely. SkyrimNet actions keep the nearby-player
    guard; manual Director cancellation bypasses only that guard.}
    If akNPC == None
        Return false
    EndIf
    Int slot = FindSlotByAgent(akNPC)
    ; B3: waiting at their meeting without a slot is a task too; the same rules end it.
    Bool parked = slot < 0 && WaitsWithoutSlot(akNPC)
    If slot < 0 && !parked
        Return false
    EndIf

    ; SkyrimNet's Actions V2 has asked a second model, before the action gets here, whether they really stop now because
    ; they were told to (as in ShowTaskConfirmationForAction). With that the player's word counts right beside them too
    ; and from the first moment on, while they are still under way: handed over beside them it was refused (in game,
    ; 2026-12-24), so they said they would stay and walked on, and whoever leads the player always has them close by.
    Bool told = !force && slot >= 0 && SlotStates[slot] != 2 && IntelEngine_Speech.ActionCheckStandsIn() && PlayerSpokeSinceTaskBegan(akNPC)

    ; Block cancellation while player is nearby — prevents premature LLM task clearing.
    ; The linger release mechanism will clean up when the player walks away.
    If !force && !told && !ShouldReleaseLinger(akNPC)
        DebugMsg(akNPC.GetDisplayName() + " cancel blocked: player nearby")
        Return false
    EndIf

    ; A meeting the player agreed to is not the NPC's to drop on a whim. The trip is narrated when it starts,
    ; the NPC gets a turn, and the LLM readily answers with CancelCurrentTask ("stop travelling, she has
    ; arrived"). That used to cancel the trip and delete the meeting from the schedule without a word, so the
    ; NPC never showed up. Only the player (dashboard, MCM, Director: force) ends a scheduled meeting early.
    If !force && StorageUtil.GetIntValue(akNPC, "Intel_IsScheduledMeeting") == 1
        DebugMsg(akNPC.GetDisplayName() + " cancel blocked: on a scheduled meeting")
        Return false
    EndIf

    ; Nor in the first moments of any task. The start is narrated, the NPC gets a turn, and the model readily
    ; answers "stop current task": sent to fetch someone standing in the same room, the fetcher cancelled the
    ; fetch six seconds in, with the player out of the "nearby" range above (seen 2026-11-13). A cancel the
    ; player asks for is forced (dashboard, MCM, SkyrimNet's package page). The stamp is in real seconds since
    ; the game was launched and is dropped at every load (ForgetTaskStartStamps).
    Float startedRT = StorageUtil.GetFloatValue(akNPC, "Intel_TaskStartedRT", 0.0)
    Float nowRT = Utility.GetCurrentRealTime()
    If !force && !told && startedRT > 0.0 && nowRT >= startedRT && nowRT - startedRT < TASK_CANCEL_GRACE_SECONDS
        DebugMsg(akNPC.GetDisplayName() + " cancel blocked: the task has only just started")
        Return false
    EndIf

    ; Whoever gets here is away from the player (the check above refuses the rest). Out there the cancel used to
    ; be taken, which is when nobody can have told the NPC to stop: it was the model's own idea, a reaction to
    ; the line about their setting off, and the NPC you had sent simply never arrived (seen twice in a row,
    ; 47 and 52 seconds into a trip). It counts only when the player has just said something within earshot
    ; ("Come back!"). Dashboard, MCM and SkyrimNet's package page are forced and not asked.
    If !force && !PlayerJustSpokeNear(akNPC)
        DebugMsg(akNPC.GetDisplayName() + " cancel blocked: nobody told them to stop")
        Return false
    EndIf

    StorageUtil.SetStringValue(akNPC, "Intel_Result", "cancelled")
    If parked
        Travel.EndWaitWithoutSlot(akNPC)
    Else
        ClearSlotRestoreFollower(slot, akNPC)
    EndIf
    If StoryEngine && StoryEngine.IsActive && StoryEngine.ActiveStoryNPC == akNPC
        If StoryEngine.ActiveNarration != ""
            InjectFact(akNPC, "stopped before finishing: " + StoryEngine.ActiveNarration)
        EndIf
        StoryEngine.CleanupStoryDispatch()
    EndIf
    Return true
EndFunction

Bool Function ChangeCardPace(Actor who, Int pace, String data)
    {The same actor can be on another leg, or even another job, by the time a click arrives.}
    Int i = IntelEngine.StoryResponseGetField(data, "paceSlot") as Int
    If !SlotHolds(i, who) || pace < 0 || pace > 2
        Return false
    EndIf
    String kind = SlotTaskTypes[i]
    Int taskState = SlotStates[i]
    Int old = SlotSpeeds[i]
    If (kind != "fetch_npc" && kind != "deliver_message" && kind != "travel") || (taskState != 1 && taskState != 3)
        Return false
    EndIf
    If kind != IntelEngine.StoryResponseGetField(data, "paceType") || taskState != (IntelEngine.StoryResponseGetField(data, "paceState") as Int) \
        || old != (IntelEngine.StoryResponseGetField(data, "paceSpeed") as Int) || SlotTargetNames[i] != IntelEngine.StoryResponseGetField(data, "paceTarget")
        Return false
    EndIf
    Float at = StorageUtil.GetFloatValue(who, "Intel_TaskAllocatedAt", -1.0)
    Float sentAt = IntelEngine.StoryResponseGetField(data, "paceStart") as Float
    If at - sentAt > 0.0001 || sentAt - at > 0.0001 || StorageUtil.GetIntValue(who, "Intel_TravelLingering") != 0
        Return false
    EndIf
    If (pace == 1 && !TravelPackage_Jog) || (pace == 2 && !TravelPackage_Run)
        Return false
    EndIf
    Package current = GetTravelPackage(old)
    Package nextPkg = GetTravelPackage(pace)
    If !current || !nextPkg || (pace != old && current == nextPkg) || (who.Is3DLoaded() && who.GetCurrentPackage() != current)
        Return false
    EndIf
    If !SlotHolds(i, who) || SlotStates[i] != taskState || SlotSpeeds[i] != old || !ChangeTaskSpeed(who, pace)
        Return false
    EndIf
    ; Only the remaining journey changes. Never move the NPC, advance a journal or extend the deadline.
    Float eta = StorageUtil.GetFloatValue(who, "Intel_OffscreenArrival", 0.0)
    Float now = Utility.GetCurrentGameTime()
    If eta > now && old != pace && SlotHolds(i, who) && SlotStates[i] == taskState && SlotSpeeds[i] == pace
        eta = now + (eta - now) * (2.0 + old) / (2.0 + pace)
        IntelEngine.InitOffScreenTravel(i, eta, who)
        IntelEngine.SetSlotOffscreenArrival(i, eta)
        StorageUtil.SetFloatValue(who, "Intel_OffscreenArrival", eta)
    EndIf
    Return true
EndFunction

Bool Function ChangeTaskSpeed(Actor akNPC, Int newSpeed)
    {Change travel speed mid-task. Called by ChangeSpeed action.}
    If akNPC == None
        Return false
    EndIf
    Int slot = FindSlotByAgent(akNPC)
    If slot < 0
        Return false
    EndIf
    ; Only change speed while actively traveling (states 1, 3)
    Int taskState = SlotStates[slot]
    If taskState != 1 && taskState != 3
        Return false
    EndIf
    ; Clamp speed to valid range (0=walk, 1=jog, 2=run)
    If newSpeed < 0
        newSpeed = 0
    ElseIf newSpeed > 2
        newSpeed = 2
    EndIf
    Int oldSpeed = SlotSpeeds[slot]
    If oldSpeed == newSpeed
        Return true
    EndIf
    ; Swap travel package
    Package oldPkg = GetTravelPackage(oldSpeed)
    Package newPkg = GetTravelPackage(newSpeed)
    ActorUtil.RemovePackageOverride(akNPC, oldPkg)
    ActorUtil.AddPackageOverride(akNPC, newPkg, PRIORITY_TRAVEL, 1)
    akNPC.EvaluatePackage()
    SetSlotSpeed(slot, akNPC, newSpeed)
    DebugMsg(akNPC.GetDisplayName() + " speed changed: " + oldSpeed + " -> " + newSpeed)
    Return true
EndFunction

; =============================================================================
; SLOT STATE UPDATES (single source of truth for mid-task state changes)
;
; These functions ensure both arrays and StorageUtil stay in sync.
; All state/speed/deadline changes outside AllocateSlot/ClearSlot MUST
; use these functions instead of writing to arrays or StorageUtil directly.
; =============================================================================

Function SetSlotState(Int slot, Actor akAgent, Int newState)
    {Update task state — writes both array, StorageUtil, and C++ SlotTracker.}
    If slot < 0 || slot >= MAX_SLOTS
        Return
    EndIf
    If akAgent != None && !SlotHolds(slot, akAgent)
        ; A handler coming back from a wait after the slot was cleared or re-used: it produced an active
        ; slot without agent, or changed another NPC's task.
        DebugMsg("SetSlotState ignored: slot " + slot + " does not hold " + akAgent.GetDisplayName())
        Return
    EndIf
    SlotStates[slot] = newState
    String taskOrigin = ""
    String taskReason = ""
    Float allocatedAt = -1.0
    If akAgent != None
        StorageUtil.SetIntValue(akAgent, "Intel_State", newState)
        taskOrigin = StorageUtil.GetStringValue(akAgent, "Intel_TaskOrigin")
        taskReason = StorageUtil.GetStringValue(akAgent, "Intel_TaskReason")
        allocatedAt = StorageUtil.GetFloatValue(akAgent, "Intel_TaskAllocatedAt", -1.0)
    EndIf
    IntelEngine.UpdateSlotState(slot, akAgent, newState, SlotTaskTypes[slot], SlotTargetNames[slot], taskOrigin, allocatedAt, taskReason)
EndFunction

Bool Function SetStateOfTask(Int slot, Actor akAgent, Int newState, Float began, Float deadline)
    {State and time limit of the very task a look began with (allocated at began). Only the first question takes a moment;
    nothing else gets a turn between the others and the writing, or it could be another task's by then. False: it is, or
    the task is over (NPCTasks.LeadIsOver).}
    Bool theirs = SlotHolds(slot, akAgent)
    If !theirs || StorageUtil.GetFloatValue(akAgent, "Intel_TaskAllocatedAt", -1.0) != began || StorageUtil.GetIntValue(akAgent, "Intel_State", -1) < 1
        Return false
    EndIf
    SlotDeadlines[slot] = deadline      ; (before the state: whoever sees the one has the other; the rest of it below)
    SlotStates[slot] = newState
    StorageUtil.SetIntValue(akAgent, "Intel_State", newState)
    IntelEngine.UpdateSlotState(slot, akAgent, newState, SlotTaskTypes[slot], SlotTargetNames[slot], \
        StorageUtil.GetStringValue(akAgent, "Intel_TaskOrigin"), began, StorageUtil.GetStringValue(akAgent, "Intel_TaskReason"))
    SetSlotDeadline(slot, deadline)
    Return true
EndFunction

Function TakeOffLate(Actor npc)
    {A look at somebody's task takes several frames, and in any of them the task can be called off or replaced. What the
    look put on them after that comes off again: with no task now, every order of ours; with another by now, the wait, and
    its own walk and goal are theirs again (NPCTasks.LeadIsOver, Travel.CalledOffMeanwhile).}
    Int stateNow = StorageUtil.GetIntValue(npc, "Intel_State", -1)
    ObjectReference goal = None
    If stateNow > 1
        ActorUtil.RemovePackageOverride(npc, SandboxNearPlayerPackage)
    Else
        RemoveIntelPackages(npc, false)
    EndIf
    If stateNow >= 0
        goal = StorageUtil.GetFormValue(npc, "Intel_DestMarker") as ObjectReference
        If goal == None
            goal = StorageUtil.GetFormValue(npc, "Intel_TargetNPC") as ObjectReference
        EndIf
        Int slot = FindSlotByAgent(npc)
        If stateNow == 1 && slot >= 0
            ActorUtil.AddPackageOverride(npc, GetTravelPackage(SlotSpeeds[slot]), PRIORITY_TRAVEL, 1)
        EndIf
    EndIf
    PO3_SKSEFunctions.SetLinkedRef(npc, goal, IntelEngine_TravelTarget)
    If npc.Is3DLoaded()
        npc.EvaluatePackage()
    EndIf
EndFunction

Function SetSlotSpeed(Int slot, Actor akAgent, Int newSpeed)
    {Update travel speed — writes array, StorageUtil, and C++ SlotTracker.}
    If slot < 0 || slot >= MAX_SLOTS
        Return
    EndIf
    SlotSpeeds[slot] = newSpeed
    IntelEngine.SetSlotSpeed(slot, newSpeed)
    If akAgent != None
        StorageUtil.SetIntValue(akAgent, "Intel_Speed", newSpeed)
    EndIf
EndFunction

Function SetSlotDeadline(Int slot, Float deadline)
    {Update wait deadline — persisted via C++ co-save + StorageUtil legacy.}
    If slot < 0 || slot >= MAX_SLOTS
        Return
    EndIf
    SlotDeadlines[slot] = deadline
    IntelEngine.SetSlotDeadline(slot, deadline)
    ; Legacy StorageUtil persistence (for pre-upgrade saves)
    ReferenceAlias agentAlias = GetAgentAlias(slot)
    If agentAlias
        Actor agent = agentAlias.GetActorReference()
        If agent
            StorageUtil.SetFloatValue(agent, "Intel_Deadline", deadline)
        EndIf
    EndIf
EndFunction

Bool Function HandOverSlot(Int slot, Actor akAgent)
    {B3 (Travel.ParkWaiter): one who has arrived at their meeting gives up their slot for a meeting that is due, and goes
    on waiting without it. Only the slot is freed (its arrays, the alias, the DLL's per-slot state and trackers): unlike
    ClearSlot nothing of the NPC is touched (packages, linked refs, faction, keys, the schedule's row), and no history is
    written (that comes when the wait ends: Travel.EndWaitWithoutSlot).}
    If !SlotHolds(slot, akAgent) || SlotStates[slot] != 2
        Return false
    EndIf
    ; State 0 with the agent still in the alias first ("being finished": not handed out, SlotIsVacant), then the alias.
    SlotStates[slot] = 0
    SlotTaskTypes[slot] = ""
    SlotTargetNames[slot] = ""
    SlotDeadlines[slot] = 0.0
    SlotSpeeds[slot] = 0
    StorageUtil.UnsetIntValue(akAgent, "Intel_Slot")
    GetAgentAlias(slot).Clear()
    ; The trip's per-slot trackers (idle since the arrival) and the DLL's copy of the slot.
    IntelEngine.ResetDepartureSlot(slot, None)
    IntelEngine.ResetOffScreenSlot(slot)
    IntelEngine.DisarmProximityArrival(slot)
    IntelEngine.ClearSlotState(slot)
    DebugMsg("Slot " + slot + " handed over: " + akAgent.GetDisplayName() + " waits on without it")
    PushDashboardState()
    Return true
EndFunction

Bool Function WaitsWithoutSlot(Actor npc)
    {B3: waits at their meeting without a task slot (Travel.HoldsActor): as busy with their task as one in a slot.}
    Return Travel && Travel.HoldsActor(npc)
EndFunction

Function ClearSlotRestoreFollower(Int slot, Actor akAgent)
    {Clear a task slot and restore follower status if the agent was a follower.
    Reads Intel_WasFollower BEFORE ClearSlot wipes it, then restores teammate.
    For followers: only removes IntelEngine packages, preserving NFF/SkyrimNet
    follow packages so the NPC resumes following without needing a re-kick.}
    If akAgent != None && !SlotHolds(slot, akAgent)
        ; The slot was cleared or changed hands while this handler was waiting. A task in it now is somebody
        ; else's: clean up our own agent (unless they hold a new task themselves) and leave that slot alone.
        DebugMsg("Slot " + slot + " no longer holds " + akAgent.GetDisplayName() + " -> releasing the NPC only")
        If FindSlotByAgent(akAgent) < 0
            ReleaseAgent(akAgent, -1)
        EndIf
        If SlotIsVacant(slot)
            ClearSlot(slot)
        EndIf
        Return
    EndIf
    ; ReleaseAgent (in ClearSlot) gives a follower the teammate flag back.
    ClearSlot(slot)
EndFunction

Bool Function ClaimEnd(Int slot, Actor akAgent, String taskType)
    {One end per task: true for whoever gets to it first, and from there on no look touches it (state 0). The poll, the
    arrival at close range and the deadline can all see the end in the same moment, and each brought the task to its end:
    a guard remembered one escort as done and as not done (a test game, 2026-12-23).
    The state is read and written together, with no call to anything else in between.}
    If !SlotHolds(slot, akAgent) || SlotTaskTypes[slot] != taskType
        Return false
    EndIf
    Int[] states = SlotStates
    If states[slot] < 1
        Return false
    EndIf
    states[slot] = 0
    StorageUtil.SetIntValue(akAgent, "Intel_State", 0)
    Return true
EndFunction

Bool Function TakeDeadline(Int slot, Actor akAgent, Float deadline)
    {A deadline that has passed is acted on once, however many looks find it at the same moment (see ClaimEnd).}
    If !SlotHolds(slot, akAgent)
        Return false
    EndIf
    Float[] due = SlotDeadlines
    If due[slot] != deadline
        Return false
    EndIf
    due[slot] = 0.0
    Return true
EndFunction

Bool Function ClaimGuideArrival(Int slot, Actor agent, ObjectReference goal, Bool toPlace)
    ; A poll and ProximityMonitor can both reach the goal in the same
    ; frame. Check the live owner and goal after all waits. Keep the
    ; state test and write together without calling another script.
    If goal == None || !SlotHolds(slot, agent) || SlotTaskTypes[slot] != "search_for_actor"
        Return false
    EndIf
    If toPlace
        If StorageUtil.GetIntValue(agent, "Intel_LeadPlace") != 1 || StorageUtil.GetFormValue(agent, "Intel_DestMarker") != goal
            Return false
        EndIf
    ElseIf StorageUtil.GetFormValue(agent, "Intel_TargetNPC") != goal
        Return false
    EndIf
    Int[] states = SlotStates
    If states[slot] != 1
        Return false
    EndIf
    states[slot] = 0
    StorageUtil.SetIntValue(agent, "Intel_State", 0)
    Return true
EndFunction

Function MarkSlotProcessing(Int slot, Actor akAgent)
    {Mark slot as being processed — prevents re-entry from monitoring loops.
    Unlike direct SlotStates[slot]=0, this also updates StorageUtil to prevent
    stale state surviving a save/load between here and ClearSlot.}
    If slot < 0 || slot >= MAX_SLOTS
        Return
    EndIf
    SlotStates[slot] = 0
    If akAgent != None
        StorageUtil.SetIntValue(akAgent, "Intel_State", 0)
    EndIf
EndFunction

; =============================================================================
; SHARED LINGER PROXIMITY (DRY — called by Travel + StoryEngine)
;
; Single source of truth for linger release. Uses LINGER_RELEASE_DISTANCE.
; =============================================================================

Float Property LINGER_VISIT_MAX_HOURS = 6.0 AutoReadOnly
{No visit at the player's side lasts longer than this many game hours, whatever is being said.}

Float Property TALK_HOLD_SECONDS = 12.0 AutoReadOnly
Float Property CANCEL_ASKED_SECONDS = 45.0 AutoReadOnly
Float Property CANCEL_EARSHOT_DISTANCE = 2500.0 AutoReadOnly

Bool Function IsHeldByTalk(Actor npc)
    {Is this NPC kept where they stand by a conversation right now: in the game's dialogue menu with the player,
    speaking, about to speak (SkyrimNet has a line of theirs on its way), or having finished a line a moment
    ago (the other side is probably answering)? The checks for "has not left" and "is stuck" stand down for that.
    They used to stand down for anyone with a dialogue target. SkyrimNet sets the target to whoever the NPC
    last chatted with and leaves it set for minutes, so on a full load order the checks never ran for many
    NPCs: one stood at the inn's door for three minutes, twice, until the task's time limit ended it.}
    If npc == None
        Return false
    EndIf
    If npc.IsInDialogueWithPlayer() || IntelEngine.IsActorTalking(npc) || IntelEngine.IsNPCSpeechPending(npc)
        Return true
    EndIf
    Float since = IntelEngine.GetSecondsSinceNPCSpoke(npc)
    Return since >= 0.0 && since < TALK_HOLD_SECONDS
EndFunction

Bool Function MayBeginToSpeak(Actor npc)
    {4.3: may somebody who is with the player begin a talk now: in earshot, no fight, nobody speaking, no scene of the game's or
    of another mod's, no question of ours up, and the player waits for nobody's answer. For a first word that can as well be
    said at a later look (an outing's, Quests.OutingWord; a meeting's, Travel.MeetingWord).}
    Actor player = Game.GetPlayer()
    Float asked = IntelEngine.GetSecondsSincePlayerSpoke()
    Float answer = 15.0
    If IntelEngine.GetSecondsSinceNPCSpoke(npc) < 0.0
        answer = 90.0   ; (no word of theirs was ever heard, as where nothing is voiced: the player's last ones may be to them)
    EndIf
    If npc == None || (asked >= 0.0 && asked < answer) || !npc.Is3DLoaded() || npc.IsInCombat() || player.IsInCombat() || npc.GetDistance(player) > 1000.0
        Return false
    EndIf
    Return !IsHeldByTalk(npc) && !InAPrivateScene(npc) && !ChoiceOpen() && !IntelEngine_Speech.ScriptedDialogueBusy() && !IntelEngine_Speech.FloorBusy(npc)
EndFunction

Bool Function PlayerJustSpokeNear(Actor npc)
    {Could the player have just told this NPC something? The player said a line within the last
    CANCEL_ASKED_SECONDS and the NPC is loaded and within earshot. SkyrimNet names no addressee for a typed or
    spoken line, so it cannot be told more exactly than this.}
    If npc == None || !npc.Is3DLoaded()
        Return false
    EndIf
    Float since = IntelEngine.GetSecondsSincePlayerSpoke()
    If since < 0.0 || since > CANCEL_ASKED_SECONDS
        Return false
    EndIf
    Float dist = npc.GetDistance(Game.GetPlayer())
    Return dist > 0.0 && dist <= CANCEL_EARSHOT_DISTANCE
EndFunction

Bool Function PlayerSpokeSinceTaskBegan(Actor npc)
    {Has the player just said something near them, and after their task began? The words that sent them off came before it,
    and their reaction to their own setting off has no line of the player's behind it. Both spans run on the clock scripts
    count on. No stamp (dropped at every load), or one of another session: the task is older than anything said now.}
    If !PlayerJustSpokeNear(npc)
        Return false
    EndIf
    Float startedRT = StorageUtil.GetFloatValue(npc, "Intel_TaskStartedRT", 0.0)
    Float nowRT = Utility.GetCurrentRealTime()
    Return startedRT <= 0.0 || nowRT < startedRT || IntelEngine.GetSecondsSincePlayerSpoke() < nowRT - startedRT
EndFunction

Bool Function IsTalkingWithPlayer(Actor npc)
    {Is this NPC in a conversation the player is part of: in dialogue with the player, or speaking with nobody
    in particular (a remark, a reaction)? A chat with somebody else does not count. The visits that are not
    to end "in the middle of a conversation" never ended in a busy inn, where the visitor always had someone
    to talk to (seen in game on 2026-11-13: a meeting NPC talked with the bard and stayed for hours).}
    If npc == None || !npc.Is3DLoaded()
        Return false
    EndIf
    Actor partner = npc.GetDialogueTarget()
    If partner != None
        Return partner == Game.GetPlayer()
    EndIf
    Return IntelEngine.IsActorTalking(npc)
EndFunction

Bool Function ShouldReleaseLinger(Actor npc)
    {Single source of truth: should a lingering NPC be released?
    Returns true when the player is far enough away (or NPC unloaded), or when the player told them to follow while
    they lingered.}
    If !npc.Is3DLoaded()
        return true
    EndIf
    If FollowOrderedWhileLingering(npc)
        return true
    EndIf
    ; 4.3: a question about them stands on the player's screen: they wait for the answer, wherever in the place the player goes
    ; meanwhile. FeiEr had asked the player to a meal and went home when the player crossed the taproom, the invitation still
    ; on the screen; the player's yes then met nobody (a test game, 26 Dec 2026).
    If ChoiceWith(npc)
        return false
    EndIf

    Actor player = Game.GetPlayer()
    If player.Is3DLoaded()
        Float dist = npc.GetDistance(player)
        If dist > 0.0
            return dist > LINGER_RELEASE_DISTANCE
        Else
            ; GetDistance returns 0 for cross-worldspace — fall back to cell check
            return npc.GetParentCell() != player.GetParentCell()
        EndIf
    EndIf
    ; Player not loaded — release unless same cell
    return npc.GetParentCell() != player.GetParentCell()
EndFunction

Bool Function GoingToAPrivateScene(Actor npc)
    {OStimNet has sent them to the bed (or the chair) of a scene: its own mark on the person, read softly (None
    without that mod). Its walk there ranks 60; every stay and every walk of ours ranks 90 or 100 and won: Ysolda, at
    the end of a visit, asked for a scene and could not take a step toward the bed (2026-12-12). So ours ends at once.}
    Return npc != None && StorageUtil.GetFormValue(npc, "TTON_WalkToFurniture") != None
EndFunction

Bool Function InAPrivateScene(Actor npc)
    {On the way to such a scene, or in one with the player (OStim's own events; whoever is right beside them).}
    If GoingToAPrivateScene(npc)
        Return true
    EndIf
    Return npc != None && IntelEngine_Speech.SceneWithPlayerNow() && npc.Is3DLoaded() && npc.GetDistance(Game.GetPlayer()) < 300.0
EndFunction

Bool Function FollowOrderedWhileLingering(Actor npc)
    {Was this lingering NPC told to follow the player since the linger began? SeverActions' follow (by its action or
    its hotkey), a follower framework or the game's own "follow me" give a follow package, and the linger's sandbox
    outranks it: the order was swallowed until the player walked away, and the sandbox had to be taken off by hand in
    the dashboard (Goncalo, Discord 2026-12-05: "sometimes one wants for them to arrive and then to use a Sever follow
    action"). The order is the player's word, so it ends the linger. Only a change counts: someone already following
    when the linger was first looked at is held as before (a follower back from an errand still has their moment).
    Intel_LingerFollowSeen: unset = not looked at yet, 0 = not following, 1 = following from the start, 2 = told to
    follow since (sticky until released, so a watcher that does not release on it cannot lose it).}
    If npc == None
        Return false
    EndIf
    If GoingToAPrivateScene(npc)
        ; Called away by another mod's scene: every kind of linger asks here, and it ends the same way.
        Return true
    EndIf
    Int seen = StorageUtil.GetIntValue(npc, "Intel_LingerFollowSeen", -1)
    Bool following = IsFollowingPlayer(npc)
    If seen == 2
        If following
            Return true
        EndIf
        ; Dismissed again before the release came round: nothing to act on any more.
        StorageUtil.SetIntValue(npc, "Intel_LingerFollowSeen", 0)
        Return false
    EndIf
    If seen == -1
        StorageUtil.SetIntValue(npc, "Intel_LingerFollowSeen", following as Int)
        Return false
    EndIf
    If following && seen == 0
        StorageUtil.SetIntValue(npc, "Intel_LingerFollowSeen", 2)
        DebugMsg("Linger: " + npc.GetDisplayName() + " was told to follow the player -> released")
        Return true
    EndIf
    If !following && seen == 1
        ; A follower dismissed while lingering: a later follow order is a new one.
        StorageUtil.SetIntValue(npc, "Intel_LingerFollowSeen", 0)
    EndIf
    Return false
EndFunction

Function ReleaseLinger(Actor npc)
    {Remove sandbox override and send NPC back where they belong.
    NPCs with schedule AI (eat, sleep, patrol) are trusted to handle themselves.
    NPCs with only sandbox AI or no AI get a walk-home fallback so they don't
    stand frozen at the linger location forever.
    Shared by Travel, StoryEngine, and NPCTasks.}
    StorageUtil.UnsetStringValue(npc, "Intel_ArrivalPurpose")
    IntelEngine_Speech.VisitHint(npc, 0)
    StorageUtil.UnsetStringValue(npc, "Intel_ArrivalTopic")
    StorageUtil.UnsetIntValue(npc, "Intel_LingerFollowSeen")
    ; One who came to speak with the player stood where they arrived (StoryEngine.StandAt): by the walk package, pointed
    ; at a marker at their feet. It comes off with the visit. It used to stay on when the visit ended before they were
    ; "at ease", with nothing left to walk to and nothing that took it off again for an hour or two: they stood rooted to
    ; the spot, and no other mod's package could move them (Ysolda, 2026-12-12).
    If StorageUtil.GetIntValue(npc, "Intel_VisitStands") == 1 && FindSlotByActor(npc) < 0 && !WaitsWithoutSlot(npc)
        ActorUtil.RemovePackageOverride(npc, TravelPackage_Walk)
        DebugMsg("Linger release: " + npc.GetDisplayName() + " no longer stands where they arrived")
    EndIf
    StorageUtil.UnsetIntValue(npc, "Intel_VisitStands")
    StorageUtil.UnsetFloatValue(npc, "Intel_VisitStoodTalking")
    DebugMsg("Linger release START: " + npc.GetDisplayName() + " [formID=" + npc.GetFormID() + ", 3Dloaded=" + npc.Is3DLoaded() + ", isTeammate=" + npc.IsPlayerTeammate() + "]")
    If FindSlotByActor(npc) >= 0 || WaitsWithoutSlot(npc)
        ; A new IntelEngine task holds them, as its agent or as the person being fetched or escorted (or waiting at
        ; their meeting without a slot, B3). Its packages and its travel target are in place; the sandbox of that
        ; task may be this same package. Nothing of theirs is touched: only the old linger is forgotten.
        DebugMsg("Linger release: " + npc.GetDisplayName() + " has a new task -> left to it")
        StorageUtil.UnsetIntValue(npc, "Intel_MeetingLingerApproaching")
        StorageUtil.UnsetIntValue(npc, "Intel_LingerFarTicks")
        Return
    EndIf
    ActorUtil.RemovePackageOverride(npc, SandboxNearPlayerPackage)
    DebugMsg("Linger release: removed sandbox from " + npc.GetDisplayName())
    ; Released while still on the approach (a rescued victim walking up to the player): the approach's walk
    ; override would stay behind with nothing to walk to.
    If StorageUtil.GetIntValue(npc, "Intel_MeetingLingerApproaching") == 1
        ActorUtil.RemovePackageOverride(npc, TravelPackage_Walk)
        StorageUtil.UnsetIntValue(npc, "Intel_MeetingLingerApproaching")
    EndIf
    npc.ClearLookAt()
    ; NPCs with schedule-based AI (eat, sleep, patrol, travel) can handle
    ; returning to their routine on their own. NPCs with ONLY sandbox AI
    ; (common for modded followers) will just sandbox wherever they are,
    ; which looks broken if they're displaced. Walk those home instead.
    If npc.IsPlayerTeammate()
        PO3_SKSEFunctions.SetLinkedRef(npc, None, IntelEngine_TravelTarget)
        DebugMsg("Linger release: " + npc.GetDisplayName() + " is teammate -> cleared linked ref")
    ElseIf IsFollowingPlayer(npc) || IntelEngine.StoryPartyHeld(npc) || StorageUtil.GetFormValue(npc, "Intel_OutingPackage") != None
        ; (Or of the player's party by the living world's own reading: one who waits on the player's word.)
        ; Recruited through a follow system that does not set the teammate flag (SeverActions' casual follow,
        ; a follower framework). Sending them home here put a priority-100 walk override on top of the follow
        ; package: they walked off instead of following, and nothing ever took that override away again.
        PO3_SKSEFunctions.SetLinkedRef(npc, None, IntelEngine_TravelTarget)
        DebugMsg("Linger release: " + npc.GetDisplayName() + " is following the player -> cleared linked ref")
    ElseIf IntelEngine.HasNonSandboxAI(npc) && !IntelEngine_Speech.OnceFollowed(npc)
        ; (Not for someone who once followed the player. A follower mod gives its people a round of "stay where you
        ; are": Heidi, come to the player at the Riverwood Trader with a story, stood there for good afterwards,
        ; her own packages being a sleep and a sandbox at wherever she is, which the test above takes for a daily
        ; round as it takes nearly every package. They are walked home, below.)
        PO3_SKSEFunctions.SetLinkedRef(npc, None, IntelEngine_TravelTarget)
        DebugMsg("Linger release: " + npc.GetDisplayName() + " has schedule AI -> relying on base packages")
    Else
        ; Sandbox-only or no AI: send them back where they belong.
        ; If player can't see them, teleport instantly. Otherwise walk naturally.
        ; A home the player gave them (SeverActions) is where they live now, not the inn they were hired at.
        ObjectReference destRef = IntelEngine_Speech.GivenHome(npc)
        If destRef == None
            destRef = IntelEngine.ResolveAnyDestination(npc, "home")
        EndIf
        If destRef == None
            destRef = IntelEngine.GetEditorLocationRef(npc)
        EndIf
        If LeadsIn(destRef, npc)
            destRef = None      ; at home already
        EndIf
        If destRef != None
            If !npc.Is3DLoaded()
                ; Player can't see: teleport silently, no override needed
                SetDownAtHome(npc, destRef)
                PO3_SKSEFunctions.SetLinkedRef(npc, None, IntelEngine_TravelTarget)
                DebugMsg("Linger release: " + npc.GetDisplayName() + " sandbox-only AI, not loaded -> teleported home")
            Else
                ; Player can see: walk naturally
                PO3_SKSEFunctions.SetLinkedRef(npc, destRef, IntelEngine_TravelTarget)
                ; The walk belongs to no task slot, so it is remembered: CheckWalkHomeActors puts it on at its next look
                ; and takes it off again once they are home, out of sight, recruited, or WALK_HOME_MAX_HOURS have passed.
                WalkHomeSoon(npc)
                If InAPrivateScene(npc)
                    ; Not now: the walk home is remembered and begins a while after the scene (CheckWalkHomeActors).
                    StorageUtil.UnsetFloatValue(npc, "Intel_WalkOffAt")
                    StorageUtil.SetFloatValue(npc, "Intel_WalkHomeFrom", Utility.GetCurrentGameTime() + SCENE_REST_HOURS / 24.0)
                    DebugMsg("Linger release: " + npc.GetDisplayName() + " is called to a private scene -> the walk home waits")
                EndIf
                DebugMsg("Linger release: " + npc.GetDisplayName() + " sandbox-only AI, 3D loaded -> walking home")
            EndIf
        Else
            PO3_SKSEFunctions.SetLinkedRef(npc, None, IntelEngine_TravelTarget)
            DebugMsg("Linger release: " + npc.GetDisplayName() + " sandbox-only AI, no home/editor location -> sandbox in place")
        EndIf
    EndIf
    npc.EvaluatePackage()
    DebugMsg("Linger release DONE: " + npc.GetDisplayName() + " EvaluatePackage called")
    StorageUtil.UnsetIntValue(npc, "Intel_LingerFarTicks")
    StorageUtil.UnsetFloatValue(npc, "Intel_LingerLastDist")
    StorageUtil.UnsetIntValue(npc, "Intel_UnlockedHomeCellId")
    IntelEngine_Doors.ErrandOver(npc)          ; (as in ReleaseAgent: the place they waited in is put back)
EndFunction

; =============================================================================
; SHARED TASK HELPERS (DRY — called by Travel, NPCTasks, Schedule)
; =============================================================================

String Function GetNPCTaskType(Actor npc)
    {Returns the current task type for an NPC, or "" if not on a task.}
    If !npc || !npc.IsInFaction(IntelEngine_TaskFaction)
        Return ""
    EndIf
    Return StorageUtil.GetStringValue(npc, "Intel_TaskType")
EndFunction

Bool Function IsDuplicateTask(Actor npc, String taskType, String target)
    {Returns true if NPC is already doing the exact same task. Caller should return false.}
    If !npc.IsInFaction(IntelEngine_TaskFaction)
        Return false
    EndIf
    ; B3: waiting at their meeting without a slot. As for one in a slot (below): no other task replaces the meeting
    ; until they have met the player.
    If WaitsWithoutSlot(npc)
        If StorageUtil.GetIntValue(npc, "Intel_MeetingLingering") != 1
            DebugMsg("New " + taskType + " task ignored: " + npc.GetDisplayName() + " is on a scheduled meeting (waiting without a slot)")
            Return true
        EndIf
        Return false
    EndIf
    ; Flagged as on a task, but in no slot: a task that never got going. Its fields are left over, and the same
    ; request was refused for good ("Duplicate task ignored") although nobody was doing it.
    If FindSlotByAgent(npc) < 0
        Return false
    EndIf
    ; On the way to a meeting the player agreed to: no other task replaces that trip. The model starts one as
    ; easily as it cancels (it reacts to the "departed for ..." line); the meeting then never happened and its
    ; entry stayed in the schedule as "dispatched". The schedule's own dispatch clears the old slot first, and
    ; the Director has its own check, so neither comes through here with the meeting flag set.
    ; Once they have met the player (the meeting linger), the meeting is over: Elrindir, asked after the
    ; meeting to go wait elsewhere, agreed and then stood there, his trip refused (2026-11-17).
    If StorageUtil.GetIntValue(npc, "Intel_IsScheduledMeeting") == 1 && FindSlotByAgent(npc) >= 0 \
        && StorageUtil.GetIntValue(npc, "Intel_MeetingLingering") != 1
        DebugMsg("New " + taskType + " task ignored: " + npc.GetDisplayName() + " is on a scheduled meeting")
        Return true
    EndIf
    String currentTask = StorageUtil.GetStringValue(npc, "Intel_TaskType")
    String currentTarget = StorageUtil.GetStringValue(npc, "Intel_Target")
    If currentTask == taskType && currentTarget == target
        DebugMsg("Duplicate task ignored: " + npc.GetDisplayName() + " already on " + taskType + " → " + target)
        Return true
    EndIf
    Return false
EndFunction

Function OverrideExistingTask(Actor npc)
    {If NPC is already on a task, clear it to make room for the new one.}
    If npc.IsInFaction(IntelEngine_TaskFaction)
        Int existingSlot = FindSlotByAgent(npc)
        If existingSlot >= 0
            DebugMsg(npc.GetDisplayName() + " overriding active task in slot " + existingSlot)
            ClearSlot(existingSlot, true)
        ElseIf WaitsWithoutSlot(npc)
            ; B3: the same for a wait at a meeting without a slot (ClearSlot would have ended it in one).
            DebugMsg(npc.GetDisplayName() + " overriding their wait at a meeting without a slot")
            Travel.EndWaitWithoutSlot(npc)
        EndIf
    EndIf
    ReleaseStoryClaims(npc)
    ; The same for a fetched or escorted NPC who still lingers and is now given a task of their own: the
    ; linger kept handling them and took the new task's walk package off again (see NPCTasks.ForgetLinger).
    ; Their packages stay until they set off (the task start clears them then).
    If NPCTasks
        NPCTasks.ForgetLinger(npc, false)
    EndIf
EndFunction

Function ReleaseStoryClaims(Actor npc)
    {The NPC is starting something else: let go of whatever the story engine still holds on them.
    Clearing the slot alone left a dispatched story marked active (it kept steering the NPC back to the player
    and blocked new stories until the 6-hour watchdog), and left a lingering visitor's sandbox on top of the
    new task.}
    If npc == None || StoryEngine == None
        Return
    EndIf
    If StoryEngine.IsActive && StoryEngine.ActiveStoryNPC == npc
        DebugMsg(npc.GetDisplayName() + " leaves the active story for a new task")
        StoryEngine.CleanupStoryDispatch()
    EndIf
    ; The same for an NPC-to-NPC visit they were walking to. Its bookkeeping went on naming them as the
    ; traveler: the visit's monitoring then worked on the new task's slot (stuck recovery, the teleport to
    ; the other NPC, and at the end clearing that slot), and no other visit could start meanwhile.
    If StoryEngine.IsNPCStoryActive && StoryEngine.NPCSocialTraveler == npc
        DebugMsg(npc.GetDisplayName() + " leaves the NPC-to-NPC visit for a new task")
        StoryEngine.ResetNPCSocialDispatchState()
    EndIf
    StoryEngine.ForgetLingerActor(npc)
EndFunction

; =============================================================================
; WHO MAY BE SENT, WHO IS FOLLOWING, AND THE STALE-OVERRIDE SWEEP
; =============================================================================

Float Property WALK_HOME_MAX_HOURS = 3.0 AutoReadOnly
; How long the "X wants to ..." choice waits before it counts as Deny (Silent) (real seconds, Magelight page only).
Float Property PROMPT_SECONDS_TASK = 30.0 AutoReadOnly   ; 4.2: time to say it aloud too (the bar does not pause the game)
Faction _carriageSystemFaction
Faction _currentFollowerFaction
Faction _severFollowingFaction
Faction _jobCarriageFaction
Faction _ferrySystemFaction
Faction _ownCarriageFaction
Bool _softFormsResolved = false

Function ResolveSoftForms()
    {Forms of the base game and of other mods, looked up once per load. None when the mod is not installed.}
    _carriageSystemFaction = Game.GetFormFromFile(0x00017F04, "Skyrim.esm") as Faction      ; CarriageSystemFaction
    _currentFollowerFaction = Game.GetFormFromFile(0x0005C84E, "Skyrim.esm") as Faction     ; CurrentFollowerFaction
    ; The other people of the game's travel services (read from the game's files, 2026-11-19): the ferrymen of
    ; Dawnguard have a faction of their own, so "the Dawnstar ferry" was never covered by the carriage one.
    _jobCarriageFaction = Game.GetFormFromFile(0x000DDDA8, "Skyrim.esm") as Faction         ; JobCarriageFaction
    _ferrySystemFaction = None
    If Game.IsPluginInstalled("Dawnguard.esm")
        _ferrySystemFaction = Game.GetFormFromFile(0x00016849, "Dawnguard.esm") as Faction  ; DLC1FerrySystemFaction
    EndIf
    _ownCarriageFaction = None
    If Game.IsPluginInstalled("HearthFires.esm")
        _ownCarriageFaction = Game.GetFormFromFile(0x00007890, "HearthFires.esm") as Faction ; BYOHCarriageDriverFaction
    EndIf
    _severFollowingFaction = None
    If Game.IsPluginInstalled("SeverActions.esp")
        _severFollowingFaction = Game.GetFormFromFile(0x000F0809, "SeverActions.esp") as Faction   ; SeverActions_ActivelyFollowing
    EndIf
    _softFormsResolved = true
EndFunction

Bool Function IsFollowingPlayer(Actor npc)
    {True when some follow system has this NPC with the player right now: the vanilla teammate flag, the vanilla
    follower faction, or SeverActions' follow (which sets neither).}
    If npc == None
        Return false
    EndIf
    If !_softFormsResolved
        ResolveSoftForms()
    EndIf
    If npc.IsPlayerTeammate()
        Return true
    EndIf
    If _currentFollowerFaction && npc.GetFactionRank(_currentFollowerFaction) >= 0
        Return true
    EndIf
    ; Rank -1 is what RemoveFromFaction leaves behind, so test the rank, not membership.
    If _severFollowingFaction && npc.GetFactionRank(_severFollowingFaction) >= 0
        Return true
    EndIf
    Return false
EndFunction

Bool Function IsUnsuitableTaskAgent(Actor npc)
    {NPCs that must never be given a travel, fetch, escort, search or delivery task.
    Carriage drivers: the LLM hears "let's go" in their own lines and fires a travel action; the travel override
    pulls them off the cart, the carriage service is broken from then on, and face to face the task could not
    even be cancelled. They carry CarriageSystemFaction in the base game and in Hearthfire and Dawnguard.
    Children are not excluded: a child asked to fetch someone said he would and then did nothing, which breaks
    immersion; children run errands like anyone else (the story director still leaves them out of its events).}
    If npc == None
        Return true
    EndIf
    If !_softFormsResolved
        ResolveSoftForms()
    EndIf
    If _carriageSystemFaction && npc.IsInFaction(_carriageSystemFaction)
        Return true
    EndIf
    If (_jobCarriageFaction && npc.IsInFaction(_jobCarriageFaction)) || (_ferrySystemFaction && npc.IsInFaction(_ferrySystemFaction)) \
        || (_ownCarriageFaction && npc.IsInFaction(_ownCarriageFaction))
        Return true
    EndIf
    If HeldByTheGame(npc)
        Return true
    EndIf
    Return false
EndFunction

Bool Function HeldByTheGame(Actor npc)
    {Held by the game right now: in a scene of a real quest, on a package of a quest the player is on (the quest moves
    them: Delphine on her way to Kynesgrove, 2026-12-08), or a quest of the player's whose shown objective points at
    them. A package put on them then stalls that quest ("Neloth disappeared and the quest stalled": a travel task the
    dialogue model had given him in the middle of The Path of Knowledge). A scene of the background (the bard's songs,
    two people chatting at an inn: a quest with no type and nothing in the journal) holds nobody (the DLL tells them
    apart: LivingWorldQuestHolds). Someone travelling with the player is the player's to send.}
    Return npc != None && !npc.IsPlayerTeammate() && IntelEngine.LivingWorldQuestHolds(npc)
EndFunction

Bool Function RefusesTask(Actor npc, String caller)
    {The door of the player's errands (travel, fetch, search, escort, a message): true when this NPC is not sent. A
    carriage driver or a ferryman quietly (told, the model only tries again: see IsUnsuitableTaskAgent). Someone the
    game holds right now (a real quest's scene, the target of an objective the player has open) is told why through
    TellFailure, so that what they say matches what they do: 4.0 refused them in silence, and the logs called them
    "carriage drivers". Children and the bard take tasks like anyone else (the inn's bard is let go from his song when
    his slot is taken: AllocateSlot).}
    If npc == None
        Return true
    EndIf
    If HeldByTheGame(npc)
        DebugMsg(caller + ": " + npc.GetDisplayName() + " is held by a quest of the game right now (its scene, its package, or an objective of the player's) - not sent")
        TellFailure(npc, npc.GetDisplayName() + " cannot leave what is going on here right now: nothing was set in motion.")
        Return true
    EndIf
    If IsUnsuitableTaskAgent(npc)
        DebugMsg(caller + ": " + npc.GetDisplayName() + " is not sent on tasks (carriage driver or ferryman)")
        Return true
    EndIf
    Return false
EndFunction

Int Property FAILURES_KEPT = 4 AutoReadOnly

Function TellFailure(Actor npc, String msgText, Actor akTarget = None)
    {A task that could not even begin (a place nobody knows, a person who cannot be found, no free hands) is told to
    the NPC once. The same failure told again within two minutes is only written to the log: the narration gives the
    dialogue model a turn, the model tries the same thing again, and the two went round and round ("Endaron does not
    know where interrogation chamber is", over a hundred calls in forty seconds, a dollar in half a minute). Kept per
    NPC and per message (the last FAILURES_KEPT of them): a different failure is told at once (one timestamp per NPC
    muted the second, different refusal, and the NPC promised what never happened).}
    If npc == None
        Return
    EndIf
    Float now = Utility.GetCurrentRealTime()
    ; The two lists go together, entry by entry; out of step (a save of a broken session), both start again.
    If StorageUtil.FloatListCount(npc, "Intel_FailTimes") != StorageUtil.StringListCount(npc, "Intel_FailTexts")
        StorageUtil.StringListClear(npc, "Intel_FailTexts")
        StorageUtil.FloatListClear(npc, "Intel_FailTimes")
    EndIf
    Int at = StorageUtil.StringListFind(npc, "Intel_FailTexts", msgText)
    If at >= 0
        Float last = StorageUtil.FloatListGet(npc, "Intel_FailTimes", at)
        StorageUtil.FloatListSet(npc, "Intel_FailTimes", at, now)
        If now >= last && now - last < 120.0   ; two minutes of real time
            DebugMsg("Not told again (the same failure " + ((now - last) as Int) + " s ago): " + msgText)
            Return
        EndIf
    Else
        ; The lists stay short: the oldest goes first.
        While StorageUtil.StringListCount(npc, "Intel_FailTexts") >= FAILURES_KEPT
            StorageUtil.StringListRemoveAt(npc, "Intel_FailTexts", 0)
            StorageUtil.FloatListRemoveAt(npc, "Intel_FailTimes", 0)
        EndWhile
        StorageUtil.StringListAdd(npc, "Intel_FailTexts", msgText)
        StorageUtil.FloatListAdd(npc, "Intel_FailTimes", now)
    EndIf
    StorageUtil.UnsetFloatValue(npc, "Intel_FailAt")   ; the one timestamp of before 4.0's mending
    SendTaskNarration(npc, msgText, akTarget)
EndFunction

Float Property SPEECH_GRACE_SECONDS = 7.0 AutoReadOnly
Float Property SPEECH_PENDING_MAX_SECONDS = 14.0 AutoReadOnly

; SkyrimNet's Package Manager page: the owner name and the row under which a running task is listed there.
String Property SN_PKG_OWNER = "IntelEngine" AutoReadOnly
String Property SN_TASK_ROW = "IntelEngine_Task" AutoReadOnly

Function LetFinishSpeaking(Actor npc)
    {A task that starts in conversation fires while the NPC is still answering ("Alright, I'll head to the
    Bannered Mare"). Putting the travel package on at that instant made them turn and walk off in the middle
    of the sentence. This waits until the line is over, SPEECH_GRACE_SECONDS at most. Nothing happens for an
    NPC who is not loaded (nobody would hear them). Latent: the caller re-checks its slot afterwards.}
    If npc == None || !npc.Is3DLoaded()
        Return
    EndIf
    ; The spoken reply usually begins a moment after the action has fired. SkyrimNet says so itself when a line
    ; is on its way (queued, being synthesized or playing: IsNPCSpeechPending); without that notice the voice
    ; gets a moment to start, as before.
    Float waited = 0.0
    If !IntelEngine.IsNPCSpeechPending(npc)
        Utility.Wait(0.7)
        waited = 0.7
    EndIf
    ; A line the engine hears is waited for SPEECH_GRACE_SECONDS at most; one SkyrimNet reports, which includes
    ; the seconds before the voice starts and the sentences still to come, a little longer.
    Bool talking = StillTalking(npc)
    Bool pending = IntelEngine.IsNPCSpeechPending(npc)
    While npc.Is3DLoaded() && ((talking && waited < SPEECH_GRACE_SECONDS) || (pending && waited < SPEECH_PENDING_MAX_SECONDS))
        Utility.Wait(0.4)
        waited += 0.4
        talking = StillTalking(npc)
        pending = IntelEngine.IsNPCSpeechPending(npc)
    EndWhile
EndFunction

Bool Function StillTalking(Actor npc)
    {The engine's own "is talking", unless SkyrimNet says their line is over: its sound has ended a second ago or more
    and nothing of theirs is on its way. The engine's mark stays on for seconds after a SkyrimNet line: twelve seconds
    after Ciri's last word a trip still waited its full seven seconds for her to finish (2026-12-12). Somebody
    SkyrimNet has never voiced is judged by the engine alone, as before.}
    If !IntelEngine.IsActorTalking(npc)
        Return False
    EndIf
    Return IntelEngine.IsNPCSpeechPending(npc) || IntelEngine.GetSecondsSinceNPCSpoke(npc) < 1.0
EndFunction

Function RememberWhereFrom(Actor npc)
    {Someone sets out to see the player: the spot they leave from is kept (their own marker), so that they can walk
    back there when the visit is over (WalkBack).}
    ObjectReference marker = PlaceMarkerOf(npc)
    If marker != None
        marker.MoveTo(npc)
        StorageUtil.SetIntValue(npc, "Intel_CameFrom", 1)
    EndIf
EndFunction

Function WalkBack(Actor npc)
    {Their visit to the player is over (the offer was answered, or they thought better of speaking): they walk back
    to where they came from instead of standing about beside the player (the user, 2026-11-19: "When declining
    Faendal's quest, he doesn't walk away"). Where they came from is beside the player anyway: home instead. The
    game's own packages take over again once they are there, or out of sight (CheckWalkHomeActors).}
    Actor player = Game.GetPlayer()
    Bool known = StorageUtil.GetIntValue(npc, "Intel_CameFrom") == 1
    StorageUtil.UnsetIntValue(npc, "Intel_CameFrom")
    If npc == None || npc.IsDead() || !npc.Is3DLoaded() || npc.IsInCombat() || npc.IsPlayerTeammate() || IsFollowingPlayer(npc)
        Return
    EndIf
    ; Nor anyone else of the player's party (one who waits on the player's word carries neither mark): the same test
    ; that lets them say a story's word where they stand (StoryEngine.DispatchArcOffer) keeps them from being walked
    ; off afterwards.
    If IntelEngine.StoryPartyHeld(npc)
        Return
    EndIf
    If FindSlotByActor(npc) >= 0 || TakenOverElsewhere(npc) || StorageUtil.FormListFind(self, "Intel_WalkHomeActors", npc as Form) >= 0
        Return
    EndIf
    ObjectReference dest = None
    If known
        dest = StorageUtil.GetFormValue(npc, "Intel_PlaceMarker") as ObjectReference
        If dest != None && !AwayFromPlayer(dest, player)
            dest = None
        EndIf
    EndIf
    If dest == None
        ; A home the player gave them (SeverActions) before the home the game has for them, as in ReleaseLinger.
        dest = IntelEngine_Speech.GivenHome(npc)
        If dest == None
            dest = IntelEngine.ResolveAnyDestination(npc, "home")
        EndIf
        If dest == None
            dest = IntelEngine.GetEditorLocationRef(npc)
        EndIf
        If dest != None && (!AwayFromPlayer(dest, player) || LeadsIn(dest, npc))
            dest = None
        EndIf
    EndIf
    If dest == None
        DebugMsg("Walk back: " + npc.GetDisplayName() + " belongs right here; left to their day")
        Return
    EndIf
    PO3_SKSEFunctions.SetLinkedRef(npc, dest, IntelEngine_TravelTarget)
    WalkHomeSoon(npc)
    DebugMsg("Walk back: " + npc.GetDisplayName() + " takes their leave and walks back")
EndFunction

Function LetGoOfPace(Actor npc, Package pace)
    {Takes a travel package off somebody and waits until the game has seen it gone. Taken off and put back in one go it
    is, to the game, the package that has been running all along: they keep the goal and the way they had, or stand
    where that way ended. (Uthgerd, whose visit was over, stood in the inn for 29 minutes with the walk home on her and
    put on "afresh" every 22 seconds; taken off, seen gone and put on again, she was out of the door in 20 seconds: test
    game, 2026-12-23.) The caller asks again afterwards whether they are still the caller's to send.}
    ActorUtil.RemovePackageOverride(npc, pace)
    npc.EvaluatePackage()
    Utility.Wait(0.3)
EndFunction

Function WalkHomeSoon(Actor npc)
    {Their walk (its goal is linked already) begins at the next look, a few seconds from now (WalkHomeWaits), not here.
    The package that walks them is the one a visitor stands by (StoryEngine.StandAt) and an errand's agent comes back
    with, so it has to be seen gone first (LetGoOfPace). Not waited for here: whoever lets them go still has them on a
    list of their own at this moment, and the look leaves such people alone.}
    ActorUtil.RemovePackageOverride(npc, TravelPackage_Walk)
    npc.EvaluatePackage()
    TrackWalkHome(npc)
    StorageUtil.SetFloatValue(npc, "Intel_WalkOffAt", Utility.GetCurrentRealTime())
    StorageUtil.SetFloatValue(npc, "Intel_WalkHomeFrom", Utility.GetCurrentGameTime())
    RequestTick(UPDATE_INTERVAL)
EndFunction

Bool Function AwayFromPlayer(ObjectReference place, Actor player)
    {Far enough from the player that walking there is leaving: another room, or a good stretch off outdoors.}
    If place == None || player == None
        Return false
    EndIf
    If place.GetParentCell() != player.GetParentCell() && (place.IsInInterior() || player.IsInInterior())
        Return true
    EndIf
    Float off = place.GetDistance(player)
    Return off <= 0.0 || off > 1200.0
EndFunction

Bool Function InPlayersRoom(ObjectReference place)
    Actor player = Game.GetPlayer()
    Return place != None && player.IsInInterior() && place.GetParentCell() == player.GetParentCell()
EndFunction

Bool Function LeadsIn(ObjectReference place, Actor npc)
    {The place is the front door of the very house they are in: whoever is at home already is not walked out of it. (Mikael,
    whose home is the inn he plays in, was sent to its door from inside, and through it; his day had him back within
    three seconds, and out again, five times in half a minute: test game, 2026-12-23.)}
    If place == None || npc == None || !npc.IsInInterior()
        Return false
    EndIf
    ObjectReference inside = IntelEngine.GetDoorDestinationRef(place)
    Return inside != None && inside.GetParentCell() == npc.GetParentCell()
EndFunction

Function TrackWalkHome(Actor npc)
    StorageUtil.SetFloatValue(npc, "Intel_WalkHomeUntil", Utility.GetCurrentGameTime() + WALK_HOME_MAX_HOURS / 24.0)
    ; Remember where home is: the linked ref can later belong to something else that took the NPC over.
    StorageUtil.SetFormValue(npc, "Intel_WalkHomeRef", npc.GetLinkedRef(IntelEngine_TravelTarget))
    StorageUtil.FormListAdd(self, "Intel_WalkHomeActors", npc as Form, false)
EndFunction

Function EndWalkHome(Actor npc, Bool removeOverride)
    If removeOverride
        ActorUtil.RemovePackageOverride(npc, TravelPackage_Walk)
        PO3_SKSEFunctions.SetLinkedRef(npc, None, IntelEngine_TravelTarget)
        npc.EvaluatePackage()
    EndIf
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkHomeUntil")
    StorageUtil.UnsetFormValue(npc, "Intel_WalkHomeRef")
    StorageUtil.UnsetFormValue(npc, "Intel_WalkHomeDoor")
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkHomeFrom")
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkOffAt")
    StorageUtil.FormListRemove(self, "Intel_WalkHomeActors", npc as Form, true)
EndFunction

Float Property SCENE_REST_HOURS = 1.0 AutoReadOnly
{After a private scene a walk home waits this many game hours more.}

Bool Function WalkHomeWaits(Actor npc, Float now)
    {A walk home (or back) stands aside for a private scene of another mod: its package comes off so that they can go
    where the scene wants them, and it goes on again a while after the scene, never in the middle of a talk. A walk
    that is to begin, or to begin anew (WalkHomeSoon), goes on here as well, once the game has seen it gone. True
    while it waits, and at the look that puts it on: it sets off to where it leads now, and nothing more is done then.}
    Float from = StorageUtil.GetFloatValue(npc, "Intel_WalkHomeFrom", 0.0)
    If InAPrivateScene(npc)
        If from <= 0.0
            ActorUtil.RemovePackageOverride(npc, TravelPackage_Walk)
            npc.EvaluatePackage()
            DebugMsg("Walk home: " + npc.GetDisplayName() + " is called to a private scene: the walk waits")
        EndIf
        StorageUtil.UnsetFloatValue(npc, "Intel_WalkOffAt")
        StorageUtil.SetFloatValue(npc, "Intel_WalkHomeFrom", now + SCENE_REST_HOURS / 24.0)
        StorageUtil.SetFloatValue(npc, "Intel_WalkHomeUntil", now + (SCENE_REST_HOURS + WALK_HOME_MAX_HOURS) / 24.0)
        Return true
    EndIf
    If from <= 0.0
        Return false
    EndIf
    Bool begins = StorageUtil.HasFloatValue(npc, "Intel_WalkOffAt")
    Float gone = Utility.GetCurrentRealTime() - StorageUtil.GetFloatValue(npc, "Intel_WalkOffAt", 0.0)
    ; (Below zero: from before the game was restarted.) No look at the talk for a walk that begins: whoever let them go
    ; has seen to that, and many people carry the player as the one they speak with for minutes after the last word.
    ; (Uthgerd stood on because of it, in the first try of this: test game, 2026-12-23.) What is really being said does
    ; count: a talk the player begins in those seconds is finished first.
    If npc.Is3DLoaded() && !IsFollowingPlayer(npc) && (now < from || (begins && ((gone >= 0.0 && gone < 0.5) || IsHeldByTalk(npc))) || (!begins && IsTalkingWithPlayer(npc)))
        Return true
    EndIf
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkHomeFrom")
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkOffAt")
    If npc.Is3DLoaded() && !IsFollowingPlayer(npc)
        If !begins   ; (after a scene; a walk that begins has its time already, and one begun anew gets no more)
            StorageUtil.SetFloatValue(npc, "Intel_WalkHomeUntil", now + WALK_HOME_MAX_HOURS / 24.0)
        EndIf
        ActorUtil.AddPackageOverride(npc, TravelPackage_Walk, PRIORITY_TRAVEL, 1)
        npc.EvaluatePackage()
        DebugMsg("Walk home: " + npc.GetDisplayName() + " sets off now")
        Return true
    EndIf
    Return false
EndFunction

Bool Function WalkHomePending()
    {Someone is on a walk home or back (WalkBack, the walk home after a task): the story engine keeps its short tick
    while that is so, so the walk's package comes off the moment they are there. It used to come off with the hourly
    sweep: Faendal stood rooted at the spot he had walked back to for two and a half minutes (test game, 2026-11-19).}
    Return StorageUtil.FormListCount(self, "Intel_WalkHomeActors") > 0
EndFunction

Function CheckWalkHomeActors()
    {Take the walk-home override off again: at home, out of sight, recruited, on a new task, or after the limit.}
    Int i = StorageUtil.FormListCount(self, "Intel_WalkHomeActors") - 1
    Float now = Utility.GetCurrentGameTime()
    While i >= 0
        Actor npc = StorageUtil.FormListGet(self, "Intel_WalkHomeActors", i) as Actor
        If npc == None || npc.IsDead() || npc.IsDisabled()
            StorageUtil.FormListRemoveAt(self, "Intel_WalkHomeActors", i)
        ElseIf FindSlotByActor(npc) >= 0 || TakenOverElsewhere(npc)
            ; A task (as agent or target), a story or a linger owns them now: its own package and linked ref
            ; are in place, leave both alone.
            EndWalkHome(npc, false)
        ElseIf !WalkHomeWaits(npc, now)
            ObjectReference home = StorageUtil.GetFormValue(npc, "Intel_WalkHomeRef") as ObjectReference
            If home == None
                home = npc.GetLinkedRef(IntelEngine_TravelTarget)       ; tracked by an earlier version
            EndIf
            Bool done = home == None || !npc.Is3DLoaded() || IsFollowingPlayer(npc)
            If !done && now >= StorageUtil.GetFloatValue(npc, "Intel_WalkHomeUntil", 0.0)
                If IntelEngine_Speech.OnceFollowed(npc)
                    ; Someone whose own packages only keep them where they stand (once of the player's party, not
                    ; now) is not left there because the walk ran out in the player's sight: it stays on, and
                    ; out of sight they are home (below). (Heidi, 2026-12-10: told to walk home from the Riverwood
                    ; Trader, she had not set off when the limit came, and would have stood there for good.)
                    StorageUtil.SetFloatValue(npc, "Intel_WalkHomeUntil", now + WALK_HOME_MAX_HOURS / 24.0)
                Else
                    done = true
                EndIf
            EndIf
            If !done && npc.GetParentCell() == home.GetParentCell() && npc.GetDistance(home) < 400.0
                done = true
            EndIf
            Bool anew = false
            If !done
                ; The way there, a door at a time. A walk under way keeps the goal it began with, home, and the game
                ; takes them there through doors of its own choosing: a new target here is for a walk that begins
                ; anew, because it got nowhere or because a door lies behind them. So: to the way out of the room
                ; they are in; at that door, through it; out of doors, to the front door of home; at that door,
                ; inside; then to the place itself. (Heidi, 2026-12-10, ran the walk for three sessions without a
                ; step: she had stood by the same package when the visit ended. LetGoOfPace.)
                ObjectReference want = home
                ObjectReference wayOut = IntelEngine_Speech.WalkDoor(npc, home, 0)
                If wayOut != None
                    want = wayOut
                    If IntelEngine_Speech.AtDoor(npc, wayOut)
                        ObjectReference beyond = IntelEngine_Speech.WalkDoor(npc, home, 1)
                        If beyond != None
                            npc.MoveTo(beyond)
                            want = home   ; (the next look names the next door, if there is one)
                            anew = true
                            DebugMsg("Walk home: " + npc.GetDisplayName() + " goes through a door")
                            ; Out of sight behind it, the walk ends where they belong (below). Left at the door with
                            ; no package until the next look, their own day would bring them straight back in.
                            Utility.Wait(0.2)
                            If !npc.Is3DLoaded()
                                anew = false
                                done = true
                            EndIf
                        EndIf
                    EndIf
                EndIf
                ; Pointed there when the walk has no target, or one of its own (home, or the door before). A target
                ; that is somebody else's (a story's linger, a quest, a battle, a life: all write the same link)
                ; is theirs and is left alone.
                ObjectReference has = npc.GetLinkedRef(IntelEngine_TravelTarget)
                If has != want && (has == None || has == home || has == StorageUtil.GetFormValue(npc, "Intel_WalkHomeDoor") as ObjectReference)
                    PO3_SKSEFunctions.SetLinkedRef(npc, want, IntelEngine_TravelTarget)
                    If want == home
                        StorageUtil.UnsetFormValue(npc, "Intel_WalkHomeDoor")
                    Else
                        StorageUtil.SetFormValue(npc, "Intel_WalkHomeDoor", want)
                    EndIf
                    npc.EvaluatePackage()
                EndIf
            EndIf
            If !done && (anew || IntelEngine_Speech.WalkLook(npc, home, IntelEngine_TravelTarget, TravelPackage_Walk) == "still")
                ; A door lies behind them, or our walk runs, it has a target, nothing holds them, and they have not
                ; taken a step (the DLL wrote what it saw to the log). It begins anew: off now, on again at the next
                ; look. (Both in one go, as it was until 4.3, changes nothing for the game: LetGoOfPace.)
                Float until = StorageUtil.GetFloatValue(npc, "Intel_WalkHomeUntil", 0.0)
                WalkHomeSoon(npc)
                StorageUtil.SetFloatValue(npc, "Intel_WalkHomeUntil", until)
                StorageUtil.SetFormValue(npc, "Intel_WalkHomeRef", home)
            EndIf
            If done
                If !npc.Is3DLoaded() && !IsFollowingPlayer(npc)
                    ; Nobody is watching: finish the walk where they belong. "Home" can be a location's map
                    ; marker when nothing better was known; their own editor spot is the real place, or the home
                    ; the player gave them (SeverActions).
                    ObjectReference given = IntelEngine_Speech.GivenHome(npc)
                    If given != None
                        SetDownAtHome(npc, given)
                    ElseIf home != None && InPlayersRoom(IntelEngine.GetEditorLocationRef(npc))
                        npc.MoveTo(home)       ; (not back into the room they have just walked out of)
                    Else
                        npc.MoveToMyEditorLocation()
                    EndIf
                EndIf
                If !IsFollowingPlayer(npc)
                    IntelEngine_Speech.HomeReached(npc)   ; (where the player "left" them is where they are now)
                EndIf
                DebugMsg("Walk home finished: " + npc.GetDisplayName())
                EndWalkHome(npc, true)
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

Bool Function TakenOverElsewhere(Actor npc)
    {Held by the story engine or by a lingering fetch or escort: things that hand out packages without a slot.}
    If StoryEngine && StoryEngine.HoldsActor(npc)
        Return true
    EndIf
    If NPCTasks && NPCTasks.HoldsActor(npc)
        Return true
    EndIf
    ; B3: waiting at their meeting without a slot.
    If Travel && Travel.HoldsActor(npc)
        Return true
    EndIf
    Return false
EndFunction

Bool Function OwnsPackagesOf(Actor npc)
    {Does any live IntelEngine state account for this NPC running one of our packages?}
    If FindSlotByActor(npc) >= 0
        Return true
    EndIf
    If Schedule && Schedule.HoldsActor(npc)
        Return true
    EndIf
    ; B3: one who waits at their meeting without a slot keeps the package of the trip's wait (Travel.ParkWaiter).
    If Travel && Travel.HoldsActor(npc)
        Return true
    EndIf
    If StorageUtil.FormListFind(self, "Intel_WalkHomeActors", npc as Form) >= 0
        Return true
    EndIf
    If StoryEngine && StoryEngine.HoldsActor(npc)
        Return true
    EndIf
    If NPCTasks && NPCTasks.HoldsActor(npc)
        Return true
    EndIf
    ; A battle's soldiers come up and walk off on our travel packages, with no task slot behind them.
    If Battle && Battle.HoldsActor(npc)
        Return true
    EndIf
    ; Somebody the mod made who is walking off to be taken away once out of the loaded ground (SeeOff): the order
    ; that leads them away is theirs until then.
    If LeavingActors && LeavingActors.Find(npc) >= 0
        Return true
    EndIf
    ; A road meeting of a venture (IntelEngine_Quests) gives its people packages without a task slot; the sweep took
    ; Jenassa's and Vilkas' off on the road (2026-11-18). Its mark is trusted while the venture is live, and for a
    ; little while after it ended (they walk off and are let go once out of sight); a mark left behind stops counting.
    ; The men of a tale's ambush come to the player on our jog package (IntelEngine_Arcs.ComeAt).
    If StorageUtil.GetIntValue(npc, "Intel_ArcThug", 0) > 0
        Return true
    EndIf
    Int venture = StorageUtil.GetIntValue(npc, "Intel_RoadVenture", 0)
    If venture > 0
        Int phase = IntelEngine.QuestField(venture, "phase")
        If phase == 0 || phase == 1 || Utility.GetCurrentGameTime() - StorageUtil.GetFloatValue(npc, "Intel_RoadVentureAt", 0.0) < 0.1
            Return true
        EndIf
    EndIf
    ; Somebody who knows the player and walks over to greet them, or stays with them a while after (IntelEngine_Lives),
    ; has our walk or sandbox package with no slot behind it. Theirs for as long as a greeting can last (eighteen
    ; seconds of walking, two minutes of company: well under the hour's twentieth counted here); a mark left behind
    ; by a greeting that never ended stops counting, and the sweep takes the package as it would any other.
    Float greetingAt = StorageUtil.GetFloatValue(npc, "Intel_GreetingAt", -1.0)
    Float greetingNow = Utility.GetCurrentGameTime()
    If greetingAt >= 0.0 && greetingNow >= greetingAt && greetingNow - greetingAt < 0.05
        Return true
    EndIf
    Return false
EndFunction

Float _lastSweepGameTime = 0.0

Float _tickDueRealTime = 0.0

Function RequestTick(Float seconds)
    {Ask for the next monitoring tick. Every script of this quest shares ONE real-time update registration (it
    belongs to the quest, not to the script), and every OnUpdate fires in all of them. Each script used to call
    RegisterForSingleUpdate itself, so the last caller won: the story engine's 30-second idle poll, registered
    at the end of its handler, kept replacing the 3-second travel poll and the half-second return poll. Travelling
    NPCs were looked at every half minute. Here a request only re-registers when it is sooner than what is pending.}
    Float now = Utility.GetCurrentRealTime()
    If _tickDueRealTime > now + 0.25 && _tickDueRealTime <= now + seconds + 0.01 && _tickDueRealTime < now + 120.0
        Return
    EndIf
    _tickDueRealTime = now + seconds
    RegisterForSingleUpdate(seconds)
EndFunction

Float _gameTickDue = 0.0

Function RequestGameTimeTick(Float hours)
    {Game-time twin of RequestTick. Story, Schedule and Battle share the quest's one game-time registration,
    so the last RegisterForSingleUpdateGameTime won: the story engine re-registered on every monitoring tick
    (every 3 s while a task ran), pushing the timer back forever and replacing Battle's and Schedule's timers.
    Only re-register when this request is sooner than what is pending. Every OnUpdateGameTime checks whether
    its own work is due, so firing on the soonest request is safe. The registration and _gameTickDue are both
    saved, so they stay in step across loads. No slack before the due time: Schedule.OnUpdate asks on every
    real-time tick, so any slack window would let that tick push a nearly-due timer back again. If a timer
    fires a hair early or a registration is lost, the first request after _gameTickDue passes re-arms it.}
    Float now = Utility.GetCurrentGameTime()
    Float due = now + hours / 24.0
    If _gameTickDue > now && _gameTickDue <= due
        Return
    EndIf
    _gameTickDue = due
    RegisterForSingleUpdateGameTime(hours)
EndFunction

Function SweepIfDue()
    {Run the sweep once per game hour, whoever asks: the real-time monitoring loops and the game-time event.}
    Float now = Utility.GetCurrentGameTime()
    If now < _lastSweepGameTime || now - _lastSweepGameTime >= 1.0 / 24.0
        _lastSweepGameTime = now
        SweepStalePackages()
    EndIf
    ; Those the mod made who are to go once the game no longer holds their body (it keeps its own time).
    LookAtLeaving()
    IntelEngine_Doors.LookAtHomes()     ; 4.3: homes nobody needs open any more
EndFunction

Function SweepStalePackages(Bool atOnce = false)
    {The dashboard lists NPCs who run an IntelEngine package without a task ("Other IE packages") and offers a
    Remove button. This does the same on its own, once per game hour and on load, for every such NPC that nothing
    in the mod accounts for any more. An NPC has to be found unaccounted for on two sweeps in a row, so a package
    that was just handed out between two bookkeeping steps is never taken away. atOnce (the manual reset)
    releases them on the first sighting.}
    CheckWalkHomeActors()
    ValidateSlots()
    Float nowGame = Utility.GetCurrentGameTime()
    Int[] ids = new Int[6]
    ids[0] = TravelPackage_Walk.GetFormID()
    ids[1] = TravelPackage_Jog.GetFormID()
    ids[2] = TravelPackage_Run.GetFormID()
    If TravelPackage_Stalk
        ids[3] = TravelPackage_Stalk.GetFormID()
    EndIf
    If SandboxPackage
        ids[4] = SandboxPackage.GetFormID()
    EndIf
    If SandboxNearPlayerPackage
        ids[5] = SandboxNearPlayerPackage.GetFormID()
    EndIf
    Actor[] holders = IntelEngine.GetActorsWithPackages(ids)
    If holders.Length > 0
        DebugMsg("Sweep: " + holders.Length + " NPC(s) currently run an IntelEngine package")
    EndIf
    Int i = 0
    While i < holders.Length
        Actor npc = holders[i]
        If npc != None
            Float seenAt = StorageUtil.GetFloatValue(npc, "Intel_StaleSeenAt", 0.0)
            If OwnsPackagesOf(npc)
                StorageUtil.UnsetFloatValue(npc, "Intel_StaleSeenAt")
            ElseIf !atOnce && (seenAt <= 0.0 || nowGame < seenAt || nowGame - seenAt > 0.25)
                ; First sighting, or the last one is more than six game hours old and counts no longer.
                StorageUtil.SetFloatValue(npc, "Intel_StaleSeenAt", nowGame)
            Else
                DebugMsg("Sweep: " + npc.GetDisplayName() + " still ran an IntelEngine package with no task behind it -> released")
                StorageUtil.UnsetFloatValue(npc, "Intel_StaleSeenAt")
                ; The whole release, not the packages alone: the task faction and the task keys kept the NPC
                ; "busy" for every later request.
                ReleaseAgent(npc, -1)
            EndIf
        EndIf
        i += 1
    EndWhile
EndFunction

; =============================================================================
; PEOPLE THE MOD MADE: HOW THEY LEAVE THE GAME
; =============================================================================
; Nobody is switched off (Disable) or deleted while the game holds their body (Is3DLoaded), however far off or unseen.
; It takes the skeleton apart under whatever else is working on it: on a big mod list with hair-and-cloth physics on
; every body that crashed the game eighteen seconds after a soldier standing 2,500 units off was removed (2026-11-21;
; IntelEngine_Battle.SweepSoldiers was mended then, and this is the same rule for everybody else the mod makes: an
; ambush party, the killer of a political event, quest enemies, hired men, shades).
; What is safe: somebody who was never switched on; somebody whose body is not in the game (they have left the loaded
; ground, or the player has); the dead left lying until that ground is gone. (The game's own DeleteWhenAble waits for
; the same.) So whoever is to go and is still there is put on a list, kept in the save so that nobody stays in the
; world for good, and is taken away at a later look, once their body is no longer in the game. The living can be sent
; walking off meanwhile (SeeOff); somebody who is not shown can step out of the loaded ground (StepOut).

Actor[] Property LeavingActors Auto Hidden              ; made by the mod, to go once the game does not hold their body
Int Property LeavingCount = 0 Auto Hidden
Float Property LEAVING_LOOK_SECONDS = 15.0 AutoReadOnly ; real seconds between looks at the list
Int Property LEAVING_LOOK_MOST = 16 AutoReadOnly        ; at most this many of them are looked at in one look
Float _leavingLookAt = 0.0
Bool _leavingLooking = false
Int _leavingTop = 0             ; nobody is on the list at or past this place
Int _leavingNext = 0            ; where the next look begins
Float _loadedAt = 0.0           ; the real time of this load: for LEAVING_LOOK_SECONDS after it, a body that is not in
                                ; the game may be on its way in (BodiesSettling)

Bool Function RemoveUnloaded(Actor who)
    {Takes somebody the mod made out of the game if that is safe now: their body is not in it. True: they are gone (or
    there was nobody). False: the game holds their body, or may be about to (the first seconds after a load), and
    nothing was done to them. Only ever for somebody the mod made: it deletes, and it takes every package override off
    them, other mods' too (ClearPackageOverride, which the mod no longer uses on anybody else: it took other mods'
    orders off people they belong to, GitHub issue #38). Who reaches it: battle soldiers and the killer of an attempt
    on a leader (IntelEngine_Battle), quest enemies and bosses and faction ambushers (IntelEngine_StoryEngine), the
    foe a quest re-makes (IntelEngine_Quests), a tale's hired men and shades (IntelEngine_Arcs), all made by the mod's
    own natives or PlaceAtMe; and this list, which only they are put on.}
    If who == None
        Return true
    EndIf
    If who.IsDeleted()
        Return true
    EndIf
    If BodiesSettling()
        Return false
    EndIf
    If who.Is3DLoaded()
        Return false
    EndIf
    ; Switched off straight after the look (every call into the game is a frame in which a body can come in). What is
    ; kept under their id, outside of them, goes before the deletion: the id of a deleted reference is handed out
    ; again, and whoever gets it would walk off with the travel order, or be taken for one of a story's hired men.
    who.DisableNoWait()
    ActorUtil.ClearPackageOverride(who)
    StorageUtil.ClearAllObjPrefix(who, "Intel_")
    IntelEngine_Speech.NameGoes(who)
    who.Delete()
    Return true
EndFunction

Bool Function BodiesSettling()
    {The first seconds after a load: the bodies around the player are still coming into the game.}
    Float now = Utility.GetCurrentRealTime()
    Return now >= _loadedAt && now - _loadedAt < LEAVING_LOOK_SECONDS   ; (an earlier session's time lies ahead of now)
EndFunction

Bool Function ListLeaver(Actor who)
    {Onto the list of those who go once their body is not in the game. False: no room on it.}
    If who == None
        Return true
    EndIf
    If !LeavingActors || LeavingActors.Length != 128
        LeavingActors = new Actor[128]
        LeavingCount = 0
        _leavingTop = 0
        _leavingNext = 0
    EndIf
    If LeavingActors.Find(who) >= 0
        Return true
    EndIf
    Int slot = LeavingActors.Find(None)
    If slot < 0
        ; Never seen: 128 waiting. Those who can go, go now; with no room even then, the caller is told.
        LookAtLeaving(true)
        slot = LeavingActors.Find(None)
        If slot < 0
            DebugMsg("Leaving: no room on the list for " + who)
            Return false
        EndIf
    EndIf
    ; (Nothing between finding the place and taking it lets another call in.)
    LeavingActors[slot] = who
    LeavingCount += 1
    If slot >= _leavingTop
        _leavingTop = slot + 1
    EndIf
    RequestTick(LEAVING_LOOK_SECONDS)
    Return true
EndFunction

Function RecountLeavers()
    {At a load: the list as the save has it, counted once (a load is where a whole pass belongs, not a frame of play).}
    LeavingCount = 0
    _leavingTop = 0
    _leavingNext = 0
    If !LeavingActors
        Return
    EndIf
    Int i = 0
    While i < LeavingActors.Length
        If LeavingActors[i] != None
            LeavingCount += 1
            _leavingTop = i + 1
        EndIf
        i += 1
    EndWhile
EndFunction

Bool Function LeaveWhenGone(Actor who)
    {Somebody the mod made is to go, as they are (alive or dead; nothing about them is changed): at once when their body
    is not in the game, else at a later look, once it no longer is. True: gone, or on the list. False: no room on the
    list (128 waiting, never seen): the caller decides.}
    If RemoveUnloaded(who)
        Return true
    EndIf
    Return ListLeaver(who)
EndFunction

Function SendOff(Actor who, ObjectReference exit)
    {No more fighting, weapon away, and off they walk toward exit (None: they stay where they are). Not somebody in the
    middle of a killing blow or down and bleeding (see IntelEngine_Battle.SendSoldierOff). The caller keeps the list.}
    If who == None || who.IsDead() || who.IsInKillMove() || who.IsBleedingOut()
        Return
    EndIf
    who.SetActorValue("Aggression", 0.0)
    who.StopCombat()
    who.StopCombatAlarm()
    who.SheatheWeapon()
    If exit != None
        RemoveIntelPackages(who, false)
        ; The game does not begin a package anew for somebody who is on it already (IntelEngine_Battle.PaceFor): they
        ; are never given the one they are on.
        Package pace = TravelPackage_Walk
        If who.GetCurrentPackage() == pace
            pace = TravelPackage_Jog
        EndIf
        PO3_SKSEFunctions.SetLinkedRef(who, exit, IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(who, pace, PRIORITY_TRAVEL, 1)
    EndIf
    who.EvaluatePackage()
EndFunction

Function SeeOff(Actor who, ObjectReference exit = None)
    {Somebody the mod made is done with. Gone at once when their body is not in the game; else the living stop
    fighting and walk off toward exit (None: they stay where they are), the dead are left lying, and each is taken
    away at a later look, once they have walked out of the loaded ground or the player has left it.}
    LeaveWhenGone(who)
    If who == None || who.IsDeleted() || who.IsDead()
        Return
    EndIf
    If who.IsInKillMove() || who.IsBleedingOut()
        ; Not now: a later look at the list sends them, when they are on their feet.
        StorageUtil.SetIntValue(who, "Intel_LeaveCalm", 1)
        StorageUtil.SetFormValue(who, "Intel_LeaveTo", exit)
        Return
    EndIf
    SendOff(who, exit)
EndFunction

ObjectReference Function WayOut(Actor who, String factionId = "")
    {Where somebody walks off to: a town a long way off, on the side of the player they are on already, a faction's
    people toward where that faction is at home (the battles' IntelEngine.BattleWayHome: one of the game's own
    markers, which nobody removes, so no travel order is ever left pointing at a deleted one). None: no town known.}
    Actor player = Game.GetPlayer()
    Float dx = 0.0
    Float dy = 0.0
    If who != None
        dx = who.GetPositionX() - player.GetPositionX()
        dy = who.GetPositionY() - player.GetPositionY()
    EndIf
    Return IntelEngine.BattleWayHome(factionId, player.GetPositionX(), player.GetPositionY(), dx, dy, true, None)
EndFunction

Bool Function GroundInGame(ObjectReference at)
    {Is the ground this stands on in the game now?}
    If at == None
        Return false
    EndIf
    Cell there = at.GetParentCell()
    Return there != None && there.IsAttached()
EndFunction

Bool Function StepOut(Actor who)
    {Somebody the mod made has to be gone now, and is not shown (alpha 0: hidden while being placed, or faded out as
    the story has it). They are moved to a town a long way off whose ground is not in the game: the game's own road
    out of the loaded ground (whoever walks through a door to somewhere else takes it), on which the game lets go of
    the body itself. A later look takes them away. No such town now: they stay on the list, unseen, until the ground
    they stand on is gone (and nobody unseen fights meanwhile). True: their body is out of the game.}
    If RemoveUnloaded(who)
        Return true
    EndIf
    who.SetActorValue("Aggression", 0.0)
    who.StopCombat()
    Actor player = Game.GetPlayer()
    ObjectReference far = IntelEngine.BattleWayHome("", player.GetPositionX(), player.GetPositionY(), 0.0, 0.0, false, None)
    If far != None && GroundInGame(far)
        ; The nearest town a march away is in the game (a long view on this mod list): the next one out.
        far = IntelEngine.BattleWayHome("", player.GetPositionX(), player.GetPositionY(), 0.0, 0.0, false, far)
    EndIf
    If far != None && !GroundInGame(far)
        who.MoveTo(far)
    Else
        DebugMsg("Leaving: no town out of the game for " + who + " to step out to - stays, unseen, until the ground is gone")
    EndIf
    ; Never taken away in the moment the game lets go of the body: not before a look's full time from now (kept on
    ; them, so that nobody else on the list waits for it).
    StorageUtil.SetFloatValue(who, "Intel_LeaveAfter", Utility.GetCurrentRealTime() + LEAVING_LOOK_SECONDS)
    ListLeaver(who)
    Return !who.Is3DLoaded()
EndFunction

Bool Function HideNewcomer(Actor who)
    {Somebody just made is switched off to be put in their place unseen: only while the game does not hold their body
    yet. True: they are switched off (move them, then switch them on). False: their body is in the game already (the
    natives behind a quest's enemies and its boss, SpawnQuestEnemies and SpawnQuestBoss, make them switched on, and a
    body can be there a few frames later): they stay as and where they were made. (Two calls into the game, no more:
    every one is a frame in which a body can arrive. Switching off somebody who is switched off already does nothing.)}
    If who == None
        Return false
    EndIf
    If who.Is3DLoaded()
        Return false
    EndIf
    who.DisableNoWait()
    Return true
EndFunction

Function LookAtLeaving(Bool atOnce = false)
    {Every LEAVING_LOOK_SECONDS while somebody is on the list (asked by every monitoring round, SweepIfDue, and by the
    hourly game-time round): whoever's body is no longer in the game is taken away; whoever was down when sent off is
    sent off now. Nothing of it is a frame's work: with nobody on the list it is one comparison; a look takes at most
    LEAVING_LOOK_MOST of them, each a few calls into the game that the game spreads over its frames (one a frame), and
    the next look goes on where this one stopped. (A load counts the list once: RecountLeavers, from Maintenance.)}
    If LeavingCount <= 0 || !LeavingActors
        Return
    EndIf
    Float now = Utility.GetCurrentRealTime()
    If !atOnce && now < _leavingLookAt && _leavingLookAt - now <= 60.0     ; (a stamp from an earlier session lies far ahead)
        Return
    EndIf
    If _leavingLooking
        Return              ; one look at a time: the calls below let other events in
    EndIf
    If BodiesSettling()
        Return              ; nobody can be taken away yet (RemoveUnloaded)
    EndIf
    _leavingLooking = true
    _leavingLookAt = now + LEAVING_LOOK_SECONDS
    Int top = _leavingTop
    If top > LeavingActors.Length
        top = LeavingActors.Length
    EndIf
    Int i = _leavingNext
    If i < 0 || i >= top
        i = 0
    EndIf
    Int looked = 0
    Int passed = 0
    Int gone = 0
    While passed < top && looked < LEAVING_LOOK_MOST
        Actor who = LeavingActors[i]
        If who != None
            looked += 1
            Float after = StorageUtil.GetFloatValue(who, "Intel_LeaveAfter", 0.0)
            If after > now && after - now <= 60.0
                ; Stepped out of the loaded ground only just now (StepOut): the game lets go of the body first.
            ElseIf RemoveUnloaded(who)
                If LeavingActors[i] == who
                    LeavingActors[i] = None
                    LeavingCount -= 1
                EndIf
                gone += 1
            ElseIf StorageUtil.GetIntValue(who, "Intel_LeaveCalm") == 1 && !who.IsInKillMove() && !who.IsBleedingOut()
                ObjectReference exit = StorageUtil.GetFormValue(who, "Intel_LeaveTo") as ObjectReference
                StorageUtil.UnsetIntValue(who, "Intel_LeaveCalm")
                StorageUtil.UnsetFormValue(who, "Intel_LeaveTo")
                SendOff(who, exit)
            EndIf
        EndIf
        passed += 1
        i += 1
        If i >= top
            i = 0
        EndIf
    EndWhile
    _leavingNext = i
    ; The end of the list comes back to the last one still on it. (Nothing in here lets another call in: whoever was
    ; put on the list while the calls above ran is counted already, by ListLeaver.)
    While _leavingTop > 0 && LeavingActors[_leavingTop - 1] == None
        _leavingTop -= 1
    EndWhile
    If _leavingTop <= 0 || LeavingCount < 0
        LeavingCount = 0
        _leavingNext = 0
    EndIf
    Float wait = LEAVING_LOOK_SECONDS
    If passed < top
        ; Cut short at LEAVING_LOOK_MOST: the others soon.
        wait = 5.0
        _leavingLookAt = Utility.GetCurrentRealTime() + wait
    EndIf
    _leavingLooking = false
    If gone > 0
        DebugMsg("Leaving: " + gone + " whose bodies were no longer in the game are removed; " + LeavingCount + " still wait")
    EndIf
    If LeavingCount > 0
        RequestTick(wait)
    EndIf
EndFunction

Bool Function IsCarriageDriver(Actor npc)
    {A carriage driver must not be made the target of a fetch or an escort, or be moved to the player by a
    search, either: a travel package or a teleport takes them off the cart just like a task of their own
    would (see IsUnsuitableTaskAgent). Children, whom that function also refuses as agents, may be fetched
    and escorted.}
    If npc == None
        Return false
    EndIf
    If !_softFormsResolved
        ResolveSoftForms()
    EndIf
    Return _carriageSystemFaction != None && npc.IsInFaction(_carriageSystemFaction)
EndFunction

Function DismissFollowerForTask(Actor npc)
    {Prepare NPC for a new IntelEngine task: take off what makes them follow the player (SkyrimNet's FollowPlayer
    package, SeverActions' casual follow), IntelEngine's own package overrides and the vanilla follower flag.

    Other mods' PapyrusUtil overrides stay. They used to be wiped here (ActorUtil.ClearPackageOverride), which cost
    follower frameworks their packages with nothing to put them back (galanx/IntelEngine-GamePlugin#38, seen with
    Nether's Follower Framework and without it). The wipe was for SkyrimNet's follow package: SetPlayerTeammate(false)
    only clears the vanilla follower flag, and with that package still on her Ingrid followed the player for an hour
    and a half instead of walking to the Western Watchtower. It is taken off by name now.
    IntelEngine's task functions (GoToLocation, FetchNPC, etc.) apply their own packages right after this call.
    (Doc comment after Gerkinfeltser's pull request #31, which made the same fix for 3.8.)

    Note: EvaluatePackage is NOT called here: callers apply their own packages first, then evaluate. This prevents
    a brief gap where the NPC has no overrides and reverts to default AI.}

    ; What makes them follow the player is taken off by name: SkyrimNet's own follow, SeverActions' casual follow, and
    ; anything of IntelEngine's still on them. Every other mod's package overrides stay where they are. All of them
    ; used to be wiped here (ActorUtil.ClearPackageOverride), which cost other mods their own data: Nether's Follower
    ; Framework lost the "home base" it keeps as such an override (GitHub #38).
    ; Somebody on an outing with the player (Quests.OnOutingOffer) is the player's follower for its length only: the
    ; outing ends here without a word, and they are not given back to the player as a follower when the task is over.
    Bool outingGuest = False
    IntelEngine_Quests keeper = Quest.GetQuest("IntelEngine_QuestKeeper") as IntelEngine_Quests
    If keeper != None && StorageUtil.GetIntValue(npc, "Intel_OutingGuide", 0) <= 0
        outingGuest = keeper.TaskTakesOver(npc)
    EndIf
    ; Leave framework teammates on their own roster. The temporary wait mark
    ; blocks catch-up while our package runs and ReleaseAgent removes our mark.
    If !outingGuest && IntelEngine_API.IsFrameworkFollower(npc)
        RemoveIntelPackages(npc, false)
        MarkAwayOnErrand(npc)
        Return
    EndIf
    If SkyrimNetApi.HasPackage(npc, "FollowPlayer") == 1
        SkyrimNetApi.UnregisterPackage(npc, "FollowPlayer")
        StorageUtil.SetIntValue(npc, "Intel_WasAccompanying", 1)
        DebugMsg(npc.GetDisplayName() + ": SkyrimNet's FollowPlayer package removed for the task")
    EndIf
    IntelEngine.StopCasualFollow(npc)
    RemoveIntelPackages(npc, false)

    ; H39: for the game they are told to wait until the errand is over (MarkAwayOnErrand). Before the flag goes:
    ; the mark asks it.
    MarkAwayOnErrand(npc)

    ; Also clear vanilla follower state so the engine doesn't re-apply follow AI
    If npc.IsPlayerTeammate()
        If !outingGuest
            StorageUtil.SetIntValue(npc, "Intel_WasFollower", 1)
        EndIf
        npc.SetPlayerTeammate(false)
        DebugMsg("Dismissed follower: " + npc.GetDisplayName())
    EndIf
EndFunction

Function MarkAwayOnErrand(Actor npc)
    {H39. A follower sent on an errand is, for the game, told to wait until the errand is over: the game's own value
    WaitingForPlayer is 1 for its length. Follower mods keep their own watch on a follower who has fallen behind and
    set them down beside the player: The Iceheart Sisters every ten seconds, for whoever is in the follower faction,
    more than 3500 units off and not told to wait (CSV_Anja_StayClose: MoveTo the player). Anja, sent to the gates,
    went out of the inn's door and stood beside the player again eight seconds later, twice (the user, 2026-12-14:
    "why did Anja when she wanted to travel to whiterun, keep teleporting behind the player again?"). Taking the
    teammate flag off told such a watch nothing. "Told to wait" is the game's own word for a follower who is not
    to be fetched, and every such watch asks it. Only for a follower of the player (the flag, or the game's follower
    faction), and only where the value is 0: somebody the player told to wait is left as they are, now and after.
    Taken back in ReleaseAgent, where every task ends. (The living world reads the value too; for somebody on a
    task of ours it counts as 0 there: LivingWorldLives.cpp ReadPartyOrder.)}
    If npc == None || StorageUtil.GetIntValue(npc, "Intel_ErrandWait") == 1
        Return
    EndIf
    If !_softFormsResolved
        ResolveSoftForms()
    EndIf
    ; (No variable here is called like the alias asked for below: the compiler keeps one spelling of a word for the
    ; whole script, and a variable's would become the alias name's.)
    Bool ofTheParty = npc.IsPlayerTeammate()
    If !ofTheParty && _currentFollowerFaction
        ofTheParty = npc.GetFactionRank(_currentFollowerFaction) >= 0
    EndIf
    If !ofTheParty || npc.GetActorValue("WaitingForPlayer") != 0.0
        Return
    EndIf
    ; The game's own follower: a wait order of earlier days leaves a timer on their alias (DialogueFollowerScript
    ; FollowerWait: every 72 game hours) that "follow me" does not stop. It stops itself when it next fires and finds
    ; them following; finding the value at 1 it sends them away as tired of waiting (FollowerAliasScript). They are
    ; following now (the value is 0), so a timer still running is that leftover: it is stopped here, before our mark
    ; could meet it. A wait order given later starts its own.
    Quest gameFollowers = Game.GetFormFromFile(0x000750BA, "Skyrim.esm") as Quest   ; DialogueFollower
    If gameFollowers
        ReferenceAlias theirs = gameFollowers.GetAliasByName("Follower") as ReferenceAlias
        If theirs && theirs.GetActorReference() == npc
            theirs.UnregisterForUpdateGameTime()
        EndIf
    EndIf
    npc.SetActorValue("WaitingForPlayer", 1.0)
    StorageUtil.SetIntValue(npc, "Intel_ErrandWait", 1)
    DebugMsg(npc.GetDisplayName() + " is told to wait, for the game, while the errand lasts (no follower mod fetches them back)")
EndFunction

Function EndAwayOnErrand(Actor npc)
    {H39: the errand is over: whoever MarkAwayOnErrand told to wait follows again. Somebody told to wait by the
    player before the errand never got the mark and stays as they were.}
    If npc == None || StorageUtil.GetIntValue(npc, "Intel_ErrandWait") != 1
        Return
    EndIf
    StorageUtil.UnsetIntValue(npc, "Intel_ErrandWait")
    If npc.GetActorValue("WaitingForPlayer") == 1.0
        npc.SetActorValue("WaitingForPlayer", 0.0)
    EndIf
EndFunction

; The first time an existing save uses the new row, respect its previous fetch preference.
Int Function ItemConfirmation()
    Int fallback = 2
    If StoryEngine
        fallback = StoryEngine.ConfirmFetchPerson
    ElseIf StorageUtil.GetIntValue(Game.GetPlayer(), "Intel_TaskConfirmPrompt", 1) == 0
        fallback = 0
    EndIf
    Return StorageUtil.GetIntValue(Game.GetPlayer(), "Intel_ConfirmItemErrand", fallback)
EndFunction

Function SetItemConfirmation(Int mode)
    If mode >= 0 && mode <= 2
        StorageUtil.SetIntValue(Game.GetPlayer(), "Intel_ConfirmItemErrand", mode)
    EndIf
EndFunction

; C23: "Not now" in a task's window (it was "Deny", and everybody within earshot was told that the player had refused: a
; tavern full of people then felt sorry for the one refused). It is said kindly, and only the one who asked knows of it.
; asWish: what they wanted, reading on from "wanted to" ("go to Riverwood").
Function ToldNotNow(Actor npc, String asWish)
    String player = Game.GetPlayer().GetDisplayName()
    InjectFact(npc, "wanted to " + asWish + "; " + player + " asked them in a friendly way to leave it for now, and they did")
    DebugMsg("Task permission: " + npc.GetDisplayName() + " wanted to " + asWish + "; the player said not now, only they know")
EndFunction

Int Function ShowTaskConfirmation(Actor npc, String promptText)
    {Legacy wrapper — calls per-action version with empty action (uses old global toggle).}
    return ShowTaskConfirmationForAction(npc, promptText, "")
EndFunction

Int Function ShowTaskConfirmationForAction(Actor npc, String promptText, String actionName, String taskOrigin = "")
    {Per-action confirmation prompt. Returns: 0=allow, 1=not now (they are told, kindly and alone: ToldNotNow), 2=nothing is said, 3=auto-follow this guide only.
    Mode per action: 0=disabled, 1=followers only, 2=everyone.}

    ; Per-action follower skip — checked BEFORE confirmation prompt
    If npc.IsPlayerTeammate() && actionName != "" && StoryEngine != None
        Bool skipFollower = false
        If actionName == "GoToLocation"
            skipFollower = StoryEngine.SkipFollowerGoToLocation
        ElseIf actionName == "DeliverMessage"
            skipFollower = StoryEngine.SkipFollowerDeliverMessage
        ElseIf actionName == "FetchPerson"
            skipFollower = StoryEngine.SkipFollowerFetchPerson
        ElseIf actionName == "EscortTarget"
            skipFollower = StoryEngine.SkipFollowerEscortTarget
        ElseIf actionName == "SearchForActor"
            skipFollower = StoryEngine.SkipFollowerSearchForActor
        ElseIf actionName == "ScheduleFetch"
            skipFollower = StoryEngine.SkipFollowerScheduleFetch
        ElseIf actionName == "ScheduleDelivery"
            skipFollower = StoryEngine.SkipFollowerScheduleDelivery
        ElseIf actionName == "ScheduleMeeting"
            skipFollower = StoryEngine.SkipFollowerScheduleMeeting
        EndIf
        If skipFollower
            DebugMsg("Skipping " + actionName + " for follower " + npc.GetDisplayName())
            Return 2  ; deny silent
        EndIf
    EndIf

    ; A scheduled fetch or delivery was agreed to when it was scheduled; asking again when it starts meant
    ; that not answering in time dropped it without a word.
    If actionName != "ItemErrand" && StorageUtil.GetIntValue(npc, "Intel_ScheduledExecution") == 1
        StorageUtil.UnsetIntValue(npc, "Intel_ScheduledExecution")
        Return 0
    EndIf

    If taskOrigin == "Director" || taskOrigin == "Second leg" || taskOrigin == "IntelEngine scout"
        Return 0  ; Director-dispatched actions skip the confirmation prompt; so does a trip's second leg (its window named both)
    EndIf

    Int mode = 0
    If actionName == "ItemErrand"
        mode = ItemConfirmation()
    ElseIf actionName != "" && StoryEngine != None
        If actionName == "GoToLocation"
            mode = StoryEngine.ConfirmGoToLocation
        ElseIf actionName == "DeliverMessage"
            mode = StoryEngine.ConfirmDeliverMessage
        ElseIf actionName == "FetchPerson"
            mode = StoryEngine.ConfirmFetchPerson
        ElseIf actionName == "EscortTarget"
            mode = StoryEngine.ConfirmEscortTarget
        ElseIf actionName == "SearchForActor"
            mode = StoryEngine.ConfirmSearchForActor
        ElseIf actionName == "ScheduleFetch"
            mode = StoryEngine.ConfirmScheduleFetch
        ElseIf actionName == "ScheduleDelivery"
            mode = StoryEngine.ConfirmScheduleDelivery
        ElseIf actionName == "ScheduleMeeting"
            mode = StoryEngine.ConfirmScheduleMeeting
        EndIf
    Else
        ; Legacy fallback: old global toggle
        mode = StorageUtil.GetIntValue(Game.GetPlayer(), "Intel_TaskConfirmPrompt")
        If mode == 1
            mode = 2  ; old toggle was binary (on=everyone), map to mode 2
        EndIf
    EndIf

    ; Prepared for SkyrimNet's Actions V2 (announced, not released as of 4.2). With it SkyrimNet checks by itself, before
    ; an action reaches this script, that the NPC really agreed to act (a model step the player never sees; its own
    ; confirmation window is switched off in IntelEngine's V2 files, so nobody is ever asked twice). "Everyone" became
    ; the default in 4.2 to stop tasks started by mistake, which is what that check is for: so for the tasks whose V2
    ; description says "only because {player} asked", the question steps back to followers, as it was up to 4.1.1.
    ; Not for going somewhere (an NPC may set off there on their own idea, and that is what the question is for), and
    ; not for a meeting (asked about everyone before 4.2 too). IntelEngine.ini AskAfterActionCheck=always keeps every
    ; question as set. Nothing changes on a SkyrimNet without Actions V2 (the native is false there).
    If mode == 2 && taskOrigin == "SkyrimNet dialogue action" && !npc.IsPlayerTeammate() \
        && (actionName == "DeliverMessage" || actionName == "FetchPerson" || actionName == "EscortTarget" || actionName == "SearchForActor" \
            || actionName == "ScheduleFetch" || actionName == "ScheduleDelivery") \
        && IntelEngine_Speech.ActionCheckStandsIn()
        DebugMsg("Task permission: " + actionName + " of " + npc.GetDisplayName() + " is not asked about (SkyrimNet's own check passed it; AskAfterActionCheck=auto)")
        Return 0
    EndIf

    If mode == 0
        Return 0  ; disabled
    EndIf

    If mode == 1
        ; Followers only — skip if NPC is not the player's active follower
        If !npc.IsPlayerTeammate()
            Return 0
        EndIf
    EndIf

    ; mode 1 (follower matched) or mode 2 (everyone) — show prompt
    ; Unanswered, the request counts as Deny (Silent) once the time is up, so it never holds up the game.
    If !ChoiceHostReady()
        ; No window can be shown (no Magelight UI 1.7.1 or newer): the task goes ahead, as tasks did without a window
        ; before; a silent "no" here stopped every task of everyone, the defaults being "Everyone" now.
        If !_mlMissingTold
            _mlMissingTold = True
            NotifyPlayer("IntelEngine's windows need Magelight UI 1.7.1 or newer: it comes with IntelEngine's installer.")
        EndIf
        ; Never treat an unavailable UI as authorization for an item transfer.
        If actionName == "ItemErrand"
            Return 2
        EndIf
        Return 0
    EndIf
    String result
    If actionName == "SearchForActor"
        result = ShowChoice(npc.GetDisplayName(), "Task permission", promptText, "Follow manually", "Auto-follow", "Not now", PROMPT_SECONDS_TASK, npc)
        If result == "Auto-follow"
            Return 3
        ElseIf result == "Follow manually"
            Return 0
        EndIf
    Else
        result = ShowChoice(npc.GetDisplayName(), "Task permission", promptText, "Allow", "Not now", "Say nothing", PROMPT_SECONDS_TASK, npc)
    EndIf
    If result == "Not now"
        Return 1
    ElseIf result == "Allow"
        Return 0
    EndIf
    Return 2
EndFunction

String Function DetermineLatenessOutcome(Float actualGameTime, Float deadlineGameTime)
    ; C++ handles the comparison logic (stale-bytecode-safe)
    return IntelEngine.DetermineLatenessOutcome(deadlineGameTime, actualGameTime, MeetingGracePeriod)
EndFunction

Function InitializeStuckTrackingForSlot(Int slot, Actor npc)
    {Reset C++ StuckDetector and record task start time.}
    IntelEngine.ResetStuckSlot(slot, npc)
    StorageUtil.SetFloatValue(npc, "Intel_TaskStartTime", Utility.GetCurrentGameTime())
EndFunction

Function InitializeDepartureTracking(Int slot, Actor npc)
    {Reset departure tracking for a slot via C++ DepartureDetector.
    Stores NPC's current XY position as baseline. All position math
    and tick counting happens in native code — no StorageUtil overhead.}
    IntelEngine.ResetDepartureSlot(slot, npc)
EndFunction

Function InitOffScreenTracking(Int slot, Actor npc, ObjectReference dest)
    {Calculate estimated arrival time from distance and initialize C++ tracker.
    Shared by Travel, NPCTasks, and any future task that involves traveling.
    Uses CalculateDeadlineFromDistance for consistent speed estimation.}
    If npc == None || dest == None
        Return
    EndIf
    Float estimatedArrival = IntelEngine.CalculateDeadlineFromDistance(npc, dest, false, 0.5, 18.0)
    IntelEngine.InitOffScreenTravel(slot, estimatedArrival, npc)
    IntelEngine.SetSlotOffscreenArrival(slot, estimatedArrival)
    StorageUtil.SetFloatValue(npc, "Intel_OffscreenArrival", estimatedArrival)
    DebugMsg(npc.GetDisplayName() + " off-screen tracking: est. arrival in " + ((estimatedArrival - Utility.GetCurrentGameTime()) * 24.0) + "h")
EndFunction

Function UnlockHomeForTask(Actor akAgent, Actor targetNPC, Bool together = false)
    {Anti-trespass: the target's home is opened so that the agent can enter, for as long as this errand needs it
    (IntelEngine_Doors). Shared by FetchNPC, DeliverMessage, SearchForActor, EscortTarget: all have an Actor target.
    A door that takes a key, or that a quest is using, stays shut: they wait before it, or meet that person elsewhere.
    together: that person comes home with them, and lets them in.}
    If IntelEngine.SetHomeDoorAccess(targetNPC, false) == None      ; (which door it is, and nothing else)
        Return
    EndIf
    Int homeCellId = IntelEngine.GetLastResolvedHomeCellId()
    If homeCellId == 0
        Return
    EndIf
    If IntelEngine_Doors.OpenFor(homeCellId, akAgent, targetNPC, together) == 2
        StorageUtil.SetIntValue(akAgent, "Intel_UnlockedHomeCellId", homeCellId)
        DebugMsg("Unlocked " + targetNPC.GetDisplayName() + "'s home door for task")
    Else
        DebugMsg(targetNPC.GetDisplayName() + "'s home stays shut for " + akAgent.GetDisplayName())
    EndIf
EndFunction

Function EnsureBuildingAccess(Actor npc)
    {Single source of truth: if NPC is inside an interior cell, unlock the door
    and remove trespass so the player can enter. Called at all arrival points
    (Travel, StoryEngine, NPC Social). For as long as they are there for it (IntelEngine_Doors), and only where one of the
    two belongs: somebody else's home is not opened for a meeting.}
    If npc == None
        return
    EndIf
    Cell npcCell = npc.GetParentCell()
    If npcCell == None || !npcCell.IsInterior()
        return
    EndIf
    Int cellId = npcCell.GetFormID()
    If cellId == 0
        return
    EndIf
    ; Already unlocked this cell for this NPC?
    Int existingCellId = StorageUtil.GetIntValue(npc, "Intel_UnlockedHomeCellId")
    If existingCellId == cellId
        return
    EndIf
    ; Unlock the NPC's current building (door + trespass removal)
    If IntelEngine_Doors.OpenFor(cellId, npc, Game.GetPlayer()) == 2
        StorageUtil.SetIntValue(npc, "Intel_UnlockedHomeCellId", cellId)
        DebugMsg("Building access: unlocked cell " + cellId + " for " + npc.GetDisplayName())
    EndIf
EndFunction

Bool Function HandleOffScreenTravel(Int slot, Actor npc, ObjectReference dest)
    {Check if off-screen NPC should be teleported to destination.
    Returns true if teleported (caller should handle arrival).
    Returns false if still in transit (do nothing).}
    Int status = IntelEngine.CheckOffScreenProgress(slot, npc, Utility.GetCurrentGameTime())
    Float now = Utility.GetCurrentRealTime()
    Float lastDiag = StorageUtil.GetFloatValue(npc, "Intel_OffscreenDiagAt", -10.0)
    If now < lastDiag || now - lastDiag >= 10.0
        DebugMsg("[diag:offscreen] " + npc.GetDisplayName() + " status=" + status)
        StorageUtil.SetFloatValue(npc, "Intel_OffscreenDiagAt", now)
    EndIf
    If status == 1
        ; Nobody is set down beside a player who is where nobody could have followed them (another plane, a land
        ; across the sea), and no story's visitor in a dungeon after them: "npcs spawn in dangerous places to talk
        ; to me and they die / im in the soul carion / how did they even manage to get here" (a user, 2026-11-20).
        ; A story's visitor lets it be until the two next meet; somebody on the player's own errand waits where
        ; they are until the player is back.
        Int barred = IntelEngine.PlaceBarsArrival(npc, dest)
        If barred > 0
            If StoryEngine != None && StoryEngine.CallOffWhereNobodyComes(npc)
                Return false
            ElseIf barred >= 2
                Float waitedAt = StorageUtil.GetFloatValue(npc, "Intel_BarredWaitAt", -100.0)
                If now < waitedAt || now - waitedAt >= 60.0
                    DebugMsg(npc.GetDisplayName() + " is not set down beside the player: nobody could have followed them there. They wait.")
                    StorageUtil.SetFloatValue(npc, "Intel_BarredWaitAt", now)
                EndIf
                Return false
            EndIf
        EndIf
        ; Someone who was walking over to the player and whom the player has left behind (another town, another hold)
        ; is never set down beside the player there: they let it be until the two next meet (Faendal of Riverwood
        ; stood behind the player in an inn at Whiterun a minute and a half after the player left, 2026-11-19).
        If StoryEngine != None && StoryEngine.LetsItBe(npc)
            Return false
        EndIf
        DebugMsg("[diag:arrival] " + npc.GetDisplayName() + " off-screen arrival " + IntelEngine.DescribeDistance(npc, dest))
        ; 4.3: whom they go to see is at home behind a door that is not opened for them (it takes a key, a quest is using it):
        ; they wait before it as a visitor does, until that person comes out or the errand's time is up.
        If AtShutDoor(npc, dest) > 0
            InitOffScreenTracking(slot, npc, dest)
            Return false
        EndIf
        If PlaceForUnseenArrival(npc, dest)
            ; The destination is where the player is standing: the NPC was put at the way in and walks the
            ; rest with the package they already have. Arrival is noticed like any other.
            InitOffScreenTracking(slot, npc, dest)
            If npc.Is3DLoaded()
                npc.EvaluatePackage()       ; (never anybody who is not there yet: below)
            EndIf
            Return false
        EndIf
        If dest == (Game.GetPlayer() as ObjectReference)
            ; No way in was found for somebody whose goal is the player: never onto the spot the player stands on.
            ; A few steps behind what the player is looking at, and they walk the rest (TeleportBehindPlayer).
            TeleportBehindPlayer(npc, 300.0)
            InitOffScreenTracking(slot, npc, dest)
            If npc.Is3DLoaded()
                npc.EvaluatePackage()
            EndIf
            Return false
        EndIf
        npc.MoveTo(dest)
        Utility.Wait(0.3)
        ; Only someone who is loaded is evaluated. An NPC out of sight who is evaluated goes to their own
        ; routine on the spot, whatever override they carry: a messenger was back home (in the player's
        ; cell) a third of a second after being placed beside the recipient across town.
        If npc.Is3DLoaded()
            npc.EvaluatePackage()
        EndIf
        Return true
    EndIf
    Return false
EndFunction

Int Function AtShutDoor(Actor npc, ObjectReference dest, Bool setDown = true)
    {4.3: is whom they go to see behind a door that is not opened for them (IntelEngine_Doors.Doorstep)? 0: no. 1: yes, and they
    are not there yet. 2: they stand before it. setDown: whoever is on the way is put before it, if the player does not see it.}
    If npc == None || dest == None || dest == (Game.GetPlayer() as ObjectReference)
        Return 0
    EndIf
    ObjectReference shutDoor = IntelEngine_Doors.Doorstep(npc, dest)
    If shutDoor == None
        Return 0
    EndIf
    If setDown && !IntelEngine_Speech.AtDoor(npc, shutDoor) && !PlayerCanSee(npc) && !PlaceForUnseenArrival(npc, shutDoor)
        SetAtDoor(npc, shutDoor)
        DebugMsg(npc.GetDisplayName() + " waits at a door that is locked for them")
    EndIf
    If IntelEngine_Speech.AtDoor(npc, shutDoor)
        Return 2
    EndIf
    Return 1
EndFunction

Bool Function PlaceForUnseenArrival(Actor npc, ObjectReference dest)
    {An NPC who travelled unseen has "arrived", but the destination is in front of the player (they are waiting
    at the meeting spot, or are the destination themselves). Appearing on the spot is a pop-in. Indoors the NPC is
    put at a door of the player's cell, as if they had just come in; outdoors a good way behind the player.
    False when the destination is not near the player: then it is simply the place to be.}
    Actor player = Game.GetPlayer()
    If dest == None || npc == None
        Return false
    EndIf
    Cell playerCell = player.GetParentCell()
    If playerCell != None && playerCell.IsInterior()
        If dest.GetParentCell() != playerCell
            Return false
        EndIf
        ObjectReference wayIn = WayIntoPlayerCell()
        If wayIn == None
            Return false
        EndIf
        SetAtDoor(npc, wayIn)
        ; (How near they had come counts from here on: a hall's far end read as "the player walked off".)
        StorageUtil.UnsetFloatValue(npc, "Intel_WalkStartDist")
        StorageUtil.UnsetFloatValue(npc, "Intel_WalkPlayerX")
        StorageUtil.UnsetFloatValue(npc, "Intel_WalkPlayerY")
        DebugMsg(npc.GetDisplayName() + " placed at the door of the player's cell to walk in")
        Return true
    EndIf
    If dest != (player as ObjectReference)
        If !GroundInGame(dest)
            Return false        ; (asked of the ground, not of the thing itself: a marker has nothing to be seen, and is there all the same)
        EndIf
        If player.GetDistance(dest) > 3000.0
            ; 4.3: some way off, but in the player's surroundings: close to it, where the player does not see them appear. With
            ; all of that in view they stay where they are, and come later.
            Return SetDownNear(npc, dest, 200.0) >= 0
        EndIf
    EndIf
    ; (H36: from the side they come from, where a walker would come into sight; behind the player's view only when
    ; that side is not known.)
    If SetDownOnTheirWay(npc) < 0.0
        TeleportBehindPlayer(npc, 2500.0)
    EndIf
    Return true
EndFunction

Float Function SetDownOnTheirWay(Actor npc)
    {H36. Somebody who has come to the player unseen is set down where a walker would come into the player's
    surroundings: at their own door or the town's gate when that is near, else far out (6500 units) on the side
    they come from, to walk the rest in the open. They were set down a little way behind the player wherever they
    came from (the user, 2026-12-14: "otherwise they can creep up behind the player"). Returns how far from the
    player that is, or -1 when their side is not known (or the player is in a room): the caller keeps its own way.}
    Float[] at = IntelEngine_Speech.ComesFrom(npc)
    If at.Length >= 4 && at[3] == 3.0
        ; Far out on the ground: its height is looked at by the game's own thread in its next frame. Nothing waits
        ; for that inside a frame (H40): this script steps aside for a moment and asks again.
        Utility.Wait(0.1)
        If FindSlotByAgent(npc) < 0 && !WaitsWithoutSlot(npc)
            Return 0.0      ; called off meanwhile: nobody is moved
        EndIf
        at = IntelEngine_Speech.ComesFrom(npc)
        If at.Length >= 4 && at[3] == 3.0
            Utility.Wait(0.3)
            If FindSlotByAgent(npc) < 0 && !WaitsWithoutSlot(npc)
                Return 0.0
            EndIf
            at = IntelEngine_Speech.ComesFrom(npc)
        EndIf
    EndIf
    If at.Length < 4 || at[3] == 3.0
        Return -1.0         ; not known, or the ground was not read (a menu, a load): the caller's own way
    EndIf
    npc.MoveTo(Game.GetPlayer(), at[0], at[1], at[2], false)
    Float off = Math.Sqrt(at[0] * at[0] + at[1] * at[1])
    If at[3] == 1.0
        DebugMsg(npc.GetDisplayName() + " comes through a door on their way, " + off + " units from the player")
    Else
        DebugMsg(npc.GetDisplayName() + " comes into the player's surroundings from their own side, " + off + " units off")
    EndIf
    Return off
EndFunction

Bool Function PlayerCanSee(Actor npc)
    {Would the player notice this NPC being moved? Loaded and on screen (for the player, HasLOS is true only for what
    is in view), however far off (4.3: on open ground somebody 6000 units away is seen vanishing as well). Used to keep
    recovery moves out of sight.}
    If npc == None || !npc.Is3DLoaded()
        Return false
    EndIf
    Return Game.GetPlayer().HasLOS(npc) || IntelEngine_Speech.PlayerSees(npc)
EndFunction

Bool Function OnTheDoorstep(Actor npc, ObjectReference doorway)
    {4.3. "Arrived" comes some three hundred units before a door that somebody goes through. Before the player's eyes nobody
    vanishes there: they walk up to the door first. True at the door, with nobody looking, and after ten seconds of
    getting no nearer.}
    Float now = Utility.GetCurrentRealTime()
    Float since = StorageUtil.GetFloatValue(npc, "Intel_DoorstepSince", -1.0)
    If IntelEngine_Speech.AtDoor(npc, doorway) || !PlayerCanSee(npc) || (since >= 0.0 && now >= since && now - since >= 10.0)
        StorageUtil.UnsetFloatValue(npc, "Intel_DoorstepSince")
        Return true
    EndIf
    If since < 0.0 || now < since
        StorageUtil.SetFloatValue(npc, "Intel_DoorstepSince", now)
    EndIf
    RequestTick(1.0)
    Return false
EndFunction

Int Function SetDownNear(Actor npc, ObjectReference dest, Float distance = 150.0)
    {4.3. A few steps from where they are going, where the player does not see them appear. 1: they stand there. 0: all of it is
    in the player's view, and they are where they were. -1: no ground is known there: the caller's own way.}
    Float[] spot = IntelEngine_Speech.GroundBehind(npc, dest, distance)
    If spot.Length >= 3
        npc.MoveTo(dest, spot[0], spot[1], spot[2], false)
        Return 1
    ElseIf spot.Length > 0
        Return 0
    EndIf
    Return -1
EndFunction

Function SetDownAtHome(Actor npc, ObjectReference home)
    {Out of the player's sight somebody is home at once. With the player in that very room they come in at its door, as
    anybody does who comes home, and do not stand in the middle of it.}
    If InPlayersRoom(home) && npc.GetParentCell() != home.GetParentCell()
        ObjectReference wayIn = WayIntoPlayerCell()
        If wayIn != None
            SetAtDoor(npc, wayIn)
            Return
        EndIf
    EndIf
    npc.MoveTo(home)
EndFunction

Package Function TravelPackageOn(Actor npc, Package fallback)
    {The travel package this NPC is running right now, else the one given. Recovery used to put the slot's
    nominal speed back on top of whatever was really applied (a walk for the return leg, the stalk package of
    a stalker), which left two travel overrides at the same priority: a walking NPC broke into a jog after one
    recovery, a stalker stood up.}
    Package running = npc.GetCurrentPackage()
    If running != None && (running == TravelPackage_Walk || running == TravelPackage_Jog || running == TravelPackage_Run || running == TravelPackage_Stalk)
        Return running
    EndIf
    Return fallback
EndFunction

String Function CellNameOf(Actor npc)
    Cell where = npc.GetParentCell()
    If where == None
        Return "none"
    EndIf
    If where.IsInterior()
        Return where.GetName()
    EndIf
    Return "outdoors"
EndFunction

Function DiagDeparture(Actor npc, Int seconds = 60)
    {Development aid: one log line a second about an NPC on a task: why they are, or are not, moving, and
    where they are (also while they are not loaded).
    sit: 0 standing, 2 sitting down, 3 seated, 4 getting up. pkg: the package that is running.
    Call it just before the task is given (it writes to the Papyrus log whatever the debug setting).}
    If npc == None
        Return
    EndIf
    Float x0 = npc.GetPositionX()
    Float y0 = npc.GetPositionY()
    Int i = 0
    While i < seconds
        Package running = npc.GetCurrentPackage()
        String pkg = "none"
        If running == TravelPackage_Walk || running == TravelPackage_Jog || running == TravelPackage_Run || running == TravelPackage_Stalk
            pkg = "travel"
        ElseIf running == SandboxPackage || running == SandboxNearPlayerPackage
            pkg = "ie-sandbox"
        ElseIf running != None
            pkg = "other:" + running.GetFormID()
        EndIf
        Float dx = npc.GetPositionX() - x0
        Float dy = npc.GetPositionY() - y0
        Debug.Trace("IntelEngine: [diag:depart] " + npc.GetDisplayName() + " t=" + i + " sit=" + npc.GetSitState() + " pkg=" + pkg \
            + " overrides=" + ActorUtil.CountPackageOverride(npc) + " talking=" + IntelEngine.IsActorTalking(npc) \
            + " pending=" + IntelEngine.IsNPCSpeechPending(npc) + " dlg=" + (npc.GetDialogueTarget() != None) \
            + " moved=" + (Math.sqrt(dx * dx + dy * dy) as Int) + " loaded=" + npc.Is3DLoaded() + " cell=" + CellNameOf(npc))
        Utility.Wait(1.0)
        i += 1
    EndWhile
    Debug.Trace("IntelEngine: [diag:depart] " + npc.GetDisplayName() + " end (loaded=" + npc.Is3DLoaded() + ")")
EndFunction

Quest _bardAudienceQuest
Quest _bardSongsQuest
Int Property BARD_RELEASE_TRIES = 4 AutoReadOnly
Float Property HELD_PATIENCE_SECONDS = 120.0 AutoReadOnly
; How long after a task starts the NPC's own reaction (the CancelCurrentTask action) cannot end it.
Float Property TASK_CANCEL_GRACE_SECONDS = 45.0 AutoReadOnly

Bool Function ReleaseFromBardAudience(Actor npc)
    {When a bard starts a song, the game takes up to five people in the room into the audience (the vanilla
    quest BardAudienceQuest, aliases Bystander1 to 5): they stand and listen until the song is over, whatever
    package override they carry. Someone just sent on an errand sat for most of a minute, and someone already
    walking stopped in the doorway (seen in the Bannered Mare, 2026-11-13). Taking them out of the audience
    lets the errand go on at once; the song goes on without them. True when the NPC was in it.}
    If npc == None
        Return false
    EndIf
    If _bardAudienceQuest == None
        _bardAudienceQuest = Game.GetFormFromFile(0x001062A7, "Skyrim.esm") as Quest
    EndIf
    If _bardAudienceQuest == None || !_bardAudienceQuest.IsRunning()
        Return false
    EndIf
    Bool released = false
    Int n = _bardAudienceQuest.GetNumAliases()
    While n > 0
        n -= 1
        ReferenceAlias seat = _bardAudienceQuest.GetNthAlias(n) as ReferenceAlias
        ; Listeners only. The quest's "Bard" seat is the performer's and is a required alias: the game logs
        ; "Cannot clear a non-optional alias" for trying, and it was tried every three seconds for a bard
        ; sent on an errand (see ReleaseBardFromSong).
        If seat != None && seat.GetReference() == npc && seat.GetName() != "Bard"
            seat.Clear()
            released = true
        EndIf
    EndWhile
    Return released
EndFunction

Bool Function ReleaseBardFromSong(Actor npc, Bool atTaskStart = false)
    {The inn's own bard is held by the scenes of the vanilla quest BardSongs for as long as the player is in
    the room: he walks to his spot and plays, one piece after another, and a scene beats any package override.
    A bard sent on an errand never left (Mikael in the Bannered Mare, 2026-11-13). The game's own way to free
    a bard is BardSongsScript.StopAllSongs(): it ends the piece and keeps the next one from starting by
    itself. He plays again when his own routine next asks for a song. True when the NPC was performing.}
    If npc == None
        Return false
    EndIf
    If _bardSongsQuest == None
        _bardSongsQuest = Game.GetFormFromFile(0x00074A55, "Skyrim.esm") as Quest
    EndIf
    If _bardSongsQuest == None
        Return false
    EndIf
    Scene playing = npc.GetCurrentScene()
    Bool inSong = playing != None && playing.GetOwningQuest() == _bardSongsQuest
    BardSongsScript songs = _bardSongsQuest as BardSongsScript
    If !inSong && !(atTaskStart && IsTheInnsBard(songs, npc))
        Return false
    EndIf
    If songs != None
        songs.StopAllSongs()    ; also keeps the next piece from starting by itself
    EndIf
    If inSong && playing.IsPlaying()
        playing.Stop()          ; a second bard's pieces are not on that list
    EndIf
    Return inSong || atTaskStart
EndFunction

Bool Function IsTheInnsBard(BardSongsScript songs, Actor npc)
    {Is this the bard the game's song quest plays with? Between two pieces, or while he sings a SkyrimNet-voiced
    song, the game reports no scene for him, and a task that began then left the songs going on: Mikael, sent to
    a meeting, played on for half an hour past it (2026-11-18).}
    If songs == None || npc == None
        Return false
    EndIf
    Return (songs.BardSongs_Bard != None && songs.BardSongs_Bard.GetActorReference() == npc) \
        || (songs.BardSongsInstrumental_Bard != None && songs.BardSongsInstrumental_Bard.GetActorReference() == npc)
EndFunction

Bool Function ReleasePerformingBard(Int slot, Actor npc)
    {For the checks that stand down while an NPC is talking: a bard's song is a scene line, so a bard on a task
    counts as talking for as long as he performs, and those checks never reached HeldByAnotherPackage, which
    would have ended the song. Ends it first, a few times per task at most. True when he was performing.}
    If npc == None || !npc.Is3DLoaded()
        Return false
    EndIf
    Int releases = StorageUtil.GetIntValue(npc, "Intel_BardReleases")
    If releases >= BARD_RELEASE_TRIES || !ReleaseBardFromSong(npc)
        Return false
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_BardReleases", releases + 1)
    DebugMsg(npc.GetDisplayName() + " was performing as the bard -> the song is ended, the task goes on")
    npc.EvaluatePackage()
    IntelEngine.ResetStuckSlot(slot, npc)
    Return true
EndFunction

Int Function ReleaseFromBardHold(Actor npc, Bool atTaskStart = false)
    {Out of whatever a bard's performance has someone doing: 2 when they were the one performing, 1 when they
    were listening, 0 when neither. atTaskStart: a task begins for them, so the inn's bard stops his songs even
    when no piece is playing this moment.}
    If ReleaseBardFromSong(npc, atTaskStart)
        Return 2
    EndIf
    If ReleaseFromBardAudience(npc)
        Return 1
    EndIf
    Return 0
EndFunction

Bool Function OutOfPlayersSight(Actor npc)
    {Is nobody watching this NPC? A task that ran out of time, or never got going, is finished quietly when
    nobody is, and called off aloud when the player has been looking on. "Not loaded" was the test for it.
    But once the player has walked through a town its outdoor cells stay in memory: someone sent from the inn
    is still loaded out in the street while the player sits indoors, and their errand was called off as if
    watched (seen three times in one evening on a full load order). In the player's own cell they count as
    watched; elsewhere it is what the player can actually see.}
    If npc == None || !npc.Is3DLoaded()
        Return true
    EndIf
    If npc.GetParentCell() == Game.GetPlayer().GetParentCell()
        Return false
    EndIf
    Return !PlayerCanSee(npc)
EndFunction

Bool Function HeldByAnotherPackage(Int slot, Actor npc)
    {Stuck detection is for an NPC who is trying to walk and cannot. One whose running package is not ours
    is not trying: the game has them doing something else (a scene, a quest's alias package). True in that
    case, after doing what can be done: out of the bard's audience at once; anyone else is left to it for up
    to HELD_PATIENCE_SECONDS, without the "feet caught on something" line and without recovery moves. After
    that, or when another mod's override sits on top of ours (SoftStuckRecovery clears those), false: the
    stuck handling takes over. It also takes over at once when no override is on them at all: then nobody
    holds them, our package is simply missing.}
    If npc == None || !npc.Is3DLoaded()
        Return false
    EndIf
    Package running = npc.GetCurrentPackage()
    If running == None || running == TravelPackage_Walk || running == TravelPackage_Jog || running == TravelPackage_Run         || running == TravelPackage_Stalk || running == SandboxPackage || running == SandboxNearPlayerPackage
        StorageUtil.UnsetFloatValue(npc, "Intel_HeldSince")
        Return false
    EndIf
    ; A few times per task at most. If the game takes them straight back every time, repeating it every
    ; three seconds for as long as the task lasts helps nobody: the ordinary patience below applies instead.
    Int releases = StorageUtil.GetIntValue(npc, "Intel_BardReleases")
    If releases < BARD_RELEASE_TRIES
        Int held = ReleaseFromBardHold(npc)
        If held > 0
            StorageUtil.SetIntValue(npc, "Intel_BardReleases", releases + 1)
            If held == 2
                DebugMsg(npc.GetDisplayName() + " was performing as the bard -> the song is ended, the task goes on")
            Else
                DebugMsg(npc.GetDisplayName() + " was taken into the bard's audience -> released, the task goes on")
            EndIf
            npc.EvaluatePackage()
            IntelEngine.ResetStuckSlot(slot, npc)
            Return true
        EndIf
    EndIf
    ; Exactly one override, ours, with something else running: a scene or a quest's alias package holds them.
    ; More than one: another mod's override sits on top (SoftStuckRecovery clears those). None at all: our
    ; package is gone and nobody holds them; that used to count as "held" for two minutes before the stuck
    ; handling put the package back (found by Gerkinfeltser in review).
    If ActorUtil.CountPackageOverride(npc) != 1
        StorageUtil.UnsetFloatValue(npc, "Intel_HeldSince")
        Return false
    EndIf
    Float now = Utility.GetCurrentRealTime()
    Float since = StorageUtil.GetFloatValue(npc, "Intel_HeldSince", 0.0)
    If since <= 0.0 || since > now
        StorageUtil.SetFloatValue(npc, "Intel_HeldSince", now)
        DebugMsg(npc.GetDisplayName() + " is kept by a package that is not ours (a scene or a quest) -> waiting, not stuck")
        since = now
    EndIf
    If now - since > HELD_PATIENCE_SECONDS
        Return false
    EndIf
    IntelEngine.ResetStuckSlot(slot, npc)
    Return true
EndFunction

Bool Function GoesThroughDoor(Actor npc)
    {Somebody on an errand who has used a load door and still stands before it (the player at their back, the game slow
    with the rest of their way) goes through it now, which is what everybody in the room expects to see; true when they
    did. A lead out of an inn was called off after a minute at its door, 2 of 8 with the player close behind (a test
    game, 2026-12-23).}
    ObjectReference beyond = IntelEngine_Speech.DoorTheyUse(npc)
    If beyond == None
        Return false
    EndIf
    DebugMsg(npc.GetDisplayName() + " has used the door and still stands before it: through it now")
    SetAtDoor(npc, beyond)
    Return true
EndFunction

Bool Function StepsOntoGround(Actor npc)
    {Somebody of ours who stands where nobody can walk is put on the nearest spot where people can; true when they were.
    When the player comes out of a door right behind them, the game sets them down beside the ground, and from there no way
    of theirs leads anywhere: a guide stood against the inn's wall for half a minute (a test game, 2026-12-23).}
    Float[] away = IntelEngine_Speech.StepToGround(npc)
    If away.Length < 3
        Return false
    EndIf
    DebugMsg(npc.GetDisplayName() + " stands where nobody can walk: back onto the ground")
    npc.MoveTo(npc, away[0], away[1], away[2])
    Return true
EndFunction

Function SoftStuckRecovery(Actor npc, Int slot, ObjectReference dest)
    {Soft stuck recovery: random displacement + re-apply travel package.
    Shared by Travel and NPCTasks stuck handlers.
    While the player is looking at the NPC there is no displacement (it showed as a hop of a pace or two with
    a drop from knee height); the package is taken off and put back instead, which makes the AI plan a new path.}
    ; Standing still to talk is not being stuck (SkyrimNet conversations do not set a dialogue target).
    If IntelEngine.IsActorTalking(npc)
        IntelEngine.ResetStuckSlot(slot, npc)
        Return
    EndIf
    Package travelPkg = TravelPackageOn(npc, GetTravelPackage(SlotSpeeds[slot]))
    ; Not moving because a package from elsewhere is running on top of ours (told to follow or to stay by
    ; another mod in the middle of the trip). Nudging does nothing against that: the NPC stood there until
    ; the time limit. The other overrides are taken off, as they are when a task starts, and ours is put back.
    Package running = npc.GetCurrentPackage()
    If travelPkg && running != None && running != travelPkg && ActorUtil.CountPackageOverride(npc) > 1 \
        && !IsHeldByTalk(npc) && !npc.IsInCombat()
        If running != TravelPackage_Walk && running != TravelPackage_Jog && running != TravelPackage_Run \
            && running != TravelPackage_Stalk && running != SandboxPackage && running != SandboxNearPlayerPackage
            DebugMsg(npc.GetDisplayName() + " is held by a package that is not ours -> other overrides cleared, travel package put back")
            ActorUtil.ClearPackageOverride(npc)
            ActorUtil.AddPackageOverride(npc, travelPkg, PRIORITY_TRAVEL, 1)
            npc.EvaluatePackage()
            Return
        EndIf
    EndIf
    ; (In sight only when a new start has not helped: a step or two are better than standing there for good.)
    Bool seen = PlayerCanSee(npc)
    Bool grounded = (!seen || IntelEngine.GetStuckRecoveryAttempts(slot) != 1) && StepsOntoGround(npc)
    If seen && !grounded
        If travelPkg
            LetGoOfPace(npc, travelPkg)
            If slot >= 0 && !SlotHolds(slot, npc)
                Return            ; cancelled or replaced meanwhile: nothing of ours to put back
            EndIf
            ActorUtil.AddPackageOverride(npc, travelPkg, PRIORITY_TRAVEL, 1)
        EndIf
        npc.EvaluatePackage()
        Return
    EndIf
    If !grounded
        Float nudge = 100.0
        If !npc.Is3DLoaded()
            nudge = 200.0
        EndIf
        npc.MoveTo(npc, Utility.RandomFloat(-nudge, nudge), Utility.RandomFloat(-nudge, nudge), 50.0, false)
    EndIf
    If slot >= 0 && !SlotHolds(slot, npc)
        Return                    ; cancelled or replaced while the move was made: nothing of ours to put back
    EndIf

    If travelPkg
        ActorUtil.AddPackageOverride(npc, travelPkg, PRIORITY_TRAVEL, 1)
    EndIf
    npc.EvaluatePackage()

    If dest != None
        npc.EvaluatePackage()
    EndIf
EndFunction

Function RemoveAllPackages(Actor akActor, Bool evaluate = true)
    ; Clear ALL package overrides from any source (IntelEngine, SkyrimNet, etc.)
    ; WARNING: This strips packages from ALL mods. Only use on task agents that
    ; IntelEngine fully owns. For targets (fetched/escorted NPCs), use
    ; RemoveIntelPackages() instead to preserve SkyrimNet packages.
    ; Pass evaluate=false when adding a new package immediately after (prevents brief base-AI gap)
    ActorUtil.ClearPackageOverride(akActor)
    If evaluate
        akActor.EvaluatePackage()
    EndIf
EndFunction

Function RemoveIntelPackages(Actor akActor, Bool evaluate = true)
    {Remove only IntelEngine package overrides, preserving packages from other
    mods (SkyrimNet FollowPlayer, SeverAction, etc.). Use this for target NPCs
    that IntelEngine doesn't fully own via a task slot.
    Pass evaluate=false when adding a new package immediately after.}
    ActorUtil.RemovePackageOverride(akActor, TravelPackage_Walk)
    ActorUtil.RemovePackageOverride(akActor, TravelPackage_Jog)
    ActorUtil.RemovePackageOverride(akActor, TravelPackage_Run)
    If TravelPackage_Stalk
        ActorUtil.RemovePackageOverride(akActor, TravelPackage_Stalk)
    EndIf
    If SandboxPackage
        ActorUtil.RemovePackageOverride(akActor, SandboxPackage)
    EndIf
    If SandboxNearPlayerPackage
        ActorUtil.RemovePackageOverride(akActor, SandboxNearPlayerPackage)
    EndIf
    If evaluate
        akActor.EvaluatePackage()
    EndIf
EndFunction

Function ClearLinkedRefs(Actor akActor)
    If IntelEngine_TravelTarget
        PO3_SKSEFunctions.SetLinkedRef(akActor, None, IntelEngine_TravelTarget)
    EndIf
    If IntelEngine_EscortTarget
        PO3_SKSEFunctions.SetLinkedRef(akActor, None, IntelEngine_EscortTarget)
    EndIf
    If IntelEngine_AgentLink
        PO3_SKSEFunctions.SetLinkedRef(akActor, None, IntelEngine_AgentLink)
    EndIf
    If IntelEngine_WaitLocation
        PO3_SKSEFunctions.SetLinkedRef(akActor, None, IntelEngine_WaitLocation)
    EndIf
EndFunction

Bool Function TeleportBehindPlayer(Actor npc, Float distance = 2000.0)
    {Teleport an NPC behind the player's camera so they don't pop into view (IntelEngine.GetOffsetBehind goes by
    where the camera is, not by where the body faces: Approach::BehindTheView). False: they were not moved, the player
    would have seen them appear (SetDownBehind).
    Used by stuck recovery fallbacks in Travel and NPCTasks.
    Distance can be reduced on retry if the NPC lands behind a wall.}
    Actor player = Game.GetPlayer()
    ; Indoors, "a good way behind the player" is on the far side of a wall or outside the building's shell:
    ; the NPC dropped through the void or stood sealed in, with the task still running. Anything farther
    ; than a few steps puts them at a door of the cell instead, as if they had just come in.
    If distance > 500.0 && player.IsInInterior()
        ObjectReference wayIn = WayIntoPlayerCell()
        If wayIn != None
            SetAtDoor(npc, wayIn)
            DebugMsg(npc.GetDisplayName() + " placed at a door of the player's cell (indoors, instead of " + distance + " units behind)")
            Return true
        EndIf
        distance = 300.0
    EndIf
    If !SetDownBehind(npc, player, distance)
        DebugMsg(npc.GetDisplayName() + " is not moved: the player would see them appear, or there is no ground to walk on")
        Return false
    EndIf
    DebugMsg(npc.GetDisplayName() + " teleported behind player at " + distance + " units")
    Return true
EndFunction

Bool Function SetDownBehind(Actor npc, ObjectReference target, Float distance)
    {4.3. Somebody on their way to the target is moved out of sight: onto ground one can walk on, about so far behind the
    target (behind what the player looks at when it is the player; a distance below zero: ahead of it). They were put
    there at the target's own height. On a slope that is in the air or inside the hill: set down 3500 units off above the
    White River, somebody was dead three seconds later (a test game, 2026-12-23).
    Never where the player sees them appear, whoever they are going to and however far off that is. False: every such spot
    is in the player's view, or nobody can walk about there at all, and nobody was moved. They go on from where they are,
    and whoever asked tries again later.}
    Float[] spot = IntelEngine_Speech.GroundBehind(npc, target, distance)
    If spot.Length >= 3
        npc.MoveTo(target, spot[0], spot[1], spot[2], false)
        Return true
    ElseIf spot.Length > 0
        Return false
    EndIf
    ; No ground is known there. Beside a target who is there to be seen (on a rock, a ledge, a roof) nobody can walk up to
    ; them: whoever was put close behind them all the same had come out of nowhere, and counted as arrived (a test game,
    ; 2026-12-23). They stay on their way. Where nothing is loaded nothing falls and nobody sees it: as it was.
    If target.Is3DLoaded()
        Return false
    EndIf
    Float[] offset = IntelEngine.GetOffsetBehind(target, distance)
    npc.MoveTo(target, offset[0], offset[1], 0.0, false)
    Return true
EndFunction

Function SetAtDoor(Actor npc, ObjectReference wayIn)
    {At a door of an interior as if they had just come in through it: on the spot where the door sets down those who
    come through. The door itself can stand in the wall, beyond the floor, and whoever was put on it dropped through
    the world (Commander Caius on Breezehome's front door, 2026-12-03).}
    npc.MoveTo(wayIn, IntelEngine.DoorLandingOffset(wayIn, 0), IntelEngine.DoorLandingOffset(wayIn, 1), IntelEngine.DoorLandingOffset(wayIn, 2))
EndFunction

Function SetBesideDoor(Actor npc, ObjectReference doorway, ObjectReference goal, Bool again)
    {At that door for whoever waits there until the player comes after them: a few steps aside (IntelEngine_Speech.
    WaitingSpot), on the side their own way leads to (goal; None: none). On the spot itself the player came out inside the
    guide, who was left in the corner behind them and found no way past (a test game, 2026-12-23).
    again: also when they stand there already.}
    Float[] spot = IntelEngine_Speech.WaitingSpot(npc, doorway, goal, again)
    If spot.Length >= 3
        npc.MoveTo(doorway, spot[0], spot[1], spot[2])
    EndIf
EndFunction

Bool Function BackInTheRoom(Actor npc, ObjectReference doorway)
    {4.3. Whoever waits in a room and is not there any more (out of sight the game can send anybody off to their own day) is put
    back at its door: a few steps aside while the player is elsewhere. With the player in that very room nobody comes out of
    nothing: they stand where the player does not see them appear, at the door too only while the player looks elsewhere (it
    was said that they are there: this is no arrival one is meant to see). False: it is in the player's view, or no door one
    comes in by. Nobody was moved, and the next look asks again.}
    If !IntelEngine_Speech.InRoomOf(Game.GetPlayer(), doorway)
        SetBesideDoor(npc, doorway, None, true)
        Return true
    ElseIf SetDownNear(npc, doorway) == 1
        Return true
    ElseIf (IntelEngine.DoorLandingOffset(doorway, 0) == 0.0 && IntelEngine.DoorLandingOffset(doorway, 1) == 0.0 && IntelEngine.DoorLandingOffset(doorway, 2) == 0.0) || \
            IntelEngine_Speech.SeenAtDoor(doorway)
        Return false
    EndIf
    SetAtDoor(npc, doorway)
    Return true
EndFunction

ObjectReference Function WayIntoPlayerCell()
    {A door of the interior the player is in, to make an NPC appear as if they had walked in: the door to
    the outside if there is one, else any door.}
    ObjectReference[] doors = IntelEngine.GetCellDoors(Game.GetPlayer())
    ObjectReference wayIn = None
    Int d = 0
    While d < doors.Length
        If doors[d] != None && (wayIn == None || IntelEngine.IsDoorExterior(doors[d]))
            wayIn = doors[d]
        EndIf
        d += 1
    EndWhile
    Return wayIn
EndFunction


; =============================================================================
; DEPARTURE DETECTION
;
; Delegates position tracking and tick counting to the C++ DepartureDetector
; singleton. Only the Papyrus engine responses (EvaluatePackage, PathTo)
; remain here. Eliminates 5-8 StorageUtil reads/writes per check cycle.
;
; Returns: 0=too_early, 1=departed, 2=soft_recovery_done, 3=escalate
; =============================================================================

Int Function CheckDepartureProgress(Int slot, Actor agent, Float threshold)
    {Check if an NPC has departed from their starting position.
    Position tracking and tick counting done in C++ DepartureDetector.
    Returns: 0=too early, 1=departed, 2=soft recovery applied, 3=escalate.}
    Int status = IntelEngine.CheckDepartureStatus(agent, slot, threshold)

    If status == 2
        ; Soft recovery — nudge AI packages to get NPC moving
        DebugMsg(agent.GetDisplayName() + " hasn't departed - nudging package evaluation")
        agent.EvaluatePackage()

        ; No PathToReference here any more: it is a forced run at full speed whatever the task's pace, it
        ; held this monitoring pass (and every other slot in it) until the NPC got there, and it kept the NPC
        ; running after the task had been called off.
    EndIf

    Return status
EndFunction

; =============================================================================
; TASK RECOVERY (on game load)
; =============================================================================

Function RecoverActiveTasks()
    DebugMsg("Recovering active tasks...")

    Int i = 0
    While i < MAX_SLOTS
        ReferenceAlias slotAlias = GetAgentAlias(i)
        If slotAlias
            Actor agent = slotAlias.GetActorReference()
            If agent && !agent.IsDead()
                ; Recover state from StorageUtil
                String taskType = StorageUtil.GetStringValue(agent, "Intel_TaskType")
                If taskType != ""
                    Int savedState = StorageUtil.GetIntValue(agent, "Intel_State")
                    String target = StorageUtil.GetStringValue(agent, "Intel_Target")
                    Int speed = StorageUtil.GetIntValue(agent, "Intel_Speed")

                    SlotStates[i] = savedState
                    SlotTaskTypes[i] = taskType
                    SlotTargetNames[i] = target
                    SlotSpeeds[i] = speed

                    ; Recover deadline — if persisted value exists, use it.
                    ; If not (old save), set a fallback deadline of MAX_TASK_HOURS from now.
                    Float savedDeadline = StorageUtil.GetFloatValue(agent, "Intel_Deadline")
                    If savedDeadline > 0.0
                        SlotDeadlines[i] = savedDeadline
                    Else
                        ; No saved deadline — set a fresh one so the task can't stall forever
                        SlotDeadlines[i] = Utility.GetCurrentGameTime() + (6.0 / 24.0)
                        DebugMsg("No saved deadline for slot " + i + " - set fallback 6h from now")
                    EndIf

                    ; Re-init off-screen tracker from persisted arrival estimate
                    Float offscreenArrival = StorageUtil.GetFloatValue(agent, "Intel_OffscreenArrival", 0.0)
                    If offscreenArrival > 0.0
                        IntelEngine.InitOffScreenTravel(i, offscreenArrival, agent)
                    EndIf

                    DebugMsg("Recovered task in slot " + i + ": " + taskType + " → " + target)
                Else
                    ; No task data, clear slot
                    ClearSlot(i)
                EndIf
            Else
                ; Empty or dead, clear slot
                ClearSlot(i)
            EndIf
        EndIf
        i += 1
    EndWhile

    ; Re-sync C++ SlotTracker from recovered arrays (save-safe)
    ; On game load, C++ SlotTracker is empty (cleared in kPostLoadGame).
    ; This pushes ALL recovered slot state in a single native call so
    ; SkyrimNet decorators and eligibility tags reflect the loaded state.
    SyncSlotTrackerFromArrays()
EndFunction

Function SyncSlotTrackerFromArrays()
    {Push current Papyrus slot state to C++ SlotTracker per-slot.
    Called after RecoverActiveTasks (legacy StorageUtil path) to re-sync on game load.}
    Int i = 0
    While i < MAX_SLOTS
        If SlotStates[i] != 0
            ReferenceAlias slotAlias = GetAgentAlias(i)
            If slotAlias
                Actor agent = slotAlias.GetActorReference()
                If agent
                    IntelEngine.UpdateSlotState(i, agent, SlotStates[i], SlotTaskTypes[i], SlotTargetNames[i], StorageUtil.GetStringValue(agent, "Intel_TaskOrigin"), StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0), StorageUtil.GetStringValue(agent, "Intel_TaskReason"))
                    IntelEngine.SetSlotSpeed(i, SlotSpeeds[i])
                    IntelEngine.SetSlotDeadline(i, SlotDeadlines[i])
                EndIf
            EndIf
        Else
            IntelEngine.ClearSlotState(i)
        EndIf
        i += 1
    EndWhile
    DebugMsg("C++ SlotTracker synced from Papyrus arrays")
EndFunction

Function SyncTaskMetadataToSlotTracker()
    Int i = 0
    While i < MAX_SLOTS
        If SlotStates[i] != 0
            ReferenceAlias slotAlias = GetAgentAlias(i)
            If slotAlias
                Actor agent = slotAlias.GetActorReference()
                If agent
                    ; What somebody was sent for is written down with them as well, always together with the slot. Before 4.3
                    ; two people sent off in the same moment could share a slot (SlotIsClaimed): one of them in it, with the
                    ; other's errand. The one who is in it goes on with their own.
                    String kind = StorageUtil.GetStringValue(agent, "Intel_TaskType")
                    String target = StorageUtil.GetStringValue(agent, "Intel_Target")
                    If kind != "" && StorageUtil.GetIntValue(agent, "Intel_Slot", -1) == i && (kind != SlotTaskTypes[i] || target != SlotTargetNames[i])
                        DebugMsg("Slot " + i + " held " + SlotTaskTypes[i] + " (" + SlotTargetNames[i] + "), but " + agent.GetDisplayName() + " is on " + kind + " (" + target + ") -> theirs")
                        SlotTaskTypes[i] = kind
                        SlotTargetNames[i] = target
                    EndIf
                    IntelEngine.UpdateSlotState(i, agent, SlotStates[i], SlotTaskTypes[i], SlotTargetNames[i], StorageUtil.GetStringValue(agent, "Intel_TaskOrigin"), StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0), StorageUtil.GetStringValue(agent, "Intel_TaskReason"))
                EndIf
            EndIf
        EndIf
        i += 1
    EndWhile
EndFunction

; NOTE: No OnUpdate here. IntelEngine_Travel and IntelEngine_NPCTasks each
; run their own update loops and handle their own slot monitoring. Core
; only provides shared slot/package infrastructure.

; =============================================================================
; PACKAGE HELPERS
; =============================================================================

Package Function GetTravelPackage(Int speed)
    If speed == 2 && TravelPackage_Run
        Return TravelPackage_Run
    ElseIf speed == 1 && TravelPackage_Jog
        Return TravelPackage_Jog
    ElseIf TravelPackage_Walk
        Return TravelPackage_Walk
    EndIf
    Return TravelPackage_Walk
EndFunction

; =============================================================================
; NARRATION HELPERS
; =============================================================================

Function RegisterStoryEventSchemas()
    String fields = "[{\"name\":\"line\",\"type\":0,\"required\":true,\"description\":\"Event content\"}]"
    String templates = "{\"recent_events\":\"*{{ line }}* ({{ time_desc }})\",\"raw\":\"*{{ line }}*\",\"compact\":\"*{{ line }}*\",\"verbose\":\"*{{ line }}*\"}"
    SkyrimNetApi.RegisterEventSchema("intel_social", "Intel Social", \
        "Executed NPC social interactions and gossip exchanges", fields, templates, false, 120000, true, false)
    SkyrimNetApi.RegisterEventSchema("intel_story", "Intel Story", \
        "Executed story, seek, and informant outcomes", fields, templates, false, 120000, true, false)
EndFunction

Function SendStoryEvent(String eventType, Actor akOriginator, Actor akTarget, String eventLine)
    If eventLine == ""
        Return
    EndIf
    ; RegisterEvent puts the exchange in shared conversation history even when
    ; originator and target are specified. Off-screen social scenes already have
    ; participant memories, the gossip trail and a World entry. Only publish a
    ; scene within SkyrimNet's current hearing range in the same room or world.
    If eventType == "intel_social"
        If akOriginator == None || akTarget == None || StoryEngine == None
            Return
        EndIf
        Actor listener = Game.GetPlayer()
        Cell here = listener.GetParentCell()
        If here == None
            Return
        EndIf
        If akOriginator.GetParentCell() != here || akTarget.GetParentCell() != here
            ; An outdoor grid line can run right through a conversation. Two
            ; interiors both report None for worldspace and never qualify here.
            WorldSpace outside = listener.GetWorldSpace()
            If outside == None || akOriginator.GetWorldSpace() != outside || akTarget.GetWorldSpace() != outside
                Return
            EndIf
        EndIf
        If !StoryEngine.InNarrationRange(akOriginator) || !StoryEngine.InNarrationRange(akTarget)
            Return
        EndIf
    EndIf
    SkyrimNetApi.RegisterEvent(eventType, "{\"line\":\"" + EscapeJson(eventLine) + "\"}", akOriginator, akTarget)
EndFunction

Function SendTaskNarration(Actor akActor, String msgText, Actor akTarget = None)
    ; Use SkyrimNet native DirectNarration instead of ModEvent
    ; This ensures proper integration with SkyrimNet's dialogue system
    SkyrimNetApi.DirectNarration(IntelEngine_Speech.NamedNarration(akActor, msgText, akTarget), akActor, akTarget)
EndFunction

Function SendNarrationApart(Actor akActor, String msgText, Actor akTarget, String aside)
    {4.3: a narration for the two alone (a matter of the heart). Everybody in earshot has a common narration in their history as a
    fact; this one is kept by the one who speaks and the one spoken to. A SkyrimNet that cannot keep an event to a few people is
    given the aside instead, which names no subject: what it is about stands in the speaker's own prompt either way.}
    If akActor == None || akTarget == None
        Return
    EndIf
    If !IntelEngine_Speech.MessageSaid(akActor, akTarget, IntelEngine_Speech.NamedNarration(akActor, msgText, akTarget))
        SendTaskNarration(akActor, aside, akTarget)
    EndIf
EndFunction

ObjectReference Function ResolveTravelTarget(Actor akNPC, String destination)
    {4.0: a destination as a travel target. A place named in SkyrimNet (the player's /mark and Places page, a pack's,
    another mod's travel markers such as SeverActions') comes first: the NPC's own marker goes there and the trip is
    to it. Otherwise the native resolver (named locations, rooms, homes, directions).}
    ObjectReference anchor = IntelEngine.ResolveSkyrimNetPlace(akNPC, destination)
    If anchor != None
        ObjectReference marker = PlaceMarkerOf(akNPC)
        If marker != None
            marker.MoveTo(anchor, IntelEngine.SkyrimNetPlaceOffset(akNPC, 0), IntelEngine.SkyrimNetPlaceOffset(akNPC, 1), \
                IntelEngine.SkyrimNetPlaceOffset(akNPC, 2), false)
            DebugMsg(akNPC.GetDisplayName() + ": '" + destination + "' is a place named in SkyrimNet")
            Return marker
        EndIf
    EndIf
    Return TravelStandIn(akNPC, IntelEngine.ResolveAnyDestination(akNPC, destination))
EndFunction

ObjectReference Function TravelStandIn(Actor akNPC, ObjectReference dest)
    {What a travel package may be linked to. A door, a person, or a marker of the mod's own, as it is. Anything else
    (a chair, a bed, a table, a stove: a reference of its cell, which the game unloads and frees when the player has
    gone, while the NPC is still on the way and linked to it) is stood in for by the NPC's own persistent marker, set
    down on it. Linked to a chair upstairs in the Bannered Mare, Hulda crashed the game in its own travel code once the
    player had left the inn (2026-12-05, the test profile: an access violation reading the freed chair).}
    If dest == None || akNPC == None || (dest as Actor) != None || (dest.GetBaseObject() as Door) != None
        Return dest
    EndIf
    ObjectReference own = StorageUtil.GetFormValue(akNPC, "Intel_TravelStandIn") as ObjectReference
    If dest == own || dest == StorageUtil.GetFormValue(akNPC, "Intel_PlaceMarker") as ObjectReference
        Return dest
    EndIf
    If own == None || own.IsDeleted()
        Form xmarker = Game.GetFormFromFile(0x0000003B, "Skyrim.esm")
        If xmarker == None
            Return dest
        EndIf
        own = Game.GetPlayer().PlaceAtMe(xmarker, 1, true, false)
        If own == None
            Return dest
        EndIf
        StorageUtil.SetFormValue(akNPC, "Intel_TravelStandIn", own)
    EndIf
    own.MoveTo(dest)
    Return own
EndFunction

ObjectReference Function PlaceMarkerOf(Actor akNPC)
    {The NPC's own marker for trips to SkyrimNet places: one persistent XMarker each, made the first time.}
    ObjectReference marker = StorageUtil.GetFormValue(akNPC, "Intel_PlaceMarker") as ObjectReference
    If marker == None || marker.IsDeleted()
        Form xmarker = Game.GetFormFromFile(0x0000003B, "Skyrim.esm")
        If xmarker == None
            Return None
        EndIf
        marker = Game.GetPlayer().PlaceAtMe(xmarker, 1, true, false)
        StorageUtil.SetFormValue(akNPC, "Intel_PlaceMarker", marker)
    EndIf
    Return marker
EndFunction

Function SendPersistentMemory(Actor akOriginator, Actor akTarget, String msgText)
    ; Registers a persistent event in SkyrimNet's event system.
    ; Writes to both in-memory cache (NPC dialogue prompts) and event DB
    ; (queryable by GetRecentEventsForActor, visible to Story DM).
    SkyrimNetApi.RegisterPersistentEvent(msgText, akOriginator, akTarget)
    ; SkyrimNet keeps an event only when its originator is near the player (within twice its interaction distance;
    ; its log says "beyond 2* the interaction distance. Skipping event." and it still reports success). What
    ; happened between two people out of the player's sight was remembered by neither of them: a message carried
    ; to somebody while the player was in another town (the user, 2026-12-14: "Amira didn't deliver the message to
    ; Jinx"). Out of the player's sight it goes into the memories of the two it happened between.
    If OutOfThePlayersHearing(akOriginator)
        IntelEngine_Speech.RememberApart(akOriginator, msgText)
        If akTarget != None && akTarget != akOriginator && akTarget != Game.GetPlayer()
            IntelEngine_Speech.RememberApart(akTarget, msgText)
        EndIf
    EndIf
EndFunction

Bool Function OutOfThePlayersHearing(Actor who)
    {Farther from the player than SkyrimNet keeps an event for: not loaded, in another space, or more than 3200
    units off (twice the interaction distance SkyrimNet comes with, 1600).}
    Actor player = Game.GetPlayer()
    If who == None || who == player
        Return false
    EndIf
    If !who.Is3DLoaded() || !player.Is3DLoaded()
        Return true
    EndIf
    Float away = who.GetDistance(player)
    If away <= 0.0
        Return who.GetParentCell() != player.GetParentCell()
    EndIf
    Return away > 3200.0
EndFunction

Function SendTransientEvent(Actor akOriginator, Actor akTarget, String msgText)
    ; Registers a historical event — NPC remembers for upcoming conversations
    ; but it does NOT persist in their prompt context permanently.
    ; Use for task outcomes, delivery confirmations, etc. that should fade over time.
    SkyrimNetApi.RegisterEvent("intel_task_event", msgText, akOriginator, akTarget)
EndFunction

; =============================================================================
; FACT INJECTION API
; Injects narrative facts into NPC bios via StorageUtil.
; Facts appear in the character bio submodule (0497_intel_facts.prompt)
; and expire after a configurable number of game days.
; =============================================================================

Function InjectFact(Actor akNPC, String factText)
    {Inject a narrative fact into an NPC's bio context. Pure FIFO: oldest
    facts are evicted when the cap is reached, no time-based expiry.
    factText: Past-tense verb phrase WITHOUT subject prefix,
    e.g., "got into a brawl with Uthgerd near the market"}
    If akNPC == None || factText == ""
        Return
    EndIf

    Float currentTime = Utility.GetCurrentGameTime()

    ; Cap at 10 facts per NPC — remove oldest if full (FIFO)
    Int count = StorageUtil.StringListCount(akNPC, "Intel_Facts")
    While count >= 10
        StorageUtil.StringListRemoveAt(akNPC, "Intel_Facts", 0)
        StorageUtil.FloatListRemoveAt(akNPC, "Intel_FactTimes", 0)
        count -= 1
    EndWhile

    StorageUtil.StringListAdd(akNPC, "Intel_Facts", factText)
    StorageUtil.FloatListAdd(akNPC, "Intel_FactTimes", currentTime)

    ; Pre-render facts section for immediate template visibility.
    ; papyrus_util("GetStringList") can't see newly created lists during current session,
    ; but papyrus_util("GetStringValue") can see SetStringValue immediately.
    String[] factsArr = StorageUtil.StringListToArray(akNPC, "Intel_Facts")
    Float[] timesArr = StorageUtil.FloatListToArray(akNPC, "Intel_FactTimes")
    String rendered = IntelEngine.RenderFactsSection(factsArr, timesArr, currentTime)
    ; The day this sheet's ages are right for: "just now" stood on it for good, and somebody turned away at the door a month
    ; ago spoke of it as of today. The prompt (0800) lets the words grow with the sheet. Before the text: whoever reads in
    ; between must not take the new sheet for an old one.
    StorageUtil.SetFloatValue(akNPC, "Intel_FactsRenderedAt", currentTime)
    StorageUtil.SetStringValue(akNPC, "Intel_FactsRendered", IntelEngine.EncodeRenderedCache(rendered))

    ; Track NPC in global fact registry for Maintenance sweep
    Actor player = Game.GetPlayer()
    Int formId = akNPC.GetFormID()
    If StorageUtil.IntListFind(player, "Intel_FactNPCs", formId) < 0
        StorageUtil.IntListAdd(player, "Intel_FactNPCs", formId)
    EndIf

    DebugMsg("Fact injected into " + akNPC.GetDisplayName() + ": " + factText)
EndFunction

; =============================================================================
; GOSSIP INJECTION API
; NPCs share rumors with each other. Both parties track what was shared.
; Gossip renders in its own bio section (0195_intel_gossip.prompt), separate from facts.
; =============================================================================

Function RefreshGossip(Actor who)
    StorageUtil.SetStringValue(who, "Intel_GossipRendered", IntelEngine_API.RenderGossip(StorageUtil.StringListToArray(who, "Intel_GossipHeard"), StorageUtil.StringListToArray(who, "Intel_GossipHeardFrom"), StorageUtil.StringListToArray(who, "Intel_GossipTold"), StorageUtil.StringListToArray(who, "Intel_GossipToldTo")))
EndFunction

Bool Function ReviseGossip(Actor who, String listKey, String previous, String correction)
    Int i = StorageUtil.StringListCount(who, listKey)
    Bool changed = false
    While i > 0 && i <= 5
        i -= 1
        If StorageUtil.StringListGet(who, listKey, i) == previous
            StorageUtil.StringListSet(who, listKey, i, "The original account was withdrawn. The correction was: " + correction)
            changed = true
        EndIf
    EndWhile
    Return changed
EndFunction

Event OnGossipCorrected(String eventName, String strArg, Float numArg, Form sender)
    Actor listener = sender as Actor
    If !listener || listener.IsDead()
        Return
    EndIf
    String previous = IntelEngine.StoryResponseGetField(strArg, "previous")
    String correction = IntelEngine.StoryResponseGetField(strArg, "correction")
    If previous == "" || correction == ""
        Return
    EndIf
    Bool heard = ReviseGossip(listener, "Intel_GossipHeard", previous, correction)
    Bool told = ReviseGossip(listener, "Intel_GossipTold", previous, correction)
    If heard || told
        RefreshGossip(listener)
    EndIf
EndEvent

Bool Function InjectGossip(Actor akGiver, Actor akReceiver, String gossipText, Bool abRemember = true)
    {Inject a gossip rumor between two NPCs.
    gossipText: Past-tense verb phrase, e.g., "heard that the Jarl is raising taxes"
    Both NPCs track who told/received the gossip (5-entry rolling cap).
    Renders in "Rumors I've Heard" bio section, separate from personal facts.
    abRemember: also kept as a SkyrimNet memory of each (the telling the story director made; not the hops after it).
    False when it was not told.}
    If akGiver == None || akReceiver == None || gossipText == ""
        Return false
    EndIf
    ; The dead neither tell nor hear ("three long-dead followers" kept turning up in gossip).
    If akGiver.IsDead() || akReceiver.IsDead()
        Return false
    EndIf
    ; Nobody is told what goes round about themselves (C9: Aurvandil was told the rumor of his own sale, Faustus,
    ; 2026-12-08).
    If IntelEngine_Speech.NamedIn(akReceiver, gossipText)
        DebugMsg("Gossip: " + akReceiver.GetDisplayName() + " is not told what goes round about them: " + gossipText)
        Return false
    EndIf
    ; Includes later hops. Check the immediate pair again at delivery.
    If IntelEngine_Speech.GossipRepeat(akGiver, akReceiver, gossipText)
        Return false
    EndIf

    Float currentTime = Utility.GetCurrentGameTime()
    String giverName = akGiver.GetDisplayName()
    String receiverName = akReceiver.GetDisplayName()

    ; --- Receiver side: what I've been told ---
    Int heardCount = StorageUtil.StringListCount(akReceiver, "Intel_GossipHeard")
    While heardCount >= 5
        StorageUtil.StringListRemoveAt(akReceiver, "Intel_GossipHeard", 0)
        StorageUtil.StringListRemoveAt(akReceiver, "Intel_GossipHeardFrom", 0)
        StorageUtil.FloatListRemoveAt(akReceiver, "Intel_GossipHeardTimes", 0)
        heardCount -= 1
    EndWhile
    StorageUtil.StringListAdd(akReceiver, "Intel_GossipHeard", gossipText)
    StorageUtil.StringListAdd(akReceiver, "Intel_GossipHeardFrom", giverName)
    StorageUtil.FloatListAdd(akReceiver, "Intel_GossipHeardTimes", currentTime)

    ; --- Giver side: what I've told others ---
    Int toldCount = StorageUtil.StringListCount(akGiver, "Intel_GossipTold")
    While toldCount >= 5
        StorageUtil.StringListRemoveAt(akGiver, "Intel_GossipTold", 0)
        StorageUtil.StringListRemoveAt(akGiver, "Intel_GossipToldTo", 0)
        StorageUtil.FloatListRemoveAt(akGiver, "Intel_GossipToldTimes", 0)
        toldCount -= 1
    EndWhile
    StorageUtil.StringListAdd(akGiver, "Intel_GossipTold", gossipText)
    StorageUtil.StringListAdd(akGiver, "Intel_GossipToldTo", receiverName)
    StorageUtil.FloatListAdd(akGiver, "Intel_GossipToldTimes", currentTime)

    RefreshGossip(akReceiver)
    RefreshGossip(akGiver)

    DebugMsg("Gossip: " + giverName + " told " + receiverName + ": " + gossipText)
    ; And a memory of each of them, of low weight: the list above keeps the last five, a memory stays and is recalled
    ; when it fits (within a daily limit, so a rumor running through a town does not fill everyone's memory).
    If abRemember
        ; Later hops are simulated off-screen, never a second audible scene.
        SendStoryEvent("intel_social", akGiver, akReceiver, giverName + " told " + receiverName + " a rumor: " + gossipText)
        String kept = giverName + " told " + receiverName + " what was going round: " + gossipText
        IntelEngine_Speech.RememberBetween(akGiver, akReceiver, kept, kept, true)
    EndIf
    Return true
EndFunction

Function CleanExpiredFacts(Actor akNPC)
    {Legacy cleanup: remove Intel_FactExpiry lists from old saves.
    Fact system is now pure FIFO with no time-based expiry.}
    If akNPC == None
        Return
    EndIf
    ; Remove legacy expiry list if present (one-time migration)
    StorageUtil.FloatListClear(akNPC, "Intel_FactExpiry")

    ; 4.3: a sheet from before its day was kept (InjectFact) gets it here, from its newest fact. The prompt cannot look that
    ; up itself: SkyrimNet finds no list whose name has fewer than 16 letters, and without a day every line of the sheet reads
    ; "some time ago", an hour after it happened too.
    Int known = StorageUtil.FloatListCount(akNPC, "Intel_FactTimes")
    If known > 0
        Float newest = StorageUtil.FloatListGet(akNPC, "Intel_FactTimes", known - 1)
        If newest > StorageUtil.GetFloatValue(akNPC, "Intel_FactsRenderedAt", 0.0)
            StorageUtil.SetFloatValue(akNPC, "Intel_FactsRenderedAt", newest)
        EndIf
    EndIf

    ; If no facts remain, remove from global registry
    If StorageUtil.StringListCount(akNPC, "Intel_Facts") == 0
        Actor player = Game.GetPlayer()
        Int formId = akNPC.GetFormID()
        Int idx = StorageUtil.IntListFind(player, "Intel_FactNPCs", formId)
        If idx >= 0
            StorageUtil.IntListRemoveAt(player, "Intel_FactNPCs", idx)
        EndIf
    EndIf
EndFunction

Function CleanExpiredFactsGlobal()
    {Sweep all NPCs with facts and remove expired entries.
    Called from Maintenance() on every game load.}
    Actor player = Game.GetPlayer()
    Int count = StorageUtil.IntListCount(player, "Intel_FactNPCs")
    Int i = count - 1
    While i >= 0
        Int formId = StorageUtil.IntListGet(player, "Intel_FactNPCs", i)
        Actor npc = Game.GetFormEx(formId) as Actor
        If npc != None
            CleanExpiredFacts(npc)
        Else
            ; NPC no longer valid — remove from registry
            StorageUtil.IntListRemoveAt(player, "Intel_FactNPCs", i)
        EndIf
        i -= 1
    EndWhile
EndFunction

Function DebugLanguage(String aTime, String aPlace, String aWho, String aNotice)
    {Test hook (4.0): what the language layer (LanguageBridge in the DLL, the packs in
    Data/SKSE/Plugins/IntelEngine/languages) makes of a time, a word of place, a name and a notice. The answers go
    to the script log; the notice, when one is given, is shown as any notice is.}
    Float hour = IntelEngine.ParseTimeCondition(aTime)
    String place = IntelEngine.PlaceInEnglish(aPlace)
    Actor who = IntelEngine.FindNPCByName(aWho)
    String name = "nobody"
    If who != None
        name = who.GetDisplayName()
    EndIf
    Debug.Trace("IntelEngine: Language: time '" + aTime + "' -> " + hour + "; place '" + aPlace + "' -> '" + place + "', none: " + IntelEngine.IsNoneWord(aPlace) \
        + "; who '" + aWho + "' -> " + name + "; the player reads '" + IntelEngine.TextLanguage() + "'; notice '" + aNotice + "' -> '" + IntelEngine.L(aNotice) + "'")
    If aNotice != ""
        NotifyPlayer(aNotice)
    EndIf
EndFunction

Function DebugStoryModel(String what)
    {Test hook: the model the stories are written by as if it gave no answer ("silent"), broke off ("cut") or answered again
    ("answer"); "again" lets what is said once come once more. IntelEngine.log says how things stand (ReasonBridge.cpp).}
    IntelEngine_Speech.DebugStoryModel(what)
EndFunction

Function NotifyPlayer(String msgText)
    Debug.Notification(IntelEngine.L(msgText))   ; in the game's language where its pack has the sentence
    Debug.Trace("IntelEngine: " + msgText)
EndFunction


; =============================================================================
; MCM SETTINGS (StorageUtil-backed, survives ESP redeployment)
; =============================================================================

; StorageUtil keys for MCM settings (on player actor)
; Fallback to GlobalVariable ESP defaults on first access.

Bool Function GetSettingBool(String settingKey, Bool defaultVal)
    Actor player = Game.GetPlayer()
    If StorageUtil.HasIntValue(player, settingKey)
        return StorageUtil.GetIntValue(player, settingKey) > 0
    EndIf
    return defaultVal
EndFunction

Function SetSettingBool(String settingKey, Bool val)
    Actor player = Game.GetPlayer()
    If val
        StorageUtil.SetIntValue(player, settingKey, 1)
    Else
        StorageUtil.SetIntValue(player, settingKey, 0)
    EndIf
EndFunction

Float Function GetSettingFloat(String settingKey, Float defaultVal)
    Actor player = Game.GetPlayer()
    If StorageUtil.HasFloatValue(player, settingKey)
        return StorageUtil.GetFloatValue(player, settingKey)
    EndIf
    return defaultVal
EndFunction

Function SetSettingFloat(String settingKey, Float val)
    StorageUtil.SetFloatValue(Game.GetPlayer(), settingKey, val)
EndFunction

; Convenience accessors for commonly used settings
Bool Function IsDebugMode()
    return GetSettingBool("Intel_MCM_DebugMode", false)
EndFunction

Int Function GetMaxConcurrentTasks()
    return GetSettingFloat("Intel_MCM_MaxTasks", 5.0) as Int
EndFunction

Float Function GetDefaultWaitHours()
    return GetSettingFloat("Intel_MCM_DefaultWaitHours", 48.0)
EndFunction

Bool Function IsStoryEngineEnabled()
    return GetSettingBool("Intel_MCM_StoryEnabled", true)
EndFunction

Float Function GetStoryEngineInterval()
    return GetSettingFloat("Intel_MCM_StoryInterval", 3.0)
EndFunction

Float Function GetStoryClockHours()
    {How often the dungeon master looks by the clock (game hours). At Classic: the setting "Check interval", which
    is the pace there, as before 4.0. Above Classic: the director's own smallest gap between two moments. There the
    pace is "How often something happens" (the director's budget), a look that finds the budget spent ends before
    any model is asked, and a second pace setting could only contradict the first: set to a day or a week it
    starved the director whenever the player stayed in one place (the user, 2026-11-22: "do we still need that?").}
    If StoryEngine != None && StoryEngine.LivingWorldLevel > 0
        Float clock = IntelEngine.LivingWorldClockHours()
        If clock > 0.0
            Return clock
        EndIf
        Return 3.0
    EndIf
    Return GetStoryEngineInterval()
EndFunction

Float Function GetStoryEngineCooldown()
    return GetSettingFloat("Intel_MCM_StoryCooldown", 24.0)
EndFunction

; Unified setters — single source of truth for both MCM and Dashboard.
; Each setter writes to ALL storage locations (StorageUtil + GlobalVariable/property).

Function SetStoryEnabled(Bool val)
    SetSettingBool("Intel_MCM_StoryEnabled", val)
    If StoryEngine
        If val
            StoryEngine.IntelEngine_StoryEngineEnabled.SetValue(1.0)
            StoryEngine.StartScheduler()
        Else
            StoryEngine.IntelEngine_StoryEngineEnabled.SetValue(0.0)
            ; Keep the timers: linger release, quest expiry and the other systems run on them. Only the
            ; story DM is gated by the switch.
            StoryEngine.StartScheduler()
        EndIf
    EndIf
EndFunction

Function SetStoryInterval(Float val)
    SetSettingFloat("Intel_MCM_StoryInterval", val)
    If StoryEngine
        StoryEngine.IntelEngine_StoryEngineInterval.SetValue(val)
        StoryEngine.StartScheduler()
    EndIf
EndFunction

Function SetStoryCooldown(Float val)
    SetSettingFloat("Intel_MCM_StoryCooldown", val)
    If StoryEngine
        StoryEngine.IntelEngine_StoryEngineCooldown.SetValue(val)
    EndIf
EndFunction

Function SetMaxTasks(Int val)
    SetSettingFloat("Intel_MCM_MaxTasks", val as Float)
    IntelEngine_MaxConcurrentTasks.SetValue(val as Float)
EndFunction

Function SetReleaseDistance(Float val)
    ; Minimum 300 — sandbox radius is 200 units, so anything less causes
    ; false releases when the NPC walks to a sandbox idle point.
    If val < 300.0
        val = 300.0
    EndIf
    LINGER_RELEASE_DISTANCE = val
EndFunction

Function SetDangerZonePolicy(Int val)
    If StoryEngine
        StoryEngine.DangerZonePolicy = val
    EndIf
    IntelEngine.SetDangerZonePolicy(val)
EndFunction

Function SetPlayerHomePolicy(Int val)
    If StoryEngine
        StoryEngine.PlayerHomePolicy = val
    EndIf
    IntelEngine.SetPlayerHomePolicy(val)
EndFunction

Function SetHoldRestrictionPolicy(String storyType, Int val)
    If StoryEngine
        If storyType == "seek_player"
            StoryEngine.HoldPolicySeekPlayer = val
        ElseIf storyType == "informant"
            StoryEngine.HoldPolicyInformant = val
        ElseIf storyType == "road_encounter"
            StoryEngine.HoldPolicyRoadEncounter = val
        ElseIf storyType == "ambush"
            StoryEngine.HoldPolicyAmbush = val
        ElseIf storyType == "stalker"
            StoryEngine.HoldPolicyStalker = val
        ElseIf storyType == "message"
            StoryEngine.HoldPolicyMessage = val
        ElseIf storyType == "quest"
            StoryEngine.HoldPolicyQuest = val
        EndIf
    EndIf
    IntelEngine.SetHoldRestrictionPolicy(storyType, val)
EndFunction

; =============================================================================
; DEBUG
; =============================================================================

Function DebugMsg(String msg)
    Debug.Trace("IntelEngine: " + msg)
    If IsDebugMode()
        Debug.Notification("Intel: " + msg)
    EndIf
EndFunction

; =============================================================================
; STATUS API (for MCM/debugging)
; =============================================================================

String Function GetSlotStatus(Int slot)
    If slot < 0 || slot >= MAX_SLOTS
        Return "Invalid"
    EndIf

    If SlotStates[slot] == 0
        Return "Empty"
    EndIf

    ReferenceAlias slotAlias = GetAgentAlias(slot)
    If slotAlias
        Actor agent = slotAlias.GetActorReference()
        If agent
            String agentName = agent.GetDisplayName()
            String taskType = SlotTaskTypes[slot]
            String target = SlotTargetNames[slot]
            Int taskState = SlotStates[slot]

            ; C++ builds the description (stale-bytecode-safe)
            String cellName = ""
            If agent.IsInCombat()
                cellName = "[IN COMBAT]"
            Else
                Cell agentCell = agent.GetParentCell()
                If agentCell
                    cellName = agentCell.GetName()
                EndIf
            EndIf
            String desc = IntelEngine.GetSlotStatusNative(taskType, taskState, target, cellName)
            Return agentName + ": " + desc
        EndIf
    EndIf

    Return "Unknown"
EndFunction

Bool Function TryWaypointNavigation(Int slot, Actor npc, ObjectReference dest)
    {Attempt waypoint redirect for on-screen stuck NPC.
    Finds nearest BGSLocation worldLocMarker toward dest and redirects
    the travel package. If NPC was already targeting this waypoint and
    is still stuck, teleports to it instead (known-good navmesh position).
    Returns true if handled (caller should return).}
    If !npc.Is3DLoaded()
        Return false
    EndIf
    ; Location markers are outdoor points: for an NPC held up inside a building the search compared interior
    ; coordinates with exterior markers and could pick, and then teleport to, an unrelated place.
    If npc.IsInInterior()
        Return false
    EndIf

    ObjectReference waypoint = IntelEngine.FindNearestWaypointToward(npc, dest, 5000.0)
    If waypoint == None
        Return false
    EndIf

    ObjectReference currentWP = StorageUtil.GetFormValue(npc, \
        "Intel_CurrentWaypoint") as ObjectReference

    If currentWP == waypoint && PlayerCanSee(npc)
        ; Still stuck on the way to the waypoint, with the player looking: no teleport now. The package is
        ; refreshed and the hop waits until they look away.
        SoftStuckRecovery(npc, slot, dest)
        Return true
    ElseIf currentWP == waypoint
        ; Already tried walking to this waypoint and still stuck —
        ; teleport to it (short hop to known-good navmesh position)
        DebugMsg(npc.GetDisplayName() + " stuck at waypoint - teleporting to it")
        Int hop = SetDownNear(npc, waypoint)
        If hop == 0
            SoftStuckRecovery(npc, slot, dest)      ; (4.3: not where the player would see them appear)
            Return true
        ElseIf hop < 0
            npc.MoveTo(waypoint, 0.0, 0.0, 50.0)
        EndIf
        StorageUtil.UnsetFormValue(npc, "Intel_CurrentWaypoint")
        PO3_SKSEFunctions.SetLinkedRef(npc, dest, IntelEngine_TravelTarget)
        IntelEngine.ResetStuckSlot(slot, npc)
    Else
        ; New waypoint — redirect travel package (NPC walks there naturally)
        DebugMsg(npc.GetDisplayName() + " redirecting to nearby location marker")
        PO3_SKSEFunctions.SetLinkedRef(npc, waypoint, IntelEngine_TravelTarget)
        StorageUtil.SetFormValue(npc, "Intel_CurrentWaypoint", waypoint)
        IntelEngine.ResetStuckSlot(slot, npc)
    EndIf

    If !SlotHolds(slot, npc)
        Return true               ; cancelled or replaced during the move
    EndIf
    Package travelPkg = TravelPackageOn(npc, GetTravelPackage(SlotSpeeds[slot]))
    If travelPkg
        ActorUtil.AddPackageOverride(npc, travelPkg, PRIORITY_TRAVEL, 1)
    EndIf
    npc.EvaluatePackage()
    Return true
EndFunction

Bool Function CheckWaypointArrival(Int slot, Actor npc, ObjectReference dest)
    {Check if NPC reached their intermediate waypoint. If so, restore real
    destination and resume normal travel. Called at top of monitoring loops.
    Returns true if waypoint was reached (caller should skip normal checks).}
    ObjectReference currentWaypoint = StorageUtil.GetFormValue(npc, \
        "Intel_CurrentWaypoint") as ObjectReference
    If currentWaypoint == None
        Return false
    EndIf

    If npc.GetDistance(currentWaypoint) < ARRIVAL_DISTANCE
        DebugMsg(npc.GetDisplayName() + " reached waypoint, resuming to dest")
        PO3_SKSEFunctions.SetLinkedRef(npc, dest, IntelEngine_TravelTarget)
        StorageUtil.UnsetFormValue(npc, "Intel_CurrentWaypoint")
        IntelEngine.ResetStuckSlot(slot, npc)
        npc.EvaluatePackage()
        Return true
    EndIf

    Return false
EndFunction

Function ForceResetAllSlots()
    DebugMsg("Force resetting all slots")
    NotifyPlayer("IntelEngine: Resetting all tasks...")

    Int i = 0
    While i < MAX_SLOTS
        ClearSlot(i, true)
        i += 1
    EndWhile
    ; B3: and every wait at a meeting without a task slot (the sweep below would leave them be: OwnsPackagesOf).
    If Travel
        Travel.EndAllWaitsWithoutSlot()
    EndIf

    ; An outing can own a follow without a task slot, including when unloaded or behind a higher priority package.
    IntelEngine_Quests keeper = Quest.GetQuest("IntelEngine_QuestKeeper") as IntelEngine_Quests
    If keeper != None
        keeper.CheckOutingFollows(true)
    EndIf

    ; This is what a player reaches for when an NPC is stuck, and clearing the task slots did nothing for an
    ; NPC that no slot knew about any more. Every IntelEngine package that nothing accounts for comes off
    ; now, without the hourly sweep's two-sightings rule. (A running story keeps its NPCs: it has its own cancel.)
    SweepStalePackages(true)

    NotifyPlayer("IntelEngine: All tasks reset")
EndFunction

; ===== CHOICE WINDOW (a Magelight bar that leaves the game running) =====
; Page: Data/Magelight/IntelEngineChoice/choice/. Not modId "IntelEngine": the C++ dashboard owns it and Magelight refuses a script RegisterMod of it.
; A1 (GitHub #55; the user, 2026-12-09: "the reason we should stop freezing is VR players. It gets unimmersive for
; them"): the window is a bar at the bottom of the screen and the game goes on. The player answers it in talk with the
; person it is about (read for the window's own buttons, any language), or with the keys: the bar takes them the moment
; it appears (arrows and Enter, the mouse, a pad; still no pause), as SeverActions' prompts do (the user, 2026-12-10:
; "pressing home to answer, not sure if that is good UX wise"), Escape gives the game back and ChoiceKey (Home by
; default) takes the bar again. With ChoiceFocus=0 the bar waits for its key. Or
; the player lets it be: it slides away unanswered after its time (TIMED_OUT, each
; caller's "no answer"). Magelight is its only host ("so that it is the only popup and we don't have other popups that
; freeze the game"): the game's message box that paused everything is gone. IntelEngine.ini ChoicePause=1 brings back
; the pausing window, only as a way back. The dashboard still pauses the game (the user).

Float Property CHOICE_SECONDS = 60.0 AutoReadOnly   ; how long a window waits when its caller names no time

String _mlRequest = ""
String _mlResult = ""
String _mlLoadedOver = ""   ; the window that was up when the game was last loaded (ForgetOpenChoice)
Actor _mlWith = None        ; the person the window that is up is about (ChoiceWith)
Int _mlView = 0
Int _mlCount = 0
Bool _mlTimed = False
Bool _mlDomReady = False
Bool _mlEntered = False
Bool _mlPaused = False
Bool _mlAside = False       ; the bar is hidden while IntelEngine's dashboard is open (OnDashboardOpened)
Bool _mlMissingTold = False

; Returns the clicked or spoken button's label (the English one the callers compare with), or "TIMED_OUT".
; akWith: the person the window is about, whose talk with the player may answer it (None: keys only).
String Function ShowChoice(String asTitle, String asKind, String asBody, String asB1, String asB2, String asB3 = "", Float afTimeoutSecs = 0.0, Actor akWith = None, Cell akOnlyIn = None)
    {akOnlyIn (4.3): a question about this room's door. It closes, unanswered, once the player is out of doors.}
    Int n = 2
    If asB3 != ""
        n = 3
    EndIf
    ; Never over a menu or a text box the player is in (the inventory, the map, SkyrimNet's chat box): what was being
    ; typed or picked there would answer it (a line typed to an NPC declined that NPC's offer, 2026-11-22). It waits
    ; until the game runs again, a minute at the most, and then opens anyway rather than be lost.
    Float heldByMenu = 0.0
    While Utility.IsInMenuMode() && heldByMenu < 60.0
        Utility.WaitMenuMode(0.25)
        heldByMenu += 0.25
    EndWhile
    If heldByMenu > 0.0
        Utility.WaitMenuMode(0.75)   ; a moment for the player to look up from what they were doing
    EndIf
    ; What is shown goes through the language pack; what is returned stays the English the callers compare with.
    String shownBody = IntelEngine.L(asBody)
    String shown1 = IntelEngine.L(asB1)
    String shown2 = IntelEngine.L(asB2)
    String shown3 = asB3
    If asB3 != ""
        shown3 = IntelEngine.L(asB3)
    EndIf
    ; Every window has a time now: a bar the game runs on behind cannot wait for ever.
    Float secs = afTimeoutSecs
    If secs <= 0.0
        secs = CHOICE_SECONDS
    EndIf
    String code = ShowMagelightChoice(asTitle, IntelEngine.L(asKind), shownBody, shown1, shown2, shown3, n, secs, akWith, akOnlyIn)
    String r = ""
    If code == "" || code == "t" || code == "F"
        r = "TIMED_OUT"
        If code != "t" && !_mlMissingTold
            ; No window could be shown (Magelight missing, too old, or failing): nothing is asked, nothing freezes.
            _mlMissingTold = True
            NotifyPlayer("IntelEngine's windows need Magelight UI 1.7.1 or newer: it comes with IntelEngine's installer.")
        EndIf
    ElseIf code == "0"
        r = asB1
    ElseIf code == "1"
        r = asB2
    Else
        r = asB3
    EndIf
    DebugMsg("ShowChoice: '" + asKind + "' -> " + r)
    Return r
EndFunction

Bool Function ChoiceWith(Actor npc)
    {Does a question of ours wait for the player's answer right now that is about this person (their invitation, their offer)?}
    Return npc != None && npc == _mlWith && ChoiceOpen()
EndFunction

Bool Function ChoiceOpen()
    {Does a question of ours wait for the player's answer right now? (4.3: nobody starts on the news of the day meanwhile.)
    Not one of a game loaded since, which nobody is left to end.}
    Return _mlRequest != "" && _mlRequest != _mlLoadedOver
EndFunction

; The key's name for the hint under the buttons (DirectInput codes; others by number).
String Function ChoiceKeyName(Int code)
    {The key's name as the hint shows it, in brackets. Not the bare word: a script's texts are kept without regard to
    capitals, the first spelling winning, and this script says "home" (where somebody lives) long before it says
    "Home" (the key): the hint read "Press home to answer" (found 2026-12-10, the same trap as the window's TRUE).}
    If code == 199
        Return "[Home]"
    ElseIf code == 207
        Return "[End]"
    ElseIf code == 210
        Return "[Insert]"
    ElseIf code == 211
        Return "[Delete]"
    ElseIf code == 209
        Return "[Page Down]"
    ElseIf code >= 59 && code <= 68
        Return "[F" + (code - 58) + "]"
    EndIf
    Return "[#" + code + "]"
EndFunction

; Returns "0".."2" (button index), "t" (no answer in time) or "" (no window could be shown).
Bool Function ChoiceHostReady()
    {Can a window be shown at all (Magelight UI 1.7.1 or newer)?}
    Return SKSE.GetPluginVersion("Magelight") > 0 && Magelight.GetVersion() >= 10701
EndFunction

String Function ShowMagelightChoice(String asTitle, String asKind, String asBody, String asB1, String asB2, String asB3, Int aiCount, Float afTimeoutSecs, Actor akWith = None, Cell akOnlyIn = None)
    If !ChoiceHostReady()
        DebugMsg("ShowChoice: no usable Magelight (1.7.1 or newer): nothing is asked")
        Return ""
    EndIf
    String token = "r" + Utility.RandomInt(1, 2147483647)
    ; One window at a time. The one before is waited for, a little: with the game running, a question asked a minute
    ; ago may no longer fit what is going on, so after half a minute this one is not asked (the caller's no-answer).
    Float waitedForTurn = 0.0
    While _mlRequest != "" && waitedForTurn < CHOICE_SECONDS + 15.0   ; as long as the window before can be up
        Utility.WaitMenuMode(0.25)
        waitedForTurn += 0.25
        If _mlRequest != "" && _mlRequest == _mlLoadedOver && waitedForTurn >= 3.0
            ; The window that was up when the game was loaded: its caller ends it within a moment of the load
            ; (ForgetOpenChoice). Still here three seconds on, that caller did not come back with the save (its
            ; stack was lost), and nobody would ever end it: every window after it went unasked for good.
            DebugMsg("ShowChoice: the window of the save before had nobody left to end it: cleared")
            _mlRequest = ""
        EndIf
    EndWhile
    If _mlRequest != ""
        DebugMsg("ShowChoice: an earlier window is still open: not asked")
        Return "t"
    EndIf
    _mlWith = akWith
    _mlRequest = token
    If !Magelight.IsReady()
        Return EndML(token, "")
    EndIf
    _mlResult = ""
    ; The setting "Answer windows by": holding a key while the game goes on (0), or pausing the game, the window
    ; taking the keys and the mouse (1). (IntelEngine.ini ChoicePause=1 pauses whatever the setting says.)
    _mlPaused = IntelEngine_Speech.ChoicePauses() || (StoryEngine != None && StoryEngine.ChoiceAnswerMode == 1)
    If _mlPaused
        ; (The way back: the old window that pauses, over any other page that holds the keys only once it lets go.)
        While _mlResult == "" && Magelight.IsReady() && Magelight.IsUIModeActive() && waitedForTurn < 120.0
            Utility.WaitMenuMode(0.25)
            waitedForTurn += 0.25
        EndWhile
        If _mlResult != ""
            Return EndML(token, "t")   ; a load came meanwhile (ForgetOpenChoice): not asked in the game after it
        EndIf
        If Magelight.IsUIModeActive()
            Return EndML(token, "")
        EndIf
    EndIf
    _mlCount = aiCount
    _mlTimed = afTimeoutSecs > 0.0
    _mlDomReady = False
    _mlEntered = False
    RegisterForModEvent("Magelight_ViewDomReady", "OnMLDomReady")
    RegisterForModEvent("Magelight_UIModeEntered", "OnMLEntered")
    RegisterForModEvent("Magelight_JS_ieChoice", "OnMLChoice")
    RegisterForModEvent("IntelEngine_ChoiceHeld", "OnMLChoice")   ; an answer held for its time, straight from the DLL (the same "token|index")
    RegisterForModEvent("Magelight_UIModeExited", "OnMLFailure")
    RegisterForModEvent("Magelight_UIModeRefused", "OnMLFailure")
    RegisterForModEvent("Magelight_ViewLoadFailed", "OnMLFailure")
    RegisterForModEvent("Magelight_ViewDestroyed", "OnMLFailure")
    RegisterForModEvent("Magelight_RenderDead", "OnMLFailure")

    If !Magelight.RegisterMod("IntelEngineChoice", "IntelEngine")
        Return EndML(token, "")
    EndIf
    _mlView = Magelight.FindView("IntelEngineChoice", "choice")
    If _mlView == 0
        _mlView = Magelight.CreateView("IntelEngineChoice", "choice", "choice/index.html", 0, 0, 0, 0, "popup")
        If _mlView == 0
            Return EndML(token, "")
        EndIf
        Float domDeadline = Utility.GetCurrentRealTime() + 10.0
        While _mlRequest == token && _mlResult == "" && !_mlDomReady && Utility.GetCurrentRealTime() < domDeadline
            Utility.WaitMenuMode(0.1)
        EndWhile
        If !_mlDomReady || _mlResult == "F"
            ; The page did not load (file missing or broken). The view is thrown away: kept, the next window found it,
            ; skipped this check and showed a blank page.
            Magelight.DestroyView(_mlView)
            _mlView = 0
            Return EndML(token, "")
        EndIf
    EndIf
    If !Magelight.RegisterListener(_mlView, "ieChoice")
        Return EndML(token, "")
    EndIf
    ; The page answers to keys; with this a pad answers too once the bar has the keys (kept by the host, harmless to repeat).
    Int padKeys = IntelEngine.EnableMagelightGamepadKeys(_mlView)
    If padKeys != 1
        DebugMsg("ShowChoice: no pad for the window (" + padKeys + ": 0 = no gamepad layer, -1 = refused)")
    EndIf

    String buttons = "\"" + EscapeJson(asB1) + "\",\"" + EscapeJson(asB2) + "\""
    If aiCount > 2
        buttons += ",\"" + EscapeJson(asB3) + "\""
    EndIf
    Int timeoutMs = (afTimeoutSecs * 1000.0) as Int
    Int answerKey = IntelEngine_Speech.ChoiceKey()
    ; Answered by holding a key while the game goes on (the user, 2026-12-12: "require to hold a specific button ...
    ; so it doesn't break gameplay"): the DLL reads three keys of the keyboard and three buttons of a pad and keeps
    ; them from the game and from other mods while the bar is up (ChoiceHoldInput). 0 where that cannot be (a
    ; headset with no buttons set, keys the player uses in play): then the bar takes the keys itself, as before.
    Int holdMs = 0
    If !_mlPaused
        holdMs = IntelEngine_Speech.ChoiceHoldArm(_mlView, aiCount, token)
    EndIf
    String hint = ""
    If !_mlPaused && holdMs > 0
        hint = IntelEngine.L("Hold the arrow shown on your answer, or answer them in your own words.")
        If akWith == None
            hint = IntelEngine.L("Hold the arrow shown on your answer.")
        EndIf
    ElseIf !_mlPaused
        hint = IntelEngine.L("Press " + ChoiceKeyName(answerKey) + " to answer, or just say it.")
        If akWith == None
            hint = IntelEngine.L("Press " + ChoiceKeyName(answerKey) + " to answer.")
        EndIf
    EndIf
    ; What it says as it opens, and what it says while the keys are its own.
    String vrLabels = ""
    String opening = hint
    String keysHint = IntelEngine.L("Arrows and Enter to answer. Esc to keep playing.")
    If !_mlPaused && IntelEngine_Speech.ChoiceByPointer()
        ; 4.3: with a headset on the bar is answered by pointing: no arrows, no Enter and no Home at hand.
        keysHint = IntelEngine.L("Point at your answer, or just say it.")
        If akWith == None
            keysHint = IntelEngine.L("Point at your answer.")
        EndIf
        If holdMs > 0
            vrLabels = IntelEngine_Speech.ChoiceVRLabels(token)
            hint = ""               ; the bar names the assigned controls on the answers
            opening = ""
        ElseIf IntelEngine_Speech.ChoiceTakesKeys()
            opening = keysHint
        EndIf
    EndIf
    ; A number, never the words true and false: the game hands a script every text in the spelling it met first,
    ; whatever its case, and on a large load order "true" came out as TRUE. The page read no JSON and showed
    ; nothing: every window of an evening timed out unseen, tasks were refused without a word and stories stood
    ; still (2026-12-10).
    Int bar = 1
    If _mlPaused
        bar = 0
    EndIf
    Magelight.Call(_mlView, "ieChoiceShow", "{\"token\":\"" + token + "\",\"title\":\"" + EscapeJson(asTitle) + "\",\"kind\":\"" + EscapeJson(asKind) + "\",\"body\":\"" + EscapeJson(asBody) + "\",\"buttons\":[" + buttons + "],\"timeoutMs\":" + timeoutMs + ",\"bar\":" + bar + ",\"hold\":" + holdMs + ",\"vr\":\"" + EscapeJson(vrLabels) + "\",\"hint\":\"" + EscapeJson(opening) + "\"}")
    Magelight.ShowView(_mlView, True)
    Float openedAt = Utility.GetCurrentRealTime()
    Float hardDeadline = openedAt + afTimeoutSecs + 3.0   ; the page owns the timer; this is for a page that died silently

    If _mlPaused
        If !Magelight.RequestUIMode(_mlView, True)
            Return EndML(token, "")
        EndIf
        Float enterDeadline = Utility.GetCurrentRealTime() + 5.0
        While _mlRequest == token && _mlResult == "" && !_mlEntered && Utility.GetCurrentRealTime() < enterDeadline
            Utility.WaitMenuMode(0.1)
        EndWhile
        If _mlResult == "F" || (!_mlEntered && _mlResult == "")
            Return EndML(token, "")
        EndIf
        While _mlRequest == token && _mlResult == ""
            Utility.WaitMenuMode(0.1)
            If _mlResult == "" && (!Magelight.IsReady() || !Magelight.IsUIModeActive() || Magelight.GetUIModeView() != _mlView)
                _mlResult = (aiCount - 1) as String   ; closed (PageUp, host loss): the caller's do-nothing answer
            ElseIf _mlResult == "" && Utility.GetCurrentRealTime() > hardDeadline
                _mlResult = "t"
            EndIf
        EndWhile
        Return EndML(token, _mlResult)
    EndIf

    ; The bar. Its key hands it the keys (UI mode without a pause) and takes them back; Escape gives them back too.
    If answerKey > 0 && !Magelight.BindHotkey(_mlView, answerKey, 1)
        DebugMsg("ShowChoice: the answer key " + answerKey + " could not be bound (" + Magelight.GetLastError("IntelEngineChoice") + ")")
    EndIf
    ; It takes the keys by itself (see the head of this section), wherever the player is and in VR too. Refused by
    ; the host (another window has them): it waits for its key, as when the player gives the game back with Escape.
    Bool wantsKeys = holdMs <= 0 && IntelEngine_Speech.ChoiceTakesKeys()   ; (held answers need no keys: the game keeps them)
    Bool askedForKeys = False
    Float askedAt = openedAt
    If wantsKeys
        askedForKeys = Magelight.RequestUIMode(_mlView, False)
    EndIf
    Bool hasKeys = False
    Bool hadKeys = False    ; it has had the keys once: given back by the player, it does not take them again by itself
    Float heard = -1.0      ; real seconds: the player's line that was last given to the reader
    Bool reading = False
    Bool heldForMenu = False   ; H42: its clock stands, the game is paused by a menu of the game's
    Float heldSeconds = 0.0    ; ... for so long in all (ten minutes at the most: then it runs on, come what may)
    Float polledAt = openedAt
    While _mlRequest == token && _mlResult == ""
        ; (Real time, whatever the game is doing meanwhile: the bar holds the player's keys, and nothing that stops
        ; the game's own clock may keep it from giving them back.)
        Utility.WaitMenuMode(0.2)
        If akOnlyIn != None && _mlResult == "" && !Game.GetPlayer().IsInInterior() && Game.GetPlayer().GetParentCell() != akOnlyIn
            _mlResult = "t"
        EndIf
        Float now = Utility.GetCurrentRealTime()
        ; Who has the keys, told to the page whenever it changes: it says how to answer right now and highlights
        ; the first answer.
        Bool keysNow = Magelight.IsUIModeActive() && Magelight.GetUIModeView() == _mlView
        If keysNow != hasKeys
            hasKeys = keysNow
            If !keysNow
                Magelight.Call(_mlView, "ieChoiceKeys", "none|" + hint)
            ElseIf askedForKeys
                Magelight.Call(_mlView, "ieChoiceKeys", "auto|" + keysHint)
            Else
                Magelight.Call(_mlView, "ieChoiceKeys", "key|" + keysHint)
            EndIf
            askedForKeys = False
        EndIf
        ; H42 (the user, 2026-12-14: "The time shouldn't count while the game is paused"): a menu of the game's that
        ; the player opened over the bar (the map, the inventory, the game's own menu) pauses the game, and the
        ; bar's clock ran on: a visitor's knock went unanswered while the player looked at the map. Its clock stands
        ; meanwhile, as it does for the dashboard, and goes on with the time it had left. Never while the bar itself
        ; has the keys: then the player is at the bar, and nothing may keep it from giving them back. And for ten
        ; minutes in all, no longer: a pause that never ends must not hold a visitor at the door for ever.
        Bool inMenu = !keysNow && !_mlAside && heldSeconds < 600.0 && IntelEngine_Speech.GamePaused()
        If inMenu && heldForMenu
            heldSeconds += now - polledAt
        EndIf
        polledAt = now
        If inMenu != heldForMenu
            heldForMenu = inMenu
            If inMenu
                Magelight.Call(_mlView, "ieChoiceHold", "1")
            ElseIf !_mlAside
                hardDeadline = now + afTimeoutSecs + 3.0
                Magelight.Call(_mlView, "ieChoiceHold", "0")
            EndIf
        EndIf
        If keysNow
            hadKeys = True
        ElseIf wantsKeys && !hadKeys && !_mlAside && !heldForMenu && now - askedAt >= 1.0
            ; Every bar takes the keys (the user, 2026-12-12: "each popup menu should behave the same, not some
            ; requiring to press home and some not"). Refused at first (another window had them, a menu was just
            ; closing), it asks again until it has had them once.
            askedAt = now
            askedForKeys = Magelight.RequestUIMode(_mlView, False)
        EndIf
        If _mlAside
            ; Stepped aside for the dashboard (OnDashboardOpened): its clock stands still. Back once that is closed,
            ; with the time the page's own clock had left (at most the whole time: the safety net below starts anew).
            If !IntelEngine.IsDashboardOpen()
                _mlAside = False
                hardDeadline = now + afTimeoutSecs + 3.0
                Magelight.ShowView(_mlView, True)
                Magelight.Call(_mlView, "ieChoiceHold", "0")
            EndIf
        ElseIf _mlResult == "" && (!Magelight.IsReady() || (!heldForMenu && now > hardDeadline) || now < openedAt)
            _mlResult = "t"   ; the host went away, the page died, or a load reset the clock
        ElseIf _mlResult == "" && akWith != None
            ; An answer in talk: one reading for each new line of the player's since the bar came up, once both the
            ; player and the person have gone quiet a moment (never a reading per poll).
            If reading
                Int spoken = IntelEngine_Speech.WindowAnswer(akWith)
                If spoken >= 1 && spoken <= aiCount
                    Magelight.Call(_mlView, "ieChoicePick", (spoken - 1) as String)   ; the page shows it, then answers
                    hardDeadline = now + 5.0
                    reading = False
                ElseIf spoken != -1
                    reading = False
                EndIf
            Else
                Float since = IntelEngine.GetSecondsSincePlayerSpoke()
                If since >= 1.5 && since < now - openedAt && now - since > heard + 0.5 && !IntelEngine.IsNPCSpeechPending(akWith)
                    heard = now - since
                    IntelEngine_Speech.ReadWindowAnswer(akWith, asBody, asB1, asB2, asB3, now - openedAt)
                    reading = True
                EndIf
            EndIf
        EndIf
    EndWhile
    ; 4.3: said as its time ran out, and nobody has read it (LastWords). Not where a caller named a shorter time
    ; (a battle, a task's permission): there it is over when it is over.
    Bool unread = false
    If _mlResult == "t" && akWith != None && _mlRequest == token && _mlLoadedOver != token && afTimeoutSecs >= CHOICE_SECONDS
        Float upFor = Utility.GetCurrentRealTime() - openedAt
        Float ago = IntelEngine.GetSecondsSincePlayerSpoke()
        unread = ago >= 0.0 && ago < upFor && (reading || openedAt + upFor - ago > heard + 0.5)
    EndIf
    String code = EndML(token, _mlResult)
    If unread
        code = LastWords(akWith, asBody, asB1, asB2, asB3, aiCount, openedAt, reading)
    EndIf
    Return code
EndFunction

String Function LastWords(Actor akWith, String asBody, String asB1, String asB2, String asB3, Int aiCount, Float openedAt, Bool reading)
    {The player answered in talk just before the bar's time was up. Its reader waits until the person has replied, so
    "of course I will help you" was thanked for and lost: no quest, and the asker walked home (the test game,
    2026-12-25). The bar is gone and the keys are the game's again; the reply is heard out and the answer read here.
    "t" when nothing was decided, as before.}
    Float waited = 0.0
    If !reading
        While waited < 25.0 && (IntelEngine.GetSecondsSincePlayerSpoke() < 1.5 || IntelEngine.IsNPCSpeechPending(akWith))
            Utility.Wait(0.5)
            waited += 0.5
        EndWhile
        IntelEngine_Speech.ReadWindowAnswer(akWith, asBody, asB1, asB2, asB3, Utility.GetCurrentRealTime() - openedAt)
    EndIf
    Int spoken = -1
    waited = 0.0
    While spoken == -1 && waited < 12.0
        Utility.Wait(0.5)
        waited += 0.5
        spoken = IntelEngine_Speech.WindowAnswer(akWith)
    EndWhile
    If spoken >= 1 && spoken <= aiCount
        DebugMsg("ShowChoice: answered in talk as its time ran out (" + spoken + ")")
        Return (spoken - 1) as String
    EndIf
    Return "t"
EndFunction

String Function EndML(String token, String result)
    If _mlRequest != token
        Return result
    EndIf
    _mlAside = False
    IntelEngine_Speech.ChoiceHoldDisarm()
    If _mlView != 0
        If !_mlPaused
            Magelight.BindHotkey(_mlView, IntelEngine_Speech.ChoiceKey(), 0)
        EndIf
        If Magelight.IsUIModeActive() && Magelight.GetUIModeView() == _mlView
            Magelight.ReleaseUIMode("IntelEngineChoice")
        EndIf
        Magelight.ShowView(_mlView, False)
    EndIf
    _mlRequest = ""
    _mlWith = None
    Return result
EndFunction

Function ForgetOpenChoice()
    {At a load: a window that was up when the game was saved is not there any more (Magelight's views and events
    belong to the session). Its caller, waiting in a saved stack, gets no answer. The notice that Magelight is
    missing may be given again (once a load: it was once a save, for ever).}
    _mlMissingTold = False
    _mlLoadedOver = _mlRequest   ; (ShowMagelightChoice clears it when nobody is left to end it)
    If _mlRequest != ""
        _mlResult = "t"
    EndIf
    _mlView = 0
EndFunction

Event OnMLDomReady(String eventName, String strArg, Float numArg, Form sender)
    If _mlRequest != "" && strArg == "IntelEngineChoice" && numArg as Int == _mlView
        _mlDomReady = True
    EndIf
EndEvent

Event OnMLEntered(String eventName, String strArg, Float numArg, Form sender)
    ; strArg may be "IntelEngineChoice|switched"
    If _mlRequest != "" && numArg as Int == _mlView && StringUtil.Substring(strArg, 0, 17) == "IntelEngineChoice"
        _mlEntered = True
    ElseIf _mlRequest == "" && _mlView != 0 && numArg as Int == _mlView && StringUtil.Substring(strArg, 0, 17) == "IntelEngineChoice"
        ; An entry that came after the window was over (its key pressed late): nobody would release it.
        Magelight.ReleaseUIMode("IntelEngineChoice")
        Magelight.ShowView(_mlView, False)
    EndIf
EndEvent

Event OnMLChoice(String eventName, String strArg, Float numArg, Form sender)
    If _mlRequest == "" || _mlResult != "" || numArg as Int != _mlView
        Return
    EndIf
    String choiceToken = _mlRequest
    String prefix = choiceToken + "|"
    If StringUtil.Substring(strArg, 0, StringUtil.GetLength(prefix)) != prefix
        Return
    EndIf
    String tail = StringUtil.Substring(strArg, StringUtil.GetLength(prefix))
    If _mlRequest != choiceToken || _mlResult != ""
        Return
    EndIf
    If tail == "t" && _mlTimed
        _mlResult = "t"
    ElseIf (tail == "0" || tail == "1" || tail == "2") && (tail as Int) < _mlCount
        _mlResult = tail
    EndIf
    ; An answer is in: the keys go back to the game this moment, from here, not only when the window's own loop
    ; comes round to it (EndML). A bar whose page had gone with the answer kept the keys for ten more seconds,
    ; the player unable to move with nothing on screen, until they pressed the bar's key (2026-12-12).
    If _mlResult != "" && !_mlPaused
        IntelEngine_Speech.ChoiceHoldEnd(choiceToken)
    EndIf
    If _mlRequest == choiceToken && _mlResult != "" && !_mlPaused && Magelight.IsUIModeActive() && Magelight.GetUIModeView() == _mlView
        Magelight.ReleaseUIMode("IntelEngineChoice")
    EndIf
EndEvent

Event OnMLFailure(String eventName, String strArg, Float numArg, Form sender)
    If _mlRequest == "" || _mlResult != "" || (numArg as Int != _mlView && eventName != "Magelight_RenderDead")
        Return
    EndIf
    If !_mlPaused
        ; The bar: the player giving the keys back (Escape, its key) or a refused hand-over is no answer; the bar stays.
        If eventName == "Magelight_UIModeExited" || eventName == "Magelight_UIModeRefused"
            Return
        EndIf
        String failedToken = _mlRequest
        _mlResult = "t"   ; the page or the host is gone: no answer
        IntelEngine_Speech.ChoiceHoldEnd(failedToken)
        Return
    EndIf
    If _mlEntered
        _mlResult = (_mlCount - 1) as String   ; seen and closed: the caller's do-nothing answer
    ElseIf eventName != "Magelight_UIModeExited"   ; an exit before entry may be the previous holder's
        _mlResult = "F"                            ; failed before the player saw it
    EndIf
EndEvent

; =============================================================================
; DASHBOARD STATE & EVENTS
; =============================================================================

Function RegisterDashboardEvents()
    RegisterForModEvent("IntelEngine_DashboardOpened", "OnDashboardOpened")
    RegisterForModEvent("IntelEngine_DashboardRefresh", "OnDashboardRefresh")
    RegisterForModEvent("IntelEngine_DashboardErrand", "OnDashboardErrand")
    RegisterForModEvent("IntelEngine_GuideStep", "OnGuideStep")
    RegisterForModEvent("IntelEngine_DashboardFindPerson", "OnDashboardFindPerson")
    RegisterForModEvent("IntelEngine_DashboardCancelTask", "OnDashboardCancelTask")
    RegisterForModEvent("IntelEngine_DashboardCancelQuest", "OnDashboardCancelQuest")
    RegisterForModEvent("IntelEngine_DashboardCancelSchedule", "OnDashboardCancelSchedule")
    RegisterForModEvent("IntelEngine_DashboardToggleStory", "OnDashboardToggleStory")
    RegisterForModEvent("IntelEngine_DashboardSetting", "OnDashboardSetting")
    RegisterForModEvent("IntelEngine_DashboardRemovePackages", "OnDashboardRemovePackages")
    RegisterForModEvent("IntelEngine_DashboardDispatchStory", "OnDashboardDispatchStory")
    RegisterForModEvent("IntelEngine_DashboardDispatchNpcSocial", "OnDashboardDispatchNpcSocial")
    RegisterForModEvent("IntelEngine_DashboardDispatchPolitics", "OnDashboardDispatchPolitics")
    RegisterForModEvent("IntelEngine_DashboardExecuteAction", "OnDashboardExecuteAction")
    RegisterForModEvent("IntelEngine_ScoutReport", "OnScoutReport")
    RegisterForModEvent("IntelEngine_QuestDesignResult", "OnQuestDesignResult")
    RegisterForModEvent("IntelEngine_GossipCorrected", "OnGossipCorrected")
    RegisterForModEvent("IntelEngine_AutoBioUpdate", "OnAutoBioUpdate")
    RegisterForModEvent("IntelEngine_SaveBioCount", "OnSaveBioCount")
    RegisterForModEvent("SkyrimNet_OnPluginConfigSaved", "OnSkyrimNetPluginConfigSaved")
    RegisterForModEvent("SkyrimNet_OnPackageRemoved", "OnSkyrimNetPackageRemoved")
    DebugMsg("Dashboard ModEvent listeners registered")
EndFunction

Event OnSaveBioCount(String eventName, String strArg, Float numArg, Form sender)
    ; sender = Actor, strArg = count as string
    Actor npc = sender as Actor
    If npc == None || StoryEngine == None
        return
    EndIf
    Int count = strArg as Int
    StorageUtil.SetIntValue(npc, "Intel_BioLineCount", count)
    If !StorageUtil.FormListHas(StoryEngine, "Intel_BioTrackActors", npc)
        StorageUtil.FormListAdd(StoryEngine, "Intel_BioTrackActors", npc)
    EndIf
EndEvent

Event OnAutoBioUpdate(String eventName, String strArg, Float numArg, Form sender)
    ; sender = Actor — no FormID encoding needed, works for all actors including mod-added
    Actor npc = sender as Actor
    If npc == None
        DebugMsg("Auto Bio Update: sender is not a valid actor")
        return
    EndIf
    ; Persist the reset (C++ already reset to 0, mirror in StorageUtil)
    StorageUtil.SetIntValue(npc, "Intel_BioLineCount", 0)
    DebugMsg("Auto Bio Update: " + npc.GetDisplayName())
    String result = SkyrimNetApi.UpdateActorDynamicBio(npc)
    If result != ""
        DebugMsg("Auto Bio Update: " + npc.GetDisplayName() + " - " + result)
    Else
        DebugMsg("Auto Bio Update: " + npc.GetDisplayName() + " - failed or no changes")
    EndIf
EndEvent

Event OnDashboardOpened(String eventName, String strArg, Float numArg, Form sender)
    ; A window bar that is up steps aside: its view lies above the dashboard's and took every click meant for the
    ; dashboard ("I just couldn't click", 2026-12-10). It comes back, with the time it had left, when the dashboard
    ; is closed (ShowMagelightChoice's own loop, which stands still while the game is paused).
    If _mlRequest != "" && _mlView != 0 && !_mlPaused && !_mlAside
        _mlAside = True
        Magelight.Call(_mlView, "ieChoiceHold", "1")
        Magelight.ShowView(_mlView, False)
    EndIf
    PushDashboardState()
EndEvent

; One latent path request at a time. The native travel tick remains able to stop a walk
; while the engine is pathing. Negative tickets are movement interruptions, never paths.
Event OnGuideStep(String eventName, String strArg, Float numArg, Form sender)
    Actor guide = sender as Actor
    Int ticket = numArg as Int
    If !guide || !IntelEngine_API.GuideFollowCurrent(guide, ticket)
        Return
    EndIf
    If ticket < 0
        String reply = ShowChoice(guide.GetDisplayName(), "Auto-follow", "Stop following automatically and take control?", "Take control", "Keep following", "", 10.0, guide)
        IntelEngine_API.GuideFollowAnswer(guide, ticket, reply == "Keep following")
        Return
    EndIf
    Actor player = Game.GetPlayer()
    ObjectReference goal = IntelEngine_API.GuideFollowTarget(guide, ticket)
    If goal && player && !player.IsInCombat() && !guide.IsInCombat()
        ; Skyrim accepts a normalized path speed. Values above 1 can strand
        ; the player at the exit with an active path and no movement.
        Float pace = 0.65
        If strArg == "run" || (strArg == "" && player.GetDistance(goal) > 450.0)
            pace = 1.0
        EndIf
        If IntelEngine_API.GuideFollowCurrent(guide, ticket)
            player.PathToReference(goal, pace)
        EndIf
    EndIf
    IntelEngine_API.GuideFollowAnswer(guide, ticket, false)
EndEvent

Event OnDashboardErrand(String eventName, String strArg, Float numArg, Form sender)
    Actor courier = sender as Actor
    Int ticket = numArg as Int
    ; A negative event ticket marks a spoken acceptance. The native ledger stores only positive
    ; tickets and rechecks the order, companion, stage and original item after the line finishes.
    If courier && ticket < 0
        ticket = 0 - ticket
        LetFinishSpeaking(courier)
        ; Only spoken orders need the task window. Dashboard orders have already been reviewed.
        String terms = IntelEngine_API.ErrandTerms(courier, ticket)
        If terms == ""
            Return
        EndIf
        Int answer = ShowTaskConfirmationForAction(courier, terms, "ItemErrand", "SkyrimNet dialogue action")
        If answer != 0
            IntelEngine_API.ErrandStop(courier, ticket)
            If answer == 1
                ToldNotNow(courier, "go on that errand")
            EndIf
            Return
        EndIf
        If IntelEngine_API.ErrandTerms(courier, ticket) == ""
            Return
        EndIf
    EndIf
    If courier && ticket > 0 && Travel
        If !Travel.StartErrand(courier, ticket, strArg)
            IntelEngine_API.ErrandStop(courier, ticket)
            NotifyPlayer("Cannot send " + courier.GetDisplayName() + " right now.")
        EndIf
        PushDashboardState()
    EndIf
EndEvent

Event OnDashboardRefresh(String eventName, String strArg, Float numArg, Form sender)
    PushDashboardState()
EndEvent

Event OnDashboardFindPerson(String eventName, String strArg, Float numArg, Form sender)
    IntelEngine_FindPerson finder = Quest.GetQuest("IntelEngine_FindPerson") as IntelEngine_FindPerson
    Actor who = sender as Actor
    If finder && who
        finder.SetTracking(who, numArg == 1.0)
        If strArg == "aid" && numArg == 1.0
            finder.BeginAid(who)
        EndIf
    EndIf
    PushDashboardState()
EndEvent

Event OnSkyrimNetPluginConfigSaved(String eventName, String strArg, Float numArg, Form sender)
    If strArg == "IntelEngine"
        IntelEngine.ReloadDashboardConfig()
        ApplyPluginSettings()
    EndIf
EndEvent

Event OnDashboardCancelTask(String eventName, String strArg, Float numArg, Form sender)
    Int slot = numArg as Int
    If slot >= 0 && slot < MAX_SLOTS
        Actor agent = GetAgentAlias(slot).GetActorReference()
        If agent != None && CancelCurrentTask(agent, true)
            DebugMsg("Dashboard: Cancelling task in slot " + slot + " for " + agent.GetDisplayName())
            NotifyPlayer(agent.GetDisplayName() + "'s task cancelled.")
            PushDashboardState()
        EndIf
    EndIf
EndEvent

Event OnDashboardCancelQuest(String eventName, String strArg, Float numArg, Form sender)
    If StoryEngine != None && StoryEngine.QuestActive
        DebugMsg("Dashboard: Cancelling active quest")
        Actor courier = StoryEngine.ActiveStoryNPC
        If courier != None
            Int courierSlot = FindSlotByAgent(courier)
            If courierSlot >= 0
                ClearSlotRestoreFollower(courierSlot, courier)
            EndIf
        EndIf
        StoryEngine.CleanupQuest()
        StoryEngine.CleanupStoryDispatch()
        PushDashboardState()
    EndIf
EndEvent

Event OnDashboardRemovePackages(String eventName, String strArg, Float numArg, Form sender)
    Int formId = IntelEngine.ParseFormID(strArg)
    If formId == 0
        Return
    EndIf
    Actor npc = Game.GetFormEx(formId) as Actor
    If npc != None
        DebugMsg("Dashboard: Removing packages from " + npc.GetDisplayName())
        ; A temporary outing follow has no travel slot. End only the follow we lent this actor.
        IntelEngine_Quests keeper = Quest.GetQuest("IntelEngine_QuestKeeper") as IntelEngine_Quests
        If keeper != None && (StorageUtil.GetFormValue(npc, "Intel_OutingPackage") != None || StorageUtil.FormListFind(keeper, "Intel_OutingFollows", npc) >= 0)
            keeper.TaskTakesOver(npc)
        EndIf
        ; Clear the slot they are in: their own, or, for the one who is fetched or escorted, their agent's (as long
        ; as that task lives its handler puts the package back on them, and the row stayed at "Removing..." for good).
        Int slot = FindSlotByAgent(npc)
        If slot < 0
            slot = FindSlotByActor(npc)
        EndIf
        If slot >= 0
            ClearSlot(slot)
        EndIf
        ; And whatever is still on them without a slot (a slot left half finished, a walk home): packages, linked
        ; refs, the task's keys.
        ReleaseAgent(npc, -1)
        ; Clean up story/social dispatch if this NPC was the active dispatch target
        If StoryEngine.ActiveStoryNPC == npc
            StoryEngine.CleanupStoryDispatch()
        EndIf
        If StoryEngine.NPCSocialTraveler == npc
            StoryEngine.CleanupNPCSocialDispatch()
        EndIf
        ; Also clear linked ref in case it's driving a sandbox location
        PO3_SKSEFunctions.SetLinkedRef(npc, None, IntelEngine_TravelTarget)
        ; Wait for engine to process the package removal before re-scanning
        Utility.Wait(0.5)
        PushDashboardState()
    EndIf
EndEvent

Event OnDashboardCancelSchedule(String eventName, String strArg, Float numArg, Form sender)
    Int slot = numArg as Int
    If slot >= 1000000
        If Schedule && IntelEngine_API.UnsignedCancel(slot)
            Schedule.ReleaseUnsigned(slot - 1000000)
            NotifyPlayer("Meeting from the letter cancelled.")
            PushDashboardState()
        EndIf
        Return
    EndIf
    If Schedule
        ; B3: one who waits at their meeting without a task slot has no row among the tasks: their meeting's row is
        ; where the player calls them off, so cancelling it ends the wait too (Schedule.CancelRow).
        Actor waiting = Schedule.GetScheduleActor(slot)
        If Schedule.CancelRow(slot) && waiting != None
            NotifyPlayer(waiting.GetDisplayName() + "'s task cancelled.")
        EndIf
        DebugMsg("Dashboard: Cancelled scheduled task in slot " + slot)
        PushDashboardState()
    EndIf
EndEvent

Event OnDashboardToggleStory(String eventName, String strArg, Float numArg, Form sender)
    If !StoryEngine
        Return
    EndIf
    Bool enabled = numArg > 0.5
    DebugMsg("Dashboard: Toggle story type " + strArg + " = " + enabled)
    If strArg == "seek_player"
        StoryEngine.TypeSeekPlayerEnabled = enabled
    ElseIf strArg == "informant"
        StoryEngine.TypeInformantEnabled = enabled
    ElseIf strArg == "road_encounter"
        StoryEngine.TypeRoadEncounterEnabled = enabled
    ElseIf strArg == "ambush"
        StoryEngine.TypeAmbushEnabled = enabled
    ElseIf strArg == "faction_ambush"
        StoryEngine.TypeFactionAmbushEnabled = enabled
    ElseIf strArg == "stalker"
        StoryEngine.TypeStalkerEnabled = enabled
    ElseIf strArg == "message"
        StoryEngine.TypeMessageEnabled = enabled
    ElseIf strArg == "quest"
        StoryEngine.TypeQuestEnabled = enabled
    ElseIf strArg == "npc_interaction"
        StoryEngine.TypeNPCInteractionEnabled = enabled
    ElseIf strArg == "npc_gossip"
        StoryEngine.TypeNPCGossipEnabled = enabled
    EndIf
    PushDashboardState()
    SyncSettingsToPluginConfig()
EndEvent

Event OnDashboardSetting(String eventName, String strArg, Float numArg, Form sender)
    DebugMsg("Dashboard: Setting " + strArg + " = " + numArg)

    ; Use centralized setters (same ones MCM calls) for single source of truth
    If strArg == "debugMode"
        SetSettingBool("Intel_MCM_DebugMode", numArg > 0.5)
    ElseIf strArg == "storyEnabled"
        SetStoryEnabled(numArg > 0.5)
    ElseIf strArg == "storyInterval"
        SetStoryInterval(numArg)
    ElseIf strArg == "storyCooldown"
        SetStoryCooldown(numArg)
    ElseIf strArg == "maxTasks"
        SetMaxTasks(numArg as Int)
    ElseIf strArg == "releaseDistance"
        SetReleaseDistance(numArg)
    ElseIf strArg == "livingWorldLevel" || strArg == "livingWorldInterruptions" || strArg == "livingWorldQuestNpcs" || \
           strArg == "livingWorldPacing" || strArg == "livingWorldWaitDays" || strArg == "livingWorldLifeDays" || \
           strArg == "livingWorldSkippedTime" || strArg == "livingWorldTitleStories" || strArg == "livingWorldGreetings" || \
           strArg == "livingWorldHomedStay" || strArg == "livingWorldRealDeaths" || strArg == "livingWorldRetainersStay" || \
           strArg == "livingWorldVisitTension" || strArg == "livingWorldCourtship" || strArg == "livingWorldTitleShare"
        If StoryEngine
            StoryEngine.SetLivingWorldSetting(strArg, numArg)
        EndIf
    ElseIf strArg == "longAbsenceDays"
        If StoryEngine
            StoryEngine.LongAbsenceDaysConfig = numArg
        EndIf
    ElseIf strArg == "maxTravelDays"
        If StoryEngine
            StoryEngine.MaxTravelDaysConfig = numArg
        EndIf
    ElseIf strArg == "allowStuckTeleport"
        If StoryEngine
            StoryEngine.AllowStuckTeleport = numArg > 0.5
        EndIf
    ElseIf strArg == "choiceAnswerMode"
        If StoryEngine
            Int answerBy = numArg as Int
            If answerBy != 1
                answerBy = 0
            EndIf
            StoryEngine.ChoiceAnswerMode = answerBy
        EndIf
    ElseIf strArg == "dangerZonePolicy"
        SetDangerZonePolicy(numArg as Int)
    ElseIf strArg == "playerHomePolicy"
        SetPlayerHomePolicy(numArg as Int)
    ElseIf strArg == "holdPolicySeekPlayer"
        SetHoldRestrictionPolicy("seek_player", numArg as Int)
    ElseIf strArg == "holdPolicyInformant"
        SetHoldRestrictionPolicy("informant", numArg as Int)
    ElseIf strArg == "holdPolicyRoadEncounter"
        SetHoldRestrictionPolicy("road_encounter", numArg as Int)
    ElseIf strArg == "holdPolicyAmbush"
        SetHoldRestrictionPolicy("ambush", numArg as Int)
    ElseIf strArg == "holdPolicyStalker"
        SetHoldRestrictionPolicy("stalker", numArg as Int)
    ElseIf strArg == "holdPolicyMessage"
        SetHoldRestrictionPolicy("message", numArg as Int)
    ElseIf strArg == "holdPolicyQuest"
        SetHoldRestrictionPolicy("quest", numArg as Int)
    ElseIf strArg == "npc_interaction"
        If StoryEngine
            StoryEngine.TypeNPCInteractionEnabled = numArg > 0.5
        EndIf
    ElseIf strArg == "npc_gossip"
        If StoryEngine
            StoryEngine.TypeNPCGossipEnabled = numArg > 0.5
        EndIf
    ElseIf strArg == "npcTickEnabled"
        If StoryEngine
            StoryEngine.NPCTickEnabled = numArg > 0.5
        EndIf
    ElseIf strArg == "npcTickInterval"
        If StoryEngine
            StoryEngine.NPCTickIntervalHours = numArg
        EndIf
    ElseIf strArg == "npcSocialCooldown"
        If StoryEngine
            StoryEngine.NPCSocialCooldownHours = numArg
        EndIf
    ElseIf strArg == "reportBack"
        StorageUtil.SetIntValue(Game.GetPlayer(), "Intel_DeliveryReportBack", numArg as Int)
    ElseIf strArg == "questCombat"
        If StoryEngine
            StoryEngine.QuestSubTypeCombatEnabled = numArg > 0.5
        EndIf
    ElseIf strArg == "questRescue"
        If StoryEngine
            StoryEngine.QuestSubTypeRescueEnabled = numArg > 0.5
        EndIf
    ElseIf strArg == "questFindItem"
        If StoryEngine
            StoryEngine.QuestSubTypeFindItemEnabled = numArg > 0.5
        EndIf
    ElseIf strArg == "questFactionCombat"
        If StoryEngine
            StoryEngine.QuestSubTypeFactionCombatEnabled = numArg > 0.5
        EndIf
    ElseIf strArg == "questFactionRescue"
        If StoryEngine
            StoryEngine.QuestSubTypeFactionRescueEnabled = numArg > 0.5
        EndIf
    ElseIf strArg == "questFactionBattle"
        If StoryEngine
            StoryEngine.QuestSubTypeFactionBattleEnabled = numArg > 0.5
        EndIf
    ElseIf strArg == "taskConfirmPrompt"
        StorageUtil.SetIntValue(Game.GetPlayer(), "Intel_TaskConfirmPrompt", numArg as Int)
    ElseIf strArg == "confirmItemErrand"
        SetItemConfirmation(numArg as Int)
    ElseIf strArg == "confirmGoToLocation"
        If StoryEngine
            StoryEngine.ConfirmGoToLocation = numArg as Int
        EndIf
    ElseIf strArg == "confirmDeliverMessage"
        If StoryEngine
            StoryEngine.ConfirmDeliverMessage = numArg as Int
        EndIf
    ElseIf strArg == "confirmFetchPerson"
        If StoryEngine
            StoryEngine.ConfirmFetchPerson = numArg as Int
        EndIf
    ElseIf strArg == "confirmEscortTarget"
        If StoryEngine
            StoryEngine.ConfirmEscortTarget = numArg as Int
        EndIf
    ElseIf strArg == "confirmSearchForActor"
        If StoryEngine
            StoryEngine.ConfirmSearchForActor = numArg as Int
        EndIf
    ElseIf strArg == "confirmScheduleMeeting"
        If StoryEngine
            StoryEngine.ConfirmScheduleMeeting = numArg as Int
        EndIf
    ElseIf strArg == "confirmScheduleFetch"
        If StoryEngine
            StoryEngine.ConfirmScheduleFetch = numArg as Int
        EndIf
    ElseIf strArg == "confirmScheduleDelivery"
        If StoryEngine
            StoryEngine.ConfirmScheduleDelivery = numArg as Int
        EndIf
    ElseIf strArg == "skipFollowerGoToLocation"
        If StoryEngine
            StoryEngine.SkipFollowerGoToLocation = numArg > 0.5
        EndIf
    ElseIf strArg == "skipFollowerDeliverMessage"
        If StoryEngine
            StoryEngine.SkipFollowerDeliverMessage = numArg > 0.5
        EndIf
    ElseIf strArg == "skipFollowerFetchPerson"
        If StoryEngine
            StoryEngine.SkipFollowerFetchPerson = numArg > 0.5
        EndIf
    ElseIf strArg == "skipFollowerEscortTarget"
        If StoryEngine
            StoryEngine.SkipFollowerEscortTarget = numArg > 0.5
        EndIf
    ElseIf strArg == "skipFollowerSearchForActor"
        If StoryEngine
            StoryEngine.SkipFollowerSearchForActor = numArg > 0.5
        EndIf
    ElseIf strArg == "skipFollowerScheduleFetch"
        If StoryEngine
            StoryEngine.SkipFollowerScheduleFetch = numArg > 0.5
        EndIf
    ElseIf strArg == "skipFollowerScheduleDelivery"
        If StoryEngine
            StoryEngine.SkipFollowerScheduleDelivery = numArg > 0.5
        EndIf
    ElseIf strArg == "skipFollowerScheduleMeeting"
        If StoryEngine
            StoryEngine.SkipFollowerScheduleMeeting = numArg > 0.5
        EndIf
    ElseIf strArg == "autoBioEnabled"
        If StoryEngine
            StoryEngine.AutoBioEnabled = numArg > 0.5
            IntelEngine.SetAutoBioEnabled(numArg > 0.5)
        EndIf
    ElseIf strArg == "autoBioThreshold"
        If StoryEngine
            StoryEngine.AutoBioThreshold = numArg as Int
            IntelEngine.SetAutoBioThreshold(numArg as Int)
        EndIf
    ElseIf strArg == "defaultWaitHours"
        SetSettingFloat("Intel_MCM_DefaultWaitHours", numArg)
    ElseIf strArg == "meetingTimeoutHours"
        StorageUtil.SetFloatValue(Game.GetPlayer(), "Intel_MeetingTimeoutHours", numArg)
    ElseIf strArg == "meetingGracePeriod"
        MeetingGracePeriod = numArg
    ElseIf strArg == "questTimeoutDays"
        If StoryEngine
            StoryEngine.QUEST_EXPIRY_DAYS = numArg
        EndIf
    ElseIf strArg == "questAllowVictimDeath"
        If StoryEngine
            StoryEngine.QuestAllowVictimDeath = numArg > 0.5
        EndIf
    EndIf
    ; No PushDashboardState() — React updates optimistically
    SyncSettingsToPluginConfig()
EndEvent

Bool Function DirectorCanDispatch(Actor npc, Bool storyDispatch = false, Actor replacing = None)
    ; Include aliases retained during task completion, not just nonzero slot states.
    Int slot = 0
    While slot < MAX_SLOTS
        ReferenceAlias taskAlias = GetAgentAlias(slot)
        If taskAlias && taskAlias.GetActorReference() == npc && npc != replacing
            NotifyPlayer(npc.GetDisplayName() + " is already busy (" + IntelEngine.FriendlyKey(SlotTaskTypes[slot]) + "). Cancel it first.")
            Return false
        EndIf
        slot += 1
    EndWhile
    ; Also while an arrival is being handled (IsActive is already false then, the NPC still held): a dispatch
    ; from the dashboard in that moment started a second story on top of the one being finished.
    If storyDispatch && StoryEngine && (StoryEngine.IsActive || StoryEngine.ArrivalHandling) && (!replacing || StoryEngine.ActiveStoryNPC != replacing)
        Actor activeNPC = StoryEngine.ActiveStoryNPC
        String activeName = "an unknown NPC"
        If activeNPC
            activeName = activeNPC.GetDisplayName()
        EndIf
        NotifyPlayer("Story engine is busy with " + activeName + " (" + IntelEngine.FriendlyKey(StoryEngine.ActiveStoryType) + "). Cancel it first.")
        Return false
    EndIf
    Return true
EndFunction

; =============================================================================
; DIRECTOR MODE: Story Dispatch
; =============================================================================
Function SayNotSent(Actor npc)
    {An order from the dashboard to send someone to the player did not go out: said on screen, with the reason. (Not
    when they were turned away at the player's own door: that was the player's answer.)}
    String why = StoryEngine.LastDispatchRefusal()
    If why == "agent"
        NotifyPlayer(npc.GetDisplayName() + " cannot be sent now: a driver or ferryman, or held by a scene or a quest.")
    ElseIf why == "slots"
        NotifyPlayer(npc.GetDisplayName() + " cannot be sent now: no free task slot.")
    ElseIf why == "approach"
        NotifyPlayer(npc.GetDisplayName() + " cannot be sent now: another visitor is on the way to you, or it is about the hour of your wedding.")
    EndIf
    DebugMsg("Director: " + npc.GetDisplayName() + " did not set out (" + why + ")")
EndFunction

String Function UntagName(String name)
    Int tagAt = StringUtil.Find(name, " [")
    If tagAt > 0
        Return StringUtil.Substring(name, 0, tagAt)
    EndIf
    Return name
EndFunction

String Function ReplaceText(String text, String what, String with)
    ; Whole-word, case-insensitive: "Ria" must not hit "Riften" or "Victoria". In the DLL since 4.0: the loop below
    ; asks StringUtil.IsLetter, which knows ASCII only, so in a Russian game every byte of a letter was a word
    ; boundary and a name was replaced in the middle of its declined form.
    Return IntelEngine.ReplaceWholeWord(text, what, with)
EndFunction

String Function ReplaceTextAscii(String text, String what, String with)
    ; (the loop as it was, kept for reference and for the bytecode checks that model it)
    String result = ""
    Int len = StringUtil.GetLength(what)
    Int total = StringUtil.GetLength(text)
    Int copied = 0
    Int at = StringUtil.Find(text, what)
    While at >= 0 && len > 0
        Int rest = at + len
        If (at == 0 || !StringUtil.IsLetter(StringUtil.GetNthChar(text, at - 1))) && (rest >= total || !StringUtil.IsLetter(StringUtil.GetNthChar(text, rest)))
            If at > copied
                result += StringUtil.Substring(text, copied, at - copied)
            EndIf
            result += with
            copied = rest
        EndIf
        at = StringUtil.Find(text, what, at + 1)
    EndWhile
    If copied < total
        result += StringUtil.Substring(text, copied)
    EndIf
    Return result
EndFunction

String Function InformantRumor(String subject, String rumor, String gossip)
    {The checked rumor sentence. Legacy responses without "rumor" get subject + gossip phrase.}
    If rumor != "" || gossip == ""
        Return rumor
    EndIf
    ; Not without a subject: the gossip then began with a blank ("told X a rumor:  heard ..."), in the line
    ; and in what both NPCs remember (the repository's own typed-event check has failed on this since fix 84).
    If subject != "" && !IntelEngine.TextMentionsName(gossip, UntagName(subject)) ; whole words, and the name in whatever form its language puts it
        gossip = subject + " " + gossip
    EndIf
    Return gossip
EndFunction

String Function DropLead(String text, String lead)
    ; Papyrus Find is case-insensitive.
    If StringUtil.Find(text, lead) == 0
        Return StringUtil.Substring(text, StringUtil.GetLength(lead))
    EndIf
    Return text
EndFunction

String Function InformantLead(String informant, String rumor, Bool wantSender)
    {Rumors are the gossip itself. Drops a leading "<informant> heard/overheard/saw/was told/learned that" and a
    trailing period. wantSender=false: the cleaned rumor; true: Y of "<informant> heard from Y that", else "".}
    String name = UntagName(informant) + " "
    Int sp = StringUtil.Find(name, " ")
    If StringUtil.Find(rumor, name) != 0 && sp < StringUtil.GetLength(name) - 1 ; first-name-only lead
        name = StringUtil.Substring(name, 0, sp + 1)
    EndIf
    String rest = rumor
    String teller = ""
    If StringUtil.Find(rumor, name) == 0
        rest = StringUtil.Substring(rumor, StringUtil.GetLength(name))
        String afterName = rest
        If StringUtil.Find(rest, "heard from ") == 0
            Int at = StringUtil.Find(rest, " that ")
            If at > 11
                teller = StringUtil.Substring(rest, 11, at - 11)
                rest = StringUtil.Substring(rest, at + 6)
            EndIf
        Else
            rest = DropLead(DropLead(DropLead(DropLead(DropLead(rest, "overheard that "), "heard that "), "saw that "), "was told that "), "learned that ")
        EndIf
        If rest == "" || rest == afterName ; no lead phrase matched: the name is part of the gossip
            rest = rumor
        EndIf
    EndIf
    Int last = StringUtil.GetLength(rest) - 1
    If last > 0 && StringUtil.GetNthChar(rest, last) == "."
        rest = StringUtil.Substring(rest, 0, last)
    EndIf
    If wantSender
        Return teller
    EndIf
    Return rest
EndFunction

String Function InformantRejection(String subject, String rumor)
    {Same checks as C++ InformantRumorRejection; "" = accepted.}
    String name = UntagName(subject)
    If rumor == ""
        Return "rumor is empty"
    ElseIf name == ""
        Return "subject is empty"
    ElseIf !IntelEngine.TextMentionsName(rumor, name) ; whole words, in whatever form the language puts the name, like the C++ check
        Return "rumor does not name the subject"
    EndIf
    Int sp = 0 ; first word ends at " ,.;:" like the C++ check
    While sp < StringUtil.GetLength(rumor) && StringUtil.Find(" ,.;:", StringUtil.GetNthChar(rumor, sp)) < 0
        sp += 1
    EndWhile
    String first = StringUtil.Substring(rumor, 0, sp)
    ; Ordinary openings that happen to end in "ing" pass (same list as the C++ check): the rule is for
    ; "Hearing that ...", and it also refused "During the feast, Nazeem ..." and "King Torygg ...".
    If sp > 3 && StringUtil.Substring(first, sp - 3) == "ing" && StringUtil.Find(name, first) != 0 \
        && StringUtil.Find("|during|something|nothing|anything|everything|king|morning|evening|spring|", "|" + first + "|") < 0
        Return "rumor starts with an -ing word"
    EndIf
    Return ""
EndFunction

String Function FormatInformantFact(String subject, String rumor, String sender, String informant)
    ; The informant's own name inside the rumor becomes "me"/"my"; a rumor about the informant themself is first person.
    String own = UntagName(informant) + " "
    If StringUtil.Find(rumor, own) == 0
        Return "I " + ReplaceText(ReplaceText(StringUtil.Substring(rumor, StringUtil.GetLength(own)), UntagName(informant) + "'s", "my"), UntagName(informant), "me")
    EndIf
    rumor = ReplaceText(ReplaceText(rumor, UntagName(informant) + "'s", "my"), UntagName(informant), "me")
    If sender == ""
        Return "saw that " + rumor
    ElseIf UntagName(sender) == UntagName(subject)
        Return sender + " told me that " + rumor
    EndIf
    Return "heard from " + sender + " that " + rumor
EndFunction

Function SetInformantTopic(Actor npc, String subject)
    {Short topic for Current Task ("speaking with X about <topic>"); none when the subject is empty or the informant; cleared by ReleaseLinger.}
    String subj = UntagName(subject)
    If subj == "" || subj == UntagName(npc.GetDisplayName())
        StorageUtil.UnsetStringValue(npc, "Intel_ArrivalTopic")
        Return
    EndIf
    StorageUtil.SetStringValue(npc, "Intel_ArrivalTopic", subj)
EndFunction

String Function InformantNarration(String npcName, String playerName, String sender, String rumor)
    If StringUtil.Find(rumor, UntagName(npcName) + " ") == 0
        Return npcName + " came to tell " + playerName + ": " + rumor
    EndIf
    If sender == ""
        Return npcName + " came to tell " + playerName + " what they saw: " + rumor
    EndIf
    Return npcName + " came to tell " + playerName + " what " + sender + " told them: " + rumor
EndFunction
Event OnDashboardDispatchStory(String eventName, String strArg, Float numArg, Form sender)
    ; strArg = full JSON payload (race-safe: no shared state between C++ and Papyrus)
    String storyType = IntelEngine.StoryResponseGetField(strArg, "storyType")
    String npcName = IntelEngine.StoryResponseGetField(strArg, "npcName")
    String narration = IntelEngine.StoryResponseGetField(strArg, "narration")
    String response = IntelEngine.StoryResponseGetField(strArg, "response")

    Actor npc = IntelEngine.ResolveDirectorActor(npcName)
    If !npc || npc.IsDead() || npc.IsDisabled()
        DebugMsg("Director: Could not find NPC '" + npcName + "' for story dispatch")
        NotifyPlayer(IntelEngine.GetDirectorFailureMessage(npcName))
        Return
    EndIf
    If narration == "" && storyType != "informant"
        DebugMsg("Director: Empty narration, aborting")
        NotifyPlayer("Story dispatch refused: narration is empty.")
        Return
    EndIf
    If !StoryEngine
        DebugMsg("Director: StoryEngine not available")
        NotifyPlayer("Story dispatch refused: StoryEngine is unavailable.")
        Return
    EndIf
    If storyType == "informant"
        String badSubject = StoryEngine.ExtractJsonField(response, "subject")
        String badWhy = InformantRejection(badSubject, InformantRumor(badSubject, StoryEngine.ExtractJsonField(response, "rumor"), StoryEngine.ExtractJsonField(response, "gossip")))
        If badWhy != ""
            DebugMsg("Director: informant refused (" + badWhy + "): subject='" + badSubject + "'")
            NotifyPlayer("Informant dispatch refused: " + badWhy + ".")
            Return
        EndIf
    EndIf
    Actor replacing = None
    If StoryEngine.IsActive && IntelEngine.StoryResponseGetField(strArg, "replaceGeneration") == StoryEngine.DispatchGeneration as String
        replacing = StoryEngine.ActiveStoryNPC
    EndIf
    If !DirectorCanDispatch(npc, true, replacing)
        Return
    EndIf
    If replacing
        If (storyType != "seek_player" && storyType != "informant" && storyType != "ambush" && storyType != "stalker" && storyType != "quest" && storyType != "message" && storyType != "road_encounter") || \
            (storyType == "message" && StoryEngine.ExtractJsonField(response, "msgContent") == "") || (storyType == "informant" && (StoryEngine.ExtractJsonField(response, "subject") == "" || InformantRumor(StoryEngine.ExtractJsonField(response, "subject"), StoryEngine.ExtractJsonField(response, "rumor"), StoryEngine.ExtractJsonField(response, "gossip")) == ""))
            NotifyPlayer("Story replacement refused: unknown type or missing message content / informant subject and gossip.")
            Return
        EndIf
        CancelCurrentTask(replacing, true)
        If StoryEngine.ActiveStoryNPC == replacing
            RemoveIntelPackages(replacing)
            ClearLinkedRefs(replacing)
            ClearSlotRestoreFollower(-1, replacing)
            StoryEngine.CleanupStoryDispatch()
        EndIf
        If StoryEngine.IsActive || FindSlotByAgent(replacing) >= 0
            NotifyPlayer("Story replacement refused: previous story or task is still active after cancellation.")
            Return
        EndIf
    EndIf

    DebugMsg("Director: Dispatching " + storyType + " with " + npc.GetDisplayName() + " - " + narration)


    ; Route through StoryEngine's actual type handlers (identical to automatic dispatch)
    ; Director skips cooldown/MCM checks intentionally — it's a manual DM override
    Int g = StoryEngine.DispatchGeneration
    ; 4.0: a moment the player gets all the same, counted for the living world's pacing and rotation. Someone sent
    ; straight to the player (seek_player, informant) is counted once they have really set out: the order was counted
    ; before it was tried, and when it did not go out it had cost the pacing a moment and said nothing on screen.
    If storyType != "seek_player" && storyType != "informant"
        IntelEngine.LivingWorldMomentDispatched(npc, storyType)
    EndIf
    If storyType == "seek_player"
        String seekFact = narration
        If StringUtil.Find(narration, Game.GetPlayer().GetDisplayName()) < 0
            seekFact = "set out to find " + Game.GetPlayer().GetDisplayName() + " -- " + narration
        EndIf
        StoryEngine.ActiveStoryType = storyType
        If StoryEngine.DispatchToTarget(npc, Game.GetPlayer(), narration, "story", "Director")
            ; What they know of it is theirs once they have set out: it was told them before the order was tried,
            ; and a carriage driver who was never sent "had set out to find" the player.
            InjectFact(npc, seekFact)
            IntelEngine.LivingWorldMomentDispatched(npc, storyType)
        Else
            SayNotSent(npc)
        EndIf

    ElseIf storyType == "informant"
        String fSubject = StoryEngine.ExtractJsonField(response, "subject")
        String fRumor = InformantRumor(fSubject, StoryEngine.ExtractJsonField(response, "rumor"), StoryEngine.ExtractJsonField(response, "gossip"))
        String fSender = StoryEngine.ExtractJsonField(response, "sender")
        If fSubject != "" && fRumor != ""
            If fSender == ""
                fSender = InformantLead(npc.GetDisplayName(), fRumor, true)
            EndIf
            fRumor = InformantLead(npc.GetDisplayName(), fRumor, false)
            narration = InformantNarration(npc.GetDisplayName(), Game.GetPlayer().GetDisplayName(), fSender, fRumor)
        EndIf
        StoryEngine.ActiveStoryType = "informant"
        SetInformantTopic(npc, fSubject)
        If StoryEngine.DispatchToTarget(npc, Game.GetPlayer(), narration, "story", "Director")
            If fSubject != "" && fRumor != ""
                InjectFact(npc, FormatInformantFact(fSubject, fRumor, fSender, npc.GetDisplayName()))
            EndIf
            IntelEngine.LivingWorldMomentDispatched(npc, storyType)
        Else
            SayNotSent(npc)
        EndIf

    ElseIf storyType == "ambush" || storyType == "stalker"
        StoryEngine.HandleAmbushStalkerDispatch(npc, narration, response, storyType, "Director")

    ElseIf storyType == "quest"
        StoryEngine.HandleQuestDispatch(npc, narration, response, true, "Director")
        ; A quest asked for here that does not go out says why (it went to the log alone: a rescue with the victim,
        ; place and enemy chosen on this page was turned into a story of the giver's town, or into nothing, unsaid).
        If !(StoryEngine.IsActive && StoryEngine.DispatchGeneration != g) && StoryEngine.LastQuestRefusal() != ""
            NotifyPlayer("Quest dispatch refused: " + StoryEngine.LastQuestRefusal() + ".")
        EndIf

    ElseIf storyType == "message"
        StoryEngine.HandleMessageDispatch(npc, narration, response, "Director")

    ElseIf storyType == "road_encounter"
        StoryEngine.PlaceRoadEncounter(npc, narration, StoryEngine.ExtractJsonField(response, "destination"))

    Else
        DebugMsg("Director: unknown story type '" + storyType + "'")
    EndIf
    If StoryEngine.IsActive && StoryEngine.DispatchGeneration != g
        NotifyPlayer(StoryEngine.ActiveStoryNPC.GetDisplayName() + " sets out (" + IntelEngine.FriendlyKey(storyType) + ").")
    EndIf

    PushDashboardState()
EndEvent


; =============================================================================
; DIRECTOR MODE: NPC Social Dispatch
; =============================================================================
Event OnDashboardDispatchNpcSocial(String eventName, String strArg, Float numArg, Form sender)
    ; strArg = socialType (npc_interaction or npc_gossip)
    ; strArg = full JSON payload (race-safe: no shared state between C++ and Papyrus)
    String socialType = IntelEngine.StoryResponseGetField(strArg, "socialType")
    String npc1Name = IntelEngine.StoryResponseGetField(strArg, "npc1Name")
    String npc2Name = IntelEngine.StoryResponseGetField(strArg, "npc2Name")
    String narration = IntelEngine.StoryResponseGetField(strArg, "narration")
    String response = IntelEngine.StoryResponseGetField(strArg, "response")

    Actor npc1 = IntelEngine.ResolveDirectorActor(npc1Name)
    Actor npc2 = IntelEngine.ResolveDirectorActor(npc2Name)
    If !npc1 || npc1.IsDead() || npc1.IsDisabled()
        DebugMsg("Director: Could not find NPC 1 '" + npc1Name + "' for social dispatch")
        NotifyPlayer(IntelEngine.GetDirectorFailureMessage(npc1Name))
        Return
    EndIf
    If !npc2 || npc2.IsDead() || npc2.IsDisabled()
        DebugMsg("Director: Could not find NPC 2 '" + npc2Name + "' for social dispatch")
        NotifyPlayer(IntelEngine.GetDirectorFailureMessage(npc2Name))
        Return
    EndIf
    If npc1 == npc2 || (socialType != "npc_interaction" && socialType != "npc_gossip")
        NotifyPlayer("Choose two different people for a conversation or rumor.")
        Return
    EndIf
    Actor replacing = None
    If StoryEngine && StoryEngine.IsNPCStoryActive && IntelEngine.StoryResponseGetField(strArg, "replaceGeneration") == StoryEngine.NPCSocialGeneration as String
        replacing = StoryEngine.NPCSocialTraveler
    EndIf
    If narration == "" || (socialType != "npc_interaction" && socialType != "npc_gossip") || npc1 == npc2 || !StoryEngine
        NotifyPlayer("Social dispatch refused: missing narration, invalid type, identical NPCs, or unavailable StoryEngine.")
        Return
    EndIf
    If !DirectorCanDispatch(npc1, false, replacing) || !DirectorCanDispatch(npc2, false, replacing)
        Return
    EndIf
    If StoryEngine.IsNPCStoryActive && !replacing
        NotifyPlayer("Social replacement refused: active trip changed; refresh and confirm replacement.")
        Return
    EndIf
    String fact1 = ""
    String fact2 = ""
    String gossip = ""
    If socialType == "npc_interaction"
        fact1 = StoryEngine.ExtractJsonField(response, "fact1")
        fact2 = StoryEngine.ExtractJsonField(response, "fact2")
    ElseIf socialType == "npc_gossip"
        gossip = InformantRumor(StoryEngine.ExtractJsonField(response, "subject"), "", StoryEngine.ExtractJsonField(response, "gossip"))
        If gossip == "" || IntelEngine_Speech.NamedIn(npc2, gossip)
            NotifyPlayer("Choose news the other person can actually receive.")
            Return
        EndIf
        If IntelEngine_Speech.GossipRepeat(npc1, npc2, gossip)
            NotifyPlayer("These two have already exchanged this news.")
            PushDashboardState()
            Return
        EndIf
    EndIf

    ; Validate the replacement before releasing any current traveler. A faraway pair is not
    ; an off-screen meeting. A positive distance alone cannot establish a shared interior either.
    Float dist = npc1.GetDistance(npc2)
    Bool walking = dist > 200.0
    If dist <= 0.0 || dist >= 5000.0 || (!walking && !StoryEngine.SocialPairNear(npc1, npc2, 200.0))
        NotifyPlayer("These two cannot meet here. Choose people closer together.")
        Return
    EndIf
    If StoryEngine.SocialPlayerBusy(npc1, npc2) || InAPrivateScene(npc1) || InAPrivateScene(npc2) || (walking && !StoryEngine.SocialWalkerFree(npc1, replacing))
        NotifyPlayer("This conversation cannot start while a participant is occupied.")
        Return
    EndIf
    If !walking && (StoryEngine.SocialUnavailable(npc1) || StoryEngine.SocialUnavailable(npc2) || ((!npc1.Is3DLoaded() || !npc2.Is3DLoaded()) && !StoryEngine.CanSimulateSocial(npc1, npc2)))
        NotifyPlayer("These two cannot speak to each other right now.")
        Return
    EndIf
    If replacing
        Int oldSlot = FindSlotByAgent(replacing)
        If oldSlot < 0
            If walking && FindFreeAgentSlot() < 0
                NotifyPlayer("No room for another trip under the current task limit.")
                Return
            EndIf
        ElseIf SlotTaskTypes[oldSlot] != "npc_social"
            NotifyPlayer("This person has another task now.")
            Return
        ElseIf walking
            ; The player may have lowered the task limit while that trip was underway.
            Int used = 0
            Int index = 0
            Float now = Utility.GetCurrentRealTime()
            While index < MAX_SLOTS
                If index != oldSlot && (SlotStates[index] != 0 || SlotIsClaimed(index, now))
                    used += 1
                EndIf
                index += 1
            EndWhile
            If used >= TaskLimit()
                NotifyPlayer("No room for another trip under the current task limit.")
                Return
            EndIf
        EndIf
        If !StoryEngine.IsNPCStoryActive || StoryEngine.NPCSocialArrivalHandling || StoryEngine.NPCSocialTraveler != replacing || IntelEngine.StoryResponseGetField(strArg, "replaceGeneration") != StoryEngine.NPCSocialGeneration as String
            NotifyPlayer("Social trip changed. Refresh before replacing it.")
            Return
        EndIf
        StoryEngine.NPCSocialArrivalHandling = true
        If oldSlot < 0
            ; Restore a stranded traveler whose alias vanished. A finishing task still has
            ; its alias; a different task or a new role is never ours to clear.
            If StorageUtil.GetStringValue(replacing, "Intel_TaskType") != "npc_social" || !DirectorCanDispatch(replacing) || FindSlotByActor(replacing) >= 0
                StoryEngine.NPCSocialArrivalHandling = false
                NotifyPlayer("The previous trip no longer owns this person.")
                Return
            EndIf
        ElseIf !ClaimEnd(oldSlot, replacing, "npc_social")
            StoryEngine.NPCSocialArrivalHandling = false
            NotifyPlayer("Social trip is already ending. Refresh before replacing it.")
            Return
        EndIf
        StorageUtil.SetStringValue(replacing, "Intel_Result", "cancelled")
        If oldSlot < 0
            ReleaseAgent(replacing, -1)
        Else
            ClearSlotRestoreFollower(oldSlot, replacing)
        EndIf
        StoryEngine.ResetNPCSocialDispatchState()
    EndIf
    If StoryEngine.IsNPCStoryActive
        NotifyPlayer("Another social trip has started. Refresh before replacing it.")
        Return
    EndIf

    DebugMsg("Director: NPC Social " + socialType + " - " + npc1Name + " -> " + npc2Name + ": " + narration)
    Bool ok = true
    If walking
        ok = StoryEngine.DispatchNPCSocial(npc1, npc2, narration, socialType, npc1, npc2, fact1, fact2, gossip, "Director")
    ElseIf !StoryEngine.SocialPairNear(npc1, npc2, 200.0)
        NotifyPlayer("The pair moved apart before they could speak.")
        Return
    ElseIf npc1.Is3DLoaded() && npc2.Is3DLoaded()
        If StoryEngine.InNarrationRange(npc1) && StoryEngine.PerformVisibleInteraction(npc1, npc2, narration, socialType)
            StoryEngine.RecordNPCSocial(npc1, npc2, socialType, fact1, fact2, gossip, narration)
        ElseIf StoryEngine.SocialPlayerBusy(npc1, npc2) || StoryEngine.SocialUnavailable(npc1) || StoryEngine.SocialUnavailable(npc2) || !StoryEngine.SocialPairNear(npc1, npc2, 200.0) || !npc1.Is3DLoaded() || !npc2.Is3DLoaded()
            ; A manual request has no social cooldown to refund.
            NotifyPlayer("This conversation cannot start while a participant is occupied.")
            Return
        Else
            StoryEngine.HoldSocialScene(npc1, npc2, npc1, npc2, narration, socialType, fact1, fact2, gossip)
        EndIf
    ElseIf !StoryEngine.CanSimulateSocial(npc1, npc2)
        NotifyPlayer("These two cannot speak to each other right now.")
        Return
    Else
        ; They are together even though the player cannot see them.
        StoryEngine.RecordNPCSocial(npc1, npc2, socialType, fact1, fact2, gossip, narration)
        StoryEngine.AddRecentStoryEvent(socialType + ": " + npc1Name + " and " + npc2Name + " - " + narration)
    EndIf
    If ok
        NotifyPlayer(npc1Name + " and " + npc2Name + ": " + IntelEngine.FriendlyKey(socialType) + " started.")
    EndIf

    PushDashboardState()
EndEvent

; =============================================================================
; DIRECTOR MODE: Political Event Dispatch
; =============================================================================
Event OnDashboardDispatchPolitics(String eventName, String strArg, Float numArg, Form sender)
    ; strArg = fake Political DM response JSON (built by C++ from UI fields)
    ; Feed it directly to ProcessPoliticalDMResponse — same path as a real DM response
    DebugMsg("Director: Political event received - eventName=" + eventName + " strArg length=" + StringUtil.GetLength(strArg))
    If Politics
        DebugMsg("Director: Forwarding to Politics.OnPoliticalDMResponse")
        ; Director bypasses manifestation cooldown — player is manually triggering events
        IntelEngine.ResetManifestationCooldown()
        If Politics.OnPoliticalDMResponse(strArg, 1)
            String eventLabel = IntelEngine.StoryResponseGetField(strArg, "event_label")
            If eventLabel == ""
                eventLabel = IntelEngine.FriendlyKey(IntelEngine.StoryResponseGetField(strArg, "event_type"))
            EndIf
            NotifyPlayer("Political event: " + eventLabel + " between " + IntelEngine.StoryResponseGetField(strArg, "faction_a_label") + " and " + IntelEngine.StoryResponseGetField(strArg, "faction_b_label") + ".")
        Else
            ; A refusal (a war the war_allowed setting does not permit, a surrender without a war, a repeat)
            ; showed nothing at all: the dashboard said "Sent" and cleared the form.
            NotifyPlayer("Political event refused: " + IntelEngine.FriendlyKey(IntelEngine.StoryResponseGetField(strArg, "event_type")) + " between " + IntelEngine.StoryResponseGetField(strArg, "faction_a_label") + " and " + IntelEngine.StoryResponseGetField(strArg, "faction_b_label") + ". The reason is in the IntelEngine log.")
        EndIf
        DebugMsg("Director: Politics.OnPoliticalDMResponse returned")
    Else
        DebugMsg("Director: Politics script not available (property is None)")
    EndIf
    PushDashboardState()
EndEvent

; =============================================================================
; DIRECTOR MODE: Action Execution
; =============================================================================
Event OnQuestDesignResult(String eventName, String strArg, Float numArg, Form sender)
    NotifyPlayer(strArg)
EndEvent

Event OnScoutReport(String eventName, String strArg, Float numArg, Form sender)
    Actor scout = sender as Actor
    If scout && !scout.IsDead() && strArg != ""
        SendTaskNarration(scout, strArg, Game.GetPlayer())
    EndIf
EndEvent

Event OnDashboardExecuteAction(String eventName, String strArg, Float numArg, Form sender)
    ; strArg = full JSON payload, including exact decimal npcFormId
    String actionName = IntelEngine.StoryResponseGetField(strArg, "actionName")
    String formIdString = IntelEngine.StoryResponseGetField(strArg, "npcFormId")
    Int formId = IntelEngine.ParseFormID(formIdString)
    If formId == 0
        Return
    EndIf
    Actor npc = Game.GetFormEx(formId) as Actor

    If !npc || npc.IsDead()
        DebugMsg("Director: Invalid or dead NPC for action execution")
        Return
    EndIf
    If actionName != "CancelCurrentTask" && actionName != "ChangeSpeed" && actionName != "ReportPlayerConduct" && \
        !DirectorCanDispatch(npc)
        Return
    EndIf

    If actionName == "ProposeQuest"
        If IntelEngine_API.ProposeQuest(npc, IntelEngine.StoryResponseGetField(strArg, "draft"))
            NotifyPlayer("Quest designer: checking the story with the local cast.")
        Else
            NotifyPlayer("Quest designer: check the draft or wait for the writer to finish.")
        EndIf
        Return
    ElseIf actionName == "SendScout"
        If !IntelEngine_API.SendScout(npc, IntelEngine.StoryResponseGetField(strArg, "destination"))
            NotifyPlayer("Choose a nearby, available follower and a public destination.")
        EndIf
        Return
    EndIf
    DebugMsg("Director: Executing " + actionName + " on " + npc.GetDisplayName())
    String actionReason = IntelEngine.StoryResponseGetField(strArg, "reason")

    Bool ok = false
    Bool handled = false
    If actionName == "GoToLocation"
        String destination = IntelEngine.StoryResponseGetField(strArg, "destination")
        Int speed = IntelEngine.StoryResponseGetField(strArg, "speed") as Int
        Int waitFP = IntelEngine.StoryResponseGetField(strArg, "waitForPlayer") as Int
        ok = Travel.GoToLocation(npc, destination, speed, waitFP, false, "Director")

    ElseIf actionName == "FetchPerson"
        String targetName = IntelEngine.StoryResponseGetField(strArg, "targetName")
        String failReason = IntelEngine.StoryResponseGetField(strArg, "failReason")
        If failReason == ""
            failReason = "none"
        EndIf
        ok = NPCTasks.FetchNPC(npc, targetName, failReason, "Director")

    ElseIf actionName == "SearchForActor"
        String targetName = IntelEngine.StoryResponseGetField(strArg, "targetName")
        Int speed = IntelEngine.StoryResponseGetField(strArg, "speed") as Int
        ok = NPCTasks.SearchForActor(npc, targetName, speed, "Director")

    ElseIf actionName == "DeliverMessage"
        String targetName = IntelEngine.StoryResponseGetField(strArg, "targetName")
        String msgContent = IntelEngine.StoryResponseGetField(strArg, "msgContent")
        String meetLoc = IntelEngine.StoryResponseGetOptionalField(strArg, "meetLocation")
        String meetTime = IntelEngine.StoryResponseGetOptionalField(strArg, "meetTime")
        If meetLoc == ""
            meetLoc = "none"
        EndIf
        If meetTime == ""
            meetTime = "none"
        EndIf
        ; 4.3: "sender", when somebody is behind it: told to the one it is for, and remembered by them.
        String sentBy = IntelEngine.StoryResponseGetOptionalField(strArg, "sender")
        ok = NPCTasks.DeliverMessageFrom(npc, targetName, msgContent, meetLoc, meetTime, "Director", "none", NPCTasks.SenderMeant(sentBy, npc), sentBy, None)

    ElseIf actionName == "ReportPlayerConduct"
        String factionId = IntelEngine.StoryResponseGetField(strArg, "factionId")
        String sentiment = IntelEngine.StoryResponseGetField(strArg, "sentiment")
        String reason = IntelEngine.StoryResponseGetField(strArg, "reason")
        ; Native shows its own feedback when it rejects the report.
        If Politics.ReportPlayerConduct(npc, factionId, sentiment, reason)
            InjectFact(npc, actionReason)
            NotifyPlayer(npc.GetDisplayName() + ": conduct reported.")
        EndIf
        handled = true

    ElseIf actionName == "EscortTarget"
        String targetName = IntelEngine.StoryResponseGetField(strArg, "targetName")
        String destination = IntelEngine.StoryResponseGetField(strArg, "destination")
        Int shouldWait = IntelEngine.StoryResponseGetField(strArg, "shouldWait") as Int
        If destination == ""
            destination = "home"
        EndIf
        ok = NPCTasks.EscortTarget(npc, targetName, destination, shouldWait, "Director")

    ElseIf actionName == "CancelCurrentTask"
        If CancelCurrentTask(npc, true)
            InjectFact(npc, actionReason)
            NotifyPlayer(npc.GetDisplayName() + "'s task was cancelled.")
        Else
            NotifyPlayer(npc.GetDisplayName() + " has no task to cancel.")
        EndIf
        handled = true

    ElseIf actionName == "ChangeSpeed"
        Int newSpeed = IntelEngine.StoryResponseGetField(strArg, "newSpeed") as Int
        If IntelEngine.StoryResponseGetOptionalField(strArg, "paceType") != ""
            handled = true
            If !ChangeCardPace(npc, newSpeed, strArg)
                NotifyPlayer("Could not change pace. Check the current travel task.")
            EndIf
        Else
            ok = ChangeTaskSpeed(npc, newSpeed)
        EndIf

    ElseIf actionName == "ScheduleMeeting"
        String destination = IntelEngine.StoryResponseGetField(strArg, "destination")
        String timeCond = IntelEngine.StoryResponseGetField(strArg, "timeCondition")
        ok = Schedule.ScheduleMeeting(npc, destination, timeCond, "Director")

    ElseIf actionName == "ScheduleFetch"
        String targetName = IntelEngine.StoryResponseGetField(strArg, "targetName")
        String timeCond = IntelEngine.StoryResponseGetField(strArg, "timeCondition")
        ok = Schedule.ScheduleFetch(npc, targetName, timeCond, "Director")

    ElseIf actionName == "ScheduleDelivery"
        String targetName = IntelEngine.StoryResponseGetField(strArg, "targetName")
        String msgContent = IntelEngine.StoryResponseGetField(strArg, "msgContent")
        String timeCond = IntelEngine.StoryResponseGetField(strArg, "timeCondition")
        String meetLoc = IntelEngine.StoryResponseGetOptionalField(strArg, "meetLocation")
        String meetTime = IntelEngine.StoryResponseGetOptionalField(strArg, "meetTime")
        If meetLoc == ""
            meetLoc = "none"
        EndIf
        If meetTime == ""
            meetTime = "none"
        EndIf
        String sentBy = IntelEngine.StoryResponseGetOptionalField(strArg, "sender")
        ok = Schedule.ScheduleDeliveryFrom(npc, targetName, msgContent, timeCond, meetLoc, meetTime, "Director", NPCTasks.SenderMeant(sentBy, npc), sentBy)

    Else
        DebugMsg("Director: Unknown action " + actionName)
    EndIf
    If !handled
    If ok
        InjectFact(npc, actionReason)
        NotifyPlayer(npc.GetDisplayName() + ": " + actionName + " started.")
    Else
        NotifyPlayer(npc.GetDisplayName() + ": " + actionName + " failed.")
    EndIf
    EndIf

    Utility.Wait(0.5)
    PushDashboardState()
EndEvent

Function PushDashboardState()
    If !IntelEngine.IsDashboardOpen()
        Return
    EndIf

    IntelEngine.PushDashboardFullState(BuildDashboardStateJson())
EndFunction

String Function BuildDashboardStateJson()
    ; Build comprehensive state JSON for the dashboard UI.
    ; Uses string concatenation (no JContainers dependency). It grows far beyond what a script may hold: every piece goes
    ; through IntelEngine_API.LongText, never through +, and json is a ticket after a while.
    String json = "{"

    ; ── Active Tasks ──
    json = IntelEngine_API.LongText(json, "\"tasks\":[")
    Int i = 0
    While i < MAX_SLOTS
        If i > 0
            json = IntelEngine_API.LongText(json, ",")
        EndIf
        json = IntelEngine_API.LongText(json, "{\"index\":" + i + ",\"state\":" + SlotStates[i] + ",\"taskType\":\"" + SlotTaskTypes[i] + "\",\"targetName\":\"", SlotTargetNames[i], "\"")

        Actor agent = GetAgentAlias(i).GetActorReference()
        If agent != None && SlotStates[i] != 0
            json = IntelEngine_API.LongText(json, ",\"agentName\":\"", agent.GetDisplayName(), "\"")
            json = IntelEngine_API.LongText(json, ",\"origin\":\"", StorageUtil.GetStringValue(agent, "Intel_TaskOrigin"), "\"")
            Float allocatedAt = StorageUtil.GetFloatValue(agent, "Intel_TaskAllocatedAt", -1.0)
            If allocatedAt >= 0.0
                json = IntelEngine_API.LongText(json, ",\"startTime\":" + allocatedAt)
            EndIf
            String taskReason = StorageUtil.GetStringValue(agent, "Intel_TaskReason")
            If taskReason != ""
                json = IntelEngine_API.LongText(json, ",\"reason\":\"", taskReason, "\"")
            EndIf
            json = IntelEngine_API.LongText(json, ",\"agentFormId\":" + agent.GetFormID())
        Else
            json = IntelEngine_API.LongText(json, ",\"agentName\":\"\",\"agentFormId\":0")
        EndIf
        json = IntelEngine_API.LongText(json, ",\"cooldownRemaining\":0,\"speed\":" + SlotSpeeds[i] + "}")
        i += 1
    EndWhile
    json = IntelEngine_API.LongText(json, "]")

    ; ── Scheduled Tasks ──
    json = IntelEngine_API.LongText(json, ",\"scheduled\":[")
    If Schedule
        i = 0
        Bool first = true
        While i < Schedule.MAX_SCHEDULED
            String schedAgent = Schedule.GetScheduleAgentName(i)
            If schedAgent != ""
                If !first
                    json = IntelEngine_API.LongText(json, ",")
                EndIf
                first = false
                json = IntelEngine_API.LongText(json, "{")
                Actor scheduledActor = Schedule.GetScheduleActor(i)
                json = IntelEngine_API.LongText(json, "\"agent\":\"", schedAgent, "\"")
                If scheduledActor
                    json = IntelEngine_API.LongText(json, ",\"agentFormId\":" + scheduledActor.GetFormID())
                EndIf
                json = IntelEngine_API.LongText(json, ",\"destination\":\"", Schedule.GetScheduleDestination(i), "\"")
                json = IntelEngine_API.LongText(json, ",\"taskType\":\"" + Schedule.GetScheduleTaskType(i) + "\",\"targetName\":\"", Schedule.GetScheduleTargetName(i), "\"")
                json = IntelEngine_API.LongText(json, ",\"timeDesc\":\"", Schedule.GetScheduleDisplay(i), "\"")
                json = IntelEngine_API.LongText(json, ",\"schedStatus\":\"", Schedule.GetScheduleStatus(i), "\"")
                If scheduledActor != None
                    json = IntelEngine_API.LongText(json, ",\"origin\":\"", StorageUtil.GetStringValue(scheduledActor, "Intel_ScheduledOrigin", "Schedule"), "\"")
                    Float scheduledAt = StorageUtil.GetFloatValue(scheduledActor, "Intel_ScheduledStartTime", -1.0)
                    If scheduledAt >= 0.0
                        json = IntelEngine_API.LongText(json, ",\"startTime\":" + scheduledAt)
                    EndIf
                    String scheduledReason = StorageUtil.GetStringValue(scheduledActor, "Intel_ScheduledReason")
                    If scheduledReason != ""
                        json = IntelEngine_API.LongText(json, ",\"reason\":\"", scheduledReason, "\"")
                    EndIf
                EndIf
                json = IntelEngine_API.LongText(json, ",\"schedState\":" + Schedule.GetScheduleSlotState(i))
                ; The list skips empty slots, so the page needs the real slot number to cancel the right one.
                json = IntelEngine_API.LongText(json, ",\"slot\":" + i + "}")
            EndIf
            i += 1
        EndWhile
        String privateRow = IntelEngine_API.UnsignedRow()
        If privateRow != ""
            If !first
                json = IntelEngine_API.LongText(json, ",")
            EndIf
            json = IntelEngine_API.LongText(json, privateRow)
        EndIf
    EndIf
    json = IntelEngine_API.LongText(json, "]")

    ; ── Story Engine ──
    json = IntelEngine_API.LongText(json, ",\"story\":{")
    If StoryEngine
        json = IntelEngine_API.LongText(json, "\"enabled\":" + BoolToJson(IsStoryEngineEnabled()) + ",\"isActive\":" + BoolToJson(StoryEngine.IsActive) + ",\"generation\":" + StoryEngine.DispatchGeneration)
        Actor portraitActiveStoryNPC = StoryEngine.ActiveStoryNPC
        json = IntelEngine_API.LongText(json, ",\"activeNPC\":\"", GetActorName(portraitActiveStoryNPC), "\"")
        If portraitActiveStoryNPC
            json = IntelEngine_API.LongText(json, ",\"activeNPCId\":" + portraitActiveStoryNPC.GetFormID())
        EndIf
        json = IntelEngine_API.LongText(json, ",\"activeType\":\"" + StoryEngine.ActiveStoryType + "\",\"activeNarration\":\"", StoryEngine.ActiveNarration, "\"")
        Float storyInterval = GetStoryClockHours()
        json = IntelEngine_API.LongText(json, ",\"interval\":" + storyInterval + ",\"cooldown\":" + GetStoryEngineCooldown())
        ; Next story check-in (hours until next DM tick)
        Float nextCheck = 0.0
        If StoryEngine.LastStoryTickTime > 0.0
            Float intervalDays = storyInterval / 24.0
            nextCheck = ((StoryEngine.LastStoryTickTime + intervalDays) - Utility.GetCurrentGameTime()) * 24.0
            If nextCheck < 0.0
                nextCheck = 0.0
            EndIf
        EndIf
        json = IntelEngine_API.LongText(json, ",\"nextCheckIn\":" + nextCheck)

        ; Story type toggles
        json = IntelEngine_API.LongText(json, ",\"types\":{\"seek_player\":" + BoolToJson(StoryEngine.TypeSeekPlayerEnabled) + ",\"informant\":" + BoolToJson(StoryEngine.TypeInformantEnabled) + ",\"road_encounter\":" + BoolToJson(StoryEngine.TypeRoadEncounterEnabled) + ",\"ambush\":" + BoolToJson(StoryEngine.TypeAmbushEnabled) + ",\"faction_ambush\":" + BoolToJson(StoryEngine.TypeFactionAmbushEnabled) + ",\"stalker\":" + BoolToJson(StoryEngine.TypeStalkerEnabled) + ",\"message\":" + BoolToJson(StoryEngine.TypeMessageEnabled) + ",\"quest\":" + BoolToJson(StoryEngine.TypeQuestEnabled) + ",\"npc_interaction\":" + BoolToJson(StoryEngine.TypeNPCInteractionEnabled) + ",\"npc_gossip\":" + BoolToJson(StoryEngine.TypeNPCGossipEnabled) + "}")
    Else
        json = IntelEngine_API.LongText(json, "\"enabled\":false,\"isActive\":false,\"activeNPC\":\"\",\"activeType\":\"\",\"interval\":3,\"cooldown\":24,\"types\":{}")
    EndIf
    json = IntelEngine_API.LongText(json, "}")

    ; ── Quest ──
    json = IntelEngine_API.LongText(json, ",\"quest\":{")
    If StoryEngine && StoryEngine.QuestActive
        json = IntelEngine_API.LongText(json, "\"active\":true")
        Actor portraitQuestGiver = StoryEngine.QuestGiver
        json = IntelEngine_API.LongText(json, ",\"giver\":\"", GetActorName(portraitQuestGiver), "\"")
        If portraitQuestGiver
            json = IntelEngine_API.LongText(json, ",\"giverId\":" + portraitQuestGiver.GetFormID())
        EndIf
        json = IntelEngine_API.LongText(json, ",\"location\":\"", StoryEngine.QuestLocationName, "\"")
        json = IntelEngine_API.LongText(json, ",\"subType\":\"" + StoryEngine.QuestSubType + "\",\"enemyType\":\"" + StoryEngine.QuestEnemyType + "\",\"enemiesSpawned\":" + BoolToJson(StoryEngine.QuestEnemiesSpawned))
        Actor portraitQuestVictimNPC = StoryEngine.QuestVictimNPC
        json = IntelEngine_API.LongText(json, ",\"victimName\":\"", StoryEngine.QuestVictimName, "\"")
        If portraitQuestVictimNPC
            json = IntelEngine_API.LongText(json, ",\"victimId\":" + portraitQuestVictimNPC.GetFormID())
        EndIf
        json = IntelEngine_API.LongText(json, ",\"victimFreed\":" + BoolToJson(StoryEngine.QuestVictimFreed) + ",\"itemName\":\"", StoryEngine.QuestItemName, "\"")
        json = IntelEngine_API.LongText(json, ",\"guideActive\":" + BoolToJson(StoryEngine.QuestGuideActive))
    Else
        json = IntelEngine_API.LongText(json, "\"active\":false")
    EndIf
    json = IntelEngine_API.LongText(json, "}")

    ; ── NPC Social ──
    json = IntelEngine_API.LongText(json, ",\"social\":{")
    If StoryEngine
        json = IntelEngine_API.LongText(json, "\"enabled\":" + BoolToJson(StoryEngine.NPCTickEnabled) + ",\"isActive\":" + BoolToJson(StoryEngine.IsNPCStoryActive) + ",\"generation\":" + StoryEngine.NPCSocialGeneration)
        Actor portraitNPCSocialTraveler = StoryEngine.NPCSocialTraveler
        json = IntelEngine_API.LongText(json, ",\"traveler\":\"", GetActorName(portraitNPCSocialTraveler), "\"")
        If portraitNPCSocialTraveler
            json = IntelEngine_API.LongText(json, ",\"travelerId\":" + portraitNPCSocialTraveler.GetFormID())
        EndIf
        Actor portraitNPCSocialTarget = StoryEngine.NPCSocialTarget
        json = IntelEngine_API.LongText(json, ",\"target\":\"", GetActorName(portraitNPCSocialTarget), "\"")
        If portraitNPCSocialTarget
            json = IntelEngine_API.LongText(json, ",\"targetId\":" + portraitNPCSocialTarget.GetFormID())
        EndIf
        json = IntelEngine_API.LongText(json, ",\"type\":\"" + StoryEngine.NPCSocialType + "\",\"narration\":\"", StoryEngine.NPCSocialNarration, "\"")
    Else
        json = IntelEngine_API.LongText(json, "\"enabled\":false,\"isActive\":false,\"traveler\":\"\",\"target\":\"\",\"type\":\"\"")
    EndIf
    json = IntelEngine_API.LongText(json, "}")

    ; ── NPC Social Log (last 5 interactions/gossip) ──
    Actor logPlayer = Game.GetPlayer()
    Int logCount = StorageUtil.StringListCount(logPlayer, "Intel_SocialLog_Type")
    Int logTimeCount = StorageUtil.FloatListCount(logPlayer, "Intel_SocialLog_Time")
    json = IntelEngine_API.LongText(json, ",\"npcSocialLog\":[")
    ; Show newest first (reverse order)
    Int li = logCount - 1
    Bool logFirst = true
    While li >= 0
        If !logFirst
            json = IntelEngine_API.LongText(json, ",")
        EndIf
        logFirst = false
        json = IntelEngine_API.LongText(json, "{\"type\":\"" + StorageUtil.StringListGet(logPlayer, "Intel_SocialLog_Type", li) + "\",\"npc1\":\"", StorageUtil.StringListGet(logPlayer, "Intel_SocialLog_NPC1", li), "\"")
        json = IntelEngine_API.LongText(json, ",\"npc2\":\"", StorageUtil.StringListGet(logPlayer, "Intel_SocialLog_NPC2", li), "\"")
        json = IntelEngine_API.LongText(json, ",\"text\":\"", StorageUtil.StringListGet(logPlayer, "Intel_SocialLog_Text", li), "\"")
        json = IntelEngine_API.LongText(json, ",\"location\":\"", StorageUtil.StringListGet(logPlayer, "Intel_SocialLog_Location", li), "\"")
        json = IntelEngine_API.LongText(json, ",\"detail\":\"", StorageUtil.StringListGet(logPlayer, "Intel_SocialLog_Detail", li), "\"")
        If li < logTimeCount
            Float socialTime = StorageUtil.FloatListGet(logPlayer, "Intel_SocialLog_Time", li)
            If socialTime >= 0.0
                json = IntelEngine_API.LongText(json, ",\"time\":" + socialTime)
            EndIf
        EndIf
        json = IntelEngine_API.LongText(json, "}")
        li -= 1
    EndWhile
    json = IntelEngine_API.LongText(json, "]")

    ; ── Active Packages (scan loaded actors for IntelEngine package overrides) ──
    Int[] pkgFormIDs = new Int[6]
    pkgFormIDs[0] = TravelPackage_Walk.GetFormID()
    pkgFormIDs[1] = TravelPackage_Jog.GetFormID()
    pkgFormIDs[2] = TravelPackage_Run.GetFormID()
    If TravelPackage_Stalk
        pkgFormIDs[3] = TravelPackage_Stalk.GetFormID()
    EndIf
    If SandboxPackage
        pkgFormIDs[4] = SandboxPackage.GetFormID()
    EndIf
    If SandboxNearPlayerPackage
        pkgFormIDs[5] = SandboxNearPlayerPackage.GetFormID()
    EndIf
    json = IntelEngine_API.LongText(json, ",\"packages\":")
    json = IntelEngine_API.LongText(json, IntelEngine.ScanActorsWithPackages(pkgFormIDs))

    ; ── Politics (from C++ PoliticalDB) ──
    If IntelEngine.IsPoliticsEnabled()
        json = IntelEngine_API.LongText(json, ",\"politics\":")
        json = IntelEngine_API.LongText(json, IntelEngine.BuildPoliticalDashboardJson())
    EndIf

    ; ── The world (talk of the day, open stories, the player's people) ──
    json = IntelEngine_API.LongText(json, ",\"world\":")
    json = IntelEngine_API.LongText(json, IntelEngine.BuildWorldDashboardJson())

    ; ── Config ──
    json = IntelEngine_API.LongText(json, ",\"config\":")
    json = IntelEngine_API.LongText(json, BuildConfigJson())

    json = IntelEngine_API.LongText(json, "}")
    Return json
EndFunction

String Function BuildConfigJson()
    {Every setting a player can change, as one JSON object: the "config" part of the dashboard state, and
    what the settings shared with SkyrimNet's plugin settings page are compared with (SettingsBridge).}
    ; (More than a script may hold in one text: IntelEngine_API.LongText.)
    String kept = ""
    String json = "{"
    ; Read from centralized getters — same source MCM uses (single source of truth)
    json += "\"debugMode\":" + BoolToJson(IsDebugMode())
    json += ",\"storyEnabled\":" + BoolToJson(IsStoryEngineEnabled())
    json += ",\"storyInterval\":" + GetStoryEngineInterval()
    json += ",\"storyCooldown\":" + GetStoryEngineCooldown()
    json += ",\"maxTasks\":" + GetMaxConcurrentTasks()
    json += ",\"releaseDistance\":" + LINGER_RELEASE_DISTANCE
    json += ",\"reportBack\":" + BoolToJson(StorageUtil.GetIntValue(Game.GetPlayer(), "Intel_DeliveryReportBack") > 0)
    json += ",\"confirmItemErrand\":" + ItemConfirmation()
    json += ",\"taskConfirmPrompt\":" + BoolToJson(StorageUtil.GetIntValue(Game.GetPlayer(), "Intel_TaskConfirmPrompt") > 0)
    json += ",\"defaultWaitHours\":" + GetDefaultWaitHours()
    json += ",\"meetingTimeoutHours\":" + StorageUtil.GetFloatValue(Game.GetPlayer(), "Intel_MeetingTimeoutHours", 5.0)
    json += ",\"meetingGracePeriod\":" + MeetingGracePeriod

    If StoryEngine
        json += ",\"longAbsenceDays\":" + StoryEngine.LongAbsenceDaysConfig
        json += ",\"livingWorldLevel\":" + StoryEngine.LivingWorldLevel
        json += ",\"livingWorldInterruptions\":" + StoryEngine.LivingWorldInterruptions
        json += ",\"livingWorldQuestNpcs\":" + StoryEngine.LivingWorldQuestNpcs
        json += ",\"livingWorldPacing\":" + StoryEngine.LivingWorldPacing
        json += ",\"livingWorldVisitTension\":" + BoolToJson(!StoryEngine.LivingWorldNoVisitTension)
        json += ",\"livingWorldCourtship\":" + BoolToJson(!StoryEngine.LivingWorldNoCourtship)
        json += ",\"livingWorldWaitDays\":" + StoryEngine.LivingWorldWaitDays
        json += ",\"livingWorldLifeDays\":" + StoryEngine.LivingWorldLifeDays
        json += ",\"livingWorldSkippedTime\":" + BoolToJson(StoryEngine.LivingWorldSkippedTime)
        json += ",\"livingWorldTitleStories\":" + BoolToJson(StoryEngine.LivingWorldTitleStories)
        json += ",\"livingWorldTitleShare\":" + StoryEngine.LivingWorldTitleShare
        json += ",\"livingWorldGreetings\":" + BoolToJson(!StoryEngine.LivingWorldNoGreetings)
        json += ",\"livingWorldHomedStay\":" + BoolToJson(StoryEngine.LivingWorldHomedStay)
        json += ",\"livingWorldRetainersStay\":" + BoolToJson(StoryEngine.LivingWorldRetainersStay)
        json += ",\"livingWorldRealDeaths\":" + BoolToJson(!StoryEngine.LivingWorldNoRealDeaths)
        json += ",\"maxTravelDays\":" + StoryEngine.MaxTravelDaysConfig
        json += ",\"allowStuckTeleport\":" + BoolToJson(StoryEngine.AllowStuckTeleport)
        kept = IntelEngine_API.LongText(kept, json)
        json = ""
        json += ",\"dangerZonePolicy\":" + StoryEngine.DangerZonePolicy
        json += ",\"choiceAnswerMode\":" + StoryEngine.ChoiceAnswerMode
        json += ",\"playerHomePolicy\":" + StoryEngine.PlayerHomePolicy
        json += ",\"holdPolicySeekPlayer\":" + StoryEngine.HoldPolicySeekPlayer
        json += ",\"holdPolicyInformant\":" + StoryEngine.HoldPolicyInformant
        json += ",\"holdPolicyRoadEncounter\":" + StoryEngine.HoldPolicyRoadEncounter
        json += ",\"holdPolicyAmbush\":" + StoryEngine.HoldPolicyAmbush
        json += ",\"holdPolicyStalker\":" + StoryEngine.HoldPolicyStalker
        json += ",\"holdPolicyMessage\":" + StoryEngine.HoldPolicyMessage
        json += ",\"holdPolicyQuest\":" + StoryEngine.HoldPolicyQuest
        json += ",\"confirmGoToLocation\":" + StoryEngine.ConfirmGoToLocation
        json += ",\"confirmDeliverMessage\":" + StoryEngine.ConfirmDeliverMessage
        json += ",\"confirmFetchPerson\":" + StoryEngine.ConfirmFetchPerson
        json += ",\"confirmEscortTarget\":" + StoryEngine.ConfirmEscortTarget
        json += ",\"confirmSearchForActor\":" + StoryEngine.ConfirmSearchForActor
        json += ",\"confirmScheduleMeeting\":" + StoryEngine.ConfirmScheduleMeeting
        json += ",\"confirmScheduleFetch\":" + StoryEngine.ConfirmScheduleFetch
        json += ",\"confirmScheduleDelivery\":" + StoryEngine.ConfirmScheduleDelivery
        json += ",\"skipFollowerGoToLocation\":" + BoolToJson(StoryEngine.SkipFollowerGoToLocation)
        json += ",\"skipFollowerDeliverMessage\":" + BoolToJson(StoryEngine.SkipFollowerDeliverMessage)
        json += ",\"skipFollowerFetchPerson\":" + BoolToJson(StoryEngine.SkipFollowerFetchPerson)
        json += ",\"skipFollowerEscortTarget\":" + BoolToJson(StoryEngine.SkipFollowerEscortTarget)
        json += ",\"skipFollowerSearchForActor\":" + BoolToJson(StoryEngine.SkipFollowerSearchForActor)
        json += ",\"skipFollowerScheduleFetch\":" + BoolToJson(StoryEngine.SkipFollowerScheduleFetch)
        json += ",\"skipFollowerScheduleDelivery\":" + BoolToJson(StoryEngine.SkipFollowerScheduleDelivery)
        json += ",\"skipFollowerScheduleMeeting\":" + BoolToJson(StoryEngine.SkipFollowerScheduleMeeting)
        json += ",\"autoBioEnabled\":" + BoolToJson(StoryEngine.AutoBioEnabled)
        json += ",\"autoBioThreshold\":" + StoryEngine.AutoBioThreshold
        kept = IntelEngine_API.LongText(kept, json)
        json = ""
        json += ",\"npcTickEnabled\":" + BoolToJson(StoryEngine.NPCTickEnabled)
        json += ",\"npcTickInterval\":" + StoryEngine.NPCTickIntervalHours
        json += ",\"npcSocialCooldown\":" + StoryEngine.NPCSocialCooldownHours
        json += ",\"questCombat\":" + BoolToJson(StoryEngine.QuestSubTypeCombatEnabled)
        json += ",\"questRescue\":" + BoolToJson(StoryEngine.QuestSubTypeRescueEnabled)
        json += ",\"questFindItem\":" + BoolToJson(StoryEngine.QuestSubTypeFindItemEnabled)
        json += ",\"questFactionCombat\":" + BoolToJson(StoryEngine.QuestSubTypeFactionCombatEnabled)
        json += ",\"questFactionRescue\":" + BoolToJson(StoryEngine.QuestSubTypeFactionRescueEnabled)
        json += ",\"questFactionBattle\":" + BoolToJson(StoryEngine.QuestSubTypeFactionBattleEnabled)
        json += ",\"questTimeoutDays\":" + StoryEngine.QUEST_EXPIRY_DAYS
        json += ",\"questAllowVictimDeath\":" + BoolToJson(StoryEngine.QuestAllowVictimDeath)
        json += ",\"typeSeekPlayer\":" + BoolToJson(StoryEngine.TypeSeekPlayerEnabled)
        json += ",\"typeInformant\":" + BoolToJson(StoryEngine.TypeInformantEnabled)
        json += ",\"typeRoadEncounter\":" + BoolToJson(StoryEngine.TypeRoadEncounterEnabled)
        json += ",\"typeAmbush\":" + BoolToJson(StoryEngine.TypeAmbushEnabled)
        json += ",\"typeFactionAmbush\":" + BoolToJson(StoryEngine.TypeFactionAmbushEnabled)
        json += ",\"typeStalker\":" + BoolToJson(StoryEngine.TypeStalkerEnabled)
        json += ",\"typeMessage\":" + BoolToJson(StoryEngine.TypeMessageEnabled)
        json += ",\"typeQuest\":" + BoolToJson(StoryEngine.TypeQuestEnabled)
        json += ",\"typeNpcInteraction\":" + BoolToJson(StoryEngine.TypeNPCInteractionEnabled)
        json += ",\"typeNpcGossip\":" + BoolToJson(StoryEngine.TypeNPCGossipEnabled)
        json += ",\"npc_interaction\":" + BoolToJson(StoryEngine.TypeNPCInteractionEnabled)
        json += ",\"npc_gossip\":" + BoolToJson(StoryEngine.TypeNPCGossipEnabled)
    Else
        kept = IntelEngine_API.LongText(kept, json)
        json = ""
        json += ",\"longAbsenceDays\":3,\"maxTravelDays\":1,\"allowStuckTeleport\":true"
        json += ",\"livingWorldLevel\":2,\"livingWorldInterruptions\":1,\"livingWorldQuestNpcs\":1,\"livingWorldPacing\":1"
        json += ",\"livingWorldVisitTension\":true,\"livingWorldCourtship\":true"
        json += ",\"livingWorldWaitDays\":30,\"livingWorldLifeDays\":7,\"livingWorldSkippedTime\":false,\"livingWorldTitleStories\":false,\"livingWorldTitleShare\":0,\"livingWorldGreetings\":true,\"livingWorldHomedStay\":false,\"livingWorldRetainersStay\":false,\"livingWorldRealDeaths\":true"
        json += ",\"dangerZonePolicy\":1,\"playerHomePolicy\":0,\"choiceAnswerMode\":0"
        json += ",\"holdPolicySeekPlayer\":1,\"holdPolicyInformant\":6,\"holdPolicyRoadEncounter\":0"
        json += ",\"holdPolicyAmbush\":1,\"holdPolicyStalker\":1,\"holdPolicyMessage\":2,\"holdPolicyQuest\":0"
        json += ",\"confirmGoToLocation\":2,\"confirmDeliverMessage\":2,\"confirmFetchPerson\":2,\"confirmEscortTarget\":2"
        json += ",\"confirmSearchForActor\":2,\"confirmScheduleMeeting\":2,\"confirmScheduleFetch\":2,\"confirmScheduleDelivery\":2"
        json += ",\"skipFollowerGoToLocation\":false,\"skipFollowerDeliverMessage\":false,\"skipFollowerFetchPerson\":false,\"skipFollowerEscortTarget\":false"
        json += ",\"skipFollowerSearchForActor\":false,\"skipFollowerScheduleFetch\":false,\"skipFollowerScheduleDelivery\":false,\"skipFollowerScheduleMeeting\":false"
        json += ",\"autoBioEnabled\":false,\"autoBioThreshold\":20"
        json += ",\"npcTickEnabled\":true,\"npcTickInterval\":1.5,\"npcSocialCooldown\":24"
        json += ",\"questCombat\":true,\"questRescue\":true,\"questFindItem\":true,\"questFactionCombat\":true,\"questFactionRescue\":true,\"questFactionBattle\":true"
        kept = IntelEngine_API.LongText(kept, json)
        json = ""
        json += ",\"questTimeoutDays\":1,\"questAllowVictimDeath\":false"
    EndIf
    Return IntelEngine_API.LongText(kept, json + "}")
EndFunction

Float Property SETTINGS_APPLY_WINDOW_SECONDS = 8.0 AutoReadOnly
Float SettingsFromFileUntil = 0.0

Function SyncSettingsToPluginConfig()
    {The settings as they are now go into SkyrimNet's settings file, so its plugin settings page shows what
    is in force. Called after a change in the MCM or on the dashboard. Not while settings from the file
    are still arriving (ApplyPluginSettings); real time restarts with the game, so a stamp from an
    earlier session never blocks.}
    Float now = Utility.GetCurrentRealTime()
    If SettingsFromFileUntil > 0.0 && now < SettingsFromFileUntil && SettingsFromFileUntil - now <= SETTINGS_APPLY_WINDOW_SECONDS
        Return
    EndIf
    SettingsFromFileUntil = 0.0
    IntelEngine.SyncPluginSettings(BuildConfigJson())
EndFunction

Function ApplyPluginSettings()
    {The settings in SkyrimNet's settings file come into the game: after a save on SkyrimNet's page, and on
    load, so that every save and every new game uses what the player set there. The changes arrive as the
    setting events the dashboard sends. While they arrive nothing is written back: the game would
    overwrite the values of the file that it has not taken over yet.}
    SettingsFromFileUntil = Utility.GetCurrentRealTime() + SETTINGS_APPLY_WINDOW_SECONDS
    Int changes = IntelEngine.ApplyPluginSettings(BuildConfigJson())
    If changes <= 0
        SettingsFromFileUntil = 0.0
    Else
        DebugMsg("Settings: " + changes + " taken from SkyrimNet's settings file")
    EndIf
EndFunction

String Function EscapeJson(String text)
    ; Use C++ native for reliable JSON string escaping
    Return IntelEngine.StringEscapeJson(text)
EndFunction

String Function BoolToJson(Bool val)
    If val
        Return "true"
    EndIf
    Return "false"
EndFunction

String Function GetActorName(Actor akActor)
    If akActor != None
        Return akActor.GetDisplayName()
    EndIf
    Return ""
EndFunction

IntelEngine_Politics Property Politics  Auto
IntelEngine_Battle Property Battle Auto

; Both SkyrimNet action formats confirm the same native conversation. No polling or extra task slot.
Function AcceptItemErrand(Actor akAgent)
    If akAgent
        IntelEngine_API.AcceptItemErrand(akAgent)
    EndIf
EndFunction
