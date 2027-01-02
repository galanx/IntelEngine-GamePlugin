Scriptname IntelEngine_Arcs extends Quest
{IntelEngine 4.0 story arcs (docs/STORY_ARCS.md in the native plugin): stories of several steps whose people are real
people of a town, whose clues are real items in real homes, and whose branches follow facts of the game and the
player's own choices, never what anyone says. The record and every decision are in the DLL (Arcs.h, ArcBridge.cpp);
this script offers, shows, hides the props, asks the choices, pays and takes people away. It runs on its own quest,
IntelEngine_ArcKeeper; the journal quests IntelEngine_Arc0..3 have no script.}

; ----------------------------------------------------------------------------------------------- numbers of the DLL
Int Property SLOTS = 4 AutoReadOnly
Int Property PHASE_PLANNED = 0 AutoReadOnly
Int Property PHASE_OPEN = 1 AutoReadOnly
Int Property ENDING_DONE = 10 AutoReadOnly
Int Property ENDING_LAPSED = 17 AutoReadOnly   ; never offered: dropped, or run out before anyone heard of it
Int Property ENDING_SETTLED = 18 AutoReadOnly
Int Property ENDING_STAYEDOUT = 19 AutoReadOnly
Int Property EFFECT_PAYGOLD = 1 AutoReadOnly
Int Property EFFECT_JAIL = 2 AutoReadOnly
Int Property EFFECT_SHAME = 3 AutoReadOnly
Int Property EFFECT_PLAYERPAYS = 5 AutoReadOnly
Int Property EFFECT_LEAVE = 6 AutoReadOnly
Int Property EFFECT_BEFRIEND = 7 AutoReadOnly
Int Property EFFECT_ESTRANGE = 8 AutoReadOnly
Int Property EFFECT_GIVEITEM = 9 AutoReadOnly
Int Property EFFECT_CLOSER = 10 AutoReadOnly
Int Property EFFECT_APART = 11 AutoReadOnly
Int Property EFFECT_REMEDY = 12 AutoReadOnly
Int Property KIND_BRAWL = 5 AutoReadOnly
Int Property KIND_CHOOSE = 4 AutoReadOnly
Int Property KIND_VISIT = 7 AutoReadOnly
Int Property KIND_STALK = 12 AutoReadOnly
Int Property PATTERN_MURDER = 3 AutoReadOnly
Int Property PATTERN_TALE = 4 AutoReadOnly
Int Property PATTERN_FEUD = 2 AutoReadOnly
Int Property GEM_RUBY = 0x00063B42 AutoReadOnly
; The game's own brawl (FavorDialogueScript.Brawl): a story event with the opponent, quest DGIntimidateQuest, stage 15
; when the opponent goes down, 180 when the player does, 150 when it turned into a real fight.
Int Property BRAWL_EVENT = 0x00047AE2 AutoReadOnly
Int Property BRAWL_QUEST = 0x00047AE6 AutoReadOnly
Int Property SIGNAL_PLANT = 16777216 AutoReadOnly    ; 1 << 24
Int Property SIGNAL_CHOOSE = 33554432 AutoReadOnly   ; 1 << 25
Int Property SIGNAL_GIVE = 67108864 AutoReadOnly     ; 1 << 26
Int Property SIGNAL_VISIT = 32 AutoReadOnly          ; 1 << 5
Int Property SIGNAL_LINGER = 64 AutoReadOnly         ; 1 << 6
Int Property SIGNAL_GANG = 128 AutoReadOnly          ; 1 << 7
Int Property SIGNAL_PLACE = 16384 AutoReadOnly       ; 1 << 14: a place's heart came into the game, or its marker moved
Int Property SIGNAL_AMBUSH = 8192 AutoReadOnly       ; 1 << 13: the ambush has work for the script (ArcField "ambushdo")
Int Property AMBUSH_PLACE = 1 AutoReadOnly
Int Property AMBUSH_STRIKE = 2 AutoReadOnly
Int Property AMBUSH_CALLOFF = 3 AutoReadOnly
Int Property AMBUSH_CHASE = 4 AutoReadOnly
Int Property AMBUSH_FIGHT = 5 AutoReadOnly
Int Property AMBUSH_STANDDOWN = 6 AutoReadOnly
Int Property KIND_AMBUSH = 11 AutoReadOnly
Int Property LINGER_QUIET_SECONDS = 60 AutoReadOnly  ; a talk gone quiet this long: they go back to their day
; A tale's journal log: two items of IntelEngine.esp per slot whose names the DLL writes (esp/EspBuilder AddTaleHolders).
Int Property HOLDER_TEXT = 0x000058DD AutoReadOnly   ; IntelEngine_TaleText0..3
Int Property HOLDER_CLOSE = 0x000058E1 AutoReadOnly  ; IntelEngine_TaleClose0..3
; Aliases of an arc's journal quest, in the order esp/EspBuilder makes them.
Int Property ALIAS_ASKER = 0 AutoReadOnly
Int Property ALIAS_CULPRIT = 1 AutoReadOnly
Int Property ALIAS_WITNESS = 2 AutoReadOnly
Int Property ALIAS_RIVAL = 3 AutoReadOnly
Int Property ALIAS_VICTIM = 4 AutoReadOnly
Int Property ALIAS_SUSPECT2 = 5 AutoReadOnly
Int Property ALIAS_SUSPECT3 = 6 AutoReadOnly
Int Property ALIAS_ITEM0 = 7 AutoReadOnly
Int Property ALIAS_ITEM1 = 8 AutoReadOnly
Int Property ALIAS_MARKER = 9 AutoReadOnly
Int Property ALIAS_PLACE = 10 AutoReadOnly
Int Property ALIAS_TALE = 11 AutoReadOnly
Int Property ALIAS_CLOSE = 12 AutoReadOnly
Int Property ROLES = 7 AutoReadOnly   ; the people of an arc, roles 1..7 in aliases 0..6

Float Property WATCH_SECONDS = 2.0 AutoReadOnly
Float Property JAIL_DAYS = 2.0 AutoReadOnly
Float Property AWAY_DAYS = 3.0 AutoReadOnly

; Hidden, disabled references that lend the props' names to the journal: two per slot.
ObjectReference[] NameHolders
; A tale's two log holders per slot (the story so far, the ending).
ObjectReference[] TaleHolders
; The leader of each slot's ambush: held here so the body (and what it carries) stays in the world until the tale ends.
Actor[] AmbushLeaders
IntelEngine_Core CoreScript
Bool Asking   ; an arc popup is up (or waiting its turn)
Int RumorStay   ; which arrival at an inn the look for somebody with news belongs to: the newest (BringUpRumor)

; ----------------------------------------------------------------------------------------------- starting

IntelEngine_Core Function Core()
    If CoreScript == None
        CoreScript = Quest.GetQuest("IntelEngine") as IntelEngine_Core
    EndIf
    Return CoreScript
EndFunction

IntelEngine_Quests Function Quests()
    Return Quest.GetQuest("IntelEngine_QuestKeeper") as IntelEngine_Quests
EndFunction

IntelEngine_Threads Function Threads()
    Return Quest.GetQuest("IntelEngine_Threads") as IntelEngine_Threads
EndFunction

Bool Function Enabled()
    IntelEngine_Core c = Core()
    Return c != None && c.StoryEngine != None && c.StoryEngine.LivingWorldLevel > 0
EndFunction

Event OnInit()
    Begin()
EndEvent

