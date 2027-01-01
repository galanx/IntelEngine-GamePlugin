Scriptname IntelEngine_API Hidden

; Stable integration surface. No slot or package ownership passes to callers.
Int Function GetAPIVersion() Global
    Return 1
EndFunction

Bool Function HasOpenStory(Actor who) Global Native
Bool Function CorrectGossip(Actor source, String original, String correction) Global Native
Bool Function ProposeQuest(Actor giver, String draftJson) Global Native

; The talk of the towns, since 4.4 (docs/MOD_AUTHOR_API.md, "Adding a rumor"). asSource: your mod, always the same word; asId: your own name
; for this matter. asText: one plain sentence in the third person. akWhere: a location, or anything that stands in the town. asCircle: "",
; "folk", "trade", "temple", "guild", "court", "garrison" or "underworld". afDays: 0 for as long as such talk lasts by itself.
; "added", "known", or why it was not taken.
String Function AddRumor(String asSource, String asId, String asText, Form akWhere, Actor akAbout = None, String asCircle = "", Bool abSerious = false, Float afDays = 0.0) Global Native
Bool Function RemoveRumor(String asSource, String asId) Global Native
; What goes round there, the most telling first; 16 at the most.
String[] Function WhatGoesRound(Form akWhere, Int aiMost = 8) Global Native
; Whether somebody knows what a mod has put round (the player: once somebody has told them, or they have overheard it).
Bool Function HasHeardRumor(Actor akWho, String asSource, String asId) Global Native
; The number IntelEngine_RumorTold gives for this rumor, as long as it is told: 0 for none.
Int Function RumorNumber(String asSource, String asId) Global Native
Bool Function CanScout(Actor who) Global Native

Bool Function SendScout(Actor who, String destination) Global
    IntelEngine_Core core = Quest.GetQuest("IntelEngine") as IntelEngine_Core
    If !core || !core.Travel || !who || destination == "" || StringUtil.GetLength(destination) > 100
        Return false
    EndIf
    If !CanScout(who) || who.GetActorValue("WaitingForPlayer") != 0.0 || !core.DirectorCanDispatch(who)
        Return false
    EndIf
    Return core.Travel.GoToLocation(who, destination, 0, 0, false, "IntelEngine scout")
EndFunction

; Bridge calls reserved for IntelEngine's own task lifecycle.
Bool Function IsFrameworkFollower(Actor who) Global Native
Bool Function GatherNews(Actor who) Global Native

; Internal visit and story helpers added in 4.3. Keep the 4.2 script below the VM limit.
Bool Function VisitKnock(Actor visitor, Int mode, Bool invited, Bool personal) Global Native
ObjectReference Function OutingGoal(Actor guide, Location place, Bool market) Global Native
Bool Function MeetingWithPlayer(Actor who) Global Native
; True only when it is known that they were speaking with somebody else just now: the actions about the player ask it.
Bool Function TalkWithAnother(Actor who) Global Native
String Function UnsignedRow() Global Native
Bool Function UnsignedCancel(Int slot) Global Native
ObjectReference Function UnsignedVenue(Actor who, Int ticket) Global Native
Int Function UnsignedCheck(Actor who, Int ticket, Int command) Global Native
Bool Function UnsignedOffer(Actor who, Int ticket) Global Native
Float[] Function VisitNotePosition(ObjectReference door, Int index) Global Native
Bool Function VisitNoteBind(ObjectReference door, Int index, ObjectReference paper) Global Native
ObjectReference[] Function ArcJailMarkers(Actor who) Global Native

; A ticket belongs to exactly one agent and travel slot. These calls never create quest stages.
; The speaker is the only argument. All order details come from the original player input.
Function AcceptItemErrand(Actor akAgent) Global Native

; Explicit opt-in for one guide slot. No movement ownership survives a load.
Function GuideFollowBegin(Actor guide, Int slot) Global Native
Bool Function GuideFollowCurrent(Actor guide, Int ticket) Global Native
ObjectReference Function GuideFollowTarget(Actor guide, Int ticket) Global Native
Function GuideFollowAnswer(Actor guide, Int ticket, Bool resume) Global Native
Bool Function GuideFollowWait(Actor guide) Global Native
Function GuideFollowDoor(Actor guide, ObjectReference door) Global Native
String Function ErrandTerms(Actor who, Int ticket) Global Native
ObjectReference Function ErrandStart(Actor who, Int ticket) Global Native
ObjectReference Function ErrandNext(Actor who, Int ticket) Global Native
Int Function ErrandArrive(Actor who, Int ticket, ObjectReference target) Global Native
String[] Function ErrandExchange(Actor who, Int ticket, ObjectReference target) Global Native
Function ErrandStop(Actor who, Int ticket) Global Native
String Function ErrandReport(Actor who, Int ticket) Global Native

; Internal adapters for the versioned native partner API. No new globals on IntelEngine.
String Function PartnerField(Actor who, String token, Bool getTime) Global Native
Function PartnerMeeting(Actor who, String status) Global Native
Bool Function PartnerTrip(Actor who, String phase, String kind) Global Native

; A text of 4,096 bytes or more that a script holds while the game is saved makes that save crash on loading (ScriptText.h of
; the DLL). So the DLL keeps a longer one, and the script holds a short ticket for it, which every native of this mod reads as
; the text itself. Another mod's functions, StorageUtil and the screen know no tickets: hand them only what is short.

; Puts a long text together: kept (what this returned before, "" at first), more behind it, then value escaped as a JSON text,
; then after. Use it instead of + wherever a text can grow long. Does not wait for a frame.
String Function LongText(String kept, String more, String value = "", String after = "") Global Native

; Asks the model (promptName, answered by the task variant). context may be a ticket and is given up. The answer comes to
; callbackFunction(String response, Int success) of the quest's script: one of the four StoryEngine.OldAnswer knows. Never one to
; a question that was asked before a save was loaded, or that has been asked anew since (Asked.h of the DLL). Negative: not sent.
Int Function Ask(String promptName, String variant, String context, Quest callbackQuest, String callbackScript, String callbackFunction) Global
    Int result = AskModel(promptName, variant, context, callbackQuest, callbackScript, callbackFunction)
    If result == -100
        ; This SkyrimNet cannot be asked by the DLL, and calls the script itself. The place says which question an answer is for.
        Int place = OldWay(callbackFunction)
        If place < 0
            Return -3
        EndIf
        result = SkyrimNetApi.SendCustomPromptToLLM(promptName, variant, context, callbackQuest, "IntelEngine_StoryEngine", "OldAnswer" + place)
        If result < 0
            OldAnswerFor(place)
        EndIf
    EndIf
    Return result
EndFunction

; Behind Ask. -100: the context is a text the script may send itself.
Int Function AskModel(String promptName, String variant, String context, Quest callbackQuest, String callbackScript, String callbackFunction) Global Native
Int Function OldWay(String callbackFunction) Global Native
String Function OldAnswerFor(Int place) Global Native

; The rumors somebody heard and told, as StorageUtil keeps them for their prompt (already encoded, and short enough for a script).
String Function RenderGossip(String[] heard, String[] heardFrom, String[] told, String[] toldTo) Global Native
; The same for one person's own lists, the oldest first, as they see it or (thirdPerson) as others do. A public report that is
; certainly one exchange of theirs reads as both sides have it since; any other row as it was said.
String Function GossipSheet(Actor who, String[] heard, String[] heardFrom, String[] told, String[] toldTo, Bool thirdPerson) Global Native
