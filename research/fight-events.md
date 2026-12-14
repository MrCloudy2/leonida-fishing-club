# F01 · Fight events

## Survey · 14 December 2026

Following [the mod survey](prior-art.md), checked upstream heads, releases and source before replay. Searches for GTA VI fishing struggle and recovery events across GitHub, mod listings (gta6mods.sh and vicemods6.com) and discussions found no labelled timing dataset or validated event API.

- [EasyFishing v1.0.0 and HEAD](https://github.com/Koma431/GTA6-EasyFishing/blob/5356af64d990539f43f6754773cb7d843b0d31d6/EasyFishing.cpp) (MIT) treats struggle drag, non-struggle pull, payout, angle escape and hooked snag escape separately. Preserve separate labels. Its changes would confound baseline timing and cannot classify individual losses.
- [ViceHook SDK HEAD](https://github.com/0x000NULL/vicehook/blob/baeb45c9808c0c88f282f239c06ed4e7868732cb/sdk/inc/natives.h) (MIT, NativeDB CC BY 4.0) still exposes a reel setting and unnamed entity getter. [Latest release 0.9.1](https://github.com/0x000NULL/vicehook/tree/55c9e14022916b235c82b52831ae89489f746758) postdates our [0.9.0 observations](../capabilities/reeling/observation.md). No named struggle/calm pair found. Reuse the project's F04b parser and memory classification only. No upstream code, binaries or new dependencies.

## Reproduction

Use a fresh destination for each run. Keep manual and synthetic datasets separate.

```sh
mkdir -p captures/F01
python3 research/fight_events.py research/fight-example.jsonl captures/F01/example
python3 research/fights.py captures/F01/example/fights.csv
python3 -m unittest discover -s research -p 'test_fight_events.py'
./test.sh
./capabilities/reeling/test.sh
# Private recording only
python3 research/fight_events.py --f04b captures/F04b/run2.log captures/F01/recorded
python3 research/fights.py captures/F01/recorded/fights.csv
```

- `fights.csv` uses the existing [fights.py](fights.py) schema. Only the first burst contributes, at most once per cast. A missing calm leaves an empty field. Never substitute time to loss.
- `audit.jsonl` retains each timeline with its source, all bursts, response and steering coverage, exclusion reasons and any extra metadata. Keep it private.
- `counts.json` reports eligible and excluded totals separately. Reasons overlap. Count each excluded cast once. Duplicate IDs or malformed JSON abort the run. Treat a directory without a completed counts file as incomplete and rerun into a new one. Removing the generated directory rolls back the analysis. No gameplay, controls, saved state or other mods are affected.

## Annotation contract

Use one JSON object per line as in [the fabricated example](fight-example.jsonl). Supply a unique session-qualified cast ID in `cast`, plus `spot`, `lure`, `mode`, `source` (manual or synthetic) and `events`. Retain the video reference, cue definition, observer and FPS as additional fields. Each event is a triple of elapsed integer milliseconds since casting, kind and value in chronological order. Use an empty string for a mark with no value. Ties follow file order.

| Kind | Value and interpretation |
|---|---|
| bite, struggle, calm | Empty. Mark the observed bite, sustained cue onset and return to calm. Pair every recovery with its onset. An unresolved final burst is allowed. |
| reel | on, off or unknown. Record deliberate action, including the initial state and every change. |
| steer | neutral, left, right or unknown. Record initial direction and every change. |
| boat | Empty. Timestamp a visible under-boat obstruction associated with the loss. |
| gap | Reason or clock deltas. Exclude the whole cast, with no interpolation. |
| end | landed, snap, escape, loss, cancel, interrupted or no-bite. Use snap only for an observed break. A generic loss stays unknown unless marked with a post-bite boat obstruction. Explicit snap or escape takes precedence. |

States persist until changed, so annotate gaps instead of assuming continued action across missing footage. Require known steering through the first response and reeling before the cue. A release within 250 ms sustained until the earliest of calm, end or two seconds counts as pause. Continuous reeling to that boundary counts as reel. A change at the boundary belongs to the next interval. Exclude late releases, early resumption, missing labels, interruption, no bite and inconsistent chronology. Never substitute a later burst for a missing first response. The 250 ms allowance is a pilot convention. Review borderline frames and test sensitivity before comparing groups. An observed cancel is an ending, unlike an interrupted recording.

## Coverage and limits

**Fabricated data.** The example produces two eligible casts and one no-bite exclusion. The pause cast has two bursts and contributes a single 1,218 ms recovery. The reel cast ends with obstruction and no observed calm. The existing summarizer accepted both outputs, including the header-only archive CSV.

Nine synthetic scenarios cover no bite, two bursts, deliberate pause, reeling through, line break, escape, boat obstruction, recording interruption, unclear loss and mixed response. Sample each mark at the first frame at or after its original time, rounded to integer milliseconds. Labels and exclusions matched across all 27 runs. The tests compare 52 timestamps per rate and check recovery delays, including the later burst.

| FPS | Maximum timestamp error (ms) | Maximum recovery delay error (ms) |
|---|---:|---:|
| 20 | 49 | 18 |
| 30 | 32 | 18 |
| 60 | 16 | 8 |

These are fixture results. Events closer than one frame can collapse and a response near the reaction cutoff can change classification. No human annotation error is measured here.

**Archived F04b only.** Replayed the [six-fight baseline](../capabilities/reeling/observation.md) offline. Use the first phase 8 or 9 sample as segment time zero and retain its clock origin. Segment numbers identify observations within this recording, not confirmed cast IDs. Preserve the exit phase. Split on a return to 8 from 9, epoch or mode change, restart, malformed row or clock reversal. Flag a wall or game delta over 150 ms or a non-advancing game clock. Coverage stops at the exit from the lure/fight sequence, excluding result-screen gaps.

- 13 segments, zero eligible, 13 excluded. Seven returned from 8 to 4 without an observed hook, including one gap of 1,600 ms wall versus 34 ms game time. Six progressed from 8 through 9 to 11, three each on raw settings 1 and 0. No within-fight gap exceeded 79 ms wall time.
- All 2,108 phase-9 samples are retained as memory observations. The F04b classifier reported 1,514 inward, 578 idle, 15 outward and one ambiguous reading. Rod bit 3 changes remain separate candidate marks. A break bit is never exported as a snap.
- The recording lacks cast-specific spot/lure labels, independently timed bite, sustained cue, deliberate reel and steering actions, and verified terminal annotations. A phase boundary, rod bit, line movement or direction cannot supply them. No estimate of recovery, tension, fatigue, loss cause or snap probability is justified.

## Five-minute pilot for a separately authorized session

1. **0–1 minute.** Pick one open-water spot, lure, control mode and frame cap. Synchronize gameplay and a view of the hands with one visible action. Define a sustained visual or audible struggle cue and the matching return to calm before playing.
2. **1–4 minutes.** Capture one pause cast and one reel cast if time permits. Continue in reel, pause order if feasible. Keep steering comparable. At the first cue either release until calm or two seconds, or keep reeling for the same window. Resume ordinary play. Keep misses and naturally occurring losses. Never force a break.
3. **4–5 minutes.** Save the clip privately and note context and any missing intervals. Later mark bite, initial controls, changes, each cue and calm, any under-boat contact and the visible ending on the same clock. A second observer can label cues blind to the intended action. Run the normalizer and inspect exclusions before comparing the pair. Repeat in another session before inferring an effect.
