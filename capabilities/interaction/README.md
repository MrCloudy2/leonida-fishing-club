# N02 · Contextual shop interaction

**Offline only. Not wired into the Club.** This is a controller-first component that decides when the player is addressing a shop and emits only **browse**, **talk** or **cancel** for a stable shop ID and generation. It never prices, pays, writes a ledger, spawns, routes or opens a menu itself. The consumer opens its own menu, and the one existing Club ledger stays the only writer.

| File | Role |
|---|---|
| [interaction.lua](interaction.lua) | Backend-independent core: targets, overlap, hysteresis, hold, options, chords, handoff, stale and stop |
| [bindings.lua](bindings.lua) | Pad and keyboard profiles, remap validation and fallback, trigger hysteresis, block lists, glyphs |
| [vicehook.lua](vicehook.lua) | ViceHook 0.13 adapter: pad, keys, mouse, natives, events, input blocks, cross-mod claims, default overlay |
| [fake_vh.lua](fake_vh.lua) | Stand-in for the 0.13 Lua surface, written from upstream docs and `src/input.cpp` |
| [test.lua](test.lua), [test.sh](test.sh) | 37 deterministic tests that drive the real adapter, plus a scripted preview run |
| [preview.lua](preview.lua) | Interactive offline preview with two synthetic shops (`lua5.4 preview.lua`, type `help`; `-y` adds the trial Y) |
| [example/cafe.lua](example/cafe.lua) | A second, non-fishing, display-only shop (Harbor Cafe) as its own mod |
| [example/key_lento.lua](example/key_lento.lua) | How the Club would route Key Lento: Browse to the storefront, Talk to Dot |

## Contract `interaction/1`

```lua
local A = require("vicehook")            -- with interaction.lua and bindings.lua beside it
local ui = A.new(vh, {
  owner = "club",                         -- this mod, for claims
  shops = function() return {{id="key_lento", generation=g, label="Key Lento Tackle",
            x=..., y=..., z=..., radius=2.5, front={x=..,y=..}, entity=clerk_or_nil,
            services={browse=true, talk=true}}} end,
  busy = function() return supplierOpen or dotTalking end,  -- required; nil is unknown
  mission = function() return proof("mission") end,          -- optional verified override
  armed = function(ped) return verifiedArmed(ped) end,       -- optional verified override
  trial_y = false,                        -- true only in labelled trials: Y browses and leaks
  on_intent = function(i) ... end,
})
vh.on_frame(function() ui.frame() end)
ui.closed(token)   -- the consumer's menu for this token closed
ui.stop()          -- disable or unload: cancels what the player saw
```

Each intent is `{v=1, kind="browse"|"talk"|"cancel", shop, generation, token, reason, device, held}` and is also sent with `vh.emit("lfc.interaction.v1", intent)` for other mods. A consumer acts only when `shop` and `generation` match what it currently serves. `token` is unique per session, and a cancel always repeats the token of the browse or talk it ends. `held` lists the buttons still down at the choice. Ignore them in the new menu until they are released. Nothing else crosses the boundary: no prices, items, money or ledger handles.

* **Clerk.** `entity` is the shop's own clerk as an opaque `vh.entity` (userdata in 0.13, compared with `==`). While the game's focus is locked on anyone else, including another listed shop's clerk, that shop shows nothing.
* **Holds** belong to one shop, generation and device. If any of them changes before the options appear, the hold is dropped without an intent and a fresh, settled hold is needed.
* **Shop IDs** are lowercase `[a-z][a-z0-9_]*` of up to 32 characters. Generation is a positive integer. Bump it on travel, load, site changes or reload (the cafe keeps it with `vh.keep`). A generation change during a session cancels it with the old generation. N03 owns site generations. `key_lento` is the only fishing shop.
* **Handoff.** After a choice the component goes quiet. Releasing LT no longer cancels. It cancels the open menu on a stale shop, walking out, a vehicle, mission, phone, ViceMenu, fade, pause gap or disconnect. Closing the menu requires a fresh, settled hold before the next one.
* **Several mods.** Each instance claims (`lfc.interaction.claim.v1`) while holding, showing options or handed off. An older claim wins, or on ties the owner that sorts first. Two mods never show options together.

## Controls

