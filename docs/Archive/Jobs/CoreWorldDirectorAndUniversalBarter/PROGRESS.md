# Progress — Core World Director, Population & Universal Barter

- **Status:** READY FOR USER LIVE TEST (Phases 0–5 + Post-Playtest Unification Tracks 1–5 COMPLETE)
- **Verified Automated Evidence:**
  - `psychopatzCore`: `PASS 38/38 lua | tier0=17/17` (including self-registering `Core.Gossip` `PickFreshRumor`/`MarkSpoken`/expiry/template LRU + `SocialFlavorClient` server-admitted `semantic_speech` pass-through); `pz_verify.py --kahlua --changed --severity WARNING` -> **0 errors, 0 warnings** (6 files).
  - `ProjectHoomans`: `acoustic_canhear_and_zero_drop_burn_test.lua`, `paced_runner_bubble_floor_and_street_convo_test.lua`, `multi_actor_mirroring_alarm_and_companion_reactivity_test.lua`, `single_queue_and_unified_transport_test.lua`, `survivor_barter_and_startup_pacing_test.lua`, `--tier 0` (`tier0=17/17`); `pz_verify.py --kahlua --changed --severity WARNING` -> **0 errors, 0 warnings** (11 files).
  - `DynamicTrading`: `PASS 20/20 lua | tier0=17/17` (including `DTLive` `presenceMode="abstract"` provider dispatch + `nativeSpec` position normalization, `CaravanEntry.onCommitted` -> `AdoptCanonicalCaravanGroup`, `INITIAL_ABSTRACT_CARAVAN_BUDGET = 3`, and self-registering `MarketGossip.lua`); `pz_verify.py --kahlua --changed --severity WARNING` -> **0 errors, 0 warnings** (6 files).
  - `MarketSense`: `PASS 18/18 lua | tier0=17/17` (read-only verification participant; unchanged).
  - `git diff --check`: Clean across all modified repos.
