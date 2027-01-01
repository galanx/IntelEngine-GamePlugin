Scriptname IntelEngine_StoryEngine extends Quest

; =============================================================================
; STORY ENGINE V2.0 (LLM-AS-DUNGEON-MASTER)
;
; Autonomous NPC story system. A single DM prompt receives a pool of candidates
; with world context and decides both WHO acts and WHAT type of story fits.
;
; Story types (decided by the DM, not random rolls):
; - seek_player: NPC seeks out the player with compelling reason (includes long-absence visits)
; - informant: NPC relays gossip about another NPC to the player
; - npc_interaction: Two NPCs interact (off-screen or visible if near player)
; - npc_gossip: NPC shares a rumor with another NPC
; - road_encounter: NPC traveling on the road, approaches player if nearby
; - ambush: Hostile NPC stalks the player (warriors/rogues only), sneak ? combat
; - stalker: Romantic/jealous NPC secretly follows player, sneak ? caught confrontation
; - message: signed post via a known entrance, innkeeper or the Skyrim courier service
; - quest: NPC requests help clearing enemies (courier or guide delivery)
; =============================================================================

; === Properties ===
IntelEngine_Core Property Core Auto
IntelEngine_Schedule Property Schedule Auto
GlobalVariable Property IntelEngine_StoryEngineEnabled Auto
GlobalVariable Property IntelEngine_StoryEngineInterval Auto
GlobalVariable Property IntelEngine_StoryEngineCooldown Auto

; === Dispatch State ===
Bool Property IsActive = false Auto Hidden
Actor Property ActiveStoryNPC = None Auto Hidden
Int Property DispatchGeneration = 0 Auto Hidden
Bool Property ArrivalHandling = false Auto Hidden
Float Property NearPlayerSince = -1.0 Auto Hidden
Float Property LastStretchSince = -1.0 Auto Hidden
Float Property LastPollRealTime = -1.0 Auto Hidden
Int Property LastStretchRetry = 0 Auto Hidden
; H36: the road is walked. RoadSetOff: game time the visitor set off for the player by the road (0: this trip does
; not go by the road). LastStretchAllow: real seconds the walk from where they came into sight may take.
Float Property RoadSetOff = 0.0 Auto Hidden
Float Property LastStretchAllow = 75.0 Auto Hidden
String Property ActiveNarration = "" Auto Hidden
String Property PendingStoryType = "" Auto Hidden
Actor Property ActiveSecondNPC = None Auto Hidden
String Property ActiveStoryType = "" Auto Hidden
; === Constants ===
Float Property MONITOR_INTERVAL = 3.0 AutoReadOnly
Float Property IDLE_POLL_INTERVAL = 30.0 AutoReadOnly   ; Real-time backup poll (seconds) for low-timescale games
Float Property ENCOUNTER_PROXIMITY = 300.0 AutoReadOnly
Float Property SNEAK_APPROACH_DISTANCE = 2000.0 AutoReadOnly
Float Property AMBUSH_CONFRONT_DISTANCE = 500.0 AutoReadOnly
Float Property STALKER_KEEP_DISTANCE = 800.0 AutoReadOnly
Float Property STALKER_RESUME_DISTANCE = 1000.0 AutoReadOnly
Float Property SNEAK_TIMEOUT_SECONDS = 300.0 AutoReadOnly
; === Configurable (MCM) ===
Float Property MaxTravelDaysConfig = 1.0 Auto Hidden
Float Property LongAbsenceDaysConfig = 3.0 Auto Hidden

; 4.0 living world settings, as on SkyrimNet's settings page (indexes of the choices there). The DLL gets them on load
; and on every change (PushLivingWorldSettings).
Int Property LivingWorldLevel = 2 Auto Hidden            ; 0 Classic, 1 Rumors, 2 Lives
Int Property LivingWorldInterruptions = 1 Auto Hidden    ; 0 Never, 1 If urgent, 2 Realistic
Int Property LivingWorldQuestNpcs = 1 Auto Hidden        ; 0 Never, 1 If important, 2 Freely
Int Property LivingWorldPacing = 1 Auto Hidden           ; 0 Calm, 1 Normal, 2 Lively
; 4.4: "How dramatic it gets" and "How long a mood lasts" (StoryPulse::Drama), as steps from the middle: -1, 0, 1. A property added
; to a script comes up zero on a save made before it existed, and zero is what such a save had all along.
Int Property LivingWorldDrama = 0 Auto Hidden
Int Property LivingWorldPhase = 0 Auto Hidden
Bool Property LivingWorldNoVisitTension = false Auto Hidden
Bool Property LivingWorldNoCourtship = false Auto Hidden   ; "Friendship after a rescue may grow into more", off
Float Property LivingWorldWaitDays = 30.0 Auto Hidden
Float Property LivingWorldLifeDays = 7.0 Auto Hidden
; "Skipped time counts toward the pace". False: waiting, sleeping and fast travel do not bring the next moment sooner
; (the DLL counts time actually played as well); true: the game's clock alone counts.
Bool Property LivingWorldSkippedTime = false Auto Hidden
; "Stories that come with your titles" (4.1). False, as it is unless switched on: nothing about the guilds the player
; leads is read or told. True: now and then the town's next story comes of an office (SKSE/src/Titles.h).
Bool Property LivingWorldTitleStories = false Auto Hidden
; "Title stories come" (4.3): 0 Now and then, 1 Often, 2 Always. Counts only with the one above on. Now and then is zero,
; as a property added to a script comes up on a save made before it existed.
Int Property LivingWorldTitleShare = 0 Auto Hidden
; "People who know you greet you", kept as its opposite: a property added to a script comes up false on a save made
; before it existed, whatever is written here, and greetings are on unless the player switches them off.
Bool Property LivingWorldNoGreetings = false Auto Hidden
; "Followers with a home stay there" (2026-12-08): off unless switched on; off, a follower given a home lives from it.
Bool Property LivingWorldHomedStay = false Auto Hidden
; "Retainers stay at their work" (2026-12-11): off unless switched on; on, a former follower who is the player's
; retainer through SeverActions keeps to that work.
Bool Property LivingWorldRetainersStay = false Auto Hidden
; "Stories may kill real people" (2026-12-08), kept as its opposite for the same reason as the greetings: on unless
; the player switches it off.
Bool Property LivingWorldNoRealDeaths = false Auto Hidden
; "Letters written out in full" and "People with aims of their own" (4.4), kept as their opposites like the greetings.
Bool Property LivingWorldNoFullLetters = false Auto Hidden
Bool Property LivingWorldNoOwnAims = false Auto Hidden
String Property ExcludedTypesConfig = "" Auto Hidden
Bool Property AllowStuckTeleport = true Auto Hidden
Int Property DangerZonePolicy = 1 Auto Hidden
; 0 = allow all, 1 = block civilians, 2 = followers only, 3 = block all
Int Property PlayerHomePolicy = 0 Auto Hidden
; 0 = allow all, 1 = block civilians, 2 = followers only, 3 = block all

; Legacy (save migration only — removed from MCM, read once on load then ignored)
Bool Property BlockCiviliansInDanger = true Auto Hidden
Bool Property BlockAllInDanger = false Auto Hidden

; === Per-type toggles (MCM) ===
Bool Property TypeSeekPlayerEnabled = true Auto Hidden
Bool Property TypeInformantEnabled = true Auto Hidden
Bool Property TypeRoadEncounterEnabled = true Auto Hidden
Bool Property TypeAmbushEnabled = true Auto Hidden
Bool Property TypeStalkerEnabled = true Auto Hidden
Bool Property TypeMessageEnabled = true Auto Hidden
Bool Property TypeQuestEnabled = true Auto Hidden
Bool Property TypeFactionAmbushEnabled = true Auto Hidden
Bool Property TypeNPCInteractionEnabled = true Auto Hidden
Bool Property TypeNPCGossipEnabled = true Auto Hidden
; 4.4, the everyday talk of the towns, each off only when somebody switched them off (an older save has false, which is on):
Bool Property TownTalkNoEveryday = false Auto Hidden   ; "Everyday life becomes town talk", off
Bool Property TownTalkNoPassing = false Auto Hidden    ; "People talk within your hearing", off
Bool Property TownTalkNoInnNews = false Auto Hidden    ; "An innkeeper tells you the news", off

; === Per-type hold restriction (MCM) ===
; 0 = no restriction, 1 = same hold civilians only (default), 2 = same hold except followers, 3 = same hold everyone
Int Property HoldPolicySeekPlayer = 1 Auto Hidden      ; Same hold (civilians) — warriors can cross for strong reasons
Int Property HoldPolicyInformant = 6 Auto Hidden        ; Same town (everyone) — gossip is local, nobody travels far for rumors
Int Property HoldPolicyRoadEncounter = 0 Auto Hidden    ; No restriction — road encounters are coincidental
Int Property HoldPolicyAmbush = 1 Auto Hidden           ; Same hold (civilians) — combat NPCs can travel, civilians can't ambush
Int Property HoldPolicyStalker = 1 Auto Hidden          ; Same hold (civilians) — stalkers need proximity
Int Property HoldPolicyMessage = 2 Auto Hidden          ; Same hold (except followers) — messages go via local messengers
Int Property HoldPolicyQuest = 0 Auto Hidden            ; No restriction — quests can come from anywhere

; === Per-Action Confirmation Prompts ===
; 0=disabled, 1=active followers only, 2=everyone (the default since 4.2: the windows no longer pause the game)
Int Property ChoiceAnswerMode = 0 Auto Hidden   ; "Answer windows by": 0 holding a key (the game goes on), 1 pausing the game
Int Property ConfirmGoToLocation = 2 Auto Hidden
Int Property ConfirmDeliverMessage = 2 Auto Hidden
Int Property ConfirmFetchPerson = 2 Auto Hidden
Int Property ConfirmEscortTarget = 2 Auto Hidden
Int Property ConfirmSearchForActor = 2 Auto Hidden
Int Property ConfirmScheduleFetch = 2 Auto Hidden
Int Property ConfirmScheduleDelivery = 2 Auto Hidden
Int Property ConfirmScheduleMeeting = 2 Auto Hidden

; === Per-Action Follower Skip ===
; When true, silently blocks the action for followers (checked before confirmation prompt)
Bool Property SkipFollowerGoToLocation = false Auto Hidden
Bool Property SkipFollowerDeliverMessage = false Auto Hidden
Bool Property SkipFollowerFetchPerson = false Auto Hidden
Bool Property SkipFollowerEscortTarget = false Auto Hidden
Bool Property SkipFollowerSearchForActor = false Auto Hidden
Bool Property SkipFollowerScheduleFetch = false Auto Hidden
Bool Property SkipFollowerScheduleDelivery = false Auto Hidden
Bool Property SkipFollowerScheduleMeeting = false Auto Hidden

; === Auto Dynamic Bio Updates ===
; Updates NPC dynamic bios after X dialogue lines (per-NPC tracking, reset after each update)
Bool Property AutoBioEnabled = false Auto Hidden
Int Property AutoBioThreshold = 20 Auto Hidden

; === NPC Social Tick (independent of player-centric tick) ===
Float Property LastNPCTickTime = 0.0 Auto Hidden
Float Property NPCTickIntervalHours = 1.5 Auto Hidden
Bool Property NPCTickEnabled = true Auto Hidden
Bool Property NPCTickPending = false Auto Hidden
Float Property NPCSocialCooldownHours = 24.0 Auto Hidden

; === NPC Social Dispatch (independent travel, does NOT touch IsActive) ===
Bool Property IsNPCStoryActive = false Auto Hidden
Int Property NPCSocialGeneration = 0 Auto Hidden
Actor Property NPCSocialTraveler = None Auto Hidden
Actor Property NPCSocialTarget = None Auto Hidden
String Property NPCSocialNarration = "" Auto Hidden
String Property NPCSocialType = "" Auto Hidden
Actor Property NPCSocialNPC1 = None Auto Hidden
Actor Property NPCSocialNPC2 = None Auto Hidden
String Property NPCSocialFact1 = "" Auto Hidden
String Property NPCSocialFact2 = "" Auto Hidden
String Property NPCSocialGossip = "" Auto Hidden
Bool Property NPCSocialArrivalHandling = false Auto Hidden

; === Quest System ===
Bool Property QuestActive = false Auto Hidden
Bool Property QuestCourierPending = false Auto Hidden
Actor Property QuestDepartureNPC = None Auto Hidden    ; retained for older saves only
String Property QuestDepartureFact = "" Auto Hidden
Actor Property QuestGiver = None Auto Hidden
Actor Property QuestGuideNPC = None Auto Hidden
ObjectReference Property QuestLocation = None Auto Hidden
String Property QuestEnemyType = "" Auto Hidden
String Property QuestLocationName = "" Auto Hidden
Int Property QuestSpawnCount = 0 Auto Hidden
Float Property QuestStartTime = 0.0 Auto Hidden
Bool Property QuestEnemiesSpawned = false Auto Hidden
Bool Property QuestGuideActive = false Auto Hidden
Bool Property QuestGuideWaiting = false Auto Hidden
Float Property QuestGuideStartTime = 0.0 Auto Hidden
Int Property QuestSpawnAttempts = 0 Auto Hidden

Float Property QUEST_EXPIRY_DAYS = 1.0 Auto Hidden    ; "Quest expires after (days)": what a courier brings, from the moment they set out
Bool Property QuestNoTimeLimit = false Auto Hidden     ; "Accepted quests have no time limit": every quest once taken on (the DLL's QuestTime.h)
Bool Property QuestTimeLifted = false Auto Hidden      ; the quest under way has gone on without a limit for a while
Float Property QUEST_GUIDE_WAIT_DIST = 2000.0 AutoReadOnly
Float Property QUEST_GUIDE_RESUME_DIST = 800.0 AutoReadOnly
Float Property QUEST_GUIDE_TIMEOUT_HOURS = 5.0 AutoReadOnly
Float Property LINGER_TIMEOUT_SECONDS = 180.0 AutoReadOnly
Float Property LINGER_AFTER_TALK_SECONDS = 60.0 AutoReadOnly
; A visitor whose business is settled (VisitOver) leaves this long after the last word between them and the player.
Float Property LEAVE_AFTER_TALK_SECONDS = 8.0 AutoReadOnly
; Within this of the player, a story's asker looks whether someone the story is about stands with the player.
Float Property COMPANY_LOOK_DISTANCE = 1400.0 AutoReadOnly
{A visiting story NPC stays at least this long after their last spoken line (see CheckStoryLingerCleanup).}
Float Property SOCIAL_HOLD_PAIR_DISTANCE = 600.0 AutoReadOnly
Float Property ENCOUNTER_RESUME_DISTANCE = 1500.0 AutoReadOnly
Float Property TELEPORT_OFFSET_INTERIOR = 500.0 AutoReadOnly
Float Property TELEPORT_OFFSET_EXTERIOR = 3500.0 AutoReadOnly

; === Quest Sub-Type State ===
String Property QuestSubType = "" Auto Hidden              ; "combat", "rescue", "find_item"
Actor Property QuestVictimNPC = None Auto Hidden           ; Real named NPC (rescue)
ObjectReference Property QuestItemChest = None Auto Hidden ; Spawned chest (find_item)
String Property QuestVictimName = "" Auto Hidden           ; Display name for narration
String Property QuestItemDesc = "" Auto Hidden             ; LLM-provided item description
String Property QuestItemName = "" Auto Hidden             ; Resolved actual item name (from ItemIndex)
String Property QuestBriefing = "" Auto Hidden             ; DM's msgContent — persists for save/load decorator re-push
Bool Property QuestVictimFreed = false Auto Hidden         ; Has victim been unrestrained
Bool Property QuestDeferredToInterior = false Auto Hidden    ; Dungeon entrance found — defer spawning until player enters
Actor Property QuestBossNPC = None Auto Hidden             ; Boss enemy near treasure (find_item)
ObjectReference Property QuestBattleMarker = None Auto Hidden ; Exterior XMarker for faction_battle (cleanup needed)
Bool Property QuestPrePlaced = false Auto Hidden            ; Victim/chest pre-placed at boss room via DungeonIndex
ObjectReference Property QuestBossAnchor = None Auto Hidden ; Boss room anchor from DungeonIndex
Bool Property QuestFurnitureScanned = false Auto Hidden     ; Prisoner furniture scan completed
Bool Property QuestVictimInFurniture = false Auto Hidden    ; Victim is using actual furniture (shackles/stocks) — not bleedout
Cell Property QuestDungeonLastCell = None Auto Hidden       ; Last tracked cell inside dungeon (depth tracking)
Int Property QuestDungeonDepth = 0 Auto Hidden              ; Door transitions inside dungeon (0 = entrance)
Int Property QuestDungeonScanFails = 0 Auto Hidden          ; Failed scan-ahead attempts (fallback after 5)

; === Faction Ambush State ===
Actor[] Property FactionAmbushActors Auto Hidden
Int Property FactionAmbushCount = 0 Auto Hidden
Bool Property FactionAmbushActive = false Auto Hidden
Float Property FactionAmbushStartTime = 0.0 Auto Hidden
Float Property FACTION_AMBUSH_CLEANUP_TIMEOUT = 120.0 AutoReadOnly
Float Property FACTION_AMBUSH_HARD_TIMEOUT = 360.0 AutoReadOnly    ; force cleanup even if still in combat (prevents permanent lockout)
Bool Property FactionAmbushEnding = false Auto Hidden       ; the fight is over: soldiers and bodies go as the player stops looking
Float Property FactionAmbushEndingSince = 0.0 Auto Hidden
Float Property FACTION_AMBUSH_ENDING_MAX = 600.0 AutoReadOnly      ; real seconds after which whatever is left is removed regardless

; === Immersion ===
Float Property SOCIAL_SCENE_HOLD_SECONDS = 45.0 AutoReadOnly       ; two NPCs stay together this long after their scene was narrated
Float Property STORY_WALK_DISTANCE = 1200.0 AutoReadOnly           ; a visitor walks the last stretch to the player instead of jogging
Bool StoryWalkingLastStretch = false                               ; the active story NPC is on the walk package (see ReapplyTravelPackage)
Bool ActiveStoryHurries = false                                    ; the active story NPC has truly been looking for the player (else they walk)

; === Faction Battle Constants ===
Float Property BATTLE_DELAY_MIN_DAYS = 0.015 AutoReadOnly       ; ~22s at timescale 20
Float Property BATTLE_DELAY_VARIANCE_DAYS = 0.015 AutoReadOnly  ; additional random 0-22s
Float Property BATTLE_BUILDUP_NOTIFY_MIN = 0.01 AutoReadOnly    ; when second notification fires
Float Property BATTLE_BUILDUP_NOTIFY_MAX = 0.03 AutoReadOnly    ; window for second notification
Float Property BATTLE_MIN_START_DELAY = 0.04 AutoReadOnly       ; don't check completion before this
Float Property BATTLE_MARKER_OFFSET_UNITS = 3000.0 AutoReadOnly ; distance past city for exterior marker
Int Property QUEST_STANDING_REWARD = 5 AutoReadOnly
Int Property QUEST_STANDING_PENALTY = -5 AutoReadOnly
Int Property AMBUSH_STANDING_PENALTY = -3 AutoReadOnly

; === Tick Timing ===
Float Property LastStoryTickTime = 0.0 Auto Hidden          ; Game-time (days) of last Story DM tick
Float Property LastIdlePollTickTime = 0.0 Auto Hidden      ; Game-time (days) of last idle-poll TickScheduler call

; === Quest Sub-Type MCM Toggles (all enabled by default) ===
; The six "Quest kinds" switches are gone (4.0.2): each kind is one step a town's story may hold, and "Story type:
; someone has work for you" (TypeQuestEnabled) alone decides whether anything new comes. The properties stay for
; everything that reads them and always answer true; setting one does nothing, so a save or a settings file that
; still holds "off" for a kind cannot keep it off with no switch left to turn it on again.
Bool Property QuestSubTypeCombatEnabled Hidden
    Bool Function Get()
        Return true
    EndFunction
    Function Set(Bool value)
    EndFunction
EndProperty
Bool Property QuestSubTypeRescueEnabled Hidden
    Bool Function Get()
        Return true
    EndFunction
    Function Set(Bool value)
    EndFunction
EndProperty
Bool Property QuestSubTypeFindItemEnabled Hidden
    Bool Function Get()
        Return true
    EndFunction
    Function Set(Bool value)
    EndFunction
EndProperty
Bool Property QuestSubTypeFactionCombatEnabled Hidden
    Bool Function Get()
        Return true
    EndFunction
    Function Set(Bool value)
    EndFunction
EndProperty
Bool Property QuestSubTypeFactionRescueEnabled Hidden
    Bool Function Get()
        Return true
    EndFunction
    Function Set(Bool value)
    EndFunction
EndProperty
Bool Property QuestSubTypeFactionBattleEnabled Hidden
    Bool Function Get()
        Return true
    EndFunction
    Function Set(Bool value)
    EndFunction
EndProperty
Bool Property QuestAllowVictimDeath = false Auto Hidden
String Property QuestAlliedFaction = "" Auto Hidden
String Property QuestBattleEnemyFaction = "" Auto Hidden  ; faction_battle: validated enemy from DM
Bool Property QuestBattleScheduled = false Auto Hidden  ; faction_battle: waiting for battle to end
Int Property QuestBattleTries = 0 Auto Hidden           ; faction_battle: how often the armies could not be drawn up yet

; CK Property -- quest objective alias (points compass at quest location)
ReferenceAlias Property QuestTargetAlias Auto
Int Property QUEST_OBJECTIVE_ID = 0 AutoReadOnly

; =============================================================================
; TIMER MANAGEMENT
; Two modes: game-time timer for scheduling, real-time timer for monitoring
; =============================================================================

Function StartScheduler()
    ; 4.0: the player arriving somewhere that suits a moment (a town, an inn, home, out of a dungeon, waking up)
    RegisterForModEvent("IntelEngine_Seam", "OnLivingWorldSeam")
    RegisterForModEvent("IntelEngine_DoorKnock", "OnDoorKnock")
    RegisterForModEvent("IntelEngine_InvitedVisit", "OnInvitedVisit")
    RegisterForModEvent("IntelEngine_CourtVisit", "OnCourtVisit")
    RegisterForModEvent("IntelEngine_PostNote", "OnPostNote")
    RegisterForModEvent("IntelEngine_InnPost", "OnInnPost")
    RegisterForModEvent("IntelEngine_AimPaper", "OnAimPaper")
    RegisterForModEvent("IntelEngine_CallerWord", "OnCallerWord")
    RegisterForModEvent("IntelEngine_PostMeeting", "OnPostMeeting")
    RegisterForModEvent("IntelEngine_RulerLetter", "OnRulerLetter")
    RegisterForModEvent("IntelEngine_TalkInPassing", "OnTalkInPassing")
    PushLivingWorldSettings()
    ; StoryEngine asks for the shared game-time timer for Story, NPC and Politics (Core.RequestGameTimeTick
    ; keeps the soonest of its, Schedule's and Battle's requests). Always register the timer even if Story DM is disabled — other systems may be active.
    ; Each system self-gates via its own enabled check.
    ; Clear stale ambush StorageUtil key if ambush isn't active (survives save/load but FactionAmbushActive resets)
    If !FactionAmbushActive
        StorageUtil.UnsetStringValue(Game.GetPlayer(), "Intel_FactionAmbushFaction")
    EndIf
    If IsActive || IsNPCStoryActive || HasLingerNPCs() || QuestActive || FactionAmbushActive
        Core.RequestTick(MONITOR_INTERVAL)
        Core.DebugMsg("Story: StartScheduler - real-time mode (active=" + IsActive + " npcStory=" + IsNPCStoryActive + " quest=" + QuestActive + ")")
    Else
        ; Game-time timer: fires instantly during Wait/Sleep.
        ; Use the SHORTEST interval across all systems (Story, NPC, Politics)
        ; because all scripts share the same quest and the game-time registration
        ; is per-quest — only one can be active. Each system self-gates via elapsed time.
        ; Core.RequestGameTimeTick keeps the soonest request (Battle and Schedule use it too).
        Float storyInterval = 3.0
        If Core != None
            storyInterval = Core.GetStoryClockHours()
        EndIf
        Float npcInterval = NPCTickIntervalHours
        Float politicsInterval = IntelEngine.GetPoliticsTickInterval() as Float
        If politicsInterval <= 0.0
            politicsInterval = 6.0
        EndIf

        Float interval = storyInterval
        If npcInterval > 0.0 && npcInterval < interval
            interval = npcInterval
        EndIf
        If politicsInterval > 0.0 && politicsInterval < interval
            interval = politicsInterval
        EndIf

        Core.RequestGameTimeTick(interval)
        ; Real-time backup: ensures tick fires even at low timescales (timescale 2-6).
        Core.RequestTick(IDLE_POLL_INTERVAL)
        Core.DebugMsg("Story: StartScheduler - game-time mode (interval=" + interval + "h = min of story=" + storyInterval + " npc=" + npcInterval + " politics=" + politicsInterval + ")")
    EndIf
EndFunction

Function SyncHoldRestrictionPolicies()
    IntelEngine.SetHoldRestrictionPolicy("seek_player", HoldPolicySeekPlayer)
    IntelEngine.SetHoldRestrictionPolicy("informant", HoldPolicyInformant)
    IntelEngine.SetHoldRestrictionPolicy("road_encounter", HoldPolicyRoadEncounter)
    IntelEngine.SetHoldRestrictionPolicy("ambush", HoldPolicyAmbush)
    IntelEngine.SetHoldRestrictionPolicy("stalker", HoldPolicyStalker)
    IntelEngine.SetHoldRestrictionPolicy("message", HoldPolicyMessage)
    IntelEngine.SetHoldRestrictionPolicy("quest", HoldPolicyQuest)
EndFunction

Function RestartMonitoring()
    CancelDoorHelp()
    KnockOpenFor = None
    DoorAsking = false
    ; Self-heal Core property if None (old saves where property wasn't in ESP)
    If Core == None
        Quest q = Self as Quest
        Core = q as IntelEngine_Core
        If Core != None
            Debug.Trace("[IntelEngine] StoryEngine: recovered Core property via cast")
        EndIf
    EndIf
    BackFromTheDoor(KnockGuest)     ; (the question they stood at the door for is not up any more)
    ; At a load: a question that was out when the game was saved is not answered any more (Asked.h), so nobody waits for it. One
    ; that has been asked since the load is known to the DLL and stays.
    If PendingStoryType != "" && IntelEngine.ShouldResetPending("storyAnswer", 1.0, Utility.GetCurrentGameTime())
        ClearPending()
    EndIf
    If NPCTickPending && IntelEngine.ShouldResetPending("npcInteraction", 1.0, Utility.GetCurrentGameTime())
        NPCTickPending = false
    EndIf
    ; Nor does the time of whoever was on the way in the game before count: all but a quest's guide are given up below.
    IntelEngine.ClearSystemPending("storyDM")

    ; Initialize tick timestamp so the real-time backup can fire on first interval
    LastStoryTickTime = Utility.GetCurrentGameTime()

    ; Save migration: new properties default to type-zero on old saves
    If NPCTickIntervalHours == 0.0
        NPCTickEnabled = true
        NPCTickIntervalHours = 1.5
        Core.DebugMsg("Story: NPC Social properties initialized (save migration)")
    EndIf

    ; Warm C++ volatile state from StorageUtil (C++ side is empty after game load)
    WarmCooldownMirror()
    WarmStoryTypeCounts()

    ; Repair real-time timers carried over from a prior Skyrim session.
    ClearStaleRealTimeTimers()

    SyncHoldRestrictionPolicies()

    ; Re-push active quest state to C++ (singleton resets on game load)
    If QuestActive && QuestLocationName != ""
        String giverName = ""
        If QuestGiver != None
            giverName = QuestGiver.GetDisplayName()
        EndIf
        IntelEngine.NotifyQuestActive(QuestLocationName, QuestSubType, QuestEnemyType, \
            giverName, QuestBriefing, QuestVictimName, QuestItemName, QuestAlliedFaction)
        Core.DebugMsg("Story: re-pushed quest state to C++ decorator")
    EndIf

    ; Sync auto bio settings to C++ DialogueTracker
    IntelEngine.SetAutoBioEnabled(AutoBioEnabled)
    IntelEngine.SetAutoBioThreshold(AutoBioThreshold)
    WarmBioLineCounts()

    ; Restore orphaned aggression changes from faction couriers (crash/save mid-dispatch)
    If ActiveStoryNPC != None
        Float origAggr = StorageUtil.GetFloatValue(ActiveStoryNPC, "Intel_OrigAggression", -1.0)
        If origAggr >= 0.0
            ActiveStoryNPC.SetActorValue("Aggression", origAggr)
            StorageUtil.UnsetFloatValue(ActiveStoryNPC, "Intel_OrigAggression")
            Core.DebugMsg("Story: restored orphaned aggression on " + ActiveStoryNPC.GetDisplayName())
        EndIf
    EndIf

    ; Clean up NPC Social dispatch on load (packages lost, travel state unrecoverable)
    If IsNPCStoryActive
        Core.DebugMsg("Story: abandoning NPC Social dispatch on load")
        CleanupNPCSocialDispatch()
    EndIf

    ; Recover quest guide walk (packages lost on load, but all state is in properties)
    If QuestGuideActive && QuestGuideNPC != None && QuestLocation != None
        If QuestGuideNPC.IsDead() || QuestGuideNPC.IsDisabled()
            QuestGuideActive = false
            QuestGuideWaiting = false
            ActiveStoryType = ""
            IsActive = false
            Core.DebugMsg("Story: quest guide died/disabled on load, abandoning guide")
        Else
            ; Only our own overrides (here and in the branches below): the guide is in the middle of a
            ; dispatch, and whatever another mod has on them is not ours to strip.
            Core.RemoveIntelPackages(QuestGuideNPC, false)
            PO3_SKSEFunctions.SetLinkedRef(QuestGuideNPC, QuestLocation, Core.IntelEngine_TravelTarget)
            ActorUtil.AddPackageOverride(QuestGuideNPC, Core.TravelPackage_Jog, Core.PRIORITY_TRAVEL, 1)
            Utility.Wait(0.1)
            QuestGuideNPC.EvaluatePackage()
            ; (These go on, and have their time from here.)
            IntelEngine.MarkSystemPending("storyDM", Utility.GetCurrentGameTime())
            Core.DebugMsg("Story: recovered quest guide jog for " + QuestGuideNPC.GetDisplayName())
        EndIf
    ElseIf IsActive && ActiveStoryNPC != None
        ; Abandoned on load. The NPC is wherever the trip had taken them: after the cleanup, one with no
        ; routine of their own is sent home (Core.ReleaseLinger) instead of staying there for good.
        Actor abandonedNPC = ActiveStoryNPC
        If ActiveStoryNPC.IsDead() || ActiveStoryNPC.IsDisabled()
            Int deadSlot2 = Core.FindSlotByAgent(ActiveStoryNPC)
            If deadSlot2 >= 0
                Core.ClearSlot(deadSlot2)
            EndIf
            Core.RemoveIntelPackages(ActiveStoryNPC, false)
            CleanupStoryDispatch()
        ElseIf ActiveStoryType == "ambush" || ActiveStoryType == "ambush_charge" || ActiveStoryType == "stalker" || ActiveStoryType == "ambush_combat"
            ; Sneak/combat/charge phase can't be recovered reliably -- abandon, let NPC go home
            ; Motivation memory persists in SkyrimNet so DM can pick them again
            If ActiveStoryType == "ambush_combat"
                ; Was mid-combat with essential flag -- clean up
                RestoreEssentialAfterAmbush(ActiveStoryNPC)
                ActiveStoryNPC.StopCombat()
                ActiveStoryNPC.SetActorValue("Aggression", 0)
                ActiveStoryNPC.SetActorValue("Confidence", 2)
            ElseIf ActiveStoryType == "stalker"
                ; Sneak package gets stripped by RemoveIntelPackages below
            EndIf
            Core.DebugMsg("Story: abandoning " + ActiveStoryType + " on load (sneak/combat/flee state lost)")
            Int slot = Core.FindSlotByAgent(ActiveStoryNPC)
            If slot >= 0
                Core.ClearSlot(slot)
            EndIf
            Core.RemoveIntelPackages(ActiveStoryNPC)
            CleanupStoryDispatch()
            Core.ReleaseLinger(abandonedNPC)
        Else
            ; Story dispatches are transient ? abandon on load.
            ; Reapplying stale packages causes NPCs to resume old travels even after
            ; manual intervention or completion. The DM will dispatch new stories.
            Core.DebugMsg("Story: abandoning " + ActiveStoryType + " for " + ActiveStoryNPC.GetDisplayName() + " on load")
            Int storySlot = Core.FindSlotByAgent(ActiveStoryNPC)
            If storySlot >= 0
                Core.ClearSlot(storySlot)
            EndIf
            Core.RemoveIntelPackages(ActiveStoryNPC)
            Core.InjectFact(ActiveStoryNPC, "never finished: " + ActiveNarration)
            CleanupStoryDispatch()
            Core.ReleaseLinger(abandonedNPC)
        EndIf
    EndIf
    ; Nobody is on the way to the player now. A save of an earlier build can still hold the visit of somebody who was
    ; called off long ago, and nobody else would set out until that ran out (up to three days).
    IntelEngine_API.PartnerTrip(Game.GetPlayer(), "nobody", "")

    ; Rescue victim safety: if victim ref was lost on load, auto-expire quest
    If QuestActive && QuestSubType == "rescue"
        If QuestVictimNPC == None
            Core.DebugMsg("Story: quest/rescue victim lost on load, expiring quest")
            RemoveQuestMarker()
            CleanupQuest()
        ElseIf !QuestVictimFreed && QuestEnemiesSpawned
            ; Re-apply restrained state on load (runtime state lost on save/load)
            If QuestVictimInFurniture
                ; Furniture victim: just keep DontMove, don't damage health
                QuestVictimNPC.SetDontMove(true)
                Core.DebugMsg("Story: re-applied furniture DontMove on load for " + QuestVictimNPC.GetDisplayName())
            Else
                ; Bleedout victim on save-load: DamageActorValue + EvaluatePackage
                ; re-triggers the bleedout state transition. No SetDontMove — blocks anim.
                QuestVictimNPC.SetNoBleedoutRecovery(true)
                QuestVictimNPC.DamageActorValue("Health", QuestVictimNPC.GetActorValue("Health") + 100.0)
                QuestVictimNPC.EvaluatePackage()
                Core.DebugMsg("Story: re-applied victim bleedout on load for " + QuestVictimNPC.GetDisplayName())
            EndIf
        EndIf
    EndIf

    ; faction_battle recovery: battle schedule is lost on load (Battle.ResetState clears it).
    ; If QuestBattleScheduled persists but the battle system was wiped, fail the quest cleanly.
    If QuestActive && QuestBattleScheduled
        If Core.Battle == None || (!Core.Battle.BattleScheduled && !IntelEngine.IsBattleActive())
            Core.DebugMsg("Story: faction_battle quest - battle schedule lost on load, granting partial credit")
            Debug.Notification(IntelEngine.L("The fighting has ended before you arrived."))
            ; Partial standing for willingness to fight
            If QuestAlliedFaction != ""
                IntelEngine.AdjustPlayerFactionStanding(QuestAlliedFaction, QUEST_STANDING_REWARD / 2)
                String allyName = IntelEngine.GetFactionDisplayName(QuestAlliedFaction)
                If allyName != ""
                    Debug.Notification(IntelEngine.L("The " + allyName + " acknowledge your intent to fight."))
                EndIf
            EndIf
            RemoveQuestMarker()
            CleanupQuest()
        EndIf
    EndIf

    ; Release orphaned linger NPCs on load.
    ; Package overrides (PO3 cosave) survive save/load but linked refs don't,
    ; so lingering NPCs would be stuck sandboxing in place forever.
    Actor player = Game.GetPlayer()

    ; Legacy IntList cleanup (pre-refactor saves that stored FormIDs)
    Int legacyCount = StorageUtil.IntListCount(player, "Intel_StoryLingerNPCs")
    If legacyCount > 0
        Core.DebugMsg("Story: releasing " + legacyCount + " legacy linger NPCs on load")
        Int li = 0
        While li < legacyCount
            Int fid = StorageUtil.IntListGet(player, "Intel_StoryLingerNPCs", li)
            Actor lingerNPC = Game.GetFormEx(fid) as Actor
            If lingerNPC != None
                Core.ReleaseLinger(lingerNPC)
                StorageUtil.UnsetFloatValue(lingerNPC, "Intel_StoryLingerStart")
                StorageUtil.UnsetFloatValue(lingerNPC, "Intel_StoryLingerElapsed")
            EndIf
            li += 1
        EndWhile
    EndIf
    StorageUtil.IntListClear(player, "Intel_StoryLingerNPCs")

    ; Current FormList cleanup (stores Actor refs directly — no FormID round-trip)
    Int lingerCount = StorageUtil.FormListCount(player, "Intel_StoryLingerActors")
    If lingerCount > 0
        Core.DebugMsg("Story: releasing " + lingerCount + " orphaned linger NPCs on load")
        Int li2 = 0
        While li2 < lingerCount
            Actor lingerNPC2 = StorageUtil.FormListGet(player, "Intel_StoryLingerActors", li2) as Actor
            If lingerNPC2 != None
                Core.ReleaseLinger(lingerNPC2)
                StorageUtil.UnsetFloatValue(lingerNPC2, "Intel_StoryLingerStart")
                StorageUtil.UnsetFloatValue(lingerNPC2, "Intel_StoryLingerElapsed")
                StorageUtil.UnsetIntValue(lingerNPC2, "Intel_SocSceneHold")
                ClearSocialHold(lingerNPC2)
            EndIf
            li2 += 1
        EndWhile
    EndIf
    StorageUtil.FormListClear(player, "Intel_StoryLingerActors")

    ; Release orphaned road encounter NPCs on load.
    ; Package overrides survive save/load but linked refs and AI state don't,
    ; so NPCs get stranded with stale packages. Send them home.
    Int encounterCount = StorageUtil.IntListCount(player, "Intel_FakeEncounterNPCs")
    If encounterCount > 0
        Core.DebugMsg("Story: releasing " + encounterCount + " orphaned road encounter NPCs on load")
        Int ei = 0
        While ei < encounterCount
            Int efid = StorageUtil.IntListGet(player, "Intel_FakeEncounterNPCs", ei)
            Actor encounterNPC = Game.GetFormEx(efid) as Actor
            If encounterNPC != None
                ClearRoadEncounterTravelState(encounterNPC)
                StorageUtil.UnsetStringValue(encounterNPC, "Intel_FakeEncounterNarration")
                StorageUtil.UnsetIntValue(encounterNPC, "Intel_FakeEncounterInteracted")
                StorageUtil.UnsetFloatValue(encounterNPC, "Intel_FakeEncounterGreetTime")
                StorageUtil.UnsetFloatValue(encounterNPC, "Intel_FakeEncounterElapsed")
                StorageUtil.UnsetFloatValue(encounterNPC, "Intel_FakeEncounterTime")
                ; Sent home at once only when they are not around the player: someone the player had just been
                ; talking to on the road was gone from the scene after every load. Nearby, they are let go
                ; and walk (Core.ReleaseLinger sends home those who have no routine of their own).
                Cell encounterCell = encounterNPC.GetParentCell()
                If encounterCell != None && encounterCell.IsAttached()
                    Core.ReleaseLinger(encounterNPC)
                Else
                    encounterNPC.MoveToMyEditorLocation()
                EndIf
            EndIf
            ei += 1
        EndWhile
        StorageUtil.IntListClear(player, "Intel_FakeEncounterNPCs")
    EndIf

    IntelEngine.StoryLoadRecovered(true)
    StartScheduler()
EndFunction

; Game-time timer -- fires for scheduling new candidates
Event OnUpdateGameTime()
    Core.DebugMsg("Story: OnUpdateGameTime fired (gameTime=" + Utility.GetCurrentGameTime() + ")")
    ; Register FIRST so the timer chain survives even if processing errors out.
    ; StoryEngine asks for the game-time timer for Story, NPC and Politics (shared quest).
    StartScheduler()

    ; Safety net: clean up lingering NPCs even if real-time timer died
    CheckStoryLingerCleanup()
    ; Check rescued NPC deaths on game-time tick (no need for real-time polling)
    CheckRescuedNPCDeaths()
    ; Nobody is left seeking the player for a story that ended.
    SweepOrphanStorySlots(false)
    ; Re-kick real-time monitoring if linger NPCs still exist
    If HasLingerNPCs()
        Core.RequestTick(MONITOR_INTERVAL)
    EndIf
    ; Do NOT set LastStoryTickTime here — it's set inside TickScheduler
    ; only when the Story DM actually runs. Setting it here would reset the
    ; elapsed-time check to 0 on every shared-timer fire (e.g., every 1.5h for NPC ticks).
    TickScheduler()
EndEvent

; Real-time timer -- fires for arrival monitoring + linger proximity + quest monitoring
Event OnUpdate()
    ; Register FIRST so the loop survives even if processing errors out.
    ; (Same pattern as Travel.OnUpdate — timer chain must never break.)
    Bool walkers = Core.WalkHomePending()
    Bool needsRealTime = IsActive || IsNPCStoryActive || HasLingerNPCs() || QuestActive || FactionAmbushActive || walkers
    If needsRealTime
        Core.RequestTick(MONITOR_INTERVAL)
    EndIf

    CheckRoadEncounterProximity()
    CheckStoryLingerCleanup()
    CheckFactionAmbushCleanup()
    If walkers
        ; Someone walking home or back: their day goes on the moment they are there, not at the next hourly sweep.
        Core.CheckWalkHomeActors()
    EndIf
    Core.SweepIfDue()


    ; Quest monitoring (runs independently of IsActive)
    If QuestActive && !QuestCourierPending
        If QuestGuideActive
            CheckQuestGuide()
        EndIf
        CheckQuestProximity()
        CheckQuestExpiry()
    EndIf

    ; Monitor both dispatch systems independently
    If IsActive
        CheckStoryNPCArrival()
    EndIf
    If IsNPCStoryActive
        CheckNPCSocialArrival()
    EndIf
    IntelEngine_Pair.Watch(Core, IsActive, ActiveStoryNPC)     ; 4.3: whoever comes along with a visitor

    ; If processing above created new work (e.g. FinishArrivalWithLinger added linger NPCs),
    ; ensure real-time monitoring is running even if we skipped it above.
    If !needsRealTime && (IsActive || IsNPCStoryActive || HasLingerNPCs() || QuestActive || FactionAmbushActive || Core.WalkHomePending())
        Core.RequestTick(MONITOR_INTERVAL)
    ElseIf !needsRealTime
        ; Idle: only keep the real-time backup poll alive. Calling StartScheduler here re-registered the
        ; game-time timer on every tick, so it never fired. It is already pending: StartScheduler runs on
        ; load, settings changes, dispatch end and in OnUpdateGameTime.
        Core.RequestTick(IDLE_POLL_INTERVAL)
    EndIf

    ; Idle-poll: trigger TickScheduler based on game-time elapsed.
    ; Runs in BOTH real-time and idle modes — background events (ambush, quest, linger)
    ; must NOT block story/politics/NPC ticks from firing.
    Float now = Utility.GetCurrentGameTime()
    Float storyInterval = 3.0
    If Core != None
        storyInterval = Core.GetStoryClockHours()
    EndIf
    Float npcInterval = NPCTickIntervalHours
    Float politicsInterval = IntelEngine.GetPoliticsTickInterval() as Float
    If politicsInterval <= 0.0
        politicsInterval = 6.0
    EndIf
    Float minInterval = storyInterval
    If npcInterval > 0.0 && npcInterval < minInterval
        minInterval = npcInterval
    EndIf
    If politicsInterval > 0.0 && politicsInterval < minInterval
        minInterval = politicsInterval
    EndIf
    Float intervalDays = minInterval / 24.0
    Float sinceLastTick = now - LastIdlePollTickTime
    If sinceLastTick >= intervalDays
        Core.DebugMsg("Story: OnUpdate idle-poll - triggering TickScheduler (elapsed=" + (sinceLastTick * 24.0) + "h, threshold=" + minInterval + "h)")
        LastIdlePollTickTime = now
        TickScheduler()
    EndIf
    ; The ordinary clock takes priority. A quiet return uses the same hourly
    ; gate, active-story checks, budget and interruption rules as any arrival.
    If !IsActive && !ArrivalHandling && LivingWorldLevel > 0 && (now - LastStoryTickTime) * 24.0 >= 1.0
        Int returnSeam = IntelEngine_Speech.TakeReturnSeam()
        If returnSeam > 0
            OnLivingWorldSeam("IntelEngine_Seam", "", returnSeam as Float, None)
        EndIf
    EndIf

    ; Belt-and-suspenders: if nothing needs real-time AND this OnUpdate was the last one
    ; (needsRealTime was true at the top but everything got cleaned up during processing),
    ; ensure game-time scheduling is alive.
    If needsRealTime && !IsActive && !IsNPCStoryActive && !HasLingerNPCs() && !QuestActive && !FactionAmbushActive && !Core.WalkHomePending()
        Core.DebugMsg("Story: OnUpdate - transitioning real-time to game-time (all flags cleared). Calling StartScheduler.")
        StartScheduler()
        Core.DebugMsg("Story: OnUpdate - StartScheduler returned after transition")
    EndIf
EndEvent

; =============================================================================
; CORE SCHEDULER LOOP (V2 -- Dungeon Master)
; =============================================================================

Function TickScheduler()
    If Core == None
        Debug.Trace("[IntelEngine] TickScheduler: Core is None - aborting")
        return
    EndIf
    Core.DebugMsg("Story: TickScheduler - running (IsActive=" + IsActive + ", storyEnabled=" + Core.IsStoryEngineEnabled() + ")")

    ; 4.3: nobody is sent to anybody, and nothing else of ours begins, while the game plays its own opening (Rikke was walked up to
    ; Tullius beside the prisoners' cart, 2026-12-24).
    If IntelEngine_Speech.InOpening()
        Core.DebugMsg("Story: TickScheduler - the game's own opening, nothing begins")
        return
    EndIf

    ; Save migration: old saves have separate Bool properties, migrate to Int policy
    If DangerZonePolicy == 0 && (BlockCiviliansInDanger || BlockAllInDanger)
        If BlockAllInDanger
            DangerZonePolicy = 3
        ElseIf BlockCiviliansInDanger
            DangerZonePolicy = 1
        EndIf
        Core.DebugMsg("Story: migrated danger zone policy to " + DangerZonePolicy)
    EndIf

    ; Sync danger zone policy to C++
    IntelEngine.SetDangerZonePolicy(DangerZonePolicy)
    IntelEngine.SetPlayerHomePolicy(PlayerHomePolicy)

    SyncHoldRestrictionPolicies()

    ; NPC-to-NPC tick (self-gates via own interval)
    TickNPCInteractions()

    ; Politics tick (self-gates via own interval). Politics used to rely on
    ; OnUpdateGameTime, but StartScheduler re-registering RegisterForSingleUpdateGameTime
    ; on every idle-poll meant the game-time timer kept getting reset and never fired.
    ; Driving Politics from the shared TickScheduler matches how Story DM and NPC DM
    ; already work and makes politics ticks fire reliably during real-time play.
    If Core != None && Core.Politics != None
        Core.Politics.TickNow()
    EndIf

    ; Safety net: return stranded fake encounter NPCs
    CleanupStrandedEncounters()

    ; Enemies and bodies of quests that are over, once the player is no longer there
    RemoveQuestSpawnsUnseen()

    ; Monitor rescued NPCs for death (game-time is sufficient — no urgency)
    CheckRescuedNPCDeaths()

    ; Whoever made way for a quest giver comes after all
    ComesAfterAll()

    ; --- Self-gate: Story DM only fires when its own interval has elapsed ---
    ; The shared game-time timer fires at the shortest interval (may be politics or NPC DM).
    Float storyInterval = 3.0
    If Core != None
        storyInterval = Core.GetStoryClockHours()
    EndIf
    Float storyNow = Utility.GetCurrentGameTime()
    Float lookNow = Utility.GetCurrentRealTime()
    ; 4.3 (F13): one look at a time. After a night's sleep the waking and the clock ask for one in the same second, each in a
    ; thread of its own, and both got it: two rounds of questions, one moment counted twice (25 December 2026). From here to
    ; the two lines that take the look nothing is called, so no other thread comes in between.
    Float storyElapsed = (storyNow - LastStoryTickTime) * 24.0  ; days to hours
    If storyElapsed < storyInterval || LookIsOn(lookNow)
        return
    EndIf
    _lookSince = lookNow
    LastStoryTickTime = storyNow
    Core.DebugMsg("Story: TickScheduler - story interval reached (" + storyElapsed + "h >= " + storyInterval + "h)")
    LookForStory()
    _lookSince = 0.0
EndFunction

Float _lookSince = 0.0      ; when the look that is on began, in real seconds; 0 = none is
Float Property STORY_LOOK_SECONDS = 60.0 AutoReadOnly

Bool Function LookIsOn(Float lookNow)
    {Is somebody looking for a story right now? Calls nothing outside, on purpose. A mark older than STORY_LOOK_SECONDS, or from
    before the game was started anew (that clock begins at zero), is of a look that never came to its end and does not count. One a
    little newer than now does (as with Core.SlotIsClaimed).}
    Float age = lookNow - _lookSince
    Return _lookSince > 0.0 && age < STORY_LOOK_SECONDS && age > -STORY_LOOK_SECONDS
EndFunction

Float _heldBackAt = -1.0    ; the LastStoryTickTime of a clock tick the director held back: nobody has looked then

Bool Function LookedThisHour(Float gameNow)
    {Has the dungeon master looked within the last game hour? A clock tick the director held back is no look: one in a bad
    moment used up the hour, and when the player came into the inn three minutes later nobody looked (16 December 2026).
    Calls nothing outside, on purpose.}
    Return (gameNow - LastStoryTickTime) * 24.0 < 1.0 && LastStoryTickTime != _heldBackAt
EndFunction

Function LookForStory()
    {The look itself. TickScheduler alone calls it, once at a time.}

    ; --- Player-centric Story DM tick (only if enabled) ---
    If !Core.IsStoryEngineEnabled()
        Core.DebugMsg("Story: TickScheduler - story engine disabled, skipping DM call")
        return
    EndIf

    If IsActive
        ; C++ watchdog: 6h timeout (stories legitimately run for hours, but not this long).
        ; Also catches stale flags from save reloads (DLL loads fresh, has no record).
        ; An NPC that already arrived (ArrivalHandling latch, set by OnStoryNPCArrived) is not stuck.
        If ArrivalHandling
            Core.DebugMsg("Story: TickScheduler - arrival in progress, watchdog skipped")
            return
        EndIf
        If IntelEngine.ShouldResetPending("storyDM", 6.0, Utility.GetCurrentGameTime())
            ; A long wait/sleep can pass the timeout before the arrival poll runs; check arrival first.
            CheckStoryNPCArrival()
            If ArrivalHandling || !IsActive
                return
            EndIf
            Core.DebugMsg("Story: watchdog reset IsActive (stuck or stale)")
            IntelEngine_Speech.NoteTrouble(None, "clean", "story")
            Actor staleNPC = ActiveStoryNPC
            If ActiveStoryNPC != None
                Core.InjectFact(ActiveStoryNPC, "never finished: " + ActiveNarration)
            EndIf
            ReleaseStaleStoryNPC()
            CleanupStoryDispatch()
            ; Somewhere on the way: one with no routine of their own is sent home instead of staying there.
            If staleNPC != None
                Core.ReleaseLinger(staleNPC)
            EndIf
            ; Don't fall through to dispatch a new story in the same tick —
            ; let the next scheduled tick handle it after the system settles.
            return
        EndIf
    EndIf

    ; A message or quest courier who has arrived is still being handled: IsActive is switched off for those
    ; the moment they arrive, and the handler then narrates and waits for the player's answer. A new story
    ; started in that window replaced the active NPC under the running handler, which then finished its
    ; work on the wrong NPC and left the courier in the slot.
    If !IsActive && ArrivalHandling
        Float arrivalNow = Utility.GetCurrentGameTime()
        If ArrivalPendingSince <= 0.0 || arrivalNow < ArrivalPendingSince || ArrivalPendingGeneration != DispatchGeneration
            ArrivalPendingSince = arrivalNow
            ArrivalPendingGeneration = DispatchGeneration
        ElseIf arrivalNow - ArrivalPendingSince > 2.0 / 24.0
            ; No handler takes two game hours: it is gone, and nothing else would end this state.
            Core.DebugMsg("Story: arrival handling never finished - cleaning up")
            ArrivalPendingSince = 0.0
            Actor strandedNPC = ActiveStoryNPC
            ReleaseStaleStoryNPC()
            CleanupStoryDispatch()
            If strandedNPC != None
                Core.ReleaseLinger(strandedNPC)
            EndIf
        Else
            Core.DebugMsg("Story: TickScheduler - arrival in progress, no new story")
        EndIf
        return
    EndIf
    ArrivalPendingSince = 0.0

    If !IsActive
        ; 4.0: the director paces moments (a budget, a rest after a big one, bad moments). A seam has asked it already.
        If !SeamApproved && !IntelEngine.LivingWorldMayDeliver(0, false)
            _heldBackAt = LastStoryTickTime     ; (an arrival may still have its look: LookedThisHour)
            Core.DebugMsg("Story: TickScheduler - the director holds this clock tick back")
            return
        EndIf
        Actor player = Game.GetPlayer()
        If !player.IsInCombat()
            ; 4.3: one question at a time. After a day waited or slept away the answer to the one before may still be on
            ; its way: a second one beside it was paid for and thrown away, or cost the first one its story.
            If PendingStoryType != "" && !IntelEngine.ShouldResetPending("storyAnswer", 1.0, Utility.GetCurrentGameTime())
                Core.DebugMsg("Story: TickScheduler - the last question is not answered yet, no second one beside it")
                return
            EndIf
            String excludeList = BuildExcludeList(player)
            If AllStoryTypesExcluded(excludeList)
                Core.DebugMsg("Story: TickScheduler - all player-facing types excluded, skipping DM call")
                return
            EndIf

            ; 4.0: a faction that holds the player for an enemy sends men after them now and then. Before 4.0 this
            ; was one of the dungeon master's choices; the director judges people one by one and a faction is nobody,
            ; so above Classic it had no way to happen any more. The DLL says whether one comes at this moment
            ; (Patrols.h); everything else is the same handler as before, with its own checks.
            If LivingWorldLevel > 0 && StringUtil.Find(", " + excludeList + ", ", ", faction_ambush, ") < 0
                String patrol = IntelEngine.FactionPatrolDue()
                If patrol != ""
                    Bool wasActive = FactionAmbushActive
                    ; (The clock is set before the handler, which takes some seconds: no second look meanwhile.)
                    Float lookedAt = LastStoryTickTime
                    LastStoryTickTime = Utility.GetCurrentGameTime()
                    HandleFactionAmbushDispatch("their patrol had orders to bring the traveller down", patrol)
                    If FactionAmbushActive && !wasActive
                        IntelEngine.FactionPatrolSent()
                        return
                    EndIf
                    LastStoryTickTime = lookedAt
                    Core.DebugMsg("Story: no patrol went out after all; the dungeon master looks as usual")
                ElseIf PursuitComes()
                    return
                EndIf
            EndIf

            ; 4.0: a faction the player stands well with asks them for help now and then (a fort of its enemy to clear,
            ; one of its people held there, a battle of its war). Before 4.0 the dungeon master chose these from the
            ; political climate; above Classic the director judges people one by one and a faction is nobody, so they
            ; came only as the leftover of a quest nobody else fitted, next to never. The DLL decides from the climate
            ; whether one comes at this moment (FactionQuests.h: the director's own budget and spacing let this moment
            ; land already, no private moment, nowhere nobody could come); the dungeon master's handler takes it from
            ; there with all its checks, as if the dungeon master had written it (its soldier is one of the faction near
            ; the player: nobody comes from afar for it).
            If LivingWorldLevel > 0 && !QuestActive
                String factionQuest = IntelEngine.FactionQuestDue(PackToggleBitmask())
                If factionQuest != ""
                    Float lookedAtQuest = LastStoryTickTime
                    LastStoryTickTime = Utility.GetCurrentGameTime()
                    _questRefusal = "the lines above say why"
                    OnDungeonMasterResponse(factionQuest, 1)
                    If QuestActive
                        IntelEngine.FactionQuestSent()
                        ; Counted for the director's pace with the soldier who brings it (the dungeon master's path counts
                        ; nobody for a faction's quest: it has no candidate of its own).
                        If ActiveStoryNPC != None
                            IntelEngine.LivingWorldMomentDispatched(ActiveStoryNPC, "quest")
                        EndIf
                        return
                    EndIf
                    LastStoryTickTime = lookedAtQuest
                    Core.DebugMsg("Story: no faction's quest went out after all (" + LastQuestRefusal() + "); the dungeon master looks as usual")
                EndIf
            EndIf

            ; Populate recent gossip for DM context (read from StorageUtil, pass to C++)
            Int gossipCount = StorageUtil.StringListCount(player, "Intel_SocialLog_Type")
            If gossipCount > 0
                String gossipLines = ""
                Int gi = gossipCount - 1
                ; The last exchanges remain in the journal. Only current ones go to the Director, within
                ; the same ten days as Rumors::Trail.Fresh. Older or undated rows cannot prove an account
                ; still stands. Never go looking farther back than the last five rows.
                Float gossipNow = Utility.GetCurrentGameTime()
                Int gossipTimes = StorageUtil.FloatListCount(player, "Intel_SocialLog_Time")
                While gi >= 0 && gi >= gossipCount - 5 && gossipTimes == gossipCount
                    Float toldOn = StorageUtil.FloatListGet(player, "Intel_SocialLog_Time", gi)
                    If toldOn >= 0.0 && gossipNow >= toldOn && gossipNow - toldOn <= 10.0
                        String gNpc1 = StorageUtil.StringListGet(player, "Intel_SocialLog_NPC1", gi)
                        String gNpc2 = StorageUtil.StringListGet(player, "Intel_SocialLog_NPC2", gi)
                        String gText = StorageUtil.StringListGet(player, "Intel_SocialLog_Text", gi)
                        String gLoc = StorageUtil.StringListGet(player, "Intel_SocialLog_Location", gi)
                        String gStart = "- "
                        If gLoc != ""
                            gStart = "- [" + gLoc + "] "
                        EndIf
                        If StorageUtil.StringListGet(player, "Intel_SocialLog_Type", gi) == "npc_interaction"
                            gText = BuildInteractionLine(gNpc1, gText, gNpc2) ; fix87: interactions are not "told"
                        Else
                            gStart += gNpc1 + " told " + gNpc2 + ": "
                        EndIf
                        gossipLines = IntelEngine_API.LongText(gossipLines, gStart)
                        gossipLines = IntelEngine_API.LongText(gossipLines, gText)
                        gossipLines = IntelEngine_API.LongText(gossipLines, "\n")
                    EndIf
                    gi -= 1
                EndWhile
                IntelEngine.SetRecentGossipContext(gossipLines)
            Else
                IntelEngine.SetRecentGossipContext("")
            EndIf

            ; Async path: snapshot on main thread (fast), then build context+JSON on
            ; worker thread. OnStoryDMContextReady fires the LLM call on completion.
            ; Eliminates ~30-60ms main-thread stutter from synchronous SQL + actor scans.
            PendingStoryType = "dm_analysis"
            IntelEngine.MarkSystemPending("storyAnswer", Utility.GetCurrentGameTime())
            IntelEngine.BeginAsyncStoryDMTick(7, LongAbsenceDaysConfig, excludeList, \
                Self, "IntelEngine_StoryEngine", "OnStoryDMContextReady")
        EndIf
    EndIf
EndFunction

Float ArrivalPendingSince = 0.0
Bool SeamApproved = false

Function PushLivingWorldSettings()
    ; Restore the saved opt-outs on scheduler startup, before anyone asks for local news.
    IntelEngine_Speech.SocialSceneKinds(NPCTickEnabled && TypeNPCInteractionEnabled, NPCTickEnabled && TypeNPCGossipEnabled)
    IntelEngine.SetLivingWorldSettings(LivingWorldLevel, LivingWorldInterruptions, LivingWorldQuestNpcs, LivingWorldPacing, \
        LivingWorldWaitDays, LivingWorldLifeDays, LivingWorldSkippedTime, !LivingWorldNoGreetings, LivingWorldHomedStay, \
        !LivingWorldNoRealDeaths, LivingWorldRetainersStay)
    IntelEngine_Speech.DirectorShape(LivingWorldDrama + 1, LivingWorldPhase + 1)
    IntelEngine_Speech.ArcTitleShare(LivingWorldTitleShare)
    IntelEngine.ArcTitleStories(LivingWorldTitleStories)
    IntelEngine_Courtship.Allow(!LivingWorldNoCourtship)
    IntelEngine_Speech.WritingKinds(!LivingWorldNoFullLetters, !LivingWorldNoOwnAims)
    IntelEngine_Speech.TownTalkSwitches(!TownTalkNoEveryday, !TownTalkNoPassing)
    IntelEngine_Speech.QuestLimit(QuestNoTimeLimit)
EndFunction

Function SetLivingWorldSetting(String settingKey, Float value)
    {One living-world setting from the settings page, the dashboard or the MCM; the choices clamp to 0..2.}
    Int choice = value as Int
    If choice < 0
        choice = 0
    ElseIf choice > 2
        choice = 2
    EndIf
    If settingKey == "livingWorldLevel"
        LivingWorldLevel = choice
    ElseIf settingKey == "livingWorldInterruptions"
        LivingWorldInterruptions = choice
    ElseIf settingKey == "livingWorldQuestNpcs"
        LivingWorldQuestNpcs = choice
    ElseIf settingKey == "livingWorldPacing"
        LivingWorldPacing = choice
    ElseIf settingKey == "livingWorldIntensity"
        LivingWorldDrama = choice - 1
    ElseIf settingKey == "livingWorldPhaseLength"
        LivingWorldPhase = choice - 1
    ElseIf settingKey == "livingWorldVisitTension"
        LivingWorldNoVisitTension = value <= 0.5
    ElseIf settingKey == "livingWorldCourtship"
        LivingWorldNoCourtship = value <= 0.5
    ElseIf settingKey == "livingWorldWaitDays" && value >= 1.0
        LivingWorldWaitDays = value
    ElseIf settingKey == "livingWorldLifeDays" && value >= 1.0
        LivingWorldLifeDays = value
    ElseIf settingKey == "livingWorldSkippedTime"
        LivingWorldSkippedTime = value > 0.5
    ElseIf settingKey == "livingWorldTitleStories"
        LivingWorldTitleStories = value > 0.5
    ElseIf settingKey == "livingWorldTitleShare"
        LivingWorldTitleShare = choice
    ElseIf settingKey == "livingWorldGreetings"
        LivingWorldNoGreetings = value <= 0.5
    ElseIf settingKey == "livingWorldHomedStay"
        LivingWorldHomedStay = value > 0.5
    ElseIf settingKey == "livingWorldRetainersStay"
        LivingWorldRetainersStay = value > 0.5
    ElseIf settingKey == "livingWorldRealDeaths"
        LivingWorldNoRealDeaths = value <= 0.5
    ElseIf settingKey == "livingWorldFullLetters"
        LivingWorldNoFullLetters = value <= 0.5
    ElseIf settingKey == "livingWorldOwnAims"
        LivingWorldNoOwnAims = value <= 0.5
    ElseIf settingKey == "townTalkEveryday"
        TownTalkNoEveryday = value <= 0.5
    ElseIf settingKey == "townTalkOverheard"
        TownTalkNoPassing = value <= 0.5
    ElseIf settingKey == "innkeeperNews"
        TownTalkNoInnNews = value <= 0.5      ; (IntelEngine_Arcs asks for it: OnArrived)
    ElseIf settingKey == "questNoTimeLimit"
        QuestNoTimeLimit = value > 0.5
    EndIf
    PushLivingWorldSettings()
EndFunction

Event OnLivingWorldSeam(String eventName, String strArg, Float numArg, Form sender)
    {4.0: the player arrived somewhere that suits a moment. If the director lets one land now, the dungeon master
    looks at once instead of waiting for its clock (at most once a game hour).}
    If Core == None || !Core.IsStoryEngineEnabled() || IsActive || ArrivalHandling
        Return
    EndIf
    If LookedThisHour(Utility.GetCurrentGameTime())
        Return
    EndIf
    Int seam = numArg as Int
    If !IntelEngine.LivingWorldMayDeliver(seam, false)
        Return
    EndIf
    ; (The clock's own look may have begun meanwhile, or before the night was over: that is the one, and it is not begun anew.)
    Float lookNow = Utility.GetCurrentRealTime()
    Float seamNow = Utility.GetCurrentGameTime()
    If LookIsOn(lookNow) || LookedThisHour(seamNow)
        Return
    EndIf
    LastStoryTickTime = 0.0
    Core.DebugMsg("Story: seam " + seam + " - the dungeon master looks now")
    SeamApproved = true
    SweepOrphanStorySlots(true)
    TickScheduler()
    SeamApproved = false
EndEvent

Function DebugTwoLooks()
    {Test hook (4.3, F13): the story's clock is due and the player wakes in the same instant, each in a thread of its own, as after a
    night's sleep. IntelEngine.log then has one round of questions ("[Director] asking about"), not two.}
    LastStoryTickTime = Utility.GetCurrentGameTime() - 1.0
    SendModEvent("IntelEngine_Seam", "", 5.0)
    TickScheduler()
EndFunction

Function SweepOrphanStorySlots(Bool atLoad)
    {A "story" slot nobody watches any more: its story is over, or the game's record of the slots and this script's
    disagree after a load. Its NPC kept the jog-to-the-player package and went on seeking the player across cells for
    good ("General Tullius follows me out to Riverwood", ended only by Clear in the menu). Whoever holds such a slot
    and has no part in a story that is running is given back: at once on a load, else when seen so twice (a dispatch
    that is just beginning has its slot a moment before its story).}
    If Core == None
        return
    EndIf
    Int i = 0
    While i < Core.SlotStates.Length
        If Core.SlotStates[i] != 0 && Core.SlotTaskTypes[i] == "story"
            ReferenceAlias slotAlias = Core.GetAgentAlias(i)
            Actor agent = None
            If slotAlias != None
                agent = slotAlias.GetActorReference()
            EndIf
            If agent != None && HoldsActor(agent)
                StorageUtil.UnsetIntValue(agent, "Intel_StoryOrphan")
            ElseIf agent == None || atLoad || StorageUtil.GetIntValue(agent, "Intel_StoryOrphan", 0) == 1
                If agent != None
                    StorageUtil.UnsetIntValue(agent, "Intel_StoryOrphan")
                    Core.DebugMsg("Story: slot " + i + " kept " + agent.GetDisplayName() + " for a story that is over -> given back")
                EndIf
                Core.ClearSlot(i)
                If agent != None && !agent.IsDead()
                    Core.ReleaseLinger(agent)
                EndIf
            Else
                StorageUtil.SetIntValue(agent, "Intel_StoryOrphan", 1)
            EndIf
        EndIf
        i += 1
    EndWhile
EndFunction

Int ArrivalPendingGeneration = 0

Function ReleaseStaleStoryNPC()
    {Give the active story NPC back when the story is reset from outside. Resetting only the story left its
    "story" slot, its busy flag and its jog-to-the-player override on the NPC for good: nothing else looks
    after story slots.}
    If ActiveStoryNPC == None
        return
    EndIf
    Int staleSlot = Core.FindSlotByAgent(ActiveStoryNPC)
    If staleSlot >= 0 && Core.SlotTaskTypes[staleSlot] == "story"
        StorageUtil.SetStringValue(ActiveStoryNPC, "Intel_Result", "abandoned")
        Core.ClearSlot(staleSlot)
    ElseIf staleSlot < 0
        Core.RemoveIntelPackages(ActiveStoryNPC)
    EndIf
EndFunction

Function OnStoryDMContextReady(String contextJson)
    If contextJson == ""
        ClearPending()
        return
    EndIf
    If StringUtil.GetNthChar(contextJson, 0) == "?"
        ResolveStoryAnswer(StringUtil.Substring(contextJson, 1), 1, false, true)
        Return
    EndIf
    If StringUtil.GetNthChar(contextJson, 0) == "!"
        SendStoryLLMRequest("intel_story_grievance", "OnGrievanceResponse", StringUtil.Substring(contextJson, 1))
        Return
    EndIf
    SendStoryLLMRequest("intel_story_dm", "OnDungeonMasterResponse", contextJson)
EndFunction

Function OnGrievanceResponse(String response, Int success)
    String verified = ""
    If success == 1
        verified = IntelEngine_Speech.GrievanceAnswer(response)
    EndIf
    If verified == ""
        ClearPending()
        Return
    EndIf
    ResolveStoryAnswer(verified, 1, true)
EndFunction

Bool Function IsNPCToNPCType()
    {Returns true if current active story type targets another NPC (not the player).}
    return (ActiveStoryType == "npc_interaction" || ActiveStoryType == "npc_gossip")
EndFunction

String Function BuildExcludeList(Actor player)
    ; Pack MCM toggles into bitmask for C++ (avoids stale bytecode + substring bug)
    ; Bit order: 0=seekPlayer, 1=informant, 2=roadEncounter, 3=ambush, 4=stalker,
    ; 5=message, 6=quest, 7=factionAmbush, 8=questCombat, 9=questRescue,
    ; 10=questFindItem, 11=questFactionCombat, 12=questFactionRescue, 13=questFactionBattle
    Int toggles = 0
    If TypeSeekPlayerEnabled
        toggles += 1     ; bit 0
    EndIf
    If TypeInformantEnabled
        toggles += 2     ; bit 1
    EndIf
    If TypeRoadEncounterEnabled
        toggles += 4     ; bit 2
    EndIf
    If TypeAmbushEnabled
        toggles += 8     ; bit 3
    EndIf
    If TypeStalkerEnabled
        toggles += 16    ; bit 4
    EndIf
    If TypeMessageEnabled
        toggles += 32    ; bit 5
    EndIf
    If TypeQuestEnabled
        toggles += 64    ; bit 6
    EndIf
    If TypeFactionAmbushEnabled
        toggles += 128   ; bit 7
    EndIf
    If QuestSubTypeCombatEnabled
        toggles += 256   ; bit 8
    EndIf
    If QuestSubTypeRescueEnabled
        toggles += 512   ; bit 9
    EndIf
    If QuestSubTypeFindItemEnabled
        toggles += 1024  ; bit 10
    EndIf
    If QuestSubTypeFactionCombatEnabled
        toggles += 2048  ; bit 11
    EndIf
    If QuestSubTypeFactionRescueEnabled
        toggles += 4096  ; bit 12
    EndIf
    If QuestSubTypeFactionBattleEnabled
        toggles += 8192  ; bit 13
    EndIf

    ; Environment flags
    Int envFlags = 0
    Cell pCell = player.GetParentCell()
    If pCell != None && pCell.IsInterior()
        envFlags += 1    ; bit 0 = isInterior
    EndIf
    If IntelEngine.IsPlayerInDangerousLocation()
        envFlags += 2    ; bit 1 = isDangerous
    EndIf

    ; C++ builds the exclude string (exact match dedup, no substring bugs)
    String result = IntelEngine.BuildExcludeList(toggles, envFlags)
    Core.DebugMsg("BuildExcludeList: [" + result + "] (ambush=" + TypeAmbushEnabled + " message=" + TypeMessageEnabled + " quest=" + TypeQuestEnabled + ")")
    return result
EndFunction

Bool Function AllStoryTypesExcluded(String excludeList)
    ; Match whole tokens in the native ", "-separated list, not quest sub-types.
    String types = ", " + excludeList + ", "
    return StringUtil.Find(types, ", seek_player, ") >= 0 && \
        StringUtil.Find(types, ", informant, ") >= 0 && \
        StringUtil.Find(types, ", road_encounter, ") >= 0 && \
        StringUtil.Find(types, ", ambush, ") >= 0 && \
        StringUtil.Find(types, ", stalker, ") >= 0 && \
        StringUtil.Find(types, ", message, ") >= 0 && \
        StringUtil.Find(types, ", quest, ") >= 0 && \
        StringUtil.Find(types, ", faction_ambush, ") >= 0
EndFunction

; =============================================================================
; NPC SOCIAL TICK (independent of player-centric tick)
; =============================================================================

Function TickNPCInteractions()
    ; Native local news also reads these switches when no social tick can run.
    IntelEngine_Speech.SocialSceneKinds(NPCTickEnabled && TypeNPCInteractionEnabled, NPCTickEnabled && TypeNPCGossipEnabled)
    If !NPCTickEnabled
        return
    EndIf
    If !TypeNPCInteractionEnabled && !TypeNPCGossipEnabled
        return
    EndIf
    Float currentTime = Utility.GetCurrentGameTime()

    If NPCTickPending
        If IntelEngine.ShouldResetPending("npcInteraction", 1.0, currentTime)
            Core.DebugMsg("NPC DM: watchdog reset NPCTickPending (stuck or stale)")
            IntelEngine_Speech.NoteTrouble(None, "clean", "scene")
            NPCTickPending = false
        Else
            return
        EndIf
    EndIf

    Float intervalDays = NPCTickIntervalHours / 24.0
    If LastNPCTickTime > 0.0 && (currentTime - LastNPCTickTime) < intervalDays
        return
    EndIf

    LastNPCTickTime = currentTime
    NPCTickPending = true
    IntelEngine.MarkSystemPending("npcInteraction", currentTime)

    ; Async path: snapshot on main thread (fast), build context+JSON on worker thread,
    ; OnNPCDMContextReady fires the LLM call once the prepared JSON is ready.
    ; Eliminates ~20-50ms main-thread stutter from synchronous SQL + actor scans.
    IntelEngine.BeginAsyncNPCDMTick(4, Self, "IntelEngine_StoryEngine", "OnNPCDMContextReady")
EndFunction

Function OnNPCDMContextReady(String contextJson)
    If contextJson == "" || !NPCTickEnabled || (!TypeNPCInteractionEnabled && !TypeNPCGossipEnabled)
        NPCTickPending = false
        IntelEngine.ClearSystemPending("npcInteraction")
        return
    EndIf
    ; Inline the LLM request so we can clear NPCTickPending on failure.
    ; SendStoryLLMRequest only clears PendingStoryType (storyDM watchdog), not the
    ; npcInteraction watchdog — we'd otherwise leak pending state for ~1h on failure.
    Int result = IntelEngine_API.Ask("intel_story_npc_dm", "intel_story_dm", contextJson, Self, "IntelEngine_StoryEngine", "OnNPCInteractionResponse")
    If result < 0
        Debug.Trace("[IntelEngine] StoryEngine: NPC DM LLM call failed code " + result)
        NPCTickPending = false
        IntelEngine.ClearSystemPending("npcInteraction")
    EndIf
EndFunction

Function OnNPCInteractionResponse(String response, Int success)
    NPCTickPending = false
    IntelEngine.ClearSystemPending("npcInteraction")
    If !NPCTickEnabled || (!TypeNPCInteractionEnabled && !TypeNPCGossipEnabled)
        IntelEngine_Speech.SceneAnswer("left out: social encounters were switched off")
        return
    EndIf

    If success != 1
        Debug.Trace("[IntelEngine] StoryEngine: NPC DM LLM response failed")
        IntelEngine_Speech.NoteTrouble(None, "call", "intel_story_npc_dm")
        IntelEngine_Speech.SceneAnswer("none came back")
        return
    EndIf

    If !ParseShouldAct(response)
        Core.DebugMsg("NPC DM: rejected (no compelling interaction)")
        IntelEngine_Speech.SceneAnswer("the model found nothing worth a scene")
        return
    EndIf

    String storyType = ExtractJsonField(response, "type")
    String npc1Name = IntelEngine.StoryResponseGetOptionalField(response, "npc")
    String npc2Name = IntelEngine.StoryResponseGetOptionalField(response, "npc2")
    String narration = IntelEngine.StoryResponseGetOptionalField(response, "narration")

    ; News.h: a rumor names the piece of news it puts into words, and that settles who tells whom. The DLL offered only
    ; what the teller lived through (or travellers tell) and the listener does not know.
    String newsId = ""
    Actor[] tellerAndListener
    If storyType == "npc_gossip"
        newsId = IntelEngine.StoryResponseGetOptionalField(response, "news")
        If IntelEngine.StoryResponseGetOptionalField(response, "secret") != ""
            ; (The answer itself quotes that it was told in confidence: then it goes no further.)
            IntelEngine_Speech.SceneAnswer("left out: a rumor of something told in confidence (" + newsId + ")")
            return
        EndIf
        tellerAndListener = IntelEngine_Speech.NewsPair(newsId, npc1Name, npc2Name)
        If !tellerAndListener || tellerAndListener.Length != 2
            IntelEngine_Speech.SceneAnswer("left out: a rumor that names none of the news it was offered, or its two people are apart by now (" + newsId + ")")
            return
        EndIf
        npc1Name = tellerAndListener[0].GetDisplayName()
        npc2Name = tellerAndListener[1].GetDisplayName()
        narration = "spoke with " + npc2Name
    EndIf

    If (storyType != "npc_interaction" && storyType != "npc_gossip") || npc1Name == "" || npc2Name == "" || narration == ""
        IntelEngine_Speech.SceneAnswer("left out: it names no kind of scene or not two people")
        return
    EndIf

    ; Per-type toggle filter
    If storyType == "npc_interaction" && !TypeNPCInteractionEnabled
        Core.DebugMsg("NPC DM: npc_interaction disabled via MCM toggle")
        IntelEngine_Speech.SceneAnswer("left out: a scene, and scenes are switched off (" + npc1Name + " + " + npc2Name + ")")
        return
    EndIf
    If storyType == "npc_gossip" && !TypeNPCGossipEnabled
        Core.DebugMsg("NPC DM: npc_gossip disabled via MCM toggle")
        IntelEngine_Speech.SceneAnswer("left out: a rumor, and rumors are switched off (" + npc1Name + " + " + npc2Name + ")")
        return
    EndIf

    IntelEngine.NotifyStoryTypePicked(storyType)

    Actor npc1 = None
    Actor npc2 = None
    If storyType == "npc_gossip"
        npc1 = tellerAndListener[0]
        npc2 = tellerAndListener[1]
    Else
        npc1 = IntelEngine.ResolveStoryCandidate(npc1Name, npc2Name)
        If npc1 != None
            npc2 = IntelEngine.ResolveStoryCandidate(npc2Name, npc1Name, npc1)
        EndIf
    EndIf
    If npc1 == None || npc1.IsDead() || npc1.IsDisabled()
        Core.DebugMsg("NPC DM: dropped - unresolved, dead or disabled for '" + npc1Name + "'")
        IntelEngine_Speech.SceneAnswer("left out: '" + npc1Name + "' is not one of those offered, or is dead or gone (" + npc1Name + " + " + npc2Name + ")")
        return
    EndIf
    If npc2 == None || npc2 == npc1 || npc2.IsDead() || npc2.IsDisabled()
        Core.DebugMsg("NPC DM: dropped - unresolved, dead or disabled for '" + npc2Name + "'")
        IntelEngine_Speech.SceneAnswer("left out: '" + npc2Name + "' is not one of those offered, or is dead or gone (" + npc1Name + " + " + npc2Name + ")")
        return
    EndIf

    ; Check cooldown for BOTH before applying either (avoid partial cooldown reset)
    ; Someone a quest has out on the road (a venture's ally or companion resting by the road, a giver on the way) is
    ; not free for a social call: the NPC social engine sent Ugor off to visit Hilde while he waited by the road with
    ; Jenassa for the player (2026-11-18).
    If IntelEngine.QuestInvolves(npc1) || IntelEngine.QuestInvolves(npc2) || StorageUtil.GetIntValue(npc1, "Intel_RoadVenture", 0) > 0 || StorageUtil.GetIntValue(npc2, "Intel_RoadVenture", 0) > 0
        Core.DebugMsg("NPC DM: dropped - " + npc1.GetDisplayName() + " or " + npc2.GetDisplayName() + " is on a quest's errand")
        IntelEngine_Speech.SceneAnswer("left out: a quest or story has a part for one of them (" + npc1.GetDisplayName() + " + " + npc2.GetDisplayName() + ")")
        Return
    EndIf
    If !CheckNPCSocialCooldown(npc1) || !CheckNPCSocialCooldown(npc2)
        Core.DebugMsg("NPC DM: " + npc1.GetDisplayName() + " or " + npc2.GetDisplayName() + " on social cooldown")
        IntelEngine_Speech.SceneAnswer("left out: one of them had a scene too lately (" + npc1.GetDisplayName() + " + " + npc2.GetDisplayName() + ")")
        return
    EndIf

    Core.DebugMsg("NPC DM [" + storyType + "]: " + npc1.GetDisplayName() + " + " + npc2.GetDisplayName())

    String fact1 = ""
    String fact2 = ""
    String gossipContent = ""
    If storyType == "npc_interaction"
        fact1 = ExtractJsonField(response, "fact1")
        fact2 = ExtractJsonField(response, "fact2")
    Else
        gossipContent = IntelEngine.StoryResponseGetOptionalField(response, "rumor")
        If gossipContent == ""
            gossipContent = Core.InformantRumor(ExtractJsonField(response, "subject"), "", ExtractJsonField(response, "gossip"))
        EndIf
        If IntelEngine_Speech.NewsKept(newsId, npc1, npc2, gossipContent) != "" || IntelEngine_Speech.NamedIn(npc2, gossipContent)
            ; Nothing was said, or somebody else's story slipped in: the two only meet. The same for news that names whoever
            ; would hear it: Core.InjectGossip refuses that, after it had been spoken.
            gossipContent = ""
        Else
            ; What the player hears of it is what the two remember of it.
            narration = "told " + npc2Name + ": " + gossipContent
        EndIf
    EndIf
    If storyType == "npc_gossip" && IntelEngine_Speech.GossipRepeat(npc1, npc2, gossipContent)
        IntelEngine_Speech.SceneAnswer("left out: these two already exchanged this news (" + npc1.GetDisplayName() + " + " + npc2.GetDisplayName() + ")")
        Return
    EndIf
    Bool aboutAbsence = storyType == "npc_interaction" && IntelEngine.StoryResponseGetOptionalField(response, "about") == "absence"
    If aboutAbsence
        ; The author chose to discuss the absence. A newer eyewitness can answer.
        ; Use the same account for the walk, the actual scene and both memories.
        String[] report = IntelEngine_Speech.NewerAccount(npc1, npc2)
        If report && report.Length == 3
            narration = report[0]
            fact1 = report[1]
            fact2 = report[2]
        EndIf
    EndIf
    String told = IntelEngine_API.LongText(narration, " " + fact1)
    told = IntelEngine_API.LongText(told, " " + fact2)
    told = IntelEngine_API.LongText(told, " " + gossipContent)
    If IntelEngine_Speech.StaleAbsence(npc1, npc2, told, aboutAbsence, storyType == "npc_gossip")
        IntelEngine_Speech.SceneAnswer("left out: the absence account does not fit these two people or contains an unverified duration")
        Return
    EndIf
    ; A rejected repeat takes neither a social cooldown nor a travel slot.
    ; No visit, waiting package or memory for a pair interrupted by a trade. PutOffScene
    ; returns the native selection as well as both script cooldowns, including on day one.
    SetNPCSocialCooldown(npc1)
    SetNPCSocialCooldown(npc2)
    If SocialPlayerBusy(npc1, npc2)
        PutOffScene(npc1, npc2, "a trade or conversation with the player is in progress")
        Return
    EndIf
    If storyType == "npc_gossip" && gossipContent == ""
        IntelEngine_Speech.SceneAnswer("kept as a meeting, its rumor was not usable: nothing said, or of somebody who has no part in it (" + npc1.GetDisplayName() + " + " + npc2.GetDisplayName() + ")")
    Else
        IntelEngine_Speech.SceneAnswer("kept, " + storyType + ": " + npc1.GetDisplayName() + " + " + npc2.GetDisplayName())
    EndIf
    NoteAbsenceScene(response, storyType, npc1, npc2)

    ; Dispatch based on visibility. NPC Social dispatch is independent of IsActive.
    Actor player = Game.GetPlayer()
    Cell playerCell = player.GetParentCell()
    Bool npc1Visible = (playerCell != None && npc1.GetParentCell() == playerCell)
    Bool npc2Visible = (playerCell != None && npc2.GetParentCell() == playerCell)

    If npc1Visible && npc2Visible
        If npc1.GetDistance(npc2) <= SOCIAL_HOLD_PAIR_DISTANCE && InNarrationRange(npc1) && PerformVisibleInteraction(npc1, npc2, narration, storyType, gossipContent, npc1, npc2)
            RecordNPCSocial(npc1, npc2, storyType, fact1, fact2, gossipContent, narration)
            ; They keep each other company while the scene is spoken, instead of each carrying on with their
            ; day at once (and with their heads turned toward each other for good).
            HoldAfterScene(npc1, npc2)
        ElseIf npc1.GetDistance(npc2) > SOCIAL_HOLD_PAIR_DISTANCE && !IsNPCStoryActive && !IntelEngine.StoryPartyHeld(npc1) && !IntelEngine.StoryPartyHeld(npc2)
            ; Same cell but far apart and out of earshot: one walks to the other
            DispatchNPCSocial(npc1, npc2, narration, storyType, npc1, npc2, fact1, fact2, gossipContent)
        Else
            If npc1.GetDistance(npc2) <= SOCIAL_HOLD_PAIR_DISTANCE
                HoldSocialScene(npc1, npc2, npc1, npc2, narration, storyType, fact1, fact2, gossipContent)
            Else
                PutOffScene(npc1, npc2, "the pair cannot meet in view")
            EndIf
        EndIf
    ElseIf (npc1Visible || npc2Visible) && !IsNPCStoryActive && !IntelEngine.StoryPartyHeld(npc1) && !IntelEngine.StoryPartyHeld(npc2)
        ; One visible -- dispatch the off-screen NPC to walk over
        If npc2Visible
            DispatchNPCSocial(npc1, npc2, narration, storyType, npc1, npc2, fact1, fact2, gossipContent)
        Else
            DispatchNPCSocial(npc2, npc1, narration, storyType, npc1, npc2, fact1, fact2, gossipContent)
        EndIf
    Else
        ; 4.3: out of doors the border between two cells is no wall, and it runs through the middle of any market place. Two people
        ; who stand together beyond it, where the player can hear them, are heard there and then: it used to be noted down as having
        ; happened somewhere, or was thrown away with one of them in view and neither free to walk over.
        If StandTogetherOutside(npc1, npc2)
            If InNarrationRange(npc1) && PerformVisibleInteraction(npc1, npc2, narration, storyType, gossipContent, npc1, npc2)
                RecordNPCSocial(npc1, npc2, storyType, fact1, fact2, gossipContent, narration)
                HoldAfterScene(npc1, npc2)
                Return
            EndIf
            ; Only not to be heard yet: they wait for the player as two in one room do. (They were noted down as having talked while the
            ; player walked up to them.) Not for one who is far off: nobody stands still for somebody who may never come.
            If npc1.GetDistance(player) <= 4000.0 && FreeToWait(npc1) && FreeToWait(npc2)
                HoldSocialScene(npc1, npc2, npc1, npc2, narration, storyType, fact1, fact2, gossipContent)
                Return
            EndIf
        EndIf
        ; Never invent a completed meeting while a participant is in view.
        If npc1Visible || npc2Visible || !CanSimulateSocial(npc1, npc2)
            PutOffScene(npc1, npc2, "one of the pair is not free to visit")
            Return
        EndIf
        ; Both off-screen in the same offered group.
        String summary = BuildInteractionSummary(npc1, narration, npc2)
        If RecordNPCSocial(npc1, npc2, storyType, fact1, fact2, gossipContent, narration)
            AddRecentStoryEvent(storyType + ": " + summary)
            Core.DebugMsg("Story: " + summary)
        EndIf
    EndIf
EndFunction

Bool Function OutdatedMeeting(Actor first, Actor second, String storyType, String gossip)
    If storyType == "npc_gossip"
        Return IntelEngine_Speech.GossipRepeat(first, second, gossip)
    EndIf
    ; People may meet the player before a scheduled conversation actually starts.
    If _absenceA != None && ((_absenceA == first && _absenceB == second) || (_absenceA == second && _absenceB == first))
        If IntelEngine_Speech.StaleAbsence(first, second, "", true, false)
            _absenceA = None
            _absenceB = None
            Return true
        EndIf
    EndIf
    Return false
EndFunction

Function NoteAbsenceScene(String response, String storyType, Actor npc1, Actor npc2)
    {H43 (Absence.h): the scene-maker marked this scene as being about the player's absence (the answer's own field,
    "about":"absence"; never a word of what it wrote is looked at). Kept until the scene has happened
    (CompleteNPCSocialOutcome), which for two out of the player's sight is at once.}
    If storyType == "npc_interaction" && npc1 != None && npc2 != None && IntelEngine.StoryResponseGetOptionalField(response, "about") == "absence"
        _absenceA = npc1
        _absenceB = npc2
    EndIf
EndFunction

Bool Function RecordNPCSocial(Actor npc1, Actor npc2, String storyType, String fact1, String fact2, String gossipContent, String narration)
    ; Reach this only at the outcome. A dispatched or canceled walk is not
    ; a meeting. Keep the original speaker order even if they walked in reverse.
    ; False: nothing took place, and no list may say that it did.
    If !npc1 || !npc2 || npc1 == npc2 || npc1.IsDead() || npc2.IsDead() || npc1.IsDisabled() || npc2.IsDisabled()
        Return false
    EndIf
    String detail = ""
    If storyType == "npc_interaction"
        If fact1 != ""
            detail = npc1.GetDisplayName() + ": " + fact1
        EndIf
        If fact2 != ""
            If detail != ""
                detail += " | "
            EndIf
            detail += npc2.GetDisplayName() + ": " + fact2
        EndIf
    ElseIf storyType == "npc_gossip"
        If gossipContent != ""
            narration = gossipContent
            detail = "Gossip: " + gossipContent
        EndIf
    Else
        Return false
    EndIf
    ; A step of something one of them has in hand, said or done between the two (OwnAims.h): it took place, and no list says so. These
    ; lists go to the dashboard and to the story director, who would send somebody to the player with it.
    Bool whispered = storyType == "npc_interaction" && IntelEngine_Speech.AimWhispered(npc1, npc2)
    If !CompleteNPCSocialOutcome(npc1, npc2, storyType, fact1, fact2, gossipContent) || whispered
        Return false
    EndIf
    AddNPCSocialLog(storyType, npc1.GetDisplayName(), npc2.GetDisplayName(), narration, npc1, detail)
    Return true
EndFunction

Bool Function CompleteNPCSocialOutcome(Actor npc1, Actor npc2, String storyType, String fact1, String fact2, String gossipContent)
    If npc1 == None || npc2 == None
        Return false
    EndIf
    If storyType == "npc_interaction"
        If fact1 != ""
            Core.InjectFact(npc1, fact1)
        EndIf
        If fact2 != ""
            Core.InjectFact(npc2, fact2)
        EndIf
        Core.SendStoryEvent("intel_social", npc1, npc2, npc1.GetDisplayName() + " met with " + npc2.GetDisplayName())
        ; Was it a step of something one of them has in hand (OwnAims.h)? Only now is it done.
        IntelEngine_Speech.AimMet(npc1, npc2)
        ; What each of them takes from it, kept as a memory of their own as well (low weight, within a daily limit).
        ; A fact is a past-tense phrase without its subject: the person's name makes it a sentence in any language.
        String kept1 = ""
        String kept2 = ""
        If fact1 != ""
            kept1 = npc1.GetDisplayName() + " " + fact1
        EndIf
        If fact2 != ""
            kept2 = npc2.GetDisplayName() + " " + fact2
        EndIf
        ; H43: a scene the scene-maker marked as being about the player's absence, of the two the DLL had seated for
        ; it: the turn is had, and what each made of it is written there as their memory (not once more here, as a
        ; memory of low weight). Anybody else's scene, marked or not, is a scene like any other.
        Bool ofAbsence = false
        If _absenceA != None && ((npc1 == _absenceA && npc2 == _absenceB) || (npc1 == _absenceB && npc2 == _absenceA))
            _absenceA = None
            _absenceB = None
            ofAbsence = IntelEngine_Speech.AbsenceSpoke(npc1, npc2, fact1, fact2)
        EndIf
        If !ofAbsence
            IntelEngine_Speech.RememberBetween(npc1, npc2, kept1, kept2, false)
        EndIf
    ElseIf storyType == "npc_gossip" && gossipContent != ""
        If !Core.InjectGossip(npc1, npc2, gossipContent)
            Return false
        EndIf
        SpreadGossipOffScreen(npc1, npc2, gossipContent)
    EndIf
    Return true
EndFunction

; =============================================================================
; NPC SOCIAL DISPATCH (immersive NPC-to-NPC travel, independent of IsActive)
; =============================================================================

Bool Function ShareSocialSpace(Actor a, Actor b)
    If !a || !b || a == b
        Return false
    EndIf
    Cell here = a.GetParentCell()
    Cell there = b.GetParentCell()
    If !here || !there
        Return false
    EndIf
    If here == there
        Return true
    EndIf
    ; An exterior grid seam can split two people standing next to one another.
    WorldSpace land = a.GetWorldSpace()
    Return land != None && b.GetWorldSpace() == land && !a.IsInInterior() && !b.IsInInterior()
EndFunction

Bool Function SocialPairNear(Actor a, Actor b, Float limit)
    If !ShareSocialSpace(a, b) || a.IsDead() || b.IsDead() || a.IsDisabled() || b.IsDisabled()
        Return false
    EndIf
    Float distance = a.GetDistance(b)
    ; Zero can mean different worlds. The arrival helper also rejects different floors.
    Return distance > 0.0 && distance <= limit && IntelEngine.GetArrivalThreshold(a, b as ObjectReference) > 0.0
EndFunction

Bool Function SocialWalkerFree(Actor npc, Actor replacing = None)
    If (npc != replacing && Core.FindSlotByActor(npc) >= 0) || Core.WaitsWithoutSlot(npc)
        Return false
    EndIf
    If HoldsActor(npc) && !(replacing && (npc == replacing || npc == NPCSocialTarget))
        Return false
    EndIf
    Return !IntelEngine.StoryPartyHeld(npc) && !Core.IsUnsuitableTaskAgent(npc) && !IntelEngine.QuestInvolves(npc)
EndFunction

Bool Function DispatchNPCSocial(Actor npc, Actor target, String narration, String storyType, Actor socialNPC1, Actor socialNPC2, String fact1, String fact2, String gossipContent, String taskOrigin = "NPC social engine")
    {Lightweight dispatch for NPC-to-NPC travel. Uses slots but does NOT touch IsActive/ActiveStoryNPC.}
    Int slot = Core.ClaimFreeAgentSlot()
    If slot >= 0 && !SocialWalkerFree(npc)
        Core.DebugMsg("NPC Social: " + npc.GetDisplayName() + " is not free to walk over")
        Core.ReleaseSlotClaim(slot)
        slot = -1
    EndIf
    If slot < 0
        If taskOrigin == "Director"
            Core.NotifyPlayer("No one is free to make this trip. No conversation took place.")
            Return false
        EndIf
        If npc.GetParentCell() == Game.GetPlayer().GetParentCell() || target.GetParentCell() == Game.GetPlayer().GetParentCell() || !CanSimulateSocial(npc, target)
            PutOffScene(socialNPC1, socialNPC2, "no free traveler for the meeting")
            Return false
        EndIf
        ; Only an organic off-screen meeting selected by the social engine.
        String summary = BuildInteractionSummary(npc, narration, target)
        If RecordNPCSocial(socialNPC1, socialNPC2, storyType, fact1, fact2, gossipContent, narration)
            AddRecentStoryEvent(storyType + ": " + summary)
            Core.DebugMsg("NPC Social: no free slot, off-screen: " + summary)
        EndIf
        return true
    EndIf

    Core.AllocateSlot(slot, npc, "npc_social", target.GetDisplayName(), 1, taskOrigin, narration)

    NPCSocialTraveler = npc
    NPCSocialGeneration += 1
    NPCSocialTarget = target
    NPCSocialNarration = narration
    NPCSocialType = storyType
    NPCSocialNPC1 = socialNPC1
    NPCSocialNPC2 = socialNPC2
    NPCSocialFact1 = fact1
    NPCSocialFact2 = fact2
    NPCSocialGossip = gossipContent
    NPCSocialArrivalHandling = false
    IsNPCStoryActive = true

    ; Set up travel package toward target NPC
    Core.RemoveIntelPackages(npc, false)
    PO3_SKSEFunctions.SetLinkedRef(npc, target as ObjectReference, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, Core.TravelPackage_Jog, Core.PRIORITY_TRAVEL, 1)
    Utility.Wait(0.1)
    npc.EvaluatePackage()

    Core.InitializeStuckTrackingForSlot(slot, npc)
    Core.InitOffScreenTracking(slot, npc, target as ObjectReference)

    Core.DebugMsg("NPC Social: dispatching " + npc.GetDisplayName() + " to " + target.GetDisplayName())

    ; Ensure real-time monitoring is active
    Core.RequestTick(MONITOR_INTERVAL)
    return true
EndFunction

Bool Function SocialWalkExpired(Actor traveler)
    Float taskStart = StorageUtil.GetFloatValue(traveler, "Intel_TaskStartTime", 0.0)
    Return taskStart > 0.0 && (Utility.GetCurrentGameTime() - taskStart) > (4.0 / 24.0)
EndFunction

Function CheckNPCSocialArrival()
    If NPCSocialArrivalHandling
        Return
    EndIf
    If NPCSocialTraveler == None
        CleanupNPCSocialDispatch()
        return
    EndIf

    If NPCSocialTraveler.IsDead() || NPCSocialTraveler.IsDisabled()
        CleanupNPCSocialDispatch()
        return
    EndIf
    If NPCSocialTarget == None || NPCSocialTarget.IsDead() || NPCSocialTarget.IsDisabled()
        CleanupNPCSocialDispatch()
        return
    EndIf

    Float dist = NPCSocialTraveler.GetDistance(NPCSocialTarget)
    If !IntelEngine.StoryLoadRecovered()
        ; What was offered before the load can no longer be checked. Recovery ends this visit, so nothing is told here first.
        Core.DebugMsg("[diag:load-recovery] social arrival check " + NPCSocialTraveler.GetDisplayName())
        Return
    EndIf
    ; Arrival check
    If dist <= IntelEngine.GetArrivalThreshold(NPCSocialTraveler, NPCSocialTarget as ObjectReference) && dist > 0.0 && ShareSocialSpace(NPCSocialTraveler, NPCSocialTarget)
        OnNPCSocialArrived()
        return
    EndIf

    Int slot = Core.FindSlotByAgent(NPCSocialTraveler)
    If slot < 0
        CleanupNPCSocialDispatch()
        return
    EndIf
    ; A slot of another type: the traveler was given a different task meanwhile. This dispatch no longer
    ; owns them, and must not go on steering them (stuck recovery, the teleports below) or end by clearing
    ; that other task's slot. Only our own bookkeeping is dropped.
    If Core.SlotTaskTypes[slot] != "npc_social"
        Core.DebugMsg("NPC Social: " + NPCSocialTraveler.GetDisplayName() + " has another task now - dispatch dropped")
        ResetNPCSocialDispatchState()
        return
    EndIf

    ; Timeout: 4 game hours (NPC-to-NPC is same location, should be quick). Checked before the off-screen
    ; branch: that one returns, so a traveler who was never loaded had no time limit at all and kept the slot
    ; (and every later NPC-to-NPC visit blocked) for as long as the player stayed away.
    If SocialWalkExpired(NPCSocialTraveler)
        Core.DebugMsg("NPC Social: timeout for " + NPCSocialTraveler.GetDisplayName())
        If Core.PlayerCanSee(NPCSocialTraveler) || Core.PlayerCanSee(NPCSocialTarget) || Core.AtShutDoor(NPCSocialTraveler, NPCSocialTarget as ObjectReference, false) > 0
            ; In front of the player nobody is moved across the room: the visit simply did not happen. (4.3: nor through a
            ; door that stays locked for them.)
            StorageUtil.SetStringValue(NPCSocialTraveler, "Intel_Result", "timeout")
            CleanupNPCSocialDispatch()
        Else
            If TeleportNPCSocialAndResume(200.0, false)
                OnNPCSocialArrived()
            Else
                ; (The player would have seen them appear beside the other: the visit did not happen.)
                StorageUtil.SetStringValue(NPCSocialTraveler, "Intel_Result", "timeout")
                CleanupNPCSocialDispatch()
            EndIf
        EndIf
        return
    EndIf

    ; Off-screen: NPC not loaded -- use time-based arrival
    If !NPCSocialTraveler.Is3DLoaded()
        If Core.HandleOffScreenTravel(slot, NPCSocialTraveler, NPCSocialTarget as ObjectReference)
            TeleportNPCSocialAndResume(TELEPORT_OFFSET_EXTERIOR)
        EndIf
        return
    EndIf

    ; On-screen: stuck detection
    Int stuckStatus = IntelEngine.CheckStuckStatus(NPCSocialTraveler, slot, Core.STUCK_DISTANCE_THRESHOLD)
    If stuckStatus == 1
        Core.SoftStuckRecovery(NPCSocialTraveler, slot, NPCSocialTarget as ObjectReference)
    ElseIf stuckStatus >= 3
        If Core.PlayerCanSee(NPCSocialTraveler)
            ; No vanishing while the player looks at them: the package is re-planned, the time limit stays.
            Core.SoftStuckRecovery(NPCSocialTraveler, slot, NPCSocialTarget as ObjectReference)
        ElseIf Core.AtShutDoor(NPCSocialTraveler, NPCSocialTarget as ObjectReference) > 0
            IntelEngine.ResetStuckSlot(slot, NPCSocialTraveler)      ; 4.3: they wait before the door
        Else
            TeleportNPCSocialAndResume(TELEPORT_OFFSET_EXTERIOR)
        EndIf
    EndIf
EndFunction

Bool Function TeleportNPCSocialAndResume(Float distance, Bool comeIntoView = true)
    {Teleport NPC Social traveler near target and reapply travel package. False: they are still where they were.}
    ; With the target near the player, the traveler is put where they can walk into the scene (a door of the
    ; room, or well behind the player) instead of appearing next to the target.
    Actor traveler = NPCSocialTraveler
    Actor target = NPCSocialTarget
    If traveler == None || target == None
        return false
    EndIf
    Bool moved = true
    If !comeIntoView || !Core.PlaceForUnseenArrival(traveler, target as ObjectReference)
        ; Indoors the outdoor distance (3500 units behind the target) is far outside the building's walls.
        If distance > 150.0 && target.IsInInterior()
            distance = 150.0
        EndIf
        moved = Core.SetDownBehind(traveler, target, distance)
    EndIf
    ; Our own overrides only: this is a step inside the running dispatch.
    Core.RemoveIntelPackages(traveler, false)
    PO3_SKSEFunctions.SetLinkedRef(traveler, target as ObjectReference, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(traveler, Core.TravelPackage_Jog, Core.PRIORITY_TRAVEL, 1)
    Utility.Wait(0.1)
    If moved || traveler.Is3DLoaded()
        traveler.EvaluatePackage()
    EndIf
    Return moved
EndFunction

Function OnNPCSocialArrived()
    {NPC Social traveler arrived at target. Perform visible interaction and clean up.}
    If NPCSocialArrivalHandling || NPCSocialTraveler == None || NPCSocialTarget == None
        Return
    EndIf
    NPCSocialArrivalHandling = true
    Actor traveler = NPCSocialTraveler
    Actor target = NPCSocialTarget
    Int dispatchSlot = Core.FindSlotByAgent(traveler)
    If dispatchSlot < 0
        ResetNPCSocialDispatchState()
        Return
    EndIf
    If Core.SlotTaskTypes[dispatchSlot] != "npc_social" || Core.SlotTargetNames[dispatchSlot] != target.GetDisplayName()
        ResetNPCSocialDispatchState()
        Return
    EndIf
    ; Timeout recovery can call us directly. A successful move alone is not proof of meeting.
    If StorageUtil.GetStringValue(traveler, "Intel_TaskOrigin", "") == "Director" && !SocialPairNear(traveler, target, SOCIAL_HOLD_PAIR_DISTANCE)
        StorageUtil.SetStringValue(traveler, "Intel_Result", "timeout")
        CleanupNPCSocialDispatch()
        Return
    EndIf
    Actor socialNPC1 = NPCSocialNPC1
    Actor socialNPC2 = NPCSocialNPC2
    String narration = NPCSocialNarration
    String storyType = NPCSocialType
    String fact1 = NPCSocialFact1
    String fact2 = NPCSocialFact2
    String gossipContent = NPCSocialGossip
    Core.DebugMsg("[diag:arrival] NPC Social: " + traveler.GetDisplayName() + " arrived at " + target.GetDisplayName() + " " + IntelEngine.DescribeDistance(traveler, target))
    ; It may have reached this pair by another route while they were walking.
    Bool repeated = OutdatedMeeting(socialNPC1, socialNPC2, storyType, gossipContent)
    Bool narrate = !repeated && InNarrationRange(traveler) && !SocialPlayerBusy(traveler, target)
    If narrate
        narrate = PerformVisibleInteraction(traveler, target, narration, storyType, gossipContent, socialNPC1, socialNPC2)
    EndIf
    If !NPCSocialArrivalHandling || NPCSocialTraveler != traveler || NPCSocialTarget != target
        Return
    EndIf
    Int currentSlot = Core.FindSlotByAgent(traveler)
    If currentSlot != dispatchSlot
        ResetNPCSocialDispatchState()
        Return
    EndIf
    If Core.SlotTaskTypes[currentSlot] != "npc_social" || Core.SlotTargetNames[currentSlot] != target.GetDisplayName()
        ResetNPCSocialDispatchState()
        Return
    EndIf
    If narrate
        RecordNPCSocial(socialNPC1, socialNPC2, storyType, fact1, fact2, gossipContent, narration)
    ElseIf !repeated && SocialPlayerBusy(traveler, target)
        ; A nearby arrival runs before normal timeout recovery. Let the pair try
        ; again only within the same trip. No teleport or off-screen result.
        If SocialWalkExpired(traveler)
            If StorageUtil.GetStringValue(traveler, "Intel_TaskOrigin", "") != "Director"
                PutOffScene(socialNPC1, socialNPC2, "a trade or conversation lasted until the visit expired")
            EndIf
            StorageUtil.SetStringValue(traveler, "Intel_Result", "timeout")
            CleanupNPCSocialDispatch()
        Else
            NPCSocialArrivalHandling = false
        EndIf
        Return
    EndIf
    StorageUtil.SetStringValue(traveler, "Intel_Result", "arrived")
    CleanupNPCSocialDispatch()
    If repeated
        Return
    EndIf
    ; Hold AFTER cleanup: ClearSlot strips packages, which would drop the hold sandbox.
    If !narrate
        HoldSocialScene(traveler, target, socialNPC1, socialNPC2, narration, storyType, fact1, fact2, gossipContent)
    Else
        ; The scene has just been narrated and is being spoken: the visitor used to turn round and leave at
        ; this very moment, with the slot's package gone.
        HoldAfterScene(traveler, target)
    EndIf
EndFunction

Function HoldAfterScene(Actor a, Actor b)
    {A narrated NPC-to-NPC scene has just started: the two stay with each other for its length
    (SOCIAL_SCENE_HOLD_SECONDS), then the story linger lets them go. That release also ends the look-at
    PerformVisibleInteraction puts on both, which nothing used to take off again.}
    HoldForScene(a, b)
    HoldForScene(b, a)
    Core.RequestTick(MONITOR_INTERVAL)
EndFunction

Function HoldForScene(Actor who, Actor partner)
    If who == None || partner == None || who.IsDead()
        return
    EndIf
    Actor player = Game.GetPlayer()
    If StorageUtil.FormListFind(player, "Intel_StoryLingerActors", who as Form) >= 0
        return      ; lingering already (a visitor with the player, a held scene): that release covers them
    EndIf
    If HoldsActor(who) || IntelEngine.StoryPartyHeld(who) || Core.FindSlotByActor(who) >= 0
        ; In a task, another story role or the player's company: their package is not covered by ours.
        ; Only the glance at the other one ends.
        who.ClearLookAt()
        return
    EndIf
    HoldSandbox(who, partner)
    ; Kept for the scene whatever the player's distance (the linger otherwise lets go as soon as the player
    ; is beyond the release distance, and these scenes are heard from further off).
    StorageUtil.SetIntValue(who, "Intel_SocSceneHold", 1)
    StorageUtil.SetFloatValue(who, "Intel_StoryLingerElapsed", LINGER_TIMEOUT_SECONDS - SOCIAL_SCENE_HOLD_SECONDS)
EndFunction

Bool Function StandTogetherOutside(Actor a, Actor b)
    {4.3: two people close to each other in the open land the player is in, whatever cell of it each of the three is in. Not while the player or one of the two fights, while another mod's scene with the player runs, or while one of them sleeps.}
    Actor player = Game.GetPlayer()
    WorldSpace land = player.GetWorldSpace()
    If land == None || player.IsInCombat() || IntelEngine_Speech.SceneWithPlayerNow() || !a.Is3DLoaded() || !b.Is3DLoaded()
        Return false
    EndIf
    If a.IsInCombat() || b.IsInCombat() || a.GetSleepState() != 0 || b.GetSleepState() != 0
        Return false
    EndIf
    Return a.GetWorldSpace() == land && b.GetWorldSpace() == land && a.GetDistance(b) <= SOCIAL_HOLD_PAIR_DISTANCE
EndFunction

Bool Function InNarrationRange(Actor originator)
    {True when SkyrimNet will voice a scene originated by this actor (originator-to-player within 0.85 x awareness distance). Read at check time: whisper mode changes it.}
    Actor player = Game.GetPlayer()
    If originator == None || !originator.Is3DLoaded() || !player.Is3DLoaded()
        Return false
    EndIf
    Float maxDist = SkyrimNetApi.GetConfigFloat("game", "interaction.maxDistance", 800.0)
    Float mult = SkyrimNetApi.GetConfigFloat("game", "interaction.nearbyNPCAwarenessMultiplier", 2.0)
    Float limit = 0.85 * maxDist * mult
    Float dist = originator.GetDistance(player)
    Core.DebugMsg("[diag:narration-range] " + originator.GetDisplayName() + " dist=" + dist + " limit=" + limit + " (maxDistance=" + maxDist + " mult=" + mult + ")")
    ; (GetDistance says 0 between two worlds, as in Core.ShouldReleaseLinger: nobody in the street is heard in the house.)
    Return dist <= limit && (dist > 0.0 || originator.GetParentCell() == player.GetParentCell())
EndFunction

Function HoldSocialScene(Actor orig, Actor other, Actor a, Actor b, String narration, String storyType, String fact1, String fact2, String gossip)
    {Player out of SkyrimNet range: keep the pair together on the story linger; CheckStoryLingerCleanup narrates when the player comes in range, else facts only.}
    If orig == None || other == None
        Return
    EndIf
    If SocialPlayerBusy(orig, other)
        PutOffScene(a, b, "a trade or conversation with the player is in progress")
        Return
    EndIf
    If IntelEngine_Speech.ScriptedDialogueBusy() && (orig.GetCurrentScene() != None || other.GetCurrentScene() != None)
        ; Do not install wait packages on someone participating in the scene.
        PutOffScene(a, b, "a speaker is in a scripted conversation")
        Return
    EndIf
    If Core.InAPrivateScene(orig) || Core.InAPrivateScene(other)
        ; (4.3: nor on somebody whom another mod has in its scene, or on the way to it.)
        PutOffScene(a, b, "a speaker is in another mod's scene")
        Return
    EndIf
    If !SocialPairNear(orig, other, SOCIAL_HOLD_PAIR_DISTANCE)
        PutOffScene(a, b, "the pair parted before they could speak")
        Return
    EndIf
    If !orig.Is3DLoaded() || !other.Is3DLoaded()
        If !FinishSocialScene(orig, other, a, b, narration, storyType, fact1, fact2, gossip, false)
            PutOffScene(a, b, "the pair cannot speak off screen")
        EndIf
        Return
    EndIf
    If SocialUnavailable(orig) || SocialUnavailable(other) || (Game.GetPlayer().IsInCombat() && SocialInEarshot(orig, other))
        PutOffScene(a, b, "a speaker is unavailable")
        Return
    EndIf
    StorageUtil.SetFormValue(orig, "Intel_SocHoldOther", other as Form)
    StorageUtil.SetFormValue(orig, "Intel_SocHoldA", a as Form)
    StorageUtil.SetFormValue(orig, "Intel_SocHoldB", b as Form)
    StorageUtil.SetStringValue(orig, "Intel_SocHoldType", storyType)
    StorageUtil.SetStringValue(orig, "Intel_SocHoldFact1", fact1)
    StorageUtil.SetStringValue(orig, "Intel_SocHoldFact2", fact2)
    StorageUtil.SetStringValue(orig, "Intel_SocHoldGossip", gossip)
    StorageUtil.SetStringValue(orig, "Intel_SocHoldNarr", narration)
    HoldSandbox(orig, other)
    HoldSandbox(other, orig)
    Core.DebugMsg("NPC Social: holding " + orig.GetDisplayName() + " + " + other.GetDisplayName() + " until the player is in range")
    Core.RequestTick(MONITOR_INTERVAL)
EndFunction

Bool Function FreeToWait(Actor who)
    {May they be made to stand and wait with somebody (HoldSandbox, which turns their way to that person)? As HoldForScene has it: not
    one with a task, a part in what runs, or a place in the player's company. A story's visitor and a scene are asked for in the
    same tick, and the visitor may be on the way to the player when the scene's answer names them.}
    Return !HoldsActor(who) && !IntelEngine.StoryPartyHeld(who) && Core.FindSlotByActor(who) < 0 && !Core.WaitsWithoutSlot(who)
EndFunction

Function HoldSandbox(Actor who, Actor partner)
    PO3_SKSEFunctions.SetLinkedRef(who, partner as ObjectReference, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(who, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
    who.EvaluatePackage()
    StartStoryLinger(who)
EndFunction

Bool Function WaitsForScene(Actor npc)
    {One of a pair that waits for the player (HoldSocialScene), whichever of the two: the scene is written on the first alone, and the
    second was let go after half a minute and went home, so that the first one spoke to nobody when the player came. Read from
    those who linger, so that no mark of its own can be left behind.}
    If StorageUtil.GetStringValue(npc, "Intel_SocHoldNarr", "") != ""
        Return true
    EndIf
    Actor player = Game.GetPlayer()
    Int i = StorageUtil.FormListCount(player, "Intel_StoryLingerActors")
    While i > 0
        i -= 1
        Form first = StorageUtil.FormListGet(player, "Intel_StoryLingerActors", i)
        If first != None && StorageUtil.GetFormValue(first, "Intel_SocHoldOther") == npc as Form
            Return true
        EndIf
    EndWhile
    Return false
EndFunction

Function ClearSocialHold(Actor orig)
    StorageUtil.UnsetStringValue(orig, "Intel_SocHoldNarr")
    StorageUtil.UnsetStringValue(orig, "Intel_SocHoldType")
    StorageUtil.UnsetStringValue(orig, "Intel_SocHoldFact1")
    StorageUtil.UnsetStringValue(orig, "Intel_SocHoldFact2")
    StorageUtil.UnsetStringValue(orig, "Intel_SocHoldGossip")
    StorageUtil.UnsetFormValue(orig, "Intel_SocHoldOther")
    StorageUtil.UnsetFormValue(orig, "Intel_SocHoldA")
    StorageUtil.UnsetFormValue(orig, "Intel_SocHoldB")
EndFunction

Bool Function FinishSocialScene(Actor orig, Actor other, Actor a, Actor b, String narration, String storyType, String fact1, String fact2, String gossip, Bool narrate)
    If narrate
        If !PerformVisibleInteraction(orig, other, narration, storyType, gossip, a, b)
            Return false
        EndIf
        RecordNPCSocial(a, b, storyType, fact1, fact2, gossip, narration)
        Return true
    EndIf
    If !CanSimulateSocial(orig, other)
        Return false
    EndIf
    ; Nobody heard it: it is an event only once it is on record.
    If RecordNPCSocial(a, b, storyType, fact1, fact2, gossip, narration)
        String summary = BuildInteractionSummary(orig, narration, other)
        AddRecentStoryEvent(storyType + ": " + summary)
        Debug.Trace("[IntelEngine] StoryEngine: Off-screen " + storyType + " (player out of narration range, facts only)")
        Core.DebugMsg("Story: off-screen " + summary)
    EndIf
    Return true
EndFunction

Bool Function TickSocialHold(Actor orig, Bool expired)
    {One linger tick for a held scene. Returns true when it is finished (narrated or facts only).}
    If !IntelEngine.StoryLoadRecovered()
        ; Held before a load: recovery drops it. Whoever is released earlier leaves the list recovery reads, so their hold goes now.
        If expired
            ClearSocialHold(orig)
        EndIf
        Return expired
    EndIf
    Actor other = StorageUtil.GetFormValue(orig, "Intel_SocHoldOther") as Actor
    Bool narrate = false
    If !expired && other != None && !other.IsDead() && !orig.IsInCombat() && !other.IsInCombat()
        narrate = InNarrationRange(orig)
        If !narrate
            Return false
        EndIf
    EndIf
    Actor a = StorageUtil.GetFormValue(orig, "Intel_SocHoldA") as Actor
    Actor b = StorageUtil.GetFormValue(orig, "Intel_SocHoldB") as Actor
    String narration = StorageUtil.GetStringValue(orig, "Intel_SocHoldNarr", "")
    String storyType = StorageUtil.GetStringValue(orig, "Intel_SocHoldType", "")
    String fact1 = StorageUtil.GetStringValue(orig, "Intel_SocHoldFact1", "")
    String fact2 = StorageUtil.GetStringValue(orig, "Intel_SocHoldFact2", "")
    String gossip = StorageUtil.GetStringValue(orig, "Intel_SocHoldGossip", "")
    If OutdatedMeeting(a, b, storyType, gossip)
        ; Release the pair through the usual expiry path without pretending they spoke.
        narrate = false
    ElseIf !SocialPairNear(orig, other, SOCIAL_HOLD_PAIR_DISTANCE)
        narrate = false
        PutOffScene(a, b, "the pair parted before they could speak")
    ElseIf SocialPlayerBusy(orig, other)
        ; A prior hold may retry until its existing deadline. Never turn a blocked
        ; exchange into an off-screen fact just because its timer ran out.
        If !expired
            Return false
        EndIf
        narrate = false
        PutOffScene(a, b, "a trade or conversation with the player is in progress")
    ElseIf !FinishSocialScene(orig, other, a, b, narration, storyType, fact1, fact2, gossip, narrate)
        If !expired && narrate
            Return false
        EndIf
        ; Both lingers still need to be released after an unsuccessful final attempt.
        narrate = false
        PutOffScene(a, b, "no opening before the pair parted")
    EndIf
    ClearSocialHold(orig)
    ; Facts only: expire both actors' linger on the next tick (release + sandbox removal).
    ; Narrated: the scene is being spoken now, so they stay together for its length first. Releasing them
    ; on the next tick sent both off three seconds into it.
    Float elapsedNow = LINGER_TIMEOUT_SECONDS + 1.0
    If narrate
        elapsedNow = LINGER_TIMEOUT_SECONDS - SOCIAL_SCENE_HOLD_SECONDS
        StorageUtil.SetIntValue(orig, "Intel_SocSceneHold", 1)
        If other != None
            StorageUtil.SetIntValue(other, "Intel_SocSceneHold", 1)
        EndIf
    EndIf
    StorageUtil.SetFloatValue(orig, "Intel_StoryLingerElapsed", elapsedNow)
    If other != None
        StorageUtil.SetFloatValue(other, "Intel_StoryLingerElapsed", elapsedNow)
    EndIf
    Return true
EndFunction

Function ResetNPCSocialDispatchState()
    NPCSocialTraveler = None
    NPCSocialTarget = None
    NPCSocialNarration = ""
    NPCSocialNPC1 = None
    NPCSocialNPC2 = None
    NPCSocialFact1 = ""
    NPCSocialFact2 = ""
    NPCSocialGossip = ""
    NPCSocialType = ""
    IsNPCStoryActive = false
    NPCSocialArrivalHandling = false
EndFunction

Function CleanupNPCSocialDispatch()
    If NPCSocialTraveler != None
        Int slot = Core.FindSlotByAgent(NPCSocialTraveler)
        If slot < 0
            Core.RemoveIntelPackages(NPCSocialTraveler)
            Core.ClearLinkedRefs(NPCSocialTraveler)
            Core.ClearSlotRestoreFollower(slot, NPCSocialTraveler)
        ElseIf Core.SlotTaskTypes[slot] == "npc_social"
            Core.ClearSlotRestoreFollower(slot, NPCSocialTraveler)
        EndIf
        ; A slot of another type is a task the traveler was given meanwhile: it used to be cleared here
        ; along with the visit (FindSlotByAgent returns whatever slot they hold).
    EndIf
    ResetNPCSocialDispatchState()
EndFunction

Bool Function ApplyCooldownCheck(Actor candidate)
    If !StoryCooldownReady(candidate)
        Return false
    EndIf
    RecordStoryCooldown(candidate)
    Return true
EndFunction

Bool Function StoryCooldownReady(Actor candidate)
    If StorageUtil.GetIntValue(candidate, "Intel_ScheduledState", -1) >= 0
        return false
    EndIf

    Float lastPicked = StorageUtil.GetFloatValue(candidate, "Intel_StoryLastPicked", 0.0)
    Float currentTime = Utility.GetCurrentGameTime()
    Float cooldownDays = Core.GetStoryEngineCooldown() / 24.0
    If lastPicked > 0.0 && (currentTime - lastPicked) < cooldownDays
        IntelEngine.NotifyStoryCooldown(candidate, lastPicked)
        ; Self-heal formlist for warmup on next game load
        StorageUtil.FormListAdd(self, "Intel_CooldownActors", candidate, false)
        return false
    EndIf

    Return true
EndFunction

Function RecordStoryCooldown(Actor candidate)
    Float currentTime = Utility.GetCurrentGameTime()
    StorageUtil.SetFloatValue(candidate, "Intel_StoryLastPicked", currentTime)
    IntelEngine.NotifyStoryCooldown(candidate, currentTime)
    ; Track for warmup on next game load (StorageUtil persists, C++ mirror doesn't)
    StorageUtil.FormListAdd(self, "Intel_CooldownActors", candidate, false)
EndFunction

Bool Function CheckNPCSocialCooldown(Actor candidate)
    {Check if NPC is off social cooldown. Does NOT write timestamp — use SetNPCSocialCooldown after both pass.}
    Float lastPicked = StorageUtil.GetFloatValue(candidate, "Intel_NPCSocialLastPicked", 0.0)
    If lastPicked <= 0.0
        return true
    EndIf
    Float cooldownDays = NPCSocialCooldownHours / 24.0
    return (Utility.GetCurrentGameTime() - lastPicked) >= cooldownDays
EndFunction

Function SetNPCSocialCooldown(Actor candidate)
    {Stamp the NPC's social cooldown. Call only after both NPCs pass CheckNPCSocialCooldown.}
    Float now = Utility.GetCurrentGameTime()
    StorageUtil.SetFloatValue(candidate, "Intel_NPCSocialLastPicked", now)
    If !StorageUtil.FormListHas(self, "Intel_SocialCooldownActors", candidate)
        StorageUtil.FormListAdd(self, "Intel_SocialCooldownActors", candidate)
    EndIf
    IntelEngine.NotifySocialCooldown(candidate, now, NPCSocialCooldownHours)
EndFunction

Function PutOffScene(Actor a, Actor b, String why)
    {4.3: a scene that is put off was none. Its two people have their rest back, and the place the player is in its turn: ten of
    fifty-one scenes beside the player ended here on 23 December, and each took a day from two people and the place's turn with it.}
    IntelEngine_Speech.SceneAnswer("deferred: " + why)
    ; (The mark of a scene about the player's absence goes with it: their next one may be about anything.)
    If _absenceA != None && ((_absenceA == a && _absenceB == b) || (_absenceA == b && _absenceB == a))
        _absenceA = None
        _absenceB = None
    EndIf
    GiveBackSocialRest(a)
    GiveBackSocialRest(b)
    IntelEngine_Speech.SceneGivenBack(a, b)
EndFunction

Function GiveBackSocialRest(Actor who)
    If who == None
        Return
    EndIf
    StorageUtil.UnsetFloatValue(who, "Intel_NPCSocialLastPicked")
    StorageUtil.FormListRemove(self, "Intel_SocialCooldownActors", who, true)
    ; (Long ago, and not 0: on the first day of a game that would be within the day.)
    IntelEngine.NotifySocialCooldown(who, -1000.0, NPCSocialCooldownHours)
EndFunction

Function WarmCooldownMirror()
    {Populate C++ cooldown mirror from StorageUtil on game load. Prevents wasted LLM turns.}
    Float currentTime = Utility.GetCurrentGameTime()
    Float cooldownDays = Core.GetStoryEngineCooldown() / 24.0

    Int count = StorageUtil.FormListCount(self, "Intel_CooldownActors")
    Int warmed = 0
    Int i = count - 1
    While i >= 0
        Actor npc = StorageUtil.FormListGet(self, "Intel_CooldownActors", i) as Actor
        If npc != None
            Float lastPicked = StorageUtil.GetFloatValue(npc, "Intel_StoryLastPicked", 0.0)
            If lastPicked > 0.0 && (currentTime - lastPicked) < cooldownDays
                IntelEngine.NotifyStoryCooldown(npc, lastPicked)
                warmed += 1
            Else
                StorageUtil.FormListRemoveAt(self, "Intel_CooldownActors", i)
            EndIf
        Else
            StorageUtil.FormListRemoveAt(self, "Intel_CooldownActors", i)
        EndIf
        i -= 1
    EndWhile
    If warmed > 0
        Core.DebugMsg("Story: warmed C++ cooldown mirror (" + warmed + " NPCs)")
    EndIf

    ; Warm social cooldowns
    Float socialCooldownDays = NPCSocialCooldownHours / 24.0
    Int socialCount = StorageUtil.FormListCount(self, "Intel_SocialCooldownActors")
    Int socialWarmed = 0
    Int si = socialCount - 1
    While si >= 0
        Actor socialNpc = StorageUtil.FormListGet(self, "Intel_SocialCooldownActors", si) as Actor
        If socialNpc != None
            Float socialLastPicked = StorageUtil.GetFloatValue(socialNpc, "Intel_NPCSocialLastPicked", 0.0)
            If socialLastPicked > 0.0 && (currentTime - socialLastPicked) < socialCooldownDays
                IntelEngine.NotifySocialCooldown(socialNpc, socialLastPicked, NPCSocialCooldownHours)
                socialWarmed += 1
            Else
                StorageUtil.FormListRemoveAt(self, "Intel_SocialCooldownActors", si)
            EndIf
        Else
            StorageUtil.FormListRemoveAt(self, "Intel_SocialCooldownActors", si)
        EndIf
        si -= 1
    EndWhile
    If socialWarmed > 0
        Core.DebugMsg("Story: warmed C++ social cooldown mirror (" + socialWarmed + " NPCs)")
    EndIf
EndFunction

Function ClearStaleRealTimeTimers()
    {Reset real-time timer stamps whose saved values exceed current real time.
     Utility.GetCurrentRealTime() resets each Skyrim launch, but StorageUtil
     floats and save-persistent properties don't — so a saved value from a
     prior session is always larger than `now` and makes `now - saved` negative,
     which means `elapsed > TIMEOUT_SECONDS` watchdogs never fire and NPCs get
     stuck in linger/greet/sneak/combat states. Snap stale stamps forward to
     `now` so the countdown restarts from load.}
    Float now = Utility.GetCurrentRealTime()
    Actor player = Game.GetPlayer()

    If FactionAmbushStartTime > now
        FactionAmbushStartTime = now
    EndIf

    ; Per-NPC linger timers
    Int lingerCount = StorageUtil.FormListCount(player, "Intel_StoryLingerActors")
    Int i = lingerCount - 1
    While i >= 0
        Actor npc = StorageUtil.FormListGet(player, "Intel_StoryLingerActors", i) as Actor
        If npc != None
            Float t = StorageUtil.GetFloatValue(npc, "Intel_StoryLingerStart", 0.0)
            If t > now
                StorageUtil.SetFloatValue(npc, "Intel_StoryLingerStart", now)
            EndIf
        EndIf
        i -= 1
    EndWhile

    ; Per-NPC road-encounter greet timers
    Int encCount = StorageUtil.IntListCount(player, "Intel_FakeEncounterNPCs")
    i = encCount - 1
    While i >= 0
        Int formId = StorageUtil.IntListGet(player, "Intel_FakeEncounterNPCs", i)
        Actor npc = Game.GetFormEx(formId) as Actor
        If npc != None
            Float t = StorageUtil.GetFloatValue(npc, "Intel_FakeEncounterGreetTime", 0.0)
            If t > now
                StorageUtil.SetFloatValue(npc, "Intel_FakeEncounterGreetTime", now)
            EndIf
        EndIf
        i -= 1
    EndWhile

    ; Active story NPC sneak/combat timers
    If ActiveStoryNPC != None
        Float sneakStart = StorageUtil.GetFloatValue(ActiveStoryNPC, "Intel_SneakStartTime", 0.0)
        If sneakStart > now
            StorageUtil.SetFloatValue(ActiveStoryNPC, "Intel_SneakStartTime", now)
        EndIf
        Float combatStart = StorageUtil.GetFloatValue(ActiveStoryNPC, "Intel_CombatStartTime", 0.0)
        If combatStart > now
            StorageUtil.SetFloatValue(ActiveStoryNPC, "Intel_CombatStartTime", now)
        EndIf
    EndIf
EndFunction

Function WarmBioLineCounts()
    {Restore per-NPC dialogue line counts from StorageUtil into C++ DialogueTracker.}
    Int count = StorageUtil.FormListCount(self, "Intel_BioTrackActors")
    Int warmed = 0
    Int i = count - 1
    While i >= 0
        Actor npc = StorageUtil.FormListGet(self, "Intel_BioTrackActors", i) as Actor
        If npc != None
            Int lines = StorageUtil.GetIntValue(npc, "Intel_BioLineCount", 0)
            If lines > 0
                IntelEngine.SetAutoBioCount(npc, lines)
                warmed += 1
            EndIf
        Else
            StorageUtil.FormListRemoveAt(self, "Intel_BioTrackActors", i)
        EndIf
        i -= 1
    EndWhile
    If warmed > 0
        Core.DebugMsg("Story: warmed bio line counts (" + warmed + " NPCs)")
    EndIf
EndFunction

Bool Function WarmCooldownsForPool()
    {Check StorageUtil cooldowns for all DM candidate pool NPCs and warm C++ mirror.
    Returns true if any candidates were on cooldown (caller should rebuild context).}
    Int[] formIDs = IntelEngine.GetDMCandidatePoolFormIDs()
    If formIDs.Length == 0
        return false
    EndIf

    Float currentTime = Utility.GetCurrentGameTime()
    Float cooldownDays = Core.GetStoryEngineCooldown() / 24.0

    Int warmed = 0
    Int i = 0
    While i < formIDs.Length
        Actor npc = Game.GetFormEx(formIDs[i]) as Actor
        If npc != None
            Float lastPicked = StorageUtil.GetFloatValue(npc, "Intel_StoryLastPicked", 0.0)
            If lastPicked > 0.0 && (currentTime - lastPicked) < cooldownDays
                IntelEngine.NotifyStoryCooldown(npc, lastPicked)
                StorageUtil.FormListAdd(self, "Intel_CooldownActors", npc, false)
                warmed += 1
            Else
                ; Also exclude scheduled NPCs from pool (pending/dispatched/active meeting)
                Int schedState = StorageUtil.GetIntValue(npc, "Intel_ScheduledState", -1)
                If schedState >= 0
                    IntelEngine.NotifyStoryCooldown(npc, currentTime)
                    StorageUtil.FormListAdd(self, "Intel_CooldownActors", npc, false)
                    warmed += 1
                EndIf
            EndIf
        EndIf
        i += 1
    EndWhile
    If warmed > 0
        Core.DebugMsg("Story: pre-warmed " + warmed + " cooldowns from pool candidates")
    EndIf
    return warmed > 0
EndFunction

Bool Function WarmSocialCooldownsForPool()
    {Check NPC interaction pool candidates against StorageUtil social cooldowns.
     Returns true if any were on cooldown (caller should rebuild pool).}
    Int[] formIDs = IntelEngine.GetNPCCandidatePoolFormIDs()
    If formIDs.Length == 0
        return false
    EndIf

    Float currentTime = Utility.GetCurrentGameTime()
    Float cooldownDays = NPCSocialCooldownHours / 24.0

    Int warmed = 0
    Int i = 0
    While i < formIDs.Length
        Actor npc = Game.GetFormEx(formIDs[i]) as Actor
        If npc != None
            Float lastPicked = StorageUtil.GetFloatValue(npc, "Intel_NPCSocialLastPicked", 0.0)
            If lastPicked > 0.0 && (currentTime - lastPicked) < cooldownDays
                IntelEngine.NotifySocialCooldown(npc, lastPicked, NPCSocialCooldownHours)
                If !StorageUtil.FormListHas(self, "Intel_SocialCooldownActors", npc)
                    StorageUtil.FormListAdd(self, "Intel_SocialCooldownActors", npc)
                EndIf
                warmed += 1
            EndIf
        EndIf
        i += 1
    EndWhile
    If warmed > 0
        Core.DebugMsg("NPC Social: pre-warmed " + warmed + " social cooldowns from pool")
    EndIf
    return warmed > 0
EndFunction

Function WarmStoryTypeCounts()
    {Parse type prefixes from Intel_RecentStoryEvents and warm C++ type counts.
    Passes the full string list to C++ for parsing (no string ops in Papyrus).}
    Actor player = Game.GetPlayer()
    Int count = StorageUtil.StringListCount(player, "Intel_RecentStoryEvents")
    If count == 0
        return
    EndIf
    ; Build comma-separated list for C++ to parse
    String csv = ""
    Int i = 0
    While i < count
        If i > 0
            csv = IntelEngine_API.LongText(csv, "|")
        EndIf
        csv = IntelEngine_API.LongText(csv, StorageUtil.StringListGet(player, "Intel_RecentStoryEvents", i))
        i += 1
    EndWhile
    IntelEngine.WarmStoryTypeCountsFromCSV(csv)
    Core.DebugMsg("Story: warmed type counts from " + count + " recent events (C++)")
EndFunction

; =============================================================================
; LLM COMMUNICATION
; =============================================================================

Function SendStoryLLMRequest(String promptName, String callbackName, String contextJson)
    Int result = IntelEngine_API.Ask(promptName, "intel_story_dm", contextJson, Self, "IntelEngine_StoryEngine", callbackName)
    If result < 0
        Debug.Trace("[IntelEngine] StoryEngine: LLM call failed (" + promptName + ") code " + result)
        ClearPending()
    EndIf
EndFunction

; Where a SkyrimNet that the DLL cannot ask brings the answers (IntelEngine_API.Ask). A long one is the DLL's at once.
Function OldAnswer0(String response, Int success)
    response = IntelEngine_API.LongText("", response)
    OldAnswer(0, response, success)
EndFunction
Function OldAnswer1(String response, Int success)
    response = IntelEngine_API.LongText("", response)
    OldAnswer(1, response, success)
EndFunction
Function OldAnswer2(String response, Int success)
    response = IntelEngine_API.LongText("", response)
    OldAnswer(2, response, success)
EndFunction
Function OldAnswer3(String response, Int success)
    response = IntelEngine_API.LongText("", response)
    OldAnswer(3, response, success)
EndFunction
Function OldAnswer4(String response, Int success)
    response = IntelEngine_API.LongText("", response)
    OldAnswer(4, response, success)
EndFunction
Function OldAnswer5(String response, Int success)
    response = IntelEngine_API.LongText("", response)
    OldAnswer(5, response, success)
EndFunction
Function OldAnswer6(String response, Int success)
    response = IntelEngine_API.LongText("", response)
    OldAnswer(6, response, success)
EndFunction
Function OldAnswer7(String response, Int success)
    response = IntelEngine_API.LongText("", response)
    OldAnswer(7, response, success)
EndFunction
Function OldAnswer8(String response, Int success)
    response = IntelEngine_API.LongText("", response)
    OldAnswer(8, response, success)
EndFunction

Function OldAnswer(Int place, String response, Int success)
    String whose = IntelEngine_API.OldAnswerFor(place)
    If whose == "OnPoliticalDMResponse"
        Core.Politics.OnPoliticalDMResponse(response, success)
    ElseIf whose == "OnNPCInteractionResponse"
        OnNPCInteractionResponse(response, success)
    ElseIf whose == "OnDungeonMasterResponse"
        OnDungeonMasterResponse(response, success)
    ElseIf whose == "OnGrievanceResponse"
        OnGrievanceResponse(response, success)
    EndIf
EndFunction

; =============================================================================
; DUNGEON MASTER RESPONSE HANDLER
; =============================================================================

; Record the rejected dispatch FIRST so the failure flag lands on it, not on the previous entry (or an empty history).
; Rejections return before the success-path record and stale/racing callbacks never reach here, so nothing double-records.
Bool Function DispatchQuestOffer(Actor giver, Int questId)
    {4.0 quests (IntelEngine_Quests.OnQuestOffer): the giver of a quest the engine planned comes to the player as a
    story visitor does (seek_player), and the keeper makes the offer once their first line is said. False when they
    cannot come now; the plan is then dropped.}
    If giver == None || questId <= 0
        Return false
    EndIf
    String narration = IntelEngine.QuestText(questId, "narration")
    String why = ""
    If IsActive || ArrivalHandling
        why = "another story visitor is on the way"
    ElseIf giver.IsDead() || giver.IsInCombat() || IntelEngine.StoryPartyHeld(giver) || narration == ""
        why = "they cannot come now"
    ElseIf IntelEngine.IsHighStatusNPC(giver) || IntelEngine.IsJarl(giver)
        why = "a high-status NPC does not travel"
    ElseIf !IntelEngine.LivingWorldMayMove(giver, "quest")
        why = "held by a running quest"
    ElseIf !ApplyCooldownCheck(giver)
        why = "on story cooldown"
    EndIf
    If why != ""
        Core.DebugMsg("Quests: " + giver.GetDisplayName() + " cannot bring quest " + questId + ": " + why)
        Return false
    EndIf
    IntelEngine.NotifyStoryTypePicked("quest")
    IntelEngine.RecordStoryDispatch("quest", giver.GetDisplayName(), narration)
    IntelEngine.LivingWorldMomentDispatched(giver, "quest")
    StorageUtil.SetIntValue(giver, "Intel_QuestOffer", questId)
    StorageUtil.SetStringValue(giver, "Intel_TripFact", narration)
    ActiveStoryType = "seek_player"
    If !DispatchToTarget(giver, Game.GetPlayer(), narration, "story")
        StorageUtil.UnsetIntValue(giver, "Intel_QuestOffer")
        Return false
    EndIf
    AddRecentStoryEvent("quest: " + giver.GetDisplayName() + " -- " + narration)   ; kept with the save (see DispatchArcOffer)
    Core.DebugMsg("Quests: " + giver.GetDisplayName() + " sets out to offer quest " + questId)
    Return true
EndFunction

Bool Function WithinAWord(Actor who)
    {The player stands in the same room as them, a few steps off: what they have to say needs no walk worth the name.}
    Actor player = Game.GetPlayer()
    If who == None || !who.Is3DLoaded() || who.GetParentCell() != player.GetParentCell()
        Return false
    EndIf
    Return who.GetDistance(player) <= 1200.0
EndFunction

Actor AsideNPC = None           ; who turned back for a quest giver beside the player, and comes later (ComesAfterAll)
String AsideNarration = ""
String AsideType = ""
String AsideTopic = ""
Float AsideSince = 0.0
Float Property ASIDE_REST_HOURS = 1.0 AutoReadOnly
Float Property ASIDE_KEPT_HOURS = 48.0 AutoReadOnly

Bool Function MakesWay(Actor asker)
    {4.4: somebody with a story stands beside the player, and the one visitor under way is still far off. True when that
    visitor has turned back, and the asker can have their say. What they were coming for is kept, and they set out again
    later (ComesAfterAll). Not for a visitor who is near, at the door or speaking, whom the player sent for, who comes for a
    step of a story, by invitation or with somebody, or who has turned back once already: those are waited for, as before.}
    Actor visitor = ActiveStoryNPC
    Int trip = DispatchGeneration
    String kind = ActiveStoryType
    String purpose = ActiveNarration
    If !IsActive || ArrivalHandling || visitor == None || visitor == asker || purpose == ""
        Return false
    EndIf
    If kind != "seek_player" && kind != "informant"
        Return false
    EndIf
    If PublicRendezvous != None || GrievanceRoute != 0 || SeekingNews || DoorPhase != 0 || ActiveSecondNPC != None
        Return false
    EndIf
    If visitor.Is3DLoaded() || !WithinAWord(asker) || OrderedFromDashboard(visitor) || IntelEngine_Pair.Holds(visitor)
        Return false
    EndIf
    If StorageUtil.GetIntValue(visitor, "Intel_WentAside") > 0 || StorageUtil.GetIntValue(visitor, "Intel_ArcVisitFor") > 0 || StorageUtil.GetIntValue(visitor, "Intel_InvitedVisit") > 0
        Return false
    EndIf
    If StorageUtil.GetIntValue(visitor, "Intel_CourtTurn") > 0 || StorageUtil.GetIntValue(visitor, "Intel_FirstMeeting") > 0
        Return false
    EndIf
    Int theirOffer = StorageUtil.GetIntValue(visitor, "Intel_ArcOffer", 0)
    If theirOffer <= 0 && AsideNPC != None
        Return false    ; (one is kept at a time)
    EndIf
    String about = StorageUtil.GetStringValue(visitor, "Intel_ArrivalTopic")
    ; The questions above take time: still the same trip, and still not here?
    If visitor.Is3DLoaded() || !IsActive || ArrivalHandling || ActiveStoryNPC != visitor || DispatchGeneration != trip
        Return false
    EndIf
    If theirOffer > 0
        StorageUtil.UnsetIntValue(visitor, "Intel_ArcOffer")
    Else
        AsideNPC = visitor
        AsideNarration = purpose
        AsideType = kind
        AsideTopic = about
        AsideSince = Utility.GetCurrentGameTime()
    EndIf
    AbortStoryTravel("makes way for somebody who stands with the player", false)
    If theirOffer > 0
        IntelEngine.ArcOfferLater(theirOffer)    ; (a story of their own keeps, and is offered again in an hour)
    EndIf
    Return !IsActive && !ArrivalHandling
EndFunction

Function ComesAfterAll()
    {Whoever turned back for a quest giver (MakesWay) sets out again, once, with what they were coming for. The rules for any
    visitor hold: one at a time, and an hour's rest after the last. Counted when they first set out, so not counted again.}
    Actor visitor = AsideNPC
    If visitor == None || IsActive || ArrivalHandling || Core == None
        Return
    EndIf
    Float hours = (Utility.GetCurrentGameTime() - AsideSince) * 24.0
    If hours >= 0.0 && hours < ASIDE_REST_HOURS
        Return
    EndIf
    If hours < 0.0 || hours > ASIDE_KEPT_HOURS || visitor.IsDead() || visitor.IsDisabled() || IntelEngine.StoryPartyHeld(visitor)
        ; Too late, or with the player already: the player saw nothing of it.
        AsideNPC = None
        IntelEngine_Speech.MomentUnsent(visitor)
        Core.DebugMsg("Story: " + visitor.GetDisplayName() + ", who made way, does not come any more")
        Return
    EndIf
    If !Core.IsStoryEngineEnabled() || visitor.IsInCombat() || Core.FindSlotByAgent(visitor) >= 0 || !IntelEngine.LivingWorldMayMove(visitor, AsideType)
        Return
    EndIf
    ; Taken before they are sent, so that two looks in the same moment never send them twice.
    If AsideNPC != visitor || IsActive || ArrivalHandling
        Return
    EndIf
    AsideNPC = None
    StorageUtil.UnsetIntValue(visitor, "Intel_StoryLeaves")
    Core.RememberWhereFrom(visitor)
    If AsideTopic != ""
        StorageUtil.SetStringValue(visitor, "Intel_ArrivalTopic", AsideTopic)
    EndIf
    ActiveStoryType = AsideType
    If StartTargetTrip(visitor, Game.GetPlayer(), AsideNarration, "story", "Story engine", 0, false)
        StorageUtil.SetIntValue(visitor, "Intel_WentAside", 1)
        Core.DebugMsg("Story: " + visitor.GetDisplayName() + ", who made way, sets out again")
    ElseIf _dispatchRefusal != "door" && _dispatchRefusal != "nobody" && AsideNPC == None
        AsideNPC = visitor      ; not now: at a later look (at the door they had their answer)
    EndIf
EndFunction

Bool Function DispatchArcOffer(Actor asker, Int arcId)
    {4.0 story arcs (IntelEngine_Arcs.DebugArc, the director): the asker of an arc the engine planned comes to the
    player as a story visitor does (seek_player), and the arc keeper makes the offer once their say is over. False
    when they cannot come now. A distant asker held back before departure can wait for a meeting.}
    _dispatchRefusal = ""    ; (asked by the caller after a false: never an earlier visitor's answer at the door)
    If asker == None || arcId <= 0
        Return false
    EndIf
    String narration = IntelEngine.ArcText(arcId, "narration")
    String why = ""
    If asker.IsDead() || asker.IsInCombat() || narration == ""
        why = "they cannot come now"
    ElseIf IntelEngine.StoryPartyHeld(asker) && !WithinAWord(asker)
        ; Somebody who travels with the player is not sent after them; standing with the player they say it where
        ; they stand. (A report on 4.1.1, 2026-12-10: Ysolda travelled with the player and had a trouble that was
        ; talk in town. Fourteen times in twenty-five minutes her offer went out and was refused as "cannot come
        ; now", the player beside her and speaking to her, and the story never began.)
        why = "they travel with the player, and the player is not within a word of them"
    ElseIf (IntelEngine.IsHighStatusNPC(asker) || IntelEngine.IsJarl(asker)) && !WithinAWord(asker)
        ; A jarl, a steward, a court wizard or a housecarl never sets out to find the player; with the player in the
        ; same room they say it where they stand. (GitHub #67: Farengar's story, rumoured in town, was refused again
        ; and again while the player stood talking to him, and never began.)
        why = "a high-status NPC does not travel, and the player is not within a word of them"
    ElseIf !IntelEngine.LivingWorldMayMove(asker, "quest")
        why = "held by a running quest"
    EndIf
    ; Asked last: nobody turns back for an offer that could not be made anyway. (31 December 2026: a quest giver was refused
    ; fourteen times, the player beside them and speaking to them, while a visitor was coming from far away.)
    If why == "" && (IsActive || ArrivalHandling) && !MakesWay(asker)
        why = "another story visitor is on the way"
    EndIf
    If why != ""
        ; Only a blocked departure. No approach, memory injection or door choice took place.
        ; Once nearby, use the normal offer rules so a blocked meeting cannot renew itself forever.
        If narration != "" && !asker.Is3DLoaded() && !asker.IsDead() && !asker.IsInCombat()
            _dispatchRefusal = "wait_here"
        EndIf
        Core.DebugMsg("Arcs: " + asker.GetDisplayName() + " cannot bring arc " + arcId + ": " + why)
        Return false
    EndIf
    ; One story is one moment, in the budget, the pace and the history: not counted again when it was made, got no answer
    ; and the two have not been apart since, nor when the last try never reached the player. (Test game, 2026-12-23: one
    ; offer in one stay at an inn counted three times, and nobody else's turn came.)
    Bool counted = IntelEngine_Speech.ArcOfferCounted(asker, arcId)
    If !counted
        IntelEngine.NotifyStoryTypePicked("quest")
        IntelEngine.RecordStoryDispatch("quest", asker.GetDisplayName(), narration)
        IntelEngine.LivingWorldMomentDispatched(asker, "quest")
    EndIf
    StorageUtil.UnsetIntValue(asker, "Intel_StoryLeaves")
    Core.RememberWhereFrom(asker)
    StorageUtil.SetIntValue(asker, "Intel_ArcOffer", arcId)
    StorageUtil.SetStringValue(asker, "Intel_TripFact", narration)
    ; 4.2: somebody who comes from elsewhere with a story does not know where the player is either (the user,
    ; 2026-12-12: "NPCs never searching for the player when giving a quest but rather approach him directly"). With
    ; the player in a town, two in three ask one of its people first, as a visitor without a story does (SendSeeker;
    ; HeldBySearch has them do it on their way in). They always come: the asking in another town with nobody coming
    ; is not for somebody with a story. Standing with the player already, nobody asks where the player is.
    ClearSearch(asker)
    If !WithinAWord(asker) && IntelEngine_Speech.SearchPlanComing(asker) == 1
        StorageUtil.SetIntValue(asker, "Intel_SearchPhase", 1)
    EndIf
    ActiveStoryType = "seek_player"
    If !DispatchToTarget(asker, Game.GetPlayer(), narration, "story")
        StorageUtil.UnsetIntValue(asker, "Intel_ArcOffer")
        ClearSearch(asker)
        Return false
    EndIf
    ; Kept with the save, as every other moment is (WarmStoryTypeCounts): the variety of the next choices counted the
    ; tales of this session only, and forgot them at the next load. (A tale's visit and shadowing are steps of the tale
    ; counted here, and are not counted again: within a session they count nothing either.)
    If !counted
        AddRecentStoryEvent("quest: " + asker.GetDisplayName() + " -- " + narration)
    EndIf
    Core.DebugMsg("Arcs: " + asker.GetDisplayName() + " sets out to ask the player (arc " + arcId + ")")
    Return true
EndFunction

Event OnTalkInPassing(String eventName, String strArg, Float numArg, Form sender)
    {4.4 (TalkBridge.cpp): somebody has a word for whoever stands beside them, about something the town talks of. No director is asked.
    "tell": they pass it on where the player can hear it. "ask": it is about the other one, who is asked whether it is so. "home": the
    player is elsewhere, and somebody passes on what they overheard. The DLL has chosen the two and the words; here only what holds
    right now, and it hears whether it was said. What was not said keeps.}
    Actor a = sender as Actor
    Actor b = IntelEngine_Speech.PassingWith(a)
    String words = IntelEngine_Speech.PassingWords(a)
    If a == None || b == None || words == ""
        Return
    EndIf
    Bool said = false
    If Core != None && Core.IsStoryEngineEnabled() && NPCTickEnabled && TypeNPCGossipEnabled && FreeToWait(a) && FreeToWait(b) && !IntelEngine.QuestInvolves(a) && !IntelEngine.QuestInvolves(b)
        If strArg == "home"
            If CanSimulateSocial(a, b) && Core.InjectGossip(a, b, words, false)
                AddRecentStoryEvent("npc_gossip: " + a.GetDisplayName() + " told " + b.GetDisplayName() + ": " + words)
                SpreadGossipOffScreen(a, b, words)
                said = true
            EndIf
        ElseIf SocialPairNear(a, b, SOCIAL_HOLD_PAIR_DISTANCE) && InNarrationRange(a)
            String about = b.GetDisplayName()
            If strArg == "ask"
                If PerformVisibleInteraction(a, b, "asks " + about + " whether it is so, what goes round about them: " + words, "npc_interaction", "", None, None, words)
                    RecordNPCSocial(a, b, "npc_interaction", "asked " + about + " whether it is so, what goes round about them: " + words, \
                        "was asked by " + a.GetDisplayName() + " whether it is so, what goes round about them: " + words, "", words)
                    said = true
                EndIf
            ElseIf PerformVisibleInteraction(a, b, "told " + about + ": " + words, "npc_gossip", words, a, b)
                RecordNPCSocial(a, b, "npc_gossip", "", "", words, words)
                said = true
            EndIf
            If said
                HoldAfterScene(a, b)
                ; (Two do not follow each other: the next scene of the director's comes a game hour later at the earliest.)
                Float interval = NPCTickIntervalHours / 24.0
                Float rest = Utility.GetCurrentGameTime() + 1.0 / 24.0
                If LastNPCTickTime + interval < rest
                    LastNPCTickTime = rest - interval
                EndIf
            EndIf
        EndIf
    EndIf
    IntelEngine_Speech.PassingDone(a, said)
EndEvent

Event OnInvitedVisit(String eventName, String strArg, Float numArg, Form sender)
    {Somebody the player once invited ("come by my house some time", "see you around") takes them up on it (the user,
    2026-12-08). BondBridge::CheckInvites decided it is due and the moment fits; here only what holds right now.
    Nothing goes out, and the DLL asks again later, when someone else's visit is on the way or they cannot come.}
    Actor who = sender as Actor
    Actor player = Game.GetPlayer()
    If who == None || Core == None || !Core.IsStoryEngineEnabled() || IsActive || ArrivalHandling
        Return
    EndIf
    If who.IsDead() || who.IsInCombat() || who.IsDisabled() || IntelEngine.StoryPartyHeld(who) || !IntelEngine.LivingWorldMayMove(who, "invited_visit")
        Return
    EndIf
    ; Nothing is said or recorded for a visit that cannot start now (asked again later).
    If Core.IsUnsuitableTaskAgent(who) || (Core.FindFreeAgentSlot() < 0 && Core.FindSlotByAgent(who) < 0)
        Return
    EndIf
    String name = who.GetDisplayName()
    String pname = player.GetDisplayName()
    String narration
    If strArg == "missed"
        ; A distant, simulated call at a known address. Never start a travel
        ; package or disclose where the player actually is.
        If Core.FindSlotByAgent(who) < 0 && IntelEngine_API.VisitKnock(who, 3, true, true)
            ; VisitKnock takes the invitation. A normal story dispatch releases the NPC's own package.
            RememberPaper(who)
        EndIf
        Return
    EndIf
    ; The invitation says why they are visiting. It says nothing about familiarity with the house,
    ; urgency, or how they feel. The trip fact can be recorded before anyone answers the door.
    String purpose = "visit " + pname
    If strArg == "home"
        purpose = "visit " + pname + " at home"
    EndIf
    narration = name + " has come to " + purpose + " as " + pname + " invited them to."
    ; The player may have taken the invitation back since the DLL sent this. Asked last, before anything is recorded or
    ; reserved. (Mode 0 of VisitKnock only asks.)
    If !IntelEngine_API.VisitKnock(who, 0, true, true)
        Core.DebugMsg("Invitation: " + name + " does not set out: it no longer stands")
        Return
    EndIf
    IntelEngine.RecordStoryDispatch("seek_player", name, narration)
    StorageUtil.SetStringValue(who, "Intel_TripFact", "set out to " + purpose + " by invitation")
    StorageUtil.UnsetIntValue(who, "Intel_StoryLeaves")
    Core.RememberWhereFrom(who)
    ActiveStoryType = "seek_player"
    ; On arrival they have something in mind to do together (OnStoryNPCArrived, H3).
    StorageUtil.SetIntValue(who, "Intel_InvitedVisit", 1)
    If !DispatchToTarget(who, player, narration, "story")
        StorageUtil.UnsetIntValue(who, "Intel_InvitedVisit")
        If _dispatchRefusal == "door" || _dispatchRefusal == "nobody"
            ; They came and were sent away, or nobody came to the door: the invitation was taken up all the same
            ; (else the same person knocked again every ten minutes).
            IntelEngine.LivingWorldMomentDispatched(who, "invited_visit")
        EndIf
        Return
    EndIf
    ; Counted as a visit, and the invitation is used up (LivingWorldBridge::OnStoryDispatched).
    IntelEngine.LivingWorldMomentDispatched(who, "invited_visit")
    Core.DebugMsg("Invitation: " + name + " sets out to take the player up on it (" + strArg + ")")
EndEvent

Event OnCourtVisit(String eventName, String strArg, Float numArg, Form sender)
    {Somebody the player freed comes for the turn that is due (Courtship.h: 1 a time together, 2 a talk, 3 the question).
    CourtshipBridge::Look decided it: the player has shown in a talk that they want it, the days are over, the moment fits.
    Here only what holds right now; nothing goes out otherwise, and it is looked at again later. The visitor is told what
    happened between the two, never what to feel.}
    Actor who = sender as Actor
    Actor player = Game.GetPlayer()
    Int turn = numArg as Int
    If who == None || turn < 1 || turn > 3 || LivingWorldNoCourtship || Core == None || !Core.IsStoryEngineEnabled() || IsActive || ArrivalHandling
        Return
    EndIf
    If who.IsDead() || who.IsInCombat() || who.IsDisabled() || IntelEngine.StoryPartyHeld(who) || !IntelEngine.LivingWorldMayMove(who, "seek_player")
        Return
    EndIf
    If Core.IsUnsuitableTaskAgent(who) || (Core.FindFreeAgentSlot() < 0 && Core.FindSlotByAgent(who) < 0)
        Return
    EndIf
    String narration = CourtReason(who.GetDisplayName(), player.GetDisplayName(), turn)
    IntelEngine.RecordStoryDispatch("seek_player", who.GetDisplayName(), narration)
    StorageUtil.SetStringValue(who, "Intel_TripFact", narration)
    StorageUtil.UnsetIntValue(who, "Intel_StoryLeaves")
    Core.RememberWhereFrom(who)
    ActiveStoryType = "seek_player"
    ; (Somebody the player knows and expects: they say who they are at the door, as an invited guest does.)
    StorageUtil.SetIntValue(who, "Intel_InvitedVisit", 1)
    StorageUtil.SetIntValue(who, "Intel_CourtTurn", turn)
    If !DispatchToTarget(who, player, narration, "story")
        StorageUtil.UnsetIntValue(who, "Intel_InvitedVisit")
        StorageUtil.UnsetIntValue(who, "Intel_CourtTurn")
        If _dispatchRefusal == "door" || _dispatchRefusal == "nobody"
            ; They came and were sent away, or nobody came to the door: that is no yes.
            IntelEngine_Courtship.SentAway(who)
            IntelEngine.LivingWorldMomentDispatched(who, "seek_player")
        EndIf
        Return
    EndIf
    IntelEngine_Courtship.SetOut(who)
    IntelEngine.LivingWorldMomentDispatched(who, "seek_player")   ; it counts as a visit like any other
    Core.DebugMsg("Courtship: " + who.GetDisplayName() + " sets out (" + strArg + ")")
EndEvent

String Function CourtReason(String name, String pname, Int turn)
    {Why they come, from what happened between the two and nothing else.}
    String reason = pname + " freed " + name + " from captivity, and the two have talked since. "
    If turn == 1
        Return reason + "The last time, " + pname + " let " + name + " know in " + pname + "'s own words that this could be more than friendship. " + \
            name + " has come to spend some time with " + pname + ". What " + name + " makes of it is " + name + "'s own to say."
    ElseIf turn == 2
        Return reason + name + " came by once already to spend some time together, and " + pname + " has said again that this could be more than friendship. " + \
            name + " has come to sit down with " + pname + " and talk about the two of them: what each of them hopes for, and what stands in the way."
    EndIf
    Return reason + "They have spent time together and talked about the two of them, and each has said they would like it to be more. " + \
        "Whether the two of them are to be a couple from now on is still open between them. " + \
        name + " has come to ask " + pname + " exactly that, and it is the first thing " + name + " says: one plain question. " + \
        "The answer is " + pname + "'s to give, and " + name + " takes it as it is given, a no as kindly as a yes."
EndFunction

Function DebugCourtship(Actor who, String what, Float number)
    {For tests: "freed", "grown", "said", "rested", "visit", "read", "way", "look" (CourtshipBridge.cpp); the log has the answer.}
    IntelEngine_Courtship.Debug(who, what, number)
EndFunction

Bool Function DispatchArcVisit(Actor who, Int arcId, String narration)
    {A tale's visit step (IntelEngine_Arcs.Visit): its person comes to the player as a story visitor does
    (seek_player); once there they have their say, and the talk is the step. False when they cannot come now (the
    DLL asks again later).}
    If who == None || arcId <= 0 || narration == ""
        Return false
    EndIf
    String why = ""
    If IsActive || ArrivalHandling
        why = "another story visitor is on the way"
    ElseIf who.IsDead() || who.IsInCombat()
        why = "they cannot come now"
    ElseIf IntelEngine.StoryPartyHeld(who) && !WithinAWord(who)
        ; As with a story's asker (DispatchArcOffer): one who travels with the player says it where they stand.
        why = "they travel with the player, and the player is not within a word of them"
    ElseIf IntelEngine.IsHighStatusNPC(who) || IntelEngine.IsJarl(who)
        why = "a high-status NPC does not travel"
    ElseIf !IntelEngine.LivingWorldMayMove(who, "quest")
        why = "held by a running quest"
    EndIf
    If why != ""
        Core.DebugMsg("Arcs: " + who.GetDisplayName() + " cannot visit for arc " + arcId + ": " + why)
        Return false
    EndIf
    IntelEngine.RecordStoryDispatch("seek_player", who.GetDisplayName(), narration)
    StorageUtil.SetStringValue(who, "Intel_TripFact", narration)
    StorageUtil.UnsetIntValue(who, "Intel_StoryLeaves")
    Core.RememberWhereFrom(who)
    ActiveStoryType = "seek_player"
    If !DispatchToTarget(who, Game.GetPlayer(), narration, "story")
        Return false
    EndIf
    StorageUtil.SetIntValue(who, "Intel_ArcVisitFor", arcId)
    StorageUtil.UnsetIntValue(who, "Intel_SetOutApart")     ; (the talk is the story's next step: it is said, whoever they travel with by then)
    Core.DebugMsg("Arcs: " + who.GetDisplayName() + " sets out to see the player (arc " + arcId + ")")
    Return true
EndFunction

Float Property ARC_STALK_SECONDS = 75.0 AutoReadOnly   ; a tale's stalker comes forward after this long unnoticed

Bool Function DispatchArcStalk(Actor who, Int arcId, String narration)
    {A tale's stalk step (IntelEngine_Arcs.Visit): its person shadows the player out of doors, sneaking, holding back
    when the player stops. Caught (the player notices them), or after a while unnoticed when they gather their courage
    and come forward, they have their say, and the talk is the step. False when they cannot now (the DLL asks again).}
    If who == None || arcId <= 0 || narration == ""
        Return false
    EndIf
    Actor player = Game.GetPlayer()
    String why = ""
    If IsActive || ArrivalHandling
        why = "another story visitor is on the way"
    ElseIf who.IsDead() || who.IsInCombat() || IntelEngine.StoryPartyHeld(who)
        why = "they cannot come now"
    ElseIf IntelEngine.IsHighStatusNPC(who) || IntelEngine.IsJarl(who)
        why = "a high-status NPC does not trail anyone"
    ElseIf !IntelEngine.LivingWorldMayMove(who, "quest")
        why = "held by a running quest"
    ElseIf player.GetParentCell() == None || player.GetParentCell().IsInterior()
        why = "the player is indoors"
    EndIf
    If why != ""
        Core.DebugMsg("Arcs: " + who.GetDisplayName() + " cannot shadow the player for arc " + arcId + ": " + why)
        Return false
    EndIf
    IntelEngine.RecordStoryDispatch("stalker", who.GetDisplayName(), narration)
    StorageUtil.SetStringValue(who, "Intel_TripFact", narration)
    ActiveStoryType = "stalker"
    Int claimedGeneration = DispatchGeneration + 1
    If !DispatchToTarget(who, player, narration, "story")
        Return false
    EndIf
    If !StillOwns(who, claimedGeneration, "stalker")
        Return false
    EndIf
    StorageUtil.SetIntValue(who, "Intel_ArcStalk", arcId)
    StorageUtil.UnsetIntValue(who, "Intel_SetOutApart")     ; (as in DispatchArcVisit)
    StorageUtil.SetIntValue(who, "Intel_SneakPhase", 1)
    ReapplyTravelPackage(who)
    StorageUtil.SetFloatValue(who, "Intel_SneakStartTime", Utility.GetCurrentRealTime())
    Core.DebugMsg("Arcs: " + who.GetDisplayName() + " shadows the player (arc " + arcId + ")")
    Return true
EndFunction

Bool Function TalkOver(Actor npc)
    {Nobody is speaking between this visitor and the player any more, by what was actually said (SkyrimNet's own
    account): no line of theirs is being said or on its way, their last one is a while ago, and the player has said
    nothing for a little longer (an answer takes a few seconds to begin). Not by the dialogue target: many people
    carry one for minutes after the last word.}
    If IntelEngine.IsNPCSpeechPending(npc)
        Return false
    EndIf
    Float theirs = IntelEngine.GetSecondsSinceNPCSpoke(npc)
    Float mine = IntelEngine.GetSecondsSincePlayerSpoke()
    Return (theirs < 0.0 || theirs >= LEAVE_AFTER_TALK_SECONDS) && (mine < 0.0 || mine >= LEAVE_AFTER_TALK_SECONDS * 2.0)
EndFunction

Function VisitOver(Actor npc)
    {A story visitor's business with the player is settled (their offer was answered, their part of the talk is done):
    they do not stand about for the rest of the visit. Once the talk between the two has ended they take their leave
    and walk back where they came from (CheckStoryLingerCleanup, Core.WalkBack).}
    If npc == None
        Return
    EndIf
    If StorageUtil.FormListFind(Game.GetPlayer(), "Intel_StoryLingerActors", npc as Form) >= 0
        StorageUtil.SetIntValue(npc, "Intel_StoryLeaves", 1)
    Else
        ; Not held by a visit (any more): nothing keeps them, they only need a way to go.
        Core.WalkBack(npc)
    EndIf
EndFunction

Function StoryGone(Actor npc, Int arcId)
    {W3: the player ended this story quietly. Whoever is still on the way to them for a step of it, openly or trailing
    them unseen, turns back.}
    If npc == None || !IsActive || ArrivalHandling || ActiveStoryNPC != npc
        Return
    EndIf
    If StorageUtil.GetIntValue(npc, "Intel_ArcVisitFor", 0) != arcId && StorageUtil.GetIntValue(npc, "Intel_ArcStalk", 0) != arcId
        Return
    EndIf
    StorageUtil.UnsetIntValue(npc, "Intel_ArcStalk")
    StorageUtil.UnsetIntValue(npc, "Intel_ArcStalkCaught")
    AbortStoryTravel("its story was ended by the player")
EndFunction

Function SignalArcAskerArrived(Actor npc)
    {The asker of a story arc reached the player (IntelEngine_Arcs.OnAskerArrived makes the offer).}
    Int arcOffered = StorageUtil.GetIntValue(npc, "Intel_ArcOffer", 0)
    If arcOffered <= 0
        Return
    EndIf
    StorageUtil.UnsetIntValue(npc, "Intel_ArcOffer")
    Int handle = ModEvent.Create("IntelEngine_ArcAskerArrived")
    If handle
        ModEvent.PushForm(handle, npc)
        ModEvent.PushInt(handle, arcOffered)
        ModEvent.Send(handle)
    EndIf
EndFunction

Function RejectStory(String typeWithSub, String npcName, String narration, String reason)
    IntelEngine.RecordStoryDispatch(typeWithSub, npcName, narration)
    IntelEngine.MarkLastDispatchFailed(reason)
EndFunction

Function OnDungeonMasterResponse(String response, Int success)
    ResolveStoryAnswer(response, success, false)
EndFunction

Function ResolveStoryAnswer(String response, Int success, Bool personal, Bool inquiry = false)
    ; ArrivalHandling as well: a message or quest courier who has just arrived is still being handled with
    ; IsActive already off (see TickScheduler). The answer to a request sent before that must not start a story.
    If IsActive || ArrivalHandling
        return
    EndIf
    Int admittedGeneration = DispatchGeneration
    ClearPending()

    If success != 1
        Debug.Trace("[IntelEngine] StoryEngine: DM LLM response failed")
        IntelEngine_Speech.NoteTrouble(None, "call", "intel_story_dm")
        return
    EndIf

    Int responseLen = StringUtil.GetLength(response)
    Debug.Trace("[IntelEngine] StoryEngine: DM response len=" + responseLen + " success=" + success)

    If !ParseShouldAct(response)
        Core.DebugMsg("Story DM: rejected (no compelling story)")
        return
    EndIf

    String storyType = ExtractJsonField(response, "type")
    String npcName = ExtractJsonField(response, "npc")
    String narration = ExtractJsonField(response, "narration")

    If storyType == ""
        Debug.Trace("[IntelEngine] StoryEngine: DM response missing type -- response len=" + responseLen)
        return
    EndIf

    ; Faction ambush doesn't use a candidate NPC — handle separately before NPC validation
    If storyType == "faction_ambush"
        IntelEngine.NotifyStoryTypePicked(storyType)
        IntelEngine.RecordStoryDispatch(storyType, ExtractJsonField(response, "ambushFaction"), narration)
        HandleFactionAmbushDispatch(narration, response)
        return
    EndIf

    ; Faction quests (faction_combat, faction_rescue, faction_battle) always use FindFactionMember —
    ; the DM has no faction context for candidates, so C++ handles NPC selection.
    ; Check subtype REGARDLESS of whether the LLM filled npc (it shouldn't, but may ignore the prompt).
    Bool isFactionQuest = false
    If storyType == "quest"
        String preSubTypeEarly = ExtractJsonField(response, "questSubType")
        If preSubTypeEarly == "faction_combat" || preSubTypeEarly == "faction_rescue" || preSubTypeEarly == "faction_battle"
            isFactionQuest = true
            If npcName != ""
                Core.DebugMsg("Story DM: faction quest " + preSubTypeEarly + " sent npc='" + npcName + "' -- ignoring (system handles NPC selection)")
                npcName = ""
            EndIf
        ElseIf npcName == ""
            Debug.Trace("[IntelEngine] StoryEngine: DM response missing npc -- response len=" + responseLen)
            return
        EndIf
    ElseIf npcName == ""
        Debug.Trace("[IntelEngine] StoryEngine: DM response missing npc -- response len=" + responseLen)
        return
    EndIf

    ; Track quest subtypes separately so "quest/rescue" doesn't block "quest/faction_battle".
    ; Build typeWithSub once and reuse it for BOTH NotifyStoryTypePicked (counts) and
    ; RecordStoryDispatch (history) — single source of truth for sub-type derivation.
    String typeWithSub = storyType
    If storyType == "quest"
        String subTypeForTracking = ExtractJsonField(response, "questSubType")
        If subTypeForTracking != ""
            typeWithSub = "quest/" + subTypeForTracking
        EndIf
    EndIf

    ; Resolve primary NPC from candidate pool (exact FormID, no name ambiguity)
    ; For faction quests with empty npc, FindFactionMember provides the NPC in HandleQuestDispatch
    Actor npc = None
    If !isFactionQuest
        npc = IntelEngine.ResolveStoryCandidate(npcName)
        If npc == None || npc.IsDead() || npc.IsDisabled()
            ; Vanilla "Courier" / "Messenger" refs are kept .Disable()'d between
            ; CourierQuest deliveries, so they exist in the index but IsDisabled
            ; rejects them. Substitute with a real actor who can physically walk:
            ;   - alliedFaction → FindFactionMember (faction guard/soldier)
            ;   - sender → FindMessengerForSender (household/associate/guard/civilian
            ;     near the sender, same cascade real messages use)
            String lowerNpcName = IntelEngine.StringToLower(npcName)
            If storyType != "message" && (lowerNpcName == "courier" || lowerNpcName == "messenger")
                String substReason = "rejected (see native ResolveStoryCandidate diagnostics)"
                If npc != None
                    substReason = "disabled"
                    If npc.IsDead()
                        substReason = "dead"
                    EndIf
                EndIf
                ; Clear the disabled/dead Courier so the fallback paths overwrite it.
                npc = None
                String substFaction = ExtractJsonField(response, "alliedFaction")
                If substFaction != ""
                    npc = IntelEngine.FindFactionMember(substFaction)
                    If npc != None
                        Core.DebugMsg("Story DM: substitution reason=" + substReason + " route=faction " + substFaction + " actor=" + npc.GetDisplayName())
                    Else
                        Core.DebugMsg("Story DM: fallback failed reason=" + substReason + " route=faction " + substFaction)
                    EndIf
                EndIf
                If npc == None
                    String substSender = ExtractJsonField(response, "sender")
                    If substSender != ""
                        Actor senderActor = IntelEngine.ResolveStoryCandidate(substSender)
                        If senderActor != None && !senderActor.IsDead() && !senderActor.IsDisabled()
                            npc = IntelEngine.FindMessengerForSender(senderActor)
                            If npc != None
                                Core.DebugMsg("Story DM: substitution reason=" + substReason + " route=sender-messenger " + substSender + " actor=" + npc.GetDisplayName())
                            EndIf
                        EndIf
                        If npc == None
                            Core.DebugMsg("Story DM: fallback failed reason=" + substReason + " route=sender-messenger " + substSender + " (sender rejected/dead/disabled or no messenger)")
                        EndIf
                    EndIf
                EndIf
            EndIf
            If npc == None || npc.IsDead() || npc.IsDisabled()
                Core.DebugMsg("Story DM: NPC '" + npcName + "' not found or invalid")
                RejectStory(typeWithSub, npcName, narration, "npc not found / dead / disabled")
                return
            EndIf
        EndIf
    EndIf
    ; Cooldown and NPC-specific checks only apply when we have a resolved NPC
    If npc != None
        ; High-status NPCs (Jarls, essential leaders) should never physically travel.
        ; Only block types where the NPC walks to the player:
        ;   - "message" is exempt: NPC is the SENDER, a courier physically travels
        ;   - "quest" is exempt: courier/sender logic in HandleQuestDispatch handles this
        ; Block: seek_player, informant, road_encounter, ambush, stalker
        If IntelEngine.IsHighStatusNPC(npc) && storyType != "message" && storyType != "quest"
            Core.DebugMsg("Story DM: " + npc.GetDisplayName() + " is high-status - rejected (should use courier mode)")
            RejectStory(typeWithSub, npcName, narration, "high-status NPC cannot physically travel")
            return
        EndIf
        ; Hold restriction enforcement — the LLM may ignore the Eligible line.
        ; Server-side reject if the NPC doesn't pass hold restriction for this type.
        If !IntelEngine.CheckHoldRestriction(npc, storyType)
            Core.DebugMsg("Story DM: " + npc.GetDisplayName() + " rejected - hold restriction for " + storyType)
            RejectStory(typeWithSub, npcName, narration, "hold restriction")
            return
        EndIf
        ; 4.0: someone in a running quest moves only as "Quest NPCs may move" allows, and the target of
        ; an objective the player has open never does (the LLM may ignore the candidate's Quest line).
        If IntelEngine.StoryPartyHeld(npc)
            RejectStory(typeWithSub, npcName, narration, "NPC has joined the party or is waiting")
            return
        EndIf
        If !IntelEngine.LivingWorldMayMove(npc, storyType)
            Core.DebugMsg("Story DM: " + npc.GetDisplayName() + " rejected - cannot leave where they are now for " + storyType)
            RejectStory(typeWithSub, npcName, narration, "cannot leave where they are now (a running quest, or a small child at home)")
            return
        EndIf

        ; 4.0: someone right here with the player is only offered for a quest (a public plea); any other moment
        ; would send them off and bring them back in view.
        If storyType != "quest" && storyType != "seek_player" && storyType != "informant" && npc.GetParentCell() == Game.GetPlayer().GetParentCell()
            Core.DebugMsg("Story DM: " + npc.GetDisplayName() + " is right here - only a quest (a public plea) fits, not " + storyType)
            RejectStory(typeWithSub, npcName, narration, "npc already in player's cell")
            return
        EndIf

        ; Re-validate: reject player-targeted types if NPC ended up in the player's cell
        ; (pool was built seconds ago — player may have moved cells during LLM round-trip)
        If storyType == "seek_player" || storyType == "informant"
            Cell npcCell = npc.GetParentCell()
            Cell playerCell = Game.GetPlayer().GetParentCell()
            If npcCell != None && playerCell != None && npcCell == playerCell
                Core.DebugMsg("Story DM: " + npc.GetDisplayName() + " already in player's cell, skipping " + storyType)
                RejectStory(typeWithSub, npcName, narration, "npc already in player's cell")
                return
            EndIf
        EndIf

        ; Stalker/ambush require outdoor space — interiors are too small for sneak gameplay
        If storyType == "stalker" || storyType == "ambush"
            Cell playerCell2 = Game.GetPlayer().GetParentCell()
            If playerCell2 != None && playerCell2.IsInterior()
                Core.DebugMsg("Story DM: rejecting " + storyType + " -- player is in interior")
                RejectStory(typeWithSub, npcName, narration, "interior cell rejects stalker/ambush")
                return
            EndIf
        EndIf
    EndIf

    If isFactionQuest
        Core.DebugMsg("Story DM [quest/faction]: " + ExtractJsonField(response, "questSubType") + " -- " + narration)
    Else
        Core.DebugMsg("Story DM [" + storyType + "]: " + npc.GetDisplayName() + " -- " + narration)
    EndIf

    ; C++ validates: MCM toggles, known subtypes, field presence (stale-bytecode-safe)
    ; Uses the same bitmask approach as BuildExcludeList for toggle packing.
    Int toggles = PackToggleBitmask()
    Int envFlags = PackEnvFlags(Game.GetPlayer())
    String validateJson = IntelEngine.ValidateStoryResponse(response, toggles, envFlags)
    If IntelEngine.StoryResponseGetField(validateJson, "valid") != "true"
        String validationReason = IntelEngine.StoryResponseGetField(validateJson, "reason")
        Core.DebugMsg("Story DM: C++ validation rejected -- " + validationReason)
        RejectStory(typeWithSub, npcName, narration, "validation: " + validationReason)
        return
    EndIf

    ; Papyrus-only checks: Jarl (requires Actor), quest active state
    If npc != None && IntelEngine.IsJarl(npc) && storyType != "message" && storyType != "quest"
        Core.DebugMsg("Story DM: rejecting " + storyType + " for Jarl " + npc.GetDisplayName())
        ; Reuse the high-status reason — a Jarl is semantically a high-status NPC; collapsing
        ; the two strings keeps Rule 14's bullet count tight and avoids drift.
        RejectStory(typeWithSub, npcName, narration, "high-status NPC cannot physically travel")
        return
    EndIf

    ; Quest-specific Papyrus-only check: only one quest at a time
    If storyType == "quest"
        If QuestActive
            Core.DebugMsg("Story DM: quest rejected -- one already active")
            RejectStory(typeWithSub, npcName, narration, "a quest is already active")
            return
        EndIf
        ; Field validation handled by C++ ValidateStoryResponse above
    ElseIf storyType == "message"
        If ExtractJsonField(response, "msgContent") == ""
            Core.DebugMsg("Story DM: message rejected -- missing msgContent")
            ; Prefix with "validation: " so it falls under Rule 14's existing validation bullet
            ; instead of being a one-off undocumented reason.
            RejectStory(typeWithSub, npcName, narration, "validation: missing msgContent")
            return
        EndIf
    EndIf

    If IsActive || ArrivalHandling || DispatchGeneration != admittedGeneration
        return
    EndIf
    Int personalRoute = 0
    If inquiry
        If npc == None || storyType != "seek_player" || npc.GetFormID() != (ExtractJsonField(response, "guest_ref") as Int) || !Core.IsStoryEngineEnabled() || !TypeSeekPlayerEnabled
            Return
        EndIf
        If !IntelEngine.LivingWorldMayDeliver(0, false)
            Return
        EndIf
        ; A wish to ask is not a dispatch. First find a real local.
        SendSeeker(npc, narration, true)
        Return
    EndIf
    If personal
        If npc == None || storyType != "seek_player" || !Core.IsStoryEngineEnabled() || !TypeSeekPlayerEnabled
            Return
        EndIf
        Bool road = TypeRoadEncounterEnabled && IntelEngine.CheckHoldRestriction(npc, "road_encounter")
        personalRoute = IntelEngine_Speech.GrievanceRoute(npc, ExtractJsonField(response, "ticket"), road)
        If personalRoute == 0 || IsActive || ArrivalHandling || DispatchGeneration != admittedGeneration
            Return
        EndIf
    EndIf
    If npc != None && !StoryCooldownReady(npc)
        Core.DebugMsg("Story DM: " + npc.GetDisplayName() + " on cooldown")
        RejectStory(typeWithSub, npcName, narration, "on story cooldown")
        return
    EndIf
    ; 4.3: a child of the player's who has never met them knows no face to look for. With nobody there to ask any more
    ; they stay where they are, and it costs nobody's turn (Search.h, Plan::Stay).
    If npc != None && storyType == "seek_player" && personalRoute == 0 && !IntelEngine_Speech.SearchMayGo(npc)
        RejectStory(typeWithSub, npcName, narration, "nobody to ask after a face they have never seen")
        Return
    EndIf
    ; No completed dispatch, personal cooldown or budget charge for an unsent letter.
    If storyType == "message"
        If SendStoryLetter(npc, response) == 0
            RejectStory(typeWithSub, npcName, narration, "letter held by post or pacing")
            Return
        EndIf
        narration = "wrote a sealed letter for the player"
    EndIf
    If npc != None
        RecordStoryCooldown(npc)
    EndIf
    IntelEngine.NotifyStoryTypePicked(typeWithSub)
    IntelEngine.RecordStoryDispatch(typeWithSub, npcName, narration)
    IntelEngine.LivingWorldMomentDispatched(npc, storyType)

    ; Route by type
    If storyType == "seek_player"
        If personalRoute > 0
            ; The actual caller knows the grievance. Neither the household nor a bystander learns it here.
            ActiveStoryType = "seek_player"
            Bool challenge = ExtractJsonField(response, "challenge") == "yes"
            If !StartTargetTrip(npc, Game.GetPlayer(), narration, "story", "Story engine", personalRoute, challenge) && _dispatchRefusal != "door" && _dispatchRefusal != "nobody"
                IntelEngine_Speech.MomentUnsent(npc, _dispatchRefusal != "slots")
            EndIf
            Return
        EndIf
        SendSeeker(npc, narration)

    ElseIf storyType == "message"
        Return  ; already posted, no travelling actor or task slot

    ElseIf storyType == "ambush" || storyType == "stalker"
        HandleAmbushStalkerDispatch(npc, narration, response, storyType)

    ElseIf storyType == "quest"
        HandleQuestDispatch(npc, narration, response)
        If _questRefusal != ""
            IntelEngine_Speech.MomentUnsent(npc)
        EndIf

    ElseIf storyType == "informant"
        String subjectName = ExtractJsonField(response, "subject")
        String rumor = Core.InformantRumor(subjectName, ExtractJsonField(response, "rumor"), ExtractJsonField(response, "gossip"))
        String gossipSource = ExtractJsonField(response, "sender")
        If subjectName != "" && rumor != ""
            If gossipSource == ""
                gossipSource = Core.InformantLead(npc.GetDisplayName(), rumor, true)
            EndIf
            ; The informant never heard it from the player: the player was not there to tell anybody anything (Faustus,
            ; 4 Dec 2026: "the player told a rumor to a dismissed follower far away"). Taken as seen with their own eyes.
            ; (Papyrus compares strings without regard to capitals.)
            If gossipSource != "" && gossipSource == Game.GetPlayer().GetDisplayName()
                Core.DebugMsg("Story DM: informant " + npc.GetDisplayName() + " was to have heard it from the player: told as seen")
                gossipSource = ""
            EndIf
            rumor = Core.InformantLead(npc.GetDisplayName(), rumor, false)
            ; Nothing is injected on the subject: the bare phrase used to read as the subject's own act.
            StorageUtil.SetStringValue(npc, "Intel_TripFact", Core.FormatInformantFact(subjectName, rumor, gossipSource, npc.GetDisplayName()))
            narration = Core.InformantNarration(npc.GetDisplayName(), Game.GetPlayer().GetDisplayName(), gossipSource, rumor)
        EndIf
        ActiveStoryType = "informant"
        Core.SetInformantTopic(npc, subjectName)
        DispatchToTarget(npc, Game.GetPlayer(), narration, "story")

    ElseIf storyType == "road_encounter"
        String destination = ExtractJsonField(response, "destination")
        PlaceRoadEncounter(npc, narration, destination)

    Else
        Core.DebugMsg("Story DM: unknown type '" + storyType + "'")
    EndIf
EndFunction

Function SpreadGossipOffScreen(Actor originalGossiper, Actor firstRecipient, String gossip)
    ; Only called after InjectGossip succeeds. Keep each actor's existing bio cache and
    ; the single primary memory. C++ checks proximity, relationships, loops and pacing.
    Actor currentGiver = firstRecipient
    Actor nextRecipient = IntelEngine_Speech.GossipPassed(originalGossiper, originalGossiper, firstRecipient, gossip)
    While nextRecipient != None
        If !Core.InjectGossip(currentGiver, nextRecipient, gossip, false)
            return
        EndIf
        AddRecentStoryEvent("npc_gossip: " + currentGiver.GetDisplayName() + " told " + nextRecipient.GetDisplayName() + ": " + gossip)
        Actor previous = currentGiver
        currentGiver = nextRecipient
        nextRecipient = IntelEngine_Speech.GossipPassed(originalGossiper, previous, currentGiver, gossip)
    EndWhile
EndFunction

; =============================================================================
; DISPATCH (unified -- handles both player-targeted and NPC-targeted)
; =============================================================================

String _dispatchRefusal = ""
; H43 (Absence.h): the two of a scene the scene-maker marked as being about the player's absence, until that scene
; has happened (NoteAbsenceScene, CompleteNPCSocialOutcome).
Actor _absenceA = None
Actor _absenceB = None

String Function LastDispatchRefusal()
    {Why the last DispatchToTarget did not go out: "agent" (a driver or ferryman, or held by a scene or a quest),
    "slots" (no free task slot), "door" (sent away at the player's door: the player's own answer), "nobody" (they
    knocked and nobody came to the door); "" when it went.}
    Return _dispatchRefusal
EndFunction

Int GrievanceRoute = 0
ObjectReference PublicRendezvous
Float PublicWaitUntil = 0.0
Bool GrievanceChallenge = false
Bool SeekingNews = false

Bool Function DispatchDirectorOrder(Actor npc, String narration, String objectiveConsent)
    If objectiveConsent == ""
        Return DispatchToTarget(npc, Game.GetPlayer(), narration, "story", "Director")
    EndIf
    Return TryTargetTrip(npc, Game.GetPlayer(), narration, "story", "Director", objectiveConsent)
EndFunction

Bool Function DispatchToTarget(Actor npc, Actor target, String narration, String slotTaskType, String taskOrigin = "Story engine")
    Return TryTargetTrip(npc, target, narration, slotTaskType, taskOrigin, "")
EndFunction

Bool Function TryTargetTrip(Actor npc, Actor target, String narration, String slotTaskType, String taskOrigin, String objectiveConsent)
    If StartTargetTrip(npc, target, narration, slotTaskType, taskOrigin, 0, false, false, objectiveConsent)
        Return true
    EndIf
    ; 4.3: nobody set off, and the player saw nothing of it. (Somebody at the door was there, whatever the answer.)
    If target == Game.GetPlayer() && _dispatchRefusal != "door" && _dispatchRefusal != "nobody"
        IntelEngine_Speech.MomentUnsent(npc, _dispatchRefusal != "slots")
    EndIf
    Return false
EndFunction

Bool Function StartTargetTrip(Actor npc, Actor target, String narration, String slotTaskType, String taskOrigin, Int personalRoute, Bool challenge, Bool inquiry = false, String objectiveConsent = "")
    Actor player = Game.GetPlayer()
    _dispatchRefusal = ""
    ; 4.3: what they will remember of setting out ("Intel_TripFact", left by whoever sends them) is written when they do:
    ; at the player's door, or on their way. A trip refused before that leaves nothing they could speak of.
    String tripFact = ""
    If npc != None
        tripFact = StorageUtil.GetStringValue(npc, "Intel_TripFact")
        StorageUtil.UnsetStringValue(npc, "Intel_TripFact")
    EndIf
    ; A manual order can move one objective target. All other callers retain the normal protections.
    Bool blocked = true
    If objectiveConsent == ""
        blocked = Core.IsUnsuitableTaskAgent(npc)
    ElseIf taskOrigin == "Director" && target == player && slotTaskType == "story" && (ActiveStoryType == "seek_player" || ActiveStoryType == "informant")
        blocked = !Core.SameDirectorObjective(npc, objectiveConsent)
    EndIf
    If blocked
        If npc != None
            Core.DebugMsg("Story: " + npc.GetDisplayName() + " is not sent anywhere (a driver or ferryman, or held by a scene or a quest)")
        EndIf
        _dispatchRefusal = "agent"
        return false
    EndIf
    ; 4.3: asked once more as they set out, before anybody knocks or a slot is taken: whoever was to look after a small
    ; child may have gone out since the story was chosen. (An order from the dashboard is the player's own: they go.)
    If target == player && !IsNPCToNPCType() && !IntelEngine_Speech.HomeMayLeave(npc, ActiveStoryType) && taskOrigin != "Director"
        Core.DebugMsg("Story: " + npc.GetDisplayName() + " does not set out: a small child at home, and nobody of the family is there now")
        _dispatchRefusal = "agent"
        If !npc.Is3DLoaded()
            _dispatchRefusal = "wait_here"
        EndIf
        ActiveStoryType = ""
        return false
    EndIf

    ; === Player home knocking prompt ===
    ; Guests already inside and members of this household are exempt. An invitation alone is not permission.
    Bool letIn = false
    Bool metOutside = false
    ObjectReference admittedDoor = None
    ObjectReference meetingPoint = None
    If personalRoute == 3
        meetingPoint = IntelEngine_Speech.PublicMeetingPoint(npc)
        If !meetingPoint
            ActiveStoryType = ""
            Return false
        EndIf
        personalRoute = 2
    EndIf
    If (personalRoute == 2 && player.IsInInterior()) || (inquiry && IntelEngine.IsPlayerInOwnHome())
        ActiveStoryType = ""
        Return false
    EndIf
    ; Reserve before the door prompt. A competing approach must never take our slot.
    Bool reservedVisit = target == player && !IsNPCToNPCType()
    String reserve = "reserve"
    If taskOrigin == "Director"
        reserve = "order"    ; (the player sends for them from the dashboard: the hour's rest after the last visitor is not for that)
    EndIf
    If reservedVisit && !IntelEngine_API.PartnerTrip(npc, reserve, ActiveStoryType)
        _dispatchRefusal = "approach"
        Core.DebugMsg("Story: " + npc.GetDisplayName() + " does not set out now: somebody else is on the way to the player, or has only just been there")
        ActiveStoryType = ""
        Return false
    EndIf
    If personalRoute != 2 && target == player && !IsNPCToNPCType() && IntelEngine.KnocksAtPlayersDoor(npc)
        ObjectReference exteriorDoor = IntelEngine.GetPlayerHomeExteriorDoor()
        If exteriorDoor != None
            ; 4.3: whoever knocks stands before the door, and the player who goes out on it finds them there. (They stayed where
            ; they were until the answer, however far away that was.) The player is indoors and does not see them come. No slot is
            ; theirs yet: the package they stand by with and the way back are this question's own (BackFromTheDoor).
            BackFromTheDoor(KnockGuest)
            If Core.OutOfPlayersSight(npc) && !npc.IsDead() && !npc.IsDisabled()
                KnockFrom = Core.PlaceMarkerOf(npc)
            EndIf
            If KnockFrom != None
                KnockGuest = npc
                KnockFrom.MoveTo(npc)
                PO3_SKSEFunctions.SetLinkedRef(npc, npc as ObjectReference, Core.IntelEngine_TravelTarget)
                ActorUtil.AddPackageOverride(npc, Core.SandboxNearPlayerPackage, Core.PRIORITY_TRAVEL, 1)
                Core.SetBesideDoor(npc, exteriorDoor, player as ObjectReference, true)
            EndIf
            ; The question stays up for a minute with the game running on behind it (4.2: no window pauses), and
            ; IsActive is only set further down: a second story started in that minute (its callers ask IsActive
            ; and ArrivalHandling) was overwritten by this one when the answer came, and its visitor was left in
            ; a slot. The latch every caller asks is held for the question, and let go as soon as it is answered.
            Bool heldForKnock = !ArrivalHandling
            If heldForKnock
                ArrivalHandling = true
            EndIf
            Cell askedAt = player.GetParentCell()
            Core.InjectFact(npc, tripFact)
            tripFact = ""
            String knockResult = AskAtTheDoor(npc, personalRoute == 1)
            If heldForKnock
                ArrivalHandling = false
            EndIf

            If knockResult == "Let them in"
                ; The choice does not pause Skyrim. Never move a visitor to a different house or off a new task.
                If askedAt == None || player.GetParentCell() != askedAt || npc.IsDead() || npc.IsDisabled() || Core.FindSlotByAgent(npc) >= 0
                    BackFromTheDoor(npc)
                    _dispatchRefusal = "nobody"
                    ActiveStoryType = ""
                    If reservedVisit
                        IntelEngine_API.PartnerTrip(npc, "release", ActiveStoryType)
                    EndIf
                    Return false
                EndIf
                admittedDoor = exteriorDoor
                letIn = true
                ; Fall through to normal dispatch below
            ElseIf knockResult == "CAME_OUT" && KnockGuest == npc && !npc.IsDead() && !npc.IsDisabled() && Core.FindSlotByAgent(npc) < 0 \
                && npc.GetWorldSpace() == player.GetWorldSpace() && npc.GetDistance(player) < 4000.0
                ; The player has come out to them: what they came for is had here, and they go over (the normal dispatch below).
                metOutside = true
                If personalRoute == 1
                    personalRoute = 2       ; (as whoever waited before a locked door: HeldAtPlayersDoor)
                EndIf
                Core.DebugMsg("Story: " + npc.GetDisplayName() + " knocked, and " + player.GetDisplayName() + " has come out to them")
            Else ; "Send them away" or "TIMED_OUT" (nobody came to the door)
                BackFromTheDoor(npc)
                If knockResult != "CAME_OUT"
                    TurnedFromTheDoor(npc, player, knockResult == "Send them away")
                EndIf
                ; H41: sent away is the player's answer; nobody coming to the door is nobody's (a story then keeps:
                ; Arcs.OnArcOffer).
                If knockResult == "Send them away"
                    _dispatchRefusal = "door"
                Else
                    _dispatchRefusal = "nobody"
                EndIf
                ActiveStoryType = ""
                If reservedVisit
                    IntelEngine_API.PartnerTrip(npc, "release", ActiveStoryType)
                EndIf
                return false
            EndIf
            ; The question at the door stays up for a minute: what the player agreed to about somebody's quest is asked for once more
            ; before a slot is taken, and with something else begun meanwhile they go back where they came from.
            If objectiveConsent != "" && !Core.SameDirectorObjective(npc, objectiveConsent)
                BackFromTheDoor(npc)
                _dispatchRefusal = "agent"
                If reservedVisit
                    IntelEngine_API.PartnerTrip(npc, "release", ActiveStoryType)
                EndIf
                ActiveStoryType = ""
                Return false
            EndIf
        EndIf
    EndIf

    If personalRoute == 1 && !letIn
        ActiveStoryType = ""
        If reservedVisit
            IntelEngine_API.PartnerTrip(npc, "release", ActiveStoryType)
        EndIf
        Return false
    EndIf
    Int slot = Core.ClaimFreeAgentSlot()
    If slot < 0
        Debug.Trace("[IntelEngine] StoryEngine: No free slots for dispatch")
        BackFromTheDoor(npc)
        _dispatchRefusal = "slots"
        ; For NPC targets, log event (facts already injected by caller)
        If target != player
            AddRecentStoryEvent(ActiveStoryType + ": " + BuildInteractionSummary(npc, narration, target))
        EndIf
        ; Reset state set by caller before DispatchToTarget was called
        ActiveStoryType = ""
        If reservedVisit
            IntelEngine_API.PartnerTrip(npc, "release", ActiveStoryType)
        EndIf
        return false
    EndIf

    ; Determine slot target name
    String targetName = target.GetDisplayName()
    If target != player
        ActiveSecondNPC = target
    EndIf

    Core.AllocateSlot(slot, npc, slotTaskType, targetName, 1, taskOrigin, narration)
    If KnockGuest == npc
        KnockGuest = None       ; (the visit is on: its slot has them now, and takes the wait at the door off them)
        KnockFrom = None
    EndIf
    If reservedVisit
        IntelEngine_API.PartnerTrip(npc, "travel", ActiveStoryType)
    EndIf
    Core.InjectFact(npc, tripFact)

    ActiveStoryNPC = npc
    DispatchGeneration += 1
    PublicRendezvous = meetingPoint
    If meetingPoint
        PublicWaitUntil = Utility.GetCurrentGameTime() + 0.125
    EndIf
    GrievanceRoute = personalRoute
    GrievanceChallenge = personalRoute > 0 && challenge
    SeekingNews = inquiry
    Int claimedGeneration = DispatchGeneration
    ; Asked at the door once: the house is open to them for this visit (HeldAtPlayersDoor).
    DoorNPC = None
    DoorRoom = None
    DoorPhase = 0
    DoorAsking = false
    If letIn
        DoorNPC = npc
        DoorPhase = 3
        DoorRoom = player.GetParentCell()
        If !WaitsOutside(npc, DoorRoom, false)
            npc.MoveTo(admittedDoor, 0.0, 0.0, 0.0, false)
            If IntelEngine_Speech.HomeAlong() > 0
                SendModEvent("IntelEngine_FamilySetDown")
            EndIf
            WatchDoorEntry(npc)
        EndIf
    EndIf
    ArrivalHandling = false
    NearPlayerSince = -1.0
    LastStretchSince = -1.0
    LastPollRealTime = -1.0
    LastStretchRetry = 0
    RoadSetOff = 0.0
    LastStretchAllow = 75.0
    WordAheadAt = -1.0
    WordAheadNPC = None
    StandingBy = None
    StorageUtil.UnsetFloatValue(npc, "Intel_WordAheadAt")
    StorageUtil.UnsetStringValue(npc, "Intel_WordAsked")
    StorageUtil.UnsetIntValue(npc, "Intel_VisitStands")
    StorageUtil.UnsetFloatValue(npc, "Intel_VisitStoodTalking")
    ActiveNarration = narration
    IsActive = true
    Core.DebugMsg("[diag:story-active] " + npc.GetDisplayName() + " at=" + Utility.GetCurrentRealTime())
    IntelEngine.MarkSystemPending("storyDM", Utility.GetCurrentGameTime())
    StorageUtil.SetIntValue(npc, "Intel_IsStoryDispatch", 1)
    StorageUtil.SetStringValue(npc, "Intel_StoryNarration", narration)
    ; Not of the player's company as they set out: should they join it on the way, they keep what they came for to themselves
    ; (JoinedOnTheWay). Not one the player sent for from the dashboard.
    If target == Game.GetPlayer() && taskOrigin != "Director" && !IntelEngine.StoryPartyHeld(npc)
        StorageUtil.SetIntValue(npc, "Intel_SetOutApart", 1)
    Else
        StorageUtil.UnsetIntValue(npc, "Intel_SetOutApart")
    EndIf

    StorageUtil.UnsetFloatValue(npc, "Intel_WalkStartDist")
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkPlayerX")
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkPlayerY")
    ; How far off the player is as they set out (PlayerWentFarther measures from here).
    If target == Game.GetPlayer()
        StorageUtil.SetIntValue(npc, "Intel_WalkStartReach", IntelEngine.ArcReachOf(npc))
    Else
        StorageUtil.UnsetIntValue(npc, "Intel_WalkStartReach")
    EndIf
    ActiveStoryHurries = target == Game.GetPlayer() && IntelEngine.ArcHurries(StorageUtil.GetIntValue(npc, "Intel_ArcOffer", 0), npc)
    If DoorPhase != 4       ; (whoever waits outside a locked door has no way to go until the player comes out)
        ReapplyTravelPackage(npc, true)
    EndIf
    If !IsActive || ActiveStoryNPC != npc || DispatchGeneration != claimedGeneration
        ; Already allocated: do not let callers roll back a replacement's payload/quest.
        return true
    EndIf

    Core.InitializeStuckTrackingForSlot(slot, npc)
    Core.InitOffScreenTracking(slot, npc, target as ObjectReference)

    ; Cap off-screen estimate for player-targeted stories to prevent stranding.
    ; NPC may physically walk to the area faster than the distance estimate, then get
    ; stuck in a different cell when the player moves. 15 game minutes max keeps it snappy.
    ; H36: somebody who comes with something to say walks the road, however long it is: no quarter of an hour after
    ; which they stand behind the player. (RoadLook, in the arrival's off-screen branch.) Only when where they come
    ; from is known; otherwise, and for every other kind of moment, as before.
    RoadSetOff = 0.0
    LastStretchAllow = 75.0
    If target == player && ComesByTheRoad(ActiveStoryType)
        Float setOff = Utility.GetCurrentGameTime()
        Float road = IntelEngine_Speech.RoadSecondsLeft(npc, setOff, ActiveStoryHurries)
        If metOutside
            RoadSetOff = 0.0001     ; (they have come all the way, and stand here)
        ElseIf road >= 0.0
            RoadSetOff = setOff
            Core.DebugMsg(npc.GetDisplayName() + " walks the road to the player: " + road + " s of it before they come into sight")
        EndIf
        ; A search inside town still has a history when no road time is known.
        ; Keep off-screen arrival timing independent of the journey record.
        If road >= 0.0 || (ActiveStoryType == "seek_player" && !meetingPoint)
            IntelEngine_Speech.RememberJourney(npc, ActiveStoryType, 0)
        EndIf
    EndIf
    If meetingPoint && StillOwns(npc, claimedGeneration, ActiveStoryType)
        If RoadSetOff <= 0.0
            RoadSetOff = Utility.GetCurrentGameTime()
            IntelEngine_Speech.RememberJourney(npc, ActiveStoryType, 0)
        EndIf
        IntelEngine_Speech.RememberJourney(npc, ActiveStoryType, 3)
    EndIf
    If target == player && RoadSetOff <= 0.0
        Float MAX_STORY_OFFSCREEN_HOURS = 0.25
        Float maxWait = MAX_STORY_OFFSCREEN_HOURS / 24.0
        Float now = Utility.GetCurrentGameTime()
        Float estimate = StorageUtil.GetFloatValue(npc, "Intel_OffscreenArrival", 0.0)
        If estimate > 0.0 && (estimate - now) > maxWait
            Float capped = now + maxWait
            IntelEngine.InitOffScreenTravel(slot, capped, npc)
            StorageUtil.SetFloatValue(npc, "Intel_OffscreenArrival", capped)
            Core.DebugMsg(npc.GetDisplayName() + " story off-screen capped to " + MAX_STORY_OFFSCREEN_HOURS + "H (was " + ((estimate - now) * 24.0) + "H)")
        EndIf
    EndIf

    ; Fast-path proximity arrival. The C++ monitor ticks every 150ms and
    ; fires OnProximityArrived the instant the NPC enters range of the
    ; story target (player or second NPC). Eliminates the face-bumping
    ; that the 3s MONITOR_INTERVAL otherwise creates.
    IntelEngine.ArmProximityArrival(slot, npc as ObjectReference, target as ObjectReference, Self, "IntelEngine_StoryEngine", "OnProximityArrived")

    Core.RequestTick(MONITOR_INTERVAL)
    return true
EndFunction

; Callback invoked by the C++ ProximityMonitor when a dispatched story NPC
; enters arrival range of its target. Routes through CheckStoryNPCArrival
; so all abort checks (danger zone, blocked location, player-in-combat,
; player-home restrictions) run identically to the 3s poll's path.
Function OnProximityArrived(String slotStr)
    If !IsActive
        Return
    EndIf
    ; ActiveStoryNPC gates the arrival handler; don't attempt if cleaned up.
    If ActiveStoryNPC == None
        Return
    EndIf
    CheckStoryNPCArrival()
EndFunction

; =============================================================================
; NPC-TO-NPC INTERACTION
; =============================================================================

Bool Function SocialPlayerBusy(Actor first, Actor second)
    {Check only when a social scene is attempted. A dialogue target can linger for minutes after a conversation.}
    Bool here = first && first.Is3DLoaded()
    Bool there = second && second.Is3DLoaded()
    If !here && !there
        Return false
    EndIf
    ; Includes the dialogue menu, a pending line, live speech and the short pause for a reply.
    If (here && Core.IsHeldByTalk(first)) || (there && Core.IsHeldByTalk(second))
        Return true
    EndIf
    ; FloorBusy(None) checks active chat and voice input when supported. IsRecordingInput stays true
    ; during idle Open Mic. Older hosts still signal submitted text, transcribed speech and queued replies.
    ; Limit that uncertainty to the player's earshot. Keep explicit dashboard requests usable.
    Float since = IntelEngine.GetSecondsSincePlayerSpoke()
    If (since >= 0.0 && since < Core.TALK_HOLD_SECONDS) || UI.IsMenuOpen("BarterMenu") || (UI.IsMenuOpen("MagelightFocus") && !IntelEngine.IsDashboardOpen()) || IntelEngine_Speech.FloorBusy(None)
        Return SocialInEarshot(first, second)
    EndIf
    Return false
EndFunction

Bool Function SocialInEarshot(Actor a, Actor b)
    Actor player = Game.GetPlayer()
    Return (InNarrationRange(a) && ShareSocialSpace(a, player)) || (InNarrationRange(b) && ShareSocialSpace(b, player))
EndFunction

Bool Function SocialUnavailable(Actor who)
    If !who || who.IsDead() || who.IsDisabled()
        Return true
    EndIf
    Return who.Is3DLoaded() && (who.IsInCombat() || who.GetSleepState() != 0 || who.GetCurrentScene() != None || Core.InAPrivateScene(who))
EndFunction

Bool Function CanSimulateSocial(Actor a, Actor b)
    {A failed visible scene is never proof that the two spoke. Unloaded pairs keep the native location and schedule decision.}
    If !a || !b || a == b || SocialUnavailable(a) || SocialUnavailable(b)
        Return false
    EndIf
    If !a.Is3DLoaded() && !b.Is3DLoaded()
        Return true
    EndIf
    ; A loaded actor gives us a position to check. Include the listener, even beyond an exterior cell seam.
    Return SocialPairNear(a, b, SOCIAL_HOLD_PAIR_DISTANCE) && !SocialInEarshot(a, b) && !SocialPlayerBusy(a, b)
EndFunction

Bool Function SceneBesidePlayer()
    {4.3: a talk of the game goes on beside the player, or another mod's scene with them: no two people start to talk into it. (Only the first was asked, so a pair in the same room spoke into a private moment.)}
    Return IntelEngine_Speech.ScriptedDialogueBusy() || IntelEngine_Speech.SceneWithPlayerNow()
EndFunction

Bool Function PerformVisibleInteraction(Actor npc1, Actor npc2, String eventText, String eventType = "npc_interaction", String gossip = "", Actor teller = None, Actor listener = None, String asked = "")
    {A blocked pair retains its existing retry opportunity. Never wait again on a live hold.
    gossip, teller, listener: the news in it and whose it is (npc1 may be the listener who walked over).
    asked: what npc1 asks about in passing (OnTalkInPassing).}
    If SceneBesidePlayer() || SocialPlayerBusy(npc1, npc2)
        Return false
    EndIf
    If StorageUtil.GetFormValue(npc1, "Intel_SocHoldOther") == None
        Utility.Wait(0.5)
    EndIf

    String summary = BuildInteractionSummary(npc1, eventText, npc2)
    If SceneBesidePlayer() || SocialPlayerBusy(npc1, npc2)
        Return false
    EndIf
    ; The wait above yields. Do not address somebody who crossed a door, fell asleep or entered combat during it.
    If !npc1.Is3DLoaded() || !npc2.Is3DLoaded() || SocialUnavailable(npc1) || SocialUnavailable(npc2) || Game.GetPlayer().IsInCombat()
        Return false
    EndIf
    If !SocialPairNear(npc1, npc2, SOCIAL_HOLD_PAIR_DISTANCE) || !ShareSocialSpace(npc1, Game.GetPlayer()) || !InNarrationRange(npc1)
        Return false
    EndIf
    ; A save made during the wait goes on here, before recovery. And the news may have been taken back, or have reached the
    ; listener, during it: asked last, so that what is spoken is what both remember. The caller's hold then lets the pair go.
    If !IntelEngine.StoryLoadRecovered() || (gossip != "" && IntelEngine_Speech.GossipRepeat(teller, listener, gossip)) \
        || (asked != "" && IntelEngine_Speech.PassingWords(npc1) != asked)
        Return false
    EndIf
    npc1.SetLookAt(npc2)
    npc2.SetLookAt(npc1)
    Core.SendTaskNarration(npc1, summary, npc2)

    ; (Not a step of something one of them has in hand: see RecordNPCSocial.)
    If eventType != "npc_interaction" || !IntelEngine_Speech.AimWhispered(npc1, npc2)
        AddRecentStoryEvent(eventType + ": " + summary)
    EndIf
    Debug.Trace("[IntelEngine] StoryEngine: Visible " + eventType + " performed")
    Return true
EndFunction

; =============================================================================
; ROAD ENCOUNTER (NPC travels to real destination, approaches player if nearby)
; =============================================================================

Function PlaceRoadEncounter(Actor npc, String narration, String destination)
    Actor player = Game.GetPlayer()
    Cell playerCell = player.GetParentCell()

    ; Only in exteriors
    If playerCell != None && playerCell.IsInterior()
        Debug.Trace("[IntelEngine] StoryEngine: Skipping road encounter -- player is indoors")
        IntelEngine_Speech.MomentUnsent(npc)
        return
    EndIf

    ; Place NPC AHEAD of player (negative distance = forward direction), but never where the player sees them appear: behind
    ; a rise or a house, or as far to the side as the view is wide (Core.SetDownBehind); farther off is tried, and the last
    ; resort is behind the player. 4.3: the spot is looked at before anybody is moved. With none of them out of sight nobody is
    ; met on the road, now: nobody is moved, told anything or remembers it. (They were put there all the same, in plain view.)
    Bool hidden = false
    If !Core.PlayerCanSee(npc)
        Float placeDist = Utility.RandomFloat(3000.0, 5000.0)
        hidden = Core.SetDownBehind(npc, player, -placeDist) || Core.SetDownBehind(npc, player, -placeDist - 1500.0) || Core.SetDownBehind(npc, player, 4000.0)
    EndIf
    If !hidden
        Debug.Trace("[IntelEngine] StoryEngine: no road encounter with " + npc.GetDisplayName() + " now: the player would see them appear")
        IntelEngine_Speech.MomentUnsent(npc)
        Return
    EndIf

    ; Give NPC conversational context (what they are about: only now that they really are on the road)
    Core.InjectFact(npc, narration)
    Core.SendPersistentMemory(npc, npc, npc.GetDisplayName() + " " + narration)

    ; Try to resolve a real destination for travel
    ObjectReference destMarker = None
    If destination != ""
        destMarker = Core.TravelStandIn(npc, IntelEngine.ResolveAnyDestination(npc, destination))   ; never linked to a reference its cell frees
    EndIf

    ; Anything of ours still on them goes first; the walk goes on top of what other mods have on them
    Core.RemoveIntelPackages(npc, false)

    If destMarker != None
        ; Real travel: set up walk package to destination
        StorageUtil.SetFormValue(npc, "Intel_FakeEncounterDest", destMarker)
        PO3_SKSEFunctions.SetLinkedRef(npc, destMarker, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(npc, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
        Utility.Wait(0.1)
        npc.EvaluatePackage()
        Core.DebugMsg("Story: road encounter " + npc.GetDisplayName() + " traveling to " + destination)
    Else
        ; Fallback: sandbox at placement (old behavior)
        npc.EvaluatePackage()
        Core.DebugMsg("Story: road encounter " + npc.GetDisplayName() + " (no destination resolved)")
    EndIf

    ; Store narration for proximity interaction
    StorageUtil.SetStringValue(npc, "Intel_FakeEncounterNarration", narration)

    ; Track for proximity monitoring + return safety net
    StorageUtil.SetFloatValue(npc, "Intel_FakeEncounterTime", Utility.GetCurrentGameTime())
    Int npcFormId = npc.GetFormID()
    If StorageUtil.IntListFind(player, "Intel_FakeEncounterNPCs", npcFormId) < 0
        StorageUtil.IntListAdd(player, "Intel_FakeEncounterNPCs", npcFormId)
    EndIf

    AddRecentStoryEvent("road_encounter: " + npc.GetDisplayName() + " -- " + narration)

    ; Ensure real-time monitoring is running for proximity checks
    Core.RequestTick(MONITOR_INTERVAL)
EndFunction

Function CheckRoadEncounterProximity()
    {Checks all active road encounter NPCs for proximity to the player.
    Called every MONITOR_INTERVAL from OnUpdate regardless of IsActive state.}
    Actor player = Game.GetPlayer()
    Int count = StorageUtil.IntListCount(player, "Intel_FakeEncounterNPCs")
    If count == 0
        return
    EndIf

    Int i = count - 1
    While i >= 0
        Int formId = StorageUtil.IntListGet(player, "Intel_FakeEncounterNPCs", i)
        Actor npc = Game.GetFormEx(formId) as Actor

        If npc == None || npc.IsDead() || npc.IsDisabled()
            ; Stale entry -- remove
            StorageUtil.IntListRemoveAt(player, "Intel_FakeEncounterNPCs", i)
            i -= 1
        ElseIf Core.FindSlotByAgent(npc) >= 0 || IntelEngine.StoryPartyHeld(npc)
            ; Given a new task, or recruited by the player: the encounter is over for them. Resuming would put a
            ; priority-100 walk override on a follower, and a day later the stranded-encounter pass would strip
            ; their packages and teleport them to their editor location.
            ForgetLingerActor(npc)
            i -= 1
        Else
            ; Check if NPC has reached destination
            ObjectReference destMarker = StorageUtil.GetFormValue(npc, "Intel_FakeEncounterDest") as ObjectReference
            If destMarker != None && npc.Is3DLoaded() && destMarker.Is3DLoaded()
                If npc.GetDistance(destMarker) <= Core.ARRIVAL_DISTANCE
                    CleanupRoadEncounterTravel(npc)
                EndIf
            ElseIf destMarker != None && npc.GetParentCell() != None && npc.GetParentCell() == destMarker.GetParentCell()
                ; Away from the player there is no distance to measure, and the player rarely walks along:
                ; the arrival was never noticed, and the NPC stood at the destination with the walk override
                ; until the one-day safety net teleported them home. Being in the destination's cell counts.
                CleanupRoadEncounterTravel(npc)
            EndIf

            ; Check proximity to player (only if not already interacted)
            Int encounterPhase = StorageUtil.GetIntValue(npc, "Intel_FakeEncounterInteracted")
            If encounterPhase == 0
                If npc.Is3DLoaded() && player.Is3DLoaded()
                    Float dist = npc.GetDistance(player)
                    If dist <= ENCOUNTER_PROXIMITY && dist > 0.0
                        TriggerRoadEncounterGreeting(npc)
                    EndIf
                EndIf
            ElseIf encounterPhase == 1
                ; Lingering -- resume travel when player walks away or max linger exceeded
                Float dist = npc.GetDistance(player)
                Float greetTime = StorageUtil.GetFloatValue(npc, "Intel_FakeEncounterGreetTime", 0.0)
                Float elapsed = AccumulateLingerElapsed(npc, "Intel_FakeEncounterGreetTime", "Intel_FakeEncounterElapsed")
                Bool shouldResume = (dist > ENCOUNTER_RESUME_DISTANCE) || (greetTime > 0.0 && elapsed > LINGER_TIMEOUT_SECONDS) || !npc.Is3DLoaded()
                If shouldResume
                    ; Restore destination travel (or just remove sandbox if no destination)
                    ActorUtil.RemovePackageOverride(npc, Core.SandboxNearPlayerPackage)
                    destMarker = StorageUtil.GetFormValue(npc, "Intel_FakeEncounterDest") as ObjectReference
                    If destMarker != None
                        PO3_SKSEFunctions.SetLinkedRef(npc, destMarker, Core.IntelEngine_TravelTarget)
                        ActorUtil.AddPackageOverride(npc, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
                    Else
                        PO3_SKSEFunctions.SetLinkedRef(npc, None, Core.IntelEngine_TravelTarget)
                    EndIf
                    npc.EvaluatePackage()
                    StorageUtil.SetIntValue(npc, "Intel_FakeEncounterInteracted", 2)
                    StorageUtil.UnsetFloatValue(npc, "Intel_FakeEncounterGreetTime")
                    StorageUtil.UnsetFloatValue(npc, "Intel_FakeEncounterElapsed")
                    Core.DebugMsg("Story [encounter]: " + npc.GetDisplayName() + " resuming travel")
                EndIf
            ; Phase 2: traveling to destination (post-linger) -- no action needed, just skip
            EndIf
            i -= 1
        EndIf
    EndWhile
EndFunction

; =============================================================================
; STORY ARRIVAL LINGER
; After a story NPC arrives and talks, they sandbox near the player until
; the player walks away (>1500u) or 3 min unpaused time elapses.
; SkyrimNet follow packages do not override the sandbox while the linger is active.
; =============================================================================

Bool Function HasLingerNPCs()
    Actor player = Game.GetPlayer()
    return StorageUtil.FormListCount(player, "Intel_StoryLingerActors") > 0 || \
           StorageUtil.IntListCount(player, "Intel_FakeEncounterNPCs") > 0
EndFunction

Float Function AccumulateLingerElapsed(Actor npc, String stampKey, String elapsedKey)
    If !IntelEngine.StoryLoadRecovered()
        Core.DebugMsg("[diag:load-recovery] linger timer check " + npc.GetDisplayName())
    EndIf
    Float now = Utility.GetCurrentRealTime()
    Float delta = now - StorageUtil.GetFloatValue(npc, stampKey, 0.0)
    If delta < 0.0
        delta = 0.0
    ElseIf delta > 6.0
        delta = 6.0
    EndIf
    ; ponytail: pause gaps count at most 6 s per check.
    StorageUtil.SetFloatValue(npc, stampKey, now)
    Float elapsed = StorageUtil.GetFloatValue(npc, elapsedKey, 0.0) + delta
    StorageUtil.SetFloatValue(npc, elapsedKey, elapsed)
    Float lastDiag = StorageUtil.GetFloatValue(npc, "Intel_LingerDiagAt", -10.0)
    If now < lastDiag || now - lastDiag >= 10.0
        Core.DebugMsg("[diag:linger] " + npc.GetDisplayName() + " delta=" + delta + " elapsed=" + elapsed + " " + IntelEngine.DescribeDistance(npc, Game.GetPlayer()))
        StorageUtil.SetFloatValue(npc, "Intel_LingerDiagAt", now)
    EndIf
    return elapsed
EndFunction

Function StartStoryLinger(Actor npc)
    Actor player = Game.GetPlayer()
    If StorageUtil.FormListFind(player, "Intel_StoryLingerActors", npc as Form) < 0
        StorageUtil.FormListAdd(player, "Intel_StoryLingerActors", npc as Form)
    EndIf
    StorageUtil.SetFloatValue(npc, "Intel_StoryLingerElapsed", 0.0)
    StorageUtil.SetFloatValue(npc, "Intel_StoryLingerStart", Utility.GetCurrentRealTime())
    StorageUtil.SetFloatValue(npc, "Intel_StoryLingerGameStart", Utility.GetCurrentGameTime())
EndFunction

Function ForgetEncounterKeys(Actor npc)
    StorageUtil.UnsetFormValue(npc, "Intel_FakeEncounterDest")
    StorageUtil.UnsetStringValue(npc, "Intel_FakeEncounterNarration")
    StorageUtil.UnsetIntValue(npc, "Intel_FakeEncounterInteracted")
    StorageUtil.UnsetFloatValue(npc, "Intel_FakeEncounterGreetTime")
    StorageUtil.UnsetFloatValue(npc, "Intel_FakeEncounterTime")
EndFunction

Function ForgetLingerActor(Actor npc)
    {The NPC is taking up something else (a new task, or the player recruited them): drop them from the linger
    and road-encounter bookkeeping without sending them anywhere. Only our own leftover overrides go; whoever
    took them over supplies the next package.}
    If npc == None
        return
    EndIf
    Actor player = Game.GetPlayer()
    Bool hasTask = Core.FindSlotByAgent(npc) >= 0
    Int at = StorageUtil.FormListFind(player, "Intel_StoryLingerActors", npc as Form)
    If at >= 0
        If StorageUtil.GetStringValue(npc, "Intel_SocHoldNarr", "") != ""
            TickSocialHold(npc, true)           ; a held NPC-to-NPC scene is applied as facts, as on a timeout
        EndIf
        ; By value: TickSocialHold calls out, and the list may have changed under the index found above.
        StorageUtil.FormListRemove(player, "Intel_StoryLingerActors", npc as Form, true)
        StorageUtil.UnsetIntValue(npc, "Intel_SocSceneHold")
        StorageUtil.UnsetFloatValue(npc, "Intel_StoryLingerStart")
        StorageUtil.UnsetFloatValue(npc, "Intel_StoryLingerElapsed")
        StorageUtil.UnsetFloatValue(npc, "Intel_StoryLingerGameStart")
        StorageUtil.UnsetFloatValue(npc, "Intel_StoryLingerLastPoll")
        StorageUtil.UnsetFloatValue(npc, "Intel_StoryLingerTalkedAt")
        StorageUtil.UnsetIntValue(npc, "Intel_MeetingLingerApproaching")
        StorageUtil.UnsetStringValue(npc, "Intel_RescueNarration")
        ActorUtil.RemovePackageOverride(npc, Core.SandboxNearPlayerPackage)
        If StorageUtil.GetIntValue(npc, "Intel_VisitStands") == 1 && !hasTask
            ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Walk)   ; they stood where they arrived (StandAt)
            PO3_SKSEFunctions.SetLinkedRef(npc, None, Core.IntelEngine_TravelTarget)
        EndIf
        StorageUtil.UnsetIntValue(npc, "Intel_VisitStands")
        StorageUtil.UnsetFloatValue(npc, "Intel_VisitStoodTalking")
        RestoreCombatValues(npc)
        npc.ClearLookAt()
        Core.DebugMsg("Story linger dropped for " + npc.GetDisplayName() + " (taken over)")
    EndIf
    Int enc = StorageUtil.IntListFind(player, "Intel_FakeEncounterNPCs", npc.GetFormID())
    If enc >= 0
        StorageUtil.IntListRemoveAt(player, "Intel_FakeEncounterNPCs", enc)
        ActorUtil.RemovePackageOverride(npc, Core.SandboxNearPlayerPackage)
        If !hasTask
            ; No task of ours behind them: the encounter's walk override and its target are leftovers.
            ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Walk)
            PO3_SKSEFunctions.SetLinkedRef(npc, None, Core.IntelEngine_TravelTarget)
        EndIf
        ForgetEncounterKeys(npc)
        Core.DebugMsg("Road encounter dropped for " + npc.GetDisplayName() + " (taken over)")
    EndIf
    If (at >= 0 || enc >= 0) && !hasTask
        npc.EvaluatePackage()
    EndIf
EndFunction

Bool Function HoldsActor(Actor npc)
    {Does the story engine account for this NPC running one of IntelEngine's packages? Used by Core's sweep of
    stale overrides: everyone listed here is left alone.}
    If npc == None
        return false
    EndIf
    If npc == ActiveStoryNPC || npc == ActiveSecondNPC || npc == NPCSocialTraveler || npc == NPCSocialTarget
        return true
    EndIf
    If npc == QuestGuideNPC || npc == QuestVictimNPC || npc == QuestBossNPC || IntelEngine_Pair.Holds(npc)
        return true
    EndIf
    If FactionAmbushActors && FactionAmbushActors.Find(npc) >= 0
        return true
    EndIf
    Actor player = Game.GetPlayer()
    If StorageUtil.FormListFind(player, "Intel_StoryLingerActors", npc as Form) >= 0
        return true
    EndIf
    If StorageUtil.IntListFind(player, "Intel_FakeEncounterNPCs", npc.GetFormID()) >= 0
        return true
    EndIf
    If StorageUtil.FormListFind(player, "Intel_QuestSpawnedNPCs", npc as Form) >= 0
        return true
    EndIf
    return false
EndFunction

Function FinishArrivalWithLinger(Actor arrivedNPC, ObjectReference lingerTarget)
    {Shared arrival pattern: clear slot, cleanup dispatch, sandbox near target, start linger tracking.
     Caller MUST save arrivedNPC from ActiveStoryNPC BEFORE calling (CleanupStoryDispatch clears it).}
    If arrivedNPC == None
        return
    EndIf
    Int slot = Core.FindSlotByAgent(arrivedNPC)
    If slot < 0 || Core.SlotTaskTypes[slot] != "story"
        ; The slot is gone or belongs to a different task by now. Returning here without cleaning up left
        ; ArrivalHandling set, which made every later arrival check return early until the 6-hour watchdog.
        If ActiveStoryNPC == arrivedNPC
            CleanupStoryDispatch()
        EndIf
        return
    EndIf
    StorageUtil.SetStringValue(arrivedNPC, "Intel_Result", "arrived")
    Core.ClearSlot(slot)
    ; Not when another NPC's story is the active one by now: this cleanup would wipe that story's state.
    If ActiveStoryNPC == arrivedNPC || ActiveStoryNPC == None
        CleanupStoryDispatch()
    EndIf

    ; For player-targeted stories: sandbox at NPC's current position (linked ref = self).
    ; NOT the player -- linking to the player makes the NPC follow indefinitely
    ; because the sandbox center moves with the player.
    ; For NPC-to-NPC: sandbox near the other NPC (stationary target is fine).
    ObjectReference sandboxRef = arrivedNPC as ObjectReference
    If lingerTarget != None && lingerTarget != Game.GetPlayer() as ObjectReference
        sandboxRef = lingerTarget
    EndIf
    ; Someone who came to speak with the player stands where they arrived for as long as the talk lasts (StandAt);
    ; CheckStoryLingerCleanup lets them idle about once it is over. (Ranking the sandbox below SkyrimNet's talk
    ; package, 30, was tried the same day: that package took a visitor from 242 units to 333 in mid-sentence.)
    Bool stands = sandboxRef == arrivedNPC as ObjectReference && StandAt(arrivedNPC)
    If stands
        StorageUtil.SetIntValue(arrivedNPC, "Intel_VisitStands", 1)
    Else
        StorageUtil.UnsetIntValue(arrivedNPC, "Intel_VisitStands")
        PO3_SKSEFunctions.SetLinkedRef(arrivedNPC, sandboxRef, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(arrivedNPC, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
        arrivedNPC.EvaluatePackage()
    EndIf
    ; Ensure building access: if NPC is inside an interior, unlock door + remove trespass
    Core.EnsureBuildingAccess(arrivedNPC)
    StartStoryLinger(arrivedNPC)
    ; OnUpdate registers FIRST (Travel pattern) — will detect HasLingerNPCs() on next tick.
    ; Also OnUpdateGameTime re-kicks real-time monitoring as safety net.
    Core.RequestTick(MONITOR_INTERVAL)
EndFunction

Function CheckStoryLingerCleanup()
    {Remove sandbox from story NPCs when player walks away or timeout.
    Uses Core.ShouldReleaseLinger — single source of truth for release decision.
    Stores Actor refs directly via FormList — no FormID round-trip.}
    Actor player = Game.GetPlayer()
    Int count = StorageUtil.FormListCount(player, "Intel_StoryLingerActors")
    If count == 0
        return
    EndIf

    Int i = count - 1
    While i >= 0
        Actor npc = StorageUtil.FormListGet(player, "Intel_StoryLingerActors", i) as Actor

        If npc == None || npc.IsDead() || npc.IsDisabled()
            ; For rescued NPCs, death fact injection is handled by CheckRescuedNPCDeaths
            ; via Intel_RecentlyRescuedNPCs — rescue metadata preserved for that purpose.
            If npc != None
                StorageUtil.UnsetStringValue(npc, "Intel_RescueNarration")
            EndIf
            StorageUtil.FormListRemoveAt(player, "Intel_StoryLingerActors", i)
        Else
            ; Approach phase — swap TravelPackage_Walk for SandboxNearPlayerPackage
            ; once close. Matches the Travel/Meeting linger pattern (same flag name).
            If StorageUtil.GetIntValue(npc, "Intel_MeetingLingerApproaching") == 1
                Bool closeEnough = false
                If npc.Is3DLoaded() && player.Is3DLoaded()
                    closeEnough = npc.GetDistance(player) <= Core.LINGER_APPROACH_DISTANCE
                ElseIf npc.GetParentCell() == player.GetParentCell()
                    closeEnough = true
                EndIf
                If closeEnough
                    ; Add sandbox BEFORE removing travel — no gap for default AI to kick in
                    ActorUtil.AddPackageOverride(npc, Core.SandboxNearPlayerPackage, Core.PRIORITY_TRAVEL, 1)
                    ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Walk)
                    Utility.Wait(0.1)
                    npc.EvaluatePackage()
                    StorageUtil.UnsetIntValue(npc, "Intel_MeetingLingerApproaching")
                    Core.DebugMsg("Story [quest/rescue]: " + npc.GetDisplayName() + " reached player, sandboxing")
                EndIf
            EndIf

            ; A line that was asked of a visitor and never came: asked for again, when nobody else is speaking.
            ; SkyrimNet gives one speaker the floor at a time and drops a line that has not had it within fifteen
            ; seconds, without a word to anyone ("intent expired after 15.0s", seen 2026-12-03: Idolaf walked up while
            ; Adrianne was telling the guard something, stood in front of the player and never spoke). Three times at
            ; most; a line that is being written or said is left alone.
            String owedWords = StorageUtil.GetStringValue(npc, "Intel_WordAsked", "")
            If owedWords != "" && StorageUtil.GetStringValue(npc, "Intel_ArrivalPurpose", "") != "" && IntelEngine.StoryPartyHeld(npc)
                ; Of the player's company by now: a matter of their own that was never heard is not brought up again (JoinedOnTheWay).
                StorageUtil.UnsetStringValue(npc, "Intel_WordAsked")
                owedWords = ""
            EndIf
            If owedWords != ""
                Float owed = IntelEngine_Speech.LineOwedSeconds(npc)
                If owed < 0.0
                    StorageUtil.UnsetStringValue(npc, "Intel_WordAsked")   ; heard (or nothing can be known)
                ElseIf owed > 22.0 && !IntelEngine_Speech.ScriptedDialogueBusy() && npc.Is3DLoaded() && npc.GetDistance(player) <= 600.0 && !IntelEngine.IsNPCSpeechPending(npc) && !IntelEngine_Speech.FloorBusy(npc) && !IntelEngine.ArcTalkWithAnother(npc)
                    Int tries = StorageUtil.GetIntValue(npc, "Intel_WordAskedTries", 0) + 1
                    If tries > 3
                        StorageUtil.UnsetStringValue(npc, "Intel_WordAsked")
                    Else
                        StorageUtil.SetIntValue(npc, "Intel_WordAskedTries", tries)
                        npc.SetLookAt(player)
                        GiveLine(npc, owedWords, StorageUtil.GetIntValue(npc, "Intel_WordAskedApart", 0) == 1)
                        IntelEngine_Speech.NoteLineAsked(npc)
                        Core.DebugMsg("Story: " + npc.GetDisplayName() + " has not said what they came to say (" + (owed as Int) + " s, the line was dropped): asked again (" + tries + ")")
                    EndIf
                EndIf
            EndIf

            ; Deferred rescue narration: fire when victim reaches the player
            String pendingNarration = StorageUtil.GetStringValue(npc, "Intel_RescueNarration", "")
            If pendingNarration != "" && !IntelEngine_Speech.ScriptedDialogueBusy()
                Float dist = IntelEngine.GetDistance3D(npc, player)
                If dist < 400.0
                    npc.SetLookAt(player)
                    Core.SendTaskNarration(npc, pendingNarration, player)
                    StorageUtil.UnsetStringValue(npc, "Intel_RescueNarration")
                    Core.DebugMsg("Story [quest/rescue]: " + npc.GetDisplayName() + " reached player, narrating")
                EndIf
            EndIf

            ; Held NPC-to-NPC scene: narrate once the player is in SkyrimNet range
            If StorageUtil.GetStringValue(npc, "Intel_SocHoldNarr", "") != ""
                TickSocialHold(npc, false)
            EndIf

            ; Real-time timeout (story-specific safety valve)
            Float lingerStart = StorageUtil.GetFloatValue(npc, "Intel_StoryLingerStart", 0.0)
            Float elapsed = AccumulateLingerElapsed(npc, "Intel_StoryLingerStart", "Intel_StoryLingerElapsed")
            Bool timedOut = lingerStart > 0.0 && elapsed > LINGER_TIMEOUT_SECONDS
            ; A visitor who stands where they arrived (StandAt) is at ease once the talk is over: nothing of theirs on
            ; its way or being said, and nothing between them and the player for half a minute. Then the sandbox, as
            ; a visit always had it. Out of the player's sight they are let go at once.
            If StorageUtil.GetIntValue(npc, "Intel_VisitStands") == 1
                ; (A line asked of them counts while it can still come: SkyrimNet drops one that has not had the floor
                ; within fifteen seconds, and one not heard after forty-five is not on its way. Without the limit a
                ; dropped line kept them standing "in talk" until the visit ran out.)
                Float lineOwed = IntelEngine_Speech.LineOwedSeconds(npc)
                Bool inTalk = IntelEngine.IsNPCSpeechPending(npc) || (lineOwed >= 0.0 && lineOwed < 45.0) || Core.IsTalkingWithPlayer(npc)
                If inTalk
                    StorageUtil.SetFloatValue(npc, "Intel_VisitStoodTalking", elapsed)
                EndIf
                Float sinceTalk = elapsed - StorageUtil.GetFloatValue(npc, "Intel_VisitStoodTalking", 0.0)
                If !npc.Is3DLoaded() || (!inTalk && sinceTalk > 30.0)
                    StorageUtil.UnsetIntValue(npc, "Intel_VisitStands")
                    StorageUtil.UnsetFloatValue(npc, "Intel_VisitStoodTalking")
                    PO3_SKSEFunctions.SetLinkedRef(npc, npc as ObjectReference, Core.IntelEngine_TravelTarget)
                    ActorUtil.AddPackageOverride(npc, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
                    ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Walk)
                    npc.EvaluatePackage()
                    Core.DebugMsg("Story: " + npc.GetDisplayName() + " is at ease: the talk is over")
                EndIf
            EndIf
            ; Pauses count at most 6 s above, so waiting/sleeping needs a game-time limit too.
            Float lingerGameStart = StorageUtil.GetFloatValue(npc, "Intel_StoryLingerGameStart", 0.0)
            Float lingerNowGame = Utility.GetCurrentGameTime()
            timedOut = timedOut || (lingerGameStart > 0.0 && lingerNowGame - lingerGameStart > 1.0 / 24.0)
            ; A visitor is not sent away in the middle of a conversation. Both limits above are fixed lengths
            ; (three minutes at the default timescale): the NPC who had come to find the player turned and
            ; left with the player still talking to them. While they speak, and for a while after their last
            ; line, the visit goes on. A jump in game time (waiting, sleeping) still ends it.
            Float lingerLastPoll = StorageUtil.GetFloatValue(npc, "Intel_StoryLingerLastPoll", 0.0)
            Bool timeJumped = lingerLastPoll > 0.0 && lingerNowGame - lingerLastPoll > 0.5 / 24.0
            StorageUtil.SetFloatValue(npc, "Intel_StoryLingerLastPoll", lingerNowGame)
            If StorageUtil.GetIntValue(npc, "Intel_SocSceneHold") != 1
                ; Only a conversation the player is part of (Core.IsTalkingWithPlayer says why), and never
                ; beyond the longest visit.
                Bool visitorTalking = Core.IsTalkingWithPlayer(npc)
                If visitorTalking
                    StorageUtil.SetFloatValue(npc, "Intel_StoryLingerTalkedAt", elapsed)
                EndIf
                If lingerGameStart > 0.0 && lingerNowGame - lingerGameStart > Core.LINGER_VISIT_MAX_HOURS / 24.0
                    timeJumped = true
                EndIf
                If timedOut && !timeJumped && (visitorTalking || elapsed - StorageUtil.GetFloatValue(npc, "Intel_StoryLingerTalkedAt", -1000.0) < LINGER_AFTER_TALK_SECONDS)
                    timedOut = false
                EndIf
            EndIf
            ; Their business with the player is settled (VisitOver): once nobody is speaking any more, they go.
            Bool leaves = StorageUtil.GetIntValue(npc, "Intel_StoryLeaves") == 1
            If leaves && !timedOut && TalkOver(npc)
                timedOut = true
            EndIf
            ; Grace period: don't check distance for the first 30 seconds so
            ; NPCs that start far away (e.g. rescued victims) can pathfind to the player
            Bool shouldRelease = elapsed > 30.0 && Core.ShouldReleaseLinger(npc)
            ; Two NPCs kept together for a scene that is being spoken (HoldAfterScene): the player's distance
            ; does not end it, only its length does, or the NPC being unloaded. The same for a pair still
            ; waiting for the player to come within hearing: the wait was meant to last until the timeout, but
            ; the player being farther than the release distance (which is what "waiting" means) ended it
            ; after the thirty seconds of grace, facts only.
            If StorageUtil.GetIntValue(npc, "Intel_SocSceneHold") == 1 || WaitsForScene(npc)
                shouldRelease = !npc.Is3DLoaded()
            EndIf
            ; 4.3: and nobody goes, their time up or not, while their own question to the player stands on the screen.
            If timedOut && npc.Is3DLoaded() && Core.ChoiceWith(npc)
                timedOut = false
            EndIf
            ; Taken over: a new IntelEngine task, or the player recruited them (teammate, follower faction,
            ; SeverActions follow). The linger is over at once; "player far away" never comes true for a follower.
            Bool takenOver = Core.FindSlotByAgent(npc) >= 0 || IntelEngine.StoryPartyHeld(npc) || Core.FollowOrderedWhileLingering(npc)

            If timedOut || shouldRelease || takenOver
                If StorageUtil.GetStringValue(npc, "Intel_SocHoldNarr", "") != ""
                    TickSocialHold(npc, true)
                EndIf
                ; Clean up narration (already fired or timed out)
                StorageUtil.UnsetStringValue(npc, "Intel_RescueNarration")
                ; NOTE: Intel_RescueQuestGiver and Intel_RescuePlayerName are NOT cleaned here.
                ; They persist on Intel_RecentlyRescuedNPCs so CheckRescuedNPCDeaths can detect
                ; post-linger kills and inject facts to the quest giver.
                Core.ReleaseLinger(npc)
                RestoreCombatValues(npc)
                StorageUtil.UnsetFloatValue(npc, "Intel_StoryLingerStart")
                StorageUtil.UnsetFloatValue(npc, "Intel_StoryLingerElapsed")
                StorageUtil.UnsetFloatValue(npc, "Intel_StoryLingerGameStart")
                StorageUtil.UnsetFloatValue(npc, "Intel_StoryLingerLastPoll")
                StorageUtil.UnsetFloatValue(npc, "Intel_StoryLingerTalkedAt")
                StorageUtil.UnsetIntValue(npc, "Intel_SocSceneHold")
                ; By value, not by index: the calls above (narration, release) let other threads add to and
                ; remove from this list, and the index then pointed at somebody else, who was dropped from
                ; the linger with the sandbox still on them.
                StorageUtil.FormListRemove(player, "Intel_StoryLingerActors", npc as Form, true)
                StorageUtil.UnsetIntValue(npc, "Intel_StoryLeaves")
                If leaves && !takenOver
                    Core.WalkBack(npc)
                EndIf
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

Function CheckRescuedNPCDeaths()
    {Monitor recently rescued NPCs for death — persists beyond linger release.
    Uses GetKiller() for attribution and nearby friendly NPCs for witness detection.
    If player killed with no witnesses: suspect language. With witnesses or other killer: factual.}
    Actor player = Game.GetPlayer()
    Int count = StorageUtil.FormListCount(player, "Intel_RecentlyRescuedNPCs")
    If count == 0
        return
    EndIf

    Int i = count - 1
    While i >= 0
        Actor npc = StorageUtil.FormListGet(player, "Intel_RecentlyRescuedNPCs", i) as Actor
        If npc == None || npc.IsDisabled()
            ; NPC unloaded or gone — clean up silently
            If npc != None
                StorageUtil.UnsetFormValue(npc, "Intel_RescueQuestGiver")
                StorageUtil.UnsetStringValue(npc, "Intel_RescuePlayerName")
                StorageUtil.UnsetFloatValue(npc, "Intel_RescueTime")
            EndIf
            StorageUtil.FormListRemoveAt(player, "Intel_RecentlyRescuedNPCs", i)
        ElseIf npc.IsDead()
            Actor rescueGiver = StorageUtil.GetFormValue(npc, "Intel_RescueQuestGiver") as Actor
            If rescueGiver != None
                String victimName = npc.GetDisplayName()
                Actor killer = npc.GetKiller()

                If killer == player
                    ; Player killed them — check for witnesses (friendly NPCs nearby)
                    Bool hasWitness = false
                    Actor[] nearbyNPCs = MiscUtil.ScanCellNPCs(npc, 3000.0)
                    Int j = 0
                    While j < nearbyNPCs.Length
                        Actor witness = nearbyNPCs[j]
                        If witness != player && witness != npc && !witness.IsHostileToActor(player)
                            hasWitness = true
                            j = nearbyNPCs.Length ; break
                        EndIf
                        j += 1
                    EndWhile

                    If hasWitness
                        ; Witnessed — quest giver learns the truth
                        String rPlayerName = StorageUtil.GetStringValue(npc, "Intel_RescuePlayerName", "the rescuer")
                        Core.InjectFact(rescueGiver, "learned that " + victimName + " was killed by " + rPlayerName + " shortly after being rescued")
                    Else
                        ; No witnesses — quest giver only hears rumors, player is a suspect
                        Core.InjectFact(rescueGiver, "heard that " + victimName + " died under suspicious circumstances shortly after being rescued")
                    EndIf
                ElseIf killer != None
                    ; Killed by someone else (bandit, animal, etc.)
                    String killerName = killer.GetDisplayName()
                    Core.InjectFact(rescueGiver, "learned that " + victimName + " was killed by " + killerName + " shortly after being rescued")
                Else
                    ; Unknown killer (engine didn't track it)
                    Core.InjectFact(rescueGiver, "learned that " + victimName + " died shortly after being rescued")
                EndIf
                Core.DebugMsg("Story [quest/rescue]: " + victimName + " killed post-rescue (killer=" + killer + ") - fact injected to " + rescueGiver.GetDisplayName())
            EndIf
            ; Clean up all rescue metadata
            StorageUtil.UnsetFormValue(npc, "Intel_RescueQuestGiver")
            StorageUtil.UnsetStringValue(npc, "Intel_RescuePlayerName")
            StorageUtil.UnsetFloatValue(npc, "Intel_RescueTime")
            ; By value: the fact injection above calls out, the list may have changed under the index.
            StorageUtil.FormListRemove(player, "Intel_RecentlyRescuedNPCs", npc as Form, true)
        Else
            ; Alive — expire tracking after 1 game day (NPC survived long enough)
            Float rescueTime = StorageUtil.GetFloatValue(npc, "Intel_RescueTime", 0.0)
            If rescueTime > 0.0 && (Utility.GetCurrentGameTime() - rescueTime) > 1.0
                StorageUtil.UnsetFormValue(npc, "Intel_RescueQuestGiver")
                StorageUtil.UnsetStringValue(npc, "Intel_RescuePlayerName")
                StorageUtil.UnsetFloatValue(npc, "Intel_RescueTime")
                StorageUtil.FormListRemoveAt(player, "Intel_RecentlyRescuedNPCs", i)
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

Function TriggerRoadEncounterGreeting(Actor npc)
    {NPC noticed the player nearby -- greet and linger. Sandbox near player until
    Destination restored by CheckRoadEncounterProximity.}
    Actor player = Game.GetPlayer()
    If IntelEngine_Speech.ScriptedDialogueBusy()
        Return
    EndIf
    String narration = StorageUtil.GetStringValue(npc, "Intel_FakeEncounterNarration")

    ; Stop walking and sandbox near player so NPC stays close for conversation
    ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Walk)
    PO3_SKSEFunctions.SetLinkedRef(npc, player as ObjectReference, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
    npc.EvaluatePackage()

    ; Face player and trigger SkyrimNet conversation (NPC must be idle, not walking)
    Utility.Wait(0.5)
    npc.SetLookAt(player)
    Core.SendTaskNarration(npc, OnRecordBefore(npc, narration), player)
    IntelEngine_Speech.NoteLineAsked(npc)   ; (on its way: no greeting of somebody else's on top of it)
    ; 4.0 quests: a former follower met on the way to a venture asks the player along once their line is said
    ; (IntelEngine_Quests.OnGiverArrived makes the offer).
    Int questOffered = StorageUtil.GetIntValue(npc, "Intel_QuestOffer", 0)
    If questOffered > 0
        StorageUtil.UnsetIntValue(npc, "Intel_QuestOffer")
        Int handle = ModEvent.Create("IntelEngine_QuestGiverArrived")
        If handle
            ModEvent.PushForm(handle, npc)
            ModEvent.PushInt(handle, questOffered)
            ModEvent.Send(handle)
        EndIf
    Else
        ; A chance encounter counts when the two meet. A venture already has an outcome in the quest book.
        IntelEngine_Speech.RememberJourney(npc, "road_encounter", 4)
    EndIf

    ; Mark as interacted + store time for max-linger fallback
    StorageUtil.SetIntValue(npc, "Intel_FakeEncounterInteracted", 1)
    StorageUtil.SetFloatValue(npc, "Intel_FakeEncounterGreetTime", Utility.GetCurrentRealTime())
    StorageUtil.SetFloatValue(npc, "Intel_FakeEncounterElapsed", 0.0)
    Core.DebugMsg("Story [encounter]: " + npc.GetDisplayName() + " lingering near player")
EndFunction

Function ClearRoadEncounterTravelState(Actor npc)
    {Shared cleanup: remove all encounter packages, linked ref, and destination marker.}
    ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Walk)
    ActorUtil.RemovePackageOverride(npc, Core.SandboxNearPlayerPackage)
    PO3_SKSEFunctions.SetLinkedRef(npc, None, Core.IntelEngine_TravelTarget)
    StorageUtil.UnsetFormValue(npc, "Intel_FakeEncounterDest")
EndFunction

Function CleanupRoadEncounterTravel(Actor npc)
    {NPC reached their destination -- remove travel overrides, let them sandbox.}
    ClearRoadEncounterTravelState(npc)
    npc.EvaluatePackage()
    Core.DebugMsg("Story: " + npc.GetDisplayName() + " reached destination")
    ; NPC stays in Intel_FakeEncounterNPCs for eventual home-return by CleanupStrandedEncounters
EndFunction

Function CleanupStrandedEncounters()
    {Safety net: return road encounter NPCs to editor location after >1 game day.}
    Actor player = Game.GetPlayer()
    Int count = StorageUtil.IntListCount(player, "Intel_FakeEncounterNPCs")
    If count == 0
        return
    EndIf
    Float currentTime = Utility.GetCurrentGameTime()
    ; Iterate backwards so removals don't shift indices
    Int i = count - 1
    While i >= 0
        Int formId = StorageUtil.IntListGet(player, "Intel_FakeEncounterNPCs", i)
        Actor npc = Game.GetFormEx(formId) as Actor
        If npc != None
            Float encounterTime = StorageUtil.GetFloatValue(npc, "Intel_FakeEncounterTime", 0.0)
            If Core.FindSlotByAgent(npc) >= 0 || IntelEngine.StoryPartyHeld(npc)
                ; On a task or with the player now: forget the encounter, send nobody home.
                ForgetLingerActor(npc)
            ElseIf encounterTime > 0.0 && (currentTime - encounterTime) > 1.0
                ; Clean up all state before returning home. Only the encounter's own overrides (they are the
                ; walk and the sandbox, taken off by ClearRoadEncounterTravelState): the full clear that used
                ; to be here also took away what other mods had put on the NPC in that day.
                ClearRoadEncounterTravelState(npc)
                StorageUtil.UnsetStringValue(npc, "Intel_FakeEncounterNarration")
                StorageUtil.UnsetIntValue(npc, "Intel_FakeEncounterInteracted")
                StorageUtil.UnsetFloatValue(npc, "Intel_FakeEncounterGreetTime")
                If Core.PlayerCanSee(npc)
                    ; Not out of the player's sight: they are let go and walk (those without a routine of
                    ; their own are sent home on foot).
                    Core.ReleaseLinger(npc)
                Else
                    npc.MoveToMyEditorLocation()
                    npc.EvaluatePackage()
                EndIf
                StorageUtil.UnsetFloatValue(npc, "Intel_FakeEncounterElapsed")
                StorageUtil.UnsetFloatValue(npc, "Intel_FakeEncounterTime")
                ; By value: the calls above let other threads change the list, and the index then pointed
                ; at somebody else.
                StorageUtil.IntListRemove(player, "Intel_FakeEncounterNPCs", formId, true)
                Debug.Trace("[IntelEngine] StoryEngine: Returned road encounter NPC " + npc.GetDisplayName())
            EndIf
        Else
            ; NPC no longer valid -- remove stale entry
            StorageUtil.IntListRemoveAt(player, "Intel_FakeEncounterNPCs", i)
        EndIf
        i -= 1
    EndWhile
EndFunction

; =============================================================================
; ARRIVAL MONITORING
; =============================================================================

Bool Function StillOwns(Actor npc, Int gen, String storyType, Bool arrivalContinuation = false)
    return IsActive && ActiveStoryNPC == npc && DispatchGeneration == gen && ActiveStoryType == storyType && (arrivalContinuation || !ArrivalHandling || storyType == "ambush_combat")
EndFunction

Function CheckStoryNPCArrival()
    If !IntelEngine.StoryLoadRecovered() || !IsActive || ActiveStoryNPC == None || (ArrivalHandling && ActiveStoryType != "ambush_combat")
        return
    EndIf
    Float now = Utility.GetCurrentRealTime()
    Float delta = now - LastPollRealTime
    If LastPollRealTime < 0.0 || delta < 0.0
        delta = 0.0
    ElseIf delta > MONITOR_INTERVAL * 2.0
        delta = MONITOR_INTERVAL * 2.0
    EndIf
    LastPollRealTime = now
    Actor storyNPC = ActiveStoryNPC
    Int claimedGeneration = DispatchGeneration
    String storyType = ActiveStoryType
    Actor arrivalTarget = ActiveSecondNPC
    Actor player = Game.GetPlayer()
    If storyType != "npc_interaction" && storyType != "npc_gossip"
        arrivalTarget = player
    EndIf
    If arrivalTarget == None
        return
    EndIf
    If storyNPC.IsDead() || storyNPC.IsDisabled()
        ; A guide who died on the way ends the guiding, not the quest: CheckQuestGuide sees to that. From
        ; here it went through CleanupStoryDispatch, which cancelled the whole quest with them.
        If storyType == "quest_guide" && QuestGuideActive && QuestGuideNPC == storyNPC
            CheckQuestGuide()
            return
        EndIf
        Int deadSlot = Core.FindSlotByAgent(storyNPC)
        If (deadSlot >= 0) && StillOwns(storyNPC, claimedGeneration, storyType)
            Core.ClearSlot(deadSlot)
        EndIf
        Core.RemoveIntelPackages(storyNPC, false)
        If StillOwns(storyNPC, claimedGeneration, storyType)
            CleanupStoryDispatch()
        EndIf
        return
    EndIf

    ; Corrupt state detection: IsActive true but no type means something went wrong
    ; during concurrent event processing (seen with Sylvi seek_player — FinishArrivalWithLinger
    ; Utility.Wait re-entry corrupted state). Clean up to prevent tick death.
    If storyType == ""
        Core.DebugMsg("Story: corrupt state detected (IsActive but no type) for " + storyNPC.GetDisplayName() + " - cleaning up")
        Int corruptSlot = Core.FindSlotByAgent(storyNPC)
        If (corruptSlot >= 0) && StillOwns(storyNPC, claimedGeneration, storyType)
            Core.ClearSlot(corruptSlot)
        EndIf
        Core.RemoveIntelPackages(storyNPC)
        If StillOwns(storyNPC, claimedGeneration, storyType)
            CleanupStoryDispatch()
        EndIf
        return
    EndIf

    ; Orphan detection: if NPC is valid but no longer in a slot, dispatch was
    ; externally cleared (console, MCM). Clean up to unblock future ticks.
    ; A slot of another type means the NPC was given a different task meanwhile: the story no longer owns them
    ; either, and must not keep steering them back to the player or end by clearing that other task's slot.
    Int activeSlot = Core.FindSlotByAgent(storyNPC)
    If activeSlot < 0 || Core.SlotTaskTypes[activeSlot] != "story"
        Core.DebugMsg("Story: orphaned dispatch detected for " + storyNPC.GetDisplayName() + " [" + storyType + "] - cleaning up")
        IntelEngine_Speech.NoteTrouble(storyNPC, "clean", "task lost", true)
        If StillOwns(storyNPC, claimedGeneration, storyType)
            CleanupStoryDispatch()
        EndIf
        return
    EndIf

    ; === Ambush combat monitoring (yield when hurt) ===
    If storyType == "ambush_combat"
        CheckAmbushCombat()
        return
    EndIf

    If JoinedOnTheWay(storyNPC, claimedGeneration, storyType)
        return
    EndIf

    ; A public meeting conveys no knowledge of an address. Admission is for a single room.
    If (SeekingNews && player.IsInInterior() && IntelEngine.IsPlayerInOwnHome()) || (GrievanceRoute == 2 && player.IsInInterior()) || (GrievanceRoute == 1 && DoorPhase != 4 && DoorRoom != player.GetParentCell())
        AbortStoryTravel("the meeting place changed")
        Return
    EndIf
    ; Knowing a town lets someone wait by its gate. Only actual sight
    ; permits the last approach. No catch-up teleport during the wait.
    If GrievanceRoute == 2 && PublicRendezvous
        If Utility.GetCurrentGameTime() >= PublicWaitUntil || PublicRendezvous.IsDisabled() || PublicRendezvous.GetWorldSpace() != player.GetWorldSpace()
            AbortStoryTravel("the opportunity to meet in town passed")
        ElseIf storyNPC.Is3DLoaded() && !storyNPC.IsInCombat() && !player.IsInCombat() && storyNPC.GetWorldSpace() == player.GetWorldSpace() && storyNPC.GetDistance(player) < 1400.0 && storyNPC.HasLOS(player)
            If StillOwns(storyNPC, claimedGeneration, storyType)
                PublicRendezvous = None
                ReapplyTravelPackage(storyNPC)
            EndIf
        EndIf
        Return
    EndIf
    ; === Not in front of the people the story is about ===
    ; Walking up to an injured friend must not claim their arrival while
    ; the friend is fighting or before the last rescue observation lands.
    If arrivalTarget == player && ComesByTheRoad(storyType) && IntelEngine_Speech.RoadInDanger(storyNPC)
        NearPlayerSince = -1.0
        Return
    EndIf

    If arrivalTarget == player && HeldBackByCompany(storyNPC, claimedGeneration, storyType)
        return
    EndIf

    ; === Nobody walks into the player's home unasked ===
    If arrivalTarget == player && HeldAtPlayersDoor(storyNPC, player, claimedGeneration, storyType)
        return
    EndIf

    ; === Nobody follows the player to where nobody is sent (another plane; above Classic a dungeon) ===
    ; (H36. This was asked only where an errand-runner or a traveller would be set down, Core.HandleOffScreenTravel.
    ; A story's own visitor who was on the way when the player went into a ruin came in after them: set down at the
    ; door of the room the player was in, or on foot when in sight. Whoever is in there already is not meant.)
    If arrivalTarget == player && storyType != "quest_guide" && IntelEngine.PlaceBarsArrival(storyNPC, player as ObjectReference) > 0
        If CallOffWhereNobodyComes(storyNPC)
            return
        EndIf
    EndIf

    ; === Someone come from elsewhere asks after the player first ===
    If arrivalTarget == player && HeldBySearch(storyNPC, player, claimedGeneration, storyType)
        return
    EndIf

    ; === Someone coming at a walk does not chase the player across the world ===
    ; (Not a visit the player ordered from the dashboard: see OrderedFromDashboard.)
    If arrivalTarget == player && !ActiveStoryHurries && StoryComesAtAWalk(storyType) && !OrderedFromDashboard(storyNPC)
        Bool gone = PlayerWentFarther(storyNPC)
        Bool sameSpace = storyNPC.GetParentCell() == player.GetParentCell() || (!storyNPC.IsInInterior() && !player.IsInInterior())
        If !gone && storyNPC.Is3DLoaded() && sameSpace
            Float nearest = StorageUtil.GetFloatValue(storyNPC, "Intel_WalkStartDist", -1.0)
            Float off = storyNPC.GetDistance(player)
            If nearest < 0.0 || off < nearest
                StorageUtil.SetFloatValue(storyNPC, "Intel_WalkStartDist", off)   ; measured from the nearest they got
                StorageUtil.SetFloatValue(storyNPC, "Intel_WalkPlayerX", player.GetPositionX())
                StorageUtil.SetFloatValue(storyNPC, "Intel_WalkPlayerY", player.GetPositionY())
            ElseIf off > nearest + 2500.0 && off > 3500.0
                ; The player walked off faster than they follow. The player, and not their own road (4.3): from a town's gate it
                ; may lead away first, and a visitor was called off on it while the player stood still (Whiterun, 2026-12-23).
                Float awayX = player.GetPositionX() - StorageUtil.GetFloatValue(storyNPC, "Intel_WalkPlayerX", player.GetPositionX())
                Float awayY = player.GetPositionY() - StorageUtil.GetFloatValue(storyNPC, "Intel_WalkPlayerY", player.GetPositionY())
                gone = awayX * awayX + awayY * awayY > 4000000.0      ; (2,000 units)
            EndIf
        EndIf
        If gone
            DeferStory(storyNPC, claimedGeneration, storyType)
            return
        EndIf
    EndIf

    ; === Ambush/Stalker sneak monitoring (overrides normal arrival) ===
    If (storyType == "ambush" || storyType == "stalker") && storyNPC.Is3DLoaded()
        ; Timeout: if sneak phase runs too long AND player is far away, give up
        Float sneakStart = StorageUtil.GetFloatValue(storyNPC, "Intel_SneakStartTime", 0.0)
        If sneakStart > 0.0 && (Utility.GetCurrentRealTime() - sneakStart) > SNEAK_TIMEOUT_SECONDS && Core.ShouldReleaseLinger(storyNPC)
            Core.DebugMsg("Story [" + storyType + "]: " + storyNPC.GetDisplayName() + " timed out after " + SNEAK_TIMEOUT_SECONDS as Int + "s - abandoning")
            ; Told only of one the player sent from the dashboard, like the notice of a visitor who was lost on the way: a
            ; hidden follower or an ambush nobody had seen was announced by name as it ended.
            If OrderedFromDashboard(storyNPC)
                Core.NotifyPlayer("Story: " + storyNPC.GetDisplayName() + " gave up")
            EndIf
            If storyNPC.IsSneaking()
                storyNPC.StartSneaking()
            EndIf
            Debug.SendAnimationEvent(storyNPC, "sneakStop")
            StorageUtil.UnsetFloatValue(storyNPC, "Intel_SneakStartTime")
            Int slot = Core.FindSlotByAgent(storyNPC)
            If (slot >= 0) && StillOwns(storyNPC, claimedGeneration, storyType)
                Core.ClearSlot(slot)
            EndIf
            Core.RemoveIntelPackages(storyNPC)
            If StillOwns(storyNPC, claimedGeneration, storyType)
                CleanupStoryDispatch()
                ; Given up somewhere in the wild: one with no routine of their own is sent home.
                Core.ReleaseLinger(storyNPC)
            EndIf
            return
        EndIf

        Float sneakDist = storyNPC.GetDistance(player)
        Int sneakPhase = StorageUtil.GetIntValue(storyNPC, "Intel_SneakPhase")

        ; Stalkers use TravelPackage_Stalk ? if phase 0 on load, reapply sneak package
        If storyType == "stalker" && sneakPhase == 0
            ReapplyTravelPackage(storyNPC)
            StorageUtil.SetIntValue(storyNPC, "Intel_SneakPhase", 1)
            sneakPhase = 1
            Core.DebugMsg("Story [stalker]: " + storyNPC.GetDisplayName() + " sneak package applied at " + sneakDist + "u")
        EndIf

        ; Ambushers enter sneak at approach distance (jog normally until then)
        If storyType == "ambush" && sneakPhase == 0 && sneakDist <= SNEAK_APPROACH_DISTANCE
            If sneakDist > AMBUSH_CONFRONT_DISTANCE
                If !storyNPC.IsSneaking()
                    storyNPC.StartSneaking()
                EndIf
                StorageUtil.SetIntValue(storyNPC, "Intel_SneakPhase", 1)
                sneakPhase = 1
                Core.DebugMsg("Story [ambush]: " + storyNPC.GetDisplayName() + " entered sneak at " + sneakDist + "u")
            Else
                ; Overshot sneak window ? confront immediately
                Core.DebugMsg("Story [ambush]: " + storyNPC.GetDisplayName() + " overshot sneak at " + sneakDist + "u")
                OnAmbushConfront()
                return
            EndIf
        EndIf

        ; Phase 1+: resolve based on type
        If sneakPhase >= 1
            If storyType == "ambush"
                ; Ambush: detected by engine stealth OR proximity failsafe (<400u) OR within confront distance
                If sneakDist <= AMBUSH_CONFRONT_DISTANCE && sneakDist > 0.0
                    OnAmbushConfront()
                    return
                EndIf
                If storyNPC.IsDetectedBy(player) || sneakDist <= 400.0
                    Core.DebugMsg("Story [ambush]: " + storyNPC.GetDisplayName() + " detected while sneaking at " + sneakDist + "u - confronting early")
                    OnAmbushConfront()
                    return
                EndIf
            Else
                ; Stalker: detected by engine stealth system OR proximity failsafe (<400u)
                Bool seen = storyNPC.IsDetectedBy(player) || sneakDist <= 400.0
                ; A tale's stalker: caught by the player's eye from afar, or unnoticed long enough to gather their
                ; courage (what they have to say is the story's next step: it is never lost because the player did
                ; not look back), they stand up and walk over, and say it face to face. Sven whispered his confession
                ; from a thousand units off and the meeting never counted (2026-11-19).
                If StorageUtil.GetIntValue(storyNPC, "Intel_ArcStalk", 0) > 0
                    If sneakPhase == 3
                        If sneakDist <= 350.0
                            OnStalkerDetected(StorageUtil.GetIntValue(storyNPC, "Intel_ArcStalkCaught", 0) == 0)
                        EndIf
                        return
                    EndIf
                    Bool nerve = sneakStart > 0.0 && (Utility.GetCurrentRealTime() - sneakStart) > ARC_STALK_SECONDS && sneakDist <= 1500.0
                    If seen || nerve
                        If sneakDist <= 350.0
                            OnStalkerDetected(!seen)
                            return
                        EndIf
                        If storyNPC.IsSneaking()
                            storyNPC.StartSneaking()
                        EndIf
                        Debug.SendAnimationEvent(storyNPC, "sneakStop")
                        StorageUtil.SetIntValue(storyNPC, "Intel_SneakPhase", 3)
                        If seen
                            StorageUtil.SetIntValue(storyNPC, "Intel_ArcStalkCaught", 1)
                        EndIf
                        ActorUtil.RemovePackageOverride(storyNPC, Core.TravelPackage_Stalk)
                        PO3_SKSEFunctions.SetLinkedRef(storyNPC, player as ObjectReference, Core.IntelEngine_TravelTarget)
                        ActorUtil.AddPackageOverride(storyNPC, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
                        storyNPC.EvaluatePackage()
                        Core.DebugMsg("Story [stalker]: " + storyNPC.GetDisplayName() + " stands up and walks over (seen " + seen + ")")
                    EndIf
                    If sneakPhase == 3 || seen || nerve
                        return
                    EndIf
                ElseIf seen
                    OnStalkerDetected()
                    return
                EndIf

                ; Phase 1 (following): hold position when too close
                If sneakPhase == 1 && sneakDist <= STALKER_KEEP_DISTANCE
                    ; The stalk package stays on and is pointed at the stalker's own position: they stop
                    ; where they are, still crouched. Taking every package off (without re-evaluating) was
                    ; no hold at all: the stalker went on until the next evaluation and then fell back on
                    ; their daily routine, standing up and walking home in plain view.
                    PO3_SKSEFunctions.SetLinkedRef(storyNPC, storyNPC as ObjectReference, Core.IntelEngine_TravelTarget)
                    storyNPC.EvaluatePackage()
                    StorageUtil.SetIntValue(storyNPC, "Intel_SneakPhase", 2)
                    Core.DebugMsg("Story [stalker]: " + storyNPC.GetDisplayName() + " holding at " + sneakDist + "u")
                EndIf

                ; Phase 2 (holding): resume following when player moves away
                If sneakPhase == 2 && sneakDist > STALKER_RESUME_DISTANCE
                    ReapplyTravelPackage(storyNPC)
                    StorageUtil.SetIntValue(storyNPC, "Intel_SneakPhase", 1)
                    Core.DebugMsg("Story [stalker]: " + storyNPC.GetDisplayName() + " resuming follow at " + sneakDist + "u")
                EndIf
            EndIf
            ; Stay in sneak ? don't fall through to normal arrival check.
            ; Both resolve via detection (IsDetectedBy) or distance threshold.
            return
        EndIf
        ; Ambush phase 0 and far away: fall through to normal travel monitoring
    EndIf

    ; === Quest guide monitoring ===
    If storyType == "quest_guide"
        ; Guide walk handled by CheckQuestGuide in OnUpdate
        return
    EndIf

    ; Nobody walks onto a battlefield with a tale of their own: with armies in the field, or their dead still warm,
    ; whoever was on the way to the player goes back to their day, and what they bring keeps until the two next meet.
    ; (Uthgerd came through a battle and its aftermath with a town matter, three times, 2026-11-20.)
    If arrivalTarget == player && IntelEngine.BattleFieldBusy()
        Core.DebugMsg("Story [" + storyType + "]: " + storyNPC.GetDisplayName() + " turns back: armies are in the field")
        DeferStory(storyNPC, claimedGeneration, storyType)
        return
    EndIf

    ; Pause arrival during combat (don't greet while fighting), and do not walk into a fighting player either: at
    ; their side the visitor stands by until it is over.
    If arrivalTarget == player && player.IsInCombat()
        NearPlayerSince = -1.0
        If storyNPC.Is3DLoaded() && player.Is3DLoaded() && storyNPC.GetDistance(player) <= 450.0
            StandBy(storyNPC)
        EndIf
        return
    EndIf

    ; Cancel dispatch if player is at a blocked location or not at a whitelisted location
    If arrivalTarget == player
        If IntelEngine.IsPlayerInBlockedLocation()
            Core.DebugMsg("Story: cancelling " + storyType + " for " + storyNPC.GetDisplayName() + " -- player at blocked location")
            If StillOwns(storyNPC, claimedGeneration, storyType)
                AbortStoryTravel("player at blocked location")
            EndIf
            return
        EndIf
        If !IntelEngine.IsPlayerInWhitelistedLocation()
            Core.DebugMsg("Story: cancelling " + storyType + " for " + storyNPC.GetDisplayName() + " -- player not at whitelisted location")
            If StillOwns(storyNPC, claimedGeneration, storyType)
                AbortStoryTravel("player not at whitelisted location")
            EndIf
            return
        EndIf
    EndIf

    ; Abort dispatch if player entered a dangerous location during travel
    ; Shared abort checks (on-screen path)
    If arrivalTarget == player
        If ShouldAbortForDangerZone(storyNPC, player, storyType, "", claimedGeneration)
            return
        EndIf
        If ShouldAbortForPlayerHome(storyNPC, player, storyType, "", claimedGeneration)
            return
        EndIf
        If ShouldAbortForHoldRestriction(storyNPC, player, storyType, "", claimedGeneration)
            return
        EndIf
    EndIf

    ; Abort exterior-only types if player entered an interior during travel
    If arrivalTarget == player
        Cell pCell = player.GetParentCell()
        If pCell != None && pCell.IsInterior()
            If storyType == "road_encounter" || storyType == "stalker" || storyType == "ambush"
                Core.DebugMsg("Story: aborting " + storyType + " for " + storyNPC.GetDisplayName() + " -- player entered interior")
                If StillOwns(storyNPC, claimedGeneration, storyType)
                    AbortStoryTravel("exterior type in interior")
                EndIf
                return
            EndIf
        EndIf
    EndIf

    ; The last stretch is walked. A visitor used to come jogging right up to the player's face, through an
    ; inn or a house as well, whatever the story was. (Not the sneaking types, which have their own package,
    ; and not an attacker's charge.)
    If !StoryWalkingLastStretch && StoryTypeJogs(storyType) && ShouldWalkLastStretch(storyNPC, arrivalTarget)
        StoryWalkingLastStretch = true
        ActorUtil.AddPackageOverride(storyNPC, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
        ActorUtil.RemovePackageOverride(storyNPC, Core.TravelPackage_Jog)
        storyNPC.EvaluatePackage()
    EndIf

    Float dist = storyNPC.GetDistance(arrivalTarget)
    ; ponytail: clamp pause gaps to 6s; shared-quest polls may run faster than MONITOR_INTERVAL.
    Cell nearCell = storyNPC.GetParentCell()
    Bool nearPlayer = arrivalTarget == player && storyNPC.Is3DLoaded() && player.Is3DLoaded() && dist >= 0.0 && dist <= 350.0
    nearPlayer = nearPlayer && ((nearCell != None && nearCell == player.GetParentCell()) || (storyNPC.GetWorldSpace() != None && storyNPC.GetWorldSpace() == player.GetWorldSpace()))
    ; On the same floor, as the travel arrival requires too: 350 units is a short distance in plan but spans
    ; two storeys of an inn, so the visitor "arrived" and said their line from the room below.
    nearPlayer = nearPlayer && Math.Abs(storyNPC.GetPositionZ() - player.GetPositionZ()) <= 150.0
    If !StillOwns(storyNPC, claimedGeneration, storyType)
        return
    EndIf
    If !nearPlayer
        NearPlayerSince = -1.0
    ElseIf NearPlayerSince < 0.0
        NearPlayerSince = 0.0
    Else
        NearPlayerSince += delta
    EndIf
    ; Standing by at the player's side: at every look they are asked whether the word is theirs now. The player
    ; moved on meanwhile: they follow again.
    If StandingBy == storyNPC
        ; (A little farther than "near": the sandbox they stand by in lets them shift a step or two.)
        Bool stillBy = nearPlayer || (arrivalTarget == player && storyNPC.Is3DLoaded() && dist > 0.0 && dist <= 500.0 && Math.Abs(storyNPC.GetPositionZ() - player.GetPositionZ()) <= 150.0)
        Bool theirTurn = false
        If stillBy
            ; Asked at every look whether the word is theirs now (WaitsTheirTurn keeps the time they have waited; the pair's
            ; rules keep how long they wait for whoever comes with them).
            ; (4.3: a scene is speaking: they stand by, also with their line said or on its way. Whoever has the word needs no turn.)
            If IntelEngine_Pair.Awaits(Core, storyNPC, true) || HeldByScene(storyNPC) || (!SaidAhead(storyNPC) && WaitsTheirTurn(storyNPC, claimedGeneration, storyType))
                return
            EndIf
            If !StillOwns(storyNPC, claimedGeneration, storyType)
                return
            EndIf
            theirTurn = true
        EndIf
        ; The word is theirs: they step up to the player and speak from there, not from the spot they waited on (the
        ; user, 2026-12-03, of Adrianne speaking from behind the guard, 340 units off: "She spoke from too far away").
        ; Or the player moved on: they follow again.
        StandByOver(storyNPC, theirTurn)
        If !StillOwns(storyNPC, claimedGeneration, storyType)
            return
        EndIf
    EndIf
    ; A word ahead: their line is asked for while they are still walking up (SayAhead).
    If arrivalTarget == player && WordAheadAt < 0.0 && SpeaksAhead(storyType) && dist > 0.0 && (!player.IsInInterior() || storyNPC.GetParentCell() == player.GetParentCell())
        Float ahead = IntelEngine_Speech.WordAheadDistance(storyNPC, player)
        If ahead > 0.0 && dist <= ahead && !IntelEngine.ArcTalkWithAnother(storyNPC) && !SoughtOffer(storyNPC)
            ; (4.3: not before whoever comes with them is there too: the one greeting has both in it. That look can take a
            ; moment, so it is asked again whether the line is still to be asked for, and how far off they are.)
            Bool comesWith = IntelEngine_Pair.Expects(storyNPC)
            If (!comesWith || !IntelEngine_Pair.Awaits(Core, storyNPC, false)) && WordAheadAt < 0.0 && StillOwns(storyNPC, claimedGeneration, storyType)
                SayAhead(storyNPC, storyType, dist)
            EndIf
            If !StillOwns(storyNPC, claimedGeneration, storyType)
                return
            EndIf
            If comesWith
                dist = storyNPC.GetDistance(arrivalTarget)
            EndIf
        EndIf
    EndIf
    If nearPlayer && NearPlayerSince >= 15.0 && StillOwns(storyNPC, claimedGeneration, storyType)
        Core.DebugMsg("[diag:fix5][diag:arrival] " + storyNPC.GetDisplayName() + " near-player fallback path=350 " + IntelEngine.DescribeDistance(storyNPC, arrivalTarget))
        OnStoryNPCArrived()
        return
    EndIf

    ; Arrived when within standard arrival distance
    If (dist <= IntelEngine.GetArrivalThreshold(storyNPC, arrivalTarget as ObjectReference) && dist > 0.0) && StillOwns(storyNPC, claimedGeneration, storyType)
        Core.DebugMsg("[diag:arrival] " + storyNPC.GetDisplayName() + " path=200 " + IntelEngine.DescribeDistance(storyNPC, arrivalTarget))
        OnStoryNPCArrived()
        return
    EndIf

    ; Same interior cell shortcut: only count as arrived if also within distance.
    ; Large interiors like Dragonsreach can have NPCs 3000+ units apart in the same cell.
    Cell targetCell = arrivalTarget.GetParentCell()
    Cell npcCell2 = storyNPC.GetParentCell()
    If npcCell2 != None && targetCell != None && npcCell2 == targetCell
        If (targetCell.IsInterior() && dist <= IntelEngine.GetArrivalThreshold(storyNPC, arrivalTarget as ObjectReference) && dist > 0.0) && StillOwns(storyNPC, claimedGeneration, storyType)
            Core.DebugMsg("[diag:arrival] " + storyNPC.GetDisplayName() + " path=200-interior " + IntelEngine.DescribeDistance(storyNPC, arrivalTarget))
            OnStoryNPCArrived()
            return
        EndIf
    EndIf

    Int slot = Core.FindSlotByAgent(storyNPC)
    If slot < 0
        return
    EndIf
    Bool watched = JustSeen(storyNPC)

    If LastStretchSince >= 0.0
        LastStretchSince += delta
    EndIf
    If LastStretchSince >= LastStretchLimit() && StillOwns(storyNPC, claimedGeneration, storyType)
        If LastStretchRetry == 0
            LastStretchRetry = 1
            LastStretchSince = 0.0
            LastStretchAllow = 75.0
            If watched
                ; In the player's view they are not moved: the path is planned afresh, and the second
                ; timeout ends the story as before.
                Core.DebugMsg("Story: " + storyNPC.GetDisplayName() + " last-stretch timeout in view - re-planning instead of re-placing")
                Core.SoftStuckRecovery(storyNPC, slot, arrivalTarget as ObjectReference)
            Else
                Core.DebugMsg("Story: re-placing " + storyNPC.GetDisplayName() + " after last-stretch timeout")
                ; (In a room at its door, as they came in before: not out of a corner.)
                If arrivalTarget != player || !player.IsInInterior() || !Core.PlaceForUnseenArrival(storyNPC, player as ObjectReference)
                    Core.SetDownBehind(storyNPC, arrivalTarget, TELEPORT_OFFSET_INTERIOR)
                EndIf
                ReapplyTravelPackage(storyNPC)
            EndIf
        Else
            Core.DebugMsg("[diag:fix9] " + storyNPC.GetDisplayName() + " abort last-stretch timeout " + IntelEngine.DescribeDistance(storyNPC, arrivalTarget))
            ; The notice is for a story the player started from the dashboard. For an automatic one it told
            ; the player about a visitor they had never seen: the story just ends, as if nobody had set out.
            Bool lostFromDirector = StorageUtil.GetStringValue(storyNPC, "Intel_TaskOrigin") == "Director"
            String lostName = storyNPC.GetDisplayName()
            AbortStoryTravel("last-stretch timeout")
            If lostFromDirector
                Core.NotifyPlayer("Story: " + lostName + " couldn't reach you - story ended")
            EndIf
        EndIf
        return
    EndIf
    ; Off-screen: NPC not loaded — leapfrog won't work, use time-based arrival
    If !storyNPC.Is3DLoaded()
        ; Shared abort checks (off-screen path)
        If arrivalTarget == player
            If ShouldAbortForDangerZone(storyNPC, player, storyType, " (off-screen)", claimedGeneration)
                return
            EndIf
            If ShouldAbortForPlayerHome(storyNPC, player, storyType, " (off-screen)", claimedGeneration)
                return
            EndIf
            If ShouldAbortForHoldRestriction(storyNPC, player, storyType, " (off-screen)", claimedGeneration)
                return
            EndIf
        EndIf
        ; Abort exterior-only types if player entered interior (off-screen)
        If arrivalTarget == player
            Cell offPCell = player.GetParentCell()
            If offPCell != None && offPCell.IsInterior()
                If storyType == "road_encounter" || storyType == "stalker" || storyType == "ambush"
                    Core.DebugMsg("Story: aborting " + storyType + " for " + storyNPC.GetDisplayName() + " -- player entered interior (off-screen)")
                    If StillOwns(storyNPC, claimedGeneration, storyType)
                        AbortStoryTravel("exterior type in interior (off-screen)")
                    EndIf
                    return
                EndIf
            EndIf
        EndIf
        ; Check if estimated travel time has elapsed (without teleporting yet)
        If !StillOwns(storyNPC, claimedGeneration, storyType)
            return
        EndIf
        ; H36: whoever walks the road is on it for as long as it is, and comes into sight where a walker would.
        If arrivalTarget == player && RoadLook(storyNPC, player) != 0
            return
        EndIf
        Int offscreenStatus = IntelEngine.CheckOffScreenProgress(slot, storyNPC, Utility.GetCurrentGameTime())
        Float lastDiag = StorageUtil.GetFloatValue(storyNPC, "Intel_OffscreenDiagAt", -10.0)
        If now < lastDiag || now - lastDiag >= 10.0
            Core.DebugMsg("[diag:offscreen] " + storyNPC.GetDisplayName() + " status=" + offscreenStatus + " LastStretchSince=" + LastStretchSince)
            StorageUtil.SetFloatValue(storyNPC, "Intel_OffscreenDiagAt", now)
        EndIf
        If offscreenStatus == 1 && LastStretchSince < 0.0
            Core.DebugMsg("[diag:offscreen] " + storyNPC.GetDisplayName() + " estimated time elapsed " + IntelEngine.DescribeDistance(storyNPC, arrivalTarget))
            If !StillOwns(storyNPC, claimedGeneration, storyType)
                return
            EndIf
            If !ImmersiveTeleportToTarget(storyNPC, arrivalTarget, arrivalTarget == player && ComesByTheRoad(storyType)) || !StillOwns(storyNPC, claimedGeneration, storyType)
                return
            EndIf
            ; Prevent timeout from re-firing while NPC walks the last stretch
            StorageUtil.UnsetFloatValue(storyNPC, "Intel_TaskStartTime")
            LastStretchSince = 0.0
        EndIf
        return
    EndIf

    ; On-screen stuck check; ponytail: one re-place, then abort.
    If !StillOwns(storyNPC, claimedGeneration, storyType)
        return
    EndIf
    Int stuckStatus = IntelEngine.CheckStuckStatus(storyNPC, slot, Core.STUCK_DISTANCE_THRESHOLD)
    If (stuckStatus == 1) && StillOwns(storyNPC, claimedGeneration, storyType)
        Core.SoftStuckRecovery(storyNPC, slot, arrivalTarget as ObjectReference)
    ElseIf stuckStatus >= 3 && StillOwns(storyNPC, claimedGeneration, storyType) && LastStretchSince < 0.0
        If watched
            ; This branch is for an NPC who is loaded, so often one the player is looking at: no vanishing
            ; from the scene. The path is planned afresh; the travel time limit below stays the last resort.
            Core.SoftStuckRecovery(storyNPC, slot, arrivalTarget as ObjectReference)
        ElseIf AllowStuckTeleport
            Bool setDown = ImmersiveTeleportToTarget(storyNPC, arrivalTarget)
            If !StillOwns(storyNPC, claimedGeneration, storyType)
                return
            EndIf
            If !setDown
                Core.SoftStuckRecovery(storyNPC, slot, arrivalTarget as ObjectReference)     ; (they walk on, from where they are)
                return
            EndIf
            ; Prevent timeout from re-firing while NPC walks the last stretch
            StorageUtil.UnsetFloatValue(storyNPC, "Intel_TaskStartTime")
            LastStretchSince = 0.0
        Else
            AbortStoryTravel("stuck, teleport disabled")
        EndIf
        return
    EndIf

    ; Timeout safety net: longer on the way than MaxTravelDaysConfig allows. Out of sight they are set down once
    ; and walk the last stretch like everybody who is set down: placed closer once more after its time, then the
    ; story ends. (4.3: they were taken for arrived on the spot, 3500 units off: the history, their memory and the
    ; pause after a visit all said they had been with the player, and nobody had met.)
    Float taskStart = StorageUtil.GetFloatValue(storyNPC, "Intel_TaskStartTime", 0.0)
    If taskStart > 0.0 && (Utility.GetCurrentGameTime() - taskStart) > MaxTravelDaysConfig
        Debug.Trace("[IntelEngine] StoryEngine: Travel timeout for " + storyNPC.GetDisplayName() + " - too long on the way")
        If Core.PlayerCanSee(storyNPC) && StillOwns(storyNPC, claimedGeneration, storyType)
            ; Still on the way, in front of the player, after all this time: the story ends where they
            ; stand instead of with a teleport the player watches.
            AbortStoryTravel("travel timeout in view")
        ElseIf watched
            return      ; 4.3: the player has only just looked away: the next looks decide
        ElseIf (AllowStuckTeleport) && StillOwns(storyNPC, claimedGeneration, storyType)
            If !ImmersiveTeleportToTarget(storyNPC, arrivalTarget) || !StillOwns(storyNPC, claimedGeneration, storyType)
                return
            EndIf
            ; (The way's own time is over with that, or they would be set down again at every look.)
            StorageUtil.UnsetFloatValue(storyNPC, "Intel_TaskStartTime")
            LastStretchSince = 0.0
        Else
            If !StillOwns(storyNPC, claimedGeneration, storyType)
                return
            EndIf
            AbortStoryTravel("travel timeout, teleport disabled")
        EndIf
        return
    EndIf
EndFunction

; =============================================================================
; IMMERSIVE TELEPORT SYSTEM
; =============================================================================

Bool Function JustSeen(Actor npc)
    {4.3. Does the player see them, or did they until a moment ago? Whoever was watched coming up the road does not stand
    somewhere else after a glance aside (twenty seconds; later they may well have come on).}
    Float now = Utility.GetCurrentRealTime()
    If Core.PlayerCanSee(npc)
        StorageUtil.SetFloatValue(npc, "Intel_SeenAt", now)
        Return true
    EndIf
    Float seen = StorageUtil.GetFloatValue(npc, "Intel_SeenAt", -1.0)
    Return seen >= 0.0 && now >= seen && now - seen < 20.0
EndFunction

Float Function LastStretchLimit()
    {Real seconds the walk from where they were set down may take: 75 as before, more for somebody who came into
    sight far out (H36).}
    If LastStretchAllow > 75.0
        return LastStretchAllow
    EndIf
    return 75.0
EndFunction

Bool Function ComesByTheRoad(String storyType)
    {H36: the kinds of moment whose person walks the road to the player and comes into sight where a walker would:
    those who come with something to say. Not somebody met by chance on the road, not the hostile kinds (who do
    creep up), not a guide.}
    return storyType == "seek_player" || storyType == "informant" || storyType == "message" || storyType == "quest"
EndFunction

Int Function RoadLook(Actor storyNPC, Actor player)
    {H36: the visitor is not loaded. 0: this trip does not go by the road, or where they come from is not known just
    now: the old estimate decides. 1: still on the road, nobody is set down anywhere (the road is as long as it is on
    foot, shorter when the player comes to meet them, four game hours at the most). 2: they have come as far as the
    player's surroundings and walk the rest in the open. 3: called off (the player is where nobody is sent).}
    If RoadSetOff <= 0.0 || LastStretchSince >= 0.0 || !ComesByTheRoad(ActiveStoryType)
        return 0
    EndIf
    Float left = IntelEngine_Speech.RoadSecondsLeft(storyNPC, RoadSetOff, ActiveStoryHurries)
    If left > 0.0
        return 1
    EndIf
    If left < 0.0
        return 0
    EndIf
    If IntelEngine_Pair.Settling(storyNPC)
        return 1        ; 4.3: who comes with them is settled in a moment, and both come into sight then
    EndIf
    Bool setDown = ImmersiveTeleportToTarget(storyNPC, player, true)
    If !IsActive || ActiveStoryNPC != storyNPC
        return 3
    EndIf
    If !setDown
        return 1        ; 4.3: the player would see them appear: still on the road, and the next look tries again
    EndIf
    ; Prevent timeout from re-firing while NPC walks the last stretch
    StorageUtil.UnsetFloatValue(storyNPC, "Intel_TaskStartTime")
    LastStretchSince = 0.0
    return 2
EndFunction

Bool Function ImmersiveTeleportToTarget(Actor npc, Actor target, Bool fromTheRoad = false)
    {False: they were not moved, for the player would have seen them appear (Core.SetDownBehind). Then nothing of the last stretch
    begins, nobody who comes with them is moved either, and the next look tries again, for two minutes; after that the
    story ends as one whose visitor did not get there.}
    Cell targetCell = target.GetParentCell()
    LastStretchAllow = 75.0
    Bool moved = true

    If targetCell != None && targetCell.IsInterior()
        ; Indoors with the player: put at a door of the room, to walk in. 500 units "behind the player"
        ; inside a building is a spot in the room (seen with a turned camera) or inside a wall.
        If target != Game.GetPlayer() || !Core.PlaceForUnseenArrival(npc, target as ObjectReference)
            moved = Core.TeleportBehindPlayer(npc, TELEPORT_OFFSET_INTERIOR)
        EndIf
    Else
        ; H36: at the end of their road they come into sight where a walker would (Core.SetDownOnTheirWay), with the
        ; time that walk takes. Behind the player's view, as before, when their side is not known, and for whoever
        ; is moved because they are stuck or out of time (fromTheRoad false).
        Float off = -1.0
        If fromTheRoad && target == Game.GetPlayer()
            off = Core.SetDownOnTheirWay(npc)
        EndIf
        If off >= 0.0
            LastStretchAllow = IntelEngine_Speech.LastStretchSeconds(off, ActiveStoryHurries)
        Else
            moved = Core.SetDownBehind(npc, target, TELEPORT_OFFSET_EXTERIOR)
        EndIf
    EndIf
    If !moved
        If NoSpotGeneration != DispatchGeneration
            NoSpotGeneration = DispatchGeneration
            NoSpotLooks = 0
        EndIf
        NoSpotLooks += 1
        If NoSpotLooks == 1
            Core.DebugMsg("Story: " + npc.GetDisplayName() + " is not set down now: the player would see them appear, or there is no ground to walk on")
        ElseIf NoSpotLooks >= 40 && IsActive && npc == ActiveStoryNPC
            AbortStoryTravel("no way into sight unseen")
        EndIf
        Return false
    EndIf

    Core.DebugMsg("[diag:placement] " + npc.GetDisplayName() + " x=" + npc.GetPositionX() + " y=" + npc.GetPositionY() + " " + IntelEngine.DescribeDistance(npc, Game.GetPlayer()) + " angle=" + Game.GetPlayer().GetHeadingAngle(npc))
    ReapplyTravelPackage(npc)
    If IntelEngine_Speech.HomeAlong() > 0
        SendModEvent("IntelEngine_FamilySetDown")   ; 4.3: a child of theirs who came along (Quests.WatchAlong)
    EndIf
    If npc == ActiveStoryNPC && IntelEngine_Pair.Expects(npc)
        ; (As those who call this set it afterwards: nobody is set down a second time meanwhile, and no time limit of the way runs on.)
        LastStretchSince = 0.0
        StorageUtil.UnsetFloatValue(npc, "Intel_TaskStartTime")
        IntelEngine_Pair.SetDown(npc, Core)     ; 4.3: whoever comes with them comes in with them
    EndIf
    Return true
EndFunction

Int NoSpotLooks = 0             ; 4.3: how often in a row this trip found no spot out of the player's sight (ImmersiveTeleportToTarget)
Int NoSpotGeneration = -1       ; and which trip that was

; =============================================================================
; ARRIVAL HANDLING
; =============================================================================

Function OnStoryNPCArrived()
    If !IsActive || ActiveStoryNPC == None || ArrivalHandling
        return
    EndIf
    Actor claimedNPC = ActiveStoryNPC
    Int claimedGeneration = DispatchGeneration
    String claimedType = ActiveStoryType
    ; Latched before anything that takes time: the check for company reads the game several times, and the arrival
    ; event and the three-second poll, both on their way here, each passed the line above in that gap and both spoke
    ; ("seek player fired twice", "delivered a message ... triggers response twice").
    ArrivalHandling = true
    ; (true: asked from inside the arrival. Without it a visit put off here was not ended: the latch above reads as "no longer
    ; theirs", the slot and the trip stayed while the story's offer was taken off them, and three seconds later they
    ; arrived once more and said the request aloud with no window after it.)
    If JoinedOnTheWay(claimedNPC, claimedGeneration, claimedType, true) || HeldBackByCompany(claimedNPC, claimedGeneration, claimedType, true)
        If StillOwns(claimedNPC, claimedGeneration, claimedType, true)
            ArrivalHandling = false
        EndIf
        return
    EndIf
    ; (Whoever was asked for their line on the way has the word already: they do not wait for a turn.)
    Bool saidAhead = SaidAhead(claimedNPC)
    If IsNPCToNPCType() && (SocialPlayerBusy(claimedNPC, ActiveSecondNPC) || (SceneBesidePlayer() && SocialInEarshot(claimedNPC, ActiveSecondNPC)))
        ArrivalHandling = false
        Return
    EndIf
    ; (4.3: and whoever comes with them is there before they have arrived, or does not come. Asked first, and whatever was said ahead.)
    If IntelEngine_Pair.Awaits(Core, claimedNPC, true) || HeldByScene(claimedNPC) || (!saidAhead && WaitsTheirTurn(claimedNPC, claimedGeneration, claimedType, true))
        ; (true: asked from inside the arrival, whose latch would otherwise read as "no longer theirs".)
        If IsActive && StillOwns(claimedNPC, claimedGeneration, claimedType, true)
            StandBy(claimedNPC)
            ArrivalHandling = false
        EndIf
        return
    EndIf
    ; Older saves can still own this kind of arrival. Recheck after the pause *before*
    ; sending an arrival to partners or saving a result. Retry only our own dispatch.
    If IsNPCToNPCType() && ActiveSecondNPC != None
        Utility.Wait(0.5)
        If !StillOwns(claimedNPC, claimedGeneration, claimedType, true)
            Return
        EndIf
        If SocialPlayerBusy(claimedNPC, ActiveSecondNPC) || (SceneBesidePlayer() && SocialInEarshot(claimedNPC, ActiveSecondNPC))
            ArrivalHandling = false
            Return
        EndIf
    EndIf
    StandingBy = None
    If !saidAhead
        StorageUtil.UnsetFloatValue(claimedNPC, "Intel_WordAheadAt")
    EndIf
    If ActiveStoryType == "message" || ActiveStoryType == "quest"
        IsActive = false
    EndIf
    ; Preserve the journey outcome before quest/message handlers can wait or enter a new phase.
    IntelEngine_API.PartnerTrip(claimedNPC, "arrived", claimedType)
    StorageUtil.SetStringValue(ActiveStoryNPC, "Intel_Result", "arrived")
    If RoadSetOff > 0.0 || (RoadSetOff == 0.0 && claimedType == "seek_player")
        ; Negative until cleanup or the next dispatch. Claim the end before
        ; publishing the account, since a callback can re-enter cleanup.
        RoadSetOff = -1.0
        String purpose = claimedType
        If GrievanceRoute > 0 && claimedType == "seek_player"
            purpose = "confront"
        EndIf
        String roadMemory = IntelEngine_Speech.RememberJourney(claimedNPC, purpose, 1)
        If roadMemory != ""
            Core.InjectFact(claimedNPC, roadMemory)
        EndIf
    EndIf

    Core.DebugMsg("[diag:arrival] Story: " + ActiveStoryNPC.GetDisplayName() + " arrived! [" + ActiveStoryType + "] player " + IntelEngine.DescribeDistance(ActiveStoryNPC, Game.GetPlayer()))

    ; === Ambush arrival (both stealth and charge variants) ===
    If ActiveStoryType == "ambush_charge" || ActiveStoryType == "ambush"
        OnAmbushConfront(true)
        return
    EndIf

    ; === Message courier arrival ===
    If ActiveStoryType == "message"
        OnMessageArrived()
        return
    EndIf

    ; === Quest courier/direct arrival ===
    If ActiveStoryType == "quest"
        OnQuestNPCArrived()
        return
    EndIf

    If IsNPCToNPCType() && ActiveSecondNPC != None
        ; NPC-to-NPC: face each other and trigger dialogue
        ActiveStoryNPC.SetLookAt(ActiveSecondNPC)
        ActiveSecondNPC.SetLookAt(ActiveStoryNPC)
        Core.SendTaskNarration(ActiveStoryNPC, BuildInteractionSummary(ActiveStoryNPC, ActiveNarration, ActiveSecondNPC), ActiveSecondNPC)
    Else
        ; seek_player / informant: narrate on arrival (single narration, no early phase)
        ActiveStoryNPC.SetLookAt(Game.GetPlayer())
        ; H3 (2026-12-08): somebody who missed the player, or came on their invitation, has something in mind to do
        ; together (a drink, a meal, the market, a walk, a hunt). Never with an offer of work or a story's asking.
        String outing = ""
        Bool invited = StorageUtil.GetIntValue(ActiveStoryNPC, "Intel_InvitedVisit", 0) == 1
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_InvitedVisit")
        ; 4.2: a child of the player's who meets them for the first time (SendSeeker): that visit is the meeting
        ; itself, and nothing to do together is put on top of it.
        Bool firstMeeting = StorageUtil.GetIntValue(ActiveStoryNPC, "Intel_FirstMeeting", 0) == 1
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_FirstMeeting")
        ; Somebody the player freed, on a turn of theirs (OnCourtVisit): only now it was made. Who came to talk or to ask
        ; has that in mind, and nothing to do together is put on top of it.
        Int courtTurn = StorageUtil.GetIntValue(ActiveStoryNPC, "Intel_CourtTurn", 0)
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_CourtTurn")
        If courtTurn > 0
            IntelEngine_Courtship.Made(ActiveStoryNPC, courtTurn)
        EndIf
        If ActiveStoryType == "seek_player" && GrievanceRoute == 0 && !SeekingNews && !firstMeeting && courtTurn < 2 && StorageUtil.GetIntValue(ActiveStoryNPC, "Intel_QuestOffer", 0) <= 0 && \
            StorageUtil.GetIntValue(ActiveStoryNPC, "Intel_ArcOffer", 0) <= 0
            outing = IntelEngine_Speech.OutingFor(ActiveStoryNPC, invited)
            If outing != ""
                ActiveNarration = ActiveNarration + " " + OutingWish(outing)
            EndIf
        EndIf
        If !saidAhead
            MatterAsOfNow(ActiveStoryNPC)
        EndIf
        ; Bio section "Why I came to find <player>" (7200_intel_arrival_purpose); cleared by Core.ReleaseLinger.
        StorageUtil.SetStringValue(ActiveStoryNPC, "Intel_ArrivalPurpose", ActiveNarration)
        If !saidAhead
            IntelEngine_Speech.VisitHint(ActiveStoryNPC, 1)
        EndIf
        If ActiveStoryType != "informant"
            StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_ArrivalTopic")
        EndIf
        If !saidAhead && !SoughtOffer(ActiveStoryNPC)
            AskLine(ActiveStoryNPC, ArrivalWords(ActiveStoryNPC, ActiveStoryType), courtTurn > 0)
        ElseIf outing != ""
            ; What they said on their way did not have it: the quest keeper gives it to them once that is over (OnOutingOffer).
            outing = outing + "|ahead"
        EndIf
        ; 4.0 quests: a giver who came to offer a quest the engine planned; the keeper makes the offer once their
        ; first line is said (IntelEngine_Quests.OnGiverArrived).
        Int questOffered = StorageUtil.GetIntValue(ActiveStoryNPC, "Intel_QuestOffer", 0)
        If questOffered > 0
            StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_QuestOffer")
            Int handle = ModEvent.Create("IntelEngine_QuestGiverArrived")
            If handle
                ModEvent.PushForm(handle, ActiveStoryNPC)
                ModEvent.PushInt(handle, questOffered)
                ModEvent.Send(handle)
            EndIf
        EndIf
        SignalArcAskerArrived(ActiveStoryNPC)
        If outing != ""
            ; The quest keeper offers it once their say is over (IntelEngine_Quests.OnOutingOffer).
            Int offer = ModEvent.Create("IntelEngine_OutingOffer")
            If offer
                ModEvent.PushForm(offer, ActiveStoryNPC)
                ModEvent.PushString(offer, outing)
                ModEvent.Send(offer)
            EndIf
        EndIf
    EndIf
    If ActiveStoryType == "seek_player" || ActiveStoryType == "informant"
        Core.SendStoryEvent("intel_story", ActiveStoryNPC, Game.GetPlayer(), ActiveStoryNPC.GetDisplayName() + " arrived to speak with " + Game.GetPlayer().GetDisplayName())
    EndIf

    ; Anti-repetition (capture before cleanup)
    String npcName = ActiveStoryNPC.GetDisplayName()
    String eventSummary = ActiveStoryType + ": " + npcName + " -- " + ActiveNarration
    AddRecentStoryEvent(eventSummary)

    ; Store ref before cleanup clears it
    Actor arrivedNPC = ActiveStoryNPC
    Actor secondNPC = ActiveSecondNPC
    Bool isNpcToNpc = IsNPCToNPCType()

    ; Sandbox near arrival target (NPC-to-NPC lingers near second NPC, solo lingers near player)
    ObjectReference lingerTarget = Game.GetPlayer() as ObjectReference
    If isNpcToNpc && secondNPC != None
        lingerTarget = secondNPC as ObjectReference
    EndIf
    Bool challenge = GrievanceChallenge
    IntelEngine_Pair.Arrived(arrivedNPC, Self, Core)
    FinishArrivalWithLinger(arrivedNPC, lingerTarget)
    If challenge
        OfferFairFight(arrivedNPC, claimedGeneration)
    EndIf
EndFunction

Bool Function ChallengeStillFits(Actor rival, Actor player, IntelEngine_Arcs arcs, Int owner)
    If arcs == None || rival == None || DispatchGeneration != owner || IsActive || ArrivalHandling || !Core.IsStoryEngineEnabled()
        Return false
    EndIf
    If rival.IsDead() || rival.IsDisabled() || !rival.Is3DLoaded() || player.IsDead() || rival.IsHostileToActor(player)
        Return false
    EndIf
    If rival.GetParentCell() != player.GetParentCell() || rival.GetDistance(player) > 420.0 || !player.HasLOS(rival)
        Return false
    EndIf
    If Core.FindSlotByAgent(rival) >= 0 || IntelEngine.StoryPartyHeld(rival) || IntelEngine.QuestInvolves(rival) || rival.GetCurrentScene() != None
        Return false
    EndIf
    If StorageUtil.FormListFind(player, "Intel_StoryLingerActors", rival as Form) < 0 || arcs.Fighting(rival) || arcs.Fighting(player)
        Return false
    EndIf
    Return !rival.IsWeaponDrawn() && !player.IsWeaponDrawn() && !rival.IsInDialogueWithPlayer()
EndFunction

Function OfferFairFight(Actor rival, Int owner)
    ; The slot is already released. A missing line, an answer in conversation, or a changed scene retires the offer.
    IntelEngine_Arcs arcs = Quest.GetQuest("IntelEngine_ArcKeeper") as IntelEngine_Arcs
    IntelEngine_Quests quests = Quest.GetQuest("IntelEngine_QuestKeeper") as IntelEngine_Quests
    Actor player = Game.GetPlayer()
    If quests == None || !ChallengeStillFits(rival, player, arcs, owner)
        Return
    EndIf
    quests.WaitForTheirSay(rival, 18.0)
    Float since = IntelEngine.GetSecondsSinceNPCSpoke(rival)
    Float replied = IntelEngine.GetSecondsSinceNPCSpoke(player)
    If since < 0.0 || since > 45.0 || (replied >= 0.0 && replied < since) || !ChallengeStillFits(rival, player, arcs, owner)
        Return
    EndIf
    String answer = Core.ShowChoice(rival.GetDisplayName(), "A challenge", "Settle this with fists, or hear them out?", \
        "Hear them out", "Put up your fists", "", 20.0, rival)
    If answer == "Put up your fists" && ChallengeStillFits(rival, player, arcs, owner)
        arcs.BeginFight(0, rival)
    EndIf
EndFunction

; =============================================================================
; MESSAGE COURIER SYSTEM
; =============================================================================

Function HandleMessageDispatch(Actor senderNPC, String narration, String response, String taskOrigin = "Story engine")
    ; The dashboard's story form sends the same private post. Explicit
    ; DeliverMessage errands remain a separate player choice in NPCTasks.
    ; (Words the player has typed or read there go out as they are.)
    Int sent = SendStoryLetter(senderNPC, response, taskOrigin != "Director")
    If taskOrigin == "Director"
        If sent == 1
            Core.NotifyPlayer("A letter was left at a familiar front door.")
        ElseIf sent == 2
            Core.NotifyPlayer("A letter was left with an innkeeper.")
        ElseIf sent == 4
            Core.NotifyPlayer("A letter was entrusted to Skyrim's courier.")
        Else
            Core.NotifyPlayer("No letter sent. Check letter timing and available delivery routes.")
        EndIf
    EndIf
EndFunction

; inFull: the short words go out now, and the writer is asked for the whole letter (the DLL's LetterPen.h); the sheet has it by the
; time it is opened, or keeps the short ones.
Int Function SendStoryLetter(Actor writer, String response, Bool inFull = true)
    If !writer || writer.IsDead() || writer.IsDisabled()
        Return 0
    EndIf
    String body = ExtractJsonField(response, "msgContent")
    If body == ""
        Return 0
    EndIf
    String venue = ExtractJsonField(response, "destination")
    String hour = ExtractJsonField(response, "meetTime")
    Bool urgent = IntelEngine.IsUrgentMessage(body)
    ; One of a court stays in their hall, and whoever wants to see them comes there: a letter of theirs makes no appointment
    ; (a jarl who answers "meet me at the old watchtower at dawn" would have left the throne for it).
    If venue == "none" || (urgent && hour != "") || IntelEngine.IsHighStatusNPC(writer)
        venue = ""
    EndIf
    If venue == "" || hour == "none"
        hour = ""
    EndIf
    Int via = IntelEngine_Speech.PostStoryLetter(writer, body, venue, hour, urgent, None)
    String route = ""
    If via == 1
        route = "left a sealed letter at the front door for "
    ElseIf via == 2
        route = "left a sealed letter with the innkeeper for "
    ElseIf via == 3
        ; Let the game's courier service decide when to deliver. Never wake
        ; its actor or touch its packages, aliases, existing mail or globals.
        WICourierScript mail = Quest.GetQuest("WICourier") as WICourierScript
        Form page = Game.GetFormFromFile(0x0058E9, "IntelEngine.esp")
        If !mail || !page || !mail.pCourierContainer || !mail.pWICourierItemCount
            Return 0
        EndIf
        ObjectReference sheet = Game.GetPlayer().PlaceAtMe(page, 1, false, true)
        If !sheet
            Return 0
        EndIf
        via = IntelEngine_Speech.PostStoryLetter(writer, body, venue, hour, urgent, sheet)
        If via != 4
            sheet.Delete()
            Return 0
        EndIf
        mail.addRefToContainer(sheet)
        route = "sent a sealed letter by courier to "
    Else
        Return 0
    EndIf
    String who = Game.GetPlayer().GetDisplayName()
    Core.InjectFact(writer, route + who + ". Receipt unknown. What it said, in short: " + body)
    AddRecentStoryEvent("message: " + writer.GetDisplayName() + " -- " + route + who)
    If inFull
        IntelEngine_Speech.WriteLetterInFull(writer, ExtractJsonField(response, "narration"))
    EndIf
    Return via
EndFunction

Event OnInnPost(String eventName, String unused, Float number, Form sender)
    Actor keeper = sender as Actor
    Actor player = Game.GetPlayer()
    If !keeper || !player || Utility.IsInMenuMode() || keeper.GetParentCell() != player.GetParentCell()
        Return
    EndIf
    If keeper.IsInDialogueWithPlayer() || IntelEngine.IsNPCSpeechPending(keeper) || IntelEngine_Speech.ScriptedDialogueBusy() || IntelEngine_Speech.FloorBusy(keeper)
        Return
    EndIf
    Float distance = SkyrimNetApi.GetConfigFloat("game", "interaction.maxDistance", 1600.0)
    If keeper.GetDistance(player) > distance || !IntelEngine_Speech.CollectInnPost(keeper)
        Return
    EndIf
    ; Inventory confirmation comes first. Never reveal the contents to the room.
    If !IntelEngine_Speech.ScriptedDialogueBusy() && !IntelEngine_Speech.FloorBusy(keeper) && keeper.GetParentCell() == player.GetParentCell()
        ; (Everybody near reads a narration: "You just handed the player ..." was about whoever read it.)
        Core.SendTaskNarration(keeper, keeper.GetDisplayName() + " has just handed " + player.GetDisplayName() + " a sealed letter somebody left in their care, and mentions it briefly in their own words. They have not read it. No names, contents or invented details.", player)
    EndIf
EndEvent

Event OnAimPaper(String eventName, String title, Float number, Form sender)
    {A sheet of somebody who has something in hand of their own (OwnAims.h), into the pack of the one who carries it. The DLL
    is told whether it is there; its words are the DLL's (ArcBridge, BookOpened).}
    Actor bearer = sender as Actor
    Bool there = false
    Form page = Game.GetFormFromFile(0x0058E9 + (number as Int), "IntelEngine.esp")
    If bearer && page && title != "" && !bearer.IsDead()
        ObjectReference sheet = Game.GetPlayer().PlaceAtMe(page, 1, false, true)
        If sheet
            If sheet.SetDisplayName(title, true)
                bearer.AddItem(sheet, 1, true)
                there = true
            Else
                sheet.Delete()
            EndIf
        EndIf
    EndIf
    IntelEngine_Speech.AimPaperPut(title, there)
EndEvent

Event OnCallerWord(String eventName, String unused, Float number, Form sender)
    {Somebody came to the player's house while the player was out, and this person opened: at home they say so, once. The DLL
    chooses who, what and when (HouseholdRuntime.inl) and sends this again later when the moment has passed.}
    Actor teller = sender as Actor
    Actor player = Game.GetPlayer()
    If !teller || !player || Utility.IsInMenuMode() || Core.ChoiceOpen() || teller.IsInDialogueWithPlayer() || IntelEngine.IsNPCSpeechPending(teller)
        Return
    EndIf
    String word = IntelEngine_Speech.CallerToTell(teller)
    If word == ""
        Return
    EndIf
    Core.SendTaskNarration(teller, word, player)
    IntelEngine_Speech.NoteLineAsked(teller)   ; (on its way: no greeting of somebody else's on top of it)
    ; Theirs to remember once it was really said: a line can fail to come.
    String told = ""
    Int looks = 0
    While told == "" && looks < 60
        Utility.Wait(1.0)
        looks += 1
        told = IntelEngine_Speech.CallerTold(teller)
    EndWhile
    Core.InjectFact(teller, told)
EndEvent

Function DebugRulerLetter(String factionId, String why, String otherId = "")
    {Test hook: the leader of that faction writes now, about "risen", "left", "foe", "war" or "peace" (RulerMail.h).}
    Debug.Trace("IntelEngine: DebugRulerLetter: " + IntelEngine_Speech.DebugRulerLetter(factionId, why, otherId))
EndFunction

Function DebugCameBy(Actor visitor, String words = "")
    {Test hook: as if this person had called an hour ago at a house of the player's, and somebody in there had opened. words: what
    they want help with ("": a friendly call, or what the engine has on record). Go home, or stay there: it is said once nobody talks.}
    Debug.Trace("IntelEngine: StoryEngine: test: " + IntelEngine_Speech.DebugCameBy(visitor, words))
EndFunction

Event OnPostMeeting(String eventName, String details, Float number, Form sender)
    Actor writer = sender as Actor
    ; Sent exactly once by the book reader. Let the book close before a choice.
    Utility.Wait(0.2)
    If !writer || writer.IsDead() || writer.IsDisabled() || !Schedule || !Core.IsStoryEngineEnabled()
        Return
    EndIf
    String venue = ExtractJsonField(details, "destination")
    String hour = ExtractJsonField(details, "meetTime")
    If hour == ""
        hour = "evening"
    EndIf
    If venue != ""
        Schedule.ScheduleMeeting(writer, venue, hour)
    EndIf
EndEvent

; Next release: the leader of a faction writes about something that has happened between them and the player (RulerMailBridge.cpp
; has chosen it and has the words; it hears from the post itself whether the letter went out).
Event OnRulerLetter(String eventName, String details, Float number, Form sender)
    Actor writer = sender as Actor
    If writer && TypeMessageEnabled && Core.IsStoryEngineEnabled()
        If SendStoryLetter(writer, details) == 0
            Core.DebugMsg("Politics: the letter of " + writer.GetDisplayName() + " waits for the post")
        EndIf
    EndIf
EndEvent

; Keep the arrival handlers for a courier already travelling in an older save.
Bool Function DeliverPersonalLetter(Actor senderNPC, Actor messenger, String body)
    Actor player = Game.GetPlayer()
    If senderNPC == None || senderNPC == messenger || body == "" || LivingWorldLevel <= 0 || IntelEngine.ArcReachOf(senderNPC) < 1
        Return false
    EndIf
    If !messenger.Is3DLoaded() || messenger.IsInCombat() || messenger.GetDistance(player) > 850.0 || !messenger.HasLOS(player)
        Return false
    EndIf
    Form page = Game.GetFormFromFile(0x0058E9, "IntelEngine.esp")
    If page == None
        Return false
    EndIf
    String title = IntelEngine_Speech.StampCourierLetter(senderNPC, body)
    If title == ""
        Return false
    EndIf
    ObjectReference letter = player.PlaceAtMe(page, 1, false, true)
    If letter == None
        Return false
    EndIf
    If !letter.SetDisplayName(title, true)
        letter.Delete()
        Return false
    EndIf
    player.AddItem(letter, 1, false)
    Return true
EndFunction

Function OnMessageArrived()
    ; The messenger is kept in a local. The calls below hand over to other scripts, and ActiveStoryNPC is
    ; a property anyone can clear or replace meanwhile (IsActive is already off for a message that has
    ; arrived): the rest of the delivery then ran on None, or on the next story's NPC.
    Actor messenger = ActiveStoryNPC
    If messenger == None
        CleanupStoryDispatch()
        return
    EndIf
    String senderName = StorageUtil.GetStringValue(messenger, "Intel_MessageSender")
    Actor senderNPC = StorageUtil.GetFormValue(messenger, "Intel_MessageSenderActor") as Actor
    String msgContent = StorageUtil.GetStringValue(messenger, "Intel_MessageContent")
    String msgDest = StorageUtil.GetStringValue(messenger, "Intel_MessageDest")
    String meetTime = StorageUtil.GetStringValue(messenger, "Intel_MessageTime")
    StorageUtil.UnsetFormValue(messenger, "Intel_MessageSenderActor")

    ; Narration
    String fullNarration = ""
    Bool written = DeliverPersonalLetter(senderNPC, messenger, msgContent)
    If written
        fullNarration = OnRecordBefore(messenger, "hands over a letter from " + senderName + ". Identify the sender and leave the words for the recipient to read.")
    ElseIf senderName != "" && senderName != messenger.GetDisplayName()
        fullNarration = OnRecordBefore(messenger, "delivered a message from " + senderName + ": " + msgContent)
    Else
        fullNarration = ActiveNarration
    EndIf
    If !SaidAhead(messenger)
        AskLine(messenger, fullNarration)
    EndIf
    String messageSource = senderName
    If messageSource == ""
        messageSource = messenger.GetDisplayName()
    EndIf
    Core.SendStoryEvent("intel_story", messenger, Game.GetPlayer(), messenger.GetDisplayName() + " completed delivery of a message from " + messageSource + " to " + Game.GetPlayer().GetDisplayName())

    ; The messenger passed the travel-time rejection checks; record the delivery plan.
    String playerName = Game.GetPlayer().GetDisplayName()
    String messengerName = messenger.GetDisplayName()
    If senderNPC != None && senderNPC != messenger
        Core.InjectFact(senderNPC, "asked " + messengerName + " to deliver a message to " + playerName + ": " + msgContent)
        If written
            Core.InjectFact(messenger, "handed " + playerName + " a letter from " + senderName)
        Else
            Core.InjectFact(messenger, "was sent by " + senderName + " to deliver a message to " + playerName + ": " + msgContent)
        EndIf
    ElseIf senderNPC == messenger
        Core.InjectFact(messenger, "set out to deliver a message to " + playerName + ": " + msgContent)
    EndIf

    ; Safety net: if msgContent conveys urgency but meetTime is set, the LLM
    ; contradicted itself (e.g., "needs you immediately" + meetTime="afternoon").
    ; Drop the meeting — treat as plain message so narration and schedule don't clash.
    If msgDest != "" && meetTime != ""
        If IntelEngine.IsUrgentMessage(msgContent)
            Core.DebugMsg("Story message: urgency in msgContent conflicts with meetTime '" + meetTime + "' -- dropping meeting, treating as plain message")
            msgDest = ""
            meetTime = ""
        EndIf
    EndIf

    ; Schedule meeting on SENDER if destination provided
    If msgDest != "" && Schedule != None
        Actor senderForMeeting = None
        If senderName != ""
            senderForMeeting = IntelEngine.FindNPCByName(senderName)
        EndIf
        If senderForMeeting != None
            String timeCondition = meetTime
            If timeCondition == ""
                timeCondition = "evening"
            EndIf
            Schedule.ScheduleMeeting(senderForMeeting, msgDest, timeCondition)
        EndIf
    EndIf

    ; Anti-repetition
    AddRecentStoryEvent("message: " + messengerName + " -- " + fullNarration)

    FinishArrivalWithLinger(messenger, Game.GetPlayer() as ObjectReference)
EndFunction

; =============================================================================
; AMBUSH + STALKER SYSTEM
; =============================================================================

Function HandleAmbushStalkerDispatch(Actor npc, String narration, String response, String storyType, String taskOrigin = "Story engine")
    String senderName = ExtractJsonField(response, "sender")
    String senderDisplay = ""
    String playerName = Game.GetPlayer().GetDisplayName()
    String ordered = storyType

    ; Ambush variety: 50% stealth (stalk package) vs 50% charge (sprint + attack)
    If storyType == "ambush"
        If Utility.RandomInt(0, 1) == 1
            storyType = "ambush_charge"
            Core.DebugMsg("Story [ambush]: " + npc.GetDisplayName() + " choosing aggressive charge approach")
        Else
            Core.DebugMsg("Story [ambush]: " + npc.GetDisplayName() + " choosing stealthy approach")
        EndIf
    EndIf

    ActiveStoryType = storyType
    Int claimedGeneration = DispatchGeneration + 1
    DispatchToTarget(npc, Game.GetPlayer(), narration, "story", taskOrigin)
    If !StillOwns(npc, claimedGeneration, storyType)
        return
    EndIf

    ; Stalkers start in sneak immediately (stalk package, phase 1).
    ; Ambush stealth starts in phase 0 (jog normally), enters sneak at 2000 units.
    If storyType == "stalker"
        StorageUtil.SetIntValue(npc, "Intel_SneakPhase", 1)
        ReapplyTravelPackage(npc)
        Core.DebugMsg("Story [stalker]: " + npc.GetDisplayName() + " dispatched with stalk package")
    ElseIf storyType == "ambush"
        StorageUtil.SetIntValue(npc, "Intel_SneakPhase", 0)
        Core.DebugMsg("Story [ambush]: " + npc.GetDisplayName() + " dispatched (jog → sneak at 2000u)")
    EndIf

    ; Track sneak start time for timeout (stealth ambush and stalker only)
    If storyType == "ambush" || storyType == "stalker"
        StorageUtil.SetFloatValue(npc, "Intel_SneakStartTime", Utility.GetCurrentRealTime())
    EndIf

    ; (4.3: all three once they are on their way. They were written before the trip was tried: refused, a memory stayed
    ; of an ambush nobody had laid, and of a leader who had ordered it.)
    ; 1. Inject motivation as persistent memory (SkyrimNet sees this in bio)
    Core.SendPersistentMemory(npc, npc, npc.GetDisplayName() + " " + narration)

    ; 2. Inject narration as current-state fact (includes WHO and WHY from LLM)
    Core.InjectFact(npc, narration)

    ; 3. Inject fact on sender (who ordered/encouraged this)
    If senderName != ""
        Int[] ids = IntelEngine.GetFactionLeaderFormIds(senderName)
        If ids.Length > 0
            senderDisplay = IntelEngine.GetFactionDisplayName(senderName)
            If senderDisplay == ""
                senderDisplay = senderName
            EndIf
            Int i = 0
            While i < ids.Length
                Actor leader = Game.GetFormEx(ids[i]) as Actor
                If leader != None
                    If ordered == "ambush"
                        Core.InjectFact(leader, senderDisplay + " sent " + npc.GetDisplayName() + " to ambush " + playerName)
                    Else
                        Core.InjectFact(leader, senderDisplay + " encouraged " + npc.GetDisplayName() + " to follow " + playerName)
                    EndIf
                EndIf
                i += 1
            EndWhile
        Else
            Actor senderNPC = IntelEngine.FindNPCByName(senderName)
            If senderNPC != None
                If ordered == "ambush"
                    Core.InjectFact(senderNPC, "sent " + npc.GetDisplayName() + " to ambush " + playerName)
                Else
                    Core.InjectFact(senderNPC, "encouraged " + npc.GetDisplayName() + " to follow " + playerName)
                EndIf
            EndIf
        EndIf
    EndIf
EndFunction

Bool _pursuitCame = false     ; the last one asked for did attack

Bool Function PursuitComes(String test = "")
    {4.4: people who come after the player for something the player did in a quest of the game or of another mod (Pursuits.h, docs/PURSUITS.md).
    Asked where a hostile faction had nobody to send: the same moments, places and rests, and the same handler. test: a cause by its id.}
    Actor player = Game.GetPlayer()
    String party = IntelEngine_Arcs.PursuitDue(StorageUtil.GetStringValue(player, "Intel_Pursuits"), test)
    If party == ""
        Return false
    EndIf
    Float lookedAt = LastStoryTickTime
    LastStoryTickTime = Utility.GetCurrentGameTime()
    String side = ExtractJsonField(party, "ambushFaction")
    _pursuitCame = false
    HandleFactionAmbushDispatch(IntelEngine_Arcs.PursuitWhy(side, player.GetDisplayName()), party, true)
    If _pursuitCame
        StorageUtil.SetStringValue(player, "Intel_Pursuits", IntelEngine_Arcs.PursuitKept(StorageUtil.GetStringValue(player, "Intel_Pursuits"), side, false))
        IntelEngine.FactionPatrolSent()
        Return true
    EndIf
    LastStoryTickTime = lookedAt
    Return false
EndFunction

Function HandleFactionAmbushDispatch(String narration, String response, Bool pursuit = false)
    {Faction group ambush — spawn 3-7 hostile soldiers from a faction near the player. pursuit: from PursuitComes and nobody else.}
    ; Politics switched off means nothing political happens: this ran on (a battle set before the switch, a
    ; skirmish, an ambush of a faction's men) and people met soldiers and assassins "with politics off".
    If !IntelEngine.IsPoliticsEnabled()
        Core.DebugMsg("Story DM: no faction ambush: politics is switched off")
        return
    EndIf
    String factionId = ExtractJsonField(response, "ambushFaction")
    String countStr = ExtractJsonField(response, "ambushCount")

    If factionId == ""
        Core.DebugMsg("Story [faction_ambush]: missing ambushFaction")
        return
    EndIf

    ; The list the model picks from also names the enemies of the player's friends (it serves the faction
    ; quests too), and nothing held the model to the rule that only a faction hostile to the player sends
    ; a patrol after them. A made-up faction id reads as standing 0 and stops here as well.
    ; (Whoever comes for something the player did in a quest is no faction of the politics and has no standing. Only PursuitComes sends
    ; them, whose DLL has just found their cause to hold: the name written into an answer of the model sends nobody.)
    If (StringUtil.Find(factionId, "pursuit:") == 0) != pursuit
        Core.DebugMsg("Story [faction_ambush]: '" + factionId + "' is not sent this way")
        return
    EndIf
    Int ambushStanding = -100
    If !pursuit
        ambushStanding = IntelEngine.GetPlayerFactionStanding(factionId)
    EndIf
    If ambushStanding > -40
        Core.DebugMsg("Story [faction_ambush]: " + factionId + " is not hostile to the player (standing " + ambushStanding + "), skipping")
        return
    EndIf

    Int count = countStr as Int
    If count < 1
        count = 1
    ElseIf count < 3 && !pursuit
        count = 3
    ElseIf count > 7
        count = 7
    EndIf
    ; Size follows hostility, as the prompt asks: a small party until the feud is deep.
    If ambushStanding > -60 && count > 4
        count = 4
    EndIf

    ; Guard: don't overlap with active battle, existing faction ambush, or manifestation
    If IntelEngine.IsBattleActive()
        Core.DebugMsg("Story [faction_ambush]: battle active, skipping")
        return
    EndIf
    If FactionAmbushActive
        Core.DebugMsg("Story [faction_ambush]: previous ambush still active, skipping")
        return
    EndIf
    If Core.Battle != None && Core.Battle.ManifestActive
        Core.DebugMsg("Story [faction_ambush]: manifestation active, skipping")
        return
    EndIf

    Actor player = Game.GetPlayer()

    ; Where they come from: out of doors, not in or by a town or a house, from a spot the player does not see and
    ; that can be walked from, some forty paces off. (They used to be put ten to fifteen paces behind the player,
    ; wherever the player was: in a tavern, in their own house, in the middle of a village.) No such spot here and
    ; now: no ambush here and now.
    String from = IntelEngine.BattlePickAmbush(player)
    If IntelEngine.StoryResponseGetField(from, "ok") != "true"
        Core.DebugMsg("Story [faction_ambush]: not here (" + IntelEngine.StoryResponseGetField(from, "reason") + ")")
        return
    EndIf
    ObjectReference spawnMarker = None
    Form xmarkerBase = Game.GetFormFromFile(0x0000003B, "Skyrim.esm")
    If xmarkerBase
        spawnMarker = player.PlaceAtMe(xmarkerBase)
    EndIf
    If spawnMarker == None
        Core.DebugMsg("Story [faction_ambush]: no marker to make them at")
        return
    EndIf
    spawnMarker.SetPosition(IntelEngine.StoryResponseGetField(from, "x") as Float, IntelEngine.StoryResponseGetField(from, "y") as Float, \
        IntelEngine.StoryResponseGetField(from, "z") as Float)
    ObjectReference spawnAt = spawnMarker

    ; Spawn soldiers — C++ handles leveled list resolution + crime faction removal (no bounty)
    Actor[] soldiers = IntelEngine.SpawnBattleSoldiers(factionId + ":" + count, spawnAt)
    If spawnMarker
        spawnMarker.DisableNoWait()
        spawnMarker.Delete()
    EndIf
    If soldiers.Length == 0
        Core.DebugMsg("Story [faction_ambush]: no soldiers spawned for " + factionId)
        return
    EndIf

    ; Crime factions already removed by C++ SpawnBattleSoldiers — no bounty for killing any spawned soldiers

    FactionAmbushActors = new Actor[7]
    FactionAmbushCount = 0

    Int i = 0
    While i < soldiers.Length
        If soldiers[i] != None && FactionAmbushCount < 7
            ; A step apart from each other, where they were made
            soldiers[i].MoveTo(soldiers[i], Utility.RandomFloat(-160.0, 160.0), Utility.RandomFloat(-160.0, 160.0), 0.0)
            soldiers[i].SetActorValue("Confidence", 4)
            soldiers[i].SetActorValue("Aggression", 1)  ; Aggressive (not Very Aggressive — won't attack civilians)
            FactionAmbushActors[FactionAmbushCount] = soldiers[i]
            FactionAmbushCount += 1
        EndIf
        i += 1
    EndWhile

    If FactionAmbushCount == 0
        Core.DebugMsg("Story [faction_ambush]: all soldiers None after spawn")
        return
    EndIf

    ; Marked active here, before the waits below. It used to be set at the very end: a second ambush (or a
    ; political skirmish) admitted in those seconds replaced the list, and the first group was never
    ; removed. The tick request makes sure the cleanup check runs at all when nothing else is going on.
    FactionAmbushActive = true
    FactionAmbushEnding = false
    FactionAmbushStartTime = Utility.GetCurrentRealTime()
    StorageUtil.SetStringValue(player, "Intel_FactionAmbushFaction", factionId)
    Core.RequestTick(MONITOR_INTERVAL)

    String factionName = IntelEngine.GetFactionDisplayName(factionId)

    ; They come running from where they were made; the player is told when they are on their way.
    Utility.Wait(1.5 + Utility.RandomFloat(0.0, 1.0))
    If pursuit && !IntelEngine_Arcs.PursuitStands(factionId)
        SendFactionAmbushOff(factionId)      ; (nobody was told of them, and nothing is written of a fight there was not)
        return
    EndIf
    Debug.Notification(IntelEngine.L("Something feels wrong..."))
    Utility.Wait(1.0)
    If pursuit && !IntelEngine_Arcs.PursuitStands(factionId)
        SendFactionAmbushOff(factionId)
        return
    EndIf
    Debug.Notification(IntelEngine.L(IntelEngine.BattleSay("ambush", factionId)))
    If pursuit
        Debug.Notification(IntelEngine.L(IntelEngine_Arcs.PursuitWhy(factionId, "")))      ; what for
    EndIf

    ; Stagger combat starts for natural feel
    i = 0
    While i < FactionAmbushCount
        If FactionAmbushActors[i] != None
            FactionAmbushActors[i].StartCombat(player)
            Utility.Wait(Utility.RandomFloat(0.3, 0.6))
        EndIf
        i += 1
    EndWhile

    If pursuit
        _pursuitCame = true
        Core.SendPersistentMemory(player, None, narration)      ; whoever is with the player knows it from now on
    EndIf
    AddRecentStoryEvent("faction_ambush: " + factionName + " (" + FactionAmbushCount + " soldiers) -- " + narration)

    Core.DebugMsg("Story [faction_ambush]: " + FactionAmbushCount + " " + factionName + " soldiers spawned")
EndFunction

Function CheckFactionAmbushCleanup()
    {Monitor faction ambush actors — cleanup when all dead or timeout elapsed.}
    If !FactionAmbushActive
        return
    EndIf
    If FactionAmbushEnding
        RemoveFactionAmbushActors()
        return
    EndIf

    Float elapsed = Utility.GetCurrentRealTime() - FactionAmbushStartTime
    Bool allDead = true
    Int deadCount = 0
    Int i = 0
    While i < FactionAmbushCount
        If FactionAmbushActors[i] != None
            If FactionAmbushActors[i].IsDead()
                deadCount += 1
            Else
                allDead = false
            EndIf
        EndIf
        i += 1
    EndWhile

    ; Cleanup when all dead, or soft timeout (out of combat), or hard timeout
    Bool timeoutReady = elapsed >= FACTION_AMBUSH_CLEANUP_TIMEOUT && !Game.GetPlayer().IsInCombat()
    Bool hardTimeout = elapsed >= FACTION_AMBUSH_HARD_TIMEOUT
    If allDead || timeoutReady || hardTimeout
        ; Standing: worsens the AMBUSH faction's view of the player (they failed to kill you).
        ; The player defended themselves — no penalty for the player.
        ; If player killed some soldiers, the faction respects/fears them less.
        String ambushFactionId = StorageUtil.GetStringValue(Game.GetPlayer(), "Intel_FactionAmbushFaction")
        If ambushFactionId != ""
            If deadCount > 0
                If StringUtil.Find(ambushFactionId, "pursuit:") == 0
                    ; (They come for one matter. Whoever sent them counts those who did not come back, and gives it up in the end. Every one
                    ; of them seen dead: somebody the game no longer has is not known to be.)
                    If deadCount == FactionAmbushCount
                        StorageUtil.SetStringValue(Game.GetPlayer(), "Intel_Pursuits", IntelEngine_Arcs.PursuitKept(StorageUtil.GetStringValue(Game.GetPlayer(), "Intel_Pursuits"), ambushFactionId, true))
                        AddRecentStoryEvent("faction_ambush: " + IntelEngine.GetFactionDisplayName(ambushFactionId) + " -- none of them came back")
                    EndIf
                Else
                    ; Faction sees player as a threat — their standing with player worsens
                    Int factionPenalty = deadCount * -2
                    IntelEngine.AdjustPlayerFactionStanding(ambushFactionId, factionPenalty)
                    Core.DebugMsg("Story [faction_ambush]: " + ambushFactionId + " standing " + factionPenalty + " (killed " + deadCount + " soldiers)")
                EndIf
            EndIf
            StorageUtil.UnsetStringValue(Game.GetPlayer(), "Intel_FactionAmbushFaction")
        EndIf

        Core.DebugMsg("Story [faction_ambush]: cleanup (" + FactionAmbushCount + " actors, allDead=" + allDead + ", elapsed=" + elapsed as Int + "s)")
        SendFactionAmbushOff(ambushFactionId)
    EndIf
EndFunction

Function SendFactionAmbushOff(String side)
    {The ambush is over, or did not begin: whoever of them lives puts the weapons away and walks off.}
    StorageUtil.UnsetStringValue(Game.GetPlayer(), "Intel_FactionAmbushFaction")
    ; The living are called off now. Nobody is removed in front of the player any more: all of them,
    ; dead and living, used to be disabled and deleted on the spot, so the bodies vanished the moment
    ; the last soldier fell (before they could be searched) and survivors blinked out of the scene.
    ; RemoveFactionAmbushActors takes each one away once the game no longer holds their body. Until then the
    ; living do not stand about where they fought: they put their weapons away and walk off, toward where
    ; their faction is at home (Core.SendOff; they used to be switched off where they stood once the player
    ; looked away, which is what must never be done to a body the game holds).
    Int i = 0
    ObjectReference wayOff = None
    Bool wayAsked = false
    While i < FactionAmbushCount
        If FactionAmbushActors[i] != None && !FactionAmbushActors[i].IsDead()
            FactionAmbushActors[i].SetActorValue("Aggression", 0)
            FactionAmbushActors[i].StopCombat()
            If !wayAsked
                wayAsked = true
                wayOff = Core.WayOut(FactionAmbushActors[i], side)
            EndIf
            Core.SendOff(FactionAmbushActors[i], wayOff)
        EndIf
        i += 1
    EndWhile
    FactionAmbushEnding = true
    FactionAmbushEndingSince = Utility.GetCurrentRealTime()
    RemoveFactionAmbushActors()
EndFunction

Function RemoveFactionAmbushActors()
    {Second half of the ambush cleanup: Disable+Delete every soldier (dead and living, so no hostile actor
    and no body is left in the save), each one as soon as the game no longer holds its body (Core.RemoveUnloaded:
    it has walked out of the loaded ground, or the player has left). Never a body that is in the game, however
    far off or unseen: that crashed the game on a big mod list (see Core, "People the mod made"). It used to be
    done from 3,000 units when out of view, and to everybody still there after FACTION_AMBUSH_ENDING_MAX real
    seconds. After that time whoever is left is handed to Core's list, which takes them away the same way, and
    the next ambush is not held up by a body the player stays beside.}
    Float waited = Utility.GetCurrentRealTime() - FactionAmbushEndingSince
    If waited < 0.0
        ; a stamp from an earlier game session (real time starts again at every launch)
        FactionAmbushEndingSince = Utility.GetCurrentRealTime()
        waited = 0.0
    EndIf
    Bool removeAll = waited >= FACTION_AMBUSH_ENDING_MAX
    Int left = 0
    Int i = 0
    While i < FactionAmbushCount
        Actor soldier = FactionAmbushActors[i]
        If soldier != None
            If Core.RemoveUnloaded(soldier)
                FactionAmbushActors[i] = None
            ElseIf removeAll && Core.LeaveWhenGone(soldier)
                FactionAmbushActors[i] = None
            Else
                left += 1
            EndIf
        EndIf
        i += 1
    EndWhile
    If left == 0
        FactionAmbushCount = 0
        FactionAmbushActive = false
        FactionAmbushEnding = false
        Core.DebugMsg("Story [faction_ambush]: all actors removed (or left to Core's list of those still in the game)")
    EndIf
EndFunction

Function OnAmbushConfront(Bool latched = false)
    {The ambusher shows themselves. latched: called from inside the arrival, which has its latch on already; the other
    looks (close enough, noticed while sneaking) take it here, so that one ambush is one confrontation.}
    If !latched
        If !IsActive || ActiveStoryNPC == None || ArrivalHandling
            Return
        EndIf
        ArrivalHandling = true
    EndIf
    Actor claimedNPC = ActiveStoryNPC
    Int claimedGeneration = DispatchGeneration
    String claimedType = ActiveStoryType
    If ActiveStoryNPC.IsSneaking()
        ActiveStoryNPC.StartSneaking()
    EndIf

    ; Replace current-state fact with confrontation fact
    Core.InjectFact(ActiveStoryNPC, "confronted " + Game.GetPlayer().GetDisplayName() + " with weapon drawn, ready to attack")

    ; Narrate confrontation -- triggers SkyrimNet dialogue with hostile context
    Core.SendTaskNarration(ActiveStoryNPC, ActiveNarration, Game.GetPlayer())
    IntelEngine_Speech.NoteLineAsked(ActiveStoryNPC)   ; (on its way: no greeting of somebody else's on top of it)
    Utility.Wait(1.5)
    If !StillOwns(claimedNPC, claimedGeneration, claimedType, true)
        return
    EndIf

    ; Make essential so they bleedout instead of dying -- gives yield a chance to fire
    RememberCombatValues(ActiveStoryNPC)
    ActiveStoryNPC.GetActorBase().SetEssential(true)

    ; Start combat -- NPC commits to the fight
    ActiveStoryNPC.SetActorValue("Confidence", 4)
    ActiveStoryNPC.StartCombat(Game.GetPlayer())

    ; Transition to combat monitoring (DON'T cleanup yet -- monitor for yield)
    ActiveStoryType = "ambush_combat"
    StorageUtil.SetFloatValue(ActiveStoryNPC, "Intel_CombatStartTime", Utility.GetCurrentRealTime())
    AddRecentStoryEvent("ambush: " + ActiveStoryNPC.GetDisplayName() + " -- " + ActiveNarration)
EndFunction

Function CheckAmbushCombat()
    {Monitor ambush combat: yield when NPC health drops below threshold.}
    If ActiveStoryType != "ambush_combat" || ActiveStoryNPC == None
        return
    EndIf

    ; Timeout: if combat runs too long AND player is far away (bugged state), force end
    Float combatStart = StorageUtil.GetFloatValue(ActiveStoryNPC, "Intel_CombatStartTime", 0.0)
    If combatStart > 0.0 && (Utility.GetCurrentRealTime() - combatStart) > SNEAK_TIMEOUT_SECONDS && Core.ShouldReleaseLinger(ActiveStoryNPC)
        Core.DebugMsg("Story [ambush_combat]: " + ActiveStoryNPC.GetDisplayName() + " combat timed out - forcing end")
        RestoreEssentialAfterAmbush(ActiveStoryNPC)
        ActiveStoryNPC.StopCombat()
        ActiveStoryNPC.StopCombatAlarm()
        ActiveStoryNPC.SetActorValue("Aggression", 0)
        ActiveStoryNPC.SetActorValue("Confidence", 2)
        StorageUtil.UnsetFloatValue(ActiveStoryNPC, "Intel_CombatStartTime")
        Actor endedNPC = ActiveStoryNPC
        FinishArrivalWithLinger(endedNPC, Game.GetPlayer() as ObjectReference)
        return
    EndIf

    If ActiveStoryNPC.IsDead()
        RestoreEssentialAfterAmbush(ActiveStoryNPC)
        Int slot = Core.FindSlotByAgent(ActiveStoryNPC)
        If slot >= 0
            Core.ClearSlot(slot)
        EndIf
        CleanupStoryDispatch()
        return
    EndIf

    ; Bleedout = essential NPC hit 0 HP -- this is the yield trigger
    If ActiveStoryNPC.IsBleedingOut()
        OnAmbushYield()
        return
    EndIf

    If !ActiveStoryNPC.IsInCombat()
        ; Combat ended naturally (player ran away, guards intervened, etc.)
        RestoreEssentialAfterAmbush(ActiveStoryNPC)
        ActiveStoryNPC.SetActorValue("Aggression", 0)
        ActiveStoryNPC.SetActorValue("Confidence", 2)
        Actor endedNPC = ActiveStoryNPC
        FinishArrivalWithLinger(endedNPC, Game.GetPlayer() as ObjectReference)
        return
    EndIf
EndFunction

Function OnAmbushYield()
    {Ambusher is beaten down and yields -- stops combat, linger for dialogue.}
    String playerName = Game.GetPlayer().GetDisplayName()

    ; Remove essential -- player can now kill them if they choose
    RestoreEssentialAfterAmbush(ActiveStoryNPC)

    ; Stop fighting
    ActiveStoryNPC.StopCombat()
    ActiveStoryNPC.StopCombatAlarm()
    ActiveStoryNPC.SetActorValue("Aggression", 0)
    ActiveStoryNPC.SetActorValue("Confidence", 1)

    ; Restore health so they can stand up from bleedout
    ActiveStoryNPC.RestoreActorValue("Health", 50.0)

    ; Inject yield fact -- SkyrimNet sees this and generates begging/reasoning dialogue
    Core.InjectFact(ActiveStoryNPC, "yielded to " + playerName + " in combat")

    ; Narrate the yield -- triggers SkyrimNet dialogue
    Core.SendTaskNarration(ActiveStoryNPC, "stopped fighting and yielded to " + playerName, Game.GetPlayer())

    Core.DebugMsg("Story [ambush]: " + ActiveStoryNPC.GetDisplayName() + " yielded at " + (ActiveStoryNPC.GetActorValuePercentage("Health") * 100.0) + "% health")

    ; Save ref, then sandbox + linger for post-combat dialogue
    Actor yieldedNPC = ActiveStoryNPC
    FinishArrivalWithLinger(yieldedNPC, Game.GetPlayer() as ObjectReference)
EndFunction

Function OnStalkerDetected(Bool cameForward = false)
    {Stalker detected by player (or, a tale's, come forward on their own): stop sneaking, narrate, linger for dialogue.
    No flee phase — TranslateTo ignores navmesh and breaks immersion.}
    If !IsActive || ActiveStoryNPC == None || ArrivalHandling
        Return
    EndIf
    ; Latched before anything that takes time (as OnStoryNPCArrived does): the arrival event and the three-second poll
    ; both came here for one man, who then remembered both that he had come forward and that he had been caught (Amren,
    ; test game, 2026-12-23).
    ArrivalHandling = true
    String playerName = Game.GetPlayer().GetDisplayName()
    String npcName = ActiveStoryNPC.GetDisplayName()

    ; Exit sneak: toggle state off + force animation event so the NPC stands up
    If ActiveStoryNPC.IsSneaking()
        ActiveStoryNPC.StartSneaking()
    EndIf
    Debug.SendAnimationEvent(ActiveStoryNPC, "sneakStop")

    ; Caught fact for SkyrimNet dialogue context (flustered/embarrassed)
    Bool forTwo = OfTheHeart(ActiveStoryNPC)
    StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_ArcStalk")
    StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_ArcStalkCaught")
    ActorUtil.RemovePackageOverride(ActiveStoryNPC, Core.TravelPackage_Walk)
    If cameForward
        Core.InjectFact(ActiveStoryNPC, "had been following " + playerName + " at a distance, and has now come forward to speak")
    Else
        Core.InjectFact(ActiveStoryNPC, "was caught secretly following " + playerName)
    EndIf
    GiveLine(ActiveStoryNPC, OnRecordBefore(ActiveStoryNPC, ActiveNarration), forTwo)
    ; Their line is on its way. It was not said so here, and two seconds later a greeting of somebody else's went out
    ; on top of it (Carlotta's over Mikael's, 2026-12-12): SkyrimNet looked for somebody to follow her remark up and
    ; picked Mikael, who said his piece a second time.
    IntelEngine_Speech.NoteLineAsked(ActiveStoryNPC)

    ; Distinct post-detection outcome; narration above remains the dialogue driver.
    If cameForward
        Core.SendStoryEvent("intel_story", ActiveStoryNPC, Game.GetPlayer(), npcName + " came forward to speak to " + playerName + " after following at a distance")
        AddRecentStoryEvent("stalker: " + npcName + " -- came forward")
    Else
        Core.SendStoryEvent("intel_story", ActiveStoryNPC, Game.GetPlayer(), npcName + " ended the pursuit after " + playerName + " noticed them")
        AddRecentStoryEvent("stalker: " + npcName + " -- caught")
    EndIf

    ; Save ref before cleanup clears it
    Actor caughtNPC = ActiveStoryNPC

    ; Same arrival pattern as every other type: sandbox + linger + release when player walks away
    FinishArrivalWithLinger(caughtNPC, Game.GetPlayer() as ObjectReference)

    Core.DebugMsg("Story [stalker]: " + npcName + " lingering for conversation, came forward=" + cameForward)
EndFunction

; =============================================================================
; QUEST SYSTEM
; =============================================================================

Function HandleQuestDispatch(Actor npc, String narration, String response, Bool fromDirector = false, String taskOrigin = "Story engine")
    _questRefusal = ""
    If QuestActive
        RefuseQuest("Story DM: quest rejected -- one already active")
        return
    EndIf

    String senderName = ExtractJsonField(response, "sender")
    String msgContent = ExtractJsonField(response, "msgContent")
    String questLocationStr = ExtractJsonField(response, "questLocation")
    String enemyType = ExtractJsonField(response, "enemyType")

    ; Extract sub-type fields (default to "combat" for backward compatibility)
    String questSubTypeStr = ExtractJsonField(response, "questSubType")
    String victimName = ExtractJsonField(response, "victimName")
    String itemDesc = ExtractJsonField(response, "itemDesc")
    String itemName = ExtractJsonField(response, "itemName")
    String alliedFaction = ExtractJsonField(response, "alliedFaction")
    String suggestedEnemy = ExtractJsonField(response, "enemyFaction")
    If questSubTypeStr == ""
        questSubTypeStr = "combat"
    EndIf
    ; A rescue is a story of the town about someone held at a place near it, written and run by the story engine
    ; (IntelEngine_Arcs: taken out of sight, bound at the heart of the place, freed by reaching them, home on their own
    ; feet), or nothing at all. The rescue of 3.8 below runs at the Classic level, where the old one teleported the
    ; victim in view, beat them into bleedout, and left a hostage nobody could find ("after clearing it out, I can't
    ; find the hostage anywhere"; "the location is inaccessible"). Above Classic it still runs for what a story of
    ; the town cannot be: a faction's rescue (one of its people held by its enemy's soldiers, its standing the reward;
    ; the victim is chosen out of the player's sight) and one asked for on the dashboard's Director page, with the
    ; victim, the place and the enemy chosen there. 4.0 threw those away and asked for a story of the giver's town.
    If questSubTypeStr == "rescue" && LivingWorldLevel > 0 && !fromDirector && alliedFaction == ""
        Actor rescueGiver = npc
        If senderName != ""
            Actor named = IntelEngine.FindNPCByName(senderName)
            If named != None && !named.IsDead()
                rescueGiver = named
            EndIf
        EndIf
        If rescueGiver != None && IntelEngine.ArcRequestRescue(rescueGiver)
            Core.DebugMsg("Story DM: quest/rescue -- a story about someone held is being written for " + rescueGiver.GetDisplayName())
            IntelEngine_Speech.MomentUnsent(npc)   ; counted when somebody brings it (DispatchArcOffer)
        Else
            RefuseQuest("Story DM: quest/rescue -- no such story fits now (no place near that keeps prisoners, nobody who may be held, or another story is under way)")
        EndIf
        return
    EndIf
    Bool calmCourier = false

    ; Jarls never travel personally — reject DIRECT mode (sender empty = npc IS the quest giver)
    If npc != None && IntelEngine.IsJarl(npc) && (senderName == "" || senderName == npc.GetDisplayName())
        RefuseQuest("Story DM: quest rejected -- Jarl " + npc.GetDisplayName() + " cannot deliver quest personally (needs courier)")
        return
    EndIf

    If questLocationStr == "" || (enemyType == "" && questSubTypeStr != "faction_battle")
        RefuseQuest("Story DM: quest missing questLocation or enemyType")
        return
    EndIf

    ; Validate rescue victim (applies to both rescue and faction_rescue)
    Actor victimActor = None
    If (questSubTypeStr == "rescue" || questSubTypeStr == "faction_rescue") && victimName != ""
        victimActor = IntelEngine.FindNPCByName(victimName)
        If victimActor == None || victimActor.IsDead() || victimActor.IsDisabled()
            RefuseQuest("Story DM: quest/rescue victim '" + victimName + "' not found or invalid, rejecting")
            return
        EndIf
        ; Victim cannot be the quest giver or the courier
        If victimActor == npc
            RefuseQuest("Story DM: quest/rescue rejected -- victim '" + victimName + "' is the courier NPC")
            return
        EndIf
        If senderName != "" && victimName == senderName
            RefuseQuest("Story DM: quest/rescue rejected -- victim '" + victimName + "' is the quest giver")
            return
        EndIf
        ; Can't kidnap the player's active teammate — even if bleedout applied, the
        ; follower framework continuously re-asserts combat readiness and overrides
        ; Aggression/Confidence, so the passive enforcement can't take effect.
        If victimActor.IsPlayerTeammate()
            RefuseQuest("Story DM: quest/rescue rejected -- victim '" + victimName + "' is the player's teammate")
            return
        EndIf
        ; Hard cooldown — victim was recently used in a quest or story dispatch
        If IntelEngine.IsActorOnStoryCooldown(victimActor)
            RefuseQuest("Story DM: quest/rescue rejected -- victim '" + victimName + "' is on story cooldown")
            return
        EndIf
    ElseIf (questSubTypeStr == "rescue" || questSubTypeStr == "faction_rescue") && victimName == ""
        RefuseQuest("Story DM: quest/rescue rejected -- no victimName")
        return
    EndIf

    ; Validate find_item item name
    If questSubTypeStr == "find_item"
        If itemName == "" || !IntelEngine.ValidateQuestItem(itemName)
            ; Try fallback: get a random valuable item
            itemName = IntelEngine.GetRandomQuestItemName(500)
            If itemName == ""
                RefuseQuest("Story DM: quest/find_item rejected -- no valid item found")
                return
            EndIf
            Core.DebugMsg("Story DM: quest/find_item -- LLM item not found, using fallback: " + itemName)
        EndIf
    EndIf

    ; Faction quests with empty npc: find a loaded faction member first (need actor for ResolveAnyDestination)
    If alliedFaction != "" && npc == None
        Actor factionMember = IntelEngine.FindFactionMember(alliedFaction)
        If factionMember == None
            RefuseQuest("Story DM: quest/" + questSubTypeStr + " rejected -- no loaded " + alliedFaction + " member found")
            return
        EndIf
        ; Guard: faction member must not be the rescue victim
        If victimActor != None && factionMember == victimActor
            RefuseQuest("Story DM: quest/" + questSubTypeStr + " rejected -- only loaded " + alliedFaction + " member is the rescue victim")
            return
        EndIf
        ; Guard: not a member who is in a task or another story role already. The cooldown check that
        ; catches this for everyone else is skipped for faction couriers: they got a second task slot.
        If Core.FindSlotByActor(factionMember) >= 0 || Core.WaitsWithoutSlot(factionMember) || HoldsActor(factionMember)
            RefuseQuest("Story DM: quest/" + questSubTypeStr + " rejected -- " + alliedFaction + " member " + factionMember.GetDisplayName() + " is busy")
            return
        EndIf
        npc = factionMember
        ; Make courier non-hostile so NPCs don't attack them on approach (e.g., Volkihar vampires).
        ; Done further down, right before the dispatch: done here, every rejection below (unknown location,
        ; no free slot, battle validation, a substitute courier) left this NPC at aggression 0 for good.
        calmCourier = true
        ; Skip cooldown for faction couriers — they're generic/interchangeable soldiers.
        ; Rejecting a faction_battle because the nearest guard has a cooldown wastes a valid quest.
        String factionName = IntelEngine.GetFactionDisplayName(alliedFaction)
        narration = BuildFactionQuestNarration(factionName, questLocationStr)
        Core.DebugMsg("Story DM: quest/" + questSubTypeStr + " -- faction member " + npc.GetDisplayName() + " selected for " + alliedFaction)
    EndIf

    ObjectReference questDest = IntelEngine.ResolveAnyDestination(npc, questLocationStr)
    If questDest == None
        RefuseQuest("Story DM: quest location '" + questLocationStr + "' could not be resolved")
        return
    EndIf
    If IntelEngine.IsLocationNonCombative(questDest)
        RefuseQuest("Story DM: quest location '" + questLocationStr + "' is non-combative (temple/castle/guild) - rejecting")
        return
    EndIf
    ; A dragon fights under the open sky ("told to fight a dragon INSIDE FORT GREYMOOR").
    If enemyType == "dragon" && questDest.GetParentCell() != None && questDest.GetParentCell().IsInterior()
        RefuseQuest("Story DM: quest rejected -- a dragon at '" + questLocationStr + "', which is indoors")
        return
    EndIf

    ; Pre-check slot availability BEFORE setting quest state.
    ; Without this, a failed dispatch orphans the quest (QuestActive=true, no courier).
    If Core.FindFreeAgentSlot() < 0
        RefuseQuest("Story DM: quest rejected -- no free slots")
        return
    EndIf

    ; Determine quest giver
    Actor questGiverActor = npc
    If senderName != ""
        Actor senderActor = IntelEngine.FindNPCByName(senderName)
        If senderActor != None
            questGiverActor = senderActor
        EndIf
    EndIf

    ; Safety net: verify quest giver belongs to the allied faction.
    ; FindFactionMember always returns correct faction members, but the senderName override above
    ; can replace questGiverActor with a non-faction NPC if the LLM's sender field names someone outside the faction.
    If alliedFaction != "" && questGiverActor != None
        String giverFaction = IntelEngine.GetNPCPoliticalFactionId(questGiverActor)
        If giverFaction != alliedFaction
            Actor factionSub = IntelEngine.FindFactionMember(alliedFaction)
            If factionSub == None
                RefuseQuest("Story DM: quest/" + questSubTypeStr + " rejected -- no loaded " + alliedFaction + " member found")
                return
            EndIf
            If victimActor != None && factionSub == victimActor
                RefuseQuest("Story DM: quest/" + questSubTypeStr + " rejected -- only loaded " + alliedFaction + " member is the rescue victim")
                return
            EndIf
            If !ApplyCooldownCheck(factionSub)
                RefuseQuest("Story DM: quest/" + questSubTypeStr + " rejected -- substitute faction member " + factionSub.GetDisplayName() + " on cooldown")
                return
            EndIf
            If Core.FindSlotByActor(factionSub) >= 0 || HoldsActor(factionSub)
                RefuseQuest("Story DM: quest/" + questSubTypeStr + " rejected -- substitute faction member " + factionSub.GetDisplayName() + " is busy")
                return
            EndIf
            calmCourier = true
            Core.DebugMsg("Story DM: quest/" + questSubTypeStr + " -- substituting " + questGiverActor.GetDisplayName() + " with faction member " + factionSub.GetDisplayName())
            questGiverActor = factionSub
            npc = factionSub
            String factionName2 = IntelEngine.GetFactionDisplayName(alliedFaction)
            narration = BuildFactionQuestNarration(factionName2, questLocationStr)
        EndIf
    EndIf

    ; faction_battle: validate battle prerequisites in C++
    If questSubTypeStr == "faction_battle"
        If Core.Battle == None
            RefuseQuest("Story DM: quest/faction_battle rejected -- Battle quest not set (check CK property)")
            return
        EndIf
        String validateJson = IntelEngine.ValidateFactionBattleDispatch(alliedFaction, suggestedEnemy)
        If IntelEngine.StoryResponseGetField(validateJson, "canStart") != "true"
            RefuseQuest("Story DM: quest/faction_battle rejected -- " + IntelEngine.StoryResponseGetField(validateJson, "failReason"))
            return
        EndIf
        ; Store the validated enemy faction (C++ resolved it from DM suggestion or war enemy)
        QuestBattleEnemyFaction = IntelEngine.StoryResponseGetField(validateJson, "enemyFaction")
        Core.DebugMsg("Story DM: faction_battle enemy = " + QuestBattleEnemyFaction)
        ; Also check Papyrus-only state (BattleScheduled is a Papyrus property)
        If Core.Battle.BattleScheduled
            RefuseQuest("Story DM: quest/faction_battle rejected -- battle system busy (scheduled)")
            return
        EndIf
    EndIf


    ; Set up quest state
    QuestActive = true
    QuestCourierPending = true
    QuestGiver = questGiverActor
    QuestLocation = questDest
    QuestEnemyType = enemyType
    QuestLocationName = questLocationStr
    QuestEnemiesSpawned = false
    QuestGuideActive = false
    QuestGuideWaiting = false
    QuestStartTime = Utility.GetCurrentGameTime()
    QuestSpawnCount = 0

    ; Normalize faction sub-types to their base types — faction_combat/faction_rescue
    ; work identically to combat/rescue, just with faction soldiers as enemies.
    ; Standing rewards are driven by QuestAlliedFaction being set, not by the sub-type name.
    QuestAlliedFaction = alliedFaction

    ; Faction quests: remove player from crime factions for the ENTIRE quest duration.
    ; This prevents bounty from stray hits during battle, near guards, etc.
    ; Restored in OnQuestComplete / OnQuestFailed / OnQuestExpired.
    If alliedFaction != ""
        IntelEngine.RemovePlayerCrimeFactions()
    EndIf
    If questSubTypeStr == "faction_combat"
        questSubTypeStr = "combat"
    ElseIf questSubTypeStr == "faction_rescue"
        questSubTypeStr = "rescue"
    EndIf


    ; Set sub-type state
    QuestSubType = questSubTypeStr
    QuestBriefing = msgContent
    QuestVictimNPC = victimActor
    QuestVictimName = victimName
    QuestItemDesc = itemDesc
    QuestItemName = itemName
    QuestVictimFreed = false
    QuestItemChest = None

    ; Track used items/victims/locations for rotation (avoids repeats across quests)
    If questLocationStr != ""
        IntelEngine.NotifyQuestLocationUsed(questLocationStr)
    EndIf
    If questSubTypeStr == "find_item" && itemName != ""
        IntelEngine.NotifyQuestItemUsed(itemName)
    EndIf
    If questSubTypeStr == "rescue" && victimName != ""
        IntelEngine.NotifyRescueVictimUsed(victimName)
    EndIf

    StorageUtil.SetStringValue(npc, "Intel_MessageSender", senderName)
    StorageUtil.SetStringValue(npc, "Intel_MessageContent", msgContent)
    StorageUtil.SetStringValue(npc, "Intel_QuestLocation", questLocationStr)

    ; Push quest state to C++ for SkyrimNet decorator
    IntelEngine.NotifyQuestActive(QuestLocationName, QuestSubType, QuestEnemyType, \
        questGiverActor.GetDisplayName(), msgContent, victimName, itemName, alliedFaction)

    ; A faction courier is made non-hostile for the approach; the original value is kept for the cleanup.
    If calmCourier
        StorageUtil.SetFloatValue(npc, "Intel_OrigAggression", npc.GetActorValue("Aggression"))
        npc.SetActorValue("Aggression", 0)
    EndIf

    ActiveStoryType = "quest"
    ; 4.0: someone who is already here does not walk up and whisper: they cry out for help in front of everyone first
    ; (a public plea), then come to the player, who looks able to help, and make the offer as usual.
    Actor plPlayer = Game.GetPlayer()
    If !calmCourier && npc.Is3DLoaded() && npc.GetParentCell() == plPlayer.GetParentCell() && msgContent != "" && !IntelEngine_Speech.ScriptedDialogueBusy()
        Core.DebugMsg("Story DM: " + npc.GetDisplayName() + " cries out for help in front of everyone")
        ; Worded as what drives them to speak, so the line they say is the plea itself (worded as the outburst, it was
        ; taken as already said and they only reacted to it).
        SkyrimNetApi.DirectNarration(npc.GetDisplayName() + " turns to everyone around and begs out loud for someone, anyone, to help. What happened: " + msgContent, npc, None)
        Utility.Wait(4.0)
    EndIf
    If !DispatchToTarget(npc, Game.GetPlayer(), narration, "story", taskOrigin)
        ; Never set out (no slot after all, or turned away at the player's door). CleanupQuest only
        ; restores a courier who is on the way, so the aggression is put back here.
        Float calmedFrom = StorageUtil.GetFloatValue(npc, "Intel_OrigAggression", -1.0)
        If calmedFrom >= 0.0
            npc.SetActorValue("Aggression", calmedFrom)
            StorageUtil.UnsetFloatValue(npc, "Intel_OrigAggression")
        EndIf
        CleanupQuest()
        _questRefusal = npc.GetDisplayName() + " could not set out to bring it"
        return
    EndIf
EndFunction

String _questRefusal = ""

Function RefuseQuest(String why)
    {A quest that is not sent out after all: logged, and kept for whoever asked for it (the Director page tells the
    player why; it used to go only to the log).}
    Core.DebugMsg(why)
    If StringUtil.Find(why, "Story DM: ") == 0
        why = StringUtil.Substring(why, 10)
    EndIf
    _questRefusal = why
EndFunction

String Function LastQuestRefusal()
    {Why the last quest handed to HandleQuestDispatch did not go out; "" when it did, or nothing said why.}
    Return _questRefusal
EndFunction

; The last parameter must not be called "generation": as a bare name it replaces the game's own "Generation",
; which the lightning bolt mesh looks up by exact case, and Sparks bolts turn invisible (3.8.0 to 3.8.2).
; (SKSE/tests/RunPexStringCaseCheck.py holds every compiled script to it; galanx/IntelEngine-GamePlugin#35.)
Function ReleaseStrandedCourier(Actor npc, Int slot, Int dispatchGen)
    {The arrival handler came back from a wait (the pause before the offer, the offer itself) and found its
    quest gone: cancelled from the dashboard, expired, replaced. It used to just return. The courier then
    kept the "story" slot and the sandbox that pins them for the offer, with nothing left that would ever
    take either away, and the arrival latch stayed set, which blocked every later story.}
    If npc == None
        return
    EndIf
    Bool sameDispatch = ActiveStoryNPC == npc && DispatchGeneration == dispatchGen
    If slot >= 0 && Core.SlotHolds(slot, npc) && Core.SlotTaskTypes[slot] == "story" && (sameDispatch || ActiveStoryNPC != npc)
        StorageUtil.SetStringValue(npc, "Intel_Result", "abandoned")
        Core.ClearSlot(slot)
    EndIf
    If sameDispatch
        CleanupStoryDispatch()
    EndIf
    If Core.FindSlotByActor(npc) < 0 && StorageUtil.FormListFind(Game.GetPlayer(), "Intel_StoryLingerActors", npc as Form) < 0
        ; Free now: one with no routine of their own is sent home from the player's side.
        Core.ReleaseLinger(npc)
    EndIf
EndFunction

Bool Function RequestHeard(Actor npc, Float askedAt)
    {Whether what they were given to say was voiced (IntelEngine_Quests.HeardSince).}
    IntelEngine_Quests keeper = Quest.GetQuest("IntelEngine_QuestKeeper") as IntelEngine_Quests
    Return keeper != None && keeper.HeardSince(npc, askedAt)
EndFunction

Function RequestDelivered(Actor courier, Actor giver, String msgContent, String questLoc)
    {The request reached the player: they heard it, or took it on.}
    String playerName = Game.GetPlayer().GetDisplayName()
    Core.SendStoryEvent("intel_story", courier, Game.GetPlayer(), courier.GetDisplayName() + " delivered a quest request to " + playerName)
    ; A missing acquaintance entry cannot establish that the two have never met.
    ; The delivery and the request are all that happened here, including on older pending trips.
    If QuestSubType == "faction_battle"
        Core.InjectFact(giver, IntelEngine.BuildFactionBattleDispatchFact(QuestAlliedFaction, questLoc, playerName))
    Else
        Core.InjectFact(giver, "asked " + playerName + " for help: " + msgContent)
    EndIf
EndFunction

Function OnQuestNPCArrived()
    Actor claimedNPC = ActiveStoryNPC
    Int claimedSlot = Core.FindSlotByAgent(claimedNPC)
    Int claimedGeneration = DispatchGeneration
    String senderName = StorageUtil.GetStringValue(claimedNPC, "Intel_MessageSender")
    String msgContent = StorageUtil.GetStringValue(claimedNPC, "Intel_MessageContent")
    String questLoc = StorageUtil.GetStringValue(claimedNPC, "Intel_QuestLocation")
    ; A courier from a previous save may have no stored location. Don't turn every request
    ; (including a lost item) into an enemy threat or leave a dangling "near".
    String requestPlace = ""
    If questLoc != ""
        requestPlace = " near " + questLoc
    ElseIf QuestLocationName != ""
        requestPlace = " near " + QuestLocationName
    EndIf

    ; Clean up keys immediately (read into locals above, no longer needed on NPC)
    StorageUtil.UnsetStringValue(claimedNPC, "Intel_MessageSender")
    StorageUtil.UnsetStringValue(claimedNPC, "Intel_MessageContent")
    StorageUtil.UnsetStringValue(claimedNPC, "Intel_QuestLocation")

    ; Narrate
    String fullNarration = ""
    If senderName != "" && senderName != claimedNPC.GetDisplayName()
        fullNarration = "delivered word from " + senderName + ": " + msgContent
    Else
        fullNarration = ActiveNarration
    EndIf
    Float askedAt = Utility.GetCurrentRealTime()
    Core.SendTaskNarration(claimedNPC, OnRecordBefore(claimedNPC, fullNarration), Game.GetPlayer())
    IntelEngine_Speech.NoteLineAsked(claimedNPC)   ; (on its way: no greeting of somebody else's on top of it)

    Bool isDirect = (senderName == "" || senderName == claimedNPC.GetDisplayName())

    ; Both direct and courier paths show the quest dialog. The only difference:
    ; direct NPCs can offer to guide (they know the way), couriers cannot.
    ; Pin the NPC in place with a high-priority sandbox so SkyrimNet's TalkToPlayer
    ; (priority 1) can't override and walk them away during the wait.
    ; Uses PRIORITY_TRAVEL (100) to beat TalkToPlayer without nuking SkyrimNet packages.
    PO3_SKSEFunctions.SetLinkedRef(claimedNPC, claimedNPC as ObjectReference, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(claimedNPC, Core.SandboxNearPlayerPackage, Core.PRIORITY_TRAVEL, 1)
    claimedNPC.EvaluatePackage()
    ; Delay before quest prompt so NPC has time to talk (reduced from 15s)
    Utility.Wait(8.0)
    ; ...and not in the middle of their sentence: a fixed 8 seconds put the choice on screen while a longer
    ; plea was still being spoken. Waits for the line to end, 20 seconds more at most.
    Float spokenFor = 0.0
    While spokenFor < 20.0 && claimedNPC.Is3DLoaded() && IntelEngine.IsActorTalking(claimedNPC)
        Utility.Wait(0.5)
        spokenFor += 0.5
    EndWhile
    If claimedGeneration != DispatchGeneration || !QuestActive || ActiveStoryType != "quest" || ActiveStoryNPC != claimedNPC
        ReleaseStrandedCourier(claimedNPC, claimedSlot, claimedGeneration)
        return
    EndIf
    ; (Also when the slot is no longer this story's: the NPC was given another task during the wait, and
    ; that task may have been handed the very same slot. The offer is not made on top of it.)
    If claimedSlot < 0 || Core.FindSlotByAgent(claimedNPC) != claimedSlot || Core.SlotTaskTypes[claimedSlot] != "story"
        CleanupQuest()
        CleanupStoryDispatch()
        return
    EndIf
    Debug.Notification(IntelEngine.L("They seem to have more to ask..."))
    ; Bail out if NPC became invalid during the wait
    If claimedNPC.IsDead() || claimedNPC.IsInCombat()
        Core.ClearSlot(claimedSlot)
        Core.RemoveIntelPackages(claimedNPC)
        CleanupQuest()
        CleanupStoryDispatch()
        return
    EndIf
    ; The courier arrived and passed the remaining abort checks. Delivered is what was heard: a line that never came (dropped, or cut off
    ; by a scene) has told the player nothing, whatever the window shows them. Then it is on record only once they take it on.
    Bool heard = RequestHeard(claimedNPC, askedAt)
    Bool told = heard
    If told
        RequestDelivered(claimedNPC, QuestGiver, msgContent, questLoc)
    EndIf
    If QuestGiver != ActiveStoryNPC
        Core.InjectFact(ActiveStoryNPC, "was sent to deliver a request for help from " + QuestGiver.GetDisplayName() + requestPlace)
    EndIf
    QuestCourierPending = false
    ; Remove the pinning sandbox before showing dialog (travel/linger packages get applied after)
    ActorUtil.RemovePackageOverride(ActiveStoryNPC, Core.SandboxNearPlayerPackage)
    ; Build sub-type-specific prompt text
    String questPromptText = ""
    If QuestSubType == "rescue"
        questPromptText = ActiveStoryNPC.GetDisplayName() + " pleads for help rescuing " + QuestVictimName + " near " + questLoc + "."
    ElseIf QuestSubType == "find_item"
        questPromptText = ActiveStoryNPC.GetDisplayName() + " tells you about " + QuestItemDesc + " near " + questLoc + "."
    ElseIf QuestSubType == "faction_battle" || (QuestAlliedFaction != "" && QuestSubType == "combat")
        String allyName = IntelEngine.GetFactionDisplayName(QuestAlliedFaction)
        questPromptText = ActiveStoryNPC.GetDisplayName() + " rallies you to fight alongside the " + allyName + " near " + questLoc + "."
    ElseIf QuestAlliedFaction != "" && QuestSubType == "rescue"
        String allyName2 = IntelEngine.GetFactionDisplayName(QuestAlliedFaction)
        questPromptText = ActiveStoryNPC.GetDisplayName() + " urges you to rescue " + QuestVictimName + " for the " + allyName2 + " near " + questLoc + "."
    Else
        questPromptText = ActiveStoryNPC.GetDisplayName() + " tells you about trouble near " + questLoc + "."
    EndIf

    String choice = ""
    ; Couriers, followers, and faction quest couriers can't guide.
    ; Faction couriers are local guards/soldiers — already at the location.
    Bool canGuide = isDirect && !IntelEngine.StoryPartyHeld(ActiveStoryNPC) && QuestAlliedFaction == ""
    If canGuide
        choice = Core.ShowChoice(ActiveStoryNPC.GetDisplayName(), "Quest offer", questPromptText, "Lead the way", "I'll go alone", "No, thanks", 0.0, ActiveStoryNPC)
    Else
        choice = Core.ShowChoice(ActiveStoryNPC.GetDisplayName(), "Quest offer", questPromptText, "I'll check it out", "No, thanks", "", 0.0, ActiveStoryNPC)
        ; Map "I'll check it out" to the "I'll go alone" path
        If choice == "I'll check it out"
            choice = "I'll go alone"
        EndIf
    EndIf
    If claimedGeneration != DispatchGeneration || !QuestActive || ActiveStoryType != "quest" || ActiveStoryNPC != claimedNPC
        ReleaseStrandedCourier(claimedNPC, claimedSlot, claimedGeneration)
        return
    EndIf
    ; (Also when the slot is no longer this story's: the NPC was given another task during the wait, and
    ; that task may have been handed the very same slot. The offer is not made on top of it.)
    If claimedSlot < 0 || Core.FindSlotByAgent(claimedNPC) != claimedSlot || Core.SlotTaskTypes[claimedSlot] != "story"
        CleanupQuest()
        CleanupStoryDispatch()
        return
    EndIf
    heard = heard || RequestHeard(claimedNPC, askedAt)
    If !told && (heard || (choice != "TIMED_OUT" && choice != "No, thanks"))
        RequestDelivered(claimedNPC, QuestGiver, msgContent, questLoc)
    EndIf
    If choice == "TIMED_OUT"
        ; No answer (the window no longer pauses the game): neither taken on nor turned down. It used to fall through to
        ; "would handle it", a yes nobody gave.
        Actor unanswered = ActiveStoryNPC
        If QuestGiver != None && heard
            Core.InjectFact(QuestGiver, "had no confirmed answer from " + Game.GetPlayer().GetDisplayName() + " to the request for help" + requestPlace)
        EndIf
        RemoveQuestMarker()
        CleanupQuest()
        FinishArrivalWithLinger(unanswered, Game.GetPlayer() as ObjectReference)
        return
    EndIf
    If choice == "Lead the way"
        PrePlaceQuestTargets()
        PlaceQuestMarker()
        AddRecentStoryEvent("quest: " + ActiveStoryNPC.GetDisplayName() + " guiding to " + questLoc)
        BeginQuestGuide(ActiveStoryNPC)
        return
    ElseIf choice == "No, thanks"
        ; Cancel quest entirely
        Actor refusedNPC = ActiveStoryNPC  ; save before CleanupQuest nulls ActiveStoryNPC
        If heard   ; (a no to what nobody heard asked is nothing for anybody to remember)
            Core.SendTaskNarration(refusedNPC, "heard " + Game.GetPlayer().GetDisplayName() + " decline the request for help", Game.GetPlayer())
        EndIf
        ; Notify quest giver that player refused (works whether giver is courier or separate NPC)
        If QuestGiver != None && heard
            Core.InjectFact(QuestGiver, "learned that " + Game.GetPlayer().GetDisplayName() + " declined the request for help" + requestPlace)
        EndIf
        RemoveQuestMarker()  ; completed=false: hides objective without "quest completed" notification
        CleanupQuest()
        FinishArrivalWithLinger(refusedNPC, Game.GetPlayer() as ObjectReference)
        return
    EndIf
    ; "I'll go alone" / "I'll check it out" — narrate, player goes with map marker
    Core.SendTaskNarration(ActiveStoryNPC, "was told that " + Game.GetPlayer().GetDisplayName() + " would handle it", Game.GetPlayer())
    Core.NotifyPlayer("Quest: " + msgContent + " [" + questLoc + "]")

    ; Pre-place victim/chest/enemies at boss room if DungeonIndex has data
    PrePlaceQuestTargets()
    ; Place marker (points at victim/chest if pre-placed, else exterior location)
    PlaceQuestMarker()
    AddRecentStoryEvent("quest: " + QuestEnemyType + " at " + questLoc)

    ; Clear type so CleanupStoryDispatch doesn't wipe quest state
    ActiveStoryType = ""
    FinishArrivalWithLinger(ActiveStoryNPC, Game.GetPlayer() as ObjectReference)
EndFunction

; =============================================================================
; QUEST GUIDE SYSTEM
; =============================================================================

Function BeginQuestGuide(Actor guideNPC)
    {NPC jogs WITH the player to the quest location.}
    QuestGuideNPC = guideNPC
    QuestGuideActive = true
    QuestGuideWaiting = false
    QuestGuideStartTime = Utility.GetCurrentGameTime()

    ; Transition to guide mode (don't call full CleanupStoryDispatch)
    ActiveStoryType = "quest_guide"
    ActiveStoryNPC = guideNPC
    ArrivalHandling = false
    IsActive = true
    IntelEngine.MarkSystemPending("storyDM", Utility.GetCurrentGameTime())

    ; Whatever they followed the player by is paused while they lead (Core.PauseFollow).
    Core.DismissFollowerForTask(guideNPC)
    PO3_SKSEFunctions.SetLinkedRef(guideNPC, QuestLocation, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(guideNPC, Core.TravelPackage_Jog, Core.PRIORITY_TRAVEL, 1)
    Utility.Wait(0.5)
    If !QuestGuideActive || QuestGuideNPC != guideNPC
        Core.DebugMsg("Quest guide: " + guideNPC.GetDisplayName() + " was let go in the moment of setting out")
        Core.TakeOffLate(guideNPC)
        Core.UndoLateStart(guideNPC)
        Return
    EndIf
    guideNPC.EvaluatePackage()

    ; Initialize stuck tracking for the guide phase (new travel target)
    Int slot = Core.FindSlotByAgent(guideNPC)
    If slot >= 0
        Core.InitializeStuckTrackingForSlot(slot, guideNPC)
        Core.InitOffScreenTracking(slot, guideNPC, QuestLocation)
    EndIf

    Float guideDist = 0.0
    If QuestLocation.Is3DLoaded() && guideNPC.Is3DLoaded()
        guideDist = guideNPC.GetDistance(QuestLocation)
    EndIf
    Core.DebugMsg("Story [quest_guide]: " + guideNPC.GetDisplayName() + " guiding player to " + QuestLocationName + " (dist=" + guideDist + ", loaded=" + QuestLocation.Is3DLoaded() + ")")
    Core.RequestTick(MONITOR_INTERVAL)
EndFunction

Function CheckQuestGuide()
    {Monitor guide NPC: wait if player falls behind, resume when close, trigger spawn on arrival.}
    If !QuestGuideActive || QuestGuideNPC == None
        return
    EndIf

    ; The guide was killed (or switched off) on the way. Only the guiding ends: the quest goes on, the map
    ; marker shows the way. This used to be noticed by the story arrival check instead, which ended the
    ; dispatch as a failed one and cancelled the whole quest with it.
    If QuestGuideNPC.IsDead() || QuestGuideNPC.IsDisabled()
        Core.DebugMsg("Story [quest_guide]: guide lost on the way - guiding ends, quest stays")
        Int lostSlot = Core.FindSlotByAgent(QuestGuideNPC)
        If lostSlot >= 0 && Core.SlotTaskTypes[lostSlot] == "story"
            Core.ClearSlot(lostSlot)
        EndIf
        Core.NotifyPlayer(QuestGuideNPC.GetDisplayName() + " can no longer lead the way. The map marker shows where to go.")
        QuestGuideActive = false
        QuestGuideWaiting = false
        ActiveStoryType = ""
        If ActiveStoryNPC
            IntelEngine_API.PartnerTrip(ActiveStoryNPC, "release", ActiveStoryType)
        EndIf
        ActiveStoryNPC = None
        IsActive = false
        ArrivalHandling = false
        IntelEngine.ClearSystemPending("storyDM")
        return
    EndIf

    ; Guide timeout: if walking for too long, give up and let player use map marker
    If !IntelEngine.StoryLoadRecovered()
        Core.DebugMsg("[diag:load-recovery] quest timer check " + QuestGuideNPC.GetDisplayName())
    EndIf
    Float guideElapsed = (Utility.GetCurrentGameTime() - QuestGuideStartTime) * 24.0
    If guideElapsed > QUEST_GUIDE_TIMEOUT_HOURS
        Core.DebugMsg("Story [quest_guide]: guide timed out after " + guideElapsed + " hours")
        Core.RemoveIntelPackages(QuestGuideNPC, false)
        Int slot = Core.FindSlotByAgent(QuestGuideNPC)
        If slot >= 0
            Core.ClearSlot(slot)
        EndIf
        QuestGuideActive = false
        QuestGuideWaiting = false
        ActiveStoryType = ""
        IsActive = false
        StartStoryLinger(QuestGuideNPC)
        return
    EndIf

    Actor player = Game.GetPlayer()
    Int slot = Core.FindSlotByAgent(QuestGuideNPC)

    ; Off-screen handling: if guide is unloaded, use off-screen travel logic
    If !QuestGuideNPC.Is3DLoaded()
        ; The guiding ends when the guide gets there unseen, and at once when the player is there already
        ; (went ahead, or travelled fast): there is nothing left to guide to, and the quest's enemies, captive
        ; or chest wait for the guiding to end (CheckQuestProximity). It used to end only with the guide loaded
        ; and near the place: for a player inside the dungeon the guide was "placed near" it again on every
        ; check, a teleport every three seconds, and the dungeon held nothing of the quest.
        Bool playerThere = PlayerAtQuestSite()
        If playerThere || (slot >= 0 && Core.HandleOffScreenTravel(slot, QuestGuideNPC, QuestLocation))
            ; (4.3: they are brought there only where the player would not see it. Left on the way, they have not arrived.)
            Bool guideThere = Core.SetDownBehind(QuestGuideNPC, QuestLocation, TELEPORT_OFFSET_INTERIOR) || !playerThere
            If !guideThere
                Core.DebugMsg("Story [quest_guide]: the player is at " + QuestLocationName + " already, the guide still on the way - guiding ends")
            ElseIf playerThere
                Core.DebugMsg("Story [quest_guide]: the player is at " + QuestLocationName + " already - guiding ends")
            Else
                Core.DebugMsg("Story [quest_guide]: off-screen arrival near " + QuestLocationName)
            EndIf
            OnQuestGuideArrived(guideThere)
        EndIf
        return
    EndIf

    Float distToPlayer = QuestGuideNPC.GetDistance(player)

    ; Check if guide arrived at quest location (distance + same-cell fallback)
    Bool guideArrived = false
    If QuestLocation.Is3DLoaded()
        Float distToDest = QuestGuideNPC.GetDistance(QuestLocation)
        If distToDest <= Core.ARRIVAL_DISTANCE
            guideArrived = true
        EndIf
    EndIf
    ; Fallback: same parent cell as quest location marker (handles underground/interior markers)
    If !guideArrived && QuestGuideNPC.GetParentCell() != None
        Cell questCell = QuestLocation.GetParentCell()
        If questCell != None && QuestGuideNPC.GetParentCell() == questCell
            guideArrived = true
            Core.DebugMsg("Story [quest_guide]: same-cell arrival fallback triggered")
        EndIf
    EndIf
    ; Fallback: guide is in the same BGSLocation (or child) as the quest marker
    If !guideArrived
        Location questLoc = QuestLocation.GetCurrentLocation()
        If questLoc != None && QuestGuideNPC.IsInLocation(questLoc)
            guideArrived = true
            Core.DebugMsg("Story [quest_guide]: BGSLocation arrival fallback triggered")
        EndIf
    EndIf
    If guideArrived
        OnQuestGuideArrived()
        return
    EndIf

    ; Stuck detection (same as normal story travel)
    If slot >= 0 && !QuestGuideWaiting
        Int stuckStatus = IntelEngine.CheckStuckStatus(QuestGuideNPC, slot, Core.STUCK_DISTANCE_THRESHOLD)
        If stuckStatus == 1
            Core.SoftStuckRecovery(QuestGuideNPC, slot, QuestLocation)
        ElseIf stuckStatus >= 3
            If Core.PlayerCanSee(QuestGuideNPC)
                ; The guide is leading the player, so usually right in front of them: no vanishing to the
                ; destination and leaving the player behind. The path is planned afresh; the guide's time
                ; limit ends it if that never helps.
                Core.SoftStuckRecovery(QuestGuideNPC, slot, QuestLocation)
            Else
                ; Hard stuck: teleport near quest location
                Bool broughtThere = Core.SetDownBehind(QuestGuideNPC, QuestLocation, TELEPORT_OFFSET_INTERIOR)
                Core.RemoveIntelPackages(QuestGuideNPC, false)
                PO3_SKSEFunctions.SetLinkedRef(QuestGuideNPC, QuestLocation, Core.IntelEngine_TravelTarget)
                ActorUtil.AddPackageOverride(QuestGuideNPC, Core.TravelPackage_Jog, Core.PRIORITY_TRAVEL, 1)
                QuestGuideNPC.EvaluatePackage()
                If broughtThere
                    Core.DebugMsg("Story [quest_guide]: hard stuck - teleported near " + QuestLocationName)
                Else
                    Core.DebugMsg("Story [quest_guide]: hard stuck - no way there unseen, the path is planned afresh")
                EndIf
            EndIf
        EndIf
    EndIf

    ; Wait/resume logic: if player falls behind, guide stops in place and waits
    If !QuestGuideWaiting && distToPlayer > QUEST_GUIDE_WAIT_DIST
        QuestGuideWaiting = true
        ActorUtil.RemovePackageOverride(QuestGuideNPC, Core.TravelPackage_Jog)
        ; Sandbox at NPC's OWN position (NOT the player -- linking to player makes the NPC
        ; follow indefinitely because the sandbox center moves with the player)
        PO3_SKSEFunctions.SetLinkedRef(QuestGuideNPC, QuestGuideNPC as ObjectReference, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(QuestGuideNPC, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
        QuestGuideNPC.EvaluatePackage()
        Core.DebugMsg("Story [quest_guide]: waiting for player (dist=" + distToPlayer + ")")
    ElseIf QuestGuideWaiting && distToPlayer <= QUEST_GUIDE_RESUME_DIST
        QuestGuideWaiting = false
        ActorUtil.RemovePackageOverride(QuestGuideNPC, Core.SandboxNearPlayerPackage)
        PO3_SKSEFunctions.SetLinkedRef(QuestGuideNPC, QuestLocation, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(QuestGuideNPC, Core.TravelPackage_Jog, Core.PRIORITY_TRAVEL, 1)
        QuestGuideNPC.EvaluatePackage()
        Core.DebugMsg("Story [quest_guide]: player caught up, resuming")
    EndIf
EndFunction

Bool Function PlayerAtQuestSite()
    {Is the player inside the quest's location (the dungeon itself, or a place within it)?}
    If QuestLocation == None
        return false
    EndIf
    Location questLoc = QuestLocation.GetCurrentLocation()
    return questLoc != None && Game.GetPlayer().IsInLocation(questLoc)
EndFunction

Function OnQuestGuideArrived(Bool guideThere = true)
    {guideThere false (4.3): the player went ahead, and the guide is still somewhere on the way. The guiding ends all the same
    (the quest's enemies, captive or chest wait for that), but they have not arrived: nobody idles and no door is unlocked
    where they happen to be. They go back to their own day.}
    If guideThere
        Core.DebugMsg("Story [quest_guide]: arrived at " + QuestLocationName)
    EndIf

    ; Do NOT spawn enemies here. The guide may arrive while the player is still
    ; outside (BGSLocation fallback triggers on exterior). Spawning in an unloaded
    ; interior cell creates temp refs that get cleaned up by the engine.
    ; CheckQuestProximity handles spawning when the player actually enters the area.

    ; Clear slot FIRST (removes travel packages + linked refs), then add sandbox.
    ; ClearSlot calls RemoveIntelPackages, so adding sandbox before it would be undone.
    QuestGuideActive = false
    Int slot = Core.FindSlotByAgent(QuestGuideNPC)
    If slot >= 0
        Core.ClearSlot(slot)
    EndIf
    ActiveStoryType = ""
    IsActive = false
    ArrivalHandling = false
    If !guideThere
        QuestGuideWaiting = false
        Core.RemoveIntelPackages(QuestGuideNPC, false)
        Core.RequestTick(MONITOR_INTERVAL)
        return
    EndIf

    ; NOW add sandbox near quest location (after ClearSlot wiped travel packages)
    PO3_SKSEFunctions.SetLinkedRef(QuestGuideNPC, QuestGuideNPC as ObjectReference, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(QuestGuideNPC, Core.SandboxNearPlayerPackage, Core.PRIORITY_SANDBOX, 1)
    Utility.Wait(0.1)
    ; Only someone who is loaded is evaluated: unseen, an evaluation sends them to their own routine at once.
    If QuestGuideNPC.Is3DLoaded()
        QuestGuideNPC.EvaluatePackage()
    EndIf

    ; Ensure building access: if guide is inside an interior, unlock for player
    Core.EnsureBuildingAccess(QuestGuideNPC)
    StartStoryLinger(QuestGuideNPC)
    Core.RequestTick(MONITOR_INTERVAL)
EndFunction

; =============================================================================
; QUEST PRE-PLACEMENT (vanilla-style: place targets at boss room before player enters)
; =============================================================================

Function RememberVictimEssential(Actor victim)
    {Before the captive is made essential (so a hit puts them into bleedout instead of killing them): note
    what they were, once. The placement runs again when the enemy spawn is retried, and the second time it
    recorded our own "essential" as the original state, which left the NPC unkillable after the quest.}
    If victim != None && StorageUtil.GetIntValue(victim, "Intel_WasEssential", -1) < 0
        StorageUtil.SetIntValue(victim, "Intel_WasEssential", victim.IsEssential() as Int)
        ; Taken now, and only now do they know it: the memory used to be written when the quest was offered, so
        ; someone who was never touched (the player said no) remembered a captivity that never was.
        Core.InjectFact(victim, "was captured by " + QuestEnemyType + " near " + QuestLocationName + " and held against my will")
    EndIf
EndFunction

Function PrePlaceQuestTargets()
    {Pre-place victim/chest/boss at dungeon boss room when DungeonIndex has data.
     Called at quest acceptance (both "I'll go alone" and "Lead the way" paths).
     Regular enemies are deferred to cell load (need loaded cell for AI init).}

    ; faction_battle: battle system handles everything via ScheduleBattle — no pre-placement needed.
    ; Without this guard, QuestPrePlaced gets set and CheckQuestProximity enters the pre-placed
    ; path, which waits for the boss room cell to load. But faction_battle spawns are exterior
    ; (battle soldiers), so the boss room never loads and nothing ever spawns.
    If QuestSubType == "faction_battle"
        return
    EndIf

    ObjectReference bossAnchor = IntelEngine.GetDungeonBossAnchor(QuestLocationName)
    If bossAnchor == None
        Core.DebugMsg("Story [quest/" + QuestSubType + "]: no dungeon boss anchor for '" + QuestLocationName + "' - using deferred spawn")
        return
    EndIf

    QuestBossAnchor = bossAnchor
    Core.DebugMsg("Story [quest/" + QuestSubType + "]: pre-placing at boss anchor in '" + QuestLocationName + "'")

    ; === RESCUE: place victim at boss room ===
    ; Package override (sandbox at anchor) keeps her at the anchor in unloaded cells.
    ; Essential + NoBleedoutRecovery + HP=1: the first bandit hit drops her to 0 HP,
    ; triggering the engine's native bleedout state (kneel pose, unable to act, unable
    ; to die, unable to recover). Per-tick re-pins HP to 1 in case of natural regen.
    If QuestSubType == "rescue" && QuestVictimNPC != None
        Core.RemoveIntelPackages(QuestVictimNPC, false)
        QuestVictimNPC.MoveTo(bossAnchor, 0.0, 0.0, 0.0)
        ; Package override prevents persistent NPCs' template package from walking
        ; them home while the cell is unloaded.
        PO3_SKSEFunctions.SetLinkedRef(QuestVictimNPC, bossAnchor, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(QuestVictimNPC, Core.SandboxNearPlayerPackage, Core.PRIORITY_TRAVEL, 1)
        RememberVictimEssential(QuestVictimNPC)
        QuestVictimNPC.GetActorBase().SetEssential(true)
        QuestVictimNPC.SetNoBleedoutRecovery(true)
        ; DamageActorValue past current HP + EvaluatePackage is the pattern that
        ; reliably triggers the bleedout state + kneel anim on essential actors.
        ; This is what the committed version used — it works flawlessly when the
        ; cell is loaded, and first-3D-load re-applies for the unloaded case.
        QuestVictimNPC.DamageActorValue("Health", QuestVictimNPC.GetActorValue("Health") + 100.0)
        QuestVictimNPC.EvaluatePackage()
        IntelEngine.NotifyStoryCooldown(QuestVictimNPC, Utility.GetCurrentGameTime())
        Core.DebugMsg("Story [quest/rescue]: victim " + QuestVictimNPC.GetDisplayName() + " placed at boss room in bleedout")
    EndIf

    ; === FIND_ITEM: spawn chest directly at boss anchor ===
    ; PlaceObjectAtMe on a persistent XMarker creates the ref inside the anchor's
    ; cell natively, even when that cell is unloaded. Avoids the
    ; spawn-at-player-then-MoveTo pattern which is unreliable for non-persistent refs.
    If QuestSubType == "find_item" && QuestItemName != ""
        ObjectReference chest = IntelEngine.SpawnQuestChest(bossAnchor, QuestItemName)
        If chest != None
            QuestItemChest = chest
            Core.DebugMsg("Story [quest/find_item]: chest with " + QuestItemName + " spawned at boss anchor")
        EndIf
    EndIf

    ; === COMBAT: spawn boss directly at boss anchor ===
    ; Same rationale as find_item chest — spawn at anchor so PlaceObjectAtMe
    ; places the new ref in the anchor's cell. Boss is the compass target, so
    ; the marker leads straight to where the enemies will spawn on cell load.
    If QuestSubType == "combat"
        Actor boss = IntelEngine.SpawnQuestBoss(bossAnchor, QuestEnemyType)
        If boss != None
            QuestBossNPC = boss
            StorageUtil.FormListAdd(Game.GetPlayer(), "Intel_QuestSpawnedNPCs", boss)
            QuestSpawnCount += 1
            Core.DebugMsg("Story [quest/combat]: boss spawned at boss anchor")
        EndIf
    EndIf

    ; Regular enemies are NOT spawned here — they need a loaded cell for AI init.
    ; They spawn when the boss room cell loads (CheckQuestProximity monitors
    ; QuestBossAnchor.Is3DLoaded() and spawns directly at the anchor).
    QuestPrePlaced = true
    Core.DebugMsg("Story [quest/" + QuestSubType + "]: pre-placed target at boss anchor in '" + QuestLocationName + "', enemies deferred to cell load")
EndFunction

; =============================================================================
; QUEST PROXIMITY + SPAWN + COMPLETION
; =============================================================================

Function CheckQuestProximity()
    If !QuestActive || QuestLocation == None || QuestGuideActive
        return
    EndIf

    ; Don't spawn enemies while the quest courier is still traveling to the player.
    ; ActiveStoryType == "quest" means the courier hasn't arrived and prompted yet.
    ; Without this, if the player is already at the quest location when the DM
    ; dispatches a quest, enemies spawn before the courier even reaches them.
    If ActiveStoryType == "quest"
        return
    EndIf

    If !QuestEnemiesSpawned
        ; === Pre-placed quests: spawn enemies/chest when boss room cell loads ===
        ; The boss anchor was set by PrePlaceQuestTargets (victim already MoveTo'd there).
        ; We wait for Is3DLoaded() so PlaceObjectAtMe works directly at the anchor —
        ; nothing ever appears near the player.
        If QuestPrePlaced && QuestBossAnchor != None
            ; Spawn trigger: boss anchor cell loaded OR player is near the victim.
            ; The anchor ref might be in a different cell than where the victim ended up
            ; (e.g., fort tower vs cave interior), so also check victim proximity.
            ; GUARD: targetNearby requires player to also be near QuestLocation.
            ; Without this, a boss/victim whose position reverts after save/reload
            ; (non-persistent PlaceObjectAtMe refs in unloaded cells) spawns enemies
            ; wherever the player happens to be — not at the dungeon.
            Bool bossLoaded = QuestBossAnchor.Is3DLoaded()
            Bool targetNearby = false
            If !bossLoaded && QuestLocation != None
                Float questDist = IntelEngine.GetDistance3D(Game.GetPlayer(), QuestLocation)
                Bool nearQuestArea = questDist < 4000.0
                If nearQuestArea && QuestSubType == "rescue" && QuestVictimNPC != None && QuestVictimNPC.Is3DLoaded()
                    targetNearby = Game.GetPlayer().GetDistance(QuestVictimNPC) < 2000.0
                ElseIf nearQuestArea && QuestSubType == "combat" && QuestBossNPC != None && QuestBossNPC.Is3DLoaded()
                    targetNearby = Game.GetPlayer().GetDistance(QuestBossNPC) < 2000.0
                EndIf
            EndIf
            If bossLoaded || targetNearby
                If targetNearby && !bossLoaded
                    Core.DebugMsg("Story [quest]: pre-placed target nearby but boss anchor not loaded - safety spawn")
                Else
                    Core.DebugMsg("Story [quest]: boss room cell loaded - spawning enemies/chest at anchor")
                EndIf
                ; Use pre-placed target as spawn point if anchor isn't loaded
                ObjectReference spawnPoint = QuestBossAnchor
                If targetNearby && !bossLoaded
                    If QuestSubType == "rescue" && QuestVictimNPC != None
                        spawnPoint = QuestVictimNPC as ObjectReference
                    ElseIf QuestSubType == "combat" && QuestBossNPC != None
                        spawnPoint = QuestBossNPC as ObjectReference
                    EndIf
                EndIf
                Actor player = Game.GetPlayer()

                ; Chest already placed at dispatch time (PrePlaceQuestTargets) — no need to spawn here

                ; Spawn enemies at spawn point. Disable before move to prevent detection
                ; system race (crash) and hide visual pop-in from the player.
                ; (Switched off only while the game does not hold their body yet, Core.HideNewcomer: the native
                ; makes them switched on, and switching off a body that is in the game is what crashed the game on
                ; a big mod list. Whoever has a body already stays where they were made.)
                Actor[] enemies = IntelEngine.SpawnQuestEnemies(spawnPoint, QuestEnemyType)
                Int i = 0
                While i < enemies.Length
                    If Core.HideNewcomer(enemies[i])
                        enemies[i].MoveTo(spawnPoint, Utility.RandomFloat(-300.0, 300.0), Utility.RandomFloat(-300.0, 300.0), 0.0)
                    EndIf
                    StorageUtil.FormListAdd(player, "Intel_QuestSpawnedNPCs", enemies[i])
                    i += 1
                EndWhile

                ; Spawn boss if not already pre-placed (combat pre-places boss at dispatch time)
                Actor boss = None
                If QuestBossNPC == None
                    boss = IntelEngine.SpawnQuestBoss(spawnPoint, QuestEnemyType)
                    If boss != None
                        If Core.HideNewcomer(boss)
                            boss.MoveTo(spawnPoint, Utility.RandomFloat(-150.0, 150.0), Utility.RandomFloat(-150.0, 150.0), 0.0)
                        EndIf
                        QuestBossNPC = boss
                        StorageUtil.FormListAdd(player, "Intel_QuestSpawnedNPCs", boss)
                    EndIf
                EndIf

                ; Apply bleedout BEFORE enabling enemies — generic NPCs can't survive a
                ; bandit room in combat. Order: lock passive + damage + pin + anim, THEN
                ; activate hostiles so they spawn into a room with a downed captive.
                If QuestSubType == "rescue" && QuestVictimNPC != None && !QuestVictimFreed && !QuestVictimInFurniture
                    QuestVictimNPC.SetNoBleedoutRecovery(true)
                    QuestVictimNPC.DamageActorValue("Health", QuestVictimNPC.GetActorValue("Health") + 100.0)
                    QuestVictimNPC.EvaluatePackage()
                    Core.DebugMsg("Story [quest/rescue]: re-applied bleedout on first 3D load")
                EndIf

                ; Find_item: chests created via PlaceObjectAtMe in unloaded cells
                ; don't sync script-added items to the inventory UI until first-open.
                ; Re-add the item now that the cell is loaded so the player sees it
                ; on their very first interaction.
                If QuestSubType == "find_item" && QuestItemChest != None && QuestItemName != ""
                    IntelEngine.EnsureQuestItemInChest(QuestItemChest, QuestItemName)
                    Core.DebugMsg("Story [quest/find_item]: ensured '" + QuestItemName + "' is in chest on first 3D load")
                EndIf

                ; Enable all enemies at their final positions (after all moves complete)
                i = 0
                While i < enemies.Length
                    enemies[i].EnableNoWait()
                    i += 1
                EndWhile
                If boss != None
                    boss.EnableNoWait()
                EndIf

                QuestSpawnCount = enemies.Length
                If QuestBossNPC != None
                    QuestSpawnCount += 1
                EndIf
                If QuestSpawnCount > 0
                    QuestEnemiesSpawned = true
                    Core.DebugMsg("Story [quest/" + QuestSubType + "]: spawned " + QuestSpawnCount + " " + QuestEnemyType + " at boss room")
                Else
                    ; Nobody could be put there (an enemy kind the game has no list for). The quest used to hang here
                    ; for good: nothing was "spawned", so nothing could ever be "cleared" ("the quest won't register as
                    ; completed"). It counts as placed, with nobody to fight: reaching the place ends it.
                    QuestEnemiesSpawned = true
                    Core.DebugMsg("Story [quest]: WARNING - no enemies could be placed at the boss room; reaching it completes the quest")
                EndIf
            EndIf
            return  ; Pre-placed quests don't use the proximity-based spawn path below
        EndIf

        ; Never spawn quest enemies while the player is in a safe interior (inn, shop, home).
        ; Is3DLoaded() on exterior markers can return true from inside a nearby building,
        ; which would spawn bandits in The Bannered Mare when the quest is at Nilheim.
        ; Exception 1: dangerous locations (dungeons, forts) always allow spawns.
        ; Exception 2: QuestDeferredToInterior means we detected a dungeon entrance near
        ; the quest marker. Some modded dungeons lack LocTypeDungeon keywords, so
        ; IsPlayerInDangerousLocation returns false. The deferred flag + Layer 4's
        ; location verification (below) together guard against wrong-dungeon spawns.
        Actor player = Game.GetPlayer()
        If player.IsInInterior() && !IntelEngine.IsPlayerInDangerousLocation() && !QuestDeferredToInterior
            return
        EndIf

        Bool atQuestArea = false
        ; --- Layer 1: 3D + distance ---
        ; Is3DLoaded() fires when the marker's 3D mesh is loaded — this includes
        ; nearby-but-different locations (e.g., Nilheim visible from Ivarstead).
        ; Add a distance gate: player must be within 4000 units (~58m) of the marker.
        If QuestLocation.Is3DLoaded()
            Float dist = IntelEngine.GetDistance3D(player, QuestLocation)
            If dist < 4000.0
                atQuestArea = true
            EndIf
        EndIf
        ; --- Layer 2: same cell ---
        If !atQuestArea
            Cell questCell = QuestLocation.GetParentCell()
            Cell playerCell = player.GetParentCell()
            If questCell != None && playerCell != None && questCell == playerCell
                atQuestArea = true
                Core.DebugMsg("Story [quest]: same-cell spawn fallback triggered")
            EndIf
        EndIf
        ; --- Layer 3: BGSLocation hierarchy ---
        ; Handles interior dungeons where QuestLocation is an exterior MapMarkerREF.
        ; IMPORTANT: BGSLocation for cities (Whiterun, Solitude) covers a huge area
        ; including farms, meaderies, and stables. Add a distance gate so we don't
        ; trigger at Honningbrew when the quest is at Whiterun city center.
        If !atQuestArea
            Location questLoc = QuestLocation.GetCurrentLocation()
            If questLoc != None && player.IsInLocation(questLoc)
                ; Verify player is reasonably close (within 6000 units = ~86m)
                Float locDist = IntelEngine.GetDistance3D(player, QuestLocation)
                If locDist < 6000.0
                    atQuestArea = true
                    Core.DebugMsg("Story [quest]: BGSLocation spawn fallback triggered (dist=" + locDist + ")")
                Else
                    Core.DebugMsg("Story [quest]: BGSLocation match but too far (" + locDist + " units) - waiting")
                EndIf
            EndIf
        EndIf
        ; --- Layer 4: deferred interior entry ---
        ; When we previously detected a dungeon entrance near the quest marker and
        ; deferred spawning, the player is now inside. The exterior marker may be
        ; unloaded (Layer 1 fails), in a different cell (Layer 2 fails), and BGSLocation
        ; hierarchy may not link the interior (Layer 3 fails).
        ; IMPORTANT: verify the player is in a dungeon connected to the quest location.
        ; Without this, entering ANY dungeon (even across Skyrim) would trigger spawns
        ; because QuestDeferredToInterior stays true until quest cleanup.
        ; NOTE: GetDistance3D is unreliable across interior/exterior worldspaces (different
        ; coordinate spaces). Use the quest exterior marker's linked door chain instead.
        If !atQuestArea && QuestDeferredToInterior && player.IsInInterior()
            ; Check if the quest location's exterior has a door whose destination cell
            ; matches the player's current cell (or is in the same BGSLocation).
            ; GetParentCell on interior refs returns the interior cell.
            ; If QuestLocation Is3DLoaded, the player is near the entrance — trust it.
            If QuestLocation.Is3DLoaded()
                atQuestArea = true
                Core.DebugMsg("Story [quest]: deferred interior entry - quest exterior still loaded (player near entrance)")
            Else
                ; Exterior unloaded but check if IsPlayerInDangerousLocation matches
                ; the quest location's BGSLocation hierarchy
                Location questLoc = QuestLocation.GetCurrentLocation()
                If questLoc != None && player.IsInLocation(questLoc)
                    atQuestArea = true
                    Core.DebugMsg("Story [quest]: deferred interior entry - BGSLocation match")
                Else
                    ; Last resort: the player entered SOME dungeon while deferred was set.
                    ; We can't reliably verify it's the quest dungeon without coordinate math.
                    ; Be conservative: do NOT spawn. The dungeon scan path (lines below)
                    ; will handle it once they go deeper and ScanAheadForAnchor finds something.
                    Core.DebugMsg("Story [quest]: deferred interior but can't verify quest dungeon - waiting for scan")
                EndIf
            EndIf
        EndIf
        If atQuestArea
            ; faction_battle: trigger battle system instead of spawning enemies
            If QuestSubType == "faction_battle" && QuestAlliedFaction != "" && !QuestBattleScheduled
                Core.DebugMsg("Story [quest/faction_battle]: player arrived at " + QuestLocationName + " - triggering battle")
                ; Use the validated enemy from dispatch (not re-derived) — prevents DM's choice being overridden
                String enemyFaction = QuestBattleEnemyFaction
                If enemyFaction == ""
                    ; Fallback for old saves where QuestBattleEnemyFaction wasn't set
                    enemyFaction = IntelEngine.GetFactionWarEnemy(QuestAlliedFaction)
                EndIf
                If enemyFaction != "" && enemyFaction != QuestAlliedFaction
                    IntelEngine_Battle battle = Core.Battle
                    If battle != None && !IntelEngine.IsBattleActive() && !battle.BattleScheduled
                        ; Set guards BEFORE calling StartBattleImmediate — it has Utility.Wait
                        ; calls inside SpawnWave that yield the thread, allowing CheckQuestProximity
                        ; to re-enter and trigger a second battle (which sees "busy" and kills the quest).
                        QuestBattleScheduled = true
                        QuestEnemiesSpawned = true  ; prevent normal spawn logic
                        ; Player agreed to fight — auto-join the allied faction
                        battle.QuestAutoJoinFaction = QuestAlliedFaction
                        battle.BattleSpawnAnchor = QuestLocation
                        battle.StartBattleImmediate(QuestAlliedFaction, enemyFaction, 0)
                        ; Verify the battle actually started
                        If !IntelEngine.IsBattleActive() && QuestBattleTries < 60
                            ; No ground for two armies where the player is just now (among houses, people about, a
                            ; lake): they are drawn up as soon as there is, as the player walks on. (The quest used
                            ; to fail on the spot.)
                            QuestBattleTries += 1
                            QuestBattleScheduled = false
                            QuestEnemiesSpawned = false
                            Core.DebugMsg("Story [quest/faction_battle]: the armies cannot be drawn up here yet (try " + QuestBattleTries + ")")
                            return
                        EndIf
                        If !IntelEngine.IsBattleActive()
                            Core.DebugMsg("Story [quest/faction_battle]: StartBattleImmediate failed, failing quest")
                            Debug.Notification(IntelEngine.L("The forces have already moved on."))
                            QuestBattleScheduled = false
                            QuestEnemiesSpawned = false
                            RemoveQuestMarker()
                            CleanupQuest()
                            return
                        EndIf
                        Core.DebugMsg("Story [quest/faction_battle]: battle started - " + QuestAlliedFaction + " vs " + enemyFaction)
                    Else
                        Core.DebugMsg("Story [quest/faction_battle]: battle system busy, granting partial credit")
                        Debug.Notification(IntelEngine.L("The fighting is already underway elsewhere."))
                        If QuestAlliedFaction != ""
                            IntelEngine.AdjustPlayerFactionStanding(QuestAlliedFaction, QUEST_STANDING_REWARD / 2)
                        EndIf
                        RemoveQuestMarker()
                        CleanupQuest()
                    EndIf
                Else
                    Core.DebugMsg("Story [quest/faction_battle]: no rival found for " + QuestAlliedFaction + ", failing quest")
                    String allyFailName = IntelEngine.GetFactionDisplayName(QuestAlliedFaction)
                    If allyFailName != ""
                        Debug.Notification(IntelEngine.L("The " + allyFailName + " held the field unopposed."))
                    EndIf
                    RemoveQuestMarker()
                    CleanupQuest()
                EndIf
                return
            EndIf
            If !player.IsInInterior()
                ; Player is outside near the quest marker.
                ; Check if there's a dungeon entrance nearby — if so, defer spawning
                ; so the player explores the dungeon and we spawn deep inside.
                If !QuestDeferredToInterior
                    If IntelEngine.HasNearbyDungeonEntrance(QuestLocation)
                        QuestDeferredToInterior = true
                        Core.DebugMsg("Story [quest]: dungeon entrance found, deferring spawn until player enters")
                    Else
                        ; Pure exterior camp — no dungeon nearby, spawn immediately
                        SpawnQuestEnemies()
                    EndIf
                Else
                    Core.DebugMsg("Story [quest]: waiting for player to enter dungeon")
                EndIf
            Else
                ; Player is in a dangerous interior. Scan cells AHEAD (through
                ; doors) for cages, shackles, boss chests — anything that makes
                ; a good anchor. Place victim + enemies there immediately.
                ; The anchor is always 1+ door ahead = invisible to player.
                Cell currentCell = player.GetParentCell()
                If QuestDungeonLastCell == None
                    QuestDungeonLastCell = currentCell
                    QuestDungeonDepth = 0
                ElseIf currentCell != QuestDungeonLastCell
                    QuestDungeonLastCell = currentCell
                    QuestDungeonDepth += 1
                EndIf
                Core.DebugMsg("Story [quest]: dungeon depth " + QuestDungeonDepth + ", scanning ahead...")

                ; Scan cells beyond doors for cages/landmarks
                ObjectReference aheadAnchor = IntelEngine.ScanAheadForAnchor(player)
                If aheadAnchor != None
                    ; Found a cage/landmark in the next cell — place everything there
                    Core.DebugMsg("Story [quest]: anchor found ahead! Placing victim + enemies")
                    QuestBossAnchor = aheadAnchor

                    ; Place victim at anchor (rescue). Cell is loaded here (player is
                    ; inside the dungeon), so SetDontMove + damage apply reliably. Package
                    ; override for consistency with dispatch-time placement.
                    If QuestSubType == "rescue" && QuestVictimNPC != None
                        Core.RemoveIntelPackages(QuestVictimNPC, false)
                        QuestVictimNPC.MoveTo(aheadAnchor, 0.0, 0.0, 0.0)
                        PO3_SKSEFunctions.SetLinkedRef(QuestVictimNPC, aheadAnchor, Core.IntelEngine_TravelTarget)
                        ActorUtil.AddPackageOverride(QuestVictimNPC, Core.SandboxNearPlayerPackage, Core.PRIORITY_TRAVEL, 1)
                        RememberVictimEssential(QuestVictimNPC)
                        QuestVictimNPC.GetActorBase().SetEssential(true)
                        QuestVictimNPC.SetNoBleedoutRecovery(true)
                        ; DamageActorValue + EvaluatePackage reliably triggers bleedout
                        ; state + kneel animation on essential actors.
                        QuestVictimNPC.DamageActorValue("Health", QuestVictimNPC.GetActorValue("Health") + 100.0)
                        QuestVictimNPC.EvaluatePackage()
                        IntelEngine.NotifyStoryCooldown(QuestVictimNPC, Utility.GetCurrentGameTime())
                        ; Move marker to victim immediately
                        If QuestTargetAlias != None
                            QuestTargetAlias.ForceRefTo(QuestVictimNPC)
                            SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, false)
                            Utility.Wait(0.1)
                            SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, true)
                        EndIf
                        Core.DebugMsg("Story [quest/rescue]: victim placed at ahead anchor in bleedout")
                    EndIf

                    ; Place chest at anchor (find_item)
                    If QuestSubType == "find_item" && QuestItemName != "" && QuestItemChest == None
                        ObjectReference chest = IntelEngine.SpawnQuestChest(aheadAnchor, QuestItemName)
                        If chest != None
                            QuestItemChest = chest
                            If QuestTargetAlias != None
                                QuestTargetAlias.ForceRefTo(QuestItemChest)
                                SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, false)
                                Utility.Wait(0.1)
                                SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, true)
                            EndIf
                            Core.DebugMsg("Story [quest/find_item]: chest placed at ahead anchor")
                        EndIf
                    EndIf

                    ; Spawn enemies at anchor. Disable before move to prevent detection crash.
                    ; (Only while the game does not hold their body yet: Core.HideNewcomer.)
                    Actor[] enemies = IntelEngine.SpawnQuestEnemies(aheadAnchor, QuestEnemyType)
                    Int idx = 0
                    While idx < enemies.Length
                        If Core.HideNewcomer(enemies[idx])
                            enemies[idx].MoveTo(aheadAnchor, Utility.RandomFloat(-300.0, 300.0), Utility.RandomFloat(-300.0, 300.0), 0.0)
                        EndIf
                        StorageUtil.FormListAdd(player, "Intel_QuestSpawnedNPCs", enemies[idx])
                        idx += 1
                    EndWhile
                    Actor boss = IntelEngine.SpawnQuestBoss(aheadAnchor, QuestEnemyType)
                    If boss != None
                        If Core.HideNewcomer(boss)
                            boss.MoveTo(aheadAnchor, Utility.RandomFloat(-150.0, 150.0), Utility.RandomFloat(-150.0, 150.0), 0.0)
                        EndIf
                        QuestBossNPC = boss
                        StorageUtil.FormListAdd(player, "Intel_QuestSpawnedNPCs", boss)
                    EndIf
                    ; Enable all at final positions
                    idx = 0
                    While idx < enemies.Length
                        enemies[idx].EnableNoWait()
                        idx += 1
                    EndWhile
                    If boss != None
                        boss.EnableNoWait()
                    EndIf
                    QuestSpawnCount = enemies.Length
                    If boss != None
                        QuestSpawnCount += 1
                    EndIf
                    If QuestSpawnCount > 0
                        QuestEnemiesSpawned = true
                    EndIf
                    QuestPrePlaced = true
                    Core.DebugMsg("Story [quest/" + QuestSubType + "]: placed " + QuestSpawnCount + " enemies at ahead anchor")
                Else
                    ; No anchor found this tick — track failed scans
                    QuestDungeonScanFails += 1
                    If QuestDungeonDepth >= 3 || QuestDungeonScanFails >= 5
                        ; Enough attempts — spawn near player as last resort
                        Core.DebugMsg("Story [quest]: no anchors found (depth=" + QuestDungeonDepth + ", scans=" + QuestDungeonScanFails + ") - using fallback spawn")
                        SpawnQuestEnemies()
                    EndIf
                EndIf
            EndIf
        EndIf
    Else
        ; faction_battle: monitor for battle end (quest completes when battle finishes)
        If QuestBattleScheduled
            If !IntelEngine.StoryLoadRecovered()
                Core.DebugMsg("[diag:load-recovery] battle quest timer check")
            EndIf
            ; Second buildup notification — fires once during the waiting period
            Float battleElapsed = Utility.GetCurrentGameTime() - QuestGuideStartTime
            If battleElapsed > BATTLE_BUILDUP_NOTIFY_MIN && battleElapsed < BATTLE_BUILDUP_NOTIFY_MAX && QuestSpawnAttempts == 0
                QuestSpawnAttempts = 1  ; prevent repeat
                Debug.Notification(IntelEngine.L("You hear the clink of armor ahead."))
            EndIf
            ; Third dramatic beat: fire once when battle actually starts
            If IntelEngine.IsBattleActive() && QuestSpawnAttempts < 2
                QuestSpawnAttempts = 2
                Debug.Notification(IntelEngine.L("Sounds of fighting carry from up ahead."))
            EndIf
            ; Minimum delay: don't check for completion until battle has had time to start
            If battleElapsed < BATTLE_MIN_START_DELAY
                return
            EndIf
            If !IntelEngine.IsBattleActive() && (Core.Battle == None || !Core.Battle.BattleScheduled)
                Core.DebugMsg("Story [quest/faction_battle]: battle ended, completing quest. QuestActive=" + QuestActive + " IsActive=" + IsActive + " IsNPCStoryActive=" + IsNPCStoryActive)
                OnQuestComplete()
                Core.DebugMsg("Story [quest/faction_battle]: OnQuestComplete returned. QuestActive=" + QuestActive + " IsActive=" + IsActive)
            EndIf
            return
        EndIf
        If QuestSubType == "find_item"
            ; Find item: complete when player takes the specific quest item (enemies optional)
            If QuestItemChest != None && QuestItemName != "" && !IntelEngine.IsQuestItemInChest(QuestItemChest, QuestItemName)
                Core.DebugMsg("Story [quest/find_item]: quest item '" + QuestItemName + "' retrieved from chest")
                OnQuestComplete()
            EndIf
        ElseIf QuestSubType == "rescue"
            ; === Maintenance: furniture scan (once) + state re-apply (every tick) ===
            ; Runs before completion checks so victim state is correct when player arrives.
            If !QuestVictimFreed && QuestVictimNPC != None && QuestVictimNPC.Is3DLoaded()
                ; One-time furniture scan when victim's cell preloads
                If QuestPrePlaced && !QuestFurnitureScanned
                    QuestFurnitureScanned = true
                    ObjectReference usableFurn = IntelEngine.FindUsablePrisonerFurniture(QuestVictimNPC)
                    If usableFurn != None
                        ; Switch from bleedout to furniture: recover health first
                        QuestVictimNPC.SetNoBleedoutRecovery(false)
                        QuestVictimNPC.RestoreActorValue("Health", 500.0)
                        QuestVictimNPC.SetRestrained(false)
                        QuestVictimNPC.SetDontMove(false)
                        QuestVictimNPC.MoveTo(usableFurn, 0.0, 0.0, 0.0)
                        usableFurn.Activate(QuestVictimNPC)
                        QuestVictimNPC.SetDontMove(true)
                        QuestVictimInFurniture = true
                        Core.DebugMsg("Story [quest/rescue]: victim activated usable furniture in boss room")
                    Else
                        ObjectReference prisonFurn = IntelEngine.FindPrisonerFurniture(QuestVictimNPC)
                        If prisonFurn != None
                            QuestVictimNPC.MoveTo(prisonFurn, 0.0, 0.0, 0.0)
                            Core.DebugMsg("Story [quest/rescue]: nudged victim to decorative prison prop in boss room")
                        EndIf
                        QuestVictimNPC.SetNoBleedoutRecovery(true)
                        QuestVictimNPC.DamageActorValue("Health", QuestVictimNPC.GetActorValue("Health") + 100.0)
                        QuestVictimNPC.EvaluatePackage()
                    EndIf
                EndIf
                ; Per-tick state re-apply. SetDontMove only for furniture — on bleedout
                ; victims it blocks the fall-to-kneel animation.
                If QuestVictimInFurniture
                    QuestVictimNPC.SetDontMove(true)
                Else
                    QuestVictimNPC.SetNoBleedoutRecovery(true)
                    If QuestVictimNPC.GetActorValue("Health") > 1.0
                        QuestVictimNPC.DamageActorValue("Health", QuestVictimNPC.GetActorValue("Health") + 100.0)
                        QuestVictimNPC.EvaluatePackage()
                        Core.DebugMsg("Story [quest/rescue]: re-applied bleedout to " + QuestVictimNPC.GetDisplayName())
                    EndIf
                EndIf
            EndIf

            ; === Completion checks ===
            If QuestVictimNPC != None && QuestVictimNPC.IsDead()
                Core.DebugMsg("Story [quest/rescue]: victim " + QuestVictimName + " died - quest failed")
                OnQuestFailed()
            ElseIf AreAllQuestEnemiesDead() && IsAreaClearOfHostiles()
                ; Auto-complete: all quest enemies dead + area clear
                If !QuestVictimFreed
                    FreeQuestVictim()
                EndIf
                OnQuestComplete()
            ElseIf !QuestVictimFreed && QuestVictimNPC != None && QuestVictimNPC.Is3DLoaded()
                ; Manual free: player walks up to victim (200 units) while NOT in combat — fallback if enemies are stuck
                Actor player = Game.GetPlayer()
                If !player.IsInCombat() && player.GetDistance(QuestVictimNPC) < 200.0
                    FreeQuestVictim()
                    OnQuestComplete()
                EndIf
            EndIf
        Else
            ; Combat: enemies dead → complete
            If AreAllQuestEnemiesDead()
                OnQuestComplete()
            EndIf
        EndIf
    EndIf
EndFunction

Function SpawnQuestEnemies()
    If QuestEnemiesSpawned
        return
    EndIf

    ; A dragon is never put indoors: while the player is inside, it waits (no attempt is counted).
    If QuestEnemyType == "dragon" && Game.GetPlayer().IsInInterior()
        return
    EndIf
    QuestSpawnAttempts += 1

    ; Determine spawn anchors. Rescue uses SEPARATE anchors for victim (deep) and
    ; enemies (near player). Other types use a single anchor for both.
    ; For exteriors: use the quest location marker directly.
    Actor player = Game.GetPlayer()
    ObjectReference victimAnchor = QuestLocation
    ObjectReference enemyAnchor = QuestLocation
    If player.IsInInterior()
        ; No safe-interior re-check here — CheckQuestProximity already validated
        ; the location via the 4-layer proximity system + safe interior guard.
        ; Double-gating caused enemies to never spawn in dungeons whose deeper
        ; cells lacked LocTypeDungeon keywords (common in modded content).
        If QuestSubType == "rescue"
            ; Deep scan: follows doors to adjacent cells for prisoner furniture
            ObjectReference rescuePoint = IntelEngine.FindRescueAnchor(player)
            If rescuePoint != None
                victimAnchor = rescuePoint
                enemyAnchor = player    ; enemies between player and victim
                Core.DebugMsg("Story [quest/rescue]: victim deep at rescue anchor, enemies near player")
            Else
                ; No rescue anchor — spawn near player (we're inside the quest dungeon).
                ; Can't use QuestLocation — it's an exterior marker, wrong worldspace.
                victimAnchor = player
                enemyAnchor = player
                Core.DebugMsg("Story [quest/rescue]: no rescue anchor, spawning near player (interior fallback)")
            EndIf
        Else
            ; find_item / combat: deeper dungeon point, or offset from player as last resort
            ObjectReference deeperPoint = IntelEngine.FindDeeperSpawnPoint(player)
            If deeperPoint != None
                victimAnchor = deeperPoint
                enemyAnchor = deeperPoint
                Core.DebugMsg("Story [quest/" + QuestSubType + "]: spawning at dungeon landmark")
            Else
                ; No landmarks found. We're confirmed inside the quest dungeon (Layer 4
                ; verified proximity). Spawn ahead of the player — not ON them (jarring)
                ; and not at QuestLocation (exterior marker = wrong worldspace).
                ; Using player as anchor with offset in MoveTo calls downstream.
                victimAnchor = player
                enemyAnchor = player
                Core.DebugMsg("Story [quest/" + QuestSubType + "]: no landmarks found, spawning near player (interior fallback)")
            EndIf
        EndIf
    EndIf

    ; === Rescue sub-type: teleport victim DEEP inside ===
    If QuestSubType == "rescue" && QuestVictimNPC != None
        ; Strip all packages BEFORE teleport+restrain (packages can override restraint)
        Core.RemoveIntelPackages(QuestVictimNPC, false)
        QuestVictimNPC.MoveTo(victimAnchor, 0.0, 0.0, 0.0, false)
        ; Package override pins her at victimAnchor so her template package can't
        ; pull her home. No SetDontMove — it blocks the bleedout fall-to-kneel
        ; transition; bleedout is self-immobilizing via engine.
        PO3_SKSEFunctions.SetLinkedRef(QuestVictimNPC, victimAnchor, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(QuestVictimNPC, Core.SandboxNearPlayerPackage, Core.PRIORITY_TRAVEL, 1)
        ; Protect victim from death — always make essential for bleedout
        RememberVictimEssential(QuestVictimNPC)
        QuestVictimNPC.GetActorBase().SetEssential(true)
        ; DamageActorValue + EvaluatePackage triggers bleedout state + kneel anim on essentials.
        QuestVictimNPC.SetNoBleedoutRecovery(true)
        QuestVictimNPC.DamageActorValue("Health", QuestVictimNPC.GetActorValue("Health") + 100.0)
        QuestVictimNPC.EvaluatePackage()
        Core.DebugMsg("Story [quest/rescue]: placed victim " + QuestVictimNPC.GetDisplayName() + " in bleedout")
        ; Apply story cooldown to the victim so they can't be re-kidnapped soon
        IntelEngine.NotifyStoryCooldown(QuestVictimNPC, Utility.GetCurrentGameTime())
        ; Move quest marker to the victim and refresh display
        If QuestTargetAlias != None
            QuestTargetAlias.ForceRefTo(QuestVictimNPC)
            SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, false)
            Utility.Wait(0.1)
            SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, true)
            Core.DebugMsg("Story [quest/rescue]: quest marker moved to victim")
        EndIf
    EndIf

    ; === Find item sub-type: spawn chest with item ===
    ; (Once: this function runs again when the enemy spawn below fails, and every run used to add another
    ; chest with the quest item and another boss, the earlier ones left behind for good.)
    If QuestSubType == "find_item" && QuestItemName != "" && QuestItemChest == None
        ObjectReference chest = IntelEngine.SpawnQuestChest(victimAnchor, QuestItemName)
        If chest != None
            QuestItemChest = chest
            Core.DebugMsg("Story [quest/find_item]: placed chest with " + QuestItemName + " at " + QuestLocationName)
            ; Move quest marker to the chest and refresh display
            If QuestTargetAlias != None
                QuestTargetAlias.ForceRefTo(QuestItemChest)
                SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, false)
                Utility.Wait(0.1)
                SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, true)
                Core.DebugMsg("Story [quest/find_item]: quest marker moved to chest")
            EndIf
            ; Spawn boss near the chest (mandatory for find_item)
            Actor boss = IntelEngine.SpawnQuestBoss(QuestItemChest, QuestEnemyType)
            If boss != None
                QuestBossNPC = boss
                StorageUtil.FormListAdd(player, "Intel_QuestSpawnedNPCs", boss)
                QuestSpawnCount += 1
                Core.DebugMsg("Story [quest/find_item]: spawned boss near chest")
            EndIf
        Else
            Core.DebugMsg("Story [quest/find_item]: WARNING - chest spawn failed for " + QuestItemName)
        EndIf
    EndIf

    ; === Spawn enemies at anchor with offset spread (prevent clipping) ===
    Actor[] spawnedActors = IntelEngine.SpawnQuestEnemies(enemyAnchor, QuestEnemyType)
    Int regularCount = spawnedActors.Length
    QuestSpawnCount += regularCount

    If regularCount > 0
        ; Disable, spread with offsets, then enable (same pattern as pre-placed path: switched off only while the
        ; game does not hold their body yet, Core.HideNewcomer)
        Int i = 0
        While i < regularCount
            If Core.HideNewcomer(spawnedActors[i])
                spawnedActors[i].MoveTo(enemyAnchor, Utility.RandomFloat(-300.0, 300.0), Utility.RandomFloat(-300.0, 300.0), 0.0)
            EndIf
            StorageUtil.FormListAdd(player, "Intel_QuestSpawnedNPCs", spawnedActors[i])
            i += 1
        EndWhile
        i = 0
        While i < regularCount
            spawnedActors[i].EnableNoWait()
            i += 1
        EndWhile

        ; Spawn boss if not already pre-placed
        If QuestBossNPC == None
            Actor boss = IntelEngine.SpawnQuestBoss(enemyAnchor, QuestEnemyType)
            If boss != None
                If Core.HideNewcomer(boss)
                    boss.MoveTo(enemyAnchor, Utility.RandomFloat(-150.0, 150.0), Utility.RandomFloat(-150.0, 150.0), 0.0)
                EndIf
                QuestBossNPC = boss
                StorageUtil.FormListAdd(player, "Intel_QuestSpawnedNPCs", boss)
                QuestSpawnCount += 1
                boss.EnableNoWait()
            EndIf
        EndIf

        QuestEnemiesSpawned = true
        Core.DebugMsg("Story [quest/" + QuestSubType + "]: spawned " + QuestSpawnCount + " " + QuestEnemyType + " at " + QuestLocationName)

        ; Update compass to boss for combat quests (marker was on entrance before enemies spawned)
        If QuestSubType == "combat" && QuestBossNPC != None && QuestTargetAlias != None
            QuestTargetAlias.ForceRefTo(QuestBossNPC)
            SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, false)
            Utility.Wait(0.1)
            SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, true)
            Core.DebugMsg("Story [quest/combat]: quest marker moved to boss")
        EndIf
    ElseIf QuestSpawnAttempts >= 3
        ; Safety net: after 3 failed spawn attempts, grant partial completion.
        ; The player traveled here — reward the effort even if spawns failed.
        Core.DebugMsg("Story [quest]: spawn failed after 3 attempts, granting partial completion")
        Debug.Notification(IntelEngine.L("The area is quiet. The threat seems to have moved on."))
        If QuestGiver != None && QuestEnemyType != "" && QuestLocationName != ""
            Core.InjectFact(QuestGiver, "learned that " + Game.GetPlayer().GetDisplayName() + " traveled to " + QuestLocationName + " but the " + QuestEnemyType + " threat had already dispersed")
        EndIf
        ; Partial standing reward for showing up (half of normal quest reward)
        If QuestAlliedFaction != "" && QuestSubType != "faction_battle"
            IntelEngine.AdjustPlayerFactionStanding(QuestAlliedFaction, QUEST_STANDING_REWARD / 2)
            String allyName = IntelEngine.GetFactionDisplayName(QuestAlliedFaction)
            If allyName != ""
                Debug.Notification(IntelEngine.L("The " + allyName + " acknowledge your willingness to help."))
            EndIf
        EndIf
        RemoveQuestMarker(true)
        CleanupQuest()
    Else
        Core.DebugMsg("Story [quest]: Failed to spawn " + QuestEnemyType + " (attempt " + QuestSpawnAttempts + "/3)")
    EndIf
EndFunction

Bool Function AreAllQuestEnemiesDead()
    Actor player = Game.GetPlayer()
    Int count = StorageUtil.FormListCount(player, "Intel_QuestSpawnedNPCs")
    If count == 0
        return false
    EndIf
    Int i = 0
    While i < count
        Actor spawned = StorageUtil.FormListGet(player, "Intel_QuestSpawnedNPCs", i) as Actor
        ; Treat None, dead, deleted, or disabled enemies as "gone" — prevents quest
        ; hanging forever if enemies clipped into geometry or fell through the world.
        If spawned != None && !spawned.IsDead() && !spawned.IsDeleted() && !spawned.IsDisabled()
            return false
        EndIf
        i += 1
    EndWhile
    return true
EndFunction

Bool Function IsAreaClearOfHostiles()
    {Returns false if any living hostile NPC is near the rescue victim.
    Uses MiscUtil.ScanCellNPCs to scan ALL nearby actors, not just quest-spawned.}
    If QuestVictimNPC == None
        return true
    EndIf
    Actor player = Game.GetPlayer()
    Actor[] nearbyNPCs = MiscUtil.ScanCellNPCs(QuestVictimNPC, 3000.0)
    Int i = 0
    While i < nearbyNPCs.Length
        Actor npc = nearbyNPCs[i]
        If npc != player && npc != QuestVictimNPC && npc.IsHostileToActor(player)
            return false
        EndIf
        i += 1
    EndWhile
    return true
EndFunction

Function FreeQuestVictim()
    If QuestVictimNPC == None || QuestVictimFreed
        return
    EndIf
    QuestVictimFreed = true
    IntelEngine_Courtship.Freed(QuestVictimNPC)
    If QuestVictimInFurniture
        ; Furniture victim: exit the furniture by moving to self
        QuestVictimNPC.SetDontMove(false)
        QuestVictimNPC.MoveTo(QuestVictimNPC)
        QuestVictimNPC.EvaluatePackage()
        Core.DebugMsg("Story [quest/rescue]: victim " + QuestVictimNPC.GetDisplayName() + " freed from furniture")
    Else
        ; Bleedout victim: unpin and recover from bleedout
        QuestVictimNPC.SetDontMove(false)
        QuestVictimNPC.SetNoBleedoutRecovery(false)
        Core.DebugMsg("Story [quest/rescue]: victim " + QuestVictimNPC.GetDisplayName() + " freed from bleedout")
    EndIf
    ; Heal victim fully after freeing
    QuestVictimNPC.RestoreActorValue("Health", 500.0)
    Core.NotifyPlayer(QuestVictimNPC.GetDisplayName() + " has been freed!")
EndFunction

Function OnQuestComplete()
    ; Re-entrant guard: battle poll + story tick can both call CheckQuestProximity simultaneously
    If !QuestActive
        return
    EndIf
    QuestActive = false  ; prevent double-completion from concurrent calls

    ; A thing done at a faction's asking counts with it (the ladder, Ranks.h). A battle fought for it counts by the
    ; battle itself.
    If QuestAlliedFaction != "" && QuestSubType != "faction_battle"
        String risen = IntelEngine.PlayerDidFor(QuestAlliedFaction, "quest")
        If risen != ""
            Debug.Notification(IntelEngine.L(IntelEngine.BattleSay("promoted", QuestAlliedFaction, "", risen)))
        EndIf
    EndIf

    Core.DebugMsg("Story [quest/" + QuestSubType + "]: Completed at " + QuestLocationName + "!")

    String playerName = Game.GetPlayer().GetDisplayName()

    If QuestSubType == "rescue"
        ; Double-check victim is alive — IsDead() can lag behind bleedout/kill-cam
        If QuestVictimNPC != None && QuestVictimNPC.IsDead()
            Core.DebugMsg("Story [quest/rescue]: victim died before completion could finalize - redirecting to failed")
            OnQuestFailed()
            return
        EndIf
        Core.NotifyPlayer("Rescue completed!")
        If QuestGiver != None
            Core.InjectFact(QuestGiver, "learned that " + playerName + " rescued " + QuestVictimName + " from " + QuestEnemyType + " at " + QuestLocationName)
        EndIf
        If QuestVictimNPC != None
            ; Who came for them is what happened: both texts say so, whoever the player was to them. Low interaction
            ; counts cannot establish a first meeting, so whether the two had met is left to the victim's own memories.
            String rescued = "was rescued by " + playerName + " from " + QuestEnemyType + " captivity at " + QuestLocationName
            String freed = "was just freed from " + QuestEnemyType + " captivity by " + playerName
            If IntelEngine.GetPlayerInteractionCount(QuestVictimNPC) < 2
                rescued += ". Whether I know " + playerName + ", or their name, is as I remember it"
                freed += ". Whether " + QuestVictimName + " knows " + playerName + "'s name is theirs to remember"
            EndIf
            Core.InjectFact(QuestVictimNPC, rescued)
            StorageUtil.SetStringValue(QuestVictimNPC, "Intel_RescueNarration", freed)
            ; Restore essential state now (before sandbox)
            Int wasEssential = StorageUtil.GetIntValue(QuestVictimNPC, "Intel_WasEssential", -1)
            If wasEssential >= 0
                QuestVictimNPC.GetActorBase().SetEssential(wasEssential as Bool)
                StorageUtil.UnsetIntValue(QuestVictimNPC, "Intel_WasEssential")
            EndIf
            ; Store rescue metadata for post-rescue death detection.
            ; CheckRescuedNPCDeaths monitors this list beyond linger release.
            If QuestGiver != None
                StorageUtil.SetFormValue(QuestVictimNPC, "Intel_RescueQuestGiver", QuestGiver)
                StorageUtil.SetStringValue(QuestVictimNPC, "Intel_RescuePlayerName", playerName)
                StorageUtil.SetFloatValue(QuestVictimNPC, "Intel_RescueTime", Utility.GetCurrentGameTime())
                ; Track in persistent list — survives linger cleanup
                Actor trackedPlayer = Game.GetPlayer()
                If StorageUtil.FormListFind(trackedPlayer, "Intel_RecentlyRescuedNPCs", QuestVictimNPC as Form) < 0
                    StorageUtil.FormListAdd(trackedPlayer, "Intel_RecentlyRescuedNPCs", QuestVictimNPC as Form)
                EndIf
            EndIf
            ; Two-phase walk-to-player: Phase 1 TravelPackage_Walk actively paths her
            ; toward the player; Phase 2 swaps to SandboxNearPlayerPackage once she's
            ; within LINGER_APPROACH_DISTANCE. Handled by CheckStoryLingerCleanup, same
            ; approach flag Travel uses so the behavior matches "wait for player" arrivals.
            ; Narration fires on proximity (~400 units) regardless of which package is active.
            ; (Our own overrides only: this is a step inside the running quest.)
            Core.RemoveIntelPackages(QuestVictimNPC, false)
            PO3_SKSEFunctions.SetLinkedRef(QuestVictimNPC, Game.GetPlayer() as ObjectReference, Core.IntelEngine_TravelTarget)
            ActorUtil.AddPackageOverride(QuestVictimNPC, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
            StorageUtil.SetIntValue(QuestVictimNPC, "Intel_MeetingLingerApproaching", 1)
            Utility.Wait(0.1)
            QuestVictimNPC.EvaluatePackage()
            StartStoryLinger(QuestVictimNPC)
            ; Mark victim as handled — CleanupQuest won't teleport them
            QuestVictimNPC = None
        EndIf
    ElseIf QuestSubType == "find_item"
        Core.NotifyPlayer("You claim the " + QuestItemDesc + ".")
        If QuestGiver != None
            Core.InjectFact(QuestGiver, "learned that " + playerName + " found " + QuestItemDesc + " at " + QuestLocationName)
        EndIf
    ElseIf QuestSubType == "faction_battle"
        ; C++ handles: political event recording, fact text building, notification
        String completionJson = IntelEngine.RecordFactionBattleCompletion(QuestAlliedFaction, QuestLocationName, playerName, QuestBattleEnemyFaction)
        String completionNotif = IntelEngine.StoryResponseGetField(completionJson, "notification")
        If completionNotif != ""
            Debug.Notification(IntelEngine.L(completionNotif))
        EndIf
        ; Papyrus-only: inject facts into loaded actors (requires Actor handles)
        If QuestGiver != None
            Core.InjectFact(QuestGiver, IntelEngine.StoryResponseGetField(completionJson, "questGiverFact"))
        EndIf
        String leaderFact = IntelEngine.StoryResponseGetField(completionJson, "leaderFact")
        If leaderFact != ""
            Actor[] leaders = IntelEngine.GetFactionLeaderActors(QuestAlliedFaction)
            Int li = 0
            While li < leaders.Length
                If leaders[li] && leaders[li] != QuestGiver
                    Core.InjectFact(leaders[li], leaderFact)
                EndIf
                li += 1
            EndWhile
        EndIf
        ; Standing handled entirely by the battle system (ApplyPostBattleStanding)
    Else
        Core.NotifyPlayer("The threat has been dealt with.")
        If QuestGiver != None
            Core.InjectFact(QuestGiver, "learned that " + playerName + " dealt with the " + QuestEnemyType + " threat at " + QuestLocationName)
        EndIf
    EndIf

    ; Extract enemy faction ID once (used for guide fact + standing rewards)
    String enemyFactionId = IntelEngine.ExtractFactionId(QuestEnemyType)
    String enemyFactionDisplayName = ""
    If enemyFactionId != ""
        enemyFactionDisplayName = IntelEngine.GetFactionDisplayName(enemyFactionId)
    EndIf

    ; Guide NPC also learns about the outcome (if different from quest giver)
    If QuestGuideNPC != None && QuestGuideNPC != QuestGiver
        String guideEnemyDesc = QuestEnemyType
        If enemyFactionDisplayName != ""
            guideEnemyDesc = enemyFactionDisplayName + " soldiers"
        EndIf
        Core.InjectFact(QuestGuideNPC, "witnessed " + playerName + " clear the " + guideEnemyDesc + " at " + QuestLocationName)
    EndIf

    ; Faction standing rewards — driven by QuestAlliedFaction being set (faction quest sub-types
    ; are normalized to combat/rescue but keep the allied faction for standing adjustment).
    ; Skip for faction_battle — the battle system handles standing via ApplyPostBattleStanding.
    If QuestAlliedFaction != "" && QuestSubType != "faction_battle"
        If enemyFactionId != ""
            IntelEngine.AdjustPlayerFactionStanding(enemyFactionId, QUEST_STANDING_PENALTY)
            Core.DebugMsg("Story [quest/" + QuestSubType + "]: Standing " + QUEST_STANDING_PENALTY + " with " + enemyFactionId)
        EndIf
        IntelEngine.AdjustPlayerFactionStanding(QuestAlliedFaction, QUEST_STANDING_REWARD)
        Core.DebugMsg("Story [quest/" + QuestSubType + "]: Standing +" + QUEST_STANDING_REWARD + " with " + QuestAlliedFaction)
        ; Single immersive notification covering both effects
        String allyName = IntelEngine.GetFactionDisplayName(QuestAlliedFaction)
        If allyName != ""
            Int standingRoll = Utility.RandomInt(0, 2)
            If standingRoll == 0
                Debug.Notification(IntelEngine.L("Your name carries weight among the " + allyName + "."))
            ElseIf standingRoll == 1
                Debug.Notification(IntelEngine.L("The " + allyName + " speak your name with respect."))
            Else
                Debug.Notification(IntelEngine.L("Word of your deeds reaches the " + allyName + "."))
            EndIf
        EndIf
    EndIf

    RemoveQuestMarker(true)
    CleanupQuest()
EndFunction

Function OnQuestFailed()
    Core.DebugMsg("Story [quest/" + QuestSubType + "]: Failed at " + QuestLocationName + " - victim died")

    Core.NotifyPlayer(QuestVictimName + " didn't make it.")
    If QuestGiver != None
        ; IsDead confirms the loss, not a killer, the place of death or who tried to help.
        Core.InjectFact(QuestGiver, "learned that " + QuestVictimName + " died before the rescue was complete")
    EndIf

    RemoveQuestMarker()
    CleanupQuest()
EndFunction

Bool Property QuestExpiryWarned = false Auto Hidden

Function CheckQuestExpiry()
    If !QuestActive || QuestStartTime <= 0.0
        return
    EndIf
    If !IntelEngine.StoryLoadRecovered()
        Core.DebugMsg("[diag:load-recovery] quest expiry timer check")
    EndIf
    ; No limit: neither the warning nor the end. A scheduled battle still ends by its own time, and so does whoever dies.
    If QuestNoTimeLimit
        QuestTimeLifted = true
        return
    EndIf
    If QuestTimeLifted
        QuestLimitBack()
    EndIf
    Float elapsed = Utility.GetCurrentGameTime() - QuestStartTime
    ; Warning at 75% of expiry time
    If !QuestExpiryWarned && elapsed > (QUEST_EXPIRY_DAYS * 0.75)
        QuestExpiryWarned = true
        Debug.Notification(IntelEngine.L("You should hurry - the situation won't hold much longer."))
    EndIf
    If elapsed > QUEST_EXPIRY_DAYS
        Core.DebugMsg("Story [quest/" + QuestSubType + "]: Expired after " + QUEST_EXPIRY_DAYS + " days")
        ; Elapsed time is evidence of a deadline passing, never of anyone's efforts or feelings.
        If QuestSubType == "rescue"
            If QuestGiver != None
                Core.InjectFact(QuestGiver, "reached the end of the time set aside for the rescue of " + QuestVictimName)
            EndIf
            ; Victim escape fact is handled by CleanupQuest
        ElseIf QuestSubType == "find_item"
            If QuestGiver != None
                Core.InjectFact(QuestGiver, "reached the end of the time set aside to find " + QuestItemDesc + " at " + QuestLocationName)
            EndIf
        ElseIf QuestSubType == "faction_battle"
            If QuestGiver != None
                String allyNameExpiry = IntelEngine.GetFactionDisplayName(QuestAlliedFaction)
                Core.InjectFact(QuestGiver, "reached the end of the time set aside to assist the " + allyNameExpiry + " at " + QuestLocationName)
            EndIf
            ; Cancel the scheduled battle if it hasn't started yet
            If QuestBattleScheduled && Core.Battle != None && Core.Battle.BattleScheduled && !IntelEngine.IsBattleActive()
                Core.Battle.ResetState()
                Core.DebugMsg("Story [quest/faction_battle]: cancelled scheduled battle on expiry")
            EndIf
            Debug.Notification(IntelEngine.L("Word reaches you: the battle has moved on."))
        Else
            If QuestGiver != None
                Core.InjectFact(QuestGiver, "reached the end of the time set aside to deal with the " + QuestEnemyType + " at " + QuestLocationName)
            EndIf
        EndIf
        RemoveQuestMarker()
        CleanupQuest()
    EndIf
EndFunction

Function QuestLimitBack()
    {The limit stands again: the quest under way has two days at least, or all of its time where that is less (as in QuestTime.h).}
    QuestTimeLifted = false
    Float least = 2.0
    If QUEST_EXPIRY_DAYS < least
        least = QUEST_EXPIRY_DAYS
    EndIf
    Float latest = Utility.GetCurrentGameTime() - (QUEST_EXPIRY_DAYS - least)
    If QuestStartTime < latest
        QuestStartTime = latest
        QuestExpiryWarned = false
        Core.DebugMsg("Story [quest/" + QuestSubType + "]: the time limit stands again, " + least + " days are left")
    EndIf
EndFunction

Function QueueQuestSpawnsForRemoval()
    {The quest is over. The enemies and the boss it spawned used to be simply forgotten (the list was
    cleared): they stayed in the world and in the save for good, and after a quest that expired or was
    called off they stood at the place alive and hostile. They go on a removal list instead.}
    Actor player = Game.GetPlayer()
    Int count = StorageUtil.FormListCount(player, "Intel_QuestSpawnedNPCs")
    Int i = 0
    While i < count
        Form spawned = StorageUtil.FormListGet(player, "Intel_QuestSpawnedNPCs", i)
        If spawned != None
            StorageUtil.FormListAdd(player, "Intel_QuestDespawnNPCs", spawned, false)
        EndIf
        i += 1
    EndWhile
    StorageUtil.FormListClear(player, "Intel_QuestSpawnedNPCs")
    RemoveQuestSpawnsUnseen()
EndFunction

Function RemoveQuestSpawnsUnseen()
    {Disable+Delete what ended quests left behind, never in front of the player: anything that is not
    loaded goes at once. Whoever the game still holds a body of stays, alive or dead, until the player has
    left (the living used to go from 4,000 units when out of view: switching off a body that is in the game
    is what crashed the game on a big mod list, see Core.RemoveUnloaded). Called when a quest ends and with
    every scheduler tick.}
    Actor player = Game.GetPlayer()
    Int i = StorageUtil.FormListCount(player, "Intel_QuestDespawnNPCs") - 1
    While i >= 0
        Actor spawned = StorageUtil.FormListGet(player, "Intel_QuestDespawnNPCs", i) as Actor
        If spawned == None
            StorageUtil.FormListRemoveAt(player, "Intel_QuestDespawnNPCs", i)
        ElseIf spawned.IsDeleted()
            StorageUtil.FormListRemove(player, "Intel_QuestDespawnNPCs", spawned as Form, true)
        ElseIf Core.RemoveUnloaded(spawned)
            StorageUtil.FormListRemove(player, "Intel_QuestDespawnNPCs", spawned as Form, true)
        EndIf
        i -= 1
    EndWhile
EndFunction

Function CleanupQuest()
    Bool courierWasPending = QuestCourierPending
    ; Always remove the map marker/objective (idempotent — safe if never placed)
    RemoveQuestMarker()

    String eventText = "quest/" + QuestSubType + ": " + QuestEnemyType + " at " + QuestLocationName
    QueueQuestSpawnsForRemoval()

    ; === Courier/quest giver dispatch cleanup ===
    ; If the courier is still traveling to the player (IsActive + ActiveStoryType == "quest"),
    ; clear their slot and dispatch so they don't keep searching for a cancelled quest.
    If IsActive && ActiveStoryNPC != None && ActiveStoryType == "quest"
        If RoadSetOff > 0.0
            RoadSetOff = -1.0
            String courierMemory = IntelEngine_Speech.RememberJourney(ActiveStoryNPC, ActiveStoryType, 2)
            If courierMemory != "" && !ActiveStoryNPC.IsDead()
                Core.InjectFact(ActiveStoryNPC, courierMemory)
            EndIf
        EndIf
        Int courierSlot = Core.FindSlotByAgent(ActiveStoryNPC)
        If courierSlot >= 0
            Core.ClearSlot(courierSlot)
        EndIf
        Core.RemoveIntelPackages(ActiveStoryNPC)
        ; Don't call CleanupStoryDispatch here — it would recurse back into CleanupQuest.
        ; Instead, manually clear the dispatch state.
        ; Restore courier aggression if it was modified
        Float origAggr = StorageUtil.GetFloatValue(ActiveStoryNPC, "Intel_OrigAggression", -1.0)
        If origAggr >= 0.0
            ActiveStoryNPC.SetActorValue("Aggression", origAggr)
            StorageUtil.UnsetFloatValue(ActiveStoryNPC, "Intel_OrigAggression")
        EndIf
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_IsStoryDispatch")
        StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_StoryNarration")
        StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_MessageSender")
        StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_MessageContent")
        StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_QuestLocation")
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_SneakPhase")
        StorageUtil.UnsetFloatValue(ActiveStoryNPC, "Intel_SneakStartTime")
        StorageUtil.UnsetFloatValue(ActiveStoryNPC, "Intel_CombatStartTime")
        StorageUtil.UnsetFloatValue(ActiveStoryNPC, "Intel_OffscreenArrival")
        StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_MessageDest")
        StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_MessageTime")
        If ActiveStoryNPC
            IntelEngine_API.PartnerTrip(ActiveStoryNPC, "release", ActiveStoryType)
        EndIf
        ActiveStoryNPC = None
        ActiveNarration = ""
        ActiveStoryType = ""
        ArrivalHandling = false
        IsActive = false
        Core.DebugMsg("Story [quest]: cleared courier dispatch (quest cancelled)")
    EndIf

    If QuestGuideNPC != None
        Int slot = Core.FindSlotByAgent(QuestGuideNPC)
        ; (Only while they are guiding, and only that "story" slot: a guide who arrived earlier may hold a
        ; different task by now, or be the NPC of the next story.)
        If slot >= 0 && QuestGuideActive && Core.SlotTaskTypes[slot] == "story"
            Core.ClearSlot(slot)
        EndIf
        ; A guide who has arrived waits in the story linger, which releases them, and may be long gone
        ; about their day by the time the quest ends: nothing of theirs is touched (every override they
        ; had by then used to be stripped here). One still on the way had the overrides taken off with no
        ; re-evaluation and was left where they stood: they are let go properly now (one with no routine
        ; of their own is sent home).
        If QuestGuideActive && !QuestGuideNPC.IsDead() && Core.FindSlotByActor(QuestGuideNPC) < 0 && StorageUtil.FormListFind(Game.GetPlayer(), "Intel_StoryLingerActors", QuestGuideNPC as Form) < 0
            Core.RemoveIntelPackages(QuestGuideNPC, false)
            Core.ReleaseLinger(QuestGuideNPC)
        EndIf
    EndIf

    ; === Rescue victim cleanup ===
    If QuestVictimNPC != None && !QuestCourierPending
        ; The key is set when the victim is taken to the place and bound. Without it they were never
        ; touched (the quest was refused, or ended before the player set out): there is nothing to undo.
        ; That case used to be treated like the other, so an NPC going about their day lost every package
        ; override and was snapped to their editor location, in front of the player if they were near.
        Bool victimWasTaken = StorageUtil.GetIntValue(QuestVictimNPC, "Intel_WasEssential", -1) >= 0
        StorageUtil.UnsetStringValue(QuestVictimNPC, "Intel_RescueNarration")
        If victimWasTaken
            If QuestVictimInFurniture
                QuestVictimNPC.MoveTo(QuestVictimNPC)  ; exit furniture idle
            EndIf
            QuestVictimNPC.SetRestrained(false)
            QuestVictimNPC.SetDontMove(false)
            QuestVictimNPC.SetNoBleedoutRecovery(false)
            QuestVictimNPC.RestoreActorValue("Health", 500.0)
            Core.RemoveIntelPackages(QuestVictimNPC, false)
            ; Restore original essential state
            Int wasEssential = StorageUtil.GetIntValue(QuestVictimNPC, "Intel_WasEssential", -1)
            If wasEssential >= 0
                QuestVictimNPC.GetActorBase().SetEssential(wasEssential as Bool)
                StorageUtil.UnsetIntValue(QuestVictimNPC, "Intel_WasEssential")
            EndIf
        EndIf
        ; Being released by cleanup does not establish an escape or who helped.
        If !QuestVictimFreed && victimWasTaken && !QuestVictimNPC.IsDead()
            Core.InjectFact(QuestVictimNPC, "was no longer held captive at " + QuestLocationName)
        EndIf
        If victimWasTaken
            If Core.PlayerCanSee(QuestVictimNPC)
                ; With the player looking at them they do not vanish: they are free and go home on foot
                ; (Core.ReleaseLinger walks those home who have no routine of their own).
                Core.ReleaseLinger(QuestVictimNPC)
            Else
                QuestVictimNPC.MoveToMyEditorLocation()
                ; Force AI re-evaluation so NPCs re-engage furniture (e.g., Jarl sits on throne)
                QuestVictimNPC.EvaluatePackage()
            EndIf
        EndIf
        QuestVictimNPC = None
    EndIf
    If QuestCourierPending
        QuestVictimNPC = None
    EndIf

    ; === Find item chest cleanup ===
    If QuestItemChest != None
        QuestItemChest.Disable()
        QuestItemChest.Delete()
        QuestItemChest = None
    EndIf

    ; === Battle marker cleanup ===
    If QuestBattleMarker != None
        QuestBattleMarker.Disable()
        QuestBattleMarker.Delete()
        QuestBattleMarker = None
    EndIf

    ; Safety net: restore crime factions if this was a faction quest.
    ; OnQuestComplete already calls this, but CleanupQuest is also called from
    ; expiry, failure, and abort paths — belt-and-suspenders.
    If QuestAlliedFaction != ""
        IntelEngine.RestorePlayerCrimeFactions()
    EndIf

    QuestActive = false
    QuestCourierPending = false
    QuestDepartureNPC = None
    QuestDepartureFact = ""
    IntelEngine.NotifyQuestCleared()
    QuestGiver = None
    QuestGuideNPC = None
    QuestGuideActive = false
    QuestGuideWaiting = false
    QuestGuideStartTime = 0.0
    QuestLocation = None
    QuestDeferredToInterior = false
    QuestEnemyType = ""
    QuestLocationName = ""
    QuestEnemiesSpawned = false
    QuestSpawnCount = 0
    QuestSpawnAttempts = 0
    QuestStartTime = 0.0

    ; Reset sub-type state
    QuestSubType = ""
    QuestBriefing = ""
    QuestVictimName = ""
    QuestItemDesc = ""
    QuestItemName = ""
    QuestAlliedFaction = ""
    QuestBattleScheduled = false
    QuestBattleTries = 0
    QuestVictimFreed = false
    QuestBossNPC = None
    QuestPrePlaced = false
    QuestBossAnchor = None
    QuestFurnitureScanned = false
    QuestVictimInFurniture = false
    QuestDungeonLastCell = None
    QuestDungeonDepth = 0
    QuestDungeonScanFails = 0
    QuestExpiryWarned = false
    QuestTimeLifted = false

    If !courierWasPending
        AddRecentStoryEvent(eventText)
    EndIf
    Core.DebugMsg("Story [quest]: CleanupQuest done - QuestActive=" + QuestActive + " IsActive=" + IsActive + " IsNPCStoryActive=" + IsNPCStoryActive + " HasLingerNPCs=" + HasLingerNPCs())
EndFunction

; =============================================================================
; QUEST MAP MARKER
; =============================================================================

Function PlaceQuestMarker()
    ; Runtime recovery: Auto properties added after quest start aren't filled on
    ; existing saves. Iterate quest aliases, skip known agent/target/player aliases.
    If QuestTargetAlias == None
        Int i = GetNumAliases() - 1
        While i >= 1 && QuestTargetAlias == None
            ReferenceAlias ra = GetAlias(i) as ReferenceAlias
            If ra != None \
                && ra != Core.AgentAlias00 && ra != Core.AgentAlias01 \
                && ra != Core.AgentAlias02 && ra != Core.AgentAlias03 \
                && ra != Core.AgentAlias04 \
                && ra != Core.TargetAlias00 && ra != Core.TargetAlias01 \
                && ra != Core.TargetAlias02 && ra != Core.TargetAlias03 \
                && ra != Core.TargetAlias04
                QuestTargetAlias = ra
                Core.DebugMsg("Story [quest]: Recovered QuestTargetAlias at alias index " + i)
            EndIf
            i -= 1
        EndWhile
    EndIf
    If QuestTargetAlias == None
        Core.DebugMsg("Story [quest]: WARNING - QuestTargetAlias not found! Check alias setup in CK")
        Core.NotifyPlayer("Quest marker unavailable (alias not found)")
        return
    EndIf
    If QuestLocation == None
        Core.DebugMsg("Story [quest]: WARNING - QuestLocation is None, can't place marker")
        return
    EndIf
    Core.DebugMsg("Story [quest]: PlaceQuestMarker - alias=" + QuestTargetAlias + ", location=" + QuestLocation + " (" + QuestLocationName + "), prePlaced=" + QuestPrePlaced + ", questRunning=" + IsRunning() + ", questActive=" + IsActive())
    ; Reset from any previous quest (completed state + display)
    SetObjectiveCompleted(QUEST_OBJECTIVE_ID, false)
    SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, false)
    ; Point alias at quest target — victim/chest if pre-placed (compass points through dungeon),
    ; otherwise exterior quest location (current fallback behavior)
    If QuestPrePlaced && QuestSubType == "rescue" && QuestVictimNPC != None
        QuestTargetAlias.ForceRefTo(QuestVictimNPC)
        Core.DebugMsg("Story [quest]: marker on victim (pre-placed deep inside)")
    ElseIf QuestPrePlaced && QuestSubType == "find_item" && QuestItemChest != None
        QuestTargetAlias.ForceRefTo(QuestItemChest)
        Core.DebugMsg("Story [quest]: marker on chest (pre-placed deep inside)")
    ElseIf QuestPrePlaced && QuestSubType == "combat" && QuestBossNPC != None
        QuestTargetAlias.ForceRefTo(QuestBossNPC)
        Core.DebugMsg("Story [quest]: marker on boss (pre-placed deep inside)")
    ElseIf QuestSubType == "faction_battle" && QuestLocation != None
        ; Temporary marker on quest location — SpawnFullBattle will move it
        ; to the battle leader's head once soldiers spawn. No XMarker math needed.
        QuestTargetAlias.ForceRefTo(QuestLocation)
        Core.DebugMsg("Story [quest]: temporary marker at " + QuestLocationName + " (moves to leader on spawn)")
    Else
        QuestTargetAlias.ForceRefTo(QuestLocation)
    EndIf
    ; Wait for engine to process the alias fill before displaying objective
    Utility.Wait(0.5)
    ObjectReference aliasRef = QuestTargetAlias.GetReference()
    Core.DebugMsg("Story [quest]: After ForceRefTo - aliasRef=" + aliasRef)
    ; Activate quest in tracker so compass/map markers appear
    SetActive(true)
    ; Direct call for immediate display (synchronous)
    SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, true)
    ; Stage for quest state tracking (fragment also calls SetObjectiveDisplayed as backup)
    SetStage(100)
    Core.DebugMsg("Story [quest]: Marker placed for " + QuestLocationName + ", questActive=" + IsActive() + ", objDisplayed=" + IsObjectiveDisplayed(QUEST_OBJECTIVE_ID))
EndFunction

Function RemoveQuestMarker(Bool completed = false)
    If QuestTargetAlias == None
        return
    EndIf
    If completed
        SetObjectiveCompleted(QUEST_OBJECTIVE_ID)
        Core.DebugMsg("Story [quest]: Objective completed, quest deactivated")
    Else
        SetObjectiveDisplayed(QUEST_OBJECTIVE_ID, false)
        Core.DebugMsg("Story [quest]: Objective hidden, quest deactivated")
    EndIf
    SetActive(false)
    QuestTargetAlias.Clear()
EndFunction

; =============================================================================
; CLEANUP
; =============================================================================

Bool Function ShouldAbortForDangerZone(Actor npc, Actor player, String storyType, String logSuffix, Int claimedGeneration)
    If !IntelEngine.IsPlayerInDangerousLocation()
        return false
    EndIf
    If storyType == "informant"
        Core.DebugMsg("Story: aborting informant for " + npc.GetDisplayName() + " -- danger zone" + logSuffix)
        ; A policy stop reveals nothing about the player to the traveller or anyone in earshot.
        If StillOwns(npc, claimedGeneration, storyType)
            AbortStoryTravel("informant in danger zone" + logSuffix)
        EndIf
        return true
    EndIf
    If DangerZonePolicy == 3 || \
       (DangerZonePolicy == 2 && !IntelEngine.IsPotentialFollower(npc)) || \
       (DangerZonePolicy == 1 && IntelEngine.IsCivilianClass(npc))
        Core.DebugMsg("Story: aborting " + storyType + " for " + npc.GetDisplayName() + " -- danger zone policy" + logSuffix)
        If StillOwns(npc, claimedGeneration, storyType)
            AbortStoryTravel("danger zone policy" + logSuffix)
        EndIf
        return true
    EndIf
    return false
EndFunction

Bool Function HomeSettingKeepsOut(Actor npc)
    {The setting "NPCs sent into your home": is this one of those it keeps out?}
    return PlayerHomePolicy == 3 || \
       (PlayerHomePolicy == 2 && !IntelEngine.IsPotentialFollower(npc)) || \
       (PlayerHomePolicy == 1 && IntelEngine.IsCivilianClass(npc))
EndFunction

Bool Function ShouldAbortForPlayerHome(Actor npc, Actor player, String storyType, String logSuffix, Int claimedGeneration)
    If !IntelEngine.IsPlayerInOwnHome()
        return false
    EndIf
    If HomeSettingKeepsOut(npc)
        Core.DebugMsg("Story: aborting " + storyType + " for " + npc.GetDisplayName() + " -- player home policy" + logSuffix)
        If StillOwns(npc, claimedGeneration, storyType)
            AbortStoryTravel("player home policy" + logSuffix)
        EndIf
        return true
    EndIf
    return false
EndFunction

Bool Function ShouldAbortForHoldRestriction(Actor npc, Actor player, String storyType, String logSuffix, Int claimedGeneration)
    If !OrderedFromDashboard(npc) && !IntelEngine.CheckHoldRestriction(npc, storyType)
        Core.DebugMsg("Story: aborting " + storyType + " for " + npc.GetDisplayName() + " -- hold restriction" + logSuffix)
        If StillOwns(npc, claimedGeneration, storyType)
            ; No on-screen notice: this only happens to automatic stories, and "X turned back - hold restriction"
            ; told the player about someone they never saw setting out. The log line above has it.
            AbortStoryTravel("hold restriction" + logSuffix)
        EndIf
        return true
    EndIf
    return false
EndFunction

Function AbortStoryTravel(String reason, Bool trouble = true)
    {Abort active story travel: clear slot, remove packages, full cleanup.}
    Core.DebugMsg("[diag:abort] " + ActiveStoryNPC.GetDisplayName() + " " + reason + " " + IntelEngine.DescribeDistance(ActiveStoryNPC, Game.GetPlayer()))
    If trouble
        IntelEngine_Speech.NoteTrouble(ActiveStoryNPC, "travel", reason, true)
    EndIf
    Actor abortedNPC = ActiveStoryNPC
    Int abortSlot = Core.FindSlotByAgent(ActiveStoryNPC)
    If abortSlot >= 0
        Core.ClearSlot(abortSlot)
    EndIf
    ; Our own overrides only (the story is over; what another mod put on the NPC stays), and evaluated:
    ; without a slot nothing else makes them drop the package they are running.
    Core.RemoveIntelPackages(ActiveStoryNPC)
    CleanupStoryDispatch()
    ; They turn back from wherever they got to. One with a routine of their own does that by themselves;
    ; one without (sandbox-only AI) stood at that spot for good: those are sent home.
    If abortedNPC != None
        Core.ReleaseLinger(abortedNPC)
    EndIf
EndFunction

Function RememberCombatValues(Actor npc)
    {Before an ambush makes the attacker essential and fearless: remember what they were, once.}
    If npc == None || StorageUtil.GetIntValue(npc, "Intel_AmbushWasEssential", -1) >= 0
        return
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_AmbushWasEssential", npc.GetActorBase().IsEssential() as Int)
    StorageUtil.SetFloatValue(npc, "Intel_AmbushAggression", npc.GetBaseActorValue("Aggression"))
    StorageUtil.SetFloatValue(npc, "Intel_AmbushConfidence", npc.GetBaseActorValue("Confidence"))
EndFunction

Function RestoreEssentialAfterAmbush(Actor npc)
    {The fight is over: the attacker is essential again only if they were before. The ambush used to end with
    SetEssential(false) for everyone, which made a quest-essential NPC killable for the rest of the game.
    Without a remembered value (an ambush started by an older version) the old behaviour stands.}
    If npc == None
        return
    EndIf
    Int was = StorageUtil.GetIntValue(npc, "Intel_AmbushWasEssential", -1)
    If was < 0
        was = 0
    EndIf
    npc.GetActorBase().SetEssential(was as Bool)
    StorageUtil.UnsetIntValue(npc, "Intel_AmbushWasEssential")
EndFunction

Function RestoreCombatValues(Actor npc)
    {When the visit is over the attacker gets their own aggression and confidence back. They stay calmed down
    (0 and 2, or 1 after yielding) while they linger and talk, as before.}
    If npc == None
        return
    EndIf
    Float aggression = StorageUtil.GetFloatValue(npc, "Intel_AmbushAggression", -1.0)
    If aggression >= 0.0
        npc.SetActorValue("Aggression", aggression)
        npc.SetActorValue("Confidence", StorageUtil.GetFloatValue(npc, "Intel_AmbushConfidence", 2.0))
    EndIf
    StorageUtil.UnsetFloatValue(npc, "Intel_AmbushAggression")
    StorageUtil.UnsetFloatValue(npc, "Intel_AmbushConfidence")
EndFunction

Function EndAmbushState(Actor npc)
    {Every way out of a story dispatch comes through CleanupStoryDispatch, also the ones that bypass the ambush
    and stalker handlers: a dashboard cancel, the NPC being given another task, an abort because the player
    went indoors, the watchdog, a reload. Those left the NPC sneaking, or essential, fearless and still attacking.}
    If npc == None
        return
    EndIf
    If StorageUtil.GetIntValue(npc, "Intel_SneakPhase") >= 1 && npc.IsSneaking()
        npc.StartSneaking()
        Debug.SendAnimationEvent(npc, "sneakStop")
    EndIf
    If StorageUtil.GetIntValue(npc, "Intel_AmbushWasEssential", -1) >= 0
        ; Torn down in the middle of the fight: the handlers that end it normally have not run.
        npc.StopCombat()
        npc.StopCombatAlarm()
        RestoreEssentialAfterAmbush(npc)
        RestoreCombatValues(npc)
    EndIf
EndFunction

Function CleanupStoryDispatch()
    If ActiveStoryNPC && (RoadSetOff > 0.0 || (RoadSetOff == 0.0 && ActiveStoryType == "seek_player"))
        RoadSetOff = -1.0
        String roadMemory = IntelEngine_Speech.RememberJourney(ActiveStoryNPC, ActiveStoryType, 2)
        If roadMemory != "" && !ActiveStoryNPC.IsDead()
            Core.InjectFact(ActiveStoryNPC, roadMemory)
        EndIf
    EndIf
    PublicRendezvous = None
    PublicWaitUntil = 0.0
    GrievanceRoute = 0
    GrievanceChallenge = false
    SeekingNews = false
    ; If quest dispatch is being cleaned up, also reset quest state
    If ActiveStoryType == "quest" || ActiveStoryType == "quest_guide"
        If QuestActive
            ; Cleanup can follow an accepted request or a trip that never reached the player.
            ; The journey record above already covers what the traveller personally did.
            CleanupQuest()
        EndIf
    EndIf

    If ActiveStoryNPC != None
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_InvitedVisit")
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_ArcVisitFor")
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_WentAside")
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_CourtTurn")
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_FirstMeeting")
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_SetOutApart")
        EndAmbushState(ActiveStoryNPC)
        ClearSearch(ActiveStoryNPC)
        ; Restore original aggression if it was lowered for courier approach
        Float origAggr = StorageUtil.GetFloatValue(ActiveStoryNPC, "Intel_OrigAggression", -1.0)
        If origAggr >= 0.0
            ActiveStoryNPC.SetActorValue("Aggression", origAggr)
            StorageUtil.UnsetFloatValue(ActiveStoryNPC, "Intel_OrigAggression")
        EndIf
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_IsStoryDispatch")
        StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_StoryNarration")
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_SneakPhase")
        StorageUtil.UnsetFloatValue(ActiveStoryNPC, "Intel_SneakStartTime")
        StorageUtil.UnsetFloatValue(ActiveStoryNPC, "Intel_CombatStartTime")
        StorageUtil.UnsetFloatValue(ActiveStoryNPC, "Intel_OffscreenArrival")
        StorageUtil.UnsetIntValue(ActiveStoryNPC, "Intel_WalkStartReach")
        ; Message courier keys
        StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_MessageSender")
        StorageUtil.UnsetFormValue(ActiveStoryNPC, "Intel_MessageSenderActor")
        StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_MessageContent")
        StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_MessageDest")
        StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_MessageTime")
        StorageUtil.UnsetStringValue(ActiveStoryNPC, "Intel_QuestLocation")
    EndIf
    DoorNPC = None
    DoorRoom = None
    DoorPhase = 0
    DoorAsking = false
    KnockOpenFor = None
    CancelDoorHelp()
    If ActiveStoryNPC
        IntelEngine_API.PartnerTrip(ActiveStoryNPC, "release", ActiveStoryType)
        IntelEngine_Pair.CalledOff(ActiveStoryNPC, Core)
    EndIf
    ActiveStoryNPC = None
    ActiveSecondNPC = None
    ActiveNarration = ""
    ActiveStoryType = ""
    IsActive = false
    ArrivalHandling = false
    NearPlayerSince = -1.0
    LastStretchSince = -1.0
    LastPollRealTime = -1.0
    LastStretchRetry = 0
    RoadSetOff = 0.0
    LastStretchAllow = 75.0
    WordAheadAt = -1.0
    WordAheadNPC = None
    StandingBy = None
    IntelEngine.ClearSystemPending("storyDM")
    ClearPending()
    ; Re-arm game-time scheduling so TickScheduler keeps firing, especially when
    ; HasLingerNPCs() keeps the real-time loop alive (road encounters in
    ; Intel_FakeEncounterNPCs), because OnUpdate's transition logic requires
    ; !HasLingerNPCs() to call StartScheduler. Dispatch no longer unregisters the
    ; game-time timer (that also killed Battle's and Schedule's), so this is a no-op
    ; when a sooner request is already pending.
    StartScheduler()
EndFunction

Function ClearPending()
    PendingStoryType = ""
    IntelEngine.ClearSystemPending("storyAnswer")
EndFunction

; =============================================================================
; TRAVEL PACKAGE
; =============================================================================

Bool Function PlayerWentFarther(Actor npc)
    {True when the player is in a farther place now than when this visitor set out (IntelEngine.ArcReachOf: 0 with
    them or in their town, 1 elsewhere in the hold, 2 another hold): the player left the visitor's place, or left the
    hold. That is "the player is gone". It used to read "the player is not in the visitor's place", which is true
    from the first step for anybody who sets out from elsewhere: a tale's person coming from another part of the
    hold, an asker the director let come, a Classic visitor the travel settings allow. Each was called off at the
    first look, three seconds after setting out, every time they were sent (seen 2026-11-24).}
    return npc != None && IntelEngine.ArcReachOf(npc) > StorageUtil.GetIntValue(npc, "Intel_WalkStartReach", 0)
EndFunction

Bool Function OrderedFromDashboard(Actor npc)
    {True for a visit the player ordered from the dashboard's Director tab. It is the player's own order, so the rules
    that call off a visitor the mod sent by itself do not hold for it: how far people travel (the hold restriction)
    and "someone coming at a walk does not chase the player across the world". Without this, anybody ordered to
    come from outside the player's own place set out and was called off at the first look, three seconds later,
    with no word on screen (a report of 2026-11-24: Hilund in Thirsk Mead Hall, the player near the Skaal Village).
    What keeps anybody away still holds: a place nobody is sent to, a battle, the danger and home settings.}
    return npc != None && StorageUtil.GetStringValue(npc, "Intel_TaskOrigin") == "Director"
EndFunction

Bool Function StoryComesAtAWalk(String storyType)
    {The kinds of moment in which someone comes to the player with something to say (not the hostile ones, not a
    guide leading the way).}
    return storyType == "seek_player" || storyType == "informant" || storyType == "message" || storyType == "quest" || storyType == "road_encounter"
EndFunction

Bool Function CallOffWhereNobodyComes(Actor npc)
    {True (and the visit is called off until they next meet) when this is the story's own visitor, of whatever kind and
    however pressed: asked when they would be set down beside a player who is where nobody is sent (another plane, a
    dungeon).}
    If !IsActive || ActiveStoryNPC != npc
        Return false
    EndIf
    Core.DebugMsg("Story [" + ActiveStoryType + "]: " + npc.GetDisplayName() + " does not follow the player to where they are now")
    DeferStory(npc, DispatchGeneration, ActiveStoryType)
    Return true
EndFunction

Bool Function LetsItBe(Actor npc)
    {True (and the visit is called off until they next meet) when this is the story's visitor coming to the player at
    a walk and the player is no longer where they are. Asked wherever such a visitor would otherwise be set down near
    the player.}
    If !IsActive || ActiveStoryNPC != npc || ActiveStoryHurries || !StoryComesAtAWalk(ActiveStoryType) || OrderedFromDashboard(npc)
        Return false
    EndIf
    If !PlayerWentFarther(npc)
        Return false
    EndIf
    DeferStory(npc, DispatchGeneration, ActiveStoryType)
    Return true
EndFunction

; -------------------------------------------------------------------------------------- asking after the player (4.1)
; Someone the director sends to the player from elsewhere cannot know where the player is (Search.h). Once they are in
; the player's town and in the loaded world, they go up to one of its people and ask, out loud when the player is in
; hearing (seen from afar otherwise), and then go on to the player. Whoever catches sight of the player before asking
; anyone goes to them at once. Intel_SearchPhase on the visitor: 1 on the way into town, 2 on the way to the one they
; ask, 3 asking, 4 retargeting; gone when the search is over.

Float Property SEARCH_IN_TOWN = 6000.0 AutoReadOnly     ; this near the player and loaded: in town, they start asking
Float Property SEARCH_SIGHT = 2500.0 AutoReadOnly       ; this near, the player in their line of sight: they have seen them
Float Property SEARCH_BESIDE = 220.0 AutoReadOnly       ; this near the one they ask: they ask
; Native Search::Pursuit monitors each interview approach on the same poll.
Float Property SEARCH_TALK_MIN = 6.0 AutoReadOnly       ; the asking takes at least this long (two lines) ...
Float Property SEARCH_TALK_MAX = 30.0 AutoReadOnly      ; ... and at most this
Float SearchSince = 0.0                                  ; real seconds: since when the current phase runs


Bool Function HeldBySearch(Actor npc, Actor player, Int claimedGeneration, String storyType)
    {True while this visitor asks after the player instead of going to them (on the way to the one they ask, or
    asking). Asked at every look of the arrival monitor, after the player's door.}
    Int phase = StorageUtil.GetIntValue(npc, "Intel_SearchPhase", 0)
    If phase <= 0
        Return false
    EndIf
    If storyType != "seek_player" || !StillOwns(npc, claimedGeneration, storyType)
        ClearSearch(npc)
        Return false
    EndIf
    ; Still on the way into town: the journey goes on as any visitor's (set down out of sight when far). In town
    ; means in the player's own world, not merely loaded: the game keeps the people of a place the player has just
    ; left in memory, and a distance across two worlds means nothing (Sven, still in Riverwood, "2777 units" from a
    ; trader in Whiterun's market, set out for her and only went further off, 2026-12-06).
    ; Do not drop a search just because the person chosen miles away went home.
    ; SearchMeet checks the people present now, after the sight check below.
    If phase == 4
        Float elapsed = Utility.GetCurrentRealTime() - SearchSince
        If elapsed >= 0.0 && elapsed < 5.0
            Return true  ; changing packages during a latent call
        EndIf
        EndSearch(npc, false, claimedGeneration)
        Return true
    EndIf
    If npc.IsInCombat() || player.IsInCombat()
        Return false
    EndIf
    If !npc.Is3DLoaded() || IntelEngine.ArcReachOf(npc) > 0 || npc.GetDistance(player) > SEARCH_IN_TOWN
        If phase == 1
            Return false
        EndIf
        EndSearch(npc, false, claimedGeneration)
        Return true
    EndIf
    Float recognize = SEARCH_SIGHT
    If SeekingNews
        recognize = 1050.0
    EndIf
    Bool sees = npc.Is3DLoaded() && npc.GetDistance(player) < recognize && npc.HasLOS(player)
    ; 4.2: a child of the player's who meets them for the first time (SendSeeker) does not know their face: seeing
    ; the player is seeing a stranger, and the asking goes on. Anybody else who catches sight of the player goes to them.
    ; 4.3: so does such a child, from close by, once somebody has told them what the player looks like.
    If sees && StorageUtil.GetIntValue(npc, "Intel_FirstMeeting", 0) == 1
        sees = npc.GetDistance(player) < 1050.0 && IntelEngine_Speech.KinMayApproach(npc, 1)
    EndIf
    If sees && phase < 3
        Core.DebugMsg("Search: " + npc.GetDisplayName() + " catches sight of the player before asking anyone")
        EndSearch(npc, true, claimedGeneration)
        Return !StillOwns(npc, claimedGeneration, storyType)
    EndIf
    Float now = Utility.GetCurrentRealTime()
    If now < SearchSince
        SearchSince = now   ; the game was restarted meanwhile
    EndIf
    Actor asked
    If phase == 1
        asked = IntelEngine_Speech.SearchMeet(npc)
    Else
        asked = IntelEngine_Speech.SearchLocal(npc)
    EndIf
    If asked == None || asked.IsDead() || !asked.Is3DLoaded() || asked.IsInCombat() || IntelEngine.ArcReachOf(asked) > 0
        Core.DebugMsg("Search: " + npc.GetDisplayName() + " has nobody to ask any more: on to the player")
        EndSearch(npc, false, claimedGeneration)
        Return true
    EndIf
    If phase == 1
        ApproachWitness(npc, asked, claimedGeneration)
        Return true
    EndIf
    If phase == 2
        If IntelEngine_Speech.SearchWalking(npc, asked, now)
            Float lastTrace = StorageUtil.GetFloatValue(npc, "Intel_SearchTraceAt", -10.0)
            If now < lastTrace || now - lastTrace >= 5.0
                StorageUtil.SetFloatValue(npc, "Intel_SearchTraceAt", now)
                Core.DebugMsg("[diag:search] " + npc.GetDisplayName() + " " + (npc.GetDistance(asked) as Int) + " units from " + asked.GetDisplayName() + " (who is " + (asked.GetDistance(player) as Int) + " from the player), " + ((now - SearchSince) as Int) + " s on the way, package " + npc.GetCurrentPackage() + ", target " + npc.GetLinkedRef(Core.IntelEngine_TravelTarget))
            EndIf
            Return true
        EndIf
        If npc.GetDistance(asked) > SEARCH_BESIDE * 2.0 || (!npc.HasLOS(asked) && !asked.HasLOS(npc))
            ; A missed contact never counts as an interview. One visible
            ; alternative is allowed for the whole trip, even after a detour.
            Actor nearby = IntelEngine_Speech.SearchNext(npc)
            If nearby != None && npc.HasLOS(nearby)
                ApproachWitness(npc, nearby, claimedGeneration)
                Return true
            EndIf
            Core.DebugMsg("Search: " + npc.GetDisplayName() + " did not reach " + asked.GetDisplayName() + " in time (" + (npc.GetDistance(asked) as Int) + " units short): on to the player without asking")
            EndSearch(npc, false, claimedGeneration)
            Return !StillOwns(npc, claimedGeneration, storyType)
        EndIf
        AskWitnessHere(npc, asked, player, now)
        Return true
    EndIf
    ; Asking: the two have their say (a line on its way or being said holds it), then on to the player.
    Float waited = now - SearchSince
    Bool speaking = IntelEngine.IsNPCSpeechPending(npc) || IntelEngine.IsNPCSpeechPending(asked) || IntelEngine_Speech.LineOwedSeconds(npc) >= 0.0
    If waited < SEARCH_TALK_MIN || (speaking && waited < SEARCH_TALK_MAX)
        Return true
    EndIf
    If !sees && !speaking && StillOwns(npc, claimedGeneration, storyType)
        Actor nextLocal = IntelEngine_Speech.SearchNext(npc)
        If nextLocal != None && npc.HasLOS(nextLocal)
            EndSearchGlance(npc)
            ApproachWitness(npc, nextLocal, claimedGeneration)
            Return true
        EndIf
    EndIf
    EndSearch(npc, sees, claimedGeneration)
    Return true
EndFunction

Function SendSeeker(Actor npc, String narration, Bool inquiry = false)
    {A director's visitor sets out to find the player (seek_player). 4.1: someone come from elsewhere does not know
    where the player is, and may ask after them first (Search.h): in the player's town before coming to them
    (HeldBySearch), or, the player out of every town, in the largest town of the player's hold, and nobody comes now.}
    ; 4.2: a child of the player's who has never met them (Kin.h). Whether this is such a first meeting is settled
    ; here, when they set out. What they know of the player and what they do not stands in their own prompt for as long
    ; as they have not met (KinBridge.Bio), and before the line asked of them on arrival (ArrivalMeeting): as it is
    ; then, with what they were told on the way, and not as it was when they left.
    Int searchGeneration = DispatchGeneration
    If IntelEngine_Speech.KinFirstMeeting(npc) != ""
        StorageUtil.SetIntValue(npc, "Intel_FirstMeeting", 1)
    Else
        StorageUtil.UnsetIntValue(npc, "Intel_FirstMeeting")
    EndIf
    ; Such a one asks first, with no dice. (Somebody else who asked once in a town of the hold with nobody coming of it
    ; comes the next time as anybody does: kept with them here.)
    Float askedAt = StorageUtil.GetFloatValue(npc, "Intel_AskedAfterPlayer", -1.0)
    Bool askedBefore = askedAt >= 0.0
    ; H43 (Absence.h): somebody with a tie who has not seen the player for a week and more asks first too (the DLL's
    ; SearchPlan), once in an absence: an asking from before the two last met is not this absence's.
    Float apartDays = IntelEngine_Speech.AbsenceDays(npc)
    If askedBefore && apartDays >= 0.0 && Utility.GetCurrentGameTime() - askedAt > apartDays
        askedBefore = false
    EndIf
    If inquiry && askedBefore
        Return
    EndIf
    Int searchWay
    If inquiry
        searchWay = IntelEngine_Speech.SearchForNews(npc)
    Else
        searchWay = IntelEngine_Speech.SearchPlan(npc, askedBefore)
    EndIf
    If searchWay == 3 || (inquiry && searchWay == 0)
        ; Asking around conveys no address. No witness means no invented meeting. (3: a child who has never met the
        ; player, and the last one they could have asked is gone since.)
        StorageUtil.UnsetIntValue(npc, "Intel_FirstMeeting")
        IntelEngine_Speech.MomentUnsent(npc)
        Return
    EndIf
    If inquiry
        If IsActive || ArrivalHandling || searchGeneration != DispatchGeneration || (searchWay == 1 && IntelEngine.IsPlayerInOwnHome()) || !ApplyCooldownCheck(npc)
            IntelEngine_Speech.SearchFact(npc, false)
            Return
        EndIf
        IntelEngine.NotifyStoryTypePicked("seek_player")
        IntelEngine.RecordStoryDispatch("seek_player", npc.GetDisplayName(), narration)
        IntelEngine.LivingWorldMomentDispatched(npc, "seek_player")
    EndIf
    If searchWay == 2
        ; Both remember it and the town talks of it. (SkyrimNet's record of what the one asked knows of the player
        ; comes back in the meantime.)
        Utility.Wait(2.0)
        String askedForNews = IntelEngine_Speech.SearchAsk(npc, false)
        String searchedFact = IntelEngine_Speech.SearchFact(npc, false)
        If !inquiry || askedForNews != ""
            If searchedFact != ""
                Core.InjectFact(npc, searchedFact)
            EndIf
            StorageUtil.SetFloatValue(npc, "Intel_AskedAfterPlayer", Utility.GetCurrentGameTime())
            Core.DebugMsg("Story DM [seek_player]: " + npc.GetDisplayName() + " asked for news in town. Nobody comes now.")
        EndIf
        IntelEngine_Speech.MomentUnsent(npc, false)
        StorageUtil.UnsetIntValue(npc, "Intel_FirstMeeting")
        Return
    EndIf
    If searchWay == 1
        StorageUtil.SetIntValue(npc, "Intel_SearchPhase", 1)   ; asks in the player's town first (HeldBySearch)
    EndIf
    ActiveStoryType = "seek_player"
    ; (Asking around in another town, or finding nobody to ask, is no setting out: nothing of it above.)
    If !inquiry
        String playerName = Game.GetPlayer().GetDisplayName()
        If StringUtil.Find(narration, playerName) < 0
            StorageUtil.SetStringValue(npc, "Intel_TripFact", "set out to find " + playerName + " -- " + narration)
        Else
            StorageUtil.SetStringValue(npc, "Intel_TripFact", narration)
        EndIf
    EndIf
    If !StartTargetTrip(npc, Game.GetPlayer(), narration, "story", "Story engine", 0, false, inquiry)
        ClearSearch(npc)
        StorageUtil.UnsetIntValue(npc, "Intel_FirstMeeting")
        If _dispatchRefusal != "door" && _dispatchRefusal != "nobody"
            IntelEngine_Speech.MomentUnsent(npc, _dispatchRefusal != "slots")
        EndIf
    ElseIf !inquiry && StorageUtil.GetIntValue(npc, "Intel_FirstMeeting", 0) == 0
        IntelEngine_Pair.SetOut(npc, Core)      ; 4.3: would an old friend come along?
    EndIf
EndFunction

Bool Function DebugPair(Actor npc, Actor second, Int plan)
    {Test hook (4.3): DebugSeek with this one coming along (IntelEngine_Pair), whatever is on record of the three. They still have
    to be grown and free. The log has "PairVisit:".}
    IntelEngine_Pair.Force(second)
    Bool out = DebugSeek(npc, plan)
    IntelEngine_Pair.Force(None)
    Return out
EndFunction

Bool Function DebugSeek(Actor npc, Int plan)
    {Test hook: this person sets out to find the player as a director's visitor would (seek_player), with the search
    plan given (0 straight, 1 asks in the player's town, 2 asks in the hold's town; -1 the dice). Search.h.}
    If npc == None || IsActive || ArrivalHandling
        Return false
    EndIf
    IntelEngine_Speech.SearchDebug(plan)
    String playerName = Game.GetPlayer().GetDisplayName()
    String narration = npc.GetDisplayName() + " has been looking for " + playerName + " and wants to see how they are"
    IntelEngine.LivingWorldMomentDispatched(npc, "seek_player")
    SendSeeker(npc, narration)
    Return true
EndFunction

Int Function DebugKin(Actor npc)
    {Test hook (4.2): how the mod sees this person as a child of the player's (SkyrimNet Kinship's record; Kin.h), in
    IntelEngine.log as "Kin: test:". 0 nobody Kinship records as such, 1 one who is not grown (sent nowhere), 2 grown
    and the two have met (or nothing says for sure that they have not), 3 grown and SkyrimNet's answer not in yet
    (ask again in a moment; never believed in the first five minutes after a load), 4 grown and for sure never met:
    such a one asks after the player before coming (DebugSeek with plan -1 sends them).}
    Return IntelEngine_Speech.KinLook(npc)
EndFunction

Int Function DebugSearch(Int plan)
    {Test hook: the next visit of the director from elsewhere takes this plan (0 straight, 1 asks in the player's town,
    2 asks in the hold's town while the player is out of every town; -1 the dice again). Search.h.}
    Return IntelEngine_Speech.SearchDebug(plan)
EndFunction

Function AskWitnessHere(Actor npc, Actor asked, Actor player, Float now)
    Bool heard = npc.GetDistance(asked) <= SEARCH_BESIDE * 2.0 && InNarrationRange(npc)
    If heard && IntelEngine_Speech.ScriptedDialogueBusy()
        Return
    EndIf
    String narration = IntelEngine_Speech.SearchAsk(npc, heard)
    If heard && narration != ""
        HoldAfterScene(asked, npc)
        Core.SendTaskNarration(npc, narration, asked)
        IntelEngine_Speech.NoteLineAsked(npc)
    ElseIf narration != "" && player.HasLOS(npc)
        ; The travel package already holds the searcher beside the local. Don't borrow the local's AI.
        npc.SetLookAt(asked)
        StorageUtil.SetIntValue(npc, "Intel_SearchGlance", 1)
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_SearchPhase", 3)
    SearchSince = now
EndFunction

Function ApproachWitness(Actor npc, Actor dest, Int gen)
    {Their way leads to someone else for a while (the one they ask). A new target alone does not make the game plan a
    new way: the package keeps the path it has (Sven and Gerdur, sent to a trader, walked on towards the player and
    ended further from her than they began, 2026-12-06). So the travel package is put on afresh, as
    ReapplyTravelPackage does, at a walk. Put back at once, the same package went on along its old way (Hod, sent to
    Adrianne, kept walking to the player with the package and the target both right, 2026-12-06): it comes off, the
    game is let take that in, and only then does it go on again.}
    If !StillOwns(npc, gen, "seek_player")
        Return
    EndIf
    SearchSince = Utility.GetCurrentRealTime()
    StorageUtil.SetIntValue(npc, "Intel_SearchPhase", 4)
    Core.RemoveIntelPackages(npc, false)
    npc.EvaluatePackage()
    Utility.Wait(0.3)
    If !StillOwns(npc, gen, "seek_player")
        Return
    EndIf
    If !dest || dest.IsDead() || !dest.Is3DLoaded() || dest.IsInCombat() || IntelEngine.ArcReachOf(dest) > 0
        EndSearch(npc, false, gen)
        Return
    EndIf
    PO3_SKSEFunctions.SetLinkedRef(npc, dest, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
    Utility.Wait(0.1)
    If !StillOwns(npc, gen, "seek_player")
        Return
    EndIf
    npc.EvaluatePackage()
    SearchSince = Utility.GetCurrentRealTime()
    ; A local already beside us can walk away between the package handoff and
    ; the next update. Use the same interview while both are present and visible.
    ; Distant or occluded locals still take the ordinary travel path.
    If npc.Is3DLoaded() && dest.Is3DLoaded() && npc.GetDistance(dest) <= SEARCH_BESIDE && !npc.IsInCombat() && !dest.IsInCombat() && !dest.IsDead()
        Actor player = Game.GetPlayer()
        If !player.IsInCombat() && IntelEngine.ArcReachOf(dest) <= 0 && (npc.HasLOS(dest) || dest.HasLOS(npc))
            AskWitnessHere(npc, dest, player, SearchSince)
            Return
        EndIf
    EndIf
    StorageUtil.SetIntValue(npc, "Intel_SearchPhase", 2)
    Core.DebugMsg("Search: " + npc.GetDisplayName() + " goes up to " + dest.GetDisplayName() + " to ask after the player")
EndFunction

Function EndSearch(Actor npc, Bool sawPlayer, Int gen)
    {The search is over: what they did is theirs to know, and their way leads to the player again, measured from here.}
    If !StillOwns(npc, gen, "seek_player")
        Return
    EndIf
    Int phase = StorageUtil.GetIntValue(npc, "Intel_SearchPhase")
    SearchSince = Utility.GetCurrentRealTime()
    StorageUtil.SetIntValue(npc, "Intel_SearchPhase", 4)
    EndSearchGlance(npc)
    String fact = IntelEngine_Speech.SearchFact(npc, sawPlayer)
    If fact != ""
        Core.InjectFact(npc, fact)
    EndIf
    ; 4.3: a child who has never met the player, whom nobody could tell what the player looks like and who knows no way to
    ; the house the player is in, walks up to no stranger. They go home with what they heard, and look again another day
    ; (Search.h).
    If StorageUtil.GetIntValue(npc, "Intel_FirstMeeting", 0) == 1 && !IntelEngine_Speech.KinMayApproach(npc, 0)
        StorageUtil.UnsetIntValue(npc, "Intel_SearchPhase")
        StorageUtil.SetFloatValue(npc, "Intel_AskedAfterPlayer", Utility.GetCurrentGameTime())
        DeferStory(npc, gen, "seek_player")
        Core.WalkBack(npc)
        Return
    EndIf
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkStartDist")
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkPlayerX")
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkPlayerY")
    StorageUtil.UnsetFloatValue(npc, "Intel_TaskStartTime")
    ; The last stretch to the player begins here: its clock (set when they were brought into town unseen) starts again,
    ; or it runs out on the way from the one they asked and has them set down closer (Hod, 2026-12-06).
    If LastStretchSince >= 0.0
        LastStretchSince = 0.0
    EndIf
    ; The original travel package already targets the player until an
    ; interview diverts it. Restarting the correct walk can strand an arrival.
    If phase > 1 && StillOwns(npc, gen, "seek_player")
        Core.RemoveIntelPackages(npc, false)
        npc.EvaluatePackage()
        Utility.Wait(0.3)
        If StillOwns(npc, gen, "seek_player")
            ReapplyTravelPackage(npc)
        EndIf
    EndIf
    If StillOwns(npc, gen, "seek_player")
        StorageUtil.UnsetIntValue(npc, "Intel_SearchPhase")
    EndIf
EndFunction

Function EndSearchGlance(Actor npc)
    If StorageUtil.GetIntValue(npc, "Intel_SearchGlance", 0) == 1
        StorageUtil.UnsetIntValue(npc, "Intel_SearchGlance")
        npc.ClearLookAt()
    EndIf
EndFunction

Function ClearSearch(Actor npc)
    {A visit that ends some other way (put off, given up, refused) ends its search with it.}
    If npc != None && StorageUtil.GetIntValue(npc, "Intel_SearchPhase", 0) > 0
        EndSearchGlance(npc)
        StorageUtil.UnsetIntValue(npc, "Intel_SearchPhase")
        IntelEngine_Speech.SearchFact(npc, false)
    EndIf
EndFunction

; ---------------------------------------------------------------------------------------------- at the player's door
; Nobody walks into the player's home unasked. Whoever sets out while the player is at home knocks before they are
; seen at all (DispatchToTarget). Whoever was on the way already when the player went home used to follow them in
; through the front door: Commander Caius, a stranger with a request, came into Breezehome twenty seconds behind the
; player ("just barged into Breezehome without knocking while I was there", 2026-12-03). They go to the door instead
; and knock, and the player says whether they come in.

Actor DoorNPC               ; the visitor this is about
Cell DoorRoom               ; permission applies only to this visit at this house
Int DoorPhase = 0           ; 0 nothing, 1 on the way to the door, 2 knocking (the choice is open), 3 let in, 4 let in, and the door stays locked
Float DoorSince = 0.0       ; real seconds: since when they have been on the way to the door, or knocking
Float DoorWalk = 0.0        ; real seconds the way to the door is given
Bool DoorAsking = false     ; the choice is open, or waits its turn behind another window (OnDoorKnock)

Actor KnockOpenFor          ; the visitor whose knock is being answered (they knock again while it is open)
Actor KnockGuest            ; 4.3: who stands before the door for the question alone, with no slot yet (BackFromTheDoor)
ObjectReference KnockFrom   ; ... and where they had been

; A door helper never occupies a story slot or uses the visitor's travel package/linked reference.
Int DoorTicket
Actor DoorWalker
Int DoorWalkTicket
Actor AnsweredBy
Actor AnsweredFor
Cell AnsweredAt
ObjectReference DoorLanding
Keyword DoorLink
Package DoorHelperPackage

Function EndDoorWalk(Actor helper, Int owner)
    If helper == None || (DoorWalker == helper && DoorWalkTicket != owner)
        Return
    EndIf
    If DoorHelperPackage != None
        ActorUtil.RemovePackageOverride(helper, DoorHelperPackage)
    EndIf
    If DoorLink != None && helper.GetLinkedRef(DoorLink) == DoorLanding
        PO3_SKSEFunctions.SetLinkedRef(helper, None, DoorLink)
    EndIf
    If DoorWalker == helper && DoorWalkTicket == owner
        DoorWalker = None
    EndIf
    If helper.Is3DLoaded() && !helper.IsDead()
        helper.EvaluatePackage()
    EndIf
EndFunction

Function CancelDoorHelp()
    DoorTicket += 1
    EndDoorWalk(DoorWalker, DoorWalkTicket)
    AnsweredBy = None
    AnsweredFor = None
    AnsweredAt = None
    If DoorListener != None
        IntelEngine_Speech.VisitHint(DoorListener, 0)
        DoorListener = None
    EndIf
EndFunction

Bool Function CanHelpAtDoor(Actor helper, Actor player, Cell room)
    If helper == None || room == None || player.GetParentCell() != room || !room.IsInterior()
        Return false
    EndIf
    If helper.GetParentCell() != room || helper.IsHostileToActor(player) || helper.GetSleepState() != 0 || helper.IsUnconscious()
        Return false
    EndIf
    Return IntelEngine_Speech.FreeForDoor(helper) && !Core.OwnsPackagesOf(helper)
EndFunction

Bool Function AnswerForMe(Actor helper, Actor guest, Cell room, ObjectReference frontRef, Int ticket)
    Actor player = Game.GetPlayer()
    If ticket != DoorTicket || frontRef == None || frontRef.GetParentCell() != room || !CanHelpAtDoor(helper, player, room)
        Return false
    EndIf
    If DoorLanding == None
        Form marker = Game.GetFormFromFile(0x0000003B, "Skyrim.esm")
        If marker == None
            Return false
        EndIf
        DoorLanding = player.PlaceAtMe(marker, 1, true, false)
    EndIf
    If DoorLanding == None || DoorLink == None || DoorHelperPackage == None || helper.GetLinkedRef(DoorLink) != None
        Return false
    EndIf
    ; Walk to the navmesh landing in the room. Activating the load door would send the helper outdoors.
    DoorLanding.MoveTo(frontRef, IntelEngine.DoorLandingOffset(frontRef, 0), IntelEngine.DoorLandingOffset(frontRef, 1), IntelEngine.DoorLandingOffset(frontRef, 2))
    If ticket != DoorTicket || DoorLanding.GetParentCell() != room || DoorLanding.GetDistance(frontRef) > 550.0 || !CanHelpAtDoor(helper, player, room) || helper.GetLinkedRef(DoorLink) != None
        Return false
    EndIf
    DoorWalkTicket = ticket
    DoorWalker = helper
    PO3_SKSEFunctions.SetLinkedRef(helper, DoorLanding, DoorLink)
    If ticket != DoorTicket || DoorWalker != helper || helper.GetLinkedRef(DoorLink) != DoorLanding
        EndDoorWalk(helper, ticket)
        Return false
    EndIf
    ActorUtil.AddPackageOverride(helper, DoorHelperPackage, Core.PRIORITY_TRAVEL, 1)
    If ticket != DoorTicket || DoorWalker != helper
        ; A cancellation can run between linking the marker and adding the walk. A newer owner wins.
        EndDoorWalk(helper, ticket)
        Return false
    EndIf
    helper.EvaluatePackage()
    Int ticks = 0
    Bool reached = false
    While ticks < 48 && ticket == DoorTicket && DoorWalker == helper && !reached
        If guest.IsDead() || guest.IsDisabled() || player.GetParentCell() != room || helper.GetParentCell() != room || helper.IsInCombat() || player.IsInCombat()
            ticks = 48
        ElseIf (ticks % 4 == 0 && !CanHelpAtDoor(helper, player, room)) || helper.GetLinkedRef(DoorLink) != DoorLanding
            ticks = 48
        ElseIf helper.GetDistance(DoorLanding) <= 140.0 && helper.GetDistance(frontRef) <= 360.0
            reached = CanHelpAtDoor(helper, player, room)
            ticks = 48
        Else
            Utility.Wait(0.4)
            ticks += 1
        EndIf
    EndWhile
    If ticket != DoorTicket
        Return false
    EndIf
    EndDoorWalk(helper, ticket)
    If !reached || ticket != DoorTicket || player.GetParentCell() != room || helper.GetParentCell() != room
        Return false
    EndIf
    ; Only the household has this information. Neither a task event nor a memory goes to the guest here.
    AnsweredBy = helper
    AnsweredFor = guest
    AnsweredAt = room
    Return true
EndFunction

Function WatchDoorEntry(Actor guest)
    If guest == None || AnsweredFor != guest || AnsweredBy == None || AnsweredAt != DoorRoom
        Return
    EndIf
    RegisterForModEvent("IntelEngine_SeeDoorOpener", "OnSeeDoorOpener")
    Int handle = ModEvent.Create("IntelEngine_SeeDoorOpener")
    If handle
        ModEvent.PushForm(handle, guest)
        ModEvent.PushInt(handle, DoorTicket)
        ModEvent.Send(handle)
    EndIf
EndFunction

Event OnSeeDoorOpener(Form akGuest, Int ticket)
    Actor guest = akGuest as Actor
    Actor helper = AnsweredBy
    Cell room = AnsweredAt
    Int ticks = 0
    While ticks < 40 && ticket == DoorTicket && guest != None && helper != None && room != None && DoorPhase == 3 && DoorNPC == guest && AnsweredFor == guest
        If Game.GetPlayer().GetParentCell() != room || helper.GetParentCell() != room || helper.IsDead() || guest.IsDead() || guest.IsDisabled() || helper.IsDisabled()
            ticks = 40
        ElseIf room.IsInterior() && guest.GetParentCell() == room && guest.Is3DLoaded() && helper.Is3DLoaded() && !guest.IsUnconscious() && guest.GetDistance(helper) < 600.0 && helper.GetDistance(DoorLanding) < 360.0 && guest.GetDistance(DoorLanding) < 450.0
            If guest.HasLOS(helper) && ticket == DoorTicket && DoorPhase == 3 && AnsweredFor == guest && AnsweredBy == helper && guest.GetParentCell() == room && helper.GetParentCell() == room
                ; A private observation. Nobody outside is given the occupants, their relationships or the player's request.
                AnsweredFor = None
                String opener = helper.GetDisplayName()
                String caller = guest.GetDisplayName()
                Core.InjectFact(guest, "saw " + opener + " open the door for them on entering " + Game.GetPlayer().GetDisplayName() + "'s home")
                IntelEngine_Speech.RememberApart(guest, "When " + caller + " came inside, " + opener + " was there at the door and let them in.")
                Core.DebugMsg("Door: " + caller + " saw " + opener + " let them in after entering the house")
                ticks = 40
            EndIf
        EndIf
        If ticks < 40
            Utility.Wait(0.4)
            ticks += 1
        EndIf
    EndWhile
    If ticket == DoorTicket
        AnsweredBy = None
        AnsweredFor = None
        AnsweredAt = None
    EndIf
EndEvent

String Function AskAtTheDoor(Actor npc, Bool personal = false)
    {This visitor knocks at the door of the home the player is in. The player decides whether they come in. Returns
    "Let them in", "Send them away" or "TIMED_OUT" (nobody came to the door in a minute). 4.3: "CAME_OUT" when the player went
    out of doors meanwhile: nobody was turned away, and nobody found the house empty.
    A2 (the user, 2026-12-08): a knock is heard at the door, again after a pause or two; the people in the house hear it
    too; there is no Ignore button, not answering is it; and it may be answered in talk ("come in", "go away").}
    String npcName = npc.GetDisplayName()
    CancelDoorHelp()
    Int ticket = DoorTicket
    Actor player = Game.GetPlayer()
    Cell room = player.GetParentCell()
    PaperFrom = None        ; (a new knock: lines left another time are another memory)
    KnockOpenFor = npc
    KnockAtTheDoor(npc, true)
    RegisterForModEvent("IntelEngine_KnockAgain", "OnKnockAgain")
    Int handle = ModEvent.Create("IntelEngine_KnockAgain")
    If handle
        ModEvent.PushForm(handle, npc)
        ModEvent.Send(handle)
    EndIf
    ObjectReference frontRef = IntelEngine.GetPlayerHomeInteriorDoor()
    Actor helper = IntelEngine_Speech.DoorHelper(npc)
    String delegate = ""
    Actor listening = npc
    If frontRef != None && CanHelpAtDoor(helper, player, room)
        DoorHelperPackage = Game.GetFormFromFile(0x0058EF, "IntelEngine.esp") as Package
        DoorLink = Game.GetFormFromFile(0x0058EE, "IntelEngine.esp") as Keyword
        If DoorHelperPackage != None && DoorLink != None
            delegate = "Ask " + helper.GetDisplayName() + " to let them in"
            listening = helper
        EndIf
    EndIf
    String doorLine = npcName + " is knocking at your door."
    If personal
        doorLine = npcName + " knocks firmly and asks for a word."
    EndIf
    String answer = Core.ShowChoice(npcName, "At the door", doorLine, \
        "Let them in", "Send them away", delegate, 60.0, listening, room)
    If ticket != DoorTicket
        Return "TIMED_OUT"
    EndIf
    KnockOpenFor = None
    If DoorListener != None
        IntelEngine_Speech.VisitHint(DoorListener, 0)
        DoorListener = None
    EndIf
    If answer != "Send them away" && !player.IsInInterior() && player.GetParentCell() != room
        Return "CAME_OUT"
    EndIf
    If delegate != "" && answer == delegate
        If AnswerForMe(helper, npc, room, frontRef, ticket)
            IntelEngine_API.VisitKnock(npc, 1, false, false)
            Return "Let them in"
        EndIf
        If ticket != DoorTicket || player.GetParentCell() != room || player.IsInCombat() || npc.IsDead() || npc.IsDisabled()
            Return "TIMED_OUT"
        EndIf
        answer = Core.ShowChoice(npcName, "At the door", helper.GetDisplayName() + " couldn't reach the door. " + npcName + " is waiting outside.", \
            "Let them in", "Send them away", "", 30.0, npc, room)
    EndIf
    If ticket != DoorTicket
        Return "TIMED_OUT"
    EndIf
    If answer != "Send them away" && !player.IsInInterior() && player.GetParentCell() != room
        Return "CAME_OUT"
    EndIf
    If player.GetParentCell() == room && !player.IsInCombat()
        If answer == "Let them in"
            IntelEngine_API.VisitKnock(npc, 1, false, false)
        ElseIf answer == "TIMED_OUT" && LivingWorldLevel > 0 && !personal
            Bool invited = StorageUtil.GetIntValue(npc, "Intel_InvitedVisit", 0) == 1
            If IntelEngine_API.VisitKnock(npc, 2, invited, ActiveStoryType == "seek_player")
                RememberPaper(npc)
            EndIf
        EndIf
    EndIf
    Return answer
EndFunction

Actor PaperFrom   ; 4.3: whose lines at the door have just been remembered: the same knock is not remembered a second time (TurnedFromTheDoor)

Function RememberPaper(Actor visitor)
    PaperFrom = visitor
    ; (Somebody of the household may have opened, with the player away: "no answer" would not be true.)
    String memory = IntelEngine_Speech.MetAtDoor(visitor)
    If memory == ""
        memory = visitor.GetDisplayName() + " called at " + Game.GetPlayer().GetDisplayName() + "'s home. There was no answer. I left a few lines on the outside of the door. I don't know if they found them."
    EndIf
    Core.InjectFact(visitor, memory)
    IntelEngine_Speech.RememberApart(visitor, memory)
EndFunction

Event OnPostNote(String eventName, String title, Float number, Form sender)
    ; Wait until this exterior is loaded. Only our new paper is ever moved.
    ObjectReference entrance = sender as ObjectReference
    Int index = number as Int
    If entrance == None || title == "" || !entrance.Is3DLoaded()
        Return
    EndIf
    Float[] pose = IntelEngine_API.VisitNotePosition(entrance, index)
    If pose == None || pose.Length != 6
        Return
    EndIf
    Form page = Game.GetFormFromFile(0x0058EC, "IntelEngine.esp")
    If pose[5] >= 2
        page = Game.GetFormFromFile(0x0058E9, "IntelEngine.esp")
    EndIf
    If page == None
        Return
    EndIf
    ObjectReference paper = entrance.PlaceAtMe(page, 1, false, true)
    If paper == None
        Return
    EndIf
    If paper.SetDisplayName(title, true)
        paper.BlockActivation(true)
        paper.MoveTo(entrance, pose[0], pose[1], pose[2], false)
        paper.SetAngle(pose[3], 0.0, pose[4])
        paper.Enable()
        Int tries = 0
        While !paper.Is3DLoaded() && tries < 15 && entrance.Is3DLoaded()
            Utility.Wait(0.1)
            tries += 1
        EndWhile
        If paper.Is3DLoaded() && entrance.Is3DLoaded()
            paper.SetMotionType(4, false)
            paper.SetPosition(entrance.GetPositionX() + pose[0], entrance.GetPositionY() + pose[1], entrance.GetPositionZ() + pose[2])
            paper.SetAngle(pose[3], 0.0, pose[4])
            If IntelEngine_API.VisitNoteBind(entrance, index, paper)
                paper.BlockActivation(false)
                Return
            EndIf
        EndIf
    EndIf
    If paper.GetParentCell() != None
        paper.Disable()
        paper.Delete()
    EndIf
EndEvent

Actor DoorListener

Function RememberKnock(Actor inside, Actor visitor)
    ; A real, named personal caller. Remember only the last guest this listener actually heard.
    ; No relationship detail goes into the public event. Only the player can authorize entry.
    Actor player = Game.GetPlayer()
    Float now = Utility.GetCurrentGameTime()
    Float previous = -1.0
    If StorageUtil.GetFormValue(inside, "Intel_HeardGuest") == visitor
        previous = now - StorageUtil.GetFloatValue(inside, "Intel_HeardGuestAt", -100.0)
    EndIf
    Float sincePush = now - StorageUtil.GetFloatValue(player, "Intel_VisitObjectionAt", -100.0)
    Int reaction = IntelEngine_Speech.VisitReaction(inside, visitor, inside.GetRelationshipRank(visitor), previous, sincePush, Utility.RandomInt(0, 99))
    If reaction < 0
        Return
    EndIf
    StorageUtil.SetFormValue(inside, "Intel_HeardGuest", visitor)
    StorageUtil.SetFloatValue(inside, "Intel_HeardGuestAt", now)
    If reaction > 1
        DoorListener = inside
        StorageUtil.SetFloatValue(player, "Intel_VisitObjectionAt", now)
        IntelEngine_Speech.VisitHint(inside, reaction)
    EndIf
EndFunction

Function KnockAtTheDoor(Actor npc, Bool heard)
    {A knock at the door of the home the player is in. The sound is Simply Knock's where that mod is installed
    (IntelEngine ships none of its own): played at the door on the inside, so it is louder near it. heard: also a short
    event, so whoever is in the house can say someone is at the door.}
    ObjectReference homeDoor = IntelEngine.GetPlayerHomeInteriorDoor()
    If homeDoor != None && Game.IsPluginInstalled("SimplyKnock.esp")
        Sound knock = Game.GetFormFromFile(0x000853, "SimplyKnock.esp") as Sound   ; _SK_DoorKnockSM
        If knock != None
            knock.Play(homeDoor)
        EndIf
    EndIf
    If heard
        ; Only people in the house can hear this. The guest is explicitly excluded from the audience.
        Bool announced = StorageUtil.GetIntValue(npc, "Intel_InvitedVisit", 0) == 1 && ActiveStoryType == "seek_player" && LivingWorldLevel > 0
        String knockText = "There is a knock at the front door. The caller has not identified themselves."
        If announced
            knockText = "A knock. The caller identifies themselves as " + npc.GetDisplayName() + " from outside. The door is still closed."
        EndIf
        Actor inside = IntelEngine_Speech.HearsTheDoor(npc)
        If announced && inside != None && !LivingWorldNoVisitTension
            RememberKnock(inside, npc)
        EndIf
        IntelEngine_Speech.HearKnock(npc, inside, knockText)
    EndIf
EndFunction

Event OnKnockAgain(Form akNpc)
    {The visitor knocks again after a pause, twice at most, while nobody has come to the door. (A created mod event
    calls its handler with exactly what was pushed: one form.)}
    Actor npc = akNpc as Actor
    Int k = 0
    While k < 2 && npc != None
        Utility.Wait(18.0)
        If KnockOpenFor != npc
            Return
        EndIf
        KnockAtTheDoor(npc, false)
        k += 1
    EndWhile
EndEvent

Function TurnedFromTheDoor(Actor npc, Actor player, Bool sentAway)
    {What a visitor who was not let in knows afterwards: told to go, or nobody answered.}
    String npcName = npc.GetDisplayName()
    String playerName = player.GetDisplayName()
    Bool toldAlready = PaperFrom == npc && npc != None
    PaperFrom = None
    If sentAway
        Core.InjectFact(npc, "went to visit " + playerName + " at home but was turned away at the door")
        IntelEngine_Speech.RememberApart(npc, npcName + " knocked at " + playerName + "'s home. Someone turned them away through the closed door.")
    ElseIf !toldAlready
        ; Not offended: as far as they know nobody was in (the user: "they aren't mad, they just think nobody was there to
        ; open it"). Whoever left a few lines at the door knows it by those (RememberPaper): one knock, one memory.
        Core.InjectFact(npc, "went to visit " + playerName + " at home and knocked, but got no answer")
        IntelEngine_Speech.RememberApart(npc, npcName + " knocked at " + playerName + "'s home. Nobody answered.")
    EndIf
EndFunction

Function BackFromTheDoor(Actor npc)
    {4.3: they had come to the door for the question alone (KnockGuest, KnockFrom), and no visit comes of it. Nothing of ours
    stays on them. Unseen they are back where they had been; before the player's eyes they go home on foot. Also after a load
    whose question has nobody left to end it (RestartMonitoring).}
    ObjectReference cameFrom = KnockFrom
    If npc == None || npc != KnockGuest || cameFrom == None
        Return
    EndIf
    KnockGuest = None
    KnockFrom = None
    If Core.FindSlotByAgent(npc) >= 0
        Return                  ; (somebody has given them a task meanwhile: its own packages are on them)
    EndIf
    Core.RemoveIntelPackages(npc, false)
    PO3_SKSEFunctions.SetLinkedRef(npc, None, Core.IntelEngine_TravelTarget)
    If npc.IsDead() || npc.IsDisabled()
        Return
    EndIf
    If Core.OutOfPlayersSight(npc)
        npc.MoveTo(cameFrom, 0.0, 0.0, 0.0, false)
    Else
        Core.ReleaseLinger(npc)
    EndIf
EndFunction

Bool Function StaysLocked(Actor npc, Cell home)
    {4.3: the player has let them in, and their door is not opened for anybody all the same: it is locked, and a quest that is
    running holds it (IntelEngine_Doors.OpenFor gives 0, and has changed nothing).}
    Return IntelEngine_Doors.OpenFor(home.GetFormID(), npc, Game.GetPlayer(), true) == 0
EndFunction

Bool Function WaitsOutside(Actor npc, Cell home, Bool walking = true)
    {4.3: true when they are let in and the door stays locked. Nobody goes through such a door, and nobody is set down behind
    it. They stay outside with what they bring, and the visit is had there once the player comes out (HeldAtPlayersDoor,
    phase 4). Asked until they are inside: a quest may take the door at any moment.
    walking: they are on their way in by now, and that is taken off them, as on the way to the door.}
    If !StaysLocked(npc, home)
        Return false
    EndIf
    DoorPhase = 4
    DoorSince = Utility.GetCurrentRealTime()
    If walking
        Core.RemoveIntelPackages(npc, false)
        PO3_SKSEFunctions.SetLinkedRef(npc, npc as ObjectReference, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(npc, Core.SandboxNearPlayerPackage, Core.PRIORITY_TRAVEL, 1)
        If npc.Is3DLoaded()
            npc.EvaluatePackage()
        EndIf
    EndIf
    Core.InjectFact(npc, "was asked in at " + Game.GetPlayer().GetDisplayName() + "'s home, but the door was locked and did not open, and waited outside")
    Core.NotifyPlayer("The door stays locked. " + npc.GetDisplayName() + " waits outside.")
    Core.DebugMsg("Story [" + ActiveStoryType + "]: " + npc.GetDisplayName() + " is let in, and the door stays locked for them: they wait outside")
    Return true
EndFunction

Bool Function HeldAtPlayersDoor(Actor npc, Actor player, Int claimedGeneration, String storyType)
    {True while this visitor, on the way to the player with something to say, stays outside the player's home: on the
    way to its front door, or knocking there. Asked at every look of the arrival monitor, before anything that would
    bring them nearer or set them down beside the player.}
    If npc != None && DoorNPC == npc && DoorPhase == 4
        Float sealedAt = Utility.GetCurrentRealTime()
        Cell where = player.GetParentCell()
        If where != None && where != DoorRoom && !IntelEngine.KnocksAtPlayersDoor(npc)
            ; The player has come out: what they came for is had here. They know where the player is and have come all the way.
            DoorNPC = None
            DoorPhase = 0
            If GrievanceRoute == 1
                GrievanceRoute = 2
            EndIf
            If RoadSetOff > 0.0
                RoadSetOff = 0.0001
            EndIf
            ClearSearch(npc)
            Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " waited outside a locked door, and goes to the player now")
            ReapplyTravelPackage(npc)
            Return false
        EndIf
        If sealedAt < DoorSince
            DoorSince = sealedAt   ; the game was restarted meanwhile
        EndIf
        If where == DoorRoom && ComesByTheRoad(storyType) && !StaysLocked(npc, DoorRoom)
            ; The quest has let go of the door. It may be minutes since the player's yes: they knock again.
            DoorPhase = 1
            DoorSince = sealedAt
            DoorWalk = 0.0
        ElseIf sealedAt - DoorSince >= 300.0
            String playerName = player.GetDisplayName()
            String kept = npc.GetDisplayName() + " knocked at " + playerName + "'s home and was asked in, but the door was locked and did not open. " + npc.GetDisplayName() + " waited outside for a while and left."
            If StorageUtil.GetIntValue(npc, "Intel_ArcOffer", 0) <= 0 && ActiveNarration != ""
                kept += " What " + npc.GetDisplayName() + " had come for is still unsaid: " + ActiveNarration     ; (a story keeps its own words, DeferStory)
            EndIf
            IntelEngine_Speech.RememberApart(npc, kept)
            Core.NotifyPlayer(npc.GetDisplayName() + " found the door of " + playerName + " locked and gave up")
            DeferStory(npc, claimedGeneration, storyType)
        EndIf
        Return true
    EndIf
    If npc != None && DoorNPC == npc && DoorPhase == 3 && DoorRoom == player.GetParentCell() && npc.GetParentCell() != DoorRoom && IntelEngine.KnocksAtPlayersDoor(npc)
        Return WaitsOutside(npc, DoorRoom)     ; (let in, and not in the house yet)
    EndIf
    If npc == None || !(storyType == "seek_player" || storyType == "informant" || storyType == "quest" || storyType == "message")
        Return false
    EndIf
    If DoorNPC != npc
        DoorNPC = None
        DoorPhase = 0
    EndIf
    If DoorPhase == 3
        If DoorRoom == player.GetParentCell()
            Return false
        EndIf
        DoorPhase = 0
        DoorRoom = None
    EndIf
    Float now = Utility.GetCurrentRealTime()
    If DoorPhase == 2
        ; The choice is open, or its event is on the way. (Not after a restart of the game or five minutes: that
        ; choice is gone, and they knock again. A choice waits a minute behind a menu, two behind another window,
        ; and stays up for half a minute.)
        Bool fresh = now >= DoorSince && now - DoorSince < 300.0
        If fresh && (DoorAsking || now - DoorSince < 20.0)
            Return true
        EndIf
        DoorAsking = false
        DoorPhase = 1
        DoorSince = now
        DoorWalk = 0.0
    EndIf
    If !IntelEngine.KnocksAtPlayersDoor(npc)
        If DoorPhase == 1
            ; The player came out of the house while they were on the way to its door: they go to the player again.
            DoorNPC = None
            DoorPhase = 0
            Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " need not knock after all (the player is no longer indoors at home)")
            ReapplyTravelPackage(npc)
        EndIf
        Return false
    EndIf
    ObjectReference frontDoor = IntelEngine.GetPlayerHomeExteriorDoor()
    If frontDoor == None || HomeSettingKeepsOut(npc)
        ; A home with no door to the outside: as before. One the setting "NPCs sent into your home" keeps out does
        ; not knock either: they turn back (ShouldAbortForPlayerHome, further down the same look).
        If DoorPhase == 1
            DoorNPC = None
            DoorPhase = 0
            ReapplyTravelPackage(npc)
        EndIf
        Return false
    EndIf
    If DoorPhase == 0
        ; The way to the door at a walk. Outside the house nothing is in the player's view, and an NPC whose place is
        ; not loaded is only roughly where the game says: the time is what counts, not the steps. Where the game
        ; cannot say how far off they are, it is as far as the nearest they had come to the player, who went in by
        ; that door.
        Float way = StorageUtil.GetFloatValue(npc, "Intel_WalkStartDist", 3000.0)
        If !npc.IsInInterior() && npc.GetWorldSpace() != None && npc.GetWorldSpace() == frontDoor.GetWorldSpace()
            way = npc.GetDistance(frontDoor)
        EndIf
        DoorNPC = npc
        DoorPhase = 1
        DoorSince = now
        DoorWalk = way / 90.0
        If DoorWalk < 4.0
            DoorWalk = 4.0
        ElseIf DoorWalk > 40.0
            DoorWalk = 40.0
        EndIf
        NearPlayerSince = -1.0
        ; A load door is an activator, not a waiting spot. Give the walk its usual time off screen, but
        ; take the route off NOW, before the game can use the door. Use the same local idle as StandBy.
        ; The active story slot owns this sandbox. ReapplyTravelPackage or ClearSlot removes it on every exit.
        DoorRoom = player.GetParentCell()
        Core.RemoveIntelPackages(npc, false)
        PO3_SKSEFunctions.SetLinkedRef(npc, npc as ObjectReference, Core.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(npc, Core.SandboxNearPlayerPackage, Core.PRIORITY_TRAVEL, 1)
        npc.EvaluatePackage()
        Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " does not walk into the player's home: to the front door first (" + (way as Int) + " units, " + (DoorWalk as Int) + " s)")
        Return true
    EndIf
    If now < DoorSince
        DoorSince = now   ; the game was restarted meanwhile
    EndIf
    If now - DoorSince < DoorWalk
        Return true
    EndIf
    ; Away from the door's own point until a positive answer: the game may use it. But outside, before the door: whoever goes out
    ; on hearing the knock finds them there (4.3). The player is indoors and does not see them come.
    If npc.GetParentCell() != player.GetParentCell() && !IntelEngine_Speech.AtDoor(npc, frontDoor)
        Core.SetBesideDoor(npc, frontDoor, player as ObjectReference, true)
    EndIf
    DoorPhase = 2
    DoorRoom = player.GetParentCell()
    DoorSince = now
    Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " knocks at the door of the player's home")
    ; Asked in a stack of its own: the choice may stay open for half a minute (longer behind a menu), and this look
    ; of the monitor is one of several things its tick does.
    RegisterForModEvent("IntelEngine_DoorKnock", "OnDoorKnock")
    SendModEvent("IntelEngine_DoorKnock")
    Return true
EndFunction

Event OnDoorKnock(String eventName, String strArg, Float numArg, Form sender)
    {The visitor stands at the player's front door (HeldAtPlayersDoor): the player says whether they come in.}
    Actor npc = DoorNPC
    Int claimedGeneration = DispatchGeneration
    String storyType = ActiveStoryType
    If npc == None || DoorPhase != 2 || DoorAsking || !IsActive || ActiveStoryNPC != npc
        Return
    EndIf
    Actor player = Game.GetPlayer()
    DoorAsking = true
    String answer = AskAtTheDoor(npc)
    If !StillOwns(npc, claimedGeneration, storyType) || DoorNPC != npc || DoorPhase != 2
        Return
    EndIf
    ; A task slot can change before the arrival poll detects the replacement. Never act on the old answer.
    Int slot = Core.FindSlotByAgent(npc)
    If slot < 0 || Core.SlotTaskTypes[slot] != "story" || !StillOwns(npc, claimedGeneration, storyType)
        Return
    EndIf
    DoorAsking = false
    If answer == "CAME_OUT"
        ; 4.3: the player went out on the knock, and they stand there. The monitor's next look has them go to the player (or
        ; knock again, should the player be back inside by then).
        DoorPhase = 1
        DoorSince = Utility.GetCurrentRealTime()
        DoorWalk = 0.0
        Return
    EndIf
    If answer == "Let them in"
        Cell home = player.GetParentCell()
        ObjectReference entrance = IntelEngine.GetPlayerHomeExteriorDoor()
        If home == None || home != DoorRoom || !home.IsInterior() || entrance == None || npc.IsDead() || npc.IsDisabled()
            DeferStory(npc, claimedGeneration, storyType)
            Return
        EndIf
        DoorPhase = 3
        If WaitsOutside(npc, home, false)
            Return
        EndIf
        WatchDoorEntry(npc)
        If npc.GetParentCell() != home
            npc.MoveTo(entrance, 0.0, 0.0, 0.0, false)
        EndIf
        If !StillOwns(npc, claimedGeneration, storyType)
            Return
        EndIf
        Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " is let in")
        ; They stand at the door, and their way leads to the player again. The game may bring them through it by
        ; itself; one it has not brought in after three seconds (the time a door takes) is set down inside it, where
        ; the door sets down everybody who comes through.
        ReapplyTravelPackage(npc)
        Float waited = 0.0
        While waited < 3.0 && StillOwns(npc, claimedGeneration, storyType) && npc.GetParentCell() != player.GetParentCell()
            Utility.Wait(0.5)
            waited += 0.5
        EndWhile
        If !StillOwns(npc, claimedGeneration, storyType)
            Return
        EndIf
        If player.GetParentCell() != home
            Return   ; permission cannot follow the player to a second house during the three-second wait
        EndIf
        If player.IsInInterior() && npc.GetParentCell() != player.GetParentCell()
            If DoorPhase != 3 || WaitsOutside(npc, home)
                Return   ; a quest has taken the door in those three seconds
            EndIf
            If Core.PlaceForUnseenArrival(npc, player)
                ; Prevent the travel timeout from firing while they walk the last stretch (as after every placing).
                StorageUtil.UnsetFloatValue(npc, "Intel_TaskStartTime")
                LastStretchSince = 0.0
                ReapplyTravelPackage(npc)
                If IntelEngine_Speech.HomeAlong() > 0
                    SendModEvent("IntelEngine_FamilySetDown")
                EndIf
            EndIf
        Else
            Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " came in through the door (" + waited + " s)")
        EndIf
        Return
    EndIf
    DoorNPC = None
    DoorPhase = 0
    TurnedFromTheDoor(npc, player, answer == "Send them away")
    Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " is not let in (" + answer + "): what they bring keeps until the two next meet")
    DeferStory(npc, claimedGeneration, storyType)
EndEvent

Float WordAheadAt = -1.0   ; real seconds: when the active visitor's line was asked for while they were still walking up (< 0: not)
Actor WordAheadNPC         ; ... and of whom
Actor StandingBy           ; the active visitor stands by at the player's side (their travel package points at themselves)

Bool Function SpeaksAhead(String storyType)
    {The visits whose first line is one narration at the arrival: that line can be asked for on the way.}
    Return storyType == "seek_player" || storyType == "informant" || storyType == "message"
EndFunction

String Function ArrivalWords(Actor npc, String storyType)
    {What a visitor is told to say on reaching the player.}
    If GrievanceRoute > 0
        Return ActiveNarration
    EndIf
    If storyType == "message"
        String senderName = StorageUtil.GetStringValue(npc, "Intel_MessageSender")
        If senderName != "" && senderName != npc.GetDisplayName()
            Return OnRecordBefore(npc, "delivered a message from " + senderName + ": " + StorageUtil.GetStringValue(npc, "Intel_MessageContent"))
        EndIf
    EndIf
    ; Somebody the player has history with reacts to seeing them again before they come to their matter; the DLL
    ; decides who (IntelEngine_Speech.ArrivalMeeting). Only in the line asked of them: the arrival purpose in their
    ; prompt stays the matter alone, or every later line of the visit would be a reunion.
    String meeting = IntelEngine_Speech.ArrivalMeeting(npc)
    String others = ""
    If storyType == "seek_player"
        others = IntelEngine_Pair.Words(npc, 0)     ; 4.3: who came with them, and whom of the player's company they know
    EndIf
    If meeting == "" && others == ""
        Return ActiveNarration
    EndIf
    ; (The matter may begin without its subject, "wants to ...", and is named only where it stands alone: named here.)
    String matter = IntelEngine_Speech.NamedNarration(npc, ActiveNarration, Game.GetPlayer())
    If meeting != ""
        Return meeting + " " + others + matter
    EndIf
    Return others + matter
EndFunction

String Function OnRecordBefore(Actor npc, String words)
    {A line asked of somebody that does not go through ArrivalWords' meeting: that the two know each other stands first, where
    the record says so (as it is now, not as they set out). Nothing before a stranger's.}
    String known = IntelEngine_Speech.OnRecordWords(npc)
    If known == "" || words == ""
        Return words
    EndIf
    Return known + " " + IntelEngine_Speech.NamedNarration(npc, words, Game.GetPlayer())
EndFunction

Function MatterAsOfNow(Actor npc)
    {What a story's asker says is written from what is on record of the two. They set out with the words of that moment, and a
    talk on the way or a load lies between: asked for again as they reach the player.}
    Int arc = StorageUtil.GetIntValue(npc, "Intel_ArcOffer", 0)
    If npc != ActiveStoryNPC || arc <= 0
        Return
    EndIf
    String words = IntelEngine.ArcText(arc, "narration")
    If words != ""
        ActiveNarration = words
    EndIf
EndFunction

Bool Function SoughtOffer(Actor npc)
    {True for the asker of a story whose offer goes out because the player came to them and spoke (ArcBridge, "the
    player came to X and spoke"). SkyrimNet is having them answer the player this moment, from their own prompt, and
    that prompt holds their request: asked what the matter is, they say all of it. No line is asked of them here.
    The arc keeper reads their answer once it is over and asks for the story's opening only when the request was not
    in it (IntelEngine_Arcs.OnAskerArrived). It used to be asked for always, and Saadia made her request twice within
    twenty seconds (the user, 2026-12-12: "cant the story line come with its appropriate greeting without needing to
    send 2 lines?").}
    If npc == None
        Return false
    EndIf
    Int arc = StorageUtil.GetIntValue(npc, "Intel_ArcOffer", 0)
    Return arc > 0 && IntelEngine.ArcField(arc, "sought") == 1
EndFunction

Function AskLine(Actor npc, String words, Bool apart = false)
    {A visitor is told what to say to the player. What the line takes until it is heard is measured (it decides how
    far out the next visitor is asked), and a line that never comes is asked for again (CheckStoryLingerCleanup).
    apart: what brings them is of the heart (OfTheHeart finds out by itself while the visit still has its marks).}
    Bool forTwo = apart || OfTheHeart(npc)
    GiveLine(npc, words, forTwo)
    IntelEngine_Speech.NoteLineAsked(npc)
    StorageUtil.SetStringValue(npc, "Intel_WordAsked", words)
    StorageUtil.SetIntValue(npc, "Intel_WordAskedTries", 0)
    StorageUtil.SetIntValue(npc, "Intel_WordAskedApart", forTwo as Int)
EndFunction

Function GiveLine(Actor npc, String words, Bool apart)
    {What somebody is told to say to the player: everybody in earshot has it in their history as a fact, so a matter of the heart is
    told to the two alone (Core.SendNarrationApart).}
    Actor player = Game.GetPlayer()
    If apart
        Core.SendNarrationApart(npc, words, player, "has come to speak with " + player.GetDisplayName() + " about a matter of their own, and asks for a word alone first if others are near")
    Else
        Core.SendTaskNarration(npc, words, player)
    EndIf
EndFunction

Bool Function OfTheHeart(Actor npc)
    {What brings this visitor is between the two: a turn of theirs since the player freed them (OnCourtVisit), or a step of a story of
    the heart (ArcBridge, "heart"), offered, brought or carried after the player from a distance.}
    If npc == None
        Return false
    EndIf
    If StorageUtil.GetIntValue(npc, "Intel_CourtTurn", 0) > 0
        Return true
    EndIf
    Int arc = StorageUtil.GetIntValue(npc, "Intel_ArcOffer", 0)
    If arc <= 0
        arc = StorageUtil.GetIntValue(npc, "Intel_ArcVisitFor", 0)
    EndIf
    If arc <= 0
        arc = StorageUtil.GetIntValue(npc, "Intel_ArcStalk", 0)
    EndIf
    Return arc > 0 && IntelEngine.ArcField(arc, "heart") == 1
EndFunction

Function SayAhead(Actor npc, String storyType, Float dist)
    {Their line is asked for while they are still walking up, so that it is heard as they arrive. It used to be asked
    for when they had arrived, and they stood in front of the player in silence for as long as a line takes: twelve
    seconds, measured (the user, 2026-12-03: "spoke too late, like waiting for the arrival first ... make them
    initiate speech before waiting for arrival so that when they arrive it is already there"). They keep walking:
    the travel package outranks SkyrimNet's talk package.}
    ; Personal letters are private. Wait for the messenger to hand one over before requesting a line.
    If storyType == "message" && LivingWorldLevel > 0
        Actor sender = StorageUtil.GetFormValue(npc, "Intel_MessageSenderActor") as Actor
        If sender != None && sender != npc && IntelEngine.ArcReachOf(sender) > 0
            Return
        EndIf
    EndIf
    If IntelEngine_Speech.ScriptedDialogueBusy()
        Return
    EndIf
    WordAheadAt = Utility.GetCurrentRealTime()
    WordAheadNPC = npc
    StorageUtil.SetFloatValue(npc, "Intel_WordAheadAt", WordAheadAt)
    npc.SetLookAt(Game.GetPlayer())
    If storyType != "message"
        MatterAsOfNow(npc)
        ; Bio section "Why I came to find <player>" (7200_intel_arrival_purpose); cleared by Core.ReleaseLinger.
        StorageUtil.SetStringValue(npc, "Intel_ArrivalPurpose", ActiveNarration)
        IntelEngine_Speech.VisitHint(npc, 1)
        If storyType != "informant"
            StorageUtil.UnsetStringValue(npc, "Intel_ArrivalTopic")
        EndIf
    EndIf
    AskLine(npc, ArrivalWords(npc, storyType))
    Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " is asked for their line " + (dist as Int) + " units out, so that it is heard as they arrive")
EndFunction

Bool Function SaidAhead(Actor npc)
    {The line of this visitor was asked for on their way and is on its way or was said: it is not asked for again at
    the arrival. Not after a load (nothing is owed any more), and not when it never came.}
    If npc == None || WordAheadNPC != npc || WordAheadAt < 0.0
        Return false
    EndIf
    Float age = Utility.GetCurrentRealTime() - WordAheadAt
    If age < 0.0 || age > 600.0
        Return false
    EndIf
    ; They have spoken since the line was asked for: it was said, however long the way took after it. The 90 seconds
    ; below used to come first: Lynly, caught in a door loop for four minutes after she had said her line at the
    ; door, was asked for the same words again when she reached the player, and said them twice (the user,
    ; 2026-12-07).
    Float spoke = IntelEngine.GetSecondsSinceNPCSpoke(npc)
    If spoke >= 0.0 && spoke <= age + 0.5
        Return true
    EndIf
    If age > 90.0
        Return false
    EndIf
    ; (SkyrimNet drops a line that has not had the floor within fifteen seconds; one that got it late is being
    ; written for a few seconds more. Owed for longer than that, it is not coming.)
    Float owed = IntelEngine_Speech.LineOwedSeconds(npc)
    Return (owed >= 0.0 && owed < 20.0) || IntelEngine.IsNPCSpeechPending(npc)
EndFunction

Bool Function StandAt(Actor npc)
    {They stand on the spot they are on, looking at the player: their walk package, pointed at a marker of their own
    set down at their feet. The sandbox that used to follow an arrival is the game's "idle around here": it walked a
    visitor off to the nearest brazier or bench in the middle of what they had come to say, and they said the rest
    from there (measured 2026-12-03: Idolaf's first word as he stopped at 200 units, the rest from 339; the user:
    "She spoke from too far away"). False when no marker can be had: the caller falls back on the sandbox.}
    ObjectReference spot = Core.PlaceMarkerOf(npc)
    If npc == None || spot == None
        Return false
    EndIf
    spot.MoveTo(npc)
    PO3_SKSEFunctions.SetLinkedRef(npc, spot, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, Core.TravelPackage_Walk, Core.PRIORITY_TRAVEL, 1)
    ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Jog)
    ActorUtil.RemovePackageOverride(npc, Core.SandboxNearPlayerPackage)
    npc.EvaluatePackage()
    npc.SetLookAt(Game.GetPlayer())
    Return true
EndFunction

Function StandBy(Actor npc)
    {A visitor who has reached the player and may not speak yet (somebody else has the word, or the player is in a
    fight) stands where they are, looking at the player. Their travel package kept them walking at the player all
    the while: "got bugged running against the player" (the user, 2026-12-03).}
    If npc == None || StandingBy == npc
        Return
    EndIf
    StandingBy = npc
    ; A sandbox around the spot they stand on, and the travel packages off: while they wait they may idle a few
    ; steps off (at a brazier, 340 units away, in the test), and they step up when the word is theirs (StandByOver).
    ; What did not hold them, all played 2026-12-03: the walk package pointed at themselves (Adrianne went on from
    ; 215 units to 44 and stood in the player's face); and the walk package pointed at a marker at their feet, which
    ; holds an arrived visitor (StandAt) but had Idolaf pacing between 44 and 137 units while he waited.
    PO3_SKSEFunctions.SetLinkedRef(npc, npc as ObjectReference, Core.IntelEngine_TravelTarget)
    ActorUtil.AddPackageOverride(npc, Core.SandboxNearPlayerPackage, Core.PRIORITY_TRAVEL, 1)
    ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Walk)
    ActorUtil.RemovePackageOverride(npc, Core.TravelPackage_Jog)
    npc.EvaluatePackage()
    npc.SetLookAt(Game.GetPlayer())
    Core.DebugMsg("Story: " + npc.GetDisplayName() + " stands by at the player's side")
EndFunction

Function StandByOver(Actor npc, Bool steppingUp = false)
    {They walk again: up to the player because the word is theirs now (steppingUp), or after a player who moved on
    while they stood by.}
    If npc == None || StandingBy != npc
        Return
    EndIf
    StandingBy = None
    ; (Standing near for a while is not having arrived: they walk the last steps first.)
    NearPlayerSince = -1.0
    ActorUtil.RemovePackageOverride(npc, Core.SandboxNearPlayerPackage)
    ReapplyTravelPackage(npc)
    ; The arrival is watched closely again. That watch fires once, and it did when they first reached the player: left
    ; to the three-second look alone they would be in the player's face before anyone noticed.
    Int slot = Core.FindSlotByAgent(npc)
    If slot >= 0 && !IsNPCToNPCType()
        IntelEngine.ArmProximityArrival(slot, npc as ObjectReference, Game.GetPlayer() as ObjectReference, Self, "IntelEngine_StoryEngine", "OnProximityArrived")
    EndIf
    If steppingUp
        Core.DebugMsg("Story: " + npc.GetDisplayName() + " steps up to the player: the word is theirs")
    Else
        Core.DebugMsg("Story: " + npc.GetDisplayName() + " follows again (the player moved on)")
    EndIf
EndFunction

Bool Function HeldByScene(Actor npc)
    {4.3: this visitor's line was asked for on the way, and meanwhile a scene near the player began to speak, or is about to.
    SkyrimNet has no way to take one person's line back (its purge silences everybody), but it drops a line that does not get
    the floor within fifteen seconds. So they stand by until the scene is over, and SaidAhead decides then: spoken meanwhile,
    it is not asked for again; dropped, it is asked for once more. Three minutes after the asking at the most, and not after
    a load.}
    If npc == None || WordAheadNPC != npc || WordAheadAt < 0.0
        Return false
    EndIf
    Float age = Utility.GetCurrentRealTime() - WordAheadAt
    Return age >= 0.0 && age < 180.0 && IntelEngine_Speech.ScriptedDialogueBusy()
EndFunction

Actor TurnWaitNPC          ; the visitor standing by until somebody else's talk with the player is over
Float TurnWaitSince = 0.0   ; real seconds: since when

Bool Function WaitsTheirTurn(Actor npc, Int claimedGeneration, String storyType, Bool atArrival = false)
    {True while this visitor, come to say something to the player, has to wait. Somebody else is talking with the
    player: they stand by, and speak once that talk is over (asked again at every look; after a minute and a half a
    story's asker lets it be and comes another time, a one-off visitor says their piece after all). Or another story
    came to the player or ended while a story's asker was on the way: they let it be for now. The play session of
    2026-11-22: Acolyte Jenssen walked in on the last words of another story and his request was sent into that talk;
    SkyrimNet gave it to the man who was speaking.}
    If npc == None || !(storyType == "seek_player" || storyType == "informant" || storyType == "quest" || storyType == "message")
        Return false
    EndIf
    ; Wait on the existing arrival poll. The 90-second courtesy timeout must not
    ; force a line into a long quest scene or count it as a failed visit.
    If IntelEngine_Speech.ScriptedDialogueBusy()
        TurnWaitNPC = None
        Return true
    EndIf
    Int arc = StorageUtil.GetIntValue(npc, "Intel_ArcOffer", 0)
    If arc > 0 && !IntelEngine.ArcQuietNow(arc)
        Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " lets it be for now: another story came to the player or ended within the hour")
        TurnWaitNPC = None
        DeferStory(npc, claimedGeneration, storyType, false, atArrival)
        Return true
    EndIf
    If !IntelEngine.ArcTalkWithAnother(npc)
        TurnWaitNPC = None
        Return false
    EndIf
    Float now = Utility.GetCurrentRealTime()
    If TurnWaitNPC != npc || now < TurnWaitSince
        TurnWaitNPC = npc
        TurnWaitSince = now
        npc.SetLookAt(Game.GetPlayer())
        Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " waits their turn: the player is talking with somebody else")
    ElseIf now - TurnWaitSince > 90.0
        TurnWaitNPC = None
        If arc <= 0
            Return false
        EndIf
        Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " has waited long enough and comes another time")
        DeferStory(npc, claimedGeneration, storyType, false, atArrival)
    EndIf
    Return true
EndFunction

Bool Function JoinedOnTheWay(Actor npc, Int claimedGeneration, String storyType, Bool atArrival = false)
    {True, and the trip is over without a word, when somebody who set out to the player with a matter of their own has joined the
    player's company meanwhile. A companion keeps it to themselves until the player asks (Arcs.h, AtTheirSide): a story they
    were bringing waits with them like any other companion's. Somebody else's word is still handed over (a courier), a story's
    next step is still said (DispatchArcVisit), and so is a line already on its way, or the answer to the player's question.}
    If npc == None || StorageUtil.GetIntValue(npc, "Intel_SetOutApart", 0) != 1 || !IntelEngine.StoryPartyHeld(npc)
        Return false
    EndIf
    If storyType != "seek_player" && storyType != "informant" && storyType != "stalker" && storyType != "message"
        Return false
    EndIf
    If storyType == "message"
        String senderName = StorageUtil.GetStringValue(npc, "Intel_MessageSender")
        If senderName != "" && senderName != npc.GetDisplayName()
            Return false
        EndIf
    EndIf
    If !StillOwns(npc, claimedGeneration, storyType, atArrival) || SaidAhead(npc) || SoughtOffer(npc)
        Return false
    EndIf
    IntelEngine_API.PartnerTrip(npc, "arrived", storyType)
    If RoadSetOff > 0.0 || (RoadSetOff == 0.0 && storyType == "seek_player")
        ; The two have met: the way is remembered as one that ended with the player, not as a visit in vain.
        RoadSetOff = -1.0
        String purpose = storyType
        If GrievanceRoute > 0 && storyType == "seek_player"
            purpose = "confront"
        EndIf
        String roadMemory = IntelEngine_Speech.RememberJourney(npc, purpose, 1)
        If roadMemory != ""
            Core.InjectFact(npc, roadMemory)
        EndIf
    EndIf
    Int questOffered = StorageUtil.GetIntValue(npc, "Intel_QuestOffer", 0)
    DeferStory(npc, claimedGeneration, storyType, false, atArrival)
    If questOffered > 0
        ; (As when nobody comes, IntelEngine_Quests.OnQuestOffer: nothing was offered, and the plan is dropped.)
        StorageUtil.UnsetIntValue(npc, "Intel_QuestOffer")
        IntelEngine.QuestEndPlanned(questOffered, 17)   ; Ending::Lapsed, no refusal or memory
    EndIf
    Return true
EndFunction

Bool Function HeldBackByCompany(Actor npc, Int claimedGeneration, String storyType, Bool atArrival = false)
    {True (and the visit is called off for now) when this visitor is bringing a story to the player and someone that
    story is about stands with the player: they turn back before they are close and wait for a moment when the two
    are apart (the user, 2026-11-19: Sven brought his trouble "while Faendal was standing beside me all the time").}
    Int arc = StorageUtil.GetIntValue(npc, "Intel_ArcOffer", 0)
    Actor player = Game.GetPlayer()
    If arc <= 0 || npc == None || !npc.Is3DLoaded()
        Return false
    EndIf
    If npc.GetParentCell() != player.GetParentCell() && (npc.IsInInterior() || player.IsInInterior())
        Return false
    EndIf
    If npc.GetDistance(player) > COMPANY_LOOK_DISTANCE
        Return false
    EndIf
    ; A new emergency can have arisen during travel. Yield before requesting
    ; the arrival line and release the same packages as another deferred visit.
    If IntelEngine.ArcField(arc, "interrupted") == 1
        DeferStory(npc, claimedGeneration, storyType, false, atArrival)
        Return true
    EndIf
    If IntelEngine.ArcCompany(arc) == None
        Return false
    EndIf
    DeferStory(npc, claimedGeneration, storyType, true, atArrival)
    Return true
EndFunction

Function DeferStory(Actor npc, Int claimedGeneration, String storyType, Bool company = false, Bool atArrival = false)
    {They were on their way to the player at a walk and the player is gone (left the place, or walked off faster than
    they follow): they let it be and go back to their day. A story they were bringing keeps until the two next meet.
    company: they turned back because someone the story is about stands with the player.
    atArrival: asked by the arrival itself, which holds the trip (ArrivalHandling).}
    If !atArrival && ArrivalHandling && StillOwns(npc, claimedGeneration, storyType, true)
        ; They have reached the player this moment, and the arrival says what becomes of the visit. Put off from here it lost its
        ; offer and went on all the same.
        Return
    EndIf
    Int arc = StorageUtil.GetIntValue(npc, "Intel_ArcOffer", 0)
    If company
        Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " holds back (someone of the story is with the player): it waits until they are apart")
    ElseIf StorageUtil.GetIntValue(npc, "Intel_FirstMeeting", 0) == 1
        Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " has not met the player this time: they go home with what they were told")
    ElseIf IntelEngine.StoryPartyHeld(npc)
        Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " has joined the player's company on the way: they keep what they came for to themselves, unless they are asked")
    Else
        Core.DebugMsg("Story [" + storyType + "]: " + npc.GetDisplayName() + " could not reach the player (gone): it waits until they next meet")
    EndIf
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkStartDist")
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkPlayerX")
    StorageUtil.UnsetFloatValue(npc, "Intel_WalkPlayerY")
    StorageUtil.UnsetIntValue(npc, "Intel_WalkStartReach")
    Int slot = Core.FindSlotByAgent(npc)
    If (slot >= 0) && StillOwns(npc, claimedGeneration, storyType, atArrival)
        Core.ClearSlot(slot)
    EndIf
    Core.RemoveIntelPackages(npc)
    If StillOwns(npc, claimedGeneration, storyType, atArrival)
        CleanupStoryDispatch()
        Core.ReleaseLinger(npc)
    EndIf
    If arc > 0
        StorageUtil.UnsetIntValue(npc, "Intel_ArcOffer")
        If company
            IntelEngine.ArcOfferHeldBack(arc)
        Else
            IntelEngine.ArcOfferDeferred(arc)
        EndIf
    EndIf
    If company
        Core.WalkBack(npc)
    EndIf
EndFunction

Bool Function StoryTypeJogs(String storyType)
    {The story types whose NPC travels on the jog package (the sneaking ones use the stalk package, and an
    attacker's charge is meant to be fast all the way).}
    return storyType != "stalker" && storyType != "ambush" && storyType != "ambush_charge" && storyType != "ambush_combat" && storyType != "quest_guide"
EndFunction

Bool Function ShouldWalkLastStretch(Actor npc, Actor target)
    {In front of the one they are coming to see: in the same room, or within STORY_WALK_DISTANCE outdoors.}
    If npc == None || target == None || !npc.Is3DLoaded() || !target.Is3DLoaded()
        return false
    EndIf
    If npc.IsInInterior()
        return npc.GetParentCell() == target.GetParentCell()
    EndIf
    Float stretch = npc.GetDistance(target)
    return stretch > 0.0 && stretch <= STORY_WALK_DISTANCE
EndFunction

Function ReapplyTravelPackage(Actor npc, Bool starting = false)
    {Visits and later legs of a dispatch remove only IntelEngine's overrides. Other dispatches retain
    their existing startup behavior.}
    ; Determine travel target: NPC target or player
    Actor target = Game.GetPlayer()
    If IsNPCToNPCType() && ActiveSecondNPC != None
        target = ActiveSecondNPC
    EndIf

    ; Stalkers and stealth ambushers use sneak travel package (walk speed + Always Sneak flag)
    Package travelPkg = Core.TravelPackage_Jog
    If ActiveStoryType == "stalker" || ActiveStoryType == "ambush"
        If Core.TravelPackage_Stalk
            travelPkg = Core.TravelPackage_Stalk
            Core.DebugMsg("Story [" + ActiveStoryType + "]: using TravelPackage_Stalk")
        Else
            Core.DebugMsg("Story [" + ActiveStoryType + "]: WARNING - TravelPackage_Stalk is None! Fill property on IntelEngine quest in CK")
        EndIf
    EndIf

    ; Already in front of the one they are coming to see: walk (see CheckStoryNPCArrival).
    StoryWalkingLastStretch = false
    If travelPkg == Core.TravelPackage_Jog && StoryTypeJogs(ActiveStoryType) && ShouldWalkLastStretch(npc, target)
        travelPkg = Core.TravelPackage_Walk
        StoryWalkingLastStretch = true
    EndIf
    ; Someone coming to the player with something to say comes at a walk, as people do. Only those who have truly
    ; been looking for the player hurry (the user, 2026-11-19: "Maybe the running should be reduced to walking so it
    ; looks less targeted and more natural... Running into the player is only by people who have genuinely been
    ; looking for him, missed him or who want to kill him").
    If travelPkg == Core.TravelPackage_Jog && target == Game.GetPlayer() && StoryComesAtAWalk(ActiveStoryType) && !ActiveStoryHurries
        travelPkg = Core.TravelPackage_Walk
    EndIf

    ; A visitor borrows the NPC only for the visit. Keep other mods' packages underneath ours.
    Core.RemoveIntelPackages(npc, false)
    If GrievanceRoute == 2 && PublicRendezvous && npc == ActiveStoryNPC
        PO3_SKSEFunctions.SetLinkedRef(npc, PublicRendezvous, Core.IntelEngine_TravelTarget)
    Else
        PO3_SKSEFunctions.SetLinkedRef(npc, target as ObjectReference, Core.IntelEngine_TravelTarget)
    EndIf
    ActorUtil.AddPackageOverride(npc, travelPkg, Core.PRIORITY_TRAVEL, 1)
    Utility.Wait(0.1)
    npc.EvaluatePackage()
EndFunction

; =============================================================================
; ANTI-REPETITION SYSTEM
; =============================================================================

Function AddRecentStoryEvent(String summary)
    Actor player = Game.GetPlayer()
    StorageUtil.StringListAdd(player, "Intel_RecentStoryEvents", summary)
    While StorageUtil.StringListCount(player, "Intel_RecentStoryEvents") > 8
        StorageUtil.StringListRemoveAt(player, "Intel_RecentStoryEvents", 0)
    EndWhile
EndFunction

Function AddNPCSocialLog(String eventType, String npc1Name, String npc2Name, String narration, Actor sourceNPC = None, String detail = "")
    {Store structured NPC social interaction for dashboard display. Parallel lists, last 5.}
    Actor player = Game.GetPlayer()
    ; Get hold name from the NPC who initiated the interaction (not the player)
    String locName = ""
    If sourceNPC != None
        locName = IntelEngine.GetActorHoldName(sourceNPC)
    EndIf
    ; Player owns the storage lists, never the location of a remote meeting.
    ; An unresolved hold stays empty instead of seeding future stories with a false sighting.
    ; Pad timestamps for pre-existing rows before appending this entry.
    Int typeCount = StorageUtil.StringListCount(player, "Intel_SocialLog_Type")
    Int timeCount = StorageUtil.FloatListCount(player, "Intel_SocialLog_Time")
    While timeCount < typeCount
        StorageUtil.FloatListAdd(player, "Intel_SocialLog_Time", -1.0)
        timeCount += 1
    EndWhile
    While timeCount > typeCount
        StorageUtil.FloatListRemoveAt(player, "Intel_SocialLog_Time", 0)
        timeCount -= 1
    EndWhile
    ; Align Detail list with Type list (handles both save migration and prior off-by-one bug)
    ; Must run BEFORE adding the new Type entry, otherwise it pads the current entry's slot
    Int detailCount = StorageUtil.StringListCount(player, "Intel_SocialLog_Detail")
    While detailCount < typeCount
        StorageUtil.StringListAdd(player, "Intel_SocialLog_Detail", "")
        detailCount += 1
    EndWhile
    While detailCount > typeCount
        StorageUtil.StringListRemoveAt(player, "Intel_SocialLog_Detail", 0)
        detailCount -= 1
    EndWhile
    StorageUtil.StringListAdd(player, "Intel_SocialLog_Type", eventType)
    StorageUtil.StringListAdd(player, "Intel_SocialLog_NPC1", npc1Name)
    StorageUtil.StringListAdd(player, "Intel_SocialLog_NPC2", npc2Name)
    StorageUtil.StringListAdd(player, "Intel_SocialLog_Text", narration)
    StorageUtil.StringListAdd(player, "Intel_SocialLog_Location", locName)
    StorageUtil.StringListAdd(player, "Intel_SocialLog_Detail", detail)
    StorageUtil.FloatListAdd(player, "Intel_SocialLog_Time", Utility.GetCurrentGameTime())
    While StorageUtil.StringListCount(player, "Intel_SocialLog_Type") > 5
        StorageUtil.StringListRemoveAt(player, "Intel_SocialLog_Type", 0)
        StorageUtil.StringListRemoveAt(player, "Intel_SocialLog_NPC1", 0)
        StorageUtil.StringListRemoveAt(player, "Intel_SocialLog_NPC2", 0)
        StorageUtil.StringListRemoveAt(player, "Intel_SocialLog_Text", 0)
        StorageUtil.StringListRemoveAt(player, "Intel_SocialLog_Location", 0)
        StorageUtil.StringListRemoveAt(player, "Intel_SocialLog_Detail", 0)
        StorageUtil.FloatListRemoveAt(player, "Intel_SocialLog_Time", 0)
    EndWhile
EndFunction


; =============================================================================
; STRING HELPERS
; =============================================================================

String Function BuildInteractionSummary(Actor npc1, String eventText, Actor npc2)
    String n2 = ""
    If npc2
        n2 = npc2.GetDisplayName()
    EndIf
    Return BuildInteractionLine(npc1.GetDisplayName(), eventText, n2)
EndFunction

String Function BuildInteractionLine(String npc1Name, String eventText, String npc2Name)
    {"<npc1> <eventText> with <npc2>", without a leading npc1 name or "with npc2" the text already carries (fix86: "Hulda Hulda told...").
    Names match on the first word of the untagged name, as the narration writes them ("Ollfar told Aldis").}
    String text = eventText
    If StringUtil.Find(text, FirstName(npc1Name) + " ") != 0
        text = npc1Name + " " + text
    EndIf
    ; ponytail: substring match ("Ria" in "Riften") only drops the "with" tail; whole-word if that shows up
    If npc2Name != "" && StringUtil.Find(text, FirstName(npc2Name)) < 0
        Int last = StringUtil.GetLength(text) - 1
        If last > 0 && StringUtil.GetNthChar(text, last) == "."
            text = StringUtil.Substring(text, 0, last)
        EndIf
        text += " with " + npc2Name
    EndIf
    return text
EndFunction

String Function FirstName(String name)
    String n = Core.UntagName(name)
    Int sp = StringUtil.Find(n, " ")
    If sp > 0
        Return StringUtil.Substring(n, 0, sp)
    EndIf
    Return n
EndFunction

; =============================================================================
; JSON PARSING (delegated to C++ natives for performance)
; =============================================================================

Bool Function ParseShouldAct(String response)
    return IntelEngine.StoryResponseShouldAct(response)
EndFunction

String Function BuildFactionQuestNarration(String factionName, String questLocation)
    Int variant = Utility.RandomInt(0, 3)
    If variant == 0
        return "brought urgent word from the " + factionName + " about trouble near " + questLocation
    ElseIf variant == 1
        return "arrived bearing a warning from the " + factionName + " concerning " + questLocation
    ElseIf variant == 2
        return "brought word of trouble brewing at " + questLocation + " - the " + factionName + " need help"
    Else
        return "rushed over with grim news from the " + factionName + " about " + questLocation
    EndIf
EndFunction

Int Function PackToggleBitmask()
    ; Pack MCM toggles into bitmask for C++ validation.
    ; Only reads current property values — no logic to go stale.
    Int t = 0
    If TypeSeekPlayerEnabled
        t += 1
    EndIf
    If TypeInformantEnabled
        t += 2
    EndIf
    If TypeRoadEncounterEnabled
        t += 4
    EndIf
    If TypeAmbushEnabled
        t += 8
    EndIf
    If TypeStalkerEnabled
        t += 16
    EndIf
    If TypeMessageEnabled
        t += 32
    EndIf
    If TypeQuestEnabled
        t += 64
    EndIf
    If TypeFactionAmbushEnabled
        t += 128
    EndIf
    If QuestSubTypeCombatEnabled
        t += 256
    EndIf
    If QuestSubTypeRescueEnabled
        t += 512
    EndIf
    If QuestSubTypeFindItemEnabled
        t += 1024
    EndIf
    If QuestSubTypeFactionCombatEnabled
        t += 2048
    EndIf
    If QuestSubTypeFactionRescueEnabled
        t += 4096
    EndIf
    If QuestSubTypeFactionBattleEnabled
        t += 8192
    EndIf
    return t
EndFunction

Int Function PackEnvFlags(Actor player)
    Int f = 0
    Cell pCell = player.GetParentCell()
    If pCell != None && pCell.IsInterior()
        f += 1
    EndIf
    If IntelEngine.IsPlayerInDangerousLocation()
        f += 2
    EndIf
    return f
EndFunction

String Function ExtractJsonField(String json, String fieldName)
    return IntelEngine.StoryResponseGetField(json, fieldName)
EndFunction

String Function OutingWish(String outing)
    {What the visitor has in mind to do with the player, for their own prompt (H3): said in their own words. That they mean to
    ask, never that they do: the line this goes into is a fact for everybody near, and it may never be voiced.}
    String wanted = OutingWanted(outing)
    If wanted == ""
        Return ""
    EndIf
    String p = Game.GetPlayer().GetDisplayName()
    Return "Now that they are with " + p + " again, they would like " + p + " " + wanted + ", and they mean to ask " + p + " plainly."
EndFunction

String Function OutingWanted(String outing)
    {"to come for a drink with them at the Bannered Mare"; "" for a kind nobody here knows.}
    String[] parts = StringUtil.Split(outing, "|")
    If parts.Length < 1
        Return ""
    EndIf
    String kind = parts[0]
    String place = ""
    If parts.Length > 1 && parts[1] != "-"
        place = parts[1]
    EndIf
    If place == "" && kind == "market"
        place = "town"
    ElseIf place == ""
        place = "the inn"
    EndIf
    If kind == "drink"
        Return "to come for a drink with them at " + place
    ElseIf kind == "meal"
        Return "to share a meal with them at " + place
    ElseIf kind == "market"
        Return "to go round the market in " + place + " with them"
    ElseIf kind == "walk"
        Return "to take a walk with them"
    ElseIf kind == "hunt"
        Return "to go hunting with them in the wilds nearby"
    EndIf
    Return ""
EndFunction