| Step | Pad | Keyboard fallback | Status |
|---|---|---|---|
| Approach, face the counter, unarmed | | | Within 2.5 m (exit 3.1 m), facing cone 50° (exit 70°), on the customer side |
| Hold to focus | LT / L2 for 250 ms | Right mouse | **Hypothesis** (owner): vanilla unarmed focus. Never blocked, so the game keeps its own focus |
| Browse | D-pad Right | Right arrow | Verified at Key Lento (E02h, QUEST02) |
| Browse (trial) | Y / Triangle with `trial_y=true` | | **Hypothesis**, off by default. ViceHook 0.13 cannot block Y, so the game also gets it |
| Talk | D-pad Left | Left arrow | Verified mapping at Key Lento (QUEST02) |
| Cancel | Release LT, or B / Circle | Release, or Backspace | B verified as back in E02g/E02h |

Holds need a settled controller: every bound input released for 150 ms first. Arriving with LT held never counts. Options ignore buttons for 120 ms and any button already held when they appear. A choice needs LT held at that moment. A press during the 60 ms release debounce is ignored. Two option buttons together form a chord, and nothing happens until all are released. Trigger hysteresis presses at 0.6 and releases below 0.35. A release must last 60 ms, so single-frame trigger dropouts do not cancel. While options are visible the whole D-pad/A/B mask and every bound key are blocked, so D-pad Up cannot open the phone. Once a choice is made, only the buttons still held are drained.

**Remapping.** `remap={pad={talk={{pad="x"}}}}` replaces whole actions. A remap is refused, logged and replaced by the default if it binds Start, Back, RB, RT, D-pad Up, END, F1–F12, Insert, Escape, Tab or keyboard Up, reuses an input, names a key ViceHook does not know (`menu/settings.h` names, F1–F24, NUMPAD0–9, one letter or digit, `0xNN`) or has bad trigger thresholds. Focus can come from a game control action (`{control=hash, index=0|2}`, read with `PAD::IS_CONTROL_PRESSED`), which follows in-game remapping. The unarmed focus action hash is **unknown**. The test uses the E01b rod LT prompt hash `0x3FD59E76` only as a stand-in. With no pad the keyboard profile applies. A session stays on the device that started it.

## Never hijack

Each check that fails or returns an unexpected type is **unknown**, and unknown disables capture.

