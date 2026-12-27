Scriptname IntelEngine_Courtship Hidden
{What may slowly grow between the player and somebody the player freed (Courtship.h, CourtshipBridge.cpp in the DLL). The
DLL keeps the book and decides whether and when; the story engine makes the visit (IntelEngine_StoryEngine.OnCourtVisit).}

; The setting "Friendship after a rescue may grow into more".
Function Allow(Bool abOn) Global Native
; The player has freed this person in a rescue quest (a story's captive the DLL sees itself).
Function Freed(Actor akWho) Global Native
; They have set out: the days until the next turn begin, whoever's it will be.
Function SetOut(Actor akWho) Global Native
; They stand before the player: only now the turn was made (1 a time together, 2 a talk, 3 the question).
Bool Function Made(Actor akWho, Int aiTurn) Global Native
; Sent away at the door, or nobody came to it.
Function SentAway(Actor akWho) Global Native
; For tests (CourtshipBridge.cpp lists what can be asked).
String Function Debug(Actor akWho, String asWhat, Float afNumber) Global Native
