# Progress: EN Offline Stress Lab, Affective Fallback & Dataset Distillation (`K6-0`–`K6-4`)

## Status
- **Current State:** `K6-2 COMPLETE - READY FOR K6-3`
- **Active Next Chunk:** **Phase `K6-3`** — Add EN-only collision-checked synonym mining tool (`mine_dataset_candidates.py` over OEWN CC-BY 4.0 + Moby Public Domain, 1993 filter), fold curated high-value aliases into EN lexicons/intents/surface packs, and unify `--triage-misses` (`convo_sandbox.py` + `ingest_telemetry_to_dataset.py`).

## Verified Live Baseline (Captured Before Execution)
| Repository | Branch | HEAD | Worktree Note |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `72964eb5` | Clean (`K1`–`K5` complete; `13` input lexicons / `593` entries / `1,721` aliases; `4` surface packs / `30` keys / `167` words; `43` social intents; `301/301` NLU eval, `0/24` OOD FP; `6/6` non-vacuous `--eval-roleplay`; `995` audited pools = `0` findings) |
| `ProjectHoomans` | `main` | `033306b96` | Clean (`K1`–`K5` complete; `45` companion intents; `TurnPipeline.lua` + `PHFactProviders.lua` wired live; `0` files `> 350` LOC in `SemanticCatalog`) |
| `DynamicTrading` | `main` | `03483ddd` | Clean (`15` trader intents; `DTFactProviders.lua` + `TurnPipeline.lua` wired live; `dt_standalone` `27/27` & `dt_expanded` `27/27` PASS) |

## Scope Guardrails
- **Language:** Strictly **English (`EN`)** only (no Tagalog / non-EN dataset extraction yet).
- **Hard Budgets:** Combined boot RAM `<= 1.6 MB` (`AffectLexicon_EN* <= 250 KB`), `<= 20 KB` heap drift across 100-turn `--stress-soak`, `p95 < 2.0 ms/turn`, `0` extra ModData save bytes, `< 1.5%` `--stress-ood` FP over `1,000` CLINC150 queries (`0%` false `ATTACK`/`INSULT`/`GIFT`/`TRADE`), `100%` `--stress-autocomplete`.

## Phase Tracker
- [x] **`K6-0`** (`psychopatzCore` -> `ProjectHoomans`): Closed all 3 post-`K5` live edge cases (`don't shoot, i'm friendly` -> `HOLD_FIRE(90%)`, `wm.recentBeat` + `WM.RecordBeat` threat bridge into `core.perception_threat` + grounded unarmed/unknown fallbacks for `AMMO_CHECK`/`TACTICAL_ASSESS`/`WEAPON_CHECK`, `forget the deadheads, get in the car` -> `BOARD_VEHICLE(90%)` ahead of `FETCH`, `can we take them?` -> `TACTICAL_ASSESS(88%)`) + pure-data EN indirect-speech & litotes normalization (`PsychopatzSemanticEnglishNLP_Indirect.lua` + `_DataEN.lua`, all touched runtime Lua files `<= 350` LOC). Verified `301/301` NLU eval, `6/6` roleplay, Core `43/43` + `tier0=18/18`, PH `tier0=18/18`, DT `27/27` standalone & expanded, `0` Kahlua2 warnings.
- [x] **`K6-1`** (`psychopatzCore@38dcd699`): Committed CC-BY 3.0 CLINC150 `1,000`-query OOS split + license (`clinc150_oos.json`, `LICENSE_clinc150_CCBY3.txt`) and built the 6-mode EN Offline Stress Lab (`stress_lab.py`, `sandbox_worker.lua` RPCs, 6 CLI flags in `convo_sandbox.py`) with per-stage attribution. Captured live baselines feeding `K6-4`: `--stress-surface` PASS (`3,520` expansions, `0` issues), `--stress-bot` `4/6`, `--stress-autocomplete` `101/112` (`90.2%`), `--stress-soak` (`311.8 KB` drift, `106.1 ms` p95 from `ConceptMatcher`/`FuzzyMatcher` multi-token fuzzy scans), `--stress-ood` `156/1,000` FP (`7` dangerous), `--stress-fuzz --seed 42` `1,778/2,100` (`84.67%`).
- [x] **`K6-2`** (`psychopatzCore` -> `ProjectHoomans`, `DynamicTrading` verified): Distilled MIT VADER + Apache-2.0 GoEmotions via `compile_affect_lexicon.py` (`--check`, strict 1993 blocklist, `1,250` words / `260` cues across `3` shards `<= 600` entries, `+158.4 KB` RAM `<= 250 KB`; total all lexicons `1.300 MB <= 1.6 MB`) + `SurvivalAffordances_EN` (`67` entries, `+19.2 KB`) + `AffectiveFallbackScorer.lua` (`249 LOC`, `0.028 ms/query`, `0/1,000` CLINC150 FP) wired strictly inside `TurnPipeline.lua` + personality/bond/mood-gated `social_affect_fallback.lua`. Verified Core `44/44` + `tier0=18/18`, PH `tier0=18/18`, DT `27/27` standalone & expanded, `301/301` NLU eval, `6/6` roleplay, `1,003` audited pools = `0` findings, `0` Kahlua2 warnings.
- [ ] **`K6-3`** (All 3 Repos): Add EN-only collision-checked synonym mining tool (`mine_dataset_candidates.py` over OEWN CC-BY 4.0 + Moby Public Domain, 1993 filter), fold curated high-value aliases into EN lexicons/intents/surface packs, and unify `--triage-misses` (`convo_sandbox.py` + `ingest_telemetry_to_dataset.py`) + local commits.
- [ ] **`K6-4`** (All 3 Repos): Stress-driven fix pass closing every real fuzz, CLINC150 OOD, autocomplete, surface, bot, and soak defect; expand `--eval-nlu` (`330+`, `100.0%`); pass all 6 Stress Lab modes + full 3-repo strict/Lua/Tier-0/Kahlua2 gates & close (`READY FOR USER LIVE TEST`).
