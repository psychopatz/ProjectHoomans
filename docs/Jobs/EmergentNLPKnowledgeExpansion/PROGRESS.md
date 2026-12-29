# Progress: Emergent NLP Knowledge Expansion & Conversational Coherence

## Status
- **Current State:** `READY FOR USER LIVE TEST`
- **Active Next Chunk:** In-game SP/MP live playtest verification of `K1`–`K5` (`301/301` `--eval-nlu --repo all --strict`, `0/24` OOD FP, non-vacuous `6/6` `--eval-roleplay`, all 8 modules wired live via `TurnPipeline.lua`).

## Verified Live Baseline (Captured Before Execution)
| Repository | Branch | HEAD | Worktree Note |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `db74a127` | Clean (`S1`–`S5` complete; `10` input lexicons / `559` entries / `1,537` aliases; `1` surface lexicon / `17` keys / `118` words; `28` social intents; `211/211` NLU eval, `0/14` OOD FP; `40/40` social+semantics) |
| `ProjectHoomans` | `main` | `f1d077991` | Clean (`S1`–`S5` + polish complete; `28` companion intents; `31` `SemanticCatalog` files all `<= 350` LOC; `6/6` targeted + `7/7` anim + `1/1` `mp_server_file_guard` PASS) |
| `DynamicTrading` | `main` | `1c21e816` | Clean (`5` trader intents; `dt_standalone` `26/26` & `dt_expanded` `26/26` PASS; `988` audited pools = `0` findings) |

## Verified Pre-`K1` Unscripted Roleplay Stress-Test Baseline (31 Lines, 4 Scenarios)
- **Pass Rate:** `16/31` (~`52%`) immersive; `15/31` (~`48%`) broke immersion (`6` precedence hijacks + `9` knowledge-pack gaps + dry `"Okay."` `DEPOSIT_STORAGE` ack + back-to-back duplicate OOD lines).
- **Target After `K1`–`K4`:** `6/6` multi-turn `--eval-roleplay` scenarios (`100%`), `300+` `--eval-nlu --repo all` (`100%`, `0` OOD FP), `13` compiled input lexicons, `4` surface lexicon packs, `100+` combined intents across Core/PH/DT, `0` strict audit findings, `0` Kahlua2 warnings.

## Phase Tracker
- [x] **`K1`** (`psychopatzCore` -> `ProjectHoomans`, `DynamicTrading` verify): Fix all 6 precedence hijacks, add `negatedSpan`/`modality`/`hedge`, `DialogueStateReranker`, typed multi-entity anaphora (`lastPerson`/`lastItem`/`lastPlace`/`lastThreat`) + elliptical substitution, `clarifyStreak` anti-loop ladder, `SocialDefaultRouter.RegisterRoute`, and grievance-aware `SocialApology` on compound apology turns + local commits.
- [x] **`K2`** (All 3 Repos): Expand `trader_intents.json` (`5 -> 15`), `companion_intents.json` (`28 -> 45`), `social_intents.json` (`28 -> 43`); add `tactics_and_vehicles_en.json`, `medical_and_wounds_en.json`, `trade_and_economy_en.json` (`13` input domains, `593` entries, `1721` aliases); expand `surface/*.json` (`surface_combat_en`, `surface_trade_en`, `surface_survival_en`) + grounded pure-data `Dialogue` pools + local commits.
- [x] **`K3`** (All 3 Repos): Multi-turn Slot-Filling Forms with digression recovery, Top-1/Top-2 Margin Disambiguation + QUD chips, Mixed-Initiative Follow-Ups, Fuzzy Proper-Noun Entity Linker (`<= 2` edits), 4 live world-truth fact providers (`core.perception_threat`, `core.world_events_intel`, `ph.inventory_readiness`, `dt.market_and_route`), spoken action dispatchers + radio capability deflections + emotive `Performance.Pipeline` hooks + local commits.
- [x] **`K4`** (All 3 Repos): `k4_expanded_cases.json` (`301` cases), `roleplay_scenarios.json`, `MissedUtteranceCollector.lua`, and `--cluster-misses` delivered and hardened under `K5`.
- [x] **`K5`** (All 3 Repos): Fixed vacuous `--eval-roleplay` (now reads `reply`/`trace.branch`/`trace.chosenPool`/`trace.parse`), eliminated fuzzy profanity hijacks (`"lower"`, `"pick"`, `"ripoff"`), wired all 8 modules live through `TurnPipeline.lua` (Core + PH + DT + `sandbox_worker.lua`), registered all 9 missing `COMMAND_ACTIONS`, fixed `VerbFrameParser` vs `IntentClassifier`/negation precedence, upgraded dry `"Okay."` acks with `{lex.*}`, passed `301/301` (`100.0%`) `--eval-nlu --repo all --strict` (`0/24` OOD FP) + non-vacuous `6/6` `--eval-roleplay` + full 3-repo suites.
