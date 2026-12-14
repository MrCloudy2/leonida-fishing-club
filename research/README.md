# What makes a fish stop fighting?

**Observation to test** — the player can often reel until the fish struggles, stop, wait and resume. That could reflect tension, a scripted struggle phase, cumulative fatigue or several systems together. The working detector observes the landing. It does not expose a confirmed exhaustion value, a snap probability or a pre-landing species ID.

## First paired trial

Use one fishing spot, lure, controller mode and frame cap. Prefer open water where the line cannot cross the boat. Keep steering away from obstacles the same in both conditions. Record the visible response, even if it differs from the intended input.

1. Start a cast ID at cast. Use a monotonic millisecond clock from the start of that cast. Mark the bite, first sustained struggle cue and your reel input. Write down what the cue looked or sounded like before comparing outcomes.
2. Alternate conditions by cast in blocks of pause, reel, reel, pause. In **pause**, release the reel for two seconds at the first struggle or until it calms, whichever comes first. In **reel**, continue for the same interval. Resume normal play afterwards.
3. Mark the first return to calm and the end. If no recovery is seen, leave calm_ms empty. Record a visible break as snap, a line under the boat as obstruction, a fish getting away without a confirmed break as escape, and an unclear loss as unknown. Do not force a loss to finish a test.
4. Stop after a short pilot. Repeat in another session before drawing conclusions. Keep no-bite casts, absent struggle cues and unclassifiable responses in an exclusion log. A second observer can label the cue without seeing the intended response.

## Recording and analysis

Use the [F01 event normalizer](fight-events.md) to retain all bursts, input changes and exclusions before summarizing the first response.

Copy [example.csv](example.csv) into an ignored captures/ folder, keeping the header and replacing the illustrative rows. The example is fabricated test data. Use a unique cast ID, a consistent spot and lure, hold or tap mode, and the actual pause or reel response. Only the first eligible struggle goes into this summary so longer fights do not count as extra fish.

```sh
python3 research/fights.py research/example.csv
python3 research/fights.py captures/session.csv
```

The script groups by spot, lure, mode and response. It reports every ending separately and gives median time to calm **only among observed recoveries**. A quick snap leaves no recovery time, so always read the recovery count beside the median. Counts from a handful of catches cannot establish a snap probability.

## What would distinguish the mechanisms?

| Candidate | Expected pattern | Check against |
|---|---|---|
| Tension | Rises during opposed reeling and drops quickly on release | Identical release during calm water and a turn under the boat |
| Fatigue | Persists through pauses and predicts later burst strength or duration | Repeated bursts at similar line length, then a different fish |
| Scripted cycle | Similar burst timing across different reel input | Randomised onset times and frame rates |
| Break risk | A consistent warning or overload before a confirmed snap | Escapes, collisions, cancellation and near misses |

**F02 results.** [Fight trials](fight-trials.md) found a fast tension field and a per-burst pull that decays 0.9× per burst across the tested button inputs, on a cycle of about 12 s. The break cue is still untested. The probe is [trial.cpp](../capabilities/reeling/trial.cpp).

For instrumentation, the installed native list contains TASK::_GET_HOLD_TO_REEL_SETTING_ENABLED and bait operations. The setting describes input mode. A named setting is not a tension measurement. Start with a read-only, opt-in recorder outside the reward path. Keep timestamps in milliseconds. Use bounded buffers and flush away from gameplay callbacks. Compare candidates on unseen casts and a new session. Report uncertainty or no signal when warranted.

Species and weight are unknown on many losses. Matching only by successful catch weight can hide the hardest fights. Avoid conditioning the primary comparison on successful landings. Any later risk estimate needs a defined time horizon, labelled attempts including losses, enough independent trials, and validation on held-out sessions.

## Find the Throw Back decision

For a single offline debug session, create an empty prompt.on beside the installed Club/main.lua before launch. Archive any old prompt.log first. Verify the observer count and automatic landing readiness in ViceHook.log. Remove prompt.on before the next launch to disable the probe. No manual trace keys are required.

1. Land a normal free-roam fish. Leave Throw Back visible for about five seconds. Press B once. Stay out of menus for another five seconds.
2. Repeat with ten seconds of holding. Keep A untouched in both trials.
3. Run `python3 research/prompts.py /path/to/Club/prompt.log`. Compare the first positive prompt query with the control binding, disappearance and deletion events. Look for an interval that follows the player's delay across both catches. Handles can change. A control press alone cannot establish that the fish screen was open.
4. Before adding a Keep control, check a quick release, a lost fish, an unrelated B press, a menu and a mission catch. Leave the game’s controls unchanged until ordinary catch prompts can be distinguished reliably.

The opt-in probe samples selected script calls. It keeps up to four seconds of recent events before the landing journal update and observes up to sixty seconds afterwards, subject to buffer capacity. Identical samples can be suppressed for 250 ms. Logging stops around 16 MiB per session. Timestamps use the game process tick clock. The landing marker is written on the next Club tick, so some related events can precede it. Missing samples are inconclusive. Keep logs local.

## Native Keep investigation

Historical baseline on main. The later [branch results](../docs/state.md) supersede the capture plan below. Start with the [E01 brief](../tasks/E01.md) and [prior art](prior-art.md).

On VODKA 1.0.2.1 the first broader capture covered 47 UI candidates through a landing and returned zero calls. A separate 24-call animation and cleanup trace around another landing and release produced three active candidates. The trace deduplicates argument sets. None of the distinct calls identified a release transition. A controller B edge preceded disappearance of the HUD by about half a second in the latter trial. That delay must never trigger a keep or a simulated B press.

The retired desktop prototype demonstrated a licence-checked ledger write. It could not start a stow animation or exit the catch scene. Keep it out of the game launcher.

For the next diagnostic build, create an empty hud-probe.on in the test profile's mods/scripts/Club directory before launch. The phone module samples existing UI node, event and collection callbacks into hud-probe.log. Each row has Unix milliseconds, kind and three hexadecimal values. Node rows contain parent hash, child hash and handle. Event rows contain channel, type and hash parameter. Item rows contain type offset, list index and first data word. The queue drops excess rows and stops writing after 120,000 samples. Archive the log before restarting. Remove the marker to disable capture.

Compare the phone opening and closing, an ordinary landing and release, and an unrelated B press. Match recurring UI groups to the visible prompt transitions. Before enabling Keep, require a normal catch, licence and space, a confirmed native stow animation with the same fish, closure of the results screen and return of rod control. Only commit the reserved slot once the stow completes. Cancel the reservation on interruption or release. Leave mission behaviour unchanged.
