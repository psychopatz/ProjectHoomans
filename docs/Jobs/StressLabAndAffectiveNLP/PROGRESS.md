# Progress: EN Offline Stress Lab, Affective Fallback & Dataset Distillation (`K6-0`–`K6-4`)

## Status
- **Current State:** `READY FOR USER LIVE TEST`
- **All Phases (`K6-0` -> `K6-4`):** Complete and verified green across all 3 repos (`psychopatzCore`, `ProjectHoomans`, `DynamicTrading`).

## Verified Live Baseline -> Final Commits
| Repository | Branch | Starting Baseline | Final HEAD | Worktree Status |
| :--- | :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `72964eb5` | `a8576b5a` | Clean |
| `ProjectHoomans` | `main` | `033306b96` | *(committed with this update)* | Clean |
| `DynamicTrading` | `main` | `03483ddd` | `d0dcf10a` | Clean |

## Scope Guardrails (All Honored)
- **Language:** Strictly **English (`EN`)** only (zero Tagalog / non-EN dataset extraction).
- **Schema & Save Bytes:** `PsychopatzSemanticIR v1`, `Dialogue v1`, `TopicRegistry v1`, `0` extra ModData save bytes, pure-data Lua only (`0` `.convo` files), pure ASCII (`-`), 1993 Knox Country voice.
- **Permissive Licenses Committed:** `MIT` (VADER), `Apache-2.0` (GoEmotions), `CC-BY 3.0` (CLINC150 OOS), `CC-BY 4.0` (OEWN), Public Domain (Moby).

## Final Metrics & Gate Verification (`K6-4` Closure)
| Gate / Mode | Target | Baseline (`K6-1`) | Final (`K6-4`) | Status |
| :--- | :--- | :--- | :--- | :--- |
| `--eval-nlu --repo all --strict` | `330+`, `100.0%`, `0` OOD FP | `301/301` (`0/24` OOD) | **`343/343` (`100.0%`), `0/31` OOD FP** | **PASS** |
| `--eval-roleplay` | `6/6` non-vacuous | `6/6` | **`6/6` PASS** | **PASS** |
| `--stress-fuzz --seed 42` | `>= 94.0%`, `0` false `INSULT`/`ATTACK` | `84.67%` (`32` danger) | **`2,054/2,135` (`96.21%`), `0` danger** | **PASS** |
| `--stress-ood` (1,000 CLINC150) | `< 1.5%` FP, `0` dangerous | `156/1,000` (`15.6%`, `7` danger) | **`8/1,000` (`0.8%`), `0` danger, `0` err** | **PASS** |
| `--stress-soak` (2,400 turns) | `<= 20 KB` drift, `p95 < 2.0 ms`, `0` err/dupes/stuck | `311.8 KB`, `p95=106.1 ms`, `120` dupes | **`9.9 KB`, `p50=0.938 ms`, `p95=1.299 ms`, `0` err/dupes/stuck** | **PASS** |
| `--stress-surface` | `0` broken, `maxSlots <= 3` | `3,520` exp, `0` issues | **`11` pools, `3,520` exp, `maxSlots=2`, `0` issues** | **PASS** |
| `--stress-bot` | `6/6` journeys, `0` failures | `4/6` | **`6/6` journeys (`21` turns), `0` failures** | **PASS** |
| `--stress-autocomplete` | `100.0%` execution parity | `101/112` (`90.2%`) | **`102/102` (`100.0%`)** | **PASS** |
| `lua5.1` Boot RAM (All Lexicons) | `<= 1.600 MB` (`AffectLexicon <= 250 KB`) | — | **`1,346.8 KB` (`1.315 MB`); `AffectLexicon = 139.2 KB`** | **PASS** |
| Audits (`lexicon`/`shortcuts`/`all`/`ui`/`affordances`) | `0` errors / `0` findings / `10/10` | — | **`0` err, `0` warn, `1,003` pools `0` findings, `10/10` affordances** | **PASS** |
| Compilers (`compile_lexicon` / `compile_affect_lexicon`) | `--check` deterministic, `0` collisions / era leaks | — | **`13` input + `4` surface + `3` affect shards + `67` affordances OK** | **PASS** |
| Repo Suites (`Core` / `PH` / `DT`) | All PASS + Tier 0 + `dt_standalone` & `dt_expanded` | — | **Core `44/44`+`18/18`, PH `7+7+1`+`18/18`, DT `27/27` both profiles** | **PASS** |
| Kahlua2 Lint & LOC | `0` WARNING+ (`pz_verify`), `0` touched runtime Lua `> 350` LOC | — | **`26/26` files `0` err / `0` warn; max touched runtime LOC `348`** | **PASS** |

