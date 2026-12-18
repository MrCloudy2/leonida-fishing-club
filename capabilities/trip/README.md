# LOOP1 · Disposable practice trip

Run `capabilities/trip/test.sh` for the packaged replay or `./test.sh --phone` for the full suite.
The normal Club has no trip bootstrap. Build privately from the repository root with
`CLUB_RELEASE=... python capabilities/trip/build.py NEW_DIR ATLAS_JSON POINTS_JSON`.
Use the V02 release and a local atlas. Supply four private [x,y,z] triples named
`home` (Key Lento pier), `dock` (clear water beside Isla), `shop` (site 1)
and `dealer9` (dry ground near 9). The generated scripts contain coordinates.
Use only a guarded, independent V02 sibling, one trial per profile. Verify the
manifest before first use. Relaunch the same sibling without restaging to retain progress.

## Controller

1. Hold LB, point at the lower-right Equipment slot and cycle RT to Fishing Rod (3 of 3 on this checkpoint). Check the home pier if absent. The Squalo moors automatically near Isla. It supplies no rod.
2. Phone → Fishing Club → Navigate. Use left/right for tabs, up/down and two A presses for an action. Track a buyer, pier, boat or Parrotfish. The bearing is clockwise from north. Hide removes the objective. No route is set.
3. Fish normally with small saltwater. Release in game. Within 90 seconds of landing use Overview for release or a simulated keep. Each new landing supersedes the last offer. All guide fish qualify for this temporary comparison.
4. Walk up on foot and open with D-pad Right. A marks a fish, Sell previews the net, B cancels and a separate A confirms. The clubhouse buys legal stock for $85, the dealer buys off-book stock for $306. Check Stock for receipts. Buy the permanent $75 Mackerel lead on Leads and fish again.

## Boundaries

The existing Club journal, cooler, location registry, counter and ledger are shared.
A practice keep uses the session and sequence as its source and persists its class
in the existing legal bit. The shop rechecks eligibility when pricing. A lead
debit and its entitlement share one anchored ledger write. Starting funds are zero,
contracts are suspended and only the lead costs credit, so gross sale income equals
balance plus that debit. No physical retention, story wallet request, gear grant or
verified character identity. Story flow is a heuristic. The loaner belongs to the
disposable world and is discarded with it. Never reload mods during the trial.

## Evidence and reuse

- V02, 0.13.0, Xbox 1.0.2.1, VODKA 0.7.5. At a58c7bc the home Bombora reached the Isla entrance in about two minutes. Phone navigation and empty counter opened. The water probe passed and the Squalo could be driven but had no rod. At 9d351bd the disposable save resumed at Isla. The operator invoked the published Borrow action through the local phone inbox. The Bombora spawned 13 m away. The owner boarded and confirmed empty holders.
- [ViceHook 253970c](https://github.com/0x000NULL/vicehook/tree/253970c86cd931351a26370b34de96e5970820dd) (MIT) provides script-thread spawning, buffers and markers. Stay on V02. [0.14.2](https://github.com/0x000NULL/vicehook/releases/tag/v0.14.2) reduces mission polling stalls and adds experimental in-frame drawing. Its native ABI list and Lua signatures match V02 byte for byte. Test a rebuilt fork separately.
- [Boatworks](https://github.com/sjackp/brians-boatworks-marina/tree/b16cc790a32df8d1f84c9167d39218614be05ac0) (all rights reserved) is a marina purchase system. Avoid its lift and reuse no code. GitHub fishing results included EasyFishing and FiveM icons, neither supplies a usable rod. The mod listing returned no content. [Missing rod reports](https://gta6walkthrough.org/guides/fishing-rod-locations/) suggest the wheel, locker and trunk. The owner found Fishing Rod in Equipment 3 of 3 aboard the Bombora. No purchase was required.
