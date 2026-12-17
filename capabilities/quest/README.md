# QUEST01 · First delivery at Key Lento

**QUEST01 is the offline walkthrough. [QUEST02](#quest02--in-the-club-at-key-lento) adds the packaged supplier and phone integration.** The quest is playable here against the real [shop](../shop/shop.lua), [ledger](../shop/ledger/ledger.lua) and [counter](../counter/counter.lua). It loads them read-only and never writes credit, the cooler or club.txt. It only writes its own one-line record.

| File | Role |
|---|---|
| [quest.lua](quest.lua) | Quest controller: triggers, dialogue, objectives, shortfalls, record, unlock and view model |
| [adapter.lua](adapter.lua) | ViceHook 0.13.0 (V02) presentation: `vh.ui` window, subtitles, tracker, use button, notices and record save |
| [fake_vh.lua](fake_vh.lua) | Fake `vh.ui`, pad, draw, notify and files for offline play |
| [world.lua](world.lua) | Synthetic host: in-memory ledger, landings through `ledger.save`, keeps through `ledger.keep`, sales through the counter and `ledger.confirm` |
| [demo.lua](demo.lua) | Scripted walkthrough, or `-i` to play from stdin |
| [test.lua](test.lua), [test.sh](test.sh) | 15 deterministic playthrough cases and the demo checks |

## Play

Dot Calloway, the Club dockmaster at Key Lento (original character), invites the player:

- **Dock.** Walking up to the landing records the invitation, and *Talk to Dot* opens a five-line introduction. A advances the dialogue, B skips to the offer. No phone text is sent.
- **Phone.** The first landed catch (`outcome=landed`, not a mission fish) records the invitation. One message follows once no mission is active and the phone is closed. *Reply* opens the same conversation. The magazine trigger stays off until P01's read flag is verified.
- **Existing members.** A profile with two or more landings, a pass or a legal fish gets a shorter three-line version. A pass they already hold and the legal fish in their cooler count.

*I'm in* or *Not now*. Declining is kept. The next talk or reply skips straight to the offer. The tracker and the status talk list three goals with the reason each is still open:

1. **Shore pass.** For example *Land 9 more fish (10/100 XP) and earn $65 more credit*, *Ready: buy it at the counter for $75*, *Your pass expired*, *Game clock unavailable* or *Finish the wallet claim*.
2. **Keep a legal fish.** For example *Cooler full (6/6). Sell or discard a fish first*. Imported legacy entries never count.
3. **Sell it over Dot's counter.** It needs a `sell` receipt numbered after the acceptance, for a retained entry. Sales exist only on the counter channel.

Completion is saved before it is shown. It then unlocks **Dot's tide chart** once: every fish a Shore pass covers, sorted by counter price, with its spot from the catalogue.

## Rules

- **Evidence.** Progress comes only from a ledger view for a verified owner that matches the record, in the current session. The view must not be locked or read-only, and it must be valid with a revision. Its shop serial and revision must never be lower than already seen or than the record's baseline. The receipt window must be what `shop.confirm` leaves: one receipt per serial, contiguous up to the shop serial, from known sessions in order. A delivery is a `sell` receipt after the baseline with no debit, a counter quote id, entries of known sessions within the landing guard, and credit within catalogue prices. Anything else pauses the quest, and nothing progresses.
- **Completed records.** The record needs a known reason and a canonical receipt after the baseline. While the receipt is still in the ledger's window it must be the same valid sale. Once evicted it stays proven. If the record is ahead of the ledger serial, for example after a restore, the quest pauses without the unlock.
- **Other saves.** Without a trusted ledger the view has no contact card, prompt, dialogue, objectives or unlock, and inputs and notices are dropped. Bridge signals count only within the current session and with a strictly increasing sequence. A foreign session, a bite, a mission fish, a replay or the unverified magazine trigger does nothing. A sale before acceptance does not count.
- **Saving.** Each stage change is one `save` effect. Nothing else happens until `quest:saved(token, ok)`. A failed save retries after 2 s. An unanswered save is not resent. The phone message is recorded as sent before it is shown, so a crash may lose it but never repeats it. A torn, unknown or newer record holds the quest with no effects.
- **Interruptions.** A mission (or an unknown mission state), walking away, a tick gap over 5 s or a clock fault closes the talk. The next talk resumes at the same line with *Where was I...*. A new process restarts the skippable introduction. During a mission the tracker is hidden and no invitation is shown. The ledger is still read.
- **Input.** Keys count on edges. A held key is a repeat. A choice within 300 ms of appearing is ignored. The adapter ignores A/B/Enter/Escape held while the window appears, puts buttons first so the window's remembered highlight always lands on the first choice, and calls `vh.ui.focus(nil)` on close.

## Host contract

```lua
local q = quest.new{shop=shop, catalogue=cat, record=vh.read_file("quest.txt")}
local view, effects = q:step(env, inputs)   -- every frame
-- env = {tick, minute, owner, session, ledger=<ledger.load view>, mission=false|true|nil,
--        at_dock=bool, phone_open=bool, signals={{session, seq, kind, outcome, mission}}}
for _, e in ipairs(effects) do               -- "save", "phone", "notify"
    if e.kind == "save" then ui:effects(q:saved(e.token, adapter.save(vh, e))) end
end
ui:effects(effects)
local inputs = ui:frame(view)                -- next frame's inputs, from vh.on_frame
```

## Prior art and licences · 17 December 2026

| Source | Finding | Decision |
|---|---|---|
| GitHub repositories and code for GTA 6 quests, missions and `vh.ui.window` | Only ViceHook's own examples use `vh.ui`. No GTA VI quest or dialogue framework found | Nothing to reuse |
| [ViceHook v0.13.0](https://github.com/0x000NULL/vicehook/tree/253970c86cd931351a26370b34de96e5970820dd) `docs/lua-api.md`, `template-lua/tools/vh.lua`, MIT | Window widgets remember pad state per window, so a button already held when a window first appears reads as a press. B closes and drops focus. Mission events are inferred | **Adapt** the documented API. The arming guard and buttons-first layout follow from it. The fake is written from the docs. No code copied |
| [P01 invitation](../../docs/phone/invitation.md) | One-time invitation, first-catch fallback, persist before announce, session and sequence pairing | **Adopt** the rules in Lua |

NOTICE.md is unchanged.

## Before production

The live trial used disposable inventory. Production still requires verified ownership, mission exclusion, stow and an approved supplier location. The root suite covers the standalone quest and the packaged fixture.

## QUEST02 · In the Club at Key Lento

[Club/dot.lua](../../Club/dot.lua) runs this quest inside the packaged Club, only when the Key Lento supplier is bound. It uses the Club's ledger view, identity, mission proof and session, and writes only `quest.txt`. At the closed counter, D-pad Left talks to Dot and D-pad Right opens the shop. While Dot talks, the supplier's A, B, Up and Down are hers. The Quests tab on the phone shows her message, the *Reply* buttons, the goals with the reason each is open, and the tide chart once it is unlocked. ViceMenu lists the same lines. Fixture builds label the section *FIXTURE*, and the wallet stays off. [dock/test.sh](dock/test.sh) runs the staged fixture package. It also accepts the pinned ViceMenu `vh.lua`.

**Live · 17 December 2026, head 4ea9c2f.** VODKA 0.7.5 ran on a fresh disposable sibling of the isolated default, with the V02 hook, menu and phone unchanged by hash and E02h's private spot. Using the controller, the owner:
- saw the phone invitation and the *Reply* buttons;
- talked to Dot, skipped the introduction and declined;
- mashed A, then resumed at the offer after a ViceMenu interruption (*Where was I...*), and accepted;
- sold one fish for a real receipt (+$10, $410);
- saw exactly one *Quest complete*, the tide chart and the balance on the phone, and Dot's thanks.

A relaunch in a new session kept the same record and receipt and showed the chart again, with no repeated notices. The originals' hashes and listings matched the baseline afterwards, and the disposable copy was removed.

Not covered live: owner mismatch (offline only), the phone *Reply* buttons themselves, missions and a first-catch invitation. The invitation is sent when the Club loads, so it can come during the loading screen. One unexpected supplier pause (*focus or controls*) happened inside the shop list. Its cause is not known.

Offline review added phone decline followed by acceptance, and verified that D-pad Right cannot accept an offer during dialogue. These changes have not been retested in game.