## Phase Tracker
- [x] **`K6-0`** (`psychopatzCore@501ac7da` -> `ProjectHoomans@1828e0faa`): Closed all 3 post-`K5` live edge cases (`don't shoot, i'm friendly` -> `HOLD_FIRE(90%)`, `wm.recentBeat` + `WM.RecordBeat` threat bridge into `core.perception_threat` + grounded unarmed/unknown fallbacks for `AMMO_CHECK`/`TACTICAL_ASSESS`/`WEAPON_CHECK`, `forget the deadheads, get in the car` -> `BOARD_VEHICLE(90%)` ahead of `FETCH`, `can we take them?` -> `TACTICAL_ASSESS(88%)`) + pure-data EN indirect-speech & litotes normalization (`PsychopatzSemanticEnglishNLP_Indirect.lua` + `_DataEN.lua`).
- [x] **`K6-1`** (`psychopatzCore@38dcd699`): Committed CC-BY 3.0 CLINC150 `1,000`-query OOS split + license (`clinc150_oos.json`, `LICENSE_clinc150_CCBY3.txt`) and built the 6-mode EN Offline Stress Lab (`stress_lab.py`, `sandbox_worker.lua` RPCs, 6 CLI flags in `convo_sandbox.py`) with per-stage failure attribution.
- [x] **`K6-2`** (`psychopatzCore@8bcd6abc` -> `ProjectHoomans@d5922c8db`): Distilled MIT VADER + Apache-2.0 GoEmotions via `compile_affect_lexicon.py` (`--check`, strict 1993 blocklist, `1,250` words / `260` cues across `3` shards `<= 600` entries, `139.2 KB` RAM `<= 250 KB`) + `SurvivalAffordances_EN` (`67` entries, `18.5 KB`) + `AffectiveFallbackScorer.lua` (`249 LOC`, `0/1,000` CLINC150 FP) wired strictly inside `TurnPipeline.lua` + personality/bond/mood-gated `social_affect_fallback.lua`.
- [x] **`K6-3`** (`psychopatzCore@daf07517` -> `ProjectHoomans@033d41d54` -> `DynamicTrading@d0dcf10a`): Added EN-only collision-checked synonym miner (`mine_dataset_candidates.py` over OEWN CC-BY 4.0 + Moby Public Domain + licenses), folded curated EN aliases across input lexicons, surface packs, and all 3 intent datasets, and unified `convo_sandbox.py --triage-misses` with `ingest_telemetry_to_dataset.py`.
- [x] **`K6-4`** (`psychopatzCore@a8576b5a` -> `ProjectHoomans` HEAD): Closed every real defect surfaced by all 6 Stress Lab modes (first-byte+length fuzzy bucketing, O(1) interior transposition recovery, pragmatic annotator domain guards, verb-frame interrogative/OOD guards, compound social-lead recovery, `Dialogue_Select`/`Dialogue_Compose` split + consecutive-line anti-repeat loop fix, `PsychopatzSemanticParser_Cache` capability+dialogueState parse caching, `Registry_Index` zero-closure candidate lookup, `Policy_Core`/`Policy_IntentBranch` `COVER_ME` + `TRADE_OPEN` routing, `WM.PreResolve` before `WM.ResolveQUD`, expanded `--eval-nlu` to `343/343` with `k6_stress_and_affect_cases.json`). All 3 repos verified green & clean on `main`.
