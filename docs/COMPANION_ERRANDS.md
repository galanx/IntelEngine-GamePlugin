# Companion errands in IntelEngine 4.3

## Where Lydia goes

She normally reports back to **you**, wherever you are when she returns. If you followed her she can report right there. She resumes her prior follower state after reporting. A canceled, interrupted or timed-out trip may end without a report. If the original quest parcel is still in her pack, meet her again and use **Recent errands → Collect in person**.

## What you can see and hear

* Follow her manually as she visits a trader, collects a permitted item, searches a defeated holder, returns a keepsake to its owner or delivers an eligible quest parcel. Auto-follow belongs to guide trips.
* A nearby, eligible courier can pause at the counter, look at the other person and play a short take, give or pickup gesture. The other person can reciprocate. The real inventory transfer determines the outcome. No prop is attached to anyone's hand. Some actors, distances and animation replacers can prevent an idle from playing.
* When there is room in the speech queue, a nearby trader or recipient can address the courier about the actual exchange. There is one optional narration request for that stop. If the room is busy, the interaction can be silent. Travel does not wait indefinitely for a line.
* When you're elsewhere, travel uses the usual off-screen simulation. There is no remote performance or remote camera. Stops still need the actual source or recipient, a valid task and a checked result. A timer or a spoken line cannot complete a quest objective. The next delivery or the return trip begins without waiting for an audience.
* The dashboard keeps the current leg and location when known. Use **World → People and bonds → Companion errands** and **Tasks**. Only eligible IntelEngine retrieval and delivery objectives can be delegated. Independent investigation, persuading a hostile holder, fighting to obtain a parcel, resolving choices for you and advancing vanilla quests are outside this build.

## Who knows what

Both participants receive a private SkyrimNet memory request about their own exchange, including when it happens off screen. A stock check with no sale can leave a memory that Lydia asked. A sale requires a verified payment and item transfer. The seller knows the buyer, item and price. The seller is not given the player's involvement, address, other stops or Lydia's present location. A container or a dead holder receives no memory.

For a direct question mentioning the buyer, or asking who bought a named item, a successful match in the last 24 orders can also supply the shopkeeper with one firsthand fact. This requires a recent, directly addressed original player line in SkyrimNet. This aid is not exposed to other characters or the action selector. Normal memory retrieval and generated replies still depend on SkyrimNet and the model. The mod does not prescribe a particular quote or force a truthful response.

## NPC portraits

A hooded silhouette fills the portrait frame until Phantasm returns a usable still. It stays when the actor has no usable reference, the name is ambiguous, or no picture is available. The frame keeps its size. A loaded portrait replaces the silhouette in every visible copy for that actor. The larger map figure has its own controls and uses a still or silhouette while waiting for the live view.

The dashboard uses these portraits in task cards, schedules, packages, stories, quests, companion errands, map labels, tracking, people, bonds, relationships, timelines, rumor sources, Director entries, NPC pickers, political leaders and saved NPC lists. Actor IDs take priority. A label with only a name can reuse an unambiguous actor from the snapshot. Inline prose matches whole names already identified by the current data. A new name found only in free text, a nickname or an inflected spelling may have no picture. Editable text and game menus outside the dashboard are unchanged.

Only visible portrait frames request Phantasm stills. One request can run at a time. The dashboard shares up to 64 successful stills and clears them on a save change. It checks the actor and request ticket before accepting a reply. An unavailable actor can try again on entering the nearby roster or when the frame becomes visible again after a cooldown. There is no background scan or disk cache for portraits.

## Ask a companion in conversation

Use normal SkyrimNet speech or typing with a nearby travelling companion. In **World → Quests → Send a companion**, selecting someone shows one example for that item. You can also speak directly without opening the dashboard.

- “Lydia, could you take over Vernor’s quest for me?”
- “Heidi, could you recover the engraved silver clasp for me?”
- “Could you take care of this for me?” works best immediately after discussing the item with that companion.
- If asked which job, answer with the full item name or quest title, such as “Vernor’s ledger.”

