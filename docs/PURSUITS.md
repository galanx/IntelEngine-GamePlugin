# People who come for what the player did

The Thalmor look for whoever got into their embassy. Kematu's men want whoever stood by Saadia. A quest of the game, or of another mod, can
have people come after the player for how it went, and stop once the matter is settled.

They come like the patrols of a hostile faction and share everything with them: the same moments of the story engine, two days of rest
between any two parties, never in a town or a dungeon, never upon somebody who is with company, in a scene, in the game's opening or at a
place a quest of the game still needs, and not right after a fight or another big moment. Of the moments a patrol could take, one in five is
theirs, and only when a cause holds. They need *politics* and *faction ambushes* switched on. There is no setting of their own.

What sets a cause apart from a feud:

- It is about one thing. The player is told who hunts them and why, and whoever is with the player knows it from then on.
- It ends. Each cause has a number of parties; after one that did not come back the next takes twice as long, and after the last it is over.
- It changes nobody's standing. Only a side that is in the politics as well (`faction`) counts there: whoever stands well with it (20 or
  more) has made it up with them, and nobody comes.

## Files

`Data/SKSE/Plugins/IntelEngine/pursuits/*.json`. Ours is `skyrim.json`. A mod adds a file of its own beside it. They are read once, when the
game has loaded its data, in the order of their names. Remarks (`//`) are allowed.

```json
{
  "pursuits": [
    {
      "id": "keepers_seal",
      "name": "the Keepers",
      "why": "The seal under the lake was broken.",
      "soldiers": ["MyMod.esp|0x000801"],
      "when":  [{ "quest": "MyMod.esp|0x000D62", "stage_done": 120 }],
      "any":   [{ "global": "MyMod.esp|0x000D70", "from": 1 }],
      "never": [{ "quest": "MyMod.esp|0x000D62", "is": "completed" }],
      "count": [3, 4],
      "parties": 3,
      "rest_days": 6
    }
  ]
}
```

| | |
|---|---|
| `id` | letters, digits, `_` and `-`. Kept in the save. Capitals make no difference; an id that is there already is left out |
| `name` | who they are, as it stands in "You are being hunted by ..." |
| `why` | one sentence, and nothing the conditions do not prove. Do not write that they know who did it if the quest does not say so |
| `soldiers` | one to eight levelled lists or people, taken in turn |
| `when` | all of these hold |
| `any` | at least one of these holds |
| `never` | none of these holds |
| `faction` | optional: the id of a faction of IntelEngine's politics that is the same side |
| `count` | how many come, from 1 to 7. Without it 3 to 4 |
| `parties` | how many parties at the most, 1 to 10. Without it 3 |
| `rest_days` | between two of them, 2 to 60. Without it 6 |

Conditions, one thing each:

| | |
|---|---|
| `{"quest": Q, "is": "running"}` | or `"completed"`, `"failed"` |
| `{"quest": Q, "stage_done": 20}` | that stage was reached at some time |
| `{"quest": Q, "stage_from": 20}` | the quest stands at that stage or later |
| `{"global": G, "from": 1}` | or `"below"` |
| `{"player_faction": F}`, `{"player_keyword": K}`, `{"player_level": 10}` | |
| `{"hold": L}` | the player is in that hold. The location has to be marked as one (`LocTypeHold`) |
| `{"hours": [20, 5]}` | from eight in the evening to five in the morning |

At least one condition in `when`, or all in `any`, has to say that something was done: a quest completed or failed, a stage done, a stage or
a global from more than 0 on. That a quest runs, or a small number, is so in many new games and is not enough by itself.

Write records as `Plugin.esp|0x000801`: the plugin that made the record, and the last six digits of its number (three in a light plugin). An
editor id works for records whose editor id the game keeps, and only if exactly one record has it.

`"name"` and `"why"` are English; a language pack translates them by lines `label <TAB> English <TAB> translation`, as every other sentence.

## Closed when in doubt

Nobody comes for something that may not have happened. An entry stays closed, whatever its other conditions say, and `IntelEngine.log` names
the reason once, when

- anything in it is not understood, misspelled or out of range (the other entries of the file still count);
- this game has no such plugin, quest, stage, global, faction or list, or a name fits two records, or the number is none that plugin can have;
- one of its people is unique, essential, protected, a child or a ghost, or a list has a hole, is empty or leads to itself.

Where no hold is known of, an entry with a `hold` in it waits. The cause is looked at again once they have been made out of sight and before
they attack: if the quest has moved on, a scene has begun or a save has been loaded, they walk off, nobody is told who they
were, and it does not count as one of their parties. A party can only be sent by that look. A model that names one sends nobody.

"None of them came back" is written only when every one of them was seen dead.

## To try one

`IntelEngine_Arcs.DebugPursuit("keepers_seal")`: that party comes at once if its conditions hold and nothing keeps it away here (without the
roll and the rest).
