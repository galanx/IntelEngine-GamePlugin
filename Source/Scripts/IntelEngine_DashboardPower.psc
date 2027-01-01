Scriptname IntelEngine_DashboardPower extends ActiveMagicEffect
{A self-cast power for the dashboard. The wheel can cast it directly or equip it.}

Function RequestOpen() Global Native

Event OnEffectStart(Actor akTarget, Actor akCaster)
    If akTarget && akTarget == akCaster && akTarget == Game.GetPlayer()
        RequestOpen()
    EndIf
EndEvent
