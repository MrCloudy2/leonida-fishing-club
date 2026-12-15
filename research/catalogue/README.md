# C01 · Species catalogue and field guide audit · 15 December 2026

Offline audit of the 35 Club keys in [species.txt](../../Club/species.txt) and [guide.txt](../../Club/guide.txt) at a5ad581. No production table was changed. No game, launcher, service, save or gameplay was used. Live checks remain pending and belong to whoever holds the live slot.

## Run it

```sh
python3 research/catalogue/validate.py --summary          # audit the production tables
python3 research/catalogue/validate.py --root research/catalogue/fixtures/pass
python3 -m unittest discover -s research -p 'test_*.py'   # included in ./test.sh
```

The validator reads the Club tables read-only and checks:

- every species and guide row against the strict form of the Lua patterns in Club/main.lua, because gmatch silently skips or mangles malformed rows and a duplicate key silently overwrites the first;
- duplicate keys and names, species without a guide row, guide rows without a species, CRLF line endings;
- tier within the licence table parsed from main.lua (currently 1–3), integer price 1–1000, lure from the known set, and the `X or y water*` conflict form;
- each key against the MurmurHash3 model key of its model name in [models.csv](models.csv), so a mistyped key cannot pass;
- each guide lure against the three public lure tables in [lures.csv](lures.csv). Disagreeing sources require an asterisk. A lure that contradicts every source fails;
- the [evidence table](evidence.csv): one row per key, known grades, a local capture reference for every `observed` grade, spawn observed whenever a landing is, and an asterisked lure recorded as `conflict`;
- candidates (bluefin, sailfish, goliath grouper) stay out of species.txt and guide.txt until a landing is observed.

[fixtures/pass](fixtures/pass) is a three-species synthetic tree. Each directory under [fixtures/fail](fixtures/fail) overlays one or two files on it and names the expected error in expect.txt. There are 20 failing cases, including duplicate keys, a missing guide, tiers 0 and 4, prices 0 and 5000, a decimal price, a wrong hash, a promoted candidate and an unrecorded lure conflict.

## Result

0 errors and 0 warnings on main. All 35 keys equal the model key of a `crf_` model in the ped catalogue. Each model's discoverable name is a script literal and its English label matches the Club name, including Candy Fish (sugarfish) and Leonida Gar (gar_florida), which were previously inferred. The guide lures agree with all three public tables except Atlantic Thread Herring and Greater Amberjack. Those are already asterisked. Tiers and prices are Club design choices and are only range-checked.

## Evidence grades

Each key has seven stages: model, label, spawn, lure, fight, animation (the fish-in-hand bone query) and landing.

| Grade | Meaning |
|---|---|
| observed | Seen in a local capture from this project's test profiles (L refs). |
| static | Present in game metadata or decrypted script literals as extracted by a tool (S refs). Not runtime behaviour. |
| claimed | Stated by a public guide or tool (P refs). Not checked locally. |
| conflict | Public claims disagree. |
| unknown | No evidence found. |

Totals over the 35 Club keys:

| Stage | observed | static | claimed | conflict | unknown |
|---|---:|---:|---:|---:|---:|
| model | 9 | 26 | | | |
| label | 4 | 31 | | | |
| spawn | 9 | | 26 | | |
| lure | 0 | | 33 | 2 | |
| fight | 6 | | | | 29 |
| animation | 5 | | | | 30 |
| landing | 6 | | | | 29 |

No local capture records which lure was fitted, so no lure is observed. Landings were observed for Atlantic Spanish Mackerel, Stoplight Parrotfish, Atlantic Spadefish, Common Snook, Northern Red Snapper and Yellowtail Snapper. Atlantic Thread Herring, Spotted Moray Eel and Permit were only seen as world entities. The other 26 have no local runtime evidence.

## Sources

