# Progress: Unified N-Actor Conversation, Self-Registering Lexicon, World-Perspective & Beat Bridge Foundation

## Status
- **Current State:** `READY FOR USER LIVE TEST`
- **Active Next Chunk:** None — Phases `F1`–`F6` complete and verified locally across all 3 repos. Ready for user SP/MP live playtest.

## Verified Live Baseline (Captured Before Execution)
| Repository | Branch | HEAD | Worktree Note |
| :--- | :--- | :--- | :--- |
| `psychopatzCore` | `main` | `aa00833d` | Clean (`L1`–`L5` complete; `ProfanityLexicon_EN.lua` currently `458` entries / `894` aliases / `1,026 KB` RAM) |
| `ProjectHoomans` | `main` | `4ff1584c4` | Clean (`L3`–`L5` complete; `UnifiedConvoFoundation` docs staged under `docs/Jobs/UnifiedConvoFoundation/`) |
| `DynamicTrading` | `main` | `9eb0e262` | Clean (read-only non-regression participant; `dt_standalone` 26/26 & `dt_expanded` 26/26) |

## Verified Baseline Dataset Inventory (Pre-`F1`)
| Type | Path | Verified Counts |
| :--- | :--- | :--- |
| Upstream MIT Lexicon | `psychopatzCore/tools/nlp_datasets/lexicons/upstream/dsojevic_en.json` | `434` rows |
| Active Word Lexicon | `psychopatzCore/tools/nlp_datasets/lexicons/profanity_en.json` -> `ProfanityLexicon_EN.lua` | `458` entries, `894` aliases (`1,026 KB` RAM) |
| Companion Intent Dataset | `ProjectHoomans/tools/nlp_datasets/en/companion_intents.json` -> `IntentDataset_EN.lua` | `28` intents, `331` examples |
| Trader Intent Dataset | `DynamicTrading/tools/nlp_datasets/en/trader_intents.json` -> `IntentDataset_EN.lua` | `5` intents, `33` examples |
| Held-Out Eval Suites | `psychopatzCore/tools/convo_sandbox/eval_suites/*.json` (`5` suites) | `72/72` cases passing (`0/4` OOD false positives) |
| Regression Scenarios | `psychopatzCore/tools/convo_sandbox/scenarios/convo_audit_regressions.json` | `13` scenarios |

## Verified Pre-`F1` Architectural Gaps Being Closed
1. Hardcoded profanity enums in `LexiconRegistry.lua`, hardcoded `require(".../ProfanityPragmatics")` in `PsychopatzSemanticParser_Pipeline.lua`, and `418` empty `exceptions = {}` tables + post-1993 shock-site noise in `ProfanityLexicon_EN.lua`.
2. Fragmented multi-actor floor systems: orphaned `DialogueCircle.lua` (`0` callers), unwired `GroupFloor.PickInterjection` (`0` callers), and chorus-spamming `PNC_ConversationGroup_Fanout.lua` running full per-member context projections.
3. Missing live `WorkingMemory` & `groupFloor` injection in `ProjectHoomans` (`0` references to `workingMemory` across PH) and static `ConvoSession` tokens lacking per-turn `EpistemicReference` binding across 3-6 participants.
4. Unwired `PsychopatzConvoAtmosphere` patience (`NewPatience`/`TickTurn` have `0` live session callers) and `PsychopatzConvoHooks` landing nudges.
5. Disconnected overhead beats & spatial callouts: delivered barks (`SpeechTransport.Deliver` / `CombatTargetCallouts`) never stamp shared `WorkingMemory`, `BuildDynamicResponderResolver` picks Turn-2 by naive closest tile (`dSq`) instead of `ConversationFloor`, `resolveRelativeBearing` computes left/right from speaker facing instead of player facing when warning the player, `Beats.RegisterHook` is locked inside PH, and `PNC_SemanticBeats_MedicalRescue.lua` still holds 4 inline English fallback strings.

