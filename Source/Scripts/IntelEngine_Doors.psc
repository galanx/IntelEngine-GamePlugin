Scriptname IntelEngine_Doors Hidden
{4.3: the homes errands have opened (SKSE/src/Doorkeeping.h has the rules). What is opened is written down first, and put back
as it was found once nobody needs it: the plugin looks every two seconds, and an errand's end is noticed by its slot, however
it ended.}

Int Function OpenFor(Int cellId, Actor who, Actor host, Bool asked = false) Global Native
{Before an errand has to get into this place: its door unlocked and the place public for them, if they have a right to it.
who: the one who goes there; host: whom they go to see, or whom they bring; asked: whoever lives there has let them in.
2 the way is free, 1 it is not locked but a private home none of the two has to do with (left as it is), 0 it stays locked.}

Function StaysIn(Actor who, ObjectReference inside) Global Native
{Their errand is over, and they wait behind this door for a while: it is kept open for that long.}

Function ErrandOver(Actor who) Global Native
{Their errand is over, whatever became of it.}

Function LookAtHomes() Global Native
{Whatever nobody needs any more is put back. Costs nothing while no home is open.}

Int Function WayAtGoal(Actor who, Actor host, ObjectReference goal) Global Native
{As OpenFor, for the place behind this door, and nothing is changed. 2 as well for a place with no inside.}

ObjectReference Function Doorstep(Actor who, ObjectReference goal) Global Native
{Whom they go to see is at home behind a door that stays locked for them: that door, from outside. None: the way is free.}

String Function HomeState(Int cellId) Global Native
{For a look in the console: how the place and its door stand, and whether an errand has opened it.}