| Ref | Source and revision | Mechanism | Limits | Decision |
|---|---|---|---|---|
| L1 | Club detector landings.txt, 14 files from 8 sessions on the isolated VODKA and LarpCity profiles, build 1.0.2.1 | Model key and weight correlated with the hand bone query | 36 distinct key and weight pairs. Backup copies overlap, so these are not independent catches. Lure and spot were not logged | Counts only. Raw files stay local |
| L2 | Owner observation log kept outside Git, 15 rows | Screenshot of the HUD species and weight, plus trace estimates | One afternoon. No spot or lure column | Counts only |
| L3 | Local GET_ENTITY_MODEL and weight traces, 14 files | Script-thread trace of nearby fish entities | An entity near the player is not a bite or catch | Counts only |
| S1 | [DurtyFree peds.json at d8c6bc8](https://github.com/DurtyFree/gta-vi-data-dumps/blob/d8c6bc8dfaa7c1456336f5fdaf74aca85a457e13/peds.json), SHA-256 abb5fa8f…5409 | Ped metadata dump: model, discoverable name, capsule, health config | No licence. Static metadata. Says nothing about pools, lures or weights | Model and discoverable names are copied to models.csv as identifiers only. No other fields |
| S2 | Local scripthook-vi NativeDB name tables for build 1794606036, commit 013488c (modpapi/scripthook-vi returned 404 on 15 December 2026) | `seen_in` marks a 64-bit model key found in decrypted script literals | Name coverage is partial. Absence is a lead, not proof | Cited facts only. GPL-3.0, nothing copied |
| P1 | [LeonidaPedia fishing guide](https://www.leonidapedia.wiki/guides/fishing), updated 5 December 2026 | Size and water classes read from game files. The lure is the site's own name match | The site says the files show no spots, bite rules or whether another lure works | Used for lure comparison |
| P2 | [Leonida Toolkit](https://leonidatoolkit.com/guides/fishing/), updated 3 December 2026 | Compiled from KeenGamer, ScreenRant, Shacknews and TimeSaver | “Nothing was tested in the game by us” | Used for lure and location comparison |
| P3 | [Palm Underworld](https://www.gtavl.com/news/gta-6-fishing/), updated 5 December 2026 | Summarises IGN | Second-hand. No lure for Black Drum, water only for Spanish Mackerel | Used for lure comparison |
| P4 | [MeowDB fishing log](https://meowdb.com/gta6/wildlife/fishing), updated 4 December 2026 | In-game log text and footage | Lure given for two species only. Calls the herring small | Cross-check only |
| P5 | [GTA Boss bluefin page](https://www.gtaboss.gg/gta-6/animals/atlantic-bluefin-tuna), undated | Study instructions, open sea | All rights reserved. No catch claim | Cited only |
| P6 | [Astra XO save editor at 101a25a](https://github.com/jazzbuzz/astraxo-gta6-save-editor/tree/101a25ac03cb7cbf846230967600204fd948c9cc): docs/community-reference/animals.md and engine/contrib/fishing_log.py | Discoverable label table. The fishing log writes `biggestcaught.<discoverable>` stat rows for the 35 Fishing-tab species | GPL-3.0. The fishing weights are invented, as its own comment says. Its comment pairs Salt Fish with Candy Fish, which is wrong | Labels and the 35-name set cited. No code or data copied |

Also reviewed: [LibertyCity map markers](https://libertycity.net/map/gta6/1845-atlantic-thread-herring.html) place the herring at Washington Beach and the amberjack at Dalton Island, with no lure. Their terms prohibit copying, so nothing was taken. EasyFishing is unchanged at 5356af6 and has no species logic. GitHub repository searches on 15 December 2026 for GTA6 fishing, GTA VI fishing, ViceHook fish, GTA6 fish species, animal index and discoverable returned no fishing or field-guide mod. Code search for discoverable_name_tuna found only save tools. No comparable mod adds species or a field guide, so there is nothing to reuse beyond the cited facts.

## Atlantic bluefin tuna and Yellowfin Tuna

| Stage | Yellowfin Tuna (E3B9AC6FEE19E020) | Atlantic bluefin tuna (60484B4C8192A3B9) |
|---|---|---|
| Model | Static. crf_tuna_yellowfin_m_00 is in S1 and is a script literal in S2 | Static. crf_tuna_bluefinatlantic_m_00 is in S1 and the archive table, but **not** a script literal |
| Label | Static. discoverable_name_tuna_yellowfin is a script literal | Static. discoverable_name_tuna_atlanticbluefin exists in S1 and P6. No script literal |
| Metadata | health_water_animal, like 39 other catchable and ambient fish | health_large_water_animal, shared only with sailfish, goliath grouper, swordfish and three sharks |
| Spawn | Claimed west of Tola Bay (P2, P3) | Claimed as an open-sea study animal (P5) |
| Lure | Claimed large saltwater by P1, P2 and P3 | Unknown. No source names one |
| Fight, animation, landing | Unknown locally | Unknown. Absent from every 35-fish list and from P6's Fishing-tab stat rows |

All 35 Club models and their discoverable names are script literals. Of the 18 other aquatic models only the five sharks are both, so this is necessary rather than sufficient for a catchable fish. Bluefin metadata places it with the large non-angling animals. Treat it as a study animal and keep it out of quests and the discovery count. Only an observed landing would change this.

## Lure conflicts

| Species | P1 | P2 | P3 | Static | Local |
|---|---|---|---|---|---|
| Atlantic Thread Herring | Small saltwater | Large saltwater | Large saltwater | Capsule fish_small, PS_SMALL | World entities in one trace, no landing |
| Greater Amberjack | Large saltwater | Small saltwater | Small saltwater | Capsule fish_large, PS_MEDIUM_LARGE | None |

P1 derives its lure from the game's size class, which agrees with the capsules. P2 and P3 are second-hand from commercial guides and may share one swapped row, so two sources against one is not a majority. A capsule is a collision shape, not a lure rule. Keep both asterisks. The test plan below can settle them.

Location suggestions mostly agree. Exceptions to note in the next guide revision: Stoplight Parrotfish (Gambit Bay, or south-east of the Shoeless Keys in P3), Atlantic Thread Herring (off Vice Beach; Washington Beach on LibertyCity; west coast in P4) and Candy Fish, which P1 lists with no lure. S2 has a script literal prop_am_baits_lure_fw_ambrosia_l_01a passed to _SET_FISHING_BAIT, which supports a special Ambrosia lure as a static lead.

## Minimal new-species test plan

No live step runs until the coordinator grants the slot. The VODKA upgrade currently holds it.

1. **Offline gate.** Add the candidate to models.csv and evidence.csv only. Run the validator. It must still reject the key in species.txt.
2. **Static check.** In a local metadata copy, look for the model or discoverable name in fishing pools, script literals and stat rows. If none, stop and record a static negative.
3. **Live, read-only, disposable save.** Use the existing landing detector with no table change. At the claimed spot record lure, time, every bite, loss and landing for at least ten casts per lure and two sessions. Log the model key with the bone query.
4. **Acceptance.** Need two landings in separate sessions with model key, HUD label and weight, plus one release and one loss without errors. Save and reload, and check the Fishing tab entry.
5. **Lure conflicts.** Run the same protocol at the herring and amberjack spots with both small and large saltwater lures. Count landings per lure. One landing with a lure shows it can work. It does not show the other cannot.
6. **Only then** add a guide row with a tier and price, and leave quests and the discovery count to a separate review.

## Limitations

- Local captures came from a few sessions at a few spots. Counts are not rates.
- S2 comes from a local clone whose upstream is not publicly reachable. Anyone without it can still run the validator but cannot reproduce that column.
- The lure columns are normalised to `Size water`. The site wording is shortened. Public pages can change without notice. Re-check dates before relying on them.
- models.csv includes only identifiers needed for hash checks. No game files, saves, traces or third-party text are in Git.