| Hard (all states) | Soft (capture only) |
|---|---|
| Player ped, alive, on foot, not in a vehicle, no ragdoll, no phone task, screen not faded, no mission (`vh.flow_state().ticking`, or the host's verified proof), ViceMenu closed (events), game window in front, frame gap under 450 ms, controller connected | Unarmed (`WEAPON::IS_PED_ARMED(ped, 7)`, **hypothesis** flag), host `busy()` false, no older claim from another mod, the game's focus locked on nothing or on the shop's own `entity` |

Start, Back, RB, END, F4, Escape, Insert or F10 abort options. ViceHook merges every pad. A second pad acts for the same player, and conflicting presses across pads are refused as chords.

## Survey and licence decisions · 17 December 2026

| Source | Finding | Decision |
|---|---|---|
| [ViceHook 0.13.0 `253970c`](https://github.com/0x000NULL/vicehook/tree/253970c86cd931351a26370b34de96e5970820dd) `docs/lua-api.md`, `src/input.cpp`, `menu/luahost.cpp`, `menu/settings.h`, `template-lua/tools/natives.lua`, MIT | `block_input("pad")` masks exactly D-pad and A/B (`kPadNav`), lapsing 500 ms after the last request. Entities are `vh.entity` userdata with `__eq`, and vectors are `{x,y,z}` tables. Triggers are 0–1, and pads merge (buttons ORed, larger trigger). `vh.emit`/`vh.on` reach every mod on the next frame. Every native used here exists in the 0.13 list | **Adapt** the documented API. The fake follows the docs. No code copied |
| [NMVI `8267783`](https://github.com/sjackp/nmvi/tree/8267783df3984400b9cabb2968e01708cd5a7d9f), all rights reserved | The client supplies its own prompt and calls `shop->open` on activation. Hotkey shops use Ctrl+Shift+F-keys | **Reject code**. A browse intent is the activation signal an NMVI-style storefront (N01) needs |
| [Brian's Boatworks & Marina `7f79a91`](https://github.com/sjackp/brians-boatworks-marina/tree/7f79a9132f6a85636c56cf756152f22de36a09c3), all rights reserved | Helm-only Inspect prompt through `_UI_PROMPT_*` with a context action. It arms only after release, reads game controls on pad indices 0 and 2, and requires holding B for 3 s to exit | **Reject code**. Independently confirms release-before-arm and remap-aware control reads. Not on foot, no LT focus |
| [Wardrobe Studio `7201753`](https://github.com/SirReborn/wardrobe-studio/tree/7201753ea6e6a24c2c9e7a6ab4b074f996e3b814), source-available, no reuse | Opens from a pause menu row with no world interaction | **Not applicable** |
| [VISE `08a9087`](https://github.com/letilav0/VISE/blob/08a90874e3d01fdf6039c23b653d78ef18f5b9a5/docs/ui/prompts.md), MIT | Native prompts work only inside a title-script thread. Prompt groups drew as plain prompts, not a menu | **Defer** native prompts. Overlay rendering stays default and is pluggable (`render=fn`) |
| In-repo E01b, E02g, E02h, QUEST02 | Rod LT prompt `0x3FD59E76`. D-pad Right/Left and B mappings were verified at Key Lento | **Adopt** the mappings |
| GitHub code search: `vh.pad lt unarmed`, `IS_PLAYER_TARGETTING_ANYTHING vh.native`, `ViceHook interact prompt shop` | No GTA VI on-foot focus or interaction component found | Nothing to reuse |

No third-party code, data, hashes or assets were imported. NOTICE.md is unchanged.

## Missing engine support · upstream proposal (not submitted)

1. **Block more of the pad.** 0.13 can block only D-pad/A/B. Y/X/LB and the triggers reach the game, so Y as Browse can leak to vehicle entry or other context actions. That is why Y is trial-only here. Proposal: `vh.block_input("pad:y")` with per-button `XINPUT_GAMEPAD` bits, using the existing 500 ms lapse. Test it with both XInput and SDL pads.
2. **A modal focus query.** There is no authoritative way to tell that the phone, pause menu, map or another mod's `vh.ui` window owns input. Proposal: `vh.ui.owner()` and a `phone_opened`/`phone_closed` event.
3. **Per-pad identity.** Merged pads cannot tell two controllers apart. Proposal: `vh.pads()` returning per-slot tables alongside the merged one.
4. **A Lua unload hook.** Reload drops state without a callback. `stop()` must be called by the host. Proposal: `vh.on("unloading")` with an ordered, non-blocking contract like `unloadHandlerRegister`.
5. **Native prompts from Lua.** A supported path to `_UI_PROMPT_*` from the script fiber, or a documented "title script only" error, so a native LT prompt can replace the overlay.

## Evidence

**Offline, this branch.** `capabilities/interaction/test.sh` exercises the real adapter, bindings and core through fake_vh, whose entities are opaque objects compared with `==`. It covers hold timing, arrival with LT held, release before and after options, a choice during the release debounce, Y off by default and the trial Y, D-pad Browse, a generation change mid-hold, another shop's clerk, a verified `armed` override, Talk, B, chords, arming, trigger noise, dropouts, radius and facing jitter, disconnect and reconnect, two merged pads, stale and removed shops, overlap selection, stickiness and switching, two mods, each eligibility check and unknown, clerk lock-on, ViceMenu/Start/RB/END and pause gaps, unoffered services, counter side, keyboard fallback, device binding, valid and refused remaps, game-control focus, unload, input-block cleanup, malformed shops, determinism and both examples. The root `./test.sh --phone` passed unchanged. This test.sh is not in the root suite yet, because root files are outside this brief.

**Live: none.** Everything marked hypothesis needs a guarded trial: vanilla unarmed LT focus, `IS_PED_ARMED(ped, 7)`, targeting reads, whether Y leaks with LT held, forward vectors, keyboard key names and blocking under VODKA and LarpCity. Integration into `Club/main.lua` (replacing the closed-counter D-pad Right/Left prompt) is a separate, serial Lua change. The smallest useful playtest: at the E02h spot, unarmed, hold LT facing the counter, then press D-pad Right and D-pad Left. Try Y only in a labelled `trial_y` build. Check that the phone, aim and vehicles stay untouched.
