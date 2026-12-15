# One-time invitation · P01 spec

Implemented offline in `sdk::invite` ([lib.rs](../../phone/sdk/lib.rs)) and replayed from [synthetic traces](../../phone/sdk/fixtures/invite). Production is unchanged. The icon stays visible for everyone, and the first-catch welcome remains as it is. Per [integration](../integration.md#joining), icon gating waits for a read flag that persists across reloads.

## Intent

Reading *Off the Hook* makes the Club eligible. Once the magazine has closed, and no mission or open phone blocks it, the phone shows “Fishing Club added to your phone” once. The next open lands on the first tab (Overview). The banner text belongs to the host, not the SDK. A save past that story point never gets the magazine event, so its first recognised landing triggers the same invitation. An existing Club profile is never invited and keeps full access.

## States

| State | Meaning | Leaves by |
|---|---|---|
| Unseen | New profile, not eligible | Off the Hook opened → Pending(magazine). Landed fish → Pending(first_catch). |
| Pending(reason) | Eligible, waiting | All blockers clear → Announced. Persisted, so it survives a crash. |
| Announced(reason) | Banner shown or about to be | First open → Opened, with the first tab highlighted |
| Opened(reason) | Done | Terminal |
| Legacy | No record and Club catches above zero | Terminal. Never announced. |
| Hold | Record unreadable or from a newer version | Terminal until repaired. Never announced, access unchanged. |

Blockers: the magazine is open, a mission is active or the phone is open. Each new session clears all three. The transition to Announced returns `Effect::Announce`. The host persists `encode()` before showing the banner. A crash then loses the banner rather than repeating it, so the invitation happens at most once. The record is one line, `invite 1 <state> <reason|->`. Hold fails safe, because repeating a banner would be worse than losing one.

## Comparisons

| Signal | Effect | Trace |
|---|---|---|
| *Off the Hook* opened, then closed | Invites after closing | magazine |
| Another magazine opened and closed | Nothing (control) | unrelated |
| Hotspot revealed by fishing or another source | Nothing. Discovery is not reading. | unrelated, first-catch |
| Hotspot revealed by the magazine | Recorded as corroboration only, not a trigger | magazine |
| Bite, lost fish, mission fish | Nothing | unrelated, first-catch |
| Recognised landing on a new profile | First-catch invitation | first-catch, mission |
| Any trigger on an existing profile | Nothing (Legacy) | old-save |
| Magazine after a first-catch invitation | Nothing | first-catch |

## Replays and sessions

Every signal carries the session and sequence, as the bridge already pairs events. The machine accepts only strictly increasing sequences within the current session. It drops signals before the first session start, from another session, a repeated session start and a return to an earlier session of the same run. Session ids are not assumed to be ordered. The replay, crash and malformed traces cover these cases. After a restart, the earlier sessions are not remembered. A stale event file from the previous run could therefore still move Unseen to Pending. It can never repeat an announcement. Invitation state is installation-wide like the rest of Club progress, because save identity is unverified (S02–S05).

## Evidence for each trigger

`sdk::invite::evidence` encodes this table and a test pins it.

| Signal | Status | What is known |
|---|---|---|
| Session | Verified | Session and sequence identify bridge events. They do not identify saves. |
| Landing: landed | Verified | Landing reports on LarpCity and VODKA. The detector distinguishes bite, landing, release and loss. |
| Landing: bite, lost, mission | Unverified | Bite and loss were distinguished offline (F01). Mission fish need live checks. |
| Phone open | Unverified | apps.rs polls `active_app`. It has not been tested as an invitation blocker. |
| Mission active | Unverified | The mission label is unavailable in free roam (state.md). |
| Magazine opened or closed | Missing | ViceHook 0.9 exposes no named magazine-read native. Guides say the magazine adds hotspots to the map. One guide snippet mentions a reading total. Neither is a game signal yet. |
| Hotspot revealed and source | Missing | No known event. Fishing can reveal spots too. |

## Smallest live test (not run, needs exclusive game rights)

On a disposable save copy before the magazine, with the read-only probe approach from S02:

1. Diff save and native state before and after reading an unrelated magazine.
2. Repeat for *Off the Hook*.
3. Reload both copies and confirm the read flag persists.
4. On a third copy, reveal one hotspot by fishing without the magazine and diff again.
5. Do not activate the banner until a flag distinguishes these cases across reload.

Until then, only the first-catch path rests on a verified signal.