The handoff covers the eligible current objective. Subsequent conversations and decisions stay with you. To hand over a whole quest, say “Lydia, please see this whole quest through for me.” She then takes the steps one after another, returns when a step is yours to decide and gives you an account of what was done. A request needs a clear commitment from that same companion to the player within 60 seconds. IntelEngine waits for the reply using its normal speech grace period. Saying “Never mind” before departure withdraws a pending request. After departure use **Tasks** to cancel. A new exchange or a reload can discard a pending request. The quest, item, route, available slot and companion are checked again before departure. No dialogue line awards progress or creates a copy of a quest item.

This first pass uses English patterns and the original typed or spoken input provided by SkyrimNet. When a companion answers the offer of a quest errand in words these patterns do not know, SkyrimNet’s decision model reads the answer once. Item errands are not read this way. Name the companion and item if the subject is unclear. The game can miss unusual phrasing, speech recognition errors, indirect promises, or a reply without an identified target. A clarification prompt guides the model without forcing a particular line. Check **Tasks** for an actual departure. The dashboard works independently if an exchange is inconclusive.

## Change the pace

Choose **Walk**, **Jog** or **Run** on an active **Tasks** card for travel, fetching a person or delivering a message. The highlight follows the reported pace. A loaded traveller needs to be running the expected travel package. A changed assignment, an intervening package, arrival or a stale card can block the change.

A pace click adjusts the remaining off-screen travel estimate using relative rates of 1, 1.5 and 2 for walking, jogging and running. These are estimates. Normal route, safety and journal checks continue. An item courier keeps the chosen package for subsequent legs. A fetch-person task can start its return at its own normal pace, which you can adjust again.

## Dashboard orders

In **World → Quests**, open **Send a companion** under an eligible objective. Choose a nearby, available travelling companion, review the errand and confirm. An active order shows the companion, current leg and location when known. The Tasks page retains the normal travel and cancellation controls. An order uses one of IntelEngine’s five existing task slots. Deadlines continue while someone travels.

A companion can recover an already placed, individually named story item from an accessible source, bring it back to you or deliver a quest item in your possession to the current recipient. For an IntelEngine keepsake quest, a reachable keepsake on a defeated holder can go directly to its owner. The usual journal code reads verified possession and handover. It handles rewards, failure and continuing objectives. Travelling alone earns no credit. A live enemy holding an item, a personal decision, a conversation, combat, a locked chest and vanilla quest stages stay with the player.

Use **World → People and bonds → Companion errands → Send for an item** for ordinary errands. Look directly at a supported source before opening the panel and choose **Remember**. The list holds up to 20 sources in this save. Later select the companion, source and exact in-game name of one ordinary item. These are dashboard orders. They do not replace SeverActions’ nearby actions.

- **Fetch** uses player-owned containers or a current teammate who can part with the item.
- **Buy** uses a vendor’s actual stock, the item’s recorded value and the companion’s own purse. Set a maximum of 1 to 10,000 septims. The transaction does not simulate barter perks or discounts.
- **Steal** is an explicit, separately confirmed order for an unlocked, foreign-owned container. There is no automatic switch from fetching to theft. Native theft, witness and bounty behavior still need an in-game check.

The companion declines ambiguous, protected, equipped, enchanted or modified stacks and ordinary items they already carry. The system does not create replacements. Interrupted deliveries can leave the original in the companion’s pack. For a quest parcel, use **Recent errands → Collect in person** when the companion is nearby, free and travelling with you again. No automatic remote item transfer occurs on cancellation.

## Story and dashboard changes

- In-person player speech records prior contact separately from the thresholds for visits and approaches. A lack of evidence leaves prior acquaintance open. Rumor openings respect known contact. Old saves can supply retained standing, interaction evidence, a biography and relevant SkyrimNet recollections. Missing histories cannot be reconstructed with certainty. This affects newly written stories.
- Cast selection weighs recorded contacts and trust in each direction. Rivalry or distrust disqualifies a close rescue bond. A shared roof alone no longer proves one. The writer can consider currently worn jewelry or individually named gear and a relevant recollection. The engine leaves the original in place. Personal meaning still depends on the account available to the writer.
- Custody checks cover Skyrim’s restrained state, prisoner faction, jail locations for non-guards and incapacitation. Custom prison systems using none of those signals may need specific support.
- No extra continuous scan of actors and no new Papyrus polling timer. The regular travel tick handles each leg. The normal off-screen travel system can move an unseen traveller. Elapsed time alone never transfers an item or advances a quest. Some new labels are English-only.