## Phase Tracker
- [x] **`F1`** (`psychopatzCore`): `LexiconRegistry.RegisterDomain`, `Parser.RegisterPragmaticAnnotator`, `LoadBuiltins.lua`, schema-driven compact/auto-sharded `compile_lexicon.py` (+ 1993 Knox curation: `458 -> 363` entries, `442.1 KB` pack RAM delta, `72/72` NLU eval, `29/29` social_conversation, `18/18` tier0), coreference-safe `ParseCacheKey`, synthetic 2nd-domain extensibility test + local commit.
- [x] **`F2`** (`psychopatzCore`): Unified Core `ConversationFloor` (`MAX_PARTICIPANTS = 6`, 1 primary + 0-1 bystander 1-hop cap, retired orphaned `DialogueCircle.lua`), `BindTurnTokens` over `EpistemicReference`, `social.patience.exhausted` + `Atmosphere.IsSmallTalkIntent` + `ConvoAtmosphere`/`ConvoHooks` live session wiring, `unified_convo_foundation_test.lua` (`30/30` social_conversation, `18/18` tier0) + local commit.
- [x] **`F3`** (`ProjectHoomans` + `DynamicTrading` verify): Folded PH `GroupFloor.lua` onto Core `ConversationFloor`, replaced chorus fanout + 1x shared player/world context snapshot per submit, wired live `WorkingMemory` + `groupFloor` + exhausted-patience small-talk cutoff into `Input_Lifecycle_Submission_Single_Interpretation.lua`, added `multi_actor_floor_and_patience_test.lua` (`animation_choreography` 7/7, `mp_server_file_guard` 1/1, `tier0` 18/18, DT `dt_standalone` 26/26 & `dt_expanded` 26/26) + local commit.
- [x] **`F4`** (`psychopatzCore` -> `ProjectHoomans`): Proof Pack #2 `survival_slang_en.json` -> `SurvivalSlangLexicon_EN.lua` (32 entries, 0 collisions, zero Core parser edits) + self-registering `SurvivalSlangAnnotator.lua`, `eval_suites/multi_actor_group.json` (`78/78` NLU eval, `0/4` OOD FP, `0` strict audit findings), read-only `LEGACY_AUDIT.md` (11 KEEP / 8 RETIRE) + local commits.
- [x] **`F5`** (All 3 Repos): Initial Core `EventBeatRegistry`, `WorkingMemory` beat fields, player-relative bearing helper, `MedicalRescue` pools, and `convo_sandbox --beat` landed; reopened by 3-pass line-level audit (`20` verified live-wiring/regression/hygiene findings; see `F6`).
- [x] **`F6`** (`psychopatzCore` -> `ProjectHoomans` -> `DynamicTrading`): Closed all 20 verified post-`F5` audit findings plus final 3 polish fixes across all 3 repos: preserved keyed `spec.hooks` callbacks + `session.openingHooks`, fixed `RepeatHistory.Check`/`Commit`, wired `BindTurnTokens` into `BuildStepContext`, wired `tickAtmosphere` IR across Core/DT/PH (returning early on exhausted refusal so `pendingClose` is preserved), split `ConversationFloor.lua` (`<= 350` LOC) + `ConversationFloor_Interjections.lua`, unified `WorkingMemory` `lastActorName`/`lastPeerName`, upgraded `AnswerBeatFollowUp` to pure-data `social.beat.followup.*` + `<= 90s` TTL, cleaned ambiguous `survival_slang` words + fatigue/weather/zombie (`social.area.safety`) routing + canonical re-parse confidence sync + stale-shard pruning + GUI domain combobox + reload, isolated actor-independent `_sharedTurnSnapshot`, fixed vocative silencing + deterministic loop + `rec.social.relationships` kin-defend, preserved `PATIENCE_EXHAUSTED` in `Single_Commit` with flattened `worldContext`, wired `WM.RecordBeat` in `Presentation.Receive` + live `AnswerBeatFollowUp` in PH interpretation, exposed `aud.player` in `Audience.Resolve` so Dedicated MP & SP pass real `IsoPlayer` into player-relative bearings, moved `medical_rescue.lua` to `PNC/Dialogue/Social/`, unified `EventBeatRegistry` require, deleted dead building locals, fixed `profanity_lexicon_routing_test.lua`, resolved `dt_ref_default` ID collision in `trader_trade_ops.lua` (`--audit-all --repo all --strict` = **`0` findings across 974 pools**), committed 2 pending doc files in `ProjectHoomans`.
