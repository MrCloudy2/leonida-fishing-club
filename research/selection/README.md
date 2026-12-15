# F03 · Species selection and weight · 15 December 2026

Offline replay of existing private archives from main at 691e4f0. No game, controller, service, staging, runtime, save or gameplay prompt was used. The task: find when the first stable species identity and weight appear relative to cast, hook and landing, and predict them before the reveal on a held-out session.

**Result: no reliable early signal.** The only pre-landing identity source, the model trace, did not beat a species prior on held-out sessions. Weight never appeared before the landing. Keep landing-only rewards.

## Prior art · 15 December 2026

| Source and revision | Mechanism | Limits | Decision |
|---|---|---|---|
| [EasyFishing 5356af6](https://github.com/Koma431/GTA6-EasyFishing/blob/5356af64d990539f43f6754773cb7d843b0d31d6/EasyFishing.cpp), MIT | Patches reel, pull and snap tunables | No species or weight logic. Unchanged since F01 | Nothing to reuse |
| [ViceHook baeb45c](https://github.com/0x000NULL/vicehook/blob/baeb45c9808c0c88f282f239c06ed4e7868732cb/tools/natives.lua), MIT | Names TASK_SWAP_FISHING_BAIT and _SET_FISHING_BAIT. Lists 0x214712413F4F66B0 unnamed with a float argument | No getter for a hooked fish, pool or weight | Confirms the weight call is unnamed. Nothing imported |
| [VORPCORE RDR3natives 6b54aad](https://github.com/VORPCORE/RDR3natives/tree/6b54aad8567c61c4884f1413b83691412f46bb17/namespaces/TASK), no licence file | In RDR2, scripts fishing_core and av_fishing_river use _GET/_SET_TASK_FISHING and _PED_FISHINGROD_HOOK_ENTITY to choose the hooked fish | Different game. Their hashes are not in the local GTA VI name tables or ViceHook's list | Lead only: GTA VI may also have a script-side hook assignment. Cited, not copied |
| [Astra XO save editor 101a25a](https://github.com/jazzbuzz/astraxo-gta6-save-editor/tree/101a25ac03cb7cbf846230967600204fd948c9cc), GPL-3.0 | Writes biggestcaught and totalcaught stat rows after the fact | Invented weights. Save data, not selection | Not applicable |
| Fan guides ([KeenGamer](https://www.keengamer.com/articles/guides/gta-6-fishing-guide-how-to-fish-and-catch-bigger-fish/), [Skycoach](https://skycoach.gg/blog/gta-6/articles/gta6-fishing-guide)) | Quote in-game help: large fish bite best at sunrise and sunset, and bad weather makes fishing harder. Lure decides which species can bite | No data or mechanism | Hypotheses for the next capture. Not evidence |

GitHub repository and code searches for GTA6 fish weight, GTA VI fishing script and ViceHook fishing natives, plus the 0x214712413F4F66B0 and SET_FISHING_BAIT hashes, found no GTA VI species-selection or weight-prediction implementation. Nothing was imported.

## Run it

```sh
python3 research/selection/synthetic.py captures/F03/syn --mode signal   # or null, cap
python3 research/selection/timeline.py captures/F03/run \
  --trace  <ViceTrace logs and excerpts> \
  --club   <ViceHook.log and events.log copies with Club landings> \
  --phase  <F02, F04b and F04c probe logs> \
  --labels captures/F03/labels.csv
python3 research/selection/score.py captures/F03/run --margin-ms 1000   # repeat 15000, 30000
python3 -m unittest discover -s research -p 'test_*.py'                # included in ./test.sh
```

[timeline.py](timeline.py) normalises three formats into one timeline and refuses an existing destination:

- **Traces.** It reads windows (`trace on/off: GET_ENTITY_MODEL`) with their logged-entity cap, fish models, the hand-bone query, the weight call and angler-side rod and blackboard calls. A landing is the first hand-bone query per entity within a session, the same signal the Club detector uses. A model window opened while one is still open starts a new session, and so does a clock reversal.
- **Club detector.** It reads `#n model KEY W lb` lines. One landing is counted per (Club session, sequence) across copies. Conflicting keys or weights for that pair stop the audit.
- **Probe phase rows.** A cast opens on phase 8. Phase 9 is the hook and phase 11 the catch screen. Any other phase closes the cast as landed, hooked-lost or failed.
- **Duplicate files.** Identical files, and files whose lines are all contained in a larger file (excerpts, live prefixes), are dropped and listed with the file that covers them.
- **Labels.** Columns are `local_time,species,oz,source,kind`. A label matches the latest landing from 60 s before it to 2 s after it. Clock-only matches spanning multiple sessions are excluded. Only `screenshot`, `live confirmed` and `species confirmed only` can supply ground truth. Labels from traces or from a later entity match are kept for audit and never used.

[score.py](score.py) scores leave one session out. Each landing is predicted only from events strictly before `landing − margin`. Negative margins are rejected. The scorer checks the timestamp returned by each predictor. There are three predictors:

- **prior:** the most common species in the other sessions;
- **recent:** the most recently first-logged fish entity in the same trace window;
- **majority:** the most common species among logged fish entities.

Weight is predicted as the predicted species' median in the other sessions. The scorer also reports the retrospective identity lead, which is the time from the landed entity's first sighting to the landing. That number needs the landing to know which entity was hooked, so it is not a prediction.

## Inputs and overlap

| Archive (private, counts only) | Files read | Duplicates dropped | Kept |
|---|---:|---:|---:|
| Model traces from the C01 archives | 14 | 12: two identical backups, plus ten files fully contained in another (one session copy, four per-catch excerpts, three research excerpts, two short VODKA traces) | 2: one parked probe covering two launches, 18:22–19:49 on 13 December, and one VODKA trace with no fish landing |
| Club detector logs | 34 | 5 identical. 27 landing lines repeated across overlapping copies | 50 unique landings in 22 Club sessions |
| F02, F04b, F04c probe logs | 12 | 4 live prefixes | 8, of which 4 had fishing rows |
| Owner observation labels | 15 rows | — | 11 independent, 4 excluded as trace-derived or later-match |

No Club landing falls inside the trace sessions' clock span, so no catch counts in both. The probe logs and the traces never overlap in time, so none of them has both a model identity and a phase.

## Eligibility and failed casts

| Population | Count |
|---|---:|
| Landings with ground truth | 60 of 61 (50 detector, 7 independent label, 3 trace entity at the reveal) |
| Excluded | 1: the hooked entity was never logged before the 40-entity cap, and its only label came from a later entity match |
| Landings with any pre-landing in-session signal | 10 of 60 (one probe, two sessions) |
| Trace landings whose window had already hit the 40-entity cap | 4 of 11 |
| Probe casts | 26: 16 hooked and landed, 0 hooked and lost, 10 never hooked |
| Casts with species or weight | 0. The probes log no model and the traces log no phase |

Failed casts cannot be tied to a species. 10 of 26 probe casts (38%) never hooked. A pause-free reel-in is indistinguishable from no bite in these rows.

## Held-out scores

The cutoff is landing minus margin. Trace landings only, with two sessions held out in turn:

| Margin | prior | recent | majority | recent coverage | median recent lead |
|---:|---:|---:|---:|---:|---:|
| 1 s | 6/10 | 4/10 | 2/10 | 10/60 | 13.3 s |
| 15 s | 6/10 | 5/10 | 2/10 | 10/60 | 19.1 s |
| 30 s | 6/10 | 0/2 | 0/2 | 2/60 | 66.8 s |

Over all 60 landings the prior is correct 22/60 times. By kind, the prior is 1/2 normal, 1/1 record, 0/1 mission and 20/56 unknown. The recent predictor is 1/2 normal, 0/1 record, 0/1 mission and 3/6 unknown. The kind is known for only 4 landings, so no split is interpretable.

Each trace landing had 12 to 34 fish entities logged before the cutoff, spanning 2 to 5 species. The retrospective lead of the landed entity was a median 22.8 s over 10 landings. It was usually not the newest sighting, so no causal rule picked it. The angler-side calls were 12–15 s before the landing in 4 of 5 cases, a plausible hook marker. They were traced in only four windows, and one of those was shared by two landings.

**Weight.** In all 8 traced weight calls the weight first appeared at the hand-bone query, with zero lead. Detector weights are logged at the landing. Species-median weight was off by a median 9.6 oz under the prior and 3.3 oz when the species was right.

## Synthetic controls

[synthetic.py](synthetic.py) fabricates the archive formats. The tests check:

- **signal:** the hooked fish is logged last. recent scores 12/12 with leads over 1 s.
- **null:** the hooked fish is logged first among random decoys. recent stays at or below 6/12 across five seeds.
- **cap:** the logger stops before the hooked fish. Identity stays missing, truth comes only from independent labels, and recent drops to chance.
- **leakage:** a later-match label naming another species never becomes truth.
- **late clue:** a perfect clue added after the cutoff changes nothing. A predictor that uses one raises an error.
- **duplicates:** identical, contained and partly overlapping copies count once.
- **casts:** the expected segmentation (2 landed, 2 hooked-lost, 1 failed, 1 open) and an unsampled cast start.

The real archives sit between the signal and null controls only by chance. Ten landings cannot separate them.

## Observed frequency and weight

These are landings, not rarity. One owner, few spots, mostly small saltwater lures.

| Species | Landings | Sessions | Weighed | p10 oz | p50 oz | p90 oz | Proposed rarity (design draft, not evidence) |
|---|---:|---:|---:|---:|---:|---:|---|
| Atlantic Spanish Mackerel | 22 | 13 | 21 | 15.4 | 25.0 | 34.2 | common |
| Stoplight Parrotfish | 17 | 13 | 17 | 16.4 | 22.0 | 34.1 | common |
| Common Snook | 14 | 5 | 14 | 63.4 | 84.9 | 105.8 | common |
| Atlantic Spadefish | 6 | 4 | 6 | 63.1 | 72.1 | 95.4 | common |
| Northern Red Snapper | 1 | 1 | 1 | — | 104 | — | uncommon |

Weights mix detector pounds converted to ounces with screenshot ounces. Club and trace sessions differ in spot and lure, which are not logged. Do not derive spawn odds or price bonuses from this table.

## Decision and next capture

Keep landing-only rewards and the landing detector as ground truth. The archives do not support a pre-landing species or weight prediction.

The smallest capture that could change this is one disposable-profile session at one spot with one lure, run only when the coordinator grants the live slot. Run the phase probe and the model trace together on one clock:

- trace GET_ENTITY_MODEL without the 40-entity cap, logging only fish keys;
- trace the angler rod and blackboard calls;
- trace the weight call;
- record the lure and the in-game time.

Aim for at least 20 casts, including no-bite casts, and repeat in a second session for hold-out. Score `recent` with the cutoff at the first angler call. Also test whether any entity gets a script call between hook and landing; this is the RDR2 hook-entity lead. Without a hook-time identity, keep rewards at landing.

## Limitations

- Two trace sessions, one owner, one afternoon. Spot, lure, time of day and weather were not logged, so the brief's comparisons by water, lure, region and time are impossible.
- The trace logger records only the first 40 distinct entities per window, so sightings are biased toward the start of each window.
- Session boundaries in the parked probe are inferred from an unterminated window. Use `--break HH:MM:SS` to override.
- Mission and record kinds come from four owner notes. Club landings carry no kind.
- Private archives, outputs and labels stay under ignored `captures/`. Only code, synthetic fixtures and aggregate counts are committed.