Function Begin()
    {On start and on every load (Core's maintenance): the events, the watch.}
    If NameHolders.Length != SLOTS * 2
        NameHolders = new ObjectReference[8]
    EndIf
    If TaleHolders.Length != SLOTS * 2
        TaleHolders = new ObjectReference[8]
    EndIf
    If AmbushLeaders.Length != SLOTS
        AmbushLeaders = new Actor[4]
    EndIf
    ; The DLL forgets the holders with every load (it keeps no references of its own): told again, and the journal's
    ; texts written anew.
    Int slot = 0
    While slot < SLOTS
        If TaleHolders[slot * 2] != None
            IntelEngine.ArcSetHolders(slot, TaleHolders[slot * 2], TaleHolders[slot * 2 + 1])
        EndIf
        slot += 1
    EndWhile
    IntelEngine.ArcApplyTitles()
    RegisterForModEvent("IntelEngine_ArcAskerArrived", "OnAskerArrived")
    ; OStim's own events, heard softly (nothing happens without OStim): while the player's scene runs, nobody comes.
    RegisterForModEvent("ostim_thread_start", "OnOtherSceneStart")
    RegisterForModEvent("ostim_thread_end", "OnOtherSceneEnd")
    RegisterForModEvent("IntelEngine_ArcOffer", "OnArcOffer")
    RegisterForModEvent("IntelEngine_ArcPrivateWord", "OnPrivateWord")
    RegisterForModEvent("IntelEngine_ArcUntie", "OnArcUntie")
    RegisterForModEvent("IntelEngine_ArcClue", "OnArcClue")
    RegisterForModEvent("IntelEngine_ArcSpirit", "OnArcSpirit")
    RegisterForModEvent("IntelEngine_Seam", "OnArrived")
    RegisterForModEvent("IntelEngine_AimLook", "OnAimLook")
    RegisterForSingleUpdate(WATCH_SECONDS)
EndFunction

Quest Function JournalQuest(Int slot)
    If slot < 0 || slot >= SLOTS
        Return None
    EndIf
    Return Quest.GetQuest("IntelEngine_Arc" + slot)
EndFunction

; ----------------------------------------------------------------------------------------------- the offer

Int Function DebugArcWith(Actor asker, Int pattern, Actor other)
    {Test hook: DebugArc with the thief, the rival or the killer chosen.}
    IntelEngine.ArcDebugCast(other)
    Return DebugArc(asker, pattern)
EndFunction

Bool Function DebugRescue(Actor asker)
    {Test hook: a rescue is asked for, as the old dungeon master's quest of that name does (a story about someone
    close to the asker who is held at a place near their town, or nothing).}
    Bool ok = IntelEngine.ArcRequestRescue(asker)
    Core().DebugMsg("Arcs: a rescue asked for " + asker.GetDisplayName() + ": " + ok)
    Return ok
EndFunction

Bool Function DebugHaunt(Actor asker)
    {Test hook: a haunting is asked for (a story about something that walks by night outside one of the places near
    the asker's town), or nothing.}
    Bool ok = IntelEngine.ArcRequestHaunt(asker)
    Core().DebugMsg("Arcs: a haunting asked for " + asker.GetDisplayName() + ": " + ok)
    Return ok
EndFunction

Bool Function DebugHuntRumored(Actor asker)
    {Test hook: a hunt that begins as talk in town (nobody comes to the player; the innkeeper has heard of it, and the
    offer goes out when the player comes to the one who wants help).}
    Bool ok = IntelEngine.ArcRequestHunt(asker, true)
    Core().DebugMsg("Arcs: a hunt asked for " + asker.GetDisplayName() + ", as talk in town: " + ok)
    Return ok
EndFunction

Function DebugSetOut(Int id)
    {Test hook: the asker of a story that began as talk sets out to find someone at the next look (whatever the hour,
    and whether or not they are the kind to).}
    IntelEngine.ArcDebugSetOut(id)
EndFunction

Function DebugEndQuietly(Int id)
    {Test hook: this story ends quietly at its next look, as with the button on its card of the dashboard.}
    IntelEngine_Speech.ArcEndQuietly(id)
EndFunction

Function DebugBringUp()
    {Test hook: whoever keeps the place the player stands in brings up the talk of the day now.}
    BringUpRumor(true)
EndFunction

Function DebugFactionEditor()
    {Test hook: reads what the load order offers the faction editor and saves the faction file as it stands.}
    IntelEngine.FactionEditorSelfTest()
EndFunction

Function DebugRumor(String text, Float weight)
    {Test hook: something goes round the hold the player stands in, as news, with this weight (0.55 crosses one border,
    0.75 three, 0.9 reaches every hold; a game day for each).}
    Int id = IntelEngine.RumorDebugNote(text, None, weight)
    Core().DebugMsg("Arcs: test rumor #" + id + " goes round (weight " + weight + ")")
EndFunction

Event OnArrived(String eventName, String strArg, Float numArg, Form sender)
    {The player arrived somewhere (the director's moments). In an inn, whoever keeps it has heard the talk of the day.
    ("An innkeeper tells you the news", off: they have heard it just the same, and tell it when they are asked.)}
    If (numArg as Int) == 2 && Enabled() && !Core().StoryEngine.TownTalkNoInnNews
        BringUpRumor(false)
    EndIf
EndEvent

Function DebugFreshRumor()
    {Test hook: something fresh goes round the hold the player is in, unless there is something to bring up already, and the
    six hours since the last news are over: whoever keeps the next inn the player walks into has news.}
    Int id = IntelEngine_Speech.RumorDebugFresh("A pedlar swears that a wagon of Honningbrew mead went into the river below the bridge, and that nobody has found a single cask of it since.")
    StorageUtil.UnsetFloatValue(self, "Intel_RumorBroughtUp")
    Core().DebugMsg("Arcs: the news of this hold is rumor #" + id)
EndFunction

Function DebugInnStay()
    {Test hook: a stay at the inn the player stands in from its beginning, as if they had just come in, with something fresh
    to tell (DebugFreshRumor). IntelEngine.log says what each look finds ("Rumors: the news waits ...").}
    DebugFreshRumor()
    BringUpRumor(false)
EndFunction

Function BringUpRumor(Bool now)
    {The one who keeps the place passes on the one thing most worth a word: trouble someone wants help with first,
    else something new that has weight. Once in a while (six game hours), after the player has had a moment to come
    in, never at a bad moment, never the same thing twice. They say it themselves, in their own words (a narration
    to SkyrimNet); the DLL chooses what (RumorBridge::BringUp).
    4.3: not now is not never. Where people know the player the first minute is all greetings, or a quest's talk, and
    whoever keeps the place was asked once and then no more (the Sleeping Giant on 16 December: two minutes of
    Delphine's quest, and three fresh pieces of news that nobody told). It is looked for while the player stays, for
    four minutes, after the first one only when they have been silent for a while. (now: the test hook, one try.)}
    Int stay = RumorStay
    If !now
        ; The newest arrival counts. Taken before anything is asked: at every call another arrival may run.
        RumorStay += 1
        stay = RumorStay
    EndIf
    Float last = StorageUtil.GetFloatValue(self, "Intel_RumorBroughtUp", -10.0)
    If !now && (Utility.GetCurrentGameTime() - last) * 24.0 < 6.0
        IntelEngine_Speech.RumorHeld(0.0, "the last news is less than six hours old", true)
        Return
    EndIf
    Actor player = Game.GetPlayer()
    Cell entry = player.GetParentCell()
    If entry == None
        Return
    EndIf
    Float waited = 0.0
    Int asked = 0
    Actor owes = None       ; who was asked for the line that has not come
    Bool over = false
    While !over
        If !now
            Float pause = 5.0
            If waited == 0.0
                pause = 7.0
            ElseIf waited >= 60.0
                pause = 10.0
            EndIf
            Utility.Wait(pause)
            ; (A newer arrival looks from here on, somebody told them meanwhile, or the player has just switched it off.)
            If stay != RumorStay || StorageUtil.GetFloatValue(self, "Intel_RumorBroughtUp", -10.0) != last || Core().StoryEngine.TownTalkNoInnNews
                Return
            EndIf
            waited += pause
        EndIf
        over = now || waited > 230.0
        Float silent = -1.0
        If waited > 60.0
            silent = IntelEngine.GetSecondsSincePlayerSpoke()
        EndIf
        String why = ""
        If player.IsInCombat() || player.GetParentCell() != entry
            why = "the player has left, or fights"
            over = true
        ElseIf Utility.IsInMenuMode()
            why = "a menu is open"
        ElseIf IntelEngine_Speech.ScriptedDialogueBusy()
            why = "a talk or a scene of the game goes on"
        ElseIf Core().ChoiceOpen()
            ; (4.3: a question of ours waits for the player's answer. It is no moment for the news of the day, least of all
            ; from the very person the question is about: Saadia passed on hearsay while she waited for leave to go.)
            why = "a question waits for the player's answer"
        ElseIf silent >= 0.0 && silent < 15.0
            why = "the player is talking"
        ElseIf owes != None && IntelEngine_Speech.LineOwedSeconds(owes) < 0.0
            ; They have spoken between two looks: it may have been the news, late. Nobody tells it twice in a row.
            why = "they have spoken since they were asked"
            over = true
        ElseIf owes != None && IntelEngine_Speech.LineOwedSeconds(owes) < 45.0
            why = "their line may still come"       ; (not heard after forty-five seconds it is not on its way)
        Else
            ; Whoever keeps the place has to stand within earshot (SkyrimNet's own distance): a player who has just come
            ; in may still be at the door.
            Actor teller = IntelEngine.RumorPublican()
            String word = ""
            If teller != None
                word = IntelEngine.RumorBringUp(teller)
            EndIf
            If word != ""
                Int told = PassOnNews(teller, player, entry, word)
                If told == 1
                    Return
                ElseIf told == 0
                    why = "something came between"
                Else
                    ; Once more in the same stay: each line that is asked for is paid for, whether it comes or not.
                    asked += 1
                    last = StorageUtil.GetFloatValue(self, "Intel_RumorBroughtUp", -10.0)
                    why = "the line never came"
                    owes = None
                    If IntelEngine_Speech.LineOwedSeconds(teller) >= 0.0
                        owes = teller
                    EndIf
                    over = over || told == -2 || asked >= 2
                EndIf
            EndIf
        EndIf
        IntelEngine_Speech.RumorHeld(waited, why, over)
    EndWhile
EndFunction

Int Function PassOnNews(Actor teller, Actor player, Cell entry, String word)
    {The word they were given is asked of them. 1: they have said it. 0: the moment was gone before it was asked for.
    -1: the line never came. -2: nor is it to be asked for again now, since they have spoken meanwhile (it may have been
    that very line, late) or SkyrimNet tells nothing of its lines in this game.}
    String cue = "has heard something and passes it on to " + player.GetDisplayName() + " unasked, in their own words, as hearsay: " + word
    ; Recheck after selection. Never credit a vanilla line to a withheld rumor.
    If player.GetParentCell() != entry || teller.GetParentCell() != entry || teller.GetCurrentScene() != None || IntelEngine_Speech.ScriptedDialogueBusy() || Core().ChoiceOpen()
        IntelEngine.RumorBroughtUp(teller, false)
        Return 0
    EndIf
    If SkyrimNetApi.DirectNarration(IntelEngine_Speech.NamedNarration(teller, cue, player), teller, player) != 0
        IntelEngine.RumorBroughtUp(teller, false)
        Return -1
    EndIf
    IntelEngine_Speech.RumorAsked(teller)
    Float day = Utility.GetCurrentGameTime()
    StorageUtil.SetFloatValue(self, "Intel_RumorBroughtUp", day)
    Core().DebugMsg("Arcs: " + teller.GetDisplayName() + " brings up the talk of the day: " + word)
    ; Told is what was said. A line that never came (not voiced, the model silent) is nobody's memory and is not
    ; counted: Keerava "remembered" passing on something she had never said. A new arrival tries again in an hour.
    Bool said = SaidWithin(teller, 30.0)
    IntelEngine.RumorBroughtUp(teller, said)
    If said
        Return 1
    EndIf
    StorageUtil.SetFloatValue(self, "Intel_RumorBroughtUp", day - 5.0 / 24.0)
    If IntelEngine_Speech.LineOwedSeconds(teller) < 0.0
        Return -2
    EndIf
    Return -1
EndFunction

Bool Function SaidWithin(Actor npc, Float most)
    {After they were given something to say: has their line begun within this long (queued, being voiced or heard)?}
    Float waited = 0.0
    While waited < most && npc != None && npc.Is3DLoaded()
        Float since = IntelEngine.GetSecondsSinceNPCSpoke(npc)
        If Quests().Speaking(npc) || (since >= 0.0 && since <= waited + 0.5)
            Return true
        EndIf
        Utility.Wait(0.5)
        waited += 0.5
    EndWhile
    Return false
EndFunction

Bool Function DebugHunt(Actor asker)
    {Test hook: a hunt is asked for (a story about what is killing people near the asker's town: what was left of a
    victim to look at, and what did it to face), or nothing.}
    Bool ok = IntelEngine.ArcRequestHunt(asker)
    Core().DebugMsg("Arcs: a hunt asked for " + asker.GetDisplayName() + ": " + ok)
    Return ok
EndFunction

Function DebugSkill(String skill)
    {Test hook: where the player stands in a skill, as the game counts it (level, experience toward the next).}
    ActorValueInfo info = ActorValueInfo.GetActorValueInfoByName(skill)
    If info == None
        Core().DebugMsg("Arcs: skill " + skill + ": the game knows none by that name")
        Return
    EndIf
    Int level = Game.GetPlayer().GetBaseActorValue(skill) as Int
    Core().DebugMsg("Arcs: skill " + skill + ": level " + level + ", experience " + info.GetSkillExperience() + " of " + info.GetExperienceForLevel(level) + " (improve " + info.GetSkillImproveMult() + " x level^curve + " + info.GetSkillImproveOffset() + ")")
EndFunction

Function DebugTitle(Int lean)
    {Test hook: the next story comes of a title when the facts allow it: 5 a Thane's matter, 1 a petition.}
    IntelEngine.ArcDebugTitle(lean)
EndFunction

Function DebugNewFace(Actor akWho)
    {Test hook: the next story has a part for someone the player has not met, whatever was told lately. The player's
    own reference (0x14): whoever is dealt; anyone else: that person, wherever they are.}
    IntelEngine.ArcDebugNewFace(akWho)
EndFunction

Function DebugThanks(Int kind)
    {Test hook: the next story's asker thanks with a lesson in their craft (1) or goods of their trade (2), when they
    have one to give; a test's own tale too.}
    IntelEngine.ArcDebugThanks(kind)
EndFunction

Bool Function DebugTale(Actor asker)
    {Test hook (in-game tests): asks the dungeon master for a tale with this asker, as the director does; the offer
    comes once it is written (IntelEngine_ArcOffer). False when none can be asked for now.}
    Return IntelEngine.ArcRequestTale(asker)
EndFunction

Int Function DebugReach(Actor who)
    {Test hook: how the director's distance rule sees this person (the log says it in words).}
    Return IntelEngine.ArcDebugReach(who)
EndFunction

Int Function DebugBadFactionName(Actor who)
    {Test hook (a crash report of 2026-11-25): this person's factions hand out names that are no text, the line that
    describes them is built, and the names are put back. The log has the line; -1 without a faction to try it on.}
    Return IntelEngine.ArcDebugBadFactionName(who)
EndFunction

Bool Function DebugTaleWhy(Actor asker, String why)
    {Test hook: a tale as the director asks for one: the asker's own reason, and they come to the player wherever the
    player is.}
    Return IntelEngine.ArcRequestTaleWhy(asker, why)
EndFunction

Function DebugHeart(Actor who, Int sparked, Int stance, Float refusedDaysAgo = -1.0)
    {Test hook: tells the DLL what a relationship mod would keep about this person and the player (something of the
    heart on their side, the player's answer to it: -1, 0, 1; for a no, how many game days ago it was first seen),
    without touching any mod's records. Someone such a mod tracks is told again from its own records within a minute.}
    Float refusedAt = -1.0
    If stance < 0 && refusedDaysAgo >= 0.0
        refusedAt = Utility.GetCurrentGameTime() - refusedDaysAgo
    EndIf
    IntelEngine.ArcHeart(who, sparked, stance, 0, false, 0, false, refusedAt)
EndFunction

Bool Function DebugTaleFile(Actor asker, String path)
    {Test hook: a tale written by hand (JSON at an absolute path), cast from the asker's town and offered like any other.}
    Return IntelEngine.ArcDebugTaleFile(asker, path)
EndFunction

Bool Function DebugBond(Actor who)
    {Test hook: how this person stands with the player is read now from what they remember of the player (as it is
    for everybody, by and by, in a game without a relationship mod). The answer comes to IntelEngine.log a few
    seconds later ("Bonds: ... stands to the player as ..."); DebugBondOf says it afterwards.}
    Bool ok = IntelEngine.BondJudge(who)
    Core().DebugMsg("Bonds: a reading asked for " + who.GetDisplayName() + ": " + ok)
    Return ok
EndFunction

Function DebugBondOf(Actor who)
    {Test hook: what was last read of this person, in the log.}
    Core().DebugMsg("Bonds: " + who.GetDisplayName() + " - " + IntelEngine.BondDescribe(who))
EndFunction

Function DebugPlace()
    {Test hook: logs whether the player is where nobody is sent (another plane, a dungeon).}
    String why = IntelEngine.PlaceBarsNow()
    If why == ""
        why = "no: people may come to the player here"
    EndIf
    Core().DebugMsg("Arcs: a place nobody is sent to? " + why)
EndFunction

Function DebugCosts(Actor who)
    {Test hook: what the parts of a tale's request cost for this person (IntelEngine.log).}
    IntelEngine.ArcDebugCosts(who)
EndFunction

Function DebugQuestBusy()
    {Test hook: logs whether a quest of the journal holds the town's stories back right now.}
    Core().DebugMsg("Arcs: busy with a quest of the journal? " + IntelEngine.ArcQuestBusyNow())
EndFunction

Function DebugPrivate()
    {Test hook: logs why nobody in arms would come upon the player now, or that they may.}
    String why = IntelEngine.PrivateMomentNow()
    If why == ""
        why = "nothing: the player is on the road and may be come upon"
    EndIf
    Core().DebugMsg("Arcs: a private moment? " + why)
EndFunction

Function DebugOtherScene(Bool on)
    {Test hook: another mod's scene with the player begins, or is over.}
    IntelEngine.LivingWorldSceneBusy(on)
EndFunction

; 4.4: people who come for something the player did in a quest (Pursuits.h, docs/PURSUITS.md). asKept: what the save has of the earlier ones.
String Function PursuitDue(String asKept, String asTest) Global Native
String Function PursuitWhy(String asSide, String asPlayer) Global Native
Bool Function PursuitStands(String asSide) Global Native
String Function PursuitKept(String asKept, String asSide, Bool abGone) Global Native

Function DebugPursuit(String asId)
    {Test hook: the party of this cause comes at once, if its conditions hold and nothing keeps it away here (not the roll, not the rest).}
    Core().StoryEngine.PursuitComes(asId)
EndFunction

Function DebugPatrolAlways(Bool on)
    {Test hook: every moment the director lets land is a faction's patrol (while some faction holds the player for
    an enemy), with no rest between two.}
    IntelEngine.FactionPatrolTest(on)
EndFunction

Function DebugReadProp(Int id, Int p, Bool fromPack)
    {Test hook: a copy of story id's item p, stamped as the story stamps it, read as the player would: from the
    ground in front of them (fromPack false: the book opens on the reference) or from their pack (fromPack true:
    the copy is put there and read). Papers show the story's words (ArcBridge::BookOpened).}
    Actor player = Game.GetPlayer()
    Form base = IntelEngine.ArcForm(id, "prop" + p)
    If base == None
        Core().DebugMsg("Arcs: #" + id + " has no item " + p)
        Return
    EndIf
    ObjectReference stamped = player.PlaceAtMe(base, 1, false, true)
    stamped.SetDisplayName(IntelEngine.ArcText(id, "prop" + p), true)
    If fromPack
        player.AddItem(stamped, 1, true)
        player.EquipItem(base, false, true)
    Else
        stamped.MoveTo(player, 60.0 * Math.Sin(player.GetAngleZ()), 60.0 * Math.Cos(player.GetAngleZ()), 40.0)
        stamped.Enable()
        stamped.Activate(player)
    EndIf
    Core().DebugMsg("Arcs: #" + id + " " + IntelEngine.ArcText(id, "prop" + p) + " read " + fromPack)
EndFunction

Function DebugBondNoMod(Bool on)
    {Test hook: go on as if no relationship mod were installed (this session only), so that what was read counts.}
    IntelEngine.BondPretendNoMod(on)
EndFunction

Int Function DebugArc(Actor asker, Int pattern = 0)
    {Test hook (in-game tests): plans an arc with this asker as the director will and sends them to the player to ask;
    the id, 0 when none fits or they cannot come.}
    Int id = IntelEngine.ArcPlan(asker, pattern)
    If id <= 0
        Return 0
    EndIf
    ; By the door every offer goes out of (OnArcOffer does the rest): the hook used to send the asker straight off, so a
    ; test never met the rule on who goes to the player and who waits.
    IntelEngine.ArcOffer(id, asker)
    Return id
EndFunction

Bool Function DebugAccept(Int id)
    {Test hook: the offer of a planned story counts as taken on, as a yes in talk or "I'll do it" in the window would
    make it. For a test setup that has neither a model to read the answer nor a window to click (the version rig).}
    If id <= 0 || IntelEngine.ArcField(id, "phase") != PHASE_PLANNED || !IntelEngine.ArcAccept(id)
        Return false
    EndIf
    Open(id)
    Return true
EndFunction

Bool Function CalledOff(Int id)
    {A story that is to take a real life nobody may take now ("Stories may kill real people" was switched off since it
    was made, or its dead has come to be close to the player) is not told: the plan is dropped, nobody remembers it.}
    If IntelEngine.ArcField(id, "phase") != PHASE_PLANNED || IntelEngine.ArcField(id, "spared") != 1
        Return false
    EndIf
    IntelEngine.ArcDrop(id)
    Core().DebugMsg("Arcs: #" + id + " is to take a life that may not be taken now; the story is called off")
    Return true
EndFunction

Function TheMurder(Int id)
    {A murder's victim dies before the asker reaches the player: at home, out of anyone's sight, by the killer's hand
    (the game's death reactions follow: mourning, the town's talk).}
    If IntelEngine.ArcField(id, "pattern") != PATTERN_MURDER
        Return
    EndIf
    ; (Who may not be killed is not staged: a child, with "Stories may kill real people" off anybody. Asked last, right
    ; before the kill, so that nothing can change in between.)
    Actor killer = IntelEngine.ArcForm(id, "culprit") as Actor
    Actor victim = IntelEngine.ArcStageVictim(id)
    If victim == None
        Return
    EndIf
    victim.Kill(killer)
    Core().DebugMsg("Arcs: #" + id + " " + victim.GetDisplayName() + " was killed at home")
EndFunction

Event OnOtherSceneStart(String eventName, String strArg, Float numArg, Form sender)
    {OStim: a scene has begun; thread 0 is always the player's.}
    If numArg as Int == 0
        IntelEngine.LivingWorldSceneBusy(true)
    EndIf
EndEvent

Event OnOtherSceneEnd(String eventName, String strArg, Float numArg, Form sender)
    If numArg as Int == 0
        IntelEngine.LivingWorldSceneBusy(false)
    EndIf
EndEvent

Event OnArcClue(String eventName, String strArg, Float numArg, Form sender)
    {The player looked closely at what a story left outside a place (their hand on it; the DLL hears it,
    ArcBridge::Activated): what they see there, in the story's own words. After that it is theirs to search like any
    other of the dead. The step is done by the watch, whenever the story comes to it.}
    Int id = numArg as Int
    Int k = strArg as Int
    ObjectReference lies = sender as ObjectReference
    If lies != None
        lies.BlockActivation(false)
    EndIf
    String seen = IntelEngine.ArcText(id, "cluetext" + k)
    Core().DebugMsg("Arcs: #" + id + " the player looked at what was left (" + k + "): " + seen)
    If seen != "" && lies != None
        ; IntelEngine's own window, like every other moment of a story (the game's plain message box showed no words
        ; at all in the test profile). Looked at, the dead can be searched like any other.
        ; "Stand up" last: that is what Esc answers.
        String answer = Core().ShowChoice(lies.GetDisplayName(), "What you see", seen, "Search the body", "Stand up")
        If answer == "Search the body"
            lies.Activate(Game.GetPlayer())
        EndIf
    EndIf
EndEvent

Event OnArcUntie(String eventName, String strArg, Float numArg, Form sender)
    {The player cut someone loose whom a story held bound (they activated them; the DLL hears it, ArcBridge::Activated):
    the bonds come off now, not at the next look.}
    WatchCaptives()
EndEvent

Event OnPrivateWord(String eventName, String strArg, Float numArg, Form sender)
    Actor asker = sender as Actor
    Int id = numArg as Int
    Actor player = Game.GetPlayer()
    If asker == None || !Enabled() || IntelEngine.ArcField(id, "phase") != PHASE_PLANNED || asker.IsDead() || asker.IsInCombat()
        Return
    EndIf
    Cell room = player.GetParentCell()
    If room != None && room.IsInterior() && asker.GetParentCell() == room && asker.Is3DLoaded() && !IntelEngine.ArcTalkWithAnother(asker)
        Core().SendTaskNarration(asker, "wants a quiet word with " + player.GetDisplayName() + ". Ask briefly to speak in private and leave the subject unspoken.", player)
    EndIf
EndEvent

Event OnArcOffer(String eventName, String strArg, Float numArg, Form sender)
    {The director planned an arc (ArcBridge::PlanFor): its asker comes to the player as a story visitor; a murder's
    victim dies now, out of sight.}
    Int id = numArg as Int
    Actor asker = sender as Actor
    If id <= 0 || asker == None
        Return
    EndIf
    If CalledOff(id)
        Return
    EndIf
    IntelEngine_Core c = Core()
    Bool went = false
    String atTheDoor = ""
    If Enabled() && c.StoryEngine != None
        went = c.StoryEngine.DispatchArcOffer(asker, id)
        If !went
            atTheDoor = c.StoryEngine.LastDispatchRefusal()   ; (of this very try: DispatchArcOffer empties it first)
        EndIf
    EndIf
    If !went
        ; H41: at the player's own door. Nobody came to open: they found nobody home, the story keeps and they call
        ; once more (ArcKnockedInVain says when, and puts it off to the next meeting after a second knock). Sent away:
        ; the player's answer, and nobody knocks again within the hour for having come far.
        If atTheDoor == "nobody"
            IntelEngine_Speech.ArcKnockedInVain(id)
            Return
        EndIf
        ; (Who owes a second call after a knock in vain and cannot set out just now tries again within the hour, as
        ; one who came far does: the story they were kept is not lost to another visitor being on the way.)
        If (IntelEngine.ArcField(id, "camefar") == 1 || IntelEngine.ArcField(id, "knocked") == 1) && atTheDoor != "door"
            ; Someone who came all the way from another hold does not turn back because the moment was wrong (another
            ; visitor on the way): they wait an hour and try again, while their story stands.
            IntelEngine.ArcOfferLater(id)
            Return
        EndIf
        ; A written tale blocked before the asker set out can wait on the map for the next meeting.
        ; Do not turn a refusal at the door into a new lead or start the journal before acceptance.
        ; (4.3: nor is a story lost that was put off before: somebody had set out with it already, and the next try was
        ; refused because another visitor had only just been. A written tale is kept for that reason at its first try too.)
        If IntelEngine.ArcField(id, "rumored") == 1 || (IntelEngine.ArcField(id, "deferred") == 1 && atTheDoor != "door") || ((atTheDoor == "wait_here" || atTheDoor == "approach" || atTheDoor == "slots") && IntelEngine.ArcField(id, "pattern") == PATTERN_TALE)
            IntelEngine.ArcOfferDeferred(id)
            Return
        EndIf
        ; Nobody comes, so nothing was offered: the plan is dropped and nobody remembers it.
        IntelEngine.ArcDrop(id)
        Return
    EndIf
    TheMurder(id)
    TakeCaptive(id)
    TakeTheDead(id)
    If IntelEngine.ArcField(id, "asksaround") == 1
        AskAround(id, asker)
    EndIf
EndEvent

Function AskAround(Int id, Actor asker)
    {A local rumour can be overheard. When the asker stops someone, leave that request in town.
    A deliberate summons or a traveller from another hold still has a reason to seek the player.}
    IntelEngine_StoryEngine engine = Core().StoryEngine
    If engine == None || IntelEngine.ArcField(id, "camefar") == 1 || engine.OrderedFromDashboard(asker)
        Return
    EndIf
    Int offerDispatchId = engine.DispatchGeneration
    Actor player = Game.GetPlayer()
    Float until = Utility.GetCurrentRealTime() + 240.0
    While Utility.GetCurrentRealTime() < until
        Utility.Wait(0.5)
        If !engine.StillOwns(asker, offerDispatchId, "seek_player") || IntelEngine.ArcField(id, "phase") != PHASE_PLANNED || asker.IsDead() || asker.IsInCombat() \
            || StorageUtil.GetIntValue(asker, "Intel_ArcOffer", 0) != id
            Return
        EndIf
        If asker.Is3DLoaded() && player.Is3DLoaded() && asker.GetParentCell() != None \
            && (asker.GetParentCell() == player.GetParentCell() || (!asker.IsInInterior() && !player.IsInInterior()))
            Float d = asker.GetDistance(player)
            If d < 450.0
                Return   ; they are there: no detour now
            EndIf
            If d < 2400.0
                Actor other = IntelEngine.ArcBystander(id, asker)
                If other != None
                    ; Only retarget our own current dispatch. The polling stack can outlive the order.
                    Keyword road = Core().IntelEngine_TravelTarget
                    If !engine.StillOwns(asker, offerDispatchId, "seek_player") || asker.GetLinkedRef(road) != player
                        Return
                    EndIf
                    PO3_SKSEFunctions.SetLinkedRef(asker, other, road)
                    asker.EvaluatePackage()
                    Int steps = 0
                    While steps < 24 && asker.GetDistance(other) > 230.0 && !asker.IsInCombat() && other.Is3DLoaded() && !other.IsDead()
                        Utility.Wait(0.5)
                        If !engine.StillOwns(asker, offerDispatchId, "seek_player") || asker.GetLinkedRef(road) != other
                            Return
                        EndIf
                        steps += 1
                    EndWhile
                    If !engine.StillOwns(asker, offerDispatchId, "seek_player") || StorageUtil.GetIntValue(asker, "Intel_ArcOffer", 0) != id || asker.GetLinkedRef(road) != other
                        Return
                    EndIf
                    ; Release this approach BEFORE speech. Do not set the target back to the player.
                    engine.DeferStory(asker, offerDispatchId, "seek_player")
                    If asker.Is3DLoaded() && other.Is3DLoaded() && !asker.IsDead() && !other.IsDead() && !asker.IsInCombat() && !other.IsInCombat() \
                        && (asker.GetParentCell() == other.GetParentCell() || (!asker.IsInInterior() && !other.IsInInterior())) && asker.GetDistance(other) <= 320.0
                        asker.SetLookAt(other)
                        Core().SendTaskNarration(asker, "stops " + other.GetDisplayName() \
                            + " in passing to ask, briefly and in their own words, whether they know of anyone who would take this on: \"" \
                            + IntelEngine.ArcText(id, "askaround") + "\" A short question to someone in the street, not the whole tale", other)
                        Core().DebugMsg("Arcs: #" + id + " " + asker.GetDisplayName() + " asks " + other.GetDisplayName() + " in passing, leaving the request open")
                        Utility.Wait(2.0)
                        Quests().WaitForTheirSay(asker, 20.0)
                        Utility.Wait(1.5)
                        Quests().WaitForTheirSay(other, 12.0)
                        If engine.DispatchGeneration == offerDispatchId && StorageUtil.GetIntValue(asker, "Intel_ArcOffer", 0) == 0
                            asker.ClearLookAt()
                        EndIf
                    EndIf
                    Return
                EndIf
            EndIf
        EndIf
    EndWhile
EndFunction

Int Function SpokenAnswer(Int id, Actor asker, Float beganAt)
    {The asker has made their request (begun at this real second). When the player has said something since it began,
    or says something in the next few seconds (typed or spoken; while SkyrimNet's text box is open the game stands
    still, so the time to write it does not count), the asker's reply to it is waited for and the talk is read for a
    decision (IntelEngine.ArcReadOffer). 1 yes, 2 no, 3 later, 0 nothing said or nothing decided. Then the window asks, as
    it always did.}
    Float waited = 0.0
    Bool said = false
    While waited < 6.5 && !said
        Float since = IntelEngine.GetSecondsSincePlayerSpoke()
        ; A line of the player's younger than the request: said while they were asking, or after.
        said = since >= 0.0 && since < (Utility.GetCurrentRealTime() - beganAt) - 0.25
        If !said
            Utility.Wait(0.5)
            waited += 0.5
        EndIf
        If IntelEngine.ArcField(id, "phase") != PHASE_PLANNED || asker.IsDead() || asker.IsInCombat()
            Return 0
        EndIf
    EndWhile
    If !said
        Return 0
    EndIf
    ; A plain yes or no is the player's own to give, and it is read at once. The reading used to wait for what the
    ; asker says to it first, and an asker whom a companion keeps talking never comes to an end: a player said "yes,
    ; I'll help you" six times and was read two minutes later (whyregister, 2026-12-13). Nothing decided in it (a
    ; question, a maybe): the asker's reply is waited for as before, and the talk is read once more with it.
    Float playerAt = Utility.GetCurrentRealTime() - IntelEngine.GetSecondsSincePlayerSpoke()
    Int answer = ReadTheOffer(id, 8.0)
    If answer != 1 && answer != 2 && answer != 3
        ; (Their reply to the player's line, which may be said already by now: looked for from that line on.)
        Quests().WaitForTheirSayFrom(asker, playerAt, 20.0)
        answer = ReadTheOffer(id, 26.0)
    EndIf
    Core().DebugMsg("Arcs: #" + id + " the player answered " + asker.GetDisplayName() + " in talk: " + answer + " (1 yes, 2 no, 3 later, 0 the window asks)")
    Return answer
EndFunction

Int Function ReadTheOffer(Int id, Float most)
    {Has the talk with the asker read for the player's yes or no (IntelEngine.ArcReadOffer) and waits this long at the
    most for what came of it: 1 yes, 2 no, 3 later, 0 nothing decided, or nothing back in time (a reading still under way is
    not asked for twice: the next one takes its answer).}
    IntelEngine.ArcReadOffer(id)
    Int answer = -1
    Float waited = 0.0
    While answer < 0 && waited < most
        Utility.Wait(0.5)
        waited += 0.5
        answer = IntelEngine.ArcOfferSpoken(id)
    EndWhile
    If answer < 0
        answer = 0
    EndIf
    Return answer
EndFunction

Bool Function OwnAnswerWasTheRequest(Int id, Actor asker, Float playerAt)
    {The player came to the asker and spoke (at playerAt, real seconds), and SkyrimNet has them answer from their own
    prompt, which holds their request. Once that answer is over (it comes in several lines), the talk is read for
    whether the request was in it (IntelEngine_Speech.ArcReadAsked: the reader of talks, their own lines decide).
    True: it was, and nothing is asked of them a second time. False: it was not (they were asked for a mead, or only
    wanted a word in private), or nothing came back: the story's opening is asked for.
    Their answer has to have BEGUN first. SkyrimNet writes it for some seconds before a word of it is on its way (3.6
    seconds after the player's line, measured 2026-12-12), and this can be reached sooner: the offer goes out on the
    strength of a line they said before the player spoke. Read then, the talk holds no answer, the opening would be
    asked for, and their answer would come on top of it: the same two lines. So it is given ten seconds from the
    player's line to begin, and then all the time it takes.}
    Float forAnswer = 0.0
    While forAnswer < 60.0 && (Utility.GetCurrentRealTime() - playerAt < 10.0 || Quests().Speaking(asker))
        Utility.Wait(0.5)
        forAnswer += 0.5
    EndWhile
    Quests().WaitForSilence(asker, 45.0)
    If IntelEngine.ArcField(id, "phase") != PHASE_PLANNED || asker.IsDead()
        Return false
    EndIf
    ; They said nothing after the player's line (the player was speaking to somebody else, and the offer went out on
    ; the strength of an earlier line of theirs): there is no answer to read, and the reader is not asked. A yes read
    ; out of nothing would bring the offer's window with nobody having voiced the request.
    Float theirs = IntelEngine.GetSecondsSinceNPCSpoke(asker)
    If theirs < 0.0 || theirs >= Utility.GetCurrentRealTime() - playerAt
        Return false
    EndIf
    IntelEngine_Speech.ArcReadAsked(id)
    Int asked = -1
    Float waited = 0.0
    While asked < 0 && waited < 26.0
        Utility.Wait(0.5)
        waited += 0.5
        asked = IntelEngine_Speech.ArcAskedSpoken(id)
    EndWhile
    Return asked >= 1   ; (2: and the player has answered them already, OnAskerArrived)
EndFunction

Function LateAnswer(Int id, Actor asker)
    {D2a (the user, 2026-12-09: "guardrails should be present to prevent these edge cases"): an offer the window got no
    answer to is listened for three minutes longer. A yes or a no the player says to the one who asked while they are
    still near (walking back, or caught up with) is read from the talk as at once (IntelEngine.ArcReadOffer) and taken:
    "I accept" said a minute late no longer waits for the next time they ask. Nothing heard: the offer stays deferred.}
    Actor player = Game.GetPlayer()
    Float lastRead = Utility.GetCurrentRealTime()
    Float waited = 0.0
    While waited < 180.0
        Utility.Wait(1.0)
        waited += 1.0
        If IntelEngine.ArcField(id, "phase") != PHASE_PLANNED || asker == None || asker.IsDead() || asker.IsInCombat()
            Return
        EndIf
        Float since = IntelEngine.GetSecondsSincePlayerSpoke()
        Bool newLine = since >= 0.0 && since < Utility.GetCurrentRealTime() - lastRead
        If newLine && asker.Is3DLoaded() && asker.GetDistance(player) <= 1500.0
            lastRead = Utility.GetCurrentRealTime()
            ; What the asker says to it belongs to the talk that is read.
            Utility.Wait(1.5)
            Quests().WaitForTheirSay(asker, 20.0)
            IntelEngine.ArcReadOffer(id)
            Int answer = -1
            Float reading = 0.0
            While answer < 0 && reading < 26.0
                Utility.Wait(0.5)
                reading += 0.5
                answer = IntelEngine.ArcOfferSpoken(id)
            EndWhile
            If IntelEngine.ArcField(id, "phase") != PHASE_PLANNED
                Return
            EndIf
            If answer == 1
                Core().DebugMsg("Arcs: #" + id + " a yes was said to " + asker.GetDisplayName() + " after the window: taken on")
                If IntelEngine.ArcAccept(id)
                    Open(id)
                ElseIf IntelEngine.ArcField(id, "phase") == PHASE_PLANNED
                    Core().NotifyPlayer("You have two active stories. This offer will still be here later.")
                EndIf
                Return
            ElseIf answer == 2
                Core().DebugMsg("Arcs: #" + id + " a no was said to " + asker.GetDisplayName() + " after the window: turned down")
                IntelEngine.ArcDecline(id)
                Return
            ElseIf answer == 3
                ; The timed-out offer already rests. Stop listening for a different answer.
                Return
            EndIf
            lastRead = Utility.GetCurrentRealTime()
        EndIf
    EndWhile
EndFunction

Event OnAskerArrived(Form askerForm, Int id)
    {The asker reached the player and was told to speak (StoryEngine, seek_player arrival). Once their say is over, the
    player chooses in the popup.}
    Actor asker = askerForm as Actor
    Actor player = Game.GetPlayer()
    If asker == None || id <= 0 || IntelEngine.ArcField(id, "phase") != PHASE_PLANNED
        Return
    EndIf
    If CalledOff(id)
        If Core().StoryEngine != None
            Core().StoryEngine.VisitOver(asker)
        EndIf
        Return
    EndIf
    Float beganAt = Utility.GetCurrentRealTime()
    Bool heard = false     ; the request was voiced (Quests.HeardSince): what nobody heard asked is not remembered as turned down
    ; Let them have their say first: the popup never cuts a line off. (Asked for on their way, it may be half said,
    ; and the player may have answered it already.)
    Float ahead = Quests().WordAheadOf(asker)
    If ahead >= 0.0
        beganAt = ahead
        Quests().WaitForTheirSayFrom(asker, ahead, 30.0)
    ElseIf IntelEngine.ArcField(id, "sought") == 1
        ; The player came to them and spoke, and they are answering from their own prompt, which holds the request.
        ; No line was asked of them (StoryEngine.SoughtOffer). When their answer was the request, that was the
        ; story's line, and whatever the player says after the line that began it is their answer to it. When it
        ; was not, the story's opening is asked for now, as on any visit.
        Float sincePlayer = IntelEngine.GetSecondsSincePlayerSpoke()
        Float playerAt = beganAt   ; real seconds: when the player said the line they are answering
        If sincePlayer >= 0.0
            playerAt = beganAt - sincePlayer
        EndIf
        If OwnAnswerWasTheRequest(id, asker, playerAt)
            beganAt = playerAt + 0.3
            If IntelEngine_Speech.ArcAskedSpoken(id) == 2
                beganAt = playerAt - 0.5   ; (the player's last line came after one of theirs: it may be the yes, and is read)
            EndIf
            heard = true
            Core().DebugMsg("Arcs: #" + id + " " + asker.GetDisplayName() + " made the request in their own answer: nothing is asked a second time")
        ElseIf IntelEngine.ArcField(id, "phase") == PHASE_PLANNED && !asker.IsDead() && Core().StoryEngine != None
            ; (With what goes before it for somebody who has history with the player and was long apart, as at any
            ; arrival: StoryEngine.ArrivalWords. Nothing, for whoever just spoke to the player or was never apart.)
            String opening = IntelEngine.ArcText(id, "narration")
            String meeting = IntelEngine_Speech.ArrivalMeeting(asker)
            If meeting != ""
                opening = meeting + " " + opening
            EndIf
            Core().StoryEngine.AskLine(asker, opening, IntelEngine.ArcField(id, "heart") == 1)
            beganAt = Utility.GetCurrentRealTime()
            Utility.Wait(2.0)
            Quests().WaitForTheirSay(asker, 30.0)
        EndIf
    Else
        Utility.Wait(2.0)
        Quests().WaitForTheirSay(asker, 30.0)
    EndIf
    If IntelEngine.ArcField(id, "phase") != PHASE_PLANNED || asker.IsDead()
        Return
    EndIf
    If asker.IsInCombat() || !asker.Is3DLoaded() || asker.GetDistance(player) > 1000.0
        IntelEngine.ArcOfferDeferred(id)
        Core().StoryEngine.VisitOver(asker)
        Return
    EndIf
    If !CaptiveGone(id)
        ; The one said to be held stands where the player can see them: nothing is offered, and nobody remembers it.
        IntelEngine.ArcDrop(id)
        Core().DebugMsg("Arcs: #" + id + " the one to be held is still in sight; the story is called off")
        If Core().StoryEngine != None
            Core().StoryEngine.VisitOver(asker)
        EndIf
        Return
    EndIf
    If !TheDeadGone(id)
        ; The one said to be found dead stands alive where the player can see them: nothing is offered.
        IntelEngine.ArcDrop(id)
        Core().DebugMsg("Arcs: #" + id + " the one to be found dead is still alive in sight; the story is called off")
        If Core().StoryEngine != None
            Core().StoryEngine.VisitOver(asker)
        EndIf
        Return
    EndIf
    If IntelEngine.ArcField(id, "pattern") == PATTERN_MURDER
        Actor victim = IntelEngine.ArcForm(id, "victim") as Actor
        TheMurder(id)
        If victim == None || !victim.IsDead()
            ; The victim is alive where the player can see them: there is no murder to tell of. Nothing is offered.
            IntelEngine.ArcDrop(id)
            Core().DebugMsg("Arcs: #" + id + " the victim is still alive in sight; the murder is called off")
            Return
        EndIf
    EndIf
    ; The asker has spoken of it to the player, near them: whoever of the story was found dead is dead from now on,
    ; whatever becomes of the story (WatchTheDead).
    TheDeadAreTold(id)
    ; The player may answer in their own words: a yes or a no said to the one who asked is taken as said, and the
    ; window comes only when nothing was said or nothing was decided.
    Int spoken = SpokenAnswer(id, asker, beganAt)
    If IntelEngine.ArcField(id, "phase") != PHASE_PLANNED || asker.IsDead()
        Return
    EndIf
    Quests().WaitForSilence(asker, 15.0)
    ; Somebody else has the word this moment (a companion chiming in, a passer-by's remark): it is waited out before
    ; the window, twenty seconds at the most. One line of anybody's at this instant used to put the whole offer off
    ; ("could not make the offer this time"), with the player standing there saying yes (whyregister, 2026-12-13).
    ; Only a talk that goes on does that now.
    Float floorWait = 0.0
    While spoken == 0 && floorWait < 20.0 && IntelEngine.ArcTalkWithAnother(asker) && IntelEngine.ArcField(id, "phase") == PHASE_PLANNED
        Utility.Wait(1.0)
        floorWait += 1.0
    EndWhile
    If asker.IsInCombat() || !asker.Is3DLoaded() || asker.GetDistance(player) > 1000.0 || (spoken == 0 && IntelEngine.ArcTalkWithAnother(asker))
        IntelEngine.ArcOfferDeferred(id)
        Core().StoryEngine.VisitOver(asker)
        Return
    EndIf
    heard = heard || Quests().HeardSince(asker, beganAt)
    String choice = QuestOfferReply(id, asker, spoken)
    If IntelEngine.ArcField(id, "phase") != PHASE_PLANNED
        Return
    EndIf
    heard = heard || Quests().HeardSince(asker, beganAt)
    Bool stays = false
    If choice != "I'll do it" && choice != "No, thanks"
        ; Both silence and a request to wait leave the offer open. Listen for a late answer only after silence.
        If choice == "Ask me later"
            IntelEngine_Speech.ArcAskLater(id)
        Else
            IntelEngine_Speech.ArcOfferUnanswered(id)
        EndIf
        If choice == "Ask me later" && spoken == 0 && heard
            Core().SendTaskNarration(asker, "was asked by " + player.GetDisplayName() + " to bring this up another time", player)
        EndIf
        Core().StoryEngine.VisitOver(asker)
        If choice != "Ask me later"
            LateAnswer(id, asker)
        EndIf
        Return
    EndIf
    If choice == "I'll do it"
        If !IntelEngine.ArcAccept(id)
            ; Two stories are open (the only reason left once the offer still stands): said, and the offer waits.
            If IntelEngine.ArcField(id, "phase") == PHASE_PLANNED
                Core().NotifyPlayer("You have two active stories. This offer will still be here later.")
                IntelEngine_Speech.ArcOfferUnanswered(id)
            EndIf
            Core().StoryEngine.VisitOver(asker)
            Return
        EndIf
        If spoken == 0
            Core().SendTaskNarration(asker, "was told that " + player.GetDisplayName() + " will do it", player)
        EndIf
        Open(id)
        ; The first thing to do is with the asker themselves: they stay for it.
        stays = (IntelEngine.ArcForm(id, "who") as Actor) == asker
    ElseIf spoken == 0 && !heard
        ; The window was told no, and nobody had heard the request: it is over, and it was never made.
        IntelEngine.ArcDrop(id)
        Core().DebugMsg("Arcs: #" + id + " turned down before " + asker.GetDisplayName() + " came to say it: called off, nothing to remember")
    Else
        IntelEngine.ArcDecline(id)
        If spoken == 0
            Core().SendTaskNarration(asker, "heard " + player.GetDisplayName() + " decline the request", player)
        EndIf
    EndIf
    ; The answer is given: once they have said their word to it, they take their leave and walk back where they came
    ; from, instead of standing beside the player for the rest of the visit.
    If !stays && Core().StoryEngine != None
        Utility.Wait(2.0)
        Quests().WaitForTheirSay(asker, 25.0)
        Core().StoryEngine.VisitOver(asker)
    EndIf
EndEvent

String Function QuestOfferReply(Int id, Actor asker, Int spoken)
    If spoken == 1
        Return "I'll do it"
    ElseIf spoken == 2
        Return "No, thanks"
    ElseIf spoken == 3
        Return "Ask me later"
    EndIf
    Return Core().ShowChoice(asker.GetDisplayName(), "Quest offer", IntelEngine.ArcText(id, "prompt"), "I'll do it", "Ask me later", "No, thanks", 0.0, asker)
EndFunction

; ----------------------------------------------------------------------------------------------- the journal

Function Open(Int id)
    {Taken on: the journal quest of its slot starts with its title (set by the DLL), its first log entry and the first
    objective.}
    Int slot = IntelEngine.ArcField(id, "slot")
    Quest jq = JournalQuest(slot)
    If jq == None
        Core().DebugMsg("Arcs: no journal quest for slot " + slot)
        Return
    EndIf
    If jq.IsRunning()
        jq.Stop()
    EndIf
    jq.Reset()
    DropNameHolders(slot)
    If !jq.Start()
        Core().DebugMsg("Arcs: journal quest " + slot + " did not start")
    EndIf
    IntelEngine.ArcApplyTitles()
    ; Role r is in alias r - 1 (asker, culprit, witness, rival, victim, suspects; a tale's people in the order it cast them).
    Int r = 1
    While r <= ROLES
        Force(jq, r - 1, IntelEngine.ArcForm(id, "role" + r) as ObjectReference)
        r += 1
    EndWhile
    Location place = IntelEngine.ArcForm(id, "place") as Location
    LocationAlias placeAlias = jq.GetAlias(ALIAS_PLACE) as LocationAlias
    If placeAlias != None && place != None
        placeAlias.ForceLocationTo(place)
    EndIf
    Int p = 0
    While p < 2
        Form item = IntelEngine.ArcForm(id, "prop" + p)
        If item != None
            ObjectReference holder = Game.GetPlayer().PlaceAtMe(item, 1, false, true)
            If holder != None
                holder.SetPosition(holder.GetPositionX(), holder.GetPositionY(), holder.GetPositionZ() - 10000.0)
                holder.SetDisplayName(IntelEngine.ArcText(id, "prop" + p), true)
                NameHolders[slot * 2 + p] = holder
                Force(jq, ALIAS_ITEM0 + p, holder)
            EndIf
        EndIf
        p += 1
    EndWhile
    ; What someone carries from the start (the victim's gem in the killer's pocket, a tale's pocket): found by picking
    ; it, or on their body.
    p = 0
    While p < 3
        Actor carrier = IntelEngine.ArcForm(id, "pocket" + p) as Actor
        Form carried = IntelEngine.ArcForm(id, "prop" + p)
        If carrier != None && carried != None
            ObjectReference stamped = Game.GetPlayer().PlaceAtMe(carried, 1, false, true)
            If stamped != None
                stamped.SetDisplayName(IntelEngine.ArcText(id, "prop" + p), true)
                carrier.AddItem(stamped, 1, true)
                IntelEngine.ArcPlanted(id, p, carrier)
            EndIf
        EndIf
        p += 1
    EndWhile
    If IntelEngine.ArcField(id, "tale") == 1
        MakeTaleHolders(slot, jq)
        PlaceBosses(id)   ; after the holders: the places' masters are made last
        PlaceCaptive(id)  ; only when the heart of their place is in the game already (the player stands in it)
    EndIf
    jq.SetStage(IntelEngine.ArcField(id, "openstage"))
    ShowStep(id, jq)
    jq.SetActive(true)
    If IntelEngine.ArcField(id, "pattern") == PATTERN_FEUD
        QuarrelHere(id)
    EndIf
EndFunction

Function MakeTaleHolders(Int slot, Quest jq)
    {A tale's log shows the story so far and its ending as the names of two items of this slot (the DLL writes them):
    hidden, disabled references of them fill the Tale and Close aliases.}
    Int k = 0
    While k < 2
        If TaleHolders[slot * 2 + k] != None
            DeleteHolder(TaleHolders[slot * 2 + k])
            TaleHolders[slot * 2 + k] = None
        EndIf
        Form base = None
        If k == 0
            base = Game.GetFormFromFile(HOLDER_TEXT + slot, "IntelEngine.esp")
        Else
            base = Game.GetFormFromFile(HOLDER_CLOSE + slot, "IntelEngine.esp")
        EndIf
        If base != None
            ObjectReference holder = Game.GetPlayer().PlaceAtMe(base, 1, true, true)
            If holder != None
                holder.SetPosition(holder.GetPositionX(), holder.GetPositionY(), holder.GetPositionZ() - 10000.0)
                TaleHolders[slot * 2 + k] = holder
                Force(jq, ALIAS_TALE + k, holder)
            EndIf
        EndIf
        k += 1
    EndWhile
    IntelEngine.ArcSetHolders(slot, TaleHolders[slot * 2], TaleHolders[slot * 2 + 1])
EndFunction

Int BossTries = 0

Function PlaceBosses(Int id)
    {A tale's places out in the world: the master each one's story needs, of the place's own kind, at its heart. Placed
    while nobody is there (the place need not be loaded); named as the story names them.}
    Int s = 0
    While s < 2
        Form base = IntelEngine.ArcForm(id, "bossbase" + s)
        ObjectReference anchor = IntelEngine.ArcForm(id, "siteanchor" + s) as ObjectReference
        If base != None && anchor != None
            ; Where the heart only came into the game with the player already in the same hall, the master is not
            ; put down in plain view as long as that can be helped (a few looks; then it has to be).
            Actor player = Game.GetPlayer()
            If anchor.GetParentCell() == player.GetParentCell() && player.GetDistance(anchor) < 1500.0 && player.HasLOS(anchor) && BossTries < 8
                BossTries += 1
            Else
                BossTries = 0
                Actor boss = anchor.PlaceAtMe(base, 1, true, false) as Actor
                If boss != None
                    String name = IntelEngine.ArcText(id, "bossname" + s)
                    IntelEngine_Speech.CallThem(boss, name)
                EndIf
                IntelEngine.ArcBossPlaced(id, s, boss)
            EndIf
        EndIf
        s += 1
    EndWhile
EndFunction

Function PlaceGang(Int id)
    {A place the player emptied before: two of its kind come back with the story's master, near its heart, once it is
    loaded.}
    Int s = IntelEngine.ArcField(id, "gangsite")
    ObjectReference anchor = IntelEngine.ArcForm(id, "siteanchor" + s) as ObjectReference
    Int k = 0
    While k < 2 && anchor != None
        Form base = IntelEngine.ArcForm(id, "gangbase" + k)
        If base != None
            ObjectReference one = anchor.PlaceAtMe(base, 1, false, false)
            If one != None
                Float dx = 220.0
                If k == 1
                    dx = -220.0
                EndIf
                one.MoveTo(anchor, dx, 160.0, 0.0)
            EndIf
        EndIf
        k += 1
    EndWhile
    IntelEngine.ArcGangPlaced(id)
EndFunction

; ----------------------------------------------------------------------------------------------- an ambush
; Hired men sent by someone of a tale: they wait on the player's way ahead, out of sight, step out when the player
; comes near (their leader has a word first), and fight. The game's own Hired Thugs, leveled to the player. Only out in
; the wilds (the DLL's InTheWilds), so no guard or townsfolk joins in, and they strike first: no crime to defend oneself.

Function Ambush(Int id)
    Int what = IntelEngine.ArcField(id, "ambushdo")
    If what == AMBUSH_PLACE
        PlaceAmbush(id)
    ElseIf what == AMBUSH_STRIKE
        StepOut(id)
    ElseIf what == AMBUSH_FIGHT
        Fight(id)
    ElseIf what == AMBUSH_STANDDOWN
        StandDown(id)
    ElseIf what == AMBUSH_CALLOFF
        CallOff(id, true)
    ElseIf what == AMBUSH_CHASE
        Chase(id)
    EndIf
EndFunction

Function PlaceAmbush(Int id)
    {On a stretch of the road ahead on the player's way that the player cannot see and where nobody lives; they are
    made behind the player, where nobody is looking, and moved there unseen. No such stretch now: tried again a little
    later; after a couple of tries they come after the player from behind instead. Never left standing in the woods
    (the user, 2026-11-19: "the ambusher wasn't even in the road but somewhere in the woods near the river").}
    Actor player = Game.GetPlayer()
    IntelEngine_Core c = Core()
    IntelEngine_Quests q = Quests()
    Int count = IntelEngine.ArcField(id, "thugs")
    Cell here = player.GetParentCell()
    Bool behind = false
    Int placed = 0
    If c != None && q != None && count > 0 && here != None && !here.IsInterior() && !player.IsInCombat()
        Float tx = q.TrailDX()
        Float ty = q.TrailDY()
        If tx == 0.0 && ty == 0.0
            ; Standing still: the way they face (angle 0 is north, +y, turning clockwise).
            tx = Math.Sin(player.GetAngleZ())
            ty = Math.Cos(player.GetAngleZ())
        EndIf
        Float span = Math.Sqrt(tx * tx + ty * ty)
        Bool fromBehind = IntelEngine.ArcField(id, "ambushbehind") == 1
        Float[] ahead = IntelEngine.QuestRoadAhead(tx, ty)
        Float[] back
        If ahead.Length >= 3 || fromBehind
            ; The ground is read a moment apart (each read stays under half a millisecond of the game's frame).
            Utility.Wait(0.1)
            back = IntelEngine.QuestGroundAhead(0.0 - tx, 0.0 - ty)
            If back.Length < 3 && fromBehind
                ; 4.3: no level ground straight behind them. Where the place lies on a hillside it was so at every try, and nobody
                ; came at all (White River Watch, a test game of 2026-12-25): the map of the ground knows a spot on some side.
                Utility.Wait(0.1)
                back = Round(player, player)
            EndIf
        EndIf
        ; Nobody is made when there is nowhere to put them now.
        If (ahead.Length >= 3 || fromBehind) && back.Length >= 3
            ObjectReference mark = player.PlaceAtMe(Game.GetFormFromFile(0x0000003B, "Skyrim.esm"), 1, false, false)
            mark.MoveTo(player, back[0] - player.GetPositionX(), back[1] - player.GetPositionY(), back[2] - player.GetPositionZ() + 20.0)
            String why = IntelEngine.ArcText(id, "thugwhy")
            String name = IntelEngine.ArcText(id, "thugname")
            Actor leader = None
            Float sx = 0.0   ; where the leader waits (the others on the same ground, a step to the side: placed
            Float sy = 0.0   ; beside the leader, the nearest navmesh could be down a slope, 1800 units off)
            Float sz = 0.0
            Bool given = false   ; nowhere for them now: nobody stays
            Int k = 0
            While k < count && !given
                Form base = IntelEngine.ArcForm(id, "thugbase" + k)
                Actor t = None
                If base != None
                    t = mark.PlaceAtMe(base, 1, false, false) as Actor
                EndIf
                If t != None
                    Int waited = 0
                    While !t.Is3DLoaded() && waited < 30
                        Utility.Wait(0.1)
                        waited += 1
                    EndWhile
                    t.SetAlpha(0.0, false)
                    If leader == None
                        Bool hidden = false
                        Int i = 0
                        While !hidden && i + 2 < ahead.Length
                            hidden = q.PutUnseen(t, player, ahead[i] - player.GetPositionX(), ahead[i + 1] - player.GetPositionY(), ahead[i + 2] - player.GetPositionZ() + 20.0)
                            hidden = hidden && IntelEngine.ArcInWilds(t)
                            If hidden
                                sx = ahead[i]
                                sy = ahead[i + 1]
                                sz = ahead[i + 2]
                            EndIf
                            i += 3
                        EndWhile
                        i = 0
                        While !hidden && fromBehind && i + 2 < back.Length
                            ; Behind the player, out of view: they come after the player from there.
                            hidden = q.PutUnseen(t, player, back[i] - player.GetPositionX(), back[i + 1] - player.GetPositionY(), back[i + 2] - player.GetPositionZ() + 20.0)
                            If hidden
                                sx = back[i]
                                sy = back[i + 1]
                                sz = back[i + 2]
                                behind = true
                            EndIf
                            i += 3
                        EndWhile
                        If !hidden && fromBehind
                            ; The player looks that way, or it is open: from whatever side is out of their view.
                            Float[] aside = Round(t, player)
                            If aside.Length >= 3 && q.PutUnseen(t, player, aside[0] - player.GetPositionX(), aside[1] - player.GetPositionY(), aside[2] - player.GetPositionZ() + 20.0)
                                hidden = true
                                sx = aside[0]
                                sy = aside[1]
                                sz = aside[2]
                                behind = true
                            EndIf
                        EndIf
                        If hidden
                            leader = t
                            IntelEngine_Speech.CallThem(t, name)
                            Int slot = IntelEngine.ArcField(id, "slot")
                            If slot >= 0 && slot < SLOTS
                                AmbushLeaders[slot] = t
                            EndIf
                        Else
                            ; Nowhere to hide him, and the game holds his body by now (it was waited for above): he
                            ; is not switched off and deleted where he stands, which is what crashed the game on a
                            ; big mod list. Not shown as he is (alpha 0), he steps out of the loaded ground the
                            ; game's own way and is taken away after that (Core.StepOut).
                            c.StepOut(t)
                            t = None
                            given = true
                        EndIf
                    Else
                        q.PutUnseen(t, player, sx - player.GetPositionX() + 140.0 * k - 210.0, sy - player.GetPositionY() - 100.0, sz - player.GetPositionZ() + 20.0)
                    EndIf
                    If t != None
                        t.SetAlpha(1.0, false)
                        StorageUtil.SetIntValue(t, "Intel_ArcThug", id)
                        If why != ""
                            c.InjectFact(t, why)
                        EndIf
                        IntelEngine.ArcThugPlaced(id, k, t)
                        placed += 1
                    EndIf
                EndIf
                k += 1
            EndWhile
            mark.Delete()
        EndIf
    EndIf
    IntelEngine.ArcAmbushDone(id, AMBUSH_PLACE)
    If placed > 0 && c != None
        If behind
            c.DebugMsg("Arcs: #" + id + " " + placed + " hired men come after the player from behind (no stretch of road ahead out of sight)")
            Chase(id)
        Else
            c.DebugMsg("Arcs: #" + id + " " + placed + " hired men wait on the road ahead on the player's way")
        EndIf
    EndIf
EndFunction

Float[] Function Round(Actor who, Actor player)
    {A spot of the ground out of the player's view, behind them if there is one and else on some other side, slopes included
    (IntelEngine_Speech.GroundBehind). Nothing when there is none.}
    Float[] spot
    Float[] off = IntelEngine_Speech.GroundBehind(who, player, 3200.0)
    If off.Length >= 3
        spot = new Float[3]
        spot[0] = player.GetPositionX() + off[0]
        spot[1] = player.GetPositionY() + off[1]
        spot[2] = player.GetPositionZ() + off[2]
    EndIf
    Return spot
EndFunction

Function ComeAt(Int id, Bool armed = false)
    {They come to the player at a jog, wherever the player is (the fight is where the player stands, never off in the
    woods where the body and what it carries would not be found).}
    IntelEngine_Core c = Core()
    Actor player = Game.GetPlayer()
    Int k = 0
    While k < 3 && c != None
        Actor t = IntelEngine.ArcForm(id, "thug" + k) as Actor
        If t != None && !t.IsDead() && !t.IsInCombat()
            PO3_SKSEFunctions.SetLinkedRef(t, player as ObjectReference, c.IntelEngine_TravelTarget)
            ActorUtil.AddPackageOverride(t, c.TravelPackage_Jog, c.PRIORITY_TRAVEL, 1)
            t.EvaluatePackage()
            If armed
                t.DrawWeapon()
            EndIf
        EndIf
        k += 1
    EndWhile
EndFunction

Function StopComing(Actor t)
    IntelEngine_Core c = Core()
    If t != None && c != None
        ActorUtil.RemovePackageOverride(t, c.TravelPackage_Jog)
        ActorUtil.RemovePackageOverride(t, c.TravelPackage_Walk)
        ActorUtil.RemovePackageOverride(t, c.SandboxNearPlayerPackage)
        PO3_SKSEFunctions.SetLinkedRef(t, None, c.IntelEngine_TravelTarget)
    EndIf
EndFunction

Function Chase(Int id)
    {They come after the player: from behind when no stretch of road ahead was out of sight, down the road when the
    player did not come their way, or back at the player when something drew them off.}
    ComeAt(id)
    IntelEngine.ArcAmbushDone(id, AMBUSH_CHASE)
    Core().DebugMsg("Arcs: #" + id + " the hired men come after the player")
EndFunction

Function StepOut(Int id)
    {The player is near: the leader has a word as they come up (SkyrimNet gives the line, from what the men know of
    their errand and what they would settle for). They stop a few steps short. Nothing else yet: the player may
    answer, and the DLL reads what comes of it (ArcBridge::Parley); it says when they fall on the player.}
    Actor player = Game.GetPlayer()
    IntelEngine_Core c = Core()
    IntelEngine_Quests q = Quests()
    Actor leader = IntelEngine.ArcForm(id, "thug0") as Actor
    If leader != None && !leader.IsDead() && c != None
        ; Alone or with others: said as it is (a lone man spoke of "my lads", 2026-11-19).
        String company = ", alone, weapon drawn"
        If MenStanding(id) > 1
            company = " with the others, weapon drawn"
        EndIf
        If IntelEngine.ArcField(id, "ambushchase") == 1
            c.SendTaskNarration(leader, "has come after " + player.GetDisplayName() + " and closes in" + company, player)
        Else
            c.SendTaskNarration(leader, "steps out onto the road ahead of " + player.GetDisplayName() + " and comes on" + company, player)
        EndIf
        ComeAt(id, true)
    EndIf
    IntelEngine.ArcAmbushDone(id, AMBUSH_STRIKE)
    ; They stop a few steps short of the player and stand there, facing them (walked on, they pressed up against the
    ; player's shoulder, 2026-11-19).
    Float waited = 0.0
    While waited < 12.0 && leader != None && !leader.IsDead() && !leader.IsInCombat() && leader.GetDistance(player) > 380.0
        Utility.Wait(0.25)
        waited += 0.25
    EndWhile
    Int k = 0
    While k < 3 && q != None && c != None
        Actor t = IntelEngine.ArcForm(id, "thug" + k) as Actor
        If t != None && !t.IsDead() && !t.IsInCombat()
            q.Linger(t, c)
            t.SetLookAt(player)
        EndIf
        k += 1
    EndWhile
EndFunction

Function Fight(Int id)
    {They fall on the player: after the leader's word when nothing came of it, at once when the player struck first,
    again whenever they lost the player. Cutthroats from now on (the game's bandits: no crime to fight them), who go
    for the player on sight: told to fight from a distance alone, a leader 2900 units off never took it up
    (2026-11-19).}
    Actor player = Game.GetPlayer()
    IntelEngine_Core c = Core()
    Actor leader = IntelEngine.ArcForm(id, "thug0") as Actor
    If IntelEngine.ArcField(id, "ambushshort") == 1 && leader != None && !leader.IsDead() && c != None
        c.SendTaskNarration(leader, "finds " + player.GetDisplayName() + "'s purse too light for what was offered, and has had enough of talk", player)
    EndIf
    GuardPlayer(id)
    Faction bandits = Game.GetFormFromFile(0x0001BCC0, "Skyrim.esm") as Faction
    Int k = 0
    While k < 3
        Actor t = IntelEngine.ArcForm(id, "thug" + k) as Actor
        If t != None && !t.IsDead()
            StopComing(t)
            t.ClearLookAt()
            If bandits != None
                t.AddToFaction(bandits)
            EndIf
            t.SetActorValue("Aggression", 2.0)
            t.StartCombat(player)
            t.EvaluatePackage()
            Utility.Wait(0.3)
        EndIf
        k += 1
    EndWhile
    IntelEngine.ArcAmbushDone(id, AMBUSH_FIGHT)
EndFunction

Function StandDown(Int id)
    {The men stand down and leave: the player is beaten (nothing is taken from them: what they carry they still have), or they were talked out of
    it. They walk back toward whoever sent them and are gone once nobody sees it (WatchLeavers).}
    Actor player = Game.GetPlayer()
    IntelEngine_Core c = Core()
    Int why = IntelEngine.ArcField(id, "ambushend")
    Actor leader = IntelEngine.ArcForm(id, "thug0") as Actor
    Actor sender = IntelEngine.ArcForm(id, "thugsender") as Actor
    Int k = 0
    While k < 3 && c != None
        Actor t = IntelEngine.ArcForm(id, "thug" + k) as Actor
        If t != None && !t.IsDead()
            WalkOff(t, sender, c)
        EndIf
        k += 1
    EndWhile
    player.StopCombatAlarm()
    If why == 1
        ; Beaten: the player comes round a few moments after they have gone (WatchGuard).
        StorageUtil.SetFloatValue(self, "Intel_ArcGuardDown", Utility.GetCurrentRealTime())
    EndIf
    If leader != None && !leader.IsDead() && leader.Is3DLoaded() && c != None
        Bool others = StorageUtil.FormListCount(self, "Intel_ArcLeavers") > 1
        If why == 1 && others
            c.SendTaskNarration(leader, "stands over " + player.GetDisplayName() + ", beaten to the ground, and leaves with the others", player)
        ElseIf why == 1
            c.SendTaskNarration(leader, "stands over " + player.GetDisplayName() + ", beaten to the ground, takes what was wanted and leaves", player)
        ElseIf others
            c.SendTaskNarration(leader, "calls the others off: it is settled with " + player.GetDisplayName() + ", and they leave", player)
        Else
            c.SendTaskNarration(leader, "puts the weapon away: it is settled with " + player.GetDisplayName() + ", and leaves", player)
        EndIf
    EndIf
    IntelEngine.ArcAmbushDone(id, AMBUSH_STANDDOWN)
    If c != None
        c.DebugMsg("Arcs: #" + id + " the hired men stand down and leave (" + why + ")")
    EndIf
EndFunction

Function WalkOff(Actor t, Actor sender, IntelEngine_Core c)
    {One of the men is done here: a cutthroat no more, weapon away, walking back toward whoever sent them, and on the
    list of those who are gone once nobody is there to see it (WatchLeavers). (StandDown's own lines, shared with a
    story that ends while its men are still in the game: CallOff.) Only one of the men a story made, who carries its
    mark (PlaceAmbush): whoever is on that list is deleted once out of the game.}
    If t == None || StorageUtil.GetIntValue(t, "Intel_ArcThug", 0) <= 0
        Return
    EndIf
    Faction bandits = Game.GetFormFromFile(0x0001BCC0, "Skyrim.esm") as Faction
    If bandits != None
        t.RemoveFromFaction(bandits)
    EndIf
    t.SetActorValue("Aggression", 0.0)
    t.StopCombat()
    t.ClearLookAt()
    StopComing(t)
    If sender != None
        PO3_SKSEFunctions.SetLinkedRef(t, sender as ObjectReference, c.IntelEngine_TravelTarget)
        ActorUtil.AddPackageOverride(t, c.TravelPackage_Walk, c.PRIORITY_TRAVEL, 1)
    EndIf
    t.EvaluatePackage()
    t.SheatheWeapon()
    StorageUtil.FormListAdd(self, "Intel_ArcLeavers", t, false)
EndFunction

Int Function MenStanding(Int id)
    Int n = 0
    Int k = 0
    While k < 3
        Actor t = IntelEngine.ArcForm(id, "thug" + k) as Actor
        If t != None && !t.IsDead()
            n += 1
        EndIf
        k += 1
    EndWhile
    Return n
EndFunction

Function WatchLeavers()
    {Men of an ambush who stood down: gone from the world once nobody can see it, which is once the game no longer
    holds their body (they walk back toward whoever sent them, out of the loaded ground, or the player leaves). They
    used to be switched off and deleted from 3,000 units when out of view, their bodies still in the game: that is
    what crashed the game on a big mod list (Core.RemoveUnloaded has the rule; it also takes their mark off).}
    Int i = StorageUtil.FormListCount(self, "Intel_ArcLeavers") - 1
    If i < 0
        Return
    EndIf
    IntelEngine_Core c = Core()
    While i >= 0
        Actor t = StorageUtil.FormListGet(self, "Intel_ArcLeavers", i) as Actor
        Bool gone = t == None || t.IsDead() || t.IsDisabled()
        If !gone && c != None && c.RemoveUnloaded(t)
            gone = true
        EndIf
        If gone
            StorageUtil.FormListRemoveAt(self, "Intel_ArcLeavers", i)
        EndIf
        i -= 1
    EndWhile
EndFunction

; While the men of an ambush are on the player, the player is beaten down instead of killed (the game's own way: an
; essential actor goes to their knees), so that losing is a turn of the story and not a reload. Only when the story
; has a way on for a beaten player, only when nothing else already keeps the player alive (another mod's own
; defeat), and never longer than the fight.

Function GuardPlayer(Int id)
    If IntelEngine.ArcField(id, "ambushlost") != 1
        Return
    EndIf
    ActorBase who = Game.GetPlayer().GetActorBase()
    If StorageUtil.GetIntValue(self, "Intel_ArcGuard", 0) > 0
        StorageUtil.SetIntValue(self, "Intel_ArcGuard", id)
    ElseIf !who.IsEssential()
        who.SetEssential(true)
        StorageUtil.SetIntValue(self, "Intel_ArcGuard", id)
        Core().DebugMsg("Arcs: #" + id + " the player cannot be killed while the hired men are on them")
    EndIf
EndFunction

Function WatchGuard()
    Int id = StorageUtil.GetIntValue(self, "Intel_ArcGuard", 0)
    If id <= 0
        Return
    EndIf
    Actor player = Game.GetPlayer()
    Bool fight = IntelEngine.ArcField(id, "phase") == PHASE_OPEN && IntelEngine.ArcField(id, "kind") == KIND_AMBUSH && IntelEngine.ArcField(id, "struck") == 1
    If !fight && player.IsBleedingOut()
        ; Beaten and left there: the player comes round once the men have had time to go (left alone, the health
        ; stayed below nothing and the player on their knees, 2026-11-19).
        Float down = StorageUtil.GetFloatValue(self, "Intel_ArcGuardDown", 0.0)
        Float now = Utility.GetCurrentRealTime()
        If down <= 0.0 || now < down || now - down >= 6.0
            Float health = player.GetActorValue("Health")
            If health < 25.0
                player.RestoreActorValue("Health", 25.0 - health)
            EndIf
        EndIf
    ElseIf !fight
        player.GetActorBase().SetEssential(false)
        StorageUtil.UnsetIntValue(self, "Intel_ArcGuard")
        StorageUtil.UnsetFloatValue(self, "Intel_ArcGuardDown")
        Core().DebugMsg("Arcs: #" + id + " the fight with the hired men is over: the player is mortal again")
    EndIf
EndFunction

Function CallOff(Int id, Bool answer)
    {The player got away, reached a town, or the story is over: the men still alive stop coming, and leave the world
    once nobody can see it (asked again until they have). Only somebody whose body the game no longer holds is taken
    away (Core.RemoveUnloaded; it used to be done from 3,000 units when out of view, to bodies still in the game).
    Whoever is still there when the story is over is not asked about again: he walks off like the men who stood
    down and goes with them (WalkOff, WatchLeavers); he used to be left in the world.
    Only a man who still carries this story's mark (PlaceAmbush): the story keeps him by his id, and the id of one taken
    away already is handed out again by the game, to somebody this must never delete (Core.RemoveUnloaded takes the
    mark off with him).}
    IntelEngine_Core c = Core()
    Actor sender = IntelEngine.ArcForm(id, "thugsender") as Actor
    Int k = 0
    While k < 3
        Actor t = IntelEngine.ArcForm(id, "thug" + k) as Actor
        If t != None && StorageUtil.GetIntValue(t, "Intel_ArcThug", 0) == id && !t.IsDead() && StorageUtil.FormListFind(self, "Intel_ArcLeavers", t) < 0
            If c == None || !c.RemoveUnloaded(t)
                If answer || c == None
                    StopComing(t)
                    t.EvaluatePackage()
                Else
                    WalkOff(t, sender, c)
                EndIf
            EndIf
        EndIf
        k += 1
    EndWhile
    If answer
        IntelEngine.ArcAmbushDone(id, AMBUSH_CALLOFF)
    Else
        ; The story is over: the leader's body is let go of (and what was on it, if nobody took it).
        Actor leader = IntelEngine.ArcForm(id, "thug0") as Actor
        Int i = 0
        While i < AmbushLeaders.Length
            If AmbushLeaders[i] != None && (AmbushLeaders[i] == leader || AmbushLeaders[i].IsDisabled())
                AmbushLeaders[i] = None
            EndIf
            i += 1
        EndWhile
    EndIf
EndFunction

Function DeleteHolder(ObjectReference holder)
    {A holder is a hidden, disabled item reference: a handle kept from another time that now names something else (the
    game gives a deleted reference's id to the next one it makes) is never deleted with it. A boss the story had just
    placed vanished that way (2026-11-19).}
    If holder != None && holder.IsDisabled() && (holder as Actor) == None
        holder.Delete()
    EndIf
EndFunction

Function QuarrelHere(Int id)
    {The rival is in the same room: no errand across it. The asker has it out with them there and then, in front of the
    player, the rival answers, and the player settles it on the spot (the user, 2026-11-18: "when Carlotta was in the
    same room, she could have settled things herself").}
    Actor player = Game.GetPlayer()
    Actor asker = IntelEngine.ArcForm(id, "asker") as Actor
    Actor rival = IntelEngine.ArcForm(id, "rival") as Actor
    If asker == None || rival == None || rival.IsDead() || !rival.Is3DLoaded()
        Return
    EndIf
    If rival.GetParentCell() != player.GetParentCell() || rival.GetDistance(player) > 1500.0 || asker.GetDistance(player) > 1500.0
        Return
    EndIf
    IntelEngine.ArcScene(id, 180.0)
    Quests().WaitForSilence(asker, 15.0)
    Core().SendTaskNarration(asker, "turns to " + rival.GetDisplayName() + ", who is right here, and has it out with them in front of " + player.GetDisplayName() + ": " + IntelEngine.ArcText(id, "grievance"), rival)
    Quests().WaitForTheirSay(asker, 30.0)
    Core().SendTaskNarration(rival, "answers " + asker.GetDisplayName() + " in front of " + player.GetDisplayName() + ", giving their own side of it", asker)
    Core().DebugMsg("Arcs: #" + id + " the quarrel plays out in the room")
    ; Once they have had it out, the player decides there and then (the watch has seen the rival's side by now).
    Quests().WaitForTheirSay(rival, 30.0)
    Utility.Wait(2.5)
    If IntelEngine.ArcField(id, "phase") == PHASE_OPEN && IntelEngine.ArcField(id, "node") == 1
        OfferChoice(id, JournalQuest(IntelEngine.ArcField(id, "slot")))
    EndIf
EndFunction

Function Force(Quest jq, Int aliasIndex, ObjectReference ref)
    ReferenceAlias a = jq.GetAlias(aliasIndex) as ReferenceAlias
    If a == None
        Return
    EndIf
    If ref != None
        a.ForceRefTo(ref)
    Else
        a.Clear()
    EndIf
EndFunction

Function DropNameHolders(Int slot)
    Int p = 0
    While p < 2
        If NameHolders.Length == SLOTS * 2 && NameHolders[slot * 2 + p] != None
            DeleteHolder(NameHolders[slot * 2 + p])
            NameHolders[slot * 2 + p] = None
        EndIf
        p += 1
    EndWhile
EndFunction

Function MoveMarker(Int id, Quest jq)
    {The journal's marker goes where the step's marker is now, without a word on the screen: the compass follows the
    alias by itself.}
    If jq == None || IntelEngine.ArcField(id, "objective") < 0
        Return
    EndIf
    ObjectReference now = IntelEngine.ArcForm(id, "marker") as ObjectReference
    ReferenceAlias a = jq.GetAlias(ALIAS_MARKER) as ReferenceAlias
    If a != None && a.GetReference() != now
        Force(jq, ALIAS_MARKER, now)
    EndIf
EndFunction

Function ShowStep(Int id, Quest jq)
    {The objective of the node the player is on, its marker on what the node is about. A node come back to (proof
    still wanted) shows its objective again.}
    Int objective = IntelEngine.ArcField(id, "objective")
    If objective < 0 || jq == None
        Return
    EndIf
    Force(jq, ALIAS_MARKER, IntelEngine.ArcForm(id, "marker") as ObjectReference)
    If jq.IsObjectiveCompleted(objective)
        jq.SetObjectiveCompleted(objective, false)
    EndIf
    jq.SetObjectiveDisplayed(objective, true, true)
    If IntelEngine.ArcField(id, "kind") == KIND_BRAWL && StorageUtil.GetFloatValue(self, "Intel_ArcFightFrom" + id, -1.0) < 0.0
        ; From now on a brawl with them counts, whoever started it (this popup, or their own challenge in talk).
        StorageUtil.SetFloatValue(self, "Intel_ArcFightFrom" + id, Utility.GetCurrentGameTime())
    EndIf
EndFunction

; ----------------------------------------------------------------------------------------------- fights

Bool Function StillAsked(Int id, Int node)
    {The step the player is asked about still stands. Not when the story has moved on or ended meanwhile, nor when the
    player has asked on the dashboard for it to end quietly while the window was up (W3): nothing is answered, handed
    over or said to anybody any more, and the next look ends it.}
    Return IntelEngine.ArcField(id, "node") == node && IntelEngine.ArcField(id, "phase") == PHASE_OPEN && IntelEngine.ArcField(id, "endsquietly") != 1
EndFunction

Function OfferFight(Int id)
    {One arc popup at a time: a second one waited behind the first and asked again what was already decided
    (2026-11-18). An answer to a step the story has left meanwhile is not taken.}
    If Asking
        Return
    EndIf
    Asking = true
    Int node = IntelEngine.ArcField(id, "node")
    OfferFightNow(id, node)
    Asking = false
EndFunction

Function OfferFightNow(Int id, Int node)
    {The native ticket is tied to this exact step and expires on a reload or a new choice.
    The other person's challenge is never the player's agreement.}
    Int ticket = IntelEngine.ArcField(id, "fightticket")
    Actor rival = IntelEngine.ArcForm(id, "who") as Actor
    Actor player = Game.GetPlayer()
    If ticket <= 0 || rival == None
        Return
    EndIf
    Quests().WaitForSilence(rival, 15.0)
    If !StillAsked(id, node) || ticket != IntelEngine.ArcField(id, "fightticket")
        Return
    EndIf
    If rival.IsDead() || !rival.Is3DLoaded() || rival.GetParentCell() != player.GetParentCell() || rival.GetDistance(player) >= 1500.0 || Fighting(rival) || Fighting(player)
        IntelEngine.ArcAnswer(id, -ticket - 1)
        Return
    EndIf
    Bool alreadyThere = IntelEngine.ArcField(id, "kind") == KIND_BRAWL
    String fightAnswer = Core().ShowChoice(rival.GetDisplayName(), "Story", IntelEngine.ArcText(id, "fight"), "Put up your fists", "Decline fight", "Not now", 0.0, rival)
    If !StillAsked(id, node) || ticket != IntelEngine.ArcField(id, "fightticket") || IntelEngine.ArcForm(id, "who") != rival
        Return
    EndIf
    If fightAnswer == "Decline fight"
        If IntelEngine.ArcAnswer(id, -ticket - 2) && alreadyThere
            WatchOne(id) ; remove the obsolete fight marker when there is a discussion to return to
        EndIf
    ElseIf fightAnswer != "Put up your fists" || rival.IsDead() || !rival.Is3DLoaded() || rival.GetParentCell() != player.GetParentCell() || rival.GetDistance(player) >= 1500.0 || Fighting(rival) || Fighting(player)
        ; No choice, moved away or already in a fight. Never start a second one.
        IntelEngine.ArcAnswer(id, -ticket - 1)
    ElseIf IntelEngine.ArcAnswer(id, -ticket)
        If alreadyThere
            BeginFight(id, rival)
        Else
            WatchOne(id) ; advance the accepted talk first. Only Settle may then begin the actual brawl.
        EndIf
    EndIf
EndFunction

Bool Function Fighting(Actor who)
    {In a fight already: the game's brawl, one of SeverActions (its mirror on the fighter), or real combat.}
    Quest brawl = Game.GetFormFromFile(BRAWL_QUEST, "Skyrim.esm") as Quest
    Return (brawl != None && brawl.IsRunning()) || who.IsInCombat() || StorageUtil.GetFormValue(who, "SeverBrawl_Opponent") != None
EndFunction

Function BeginFight(Int id, Actor rival)
    {The player against the rival, fists only, in the game's own brawl: its quest makes the player essential for the
    fight, so losing means going down on one knee, never dying. A SeverActions brawl let a losing player be beaten to
    death (2026-11-18), and calling it needed that mod. Never a second fight on top of one already running (a brawl
    the rival's own model started in talk still counts: WatchBrawl reads it).}
    Actor player = Game.GetPlayer()
    If rival == None || rival.IsDead() || Fighting(rival) || Fighting(player)
        Return
    EndIf
    Keyword fight = Game.GetFormFromFile(BRAWL_EVENT, "Skyrim.esm") as Keyword
    If fight == None
        Return
    EndIf
    Core().SendTaskNarration(rival, "squares up to " + player.GetDisplayName() + " to settle the quarrel with fists, here and now", player)
    fight.SendStoryEvent(None, rival, None, 0, 0)
    Core().DebugMsg("Arcs: #" + id + " brawl with " + rival.GetDisplayName() + " started")
EndFunction

Function WatchBrawl(Int id)
    {Whether the feud's fight is over and who won: the game's brawl quest with them as the opponent, or a brawl of
    SeverActions (its result is left on both fighters), begun since this fight became the step.}
    Actor rival = IntelEngine.ArcForm(id, "who") as Actor
    Actor player = Game.GetPlayer()
    Float from = StorageUtil.GetFloatValue(self, "Intel_ArcFightFrom" + id, -1.0)
    If rival == None || from < 0.0
        Return
    EndIf
    Int result = 0
    Quest brawl = Game.GetFormFromFile(BRAWL_QUEST, "Skyrim.esm") as Quest
    If brawl != None && brawl.IsRunning()
        ReferenceAlias opponent = brawl.GetAlias(0) as ReferenceAlias
        If opponent != None && opponent.GetActorRef() == rival
            If brawl.GetStageDone(15)
                result = 1
            ElseIf brawl.GetStageDone(180) || brawl.GetStageDone(150)
                result = -1
            EndIf
        EndIf
    EndIf
    If result == 0 && StorageUtil.GetFloatValue(rival, "SeverBrawl_LastEndTime", -1.0) >= from
        Int reason = StorageUtil.GetIntValue(rival, "SeverBrawl_LastEndReason", 0)
        Actor winner = StorageUtil.GetFormValue(rival, "SeverBrawl_LastWinner") as Actor
        Actor loser = StorageUtil.GetFormValue(rival, "SeverBrawl_LastLoser") as Actor
        If (reason == 1 || reason == 2 || reason == 6) && winner == player && loser == rival
            result = 1
        ElseIf (reason == 1 || reason == 2 || reason == 6) && winner == rival && loser == player
            result = -1
        ElseIf reason == 4 && (winner == player || loser == player)
            result = -1
        EndIf
    EndIf
    If result != 0
        IntelEngine.ArcBrawl(id, result)
        StorageUtil.UnsetFloatValue(self, "Intel_ArcFightFrom" + id)
    EndIf
EndFunction

; ----------------------------------------------------------------------------------------------- the watch

Event OnUpdate()
    If Enabled()
        Watch()
    EndIf
    RegisterForSingleUpdate(WATCH_SECONDS)
EndEvent

Int earshotLooks = 0
Int heartAt = 0

Function TellHearts()
    {What stands between the player and the people a relationship mod tracks is kept in that mod's own script storage:
    read here, a few people a look, and told to the DLL (HeartBridge), which reads the rest (factions, the game's
    ranks) itself. Without such a mod the list is empty and nothing happens. Soft reads only: a key that is not
    there reads as nothing.}
    Int total = StorageUtil.FormListCount(None, "SNRom_Roster")
    If total <= 0
        Return
    EndIf
    If heartAt >= total
        heartAt = 0
    EndIf
    Actor player = Game.GetPlayer()
    String playerName = player.GetDisplayName()
    Int looked = 0
    While looked < 4 && heartAt < total
        Actor who = StorageUtil.FormListGet(None, "SNRom_Roster", heartAt) as Actor
        If who != None
            ; With child, as SeverActions mirrors Fertility Mode for the women near the player.
            String carrying = StorageUtil.GetStringValue(who, "SkyrimNet_FM_State")
            Int withChild = 0
            If carrying == "first_trimester"
                withChild = 1
            ElseIf carrying == "second_trimester"
                withChild = 2
            ElseIf carrying == "third_trimester"
                withChild = 3
            EndIf
            String father = StorageUtil.GetStringValue(who, "SkyrimNet_FM_Father")
            Int children = StorageUtil.GetIntValue(who, "SNKin_ChildrenByPlayer")
            Int listed = StorageUtil.FormListCount(who, "SNKin_ChildrenByPlayer")
            If listed > children
                children = listed
            EndIf
            ; A no is remembered with its day (the relationship mod keeps only the no): it stands for a season, and
            ; what may come after is decided in the DLL (Hearts.h, SecondChance). A no taken back is forgotten.
            Int stance = StorageUtil.GetIntValue(who, "SNRom_PlayerStance")
            Float refusedAt = -1.0
            If stance < 0
                refusedAt = StorageUtil.GetFloatValue(who, "Intel_TurnedDownAt", -1.0)
                Float today = Utility.GetCurrentGameTime()
                If refusedAt < 0.0 || refusedAt > today
                    refusedAt = today
                    StorageUtil.SetFloatValue(who, "Intel_TurnedDownAt", refusedAt)
                EndIf
            ElseIf StorageUtil.HasFloatValue(who, "Intel_TurnedDownAt")
                StorageUtil.UnsetFloatValue(who, "Intel_TurnedDownAt")
            EndIf
            IntelEngine.ArcHeart(who, StorageUtil.GetIntValue(who, "SNRom_Sparked"), stance, \
                withChild, withChild > 0 && father != "" && father == playerName, children, StorageUtil.GetIntValue(who, "SNKin_IsPlayerChild") == 1, refusedAt)
        EndIf
        heartAt += 1
        looked += 1
    EndWhile
EndFunction

Bool Function ThaneIn(Int forImperial, Int forSons, Int holdLocation, Keyword owner)
    {Whether the hold's present jarl counts the player a Thane. The game keeps it as the pardon a Thane is owed by a
    jarl of each side (1 owed, 2 used; FavorJarlsMakeFriendsScript), and who holds the hold on the hold's location
    (CWOwner: 1 the Empire, 2 the Stormcloaks). A hold that has changed hands has a jarl who never named the player.}
    Location hold = Game.GetFormFromFile(holdLocation, "Skyrim.esm") as Location
    Int side = 0
    If hold != None && owner != None
        side = hold.GetKeywordData(owner) as Int
    EndIf
    If side == 1
        Return forImperial >= 1
    ElseIf side == 2
        Return forSons >= 1
    EndIf
    Return forImperial >= 1 || forSons >= 1
EndFunction

Int Function ThaneMask()
    {A bit per hold whose Thane the player is, in the order IntelEngine.ArcThaneOf names. 0 when the game's own
    bookkeeping is not to be had.}
    FavorJarlsMakeFriendsScript jarls = Game.GetFormFromFile(0x00087E24, "Skyrim.esm") as FavorJarlsMakeFriendsScript
    If jarls == None
        Return 0
    EndIf
    Keyword owner = Game.GetFormFromFile(0x0002A456, "Skyrim.esm") as Keyword
    Int holds = 0
    If ThaneIn(jarls.EastmarchImpGetOutofJail, jarls.EastmarchSonsGetOutofJail, 0x0001676A, owner)
        holds += 1
    EndIf
    If ThaneIn(jarls.FalkreathImpGetOutofJail, jarls.FalkreathSonsGetOutofJail, 0x0001676F, owner)
        holds += 2
    EndIf
    If ThaneIn(jarls.HaafingarImpGetOutofJail, jarls.HaafingarSonsGetOutofJail, 0x00016770, owner)
        holds += 4
    EndIf
    If ThaneIn(jarls.HjaalmarchImpGetOutofJail, jarls.HjaalmarchSonsGetOutofJail, 0x0001676E, owner)
        holds += 8
    EndIf
    If ThaneIn(jarls.PaleImpGetOutofJail, jarls.PaleSonsGetOutofJail, 0x0001676D, owner)
        holds += 16
    EndIf
    If ThaneIn(jarls.ReachImpGetOutofJail, jarls.ReachSonsGetOutofJail, 0x00016769, owner)
        holds += 32
    EndIf
    If ThaneIn(jarls.RiftImpGetoutofJail, jarls.RiftSonsGetOutofJail, 0x0001676C, owner)
        holds += 64
    EndIf
    If ThaneIn(jarls.WhiterunImpGetOutofJail, jarls.WhiterunSonsGetOutofJail, 0x00016772, owner)
        holds += 128
    EndIf
    If ThaneIn(jarls.WinterholdImpGetOutofJail, jarls.WinterholdSonsGetOutofJail, 0x0001676B, owner)
        holds += 256
    EndIf
    Return holds
EndFunction

Function Watch()
    TellHearts()
    ; How far speech carries is SkyrimNet's setting (and whisper mode changes it): told to the engine on the first look
    ; and about once a minute.
    If earshotLooks <= 0
        earshotLooks = 30
        IntelEngine.ArcEarshot(SkyrimNetApi.GetConfigFloat("game", "interaction.maxDistance", 1600.0))
        ; The "Stories" switch of the settings holds for the town's own stories too: off, none begins.
        IntelEngine.ArcStoriesOn(Core().IsStoryEngineEnabled())
        ; So do the switches for each kind of moment: what is switched off there is not in a story either.
        IntelEngine_StoryEngine story = Core().StoryEngine
        If story != None
            ; And "Stories that come with your titles" (the DLL forgets it when the game is started anew). Whose Thane
            ; the player is, is read only with it on.
            IntelEngine_Speech.ArcTitleShare(story.LivingWorldTitleShare)
            IntelEngine.ArcTitleStories(story.LivingWorldTitleStories)
            If story.LivingWorldTitleStories
                IntelEngine.ArcThaneOf(ThaneMask())
            EndIf
            Int off = 0
            If !story.TypeAmbushEnabled
                off += 1
            EndIf
            If !story.TypeStalkerEnabled
                off += 2
            EndIf
            If !story.QuestSubTypeRescueEnabled
                off += 4
            EndIf
            If !story.TypeQuestEnabled
                off += 8
            EndIf
            If !story.QuestSubTypeCombatEnabled
                off += 16
            EndIf
            If !story.QuestSubTypeFindItemEnabled
                off += 32
            EndIf
            IntelEngine.ArcStorySwitches(off)
        EndIf
    EndIf
    earshotLooks -= 1
    Int[] lapsed = IntelEngine.ArcLapse()
    Int i = 0
    While i < lapsed.Length
        Actor asker = IntelEngine.ArcForm(lapsed[i], "asker") as Actor
        If asker != None
            StorageUtil.UnsetIntValue(asker, "Intel_ArcOffer")
        EndIf
        i += 1
    EndWhile
    Int[] ids = IntelEngine.ArcOpenIds()
    i = 0
    While i < ids.Length
        WatchOne(ids[i])
        i += 1
    EndWhile
    WatchJailed()
    WatchAway()
    WatchCaptives()
    WatchTheDead()
    WatchLinger()
    WatchLeavers()
    WatchGuard()
EndFunction

; Staying with the player while they talk: the person of an arc's step keeps near the player (the linger package of
; IntelEngine's quests) until the talk goes quiet for a minute, the player walks away, or the step moves on.

Function StartLinger(Int id)
    Actor who = IntelEngine.ArcForm(id, "who") as Actor
    IntelEngine_Core c = Core()
    If who == None || c == None || who.IsDead() || who.IsInCombat() || IntelEngine.StoryPartyHeld(who) || who.GetCurrentScene() != None
        ; In a scene of the game (a preacher's sermon, a bard's song): the scene keeps them where they belong.
        If who != None && c != None
            c.DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " is not held back (in a scene, a fight or following)")
        EndIf
        IntelEngine.ArcLingerOver(id)
        Return
    EndIf
    If c.FindSlotByActor(who) >= 0 || c.WaitsWithoutSlot(who)
        ; An errand of IntelEngine's (or a wait at a meeting without a slot, B3), or following the player: their own
        ; packages already keep them right.
        IntelEngine.ArcLingerOver(id)
        Return
    EndIf
    Quests().Linger(who, c)
    StorageUtil.SetIntValue(who, "Intel_ArcLingerArc", id)
    StorageUtil.FormListAdd(self, "Intel_ArcLinger", who, false)
    c.DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " stays with the player while they talk")
EndFunction

Function WatchLinger()
    Int i = StorageUtil.FormListCount(self, "Intel_ArcLinger") - 1
    While i >= 0
        Actor who = StorageUtil.FormListGet(self, "Intel_ArcLinger", i) as Actor
        Int id = 0
        If who != None
            id = StorageUtil.GetIntValue(who, "Intel_ArcLingerArc", 0)
        EndIf
        Bool over = who == None || who.IsDead() || id <= 0
        If !over
            over = IntelEngine.ArcField(id, "phase") != PHASE_OPEN || IntelEngine.ArcForm(id, "who") != who
        EndIf
        Bool bored = false
        If !over
            If Core().ShouldReleaseLinger(who)
                over = true
            ElseIf IntelEngine.ArcField(id, "quiet") > LINGER_QUIET_SECONDS
                ; The player is still here but has said nothing for a while: they say so and go back to their day.
                over = true
                bored = true
            EndIf
        EndIf
        If bored && who.Is3DLoaded()
            Core().SendTaskNarration(who, "has waited a while with nothing more said, and goes back to what they were doing", Game.GetPlayer())
        EndIf
        If over
            If who != None
                StorageUtil.UnsetIntValue(who, "Intel_ArcLingerArc")
                If !who.IsDead()
                    Core().ReleaseLinger(who)
                EndIf
            EndIf
            StorageUtil.FormListRemoveAt(self, "Intel_ArcLinger", i)
            If id > 0
                IntelEngine.ArcLingerOver(id)
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

Function WatchOne(Int id)
    If IntelEngine.ArcField(id, "kind") == KIND_BRAWL
        WatchBrawl(id)
    EndIf
    Int r = IntelEngine.ArcAdvance(id)
    If r == 0
        Return
    EndIf
    Quest jq = JournalQuest(IntelEngine.ArcField(id, "slot"))
    If Math.LogicalAnd(r, SIGNAL_PLANT) != 0
        Plant(id)
    EndIf
    If Math.LogicalAnd(r, SIGNAL_VISIT) != 0
        Visit(id)
    EndIf
    If Math.LogicalAnd(r, SIGNAL_LINGER) != 0
        StartLinger(id)
    EndIf
    If Math.LogicalAnd(r, SIGNAL_GANG) != 0
        PlaceGang(id)
    EndIf
    If Math.LogicalAnd(r, SIGNAL_PLACE) != 0
        ; The heart of a place is in the game only now (the player has come that far), or the journal's marker for
        ; the step has moved (onto the place, off it while inside, onto the heart or the master).
        PlaceBosses(id)
        PlaceCaptive(id)
        PlaceClues(id)
        TendSpirit(id)
        If jq != None && Math.LogicalAnd(r, 31) == 0
            ; Only the marker: the objective is on the screen already. Showing the step anew here put the quest's
            ; name and objective up again every time a marker moved or something was laid out in the world (the
            ; user, 2026-11-19: "The quest title appeared multiple times").
            MoveMarker(id, jq)
        EndIf
    EndIf
    If Math.LogicalAnd(r, SIGNAL_AMBUSH) != 0
        Ambush(id)
    EndIf
    ; Everything but the signals: the step done (bits 0-4), the ending, the effect.
    Int change = Math.LogicalAnd(r, 16777215 - SIGNAL_VISIT - SIGNAL_LINGER - SIGNAL_GANG - SIGNAL_AMBUSH - SIGNAL_PLACE)
    Int skipped = Math.LogicalAnd(Math.RightShift(r, 27), 15)
    If skipped > 0 && IntelEngine.ArcField(id, "kind" + (skipped - 1)) == KIND_BRAWL
        StorageUtil.UnsetFloatValue(self, "Intel_ArcFightFrom" + id)
    EndIf
    If skipped > 0 && jq != None
        ; A node left by a shortcut (found before the witness was asked): its objective goes, it never happened.
        Int gone = IntelEngine.ArcField(id, "objective" + (skipped - 1))
        If gone >= 0 && jq.IsObjectiveDisplayed(gone) && !jq.IsObjectiveCompleted(gone)
            jq.SetObjectiveDisplayed(gone, false)
        EndIf
    EndIf
    If change != 0 || skipped > 0
        Settle(id, change, jq)
    ElseIf Math.LogicalAnd(r, SIGNAL_CHOOSE) != 0 && IntelEngine.ArcField(id, "fightticket") > 0
        OfferFight(id)
    ElseIf Math.LogicalAnd(r, SIGNAL_CHOOSE) != 0
        OfferChoice(id, jq)
    ElseIf Math.LogicalAnd(r, SIGNAL_GIVE) != 0
        OfferGive(id, jq)
    ElseIf Math.LogicalAnd(r, SIGNAL_PLANT) != 0 && jq != None
        ShowStep(id, jq)   ; the marker moves to where the prop now is
    EndIf
EndFunction

Function Settle(Int id, Int r, Quest jq)
    {Nodes done now: their objectives completed, the log of the branch taken; the effect; then the next node, or the
    ending.}
    Int done = Math.LogicalAnd(r, 31) - 1   ; the step done now, -1 = none
    ; Someone who came to the player for a step of this story: that step is over, so is their visit.
    String visitorKey = "Intel_ArcVisitor" + IntelEngine.ArcField(id, "slot")
    Actor visitor = StorageUtil.GetFormValue(self, visitorKey) as Actor
    If visitor != None && (done >= 0 || Math.LogicalAnd(Math.RightShift(r, 8), 31) != 0)
        StorageUtil.UnsetFormValue(self, visitorKey)
        If Core().StoryEngine != None && (IntelEngine.ArcForm(id, "who") as Actor) != visitor
            Core().StoryEngine.VisitOver(visitor)
        EndIf
    EndIf
    Int ending = Math.LogicalAnd(Math.RightShift(r, 8), 31)   ; bit 15: stayed on the step
    Int effect = Math.LogicalAnd(Math.RightShift(r, 16), 15)
    Int role = Math.LogicalAnd(Math.RightShift(r, 20), 15)
    If done >= 0
        Int objective = IntelEngine.ArcField(id, "objective" + done)
        If jq != None && objective >= 0 && jq.IsObjectiveDisplayed(objective)
            jq.SetObjectiveCompleted(objective, true)
        EndIf
    EndIf
    Int logStage = IntelEngine.ArcField(id, "log")
    If logStage > 0 && jq != None
        jq.SetStage(logStage)
    EndIf
    If IntelEngine.ArcField(id, "tale") == 1
        IntelEngine.ArcApplyTitles()   ; the story so far, with the line of this step
    EndIf
    If ending == 0 && done >= 0 && IntelEngine.ArcField(id, "kind") == KIND_BRAWL && (IntelEngine.ArcField(id, "kind" + done) == KIND_CHOOSE || IntelEngine.ArcField(id, "fightchosen") == 1)
        ; Fists chosen with the rival in the room: the fight between the player and the rival begins now, owned by
        ; the story. Left to talk, the rival's own model accepted a brawl with the asker instead, the player's punches
        ; fell into someone else's fight, and the inn and the guard turned on the player (2026-11-18).
        ; Only after a decision or an explicitly accepted challenge. Other steps never imply consent.
        ; A man handed a letter over when asked for it (the end of a "find"), and a second later he was at the
        ; player's throat, unasked and before the letter was read (c0dis, 2026-12-13). There the rival's window
        ; asks first, on talk had since the step began (OfferFightNow; ArcBridge's Arcs::FightOfferable).
        Actor rival = IntelEngine.ArcForm(id, "who") as Actor
        Actor player = Game.GetPlayer()
        If rival != None && rival.Is3DLoaded() && rival.GetParentCell() == player.GetParentCell() && rival.GetDistance(player) < 1500.0
            BeginFight(id, rival)
        EndIf
    EndIf
    If effect > 0
        DoEffect(id, effect, role)
        Int effect2 = IntelEngine.ArcField(id, "effect2")
        If effect2 > 0
            DoEffect(id, effect2, IntelEngine.ArcField(id, "effect2role"))
        EndIf
    EndIf
    If ending > 0
        Ended(id, ending, jq)
    ElseIf jq != None
        ShowStep(id, jq)
    EndIf
EndFunction

Function Ended(Int id, Int ending, Quest jq)
    {The ending's log entry completes or fails the journal quest. Memories and what the town hears are the DLL's.}
    CallOff(id, false)   ; men of an ambush still waiting somewhere unseen have no errand left
    ReleaseClues(id)
    ReleaseSpirit(id)
    If IntelEngine.ArcField(id, "undone") == 1
        EndedQuietly(id, jq)
        Return
    EndIf
    If jq == None
        Return
    EndIf
    Int objective = IntelEngine.ArcField(id, "objective")
    Int stage = IntelEngine.ArcField(id, "endstage")
    Bool good = ending == ENDING_DONE || ending == ENDING_SETTLED || ending == ENDING_STAYEDOUT   ; a tale's "other" too
    ; The objective the player was on: failed when it did not end well (the node of the ending is completed by Settle).
    Int last = 0
    While last < 32
        ; Objectives 0..11 (the patterns') and 20..31 (a tale's steps); there are none between.
        If last == 12
            last = 20
        EndIf
        If jq.IsObjectiveDisplayed(last) && !jq.IsObjectiveCompleted(last) && !good
            jq.SetObjectiveFailed(last, true)
        EndIf
        last += 1
    EndWhile
    ; A tale's ending line goes on its holder before the stage shows it.
    IntelEngine.ArcApplyTitles()
    If stage > 0 && !jq.SetStage(stage) && stage % 1000 == 100
        ; 4.3: the page for a death is new in IntelEngine.esp. With an older one beside these scripts the journal still
        ; closes, on the page it had for this until now.
        jq.SetStage(stage - 7)
    EndIf
    ; What the player learned by doing it (nothing for a story turned down, left lying or lost: the DLL says).
    GiveExperience(id)
    Core().DebugMsg("Arcs: #" + id + " ended " + ending)
EndFunction

Function EndedQuietly(Int id, Quest jq)
    {W3: the player ended the story on the dashboard as if it had never happened. No page completes or fails: the
    objectives and the marker go, and the quest leaves the journal. Whoever is on the way to the player for it turns
    back; whoever its steps had sent out of town or to jail is let come home. (Whoever it holds or found dead is seen to
    by WatchCaptives and WatchTheDead, whoever stands with the player by WatchLinger.)}
    StorageUtil.UnsetFloatValue(self, "Intel_ArcFightFrom" + id)
    If StorageUtil.GetIntValue(self, "Intel_ArcGuard", 0) == id && Game.GetPlayer().IsBleedingOut()
        ; Its men have just beaten the player down: they are walking off (CallOff), and the player comes round a few
        ; moments later, as after any such defeat (StandDown, WatchGuard).
        Game.GetPlayer().StopCombatAlarm()
        StorageUtil.SetFloatValue(self, "Intel_ArcGuardDown", Utility.GetCurrentRealTime())
    EndIf
    IntelEngine_Core c = Core()
    Int r = 1
    While r <= ROLES
        Actor who = IntelEngine.ArcForm(id, "role" + r) as Actor
        If who != None
            If c != None && c.StoryEngine != None
                c.StoryEngine.StoryGone(who, id)
            EndIf
            ComeHomeEarly(who, "Intel_ArcAwayList", "Intel_ArcAway", "Intel_ArcAwayUntil")
            ComeHomeEarly(who, "Intel_ArcJail", "Intel_ArcJailed", "Intel_ArcJailUntil")
        EndIf
        r += 1
    EndWhile
    If jq != None
        Int n = 0
        While n < 32
            If n == 12
                n = 20   ; (objectives 0..11 and 20..31, as in Ended)
            EndIf
            If jq.IsObjectiveDisplayed(n)
                jq.SetObjectiveDisplayed(n, false)
            EndIf
            n += 1
        EndWhile
        Force(jq, ALIAS_MARKER, None)
        jq.Stop()
        jq.Reset()   ; its pages are as unread as before (Open does the same before the slot's next story)
        DropNameHolders(IntelEngine.ArcField(id, "slot"))
    EndIf
    If c != None
        c.DebugMsg("Arcs: #" + id + " ended quietly")
    EndIf
EndFunction

Function ComeHomeEarly(Actor who, String listKey, String goneKey, String untilKey)
    {Not gone yet: they stay. Gone: their time is up, and WatchAway or WatchJailed brings them back unseen.}
    If StorageUtil.FormListFind(self, listKey, who) < 0
        Return
    EndIf
    If StorageUtil.GetIntValue(who, goneKey, 0) == 0
        StorageUtil.UnsetIntValue(who, goneKey)
        StorageUtil.UnsetFloatValue(who, untilKey)
        StorageUtil.FormListRemove(self, listKey, who, true)
    Else
        StorageUtil.SetFloatValue(who, untilKey, Utility.GetCurrentGameTime())
    EndIf
EndFunction

; ----------------------------------------------------------------------------------------------- choices and hand-overs

Function OfferChoice(Int id, Quest jq)
    {One arc popup at a time: a second one waited behind the first and asked again what was already decided
    (2026-11-18). An answer to a step the story has left meanwhile is not taken.}
    If Asking
        Return
    EndIf
    Asking = true
    Int node = IntelEngine.ArcField(id, "node")
    OfferChoiceNow(id, jq, node)
    Asking = false
EndFunction

Function OfferChoiceNow(Int id, Quest jq, Int node)
    {The node's person is right here and has just talked with the player: the player decides. With three answers a
    first popup asks whether to decide now (a popup holds three buttons at most); with two, "Not now" is the third.
    On a talk step that could not be read the answers are the player's own lines (what they may say or ask next),
    never what the other person did.}
    Actor who = IntelEngine.ArcForm(id, "who") as Actor
    If who == None
        Return
    EndIf
    ; A talk that has come to its outcome, where only whom or what it leads to was not said yet: no window. The person
    ; adds that one word, in their own way, and it counts once they have (ArcAnswer looks). Asked for twice in vain, the
    ; word itself stands on the screen. (Should the story move on meanwhile, or the player take the talk elsewhere, nothing
    ; is said: the talk is read again first. What it is, is read right before it is said: it counts from there.)
    Int voiced = IntelEngine.ArcField(id, "voiceturn")
    If voiced < -1
        Return
    EndIf
    If voiced >= 0
        Quests().WaitForSilence(who, 10.0)
        If !StillAsked(id, node) || IntelEngine.ArcField(id, "voiceturn") != voiced
            Return
        EndIf
        String further = IntelEngine.ArcText(id, "referral")
        If further != ""
            Core().SendTaskNarration(who, further, Game.GetPlayer())
            Quests().WaitForTheirSay(who, 15.0)
        EndIf
        If !StillAsked(id, node)
            Return
        EndIf
        If !IntelEngine.ArcAnswer(id, voiced)
            String word = IntelEngine.ArcText(id, "theirword")
            If word == ""
                Return
            EndIf
            Debug.Notification(IntelEngine.L(word))
            If !IntelEngine.ArcAnswer(id, voiced)
                Return
            EndIf
        EndIf
        Int moved = Math.LogicalAnd(IntelEngine.ArcAdvance(id), 16777215)
        If moved != 0
            Settle(id, moved, jq)
        EndIf
        Return
    EndIf
    Quests().WaitForSilence(who, 15.0)
    ; (What they were just saying may have settled it, or is being read: then there is nothing to ask now.)
    If !StillAsked(id, node) || IntelEngine.ArcField(id, "voiceturn") != -1
        Return
    EndIf
    String o0 = IntelEngine.ArcText(id, "option0")
    String o1 = IntelEngine.ArcText(id, "option1")
    String o2 = IntelEngine.ArcText(id, "option2")
    ; Answers the player cannot give now (gold they do not have) come back empty: the rest move up.
    String[] shown = new String[3]
    Int[] index = new Int[3]
    Int n = 0
    If o0 != ""
        shown[n] = o0
        index[n] = 0
        n += 1
    EndIf
    If o1 != ""
        shown[n] = o1
        index[n] = 1
        n += 1
    EndIf
    If o2 != ""
        shown[n] = o2
        index[n] = 2
        n += 1
    EndIf
    If n == 0
        Return
    EndIf
    String title = who.GetDisplayName()
    String question = IntelEngine.ArcText(id, "question")
    String choice = ""
    Int plainWord = IntelEngine.ArcField(id, "plainword")
    If plainWord == 2 && o2 != ""
        ; Somebody of this story kept something back. The writer's question and answers may hold what nobody has told the
        ; player, so the plain one comes first, and those only when the player says that there is more to it.
        choice = Core().ShowChoice(title, "Story", "What do you tell " + title + "?", o2, "There is more to it", "Not now", 0.0, who)
        If choice == "There is more to it"
            choice = "Not now"
            If n == 3
                choice = Core().ShowChoice(title, "Story", question, shown[0], shown[1], "Not now", 0.0, who)
            ElseIf n == 2
                choice = Core().ShowChoice(title, "Story", question, shown[0], "Not now", "", 0.0, who)
            EndIf
        EndIf
    ElseIf n == 3
        ; The popup's Escape is its last button, the do-nothing answer: three real answers never sit on one popup
        ; (Escape chose "Stay out of it", and would have accused whoever was listed third). The third waits behind
        ; "Something else", beside "Not now".
        choice = Core().ShowChoice(title, "Story", question, shown[0], shown[1], "Something else", 0.0, who)
        If choice == "Something else"
            choice = Core().ShowChoice(title, "Story", question, shown[2], "Not now", "", 0.0, who)
        EndIf
    ElseIf n == 2
        choice = Core().ShowChoice(title, "Story", question, shown[0], shown[1], "Not now", 0.0, who)
    Else
        choice = Core().ShowChoice(title, "Story", question, shown[0], "Not now", "", 0.0, who)
    EndIf
    Int picked = -1
    Int k = 0
    While k < n
        If choice == shown[k]
            picked = index[k]
        EndIf
        k += 1
    EndWhile
    If !StillAsked(id, node)
        Return
    EndIf
    ; A talk step's window offered what the player may say: what comes of the line picked, for the narration below
    ; (empty on a decision step). Read before the answer moves the story on.
    String came = ""
    If picked >= 0
        came = IntelEngine.ArcText(id, "outcome" + picked)
    EndIf
    If !IntelEngine.ArcAnswer(id, picked) || picked < 0
        Return
    EndIf
    Int r = IntelEngine.ArcAdvance(id)
    Int change = Math.LogicalAnd(r, 16777215)
    ; One line for them to react to: an effect brings its own (taken by the guard, paid), else the decision itself;
    ; in a talk, the player's own line and what it brings them to, so that their next words are that.
    Bool apart = IntelEngine.ArcField(id, "heart") == 1     ; (whose heart it is about is nobody else's business)
    If came != ""
        ForTheirEars(who, "is told by " + Game.GetPlayer().GetDisplayName() + ": \"" + choice + "\" What comes of it: " + came, apart)
    ElseIf Math.LogicalAnd(Math.RightShift(change, 16), 15) == 0 && plainWord > 0 && picked == 2
        Core().SendTaskNarration(who, "hears from " + Game.GetPlayer().GetDisplayName() + " what was done and seen, and no more than that.", Game.GetPlayer())
    ElseIf Math.LogicalAnd(Math.RightShift(change, 16), 15) == 0
        ForTheirEars(who, "hears the decision of " + Game.GetPlayer().GetDisplayName() + ": " + choice, apart)
    EndIf
    If change != 0
        ; What the answer hands them changes hands with it: no second window for it, and no step of its own in the journal.
        If IntelEngine.ArcField(id, "withtheanswer") == 1 && IntelEngine.ArcHandOver(id)
            Int objective = IntelEngine.ArcField(id, "objective" + (Math.LogicalAnd(r, 31) - 1))
            If jq != None && objective >= 0 && jq.IsObjectiveDisplayed(objective)
                jq.SetObjectiveCompleted(objective, true)
            EndIf
            Int over = Math.LogicalAnd(IntelEngine.ArcAdvance(id), 16777215)
            If over != 0
                change = over
            EndIf
        EndIf
        Settle(id, change, jq)
    EndIf
EndFunction

Function OfferGive(Int id, Quest jq)
    {One arc popup at a time: a second one waited behind the first and asked again what was already decided
    (2026-11-18). An answer to a step the story has left meanwhile is not taken.}
    If Asking
        Return
    EndIf
    Asking = true
    Int node = IntelEngine.ArcField(id, "node")
    OfferGiveNow(id, jq, node)
    Asking = false
EndFunction

Function OfferGiveNow(Int id, Quest jq, Int node)
    {The prop is in the player's pack and the one it goes to has just talked with the player: the player may hand it
    over. The engine moves it; nothing said can.}
    Actor who = IntelEngine.ArcForm(id, "giveto") as Actor
    If who == None
        Return
    EndIf
    Quests().WaitForSilence(who, 15.0)
    String choice = Core().ShowChoice(who.GetDisplayName(), "Hand over", IntelEngine.ArcText(id, "give"), "Hand it over", "Not yet", "", 0.0, who)
    If !StillAsked(id, node)
        Return
    EndIf
    If choice != "Hand it over" || !IntelEngine.ArcHandOver(id)
        Return
    EndIf
    Int r = IntelEngine.ArcAdvance(id)
    Int change = Math.LogicalAnd(r, 16777215)
    If change != 0
        Settle(id, change, jq)
    EndIf
EndFunction

; ----------------------------------------------------------------------------------------------- the world

Function Plant(Int id)
    {A prop goes where the story hid it, now that the player is in that home (its things are loaded): into a container
    of theirs, or beside their bed. It belongs to the player, so taking it back is no theft.}
    ObjectReference at = IntelEngine.ArcForm(id, "plantat") as ObjectReference
    Int p = IntelEngine.ArcField(id, "plantprop")
    Form base = IntelEngine.ArcForm(id, "prop" + p)
    If at == None || base == None || p < 0
        IntelEngine.ArcPlanted(id, p, None)
        Return
    EndIf
    ObjectReference stamped = at.PlaceAtMe(base, 1, false, true)
    If stamped == None
        IntelEngine.ArcPlanted(id, p, None)
        Return
    EndIf
    stamped.SetDisplayName(IntelEngine.ArcText(id, "prop" + p), true)
    stamped.SetActorOwner(Game.GetPlayer().GetActorBase())
    If IntelEngine.ArcField(id, "plantfloor") == 1
        stamped.MoveTo(at, 0.0, 0.0, 60.0)
        stamped.Enable()
        If IntelEngine.ArcField(id, "plantloose") == 1
            at = stamped   ; it lies there by itself: the journal points at the thing, not at whoever stood beside it
        EndIf
    Else
        at.AddItem(stamped, 1, true)
    EndIf
    IntelEngine.ArcPlanted(id, p, at)
    Core().DebugMsg("Arcs: #" + id + " " + IntelEngine.ArcText(id, "prop" + p) + " hidden at " + at)
EndFunction

Function DoEffect(Int id, Int effect, Int role)
    Actor player = Game.GetPlayer()
    Actor asker = IntelEngine.ArcForm(id, "asker") as Actor
    Actor target = IntelEngine.ArcForm(id, "role" + role) as Actor
    If target == None && effect == EFFECT_PLAYERPAYS
        target = IntelEngine.ArcForm(id, "thug0") as Actor   ; the men's leader is paid off
    EndIf
    Int gold = IntelEngine.ArcField(id, "gold")
    Form septims = Game.GetFormFromFile(0x0000000F, "Skyrim.esm")
    If effect == EFFECT_PAYGOLD && target != None && target.IsDead()
        ; Earned before they died (TaleProgress::PutBy): it had been put by for the player. Nobody is left to hand it over
        ; or to say anything to it.
        Int kept = gold - IntelEngine.ArcField(id, "paid")
        If kept > 0
            player.AddItem(septims, kept, true)
            If target.Is3DLoaded()
                Core().NotifyPlayer(target.GetDisplayName() + " had put " + kept + " septims aside for you.")
            Else
                ; They died elsewhere: it comes after the player, as what somebody living sends does (PaidFromAfar).
                Core().NotifyPlayer(target.GetDisplayName() + " had put " + kept + " septims aside for you, and they have been sent on to you.")
            EndIf
        EndIf
    ElseIf effect == EFFECT_PAYGOLD && target != None && PaidFromAfar(id, target, gold)
        ; 4.3: a companion took it to them for the player, who is not there: nothing was said or given from hand to hand.
    ElseIf effect == EFFECT_PAYGOLD && gold == 0 && target != None
        ; A lesson or goods can be the whole reward. GiveThanks ignores an empty reward.
        GiveThanks(id, target)
    ElseIf effect == EFFECT_PAYGOLD && gold > 0 && target != None
        ; What they already gave the player of it themselves (their own action) is not paid twice.
        Int owed = gold - IntelEngine.ArcField(id, "paid")
        If owed > 0
            player.AddItem(septims, owed, true)
            Core().NotifyPlayer(target.GetDisplayName() + " gave you " + owed + " septims.")
            If owed < gold
                Core().SendTaskNarration(target, "paid " + player.GetDisplayName() + " the rest of the " + gold + " septims promised", player)
            Else
                Core().SendTaskNarration(target, "paid " + player.GetDisplayName() + " the " + gold + " septims promised", player)
            EndIf
        Else
            Core().SendTaskNarration(target, "got it back, having already paid " + player.GetDisplayName() + " the " + gold + " septims promised", player)
        EndIf
        GiveThanks(id, target)
    ElseIf effect == EFFECT_PLAYERPAYS && target != None
        ; A tale's own price, else the reward's worth (a feud bought off).
        Int price = IntelEngine.ArcField(id, "price")
        If price > 0
            player.RemoveItem(septims, price, true, target)
            Core().NotifyPlayer("You gave " + target.GetDisplayName() + " " + price + " septims.")
        EndIf
    ElseIf effect == EFFECT_JAIL && target != None
        Jail(id, target)
    ElseIf effect == EFFECT_LEAVE && target != None
        SendAway(id, target)
    ElseIf effect == EFFECT_GIVEITEM
        GiveProp(id, IntelEngine.ArcField(id, "effectprop"), target)
    ElseIf effect == EFFECT_REMEDY
        GiveRemedy(id, IntelEngine.ArcField(id, "effectprop"), target)
    ElseIf (effect == EFFECT_BEFRIEND || effect == EFFECT_ESTRANGE) && target != None
        Actor other = IntelEngine.ArcForm(id, "role" + IntelEngine.ArcField(id, "bondwith")) as Actor
        If other != None && other != target && !other.IsDead()
            ; The game's own ties: friends greet each other as friends; rivals never come to blows over it.
            Int rank = 1
            If effect == EFFECT_ESTRANGE
                rank = -1
            EndIf
            target.SetRelationshipRank(other, rank)
            other.SetRelationshipRank(target, rank)
            Core().DebugMsg("Arcs: #" + id + " " + target.GetDisplayName() + " and " + other.GetDisplayName() + " are now at rank " + rank)
        EndIf
    ElseIf (effect == EFFECT_CLOSER || effect == EFFECT_APART) && target != None && !target.IsDead()
        ; Someone and the player, a step closer or apart, as the game itself keeps it: friends greet as friends and
        ; share what is theirs. Never beyond friendship either way (the DLL's rule): what lies beyond is the
        ; player's own doing, and a relationship mod's to keep. Such a mod hears of it through what both remember
        ; of the story's ending; nothing of its state is written here.
        Int rank = target.GetRelationshipRank(player)
        Int after = IntelEngine.ArcRankAfter(rank, effect == EFFECT_CLOSER)
        If after != rank
            target.SetRelationshipRank(player, after)
        EndIf
        Core().DebugMsg("Arcs: #" + id + " " + target.GetDisplayName() + " and the player: rank " + rank + " -> " + after)
    EndIf
EndFunction

Function GiveProp(Int id, Int p, Actor giver)
    {A tale's "give": someone hands the story's item over (a confession, a bargain). It comes from wherever it was put;
    never put anywhere yet (the player never went where it was hidden), it is made in the player's hands.}
    Actor player = Game.GetPlayer()
    ; 4.3: a companion spoke with them for the player: it is given to that one, who takes it on or brings it back.
    Actor taker = IntelEngine_Speech.JourneyTaker(id, p)
    If taker != None
        GivePropTo(id, p, giver, taker)
        Return
    EndIf
    If !IntelEngine.ArcFetchProp(id, p)
        Form base = IntelEngine.ArcForm(id, "prop" + p)
        If base == None
            Return
        EndIf
        ObjectReference stamped = player.PlaceAtMe(base, 1, false, true)
        If stamped == None
            Return
        EndIf
        stamped.SetDisplayName(IntelEngine.ArcText(id, "prop" + p), true)
        player.AddItem(stamped, 1, true)
        IntelEngine.ArcPlanted(id, p, player)
    EndIf
    String who = "Someone"
    If giver != None
        who = giver.GetDisplayName()
        Core().SendTaskNarration(giver, "hands " + IntelEngine.ArcText(id, "prop" + p) + " over to " + player.GetDisplayName(), player)
    EndIf
    Core().NotifyPlayer(who + " gave you " + IntelEngine.ArcText(id, "prop" + p) + ".")
EndFunction

Function ForTheirEars(Actor who, String words, Bool apart)
    {What the player answered and what comes of it, for the one who hears it to react to: in a story of the heart the two alone have
    it (Core.SendNarrationApart).}
    Actor player = Game.GetPlayer()
    If apart
        Core().SendNarrationApart(who, words, player, "hears what " + player.GetDisplayName() + " has to say to it")
    Else
        Core().SendTaskNarration(who, words, player)
    EndIf
EndFunction

Function GivePropTo(Int id, Int p, Actor giver, Actor taker)
    {4.3: the same, into the hands of a companion on a whole journey.}
    If !IntelEngine_Speech.JourneyTake(id, p, taker)
        Form base = IntelEngine.ArcForm(id, "prop" + p)
        If base == None
            Return
        EndIf
        ObjectReference stamped = Game.GetPlayer().PlaceAtMe(base, 1, false, true)
        If stamped == None
            Return
        EndIf
        stamped.SetDisplayName(IntelEngine.ArcText(id, "prop" + p), true)
        taker.AddItem(stamped, 1, true)
        IntelEngine.ArcPlanted(id, p, taker)
    EndIf
    If giver != None
        String told = giver.GetDisplayName() + " gave " + IntelEngine.ArcText(id, "prop" + p) + " to " + taker.GetDisplayName() + "."
        IntelEngine_Speech.RememberApart(giver, told)
        IntelEngine_Speech.RememberApart(taker, told)
    EndIf
EndFunction

Function Visit(Int id)
    {A tale's visit: the step's person comes to the player. Already here, they speak up; else they set out the way a
    story visitor does. Asked again by the DLL a couple of game hours later if they could not come.}
    Actor who = IntelEngine.ArcForm(id, "who") as Actor
    Actor player = Game.GetPlayer()
    If who == None || who.IsDead() || who.IsInCombat()
        Return
    EndIf
    String words = IntelEngine.ArcText(id, "visitwords")
    If IntelEngine.ArcField(id, "kind") == KIND_STALK
        ; A tale's stalk step: they shadow the player from a distance until caught or coming forward (the story
        ; engine's stalker, with the tale's own reason).
        IntelEngine_Core sc = Core()
        If sc == None || sc.StoryEngine == None || !sc.StoryEngine.DispatchArcStalk(who, id, words)
            Core().DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " cannot shadow the player now")
        EndIf
        Return
    EndIf
    If who.Is3DLoaded() && who.GetParentCell() == player.GetParentCell() && who.GetDistance(player) < 1500.0
        Quests().WaitForSilence(who, 15.0)
        If IntelEngine.ArcField(id, "heart") == 1
            Core().SendNarrationApart(who, "comes over to " + player.GetDisplayName() + ": " + IntelEngine.ArcText(id, "goal"), player, \
                "comes over to " + player.GetDisplayName() + " about a matter of their own")
        Else
            Core().SendTaskNarration(who, "comes over to " + player.GetDisplayName() + ": " + IntelEngine.ArcText(id, "goal"), player)
        EndIf
        Core().DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " is here and comes over")
        Return
    EndIf
    If IntelEngine.IsHighStatusNPC(who)
        ; A court's own keeps to their seat (a story written before 4.1.2): the player comes to them, and they speak up
        ; once the two are together (above). Nobody is sent.
        Return
    EndIf
    IntelEngine_Core c = Core()
    If c == None || c.StoryEngine == None || !c.StoryEngine.DispatchArcVisit(who, id, words)
        Core().DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " cannot come now")
    Else
        StorageUtil.SetFormValue(self, "Intel_ArcVisitor" + IntelEngine.ArcField(id, "slot"), who)
    EndIf
EndFunction

; ----------------------------------------------------------------------------------------------- someone held at a place
; A tale may have one of its people held at a place out in the world (bandits, Forsworn, necromancers, vampires,
; hagravens, Falmer): taken out of anyone's sight before the asker has come, away from the game until the player has
; come as far as the heart of that place, bound there, freed by the player reaching them, and then with the player
; until they are out under the open sky, where they part and walk home. While held they are in the game's own faction
; for a dungeon's prisoners (Skyrim.esm dunPrisonerFaction, a friend of every such place's people, so nobody there
; harms them) and cannot die; all of it is taken off again when they part, or when the story ends without them.
; The 3.8 rescue quest did this by teleporting the victim in view and beating them into bleedout, and left them where
; they were when anything went wrong.

Int Property CAPTIVE_TOTAKE = 0 AutoReadOnly
Int Property CAPTIVE_AWAY = 1 AutoReadOnly
Int Property CAPTIVE_BOUND = 2 AutoReadOnly
Int Property CAPTIVE_FREED = 3 AutoReadOnly
Int Property CAPTIVE_HOME = 4 AutoReadOnly
Float Property CAPTIVE_PART_HOURS = 3.0 AutoReadOnly   ; with the player at most this long after being freed
Int Property DEAD_TOTAKE = 0 AutoReadOnly   ; one of the story's own found dead: still in the world, to be taken out
Int Property DEAD_AWAY = 1 AutoReadOnly     ; out of the world, to be laid out dead by the place (PlaceClues)

Int CaptiveTries = 0
Int ClueTries = 0

Bool Function StagedForClue(Actor person, Int id, Int k)
    Return StorageUtil.GetIntValue(person, "Intel_ArcDead", 0) == id && StorageUtil.GetIntValue(person, "Intel_ArcDeadClue", -1) == k \
        && StorageUtil.GetIntValue(person, "Intel_ArcDeadAt", DEAD_TOTAKE) == DEAD_AWAY
EndFunction

Bool Function PrepareClue(Int id, Int k, Form requested, Actor lies, Bool madeHere)
    ; A placement request is not proof of death. Wait for the actor to load, and give the game
    ; time to finish a death before a second request. Only a new disposable actor gets a retry.
    If !lies || lies.IsDeleted() || lies.IsDisabled()
        Return false
    EndIf
    Int waited = 0
    While !lies.Is3DLoaded() && waited < 30
        Utility.Wait(0.1)
        waited += 1
    EndWhile
    Int attempts = 0
    While attempts < 2
        If lies.IsDeleted() || lies.IsDisabled() || IntelEngine.ArcForm(id, "cluebase" + k) != requested
            Return false
        EndIf
        If lies.IsDead()
            Return true
        EndIf
        If !lies.Is3DLoaded()
            Return false
        EndIf
        If madeHere
            lies.KillSilent()
        ElseIf attempts == 0 && StagedForClue(lies, id, k) && IntelEngine.ArcField(id, "spared") == 0
            lies.Kill()
        Else
            Return false
        EndIf
        waited = 0
        While !lies.IsDead() && waited < 8
            Utility.Wait(0.1)
            waited += 1
        EndWhile
        If lies.IsDead()
            Return !lies.IsDeleted() && !lies.IsDisabled() && IntelEngine.ArcForm(id, "cluebase" + k) == requested
        EndIf
        attempts += 1
    EndWhile
    Return false
EndFunction

Function PlaceClues(Int id)
    {What a tale leaves outside a place to be looked at closely (what was left of a victim: one of the game's hunters,
    or a beast of the farms and woods). Laid a few steps from the place's marker on the map, which stands by its way
    in, once that ground is in the game; dead from the first, and while the player is still a way off where that can
    be helped (a few looks; then it has to be). The player's hand on it is theirs to look, not to search, until they
    have looked (the DLL changes the crosshair's word).}
    Actor player = Game.GetPlayer()
    Int k = 0
    While k < 3
        Form base = IntelEngine.ArcForm(id, "cluebase" + k)
        Form requested = base
        ObjectReference anchor = IntelEngine.ArcForm(id, "clueanchor" + k) as ObjectReference
        ; One of the story's own people found dead ("Stories may kill real people"): that very person, laid out once
        ; they are out of the world (TakeTheDead); someone who died some other way meanwhile lies where they fell.
        Actor person = base as Actor
        If person != None
            If person.IsDead()
                IntelEngine.ArcCluePlaced(id, k, person)
                base = None
            ElseIf IntelEngine.ArcField(id, "spared") == 1 || (StagedForClue(person, id, k) && !person.IsDisabled())
                ; Already back in the world alive after a failed placement or an old save. As when
                ; real deaths were switched off, use a stranger without retrying a death on this person.
                base = IntelEngine.ArcForm(id, "cluestranger" + k)
                person = None
            ElseIf !StagedForClue(person, id, k) || !person.IsDisabled()
                base = None
            EndIf
        EndIf
        If base != None && anchor != None
            Cell there = anchor.GetParentCell()
            If there != None && there.IsAttached()
                If player.GetDistance(anchor) < 2500.0 && ClueTries < 8
                    ClueTries += 1
                Else
                    ClueTries = 0
                    ; Right at the marker: that is where a traveller arrives, so it is ground one can stand on (a
                    ; few steps to the side, the first one lay inside a rock face). Dead only once it is really in
                    ; the game: killed a moment sooner, the body was there and could not be seen (played 2026-11-19).
                    ; A sign of a trail lies out from the place, on open ground the DLL found on the way to it
                    ; (ArcBridge::TrailSpot); what lies by the place itself, and anything no ground was found for,
                    ; lies at the place's marker. It is placed AT its spot: placed at the marker and moved there
                    ; before its body was in the game, it stayed invisible (the goat and the horse of the first
                    ; trail were there and could not be seen). So a marker goes to the spot first, which has no
                    ; body to wait for, and the dead one is placed at that.
                    ObjectReference at = anchor
                    ObjectReference pin = None
                    Float[] spot = IntelEngine.ArcTrailSpot(id, k)
                    If spot.Length == 3
                        Form xMarker = Game.GetFormFromFile(0x0000003B, "Skyrim.esm")
                        If xMarker != None
                            pin = anchor.PlaceAtMe(xMarker, 1, false, false)
                        EndIf
                        If pin != None
                            pin.SetPosition(spot[0], spot[1], spot[2] + 8.0)
                            at = pin
                        EndIf
                    EndIf
                    Actor lies = None
                    If IntelEngine.ArcForm(id, "cluebase" + k) != requested
                        ; Another update filled the slot or the story ended while the ground was being found.
                    ElseIf person != None
                        ; Their own body, brought back into the world at the spot and killed once it is in the game
                        ; (killed a moment sooner, a body was there and could not be seen: played 2026-11-19).
                        If StagedForClue(person, id, k) && person.IsDisabled() && IntelEngine.ArcField(id, "spared") == 0
                            person.MoveTo(at, 0.0, 0.0, 0.0, false)
                            person.Enable()
                            lies = person
                        EndIf
                    Else
                        lies = at.PlaceAtMe(base, 1, false, false) as Actor
                    EndIf
                    If pin != None
                        pin.Delete()
                    EndIf
                    Bool accepted = false
                    If PrepareClue(id, k, requested, lies, person == None)
                        ; The DLL checks again and takes the activation block only on acceptance.
                        IntelEngine.ArcCluePlaced(id, k, lies)
                        accepted = IntelEngine.ArcForm(id, "clue" + k) == lies
                    ElseIf IntelEngine.ArcForm(id, "cluebase" + k) == requested
                        IntelEngine.ArcCluePlaced(id, k, None)
                    EndIf
                    If accepted
                        ; The name the story gives the dead one, so that the crosshair and the window say who lies there
                        ; (one of the town keeps their own).
                        String named = IntelEngine.ArcText(id, "cluename" + k)
                        If named != "" && person == None && !(requested as Actor)
                            IntelEngine_Speech.CallThem(lies, named)
                        EndIf
                        Core().DebugMsg("Arcs: #" + id + " " + lies.GetDisplayName() + " lies dead outside the place, to be looked at")
                    ElseIf lies && person == None && !lies.IsDeleted()
                        ; Only the disposable actor spawned in this invocation. Never touch an old save's
                        ; actor, a named victim, or the replacement another stack may already have placed.
                        IntelEngine_Core c = Core()
                        If c && !c.RemoveUnloaded(lies)
                            lies.SetAlpha(0.0, false)
                            c.StepOut(lies)
                        EndIf
                    EndIf
                EndIf
            EndIf
        EndIf
        k += 1
    EndWhile
EndFunction

; ----------------------------------------------------------------------------------------------- thanks and experience

String Function SkillOf(Int index)
    {The game's own name of a skill (ActorValueInfo), by the DLL's index (Rewards.h, kSkills).}
    If index == 0
        Return "OneHanded"
    ElseIf index == 1
        Return "TwoHanded"
    ElseIf index == 2
        Return "Marksman"
    ElseIf index == 3
        Return "Block"
    ElseIf index == 4
        Return "Smithing"
    ElseIf index == 5
        Return "HeavyArmor"
    ElseIf index == 6
        Return "LightArmor"
    ElseIf index == 7
        Return "Pickpocket"
    ElseIf index == 8
        Return "Lockpicking"
    ElseIf index == 9
        Return "Sneak"
    ElseIf index == 10
        Return "Alchemy"
    ElseIf index == 11
        Return "Speechcraft"
    ElseIf index == 12
        Return "Alteration"
    ElseIf index == 13
        Return "Conjuration"
    ElseIf index == 14
        Return "Destruction"
    ElseIf index == 15
        Return "Illusion"
    ElseIf index == 16
        Return "Restoration"
    ElseIf index == 17
        Return "Enchanting"
    EndIf
    Return ""
EndFunction

String Function FightingSkill()
    {The skill the player fights with right now: by what is in their right hand (a blade, a great weapon, a bow, a
    spell's school), else the best of the fighting skills.}
    Actor player = Game.GetPlayer()
    Int held = player.GetEquippedItemType(1)
    If held >= 1 && held <= 4
        Return "OneHanded"
    ElseIf held == 5 || held == 6
        Return "TwoHanded"
    ElseIf held == 7 || held == 12
        Return "Marksman"
    ElseIf held == 9
        Spell cast = player.GetEquippedSpell(1)
        If cast != None && cast.GetNumEffects() > 0
            String school = cast.GetNthEffectMagicEffect(0).GetAssociatedSkill()
            If school == "Destruction" || school == "Conjuration" || school == "Illusion" || school == "Alteration" || school == "Restoration"
                Return school
            EndIf
        EndIf
    EndIf
    String best = "OneHanded"
    Float most = player.GetBaseActorValue("OneHanded")
    If player.GetBaseActorValue("TwoHanded") > most
        best = "TwoHanded"
        most = player.GetBaseActorValue("TwoHanded")
    EndIf
    If player.GetBaseActorValue("Marksman") > most
        best = "Marksman"
        most = player.GetBaseActorValue("Marksman")
    EndIf
    If player.GetBaseActorValue("Destruction") > most
        best = "Destruction"
        most = player.GetBaseActorValue("Destruction")
    EndIf
    If player.GetBaseActorValue("Conjuration") > most
        best = "Conjuration"
    EndIf
    Return best
EndFunction

String Function Learn(String skill, Float part)
    {The player gains this part of what the skill's next level takes, as the game itself counts experience (a level
    gained shows as it always does). Returns the skill's name as the game shows it, "" when nothing was given.}
    If skill == "" || part <= 0.0
        Return ""
    EndIf
    ActorValueInfo info = ActorValueInfo.GetActorValueInfoByName(skill)
    If info == None || !info.IsSkill()
        Return ""
    EndIf
    Int level = Game.GetPlayer().GetBaseActorValue(skill) as Int
    If level >= 100
        Return ""   ; nothing left to learn there
    EndIf
    Float needed = info.GetExperienceForLevel(level)
    If needed <= 0.0
        Return ""
    EndIf
    ; The game takes what it is handed as so much use of the skill: times the skill's own use factor, plus its offset
    ; (Speech 0.36: half a level handed over plainly arrived as less than a fifth of one, measured 2026-12-03). So
    ; the part of a level wanted is turned back into use.
    Float give = needed * part
    Float factor = info.GetSkillUseMult()
    If factor > 0.0
        give = (give - info.GetSkillOffsetMult()) / factor
    EndIf
    If give <= 0.0
        Return ""
    EndIf
    info.AddSkillExperience(give)
    Return info.GetName()
EndFunction

Bool Function PaidFromAfar(Int id, Actor payer, Int gold)
    {4.3: a companion brought them what they had asked the player for, and the player is elsewhere. What they give for it
    goes back with that companion, the gold and what comes on top; with nobody on the way back it is sent after the
    player. What both remember of it is written as it was. False: the player is there, or brought it: as ever.}
    Int owed = gold - IntelEngine.ArcField(id, "paid")   ; (what they already gave the player themselves is not paid twice)
    If owed < 0
        owed = 0
    EndIf
    Int kind = IntelEngine.ArcField(id, "reward")
    Int thanks = 0
    If kind > 0
        thanks = kind * 100 + IntelEngine.ArcField(id, "rewardwhat")
    EndIf
    Actor purse = IntelEngine_Speech.RewardCarrier(id, true, payer, owed, thanks)
    If purse == None && !IntelEngine_Speech.PaidApart(id, true, payer)
        Return false
    EndIf
    Actor player = Game.GetPlayer()
    String who = payer.GetDisplayName()
    String told = ""
    If purse == None
        If owed > 0
            player.AddItem(Game.GetFormFromFile(0x0000000F, "Skyrim.esm"), owed, true)
            Core().NotifyPlayer(who + " has sent you " + owed + " septims.")
            told = who + " sent " + player.GetDisplayName() + " the " + owed + " septims promised."
        EndIf
        ThankWith(kind, IntelEngine.ArcField(id, "rewardwhat"), payer, "Arcs: #" + id, None, true)
    Else
        String carrier = purse.GetDisplayName()
        If owed > 0
            Core().NotifyPlayer(who + " gave " + carrier + " " + owed + " septims for you.")
            told = who + " gave " + carrier + " the " + owed + " septims promised to " + player.GetDisplayName() + ", and " + carrier + " took them along."
        ElseIf gold > 0
            told = who + " had already paid " + player.GetDisplayName() + " the " + gold + " septims promised when " + carrier + " came with it."
        EndIf
        If thanks > 0
            If told != ""
                told = told + " "
            EndIf
            told = told + who + " gave " + carrier + " something for " + player.GetDisplayName() + " as thanks."
        EndIf
    EndIf
    If told != ""
        IntelEngine_Speech.RememberApart(payer, told)
        If purse != None
            IntelEngine_Speech.RememberApart(purse, told)
        EndIf
    EndIf
    Return true
EndFunction

Function GiveThanks(Int id, Actor giver)
    {What the one who asked gives besides the gold (the DLL dealt it when the story was written: IntelEngine Rewards.h):
    a lesson in their craft, or goods of their trade from the game's own lists.}
    ThankWith(IntelEngine.ArcField(id, "reward"), IntelEngine.ArcField(id, "rewardwhat"), giver, "Arcs: #" + id)
EndFunction

Function ThankWith(Int kind, Int what, Actor giver, String tag, Actor bearer = None, Bool sent = false)
    {A lesson (kind 1: the skill's index + 1) or goods of a trade (kind 2: which), from the giver's hands. A story's
    thanks and those of the mod's own quests (IntelEngine_Quests) are given here. 4.3: brought along by a companion
    (bearer) or sent after the player (sent), it is notes on their craft, and nobody met anybody.}
    If kind <= 0 || what <= 0 || giver == None || (giver.IsDead() && bearer == None && !sent)
        Return
    EndIf
    Actor player = Game.GetPlayer()
    If kind == 1
        String learned = Learn(SkillOf(what - 1), 0.5)
        If learned != "" && bearer != None
            Core().NotifyPlayer(bearer.GetDisplayName() + " brought you notes on " + giver.GetDisplayName() + "'s craft (" + learned + ").")
        ElseIf learned != "" && sent
            Core().NotifyPlayer(giver.GetDisplayName() + " has sent you notes on their craft (" + learned + ").")
        ElseIf learned != ""
            Core().NotifyPlayer(giver.GetDisplayName() + " showed you something of their craft (" + learned + ").")
            Core().SendTaskNarration(giver, "took the time to show " + player.GetDisplayName() + " something of their craft, as thanks", player)
        EndIf
        Core().DebugMsg(tag + " " + giver.GetDisplayName() + " gives a lesson in " + SkillOf(what - 1) + " (" + learned + ")")
    ElseIf kind == 2
        ; The game's own lists (Skyrim.esm): LItemPotionAll, LItemScroll50Skill, LItemJewelryAll, LItemArrowsAll,
        ; LItemFoodInnCommon, LItemGems, LItemPotionRestoreHealth.
        Int list = 0
        Int count = 1
        If what == 1
            list = 0x000E3E99
            count = 2
        ElseIf what == 2
            list = 0x000A44C9
            count = 2
        ElseIf what == 3
            list = 0x000876A5
        ElseIf what == 4
            list = 0x00068839
            count = 3
        ElseIf what == 5
            list = 0x00098E5F
            count = 3
        ElseIf what == 6
            list = 0x00068525
        ElseIf what == 7
            list = 0x0003A16A
            count = 2
        EndIf
        Form goods = None
        If list != 0
            goods = Game.GetFormFromFile(list, "Skyrim.esm")
        EndIf
        If goods != None
            player.AddItem(goods, count, false)
            If bearer != None
                Core().NotifyPlayer(bearer.GetDisplayName() + " brought you something of " + giver.GetDisplayName() + "'s trade.")
            ElseIf sent
                Core().NotifyPlayer(giver.GetDisplayName() + " has sent you something of their trade.")
            Else
                Core().NotifyPlayer(giver.GetDisplayName() + " gave you something of their trade.")
                Core().SendTaskNarration(giver, "gave " + player.GetDisplayName() + " something of their own trade, as thanks", player)
            EndIf
        EndIf
        Core().DebugMsg(tag + " " + giver.GetDisplayName() + " gives goods of their trade (" + what + ")")
    EndIf
EndFunction

Function GiveExperience(Int id)
    {What the player learned by living a story through (the DLL counts the steps they really did: "11=32;254=25", a
    skill's index and hundredths of a level; 254 is the skill they fight with).}
    LearnFrom(IntelEngine.ArcText(id, "xp"), "Arcs: #" + id)
EndFunction

Function LearnFrom(String told, String tag)
    {"11=32;254=25": a skill's index and hundredths of a level. A story's experience and that of the mod's own quests.}
    If told == ""
        Return
    EndIf
    String[] shares = StringUtil.Split(told, ";")
    String names = ""
    Int i = 0
    While i < shares.Length
        String[] pair = StringUtil.Split(shares[i], "=")
        If pair.Length == 2
            Int index = pair[0] as Int
            String skill = SkillOf(index)
            If index == 254
                skill = FightingSkill()
            EndIf
            Float part = (pair[1] as Int) as Float
            String learned = Learn(skill, part / 100.0)
            If learned != ""
                If names != ""
                    names += ", "
                EndIf
                names += learned
            EndIf
        EndIf
        i += 1
    EndWhile
    If names != ""
        Core().NotifyPlayer("What you did taught you something: " + names + ".")
    EndIf
    Core().DebugMsg(tag + " experience: " + told + " -> " + names)
EndFunction

Function GiveRemedy(Int id, Int site, Actor giver)
    {The player named rightly what killed someone: the one who heard it gives what they have against what lives in
    that place (the DLL knows what that is: the game's own potions and scrolls). Two of it, into the player's hands,
    and the giver knows they gave it.}
    Form remedy = IntelEngine.ArcForm(id, "remedy" + site)
    If remedy == None || giver == None || giver.IsDead()
        Return
    EndIf
    Actor player = Game.GetPlayer()
    player.AddItem(remedy, 2, true)
    Core().NotifyPlayer(giver.GetDisplayName() + " gave you " + remedy.GetName() + " (2).")
    Core().SendTaskNarration(giver, "hands " + player.GetDisplayName() + " two of " + remedy.GetName() + ", all they have against what did it", player)
    Core().DebugMsg("Arcs: #" + id + " " + giver.GetDisplayName() + " gives the player " + remedy.GetName() + " (named rightly what did it)")
EndFunction

Float SpiritTouchedAt = 0.0

Function TendSpirit(Int id)
    {What walks by night outside a place of a story. The DLL says when there is something to do: it is night and that
    ground is in the game (then "spiritbase" names whose shade to put there), or the sky has grown light while it is
    out. Put by the place's marker, or a little way behind the player when that spot is in plain view close by, and
    fading in either way: it is a shade. It is on nobody's side and starts no fight; the player's hand on it is the
    story's (the DLL hears it, OnArcSpirit). At first light it fades, unless it is fighting.}
    Actor player = Game.GetPlayer()
    Actor shade = IntelEngine.ArcForm(id, "spirit") as Actor
    Form base = IntelEngine.ArcForm(id, "spiritbase")
    If shade == None && base != None
        ObjectReference anchor = IntelEngine.ArcForm(id, "spiritanchor") as ObjectReference
        If anchor == None
            Return
        EndIf
        Cell there = anchor.GetParentCell()
        If there == None || !there.IsAttached()
            Return
        EndIf
        shade = anchor.PlaceAtMe(base, 1, true, true) as Actor
        If shade == None
            Return
        EndIf
        If player.GetDistance(anchor) < 1500.0 && player.HasLOS(anchor)
            Float behind = player.GetAngleZ() + 180.0
            shade.MoveTo(player, 900.0 * Math.Sin(behind), 900.0 * Math.Cos(behind), 0.0, false)
        EndIf
        shade.RemoveFromAllFactions()
        shade.SetActorValue("Aggression", 0)
        shade.SetActorValue("Confidence", 4)
        shade.SetActorValue("Assistance", 0)
        shade.BlockActivation(true)
        String named = IntelEngine.ArcText(id, "spiritname")
        IntelEngine_Speech.CallThem(shade, named)
        ; The story's mark: only what carries it is ever taken out of the game as this story's shade (ShadeGoes).
        StorageUtil.SetIntValue(shade, "Intel_ArcShade", id)
        shade.Enable(true)
        IntelEngine.ArcSpiritOut(id, shade)
        Core().DebugMsg("Arcs: #" + id + " " + shade.GetDisplayName() + " walks outside " + IntelEngine.ArcText(id, "spiritplace") + " tonight")
    ElseIf shade != None && base == None
        Float day = Utility.GetCurrentGameTime()
        Float hour = (day - Math.Floor(day)) * 24.0
        If hour >= 5.0 && hour < 21.0 && !shade.IsDead() && !shade.IsInCombat()
            ShadeGoes(id, shade)
            IntelEngine.ArcSpiritGone(id, 0)
            Core().DebugMsg("Arcs: #" + id + " what walked there fades with the light")
        EndIf
    EndIf
EndFunction

Event OnAimLook(String eventName, String unused, Float number, Form sender)
    {Somebody who has something of their own in hand (OwnAims.h) keeps an eye on somebody else, near the player: they look, and
    the player can see at whom. Nobody walks for it, and nothing is said. Whoever is in a scene meanwhile, or was given
    something else to look at, is left as they are: only this look is taken back.}
    Actor watcher = sender as Actor
    Int look = number as Int
    Actor other = IntelEngine_Speech.AimLooksAt(watcher, look)
    If !watcher || !other
        Return
    EndIf
    If watcher.Is3DLoaded() && other.Is3DLoaded() && !watcher.IsDead() && !watcher.IsInCombat() && !watcher.IsInDialogueWithPlayer() && !IntelEngine.IsNPCSpeechPending(watcher) && StorageUtil.GetFormValue(watcher, "Intel_SocHoldOther") == None
        watcher.SetLookAt(other)
        Utility.Wait(7.0)
        If watcher.Is3DLoaded() && StorageUtil.GetFormValue(watcher, "Intel_SocHoldOther") == None && IntelEngine_Speech.AimLookOver(watcher, other, look)
            watcher.ClearLookAt()
        EndIf
    EndIf
EndEvent

Event OnArcSpirit(String eventName, String strArg, Float numArg, Form sender)
    {The player reached out to what walks by night (their hand on it; the DLL hears it, ArcBridge::Activated). With
    what it wants in their pack it is laid to rest: the thing goes with it, it says its last words, and it is gone.
    Without, their hand passes through it, and it answers that in its own way (not more than once in a while).}
    Int id = numArg as Int
    Actor shade = sender as Actor
    Actor player = Game.GetPlayer()
    ; Only the shade this story made (TendSpirit): laying it to rest takes it out of the game (ShadeGoes).
    If shade == None || shade.IsDead() || IntelEngine.ArcForm(id, "spirit") != shade
        Return
    EndIf
    If strArg == "offer"
        ; 4.3: the two have talked, and what it wants is in the player's pack: the player is asked, as with the living (OfferGive).
        ; Their yes is the hand held out to it.
        If Asking
            Return
        EndIf
        Asking = true
        Int node = IntelEngine.ArcField(id, "node")
        Quests().WaitForSilence(shade, 15.0)
        String choice = ""
        If !shade.IsDead() && !shade.IsInCombat() && IntelEngine.ArcForm(id, "spirit") == shade && StillAsked(id, node)
            choice = Core().ShowChoice(shade.GetDisplayName(), "Hand over", IntelEngine.ArcText(id, "give"), "Hand it over", "Not yet", "", 0.0, shade)
        EndIf
        Asking = false
        If choice != "Hand it over" || !StillAsked(id, node) || shade.IsDead() || IntelEngine.ArcForm(id, "spirit") != shade
            Return
        EndIf
        strArg = "rest"
    EndIf
    If strArg == "rest"
        String thing = IntelEngine.ArcText(id, "spiritwants")
        If !IntelEngine.ArcSpiritRest(id)
            Return
        EndIf
        Core().DebugMsg("Arcs: #" + id + " " + shade.GetDisplayName() + " is laid to rest")
        Core().SendTaskNarration(shade, "is given " + thing + " by " + player.GetDisplayName() + ", the one thing that held them here, and can rest at last; they say their last words to the living before they are gone", player)
        Utility.Wait(2.0)
        Quests().WaitForTheirSay(shade, 30.0)
        ShadeGoes(id, shade)
        IntelEngine.ArcSpiritGone(id, 3)
    Else
        Float now = Utility.GetCurrentRealTime()
        If now - SpiritTouchedAt < 20.0 && now >= SpiritTouchedAt
            Return
        EndIf
        SpiritTouchedAt = now
        Core().SendTaskNarration(shade, "is reached for by " + player.GetDisplayName() + ", whose hand passes through them like cold mist", player)
    EndIf
EndEvent

Function ReleaseSpirit(Int id)
    {A story is over: nothing of it walks any more. What was struck down lies where it fell, as the game leaves its
    dead.}
    Actor shade = IntelEngine.ArcForm(id, "spirit") as Actor
    If shade != None
        If !shade.IsDead()
            ShadeGoes(id, shade)
        EndIf
        IntelEngine.ArcSpiritGone(id, 0)
    EndIf
EndFunction

Function ShadeGoes(Int id, Actor shade)
    {A shade is gone: it fades with the light, is laid to rest, or its story is over. It fades out where it stands,
    as it always did, but it is no longer switched off and deleted there: the game holds its body, and that is what
    crashed the game on a big mod list (Core, "People the mod made"). The fade is the game's own, with the game's own
    wait (its fading ghosts go by SetAlpha and two and a half seconds: DLC1FadingGhostScript.FadeOut); not shown any
    more, the shade steps out of the loaded ground the game's own way (Core.StepOut) and is taken away once its body
    is out of the game. Not in the game at all (the player is elsewhere): gone at once.
    Only the shade this story made: the story keeps it by its id, which the game hands out again once a body is gone
    (one struck down leaves its remains, and the story still names it), and Core deletes whoever it is given. So it
    has to carry the story's mark (TendSpirit), or, made before shades carried one, the story's name for it.}
    IntelEngine_Core c = Core()
    If c == None || shade == None
        Return
    EndIf
    Int mark = StorageUtil.GetIntValue(shade, "Intel_ArcShade", 0)
    Bool ours = mark == id
    If !ours && mark == 0
        String named = IntelEngine.ArcText(id, "spiritname")
        ours = named != "" && shade.GetDisplayName() == named
    EndIf
    If !ours
        c.DebugMsg("Arcs: #" + id + " " + shade + " is not the shade this story made - left alone")
        Return
    EndIf
    If c.RemoveUnloaded(shade)
        Return
    EndIf
    shade.SetAlpha(0.0, true)
    Utility.Wait(2.5)
    c.StepOut(shade)
EndFunction

Function ReleaseClues(Int id)
    {A story is over: what it left to be looked at is an ordinary body again, whether anyone looked or not.}
    Int k = 0
    While k < 3
        ObjectReference lies = IntelEngine.ArcForm(id, "clue" + k) as ObjectReference
        If lies != None
            lies.BlockActivation(false)
        EndIf
        k += 1
    EndWhile
EndFunction

Faction Function PrisonerFaction()
    Return Game.GetFormFromFile(0x000AA784, "Skyrim.esm") as Faction
EndFunction

Function TakeTheDead(Int id)
    {A hunt whose dead is one of the story's own people (the user, 2026-12-08: "the real NPC has to die, not a fake";
    "Stories may kill real people"): as the asker sets out they leave the world where nobody sees it, and their body
    lies outside the place once that ground is in the game (PlaceClues). Given up before anyone heard of it, they come
    back alive (WatchTheDead).}
    Int k = 0
    While k < 3
        Actor who = IntelEngine.ArcForm(id, "cluedead" + k) as Actor
        If who != None && !who.IsDead() && StorageUtil.GetIntValue(who, "Intel_ArcDead", 0) != id
            StorageUtil.SetIntValue(who, "Intel_ArcDead", id)
            StorageUtil.SetIntValue(who, "Intel_ArcDeadClue", k)
            StorageUtil.SetIntValue(who, "Intel_ArcDeadAt", DEAD_TOTAKE)
            StorageUtil.FormListAdd(self, "Intel_ArcDead", who, false)
        EndIf
        k += 1
    EndWhile
    WatchTheDead()
EndFunction

Bool Function TheDeadGone(Int id)
    {True when nobody of the story is to be found dead, or they are out of the world by now. False: they stand alive
    where the player may see them, and the asker's word that they were found dead would be a lie in plain sight.}
    TakeTheDead(id)
    Int k = 0
    While k < 3
        Actor who = IntelEngine.ArcForm(id, "cluedead" + k) as Actor
        If who != None && !who.IsDead() && StorageUtil.GetIntValue(who, "Intel_ArcDeadAt", DEAD_TOTAKE) < DEAD_AWAY
            Return false
        EndIf
        k += 1
    EndWhile
    Return true
EndFunction

Function TheDeadAreTold(Int id)
    {The asker has made their request to the player (OnAskerArrived): the player has heard that these people were
    found dead. A story that is dropped or runs out after that leaves them dead; one that never got this far gives
    them back alive (WatchTheDead).}
    Int k = 0
    While k < 3
        Actor who = IntelEngine.ArcForm(id, "cluedead" + k) as Actor
        If who != None && StorageUtil.GetIntValue(who, "Intel_ArcDead", 0) == id
            StorageUtil.SetIntValue(who, "Intel_ArcDeadTold", id)
            IntelEngine_Speech.ArcDeathTold(id)
        EndIf
        k += 1
    EndWhile
EndFunction

Function WatchTheDead()
    {Every look: the story's own dead are moved on by what is true now (as the captives are).}
    Int i = StorageUtil.FormListCount(self, "Intel_ArcDead") - 1
    While i >= 0
        Actor who = StorageUtil.FormListGet(self, "Intel_ArcDead", i) as Actor
        If who == None
            StorageUtil.FormListRemoveAt(self, "Intel_ArcDead", i)
        ElseIf who.IsDead()
            ForgetDead(who, i)   ; laid out by the place, or died some other way: nothing more to do
        Else
            Int id = StorageUtil.GetIntValue(who, "Intel_ArcDead", 0)
            Int k = StorageUtil.GetIntValue(who, "Intel_ArcDeadClue", 0)
            Int at = StorageUtil.GetIntValue(who, "Intel_ArcDeadAt", DEAD_TOTAKE)
            Int phase = IntelEngine.ArcField(id, "phase")   ; -1 gone from the book, 0 planned, 1 open, 2 ended
            Bool live = phase == PHASE_PLANNED || phase == PHASE_OPEN
            ObjectReference anchor = IntelEngine.ArcForm(id, "clueanchor" + k) as ObjectReference
            If at == DEAD_TOTAKE
                If !live || IntelEngine.ArcField(id, "spared") == 1
                    ForgetDead(who, i)   ; never taken: nothing to undo
                ElseIf !who.Is3DLoaded()
                    ; Out of the world only while the game does not hold their body (as for a captive: switching off
                    ; a body the game holds is what crashed big mod lists).
                    who.Disable()
                    StorageUtil.SetIntValue(who, "Intel_ArcDeadAt", DEAD_AWAY)
                    Core().DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " is gone from the world, to be found dead by the place")
                ElseIf Unseen(who) && anchor != None && !Core().GroundInGame(anchor)
                    ; Far off and out of view: the game's own way out of the loaded ground, as through any door.
                    who.MoveTo(anchor, 120.0, 60.0, 0.0)
                EndIf
            ElseIf at == DEAD_AWAY && !live && !who.IsDisabled()
                ; A staged person who survived placement is already back. Never move or kill them
                ; again during finalization, even if they have since left the loaded area.
                ForgetDead(who, i)
            ElseIf at == DEAD_AWAY && !live && !who.Is3DLoaded()
                ; Only where the ground is not in the game now: nobody appears, or falls dead, before the player's
                ; eyes. Otherwise it waits for a later look.
                ; Never told to the player: the story is gone from the book, or it was dropped or ran out before its
                ; asker had made their request (ending Lapsed, and no mark of the request: TheDeadAreTold). A dropped
                ; or lapsed story has phase 2 and ending 17, never a phase below 0: the phase alone was asked here,
                ; and a hunt that ran out before anyone heard of it had its person laid out dead for nothing.
                ; Told, but ended quietly by the player (W3): it never happened, and they live.
                Bool untold = phase < 0 || (IntelEngine.ArcField(id, "ending") == ENDING_LAPSED \
                    && (StorageUtil.GetIntValue(who, "Intel_ArcDeadTold", 0) != id || IntelEngine.ArcField(id, "undone") == 1))
                ; (Told, but "Stories may kill real people" is off by now: they come back alive as well.)
                If untold || IntelEngine.ArcField(id, "spared") == 1
                    ; Given up before anyone heard of it: back where the game keeps them, alive.
                    who.MoveToMyEditorLocation()   ; (still out of the world: moved, not shown)
                    If !Core().GroundInGame(who)
                        who.Enable()
                        Core().DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " does not die for a story: back where they live")
                        ForgetDead(who, i)
                    EndIf
                ElseIf anchor == None
                    ; Said to be dead, and the place has no ground to lie on: dead where the game keeps them (left
                    ; out of the world alive, they were gone for good and dead for nobody).
                    who.MoveToMyEditorLocation()
                    If !Core().GroundInGame(who)
                        who.Enable()
                        who.Kill()
                        Core().DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " lies dead where they lived (the place has no ground for them)")
                        ForgetDead(who, i)
                    EndIf
                ElseIf !Core().GroundInGame(anchor)
                    ; The story is over and the body was never laid out: it lies by the place all the same.
                    who.MoveTo(anchor, 120.0, 60.0, 0.0)
                    who.Enable()
                    who.Kill()
                    Core().DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " lies dead by the place")
                    ForgetDead(who, i)
                EndIf
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

Function ForgetDead(Actor who, Int i)
    StorageUtil.UnsetIntValue(who, "Intel_ArcDead")
    StorageUtil.UnsetIntValue(who, "Intel_ArcDeadClue")
    StorageUtil.UnsetIntValue(who, "Intel_ArcDeadAt")
    StorageUtil.UnsetIntValue(who, "Intel_ArcDeadTold")
    StorageUtil.FormListRemoveAt(self, "Intel_ArcDead", i)
EndFunction

Function TakeCaptive(Int id)
    {The story's asker is on the way: whoever is held in it leaves the game now, where nobody sees it.}
    Actor who = IntelEngine.ArcForm(id, "captive") as Actor
    If who == None || who.IsDead() || StorageUtil.GetIntValue(who, "Intel_ArcCaptive", 0) == id
        Return
    EndIf
    StorageUtil.SetIntValue(who, "Intel_ArcCaptive", id)
    StorageUtil.SetIntValue(who, "Intel_ArcCaptiveAt", CAPTIVE_TOTAKE)
    StorageUtil.FormListAdd(self, "Intel_ArcCaptives", who, false)
    WatchCaptives()
EndFunction

Bool Function CaptiveGone(Int id)
    {True when nobody is held in this story, or the one held is out of the game by now. False: they stand where the
    player may see them, and the asker's word that they were taken would be a lie in plain sight.}
    Actor who = IntelEngine.ArcForm(id, "captive") as Actor
    If who == None
        Return true
    EndIf
    TakeCaptive(id)
    Return StorageUtil.GetIntValue(who, "Intel_ArcCaptiveAt", CAPTIVE_TOTAKE) >= CAPTIVE_AWAY
EndFunction

Function PlaceCaptive(Int id)
    {The heart of the place is in the game (the player has come that far): the one held there is put beside it, bound,
    out of the player's view where that can be helped.}
    Actor who = IntelEngine.ArcForm(id, "captive") as Actor
    If who == None || who.IsDead() || StorageUtil.GetIntValue(who, "Intel_ArcCaptive", 0) != id
        Return
    EndIf
    If StorageUtil.GetIntValue(who, "Intel_ArcCaptiveAt", CAPTIVE_TOTAKE) != CAPTIVE_AWAY
        Return
    EndIf
    ObjectReference anchor = IntelEngine.ArcForm(id, "captiveanchor") as ObjectReference
    If anchor == None
        Return
    EndIf
    Cell there = anchor.GetParentCell()
    If there == None || !there.IsAttached()
        Return
    EndIf
    Actor player = Game.GetPlayer()
    If there == player.GetParentCell() && player.GetDistance(anchor) < 1500.0 && player.HasLOS(anchor) && CaptiveTries < 8
        CaptiveTries += 1
        Return
    EndIf
    CaptiveTries = 0
    ; A prisoner of the place before they stand in it: put there first and made one a moment later, the bandits
    ; beside them had already drawn on a stranger, and went on striking after the faction was set (played at White
    ; River Watch, 2026-11-19: two of them had him at half his health within twenty seconds).
    HoldCaptive(who)
    who.MoveTo(anchor, 110.0, 80.0, 0.0)
    who.Enable()
    who.SetRestrained(true)
    BindCaptive(who)
    StorageUtil.SetIntValue(who, "Intel_ArcCaptiveAt", CAPTIVE_BOUND)
    IntelEngine.ArcCaptive(id, CAPTIVE_BOUND)
    Core().DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " is held at the heart of " + IntelEngine.ArcText(id, "captiveplace"))
EndFunction

Function HoldCaptive(Actor who)
    {Bound, safe from the people of the place, and not able to die while the story has them.}
    ActorBase base = who.GetActorBase()
    If StorageUtil.GetIntValue(who, "Intel_ArcCaptiveEss", -1) < 0
        StorageUtil.SetIntValue(who, "Intel_ArcCaptiveEss", base.IsEssential() as Int)
    EndIf
    base.SetEssential(true)
    Faction prisoners = PrisonerFaction()
    If prisoners != None && StorageUtil.GetIntValue(who, "Intel_ArcCaptiveFac", -1) < 0
        StorageUtil.SetIntValue(who, "Intel_ArcCaptiveFac", who.IsInFaction(prisoners) as Int)
        who.AddToFaction(prisoners)
    EndIf
    who.StopCombat()
    who.SetRestrained(true)
    ; The player's hand on them cuts them loose (the DLL hears the activation): the game's own answer to it (its
    ; dialogue menu) stays away meanwhile. The crosshair says "Cut loose" on them where it would say "Talk": the
    ; DLL's doing (ArcBridge.cpp, NpcActivateText), since a script cannot change that word.
    who.BlockActivation(true)
    who.EvaluatePackage()
    BindCaptive(who)
EndFunction

Function BindCaptive(Actor who)
    {On their knees, hands bound: the game's own pose for a prisoner. Asked for whenever they come into the game anew
    (a pose is not kept across a load or a change of cell).}
    If who.Is3DLoaded()
        Debug.SendAnimationEvent(who, "IdleBoundKneesStart")
        StorageUtil.SetFloatValue(who, "Intel_ArcCaptiveBound", Utility.GetCurrentRealTime())
    EndIf
EndFunction

Function UnholdCaptive(Actor who, Bool keepSafe)
    {The bonds come off. keepSafe: still the place's prisoner in its people's eyes and still not able to die (walking
    out with the player); else everything the story put on them is taken off.}
    who.SetRestrained(false)
    who.BlockActivation(false)
    If who.Is3DLoaded()
        Debug.SendAnimationEvent(who, "IdleForceDefaultState")
    EndIf
    StorageUtil.UnsetFloatValue(who, "Intel_ArcCaptiveBound")
    If !keepSafe
        Faction prisoners = PrisonerFaction()
        If prisoners != None && StorageUtil.GetIntValue(who, "Intel_ArcCaptiveFac", -1) == 0
            who.RemoveFromFaction(prisoners)
        EndIf
        StorageUtil.UnsetIntValue(who, "Intel_ArcCaptiveFac")
        Int was = StorageUtil.GetIntValue(who, "Intel_ArcCaptiveEss", -1)
        If was == 0
            who.GetActorBase().SetEssential(false)
        EndIf
        StorageUtil.UnsetIntValue(who, "Intel_ArcCaptiveEss")
    EndIf
    who.EvaluatePackage()
EndFunction

Function ForgetCaptive(Actor who, Int i)
    StorageUtil.UnsetIntValue(who, "Intel_ArcCaptive")
    StorageUtil.UnsetIntValue(who, "Intel_ArcCaptiveAt")
    StorageUtil.UnsetFloatValue(who, "Intel_ArcCaptiveFreed")
    StorageUtil.FormListRemoveAt(self, "Intel_ArcCaptives", i)
EndFunction

Function WatchCaptives()
    {Every look: whoever a story holds is moved on by what is true now. A story that ended, was turned down or never
    came lets go of them, and they are home again without anyone seeing how.}
    Int i = StorageUtil.FormListCount(self, "Intel_ArcCaptives") - 1
    Actor player = Game.GetPlayer()
    While i >= 0
        Actor who = StorageUtil.FormListGet(self, "Intel_ArcCaptives", i) as Actor
        If who == None
            StorageUtil.FormListRemoveAt(self, "Intel_ArcCaptives", i)
        ElseIf who.IsDead()
            who.BlockActivation(false)
            ForgetCaptive(who, i)
        Else
            Int id = StorageUtil.GetIntValue(who, "Intel_ArcCaptive", 0)
            Int at = StorageUtil.GetIntValue(who, "Intel_ArcCaptiveAt", CAPTIVE_TOTAKE)
            Int phase = IntelEngine.ArcField(id, "phase")   ; -1 dropped, 0 planned, 1 open, 2 ended
            Bool live = phase == PHASE_PLANNED || phase == PHASE_OPEN
            If at == CAPTIVE_TOTAKE
                If !live
                    ForgetCaptive(who, i)   ; never taken: nothing to undo
                ElseIf !who.Is3DLoaded()
                    ; Switched off only when the game does not hold their body. (Unseen() alone used to do: from
                    ; 3,000 units and out of view they were switched off as they stood, which is what crashed the
                    ; game on a big mod list: Core, "People the mod made".)
                    who.Disable()
                    StorageUtil.SetIntValue(who, "Intel_ArcCaptiveAt", CAPTIVE_AWAY)
                    IntelEngine.ArcCaptive(id, CAPTIVE_AWAY)
                    Core().DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " has been taken (away from the game)")
                ElseIf Unseen(who)
                    ; Far off and out of view, but their body is in the game: they go to where they will be held,
                    ; the game's own way out of the loaded ground (MoveTo, as through any door), when that ground
                    ; is not in the game. The next look finds their body gone and switches them off. Nowhere to
                    ; go yet: they are taken once they or the player have left.
                    ObjectReference held = IntelEngine.ArcForm(id, "captiveanchor") as ObjectReference
                    If held != None && !Core().GroundInGame(held)
                        who.MoveTo(held, 110.0, 80.0, 0.0)
                    EndIf
                EndIf
            ElseIf at == CAPTIVE_AWAY
                If !live
                    ; Back where the game keeps them, never appearing in front of the player.
                    who.MoveToMyEditorLocation()
                    Cell home = who.GetParentCell()
                    Bool inSight = home != None && home == player.GetParentCell() && (home.IsInterior() || who.GetDistance(player) < 4000.0)
                    If !inSight
                        who.Enable()
                        who.EvaluatePackage()
                        ForgetCaptive(who, i)
                        Core().DebugMsg("Arcs: " + who.GetDisplayName() + " is back home (the story that had them taken is over)")
                    EndIf
                EndIf
            ElseIf at == CAPTIVE_BOUND
                If IntelEngine.ArcField(id, "captivestate") == CAPTIVE_FREED
                    ; The player has cut them loose with their own hand. Untied, and with the player from here.
                    UnholdCaptive(who, true)
                    IntelEngine_Threads t = Threads()
                    If t != None
                        t.Follow(who, true)
                    EndIf
                    StorageUtil.SetIntValue(who, "Intel_ArcCaptiveAt", CAPTIVE_FREED)
                    StorageUtil.SetFloatValue(who, "Intel_ArcCaptiveFreed", Utility.GetCurrentGameTime())
                    Core().SendTaskNarration(who, "has been found and untied by " + player.GetDisplayName() + " at " + IntelEngine.ArcText(id, "captiveplace") + ", and keeps close to " + player.GetDisplayName() + " on the way out", player)
                    Core().DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " is free and follows the player out")
                ElseIf !live
                    ; The story ended with them still held (given up, too late): they are home again, unseen.
                    If Unseen(who)
                        UnholdCaptive(who, false)
                        who.MoveToMyEditorLocation()
                        who.EvaluatePackage()
                        ForgetCaptive(who, i)
                        Core().DebugMsg("Arcs: " + who.GetDisplayName() + " is back home (the story that held them is over)")
                    EndIf
                ElseIf who.Is3DLoaded() && StorageUtil.GetFloatValue(who, "Intel_ArcCaptiveBound", -1.0) < 0.0
                    BindCaptive(who)   ; come into the game anew: the pose again
                ElseIf !who.Is3DLoaded()
                    StorageUtil.UnsetFloatValue(who, "Intel_ArcCaptiveBound")
                EndIf
            ElseIf at == CAPTIVE_FREED
                Float since = (Utility.GetCurrentGameTime() - StorageUtil.GetFloatValue(who, "Intel_ArcCaptiveFreed", 0.0)) * 24.0
                Bool talking = (IntelEngine.ArcForm(id, "who") as Actor) == who && phase == PHASE_OPEN
                If (IntelEngine.ArcField(id, "captiveout") == 1 && !talking && !player.IsInCombat()) || since > CAPTIVE_PART_HOURS || phase < 0 || IntelEngine.ArcField(id, "undone") == 1
                    ; Out under the open sky (or it has been long enough): they part here and walk home.
                    IntelEngine_Threads t = Threads()
                    If t != None
                        t.Follow(who, false)
                    EndIf
                    UnholdCaptive(who, false)
                    If who.Is3DLoaded() && who.GetDistance(player) < 2000.0 && IntelEngine.ArcField(id, "undone") != 1
                        Core().SendTaskNarration(who, "is out and safe, parts from " + player.GetDisplayName() + " here and sets off for home", player)
                    EndIf
                    If who.Is3DLoaded()
                        Quests().WalkOn(who, Core())
                    Else
                        ; The player went on without them (fast travel, a long way ahead): nobody sees them, so they are
                        ; simply home, instead of standing where they were left.
                        who.MoveToMyEditorLocation()
                        who.EvaluatePackage()
                    EndIf
                    IntelEngine.ArcCaptive(id, CAPTIVE_HOME)
                    ForgetCaptive(who, i)
                    Core().DebugMsg("Arcs: #" + id + " " + who.GetDisplayName() + " parts from the player and walks home")
                EndIf
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

; Gone from town for a while (a tale's "leave"): once nobody sees it, they are away (disabled) for a few days, then
; back where the game keeps them.

Function SendAway(Int id, Actor who)
    If who.Is3DLoaded() && who.GetDistance(Game.GetPlayer()) < 2000.0
        Core().SendTaskNarration(who, "makes ready to leave town for a while", Game.GetPlayer())
    EndIf
    StorageUtil.SetFloatValue(who, "Intel_ArcAwayUntil", Utility.GetCurrentGameTime() + AWAY_DAYS)
    StorageUtil.SetIntValue(who, "Intel_ArcAway", 0)
    StorageUtil.FormListAdd(self, "Intel_ArcAwayList", who, false)
EndFunction

Function WatchAway()
    Int i = StorageUtil.FormListCount(self, "Intel_ArcAwayList") - 1
    While i >= 0
        Actor who = StorageUtil.FormListGet(self, "Intel_ArcAwayList", i) as Actor
        If who == None || who.IsDead()
            StorageUtil.FormListRemoveAt(self, "Intel_ArcAwayList", i)
        ElseIf StorageUtil.GetIntValue(who, "Intel_ArcAway", 0) == 0
            ; Only when the game does not hold their body (they went indoors or out of the loaded ground, or the
            ; player did). Unseen() used to do: switched off as they stood from 3,000 units when out of view, which is
            ; what crashed the game on a big mod list (Core, "People the mod made"). They leave a little later now.
            If !who.Is3DLoaded()
                who.Disable()
                StorageUtil.SetIntValue(who, "Intel_ArcAway", 1)
                Core().DebugMsg("Arcs: " + who.GetDisplayName() + " has left town")
            EndIf
        ElseIf Utility.GetCurrentGameTime() >= StorageUtil.GetFloatValue(who, "Intel_ArcAwayUntil")
            ; Back where the game keeps them, but never appearing in front of the player: while the player is in that
            ; room, or near that spot outdoors, they stay away a little longer.
            who.MoveToMyEditorLocation()
            Actor player = Game.GetPlayer()
            Cell there = who.GetParentCell()
            Bool inSight = there != None && there == player.GetParentCell() && (there.IsInterior() || who.GetDistance(player) < 4000.0)
            If !inSight
                who.Enable()
                who.EvaluatePackage()
                StorageUtil.UnsetIntValue(who, "Intel_ArcAway")
                StorageUtil.UnsetFloatValue(who, "Intel_ArcAwayUntil")
                StorageUtil.FormListRemoveAt(self, "Intel_ArcAwayList", i)
                Core().DebugMsg("Arcs: " + who.GetDisplayName() + " is back in town")
            EndIf
        EndIf
        i -= 1
    EndWhile
EndFunction

; Taken by the guard: once nobody sees it happen, they are in the hold's jail for a couple of days, then let out
; where the hold lets prisoners out, and walk home.

Function Jail(Int id, Actor who)
    ObjectReference[] markers = IntelEngine_API.ArcJailMarkers(who)
    If markers == None || markers.Length != 2
        Core().DebugMsg("Arcs: #" + id + " cannot jail " + who.GetDisplayName() + " safely")
        Return
    EndIf
    ; Told only when they are here to hear it (a killer named to the asker across town is not).
    If who.Is3DLoaded() && who.GetDistance(Game.GetPlayer()) < 2000.0
        Core().SendTaskNarration(who, "is caught: " + Game.GetPlayer().GetDisplayName() + " is handing them over to the guard", Game.GetPlayer())
    EndIf
    StorageUtil.SetFormValue(who, "Intel_ArcJailAt", markers[0])
    StorageUtil.SetFormValue(who, "Intel_ArcJailOut", markers[1])
    StorageUtil.SetFloatValue(who, "Intel_ArcJailUntil", Utility.GetCurrentGameTime() + JAIL_DAYS)
    StorageUtil.SetIntValue(who, "Intel_ArcJailed", 0)
    StorageUtil.FormListAdd(self, "Intel_ArcJail", who, false)
EndFunction

Bool Function Unseen(Actor who)
    Actor player = Game.GetPlayer()
    If !who.Is3DLoaded()
        Return true
    EndIf
    Return who.GetDistance(player) > 3000.0 && !player.HasLOS(who)
EndFunction

Function WatchJailed()
    Int n = StorageUtil.FormListCount(self, "Intel_ArcJail")
    Int i = n - 1
    While i >= 0
        Actor who = StorageUtil.FormListGet(self, "Intel_ArcJail", i) as Actor
        If who == None || who.IsDead()
            StorageUtil.FormListRemoveAt(self, "Intel_ArcJail", i)
        ElseIf StorageUtil.GetIntValue(who, "Intel_ArcJailed", 0) == 0
            ObjectReference jailAt = StorageUtil.GetFormValue(who, "Intel_ArcJailAt") as ObjectReference
            If Unseen(who) && jailAt != None
                IntelEngine_Lives lives = Quest.GetQuest("IntelEngine_Lives") as IntelEngine_Lives
                who.MoveTo(jailAt)
                If lives != None && lives.LifeSandbox != None
                    ActorUtil.AddPackageOverride(who, lives.LifeSandbox, 90, 1)
                EndIf
                who.EvaluatePackage()
                StorageUtil.SetIntValue(who, "Intel_ArcJailed", 1)
                Core().DebugMsg("Arcs: " + who.GetDisplayName() + " is in jail")
            EndIf
        ElseIf Utility.GetCurrentGameTime() >= StorageUtil.GetFloatValue(who, "Intel_ArcJailUntil") && Unseen(who)
            IntelEngine_Lives lives = Quest.GetQuest("IntelEngine_Lives") as IntelEngine_Lives
            If lives != None && lives.LifeSandbox != None
                ActorUtil.RemovePackageOverride(who, lives.LifeSandbox)
            EndIf
            ; Let out where the hold lets prisoners out; from there they walk home on their own.
            ObjectReference outAt = StorageUtil.GetFormValue(who, "Intel_ArcJailOut") as ObjectReference
            If outAt != None
                who.MoveTo(outAt)
            EndIf
            who.EvaluatePackage()
            StorageUtil.UnsetIntValue(who, "Intel_ArcJailed")
            StorageUtil.UnsetFormValue(who, "Intel_ArcJailAt")
            StorageUtil.UnsetFormValue(who, "Intel_ArcJailOut")
            StorageUtil.UnsetFloatValue(who, "Intel_ArcJailUntil")
            StorageUtil.FormListRemoveAt(self, "Intel_ArcJail", i)
            Core().DebugMsg("Arcs: " + who.GetDisplayName() + " is out of jail")
        EndIf
        i -= 1
    EndWhile
EndFunction
