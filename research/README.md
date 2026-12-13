# What makes a fish stop fighting?

**Observation to test** — the player can often reel until the fish struggles, stop, wait and resume. That could reflect tension, a scripted struggle phase, cumulative fatigue or several systems together. The working detector observes the landing. It does not expose a confirmed exhaustion value, a snap probability or a pre-landing species ID.

## First paired trial

Use one fishing spot, lure, controller mode and frame cap. Prefer open water where the line cannot cross the boat. Keep steering away from obstacles the same in both conditions. Record the visible response, even if it differs from the intended input.

1. Start a cast ID at cast. Use a monotonic millisecond clock from the start of that cast. Mark the bite, first sustained struggle cue and your reel input. Write down what the cue looked or sounded like before comparing outcomes.
2. Alternate conditions by cast in blocks of pause, reel, reel, pause. In **pause**, release the reel for two seconds at the first struggle or until it calms, whichever comes first. In **reel**, continue for the same interval. Resume normal play afterwards.
3. Mark the first return to calm and the end. If no recovery is seen, leave calm_ms empty. Record a visible break as snap, a line under the boat as obstruction, a fish getting away without a confirmed break as escape, and an unclear loss as unknown. Do not force a loss to finish a test.
4. Stop after a short pilot. Repeat in another session before drawing conclusions. Keep no-bite casts, absent struggle cues and unclassifiable responses in an exclusion log. A second observer can label the cue without seeing the intended response.

## Recording and analysis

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

For instrumentation, the installed native list contains TASK::_GET_HOLD_TO_REEL_SETTING_ENABLED and bait operations. The setting describes input mode. A named setting is not a tension measurement. Start with a read-only, opt-in recorder outside the reward path. Keep timestamps in milliseconds. Use bounded buffers and flush away from gameplay callbacks. Compare candidates on unseen casts and a new session. Report uncertainty or no signal when warranted.

Species and weight are unknown on many losses. Matching only by successful catch weight can hide the hardest fights. Avoid conditioning the primary comparison on successful landings. Any later risk estimate needs a defined time horizon, labelled attempts including losses, enough independent trials, and validation on held-out sessions.
