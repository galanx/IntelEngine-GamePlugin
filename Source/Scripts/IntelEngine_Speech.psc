Scriptname IntelEngine_Speech Hidden
{Native functions of IntelEngine.dll about a visitor's line (4.1, Approach.h in the native plugin).

They are in a script of their own, and every new native function goes here or into another script like it, because
of a limit of the game: one script holds at most 511 global functions. One more, and the game logs "Class
IntelEngine overflowed the static count field while linking. The class is marked as invalid", and from then on not
one function of that script can be called: the whole mod is dead, with no other sign than the script log. That
happened in a test build on 2026-12-03, when IntelEngine.psc went from 510 to 513. IntelEngine.psc stays at 510 or
below (SKSE/tests/RunStaticCountCheck.py holds every script to it).}

; How far from the one they are coming to see a visitor's line is asked for, so that it is heard about when they
; arrive (from their pace and from what a line has been taking in this game). 0: not in each other's reach, or
; SkyrimNet has sent no speech event yet (then nothing can be known of a line, and it is asked for at the arrival).
Float Function WordAheadDistance(Actor agent, Actor target) Global Native

; A line was asked of this actor just now (a narration they are to answer): what it takes until it is heard is
; measured, and until then it is owed.
Function NoteLineAsked(Actor akActor) Global Native

; Seconds since a line was asked of this actor that has not been heard yet; -1 when none is owed.
Float Function LineOwedSeconds(Actor akActor) Global Native

; Somebody other than this actor has a line on its way or being heard right now. SkyrimNet gives one speaker the floor
; at a time, and a line asked for that does not get the floor within fifteen seconds is dropped without a word.
Bool Function FloorBusy(Actor akExcept) Global Native
